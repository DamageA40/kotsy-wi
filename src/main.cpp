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

int main(int argc, char *argv[]) {
    if (qEnvironmentVariableIsEmpty("QSG_RENDER_LOOP")) qputenv("QSG_RENDER_LOOP", "threaded");
    QQuickStyle::setStyle(QStringLiteral("Basic"));
    QSurfaceFormat fmt;
    fmt.setSamples(4);
    QSurfaceFormat::setDefaultFormat(fmt);
    QApplication app(argc, argv);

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
    baseFont.setFamily(QStringLiteral("Noto Sans"));
    baseFont.setStyleStrategy(QFont::PreferAntialias);
    baseFont.setHintingPreference(QFont::PreferVerticalHinting);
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
