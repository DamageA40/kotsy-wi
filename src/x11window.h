#pragma once

#include <QString>

// Pure Xlib helpers (no xprop/wmctrl/xdotool dependency). They work on X11
// sessions and on XWayland regardless of the Wayland compositor in use.
QString kotsyX11OsuWindowTitle();
bool kotsyX11ActivateDiscordWindow();
