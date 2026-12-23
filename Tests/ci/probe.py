"""シミュレーターを開いた Mac で、何が重いのかを測る。使い方: python3 probe.py <none | logs | quiet>"""

import collections
import json
import os
import plistlib
import re
import subprocess
import sys
import time
from pathlib import Path

kind = sys.argv[1]
out = Path("probe")
out.mkdir(exist_ok=True)


def run(*command, seconds=120, sudo=False):
    try:
        done = subprocess.run((["sudo"] if sudo else []) + list(command), capture_output=True, text=True, errors="replace", timeout=seconds)
        return done.returncode, done.stdout + done.stderr
    except subprocess.TimeoutExpired as error:
        return -1, f"時間切れ {seconds}s\n" + ((error.stdout or b"").decode(errors="replace") if isinstance(error.stdout, bytes) else "")


def say(*words):
    print(*words, flush=True)


def seconds(text):
    total = 0.0
    for part in text.replace("-", ":").split(":"):
        total = total * 60 + float(part)
    return total


def snapshot():
    found = {}
    for line in run("ps", "-ax", "-o", "pid=", "-o", "ppid=", "-o", "time=", "-o", "comm=")[1].splitlines():
        parts = line.split(None, 3)
        if len(parts) == 4:
            place = "sim" if "/CoreSimulator/" in parts[3] else "mac"
            found[parts[0]] = (f"{place}:{parts[3].rsplit('/', 1)[-1]}", seconds(parts[2]))
    return found


def ready():
    names, busy, levels = {}, collections.Counter(), collections.Counter()
    for line in run("ps", "-axM")[1].splitlines()[1:]:
        parts = line.split()
        try:
            if line[0] != " ":
                pid, state, level = parts[1], parts[4], parts[5]
                names[pid] = parts[8].rsplit("/", 1)[-1]
            else:
                pid, state, level = parts[0], parts[2], parts[3]
        except IndexError:
            continue
        if state[0] in "RU":
            busy[f"{names.get(pid, '?')}({state[0]})"] += 1
            levels[int(re.match(r"\d+", level)[0]) // 10 * 10] += 1
    return busy, levels


CPUS = os.cpu_count()


def measure(title, wait=30):
    before, start = snapshot(), time.time()
    time.sleep(wait)
    after, spent = snapshot(), time.time() - start
    used = collections.Counter()
    for pid, (name, total) in after.items():
        used[name] += total - (before[pid][1] if pid in before and before[pid][0] == name else 0)
    busy, levels = ready()
    say(f"== {time.strftime('%H:%M:%S')} {title}: load {os.getloadavg()[0]:.0f}, CPU {sum(used.values()) / spent / CPUS * 100:.0f}% of {CPUS}")
    say("   使った: " + ", ".join(f"{name} {value / spent * 100:.0f}%" for name, value in used.most_common(10)))
    say(f"   待っている {sum(busy.values())}: " + ", ".join(f"{name} {count}" for name, count in busy.most_common(12)) + f" / 優先度 {dict(sorted(levels.items()))}")


say(run("sysctl", "hw.ncpu", "hw.physicalcpu", "hw.memsize", "machdep.cpu.brand_string")[1])
say(run("xcrun", "simctl", "help", "boot")[1])
measure("開く前", 15)

say("SIP", run("csrutil", "status")[1])


def host_logs_off():
    say("Mac の diagnosticd を止める", run("launchctl", "unload", "-w", "/System/Library/LaunchDaemons/com.apple.diagnosticd.plist", sudo=True), run("pgrep", "-lx", "diagnosticd"))


start = time.time()
if kind == "quiet":
    done = subprocess.run(["Tests/ci/simulator.sh"], capture_output=True, text=True)
    say("simulator.sh", done.returncode, f"{time.time() - start:.0f}s", done.stderr)
    udid = done.stdout.strip()
else:
    devices = json.loads(subprocess.run(["xcrun", "simctl", "list", "devices", "available", "-j"], capture_output=True, text=True).stdout)["devices"]
    udid = [d["udid"] for key in sorted(devices) if "iOS-26" in key for d in devices[key] if d["name"].startswith("iPad")][-1]
    if kind == "logs":
        host_logs_off()
    say("boot", run("xcrun", "simctl", "boot", udid, *(["--disabledJob=com.apple.diagnosticd"] if kind == "logs" else []), seconds=300), f"{time.time() - start:.0f}s")
code, text = run("xcrun", "simctl", "bootstatus", udid, "-b", seconds=600)
say(f"bootstatus {code} {time.time() - start:.0f}s", text.strip().splitlines()[-3:])

runtime = [r for r in json.loads(subprocess.run(["xcrun", "simctl", "list", "runtimes", "-j"], capture_output=True, text=True).stdout)["runtimes"] if "iOS" in r["name"]][-1]
root = Path(runtime["runtimeRoot"])
say(runtime["name"], root)
labels = set()
for folder in ["System/Library/LaunchDaemons", "System/Library/LaunchAgents"]:
    for file in (root / folder).glob("*.plist") if (root / folder).exists() else []:
        try:
            labels.add(plistlib.loads(file.read_bytes())["Label"])
        except Exception as error:
            say(file, error)
(out / "labels.txt").write_text("\n".join(sorted(labels)))
off = re.search(r"\noff=\((.*?)\n\)", Path("Tests/ci/simulator.sh").read_text(), re.DOTALL)[1]
off = {f"com.apple.{word}" for line in off.splitlines() if not line.strip().startswith("#") for word in line.split()}
say(f"ジョブ {len(labels)}、止めるもの {len(off)}、このうち見つからないもの: {sorted(off - labels)}")


def sim(*command, seconds=90):
    return run("xcrun", "simctl", "spawn", udid, *command, seconds=seconds)


for index in range(7):
    measure(f"開いてから {time.time() - start:.0f}s")

# 誰が記録をたくさん書いているか
code, text = sim("log", "show", "--last", "15s", "--style", "ndjson", seconds=150)
counts, samples = collections.Counter(), {}
for line in text.splitlines():
    try:
        item = json.loads(line)
    except ValueError:
        continue
    key = (Path(item.get("processImagePath") or "?").name, item.get("subsystem"), item.get("category"))
    counts[key] += 1
    samples.setdefault(key, []).append((item.get("eventMessage") or "")[:150])
say(f"15 秒の記録 {sum(counts.values())}")
for key, count in counts.most_common(15):
    say("  ", count, key, samples[key][:3])

(out / "launchctl-list.txt").write_text(sim("launchctl", "list")[1])
(out / "diagnosticd-sim.txt").write_text(sim("log", "show", "--last", "10m", "--info", "--debug", "--style", "compact", "--predicate", "process == 'diagnosticd'", seconds=100)[1][-60000:])
(out / "diagnosticd-mac.txt").write_text(run("log", "show", "--last", "10m", "--info", "--debug", "--style", "compact", "--predicate", "process == 'diagnosticd'", seconds=100, sudo=True)[1][-60000:])
for pid, (name, _) in snapshot().items():
    if name.split(":")[1] in ("diagnosticd", "apsd"):
        code, text = run("sample", pid, "2", "-mayDie", sudo=True, seconds=60)
        (out / f"sample-{name.replace(':', '-')}-{pid}.txt").write_text(text[:60000])

reports = Path.home() / "Library/Logs/DiagnosticReports"
say("落ちたもの", collections.Counter(re.split(r"[-_]\d{4}-", file.name)[0] for file in reports.rglob("*") if file.is_file()).most_common(20))

if kind == "none":
    host_logs_off()
    measure("Mac の diagnosticd を止めた後")
    for label in ["com.apple.diagnosticd", "com.apple.apsd"]:
        for command in (["launchctl", "disable", f"system/{label}"], ["launchctl", "bootout", f"system/{label}"], ["launchctl", "print", f"system/{label}"]):
            code, text = sim(*command)
            say(" ".join(command), code, text[:200])
        say(run("pgrep", "-l", label.rsplit(".", 1)[-1]))
        measure(f"動いている間に {label} を止めた後")

begin = time.time()
say("Files", run("xcrun", "simctl", "launch", udid, "com.apple.DocumentsApp", seconds=120), f"{time.time() - begin:.0f}s")
measure("「ファイル」を開いた後", 20)
say(run("xcrun", "simctl", "io", udid, "screenshot", str(out / "files.png"), seconds=60))
