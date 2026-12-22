import json, re, sys, os, importlib.util
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from data_a import L as A
from data_b import L as B
from data_c import L as C
ORDER=["en-US","en-GB","ru","de-DE","fr-FR","es-ES","es-MX","it","pt-BR","nl-NL","pl","tr","uk","sv","ja","ko","zh-Hans","zh-Hant","ar-SA","th","vi","id","hi","ms"]
ALL={**A,**B,**C}
# Round 6: fields rebuilt from real search hints per country lie over the first texts.
OVER=json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)),"keywords_r6.json"),encoding="utf-8"))
for k,v in OVER.items():
    if not k.startswith("_"): ALL[k]={**ALL[k],**v}
# Descriptions live in descriptions.json (round 7: a rebuild put the first drafts back over the live texts).
DESC=json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)),"descriptions.json"),encoding="utf-8"))
for k,v in DESC.items():
    if not k.startswith("_"): ALL[k]={**ALL[k],**v}
STALE=["a forgotten garden back to life. Restore 12"]   # the one-garden draft must never ship again
assert set(ALL)==set(ORDER), set(ORDER)^set(ALL)
LIM={"name":30,"subtitle":30,"promotional_text":170,"description":4000,"keywords_chars":100}
facts={
 "genre":"Queens / Star Battle style logic puzzle in a cozy garden",
 "rules":"one flower per row, column and colored bed; flowers never touch, even diagonally; tap = pebble, tap again = sprout",
 "puzzles":"every puzzle has exactly one solution, solvable by logic without guessing; boards 5x5 to 10x10",
 "twists":["stones","golden sprout","two-per-row boss beds"],
 "tools":["hints","undo","auto-pebbles booster","magic watering can booster"],
 "meta":"hedgehog gardener; restore one cottage home garden with stars: 12 objects x 3 upgrade stages; levels travel through 5 garden zones as backdrops (cottage, Japanese, desert, tropical, moonlight); level map",
 "collection":"mystery seed every 4th level; 54 flower cards in 6 albums x 9 with rarities; no-mistake streak multiplier",
 "social":"daily puzzle; 24-hour flower race vs 4 gardeners (animal friends: bunny, fox, owl and others), goal 10 steps; Game Center leaderboard",
 "tech":"offline play; iCloud save; 22 languages",
 "monetization":"free; optional IAP (coin packs, dew packs, starter pack); mystery seeds earned only by playing, never sold; rewarded ads only; no forced interstitials; no subscriptions",
 "bundle_id":"com.dawnwell.bloomplot"}
out={"app":"Bloomplot","version":"1.0.0","updated":"2026-12-17","limits":LIM,"placeholders":[],
 "support_email":"dawnwell.app+bloomplot@gmail.com","support_url":"https://baturinigor.github.io/bloomplot/",
 "privacy_url":"https://baturinigor.github.io/bloomplot/privacy.html","facts":facts,"locales":{}}
BAN=["linkedin","meowdoku","queens game"]
def toks(s): return [t for t in re.split(r"[\s:·・,&×\-\"'«»„“()!?.。、：]+", s.lower()) if t]
errs=[]
rows=[]
for k in ORDER:
    d=ALL[k]; e={f:d[f] for f in ["language","name","subtitle","promotional_text","description","keywords"]}
    out["locales"][k]=e
    n,s,p,desc,kw=e["name"],e["subtitle"],e["promotional_text"],e["description"],e["keywords"]
    kb=len(kw)   # App Store Connect counts characters, not bytes (its own error text says so)
    if not n.startswith("Bloomplot"): errs.append((k,"name prefix"))
    for f,v,l in [("name",n,30),("subtitle",s,30),("promo",p,170),("desc",desc,4000)]:
        if len(v)>l: errs.append((k,f,len(v)))
    if kb>100: errs.append((k,"kw chars",kb))
    if ", " in kw or " ," in kw: errs.append((k,"kw space"))
    kws=kw.split(",")
    if len(set(kws))!=len(kws): errs.append((k,"dup kw"))
    nt=set(toks(n+" "+s))
    for w in kws:
        if w.lower() in nt: errs.append((k,"kw in name/sub",w))
        if re.search(r"[\u3040-\u30ff\u4e00-\u9fff\uac00-\ud7af\u0e00-\u0e7f]",w) and w in (n+s): errs.append((k,"kw substr name/sub",w))
        if w.endswith("s") and w[:-1] in kws: errs.append((k,"plural dup",w))
    blob=(n+s+kw+p+desc).lower()
    for b in BAN:
        if b in blob: errs.append((k,"banned",b))
    if "\n\n" not in desc: errs.append((k,"desc structure"))
    for b in STALE:
        if b in desc: errs.append((k,"stale description"))
    rows.append((k,len(n),len(s),kb,len(p),len(desc)))
print(f"{'locale':8} {'name':>4} {'sub':>4} {'kwC':>4} {'promo':>5} {'desc':>5}")
for r in rows: print(f"{r[0]:8} {r[1]:4} {r[2]:4} {r[3]:4} {r[4]:5} {r[5]:5}")
print("ERRORS:" , errs if errs else "none")
if "--check" in sys.argv: sys.exit(1 if errs else 0)
if not errs or "--force" in sys.argv:
    json.dump(out,open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'l10n', 'appstore_metadata.json'),"w"),ensure_ascii=False,indent=2)
    print("written")
