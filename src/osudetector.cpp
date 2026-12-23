#include <QStandardPaths>
#include "osudetector.h"
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QRegularExpression>
#include <sys/stat.h>
#include <unistd.h>

#ifdef Q_OS_LINUX
static bool isZombieProcess(const QString &pidStr) {
    QFile statFile(QStringLiteral("/proc/") + pidStr + QStringLiteral("/stat"));
    if (!statFile.open(QIODevice::ReadOnly)) return true;
    const QByteArray data = statFile.readAll();
    const int rparen = data.lastIndexOf(')');
    if (rparen == -1 || rparen + 2 >= data.size()) return true;
    const char state = data.at(rparen + 2);
    return (state == 'Z' || state == 'X');
}

static QString queryLinuxOsuWindowTitle() {
    if (QStandardPaths::findExecutable(QStringLiteral("xprop")).isEmpty()) return {};
    for (const char *dVal : {"1", "0"}) {
        QProcess p;
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        env.insert(QStringLiteral("DISPLAY"), QLatin1String(":") + QLatin1String(dVal));
        p.setProcessEnvironment(env);
        p.start(QStringLiteral("sh"), {QStringLiteral("-c"),
            QStringLiteral("xprop -root _NET_CLIENT_LIST 2>/dev/null | grep -oE '0x[0-9a-f]+' | xargs -r -n1 -I{} xprop -id {} _NET_WM_NAME WM_NAME 2>/dev/null")});
        if (p.waitForFinished(140)) {
            const QString out = QString::fromUtf8(p.readAllStandardOutput());
            static const QRegularExpression rx(QStringLiteral("\"osu!\\s+-\\s+([^\"]+)\""));
            const auto m = rx.match(out);
            if (m.hasMatch()) return QStringLiteral("osu! - ") + m.captured(1);
        }
    }
    return {};
}
#endif

OsuState OsuDetector::poll() {
    OsuState st;

#ifdef Q_OS_LINUX
    QDir procDir(QStringLiteral("/proc"));
    const uid_t myUid = getuid();
    for (const QString &entry : procDir.entryList(QDir::Dirs | QDir::NoDotAndDotDot)) {
        bool ok = false;
        const qint64 pid = entry.toLongLong(&ok);
        if (!ok || pid <= 1) continue;
        struct stat procSt;
        if (::stat((QStringLiteral("/proc/") + entry).toLatin1().constData(), &procSt) != 0 || procSt.st_uid != myUid) continue;
        if (isZombieProcess(entry)) continue;

        QFile commFile(QStringLiteral("/proc/") + entry + QStringLiteral("/comm"));
        const QString comm = commFile.open(QIODevice::ReadOnly) ? QString::fromUtf8(commFile.readAll()).trimmed().toLower() : QString();

        QFile cmdFile(QStringLiteral("/proc/") + entry + QStringLiteral("/cmdline"));
        if (!cmdFile.open(QIODevice::ReadOnly)) continue;
        const QByteArray rawCmd = cmdFile.readAll();
        const QList<QByteArray> args = rawCmd.split('\0');
        const QString firstArg = args.isEmpty() ? QString() : QString::fromUtf8(args.first()).toLower();
        const QString fullCmd = QString::fromUtf8(QByteArray(rawCmd).replace('\0', ' ')).toLower();

        if (fullCmd.contains(QLatin1String("osu-wave")) || fullCmd.contains(QLatin1String("beatloop")) ||
            fullCmd.contains(QLatin1String("wineserver")) || fullCmd.contains(QLatin1String("explorer.exe"))) {
            continue;
        }

        if (comm == QLatin1String("osu!.exe") || firstArg.endsWith(QLatin1String("osu!.exe"))) {
            st.running = true;
            st.clientName = fullCmd.contains(QLatin1String("winello")) ? QStringLiteral("osu!stable (Winello)") : QStringLiteral("osu!stable");
            break;
        }
        if (comm == QLatin1String("osu!") || firstArg.endsWith(QLatin1String("/osu!")) || fullCmd.contains(QLatin1String("sh.ppy.osu"))) {
            st.running = true;
            st.clientName = QStringLiteral("osu!lazer");
            break;
        }
    }

    if (st.running && st.clientName.startsWith(QLatin1String("osu!stable"))) {
        st.windowTitle = queryLinuxOsuWindowTitle();
        st.playing = st.windowTitle.startsWith(QLatin1String("osu! - "));
    }
#elif defined(Q_OS_WIN)
#endif

    return st;
}
