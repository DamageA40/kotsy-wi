import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import QtQuick.Dialogs
import KotsyWi 1.0

Window {
    id: dlg
    property var settingsObj
    readonly property bool uiWindowVisible: visible
    readonly property real animScale: settingsObj ? (settingsObj.animMode === 0 ? 0.0 : (settingsObj.animMode === 2 ? (10.0 / Math.max(2, settingsObj.animCustomSpeed || 10)) : 1.0)) : 1.0
    readonly property bool isRu: settingsObj && settingsObj.lang === "ru"
    property string effect: settingsObj ? settingsObj.uiEffect : "none"
    property int effectCount: settingsObj ? settingsObj.uiEffectCount : 24
    property int effectSpeed: settingsObj ? settingsObj.uiEffectSpeed : 4
    property color effectAccentColor: settingsObj ? settingsObj.accentColor : "#ff5c93"

    function tr(en, ru) { return isRu ? ru : en }

    readonly property var rpcOrderDefaults: ["title", "artist", "player", "map"]
    readonly property var rpcOrderArray: {
        var def = ["title", "artist", "player", "map"]
        if (!settingsObj) return def
        try {
            var parsed = JSON.parse(settingsObj.discordRpcOrderJson)
            if (!Array.isArray(parsed)) return def
            var out = []
            for (var i = 0; i < parsed.length; i++) {
                if (def.indexOf(parsed[i]) >= 0 && out.indexOf(parsed[i]) < 0) out.push(parsed[i])
            }
            for (var j = 0; j < def.length; j++) {
                if (out.indexOf(def[j]) < 0) out.push(def[j])
            }
            return out
        } catch (e) { return def }
    }
    function rpcFieldLabel(id) {
        if (id === "title") return tr("Title", "Название")
        if (id === "artist") return tr("Artist", "Исполнитель")
        if (id === "player") return tr("Player", "Плеер")
        if (id === "map") return tr("Beatmap", "Карта")
        return id
    }
    function moveRpcOrder(idx, delta) {
        if (!settingsObj) return
        var arr = rpcOrderArray.slice(0)
        var target = idx + delta
        if (target < 0 || target >= arr.length) return
        var tmp = arr[idx]; arr[idx] = arr[target]; arr[target] = tmp
        settingsObj.discordRpcOrderJson = JSON.stringify(arr)
    }
    function rpcStateLabel(state) {
        if (state === "active") return tr("Shown in Discord", "Отображается в Discord")
        if (state === "connecting") return tr("Connecting to Discord...", "Подключение к Discord...")
        if (state === "error") return tr("Discord unavailable", "Discord недоступен")
        if (state === "idle") return tr("Waiting for music...", "Ожидание музыки...")
        return tr("Disabled", "Выключено")
    }
    function fmtTime(sec) {
        var t = Math.max(0, Math.floor(Number(sec) || 0))
        return Math.floor(t / 60) + ":" + ((t % 60) < 10 ? "0" : "") + (t % 60)
    }
    property int activeTab: 0
    width: 660; height: 510
    title: tr("kotsy!wi Settings", "Настройки kotsy!wi")
    color: "transparent"
    flags: Qt.FramelessWindowHint
    visible: false

    function openSettings(tabIdx) { if (typeof tabIdx === "number") activeTab = tabIdx; OsuWaveEngine.refreshSysStats(); dlg.show(); dlg.raise() }
    onVisibleChanged: OsuWaveEngine.setSettingsOpen(visible)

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
        color: "#161a24"
        border.color: Qt.rgba(1, 1, 1, 0.12)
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
            Text { Layout.fillWidth: true; text: titleText; color: "#ffffff"; font.pixelSize: 12; font.weight: Font.Medium; elide: Text.ElideRight }
            Text { Layout.fillWidth: true; visible: subText !== ""; text: subText; color: "#8892a6"; font.pixelSize: 10; elide: Text.ElideRight }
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
                color: "#ffffff"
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
        Text { text: labelText; color: "#ffffff"; font.pixelSize: 12; font.weight: Font.Medium; Layout.fillWidth: true }
        Rectangle {
            height: 28; radius: 9; color: "#0d1017"; border.color: Qt.rgba(1, 1, 1, 0.12); border.width: 1
            implicitWidth: segRow.implicitWidth + 6
            Row {
                id: segRow; anchors.centerIn: parent; spacing: 3
                Repeater {
                    model: items
                    Rectangle {
                        height: 22; radius: 6; width: segLbl.implicitWidth + 14
                        color: currentIndex === index ? settingsObj.accentColor : (segMa.containsMouse ? Qt.rgba(1, 1, 1, 0.08): "transparent")
                        Text { id: segLbl; anchors.centerIn: parent; text: modelData; color: currentIndex === index ? "#ffffff" : "#94a3b8"; font.pixelSize: 11; font.weight: currentIndex === index ? Font.Bold : Font.Normal }
                        MouseArea { id: segMa; anchors.fill: parent; hoverEnabled: true; onClicked: activated(index) }
                    }
                }
            }
        }
    }

    component StylePickerRow: RowLayout {
        id: stylePick
        property string labelText
        property string current: "legacy"
        signal picked(string styleId)
        readonly property var styles: [
            { id: "legacy", name: "Legacy" },
            { id: "test", name: "test" }
        ]
        Layout.fillWidth: true; spacing: 10
        Text {
            text: labelText
            color: "#ffffff"
            font.pixelSize: 12; font.weight: Font.Medium
            Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter
        }
        RowLayout {
            spacing: 6
            Repeater {
                model: stylePick.styles
                Rectangle {
                    required property var modelData
                    readonly property bool isActive: stylePick.current === modelData.id
                    width: 58; height: 46; radius: 10
                    color: isActive ? Qt.alpha(settingsObj.accentColor, 0.20) : ("#151924")
                    border.color: isActive ? settingsObj.accentColor : (Qt.rgba(1, 1, 1, 0.10))
                    border.width: isActive ? 1.4 : 1
                    Rectangle {
                        anchors.top: parent.top; anchors.topMargin: 6; anchors.horizontalCenter: parent.horizontalCenter
                        width: 42; height: 18; radius: 8
                        color: "#1e293b"
                        border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.16)
                        // Miniature of each foreground redesign (background stays identical).
                        Item {
                            anchors.fill: parent
                            // Legacy: left icon + title/subtitle + right control cluster
                            Row {
                                visible: modelData.id === "legacy"
                                anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 4; spacing: 3
                                Rectangle { width: 7; height: 7; radius: 3.5; anchors.verticalCenter: parent.verticalCenter; color: settingsObj.accentColor }
                                Column { spacing: 1; anchors.verticalCenter: parent.verticalCenter
                                    Rectangle { width: 14; height: 2; radius: 1; color: "#ffffff" }
                                    Rectangle { width: 10; height: 1.5; radius: 0.75; color: Qt.rgba(1, 1, 1, 0.55) }
                                }
                                Rectangle { width: 2.5; height: 7; radius: 1.25; anchors.verticalCenter: parent.verticalCenter; color: "#ffffff" }
                                Rectangle { width: 2.5; height: 7; radius: 1.25; anchors.verticalCenter: parent.verticalCenter; color: Qt.rgba(1, 1, 1, 0.55) }
                            }
                            // test: centered editorial title + accent play button on right
                            Item {
                                visible: modelData.id === "test"
                                anchors.fill: parent
                                Rectangle { anchors.top: parent.top; anchors.topMargin: 3; anchors.horizontalCenter: parent.horizontalCenter; width: 18; height: 2; radius: 1; color: "#ffffff" }
                                Rectangle { anchors.top: parent.top; anchors.topMargin: 7; anchors.horizontalCenter: parent.horizontalCenter; width: 11; height: 1.5; radius: 0.75; color: Qt.rgba(1, 1, 1, 0.5) }
                                Rectangle { anchors.bottom: parent.bottom; anchors.bottomMargin: 2; anchors.left: parent.left; anchors.leftMargin: 4; anchors.right: parent.right; anchors.rightMargin: 4; height: 1; color: Qt.rgba(1, 1, 1, 0.2) }
                                Rectangle { width: 2; height: 2; radius: 1; color: settingsObj.accentColor; x: 4; anchors.bottom: parent.bottom; anchors.bottomMargin: 3 }
                                Rectangle { anchors.right: parent.right; anchors.rightMargin: 4; anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: settingsObj.accentColor }
                            }
                        }
                    }
                    Text {
                        anchors.bottom: parent.bottom; anchors.bottomMargin: 4; anchors.horizontalCenter: parent.horizontalCenter
                        text: modelData.name
                        color: isActive ? ("#ffffff") : "#94a3b8"
                        font.pixelSize: 9; font.weight: isActive ? Font.Bold : Font.Normal
                    }
                    MouseArea { anchors.fill: parent; onClicked: stylePick.picked(modelData.id) }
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
        width: 96; height: 28; radius: 8; color: "#1d2230"; border.color: numInp.activeFocus ? (settingsObj ? settingsObj.accentColor : "#38bdf8") : Qt.rgba(1, 1, 1, 0.14); border.width: 1
        RowLayout {
            anchors.fill: parent; spacing: 0
            Rectangle {
                Layout.preferredWidth: 26; Layout.fillHeight: true; color: "transparent"
                Text { anchors.centerIn: parent; text: "−"; color: "#cbd5e1"; font.pixelSize: 13; font.weight: Font.Bold }
                MouseArea { anchors.fill: parent; onClicked: { var v = Math.max(box.from, box.value - box.step); box.value = v; box.modified(v) } }
            }
            TextInput {
                id: numInp
                Layout.fillWidth: true; Layout.fillHeight: true
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                color: "#ffffff"; font.pixelSize: 12; font.weight: Font.DemiBold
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
                Text { anchors.centerIn: parent; text: "+"; color: "#cbd5e1"; font.pixelSize: 13; font.weight: Font.Bold }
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
        Text { text: labelText; color: "#ffffff"; font.pixelSize: 12; font.weight: Font.Medium; Layout.fillWidth: true }
        Item {
            width: 140; height: 22
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 4; radius: 2; color: "#23293a"
                Rectangle {
                    height: parent.height; radius: 2; color: settingsObj.accentColor
                    width: parent.width * Math.min(1, Math.max(0, (value - from) / Math.max(1, to - from)))
                }
            }
            Rectangle {
                width: 14; height: 14; radius: 7; anchors.verticalCenter: parent.verticalCenter; color: "#ffffff"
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
        Text { text: value + "%"; color: "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold; horizontalAlignment: Text.AlignRight; Layout.minimumWidth: 34 }
    }

    component DarkField: Rectangle {
        property alias text: input.text
        property string placeholder: ""
        signal edited(string val)
        height: 28; radius: 8; color: "#0d1017"
        border.color: input.activeFocus ? settingsObj.accentColor : Qt.rgba(1, 1, 1, 0.14); border.width: 1
        TextInput {
            id: input
            anchors.fill: parent; anchors.leftMargin: 9; anchors.rightMargin: 9
            verticalAlignment: TextInput.AlignVCenter
            color: "#ffffff"; selectionColor: settingsObj.accentColor; selectedTextColor: "#ffffff"
            font.pixelSize: 12; clip: true
            onTextEdited: edited(text)
            Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; text: placeholder; color: "#64748b"; font.pixelSize: 11; visible: !input.text && !input.activeFocus }
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: 16
        color: "#11141c"
        border.color: Qt.rgba(1, 1, 1, 0.16)
        border.width: 1

        UiEffectOverlay {
            anchors.fill: parent
            anchors.margins: 1
            effect: dlg.effect
            count: dlg.effectCount
            speed: dlg.effectSpeed
            motionEnabled: dlg.animScale > 0 && dlg.visible
            z: 10
        }

        DragHandler {
            target: null
            onActiveChanged: if (active) dlg.startSystemMove()
        }

        RowLayout {
            anchors.fill: parent; anchors.margins: 14; spacing: 14
            z: 1

        Rectangle {
            Layout.preferredWidth: 164; Layout.fillHeight: true; radius: 14
            color: "#151923"; border.color: Qt.rgba(1, 1, 1, 0.12); border.width: 1

            ColumnLayout {
                anchors.fill: parent; anchors.margins: 10; spacing: 5

                RowLayout {
                    Layout.fillWidth: true; Layout.bottomMargin: 8; spacing: 8
                    Rectangle {
                        width: 28; height: 28; radius: 8; color: settingsObj.accentColor
                        Text { anchors.centerIn: parent; text: "k!"; color: "#ffffff"; font.pixelSize: 13; font.weight: Font.Bold }
                    }
                    ColumnLayout {
                        spacing: 0
                        Text { text: "kotsy!wi"; color: "#ffffff"; font.pixelSize: 14; font.weight: Font.Bold }
                    }
                }

                Repeater {
                    model: [dlg.tr("Island", "Остров"), dlg.tr("Idle", "Без музыки"), dlg.tr("Sticker", "Мини-стикер"), dlg.tr("Visualizer", "Визуализатор"), dlg.tr("osu! Sync", "Синк с osu!"), dlg.tr("Discord RPC", "Discord RPC"), dlg.tr("Advanced", "Расширенные")]
                    Rectangle {
                        Layout.fillWidth: true; height: 34; radius: 9
                        color: dlg.activeTab === index ? (Qt.rgba(1, 1, 1, 0.11)) : (navMa.containsMouse ? (Qt.rgba(1, 1, 1, 0.05)) : "transparent")
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                            Rectangle { width: 3; height: 14; radius: 1.5; color: dlg.activeTab === index ? settingsObj.accentColor : "transparent" }
                            Text { Layout.fillWidth: true; text: modelData; color: (dlg.activeTab === index ? "#ffffff" : "#cbd5e1"); font.pixelSize: 12; font.weight: dlg.activeTab === index ? Font.DemiBold : Font.Normal }
                        }
                        MouseArea { id: navMa; anchors.fill: parent; hoverEnabled: true; onClicked: dlg.activeTab = index }
                    }
                }

                Item { Layout.fillHeight: true }

                Rectangle {
                    Layout.fillWidth: true; height: 34; radius: 9
                    color: doneMa.containsMouse ? Qt.lighter(settingsObj.accentColor, 1.12) : settingsObj.accentColor
                    Text { anchors.centerIn: parent; text: dlg.tr("Done", "Готово"); color: "#ffffff"; font.pixelSize: 12; font.weight: Font.Bold }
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
                        Text { text: dlg.tr("Island Styles (Stock = Legacy)", "Стили островка (стоковый — Legacy)"); color: "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        StylePickerRow {
                            labelText: dlg.tr("Expanded", "Развёрнутый")
                            current: settingsObj ? (settingsObj.expandedStyle || "legacy") : "legacy"
                            onPicked: (id) => { if (settingsObj) settingsObj.expandedStyle = id }
                        }
                    }
                    SectionCard {
                        Text { text: dlg.tr("Behavior & Position", "Поведение и расположение"); color: "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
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
                            Text { text: dlg.tr("Animation speed (0.1x)", "Скорость анимации (0.1x)"); color: "#cbd5e1"; font.pixelSize: 11; Layout.fillWidth: true }
                            NumBox {
                                from: 3; to: 30; step: 1
                                value: settingsObj ? (settingsObj.animCustomSpeed || 12) : 12
                                onModified: (v) => { if (settingsObj) settingsObj.animCustomSpeed = v }
                            }
                        }
                        SegmentedRow {
                            labelText: dlg.tr("Placement", "Размещение")
                            items: [dlg.tr("Top", "Сверху"), dlg.tr("Bottom", "Снизу")]
                            currentIndex: settingsObj && settingsObj.islandAnchor === "bottom" ? 1 : 0
                            onActivated: (i) => { if (settingsObj) settingsObj.islandAnchor = (i === 1 ? "bottom" : "top") }
                        }
                        SegmentedRow { labelText: dlg.tr("Horizontal alignment", "Выравнивание"); items: [dlg.tr("Left", "Слева"), dlg.tr("Center", "Центр"), dlg.tr("Right", "Справа")]; currentIndex: settingsObj ? settingsObj.alignMode : 1; onActivated: (i) => settingsObj.alignMode = i }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            Text { text: (settingsObj && settingsObj.islandAnchor === "bottom") ? dlg.tr("Bottom margin (px)", "Отступ снизу (px)") : dlg.tr("Top margin (px)", "Отступ сверху (px)"); color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            NumBox {
                                from: 0; to: 200
                                value: settingsObj ? (settingsObj.topMargin + settingsObj.panelOffset) : 0
                                onModified: (v) => { settingsObj.topMargin = v; settingsObj.panelOffset = 0 }
                            }
                            Rectangle {
                                id: gmBtn
                                width: 28; height: 28; radius: 8
                                color: gmBtnMa.containsMouse ? Qt.lighter(settingsObj ? settingsObj.accentColor : "#38bdf8", 1.12) : ("#1d2230")
                                border.color: Qt.rgba(1, 1, 1, 0.14); border.width: 1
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
                        Text { text: dlg.tr("Visual Effects", "Визуальные эффекты"); color: "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            Text { text: dlg.tr("UI particles", "Эффекты интерфейса"); color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            Row {
                                spacing: 2
                                Repeater {
                                    model: [
                                        { id: "none", label: dlg.tr("Off", "Выкл") },
                                        { id: "snow", label: dlg.tr("Snow", "Снег") }
                                    ]
                                    Rectangle {
                                        height: 26; radius: 7; width: fxLbl.implicitWidth + 14
                                        color: (settingsObj && settingsObj.uiEffect === modelData.id) ? settingsObj.accentColor : ("#1d2230")
                                        border.color: Qt.rgba(1, 1, 1, 0.10); border.width: 1
                                        Text { id: fxLbl; anchors.centerIn: parent; text: modelData.label; color: "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold }
                                        MouseArea { anchors.fill: parent; onClicked: if (settingsObj) settingsObj.uiEffect = modelData.id }
                                    }
                                }
                            }
                            Rectangle {
                                visible: settingsObj && settingsObj.uiEffect !== "none"
                                width: 28; height: 28; radius: 8
                                color: fxBtnMa.containsMouse ? Qt.lighter(settingsObj ? settingsObj.accentColor : "#38bdf8", 1.12) : ("#1d2230")
                                border.color: Qt.rgba(1, 1, 1, 0.14); border.width: 1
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
                        Text { text: dlg.tr("Size & Appearance", "Размеры и оформление"); color: "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        RowLayout {
                            Text { text: dlg.tr("Pill width / height (px)", "Ширина / высота плашки (px)"); color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            NumBox { from: 180; to: 650; step: 10; value: settingsObj.miniWidth; onModified: (v) => settingsObj.miniWidth = v }
                            NumBox { from: 24; to: 64; step: 2; value: settingsObj.miniHeight; onModified: (v) => settingsObj.miniHeight = v }
                        }
                        RowLayout {
                            Text { text: dlg.tr("Accent color", "Акцентный цвет"); color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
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
                        Text { text: dlg.tr("Idle Text", "Текст в режиме ожидания"); color: "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        RowLayout {
                            Text { text: dlg.tr("Pill title", "Заголовок в плашке"); color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            DarkField { implicitWidth: 210; text: settingsObj.idleTitleText; placeholder: "osu!wave"; onEdited: (v) => settingsObj.idleTitleText = v }
                        }
                        RowLayout {
                            Text { text: dlg.tr("Expanded subtitle", "Подзаголовок при раскрытии"); color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            DarkField { implicitWidth: 210; text: settingsObj.idleSubText; placeholder: dlg.tr("Optional", "Необязательно"); onEdited: (v) => settingsObj.idleSubText = v }
                        }
                    }
                    SectionCard {
                        Text { text: dlg.tr("Idle Background", "Фон при отсутствии музыки"); color: "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        SegmentedRow { labelText: dlg.tr("Background type", "Тип фона"); items: [dlg.tr("Color", "Цвет"), dlg.tr("Image", "Картинка")]; currentIndex: settingsObj.idleBgMode === "image" ? 1 : 0; onActivated: (i) => settingsObj.idleBgMode = (i === 1 ? "image" : "color") }
                        RowLayout {
                            visible: settingsObj.idleBgMode === "color"
                            Text { text: dlg.tr("Background color", "Цвет подложки"); color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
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
                                width: 78; height: 28; radius: 8; color: brwMa.containsMouse ? ("#252b3b") : ("#1d2230"); border.color: Qt.rgba(1, 1, 1, 0.14); border.width: 1
                                Text { anchors.centerIn: parent; text: dlg.tr("Browse", "Обзор"); color: "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold }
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
                            Text { text: dlg.tr("Vertical offset", "Смещение по вертикали"); color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            Item {
                                width: 140; height: 22
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 4; radius: 2; color: "#23293a"
                                    Rectangle {
                                        height: parent.height; radius: 2; color: settingsObj.accentColor
                                        width: parent.width * (((settingsObj ? settingsObj.idleBgPosY : 0) + 50) / 100.0)
                                    }
                                }
                                Rectangle {
                                    width: 14; height: 14; radius: 7; anchors.verticalCenter: parent.verticalCenter; color: "#ffffff"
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
                            Text { text: ((settingsObj ? settingsObj.idleBgPosY : 0) > 0 ? "+" : "") + (settingsObj ? settingsObj.idleBgPosY : 0) + "%"; color: "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold; horizontalAlignment: Text.AlignRight; Layout.minimumWidth: 36 }
                        }
                        AccentSlider { labelText: dlg.tr("Background dim", "Затемнение фона"); from: 0; to: 85; step: 5; value: settingsObj.coverDim; onMoved: (v) => settingsObj.coverDim = v }
                    }
                }



                ColumnLayout {
                    spacing: 10
                    SectionCard {
                        Text { text: dlg.tr("Collapsed Pill Sticker / Emoji", "Стикер / эмодзи в свёрнутой плашке"); color: "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            DarkField { Layout.fillWidth: true; text: settingsObj.miniStickerUrl; placeholder: dlg.tr("Path to PNG / JPG / WEBP / GIF...", "Путь к PNG / WEBP / GIF..."); onEdited: (v) => settingsObj.miniStickerUrl = v }
                            Rectangle {
                                width: 72; height: 28; radius: 8; color: stBrw.containsMouse ? ("#252b3b") : ("#1d2230"); border.color: Qt.rgba(1, 1, 1, 0.14); border.width: 1
                                Text { anchors.centerIn: parent; text: dlg.tr("Browse", "Обзор"); color: "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold }
                                MouseArea { id: stBrw; anchors.fill: parent; hoverEnabled: true; onClicked: stickerFileDialog.open() }
                            }
                            Rectangle {
                                visible: settingsObj.miniStickerUrl !== ""
                                width: 28; height: 28; radius: 8; color: stClr.containsMouse ? Qt.rgba(0.95, 0.25, 0.35, 0.25) : ("#1d2230"); border.color: Qt.rgba(1, 1, 1, 0.14); border.width: 1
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
                            Text { text: dlg.tr("Sticker size (px)", "Размер области (px)"); color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            NumBox { from: 16; to: 36; step: 2; value: settingsObj.miniStickerSize; onModified: (v) => settingsObj.miniStickerSize = v }
                        }
                    }
                    SectionCard {
                        visible: settingsObj.miniStickerUrl !== ""
                        Text { text: dlg.tr("Sticker Crop & Scale", "Кадрирование и масштаб стикера"); color: "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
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
                            Text { text: dlg.tr("Horizontal offset (X)", "Смещение по горизонтали (X)"); color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            Item {
                                width: 140; height: 22
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 4; radius: 2; color: "#23293a"
                                    Rectangle { height: parent.height; radius: 2; color: settingsObj.accentColor; width: parent.width * (((settingsObj ? settingsObj.miniStickerOffsetX : 0) + 50) / 100.0) }
                                }
                                Rectangle {
                                    width: 14; height: 14; radius: 7; anchors.verticalCenter: parent.verticalCenter; color: "#ffffff"
                                    x: (parent.width - width) * (((settingsObj ? settingsObj.miniStickerOffsetX : 0) + 50) / 100.0)
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    function upd(mx) { settingsObj.miniStickerOffsetX = Math.round((Math.min(1, Math.max(0, mx / width)) * 100 - 50) / 5) * 5 }
                                    onPressed: (m) => upd(m.x)
                                    onPositionChanged: (m) => { if (pressed) upd(m.x) }
                                }
                            }
                            Text { text: ((settingsObj ? settingsObj.miniStickerOffsetX : 0) > 0 ? "+" : "") + (settingsObj ? settingsObj.miniStickerOffsetX : 0) + "%"; color: "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold; horizontalAlignment: Text.AlignRight; Layout.minimumWidth: 36 }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 10
                            Text { text: dlg.tr("Vertical offset (Y)", "Смещение по вертикали (Y)"); color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            Item {
                                width: 140; height: 22
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 4; radius: 2; color: "#23293a"
                                    Rectangle { height: parent.height; radius: 2; color: settingsObj.accentColor; width: parent.width * (((settingsObj ? settingsObj.miniStickerOffsetY : 0) + 50) / 100.0) }
                                }
                                Rectangle {
                                    width: 14; height: 14; radius: 7; anchors.verticalCenter: parent.verticalCenter; color: "#ffffff"
                                    x: (parent.width - width) * (((settingsObj ? settingsObj.miniStickerOffsetY : 0) + 50) / 100.0)
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    function upd(mx) { settingsObj.miniStickerOffsetY = Math.round((Math.min(1, Math.max(0, mx / width)) * 100 - 50) / 5) * 5 }
                                    onPressed: (m) => upd(m.x)
                                    onPositionChanged: (m) => { if (pressed) upd(m.x) }
                                }
                            }
                            Text { text: ((settingsObj ? settingsObj.miniStickerOffsetY : 0) > 0 ? "+" : "") + (settingsObj ? settingsObj.miniStickerOffsetY : 0) + "%"; color: "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold; horizontalAlignment: Text.AlignRight; Layout.minimumWidth: 36 }
                        }
                    }
                    Item { Layout.fillHeight: true }
                }

                ColumnLayout {
                    spacing: 10
                    SectionCard {
                        Text { text: dlg.tr("Cava Display", "Отображение Cava"); color: "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        ToggleRow { titleText: dlg.tr("In expanded island", "В раскрытом островке"); checked: settingsObj.cavaEnabled; onToggled: (v) => settingsObj.cavaEnabled = v }
                        ToggleRow { titleText: dlg.tr("In collapsed pill", "В свёрнутой плашке"); checked: settingsObj.miniCavaEnabled; onToggled: (v) => settingsObj.miniCavaEnabled = v }
                        SegmentedRow { labelText: dlg.tr("Pill position", "Позиция в плашке"); items: [dlg.tr("Bottom", "Снизу")]; currentIndex: settingsObj.miniCavaPos === "top" ? 1 : 0; onActivated: (i) => settingsObj.miniCavaPos = (i === 1 ? "top" : "bottom") }
                        SegmentedRow { labelText: dlg.tr("Style", "Стиль"); items: [dlg.tr("Bars", "Столбики"), dlg.tr("Capsules", "Капсулы"), dlg.tr("Wave", "Волна")]; currentIndex: settingsObj.cavaRenderMode === "capsules" ? 1 : (settingsObj.cavaRenderMode === "wave" ? 2 : 0); onActivated: (i) => settingsObj.cavaRenderMode = (i === 1 ? "capsules" : (i === 2 ? "wave" : "bars")) }
                        SegmentedRow { labelText: dlg.tr("Color mode", "Окраска"); items: [dlg.tr("Accent", "Акцент"), dlg.tr("Gradient", "Градиент"), dlg.tr("Rainbow", "Радуга")]; currentIndex: settingsObj.cavaColorMode === "gradient" ? 1 : (settingsObj.cavaColorMode === "rainbow" ? 2 : 0); onActivated: (i) => settingsObj.cavaColorMode = (i === 1 ? "gradient" : (i === 2 ? "rainbow" : "accent")) }
                    }
                    SectionCard {
                        Text { text: dlg.tr("Spectrum Parameters", "Параметры спектра"); color: "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        AccentSlider { labelText: dlg.tr("Bar opacity", "Прозрачность полос"); from: 10; to: 100; step: 5; value: settingsObj.cavaOpacity; onMoved: (v) => settingsObj.cavaOpacity = v }
                        RowLayout {
                            Text { text: dlg.tr("Bar count", "Количество полос"); color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            NumBox { from: 16; to: 64; step: 2; value: settingsObj.cavaBars; onModified: (v) => settingsObj.cavaBars = v }
                        }
                        RowLayout {
                            Text { text: dlg.tr("Framerate (FPS)", "Частота кадров (FPS)"); color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            NumBox { from: 30; to: 144; step: 6; value: settingsObj.cavaFps; onModified: (v) => settingsObj.cavaFps = v }
                        }
                        RowLayout {
                            Text { text: dlg.tr("Sensitivity (%)", "Чувствительность (%)"); color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                            NumBox { from: 40; to: 300; step: 10; value: settingsObj.cavaSensitivity; onModified: (v) => settingsObj.cavaSensitivity = v }
                        }
                        ToggleRow { titleText: dlg.tr("Monstercat smoothing", "Сглаживание Monstercat"); checked: settingsObj.cavaMonstercat; onToggled: (v) => settingsObj.cavaMonstercat = v }
                    }
                }

                ColumnLayout {
                    spacing: 10
                    SectionCard {
                        Text { text: dlg.tr("osu! Integration (stable / lazer / winello)", "Интеграция с osu! (stable / lazer / winello)"); color: "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        ToggleRow { titleText: dlg.tr("osu! client detector", "Детектор клиента osu!"); subText: dlg.tr("Show active game badge on card", "Показывать значок активной игры в углу карточки"); checked: settingsObj.detectOsuClient; onToggled: (v) => settingsObj.detectOsuClient = v }
                        ToggleRow { titleText: dlg.tr("Sync active beatmap", "Синхронизация текущей карты"); subText: dlg.tr("Display played beatmap instead of osu!wave", "Отображать играемую карту вместо трека osu!wave"); checked: settingsObj.showOsuMapSync; onToggled: (v) => settingsObj.showOsuMapSync = v }
                        ToggleRow { titleText: dlg.tr("Auto-pause osu!wave", "Автопауза osu!wave"); subText: dlg.tr("Pause player when osu! starts", "Ставить плеер на паузу при запуске osu!"); checked: settingsObj.autoPauseOnOsu; onToggled: (v) => settingsObj.autoPauseOnOsu = v }
                        ToggleRow {
                            titleText: dlg.tr("Discord voice mute during osu! map", "Мут Discord в войсе во время карты osu!")
                            subText: dlg.tr("Uses Discord's built-in mute while a beatmap is playing; restores your previous mute state afterwards", "Использует встроенный мут Discord во время игры карты; после возвращает прежнее состояние")
                            checked: settingsObj ? settingsObj.muteDiscordOnOsu : true
                            onToggled: (v) => settingsObj.muteDiscordOnOsu = v
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: discordCol.implicitHeight + 16
                            radius: 10
                            color: "#111520"
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.10)
                            ColumnLayout {
                                id: discordCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 8
                                spacing: 6
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 8
                                    Rectangle {
                                        width: 8; height: 8; radius: 4
                                        color: OsuWaveEngine.discordAuthorized ? "#22c55e" : (OsuWaveEngine.discordAuthorizing ? "#f59e0b" : "#64748b")
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: OsuWaveEngine.discordAuthorizing
                                              ? dlg.tr("Waiting for confirmation in Discord...", "Подтвердите в Discord...")
                                              : (OsuWaveEngine.discordAuthorized
                                                 ? dlg.tr("Discord linked (StreamKit local RPC)", "Discord подключён (локальный RPC StreamKit)")
                                                 : dlg.tr("Discord not linked", "Discord не подключён"))
                                        color: "#ffffff"
                                        font.pixelSize: 11; font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                    }
                                    Rectangle {
                                        visible: !OsuWaveEngine.discordAuthorizing
                                        width: discordLinkTxt.implicitWidth + 20; height: 26; radius: 8
                                        color: discordLinkMa.containsMouse ? Qt.alpha(settingsObj.accentColor, 0.32) : Qt.alpha(settingsObj.accentColor, 0.18)
                                        border.width: 1
                                        border.color: Qt.alpha(settingsObj.accentColor, 0.55)
                                        Text {
                                            id: discordLinkTxt
                                            anchors.centerIn: parent
                                            text: OsuWaveEngine.discordAuthorized ? dlg.tr("Unlink", "Отвязать") : dlg.tr("Link Discord", "Привязать Discord")
                                            color: "#ffffff"
                                            font.pixelSize: 11; font.weight: Font.DemiBold
                                        }
                                        MouseArea {
                                            id: discordLinkMa
                                            anchors.fill: parent; hoverEnabled: true
                                            onClicked: {
                                                if (OsuWaveEngine.discordAuthorized) OsuWaveEngine.logoutDiscord()
                                                else OsuWaveEngine.authorizeDiscord()
                                            }
                                        }
                                    }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    visible: OsuWaveEngine.discordAuthError !== ""
                                    text: OsuWaveEngine.discordAuthError
                                    color: "#f59e0b"
                                    font.pixelSize: 10; wrapMode: Text.WordWrap
                                }
                                Text {
                                    Layout.fillWidth: true
                                    visible: !OsuWaveEngine.discordAuthorized
                                    text: dlg.tr("One-time confirmation opens in your Discord client. The token is stored locally with owner-only permissions and only sent to Discord's local IPC.",
                                                "Одноразовое подтверждение откроется в вашем клиенте Discord. Токен хранится локально с доступом только владельцу и передаётся только локальному IPC Discord.")
                                    color: "#8892a6"
                                    font.pixelSize: 10; wrapMode: Text.WordWrap
                                }
                            }
                        }
                        ToggleRow {
                            titleText: dlg.tr("Live PP counter (tosu)", "PP-счётчик в реальном времени (tosu)")
                            subText: dlg.tr("Collects live PP, FC PP and accuracy during osu!stable / osu!lazer play. tosu is bundled in releases and starts only while osu! detection is active and the game is running.", "Собирает PP, FC PP и точность во время игры карт в osu!stable / osu!lazer. tosu встроен в релизы и запускается только когда активно определение osu! и запущена игра.")
                            checked: settingsObj ? settingsObj.showOsuPP : true
                            onToggled: (v) => settingsObj.showOsuPP = v
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: OsuWaveEngine.tosuStatus === "installing" || OsuWaveEngine.tosuStatus === "error"
                            text: OsuWaveEngine.tosuStatus === "installing"
                                  ? dlg.tr("Downloading and installing tosu from GitHub...", "Скачивание и установка tosu с GitHub...")
                                  : dlg.tr("Could not install tosu automatically. Check network access to GitHub or set KOTSY_WI_TOSU.", "Не удалось установить tosu автоматически. Проверьте доступ к GitHub или задайте KOTSY_WI_TOSU.")
                            color: "#f59e0b"
                            font.pixelSize: 10; wrapMode: Text.WordWrap
                        }
                    }
                    Item { Layout.fillHeight: true }
                }
                ColumnLayout {
                    spacing: 10
                    SectionCard {
                        Text { text: dlg.tr("Discord Rich Presence (music)", "Discord Rich Presence (музыка)"); color: "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        ToggleRow {
                            titleText: dlg.tr("Show current track in Discord", "Показывать текущий трек в Discord")
                            subText: dlg.tr("Highest priority: always overrides other Rich Presence (including osu!) and shows the track cover with the source app icon", "Высший приоритет: всегда перекрывает чужой Rich Presence (включая osu!) и показывает обложку трека с иконкой приложения-источника")
                            checked: settingsObj ? settingsObj.discordRpcEnabled : true
                            onToggled: (v) => settingsObj.discordRpcEnabled = v
                        }
                        RowLayout {
                            visible: settingsObj && settingsObj.discordRpcEnabled
                            Layout.fillWidth: true; spacing: 8
                            Rectangle {
                                width: 8; height: 8; radius: 4
                                color: OsuWaveEngine.discordRpcState === "active" ? "#22c55e"
                                     : (OsuWaveEngine.discordRpcState === "connecting" ? "#f59e0b"
                                     : (OsuWaveEngine.discordRpcState === "error" ? "#ef4444" : "#64748b"))
                            }
                            Text {
                                Layout.fillWidth: true
                                text: {
                                    var base = dlg.rpcStateLabel(OsuWaveEngine.discordRpcState)
                                    if (OsuWaveEngine.discordRpcError !== "") return base + " · " + OsuWaveEngine.discordRpcError
                                    return base
                                }
                                color: OsuWaveEngine.discordRpcState === "error" ? "#f59e0b" : ("#ffffff")
                                font.pixelSize: 11; font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                        }
                        Rectangle {
                            visible: settingsObj && settingsObj.discordRpcEnabled
                            Layout.fillWidth: true
                            implicitHeight: 136
                            radius: 10
                            color: "#111520"
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.10)
                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 12
                                Item {
                                    Layout.preferredWidth: 112; Layout.preferredHeight: 112
                                    clip: true
                                    Rectangle { anchors.fill: parent; color: "#1d2230"; radius: 8 }
                                    Image {
                                        id: rpcPreviewImage
                                        anchors.fill: parent
                                        source: OsuWaveEngine.artUrl
                                        fillMode: Image.PreserveAspectCrop
                                        sourceSize: Qt.size(256, 256)
                                        smooth: true
                                    }
                                    Text {
                                        anchors.centerIn: parent
                                        visible: rpcPreviewImage.status !== Image.Ready
                                        text: "?"; color: "#94a3b8"
                                        font.pixelSize: 36; font.weight: Font.Bold
                                    }
                                    Rectangle {
                                        anchors.right: parent.right; anchors.bottom: parent.bottom
                                        anchors.rightMargin: 4; anchors.bottomMargin: 4
                                        width: 36; height: 36; radius: 18
                                        color: "#111520"
                                        border.color: "#111520"; border.width: 2
                                        Image {
                                            anchors.fill: parent
                                            anchors.margins: 2
                                            source: OsuWaveEngine.discordRpcSourceIcon
                                            fillMode: Image.PreserveAspectCrop
                                            sourceSize: Qt.size(72, 72)
                                            smooth: true
                                        }
                                        Text {
                                            anchors.centerIn: parent
                                            visible: OsuWaveEngine.discordRpcSourceIcon === ""
                                            text: "♪"; color: "#ffffff"; font.pixelSize: 16; font.weight: Font.Bold
                                        }
                                    }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 3
                                    Text { text: dlg.tr("Discord RPC preview", "Предпросмотр Discord RPC"); color: "#94a3b8"; font.pixelSize: 10 }
                                    Text {
                                        text: dlg.tr("Listening to ", "Играет в ") + (OsuWaveEngine.playerName || "osu!wave")
                                        color: "#ffffff"; font.pixelSize: 12; font.weight: Font.Bold
                                        elide: Text.ElideRight; Layout.fillWidth: true
                                    }
                                    Text { text: OsuWaveEngine.title || dlg.tr("No track", "Нет трека"); color: "#e2e8f0"; font.pixelSize: 11; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
                                    Text {
                                        text: OsuWaveEngine.artist + (OsuWaveEngine.status === "Paused" ? " · " + dlg.tr("Paused", "Пауза") : "")
                                        color: "#94a3b8"; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true; Layout.topMargin: 3
                                        height: 4; radius: 2; color: "#252b3b"
                                        Rectangle {
                                            height: parent.height; radius: 2; color: settingsObj ? settingsObj.accentColor : "#ff5c93"
                                            width: parent.width * Math.max(0, Math.min(1, (Number(OsuWaveEngine.positionSec) || 0) / Math.max(0.001, Number(OsuWaveEngine.lengthSec) || 1)))
                                        }
                                    }
                                    Text {
                                        text: dlg.fmtTime(OsuWaveEngine.positionSec) + " / " + dlg.fmtTime(OsuWaveEngine.lengthSec)
                                        color: "#94a3b8"; font.pixelSize: 10
                                    }
                                    Text { text: "kotsy!wi"; color: "#64748b"; font.pixelSize: 9 }
                                }
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: settingsObj && settingsObj.discordRpcEnabled && OsuWaveEngine.discordRpcImageUploading
                            text: dlg.tr("Preparing cover / source icon...", "Подготовка обложки / иконки источника...")
                            color: "#8892a6"
                            font.pixelSize: 10; wrapMode: Text.WordWrap
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: settingsObj && settingsObj.discordRpcEnabled && OsuWaveEngine.discordRpcImageError !== ""
                            text: dlg.tr("Image upload failed: ", "Не удалось загрузить картинку: ") + OsuWaveEngine.discordRpcImageError
                            color: "#f59e0b"
                            font.pixelSize: 10; wrapMode: Text.WordWrap
                        }
                        Rectangle {
                            visible: settingsObj && settingsObj.discordRpcEnabled
                            Layout.fillWidth: true
                            implicitHeight: rpcOrderCol.implicitHeight + 16
                            radius: 10
                            color: "#111520"
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.10)
                            ColumnLayout {
                                id: rpcOrderCol
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 8
                                spacing: 4
                                Text {
                                    Layout.fillWidth: true
                                    text: dlg.tr("Output order (first two non-empty fields become the Discord lines)", "Порядок вывода (первые два непустых поля становятся строками Discord)")
                                    color: "#8892a6"
                                    font.pixelSize: 10; wrapMode: Text.WordWrap
                                }
                                Repeater {
                                    model: dlg.rpcOrderArray
                                    delegate: RowLayout {
                                        required property string modelData
                                        required property int index
                                        Layout.fillWidth: true; spacing: 6
                                        Text {
                                            Layout.fillWidth: true
                                            text: (index + 1) + ". " + dlg.rpcFieldLabel(modelData)
                                            color: "#ffffff"
                                            font.pixelSize: 11; font.weight: Font.Medium
                                        }
                                        Rectangle {
                                            width: 24; height: 22; radius: 6
                                            opacity: index === 0 ? 0.35 : 1
                                            color: rpcUpMa.containsMouse && index > 0 ? Qt.alpha(settingsObj.accentColor, 0.22) : ("#1d2230")
                                            border.color: Qt.rgba(1, 1, 1, 0.12); border.width: 1
                                            Text { anchors.centerIn: parent; text: "▲"; color: "#cbd5e1"; font.pixelSize: 8 }
                                            MouseArea { id: rpcUpMa; anchors.fill: parent; hoverEnabled: true; onClicked: dlg.moveRpcOrder(index, -1) }
                                        }
                                        Rectangle {
                                            width: 24; height: 22; radius: 6
                                            opacity: index >= dlg.rpcOrderArray.length - 1 ? 0.35 : 1
                                            color: rpcDownMa.containsMouse && index < dlg.rpcOrderArray.length - 1 ? Qt.alpha(settingsObj.accentColor, 0.22) : ("#1d2230")
                                            border.color: Qt.rgba(1, 1, 1, 0.12); border.width: 1
                                            Text { anchors.centerIn: parent; text: "▼"; color: "#cbd5e1"; font.pixelSize: 8 }
                                            MouseArea { id: rpcDownMa; anchors.fill: parent; hoverEnabled: true; onClicked: dlg.moveRpcOrder(index, 1) }
                                        }
                                    }
                                }
                            }
                        }
                        ToggleRow {
                            visible: settingsObj && settingsObj.discordRpcEnabled
                            titleText: dlg.tr("Track / beatmap links", "Ссылки на трек / карту")
                            subText: dlg.tr("Add up to two buttons to the Discord card when a link is available", "Добавлять до двух кнопок в карточку Discord, когда есть ссылка")
                            checked: settingsObj ? settingsObj.discordRpcShowLinks : true
                            onToggled: (v) => settingsObj.discordRpcShowLinks = v
                        }
                        ToggleRow {
                            visible: settingsObj && settingsObj.discordRpcEnabled
                            titleText: dlg.tr("Playback progress bar", "Полоса прогресса воспроизведения")
                            subText: dlg.tr("Show a player-style progress bar with elapsed and total time while playing", "Показывать полоску прогресса как в плеере с прошедшим и общим временем во время воспроизведения")
                            checked: settingsObj ? settingsObj.discordRpcShowTimeline : true
                            onToggled: (v) => settingsObj.discordRpcShowTimeline = v
                        }
                    }
                    Item { Layout.fillHeight: true }
                }
                ColumnLayout {
                    spacing: 10
                    SectionCard {
                        Text { text: dlg.tr("Expanded Widget Variant", "Вариант раскрытого виджета"); color: "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
                        ToggleRow {
                            titleText: dlg.tr("Width-preserving expanded island", "Раскрытие без изменения ширины")
                            subText: dlg.tr("Expanded island keeps the collapsed pill width and does not cover the Key Overlay", "Раскрытый островок сохраняет ширину свёрнутой плашки и не перекрывает оверлей клавиш")
                            checked: settingsObj ? settingsObj.compactExpanded : false
                            onToggled: (v) => { if (settingsObj) settingsObj.compactExpanded = v }
                        }
                    }
                    SectionCard {
                        Text { text: dlg.tr("Expanded Island Font (5 Presets)", "Шрифт раскрытого виджета (5 вариантов)"); color: "#8892a6"; font.pixelSize: 11; font.weight: Font.Bold }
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
                                    color: activeF ? Qt.alpha(settingsObj.accentColor, 0.22) : ((fMa.containsMouse ? "#1d2333" : "#151924"))
                                    border.color: activeF ? settingsObj.accentColor : (Qt.rgba(1, 1, 1, 0.10))
                                    border.width: activeF ? 1.4 : 1
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
                                        Text {
                                            Layout.fillWidth: true
                                            text: modelData.label
                                            font.family: modelData.fam
                                            font.pixelSize: 12
                                            font.weight: activeF ? Font.Bold : Font.Normal
                                            color: "#ffffff"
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
                radius: 15; color: "#151923"
                border.color: Qt.rgba(1, 1, 1, 0.15); border.width: 1
            }

            contentItem: ColumnLayout {
                spacing: 10
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: dlg.tr("Per-Game Top Margin", "Отступ сверху для игр"); color: "#ffffff"; font.pixelSize: 13; font.weight: Font.Bold; Layout.fillWidth: true }
                    Rectangle {
                        width: 24; height: 24; radius: 7
                        color: gClsMa.containsMouse ? Qt.rgba(1,1,1,0.14) : "transparent"
                        scale: gClsMa.pressed ? 0.9 : 1.0
                        Behavior on color { ColorAnimation { duration: Math.round(140 * dlg.animScale) } }
                        Behavior on scale { NumberAnimation { duration: Math.round(120 * dlg.animScale) } }
                        Item {
                            anchors.centerIn: parent; width: 10; height: 10
                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: "#cbd5e1"; rotation: 45 }
                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: "#cbd5e1"; rotation: -45 }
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
                        Text { anchors.centerIn: parent; text: "+"; color: "#ffffff"; font.pixelSize: 15; font.weight: Font.Bold }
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
                            color: "#64748b"; font.pixelSize: 11; wrapMode: Text.WordWrap
                        }
                        Repeater {
                            model: gameMarginPopup.rulesModel
                            delegate: Rectangle {
                                id: ruleItem
                                required property int index
                                required property var modelData
                                readonly property int rowIdx: index
                                width: rulesCol.width; height: 32; radius: 8
                                color: delRMa.containsMouse ? "#242b3d" : ("#1d2230")
                                border.color: delRMa.containsMouse ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(1, 1, 1, 0.08); border.width: 1
                                Behavior on color { ColorAnimation { duration: Math.round(140 * dlg.animScale) } }

                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 6; spacing: 8
                                    Text { text: ruleItem.modelData.proc; color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true; elide: Text.ElideRight }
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
                                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: "#cbd5e1"; rotation: 45 }
                                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: "#cbd5e1"; rotation: -45 }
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
            background: Rectangle { radius: 15; color: "#151923"; border.color: Qt.rgba(1, 1, 1, 0.15); border.width: 1 }

            contentItem: ColumnLayout {
                spacing: 12
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: dlg.tr("Cava Island Settings", "Настройки островка Cava"); color: "#ffffff"; font.pixelSize: 13; font.weight: Font.Bold; Layout.fillWidth: true }
                    Rectangle {
                        width: 24; height: 24; radius: 7; color: ciClsMa.containsMouse ? Qt.rgba(1,1,1,0.14) : "transparent"
                        Item {
                            anchors.centerIn: parent; width: 10; height: 10
                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: "#cbd5e1"; rotation: 45 }
                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: "#cbd5e1"; rotation: -45 }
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
                    Text { text: dlg.tr("Gap from player (px)", "Отступ от плеера (px)"); color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                    NumBox { from: 2; to: 40; value: settingsObj ? settingsObj.cavaIslandGap : 6; onModified: (v) => settingsObj.cavaIslandGap = v }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Text { text: dlg.tr("Island height (px)", "Высота островка (px)"); color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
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
            background: Rectangle { radius: 15; color: "#151923"; border.color: Qt.rgba(1, 1, 1, 0.15); border.width: 1 }
            contentItem: ColumnLayout {
                spacing: 12
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: dlg.tr("Particle Effect Settings", "Настройки частиц"); color: "#ffffff"; font.pixelSize: 13; font.weight: Font.Bold; Layout.fillWidth: true }
                    Rectangle {
                        width: 24; height: 24; radius: 7; color: fxClsMa.containsMouse ? Qt.rgba(1,1,1,0.14) : "transparent"
                        Item {
                            anchors.centerIn: parent; width: 10; height: 10
                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: "#cbd5e1"; rotation: 45 }
                            Rectangle { anchors.centerIn: parent; width: 11; height: 1.6; radius: 1; color: "#cbd5e1"; rotation: -45 }
                        }
                        MouseArea { id: fxClsMa; anchors.fill: parent; hoverEnabled: true; onClicked: fxPopup.close() }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: dlg.tr("Particle count", "Количество частиц"); color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                    NumBox { from: 8; to: 60; step: 4; value: settingsObj ? settingsObj.uiEffectCount : 24; onModified: (v) => settingsObj.uiEffectCount = v }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: dlg.tr("Fall speed", "Скорость падения"); color: "#ffffff"; font.pixelSize: 12; Layout.fillWidth: true }
                    NumBox { from: 1; to: 10; step: 1; value: settingsObj ? settingsObj.uiEffectSpeed : 4; onModified: (v) => settingsObj.uiEffectSpeed = v }
                }
                Item { Layout.fillHeight: true }
            }
        }

    }
}
