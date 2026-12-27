#pragma once
#include <QObject>
#include <QQuickWindow>
#include <QMargins>
#include <QRegion>
#include <QQmlEngine>
#include <LayerShellQt/Window>

class IslandHelper : public QObject {
    Q_OBJECT
    QHash<QQuickWindow*, QRegion> m_lastMaskRegion;
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit IslandHelper(QObject *parent = nullptr) : QObject(parent) {}

    Q_INVOKABLE void applyIslandWindow(QQuickWindow *win, bool overFullscreen, int alignMode, int margin, bool anchorBottom) {
        if (!win) return;
        win->create();
        if (auto *lsw = LayerShellQt::Window::get(win)) {
            lsw->setLayer(overFullscreen ? LayerShellQt::Window::LayerOverlay : LayerShellQt::Window::LayerTop);
            LayerShellQt::Window::Anchors anchors = anchorBottom ? LayerShellQt::Window::AnchorBottom : LayerShellQt::Window::AnchorTop;
            int leftM = 0, rightM = 0;
            if (alignMode == 0) { anchors |= LayerShellQt::Window::AnchorLeft; leftM = 14; }
            else if (alignMode == 2) { anchors |= LayerShellQt::Window::AnchorRight; rightM = 14; }
            lsw->setAnchors(anchors);
            lsw->setMargins(anchorBottom ? QMargins(leftM, 0, rightM, margin) : QMargins(leftM, margin, rightM, 0));
            lsw->setExclusiveZone(-1);
            lsw->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
            win->requestUpdate();
        }
    }

    Q_INVOKABLE void setInputMask(QQuickWindow *win, int x, int y, int w, int h,
                                  bool menuOpen, int mx, int my, int mw, int mh) {
        if (!win) return;
        QRegion reg(x, y, qMax(1, w), qMax(1, h));
        if (menuOpen) {
            reg += QRegion(mx, my, qMax(1, mw), qMax(1, mh));
        }
        if (m_lastMaskRegion.value(win) != reg) { m_lastMaskRegion.insert(win, reg); win->setMask(reg); }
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

    Q_INVOKABLE void applyCrosshairWindow(QQuickWindow *win) {
        if (!win) return;
        win->setFlag(Qt::FramelessWindowHint, true);
        win->setFlag(Qt::WindowTransparentForInput, true);
        win->setFlag(Qt::WindowDoesNotAcceptFocus, true);
        win->setColor(Qt::transparent);
        win->setMask(QRegion(0, 0, 1, 1));
        win->create();
        if (auto *lsw = LayerShellQt::Window::get(win)) {
            lsw->setLayer(LayerShellQt::Window::LayerOverlay);
            lsw->setAnchors({});
            lsw->setExclusiveZone(-1);
            lsw->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
            win->requestUpdate();
            lsw->setScope(QStringLiteral("kotsy-wi-crosshair"));
        }
    }

    Q_INVOKABLE void applyCustomPosWindow(QQuickWindow *win, bool overFullscreen, int leftMargin, int topMargin, bool fullScreenGrid) {
        if (!win) return;
        win->create();
        if (auto *lsw = LayerShellQt::Window::get(win)) {
            lsw->setLayer(overFullscreen ? LayerShellQt::Window::LayerOverlay : LayerShellQt::Window::LayerTop);
            if (fullScreenGrid) {
                LayerShellQt::Window::Anchors a = LayerShellQt::Window::AnchorTop;
                a |= LayerShellQt::Window::AnchorBottom; a |= LayerShellQt::Window::AnchorLeft; a |= LayerShellQt::Window::AnchorRight;
                lsw->setAnchors(a);
                lsw->setMargins(QMargins(0, 0, 0, 0));
            } else {
                LayerShellQt::Window::Anchors a = LayerShellQt::Window::AnchorTop;
                a |= LayerShellQt::Window::AnchorLeft;
                lsw->setAnchors(a);
                lsw->setMargins(QMargins(qMax(0, leftMargin), qMax(0, topMargin), 0, 0));
            }
            lsw->setExclusiveZone(-1);
            lsw->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
        }
    }


    Q_INVOKABLE void applyKeysOverlayWindow(QQuickWindow *win, bool overFullscreen, int rightMargin, int bottomMargin) {
        if (!win) return;
        if (win->isVisible()) win->close();
        win->create();
        if (auto *lsw = LayerShellQt::Window::get(win)) {
            lsw->setLayer(overFullscreen ? LayerShellQt::Window::LayerOverlay : LayerShellQt::Window::LayerTop);
            LayerShellQt::Window::Anchors a = LayerShellQt::Window::AnchorBottom;
            a |= LayerShellQt::Window::AnchorRight;
            lsw->setAnchors(a);
            lsw->setMargins(QMargins(0, 0, qMax(0, rightMargin), qMax(0, bottomMargin)));
            lsw->setExclusiveZone(-1);
            lsw->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
        }
    }

};
