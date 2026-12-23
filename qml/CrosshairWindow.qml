import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import KotsyWi

Item {
    id: rootItem
    property var settingsObj: null
    readonly property real animScale: settingsObj ? (settingsObj.animMode === 0 ? 0.0 : (settingsObj.animMode === 2 ? (10.0 / Math.max(2, settingsObj.animCustomSpeed || 10)) : 1.0)) : 1.0
    readonly property bool isRu: settingsObj && settingsObj.lang === "ru"
    function tr(en, ru) { return isRu ? ru : en }
    function openCrosshairSettings() { dlg.show(); dlg.raise() }

    function applyPreset(name) {
        if (!settingsObj) return
        if (name === "dot") {
            settingsObj.crosshairLength = 0; settingsObj.crosshairThickness = 2; settingsObj.crosshairGap = 0
            settingsObj.crosshairDotSize = 4; settingsObj.crosshairOutline = 1; settingsObj.crosshairTStyle = false
        } else if (name === "pro") {
            settingsObj.crosshairLength = 6; settingsObj.crosshairThickness = 2; settingsObj.crosshairGap = 3
            settingsObj.crosshairDotSize = 0; settingsObj.crosshairOutline = 1; settingsObj.crosshairTStyle = false
        } else if (name === "tstyle") {
            settingsObj.crosshairLength = 7; settingsObj.crosshairThickness = 2; settingsObj.crosshairGap = 3
            settingsObj.crosshairDotSize = 0; settingsObj.crosshairOutline = 1; settingsObj.crosshairTStyle = true
        } else if (name === "classic") {
            settingsObj.crosshairLength = 10; settingsObj.crosshairThickness = 2; settingsObj.crosshairGap = 4
            settingsObj.crosshairDotSize = 2; settingsObj.crosshairOutline = 1; settingsObj.crosshairTStyle = false
        } else if (name === "mini") {
            settingsObj.crosshairLength = 4; settingsObj.crosshairThickness = 2; settingsObj.crosshairGap = 2
            settingsObj.crosshairDotSize = 0; settingsObj.crosshairOutline = 1; settingsObj.crosshairTStyle = false
        }
    }

    component Card: Rectangle {
        default property alias content: col.data
        Layout.fillWidth: true
        implicitHeight: col.implicitHeight + 22
        radius: 13; color: dlg.isLight ? "#ffffff" : "#151923"
        border.color: Qt.rgba(1, 1, 1, 0.09); border.width: 1
        ColumnLayout { id: col; anchors.fill: parent; anchors.margins: 11; spacing: 9 }
    }

    component ToggleItem: RowLayout {
        property string titleText: ""
        property string subText: ""
        property bool checked: false
        signal toggled(bool val)
        Layout.fillWidth: true; spacing: 10
        ColumnLayout {
            Layout.fillWidth: true; spacing: 2
            Text { text: titleText; color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
            Text { visible: subText !== ""; text: subText; color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
        }
        Rectangle {
            width: 36; height: 20; radius: 10
            color: checked ? (settingsObj ? settingsObj.accentColor : "#38bdf8") : ((dlg.isLight ? "#cbd5e1" : "#23293a"))
            Behavior on color { ColorAnimation { duration: Math.round(140 * rootItem.animScale) } }
            Rectangle {
                width: 14; height: 14; radius: 7; y: 3
                x: checked ? 19 : 3; color: dlg.isLight ? "#0f172a" : "#ffffff"
                Behavior on x { NumberAnimation { duration: Math.round(140 * rootItem.animScale); easing.type: Easing.OutCubic } }
            }
            MouseArea { anchors.fill: parent; onClicked: toggled(!checked) }
        }
    }

    component SliderItem: RowLayout {
        property string labelText: ""
        property int from: 0
        property int to: 20
        property int step: 1
        property int value: 0
        signal moved(int val)
        Layout.fillWidth: true; spacing: 10
        Text { text: labelText; color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
        Item {
            width: 145; height: 22
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 4; radius: 2; color: dlg.isLight ? "#cbd5e1" : "#23293a"
                Rectangle { height: parent.height; radius: 2; color: settingsObj ? settingsObj.accentColor : "#38bdf8"; width: parent.width * Math.min(1, Math.max(0, (value - from) / Math.max(1, to - from))) }
            }
            Rectangle {
                width: 14; height: 14; radius: 7; anchors.verticalCenter: parent.verticalCenter; color: dlg.isLight ? "#0f172a" : "#ffffff"
                x: (parent.width - width) * Math.min(1, Math.max(0, (value - from) / Math.max(1, to - from)))
            }
            MouseArea {
                anchors.fill: parent
                function upd(mx) {
                    var ratio = Math.min(1, Math.max(0, mx / width))
                    var raw = from + ratio * (to - from)
                    var snapped = Math.round(raw / step) * step
                    moved(Math.min(to, Math.max(from, snapped)))
                }
                onPressed: (m) => upd(m.x)
                onPositionChanged: (m) => { if (pressed) upd(m.x) }
            }
        }
        Text { text: value; color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold; horizontalAlignment: Text.AlignRight; Layout.minimumWidth: 28 }
    }

    component InputBox: Rectangle {
        property alias text: inp.text
        property string placeholder: ""
        signal edited(string val)
        height: 28; radius: 8; color: dlg.isLight ? "#e2e8f0" : "#1d2230"; border.color: inp.activeFocus ? (settingsObj ? settingsObj.accentColor : "#38bdf8") : Qt.rgba(1, 1, 1, 0.09); border.width: 1
        TextInput {
            id: inp; anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; verticalAlignment: TextInput.AlignVCenter
            color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; clip: true; selectByMouse: true
            onTextEdited: edited(text)
            Text { visible: parent.text === ""; text: placeholder; color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter }
        }
    }
    function keyNameFromEvent(e) {
        var k = e.key
        if (k >= Qt.Key_A && k <= Qt.Key_Z) return String.fromCharCode(65 + (k - Qt.Key_A))
        if (k >= Qt.Key_0 && k <= Qt.Key_9) return String.fromCharCode(48 + (k - Qt.Key_0))
        if (k === Qt.Key_Comma) return ","
        if (k === Qt.Key_Period) return "."
        if (k === Qt.Key_Slash) return "/"
        if (k === Qt.Key_Semicolon) return ";"
        if (k === Qt.Key_Apostrophe) return "'"
        if (k === Qt.Key_BracketLeft) return "["
        if (k === Qt.Key_BracketRight) return "]"
        if (k === Qt.Key_Minus) return "-"
        if (k === Qt.Key_Equal) return "="
        if (k === Qt.Key_Backslash) return "\\"
        if (k === Qt.Key_Space) return "Space"
        if (k === Qt.Key_Return || k === Qt.Key_Enter) return "Return"
        if (k === Qt.Key_Tab) return "Tab"
        if (k === Qt.Key_Up) return "Up"
        if (k === Qt.Key_Down) return "Down"
        if (k === Qt.Key_Left) return "Left"
        if (k === Qt.Key_Right) return "Right"
        if (k === Qt.Key_Insert) return "Insert"
        if (k === Qt.Key_Home) return "Home"
        if (k === Qt.Key_End) return "End"
        if (k === Qt.Key_PageUp) return "PageUp"
        if (k === Qt.Key_PageDown) return "PageDown"
        if (k >= Qt.Key_F1 && k <= Qt.Key_F12) return "F" + (1 + (k - Qt.Key_F1))
        if (e.text && e.text.length === 1 && e.text.charCodeAt(0) > 32) return e.text.toUpperCase()
        return ""
    }

    component HotkeyBox: Rectangle {
        id: hkb
        property string value: ""
        property bool capturing: false
        signal captured(string val)
        readonly property color acc: settingsObj ? settingsObj.accentColor : "#38bdf8"
        implicitWidth: 165
        height: 28; radius: 8
        color: capturing ? Qt.alpha(acc, 0.18) : (dlg.isLight ? "#e2e8f0" : "#1d2230")
        border.color: capturing ? acc : (hkbMa.containsMouse ? Qt.alpha(acc, 0.6) : Qt.rgba(1, 1, 1, 0.10))
        border.width: 1
        focus: capturing
        Behavior on color { ColorAnimation { duration: Math.round(110 * rootItem.animScale) } }

        function beginCapture() { capturing = true; forceActiveFocus() }
        function commit(v) { capturing = false; value = v; captured(v) }

        onCapturingChanged: if (!capturing) focus = false

        Keys.onPressed: (event) => {
            if (!capturing) return
            event.accepted = true
            var k = event.key
            if (k === Qt.Key_Shift || k === Qt.Key_Control || k === Qt.Key_Alt || k === Qt.Key_AltGr || k === Qt.Key_Meta) return
            if (k === Qt.Key_Escape) { capturing = false; return }
            if (k === Qt.Key_Backspace || k === Qt.Key_Delete) { commit(""); return }
            var name = rootItem.keyNameFromEvent(event)
            if (name === "") return
            var mods = []
            if (event.modifiers & Qt.AltModifier) mods.push("Alt")
            if (event.modifiers & Qt.ControlModifier) mods.push("Ctrl")
            if (event.modifiers & Qt.ShiftModifier) mods.push("Shift")
            mods.push(name)
            commit(mods.join("+"))
        }

        Text {
            anchors.fill: parent; anchors.leftMargin: 9; anchors.rightMargin: 9
            verticalAlignment: Text.AlignVCenter
            text: hkb.capturing ? rootItem.tr("Press keys...", "Нажмите клавиши...") : hkb.value
            color: hkb.capturing ? hkb.acc : (dlg.isLight ? "#0f172a" : "#ffffff")
            font.pixelSize: 12; font.weight: hkb.capturing ? Font.DemiBold : Font.Normal
            clip: true; elide: Text.ElideRight
        }
        MouseArea {
            id: hkbMa
            anchors.fill: parent; hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: hkb.beginCapture()
        }
    }

    Window {
        id: dlg
    readonly property bool isLight: typeof settingsObj !== "undefined" && settingsObj && settingsObj.lightGlobalTheme
        width: 450; height: 630
        color: "transparent"
        title: rootItem.tr("Crosshair Settings", "Настройки прицела")
        Component.onCompleted: IslandHelper.applyDialogWindow(dlg)
        onVisibleChanged: if (visible) IslandHelper.applyDialogWindow(dlg)

        Rectangle {
            anchors.fill: parent; radius: 16; color: (dlg.isLight ? "#f1f5f9" : "#0f1219")
            border.color: Qt.rgba(1, 1, 1, 0.09); border.width: 1

            ColumnLayout {
                anchors.fill: parent; anchors.margins: 14; spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    Text { text: rootItem.tr("Crosshair Settings", "Настройки прицела"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 15; font.weight: Font.Bold; Layout.fillWidth: true }
                    Rectangle {
                        width: 26; height: 26; radius: 8; color: clsMa.containsMouse ? Qt.rgba(1, 1, 1, 0.09) : (dlg.isLight ? "#ffffff" : "#151923")
                        Text { anchors.centerIn: parent; text: "✕"; color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 11; font.weight: Font.Bold }
                        MouseArea { id: clsMa; anchors.fill: parent; hoverEnabled: true; onClicked: dlg.hide() }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true; height: 82; radius: 12
                    color: (dlg.isLight ? "#f1f5f9" : "#0b0e14"); border.color: Qt.rgba(1, 1, 1, 0.09); border.width: 1
                    Item {
                        anchors.centerIn: parent; width: 64; height: 64
                        opacity: settingsObj ? settingsObj.crosshairAlpha : 1
                        Rectangle {
                            visible: settingsObj && settingsObj.crosshairLength > 0
                            width: settingsObj.crosshairLength + settingsObj.crosshairOutline * 2
                            height: settingsObj.crosshairThickness + settingsObj.crosshairOutline * 2
                            x: 32 - settingsObj.crosshairGap - settingsObj.crosshairLength - settingsObj.crosshairOutline
                            y: 32 - Math.floor(settingsObj.crosshairThickness / 2) - settingsObj.crosshairOutline
                            color: settingsObj.crosshairColor; border.width: settingsObj.crosshairOutline; border.color: "#000"
                        }
                        Rectangle {
                            visible: settingsObj && settingsObj.crosshairLength > 0
                            width: settingsObj.crosshairLength + settingsObj.crosshairOutline * 2
                            height: settingsObj.crosshairThickness + settingsObj.crosshairOutline * 2
                            x: 32 + settingsObj.crosshairGap - settingsObj.crosshairOutline
                            y: 32 - Math.floor(settingsObj.crosshairThickness / 2) - settingsObj.crosshairOutline
                            color: settingsObj.crosshairColor; border.width: settingsObj.crosshairOutline; border.color: "#000"
                        }
                        Rectangle {
                            visible: settingsObj && settingsObj.crosshairLength > 0 && !settingsObj.crosshairTStyle
                            width: settingsObj.crosshairThickness + settingsObj.crosshairOutline * 2
                            height: settingsObj.crosshairLength + settingsObj.crosshairOutline * 2
                            x: 32 - Math.floor(settingsObj.crosshairThickness / 2) - settingsObj.crosshairOutline
                            y: 32 - settingsObj.crosshairGap - settingsObj.crosshairLength - settingsObj.crosshairOutline
                            color: settingsObj.crosshairColor; border.width: settingsObj.crosshairOutline; border.color: "#000"
                        }
                        Rectangle {
                            visible: settingsObj && settingsObj.crosshairLength > 0
                            width: settingsObj.crosshairThickness + settingsObj.crosshairOutline * 2
                            height: settingsObj.crosshairLength + settingsObj.crosshairOutline * 2
                            x: 32 - Math.floor(settingsObj.crosshairThickness / 2) - settingsObj.crosshairOutline
                            y: 32 + settingsObj.crosshairGap - settingsObj.crosshairOutline
                            color: settingsObj.crosshairColor; border.width: settingsObj.crosshairOutline; border.color: "#000"
                        }
                        Rectangle {
                            visible: settingsObj && settingsObj.crosshairDotSize > 0
                            width: settingsObj.crosshairDotSize + settingsObj.crosshairOutline * 2
                            height: settingsObj.crosshairDotSize + settingsObj.crosshairOutline * 2
                            x: 32 - Math.floor(settingsObj.crosshairDotSize / 2) - settingsObj.crosshairOutline
                            y: 32 - Math.floor(settingsObj.crosshairDotSize / 2) - settingsObj.crosshairOutline
                            color: settingsObj.crosshairColor; border.width: settingsObj.crosshairOutline; border.color: "#000"
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    Repeater {
                        model: [
                            { id: "dot", label: rootItem.tr("Dot", "Точка") },
                            { id: "tstyle", label: rootItem.tr("T-Shape", "Т-прицел") },
                            { id: "mini", label: rootItem.tr("Mini", "Мини") },
                            { id: "classic", label: rootItem.tr("Classic", "Классика") }
                        ]
                        Rectangle {
                            Layout.fillWidth: true; height: 26; radius: 8
                            color: pMa.containsMouse ? (settingsObj ? settingsObj.accentColor : "#38bdf8") : (dlg.isLight ? "#ffffff" : "#151923")
                            border.color: Qt.rgba(1, 1, 1, 0.09); border.width: 1
                            Text { anchors.centerIn: parent; text: modelData.label; color: pMa.containsMouse ? "#ffffff" : "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold }
                            MouseArea { id: pMa; anchors.fill: parent; hoverEnabled: true; onClicked: rootItem.applyPreset(modelData.id) }
                        }
                    }
                }

                QQC2.ScrollView {
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                    ColumnLayout {
                        width: parent.width; spacing: 9

                        Card {
                            ToggleItem {
                                titleText: rootItem.tr("Show crosshair now", "Показывать прицел сейчас")
                                subText: rootItem.tr("Manual toggle or press hotkey", "Ручное включение или по клавише")
                                checked: settingsObj ? settingsObj.crosshairEnabled : false
                                onToggled: (v) => settingsObj.crosshairEnabled = v
                            }
                            RowLayout {
                                Text { text: rootItem.tr("Toggle hotkey", "Сочетание клавиш"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                                HotkeyBox { value: settingsObj ? settingsObj.crosshairHotkey : "Alt+Shift+Return"; onCaptured: (v) => { if (settingsObj) settingsObj.crosshairHotkey = v } }
                            }
                            ToggleItem {
                                titleText: rootItem.tr("Auto-enable on focused window", "Автовключение при фокусе окна")
                                subText: rootItem.tr("Show only when game window is active", "Рендерить только если окно из списка в фокусе")
                                checked: settingsObj ? settingsObj.crosshairAutoByProc : true
                                onToggled: (v) => settingsObj.crosshairAutoByProc = v
                            }
                            RowLayout {
                                visible: settingsObj && settingsObj.crosshairAutoByProc
                                Text { text: rootItem.tr("Process / Window", "Процесс / Окно"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12 }
                                InputBox { Layout.fillWidth: true; text: settingsObj ? settingsObj.crosshairProcs : ""; placeholder: ""; onEdited: (v) => settingsObj.crosshairProcs = v }
                            }
                            ToggleItem {
                                titleText: rootItem.tr("Hide while holding RMB", "Скрывать при зажатой ПКМ")
                                subText: rootItem.tr("Auto-hide during ADS / aiming", "Прятать прицел при прицеливании правой кнопкой")
                                checked: settingsObj ? settingsObj.crosshairHideOnRmb : false
                                onToggled: (v) => settingsObj.crosshairHideOnRmb = v
                            }
                        }

                        Card {
                            RowLayout {
                                Text { text: rootItem.tr("Color", "Цвет"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                                Repeater {
                                    model: ["#00ff66", "#00e5ff", "#ffff00", "#ff3b5c", "#ffffff", "#c084fc"]
                                    Rectangle { width: 20; height: 20; radius: 10; color: modelData; border.color: settingsObj && settingsObj.crosshairColor.toString().toLowerCase() === modelData ? "#ffffff" : "#666"; border.width: 2; MouseArea { anchors.fill: parent; onClicked: settingsObj.crosshairColor = modelData } }
                                }
                                InputBox { implicitWidth: 78; text: settingsObj ? settingsObj.crosshairColor : "#00ff66"; onEdited: (v) => { if (v.length === 7 && v[0] === '#') settingsObj.crosshairColor = v } }
                            }
                            SliderItem { labelText: rootItem.tr("Length", "Длина лучей"); from: 0; to: 24; step: 1; value: settingsObj ? settingsObj.crosshairLength : 8; onMoved: (v) => settingsObj.crosshairLength = v }
                            SliderItem { labelText: rootItem.tr("Thickness", "Толщина"); from: 1; to: 8; step: 1; value: settingsObj ? settingsObj.crosshairThickness : 2; onMoved: (v) => settingsObj.crosshairThickness = v }
                            SliderItem { labelText: rootItem.tr("Gap", "Зазор от центра"); from: 0; to: 20; step: 1; value: settingsObj ? settingsObj.crosshairGap : 3; onMoved: (v) => settingsObj.crosshairGap = v }
                            SliderItem { labelText: rootItem.tr("Center dot", "Точка в центре"); from: 0; to: 6; step: 1; value: settingsObj ? settingsObj.crosshairDotSize : 0; onMoved: (v) => settingsObj.crosshairDotSize = v }
                            SliderItem { labelText: rootItem.tr("Outline", "Обводка"); from: 0; to: 3; step: 1; value: settingsObj ? settingsObj.crosshairOutline : 1; onMoved: (v) => settingsObj.crosshairOutline = v }
                            SliderItem { labelText: rootItem.tr("Alpha (%)", "Прозрачность (%)"); from: 20; to: 100; step: 5; value: settingsObj ? Math.round(settingsObj.crosshairAlpha * 100) : 95; onMoved: (v) => settingsObj.crosshairAlpha = v / 100.0 }
                            ToggleItem { titleText: rootItem.tr("T-Style", "Т-образный прицел"); subText: rootItem.tr("Hide top crosshair bar", "Убрать верхний луч прицела"); checked: settingsObj ? settingsObj.crosshairTStyle : false; onToggled: (v) => settingsObj.crosshairTStyle = v }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true; height: 34; radius: 9
                    color: okMa.containsMouse ? Qt.lighter(settingsObj ? settingsObj.accentColor : "#38bdf8", 1.12) : (settingsObj ? settingsObj.accentColor : "#38bdf8")
                    Text { anchors.centerIn: parent; text: rootItem.tr("Done", "Готово"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; font.weight: Font.Bold }
                    MouseArea { id: okMa; anchors.fill: parent; hoverEnabled: true; onClicked: dlg.hide() }
                }
            }
        }
    }
}
