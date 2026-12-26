#!/usr/bin/env python3
"""Gargantua Files: portal FileChooser backend + org.freedesktop.FileManager1."""
import asyncio, json, os, sys, tempfile, mimetypes, urllib.parse, shutil
from dbus_next.aio import MessageBus
from dbus_next.service import ServiceInterface, method
from dbus_next import Variant, BusType, RequestNameReply

HERE = os.path.dirname(os.path.realpath(__file__))
APP = os.environ.get("GFILES_BIN") or shutil.which("gargantua-files") or os.path.expanduser("~/.local/bin/gargantua-files")
LOG = os.path.expanduser("~/.gargantua-portal.log")

def log(*a):
    try:
        with open(LOG, "a") as f: f.write(" ".join(str(x) for x in a) + "\n")
    except Exception: pass

MIME_GLOBS = {"image/*": ["*.png","*.jpg","*.jpeg","*.gif","*.webp","*.bmp","*.svg","*.tiff","*.avif"],
              "video/*": ["*.mp4","*.mkv","*.webm","*.avi","*.mov"], "audio/*": ["*.mp3","*.flac","*.ogg","*.wav","*.m4a","*.opus"],
              "text/*": ["*.txt","*.md","*.log","*.csv"]}

def to_globs(patterns):
    g = []
    for kind, pat in patterns:
        if kind == 0: g.append(pat)
        elif pat in MIME_GLOBS: g += MIME_GLOBS[pat]
        else:
            for ext in mimetypes.guess_all_extensions(pat) or []: g.append("*" + ext)
    return g or ["*"]

def bytes_path(v):
    try:
        return bytes(v).rstrip(b"\0").decode()
    except Exception:
        return ""

def to_uri(p): return "file://" + urllib.parse.quote(p)
def from_uri(u):
    return urllib.parse.unquote(u[7:]) if u.startswith("file://") else u

class Request(ServiceInterface):
    def __init__(self):
        super().__init__("org.freedesktop.impl.portal.Request")
        self.proc = None
    @method()
    def Close(self):
        if self.proc and self.proc.returncode is None:
            self.proc.terminate()

class FileChooser(ServiceInterface):
    def __init__(self, bus):
        super().__init__("org.freedesktop.impl.portal.FileChooser")
        self.bus = bus

    async def _run(self, handle, title, opts, mode, extra=None):
        req = Request(); self.bus.export(handle, req)
        out = tempfile.mktemp(prefix="gfiles-", suffix=".json")
        cmd = [APP, "--choose", "--mode", mode, "--title", title or "", "--out", out]
        o = {k: (v.value if isinstance(v, Variant) else v) for k, v in opts.items()}
        if o.get("multiple"): cmd.append("--multiple")
        flt = o.get("filters")
        if flt:
            cmd += ["--filters", json.dumps([[n, to_globs(p)] for n, p in flt])]
        if o.get("current_name"): cmd += ["--name", str(o["current_name"])]
        start = bytes_path(o["current_folder"]) if o.get("current_folder") else ""
        if not start and o.get("current_file"):
            start = os.path.dirname(bytes_path(o["current_file"]))
        if start and os.path.isdir(start): cmd += ["--start", start]
        log("run", cmd)
        try:
            req.proc = await asyncio.create_subprocess_exec(*cmd, env=dict(os.environ, QT_QPA_PLATFORM=os.environ.get("QT_QPA_PLATFORM", "wayland")))
            rc = await req.proc.wait()
        except Exception as e:
            log("spawn failed", e); self.bus.unexport(handle); return [2, {}]
        self.bus.unexport(handle)
        paths = []
        try:
            with open(out) as f: paths = json.load(f)
        except Exception: pass
        try: os.unlink(out)
        except Exception: pass
        if rc != 0 or not paths:
            return [1, {}]
        if mode == "open" and not o.get("multiple"): paths = paths[:1]
        if mode == "save": paths = paths[:1]
        res = {"uris": Variant("as", extra(paths) if extra else [to_uri(p) for p in paths])}
        return [0, res]

    @method()
    async def OpenFile(self, handle: "o", app_id: "s", parent_window: "s", title: "s", options: "a{sv}") -> "ua{sv}":
        d = bool(options.get("directory") and options["directory"].value)
        return await self._run(handle, title, options, "dir" if d else "open")

    @method()
    async def SaveFile(self, handle: "o", app_id: "s", parent_window: "s", title: "s", options: "a{sv}") -> "ua{sv}":
        return await self._run(handle, title, options, "save")

    @method()
    async def SaveFiles(self, handle: "o", app_id: "s", parent_window: "s", title: "s", options: "a{sv}") -> "ua{sv}":
        names = []
        if "files" in options:
            names = [bytes_path(b) for b in options["files"].value]
        def extra(paths):
            base = paths[0]
            return [to_uri(os.path.join(base, n)) for n in names] or [to_uri(base)]
        return await self._run(handle, title, options, "dir", extra)

class FileManager1(ServiceInterface):
    def __init__(self):
        super().__init__("org.freedesktop.FileManager1")
    def _spawn(self, args):
        log("fm1", args)
        asyncio.get_event_loop().create_task(asyncio.create_subprocess_exec(APP, *args))
    @method()
    def ShowFolders(self, uris: "as", startup_id: "s"):
        self._spawn([from_uri(u) for u in uris])
    @method()
    def ShowItems(self, uris: "as", startup_id: "s"):
        self._spawn(["--select"] + [from_uri(u) for u in uris])
    @method()
    def ShowItemProperties(self, uris: "as", startup_id: "s"):
        self._spawn(["--select"] + [from_uri(u) for u in uris])

async def main():
    bus = await MessageBus(bus_type=BusType.SESSION).connect()
    bus.export("/org/freedesktop/portal/desktop", FileChooser(bus))
    bus.export("/org/freedesktop/FileManager1", FileManager1())
    for name in ("org.freedesktop.impl.portal.desktop.gargantua", "org.freedesktop.FileManager1"):
        r = await bus.request_name(name)
        log("name", name, r)
    await bus.wait_for_disconnect()

if __name__ == "__main__":
    asyncio.run(main())
