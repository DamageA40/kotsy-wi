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

    component MiniStickerView: Item {
        id: sticker
        property string sourceUrl: ""
        property int boxSize: 24
        property real cornerPct: 25
        property string fitMode: "fit"
        property int zoomPct: 100
        property int offX: 0
        property int offY: 0
        property bool animateGif: true
        width: boxSize; height: boxSize
        clip: cornerPct <= 0
        readonly property bool isGif: sourceUrl.toString().toLowerCase().endsWith(".gif")
        Item {
            id: stickerContent
            anchors.fill: parent
            visible: sticker.cornerPct <= 0
            layer.enabled: sticker.cornerPct > 0
            layer.smooth: true
            layer.textureSize: Qt.size(128, 128)
            Image {
                visible: !sticker.isGif
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: parent.width * (sticker.offX / 100.0)
                anchors.verticalCenterOffset: parent.height * (sticker.offY / 100.0)
                width: parent.width * (sticker.zoomPct / 100.0)
                height: parent.height * (sticker.zoomPct / 100.0)
                source: sticker.isGif ? "" : sticker.sourceUrl
                fillMode: sticker.fitMode === "crop" ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                sourceSize: Qt.size(128, 128)
                smooth: true
                mipmap: true
            }
            AnimatedImage {
                visible: sticker.isGif
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: parent.width * (sticker.offX / 100.0)
                anchors.verticalCenterOffset: parent.height * (sticker.offY / 100.0)
                width: parent.width * (sticker.zoomPct / 100.0)
                height: parent.height * (sticker.zoomPct / 100.0)
                source: sticker.isGif ? sticker.sourceUrl : ""
                playing: sticker.isGif && sticker.animateGif
                fillMode: sticker.fitMode === "crop" ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                smooth: true
            }
        }
        Kirigami.ShadowedTexture {
            anchors.fill: parent
            radius: parent.width * (sticker.cornerPct / 100.0)
            source: stickerContent
            visible: sticker.cornerPct > 0
        }
    }

    component TransportButtons: RowLayout {
        id: tb
        property int btnSize: 28
        property bool playFilled: true
        property bool boxed: false
        property real iconOpacity: 1.0
        spacing: 4
        QQC2.ToolButton {
            id: tbPrev
            Layout.preferredWidth: btnSize; Layout.preferredHeight: btnSize
            padding: 0
            background: Rectangle {
                radius: tb.boxed ? 7 : width / 2
                color: tbPrev.hovered ? Qt.rgba(1, 1, 1, 0.16) : (tb.boxed ? Qt.rgba(1, 1, 1, 0.05) : "transparent")
                border.width: tb.boxed ? 1 : 0
                border.color: Qt.rgba(1, 1, 1, 0.16)
                Behavior on color { ColorAnimation { duration: 110 } }
            }
            icon.name: "media-skip-backward"
            icon.source: Qt.resolvedUrl("icons/media-skip-backward.svg")
            icon.color: Qt.rgba(1, 1, 1, tb.iconOpacity)
            icon.width: Math.round(btnSize * 0.45); icon.height: Math.round(btnSize * 0.45)
            onClicked: OsuWaveEngine.previousTrack()
        }
        QQC2.ToolButton {
            id: tbPlay
            Layout.preferredWidth: btnSize + (tb.playFilled ? 4 : 0)
            Layout.preferredHeight: btnSize + (tb.playFilled ? 4 : 0)
            padding: 0
            background: Rectangle {
                radius: tb.boxed ? 8 : width / 2
                antialiasing: true
                color: tb.playFilled
                       ? (tbPlay.hovered ? Qt.lighter(cfg.accentColor, 1.12) : cfg.accentColor)
                       : (tbPlay.hovered ? Qt.rgba(1, 1, 1, 0.18) : (tb.boxed ? Qt.rgba(1, 1, 1, 0.07) : "transparent"))
                border.width: tb.boxed && !tb.playFilled ? 1 : 0
                border.color: Qt.rgba(1, 1, 1, 0.18)
                Behavior on color { ColorAnimation { duration: 110 } }
            }
            icon.name: root.isPlaying ? "media-playback-pause" : "media-playback-start"
            icon.source: Qt.resolvedUrl(root.isPlaying ? "icons/media-playback-pause.svg" : "icons/media-playback-start.svg")
            icon.color: "#ffffff"
            icon.width: Math.round(btnSize * 0.52); icon.height: Math.round(btnSize * 0.52)
            onClicked: OsuWaveEngine.playPause()
        }
        QQC2.ToolButton {
            id: tbNext
            Layout.preferredWidth: btnSize; Layout.preferredHeight: btnSize
            padding: 0
            background: Rectangle {
                radius: tb.boxed ? 7 : width / 2
                color: tbNext.hovered ? Qt.rgba(1, 1, 1, 0.16) : (tb.boxed ? Qt.rgba(1, 1, 1, 0.05) : "transparent")
                border.width: tb.boxed ? 1 : 0
                border.color: Qt.rgba(1, 1, 1, 0.16)
                Behavior on color { ColorAnimation { duration: 110 } }
            }
            icon.name: "media-skip-forward"
            icon.source: Qt.resolvedUrl("icons/media-skip-forward.svg")
            icon.color: Qt.rgba(1, 1, 1, tb.iconOpacity)
            icon.width: Math.round(btnSize * 0.45); icon.height: Math.round(btnSize * 0.45)
            onClicked: OsuWaveEngine.nextTrack()
        }
    }

    component ScrubProgress: RowLayout {
        id: sp
        property bool showTimeLabels: true
        property bool showKnob: true
        property int barHeight: 3
        property int fontSize: 10
        property color textColor: "#e2e8f0"
        property color dimColor: "#cbd5e1"
        spacing: 8
        Text {
            visible: sp.showTimeLabels
            Layout.alignment: Qt.AlignVCenter
            text: root.formatTime(root.scrubActive ? root.scrubPos * root.curLenSec : root.curPosSec)
            color: sp.textColor
            font.family: cfg.expandedFontFamily
            font.pixelSize: sp.fontSize
            font.weight: Font.Medium
        }
        Item {
            id: spArea
            Layout.fillWidth: true
            Layout.preferredHeight: 18
            Layout.alignment: Qt.AlignVCenter
            readonly property bool hovered: spMa.containsMouse
            readonly property real shownProgress: Math.min(1.0, Math.max(0.0, root.scrubActive ? root.scrubPos : root.progress))
            Rectangle {
                id: spBg
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                height: (spArea.hovered && root.mediaMode) || root.scrubActive ? Math.max(sp.barHeight + 2, 5) : sp.barHeight
                radius: height / 2
                color: Qt.rgba(1, 1, 1, 0.20)
                Behavior on height { NumberAnimation { duration: 110 } }
                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: parent.width * spArea.shownProgress
                    radius: parent.radius
                    color: cfg.accentColor
                }
            }
            Rectangle {
                visible: sp.showKnob && (spArea.hovered || root.scrubActive)
                width: 10; height: 10; radius: 5
                color: "#ffffff"; border.width: 2; border.color: cfg.accentColor
                anchors.verticalCenter: parent.verticalCenter
                x: Math.min(spBg.width - width, Math.max(0, spBg.width * spArea.shownProgress - width / 2))
            }
            MouseArea {
                id: spMa
                anchors.fill: parent
                hoverEnabled: true
                enabled: root.mediaMode
                acceptedButtons: Qt.LeftButton
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onPressed: (m) => {
                    if (!enabled || root.curLenSec <= 0) return
                    root.scrubPos = Math.min(1.0, Math.max(0.0, m.x / width))
                    root.scrubActive = true
                }
                onPositionChanged: (m) => {
                    if (root.scrubActive && pressed) root.scrubPos = Math.min(1.0, Math.max(0.0, m.x / width))
                }
                onReleased: (m) => {
                    if (!root.scrubActive) return
                    var p = Math.min(1.0, Math.max(0.0, m.x / width))
                    root.scrubPos = p
                    root.scrubActive = false
                    if (OsuWaveEngine.lengthSec > 0) OsuWaveEngine.seekTo(p * OsuWaveEngine.lengthSec)
                }
                onCanceled: root.scrubActive = false
            }
        }
        Text {
            visible: sp.showTimeLabels
            Layout.alignment: Qt.AlignVCenter
            text: root.formatTime(root.curLenSec)
            color: sp.dimColor
            font.family: cfg.expandedFontFamily
            font.pixelSize: sp.fontSize
            font.weight: Font.Medium
        }
    }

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
        property int miniWidth: 240
        property int miniHeight: 38
        property int miniRadius: 17
        property int fullWidth: 430
        property int fullHeight: 162
        property color accentColor: "#ff5c93"
        property int coverDim: 60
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
        property string idleTitleText: "kotsy!wi"
        property string idleSubText: "meow :>"
        property bool cavaEnabled: true
        property bool miniCavaEnabled: true
        property string miniCavaPos: "bottom"
        property string cavaRenderMode: "wave"
        property string cavaColorMode: "accent"
        property int cavaBars: 46
        property int cavaOpacity: 80
        property int cavaFps: 60
        property int cavaSensitivity: 120
        property bool cavaMonstercat: true
        property int cavaNoiseReduction: 23
        property bool detectOsuClient: true
        property bool showOsuMapSync: true
        property bool showOsuPP: true
        property bool autoPauseOnOsu: false

        property bool cavaIslandEnabled: false
        property string cavaIslandPos: "bottom"
        property int cavaIslandGap: 6
        property int cavaIslandHeight: 22

        
        property int animMode: 1
        property int animCustomSpeed: 12
        property string uiEffect: "snow"
        property string savedThemesJson: "[]"
        property int uiEffectCount: 24
        property int uiEffectSpeed: 4

        property bool keysSupport: false
        property int keysStyle: 0
        property bool keysShowLatency: true
        property bool keysAlwaysActive: false
        property string keysProcessList: ""
        property string keysBindingsJson: '[{"key":"Z","label":"Z"},{"key":"M","label":"M"},{"key":"D","label":"D"},{"key":",","label":","}]'
        property bool keysCountEnabled: true
        property int keysDetachedRight: 18
        property int keysDetachedBottom: 56

        property bool manualDragEnabled: false
        property string islandAnchor: "top"
        property bool compactExpanded: false
        property string expandedFontFamily: "Noto Sans"
        property string expandedStyle: "legacy"
        property bool muteDiscordOnOsu: true
        property bool discordRpcEnabled: true
        property string discordRpcOrderJson: '["title","artist","player","map"]'
        property bool discordRpcShowLinks: true
        property bool discordRpcShowTimeline: true
        property bool manualDragEditing: false
        property int manualDragX: -1
        property int manualDragY: -1

        property bool _loaded: false

        function sanitizeConfig() {
            miniWidth = Math.max(120, Math.min(800, Number(miniWidth) || 240))
            miniHeight = Math.max(24, Math.min(120, Number(miniHeight) || 38))
            fullWidth = Math.max(240, Math.min(1000, Number(fullWidth) || 430))
            fullHeight = Math.max(110, Math.min(600, Number(fullHeight) || 162))
            topMargin = Math.max(0, Math.min(400, Number(topMargin) || 0))
            panelOffset = Math.max(0, Math.min(400, Number(panelOffset) || 0))
            alignMode = (alignMode === 0 || alignMode === 1 || alignMode === 2) ? alignMode : 1
            islandAnchor = (islandAnchor === "bottom") ? "bottom" : "top"
            if (expandedStyle === "glass" || expandedStyle === "minimal" || expandedStyle === "neon") expandedStyle = "test"
            if (expandedStyle !== "test") expandedStyle = "legacy"
            try {
                var rpcOrd = JSON.parse(discordRpcOrderJson)
                if (!Array.isArray(rpcOrd) || rpcOrd.length === 0) discordRpcOrderJson = '["title","artist","player","map"]'
            } catch (e) {
                discordRpcOrderJson = '["title","artist","player","map"]'
            }
            animMode = (animMode === 0 || animMode === 1 || animMode === 2) ? animMode : 1
            animCustomSpeed = Math.max(3, Math.min(30, Number(animCustomSpeed) || 10))
            if (uiEffect !== "snow") uiEffect = "none"
            uiEffectCount = Math.max(8, Math.min(60, Number(uiEffectCount) || 24))
            uiEffectSpeed = Math.max(1, Math.min(10, Number(uiEffectSpeed) || 4))
            cavaIslandPos = (cavaIslandPos === "left" || cavaIslandPos === "right" || cavaIslandPos === "bottom") ? cavaIslandPos : "bottom"
            cavaIslandGap = Math.max(0, Math.min(60, Number(cavaIslandGap) || 6))
            cavaIslandHeight = Math.max(12, Math.min(60, Number(cavaIslandHeight) || 22))
            if (!/^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$/.test(String(accentColor))) accentColor = "#ff5c93"
            if (manualDragEnabled && Screen.width > 0 && Screen.height > 0) {
                if (manualDragX >= 0) manualDragX = Math.max(4, Math.min(Math.max(4, Screen.width - miniWidth - 8), manualDragX))
                if (manualDragY >= 0) manualDragY = Math.max(4, Math.min(Math.max(4, Screen.height - miniHeight - 8), manualDragY))
            }
        }

        function loadFromDisk() {
            try {
                var raw = OsuWaveEngine.loadConfigJson()
                var data = JSON.parse(raw)
                for (var k in data) {
                    if (k === "lightGlobalTheme") continue
                    if (cfg.hasOwnProperty(k) && typeof cfg[k] !== "function" && k !== "_loaded" && k !== "manualDragEditing") {
                        cfg[k] = data[k]
                    }
                }
            } catch (e) {}
            sanitizeConfig()
            _loaded = true
            if (manualDragEnabled && manualDragX < 0) manualDragEditing = true
        }
        function saveToDisk() {
            if (!_loaded) return
            var out = {}
            for (var k in cfg) {
                if (k.indexOf("_") === 0 || k === "objectName" || k === "manualDragEditing" || k === "lightGlobalTheme") continue
                var v = cfg[k]
                if (typeof v === "boolean" || typeof v === "number" || typeof v === "string") {
                    out[k] = v
                } else if (k === "accentColor" && v !== undefined && v !== null) {
                    out[k] = String(v)
                }
            }
            OsuWaveEngine.saveConfigJson(JSON.stringify(out, null, 2))
        }

    }
    Connections {
        target: cfg
        function onAccentColorChanged() { saveDebounce.restart() }
        function onLangChanged() { saveDebounce.restart() }
        function onCrosshairHideOnRmbChanged() { saveDebounce.restart() }
        function onCrosshairSupportChanged() { saveDebounce.restart() }
        function onCrosshairEnabledChanged() { saveDebounce.restart() }
        function onCrosshairAutoByProcChanged() { saveDebounce.restart() }
        function onCrosshairProcsChanged() { saveDebounce.restart() }
        function onGameMarginsJsonChanged() { saveDebounce.restart() }
        function onCrosshairHotkeyChanged() { saveDebounce.restart() }
        function onCrosshairColorChanged() { saveDebounce.restart() }
        function onCrosshairAlphaChanged() { saveDebounce.restart() }
        function onCrosshairLengthChanged() { saveDebounce.restart() }
        function onCrosshairThicknessChanged() { saveDebounce.restart() }
        function onCrosshairGapChanged() { saveDebounce.restart() }
        function onCrosshairDotSizeChanged() { saveDebounce.restart() }
        function onCrosshairOutlineChanged() { saveDebounce.restart() }
        function onCrosshairTStyleChanged() { saveDebounce.restart() }
        function onOverFullscreenChanged() { saveDebounce.restart() }
        function onAlignModeChanged() { saveDebounce.restart() }
        function onTopMarginChanged() { saveDebounce.restart() }
        function onPanelOffsetChanged() { saveDebounce.restart() }
        function onMiniWidthChanged() { saveDebounce.restart() }
        function onMiniHeightChanged() { saveDebounce.restart() }
        function onMiniRadiusChanged() { saveDebounce.restart() }
        function onFullWidthChanged() { saveDebounce.restart() }
        function onFullHeightChanged() { saveDebounce.restart() }
        function onCoverDimChanged() { saveDebounce.restart() }
        function onCtrlBarOpacityChanged() { saveDebounce.restart() }
        function onShowMiniControlsChanged() { saveDebounce.restart() }
        function onMiniStickerUrlChanged() { saveDebounce.restart() }
        function onMiniStickerPosChanged() { saveDebounce.restart() }
        function onMiniStickerSizeChanged() { saveDebounce.restart() }
        function onMiniStickerFitChanged() { saveDebounce.restart() }
        function onMiniStickerZoomChanged() { saveDebounce.restart() }
        function onMiniStickerRadiusChanged() { saveDebounce.restart() }
        function onMiniStickerOffsetXChanged() { saveDebounce.restart() }
        function onMiniStickerOffsetYChanged() { saveDebounce.restart() }
        function onShowTimeLabelsChanged() { saveDebounce.restart() }
        function onIdleBgModeChanged() { saveDebounce.restart() }
        function onIdleBgImageChanged() { saveDebounce.restart() }
        function onIdleBgFillModeChanged() { saveDebounce.restart() }
        function onIdleBgPosYChanged() { saveDebounce.restart() }
        function onIdleTitleTextChanged() { saveDebounce.restart() }
        function onIdleSubTextChanged() { saveDebounce.restart() }
        function onCavaEnabledChanged() { saveDebounce.restart() }
        function onMiniCavaEnabledChanged() { saveDebounce.restart() }
        function onMiniCavaPosChanged() { saveDebounce.restart() }
        function onCavaRenderModeChanged() { saveDebounce.restart() }
        function onCavaColorModeChanged() { saveDebounce.restart() }
        function onCavaBarsChanged() { saveDebounce.restart() }
        function onCavaOpacityChanged() { saveDebounce.restart() }
        function onCavaFpsChanged() { saveDebounce.restart() }
        function onCavaSensitivityChanged() { saveDebounce.restart() }
        function onCavaMonstercatChanged() { saveDebounce.restart() }
        function onCavaNoiseReductionChanged() { saveDebounce.restart() }
        function onDetectOsuClientChanged() { saveDebounce.restart() }
        function onShowOsuMapSyncChanged() { saveDebounce.restart() }
        function onShowOsuPPChanged() { saveDebounce.restart() }
        function onAutoPauseOnOsuChanged() { saveDebounce.restart() }
        function onCavaIslandEnabledChanged() { saveDebounce.restart() }
        function onCavaIslandPosChanged() { saveDebounce.restart() }
        function onCavaIslandGapChanged() { saveDebounce.restart() }
        function onCavaIslandHeightChanged() { saveDebounce.restart() }
        function onAnimModeChanged() { saveDebounce.restart() }
        function onAnimCustomSpeedChanged() { saveDebounce.restart() }
        function onUiEffectChanged() { saveDebounce.restart() }
        function onSavedThemesJsonChanged() { saveDebounce.restart() }
        function onUiEffectCountChanged() { saveDebounce.restart() }
        function onUiEffectSpeedChanged() { saveDebounce.restart() }
        function onKeysSupportChanged() { saveDebounce.restart() }
        function onKeysStyleChanged() { saveDebounce.restart() }
        function onKeysShowLatencyChanged() { saveDebounce.restart() }
        function onKeysAlwaysActiveChanged() { saveDebounce.restart() }
        function onKeysProcessListChanged() { saveDebounce.restart() }
        function onKeysBindingsJsonChanged() { saveDebounce.restart() }
        function onKeysCountEnabledChanged() { saveDebounce.restart() }
        function onKeysDetachedRightChanged() { saveDebounce.restart() }
        function onKeysDetachedBottomChanged() { saveDebounce.restart() }
        function onManualDragEnabledChanged() { saveDebounce.restart() }
        function onIslandAnchorChanged() { saveDebounce.restart() }
        function onCompactExpandedChanged() { saveDebounce.restart() }
        function onExpandedFontFamilyChanged() { saveDebounce.restart() }
        function onExpandedStyleChanged() { saveDebounce.restart() }
        function onMuteDiscordOnOsuChanged() { saveDebounce.restart() }
        function onDiscordRpcEnabledChanged() { saveDebounce.restart() }
        function onDiscordRpcOrderJsonChanged() { saveDebounce.restart() }
        function onDiscordRpcShowLinksChanged() { saveDebounce.restart() }
        function onDiscordRpcShowTimelineChanged() { saveDebounce.restart() }
        function onManualDragXChanged() { saveDebounce.restart() }
        function onManualDragYChanged() { saveDebounce.restart() }
    }
    Component.onDestruction: cfg.saveToDisk()
    Timer { id: saveDebounce; interval: 250; onTriggered: cfg.saveToDisk() }

    readonly property bool isRu: cfg.lang === "ru"
    function tr(en, ru) { return isRu ? ru : en }
    property bool expanded: false
    property real layerShiftY: 0
    property real layerScale: 1.0

    readonly property bool isOsuActive: cfg.detectOsuClient && OsuWaveEngine.osuClient !== ""
    readonly property bool hasActiveMedia: !isOsuActive && OsuWaveEngine.playerBus !== "" && (OsuWaveEngine.status === "Playing" || OsuWaveEngine.status === "Paused")
    readonly property bool useOsuMap: cfg.showOsuMapSync && OsuWaveEngine.osuPlaying && OsuWaveEngine.osuMapTitle !== ""
    readonly property bool mediaMode: hasActiveMedia && !useOsuMap
    readonly property bool mapMode: useOsuMap
    readonly property bool osuPPVisible: cfg.showOsuPP && OsuWaveEngine.osuLiveActive
    readonly property bool bottomAnchored: !cfg.manualDragEnabled && cfg.islandAnchor === "bottom"
    readonly property string trackTitle: useOsuMap ? OsuWaveEngine.osuMapTitle : (hasActiveMedia ? OsuWaveEngine.title : cfg.idleTitleText)
    readonly property string trackArtist: useOsuMap ? (OsuWaveEngine.osuMapDiff !== "" ? "[" + OsuWaveEngine.osuMapDiff + "]" : "") : (hasActiveMedia ? OsuWaveEngine.artist : cfg.idleSubText)
    readonly property string trackArt: useOsuMap ? OsuWaveEngine.osuMapArt : (hasActiveMedia ? OsuWaveEngine.artUrl : "")
    readonly property string dispArt: trackArt !== "" ? trackArt : (cfg.idleBgMode === "image" ? cfg.idleBgImage : "")
    readonly property bool isPlaying: useOsuMap ? true : (OsuWaveEngine.status === "Playing")
    readonly property double curPosSec: useOsuMap ? OsuWaveEngine.osuPosSec : OsuWaveEngine.positionSec
    readonly property double curLenSec: useOsuMap ? OsuWaveEngine.osuLenSec : OsuWaveEngine.lengthSec
    property real progress: curLenSec > 0 ? Math.min(1.0, Math.max(0.0, curPosSec / curLenSec)) : 0.0
    Behavior on progress { NumberAnimation { duration: Math.round(460 * root.animScale); easing.type: Easing.Linear } }

    property bool scrubActive: false
    property real scrubPos: 0.0
    readonly property bool osuBadgeVisible: cfg.detectOsuClient && OsuWaveEngine.osuClient !== ""
    readonly property string mapDiffText: {
        var s = OsuWaveEngine.osuMapDiff
        if (s === "") {
            s = root.trackArtist
            if (s.indexOf("[") === 0) s = s.substring(1)
            if (s.length > 0 && s.charAt(s.length - 1) === "]") s = s.substring(0, s.length - 1)
        }
        return s
    }
    readonly property string mapNameText: OsuWaveEngine.osuMapName !== "" ? OsuWaveEngine.osuMapName : OsuWaveEngine.osuMapTitle
    readonly property string mapArtistText: OsuWaveEngine.osuMapArtist
    readonly property string mapMetaText: OsuWaveEngine.osuMapMeta
    readonly property string miniTitleText: root.useOsuMap
        ? (root.mapDiffText !== "" ? (root.mapNameText + " • " + root.mapDiffText) : root.mapNameText)
        : (root.trackArtist !== "" ? (root.trackTitle + " - " + root.trackArtist) : root.trackTitle)
    readonly property string osuBadgeText: {
        if (OsuWaveEngine.osuPlaying) {
            return (OsuWaveEngine.osuPaused ? root.tr("Paused", "Пауза") : root.tr("Playing", "Играет")) + " • " + OsuWaveEngine.osuClient
        }
        return root.tr("In menu", "В меню") + " • " + OsuWaveEngine.osuClient
    }
    readonly property string sourceLabel: {
        if (root.useOsuMap) return root.tr("osu! map", "Карта osu!")
        if (root.hasActiveMedia) {
            var s = OsuWaveEngine.playerSource
            if (s === "osu") return "osu!wave"
            if (s === "yandex") return root.tr("Yandex Music", "Яндекс Музыка")
            if (s === "youtube") return "YouTube Music"
            if (s === "soundcloud") return "SoundCloud"
            if (s === "spotify") return "Spotify"
            if (s === "nami") return "Nami"
            if (s === "browser") return root.tr("Browser", "Браузер")
            return OsuWaveEngine.playerName !== "" ? OsuWaveEngine.playerName : root.tr("Player", "Плеер")
        }
        return "kotsy!wi"
    }
    readonly property color sourceDotColor: {
        if (!root.mediaMode && !root.mapMode) return "#94a3b8"
        if (root.mapMode) return OsuWaveEngine.osuPaused ? "#f59e0b" : cfg.accentColor
        if (root.mediaMode && OsuWaveEngine.playerSource === "soundcloud") return root.isPlaying ? "#ff5500" : "#f59e0b"
        if (root.mediaMode && OsuWaveEngine.playerSource === "spotify") return root.isPlaying ? "#1db954" : "#f59e0b"
        if (root.mediaMode && OsuWaveEngine.playerSource === "youtube") return root.isPlaying ? "#ff0033" : "#f59e0b"
        if (root.mediaMode && OsuWaveEngine.playerSource === "yandex") return root.isPlaying ? "#ffdb4d" : "#f59e0b"
        return root.isPlaying ? cfg.accentColor : "#f59e0b"
    }
    readonly property string expandedStyleId: ["legacy", "test"].indexOf(cfg.expandedStyle) >= 0 ? cfg.expandedStyle : "legacy"
    readonly property string playStateLabel: root.isPlaying ? root.tr("Playing", "Играет") : root.tr("Paused", "Пауза")
    onMediaModeChanged: if (!root.mediaMode) { root.scrubActive = false; root.scrubPos = 0.0 }
    property bool expandedKeepAlive: false
    onExpandedChanged: {
        if (!root.expanded) { root.scrubActive = false; root.scrubPos = 0.0 }
        if (root.expanded) { root.expandedKeepAlive = true; expandedUnloadTimer.stop() }
        else if (root.expandedKeepAlive) { expandedUnloadTimer.restart() }
    }
    Timer {
        id: expandedUnloadTimer
        interval: 300000
        repeat: false
        onTriggered: { if (!root.expanded) root.expandedKeepAlive = false }
    }

            readonly property var liveKeysList: OsuWaveEngine.keysState
    onLiveKeysListChanged: root.updateMask()
    readonly property bool keysOnLeft: cfg.manualDragEnabled ? (root.dragExpandDir === 2) : (cfg.alignMode === 2)
    readonly property bool keysActiveRaw: cfg.keysSupport && (cfg.keysAlwaysActive || OsuWaveEngine.keysAutoActive) && liveKeysList.length > 0
    readonly property bool compactExpandedActive: cfg.compactExpanded && root.expanded
    readonly property bool keysStyle0Visible: keysActiveRaw && (!root.expanded || cfg.compactExpanded)
    readonly property int keysStyle0TileW: liveKeysList.length > 7 ? 28 : 30
    readonly property int keysStyle0W: keysStyle0Visible ? (liveKeysList.length * keysStyle0TileW + Math.max(0, liveKeysList.length - 1) * 4 + 22 + 42) : 0
    readonly property int maxIslandW: cfg.compactExpanded ? root.miniTotalW : Math.max(cfg.fullWidth, cfg.miniWidth)
    readonly property int baseWindowW: root.maxIslandW + root.keysStyle0W + (cfg.cavaIslandEnabled && (cfg.cavaIslandPos === "left" || cfg.cavaIslandPos === "right") ? (cfg.miniWidth + cfg.cavaIslandGap + 24) : 24)
    readonly property int dragExpandDir: (cfg.manualDragX < Screen.width * 0.33) ? 0 : ((cfg.manualDragX + cfg.miniWidth > Screen.width * 0.67) ? 2 : 1)
    readonly property int customWinLeft: {
        var miniW = cfg.miniWidth + (cfg.miniStickerUrl !== "" && cfg.miniStickerPos !== "top" ? cfg.miniStickerSize + 6 : 0)
        var targetLeft = cfg.manualDragX - 4
        if (dragExpandDir === 2) targetLeft = (cfg.manualDragX + miniW) - baseWindowW + 8
        else if (dragExpandDir === 1) targetLeft = (cfg.manualDragX + Math.round(miniW / 2)) - Math.round(baseWindowW / 2)
        return Math.max(0, Math.min(Screen.width - root.baseWindowW, Math.round(targetLeft)))
    }
    readonly property real animScale: cfg.animMode === 0 ? 0.0 : (cfg.animMode === 2 ? (10.0 / Math.max(2, cfg.animCustomSpeed)) : 1.0)
    readonly property int miniTotalW: cfg.miniWidth + (cfg.miniStickerUrl !== "" && cfg.miniStickerPos !== "top" ? cfg.miniStickerSize + 6 : 0)
    readonly property int targetW: expanded ? (cfg.compactExpanded ? root.miniTotalW : cfg.fullWidth) : root.miniTotalW
    readonly property int targetH: expanded ? ((isOsuActive && !useOsuMap && !hasActiveMedia) ? 118 : cfg.fullHeight) : cfg.miniHeight
    width: (cfg.manualDragEnabled && cfg.manualDragEditing) ? Screen.width : root.baseWindowW
    height: (cfg.manualDragEnabled && cfg.manualDragEditing) ? Screen.height : (Math.max(cfg.fullHeight, cfg.miniHeight) + Math.round(root.gameShiftY) + (cfg.crosshairSupport ? 375 : 335) + (cfg.keysSupport ? 72 : 36))

    readonly property real targetGameShiftY: (!cfg.manualDragEnabled && OsuWaveEngine.activeGameTopMargin >= 0) ? Math.max(0, OsuWaveEngine.activeGameTopMargin - (cfg.topMargin + cfg.panelOffset)) : 0
    property real gameShiftY: targetGameShiftY
    Behavior on gameShiftY { NumberAnimation { duration: Math.round(420 * root.animScale); easing.type: Easing.OutCubic } }
    onGameShiftYChanged: updateMask()

    function syncLayerShell() {
        if (cfg.manualDragEnabled) {
            if (cfg.manualDragEditing) {
                IslandHelper.applyCustomPosWindow(root, cfg.overFullscreen, 0, 0, true)
                if (cfg.manualDragX < 0) cfg.manualDragX = Math.max(20, Math.round((Screen.width - root.targetW) / 2))
                if (cfg.manualDragY < 0) cfg.manualDragY = Math.max(10, cfg.topMargin + cfg.panelOffset)
            } else {
                IslandHelper.applyCustomPosWindow(root, cfg.overFullscreen, root.customWinLeft, Math.max(0, Math.min(Math.max(0, Screen.height - root.targetH - 12), cfg.manualDragY - 4)), false)
            }
        } else {
            IslandHelper.applyIslandWindow(root, cfg.overFullscreen, cfg.alignMode, cfg.topMargin + cfg.panelOffset, cfg.islandAnchor === "bottom")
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
        } else if (attachedKeysPill.visible) {
            minX = Math.min(minX, Math.round(attachedKeysPill.x))
            minY = Math.min(minY, Math.round(attachedKeysPill.y))
            maxX = Math.max(maxX, Math.round(attachedKeysPill.x + attachedKeysPill.width))
            maxY = Math.max(maxY, Math.round(attachedKeysPill.y + attachedKeysPill.height))
        }
        if (cavaDetachedPill.visible && cavaDetachedPill.opacity > 0.05) {
            minX = Math.min(minX, Math.round(cavaDetachedPill.x))
            minY = Math.min(minY, Math.round(cavaDetachedPill.y))
            maxX = Math.max(maxX, Math.round(cavaDetachedPill.x + cavaDetachedPill.width))
            maxY = Math.max(maxY, Math.round(cavaDetachedPill.y + cavaDetachedPill.height))
        }
        IslandHelper.setInputMask(
            root, minX, minY, Math.max(1, maxX - minX), Math.max(1, maxY - minY),
            ctxPopup.visible,
            Math.round(ctxPopup.x),
            Math.round(ctxPopup.y),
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
            NumberAnimation { target: root; property: "layerShiftY"; to: -14; duration: Math.round(130 * root.animScale); easing.type: Easing.InCubic }
            NumberAnimation { target: root; property: "layerScale"; to: 0.94; duration: Math.round(130 * root.animScale); easing.type: Easing.InCubic }
        }
        ScriptAction { script: root.syncLayerShell() }
        ParallelAnimation {
            NumberAnimation { target: root; property: "layerShiftY"; to: 0; duration: Math.round(260 * root.animScale); easing.type: Easing.OutBack }
            NumberAnimation { target: root; property: "layerScale"; to: 1.0; duration: Math.round(260 * root.animScale); easing.type: Easing.OutBack }
        }
    }

    Component.onCompleted: { cfg.loadFromDisk(); OsuWaveEngine.lang = cfg.lang; OsuWaveEngine.crosshairFeatureEnabled = cfg.crosshairSupport; OsuWaveEngine.crosshairProcessList = cfg.crosshairProcs; OsuWaveEngine.crosshairHotkey = cfg.crosshairHotkey
            OsuWaveEngine.gameMarginsJson = cfg.gameMarginsJson; OsuWaveEngine.keysFeatureEnabled = cfg.keysSupport; OsuWaveEngine.keysAlwaysActive = cfg.keysAlwaysActive; OsuWaveEngine.keysProcessList = cfg.keysProcessList; OsuWaveEngine.keysBindingsJson = cfg.keysBindingsJson; OsuWaveEngine.keysCountEnabled = cfg.keysCountEnabled; OsuWaveEngine.showOsuPP = cfg.showOsuPP; syncLayerShell(); syncEngine() }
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
        function onShowOsuPPChanged() { OsuWaveEngine.showOsuPP = cfg.showOsuPP ; saveDebounce.restart() }
        function onAutoPauseOnOsuChanged() { root.syncEngine() ; saveDebounce.restart() }
        function onMuteDiscordOnOsuChanged() { OsuWaveEngine.muteDiscordOnOsu = cfg.muteDiscordOnOsu ; saveDebounce.restart() }
        function onIslandAnchorChanged() { root.syncLayerShell() ; saveDebounce.restart() }
        function onCompactExpandedChanged() { root.updateMask() ; saveDebounce.restart() }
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



    Binding { target: OsuWaveEngine; property: "uiWindowsLoaded"; value: settingsLoader.active || crosshairLoader.active || systemLoader.active || keysWindowLoader.active }

    Binding { target: OsuWaveEngine; property: "keysFeatureEnabled"; value: cfg.keysSupport }
    Binding { target: OsuWaveEngine; property: "keysAlwaysActive"; value: cfg.keysAlwaysActive }
    Binding { target: OsuWaveEngine; property: "keysProcessList"; value: cfg.keysProcessList }
    Binding { target: OsuWaveEngine; property: "keysBindingsJson"; value: cfg.keysBindingsJson }
    Binding { target: OsuWaveEngine; property: "keysCountEnabled"; value: cfg.keysCountEnabled }
    Binding { target: OsuWaveEngine; property: "muteDiscordOnOsu"; value: cfg.muteDiscordOnOsu }
    Binding { target: OsuWaveEngine; property: "discordRpcEnabled"; value: cfg.discordRpcEnabled }
    Binding { target: OsuWaveEngine; property: "discordRpcOrderJson"; value: cfg.discordRpcOrderJson }
    Binding { target: OsuWaveEngine; property: "discordRpcShowLinks"; value: cfg.discordRpcShowLinks }
    Binding { target: OsuWaveEngine; property: "discordRpcShowTimeline"; value: cfg.discordRpcShowTimeline }
    Binding { target: OsuWaveEngine; property: "miniStickerUrl"; value: cfg.miniStickerUrl }



    Loader {
        id: keysWindowLoader
        active: false
        source: "KeysWindow.qml"
        onLoaded: {
            item.settingsObj = cfg
            item.openKeysSettings()
        }
    }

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
        onLoaded: {
            item.settingsObj = cfg
            item.openSettings(root.targetSettingsTab)
        }
    }

    // Unload hidden auxiliary windows after 5 minutes of inactivity to free memory.
    property var _uiLoaders: [settingsLoader, crosshairLoader, systemLoader, keysWindowLoader]
    property var _uiLoaderLastActive: ({})
    Timer {
        id: uiIdleUnloadTimer
        interval: 10000
        running: true
        repeat: true
        onTriggered: {
            var now = Date.now()
            for (var i = 0; i < root._uiLoaders.length; ++i) {
                var ld = root._uiLoaders[i]
                if (!ld || !ld.active) {
                    if (root._uiLoaderLastActive[i] !== undefined) delete root._uiLoaderLastActive[i]
                    continue
                }
                if (!ld.item) {
                    root._uiLoaderLastActive[i] = now
                    continue
                }
                var visibleNow = ld.item.uiWindowVisible === true
                if (visibleNow) {
                    root._uiLoaderLastActive[i] = now
                } else {
                    if (root._uiLoaderLastActive[i] === undefined) root._uiLoaderLastActive[i] = now
                    if (now - root._uiLoaderLastActive[i] >= 300000) {
                        ld.active = false
                        delete root._uiLoaderLastActive[i]
                    }
                }
            }
        }
    }


    Item {
        id: dragGridOverlay
        anchors.fill: parent
        visible: cfg.manualDragEnabled && cfg.manualDragEditing
        property bool nearIsland: dragHoverArea.containsMouse || islandDragArea.drag.active
        opacity: nearIsland ? 1.0 : 0.18
        Behavior on opacity { NumberAnimation { duration: Math.round(220 * root.animScale) } }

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
        Behavior on opacity { NumberAnimation { duration: Math.round(220 * root.animScale); easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: Math.round(260 * root.animScale); easing.type: Easing.OutBack } }

        width: pillW; height: pillH; radius: pillH / 2
        color: "#0b0e14"
        border.color: Qt.rgba(1, 1, 1, 0.14); border.width: 1

        x: root.expanded ? (islandBox.x + (islandBox.width - width) / 2)
           : (cfg.cavaIslandPos === "left" ? (islandBox.x - width - cfg.cavaIslandGap)
              : (cfg.cavaIslandPos === "right" ? (islandBox.x + islandBox.width + cfg.cavaIslandGap)
                 : (islandBox.x + (islandBox.width - width) / 2)))

        y: root.expanded ? (islandBox.y + (islandBox.height - height) / 2)
           : (cfg.cavaIslandPos === "bottom" ? (root.bottomAnchored ? (islandBox.y - height - cfg.cavaIslandGap) : (islandBox.y + islandBox.height + cfg.cavaIslandGap))
              : (islandBox.y + (islandBox.height - height) / 2))

        Behavior on x { NumberAnimation { duration: Math.round(280 * root.animScale); easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: Math.round(280 * root.animScale); easing.type: Easing.OutCubic } }
        onXChanged: root.updateMask()
        onYChanged: root.updateMask()

        Row {
            anchors.centerIn: parent; spacing: 2
            Repeater {
                model: OsuWaveEngine.bars
                Rectangle {
                    width: Math.max(2, Math.floor((cavaDetachedPill.width - 20) / Math.max(1, OsuWaveEngine.bars.length)) - 1)
                    height: Math.max(3, Math.round(modelData * (cavaDetachedPill.height - 6)))
                    radius: width / 2
                    anchors.verticalCenter: parent.verticalCenter
                    color: cfg.accentColor
                }
            }
        }
    }


    Rectangle {
        id: attachedKeysPill
        antialiasing: true
        layer.enabled: true
        layer.samples: 4
        visible: root.keysActiveRaw && (opacity > 0.02)
        readonly property bool hiddenInExpanded: root.expanded && !cfg.compactExpanded
        opacity: hiddenInExpanded ? 0.0 : 1.0
        scale: hiddenInExpanded ? 0.82 : 1.0
        Behavior on opacity { NumberAnimation { duration: Math.round(180 * root.animScale); easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: Math.round(220 * root.animScale); easing.type: Easing.OutCubic } }

        readonly property int kpsW: 34
        readonly property int targetPillW: Math.max(10, root.liveKeysList.length * root.keysStyle0TileW + Math.max(0, root.liveKeysList.length - 1) * 4 + 10 + kpsW + 8)
        width: targetPillW
        height: Math.max(34, Math.min(46, cfg.miniHeight + 4))
        radius: 13

        x: root.keysOnLeft
           ? (root.expanded && !cfg.compactExpanded ? Math.round(islandBox.x + 8) : Math.round(islandBox.x - width - 6))
           : (root.expanded && !cfg.compactExpanded ? Math.round(islandBox.x + islandBox.width - width - 8) : Math.round(islandBox.x + islandBox.width + 6))
        y: Math.round(islandBox.y + (islandBox.height - height) / 2)
        Behavior on x { NumberAnimation { duration: Math.round(240 * root.animScale); easing.type: Easing.OutCubic } }

        // Простая полупрозрачная подложка, без лишних градиентов
        color: Qt.rgba(0.05, 0.06, 0.10, 0.72)
        border.color: Qt.rgba(1, 1, 1, 0.14); border.width: 1

        onXChanged: root.updateMask()
        onYChanged: root.updateMask()
        onWidthChanged: root.updateMask()
        onOpacityChanged: root.updateMask()

        Row {
            anchors.centerIn: parent; spacing: 4
            Repeater {
                model: root.liveKeysList.length
                delegate: Rectangle {
                    required property int index
                    readonly property var itemData: root.liveKeysList[index] || ({ label: "", pressed: false, count: 0 })
                    width: root.keysStyle0TileW
                    height: attachedKeysPill.height - 8
                    radius: 5
                    color: itemData.pressed ? Qt.alpha(cfg.accentColor, 0.24) : Qt.rgba(1, 1, 1, 0.04)
                    border.width: 0
                    scale: itemData.pressed ? 0.93 : 1.0
                    Behavior on scale { NumberAnimation { duration: Math.round(90 * root.animScale); easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: Math.round(80 * root.animScale) } }

                    Rectangle {
                        anchors.bottom: parent.bottom; anchors.bottomMargin: 2
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width - 8; height: 2; radius: 1
                        color: cfg.accentColor
                        opacity: itemData.pressed ? 1.0 : 0.0
                        Behavior on opacity { NumberAnimation { duration: Math.round(70 * root.animScale) } }
                    }

                    Text { font.family: cfg.expandedFontFamily;
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: cfg.keysCountEnabled ? -4 : 0
                        text: itemData.label
                        color: itemData.pressed ? "#ffffff" : "#f1f5f9"
                        font.pixelSize: root.keysStyle0TileW < 25 ? 9 : 10; font.weight: Font.Bold
                    }
                    Text { font.family: cfg.expandedFontFamily;
                        visible: cfg.keysCountEnabled
                        anchors.bottom: parent.bottom; anchors.bottomMargin: 3
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: itemData.count
                        color: itemData.pressed ? "#ffffff" : "#94a3b8"
                        font.pixelSize: 7; font.weight: Font.Medium
                        scale: itemData.pressed ? 1.12 : 1.0
                        Behavior on scale { NumberAnimation { duration: Math.round(90 * root.animScale); easing.type: Easing.OutCubic } }
                    }
                }
            }

            // Разделитель и KPS
            Rectangle {
                width: 1; height: attachedKeysPill.height - 16
                anchors.verticalCenter: parent.verticalCenter
                color: Qt.rgba(1, 1, 1, 0.14)
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: attachedKeysPill.kpsW
                spacing: 0
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: OsuWaveEngine.keysKps
                    color: cfg.accentColor
                    font.family: cfg.expandedFontFamily
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "KPS"
                    color: "#94a3b8"
                    font.family: cfg.expandedFontFamily
                    font.pixelSize: 7
                    font.weight: Font.DemiBold
                }
            }
        }
    }

    Item {
        id: islandBox
        y: cfg.manualDragEnabled ? (cfg.manualDragEditing ? cfg.manualDragY : 4)
           : (cfg.islandAnchor === "bottom" ? (parent.height - height - 4 + root.layerShiftY - root.gameShiftY) : (4 + root.layerShiftY + root.gameShiftY))
        x: {
            var kw = root.keysStyle0W
            if (!cfg.manualDragEnabled) {
                if (cfg.alignMode === 0) return 4
                if (cfg.alignMode === 2) return Math.max(4 + kw, Math.round(parent.width - width - 4))
                return Math.max(4, Math.round((parent.width - (width + kw)) / 2))
            }
            if (cfg.manualDragEditing) return cfg.manualDragX
            var miniW = cfg.miniWidth + (cfg.miniStickerUrl !== "" && cfg.miniStickerPos !== "top" ? cfg.miniStickerSize + 6 : 0)
            var relMiniX = cfg.manualDragX - root.customWinLeft
            var rawX = relMiniX
            if (root.dragExpandDir === 2) rawX = (relMiniX + miniW) - width
            else if (root.dragExpandDir === 1) rawX = (relMiniX + Math.round(miniW / 2)) - Math.round((width + kw) / 2)
            return Math.max(4 + (root.keysOnLeft ? kw : 0), Math.min(parent.width - width - (root.keysOnLeft ? 4 : kw + 4), Math.round(rawX)))
        }
        width: root.targetW; height: root.targetH; scale: root.layerScale; transformOrigin: root.bottomAnchored ? Item.Bottom : Item.Top
        onXChanged: root.updateMask()
        onYChanged: root.updateMask()
        onWidthChanged: root.updateMask()
        onHeightChanged: root.updateMask()
        Behavior on width { NumberAnimation { duration: Math.round(260 * root.animScale); easing.type: Easing.OutCubic } }
        Behavior on height { NumberAnimation { duration: Math.round(260 * root.animScale); easing.type: Easing.OutCubic } }


        UiEffectOverlay {
            id: uiParticlesLayer
            anchors.top: parent.top; anchors.bottom: parent.bottom
            anchors.topMargin: 2; anchors.bottomMargin: 2
            anchors.left: parent.left
            anchors.leftMargin: (!root.expanded && cfg.miniStickerUrl !== "" && cfg.miniStickerPos === "left") ? (cfg.miniStickerSize + 8) : 2
            anchors.right: parent.right
            anchors.rightMargin: (!root.expanded && cfg.miniStickerUrl !== "" && cfg.miniStickerPos !== "left") ? (cfg.miniStickerSize + 8) : 2
            effect: cfg.uiEffect
            count: cfg.uiEffectCount
            speed: cfg.uiEffectSpeed
            motionEnabled: cfg.animMode !== 0 && root.visible
            z: 2
        }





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
            Text { font.family: cfg.expandedFontFamily;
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
            radius: root.expanded ? 26 : cfg.miniRadius; Behavior on radius { NumberAnimation { duration: Math.round(240 * root.animScale) } }
            color: cfg.idleBgColor; border.width: 1; border.color: Qt.rgba(1, 1, 1, root.expanded ? 0.20 : 0.22)

            Item {
                id: artSrc
                width: cardBg.width - 2; height: cardBg.height - 2
                visible: false; layer.enabled: true; layer.smooth: true
                Rectangle { anchors.fill: parent; color: cfg.idleBgColor }
                // Развёрнутый вид без обложки: тёмное стекло + accent-градиент (без фона мини-плашки)
                Rectangle {
                    anchors.fill: parent
                    visible: root.expanded && root.trackArt === ""
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: Qt.rgba(cfg.accentColor.r, cfg.accentColor.g, cfg.accentColor.b, 0.46) }
                        GradientStop { position: 0.55; color: Qt.rgba(cfg.accentColor.r, cfg.accentColor.g, cfg.accentColor.b, 0.14) }
                        GradientStop { position: 1.0; color: Qt.rgba(0.02, 0.03, 0.06, 0.0) }
                    }
                }
                Rectangle {
                    anchors.fill: parent
                    visible: root.expanded && root.trackArt === ""
                    gradient: Gradient {
                        orientation: Gradient.Vertical
                        GradientStop { position: 0.0; color: Qt.rgba(0.02, 0.04, 0.08, 0.06) }
                        GradientStop { position: 1.0; color: Qt.rgba(0.02, 0.04, 0.08, 0.58) }
                    }
                }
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
                    Behavior on opacity { NumberAnimation { duration: Math.round(260 * root.animScale) } }
                }
            }

            Kirigami.ShadowedTexture {
                anchors.fill: parent; anchors.margins: 1
                radius: Math.max(0, cardBg.radius - 1)
                source: artSrc
            }

            // Затемнение свёрнутой плашки (равномерное)
            Kirigami.ShadowedRectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Math.max(0, cardBg.radius - 1)
                color: Qt.rgba(0, 0, 0, cfg.coverDim / 100.0)
                opacity: root.expanded ? 0.0 : 1.0
                Behavior on opacity { NumberAnimation { duration: Math.round(220 * root.animScale) } }
            }

            // Затемнение развёрнутой Glass Card: градиентный scrim под текстом и кнопками
            Item {
                anchors.fill: parent
                anchors.margins: 1
                opacity: root.expanded ? 1.0 : 0.0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Math.round(240 * root.animScale) } }
                Rectangle {
                    anchors.fill: parent
                    radius: Math.max(0, cardBg.radius - 1)
                    antialiasing: true
                    gradient: Gradient {
                        orientation: Gradient.Vertical
                        GradientStop { position: 0.0; color: Qt.rgba(0.02, 0.03, 0.06, Math.min(0.88, 0.14 + cfg.coverDim / 100.0 * 0.38)) }
                        GradientStop { position: 0.55; color: Qt.rgba(0.02, 0.03, 0.06, Math.min(0.90, 0.25 + cfg.coverDim / 100.0 * 0.42)) }
                        GradientStop { position: 1.0; color: Qt.rgba(0.02, 0.03, 0.06, Math.min(0.94, 0.38 + cfg.coverDim / 100.0 * 0.42)) }
                    }
                }
                Rectangle {
                    anchors.fill: parent
                    radius: Math.max(0, cardBg.radius - 1)
                    antialiasing: true
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: Qt.rgba(0.02, 0.03, 0.06, 0.0) }
                        GradientStop { position: 0.42; color: Qt.rgba(0.02, 0.03, 0.06, 0.12) }
                        GradientStop { position: 1.0; color: Qt.rgba(0.02, 0.03, 0.06, 0.30) }
                    }
                }
            }

            // Тонкая accent-обводка развёрнутой карточки
            Rectangle {
                visible: root.expanded
                anchors.fill: parent
                radius: cardBg.radius
                color: "transparent"
                antialiasing: true
                border.width: 1
                border.color: Qt.rgba(cfg.accentColor.r, cfg.accentColor.g, cfg.accentColor.b, 0.32)
            }

            // Прогресс в свёрнутой плашке
            Rectangle {
                id: progTrack
                visible: !root.expanded && (root.hasActiveMedia || root.useOsuMap) && root.curLenSec > 0
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.leftMargin: Math.max(14, cfg.miniRadius * 0.9)
                anchors.rightMargin: Math.max(14, cfg.miniRadius * 0.9)
                anchors.bottomMargin: 2.5
                height: 2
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
                readonly property real sidePad: root.expanded ? 10 : Math.max(12, cfg.miniRadius * 0.85)
                anchors.left: parent.left; anchors.right: parent.right
                anchors.leftMargin: sidePad; anchors.rightMargin: sidePad
                anchors.top: (!root.expanded && cfg.miniCavaPos === "top") ? parent.top : undefined
                anchors.bottom: (root.expanded || cfg.miniCavaPos !== "top") ? parent.bottom : undefined
                anchors.topMargin: (!root.expanded && cfg.miniCavaPos === "top") ? 3 : 0
                anchors.bottomMargin: root.expanded ? (root.mapMode ? 14 : 34) : 3
                height: root.expanded ? Math.max(36, parent.height - (root.mapMode ? 52 : 64)) : (parent.height * 0.72)
                visible: root.expanded ? (cfg.cavaEnabled && (root.mediaMode || root.mapMode)) : cfg.miniCavaEnabled
                opacity: (cfg.cavaOpacity / 100.0) * (root.expanded ? 0.82 : 1.0)

                Row {
                    id: cavaRow; anchors.fill: parent; spacing: cfg.cavaRenderMode === "bars" ? 1.5 : 3
                    readonly property bool shown: cavaBox.visible && cfg.cavaRenderMode !== "wave"
                    visible: shown
                    readonly property int cnt: shown ? Math.min(cfg.cavaBars, root.expanded ? 64 : 32) : 0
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
                    id: waveCanvas; anchors.fill: parent
                    readonly property bool shown: cavaBox.visible && cfg.cavaRenderMode === "wave"
                    visible: shown
                    property var tickBars: OsuWaveEngine.bars
                    onTickBarsChanged: if (visible) requestPaint()
                    onVisibleChanged: if (visible) requestPaint()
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
                opacity: !root.expanded ? 1.0 : 0.0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Math.round(150 * root.animScale); easing.type: Easing.OutQuad } }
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

                Text { font.family: cfg.expandedFontFamily;
                    Layout.fillWidth: true
                    text: root.miniTitleText
                    color: "#ffffff"; elide: Text.ElideRight; font.pixelSize: 11; font.weight: Font.DemiBold
                }

                Rectangle {
                    visible: root.osuPPVisible && (root.mapMode || root.isOsuActive)
                    Layout.preferredWidth: miniPPText.implicitWidth + 12
                    Layout.preferredHeight: 20
                    Layout.alignment: Qt.AlignVCenter
                    radius: 10
                    color: Qt.rgba(cfg.accentColor.r, cfg.accentColor.g, cfg.accentColor.b, 0.24)
                    border.width: 1
                    border.color: Qt.rgba(cfg.accentColor.r, cfg.accentColor.g, cfg.accentColor.b, 0.55)
                    Text {
                        id: miniPPText
                        anchors.centerIn: parent
                        text: "PP " + Number(OsuWaveEngine.osuLivePP).toFixed(1)
                        color: "#ffffff"
                        font.family: cfg.expandedFontFamily
                        font.pixelSize: 9
                        font.weight: Font.Bold
                    }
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
                        icon.name: "media-skip-backward"; icon.source: Qt.resolvedUrl("icons/media-skip-backward.svg"); icon.color: "#ffffff"; icon.width: 13; icon.height: 13
                        onClicked: OsuWaveEngine.previousTrack()
                    }
                    QQC2.ToolButton {
                        background: Rectangle { radius: 12; color: parent.hovered ? Qt.rgba(1, 1, 1, 0.16) : "transparent" }
                        padding: 0; implicitWidth: 24; implicitHeight: 24
                        icon.name: root.isPlaying ? "media-playback-pause" : "media-playback-start"; icon.source: Qt.resolvedUrl(root.isPlaying ? "icons/media-playback-pause.svg" : "icons/media-playback-start.svg"); icon.color: "#ffffff"; icon.width: 14; icon.height: 14
                        onClicked: OsuWaveEngine.playPause()
                    }
                    QQC2.ToolButton {
                        background: Rectangle { radius: 11; color: parent.hovered ? Qt.rgba(1, 1, 1, 0.14) : "transparent" }
                        padding: 0; implicitWidth: 22; implicitHeight: 22
                        icon.name: "media-skip-forward"; icon.source: Qt.resolvedUrl("icons/media-skip-forward.svg"); icon.color: "#ffffff"; icon.width: 13; icon.height: 13
                        onClicked: OsuWaveEngine.nextTrack()
                    }
                }
            }

            Item {
                visible: !root.expanded && cfg.miniStickerUrl !== "" && false
                opacity: root.expanded ? 0.0 : 1.0
                Behavior on opacity { NumberAnimation { duration: Math.round(150 * root.animScale) } }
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

            Loader {
                id: expandedContentLoader
                anchors.fill: parent
                active: root.expanded || root.expandedKeepAlive
                sourceComponent: expandedContentComp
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
                var openUp = cfg.islandAnchor === "bottom" && !cfg.manualDragEnabled
                y = openUp ? -(height + 6) : (islandBox.height + 6)
                open()
                if (openUp) Qt.callLater(function() { if (ctxPopup.visible) { ctxPopup.y = -(ctxPopup.height + 6); root.updateMask() } })
            }

            enter: Transition {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Math.round(140 * root.animScale); easing.type: Easing.OutQuad }
                NumberAnimation { property: "y"; from: (cfg.islandAnchor === "bottom" && !cfg.manualDragEnabled) ? -(ctxPopup.height + 2) : (islandBox.height - 2); to: (cfg.islandAnchor === "bottom" && !cfg.manualDragEnabled) ? -(ctxPopup.height + 6) : (islandBox.height + 6); duration: Math.round(160 * root.animScale); easing.type: Easing.OutCubic }
            }
            exit: Transition {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Math.round(90 * root.animScale) }
            }

            background: Rectangle {
                radius: 14
                color: "#11141c"
                border.color: Qt.rgba(1, 1, 1, 0.20)
                border.width: 1
                clip: true
            }

            contentItem: Item {
                id: ctxPopupContent
                implicitWidth: ctxPopupColumn.implicitWidth
                implicitHeight: ctxPopupColumn.implicitHeight

                UiEffectOverlay {
                    anchors.fill: parent
                    effect: cfg.uiEffect
                    count: cfg.uiEffectCount
                    speed: cfg.uiEffectSpeed
                    motionEnabled: cfg.animMode !== 0 && ctxPopup.visible
                    z: 0
                }

                ColumnLayout {
                    id: ctxPopupColumn
                    anchors.fill: parent
                    spacing: 3

                    Rectangle {
                    Layout.fillWidth: true; height: 32; radius: 9
                    color: mSet.containsMouse ? (Qt.rgba(1, 1, 1, 0.10)) : "transparent"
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
                    color: mCrsSup.containsMouse ? (Qt.rgba(1, 1, 1, 0.10)) : "transparent"
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                        Text { Layout.fillWidth: true; text: root.tr("Crosshair support", "Поддержка прицела"); color: "#e2e8f0"; font.pixelSize: 12 }
                        Rectangle {
                            width: 32; height: 18; radius: 9
                            color: cfg.crosshairSupport ? cfg.accentColor : "#23293a"
                            Behavior on color { ColorAnimation { duration: Math.round(140 * root.animScale) } }
                            Rectangle {
                                width: 14; height: 14; radius: 7; y: 2 + root.gameShiftY
                                x: cfg.crosshairSupport ? 16 : 2
                                color: "#ffffff"
                                Behavior on x { NumberAnimation { duration: Math.round(140 * root.animScale); easing.type: Easing.OutCubic } }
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
                    color: mCrsCfg.containsMouse ? (Qt.rgba(1, 1, 1, 0.10)) : "transparent"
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
                    color: mRep.containsMouse ? (Qt.rgba(1, 1, 1, 0.10)) : "transparent"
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
                    color: mKeyTog.containsMouse ? (Qt.rgba(1, 1, 1, 0.10)) : "transparent"
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                        Text { Layout.fillWidth: true; text: root.tr("Key overlay", "Оверлей клавиш"); color: "#e2e8f0"; font.pixelSize: 12 }
                        Rectangle {
                            width: 30; height: 16; radius: 8
                            color: cfg.keysSupport ? cfg.accentColor : "#23293a"
                            Rectangle { width: 12; height: 12; radius: 6; y: 2; x: cfg.keysSupport ? 16 : 2; color: "#ffffff"}
                        }
                    }
                    MouseArea { id: mKeyTog; anchors.fill: parent; hoverEnabled: true; onClicked: { cfg.keysSupport = !cfg.keysSupport; root.syncLayerShell(); saveDebounce.restart() } }
                }

                Rectangle {
                    visible: cfg.keysSupport
                    Layout.fillWidth: true; height: 32; radius: 9
                    color: mKeyCfg.containsMouse ? (Qt.rgba(1, 1, 1, 0.10)) : "transparent"
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                        Text { Layout.fillWidth: true; text: root.tr("Configure keys...", "Настроить клавиши..."); color: "#e2e8f0"; font.pixelSize: 12 }
                    }
                    MouseArea {
                        id: mKeyCfg; anchors.fill: parent; hoverEnabled: true
                        onClicked: {
                            ctxPopup.close()
                            if (!keysWindowLoader.active) keysWindowLoader.active = true
                            else if (keysWindowLoader.item) keysWindowLoader.item.openKeysSettings()
                        }
                    }
                }
                Rectangle {
                    Layout.fillWidth: true; height: 32; radius: 9
                    color: mOvr.containsMouse ? (Qt.rgba(1, 1, 1, 0.10)) : "transparent"
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                        Text { Layout.fillWidth: true; text: root.tr("Over fullscreen", "Поверх фуллскрина"); color: "#e2e8f0"; font.pixelSize: 12 }
                        Rectangle {
                            width: 32; height: 18; radius: 9
                            color: cfg.overFullscreen ? cfg.accentColor : "#23293a"
                            Behavior on color { ColorAnimation { duration: Math.round(140 * root.animScale) } }
                            Rectangle {
                                width: 14; height: 14; radius: 7; y: 2
                                x: cfg.overFullscreen ? 16 : 2
                                color: "#ffffff"
                                Behavior on x { NumberAnimation { duration: Math.round(140 * root.animScale); easing.type: Easing.OutCubic } }
                            }
                        }
                    }
                    MouseArea { id: mOvr; anchors.fill: parent; hoverEnabled: true; onClicked: cfg.overFullscreen = !cfg.overFullscreen }
                }

                Rectangle {
                    Layout.fillWidth: true; height: 32; radius: 9
                    color: mHide.containsMouse ? (Qt.rgba(1, 1, 1, 0.10)) : "transparent"
                    Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: root.tr("Hide to tray", "Скрыть в трей"); color: "#e2e8f0"; font.pixelSize: 12 }
                    MouseArea { id: mHide; anchors.fill: parent; hoverEnabled: true; onClicked: { ctxPopup.close(); root.hide() } }
                }

                Rectangle {
                    Layout.fillWidth: true; height: 32; radius: 9
                    color: mLng.containsMouse ? (Qt.rgba(1, 1, 1, 0.10)) : "transparent"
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
                    color: mSys.containsMouse ? (Qt.rgba(1, 1, 1, 0.10)) : "transparent"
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


    Component {
        id: expandedContentComp
            Item {
                id: expandedContent
                opacity: root.expanded ? 1.0 : 0.0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Math.round(180 * root.animScale); easing.type: Easing.OutQuad } }
                anchors.fill: parent

                // ===== Expanded redesign selector: Legacy (stock layout) =====
                Item {
                    id: legacyExpanded
                    anchors.fill: parent
                    visible: root.expandedStyleId === "legacy"
                    opacity: visible ? 1.0 : 0.0

                // ПРАВАЯ КОЛОНКА: вертикальный блок из трёх кнопок (только медиа)
                Item {
                    id: controlsCol
                    visible: root.mediaMode
                    width: cfg.compactExpanded ? 26 : 38
                    anchors.right: parent.right
                    anchors.rightMargin: cfg.compactExpanded ? 6 : 16
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: cfg.compactExpanded ? -12 : -17
                    height: 114

                    Column {
                        anchors.centerIn: parent
                        spacing: cfg.compactExpanded ? 3 : 5

                        QQC2.ToolButton {
                            id: prevBtn
                            width: cfg.compactExpanded ? 24 : 32
                            height: cfg.compactExpanded ? 24 : 32
                            padding: 0
                            background: Rectangle {
                                radius: 16
                                color: prevBtn.hovered ? Qt.rgba(1, 1, 1, 0.14) : "transparent"
                                Behavior on color { ColorAnimation { duration: 110 } }
                            }
                            icon.name: "media-skip-backward"
                            icon.source: Qt.resolvedUrl("icons/media-skip-backward.svg")
                            icon.color: "#f1f5f9"
                            icon.width: 15
                            icon.height: 15
                            onClicked: OsuWaveEngine.previousTrack()
                        }

                        QQC2.ToolButton {
                            id: playBtn
                            width: cfg.compactExpanded ? 24 : 32
                            height: cfg.compactExpanded ? 24 : 32
                            padding: 0
                            background: Rectangle {
                                radius: 16
                                antialiasing: true
                                color: playBtn.hovered ? Qt.rgba(1, 1, 1, 0.14) : "transparent"
                                Behavior on color { ColorAnimation { duration: 110 } }
                            }
                            icon.name: root.isPlaying ? "media-playback-pause" : "media-playback-start"
                            icon.source: Qt.resolvedUrl(root.isPlaying ? "icons/media-playback-pause.svg" : "icons/media-playback-start.svg")
                            icon.color: "#ffffff"
                            icon.width: 18
                            icon.height: 18
                            onClicked: OsuWaveEngine.playPause()
                        }

                        QQC2.ToolButton {
                            id: nextBtn
                            width: cfg.compactExpanded ? 24 : 32
                            height: cfg.compactExpanded ? 24 : 32
                            padding: 0
                            background: Rectangle {
                                radius: 16
                                color: nextBtn.hovered ? Qt.rgba(1, 1, 1, 0.14) : "transparent"
                                Behavior on color { ColorAnimation { duration: 110 } }
                            }
                            icon.name: "media-skip-forward"
                            icon.source: Qt.resolvedUrl("icons/media-skip-forward.svg")
                            icon.color: "#f1f5f9"
                            icon.width: 15
                            icon.height: 15
                            onClicked: OsuWaveEngine.nextTrack()
                        }
                    }
                }

                // ЦЕНТР: источник/статус, заголовок, исполнитель/сложность, прогресс
                Item {
                    id: mainPane
                    anchors.left: parent.left
                    anchors.leftMargin: cfg.compactExpanded ? 14 : 22
                    anchors.right: root.mediaMode ? controlsCol.left : parent.right
                    anchors.rightMargin: root.mediaMode ? (cfg.compactExpanded ? 6 : 12) : (root.mapMode ? (cfg.compactExpanded ? 12 : 22) : (cfg.compactExpanded ? 12 : 18))
                    anchors.top: parent.top
                    anchors.topMargin: root.mapMode ? (cfg.compactExpanded ? 8 : 14) : (cfg.compactExpanded ? 7 : 13)
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: root.mediaMode ? (cfg.compactExpanded ? 28 : 36) : (cfg.compactExpanded ? 8 : 14)

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 2

                        // Верхняя строка: чип источника + статус osu! / воспроизведения
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 22
                            spacing: 6

                            Rectangle {
                                visible: !(cfg.compactExpanded && root.mapMode)
                                Layout.preferredHeight: cfg.compactExpanded ? 20 : 22
                                Layout.preferredWidth: chipRow.implicitWidth + (cfg.compactExpanded ? 14 : 18)
                                Layout.alignment: Qt.AlignVCenter
                                radius: 11
                                color: Qt.rgba(1, 1, 1, 0.10)
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.12)
                                Row {
                                    id: chipRow
                                    anchors.centerIn: parent
                                    spacing: 6
                                    Rectangle {
                                        width: 6
                                        height: 6
                                        radius: 3
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: root.sourceDotColor
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: root.sourceLabel
                                        color: "#f8fafc"
                                        font.family: cfg.expandedFontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }
                                }
                            }

                            Item { Layout.fillWidth: true }

                            Rectangle {
                                visible: root.osuBadgeVisible
                                Layout.preferredHeight: 22
                                Layout.preferredWidth: badgeRow.implicitWidth + 16
                                Layout.alignment: Qt.AlignVCenter
                                radius: 11
                                color: Qt.rgba(1, 1, 1, 0.08)
                                border.width: 1
                                border.color: OsuWaveEngine.osuPaused ? Qt.rgba(0.96, 0.62, 0.04, 0.5) : Qt.rgba(1, 1, 1, 0.14)
                                Row {
                                    id: badgeRow
                                    anchors.centerIn: parent
                                    spacing: 5
                                    Rectangle {
                                        width: 6
                                        height: 6
                                        radius: 3
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: OsuWaveEngine.osuPaused ? "#f59e0b" : cfg.accentColor
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: root.osuBadgeText
                                        color: "#f1f5f9"
                                        font.family: cfg.expandedFontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }
                                }
                            }

                            Rectangle {
                                visible: !root.osuBadgeVisible && root.mediaMode
                                Layout.preferredHeight: 22
                                Layout.preferredWidth: statusRow.implicitWidth + 16
                                Layout.alignment: Qt.AlignVCenter
                                radius: 11
                                color: Qt.rgba(1, 1, 1, 0.07)
                                Row {
                                    id: statusRow
                                    anchors.centerIn: parent
                                    spacing: 5
                                    Rectangle {
                                        width: 6
                                        height: 6
                                        radius: 3
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: root.isPlaying ? cfg.accentColor : "#f59e0b"
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: root.isPlaying ? root.tr("Playing", "Играет") : root.tr("Paused", "Пауза")
                                        color: "#e2e8f0"
                                        font.family: cfg.expandedFontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }
                                }
                            }

                            Rectangle {
                                visible: !root.osuBadgeVisible && !root.mediaMode && !root.mapMode
                                Layout.preferredHeight: 22
                                Layout.preferredWidth: idleRow.implicitWidth + 16
                                Layout.alignment: Qt.AlignVCenter
                                radius: 11
                                color: Qt.rgba(1, 1, 1, 0.07)
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.10)
                                Row {
                                    id: idleRow
                                    anchors.centerIn: parent
                                    spacing: 5
                                    Rectangle {
                                        width: 6
                                        height: 6
                                        radius: 3
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: "#94a3b8"
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: root.tr("Idle", "Ожидание")
                                        color: "#e2e8f0"
                                        font.family: cfg.expandedFontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }
                                }
                            }
                        }

                        Item { visible: !root.mediaMode; Layout.fillHeight: true; Layout.minimumHeight: 2 }

                        // Название трека / карты
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.topMargin: root.mapMode ? 0 : 3
                            text: root.mapMode ? root.mapNameText : root.trackTitle
                            color: "#ffffff"
                            horizontalAlignment: root.mapMode ? Text.AlignHCenter : Text.AlignLeft
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            font.family: cfg.expandedFontFamily
                            font.pixelSize: root.mapMode ? (cfg.compactExpanded ? 15 : 20) : (cfg.compactExpanded ? 14 : 18)
                            font.weight: Font.Bold
                        }

                        // Исполнитель (медиа или osu!-карта)
                        Text {
                            visible: root.mapMode ? root.mapArtistText !== "" : root.trackArtist !== ""
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root.mapMode ? root.mapArtistText : root.trackArtist
                            color: "#cbd5e1"
                            horizontalAlignment: root.mapMode ? Text.AlignHCenter : Text.AlignLeft
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            font.family: cfg.expandedFontFamily
                            font.pixelSize: cfg.compactExpanded ? 10 : 12
                        }

                        // Сложность + метаданные карты (BPM / OD / AR / K)
                        RowLayout {
                            visible: root.mapMode && (root.mapDiffText !== "" || root.mapMetaText !== "")
                            Layout.alignment: Qt.AlignHCenter
                            Layout.topMargin: 3
                            spacing: cfg.compactExpanded ? 4 : 8

                            Rectangle {
                                visible: root.mapDiffText !== ""
                                Layout.preferredHeight: cfg.compactExpanded ? 20 : 22
                                Layout.maximumWidth: cfg.compactExpanded ? 96 : 180
                                Layout.preferredWidth: Math.min(cfg.compactExpanded ? 96 : 180, diffRow.implicitWidth + (cfg.compactExpanded ? 12 : 18))
                                radius: 11
                                color: Qt.rgba(cfg.accentColor.r, cfg.accentColor.g, cfg.accentColor.b, 0.22)
                                border.width: 1
                                border.color: Qt.rgba(cfg.accentColor.r, cfg.accentColor.g, cfg.accentColor.b, 0.55)
                                Row {
                                    id: diffRow
                                    anchors.centerIn: parent
                                    spacing: 4
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "★"
                                        color: cfg.accentColor
                                        font.pixelSize: 9
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.min(implicitWidth, cfg.compactExpanded ? 74 : 150)
                                        text: root.mapDiffText
                                        color: "#f8fafc"
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                        font.family: cfg.expandedFontFamily
                                        font.pixelSize: cfg.compactExpanded ? 9 : 10
                                        font.weight: Font.DemiBold
                                    }
                                }
                            }
                            Text {
                                visible: root.mapMetaText !== ""
                                Layout.alignment: Qt.AlignVCenter
                                text: root.mapMetaText
                                color: "#e2e8f0"
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                font.family: cfg.expandedFontFamily
                                font.pixelSize: cfg.compactExpanded ? 9 : 10
                                font.weight: Font.Medium
                            }
                            Rectangle {
                                visible: root.mapMode && cfg.muteDiscordOnOsu && OsuWaveEngine.osuDiscordMuted
                                Layout.preferredHeight: cfg.compactExpanded ? 18 : 20
                                Layout.preferredWidth: discordMuteLbl.implicitWidth + (cfg.compactExpanded ? 10 : 14)
                                radius: height / 2
                                color: Qt.rgba(0.35, 0.4, 1.0, 0.22)
                                border.width: 1
                                border.color: Qt.rgba(0.55, 0.6, 1.0, 0.55)
                                Text {
                                    id: discordMuteLbl
                                    anchors.centerIn: parent
                                    text: root.tr("Discord muted", "Discord: мьют")
                                    color: "#e0e7ff"
                                    font.family: cfg.expandedFontFamily
                                    font.pixelSize: cfg.compactExpanded ? 8 : 9
                                    font.weight: Font.DemiBold
                                }
                            }
                        }

                        // Live PP from tosu (osu!stable / osu!lazer)
                        RowLayout {
                            visible: root.osuPPVisible
                            Layout.alignment: Qt.AlignHCenter
                            Layout.topMargin: root.mapMode ? 2 : 0
                            spacing: cfg.compactExpanded ? 4 : 6

                            Rectangle {
                                Layout.preferredHeight: cfg.compactExpanded ? 18 : 20
                                Layout.preferredWidth: curPpChip.implicitWidth + (cfg.compactExpanded ? 10 : 14)
                                radius: height / 2
                                color: Qt.rgba(cfg.accentColor.r, cfg.accentColor.g, cfg.accentColor.b, 0.28)
                                border.width: 1
                                border.color: Qt.rgba(cfg.accentColor.r, cfg.accentColor.g, cfg.accentColor.b, 0.62)
                                Text {
                                    id: curPpChip
                                    anchors.centerIn: parent
                                    text: "PP " + Number(OsuWaveEngine.osuLivePP).toFixed(cfg.compactExpanded ? 1 : 2)
                                    color: "#ffffff"
                                    font.family: cfg.expandedFontFamily
                                    font.pixelSize: cfg.compactExpanded ? 9 : 10
                                    font.weight: Font.Bold
                                }
                            }
                            Rectangle {
                                visible: OsuWaveEngine.osuLiveFCPP > 0
                                Layout.preferredHeight: cfg.compactExpanded ? 18 : 20
                                Layout.preferredWidth: fcPpChip.implicitWidth + (cfg.compactExpanded ? 10 : 14)
                                radius: height / 2
                                color: Qt.rgba(1, 1, 1, 0.10)
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.18)
                                Text {
                                    id: fcPpChip
                                    anchors.centerIn: parent
                                    text: "FC " + Number(OsuWaveEngine.osuLiveFCPP).toFixed(cfg.compactExpanded ? 1 : 2)
                                    color: "#e2e8f0"
                                    font.family: cfg.expandedFontFamily
                                    font.pixelSize: cfg.compactExpanded ? 9 : 10
                                    font.weight: Font.DemiBold
                                }
                            }
                            Rectangle {
                                visible: !cfg.compactExpanded && OsuWaveEngine.osuLiveAcc > 0
                                Layout.preferredHeight: 20
                                Layout.preferredWidth: accPpChip.implicitWidth + 14
                                radius: height / 2
                                color: Qt.rgba(1, 1, 1, 0.08)
                                Text {
                                    id: accPpChip
                                    anchors.centerIn: parent
                                    text: Number(OsuWaveEngine.osuLiveAcc).toFixed(2) + "%"
                                    color: "#e2e8f0"
                                    font.family: cfg.expandedFontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.Medium
                                }
                            }
                            Rectangle {
                                visible: !cfg.compactExpanded && OsuWaveEngine.osuLiveCombo > 0
                                Layout.preferredHeight: 20
                                Layout.preferredWidth: comboPpChip.implicitWidth + 14
                                radius: height / 2
                                color: Qt.rgba(1, 1, 1, 0.08)
                                Text {
                                    id: comboPpChip
                                    anchors.centerIn: parent
                                    text: OsuWaveEngine.osuLiveCombo + "x"
                                    color: "#e2e8f0"
                                    font.family: cfg.expandedFontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.Medium
                                }
                            }
                        }

                        Item { visible: !root.mediaMode; Layout.fillHeight: true; Layout.minimumHeight: 2 }
                    }
                }

                // Полоса прогресса на всю ширину карточки (перетаскиваемая, только медиа)
                RowLayout {
                    visible: root.mediaMode && root.curLenSec > 0
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: cfg.compactExpanded ? 12 : 18
                    anchors.rightMargin: cfg.compactExpanded ? 12 : 18
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: cfg.compactExpanded ? 6 : 9
                    height: 18
                    spacing: cfg.compactExpanded ? 5 : 8

                    Text {
                        visible: cfg.showTimeLabels && !root.mapMode
                        Layout.alignment: Qt.AlignVCenter
                        text: root.formatTime(root.scrubActive ? root.scrubPos * root.curLenSec : root.curPosSec)
                        color: "#e2e8f0"
                        font.family: cfg.expandedFontFamily
                        font.pixelSize: 10
                        font.weight: Font.Medium
                    }

                    Item {
                        id: progArea
                        Layout.fillWidth: true
                        Layout.preferredHeight: 18
                        Layout.alignment: Qt.AlignVCenter
                        readonly property bool hovered: progMa.containsMouse
                        readonly property real shownProgress: Math.min(1.0, Math.max(0.0, root.scrubActive ? root.scrubPos : root.progress))
                        Rectangle {
                            id: progBg
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            height: (progArea.hovered && root.mediaMode) || root.scrubActive ? 6 : 3
                            radius: height / 2
                            color: Qt.rgba(1, 1, 1, 0.22)
                            Behavior on height { NumberAnimation { duration: 110 } }
                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: parent.width * progArea.shownProgress
                                radius: parent.radius
                                color: cfg.accentColor
                            }
                        }
                        Rectangle {
                            visible: root.mediaMode && (progArea.hovered || root.scrubActive)
                            width: 11
                            height: 11
                            radius: 5.5
                            color: "#ffffff"
                            border.width: 2
                            border.color: cfg.accentColor
                            anchors.verticalCenter: parent.verticalCenter
                            x: Math.min(progBg.width - width, Math.max(0, progBg.width * progArea.shownProgress - width / 2))
                        }
                        MouseArea {
                            id: progMa
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: root.mediaMode
                            acceptedButtons: Qt.LeftButton
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onPressed: (m) => {
                                if (!enabled || root.curLenSec <= 0) return
                                root.scrubPos = Math.min(1.0, Math.max(0.0, m.x / width))
                                root.scrubActive = true
                            }
                            onPositionChanged: (m) => {
                                if (root.scrubActive && pressed) root.scrubPos = Math.min(1.0, Math.max(0.0, m.x / width))
                            }
                            onReleased: (m) => {
                                if (!root.scrubActive) return
                                var p = Math.min(1.0, Math.max(0.0, m.x / width))
                                root.scrubPos = p
                                root.scrubActive = false
                                if (OsuWaveEngine.lengthSec > 0) OsuWaveEngine.seekTo(p * OsuWaveEngine.lengthSec)
                            }
                            onCanceled: root.scrubActive = false
                        }
                    }

                    Text {
                        visible: cfg.showTimeLabels && !root.mapMode
                        Layout.alignment: Qt.AlignVCenter
                        text: root.formatTime(root.curLenSec)
                        color: "#cbd5e1"
                        font.family: cfg.expandedFontFamily
                        font.pixelSize: 10
                        font.weight: Font.Medium
                    }
                }
                } // legacyExpanded

                // ===== Expanded style: test (centered editorial, horizontal controls) =====
                Item {
                    id: testExpanded
                    anchors.fill: parent
                    visible: root.expandedStyleId === "test"
                    opacity: visible ? 1.0 : 0.0

                    Row {
                        id: glassHeader
                        anchors.top: parent.top; anchors.topMargin: cfg.compactExpanded ? 8 : 11
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 7
                        Rectangle { width: 5; height: 5; radius: 2.5; anchors.verticalCenter: parent.verticalCenter; color: root.sourceDotColor }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.sourceLabel.toUpperCase()
                            color: "#f8fafc"
                            font.family: cfg.expandedFontFamily; font.pixelSize: 8; font.weight: Font.Bold; font.letterSpacing: 1.1
                        }
                        Rectangle { width: 1; height: 10; anchors.verticalCenter: parent.verticalCenter; color: Qt.rgba(1, 1, 1, 0.25) }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.osuBadgeVisible ? root.osuBadgeText
                                  : (root.mediaMode ? root.playStateLabel : root.tr("Idle", "Ожидание"))
                            color: root.osuBadgeVisible && OsuWaveEngine.osuPaused ? "#f59e0b" : "#cbd5e1"
                            font.family: cfg.expandedFontFamily; font.pixelSize: 9; font.weight: Font.Medium
                        }
                    }

                    Item {
                        id: glassCenter
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.top: glassHeader.bottom; anchors.topMargin: 1
                        anchors.bottom: root.mediaMode ? glassTransport.top : glassProgress.top
                        Column {
                            anchors.centerIn: parent
                            width: parent.width - (cfg.compactExpanded ? 24 : 44)
                            spacing: 2
                            Text {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: root.mapMode ? root.mapNameText : root.trackTitle
                                color: "#ffffff"; elide: Text.ElideRight; maximumLineCount: 1
                                font.family: cfg.expandedFontFamily
                                font.pixelSize: root.mapMode ? (cfg.compactExpanded ? 15 : 20) : (cfg.compactExpanded ? 14 : 18)
                                font.weight: Font.Bold
                            }
                            Text {
                                width: parent.width
                                visible: root.mapMode ? root.mapArtistText !== "" : root.trackArtist !== ""
                                horizontalAlignment: Text.AlignHCenter
                                text: root.mapMode ? root.mapArtistText : root.trackArtist
                                color: "#cbd5e1"; elide: Text.ElideRight; maximumLineCount: 1
                                font.family: cfg.expandedFontFamily; font.pixelSize: cfg.compactExpanded ? 9 : 11
                            }
                            Row {
                                visible: root.mapMode && (root.mapDiffText !== "" || root.mapMetaText !== "" || (cfg.muteDiscordOnOsu && OsuWaveEngine.osuDiscordMuted))
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: 7
                                Text {
                                    visible: root.mapDiffText !== ""
                                    text: "★ " + root.mapDiffText
                                    color: cfg.accentColor
                                    font.family: cfg.expandedFontFamily; font.pixelSize: cfg.compactExpanded ? 8 : 9; font.weight: Font.DemiBold
                                    width: Math.min(implicitWidth, cfg.compactExpanded ? 88 : 170); elide: Text.ElideRight
                                }
                                Text {
                                    visible: root.mapMetaText !== ""
                                    text: root.mapMetaText
                                    color: "#e2e8f0"
                                    font.family: cfg.expandedFontFamily; font.pixelSize: cfg.compactExpanded ? 8 : 9; font.weight: Font.Medium
                                }
                                Text {
                                    visible: cfg.muteDiscordOnOsu && OsuWaveEngine.osuDiscordMuted
                                    text: root.tr("DISCORD MUTE", "DISCORD: МЬЮТ")
                                    color: "#a5b4fc"
                                    font.family: cfg.expandedFontFamily; font.pixelSize: cfg.compactExpanded ? 7 : 8; font.weight: Font.Bold; font.letterSpacing: 0.7
                                }
                            }
                            Row {
                                visible: root.osuPPVisible
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: 9
                                Text {
                                    text: "PP " + Number(OsuWaveEngine.osuLivePP).toFixed(cfg.compactExpanded ? 1 : 2)
                                    color: "#ffffff"; font.family: cfg.expandedFontFamily; font.pixelSize: cfg.compactExpanded ? 9 : 10; font.weight: Font.Bold
                                }
                                Text {
                                    visible: OsuWaveEngine.osuLiveFCPP > 0
                                    text: "FC " + Number(OsuWaveEngine.osuLiveFCPP).toFixed(cfg.compactExpanded ? 1 : 2)
                                    color: cfg.accentColor; font.family: cfg.expandedFontFamily; font.pixelSize: cfg.compactExpanded ? 9 : 10; font.weight: Font.DemiBold
                                }
                                Text {
                                    visible: !cfg.compactExpanded && OsuWaveEngine.osuLiveAcc > 0
                                    text: Number(OsuWaveEngine.osuLiveAcc).toFixed(2) + "%"
                                    color: "#e2e8f0"; font.family: cfg.expandedFontFamily; font.pixelSize: 9; font.weight: Font.Medium
                                }
                                Text {
                                    visible: !cfg.compactExpanded && OsuWaveEngine.osuLiveCombo > 0
                                    text: OsuWaveEngine.osuLiveCombo + "x"
                                    color: "#e2e8f0"; font.family: cfg.expandedFontFamily; font.pixelSize: 9; font.weight: Font.Medium
                                }
                            }
                        }
                    }

                    TransportButtons {
                        id: glassTransport
                        visible: root.mediaMode
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: glassProgress.top; anchors.bottomMargin: 1
                        btnSize: cfg.compactExpanded ? 23 : 26
                        playFilled: true; boxed: false; spacing: 8
                    }

                    ScrubProgress {
                        id: glassProgress
                        visible: root.mediaMode && root.curLenSec > 0
                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                        anchors.leftMargin: cfg.compactExpanded ? 14 : 22; anchors.rightMargin: cfg.compactExpanded ? 14 : 22
                        anchors.bottomMargin: cfg.compactExpanded ? 6 : 9
                        height: 17
                        showTimeLabels: cfg.showTimeLabels && !root.mapMode
                        showKnob: false
                        barHeight: 2; fontSize: 9
                    }
                }

            }
    }

}
