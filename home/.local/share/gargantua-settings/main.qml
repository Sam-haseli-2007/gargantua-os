import QtQuick
import QtQuick.Window

Window {
    id: win
    visible: true
    width: 1120; height: 740
    minimumWidth: 820; minimumHeight: 520
    color: "transparent"
    flags: Qt.Window | Qt.FramelessWindowHint
    title: "Settings"

    // ───────── theme ─────────
    readonly property color amber: "#f59e0b"
    readonly property color amberHi: "#fbbf24"
    readonly property color star: "#f3f4f6"
    readonly property color gray: "#9ca3af"
    readonly property color dim: "#6b7280"
    readonly property color line: "#1fffffff"
    readonly property color card: "#0fffffff"
    readonly property color danger: "#ef4444"
    readonly property string uiFont: {
        const have = Qt.fontFamilies()
        const want = ["Outfit", "Inter", "Lexend", "Cantarell", "Noto Sans", "DejaVu Sans"]
        for (let i = 0; i < want.length; i++) if (have.indexOf(want[i]) >= 0) return want[i]
        return "sans-serif"
    }
    readonly property bool maxed: visibility === Window.Maximized || visibility === Window.FullScreen

    // ───────── state ─────────
    readonly property var pages: [
        { id: "overview", name: "Overview", icon: "info", ready: true, kw: "about system hardware cpu ram memory disk battery uptime kernel" },
        { id: "power", name: "Power & Sleep", icon: "moon", ready: true, kw: "sleep suspend lid shutdown shut down restart timer schedule wake idle lock screen off battery dim brightness power button" },
        { id: "apps", name: "Apps & Tools", icon: "apps", ready: false, kw: "install uninstall packages tools apt flatpak clutter cleanup unused default apps startup",
          soon: ["See every tool you installed, with size and last use", "Install for a task, remove it when the task is done", "Deep clean: configs, caches, orphan packages", "Snapshot before big changes"] },
        { id: "performance", name: "Performance", icon: "chip", ready: true, kw: "memory ram swap zram earlyoom process kill performance cpu temperature power profile battery swappiness" },
        { id: "users", name: "Users & Security", icon: "user", ready: true, kw: "user name password fingerprint account login firewall security finger display name" },
        { id: "shell", name: "Desktop Shell", icon: "island", ready: true, kw: "island dynamic taskbar dock panel bar menu bar macos overview hot corner workspaces activities expose",
          roadmap: "" },
        { id: "appearance", name: "Appearance", icon: "brush", ready: true, kw: "wallpaper background lock screen login theme color font",
          soon: ["Desktop wallpaper", "Lock screen background", "Login screen background (later)", "Accent color, island and launcher options"] },
        { id: "network", name: "Network & VPN", icon: "wifi", ready: true, kw: "wifi bluetooth vpn dns proxy hotspot ethernet",
          soon: ["Wi-Fi, Bluetooth, hotspot", "VPN list with on / off", "DNS and proxy"] },
        { id: "display", name: "Display & Sound", icon: "screen", ready: true, kw: "display monitor resolution scale night light sound volume microphone output",
          soon: ["Brightness, resolution, scale, night light", "Audio devices and per-app volume"] },
        { id: "input", name: "Input", icon: "key", ready: true, kw: "keyboard touchpad mouse shortcuts layout language gestures scroll",
          soon: ["Layouts and language switch key", "Touchpad speed, scroll, gestures", "Shortcut editor"] }
    ]
    property string page: "overview"
    property string query: ""
    property var dlg: null
    property var pop: null
    property string toastMsg: ""
    property bool toastBad: false
    property var caps: ({})
    property var ov: ({})
    property var idle: ({ battery: {}, ac: {} })
    property var idleInfo: ({ managed: false, foreign: false, running: false })
    property var sys: ({})
    property var sysSaved: ({})
    property var sched: []
    property var running: []
    property var wake: ({ enabled: false, time: "07:00" })
    property string wakeTime: "07:00"
    property int nowTick: 0
    property var perf: ({ mem: {}, procs: [], load: ["0", "0", "0"], cpu: 0, temp: 0, gov: "" })
    property var perfSet: ({ zram: {}, oom: {}, profile: { profiles: [] }, swappiness: 60 })
    property string perfSort: "mem"
    property var sh: ({ island: { cfg: {}, installed: true, patched: true, running: true }, dock: { cfg: {}, installed: true, running: false, pinned: [] }, overview: { cfg: {}, quickshell: true, installed: true, running: false } })
    property var kb: ({ cfg: {}, quickshell: true, running: false })
    property var an: ({ cfg: { style: "off", trail: false }, kitty: true, hyprctl: true })
    property var allApps: []
    property var inp: ({ ok: true, s: { layouts: ["us"], switch: "", repeat_rate: 25, repeat_delay: 600, natural: false, tap: false, dwt: false, sens: 0, accel: "adaptive", left_handed: false, cursor_size: 24, cursor_theme: "", hide_typing: false }, layoutList: [], switchList: [], cursorThemes: [] })
    property var net: ({ ok: true, devices: [], vpns: [], primary: null, wifi: { present: false, on: false, nets: [] } })
    property bool netBusy: false
    property var dp: ({ monitors: [], brightness: null, night: {}, audio: { sinks: [], sources: [] }, hyprland: true })
    property var ap: ({ wall: {}, lock: {}, groups: [], backend: "", lockInfo: {} })
    property var acct: ({ user: "", full: "", fp: { fingers: [] }, pam: {}, fw: [] })
    property string nameEdit: ""
    readonly property var allFingers: ["right-index-finger", "right-thumb", "right-middle-finger", "right-ring-finger", "right-little-finger", "left-index-finger", "left-thumb", "left-middle-finger", "left-ring-finger", "left-little-finger"]
    readonly property var curPage: { for (let i = 0; i < pages.length; i++) if (pages[i].id === page) return pages[i]; return pages[0] }
    readonly property bool sysDirty: JSON.stringify(sys) !== JSON.stringify(sysSaved)
    readonly property var quick: { nowTick; for (let i = 0; i < sched.length; i++) if (sched[i].quick) return sched[i]; return null }

    function toast(msg, bad) { toastMsg = msg; toastBad = !!bad; toastT.restart() }
    function fmtDur(sec) {
        sec = Math.max(0, Math.round(sec))
        const d = Math.floor(sec / 86400), h = Math.floor(sec % 86400 / 3600), m = Math.floor(sec % 3600 / 60)
        if (d > 0) return d + " d " + h + " h"
        if (h > 0) return h + " h " + m + " min"
        if (m > 0) return m + " min"
        return sec + " s"
    }
    function human(n) {
        const u = ["B", "KB", "MB", "GB", "TB"]; let i = 0
        while (n >= 1024 && i < 4) { n /= 1024; i++ }
        return n.toFixed(i >= 3 ? 1 : 0) + " " + u[i]
    }
    function pad(n) { return (n < 10 ? "0" : "") + n }
    function actionName(a) { return { poweroff: "Shut down", reboot: "Restart", suspend: "Sleep", lock: "Lock" }[a] || a }
    function actionIcon(a) { return { poweroff: "power", reboot: "reboot", suspend: "moon", lock: "lock" }[a] || "clock" }
    function repeatText(e) {
        if (e.kind === "once") return "Once"
        if (e.kind === "daily") return "Every day at " + e.time
        if (e.kind === "weekdays") return "Weekdays at " + e.time
        const n = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        return (e.days || []).map(i => n[i]).join(", ") + " at " + e.time
    }
    function nextText(e) {
        if (!e.enabled) return "Off"
        if (!e.next) return "—"
        nowTick
        const d = new Date(e.next * 1000), diff = e.next - Date.now() / 1000
        if (diff < 3600 * 20) return "in " + fmtDur(diff)
        return Qt.formatDateTime(d, "ddd d MMM, HH:mm")
    }
    function reload() {
        caps = backend.capabilities()
        ov = backend.overview()
        const ic = backend.idleConfig(); idle = ic.cfg; idleInfo = ic
        const sp = backend.systemPower(); sys = JSON.parse(JSON.stringify(sp)); sysSaved = JSON.parse(JSON.stringify(sp))
        wake = backend.wakeInfo(); wakeTime = wake.time
        refreshSched()
    }
    function refreshSched() { sched = backend.schedules(); running = backend.runningSchedules() }
    function applyIdleNow() { backend.applyIdle(idle) }
    function setIdle(src, key, v) {
        const c = JSON.parse(JSON.stringify(idle)); c[src][key] = v; idle = c
        idleDebounce.restart()
    }
    function fingerName(f) { const t = f.replace(/-/g, " "); return t.charAt(0).toUpperCase() + t.slice(1) }
    function nearestDim(v) { const o = [0, 0.15, 0.3, 0.5]; let b = 0; for (const x of o) if (Math.abs(x - (v || 0)) < Math.abs(b - (v || 0))) b = x; return b }
    function nearestTemp(v) { const o = [5000, 4000, 3200]; let b = 4000; for (const x of o) if (Math.abs(x - (v || 4000)) < Math.abs(b - (v || 4000))) b = x; return b }
    function reloadSh() { sh = backend.shellInfo() }
    function setIsland(k, v) { const d = {}; d[k] = v; const r = backend.islandSet(d); if (!r.ok) toast(r.msg, true); reloadSh() }
    function setOv(k, v) { const d = {}; d[k] = v; backend.overviewSet(d) }
    function setDock(k, v) { const d = {}; d[k] = v; backend.dockSet(d) }
    function toggleIslandPage(i) {
        let h = (sh.island.cfg.hiddenPages || []).slice(); const j = h.indexOf(i)
        if (j >= 0) h.splice(j, 1); else h.push(i)
        setIsland("hiddenPages", h)
    }
    function removePinned(id) { backend.pinnedSet(sh.dock.pinned.map(p => p.id).filter(x => x !== id)); reloadSh() }
    function addPinned(id) {
        const ids = sh.dock.pinned.map(p => p.id); if (ids.indexOf(id) < 0) ids.push(id)
        backend.pinnedSet(ids); dlg = null; reloadSh()
    }
    function reloadInp() { inp = backend.inputInfo(); kb = backend.kbosdInfo() }
    function setKb(k, v) { const d = {}; d[k] = v; backend.kbosdSet(d) }
    function setInp(k, v) {
        const s = Object.assign({}, inp.s); s[k] = v
        const r = backend.applyInput(s)
        if (!r.ok) toast(r.msg, true)
        reloadInp()
    }
    function toggleLayout(code) {
        let l = inp.s.layouts.slice(); const i = l.indexOf(code)
        if (i >= 0) { if (l.length === 1) return; l.splice(i, 1) } else { if (l.length >= 4) { toast("Up to four layouts", true); return } l.push(code) }
        setInp("layouts", l)
    }
    function reloadNet() { net = backend.netInfo() }
    function dnsLabel(m) { return { auto: "Automatic", cloudflare: "Cloudflare", google: "Google", quad9: "Quad9", custom: "Custom" }[m] || m }
    function wifiConnect(n) {
        if (n.secure && !n.saved) { dlg = { kind: "wifipw", ssid: n.ssid }; return }
        netBusy = true; backend.wifiConnect(n.ssid, "")
    }
    function reloadDp() { dp = backend.displayInfo() }
    function resItems(m) { return m.resolutions.map(r => ({ label: r.replace("x", " \u00d7 "), value: r })) }
    function rateItems(m, res) { return ((m.rates || {})[res] || []).map(r => ({ label: (Math.round(r * 100) / 100) + " Hz", value: r })) }
    readonly property var scaleItems: [{ label: "100%", value: 1 }, { label: "125%", value: 1.25 }, { label: "150%", value: 1.5 }, { label: "175%", value: 1.75 }, { label: "200%", value: 2 }]
    function devItems(l) { return l.map(d => ({ label: d.desc, value: d.name })) }
    function devOf(l, n) { for (const d of l) if (d.name === n) return d; return l.length ? l[0] : null }
    function applyDisplay(prev, res, rate, scale) {
        const r = backend.applyMonitor(prev.name, res, rate, scale)
        if (!r.ok) { toast(r.msg, true); return }
        dlg = { kind: "keepdisp", prev: prev, cur: { name: prev.name, res: res, rate: rate, scale: scale }, left: 15 }
    }
    function keepDisplay() { const c = dlg.cur; backend.keepMonitor(c.name, c.res, c.rate, c.scale); dlg = null; toast("Display settings saved"); reloadDp() }
    function revertDisplay() { const p = dlg.prev; backend.applyMonitor(p.name, p.res, p.rate, p.scale); dlg = null; toast("Reverted to the previous display settings"); reloadDp() }
    function reloadAp() { ap = backend.appearanceInfo(); an = backend.animInfo() }
    function setAnim(k, v) { const d = {}; d[k] = v; const r = backend.animSet(d); if (!r.ok) toast(r.msg, true); reloadAp() }
    function baseName(p) { return p ? p.split("/").pop().replace(/-[0-9a-f]{8}(\.\w+)$/, "$1") : "" }
    function fileUrl(p) { return p ? encodeURI("file://" + p).replace(/#/g, "%23") : "" }
    function pickImage(target) { dlg = { kind: "imgpick", target: target }; browseTo("") }
    property var br: ({ path: "", parent: "", dirs: [], images: [], places: [], error: "" })
    function browseTo(p) { br = backend.browseDir(p) }
    function imagePicked(target, url) {
        const r = backend.addImage(url)
        if (!r.ok) { toast(r.msg, true); return }
        if (target === "wall") backend.setWallpaper(r.path); else backend.setLockImage(r.path)
    }
    function reloadAcct() { acct = backend.accountInfo(); nameEdit = acct.full }
    function refreshPerf() { perf = backend.perf(perfSort) }
    function reloadPerfSet() { perfSet = backend.perfSettings() }
    function openPage(id) { page = id; query = ""; if (id === "power") refreshSched(); if (id === "performance") { reloadPerfSet(); refreshPerf() }; if (id === "users") reloadAcct(); if (id === "appearance") reloadAp(); if (id === "display") reloadDp(); if (id === "network") reloadNet(); if (id === "input") reloadInp(); if (id === "shell") reloadSh() }
    function openSelect(item, items, cur, pick) {
        const p = item.mapToItem(null, 0, item.height + 6)
        const h = items.length * 38 + 12
        let y = p.y; if (y + h > win.height - 12) y = item.mapToItem(null, 0, -h - 6).y
        pop = { x: Math.min(p.x, win.width - 230), y: y, w: Math.max(item.width, 190), items: items, cur: cur, pick: pick }
    }
    Component.onCompleted: {
        reload()
        if (startPage !== "") {
            const parts = startPage.split(":")
            openPage(parts[0])
            if (parts[1] === "new") dlg = { kind: "sched", action: "poweroff", rep: "daily", h: 23, m: 30, days: [0, 1, 2, 3, 4], warn: true }
        }
    }
    Connections {
        target: backend
        function onTaskDone(name, ok, msg) {
            toast(msg, !ok)
            if (name === "idle") idleInfo = backend.idleConfig()
            if (name === "power") { sysSaved = JSON.parse(JSON.stringify(sys)) }
            if (name === "wake") { wake = backend.wakeInfo(); wakeTime = wake.time }
            if (name === "perf") reloadPerfSet()
            if (name === "account") reloadAcct()
            if (name === "appear") reloadAp()
            if (name === "display") reloadDp()
            if (name === "shell") reloadSh()
            if (name === "kbosd") reloadInp()
            if (name === "net") { netBusy = false; reloadNet() }
            if (name === "netcheck") netBusy = false
            if (name === "fw") { if (ok && win.page === "users") win.dlg = { kind: "fwreport", text: backend.fwReport() }; reloadAcct() }
        }
    }
    Connections {
        target: backend
        function onFpEvent(ev, text, n) {
            if (!win.dlg || win.dlg.kind !== "enroll") return
            const d = Object.assign({}, win.dlg); d.msg = text; d.passed = n
            d.state = ev === "done" ? "done" : (ev === "failed" ? "failed" : "running")
            win.dlg = d
            if (ev === "done") { win.reloadAcct(); win.toast("Fingerprint added") }
        }
    }
    Timer { id: toastT; interval: 3800; onTriggered: win.toastMsg = "" }
    Timer { id: idleDebounce; interval: 700; onTriggered: win.applyIdleNow() }
    Timer { interval: 1000; running: win.visible; repeat: true; onTriggered: win.nowTick++ }
    Timer { interval: 2000; running: win.visible && win.page === "performance"; repeat: true; onTriggered: win.refreshPerf() }
    Timer { interval: 3000; running: win.visible && win.page === "power"; repeat: true; onTriggered: win.refreshSched() }

    // ───────── building blocks ─────────
    component HiCanvas: Item {
        id: hc
        property real k: 3
        signal draw(var c, real w, real h)
        function requestPaint() { cv.requestPaint() }
        Canvas {
            id: cv
            width: Math.max(1, hc.width * hc.k); height: Math.max(1, hc.height * hc.k)
            scale: 1 / hc.k; transformOrigin: Item.TopLeft
            smooth: true; renderTarget: Canvas.FramebufferObject
            onPaint: { const c = getContext("2d"); c.reset(); c.scale(hc.k, hc.k); hc.draw(c, hc.width, hc.height) }
            onWidthChanged: requestPaint(); onHeightChanged: requestPaint()
        }
    }
    component Label: Text {
        color: win.star; font.family: win.uiFont; font.pixelSize: 13
        textFormat: Text.PlainText; renderType: Text.QtRendering
    }
    component Glyph: HiCanvas {
        id: g
        property string name: ""
        property color color: win.gray
        property real size: 18
        width: size; height: size
        onNameChanged: requestPaint(); onColorChanged: requestPaint()
        onDraw: (c, w, h) => {
            c.scale(w / 24, h / 24)
            c.lineWidth = 1.75; c.lineCap = "round"; c.lineJoin = "round"; c.strokeStyle = color; c.fillStyle = color
            const P = (d, f) => { c.beginPath(); c.path = d; if (f) c.fill(); c.stroke() }
            const R = (x, y, ww, hh, r) => { c.beginPath(); c.roundedRect(x, y, ww, hh, r, r); c.stroke() }
            const C = (x, y, r, f) => { c.beginPath(); c.arc(x, y, r, 0, 2 * Math.PI); if (f) c.fill(); else c.stroke() }
            switch (name) {
            case "info": C(12, 12, 9.5, false); P("M12 11v6"); C(12, 7.6, 0.9, true); break
            case "moon": P("M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9z"); break
            case "island": R(2.5, 8, 19, 8, 4); C(8, 12, 1.3, true); break
            case "dock": R(2.5, 12, 19, 7.5, 3); R(6, 4.5, 4, 4, 1); R(14, 4.5, 4, 4, 1); break
            case "apps": R(3.5, 3.5, 7, 7, 1.6); R(13.5, 3.5, 7, 7, 1.6); R(3.5, 13.5, 7, 7, 1.6); R(13.5, 13.5, 7, 7, 1.6); break
            case "chip": R(4.5, 4.5, 15, 15, 2.2); R(9, 9, 6, 6, 1); P("M9 2.5v2 M15 2.5v2 M9 19.5v2 M15 19.5v2 M2.5 9h2 M2.5 15h2 M19.5 9h2 M19.5 15h2"); break
            case "user": C(12, 8, 4, false); P("M4.5 20.5a7.5 7.5 0 0 1 15 0"); break
            case "brush": P("M9.5 14.5l7-7a2.1 2.1 0 0 1 3 3l-7 7"); P("M9.5 14.5c-2.2 0-4 1.8-4 4 0 1-.8 1.8-1.8 2 1 .8 2.4 1.2 3.800 1.200 2.500 0 4.500-2 4.500-4.500z"); break
            case "wifi": P("M2 8.8a15 15 0 0 1 20 0"); P("M5 12.9a10 10 0 0 1 14 0"); P("M8.5 16.4a5 5 0 0 1 7 0"); C(12, 20, 1.1, true); break
            case "screen": R(3, 4, 18, 12, 2); P("M9 20h6"); P("M12 16v4"); break
            case "folder": P("M3.5 7.5a2 2 0 0 1 2-2h4l2 2.2h7a2 2 0 0 1 2 2V17a2 2 0 0 1-2 2h-13a2 2 0 0 1-2-2z"); break
            case "pointer": P("M5.5 3.5l13 6.2-5.6 1.8-1.9 5.8z"); break
            case "sound": P("M4 9.5h3.5L12 5.5v13L7.5 14.5H4z"); P("M15.5 9a4.2 4.2 0 0 1 0 6"); P("M18 6.5a8 8 0 0 1 0 11"); break
            case "key": R(3, 6, 18, 12, 2.5); P("M7 10h.01 M11 10h.01 M15 10h.01 M7 14h10"); break
            case "power": P("M12 2v10"); P("M18.4 6.6a9 9 0 1 1-12.8 0"); break
            case "reboot": P("M21 12a9 9 0 1 1-9-9c2.5 0 4.9 1 6.7 2.7L21 8"); P("M21 3v5h-5"); break
            case "lock": R(3.5, 11, 17, 10.5, 2.5); P("M7.5 11V7a4.5 4.5 0 0 1 9 0v4"); break
            case "clock": C(12, 12, 9.5, false); P("M12 7v5l3.5 2"); break
            case "plus": P("M12 5v14 M5 12h14"); break
            case "trash": P("M4 7h16"); P("M9 7V4.5h6V7"); P("M6.5 7l1 13h9l1-13"); break
            case "close": P("M6 6l12 12 M18 6L6 18"); break
            case "check": P("M5 12.5l5 5L19 7"); break
            case "chev": P("M9 6l6 6-6 6"); break
            case "down": P("M6 9l6 6 6-6"); break
            case "up": P("M6 15l6-6 6 6"); break
            case "search": C(10.5, 10.5, 6, false); P("M15 15l5 5"); break
            case "battery": R(2, 7, 17, 10, 2.5); P("M22 11v2"); break
            case "sun": C(12, 12, 4, false); P("M12 2v2 M12 20v2 M4.9 4.9l1.4 1.4 M17.7 17.7l1.4 1.4 M2 12h2 M20 12h2 M6.3 17.7l-1.4 1.4 M19.1 4.9l-1.4 1.4"); break
            case "bolt": P("M13 2L4.5 13.5H12L11 22l8.500-11.500H12z"); break
            case "shield": P("M12 3l8 3v6c0 4.500-3.200 7.800-8 9-4.800-1.200-8-4.500-8-9V6z"); break
            case "dots": C(5.5, 12, 1.4, true); C(12, 12, 1.4, true); C(18.5, 12, 1.4, true); break
            }
        }
    }
    component Btn: Rectangle {
        id: b
        property string icon: ""
        property string label: ""
        property bool primary: false
        property bool danger: false
        property bool enabledX: true
        signal clicked()
        width: lab.implicitWidth + (icon !== "" ? 44 : 30); height: 36; radius: 12
        opacity: enabledX ? 1 : 0.4
        color: primary ? (m.containsMouse ? win.amberHi : win.amber) : danger ? (m.containsMouse ? "#dc2626" : "#b91c1c") : (m.containsMouse && enabledX ? "#26ffffff" : "#14ffffff")
        border.width: primary || danger ? 0 : 1; border.color: win.line
        Glyph { visible: b.icon !== ""; x: 12; anchors.verticalCenter: parent.verticalCenter; name: b.icon; size: 16; color: b.primary ? "#140d02" : win.star }
        Label { id: lab; x: b.icon !== "" ? 36 : 15; anchors.verticalCenter: parent.verticalCenter; text: b.label; font.weight: Font.DemiBold; color: b.primary ? "#140d02" : win.star }
        MouseArea { id: m; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (b.enabledX) b.clicked() }
    }
    component IconBtn: Rectangle {
        id: ib
        property string icon: ""
        property bool danger: false
        signal clicked()
        width: 34; height: 34; radius: 11
        color: m2.containsMouse ? (danger ? "#33ef4444" : "#22ffffff") : "transparent"
        Glyph { anchors.centerIn: parent; name: ib.icon; size: 17; color: ib.danger && m2.containsMouse ? win.danger : win.gray }
        MouseArea { id: m2; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ib.clicked() }
    }
    component Toggle: Rectangle {
        id: tg
        property bool on: false
        property bool enabledX: true
        signal toggled(bool v)
        width: 44; height: 26; radius: 13
        opacity: enabledX ? 1 : 0.4
        color: on ? win.amber : "#33ffffff"
        Behavior on color { ColorAnimation { duration: 140 } }
        Rectangle { y: 3; x: tg.on ? 21 : 3; width: 20; height: 20; radius: 10; color: tg.on ? "#140d02" : "#e5e7eb"; Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } } }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (tg.enabledX) tg.toggled(!tg.on) }
    }
    component Select: Rectangle {
        id: sel
        property var items: []
        property var value
        property bool enabledX: true
        property int minW: 150
        signal picked(var v)
        readonly property string text: {
            for (let i = 0; i < items.length; i++) if (items[i].value === value) return items[i].label
            if (typeof value === "number") return value >= 120 ? (value / 60).toString().replace(/(\.\d).*/, "$1") + " minutes" : value + " seconds"
            return ""
        }
        width: Math.max(minW, txt.implicitWidth + 50); height: 36; radius: 12
        opacity: enabledX ? 1 : 0.4
        color: sm.containsMouse && enabledX ? "#26ffffff" : "#16ffffff"; border.width: 1; border.color: win.line
        Label { id: txt; x: 14; anchors.verticalCenter: parent.verticalCenter; text: sel.text }
        Glyph { anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; name: "down"; size: 15 }
        MouseArea { id: sm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (sel.enabledX) win.openSelect(sel, sel.items, sel.value, v => sel.picked(v)) }
    }
    component Stepper: Rectangle {
        id: st
        property int value: 0
        property int max: 23
        signal changed(int v)
        width: 64; height: 70; radius: 14; color: "#16ffffff"; border.width: 1; border.color: win.line
        function bump(d) { let v = value + d; if (v > max) v = 0; if (v < 0) v = max; changed(v) }
        Glyph { x: (parent.width - width) / 2; y: 6; name: "up"; size: 14 }
        Label { anchors.centerIn: parent; text: win.pad(st.value); font.pixelSize: 24; font.weight: Font.DemiBold }
        Glyph { x: (parent.width - width) / 2; y: parent.height - 20; name: "down"; size: 14 }
        MouseArea { anchors.fill: parent; onWheel: w => st.bump(w.angleDelta.y > 0 ? 1 : -1); onClicked: m => st.bump(m.y < st.height / 2 ? 1 : -1); cursorShape: Qt.PointingHandCursor }
    }
    component TimeBox: Row {
        id: tb
        property int h: 7
        property int m: 0
        signal edited(int h, int m)
        spacing: 6
        Stepper { value: tb.h; max: 23; onChanged: v => tb.edited(v, tb.m) }
        Label { anchors.verticalCenter: parent.verticalCenter; text: ":"; font.pixelSize: 24; font.weight: Font.DemiBold }
        Stepper { value: tb.m; max: 59; onChanged: v => tb.edited(tb.h, v) }
    }
    component Field: Rectangle {
        id: fld
        property alias text: ti.text
        property string placeholder: ""
        property bool secret: false
        signal accepted()
        width: 260; height: 38; radius: 12; color: "#16ffffff"; border.width: 1; border.color: ti.activeFocus ? win.amber : win.line
        TextInput {
            id: ti; x: 14; width: parent.width - 28; anchors.verticalCenter: parent.verticalCenter
            color: win.star; font.family: win.uiFont; font.pixelSize: 14; clip: true; selectByMouse: true
            echoMode: fld.secret ? TextInput.Password : REDACTED
            onAccepted: fld.accepted()
            Label { visible: !ti.text && !ti.activeFocus; text: fld.placeholder; color: win.dim; font.pixelSize: 14 }
        }
        function clear() { ti.text = "" }
        function focusIt() { ti.forceActiveFocus() }
    }
    component Card: Rectangle {
        id: cd
        property string title: ""
        property string sub: ""
        property string icon: ""
        default property alias content: body.data
        property alias headerRight: hr.data
        width: parent ? parent.width : 600
        height: head.height + body.height + 22 + (title !== "" ? 6 : 0)
        radius: 20; color: win.card; border.width: 1; border.color: win.line
        Item {
            id: head
            x: 22; y: 18; width: parent.width - 44; height: cd.title !== "" ? (cd.sub !== "" ? 46 : 28) : 0
            visible: cd.title !== ""
            Glyph { visible: cd.icon !== ""; name: cd.icon; size: 20; color: win.amber; y: 3 }
            Label { x: cd.icon !== "" ? 32 : 0; text: cd.title; font.pixelSize: 16; font.weight: Font.DemiBold }
            Label { x: cd.icon !== "" ? 32 : 0; y: 24; visible: cd.sub !== ""; text: cd.sub; color: win.gray; font.pixelSize: 12 }
            Row { id: hr; anchors.right: parent.right; spacing: 8 }
        }
        Column { id: body; x: 22; y: head.y + head.height + (cd.title !== "" ? 6 : 0); width: parent.width - 44 }
    }
    component Slide: Item {
        id: sl
        property real value: 0           // 0..100
        property bool enabledX: true
        signal moved(real v)
        width: 220; height: 28; opacity: enabledX ? 1 : 0.4
        Rectangle { id: trk; x: 0; anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 6; radius: 3; color: "#26ffffff"
            Rectangle { width: Math.max(6, trk.width * sl.value / 100); height: 6; radius: 3; color: win.amber } }
        Rectangle { x: (sl.width - 18) * sl.value / 100; anchors.verticalCenter: parent.verticalCenter; width: 18; height: 18; radius: 9; color: "#f5f5f5"; border.width: 2; border.color: win.amber }
        MouseArea {
            anchors.fill: parent; cursorShape: Qt.PointingHandCursor; enabled: sl.enabledX
            function upd(mx) { const v = Math.round(Math.max(0, Math.min(100, (mx - 9) / (sl.width - 18) * 100))); sl.value = v; sl.moved(v) }
            onPressed: m => upd(m.x); onPositionChanged: m => { if (pressed) upd(m.x) }
        }
    }
    component Thumbs: Column {
        id: th
        property var groups: []
        property string cur: ""
        signal picked(string p)
        width: parent ? parent.width : 400
        spacing: 14
        Repeater {
            model: th.groups
            delegate: Column {
                required property var modelData
                width: th.width; spacing: 8
                Label { text: modelData.name.toUpperCase(); color: win.gray; font.pixelSize: 11; font.letterSpacing: 1 }
                Flow {
                    width: parent.width; spacing: 10
                    Repeater {
                        model: modelData.items
                        delegate: Rectangle {
                            required property string modelData
                            readonly property bool on: modelData === th.cur
                            width: 150; height: 96; radius: 12; color: "#10ffffff"
                            border.width: on ? 2 : 1; border.color: on ? win.amber : (tm.containsMouse ? "#66ffffff" : win.line)
                            Image {
                                anchors.fill: parent; anchors.margins: 4
                                source: win.fileUrl(parent.modelData); asynchronous: true; cache: false
                                sourceSize.width: 320; sourceSize.height: 200; fillMode: Image.PreserveAspectCrop
                            }
                            Rectangle { visible: parent.on; x: parent.width - 28; y: 8; width: 20; height: 20; radius: 10; color: win.amber
                                Glyph { anchors.centerIn: parent; name: "check"; size: 12; color: "#140d02" } }
                            MouseArea { id: tm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: th.picked(parent.modelData) }
                        }
                    }
                }
            }
        }
    }
    component Row2: Item {
        id: rw
        property string title: ""
        property string sub: ""
        property bool divider: true
        default property alias control: ctl.data
        width: parent ? parent.width : 400
        height: Math.max(56, sub !== "" ? 56 : 52)
        Rectangle { visible: rw.divider; width: parent.width; height: 1; color: win.line; y: 0 }
        Column {
            anchors.verticalCenter: parent.verticalCenter; spacing: 3; width: parent.width - ctl.width - 20
            Label { text: rw.title; font.pixelSize: 14; elide: Text.ElideRight; width: parent.width }
            Label { visible: rw.sub !== ""; text: rw.sub; color: win.gray; font.pixelSize: 12; width: parent.width; wrapMode: Text.WordWrap }
        }
        Row { id: ctl; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 8 }
    }

    readonly property var timeOpts: [
        { label: "Never", value: 0 }, { label: "30 seconds", value: 30 }, { label: "1 minute", value: 60 }, { label: "2 minutes", value: 120 },
        { label: "3 minutes", value: 180 }, { label: "5 minutes", value: 300 }, { label: "10 minutes", value: 600 }, { label: "15 minutes", value: 900 },
        { label: "30 minutes", value: 1800 }, { label: "1 hour", value: 3600 }, { label: "2 hours", value: 7200 }
    ]
    readonly property var lidOpts: [{ label: "Do nothing", value: "ignore" }, { label: "Sleep", value: "suspend" }, { label: "Lock", value: "lock" }, { label: "Shut down", value: "poweroff" }]
    readonly property var keyOpts: [{ label: "Do nothing", value: "ignore" }, { label: "Sleep", value: "suspend" }, { label: "Lock", value: "lock" }, { label: "Shut down", value: "poweroff" }]
    readonly property var actOpts: [{ label: "Shut down", value: "poweroff" }, { label: "Restart", value: "reboot" }, { label: "Sleep", value: "suspend" }, { label: "Lock", value: "lock" }]
    readonly property var sortOpts: [{ label: "Most memory", value: "mem" }, { label: "Most CPU", value: "cpu" }]
    readonly property var swapOpts: [{ label: "10 — keep apps in RAM", value: 10 }, { label: "30", value: 30 }, { label: "60 — default", value: 60 }, { label: "100 — swap eagerly", value: 100 }]
    readonly property var zramOpts: [{ label: "25% of RAM", value: 25 }, { label: "50% of RAM", value: 50 }, { label: "75% of RAM", value: 75 }, { label: "100% of RAM", value: 100 }]
    readonly property var repOpts: [{ label: "Once", value: "once" }, { label: "Every day", value: "daily" }, { label: "Weekdays", value: "weekdays" }, { label: "Custom days", value: "custom" }]

    // ═════════ window surface ═════════
    Rectangle {
        id: surface
        anchors.fill: parent
        radius: win.maxed ? 0 : 22
        color: "#eb0b0b11"
        border.width: win.maxed ? 0 : 1; border.color: "#2effffff"

        // ── sidebar ──
        Rectangle {
            id: side
            width: 262; height: parent.height; radius: surface.radius; color: "#a606060a"
            Rectangle { x: parent.width - 1; width: 1; height: parent.height; color: win.line }
            MouseArea { anchors.fill: parent; onPressed: win.startSystemMove(); onDoubleClicked: win.maxed ? win.showNormal() : win.showMaximized() }
            Row {
                x: 22; y: 22; spacing: 9
                Repeater {
                    model: [["#ff5f57", "x"], ["#febc2e", "-"], ["#28c840", "+"]]
                    Rectangle {
                        required property var modelData
                        width: 14; height: 14; radius: 7; color: modelData[0]; border.width: 1; border.color: "#33000000"
                        Label { anchors.centerIn: parent; text: modelData[1]; font.pixelSize: 10; font.bold: true; color: "#99000000"; visible: tl.containsMouse }
                        MouseArea { id: tl; anchors.fill: parent; anchors.margins: -2; hoverEnabled: true
                            onClicked: { if (modelData[1] === "x") win.close(); else if (modelData[1] === "-") win.showMinimized(); else win.maxed ? win.showNormal() : win.showMaximized() } }
                    }
                }
            }
            Rectangle {
                x: 14; y: 56; width: parent.width - 28; height: 38; radius: 13
                color: "#16ffffff"; border.width: 1; border.color: searchIn.activeFocus ? win.amber : win.line
                Glyph { x: 12; anchors.verticalCenter: parent.verticalCenter; name: "search"; size: 16 }
                TextInput {
                    id: searchIn; x: 38; width: parent.width - 52; anchors.verticalCenter: parent.verticalCenter
                    color: win.star; font.family: win.uiFont; font.pixelSize: 14; clip: true; selectByMouse: true
                    text: win.query; onTextChanged: win.query = text
                    Keys.onEscapePressed: { text = ""; focus = false }
                    Label { visible: !searchIn.text && !searchIn.activeFocus; text: "Search settings"; color: win.dim; font.pixelSize: 14 }
                }
            }
            Flickable {
                x: 0; y: 106; width: parent.width; height: parent.height - 118
                contentHeight: sideCol.height + 12; clip: true; boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: sideCol
                    x: 12; width: parent.width - 24; spacing: 3
                    Repeater {
                        model: win.pages.filter(p => win.query === "" || (p.name + " " + p.kw).toLowerCase().indexOf(win.query.toLowerCase()) >= 0)
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool cur: win.page === modelData.id
                            width: sideCol.width; height: 42; radius: 13
                            color: cur ? "#2ef59e0b" : (im.containsMouse ? "#14ffffff" : "transparent")
                            border.width: cur ? 1 : 0; border.color: "#55f59e0b"
                            Glyph { x: 13; anchors.verticalCenter: parent.verticalCenter; name: modelData.icon; size: 19; color: parent.cur ? win.amberHi : (modelData.ready ? win.star : win.dim) }
                            Label { x: 44; anchors.verticalCenter: parent.verticalCenter; text: modelData.name; font.pixelSize: 14; color: parent.cur ? win.amberHi : (modelData.ready ? win.star : win.gray); font.weight: parent.cur ? Font.DemiBold : Font.Normal }
                            Rectangle { visible: !modelData.ready; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; width: soon.implicitWidth + 14; height: 20; radius: 10; color: "#1affffff"
                                Label { id: soon; anchors.centerIn: parent; text: "Soon"; font.pixelSize: 10; color: win.gray } }
                            MouseArea { id: im; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.openPage(modelData.id) }
                        }
                    }
                    Label { visible: win.pages.filter(p => win.query === "" || (p.name + " " + p.kw).toLowerCase().indexOf(win.query.toLowerCase()) >= 0).length === 0; text: "Nothing found"; color: win.dim; leftPadding: 12; topPadding: 12 }
                }
            }
        }

        // ── content ──
        Item {
            id: content
            x: side.width; width: parent.width - side.width; height: parent.height
            MouseArea { width: parent.width; height: 56; onPressed: win.startSystemMove(); onDoubleClicked: win.maxed ? win.showNormal() : win.showMaximized() }

            Label { id: pageTitle; x: 36; y: 26; text: win.curPage.name; font.pixelSize: 26; font.weight: Font.DemiBold }

            Flickable {
                id: flick
                x: 0; y: 78; width: parent.width; height: parent.height - 78
                contentWidth: width; contentHeight: pageCol.height + 40
                clip: true; boundsBehavior: Flickable.StopAtBounds
                WheelHandler { onWheel: e => { flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, flick.contentY - e.angleDelta.y * 0.6)) } }

                // ───── OVERVIEW ─────
                Column {
                    id: pageCol
                    x: 36; width: Math.min(parent.width - 72, 800); spacing: 16
                    visible: true

                    Card {
                        visible: win.page === "overview"
                        height: 128
                        Item {
                            x: 0; y: 0; width: parent.width; height: 128
                            Rectangle { x: 0; y: 22; width: 70; height: 70; radius: 22; color: "#26f59e0b"; border.width: 1; border.color: "#55f59e0b"
                                Glyph { anchors.centerIn: parent; name: "screen"; size: 34; color: win.amberHi } }
                            Label { x: 90; y: 26; text: win.ov.host || ""; font.pixelSize: 24; font.weight: Font.DemiBold }
                            Label { x: 90; y: 58; text: win.ov.os || ""; color: win.gray; font.pixelSize: 14 }
                            Label { x: 90; y: 80; text: (win.ov.cpu || "") + (win.ov.threads ? "  ·  " + win.ov.threads + " threads" : ""); color: win.dim; font.pixelSize: 12 }
                        }
                    }
                    Flow {
                        visible: win.page === "overview"; width: parent.width; spacing: 14
                        Repeater {
                            model: [
                                { t: "Memory", icon: "chip", v: win.human(win.ov.ramUsed || 0) + " / " + win.human(win.ov.ramTotal || 0), p: (win.ov.ramUsed || 0) / Math.max(1, win.ov.ramTotal || 1) },
                                { t: "Swap", icon: "chip", v: (win.ov.swapTotal || 0) > 0 ? win.human(win.ov.swapUsed || 0) + " / " + win.human(win.ov.swapTotal) : "Not in use", p: (win.ov.swapUsed || 0) / Math.max(1, win.ov.swapTotal || 1) },
                                { t: "Storage", icon: "apps", v: win.human(win.ov.diskUsed || 0) + " / " + win.human(win.ov.diskTotal || 0), p: (win.ov.diskUsed || 0) / Math.max(1, win.ov.diskTotal || 1) },
                                { t: "Battery", icon: "battery", v: (win.ov.battery !== undefined && win.ov.battery >= 0) ? win.ov.battery + "%  " + (win.ov.batteryState || "") : "No battery", p: Math.max(0, win.ov.battery || 0) / 100 }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                width: (pageCol.width - 14) / 2; height: 108; radius: 20; color: win.card; border.width: 1; border.color: win.line
                                Glyph { x: 20; y: 18; name: modelData.icon; size: 18; color: win.amber }
                                Label { x: 48; y: 18; text: modelData.t; color: win.gray; font.pixelSize: 13 }
                                Label { x: 20; y: 46; text: modelData.v; font.pixelSize: 18; font.weight: Font.DemiBold }
                                Rectangle { x: 20; y: 84; width: parent.width - 40; height: 6; radius: 3; color: "#26ffffff"
                                    Rectangle { width: parent.width * Math.min(1, modelData.p); height: parent.height; radius: 3; color: modelData.p > 0.85 ? win.danger : win.amber } }
                            }
                        }
                    }
                    Card {
                        visible: win.page === "overview"; title: "System"
                        Repeater {
                            model: [["Kernel", win.ov.kernel || ""], ["Uptime", win.fmtDur(win.ov.uptime || 0)], ["Session", (win.ov.session || "—") + (win.ov.hyprland ? " · Hyprland" : "")]]
                            delegate: Row2 { required property var modelData; required property int index; title: modelData[0]; divider: index > 0; Label { text: modelData[1]; color: win.gray; font.pixelSize: 14 } }
                        }
                    }

                    // ───── POWER & SLEEP ─────
                    Rectangle {
                        visible: win.page === "power" && win.idleInfo.foreign
                        width: parent.width; height: 52; radius: 16; color: "#1af59e0b"; border.width: 1; border.color: "#55f59e0b"
                        Label { x: 18; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 36; wrapMode: Text.WordWrap; font.pixelSize: 12; color: win.amberHi
                            text: "An existing hypridle.conf was found. Changing a timer replaces it (a backup is kept as hypridle.conf.before-settings)." }
                    }
                    Rectangle {
                        visible: win.page === "power" && !win.caps.hypridle && win.caps.hypridle !== undefined
                        width: parent.width; height: 52; radius: 16; color: "#1aef4444"; border.width: 1; border.color: "#55ef4444"
                        Label { x: 18; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 36; wrapMode: Text.WordWrap; font.pixelSize: 12; color: "#fca5a5"
                            text: "hypridle is not installed, so sleep timers cannot run yet:  sudo apt install hypridle" }
                    }

                    // quick timer
                    Card {
                        visible: win.page === "power"
                        title: win.quick ? "Timer running" : "Quick timer"; icon: "clock"
                        sub: win.quick ? "" : "Do something once, after a delay"
                        Item {
                            width: parent.width; height: win.quick ? 96 : 64
                            // running
                            Column {
                                visible: !!win.quick; y: 4; spacing: 4
                                Label { text: win.quick ? win.actionName(win.quick.action) + " in" : ""; color: win.gray; font.pixelSize: 13 }
                                Label { text: win.quick ? (win.nowTick, win.fmtDur(win.quick.next - Date.now() / 1000)) : ""; font.pixelSize: 34; font.weight: Font.DemiBold; color: win.amberHi }
                            }
                            Btn { visible: !!win.quick; anchors.right: parent.right; y: 18; label: "Cancel"; icon: "close"; onClicked: { backend.removeSchedule(win.quick.id); win.refreshSched(); win.toast("Timer cancelled") } }
                            // idle
                            Row {
                                visible: !win.quick; y: 8; spacing: 10; width: parent.width
                                Select { id: qAct; items: win.actOpts; value: "poweroff"; minW: 130 }
                                Repeater {
                                    model: [[15, "15 min"], [30, "30 min"], [60, "1 hour"], [120, "2 hours"]]
                                    delegate: Rectangle {
                                        required property var modelData
                                        width: ql.implicitWidth + 28; height: 36; radius: 12; color: qm.containsMouse ? "#33f59e0b" : "#16ffffff"; border.width: 1; border.color: qm.containsMouse ? "#88f59e0b" : win.line
                                        Label { id: ql; anchors.centerIn: parent; text: modelData[1] }
                                        MouseArea { id: qm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: { const r = backend.quickTimer(modelData[0], qAct.value); win.refreshSched(); win.toast(r.ok ? win.actionName(qAct.value) + " in " + modelData[1] : r.msg, !r.ok) } }
                                    }
                                }
                            }
                        }
                    }
                    // countdown warning banner
                    Rectangle {
                        visible: win.page === "power" && win.running.length > 0
                        width: parent.width; height: 60; radius: 18; color: "#26ef4444"; border.width: 1; border.color: "#88ef4444"
                        Label { x: 20; anchors.verticalCenter: parent.verticalCenter; text: "A scheduled action is about to run"; font.pixelSize: 15; font.weight: Font.DemiBold }
                        Btn { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; label: "Stop it"; danger: true
                            onClicked: { for (const id of win.running) backend.cancelRunning(id); win.refreshSched(); win.toast("Stopped") } }
                    }

                    // idle timers
                    Card {
                        id: idleCard
                        visible: win.page === "power"
                        title: "Screen & sleep"; icon: "moon"; sub: "Automatic actions when you stop using the computer"
                        Item {
                            width: parent.width; height: 34
                            Label { x: parent.width - 294; y: 8; text: "ON BATTERY"; color: win.gray; font.pixelSize: 11; font.letterSpacing: 1 }
                            Label { x: parent.width - 136; y: 8; text: "PLUGGED IN"; color: win.gray; font.pixelSize: 11; font.letterSpacing: 1 }
                        }
                        Repeater {
                            model: [
                                { k: "dim", t: "Dim screen", s: "Lower the brightness first", ok: win.caps.brightnessctl !== false, need: "needs brightnessctl" },
                                { k: "lock", t: "Lock", s: "Ask for your fingerprint or password", ok: win.caps.hyprlock !== false, need: "needs hyprlock" },
                                { k: "off", t: "Turn off screen", s: "Wakes on any key or touch", ok: true, need: "" },
                                { k: "suspend", t: "Sleep", s: "Suspend to RAM", ok: true, need: "" }
                            ]
                            delegate: Row2 {
                                required property var modelData
                                title: modelData.t; sub: modelData.ok ? modelData.s : "Unavailable: " + modelData.need
                                Select { items: win.timeOpts; value: (win.idle.battery || {})[modelData.k]; enabledX: modelData.ok; minW: 150; onPicked: v => win.setIdle("battery", modelData.k, v) }
                                Select { items: win.timeOpts; value: (win.idle.ac || {})[modelData.k]; enabledX: modelData.ok; minW: 150; onPicked: v => win.setIdle("ac", modelData.k, v) }
                            }
                        }
                        Item { width: 1; height: 6 }
                    }

                    // lid + power button
                    Card {
                        visible: win.page === "power"
                        title: "Lid & power button"; icon: "power"; sub: "System-wide, needs administrator approval"
                        headerRight: [ Btn { visible: win.sysDirty; primary: true; label: "Apply"; icon: "shield"; onClicked: backend.applySystemPower(win.sys) } ]
                        Row2 { title: "Close the lid on battery"; Select { items: win.lidOpts; value: win.sys.HandleLidSwitch; onPicked: v => { const c = JSON.parse(JSON.stringify(win.sys)); c.HandleLidSwitch = v; win.sys = c } } }
                        Row2 { title: "Close the lid when plugged in"; Select { items: win.lidOpts; value: win.sys.HandleLidSwitchExternalPower; onPicked: v => { const c = JSON.parse(JSON.stringify(win.sys)); c.HandleLidSwitchExternalPower = v; win.sys = c } } }
                        Row2 { title: "Press the power button"; Select { items: win.keyOpts; value: win.sys.HandlePowerKey; onPicked: v => { const c = JSON.parse(JSON.stringify(win.sys)); c.HandlePowerKey = v; win.sys = c } } }
                        Item { width: 1; height: 6 }
                    }

                    // schedules
                    Card {
                        id: schedCard
                        visible: win.page === "power"
                        title: "Scheduled actions"; icon: "clock"; sub: "Repeat or one-time, even after a restart"
                        headerRight: [ Btn { primary: true; label: "New"; icon: "plus"; onClicked: win.dlg = { kind: "sched", action: "poweroff", rep: "daily", h: 23, m: 30, days: [0, 1, 2, 3, 4], warn: true } } ]
                        Item { visible: win.sched.filter(e => !e.quick).length === 0; width: parent.width; height: 70
                            Label { anchors.centerIn: parent; text: "Nothing scheduled yet"; color: win.dim; font.pixelSize: 13 } }
                        Repeater {
                            model: win.sched.filter(e => !e.quick)
                            delegate: Item {
                                required property var modelData
                                required property int index
                                width: schedCard.width - 44; height: 64
                                Rectangle { visible: index >= 0; width: parent.width; height: 1; color: win.line }
                                Rectangle { x: 0; y: 11; width: 42; height: 42; radius: 14; color: "#1af59e0b"
                                    Glyph { anchors.centerIn: parent; name: win.actionIcon(modelData.action); size: 20; color: modelData.enabled ? win.amberHi : win.dim } }
                                Column { x: 56; anchors.verticalCenter: parent.verticalCenter; spacing: 3
                                    Label { text: win.actionName(modelData.action); font.pixelSize: 14; font.weight: Font.DemiBold; color: modelData.enabled ? win.star : win.gray }
                                    Label { text: win.repeatText(modelData) + "  ·  " + (win.nowTick, win.nextText(modelData)); color: win.gray; font.pixelSize: 12 } }
                                Row { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 10
                                    Toggle { anchors.verticalCenter: parent.verticalCenter; on: modelData.enabled; onToggled: v => { backend.toggleSchedule(modelData.id, v); win.refreshSched() } }
                                    IconBtn { icon: "trash"; danger: true; onClicked: { backend.removeSchedule(modelData.id); win.refreshSched() } } }
                            }
                        }
                        Item { width: 1; height: 6 }
                    }

                    // wake
                    Card {
                        visible: win.page === "power"
                        title: "Wake from sleep"; icon: "sun"; sub: "Needs administrator approval. Works from sleep; waking from a full shutdown depends on the BIOS."
                        headerRight: [ Btn { visible: win.wake.enabled && win.wakeTime !== win.wake.time; primary: true; label: "Update"; onClicked: backend.setWake(true, win.wakeTime) } ]
                        Row2 {
                            divider: false; title: "Wake the computer every day"; sub: win.wake.enabled ? "Next wake-up at " + win.wake.time : "Off"
                            Toggle { on: win.wake.enabled; onToggled: v => backend.setWake(v, win.wakeTime) }
                        }
                        Item { width: parent.width; height: 92
                            TimeBox { y: 8; h: parseInt(win.wakeTime.split(":")[0]); m: parseInt(win.wakeTime.split(":")[1]); onEdited: (hh, mm) => win.wakeTime = win.pad(hh) + ":" + win.pad(mm) } }
                    }


                    // ───── PERFORMANCE ─────
                    Card {
                        visible: win.page === "performance"
                        title: "Memory"; icon: "chip"; sub: "Live, refreshed every 2 seconds"
                        Item {
                            width: parent.width; height: 118
                            Label { x: 0; y: 4; text: win.human(win.perf.mem.used || 0); font.pixelSize: 30; font.weight: Font.DemiBold; color: ((win.perf.mem.used || 0) / Math.max(1, win.perf.mem.total || 1)) > 0.85 ? win.danger : win.amberHi }
                            Label { x: 0; y: 44; text: "of " + win.human(win.perf.mem.total || 0) + " in use"; color: win.gray; font.pixelSize: 13 }
                            Rectangle {
                                x: 0; y: 74; width: parent.width; height: 12; radius: 6; color: "#26ffffff"; clip: true
                                Rectangle { width: parent.width * Math.min(1, (win.perf.mem.used || 0) / Math.max(1, win.perf.mem.total || 1)); height: parent.height; color: win.amber
                                    Behavior on width { NumberAnimation { duration: 400 } } }
                                Rectangle { x: parent.width * Math.min(1, (win.perf.mem.used || 0) / Math.max(1, win.perf.mem.total || 1)); width: parent.width * Math.min(1, (win.perf.mem.cache || 0) / Math.max(1, win.perf.mem.total || 1)); height: parent.height; color: "#66f59e0b" }
                            }
                            Row { x: 0; y: 94; spacing: 18
                                Row { spacing: 6; Rectangle { y: 3; width: 9; height: 9; radius: 5; color: win.amber } Label { text: "Apps"; color: win.gray; font.pixelSize: 12 } }
                                Row { spacing: 6; Rectangle { y: 3; width: 9; height: 9; radius: 5; color: "#66f59e0b" } Label { text: "Cache (freed on demand): " + win.human(win.perf.mem.cache || 0); color: win.gray; font.pixelSize: 12 } }
                                Row { spacing: 6; Rectangle { y: 3; width: 9; height: 9; radius: 5; color: "#26ffffff" } Label { text: "Free"; color: win.gray; font.pixelSize: 12 } }
                            }
                        }
                        Row2 { title: "Swap"; sub: (win.perf.mem.swapTotal || 0) > 0 ? "" : "No swap — a full RAM can freeze the system. Enable zram below."
                            Label { text: (win.perf.mem.swapTotal || 0) > 0 ? win.human(win.perf.mem.swapUsed || 0) + " / " + win.human(win.perf.mem.swapTotal) : "Off"; color: win.gray; font.pixelSize: 14 } }
                        Item { width: 1; height: 4 }
                    }
                    Flow {
                        visible: win.page === "performance"; width: parent.width; spacing: 14
                        Repeater {
                            model: [
                                { t: "CPU", v: (win.perf.cpu || 0).toFixed(0) + "%", p: (win.perf.cpu || 0) / 100, s: (win.ov.threads || 0) + " threads" },
                                { t: "Temperature", v: (win.perf.temp || 0) > 0 ? (win.perf.temp).toFixed(0) + " °C" : "—", p: Math.min(1, (win.perf.temp || 0) / 100), s: (win.perf.temp || 0) > 85 ? "Hot" : "Normal" },
                                { t: "Load average", v: (win.perf.load || ["0"])[0], p: Math.min(1, parseFloat((win.perf.load || ["0"])[0]) / Math.max(1, win.ov.threads || 1)), s: (win.perf.load || ["0", "0", "0"]).join("  ") },
                                { t: "CPU mode", v: win.perf.gov || "—", p: 0, s: "governor" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                width: (pageCol.width - 14 * 3) / 4; height: 104; radius: 20; color: win.card; border.width: 1; border.color: win.line
                                Label { x: 18; y: 14; text: modelData.t; color: win.gray; font.pixelSize: 12 }
                                Label { x: 18; y: 36; text: modelData.v; font.pixelSize: 22; font.weight: Font.DemiBold; width: parent.width - 36; elide: Text.ElideRight }
                                Label { x: 18; y: 68; text: modelData.s; color: win.dim; font.pixelSize: 11; width: parent.width - 36; elide: Text.ElideRight }
                                Rectangle { visible: modelData.p > 0; x: 18; y: 90; width: parent.width - 36; height: 4; radius: 2; color: "#26ffffff"
                                    Rectangle { width: parent.width * Math.min(1, modelData.p); height: parent.height; radius: 2; color: modelData.p > 0.85 ? win.danger : win.amber } }
                            }
                        }
                    }
                    Card {
                        id: procCard
                        visible: win.page === "performance"
                        title: "What is using your computer"; icon: "apps"; sub: "Grouped by program"
                        headerRight: [ Select { items: win.sortOpts; value: win.perfSort; minW: 140; onPicked: v => { win.perfSort = v; win.refreshPerf() } } ]
                        Repeater {
                            model: win.perf.procs || []
                            delegate: Item {
                                required property var modelData
                                width: procCard.width - 44; height: 52
                                Rectangle { width: parent.width; height: 1; color: win.line }
                                Rectangle { x: 0; y: 9; width: 34; height: 34; radius: 11; color: "#1af59e0b"
                                    Label { anchors.centerIn: parent; text: modelData.name.charAt(0).toUpperCase(); color: win.amberHi; font.weight: Font.DemiBold } }
                                Column { x: 48; anchors.verticalCenter: parent.verticalCenter; spacing: 2; width: parent.width - 260
                                    Label { text: modelData.name + (modelData.count > 1 ? "  ×" + modelData.count : ""); font.pixelSize: 14; elide: Text.ElideRight; width: parent.width }
                                    Label { text: modelData.mine ? "You" : "System"; color: win.dim; font.pixelSize: 11 } }
                                Label { x: parent.width - 210; anchors.verticalCenter: parent.verticalCenter; width: 80; horizontalAlignment: Text.AlignRight; text: win.human(modelData.rss); font.pixelSize: 14; font.weight: win.perfSort === "mem" ? Font.DemiBold : Font.Normal; color: win.perfSort === "mem" ? win.amberHi : win.star }
                                Label { x: parent.width - 120; anchors.verticalCenter: parent.verticalCenter; width: 56; horizontalAlignment: Text.AlignRight; text: modelData.cpu.toFixed(0) + "%"; font.pixelSize: 14; font.weight: win.perfSort === "cpu" ? Font.DemiBold : Font.Normal; color: win.perfSort === "cpu" ? win.amberHi : win.gray }
                                IconBtn { visible: modelData.killable; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; icon: "close"; danger: true
                                    onClicked: win.dlg = { kind: "kill", name: modelData.name, pids: modelData.pids, count: modelData.count } }
                            }
                        }
                        Item { width: 1; height: 6 }
                    }
                    Card {
                        visible: win.page === "performance"
                        title: "Memory protection"; icon: "shield"; sub: "System-wide, needs administrator approval"
                        Row2 {
                            divider: false; title: "Low-memory guard (earlyoom)"
                            sub: win.perfSet.oom.installed ? "Closes the heaviest app before the system freezes" : "Not installed — closes the heaviest app before RAM runs out and the system freezes"
                            Btn { visible: !win.perfSet.oom.installed; primary: true; label: "Install"; onClicked: backend.adminCmd("install-earlyoom", "") }
                            Toggle { visible: !!win.perfSet.oom.installed; on: !!win.perfSet.oom.active; onToggled: v => backend.adminCmd("earlyoom", v ? "on" : "off") }
                        }
                        Row2 {
                            title: "Compressed swap (zram)"
                            sub: !win.perfSet.zram.pkg ? "Not set up — gives you extra effective memory using compression" : (win.perfSet.zram.active ? "Active · " + win.human(win.perfSet.zram.used || 0) + " used of " + win.human(win.perfSet.zram.size || 0) : "Installed but off")
                            Btn { visible: !win.perfSet.zram.pkg; primary: true; label: "Install"; onClicked: backend.adminCmd("install-zram", "") }
                            Select { visible: !!win.perfSet.zram.pkg; items: win.zramOpts; value: win.perfSet.zram.percent || 50; minW: 140; onPicked: v => backend.adminCmd("zram-set", "" + v) }
                            Toggle { visible: !!win.perfSet.zram.pkg; on: !!win.perfSet.zram.active; onToggled: v => backend.adminCmd("zramswap", v ? "on" : "off") }
                        }
                        Row2 {
                            title: "Swappiness"; sub: "How eagerly the system moves idle memory to swap"
                            Select { items: win.swapOpts; value: win.perfSet.swappiness; minW: 200; onPicked: v => backend.adminCmd("swappiness", "" + v) }
                        }
                        Item { width: 1; height: 6 }
                    }
                    Card {
                        visible: win.page === "performance"
                        title: "Power mode"; icon: "bolt"; sub: win.perfSet.profile.tool === "tlp" ? "TLP manages power on this system" : "Trade speed for battery life"
                        Item {
                            visible: !!win.perfSet.profile.available; width: parent.width; height: 64
                            Row {
                                y: 10; spacing: 8
                                Repeater {
                                    model: win.perfSet.profile.profiles || []
                                    delegate: Rectangle {
                                        required property string modelData
                                        readonly property bool cur: win.perfSet.profile.current === modelData
                                        width: pl.implicitWidth + 36; height: 42; radius: 14; color: cur ? win.amber : "#16ffffff"; border.width: cur ? 0 : 1; border.color: win.line
                                        Label { id: pl; anchors.centerIn: parent; text: modelData === "power-saver" ? "Battery saver" : (modelData === "balanced" ? "Balanced" : (modelData === "performance" ? "Performance" : modelData)); font.weight: Font.DemiBold; color: parent.cur ? "#140d02" : win.star }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { const r = backend.setPowerProfile(modelData); win.toast(r.msg, !r.ok); win.reloadPerfSet() } }
                                    }
                                }
                            }
                        }
                        Item { visible: !win.perfSet.profile.available; width: parent.width; height: 56
                            Label { anchors.verticalCenter: parent.verticalCenter; width: parent.width; wrapMode: Text.WordWrap; color: win.gray; font.pixelSize: 13
                                text: win.perfSet.profile.tool === "tlp" ? "TLP is installed and handles this automatically." : "Install power-profiles-daemon to switch between battery saver, balanced and performance:  sudo apt install power-profiles-daemon" } }
                    }

                    // ───── USERS & SECURITY ─────
                    Card {
                        visible: win.page === "users"
                        title: "Account"; icon: "user"
                        Item {
                            width: parent.width; height: 92
                            Rectangle { x: 0; y: 10; width: 64; height: 64; radius: 32; color: "#26f59e0b"; border.width: 1; border.color: "#66f59e0b"
                                Label { anchors.centerIn: parent; text: (win.acct.full || win.acct.user || "?").charAt(0).toUpperCase(); font.pixelSize: 28; font.weight: Font.DemiBold; color: win.amberHi } }
                            Label { x: 84; y: 18; text: win.acct.full || win.acct.user; font.pixelSize: 20; font.weight: Font.DemiBold }
                            Label { x: 84; y: 48; text: "@" + win.acct.user + "  ·  " + (win.acct.home || ""); color: win.gray; font.pixelSize: 13 }
                        }
                        Row2 {
                            title: "Display name"; sub: "Shown on the lock and login screens"
                            Field { id: nameField; width: 230; placeholder: "Your name"; text: win.nameEdit; onTextChanged: win.nameEdit = text; onAccepted: if (win.nameEdit.trim() !== "" && win.nameEdit !== win.acct.full) backend.setFullName(win.nameEdit) }
                            Btn { visible: win.nameEdit.trim() !== "" && win.nameEdit !== win.acct.full; primary: true; label: "Save"; onClicked: backend.setFullName(win.nameEdit) }
                        }
                        Row2 {
                            title: "Password"; sub: "You will be asked for your current password to approve the change"
                            Btn { label: "Change"; icon: "lock"; onClicked: win.dlg = { kind: "password" } }
                        }
                        Row2 {
                            title: "Login name"; sub: "Renaming it also moves your home folder, so it will come with an automatic backup in a later step"
                            Label { text: win.acct.user; color: win.gray; font.pixelSize: 14 }
                            Rectangle { width: sn.implicitWidth + 16; height: 22; radius: 11; color: "#1affffff"; anchors.verticalCenter: parent.verticalCenter; Label { id: sn; anchors.centerIn: parent; text: "Soon"; font.pixelSize: 10; color: win.gray } }
                        }
                        Item { width: 1; height: 6 }
                    }
                    Card {
                        id: fpCard
                        visible: win.page === "users"
                        title: "Fingerprints"; icon: "shield"
                        sub: !win.acct.fp.installed ? "fprintd is not installed" : (!win.acct.fp.available ? (win.acct.fp.error || "No reader") : (win.acct.fp.fingers.length + " enrolled"))
                        headerRight: [
                            Btn { visible: !!win.acct.fp.available && win.acct.fp.fingers.length > 0; label: "Test"; onClicked: { backend.verifyFinger(); win.toast("Touch the reader…") } },
                            Btn { visible: !!win.acct.fp.available; primary: true; label: "Add"; icon: "plus"
                                onClicked: { const free = win.allFingers.filter(f => win.acct.fp.fingers.indexOf(f) < 0); win.dlg = { kind: "enroll", finger: free.length ? free[0] : win.allFingers[0], free: free, state: "idle", passed: 0, msg: "" } } }
                        ]
                        Item { visible: !win.acct.fp.available; width: parent.width; height: 64
                            Label { anchors.verticalCenter: parent.verticalCenter; width: parent.width; wrapMode: Text.WordWrap; color: win.gray; font.pixelSize: 13
                                text: win.acct.fp.installed ? "Plug in or enable the fingerprint reader, then reopen this page." : "Install it with:  sudo apt install fprintd libpam-fprintd" } }
                        Item { visible: !!win.acct.fp.available && win.acct.fp.fingers.length === 0; width: parent.width; height: 64
                            Label { anchors.centerIn: parent; text: "No fingerprints yet. Add one to unlock with a touch."; color: win.dim; font.pixelSize: 13 } }
                        Repeater {
                            model: win.acct.fp.available ? win.acct.fp.fingers : []
                            delegate: Item {
                                required property string modelData
                                width: fpCard.width - 44; height: 56
                                Rectangle { width: parent.width; height: 1; color: win.line }
                                Rectangle { x: 0; y: 9; width: 38; height: 38; radius: 12; color: "#1af59e0b"; Glyph { anchors.centerIn: parent; name: "shield"; size: 18; color: win.amberHi } }
                                Label { x: 54; anchors.verticalCenter: parent.verticalCenter; text: win.fingerName(modelData); font.pixelSize: 14 }
                                IconBtn { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; icon: "trash"; danger: true
                                    onClicked: win.dlg = { kind: "delfinger", finger: modelData } }
                            }
                        }
                        Item { width: parent.width; height: 70
                            visible: !!win.acct.fp.available
                            Rectangle { width: parent.width; height: 1; color: win.line }
                            Label { x: 0; y: 16; text: "USED FOR"; color: win.gray; font.pixelSize: 11; font.letterSpacing: 1 }
                            Row { x: 0; y: 36; spacing: 8
                                Repeater {
                                    model: [["Login", "login"], ["sudo", "sudo"], ["Lock screen", "lock"], ["Admin prompts", "polkit"]]
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool on: !!win.acct.pam[modelData[1]]
                                        width: cl.implicitWidth + 30; height: 26; radius: 13; color: on ? "#26f59e0b" : "#12ffffff"; border.width: 1; border.color: on ? "#66f59e0b" : win.line
                                        Label { id: cl; anchors.centerIn: parent; text: (parent.on ? "✓  " : "") + modelData[0]; font.pixelSize: 12; color: parent.on ? win.amberHi : win.dim }
                                    }
                                }
                            }
                        }
                    }
                    Card {
                        visible: win.page === "users"
                        title: "Firewall"; icon: "shield"; sub: "Read-only view; changing rules stays in the terminal"
                        headerRight: [ Btn { label: "Show rules"; icon: "lock"; onClicked: backend.firewallStatus() } ]
                        Item { visible: win.acct.fw.length === 0; width: parent.width; height: 60
                            Label { anchors.verticalCenter: parent.verticalCenter; text: "No firewall tool detected (ufw, nftables, firewalld)"; color: win.dim; font.pixelSize: 13 } }
                        Repeater {
                            model: win.acct.fw
                            delegate: Row2 {
                                required property var modelData
                                required property int index
                                divider: index > 0
                                title: modelData.name; sub: modelData.name === "ufw" ? "Turn it off for a moment to test whether a VPN problem comes from the firewall" : ""
                                Rectangle { width: fs.implicitWidth + 22; height: 26; radius: 13; anchors.verticalCenter: parent.verticalCenter; color: modelData.active ? "#26f59e0b" : "#12ffffff"
                                    Label { id: fs; anchors.centerIn: parent; text: modelData.active ? "Active" : "Inactive"; font.pixelSize: 12; color: modelData.active ? win.amberHi : win.dim } }
                                Toggle { visible: modelData.name === "ufw"; on: modelData.active; onToggled: v => backend.firewallSet(v) }
                            }
                        }
                        Item { width: 1; height: 6 }
                    }

                    // ───── island & dock ─────
                    Card {
                        visible: win.page === "shell"
                        title: "Dynamic Island"; icon: "island"
                        sub: !win.sh.island.installed ? "The island is not installed yet" : (win.sh.island.patched ? "Changes appear within two seconds" : "One more step is needed before Settings can control it")
                        headerRight: [ Btn { visible: win.sh.island.installed && win.sh.island.patched; label: "Restart"; onClicked: backend.islandRestart() } ]
                        Row2 { visible: win.sh.island.installed && !win.sh.island.patched; title: "Let Settings control the island"; sub: "Adds a small settings reader to your island, keeps a backup, then restarts it"
                            Btn { primary: true; label: "Enable"; onClicked: backend.islandPatch() } }
                        Column { width: parent.width; visible: win.sh.island.installed && win.sh.island.patched
                            Row2 { title: "Show the island"; sub: "Turn it off to hide it completely"
                                Toggle { on: win.sh.island.cfg.enabled !== false; onToggled: v => win.setIsland("enabled", v) } }
                            Row2 { title: "Distance from the top"; sub: "Gap between the island and the screen edge"
                                Row { spacing: 12
                                    Slide { id: itS; anchors.verticalCenter: parent.verticalCenter; value: (win.sh.island.cfg.topMargin === undefined ? 8 : win.sh.island.cfg.topMargin) / 40 * 100; onMoved: v => itT.restart() }
                                    Label { width: 48; anchors.verticalCenter: parent.verticalCenter; text: Math.round(itS.value / 100 * 40) + " px"; color: win.gray; horizontalAlignment: Text.AlignRight } } }
                            Timer { id: itT; interval: 250; onTriggered: win.setIsland("topMargin", Math.round(itS.value / 100 * 40)) }
                            Row2 { title: "Show the clock"; sub: "In the small resting island"
                                Toggle { on: win.sh.island.cfg.showClock !== false; onToggled: v => win.setIsland("showClock", v) } }
                            Row2 { title: "Show the battery"; sub: "Percentage and charging mark"
                                Toggle { on: win.sh.island.cfg.showBattery !== false; onToggled: v => win.setIsland("showBattery", v) } }
                            Row2 { title: "24-hour clock"; sub: "Off shows 3:30 PM style"
                                Toggle { on: win.sh.island.cfg.clock24 !== false; onToggled: v => win.setIsland("clock24", v) } }
                            Row2 { title: "Hide during full-screen"; sub: "Movies and games get the whole screen"
                                Toggle { on: win.sh.island.cfg.hideFullscreen !== false; onToggled: v => win.setIsland("hideFullscreen", v) } }
                            Row2 { title: "Glowing amber edge"; sub: "A thin amber outline around the island"
                                Toggle { on: win.sh.island.cfg.border !== false; onToggled: v => win.setIsland("border", v) } }
                            Row2 { title: "Animation speed"; sub: "Off saves a little battery"
                                Select { items: [{ label: "Off", value: 0 }, { label: "Fast", value: 0.6 }, { label: "Normal", value: 1 }, { label: "Slow", value: 1.5 }]; value: win.sh.island.cfg.anim === undefined ? 1 : win.sh.island.cfg.anim; minW: 140; onPicked: v => win.setIsland("anim", v) } }
                            Item { width: parent.width; height: 110
                                Rectangle { width: parent.width; height: 1; color: win.line }
                                Label { x: 0; y: 14; text: "Pages in the open island"; font.pixelSize: 14; font.weight: Font.Medium }
                                Label { x: 0; y: 34; text: "Tap to show or hide. Home is always there."; color: win.gray; font.pixelSize: 12 }
                                Flow { x: 0; y: 62; width: parent.width; spacing: 8
                                    Repeater { model: [{ i: 1, n: "Music" }, { i: 2, n: "System" }, { i: 3, n: "Network" }, { i: 4, n: "Inbox" }, { i: 5, n: "Tools" }]
                                        delegate: Rectangle { required property var modelData
                                            readonly property bool shown: (win.sh.island.cfg.hiddenPages || []).indexOf(modelData.i) < 0
                                            width: pn.implicitWidth + 28; height: 34; radius: 17; color: shown ? win.amber : "#16ffffff"; border.width: 1; border.color: shown ? win.amber : win.line
                                            Label { id: pn; anchors.centerIn: parent; text: modelData.n; font.pixelSize: 13; color: parent.shown ? "#140d02" : win.star }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.toggleIslandPage(parent.modelData.i) } } } }
                            }
                        }
                        Item { width: 1; height: 6 }
                    }
                    Card {
                        visible: win.page === "shell"
                        title: "Overview"; icon: "apps"
                        sub: win.sh.overview.quickshell ? "Point at a screen corner to see every workspace, switch between them and close windows" : "Quickshell is not installed, so the overview cannot run"
                        Row2 { title: "Turn on the hot corner"; sub: "Starts now and at every login. Also: run gargantua-overview toggle from a shortcut"
                            Toggle { on: !!win.sh.overview.cfg.enabled; enabledX: !!win.sh.overview.quickshell; onToggled: v => win.setOv("enabled", v) } }
                        Column { width: parent.width; visible: !!win.sh.overview.quickshell
                            Row2 { title: "Which corner"; sub: "Move the pointer into it and wait a moment"
                                Select { items: [{ label: "Top left", value: "tl" }, { label: "Top right", value: "tr" }, { label: "Bottom left", value: "bl" }, { label: "Bottom right", value: "br" }]; value: win.sh.overview.cfg.corner || "tl"; minW: 150; onPicked: v => win.setOv("corner", v) } }
                            Row2 { title: "Wait before opening"; sub: "A short wait avoids opening it by accident"
                                Select { items: [{ label: "Instant", value: 0 }, { label: "Short", value: 150 }, { label: "Normal", value: 300 }, { label: "Long", value: 600 }]; value: win.sh.overview.cfg.delay === undefined ? 150 : win.sh.overview.cfg.delay; minW: 150; onPicked: v => win.setOv("delay", v) } }
                            Row2 { title: "Live window pictures"; sub: "Shows what is inside each window. Turn off to save battery"
                                Toggle { on: win.sh.overview.cfg.previews !== false; onToggled: v => win.setOv("previews", v) } }
                            Row2 { title: "Workspaces always shown"; sub: "More appear by themselves when you use them"
                                Select { items: [{ label: "2", value: 2 }, { label: "3", value: 3 }, { label: "4", value: 4 }, { label: "5", value: 5 }, { label: "6", value: 6 }, { label: "8", value: 8 }, { label: "10", value: 10 }]; value: win.sh.overview.cfg.count || 4; minW: 150; onPicked: v => win.setOv("count", v) } }
                        }
                        Item { width: 1; height: 6 }
                    }
                    Card {
                        visible: win.page === "shell"
                        title: "Dock"; icon: "dock"
                        sub: win.sh.dock.installed ? "A macOS-style dock for your apps" : "The dock program is not installed yet. Run: bash gargantua-dock-install.sh"
                        Row2 { title: "Show the dock"; sub: "Starts now and at every login"
                            Toggle { on: !!win.sh.dock.cfg.enabled; enabledX: !!win.sh.dock.installed; onToggled: v => win.setDock("enabled", v) } }
                        Column { width: parent.width; visible: !!win.sh.dock.installed
                            Row2 { title: "Position"; sub: "Which edge of the screen"
                                Select { items: [{ label: "Bottom", value: "bottom" }, { label: "Left", value: "left" }, { label: "Right", value: "right" }]; value: win.sh.dock.cfg.pos || "bottom"; minW: 140; onPicked: v => win.setDock("pos", v) } }
                            Row2 { title: "Icon size"; sub: "Bigger icons make a bigger dock"
                                Row { spacing: 12
                                    Slide { id: dsS; anchors.verticalCenter: parent.verticalCenter; value: ((win.sh.dock.cfg.size || 52) - 24) / 72 * 100; onMoved: v => dsT.restart() }
                                    Label { width: 48; anchors.verticalCenter: parent.verticalCenter; text: Math.round(24 + dsS.value / 100 * 72) + " px"; color: win.gray; horizontalAlignment: Text.AlignRight } } }
                            Timer { id: dsT; interval: 500; onTriggered: win.setDock("size", Math.round(24 + dsS.value / 100 * 72)) }
                            Row2 { title: "Distance from the edge"; sub: "A floating dock looks lighter"
                                Row { spacing: 12
                                    Slide { id: dmS; anchors.verticalCenter: parent.verticalCenter; value: (win.sh.dock.cfg.margin === undefined ? 10 : win.sh.dock.cfg.margin) / 60 * 100; onMoved: v => dmT.restart() }
                                    Label { width: 48; anchors.verticalCenter: parent.verticalCenter; text: Math.round(dmS.value / 100 * 60) + " px"; color: win.gray; horizontalAlignment: Text.AlignRight } } }
                            Timer { id: dmT; interval: 500; onTriggered: win.setDock("margin", Math.round(dmS.value / 100 * 60)) }
                            Row2 { title: "Hide automatically"; sub: "Slides in when the pointer touches the edge"
                                Toggle { on: !!win.sh.dock.cfg.autohide; onToggled: v => win.setDock("autohide", v) } }
                            Row2 { title: "Keep windows clear of the dock"; sub: "Windows stop above it instead of going behind"
                                Toggle { on: !!win.sh.dock.cfg.reserve; enabledX: !win.sh.dock.cfg.autohide; onToggled: v => win.setDock("reserve", v) } }
                            Row2 { title: "Launcher button"; sub: "Opens the Gargantua app launcher"; divider: false
                                Toggle { on: win.sh.dock.cfg.launcher !== false; onToggled: v => win.setDock("launcher", v) } }
                        }
                        Item { width: 1; height: 6 }
                    }
                    Card {
                        visible: win.page === "shell" && !!win.sh.dock.installed
                        title: "Pinned apps"; icon: "dock"; sub: "Apps that stay in the dock even when closed"
                        headerRight: [ Btn { primary: true; label: "Add app"; icon: "plus"; onClicked: { win.allApps = backend.appsList(); win.dlg = { kind: "addapp", q: "" } } } ]
                        Repeater { model: win.sh.dock.pinned
                            delegate: Item { required property var modelData; width: parent.width; height: 48
                                Rectangle { width: parent.width; height: 1; color: win.line }
                                Label { anchors.verticalCenter: parent.verticalCenter; text: modelData.name; font.pixelSize: 14 }
                                IconBtn { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; icon: "trash"; onClicked: win.removePinned(parent.modelData.id) } } }
                        Label { visible: win.sh.dock.pinned.length === 0; width: parent.width; height: 50; verticalAlignment: Text.AlignVCenter; color: win.gray; text: "Nothing pinned yet." }
                        Item { width: 1; height: 8 }
                    }

                    // ───── input ─────
                    Card {
                        visible: win.page === "input"
                        title: "Keyboard"; icon: "key"
                        sub: win.inp.ok ? "Layouts, shortcut and key repeat" : win.inp.error
                        Item { width: parent.width; height: 62 + lfl.height + 14
                            Rectangle { width: parent.width; height: 1; color: win.line }
                            Label { x: 0; y: 14; text: "Layouts"; font.pixelSize: 14; font.weight: Font.Medium }
                            Label { x: 0; y: 34; text: "The first one is the default. Tap to add or remove."; color: win.gray; font.pixelSize: 12 }
                            Flow { id: lfl; x: 0; y: 62; width: parent.width; spacing: 8
                                Repeater {
                                    model: win.inp.layoutList
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property int idx: win.inp.s.layouts.indexOf(modelData.code)
                                        width: lt.implicitWidth + 28; height: 34; radius: 17
                                        color: idx >= 0 ? win.amber : "#16ffffff"; border.width: 1; border.color: idx >= 0 ? win.amber : win.line
                                        Label { id: lt; anchors.centerIn: parent; text: (parent.idx >= 0 && win.inp.s.layouts.length > 1 ? (parent.idx + 1) + "  " : "") + modelData.name; font.pixelSize: 13; color: parent.idx >= 0 ? "#140d02" : win.star }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.toggleLayout(modelData.code) }
                                    }
                                }
                            }
                        }
                        Row2 { visible: win.inp.s.layouts.length > 1; title: "Switch layout with"; sub: "Shortcut for changing between your layouts"
                            Select { items: win.inp.switchList.map(x => ({ label: x.name, value: x.code })); value: win.inp.s.switch; minW: 170; onPicked: v => win.setInp("switch", v) } }
                        Row2 { title: "Key repeat speed"; sub: "How fast a held key repeats"
                            Row { spacing: 12
                                Slide { id: rrS; anchors.verticalCenter: parent.verticalCenter; value: (win.inp.s.repeat_rate - 5) / 55 * 100; onMoved: v => rrT.restart() }
                                Label { width: 56; anchors.verticalCenter: parent.verticalCenter; text: Math.round(5 + rrS.value / 100 * 55) + "/s"; color: win.gray; horizontalAlignment: Text.AlignRight } } }
                        Timer { id: rrT; interval: 250; onTriggered: win.setInp("repeat_rate", Math.round(5 + rrS.value / 100 * 55)) }
                        Row2 { title: "Delay before repeat"; sub: "Shorter feels more responsive"; divider: true
                            Row { spacing: 12
                                Slide { id: rdS; anchors.verticalCenter: parent.verticalCenter; value: (1000 - win.inp.s.repeat_delay) / 850 * 100; onMoved: v => rdT.restart() }
                                Label { width: 56; anchors.verticalCenter: parent.verticalCenter; text: Math.round(1000 - rdS.value / 100 * 850) + " ms"; color: win.gray; horizontalAlignment: Text.AlignRight } } }
                        Timer { id: rdT; interval: 250; onTriggered: win.setInp("repeat_delay", Math.round(1000 - rdS.value / 100 * 850)) }
                        Item { width: 1; height: 6 }
                    }
                    Card {
                        visible: win.page === "input"
                        title: "Touchpad & mouse"; icon: "pointer"
                        sub: "Applied at once and restored at every login"
                        Row2 { title: "Natural scrolling"; sub: "Content follows your fingers"
                            Toggle { on: win.inp.s.natural; onToggled: v => win.setInp("natural", v) } }
                        Row2 { title: "Tap to click"; sub: "Tap the touchpad instead of pressing it"
                            Toggle { on: win.inp.s.tap; onToggled: v => win.setInp("tap", v) } }
                        Row2 { title: "Ignore touchpad while typing"; sub: "Stops accidental clicks from your palm"
                            Toggle { on: win.inp.s.dwt; onToggled: v => win.setInp("dwt", v) } }
                        Row2 { title: "Pointer speed"; sub: "Touchpad and mouse"; divider: true
                            Row { spacing: 12
                                Slide { id: psS; anchors.verticalCenter: parent.verticalCenter; value: (win.inp.s.sens + 1) * 50; onMoved: v => psT.restart() }
                                Label { width: 56; anchors.verticalCenter: parent.verticalCenter; text: (psS.value / 50 - 1).toFixed(1); color: win.gray; horizontalAlignment: Text.AlignRight } } }
                        Timer { id: psT; interval: 250; onTriggered: win.setInp("sens", Math.round((psS.value / 50 - 1) * 20) / 20) }
                        Row2 { title: "Pointer acceleration"; sub: "Adaptive speeds up with fast movement. Flat is the same at any speed"
                            Select { items: [{ label: "Adaptive", value: "adaptive" }, { label: "Flat", value: "flat" }]; value: win.inp.s.accel || "adaptive"; minW: 150; onPicked: v => win.setInp("accel", v) } }
                        Row2 { title: "Left-handed mouse"; sub: "Swaps the left and right buttons"
                            Toggle { on: !!win.inp.s.left_handed; onToggled: v => win.setInp("left_handed", v) } }
                        Item { width: 1; height: 6 }
                    }
                    Card {
                        visible: win.page === "input"
                        title: "Mouse cursor"; icon: "pointer"
                        sub: "Size and look of the pointer. Apps that are already open may need a restart to follow"
                        Row2 { title: "Cursor size"; sub: "Make it bigger if it is hard to find"
                            Row { spacing: 12
                                Slide { id: csS; anchors.verticalCenter: parent.verticalCenter; value: ((win.inp.s.cursor_size || 24) - 16) / 48 * 100; onMoved: v => csT.restart() }
                                Label { width: 56; anchors.verticalCenter: parent.verticalCenter; text: Math.round((16 + csS.value / 100 * 48) / 4) * 4 + " px"; color: win.gray; horizontalAlignment: Text.AlignRight } } }
                        Timer { id: csT; interval: 400; onTriggered: win.setInp("cursor_size", Math.round((16 + csS.value / 100 * 48) / 4) * 4) }
                        Row2 { visible: win.inp.cursorThemes.length > 0; title: "Cursor theme"; sub: "The set of pointer pictures"
                            Select { items: win.inp.cursorThemes.map(x => ({ label: x, value: x })); value: win.inp.s.cursor_theme || win.inp.cursorThemes[0]; minW: 190; onPicked: v => win.setInp("cursor_theme", v) } }
                        Row2 { title: "Hide the pointer while typing"; sub: "It comes back as soon as you move the mouse"
                            Toggle { on: !!win.inp.s.hide_typing; onToggled: v => win.setInp("hide_typing", v) } }
                        Item { width: 1; height: 6 }
                    }
                    Card {
                        visible: win.page === "input" && win.inp.s.layouts.length > 1
                        title: "Language popup"; icon: "key"
                        sub: win.kb.quickshell ? "The screen dims for a moment and a popup shows the new language" : "Quickshell is not installed, so the popup cannot run"
                        Row2 { title: "Show the popup"; sub: "For example EN and FA, with the highlight moving to the new one"
                            Toggle { on: !!win.kb.cfg.enabled; enabledX: !!win.kb.quickshell; onToggled: v => win.setKb("enabled", v) } }
                        Column { width: parent.width; visible: !!win.kb.quickshell
                            Row2 { title: "Try it now"; sub: "Shows a sample popup (EN and FA)"
                                Btn { label: "Test"; onClicked: { const r = backend.kbosdTest(); toast(r.ok ? "Popup sent. Do you see it?" : r.msg, !r.ok) } } }
                            Row2 { title: "How long it stays"; sub: "Before it fades away"
                                Select { items: [{ label: "Short", value: 900 }, { label: "Normal", value: 1400 }, { label: "Long", value: 2500 }]; value: win.kb.cfg.ms || 1400; minW: 150; onPicked: v => win.setKb("ms", v) } }
                        }
                        Item { width: 1; height: 6 }
                    }

                    // ───── network & vpn ─────
                    Card {
                        visible: win.page === "network"
                        title: "Connection"; icon: "wifi"
                        sub: !win.net.ok ? win.net.error : (win.net.primary ? "Connected through " + win.net.primary.conn : "Not connected")
                        headerRight: [ Btn { label: win.netBusy ? "Working…" : "Test connection"; onClicked: { win.netBusy = true; backend.netCheck() } } ]
                        Row2 { visible: !!win.net.primary; title: "Address"; sub: win.net.primary ? "Gateway " + (win.net.primary.gw || "none") : ""
                            Label { text: win.net.primary ? win.net.primary.ip : ""; color: win.gray } }
                        Row2 { visible: !!win.net.primary; title: "DNS servers"; sub: win.net.primary ? (win.net.primary.dns.join("  ") || "none") : ""
                            Select { items: [{ label: "Automatic", value: "auto" }, { label: "Cloudflare", value: "cloudflare" }, { label: "Google", value: "google" }, { label: "Quad9", value: "quad9" }, { label: "Custom", value: "custom" }]
                                value: win.net.primary ? win.net.primary.dnsMode : "auto"; minW: 150
                                onPicked: v => { if (v !== "custom" && win.net.primary) { win.netBusy = true; backend.setDns(win.net.primary.uuid, v) } } } }
                        Label { visible: !win.net.primary && win.net.ok; width: parent.width; height: 50; verticalAlignment: Text.AlignVCenter; text: "No active connection."; color: win.gray }
                        Item { width: 1; height: 6 }
                    }
                    Card {
                        visible: win.page === "network" && win.net.wifi.present
                        title: "Wi-Fi"; icon: "wifi"; sub: win.net.wifi.on ? "Networks nearby" : "Wi-Fi is off"
                        headerRight: [ Row { spacing: 10
                            Btn { visible: win.net.wifi.on; label: "Rescan"; onClicked: { backend.wifiRescan() } }
                            Toggle { anchors.verticalCenter: parent.verticalCenter; on: win.net.wifi.on; onToggled: v => { win.netBusy = true; backend.wifiRadio(v) } } } ]
                        Repeater {
                            model: win.net.wifi.nets
                            delegate: Item {
                                required property var modelData
                                width: parent.width; height: 58
                                Rectangle { width: parent.width; height: 1; color: win.line }
                                Glyph { x: 2; anchors.verticalCenter: parent.verticalCenter; name: "wifi"; size: 20; color: modelData.signal > 60 ? win.amber : (modelData.signal > 35 ? win.amberHi : win.gray) }
                                Column { x: 40; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                                    Row { spacing: 8
                                        Label { text: modelData.ssid; font.pixelSize: 14; font.weight: Font.Medium }
                                        Glyph { visible: modelData.secure; anchors.verticalCenter: parent.verticalCenter; name: "lock"; size: 12; color: win.gray }
                                    }
                                    Label { text: modelData.active ? "Connected" : (modelData.saved ? "Saved" : modelData.signal + "% signal"); color: modelData.active ? win.amberHi : win.gray; font.pixelSize: 12 }
                                }
                                Row { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                                    Btn { visible: modelData.saved && !modelData.active; label: "Forget"; onClicked: backend.netForget(modelData.ssid) }
                                    Btn { visible: !modelData.active; primary: true; label: "Connect"; onClicked: win.wifiConnect(modelData) }
                                    Btn { visible: modelData.active; label: "Disconnect"; onClicked: { win.netBusy = true; backend.netDown(win.net.primary ? win.net.primary.uuid : "") } }
                                }
                            }
                        }
                        Item { width: 1; height: 8 }
                    }
                    Card {
                        visible: win.page === "network"
                        title: "VPN"; icon: "lock"
                        sub: win.net.vpns.length ? "Saved VPN connections" : "No VPN connections are saved in NetworkManager"
                        Repeater {
                            model: win.net.vpns
                            delegate: Item {
                                required property var modelData
                                width: parent.width; height: 58
                                Rectangle { width: parent.width; height: 1; color: win.line }
                                Column { anchors.verticalCenter: parent.verticalCenter; spacing: 2
                                    Label { text: modelData.name; font.pixelSize: 14; font.weight: Font.Medium }
                                    Label { text: (modelData.type === "wireguard" ? "WireGuard" : "VPN plugin") + (modelData.up ? "  \u2022  Connected" : ""); color: modelData.up ? win.amberHi : win.gray; font.pixelSize: 12 }
                                }
                                Btn { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; primary: !modelData.up; label: modelData.up ? "Disconnect" : "Connect"
                                    onClicked: { win.netBusy = true; backend.vpnSet(modelData.uuid, !modelData.up) } }
                            }
                        }
                        Label { width: parent.width; wrapMode: Text.WordWrap; color: win.gray; font.pixelSize: 12; topPadding: 10
                            text: "VPN apps that run on their own (v2rayN, Clash, Hiddify and similar) are not listed here. If a VPN connects but nothing loads, press Test connection above and check the firewall under Users & Security." }
                        Item { width: 1; height: 8 }
                    }

                    // ───── display & sound ─────
                    Card {
                        visible: win.page === "display"
                        title: "Displays"; icon: "screen"
                        sub: win.dp.hyprland ? "Changes apply at once and are restored at every login" : "hyprctl was not found, so displays cannot be changed here"
                        Repeater {
                            model: win.dp.monitors
                            delegate: Column {
                                id: mon
                                required property var modelData
                                property string selRes: modelData.res
                                property real selRate: modelData.rate
                                property real selScale: modelData.scale
                                readonly property bool changed: selRes !== modelData.res || Math.abs(selRate - modelData.rate) > 0.02 || selScale !== modelData.scale
                                width: parent.width
                                Item { width: parent.width; height: 40
                                    Label { x: 0; anchors.verticalCenter: parent.verticalCenter; text: mon.modelData.name; font.weight: Font.DemiBold; font.pixelSize: 15 }
                                    Label { x: 80; anchors.verticalCenter: parent.verticalCenter; text: mon.modelData.desc; color: win.gray; font.pixelSize: 12; elide: Text.ElideRight; width: parent.width - 80 }
                                }
                                Row2 { title: "Resolution"; sub: "Lower resolutions use less battery"
                                    Select { items: win.resItems(mon.modelData); value: mon.selRes; minW: 170
                                        onPicked: v => { mon.selRes = v; const rs = (mon.modelData.rates[v] || []); if (rs.indexOf(mon.selRate) < 0 && rs.length) mon.selRate = rs[0] } } }
                                Row2 { title: "Refresh rate"; sub: "60 Hz saves power; higher is smoother"
                                    Select { items: win.rateItems(mon.modelData, mon.selRes); value: mon.selRate; minW: 170; onPicked: v => mon.selRate = v } }
                                Row2 { title: "Scale"; sub: "Make everything larger or smaller"
                                    Select { items: win.scaleItems; value: mon.selScale; minW: 170; onPicked: v => mon.selScale = v } }
                                Item { width: parent.width; height: 52
                                    Btn { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; primary: true; label: "Apply"; opacity: mon.changed ? 1 : 0.4
                                        onClicked: if (mon.changed) win.applyDisplay({ name: mon.modelData.name, res: mon.modelData.res, rate: mon.modelData.rate, scale: mon.modelData.scale }, mon.selRes, mon.selRate, mon.selScale) }
                                }
                            }
                        }
                        Label { visible: win.dp.monitors.length === 0; width: parent.width; height: 50; verticalAlignment: Text.AlignVCenter; text: "No displays reported by Hyprland."; color: win.gray }
                        Row2 { visible: win.dp.brightness !== null && win.dp.brightness !== undefined; title: "Brightness"; sub: "Screen backlight"; divider: false
                            Row { spacing: 12
                                Slide { id: brs; anchors.verticalCenter: parent.verticalCenter; value: win.dp.brightness || 0; onMoved: v => brT.restart() }
                                Label { width: 42; anchors.verticalCenter: parent.verticalCenter; text: Math.round(brs.value) + "%"; color: win.gray; horizontalAlignment: Text.AlignRight }
                            }
                        }
                        Timer { id: brT; interval: 120; onTriggered: backend.setBrightness(Math.round(brs.value)) }
                        Item { width: 1; height: 6 }
                    }
                    Card {
                        visible: win.page === "display"
                        title: "Night light"; icon: "moon"
                        sub: win.dp.night.installed ? "Warmer colours in the evening are easier on the eyes" : "hyprsunset is not installed. Install it with: sudo apt install hyprsunset"
                        Row2 { title: "Night light"; sub: "Reduces blue light until you turn it off"
                            Toggle { on: !!win.dp.night.running; enabledX: !!win.dp.night.installed; onToggled: v => backend.nightSet(v, win.dp.night.temp || 4000) } }
                        Row2 { title: "Warmth"; sub: "Lower numbers are warmer"; divider: false
                            Select { items: [{ label: "Mild  (5000 K)", value: 5000 }, { label: "Warm  (4000 K)", value: 4000 }, { label: "Very warm  (3200 K)", value: 3200 }]; value: win.nearestTemp(win.dp.night.temp); minW: 190
                                enabledX: !!win.dp.night.installed; onPicked: v => backend.nightSet(!!win.dp.night.running, v) } }
                        Item { width: 1; height: 6 }
                    }
                    Card {
                        visible: win.page === "display"
                        title: "Sound"; icon: "sound"
                        sub: win.dp.audio.ok ? "Speakers and microphone" : (win.dp.audio.error || "Sound server not available")
                        Repeater {
                            model: [{ k: "sink", title: "Output", list: "sinks", dflt: "default_sink" }, { k: "source", title: "Input", list: "sources", dflt: "default_source" }]
                            delegate: Column {
                                id: snd
                                required property var modelData
                                readonly property var devs: win.dp.audio[modelData.list] || []
                                readonly property var cur: win.devOf(devs, win.dp.audio[modelData.dflt])
                                width: parent.width
                                Row2 { visible: snd.devs.length > 0; title: snd.modelData.title + " device"; sub: snd.modelData.k === "sink" ? "Where sound plays" : "Which microphone is used"
                                    Select { items: win.devItems(snd.devs); value: snd.cur ? snd.cur.name : ""; minW: 240
                                        onPicked: v => { const r = backend.audioSet(snd.modelData.k, "default", v); if (!r.ok) win.toast(r.msg, true); win.reloadDp() } } }
                                Row2 { visible: !!snd.cur; title: snd.modelData.title + " volume"; sub: snd.cur && snd.cur.mute ? "Muted" : "Switch off to mute"; divider: snd.modelData.k === "sink"
                                    Row { spacing: 12
                                        Toggle { anchors.verticalCenter: parent.verticalCenter; on: !!(snd.cur && !snd.cur.mute)
                                            onToggled: v => { backend.audioSet(snd.modelData.k, "mute", !v); win.reloadDp() } }
                                        Slide { id: vs; anchors.verticalCenter: parent.verticalCenter; width: 180; value: snd.cur ? snd.cur.vol : 0; enabledX: !!(snd.cur && !snd.cur.mute); onMoved: v => vT.restart() }
                                        Label { width: 42; anchors.verticalCenter: parent.verticalCenter; text: Math.round(vs.value) + "%"; color: win.gray; horizontalAlignment: Text.AlignRight }
                                        Timer { id: vT; interval: 120; onTriggered: backend.audioSet(snd.modelData.k, "volume", Math.round(vs.value)) }
                                    } }
                            }
                        }
                        Label { visible: !win.dp.audio.ok; width: parent.width; height: 50; verticalAlignment: Text.AlignVCenter; text: "Install or start PipeWire (pipewire-pulse) to control sound."; color: win.gray }
                        Item { width: 1; height: 6 }
                    }

                    // ───── motion ─────
                    Card {
                        visible: win.page === "appearance"
                        title: "Motion"; icon: "brush"
                        sub: "Smooth opening and closing of windows, and a gliding cursor in the terminal. Animations use a little more battery"
                        Row2 { title: "Window animations"; sub: "How windows open, close, move and how workspaces slide"
                            Select { items: [{ label: "Off", value: "off" }, { label: "Smooth", value: "smooth" }, { label: "Bouncy", value: "bouncy" }, { label: "Snappy", value: "snappy" }]; value: win.an.cfg.style || "off"; minW: 150; onPicked: v => win.setAnim("style", v) } }
                        Row2 { title: "Smooth cursor in the terminal"; sub: win.an.kitty ? "The text cursor glides from place to place in Kitty. Open Kitty windows update by themselves" : "Kitty is not installed"
                            Toggle { on: !!win.an.cfg.trail; enabledX: !!win.an.kitty; onToggled: v => win.setAnim("trail", v) } }
                        Item { width: 1; height: 6 }
                    }
                    // ───── appearance ─────
                    Card {
                        id: wallCard
                        visible: win.page === "appearance"
                        title: "Desktop wallpaper"; icon: "brush"
                        sub: win.ap.backend ? "Applied with " + win.ap.backend : "No wallpaper tool found. Install one: sudo apt install hyprpaper"
                        headerRight: [ Btn { primary: true; label: "Add image"; icon: "plus"; onClicked: win.pickImage("wall") } ]
                        Item {
                            width: parent.width; height: 214
                            Rectangle { id: wprev; x: 0; y: 6; width: 320; height: 200; radius: 16; color: "#0a0a0f"; border.width: 1; border.color: win.line; clip: true
                                Image { anchors.fill: parent; anchors.margins: 3; source: win.fileUrl(win.ap.wall.path); asynchronous: true; cache: false; sourceSize.width: 640; sourceSize.height: 400
                                    fillMode: win.ap.wall.fit === "contain" ? Image.PreserveAspectFit : Image.PreserveAspectCrop }
                                Label { visible: !win.ap.wall.path; anchors.centerIn: parent; text: "Nothing chosen yet"; color: win.dim; font.pixelSize: 13 }
                            }
                            Column {
                                x: 344; y: 10; width: parent.width - 344; spacing: 8
                                Label { text: win.ap.wall.path ? win.baseName(win.ap.wall.path) : "No wallpaper set"; font.pixelSize: 16; font.weight: Font.DemiBold; elide: Text.ElideMiddle; width: parent.width }
                                Label { text: "Click any picture below to use it. Your own images are copied to a safe folder, so they keep working if you move the original."; color: win.gray; font.pixelSize: 12; wrapMode: Text.WordWrap; width: parent.width }
                                Item { width: 1; height: 6 }
                                Row { spacing: 10
                                    Label { anchors.verticalCenter: parent.verticalCenter; text: "Fit"; color: win.gray; font.pixelSize: 13 }
                                    Select { items: [{ label: "Fill screen", value: "cover" }, { label: "Fit inside", value: "contain" }]; value: win.ap.wall.fit || "cover"; minW: 150; onPicked: v => backend.setFit(v) }
                                }
                            }
                        }
                        Item { width: 1; height: 6 }
                        Thumbs { groups: win.ap.groups; cur: win.ap.wall.path || ""; onPicked: p => backend.setWallpaper(p) }
                        Item { width: 1; height: 14 }
                    }
                    Card {
                        visible: win.page === "appearance"
                        title: "Lock screen"; icon: "lock"
                        sub: win.ap.lockInfo.installed ? "Background shown when you lock the screen" : "hyprlock is not installed. Settings are saved; install it with: sudo apt install hyprlock"
                        headerRight: [ Btn { visible: !!win.ap.lockInfo.hasConfig; label: "Restore original"; onClicked: backend.restoreLock() } ]
                        Item {
                            width: parent.width; height: 214
                            Rectangle { x: 0; y: 6; width: 320; height: 200; radius: 16; color: "#0a0a0f"; border.width: 1; border.color: win.line; clip: true
                                Image { anchors.fill: parent; anchors.margins: 3; asynchronous: true; cache: false; sourceSize.width: 640; sourceSize.height: 400; fillMode: Image.PreserveAspectCrop
                                    source: win.fileUrl(win.ap.lock.path || win.ap.wall.path) }
                                Rectangle { anchors.fill: parent; anchors.margins: 3; color: "black"; opacity: win.ap.lock.dim || 0 }
                                Label { anchors.horizontalCenter: parent.horizontalCenter; y: 52; text: "12:30"; font.pixelSize: 44; font.weight: Font.Light; color: "#ffe9be" }
                                Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: 118; width: 120; height: 26; radius: 13; color: "#99100d14"; border.width: 1; border.color: win.amber }
                            }
                            Column {
                                x: 344; y: 10; width: parent.width - 344; spacing: 4
                                Label { text: "Preview"; color: win.gray; font.pixelSize: 11; font.letterSpacing: 1 }
                                Label { text: "Blur is applied by the lock screen itself, so the preview shows only the dimming."; color: win.gray; font.pixelSize: 12; wrapMode: Text.WordWrap; width: parent.width }
                            }
                        }
                        Row2 {
                            title: "Same as desktop wallpaper"; sub: "The lock screen follows every wallpaper change"
                            Toggle { on: !!win.ap.lock.follow; onToggled: v => backend.setLockOptions(v, win.ap.lock.blur, win.ap.lock.dim) }
                        }
                        Row2 {
                            title: "Blur"; sub: "Softens the picture behind the clock and the unlock box"
                            Select { items: [{ label: "Off", value: "off" }, { label: "Soft", value: "soft" }, { label: "Strong", value: "strong" }]; value: win.ap.lock.blur || "soft"; minW: 140
                                onPicked: v => backend.setLockOptions(!!win.ap.lock.follow, v, win.ap.lock.dim) }
                        }
                        Row2 {
                            title: "Darkening"; sub: "Makes the text easier to read on bright pictures"
                            Select { items: [{ label: "None", value: 0 }, { label: "Light", value: 0.15 }, { label: "Medium", value: 0.3 }, { label: "Dark", value: 0.5 }]; value: win.nearestDim(win.ap.lock.dim); minW: 140
                                onPicked: v => backend.setLockOptions(!!win.ap.lock.follow, win.ap.lock.blur, v) }
                        }
                        Row2 {
                            visible: !win.ap.lock.follow
                            title: "Lock screen picture"; sub: "Pick a different picture just for the lock screen"
                            Btn { label: "Add image"; icon: "plus"; onClicked: win.pickImage("lock") }
                        }
                        Item { visible: !win.ap.lock.follow; width: parent.width; height: 14 }
                        Thumbs { visible: !win.ap.lock.follow; groups: win.ap.groups; cur: win.ap.lock.path || ""; onPicked: p => backend.setLockImage(p) }
                        Item { width: 1; height: 10 }
                    }
                    Card {
                        visible: win.page === "appearance"
                        title: "Login screen"; icon: "user"; sub: "The greeter has its own settings, handled in a later step"
                        Row2 { title: "Login screen background"; divider: false
                            Rectangle { width: sn2.implicitWidth + 16; height: 22; radius: 11; color: "#1affffff"; anchors.verticalCenter: parent.verticalCenter; Label { id: sn2; anchors.centerIn: parent; text: "Soon"; font.pixelSize: 10; color: win.gray } } }
                        Item { width: 1; height: 6 }
                    }

                    // ───── coming soon ─────
                    Card {
                        visible: win.page !== "overview" && win.page !== "power" && win.page !== "performance" && win.page !== "users" && win.page !== "appearance" && win.page !== "display" && win.page !== "network" && win.page !== "input" && win.page !== "shell"
                        title: win.curPage.name; icon: win.curPage.icon; sub: "Planned for the next steps"
                        Repeater {
                            model: win.curPage.soon || []
                            delegate: Row2 { required property var modelData; required property int index; title: modelData; divider: index > 0
                                Glyph { name: "chev"; size: 14; color: win.dim } }
                        }
                        Item { width: 1; height: 6 }
                    }
                }
            }
        }

        // ── toast ──
        Rectangle {
            visible: win.toastMsg !== ""
            anchors.horizontalCenter: content.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 26
            width: tl2.implicitWidth + 44; height: 44; radius: 22
            color: win.toastBad ? "#f0451a1a" : "#f0171106"; border.width: 1; border.color: win.toastBad ? "#aaef4444" : "#aaf59e0b"
            Glyph { x: 16; anchors.verticalCenter: parent.verticalCenter; name: win.toastBad ? "close" : "check"; size: 16; color: win.toastBad ? win.danger : win.amberHi }
            Label { id: tl2; x: 40; anchors.verticalCenter: parent.verticalCenter; text: win.toastMsg; font.pixelSize: 13 }
        }
    }

    // ═════════ select popup ═════════
    Item {
        anchors.fill: parent; z: 150; visible: win.pop !== null
        MouseArea { anchors.fill: parent; onClicked: win.pop = null }
        Rectangle {
            visible: win.pop !== null
            x: win.pop ? win.pop.x : 0; y: win.pop ? win.pop.y : 0; width: win.pop ? win.pop.w : 0
            height: win.pop ? win.pop.items.length * 38 + 12 : 0
            radius: 16; color: "#f2121018"; border.width: 1; border.color: "#33ffffff"
            Column {
                x: 6; y: 6; width: parent.width - 12
                Repeater {
                    model: win.pop ? win.pop.items : []
                    delegate: Rectangle {
                        required property var modelData
                        width: parent.width; height: 38; radius: 11
                        color: pm.containsMouse ? "#26f59e0b" : "transparent"
                        Label { x: 12; anchors.verticalCenter: parent.verticalCenter; text: modelData.label; color: win.pop && modelData.value === win.pop.cur ? win.amberHi : win.star }
                        Glyph { visible: win.pop && modelData.value === win.pop.cur; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; name: "check"; size: 15; color: win.amberHi }
                        MouseArea { id: pm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { const v = modelData.value, f = win.pop.pick; win.pop = null; f(v) } }
                    }
                }
            }
        }
    }

    // ═════════ new schedule dialog ═════════
    Item {
        anchors.fill: parent; z: 120; visible: win.dlg !== null && win.dlg.kind === "sched"
        Rectangle { anchors.fill: parent; color: "#99000000"; radius: 22 }
        MouseArea { anchors.fill: parent; onClicked: win.dlg = null }
        Rectangle {
            id: dpanel
            anchors.centerIn: parent; width: 480; height: dcol.height + 48; radius: 24
            color: "#f50f0d14"; border.width: 1; border.color: "#33ffffff"
            MouseArea { anchors.fill: parent }
            Column {
                id: dcol; x: 24; y: 24; width: parent.width - 48; spacing: 0
                Label { text: "New scheduled action"; font.pixelSize: 19; font.weight: Font.DemiBold; bottomPadding: 14 }
                Row2 { divider: false; title: "Action"; Select { items: win.actOpts; value: win.dlg && win.dlg.action ? win.dlg.action : ""; onPicked: v => { const d = Object.assign({}, win.dlg); d.action = v; win.dlg = d } } }
                Row2 { title: "Repeat"; Select { items: win.repOpts; value: win.dlg && win.dlg.rep ? win.dlg.rep : ""; onPicked: v => { const d = Object.assign({}, win.dlg); d.rep = v; win.dlg = d } } }
                Item { visible: !!(win.dlg && win.dlg.rep === "custom"); width: parent.width; height: visible ? 56 : 0
                    Row { anchors.verticalCenter: parent.verticalCenter; spacing: 6
                        Repeater {
                            model: ["M", "T", "W", "T", "F", "S", "S"]
                            delegate: Rectangle {
                                required property string modelData
                                required property int index
                                readonly property bool on: !!(win.dlg && win.dlg.days && win.dlg.days.indexOf(index) >= 0)
                                width: 38; height: 38; radius: 19; color: on ? win.amber : "#16ffffff"; border.width: on ? 0 : 1; border.color: win.line
                                Label { anchors.centerIn: parent; text: modelData; font.weight: Font.DemiBold; color: parent.on ? "#140d02" : win.star }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: { const d = Object.assign({}, win.dlg); const a = d.days.slice(); const i = a.indexOf(index); if (i >= 0) a.splice(i, 1); else a.push(index); d.days = a; win.dlg = d } }
                            }
                        }
                    }
                }
                Row2 { height: 90; title: "Time"; sub: win.dlg && win.dlg.rep === "once" ? "Next time it is this hour" : ""
                    TimeBox { h: win.dlg && win.dlg.h !== undefined ? win.dlg.h : 0; m: win.dlg && win.dlg.m !== undefined ? win.dlg.m : 0; onEdited: (hh, mm) => { const d = Object.assign({}, win.dlg); d.h = hh; d.m = mm; win.dlg = d } } }
                Row2 { visible: !!(win.dlg && (win.dlg.action === "poweroff" || win.dlg.action === "reboot")); height: visible ? 56 : 0
                    title: "Warn me 60 seconds before"; sub: "A notification lets you cancel"
                    Toggle { on: win.dlg && win.dlg.warn !== undefined ? win.dlg.warn : true; onToggled: v => { const d = Object.assign({}, win.dlg); d.warn = v; win.dlg = d } } }
                Item { width: 1; height: 16 }
                Row { anchors.right: parent.right; spacing: 10
                    Btn { label: "Cancel"; onClicked: win.dlg = null }
                    Btn { primary: true; label: "Add"; icon: "check"
                        onClicked: {
                            const d = win.dlg
                            const r = backend.addSchedule({ action: d.action, kind: d.rep, time: win.pad(d.h) + ":" + win.pad(d.m), days: d.days, warn: d.warn })
                            if (r.ok) { win.dlg = null; win.refreshSched() }
                            win.toast(r.msg, !r.ok)
                        } }
                }
            }
        }
    }


    // ═════════ password dialog ═════════
    Item {
        id: pwDlg
        anchors.fill: parent; z: 120; visible: win.dlg !== null && win.dlg.kind === "password"
        readonly property bool okLen: pf1.text.length >= 8
        readonly property bool match: pf1.text === pf2.text && pf2.text.length > 0
        function submit() { if (okLen && match) { backend.setPassword(pf1.text); pf1.clear(); pf2.clear(); win.dlg = null } }
        onVisibleChanged: if (visible) { pf1.clear(); pf2.clear(); pf1.focusIt() }
        Rectangle { anchors.fill: parent; color: "#99000000"; radius: 22 }
        MouseArea { anchors.fill: parent; onClicked: win.dlg = null }
        Rectangle {
            anchors.centerIn: parent; width: 440; height: pcol.height + 48; radius: 24; color: "#f50f0d14"; border.width: 1; border.color: "#33ffffff"
            MouseArea { anchors.fill: parent }
            Column {
                id: pcol; x: 24; y: 24; width: parent.width - 48; spacing: 12
                Label { text: "Change password"; font.pixelSize: 19; font.weight: Font.DemiBold }
                Field { id: pf1; width: parent.width; secret: true; placeholder: "New password (8+ characters)"; onAccepted: pf2.focusIt() }
                Field { id: pf2; width: parent.width; secret: true; placeholder: "Repeat new password"; onAccepted: pwDlg.submit() }
                Label { width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 12
                    color: pf1.text.length > 0 && !pwDlg.okLen ? win.danger : (pf2.text.length > 0 && !pwDlg.match ? win.danger : win.gray)
                    text: pf1.text.length > 0 && !pwDlg.okLen ? "Use at least 8 characters" : (pf2.text.length > 0 && !pwDlg.match ? "The two passwords are different" : "Then approve with your current password (or fingerprint) when asked.") }
                Row { anchors.right: parent.right; spacing: 10
                    Btn { label: "Cancel"; onClicked: { pf1.clear(); pf2.clear(); win.dlg = null } }
                    Btn { primary: true; label: "Change"; enabledX: pwDlg.okLen && pwDlg.match; onClicked: pwDlg.submit() }
                }
            }
        }
    }

    // ═════════ add fingerprint dialog ═════════
    Item {
        anchors.fill: parent; z: 120; visible: win.dlg !== null && win.dlg.kind === "enroll"
        Rectangle { anchors.fill: parent; color: "#99000000"; radius: 22 }
        MouseArea { anchors.fill: parent; onClicked: { if (win.dlg && win.dlg.state !== "running") win.dlg = null } }
        Rectangle {
            anchors.centerIn: parent; width: 460; height: ecol.height + 48; radius: 24; color: "#f50f0d14"; border.width: 1; border.color: "#33ffffff"
            MouseArea { anchors.fill: parent }
            Column {
                id: ecol; x: 24; y: 24; width: parent.width - 48; spacing: 14
                Label { text: "Add a fingerprint"; font.pixelSize: 19; font.weight: Font.DemiBold }
                Row2 { visible: win.dlg && win.dlg.kind === "enroll" && win.dlg.state === "idle"; height: visible ? 56 : 0; divider: false; title: "Finger"
                    Select { items: (win.dlg && win.dlg.free ? win.dlg.free : []).map(f => ({ label: win.fingerName(f), value: f })); value: win.dlg ? win.dlg.finger : ""; minW: 210
                        onPicked: v => { const d = Object.assign({}, win.dlg); d.finger = v; win.dlg = d } } }
                Item {
                    visible: win.dlg && win.dlg.kind === "enroll" && win.dlg.state !== "idle"; width: parent.width; height: visible ? 150 : 0
                    Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: 4; width: 112; height: 112; radius: 56; color: "transparent"; border.width: 3
                        border.color: win.dlg && win.dlg.state === "done" ? win.amberHi : (win.dlg && win.dlg.state === "failed" ? win.danger : "#55f59e0b")
                        Glyph { anchors.centerIn: parent; name: win.dlg && win.dlg.state === "done" ? "check" : (win.dlg && win.dlg.state === "failed" ? "close" : "shield"); size: 46; color: win.dlg && win.dlg.state === "failed" ? win.danger : win.amberHi }
                    }
                    Row { anchors.horizontalCenter: parent.horizontalCenter; y: 126; spacing: 7
                        Repeater { model: 10; delegate: Rectangle { required property int index; width: 9; height: 9; radius: 5; color: win.dlg && index < win.dlg.passed ? win.amber : "#26ffffff" } }
                    }
                }
                Label { visible: win.dlg && win.dlg.kind === "enroll" && win.dlg.state !== "idle"; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; font.pixelSize: 14
                    text: win.dlg && win.dlg.kind === "enroll" ? win.dlg.msg : ""; color: win.dlg && win.dlg.state === "failed" ? win.danger : win.star }
                Label { visible: win.dlg && win.dlg.kind === "enroll" && win.dlg.state === "idle"; width: parent.width; wrapMode: Text.WordWrap; color: win.gray; font.pixelSize: 13
                    text: "You will touch the reader several times. Lift and place the same finger each time, slightly changing the angle." }
                Row { anchors.right: parent.right; spacing: 10
                    Btn { label: win.dlg && win.dlg.state === "done" ? "Close" : "Cancel"; onClicked: { backend.cancelEnroll(); win.dlg = null; win.reloadAcct() } }
                    Btn { visible: win.dlg && win.dlg.kind === "enroll" && (win.dlg.state === "idle" || win.dlg.state === "failed"); primary: true; label: win.dlg && win.dlg.state === "failed" ? "Try again" : "Start"
                        onClicked: { const d = Object.assign({}, win.dlg); d.state = "running"; d.passed = 0; d.msg = "Place your finger on the reader"; win.dlg = d; backend.enrollFinger(d.finger) } }
                }
            }
        }
    }

    // ═════════ add pinned app ═════════
    Item {
        anchors.fill: parent; z: 121; visible: win.dlg !== null && win.dlg.kind === "addapp"
        onVisibleChanged: if (visible) { apq.clear(); apq.focusIt() }
        Rectangle { anchors.fill: parent; color: "#99000000"; radius: 22 }
        MouseArea { anchors.fill: parent; onClicked: win.dlg = null }
        Rectangle {
            id: apBox
            anchors.centerIn: parent; width: 480; height: Math.min(560, parent.height - 60); radius: 24; color: "#f50f0d14"; border.width: 1; border.color: "#33ffffff"
            MouseArea { anchors.fill: parent }
            Column { x: 22; y: 20; width: parent.width - 44; spacing: 10
                Row { width: parent.width
                    Label { text: "Add an app to the dock"; font.pixelSize: 19; font.weight: Font.DemiBold; width: parent.width - 90; anchors.verticalCenter: parent.verticalCenter }
                    Btn { label: "Cancel"; onClicked: win.dlg = null } }
                Field { id: apq; width: parent.width; placeholder: "Search apps" }
                ListView { id: apl; width: parent.width; height: apBox.height - 150; clip: true; boundsBehavior: Flickable.StopAtBounds
                    model: win.allApps.filter(a => a.name.toLowerCase().indexOf(apq.text.toLowerCase()) >= 0)
                    delegate: Rectangle { required property var modelData; width: apl.width; height: 40; radius: 10; color: am.containsMouse ? "#14ffffff" : "transparent"
                        Label { x: 10; anchors.verticalCenter: parent.verticalCenter; text: modelData.name; font.pixelSize: 14; elide: Text.ElideRight; width: parent.width - 20 }
                        MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.addPinned(parent.modelData.id) } } }
            }
        }
    }

    // ═════════ in-app image picker ═════════
    Item {
        anchors.fill: parent; z: 122; visible: win.dlg !== null && win.dlg.kind === "imgpick"
        Rectangle { anchors.fill: parent; color: "#99000000"; radius: 22 }
        MouseArea { anchors.fill: parent; onClicked: win.dlg = null }
        Rectangle {
            id: ipBox
            anchors.centerIn: parent; width: Math.min(720, parent.width - 60); height: Math.min(580, parent.height - 60); radius: 24; color: "#f50f0d14"; border.width: 1; border.color: "#33ffffff"
            MouseArea { anchors.fill: parent }
            Column { x: 22; y: 20; width: parent.width - 44; spacing: 10
                Row { width: parent.width; spacing: 10
                    Label { anchors.verticalCenter: parent.verticalCenter; text: "Choose an image"; font.pixelSize: 19; font.weight: Font.DemiBold; width: parent.width - 90 }
                    Btn { label: "Cancel"; onClicked: win.dlg = null }
                }
                Flow { width: parent.width; spacing: 8
                    Repeater { model: win.br.places
                        delegate: Rectangle { required property var modelData
                            width: pl.implicitWidth + 24; height: 30; radius: 15; color: win.br.path === modelData.path ? win.amber : "#16ffffff"; border.width: 1; border.color: win.line
                            Label { id: pl; anchors.centerIn: parent; text: modelData.name; font.pixelSize: 12; color: win.br.path === parent.modelData.path ? "#140d02" : win.star }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.browseTo(parent.modelData.path) } } }
                }
                Row { width: parent.width; spacing: 10
                    Btn { visible: win.br.parent !== ""; label: "Up"; onClicked: win.browseTo(win.br.parent) }
                    Label { anchors.verticalCenter: parent.verticalCenter; text: win.br.path; color: win.gray; font.pixelSize: 12; elide: Text.ElideMiddle; width: parent.width - 80 }
                }
                Rectangle { width: parent.width; height: 1; color: win.line }
                Flickable {
                    id: ipf
                    width: parent.width; height: ipBox.height - 190; clip: true; contentHeight: ipc2.height; boundsBehavior: Flickable.StopAtBounds
                    Column { id: ipc2; width: ipf.width; spacing: 10
                        Label { visible: win.br.error !== ""; text: win.br.error; color: win.danger; font.pixelSize: 13 }
                        Repeater { model: win.br.dirs
                            delegate: Rectangle { required property string modelData
                                width: ipc2.width; height: 38; radius: 10; color: dm.containsMouse ? "#14ffffff" : "transparent"
                                Glyph { x: 8; anchors.verticalCenter: parent.verticalCenter; name: "folder"; size: 16; color: win.amber }
                                Label { x: 38; anchors.verticalCenter: parent.verticalCenter; text: parent.modelData; font.pixelSize: 13; elide: Text.ElideRight; width: parent.width - 50 }
                                MouseArea { id: dm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.browseTo(win.br.path + "/" + parent.modelData) } } }
                        Flow { width: parent.width; spacing: 10
                            Repeater { model: win.br.images
                                delegate: Rectangle { required property string modelData
                                    width: 150; height: 112; radius: 12; color: "#10ffffff"; border.width: 1; border.color: im.containsMouse ? win.amber : win.line
                                    Image { x: 4; y: 4; width: parent.width - 8; height: 84; source: win.fileUrl(win.br.path + "/" + parent.modelData); asynchronous: true; cache: false
                                        sourceSize.width: 300; sourceSize.height: 180; fillMode: Image.PreserveAspectCrop }
                                    Label { x: 6; y: 90; width: parent.width - 12; text: parent.modelData; font.pixelSize: 11; color: win.gray; elide: Text.ElideMiddle }
                                    MouseArea { id: im; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: { const t = win.dlg.target, f = win.br.path + "/" + parent.modelData; win.dlg = null; win.imagePicked(t, f) } } } } }
                        Label { visible: win.br.dirs.length === 0 && win.br.images.length === 0 && win.br.error === ""; text: "This folder has no pictures or folders."; color: win.gray; font.pixelSize: 13 }
                    }
                }
            }
        }
    }

    // ═════════ wifi password ═════════
    Item {
        anchors.fill: parent; z: 120; visible: win.dlg !== null && win.dlg.kind === "wifipw"
        onVisibleChanged: if (visible) { wpf.clear(); wpf.focusIt() }
        Rectangle { anchors.fill: parent; color: "#99000000"; radius: 22 }
        MouseArea { anchors.fill: parent; onClicked: win.dlg = null }
        Rectangle {
            anchors.centerIn: parent; width: 440; height: wc.height + 48; radius: 24; color: "#f50f0d14"; border.width: 1; border.color: "#33ffffff"
            MouseArea { anchors.fill: parent }
            Column { id: wc; x: 24; y: 24; width: parent.width - 48; spacing: 12
                Label { text: "Connect to " + (win.dlg ? win.dlg.ssid : ""); font.pixelSize: 19; font.weight: Font.DemiBold; elide: Text.ElideRight; width: parent.width }
                Field { id: wpf; width: parent.width; secret: true; placeholder: "Wi-Fi password"
                    onAccepted: { const s = win.dlg.ssid; win.dlg = null; win.netBusy = true; backend.wifiConnect(s, wpf.text) } }
                Row { anchors.right: parent.right; spacing: 10
                    Btn { label: "Cancel"; onClicked: win.dlg = null }
                    Btn { primary: true; label: "Connect"; onClicked: { const s = win.dlg.ssid; win.dlg = null; win.netBusy = true; backend.wifiConnect(s, wpf.text) } }
                }
            }
        }
    }

    // ═════════ keep display settings? ═════════
    Item {
        anchors.fill: parent; z: 125; visible: win.dlg !== null && win.dlg.kind === "keepdisp"
        Rectangle { anchors.fill: parent; color: "#99000000"; radius: 22 }
        MouseArea { anchors.fill: parent }
        Rectangle {
            anchors.centerIn: parent; width: 440; height: kc.height + 48; radius: 24; color: "#f50f0d14"; border.width: 1; border.color: "#33ffffff"
            Column { id: kc; x: 24; y: 24; width: parent.width - 48; spacing: 12
                Label { text: "Keep these display settings?"; font.pixelSize: 19; font.weight: Font.DemiBold }
                Label { width: parent.width; wrapMode: Text.WordWrap; color: win.gray; font.pixelSize: 13
                    text: "If you can read this, the screen works. Going back to the previous settings in " + (win.dlg ? win.dlg.left : 0) + " seconds unless you keep them." }
                Row { anchors.right: parent.right; spacing: 10
                    Btn { label: "Revert"; onClicked: win.revertDisplay() }
                    Btn { primary: true; label: "Keep changes"; onClicked: win.keepDisplay() }
                }
            }
        }
    }
    Timer {
        interval: 1000; repeat: true; running: win.dlg !== null && win.dlg.kind === "keepdisp"
        onTriggered: { const d = Object.assign({}, win.dlg); d.left--; if (d.left <= 0) win.revertDisplay(); else win.dlg = d }
    }

    // ═════════ paste image path dialog (fallback when no file chooser) ═════════
    Item {
        anchors.fill: parent; z: 120; visible: win.dlg !== null && win.dlg.kind === "addpath"
        onVisibleChanged: if (visible) { apf.clear(); apf.focusIt() }
        Rectangle { anchors.fill: parent; color: "#99000000"; radius: 22 }
        MouseArea { anchors.fill: parent; onClicked: win.dlg = null }
        Rectangle {
            anchors.centerIn: parent; width: 500; height: apc.height + 48; radius: 24; color: "#f50f0d14"; border.width: 1; border.color: "#33ffffff"
            MouseArea { anchors.fill: parent }
            Column {
                id: apc; x: 24; y: 24; width: parent.width - 48; spacing: 12
                Label { text: "Add an image"; font.pixelSize: 19; font.weight: Font.DemiBold }
                Label { width: parent.width; wrapMode: Text.WordWrap; color: win.gray; font.pixelSize: 13; text: "No file chooser is available here. Paste the full path of a jpg, png or webp, for example /home/you/Downloads/space.jpg" }
                Field { id: apf; width: parent.width; placeholder: "/home/…/picture.jpg"; onAccepted: { const t = win.dlg ? win.dlg.target : "wall"; win.dlg = null; win.imagePicked(t, apf.text.trim()) } }
                Row { anchors.right: parent.right; spacing: 10
                    Btn { label: "Cancel"; onClicked: win.dlg = null }
                    Btn { primary: true; label: "Add"; onClicked: { const t = win.dlg ? win.dlg.target : "wall"; win.dlg = null; win.imagePicked(t, apf.text.trim()) } }
                }
            }
        }
    }

    // ═════════ delete fingerprint dialog ═════════
    Item {
        anchors.fill: parent; z: 120; visible: win.dlg !== null && win.dlg.kind === "delfinger"
        Rectangle { anchors.fill: parent; color: "#99000000"; radius: 22 }
        MouseArea { anchors.fill: parent; onClicked: win.dlg = null }
        Rectangle {
            anchors.centerIn: parent; width: 420; height: dfc.height + 48; radius: 24; color: "#f50f0d14"; border.width: 1; border.color: "#33ffffff"
            MouseArea { anchors.fill: parent }
            Column {
                id: dfc; x: 24; y: 24; width: parent.width - 48; spacing: 12
                Label { text: win.dlg && win.dlg.kind === "delfinger" ? "Remove " + win.fingerName(win.dlg.finger).toLowerCase() + "?" : ""; font.pixelSize: 19; font.weight: Font.DemiBold }
                Label { width: parent.width; wrapMode: Text.WordWrap; color: win.gray; font.pixelSize: 13; text: "You can add it again at any time. Keep at least one finger or your password to unlock." }
                Row { anchors.right: parent.right; spacing: 10
                    Btn { label: "Cancel"; onClicked: win.dlg = null }
                    Btn { danger: true; label: "Remove"; onClicked: { const r = backend.deleteFinger(win.dlg.finger); win.dlg = null; win.toast(r.msg, !r.ok); win.reloadAcct() } }
                }
            }
        }
    }

    // ═════════ firewall report dialog ═════════
    Item {
        anchors.fill: parent; z: 120; visible: win.dlg !== null && win.dlg.kind === "fwreport"
        Rectangle { anchors.fill: parent; color: "#99000000"; radius: 22 }
        MouseArea { anchors.fill: parent; onClicked: win.dlg = null }
        Rectangle {
            anchors.centerIn: parent; width: Math.min(720, win.width - 80); height: Math.min(520, win.height - 80); radius: 24; color: "#f50f0d14"; border.width: 1; border.color: "#33ffffff"
            MouseArea { anchors.fill: parent }
            Label { x: 24; y: 22; text: "Firewall rules"; font.pixelSize: 19; font.weight: Font.DemiBold }
            Flickable {
                x: 24; y: 64; width: parent.width - 48; height: parent.height - 64 - 70; clip: true; contentHeight: rep.implicitHeight + 10; contentWidth: width
                Text { id: rep; width: parent.width; wrapMode: Text.WrapAnywhere; color: win.star; font.family: "monospace"; font.pixelSize: 12; textFormat: Text.PlainText; text: win.dlg && win.dlg.kind === "fwreport" ? win.dlg.text : "" }
            }
            Btn { anchors.right: parent.right; anchors.rightMargin: 24; anchors.bottom: parent.bottom; anchors.bottomMargin: 20; primary: true; label: "Close"; onClicked: win.dlg = null }
        }
    }

    // ═════════ end-process dialog ═════════
    Item {
        anchors.fill: parent; z: 120; visible: win.dlg !== null && win.dlg.kind === "kill"
        Rectangle { anchors.fill: parent; color: "#99000000"; radius: 22 }
        MouseArea { anchors.fill: parent; onClicked: win.dlg = null }
        Rectangle {
            anchors.centerIn: parent; width: 440; height: kcol.height + 48; radius: 24; color: "#f50f0d14"; border.width: 1; border.color: "#33ffffff"
            MouseArea { anchors.fill: parent }
            Column {
                id: kcol; x: 24; y: 24; width: parent.width - 48; spacing: 10
                Label { text: win.dlg && win.dlg.kind === "kill" ? "End " + win.dlg.name + "?" : ""; font.pixelSize: 19; font.weight: Font.DemiBold }
                Label { width: parent.width; wrapMode: Text.WordWrap; color: win.gray; font.pixelSize: 13
                    text: win.dlg && win.dlg.kind === "kill" ? (win.dlg.count > 1 ? win.dlg.count + " processes will be asked to quit. " : "") + "Unsaved work in it may be lost. If it does not close, use Force quit." : "" }
                Item { width: 1; height: 6 }
                Row { anchors.right: parent.right; spacing: 10
                    Btn { label: "Cancel"; onClicked: win.dlg = null }
                    Btn { danger: true; label: "Force quit"; onClicked: { const r = backend.killProcs(win.dlg.pids, true); win.dlg = null; win.toast(r.msg, !r.ok); win.refreshPerf() } }
                    Btn { primary: true; label: "End"; onClicked: { const r = backend.killProcs(win.dlg.pids, false); win.dlg = null; win.toast(r.msg, !r.ok); win.refreshPerf() } }
                }
            }
        }
    }

    Item { focus: true; Keys.onPressed: e => { if (e.key === Qt.Key_Escape) { if (win.pop) win.pop = null; else if (win.dlg) win.dlg = null } else if (e.key === Qt.Key_F && (e.modifiers & Qt.ControlModifier)) searchIn.forceActiveFocus(); else if (e.key === Qt.Key_Q && (e.modifiers & Qt.ControlModifier)) win.close(); else return; e.accepted = true } }

    // ═════════ edge resizing ═════════
    Repeater {
        model: [[Qt.LeftEdge, 0, 0, 5, 1], [Qt.RightEdge, 1, 0, 5, 1], [Qt.TopEdge, 0, 0, 1, 5], [Qt.BottomEdge, 0, 1, 1, 5],
                [Qt.LeftEdge | Qt.TopEdge, 0, 0, 12, 12], [Qt.RightEdge | Qt.TopEdge, 1, 0, 12, 12], [Qt.LeftEdge | Qt.BottomEdge, 0, 1, 12, 12], [Qt.RightEdge | Qt.BottomEdge, 1, 1, 12, 12]]
        MouseArea {
            required property var modelData
            visible: !win.maxed
            x: modelData[1] === 1 ? win.width - width : 0; y: modelData[2] === 1 ? win.height - height : 0
            width: modelData[3] === 1 ? win.width : modelData[3]; height: modelData[4] === 1 ? win.height : modelData[4]
            z: 300
            cursorShape: { const e = modelData[0]; if (e === Qt.LeftEdge || e === Qt.RightEdge) return Qt.SizeHorCursor; if (e === Qt.TopEdge || e === Qt.BottomEdge) return Qt.SizeVerCursor; return (e === (Qt.LeftEdge | Qt.TopEdge) || e === (Qt.RightEdge | Qt.BottomEdge)) ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor }
            onPressed: win.startSystemResize(modelData[0])
        }
    }
}
