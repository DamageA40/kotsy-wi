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
    QApplication app(argc, argv);
    app.setOrganizationName(QStringLiteral("kotsy"));
    app.setApplicationName(QStringLiteral("kotsy-wi"));
    app.setQuitOnLastWindowClosed(false);
    QQuickStyle::setStyle(QStringLiteral("org.kde.desktop"));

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
