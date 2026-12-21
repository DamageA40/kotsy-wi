# kotsy!wi

Dynamic Island overlay for **osu!wave** and **osu!** on Linux Wayland (`C++` / `Qt6` / `QML`). Renders always-on-top over fullscreen windows (`wlr-layer-shell`).

## Highlights
* **Overlay:** Stays above fullscreen apps on KWin, Hyprland, Sway, Wayfire, River, and Labwc.
* **Music & Game Sync:** MPRIS controls for `osu!wave` plus live map detection, cover art, and auto-pausing timer for `osu!stable` (native/Wine/Winello/Lutris) and `osu!lazer`.
* **Visualizer & Stickers:** Real-time `cava` spectrum (`bars`, `capsules`, `wave`) and custom pill stickers (`PNG`, `JPG`, `WEBP`, `SVG`, `GIF`).
* **Bilingual UI:** Instant `EN` / `RU` switch in the context menu, averaging `~90–130 MB` RAM and `~0.8–1.3%` CPU.

## Quick Run (Prebuilt Releases)
Qt6, Kirigami, LayerShellQt, and Noto Sans fonts are bundled inside both release packages. Only `cava` is required on the host system (`sudo pacman -S cava`, `sudo dnf install cava`, `sudo zypper install cava`, or `sudo apt install cava`).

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
