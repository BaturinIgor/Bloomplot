#!/usr/bin/env python3
"""Per-country public App Store data for Bloomplot (shard SHARD of NSHARD), the studio's ASO method:
search hints (autocomplete, ordered by popularity) for English seeds and for the seeds of every store
locale Apple indexes in that country, plus the top 25 search results of three core queries (who we
compete with and how many ratings they have there). Output: aso_out/bloom_<shard>.json.
Public endpoints only; no account data is sent."""
import json, os, re, sys, time, html
import requests
sys.path.insert(0, os.path.dirname(__file__))
from storefronts import SF, ALL
from idx import IDX
SEEDS = json.load(open(os.path.join(os.path.dirname(__file__), "seeds_bloom.json")))
SHARD, N = int(os.environ.get("SHARD", 0)), int(os.environ.get("NSHARD", 1))
S = requests.Session(); S.headers["User-Agent"] = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)"
stats = {"calls": 0, "fail": 0}

def get(url, params=None, headers=None, as_json=True):
    for a in range(6):
        try:
            r = S.get(url, params=params, headers=headers, timeout=30); stats["calls"] += 1
            if r.status_code in (403, 429, 503): time.sleep(20 * (a + 1)); continue
            if r.status_code != 200: stats["fail"] += 1; return None
            return r.json() if as_json else r.text
        except Exception:
            time.sleep(5 * (a + 1))
    stats["fail"] += 1; return None

def hints(cc, term):
    t = get("https://search.itunes.apple.com/WebObjects/MZSearchHints.woa/wa/hints",
            {"clientApplication": "Software", "term": term}, {"X-Apple-Store-Front": f"{SF[cc]},29"}, as_json=False)
    time.sleep(0.25)
    return [html.unescape(x) for x in re.findall(r"<key>term</key>\s*<string>(.*?)</string>", t or "")]

def search(cc, term):
    j = get("https://itunes.apple.com/search", {"term": term, "country": cc, "entity": "software", "limit": 25})
    time.sleep(3.2)  # public limit ~20/min
    if not j: return None
    return [{"id": r["trackId"], "n": r.get("trackName"), "r": r.get("userRatingCount", 0), "g": r.get("primaryGenreName"),
             "rel": (r.get("releaseDate") or "")[:10]} for r in j.get("results", [])]

BIG = {"US", "GB", "DE", "FR", "IT", "ES", "NL", "PL", "SE", "JP", "BR", "MX", "TR", "RU", "UA", "TH", "VN", "ID", "MY", "IN", "SA", "AE", "TW", "HK", "CA", "AU"}
countries = [c for i, c in enumerate(ALL) if i % N == SHARD and c in SF and c not in ("CN", "KR")]
out = {}
for cc in countries:
    t0 = time.time()
    locs = [l for l in IDX.get(cc, ["en-GB"]) if l in SEEDS]
    terms = list(SEEDS["en"])
    for l in locs: terms += SEEDS[l]
    terms = list(dict.fromkeys(terms))
    d = {"locales": IDX.get(cc, ["en-GB"]), "hints": {t: hints(cc, t) for t in terms}, "search": {}}
    if cc in BIG:
        q = list(SEEDS["search"])
        for l in locs[:1]: q += SEEDS[l][:1]
        d["search"] = {t: search(cc, t) for t in dict.fromkeys(q)}
    out[cc] = d
    print(cc, locs, f"{time.time()-t0:.0f}s", stats, flush=True)
    os.makedirs("aso_out", exist_ok=True)
    json.dump(out, open(f"aso_out/bloom_{SHARD}.json", "w"), ensure_ascii=False)
print("done", stats)
