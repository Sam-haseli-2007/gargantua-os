// gargantua-kbosd v1: popup shown when the keyboard language changes.
// Squares for every layout; the amber highlight slides from the old one to the new one.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root
    readonly property color amber: "#f59e0b"
    readonly property color amberHi: "#fbbf24"
    readonly property color star: "#f3f4f6"
    readonly property string uiFont: {
        const have = Qt.fontFamilies()
        const want = ["Outfit", "Inter", "Lexend", "Cantarell", "Noto Sans", "DejaVu Sans"]
        for (let i = 0; i < want.length; i++) if (have.indexOf(want[i]) >= 0) return want[i]
        return "sans-serif"
    }

    property var labels: ["EN", "FA"]
    property int cur: 0            // where the highlight is drawn
    property int target: 0
    property string pos: "bottom"
    property int ms: 1400
    property bool shown: false
    property real fade: shown ? 1 : 0
    Behavior on fade { NumberAnimation { duration: root.shown ? 90 : 200; easing.type: Easing.OutCubic } }

    Process {
        id: reader
        command: ["cat", Quickshell.env("HOME") + "/.cache/gargantua-kbosd.json"]
        stdout: StdioCollector {
            onStreamFinished: {
                let d = null
                console.log("kbosd: read " + text.length + " bytes")
                try { d = JSON.parse(text) } catch (e) { console.log("kbosd: bad json " + e) }
                if (d) root.display(d)
            }
        }
    }
    function display(d) {
        console.log("kbosd: display " + JSON.stringify(d))
        labels = d.labels
        pos = d.pos; ms = d.ms
        cur = Math.max(0, Math.min(labels.length - 1, d.from))
        target = Math.max(0, Math.min(labels.length - 1, d.to))
        shown = true
        slide.restart()
        hideT.interval = ms
        hideT.restart()
    }
    Timer { id: slide; interval: 40; onTriggered: root.cur = root.target }
    Timer { id: hideT; onTriggered: root.shown = false }

    IpcHandler {
        target: "kbosd"
        function popup(): void { console.log("kbosd: show called"); reader.running = true }
    }

    PanelWindow {
        visible: root.shown || root.fade > 0.01
        onVisibleChanged: console.log("kbosd: window visible=" + visible)
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        mask: Region {}
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "kbosd"

        Item {
            anchors.fill: parent
            opacity: root.fade
            Rectangle { anchors.fill: parent; color: "#000000"; opacity: 0.62 }
            Rectangle {
                id: pill
                readonly property real sq: 120
                width: root.labels.length * sq + (root.labels.length - 1) * 16 + 44
                height: sq + 44
                radius: 44
                anchors.centerIn: parent
                color: "#f0101016"
                border.width: 1; border.color: "#33ffffff"
                scale: 0.94 + 0.06 * root.fade
                Row {
                    x: 22; y: 22; spacing: 16
                    Repeater { model: root.labels; delegate: Rectangle { width: pill.sq; height: pill.sq; radius: 32; color: "#1affffff" } }
                }
                Rectangle {
                    id: hl
                    width: pill.sq; height: pill.sq; radius: 32
                    y: 22
                    x: 22 + root.cur * (pill.sq + 16)
                    color: root.amber
                    Behavior on x { NumberAnimation { duration: 170; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }
                }
                Row {
                    x: 22; y: 22; spacing: 16
                    Repeater {
                        model: root.labels
                        delegate: Item {
                            required property string modelData
                            required property int index
                            width: pill.sq; height: pill.sq
                            Text {
                                anchors.centerIn: parent
                                text: parent.modelData
                                font.family: root.uiFont; font.pixelSize: 46; font.weight: Font.DemiBold
                                renderType: Text.QtRendering
                                color: parent.index === root.target ? "#140d02" : "#9ca3af"
                                Behavior on color { ColorAnimation { duration: 120 } }
                            }
                        }
                    }
                }
            }
        }
    }
}
