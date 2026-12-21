"""Every text key the code asks for must exist in tools/l10n/strings.txt (a missing key shows its raw
name on screen in all 22 languages). Checks the `enum Key` cases in L10n.swift and every raw("literal").
Usage: python3 tools/ci/check_keys.py"""
import glob, os, re, sys
root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
first = open(os.path.join(root, "tools/l10n/strings.txt"), encoding="utf-8").readline().rstrip("\n")
keys = set(first.split(" ", 1)[1].split("|"))
src = {f: open(f, encoding="utf-8").read() for f in glob.glob(os.path.join(root, "App/Sources/*.swift"))}
l10n = next(v for k, v in src.items() if k.endswith("L10n.swift"))
body = re.search(r"enum Key: String \{(.*?)\n    \}", l10n, re.S).group(1)
asked = {}
for line in body.splitlines():
    if line.strip().startswith("case "):
        for k in line.strip()[5:].split(","):
            asked[k.strip().strip("`")] = "L10n.Key"
for f, text in src.items():
    for k in re.findall(r'\braw\("([^"\\]+)"\)', text):
        asked[k] = os.path.basename(f)
# Built names: zone_<n>, album_<id>, decor_<id> — each family must have at least one key.
for fam in re.findall(r'raw\("([a-z]+_)\\\(', "".join(src.values())):
    if not any(k.startswith(fam) for k in keys): asked[fam + "*"] = "built name"
missing = sorted(k for k in asked if k not in keys and not k.endswith("*")) + sorted(k for k in asked if k.endswith("*"))
if missing:
    for k in missing: print(f"missing text key: {k} (asked in {asked[k]})")
    sys.exit(1)
print(f"ok: {len(asked)} keys asked by code, all in strings.txt ({len(keys)} keys)")
