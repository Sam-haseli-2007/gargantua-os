import QtQuick
import QtQuick.Window

Window {
    id: win
    visible: true
    width: 1180; height: 740
    minimumWidth: 760; minimumHeight: 480
    color: "transparent"
    flags: Qt.Window | Qt.FramelessWindowHint
    title: chooser ? (ch.title || "Choose") : "Files"

    // ───────── theme ─────────
    readonly property color amber: "#f59e0b"
    readonly property color amberHi: "#fbbf24"
    readonly property color star: "#f3f4f6"
    readonly property color gray: "#9ca3af"
    readonly property color dim: "#6b7280"
    readonly property color line: "#1fffffff"
    readonly property color danger: "#ef4444"
    readonly property string uiFont: {
        const have = Qt.fontFamilies()
        const want = ["Outfit", "Inter", "Lexend", "Cantarell", "Noto Sans", "DejaVu Sans"]
        for (let i = 0; i < want.length; i++) if (have.indexOf(want[i]) >= 0) return want[i]
        return "sans-serif"
    }
    readonly property var ch: backend.chooserInfo()
    readonly property bool chooser: ch.mode !== undefined
    readonly property bool maxed: visibility === Window.Maximized || visibility === Window.FullScreen
    readonly property int sideW: 232

    // ───────── state ─────────
    property var tabs: []
    property int cur: 0
    readonly property var tab: tabs.length > 0 ? tabs[Math.min(cur, tabs.length - 1)] : ({ path: "/", back: [], fwd: [] })
    readonly property string path: tab.path
    property bool showHidden: false
    property string viewMode: "grid"
    property int zoom: 96
    property string sortKey: "name"
    property bool sortAsc: true
    property bool foldersFirst: true
    property bool groupDates: true
    property var entries: []
    property var rows: []
    property var flat: []
    property var rowOf: ({})
    property var sel: ({})
    property int selTick: 0
    property string focusPath: ""
    property string anchorPath: ""
    property string filterText: ""
    property bool searchMode: false
    property bool searching: false
    property int searchTok: 0
    property var searchRes: []
    property string loadError: ""
    property var pendingSelect: []
    property var places: []
    property var volumes: []
    property var marks: []
    property var ops: ({})
    property int opsTick: 0
    property var clip: ({ paths: [], cut: false })
    property var menu: null
    property var dlg: null
    property string dragData: ""
    property bool editPath: false
    property real viewW: view.width
    readonly property int cellW: zoom + 40
    readonly property int cellH: zoom + 68
    readonly property int cols: viewMode === "grid" ? Math.max(1, Math.floor((viewW - 24) / cellW)) : 1
    readonly property bool inTrash: path === "trash:///"
    readonly property int selCount: { selTick; return Object.keys(sel).length }
    readonly property var selPaths: { selTick; return Object.keys(sel) }

    // ───────── helpers ─────────
    function baseName(p) { if (p === "trash:///") return "Trash"; if (p === "/") return "Computer"; if (p === backend.home()) return "Home"; const s = p.replace(/\/+$/, ""); return s.substring(s.lastIndexOf("/") + 1) || "/" }
    function human(n) {
        if (n < 1024) return n + " B"
        const u = ["KB", "MB", "GB", "TB"]; let i = -1
        do { n /= 1024; i++ } while (n >= 1024 && i < 3)
        return n.toFixed(n < 10 ? 1 : 0) + " " + u[i]
    }
    function dateText(ts) {
        const d = new Date(ts * 1000), n = new Date()
        const same = d.toDateString() === n.toDateString()
        return same ? Qt.formatDateTime(d, "HH:mm") : Qt.formatDateTime(d, d.getFullYear() === n.getFullYear() ? "d MMM, HH:mm" : "d MMM yyyy")
    }
    function groupLabel(ts) {
        const d = new Date(ts * 1000), n = new Date()
        const day = x => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime()
        const diff = Math.round((day(n) - day(d)) / 86400000)
        if (diff <= 0) return "Today"
        if (diff === 1) return "Yesterday"
        if (diff <= 7) return "Previous 7 Days"
        if (diff <= 30) return "Previous 30 Days"
        if (d.getFullYear() === n.getFullYear()) return Qt.formatDateTime(d, "MMMM")
        return Qt.formatDateTime(d, "yyyy")
    }
    function setSel(map, focus) { sel = map; selTick++; if (focus !== undefined) focusPath = focus }
    function selectOnly(p) { const m = {}; m[p] = true; setSel(m, p); anchorPath = p }
    function toast(msg) { dlg = { kind: "info", title: "Heads up", message: msg } }

    // ───────── loading / layout ─────────
    function colsNow() { return cols }
    function load(keep) {
        loadError = ""
        searchMode = false; backend.cancelSearch(); searching = false
        const res = backend.listDir(path, showHidden)
        if (res.length === 1 && res[0].error) { loadError = res[0].error; entries = [] } else entries = res
        backend.watch(path === "trash:///" ? [] : [path])
        if (!keep) { sel = {}; selTick++; focusPath = ""; anchorPath = "" }
        else { const m = {}; for (const p in sel) if (entries.some(e => e.path === p)) m[p] = true; sel = m; selTick++ }
        applyFolderPrefs()
        layout()
        if (pendingSelect.length > 0) {
            const m = {}; pendingSelect.forEach(p => m[p] = true)
            setSel(m, pendingSelect[0]); anchorPath = pendingSelect[0]
            pendingSelect = []
            Qt.callLater(() => scrollTo(focusPath))
        }
    }
    function applyFolderPrefs() {
        const prefs = backend.setting("folderPrefs") || {}
        let p = prefs[path]
        if (!p && path === backend.home() + "/Downloads") p = { key: "modified", asc: false }
        if (p) { sortKey = p.key; sortAsc = p.asc }
        else { sortKey = "name"; sortAsc = true }
    }
    function saveFolderPrefs() {
        const prefs = backend.setting("folderPrefs") || {}
        prefs[path] = { key: sortKey, asc: sortAsc }
        backend.setSetting("folderPrefs", prefs)
    }
    function matches(e) {
        if (filterText === "" || searchMode) return true
        return e.name.toLowerCase().indexOf(filterText.toLowerCase()) >= 0
    }
    function chooserOk(e) {
        if (!chooser || e.dir) return true
        const f = ch.filters || []
        if (f.length === 0 || !win.activeFilter) return true
        const pats = win.activeFilter[1] || []
        if (pats.length === 0) return true
        const n = e.name.toLowerCase()
        return pats.some(g => { const r = new RegExp("^" + g.toLowerCase().replace(/[.+^${}()|\\]/g, "\\$&").replace(/\*/g, ".*").replace(/\?/g, ".") + "$"); return r.test(n) })
    }
    property var activeFilter: ch.filters && ch.filters.length > 0 ? ch.filters[0] : null
    onActiveFilterChanged: layout()
    function sorted(list) {
        const k = sortKey, dir = sortAsc ? 1 : -1
        const grouped = groupDates && k === "modified" && !searchMode
        const a = list.slice()
        a.sort((x, y) => {
            if (foldersFirst && !grouped && x.dir !== y.dir) return x.dir ? -1 : 1
            let r = 0
            if (k === "name") r = x.name.localeCompare(y.name, undefined, { numeric: true, sensitivity: "base" })
            else if (k === "modified") r = x.mtime - y.mtime
            else if (k === "size") r = x.size - y.size
            else if (k === "kind") r = x.kind.localeCompare(y.kind)
            if (r === 0) r = x.name.localeCompare(y.name, undefined, { numeric: true, sensitivity: "base" })
            return r * dir
        })
        return a
    }
    function layout() {
        const src = searchMode ? searchRes : entries
        const list = sorted(src.filter(e => matches(e) && chooserOk(e)))
        flat = list
        const grouped = groupDates && sortKey === "modified" && !searchMode
        const c = cols, rh = viewMode === "grid" ? cellH : 36
        const out = [], rowIdx = {}
        let y = 0, idx = 0
        function pushItems(items) {
            for (let i = 0; i < items.length; i += c) {
                const part = items.slice(i, i + c)
                for (let j = 0; j < part.length; j++) rowIdx[idx + i + j] = { r: out.length, c: j }
                out.push({ h: rh, y: y, items: part, start: idx + i })
                y += rh
            }
            idx += items.length
        }
        if (grouped) {
            let lab = null, bucket = []
            for (const e of list) {
                const l = groupLabel(e.mtime)
                if (l !== lab) { if (bucket.length) pushItems(bucket); lab = l; bucket = []; out.push({ h: 48, y: y, head: l }); y += 48 }
                bucket.push(e)
            }
            if (bucket.length) pushItems(bucket)
        } else pushItems(list)
        rows = out; rowOf = rowIdx
    }
    onColsChanged: layout()
    onViewModeChanged: { layout(); if (tabs.length) backend.setSetting("viewMode", viewMode) }
    onFilterTextChanged: layout()
    onShowHiddenChanged: { backend.setSetting("showHidden", showHidden); if (tabs.length) load(true) }
    onSortKeyChanged: layout()
    onSortAscChanged: layout()
    onFoldersFirstChanged: layout()
    onGroupDatesChanged: layout()

    function indexOfPath(p) { for (let i = 0; i < flat.length; i++) if (flat[i].path === p) return i; return -1 }
    function scrollTo(p) {
        const i = indexOfPath(p)
        if (i < 0 || !rowOf[i]) return
        const r = rows[rowOf[i].r]
        if (r.y < view.contentY) view.contentY = Math.max(0, r.y - 8)
        else if (r.y + r.h > view.contentY + view.height) view.contentY = Math.min(Math.max(0, view.contentHeight - view.height), r.y + r.h - view.height + 8)
    }

    // ───────── tabs & navigation ─────────
    function newTab(p, background) {
        const t = tabs.slice()
        t.push({ path: p, back: [], fwd: [] })
        tabs = t
        if (!background) { cur = t.length - 1; load() }
        persistTabs()
    }
    function closeTab(i) {
        if (tabs.length <= 1) { win.close(); return }
        const t = tabs.slice(); t.splice(i, 1)
        const wasCur = cur
        tabs = t
        if (i < wasCur) cur = wasCur - 1
        else if (i === wasCur) { cur = Math.min(wasCur, t.length - 1); load() }
        persistTabs()
    }
    function switchTab(i) { if (i < 0 || i >= tabs.length || i === cur) return; cur = i; filterText = ""; load() }
    function persistTabs() { if (!chooser) backend.setSetting("tabs", tabs.map(t => t.path)) }
    function go(p, select) {
        p = backend.resolve(p)
        if (p !== "trash:///" && !backend.isDir(p)) { toast("“" + baseName(p) + "” isn't a folder"); return }
        if (p === path) { if (select) pendingSelect = [select]; load(); return }
        const t = tabs.slice(), me = Object.assign({}, t[cur])
        me.back = me.back.concat([me.path]).slice(-60); me.fwd = []; me.path = p
        t[cur] = me; tabs = t
        filterText = ""; editPath = false
        if (select) pendingSelect = [select]
        load(); view.contentY = 0; persistTabs()
    }
    function goBack() {
        if (tab.back.length === 0) return
        const t = tabs.slice(), me = Object.assign({}, t[cur])
        me.fwd = me.fwd.concat([me.path]); me.path = me.back[me.back.length - 1]; me.back = me.back.slice(0, -1)
        t[cur] = me; tabs = t; filterText = ""; load(); persistTabs()
    }
    function goFwd() {
        if (tab.fwd.length === 0) return
        const t = tabs.slice(), me = Object.assign({}, t[cur])
        me.back = me.back.concat([me.path]); me.path = me.fwd[me.fwd.length - 1]; me.fwd = me.fwd.slice(0, -1)
        t[cur] = me; tabs = t; filterText = ""; load(); persistTabs()
    }
    function goUp() { if (path !== "/") go(backend.parentOf(path), path) }
    function openEntry(e) {
        if (e.dir) { go(e.path); return }
        if (chooser && ch.mode !== "dir") { chooseDone([e.path]); return }
        backend.openPath(e.path)
    }
    function openSelection() {
        const list = flat.filter(e => sel[e.path])
        if (list.length === 1) openEntry(list[0])
        else list.forEach(e => e.dir ? newTab(e.path, true) : (chooser ? 0 : backend.openPath(e.path)))
        if (chooser && list.length > 1 && ch.multiple) chooseDone(list.filter(e => !e.dir).map(e => e.path))
    }

    // ───────── selection ─────────
    function clickEntry(e, mods) {
        const ctrl = mods & Qt.ControlModifier, shift = mods & Qt.ShiftModifier
        if (shift && anchorPath !== "") {
            const a = indexOfPath(anchorPath), b = indexOfPath(e.path)
            if (a >= 0 && b >= 0) {
                const m = ctrl ? Object.assign({}, sel) : {}
                for (let i = Math.min(a, b); i <= Math.max(a, b); i++) m[flat[i].path] = true
                setSel(m, e.path); return
            }
        }
        if (ctrl) { const m = Object.assign({}, sel); if (m[e.path]) delete m[e.path]; else m[e.path] = true; setSel(m, e.path); anchorPath = e.path; return }
        if (!sel[e.path]) selectOnly(e.path); else { focusPath = e.path }
        anchorPath = e.path
    }
    function selectAll() { const m = {}; flat.forEach(e => m[e.path] = true); setSel(m) }
    function moveFocus(dx, dy, extend) {
        if (flat.length === 0) return
        let i = focusPath === "" ? -1 : indexOfPath(focusPath)
        if (i < 0) i = dx > 0 || dy > 0 ? -1 : flat.length
        let n = i
        if (viewMode === "list") n = i + (dy !== 0 ? dy : dx)
        else if (dx !== 0) n = i + dx
        else {
            const pos = rowOf[i]
            if (!pos) n = dy > 0 ? 0 : flat.length - 1
            else {
                let r = pos.r + dy
                while (r >= 0 && r < rows.length && rows[r].head !== undefined) r += dy
                if (r < 0 || r >= rows.length) return
                n = rows[r].start + Math.min(pos.c, rows[r].items.length - 1)
            }
        }
        n = Math.max(0, Math.min(flat.length - 1, n))
        const p = flat[n].path
        if (extend && anchorPath !== "") {
            const a = indexOfPath(anchorPath), m = {}
            for (let k = Math.min(a, n); k <= Math.max(a, n); k++) m[flat[k].path] = true
            setSel(m, p)
        } else { selectOnly(p) }
        scrollTo(p)
    }
    property string typed: ""
    Timer { id: typedReset; interval: 900; onTriggered: win.typed = "" }
    function typeAhead(ch2) {
        typed += ch2.toLowerCase(); typedReset.restart()
        const e = flat.find(x => x.name.toLowerCase().startsWith(typed))
        if (e) { selectOnly(e.path); scrollTo(e.path) }
    }

    // ───────── operations ─────────
    function selectedEntries() { return flat.filter(e => sel[e.path]) }
    function doCopy(cut) { const p = selPaths; if (p.length) backend.setClipboard(p, cut) }
    function doPaste(into) {
        const c = backend.clipboard()
        if (!c.paths || c.paths.length === 0) return
        if (inTrash && !into) return
        backend.transfer(c.paths, into || path, c.cut)
        if (c.cut) backend.setClipboard([], false)
    }
    function doTrash() {
        const p = selPaths
        if (p.length === 0) return
        if (inTrash) { askDelete(p); return }
        backend.trash(p)
    }
    function askDelete(p) {
        dlg = { kind: "confirm", title: "Delete forever?", message: p.length === 1 ? "“" + baseName(p[0]) + "” will be deleted permanently." : p.length + " items will be deleted permanently.", okLabel: "Delete", danger: true, onOk: () => backend.deleteForever(p) }
    }
    function doRename() {
        const p = selPaths
        if (p.length !== 1) return
        dlg = { kind: "input", title: "Rename", value: baseName(p[0]), okLabel: "Rename", select: true,
                onOk: v => { const r = backend.rename(p[0], v); if (!r.ok) toast(r.msg); else { pendingSelect = [r.path]; load(true) } } }
    }
    function doNew(folder) {
        dlg = { kind: "input", title: folder ? "New folder" : "New file", value: backend.suggestName(path, folder ? "New Folder" : "New File.txt"), okLabel: "Create", select: true,
                onOk: v => { const r = backend.create(path, v, folder); if (!r.ok) toast(r.msg); else { pendingSelect = [r.path]; load(true) } } }
    }
    function doProps(p) {
        const pr = backend.props(p)
        dlg = pr.error ? { kind: "info", title: "Error", message: pr.error } : { kind: "props", title: pr.name, props: pr }
    }
    function dropOnto(drop, dest) {
        if (!drop.hasUrls) return
        const paths = drop.urls.map(u => decodeURIComponent(u.toString().replace("file://", ""))).filter(p => p !== dest)
        if (paths.length === 0) return
        const move = drop.proposedAction === Qt.MoveAction || drop.proposedAction === Qt.IgnoreAction
        drop.accept(move ? Qt.MoveAction : Qt.CopyAction)
        backend.transfer(paths, dest, move)
    }
    function quickLook() {
        const e = selectedEntries()[0]
        if (!e) return
        if (e.dir) { doProps(e.path); return }
        if (e.cat === "image") dlg = { kind: "preview", title: e.name, image: e.path }
        else { const t = backend.readText(e.path); dlg = t !== "" ? { kind: "preview", title: e.name, text: t } : { kind: "preview", title: e.name, image: e.thumb } }
    }
    function chooseDone(paths) { backend.finishChoose(paths) }
    function chooserConfirm() {
        if (ch.mode === "save") {
            const n = saveName.text.trim()
            if (n === "") return
            const target = path + "/" + n
            if (backend.exists(target)) { dlg = { kind: "confirm", title: "Replace file?", message: "“" + n + "” already exists. Replace it?", okLabel: "Replace", danger: true, onOk: () => chooseDone([target]) }; return }
            chooseDone([target]); return
        }
        if (ch.mode === "dir") { const s = selectedEntries().filter(e => e.dir); chooseDone(s.length ? s.map(e => e.path) : [path]); return }
        const s = selectedEntries().filter(e => !e.dir)
        if (s.length) chooseDone(ch.multiple ? s.map(e => e.path) : [s[0].path])
    }

    // context menus
    function entryMenu(e) {
        if (!sel[e.path]) selectOnly(e.path)
        const n = selCount, one = n === 1
        const first = selectedEntries()[0] || e
        const items = []
        if (inTrash) {
            items.push({ label: "Restore", act: () => backend.restore(selPaths) })
            items.push({ label: "Delete forever", danger: true, act: () => askDelete(selPaths) })
            items.push({ sep: true })
            items.push({ label: "Properties", disabled: !one, act: () => doProps(first.path) })
            return items
        }
        items.push({ label: first.dir && one ? "Open" : "Open", hint: "Enter", act: () => openSelection() })
        if (first.dir && one) items.push({ label: "Open in new tab", act: () => newTab(first.path) })
        if (first.dir && one) items.push({ label: "Open terminal here", act: () => backend.terminalHere(first.path) })
        items.push({ sep: true })
        items.push({ label: "Cut", hint: "Ctrl+X", act: () => doCopy(true) })
        items.push({ label: "Copy", hint: "Ctrl+C", act: () => doCopy(false) })
        if (first.dir && one && clip.paths.length) items.push({ label: "Paste into folder", act: () => doPaste(first.path) })
        items.push({ sep: true })
        items.push({ label: "Rename", hint: "F2", disabled: !one, act: () => doRename() })
        items.push({ label: "Compress to ZIP", act: () => backend.compress(selPaths, path, "zip") })
        items.push({ label: "Compress to .tar.gz", act: () => backend.compress(selPaths, path, "tgz") })
        if (one && ["zip", "tar", "gz", "tgz", "xz", "bz2", "7z", "rar", "zst"].indexOf(first.ext) >= 0) items.push({ label: "Extract here", act: () => backend.extract(first.path, path) })
        items.push({ label: "Copy path", act: () => backend.copyText(selPaths.join("\n")) })
        if (first.dir && one && !marks.some(m => m.path === first.path)) items.push({ label: "Add to sidebar", act: () => addMark(first.path) })
        items.push({ sep: true })
        items.push({ label: "Move to Trash", hint: "Del", danger: true, act: () => doTrash() })
        items.push({ label: "Properties", disabled: !one, act: () => doProps(first.path) })
        return items
    }
    function backgroundMenu() {
        const items = []
        if (inTrash) {
            items.push({ label: "Empty Trash", danger: true, act: () => dlg = { kind: "confirm", title: "Empty Trash?", message: "Everything in the Trash will be deleted permanently.", okLabel: "Empty", danger: true, onOk: () => backend.emptyTrash() } })
            return items
        }
        items.push({ label: "New folder", hint: "Ctrl+Shift+N", act: () => doNew(true) })
        items.push({ label: "New file", act: () => doNew(false) })
        items.push({ sep: true })
        items.push({ label: "Paste", hint: "Ctrl+V", disabled: clip.paths.length === 0, act: () => doPaste() })
        items.push({ label: "Select all", hint: "Ctrl+A", act: () => selectAll() })
        items.push({ sep: true })
        items.push({ label: "Open terminal here", act: () => backend.terminalHere(path) })
        items.push({ label: "Show hidden files", check: showHidden, hint: "Ctrl+H", act: () => showHidden = !showHidden })
        items.push({ label: "Properties", act: () => doProps(path) })
        return items
    }
    function sortMenu() {
        const k = [["name", "Name"], ["modified", "Date modified"], ["size", "Size"], ["kind", "Kind"]]
        const items = k.map(x => ({ label: x[1], check: sortKey === x[0], act: () => { sortKey = x[0]; saveFolderPrefs() } }))
        items.push({ sep: true })
        items.push({ label: "Ascending", check: sortAsc, act: () => { sortAsc = true; saveFolderPrefs() } })
        items.push({ label: "Descending", check: !sortAsc, act: () => { sortAsc = false; saveFolderPrefs() } })
        items.push({ sep: true })
        items.push({ label: "Folders first", check: foldersFirst, act: () => foldersFirst = !foldersFirst })
        items.push({ label: "Group by date", check: groupDates, act: () => groupDates = !groupDates })
        items.push({ label: "Show hidden files", check: showHidden, act: () => showHidden = !showHidden })
        return items
    }
    function showMenu(items, x, y) { menu = { items: items, x: x, y: y } }
    function addMark(p) { const m = marks.concat([{ name: baseName(p), path: p, icon: "folder" }]); marks = m; backend.setSetting("marks", m) }
    function removeMark(p) { const m = marks.filter(x => x.path !== p); marks = m; backend.setSetting("marks", m) }

    function refreshSide() { places = backend.places(); volumes = backend.volumes() }

    Connections {
        target: backend
        function onOpFinished(id, ok, msg, made) {
            const o = Object.assign({}, ops); delete o[id]; ops = o; opsTick++
            if (!ok) toast(msg)
            if (made.length) pendingSelect = made
            load(true)
        }
        function onOpProgress(id, label, frac) { const o = Object.assign({}, ops); o[id] = { label: label, frac: frac }; ops = o; opsTick++ }
        function onDirChanged(p) { if (p === win.path) reloadTimer.restart() }
        function onVolumesChanged() { refreshSide() }
        function onClipboardChanged() { clip = backend.clipboard() }
        function onOpenRequested(paths, select) {
            if (paths.length === 0) { win.raise(); return }
            paths.forEach((p, i) => {
                if (select) { const d = backend.parentOf(p); newTab(d); pendingSelect = [p]; load() }
                else if (backend.isDir(p)) newTab(p, i > 0)
                else { newTab(backend.parentOf(p)); pendingSelect = [p]; load() }
            })
            win.raise()
        }
        function onSearchBatch(tok, batch) { if (tok === win.searchTok && win.searchMode) { win.searchRes = win.searchRes.concat(batch); win.layout() } }
        function onSearchDone(tok) { if (tok === win.searchTok) win.searching = false }
    }
    Timer { id: reloadTimer; interval: 250; onTriggered: if (!searchMode) load(true) }
    function runSearch() {
        const q = filterText.trim()
        if (q === "") { if (searchMode) load(true); return }
        searchMode = true; searching = true; searchRes = []; layout()
        searchTok++; backend.search(path, q, showHidden)
        searchTok = searchTok  // token mirrors backend counter below
    }

    Component.onCompleted: {
        showHidden = !!backend.setting("showHidden")
        viewMode = backend.setting("viewMode") || "grid"
        zoom = backend.setting("zoom") || 96
        marks = backend.setting("marks") || []
        refreshSide(); clip = backend.clipboard()
        let start = startPaths.length > 0 ? startPaths.slice() : null
        if (chooser) start = [ch.start || backend.home()]
        if (!start) { const saved = backend.setting("tabs"); start = saved && saved.length ? saved.filter(p => p === "trash:///" || backend.isDir(p)) : [] }
        if (start.length === 0) start = [backend.home()]
        const ts = start.map(p => ({ path: p === "trash:///" ? p : (backend.isDir(p) ? p : backend.parentOf(p)), back: [], fwd: [] }))
        tabs = ts; cur = 0; load()
        if (startPaths.length === 1 && !backend.isDir(startPaths[0])) { pendingSelect = [startPaths[0]]; load() }
        if (chooser && ch.mode === "save") saveName.text = ch.name || ""
    }
    onZoomChanged: if (tabs.length) { zoomSave.restart() }
    Timer { id: zoomSave; interval: 400; onTriggered: backend.setSetting("zoom", win.zoom) }

    // ═════════ components ═════════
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
            c.lineWidth = 1.8; c.lineCap = "round"; c.lineJoin = "round"; c.strokeStyle = color; c.fillStyle = color
            const P = (d, f) => { c.beginPath(); c.path = d; if (f) c.fill(); c.stroke() }
            const R = (x, y, ww, hh, r) => { c.beginPath(); c.roundedRect(x, y, ww, hh, r, r); c.stroke() }
            const C = (x, y, r, f) => { c.beginPath(); c.arc(x, y, r, 0, 2 * Math.PI); if (f) c.fill(); else c.stroke() }
            switch (name) {
            case "back": P("M15 5 L8 12 L15 19"); break
            case "forward": P("M9 5 L16 12 L9 19"); break
            case "up": P("M5 15 L12 8 L19 15"); break
            case "close": P("M7 7 L17 17"); P("M17 7 L7 17"); break
            case "plus": P("M12 5 L12 19"); P("M5 12 L19 12"); break
            case "check": P("M5 12.5 L10 17.5 L19 7"); break
            case "grid": R(4, 4, 6.5, 6.5, 1.5); R(13.5, 4, 6.5, 6.5, 1.5); R(4, 13.5, 6.5, 6.5, 1.5); R(13.5, 13.5, 6.5, 6.5, 1.5); break
            case "list": P("M4 7 L20 7"); P("M4 12 L20 12"); P("M4 17 L20 17"); break
            case "sort": P("M7 5 L7 19"); P("M4 16 L7 19 L10 16"); P("M15 19 L15 5"); P("M12 8 L15 5 L18 8"); break
            case "search": C(10.5, 10.5, 6, false); P("M15 15 L20 20"); break
            case "home": P("M4 11 L12 4 L20 11"); P("M6 10 L6 20 L18 20 L18 10"); break
            case "desktop": R(3, 4, 18, 12, 2); P("M9 20 L15 20"); P("M12 16 L12 20"); break
            case "doc": P("M7 3.5 L14 3.5 L18 7.5 L18 20.5 L7 20.5 Z"); P("M14 3.5 L14 7.5 L18 7.5"); break
            case "download": P("M12 4 L12 15"); P("M7 11 L12 16 L17 11"); P("M5 20 L19 20"); break
            case "pictures": R(3.5, 5, 17, 14, 2); C(9, 10, 1.6, true); P("M4 18 L10 12.5 L14 16 L16.5 13.5 L20 17"); break
            case "music": P("M10 17 L10 5 L18 4 L18 8 L10 9"); C(7.2, 17, 2.8, true); break
            case "video": R(3.5, 6, 17, 12, 2.5); P("M10 9.5 L15 12 L10 14.5 Z", true); break
            case "drive": R(3.5, 8, 17, 9, 2); C(17, 12.5, 1, true); P("M6 12.5 L11 12.5"); break
            case "computer": R(4, 4, 16, 11, 2); P("M8 20 L16 20"); P("M12 15 L12 20"); break
            case "trash": P("M5 7 L19 7"); P("M9 7 L9 4.5 L15 4.5 L15 7"); P("M7 7 L8 20 L16 20 L17 7"); break
            case "folder": P("M3.5 7 L3.5 18.5 L20.5 18.5 L20.5 8.5 L11 8.5 L9.5 6 L3.5 6 Z"); break
            case "more": C(5.5, 12, 1.4, true); C(12, 12, 1.4, true); C(18.5, 12, 1.4, true); break
            case "chev": P("M9 6 L15 12 L9 18"); break
            case "link": P("M10 14 L14 10"); P("M8.5 12.5 L6 15 C4.5 16.5 4.5 18.5 6 20 C7.5 21.5 9.5 21.5 11 20 L13 18"); break
            }
        }
    }
    component Btn: Rectangle {
        id: b
        property string icon: ""
        property string label: ""
        property bool primary: false
        property bool active: false
        property bool danger: false
        property real iconSize: 16
        property bool enabledX: true
        signal clicked()
        width: label !== "" ? lab.implicitWidth + (icon !== "" ? 40 : 28) : 34
        height: 34; radius: 12
        opacity: enabledX ? 1 : 0.4
        color: primary ? (m.containsMouse ? win.amberHi : win.amber) : danger ? (m.containsMouse ? "#dc2626" : "#b91c1c") : active ? "#33f59e0b" : (m.containsMouse && enabledX ? "#26ffffff" : "transparent")
        border.width: primary || danger ? 0 : (label !== "" ? 1 : 0); border.color: win.line
        Glyph { id: ic; visible: b.icon !== ""; x: b.label !== "" ? 12 : (b.width - width) / 2; anchors.verticalCenter: parent.verticalCenter; name: b.icon; size: b.iconSize; color: b.primary ? "#140d02" : b.active ? win.amberHi : win.star }
        Label { id: lab; visible: b.label !== ""; x: b.icon !== "" ? 34 : 14; anchors.verticalCenter: parent.verticalCenter; text: b.label; font.weight: Font.DemiBold; color: b.primary ? "#140d02" : win.star }
        MouseArea { id: m; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (b.enabledX) b.clicked() }
    }

    // folder / document icons drawn from shapes, no icon theme needed
    component FileIcon: Item {
        id: fi
        property string cat: "other"
        property string ext: ""
        property bool isLink: false
        property real s: 64
        width: s; height: s
        readonly property var pal: ({ image: ["#34d399", "#059669"], video: ["#a78bfa", "#6d28d9"], audio: ["#f472b6", "#be185d"], pdf: ["#f87171", "#b91c1c"],
            doc: ["#60a5fa", "#1d4ed8"], sheet: ["#4ade80", "#15803d"], slides: ["#fb923c", "#c2410c"], archive: ["#fbbf24", "#b45309"],
            code: ["#2dd4bf", "#0f766e"], text: ["#9ca3af", "#4b5563"], font: ["#c084fc", "#7e22ce"], exe: ["#94a3b8", "#475569"], other: ["#9ca3af", "#4b5563"] })
        Item {
            visible: fi.cat === "folder"; anchors.fill: parent
            Rectangle { x: fi.s * 0.04; y: fi.s * 0.13; width: fi.s * 0.44; height: fi.s * 0.24; radius: fi.s * 0.08; color: "#b45309" }
            Rectangle { x: fi.s * 0.04; y: fi.s * 0.22; width: fi.s * 0.92; height: fi.s * 0.66; radius: fi.s * 0.1; gradient: Gradient { GradientStop { position: 0; color: "#c2680a" } GradientStop { position: 1; color: "#a3560a" } } }
            Rectangle { x: fi.s * 0.04; y: fi.s * 0.3; width: fi.s * 0.92; height: fi.s * 0.6; radius: fi.s * 0.1
                gradient: Gradient { GradientStop { position: 0; color: "#fcd34d" } GradientStop { position: 1; color: "#f59e0b" } } }
            Rectangle { x: fi.s * 0.1; y: fi.s * 0.315; width: fi.s * 0.8; height: Math.max(1, fi.s * 0.02); radius: 1; color: "#ffffff"; opacity: 0.55 }
        }
        Item {
            visible: fi.cat !== "folder"; anchors.fill: parent
            Rectangle {
                x: fi.s * 0.16; y: fi.s * 0.05; width: fi.s * 0.68; height: fi.s * 0.9; radius: fi.s * 0.1
                gradient: Gradient { GradientStop { position: 0; color: (fi.pal[fi.cat] || fi.pal.other)[0] } GradientStop { position: 1; color: (fi.pal[fi.cat] || fi.pal.other)[1] } }
                Rectangle { anchors.right: parent.right; anchors.top: parent.top; width: fi.s * 0.24; height: fi.s * 0.24; radius: fi.s * 0.08; color: "#33000000" }
                Rectangle { anchors.right: parent.right; anchors.top: parent.top; anchors.margins: fi.s * 0.025; width: fi.s * 0.18; height: fi.s * 0.18; radius: fi.s * 0.06; color: "#55ffffff" }
                Label { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.52; text: fi.ext === "" ? "FILE" : fi.ext.slice(0, 4).toUpperCase(); font.pixelSize: Math.max(8, fi.s * 0.17); font.bold: true; color: "#ffffff"; opacity: 0.95 }
            }
        }
    }

    // ═════════ window surface ═════════
    Rectangle {
        id: surface
        anchors.fill: parent
        radius: win.maxed ? 0 : 22
        color: "#eb0b0b11"
        border.width: win.maxed ? 0 : 1; border.color: "#2effffff"
        clip: false

        // ── sidebar ──
        Rectangle {
            id: side
            x: 0; y: 0; width: win.sideW; height: parent.height
            radius: surface.radius
            color: "#a606060a"
            Rectangle { x: parent.width - 1; width: 1; height: parent.height; color: win.line }
            Rectangle { x: parent.width - radius; width: radius; height: parent.height; color: parent.color; visible: false }

            MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton; onPressed: win.startSystemMove() ; onDoubleClicked: win.maxed ? win.showNormal() : win.showMaximized() }

            Row {
                x: 22; y: 22; spacing: 9
                Repeater {
                    model: [["#ff5f57", "x"], ["#febc2e", "-"], ["#28c840", "+"]]
                    Rectangle {
                        required property var modelData
                        width: 14; height: 14; radius: 7; color: modelData[0]; border.width: 1; border.color: "#33000000"
                        Label { anchors.centerIn: parent; text: modelData[1]; font.pixelSize: 10; font.bold: true; color: "#99000000"; visible: tl.containsMouse }
                        MouseArea {
                            id: tl; anchors.fill: parent; anchors.margins: -2; hoverEnabled: true
                            onClicked: { if (modelData[1] === "x") win.close(); else if (modelData[1] === "-") win.showMinimized(); else win.maxed ? win.showNormal() : win.showMaximized() }
                        }
                    }
                }
            }

            Flickable {
                x: 0; y: 62; width: parent.width; height: parent.height - 62 - 12
                contentHeight: sideCol.height + 20; clip: true; boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: sideCol
                    x: 12; width: parent.width - 24; spacing: 2
                    Label { text: "Favourites"; color: win.gray; font.pixelSize: 12; leftPadding: 8; topPadding: 6; bottomPadding: 6 }
                    Repeater {
                        model: win.places.concat(win.marks)
                        delegate: SideItem { required property var modelData; width: sideCol.width; icon: modelData.icon; text: modelData.name; target: modelData.path; removable: modelData.icon === "folder" }
                    }
                    Item { width: 1; height: 14 }
                    Label { text: "Locations"; color: win.gray; font.pixelSize: 12; leftPadding: 8; topPadding: 6; bottomPadding: 6 }
                    SideItem { width: sideCol.width; icon: "computer"; text: "Computer"; target: "/" }
                    Repeater {
                        model: win.volumes
                        delegate: SideItem { required property var modelData; width: sideCol.width; icon: "drive"; text: modelData.name; target: modelData.path }
                    }
                    SideItem { width: sideCol.width; icon: "trash"; text: "Trash"; target: "trash:///" }
                }
            }
        }

        // ── main column ──
        Item {
            id: main
            x: win.sideW; y: 0; width: parent.width - win.sideW; height: parent.height

            // header (also the drag handle)
            Item {
                id: header
                width: parent.width; height: 60
                MouseArea { anchors.fill: parent; onPressed: win.startSystemMove(); onDoubleClicked: win.maxed ? win.showNormal() : win.showMaximized() }

                Rectangle {
                    id: navPill
                    x: 18; anchors.verticalCenter: parent.verticalCenter
                    width: 84; height: 36; radius: 18; color: "#16ffffff"; border.width: 1; border.color: win.line
                    Glyph { x: 14; anchors.verticalCenter: parent.verticalCenter; name: "back"; size: 17; color: win.tab.back.length ? win.star : win.dim
                            MouseArea { anchors.fill: parent; anchors.margins: -8; onClicked: win.goBack() } }
                    Rectangle { x: 41; anchors.verticalCenter: parent.verticalCenter; width: 1; height: 16; color: win.line }
                    Glyph { x: 52; anchors.verticalCenter: parent.verticalCenter; name: "forward"; size: 17; color: win.tab.fwd.length ? win.star : win.dim
                            MouseArea { anchors.fill: parent; anchors.margins: -8; onClicked: win.goFwd() } }
                }
                Btn { id: upBtn; x: 112; anchors.verticalCenter: parent.verticalCenter; icon: "up"; enabledX: win.path !== "/" && !win.inTrash; onClicked: win.goUp() }

                // path bar
                Item {
                    id: pathBar
                    x: 156; anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(120, parent.width - 156 - searchBox.width - 12 - 150 - 18); height: 36
                    visible: !win.chooser || true
                    Rectangle { anchors.fill: parent; radius: 12; color: win.editPath ? "#1fffffff" : "transparent"; border.width: win.editPath ? 1 : 0; border.color: "#80f59e0b" }
                    Row {
                        id: crumbs
                        visible: !win.editPath
                        spacing: 2; anchors.verticalCenter: parent.verticalCenter; x: 4
                        Repeater {
                            model: {
                                if (win.path === "trash:///") return [{ n: "Trash", p: "trash:///" }]
                                const h = backend.home(), out = []
                                if (win.path === h || win.path.indexOf(h + "/") === 0) {
                                    out.push({ n: "Home", p: h })
                                    let acc = h
                                    win.path.substring(h.length).split("/").filter(x => x).forEach(s => { acc += "/" + s; out.push({ n: s, p: acc }) })
                                } else {
                                    out.push({ n: "/", p: "/" })
                                    let acc = ""
                                    win.path.split("/").filter(x => x).forEach(s => { acc += "/" + s; out.push({ n: s, p: acc }) })
                                }
                                return out
                            }
                            Row {
                                required property var modelData
                                required property int index
                                spacing: 2
                                Glyph { visible: index > 0; anchors.verticalCenter: parent.verticalCenter; name: "chev"; size: 13; color: win.dim }
                                Rectangle {
                                    height: 30; width: seg.implicitWidth + 16; radius: 10
                                    color: sm.containsMouse ? "#1fffffff" : "transparent"
                                    Label { id: seg; anchors.centerIn: parent; text: modelData.n; font.pixelSize: 15; font.weight: Font.DemiBold
                                            color: index === (crumbs.children.length - 2) ? win.star : win.gray }
                                    MouseArea { id: sm; anchors.fill: parent; hoverEnabled: true; onClicked: win.go(modelData.p) }
                                }
                            }
                        }
                    }
                    MouseArea { anchors.fill: parent; z: -1; onClicked: { win.editPath = true; pathInput.text = win.path === "trash:///" ? "trash:///" : win.path; pathInput.forceActiveFocus(); pathInput.selectAll() } }
                    TextInput {
                        id: pathInput
                        visible: win.editPath
                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
                        verticalAlignment: TextInput.AlignVCenter
                        color: win.star; font.family: win.uiFont; font.pixelSize: 14; selectByMouse: true; clip: true
                        onAccepted: { const t = text; win.editPath = false; win.go(t); keys.forceActiveFocus() }
                        Keys.onEscapePressed: { win.editPath = false; keys.forceActiveFocus() }
                        onActiveFocusChanged: if (!activeFocus) win.editPath = false
                    }
                }

                // search
                Rectangle {
                    id: searchBox
                    anchors.right: viewBtns.left; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                    width: searchIn.activeFocus || win.filterText !== "" ? 230 : 40; height: 36; radius: 18
                    color: "#16ffffff"; border.width: 1; border.color: searchIn.activeFocus ? "#80f59e0b" : win.line
                    Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    clip: true
                    Glyph { x: 11; anchors.verticalCenter: parent.verticalCenter; name: "search"; size: 16; color: searchIn.activeFocus ? win.amber : win.gray }
                    MouseArea { anchors.fill: parent; visible: !searchIn.activeFocus; onClicked: searchIn.forceActiveFocus() }
                    TextInput {
                        id: searchIn
                        x: 36; width: parent.width - 36 - 30; height: parent.height
                        verticalAlignment: TextInput.AlignVCenter
                        color: win.star; font.family: win.uiFont; font.pixelSize: 13; clip: true; selectByMouse: true
                        text: win.filterText
                        onTextChanged: { if (text !== win.filterText) { win.filterText = text; if (win.searchMode) { win.searchMode = false; backend.cancelSearch(); win.searching = false; win.layout() } } }
                        onAccepted: win.runSearch()
                        Keys.onEscapePressed: { text = ""; win.filterText = ""; if (win.searchMode) win.load(true); keys.forceActiveFocus() }
                        Keys.onDownPressed: { keys.forceActiveFocus(); win.moveFocus(0, 1, false) }
                        Label { visible: searchIn.text === "" && searchIn.activeFocus; text: "Filter · Enter to search subfolders"; color: win.dim; font.pixelSize: 12 }
                    }
                    Glyph { visible: win.filterText !== ""; x: parent.width - 26; anchors.verticalCenter: parent.verticalCenter; name: "close"; size: 12; color: win.gray
                            MouseArea { anchors.fill: parent; anchors.margins: -8; onClicked: { searchIn.text = ""; win.filterText = ""; if (win.searchMode) win.load(true) } } }
                }
                Row {
                    id: viewBtns
                    anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter
                    spacing: 4
                    Btn { icon: win.viewMode === "grid" ? "list" : "grid"; onClicked: win.viewMode = win.viewMode === "grid" ? "list" : "grid" }
                    Btn { icon: "sort"; onClicked: win.showMenu(win.sortMenu(), main.x + viewBtns.x + 40, header.height + 4) }
                    Btn { icon: "more"; onClicked: win.showMenu(win.backgroundMenu(), main.x + viewBtns.x + 80, header.height + 4) }
                }
            }

            // tab strip
            Item {
                id: tabStrip
                y: header.height; width: parent.width; height: 40
                Row {
                    x: 16; spacing: 6
                    Repeater {
                        model: win.tabs
                        Rectangle {
                            id: tabItem
                            required property var modelData
                            required property int index
                            readonly property bool on: index === win.cur
                            width: Math.min(210, Math.max(110, (tabStrip.width - 100) / Math.max(1, win.tabs.length) - 6)); height: 32; radius: 11
                            color: on ? "#26f59e0b" : (tm.containsMouse || tdrop.containsDrag ? "#1fffffff" : "transparent")
                            border.width: on ? 1 : 0; border.color: "#59f59e0b"
                            Glyph { x: 10; anchors.verticalCenter: parent.verticalCenter; name: modelData.path === "trash:///" ? "trash" : "folder"; size: 14; color: tabItem.on ? win.amberHi : win.gray }
                            Label { x: 30; width: parent.width - 30 - 28; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: win.baseName(modelData.path); font.pixelSize: 13; font.weight: tabItem.on ? Font.DemiBold : Font.Normal; color: tabItem.on ? win.star : win.gray }
                            MouseArea { id: tm; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                        onClicked: mouse => mouse.button === Qt.MiddleButton ? win.closeTab(tabItem.index) : win.switchTab(tabItem.index) }
                            Rectangle { anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter; width: 20; height: 20; radius: 10
                                        color: cx.containsMouse ? "#33ffffff" : "transparent"; visible: win.tabs.length > 1 || tm.containsMouse
                                        Glyph { anchors.centerIn: parent; name: "close"; size: 10; color: win.gray }
                                        MouseArea { id: cx; anchors.fill: parent; hoverEnabled: true; onClicked: win.closeTab(tabItem.index) } }
                            DropArea { id: tdrop; anchors.fill: parent; onDropped: drop => win.dropOnto(drop, modelData.path) }
                        }
                    }
                    Btn { icon: "plus"; iconSize: 15; onClicked: win.newTab(win.path) }
                }
                Rectangle { y: parent.height - 1; width: parent.width; height: 1; color: win.line }
            }

            // list column header
            Item {
                id: colHead
                visible: win.viewMode === "list"
                y: header.height + tabStrip.height; width: parent.width; height: visible ? 34 : 0
                Repeater {
                    model: [{ k: "name", t: "Name" }, { k: "size", t: "Size" }, { k: "modified", t: "Modified" }, { k: "kind", t: "Kind" }]
                    Item {
                        required property var modelData
                        x: modelData.k === "name" ? 62 : modelData.k === "size" ? colHead.width - 150 - 190 - 100 - 20 : modelData.k === "modified" ? colHead.width - 190 - 100 - 20 : colHead.width - 150 - 20
                        width: 100; height: parent.height
                        Row {
                            anchors.verticalCenter: parent.verticalCenter; spacing: 4
                            Label { text: modelData.t; color: win.sortKey === modelData.k ? win.amberHi : win.gray; font.pixelSize: 12; font.weight: Font.DemiBold }
                            Label { visible: win.sortKey === modelData.k; text: win.sortAsc ? "▲" : "▼"; color: win.amberHi; font.pixelSize: 9; anchors.verticalCenter: parent.verticalCenter }
                        }
                        MouseArea { anchors.fill: parent; onClicked: { if (win.sortKey === modelData.k) win.sortAsc = !win.sortAsc; else { win.sortKey = modelData.k; win.sortAsc = modelData.k === "name" } win.saveFolderPrefs() } }
                    }
                }
                Rectangle { y: parent.height - 1; width: parent.width; height: 1; color: win.line }
            }

            // ── content ──
            Item {
                id: content
                y: header.height + tabStrip.height + colHead.height
                width: parent.width
                height: parent.height - y - statusBar.height - (win.chooser ? chooserBar.height : 0)
                clip: true

                // empty-space handling: rubber band, clear, context menu, external drops
                MouseArea {
                    id: bg
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    property real sx: 0; property real sy: 0
                    property bool banding: false
                    property var base: ({})
                    onPressed: mouse => {
                        keys.forceActiveFocus()
                        if (mouse.button === Qt.RightButton) { if (!(mouse.modifiers & Qt.ControlModifier)) win.setSel({}); win.showMenu(win.backgroundMenu(), content.x + main.x + mouse.x, content.y + mouse.y); return }
                        sx = mouse.x; sy = mouse.y + view.contentY; banding = false
                        base = (mouse.modifiers & Qt.ControlModifier) ? Object.assign({}, win.sel) : ({})
                        if (!(mouse.modifiers & Qt.ControlModifier)) win.setSel({})
                    }
                    onPositionChanged: mouse => {
                        if (!(mouse.buttons & Qt.LeftButton)) return
                        const x = mouse.x, y = mouse.y + view.contentY
                        if (!banding && Math.abs(x - sx) + Math.abs(y - sy) < 6) return
                        banding = true
                        const l = Math.min(sx, x), r = Math.max(sx, x), t = Math.min(sy, y), b = Math.max(sy, y)
                        band.x = l; band.y = t - view.contentY; band.width = r - l; band.height = b - t
                        const m = Object.assign({}, base)
                        for (const row of win.rows) {
                            if (row.head !== undefined || row.y + row.h < t || row.y > b) continue
                            for (let j = 0; j < row.items.length; j++) {
                                const cx = win.viewMode === "grid" ? 12 + j * win.cellW : 0, cw = win.viewMode === "grid" ? win.cellW : content.width
                                if (cx + cw >= l && cx <= r) m[row.items[j].path] = true
                            }
                        }
                        win.setSel(m)
                    }
                    onReleased: banding = false
                    DropArea { anchors.fill: parent; onDropped: drop => win.dropOnto(drop, win.path) }
                }
                Rectangle { id: band; visible: bg.banding; color: "#26f59e0b"; border.width: 1; border.color: "#99f59e0b"; radius: 3; z: 50 }

                ListView {
                    id: view
                    anchors.fill: parent
                    model: win.rows
                    interactive: false
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true
                    reuseItems: false
                    cacheBuffer: 600
                    Behavior on contentY { enabled: false; NumberAnimation { duration: 0 } }
                    delegate: Loader {
                        id: rowLoader
                        required property var modelData
                        required property int index
                        width: view.width; height: modelData.h
                        sourceComponent: modelData.head !== undefined ? headC : (win.viewMode === "grid" ? gridRowC : listRowC)
                        property var row: modelData
                    }
                    WheelHandler {
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: event => {
                            const dy = event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y * 0.7
                            const max = Math.max(0, view.contentHeight - view.height)
                            view.contentY = Math.max(0, Math.min(max, view.contentY - dy))
                        }
                    }
                }
                // thin scroll indicator
                Rectangle {
                    visible: view.contentHeight > view.height
                    anchors.right: parent.right; anchors.rightMargin: 3
                    y: view.height * (view.contentY / view.contentHeight); width: 4; radius: 2
                    height: Math.max(30, view.height * view.height / view.contentHeight); color: "#40ffffff"
                }

                Column {
                    anchors.centerIn: parent; spacing: 8; visible: win.rows.length === 0
                    Label { anchors.horizontalCenter: parent.horizontalCenter; font.pixelSize: 16; color: win.gray
                            text: win.loadError !== "" ? "Can't open this folder" : win.searching ? "Searching…" : win.searchMode ? "Nothing found" : win.filterText !== "" ? "No matches — press Enter to search subfolders" : win.inTrash ? "Trash is empty" : "This folder is empty" }
                    Label { anchors.horizontalCenter: parent.horizontalCenter; visible: win.loadError !== ""; text: win.loadError; color: win.dim; font.pixelSize: 12 }
                }
            }

            // ── chooser bar ──
            Rectangle {
                id: chooserBar
                visible: win.chooser
                y: parent.height - statusBar.height - height; width: parent.width; height: win.chooser ? 60 : 0
                color: "#66000000"
                Rectangle { width: parent.width; height: 1; color: win.line }
                Rectangle {
                    visible: win.ch.mode === "save"
                    x: 18; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 330; height: 38; radius: 12; color: "#16ffffff"; border.width: 1; border.color: saveName.activeFocus ? "#80f59e0b" : win.line
                    TextInput { id: saveName; anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; verticalAlignment: TextInput.AlignVCenter; color: win.star; font.family: win.uiFont; font.pixelSize: 14; selectByMouse: true; clip: true
                                onAccepted: win.chooserConfirm() }
                }
                Label {
                    visible: win.ch.mode !== "save"; x: 20; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 520; elide: Text.ElideRight; color: win.gray
                    text: win.selCount === 0 ? (win.ch.mode === "dir" ? "Choose this folder or pick one" : "Pick " + (win.ch.multiple ? "one or more files" : "a file")) : win.selCount + " selected"
                }
                Row {
                    id: filterRow
                    visible: win.ch.filters !== undefined && win.ch.filters.length > 1
                    anchors.right: okRow.left; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 6
                    Repeater { model: win.ch.filters || []; Btn { required property var modelData; label: modelData[0]; active: win.activeFilter === modelData; height: 30; onClicked: win.activeFilter = modelData } }
                }
                Row {
                    id: okRow
                    anchors.right: parent.right; anchors.rightMargin: 18; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                    Btn { label: "Cancel"; onClicked: backend.cancelChoose() }
                    Btn { primary: true; label: win.ch.mode === "save" ? "Save" : win.ch.mode === "dir" ? "Choose" : "Open"; enabledX: win.ch.mode === "save" ? saveName.text.trim() !== "" : (win.ch.mode === "dir" || win.selCount > 0); onClicked: win.chooserConfirm() }
                }
            }

            // ── status bar ──
            Item {
                id: statusBar
                y: parent.height - height; width: parent.width; height: 34
                Rectangle { width: parent.width; height: 1; color: win.line }
                Label {
                    x: 20; anchors.verticalCenter: parent.verticalCenter; color: win.gray; font.pixelSize: 12
                    text: {
                        if (win.selCount > 0) { const s = win.selectedEntries(); let tot = 0; s.forEach(e => { if (!e.dir) tot += e.size }); return win.selCount + " selected" + (tot > 0 ? " · " + win.human(tot) : "") }
                        return win.flat.length + (win.flat.length === 1 ? " item" : " items") + (win.searching ? " · searching…" : "")
                    }
                }
                // running operations
                Row {
                    anchors.centerIn: parent; spacing: 12
                    Repeater {
                        model: { win.opsTick; return Object.keys(win.ops) }
                        Row {
                            required property string modelData
                            spacing: 8
                            Label { text: (win.ops[modelData] || { label: "" }).label; color: win.star; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                            Rectangle { width: 120; height: 4; radius: 2; color: "#33ffffff"; anchors.verticalCenter: parent.verticalCenter
                                        Rectangle { width: parent.width * ((win.ops[modelData] || { frac: 0 }).frac); height: 4; radius: 2; color: win.amber } }
                        }
                    }
                }
                Row {
                    anchors.right: parent.right; anchors.rightMargin: 20; anchors.verticalCenter: parent.verticalCenter; spacing: 12
                    Label { anchors.verticalCenter: parent.verticalCenter; color: win.dim; font.pixelSize: 12
                            text: { const s = backend.spaceInfo(win.path); return s.total > 0 ? win.human(s.free) + " free" : "" } }
                    Item {
                        visible: win.viewMode === "grid"; width: 110; height: 20; anchors.verticalCenter: parent.verticalCenter
                        Rectangle { width: parent.width; height: 3; radius: 2; color: "#33ffffff"; anchors.verticalCenter: parent.verticalCenter }
                        Rectangle { width: parent.width * (win.zoom - 56) / 104; height: 3; radius: 2; color: win.amber; anchors.verticalCenter: parent.verticalCenter }
                        Rectangle { x: (parent.width - 10) * (win.zoom - 56) / 104; width: 10; height: 10; radius: 5; color: win.star; anchors.verticalCenter: parent.verticalCenter }
                        MouseArea { anchors.fill: parent; onPressed: mouse => win.zoom = Math.round(56 + 104 * Math.max(0, Math.min(1, mouse.x / width))); onPositionChanged: mouse => { if (pressed) win.zoom = Math.round(56 + 104 * Math.max(0, Math.min(1, mouse.x / width))) } }
                    }
                }
            }
        }
    }

    // ═════════ row components ═════════
    Component {
        id: headC
        Item {
            Label { x: 24; y: 14; text: row.head; font.pixelSize: 18; font.weight: Font.Bold; color: "#d1d5db" }
            Rectangle { x: 24; y: 42; width: parent.width - 48; height: 1; color: win.line }
        }
    }
    Component {
        id: gridRowC
        Item {
            Repeater {
                model: row.items
                Item {
                    id: cell
                    required property var modelData
                    required property int index
                    x: 12 + index * win.cellW; width: win.cellW; height: win.cellH
                    readonly property bool isSel: { win.selTick; return !!win.sel[modelData.path] }
                    readonly property bool cutMark: win.clip.cut && win.clip.paths.indexOf(modelData.path) >= 0
                    property int count: modelData.dir ? backend.countItems(modelData.path) : -1
                    Rectangle {
                        anchors.fill: parent; anchors.margins: 4; radius: 16
                        color: cell.isSel ? "#33f59e0b" : (cm.containsMouse || cdrop.containsDrag ? "#14ffffff" : "transparent")
                        border.width: cell.isSel || cdrop.containsDrag ? 1 : 0; border.color: cdrop.containsDrag ? win.amberHi : "#80f59e0b"
                    }
                    Rectangle { visible: win.focusPath === cell.modelData.path && !cell.isSel; anchors.fill: parent; anchors.margins: 4; radius: 16; color: "transparent"; border.width: 1; border.color: "#40ffffff" }
                    Item {
                        id: iconBox
                        x: (parent.width - win.zoom) / 2; y: 12; width: win.zoom; height: win.zoom
                        opacity: cell.cutMark ? 0.45 : 1
                        FileIcon { anchors.centerIn: parent; s: win.zoom * 0.86; visible: cell.modelData.thumb === "" || thumb.status !== Image.Ready; cat: cell.modelData.cat; ext: cell.modelData.ext }
                        Rectangle {
                            visible: cell.modelData.thumb !== "" && thumb.status === Image.Ready
                            anchors.fill: parent; anchors.margins: 2; radius: 12; color: "#14141c"; border.width: 1; border.color: "#26ffffff"
                        }
                        Image {
                            id: thumb
                            anchors.fill: parent; anchors.margins: 5
                            source: cell.modelData.thumb !== "" ? "file://" + cell.modelData.thumb : ""
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true; cache: true; smooth: true
                            sourceSize.width: 256; sourceSize.height: 256
                        }
                        Rectangle { visible: cell.modelData.link; x: parent.width - 22; y: parent.height - 22; width: 18; height: 18; radius: 9; color: "#cc000000"
                                    Glyph { anchors.centerIn: parent; name: "link"; size: 11; color: win.amberHi } }
                    }
                    Label {
                        x: 10; y: win.zoom + 20; width: parent.width - 20
                        horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WrapAnywhere; maximumLineCount: 2; elide: Text.ElideRight
                        text: cell.modelData.name; font.pixelSize: 13; font.weight: cell.isSel ? Font.DemiBold : Font.Normal
                        color: cell.isSel ? win.amberHi : win.star
                    }
                    Label {
                        x: 10; y: win.zoom + 20 + (nameLines.lineCount > 1 ? 34 : 19); width: parent.width - 20
                        horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; font.pixelSize: 11
                        color: cell.modelData.dir ? "#d97706" : win.dim
                        text: cell.modelData.dir ? (cell.count < 0 ? "" : cell.count + (cell.count === 1 ? " Item" : " Items")) : win.human(cell.modelData.size)
                        TextMetrics { id: nameLines; property int lineCount: Math.ceil(tm2.width / (cell.width - 20)); font.pixelSize: 13; text: cell.modelData.name }
                        Text { id: tm2; visible: false; text: cell.modelData.name; font.pixelSize: 13; font.family: win.uiFont }
                    }
                    Item { id: dragProxy; width: 1; height: 1
                        Drag.dragType: Drag.Automatic; Drag.supportedActions: Qt.CopyAction | Qt.MoveAction
                        Drag.mimeData: ({ "text/uri-list": win.dragData })
                        Drag.active: cm.drag.active }
                    MouseArea {
                        id: cm
                        anchors.fill: parent; anchors.margins: 4
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                        drag.target: dragProxy; drag.threshold: 12
                        onPressed: mouse => {
                            keys.forceActiveFocus()
                            if (mouse.button === Qt.RightButton) { win.showMenu(win.entryMenu(cell.modelData), main.x + mapToItem(main, mouse.x, mouse.y).x, mapToItem(main, mouse.x, mouse.y).y); return }
                            if (mouse.button === Qt.MiddleButton && cell.modelData.dir) { win.newTab(cell.modelData.path, true); return }
                            if (!(win.sel[cell.modelData.path]) || (mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) win.clickEntry(cell.modelData, mouse.modifiers)
                            else win.focusPath = cell.modelData.path
                            const ps = win.selPaths.length ? win.selPaths : [cell.modelData.path]
                            win.dragData = ps.map(p => backend.urlOf(p)).join("\r\n")
                        }
                        onReleased: mouse => { if (mouse.button === Qt.LeftButton && !drag.active && win.sel[cell.modelData.path] && win.selCount > 1 && !(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) win.selectOnly(cell.modelData.path) }
                        onDoubleClicked: mouse => { if (mouse.button === Qt.LeftButton) win.openEntry(cell.modelData) }
                    }
                    DropArea { id: cdrop; anchors.fill: parent; enabled: cell.modelData.dir; onDropped: drop => win.dropOnto(drop, cell.modelData.path) }
                }
            }
        }
    }
    Component {
        id: listRowC
        Item {
            id: lr
            readonly property var e: row.items[0]
            readonly property bool isSel: { win.selTick; return !!win.sel[e.path] }
            Rectangle { anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; anchors.topMargin: 1; anchors.bottomMargin: 1; radius: 10
                        color: lr.isSel ? "#33f59e0b" : (lm.containsMouse || ldrop.containsDrag ? "#12ffffff" : (row.start % 2 === 1 ? "#08ffffff" : "transparent"))
                        border.width: lr.isSel || ldrop.containsDrag ? 1 : 0; border.color: "#66f59e0b" }
            FileIcon { x: 24; anchors.verticalCenter: parent.verticalCenter; s: 24; cat: lr.e.cat; ext: lr.e.ext; opacity: win.clip.cut && win.clip.paths.indexOf(lr.e.path) >= 0 ? 0.45 : 1 }
            Label { x: 62; width: parent.width - 62 - 150 - 190 - 100 - 30; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                    text: lr.e.name; color: lr.isSel ? win.amberHi : win.star; font.weight: lr.isSel ? Font.DemiBold : Font.Normal }
            Label { x: parent.width - 150 - 190 - 100 - 20; width: 100; anchors.verticalCenter: parent.verticalCenter; color: win.gray; font.pixelSize: 12
                    text: lr.e.dir ? (backend.countItems(lr.e.path) >= 0 ? backend.countItems(lr.e.path) + " items" : "") : win.human(lr.e.size) }
            Label { x: parent.width - 190 - 100 - 20; width: 190; anchors.verticalCenter: parent.verticalCenter; color: win.gray; font.pixelSize: 12; text: win.dateText(lr.e.mtime) }
            Label { x: parent.width - 150 - 20; width: 130; anchors.verticalCenter: parent.verticalCenter; color: win.dim; font.pixelSize: 12; elide: Text.ElideRight; text: lr.e.where !== undefined ? win.baseName(lr.e.where) : lr.e.kind }
            Item { id: ldragProxy; width: 1; height: 1
                Drag.dragType: Drag.Automatic; Drag.supportedActions: Qt.CopyAction | Qt.MoveAction
                Drag.mimeData: ({ "text/uri-list": win.dragData }); Drag.active: lm.drag.active }
            MouseArea {
                id: lm
                anchors.fill: parent; hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                drag.target: ldragProxy; drag.threshold: 12
                onPressed: mouse => {
                    keys.forceActiveFocus()
                    if (mouse.button === Qt.RightButton) { const p = mapToItem(main, mouse.x, mouse.y); win.showMenu(win.entryMenu(lr.e), main.x + p.x, p.y); return }
                    if (mouse.button === Qt.MiddleButton && lr.e.dir) { win.newTab(lr.e.path, true); return }
                    if (!(win.sel[lr.e.path]) || (mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) win.clickEntry(lr.e, mouse.modifiers)
                    else win.focusPath = lr.e.path
                    const ps = win.selPaths.length ? win.selPaths : [lr.e.path]
                    win.dragData = ps.map(p => backend.urlOf(p)).join("\r\n")
                }
                onDoubleClicked: mouse => { if (mouse.button === Qt.LeftButton) win.openEntry(lr.e) }
            }
            DropArea { id: ldrop; anchors.fill: parent; enabled: lr.e.dir; onDropped: drop => win.dropOnto(drop, lr.e.path) }
        }
    }
    component SideItem: Rectangle {
        id: si
        property string icon: ""
        property string text: ""
        property string target: ""
        property bool removable: false
        readonly property bool on: win.path === target
        height: 38; radius: 13
        color: on ? "#1fffffff" : (sm2.containsMouse || sdrop.containsDrag ? "#12ffffff" : "transparent")
        border.width: on || sdrop.containsDrag ? 1 : 0; border.color: sdrop.containsDrag ? win.amberHi : "#40ffffff"
        Glyph { x: 14; anchors.verticalCenter: parent.verticalCenter; name: si.icon; size: 18; color: si.on ? win.amberHi : win.gray }
        Label { x: 44; width: parent.width - 44 - 12; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: si.text; font.pixelSize: 14; color: si.on ? win.star : "#d1d5db"; font.weight: si.on ? Font.DemiBold : Font.Normal }
        MouseArea { id: sm2; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton) {
                            const p = mapToItem(surface, mouse.x, mouse.y)
                            const items = [{ label: "Open", act: () => win.go(si.target) }, { label: "Open in new tab", act: () => win.newTab(si.target) }]
                            if (si.removable) items.push({ label: "Remove from sidebar", act: () => win.removeMark(si.target) })
                            win.showMenu(items, p.x, p.y)
                        } else if (mouse.button === Qt.MiddleButton) win.newTab(si.target, true)
                        else win.go(si.target)
                    } }
        DropArea { id: sdrop; anchors.fill: parent; enabled: si.target !== "trash:///"; onDropped: drop => win.dropOnto(drop, si.target) }
    }

    // ═════════ keyboard ═════════
    Item {
        id: keys
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            const k = event.key, ctrl = event.modifiers & Qt.ControlModifier, shift = event.modifiers & Qt.ShiftModifier, alt = event.modifiers & Qt.AltModifier
            if (win.dlg || win.menu) { if (k === Qt.Key_Escape) { win.dlg = null; win.menu = null; event.accepted = true } return }
            event.accepted = true
            if (ctrl && k === Qt.Key_A) win.selectAll()
            else if (ctrl && k === Qt.Key_C) win.doCopy(false)
            else if (ctrl && k === Qt.Key_X) win.doCopy(true)
            else if (ctrl && k === Qt.Key_V) win.doPaste()
            else if (ctrl && shift && k === Qt.Key_N) win.doNew(true)
            else if (ctrl && k === Qt.Key_T) win.newTab(win.path)
            else if (ctrl && k === Qt.Key_W) win.closeTab(win.cur)
            else if (ctrl && k === Qt.Key_Tab) win.switchTab((win.cur + 1) % win.tabs.length)
            else if (ctrl && k === Qt.Key_Backtab) win.switchTab((win.cur - 1 + win.tabs.length) % win.tabs.length)
            else if (ctrl && k >= Qt.Key_1 && k <= Qt.Key_9) win.switchTab(k - Qt.Key_1)
            else if (ctrl && k === Qt.Key_L) { win.editPath = true; pathInput.text = win.path; pathInput.forceActiveFocus(); pathInput.selectAll() }
            else if (ctrl && k === Qt.Key_F) searchIn.forceActiveFocus()
            else if (ctrl && k === Qt.Key_H) win.showHidden = !win.showHidden
            else if (ctrl && k === Qt.Key_R || k === Qt.Key_F5) win.load(true)
            else if (alt && k === Qt.Key_Left) win.goBack()
            else if (alt && k === Qt.Key_Right) win.goFwd()
            else if (alt && k === Qt.Key_Up) win.goUp()
            else if (k === Qt.Key_Backspace) win.goUp()
            else if (k === Qt.Key_F2) win.doRename()
            else if (k === Qt.Key_Delete) { if (shift) win.askDelete(win.selPaths); else win.doTrash() }
            else if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (win.chooser && win.ch.mode === "save") win.chooserConfirm(); else if (win.selCount > 0) win.openSelection(); else if (win.chooser) win.chooserConfirm() }
            else if (k === Qt.Key_Space && win.selCount > 0) win.quickLook()
            else if (k === Qt.Key_Left) win.moveFocus(-1, 0, shift)
            else if (k === Qt.Key_Right) win.moveFocus(1, 0, shift)
            else if (k === Qt.Key_Up) win.moveFocus(0, -1, shift)
            else if (k === Qt.Key_Down) win.moveFocus(0, 1, shift)
            else if (k === Qt.Key_Home) { if (win.flat.length) { win.selectOnly(win.flat[0].path); win.scrollTo(win.flat[0].path) } }
            else if (k === Qt.Key_End) { if (win.flat.length) { const l = win.flat[win.flat.length - 1]; win.selectOnly(l.path); win.scrollTo(l.path) } }
            else if (k === Qt.Key_Escape) { if (win.chooser && win.selCount === 0) backend.cancelChoose(); else if (win.searchMode || win.filterText !== "") { searchIn.text = ""; win.filterText = ""; win.load(true) } else win.setSel({}) }
            else if (event.text.length === 1 && !ctrl && !alt && event.text.charCodeAt(0) > 32) win.typeAhead(event.text)
            else event.accepted = false
        }
    }

    // ═════════ overlays: context menu ═════════
    MouseArea { anchors.fill: parent; visible: win.menu !== null; z: 90; acceptedButtons: Qt.AllButtons; onPressed: win.menu = null }
    Rectangle {
        id: menuBox
        visible: win.menu !== null
        z: 100
        readonly property var items: win.menu ? win.menu.items : []
        width: 236; height: menuCol.height + 12; radius: 16
        x: win.menu ? Math.max(8, Math.min(win.width - width - 8, win.menu.x)) : 0
        y: win.menu ? Math.max(8, Math.min(win.height - height - 8, win.menu.y)) : 0
        color: "#f2121219"; border.width: 1; border.color: "#33ffffff"
        Column {
            id: menuCol; x: 6; y: 6; width: parent.width - 12
            Repeater {
                model: menuBox.items
                Item {
                    required property var modelData
                    width: menuCol.width; height: modelData.sep ? 9 : 34
                    Rectangle { visible: modelData.sep === true; y: 4; x: 8; width: parent.width - 16; height: 1; color: win.line }
                    Rectangle {
                        visible: !modelData.sep; anchors.fill: parent; radius: 10
                        color: mi.containsMouse && !modelData.disabled ? (modelData.danger ? "#33ef4444" : "#33f59e0b") : "transparent"
                        Glyph { visible: modelData.check === true; x: 8; anchors.verticalCenter: parent.verticalCenter; name: "check"; size: 14; color: win.amberHi }
                        Label { x: 28; anchors.verticalCenter: parent.verticalCenter; text: modelData.label || ""; font.pixelSize: 13
                                color: modelData.disabled ? win.dim : modelData.danger ? "#f87171" : win.star }
                        Label { anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; text: modelData.hint || ""; font.pixelSize: 11; color: win.dim }
                        MouseArea { id: mi; anchors.fill: parent; hoverEnabled: true
                                    onClicked: { if (modelData.disabled) return; const a = modelData.act; win.menu = null; if (a) a(); keys.forceActiveFocus() } }
                    }
                }
            }
        }
    }

    // ═════════ overlays: dialogs ═════════
    Rectangle {
        id: scrim
        visible: win.dlg !== null; anchors.fill: parent; z: 200; radius: surface.radius; color: "#99000000"
        MouseArea { anchors.fill: parent; onClicked: if (win.dlg && win.dlg.kind !== "input") win.dlg = null }
        Rectangle {
            id: card
            anchors.centerIn: parent
            readonly property var d: win.dlg || ({})
            width: d.kind === "props" ? 420 : d.kind === "preview" ? Math.min(win.width - 120, 860) : 400
            height: d.kind === "preview" ? Math.min(win.height - 120, 620) : cardCol.height + 44
            radius: 22; color: "#f4121219"; border.width: 1; border.color: "#40ffffff"
            MouseArea { anchors.fill: parent }
            Column {
                id: cardCol
                visible: card.d.kind !== "preview"
                x: 22; y: 22; width: parent.width - 44; spacing: 14
                Label { width: parent.width; text: card.d.title || ""; font.pixelSize: 18; font.weight: Font.Bold; elide: Text.ElideMiddle }
                Label { visible: !!card.d.message; width: parent.width; text: card.d.message || ""; color: win.gray; wrapMode: Text.Wrap }
                Rectangle {
                    visible: card.d.kind === "input"
                    width: parent.width; height: 40; radius: 12; color: "#16ffffff"; border.width: 1; border.color: "#80f59e0b"
                    TextInput {
                        id: dlgInput
                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; verticalAlignment: TextInput.AlignVCenter
                        color: win.star; font.family: win.uiFont; font.pixelSize: 14; selectByMouse: true; clip: true
                        onAccepted: dlgOk()
                        Keys.onEscapePressed: win.dlg = null
                    }
                }
                Column {
                    visible: card.d.kind === "props"; width: parent.width; spacing: 8
                    Repeater {
                        model: card.d.kind === "props" ? [["Where", card.d.props.path], ["Size", card.d.props.sizeText + (card.d.props.dir ? " · " + card.d.props.files + " files, " + card.d.props.folders + " folders" : "")],
                                 ["Type", card.d.props.mime], ["Modified", card.d.props.modified], ["Accessed", card.d.props.accessed], ["Permissions", card.d.props.mode + "  " + card.d.props.owner + ":" + card.d.props.group]].concat(card.d.props.link ? [["Link to", card.d.props.link]] : []) : []
                        Row { required property var modelData; spacing: 12
                              Label { width: 92; text: modelData[0]; color: win.dim; font.pixelSize: 12 }
                              Label { width: card.width - 44 - 104; text: modelData[1]; wrapMode: Text.WrapAnywhere; font.pixelSize: 13 } }
                    }
                }
                Row {
                    anchors.right: parent.right; spacing: 8
                    Btn { visible: card.d.kind === "confirm" || card.d.kind === "input"; label: "Cancel"; onClicked: win.dlg = null }
                    Btn { primary: card.d.danger !== true; danger: card.d.danger === true; label: card.d.kind === "info" || card.d.kind === "props" ? "OK" : (card.d.okLabel || "OK"); onClicked: dlgOk() }
                }
            }
            Item {
                visible: card.d.kind === "preview"; anchors.fill: parent; anchors.margins: 18
                Label { x: 4; y: 0; width: parent.width - 8; text: card.d.title || ""; font.weight: Font.Bold; font.pixelSize: 15; elide: Text.ElideMiddle }
                Image { visible: !!card.d.image; x: 0; y: 34; width: parent.width; height: parent.height - 34; source: card.d.image ? "file://" + card.d.image : ""; fillMode: Image.PreserveAspectFit; asynchronous: true; smooth: true; sourceSize.width: 1600; sourceSize.height: 1600 }
                Flickable { visible: !!card.d.text; x: 0; y: 34; width: parent.width; height: parent.height - 34; clip: true; contentHeight: pv.height
                            Text { id: pv; width: parent.width; text: card.d.text || ""; color: "#d1d5db"; font.family: "monospace"; font.pixelSize: 13; wrapMode: Text.Wrap } }
            }
        }
        onVisibleChanged: { if (visible) { if (win.dlg && win.dlg.kind === "input") { dlgInput.text = win.dlg.value || ""; dlgInput.forceActiveFocus(); if (win.dlg.select) { const t = dlgInput.text, dot = t.lastIndexOf("."); dlgInput.select(0, dot > 0 ? dot : t.length) } } } else keys.forceActiveFocus() }
        Keys.onEscapePressed: win.dlg = null
    }
    function dlgOk() {
        const d = dlg
        if (!d) return
        const v = dlgInput.text
        dlg = null
        if (d.onOk) d.onOk(v)
        keys.forceActiveFocus()
    }
    // closing dialogs with Esc / Enter when focus is on the scrim
    Item { focus: win.dlg !== null && win.dlg.kind !== "input"; Keys.onPressed: event => { if (event.key === Qt.Key_Escape) win.dlg = null; else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) win.dlgOk(); else return; event.accepted = true } }

    // ═════════ edge resizing ═════════
    Repeater {
        model: [[Qt.LeftEdge, 0, 0, 5, 1, "left"], [Qt.RightEdge, 1, 0, 5, 1, "right"], [Qt.TopEdge, 0, 0, 1, 5, "top"], [Qt.BottomEdge, 0, 1, 1, 5, "bottom"],
                [Qt.LeftEdge | Qt.TopEdge, 0, 0, 12, 12, "tl"], [Qt.RightEdge | Qt.TopEdge, 1, 0, 12, 12, "tr"], [Qt.LeftEdge | Qt.BottomEdge, 0, 1, 12, 12, "bl"], [Qt.RightEdge | Qt.BottomEdge, 1, 1, 12, 12, "br"]]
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
