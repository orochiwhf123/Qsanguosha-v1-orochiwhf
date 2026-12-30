#ifndef CRASHREPORTER_H
#define CRASHREPORTER_H

#include <QString>

class CrashReporter
{
public:
    static void install();
    static bool startForServer(const QString &game_version);
    static void markCleanExit();
    static void shutdown();

    static bool isActive();
    static void writeLog(const QString &category, const QString &message);
    static void writeEvent(const QString &event, const QString &details);
    static void writeGameState(const QString &state);

private:
    CrashReporter();
};

#endif
