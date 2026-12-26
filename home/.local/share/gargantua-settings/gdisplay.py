"""Gargantua Settings — Display & Sound backend (stdlib only).
Monitors: hyprctl.  Brightness: brightnessctl.  Night light: hyprsunset.  Audio: pactl (PipeWire/Pulse).
Script use at login:  python3 gdisplay.py apply
"""
import os, sys, json, re, shutil, subprocess, time, pathlib

HOME = pathlib.Path(os.environ.get("HOME", "~")).expanduser()
CFG = HOME / ".config/gargantua/display.json"
SCALES = [1.0, 1.25, 1.5, 1.75, 2.0]


def _run(cmd, timeout=6, inp=None):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, input=inp)
        return p.returncode, (p.stdout if p.returncode == 0 else p.stdout + p.stderr)
    except Exception as e:
        return 127, str(e)


def have(n):
    return shutil.which(n) is not None


def load():
    try:
        d = json.loads(CFG.read_text())
    except Exception:
        d = {}
    d.setdefault("monitors", {})
    d.setdefault("night", {"on": False, "temp": 4000})
    return d


def save(d):
    CFG.parent.mkdir(parents=True, exist_ok=True)
    t = CFG.with_suffix(".tmp"); t.write_text(json.dumps(d, indent=1)); t.replace(CFG)


# ───────────────────────── monitors ─────────────────────────
def _parse_mode(s):
    m = re.match(r"^(\d+)x(\d+)@([\d.]+)Hz$", s.strip())
    return (int(m.group(1)), int(m.group(2)), round(float(m.group(3)), 2)) if m else None


def monitors():
    if not have("hyprctl"):
        return []
    c, o = _run(["hyprctl", "-j", "monitors"])
    if c != 0:
        return []
    try:
        data = json.loads(o)
    except ValueError:
        return []
    out = []
    for m in data:
        modes = {}
        for s in m.get("availableModes", []):
            p = _parse_mode(s)
            if p:
                modes.setdefault("%dx%d" % (p[0], p[1]), set()).add(p[2])
        res = sorted(modes, key=lambda r: tuple(int(x) for x in r.split("x")), reverse=True)
        out.append({
            "name": m["name"], "desc": m.get("description") or m["name"],
            "res": "%dx%d" % (m["width"], m["height"]), "rate": round(float(m.get("refreshRate", 60)), 2),
            "scale": round(float(m.get("scale", 1)), 2), "x": m.get("x", 0), "y": m.get("y", 0),
            "resolutions": res, "rates": {r: sorted(modes[r], reverse=True) for r in res},
            "dpms": m.get("dpmsStatus", True),
        })
    return out


def _mon_arg(name, res, rate, x, y, scale):
    return "%s,%s@%s,%dx%d,%s" % (name, res, ("%g" % rate), int(x), int(y), ("%g" % scale))


def apply_monitor(name, res, rate, scale, save_it=False):
    """Apply live. Returns (ok, msg). Caller shows a keep/revert prompt; save_it persists."""
    cur = next((m for m in monitors() if m["name"] == name), None)
    if not cur:
        return False, "Display not found"
    if res not in cur["resolutions"]:
        return False, "That resolution is not supported"
    if not any(abs(r - rate) < 0.02 for r in cur["rates"][res]):
        rate = cur["rates"][res][0]
    else:
        rate = next(r for r in cur["rates"][res] if abs(r - rate) < 0.02)
    if scale not in SCALES:
        return False, "Unsupported scale"
    import ghypr
    okm, o = ghypr.monitor(name, res, rate, cur["x"], cur["y"], scale)
    if not okm:
        return False, "Hyprland refused: " + o.strip()[-100:]
    if save_it:
        d = load(); d["monitors"][name] = {"res": res, "rate": rate, "scale": scale}; save(d)
    return True, "Display updated"


def keep_monitor(name, res, rate, scale):
    d = load(); d["monitors"][name] = {"res": res, "rate": rate, "scale": scale}; save(d)
    return True, "Display settings saved"


def revert_monitor(prev):
    return apply_monitor(prev["name"], prev["res"], prev["rate"], prev["scale"])


# ───────────────────────── brightness ─────────────────────────
def brightness():
    if not have("brightnessctl"):
        return None
    c, o = _run(["brightnessctl", "-m"])
    if c != 0:
        return None
    m = re.search(r",(\d+)%", o)
    return int(m.group(1)) if m else None


def set_brightness(pct):
    pct = max(5, min(100, int(pct)))
    c, o = _run(["brightnessctl", "set", "%d%%" % pct])
    return c == 0, "" if c == 0 else o.strip()[-100:]


# ───────────────────────── night light ─────────────────────────
def night_running():
    return _run(["pgrep", "-x", "hyprsunset"])[0] == 0


def night_set(on, temp=None):
    d = load()
    temp = int(temp or d["night"].get("temp", 4000))
    if not (2000 <= temp <= 6500):
        return False, "Temperature out of range"
    if on and not have("hyprsunset"):
        return False, "hyprsunset is not installed: sudo apt install hyprsunset"
    _run(["pkill", "-x", "hyprsunset"])
    if on:
        subprocess.Popen(["hyprsunset", "-t", str(temp)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True, stdin=subprocess.DEVNULL)
        time.sleep(0.5)
        if not night_running():
            return False, "hyprsunset did not start"
    d["night"] = {"on": bool(on), "temp": temp}
    save(d)
    return True, "Night light on" if on else "Night light off"


# ───────────────────────── sound (pactl) ─────────────────────────
def _pa_json(kind):
    c, o = _run(["pactl", "-f", "json", "list", kind])
    if c != 0:
        return None
    try:
        return json.loads(o)
    except ValueError:
        return None


def _vol(dev):
    vs = [v.get("value_percent", "0%") for v in (dev.get("volume") or {}).values()]
    nums = [int(re.sub(r"\D", "", v) or 0) for v in vs]
    return max(nums) if nums else 0


def audio():
    if not have("pactl"):
        return {"ok": False, "error": "pactl missing", "sinks": [], "sources": []}
    out = {"ok": True, "error": ""}
    for kind, key, dkey in (("sinks", "sinks", "get-default-sink"), ("sources", "sources", "get-default-source")):
        lst = _pa_json(kind)
        if lst is None:
            return {"ok": False, "error": "Could not talk to the sound server", "sinks": [], "sources": []}
        c, dflt = _run(["pactl", dkey]); dflt = dflt.strip()
        devs = [{"name": d["name"], "desc": d.get("description") or d["name"], "vol": _vol(d), "mute": bool(d.get("mute"))}
                for d in lst if not (kind == "sources" and d["name"].endswith(".monitor"))]
        out[key] = devs
        out["default_" + key[:-1]] = dflt
    return out


def _name_ok(n):
    return bool(re.match(r"^[\w.:\-+]{1,200}$", n or ""))


def audio_set(kind, what, value):
    """kind: sink|source ; what: default|volume|mute ; value: device name / percent / bool. Uses default device."""
    if kind not in ("sink", "source"):
        return False, "Bad request"
    if what == "default":
        if not _name_ok(value):
            return False, "Bad device"
        c, o = _run(["pactl", "set-default-" + kind, value])
        return c == 0, "Default %s changed" % ("speaker" if kind == "sink" else "microphone") if c == 0 else o.strip()[-100:]
    target = "@DEFAULT_%s@" % kind.upper()
    if what == "volume":
        v = max(0, min(100, int(value)))
        c, o = _run(["pactl", "set-%s-volume" % kind, target, "%d%%" % v])
    elif what == "mute":
        c, o = _run(["pactl", "set-%s-mute" % kind, target, "1" if value else "0"])
    else:
        return False, "Bad request"
    return c == 0, "" if c == 0 else o.strip()[-100:]


def info():
    return {"monitors": monitors(), "brightness": brightness(), "saved": load(),
            "night": {"installed": have("hyprsunset"), "running": night_running() if have("pgrep") else False,
                      "temp": load()["night"].get("temp", 4000)},
            "audio": audio(), "hyprland": have("hyprctl")}


def apply_saved():
    d = load()
    log = []
    cur = {m["name"]: m for m in monitors()}
    for name, s in d["monitors"].items():
        if name in cur:
            log.append((name,) + apply_monitor(name, s["res"], s["rate"], s["scale"]))
    if d["night"].get("on") and have("hyprsunset") and not night_running():
        log.append(("night",) + night_set(True, d["night"].get("temp")))
    return log


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "apply":
        for l in apply_saved():
            print(*l)
