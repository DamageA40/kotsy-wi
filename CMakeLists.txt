cmake_minimum_required(VERSION 3.21)
project(kotsy_wi VERSION 1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 REQUIRED COMPONENTS Core Gui Widgets Qml Quick QuickControls2 DBus Network)
find_package(LayerShellQt REQUIRED)
qt_standard_project_setup(REQUIRES 6.5)

qt6_add_executable(kotsy-wi
    src/main.cpp
    src/osuwaveengine.h
    src/osuwaveengine.cpp
    src/islandhelper.h
    src/osudetector.h
    src/osudetector.cpp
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
)

target_include_directories(kotsy-wi PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src")
target_link_libraries(kotsy-wi PRIVATE
    Qt6::Core Qt6::Gui Qt6::Widgets Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus Qt6::Network
    LayerShellQt::Interface
)

install(TARGETS kotsy-wi DESTINATION "$ENV{HOME}/.local/bin")
