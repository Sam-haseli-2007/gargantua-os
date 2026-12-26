"""Gargantua Settings — account & fingerprint helpers (stdlib only)."""
import os, re, pwd, shutil, subprocess, threading

FINGERS = ["right-index-finger", "right-thumb", "right-middle-finger", "right-ring-finger", "right-little-finger",
           "left-index-finger", "left-thumb", "left-middle-finger", "left-ring-finger", "left-little-finger"]
FINGER_RE = re.compile(r"^(left|right)-(thumb|index-finger|middle-finger|ring-finger|little-finger)$")


def sh(cmd, timeout=15, inp=None):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, input=inp)
        return p.returncode, (p.stdout + p.stderr).strip()
    except Exception as e:
        return 127, str(e)


def account():
    u = pwd.getpwuid(os.getuid())
    full = u.pw_gecos.split(",")[0]
    return {"user": u.pw_name, "full": full, "uid": u.pw_uid, "home": u.pw_dir, "shell": u.pw_shell}


def fprint_status():
    """{available, fingers:[...], error}"""
    if not shutil.which("fprintd-list"):
        return {"installed": False, "available": False, "fingers": [], "error": "fprintd is not installed"}
    c, o = sh(["fprintd-list", pwd.getpwuid(os.getuid()).pw_name])
    if "No devices available" in o or "no devices" in o.lower():
        return {"installed": True, "available": False, "fingers": [], "error": "No fingerprint reader found"}
    fingers = re.findall(r"^\s*-\s*(?:#\d+:\s*)?([a-z]+-[a-z\-]+)\s*$", o, re.M)
    dev = re.search(r"found \d+ devices?\n.*?Device at .*\n.*?Using device .*|Using device (\S+)", o)
    if c != 0 and not fingers:
        return {"installed": True, "available": False, "fingers": [], "error": o.splitlines()[-1] if o else "fprintd error"}
    return {"installed": True, "available": True, "fingers": [f for f in fingers if FINGER_RE.match(f)], "error": ""}


def delete_finger(finger):
    if not FINGER_RE.match(finger or ""): return False, "invalid finger"
    c, o = sh(["fprintd-delete", pwd.getpwuid(os.getuid()).pw_name, "-f", finger])
    if c != 0 and "-f" in o.lower() and "unknown" in o.lower():   # older fprintd: delete everything
        return False, "This fprintd version can only delete all fingerprints at once"
    return c == 0, "Fingerprint removed" if c == 0 else (o.splitlines()[-1] if o else "failed")


STAGE_MSG = {
    "enroll-stage-passed": "Good — lift and place your finger again",
    "enroll-retry-scan": "Try again — hold your finger flat on the reader",
    "enroll-swipe-too-short": "Swipe was too short",
    "enroll-finger-not-centered": "Center your finger on the reader",
    "enroll-remove-and-retry": "Lift your finger, then try again",
    "enroll-data-full": "The reader's memory is full",
    "enroll-disconnected": "The reader was disconnected",
    "enroll-unknown-error": "Something went wrong",
}


def explain(t):
    """Turn fprintd-enroll's raw error text into something a person can act on."""
    l = t.lower()
    if "permissiondenied" in l or "not authorized" in l or "authorization" in l:
        return "Not allowed. The password prompt (polkit agent) may be missing. Run: setsid -f /usr/libexec/hyprpolkitagent"
    if "alreadyinuse" in l or "already claimed" in l or "claimdevice" in l or "busy" in l:
        return "The fingerprint reader is busy. Close other fingerprint prompts, wait 10 seconds and try again"
    if "nodevices" in l or "no devices" in l or "no such device" in l:
        return "No fingerprint reader was found"
    if "no such file" in l or "not found" in l:
        return "fprintd is not available. Install it: sudo apt install fprintd"
    if "timeout" in l or "timed out" in l:
        return "Timed out waiting for your finger. Try again"
    last = [x for x in t.splitlines() if x.strip()]
    return ("Enrollment stopped: " + last[-1][:110]) if last else ""


class Enroll:
    """Runs fprintd-enroll and reports progress through callback(event, text, passed)."""
    def __init__(self, finger, cb, pre=None):
        self.finger, self.cb, self.proc, self.passed, self.pre = finger, cb, None, 0, pre

    def start(self):
        if not FINGER_RE.match(self.finger): self.cb("failed", "invalid finger", 0); return
        if not shutil.which("fprintd-enroll"): self.cb("failed", "fprintd is not installed", 0); return
        threading.Thread(target=self._run, daemon=True).start()

    def _run(self):
        if self.pre:
            try: self.pre()
            except Exception: pass
        user = pwd.getpwuid(os.getuid()).pw_name
        try:
            subprocess.run(["pkill", "-u", str(os.getuid()), "-x", "fprintd-enroll"], capture_output=True)   # a stale one can hold the reader
            self.proc = subprocess.Popen(["fprintd-enroll", "-f", self.finger, user], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1)
            self.cb("progress", "Place your finger on the reader", 0)
            tail = []
            for line in self.proc.stdout:
                if line.strip(): tail = (tail + [line.strip()])[-6:]
                m = re.search(r"Enroll result: ([a-z\-]+)", line)
                if not m: continue
                r = m.group(1)
                if r == "enroll-stage-passed": self.passed += 1; self.cb("progress", STAGE_MSG[r], self.passed)
                elif r == "enroll-completed": self.cb("done", "Fingerprint added", self.passed); return
                elif r == "enroll-failed": self.cb("failed", "Enrollment failed — try again", self.passed); return
                else: self.cb("progress", STAGE_MSG.get(r, r), self.passed)
            rc = self.proc.wait()
            if rc != 0: self.cb("failed", explain("\n".join(tail)) or "Enrollment stopped", self.passed)
        except Exception as e:
            self.cb("failed", str(e), self.passed)

    def cancel(self):
        if self.proc and self.proc.poll() is None: self.proc.terminate()


def pam_status():
    """Where is the fingerprint used? read-only look at PAM files."""
    def has(path):
        try: return "pam_fprintd" in open(path).read()
        except Exception: return False
    common = has("/etc/pam.d/common-auth")
    return {"sudo": has("/etc/pam.d/sudo") or common, "login": common or has("/etc/pam.d/greetd") or has("/etc/pam.d/sddm") or has("/etc/pam.d/login"),
            "lock": has("/etc/pam.d/hyprlock") or common, "polkit": has("/etc/pam.d/polkit-1") or common}


def firewall_kind():
    kinds = []
    for name, svc in (("ufw", "ufw"), ("nftables", "nftables"), ("firewalld", "firewalld")):
        if shutil.which("ufw" if name == "ufw" else ("nft" if name == "nftables" else "firewall-cmd")):
            c, o = sh(["systemctl", "is-active", svc])
            kinds.append({"name": name, "active": o.strip() == "active"})
    return kinds
