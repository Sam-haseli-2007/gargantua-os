#!/usr/bin/env python3
"""Teach the Gargantua island to read ~/.config/gargantua/island.json (live, no restart).
Usage: gs-island-patch.py <shell.qml>      Idempotent. Original kept as shell.qml.before-config.
Exit: 0 patched/already patched, 2 shape not recognised (file untouched)."""
import sys, shutil, os
p = sys.argv[1]
s = open(p).read()
MARK = "// gargantua-island-config"
if MARK in s:
    print("already patched"); sys.exit(0)

def sub(old, new):
    global s
    if s.count(old) != 1:
        print("anchor not found exactly once: " + old[:60]); sys.exit(2)
    s = s.replace(old, new)

sub("    property bool ready: false\n", '''    property bool ready: false
    %s
    property var cfg: ({})
    function cv(k, d) { return cfg[k] === undefined ? d : cfg[k] }
    function animMs(d) { return Math.round(d * cv("anim", 1)) }
    FileView {
        id: cfgFile
        path: Quickshell.env("HOME") + "/.config/gargantua/island.json"
        printErrors: false
        onLoaded: { try { root.cfg = JSON.parse(text()) } catch (e) { root.cfg = ({}) } }
    }
    Timer { interval: 2000; running: true; repeat: true; onTriggered: cfgFile.reload() }
''' % MARK)
sub("        margins.top: 8\n", '        margins.top: root.cv("topMargin", 8)\n')
sub("        visible: !root.fullscreen || root.expanded ||",
    '        visible: root.cv("enabled", true) && ((!root.fullscreen || !root.cv("hideFullscreen", true)) || root.expanded ||')
sub("root.micOn || root.camOn\n        color: \"transparent\"\n        exclusionMode: ExclusionMode.Ignore\n        WlrLayershell.layer: WlrLayer.Overlay",
    "root.micOn || root.camOn)\n        color: \"transparent\"\n        exclusionMode: ExclusionMode.Ignore\n        WlrLayershell.layer: WlrLayer.Overlay")
sub("            border.width: 1\n            border.color: root.expanded || root.popup",
    '            border.width: root.cv("border", true) ? 1 : 0\n            border.color: root.expanded || root.popup')
sub("Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }\n            Behavior on height { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }\n            Behavior on radius { NumberAnimation { duration: 240 } }",
    "Behavior on width { NumberAnimation { duration: root.animMs(240); easing.type: Easing.OutCubic } }\n            Behavior on height { NumberAnimation { duration: root.animMs(240); easing.type: Easing.OutCubic } }\n            Behavior on radius { NumberAnimation { duration: root.animMs(240) } }")
sub('Label { text: Qt.formatDateTime(clock.date, "HH:mm"); color: root.amber;',
    'Label { visible: root.cv("showClock", true); text: Qt.formatDateTime(clock.date, root.cv("clock24", true) ? "HH:mm" : "h:mm AP"); color: root.amber;')
sub('Label { text: "•"; color: root.gray; anchors.verticalCenter: parent.verticalCenter }',
    'Label { visible: root.cv("showClock", true) && root.cv("showBattery", true); text: "•"; color: root.gray; anchors.verticalCenter: parent.verticalCenter }')
sub('Glyph { anchors.verticalCenter: parent.verticalCenter; name: root.unplugged ? "battery" : "bolt"; size: 14 }',
    'Glyph { visible: root.cv("showBattery", true); anchors.verticalCenter: parent.verticalCenter; name: root.unplugged ? "battery" : "bolt"; size: 14 }')
sub('Label { anchors.verticalCenter: parent.verticalCenter; text: root.pct + "%"; font.pixelSize: 13 }',
    'Label { visible: root.cv("showBattery", true); anchors.verticalCenter: parent.verticalCenter; text: root.pct + "%"; font.pixelSize: 13 }')
sub("readonly property bool here: root.page === index\n                            width: 40; height: 36",
    'readonly property bool here: root.page === index\n                            visible: root.cv("hiddenPages", []).indexOf(index) < 0\n                            width: 40; height: 36')
sub('run(["kitty", "sh", "-c", "f=$HOME/.config/hypr/hyprland.lua;',
    'run(["sh", "-c", "command -v gargantua-settings >/dev/null && exec gargantua-settings"]); if (false) run(["kitty", "sh", "-c", "f=$HOME/.config/hypr/hyprland.lua;')
if not os.path.exists(p + ".before-config"):
    shutil.copy2(p, p + ".before-config")
open(p, "w").write(s)
print("patched")
