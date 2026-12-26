import QtQuick 2.15

Rectangle {
    id: root
    width: 1920
    height: 1080
    color: "#050508"
    property real s: height / 1080
    property int session: sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : 0

    property bool useFinger: true
    property string fingerPhase: "waiting"   // waiting, retry, match, nomatch
    property int fingerAttempts: 0
    property bool manualSubmit: false
    property string powerStatus: ""
    property bool isCharging: powerStatus.indexOf("⚡") !== -1

    function refreshPower() {
        var xhr = new XMLHttpRequest()
        xhr.open("GET", "file:///var/lib/gargantua/power-status.txt?t=" + Date.now(), false)
        try {
            xhr.send()
            if (xhr.status === 0 || xhr.status === 200) {
                root.powerStatus = (xhr.responseText || "").trim()
            }
        } catch (e) {}
    }

    function login() { sddm.login(user.text, pass.text, root.session) }
    function submitPassword() { root.manualSubmit = true; root.login() }
    function switchToPassword() {
        retryTimer.stop()
        root.useFinger = false
        pass.forceActiveFocus()
    }
    function tryFinger() {
        root.fingerPhase = "waiting"
        sddm.login(user.text, "", root.session)
    }

    Image { anchors.fill: parent; source: "background.png"; fillMode: Image.PreserveAspectCrop }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#cc050508" }
            GradientStop { position: 0.55; color: "#88050508" }
            GradientStop { position: 1.0; color: "#d9050508" }
        }
    }

    Column {
        x: 150 * s
        anchors.verticalCenter: parent.verticalCenter
        width: 410 * s
        spacing: 16 * s

        Text {
            id: clock
            color: "#f59e0b"
            font.pixelSize: 94 * s
            font.family: "JetBrains Mono"
            function tick() { text = Qt.formatTime(new Date(), "HH:mm") }
            Component.onCompleted: tick()
            Timer { interval: 1000; running: true; repeat: true; onTriggered: clock.tick() }
        }

        Text {
            text: "G A R G A N T U A"
            color: "#9ca3af"
            font.pixelSize: 16 * s
            font.family: "JetBrains Mono"
        }

        Item { width: 1; height: 14 * s }

        Rectangle {
            width: parent.width; height: 54 * s; radius: 14 * s
            color: "#e6050508"
            border.width: 1; border.color: user.activeFocus ? "#f59e0b" : "#3a2c14"
            TextInput {
                id: user
                anchors.fill: parent; anchors.margins: 14 * s
                verticalAlignment: TextInput.AlignVCenter
                color: "#f3f4f6"; font.pixelSize: 20 * s; clip: true
                text: userModel.lastUser
                KeyNavigation.tab: pass
                onAccepted: pass.forceActiveFocus()
            }
        }

        Rectangle {
            width: parent.width; height: 54 * s; radius: 14 * s
            visible: !root.useFinger
            color: "#e6050508"
            border.width: 1; border.color: pass.activeFocus ? "#f59e0b" : "#3a2c14"
            Text {
                x: 14 * s; anchors.verticalCenter: parent.verticalCenter
                visible: pass.text === ""
                text: "Password"; color: "#6b7280"; font.pixelSize: 20 * s
            }
            TextInput {
                id: pass
                anchors.fill: parent; anchors.margins: 14 * s
                verticalAlignment: TextInput.AlignVCenter
                color: "#f3f4f6"; font.pixelSize: 20 * s; clip: true
                echoMode: TextInput.Password
                KeyNavigation.tab: user
                onAccepted: root.submitPassword()
            }
        }
        Rectangle {
            width: parent.width; height: 54 * s; radius: 14 * s
            visible: !root.useFinger
            color: enterArea.pressed ? "#ff8c00" : "#f59e0b"
            Text { anchors.centerIn: parent; text: "Enter"; color: "#050508"; font.pixelSize: 20 * s; font.bold: true }
            MouseArea { id: enterArea; anchors.fill: parent; onClicked: root.submitPassword() }
        }

        Rectangle {
            width: parent.width; height: 54 * s * 2 + 16 * s; radius: 14 * s
            visible: root.useFinger
            color: "#eb050508"
            border.width: 1
            border.color: root.fingerPhase === "match" ? "#22c55e"
                        : (root.fingerPhase === "nomatch" || root.fingerPhase === "retry") ? "#ef4444"
                        : "#6b4c16"

            Column {
                anchors.centerIn: parent
                spacing: 9 * s

                Item {
                    id: ringBox
                    width: 56 * s; height: 56 * s
                    anchors.horizontalCenter: parent.horizontalCenter
                    SequentialAnimation on opacity {
                        running: root.fingerPhase === "waiting" || root.fingerPhase === "retry"
                        loops: Animation.Infinite
                        onRunningChanged: if (!running) ringBox.opacity = 1.0
                        NumberAnimation { from: 1.0; to: 0.45; duration: 950; easing.type: Easing.InOutQuad }
                        NumberAnimation { from: 0.45; to: 1.0; duration: 950; easing.type: Easing.InOutQuad }
                    }
                    Canvas {
                        id: ring
                        anchors.fill: parent
                        onPaint: {
                            var c = getContext("2d")
                            c.reset()
                            c.translate(width / 2, height / 2)

                            c.beginPath()
                            c.arc(0, 0, 25 * root.s, 0, 2 * Math.PI)
                            c.strokeStyle = root.fingerPhase === "match" ? "#22c55e"
                                          : (root.fingerPhase === "nomatch" || root.fingerPhase === "retry") ? "#ef4444"
                                          : "#4a3512"
                            c.lineWidth = 1.4 * root.s
                            c.stroke()

                            if (root.fingerPhase === "match") {
                                c.beginPath(); c.arc(0, 0, 20 * root.s, 0, 2 * Math.PI)
                                c.fillStyle = "#22c55e"; c.fill()
                                c.strokeStyle = "#050508"; c.lineWidth = 3.2 * root.s
                                c.beginPath()
                                c.moveTo(-8.5 * root.s, 0.5 * root.s)
                                c.lineTo(-2 * root.s, 7.5 * root.s)
                                c.lineTo(9.5 * root.s, -8 * root.s)
                                c.stroke()
                            } else if (root.fingerPhase === "nomatch") {
                                c.beginPath(); c.arc(0, 0, 20 * root.s, 0, 2 * Math.PI)
                                c.fillStyle = "#ef4444"; c.fill()
                                c.strokeStyle = "#050508"; c.lineWidth = 3.2 * root.s
                                c.beginPath()
                                c.moveTo(-7 * root.s, -7 * root.s); c.lineTo(7 * root.s, 7 * root.s)
                                c.moveTo(7 * root.s, -7 * root.s); c.lineTo(-7 * root.s, 7 * root.s)
                                c.stroke()
                            } else {
                                c.lineCap = "round"
                                c.strokeStyle = root.fingerPhase === "retry" ? "#ef4444" : "#f59e0b"
                                var radii = [6, 10.5, 15, 19.5]
                                for (var i = 0; i < radii.length; i++) {
                                    var r = radii[i] * root.s
                                    var spread = 0.52 + i * 0.06
                                    c.lineWidth = 2.2 * root.s
                                    c.globalAlpha = 0.96 - i * 0.1
                                    c.beginPath()
                                    c.arc(0, 2 * root.s, r, Math.PI * (0.5 + spread), Math.PI * (2.5 - spread), false)
                                    c.stroke()
                                }
                                c.globalAlpha = 1.0
                                c.beginPath()
                                c.moveTo(0, -5 * root.s); c.lineTo(0, 10 * root.s)
                                c.lineWidth = 2.2 * root.s
                                c.stroke()
                            }
                        }
                    }
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    font.pixelSize: 16 * s; font.family: "JetBrains Mono"
                    color: (root.fingerPhase === "nomatch" || root.fingerPhase === "retry") ? "#ef4444"
                         : root.fingerPhase === "match" ? "#22c55e" : "#f3f4f6"
                    text: root.fingerPhase === "match" ? "Verified"
                        : root.fingerPhase === "nomatch" ? "Not recognized"
                        : root.fingerPhase === "retry" ? "Try again"
                        : "Touch the sensor"
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    color: "#9ca3af"; font.pixelSize: 13 * s
                    text: "or use your password"
                    MouseArea { anchors.fill: parent; anchors.margins: -8 * s; onClicked: root.switchToPassword() }
                }
            }
            Connections { target: root; function onFingerPhaseChanged() { ring.requestPaint() } }
        }

        Text { id: message; color: "#ef4444"; font.pixelSize: 17 * s; text: " " }
    }

    Row {
        x: 150 * s
        anchors.bottom: parent.bottom; anchors.bottomMargin: 50 * s
        spacing: 40 * s
        Item {
            width: 320 * s; height: 24 * s
            Repeater {
                model: sessionModel
                delegate: Text {
                    visible: index === root.session
                    text: "Session:  " + model.name + "  ▸"
                    color: "#9ca3af"; font.pixelSize: 17 * s
                }
            }
            MouseArea { anchors.fill: parent; onClicked: root.session = (root.session + 1) % sessionModel.rowCount() }
        }
        Text {
            text: "Restart"; color: "#9ca3af"; font.pixelSize: 17 * s
            MouseArea { anchors.fill: parent; onClicked: sddm.reboot() }
        }
        Text {
            text: "Shut down"; color: "#9ca3af"; font.pixelSize: 17 * s
            MouseArea { anchors.fill: parent; onClicked: sddm.powerOff() }
        }
    }

    // Bottom-right charging & full-charge ETA badge with a smooth pulse animation
    Column {
        visible: root.powerStatus !== ""
        anchors.right: parent.right
        anchors.rightMargin: 150 * s
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 46 * s
        spacing: 6 * s

        Text {
            id: powerLabel
            anchors.right: parent.right
            text: root.powerStatus
            color: root.isCharging ? "#fbbf24" : "#9ca3af"
            font.pixelSize: 16 * s
            font.family: "JetBrains Mono"

            SequentialAnimation on opacity {
                running: root.isCharging
                loops: Animation.Infinite
                onRunningChanged: if (!running) powerLabel.opacity = 1.0
                NumberAnimation { from: 1.0; to: 0.45; duration: 1100; easing.type: Easing.InOutQuad }
                NumberAnimation { from: 0.45; to: 1.0; duration: 1100; easing.type: Easing.InOutQuad }
            }
        }

        Rectangle {
            id: chargeGlowBar
            anchors.right: parent.right
            visible: root.isCharging
            width: 110 * s
            height: 2 * s
            radius: 1 * s
            color: "#f59e0b"

            SequentialAnimation on scale {
                running: root.isCharging
                loops: Animation.Infinite
                onRunningChanged: if (!running) chargeGlowBar.scale = 1.0
                NumberAnimation { from: 0.55; to: 1.0; duration: 1100; easing.type: Easing.InOutQuad }
                NumberAnimation { from: 1.0; to: 0.55; duration: 1100; easing.type: Easing.InOutQuad }
            }
        }
    }

    Timer {
        interval: 15000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refreshPower()
    }

    Timer {
        id: retryTimer
        property bool toPassword: false
        onTriggered: toPassword ? root.switchToPassword() : root.tryFinger()
    }

    Connections {
        target: sddm
        function onLoginSucceeded() { root.fingerPhase = "match" }
        function onLoginFailed() {
            if (root.manualSubmit) {
                root.manualSubmit = false
                message.text = "Wrong password"; pass.text = ""; pass.forceActiveFocus()
                return
            }
            if (!root.useFinger) return
            root.fingerAttempts += 1
            if (root.fingerAttempts >= 3) {
                root.fingerPhase = "nomatch"
                retryTimer.toPassword = true
                retryTimer.interval = 900
            } else {
                root.fingerPhase = "retry"
                retryTimer.toPassword = false
                retryTimer.interval = 500
            }
            retryTimer.restart()
        }
    }

    Component.onCompleted: {
        root.refreshPower()
        if (user.text !== "") { root.tryFinger() }
        else { root.useFinger = false; user.forceActiveFocus() }
    }
}
