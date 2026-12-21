"""Mistake classes that already came back at least twice in review rounds. The count of each pattern in
App/Sources may never grow past the number written here (lower it when one is removed).
Usage: python3 tools/ci/lint.py"""
import glob, os, re, sys
root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
src = {os.path.basename(f): open(f, encoding="utf-8").read() for f in sorted(glob.glob(os.path.join(root, "App/Sources/*.swift")))}
RULES = [
    # pattern, allowed, why
    (r"Calendar\.current", 0, "the phone's calendar may be Buddhist, Persian or Hebrew: use Calendar(identifier: .gregorian)"),
    (r"\b86400\b", 1, "a day is not always 86400 s (daylight saving): add a day with the calendar. Allowed once: the 90-day rating pause"),
    (r"byId\([^)]*\)!", 0, "a forced unwrap of a looked-up id crashes on a save from a newer version"),
    (r"try!", 0, "try! crashes the app on bad data"),
    (r'UserDefaults\.standard\.set\([^)]*forKey: "player_', 0, "the player save is written only by Progress.saveNow"),
]
bad = []
for pat, allowed, why in RULES:
    hits = [(f, n + 1) for f, t in src.items() for n, line in enumerate(t.splitlines())
            if re.search(pat, line) and not line.strip().startswith("//")]
    if len(hits) > allowed:
        bad.append(f"{pat}: {len(hits)} found, {allowed} allowed. {why}\n   " + ", ".join(f"{f}:{n}" for f, n in hits))
if bad:
    print("\n".join(bad)); sys.exit(1)
print(f"ok: {len(RULES)} lint rules hold")
