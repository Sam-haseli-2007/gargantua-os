#!/usr/bin/env python3
"""Gargantua Files - a glass file manager (PySide6 + QML)."""
import os, sys, json, shutil, time, stat, hashlib, threading, subprocess, zipfile, tarfile, fnmatch
import socket, mimetypes, pwd, grp, urllib.parse, datetime

from PySide6.QtCore import (QObject, Slot, Signal, QUrl, QTimer, QFileSystemWatcher,
                            QStandardPaths, QStorageInfo, QMimeData, Qt)
from PySide6.QtGui import QGuiApplication, QIcon
from PySide6.QtQml import QQmlApplicationEngine

HERE = os.path.dirname(os.path.abspath(__file__))
HOME = os.path.expanduser("~")
TRASH = os.path.join(os.environ.get("XDG_DATA_HOME", HOME + "/.local/share"), "Trash")
CONF = os.path.join(os.environ.get("XDG_CONFIG_HOME", HOME + "/.config"), "gargantua", "files.json")
SOCK = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "gargantua-files.sock")

CATS = {
    "image": "jpg jpeg png gif webp bmp svg avif heic tiff tif ico jxl",
    "video": "mp4 mkv webm mov avi flv wmv m4v mpg mpeg 3gp ts",
    "audio": "mp3 flac wav ogg opus m4a aac wma aiff mid midi",
    "pdf": "pdf epub djvu",
    "doc": "doc docx odt rtf pages md markdown tex",
    "sheet": "xls xlsx ods csv tsv numbers",
    "slides": "ppt pptx odp key",
    "archive": "zip tar gz tgz bz2 xz zst 7z rar iso deb rpm appimage jar whl",
    "code": "py js ts jsx tsx c h cpp hpp cc rs go java kt cs php rb lua sh bash zsh fish qml json yaml yml toml xml html htm css scss sql ini conf cfg lock",
    "text": "txt log nfo",
    "font": "ttf otf woff woff2",
    "exe": "exe msi bat cmd",
}
EXT_CAT = {e: c for c, s in CATS.items() for e in s.split()}
LABEL = {"image": "image", "video": "video", "audio": "audio", "pdf": "document", "doc": "document", "sheet": "spreadsheet",
         "slides": "presentation", "archive": "archive", "code": "source file", "text": "text file", "font": "font", "exe": "program"}
IMG_EXT = set("jpg jpeg png gif webp bmp svg ico tif tiff".split())


def human(n):
    n = float(n)
    for u in ("B", "KB", "MB", "GB", "TB"):
        if n < 1024 or u == "TB":
            return f"{int(n)} B" if u == "B" else f"{n:.1f} {u}"
        n /= 1024


def thumb_path(path):
    uri = "file://" + urllib.parse.quote(path)
    h = hashlib.md5(uri.encode()).hexdigest() + ".png"
    base = os.path.join(os.environ.get("XDG_CACHE_HOME", HOME + "/.cache"), "thumbnails")
    for sz in ("large", "normal"):
        p = os.path.join(base, sz, h)
        if os.path.exists(p):
            return p
    return ""


def unique(dest_dir, name, is_dir=False):
    cand = os.path.join(dest_dir, name)
    if not os.path.lexists(cand):
        return cand
    if is_dir or "." not in name.lstrip("."):
        base, ext = name, ""
    else:
        base, ext = os.path.splitext(name)
        if base.endswith(".tar"):
            base, ext = base[:-4], ".tar" + ext
    n = 2
    while True:
        cand = os.path.join(dest_dir, f"{base} ({n}){ext}")
        if not os.path.lexists(cand):
            return cand
        n += 1


def entry_of(de, name_override=None):
    p = de.path
    try:
        st = de.stat()
        isdir = stat.S_ISDIR(st.st_mode)
    except OSError:
        try:
            st = de.stat(follow_symlinks=False)
            isdir = False
        except OSError:
            return None
    name = name_override or de.name
    ext = "" if isdir else (os.path.splitext(name)[1][1:].lower())
    cat = "folder" if isdir else EXT_CAT.get(ext, "other")
    if cat == "other":
        mt = mimetypes.guess_type(name)[0] or ""
        if mt.startswith("text/"): cat = "text"
        elif mt.startswith("image/"): cat = "image"
        elif mt.startswith("video/"): cat = "video"
        elif mt.startswith("audio/"): cat = "audio"
    if isdir:
        kind = "Folder"
    elif ext:
        kind = f"{ext.upper()} {LABEL.get(cat, 'file')}"
    else:
        kind = "File"
    thumb = ""
    if cat in ("image",) and ext in IMG_EXT and st.st_size < 60 * 1024 * 1024:
        thumb = p
    elif cat in ("video", "pdf", "doc", "slides", "sheet"):
        thumb = thumb_path(p)
    return {"name": name, "path": p, "dir": isdir, "size": 0 if isdir else st.st_size, "mtime": st.st_mtime,
            "ext": ext, "cat": cat, "kind": kind, "thumb": thumb, "hidden": name.startswith("."),
            "link": de.is_symlink(), "exec": (not isdir) and bool(st.st_mode & 0o111)}


class Backend(QObject):
    opProgress = Signal(int, str, float)
    opFinished = Signal(int, bool, str, list)
    dirChanged = Signal(str)
    openRequested = Signal(list, bool)
    searchBatch = Signal(int, list)
    searchDone = Signal(int)
    volumesChanged = Signal()
    clipboardChanged = Signal()

    def __init__(self, chooser=None):
        super().__init__()
        self._chooser = chooser or {}
        self._counts = {}
        self._opid = 0
        self._search_token = 0
        self._cfg = {}
        try:
            self._cfg = json.load(open(CONF))
        except Exception:
            pass
        self._watch = QFileSystemWatcher(self)
        self._watch.directoryChanged.connect(lambda p: self.dirChanged.emit(p))
        self._vols = ""
        t = QTimer(self); t.setInterval(4000); t.timeout.connect(self._poll_vols); t.start()
        QGuiApplication.clipboard().dataChanged.connect(self.clipboardChanged)

    # ----- settings -----
    @Slot(str, result="QVariant")
    def setting(self, key):
        return self._cfg.get(key)

    @Slot(str, "QVariant")
    def setSetting(self, key, val):
        self._cfg[key] = val
        try:
            os.makedirs(os.path.dirname(CONF), exist_ok=True)
            json.dump(self._cfg, open(CONF, "w"))
        except Exception:
            pass

    # ----- places -----
    @Slot(result="QVariant")
    def home(self):
        return HOME

    @Slot(result="QVariantList")
    def places(self):
        S = QStandardPaths
        spec = [("Home", S.HomeLocation, "home"), ("Desktop", S.DesktopLocation, "desktop"),
                ("Documents", S.DocumentsLocation, "doc"), ("Downloads", S.DownloadLocation, "download"),
                ("Pictures", S.PicturesLocation, "pictures"), ("Music", S.MusicLocation, "music"),
                ("Videos", S.MoviesLocation, "video")]
        out, seen = [], set()
        for name, loc, icon in spec:
            p = S.writableLocation(loc)
            if p and os.path.isdir(p) and p not in seen and (loc == S.HomeLocation or p != HOME):
                seen.add(p); out.append({"name": name, "path": p, "icon": icon})
        return out

    def _volumes(self):
        out = []
        for v in QStorageInfo.mountedVolumes():
            root = v.rootPath()
            if not (v.isValid() and v.isReady()):
                continue
            if root.startswith(("/media/", "/run/media/", "/mnt/")):
                name = v.displayName() or os.path.basename(root)
                out.append({"name": name, "path": root, "free": v.bytesAvailable(), "total": v.bytesTotal(), "icon": "drive"})
        return out

    @Slot(result="QVariantList")
    def volumes(self):
        return self._volumes()

    def _poll_vols(self):
        s = json.dumps([v["path"] for v in self._volumes()])
        if s != self._vols:
            self._vols = s
            self.volumesChanged.emit()

    @Slot(result="QVariant")
    def freeSpace(self):
        return 0

    @Slot(str, result="QVariant")
    def spaceInfo(self, path):
        try:
            u = shutil.disk_usage(path if os.path.isdir(path) else HOME)
            return {"free": u.free, "total": u.total}
        except Exception:
            return {"free": 0, "total": 0}

    # ----- listing -----
    @Slot(str, bool, result="QVariantList")
    def listDir(self, path, hidden):
        out = []
        if path == "trash:///":
            return self._list_trash()
        try:
            with os.scandir(path) as it:
                for de in it:
                    if not hidden and de.name.startswith("."):
                        continue
                    e = entry_of(de)
                    if e:
                        out.append(e)
        except OSError as ex:
            return [{"error": str(ex)}]
        return out

    def _list_trash(self):
        out = []
        files, info = os.path.join(TRASH, "files"), os.path.join(TRASH, "info")
        try:
            with os.scandir(files) as it:
                for de in it:
                    e = entry_of(de)
                    if not e:
                        continue
                    ip = os.path.join(info, de.name + ".trashinfo")
                    try:
                        cp = [l.strip() for l in open(ip)]
                        d = {k: v for k, _, v in (l.partition("=") for l in cp if "=" in l)}
                        e["orig"] = urllib.parse.unquote(d.get("Path", ""))
                        dt = datetime.datetime.fromisoformat(d.get("DeletionDate", ""))
                        e["mtime"] = dt.timestamp()
                    except Exception:
                        e["orig"] = ""
                    out.append(e)
        except OSError:
            pass
        return out

    @Slot(str, result=int)
    def countItems(self, path):
        if path in self._counts:
            return self._counts[path]
        try:
            n = sum(1 for _ in os.scandir(path))
        except OSError:
            n = -1
        if len(self._counts) > 4000:
            self._counts.clear()
        self._counts[path] = n
        return n

    @Slot(list)
    def watch(self, paths):
        old = self._watch.directories()
        if old:
            self._watch.removePaths(old)
        self._counts.clear()
        ok = [p for p in paths if p and os.path.isdir(p)]
        if ok:
            self._watch.addPaths(ok)

    @Slot(str, result=bool)
    def isDir(self, p):
        return os.path.isdir(p)

    @Slot(str, result=bool)
    def exists(self, p):
        return os.path.lexists(p)

    @Slot(str, result=str)
    def parentOf(self, p):
        if p == "trash:///":
            return HOME
        return os.path.dirname(p.rstrip("/")) or "/"

    @Slot(str, result=str)
    def resolve(self, text):
        t = text.strip()
        if t.startswith("file://"):
            t = urllib.parse.unquote(t[7:])
        if t in ("trash:///", "trash:"):
            return "trash:///"
        t = os.path.expanduser(t)
        if not os.path.isabs(t):
            t = os.path.join(HOME, t)
        return os.path.normpath(t)

    # ----- file operations (threaded) -----
    def _next_op(self):
        self._opid += 1
        return self._opid

    def _run(self, fn, label):
        oid = self._next_op()
        self.opProgress.emit(oid, label, 0.0)

        def work():
            try:
                made = fn(oid)
                self.opFinished.emit(oid, True, "", made or [])
            except Exception as ex:
                self.opFinished.emit(oid, False, str(ex), [])
        threading.Thread(target=work, daemon=True).start()
        return oid

    @staticmethod
    def _size_of(path):
        if os.path.isfile(path) or os.path.islink(path):
            try:
                return os.lstat(path).st_size
            except OSError:
                return 0
        tot = 0
        for r, ds, fs in os.walk(path):
            for f in fs:
                try:
                    tot += os.lstat(os.path.join(r, f)).st_size
                except OSError:
                    pass
        return tot

    def _copy_file(self, src, dst, st):
        with open(src, "rb") as a, open(dst, "wb") as b:
            while True:
                buf = a.read(1024 * 1024)
                if not buf:
                    break
                b.write(buf)
                st["done"] += len(buf)
                st["tick"]()
        shutil.copystat(src, dst, follow_symlinks=False)

    def _copy_any(self, src, dst, st):
        if os.path.islink(src):
            os.symlink(os.readlink(src), dst)
        elif os.path.isdir(src):
            os.makedirs(dst)
            for n in os.listdir(src):
                self._copy_any(os.path.join(src, n), os.path.join(dst, n), st)
            shutil.copystat(src, dst, follow_symlinks=False)
        else:
            self._copy_file(src, dst, st)

    @Slot(list, str, bool, result=int)
    def transfer(self, paths, dest, move):
        paths = [p for p in paths if p]
        label = ("Moving " if move else "Copying ") + (os.path.basename(paths[0]) if len(paths) == 1 else f"{len(paths)} items")

        def fn(oid):
            total = max(1, sum(self._size_of(p) for p in paths))
            last = [0.0]

            def tick():
                now = time.time()
                if now - last[0] > 0.12:
                    last[0] = now
                    self.opProgress.emit(oid, label, min(1.0, st["done"] / total))
            st = {"done": 0, "tick": tick}
            made = []
            for p in paths:
                if not os.path.lexists(p):
                    continue
                name = os.path.basename(p.rstrip("/"))
                isd = os.path.isdir(p) and not os.path.islink(p)
                if os.path.dirname(p.rstrip("/")) == dest.rstrip("/") and move:
                    made.append(p); continue
                if isd and (dest + "/").startswith(p.rstrip("/") + "/"):
                    raise OSError("Can't put a folder inside itself")
                target = unique(dest, name, isd)
                if move:
                    try:
                        os.rename(p, target)
                    except OSError:
                        self._copy_any(p, target, st)
                        shutil.rmtree(p) if isd else os.remove(p)
                else:
                    self._copy_any(p, target, st)
                made.append(target)
            return made
        return self._run(fn, label)

    @staticmethod
    def _trash_one(p):
        files, info = os.path.join(TRASH, "files"), os.path.join(TRASH, "info")
        os.makedirs(files, exist_ok=True); os.makedirs(info, exist_ok=True)
        name = os.path.basename(p.rstrip("/"))
        isd = os.path.isdir(p) and not os.path.islink(p)
        target = unique(files, name, isd)
        tname = os.path.basename(target)
        with open(os.path.join(info, tname + ".trashinfo"), "w") as f:
            f.write("[Trash Info]\nPath=%s\nDeletionDate=%s\n" % (urllib.parse.quote(os.path.abspath(p)),
                                                                  datetime.datetime.now().strftime("%Y-%m-%dT%H:%M:%S")))
        try:
            os.rename(p, target)
        except OSError:
            shutil.move(p, target)

    @Slot(list, result=int)
    def trash(self, paths):
        def fn(oid):
            for i, p in enumerate(paths):
                self._trash_one(p)
                self.opProgress.emit(oid, "Moving to Trash", (i + 1) / len(paths))
            return []
        return self._run(fn, "Moving to Trash")

    @Slot(list, result=int)
    def deleteForever(self, paths):
        def fn(oid):
            for i, p in enumerate(paths):
                if os.path.isdir(p) and not os.path.islink(p):
                    shutil.rmtree(p)
                else:
                    os.remove(p)
                ip = os.path.join(TRASH, "info", os.path.basename(p) + ".trashinfo")
                if os.path.dirname(p) == os.path.join(TRASH, "files") and os.path.exists(ip):
                    os.remove(ip)
                self.opProgress.emit(oid, "Deleting", (i + 1) / len(paths))
            return []
        return self._run(fn, "Deleting")

    @Slot(list, result=int)
    def restore(self, paths):
        def fn(oid):
            made = []
            for p in paths:
                ip = os.path.join(TRASH, "info", os.path.basename(p) + ".trashinfo")
                d = {k: v for k, _, v in (l.strip().partition("=") for l in open(ip))}
                orig = urllib.parse.unquote(d["Path"])
                os.makedirs(os.path.dirname(orig), exist_ok=True)
                target = unique(os.path.dirname(orig), os.path.basename(orig), os.path.isdir(p))
                shutil.move(p, target); os.remove(ip); made.append(target)
            return made
        return self._run(fn, "Restoring")

    @Slot(result=int)
    def emptyTrash(self):
        def fn(oid):
            for sub in ("files", "info"):
                d = os.path.join(TRASH, sub)
                if os.path.isdir(d):
                    for n in os.listdir(d):
                        p = os.path.join(d, n)
                        shutil.rmtree(p) if os.path.isdir(p) and not os.path.islink(p) else os.remove(p)
            return []
        return self._run(fn, "Emptying Trash")

    @Slot(str, str, result="QVariant")
    def rename(self, path, new):
        new = new.strip()
        if not new or "/" in new:
            return {"ok": False, "msg": "That name isn't valid"}
        target = os.path.join(os.path.dirname(path), new)
        if target == path:
            return {"ok": True, "path": path}
        if os.path.lexists(target):
            return {"ok": False, "msg": f"“{new}” already exists"}
        try:
            os.rename(path, target)
            return {"ok": True, "path": target}
        except OSError as ex:
            return {"ok": False, "msg": ex.strerror or str(ex)}

    @Slot(str, str, bool, result="QVariant")
    def create(self, parent, name, folder):
        name = name.strip()
        if not name or "/" in name:
            return {"ok": False, "msg": "That name isn't valid"}
        target = os.path.join(parent, name)
        if os.path.lexists(target):
            return {"ok": False, "msg": f"“{name}” already exists"}
        try:
            if folder:
                os.mkdir(target)
            else:
                open(target, "x").close()
            return {"ok": True, "path": target}
        except OSError as ex:
            return {"ok": False, "msg": ex.strerror or str(ex)}

    @Slot(str, str, result=str)
    def suggestName(self, parent, base):
        return os.path.basename(unique(parent, base, "." not in base))

    @Slot(list, str, str, result=int)
    def compress(self, paths, dest, fmt):
        first = os.path.basename(paths[0].rstrip("/"))
        stem = first if len(paths) == 1 else "Archive"
        if len(paths) == 1 and "." in first and not os.path.isdir(paths[0]):
            stem = os.path.splitext(first)[0]
        out = unique(dest, stem + (".zip" if fmt == "zip" else ".tar.gz"))

        def fn(oid):
            files = []
            for p in paths:
                if os.path.isdir(p) and not os.path.islink(p):
                    for r, ds, fs in os.walk(p):
                        files.append((r, None))
                        for f in fs:
                            files.append((os.path.join(r, f), 1))
                else:
                    files.append((p, 1))
            n = max(1, len(files))
            base = dest.rstrip("/") + "/"
            if fmt == "zip":
                with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
                    for i, (f, isf) in enumerate(files):
                        arc = os.path.relpath(f, dest)
                        z.write(f, arc)
                        if i % 20 == 0:
                            self.opProgress.emit(oid, "Compressing", i / n)
            else:
                with tarfile.open(out, "w:gz") as t:
                    for p in paths:
                        t.add(p, arcname=os.path.relpath(p, dest))
            return [out]
        return self._run(fn, "Compressing")

    @Slot(str, str, result=int)
    def extract(self, path, dest):
        stem = os.path.basename(path)
        for suf in (".tar.gz", ".tar.xz", ".tar.bz2", ".tar.zst", ".tgz", ".zip", ".7z", ".rar", ".tar", ".gz", ".xz", ".bz2"):
            if stem.lower().endswith(suf):
                stem = stem[:-len(suf)]; break
        out = unique(dest, stem, True)

        def fn(oid):
            os.makedirs(out)
            try:
                shutil.unpack_archive(path, out)
            except (shutil.ReadError, ValueError):
                for cmd in (["7z", "x", "-y", "-o" + out, path], ["unar", "-q", "-o", out, path], ["bsdtar", "-xf", path, "-C", out]):
                    if shutil.which(cmd[0]) and subprocess.run(cmd, capture_output=True).returncode == 0:
                        break
                else:
                    shutil.rmtree(out, ignore_errors=True)
                    raise OSError("No tool found to open this archive (try: sudo apt install p7zip-full)")
            return [out]
        return self._run(fn, "Extracting")

    # ----- opening -----
    @Slot(str)
    def openPath(self, path):
        try:
            subprocess.Popen(["xdg-open", path], start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            pass

    @Slot(str)
    def terminalHere(self, path):
        for term, args in (("kitty", ["--directory", path]), ("foot", ["-D", path]), ("alacritty", ["--working-directory", path]),
                           ("wezterm", ["start", "--cwd", path]), ("xterm", [])):
            if shutil.which(term):
                subprocess.Popen([term] + args, cwd=path, start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                return

    @Slot(str)
    def newWindow(self, path):
        subprocess.Popen([sys.executable, os.path.abspath(__file__), "--new-window", path], start_new_session=True)

    @Slot(str, result=str)
    def readText(self, path):
        try:
            with open(path, "rb") as f:
                b = f.read(6000)
            if b"\0" in b:
                return ""
            return b.decode("utf-8", "replace")
        except OSError:
            return ""

    @Slot(str, result="QVariant")
    def props(self, path):
        try:
            st = os.lstat(path)
        except OSError as ex:
            return {"error": str(ex)}
        isd = os.path.isdir(path) and not os.path.islink(path)
        size, files, folders = st.st_size, 0, 0
        if isd:
            size = 0
            for r, ds, fs in os.walk(path):
                folders += len(ds); files += len(fs)
                for f in fs:
                    try: size += os.lstat(os.path.join(r, f)).st_size
                    except OSError: pass
                if files + folders > 60000:
                    break
        try: owner = pwd.getpwuid(st.st_uid).pw_name
        except KeyError: owner = str(st.st_uid)
        try: group = grp.getgrgid(st.st_gid).gr_name
        except KeyError: group = str(st.st_gid)
        return {"name": os.path.basename(path), "path": path, "dir": isd, "size": size, "sizeText": human(size),
                "files": files, "folders": folders, "mode": stat.filemode(st.st_mode), "owner": owner, "group": group,
                "modified": datetime.datetime.fromtimestamp(st.st_mtime).strftime("%d %b %Y, %H:%M"),
                "accessed": datetime.datetime.fromtimestamp(st.st_atime).strftime("%d %b %Y, %H:%M"),
                "mime": mimetypes.guess_type(path)[0] or ("inode/directory" if isd else "application/octet-stream"),
                "link": os.readlink(path) if os.path.islink(path) else ""}

    # ----- clipboard -----
    @Slot(list, bool)
    def setClipboard(self, paths, cut):
        md = QMimeData()
        urls = [QUrl.fromLocalFile(p) for p in paths]
        md.setUrls(urls)
        md.setData("x-special/gnome-copied-files", ("cut" if cut else "copy").encode() + b"\n" +
                   b"\n".join(u.toEncoded().data() for u in urls))
        md.setText("\n".join(paths))
        QGuiApplication.clipboard().setMimeData(md)

    @Slot(result="QVariant")
    def clipboard(self):
        md = QGuiApplication.clipboard().mimeData()
        if md is None or not md.hasUrls():
            return {"paths": [], "cut": False}
        paths = [u.toLocalFile() for u in md.urls() if u.isLocalFile()]
        cut = False
        if md.hasFormat("x-special/gnome-copied-files"):
            cut = bytes(md.data("x-special/gnome-copied-files")).split(b"\n", 1)[0] == b"cut"
        return {"paths": paths, "cut": cut}

    @Slot(str)
    def copyText(self, t):
        QGuiApplication.clipboard().setText(t)

    @Slot(str, result=str)
    def urlOf(self, p):
        return QUrl.fromLocalFile(p).toString()

    # ----- search -----
    @Slot(str, str, bool)
    def search(self, root, query, hidden):
        self._search_token += 1
        tok = self._search_token
        q = query.lower()

        def work():
            batch = []
            total = 0
            for r, ds, fs in os.walk(root):
                if tok != self._search_token:
                    return
                if not hidden:
                    ds[:] = [d for d in ds if not d.startswith(".")]
                for n in ds + fs:
                    if (not hidden and n.startswith(".")) or q not in n.lower():
                        continue
                    try:
                        full = os.path.join(r, n)
                        st = os.stat(full)
                        e = {"name": n, "path": full, "dir": stat.S_ISDIR(st.st_mode), "size": st.st_size, "mtime": st.st_mtime}
                    except OSError:
                        continue
                    ext = "" if e["dir"] else os.path.splitext(n)[1][1:].lower()
                    cat = "folder" if e["dir"] else EXT_CAT.get(ext, "other")
                    e.update({"ext": ext, "cat": cat, "kind": "Folder" if e["dir"] else (ext.upper() + " file" if ext else "File"),
                              "thumb": full if (cat == "image" and ext in IMG_EXT) else "", "hidden": n.startswith("."),
                              "link": False, "exec": False, "where": os.path.dirname(full)})
                    batch.append(e); total += 1
                    if len(batch) >= 60:
                        self.searchBatch.emit(tok, batch); batch = []
                    if total >= 4000:
                        break
                if total >= 4000:
                    break
            if batch and tok == self._search_token:
                self.searchBatch.emit(tok, batch)
            self.searchDone.emit(tok)
        threading.Thread(target=work, daemon=True).start()

    @Slot()
    def cancelSearch(self):
        self._search_token += 1

    # ----- chooser mode (used by the file-picker portal) -----
    @Slot(result="QVariant")
    def chooserInfo(self):
        return self._chooser

    @Slot(list)
    def finishChoose(self, paths):
        out = self._chooser.get("out")
        if out:
            with open(out, "w") as f:
                json.dump(paths, f)
        QGuiApplication.exit(0)

    @Slot()
    def cancelChoose(self):
        QGuiApplication.exit(1)

    @Slot()
    def quit(self):
        QGuiApplication.quit()


def parse_args(argv):
    a = {"paths": [], "chooser": None, "select": False, "new": False}
    ch = None
    i = 0
    while i < len(argv):
        x = argv[i]
        if x == "--choose":
            ch = {"mode": "open", "multiple": False, "title": "", "out": "", "name": "", "filters": [], "start": HOME}
        elif x in ("--mode", "--title", "--out", "--name", "--start", "--filters") and i + 1 < len(argv):
            v = argv[i + 1]; i += 1
            if ch is None: ch = {}
            if x == "--mode": ch["mode"] = v
            elif x == "--title": ch["title"] = v
            elif x == "--out": ch["out"] = v
            elif x == "--name": ch["name"] = v
            elif x == "--start": ch["start"] = v
            elif x == "--filters":
                try: ch["filters"] = json.loads(v)
                except Exception: ch["filters"] = []
        elif x == "--multiple":
            if ch is not None: ch["multiple"] = True
        elif x == "--select":
            a["select"] = True
        elif x == "--new-window":
            a["new"] = True
        elif x == "--background":
            a["background"] = True
        elif not x.startswith("--"):
            if x.startswith("file://"):
                x = urllib.parse.unquote(x[7:])
            a["paths"].append(os.path.abspath(x) if x != "trash:///" else x)
        i += 1
    a["chooser"] = ch
    return a


def send_to_running(args):
    try:
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.settimeout(1.0)
        s.connect(SOCK)
        s.sendall((json.dumps({"paths": args["paths"], "select": args["select"]}) + "\n").encode())
        s.close()
        return True
    except OSError:
        return False


def serve(backend):
    try:
        if os.path.exists(SOCK):
            os.unlink(SOCK)
        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        srv.bind(SOCK); srv.listen(4)
    except OSError:
        return

    def loop():
        while True:
            try:
                c, _ = srv.accept()
                data = c.makefile().readline()
                c.close()
                m = json.loads(data)
                backend.openRequested.emit(m.get("paths", []), bool(m.get("select")))
            except Exception:
                pass
    threading.Thread(target=loop, daemon=True).start()


def main():
    args = parse_args(sys.argv[1:])
    if not args["chooser"] and not args["new"] and send_to_running(args):
        return 0
    os.environ.setdefault("QT_QUICK_CONTROLS_STYLE", "Basic")
    app = QGuiApplication(sys.argv[:1])
    app.setApplicationName("Gargantua Files")
    app.setDesktopFileName("gargantua-files-chooser" if args["chooser"] else "gargantua-files")
    be = Backend(args["chooser"])
    eng = QQmlApplicationEngine()
    eng.rootContext().setContextProperty("backend", be)
    eng.rootContext().setContextProperty("startPaths", args["paths"])
    eng.rootContext().setContextProperty("startSelect", args["select"])
    eng.load(QUrl.fromLocalFile(os.path.join(HERE, "main.qml")))
    if not eng.rootObjects():
        return 1
    if not args["chooser"]:
        serve(be)
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
