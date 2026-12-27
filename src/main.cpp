#include <QFontDatabase>
#include <QDir>
#include <QFont>
#include <QSurfaceFormat>
#include <QApplication>
#include <QQmlApplicationEngine>
#include <QQuickWindow>
#include <QQuickStyle>
#include <QSystemTrayIcon>
#include <QMenu>
#include <QLocalServer>
#include <QLocalSocket>
#include <QIcon>
#include <QSocketNotifier>
#include <csignal>
#include <fcntl.h>
#include <unistd.h>
#include "osuwaveengine.h"

static int g_signalPipe[2] = {-1, -1};

static void kotsySignalHandler(int) {
    const char b = 1;
    if (g_signalPipe[1] >= 0) {
        const ssize_t n = ::write(g_signalPipe[1], &b, 1);
        (void)n;
    }
}

int main(int argc, char *argv[]) {
    if (qEnvironmentVariableIsEmpty("QSG_RENDER_LOOP")) qputenv("QSG_RENDER_LOOP", "threaded");
    QQuickStyle::setStyle(QStringLiteral("Basic"));
    QSurfaceFormat fmt;
    fmt.setSamples(4);
    QSurfaceFormat::setDefaultFormat(fmt);
    QApplication app(argc, argv);

    if (::pipe(g_signalPipe) == 0) {
        ::fcntl(g_signalPipe[0], F_SETFL, O_NONBLOCK);
        ::fcntl(g_signalPipe[1], F_SETFL, O_NONBLOCK);
        auto *sigNotifier = new QSocketNotifier(g_signalPipe[0], QSocketNotifier::Read, &app);
        QObject::connect(sigNotifier, &QSocketNotifier::activated, &app, []() {
            char buf[32];
            while (::read(g_signalPipe[0], buf, sizeof(buf)) > 0) {}
            QCoreApplication::quit();
        });
        std::signal(SIGTERM, kotsySignalHandler);
        std::signal(SIGINT, kotsySignalHandler);
        std::signal(SIGHUP, kotsySignalHandler);
    }

    const QString appDir = QCoreApplication::applicationDirPath();
    QDir fontDir(appDir + QStringLiteral("/share/fonts"));
    QString loadedFamily;
    if (fontDir.exists()) {
        for (const QString &fn : fontDir.entryList({QStringLiteral("*.ttf"), QStringLiteral("*.otf")}, QDir::Files)) {
            int id = QFontDatabase::addApplicationFont(fontDir.filePath(fn));
            if (id >= 0 && loadedFamily.isEmpty()) {
                const QStringList fams = QFontDatabase::applicationFontFamilies(id);
                if (!fams.isEmpty()) loadedFamily = fams.first();
            }
        }
    }
    QFont baseFont = app.font();
    baseFont.setFamily(loadedFamily.isEmpty() ? QStringLiteral("Noto Sans") : loadedFamily);
    // Grayscale antialiasing looks crisp on translucent/rounded wayland surfaces;
    // subpixel LCD rendering produced colored fringes on small settings text.
    baseFont.setStyleStrategy(QFont::StyleStrategy(QFont::PreferAntialias | QFont::NoSubpixelAntialias));
    baseFont.setHintingPreference(QFont::PreferFullHinting);
    app.setFont(baseFont);

    app.setOrganizationName(QStringLiteral("kotsy"));
    app.setApplicationName(QStringLiteral("kotsy-wi"));
    app.setQuitOnLastWindowClosed(false);

    const QString srvName = QStringLiteral("kotsy-wi-ipc");
    QLocalSocket probe;
    probe.connectToServer(srvName);
    if (probe.waitForConnected(150)) {
        probe.write("toggle");
        probe.waitForBytesWritten(150);
        return 0;
    }

    QLocalServer::removeServer(srvName);
    QLocalServer ipcServer;
    ipcServer.listen(srvName);

    QQmlApplicationEngine engine;
    engine.loadFromModule(QStringLiteral("KotsyWi"), QStringLiteral("Main"));
    if (engine.rootObjects().isEmpty()) return -1;

    if (auto *core = engine.singletonInstance<OsuWaveEngine *>(QStringLiteral("KotsyWi"), QStringLiteral("OsuWaveEngine"))) {
        QObject::connect(&app, &QCoreApplication::aboutToQuit, core, &OsuWaveEngine::shutdown);
    }

    auto *win = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
    if (win && app.arguments().contains(QStringLiteral("--hidden"))) win->hide();

    QObject::connect(&ipcServer, &QLocalServer::newConnection, &app, [&]() {
        if (auto *sock = ipcServer.nextPendingConnection()) {
            sock->deleteLater();
            if (win) win->setVisible(!win->isVisible());
        }
    });

    QSystemTrayIcon tray(QIcon::fromTheme(QStringLiteral("multimedia-player")));
    tray.setToolTip(QStringLiteral("kotsy!wi"));
    QMenu trayMenu;
    QAction *actToggle = trayMenu.addAction(QStringLiteral("Показать / Скрыть остров"));
    QAction *actQuit = trayMenu.addAction(QStringLiteral("Закрыть kotsy!wi"));
    QObject::connect(actToggle, &QAction::triggered, &app, [&]() { if (win) win->setVisible(!win->isVisible()); });
    QObject::connect(actQuit, &QAction::triggered, &app, &QApplication::quit);
    QObject::connect(&tray, &QSystemTrayIcon::activated, &app, [&](QSystemTrayIcon::ActivationReason r) {
        if (r == QSystemTrayIcon::Trigger && win) win->setVisible(!win->isVisible());
    });
    tray.setContextMenu(&trayMenu);
    tray.show();

    return app.exec();
}
