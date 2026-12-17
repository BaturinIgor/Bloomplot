"""Delete sprites the app code never references (run after tools/pack_art.py). Keeps edging_* for board work.
Usage: python3 tools/prune_sprites.py [--dry]"""
import re, glob, os, sys
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
src = "".join(open(f).read() for f in glob.glob(os.path.join(root, "App/Sources/*.swift")))
lits = set(re.findall(r'"([A-Za-z][A-Za-z0-9_]*)"', src))
prefixes = set(re.findall(r'"([a-z][a-z0-9_]*_)\\\(', src)) | {"edging_0", "edging_1"}
d = os.path.join(root, "App/Resources/Sprites")
gone = []
for f in sorted(os.listdir(d)):
    n = os.path.splitext(f)[0]
    if n in lits or any(n.startswith(p) for p in prefixes): continue
    gone.append(f)
    if "--dry" not in sys.argv: os.remove(os.path.join(d, f))
print(f"{'would remove' if '--dry' in sys.argv else 'removed'} {len(gone)}: {' '.join(gone)}")
