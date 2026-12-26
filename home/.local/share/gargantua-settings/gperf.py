"""Gargantua Settings — live performance data (stdlib only)."""
import os, re, time, glob, signal, shutil, subprocess

UID = os.getuid()
NEVER_KILL = {"hyprland", "systemd", "dbus-daemon", "dbus-broker", "xwayland", "pipewire", "wireplumber", "pipewire-pulse", "sshd", "login", "init", "polkitd", "networkmanager", "gsettings.py"}


def _read(p, d=""):
    try:
        with open(p) as f: return f.read()
    except Exception:
        return d


def meminfo():
    m = {}
    for l in _read("/proc/meminfo").splitlines():
        p = l.split()
        if len(p) >= 2: m[p[0].rstrip(":")] = int(p[1]) * 1024
    total = m.get("MemTotal", 0); avail = m.get("MemAvailable", 0)
    cache = m.get("Cached", 0) + m.get("Buffers", 0) + m.get("SReclaimable", 0)
    used = max(0, total - avail)
    return {"total": total, "available": avail, "used": used, "cache": min(cache, avail), "free": m.get("MemFree", 0),
            "swapTotal": m.get("SwapTotal", 0), "swapUsed": m.get("SwapTotal", 0) - m.get("SwapFree", 0)}


class Cpu:
    def __init__(self): self.prev = self._read(); self.pp = {}; self.pt = time.time()
    @staticmethod
    def _read():
        l = _read("/proc/stat").splitlines()[0].split()[1:]
        v = list(map(int, l[:8])); return sum(v), v[3] + v[4]
    def usage(self):
        t, idle = self._read(); pt, pi = self.prev; self.prev = (t, idle)
        return max(0.0, min(100.0, 100.0 * (1 - (idle - pi) / max(1, t - pt))))


def temperature():
    best = 0.0
    for f in glob.glob("/sys/class/thermal/thermal_zone*/temp") + glob.glob("/sys/class/hwmon/hwmon*/temp*_input"):
        try:
            v = int(_read(f).strip()) / 1000.0
            if 10 < v < 120: best = max(best, v)
        except Exception: pass
    return best


def governor():
    return _read("/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor").strip()


class Procs:
    """Process sampler grouped by command name, with CPU% from tick deltas."""
    def __init__(self):
        self.prev = {}; self.pt = time.time(); self.hz = os.sysconf("SC_CLK_TCK")

    def sample(self, sort="mem", limit=14):
        now = time.time(); dt = max(0.2, now - self.pt); cur = {}; groups = {}
        for d in os.listdir("/proc"):
            if not d.isdigit(): continue
            try:
                st = os.stat("/proc/" + d)
                stat = _read("/proc/%s/stat" % d)
                if not stat: continue
                name = stat[stat.index("(") + 1:stat.rindex(")")]
                f = stat[stat.rindex(")") + 2:].split()
                ticks = int(f[11]) + int(f[12])
                rss = int(f[21]) * 4096
                if rss == 0: continue   # kernel threads
                cur[d] = ticks
                cpu = max(0, ticks - self.prev.get(d, ticks)) / self.hz / dt * 100.0
                g = groups.setdefault((name, st.st_uid), {"name": name, "uid": st.st_uid, "pids": [], "rss": 0, "cpu": 0.0})
                g["pids"].append(int(d)); g["rss"] += rss; g["cpu"] += cpu
            except Exception:
                continue
        self.prev = cur; self.pt = now
        rows = list(groups.values())
        for r in rows:
            r["mine"] = r["uid"] == UID
            r["killable"] = r["mine"] and r["name"].lower() not in NEVER_KILL and os.getpid() not in r["pids"] and 1 not in r["pids"]
            r["count"] = len(r["pids"])
        rows.sort(key=lambda r: -(r["rss"] if sort == "mem" else r["cpu"]))
        return rows[:limit]


def kill_group(pids, force=False):
    """Signal every pid of a process group the user owns. Returns (ok, message)."""
    if not pids: return False, "nothing to stop"
    sent = 0
    for pid in pids:
        pid = int(pid)
        try:
            if pid <= 1 or pid == os.getpid() or os.stat("/proc/%d" % pid).st_uid != UID: continue
            name = _read("/proc/%d/comm" % pid).strip().lower()
            if name in NEVER_KILL: continue
            os.kill(pid, signal.SIGKILL if force else signal.SIGTERM); sent += 1
        except Exception:
            continue
    return (sent > 0), ("Stopped %d process%s" % (sent, "" if sent == 1 else "es")) if sent else "Could not stop it (not yours or protected)"


def sh(cmd, timeout=10):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout); return p.returncode, (p.stdout + p.stderr).strip()
    except Exception as e:
        return 127, str(e)


def zram_info():
    out = {"active": False, "size": 0, "used": 0, "algo": "", "installed": shutil.which("zramctl") is not None, "pkg": os.path.exists("/etc/default/zramswap")}
    if out["installed"]:
        c, o = sh(["zramctl", "--bytes", "--noheadings", "--output", "NAME,ALGORITHM,DISKSIZE,DATA"])
        for l in o.splitlines():
            p = l.split()
            if len(p) >= 4:
                out["active"] = True; out["algo"] = p[1]; out["size"] += int(p[2]); out["used"] += int(p[3])
    m = re.search(r"^PERCENT=(\d+)", _read("/etc/default/zramswap"), re.M)
    out["percent"] = int(m.group(1)) if m else 0
    return out


def earlyoom_info():
    inst = sh(["dpkg-query", "-W", "-f=${db:Status-Abbrev}", "earlyoom"])[1].startswith("ii")
    active = sh(["systemctl", "is-active", "earlyoom"])[1].strip() == "active"
    return {"installed": inst, "active": active}


def swappiness():
    try: return int(_read("/proc/sys/vm/swappiness").strip())
    except Exception: return 60


def power_profile():
    if shutil.which("powerprofilesctl"):
        c, cur = sh(["powerprofilesctl", "get"])
        c2, lst = sh(["powerprofilesctl", "list"])
        profs = re.findall(r"^[* ]\s*([a-z\-]+):", lst, re.M)
        return {"available": c == 0, "current": cur.strip(), "profiles": profs, "tool": "power-profiles-daemon"}
    if shutil.which("tlp"): return {"available": False, "current": "", "profiles": [], "tool": "tlp"}
    return {"available": False, "current": "", "profiles": [], "tool": ""}


def set_power_profile(p):
    if not re.fullmatch(r"[a-z\-]{3,20}", p or ""): return False, "invalid"
    c, o = sh(["powerprofilesctl", "set", p]); return c == 0, ("Power profile: " + p) if c == 0 else (o or "failed")
