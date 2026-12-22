#!/usr/bin/env python3
"""Turns the per-country search hints (branch aso-data, collected by collect_bloom.py) into demand per
store locale: which phrases people type, which single words carry them, and which of our current
keywords nobody types. Usage: python3 tools/aso/analyze_bloom.py <country_data.json> [locale ...]"""
import json, os, re, sys, collections
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here); sys.dont_write_bytecode = True
from idx import IDX
data = json.load(open(sys.argv[1]))
seeds = json.load(open(os.path.join(here, "seeds_bloom.json")))
meta = json.load(open(os.path.join(here, "..", "..", "l10n", "appstore_metadata.json")))["locales"]
want = sys.argv[2:] or list(meta)
def toks(s): return [t for t in re.split(r"[\s:·・,&×\-\"'«»„“()!?.。、：|/]+", s.lower()) if t]
PRIMARY = {"en-US": ["US"], "en-GB": None}
out = {}
for loc in want:
    seed_key = "en" if loc.startswith("en") else loc
    # Countries where Apple indexes this locale. The USA indexes ten of them, so it counts for a foreign
    # locale only when no other country does (Korean and Simplified Chinese: their home stores are closed to us).
    ccs = [c for c in data if loc in IDX.get(c, ["en-GB"]) and c != "US"]
    if loc == "en-US" or not ccs: ccs = ["US"]
    phrases, words = collections.Counter(), collections.Counter()
    for c in ccs:
        for seed in seeds.get(seed_key, []):
            for rank, h in enumerate(data[c]["hints"].get(seed, [])):
                w = 10 - rank
                phrases[h] += w
                for t in set(toks(h)): words[t] += w
    cur = meta[loc]
    have = set(toks(cur["name"] + " " + cur["subtitle"])) | set(cur["keywords"].lower().split(","))
    dead = [k for k in cur["keywords"].lower().split(",") if words.get(k, 0) == 0 and not any(k in p for p in phrases)]
    out[loc] = dict(countries=len(ccs), top_phrases=phrases.most_common(40), top_words=words.most_common(60),
                    missing=[(w, n) for w, n in words.most_common(80) if w not in have and len(w) > 1][:40], unused_keywords=dead)
    print(f"\n=== {loc} ({len(ccs)} countries: {','.join(ccs[:12])}{'…' if len(ccs) > 12 else ''})")
    print("name/sub:", cur["name"], "|", cur["subtitle"]); print("keywords:", cur["keywords"])
    print("top phrases:", "; ".join(f"{p} {n}" for p, n in phrases.most_common(28)))
    print("demand words we do not have:", ", ".join(f"{w} {n}" for w, n in out[loc]["missing"][:30]))
    print("our keywords nobody types:", ", ".join(dead))
json.dump(out, open(os.path.join(os.path.dirname(sys.argv[1]), "bloomplot_demand_by_locale.json"), "w"), ensure_ascii=False, indent=1)
