// gargantua-island-v11
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Services.Mpris
import Quickshell.Services.Notifications

ShellRoot {
    id: root

    // ───────── theme ─────────
    readonly property color space: "#f5050508"
    readonly property color amber: "#f59e0b"
    readonly property color amberHi: "#fbbf24"
    readonly property color star: "#f3f4f6"
    readonly property color gray: "#9ca3af"
    readonly property color dim: "#6b7280"
    readonly property color card: "#101016"
    readonly property color card2: "#1b1b24"
    readonly property color line: "#14ffffff"
    readonly property color camColor: "#22c55e"
    readonly property color micColor: "#ff8c00"
    readonly property color danger: "#ef4444"
    readonly property string uiFont: {
        const have = Qt.fontFamilies()
        const want = ["Outfit", "Inter", "Lexend", "Cantarell", "Noto Sans", "DejaVu Sans"]
        for (let i = 0; i < want.length; i++) if (have.indexOf(want[i]) >= 0) return want[i]
        return "sans-serif"
    }
    readonly property string dir: Quickshell.env("HOME") + "/.config/quickshell/island"

    // ───────── state ─────────
    property bool expanded: false
    property int page: 0            // 0 home, 1 music, 2 system, 3 network, 4 notifications, 5 tools
    property bool ready: false
    // gargantua-island-config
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
    property string activity: ""
    property int bright: 0
    property string fingerState: ""

    function openPage(p) { activity = ""; page = p; expanded = true }
    function run(cmd) { expanded = false; Quickshell.execDetached(cmd) }
    function sh(script) { Quickshell.execDetached(["sh", "-c", script]) }

    // ───────── keyboard layout ─────────
    property string kbLayout: ""
    function cycleKb() { Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", "next"]); kbTick.restart() }
    Process {
        id: kbRead
        running: true
        command: ["hyprctl", "-j", "devices"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const list = JSON.parse(text).keyboards || []
                    const kb = list.find(k => k.main) || list[0]
                    if (kb) root.kbLayout = (kb.active_keymap || "").slice(0, 2).toUpperCase()
                } catch (e) {}
            }
        }
    }
    Timer { id: kbTick; interval: 300; onTriggered: kbRead.running = true }
    Timer { running: true; interval: 4000; repeat: true; onTriggered: kbRead.running = true }

    // ───────── audio ─────────
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource
    readonly property real vol: sink && sink.audio ? sink.audio.volume : 0
    readonly property bool muted: sink && sink.audio ? sink.audio.muted : false
    readonly property real micVol: source && source.audio ? source.audio.volume : 0
    readonly property bool micMuted: source && source.audio ? source.audio.muted : false
    PwObjectTracker { objects: [root.sink, root.source].filter(o => o) }
    onVolChanged: show("volume")
    onMutedChanged: show("volume")
    function setVolume(v) { if (sink && sink.audio) sink.audio.volume = Math.max(0, Math.min(1, v)) }
    function setMicVolume(v) { if (source && source.audio) source.audio.volume = Math.max(0, Math.min(1, v)) }
    function toggleMute() { if (sink && sink.audio) sink.audio.muted = !sink.audio.muted }
    function toggleMic() { if (source && source.audio) source.audio.muted = !source.audio.muted }
    function nextOutput() {
        sh("cur=$(pactl get-default-sink); list=$(pactl list short sinks | cut -f2); " +
           "next=$(printf '%s\\n' \"$list\" | awk -v c=\"$cur\" 'f{print;exit} $0==c{f=1}'); " +
           "[ -n \"$next\" ] || next=$(printf '%s\\n' \"$list\" | head -n1); pactl set-default-sink \"$next\"")
    }
    function setBright(v) {
        const p = Math.max(1, Math.min(100, Math.round(v * 100)))
        bright = p
        Quickshell.execDetached(["brightnessctl", "-q", "set", p + "%"])
    }

    // ───────── battery ─────────
    readonly property var bat: UPower.displayDevice
    readonly property real rawPct: bat ? bat.percentage : 0
    readonly property int pct: Math.round(rawPct <= 1 ? rawPct * 100 : rawPct)
    readonly property bool unplugged: UPower.onBattery
    onUnpluggedChanged: show("power")

    // ───────── media ─────────
    readonly property var player: {
        const list = Mpris.players.values
        for (let i = 0; i < list.length; i++) if (list[i].isPlaying) return list[i]
        return list.length > 0 ? list[0] : null
    }
    readonly property bool playing: player !== null && player.isPlaying
    readonly property string track: player && player.trackTitle ? player.trackTitle : ""
    readonly property string art: player && player.trackArtUrl ? player.trackArtUrl : ""
    readonly property string artist: player && player.trackArtist ? player.trackArtist : ""
    readonly property string album: player && player.trackAlbum ? player.trackAlbum : ""
    readonly property real len: player && player.lengthSupported ? player.length : 0
    property real pos: 0
    onTrackChanged: { pos = 0; if (track !== "") show("media") }
    function mmss(s) {
        s = Math.max(0, Math.floor(s))
        return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0")
    }
    function seek(f) {
        if (player && player.canSeek && len > 0) { player.position = Math.max(0, Math.min(1, f)) * len; pos = Math.max(0, Math.min(1, f)) * len }
    }
    Timer {
        running: root.expanded && root.player !== null && root.page <= 1
        interval: 1000; repeat: true; triggeredOnStart: true
        onTriggered: { root.player.positionChanged(); root.pos = root.player.position }
    }

    // ───────── system monitor (only while the island is open) ─────────
    property int cpu: 0
    property int gpu: -1
    property real memUsed: 0
    property real memTotal: 1
    property real rxRate: 0
    property real txRate: 0
    property var cpuHist: []
    property var memHist: []
    property var rxHist: []
    property var txHist: []
    readonly property int memPct: Math.round(100 * memUsed / memTotal)
    property int threads: 0
    property var procs: []
    function pushed(a, v) { const b = a.slice(-59); b.push(v); return b }
    function rate(b) {
        if (b >= 1048576) return (b / 1048576).toFixed(1) + " MB/s"
        if (b >= 1024) return (b / 1024).toFixed(b >= 102400 ? 0 : 1) + " KB/s"
        return Math.round(b) + " B/s"
    }
    function size(kb) { return kb >= 1048576 ? (kb / 1048576).toFixed(1) + " GB" : Math.round(kb / 1024) + " MB" }
    Process {
        running: root.expanded && (root.page === 0 || root.page === 2 || root.page === 3)
        command: ["bash", root.dir + "/stats.sh"]
        stdout: SplitParser {
            onRead: data => {
                const f = data.split(" ").map(Number)
                if (f.length < 6) return
                root.cpu = f[0]; root.memUsed = f[1]; root.memTotal = Math.max(1, f[2])
                root.rxRate = f[3]; root.txRate = f[4]; root.gpu = f[5]
                root.cpuHist = root.pushed(root.cpuHist, f[0])
                root.memHist = root.pushed(root.memHist, root.memPct)
                root.rxHist = root.pushed(root.rxHist, f[3])
                root.txHist = root.pushed(root.txHist, f[4])
            }
        }
    }
    Process {
        running: true
        command: ["nproc"]
        stdout: StdioCollector { onStreamFinished: root.threads = parseInt(text) || 0 }
    }
    Process {
        id: topRead
        command: ["sh", "-c", "LC_ALL=C exec top -b -n 2 -d 1 -w 512 -e k"]
        stdout: StdioCollector {
            onStreamFinished: {
                const blocks = text.split(/\n\s*PID\s+USER[^\n]*\n/)
                const rows = blocks[blocks.length - 1].split("\n")
                const by = {}
                for (let i = 0; i < rows.length; i++) {
                    const f = rows[i].trim().split(/\s+/)
                    if (f.length < 12) continue
                    const name = f.slice(11).join(" ")
                    if (name === "top") continue
                    if (!by[name]) by[name] = { name: name, cpu: 0, mem: 0 }
                    by[name].cpu += parseFloat(f[8]) || 0
                    by[name].mem += parseFloat(f[5]) || 0
                }
                const n = Math.max(1, root.threads)
                root.procs = Object.values(by).sort((a, b) => (b.cpu - a.cpu) || (b.mem - a.mem)).slice(0, 6)
                    .map(p => ({ name: p.name, cpu: Math.round(p.cpu / n), mem: p.mem }))
            }
        }
    }
    Timer {
        running: root.expanded && root.page === 2
        interval: 3000; repeat: true; triggeredOnStart: true
        onTriggered: topRead.running = true
    }

    // ───────── network ─────────
    property bool wifiOn: false
    property var netInfo: ({})
    property var netList: []
    property var netSaved: []
    property string netPickedSsid: ""
    property string netMessage: ""
    property bool netListOpen: false
    property string publicIp: ""
    property real latency: -1
    property real jitter: -1
    readonly property bool online: (netInfo.ip || "") !== ""
    readonly property string netName: netInfo.ssid || ""
    readonly property int netSignal: parseInt(netInfo.signal) || 0

    Process {
        id: netRead
        running: true
        command: ["bash", root.dir + "/net.sh"]
        stdout: StdioCollector {
            onStreamFinished: {
                const o = {}
                text.split("\n").forEach(l => { const i = l.indexOf("="); if (i > 0) o[l.slice(0, i)] = l.slice(i + 1) })
                if (o.ip !== root.netInfo.ip || o.vpn !== root.netInfo.vpn) root.publicIp = ""
                root.netInfo = o
            }
        }
    }
    Process {
        id: radioRead
        running: true
        command: ["nmcli", "radio", "wifi"]
        stdout: StdioCollector { onStreamFinished: root.wifiOn = text.trim() === "enabled" }
    }
    function splitNm(s) { return s.split(/(?<!\\):/).map(p => p.replace(/\\(.)/g, "$1")) }
    Process {
        id: wifiList
        command: ["nmcli", "-t", "-f", "ACTIVE,SIGNAL,SECURITY,SSID", "device", "wifi", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const best = {}
                text.split("\n").forEach(l => {
                    const p = root.splitNm(l)
                    if (p.length < 4 || p[3] === "") return
                    const row = { active: p[0] === "yes", signal: parseInt(p[1]) || 0, secure: p[2] !== "" && p[2] !== "--", ssid: p[3] }
                    const old = best[row.ssid]
                    if (!old || row.active || (!old.active && row.signal > old.signal)) best[row.ssid] = row
                })
                root.netList = Object.values(best).sort((a, b) => (b.active - a.active) || (b.signal - a.signal))
            }
        }
    }
    Process {
        id: savedRead
        command: ["nmcli", "-t", "-f", "NAME", "connection", "show"]
        stdout: StdioCollector { onStreamFinished: root.netSaved = text.split("\n").map(l => root.splitNm(l)[0]).filter(s => s) }
    }
    Process {
        id: connectRun
        onExited: code => {
            root.netMessage = code === 0 ? "Connected" : "Could not connect"
            netTick.restart()
        }
    }
    function refreshNet() { netRead.running = true; radioRead.running = true; if (expanded && page === 3) { wifiList.running = true; savedRead.running = true } }
    function netToggle() { Quickshell.execDetached(["nmcli", "radio", "wifi", wifiOn ? "off" : "on"]); wifiOn = !wifiOn; netTick.restart() }
    function netConnect(ssid, password) {
        netMessage = "Connecting…"
        netPickedSsid = ""
        connectRun.command = password ? ["nmcli", "device", "wifi", "connect", ssid, "password", password]
                                      : ["nmcli", "device", "wifi", "connect", ssid]
        connectRun.running = true
    }
    function netPick(row) {
        if (row.active) return
        netMessage = ""
        if (!row.secure || netSaved.indexOf(row.ssid) >= 0) netConnect(row.ssid, "")
        else netPickedSsid = row.ssid
    }
    Timer { id: netTick; interval: 1200; onTriggered: root.refreshNet() }
    Timer { running: true; interval: root.expanded ? 5000 : 20000; repeat: true; onTriggered: root.refreshNet() }

    Process {
        id: pingRun
        command: ["sh", "-c", "LC_ALL=C exec ping -n -q -c 5 -i 0.25 -W 1 1.1.1.1"]
        stdout: StdioCollector {
            onStreamFinished: {
                const m = text.match(/= [\d.]+\/([\d.]+)\/[\d.]+\/([\d.]+)/)
                root.latency = m ? parseFloat(m[1]) : -1
                root.jitter = m ? parseFloat(m[2]) : -1
            }
        }
    }
    Timer {
        running: root.expanded && root.page === 3
        interval: 6000; repeat: true; triggeredOnStart: true
        onTriggered: { pingRun.running = true; if (root.publicIp === "") ipRun.running = true }
    }
    Process {
        id: ipRun
        command: ["curl", "-s", "--max-time", "5", "https://api.ipify.org"]
        stdout: StdioCollector { onStreamFinished: if (/^[0-9a-fA-F.:]+$/.test(text.trim())) root.publicIp = text.trim() }
    }

    // ───────── bluetooth ─────────
    property bool btOn: false
    property string btDevice: ""
    Process {
        id: btRead
        running: true
        command: ["sh", "-c", "timeout 3 bluetoothctl show 2>/dev/null | grep -c 'Powered: yes'; timeout 3 bluetoothctl devices Connected 2>/dev/null | head -n1 | cut -d' ' -f3-"]
        stdout: StdioCollector {
            onStreamFinished: {
                const l = text.split("\n")
                root.btOn = l[0] === "1"
                root.btDevice = l[1] || ""
            }
        }
    }
    function btToggle() {
        sh(btOn ? "bluetoothctl power off" : "rfkill unblock bluetooth; sleep 0.5; bluetoothctl power on")
        btOn = !btOn
        btTick.restart()
    }
    Timer { id: btTick; interval: 2000; onTriggered: btRead.running = true }

    // ───────── weather (open-meteo, no key; refreshed at most every 30 min) ─────────
    property var place: ({ lat: "35.69", lon: "51.39", name: "Tehran" })
    property var weather: null
    property real weatherAt: 0
    FileView {
        path: root.dir + "/location"
        printErrors: false
        onLoaded: {
            const p = text().trim().split(" ")
            if (p.length >= 3) root.place = { lat: p[0], lon: p[1], name: p.slice(2).join(" ") }
        }
    }
    Process {
        id: weatherRun
        command: ["curl", "-s", "--max-time", "8", "https://api.open-meteo.com/v1/forecast?latitude=" + root.place.lat + "&longitude=" + root.place.lon + "&current=temperature_2m,weather_code,is_day"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const c = JSON.parse(text).current
                    root.weather = { temp: Math.round(c.temperature_2m), code: c.weather_code, day: c.is_day === 1 }
                    root.weatherAt = Date.now()
                } catch (e) {}
            }
        }
    }
    function weatherKind() {
        if (!weather) return "cloud"
        const c = weather.code
        if (c === 0 || c === 1) return weather.day ? "sun" : "moon"
        if ((c >= 71 && c <= 77) || c === 85 || c === 86) return "snow"
        if (c >= 51) return "rain"
        return "cloud"
    }
    function weatherText() {
        if (!weather) return "Weather"
        const c = weather.code
        if (c <= 1) return "Clear"
        if (c <= 3) return "Cloudy"
        if (c === 45 || c === 48) return "Fog"
        if (c >= 95) return "Storm"
        const k = weatherKind()
        return k === "snow" ? "Snow" : "Rain"
    }

    onExpandedChanged: {
        netListOpen = false; netPickedSsid = ""; netMessage = ""; confirm = ""
        if (!expanded) return
        fresh = []; popup = null; activity = ""
        refreshNet(); btRead.running = true
        if (Date.now() - weatherAt > 1800000) weatherRun.running = true
    }
    onPageChanged: { netListOpen = false; netPickedSsid = ""; confirm = ""; if (expanded && page === 3) refreshNet() }

    // ───────── notifications: the island replaces mako ─────────
    property var popup: null
    property bool dnd: false
    readonly property var notes: server.trackedNotifications.values
    property var fresh: []
    readonly property int unread: notes.filter(n => fresh.indexOf(n.id) >= 0).length
    readonly property bool fullscreen: ToplevelManager.activeToplevel !== null && ToplevelManager.activeToplevel.fullscreen

    function iconFor(n) {
        if (!n) return ""
        if (n.image !== "") return n.image
        if (n.appIcon === "") return ""
        if (n.appIcon.startsWith("/")) return "file://" + n.appIcon
        if (n.appIcon.indexOf(":") > 0) return n.appIcon
        return Quickshell.iconPath(n.appIcon, true)
    }
    function buttonsFor(n) {
        const out = []
        if (n) for (let i = 0; i < n.actions.length; i++)
            if (n.actions[i].identifier !== "default") out.push(n.actions[i])
        return out.slice(0, 3)
    }
    function openNote(n) {
        if (!n) return
        for (let i = 0; i < n.actions.length; i++)
            if (n.actions[i].identifier === "default") { n.actions[i].invoke(); popup = null; return }
        popup = null
        openPage(4)
    }
    function clearNotes() {
        const list = notes.slice()
        for (let i = 0; i < list.length; i++) list[i].dismiss()
    }
    NotificationServer {
        id: server
        keepOnReload: true
        bodySupported: true
        actionsSupported: true
        imageSupported: true
        persistenceSupported: true
        onNotification: n => {
            n.tracked = true
            const critical = n.urgency === NotificationUrgency.Critical
            if (!root.expanded) {
                root.fresh = root.fresh.concat([n.id])
                if (!root.dnd || critical) {
                    root.popup = n
                    popupTimer.interval = critical ? 15000 : 5000
                    popupTimer.restart()
                }
            }
            const all = server.trackedNotifications.values
            if (all.length > 20) all[0].expire()
        }
    }
    Connections {
        target: root.popup
        ignoreUnknownSignals: true
        function onClosed() { root.popup = null }
    }
    Timer {
        id: popupTimer
        onTriggered: {
            const n = root.popup
            root.popup = null
            if (n && n.transient) n.expire()
        }
    }
    Timer { running: true; interval: 2000; onTriggered: Quickshell.execDetached(["pkill", "-x", "mako"]) }

    // ───────── tools: timer, stopwatch, focus, alarm, to-do, servers ─────────
    property int tool: 3
    property real now: Date.now()
    property int timerMin: 10
    property real timerEnd: 0
    property real swStart: 0
    property real swAcc: 0
    property real focusEnd: 0
    property bool focusBreak: false
    property int alarmH: 7
    property int alarmM: 0
    property bool alarmDaily: false
    property var alarms: []          // [{at,label,daily}]
    property var todos: []           // [{text,done}]
    property var servers: []         // [{name,host,port,state}]
    property string alertText: ""
    property string confirm: ""

    FileView {
        id: store
        path: root.dir + "/tools.json"
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text())
                root.alarms = d.alarms || []
                root.todos = d.todos || []
            } catch (e) {}
        }
    }
    function save() { store.setText(JSON.stringify({ alarms: alarms, todos: todos })) }
    function clockText(ms) {
        const s = Math.max(0, Math.ceil(ms / 1000))
        const h = Math.floor(s / 3600)
        const t = String(Math.floor(s / 60) % 60).padStart(2, "0") + ":" + String(s % 60).padStart(2, "0")
        return h > 0 ? h + ":" + t : t
    }
    function ring(msg) {
        alertText = msg
        activity = expanded ? "" : "alert"
        sh("for i in 1 2 3; do pw-play /usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga 2>/dev/null; done")
    }
    function stopAlert() { alertText = ""; if (activity === "alert") activity = "" }
    function nextAt(h, m) {
        const d = new Date(); d.setHours(h, m, 0, 0)
        if (d.getTime() <= Date.now()) d.setDate(d.getDate() + 1)
        return d.getTime()
    }
    function addAlarm(label) {
        alarms = alarms.concat([{ at: nextAt(alarmH, alarmM), label: label, daily: alarmDaily }]).sort((a, b) => a.at - b.at)
        save()
    }
    function removeAlarm(i) { const a = alarms.slice(); a.splice(i, 1); alarms = a; save() }
    function presetIn(minutes) { const d = new Date(Date.now() + minutes * 60000); alarmH = d.getHours(); alarmM = d.getMinutes() }
    function addTodo(t) { if (t.trim() === "") return; todos = todos.concat([{ text: t.trim(), done: false }]); save() }
    function flipTodo(i) { const a = todos.slice(); a[i] = { text: a[i].text, done: !a[i].done }; todos = a; save() }
    function removeTodo(i) { const a = todos.slice(); a.splice(i, 1); todos = a; save() }
    function tick() {
        now = Date.now()
        if (timerEnd > 0 && now >= timerEnd) { timerEnd = 0; ring("Timer finished") }
        if (focusEnd > 0 && now >= focusEnd) {
            focusBreak = !focusBreak
            focusEnd = now + (focusBreak ? 5 : 25) * 60000
            ring(focusBreak ? "Focus done — take 5" : "Break over — focus")
        }
        const due = alarms.filter(a => a.at <= now)
        if (due.length > 0) {
            ring(due[0].label !== "" ? due[0].label : "Alarm")
            alarms = alarms.filter(a => a.at > now || a.daily).map(a => {
                if (a.at > now) return a
                const d = new Date(a.at)
                return { at: nextAt(d.getHours(), d.getMinutes()), label: a.label, daily: true }
            }).sort((a, b) => a.at - b.at)
            save()
        }
    }
    Timer {
        running: root.timerEnd > 0 || root.focusEnd > 0 || root.alarms.length > 0 || (root.expanded && root.swStart > 0)
        interval: root.expanded && root.swStart > 0 ? 100 : 1000
        repeat: true; triggeredOnStart: true
        onTriggered: root.tick()
    }

    // servers: one "name host port" per line in ~/.config/quickshell/island/servers
    FileView {
        id: serversFile
        path: root.dir + "/servers"
        printErrors: false
        onLoaded: root.servers = text().split("\n").map(l => l.trim().split(/\s+/))
            .filter(p => p.length >= 3 && !p[0].startsWith("#")).map(p => ({ name: p[0], host: p[1], port: p[2], state: "…" }))
    }
    Process {
        id: serverCheck
        command: ["bash", "-c", "while [ $# -ge 2 ]; do timeout 2 bash -c 'exec 3<>/dev/tcp/\"$0\"/\"$1\"' \"$1\" \"$2\" 2>/dev/null && echo up || echo down; shift 2; done", "check"]
            .concat([].concat(...root.servers.map(s => [s.host, s.port])))
        stdout: StdioCollector {
            onStreamFinished: {
                const r = text.trim().split("\n")
                root.servers = root.servers.map((s, i) => ({ name: s.name, host: s.host, port: s.port, state: r[i] || "…" }))
            }
        }
    }
    Timer {
        running: root.expanded && root.page === 5 && root.tool === 5
        interval: 10000; repeat: true; triggeredOnStart: true
        onTriggered: { serversFile.reload(); serverCheck.running = true }
    }

    // workspaces
    property var workspaces: [1]
    property int activeWs: 1
    Process {
        id: wsRead
        command: ["sh", "-c", "hyprctl -j activeworkspace; echo '@@'; hyprctl -j workspaces"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const p = text.split("@@")
                    root.activeWs = JSON.parse(p[0]).id
                    root.workspaces = JSON.parse(p[1]).map(w => w.id).filter(i => i > 0).sort((a, b) => a - b)
                } catch (e) {}
            }
        }
    }
    function gotoWs(i) { Quickshell.execDetached(["hyprctl", "dispatch", "workspace", String(i)]); activeWs = i; wsTick.restart() }
    Timer { id: wsTick; interval: 300; onTriggered: wsRead.running = true }
    Timer { running: root.expanded && root.page === 5; interval: 2000; repeat: true; triggeredOnStart: true; onTriggered: wsRead.running = true }

    function shot(mode) { expanded = false; sh("sleep 0.3; exec $HOME/.local/bin/gargantua-shot " + mode) }
    function pickColor() {
        expanded = false
        sh("sleep 0.3; if command -v hyprpicker >/dev/null; then hyprpicker -a; else notify-send 'Color picker' 'hyprpicker is not installed'; fi")
    }
    function openSettings() {
        run(["sh", "-c", "command -v gargantua-settings >/dev/null && exec gargantua-settings"]); if (false) run(["kitty", "sh", "-c", "f=$HOME/.config/hypr/hyprland.lua; [ -f $f ] || f=$HOME/.config/hypr/hyprland.conf; exec ${EDITOR:-nano} $f"])
    }
    function power(action) {
        if (action !== "lock" && action !== "sleep" && confirm !== action) { confirm = action; confirmTimer.restart(); return }
        confirm = ""; expanded = false
        if (action === "lock") sh("pidof hyprlock >/dev/null && exit; command -v hyprlock >/dev/null && exec hyprlock; exec loginctl lock-session")
        else if (action === "sleep") sh("exec systemctl suspend")
        else if (action === "logout") sh("exec hyprctl dispatch exit")
        else if (action === "reboot") sh("exec systemctl reboot")
        else if (action === "off") sh("exec systemctl poweroff")
    }
    Timer { id: confirmTimer; interval: 3000; onTriggered: root.confirm = "" }

    // ───────── live activities ─────────
    function show(kind) {
        if (!ready || expanded || popup || alertText !== "") return
        activity = kind
        hideTimer.restart()
    }
    function fingerShow(state) {
        if (expanded) return
        activity = "finger"
        fingerState = state
        fingerTimer.interval = state === "waiting" ? 12000 : 1400
        fingerTimer.restart()
    }
    function fingerHide() {
        fingerTimer.stop()
        if (activity === "finger") activity = ""
        fingerState = ""
    }
    function openAi() { expanded = false; activity = ""; sh("$HOME/.local/bin/gargantua-ai") }

    Timer { running: true; interval: 1500; onTriggered: root.ready = true }
    Timer { id: hideTimer; interval: 2000; onTriggered: if (root.activity !== "alert") root.activity = "" }
    Timer { id: fingerTimer; onTriggered: root.fingerHide() }
    SystemClock { id: clock; precision: SystemClock.Minutes }

    Process {
        running: true
        command: ["stdbuf", "-oL", "udevadm", "monitor", "--udev", "--subsystem-match=backlight"]
        stdout: SplitParser { onRead: data => { if (data.startsWith("UDEV") && data.indexOf(" change ") >= 0) readBright.running = true } }
    }
    Process {
        id: readBright
        running: true
        command: ["brightnessctl", "-m"]
        stdout: StdioCollector {
            onStreamFinished: {
                const f = this.text.split(",")
                if (f.length > 3) { root.bright = parseInt(f[3]); root.show("bright") }
            }
        }
    }

    // privacy indicators
    property bool micOn: false
    property bool camOn: false
    onMicOnChanged: if (micOn) show("mic")
    onCamOnChanged: if (camOn) show("cam")
    Process {
        running: true
        command: ["sh", "-c", "LC_ALL=C exec pactl subscribe"]
        stdout: SplitParser { onRead: data => { if (data.indexOf("source-output") >= 0) micDelay.restart() } }
    }
    Timer { id: micDelay; interval: 300; onTriggered: micCheck.running = true }
    Process {
        id: micCheck
        running: true
        command: ["pactl", "list", "short", "source-outputs"]
        stdout: StdioCollector { onStreamFinished: root.micOn = this.text.trim() !== "" }
    }
    Process {
        running: true
        command: ["sh", "-c", "exec inotifywait -m -q -e open -e close /dev/video*"]
        stdout: SplitParser { onRead: data => camDelay.restart() }
    }
    Timer { id: camDelay; interval: 600; onTriggered: camCheck.running = true }
    Process {
        id: camCheck
        running: true
        command: ["sh", "-c", "find /proc/[0-9]*/fd -lname '/dev/video*' 2>/dev/null | head -n 1"]
        stdout: StdioCollector { onStreamFinished: root.camOn = this.text.trim() !== "" }
    }

    // fingerprint feedback (read only)
    Process {
        running: true
        command: ["sh", "-c", "exec stdbuf -oL $HOME/.local/bin/gargantua-fp-watch"]
        stdout: SplitParser {
            onRead: data => {
                if (data === "waiting") root.fingerShow("waiting")
                else if (data.indexOf("verify ") === 0) {
                    const p = data.split(" "), result = p[1], done = p[2] === "1"
                    if (!done) root.fingerShow("retry")
                    else if (result.indexOf("no-match") >= 0) root.fingerShow("nomatch")
                    else if (result.indexOf("match") >= 0) root.fingerShow("match")
                }
                else if (data === "service down" && root.activity === "finger") root.fingerHide()
            }
        }
    }

    IpcHandler {
        target: "island"
        function toggle(): void { root.activity = ""; if (!root.expanded) root.page = 0; root.expanded = !root.expanded }
        function open(page: int): void { root.openPage(Math.max(0, Math.min(5, page))) }
    }

    // ═════════ components ═════════
    component Label: Text {
        color: root.star
        font.family: root.uiFont
        font.pixelSize: 12
        textFormat: Text.PlainText
        renderType: Text.QtRendering
    }
    component Caps: Label { color: root.gray; font.pixelSize: 10; font.letterSpacing: 1.4; font.weight: Font.DemiBold }

    // every drawing is rendered at 3x and scaled down: smooth edges on any screen scale
    component HiCanvas: Item {
        id: hc
        property real k: 3
        signal draw(var c, real width, real height)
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

    // line icons (24-grid, rounded), drawn here so they never depend on an icon font
    component Glyph: HiCanvas {
        id: g
        property string name: ""
        property color color: root.star
        property real size: 18
        property real weight: 1.75
        width: size; height: size
        onNameChanged: requestPaint()
        onColorChanged: requestPaint()
        onDraw: (c, width, height) => {
            c.scale(width / 24, height / 24)
            c.lineWidth = weight * (name === "play" || name === "bolt" || name === "moon" ? 0.9 : 1)
            c.lineCap = "round"; c.lineJoin = "round"
            c.strokeStyle = color; c.fillStyle = color
            function path(d, fill) { c.beginPath(); c.path = d; if (fill) c.fill(); c.stroke() }
            function circle(x, y, r, fill) { c.beginPath(); c.arc(x, y, r, 0, 2 * Math.PI); if (fill) c.fill(); else c.stroke() }
            function box(x, y, w, h, r, fill) { c.beginPath(); c.roundedRect(x, y, w, h, r, r); if (fill) c.fill(); else c.stroke() }
            const SPK = "M11 4.7a.7.7 0 0 0-1.2-.5L6.4 7.6A1.4 1.4 0 0 1 5.4 8H3a1 1 0 0 0-1 1v6a1 1 0 0 0 1 1h2.4a1.4 1.4 0 0 1 1 .4l3.4 3.4a.7.7 0 0 0 1.2-.5z"
            switch (name) {
            case "grid": case "spaces": box(3.5, 3.5, 7, 7, 1.6); box(13.5, 3.5, 7, 7, 1.6); box(3.5, 13.5, 7, 7, 1.6); box(13.5, 13.5, 7, 7, 1.6); break
            case "note": path("M9 18V5l12-2v13"); circle(6, 18, 3, false); circle(18, 16, 3, false); break
            case "chart": path("M22 12h-2.5a2 2 0 0 0-1.9 1.5l-2.4 8.4a.25.25 0 0 1-.5 0L9.2 2.2a.25.25 0 0 0-.5 0l-2.3 8.4A2 2 0 0 1 4.5 12H2"); break
            case "wifi": path("M2 8.8a15 15 0 0 1 20 0"); path("M5 12.9a10 10 0 0 1 14 0"); path("M8.5 16.4a5 5 0 0 1 7 0"); circle(12, 20, 1.1, true); break
            case "inbox": path("M22 12h-6l-2 3h-4l-2-3H2"); path("M5.5 5.1 2 12v6a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-6l-3.5-6.9A2 2 0 0 0 16.8 4H7.2a2 2 0 0 0-1.7 1.1z"); break
            case "tools": path("M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.8-3.8a6 6 0 0 1-7.9 7.9l-6.9 6.9a2.1 2.1 0 0 1-3-3l6.9-6.9a6 6 0 0 1 7.9-7.9l-3.8 3.8z"); break
            case "bluetooth": path("M7 7l10 10-5 5V2l5 5L7 17"); break
            case "speaker": path(SPK); path("M16 9a5 5 0 0 1 0 6"); path("M19.4 18.4a9 9 0 0 0 0-12.8"); break
            case "mute": path(SPK); path("M22 9l-6 6"); path("M16 9l6 6"); break
            case "output": box(4.5, 2.5, 15, 19, 2.5); circle(12, 14.5, 3.8, false); circle(12, 6.8, 0.9, true); break
            case "mic": box(9, 2.5, 6, 12.5, 3); path("M19 10.5v1.5a7 7 0 0 1-14 0v-1.5"); path("M12 19v3"); break
            case "micoff": path("M12 19v3"); path("M15 9.3V5.5a3 3 0 0 0-5.7-1.3"); path("M19 10.5V12a7 7 0 0 1-.1 1.2"); path("M2.5 2.5l19 19"); path("M5 10.5V12a7 7 0 0 0 12 5"); path("M9 9v3a3 3 0 0 0 5.1 2.1"); break
            case "sun": circle(12, 12, 4, false); path("M12 2v2"); path("M12 20v2"); path("M4.9 4.9l1.4 1.4"); path("M17.7 17.7l1.4 1.4"); path("M2 12h2"); path("M20 12h2"); path("M6.3 17.7l-1.4 1.4"); path("M19.1 4.9l-1.4 1.4"); break
            case "moon": path("M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9z", true); break
            case "cloud": path("M17.5 19H9a7 7 0 1 1 6.7-9h1.8a4.5 4.5 0 1 1 0 9z"); break
            case "rain": path("M4 14.9A7 7 0 1 1 15.7 8h1.8a4.5 4.5 0 0 1 2.5 8.2"); path("M16 14v6"); path("M8 14v6"); path("M12 16v6"); break
            case "snow": path("M12 2v20"); path("M3.3 7l17.4 10"); path("M20.7 7L3.3 17"); path("M9.5 3.5L12 6l2.5-2.5"); path("M9.5 20.5L12 18l2.5 2.5"); break
            case "prev": path("M19 19.5 8.5 12 19 4.5z", true); path("M5 5v14"); break
            case "next": path("M5 19.5 15.5 12 5 4.5z", true); path("M19 5v14"); break
            case "play": path("M7 4.5l13 7.5-13 7.5z", true); break
            case "pause": box(6, 4.5, 4, 15, 1.2, true); box(14, 4.5, 4, 15, 1.2, true); break
            case "shuffle": path("M2 18h1.4c1.3 0 2.5-.6 3.3-1.7l6.1-8.6c.7-1.1 2-1.7 3.3-1.7H22"); path("M18 2l4 4-4 4"); path("M2 6h1.9c1.5 0 2.9.9 3.6 2.2"); path("M22 18h-5.9c-1.3 0-2.6-.7-3.3-1.8l-.5-.8"); path("M18 14l4 4-4 4"); break
            case "repeat": path("M17 2l4 4-4 4"); path("M3 11v-1a4 4 0 0 1 4-4h14"); path("M7 22l-4-4 4-4"); path("M21 13v1a4 4 0 0 1-4 4H3"); break
            case "lock": box(3.5, 11, 17, 10.5, 2.5); path("M7.5 11V7a4.5 4.5 0 0 1 9 0v4"); circle(12, 16.2, 1.1, true); break
            case "logout": path("M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"); path("M16 17l5-5-5-5"); path("M21 12H9"); break
            case "reboot": path("M21 12a9 9 0 1 1-9-9c2.5 0 4.9 1 6.7 2.7L21 8"); path("M21 3v5h-5"); break
            case "power": path("M12 2v10"); path("M18.4 6.6a9 9 0 1 1-12.8 0"); break
            case "shot": path("M14.5 4h-5L7 7H4a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2V9a2 2 0 0 0-2-2h-3z"); circle(12, 13, 3.4, false); break
            case "dropper": path("M2 22l1-1h3l9-9"); path("M3 21v-3l9-9"); path("M15 6l3.4-3.4a2.1 2.1 0 1 1 3 3L18 9l.4.4a2.1 2.1 0 1 1-3 3l-3.8-3.8a2.1 2.1 0 1 1 3-3l.4.4z"); break
            case "dnd": circle(12, 12, 9.5, false); path("M8 12h8"); break
            case "gear": path("M12.2 2h-.4a2 2 0 0 0-2 2v.2a2 2 0 0 1-1 1.7l-.4.2a2 2 0 0 1-2 0l-.2-.1a2 2 0 0 0-2.7.7l-.2.4a2 2 0 0 0 .7 2.7l.2.1a2 2 0 0 1 1 1.7v.5a2 2 0 0 1-1 1.7l-.2.1a2 2 0 0 0-.7 2.7l.2.4a2 2 0 0 0 2.7.7l.2-.1a2 2 0 0 1 2 0l.4.2a2 2 0 0 1 1 1.7V20a2 2 0 0 0 2 2h.4a2 2 0 0 0 2-2v-.2a2 2 0 0 1 1-1.7l.4-.2a2 2 0 0 1 2 0l.2.1a2 2 0 0 0 2.7-.7l.2-.4a2 2 0 0 0-.7-2.7l-.2-.1a2 2 0 0 1-1-1.7v-.5a2 2 0 0 1 1-1.7l.2-.1a2 2 0 0 0 .7-2.7l-.2-.4a2 2 0 0 0-2.7-.7l-.2.1a2 2 0 0 1-2 0l-.4-.2a2 2 0 0 1-1-1.7V4a2 2 0 0 0-2-2z"); circle(12, 12, 3, false); break
            case "cpu": box(4.5, 4.5, 15, 15, 2.2); box(9, 9, 6, 6, 1); path("M9 2.5v2 M15 2.5v2 M9 19.5v2 M15 19.5v2 M2.5 9h2 M2.5 15h2 M19.5 9h2 M19.5 15h2"); break
            case "gpu": box(2.5, 6.5, 19, 11, 2.2); circle(9, 12, 2.8, false); path("M15 10h3.5 M15 14h3.5"); break
            case "ram": path("M6 19v-3 M10 19v-3 M14 19v-3 M18 19v-3"); path("M2 15h20"); path("M2 7a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v1.1a2 2 0 0 0 0 3.8V17a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2v-5.1a2 2 0 0 0 0-3.8z"); path("M8 11V9 M12 11V9 M16 11V9"); break
            case "copy": box(8.5, 8.5, 13, 13, 2.2); path("M4 15.5c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h9.5c1.1 0 2 .9 2 2"); break
            case "bell": path("M10.3 21a2 2 0 0 0 3.4 0"); path("M3.3 15.3A1 1 0 0 0 4 17h16a1 1 0 0 0 .7-1.7C19.4 13.9 18 12.5 18 8A6 6 0 0 0 6 8c0 4.5-1.4 5.9-2.7 7.3"); break
            case "close": path("M18 6 6 18"); path("M6 6l12 12"); break
            case "check": path("M20 6 9 17l-5-5"); break
            case "edit": path("M21.2 6.8a2.7 2.7 0 0 0-4-4L3.8 16.2a2 2 0 0 0-.5.8l-1.3 4.4a.5.5 0 0 0 .6.6l4.4-1.3a2 2 0 0 0 .8-.5z"); path("M15 5l4 4"); break
            case "bolt": path("M4 14a1 1 0 0 1-.8-1.6l9.9-10.2a.5.5 0 0 1 .9.5l-1.9 6A1 1 0 0 0 13 10h7a1 1 0 0 1 .8 1.6l-9.9 10.2a.5.5 0 0 1-.9-.5l1.9-6A1 1 0 0 0 11 14z", true); break
            case "battery": box(2, 7, 17, 10, 2.5); path("M22 11v2"); break
            }
        }
    }

    component Card: Rectangle {
        radius: 18
        color: root.card
        border.width: 1
        border.color: root.line
    }

    component Press: MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
    }

    component IconButton: Rectangle {
        id: ib
        property string icon: ""
        property real iconSize: 15
        property color tint: root.star
        property bool solid: false
        signal clicked()
        width: 28; height: 28; radius: height / 2
        color: solid ? (press.containsMouse ? root.amberHi : root.amber) : (press.containsMouse ? "#26ffffff" : "transparent")
        Glyph { anchors.centerIn: parent; name: ib.icon; size: ib.iconSize; color: ib.solid ? "#140d02" : ib.tint }
        Press { id: press; onClicked: ib.clicked() }
    }

    component Pill: Rectangle {
        id: pl
        property string label: ""
        property bool active: false
        property bool primary: false
        signal clicked()
        width: plText.implicitWidth + 22; height: 24; radius: 12
        color: primary ? (press.containsMouse ? root.amberHi : root.amber)
             : active ? "#40f59e0b" : press.containsMouse ? "#2c2c38" : root.card2
        border.width: 1
        border.color: active ? "#80f59e0b" : root.line
        Label { id: plText; anchors.centerIn: parent; text: pl.label; font.pixelSize: 11; font.weight: Font.DemiBold; color: pl.primary ? "#140d02" : root.star }
        Press { id: press; onClicked: pl.clicked() }
    }

    component Toggle: Rectangle {
        id: tg
        property string icon: ""
        property string title: ""
        property string sub: ""
        property bool on: false
        signal clicked()
        signal secondary()
        radius: 16
        gradient: Gradient {
            GradientStop { position: 0; color: tg.on ? (press.containsMouse ? "#6b4d12" : "#573e0f") : (press.containsMouse ? "#22222d" : "#17171f") }
            GradientStop { position: 1; color: tg.on ? "#2c200b" : (press.containsMouse ? "#1b1b24" : "#101016") }
        }
        border.width: 1
        border.color: on ? "#70f59e0b" : root.line
        Glyph { x: 12; y: 11; name: tg.icon; size: 22; color: tg.on ? root.amberHi : root.gray }
        Label { x: 12; y: parent.height - 34; width: parent.width - 18; elide: Text.ElideRight; text: tg.title; font.weight: Font.DemiBold; font.pixelSize: 12 }
        Label { x: 12; y: parent.height - 18; width: parent.width - 18; elide: Text.ElideRight; text: tg.sub; color: root.gray; font.pixelSize: 10 }
        Press {
            id: press
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => mouse.button === Qt.RightButton ? tg.secondary() : tg.clicked()
        }
    }

    component Slide: Item {
        id: sl
        property string icon: ""
        property real value: 0
        signal picked(real v)
        signal iconClicked()
        height: 24
        Glyph { id: slIcon; x: 2; anchors.verticalCenter: parent.verticalCenter; name: sl.icon; size: 17; color: root.gray }
        MouseArea { anchors.fill: slIcon; anchors.margins: -6; onClicked: sl.iconClicked() }
        Item {
            id: groove
            x: 30; width: parent.width - 72; height: parent.height
            Rectangle { width: parent.width; height: 4; radius: 2; color: "#2a2a35"; anchors.verticalCenter: parent.verticalCenter }
            Rectangle { width: parent.width * Math.max(0, Math.min(1, sl.value)); height: 4; radius: 2; color: root.amber; anchors.verticalCenter: parent.verticalCenter }
            Rectangle { x: (parent.width - width) * Math.max(0, Math.min(1, sl.value)); width: 11; height: 11; radius: 6; color: root.star; anchors.verticalCenter: parent.verticalCenter }
            MouseArea {
                anchors.fill: parent
                onPressed: mouse => sl.picked(mouse.x / width)
                onPositionChanged: mouse => { if (pressed) sl.picked(mouse.x / width) }
                onWheel: wheel => sl.picked(sl.value + (wheel.angleDelta.y > 0 ? 0.03 : -0.03))
            }
        }
        Label { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: Math.round(sl.value * 100) + "%"; color: root.gray; font.pixelSize: 10 }
    }

    component Spark: HiCanvas {
        id: sp
        property var values: []
        property var second: []
        property real floor: 100
        property color color: root.amber
        property bool area: true
        onValuesChanged: requestPaint()
        onSecondChanged: requestPaint()
        onDraw: (c, width, height) => {
            const top = Math.max(floor, Math.max(0, ...values, ...second))
            function draw(v, color, fill) {
                const data = v.length > 1 ? v : [0, 0]
                const step = width / 59, start = width - (data.length - 1) * step
                const y = n => height - 2 - (height - 4) * Math.min(1, n / top)
                c.beginPath(); c.moveTo(start, y(data[0]))
                for (let i = 1; i < data.length; i++) c.lineTo(start + i * step, y(data[i]))
                c.lineWidth = 1.6; c.lineJoin = "round"; c.lineCap = "round"; c.strokeStyle = color; c.stroke()
                if (fill) {
                    c.lineTo(width, height); c.lineTo(start, height); c.closePath()
                    c.fillStyle = Qt.rgba(color.r, color.g, color.b, 0.13); c.fill()
                }
            }
            if (second.length > 0) draw(second, Qt.color("#8b8b99"), false)
            draw(values, color, area)
        }
    }

    component Gauge: Item {
        id: ga
        property int value: 0
        property string icon: ""
        property string title: ""
        property string sub: ""
        width: 118; height: 160
        HiCanvas {
            id: arc
            width: 100; height: 100; anchors.horizontalCenter: parent.horizontalCenter
            property int v: ga.value
            onVChanged: requestPaint()
            onDraw: (c, width, height) => {
                c.lineWidth = 7; c.lineCap = "round"
                c.beginPath(); c.arc(50, 50, 45, 0, 2 * Math.PI); c.strokeStyle = "#22222c"; c.stroke()
                if (v > 0) {
                    c.beginPath(); c.arc(50, 50, 45, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * Math.min(100, v) / 100)
                    c.strokeStyle = "#f59e0b"; c.stroke()
                }
            }
        }
        Glyph { y: 26; anchors.horizontalCenter: parent.horizontalCenter; name: ga.icon; size: 19; color: root.amber }
        Label { y: 46; anchors.horizontalCenter: parent.horizontalCenter; text: ga.value < 0 ? "--" : ga.value + "%"; font.pixelSize: 21; font.weight: Font.Bold }
        Label { y: 114; anchors.horizontalCenter: parent.horizontalCenter; text: ga.title; font.pixelSize: 13; font.weight: Font.DemiBold }
        Label { y: 134; anchors.horizontalCenter: parent.horizontalCenter; text: ga.sub; color: root.gray; font.pixelSize: 10 }
    }

    // album art with truly rounded corners, black hole when there is none
    component Cover: Item {
        id: cov
        property real radius: 14
        Rectangle { anchors.fill: parent; radius: cov.radius; color: "#050508" }
        BlackHole { anchors.centerIn: parent; scale: cov.width / 40; visible: probe.status !== Image.Ready; clickable: false }
        Image { id: probe; source: root.art; visible: false; asynchronous: true; onStatusChanged: pic.reloadArt() }
        Canvas {
            id: pic
            readonly property real k: 3
            width: cov.width * k; height: cov.height * k
            scale: 1 / k
            transformOrigin: Item.TopLeft
            smooth: true
            renderTarget: Canvas.FramebufferObject
            property string src: root.art
            function reloadArt() { if (src !== "" && !isImageLoaded(src)) loadImage(src); requestPaint() }
            onSrcChanged: reloadArt()
            onImageLoaded: requestPaint()
            onAvailableChanged: reloadArt()
            onWidthChanged: requestPaint()
            onPaint: {
                const c = getContext("2d")
                c.reset()
                if (src === "" || probe.status !== Image.Ready || !isImageLoaded(src)) return
                c.beginPath(); c.roundedRect(0, 0, width, height, cov.radius * k, cov.radius * k); c.clip()
                const w = probe.implicitWidth, h = probe.implicitHeight
                const sc = Math.max(width / w, height / h)
                c.drawImage(src, (width - w * sc) / 2, (height - h * sc) / 2, w * sc, h * sc)
            }
        }
    }

    component BlackHole: Item {
        id: bh
        property bool clickable: true
        width: 28; height: 22
        HiCanvas {
            anchors.fill: parent
            onDraw: (c, width, height) => {
                c.translate(width / 2, height / 2)
                c.rotate(-0.24)
                function ring(r, w, color) { c.beginPath(); c.arc(0, 0, r, 0, 2 * Math.PI); c.lineWidth = w; c.strokeStyle = color; c.stroke() }
                ring(8.6, 3.4, "#55ff8c00")
                ring(8.0, 1.8, "#f59e0b")
                c.beginPath(); c.arc(0, 0, 7, 0, 2 * Math.PI); c.fillStyle = "#000000"; c.fill()
                ring(5.6, 0.7, "#99fbbf24")
                function blade(len, thick, color) {
                    c.beginPath(); c.moveTo(-len, 0)
                    c.quadraticCurveTo(0, -thick, len, 0)
                    c.quadraticCurveTo(0, thick * 2.2, -len, 0)
                    c.fillStyle = color; c.fill()
                }
                blade(14, 1.6, "#ff8c00")
                blade(10, 0.8, "#fde68a")
            }
        }
        MouseArea { enabled: bh.clickable; anchors.fill: parent; anchors.margins: -5; cursorShape: Qt.PointingHandCursor; onClicked: root.openAi() }
    }

    component FingerRing: Item {
        id: fr
        property string phase: "waiting"
        width: 20; height: 20
        RotationAnimation on rotation {
            running: fr.visible && (fr.phase === "waiting" || fr.phase === "retry")
            from: 0; to: 360; duration: 1100; loops: Animation.Infinite
        }
        HiCanvas {
            id: cv
            anchors.fill: parent
            onDraw: (c, width, height) => {
                c.translate(width / 2, height / 2)
                if (fr.phase === "match" || fr.phase === "nomatch") {
                    c.beginPath(); c.arc(0, 0, 9, 0, 2 * Math.PI); c.fillStyle = fr.phase === "match" ? "#22c55e" : "#ef4444"; c.fill()
                    c.strokeStyle = "#050508"; c.lineWidth = 1.6
                    if (fr.phase === "match") { c.beginPath(); c.moveTo(-4, 0); c.lineTo(-1, 3.4); c.lineTo(4.5, -3.8); c.stroke() }
                    else {
                        c.beginPath(); c.moveTo(-3.3, -3.3); c.lineTo(3.3, 3.3); c.stroke()
                        c.beginPath(); c.moveTo(3.3, -3.3); c.lineTo(-3.3, 3.3); c.stroke()
                    }
                } else {
                    c.beginPath(); c.arc(0, 0, 9, 0, 2 * Math.PI); c.lineWidth = 1; c.strokeStyle = "#33f59e0b"; c.stroke()
                    c.beginPath(); c.arc(0, 0, 9, -Math.PI / 2, Math.PI * 0.4, false)
                    c.lineWidth = 2.4; c.strokeStyle = fr.phase === "retry" ? "#ef4444" : "#f59e0b"; c.stroke()
                }
            }
        }
        onPhaseChanged: cv.requestPaint()
    }

    component Note: Rectangle {
        id: note
        property var n: null
        property bool big: false
        width: 400; radius: 14
        height: Math.max(48, noteText.implicitHeight + 18)
        color: big ? "transparent" : root.card
        border.width: big ? 0 : 1
        border.color: root.line
        MouseArea { anchors.fill: parent; onClicked: root.openNote(note.n) }
        Rectangle {
            x: 9; y: 9; width: 30; height: 30; radius: 8; color: root.card2; clip: true
            Glyph { anchors.centerIn: parent; name: "bell"; size: 15; color: root.amber; visible: picture.status !== Image.Ready }
            Image { id: picture; anchors.fill: parent; source: root.iconFor(note.n); fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize.width: 64; sourceSize.height: 64 }
        }
        Column {
            id: noteText
            x: 50; y: 9; width: parent.width - 82; spacing: 3
            Label { width: parent.width; elide: Text.ElideRight; font.bold: true; text: note.n ? note.n.summary || note.n.appName : "" }
            Label {
                width: parent.width; elide: Text.ElideRight; wrapMode: Text.Wrap; maximumLineCount: note.big ? 3 : 1
                color: root.gray; visible: text !== ""
                text: note.n ? note.n.body.replace(/<[^>]*>/g, "") : ""
            }
            Row {
                spacing: 6
                visible: actions.count > 0
                Repeater {
                    id: actions
                    model: root.buttonsFor(note.n)
                    Pill { required property var modelData; label: modelData.text; onClicked: { const action = modelData, island = root; island.popup = null; action.invoke() } }
                }
            }
        }
        IconButton {
            anchors.right: parent.right; anchors.rightMargin: 6; y: 5
            width: 22; height: 22; icon: "close"; iconSize: 11; tint: root.gray
            onClicked: { const n = note.n; root.popup = null; if (n) n.dismiss() }
        }
    }

    component Field: Rectangle {
        id: fd
        property alias input: ti
        property string hint: ""
        property bool secret: false
        signal accepted(string text)
        height: 28; radius: 10; color: root.card2; border.width: 1
        border.color: ti.activeFocus ? "#80f59e0b" : root.line
        TextInput {
            id: ti
            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
            verticalAlignment: TextInput.AlignVCenter
            color: root.star; font.family: root.uiFont; font.pixelSize: 12; clip: true
            selectByMouse: true
            echoMode: fd.secret ? TextInput.Password : REDACTED
            onAccepted: fd.accepted(text)
            Keys.onEscapePressed: root.expanded = false
        }
        Label { x: 10; anchors.verticalCenter: parent.verticalCenter; text: fd.hint; color: root.dim; visible: ti.text === "" }
    }

    // click a number (or scroll on it) to change it
    component Spin: Label {
        id: spin
        property int value: 0
        property int max: 59
        signal changed(int v)
        text: String(value).padStart(2, "0")
        font.pixelSize: 30; font.weight: Font.DemiBold
        function step(d) { changed((value + d + max + 1) % (max + 1)) }
        MouseArea {
            anchors.fill: parent; cursorShape: Qt.SizeVerCursor
            property real acc: 0
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => spin.step(mouse.button === Qt.RightButton ? -1 : 1)
            onWheel: wheel => {
                acc += wheel.angleDelta.y
                while (acc >= 120) { acc -= 120; spin.step(1) }
                while (acc <= -120) { acc += 120; spin.step(-1) }
            }
        }
    }

    component PowerButton: Item {
        id: pw
        property string icon: ""
        property string label: ""
        property string action: ""
        readonly property bool asking: root.confirm === action
        width: 108; height: 74
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 46; height: 46; radius: 23
            color: pw.asking ? root.danger : press.containsMouse ? "#40f59e0b" : root.card2
            border.width: 1
            border.color: press.containsMouse && !pw.asking ? root.amber : root.line
            Glyph { anchors.centerIn: parent; name: pw.icon; size: 20; color: press.containsMouse && !pw.asking ? root.amberHi : root.star }
        }
        Label { y: 54; anchors.horizontalCenter: parent.horizontalCenter; text: pw.asking ? "Click again" : pw.label; font.pixelSize: 11; font.weight: Font.DemiBold; color: pw.asking ? root.danger : root.star }
        Press { id: press; onClicked: root.power(pw.action) }
    }

    component Action: Card {
        id: ac
        property string icon: ""
        property string title: ""
        property string sub: ""
        property bool on: false
        signal clicked()
        radius: 14
        color: on ? "#33f59e0b" : press.containsMouse ? root.card2 : root.card
        border.color: on ? "#70f59e0b" : root.line
        Glyph { x: 11; y: 9; name: ac.icon; size: 19; color: ac.on ? root.amberHi : root.star }
        Label { x: 11; y: parent.height - 32; width: parent.width - 16; elide: Text.ElideRight; text: ac.title; font.pixelSize: 11; font.weight: Font.DemiBold }
        Label { x: 11; y: parent.height - 18; width: parent.width - 16; elide: Text.ElideRight; text: ac.sub; font.pixelSize: 9; color: root.gray }
        Press { id: press; onClicked: ac.clicked() }
    }

    // ═════════ pages (each 700 × 266) ═════════
    component HomePage: Item {
        // now playing
        Card {
            width: 304; height: 150
            gradient: Gradient {
                GradientStop { position: 0; color: "#3d2c0c" }
                GradientStop { position: 1; color: "#15100a" }
            }
            border.color: "#40f59e0b"
            Press { onClicked: root.page = 1 }
            Cover { x: 14; y: 18; width: 106; height: 106 }
            Caps { x: 134; y: 22; width: 156; elide: Text.ElideRight; color: root.amber; text: root.player ? root.player.identity.toUpperCase() : "NOTHING PLAYING" }
            Label { x: 134; y: 40; width: 156; elide: Text.ElideRight; text: root.track !== "" ? root.track : "Play something"; font.pixelSize: 14; font.weight: Font.Bold }
            Label { x: 134; y: 62; width: 156; elide: Text.ElideRight; text: root.artist; color: root.gray; font.pixelSize: 11 }
            Row {
                x: 134; y: 84; spacing: 10
                IconButton { y: 4; icon: "prev"; onClicked: if (root.player) root.player.previous() }
                IconButton { width: 36; height: 36; solid: true; icon: root.playing ? "pause" : "play"; onClicked: if (root.player) root.player.togglePlaying() }
                IconButton { y: 4; icon: "next"; onClicked: if (root.player) root.player.next() }
            }
            Rectangle {
                x: 134; y: 130; width: 156; height: 3; radius: 2; color: "#33ffffff"
                Rectangle { height: 3; radius: 2; color: root.amber; width: root.len > 0 ? parent.width * Math.max(0, Math.min(1, root.pos / root.len)) : 0 }
                MouseArea { anchors.fill: parent; anchors.margins: -7; onClicked: mouse => root.seek((mouse.x - 7) / parent.width) }
            }
        }
        // weather + stacked clock
        Card {
            x: 314; width: 150; height: 150
            Glyph { x: 14; y: 16; name: root.weatherKind(); size: 24; color: root.amber }
            Label { x: 14; y: 54; text: root.weather ? root.weather.temp + "°" : "--°"; font.pixelSize: 32; font.weight: Font.Light }
            Label { x: 14; y: 100; text: root.weatherText(); font.pixelSize: 11; font.weight: Font.DemiBold }
            Label { x: 14; y: 118; width: 70; elide: Text.ElideRight; text: root.place.name; color: root.gray; font.pixelSize: 10 }
            Column {
                anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                spacing: -8
                Label { anchors.right: parent.right; text: Qt.formatDateTime(clock.date, "HH"); font.pixelSize: 44; font.weight: Font.DemiBold }
                Label { anchors.right: parent.right; text: Qt.formatDateTime(clock.date, "mm"); font.pixelSize: 44; font.weight: Font.DemiBold; color: root.amber }
            }
            Press { onClicked: weatherRun.running = true }
        }
        // quick toggles
        Toggle {
            x: 474; width: 108; height: 71; icon: "wifi"; on: root.wifiOn
            title: "Wi-Fi"; sub: !root.wifiOn ? "Off" : root.netInfo.kind === "Wi-Fi" && root.netName !== "" ? root.netName : "On"
            onClicked: root.netToggle(); onSecondary: root.page = 3
        }
        Toggle {
            x: 592; width: 108; height: 71; icon: "bluetooth"; on: root.btOn
            title: "Bluetooth"; sub: !root.btOn ? "Off" : root.btDevice !== "" ? root.btDevice : "On"
            onClicked: root.btToggle(); onSecondary: root.run(["blueman-manager"])
        }
        Toggle {
            x: 474; y: 79; width: 108; height: 71; icon: "output"
            title: "Output"; sub: root.sink ? root.sink.description || root.sink.name : "None"
            onClicked: root.nextOutput(); onSecondary: root.run(["pavucontrol"])
        }
        Toggle {
            x: 592; y: 79; width: 108; height: 71; icon: root.micMuted ? "micoff" : "mic"; on: !root.micMuted
            title: "Mic"; sub: root.micMuted ? "Muted" : "Live"
            onClicked: root.toggleMic()
        }
        // sliders
        Card {
            y: 160; width: 304; height: 106
            Column {
                x: 14; y: 11; width: 276; spacing: 6
                Slide { width: 276; icon: root.muted ? "mute" : "speaker"; value: root.vol; onPicked: v => root.setVolume(v); onIconClicked: root.toggleMute() }
                Slide { width: 276; icon: root.micMuted ? "micoff" : "mic"; value: root.micVol; onPicked: v => root.setMicVolume(v); onIconClicked: root.toggleMic() }
                Slide { width: 276; icon: "sun"; value: root.bright / 100; onPicked: v => root.setBright(v) }
            }
        }
        // monitors
        Row {
            x: 314; y: 160; spacing: 10
            Repeater {
                model: 3
                Card {
                    required property int index
                    width: index === 2 ? 130 : 118; height: 106; clip: true
                    Caps { x: 12; y: 11; text: ["CPU", "MEMORY", "DOWNLOAD"][index] }
                    Label { x: 12; y: 28; font.pixelSize: index === 2 ? 17 : 20; font.weight: Font.Bold
                            text: index === 0 ? root.cpu + "%" : index === 1 ? root.memPct + "%" : root.rate(root.rxRate) }
                    Spark {
                        x: 10; y: 60; width: parent.width - 20; height: 36
                        values: index === 0 ? root.cpuHist : index === 1 ? root.memHist : root.rxHist
                        floor: index === 2 ? 10240 : 100
                    }
                    Press { onClicked: root.page = index === 2 ? 3 : 2 }
                }
            }
        }
    }

    component MusicPage: Card {
        id: mp
        radius: 22
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#4a340c" }
            GradientStop { position: 0.55; color: "#2b1d0a" }
            GradientStop { position: 1; color: "#120d08" }
        }
        border.color: "#50f59e0b"
        Cover { x: 22; y: 22; width: 222; height: 222; radius: 18 }
        Caps { x: 272; y: 34; width: 400; elide: Text.ElideRight; color: root.amberHi; text: root.player ? root.player.identity.toUpperCase() : "NOTHING PLAYING" }
        Label { x: 272; y: 58; width: 404; elide: Text.ElideRight; text: root.track !== "" ? root.track : "Play something"; font.pixelSize: 25; font.weight: Font.Bold }
        Label { x: 272; y: 96; width: 404; elide: Text.ElideRight; color: "#c9bfae"; font.pixelSize: 13
                text: root.artist + (root.album !== "" ? "  •  " + root.album : "") }
        // wavy progress line
        HiCanvas {
            id: wave
            x: 272; y: 128; width: 404; height: 28
            property real frac: root.len > 0 ? Math.max(0, Math.min(1, root.pos / root.len)) : 0
            property real phase: 0
            onFracChanged: requestPaint()
            onPhaseChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onDraw: (c, width, height) => {
                const mid = height / 2, x = 2 + (width - 4) * frac
                c.lineCap = "round"
                c.lineWidth = 3; c.strokeStyle = "#33ffffff"
                c.beginPath(); c.moveTo(x + 6, mid); c.lineTo(width - 2, mid); c.stroke()
                c.strokeStyle = "#f59e0b"
                c.beginPath(); c.moveTo(2, mid)
                for (let i = 2; i <= x; i += 2) c.lineTo(i, mid + 3.4 * Math.sin(i / 5 + phase))
                c.stroke()
                c.lineWidth = 3.5; c.strokeStyle = "#fde68a"
                c.beginPath(); c.moveTo(x, mid - 9); c.lineTo(x, mid + 9); c.stroke()
            }
            MouseArea { anchors.fill: parent; onClicked: mouse => root.seek(mouse.x / width) }
            Timer {
                running: wave.visible && root.expanded && root.page === 1 && root.playing
                interval: 60; repeat: true
                onTriggered: wave.phase -= 0.3
            }
        }
        Label { x: 272; y: 160; text: root.mmss(root.pos); color: "#c9bfae"; font.pixelSize: 10 }
        Label { x: 676 - width; y: 160; text: root.mmss(root.len); color: "#c9bfae"; font.pixelSize: 10 }
        Row {
            x: 272 + (404 - width) / 2; y: 188; spacing: 22
            IconButton {
                y: 10; width: 34; height: 34; icon: "shuffle"; iconSize: 17
                tint: root.player && root.player.shuffle ? root.amber : root.gray
                onClicked: if (root.player && root.player.shuffleSupported) root.player.shuffle = !root.player.shuffle
            }
            IconButton { y: 8; width: 38; height: 38; icon: "prev"; iconSize: 19; onClicked: if (root.player) root.player.previous() }
            IconButton { width: 54; height: 54; solid: true; icon: root.playing ? "pause" : "play"; iconSize: 22; onClicked: if (root.player) root.player.togglePlaying() }
            IconButton { y: 8; width: 38; height: 38; icon: "next"; iconSize: 19; onClicked: if (root.player) root.player.next() }
            IconButton {
                y: 10; width: 34; height: 34; icon: "repeat"; iconSize: 17
                tint: root.player && root.player.loopState !== MprisLoopState.None ? root.amber : root.gray
                onClicked: {
                    const p = root.player
                    if (!p || !p.loopSupported) return
                    p.loopState = p.loopState === MprisLoopState.None ? MprisLoopState.Playlist
                                : p.loopState === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None
                }
            }
        }
    }

    component SystemPage: Item {
        Card {
            width: 418; height: 266
            Row {
                anchors.centerIn: parent; spacing: 14
                Gauge { value: root.cpu; icon: "cpu"; title: "CPU"; sub: root.threads + " threads" }
                Gauge { value: root.gpu; icon: "gpu"; title: "GPU"; sub: "3D engine" }
                Gauge { value: root.memPct; icon: "ram"; title: "Memory"; sub: (root.memUsed / 1048576).toFixed(1) + " GB of " + (root.memTotal / 1048576).toFixed(1) + " GB" }
            }
        }
        Card {
            x: 428; width: 272; height: 266
            Caps { x: 14; y: 14; text: "TOP PROCESSES" }
            IconButton { x: 236; y: 7; width: 28; height: 28; icon: "chart"; iconSize: 13; tint: root.gray; onClicked: root.run(["kitty", "btop"]) }
            Column {
                x: 14; y: 40; width: 244
                Label { visible: root.procs.length === 0; text: "Measuring…"; color: root.gray }
                Repeater {
                    model: root.procs
                    Item {
                        required property var modelData
                        width: 244; height: 36
                        Label { width: 180; elide: Text.ElideRight; text: modelData.name; font.pixelSize: 11; font.weight: Font.DemiBold }
                        Label { anchors.right: parent.right; text: modelData.cpu + "%"; font.pixelSize: 11; font.weight: Font.Bold }
                        Label { anchors.right: parent.right; y: 15; text: root.size(modelData.mem); color: root.gray; font.pixelSize: 9 }
                        Rectangle {
                            y: 24; width: 186; height: 2; radius: 1; color: "#22222c"
                            Rectangle { height: 2; radius: 1; color: root.amber; width: parent.width * Math.min(1, modelData.cpu / 100) }
                        }
                    }
                }
            }
        }
    }

    component NetworkPage: Item {
        id: np
        Card {
            width: 240; height: 266; clip: true
            // connection details
            Item {
                anchors.fill: parent
                visible: !root.netListOpen
                Glyph { x: 16; y: 16; name: "wifi"; size: 22; color: root.online ? root.amber : root.gray }
                Pill { x: parent.width - width - 14; y: 14; label: "Networks"; onClicked: { root.netListOpen = true; root.refreshNet() } }
                Label { x: 16; y: 52; width: 208; elide: Text.ElideRight; text: root.online ? (root.netName || "Connected") : "Not connected"; font.pixelSize: 19; font.weight: Font.Bold }
                Row {
                    x: 16; y: 86; spacing: 2
                    Repeater {
                        model: 4
                        Rectangle { required property int index; y: 12 - height; width: 3; height: 4 + index * 3; radius: 1
                                    color: root.netSignal > index * 25 ? root.amber : "#33ffffff" }
                    }
                    Label { x: 20; leftPadding: 6; text: root.netSignal + "% signal"; color: root.gray; font.pixelSize: 11 }
                }
                Caps { x: 16; y: 114; text: "LOCAL IP" }
                Label { x: 16; y: 129; text: root.netInfo.ip || "—" }
                Caps { x: 16; y: 158; text: "PUBLIC IP" }
                Label { x: 16; y: 173; width: 180; elide: Text.ElideRight; text: root.publicIp || "—" }
                IconButton { x: 200; y: 166; icon: "copy"; iconSize: 13; tint: root.gray; onClicked: if (root.publicIp) Quickshell.execDetached(["wl-copy", root.publicIp]) }
                Caps { x: 16; y: 204; text: "ADAPTER" }
                Label { x: 16; y: 219; text: (root.netInfo.kind || "—") + (root.netInfo.iface ? "  (" + root.netInfo.iface + ")" : "") }
                Label { x: 16; y: 239; visible: (root.netInfo.vpn || "") !== ""; text: "VPN active (" + (root.netInfo.vpn || "") + ")"; color: root.amber; font.pixelSize: 10 }
            }
            // network list
            Item {
                anchors.fill: parent
                visible: root.netListOpen
                Pill { x: 12; y: 12; label: "‹ Back"; onClicked: { root.netListOpen = false; root.netPickedSsid = "" } }
                Pill { x: parent.width - width - 12; y: 12; label: root.wifiOn ? "On" : "Off"; active: root.wifiOn; onClicked: root.netToggle() }
                Label { x: 14; y: 42; width: 212; elide: Text.ElideRight; text: root.netMessage; color: root.amber; font.pixelSize: 10 }
                ListView {
                    x: 8; y: 58; width: 224; height: root.netPickedSsid !== "" ? 134 : 200
                    clip: true; boundsBehavior: Flickable.StopAtBounds
                    model: root.wifiOn ? root.netList : []
                    delegate: Rectangle {
                        required property var modelData
                        width: 224; height: 32; radius: 10
                        color: row.containsMouse || root.netPickedSsid === modelData.ssid ? root.card2 : "transparent"
                        Glyph { visible: modelData.secure; x: 8; anchors.verticalCenter: parent.verticalCenter; name: "lock"; size: 11; color: root.gray }
                        Label { x: 26; width: 150; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; text: modelData.ssid; color: modelData.active ? root.amber : root.star }
                        Label { anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; text: modelData.signal + "%"; color: root.gray; font.pixelSize: 10 }
                        Press { id: row; onClicked: root.netPick(modelData) }
                    }
                }
                Column {
                    x: 12; y: 198; spacing: 6
                    visible: root.netPickedSsid !== ""
                    Field {
                        id: pass
                        width: 216; secret: true; hint: "Password"
                        onVisibleChanged: { input.text = ""; if (visible) input.forceActiveFocus() }
                        onAccepted: text => { if (text) root.netConnect(root.netPickedSsid, text) }
                    }
                    Pill { label: "Connect"; primary: true; onClicked: if (pass.input.text) root.netConnect(root.netPickedSsid, pass.input.text) }
                }
            }
        }
        Card {
            x: 250; width: 450; height: 266
            Caps { x: 16; y: 14; text: "THROUGHPUT" }
            Label { x: 16; y: 32; text: "↑ " + root.rate(root.txRate); font.pixelSize: 18; font.weight: Font.Bold; color: "#b9b9c6" }
            Label { x: 168; y: 32; text: "↓ " + root.rate(root.rxRate); font.pixelSize: 18; font.weight: Font.Bold; color: root.amber }
            Caps { x: 434 - width; y: 14; text: "LATENCY" }
            Label { x: 434 - width; y: 30; text: root.latency < 0 ? "-- ms" : Math.round(root.latency) + " ms"; font.pixelSize: 20; font.weight: Font.Bold }
            Label { x: 434 - width; y: 58; text: root.jitter < 0 ? "" : "± " + Math.round(root.jitter) + " ms jitter"; color: root.gray; font.pixelSize: 10 }
            Spark { x: 16; y: 90; width: 418; height: 146; values: root.rxHist; second: root.txHist; floor: 10240 }
            Label { x: 434 - width; y: 242; text: "60 s"; color: root.dim; font.pixelSize: 9 }
        }
    }

    component NotesPage: Item {
        Caps { x: 4; y: 6; text: root.notes.length > 0 ? "NOTIFICATIONS  " + root.notes.length : "NOTIFICATIONS" }
        Row {
            anchors.right: parent.right; spacing: 6
            Pill { label: root.dnd ? "Quiet: on" : "Quiet: off"; active: root.dnd; onClicked: root.dnd = !root.dnd }
            Pill { label: "Clear"; visible: root.notes.length > 0; onClicked: root.clearNotes() }
        }
        Column {
            anchors.centerIn: parent; spacing: 10; visible: root.notes.length === 0
            BlackHole { anchors.horizontalCenter: parent.horizontalCenter; scale: 2; height: 40; clickable: false }
            Label { anchors.horizontalCenter: parent.horizontalCenter; text: "All quiet out here"; color: root.gray }
        }
        ListView {
            y: 34; width: 700; height: 232
            spacing: 6; clip: true; boundsBehavior: Flickable.StopAtBounds
            model: root.notes.slice().reverse()
            delegate: Note { required property var modelData; width: 700; n: modelData }
        }
    }

    component ToolsPage: Item {
        id: tp
        Card {
            width: 700; height: 100
            Row {
                anchors.centerIn: parent; spacing: 32
                PowerButton { icon: "lock"; label: "Lock"; action: "lock" }
                PowerButton { icon: "moon"; label: "Sleep"; action: "sleep" }
                PowerButton { icon: "logout"; label: "Sign out"; action: "logout" }
                PowerButton { icon: "reboot"; label: "Restart"; action: "reboot" }
                PowerButton { icon: "power"; label: "Shut down"; action: "off" }
            }
        }
        Card {
            y: 110; width: 360; height: 156; clip: true
            Row {
                x: 12; y: 10; spacing: 12
                Repeater {
                    model: ["TIMER", "STOPWATCH", "FOCUS", "ALARM", "TO-DO", "SERVERS"]
                    Item {
                        required property var modelData
                        required property int index
                        width: tabText.implicitWidth; height: 20
                        Caps { id: tabText; text: modelData; font.letterSpacing: 0.6; color: root.tool === index ? root.star : root.dim }
                        Rectangle { y: 17; width: parent.width; height: 2; radius: 1; color: root.amber; visible: root.tool === index }
                        MouseArea { anchors.fill: parent; anchors.margins: -5; cursorShape: Qt.PointingHandCursor; onClicked: root.tool = index }
                    }
                }
            }
            // timer
            Item {
                y: 36; width: 360; height: 120; visible: root.tool === 0
                Label { x: 14; y: 8; visible: root.timerEnd > 0; text: root.clockText(root.timerEnd - root.now); font.pixelSize: 40; font.weight: Font.DemiBold }
                Row {
                    x: 14; y: 12; spacing: 4; visible: root.timerEnd === 0
                    Spin { value: root.timerMin; max: 180; onChanged: v => root.timerMin = Math.max(1, v) }
                    Label { y: 16; text: "min"; color: root.gray }
                }
                Row {
                    x: 14; y: 76; spacing: 6; visible: root.timerEnd === 0
                    Repeater { model: [5, 10, 25, 45]; Pill { required property var modelData; label: modelData + "m"; active: root.timerMin === modelData; onClicked: root.timerMin = modelData } }
                }
                Pill { x: 346 - width; y: 76; primary: true; label: root.timerEnd > 0 ? "Cancel" : "Start"
                       onClicked: { if (root.timerEnd > 0) root.timerEnd = 0; else { root.now = Date.now(); root.timerEnd = root.now + root.timerMin * 60000 } } }
            }
            // stopwatch
            Item {
                y: 36; width: 360; height: 120; visible: root.tool === 1
                readonly property real total: root.swAcc + (root.swStart > 0 ? Math.max(0, root.now - root.swStart) : 0)
                Label { x: 14; y: 12; font.pixelSize: 40; font.weight: Font.DemiBold
                        text: String(Math.floor(parent.total / 60000)).padStart(2, "0") + ":" + String(Math.floor(parent.total / 1000) % 60).padStart(2, "0") + "." + Math.floor(parent.total / 100) % 10 }
                Row {
                    x: 14; y: 76; spacing: 6
                    Pill { primary: true; label: root.swStart > 0 ? "Stop" : "Start"
                           onClicked: { const t = Date.now(); root.now = t; if (root.swStart > 0) { root.swAcc += t - root.swStart; root.swStart = 0 } else root.swStart = t } }
                    Pill { label: "Reset"; onClicked: { root.swStart = 0; root.swAcc = 0 } }
                }
            }
            // focus (25 / 5)
            Item {
                y: 36; width: 360; height: 120; visible: root.tool === 2
                Label { x: 14; y: 12; font.pixelSize: 40; font.weight: Font.DemiBold; text: root.focusEnd > 0 ? root.clockText(root.focusEnd - root.now) : "25:00" }
                Label { x: 160; y: 30; text: root.focusEnd === 0 ? "25 min work, 5 min break" : root.focusBreak ? "Break" : "Focus"; color: root.focusEnd > 0 ? root.amber : root.gray; font.pixelSize: 11 }
                Row {
                    x: 14; y: 76; spacing: 6
                    Pill { primary: true; label: root.focusEnd > 0 ? "Stop" : "Start focus"
                           onClicked: { root.focusBreak = false; root.now = Date.now(); root.focusEnd = root.focusEnd > 0 ? 0 : root.now + 25 * 60000 } }
                    Pill { label: root.dnd ? "Quiet: on" : "Quiet: off"; active: root.dnd; onClicked: root.dnd = !root.dnd }
                }
            }
            // alarm
            Item {
                y: 36; width: 360; height: 120; visible: root.tool === 3
                Row {
                    x: 16; y: 14; spacing: 6
                    Spin { value: root.alarmH; max: 23; onChanged: v => root.alarmH = v }
                    Label { text: ":"; font.pixelSize: 30; color: root.gray }
                    Spin { value: root.alarmM; max: 59; onChanged: v => root.alarmM = v }
                }
                Row {
                    x: 12; y: 66; spacing: 4
                    Pill { label: "+15m"; onClicked: root.presetIn(15) }
                    Pill { label: "+1h"; onClicked: root.presetIn(60) }
                    Pill { label: "09:00"; onClicked: { root.alarmH = 9; root.alarmM = 0 } }
                }
                Field { id: alarmLabel; x: 170; y: 4; width: 176; hint: "Label (optional)" }
                Row {
                    x: 170; y: 38; spacing: 6
                    Pill { width: 85; label: "One-off"; active: !root.alarmDaily; onClicked: root.alarmDaily = false }
                    Pill { width: 85; label: "Daily"; active: root.alarmDaily; onClicked: root.alarmDaily = true }
                }
                Pill { x: 170; y: 68; width: 176; label: "Set alarm"; primary: true; onClicked: { root.addAlarm(alarmLabel.input.text); alarmLabel.input.text = "" } }
                ListView {
                    x: 12; y: 98; width: 340; height: 20; orientation: ListView.Horizontal; spacing: 6; clip: true
                    model: root.alarms
                    delegate: Pill {
                        required property var modelData
                        required property int index
                        height: 18; label: Qt.formatDateTime(new Date(modelData.at), "HH:mm") + (modelData.daily ? " ↻" : "") + "  ×"
                        onClicked: root.removeAlarm(index)
                    }
                }
            }
            // to-do
            Item {
                y: 36; width: 360; height: 120; visible: root.tool === 4
                Field { x: 12; width: 336; hint: "Add a task, then press Enter"; onAccepted: text => { root.addTodo(text); input.text = "" } }
                ListView {
                    x: 12; y: 34; width: 336; height: 80; clip: true; boundsBehavior: Flickable.StopAtBounds
                    model: root.todos
                    delegate: Item {
                        required property var modelData
                        required property int index
                        width: 336; height: 24
                        Rectangle { y: 5; width: 14; height: 14; radius: 4; color: modelData.done ? root.amber : "transparent"; border.width: 1; border.color: root.amber
                                    Glyph { anchors.centerIn: parent; name: "check"; size: 11; color: "#140d02"; visible: modelData.done } }
                        Label { x: 22; width: 288; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; text: modelData.text
                                color: modelData.done ? root.dim : root.star; font.strikeout: modelData.done }
                        MouseArea { width: 306; height: 24; onClicked: root.flipTodo(index) }
                        IconButton { x: 312; y: 1; width: 22; height: 22; icon: "close"; iconSize: 10; tint: root.gray; onClicked: root.removeTodo(index) }
                    }
                }
            }
            // servers
            Item {
                y: 36; width: 360; height: 120; visible: root.tool === 5
                Label { x: 14; y: 14; width: 332; wrapMode: Text.Wrap; visible: root.servers.length === 0; color: root.gray; font.pixelSize: 11
                        text: "Add lines like  \"home 192.168.1.10 22\"  to\n~/.config/quickshell/island/servers" }
                ListView {
                    x: 14; y: 4; width: 332; height: 110; clip: true
                    model: root.servers
                    delegate: Item {
                        required property var modelData
                        width: 332; height: 24
                        Rectangle { y: 8; width: 8; height: 8; radius: 4; color: modelData.state === "up" ? root.camColor : modelData.state === "down" ? root.danger : root.dim }
                        Label { x: 18; anchors.verticalCenter: parent.verticalCenter; text: modelData.name }
                        Label { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: modelData.host + ":" + modelData.port; color: root.gray; font.pixelSize: 10 }
                    }
                }
            }
        }
        // right side
        Card {
            x: 370; y: 110; width: 196; height: 78; clip: true
            Glyph { x: 12; y: 12; name: "spaces"; size: 14; color: root.star }
            Label { x: 34; y: 11; text: "Workspaces"; font.pixelSize: 11; font.weight: Font.DemiBold }
            ListView {
                x: 12; y: 40; width: 172; height: 26; orientation: ListView.Horizontal; spacing: 6; clip: true
                model: root.workspaces
                delegate: Rectangle {
                    required property var modelData
                    width: 26; height: 26; radius: 8
                    color: modelData === root.activeWs ? root.amber : root.card2
                    Label { anchors.centerIn: parent; text: modelData; font.weight: Font.Bold; font.pixelSize: 11; color: modelData === root.activeWs ? "#140d02" : root.star }
                    Press { onClicked: root.gotoWs(modelData) }
                }
            }
        }
        Action { x: 576; y: 110; width: 124; height: 78; icon: "shot"; title: "Screenshot"; sub: "Pick a region"; onClicked: root.shot("area") }
        Action { x: 370; y: 198; width: 103; height: 68; icon: "dropper"; title: "Color"; sub: "Pick from screen"; onClicked: root.pickColor() }
        Action { x: 483; y: 198; width: 107; height: 68; icon: "dnd"; title: "Do not disturb"; sub: root.dnd ? "On" : "Off"; on: root.dnd; onClicked: root.dnd = !root.dnd }
        Action { x: 600; y: 198; width: 100; height: 68; icon: "gear"; title: "Settings"; sub: "Hyprland"; onClicked: root.openSettings() }
    }

    // ═════════ windows ═════════
    PanelWindow {
        visible: root.expanded
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "island-catcher"
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: root.expanded = false }
    }

    PanelWindow {
        id: panel
        anchors.top: true
        margins.top: root.cv("topMargin", 8)
        implicitWidth: 800
        implicitHeight: 320
        visible: root.cv("enabled", true) && ((!root.fullscreen || !root.cv("hideFullscreen", true)) || root.expanded || root.activity !== "" || root.popup !== null || root.micOn || root.camOn)
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "island"
        WlrLayershell.keyboardFocus: root.expanded && (root.netPickedSsid !== "" || (root.page === 5 && (root.tool === 3 || root.tool === 4)))
                                     ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        mask: Region { item: pill }

        Rectangle {
            id: pill
            anchors.horizontalCenter: parent.horizontalCenter
            width: root.expanded ? 776 : root.popup ? 440 : root.activity !== "" ? 340
                 : Math.max(210, idle.implicitWidth + (root.micOn || root.camOn ? 80 : 44))
            height: root.expanded ? 290 : root.popup ? popupCard.height + 8 : root.activity !== "" ? 44 : 34
            radius: root.expanded ? 28 : root.popup ? 24 : height / 2
            color: root.space
            border.width: root.cv("border", true) ? 1 : 0
            border.color: root.expanded || root.popup || root.activity !== "" ? "#80f59e0b" : "#66f59e0b"
            clip: true
            Behavior on width { NumberAnimation { duration: root.animMs(240); easing.type: Easing.OutCubic } }
            Behavior on height { NumberAnimation { duration: root.animMs(240); easing.type: Easing.OutCubic } }
            Behavior on radius { NumberAnimation { duration: root.animMs(240) } }

            MouseArea { anchors.fill: parent; onClicked: if (!root.expanded) root.openPage(root.alertText !== "" ? 5 : 0) }

            // idle
            Row {
                id: idle
                anchors.centerIn: parent; spacing: 10
                visible: !root.expanded && !root.popup && root.activity === ""
                BlackHole { anchors.verticalCenter: parent.verticalCenter }
                Label { visible: root.cv("showClock", true); text: Qt.formatDateTime(clock.date, root.cv("clock24", true) ? "HH:mm" : "h:mm AP"); color: root.amber; font.pixelSize: 13; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
                Label { visible: root.cv("showClock", true) && root.cv("showBattery", true); text: "•"; color: root.gray; anchors.verticalCenter: parent.verticalCenter }
                Glyph { visible: root.cv("showBattery", true); anchors.verticalCenter: parent.verticalCenter; name: root.unplugged ? "battery" : "bolt"; size: 14 }
                Label { visible: root.cv("showBattery", true); anchors.verticalCenter: parent.verticalCenter; text: root.pct + "%"; font.pixelSize: 13 }
                Label { visible: root.timerEnd > 0 || root.focusEnd > 0; anchors.verticalCenter: parent.verticalCenter; color: root.amberHi
                        text: root.clockText((root.timerEnd > 0 ? root.timerEnd : root.focusEnd) - root.now) }
                Cover { visible: root.playing; width: 22; height: 22; radius: 6; anchors.verticalCenter: parent.verticalCenter
                        MouseArea { anchors.fill: parent; onClicked: root.openPage(1) } }
                Row {
                    visible: root.unread > 0; spacing: 3; anchors.verticalCenter: parent.verticalCenter
                    Glyph { name: "bell"; size: 14; color: root.amber }
                    Label { text: root.unread; color: root.amber }
                }
                Glyph {
                    anchors.verticalCenter: parent.verticalCenter; name: "wifi"; size: 15; color: root.online ? root.amber : root.gray
                    MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: root.openPage(3) }
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.kbLayout !== ""
                    text: root.kbLayout
                    MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: root.cycleKb() }
                }
                Glyph {
                    anchors.verticalCenter: parent.verticalCenter; name: root.muted || root.vol <= 0 ? "mute" : "speaker"; size: 15
                    color: root.muted ? root.gray : root.amber
                    MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: root.show("volume") }
                }
            }
            // fingerprint
            Row {
                anchors.centerIn: parent; spacing: 8
                visible: !root.expanded && !root.popup && root.activity === "finger"
                FingerRing { phase: root.fingerState; anchors.verticalCenter: parent.verticalCenter }
                Label {
                    anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 13
                    text: root.fingerState === "match" ? "Verified" : root.fingerState === "nomatch" ? "Not recognized"
                        : root.fingerState === "retry" ? "Try again" : "Touch the sensor"
                }
            }
            // volume slider
            Slide {
                anchors.centerIn: parent
                width: parent.width - 40
                visible: !root.expanded && !root.popup && root.activity === "volume"
                icon: root.muted || root.vol <= 0 ? "mute" : "speaker"
                value: root.vol
                onPicked: v => { root.setVolume(v); root.show("volume") }
                onIconClicked: { root.toggleMute(); root.show("volume") }
            }
            // alarm / timer ringing
            Row {
                anchors.centerIn: parent; spacing: 12
                visible: !root.expanded && !root.popup && root.activity === "alert"
                Glyph { anchors.verticalCenter: parent.verticalCenter; name: "bell"; color: root.amber }
                Label { anchors.verticalCenter: parent.verticalCenter; text: root.alertText; width: Math.min(implicitWidth, 190); elide: Text.ElideRight; font.pixelSize: 13 }
                Pill { label: "Stop"; primary: true; onClicked: { root.stopAlert(); Quickshell.execDetached(["pkill", "-f", "alarm-clock-elapsed"]) } }
            }
            // other live activities
            Label {
                anchors.centerIn: parent
                width: parent.width - 64
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                font.pixelSize: 13
                visible: !root.expanded && !root.popup && ["bright", "power", "media", "mic", "cam"].indexOf(root.activity) >= 0
                text: root.activity === "bright" ? "Brightness  " + root.bright + "%"
                    : root.activity === "power" ? (root.unplugged ? "On battery  " : "Charging  ") + root.pct + "%"
                    : root.activity === "mic" ? "Microphone in use"
                    : root.activity === "cam" ? "Camera in use"
                    : "♪  " + root.track
            }
            Note {
                id: popupCard
                visible: !root.expanded && root.popup !== null
                anchors.horizontalCenter: parent.horizontalCenter
                y: 4; width: 420; big: true
                n: root.popup
            }
            // privacy dots
            Row {
                anchors.right: parent.right; anchors.rightMargin: root.expanded ? 22 : 14
                y: root.expanded || root.popup ? 4 : (parent.height - height) / 2
                spacing: 5; z: 5
                Rectangle { visible: root.camOn; width: 7; height: 7; radius: 4; color: root.camColor }
                Rectangle { visible: root.micOn; width: 7; height: 7; radius: 4; color: root.micColor }
            }

            // ───── expanded ─────
            Item {
                width: 776; height: 290
                anchors.horizontalCenter: parent.horizontalCenter
                visible: root.expanded
                opacity: root.expanded ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 200 } }

                // sidebar
                Column {
                    x: 12; anchors.verticalCenter: parent.verticalCenter; spacing: 6
                    Repeater {
                        model: [["grid", "Home"], ["note", "Music"], ["chart", "System"], ["wifi", "Network"], ["inbox", "Inbox"], ["tools", "Tools"]]
                        Item {
                            required property var modelData
                            required property int index
                            readonly property bool here: root.page === index
                            visible: root.cv("hiddenPages", []).indexOf(index) < 0
                            width: 40; height: 36
                            Rectangle { x: -4; anchors.verticalCenter: parent.verticalCenter; width: 3; height: 18; radius: 2; color: root.amber; visible: parent.here }
                            Rectangle { anchors.centerIn: parent; width: 34; height: 34; radius: 11; color: parent.here ? "#26f59e0b" : side.containsMouse ? "#1affffff" : "transparent" }
                            Glyph { anchors.centerIn: parent; name: modelData[0]; size: 18; color: parent.here ? root.amber : root.gray }
                            Rectangle { visible: index === 4 && root.notes.length > 0 && !parent.here; x: 27; y: 7; width: 6; height: 6; radius: 3; color: root.amber }
                            Press { id: side; onClicked: root.page = index }
                        }
                    }
                }
                Item {
                    x: 64; y: 12; width: 700; height: 266
                    HomePage { anchors.fill: parent; visible: root.page === 0 }
                    MusicPage { anchors.fill: parent; visible: root.page === 1 }
                    SystemPage { anchors.fill: parent; visible: root.page === 2 }
                    NetworkPage { anchors.fill: parent; visible: root.page === 3 }
                    NotesPage { anchors.fill: parent; visible: root.page === 4 }
                    ToolsPage { anchors.fill: parent; visible: root.page === 5 }
                }
                // ringing banner inside the open island
                Rectangle {
                    visible: root.alertText !== ""
                    anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 10
                    width: alertRow.implicitWidth + 28; height: 36; radius: 18; color: "#2a1d08"; border.width: 1; border.color: root.amber
                    Row {
                        id: alertRow
                        anchors.centerIn: parent; spacing: 12
                        Label { anchors.verticalCenter: parent.verticalCenter; text: root.alertText; font.weight: Font.Bold }
                        Pill { label: "Stop"; primary: true; onClicked: { root.stopAlert(); Quickshell.execDetached(["pkill", "-f", "alarm-clock-elapsed"]) } }
                    }
                }
            }
        }
    }
}
