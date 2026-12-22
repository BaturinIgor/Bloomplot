"""The economy sim (players.py) repeats numbers that live in the Swift code. This check fails when
they drift apart, so a balance report is never about a game that no longer exists.
Usage: python3 tools/sim/check_constants.py"""
import os, re, sys
here = os.path.dirname(os.path.abspath(__file__)); root = os.path.dirname(os.path.dirname(here))
sys.path.insert(0, here); sys.dont_write_bytecode = True
import players as P
read = lambda rel: open(os.path.join(root, rel), encoding="utf-8").read()
rc, meta, player, prog = read("App/Sources/RC.swift"), read("App/Sources/Meta.swift"), read("Sources/BloomCore/PlayerData.swift"), read("Sources/BloomCore/Progression.swift")
config = read("Sources/BloomCore/Config.swift")
bad = []
def same(what, sim, game):
    if sim != game: bad.append(f"{what}: sim {sim} != game {game}")
def rcv(key):
    m = re.search(r'"%s": "([^"]*)"' % key, rc)
    if not m: bad.append(f"RC default {key} not found"); return ""
    return m.group(1)
ints = lambda t: [int(x) for x in t.split(",") if x]
for k in P.AD_CAPS: same("ad cap " + k, P.AD_CAPS[k], int(rcv("cap_" + k) or -1))
same("daily prize", P.DAILY_PRIZE, (int(rcv("daily_coins") or -1), int(rcv("daily_dew") or -1)))
same("race coins", P.X["race_coins"], ints(rcv("race_coins")))
same("race dew", P.X["race_dew"], ints(rcv("race_dew")))
same("gold per star", P.GOLD, ints(rcv("gold_per_star")))
for k in ("hint", "automark", "magic"): same("pack of 3 " + k, P.PACK3[k], 3 * int(rcv("price_" + k) or -1))
m = re.search(r"case \.normal: (\d+); case \.hard: (\d+); case \.boss: (\d+)", prog)
same("level coins", [P.COINS["normal"], P.COINS["hard"], P.COINS["boss"]], [int(x) for x in m.groups()] if m else None)
same("start coins", P.START["coins"], int(re.search(r"var coins = (\d+)", player).group(1)))
same("start dew", P.START["dew"], int(re.search(r"var dew = (\d+)", player).group(1)))
m = re.search(r'public var boosters: \[String: Int\] = \["hint": (\d+), "automark": (\d+), "magic": (\d+)\]', player)
same("start boosters", [P.START["hint"], P.START["automark"], P.START["magic"]], [int(x) for x in m.groups()] if m else None)
# Gardens: every `static let <name>: [Decor] = [ ... ]` block, in file order, with its star costs.
gardens = [[ints(c.replace(" ", "")) for c in re.findall(r"costs: \[([\d, ]+)\]", block)]
           for block in re.findall(r"static let \w+: \[Decor\] = \[(.*?)\n    \]", meta, re.S)]
same("garden star costs", P.GARDENS, gardens)
m = re.search(r"\[1\.0, 1\.0, ([\d.]+), ([\d.]+), ([\d.]+)\]", meta)
same("streak multipliers", P.X["streak"], [float(x) for x in m.groups()] if m else None)
m = re.search(r"starChestCoins = (\d+)", config)
same("star chest coins", P.X["chest_coins"], int(m.group(1)) if m else None)
if bad:
    print("\n".join(bad)); sys.exit(1)
print("ok: sim constants match the game (%d gardens, %d objects)" % (len(gardens), sum(map(len, gardens))))
