"""Adds keys to strings.txt from a JSON file {key: {lang: text}} and rebuilds l10n.json.
Usage: python3 tools/l10n/add.py new_keys.json   (every key needs all 22 languages; '|' is not allowed in a text)."""
import json, os, subprocess, sys
here = os.path.dirname(os.path.abspath(__file__))
path = os.path.join(here, "strings.txt")
new = json.load(open(sys.argv[1], encoding="utf-8"))
lines = [l.rstrip("\n") for l in open(path, encoding="utf-8") if l.strip()]
keys = lines[0].split(" ", 1)[1].split("|")
langs = [l.split(" ", 1)[0] for l in lines[1:]]
for k, tr in new.items():
    missing = [c for c in langs if c not in tr]
    if missing: sys.exit(f"{k}: no text for {missing}")
    if any("|" in v or "\n" in v for v in tr.values()): sys.exit(f"{k}: '|' or a line break in a text")
out = [lines[0] + "".join("|" + k for k in new if k not in keys)]
for l in lines[1:]:
    code, rest = l.split(" ", 1)
    vals = dict(zip(keys, rest.split("|")))
    for k, tr in new.items(): vals[k] = tr[code]
    order = keys + [k for k in new if k not in keys]
    out.append(code + " " + "|".join(vals[k] for k in order))
open(path, "w", encoding="utf-8").write("\n".join(out) + "\n")
sys.exit(subprocess.call([sys.executable, os.path.join(here, "build.py")]))
