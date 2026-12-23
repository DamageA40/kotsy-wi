import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import QtQuick.Dialogs
import KotsyWi 1.0

Window {
    id: dlg
    property var settingsObj
    readonly property real animScale: settingsObj ? (settingsObj.animMode === 0 ? 0.0 : (settingsObj.animMode === 2 ? (10.0 / Math.max(2, settingsObj.animCustomSpeed || 10)) : 1.0)) : 1.0
    readonly property bool isRu: settingsObj && settingsObj.lang === "ru"
    readonly property bool isLight: settingsObj && settingsObj.lightGlobalTheme

    function tr(en, ru) { return isRu ? ru : en }
    property int activeTab: 0
    width: 660; height: 510
    title: tr("kotsy!wi Settings", "Настройки kotsy!wi")
    color: "transparent"
    flags: Qt.FramelessWindowHint
    visible: false

    function openSettings() { OsuWaveEngine.refreshSysStats(); dlg.show(); dlg.raise() }

    Timer {
        interval: 1200; running: dlg.visible && dlg.activeTab === 4; repeat: true; triggeredOnStart: true
        onTriggered: OsuWaveEngine.refreshSysStats()
    }

    FileDialog {
        id: bgFileDialog; title: dlg.tr("Select background image", "Выберите фоновое изображение")
        nameFilters: [dlg.tr("Images (*.png *.jpg *.jpeg *.webp)", "Изображения (*.png *.jpg *.jpeg *.webp)")]
        onAccepted: settingsObj.idleBgImage = selectedFile
    }

    FileDialog {
        id: stickerFileDialog; title: dlg.tr("Select mini-image or sticker", "Выберите мини-изображение или стикер")
        nameFilters: [dlg.tr("Images & Stickers (*.png *.jpg *.jpeg *.webp *.gif *.svg)", "Изображения и стикеры (*.png *.jpg *.jpeg *.webp *.gif *.svg)")]
        onAccepted: settingsObj.miniStickerUrl = selectedFile
    }

    component SectionCard: Rectangle {
        default property alias content: cardCol.data
        Layout.fillWidth: true
        implicitHeight: cardCol.implicitHeight + 24
        radius: 14
        color: dlg.isLight ? "#ffffff" : "#161a24"
        border.color: dlg.isLight ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.12)
        border.width: 1
        ColumnLayout {
            id: cardCol
            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
            anchors.margins: 12; spacing: 11
        }
    }

    component ToggleRow: Item {
        property string titleText
        property string subText: ""
        property bool checked: false
        signal toggled(bool val)
        Layout.fillWidth: true
        implicitHeight: Math.max(24, lblCol.implicitHeight)
        ColumnLayout {
            id: lblCol
            anchors.left: parent.left; anchors.right: swPill.left; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
            spacing: 1
            Text { Layout.fillWidth: true; text: titleText; color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; font.weight: Font.Medium; elide: Text.ElideRight }
            Text { Layout.fillWidth: true; visible: subText !== ""; text: subText; color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 10; elide: Text.ElideRight }
        }
        Rectangle {
            id: swPill
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            width: 38; height: 20; radius: 10
            color: checked ? settingsObj.accentColor : "#23293a"
            Behavior on color { ColorAnimation { duration: Math.round(140 * dlg.animScale) } }
            Rectangle {
                width: 16; height: 16; radius: 8; y: 2
                x: checked ? 20 : 2
                color: dlg.isLight ? "#0f172a" : "#ffffff"
                Behavior on x { NumberAnimation { duration: Math.round(150 * dlg.animScale); easing.type: Easing.OutCubic } }
            }
            MouseArea { anchors.fill: parent; onClicked: toggled(!checked) }
        }
    }

    component SegmentedRow: RowLayout {
        property string labelText
        property var items: []
        property int currentIndex: 0
        signal activated(int idx)
        Layout.fillWidth: true; spacing: 10
        Text { text: labelText; color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; font.weight: Font.Medium; Layout.fillWidth: true }
        Rectangle {
            height: 28; radius: 9; color: dlg.isLight ? "#e2e8f0" : "#0d1017"; border.color: dlg.isLight ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.12); border.width: 1
            implicitWidth: segRow.implicitWidth + 6
            Row {
                id: segRow; anchors.centerIn: parent; spacing: 3
                Repeater {
                    model: items
                    Rectangle {
                        height: 22; radius: 6; width: segLbl.implicitWidth + 14
                        color: currentIndex === index ? settingsObj.accentColor : (segMa.containsMouse ? dlg.isLight ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(1, 1, 1, 0.08) : "transparent")
                        Text { id: segLbl; anchors.centerIn: parent; text: modelData; color: currentIndex === index ? "#ffffff" : "#94a3b8"; font.pixelSize: 11; font.weight: currentIndex === index ? Font.Bold : Font.Normal }
                        MouseArea { id: segMa; anchors.fill: parent; hoverEnabled: true; onClicked: activated(index) }
                    }
                }
            }
        }
    }

    component NumBox: Rectangle {
        id: box
        property int value: 0
        property int from: 0
        property int to: 100
        property int step: 1
        signal modified(int newVal)
        width: 96; height: 28; radius: 8; color: dlg.isLight ? "#e2e8f0" : "#1d2230"; border.color: numInp.activeFocus ? (settingsObj ? settingsObj.accentColor : "#38bdf8") : dlg.isLight ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.14); border.width: 1
        RowLayout {
            anchors.fill: parent; spacing: 0
            Rectangle {
                Layout.preferredWidth: 26; Layout.fillHeight: true; color: "transparent"
                Text { anchors.centerIn: parent; text: "−"; color: dlg.isLight ? "#334155" : "#cbd5e1"; font.pixelSize: 13; font.weight: Font.Bold }
                MouseArea { anchors.fill: parent; onClicked: { var v = Math.max(box.from, box.value - box.step); box.value = v; box.modified(v) } }
            }
            TextInput {
                id: numInp
                Layout.fillWidth: true; Layout.fillHeight: true
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; font.weight: Font.DemiBold
                selectByMouse: true; clip: true
                text: String(box.value)
                validator: IntValidator { bottom: box.from; top: box.to }
                onEditingFinished: {
                    var clean = text.replace(/[^0-9\-]/g, "")
                    var parsed = parseInt(clean, 10)
                    if (isFinite(parsed)) {
                        var clamped = Math.max(box.from, Math.min(box.to, parsed))
                        if (clamped !== box.value) {
                            box.value = clamped
                            box.modified(clamped)
                        }
                    }
                    text = String(box.value)
                }
                Keys.onReturnPressed: focus = false
                Keys.onEnterPressed: focus = false
            }
            Rectangle {
                Layout.preferredWidth: 26; Layout.fillHeight: true; color: "transparent"
                Text { anchors.centerIn: parent; text: "+"; color: dlg.isLight ? "#334155" : "#cbd5e1"; font.pixelSize: 13; font.weight: Font.Bold }
                MouseArea { anchors.fill: parent; onClicked: { var v = Math.min(box.to, box.value + box.step); box.value = v; box.modified(v) } }
            }
        }
    }

    component AccentSlider: RowLayout {
        property string labelText
        property int value: 50
        property int from: 0
        property int to: 100
        property int step: 5
        signal moved(int newVal)
        Layout.fillWidth: true; spacing: 10
        Text { text: labelText; color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; font.weight: Font.Medium; Layout.fillWidth: true }
        Item {
            width: 140; height: 22
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 4; radius: 2; color: dlg.isLight ? "#cbd5e1" : "#23293a"
                Rectangle {
                    height: parent.height; radius: 2; color: settingsObj.accentColor
                    width: parent.width * Math.min(1, Math.max(0, (value - from) / Math.max(1, to - from)))
                }
            }
            Rectangle {
                width: 14; height: 14; radius: 7; anchors.verticalCenter: parent.verticalCenter; color: dlg.isLight ? "#0f172a" : "#ffffff"
                x: (parent.width - width) * Math.min(1, Math.max(0, (value - from) / Math.max(1, to - from)))
            }
            MouseArea {
                anchors.fill: parent
                function updatePos(mx) {
                    var ratio = Math.min(1, Math.max(0, mx / width))
                    var raw = from + ratio * (to - from)
                    var stepped = Math.round(raw / step) * step
                    moved(Math.min(to, Math.max(from, stepped)))
                }
                onPressed: (m) => updatePos(m.x)
                onPositionChanged: (m) => { if (pressed) updatePos(m.x) }
            }
        }
        Text { text: value + "%"; color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold; horizontalAlignment: Text.AlignRight; Layout.minimumWidth: 34 }
    }

    component DarkField: Rectangle {
        property alias text: input.text
        property string placeholder: ""
        signal edited(string val)
        height: 28; radius: 8; color: dlg.isLight ? "#e2e8f0" : "#0d1017"
        border.color: input.activeFocus ? settingsObj.accentColor : dlg.isLight ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.14); border.width: 1
        TextInput {
            id: input
            anchors.fill: parent; anchors.leftMargin: 9; anchors.rightMargin: 9
            verticalAlignment: TextInput.AlignVCenter
            color: dlg.isLight ? "#0f172a" : "#ffffff"; selectionColor: settingsObj.accentColor; selectedTextColor: "#ffffff"
            font.pixelSize: 12; clip: true
            onTextEdited: edited(text)
            Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; text: placeholder; color: dlg.isLight ? "#64748b" : "#64748b"; font.pixelSize: 11; visible: !input.text && !input.activeFocus }
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: 16
        color: dlg.isLight ? "#f1f5f9" : "#11141c"
        border.color: dlg.isLight ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.16)
        border.width: 1

        DragHandler {
            target: null
            onActiveChanged: if (active) dlg.startSystemMove()
        }

        RowLayout {
            anchors.fill: parent; anchors.margins: 14; spacing: 14

        Rectangle {
            Layout.preferredWidth: 164; Layout.fillHeight: true; radius: 14
            color: dlg.isLight ? "#ffffff" : "#151923"; border.color: dlg.isLight ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.12); border.width: 1

            ColumnLayout {
                anchors.fill: parent; anchors.margins: 10; spacing: 5

                RowLayout {
                    Layout.fillWidth: true; Layout.bottomMargin: 8; spacing: 8
                    Rectangle {
                        width: 28; height: 28; radius: 8; color: settingsObj.accentColor
                        Text { anchors.centerIn: parent; text: "k!"; color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 13; font.weight: Font.Bold }
                    }
                    ColumnLayout {
                        spacing: 0
                        Text { text: "kotsy!wi"; color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 14; font.weight: Font.Bold }
                    }
                }

                Repeater {
                    model: [dlg.tr("Island", "Остров"), dlg.tr("Idle", "Без музыки"), dlg.tr("Sticker", "Мини-стикер"), dlg.tr("Visualizer", "Визуализатор"), dlg.tr("osu! Sync", "Синк с osu!"), dlg.tr("Advanced", "Расширенные")]
                    Rectangle {
                        Layout.fillWidth: true; height: 34; radius: 9
                        color: dlg.activeTab === index ? (dlg.isLight ? Qt.alpha(settingsObj.accentColor, 0.16) : Qt.rgba(1, 1, 1, 0.11)) : (navMa.containsMouse ? (dlg.isLight ? Qt.rgba(0, 0, 0, 0.05) : Qt.rgba(1, 1, 1, 0.05)) : "transparent")
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                            Rectangle { width: 3; height: 14; radius: 1.5; color: dlg.activeTab === index ? settingsObj.accentColor : "transparent" }
                            Text { Layout.fillWidth: true; text: modelData; color: dlg.isLight ? "#0f172a" : (dlg.activeTab === index ? "#ffffff" : "#cbd5e1"); font.pixelSize: 12; font.weight: dlg.activeTab === index ? Font.DemiBold : Font.Normal }
                        }
                        MouseArea { id: navMa; anchors.fill: parent; hoverEnabled: true; onClicked: dlg.activeTab = index }
                    }
                }

                Item { Layout.fillHeight: true }

                Rectangle {
                    Layout.fillWidth: true; height: 34; radius: 9
                    color: doneMa.containsMouse ? Qt.lighter(settingsObj.accentColor, 1.12) : settingsObj.accentColor
                    Text { anchors.centerIn: parent; text: dlg.tr("Done", "Готово"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; font.weight: Font.Bold }
                    MouseArea { id: doneMa; anchors.fill: parent; hoverEnabled: true; onClicked: dlg.hide() }
                }
            }
        }

        QQC2.ScrollView {
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true; contentWidth: availableWidth

            StackLayout {
                width: parent.width; currentIndex: dlg.activeTab

                ColumnLayout {
                    spacing: 10
                    SectionCard {
                        Text { text: dlg.tr("Behavior & Position", "Поведение и расположение"); color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        ToggleRow { titleText: dlg.tr("Over fullscreen windows", "Поверх полноэкранных окон"); subText: dlg.tr("Render island above fullscreen games", "Отображать островок поверх игр в фуллскрине"); checked: settingsObj.overFullscreen; onToggled: (v) => settingsObj.overFullscreen = v }
                                                SegmentedRow {
                            labelText: dlg.tr("Animations", "Анимации")
                            items: [dlg.tr("Off", "Без анимации"), dlg.tr("On", "С анимацией"), dlg.tr("Custom", "Кастом")]
                            currentIndex: settingsObj ? settingsObj.animMode : 1
                            onActivated: (i) => { if (settingsObj) settingsObj.animMode = i }
                        }
                        RowLayout {
                            visible: settingsObj && settingsObj.animMode === 2
                            Layout.fillWidth: true; spacing: 8
                            Text { text: dlg.tr("Animation speed (0.1x)", "Скорость анимации (0.1x)"); color: dlg.isLight ? "#334155" : "#cbd5e1"; font.pixelSize: 11; Layout.fillWidth: true }
                            NumBox {
                                from: 3; to: 30; step: 1
                                value: settingsObj ? (settingsObj.animCustomSpeed || 12) : 12
                                onModified: (v) => { if (settingsObj) settingsObj.animCustomSpeed = v }
                            }
                        }
                        SegmentedRow { labelText: dlg.tr("Top alignment", "Позиция сверху"); items: [dlg.tr("Left", "Слева"), dlg.tr("Center", "Центр"), dlg.tr("Right", "Справа")]; currentIndex: settingsObj ? settingsObj.alignMode : 1; onActivated: (i) => settingsObj.alignMode = i }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            Text { text: dlg.tr("Top margin (px)", "Отступ сверху (px)"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            NumBox {
                                from: 0; to: 200
                                value: settingsObj ? (settingsObj.topMargin + settingsObj.panelOffset) : 0
                                onModified: (v) => { settingsObj.topMargin = v; settingsObj.panelOffset = 0 }
                            }
                            Rectangle {
                                id: gmBtn
                                width: 28; height: 28; radius: 8
                                color: gmBtnMa.containsMouse ? Qt.lighter(settingsObj ? settingsObj.accentColor : "#38bdf8", 1.12) : (dlg.isLight ? "#e2e8f0" : "#1d2230")
                                border.color: dlg.isLight ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.14); border.width: 1
                                scale: gmBtnMa.pressed ? 0.90 : (gmBtnMa.containsMouse ? 1.05 : 1.0)
                                Behavior on color { ColorAnimation { duration: Math.round(150 * dlg.animScale) } }
                                Behavior on scale { NumberAnimation { duration: Math.round(150 * dlg.animScale); easing.type: Easing.OutBack } }
                                Canvas {
                                    anchors.centerIn: parent; width: 16; height: 16
                                    rotation: gameMarginPopup.visible ? 90 : 0
                                    Behavior on rotation { NumberAnimation { duration: Math.round(260 * dlg.animScale); easing.type: Easing.OutCubic } }
                                    onPaint: {
                                        var ctx = getContext("2d");
                                        ctx.reset();
                                        ctx.translate(8, 8);
                                        ctx.fillStyle = "#ffffff";
                                        for (var i = 0; i < 8; i++) {
                                            ctx.save();
                                            ctx.rotate(i * Math.PI / 4);
                                            ctx.fillRect(-1.3, -7, 2.6, 3);
                                            ctx.restore();
                                        }
                                        ctx.beginPath();
                                        ctx.arc(0, 0, 5, 0, Math.PI * 2);
                                        ctx.fill();
                                        ctx.globalCompositeOperation = "destination-out";
                                        ctx.beginPath();
                                        ctx.arc(0, 0, 2.2, 0, Math.PI * 2);
                                        ctx.fill();
                                    }
                                }
                                MouseArea {
                                    id: gmBtnMa; anchors.fill: parent; hoverEnabled: true
                                    onClicked: gameMarginPopup.open()
                                }
                            }
                        }
                        ToggleRow {
                            titleText: dlg.tr("Manual drag positioning (Experimental)", "Ручное положение драгом (Эксперимент)")
                            subText: dlg.tr("Disables auto-alignment & per-game offsets; drag island & click Apply", "Отключает автовыравнивание и отступы игр; перетащите и нажмите «Применить»")
                            checked: settingsObj ? settingsObj.manualDragEnabled : false
                            onToggled: (v) => settingsObj.manualDragEnabled = v
                        }
                    }
                    SectionCard {
                        Text { text: dlg.tr("Visual Effects", "Визуальные эффекты"); color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            Text { text: dlg.tr("UI particles", "Эффекты интерфейса"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            Row {
                                spacing: 2
                                Repeater {
                                    model: [
                                        { id: "none", label: dlg.tr("Off", "Выкл") },
                                        { id: "snow", label: dlg.tr("Snow", "Снег") }
                                    ]
                                    Rectangle {
                                        height: 26; radius: 7; width: fxLbl.implicitWidth + 14
                                        color: (settingsObj && settingsObj.uiEffect === modelData.id) ? settingsObj.accentColor : (dlg.isLight ? "#e2e8f0" : "#1d2230")
                                        border.color: Qt.rgba(1, 1, 1, 0.10); border.width: 1
                                        Text { id: fxLbl; anchors.centerIn: parent; text: modelData.label; color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold }
                                        MouseArea { anchors.fill: parent; onClicked: if (settingsObj) settingsObj.uiEffect = modelData.id }
                                    }
                                }
                            }
                            Rectangle {
                                visible: settingsObj && settingsObj.uiEffect !== "none"
                                width: 28; height: 28; radius: 8
                                color: fxBtnMa.containsMouse ? Qt.lighter(settingsObj ? settingsObj.accentColor : "#38bdf8", 1.12) : (dlg.isLight ? "#e2e8f0" : "#1d2230")
                                border.color: dlg.isLight ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.14); border.width: 1
                                Canvas {
                                    anchors.centerIn: parent; width: 16; height: 16
                                    rotation: fxPopup.visible ? 90 : 0
                                    Behavior on rotation { NumberAnimation { duration: Math.round(260 * dlg.animScale); easing.type: Easing.OutCubic } }
                                    onPaint: {
                                        var ctx = getContext("2d"); ctx.reset(); ctx.translate(8, 8); ctx.fillStyle = "#ffffff"
                                        for (var i = 0; i < 8; i++) { ctx.save(); ctx.rotate(i * Math.PI / 4); ctx.fillRect(-1.3, -7, 2.6, 3); ctx.restore() }
                                        ctx.beginPath(); ctx.arc(0, 0, 5, 0, Math.PI * 2); ctx.fill()
                                        ctx.globalCompositeOperation = "destination-out"
                                        ctx.beginPath(); ctx.arc(0, 0, 2.2, 0, Math.PI * 2); ctx.fill()
                                    }
                                }
                                MouseArea { id: fxBtnMa; anchors.fill: parent; hoverEnabled: true; onClicked: fxPopup.open() }
                            }
                        }
                    }
                    SectionCard {
                        Text { text: dlg.tr("Size & Appearance", "Размеры и оформление"); color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        RowLayout {
                            Text { text: dlg.tr("Pill width / height (px)", "Ширина / высота плашки (px)"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            NumBox { from: 180; to: 650; step: 10; value: settingsObj.miniWidth; onModified: (v) => settingsObj.miniWidth = v }
                            NumBox { from: 24; to: 64; step: 2; value: settingsObj.miniHeight; onModified: (v) => settingsObj.miniHeight = v }
                        }
                        RowLayout {
                            Text { text: dlg.tr("Accent color", "Акцентный цвет"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            Repeater {
                                model: ["#ff5c93", "#00e5ff", "#a855f7", "#38bdf8", "#f59e0b", "#10b981"]
                                Rectangle { width: 20; height: 20; radius: 10; color: modelData; border.color: settingsObj.accentColor.toString().toLowerCase() === modelData ? "#ffffff" : "transparent"; border.width: 2; MouseArea { anchors.fill: parent; onClicked: settingsObj.accentColor = modelData } }
                            }
                            DarkField { implicitWidth: 82; text: settingsObj.accentColor; onEdited: (v) => { if (v.length === 7 && v[0] === '#') settingsObj.accentColor = v } }
                        }
                        AccentSlider { labelText: dlg.tr("Cover/background dim", "Затемнение обложки/фона"); from: 0; to: 85; step: 5; value: settingsObj.coverDim; onMoved: (v) => settingsObj.coverDim = v }
                        ToggleRow { titleText: dlg.tr("Mini-controls in pill", "Мини-кнопки в плашке"); subText: dlg.tr("Control playback without expanding", "Управление треком без раскрытия островка"); checked: settingsObj.showMiniControls; onToggled: (v) => settingsObj.showMiniControls = v }
                    }
                }

                ColumnLayout {
                    spacing: 10
                    SectionCard {
                        Text { text: dlg.tr("Idle Text", "Текст в режиме ожидания"); color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        RowLayout {
                            Text { text: dlg.tr("Pill title", "Заголовок в плашке"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            DarkField { implicitWidth: 210; text: settingsObj.idleTitleText; placeholder: "osu!wave"; onEdited: (v) => settingsObj.idleTitleText = v }
                        }
                        RowLayout {
                            Text { text: dlg.tr("Expanded subtitle", "Подзаголовок при раскрытии"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            DarkField { implicitWidth: 210; text: settingsObj.idleSubText; placeholder: dlg.tr("Optional", "Необязательно"); onEdited: (v) => settingsObj.idleSubText = v }
                        }
                    }
                    SectionCard {
                        Text { text: dlg.tr("Idle Background", "Фон при отсутствии музыки"); color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        SegmentedRow { labelText: dlg.tr("Background type", "Тип фона"); items: [dlg.tr("Color", "Цвет"), dlg.tr("Image", "Картинка")]; currentIndex: settingsObj.idleBgMode === "image" ? 1 : 0; onActivated: (i) => settingsObj.idleBgMode = (i === 1 ? "image" : "color") }
                        RowLayout {
                            visible: settingsObj.idleBgMode === "color"
                            Text { text: dlg.tr("Background color", "Цвет подложки"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            Repeater {
                                model: ["#141822", "#090b10", "#1e1b2e", "#102226", "#261420", "#1f242d"]
                                Rectangle { width: 20; height: 20; radius: 10; color: modelData; border.color: settingsObj.idleBgColor.toString().toLowerCase() === modelData ? "#ffffff" : "#444"; border.width: 2; MouseArea { anchors.fill: parent; onClicked: settingsObj.idleBgColor = modelData } }
                            }
                            DarkField { implicitWidth: 82; text: settingsObj.idleBgColor; onEdited: (v) => { if (v.length === 7 && v[0] === '#') settingsObj.idleBgColor = v } }
                        }
                        RowLayout {
                            visible: settingsObj.idleBgMode === "image"
                            DarkField { Layout.fillWidth: true; text: settingsObj.idleBgImage; placeholder: "file:///путь/к/картинке.jpg"; onEdited: (v) => settingsObj.idleBgImage = v }
                            Rectangle {
                                width: 78; height: 28; radius: 8; color: brwMa.containsMouse ? (dlg.isLight ? "#cbd5e1" : "#252b3b") : (dlg.isLight ? "#e2e8f0" : "#1d2230"); border.color: dlg.isLight ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.14); border.width: 1
                                Text { anchors.centerIn: parent; text: dlg.tr("Browse", "Обзор"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold }
                                MouseArea { id: brwMa; anchors.fill: parent; hoverEnabled: true; onClicked: bgFileDialog.open() }
                            }
                        }
                        SegmentedRow {
                            visible: settingsObj.idleBgMode === "image"
                            labelText: dlg.tr("Crop mode", "Режим обрезки")
                            items: [dlg.tr("Fill", "Заполнение"), dlg.tr("Fit", "Вписать")]
                            currentIndex: settingsObj.idleBgFillMode === "fit" ? 1 : 0
                            onActivated: (i) => settingsObj.idleBgFillMode = (i === 1 ? "fit" : "crop")
                        }
                        RowLayout {
                            visible: settingsObj.idleBgMode === "image"
                            Layout.fillWidth: true; spacing: 10
                            Text { text: dlg.tr("Vertical offset", "Смещение по вертикали"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            Item {
                                width: 140; height: 22
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 4; radius: 2; color: dlg.isLight ? "#cbd5e1" : "#23293a"
                                    Rectangle {
                                        height: parent.height; radius: 2; color: settingsObj.accentColor
                                        width: parent.width * (((settingsObj ? settingsObj.idleBgPosY : 0) + 50) / 100.0)
                                    }
                                }
                                Rectangle {
                                    width: 14; height: 14; radius: 7; anchors.verticalCenter: parent.verticalCenter; color: dlg.isLight ? "#0f172a" : "#ffffff"
                                    x: (parent.width - width) * (((settingsObj ? settingsObj.idleBgPosY : 0) + 50) / 100.0)
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    function updateCrop(mx) {
                                        var ratio = Math.min(1, Math.max(0, mx / width))
                                        settingsObj.idleBgPosY = Math.round((ratio * 100 - 50) / 5) * 5
                                    }
                                    onPressed: (m) => updateCrop(m.x)
                                    onPositionChanged: (m) => { if (pressed) updateCrop(m.x) }
                                }
                            }
                            Text { text: ((settingsObj ? settingsObj.idleBgPosY : 0) > 0 ? "+" : "") + (settingsObj ? settingsObj.idleBgPosY : 0) + "%"; color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold; horizontalAlignment: Text.AlignRight; Layout.minimumWidth: 36 }
                        }
                        AccentSlider { labelText: dlg.tr("Background dim", "Затемнение фона"); from: 0; to: 85; step: 5; value: settingsObj.coverDim; onMoved: (v) => settingsObj.coverDim = v }
                    }
                }



                ColumnLayout {
                    spacing: 10
                    SectionCard {
                        Text { text: dlg.tr("Collapsed Pill Sticker / Emoji", "Стикер / эмодзи в свёрнутой плашке"); color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            DarkField { Layout.fillWidth: true; text: settingsObj.miniStickerUrl; placeholder: dlg.tr("Path to PNG / JPG / WEBP / GIF...", "Путь к PNG / WEBP / GIF..."); onEdited: (v) => settingsObj.miniStickerUrl = v }
                            Rectangle {
                                width: 72; height: 28; radius: 8; color: stBrw.containsMouse ? (dlg.isLight ? "#cbd5e1" : "#252b3b") : (dlg.isLight ? "#e2e8f0" : "#1d2230"); border.color: dlg.isLight ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.14); border.width: 1
                                Text { anchors.centerIn: parent; text: dlg.tr("Browse", "Обзор"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold }
                                MouseArea { id: stBrw; anchors.fill: parent; hoverEnabled: true; onClicked: stickerFileDialog.open() }
                            }
                            Rectangle {
                                visible: settingsObj.miniStickerUrl !== ""
                                width: 28; height: 28; radius: 8; color: stClr.containsMouse ? Qt.rgba(0.95, 0.25, 0.35, 0.25) : (dlg.isLight ? "#e2e8f0" : "#1d2230"); border.color: dlg.isLight ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.14); border.width: 1
                                Text { anchors.centerIn: parent; text: "✕"; color: "#fda4af"; font.pixelSize: 11; font.weight: Font.Bold }
                                MouseArea { id: stClr; anchors.fill: parent; hoverEnabled: true; onClicked: settingsObj.miniStickerUrl = "" }
                            }
                        }
                        SegmentedRow {
                            labelText: dlg.tr("Sticker position", "Расположение стикера")
                            items: [dlg.tr("Left", "Слева"), dlg.tr("Right", "Справа")]
                            currentIndex: settingsObj.miniStickerPos === "right" ? 1 : (settingsObj.miniStickerPos === "top" ? 2 : 0)
                            onActivated: (i) => settingsObj.miniStickerPos = (i === 1 ? "right" : (i === 2 ? "top" : "left"))
                        }
                        RowLayout {
                            Text { text: dlg.tr("Sticker size (px)", "Размер области (px)"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            NumBox { from: 16; to: 36; step: 2; value: settingsObj.miniStickerSize; onModified: (v) => settingsObj.miniStickerSize = v }
                        }
                    }
                    SectionCard {
                        visible: settingsObj.miniStickerUrl !== ""
                        Text { text: dlg.tr("Sticker Crop & Scale", "Кадрирование и масштаб стикера"); color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        SegmentedRow {
                            labelText: dlg.tr("Crop mode", "Режим обрезки")
                            items: [dlg.tr("Fit", "Вписать"), dlg.tr("Fill", "Заполнение")]
                            currentIndex: settingsObj.miniStickerFit === "crop" ? 1 : 0
                            onActivated: (i) => settingsObj.miniStickerFit = (i === 1 ? "crop" : "fit")
                        }
                        AccentSlider {
                            labelText: dlg.tr("Zoom", "Масштаб (зум)")
                            from: 50; to: 200; step: 5
                            value: settingsObj.miniStickerZoom
                            onMoved: (v) => settingsObj.miniStickerZoom = v
                        }
                        AccentSlider {
                            labelText: dlg.tr("Corner radius", "Скругление краёв (для JPG)")
                            from: 0; to: 50; step: 5
                            value: settingsObj.miniStickerRadius
                            onMoved: (v) => settingsObj.miniStickerRadius = v
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 10
                            Text { text: dlg.tr("Horizontal offset (X)", "Смещение по горизонтали (X)"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            Item {
                                width: 140; height: 22
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 4; radius: 2; color: dlg.isLight ? "#cbd5e1" : "#23293a"
                                    Rectangle { height: parent.height; radius: 2; color: settingsObj.accentColor; width: parent.width * (((settingsObj ? settingsObj.miniStickerOffsetX : 0) + 50) / 100.0) }
                                }
                                Rectangle {
                                    width: 14; height: 14; radius: 7; anchors.verticalCenter: parent.verticalCenter; color: dlg.isLight ? "#0f172a" : "#ffffff"
                                    x: (parent.width - width) * (((settingsObj ? settingsObj.miniStickerOffsetX : 0) + 50) / 100.0)
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    function upd(mx) { settingsObj.miniStickerOffsetX = Math.round((Math.min(1, Math.max(0, mx / width)) * 100 - 50) / 5) * 5 }
                                    onPressed: (m) => upd(m.x)
                                    onPositionChanged: (m) => { if (pressed) upd(m.x) }
                                }
                            }
                            Text { text: ((settingsObj ? settingsObj.miniStickerOffsetX : 0) > 0 ? "+" : "") + (settingsObj ? settingsObj.miniStickerOffsetX : 0) + "%"; color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold; horizontalAlignment: Text.AlignRight; Layout.minimumWidth: 36 }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 10
                            Text { text: dlg.tr("Vertical offset (Y)", "Смещение по вертикали (Y)"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            Item {
                                width: 140; height: 22
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 4; radius: 2; color: dlg.isLight ? "#cbd5e1" : "#23293a"
                                    Rectangle { height: parent.height; radius: 2; color: settingsObj.accentColor; width: parent.width * (((settingsObj ? settingsObj.miniStickerOffsetY : 0) + 50) / 100.0) }
                                }
                                Rectangle {
                                    width: 14; height: 14; radius: 7; anchors.verticalCenter: parent.verticalCenter; color: dlg.isLight ? "#0f172a" : "#ffffff"
                                    x: (parent.width - width) * (((settingsObj ? settingsObj.miniStickerOffsetY : 0) + 50) / 100.0)
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    function upd(mx) { settingsObj.miniStickerOffsetY = Math.round((Math.min(1, Math.max(0, mx / width)) * 100 - 50) / 5) * 5 }
                                    onPressed: (m) => upd(m.x)
                                    onPositionChanged: (m) => { if (pressed) upd(m.x) }
                                }
                            }
                            Text { text: ((settingsObj ? settingsObj.miniStickerOffsetY : 0) > 0 ? "+" : "") + (settingsObj ? settingsObj.miniStickerOffsetY : 0) + "%"; color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold; horizontalAlignment: Text.AlignRight; Layout.minimumWidth: 36 }
                        }
                    }
                    Item { Layout.fillHeight: true }
                }

                ColumnLayout {
                    spacing: 10
                    SectionCard {
                        Text { text: dlg.tr("Cava Display", "Отображение Cava"); color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        ToggleRow { titleText: dlg.tr("In expanded island", "В раскрытом островке"); checked: settingsObj.cavaEnabled; onToggled: (v) => settingsObj.cavaEnabled = v }
                        ToggleRow { titleText: dlg.tr("In collapsed pill", "В свёрнутой плашке"); checked: settingsObj.miniCavaEnabled; onToggled: (v) => settingsObj.miniCavaEnabled = v }
                        SegmentedRow { labelText: dlg.tr("Pill position", "Позиция в плашке"); items: [dlg.tr("Bottom", "Снизу")]; currentIndex: settingsObj.miniCavaPos === "top" ? 1 : 0; onActivated: (i) => settingsObj.miniCavaPos = (i === 1 ? "top" : "bottom") }
                        SegmentedRow { labelText: dlg.tr("Style", "Стиль"); items: [dlg.tr("Bars", "Столбики"), dlg.tr("Capsules", "Капсулы"), dlg.tr("Wave", "Волна")]; currentIndex: settingsObj.cavaRenderMode === "capsules" ? 1 : (settingsObj.cavaRenderMode === "wave" ? 2 : 0); onActivated: (i) => settingsObj.cavaRenderMode = (i === 1 ? "capsules" : (i === 2 ? "wave" : "bars")) }
                        SegmentedRow { labelText: dlg.tr("Color mode", "Окраска"); items: [dlg.tr("Accent", "Акцент"), dlg.tr("Gradient", "Градиент"), dlg.tr("Rainbow", "Радуга")]; currentIndex: settingsObj.cavaColorMode === "gradient" ? 1 : (settingsObj.cavaColorMode === "rainbow" ? 2 : 0); onActivated: (i) => settingsObj.cavaColorMode = (i === 1 ? "gradient" : (i === 2 ? "rainbow" : "accent")) }
                    }
                    SectionCard {
                        Text { text: dlg.tr("Spectrum Parameters", "Параметры спектра"); color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        AccentSlider { labelText: dlg.tr("Bar opacity", "Прозрачность полос"); from: 10; to: 100; step: 5; value: settingsObj.cavaOpacity; onMoved: (v) => settingsObj.cavaOpacity = v }
                        RowLayout {
                            Text { text: dlg.tr("Bar count", "Количество полос"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            NumBox { from: 16; to: 64; step: 2; value: settingsObj.cavaBars; onModified: (v) => settingsObj.cavaBars = v }
                        }
                        RowLayout {
                            Text { text: dlg.tr("Framerate (FPS)", "Частота кадров (FPS)"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            NumBox { from: 30; to: 144; step: 6; value: settingsObj.cavaFps; onModified: (v) => settingsObj.cavaFps = v }
                        }
                        RowLayout {
                            Text { text: dlg.tr("Sensitivity (%)", "Чувствительность (%)"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            NumBox { from: 40; to: 300; step: 10; value: settingsObj.cavaSensitivity; onModified: (v) => settingsObj.cavaSensitivity = v }
                        }
                        ToggleRow { titleText: dlg.tr("Monstercat smoothing", "Сглаживание Monstercat"); checked: settingsObj.cavaMonstercat; onToggled: (v) => settingsObj.cavaMonstercat = v }
                    }
                }

                ColumnLayout {
                    spacing: 10
                    SectionCard {
                        Text { text: dlg.tr("osu! Integration (stable / lazer / winello)", "Интеграция с osu! (stable / lazer / winello)"); color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        ToggleRow { titleText: dlg.tr("osu! client detector", "Детектор клиента osu!"); subText: dlg.tr("Show active game badge on card", "Показывать значок активной игры в углу карточки"); checked: settingsObj.detectOsuClient; onToggled: (v) => settingsObj.detectOsuClient = v }
                        ToggleRow { titleText: dlg.tr("Sync active beatmap", "Синхронизация текущей карты"); subText: dlg.tr("Display played beatmap instead of osu!wave", "Отображать играемую карту вместо трека osu!wave"); checked: settingsObj.showOsuMapSync; onToggled: (v) => settingsObj.showOsuMapSync = v }
                        ToggleRow { titleText: dlg.tr("Auto-pause osu!wave", "Автопауза osu!wave"); subText: dlg.tr("Pause player when osu! starts", "Ставить плеер на паузу при запуске osu!"); checked: settingsObj.autoPauseOnOsu; onToggled: (v) => settingsObj.autoPauseOnOsu = v }
                    }
                    Item { Layout.fillHeight: true }
                }
                ColumnLayout {
                    spacing: 10
                    SectionCard {
                        Text { text: dlg.tr("Expanded Island Font (5 Presets)", "Шрифт раскрытого виджета (5 вариантов)"); color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 6
                            Repeater {
                                model: [
                                    { label: "Noto Sans", fam: "Noto Sans" },
                                    { label: "DejaVu Sans", fam: "DejaVu Sans" },
                                    { label: "Liberation Sans", fam: "Liberation Sans" },
                                    { label: "Monospace", fam: "monospace" },
                                    { label: "DejaVu Serif", fam: "DejaVu Serif" }
                                ]
                                Rectangle {
                                    Layout.fillWidth: true; height: 34; radius: 9
                                    readonly property bool activeF: settingsObj && settingsObj.expandedFontFamily === modelData.fam
                                    color: activeF ? Qt.alpha(settingsObj.accentColor, 0.22) : (dlg.isLight ? (fMa.containsMouse ? "#e2e8f0" : "#f8fafc") : (fMa.containsMouse ? "#1d2333" : "#151924"))
                                    border.color: activeF ? settingsObj.accentColor : (dlg.isLight ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.10))
                                    border.width: activeF ? 1.4 : 1
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
                                        Text {
                                            Layout.fillWidth: true
                                            text: modelData.label
                                            font.family: modelData.fam
                                            font.pixelSize: 12
                                            font.weight: activeF ? Font.Bold : Font.Normal
                                            color: dlg.isLight ? "#0f172a" : "#ffffff"
                                        }
                                        Text {
                                            text: "01:24 · AaBb"
                                            font.family: modelData.fam
                                            font.pixelSize: 11
                                            color: activeF ? settingsObj.accentColor : "#8892a6"
                                        }
                                    }
                                    MouseArea { id: fMa; anchors.fill: parent; hoverEnabled: true; onClicked: if (settingsObj) settingsObj.expandedFontFamily = modelData.fam }
                                }
                            }
                        }
                    }

                    SectionCard {
                        Text { text: dlg.tr("Global UI Theme (Outside Island)", "Глобальная тема окон (не влияет на островок)"); color: dlg.isLight ? "#475569" : "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        ToggleRow {
                            titleText: dlg.tr("White / Light Theme for Windows", "Белая / светлая тема для всех окон")
                            subText: dlg.tr("Applies light styling to Settings, Keys, Crosshair & System windows only", "Меняет тему только для окон настроек, клавиш, прицела и системы")
                            checked: settingsObj ? settingsObj.lightGlobalTheme : false
                            onToggled: (v) => { if (settingsObj) settingsObj.lightGlobalTheme = v }
                        }
                    }
                    Item { Layout.fillHeight: true }
                }
            }
            }
        }

                QQC2.Popup {
            id: gameMarginPopup
            anchors.centerIn: parent
            width: 355; height: 330
            modal: true; focus: true
            property var rulesModel: []
            function loadRules() {
                try { rulesModel = JSON.parse(settingsObj && settingsObj.gameMarginsJson ? settingsObj.gameMarginsJson : "[]") }
                catch (e) { rulesModel = [] }
            }
            function saveRules() {
                if (settingsObj) settingsObj.gameMarginsJson = JSON.stringify(rulesModel)
                loadRules()
            }
            onOpened: loadRules()

            enter: Transition {
                ParallelAnimation {
                    NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Math.round(220 * dlg.animScale); easing.type: Easing.OutCubic }
                    NumberAnimation { property: "scale"; from: 0.88; to: 1.0; duration: Math.round(260 * dlg.animScale); easing.type: Easing.OutBack }
                }
            }
            exit: Transition {
                ParallelAnimation {
                    NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Math.round(160 * dlg.animScale); easing.type: Easing.InCubic }
                    NumberAnimation { property: "scale"; from: 1.0; to: 0.92; duration: Math.round(160 * dlg.animScale); easing.type: Easing.InCubic }
                }
            }

            QQC2.Overlay.modal: Rectangle {
                color: Qt.rgba(0, 0, 0, 0.55)
                Behavior on opacity { NumberAnimation { duration: Math.round(200 * dlg.animScale) } }
            }

            background: Rectangle {
                radius: 15; color: dlg.isLight ? "#ffffff" : "#151923"
                border.color: dlg.isLight ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.15); border.width: 1
            }

            contentItem: ColumnLayout {
                spacing: 10
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: dlg.tr("Per-Game Top Margin", "Отступ сверху для игр"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 13; font.weight: Font.Bold; Layout.fillWidth: true }
                    Rectangle {
                        width: 24; height: 24; radius: 7
                        color: gClsMa.containsMouse ? Qt.rgba(1,1,1,0.14) : "transparent"
                        scale: gClsMa.pressed ? 0.9 : 1.0
                        Behavior on color { ColorAnimation { duration: Math.round(140 * dlg.animScale) } }
                        Behavior on scale { NumberAnimation { duration: Math.round(120 * dlg.animScale) } }
                        Item {
                            anchors.centerIn: parent; width: 10; height: 10
                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: dlg.isLight ? "#334155" : "#cbd5e1"; rotation: 45 }
                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: dlg.isLight ? "#334155" : "#cbd5e1"; rotation: -45 }
                        }
                        MouseArea { id: gClsMa; anchors.fill: parent; hoverEnabled: true; onClicked: gameMarginPopup.close() }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    DarkField { id: newProcInp; Layout.fillWidth: true; placeholder: dlg.tr("Process (e.g. dota2)", "Процесс (напр. dota2)") }
                    DarkField { id: newMargInp; Layout.preferredWidth: 62; implicitWidth: 62; placeholder: "px" }
                    Rectangle {
                        Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 8
                        color: addRuleMa.containsMouse ? Qt.lighter(settingsObj ? settingsObj.accentColor : "#38bdf8", 1.12) : (settingsObj ? settingsObj.accentColor : "#38bdf8")
                        scale: addRuleMa.pressed ? 0.88 : (addRuleMa.containsMouse ? 1.06 : 1.0)
                        Behavior on color { ColorAnimation { duration: Math.round(140 * dlg.animScale) } }
                        Behavior on scale { NumberAnimation { duration: Math.round(140 * dlg.animScale); easing.type: Easing.OutBack } }
                        Text { anchors.centerIn: parent; text: "+"; color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 15; font.weight: Font.Bold }
                        MouseArea {
                            id: addRuleMa; anchors.fill: parent; hoverEnabled: true
                            onClicked: {
                                var pr = newProcInp.text.trim()
                                var mg = parseInt(newMargInp.text.trim())
                                if (pr !== "" && !isNaN(mg) && mg >= 0) {
                                    var arr = gameMarginPopup.rulesModel.slice()
                                    arr.push({ proc: pr, margin: mg })
                                    gameMarginPopup.rulesModel = arr
                                    gameMarginPopup.saveRules()
                                    newProcInp.text = ""
                                    newMargInp.text = ""
                                }
                            }
                        }
                    }
                }

                Flickable {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    clip: true
                    interactive: contentHeight > height
                    contentWidth: width
                    contentHeight: rulesCol.implicitHeight
                    Column {
                        id: rulesCol
                        width: parent.width
                        spacing: 6
                        Text {
                            visible: gameMarginPopup.rulesModel.length === 0
                            width: parent.width
                            text: dlg.tr("No rules yet. Add process & offset above.", "Список пуст. Добавьте процесс и отступ в px.")
                            color: dlg.isLight ? "#64748b" : "#64748b"; font.pixelSize: 11; wrapMode: Text.WordWrap
                        }
                        Repeater {
                            model: gameMarginPopup.rulesModel
                            delegate: Rectangle {
                                id: ruleItem
                                required property int index
                                required property var modelData
                                readonly property int rowIdx: index
                                width: rulesCol.width; height: 32; radius: 8
                                color: delRMa.containsMouse ? "#242b3d" : (dlg.isLight ? "#e2e8f0" : "#1d2230")
                                border.color: delRMa.containsMouse ? Qt.rgba(1, 1, 1, 0.18) : dlg.isLight ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(1, 1, 1, 0.08); border.width: 1
                                Behavior on color { ColorAnimation { duration: Math.round(140 * dlg.animScale) } }

                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 6; spacing: 8
                                    Text { text: ruleItem.modelData.proc; color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true; elide: Text.ElideRight }
                                    Text { text: ruleItem.modelData.margin + " px"; color: settingsObj ? settingsObj.accentColor : "#38bdf8"; font.pixelSize: 11; font.weight: Font.Bold }
                                    Rectangle {
                                        z: 5
                                        Layout.preferredWidth: 22; Layout.preferredHeight: 22; radius: 6
                                        color: delRMa.containsMouse ? "#ef4444" : "transparent"
                                        scale: delRMa.pressed ? 0.85 : 1.0
                                        Behavior on color { ColorAnimation { duration: Math.round(140 * dlg.animScale) } }
                                        Behavior on scale { NumberAnimation { duration: Math.round(120 * dlg.animScale) } }
                                        Item {
                                            anchors.centerIn: parent; width: 10; height: 10
                                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: dlg.isLight ? "#334155" : "#cbd5e1"; rotation: 45 }
                                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: dlg.isLight ? "#334155" : "#cbd5e1"; rotation: -45 }
                                        }
                                        MouseArea {
                                            id: delRMa; anchors.fill: parent; hoverEnabled: true
                                            onClicked: {
                                                var arr = gameMarginPopup.rulesModel.slice()
                                                arr.splice(ruleItem.rowIdx, 1)
                                                if (settingsObj) settingsObj.gameMarginsJson = JSON.stringify(arr)
                                                gameMarginPopup.rulesModel = arr
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        QQC2.Popup {
            id: cavaIslandPopup
            anchors.centerIn: parent
            width: 340; height: 245
            modal: true; focus: true

            enter: Transition {
                ParallelAnimation {
                    NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Math.round(220 * dlg.animScale); easing.type: Easing.OutCubic }
                    NumberAnimation { property: "scale"; from: 0.88; to: 1.0; duration: Math.round(260 * dlg.animScale); easing.type: Easing.OutBack }
                }
            }
            exit: Transition {
                ParallelAnimation {
                    NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Math.round(160 * dlg.animScale); easing.type: Easing.InCubic }
                    NumberAnimation { property: "scale"; from: 1.0; to: 0.92; duration: Math.round(160 * dlg.animScale); easing.type: Easing.InCubic }
                }
            }

            QQC2.Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.55) }
            background: Rectangle { radius: 15; color: dlg.isLight ? "#ffffff" : "#151923"; border.color: dlg.isLight ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.15); border.width: 1 }

            contentItem: ColumnLayout {
                spacing: 12
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: dlg.tr("Cava Island Settings", "Настройки островка Cava"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 13; font.weight: Font.Bold; Layout.fillWidth: true }
                    Rectangle {
                        width: 24; height: 24; radius: 7; color: ciClsMa.containsMouse ? Qt.rgba(1,1,1,0.14) : "transparent"
                        Item {
                            anchors.centerIn: parent; width: 10; height: 10
                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: dlg.isLight ? "#334155" : "#cbd5e1"; rotation: 45 }
                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: dlg.isLight ? "#334155" : "#cbd5e1"; rotation: -45 }
                        }
                        MouseArea { id: ciClsMa; anchors.fill: parent; hoverEnabled: true; onClicked: cavaIslandPopup.close() }
                    }
                }

                SegmentedRow {
                    labelText: dlg.tr("Position", "Положение")
                    items: [dlg.tr("Left", "Слева"), dlg.tr("Right", "Справа"), dlg.tr("Bottom", "Снизу")]
                    currentIndex: settingsObj ? (settingsObj.cavaIslandPos === "left" ? 0 : (settingsObj.cavaIslandPos === "right" ? 1 : 2)) : 2
                    onActivated: (i) => { if (settingsObj) settingsObj.cavaIslandPos = (i === 0 ? "left" : (i === 1 ? "right" : "bottom")) }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Text { text: dlg.tr("Gap from player (px)", "Отступ от плеера (px)"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                    NumBox { from: 2; to: 40; value: settingsObj ? settingsObj.cavaIslandGap : 6; onModified: (v) => settingsObj.cavaIslandGap = v }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Text { text: dlg.tr("Island height (px)", "Высота островка (px)"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                    NumBox { from: 14; to: 42; value: settingsObj ? settingsObj.cavaIslandHeight : 22; onModified: (v) => settingsObj.cavaIslandHeight = v }
                }

                Item { Layout.fillHeight: true }
            }
        }

        QQC2.Popup {
            id: fxPopup
            anchors.centerIn: parent
            width: 330; height: 205
            modal: true; focus: true
            enter: Transition {
                ParallelAnimation {
                    NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Math.round(220 * dlg.animScale); easing.type: Easing.OutCubic }
                    NumberAnimation { property: "scale"; from: 0.88; to: 1.0; duration: Math.round(260 * dlg.animScale); easing.type: Easing.OutBack }
                }
            }
            exit: Transition {
                ParallelAnimation {
                    NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Math.round(160 * dlg.animScale); easing.type: Easing.InCubic }
                    NumberAnimation { property: "scale"; from: 1.0; to: 0.92; duration: Math.round(160 * dlg.animScale); easing.type: Easing.InCubic }
                }
            }
            QQC2.Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.55) }
            background: Rectangle { radius: 15; color: dlg.isLight ? "#ffffff" : "#151923"; border.color: dlg.isLight ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.15); border.width: 1 }
            contentItem: ColumnLayout {
                spacing: 12
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: dlg.tr("Particle Effect Settings", "Настройки частиц"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 13; font.weight: Font.Bold; Layout.fillWidth: true }
                    Rectangle {
                        width: 24; height: 24; radius: 7; color: fxClsMa.containsMouse ? Qt.rgba(1,1,1,0.14) : "transparent"
                        Item {
                            anchors.centerIn: parent; width: 10; height: 10
                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: dlg.isLight ? "#334155" : "#cbd5e1"; rotation: 45 }
                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: dlg.isLight ? "#334155" : "#cbd5e1"; rotation: -45 }
                        }
                        MouseArea { id: fxClsMa; anchors.fill: parent; hoverEnabled: true; onClicked: fxPopup.close() }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: dlg.tr("Particle count", "Количество частиц"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                    NumBox { from: 8; to: 60; step: 4; value: settingsObj ? settingsObj.uiEffectCount : 24; onModified: (v) => settingsObj.uiEffectCount = v }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: dlg.tr("Fall speed", "Скорость падения"); color: dlg.isLight ? "#0f172a" : "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                    NumBox { from: 1; to: 10; step: 1; value: settingsObj ? settingsObj.uiEffectSpeed : 4; onModified: (v) => settingsObj.uiEffectSpeed = v }
                }
                Item { Layout.fillHeight: true }
            }
        }

    }
}
