import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pipewire

ShellRoot {
    id: root

    readonly property color space: "#050508"
    readonly property color amber: "#f59e0b"
    readonly property color star: "#f3f4f6"
    readonly property color gray: "#9ca3af"

    property bool open: false      // whole quick menu shown/hidden (Super key)
    property bool big: false       // collapsed icon rail vs full expanded panel
    property bool netOpen: false
    property bool projOpen: false
    property string netPickedSsid: ""
    property bool darkMode: true
    property var projectList: []
    property string projectsDir: Quickshell.env("HOME") + "/Projects"
    property string userName: ""
    readonly property string initial: userName.length > 0 ? userName.charAt(0).toUpperCase() : "?"

    function closeAll() {
        root.open = false; root.big = false; root.netOpen = false
        root.projOpen = false; root.netPickedSsid = ""
    }

    IpcHandler {
        target: "quickmenu"
        function toggle(): void {
            if (root.open) { root.closeAll() }
            else { root.open = true; root.refreshNet(); root.refreshProjects() }
        }
    }

    // ---- network: same verified logic as the island (nmcli) ----
    property bool netBusy: false
    property bool wifiOn: true
    property var netList: []
    function refreshNet() { if (!netBusy) { netBusy = true; netRead.running = true } }
    function netToggle() {
        Quickshell.execDetached(["nmcli", "radio", "wifi", root.wifiOn ? "off" : "on"])
        root.wifiOn = !root.wifiOn; netTick.restart()
    }
    function netConnect(ssid, password) {
        if (password && password.length > 0) Quickshell.execDetached(["nmcli", "device", "wifi", "connect", ssid, "password", password])
        else Quickshell.execDetached(["nmcli", "device", "wifi", "connect", ssid])
        root.netPickedSsid = ""
        netTick.restart()
    }
    Process {
        id: netRead
        command: ["nmcli", "-t", "-f", "ACTIVE,SSID,SIGNAL,SECURITY", "device", "wifi", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.netBusy = false
                const rows = []
                const lines = text.split("\n")
                for (let i = 0; i < lines.length; i++) {
                    const ln = lines[i]
                    if (!ln) continue
                    const parts = ln.split(":")
                    if (parts.length < 4 || parts[1] === "") continue
                    rows.push({ active: parts[0] === "yes", ssid: parts[1], signal: parseInt(parts[2]) || 0, security: parts[3] })
                }
                rows.sort((a, b) => (b.active - a.active) || (b.signal - a.signal))
                root.netList = rows
            }
        }
    }
    Process {
        id: netRadioRead
        command: ["nmcli", "radio", "wifi"]
        stdout: StdioCollector { onStreamFinished: root.wifiOn = text.trim() === "enabled" }
    }
    Timer { id: netTick; interval: 600; onTriggered: { netRadioRead.running = true; root.refreshNet() } }

    // ---- volume: same verified logic as the island (Pipewire) ----
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property real vol: sink && sink.audio ? sink.audio.volume : 0
    readonly property bool muted: sink && sink.audio ? sink.audio.muted : false
    PwObjectTracker { objects: [root.sink] }
    function setVolume(v) { if (sink && sink.audio) sink.audio.volume = Math.max(0, Math.min(1, v)) }

    // ---- projects ----
    function refreshProjects() { projRead.running = true }
    Process {
        id: projRead
        command: ["sh", "-c", "ls -1 \"" + root.projectsDir + "\" 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                const rows = text.split("\n").filter(l => l.length > 0)
                root.projectList = rows
            }
        }
    }
    function openProject(name) {
        const path = root.projectsDir + "/" + name
        root.closeAll()
        Quickshell.execDetached(["sh", "-c", "command -v code >/dev/null 2>&1 && exec code \"" + path + "\" || exec xdg-open \"" + path + "\""])
    }

    // ---- light / dark (GTK/Qt apps, via the desktop color-scheme setting) ----
    function applyTheme() {
        const scheme = root.darkMode ? "prefer-dark" : "default"
        const icons = root.darkMode ? "Papirus-Dark" : "Papirus-Light"
        Quickshell.execDetached(["sh", "-c",
            "gsettings set org.gnome.desktop.interface color-scheme " + scheme + "; " +
            "gsettings set org.gnome.desktop.interface icon-theme " +
            "$(test -d /usr/share/icons/" + icons + " && echo " + icons + " || echo Papirus-Dark)"])
    }
    function toggleTheme() { root.darkMode = !root.darkMode; root.applyTheme() }
    Process {
        id: themeRead
        command: ["gsettings", "get", "org.gnome.desktop.interface", "color-scheme"]
        stdout: StdioCollector { onStreamFinished: root.darkMode = text.indexOf("dark") >= 0 }
    }
    Process {
        id: whoRead
        command: ["whoami"]
        stdout: StdioCollector { onStreamFinished: root.userName = text.trim() }
    }
    Timer { running: true; interval: 200; onTriggered: { themeRead.running = true; whoRead.running = true } }

    // ---- app search -> the existing themed launcher ----
    function openLauncher(query) {
        root.closeAll()
        const args = ["rofi", "-no-config", "-show", "drun", "-modi", "drun",
            "-theme", Quickshell.env("HOME") + "/.config/gargantua/menu.rasi",
            "-show-icons", "-icon-theme", "Papirus-Dark",
            "-drun-display-format", "{name}", "-display-drun", ">",
            "-matching", "fuzzy", "-sort", "-sorting-method", "fzf",
            "-drun-match-fields", "name,generic,keywords",
            "-terminal", "kitty"]
        if (query && query.length > 0) { args.push("-filter"); args.push(query) }
        Quickshell.execDetached(args)
    }

    component Label: Text {
        color: root.star
        font.family: "JetBrains Mono"
        font.pixelSize: 13
    }

    component BlackHole: Item {
        width: 24; height: 20
        Canvas {
            anchors.fill: parent
            onPaint: {
                const c = getContext("2d")
                c.reset()
                c.translate(width / 2, height / 2)
                c.rotate(-0.24)
                function ring(r, w, color) {
                    c.beginPath(); c.arc(0, 0, r, 0, 2 * Math.PI)
                    c.lineWidth = w; c.strokeStyle = color; c.stroke()
                }
                ring(7.4, 2.9, "#55ff8c00")
                ring(6.9, 1.5, "#f59e0b")
                c.beginPath(); c.arc(0, 0, 6, 0, 2 * Math.PI)
                c.fillStyle = "#000000"; c.fill()
                ring(4.8, 0.6, "#99fbbf24")
                function blade(len, thick, color) {
                    c.beginPath(); c.moveTo(-len, 0)
                    c.quadraticCurveTo(0, -thick, len, 0)
                    c.quadraticCurveTo(0, thick * 2.2, -len, 0)
                    c.fillStyle = color; c.fill()
                }
                blade(12, 1.4, "#ff8c00")
                blade(8.6, 0.7, "#fde68a")
            }
        }
    }

    component Chip: Rectangle {
        id: chip
        property string label: ""
        signal clicked()
        width: chipText.implicitWidth + 20; height: 24; radius: 12
        color: chipHover.containsMouse ? "#55f59e0b" : "#22222c"
        Label { id: chipText; anchors.centerIn: parent; text: chip.label; font.pixelSize: 11; textFormat: Text.PlainText }
        MouseArea { id: chipHover; anchors.fill: parent; hoverEnabled: true; onClicked: chip.clicked() }
    }

    component RailIcon: Item {
        id: rail
        property string glyph: ""
        property color tint: root.amber
        signal clicked()
        width: parent ? parent.width : 32; height: 28
        Label { anchors.centerIn: parent; text: rail.glyph; color: rail.tint; font.pixelSize: 16 }
        MouseArea { anchors.fill: parent; onClicked: rail.clicked() }
    }

    // click anywhere outside the open menu to close it
    PanelWindow {
        visible: root.open
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "quickmenu-catcher"
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: root.closeAll() }
    }

    PanelWindow {
        id: panel
        visible: root.open
        anchors { top: true; bottom: true; left: true }
        margins.left: 70
        implicitWidth: 320
        implicitHeight: 1600
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickmenu"

        // clicking the empty margin around the card (but still inside this
        // narrow window) collapses it back down, same as clicking the catcher
        MouseArea { anchors.fill: parent; onClicked: root.big = false }

        Rectangle {
            id: card
            anchors.verticalCenter: parent.verticalCenter
            width: root.big ? 300 : 64
            height: Math.min(parent.height - 40, root.big ? 560 : 360)
            radius: 26
            color: "#e6050508"
            border.width: 1
            border.color: "#66f59e0b"
            clip: true
            Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

            // collapsed: icon-only rail
            Column {
                visible: !root.big
                anchors.top: parent.top; anchors.horizontalCenter: parent.horizontalCenter
                anchors.topMargin: 16
                spacing: 20
                BlackHole {
                    anchors.horizontalCenter: parent.horizontalCenter
                    MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: root.big = true }
                }
                RailIcon {
                    glyph: ""; tint: root.wifiOn ? root.amber : root.gray
                    onClicked: { root.big = true; root.netOpen = true; root.refreshNet() }
                }
                RailIcon {
                    glyph: (root.muted || root.vol <= 0) ? "" : root.vol > 0.5 ? "" : ""
                    onClicked: root.big = true
                }
                RailIcon {
                    glyph: ""
                    onClicked: { root.big = true; root.projOpen = true; root.refreshProjects() }
                }
                RailIcon { glyph: ""; onClicked: root.big = true }
                RailIcon { glyph: root.darkMode ? "" : ""; onClicked: root.toggleTheme() }
            }

            Item {
                visible: !root.big
                anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottomMargin: 14
                width: 32; height: 32
                Rectangle {
                    anchors.fill: parent; radius: 16; color: "#16161e"
                    border.width: 1; border.color: root.amber
                    Label { anchors.centerIn: parent; text: root.initial; color: root.amber; font.bold: true }
                }
                MouseArea { anchors.fill: parent; onClicked: root.big = true }
            }

            // expanded: full panel
            Column {
                id: expandedContent
                visible: root.big
                anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                anchors.margins: 16
                spacing: 12

                Row {
                    width: parent.width; height: 28; spacing: 8
                    BlackHole { anchors.verticalCenter: parent.verticalCenter }
                    Label { anchors.verticalCenter: parent.verticalCenter; text: "Gargantua"; font.bold: true; font.pixelSize: 15 }
                }

                Rectangle {
                    width: parent.width; height: 36; radius: 12; color: "#16161e"
                    TextInput {
                        id: search
                        anchors.fill: parent; anchors.leftMargin: 32; anchors.rightMargin: 10
                        verticalAlignment: TextInput.AlignVCenter
                        color: root.star
                        font.family: "JetBrains Mono"; font.pixelSize: 12
                        clip: true
                        onAccepted: root.openLauncher(text)
                    }
                    Label {
                        anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter
                        text: ""; color: root.gray
                    }
                    Label {
                        visible: search.text.length === 0
                        anchors.left: parent.left; anchors.leftMargin: 32; anchors.verticalCenter: parent.verticalCenter
                        text: "Search apps"; color: root.gray; font.pixelSize: 12
                    }
                    MouseArea { anchors.fill: parent; onClicked: search.forceActiveFocus() }
                }

                Rectangle {
                    width: parent.width
                    height: root.netOpen
                        ? 40 + Math.min(root.netList.length, 4) * 32 + (root.netPickedSsid !== "" ? 40 : 0)
                        : 40
                    radius: 14; color: "#16161e"; clip: true
                    Behavior on height { NumberAnimation { duration: 160 } }
                    Column {
                        width: parent.width
                        Item {
                            width: parent.width; height: 40
                            Label { x: 12; anchors.verticalCenter: parent.verticalCenter; text: ""; color: root.amber }
                            Label { x: 36; anchors.verticalCenter: parent.verticalCenter; text: root.wifiOn ? "Wi-Fi" : "Wi-Fi off" }
                            Chip {
                                anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
                                label: root.wifiOn ? "On" : "Off"
                                onClicked: root.netToggle()
                            }
                            MouseArea {
                                anchors.fill: parent; anchors.rightMargin: 60
                                onClicked: { root.netOpen = !root.netOpen; if (root.netOpen) root.refreshNet() }
                            }
                        }
                        ListView {
                            visible: root.netOpen && root.wifiOn
                            width: parent.width; height: Math.min(root.netList.length, 4) * 32
                            clip: true; interactive: false
                            model: root.netList
                            delegate: Item {
                                required property var modelData
                                width: ListView.view.width; height: 32
                                Label {
                                    x: 14; anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 70; elide: Text.ElideRight
                                    text: (modelData.security !== "--" ? " " : "") + modelData.ssid
                                    color: modelData.active ? root.amber : root.star
                                }
                                Label {
                                    anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                                    color: root.gray; text: modelData.signal + "%"; font.pixelSize: 11
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: {
                                        if (modelData.active) return
                                        if (modelData.security === "--") root.netConnect(modelData.ssid, "")
                                        else root.netPickedSsid = (root.netPickedSsid === modelData.ssid ? "" : modelData.ssid)
                                    }
                                }
                            }
                        }
                        Item {
                            visible: root.netPickedSsid !== ""
                            width: parent.width; height: 40
                            TextInput {
                                id: netPass
                                x: 14; width: parent.width - 100; anchors.verticalCenter: parent.verticalCenter
                                color: root.star; echoMode: TextInput.Password
                                onAccepted: { root.netConnect(root.netPickedSsid, text); text = "" }
                            }
                            Chip {
                                anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
                                label: "Connect"
                                onClicked: { root.netConnect(root.netPickedSsid, netPass.text); netPass.text = "" }
                            }
                        }
                    }
                }

                Rectangle {
                    width: parent.width; height: 40; radius: 14; color: "#16161e"
                    Item {
                        width: 24; height: parent.height; anchors.left: parent.left; anchors.leftMargin: 8
                        Label {
                            anchors.centerIn: parent
                            text: (root.muted || root.vol <= 0) ? "" : root.vol > 0.5 ? "" : ""
                            color: root.amber
                        }
                        MouseArea {
                            anchors.fill: parent; anchors.margins: -6
                            onClicked: if (root.sink && root.sink.audio) root.sink.audio.muted = !root.sink.audio.muted
                        }
                    }
                    Rectangle {
                        x: 36; width: parent.width - 86; height: 8; radius: 4; color: "#22222c"
                        anchors.verticalCenter: parent.verticalCenter
                        Rectangle { height: 8; radius: 4; color: root.amber; width: parent.width * Math.min(1, root.vol) }
                        MouseArea {
                            anchors.fill: parent
                            onPressed: mouse => root.setVolume(mouse.x / width)
                            onPositionChanged: mouse => { if (pressed) root.setVolume(mouse.x / width) }
                        }
                    }
                    Label {
                        anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                        text: Math.round(root.vol * 100) + "%"; font.pixelSize: 11; color: root.gray
                    }
                }

                Rectangle {
                    width: parent.width
                    height: root.projOpen ? 40 + Math.min(root.projectList.length, 5) * 32 : 40
                    radius: 14; color: "#16161e"; clip: true
                    Behavior on height { NumberAnimation { duration: 160 } }
                    Column {
                        width: parent.width
                        Item {
                            width: parent.width; height: 40
                            Label { x: 12; anchors.verticalCenter: parent.verticalCenter; text: ""; color: root.amber }
                            Label { x: 36; anchors.verticalCenter: parent.verticalCenter; text: "Projects" }
                            Label {
                                anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                                text: root.projOpen ? "" : ""; color: root.gray
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: { root.projOpen = !root.projOpen; if (root.projOpen) root.refreshProjects() }
                            }
                        }
                        ListView {
                            visible: root.projOpen
                            width: parent.width; height: Math.min(root.projectList.length, 5) * 32
                            clip: true; interactive: false
                            model: root.projectList
                            delegate: Item {
                                required property var modelData
                                width: ListView.view.width; height: 32
                                Label {
                                    x: 32; anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 44; elide: Text.ElideRight; text: modelData
                                }
                                MouseArea { anchors.fill: parent; onClicked: root.openProject(modelData) }
                            }
                        }
                    }
                }

                Rectangle {
                    width: parent.width; height: 40; radius: 14
                    color: settingsHover.containsMouse ? "#1e1e26" : "#16161e"
                    Label { x: 12; anchors.verticalCenter: parent.verticalCenter; text: ""; color: root.amber }
                    Label { x: 36; anchors.verticalCenter: parent.verticalCenter; text: "Settings" }
                    MouseArea {
                        id: settingsHover
                        anchors.fill: parent; hoverEnabled: true
                        onClicked: { root.closeAll(); Quickshell.execDetached(["sh", "-c", "gnome-control-center"]) }
                    }
                }

                Rectangle {
                    width: parent.width; height: 40; radius: 14; color: "#16161e"
                    Label { x: 12; anchors.verticalCenter: parent.verticalCenter; text: root.darkMode ? "" : ""; color: root.amber }
                    Label { x: 36; anchors.verticalCenter: parent.verticalCenter; text: root.darkMode ? "Dark" : "Light" }
                    Rectangle {
                        anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                        width: 40; height: 22; radius: 11
                        color: root.darkMode ? root.amber : "#3a3a44"
                        Rectangle {
                            y: 2; width: 18; height: 18; radius: 9; color: "#050508"
                            x: root.darkMode ? parent.width - width - 2 : 2
                            Behavior on x { NumberAnimation { duration: 140 } }
                        }
                        MouseArea { anchors.fill: parent; onClicked: root.toggleTheme() }
                    }
                }
            }

            Item {
                visible: root.big
                anchors.bottom: parent.bottom; anchors.left: parent.left
                anchors.bottomMargin: 16; anchors.leftMargin: 16
                width: 200; height: 32
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10
                    Rectangle {
                        width: 32; height: 32; radius: 16; color: "#16161e"
                        border.width: 1; border.color: root.amber
                        Label { anchors.centerIn: parent; text: root.initial; color: root.amber; font.bold: true }
                    }
                    Label { anchors.verticalCenter: parent.verticalCenter; text: root.userName }
                }
            }

            Label {
                visible: root.big
                anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 14
                text: ""; color: root.gray
                MouseArea { anchors.fill: parent; anchors.margins: -8; onClicked: { root.big = false; root.netOpen = false; root.projOpen = false } }
            }
        }
    }
}

