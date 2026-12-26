#!/usr/bin/env python3
"""Gargantua keyboard-language popup daemon (stdlib only).
Listens to Hyprland's event socket; on every layout change it asks the `kbosd` Quickshell
instance to show the popup:  quickshell ipc -c kbosd call kbosd show LABELS FROM TO POS MS
Settings: ~/.config/gargantua/kbosd.json  {enabled, pos: bottom|center|top, ms}"""
import os, sys, json, socket, subprocess, time, glob, re, pathlib
import xml.etree.ElementTree as ET

HOME = pathlib.Path(os.environ.get("HOME", "~")).expanduser()
CFG = HOME / ".config/gargantua/kbosd.json"
LABEL = {"us": "EN", "gb": "UK", "ir": "FA", "ru": "RU", "de": "DE", "fr": "FR", "es": "ES", "ar": "AR", "tr": "TR",
         "it": "IT", "pt": "PT", "il": "HE", "ua": "UA", "jp": "JP", "kr": "KR", "cn": "ZH", "in": "HI", "pl": "PL"}
XKB = ["/usr/share/X11/xkb/rules/evdev.xml", "/usr/share/X11/xkb/rules/base.xml"]
_desc = None


def env():
    e = dict(os.environ)
    rt = e.get("XDG_RUNTIME_DIR") or "/run/user/%d" % os.getuid()
    e["XDG_RUNTIME_DIR"] = rt
    if not e.get("HYPRLAND_INSTANCE_SIGNATURE"):
        sig = sorted(glob.glob(rt + "/hypr/*/"))
        if sig:
            e["HYPRLAND_INSTANCE_SIGNATURE"] = os.path.basename(sig[-1].rstrip("/"))
    if not e.get("WAYLAND_DISPLAY"):
        s = sorted(p for p in glob.glob(rt + "/wayland-*") if not p.endswith(".lock"))
        if s:
            e["WAYLAND_DISPLAY"] = os.path.basename(s[0])
    return e


def cfg():
    d = {"enabled": True, "pos": "bottom", "ms": 1400}
    try:
        d.update(json.loads(CFG.read_text()))
    except Exception:
        pass
    d["ms"] = max(500, min(5000, int(d.get("ms") or 1400)))
    if d.get("pos") not in ("bottom", "center", "top"):
        d["pos"] = "bottom"
    return d


def descriptions():
    """{ 'English (US)': 'us', 'Persian': 'ir', 'English (US, intl., with dead keys)': 'us', ... } from the xkb rules."""
    global _desc
    if _desc is not None:
        return _desc
    _desc = {}
    for f in XKB:
        try:
            root = ET.parse(f).getroot()
        except Exception:
            continue
        for lay in root.iter("layout"):
            ci = lay.find("configItem")
            if ci is None:
                continue
            code = (ci.findtext("name") or "").strip()
            d = (ci.findtext("description") or "").strip()
            if code and d:
                _desc.setdefault(d, code)
            for v in lay.iter("variant"):
                vd = (v.find("configItem").findtext("description") or "").strip() if v.find("configItem") is not None else ""
                if vd:
                    _desc.setdefault(vd, code)
        break
    return _desc


def code_of(name):
    d = descriptions()
    if name in d:
        return d[name]
    low = name.lower()
    for k, v in d.items():
        if k.lower() == low:
            return v
    for k, v in d.items():                       # "English (US)" vs "English (US, intl.)"
        if low.startswith(k.lower()) or k.lower().startswith(low):
            return v
    for word, c in (("english", "us"), ("persian", "ir"), ("farsi", "ir"), ("russian", "ru"), ("german", "de"),
                    ("french", "fr"), ("arabic", "ar"), ("turkish", "tr"), ("spanish", "es")):
        if word in low:
            return c
    return ""


_ENV = None
STATE = HOME / ".cache/gargantua-kbosd.json"


def push(labels, frm, to, pos, ms):
    """The popup reads its data from a small file; the IPC call only says 'look now' (no arguments)."""
    STATE.parent.mkdir(parents=True, exist_ok=True)
    t = STATE.with_suffix(".tmp")
    t.write_text(json.dumps({"labels": labels, "from": frm, "to": to, "pos": pos, "ms": ms}))
    t.replace(STATE)
    global _ENV
    if _ENV is None:
        _ENV = env()
    p = subprocess.run(["quickshell", "ipc", "-c", "kbosd", "call", "kbosd", "popup"], env=_ENV, capture_output=True, text=True, timeout=6)
    if p.returncode != 0:
        say("popup call failed:", (p.stdout + p.stderr).strip()[:200])
    return p.returncode == 0, (p.stdout + p.stderr).strip()[-200:]


def say(*a):
    print(time.strftime("%H:%M:%S"), *a, flush=True)


_cache = (0.0, None)


def configured():
    global _cache
    if _cache[1] and time.time() - _cache[0] < 5:
        return _cache[1]
    r = _configured()
    _cache = (time.time(), r)
    return r


def _configured():
    """Layout codes, e.g. ['us','ir']: from the option, else from the keyboard list."""
    try:
        p = subprocess.run(["hyprctl", "-j", "getoption", "input:kb_layout"], capture_output=True, text=True,
                           timeout=3, env=env())
        s = json.loads(p.stdout).get("str", "")
        codes = [x for x in s.split(",") if x]
        if len(codes) >= 2:
            return codes
    except Exception:
        pass
    try:
        p = subprocess.run(["hyprctl", "-j", "devices"], capture_output=True, text=True, timeout=3, env=env())
        for k in json.loads(p.stdout).get("keyboards", []):
            codes = [x for x in str(k.get("layout", "")).split(",") if x]
            if len(codes) >= 2:
                return codes
    except Exception:
        pass
    return ["us"]


def labels_for(codes):
    out = []
    for c in codes:
        lab = LABEL.get(c, c.upper()[:2])
        out.append(lab)
    return out


class Daemon:
    def __init__(self):
        self.cur = 0                             # the first layout is the default one
        self.last = 0.0

    def on_layout(self, layout_name):
        now = time.time()
        if now - self.last < 0.05:               # Hyprland sends one event per keyboard
            return
        self.last = now
        c = cfg()
        say("layout event:", layout_name, "| enabled:", c["enabled"])
        if not c["enabled"]:
            return
        codes = configured()
        labs = labels_for(codes)
        code = code_of(layout_name)
        if code in codes:
            to = codes.index(code)
        else:
            to = (self.cur + 1) % len(codes)
        frm = self.cur if self.cur < len(codes) else to
        self.cur = to
        say("layouts", codes, "from", frm, "to", to)
        if len(codes) < 2:
            say("only one layout known, nothing to show")
            return
        push(labs, frm, to, c["pos"], c["ms"])

    def line(self, ln):
        if ln.startswith("activelayout>>"):
            data = ln.split(">>", 1)[1]
            self.on_layout(data.split(",", 1)[1] if "," in data else data)


def sock_path():
    e = env()
    sig = e.get("HYPRLAND_INSTANCE_SIGNATURE", "")
    return "%s/hypr/%s/.socket2.sock" % (e["XDG_RUNTIME_DIR"], sig)


def main():
    global _ENV
    _ENV = env()
    say("listening on", sock_path())
    d = Daemon()
    while True:
        try:
            s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s.connect(sock_path())
            say("connected")
            buf = b""
            while True:
                chunk = s.recv(4096)
                if not chunk:
                    break
                buf += chunk
                while b"\n" in buf:
                    ln, buf = buf.split(b"\n", 1)
                    d.line(ln.decode("utf-8", "replace"))
        except Exception:
            pass
        time.sleep(2)                             # compositor not ready or restarted: try again


if __name__ == "__main__":
    main()
