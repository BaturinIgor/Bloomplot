"""Player-type economy simulation (polish loop, "bots of different levels").

Input: tools/sim/players_data.csv, printed by `bloomgen players 1 300 30` (CI: Core tests, players_to=300).
For every level it holds how many hints a player needs who knows the tricks up to a cap
(h1 last spot, h2 one-line confinement, h3 group confinement, h4 what-if).

The rules and prices mirror the app (Player.finish, Meta, Store, Ads, WinOverlay, RC defaults);
tools/sim/check_constants.py fails CI when they drift apart. The player behaviour (how often a guess
works, how often people come back) is an ASSUMPTION, not measured data: the sim compares player
types and finds walls and piles of unused coins. It does not forecast revenue.

Usage: python3 tools/sim/players.py [days=60] [players=300] ["scenario"] > report.md
Scenario = space-separated key=value pairs over X below, e.g.
  "habits=real saver=true gold=40,45,50,60,70 garden_gift=500,800,1200,1600,2000 garden_gift_dew=15
   race_dew=5,3,2,0 chest_coins=50 sinks=1500,2500,4000"
habits=ideal is the old tireless player (plays every day, never slips); habits=real plays like people do
(round 6 audit by the simulation reviewer): careless slips, skipped dailies and races, time lost on screens.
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
    a, b, c = X["streak"]
    return c if s >= 10 else b if s >= 6 else a if s >= 3 else 1.0


GOLD = [40, 40, 40, 40, 40]     # coins per star for the golden stage, by garden (the live game: 40 everywhere)

# ---- scenario (what is being tested) and habits (how people play) ----
X = dict(
    # economy levers (defaults = the live game)
    race_coins=[500, 300, 180, 80], race_dew=[10, 5, 3, 0], race_zero_pays=False,
    streak=[1.25, 1.5, 2.0],
    chest_coins=100,          # coins in the star chest after the last garden (25 stars)
    garden_gift=[], garden_gift_dew=0,   # coins / dew for finishing garden N (not in the live game)
    sinks=[],                 # optional purchases (cards, guests, skins), bought in this order from spare coins
    dew_gold=0,               # coins one dew covers when short for a golden stage, up to 40 % of the price (0 = off)
    event_mult=1,             # daily prize multiplier (2 in the event window)
    week_prize=True,          # 7th daily in a row: a seed + 10 dew
    dew_magic=True,           # out of hints: 15 dew buys 3 watering cans before coins are spent
    daily_double=True,        # ad watchers double the daily prize
    # spending policy
    saver=False,              # True: keeps the rest of this garden's golden price before optional purchases
    # habits
    slip=0.0,                 # chance per level of a careless flower in a visible conflict (1 mistake, streak lost)
    wrong_guess=0.6,          # chance a failed try leaves a counted mistake
    p_daily=None,             # share of days the daily is played (None: 0.5 for short sessions, 0.9 otherwise)
    p_race=1.0,               # share of days the race is started and claimed
    overhead=0,               # seconds per level outside the board (win screen, garden, ads)
    retention=False,          # True: players leave by a retention curve, and skip days
)
HABITS = {
    "ideal": dict(slip=0.0, wrong_guess=0.6, p_daily=None, p_race=1.0, overhead=0, retention=False),
    "real": dict(slip=0.15, wrong_guess=0.35, p_daily=0.6, p_race=0.5, overhead=25, retention=False),
    "churn": dict(slip=0.15, wrong_guess=0.35, p_daily=0.6, p_race=0.5, overhead=25, retention=True),
}


def survive(day, time):
    """Share of installs still playing on a day (assumption: casual puzzle, D1 42 %, D7 13 %, D30 5 %);
    people who play a lot stay longer."""
    k = {"little": 0.8, "medium": 1.0, "lots": 1.5}[time]
    return min(1.0, 0.42 * k * day ** -0.62) if day >= 1 else 1.0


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
    # name, skill, time, watches ads, payer, share of installs (assumption; sums to 100)
    ("Новичок, мало играет, без рекламы, не платит", "novice", "little", False, None, 22),
    ("Новичок, средне, смотрит рекламу, не платит", "novice", "medium", True, None, 16),
    ("Новичок, средне, реклама, мелкий плательщик", "novice", "medium", True, "small", 1.5),
    ("Средний, мало играет, без рекламы, не платит", "average", "little", False, None, 18),
    ("Средний, средне, без рекламы, не платит", "average", "medium", False, None, 12),
    ("Средний, средне, смотрит рекламу, не платит", "average", "medium", True, None, 14),
    ("Средний, много играет, мелкий плательщик", "average", "lots", True, "small", 1.5),
    ("Средний, много играет, крупный плательщик", "average", "lots", False, "big", 0.5),
    ("Сильный, средне, без рекламы, не платит", "strong", "medium", False, None, 8),
    ("Сильный, много играет, смотрит рекламу", "strong", "lots", True, None, 4.5),
    ("Эксперт, много играет, без рекламы, не платит", "expert", "lots", False, None, 2),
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
        self.time, self.dailyrun, self.dew_spent, self.active_days = time, 0, {}, 0
        # Day the player leaves for good (retention habits only): inverse of the survival curve.
        self.leave_day = None
        if X["retention"]:
            u, d = rng.random(), 1
            while d < 400 and survive(d, time) > u: d += 1
            self.leave_day = d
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
        if X["dew_magic"] and self.dew >= 15 + 10:        # keeps 10 dew to save a streak
            self.dew -= 15; self.b["magic"] += 2; self.stat["magic"] += 1
            self.dew_spent["лейка"] = self.dew_spent.get("лейка", 0) + 15; return "magic"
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
        """Coins the player will not touch: the next golden stage, or (saver) the whole rest of this garden."""
        if self.task >= len(TASKS): return 0
        if X["saver"]:
            gi = TASKS[self.task][0]
            return sum(t[3] for t in TASKS[self.task:] if t[0] == gi)
        return TASKS[self.task][3]

    def garden(self, day):
        while self.task < len(TASKS):
            gi, stage, stars, coins = TASKS[self.task]
            if self.gstars < stars: return
            if self.coins < coins:
                short = coins - self.coins
                if X["dew_gold"] and short <= 0.4 * coins and self.dew - 10 >= -(-short // X["dew_gold"]):
                    d = -(-short // X["dew_gold"]); self.dew -= d; self.coins += d * X["dew_gold"]
                    self.dew_spent["золото"] = self.dew_spent.get("золото", 0) + d; continue
                self.wall_today = True
                if self.payer == "big": self.buy("coins_m", day); continue
                return
            self.gstars -= stars
            if coins: self.spend("золотая ступень сада", coins)
            self.task += 1
            if self.task == len(TASKS) or TASKS[self.task][0] != gi:
                self.stat["garden_done"][gi] = day
                if X["garden_gift"]: self.earn("подарок за сад", X["garden_gift"][gi]); self.dew += X["garden_gift_dew"]
        while self.gstars >= 25:
            self.gstars -= 25; self.open_seed(); self.earn("звёзды после садов", X["chest_coins"])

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
                if self.rng.random() < X["wrong_guess"]: mistakes += 1   # the wrong flower stood in a visible conflict
                if tries >= 2:                                             # asks for help after two failed tries
                    src = self.want_help(day, adcount)
                    if src:
                        hints += 1; secs += 15 + (30 if src == "ad" else 0); break
                    if tries >= 6: break                                   # brute force finally works
        if X["slip"] and self.rng.random() < X["slip"]:                    # carelessness happens at every skill
            mistakes += 1 + (self.rng.random() < 0.25)
        secs += X["overhead"]
        stars = 3 if hints == 0 and mistakes <= 1 else 2 if hints <= 1 and mistakes <= 3 else 1
        return secs / 60, stars, hints, mistakes, fails

    def day(self, day):
        if self.quit_day is not None: return
        if self.leave_day is not None:
            if day >= self.leave_day: self.quit_day, self.quit_level = day, self.level; self.left_by_curve = True; return
            # Between sessions people skip days: more often the closer they are to leaving.
            if day > 2 and self.rng.random() < 0.35 * day / self.leave_day: self.dailyrun = 0; return
        self.active_days += 1
        adcount = {k: 0 for k in AD_CAPS}
        left = self.minutes * self.rng.uniform(0.6, 1.4)
        used, wins, angry = 0.0, 0, False
        self.wall_today = False
        # Daily puzzle first (from level 10), as most players do.
        pd = X["p_daily"] if X["p_daily"] is not None else (0.5 if self.minutes < 10 else 0.9)
        if self.level >= 10 and left > 4 and self.rng.random() < pd:
            m, st, h, mi, f = self.play_level(0, DAILIES[day % len(DAILIES)], day, adcount, daily=True)
            c, d = DAILY_PRIZE[0] * X["event_mult"], DAILY_PRIZE[1] * X["event_mult"]
            used += m; self.earn("ежедневная", c); self.dew += d
            if self.ads and X["daily_double"]: self.earn("реклама ×2", c); self.stat["ads"] += 1
            self.dailyrun += 1
            if X["week_prize"] and self.dailyrun % 7 == 0: self.open_seed(); self.dew += 10
        elif self.level >= 10: self.dailyrun = 0
        race = self.level >= 8 and self.rng.random() < X["p_race"]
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
                elif self.dew >= 10: self.dew -= 10; self.streak = lost; self.dew_spent["серия"] = self.dew_spent.get("серия", 0) + 10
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
        if race and (wins or X["race_zero_pays"]):
            # Bots finish at 14–18 h, 20–24 h, and two never do; the player needs 10 wins in the day.
            place = 1 if wins >= 10 else 3 if wins >= 8 else 4
            self.earn("гонка", X["race_coins"][place - 1]); self.dew += X["race_dew"][place - 1]
            if place <= 2: self.open_seed()
        self.garden(day)
        # Optional purchases come from spare money only (never before the garden reserve or the next hint pack).
        while self.themes < len(X["sinks"]) and self.coins >= X["sinks"][self.themes] + self.coin_reserve() + PACK3["hint"]:
            self.spend("необязательные покупки", X["sinks"][self.themes]); self.themes += 1
        if self.wall_today: self.stat["coin_wall_days"] += 1
        self.stat["minutes"].append(used)
        # Churn from frustration only (assumption): three angry days in a row and the player is gone.
        self.angry_days = self.angry_days + 1 if angry else 0
        if self.angry_days >= 3: self.quit_day, self.quit_level = day, self.level


def med(xs):
    xs = [x for x in xs if x is not None]
    return statistics.median(xs) if xs else None


def run(days=60, n=300, title=""):
    marks = sorted({d for d in (1, 3, 7, 14, 30, 60, 90, 120) if d <= days} | {days})
    summary, avg = [], dict(usd=0.0, ads=0.0, coins=0.0, alive=0.0)
    print("# Bloomplot: боты по типам игроков, %d дней, по %d игроков на тип%s\n" % (days, n, title))
    print("Правила и цены взяты из кода игры. Поведение (как часто угадывает, как часто заходит) — допущение, не замер.\n")
    for name, skill, time, ads, payer, weight in PERSONAS:
        ps = []
        for i in range(n):
            p = Player(skill, time, ads, payer, random.Random(sum(map(ord, name)) * 1000 + i))
            p.level_at = {}
            for d in range(1, days + 1):
                p.day(d)
                if d in marks: p.level_at[d] = p.level
            ps.append(p)
        alive = [p for p in ps if p.quit_day is None] or ps
        summary.append((name, med([p.level_at[days] for p in alive]), med([p.coins for p in alive]), med([p.dew for p in alive]),
                        sum(p.stat["coin_wall_days"] for p in alive) / len(alive), sum(p.stat["pain"] for p in alive) / len(alive),
                        max([gi + 1 for gi in range(len(GARDENS)) if sum(gi in p.stat["garden_done"] for p in alive) > len(alive) / 2] or [0]),
                        sum(p.usd for p in ps) / n, sum(p.themes for p in alive) / len(alive)))
        w = weight / 100
        avg["usd"] += w * sum(p.usd for p in ps) / n; avg["ads"] += w * sum(p.stat["ads"] for p in ps) / n
        avg["coins"] += w * med([p.coins for p in alive]); avg["alive"] += w * sum(p.quit_day is None for p in ps) / n
        print("## " + name)
        print("- Уровень к дню " + ", ".join("%d: **%d**" % (d, med([p.level_at[d] for p in alive])) for d in marks))
        st = [s for p in ps for s in p.stat["stars"]] or [0]
        print("- Звёзды: в среднем %.2f, на 3★ пройдено %d%% уровней, с подсказкой %d%%" % (
            sum(st) / len(st), 100 * sum(p.stat["three"] for p in ps) / len(st), 100 * sum(p.stat["levels_with_help"] for p in ps) / len(st)))
        tot = lambda k: sum(p.stat[k] for p in ps) / n
        act = max(1.0, sum(p.active_days for p in ps) / n)
        print("- Подсказки за %d дней: из запаса %.0f, за рекламу %.0f, лейка %.0f, куплено за монеты %.0f; реклам всего %.0f (%.1f в активный день)" % (
            days, tot("hints_stock"), tot("hints_ad"), tot("magic"), tot("hints_coins") * 3, tot("ads"), tot("ads") / act))
        fp = [p.stat["first_pain"] for p in ps if p.stat["first_pain"]]
        print("- Застрял без подсказок (повод заплатить): у %d%% игроков, впервые день %s, уровень %s; таких моментов %.1f на игрока" % (
            100 * len(fp) / n, med([x[0] for x in fp]), med([x[1] for x in fp]), tot("pain")))
        q = [p for p in ps if p.quit_day and not getattr(p, "left_by_curve", False)]
        print("- Ушли от злости (3 дня подряд бросали уровень): %d%%, медиана: день %s, уровень %s" % (
            100 * len(q) / n, med([p.quit_day for p in q]), med([p.quit_level for p in q])))
        if X["retention"]:
            print("- Остались к дню %d (кривая удержания, допущение): %d%%, активных дней на игрока %.1f" % (
                days, 100 * sum(p.quit_day is None for p in ps) / n, act))
        for label, key in (("Заработано", "earned"), ("Потрачено", "spent")):
            keys = sorted({k for p in alive for k in p.stat[key]})
            parts = ["%s %d" % (k, sum(p.stat[key].get(k, 0) for p in alive) / len(alive)) for k in keys]
            print("- %s монет: %s" % (label, ", ".join(parts) or "0"))
        dk = sorted({k for p in alive for k in p.dew_spent})
        print("- Монет на руках в конце: %d, росы: %d (потрачено росы: %s), дней «звёзды есть, монет на золото нет»: %.1f" % (
            med([p.coins for p in alive]), med([p.dew for p in alive]),
            ", ".join("%s %d" % (k, sum(p.dew_spent.get(k, 0) for p in alive) / len(alive)) for k in dk) or "0", summary[-1][4]))
        gd = []
        for gi in range(len(GARDENS)):
            done = [p.stat["garden_done"].get(gi) for p in alive]
            share = 100 * sum(x is not None for x in done) / len(alive)
            if share > 0: gd.append("%d-й сад: %d%% игроков, день %s" % (gi + 1, share, med(done)))
        print("- Сады готовы: " + ("; ".join(gd) or "ни одного"))
        if payer:
            fb = [p.stat["first_buy"] for p in ps if p.stat["first_buy"]]
            print("- Платит (правило бота, не прогноз): в среднем $%.2f за %d дней, первая покупка день %s, уровень %s; покупок %.1f" % (
                sum(p.usd for p in ps) / n, days, med([x[0] for x in fb]), med([x[1] for x in fb]), sum(len(p.bought) for p in ps) / n))
        print("- Минут в активный день: %.0f\n" % (sum(sum(p.stat["minutes"]) for p in ps) / max(1, sum(len(p.stat["minutes"]) for p in ps))))
    print("## Сводка\n")
    print("| Тип игрока | Доля, %% | Уровень к концу | Монет на руках | Росы | Дней без монет на золото | Застрял без подсказок, раз | Садов готово | $ | Необязательных покупок (из %d) |" % len(X["sinks"]))
    print("|---|---|---|---|---|---|---|---|---|---|")
    for r, per in zip(summary, PERSONAS): print("| %s | %s | %d | %d | %d | %.1f | %.1f | %d | %.2f | %.1f |" % ((r[0], per[5]) + r[1:]))
    print("\nВ среднем на установку (по долям типов; доли — допущение): реклам %.1f за %d дней, монет на руках у оставшихся %d%s." % (
        avg["ads"], days, avg["coins"], (", остались к дню %d: %d%%" % (days, 100 * avg["alive"])) if X["retention"] else ""))
    print("Колонка «$» показывает, как часто бот упирается в правило «заплатить», а не сколько заплатят люди.")


def parse(text):
    """key=value pairs: a number, true/false, or a comma list of numbers. `habits=` loads a preset."""
    for part in text.split():
        k, v = part.split("=", 1)
        if k == "habits": X.update(HABITS[v]); continue
        if k == "gold": GOLD[:] = [int(x) for x in v.split(",")]; continue
        if k not in X: sys.exit("unknown scenario key: " + k)
        if v in ("true", "false"): X[k] = v == "true"
        elif "," in v or isinstance(X[k], list): X[k] = [float(x) if "." in x else int(x) for x in v.split(",") if x]
        else: X[k] = float(v) if "." in v else int(v)
    TASKS[:] = garden_tasks()


if __name__ == "__main__":
    scenario = sys.argv[3] if len(sys.argv) > 3 else ""
    parse(scenario)
    run(int(sys.argv[1]) if len(sys.argv) > 1 else 60, int(sys.argv[2]) if len(sys.argv) > 2 else 300,
        " (сценарий: %s)" % scenario if scenario else "")
