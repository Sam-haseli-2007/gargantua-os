#!/usr/bin/env python3
"""Gargantua Settings — backend (PySide6). UI lives in main.qml."""
import os, sys, json, shutil, subprocess, threading, time, datetime, re, pathlib, glob
import ganim, gperf, gusers, gappear, gdisplay, gnet, ginput, gshell
from PySide6.QtCore import QObject, Slot, Signal, QUrl, QTimer
from PySide6.QtQml import QJSValue
from PySide6.QtGui import QGuiApplication
from PySide6.QtQml import QQmlApplicationEngine

HOME = pathlib.Path(os.path.expanduser("~"))
HERE = pathlib.Path(__file__).resolve().parent
APPDIR = pathlib.Path(os.environ.get("GS_APPDIR", str(HERE)))
BINDIR = APPDIR / "bin"
CFG = HOME / ".config/gargantua/settings.json"
HYPRIDLE = HOME / ".config/hypr/hypridle.conf"
UNITDIR = HOME / ".config/systemd/user"
HELPER = os.environ.get("GS_HELPER", "/usr/local/lib/gargantua/gs-helper")
ETC = pathlib.Path(os.environ.get("GS_ETC", "/etc"))
MARK = "# gargantua-settings-managed"
UNIT_PREFIX = "gargantua-sched-"
DAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

IDLE_DEFAULT = {
    "battery": {"dim": 60, "lock": 120, "off": 180, "suspend": 600},
    "ac": {"dim": 300, "lock": 600, "off": 900, "suspend": 1800},
}
LOGIND_DEFAULT = {"HandleLidSwitch": "suspend", "HandleLidSwitchExternalPower": "suspend",
                  "HandleLidSwitchDocked": "ignore", "HandlePowerKey": "poweroff"}


def plain(v):
    """QML objects arrive as QJSValue; turn them into plain python."""
    return v.toVariant() if isinstance(v, QJSValue) else v


AGENT_PAT = r"^(/[^ ]*/)?(hyprpolkitagent|polkit-gnome-authentication-agent-1|polkit-kde-authentication-agent-1|lxqt-policykit-agent|lxpolkit|polkit-mate-authentication-agent-1)( |$)"
AGENTS = ["/usr/libexec/hyprpolkitagent", "/usr/lib/hyprpolkitagent/hyprpolkitagent",
          "/usr/lib/policykit-1-gnome/polkit-gnome-authentication-agent-1", "/usr/libexec/polkit-gnome-authentication-agent-1",
          "/usr/lib/x86_64-linux-gnu/libexec/polkit-kde-authentication-agent-1"]


def wl_env():
    """Make sure child programs can find the Wayland session even if we were started without the variables."""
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


def agent_running():
    return subprocess.run(["pgrep", "-f", AGENT_PAT], capture_output=True).returncode == 0


def ensure_agent():
    """Admin prompts (pkexec) need a polkit agent. Start one if none is running."""
    if agent_running():
        return True
    for a in AGENTS:
        if os.access(a, os.X_OK):
            subprocess.Popen([a], env=wl_env(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
            for _ in range(10):
                time.sleep(0.3)
                if agent_running():
                    return True
    return agent_running()


def run(cmd, timeout=15, inp=None):
    try:
        pk = cmd and cmd[0] == "pkexec"
        if pk and not ensure_agent():
            return 1, "No polkit agent is running, so the password prompt cannot appear. Install one: sudo apt install hyprpolkitagent"
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, input=inp, env=wl_env() if pk else None)
        out = (p.stdout + p.stderr).strip()
        if pk and p.returncode in (126, 127) and "No authentication agent" in out:
            return 1, "The password prompt could not appear (no polkit agent found). Run: setsid -f /usr/libexec/hyprpolkitagent"
        return p.returncode, out
    except Exception as e:
        return 127, str(e)


def read_text(p, default=""):
    try:
        return pathlib.Path(p).read_text().strip()
    except Exception:
        return default


def caps():
    return {k: shutil.which(k) is not None for k in ("hypridle", "hyprlock", "brightnessctl", "notify-send", "pkexec", "systemctl")}


# ───────────────────────── idle (hypridle) ─────────────────────────
def build_idle_conf(cfg, c):
    ac, dpms = str(BINDIR / "gs-ac"), str(BINDIR / "gs-dpms")
    L = [MARK, "# Edited by Gargantua Settings; manual changes here will be overwritten.", "", "general {"]
    if c["hyprlock"]:
        L += ["    lock_cmd = pidof hyprlock || hyprlock", "    before_sleep_cmd = loginctl lock-session"]
    L += ["    after_sleep_cmd = %s on" % dpms, "}", ""]
    acts = {
        "dim": ("brightnessctl -s set 10%", "brightnessctl -r", c["brightnessctl"]),
        "lock": ("loginctl lock-session", None, c["hyprlock"]),
        "off": ("%s off" % dpms, "%s on" % dpms, True),
        "suspend": ("systemctl suspend", None, True),
    }
    for name in ("dim", "lock", "off", "suspend"):
        cmd, resume, ok = acts[name]
        if not ok:
            continue
        b = int(cfg["battery"].get(name, 0)); a = int(cfg["ac"].get(name, 0))

        def block(t, guard):
            s = ["listener {", "    timeout = %d" % t, "    on-timeout = %s%s" % (guard, cmd)]
            if resume:
                s.append("    on-resume = %s" % resume)
            s += ["}", ""]
            return s
        if b and a and b == a:
            L += block(b, "")
        else:
            if b: L += block(b, "%s || " % ac)
            if a: L += block(a, "%s && " % ac)
    return "\n".join(L)


def sanitize_idle(cfg):
    out = {}
    for src in ("battery", "ac"):
        out[src] = {}
        for k in ("dim", "lock", "off", "suspend"):
            try:
                v = int(cfg.get(src, {}).get(k, 0))
            except Exception:
                v = 0
            out[src][k] = max(0, min(v, 86400))
    return out


# ───────────────────────── schedules ─────────────────────────
def next_run(e, now=None):
    now = now or datetime.datetime.now()
    if e["kind"] == "once":
        t = datetime.datetime.fromtimestamp(e["at"])
        return t if t > now else None
    h, m = map(int, e["time"].split(":"))
    days = {"daily": range(7), "weekdays": range(5)}.get(e["kind"], e.get("days", []))
    best = None
    for add in range(8):
        d = (now + datetime.timedelta(days=add)).replace(hour=h, minute=m, second=0, microsecond=0)
        if d > now and d.weekday() in days:
            best = d; break
    return best


def oncalendar(e):
    if e["kind"] == "once":
        return datetime.datetime.fromtimestamp(e["at"]).strftime("%Y-%m-%d %H:%M:%S")
    days = {"daily": None, "weekdays": DAYS[:5]}.get(e["kind"], [DAYS[i] for i in sorted(e.get("days", []))])
    pre = (",".join(days) + " ") if days else ""
    return "%s*-*-* %s:00" % (pre, e["time"])


def unit_texts(e):
    name = UNIT_PREFIX + e["id"]
    warn = 60 if e.get("warn", True) and e["action"] in ("poweroff", "reboot") else 0
    svc = "[Unit]\nDescription=Gargantua scheduled %s\n\n[Service]\nType=oneshot\nExecStart=%s %s %d\n" % (e["action"], BINDIR / "gs-sched", e["action"], warn)
    tim = "[Unit]\nDescription=Gargantua schedule %s\n\n[Timer]\nOnCalendar=%s\nAccuracySec=1s\nUnit=%s.service\n\n[Install]\nWantedBy=timers.target\n" % (e["id"], oncalendar(e), name)
    return name, svc, tim


class Backend(QObject):
    taskDone = Signal(str, bool, str)

    def __init__(self):
        super().__init__()
        self._cfg = {}
        try:
            self._cfg = json.loads(CFG.read_text())
        except Exception:
            pass
        self._save_t = QTimer(self); self._save_t.setSingleShot(True); self._save_t.setInterval(300)
        self._save_t.timeout.connect(self._flush)

    # ---- settings store
    def _flush(self):
        CFG.parent.mkdir(parents=True, exist_ok=True)
        CFG.write_text(json.dumps(self._cfg, indent=1))

    @Slot(str, result="QVariant")
    def setting(self, k):
        return self._cfg.get(k)

    @Slot(str, "QVariant")
    def setSetting(self, k, v):
        self._cfg[k] = plain(v); self._save_t.start()

    def _threaded(self, name, fn):
        def w():
            try:
                ok, msg = fn()
            except Exception as e:
                ok, msg = False, str(e)
            self.taskDone.emit(name, ok, msg)
        threading.Thread(target=w, daemon=True).start()

    # ---- overview
    @Slot(result="QVariant")
    def overview(self):
        o = {}
        o["host"] = read_text("/etc/hostname") or os.uname().nodename
        osr = {}
        for l in read_text("/etc/os-release").splitlines():
            if "=" in l:
                a, b = l.split("=", 1); osr[a] = b.strip('"')
        o["os"] = osr.get("PRETTY_NAME", "Linux")
        o["kernel"] = os.uname().release
        cpu = ""
        for l in read_text("/proc/cpuinfo").splitlines():
            if l.startswith("model name"):
                cpu = l.split(":", 1)[1].strip(); break
        o["cpu"] = re.sub(r"\s+", " ", cpu)
        o["threads"] = os.cpu_count() or 0
        mem = {}
        for l in read_text("/proc/meminfo").splitlines():
            p = l.split()
            if len(p) >= 2: mem[p[0].rstrip(":")] = int(p[1]) * 1024
        o["ramTotal"] = mem.get("MemTotal", 0); o["ramUsed"] = mem.get("MemTotal", 0) - mem.get("MemAvailable", 0)
        o["swapTotal"] = mem.get("SwapTotal", 0); o["swapUsed"] = mem.get("SwapTotal", 0) - mem.get("SwapFree", 0)
        du = shutil.disk_usage("/")
        o["diskTotal"] = du.total; o["diskUsed"] = du.used
        try:
            o["uptime"] = int(float(read_text("/proc/uptime", "0").split()[0]))
        except Exception:
            o["uptime"] = 0
        bat = glob.glob("/sys/class/power_supply/BAT*")
        if bat:
            o["battery"] = int(read_text(bat[0] + "/capacity", "0") or 0)
            o["batteryState"] = read_text(bat[0] + "/status", "")
        else:
            o["battery"] = -1; o["batteryState"] = ""
        o["session"] = os.environ.get("XDG_SESSION_TYPE", "") or ("wayland" if os.environ.get("WAYLAND_DISPLAY") else "")
        o["hyprland"] = bool(os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"))
        return o

    @Slot(result="QVariant")
    def capabilities(self):
        return caps()

    # ---- idle timers
    @Slot(result="QVariant")
    def idleConfig(self):
        cfg = sanitize_idle(self._cfg.get("idle") or IDLE_DEFAULT)
        txt = read_text(HYPRIDLE)
        return {"cfg": cfg, "managed": MARK in txt, "foreign": bool(txt) and MARK not in txt,
                "running": run(["pidof", "hypridle"])[0] == 0, "caps": caps()}

    @Slot("QVariant")
    def applyIdle(self, cfg):
        cfg = sanitize_idle(plain(cfg))
        self._cfg["idle"] = cfg; self._flush()
        c = caps()

        def job():
            HYPRIDLE.parent.mkdir(parents=True, exist_ok=True)
            if HYPRIDLE.exists() and MARK not in read_text(HYPRIDLE):
                bk = HYPRIDLE.with_name("hypridle.conf.before-settings")
                if not bk.exists():
                    shutil.copy(HYPRIDLE, bk)
            HYPRIDLE.write_text(build_idle_conf(cfg, c) + "\n")
            if not c["hypridle"]:
                return True, "Saved. Install hypridle to activate it: sudo apt install hypridle"
            run(["pkill", "-x", "hypridle"]); time.sleep(0.3)
            log = open(str(HOME / ".settings-hypridle.log"), "a")
            subprocess.Popen(["hypridle"], start_new_session=True, stdout=log, stderr=log, stdin=subprocess.DEVNULL)
            time.sleep(0.5)
            ok = run(["pidof", "hypridle"])[0] == 0
            return ok, "Sleep timers applied" if ok else "hypridle failed to start (see ~/.settings-hypridle.log)"
        self._threaded("idle", job)

    # ---- lid / power key (logind)
    def _logind_effective(self):
        vals = dict(LOGIND_DEFAULT)
        files = [ETC / "systemd/logind.conf"] + sorted(glob.glob(str(ETC / "systemd/logind.conf.d/*.conf")))
        for f in files:
            for l in read_text(f).splitlines():
                l = l.strip()
                if "=" in l and not l.startswith("#"):
                    k, v = [x.strip() for x in l.split("=", 1)]
                    if k in vals:
                        vals[k] = v
        return vals

    @Slot(result="QVariant")
    def systemPower(self):
        return self._logind_effective()

    @Slot("QVariant")
    def applySystemPower(self, cfg):
        data = {k: v for k, v in dict(plain(cfg)).items()}

        def job():
            code, out = run(["pkexec", HELPER, "logind"], timeout=120, inp=json.dumps(data))
            return code == 0, "Lid & power button saved" if code == 0 else ("Cancelled" if code in (126, 127) else out[-200:] or "Failed")
        self._threaded("power", job)

    # ---- wake
    @Slot(result="QVariant")
    def wakeInfo(self):
        t = read_text(ETC / "systemd/system/gargantua-wake.timer")
        m = re.search(r"OnCalendar=\*-\*-\* (\d\d:\d\d)", t)
        return {"enabled": bool(m), "time": m.group(1) if m else (self._cfg.get("wakeTime") or "07:00")}

    @Slot(bool, str)
    def setWake(self, on, t):
        self._cfg["wakeTime"] = t; self._flush()

        def job():
            cmd = ["pkexec", HELPER, "wake-set", t] if on else ["pkexec", HELPER, "wake-clear"]
            code, out = run(cmd, timeout=120)
            return code == 0, ("Wake-up set for %s every day" % t if on else "Wake-up disabled") if code == 0 else ("Cancelled" if code in (126, 127) else out[-200:] or "Failed")
        self._threaded("wake", job)

    # ---- performance
    def _perf_init(self):
        if not hasattr(self, "_cpu"):
            self._cpu = gperf.Cpu(); self._procs = gperf.Procs()

    @Slot(str, result="QVariant")
    def perf(self, sort):
        self._perf_init()
        la = read_text("/proc/loadavg", "0 0 0").split()[:3]
        return {"mem": gperf.meminfo(), "cpu": round(self._cpu.usage(), 1), "temp": gperf.temperature(), "gov": gperf.governor(),
                "load": la, "procs": self._procs.sample("cpu" if sort == "cpu" else "mem")}

    @Slot(result="QVariant")
    def perfSettings(self):
        return {"zram": gperf.zram_info(), "oom": gperf.earlyoom_info(), "swappiness": gperf.swappiness(), "profile": gperf.power_profile()}

    @Slot("QVariant", bool, result="QVariant")
    def killProcs(self, pids, force):
        ok, msg = gperf.kill_group([int(x) for x in plain(pids)], force)
        return {"ok": ok, "msg": msg}

    @Slot(str, result="QVariant")
    def setPowerProfile(self, p):
        ok, msg = gperf.set_power_profile(p)
        return {"ok": ok, "msg": msg}

    @Slot(str, str)
    def adminCmd(self, name, arg):
        """whitelisted admin actions through the polkit helper"""
        table = {"earlyoom": (["service-set", "earlyoom"], ("on", "off")), "zramswap": (["service-set", "zramswap"], ("on", "off")),
                 "swappiness": (["swappiness"], None), "zram-set": (["zram-set"], None), "install-earlyoom": (["apt-install", "earlyoom"], None),
                 "install-zram": (["apt-install", "zram-tools"], None)}
        if name not in table:
            self.taskDone.emit("perf", False, "unknown action"); return
        base, allowed = table[name]
        args = base + ([arg] if arg else [])
        if allowed and arg not in allowed:
            self.taskDone.emit("perf", False, "invalid"); return

        def job():
            code, out = run(["pkexec", HELPER] + args, timeout=600)
            return code == 0, ("Done" if code == 0 else ("Cancelled" if code in (126, 127) else (out.strip().splitlines() or ["Failed"])[-1][:200]))
        self._threaded("perf", job)

    # ---- island & dock
    @Slot(result="QVariant")
    def shellInfo(self):
        return {"island": gshell.island_info(), "dock": gshell.dock_info(), "overview": gshell.overview_info()}

    @Slot("QVariant")
    def overviewSet(self, d):
        dd = plain(d)
        self._threaded("shell", lambda: gshell.overview_set(dd))

    @Slot("QVariant", result="QVariant")
    def islandSet(self, d):
        ok, msg = gshell.island_set(plain(d))
        return {"ok": ok, "msg": msg}

    @Slot()
    def islandPatch(self):
        self._threaded("shell", gshell.island_patch)

    @Slot()
    def islandRestart(self):
        self._threaded("shell", gshell.island_restart)

    @Slot("QVariant")
    def dockSet(self, d):
        dd = plain(d)
        self._threaded("shell", lambda: gshell.dock_set(dd))

    @Slot("QVariant", result="QVariant")
    def pinnedSet(self, ids):
        ok, msg = gshell.pinned_set(list(plain(ids)))
        return {"ok": ok, "msg": msg}

    @Slot(result="QVariant")
    def appsList(self):
        return gshell.apps()

    # ---- input
    @Slot(result="QVariant")
    def inputInfo(self):
        return ginput.info()

    @Slot(result="QVariant")
    def kbosdInfo(self):
        return ginput.kbosd_info()

    @Slot(result="QVariant")
    def kbosdTest(self):
        ok, msg = ginput.kbosd_test()
        return {"ok": ok, "msg": msg}

    @Slot("QVariant")
    def kbosdSet(self, d):
        dd = plain(d)
        self._threaded("kbosd", lambda: ginput.kbosd_set(dd))

    @Slot("QVariant", result="QVariant")
    def applyInput(self, s):
        ok, msg = ginput.apply(plain(s))
        return {"ok": ok, "msg": msg}

    # ---- animations
    @Slot(result="QVariant")
    def animInfo(self):
        return ganim.info()

    @Slot("QVariant", result="QVariant")
    def animSet(self, d):
        ok, msg = ganim.apply(plain(d))
        return {"ok": ok, "msg": msg}

    # ---- network & vpn
    @Slot(result="QVariant")
    def netInfo(self):
        return gnet.info()

    @Slot(bool)
    def wifiRadio(self, on):
        self._threaded("net", lambda: gnet.wifi_radio(on))

    @Slot()
    def wifiRescan(self):
        self._threaded("net", gnet.wifi_rescan)

    @Slot(str, str)
    def wifiConnect(self, ssid, pw):
        self._threaded("net", lambda: gnet.wifi_connect(ssid, pw))

    @Slot(str)
    def netDown(self, uuid):
        self._threaded("net", lambda: gnet.wifi_disconnect(uuid))

    @Slot(str)
    def netForget(self, ssid):
        self._threaded("net", lambda: gnet.forget(ssid))

    @Slot(str, bool)
    def vpnSet(self, uuid, up):
        self._threaded("net", lambda: gnet.vpn_set(uuid, up))

    @Slot(str, str)
    def setDns(self, uuid, mode):
        self._threaded("net", lambda: gnet.set_dns(uuid, mode))

    @Slot()
    def netCheck(self):
        def job():
            r = gnet.check()
            if r["ip"] and r["dns"]:
                return True, "Internet works"
            if r["ip"]:
                return False, "The connection works but DNS is failing. Try another DNS server"
            if r["dns"]:
                return False, "Names resolve but traffic is blocked. A firewall or VPN may be in the way"
            return False, "No internet. Check Wi-Fi, VPN and firewall"
        self._threaded("netcheck", job)

    # ---- display & sound
    @Slot(result="QVariant")
    def displayInfo(self):
        return gdisplay.info()

    @Slot(str, str, float, float, result="QVariant")
    def applyMonitor(self, name, res, rate, scale):
        ok, msg = gdisplay.apply_monitor(name, res, rate, scale)
        return {"ok": ok, "msg": msg}

    @Slot(str, str, float, float, result="QVariant")
    def keepMonitor(self, name, res, rate, scale):
        ok, msg = gdisplay.keep_monitor(name, res, rate, scale)
        return {"ok": ok, "msg": msg}

    @Slot(int, result="QVariant")
    def setBrightness(self, pct):
        ok, msg = gdisplay.set_brightness(pct)
        return {"ok": ok, "msg": msg}

    @Slot(bool, int)
    def nightSet(self, on, temp):
        self._threaded("display", lambda: gdisplay.night_set(on, temp))

    @Slot(str, str, "QVariant", result="QVariant")
    def audioSet(self, kind, what, value):
        v = value if what == "default" else (bool(value) if what == "mute" else int(value))
        ok, msg = gdisplay.audio_set(kind, what, v)
        return {"ok": ok, "msg": msg}

    # ---- appearance
    @Slot(result="QVariant")
    def appearanceInfo(self):
        return gappear.info()

    @Slot(str, result="QVariant")
    def browseDir(self, path):
        return gappear.browse(path)

    @Slot(str, result="QVariant")
    def addImage(self, src):
        ok, msg, p = gappear.import_image(src)
        return {"ok": ok, "msg": msg, "path": p}

    @Slot(str)
    def setWallpaper(self, path):
        self._threaded("appear", lambda: gappear.set_wallpaper(path))

    @Slot(str)
    def setFit(self, fit):
        self._threaded("appear", lambda: gappear.set_fit(fit))

    @Slot(str)
    def setLockImage(self, path):
        self._threaded("appear", lambda: gappear.set_lock(path, follow=False))

    @Slot(bool, str, float)
    def setLockOptions(self, follow, blur, dim):
        def job():
            d = gappear.load()
            if follow and d["wall"].get("path"):
                return gappear.set_lock(d["wall"]["path"], True, blur, dim)
            return gappear.set_lock(None, follow, blur, dim)
        self._threaded("appear", job)

    @Slot()
    def restoreLock(self):
        self._threaded("appear", gappear.restore_lock)

    # ---- users & security
    fpEvent = Signal(str, str, int)

    @Slot(result="QVariant")
    def accountInfo(self):
        a = gusers.account(); a["fp"] = gusers.fprint_status(); a["pam"] = gusers.pam_status(); a["fw"] = gusers.firewall_kind()
        return a

    @Slot(str)
    def setFullName(self, name):
        def job():
            code, out = run(["pkexec", HELPER, "user-fullname", name.strip()], timeout=120)
            return code == 0, "Name updated" if code == 0 else ("Cancelled" if code in (126, 127) else (out.strip().splitlines() or ["Failed"])[-1][:160])
        self._threaded("account", job)

    @Slot(str)
    def setPassword(self, pw):
        def job():
            code, out = run(["pkexec", HELPER, "set-password"], timeout=120, inp=pw + "\n")
            return code == 0, "Password changed" if code == 0 else ("Cancelled" if code in (126, 127) else (out.strip().splitlines() or ["Failed"])[-1][:160])
        self._threaded("account", job)

    @Slot(str)
    def enrollFinger(self, finger):
        if getattr(self, "_enroll", None): self._enroll.cancel()
        self._enroll = gusers.Enroll(finger, lambda ev, txt, n: self.fpEvent.emit(ev, txt, n), pre=ensure_agent)
        self._enroll.start()

    @Slot()
    def cancelEnroll(self):
        if getattr(self, "_enroll", None): self._enroll.cancel()

    @Slot(str, result="QVariant")
    def deleteFinger(self, finger):
        ok, msg = gusers.delete_finger(finger)
        return {"ok": ok, "msg": msg}

    @Slot()
    def verifyFinger(self):
        def job():
            code, out = run(["fprintd-verify"], timeout=30)
            return "verify-match" in out, "Fingerprint recognised" if "verify-match" in out else "Not recognised"
        self._threaded("verify", job)

    @Slot()
    def firewallStatus(self):
        def job():
            code, out = run(["pkexec", HELPER, "firewall-status"], timeout=120)
            self._cfg["fwReport"] = out; return code == 0, "Firewall status loaded" if code == 0 else ("Cancelled" if code in (126, 127) else out[-120:])
        self._threaded("fw", job)

    @Slot(result=str)
    def fwReport(self):
        return self._cfg.get("fwReport", "")

    @Slot(bool)
    def firewallSet(self, on):
        def job():
            code, out = run(["pkexec", HELPER, "firewall-set", "on" if on else "off"], timeout=120)
            return code == 0, ("Firewall " + ("enabled" if on else "disabled")) if code == 0 else ("Cancelled" if code in (126, 127) else (out.strip().splitlines() or ["Failed"])[-1][:160])
        self._threaded("fw", job)

    # ---- schedules
    def _entries(self):
        return self._cfg.setdefault("schedules", [])

    def _systemctl(self, *a):
        return run(["systemctl", "--user", *a])

    def _sync_units(self):
        UNITDIR.mkdir(parents=True, exist_ok=True)
        keep = set()
        for e in self._entries():
            name, svc, tim = unit_texts(e)
            keep.add(name)
            (UNITDIR / (name + ".service")).write_text(svc)
            (UNITDIR / (name + ".timer")).write_text(tim)
        for f in glob.glob(str(UNITDIR / (UNIT_PREFIX + "*"))):
            base = os.path.basename(f).rsplit(".", 1)[0]
            if base not in keep:
                self._systemctl("disable", "--now", base + ".timer"); os.unlink(f)
        self._systemctl("daemon-reload")
        for e in self._entries():
            name = UNIT_PREFIX + e["id"]
            self._systemctl("enable" if e.get("enabled", True) else "disable", "--now", name + ".timer")

    def _prune(self):
        now = time.time()
        es = [e for e in self._entries() if not (e["kind"] == "once" and e["at"] < now - 180)]
        if len(es) != len(self._entries()):
            self._cfg["schedules"] = es; self._flush(); self._sync_units()

    @Slot(result="QVariant")
    def schedules(self):
        self._prune()
        out = []
        for e in self._entries():
            n = next_run(e)
            d = dict(e)
            d["next"] = int(n.timestamp()) if n and e.get("enabled", True) else 0
            out.append(d)
        out.sort(key=lambda d: (d["next"] == 0, d["next"]))
        return out

    @Slot("QVariant", result="QVariant")
    def addSchedule(self, e):
        e = dict(plain(e))
        if e.get("action") not in ("poweroff", "reboot", "suspend", "lock") or e.get("kind") not in ("once", "daily", "weekdays", "custom"):
            return {"ok": False, "msg": "invalid"}
        if not re.fullmatch(r"([01]\d|2[0-3]):[0-5]\d", e.get("time", "")):
            return {"ok": False, "msg": "invalid time"}
        if e["kind"] == "custom" and not e.get("days"):
            return {"ok": False, "msg": "Pick at least one day"}
        e["days"] = [int(x) for x in e.get("days", []) if 0 <= int(x) <= 6]
        e["id"] = "%x" % int(time.time() * 1000)
        e["enabled"] = True; e["warn"] = bool(e.get("warn", True))
        if e["kind"] == "once":
            n = next_run({"kind": "daily", "time": e["time"]}); e["at"] = int(n.timestamp()); e.pop("days", None)
        else:
            e.pop("at", None)
        self._entries().append(e); self._flush(); self._sync_units()
        return {"ok": True, "msg": "Scheduled", "id": e["id"]}

    @Slot(int, str, result="QVariant")
    def quickTimer(self, minutes, action):
        if minutes < 1 or minutes > 60 * 48 or action not in ("poweroff", "reboot", "suspend", "lock"):
            return {"ok": False, "msg": "invalid"}
        # only one quick timer at a time
        self._cfg["schedules"] = [x for x in self._entries() if not x.get("quick")]
        at = int(time.time()) + minutes * 60
        e = {"id": "q%x" % int(time.time() * 1000), "action": action, "kind": "once", "time": datetime.datetime.fromtimestamp(at).strftime("%H:%M"),
             "at": at, "enabled": True, "warn": True, "quick": True}
        # calendar time has minute resolution; keep seconds exact
        self._entries().append(e); self._flush(); self._sync_units()
        return {"ok": True, "msg": "Timer started", "at": at}

    @Slot(str)
    def removeSchedule(self, id):
        self._systemctl("stop", UNIT_PREFIX + id + ".service")
        self._cfg["schedules"] = [e for e in self._entries() if e["id"] != id]; self._flush(); self._sync_units()

    @Slot(str, bool)
    def toggleSchedule(self, id, on):
        for e in self._entries():
            if e["id"] == id: e["enabled"] = on
        self._flush(); self._sync_units()

    @Slot(str, result=bool)
    def cancelRunning(self, id):
        """Stop a schedule that is in its warning countdown."""
        return self._systemctl("stop", UNIT_PREFIX + id + ".service")[0] == 0

    @Slot(result="QVariant")
    def runningSchedules(self):
        code, out = self._systemctl("list-units", "--state=activating,active", "--no-legend", "--plain", UNIT_PREFIX + "*.service")
        return [l.split()[0][len(UNIT_PREFIX):-len(".service")] for l in out.splitlines() if l.startswith(UNIT_PREFIX)]

    @Slot(str)
    def runNow(self, action):
        if action in ("lock", "suspend"):
            subprocess.Popen([str(BINDIR / "gs-sched"), action, "0"], start_new_session=True)


def main():
    app = QGuiApplication(sys.argv)
    app.setApplicationName("Gargantua Settings")
    app.setDesktopFileName("gargantua-settings")
    be = Backend()
    eng = QQmlApplicationEngine()
    eng.rootContext().setContextProperty("backend", be)
    eng.rootContext().setContextProperty("startPage", sys.argv[1] if len(sys.argv) > 1 else "")
    eng.load(QUrl.fromLocalFile(str(HERE / "main.qml")))
    if not eng.rootObjects():
        sys.exit(1)
    sys.exit(app.exec())


if __name__ == "__main__":
    main()
