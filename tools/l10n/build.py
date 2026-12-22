"""strings.txt (one line per language, '|' separated, first line @keys) -> App/Resources/l10n.json.
Usage: python3 tools/l10n/build.py   (checks every language has every key and the same %d count)."""
import json, os, re, sys
here = os.path.dirname(os.path.abspath(__file__))
root = os.path.dirname(os.path.dirname(here))
lines = [l.rstrip("\n") for l in open(os.path.join(here, "strings.txt"), encoding="utf-8") if l.strip()]
keys = lines[0].split(" ", 1)[1].split("|")
out, bad = {}, []
for l in lines[1:]:
    code, rest = l.split(" ", 1)
    vals = rest.split("|")
    if len(vals) != len(keys): bad.append(f"{code}: {len(vals)} values for {len(keys)} keys"); continue
    out[code] = dict(zip(keys, vals))
en = out["en"]
for code, d in out.items():
    for k in keys:
        # Same placeholders in the same order as English (a swapped %@ / %d crashes String(format:);
        # lesson shared by Huemend). Positional forms like %1$d may be reordered freely.
        ph = lambda t: re.findall(r"%(?:\d+\$)?[@dsf]", t)
        a, b = ph(d[k]), ph(en[k])
        if sorted(a) != sorted(b) or (not any("$" in x for x in a) and a != b): bad.append(f"{code}.{k}: placeholder mismatch {a} vs {b}")
        if "%" in re.sub(r"%(?:\d+\$)?[@dsf]|%%", "", d[k]): bad.append(f"{code}.{k}: stray % sign")
        if not d[k].strip(): bad.append(f"{code}.{k}: empty")
if bad: print("\n".join(bad)); sys.exit(1)
json.dump(out, open(os.path.join(root, "App/Resources/l10n.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=0, sort_keys=True)
print(f"ok: {len(out)} languages × {len(keys)} keys")
