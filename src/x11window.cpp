#include "x11window.h"

#include <QByteArray>
#include <QRegularExpression>
#include <QStringList>

#ifdef KOTSY_HAVE_X11
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <cstring>
#include <vector>
#endif

namespace {

#ifdef KOTSY_HAVE_X11
QByteArray readProperty(Display *dpy, Window w, Atom prop, Atom reqType, unsigned long maxLen = 4096)
{
    Atom actualType = None;
    int actualFormat = 0;
    unsigned long nitems = 0;
    unsigned long bytesAfter = 0;
    unsigned char *data = nullptr;
    if (XGetWindowProperty(dpy, w, prop, 0, maxLen, False, reqType, &actualType, &actualFormat,
                           &nitems, &bytesAfter, &data) != Success || !data) {
        return {};
    }
    QByteArray out;
    if (actualFormat == 8) {
        out = QByteArray(reinterpret_cast<const char *>(data), static_cast<int>(nitems));
    } else if (actualFormat == 32) {
        out = QByteArray(reinterpret_cast<const char *>(data), static_cast<int>(nitems * sizeof(long)));
    }
    XFree(data);
    return out;
}

QString windowTitle(Display *dpy, Window w, Atom netWmName, Atom utf8String)
{
    QByteArray raw = readProperty(dpy, w, netWmName, utf8String, 1024);
    if (raw.isEmpty()) raw = readProperty(dpy, w, netWmName, AnyPropertyType, 1024);
    if (!raw.isEmpty() && raw.startsWith("_NET_WM_NAME")) {
        const int eq = raw.indexOf('=');
        if (eq >= 0) raw = raw.mid(eq + 1);
    }
    if (raw.isEmpty()) {
        char *name = nullptr;
        if (XFetchName(dpy, w, &name) && name) {
            const QString out = QString::fromLocal8Bit(name);
            XFree(name);
            return out;
        }
        return {};
    }
    // Some WMs convert the value; strip surrounding whitespace/NULs.
    int end = raw.size();
    while (end > 0 && (raw.at(end - 1) == '\0' || raw.at(end - 1) == ' ' || raw.at(end - 1) == '\n')) --end;
    return QString::fromUtf8(raw.constData(), end).trimmed();
}

QString windowClass(Display *dpy, Window w)
{
    XClassHint hint{};
    QString out;
    if (XGetClassHint(dpy, w, &hint)) {
        if (hint.res_name) out += QString::fromLocal8Bit(hint.res_name);
        if (hint.res_class) {
            if (!out.isEmpty()) out += QLatin1Char(' ');
            out += QString::fromLocal8Bit(hint.res_class);
        }
        if (hint.res_name) XFree(hint.res_name);
        if (hint.res_class) XFree(hint.res_class);
    }
    return out.trimmed();
}

void collectWindows(Display *dpy, Window root, int depth, QList<Window> &out)
{
    if (depth > 4) return;
    Window rootRet = 0;
    Window parentRet = 0;
    Window *children = nullptr;
    unsigned int count = 0;
    if (!XQueryTree(dpy, root, &rootRet, &parentRet, &children, &count)) return;
    for (unsigned int i = 0; i < count; ++i) {
        const Window w = children[i];
        out.append(w);
        collectWindows(dpy, w, depth + 1, out);
    }
    if (children) XFree(children);
}

QList<Window> clientWindows(Display *dpy, Atom netClientList)
{
    QList<Window> windows;
    const Window root = DefaultRootWindow(dpy);
    const QByteArray raw = readProperty(dpy, root, netClientList, XA_WINDOW, 4096);
    if (!raw.isEmpty()) {
        const int count = raw.size() / static_cast<int>(sizeof(long));
        const auto *vals = reinterpret_cast<const unsigned long *>(raw.constData());
        for (int i = 0; i < count; ++i) {
            if (vals[i] != 0) windows.append(static_cast<Window>(vals[i]));
        }
    }
    if (windows.isEmpty()) collectWindows(dpy, root, 0, windows);
    return windows;
}

bool isDiscordLabel(const QString &s)
{
    const QString low = s.toLower();
    return low.contains(QLatin1String("discord")) || low.contains(QLatin1String("vesktop")) ||
           low.contains(QLatin1String("armcord")) || low.contains(QLatin1String("equibop")) ||
           low.contains(QLatin1String("legcord")) || low.contains(QLatin1String("webcord"));
}
#endif

} // namespace

QString kotsyX11OsuWindowTitle()
{
#ifdef KOTSY_HAVE_X11
    Display *dpy = XOpenDisplay(nullptr);
    if (!dpy) return {};
    const Atom netClientList = XInternAtom(dpy, "_NET_CLIENT_LIST", True);
    const Atom netWmName = XInternAtom(dpy, "_NET_WM_NAME", True);
    const Atom utf8String = XInternAtom(dpy, "UTF8_STRING", True);
    static const QRegularExpression rx(QStringLiteral("osu!\\s*-\\s*(.+)$"));

    QString found;
    const QList<Window> windows = clientWindows(dpy, netClientList);
    for (Window w : windows) {
        const QString cls = windowClass(dpy, w).toLower();
        const QString title = windowTitle(dpy, w, netWmName, utf8String);
        const bool osuClass = cls.contains(QLatin1String("osu!.exe")) || cls.contains(QLatin1String("osu!")) ||
                              cls.contains(QLatin1String("osu"));
        if (!osuClass && !title.contains(QLatin1String("osu!"), Qt::CaseInsensitive)) continue;
        const auto m = rx.match(title);
        if (m.hasMatch()) {
            found = QStringLiteral("osu! - ") + m.captured(1).trimmed();
            break;
        }
    }
    XCloseDisplay(dpy);
    return found;
#else
    return {};
#endif
}

bool kotsyX11ActivateDiscordWindow()
{
#ifdef KOTSY_HAVE_X11
    Display *dpy = XOpenDisplay(nullptr);
    if (!dpy) return false;
    const Atom netClientList = XInternAtom(dpy, "_NET_CLIENT_LIST", True);
    const Atom netWmName = XInternAtom(dpy, "_NET_WM_NAME", True);
    const Atom utf8String = XInternAtom(dpy, "UTF8_STRING", True);
    Window target = 0;
    const QList<Window> windows = clientWindows(dpy, netClientList);
    // First pass: match WM_CLASS only (avoids focusing a browser tab titled Discord).
    for (Window w : windows) {
        if (isDiscordLabel(windowClass(dpy, w))) { target = w; break; }
    }
    if (!target) {
        for (Window w : windows) {
            const QString cls = windowClass(dpy, w);
            if (!cls.isEmpty()) continue;
            const QString title = windowTitle(dpy, w, netWmName, utf8String);
            if (isDiscordLabel(title)) { target = w; break; }
        }
    }
    if (!target) {
        XCloseDisplay(dpy);
        return false;
    }
    const Window root = DefaultRootWindow(dpy);
    // Unminimize (best effort) and raise.
    XMapRaised(dpy, target);
    const Atom netActive = XInternAtom(dpy, "_NET_ACTIVE_WINDOW", False);
    XEvent ev{};
    ev.xclient.type = ClientMessage;
    ev.xclient.serial = 0;
    ev.xclient.send_event = True;
    ev.xclient.display = dpy;
    ev.xclient.window = target;
    ev.xclient.message_type = netActive;
    ev.xclient.format = 32;
    ev.xclient.data.l[0] = 2; // pager/source indication
    ev.xclient.data.l[1] = CurrentTime;
    ev.xclient.data.l[2] = 0;
    XSendEvent(dpy, root, False, SubstructureRedirectMask | SubstructureNotifyMask, &ev);
    XRaiseWindow(dpy, target);
    XFlush(dpy);
    XSync(dpy, False);
    XCloseDisplay(dpy);
    return true;
#else
    return false;
#endif
}
