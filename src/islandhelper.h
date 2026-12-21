#pragma once
#include <QObject>
#include <QQuickWindow>
#include <QMargins>
#include <QRegion>
#include <QQmlEngine>
#include <LayerShellQt/Window>

class IslandHelper : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit IslandHelper(QObject *parent = nullptr) : QObject(parent) {}

    Q_INVOKABLE void applyIslandWindow(QQuickWindow *win, bool overFullscreen, int alignMode, int topMargin) {
        if (!win) return;
        win->create();
        if (auto *lsw = LayerShellQt::Window::get(win)) {
            lsw->setLayer(overFullscreen ? LayerShellQt::Window::LayerOverlay : LayerShellQt::Window::LayerTop);
            LayerShellQt::Window::Anchors anchors = LayerShellQt::Window::AnchorTop;
            int leftM = 0, rightM = 0;
            if (alignMode == 0) { anchors |= LayerShellQt::Window::AnchorLeft; leftM = 14; }
            else if (alignMode == 2) { anchors |= LayerShellQt::Window::AnchorRight; rightM = 14; }
            lsw->setAnchors(anchors);
            lsw->setMargins(QMargins(leftM, topMargin, rightM, 0));
            lsw->setExclusiveZone(-1);
            lsw->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
        }
    }

    Q_INVOKABLE void setInputMask(QQuickWindow *win, int x, int y, int w, int h,
                                  bool menuOpen, int mx, int my, int mw, int mh) {
        if (!win) return;
        QRegion reg(x, y, qMax(1, w), qMax(1, h));
        if (menuOpen) {
            reg += QRegion(mx, my, qMax(1, mw), qMax(1, mh));
        }
        win->setMask(reg);
    }

    Q_INVOKABLE void applyDialogWindow(QQuickWindow *win) {
        if (!win) return;
        win->create();
        if (auto *lsw = LayerShellQt::Window::get(win)) {
            lsw->setLayer(LayerShellQt::Window::LayerOverlay);
            lsw->setAnchors({});
            lsw->setExclusiveZone(0);
            lsw->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityOnDemand);
        }
    }
};
