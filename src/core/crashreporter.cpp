#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif

#include "crashreporter.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSysInfo>
#include <QtGlobal>

#include <windows.h>

#include <csignal>
#include <cstring>
#include <cstdlib>
#include <cwchar>
#include <exception>
#include <string>
#include <vector>

namespace {

const DWORD CRASH_MINI_DUMP_NORMAL = 0x00000000;
const DWORD CRASH_MINI_DUMP_WITH_UNLOADED_MODULES = 0x00000020;
const DWORD CRASH_MINI_DUMP_WITH_THREAD_INFO = 0x00001000;

struct CrashMiniDumpExceptionInformation
{
    DWORD ThreadId;
    EXCEPTION_POINTERS *ExceptionPointers;
    BOOL ClientPointers;
};

typedef BOOL (WINAPI *MiniDumpWriteDumpFunction)(
        HANDLE, DWORD, HANDLE, DWORD, void *, void *, void *);

HANDLE g_session_log = INVALID_HANDLE_VALUE;
HANDLE g_crash_info_handle = INVALID_HANDLE_VALUE;
HANDLE g_crash_event = NULL;
HANDLE g_clean_event = NULL;
HANDLE g_done_event = NULL;
HANDLE g_ready_event = NULL;
HANDLE g_reporter_process = NULL;
HANDLE g_reporter_launch_thread = NULL;

CRITICAL_SECTION g_log_lock;
bool g_lock_initialized = false;
bool g_started = false;
volatile LONG g_handling_crash = 0;

WCHAR g_active_dir[MAX_PATH * 4] = {0};
WCHAR g_error_root[MAX_PATH * 4] = {0};
WCHAR g_inprocess_dump[MAX_PATH * 4] = {0};

QtMsgHandler g_previous_qt_handler = NULL;

void copyWide(WCHAR *dest, size_t capacity, const QString &source)
{
    const std::wstring value = source.toStdWString();
    wcsncpy(dest, value.c_str(), capacity - 1);
    dest[capacity - 1] = L'\0';
}

bool writeAll(HANDLE handle, const char *data, DWORD length)
{
    if (handle == NULL || handle == INVALID_HANDLE_VALUE)
        return false;

    DWORD written = 0;
    DWORD total = 0;
    while (total < length) {
        if (!WriteFile(handle, data + total, length - total, &written, NULL))
            return false;
        if (written == 0)
            return false;
        total += written;
    }
    return true;
}

bool writeCleanMarker(const QString &path)
{
    HANDLE file = CreateFileW(
                path.toStdWString().c_str(),
                GENERIC_WRITE,
                FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                NULL,
                CREATE_ALWAYS,
                FILE_ATTRIBUTE_NORMAL,
                NULL);
    if(file == INVALID_HANDLE_VALUE)
        return false;

    const char marker[] = "clean\r\n";
    const bool written = writeAll(file, marker, sizeof(marker) - 1);
    FlushFileBuffers(file);
    CloseHandle(file);
    return written;
}

QString activeFile(const QString &name)
{
    return QString::fromWCharArray(g_active_dir) + QDir::separator() + name;
}

void removeDirectoryTree(const QString &path)
{
    QDir directory(path);
    if (!directory.exists())
        return;

    const QFileInfoList entries = directory.entryInfoList(
                QDir::AllEntries | QDir::NoDotAndDotDot
                | QDir::Hidden | QDir::System,
                QDir::DirsFirst);
    foreach (const QFileInfo &entry, entries) {
        if (entry.isDir())
            removeDirectoryTree(entry.absoluteFilePath());
        else
            QFile::remove(entry.absoluteFilePath());
    }
    directory.rmdir(path);
}

void cleanupLegacyActiveDirectories(const QString &error_root)
{
    QDir directory(error_root);
    if (!directory.exists())
        return;

    const QFileInfoList entries = directory.entryInfoList(
                QDir::Dirs | QDir::NoDotAndDotDot
                | QDir::Hidden | QDir::System);
    foreach (const QFileInfo &entry, entries) {
        if (!entry.fileName().startsWith(".active_"))
            continue;

        bool ok = false;
        const DWORD process_id = entry.fileName().mid(8).toUInt(&ok);
        if (!ok)
            continue;

        HANDLE process = OpenProcess(SYNCHRONIZE, FALSE, process_id);
        if (process) {
            CloseHandle(process);
            continue;
        }
        if (GetLastError() == ERROR_INVALID_PARAMETER)
            removeDirectoryTree(entry.absoluteFilePath());
    }

    if (directory.entryList(
                QDir::AllEntries | QDir::NoDotAndDotDot
                | QDir::Hidden | QDir::System).isEmpty()) {
        QDir().rmdir(error_root);
    }
}

void tryWriteInProcessDump(EXCEPTION_POINTERS *exception_pointers)
{
    if (g_inprocess_dump[0] == L'\0')
        return;

    HMODULE dbghelp = LoadLibraryW(L"dbghelp.dll");
    if (!dbghelp)
        return;

    MiniDumpWriteDumpFunction dump_function =
            reinterpret_cast<MiniDumpWriteDumpFunction>(
                GetProcAddress(dbghelp, "MiniDumpWriteDump"));
    if (!dump_function) {
        FreeLibrary(dbghelp);
        return;
    }

    HANDLE file = CreateFileW(
                g_inprocess_dump,
                GENERIC_WRITE,
                FILE_SHARE_READ,
                NULL,
                CREATE_ALWAYS,
                FILE_ATTRIBUTE_NORMAL,
                NULL);
    if (file != INVALID_HANDLE_VALUE) {
        CrashMiniDumpExceptionInformation exception_info;
        exception_info.ThreadId = GetCurrentThreadId();
        exception_info.ExceptionPointers = exception_pointers;
        exception_info.ClientPointers = FALSE;

        const DWORD dump_type =
                CRASH_MINI_DUMP_NORMAL
                | CRASH_MINI_DUMP_WITH_THREAD_INFO
                | CRASH_MINI_DUMP_WITH_UNLOADED_MODULES;
        dump_function(
                    GetCurrentProcess(),
                    GetCurrentProcessId(),
                    file,
                    dump_type,
                    exception_pointers ? &exception_info : NULL,
                    NULL,
                    NULL);
        CloseHandle(file);
    }

    FreeLibrary(dbghelp);
}

void writeCrashInfo(ULONG exception_code, void *exception_address)
{
    if (g_crash_info_handle == INVALID_HANDLE_VALUE)
        return;

    SYSTEMTIME now;
    GetLocalTime(&now);

    WCHAR module_path[MAX_PATH] = {0};
    DWORD module_offset = 0;
    if (exception_address) {
        MEMORY_BASIC_INFORMATION info;
        ZeroMemory(&info, sizeof(info));
        if (VirtualQuery(exception_address, &info, sizeof(info)) != 0
                && info.AllocationBase) {
            HMODULE module = reinterpret_cast<HMODULE>(info.AllocationBase);
            GetModuleFileNameW(module, module_path, MAX_PATH);
            module_offset = static_cast<DWORD>(
                        reinterpret_cast<DWORD_PTR>(exception_address)
                        - reinterpret_cast<DWORD_PTR>(info.AllocationBase));
        }
    }

    char module_utf8[MAX_PATH * 4] = {0};
    if (module_path[0]) {
        WideCharToMultiByte(
                    CP_UTF8,
                    0,
                    module_path,
                    -1,
                    module_utf8,
                    sizeof(module_utf8),
                    NULL,
                    NULL);
    } else {
        strcpy(module_utf8, "<unknown>");
    }

    char line[2048];
    SetFilePointer(g_crash_info_handle, 0, NULL, FILE_BEGIN);
    SetEndOfFile(g_crash_info_handle);

    wsprintfA(
                line,
                "time=%04u-%02u-%02uT%02u:%02u:%02u.%03u\r\n"
                "pid=%u\r\n"
                "thread=%u\r\n"
                "exception_code=0x%08X\r\n",
                now.wYear, now.wMonth, now.wDay,
                now.wHour, now.wMinute, now.wSecond, now.wMilliseconds,
                static_cast<unsigned>(GetCurrentProcessId()),
                static_cast<unsigned>(GetCurrentThreadId()),
                static_cast<unsigned>(exception_code));
    writeAll(g_crash_info_handle, line, lstrlenA(line));

    wsprintfA(
                line,
                "exception_address=0x%08X\r\n"
                "module_offset=0x%08X\r\n"
                "module=%s\r\n",
                static_cast<unsigned>(
                    reinterpret_cast<DWORD_PTR>(exception_address)),
                static_cast<unsigned>(module_offset),
                module_utf8);
    writeAll(g_crash_info_handle, line, lstrlenA(line));
    FlushFileBuffers(g_crash_info_handle);
}

void notifyCrash(ULONG exception_code, void *exception_address,
                 EXCEPTION_POINTERS *exception_pointers)
{
    if (InterlockedCompareExchange(&g_handling_crash, 1, 0) != 0)
        return;

    tryWriteInProcessDump(exception_pointers);
    writeCrashInfo(exception_code, exception_address);

    if (g_crash_event)
        SetEvent(g_crash_event);
    if (g_done_event)
        WaitForSingleObject(g_done_event, 15000);
}

LONG WINAPI unhandledExceptionFilter(EXCEPTION_POINTERS *exception_pointers)
{
    ULONG code = 0xE0000001;
    void *address = NULL;
    if (exception_pointers && exception_pointers->ExceptionRecord) {
        code = exception_pointers->ExceptionRecord->ExceptionCode;
        address = exception_pointers->ExceptionRecord->ExceptionAddress;
    }
    notifyCrash(code, address, exception_pointers);
    return EXCEPTION_EXECUTE_HANDLER;
}

void fatalSignalHandler(int signal_number)
{
    ULONG code = 0xE0000002;
    if (signal_number == SIGABRT)
        code = 0xE0000003;
    else if (signal_number == SIGFPE)
        code = 0xC0000094;
    else if (signal_number == SIGILL)
        code = 0xC000001D;
    else if (signal_number == SIGSEGV)
        code = 0xC0000005;

    notifyCrash(code, NULL, NULL);
    TerminateProcess(GetCurrentProcess(), code);
}

void terminateHandler()
{
    notifyCrash(0xE06D7363, NULL, NULL);
    TerminateProcess(GetCurrentProcess(), 0xE06D7363);
}

void qtMessageHandler(QtMsgType type, const char *message)
{
    QString category = "QT";
    if (type == QtDebugMsg)
        category = "QT-DEBUG";
    else if (type == QtWarningMsg)
        category = "QT-WARNING";
    else if (type == QtCriticalMsg)
        category = "QT-CRITICAL";
    else if (type == QtFatalMsg)
        category = "QT-FATAL";

    CrashReporter::writeLog(category, QString::fromUtf8(message ? message : ""));

    if (type == QtFatalMsg) {
        notifyCrash(0xE0000004, NULL, NULL);
        TerminateProcess(GetCurrentProcess(), 0xE0000004);
        return;
    }

    if (g_previous_qt_handler)
        g_previous_qt_handler(type, message);
}

QString eventName(DWORD pid)
{
    return QString("Local\\QSanguoshaCrashEvent_%1").arg(pid);
}

QString cleanName(DWORD pid)
{
    return QString("Local\\QSanguoshaCrashClean_%1").arg(pid);
}

QString doneName(DWORD pid)
{
    return QString("Local\\QSanguoshaCrashDone_%1").arg(pid);
}

QString readyName(DWORD pid)
{
    return QString("Local\\QSanguoshaCrashReady_%1").arg(pid);
}

struct ReporterLaunchContext
{
    std::wstring reporter;
    std::wstring command;
    std::wstring working_directory;
    std::wstring game_version;
};

DWORD WINAPI reporterLaunchThreadMain(LPVOID parameter)
{
    ReporterLaunchContext *context =
            static_cast<ReporterLaunchContext *>(parameter);
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);

    std::vector<wchar_t> command_buffer(
                context->command.begin(), context->command.end());
    command_buffer.push_back(L'\0');

    STARTUPINFOW startup;
    PROCESS_INFORMATION process_info;
    ZeroMemory(&startup, sizeof(startup));
    ZeroMemory(&process_info, sizeof(process_info));
    startup.cb = sizeof(startup);

    const BOOL created = CreateProcessW(
                context->reporter.c_str(),
                command_buffer.data(),
                NULL,
                NULL,
                FALSE,
                CREATE_NO_WINDOW,
                NULL,
                context->working_directory.c_str(),
                &startup,
                &process_info);

    if (!created) {
        CrashReporter::writeLog(
                    "CRASH-REPORTER",
                    QString("CreateProcess failed: %1").arg(GetLastError()));
    } else {
        CloseHandle(process_info.hThread);
        if (g_lock_initialized)
            EnterCriticalSection(&g_log_lock);
        g_reporter_process = process_info.hProcess;
        if (g_lock_initialized)
            LeaveCriticalSection(&g_log_lock);

        CrashReporter::writeLog(
                    "CRASH-REPORTER",
                    QString("reporter started pid=%1, game=%2")
                    .arg(static_cast<qulonglong>(process_info.dwProcessId))
                    .arg(QString::fromStdWString(context->game_version)));
    }

    delete context;
    return 0;
}

bool launchReporter(const QString &version)
{
    const QString application_dir = QCoreApplication::applicationDirPath();
    const QString reporter = QDir(application_dir).filePath(
                "QSanguoshaCrashReporter.exe");
    if (!QFileInfo(reporter).isFile()) {
        CrashReporter::writeLog(
                    "CRASH-REPORTER",
                    "QSanguoshaCrashReporter.exe not found: " + reporter);
        return false;
    }

    const DWORD pid = GetCurrentProcessId();
    const QString command =
            "\"" + QDir::toNativeSeparators(reporter) + "\""
            + " --pid " + QString::number(pid)
            + " --crash \"" + eventName(pid) + "\""
            + " --clean \"" + cleanName(pid) + "\""
            + " --done \"" + doneName(pid) + "\""
            + " --ready \"" + readyName(pid) + "\""
            + " --active \"" + QString::fromWCharArray(g_active_dir) + "\""
            + " --out \"" + QString::fromWCharArray(g_error_root) + "\"";

    ReporterLaunchContext *context = new ReporterLaunchContext;
    context->reporter = reporter.toStdWString();
    context->command = command.toStdWString();
    context->working_directory = application_dir.toStdWString();
    context->game_version = version.toStdWString();

    DWORD thread_id = 0;
    g_reporter_launch_thread = CreateThread(
                NULL,
                0,
                reporterLaunchThreadMain,
                context,
                0,
                &thread_id);
    if (!g_reporter_launch_thread) {
        delete context;
        CrashReporter::writeLog(
                    "CRASH-REPORTER",
                    QString("CreateThread failed: %1").arg(GetLastError()));
        return false;
    }

    // 进程创建放到后台线程，避免杀毒软件扫描新 exe 时阻塞 UI 线程。
    CrashReporter::writeLog(
                "CRASH-REPORTER",
                "reporter launch queued to background thread");
    return true;
}

} // namespace

void CrashReporter::install()
{
    if (g_lock_initialized)
        return;

    InitializeCriticalSection(&g_log_lock);
    g_lock_initialized = true;

    g_previous_qt_handler = qInstallMsgHandler(qtMessageHandler);
    SetUnhandledExceptionFilter(unhandledExceptionFilter);
    std::signal(SIGABRT, fatalSignalHandler);
    std::signal(SIGFPE, fatalSignalHandler);
    std::signal(SIGILL, fatalSignalHandler);
    std::signal(SIGSEGV, fatalSignalHandler);
    std::set_terminate(terminateHandler);
}

bool CrashReporter::startForServer(const QString &game_version)
{
    if (g_started)
        return true;
    if (!g_lock_initialized)
        install();

    g_started = true;

    const QString application_dir = QCoreApplication::applicationDirPath();
    const QString error_root = QDir(application_dir).filePath("ErrorHistory");
    const DWORD pid = GetCurrentProcessId();
    cleanupLegacyActiveDirectories(error_root);
    const QString active = QDir(QDir::tempPath()).filePath(
                QString("QSanguoshaCrash_%1").arg(pid));

    if (!QDir().mkpath(active)) {
        g_started = false;
        return false;
    }

    copyWide(g_error_root, sizeof(g_error_root) / sizeof(g_error_root[0]),
             error_root);
    copyWide(g_active_dir, sizeof(g_active_dir) / sizeof(g_active_dir[0]),
             QDir::toNativeSeparators(active));

    const QString dump_path = activeFile("inprocess.dmp");
    copyWide(g_inprocess_dump,
             sizeof(g_inprocess_dump) / sizeof(g_inprocess_dump[0]),
             QDir::toNativeSeparators(dump_path));

    g_session_log = CreateFileW(
                activeFile("session.log").toStdWString().c_str(),
                FILE_APPEND_DATA,
                FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                NULL,
                OPEN_ALWAYS,
                FILE_ATTRIBUTE_NORMAL,
                NULL);
    g_crash_info_handle = CreateFileW(
                activeFile("crash-info.txt").toStdWString().c_str(),
                GENERIC_WRITE | GENERIC_READ,
                FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                NULL,
                CREATE_ALWAYS,
                FILE_ATTRIBUTE_NORMAL,
                NULL);

    g_ready_event = CreateEventW(
                NULL, TRUE, FALSE, readyName(pid).toStdWString().c_str());
    g_crash_event = CreateEventW(
                NULL, TRUE, FALSE, eventName(pid).toStdWString().c_str());
    g_clean_event = CreateEventW(
                NULL, TRUE, FALSE, cleanName(pid).toStdWString().c_str());
    g_done_event = CreateEventW(
                NULL, TRUE, FALSE, doneName(pid).toStdWString().c_str());

    writeLog("SYSTEM", "game version=" + game_version);
    writeLog(
                "SYSTEM",
                QString("application=%1, qt=%2, windows=%3")
                .arg(application_dir)
                .arg(QString::fromLatin1(qVersion()))
                .arg(static_cast<int>(QSysInfo::windowsVersion())));
    writeLog(
                "SYSTEM",
                QString("process=%1, ErrorHistory=%2")
                .arg(static_cast<qulonglong>(pid))
                .arg(error_root));
    writeLog(
                "SYSTEM",
                QString("temporary session=%1").arg(
                    QString::fromWCharArray(g_active_dir)));

    launchReporter(game_version);
    return true;
}

void CrashReporter::markCleanExit()
{
    if(!g_started)
        return;

    const QString active = QString::fromWCharArray(g_active_dir);
    if(!active.isEmpty())
        writeCleanMarker(active + ".clean");
}

void CrashReporter::shutdown()
{
    if (!g_started)
        return;

    const QString active = QString::fromWCharArray(g_active_dir);
    const QString clean_marker = active.isEmpty() ? QString() : active + ".clean";
    markCleanExit();

    if (g_clean_event)
        SetEvent(g_clean_event);

    if (g_reporter_launch_thread) {
        WaitForSingleObject(g_reporter_launch_thread, 15000);
        CloseHandle(g_reporter_launch_thread);
        g_reporter_launch_thread = NULL;
    }

    g_started = false;

    HANDLE reporter_process = NULL;
    if (g_lock_initialized)
        EnterCriticalSection(&g_log_lock);
    reporter_process = g_reporter_process;
    g_reporter_process = NULL;
    if (g_lock_initialized)
        LeaveCriticalSection(&g_log_lock);

    DWORD reporter_wait_result = WAIT_OBJECT_0;
    if (reporter_process) {
        reporter_wait_result = WaitForSingleObject(reporter_process, 5000);
        CloseHandle(reporter_process);
    }
    if (g_session_log != INVALID_HANDLE_VALUE) {
        CloseHandle(g_session_log);
        g_session_log = INVALID_HANDLE_VALUE;
    }
    if (g_crash_info_handle != INVALID_HANDLE_VALUE) {
        CloseHandle(g_crash_info_handle);
        g_crash_info_handle = INVALID_HANDLE_VALUE;
    }

    HANDLE *events[] = {
        &g_ready_event, &g_crash_event, &g_clean_event, &g_done_event
    };
    for (int i = 0; i < 4; ++i) {
        if (*events[i]) {
            CloseHandle(*events[i]);
            *events[i] = NULL;
        }
    }

    if (!active.isEmpty())
        removeDirectoryTree(active);
    if(!clean_marker.isEmpty() && reporter_wait_result != WAIT_TIMEOUT)
        QFile::remove(clean_marker);

    const QString error_root = QString::fromWCharArray(g_error_root);
    if (!error_root.isEmpty()) {
        QDir directory(error_root);
        if (directory.exists()
                && directory.entryList(
                    QDir::AllEntries | QDir::NoDotAndDotDot
                    | QDir::Hidden | QDir::System).isEmpty()) {
            QDir().rmdir(error_root);
        }
    }

    g_active_dir[0] = L'\0';
    g_error_root[0] = L'\0';
    g_inprocess_dump[0] = L'\0';
}

bool CrashReporter::isActive()
{
    return g_started;
}

void CrashReporter::writeLog(const QString &category, const QString &message)
{
    if (!g_started || g_session_log == INVALID_HANDLE_VALUE)
        return;

    const QString line = QString("[%1] [tid %2] [%3] %4\r\n")
            .arg(QDateTime::currentDateTime().toString(
                     "yyyy-MM-dd HH:mm:ss.zzz"))
            .arg(static_cast<qulonglong>(GetCurrentThreadId()))
            .arg(category, message);
    const QByteArray bytes = line.toUtf8();

    if (g_lock_initialized)
        EnterCriticalSection(&g_log_lock);
    writeAll(g_session_log, bytes.constData(), bytes.size());
    if (g_lock_initialized)
        LeaveCriticalSection(&g_log_lock);
}

void CrashReporter::writeEvent(const QString &event, const QString &details)
{
    writeLog("EVENT", event + (details.isEmpty() ? QString() : " " + details));
}

void CrashReporter::writeGameState(const QString &state)
{
    if (!g_started)
        return;

    const QString path = activeFile("game-state.txt");
    const QByteArray bytes = state.toUtf8();

    if (g_lock_initialized)
        EnterCriticalSection(&g_log_lock);
    HANDLE file = CreateFileW(
                path.toStdWString().c_str(),
                GENERIC_WRITE,
                FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                NULL,
                CREATE_ALWAYS,
                FILE_ATTRIBUTE_NORMAL,
                NULL);
    if (file != INVALID_HANDLE_VALUE) {
        writeAll(file, bytes.constData(), bytes.size());
        CloseHandle(file);
    }
    if (g_lock_initialized)
        LeaveCriticalSection(&g_log_lock);
}
