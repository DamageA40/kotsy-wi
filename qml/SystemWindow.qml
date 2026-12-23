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
    function openSystemWindow() {
        OsuWaveEngine.refreshSysStats()
        dlg.show()
        dlg.raise()
    }

    readonly property var summary: {
        try { return JSON.parse(OsuWaveEngine.sysSummaryJson) }
        catch (e) { return { totalRam: "0.0", totalCpu: "0.00", selfPid: "—", cavaPid: "—", cavaRunning: false } }
    }

    readonly property var components: OsuWaveEngine.sysComponents

    Timer {
        interval: 1500
        running: dlg.visible
        repeat: true
        onTriggered: OsuWaveEngine.refreshSysStats()
    }

    Window {
        id: dlg
    readonly property bool isLight: typeof settingsObj !== "undefined" && settingsObj && settingsObj.lightGlobalTheme
        width: 460; height: 590
        color: "transparent"
        title: rootItem.tr("System & Resource Monitor", "Система и ресурсы")
        Component.onCompleted: IslandHelper.applyDialogWindow(dlg)
        onVisibleChanged: if (visible) { OsuWaveEngine.refreshSysStats(); IslandHelper.applyDialogWindow(dlg) }

        Rectangle {
            anchors.fill: parent; radius: 16; color: (dlg.isLight ? "#f1f5f9" : "#0f1219")
            border.color: dlg.isLight ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.12); border.width: 1

            ColumnLayout {
                anchors.fill: parent; anchors.margins: 14; spacing: 11

                // Шапка
                RowLayout {
                    Layout.fillWidth: true; spacing: 10
                    Rectangle {
                        width: 10; height: 10; radius: 5
                        color: settingsObj ? settingsObj.accentColor : "#38bdf8"
                    }
                    Text {
                        text: rootItem.tr("System & Resources", "Система и потребление")
                        color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 15; font.weight: Font.Bold; Layout.fillWidth: true
                    }
                    Rectangle {
                        width: 26; height: 26; radius: 8
                        color: clsMa.containsMouse ? dlg.isLight ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.12) : (dlg.isLight ? "#e2e8f0" : "#181d29")
                        scale: clsMa.pressed ? 0.9 : 1.0
                        Behavior on color { ColorAnimation { duration: Math.round(140 * rootItem.animScale) } }
                        Behavior on scale { NumberAnimation { duration: Math.round(120 * rootItem.animScale) } }
                        Item {
                            anchors.centerIn: parent; width: 10; height: 10
                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: dlg.isLight ? "#334155" : "#cbd5e1"; rotation: 45 }
                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: dlg.isLight ? "#334155" : "#cbd5e1"; rotation: -45 }
                        }
                        MouseArea { id: clsMa; anchors.fill: parent; hoverEnabled: true; onClicked: dlg.hide() }
                    }
                }

                // 3 карточки общей сводки (RAM, CPU, PIDs)
                RowLayout {
                    Layout.fillWidth: true; spacing: 8

                    Rectangle {
                        Layout.fillWidth: true; height: 64; radius: 12; color: dlg.isLight ? "#ffffff" : "#151923"
                        border.color: Qt.rgba(1, 1, 1, 0.08); border.width: 1
                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 10; spacing: 2
                            Text { text: rootItem.tr("TOTAL RAM", "ВСЕГО ОЗУ"); color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 9; font.weight: Font.Bold }
                            Text { text: (rootItem.summary.totalRam || "0.0") + " MB"; color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 15; font.weight: Font.Bold }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true; height: 64; radius: 12; color: dlg.isLight ? "#ffffff" : "#151923"
                        border.color: Qt.rgba(1, 1, 1, 0.08); border.width: 1
                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 10; spacing: 2
                            Text { text: rootItem.tr("TOTAL CPU", "НАГРУЗКА CPU"); color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 9; font.weight: Font.Bold }
                            Text { text: (rootItem.summary.totalCpu || "0.00") + "%"; color: settingsObj ? settingsObj.accentColor : "#38bdf8"; font.pixelSize: 15; font.weight: Font.Bold }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true; height: 64; radius: 12; color: dlg.isLight ? "#ffffff" : "#151923"
                        border.color: Qt.rgba(1, 1, 1, 0.08); border.width: 1
                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 10; spacing: 2
                            Text { text: "PID / CAVA"; color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 9; font.weight: Font.Bold }
                            Text { text: (rootItem.summary.selfPid || "—") + " / " + (rootItem.summary.cavaPid || "—"); color: dlg.isLight ? "#334155" : "#cbd5e1"; font.pixelSize: 13; font.weight: Font.DemiBold }
                        }
                    }
                }

                // Общая сегментированная шкала распределения памяти по модулям
                Rectangle {
                    Layout.fillWidth: true; height: 26; radius: 9; color: dlg.isLight ? "#ffffff" : "#151923"; clip: true
                    border.color: Qt.rgba(1, 1, 1, 0.08); border.width: 1
                    RowLayout {
                        anchors.fill: parent; anchors.margins: 5; spacing: 3
                        Repeater {
                            model: 6
                            Rectangle {
                                required property int index
                                readonly property var itemData: rootItem.components[index] || ({ share: 0, color: "#38bdf8" })
                                visible: itemData.share > 0.01
                                Layout.fillHeight: true
                                Layout.fillWidth: true
                                Layout.preferredWidth: Math.max(1, Math.round(itemData.share * 1000))
                                Layout.minimumWidth: 6
                                radius: 4
                                color: itemData.color
                                Behavior on Layout.preferredWidth { NumberAnimation { duration: Math.round(320 * rootItem.animScale); easing.type: Easing.OutCubic } }
                            }
                        }
                    }
                }

                Text {
                    text: rootItem.tr("MODULE BREAKDOWN", "ПОТРЕБЛЕНИЕ ПО ЭЛЕМЕНТАМ")
                    color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 10; font.weight: Font.Bold
                }

                // Список карточек по каждому модулю
                QQC2.ScrollView {
                    id: sysScroll
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                    contentWidth: availableWidth
                    ColumnLayout {
                        width: sysScroll.availableWidth; spacing: 8
                        Repeater {
                            model: 6
                            delegate: Rectangle {
                                required property int index
                                readonly property var itemData: rootItem.components[index] || ({ name: "", desc: "", ramMb: "0.0", cpuPct: "0.00", share: 0, active: false, color: "#38bdf8" })
                                Layout.fillWidth: true; height: 68; radius: 12
                                color: dlg.isLight ? "#ffffff" : "#151923"
                                border.color: Qt.rgba(1, 1, 1, 0.08); border.width: 1
                                opacity: itemData.active ? 1.0 : 0.65

                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 10; spacing: 6

                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Rectangle {
                                            width: 9; height: 9; radius: 4.5
                                            color: itemData.active ? itemData.color : "#475569"
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 1
                                            Text { text: itemData.name; color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
                                            Text { text: itemData.desc; color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                                        }
                                        ColumnLayout {
                                            spacing: 1
                                            Text { text: itemData.ramMb + " MB"; color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; font.weight: Font.Bold; Layout.alignment: Qt.AlignRight }
                                            Text { text: itemData.cpuPct + "% CPU"; color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 10; Layout.alignment: Qt.AlignRight }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true; height: 4; radius: 2; color: "#1f2534"
                                        Rectangle {
                                            height: parent.height; radius: 2
                                            width: parent.width * Math.min(1.0, Math.max(0.02, itemData.share))
                                            color: itemData.color
                                            Behavior on width { NumberAnimation { duration: Math.round(320 * rootItem.animScale); easing.type: Easing.OutCubic } }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Нижние кнопки действий
                RowLayout {
                    Layout.fillWidth: true; spacing: 8

                    Rectangle {
                        Layout.fillWidth: true; height: 32; radius: 9
                        color: refMa.containsMouse ? "#22293a" : (dlg.isLight ? "#e2e8f0" : "#181d29")
                        border.color: dlg.isLight ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.12); border.width: 1
                        Text { anchors.centerIn: parent; text: rootItem.tr("Refresh", "Обновить"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold }
                        MouseArea { id: refMa; anchors.fill: parent; hoverEnabled: true; onClicked: OsuWaveEngine.refreshSysStats() }
                    }

                    Rectangle {
                        Layout.fillWidth: true; height: 32; radius: 9
                        color: rstMa.containsMouse ? "#22293a" : (dlg.isLight ? "#e2e8f0" : "#181d29")
                        border.color: dlg.isLight ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.12); border.width: 1
                        Text { anchors.centerIn: parent; text: rootItem.tr("Restart Cava", "Перезапуск Cava"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold }
                        MouseArea { id: rstMa; anchors.fill: parent; hoverEnabled: true; onClicked: OsuWaveEngine.restartCava() }
                    }

                    Rectangle {
                        Layout.fillWidth: true; height: 32; radius: 9
                        color: doneSysMa.containsMouse ? Qt.lighter(settingsObj ? settingsObj.accentColor : "#38bdf8", 1.12) : (settingsObj ? settingsObj.accentColor : "#38bdf8")
                        Text { anchors.centerIn: parent; text: rootItem.tr("Done", "Готово"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 11; font.weight: Font.Bold }
                        MouseArea { id: doneSysMa; anchors.fill: parent; hoverEnabled: true; onClicked: dlg.hide() }
                    }
                }
            }
        }
    }
}
