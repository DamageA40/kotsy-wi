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
    function openKeysSettings() { loadBindings(); dlg.show(); dlg.raise() }

    property var bindingsList: []

    function loadBindings() {
        try {
            var arr = JSON.parse(settingsObj && settingsObj.keysBindingsJson ? settingsObj.keysBindingsJson : "[]")
            if (Array.isArray(arr) && arr.length > 0) {
                bindingsList = arr
                return
            }
        } catch (e) {}
        applyKeyCountPreset(4)
    }

    function saveBindings() {
        if (settingsObj) settingsObj.keysBindingsJson = JSON.stringify(bindingsList)
    }

    function applyKeyCountPreset(cnt) {
        var presets = {
            2: [{key:"Z",label:"Z"},{key:"X",label:"X"}],
            4: [{key:"Z",label:"Z"},{key:"M",label:"M"},{key:"D",label:"D"},{key:",",label:","}],
            6: [{key:"S",label:"S"},{key:"D",label:"D"},{key:"F",label:"F"},{key:"J",label:"J"},{key:"K",label:"K"},{key:"L",label:"L"}],
            7: [{key:"S",label:"S"},{key:"D",label:"D"},{key:"F",label:"F"},{key:"Space",label:"SPC"},{key:"J",label:"J"},{key:"K",label:"K"},{key:"L",label:"L"}],
            10:[{key:"A",label:"A"},{key:"S",label:"S"},{key:"D",label:"D"},{key:"F",label:"F"},{key:"V",label:"V"},{key:"N",label:"N"},{key:"J",label:"J"},{key:"K",label:"K"},{key:"L",label:"L"},{key:";",label:";"}]
        }
        bindingsList = presets[cnt] || presets[4]
        saveBindings()
    }

    readonly property var liveKeys: OsuWaveEngine.keysState.length > 0 ? OsuWaveEngine.keysState : bindingsList

    component Card: Rectangle {
        default property alias content: col.data
        Layout.fillWidth: true
        implicitHeight: col.implicitHeight + 22
        radius: 13; color: "#151923"
        border.color: Qt.rgba(1, 1, 1, 0.08); border.width: 1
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
            Text { text: titleText; color: "#ffffff"; font.pixelSize: 12; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
            Text { visible: subText !== ""; text: subText; color: "#8892a6"; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
        }
        Rectangle {
            width: 36; height: 20; radius: 10
            color: checked ? (settingsObj ? settingsObj.accentColor : "#38bdf8") : "#23293a"
            Behavior on color { ColorAnimation { duration: Math.round(140 * rootItem.animScale) } }
            Rectangle {
                width: 14; height: 14; radius: 7; y: 3
                x: checked ? 19 : 3; color: "#ffffff"
                Behavior on x { NumberAnimation { duration: Math.round(140 * rootItem.animScale); easing.type: Easing.OutCubic } }
            }
            MouseArea { anchors.fill: parent; onClicked: toggled(!checked) }
        }
    }

    component InputBox: Rectangle {
        property alias text: inp.text
        property string placeholder: ""
        signal edited(string val)
        height: 28; radius: 8; color: "#1d2230"; border.color: inp.activeFocus ? (settingsObj ? settingsObj.accentColor : "#38bdf8") : Qt.rgba(1, 1, 1, 0.14); border.width: 1
        TextInput {
            id: inp; anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; verticalAlignment: TextInput.AlignVCenter
            color: "#ffffff"; font.pixelSize: 12; clip: true; selectByMouse: true
            onTextEdited: edited(text)
            Text { visible: parent.text === ""; text: placeholder; color: "#64748b"; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter }
        }
    }
    Window {
        id: dlg
        width: 465; height: 650
        color: "transparent"
        title: rootItem.tr("Key Overlay Settings", "Настройки оверлея клавиш")
        Component.onCompleted: IslandHelper.applyDialogWindow(dlg)
        onVisibleChanged: if (visible) { loadBindings(); IslandHelper.applyDialogWindow(dlg) }

        Rectangle {
            anchors.fill: parent; radius: 16; color: "#0f1219"
            border.color: Qt.rgba(1, 1, 1, 0.12); border.width: 1

            ColumnLayout {
                anchors.fill: parent; anchors.margins: 14; spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    Text { text: rootItem.tr("Key Overlay", "Оверлей клавиш"); color: "#ffffff"; font.pixelSize: 15; font.weight: Font.Bold; Layout.fillWidth: true }
                    Rectangle {
                        width: 26; height: 26; radius: 8; color: clsMa.containsMouse ? Qt.rgba(1, 1, 1, 0.12) : "#181d29"
                        Item {
                            anchors.centerIn: parent; width: 10; height: 10
                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: "#cbd5e1"; rotation: 45 }
                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: "#cbd5e1"; rotation: -45 }
                        }
                        MouseArea { id: clsMa; anchors.fill: parent; hoverEnabled: true; onClicked: dlg.hide() }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true; height: 76; radius: 12
                    color: "#0b0e14"; border.color: Qt.rgba(1, 1, 1, 0.10); border.width: 1
                    Row {
                        anchors.centerIn: parent; spacing: 4
                        Repeater {
                            model: rootItem.liveKeys.length > 0 ? rootItem.liveKeys : rootItem.bindingsList
                            Rectangle {
                                required property var modelData
                                width: Math.max(26, Math.min(38, Math.floor(380 / Math.max(1, rootItem.bindingsList.length)) - 4))
                                height: 46; radius: 7
                                color: modelData.pressed ? Qt.alpha(settingsObj ? settingsObj.accentColor : "#38bdf8", 0.26) : "#141824"
                                border.color: modelData.pressed ? (settingsObj ? settingsObj.accentColor : "#ff5c93") : Qt.rgba(1, 1, 1, 0.16)
                                border.width: modelData.pressed ? 1.5 : 1
                                ColumnLayout {
                                    anchors.centerIn: parent; spacing: 1
                                    Text { Layout.alignment: Qt.AlignHCenter; text: modelData.label || modelData.key; color: modelData.pressed ? "#ffffff" : "#e2e8f0"; font.pixelSize: 11; font.weight: Font.Bold }
                                    Text {
                                        visible: settingsObj ? settingsObj.keysCountEnabled : true
                                        Layout.alignment: Qt.AlignHCenter; text: (modelData.count !== undefined ? modelData.count : 0)
                                        color: "#8892a6"; font.pixelSize: 9
                                    }
                                }
                            }
                        }
                    }
                }

                QQC2.ScrollView {
                    id: keysScroll
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                    contentWidth: availableWidth
                    ColumnLayout {
                        width: keysScroll.availableWidth; spacing: 9

                        Card {
                            RowLayout {
                                Layout.fillWidth: true; spacing: 6
                                Text { text: rootItem.tr("Keys count", "Кол-во кнопок"); color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                                Repeater {
                                    model: [2, 4, 6, 7, 10]
                                    Rectangle {
                                        width: 32; height: 24; radius: 7
                                        color: rootItem.bindingsList.length === modelData ? (settingsObj ? settingsObj.accentColor : "#38bdf8") : "#1d2230"
                                        border.color: Qt.rgba(1, 1, 1, 0.12); border.width: 1
                                        Text { anchors.centerIn: parent; text: modelData + "K"; color: "#ffffff"; font.pixelSize: 11; font.weight: Font.Bold }
                                        MouseArea { anchors.fill: parent; onClicked: rootItem.applyKeyCountPreset(modelData) }
                                    }
                                }
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2; columnSpacing: 8; rowSpacing: 6
                                Repeater {
                                    model: rootItem.bindingsList.length
                                    RowLayout {
                                        required property int index
                                        Layout.fillWidth: true; spacing: 5
                                        Text { text: "#" + (index + 1); color: "#8892a6"; font.pixelSize: 11; Layout.minimumWidth: 20 }
                                        InputBox {
                                            Layout.fillWidth: true
                                            text: rootItem.bindingsList[index] ? rootItem.bindingsList[index].key : ""
                                            placeholder: "Key"
                                            onEdited: (v) => {
                                                var arr = rootItem.bindingsList.slice()
                                                arr[index] = { key: v, label: v.toUpperCase() }
                                                rootItem.bindingsList = arr
                                                rootItem.saveBindings()
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Card {
                            ToggleItem {
                                titleText: rootItem.tr("Always active", "Работать постоянно")
                                subText: rootItem.tr("Track keys everywhere (never auto-resets counts)", "Считать клавиши всегда (счётчик не сбрасывается сам)")
                                checked: settingsObj ? settingsObj.keysAlwaysActive : false
                                onToggled: (v) => settingsObj.keysAlwaysActive = v
                            }
                            RowLayout {
                                visible: settingsObj && !settingsObj.keysAlwaysActive
                                Text { text: rootItem.tr("Game processes", "Процессы игр"); color: "#ffffff"; font.pixelSize: 12 }
                                InputBox {
                                    Layout.fillWidth: true
                                    text: settingsObj ? settingsObj.keysProcessList : ""
                                    placeholder: "osu!, cs2, dota2"
                                    onEdited: (v) => settingsObj.keysProcessList = v
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                ToggleItem {
                                    Layout.fillWidth: true
                                    titleText: rootItem.tr("Key press counter", "Счётчик нажатий клавиш")
                                    subText: rootItem.tr("Resets only when exiting target game", "Сбрасывается только при выходе из игры")
                                    checked: settingsObj ? settingsObj.keysCountEnabled : true
                                    onToggled: (v) => settingsObj.keysCountEnabled = v
                                }
                                Rectangle {
                                    height: 26; radius: 7; width: rstK.implicitWidth + 14
                                    color: rstKMa.containsMouse ? "#ef4444" : "#1d2230"
                                    border.color: Qt.rgba(1, 1, 1, 0.14); border.width: 1
                                    Text { id: rstK; anchors.centerIn: parent; text: rootItem.tr("Reset", "Сброс"); color: "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold }
                                    MouseArea { id: rstKMa; anchors.fill: parent; hoverEnabled: true; onClicked: OsuWaveEngine.resetKeysCounts() }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true; height: 34; radius: 9
                    color: okKMa.containsMouse ? Qt.lighter(settingsObj ? settingsObj.accentColor : "#38bdf8", 1.12) : (settingsObj ? settingsObj.accentColor : "#38bdf8")
                    Text { anchors.centerIn: parent; text: rootItem.tr("Done", "Готово"); color: "#ffffff"; font.pixelSize: 12; font.weight: Font.Bold }
                    MouseArea { id: okKMa; anchors.fill: parent; hoverEnabled: true; onClicked: dlg.hide() }
                }
            }
        }
    }
}
