"""Gate for the performance run (ios.yml, mode perf). Hard failures are things that must never happen:
a run without a result, a self-played level that did not end solved, or a solved level without its win
screen. Smoothness is reported as warnings: one simulator run is too noisy to fail a build on.
Usage: python3 tools/ci/check_perf.py screens/perf.txt"""
import re, sys
lines = [l.strip() for l in open(sys.argv[1], encoding="utf-8") if l.strip()]
bad, warn = [], []
if not lines: bad.append("perf.txt is empty")
for l in lines:
    name = l.split(" scene=")[0]
    if "no result" in l or "scene=" not in l: bad.append(f"{name}: no result"); continue
    f = dict(re.findall(r"(\w+)=([^\s\[]+)", l))
    if "solved" in f:
        if f.get("solved") != "true": bad.append(f"{name}: level not solved by self-play")
        if f.get("showWin") != "true": bad.append(f"{name}: solved but no win screen")
    if int(f.get("freezes", 0)) > 0: warn.append(f"{name}: {f['freezes']} freeze(s), worst frame {f.get('worst_ms')} ms")
    if float(f.get("fps", 60)) < 50: warn.append(f"{name}: {f['fps']} fps")
    if "idle" in name and float(f.get("cpu_pct", 0)) > 25: warn.append(f"{name}: idle CPU {f['cpu_pct']} %")
for w in warn: print("::warning::perf " + w)
for b in bad: print("::error::perf " + b)
print(f"perf gate: {len(lines)} runs, {len(bad)} failures, {len(warn)} warnings")
sys.exit(1 if bad else 0)
