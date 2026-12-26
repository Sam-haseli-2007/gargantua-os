// gargantua-wheel-v8: app switcher wheel (Alt+Tab, but a wheel)
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root

    readonly property color amber: "#f59e0b"
    readonly property color amberHi: "#fbbf24"
    readonly property color star: "#f3f4f6"
    readonly property color gray: "#9ca3af"
    readonly property string uiFont: {
        const have = Qt.fontFamilies()
        const want = ["Outfit", "Inter", "Lexend", "Cantarell", "Noto Sans", "DejaVu Sans"]
        for (let i = 0; i < want.length; i++) if (have.indexOf(want[i]) >= 0) return want[i]
        return "sans-serif"
    }

    // ───────── state ─────────
    property bool open: false
    property var known: []          // stable slice order = order windows were first seen
    property var wins: []
    property var mru: []            // most recently used first
    property int sel: 0
    property bool moved: false
    readonly property int n: wins.length
    readonly property var current: n > 0 && sel < n ? wins[sel] : null
    readonly property var active: ToplevelManager.activeToplevel
    property real fade: open ? 1 : 0
    property real pop: open ? 1 : 0
    Behavior on fade { NumberAnimation { duration: root.open ? 260 : 160; easing.type: Easing.OutCubic } }
    Behavior on pop { NumberAnimation { duration: root.open ? 420 : 160; easing.type: root.open ? Easing.OutBack : Easing.InCubic; easing.overshoot: 1.5 } }

    onActiveChanged: touch(active)
    function touch(t) {
        if (!t) return
        mru = [t].concat(mru.filter(x => x !== t)).slice(0, 40)
    }
    function refresh() {
        const live = ToplevelManager.toplevels.values.filter(t => t.appId !== "" || t.title !== "")
        const keep = known.filter(t => live.indexOf(t) >= 0)
        known = keep.concat(live.filter(t => keep.indexOf(t) < 0))
        wins = known.slice(0, 12)
        mru = mru.filter(t => live.indexOf(t) >= 0)
    }
    function openWheel(dir) {
        refresh()
        if (n > 0) {
            const cur = wins.indexOf(active)
            if (dir >= 0) {
                const prev = mru.find(t => t !== active && wins.indexOf(t) >= 0)
                sel = prev ? wins.indexOf(prev) : (cur + 1) % n
            } else {
                sel = cur < 0 ? n - 1 : (cur - 1 + n) % n
            }
        } else sel = 0
        moved = false
        open = true
    }
    function step(d) {
        if (!open) { openWheel(d); return }
        if (n > 0) sel = (sel + d + n) % n
    }
    // bring the chosen window to the workspace you are on (falls back to a normal jump)
    Process {
        id: pull
        property var target: null
        onExited: code => { if (code !== 0 && target) target.activate(); target = null }
    }
    function commit() {
        if (!open) return
        const t = current
        open = false
        if (!t) return
        if (pull.running) return
        pull.target = t
        pull.command = [Quickshell.env("HOME") + "/.local/bin/gargantua-wheel-pull", t.appId, t.title]
        pull.running = true
    }
    function cancel() { open = false }

    function iconSrc(t) {
        if (!t) return ""
        const e = DesktopEntries.heuristicLookup(t.appId)
        const nm = e && e.icon ? e.icon : t.appId
        if (nm === "") return ""
        if (nm.startsWith("/")) return "file://" + nm
        return Quickshell.iconPath(nm, true)
    }
    function appName(t) {
        if (!t) return ""
        const e = DesktopEntries.heuristicLookup(t.appId)
        return e && e.name ? e.name : (t.appId !== "" ? t.appId : t.title)
    }

    IpcHandler {
        target: "wheel"
        function next(): void { root.step(1) }
        function prev(): void { root.step(-1) }
        function toggle(): void { if (root.open) root.commit(); else root.openWheel(1) }
        function close(): void { root.cancel() }
    }

    // ───────── drawing helper: rendered at 3x and scaled down, so edges stay crisp ─────────
    component HiCanvas: Item {
        id: hc
        property real k: 3
        signal draw(var c, real w, real h, real k)
        function requestPaint() { cv.requestPaint() }
        Canvas {
            id: cv
            width: Math.max(1, hc.width * hc.k); height: Math.max(1, hc.height * hc.k)
            scale: 1 / hc.k
            transformOrigin: Item.TopLeft
            smooth: true
            renderTarget: Canvas.FramebufferObject
            onPaint: {
                const c = getContext("2d")
                c.reset()
                c.scale(hc.k, hc.k)
                hc.draw(c, hc.width, hc.height, hc.k)
            }
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
        }
    }
    component Label: Text {
        color: root.star
        font.family: root.uiFont
        font.pixelSize: 12
        textFormat: Text.PlainText
        renderType: Text.QtRendering
    }

    // ───────── the window ─────────
    PanelWindow {
        id: win
        visible: root.open || root.fade > 0.01
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "wheel"
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        Item {
            id: stage
            anchors.fill: parent
            focus: root.open

            Keys.onPressed: event => {
                const k = event.key
                if (k === Qt.Key_Tab) root.step((event.modifiers & Qt.ShiftModifier) ? -1 : 1)
                else if (k === Qt.Key_Backtab || k === Qt.Key_Left || k === Qt.Key_Up) root.step(-1)
                else if (k === Qt.Key_Right || k === Qt.Key_Down) root.step(1)
                else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) root.commit()
                else if (k === Qt.Key_Escape) root.cancel()
                else if (k >= Qt.Key_1 && k <= Qt.Key_9) {
                    const i = k - Qt.Key_1
                    if (i >= root.n) return
                    root.sel = i; root.commit()
                }
                else return
                event.accepted = true
            }
            // letting go of Alt / Ctrl / Super picks the highlighted app
            Keys.onReleased: event => {
                if (event.isAutoRepeat) return
                const k = event.key
                if (k === Qt.Key_Alt || k === Qt.Key_AltGr || k === Qt.Key_Control || k === Qt.Key_Meta
                    || k === Qt.Key_Super_L || k === Qt.Key_Super_R) { root.commit(); event.accepted = true }
            }

            Rectangle { anchors.fill: parent; color: "#000000"; opacity: 0.58 * root.fade }

            MouseArea {
                id: ms
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                property real lastX: -1
                property real lastY: -1
                Connections { target: root; function onOpenChanged() { ms.lastX = -1 } }
                function dist(mx, my) { const p = mapToItem(wheel, mx, my); return Math.hypot(p.x - 280, p.y - 280) }
                onPositionChanged: m => {
                    if (!root.moved) {
                        if (lastX < 0) { lastX = m.x; lastY = m.y; return }
                        if (Math.hypot(m.x - lastX, m.y - lastY) < 8) return
                        root.moved = true
                    }
                    const p = mapToItem(wheel, m.x, m.y)
                    const dx = p.x - 280, dy = p.y - 280, d = Math.hypot(dx, dy)
                    if (d > 134 && d < 300 && root.n > 0) {
                        const span = 2 * Math.PI / root.n
                        let a = Math.atan2(dx, -dy)
                        if (a < 0) a += 2 * Math.PI
                        root.sel = Math.round(a / span) % root.n
                    }
                }
                onClicked: m => {
                    if (m.button === Qt.RightButton || dist(m.x, m.y) > 310) root.cancel()
                    else root.commit()
                }
            }

            Item {
                id: wheel
                width: 560; height: 560
                anchors.centerIn: parent
                opacity: root.fade
                scale: 0.8 + 0.2 * root.pop

                // ring body, separators and the centre disc
                HiCanvas {
                    id: ringC
                    anchors.fill: parent
                    property int count: root.n
                    onCountChanged: requestPaint()
                    onDraw: (c, w, h, k) => {
                        const cx = w / 2, cy = h / 2, R = 250, r = 134, N = Math.max(1, count)
                        const g = c.createLinearGradient(0, 0, 0, h)
                        g.addColorStop(0, "#f2181820"); g.addColorStop(1, "#f20a0a10")
                        for (let i = 12; i >= 1; i--) {
                            c.beginPath(); c.arc(cx, cy + 6, R + i * 2.6, 0, 2 * Math.PI)
                            c.lineWidth = 3; c.strokeStyle = Qt.rgba(0, 0, 0, 0.06 * (1 - i / 13)); c.stroke()
                        }
                        c.beginPath(); c.arc(cx, cy, R, 0, 2 * Math.PI, false)
                        c.moveTo(cx + r, cy); c.arc(cx, cy, r, 0, 2 * Math.PI, true)
                        c.fillStyle = g; c.fill()
                        c.lineWidth = 1
                        c.strokeStyle = "#2effffff"
                        c.beginPath(); c.arc(cx, cy, R, 0, 2 * Math.PI); c.stroke()
                        c.strokeStyle = "#1affffff"
                        c.beginPath(); c.arc(cx, cy, r, 0, 2 * Math.PI); c.stroke()
                        if (N > 1) {
                            c.strokeStyle = "#1cffffff"
                            for (let i = 0; i < N; i++) {
                                const a = -Math.PI / 2 + (i + 0.5) * 2 * Math.PI / N
                                c.beginPath()
                                c.moveTo(cx + (r + 10) * Math.cos(a), cy + (r + 10) * Math.sin(a))
                                c.lineTo(cx + (R - 10) * Math.cos(a), cy + (R - 10) * Math.sin(a))
                                c.stroke()
                            }
                        }
                        c.beginPath(); c.arc(cx, cy, r - 10, 0, 2 * Math.PI)
                        c.fillStyle = "#f2050508"; c.fill()
                        c.strokeStyle = "#40f59e0b"; c.stroke()
                    }
                }

                // highlighted slice: drawn once at the top, then simply rotated into place
                HiCanvas {
                    id: wedgeC
                    anchors.fill: parent
                    visible: root.n > 0
                    property int count: root.n
                    onCountChanged: requestPaint()
                    rotation: root.n > 0 ? root.sel * 360 / root.n : 0
                    Behavior on rotation {
                        enabled: root.fade > 0.9
                        RotationAnimation { duration: 280; easing.type: Easing.OutCubic; direction: RotationAnimation.Shortest }
                    }
                    onDraw: (c, w, h, k) => {
                        const cx = w / 2, cy = h / 2, R = 250, r = 134, N = Math.max(1, count)
                        const span = 2 * Math.PI / N, gap = N === 1 ? 0 : 0.016
                        const a0 = N === 1 ? 0 : -Math.PI / 2 - span / 2 + gap
                        const a1 = N === 1 ? 2 * Math.PI : -Math.PI / 2 + span / 2 - gap
                        const g = c.createLinearGradient(0, cy - R, 0, cy - r)
                        g.addColorStop(0, "#66f59e0b"); g.addColorStop(1, "#1af59e0b")
                        c.beginPath(); c.arc(cx, cy, R - 5, a0, a1, false)
                        if (N === 1) c.moveTo(cx + r + 5, cy)
                        c.arc(cx, cy, r + 5, a1, a0, true)
                        c.closePath()
                        c.fillStyle = g; c.fill()
                        c.lineWidth = 1.2; c.strokeStyle = "#a6f59e0b"; c.stroke()
                        const e0 = a0 + (N === 1 ? 0 : 0.03), e1 = a1 - (N === 1 ? 0 : 0.03)
                        c.lineCap = "round"
                        for (let j = 6; j >= 1; j--) {
                            c.lineWidth = 3.2 + j * 3.2; c.strokeStyle = Qt.rgba(0.96, 0.62, 0.04, 0.05)
                            c.beginPath(); c.arc(cx, cy, R - 2, e0, e1, false); c.stroke()
                        }
                        c.lineWidth = 3.2; c.strokeStyle = "#fbbf24"
                        c.beginPath(); c.arc(cx, cy, R - 2, e0, e1, false); c.stroke()
                    }
                }

                // app icons
                Repeater {
                    model: root.wins
                    Item {
                        id: slot
                        required property var modelData
                        required property int index
                        readonly property real a: -Math.PI / 2 + index * 2 * Math.PI / Math.max(1, root.n)
                        readonly property bool here: index === root.sel
                        readonly property real p: Math.max(0, Math.min(1, root.fade * 1.7 - index * 0.07))
                        width: 84; height: 84
                        x: 280 + 192 * Math.cos(a) - width / 2
                        y: 280 + 192 * Math.sin(a) - height / 2
                        opacity: p
                        scale: 0.55 + 0.45 * p
                        Item {
                            id: face
                            anchors.centerIn: parent
                            width: parent.width; height: parent.height
                            scale: slot.here ? 1.22 : 1
                            Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutBack; easing.overshoot: 2.2 } }
                            Rectangle {
                                anchors.centerIn: parent; anchors.verticalCenterOffset: -6
                                width: 70; height: 70; radius: 35
                                color: "#26f59e0b"
                                opacity: slot.here ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 200 } }
                            }
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter; y: 12
                                width: 48; height: 48; radius: 14; color: "#22222c"
                                visible: pic.status !== Image.Ready
                                Label { anchors.centerIn: parent; text: root.appName(slot.modelData).charAt(0).toUpperCase(); color: root.amber; font.pixelSize: 22; font.bold: true }
                            }
                            Image {
                                id: pic
                                anchors.horizontalCenter: parent.horizontalCenter; y: 8
                                width: 56; height: 56
                                source: root.iconSrc(slot.modelData)
                                sourceSize: Qt.size(128, 128)
                                fillMode: Image.PreserveAspectFit
                                smooth: true; mipmap: true; asynchronous: true
                            }
                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter; y: 66
                                visible: slot.index < 9
                                text: slot.index + 1
                                font.pixelSize: 10
                                color: slot.here ? root.amberHi : root.gray
                            }
                        }
                    }
                }

                // centre: name, live preview, window title
                Column {
                    id: mid
                    anchors.centerIn: parent
                    spacing: 7
                    visible: root.n > 0
                    opacity: 1
                    Connections { target: root; function onSelChanged() { swap.restart() } }
                    NumberAnimation { id: swap; target: mid; property: "opacity"; from: 0.15; to: 1; duration: 200; easing.type: Easing.OutCubic }
                    Label { width: 190; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: root.appName(root.current); font.pixelSize: 16; font.weight: Font.Bold }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 176; height: 104; radius: 10; color: "#0b0b10"; clip: true
                        border.width: 1; border.color: "#26ffffff"
                        Image {
                            anchors.centerIn: parent; width: 48; height: 48
                            source: root.iconSrc(root.current); sourceSize: Qt.size(96, 96)
                            smooth: true; mipmap: true; opacity: 0.7
                            visible: !shot.hasContent
                        }
                        ScreencopyView {
                            id: shot
                            anchors.fill: parent
                            captureSource: root.open ? root.current : null
                            live: false
                            onCaptureSourceChanged: if (captureSource) captureFrame()
                        }
                    }
                    Label { width: 190; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: root.current ? root.current.title : ""; color: root.gray; font.pixelSize: 11 }
                }
                Column {
                    anchors.centerIn: parent; spacing: 6
                    visible: root.n === 0
                    Label { anchors.horizontalCenter: parent.horizontalCenter; text: "No open apps"; font.pixelSize: 15; font.bold: true }
                    Label { anchors.horizontalCenter: parent.horizontalCenter; text: "Nothing to switch to"; color: root.gray }
                }
            }

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: wheel.bottom; anchors.topMargin: 6
                opacity: 0.8 * root.fade
                color: root.gray; font.pixelSize: 11; font.letterSpacing: 0.5
                text: "Tab · next      Shift+Tab · back      1-9 · jump      release to switch      Esc · cancel"
            }
        }
    }
}
