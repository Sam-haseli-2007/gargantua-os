"""Gargantua Settings — Input backend (stdlib only): keyboard layouts, key repeat, touchpad, pointer speed.
Live through `hyprctl keyword`, restored at login by `python3 ginput.py apply`."""
import os, sys, json, re, shutil, subprocess, pathlib, time

HOME = pathlib.Path(os.environ.get("HOME", "~")).expanduser()
CFG = HOME / ".config/gargantua/input.json"
LAYOUTS = [("us", "English (US)"), ("ir", "Persian"), ("gb", "English (UK)"), ("de", "German"), ("fr", "French"),
           ("es", "Spanish"), ("ru", "Russian"), ("ar", "Arabic"), ("tr", "Turkish"), ("it", "Italian"), ("pt", "Portuguese")]
SWITCH = [("grp:alt_shift_toggle", "Alt + Shift"), ("grp:win_space_toggle", "Super + Space"),
          ("grp:ctrl_shift_toggle", "Ctrl + Shift"), ("grp:caps_toggle", "Caps Lock")]
DEFAULTS = {"layouts": ["us"], "switch": "grp:alt_shift_toggle", "repeat_rate": 25, "repeat_delay": 600,
            "natural": True, "tap": True, "dwt": True, "sens": 0.0,
            "accel": "adaptive", "left_handed": False, "cursor_size": 24, "cursor_theme": "", "hide_typing": False}
CURSOR_DIRS = ["/usr/share/icons", "/usr/local/share/icons", "~/.icons", "~/.local/share/icons"]


def _run(cmd, timeout=5):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return p.returncode, p.stdout + (p.stderr if p.returncode else "")
    except Exception as e:
        return 127, str(e)


def have():
    return shutil.which("hyprctl") is not None


def _valid_layouts():
    ok = {c for c, _ in LAYOUTS}
    try:
        txt = open("/usr/share/X11/xkb/rules/base.lst").read()
        sect = txt.split("! layout", 1)[1].split("!", 1)[0]
        ok |= set(re.findall(r"^\s+([a-z]{2,3})\s", sect, re.M))
    except Exception:
        pass
    return ok


def _get(opt):
    c, o = _run(["hyprctl", "-j", "getoption", opt])
    if c != 0:
        return None
    try:
        d = json.loads(o)
    except ValueError:
        return None
    for k in ("int", "float", "str", "bool"):
        if k in d and (k != "str" or d[k] != "[[EMPTY]]"):
            return d[k]
    return None


def _set(opt, val):
    import ghypr
    return ghypr.kw(opt, val)[0]


KB_CFG = HOME / ".config/gargantua/kbosd.json"
KB_DIR = HOME / ".config/quickshell/kbosd"
KB_DEFAULTS = {"enabled": False, "pos": "bottom", "ms": 1400}
APPDIR = pathlib.Path(os.environ.get("GS_APPDIR", pathlib.Path(__file__).resolve().parent))


def _running(pat):
    return _run(["pgrep", "-f", pat])[0] == 0


def kbosd_info():
    d = dict(KB_DEFAULTS)
    try:
        d.update({k: v for k, v in json.loads(KB_CFG.read_text()).items() if k in KB_DEFAULTS})
    except Exception:
        pass
    return {"cfg": d, "quickshell": shutil.which("quickshell") is not None,
            "running": _running(r"quickshell -c kbosd") and _running(r"gkbosd\.py")}


def kbosd_stop():
    _run(["pkill", "-f", "quickshell -c kbosd"]); _run(["pkill", "-f", r"gkbosd\.py"]); time.sleep(0.3)


def _wl_env():
    env = dict(os.environ)
    rt = env.get("XDG_RUNTIME_DIR") or "/run/user/%d" % os.getuid()
    env["XDG_RUNTIME_DIR"] = rt
    if not env.get("WAYLAND_DISPLAY"):
        import glob
        socks = sorted(p for p in glob.glob(rt + "/wayland-*") if not p.endswith(".lock"))
        if socks:
            env["WAYLAND_DISPLAY"] = os.path.basename(socks[0])
    if not env.get("HYPRLAND_INSTANCE_SIGNATURE"):
        import glob
        sig = sorted(glob.glob(rt + "/hypr/*/"))
        if sig:
            env["HYPRLAND_INSTANCE_SIGNATURE"] = os.path.basename(sig[-1].rstrip("/"))
    return env


def kbosd_start():
    if not shutil.which("quickshell"):
        return False, "quickshell is not installed"
    src = APPDIR / "kbosd" / "shell.qml"
    if not src.exists():
        return False, "The popup files are missing from the Settings install"
    KB_DIR.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, KB_DIR / "shell.qml")
    kbosd_stop()
    logp = HOME / ".kbosd.log"
    logp.write_text("")                       # only the latest start is kept
    log = open(logp, "a")
    env = _wl_env()
    subprocess.Popen(["quickshell", "-c", "kbosd"], env=env, stdout=log, stderr=log, start_new_session=True, stdin=subprocess.DEVNULL)
    subprocess.Popen([sys.executable, str(APPDIR / "gkbosd.py")], env=env, stdout=log, stderr=log, start_new_session=True, stdin=subprocess.DEVNULL)
    time.sleep(2.5)
    q, d = _running(r"quickshell -c kbosd"), _running(r"gkbosd\.py")
    if q and d:
        return True, "Language popup is on"
    try:
        tail = [l.strip() for l in logp.read_text().splitlines() if l.strip()][-2:]
    except OSError:
        tail = []
    why = ("quickshell stopped" if not q else "the listener stopped") + (": " + " | ".join(tail) if tail else "")
    return False, ("The popup did not start (" + why + ")")[:300]


def kbosd_test():
    c = kbosd_info()["cfg"]
    if not _running(r"quickshell -c kbosd"):
        return False, "The popup is not running. Turn it on first"
    import importlib.util
    spec = importlib.util.spec_from_file_location("gkbosd", str(APPDIR / "gkbosd.py"))
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
    try:
        ok, out = m.push(["EN", "FA"], 0, 1, c["pos"], c["ms"])
    except Exception as e:
        return False, str(e)[:200]
    return ok, ("Sent" if ok else (out or "quickshell refused"))


def kbosd_set(new):
    cur = kbosd_info()["cfg"]
    for k, v in (new or {}).items():
        if k not in KB_DEFAULTS:
            continue
        if k == "pos":
            if v not in ("bottom", "center", "top"):
                return False, "Bad position"
            cur[k] = v
        elif k == "ms":
            cur[k] = max(500, min(5000, int(v)))
        else:
            cur[k] = bool(v)
    KB_CFG.parent.mkdir(parents=True, exist_ok=True)
    t = KB_CFG.with_suffix(".tmp"); t.write_text(json.dumps(cur, indent=1)); t.replace(KB_CFG)
    if cur["enabled"]:
        if kbosd_info()["running"]:
            return True, "Saved"          # the daemon re-reads the file at every language change
        return kbosd_start()
    kbosd_stop()
    return True, "Language popup is off"


def cursor_themes():
    out = set()
    for d in CURSOR_DIRS:
        base = pathlib.Path(d).expanduser()
        try:
            for p in base.iterdir():
                if (p / "cursors").is_dir():
                    out.add(p.name)
        except OSError:
            pass
    return sorted(out)


def _gsetting(key):
    if not shutil.which("gsettings"):
        return ""
    c, o = _run(["gsettings", "get", "org.gnome.desktop.interface", key])
    return o.strip().strip("'") if c == 0 else ""


def _current_cursor():
    d = load()
    theme = d.get("cursor_theme") or _gsetting("cursor-theme") or os.environ.get("XCURSOR_THEME", "")
    try:
        size = int(d.get("cursor_size") or _gsetting("cursor-size") or os.environ.get("XCURSOR_SIZE") or 24)
    except ValueError:
        size = 24
    return theme, max(16, min(64, size))


def apply_cursor(theme, size, hide):
    """Live cursor size/theme. Returns a list of warnings (empty = all fine)."""
    warn = []
    themes = cursor_themes()
    if not theme:
        theme = "default" if "default" in themes else (themes[0] if themes else "default")
    if themes and theme not in themes and theme != "default":
        return ["Unknown cursor theme"]
    c, o = _run(["hyprctl", "setcursor", theme, str(size)])
    if c != 0 or ("ok" not in o.lower() and o.strip()):
        warn.append("Hyprland did not accept the cursor change")
    if not _set("cursor:hide_on_key_press", int(bool(hide))):
        warn.append("Could not change 'hide cursor while typing'")
    if shutil.which("gsettings"):          # GTK apps read their own copy of these two
        _run(["gsettings", "set", "org.gnome.desktop.interface", "cursor-size", str(size)])
        if theme != "default":
            _run(["gsettings", "set", "org.gnome.desktop.interface", "cursor-theme", theme])
    return warn

def load():
    try:
        d = json.loads(CFG.read_text())
    except Exception:
        d = {}
    return d


def save(d):
    CFG.parent.mkdir(parents=True, exist_ok=True)
    t = CFG.with_suffix(".tmp"); t.write_text(json.dumps(d, indent=1)); t.replace(CFG)


def info():
    if not have():
        return {"ok": False, "error": "hyprctl was not found, so input settings cannot be changed here"}
    lay = _get("input:kb_layout")
    opts = _get("input:kb_options") or ""
    sw = next((o for o in opts.split(",") if o.startswith("grp:")), DEFAULTS["switch"])
    s = {
        "layouts": [x for x in (lay or "us").split(",") if x] or ["us"],
        "switch": sw,
        "repeat_rate": _get("input:repeat_rate") if _get("input:repeat_rate") is not None else DEFAULTS["repeat_rate"],
        "repeat_delay": _get("input:repeat_delay") if _get("input:repeat_delay") is not None else DEFAULTS["repeat_delay"],
        "natural": bool(_get("input:touchpad:natural_scroll")),
        "tap": bool(_get("input:touchpad:tap-to-click")),
        "dwt": bool(_get("input:touchpad:disable_while_typing")),
        "sens": float(_get("input:sensitivity") or 0.0),
        "accel": _get("input:accel_profile") if _get("input:accel_profile") in ("flat", "adaptive") else load().get("accel", "adaptive"),
        "left_handed": bool(_get("input:left_handed")),
        "hide_typing": bool(load().get("hide_typing", False)),
    }
    th, sz = _current_cursor()
    s["cursor_theme"], s["cursor_size"] = th, sz
    return {"ok": True, "error": "", "s": s, "cursorThemes": cursor_themes(),
            "layoutList": [{"code": c, "name": n} for c, n in LAYOUTS],
            "switchList": [{"code": c, "name": n} for c, n in SWITCH]}


def apply(s):
    """Validate and apply a full settings dict. Returns (ok, msg)."""
    lays = [str(x) for x in s.get("layouts", [])]
    if not (1 <= len(lays) <= 4) or len(set(lays)) != len(lays):
        return False, "Pick between one and four different layouts"
    valid = _valid_layouts()
    if any(x not in valid for x in lays):
        return False, "Unknown keyboard layout"
    sw = s.get("switch", DEFAULTS["switch"])
    if sw not in {c for c, _ in SWITCH}:
        return False, "Unknown switch shortcut"
    rate = max(5, min(60, int(s.get("repeat_rate", 25))))
    delay = max(150, min(1000, int(s.get("repeat_delay", 600))))
    sens = max(-1.0, min(1.0, round(float(s.get("sens", 0.0)), 2)))
    accel = s.get("accel", "adaptive")
    if accel not in ("flat", "adaptive"):
        return False, "Unknown pointer acceleration"
    csize = max(16, min(64, int(s.get("cursor_size", 24))))
    ctheme = str(s.get("cursor_theme", "") or "")
    if ctheme and cursor_themes() and ctheme not in cursor_themes():
        return False, "Unknown cursor theme"
    # keep unrelated kb_options (like ctrl:nocaps), replace only our group-toggle one
    cur = [o for o in (_get("input:kb_options") or "").split(",") if o and not o.startswith("grp:")]
    opts = ",".join(cur + ([sw] if len(lays) > 1 else []))
    steps = [("input:kb_layout", ",".join(lays)), ("input:kb_options", opts),
             ("input:repeat_rate", rate), ("input:repeat_delay", delay),
             ("input:touchpad:natural_scroll", int(bool(s.get("natural")))),
             ("input:touchpad:tap-to-click", int(bool(s.get("tap")))),
             ("input:touchpad:disable_while_typing", int(bool(s.get("dwt")))),
             ("input:sensitivity", sens),
             ("input:accel_profile", accel), ("input:left_handed", int(bool(s.get("left_handed"))))]
    bad = [k for k, v in steps if not _set(k, v)]
    if bad:
        return False, "Hyprland refused: " + ", ".join(b.split(":")[-1] for b in bad)
    warn = apply_cursor(ctheme, csize, bool(s.get("hide_typing")))
    save({"accel": accel, "left_handed": bool(s.get("left_handed")), "cursor_size": csize, "cursor_theme": ctheme,
          "hide_typing": bool(s.get("hide_typing")), "layouts": lays, "switch": sw, "repeat_rate": rate, "repeat_delay": delay, "natural": bool(s.get("natural")),
          "tap": bool(s.get("tap")), "dwt": bool(s.get("dwt")), "sens": sens, "kb_extra": cur})
    return True, "Input settings saved" + ((" (" + "; ".join(warn) + ")") if warn else "")


def apply_saved():
    d = load()
    if not d:
        return []
    ok, msg = apply(d)
    return [("input", ok, msg)]


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "kbosd-start":
        if kbosd_info()["cfg"]["enabled"] and not kbosd_info()["running"]:
            print(*kbosd_start())
    if len(sys.argv) > 1 and sys.argv[1] == "apply":
        for l in apply_saved():
            print(*l)
