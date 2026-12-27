# kotsy!wi

Dynamic Island & customizable gaming/media HUD for **osu!wave**, **osu!**, and games on Linux Wayland (`C++20` / `Qt 6` / `QML`). Renders always-on-top over fullscreen windows (`wlr-layer-shell`).

## Highlights
* **Overlay, Dynamic Margins & Free Drag:** Stays above fullscreen apps on KWin, Hyprland, Sway, Wayfire, River, and Labwc, with per-game animated top margins and an experimental free-drag placement mode with grid guides.
* **Music & Game Sync:** MPRIS controls for **osu!wave**, Yandex Music, YouTube Music, SoundCloud, Spotify and browser players, plus live map detection, cover art, and auto-pausing timer for `osu!stable` (native/Wine/Winello/Lutris) and `osu!lazer`.
* **Discord Rich Presence:** Shows the current track (or played osu! beatmap) in Discord with album art, a player-style progress bar, track / beatmap buttons, and a configurable output order.
* **Visualizer & Stickers:** Real-time `cava` spectrum (`bars`, `capsules`, `wave`), optional detached mini-player Cava pill, and custom pill stickers (`PNG`, `JPG`, `WEBP`, `SVG`, `GIF`).
* **Crosshair Overlay:** Optional click-through center crosshair with presets, custom geometry/color, global hotkey toggle (`Alt+Shift+Return`), process auto-activation, and auto-hide on right mouse button hold.
* **Keystrokes overlay:** Optional click-through Keystrokes overlay with KPS and IN/AVG timing.
* **PC Usage:** Settings persist in `~/.config/kotsy-wi/config.json` across updates, with instant `EN` / `RU` switching, compact memory footprint, and low CPU usage (measured numbers below).

## Discord Rich Presence
The **Discord RPC** tab in Settings controls music/game presence independently from `osu! Sync`:

* **All MPRIS players:** picks the active player (osu!wave, Yandex Music, YouTube Music, SoundCloud, Spotify, browser tabs) and overrides another player's Rich Presence; it re-asserts its activity every 2 seconds. `osu!` / `osu!lazer` Rich Presence is never touched — while an osu! client is running, kotsy!wi clears its own presence.
* **Card layout:** the activity is published as **Listening to `kotsy!wi`** with a player-style progress bar (elapsed / total time) instead of a countdown. The first two non-empty fields in your configured order become the Discord detail/state lines (title, artist, player, map).
* **Images:** choose the mini-player sticker or a custom image (public `https://` URL or local file). A missing/failed image falls back to the track cover.
* **Buttons:** optional **Listen / Beatmap** buttons when the active track has a URL or a beatmap sync has a map link. Button labels follow the selected UI language (`EN` / `RU`).
* **Linking Discord:** one-time confirmation through Discord's local StreamKit overlay RPC (`client_id 207646673902501888`, scopes `rpc`, `rpc.voice.read`, `rpc.voice.write`). The token is stored locally at `~/.config/kotsy-wi/discord-token.json` with owner-only permissions (`0600`) and is only sent to Discord's local IPC socket. Authorization automatically raises/focuses the Discord window.
* **Local images & envs.sh:** Discord only displays public image URLs, so local covers/icons are uploaded automatically to `https://envs.sh` over HTTPS; the resulting URL is cached in `~/.cache/kotsy-wi/discord-rpc-images.json`. Public `http(s)` URLs are used directly.

## osu! Features
* **Client detector:** detects `osu!stable` (native / Wine / Winello / Lutris) and `osu!lazer` by process, showing the active game badge on the island.
* **Beatmap sync:** reads the `osu!stable` window title and parses the local `Songs` library (`.osu` files) for artist, title, difficulty, stars, BPM, CS/AR/OD/HP, background and beatmap link. Window title reading uses native Xlib on X11/XWayland (no `xprop`/`wmctrl` required) with a command-line fallback for builds without Xlib.
* **Auto-pause:** pauses `osu!wave` automatically when an osu! client starts.
* **Live PP counter (tosu):** collects live PP, FC PP, accuracy, combo, score, mods and star rating during play. **tosu is bundled inside official AppImage and portable releases** and starts automatically only when osu! detection is active and osu! is running; it stops when osu! exits or detection/PP is disabled. If a newer/separate source build has no bundled binary, kotsy!wi can download and install the latest `tosu-linux` release into `~/.local/share/kotsy-wi/tosu/tosu` (override path with `KOTSY_WI_TOSU`). An already running external tosu instance is reused. Its config lives in `~/.config/tosu/tosu.env`.
* **Discord voice mute during maps:** mutes both headphones and microphone via Discord's local RPC while a beatmap is playing (`osu! Sync` tab) and restores your previous mute/deafen state afterwards.

## Additional Dependencies & Bundled Components
Both release packages bundle Qt 6, Kirigami, LayerShellQt, the Qt TLS/network plugins, fonts, and **tosu**. The only host package needed for the full experience is `cava` (audio visualizer):

```bash
sudo pacman -S cava      # Arch
sudo dnf install cava    # Fedora
sudo zypper install cava # openSUSE
sudo apt install cava    # Debian / Ubuntu
```

No desktop-environment-specific helper is required for Discord focus: kotsy!wi uses Hyprland (`hyprctl`), Sway/i3 (`swaymsg`/`i3-msg`), X11/XWayland (native Xlib), KWin scripting, GNOME Shell fallback, or `xdotool`/`wmctrl`/`kdotool` when present. On X11/XWayland, native Xlib handles both `osu!stable` window titles and Discord focus, so `xprop`, `wmctrl` and `xdotool` are optional.

The only network access is:
* `envs.sh` — only when Discord RPC is active and a local cover/icon needs to be uploaded;
* GitHub — only for the optional tosu auto-install fallback (official releases already include tosu);
* `streamkit.discord.com` — one-time Discord OAuth token exchange during linking from the user's own machine.

## Resource Usage
Measured on Linux Wayland (KDE Plasma, 1920×1080, Release build):

| State | RAM (RSS) | CPU |
| --- | --- | --- |
| Idle island (no music, no visualizer) | ~60–85 MB | ~0.2–0.5% |
| Music playback + visualizer + crosshair/keys overlays | ~90–130 MB | ~1.4–1.9% |
| With Live PP while osu! is running | +~15–35 MB for bundled tosu | +~0.3–1.0% |

Actual usage depends on the number of Cava bars/FPS, active overlays, blur/background effects, and whether tosu is running.

## Quick Run (Prebuilt Releases)
Qt 6, Kirigami, LayerShellQt, fonts and tosu are bundled inside both release packages.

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
Install build tools and Qt 6/Kirigami development libraries for your distro (`cmake`, `ninja`, `clang`, `cargo`, `qt6-base`, `qt6-declarative`, `layer-shell-qt`, `kirigami`, `cava`, optional `libx11` development headers for native X11/XWayland support), then run:

```bash
cmake -B build -G Ninja -DCMAKE_CXX_COMPILER=clang++ -DCMAKE_BUILD_TYPE=Release
cmake --build build
cmake --install build
```

To build release archives (AppImage + portable tar.gz) with bundled tosu and sync clean widget sources to `~/kotsy-wi-upload`:

```bash
./package_release.sh
```

`package_release.sh` looks for tosu at `$KOTSY_WI_TOSU`, `~/.local/share/kotsy-wi/tosu/tosu`, `~/.local/bin/tosu`, `~/.local/share/tosu/tosu`, or `PATH`, and otherwise downloads the latest Linux release from GitHub automatically.
