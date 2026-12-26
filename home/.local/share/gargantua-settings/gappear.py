"""Gargantua Settings — Appearance backend (stdlib only).
Wallpaper (hyprpaper / swww / awww / swaybg) and lock-screen background (hyprlock.conf).
Usage as script:  python3 gappear.py apply-wall    (called at login by gs-autostart)
"""
import os, sys, json, re, shutil, subprocess, time, hashlib, pathlib

HOME = pathlib.Path(os.environ.get("HOME", "~")).expanduser()
CFG = HOME / ".config/gargantua/appearance.json"
LIB = HOME / ".local/share/gargantua/wallpapers"
HYPR = HOME / ".config/hypr"
PAPER = HYPR / "hyprpaper.conf"
LOCK = HYPR / "hyprlock.conf"
APPDIR = pathlib.Path(os.environ.get("GS_APPDIR", pathlib.Path(__file__).resolve().parent))
MARK = "# gargantua-settings-managed"
EXTS = {".jpg", ".jpeg", ".png", ".webp", ".bmp"}
LOCK_EXTS = {".jpg", ".jpeg", ".png", ".webp"}
BLUR = {"off": (0, 0), "soft": (2, 4), "strong": (3, 8)}   # passes, size


def _env():
    """Child programs (hyprpaper, swww...) must find the Wayland session even when we start early."""
    env = dict(os.environ)
    rt = env.get("XDG_RUNTIME_DIR") or "/run/user/%d" % os.getuid()
    env["XDG_RUNTIME_DIR"] = rt
    if not env.get("WAYLAND_DISPLAY"):
        import glob
        socks = sorted(p for p in glob.glob(rt + "/wayland-*") if not p.endswith(".lock"))
        if socks:
            env["WAYLAND_DISPLAY"] = os.path.basename(socks[0])
    return env


def _run(cmd, timeout=8):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env=_env())
        return p.returncode, (p.stdout + p.stderr)
    except Exception as e:
        return 127, str(e)


def _which(n):
    return shutil.which(n)


def _running(name):
    return _run(["pgrep", "-x", name])[0] == 0


def load():
    try:
        d = json.loads(CFG.read_text())
    except Exception:
        d = {}
    d.setdefault("wall", {"path": "", "fit": "cover"})
    d.setdefault("lock", {"path": "", "follow": True, "blur": "soft", "dim": 0.25})
    return d


def save(d):
    CFG.parent.mkdir(parents=True, exist_ok=True)
    tmp = CFG.with_suffix(".tmp"); tmp.write_text(json.dumps(d, indent=1)); tmp.replace(CFG)


# ───────────────────────── images ─────────────────────────
def _scan_dir(d, depth=1, limit=80):
    out = []
    d = pathlib.Path(d)
    if not d.is_dir():
        return out
    try:
        for root, dirs, files in os.walk(d):
            if str(pathlib.Path(root).relative_to(d)).count(os.sep) >= depth:
                dirs[:] = []
            for f in sorted(files):
                p = pathlib.Path(root) / f
                if p.suffix.lower() in EXTS and not f.startswith("."):
                    out.append(str(p))
                    if len(out) >= limit:
                        return out
    except OSError:
        pass
    return out


def _h8(p):
    try:
        return hashlib.sha1(pathlib.Path(p).read_bytes()).hexdigest()[:8]
    except OSError:
        return ""


def _canon(p):
    """A library copy of a built-in picture is shown as the built-in one."""
    m = re.search(r"-([0-9a-f]{8})\.\w+$", p or "")
    if m and LIB in pathlib.Path(p).parents:
        for b in _scan_dir(APPDIR / "wallpapers", 0):
            if _h8(b) == m.group(1):
                return b
    return p


def library():
    """Built-in wallpapers shipped with the app + the user's own copies."""
    groups = []
    builtin = _scan_dir(APPDIR / "wallpapers", 0)
    if builtin:
        groups.append({"name": "Gargantua", "items": builtin})
    bh = {_h8(p) for p in builtin}
    mine = [p for p in _scan_dir(LIB, 0) if not re.search(r"-([0-9a-f]{8})\.\w+$", p) or re.search(r"-([0-9a-f]{8})\.\w+$", p).group(1) not in bh]
    seen = set(mine)
    for sub in ("Pictures/Wallpapers", "Pictures", "Wallpapers"):
        for p in _scan_dir(HOME / sub, 0, 40):
            if p not in seen:
                seen.add(p); mine.append(p)
    if mine:
        groups.append({"name": "Yours", "items": mine})
    sysimgs = []
    for d in ("/usr/share/backgrounds", "/usr/share/wallpapers"):
        sysimgs += _scan_dir(d, 2, 30)
    if sysimgs:
        groups.append({"name": "System", "items": sysimgs[:40]})
    return groups


def browse(path=""):
    """Read-only folder listing for the in-app image picker."""
    p = pathlib.Path(path).expanduser() if path else (HOME / "Pictures" if (HOME / "Pictures").is_dir() else HOME)
    try:
        p = p.resolve()
        if not p.is_dir():
            p = HOME
        dirs, imgs = [], []
        for e in sorted(os.scandir(p), key=lambda e: e.name.lower()):
            if e.name.startswith("."):
                continue
            try:
                if e.is_dir():
                    dirs.append(e.name)
                elif pathlib.Path(e.name).suffix.lower() in EXTS and len(imgs) < 400:
                    imgs.append(e.name)
            except OSError:
                pass
        places = [{"name": n, "path": str(HOME / n)} for n in ("Pictures", "Downloads", "Desktop", "Documents") if (HOME / n).is_dir()]
        return {"path": str(p), "parent": str(p.parent) if p != p.parent else "", "dirs": dirs[:300], "images": imgs,
                "places": [{"name": "Home", "path": str(HOME)}] + places, "error": ""}
    except OSError as e:
        return {"path": str(p), "parent": str(HOME), "dirs": [], "images": [], "places": [], "error": "Cannot open this folder: %s" % e.strerror}


def import_image(src):
    """Copy a picked image into the library so it keeps working if the original moves."""
    s = str(src)
    if s.startswith("file://"):
        from urllib.parse import unquote
        s = unquote(s[7:])
    p = pathlib.Path(s).expanduser()
    if not p.is_file() or p.suffix.lower() not in EXTS:
        return False, "That is not an image (jpg, png, webp)", ""
    try:
        LIB.mkdir(parents=True, exist_ok=True)
        if LIB in p.parents:
            return True, "", str(p)
        h = hashlib.sha1(p.read_bytes()).hexdigest()[:8]
        dst = LIB / (re.sub(r"[^\w.\- ]", "_", p.stem)[:40] + "-" + h + p.suffix.lower())
        if not dst.exists():
            shutil.copy2(p, dst)
        return True, "", str(dst)
    except OSError as e:
        return False, "Could not copy: %s" % e, ""


# ───────────────────────── wallpaper ─────────────────────────
def detect_backend():
    """What can set a wallpaper here. Prefers the one that is already running."""
    cands = [("hyprpaper", "hyprpaper"), ("awww", "awww-daemon"), ("swww", "swww-daemon"), ("swaybg", "swaybg")]
    for name, proc in cands:
        if _which(name) and _running(proc):
            return name
    for name, _ in cands:
        if _which(name):
            return name
    return ""


def _paper_formats(path, fit):
    """hyprpaper changed its config syntax; try the likelier one first, fall back to the other."""
    legacy_prefix = {"cover": "", "contain": "contain:"}.get(fit, "")
    legacy = "preload = %s\nwallpaper = , %s%s\nsplash = false\nipc = on\n" % (path, legacy_prefix, path)
    block_fit = "    fit_mode = %s\n" % ("contain" if fit == "contain" else "cover")
    block = "wallpaper {\n    monitor =\n    path = %s\n%s}\nsplash = false\nipc = on\n" % (path, block_fit)
    block_nofit = "wallpaper {\n    monitor =\n    path = %s\n}\nsplash = false\nipc = on\n" % path
    legacy_nofit = "preload = %s\nwallpaper = , %s\nsplash = false\nipc = on\n" % (path, path)
    cur = ""
    try:
        cur = PAPER.read_text()
    except OSError:
        pass
    code, ver = _run(["hyprpaper", "--version"], 3)
    m = re.search(r"v?(\d+)\.(\d+)", ver or "")
    newer = bool(re.search(r"^\s*wallpaper\s*\{", cur, re.M)) or (bool(m) and (int(m.group(1)), int(m.group(2))) >= (0, 8))
    order = [block, block_nofit, legacy, legacy_nofit] if newer else [legacy, legacy_nofit, block, block_nofit]
    return order


def _apply_hyprpaper(path, fit):
    HYPR.mkdir(parents=True, exist_ok=True)
    bak = PAPER.with_name(PAPER.name + ".before-settings")
    if PAPER.exists() and MARK not in PAPER.read_text() and not bak.exists():
        shutil.copy2(PAPER, bak)
    last = ""
    for body in _paper_formats(path, fit):
        PAPER.write_text(MARK + "\n" + body)
        _run(["pkill", "-x", "hyprpaper"]); time.sleep(0.3)
        log = open(HOME / ".settings-wallpaper.log", "a")
        subprocess.Popen(["hyprpaper"], env=_env(), stdout=log, stderr=log, start_new_session=True, stdin=subprocess.DEVNULL)
        time.sleep(2.0)
        if _running("hyprpaper"):
            return True, "Wallpaper changed"
        last = "hyprpaper did not start with this config"
    return False, last


def _apply_swww(tool, path, fit):
    daemon = tool + "-daemon"
    if not _running(daemon):
        subprocess.Popen([daemon], env=_env(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        time.sleep(1.0)
    c, o = _run([tool, "img", path, "--resize", "fit" if fit == "contain" else "crop", "--transition-type", "fade"], 15)
    return c == 0, "Wallpaper changed" if c == 0 else o.strip()[-120:]


def _apply_swaybg(path, fit):
    _run(["pkill", "-x", "swaybg"])
    subprocess.Popen(["swaybg", "-i", path, "-m", "fit" if fit == "contain" else "fill"], env=_env(),
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    time.sleep(0.6)
    return _running("swaybg"), "Wallpaper changed" if _running("swaybg") else "swaybg did not start"


def apply_wall(path=None, fit=None, boot=False):
    d = load()
    path = path or d["wall"].get("path")
    fit = fit or d["wall"].get("fit", "cover")
    if not path or not os.path.isfile(path):
        return False, "No wallpaper chosen yet"
    be = detect_backend()
    if not be:
        return False, "No wallpaper tool found. Install one: sudo apt install hyprpaper"
    if be == "hyprpaper":
        if boot and _running("hyprpaper"):
            return True, "already running"
        return _apply_hyprpaper(path, fit)
    if be in ("swww", "awww"):
        return _apply_swww(be, path, fit)
    return _apply_swaybg(path, fit)


def set_wallpaper(path, fit=None):
    ok, msg, p = import_image(path)
    if not ok:
        return False, msg
    d = load()
    fit = fit or d["wall"].get("fit", "cover")
    ok, msg = apply_wall(p, fit)
    if ok:
        d["wall"] = {"path": p, "fit": fit}
        save(d)
        if d["lock"].get("follow"):
            if pathlib.Path(p).suffix.lower() in LOCK_EXTS:
                l_ok, l_msg = set_lock(p, True, d["lock"]["blur"], d["lock"]["dim"], _quiet=True)
                if l_ok:
                    return True, "Wallpaper and lock screen changed"
                if l_msg:
                    return True, "Wallpaper changed. Lock screen: " + l_msg
    return ok, msg


def set_fit(fit):
    d = load()
    if not d["wall"].get("path"):
        d["wall"]["fit"] = fit; save(d); return True, "Saved"
    ok, msg = apply_wall(d["wall"]["path"], fit)
    if ok:
        d["wall"]["fit"] = fit; save(d)
    return ok, msg


# ───────────────────────── lock screen (hyprlock) ─────────────────────────
MINIMAL_LOCK = MARK + """
general {
    hide_cursor = true
}

background {
    monitor =
    path = %(path)s
    blur_passes = %(passes)d
    blur_size = %(size)d
    brightness = %(bright).2f
}

label {
    monitor =
    text = $TIME
    color = rgba(255, 233, 190, 1.0)
    font_size = 96
    font_family = Inter
    position = 0, 160
    halign = center
    valign = center
}

input-field {
    monitor =
    size = 280, 54
    outline_thickness = 2
    outer_color = rgba(245, 158, 11, 0.9)
    inner_color = rgba(15, 13, 20, 0.8)
    font_color = rgba(255, 233, 190, 1.0)
    fade_on_empty = true
    placeholder_text = <i>Touch the sensor or type your password</i>
    rounding = 18
    position = 0, -60
    halign = center
    valign = center
}
"""


def _find_block(text, name):
    """Return (start, end) of the first `name { ... }` block (end exclusive), or None."""
    m = re.search(r"^[ \t]*%s[ \t]*\{" % re.escape(name), text, re.M)
    if not m:
        return None
    depth, i = 0, m.end() - 1
    while i < len(text):
        if text[i] == "{":
            depth += 1
        elif text[i] == "}":
            depth -= 1
            if depth == 0:
                return m.start(), i + 1
        i += 1
    return None


def _set_key(block, key, value):
    pat = re.compile(r"^([ \t]*)%s[ \t]*=.*$" % re.escape(key), re.M)
    if pat.search(block):
        return pat.sub(lambda m: "%s%s = %s" % (m.group(1), key, value), block, count=1)
    return re.sub(r"\}\s*$", "    %s = %s\n}" % (key, value), block)


def lock_info():
    d = load()
    exists = LOCK.exists()
    txt = LOCK.read_text() if exists else ""
    return {"installed": bool(_which("hyprlock")), "hasConfig": exists, "managed": MARK in txt,
            "hasBackup": LOCK.with_name(LOCK.name + ".before-settings").exists()}


def set_lock(path, follow=None, blur=None, dim=None, _quiet=False):
    d = load()
    L = d["lock"]
    if path is not None and path != "":
        ok, msg, p = import_image(path)
        if not ok:
            return False, msg
        if pathlib.Path(p).suffix.lower() not in LOCK_EXTS:
            return False, "Lock screen supports jpg, png and webp"
        L["path"] = p
    if follow is not None:
        L["follow"] = bool(follow)
    if blur in BLUR:
        L["blur"] = blur
    if dim is not None:
        L["dim"] = max(0.0, min(0.8, float(dim)))
    if not L.get("path"):
        d["lock"] = L; save(d); return True, "Saved"
    passes, size = BLUR[L["blur"]]
    bright = 1.0 - L["dim"]
    HYPR.mkdir(parents=True, exist_ok=True)
    try:
        if not LOCK.exists():
            LOCK.write_text(MINIMAL_LOCK % {"path": L["path"], "passes": passes, "size": size, "bright": bright})
        else:
            txt = LOCK.read_text()
            bak = LOCK.with_name(LOCK.name + ".before-settings")
            if MARK not in txt and not bak.exists():
                shutil.copy2(LOCK, bak)
            blk = _find_block(txt, "background")
            if blk:
                b = txt[blk[0]:blk[1]]
                for k, v in (("path", L["path"]), ("blur_passes", passes), ("blur_size", size), ("brightness", "%.2f" % bright)):
                    b = _set_key(b, k, v)
                txt = txt[:blk[0]] + b + txt[blk[1]:]
            else:
                txt = ("background {\n    monitor =\n    path = %s\n    blur_passes = %d\n    blur_size = %d\n    brightness = %.2f\n}\n\n"
                       % (L["path"], passes, size, bright)) + txt
            LOCK.write_text(txt)
    except OSError as e:
        return False, "Could not write hyprlock.conf: %s" % e
    d["lock"] = L; save(d)
    note = "" if _which("hyprlock") else " (hyprlock is not installed: sudo apt install hyprlock)"
    return True, "Lock screen background saved" + note


def restore_lock():
    bak = LOCK.with_name(LOCK.name + ".before-settings")
    if bak.exists():
        shutil.copy2(bak, LOCK); return True, "Your original hyprlock.conf is back"
    if LOCK.exists() and MARK in LOCK.read_text():
        LOCK.unlink(); return True, "Removed the generated lock screen config"
    return False, "Nothing to restore"


def info():
    d = load()
    w = dict(d["wall"]); w["path"] = _canon(w.get("path"))
    l = dict(d["lock"]); l["path"] = _canon(l.get("path"))
    return {"wall": w, "lock": l, "groups": library(), "backend": detect_backend(),
            "lockInfo": lock_info(), "libDir": str(LIB)}


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "apply-wall":
        ok, msg = apply_wall(boot=True)
        print(msg); sys.exit(0 if ok else 1)
