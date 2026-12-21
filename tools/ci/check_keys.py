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
# Built names, by the ids the code builds them from: every decor, zone (name and intro line), album and card.
allsrc = "".join(src.values())
meta = next(v for k, v in src.items() if k.endswith("Meta.swift"))
for i in re.findall(r'Decor\(id: "([a-z_]+)"', meta): asked["decor_" + i] = "Decor id"
m = re.search(r'static let albums = \[([^\]]+)\]', meta)
for a in re.findall(r'"([a-z]+)"', m.group(1) if m else ""):
    asked["album_" + a] = "album"
    for n in range(9): asked[f"card_{a}_{n}"] = "album card"
m = re.search(r'enum Zone: String[^{]*\{\s*case ([^\n]+)', allsrc)
for z in re.findall(r'[a-z]+', m.group(1) if m else ""):
    asked["zone_" + z] = "Zone"; asked["intro_" + z] = "Zone intro"
# Remote Config: every key the code reads must have a shipped default (a typo would silently read 0).
rc = next(v for k, v in src.items() if k.endswith("RC.swift"))
rc_keys = set(re.findall(r'"([a-z_0-9]+)": "', rc))
rc_bad = sorted({k for k in re.findall(r'RC\.(?:int|ints|string)\("([a-z_0-9]+)"', allsrc) if k not in rc_keys})
ads = next(v for k, v in src.items() if k.endswith("Ads.swift"))
m = re.search(r'static let caps: \[String: Int\] = \[([^\]]+)\]', ads)
rc_bad += sorted("cap_" + k for k in re.findall(r'"([a-z_]+)":', m.group(1) if m else "") if "cap_" + k not in rc_keys)
for k in rc_bad: print(f"Remote Config key without a shipped default: {k}")
missing = sorted(k for k in asked if k not in keys and not k.endswith("*")) + sorted(k for k in asked if k.endswith("*"))
if missing or rc_bad:
    for k in missing: print(f"missing text key: {k} (asked in {asked[k]})")
    sys.exit(1)
print(f"ok: {len(asked)} keys asked by code, all in strings.txt ({len(keys)} keys); {len(rc_keys)} Remote Config defaults cover every read")
