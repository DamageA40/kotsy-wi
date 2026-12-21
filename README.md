# kotsy!wi

Free, customizable Dynamic Island music & game overlay for **osu!wave** and **osu!**, built with **C++ / Qt6 / QML**. Supports Linux Wayland always-on-top over fullscreen apps (Windows & more players planned).

## Features
* **Always-on-top Overlay:** Renders above fullscreen games and windows on Linux Wayland (`wlr-layer-shell`).
* **osu!wave Sync:** Displays cover art, track metadata, progress bar, and playback controls via MPRIS D-Bus.
* **osu! Detection:** Detects running `osu!stable` (native/Wine/Winello/Lutris) and `osu!lazer`, shows active map title, difficulty, background art, and live map timer with auto-pause detection.
* **Cava Audio Visualizer:** Real-time spectrum visualization (`bars`, `capsules`, `wave`) in both collapsed and expanded modes.
* **Mini-Stickers:** Custom PNG, JPG, WEBP, SVG, or animated GIF stickers in the collapsed pill with zoom, crop, radius, and position controls.
* **Idle Customization:** Custom text, solid color, or cropped background image when no music is playing.
* **Bilingual UI:** Instant English / Russian language switch in the right-click context menu.

## Performance & Resource Usage
Lightweight native C++ / Qt6 implementation with on-demand settings loading:
* **Average RAM (PSS):** `~90–130 MB` (including Qt6 Quick scene graph & Cava subprocess)
* **Average CPU:** `~0.8–1.3%` during active 60–120 FPS visualization

## Supported Environments
* **Wayland Compositors:** KDE Plasma (KWin), Hyprland, Sway, Wayfire, River, Labwc (any compositor supporting `wlr-layer-shell`).
* **Audio:** PipeWire or PulseAudio + `cava`.

## Dependencies

**Arch Linux:**
```bash
sudo pacman -S cmake ninja clang qt6-base qt6-declarative layer-shell-qt kirigami cava
```

**Fedora:**
```bash
sudo dnf install cmake ninja-build clang qt6-qtbase-devel qt6-qtdeclarative-devel layer-shell-qt-devel kf6-kirigami-devel cava
```

**openSUSE Tumbleweed:**
```bash
sudo zypper install cmake ninja clang qt6-base-devel qt6-declarative-devel qt6-quickcontrols2-devel layer-shell-qt6-devel kf6-kirigami-devel cava
```

**Ubuntu 24.04+ / Debian Testing:**
```bash
sudo apt install cmake ninja-build clang qt6-base-dev qt6-declarative-dev liblayershellqtinterface-dev kf6-kirigami-dev cava
```

## Build & Install
```bash
cmake -B build -G Ninja -DCMAKE_CXX_COMPILER=clang++ -DCMAKE_BUILD_TYPE=Release
cmake --build build
cmake --install build
```
The compiled binary will be installed to `~/.local/bin/kotsy-wi`.
