import QtQuick

Item {
    id: root

    property string effect: "none"
    property int count: 24
    property int speed: 4
    property color accentColor: "#ff5c93"
    property bool motionEnabled: true

    readonly property bool effectActive: effect === "snow" && visible && width > 0 && height > 0
    readonly property int particleCount: Math.max(4, Math.min(80, Number(count) || 24))
    readonly property real speedFactor: Math.max(0.25, Math.min(4.0, (Number(speed) || 1) / 4.0))

    visible: effect === "snow"
    enabled: false
    clip: true

    Repeater {
        id: particles
        model: root.effectActive ? root.particleCount : 0

        delegate: Item {
            id: particle
            property real nx: Math.random()
            property real ny: Math.random()
            property real phase: Math.random() * Math.PI * 2
            property real size: 1.5 + Math.random() * 2.5
            property real velocity: 0.6 + Math.random() * 0.8
            property real drift: (Math.random() - 0.5) * 0.55

            x: nx * Math.max(1, root.width - width)
            y: ny * Math.max(1, root.height - height)
            width: size
            height: size
            opacity: 0.28 + (1.0 - ny) * 0.52

            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: "#eef6ff"
            }
        }
    }

    // Slow ambient particles do not need the display refresh rate; 30 FPS
    // looks identical for this effect and avoids waking the scene graph on
    // every vsync (especially on 120-144 Hz displays).
    Timer {
        interval: 33
        repeat: true
        running: root.effectActive && root.motionEnabled
        onTriggered: {
            var dt = interval / 1000.0
            var heightSafe = Math.max(1, root.height)
            for (var i = 0; i < particles.count; ++i) {
                var p = particles.itemAt(i)
                if (!p) continue
                p.phase += dt * (1.0 + root.speedFactor)
                p.ny += (0.58 * p.velocity * root.speedFactor * dt) / Math.max(1, heightSafe / 42)
                p.nx += (p.drift * 0.12 + Math.sin(p.phase) * 0.035) * dt
                if (p.ny > 1.08) {
                    p.ny = -0.08 - Math.random() * 0.18
                    p.nx = Math.random()
                    p.phase = Math.random() * Math.PI * 2
                }
                if (p.nx < -0.08) p.nx = 1.05
                if (p.nx > 1.08) p.nx = -0.05
            }
        }
    }
}
