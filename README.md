# kotsy!wi

Dynamic Island & customizable crosshair overlay for **osu!wave**, **osu!**, and games on Linux Wayland (`C++` / `Qt6` / `QML`). Renders always-on-top over fullscreen windows (`wlr-layer-shell`).

## Highlights
* **Overlay, Dynamic Margins & Free Drag:** Stays above fullscreen apps on KWin, Hyprland, Sway, Wayfire, River, and Labwc, with per-game animated top margins and an experimental free-drag placement mode with grid guides.
* **Music & Game Sync:** MPRIS controls for `osu!wave` plus live map detection, cover art, and auto-pausing timer for `osu!stable` (native/Wine/Winello/Lutris) and `osu!lazer`.
* **Visualizer & Stickers:** Real-time `cava` spectrum (`bars`, `capsules`, `wave`), optional detached mini-player Cava pill, and custom pill stickers (`PNG`, `JPG`, `WEBP`, `SVG`, `GIF`).
* **Crosshair Overlay:** Optional click-through center crosshair with presets, custom geometry/color, global hotkey toggle (`Alt+Shift+Return`), process auto-activation, and auto-hide on right mouse button hold.
* **Keystrokes overlay:** Optional click-through Keystrokes overlay, idk?.
* **PC Usage:** Settings persist in `~/.config/kotsy-wi/config.json` across updates, with instant `EN` / `RU` switching and `~90–130 MB` RAM / `~1.4–1.9%` CPU usage if ALL enabled.

## Quick Run (Prebuilt Releases)
Qt6, Kirigami, LayerShellQt, and Noto Sans / DejaVu Sans fonts are bundled inside both release packages. Only `cava` is required on the host system (`sudo pacman -S cava`, `sudo dnf install cava`, `sudo zypper install cava`, or `sudo apt install cava`).

**AppImage (Recommended):**
```bash
chmod +x kotsy-wi-linux-x86_64.AppImage
./kotsy-wi-linux-x86_64.AppImage
```

**Portable Archive:**
```bash
tar -xzf kotsy-wi-linux-x86_64-portable.tar.gz
./kotsy-wi-portable/kotsy-wi
```

## Build from Source
Install build tools and Qt6/Kirigami development libraries for your distro (`cmake`, `ninja`, `clang`, `qt6-base`, `qt6-declarative`, `layer-shell-qt`, `kirigami`, `cava`), then run:

```bash
cmake -B build -G Ninja -DCMAKE_CXX_COMPILER=clang++ -DCMAKE_BUILD_TYPE=Release
cmake --build build
cmake --install build
```
