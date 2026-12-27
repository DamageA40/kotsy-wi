#!/usr/bin/env bash
set -euo pipefail

SRC_DIR="${KOTSY_WI_SRC_DIR:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)}"
OUT_DIR="${KOTSY_WI_OUT_DIR:-$HOME/kotsy-wi-release}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/kotsy-wi-release.XXXXXX")"
BUILD_DIR="$WORK/build"
PORTABLE="kotsy-wi-portable"
P="$WORK/$PORTABLE"
APPDIR="$WORK/KotsyWi.AppDir"

cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT

cd "$SRC_DIR"
cmake -S "$SRC_DIR" -B "$BUILD_DIR" -G Ninja -DCMAKE_CXX_COMPILER=clang++ -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$HOME/.local"
cmake --build "$BUILD_DIR" && cmake --install "$BUILD_DIR"

rm -rf "$OUT_DIR"
mkdir -p "$P" "$APPDIR" "$OUT_DIR"

cp "$BUILD_DIR/kotsy-wi" "$P/kotsy-wi.bin"
chmod +x "$P/kotsy-wi.bin"

# Встраиваем tosu (live PP для osu!): берём локальный бинарник, если нет — качаем свежий релиз.
mkdir -p "$P/share/kotsy-wi/tosu"
TOSU_SRC="${KOTSY_WI_TOSU:-}"
if [ -z "$TOSU_SRC" ] || [ ! -f "$TOSU_SRC" ]; then
    for cand in \
        "$HOME/.local/share/kotsy-wi/tosu/tosu" \
        "$HOME/.local/bin/tosu" \
        "$HOME/.local/share/tosu/tosu" \
        "$(command -v tosu 2>/dev/null || true)"; do
        if [ -n "$cand" ] && [ -f "$cand" ]; then TOSU_SRC="$cand"; break; fi
    done
fi
if [ -z "$TOSU_SRC" ] || [ ! -f "$TOSU_SRC" ]; then
    echo "tosu не найден локально, скачиваю последний Linux-релиз с GitHub..."
    TOSU_API=$(curl -fsSL --max-time 30 https://api.github.com/repos/tosuapp/tosu/releases/latest || true)
    TOSU_URL=$(printf '%s' "$TOSU_API" | grep -o '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]*tosu-linux-[^"]*\.zip"' | head -n1 | sed 's/.*"\(https[^"]*\)".*/\1/')
    if [ -z "$TOSU_URL" ]; then
        echo "Ошибка: не удалось найти ссылку на tosu-linux.zip (GitHub API недоступен)." >&2
        exit 1
    fi
    curl -fsSL --max-time 180 -o "$WORK/tosu-linux.zip" "$TOSU_URL"
    mkdir -p "$WORK/tosu-dl"
    if command -v unzip >/dev/null 2>&1; then
        unzip -qo "$WORK/tosu-linux.zip" -d "$WORK/tosu-dl"
    else
        bsdtar -xf "$WORK/tosu-linux.zip" -C "$WORK/tosu-dl"
    fi
    TOSU_SRC=$(find "$WORK/tosu-dl" -type f \( -name 'tosu' -o -name 'tosu-*' \) -size +1M | head -n1 || true)
fi
if [ -z "$TOSU_SRC" ] || [ ! -f "$TOSU_SRC" ]; then
    echo "Ошибка: бинарник tosu не найден для упаковки." >&2
    exit 1
fi
cp "$TOSU_SRC" "$P/share/kotsy-wi/tosu/tosu"
chmod 755 "$P/share/kotsy-wi/tosu/tosu"
echo "tosu bundled: $TOSU_SRC"

# Лаунчер: задаёт локальные библиотеки, плагины, QML и шрифты
cat << 'RUN' > "$P/kotsy-wi"
#!/usr/bin/env bash
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export LD_LIBRARY_PATH="$HERE/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export QT_PLUGIN_PATH="$HERE/plugins"
export QML2_IMPORT_PATH="$HERE/qml"
export QML_IMPORT_PATH="$HERE/qml"
export QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-wayland}"
FC_TMP="/tmp/kotsy-wi-fonts-$UID.conf"
printf '<?xml version="1.0"?><!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd"><fontconfig><dir>%s/share/fonts</dir><cachedir>/tmp/kotsy-wi-fccache-%s</cachedir><match target="font"><edit name="antialias" mode="assign"><bool>true</bool></edit><edit name="rgba" mode="assign"><const>none</const></edit><edit name="hintstyle" mode="assign"><const>hintfull</const></edit></match><alias><family>sans-serif</family><prefer><family>Noto Sans</family><family>DejaVu Sans</family><family>Liberation Sans</family></prefer></alias><alias><family>monospace</family><prefer><family>DejaVu Sans Mono</family></prefer></alias><alias><family>serif</family><prefer><family>DejaVu Serif</family></prefer></alias></fontconfig>\n' "$HERE" "$UID" > "$FC_TMP"
export FONTCONFIG_FILE="$FC_TMP"
exec "$HERE/kotsy-wi.bin" "$@"
RUN
chmod +x "$P/kotsy-wi"

cat << 'QTCONF' > "$P/qt.conf"
[Paths]
Prefix = .
Plugins = plugins
QmlImports = qml
QTCONF

# Поиск каталогов Qt без привязки к конкретному дистрибутиву
# (Fedora: /usr/lib64/qt6, Debian/Ubuntu: /usr/lib/x86_64-linux-gnu/qt6, ...).
detect_qt_dir() {
    local what="$1" tool val d
    if [ "$what" = "plugins" ]; then
        for tool in qtpaths6 qtpaths qpaths6 qpaths; do
            command -v "$tool" >/dev/null 2>&1 || continue
            val=$("$tool" --plugin-dir 2>/dev/null || true)
            [ -n "$val" ] && [ -d "$val" ] && { printf '%s\n' "$val"; return 0; }
        done
        for tool in qmake6 qmake; do
            command -v "$tool" >/dev/null 2>&1 || continue
            val=$("$tool" -query QT_INSTALL_PLUGINS 2>/dev/null || true)
            [ -n "$val" ] && [ -d "$val" ] && { printf '%s\n' "$val"; return 0; }
        done
    else
        for tool in qtpaths6 qtpaths; do
            command -v "$tool" >/dev/null 2>&1 || continue
            val=$("$tool" --qml-dir 2>/dev/null || true)
            [ -n "$val" ] && [ -d "$val" ] && { printf '%s\n' "$val"; return 0; }
        done
        for tool in qmake6 qmake; do
            command -v "$tool" >/dev/null 2>&1 || continue
            val=$("$tool" -query QT_INSTALL_QML 2>/dev/null || true)
            [ -n "$val" ] && [ -d "$val" ] && { printf '%s\n' "$val"; return 0; }
        done
    fi
    for d in "/usr/lib/qt6/$what" "/usr/lib64/qt6/$what" /usr/lib/*-linux-gnu/qt6/$what "/usr/local/lib/qt6/$what"; do
        if [ -d "$d" ]; then printf '%s\n' "$d"; return 0; fi
    done
    return 1
}
QT_PLUGINS=$(detect_qt_dir plugins || true)
QT_QML=$(detect_qt_dir qml || true)
if [ -z "$QT_PLUGINS" ] || [ ! -d "$QT_PLUGINS" ]; then
    echo "Ошибка: не найден каталог плагинов Qt6" >&2
    exit 1
fi
if [ -z "$QT_QML" ] || [ ! -d "$QT_QML" ]; then
    echo "Ошибка: не найден каталог QML Qt6" >&2
    exit 1
fi

# Шрифты внутри релиза (не зависим от системных; пути ищем через fontconfig)
find_font() {
    local pattern="$1" fallback="$2" p="" dir
    if command -v fc-match >/dev/null 2>&1; then
        p=$(fc-match -f '%{file}' "$pattern" 2>/dev/null || true)
        [ -f "$p" ] && { printf '%s\n' "$p"; return 0; }
    fi
    for dir in /usr/share/fonts /usr/local/share/fonts "$HOME/.local/share/fonts" "$HOME/.fonts"; do
        [ -d "$dir" ] || continue
        p=$(find "$dir" -type f -iname "$fallback" -print -quit 2>/dev/null || true)
        [ -f "$p" ] && { printf '%s\n' "$p"; return 0; }
    done
    return 1
}
add_font() {
    local pattern="$1" fallback="$2" dst="$3" src=""
    src=$(find_font "$pattern" "$fallback" || true)
    if [ -n "$src" ] && [ -f "$src" ]; then
        cp "$src" "$P/share/fonts/$dst"
    fi
}
mkdir -p "$P/share/fonts"
add_font "Noto Sans:style=Regular" "NotoSans-Regular.ttf" "00_NotoSans-Regular.ttf"
add_font "Noto Sans:style=Medium" "NotoSans-Medium.ttf" "01_NotoSans-Medium.ttf"
add_font "Noto Sans:style=SemiBold" "NotoSans-SemiBold.ttf" "02_NotoSans-SemiBold.ttf"
add_font "Noto Sans:style=Bold" "NotoSans-Bold.ttf" "03_NotoSans-Bold.ttf"
add_font "DejaVu Sans:style=Book" "DejaVuSans.ttf" "04_DejaVuSans.ttf"
add_font "DejaVu Sans:style=Bold" "DejaVuSans-Bold.ttf" "05_DejaVuSans-Bold.ttf"
add_font "Liberation Sans:style=Regular" "LiberationSans-Regular.ttf" "06_LiberationSans-Regular.ttf"
add_font "Liberation Sans:style=Bold" "LiberationSans-Bold.ttf" "07_LiberationSans-Bold.ttf"
add_font "DejaVu Sans Mono:style=Book" "DejaVuSansMono.ttf" "08_DejaVuSansMono.ttf"
add_font "DejaVu Sans Mono:style=Bold" "DejaVuSansMono-Bold.ttf" "09_DejaVuSansMono-Bold.ttf"
add_font "DejaVu Serif:style=Book" "DejaVuSerif.ttf" "10_DejaVuSerif.ttf"
add_font "DejaVu Serif:style=Bold" "DejaVuSerif-Bold.ttf" "11_DejaVuSerif-Bold.ttf"

# Плагины Qt
mkdir -p "$P/plugins"
for pdir in iconengines imageformats platforms tls wayland-graphics-integration-client wayland-shell-integration; do
    [ -d "$QT_PLUGINS/$pdir" ] && cp -a "$QT_PLUGINS/$pdir" "$P/plugins/"
done

# Только необходимые QML-модули (без тяжёлых org/kde/plasma и WebEngine)
mkdir -p "$P/qml"
for rel in \
    org/kde/kirigami \
    QtCore \
    Qt/labs/animation Qt/labs/folderlistmodel Qt/labs/platform Qt/labs/qmlmodels \
    Qt/labs/settings Qt/labs/sharedimage Qt/labs/StyleKit Qt/labs/synchronizer \
    Qt/labs/wavefrontmesh \
    QtQml \
    QtQuick \
    Qt/test/controls
do
    if [ -e "$QT_QML/$rel" ]; then
        mkdir -p "$P/qml/$(dirname "$rel")"
        cp -a "$QT_QML/$rel" "$P/qml/$rel"
    fi
done

# Собираем зависимости (бинарник + плагины + QML-плагины), исключая только
# базовые системные libc/libstdc++/драйверы GL/Wayland.
mkdir -p "$P/lib"
collect_libs() {
    local lddOut line soname path
    lddOut=$(ldd "$1" 2>/dev/null || true)
    while IFS= read -r line; do
        soname="${line%% *}"
        path="${line#* }"
        [ -f "$path" ] || continue
        case "$soname" in
            libc.so*|libm.so*|libpthread.so*|libdl.so*|librt.so*|ld-linux*|\
            libstdc++*|libgcc_s*|libGL.so*|libGLX*|libGLdispatch*|libEGL*|\
            libGLES*|libwayland-*|libdrm*|libgbm*)
                continue ;;
        esac
        if [ ! -e "$P/lib/$soname" ]; then
            cp -L "$path" "$P/lib/$soname"
        fi
    done < <(printf '%s\n' "$lddOut" | sed -n 's/^[[:space:]]*\([^ ]*\) => \(\/.*\) (.*$/\1 \2/p')
}
collect_libs "$P/kotsy-wi.bin"
while IFS= read -r sofile; do
    collect_libs "$sofile"
done < <(find "$P/plugins" "$P/qml" -type f -name '*.so*')

# Portable tar.gz
tar -czf "$OUT_DIR/kotsy-wi-linux-x86_64-portable.tar.gz" -C "$WORK" "$PORTABLE"

# AppImage
cp -a "$P/." "$APPDIR/"
cp "$P/kotsy-wi" "$APPDIR/AppRun"
chmod +x "$APPDIR/AppRun"

APPDIR="$APPDIR" python3 - << 'PYEOF'
import os, struct, zlib
from pathlib import Path
w = h = 256
raw = bytearray()
for y in range(h):
    raw.append(0)
    for x in range(w):
        dx = abs(x - 127.5); dy = abs(y - 127.5)
        raw.extend((56, 189, 248, 255) if (dx <= 104 and dy <= 104) else (0, 0, 0, 0))
def chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)
png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
appdir = Path(os.environ["APPDIR"])
for p in [appdir / "kotsy-wi.png", appdir / ".DirIcon"]:
    p.write_bytes(png)
PYEOF

cat << 'DESK' > "$APPDIR/kotsy-wi.desktop"
[Desktop Entry]
Type=Application
Name=kotsy!wi
Comment=Wayland Dynamic Island & Gaming HUD
Exec=AppRun
Icon=kotsy-wi
Categories=AudioVideo;Player;
Terminal=false
DESK

APPIMAGETOOL=$(command -v appimagetool || true)
if [ -n "$APPIMAGETOOL" ]; then
    ARCH=x86_64 "$APPIMAGETOOL" --no-appstream "$APPDIR" "$OUT_DIR/kotsy-wi-linux-x86_64.AppImage"
    chmod +x "$OUT_DIR/kotsy-wi-linux-x86_64.AppImage"
else
    echo "Ошибка: appimagetool не найден" >&2
    exit 1
fi

ls -lh "$OUT_DIR"

# Синхронизация чистых исходников виджета в локальное зеркало ~/kotsy-wi-upload.
# В зеркало попадает только виджет (без shell/ и без build-артефактов).
UPLOAD_DIR="${KOTSY_WI_UPLOAD_DIR:-$HOME/kotsy-wi-upload}"
if [ "$UPLOAD_DIR" != "$SRC_DIR" ]; then
    mkdir -p "$UPLOAD_DIR"
    find "$UPLOAD_DIR" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
    mkdir -p "$UPLOAD_DIR/rust/kotsy_core"
    if command -v rsync >/dev/null 2>&1; then
        rsync -a "$SRC_DIR/CMakeLists.txt" "$SRC_DIR/README.md" "$SRC_DIR/package_release.sh" \
            "$SRC_DIR/src" "$SRC_DIR/qml" "$SRC_DIR/assets" "$UPLOAD_DIR/"
        rsync -a "$SRC_DIR/rust/kotsy_core/Cargo.toml" "$SRC_DIR/rust/kotsy_core/Cargo.lock" \
            "$SRC_DIR/rust/kotsy_core/src" "$UPLOAD_DIR/rust/kotsy_core/"
    else
        cp -a "$SRC_DIR/CMakeLists.txt" "$SRC_DIR/README.md" "$SRC_DIR/package_release.sh" "$UPLOAD_DIR/"
        cp -a "$SRC_DIR/src" "$SRC_DIR/qml" "$SRC_DIR/assets" "$UPLOAD_DIR/"
        cp -a "$SRC_DIR/rust/kotsy_core/Cargo.toml" "$SRC_DIR/rust/kotsy_core/Cargo.lock" \
            "$SRC_DIR/rust/kotsy_core/src" "$UPLOAD_DIR/rust/kotsy_core/"
    fi
    echo "Исходники виджета синхронизированы в $UPLOAD_DIR"
fi
