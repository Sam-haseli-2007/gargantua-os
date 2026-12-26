#!/usr/bin/env python3
"""Window animations (Hyprland) and the smooth cursor trail in the Kitty terminal. stdlib only.
Config: ~/.config/gargantua/anim.json  {style: off|smooth|bouncy|snappy, trail: bool}"""
import os, sys, json, shutil, subprocess, pathlib

HOME = pathlib.Path(os.environ.get("HOME", "~")).expanduser()
CFG = HOME / ".config/gargantua/anim.json"
KITTY = HOME / ".config/kitty/kitty.conf"
BEGIN, END = "# >>> gargantua-settings cursor trail >>>", "# <<< gargantua-settings cursor trail <<<"
DEFAULTS = {"style": "off", "trail": False}
# bezier (x0,y0,x1,y1) and speed (units of 100 ms) per style
STYLES = {
    "smooth": ("gSmooth", (0.16, 1.0, 0.3, 1.0), 5, "popin 82%"),
    "bouncy": ("gBounce", (0.34, 1.56, 0.64, 1.0), 6, "popin 60%"),
    "snappy": ("gSnap", (0.2, 0.9, 0.25, 1.0), 3, "popin 90%"),
}


def _run(cmd):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=6)
        return p.returncode, (p.stdout + p.stderr)
    except Exception as e:
        return 1, str(e)


import ghypr
LAST_ERR = []


def _note(r):
    ok, o = r
    if not ok and not LAST_ERR:
        LAST_ERR.append(o.strip()[:140] or "no answer")
    return ok


def load():
    d = dict(DEFAULTS)
    try:
        d.update({k: v for k, v in json.loads(CFG.read_text()).items() if k in DEFAULTS})
    except Exception:
        pass
    return d


def info():
    return {"cfg": load(), "kitty": shutil.which("kitty") is not None, "hyprctl": shutil.which("hyprctl") is not None}


def apply_style(style):
    if style == "off":
        return _note(ghypr.kw("animations:enabled", 0))
    name, b, speed, pop = STYLES[style]
    ok = _note(ghypr.kw("animations:enabled", 1))
    ok &= _note(ghypr.curve(name, b))
    ok &= _note(ghypr.animation("windowsIn", speed, name, pop))
    ok &= _note(ghypr.animation("windowsOut", max(2, speed - 1), name, pop))
    ok &= _note(ghypr.animation("windowsMove", speed, name))
    ok &= _note(ghypr.animation("fade", max(3, speed - 1), name))
    ok &= _note(ghypr.animation("workspaces", speed, name, "slide"))
    return ok


def write_trail(on):
    """Edit only our marked block in kitty.conf, then ask running kitty windows to reload (SIGUSR1)."""
    KITTY.parent.mkdir(parents=True, exist_ok=True)
    txt = KITTY.read_text() if KITTY.exists() else ""
    if BEGIN in txt and END in txt:
        a, b = txt.index(BEGIN), txt.index(END) + len(END)
        txt = (txt[:a].rstrip("\n") + "\n" + txt[b:].lstrip("\n")).strip("\n") + "\n" if txt[:a].strip() or txt[b:].strip() else ""
    if on:
        if KITTY.exists() and not KITTY.with_name("kitty.conf.before-settings").exists():
            shutil.copy2(KITTY, KITTY.with_name("kitty.conf.before-settings"))
        block = "%s\ncursor_trail 160\ncursor_trail_decay 0.1 0.4\ncursor_trail_start_threshold 2\n%s\n" % (BEGIN, END)
        txt = (txt.rstrip("\n") + "\n\n" if txt.strip() else "") + block
    KITTY.write_text(txt)
    _run(["pkill", "-USR1", "-x", "kitty"])


def apply(new=None):
    del LAST_ERR[:]
    cur = load()
    for k, v in (new or {}).items():
        if k == "style":
            if v != "off" and v not in STYLES:
                return False, "Unknown animation style"
            cur[k] = v
        elif k == "trail":
            cur[k] = bool(v)
    msgs = []
    if not apply_style(cur["style"]):
        msgs.append("Hyprland refused: " + (LAST_ERR[0] if LAST_ERR else "an animation setting"))
    if new is None or "trail" in new:
        if cur["trail"] and not shutil.which("kitty"):
            msgs.append("kitty is not installed")
        else:
            write_trail(cur["trail"])
    CFG.parent.mkdir(parents=True, exist_ok=True)
    t = CFG.with_suffix(".tmp"); t.write_text(json.dumps(cur, indent=1)); t.replace(CFG)
    return (not msgs), ("Saved" if not msgs else "; ".join(msgs))


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "apply":
        d = load(); apply_style(d["style"])       # at login; kitty.conf is already in place
