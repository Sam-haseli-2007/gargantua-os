"""Gargantua Settings — Island & Dock backend (stdlib only).
Island: settings live in ~/.config/gargantua/island.json, which the (patched) island re-reads every 2 s.
Dock:   nwg-dock-hyprland started with arguments built from ~/.config/gargantua/dock.json.
Script use at login:  python3 gshell.py dock-start
"""
import os, sys, json, re, glob, shutil, subprocess, time, pathlib, configparser

HOME = pathlib.Path(os.environ.get("HOME", "~")).expanduser()
ISLAND_CFG = HOME / ".config/gargantua/island.json"
DOCK_CFG = HOME / ".config/gargantua/dock.json"
ISLAND_QML = HOME / ".config/quickshell/island/shell.qml"
OV_CFG = HOME / ".config/gargantua/overview.json"
OV_DIR = HOME / ".config/quickshell/overview"
DOCK_CSS = HOME / ".config/nwg-dock-hyprland/style.css"
PINNED = HOME / ".cache/nwg-dock-pinned"
APPDIR = pathlib.Path(os.environ.get("GS_APPDIR", pathlib.Path(__file__).resolve().parent))
MARK = "gargantua-settings-managed"
CFG_MARK = "// gargantua-island-config"

ISLAND_DEFAULTS = {"enabled": True, "topMargin": 8, "showClock": True, "showBattery": True, "clock24": True,
                   "anim": 1, "hideFullscreen": True, "border": True, "hiddenPages": []}
DOCK_DEFAULTS = {"enabled": False, "pos": "bottom", "size": 52, "margin": 10, "autohide": False,
                 "reserve": False, "launcher": True}
OV_DEFAULTS = {"enabled": False, "corner": "tl", "delay": 150, "count": 4}


def _env():
    env = dict(os.environ)
    rt = env.get("XDG_RUNTIME_DIR") or "/run/user/%d" % os.getuid()
    env["XDG_RUNTIME_DIR"] = rt
    if not env.get("WAYLAND_DISPLAY"):
        socks = sorted(p for p in glob.glob(rt + "/wayland-*") if not p.endswith(".lock"))
        if socks:
            env["WAYLAND_DISPLAY"] = os.path.basename(socks[0])
    if not env.get("HYPRLAND_INSTANCE_SIGNATURE"):
        sig = sorted(glob.glob(rt + "/hypr/*/"))
        if sig:
            env["HYPRLAND_INSTANCE_SIGNATURE"] = os.path.basename(sig[-1].rstrip("/"))
    return env


def _run(cmd, timeout=8):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env=_env())
        return p.returncode, p.stdout + p.stderr
    except Exception as e:
        return 127, str(e)


def _running(pat):
    return _run(["pgrep", "-f", pat])[0] == 0


def _load(path, defaults):
    try:
        d = json.loads(path.read_text())
        if not isinstance(d, dict):
            d = {}
    except Exception:
        d = {}
    out = dict(defaults)
    out.update({k: v for k, v in d.items() if k in defaults})
    return out


def _save(path, d):
    path.parent.mkdir(parents=True, exist_ok=True)
    t = path.with_suffix(".tmp"); t.write_text(json.dumps(d, indent=1)); t.replace(path)


# ───────────────────────── island ─────────────────────────
def island_info():
    qml = ""
    try:
        qml = ISLAND_QML.read_text()
    except OSError:
        pass
    return {"cfg": _load(ISLAND_CFG, ISLAND_DEFAULTS), "installed": ISLAND_QML.exists(),
            "patched": CFG_MARK in qml, "running": _running(r"quickshell -c island")}


def island_set(new):
    cur = _load(ISLAND_CFG, ISLAND_DEFAULTS)
    for k, v in (new or {}).items():
        if k not in ISLAND_DEFAULTS:
            continue
        if k in ("enabled", "showClock", "showBattery", "clock24", "hideFullscreen", "border"):
            cur[k] = bool(v)
        elif k == "topMargin":
            cur[k] = max(0, min(40, int(v)))
        elif k == "anim":
            if float(v) not in (0.0, 0.6, 1.0, 1.5):
                return False, "Bad animation speed"
            cur[k] = float(v)
        elif k == "hiddenPages":
            pages = sorted({int(x) for x in v if int(x) in (1, 2, 3, 4, 5)})
            cur[k] = pages
    _save(ISLAND_CFG, cur)
    return True, "Saved"


def island_patch():
    """Make an older island read island.json, then restart it. Safe to run twice."""
    if not ISLAND_QML.exists():
        return False, "The island is not installed"
    c, o = _run([sys.executable, str(APPDIR / "gs-island-patch.py"), str(ISLAND_QML)])
    if c != 0:
        return False, "This island version is not recognised, so it was left alone. " + o.strip()[-90:]
    return island_restart()


def island_restart():
    _run(["pkill", "-f", "quickshell -c island"]); time.sleep(0.6)
    log = open(HOME / ".island.log", "a")
    subprocess.Popen(["quickshell", "-c", "island"], env=_env(), stdout=log, stderr=log, start_new_session=True, stdin=subprocess.DEVNULL)
    time.sleep(1.2)
    return (True, "Island restarted") if _running(r"quickshell -c island") else (False, "The island did not start. See ~/.island.log")


# ───────────────────────── dock ─────────────────────────
DOCK_CSS_TEXT = """/* gargantua-settings-managed — Gargantua dock theme. Delete this line to keep your own edits. */
window {
    background: rgba(12, 11, 18, 0.72);
    border-radius: 22px;
    border: 1px solid rgba(245, 158, 11, 0.28);
}
#box { padding: 8px 10px; }
button, image { background: none; border-style: none; box-shadow: none; color: #f3f4f6; }
button { padding: 4px; margin: 0 3px; border-radius: 14px; }
button:hover { background-color: rgba(245, 158, 11, 0.18); }
#active { border-bottom: 3px solid #f59e0b; }
"""


def _desktop_apps():
    apps, seen = [], set()
    for d in ("/usr/share/applications", "/var/lib/flatpak/exports/share/applications",
              str(HOME / ".local/share/flatpak/exports/share/applications"), str(HOME / ".local/share/applications")):
        for f in sorted(glob.glob(d + "/*.desktop")):
            did = os.path.basename(f)[:-8]
            if did in seen:
                continue
            cp = configparser.ConfigParser(interpolation=None, strict=False)
            try:
                cp.read(f, encoding="utf-8")
                e = cp["Desktop Entry"]
            except Exception:
                continue
            if e.get("NoDisplay", "false").lower() == "true" or e.get("Type", "Application") != "Application":
                continue
            seen.add(did)
            apps.append({"id": did, "name": e.get("Name", did), "icon": e.get("Icon", "")})
    return sorted(apps, key=lambda a: a["name"].lower())


def pinned_list():
    try:
        ids = [l.strip() for l in PINNED.read_text().splitlines() if l.strip()]
    except OSError:
        ids = []
    names = {a["id"]: a for a in _desktop_apps()}
    return [{"id": i, "name": names.get(i, {}).get("name", i)} for i in ids]


def pinned_set(ids):
    ids = [i for i in ids if re.match(r"^[\w.\-]{1,120}$", i)]
    PINNED.parent.mkdir(parents=True, exist_ok=True)
    PINNED.write_text("\n".join(ids) + ("\n" if ids else ""))
    return True, "Saved"


def dock_info():
    return {"cfg": _load(DOCK_CFG, DOCK_DEFAULTS), "installed": shutil.which("nwg-dock-hyprland") is not None,
            "running": _running(r"nwg-dock-hyprland"), "pinned": pinned_list()}


def dock_stop():
    _run(["pkill", "-x", "nwg-dock-hyprland"]); time.sleep(0.3)


def dock_start():
    cfg = _load(DOCK_CFG, DOCK_DEFAULTS)
    if not shutil.which("nwg-dock-hyprland"):
        return False, "nwg-dock-hyprland is not installed. Run: bash gargantua-dock-install.sh"
    DOCK_CSS.parent.mkdir(parents=True, exist_ok=True)
    if not DOCK_CSS.exists() or MARK in DOCK_CSS.read_text():
        DOCK_CSS.write_text(DOCK_CSS_TEXT)
    elif not DOCK_CSS.with_name("style.css.before-settings").exists():
        shutil.copy2(DOCK_CSS, DOCK_CSS.with_name("style.css.before-settings"))
        DOCK_CSS.write_text(DOCK_CSS_TEXT)
    if not PINNED.exists():
        seed = [a for a in ("kitty", "firefox", "org.gnome.Nautilus", "gargantua-files", "gargantua-settings")
                if any(x["id"] == a for x in _desktop_apps())]
        if seed:
            pinned_set(seed)
    args = ["nwg-dock-hyprland", "-m", "-p", cfg["pos"], "-i", str(cfg["size"]), "-s", "style.css"]
    if cfg["pos"] == "bottom":
        args += ["-mb", str(cfg["margin"])]
    elif cfg["pos"] == "left":
        args += ["-ml", str(cfg["margin"])]
    else:
        args += ["-mr", str(cfg["margin"])]
    args += ["-d"] if cfg["autohide"] else ["-r"]
    if cfg["reserve"] and not cfg["autohide"]:
        args += ["-x"]
    if cfg["launcher"]:
        args += ["-c", str(HOME / ".local/bin/gargantua-launcher") + " toggle"]
    else:
        args += ["-nolauncher"]
    dock_stop()
    log = open(HOME / ".settings-dock.log", "a")
    subprocess.Popen(args, env=_env(), stdout=log, stderr=log, start_new_session=True, stdin=subprocess.DEVNULL)
    time.sleep(1.2)
    return (True, "Dock started") if _running(r"nwg-dock-hyprland") else (False, "The dock did not start. See ~/.settings-dock.log")


def dock_set(new):
    cur = _load(DOCK_CFG, DOCK_DEFAULTS)
    for k, v in (new or {}).items():
        if k not in DOCK_DEFAULTS:
            continue
        if k == "pos":
            if v not in ("bottom", "left", "right"):
                return False, "Bad position"
            cur[k] = v
        elif k == "size":
            cur[k] = max(24, min(96, int(v)))
        elif k == "margin":
            cur[k] = max(0, min(60, int(v)))
        else:
            cur[k] = bool(v)
    _save(DOCK_CFG, cur)
    if cur["enabled"]:
        return dock_start()
    dock_stop()
    return True, "Dock turned off"


# ───────────────────────── overview (hot corner) ─────────────────────────
def overview_info():
    return {"cfg": _load(OV_CFG, OV_DEFAULTS), "quickshell": shutil.which("quickshell") is not None,
            "installed": (OV_DIR / "shell.qml").exists(), "running": _running(r"quickshell -c overview")}


def overview_install():
    src = APPDIR / "overview" / "shell.qml"
    if not src.exists():
        return False, "The overview files are missing from the Settings install"
    OV_DIR.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, OV_DIR / "shell.qml")
    b = HOME / ".local/bin"; b.mkdir(parents=True, exist_ok=True)
    for n in ("gargantua-overview", "gargantua-overview-act"):
        shutil.copy2(APPDIR / "bin" / n, b / n); (b / n).chmod(0o755)
    return True, "Installed"


def overview_stop():
    _run(["pkill", "-f", "quickshell -c overview"]); time.sleep(0.3)


def overview_start():
    if not shutil.which("quickshell"):
        return False, "quickshell is not installed"
    ok, msg = overview_install()
    if not ok:
        return False, msg
    overview_stop()
    log = open(HOME / ".overview.log", "a")
    subprocess.Popen(["quickshell", "-c", "overview"], env=_env(), stdout=log, stderr=log,
                     start_new_session=True, stdin=subprocess.DEVNULL)
    time.sleep(1.5)
    return (True, "Overview started") if _running(r"quickshell -c overview") else (False, "The overview did not start. See ~/.overview.log")


def overview_set(new):
    cur = _load(OV_CFG, OV_DEFAULTS)
    for k, v in (new or {}).items():
        if k not in OV_DEFAULTS:
            continue
        if k == "corner":
            if v not in ("tl", "tr", "bl", "br"):
                return False, "Bad corner"
            cur[k] = v
        elif k == "delay":
            cur[k] = max(0, min(1000, int(v)))
        elif k == "count":
            cur[k] = max(1, min(10, int(v)))
        else:
            cur[k] = bool(v)
    _save(OV_CFG, cur)
    if cur["enabled"]:
        if _running(r"quickshell -c overview"):
            return True, "Saved"            # the overview re-reads its settings every 2 s
        return overview_start()
    overview_stop()
    return True, "Overview turned off"


def apps():
    return _desktop_apps()


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "overview-start":
        if _load(OV_CFG, OV_DEFAULTS)["enabled"] and not _running(r"quickshell -c overview"):
            print(*overview_start())
    if len(sys.argv) > 1 and sys.argv[1] == "dock-start":
        if _load(DOCK_CFG, DOCK_DEFAULTS)["enabled"] and not _running(r"nwg-dock-hyprland"):
            print(*dock_start())
