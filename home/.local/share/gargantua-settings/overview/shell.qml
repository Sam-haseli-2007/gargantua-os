// gargantua-overview v1: hot-corner overview. Move the pointer into a screen corner (or run `gargantua-overview toggle`)
// to see every workspace, jump between them, move windows by dragging and close windows.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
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
    readonly property string home: Quickshell.env("HOME")

    // ───────── settings (~/.config/gargantua/overview.json, re-read every 2 s) ─────────
    property var cfg: ({})
    function cv(k, d) { return cfg[k] === undefined ? d : cfg[k] }
    FileView {
        id: cfgFile
        path: root.home + "/.config/gargantua/overview.json"
        printErrors: false
        onLoaded: { try { root.cfg = JSON.parse(text()) } catch (e) { root.cfg = ({}) } }
    }
    Timer { interval: 2000; running: true; repeat: true; onTriggered: cfgFile.reload() }
    readonly property string corner: ["tl", "tr", "bl", "br"].indexOf(cv("corner", "tl")) >= 0 ? cv("corner", "tl") : "tl"

    // ───────── state ─────────
    property bool open: false
    property bool wantOpen: false
    property bool dragging: false
    property string monName: ""
    property var mons: []
    property var wsList: []
    property var clients: []
    property int activeWs: 1
    property int shown: 1
    property string lastSig: ""
    property real fade: open ? 1 : 0
    Behavior on fade { NumberAnimation { duration: root.open ? 220 : 140; easing.type: Easing.OutCubic } }

    readonly property var mon: {
        const byName = mons.find(m => m.name === monName)
        return byName || mons.find(m => m.focused) || mons[0] || null
    }
    readonly property real monW: mon ? ((mon.transform % 2 === 1) ? mon.height : mon.width) / (mon.scale || 1) : 1920
    readonly property real monH: mon ? ((mon.transform % 2 === 1) ? mon.width : mon.height) / (mon.scale || 1) : 1080
    readonly property real aspect: monW / Math.max(1, monH)

    // workspaces to show: 1..count, every workspace in use, and one spare after the last used one
    readonly property var wsIds: {
        let maxUsed = activeWs
        for (const c of clients) maxUsed = Math.max(maxUsed, c.workspace.id)
        const n = Math.min(10, Math.max(Math.max(1, Math.min(10, cv("count", 4))), maxUsed + (maxUsed < 10 ? 1 : 0)))
        const out = []
        for (let i = 1; i <= Math.max(n, maxUsed); i++) out.push(i)
        return out
    }
    function winsOf(id) { return clients.filter(c => c.workspace.id === id) }
    function monOfWs(id) {
        const w = wsList.find(x => x.id === id)
        if (w) { const m = mons.find(x => x.id === w.monitorID); if (m) return m }
        return mon
    }

    function iconSrc(cls) {
        if (!cls) return ""
        const e = DesktopEntries.heuristicLookup(cls)
        const nm = e && e.icon ? e.icon : cls
        if (nm === "") return ""
        if (nm.startsWith("/")) return "file://" + nm
        return Quickshell.iconPath(nm, true)
    }
    // live picture of a window (needs hyprland-toplevel-export; the icon stays if it is not available)
    function liveSource(c) {
        if (!cv("previews", true)) return null
        const a = String(c.address).replace(/^0x/, "")
        const t = Hyprland.toplevels.values.find(x => String(x.address).replace(/^0x/, "") === a)
        return t && t.wayland ? t.wayland : null
    }
    function appName(c) {
        const e = DesktopEntries.heuristicLookup(c.class)
        return e && e.name ? e.name : (c.class !== "" ? c.class : c.title)
    }

    // ───────── data from hyprctl ─────────
    Process {
        id: fetch
        command: ["bash", "-c", "printf '{\"c\":'; hyprctl -j clients; printf ',\"w\":'; hyprctl -j workspaces; printf ',\"m\":'; hyprctl -j monitors; printf '}'"]
        stdout: StdioCollector {
            onStreamFinished: {
                let d = null
                try { d = JSON.parse(text) } catch (e) {}
                if (!d) { root.wantOpen = false; return }
                root.ingest(d)
            }
        }
    }
    function ingest(d) {
        const cl = (d.c || []).filter(c => c.mapped !== false && !c.hidden && c.workspace && c.workspace.id > 0)
        const sig = JSON.stringify([cl.map(c => [c.address, c.title, c.workspace.id, c.at, c.size, c.focusHistoryID]), d.w.map(w => w.id), d.m.map(m => [m.name, m.activeWorkspace.id, m.focused])])
        const fm = d.m.find(m => m.focused) || d.m[0]
        if (sig !== lastSig && !dragging) {
            lastSig = sig
            mons = d.m; wsList = d.w; clients = cl
            if (fm) activeWs = fm.activeWorkspace.id
        }
        if (wantOpen) {
            wantOpen = false
            if (monName === "" && fm) monName = fm.name
            shown = activeWs
            open = true
        }
    }
    function refresh() { if (!fetch.running) fetch.running = true }
    Timer { interval: 1200; running: root.open; repeat: true; onTriggered: root.refresh() }

    function show(name) {
        if (open) return
        monName = name || ""
        Hyprland.refreshToplevels()
        wantOpen = true
        lastSig = ""
        refresh()
    }
    function hide() { open = false; wantOpen = false; dragging = false }
    function toggle() { if (open) hide(); else show("") }

    // ───────── actions ─────────
    Process {
        id: act
        property var q: []
        onExited: { if (q.length > 0) { const n = q.shift(); command = n; running = true } else root.refresh() }
    }
    function doAct(args) {
        const cmd = [root.home + "/.local/bin/gargantua-overview-act"].concat(args)
        if (act.running) { act.q.push(cmd); return }
        act.command = cmd; act.running = true
    }
    function goWs(id) { hide(); doAct(["go", String(id)]) }
    function focusWin(c) { hide(); doAct(["focus", c.address, String(c.workspace.id)]) }
    function closeWin(c) {
        clients = clients.filter(x => x.address !== c.address)
        doAct(["close", c.address])
    }
    function moveWin(c, id) {
        if (c.workspace.id === id) return
        clients = clients.map(x => x.address === c.address ? Object.assign({}, x, { workspace: { id: id, name: String(id) } }) : x)
        doAct(["move", c.address, String(id)])
    }

    IpcHandler {
        target: "overview"
        function toggle(): void { root.toggle() }
        function open(): void { if (!root.open) root.show("") }
        function close(): void { root.hide() }
    }

    // ───────── hot corners: a tiny invisible strip in the chosen corner of every screen ─────────
    Timer {
        id: dwell
        property string scr: ""
        interval: Math.max(0, Math.min(1000, root.cv("delay", 150)))
        onTriggered: root.show(scr)
    }
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: hc
            required property var modelData
            screen: modelData
            visible: root.cv("enabled", true) && root.cv("hotCorner", true)
            anchors {
                top: root.corner.charAt(0) === "t"; bottom: root.corner.charAt(0) === "b"
                left: root.corner.charAt(1) === "l"; right: root.corner.charAt(1) === "r"
            }
            implicitWidth: 3; implicitHeight: 3
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "overview-corner"
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                onEntered: { dwell.scr = hc.modelData.name; dwell.restart() }
                onExited: dwell.stop()
            }
        }
    }

    component Label: Text {
        color: root.star
        font.family: root.uiFont
        font.pixelSize: 13
        textFormat: Text.PlainText
        renderType: Text.QtRendering
    }
    component AppIcon: Item {
        id: ai
        property string cls: ""
        property string letter: "?"
        Image {
            id: im
            anchors.fill: parent
            source: root.iconSrc(ai.cls)
            sourceSize: Qt.size(128, 128)
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            visible: status === Image.Ready
        }
        Rectangle {
            anchors.fill: parent; radius: width * 0.25; visible: im.status !== Image.Ready
            color: "#2a2a34"; border.width: 1; border.color: "#3a3a46"
            Label { anchors.centerIn: parent; text: ai.letter; font.pixelSize: ai.height * 0.5; color: root.amberHi }
        }
    }

    // ───────── the overview ─────────
    PanelWindow {
        id: win
        screen: Quickshell.screens.find(s => s.name === root.monName) || Quickshell.screens[0]
        visible: root.open || root.fade > 0.01
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "overview"
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        Item {
            id: stage
            anchors.fill: parent
            focus: root.open
            opacity: root.fade

            Keys.onPressed: event => {
                const k = event.key
                const ids = root.wsIds
                const at = ids.indexOf(root.shown)
                if (k === Qt.Key_Escape) root.hide()
                else if (k === Qt.Key_Left || k === Qt.Key_Up) root.shown = ids[Math.max(0, at - 1)]
                else if (k === Qt.Key_Right || k === Qt.Key_Down || k === Qt.Key_Tab) root.shown = ids[Math.min(ids.length - 1, at + 1)]
                else if (k === Qt.Key_Return || k === Qt.Key_Enter) root.goWs(root.shown)
                else if (k >= Qt.Key_1 && k <= Qt.Key_9) { const i = k - Qt.Key_1; if (i < ids.length) root.goWs(ids[i]) }
                else return
                event.accepted = true
            }

            Rectangle { anchors.fill: parent; color: "#000000"; opacity: 0.74 }
            MouseArea {
                anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: root.hide()
                onWheel: w => {
                    const ids = root.wsIds, at = ids.indexOf(root.shown)
                    root.shown = ids[Math.max(0, Math.min(ids.length - 1, at + (w.angleDelta.y > 0 ? -1 : 1)))]
                }
            }

            // ── workspace strip ──
            Item {
                id: strip
                z: 1
                anchors.top: parent.top; anchors.topMargin: 36
                anchors.horizontalCenter: parent.horizontalCenter
                readonly property real cardH: Math.min(132, (stage.width - 80) / Math.max(1, root.wsIds.length) / root.aspect - 8)
                height: cardH + 30
                width: row.width
                Row {
                    id: row
                    spacing: 14
                    Repeater {
                        model: root.wsIds
                        delegate: Item {
                            id: wc
                            required property int modelData
                            readonly property bool isActive: modelData === root.activeWs
                            readonly property bool isShown: modelData === root.shown
                            readonly property var ws: root.winsOf(modelData)
                            readonly property var m: root.monOfWs(modelData)
                            readonly property real lw: m ? ((m.transform % 2 === 1) ? m.height : m.width) / (m.scale || 1) : root.monW
                            readonly property real lh: m ? ((m.transform % 2 === 1) ? m.width : m.height) / (m.scale || 1) : root.monH
                            width: strip.cardH * root.aspect; height: strip.cardH + 30

                            Rectangle {
                                id: thumb
                                width: parent.width; height: strip.cardH
                                radius: 10
                                color: dz.containsDrag ? "#33f59e0b" : (wc.isShown ? "#2a2a34" : "#1a1a22")
                                border.width: wc.isShown || dz.containsDrag ? 2 : 1
                                border.color: dz.containsDrag ? root.amberHi : (wc.isShown ? root.amber : "#3a3a46")
                                clip: true
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Repeater {
                                    model: wc.ws
                                    delegate: Rectangle {
                                        required property var modelData
                                        x: Math.max(0, (modelData.at[0] - (wc.m ? wc.m.x : 0)) / wc.lw * thumb.width)
                                        y: Math.max(0, (modelData.at[1] - (wc.m ? wc.m.y : 0)) / wc.lh * thumb.height)
                                        width: Math.max(8, Math.min(thumb.width - x, modelData.size[0] / wc.lw * thumb.width))
                                        height: Math.max(8, Math.min(thumb.height - y, modelData.size[1] / wc.lh * thumb.height))
                                        radius: 3; color: "#3a3a48"; border.width: 1
                                        border.color: modelData.focusHistoryID === 0 && wc.isActive ? root.amber : "#55ffffff"
                                        AppIcon {
                                            anchors.centerIn: parent
                                            width: Math.min(24, parent.width - 6, parent.height - 6); height: width
                                            visible: width >= 12
                                            cls: modelData.class; letter: (modelData.class || "?").charAt(0).toUpperCase()
                                        }
                                    }
                                }
                                Label {
                                    visible: wc.ws.length === 0
                                    anchors.centerIn: parent; text: "+"; font.pixelSize: 26; color: "#55ffffff"
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onEntered: root.shown = wc.modelData
                                    onClicked: root.goWs(wc.modelData)
                                }
                                DropArea {
                                    id: dz
                                    anchors.fill: parent
                                    keys: ["gwin"]
                                    onEntered: root.shown = wc.modelData
                                    onDropped: drop => {
                                        drop.accept()
                                        if (drop.source && drop.source.wdata) root.moveWin(drop.source.wdata, wc.modelData)
                                    }
                                }
                            }
                            Row {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.top: thumb.bottom; anchors.topMargin: 6
                                spacing: 6
                                Rectangle { visible: wc.isActive; width: 6; height: 6; radius: 3; color: root.amber; anchors.verticalCenter: parent.verticalCenter }
                                Label { text: String(wc.modelData); color: wc.isShown ? root.amberHi : root.gray; font.weight: wc.isShown ? Font.DemiBold : Font.Normal }
                            }
                        }
                    }
                }
            }

            // ── windows of the workspace you are pointing at ──
            Item {
                id: area
                z: 2
                anchors { top: strip.bottom; topMargin: 24; bottom: hint.top; bottomMargin: 12; left: parent.left; right: parent.right; leftMargin: 70; rightMargin: 70 }
                readonly property var list: root.winsOf(root.shown)
                readonly property int n: list.length
                readonly property int cols: n <= 1 ? 1 : (n <= 4 ? 2 : (n <= 9 ? 3 : 4))
                readonly property int rows: Math.max(1, Math.ceil(n / cols))
                readonly property real gap: 22
                readonly property real cellW: (width - gap * (cols - 1)) / cols
                readonly property real cellH: (height - gap * (rows - 1)) / rows
                readonly property real cardW: Math.min(cellW, cellH * root.aspect, 560)
                readonly property real cardH: cardW / root.aspect

                Label {
                    visible: area.n === 0
                    anchors.centerIn: parent
                    text: "No windows on workspace " + root.shown
                    color: root.gray; font.pixelSize: 17
                }
                Repeater {
                    model: area.list
                    delegate: Item {
                        id: cell
                        required property var modelData
                        required property int index
                        readonly property int col: index % area.cols
                        readonly property int rw: Math.floor(index / area.cols)
                        readonly property int inRow: Math.min(area.cols, area.n - rw * area.cols)
                        width: area.cardW; height: area.cardH
                        x: (area.width - (inRow * area.cardW + (inRow - 1) * area.gap)) / 2 + col * (area.cardW + area.gap)
                        y: (area.height - (area.rows * area.cardH + (area.rows - 1) * area.gap)) / 2 + rw * (area.cardH + area.gap)
                        z: ms.drag.active ? 50 : 0
                        Behavior on x { enabled: !ms.drag.active; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                        Behavior on y { enabled: !ms.drag.active; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                        Rectangle {
                            id: card
                            property var wdata: cell.modelData
                            width: cell.width; height: cell.height
                            radius: 14
                            color: hv.hovered ? "#2a2a36" : "#1d1d26"
                            border.width: hv.hovered ? 2 : 1
                            border.color: hv.hovered ? root.amber : "#3a3a46"
                            scale: ms.drag.active ? 0.72 : (hv.hovered ? 1.02 : 1)
                            opacity: ms.drag.active ? 0.9 : 1
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Drag.active: ms.drag.active
                            Drag.keys: ["gwin"]
                            Drag.source: card
                            Drag.hotSpot.x: width / 2
                            Drag.hotSpot.y: height / 2
                            HoverHandler { id: hv }

                            Row {
                                id: head
                                x: 14; y: 12; height: 26; spacing: 9
                                AppIcon { width: 24; height: 24; cls: cell.modelData.class; letter: (cell.modelData.class || "?").charAt(0).toUpperCase() }
                                Label {
                                    width: card.width - 28 - 36 - 40; anchors.verticalCenter: parent.verticalCenter
                                    text: cell.modelData.title !== "" ? cell.modelData.title : root.appName(cell.modelData)
                                    elide: Text.ElideRight; font.pixelSize: 13
                                }
                            }
                            AppIcon {
                                visible: !sc.hasContent
                                anchors.centerIn: parent; anchors.verticalCenterOffset: 12
                                width: Math.min(card.width, card.height) * 0.38; height: width
                                cls: cell.modelData.class; letter: (cell.modelData.class || "?").charAt(0).toUpperCase()
                            }
                            Item {
                                id: pv
                                x: 10; y: 46; width: card.width - 20; height: card.height - 46 - 34
                                clip: true
                                ScreencopyView {
                                    id: sc
                                    anchors.centerIn: parent
                                    captureSource: root.liveSource(cell.modelData)
                                    live: true
                                    readonly property real k: hasContent && sourceSize.width > 0 ? Math.min(pv.width / sourceSize.width, pv.height / sourceSize.height) : 1
                                    width: hasContent ? sourceSize.width * k : 0
                                    height: hasContent ? sourceSize.height * k : 0
                                }
                            }
                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 12
                                text: root.appName(cell.modelData) + (cell.modelData.floating ? "  ·  floating" : "")
                                color: root.gray; font.pixelSize: 12
                            }
                            MouseArea {
                                id: ms
                                anchors.fill: parent
                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                drag.target: card
                                drag.threshold: 10
                                cursorShape: Qt.PointingHandCursor
                                onPressed: root.dragging = false
                                onReleased: {
                                    if (drag.active) { card.Drag.drop(); root.dragging = false }
                                    card.x = 0; card.y = 0
                                }
                                onClicked: m => { if (m.button === Qt.MiddleButton) root.closeWin(cell.modelData); else root.focusWin(cell.modelData) }
                                onPositionChanged: if (drag.active) root.dragging = true
                            }
                            // close button
                            Rectangle {
                                id: xb
                                visible: hv.hovered && !ms.drag.active
                                anchors { top: parent.top; right: parent.right; topMargin: 9; rightMargin: 9 }
                                width: 28; height: 28; radius: 14
                                color: xms.containsMouse ? "#ef4444" : "#3a3a48"
                                Label { anchors.centerIn: parent; text: "✕"; font.pixelSize: 13; color: "#ffffff" }
                                MouseArea { id: xms; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.closeWin(cell.modelData) }
                            }
                        }
                    }
                }
            }

            Label {
                id: hint
                z: 1
                anchors.bottom: parent.bottom; anchors.bottomMargin: 26
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Click a workspace to go there   ·   drag a window onto one to move it   ·   ✕ or middle-click closes   ·   scroll to change workspace   ·   Esc leaves"
                color: root.gray; font.pixelSize: 12
            }
        }
    }
}
