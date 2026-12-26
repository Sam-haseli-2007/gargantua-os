"""Change Hyprland settings while it runs. Old Hyprland: `hyprctl keyword`. New (Lua config): `hyprctl eval '<lua>'`.
We try the old way once; if Hyprland answers "unknown request" we use Lua from then on."""
import re, subprocess

BOOLS = {"natural_scroll", "tap-to-click", "disable_while_typing", "left_handed", "hide_on_key_press", "enabled"}
_mode = None          # None = unknown, "keyword" or "eval"


def run(cmd):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=6)
        return p.returncode, (p.stdout + p.stderr)
    except Exception as e:
        return 1, str(e)


def _good(c, o):
    return c == 0 and not re.search(r"error|unknown|invalid|fail|not found", o, re.I)


def lua_str(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'


def lua_val(key, val):
    last = key.split(":")[-1]
    if last in BOOLS:
        return "true" if str(val).lower() in ("1", "true", "yes", "on") else "false"
    if isinstance(val, bool):
        return "true" if val else "false"
    if isinstance(val, (int, float)):
        return repr(val)
    try:
        float(str(val)); return str(val)
    except ValueError:
        return lua_str(val)


def lua_config(key, val):
    parts = key.split(":")
    inner = "[%s] = %s" % (lua_str(parts[-1]), lua_val(key, val))
    for p in reversed(parts[:-1]):
        inner = "[%s] = { %s }" % (lua_str(p), inner)
    return "hl.config({ %s })" % inner


def ev(lua):
    global _mode
    c, o = run(["hyprctl", "eval", lua])
    return _good(c, o), o


def _try_keyword(*args):
    """Returns (done, ok, output); done=False means this Hyprland has no `keyword`."""
    global _mode
    if _mode == "eval":
        return False, False, ""
    c, o = run(["hyprctl", "keyword"] + [str(a) for a in args])
    if re.search(r"unknown request", o, re.I):
        _mode = "eval"
        return False, False, o
    _mode = "keyword"
    return True, (c == 0 and ("ok" in o.lower() or not o.strip())), o


def kw(opt, val):
    done, ok, o = _try_keyword(opt, val)
    if done:
        return ok, o
    return ev(lua_config(opt, val))


def monitor(name, res, rate, x, y, scale):
    done, ok, o = _try_keyword("monitor", "%s,%s@%s,%dx%d,%s" % (name, res, "%g" % rate, int(x), int(y), "%g" % scale))
    if done:
        return ok, o
    return ev('hl.monitor({ output = %s, mode = %s, position = "%dx%d", scale = %g })' % (
        lua_str(name), lua_str("%s@%g" % (res, rate)), int(x), int(y), scale))


def curve(name, b):
    done, ok, o = _try_keyword("bezier", "%s,%s" % (name, ",".join(str(x) for x in b)))
    if done:
        return ok, o
    return ev('hl.curve(%s, { type = "bezier", points = { {%s, %s}, {%s, %s} } })' % (lua_str(name), *b))


def animation(leaf, speed, bez, style=""):
    done, ok, o = _try_keyword("animation", "%s,1,%d,%s%s" % (leaf, speed, bez, ("," + style) if style else ""))
    if done:
        return ok, o
    return ev('hl.animation({ leaf = %s, enabled = true, speed = %d, bezier = %s%s })' % (
        lua_str(leaf), speed, lua_str(bez), (", style = " + lua_str(style)) if style else ""))
