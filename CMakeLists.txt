cmake_minimum_required(VERSION 3.21)
project(kotsy_wi VERSION 1.0 LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 REQUIRED COMPONENTS Core Gui Widgets Qml Quick QuickControls2 DBus Network)
find_package(LayerShellQt REQUIRED)
find_package(PkgConfig REQUIRED)
# Optional Xlib support: native osu!stable window title + Discord window focus
# on X11/XWayland without xprop/wmctrl/xdotool. Builds still work on pure Wayland.
pkg_check_modules(X11 IMPORTED_TARGET x11)
qt_standard_project_setup(REQUIRES 6.5)

# Portable Rust core (no external crates): MPRIS selection + osu! parser.
find_program(CARGO_EXECUTABLE cargo REQUIRED)
set(KOTSY_RUST_MANIFEST "${CMAKE_CURRENT_SOURCE_DIR}/rust/kotsy_core/Cargo.toml")
set(KOTSY_RUST_TARGET_DIR "${CMAKE_BINARY_DIR}/rust-target")
set(KOTSY_RUST_LIB "${KOTSY_RUST_TARGET_DIR}/release/libkotsy_core.a")
file(GLOB KOTSY_RUST_SOURCES CONFIGURE_DEPENDS
    "${CMAKE_CURRENT_SOURCE_DIR}/rust/kotsy_core/src/*.rs"
    "${CMAKE_CURRENT_SOURCE_DIR}/rust/kotsy_core/Cargo.toml"
    "${CMAKE_CURRENT_SOURCE_DIR}/rust/kotsy_core/Cargo.lock"
)
add_custom_command(
    OUTPUT "${KOTSY_RUST_LIB}"
    COMMAND "${CARGO_EXECUTABLE}" build --release --offline --locked
            --manifest-path "${KOTSY_RUST_MANIFEST}"
            --target-dir "${KOTSY_RUST_TARGET_DIR}"
    DEPENDS ${KOTSY_RUST_SOURCES}
    COMMENT "Building Rust core (kotsy_core)"
    VERBATIM
)
add_custom_target(kotsy_core_rust DEPENDS "${KOTSY_RUST_LIB}")

qt6_add_executable(kotsy-wi
    src/main.cpp
    src/osuwaveengine.h
    src/osuwaveengine.cpp
    src/islandhelper.h
    src/osudetector.h
    src/osudetector.cpp
    src/x11window.h
    src/x11window.cpp
)

qt6_add_qml_module(kotsy-wi
    URI KotsyWi
    VERSION 1.0
    QML_FILES
        qml/Main.qml
        qml/SettingsWindow.qml
        qml/CrosshairWindow.qml
        qml/SystemWindow.qml
        qml/KeysWindow.qml
        qml/UiEffectOverlay.qml
    RESOURCES
        qml/icons/media-skip-backward.svg
        qml/icons/media-skip-forward.svg
        qml/icons/media-playback-start.svg
        qml/icons/media-playback-pause.svg
)

qt_add_resources(kotsy-wi "kotsyassets"
    PREFIX "/assets"
    BASE "assets"
    FILES
        assets/osu-wave.png
)

target_include_directories(kotsy-wi PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src")
add_dependencies(kotsy-wi kotsy_core_rust)
target_link_libraries(kotsy-wi PRIVATE
    Qt6::Core Qt6::Gui Qt6::Widgets Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus Qt6::Network
    LayerShellQt::Interface
    "${KOTSY_RUST_LIB}" dl pthread m
)
if(X11_FOUND)
    target_compile_definitions(kotsy-wi PRIVATE KOTSY_HAVE_X11=1)
    target_link_libraries(kotsy-wi PRIVATE PkgConfig::X11)
endif()

install(TARGETS kotsy-wi DESTINATION "$ENV{HOME}/.local/bin")

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/shell/CMakeLists.txt")
    add_subdirectory(shell)
endif()
