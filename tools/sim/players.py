"""Player-type economy simulation (polish loop, "bots of different levels").

Input: tools/sim/players_data.csv, printed by `bloomgen players 1 300 30` (CI: Core tests, players_to=300).
For every level it holds how many hints a player needs who knows the tricks up to a cap
(h1 last spot, h2 one-line confinement, h3 group confinement, h4 what-if).

The rules and prices below mirror the app (Player.finish, Meta, Store, Ads, WinOverlay). The player
behaviour (how often a guess works, when someone gives up) is an ASSUMPTION, not measured data:
the sim is for comparing player types and for finding walls, not for forecasting revenue.

Usage: python3 tools/sim/players.py [days=60] [players=300] > report.md
"""
import csv, os, random, statistics, sys

HERE = os.path.dirname(os.path.abspath(__file__))
rows = list(csv.DictReader(open(os.path.join(HERE, "players_data.csv"))))
LEVELS = {int(r["id"]): r for r in rows if r["PH"] == "PL"}
DAILIES = [r for r in rows if r["PH"] == "PD"]
MAXLV = max(LEVELS)


def level_row(lv):
    # Past the measured range the curve is flat: reuse the last 20 levels (same kinds by position).
    return LEVELS[lv] if lv <= MAXLV else LEVELS[MAXLV - 19 + (lv - (MAXLV - 19)) % 20]


def kind_of(lv):
    return "boss" if lv % 20 == 0 else "hard" if lv % 5 == 0 else "normal"


# ---- game economy (mirror of the Swift code) ----
COINS = {"normal": 20, "hard": 35, "boss": 60}
START = dict(coins=300, dew=15, hint=3, automark=2, magic=1)
PACK3 = {"hint": 450, "automark": 360, "magic": 750}
AD_CAPS = {"shop_coins": 3, "win_double": 5, "free_hint": 3, "free_automark": 2, "free_magic": 1, "keep_streak": 1}
DAILY_PRIZE = (150, 3)
RACE_PRIZE = {1: (500, 10, 1), 2: (300, 5, 1), 3: (180, 3, 0)}
GARDENS = [
    [[2, 4, 6], [3, 5, 7], [4, 6, 9], [3, 5, 7], [3, 4, 6], [5, 7, 10], [4, 6, 8], [5, 7, 10], [4, 6, 8], [6, 9, 12], [7, 10, 14], [4, 6, 8]],
    [[6, 9, 12], [7, 10, 14], [8, 11, 15], [7, 10, 13], [9, 13, 18], [6, 9, 12]],
    [[8, 11, 15], [9, 13, 17], [8, 12, 16], [7, 10, 14], [7, 10, 13], [9, 13, 18]],
    [[9, 13, 17], [10, 14, 19], [8, 11, 15], [8, 12, 16], [9, 13, 18], [8, 11, 15]],
    [[10, 14, 19], [11, 15, 20], [10, 14, 19], [9, 13, 17], [11, 16, 21], [9, 13, 17]],
]
IAP = {  # id: (usd, coins, dew, boosters of each kind)
    "starter": (1.99, 1500, 40, 3), "coins_s": (0.99, 600, 0, 0), "coins_m": (4.99, 3500, 0, 0),
    "coins_l": (9.99, 8000, 0, 0), "dew_s": (1.99, 0, 40, 0), "dew_m": (4.99, 0, 120, 0),
}


def streak_mult(s):
    return 2.0 if s >= 10 else 1.5 if s >= 6 else 1.25 if s >= 3 else 1.0


GOLD = [40, 40, 40, 40, 40]     # coins per star for the golden stage, by garden (the live game: 40 everywhere)
THEMES = []                     # optional cosmetic sink: prices of board themes / outfits (scenario only)


def garden_tasks():
    """Purchase order: three passes over each garden (stage 1 for all, then 2, then golden 3)."""
    out = []
    for gi, g in enumerate(GARDENS):
        for stage in range(3):
            for costs in g:
                out.append((gi, stage, costs[stage], costs[stage] * GOLD[gi] if stage == 2 else 0))
    return out


TASKS = garden_tasks()

# ---- player types (assumptions) ----
SKILL = {
    # cap(level): which tricks the player sees alone; guess: chance a blind try at a harder step works;
    # sec: seconds per ordinary step; patience: failed tries in one level before the session ends in anger.
    "novice":  dict(cap=lambda lv: 1 if lv < 30 else 2 if lv < 180 else 3, guess=0.40, sec=9.0, patience=5),
    "average": dict(cap=lambda lv: 2 if lv < 110 else 3, guess=0.50, sec=6.0, patience=7),
    "strong":  dict(cap=lambda lv: 3 if lv < 140 else 4, guess=0.65, sec=4.5, patience=9),
    "expert":  dict(cap=lambda lv: 4, guess=0.8, sec=3.5, patience=12),
}
TIME = {"little": 7, "medium": 20, "lots": 55}  # minutes a day
PERSONAS = [
    # name, skill, time, watches ads, payer
    ("Новичок, мало играет, без рекламы, не платит", "novice", "little", False, None),
    ("Новичок, средне, смотрит рекламу, не платит", "novice", "medium", True, None),
    ("Новичок, средне, реклама, мелкий плательщик", "novice", "medium", True, "small"),
    ("Средний, мало играет, без рекламы, не платит", "average", "little", False, None),
    ("Средний, средне, без рекламы, не платит", "average", "medium", False, None),
    ("Средний, средне, смотрит рекламу, не платит", "average", "medium", True, None),
    ("Средний, много играет, мелкий плательщик", "average", "lots", True, "small"),
    ("Средний, много играет, крупный плательщик", "average", "lots", False, "big"),
    ("Сильный, средне, без рекламы, не платит", "strong", "medium", False, None),
    ("Сильный, много играет, смотрит рекламу", "strong", "lots", True, None),
    ("Эксперт, много играет, без рекламы, не платит", "expert", "lots", False, None),
]


class Player:
    def __init__(self, skill, time, ads, payer, rng):
        self.sk, self.minutes, self.ads, self.payer, self.rng = SKILL[skill], TIME[time], ads, payer, rng
        self.coins, self.dew = START["coins"], START["dew"]
        self.b = {k: START[k] for k in ("hint", "automark", "magic")}
        self.level, self.streak, self.gstars, self.task, self.seeds = 1, 0, 0, 0, 0
        self.usd, self.bought, self.quit_day, self.quit_level = 0.0, [], None, None
        self.angry_days = 0
        self.themes = 0
        self.stat = dict(stars=[], hints_stock=0, hints_ad=0, hints_coins=0, magic=0, pain=0, first_pain=None,
                         coin_wall_days=0, earned={}, spent={}, minutes=[], ads=0, garden_done={}, first_buy=None,
                         three=0, levels_with_help=0, fails=0)
        self.first_pain_level = None

    def earn(self, what, n):
        self.coins += n; self.stat["earned"][what] = self.stat["earned"].get(what, 0) + n

    def spend(self, what, n):
        self.coins -= n; self.stat["spent"][what] = self.stat["spent"].get(what, 0) + n

    def buy(self, pack, day):
        usd, coins, dew, boosters = IAP[pack]
        self.usd += usd; self.coins += coins; self.dew += dew
        for k in self.b: self.b[k] += boosters
        self.bought.append((day, self.level, pack))
        if self.stat["first_buy"] is None: self.stat["first_buy"] = (day, self.level)

    def open_seed(self):
        r = self.rng.random()
        # Card: duplicates refund a little (about half the cards are duplicates over time).
        if self.rng.random() < 0.45: self.earn("семечки", 15 * (1 + (r > 0.55) + (r > 0.8) + (r > 0.92) + (r > 0.985)))
        k = self.rng.randrange(6)
        if k < 2: self.earn("семечки", 30 + self.rng.randrange(4) * 10)
        elif k == 2: self.b["hint"] += 1
        elif k == 3: self.b["automark"] += 1
        elif k == 4: self.dew += 2

    def want_help(self, day, adcount):
        """A hint for a stuck step: stock → ad → coins → money. Returns the source or None."""
        if self.b["hint"] > 0:
            self.b["hint"] -= 1; self.stat["hints_stock"] += 1; return "stock"
        if self.ads and adcount["free_hint"] < AD_CAPS["free_hint"]:
            adcount["free_hint"] += 1; self.stat["hints_ad"] += 1; self.stat["ads"] += 1; return "ad"
        if self.b["magic"] > 0:
            self.b["magic"] -= 1; self.stat["magic"] += 1; return "magic"
        # Coins: only if the garden is not waiting for them (players protect their golden stage money).
        if self.coins >= PACK3["hint"] + self.coin_reserve():
            self.spend("подсказки", PACK3["hint"]); self.b["hint"] += 2; self.stat["hints_coins"] += 1; return "coins"
        # This is the moment a reason to pay appears.
        self.stat["pain"] += 1
        if self.stat["first_pain"] is None: self.stat["first_pain"] = (day, self.level)
        if self.payer == "small" and "starter" not in [p for _, _, p in self.bought] and self.level >= 10:
            self.buy("starter", day); self.b["hint"] -= 1; self.stat["hints_stock"] += 1; return "iap"
        if self.payer == "small" and (not self.bought or day - self.bought[-1][0] >= 14):
            self.buy("coins_s", day)
        if self.payer == "big" and "starter" not in [p for _, _, p in self.bought]:
            self.buy("starter", day); self.b["hint"] -= 1; self.stat["hints_stock"] += 1; return "iap"
        if self.payer == "big":
            self.buy("coins_m", day)
        if self.coins >= PACK3["hint"]:
            self.spend("подсказки", PACK3["hint"]); self.b["hint"] += 2; self.stat["hints_coins"] += 1; return "coins"
        return None

    def coin_reserve(self):
        if self.task >= len(TASKS): return 0
        return TASKS[self.task][3]

    def garden(self, day):
        while self.task < len(TASKS):
            gi, stage, stars, coins = TASKS[self.task]
            if self.gstars < stars: return
            if self.coins < coins:
                self.wall_today = True
                if self.payer == "big": self.buy("coins_m", day); continue
                return
            self.gstars -= stars
            if coins: self.spend("золотая ступень сада", coins)
            self.task += 1
            if self.task == len(TASKS) or TASKS[self.task][0] != gi: self.stat["garden_done"][gi] = day
        while self.gstars >= 25:
            self.gstars -= 25; self.open_seed(); self.earn("звёзды после садов", 100)

    def play_level(self, lv, row, day, adcount, daily=False):
        """Returns (minutes, stars, hints, mistakes, fails)."""
        sk = self.sk
        cap = sk["cap"](self.level)
        need = int(row["h%d" % cap])
        gap = max(1, int(row["hardest"]) - cap)
        secs = int(row["steps"]) * sk["sec"] * (1.0 + 0.04 * int(row["size"]))
        hints = mistakes = fails = 0
        for _ in range(need):
            tries = 0
            while True:
                secs += 40
                if self.rng.random() < sk["guess"] / gap: break          # found it alone
                tries += 1; fails += 1
                if self.rng.random() < 0.6: mistakes += 1                # a wrong flower was planted
                if tries >= 2:                                             # asks for help after two failed tries
                    src = self.want_help(day, adcount)
                    if src:
                        hints += 1; secs += 15 + (30 if src == "ad" else 0); break
                    if tries >= 6: break                                   # brute force finally works
        stars = 3 if hints == 0 and mistakes <= 1 else 2 if hints <= 1 and mistakes <= 3 else 1
        return secs / 60, stars, hints, mistakes, fails

    def day(self, day):
        if self.quit_day is not None: return
        adcount = {k: 0 for k in AD_CAPS}
        left = self.minutes * self.rng.uniform(0.6, 1.4)
        used, wins, angry = 0.0, 0, False
        self.wall_today = False
        # Daily puzzle first (from level 10), as most players do.
        if self.level >= 10 and left > 4 and self.rng.random() < (0.5 if self.minutes < 10 else 0.9):
            m, st, h, mi, f = self.play_level(0, DAILIES[day % len(DAILIES)], day, adcount, daily=True)
            used += m; self.earn("ежедневная", DAILY_PRIZE[0]); self.dew += DAILY_PRIZE[1]
        race = self.level >= 8
        while used < left:
            lv = self.level; row = level_row(lv); kind = kind_of(lv)
            m, stars, hints, mistakes, fails = self.play_level(lv, row, day, adcount)
            used += m
            self.stat["fails"] += fails
            self.stat["stars"].append(stars); self.stat["three"] += stars == 3
            if hints: self.stat["levels_with_help"] += 1
            self.gstars += stars * (2 if kind == "boss" else 1)
            lost = 0
            if mistakes == 0 and hints == 0: self.streak += 1
            else:
                if self.streak >= 3: lost = self.streak
                self.streak = 0
            if lost >= 6:   # worth keeping: ad first, then dew
                if self.ads and adcount["keep_streak"] < 1: adcount["keep_streak"] += 1; self.streak = lost; self.stat["ads"] += 1
                elif self.dew >= 10: self.dew -= 10; self.streak = lost
            coins = round((COINS[kind] + 5 * stars) * streak_mult(self.streak))
            self.earn("уровни", coins)
            if self.ads and adcount["win_double"] < AD_CAPS["win_double"] and coins >= 40:
                adcount["win_double"] += 1; self.earn("реклама ×2", coins); self.stat["ads"] += 1
            if lv % 4 == 0: self.open_seed()
            self.level += 1; wins += 1
            self.garden(day)
            if fails >= self.sk["patience"]:
                angry = True; break            # closes the game for today
        if self.ads:
            while adcount["shop_coins"] < AD_CAPS["shop_coins"] and self.wall_today:
                adcount["shop_coins"] += 1; self.earn("реклама в магазине", 50); self.stat["ads"] += 1
        if race and wins:
            # Bots finish at 14–18 h, 20–24 h, and two never do; the player needs 10 wins in the day.
            place = 1 if wins >= 10 else 3 if wins >= 8 else 4 if wins >= 6 else 5
            c, d, s = RACE_PRIZE.get(place, (80, 0, 0))
            self.earn("гонка", c); self.dew += d
            for _ in range(s): self.open_seed()
        self.garden(day)
        # Cosmetics are bought only from spare money (never before the garden or the next hint pack).
        while self.themes < len(THEMES) and self.coins >= THEMES[self.themes] + self.coin_reserve() + PACK3["hint"]:
            self.spend("темы и наряды", THEMES[self.themes]); self.themes += 1
        if self.wall_today: self.stat["coin_wall_days"] += 1
        self.stat["minutes"].append(used)
        # Churn from frustration only (assumption): three angry days in a row and the player is gone.
        self.angry_days = self.angry_days + 1 if angry else 0
        if self.angry_days >= 3: self.quit_day, self.quit_level = day, self.level


def med(xs):
    xs = [x for x in xs if x is not None]
    return statistics.median(xs) if xs else None


def run(days=60, n=300, title=""):
    marks = [d for d in (1, 3, 7, 14, 30, 60, 90) if d <= days]
    summary = []
    print("# Bloomplot: боты по типам игроков, %d дней, по %d игроков на тип%s\n" % (days, n, title))
    print("Правила и цены взяты из кода игры. Поведение (как часто угадывает, когда злится) — допущение, не замер.\n")
    for name, skill, time, ads, payer in PERSONAS:
        ps = []
        for i in range(n):
            p = Player(skill, time, ads, payer, random.Random(sum(map(ord, name)) * 1000 + i))
            p.level_at = {}
            for d in range(1, days + 1):
                p.day(d)
                if d in marks: p.level_at[d] = p.level
            ps.append(p)
        summary.append((name, med([p.level_at[days] for p in ps]), med([p.coins for p in ps]),
                        sum(p.stat["coin_wall_days"] for p in ps) / n, sum(p.stat["pain"] for p in ps) / n,
                        max([gi + 1 for gi in range(len(GARDENS)) if sum(gi in p.stat["garden_done"] for p in ps) > n / 2] or [0]),
                        sum(p.usd for p in ps) / n, sum(p.themes for p in ps) / n))
        print("## " + name)
        print("- Уровень к дню " + ", ".join("%d: **%d**" % (d, med([p.level_at[d] for p in ps])) for d in marks))
        st = [s for p in ps for s in p.stat["stars"]]
        print("- Звёзды: в среднем %.2f, на 3★ пройдено %d%% уровней, с подсказкой %d%%" % (
            sum(st) / len(st), 100 * sum(p.stat["three"] for p in ps) / len(st), 100 * sum(p.stat["levels_with_help"] for p in ps) / len(st)))
        tot = lambda k: sum(p.stat[k] for p in ps) / n
        print("- Подсказки за %d дней: из запаса %.0f, за рекламу %.0f, лейка %.0f, куплено за монеты %.0f; реклам всего %.0f (%.1f в день)" % (
            days, tot("hints_stock"), tot("hints_ad"), tot("magic"), tot("hints_coins") * 3, tot("ads"), tot("ads") / days))
        fp = [p.stat["first_pain"] for p in ps if p.stat["first_pain"]]
        print("- Застрял без подсказок (повод заплатить): у %d%% игроков, впервые день %s, уровень %s; таких моментов %.1f на игрока" % (
            100 * len(fp) / n, med([x[0] for x in fp]), med([x[1] for x in fp]), tot("pain")))
        q = [p for p in ps if p.quit_day]
        print("- Ушли от злости (3 дня подряд бросали уровень): %d%%, медиана: день %s, уровень %s" % (
            100 * len(q) / n, med([p.quit_day for p in q]), med([p.quit_level for p in q])))
        for label, key in (("Заработано", "earned"), ("Потрачено", "spent")):
            keys = sorted({k for p in ps for k in p.stat[key]})
            parts = ["%s %d" % (k, sum(p.stat[key].get(k, 0) for p in ps) / n) for k in keys]
            print("- %s монет: %s" % (label, ", ".join(parts) or "0"))
        print("- Монет на руках в конце: %d, росы: %d, дней «звёзды есть, монет на золото нет»: %.1f" % (
            med([p.coins for p in ps]), med([p.dew for p in ps]), tot("coin_wall_days")))
        gd = []
        for gi in range(len(GARDENS)):
            done = [p.stat["garden_done"].get(gi) for p in ps]
            share = 100 * sum(x is not None for x in done) / n
            if share > 0: gd.append("%d-й сад: %d%% игроков, день %s" % (gi + 1, share, med(done)))
        print("- Сады готовы: " + ("; ".join(gd) or "ни одного"))
        if payer:
            fb = [p.stat["first_buy"] for p in ps if p.stat["first_buy"]]
            print("- Платит: в среднем $%.2f за %d дней, первая покупка день %s, уровень %s; покупок %.1f" % (
                sum(p.usd for p in ps) / n, days, med([x[0] for x in fb]), med([x[1] for x in fb]), sum(len(p.bought) for p in ps) / n))
        print("- Минут в день: %.0f\n" % (sum(sum(p.stat["minutes"]) for p in ps) / max(1, sum(len(p.stat["minutes"]) for p in ps))))
    print("## Сводка\n")
    print("| Тип игрока | Уровень к концу | Монет на руках | Дней без монет на золото | Застрял без подсказок, раз | Садов готово | $ | Тем куплено |")
    print("|---|---|---|---|---|---|---|---|")
    for r in summary: print("| %s | %d | %d | %.1f | %.1f | %d | %.2f | %.1f |" % r)


if __name__ == "__main__":
    # Scenario (optional 3rd argument): "gold=40,60,80,100,120 themes=1500,2500,4000" changes the prices under test.
    title = ""
    for part in (sys.argv[3].split() if len(sys.argv) > 3 else []):
        k, v = part.split("=")
        if k == "gold": GOLD[:] = [int(x) for x in v.split(",")]
        if k == "themes": THEMES[:] = [int(x) for x in v.split(",")]
        title = " (сценарий: %s)" % sys.argv[3]
    TASKS[:] = garden_tasks()
    run(int(sys.argv[1]) if len(sys.argv) > 1 else 60, int(sys.argv[2]) if len(sys.argv) > 2 else 300, title)
