#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif

#include <windows.h>
#include <tlhelp32.h>
#include <shellapi.h>

#include <cstdlib>
#include <cstring>
#include <cwchar>

namespace {

const DWORD CRASH_MINI_DUMP_NORMAL = 0x00000000;
const DWORD CRASH_MINI_DUMP_WITH_UNLOADED_MODULES = 0x00000020;
const DWORD CRASH_MINI_DUMP_WITH_THREAD_INFO = 0x00001000;

typedef BOOL (WINAPI *MiniDumpWriteDumpFunction)(
        HANDLE, DWORD, HANDLE, DWORD, void *, void *, void *);

struct ReporterArguments
{
    DWORD pid;
    wchar_t crash_event[256];
    wchar_t clean_event[256];
    wchar_t done_event[256];
    wchar_t ready_event[256];
    wchar_t active_dir[MAX_PATH * 4];
    wchar_t output_root[MAX_PATH * 4];
};

void copyText(wchar_t *dest, size_t capacity, const wchar_t *source)
{
    if (!source) {
        dest[0] = L'\0';
        return;
    }
    wcsncpy(dest, source, capacity - 1);
    dest[capacity - 1] = L'\0';
}

bool parseArguments(ReporterArguments *arguments)
{
    ZeroMemory(arguments, sizeof(*arguments));

    int argc = 0;
    LPWSTR *argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    if (!argv)
        return false;

    for (int i = 1; i + 1 < argc; i += 2) {
        if (wcscmp(argv[i], L"--pid") == 0) {
            arguments->pid = static_cast<DWORD>(wcstoul(argv[i + 1], NULL, 10));
        } else if (wcscmp(argv[i], L"--crash") == 0) {
            copyText(arguments->crash_event,
                     sizeof(arguments->crash_event) / sizeof(wchar_t),
                     argv[i + 1]);
        } else if (wcscmp(argv[i], L"--clean") == 0) {
            copyText(arguments->clean_event,
                     sizeof(arguments->clean_event) / sizeof(wchar_t),
                     argv[i + 1]);
        } else if (wcscmp(argv[i], L"--done") == 0) {
            copyText(arguments->done_event,
                     sizeof(arguments->done_event) / sizeof(wchar_t),
                     argv[i + 1]);
        } else if (wcscmp(argv[i], L"--ready") == 0) {
            copyText(arguments->ready_event,
                     sizeof(arguments->ready_event) / sizeof(wchar_t),
                     argv[i + 1]);
        } else if (wcscmp(argv[i], L"--active") == 0) {
            copyText(arguments->active_dir,
                     sizeof(arguments->active_dir) / sizeof(wchar_t),
                     argv[i + 1]);
        } else if (wcscmp(argv[i], L"--out") == 0) {
            copyText(arguments->output_root,
                     sizeof(arguments->output_root) / sizeof(wchar_t),
                     argv[i + 1]);
        }
    }
    LocalFree(argv);

    return arguments->pid != 0
            && arguments->crash_event[0] != L'\0'
            && arguments->clean_event[0] != L'\0'
            && arguments->done_event[0] != L'\0'
            && arguments->ready_event[0] != L'\0'
            && arguments->active_dir[0] != L'\0'
            && arguments->output_root[0] != L'\0';
}

bool appendBytes(HANDLE file, const char *data, DWORD size)
{
    DWORD written = 0;
    DWORD total = 0;
    while (total < size) {
        if (!WriteFile(file, data + total, size - total, &written, NULL))
            return false;
        if (!written)
            return false;
        total += written;
    }
    return true;
}

void appendText(const wchar_t *path, const char *text)
{
    HANDLE file = CreateFileW(
                path,
                FILE_APPEND_DATA,
                FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                NULL,
                OPEN_ALWAYS,
                FILE_ATTRIBUTE_NORMAL,
                NULL);
    if (file == INVALID_HANDLE_VALUE)
        return;
    appendBytes(file, text, static_cast<DWORD>(strlen(text)));
    CloseHandle(file);
}

bool pathExists(const wchar_t *path)
{
    DWORD attributes = GetFileAttributesW(path);
    return attributes != INVALID_FILE_ATTRIBUTES
            && !(attributes & FILE_ATTRIBUTE_DIRECTORY);
}

bool createCrashDirectory(
        const wchar_t *output_root,
        wchar_t *final_dir,
        size_t capacity)
{
    (void)capacity;
    SYSTEMTIME now;
    GetLocalTime(&now);

    wchar_t base_name[64];
    wsprintfW(
                base_name,
                L"%04u%02u%02u_%02u-%02u-%02u",
                now.wYear, now.wMonth, now.wDay,
                now.wHour, now.wMinute, now.wSecond);

    CreateDirectoryW(output_root, NULL);

    for (int suffix = 1; suffix < 1000; ++suffix) {
        if (suffix == 1)
            wsprintfW(final_dir, L"%s\\%s", output_root, base_name);
        else
            wsprintfW(final_dir, L"%s\\%s_%d", output_root, base_name, suffix);

        if (CreateDirectoryW(final_dir, NULL))
            return true;

        if (GetLastError() != ERROR_ALREADY_EXISTS)
            return false;
    }
    return false;
}

void copyReportFile(
        const wchar_t *active_dir,
        const wchar_t *final_dir,
        const wchar_t *source_name,
        const wchar_t *target_name)
{
    wchar_t source[MAX_PATH * 4];
    wchar_t target[MAX_PATH * 4];
    wsprintfW(source, L"%s\\%s", active_dir, source_name);
    wsprintfW(target, L"%s\\%s", final_dir, target_name);

    if (pathExists(source) && !CopyFileW(source, target, FALSE)) {
        wchar_t message[2048];
        wsprintfW(
                    message,
                    L"\r\ncopy_failed=%s error=%u\r\n",
                    source_name,
                    GetLastError());
        wchar_t report[MAX_PATH * 4];
        wsprintfW(report, L"%s\\crash.txt", final_dir);
        char utf8[4096] = {0};
        WideCharToMultiByte(
                    CP_UTF8, 0, message, -1, utf8, sizeof(utf8), NULL, NULL);
        appendText(report, utf8);
    }
}

bool writeFallbackDump(HANDLE process, DWORD pid, const wchar_t *path)
{
    if (!process)
        return false;

    HANDLE file = CreateFileW(
                path,
                GENERIC_WRITE,
                FILE_SHARE_READ,
                NULL,
                CREATE_ALWAYS,
                FILE_ATTRIBUTE_NORMAL,
                NULL);
    if (file == INVALID_HANDLE_VALUE)
        return false;

    HMODULE dbghelp = LoadLibraryW(L"dbghelp.dll");
    if (!dbghelp) {
        CloseHandle(file);
        return false;
    }
    MiniDumpWriteDumpFunction dump_function =
            reinterpret_cast<MiniDumpWriteDumpFunction>(
                GetProcAddress(dbghelp, "MiniDumpWriteDump"));
    if (!dump_function) {
        FreeLibrary(dbghelp);
        CloseHandle(file);
        return false;
    }
    const DWORD dump_type =
            CRASH_MINI_DUMP_NORMAL
            | CRASH_MINI_DUMP_WITH_THREAD_INFO
            | CRASH_MINI_DUMP_WITH_UNLOADED_MODULES;
    const BOOL result = dump_function(
                process, pid, file, dump_type, NULL, NULL, NULL);
    FreeLibrary(dbghelp);
    CloseHandle(file);
    if (!result)
        DeleteFileW(path);
    return result != FALSE;
}

void writeModules(const wchar_t *final_dir, DWORD pid)
{
    wchar_t path[MAX_PATH * 4];
    wsprintfW(path, L"%s\\modules.txt", final_dir);
    HANDLE file = CreateFileW(
                path,
                GENERIC_WRITE,
                FILE_SHARE_READ,
                NULL,
                CREATE_ALWAYS,
                FILE_ATTRIBUTE_NORMAL,
                NULL);
    if (file == INVALID_HANDLE_VALUE)
        return;

    HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPMODULE, pid);
    if (snapshot != INVALID_HANDLE_VALUE) {
        MODULEENTRY32W entry;
        ZeroMemory(&entry, sizeof(entry));
        entry.dwSize = sizeof(entry);

        if (Module32FirstW(snapshot, &entry)) {
            do {
                char utf8[MAX_PATH * 4] = {0};
                WideCharToMultiByte(
                            CP_UTF8, 0, entry.szExePath, -1,
                            utf8, sizeof(utf8), NULL, NULL);
                char line[4096];
                wsprintfA(
                            line,
                            "base=0x%08X size=0x%08X module=%s\r\n",
                            static_cast<unsigned>(
                                reinterpret_cast<DWORD_PTR>(entry.modBaseAddr)),
                            static_cast<unsigned>(entry.modBaseSize),
                            utf8);
                appendBytes(file, line, static_cast<DWORD>(strlen(line)));
            } while (Module32NextW(snapshot, &entry));
        }
        CloseHandle(snapshot);
    }
    CloseHandle(file);
}

void writeEnvironment(
        const wchar_t *final_dir,
        DWORD pid,
        DWORD thread_id)
{
    wchar_t path[MAX_PATH * 4];
    wsprintfW(path, L"%s\\environment.txt", final_dir);

    char text[8192];
    wsprintfA(
                text,
                "reporter=QSanguoshaCrashReporter\r\n"
                "pid=%u\r\n"
                "crash_thread=%u\r\n"
                "process_path=<see session.log SYSTEM lines>\r\n",
                static_cast<unsigned>(pid),
                static_cast<unsigned>(thread_id));
    appendText(path, text);
}

void handleCrash(
        const ReporterArguments &arguments,
        HANDLE process)
{
    wchar_t final_dir[MAX_PATH * 4];
    if (!createCrashDirectory(
                arguments.output_root,
                final_dir,
                sizeof(final_dir) / sizeof(wchar_t))) {
        return;
    }

    wchar_t crash_report[MAX_PATH * 4];
    wchar_t dump_path[MAX_PATH * 4];
    wchar_t inprocess_dump[MAX_PATH * 4];
    wsprintfW(crash_report, L"%s\\crash.txt", final_dir);
    wsprintfW(dump_path, L"%s\\crash.dmp", final_dir);
    wsprintfW(inprocess_dump, L"%s\\inprocess.dmp", arguments.active_dir);

    copyReportFile(
                arguments.active_dir, final_dir,
                L"crash-info.txt", L"crash.txt");

    bool dump_written = false;
    if (pathExists(inprocess_dump)) {
        dump_written = CopyFileW(
                    inprocess_dump, dump_path, FALSE) != FALSE;
    }
    if (!dump_written)
        dump_written = writeFallbackDump(process, arguments.pid, dump_path);

    copyReportFile(
                arguments.active_dir, final_dir,
                L"session.log", L"session.log");
    copyReportFile(
                arguments.active_dir, final_dir,
                L"game-state.txt", L"game-state.txt");

    writeModules(final_dir, arguments.pid);

    HANDLE crash_file = CreateFileW(
                crash_report,
                FILE_APPEND_DATA,
                FILE_SHARE_READ,
                NULL,
                OPEN_ALWAYS,
                FILE_ATTRIBUTE_NORMAL,
                NULL);
    DWORD crash_thread = 0;
    if (crash_file != INVALID_HANDLE_VALUE) {
        SetFilePointer(crash_file, 0, NULL, FILE_END);
        char line[512];
        wsprintfA(
                    line,
                    "\r\ndump_written=%s\r\ndump_source=%s\r\n",
                    dump_written ? "true" : "false",
                    pathExists(inprocess_dump)
                    ? "in-process MiniDumpWriteDump"
                    : "reporter fallback");
        appendBytes(crash_file, line, static_cast<DWORD>(strlen(line)));
        CloseHandle(crash_file);
    }

    writeEnvironment(final_dir, arguments.pid, crash_thread);
}

void handleAbnormalExit(
        const ReporterArguments &arguments,
        DWORD exit_code,
        bool has_exit_code)
{
    wchar_t final_dir[MAX_PATH * 4];
    if (!createCrashDirectory(
                arguments.output_root,
                final_dir,
                sizeof(final_dir) / sizeof(wchar_t))) {
        return;
    }

    wchar_t crash_report[MAX_PATH * 4];
    wchar_t dump_path[MAX_PATH * 4];
    wchar_t inprocess_dump[MAX_PATH * 4];
    wsprintfW(crash_report, L"%s\\crash.txt", final_dir);
    wsprintfW(dump_path, L"%s\\crash.dmp", final_dir);
    wsprintfW(inprocess_dump, L"%s\\inprocess.dmp", arguments.active_dir);

    copyReportFile(
                arguments.active_dir, final_dir,
                L"crash-info.txt", L"crash.txt");

    bool dump_written = false;
    if (pathExists(inprocess_dump)) {
        dump_written = CopyFileW(
                    inprocess_dump, dump_path, FALSE) != FALSE;
    }

    copyReportFile(
                arguments.active_dir, final_dir,
                L"session.log", L"session.log");
    copyReportFile(
                arguments.active_dir, final_dir,
                L"game-state.txt", L"game-state.txt");

    writeModules(final_dir, arguments.pid);
    writeEnvironment(final_dir, arguments.pid, 0);

    HANDLE crash_file = CreateFileW(
                crash_report,
                FILE_APPEND_DATA,
                FILE_SHARE_READ,
                NULL,
                OPEN_ALWAYS,
                FILE_ATTRIBUTE_NORMAL,
                NULL);
    if (crash_file != INVALID_HANDLE_VALUE) {
        char line[1024];
        if (has_exit_code) {
            wsprintfA(
                        line,
                        "\r\ncrash_event_received=false\r\n"
                        "exit_reason=game process terminated without clean event\r\n"
                        "process_exit_code=0x%08X\r\n"
                        "inprocess_dump_present=%s\r\n"
                        "dump_source=%s\r\n",
                        static_cast<unsigned>(exit_code),
                        pathExists(inprocess_dump) ? "true" : "false",
                        dump_written
                        ? "in-process MiniDumpWriteDump copied after process exit"
                        : "none (process already terminated and no in-process dump)");
        } else {
            wsprintfA(
                        line,
                        "\r\ncrash_event_received=false\r\n"
                        "exit_reason=game process terminated without clean event\r\n"
                        "process_exit_code=unknown\r\n"
                        "inprocess_dump_present=%s\r\n"
                        "dump_source=%s\r\n",
                        pathExists(inprocess_dump) ? "true" : "false",
                        dump_written
                        ? "in-process MiniDumpWriteDump copied after process exit"
                        : "none (process already terminated and no in-process dump)");
        }
        appendBytes(crash_file, line, static_cast<DWORD>(strlen(line)));
        CloseHandle(crash_file);
    }
}

void cleanupActiveDirectory(const wchar_t *active_dir)
{
    static const wchar_t *files[] = {
        L"session.log",
        L"game-state.txt",
        L"crash-info.txt",
        L"inprocess.dmp"
    };

    wchar_t path[MAX_PATH * 4];
    for (int i = 0; i < 4; ++i) {
        wsprintfW(path, L"%s\\%s", active_dir, files[i]);
        DeleteFileW(path);
    }
    wsprintfW(path, L"%s.clean", active_dir);
    DeleteFileW(path);
    RemoveDirectoryW(active_dir);
}

} // namespace

int main()
{
    ReporterArguments arguments;
    if (!parseArguments(&arguments))
        return 2;

    wchar_t clean_marker[MAX_PATH * 4];
    wsprintfW(clean_marker, L"%s.clean", arguments.active_dir);

    HANDLE crash_event = OpenEventW(
                EVENT_MODIFY_STATE | SYNCHRONIZE,
                FALSE,
                arguments.crash_event);
    HANDLE clean_event = OpenEventW(
                EVENT_MODIFY_STATE | SYNCHRONIZE,
                FALSE,
                arguments.clean_event);
    HANDLE done_event = OpenEventW(
                EVENT_MODIFY_STATE | SYNCHRONIZE,
                FALSE,
                arguments.done_event);
    HANDLE ready_event = OpenEventW(
                EVENT_MODIFY_STATE | SYNCHRONIZE,
                FALSE,
                arguments.ready_event);

    if (!crash_event || !clean_event || !done_event || !ready_event)
        return 3;

    HANDLE process = OpenProcess(
                PROCESS_QUERY_INFORMATION
                | PROCESS_VM_READ
                | SYNCHRONIZE,
                FALSE,
                arguments.pid);
    if (!process)
        process = OpenProcess(SYNCHRONIZE, FALSE, arguments.pid);

    SetEvent(ready_event);

    HANDLE wait_handles[3];
    DWORD handle_count = 0;
    wait_handles[handle_count++] = crash_event;
    wait_handles[handle_count++] = clean_event;
    if (process)
        wait_handles[handle_count++] = process;

    const DWORD wait_result = WaitForMultipleObjects(
                handle_count, wait_handles, FALSE, INFINITE);

    if (wait_result == WAIT_OBJECT_0) {
        if (pathExists(clean_marker)) {
            cleanupActiveDirectory(arguments.active_dir);
            SetEvent(done_event);
        } else {
            Sleep(100);
            handleCrash(arguments, process);
            cleanupActiveDirectory(arguments.active_dir);
            SetEvent(done_event);
        }
    } else if (wait_result == WAIT_OBJECT_0 + 1) {
        DeleteFileW(clean_marker);
    } else if (wait_result == WAIT_OBJECT_0 + 2) {
        HANDLE late_events[2] = { crash_event, clean_event };
        const DWORD late_result = WaitForMultipleObjects(
                    2, late_events, FALSE, 250);

        if (late_result == WAIT_OBJECT_0) {
            if (pathExists(clean_marker)) {
                cleanupActiveDirectory(arguments.active_dir);
                SetEvent(done_event);
            } else {
                handleCrash(arguments, process);
                cleanupActiveDirectory(arguments.active_dir);
                SetEvent(done_event);
            }
        } else if (late_result == WAIT_OBJECT_0 + 1) {
            DeleteFileW(clean_marker);
        } else {
            DWORD exit_code = 0;
            const bool has_exit_code =
                    process
                    && GetExitCodeProcess(process, &exit_code) != FALSE;
            if (pathExists(clean_marker)) {
                // 主程序已经进入正常 shutdown；clean_event 可能尚未被
                // 报告器观察到，但正常退出标记已经落盘，不能误报。
                cleanupActiveDirectory(arguments.active_dir);
            } else {
                handleAbnormalExit(
                            arguments, exit_code, has_exit_code);
                cleanupActiveDirectory(arguments.active_dir);
                SetEvent(done_event);
            }
        }
    }

    if (process)
        CloseHandle(process);
    CloseHandle(crash_event);
    CloseHandle(clean_event);
    CloseHandle(done_event);
    CloseHandle(ready_event);
    return 0;
}
