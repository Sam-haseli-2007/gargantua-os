import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root

    readonly property color space: "#f5050508"
    readonly property color cardBg: "#12121a"
    readonly property color cardHover: "#22f59e0b"
    readonly property color amber: "#f59e0b"
    readonly property color star: "#f3f4f6"
    readonly property color gray: "#9ca3af"

    property bool open: false
    property string selectedCat: "All"
    property string query: ""
    property string copiedCmd: ""
    property var allSnippets: []
    property var filteredSnippets: []

    readonly property var categories: ["All", "Packages", "Git", "System", "Gargantua"]

    function filterList() {
        const q = root.query.trim().toLowerCase()
        const out = []
        for (let i = 0; i < root.allSnippets.length; i++) {
            const item = root.allSnippets[i]
            if (root.selectedCat !== "All" && item.cat !== root.selectedCat) continue
            if (q !== "") {
                const hay = (item.title + " " + item.desc + " " + item.cmd + " " + item.cat).toLowerCase()
                if (hay.indexOf(q) < 0) continue
            }
            out.push(item)
        }
        root.filteredSnippets = out
    }

    function copyCommand(cmd) {
        Quickshell.execDetached(["sh", "-c", "printf '%s' "$1" | wl-copy 2>/dev/null || printf '%s' "$1" | xclip -selection clipboard 2>/dev/null", "sh", cmd])
        root.copiedCmd = cmd
        copiedTimer.restart()
    }

    function openHub() {
        loadProc.running = true
        root.open = true
        focusTimer.restart()
    }

    function closeHub() {
        root.open = false
        root.query = ""
        root.copiedCmd = ""
    }

    Process {
        id: loadProc
        running: true
        command: ["cat", Quickshell.env("HOME") + "/.config/quickshell/cheatsheet/snippets.json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.allSnippets = JSON.parse(text)
                    root.filterList()
                } catch (e) {}
            }
        }
    }

    Timer { id: copiedTimer; interval: 1800; onTriggered: root.copiedCmd = "" }
    Timer { id: focusTimer; interval: 60; onTriggered: searchInput.forceActiveFocus() }

    IpcHandler {
        target: "cheatsheet"
        function toggle(): void {
            if (root.open) root.closeHub()
            else root.openHub()
        }
        function show(): void { root.openHub() }
        function hide(): void { root.closeHub() }
    }

    // Full-screen overlay: clicking anywhere outside the central box closes the panel
    PanelWindow {
        id: win
        visible: root.open
        anchors { top: true; bottom: true; left: true; right: true }
        color: "#66000000"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "gargantua-cheatsheet"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        // Backdrop click handler -> closes when clicking outside the panel
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onClicked: root.closeHub()
        }

        // Main floating modal box
        Rectangle {
            id: modal
            anchors.centerIn: parent
            width: Math.min(parent.width - 60, 740)
            height: Math.min(parent.height - 90, 560)
            radius: 22
            color: root.space
            border.width: 1.2
            border.color: root.amber
            clip: true

            scale: root.open ? 1.0 : 0.94
            opacity: root.open ? 1.0 : 0.0
            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 140 } }

            // Absorb clicks inside the modal so they don't trigger backdrop close
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onClicked: mouse => { mouse.accepted = true }
            }

            Column {
                anchors.fill: parent
                anchors.margins: 20
                spacing: 12

                // Header
                Item {
                    width: parent.width
                    height: 30

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10
                        Text {
                            text: ""
                            color: root.amber
                            font.family: "JetBrains Mono"
                            font.pixelSize: 16
                        }
                        Text {
                            text: "Gargantua Command Hub"
                            color: root.star
                            font.family: "JetBrains Mono"
                            font.pixelSize: 15
                            font.bold: true
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10

                        Rectangle {
                            visible: root.copiedCmd !== ""
                            height: 24
                            width: copiedLbl.implicitWidth + 18
                            radius: 12
                            color: "#3322c55e"
                            border.width: 1
                            border.color: "#22c55e"
                            Text {
                                id: copiedLbl
                                anchors.centerIn: parent
                                text: " Copied!"
                                color: "#22c55e"
                                font.family: "JetBrains Mono"
                                font.pixelSize: 11
                                font.bold: true
                            }
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Super+Shift+F2 • Esc"
                            color: root.gray
                            font.family: "JetBrains Mono"
                            font.pixelSize: 11
                        }
                    }
                }

                // Search input
                Rectangle {
                    width: parent.width
                    height: 40
                    radius: 12
                    color: root.cardBg
                    border.width: 1
                    border.color: searchInput.activeFocus ? root.amber : "#262633"

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 10

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: ""
                            color: root.amber
                            font.family: "JetBrains Mono"
                            font.pixelSize: 13
                        }

                        TextInput {
                            id: searchInput
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 30
                            color: root.star
                            font.family: "JetBrains Mono"
                            font.pixelSize: 13
                            selectByMouse: true
                            onTextChanged: {
                                root.query = text
                                root.filterList()
                            }
                            Keys.onEscapePressed: root.closeHub()
                            Keys.onReturnPressed: {
                                if (root.filteredSnippets.length > 0)
                                    root.copyCommand(root.filteredSnippets[0].cmd)
                            }

                            Text {
                                visible: searchInput.text === ""
                                text: "Search commands (e.g. deb, tar, git, port, fprintd)..."
                                color: root.gray
                                font.family: "JetBrains Mono"
                                font.pixelSize: 12
                            }
                        }
                    }
                }

                // Category tabs
                Row {
                    spacing: 8
                    Repeater {
                        model: root.categories
                        Rectangle {
                            required property string modelData
                            height: 28
                            width: catTxt.implicitWidth + 22
                            radius: 14
                            color: root.selectedCat === modelData ? root.amber : (catMouse.containsMouse ? "#262633" : root.cardBg)

                            Text {
                                id: catTxt
                                anchors.centerIn: parent
                                text: modelData
                                color: root.selectedCat === modelData ? "#050508" : root.star
                                font.family: "JetBrains Mono"
                                font.pixelSize: 12
                                font.bold: root.selectedCat === modelData
                            }
                            MouseArea {
                                id: catMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.selectedCat = modelData
                                    root.filterList()
                                }
                            }
                        }
                    }
                }

                // Snippets list
                ListView {
                    width: parent.width
                    height: parent.height - 132
                    spacing: 8
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: root.filteredSnippets

                    delegate: Rectangle {
                        required property var modelData
                        width: ListView.view.width
                        height: 66
                        radius: 14
                        color: itemMouse.containsMouse ? root.cardHover : root.cardBg
                        border.width: 1
                        border.color: itemMouse.containsMouse ? root.amber : "#1f1f2b"

                        Column {
                            anchors.left: parent.left
                            anchors.leftMargin: 14
                            anchors.right: copyBadge.left
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4

                            Row {
                                spacing: 8
                                Rectangle {
                                    height: 18
                                    width: badgeCat.implicitWidth + 12
                                    radius: 6
                                    color: "#26f59e0b"
                                    Text {
                                        id: badgeCat
                                        anchors.centerIn: parent
                                        text: modelData.cat
                                        color: root.amber
                                        font.family: "JetBrains Mono"
                                        font.pixelSize: 10
                                    }
                                }
                                Text {
                                    text: modelData.title
                                    color: root.star
                                    font.family: "JetBrains Mono"
                                    font.pixelSize: 12
                                    font.bold: true
                                    elide: Text.ElideRight
                                }
                                Text {
                                    visible: modelData.desc !== ""
                                    text: "— " + modelData.desc
                                    color: root.gray
                                    font.family: "JetBrains Mono"
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }
                            }

                            Text {
                                width: parent.width
                                text: "$ " + modelData.cmd
                                color: "#fde68a"
                                font.family: "JetBrains Mono"
                                font.pixelSize: 12
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            id: copyBadge
                            anchors.right: parent.right
                            anchors.rightMargin: 14
                            anchors.verticalCenter: parent.verticalCenter
                            width: 68
                            height: 28
                            radius: 9
                            color: root.copiedCmd === modelData.cmd ? "#22c55e" : "#22222c"

                            Text {
                                anchors.centerIn: parent
                                text: root.copiedCmd === modelData.cmd ? "Copied" : "Copy"
                                color: root.copiedCmd === modelData.cmd ? "#050508" : root.star
                                font.family: "JetBrains Mono"
                                font.pixelSize: 11
                                font.bold: true
                            }
                        }

                        MouseArea {
                            id: itemMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.copyCommand(modelData.cmd)
                        }
                    }
                }
            }
        }
    }
}
