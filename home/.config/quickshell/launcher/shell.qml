//@ pragma IconTheme Papirus-Dark
// gargantua-launcher-v9: full-screen liquid-glass app grid (Super+R)
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root

    readonly property color amber: "#f59e0b"
    readonly property color amberHi: "#fbbf24"
    readonly property color star: "#f3f4f6"
    readonly property color gray: "#a8afbb"
    readonly property string home: Quickshell.env("HOME")
    readonly property string uiFont: {
        const have = Qt.fontFamilies()
        const want = ["Outfit", "Inter", "Lexend", "Cantarell", "Noto Sans", "DejaVu Sans"]
        for (let i = 0; i < want.length; i++) if (have.indexOf(want[i]) >= 0) return want[i]
        return "sans-serif"
    }

    // ───────── state ─────────
    property bool open: false
    property string query: ""
    property int sel: 0
    property int page: 0
    property var usage: ({})
    property string wall: ""
    property int cols: 6
    property int rows: 4
    readonly property int per: cols * rows
    property real fade: open ? 1 : 0
    Behavior on fade { NumberAnimation { duration: root.open ? 340 : 190; easing.type: Easing.OutCubic } }

    // ───────── apps ─────────
    readonly property var allApps: DesktopEntries.applications.values.filter(a => !a.noDisplay)
    function sub(s, q) { let j = 0; for (let i = 0; i < s.length && j < q.length; i++) if (s[i] === q[j]) j++; return j === q.length }
    function score(a, q) {
        const n = a.name.toLowerCase()
        if (n === q) return 100
        if (n.startsWith(q)) return 90
        if (n.indexOf(" " + q) >= 0) return 80
        if (n.indexOf(q) >= 0) return 60
        const meta = ((a.genericName || "") + " " + (a.comment || "") + " " + (a.keywords || []).join(" ")).toLowerCase()
        if (meta.indexOf(q) >= 0) return 40
        if (q.length > 1 && sub(n, q)) return 20
        return 0
    }
    readonly property var list: {
        const q = query.trim().toLowerCase()
        const use = a => usage[a.id] || 0
        if (q === "") return allApps.slice().sort((a, b) => use(b) - use(a) || a.name.localeCompare(b.name))
        const out = []
        for (let i = 0; i < allApps.length; i++) { const s = score(allApps[i], q); if (s > 0) out.push({ a: allApps[i], s: s }) }
        return out.sort((x, y) => y.s - x.s || use(y.a) - use(x.a) || x.a.name.localeCompare(y.a.name)).map(o => o.a)
    }
    readonly property int pages: Math.max(1, Math.ceil(list.length / per))
    onQueryChanged: { sel = 0; page = 0 }
    onSelChanged: page = Math.floor(sel / per)
    onPerChanged: page = Math.floor(sel / per)

    function iconSrc(a) {
        const nm = a && a.icon ? a.icon : ""
        if (nm === "") return ""
        if (nm.startsWith("/")) return "file://" + nm
        return Quickshell.iconPath(nm, true)
    }
    function move(d) { if (list.length > 0) sel = Math.max(0, Math.min(list.length - 1, sel + d)) }
    function goPage(p) {
        p = Math.max(0, Math.min(pages - 1, p))
        if (p === page) return
        page = p; sel = Math.min(list.length - 1, p * per)
    }
    function launch(i) {
        const a = list[i]
        if (!a) return
        const u = Object.assign({}, usage); u[a.id] = (u[a.id] || 0) + 1
        usage = u
        store.setText(JSON.stringify(u))
        open = false
        try {
            if (a.runInTerminal) Quickshell.execDetached(["kitty"].concat(a.command))
            else a.execute()
        } catch (e) { Quickshell.execDetached(a.command) }
    }
    function doOpen() { query = ""; sel = 0; page = 0; open = true }

    FileView {
        id: store
        path: root.home + "/.config/gargantua/launcher-usage.json"
        printErrors: false
        onLoaded: { try { root.usage = JSON.parse(text()) } catch (e) {} }
    }
    // wallpaper: read from hyprpaper's config so the glass blurs your own picture
    FileView {
        path: root.home + "/.config/hypr/hyprpaper.conf"
        printErrors: false
        onLoaded: {
            const m = text().match(/^\s*(?:wallpaper\s*=\s*[^,\n]*,|preload\s*=|path\s*=)\s*(\S[^\n]*?)\s*$/m)
            if (m) root.wall = "file://" + m[1].replace(/^~/, root.home)
        }
    }
    SystemClock { id: clock; precision: SystemClock.Minutes }

    IpcHandler {
        target: "launcher"
        function toggle(): void { if (root.open) root.open = false; else root.doOpen() }
        function open(): void { root.doOpen() }
        function close(): void { root.open = false }
    }

    // ───────── helpers ─────────
    component HiCanvas: Item {
        id: hc
        property real k: 3
        signal draw(var c, real w, real h)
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
                hc.draw(c, hc.width, hc.height)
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
    // frosted card: translucent body, bright rim, soft light from the top
    component Glass: Rectangle {
        id: gl
        property bool lit: false
        radius: 20
        color: lit ? "#26ffffff" : "#16ffffff"
        border.width: 1
        border.color: lit ? "#80f59e0b" : "#33ffffff"
        Behavior on color { ColorAnimation { duration: 140 } }
        Rectangle {
            anchors.fill: parent; anchors.margins: 1; radius: gl.radius - 1
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#2effffff" }
                GradientStop { position: 0.45; color: "#06ffffff" }
                GradientStop { position: 1.0; color: "#10ffffff" }
            }
        }
    }

    // ───────── window ─────────
    PanelWindow {
        id: win
        visible: root.open || root.fade > 0.01
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "launcher"
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        Item {
            id: stage
            anchors.fill: parent
            readonly property int gridTop: 150
            readonly property int gridBottom: 84
            onWidthChanged: fit()
            onHeightChanged: fit()
            function fit() {
                root.cols = Math.max(4, Math.min(8, Math.floor((width - 160) / 168)))
                root.rows = Math.max(2, Math.min(5, Math.floor((height - gridTop - gridBottom) / 150)))
            }
            Component.onCompleted: fit()

            // backdrop: blurred wallpaper (or plain dark) + tint
            Rectangle { anchors.fill: parent; color: "#0a0a12"; opacity: 0.92 * root.fade }
            Loader {
                anchors.fill: parent
                source: root.wall !== "" ? "Blur.qml" : ""
                opacity: root.fade
                onLoaded: item.source = Qt.binding(() => root.wall)
            }
            Rectangle {
                anchors.fill: parent; opacity: root.fade
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "#6606060c" }
                    GradientStop { position: 0.5; color: "#3306060c" }
                    GradientStop { position: 1.0; color: "#80000000" }
                }
            }

            MouseArea { anchors.fill: parent; onClicked: root.open = false }

            // ── clock ──
            Glass {
                x: 56; y: 40 - 14 * (1 - root.fade)
                width: 214; height: 84; radius: 24
                opacity: root.fade
                Label { x: 20; y: 8; text: Qt.formatDateTime(clock.date, "HH:mm"); font.pixelSize: 40; font.weight: Font.Light }
                Label { x: 22; y: 58; text: Qt.formatDateTime(clock.date, "dddd, d MMMM"); color: root.gray; font.pixelSize: 12 }
                Rectangle { x: 168; y: 20; width: 26; height: 3; radius: 2; color: root.amber; opacity: 0.9 }
            }
            // ── brand mark ──
            HiCanvas {
                x: parent.width - 56 - width; y: 58 - 14 * (1 - root.fade)
                width: 52; height: 40
                opacity: root.fade
                onDraw: (c, w, h) => {
                    c.translate(w / 2, h / 2); c.rotate(-0.24)
                    function ring(r, lw, col) { c.beginPath(); c.arc(0, 0, r, 0, 2 * Math.PI); c.lineWidth = lw; c.strokeStyle = col; c.stroke() }
                    ring(15.5, 6, "#55ff8c00"); ring(14.4, 3.2, "#f59e0b")
                    c.beginPath(); c.arc(0, 0, 12.6, 0, 2 * Math.PI); c.fillStyle = "#000"; c.fill()
                    ring(10, 1.2, "#99fbbf24")
                    function blade(len, th, col) { c.beginPath(); c.moveTo(-len, 0); c.quadraticCurveTo(0, -th, len, 0); c.quadraticCurveTo(0, th * 2.2, -len, 0); c.fillStyle = col; c.fill() }
                    blade(25, 2.9, "#ff8c00"); blade(18, 1.4, "#fde68a")
                }
            }

            // ── search ──
            Glass {
                id: bar
                anchors.horizontalCenter: parent.horizontalCenter
                y: 48 - 22 * (1 - root.fade)
                width: Math.min(560, parent.width - 560); height: 54; radius: 27
                lit: input.activeFocus
                opacity: root.fade
                scale: 0.94 + 0.06 * root.fade
                MouseArea { anchors.fill: parent; onClicked: input.forceActiveFocus() }
                HiCanvas {
                    x: 20; anchors.verticalCenter: parent.verticalCenter; width: 20; height: 20
                    onDraw: (c, w, h) => {
                        c.lineWidth = 2; c.lineCap = "round"; c.strokeStyle = "#f59e0b"
                        c.beginPath(); c.arc(8.5, 8.5, 6, 0, 2 * Math.PI); c.stroke()
                        c.beginPath(); c.moveTo(13, 13); c.lineTo(18, 18); c.stroke()
                    }
                }
                TextInput {
                    id: input
                    x: 54; width: parent.width - 54 - 52; height: parent.height
                    verticalAlignment: TextInput.AlignVCenter
                    color: root.star; font.family: root.uiFont; font.pixelSize: 17
                    selectByMouse: true; clip: true
                    focus: root.open
                    text: root.query
                    onTextChanged: if (text !== root.query) root.query = text
                    Connections { target: root; function onOpenChanged() { if (root.open) { input.text = ""; input.forceActiveFocus() } } }
                    Keys.onPressed: event => {
                        const k = event.key
                        if (k === Qt.Key_Escape) { if (root.query !== "") { input.text = ""; root.query = "" } else root.open = false }
                        else if (k === Qt.Key_Return || k === Qt.Key_Enter) root.launch(root.sel)
                        else if (k === Qt.Key_Left) root.move(-1)
                        else if (k === Qt.Key_Right || (k === Qt.Key_Tab && !(event.modifiers & Qt.ShiftModifier))) root.move(1)
                        else if (k === Qt.Key_Backtab) root.move(-1)
                        else if (k === Qt.Key_Down) root.move(root.cols)
                        else if (k === Qt.Key_Up) root.move(-root.cols)
                        else if (k === Qt.Key_PageDown) root.goPage(root.page + 1)
                        else if (k === Qt.Key_PageUp) root.goPage(root.page - 1)
                        else return
                        event.accepted = true
                    }
                    Label { x: 0; anchors.verticalCenter: parent.verticalCenter; text: "Search apps"; color: "#7d8594"; font.pixelSize: 17; visible: input.text === "" }
                }
                HiCanvas {
                    visible: root.query !== ""
                    x: parent.width - 40; anchors.verticalCenter: parent.verticalCenter; width: 18; height: 18
                    onDraw: (c, w, h) => {
                        c.lineWidth = 1.8; c.lineCap = "round"; c.strokeStyle = "#a8afbb"
                        c.beginPath(); c.moveTo(4, 4); c.lineTo(14, 14); c.moveTo(14, 4); c.lineTo(4, 14); c.stroke()
                    }
                    MouseArea { anchors.fill: parent; anchors.margins: -8; onClicked: { input.text = ""; root.query = ""; input.forceActiveFocus() } }
                }
            }

            // ── pages of apps ──
            Item {
                id: pager
                x: 0; y: stage.gridTop; width: parent.width; height: parent.height - stage.gridTop - stage.gridBottom
                clip: true
                Row {
                    x: -root.page * pager.width
                    Behavior on x { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
                    Repeater {
                        model: root.pages
                        Item {
                            id: pg
                            required property int index
                            width: pager.width; height: pager.height
                            opacity: Math.max(0.25, 1 - Math.abs(pg.index - root.page) * 0.75)
                            Behavior on opacity { NumberAnimation { duration: 300 } }
                            Repeater {
                                model: root.list.slice(pg.index * root.per, (pg.index + 1) * root.per)
                                Item {
                                    id: cell
                                    required property var modelData
                                    required property int index
                                    readonly property int gi: pg.index * root.per + index
                                    readonly property int col: index % root.cols
                                    readonly property int row: Math.floor(index / root.cols)
                                    readonly property bool here: gi === root.sel
                                    readonly property real p: Math.max(0, Math.min(1, root.fade * 1.9 - Math.hypot(col - (root.cols - 1) / 2, row - (root.rows - 1) / 2) * 0.16))
                                    readonly property real cw: Math.min(168, (pager.width - 120) / root.cols)
                                    readonly property real ch: Math.min(150, pager.height / root.rows)
                                    width: cw; height: ch
                                    x: (pager.width - cw * root.cols) / 2 + col * cw
                                    y: (pager.height - ch * root.rows) / 2 + row * ch
                                    opacity: p
                                    scale: 0.8 + 0.2 * p
                                    Item {
                                        id: face
                                        anchors.centerIn: parent
                                        width: parent.width; height: parent.height
                                        scale: cell.here ? 1.1 : 1
                                        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 2 } }
                                        Rectangle {
                                            anchors.horizontalCenter: parent.horizontalCenter; y: 10 - 6
                                            width: 96; height: 96; radius: 30
                                            color: "#33f59e0b"; opacity: cell.here ? 1 : 0
                                            Behavior on opacity { NumberAnimation { duration: 200 } }
                                        }
                                        Glass {
                                            id: tile
                                            anchors.horizontalCenter: parent.horizontalCenter; y: 14
                                            width: 84; height: 84; radius: 24
                                            lit: cell.here
                                            Label { anchors.centerIn: parent; visible: pic.status !== Image.Ready; text: cell.modelData.name.charAt(0).toUpperCase(); font.pixelSize: 30; font.bold: true; color: root.amber }
                                            Image {
                                                id: pic
                                                anchors.centerIn: parent; width: 54; height: 54
                                                source: root.iconSrc(cell.modelData)
                                                sourceSize: Qt.size(128, 128)
                                                fillMode: Image.PreserveAspectFit
                                                smooth: true; mipmap: true; asynchronous: true
                                            }
                                        }
                                        Label {
                                            anchors.horizontalCenter: parent.horizontalCenter; y: 106
                                            width: cell.cw - 14; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                                            text: cell.modelData.name; font.pixelSize: 12
                                            font.weight: cell.here ? Font.DemiBold : Font.Normal
                                            color: cell.here ? root.amberHi : root.star
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onPositionChanged: root.sel = cell.gi
                                        onClicked: root.launch(cell.gi)
                                    }
                                }
                            }
                        }
                    }
                }
                Label {
                    anchors.centerIn: parent; visible: root.list.length === 0
                    text: "No apps match “" + root.query + "”"; color: root.gray; font.pixelSize: 16
                }
            }

            // ── page dots ──
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height - 56
                spacing: 8; visible: root.pages > 1
                opacity: root.fade
                Repeater {
                    model: root.pages
                    Rectangle {
                        required property int index
                        width: index === root.page ? 24 : 8; height: 8; radius: 4
                        color: index === root.page ? root.amber : "#59ffffff"
                        Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                        MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: root.goPage(index) }
                    }
                }
            }

            // two-finger swipe / scroll wheel turns the page. Sits on top, passes clicks through,
            // and counts one page per gesture (touchpad momentum is ignored until it goes quiet).
            MouseArea {
                anchors.fill: parent
                z: 100
                acceptedButtons: Qt.NoButton
                property real acc: 0
                property bool used: false
                Timer { id: quiet; interval: 200; onTriggered: { parent.acc = 0; parent.used = false } }
                onWheel: wheel => {
                    quiet.restart()
                    if (used) return
                    const px = wheel.pixelDelta, an = wheel.angleDelta
                    const x = px.x !== 0 ? px.x : an.x * 0.6
                    const y = px.y !== 0 ? px.y : an.y * 0.6
                    acc += Math.abs(x) > Math.abs(y) ? x : y
                    if (acc <= -60) { used = true; root.goPage(root.page + 1) }
                    else if (acc >= 60) { used = true; root.goPage(root.page - 1) }
                }
            }
        }
    }
}
