import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import QtCore
import org.kde.kirigami as Kirigami
import KotsyWi 1.0

Window {
    id: root
    visible: true
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus

    QtObject {
        id: cfg

        property string lang: "en"
        property bool crosshairHideOnRmb: false
        property bool crosshairSupport: false
        property bool crosshairEnabled: false
        property bool crosshairAutoByProc: true
        property string crosshairProcs: ""
        property string gameMarginsJson: "[]"
        property string crosshairHotkey: "Alt+Shift+Return"
        property string crosshairColor: "#00ff66"
        property real crosshairAlpha: 0.95
        property int crosshairLength: 8
        property int crosshairThickness: 2
        property int crosshairGap: 3
        property int crosshairDotSize: 0
        property int crosshairOutline: 1
        property bool crosshairTStyle: false

        property bool overFullscreen: true
        property int alignMode: 1
        property int topMargin: 8
        property int panelOffset: 0
        property int miniWidth: 280
        property int miniHeight: 34
        property int miniRadius: 17
        property int fullWidth: 430
        property int fullHeight: 162
        property color accentColor: "#ff5c93"
        property int coverDim: 35
        property int ctrlBarOpacity: 85
        property bool showMiniControls: true
        property string miniStickerUrl: ""
        property string miniStickerPos: "left"
        property int miniStickerSize: 22
        property string miniStickerFit: "fit"
        property int miniStickerZoom: 100
        property int miniStickerRadius: 20
        property int miniStickerOffsetX: 0
        property int miniStickerOffsetY: 0
        property bool showTimeLabels: true
        property string idleBgMode: "color"
        property color idleBgColor: "#141822"
        property string idleBgImage: ""
        property string idleBgFillMode: "crop"
        property int idleBgPosY: 0
        property string idleTitleText: "osu!wave"
        property string idleSubText: ""
        property bool cavaEnabled: true
        property bool miniCavaEnabled: true
        property string miniCavaPos: "bottom"
        property string cavaRenderMode: "bars"
        property string cavaColorMode: "accent"
        property int cavaBars: 44
        property int cavaOpacity: 70
        property int cavaFps: 60
        property int cavaSensitivity: 120
        property bool cavaMonstercat: true
        property int cavaNoiseReduction: 23
        property bool detectOsuClient: true
        property bool showOsuMapSync: true
        property bool autoPauseOnOsu: false

        property bool cavaIslandEnabled: false
        property string cavaIslandPos: "bottom"
        property int cavaIslandGap: 6
        property int cavaIslandHeight: 22

        property bool manualDragEnabled: false
        property bool manualDragEditing: false
        property int manualDragX: -1
        property int manualDragY: -1

        property bool _loaded: false
        function loadFromDisk() {
            try {
                var raw = OsuWaveEngine.loadConfigJson()
                var data = JSON.parse(raw)
                for (var k in data) {
                    if (cfg.hasOwnProperty(k) && typeof cfg[k] !== "function" && k !== "_loaded" && k !== "manualDragEditing") {
                        cfg[k] = data[k]
                    }
                }
            } catch (e) {}
            _loaded = true
            if (manualDragEnabled && manualDragX < 0) manualDragEditing = true
        }
        function saveToDisk() {
            if (!_loaded) return
            var out = {}
            for (var k in cfg) {
                if (k.indexOf("_") === 0 || k === "objectName" || k === "manualDragEditing") continue
                var v = cfg[k]
                if (typeof v === "boolean" || typeof v === "number" || typeof v === "string") {
                    out[k] = v
                }
            }
            OsuWaveEngine.saveConfigJson(JSON.stringify(out, null, 2))
        }

    }
    Timer { id: saveDebounce; interval: 250; onTriggered: cfg.saveToDisk() }

    readonly property bool isRu: cfg.lang === "ru"
    function tr(en, ru) { return isRu ? ru : en }
    property bool expanded: false
    property real layerShiftY: 0
    property real layerScale: 1.0

    readonly property bool isOsuActive: cfg.detectOsuClient && OsuWaveEngine.osuClient !== ""
    readonly property bool hasActiveMedia: !isOsuActive && OsuWaveEngine.playerBus !== "" && (OsuWaveEngine.status === "Playing" || OsuWaveEngine.status === "Paused")
    readonly property bool useOsuMap: cfg.showOsuMapSync && OsuWaveEngine.osuPlaying && OsuWaveEngine.osuMapTitle !== ""
    readonly property string trackTitle: useOsuMap ? OsuWaveEngine.osuMapTitle : (hasActiveMedia ? OsuWaveEngine.title : cfg.idleTitleText)
    readonly property string trackArtist: useOsuMap ? (OsuWaveEngine.osuMapDiff !== "" ? "[" + OsuWaveEngine.osuMapDiff + "]" : "") : (hasActiveMedia ? OsuWaveEngine.artist : cfg.idleSubText)
    readonly property string trackArt: useOsuMap ? OsuWaveEngine.osuMapArt : (hasActiveMedia ? OsuWaveEngine.artUrl : "")
    readonly property string dispArt: trackArt !== "" ? trackArt : (cfg.idleBgMode === "image" ? cfg.idleBgImage : "")
    readonly property bool isPlaying: useOsuMap ? true : (OsuWaveEngine.status === "Playing")
    readonly property double curPosSec: useOsuMap ? OsuWaveEngine.osuPosSec : OsuWaveEngine.positionSec
    readonly property double curLenSec: useOsuMap ? OsuWaveEngine.osuLenSec : OsuWaveEngine.lengthSec
    property real progress: curLenSec > 0 ? Math.min(1.0, Math.max(0.0, curPosSec / curLenSec)) : 0.0
    Behavior on progress { NumberAnimation { duration: 460; easing.type: Easing.Linear } }

        readonly property int baseWindowW: Math.max(cfg.fullWidth, cfg.miniWidth) + (cfg.cavaIslandEnabled && (cfg.cavaIslandPos === "left" || cfg.cavaIslandPos === "right") ? (cfg.miniWidth + cfg.cavaIslandGap + 24) : 24)
    readonly property int dragExpandDir: (cfg.manualDragX < Screen.width * 0.33) ? 0 : ((cfg.manualDragX + cfg.miniWidth > Screen.width * 0.67) ? 2 : 1)
    readonly property int customWinLeft: {
        var miniW = cfg.miniWidth + (cfg.miniStickerUrl !== "" && cfg.miniStickerPos !== "top" ? cfg.miniStickerSize + 6 : 0)
        var targetLeft = cfg.manualDragX - 4
        if (dragExpandDir === 2) targetLeft = (cfg.manualDragX + miniW) - baseWindowW + 8
        else if (dragExpandDir === 1) targetLeft = (cfg.manualDragX + Math.round(miniW / 2)) - Math.round(baseWindowW / 2)
        return Math.max(0, Math.min(Screen.width - root.baseWindowW, Math.round(targetLeft)))
    }
    readonly property int targetW: expanded ? cfg.fullWidth : (cfg.miniWidth + (cfg.miniStickerUrl !== "" && cfg.miniStickerPos !== "top" ? cfg.miniStickerSize + 6 : 0))
    readonly property int targetH: expanded ? ((isOsuActive && !useOsuMap && !hasActiveMedia) ? 118 : cfg.fullHeight) : cfg.miniHeight
    width: (cfg.manualDragEnabled && cfg.manualDragEditing) ? Screen.width : (Math.max(cfg.fullWidth, cfg.miniWidth) + (cfg.cavaIslandEnabled && (cfg.cavaIslandPos === "left" || cfg.cavaIslandPos === "right") ? (cfg.miniWidth + cfg.cavaIslandGap + 24) : 24))
    height: (cfg.manualDragEnabled && cfg.manualDragEditing) ? Screen.height : (Math.max(cfg.fullHeight, cfg.miniHeight) + Math.round(root.gameShiftY) + (cfg.crosshairSupport ? 375 : 335))

    readonly property real targetGameShiftY: (!cfg.manualDragEnabled && OsuWaveEngine.activeGameTopMargin >= 0) ? Math.max(0, OsuWaveEngine.activeGameTopMargin - (cfg.topMargin + cfg.panelOffset)) : 0
    property real gameShiftY: targetGameShiftY
    Behavior on gameShiftY { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
    onGameShiftYChanged: updateMask()

    function syncLayerShell() {
        if (cfg.manualDragEnabled) {
            if (cfg.manualDragEditing) {
                IslandHelper.applyCustomPosWindow(root, cfg.overFullscreen, 0, 0, true)
                if (cfg.manualDragX < 0) cfg.manualDragX = Math.max(20, Math.round((Screen.width - root.targetW) / 2))
                if (cfg.manualDragY < 0) cfg.manualDragY = Math.max(10, cfg.topMargin + cfg.panelOffset)
            } else {
                IslandHelper.applyCustomPosWindow(root, cfg.overFullscreen, root.customWinLeft, Math.max(0, cfg.manualDragY - 4), false)
            }
        } else {
            IslandHelper.applyIslandWindow(root, cfg.overFullscreen, cfg.alignMode, cfg.topMargin + cfg.panelOffset)
        }
        updateMask()
    }
    function updateMask() {
        var minX = Math.round(islandBox.x)
        var minY = Math.round(islandBox.y)
        var maxX = Math.round(islandBox.x + islandBox.width)
        var maxY = Math.round(islandBox.y + islandBox.height)
        if (cfg.manualDragEnabled && cfg.manualDragEditing) {
            minX = Math.max(0, minX - 48)
            minY = Math.max(0, minY - 48)
            maxX = Math.min(root.width, maxX + 48)
            maxY = Math.min(root.height, maxY + 48)
        } else if (cavaDetachedPill.visible && cavaDetachedPill.opacity > 0.05) {
            minX = Math.min(minX, Math.round(cavaDetachedPill.x))
            minY = Math.min(minY, Math.round(cavaDetachedPill.y))
            maxX = Math.max(maxX, Math.round(cavaDetachedPill.x + cavaDetachedPill.width))
            maxY = Math.max(maxY, Math.round(cavaDetachedPill.y + cavaDetachedPill.height))
        }
        IslandHelper.setInputMask(
            root, minX, minY, Math.max(1, maxX - minX), Math.max(1, maxY - minY),
            ctxPopup.visible,
            Math.round(islandBox.x + ctxPopup.x),
            Math.round(islandBox.y + ctxPopup.y),
            Math.round(ctxPopup.width),
            Math.round(ctxPopup.height)
        )
    }
    function syncEngine() {
        OsuWaveEngine.configureCava(cfg.cavaEnabled || cfg.miniCavaEnabled, cfg.cavaFps, cfg.cavaBars, cfg.cavaMonstercat, false, cfg.cavaNoiseReduction, 50, 15000, cfg.cavaSensitivity)
        OsuWaveEngine.configureOsuDetect(cfg.detectOsuClient, cfg.showOsuMapSync, cfg.autoPauseOnOsu)
    }

    SequentialAnimation {
        id: floatTransitionAnim
        ParallelAnimation {
            NumberAnimation { target: root; property: "layerShiftY"; to: -14; duration: 130; easing.type: Easing.InCubic }
            NumberAnimation { target: root; property: "layerScale"; to: 0.94; duration: 130; easing.type: Easing.InCubic }
        }
        ScriptAction { script: root.syncLayerShell() }
        ParallelAnimation {
            NumberAnimation { target: root; property: "layerShiftY"; to: 0; duration: 260; easing.type: Easing.OutBack }
            NumberAnimation { target: root; property: "layerScale"; to: 1.0; duration: 260; easing.type: Easing.OutBack }
        }
    }

    Component.onCompleted: { cfg.loadFromDisk(); OsuWaveEngine.lang = cfg.lang; OsuWaveEngine.crosshairFeatureEnabled = cfg.crosshairSupport; OsuWaveEngine.crosshairProcessList = cfg.crosshairProcs; OsuWaveEngine.crosshairHotkey = cfg.crosshairHotkey
            OsuWaveEngine.gameMarginsJson = cfg.gameMarginsJson; syncLayerShell(); syncEngine() }
    onVisibleChanged: if (visible) syncLayerShell()
    onWidthChanged: syncLayerShell()
    onHeightChanged: syncLayerShell()

    Connections {
        target: cfg
        function onLangChanged() { OsuWaveEngine.lang = cfg.lang ; saveDebounce.restart() }
        function onCrosshairSupportChanged() { OsuWaveEngine.crosshairFeatureEnabled = cfg.crosshairSupport ; saveDebounce.restart() }
        function onCrosshairProcsChanged() { OsuWaveEngine.crosshairProcessList = cfg.crosshairProcs ; saveDebounce.restart() }
        function onCrosshairHotkeyChanged() { OsuWaveEngine.crosshairHotkey = cfg.crosshairHotkey
            OsuWaveEngine.gameMarginsJson = cfg.gameMarginsJson }
        function onGameMarginsJsonChanged() { OsuWaveEngine.gameMarginsJson = cfg.gameMarginsJson ; saveDebounce.restart() }
        function onOverFullscreenChanged() { floatTransitionAnim.restart() ; saveDebounce.restart() }
        function onAlignModeChanged() { floatTransitionAnim.restart() ; saveDebounce.restart() }
        function onTopMarginChanged() { root.syncLayerShell() ; saveDebounce.restart() }
        function onPanelOffsetChanged() { root.syncLayerShell() ; saveDebounce.restart() }
        function onCavaEnabledChanged() { root.syncEngine() ; saveDebounce.restart() }
        function onMiniCavaEnabledChanged() { root.syncEngine() ; saveDebounce.restart() }
        function onCavaBarsChanged() { root.syncEngine() ; saveDebounce.restart() }
        function onCavaFpsChanged() { root.syncEngine() ; saveDebounce.restart() }
        function onCavaSensitivityChanged() { root.syncEngine() ; saveDebounce.restart() }
        function onCavaMonstercatChanged() { root.syncEngine() ; saveDebounce.restart() }
        function onCavaNoiseReductionChanged() { root.syncEngine() ; saveDebounce.restart() }
        function onDetectOsuClientChanged() { root.syncEngine() ; saveDebounce.restart() }
        function onShowOsuMapSyncChanged() { root.syncEngine() ; saveDebounce.restart() }
        function onAutoPauseOnOsuChanged() { root.syncEngine() ; saveDebounce.restart() }
    }

    function formatTime(sec) { var s = Math.max(0, Math.floor(sec)); return Math.floor(s / 60) + ":" + ((s % 60) < 10 ? "0" + (s % 60) : (s % 60)) }

    Gradient { id: whiteToAccentGrad; GradientStop { position: 0.0; color: "#ffffff" } GradientStop { position: 1.0; color: cfg.accentColor } }
    Gradient { id: accentToWhiteGrad; GradientStop { position: 0.0; color: cfg.accentColor } GradientStop { position: 1.0; color: "#ffffff" } }

    property int targetSettingsTab: 0
    function openSettingsTab(tabIdx) {
        targetSettingsTab = tabIdx
        if (!settingsLoader.active) {
            OsuWaveEngine.captureBaseMemory()
            settingsLoader.active = true
        } else if (settingsLoader.item) {
            settingsLoader.item.openSettings(tabIdx)
        }
    }



    Binding { target: OsuWaveEngine; property: "uiWindowsLoaded"; value: settingsLoader.active || crosshairLoader.active || systemLoader.active }

    Loader {
        id: systemLoader
        active: false
        source: "SystemWindow.qml"
        onLoaded: {
            item.settingsObj = cfg
            item.openSystemWindow()
        }
    }

    Loader {
        id: crosshairLoader
        active: false
        source: "CrosshairWindow.qml"
        onLoaded: {
            item.settingsObj = cfg
            item.openCrosshairSettings()
        }
    }

    Loader {
        id: settingsLoader
        active: false
        source: "SettingsWindow.qml"
        onLoaded: { item.settingsObj = cfg; item.openSettings(root.targetSettingsTab) }
    }


    Item {
        id: dragGridOverlay
        anchors.fill: parent
        visible: cfg.manualDragEnabled && cfg.manualDragEditing
        property bool nearIsland: dragHoverArea.containsMouse || islandDragArea.drag.active
        opacity: nearIsland ? 1.0 : 0.18
        Behavior on opacity { NumberAnimation { duration: 220 } }

        Canvas {
            anchors.fill: parent
            onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                ctx.strokeStyle = "rgba(56, 189, 248, 0.22)"
                ctx.lineWidth = 1
                for (var x = 0; x < width; x += 32) { ctx.beginPath(); ctx.moveTo(x, 0); ctx.lineTo(x, height); ctx.stroke() }
                for (var y = 0; y < height; y += 32) { ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(width, y); ctx.stroke() }
                ctx.strokeStyle = "rgba(56, 189, 248, 0.55)"
                ctx.beginPath(); ctx.moveTo(width / 2, 0); ctx.lineTo(width / 2, height); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(0, height / 2); ctx.lineTo(width, height / 2); ctx.stroke()
            }
        }

        Rectangle {
            anchors.top: parent.top; anchors.topMargin: 16; anchors.horizontalCenter: parent.horizontalCenter
            height: 30; radius: 15; width: hintTxt.implicitWidth + 24
            color: "#141824"; border.color: cfg.accentColor; border.width: 1
            Text {
                id: hintTxt; anchors.centerIn: parent; color: "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold
                text: root.tr("Drag island to position, then expand it and click Apply", "Перетащите остров, затем разверните его и нажмите «Применить»")
            }
        }
    }

    Rectangle {
        id: cavaDetachedPill
        readonly property int pillW: Math.max(80, cfg.miniWidth - 40)
        readonly property int pillH: Math.max(14, cfg.cavaIslandHeight)
        visible: cfg.cavaIslandEnabled && cfg.miniCavaEnabled
        opacity: root.expanded ? 0.0 : 1.0
        scale: root.expanded ? 0.72 : 1.0
        Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutBack } }

        width: pillW; height: pillH; radius: pillH / 2
        color: "#0b0e14"
        border.color: Qt.rgba(1, 1, 1, 0.14); border.width: 1

        x: root.expanded ? (islandBox.x + (islandBox.width - width) / 2)
           : (cfg.cavaIslandPos === "left" ? (islandBox.x - width - cfg.cavaIslandGap)
              : (cfg.cavaIslandPos === "right" ? (islandBox.x + islandBox.width + cfg.cavaIslandGap)
                 : (islandBox.x + (islandBox.width - width) / 2)))

        y: root.expanded ? (islandBox.y + (islandBox.height - height) / 2)
           : (cfg.cavaIslandPos === "bottom" ? (islandBox.y + islandBox.height + cfg.cavaIslandGap)
              : (islandBox.y + (islandBox.height - height) / 2))

        Behavior on x { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
        onXChanged: root.updateMask()
        onYChanged: root.updateMask()

        Row {
            anchors.centerIn: parent; spacing: 2
            Repeater {
                model: OsuWaveEngine.spectrum
                Rectangle {
                    width: Math.max(2, Math.floor((cavaDetachedPill.width - 20) / Math.max(1, OsuWaveEngine.spectrum.length)) - 1)
                    height: Math.max(3, Math.round(modelData * (cavaDetachedPill.height - 6)))
                    radius: width / 2
                    anchors.verticalCenter: parent.verticalCenter
                    color: cfg.accentColor
                }
            }
        }
    }

    Item {
        id: islandBox
        y: cfg.manualDragEnabled ? (cfg.manualDragEditing ? cfg.manualDragY : 4) : (4 + root.layerShiftY + root.gameShiftY)
        x: {
            if (!cfg.manualDragEnabled) {
                return cfg.alignMode === 0 ? 4 : (cfg.alignMode === 2 ? Math.round(parent.width - width - 4) : Math.round((parent.width - width) / 2))
            }
            if (cfg.manualDragEditing) return cfg.manualDragX
            var miniW = cfg.miniWidth + (cfg.miniStickerUrl !== "" && cfg.miniStickerPos !== "top" ? cfg.miniStickerSize + 6 : 0)
            var relMiniX = cfg.manualDragX - root.customWinLeft
            var rawX = relMiniX
            if (root.dragExpandDir === 2) rawX = (relMiniX + miniW) - width
            else if (root.dragExpandDir === 1) rawX = (relMiniX + Math.round(miniW / 2)) - Math.round(width / 2)
            return Math.max(4, Math.min(parent.width - width - 4, Math.round(rawX)))
        }
        width: root.targetW; height: root.targetH; scale: root.layerScale; transformOrigin: Item.Top
        onXChanged: root.updateMask()
        onYChanged: root.updateMask()
        onWidthChanged: root.updateMask()
        onHeightChanged: root.updateMask()
        Behavior on width { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        Behavior on height { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

        MouseArea {
            id: dragHoverArea
            anchors.fill: parent; anchors.margins: -45
            visible: cfg.manualDragEnabled && cfg.manualDragEditing
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
        }

        MouseArea {
            id: islandDragArea
            anchors.fill: parent
            z: 40
            visible: cfg.manualDragEnabled && cfg.manualDragEditing
            hoverEnabled: true
            cursorShape: Qt.SizeAllCursor
            property point pressPos: Qt.point(0, 0)
            property bool moved: false
            onPressed: (m) => { pressPos = Qt.point(m.x, m.y); moved = false }
            onPositionChanged: (m) => {
                if (!pressed) return
                var dx = m.x - pressPos.x
                var dy = m.y - pressPos.y
                if (!moved && (Math.abs(dx) > 3 || Math.abs(dy) > 3)) moved = true
                if (!moved) return
                var nx = Math.round(islandBox.x + dx)
                var ny = Math.round(islandBox.y + dy)
                var centerX = Math.round((root.width - islandBox.width) / 2)
                if (Math.abs(nx - centerX) <= 8) nx = centerX
                cfg.manualDragX = Math.max(0, Math.min(root.width - islandBox.width, nx))
                cfg.manualDragY = Math.max(0, Math.min(root.height - islandBox.height, ny))
                root.updateMask()
            }
            onReleased: {
                if (!moved) root.expanded = !root.expanded
                root.updateMask()
            }
        }

        Rectangle {
            visible: cfg.manualDragEnabled && cfg.manualDragEditing && root.expanded
            z: 60
            anchors.bottom: parent.bottom; anchors.bottomMargin: 8; anchors.horizontalCenter: parent.horizontalCenter
            height: 28; radius: 14; width: applyDragTxt.implicitWidth + 28
            color: applyDragMa.containsMouse ? Qt.lighter(cfg.accentColor, 1.12) : cfg.accentColor
            border.color: "#ffffff"; border.width: 1
            Text {
                id: applyDragTxt; anchors.centerIn: parent
                text: root.tr("Apply position", "Применить")
                color: "#ffffff"; font.pixelSize: 11; font.weight: Font.Bold
            }
            MouseArea {
                id: applyDragMa; anchors.fill: parent; hoverEnabled: true
                onClicked: {
                    cfg.manualDragEditing = false
                    root.expanded = false
                    cfg.saveToDisk()
                }
            }
        }


        Kirigami.ShadowedRectangle {
            id: cardBg; anchors.fill: parent
            radius: root.expanded ? 10 : cfg.miniRadius; Behavior on radius { NumberAnimation { duration: 240 } }
            color: cfg.idleBgColor; border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.22)

            Item {
                id: artSrc
                width: cardBg.width - 2; height: cardBg.height - 2
                visible: false; layer.enabled: true; layer.smooth: true
                Rectangle { anchors.fill: parent; color: cfg.idleBgColor }
                Image {
                    anchors.horizontalCenter: parent.horizontalCenter
                    readonly property bool isCustomBg: root.trackArt === "" && cfg.idleBgMode === "image"
                    readonly property bool isFit: isCustomBg && cfg.idleBgFillMode === "fit"
                    readonly property real ratio: (implicitWidth > 0 && implicitHeight > 0) ? (implicitWidth / implicitHeight) : (16.0 / 9.0)
                    width: isFit ? Math.min(parent.width, parent.height * ratio) : Math.max(parent.width, parent.height * ratio)
                    height: isFit ? Math.min(parent.height, parent.width / ratio) : Math.max(parent.height, parent.width / ratio)
                    y: isCustomBg && !isFit ? -Math.max(0, height - parent.height) * ((cfg.idleBgPosY + 50) / 100.0) : ((parent.height - height) * 0.5)
                    source: root.dispArt
                    fillMode: Image.Stretch
                    sourceSize.width: 1280
                    opacity: root.dispArt !== "" ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: 260 } }
                }
                }
            }

            Kirigami.ShadowedTexture {
                anchors.fill: parent; anchors.margins: 1
                radius: Math.max(0, cardBg.radius - 1)
                source: artSrc
            }

            Kirigami.ShadowedRectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Math.max(0, cardBg.radius - 1)
                color: Qt.rgba(0, 0, 0, cfg.coverDim / 100.0)
            }

            Kirigami.ShadowedRectangle {
                visible: root.expanded && (root.hasActiveMedia || root.useOsuMap)
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.leftMargin: 1; anchors.rightMargin: 1; anchors.bottomMargin: 1
                height: root.useOsuMap ? 44 : 52
                color: Qt.rgba(0.03, 0.04, 0.07, cfg.ctrlBarOpacity / 100.0)
                corners.bottomLeftRadius: 8.5
                corners.bottomRightRadius: 8.5
            }

            Rectangle {
                id: progTrack
                visible: (root.hasActiveMedia || root.useOsuMap) && root.curLenSec > 0
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.leftMargin: root.expanded ? 10 : Math.max(14, cfg.miniRadius * 0.9)
                anchors.rightMargin: root.expanded ? 10 : Math.max(14, cfg.miniRadius * 0.9)
                anchors.bottomMargin: root.expanded ? 5 : 2.5
                height: root.expanded ? 3 : 2
                radius: height / 2
                color: Qt.rgba(1, 1, 1, 0.20)

                Rectangle {
                    anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                    width: parent.width * root.progress
                    radius: parent.radius
                    color: cfg.accentColor
                }
            }

            Item {
                id: cavaBox
                readonly property real sidePad: root.expanded ? 4 : Math.max(12, cfg.miniRadius * 0.85)
                anchors.left: parent.left; anchors.right: parent.right
                anchors.leftMargin: sidePad; anchors.rightMargin: sidePad
                anchors.top: (!root.expanded && cfg.miniCavaPos === "top") ? parent.top : undefined
                anchors.bottom: (root.expanded || cfg.miniCavaPos === "bottom") ? parent.bottom : undefined
                anchors.bottomMargin: root.expanded ? (root.useOsuMap ? 45 : (root.hasActiveMedia ? 53 : 10)) : 3
                anchors.topMargin: (!root.expanded && cfg.miniCavaPos === "top") ? 3 : 0
                height: root.expanded ? (parent.height - ((root.hasActiveMedia || root.useOsuMap) ? 64 : 48)) : (parent.height * 0.72)
                visible: root.expanded ? cfg.cavaEnabled : cfg.miniCavaEnabled
                opacity: cfg.cavaOpacity / 100.0

                Row {
                    id: cavaRow; anchors.fill: parent; spacing: cfg.cavaRenderMode === "bars" ? 1.5 : 3; visible: cfg.cavaRenderMode !== "wave"
                    readonly property int cnt: Math.min(cfg.cavaBars, root.expanded ? 64 : 32)
                    Repeater {
                        model: cavaRow.cnt
                        Item {
                            width: Math.max(1.5, (cavaRow.width - (cavaRow.cnt - 1) * cavaRow.spacing) / cavaRow.cnt); height: cavaRow.height
                            readonly property real v: Math.min(1.0, Math.max(0.0, (OsuWaveEngine.bars[index] || 0) / 100.0))
                            readonly property bool isTop: !root.expanded && cfg.miniCavaPos === "top"
                            Rectangle {
                                width: parent.width; height: Math.max(2, parent.height * v); y: parent.isTop ? 0 : (parent.height - height)
                                radius: cfg.cavaRenderMode === "bars" ? 0 : (width / 2)
                                color: cfg.cavaColorMode === "rainbow" ? Qt.hsla(index / Math.max(1, cavaRow.cnt), 0.85, 0.62, 1.0) : cfg.accentColor
                                gradient: cfg.cavaColorMode === "gradient" ? (parent.isTop ? accentToWhiteGrad : whiteToAccentGrad) : null
                            }
                        }
                    }
                }

                Canvas {
                    id: waveCanvas; anchors.fill: parent; visible: cfg.cavaRenderMode === "wave"
                    property var tickBars: OsuWaveEngine.bars; onTickBarsChanged: if (visible) requestPaint()
                    onPaint: {
                        var ctx = getContext("2d"); ctx.clearRect(0, 0, width, height)
                        var n = tickBars ? tickBars.length : 0; if (n < 2) return
                        var isTop = !root.expanded && cfg.miniCavaPos === "top", pad = 1.5, drawW = Math.max(1, width - pad * 2), step = drawW / (n - 1)
                        ctx.beginPath(); ctx.moveTo(pad, isTop ? 0 : height)
                        for (var i = 0; i < n; i++) {
                            var v = Math.min(1.0, Math.max(0.0, (tickBars[i] || 0) / 100.0)), x = pad + i * step, y = isTop ? (v * (height - 4) + 1) : (height - v * (height - 4) - 1)
                            if (i === 0) ctx.lineTo(x, y)
                            else { var pX = pad + (i - 1) * step, pV = Math.min(1.0, Math.max(0.0, (tickBars[i - 1] || 0) / 100.0)), pY = isTop ? (pV * (height - 4) + 1) : (height - pV * (height - 4) - 1); ctx.quadraticCurveTo(pX, pY, (pX + x) / 2, (pY + y) / 2) }
                        }
                        ctx.lineTo(pad + drawW, isTop ? 0 : height); ctx.closePath()
                        var grad = ctx.createLinearGradient(0, isTop ? height : 0, 0, isTop ? 0 : height)
                        if (cfg.cavaColorMode === "gradient") { grad.addColorStop(0.0, "#ffffff"); grad.addColorStop(0.6, cfg.accentColor); grad.addColorStop(1.0, "transparent") } else { grad.addColorStop(0.0, cfg.accentColor); grad.addColorStop(1.0, "transparent") }
                        ctx.fillStyle = grad; ctx.fill(); ctx.lineWidth = 1.8; ctx.strokeStyle = cfg.cavaColorMode === "gradient" ? "#ffffff" : cfg.accentColor; ctx.stroke()
                    }
                }
            }

            MouseArea {
                anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: (m) => { if (m.button === Qt.RightButton) ctxPopup.openMenu(m.x, m.y); else if (ctxPopup.visible) ctxPopup.close(); else root.expanded = !root.expanded }
            }

            RowLayout {
                opacity: root.expanded ? 0.0 : 1.0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                anchors.fill: parent
                anchors.leftMargin: (cfg.miniStickerUrl !== "" && cfg.miniStickerPos === "left") ? 8 : 12
                anchors.rightMargin: 8
                spacing: 6

                Item {
                    visible: cfg.miniStickerUrl !== "" && cfg.miniStickerPos === "left"
                    Layout.preferredWidth: cfg.miniStickerSize
                    Layout.preferredHeight: cfg.miniStickerSize
                    Layout.alignment: Qt.AlignVCenter
                    clip: true
                    readonly property bool isGif: cfg.miniStickerUrl.toString().toLowerCase().endsWith(".gif")
                    Item {
                        id: stLeftSrc
                        anchors.fill: parent
                        visible: cfg.miniStickerRadius === 0
                        layer.enabled: cfg.miniStickerRadius > 0
                        layer.smooth: true
                        layer.textureSize: Qt.size(128, 128)
                        Image {
                            visible: !parent.parent.isGif
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: parent.width * (cfg.miniStickerOffsetX / 100.0)
                            anchors.verticalCenterOffset: parent.height * (cfg.miniStickerOffsetY / 100.0)
                            width: parent.width * (cfg.miniStickerZoom / 100.0)
                            height: parent.height * (cfg.miniStickerZoom / 100.0)
                            source: parent.parent.isGif ? "" : cfg.miniStickerUrl
                            fillMode: cfg.miniStickerFit === "crop" ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                            sourceSize: Qt.size(128, 128)
                            smooth: true
                            mipmap: true
                        }
                        AnimatedImage {
                            visible: parent.parent.isGif
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: parent.width * (cfg.miniStickerOffsetX / 100.0)
                            anchors.verticalCenterOffset: parent.height * (cfg.miniStickerOffsetY / 100.0)
                            width: parent.width * (cfg.miniStickerZoom / 100.0)
                            height: parent.height * (cfg.miniStickerZoom / 100.0)
                            source: parent.parent.isGif ? cfg.miniStickerUrl : ""
                            playing: parent.parent.isGif && cfg.miniStickerPos === "left" && !root.expanded
                            fillMode: cfg.miniStickerFit === "crop" ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                            smooth: true
                        }
                    }
                    Kirigami.ShadowedTexture {
                        anchors.fill: parent
                        radius: parent.width * (cfg.miniStickerRadius / 100.0)
                        source: stLeftSrc
                        visible: cfg.miniStickerRadius > 0
                    }
                }

                Text {
                    Layout.fillWidth: true
                    text: root.trackArtist !== "" ? (root.trackTitle + " - " + root.trackArtist) : root.trackTitle
                    color: "#ffffff"; elide: Text.ElideRight; font.pixelSize: 11; font.weight: Font.DemiBold
                }

                Item {
                    visible: cfg.miniStickerUrl !== "" && cfg.miniStickerPos === "right"
                    Layout.preferredWidth: cfg.miniStickerSize
                    Layout.preferredHeight: cfg.miniStickerSize
                    Layout.alignment: Qt.AlignVCenter
                    clip: true
                    readonly property bool isGif: cfg.miniStickerUrl.toString().toLowerCase().endsWith(".gif")
                    Item {
                        id: stRightSrc
                        anchors.fill: parent
                        visible: cfg.miniStickerRadius === 0
                        layer.enabled: cfg.miniStickerRadius > 0
                        layer.smooth: true
                        layer.textureSize: Qt.size(128, 128)
                        Image {
                            visible: !parent.parent.isGif
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: parent.width * (cfg.miniStickerOffsetX / 100.0)
                            anchors.verticalCenterOffset: parent.height * (cfg.miniStickerOffsetY / 100.0)
                            width: parent.width * (cfg.miniStickerZoom / 100.0)
                            height: parent.height * (cfg.miniStickerZoom / 100.0)
                            source: parent.parent.isGif ? "" : cfg.miniStickerUrl
                            fillMode: cfg.miniStickerFit === "crop" ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                            sourceSize: Qt.size(128, 128)
                            smooth: true
                            mipmap: true
                        }
                        AnimatedImage {
                            visible: parent.parent.isGif
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: parent.width * (cfg.miniStickerOffsetX / 100.0)
                            anchors.verticalCenterOffset: parent.height * (cfg.miniStickerOffsetY / 100.0)
                            width: parent.width * (cfg.miniStickerZoom / 100.0)
                            height: parent.height * (cfg.miniStickerZoom / 100.0)
                            source: parent.parent.isGif ? cfg.miniStickerUrl : ""
                            playing: parent.parent.isGif && cfg.miniStickerPos === "right" && !root.expanded
                            fillMode: cfg.miniStickerFit === "crop" ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                            smooth: true
                        }
                    }
                    Kirigami.ShadowedTexture {
                        anchors.fill: parent
                        radius: parent.width * (cfg.miniStickerRadius / 100.0)
                        source: stRightSrc
                        visible: cfg.miniStickerRadius > 0
                    }
                }

                RowLayout {
                    spacing: 2; visible: root.hasActiveMedia && !root.useOsuMap && cfg.showMiniControls
                    QQC2.ToolButton {
                        background: Rectangle { radius: 11; color: parent.hovered ? Qt.rgba(1, 1, 1, 0.14) : "transparent" }
                        padding: 0; implicitWidth: 22; implicitHeight: 22
                        icon.name: "media-skip-backward"; icon.color: "#ffffff"; icon.width: 13; icon.height: 13
                        onClicked: OsuWaveEngine.previousTrack()
                    }
                    QQC2.ToolButton {
                        background: Rectangle { radius: 12; color: parent.hovered ? Qt.rgba(1, 1, 1, 0.16) : "transparent" }
                        padding: 0; implicitWidth: 24; implicitHeight: 24
                        icon.name: root.isPlaying ? "media-playback-pause" : "media-playback-start"; icon.color: "#ffffff"; icon.width: 14; icon.height: 14
                        onClicked: OsuWaveEngine.playPause()
                    }
                    QQC2.ToolButton {
                        background: Rectangle { radius: 11; color: parent.hovered ? Qt.rgba(1, 1, 1, 0.14) : "transparent" }
                        padding: 0; implicitWidth: 22; implicitHeight: 22
                        icon.name: "media-skip-forward"; icon.color: "#ffffff"; icon.width: 13; icon.height: 13
                        onClicked: OsuWaveEngine.nextTrack()
                    }
                }
            }

            Item {
                visible: !root.expanded && cfg.miniStickerUrl !== "" && false
                opacity: root.expanded ? 0.0 : 1.0
                Behavior on opacity { NumberAnimation { duration: 150 } }
                width: cfg.miniStickerSize + 4
                height: cfg.miniStickerSize + 4
                x: 14 + (cfg.miniStickerOffsetX * 0.5)
                y: -(height * 0.42) + (cfg.miniStickerOffsetY * 0.3)
                clip: cfg.miniStickerFit === "crop"
                z: 5
                readonly property bool isGif: cfg.miniStickerUrl.toString().toLowerCase().endsWith(".gif")
                Image {
                    visible: !parent.isGif
                    anchors.centerIn: parent
                    width: parent.width * (cfg.miniStickerZoom / 100.0)
                    height: parent.height * (cfg.miniStickerZoom / 100.0)
                    source: parent.isGif ? "" : cfg.miniStickerUrl
                    fillMode: cfg.miniStickerFit === "crop" ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                    sourceSize: Qt.size(128, 128)
                    smooth: true
                    mipmap: true
                }
                AnimatedImage {
                    visible: parent.isGif
                    anchors.centerIn: parent
                    width: parent.width * (cfg.miniStickerZoom / 100.0)
                    height: parent.height * (cfg.miniStickerZoom / 100.0)
                    source: parent.isGif ? cfg.miniStickerUrl : ""
                    playing: parent.visible && parent.isGif
                    fillMode: cfg.miniStickerFit === "crop" ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                    smooth: true
                }
            }

            Item {
                opacity: root.expanded ? 1.0 : 0.0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutQuad } }
                anchors.fill: parent

                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: (root.isOsuActive && !root.useOsuMap && !root.hasActiveMedia) ? 18 : 12
                    width: parent.width - 32; spacing: 3
                    Text { width: parent.width; text: root.trackTitle; color: "#ffffff"; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; font.pixelSize: 18; font.weight: Font.Bold }
                    Text { visible: root.trackArtist !== ""; width: parent.width; text: root.trackArtist; color: "#e2e8f0"; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; font.pixelSize: 12 }
                }
                Item {
                    visible: root.hasActiveMedia && !root.useOsuMap
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.bottomMargin: 8; height: 44
                    Text { visible: cfg.showTimeLabels; anchors.left: parent.left; anchors.leftMargin: 14; anchors.verticalCenter: parent.verticalCenter; text: root.formatTime(root.curPosSec) + " / " + root.formatTime(root.curLenSec); color: "#cbd5e1"; font: Kirigami.Theme.smallFont }
                    RowLayout {
                        anchors.centerIn: parent; spacing: 14
                        QQC2.ToolButton { background: Item {} icon.name: "media-skip-backward"; icon.color: "#ffffff"; onClicked: OsuWaveEngine.previousTrack() }
                        Rectangle { width: 34; height: 34; radius: 17; color: Qt.rgba(1, 1, 1, 0.10); border.color: "#ffffff"; border.width: 1.6; QQC2.ToolButton { background: Item {} anchors.centerIn: parent; icon.name: root.isPlaying ? "media-playback-pause" : "media-playback-start"; icon.color: "#ffffff"; onClicked: OsuWaveEngine.playPause() } }
                        QQC2.ToolButton { background: Item {} icon.name: "media-skip-forward"; icon.color: "#ffffff"; onClicked: OsuWaveEngine.nextTrack() }
                    }
                }

                Text {
                    visible: root.useOsuMap && cfg.showTimeLabels && root.curLenSec > 0
                    anchors.left: parent.left; anchors.leftMargin: 14; anchors.bottom: parent.bottom; anchors.bottomMargin: 16
                    text: root.formatTime(root.curPosSec) + " / " + root.formatTime(root.curLenSec)
                    color: "#e2e8f0"; font.pixelSize: 11; font.weight: Font.Medium
                }

                Rectangle {
                    visible: cfg.detectOsuClient && OsuWaveEngine.osuClient !== ""
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: root.useOsuMap ? 13 : ((root.hasActiveMedia && !root.useOsuMap) ? 20 : 12)
                    anchors.horizontalCenter: (root.hasActiveMedia && !root.useOsuMap) ? undefined : parent.horizontalCenter
                    anchors.right: (root.hasActiveMedia && !root.useOsuMap) ? parent.right : undefined
                    anchors.rightMargin: (root.hasActiveMedia && !root.useOsuMap) ? 12 : 0
                    height: 22; radius: 11; width: badgeLbl.implicitWidth + 18
                    color: Qt.rgba(1, 1, 1, 0.08)
                    border.color: OsuWaveEngine.osuPaused ? Qt.rgba(0.96, 0.62, 0.04, 0.5) : Qt.rgba(1, 1, 1, 0.14)
                    border.width: 1
                    Row {
                        anchors.centerIn: parent; spacing: 6
                        Rectangle {
                            width: 6; height: 6; radius: 3; anchors.verticalCenter: parent.verticalCenter
                            color: OsuWaveEngine.osuPaused ? "#f59e0b" : cfg.accentColor
                        }
                        Text {
                            id: badgeLbl
                            text: (OsuWaveEngine.osuPlaying ? (OsuWaveEngine.osuPaused ? root.tr("Paused • ", "Пауза • ") : root.tr("Playing • ", "Играет • ")) : root.tr("In menu • ", "В меню • ")) + OsuWaveEngine.osuClient
                            color: "#f1f5f9"; font.pixelSize: 10; font.weight: Font.DemiBold
                        }
                    }
                }

                MouseArea {
                    visible: root.hasActiveMedia && !root.useOsuMap
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; height: 8
                    onClicked: (m) => { if (OsuWaveEngine.lengthSec > 0) OsuWaveEngine.seekTo((m.x / width) * OsuWaveEngine.lengthSec) }
                }
            }
        }

        QQC2.Popup {
            id: ctxPopup
            onVisibleChanged: root.updateMask()
            onXChanged: root.updateMask()
            onYChanged: root.updateMask()
            onHeightChanged: root.updateMask()
            width: 226
            padding: 6
            modal: false
            focus: false
            closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutside

            function openMenu(mx, my) {
                x = Math.min(Math.max(4, mx), Math.max(4, islandBox.width - width - 4))
                y = islandBox.height + 6
                open()
            }

            enter: Transition {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 140; easing.type: Easing.OutQuad }
                NumberAnimation { property: "y"; from: islandBox.height - 2; to: islandBox.height + 6; duration: 160; easing.type: Easing.OutCubic }
            }
            exit: Transition {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 90 }
            }

            background: Rectangle {
                radius: 14
                color: "#11141c"
                border.color: Qt.rgba(1, 1, 1, 0.20)
                border.width: 1
            }

            contentItem: ColumnLayout {
                spacing: 3

                Rectangle {
                    Layout.fillWidth: true; height: 32; radius: 9
                    color: mSet.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : "transparent"
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                        Text { Layout.fillWidth: true; text: root.tr("kotsy!wi Settings", "Настройки kotsy!wi"); color: "#ffffff"; font.pixelSize: 12; font.weight: Font.DemiBold }
                        Rectangle { width: 7; height: 7; radius: 3.5; color: cfg.accentColor }
                    }
                    MouseArea {
                        id: mSet; anchors.fill: parent; hoverEnabled: true
                        onClicked: {
                            ctxPopup.close()
                            if (!settingsLoader.active) { OsuWaveEngine.captureBaseMemory(); settingsLoader.active = true }
                            else if (settingsLoader.item) settingsLoader.item.openSettings()
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true; height: 32; radius: 9
                    color: mCrsSup.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : "transparent"
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                        Text { Layout.fillWidth: true; text: root.tr("Crosshair support", "Поддержка прицела"); color: "#e2e8f0"; font.pixelSize: 12 }
                        Rectangle {
                            width: 32; height: 18; radius: 9
                            color: cfg.crosshairSupport ? cfg.accentColor : "#23293a"
                            Behavior on color { ColorAnimation { duration: 140 } }
                            Rectangle {
                                width: 14; height: 14; radius: 7; y: 2 + root.gameShiftY
                                x: cfg.crosshairSupport ? 16 : 2
                                color: "#ffffff"
                                Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            }
                        }
                    }
                    MouseArea {
                        id: mCrsSup; anchors.fill: parent; hoverEnabled: true
                        onClicked: cfg.crosshairSupport = !cfg.crosshairSupport
                    }
                }

                Rectangle {
                    visible: cfg.crosshairSupport
                    Layout.fillWidth: true; height: 32; radius: 9
                    color: mCrsCfg.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : "transparent"
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                        Text { Layout.fillWidth: true; text: root.tr("Configure crosshair...", "Настроить прицел..."); color: "#e2e8f0"; font.pixelSize: 12 }
                        Text { text: (cfg.crosshairEnabled || (cfg.crosshairAutoByProc && OsuWaveEngine.crosshairAutoActive)) ? root.tr("On", "Вкл") : ""; color: cfg.crosshairColor; font.pixelSize: 10; font.weight: Font.Bold }
                    }
                    MouseArea {
                        id: mCrsCfg; anchors.fill: parent; hoverEnabled: true
                        onClicked: { ctxPopup.close(); if (!crosshairLoader.active) crosshairLoader.active = true; else if (crosshairLoader.item) crosshairLoader.item.openCrosshairSettings() }
                    }
                }

                Rectangle {
                    visible: cfg.manualDragEnabled && !cfg.manualDragEditing
                    Layout.fillWidth: true; height: 32; radius: 9
                    color: mRep.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : "transparent"
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                        Text { Layout.fillWidth: true; text: root.tr("Reposition island", "Передвинуть островок"); color: "#e2e8f0"; font.pixelSize: 12 }
                    }
                    MouseArea {
                        id: mRep; anchors.fill: parent; hoverEnabled: true
                        onClicked: {
                            ctxPopup.close()
                            root.expanded = false
                            cfg.manualDragEditing = true
                        }
                    }
                }
                Rectangle {
                    Layout.fillWidth: true; height: 32; radius: 9
                    color: mOvr.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : "transparent"
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                        Text { Layout.fillWidth: true; text: root.tr("Over fullscreen", "Поверх фуллскрина"); color: "#e2e8f0"; font.pixelSize: 12 }
                        Rectangle {
                            width: 32; height: 18; radius: 9
                            color: cfg.overFullscreen ? cfg.accentColor : "#23293a"
                            Behavior on color { ColorAnimation { duration: 140 } }
                            Rectangle {
                                width: 14; height: 14; radius: 7; y: 2
                                x: cfg.overFullscreen ? 16 : 2
                                color: "#ffffff"
                                Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            }
                        }
                    }
                    MouseArea { id: mOvr; anchors.fill: parent; hoverEnabled: true; onClicked: cfg.overFullscreen = !cfg.overFullscreen }
                }

                Rectangle {
                    Layout.fillWidth: true; height: 32; radius: 9
                    color: mHide.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : "transparent"
                    Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: root.tr("Hide to tray", "Скрыть в трей"); color: "#e2e8f0"; font.pixelSize: 12 }
                    MouseArea { id: mHide; anchors.fill: parent; hoverEnabled: true; onClicked: { ctxPopup.close(); root.hide() } }
                }

                Rectangle {
                    Layout.fillWidth: true; height: 32; radius: 9
                    color: mLng.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : "transparent"
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                        Text { Layout.fillWidth: true; text: root.tr("Language", "Язык"); color: "#e2e8f0"; font.pixelSize: 12 }
                        Rectangle {
                            height: 20; radius: 6; width: lngLbl.implicitWidth + 12
                            color: Qt.rgba(1, 1, 1, 0.08); border.color: Qt.rgba(1, 1, 1, 0.14); border.width: 1
                            Text { id: lngLbl; anchors.centerIn: parent; text: root.isRu ? "RU" : "EN"; color: cfg.accentColor; font.pixelSize: 10; font.weight: Font.Bold }
                        }
                    }
                    MouseArea { id: mLng; anchors.fill: parent; hoverEnabled: true; onClicked: cfg.lang = (root.isRu ? "en" : "ru") }
                }

                Rectangle {
                    Layout.fillWidth: true; height: 32; radius: 9
                    color: mSys.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : "transparent"
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                        Text { Layout.fillWidth: true; text: root.tr("System & resources...", "Система и ресурсы..."); color: "#e2e8f0"; font.pixelSize: 12 }
                        Text { text: (OsuWaveEngine.sysSummaryJson ? (JSON.parse(OsuWaveEngine.sysSummaryJson).totalRam || "") + " MB" : ""); color: "#8892a6"; font.pixelSize: 10 }
                    }
                    MouseArea {
                        id: mSys; anchors.fill: parent; hoverEnabled: true
                        onClicked: {
                            ctxPopup.close()
                            if (!systemLoader.active) systemLoader.active = true
                            else if (systemLoader.item) systemLoader.item.openSystemWindow()
                        }
                    }
                }



                Rectangle { Layout.fillWidth: true; height: 1; color: Qt.rgba(1, 1, 1, 0.10); Layout.leftMargin: 8; Layout.rightMargin: 8 }

                Rectangle {
                    Layout.fillWidth: true; height: 30; radius: 9
                    color: mQuit.containsMouse ? Qt.rgba(0.95, 0.25, 0.35, 0.22) : "transparent"
                    Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: root.tr("Quit kotsy!wi", "Закрыть kotsy!wi"); color: "#fda4af"; font.pixelSize: 12 }
                    MouseArea { id: mQuit; anchors.fill: parent; hoverEnabled: true; onClicked: Qt.quit() }
                }
            }
        }
    

    Connections {
        target: cfg
        function onCrosshairSupportChanged() { OsuWaveEngine.crosshairFeatureEnabled = cfg.crosshairSupport ; saveDebounce.restart() }
        function onCrosshairProcsChanged() { OsuWaveEngine.crosshairProcessList = cfg.crosshairProcs ; saveDebounce.restart() }
        function onCrosshairHotkeyChanged() { OsuWaveEngine.crosshairHotkey = cfg.crosshairHotkey
            OsuWaveEngine.gameMarginsJson = cfg.gameMarginsJson }
        function onGameMarginsJsonChanged() { OsuWaveEngine.gameMarginsJson = cfg.gameMarginsJson ; saveDebounce.restart() }
    }
    Timer {
        interval: 200; running: true; repeat: false
        onTriggered: {
            OsuWaveEngine.crosshairFeatureEnabled = cfg.crosshairSupport
            OsuWaveEngine.crosshairProcessList = cfg.crosshairProcs
            OsuWaveEngine.crosshairHotkey = cfg.crosshairHotkey
            OsuWaveEngine.gameMarginsJson = cfg.gameMarginsJson
        }
    }


    Connections {
        target: cfg
        function onManualDragEnabledChanged() {
            if (!cfg.manualDragEnabled) {
                cfg.manualDragEditing = false
                cfg.manualDragX = -1
                cfg.manualDragY = -1
            } else if (cfg.manualDragX < 0) {
                cfg.manualDragEditing = true
            }
            root.syncLayerShell()
            saveDebounce.restart()
        }
        function onManualDragEditingChanged() { root.syncLayerShell() ; saveDebounce.restart() }
        function onCavaIslandEnabledChanged() { root.updateMask(); saveDebounce.restart() ; saveDebounce.restart() }
        function onCavaIslandPosChanged() { root.updateMask(); saveDebounce.restart() ; saveDebounce.restart() }
        function onCavaIslandGapChanged() { root.updateMask(); saveDebounce.restart() ; saveDebounce.restart() }
        function onCavaIslandHeightChanged() { root.updateMask(); saveDebounce.restart() ; saveDebounce.restart() }
    }

    Connections {
        target: OsuWaveEngine
        function onToggleCrosshairRequested() {
            if (cfg.crosshairSupport) cfg.crosshairEnabled = !cfg.crosshairEnabled
        }
    }

    Window {
        id: crosshairWin
        width: 96; height: 96
        color: "transparent"
        readonly property bool activeNow: cfg.crosshairSupport && (cfg.crosshairEnabled || (cfg.crosshairAutoByProc && OsuWaveEngine.crosshairAutoActive)) && !(cfg.crosshairHideOnRmb && OsuWaveEngine.rmbPressed)
        visible: activeNow
        Component.onCompleted: IslandHelper.applyCrosshairWindow(crosshairWin)
        onVisibleChanged: if (visible) IslandHelper.applyCrosshairWindow(crosshairWin)

        Item {
            anchors.centerIn: parent
            width: 96; height: 96
            opacity: cfg.crosshairAlpha

            Rectangle {
                visible: cfg.crosshairLength > 0
                width: cfg.crosshairLength + cfg.crosshairOutline * 2
                height: cfg.crosshairThickness + cfg.crosshairOutline * 2
                x: 48 - cfg.crosshairGap - cfg.crosshairLength - cfg.crosshairOutline
                y: 48 - Math.floor(cfg.crosshairThickness / 2) - cfg.crosshairOutline
                color: cfg.crosshairColor; border.width: cfg.crosshairOutline; border.color: "#000000"
            }
            Rectangle {
                visible: cfg.crosshairLength > 0
                width: cfg.crosshairLength + cfg.crosshairOutline * 2
                height: cfg.crosshairThickness + cfg.crosshairOutline * 2
                x: 48 + cfg.crosshairGap - cfg.crosshairOutline
                y: 48 - Math.floor(cfg.crosshairThickness / 2) - cfg.crosshairOutline
                color: cfg.crosshairColor; border.width: cfg.crosshairOutline; border.color: "#000000"
            }
            Rectangle {
                visible: cfg.crosshairLength > 0 && !cfg.crosshairTStyle
                width: cfg.crosshairThickness + cfg.crosshairOutline * 2
                height: cfg.crosshairLength + cfg.crosshairOutline * 2
                x: 48 - Math.floor(cfg.crosshairThickness / 2) - cfg.crosshairOutline
                y: 48 - cfg.crosshairGap - cfg.crosshairLength - cfg.crosshairOutline
                color: cfg.crosshairColor; border.width: cfg.crosshairOutline; border.color: "#000000"
            }
            Rectangle {
                visible: cfg.crosshairLength > 0
                width: cfg.crosshairThickness + cfg.crosshairOutline * 2
                height: cfg.crosshairLength + cfg.crosshairOutline * 2
                x: 48 - Math.floor(cfg.crosshairThickness / 2) - cfg.crosshairOutline
                y: 48 + cfg.crosshairGap - cfg.crosshairOutline
                color: cfg.crosshairColor; border.width: cfg.crosshairOutline; border.color: "#000000"
            }
            Rectangle {
                visible: cfg.crosshairDotSize > 0
                width: cfg.crosshairDotSize + cfg.crosshairOutline * 2
                height: cfg.crosshairDotSize + cfg.crosshairOutline * 2
                x: 48 - Math.floor(cfg.crosshairDotSize / 2) - cfg.crosshairOutline
                y: 48 - Math.floor(cfg.crosshairDotSize / 2) - cfg.crosshairOutline
                color: cfg.crosshairColor; border.width: cfg.crosshairOutline; border.color: "#000000"
            }
        }
    }

}
