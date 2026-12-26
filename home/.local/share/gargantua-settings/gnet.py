"""Gargantua Settings — Network & VPN backend (stdlib only). Uses NetworkManager (nmcli)."""
import re, shutil, subprocess

UUID = re.compile(r"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$")
DNS_PRESETS = {
    "auto": [],
    "cloudflare": ["1.1.1.1", "1.0.0.1"],
    "google": ["8.8.8.8", "8.8.4.4"],
    "quad9": ["9.9.9.9", "149.112.112.112"],
}
VPN_TYPES = {"vpn", "wireguard"}


def _run(cmd, timeout=20):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return p.returncode, (p.stdout if p.returncode == 0 else (p.stdout + p.stderr))
    except subprocess.TimeoutExpired:
        return 124, "Timed out"
    except Exception as e:
        return 127, str(e)


def have():
    return shutil.which("nmcli") is not None


def _split(line):
    """Split an nmcli -t line on unescaped colons."""
    out, cur, i = [], "", 0
    while i < len(line):
        ch = line[i]
        if ch == "\\" and i + 1 < len(line):
            cur += line[i + 1]; i += 2; continue
        if ch == ":":
            out.append(cur); cur = ""
        else:
            cur += ch
        i += 1
    out.append(cur)
    return out


def _table(args, n):
    c, o = _run(["nmcli", "-t"] + args)
    if c != 0:
        return None
    rows = []
    for ln in o.splitlines():
        if ln.strip():
            f = _split(ln)
            rows.append((f + [""] * n)[:n])
    return rows


def _device_ip(dev):
    c, o = _run(["nmcli", "-t", "-f", "IP4.ADDRESS,IP4.GATEWAY,IP4.DNS", "device", "show", dev])
    r = {"ip": "", "gw": "", "dns": []}
    if c != 0:
        return r
    for ln in o.splitlines():
        k, _, v = ln.partition(":")
        if k.startswith("IP4.ADDRESS") and not r["ip"]:
            r["ip"] = v
        elif k.startswith("IP4.GATEWAY"):
            r["gw"] = v
        elif k.startswith("IP4.DNS"):
            r["dns"].append(v)
    return r


def info():
    if not have():
        return {"ok": False, "error": "NetworkManager (nmcli) is not installed: sudo apt install network-manager"}
    devs = _table(["-f", "DEVICE,TYPE,STATE,CONNECTION", "device"], 4)
    if devs is None:
        return {"ok": False, "error": "NetworkManager is not running"}
    conns = _table(["-f", "NAME,UUID,TYPE,DEVICE", "connection", "show"], 4) or []
    active = [c for c in conns if c[3]]
    out = {"ok": True, "error": "", "devices": [], "vpns": [], "primary": None, "wifi": {"present": False, "on": False, "nets": []}}
    for d in devs:
        if d[1] in ("loopback", "bridge") or d[0].startswith(("lo", "docker", "veth", "br-", "virbr")):
            continue
        out["devices"].append({"dev": d[0], "type": d[1], "state": d[2], "conn": d[3]})
    for c in conns:
        if c[2] in VPN_TYPES:
            out["vpns"].append({"name": c[0], "uuid": c[1], "type": c[2], "up": bool(c[3])})
    for d in out["devices"]:
        if d["state"].startswith("connected") and d["type"] in ("ethernet", "wifi"):
            u = next((c[1] for c in conns if c[0] == d["conn"]), "")
            out["primary"] = dict(d, uuid=u, **_device_ip(d["dev"]))
            out["primary"]["dnsMode"] = dns_mode(u)
            break
    wifi_dev = next((d for d in out["devices"] if d["type"] == "wifi"), None)
    if wifi_dev:
        c, o = _run(["nmcli", "radio", "wifi"])
        out["wifi"]["present"] = True
        out["wifi"]["on"] = o.strip() == "enabled"
        if out["wifi"]["on"]:
            rows = _table(["-f", "IN-USE,SSID,SIGNAL,SECURITY", "device", "wifi", "list", "--rescan", "no"], 4) or []
            saved = {c[0] for c in conns if c[2] == "802-11-wireless"}
            best = {}
            for r in rows:
                if not r[1]:
                    continue
                try:
                    sig = int(r[2])
                except ValueError:
                    sig = 0
                cur = best.get(r[1])
                n = {"ssid": r[1], "signal": sig, "secure": bool(r[3].strip()) and r[3] != "--", "active": r[0] == "*", "saved": r[1] in saved}
                if cur is None or n["active"] or (not cur["active"] and sig > cur["signal"]):
                    best[r[1]] = n
            out["wifi"]["nets"] = sorted(best.values(), key=lambda n: (not n["active"], -n["signal"]))[:20]
    return out


def dns_mode(uuid):
    if not UUID.match(uuid or ""):
        return "auto"
    c, o = _run(["nmcli", "-g", "ipv4.dns,ipv4.ignore-auto-dns", "connection", "show", uuid])
    if c != 0:
        return "auto"
    lines = o.splitlines()
    servers = [s for s in re.split(r"[ ,]+", lines[0].strip()) if s] if lines else []
    for k, v in DNS_PRESETS.items():
        if v and servers == v:
            return k
    return "custom" if servers else "auto"


def wifi_radio(on):
    c, o = _run(["nmcli", "radio", "wifi", "on" if on else "off"])
    return c == 0, ("Wi-Fi turned on" if on else "Wi-Fi turned off") if c == 0 else o.strip()[-120:]


def wifi_rescan():
    _run(["nmcli", "device", "wifi", "rescan"], 10)
    return True, "Scanning done"


def _ssid_ok(s):
    return bool(s) and len(s.encode()) <= 32 and not s.startswith("-") and "\x00" not in s


def wifi_connect(ssid, password=""):
    if not _ssid_ok(ssid):
        return False, "Bad network name"
    cmd = ["nmcli", "device", "wifi", "connect", ssid]
    if password:
        if not (8 <= len(password) <= 63 or re.fullmatch(r"[0-9a-fA-F]{64}", password)):
            return False, "Wi-Fi passwords are 8 to 63 characters"
        cmd += ["password", password]
    c, o = _run(cmd, 45)
    if c == 0:
        return True, "Connected to " + ssid
    low = o.lower()
    if "secrets were required" in low or "password" in low or ("no suitable" in low and password):
        return False, "Could not connect. Check the password"
    return False, o.strip().splitlines()[-1][:140] if o.strip() else "Could not connect"


def wifi_disconnect(dev_conn_uuid):
    if not UUID.match(dev_conn_uuid or ""):
        return False, "Bad connection"
    c, o = _run(["nmcli", "connection", "down", dev_conn_uuid])
    return c == 0, "Disconnected" if c == 0 else o.strip()[-120:]


def forget(ssid):
    if not _ssid_ok(ssid):
        return False, "Bad network name"
    rows = _table(["-f", "NAME,UUID,TYPE", "connection", "show"], 3) or []
    ids = [r[1] for r in rows if r[0] == ssid and r[2] == "802-11-wireless" and UUID.match(r[1])]
    if not ids:
        return False, "Not a saved network"
    for u in ids:
        _run(["nmcli", "connection", "delete", u])
    return True, "Forgot " + ssid


def vpn_set(uuid, up):
    if not UUID.match(uuid or ""):
        return False, "Bad connection"
    c, o = _run(["nmcli", "connection", "up" if up else "down", uuid], 40)
    if c == 0:
        return True, "VPN connected" if up else "VPN disconnected"
    return False, (o.strip().splitlines()[-1][:160] if o.strip() else "Failed")


def set_dns(uuid, mode):
    if not UUID.match(uuid or "") or mode not in DNS_PRESETS:
        return False, "Bad request"
    servers = DNS_PRESETS[mode]
    c, o = _run(["nmcli", "connection", "modify", uuid, "ipv4.dns", " ".join(servers),
                 "ipv4.ignore-auto-dns", "yes" if servers else "no"])
    if c != 0:
        return False, o.strip()[-120:]
    c, o = _run(["nmcli", "connection", "up", uuid], 40)
    return c == 0, "DNS changed" if c == 0 else "Saved, but reconnecting failed: " + o.strip()[-80:]


def check():
    """Separate internet problems into 'no route' vs 'DNS broken' — handy with VPNs/firewalls."""
    res = {"ip": False, "dns": False, "gw": None}
    c, _ = _run(["ping", "-c", "1", "-W", "2", "1.1.1.1"], 5)
    res["ip"] = c == 0
    c, o = _run(["getent", "ahosts", "example.com"], 6)
    res["dns"] = c == 0 and bool(o.strip())
    return res
