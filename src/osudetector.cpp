#include <QStandardPaths>
#include "osudetector.h"
#include "x11window.h"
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

static QString parseOsuWindowTitle(const QString &title) {
    static const QRegularExpression rx(QStringLiteral("osu!\\s*-\\s*(.+)$"));
    const auto m = rx.match(title);
    if (!m.hasMatch()) return {};
    return QStringLiteral("osu! - ") + m.captured(1).trimmed();
}

static QString queryLinuxOsuWindowTitleFallback() {
    // Fallback for builds without Xlib: try lightweight X11 helpers if present.
    if (!QStandardPaths::findExecutable(QStringLiteral("wmctrl")).isEmpty()) {
        QProcess p;
        p.start(QStringLiteral("wmctrl"), {QStringLiteral("-l")});
        if (p.waitForFinished(160)) {
            const QString out = QString::fromUtf8(p.readAllStandardOutput());
            static const QRegularExpression lineRx(QStringLiteral("^0x[0-9a-fA-F]+\\s+\\S+\\s+\\S+\\s+(.*)$"));
            for (const QString &line : out.split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
                const auto m = lineRx.match(line.trimmed());
                if (!m.hasMatch()) continue;
                const QString title = parseOsuWindowTitle(m.captured(1));
                if (!title.isEmpty()) return title;
            }
        } else {
            p.kill();
        }
    }
    if (!QStandardPaths::findExecutable(QStringLiteral("xprop")).isEmpty()) {
        QProcess root;
        root.start(QStringLiteral("xprop"), {QStringLiteral("-root"), QStringLiteral("_NET_CLIENT_LIST")});
        if (root.waitForFinished(160)) {
            const QString out = QString::fromUtf8(root.readAllStandardOutput());
            static const QRegularExpression idRx(QStringLiteral("0x[0-9a-fA-F]+"));
            auto it = idRx.globalMatch(out);
            while (it.hasNext()) {
                const QString id = it.next().captured(0);
                QProcess p;
                p.start(QStringLiteral("xprop"), {QStringLiteral("-id"), id,
                                                  QStringLiteral("_NET_WM_NAME"), QStringLiteral("WM_NAME")});
                if (!p.waitForFinished(120)) { p.kill(); continue; }
                const QString props = QString::fromUtf8(p.readAllStandardOutput());
                static const QRegularExpression titleRx(QStringLiteral("=\\s*\"(osu!\\s*-\\s*[^\"]+)\""));
                const auto m = titleRx.match(props);
                if (m.hasMatch()) {
                    const QString title = parseOsuWindowTitle(m.captured(1));
                    if (!title.isEmpty()) return title;
                }
            }
        } else {
            root.kill();
        }
    }
    return {};
}

static QString queryLinuxOsuWindowTitle() {
#ifdef KOTSY_HAVE_X11
    const QString native = kotsyX11OsuWindowTitle();
    if (!native.isEmpty()) return native;
#endif
    return queryLinuxOsuWindowTitleFallback();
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
