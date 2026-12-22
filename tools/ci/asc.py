#!/usr/bin/env python3
"""App Store Connect API helper for CI (key comes from GitHub secrets, never from the repo).
Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8, BUNDLE_ID.  Usage: asc.py <command>
Commands:
  status        - team check: lists bundle ids and apps visible to the key
  bundle        - registers BUNDLE_ID (explicit, iOS) if missing and enables Game Center + iCloud
  meta_show     - store listing: version state, locales present, text lengths
  meta_push [locales] - l10n/appstore_metadata.json -> appInfo + version localizations (never submits)
  shots_push [locales] - $SHOTS_DIR/<locale>/<APP_IPHONE_67|APP_IPAD_PRO_3GEN_129>/*.png -> screenshot sets (replaces)
  review_prep   - App Review notes, demoAccountRequired=false, copyright (contact untouched)
  iap_status    - every IAP/subscription: state, review shot, localizations, prices, territories, blockers
  iap_shots     - review screenshot for each product lacking one (store/review/map.json, branch store-review-shots)
  attach_build <n> - waits for build <n> to be VALID (30 min), attaches it to the editable version
  event_prep [YYYY-MM-DD] - In-App Event draft from l10n/iae_winter.json + store/event/*.png (never submits)
  submit [yes]  - submits READY_TO_SUBMIT products + the version to App Review; without `yes` a dry run
Prints a markdown report (also appended to $GITHUB_STEP_SUMMARY)."""
import json, os, sys, time, json
import jwt, requests

API = "https://api.appstoreconnect.apple.com/v1"
OUT = []

def say(s):
    print(s); OUT.append(s)

def token():
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"},
                      os.environ["ASC_KEY_P8"].strip() + "\n", algorithm="ES256",
                      headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})

def call(method, path, body=None, params=None):
    for attempt in range(3):
        try:
            r = requests.request(method, API + path, params=params, json=body,
                                 headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"}, timeout=60)
            break
        except requests.exceptions.RequestException:
            if attempt == 2: raise
            time.sleep(5 * (attempt + 1))
    if r.status_code >= 400:
        errs = r.json().get("errors", []) if r.text else []
        msg = "; ".join(e.get("detail", e.get("title", "")) for e in errs)
        assoc = [json.dumps(e.get("meta", {}).get("associatedErrors", {}))[:1500] for e in errs if e.get("meta")]
        if assoc: msg += " | associated: " + " ".join(assoc)
        raise RuntimeError(f"{method} {path} -> {r.status_code}: " + msg)
    return r.json() if r.text else {}

def find_bundle(bid):
    d = call("GET", "/bundleIds", params={"filter[identifier]": bid, "limit": 5, "include": "bundleIdCapabilities"})
    for b in d.get("data", []):
        if b["attributes"]["identifier"] == bid:
            caps = [i["attributes"]["capabilityType"] for i in d.get("included", []) if i["type"] == "bundleIdCapabilities"]
            return b, caps
    return None, []

def cmd_status():
    bid = os.environ.get("BUNDLE_ID", "")
    b, caps = find_bundle(bid)
    say(f"- Key works. Bundle `{bid}`: " + (f"registered, capabilities: {', '.join(caps) or 'none'}" if b else "not registered"))
    if b:
        seed = b["attributes"].get("seedId", "")
        team = os.environ.get("APPLE_TEAM_ID", "")
        say(f"- APPLE_TEAM_ID check: length {len(team)}, stripped length {len(team.strip())}, "
            f"matches bundle seedId: {'yes' if team.strip() == seed else 'NO'}; seedId starts with {seed[:2]}…")
    apps = call("GET", "/apps", params={"limit": 20}).get("data", [])
    say("- Apps: " + (", ".join(f"{a['attributes']['name']} ({a['attributes']['bundleId']}, id {a['id']})" for a in apps) or "none yet (create it in App Store Connect: Apps → + → New App)"))

def cmd_bundle():
    bid = os.environ["BUNDLE_ID"]
    b, caps = find_bundle(bid)
    if not b:
        b = call("POST", "/bundleIds", {"data": {"type": "bundleIds", "attributes": {
            "identifier": bid, "name": "Bloomplot", "platform": "IOS"}}})["data"]
        say(f"- Registered bundle id `{bid}` (id {b['id']})")
    else:
        say(f"- Bundle id `{bid}` already registered (id {b['id']})")
    for cap in ["GAME_CENTER", "ICLOUD"]:
        if cap in caps:
            say(f"- {cap}: already on"); continue
        body = {"data": {"type": "bundleIdCapabilities", "attributes": {"capabilityType": cap},
                         "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": b["id"]}}}}}
        if cap == "ICLOUD":
            body["data"]["attributes"]["settings"] = [{"key": "ICLOUD_VERSION", "options": [{"key": "XCODE_6", "enabled": True}]}]
        try:
            call("POST", "/bundleIdCapabilities", body); say(f"- {cap}: enabled")
        except RuntimeError as e:
            say(f"- {cap}: FAILED {e}")
    cmd_status()

def app_id():
    bid = os.environ["BUNDLE_ID"]
    d = call("GET", "/apps", params={"filter[bundleId]": bid, "limit": 2}).get("data", [])
    if not d: raise RuntimeError(f"no App Store Connect app for {bid} (Apps -> + -> New App)")
    return d[0]["id"]

def cmd_testflight():
    """Internal TestFlight group 'Team' with access to all builds; adds the account holder/admins as testers."""
    aid = app_id()
    groups = call("GET", f"/apps/{aid}/betaGroups", params={"limit": 50}).get("data", [])
    g = next((x for x in groups if x["attributes"].get("isInternalGroup")), None)
    if not g:
        g = call("POST", "/betaGroups", {"data": {"type": "betaGroups", "attributes": {
            "name": "Team", "isInternalGroup": True, "hasAccessToAllBuilds": True},
            "relationships": {"app": {"data": {"type": "apps", "id": aid}}}}})["data"]
        say("- Created internal TestFlight group `Team` (all builds)")
    else:
        say(f"- Internal group `{g['attributes']['name']}` exists")
    users = call("GET", "/users", params={"limit": 50}).get("data", [])
    for u in users:
        roles = u["attributes"].get("roles", [])
        if not ({"ACCOUNT_HOLDER", "ADMIN"} & set(roles)): continue
        email = u["attributes"]["username"]
        try:
            call("POST", "/betaTesters", {"data": {"type": "betaTesters", "attributes": {
                "email": email, "firstName": u["attributes"].get("firstName", ""), "lastName": u["attributes"].get("lastName", "")},
                "relationships": {"betaGroups": {"data": [{"type": "betaGroups", "id": g["id"]}]}}}})
            say(f"- Added tester {u['attributes'].get('firstName','')} ({'/'.join(roles)})")
        except RuntimeError as e:
            say(f"- Tester {u['attributes'].get('firstName','')}: {e}")
    builds = call("GET", "/builds", params={"filter[app]": aid, "sort": "-uploadedDate", "limit": 3}).get("data", [])
    for b in builds:
        a = b["attributes"]
        say(f"- Build {a.get('version')} uploaded {a.get('uploadedDate','')[:16]}: {a.get('processingState')}")

API2 = "https://api.appstoreconnect.apple.com"

def call2(method, path, body=None, params=None):
    """Same as call() but path is absolute from the host (for /v2/...)."""
    r = requests.request(method, API2 + path, params=params, json=body,
                         headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"}, timeout=60)
    if r.status_code >= 400:
        errs = r.json().get("errors", []) if r.text else []
        msg = "; ".join(e.get("detail", e.get("title", "")) for e in errs)
        assoc = [json.dumps(e.get("meta", {}).get("associatedErrors", {}))[:1500] for e in errs if e.get("meta")]
        if assoc: msg += " | associated: " + " ".join(assoc)
        raise RuntimeError(f"{method} {path} -> {r.status_code}: " + msg)
    return r.json() if r.text else {}

def paged(path, params=None):
    params = dict(params or {}); params.setdefault("limit", 200)
    url = API2 + path; out = []
    while url:
        r = requests.get(url, params=params, headers={"Authorization": "Bearer " + token()}, timeout=60)
        if r.status_code >= 400: raise RuntimeError(f"GET {path} -> {r.status_code}: {r.text[:300]}")
        j = r.json(); out += j.get("data", []); url = j.get("links", {}).get("next"); params = None
    return out

def catalog():
    return json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "store_catalog.json")))

_TERR = None
def territories():
    global _TERR
    if _TERR is None: _TERR = [t["id"] for t in paged("/v1/territories")]
    return _TERR

def usd_point(points, usd):
    for p in points:
        if p["attributes"].get("customerPrice") == usd: return p["id"]
    raise RuntimeError(f"no USA price point {usd}")

def cmd_iaps():
    aid = app_id(); cat = catalog()
    have = {x["attributes"]["productId"]: x for x in paged(f"/v1/apps/{aid}/inAppPurchasesV2")}
    for it in cat["iaps"]:
        pid = it["productId"]
        if pid in have:
            say(f"- {it['ref']}: exists ({have[pid]['attributes'].get('state')})"); continue
        try:
            iap = call2("POST", "/v2/inAppPurchases", {"data": {"type": "inAppPurchases", "attributes": {
                "name": it["ref"], "productId": pid, "inAppPurchaseType": it["type"], "familySharable": False,
                "reviewNote": "Bought from the in-game shop or an offer popup; contents are granted instantly. No login."},
                "relationships": {"app": {"data": {"type": "apps", "id": aid}}}}})["data"]
            for loc, v in it["locs"].items():
                call2("POST", "/v1/inAppPurchaseLocalizations", {"data": {"type": "inAppPurchaseLocalizations",
                    "attributes": {"locale": loc, "name": v["name"], "description": v["description"]},
                    "relationships": {"inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": iap["id"]}}}}})
            pts = paged(f"/v2/inAppPurchases/{iap['id']}/pricePoints", {"filter[territory]": "USA"})
            ppid = usd_point(pts, it["usd"])
            call2("POST", "/v1/inAppPurchasePriceSchedules", {"data": {"type": "inAppPurchasePriceSchedules",
                "relationships": {"inAppPurchase": {"data": {"type": "inAppPurchases", "id": iap["id"]}},
                                  "baseTerritory": {"data": {"type": "territories", "id": "USA"}},
                                  "manualPrices": {"data": [{"type": "inAppPurchasePrices", "id": "${p0}"}]}}},
                "included": [{"type": "inAppPurchasePrices", "id": "${p0}", "attributes": {"startDate": None},
                              "relationships": {"inAppPurchasePricePoint": {"data": {"type": "inAppPurchasePricePoints", "id": ppid}}}}]})
            call2("POST", "/v1/inAppPurchaseAvailabilities", {"data": {"type": "inAppPurchaseAvailabilities",
                "attributes": {"availableInNewTerritories": True},
                "relationships": {"inAppPurchase": {"data": {"type": "inAppPurchases", "id": iap["id"]}},
                                  "availableTerritories": {"data": [{"type": "territories", "id": t} for t in territories()]}}}})
            say(f"- {it['ref']}: created, ${it['usd']}, {len(it['locs'])} languages")
        except RuntimeError as e:
            say(f"- {it['ref']}: FAILED {e}")

def cmd_iap_locs():
    """Bring every existing IAP localization (name + description) in line with store_catalog.json."""
    aid = app_id(); cat = catalog()
    have = {x["attributes"]["productId"]: x for x in paged(f"/v1/apps/{aid}/inAppPurchasesV2")}
    for it in cat["iaps"]:
        x = have.get(it["productId"])
        if not x: say(f"- {it['ref']}: missing"); continue
        locs = {l["attributes"]["locale"]: l for l in paged(f"/v2/inAppPurchases/{x['id']}/inAppPurchaseLocalizations")}
        n = 0
        for loc, v in it["locs"].items():
            l = locs.get(loc)
            try:
                if not l:
                    call2("POST", "/v1/inAppPurchaseLocalizations", {"data": {"type": "inAppPurchaseLocalizations",
                        "attributes": {"locale": loc, "name": v["name"], "description": v["description"]},
                        "relationships": {"inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": x["id"]}}}}}); n += 1
                elif l["attributes"].get("name") != v["name"] or l["attributes"].get("description") != v["description"]:
                    call2("PATCH", f"/v1/inAppPurchaseLocalizations/{l['id']}", {"data": {"type": "inAppPurchaseLocalizations",
                        "id": l["id"], "attributes": {"name": v["name"], "description": v["description"]}}}); n += 1
            except RuntimeError as e:
                say(f"- {it['ref']} {loc}: FAILED {e}")
        say(f"- {it['ref']}: {n} localizations updated")

def cmd_subs():
    aid = app_id(); cat = catalog(); g = cat["subscriptionGroup"]
    groups = paged(f"/v1/apps/{aid}/subscriptionGroups")
    grp = next((x for x in groups if x["attributes"]["referenceName"] == g["ref"]), None)
    if not grp:
        grp = call("POST", "/subscriptionGroups", {"data": {"type": "subscriptionGroups", "attributes": {"referenceName": g["ref"]},
            "relationships": {"app": {"data": {"type": "apps", "id": aid}}}}})["data"]
        for loc, v in g["locs"].items():
            try:
                call("POST", "/subscriptionGroupLocalizations", {"data": {"type": "subscriptionGroupLocalizations",
                    "attributes": {"locale": loc, "name": v["name"]},
                    "relationships": {"subscriptionGroup": {"data": {"type": "subscriptionGroups", "id": grp["id"]}}}}})
            except RuntimeError as e: say(f"- group loc {loc}: {e}")
        say(f"- Subscription group `{g['ref']}` created")
    have = {x["attributes"]["productId"]: x for x in paged(f"/v1/subscriptionGroups/{grp['id']}/subscriptions")}
    for it in cat["subscriptions"]:
        if it["productId"] in have:
            say(f"- {it['ref']}: exists ({have[it['productId']]['attributes'].get('state')})"); continue
        try:
            sub = call("POST", "/subscriptions", {"data": {"type": "subscriptions", "attributes": {
                "name": it["ref"], "productId": it["productId"], "subscriptionPeriod": it["period"], "groupLevel": it["level"],
                "familySharable": False, "reviewNote": "Paywall: Shop tab > VIP. Terms, Privacy, Restore and Manage links are on the paywall."},
                "relationships": {"group": {"data": {"type": "subscriptionGroups", "id": grp["id"]}}}}})["data"]
            for loc, v in it["locs"].items():
                call("POST", "/subscriptionLocalizations", {"data": {"type": "subscriptionLocalizations",
                    "attributes": {"locale": loc, "name": v["name"], "description": v["description"]},
                    "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sub["id"]}}}}})
            call("POST", "/subscriptionAvailabilities", {"data": {"type": "subscriptionAvailabilities",
                "attributes": {"availableInNewTerritories": True},
                "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sub["id"]}},
                                  "availableTerritories": {"data": [{"type": "territories", "id": t} for t in territories()]}}}})
            pts = paged(f"/v1/subscriptions/{sub['id']}/pricePoints", {"filter[territory]": "USA"})
            base = usd_point(pts, it["usd"])
            eq = paged(f"/v1/subscriptionPricePoints/{base}/equalizations")
            allp = [base] + [p["id"] for p in eq]
            ok = 0
            for ppid in allp:
                try:
                    call("POST", "/subscriptionPrices", {"data": {"type": "subscriptionPrices", "attributes": {"preserveCurrentPrice": False},
                        "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sub["id"]}},
                                          "subscriptionPricePoint": {"data": {"type": "subscriptionPricePoints", "id": ppid}}}}}); ok += 1
                except RuntimeError: pass
            trial = 0
            if it.get("freeTrial3d"):
                for t in territories():
                    try:
                        call("POST", "/subscriptionIntroductoryOffers", {"data": {"type": "subscriptionIntroductoryOffers",
                            "attributes": {"duration": "THREE_DAYS", "offerMode": "FREE_TRIAL", "numberOfPeriods": 1},
                            "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sub["id"]}},
                                              "territory": {"data": {"type": "territories", "id": t}}}}}); trial += 1
                    except RuntimeError: pass
            say(f"- {it['ref']}: created, ${it['usd']}, prices in {ok} territories" + (f", 3-day trial in {trial}" if trial else ""))
        except RuntimeError as e:
            say(f"- {it['ref']}: FAILED {e}")

def cmd_gamecenter():
    aid = app_id(); cat = catalog()
    try:
        gcd = call("GET", f"/apps/{aid}/gameCenterDetail").get("data")
    except RuntimeError:
        gcd = None
    if not gcd:
        gcd = call("POST", "/gameCenterDetails", {"data": {"type": "gameCenterDetails", "attributes": {},
            "relationships": {"app": {"data": {"type": "apps", "id": aid}}}}})["data"]
        say("- Game Center enabled for the app")
    have_lb = {x["attributes"]["vendorIdentifier"] for x in paged(f"/v1/gameCenterDetails/{gcd['id']}/gameCenterLeaderboards")}
    for lb in cat["leaderboards"]:
        if lb["vendorId"] in have_lb: say(f"- board {lb['ref']}: exists"); continue
        try:
            attrs = {"referenceName": lb["ref"], "vendorIdentifier": lb["vendorId"], "defaultFormatter": "INTEGER",
                     "submissionType": "BEST_SCORE", "scoreSortType": "DESC"}
            if lb["weekly"]:
                attrs.update({"recurrenceStartDate": "2026-12-14T00:00:00Z", "recurrenceDuration": "PT168H", "recurrenceRule": "FREQ=DAILY;INTERVAL=7"})
            b = call("POST", "/gameCenterLeaderboards", {"data": {"type": "gameCenterLeaderboards", "attributes": attrs,
                "relationships": {"gameCenterDetail": {"data": {"type": "gameCenterDetails", "id": gcd["id"]}}}}})["data"]
            for loc, n in lb["names"].items():
                try:
                    call("POST", "/gameCenterLeaderboardLocalizations", {"data": {"type": "gameCenterLeaderboardLocalizations",
                        "attributes": {"locale": loc, "name": n},
                        "relationships": {"gameCenterLeaderboard": {"data": {"type": "gameCenterLeaderboards", "id": b["id"]}}}}})
                except RuntimeError as e: say(f"  - {loc}: {e}")
            say(f"- board {lb['ref']}: created" + (" (weekly)" if lb["weekly"] else ""))
        except RuntimeError as e:
            say(f"- board {lb['ref']}: FAILED {e}")
    have_a = {x["attributes"]["vendorIdentifier"] for x in paged(f"/v1/gameCenterDetails/{gcd['id']}/gameCenterAchievements")}
    for a in cat["achievements"]:
        if a["vendorId"] in have_a: say(f"- achievement {a['ref']}: exists"); continue
        try:
            x = call("POST", "/gameCenterAchievements", {"data": {"type": "gameCenterAchievements", "attributes": {
                "referenceName": a["ref"], "vendorIdentifier": a["vendorId"], "points": a["points"],
                "showBeforeEarned": True, "repeatable": False},
                "relationships": {"gameCenterDetail": {"data": {"type": "gameCenterDetails", "id": gcd["id"]}}}}})["data"]
            for loc, v in a["locs"].items():
                try:
                    call("POST", "/gameCenterAchievementLocalizations", {"data": {"type": "gameCenterAchievementLocalizations",
                        "attributes": {"locale": loc, "name": v["name"], "beforeEarnedDescription": v["description"],
                                       "afterEarnedDescription": v["description"]},
                        "relationships": {"gameCenterAchievement": {"data": {"type": "gameCenterAchievements", "id": x["id"]}}}}})
                except RuntimeError as e: say(f"  - {loc}: {e}")
            say(f"- achievement {a['ref']}: created, {len(a['locs'])} languages")
        except RuntimeError as e:
            say(f"- achievement {a['ref']}: FAILED {e}")

def cmd_builds():
    """Latest builds with processing state and whether they are in the internal group."""
    aid = app_id()
    d = call("GET", "/builds", params={"filter[app]": aid, "sort": "-uploadedDate", "limit": 8,
                                       "include": "betaGroups"})
    for b in d.get("data", []):
        a = b["attributes"]
        groups = [g["id"] for g in b.get("relationships", {}).get("betaGroups", {}).get("data", [])]
        try:
            bd = call("GET", f"/builds/{b['id']}/buildBetaDetail").get("data", {}).get("attributes", {})
        except RuntimeError as e:
            bd = {"err": str(e)}
        say(f"- build {a.get('version')} uploaded {a.get('uploadedDate')} state {a.get('processingState')} expired {a.get('expired')} "
            f"encryption {a.get('usesNonExemptEncryption')} internal {bd.get('internalBuildState')} groups {len(groups)}")

def cmd_compliance():
    """Igor confirmed (Dec 10 2026): the app uses no non-exempt encryption (HTTPS only). Sets it on builds that still ask."""
    aid = app_id()
    d = call("GET", "/builds", params={"filter[app]": aid, "sort": "-uploadedDate", "limit": 10})
    for b in d.get("data", []):
        a = b["attributes"]
        if a.get("usesNonExemptEncryption") is None and a.get("processingState") == "VALID" and not a.get("expired"):
            call("PATCH", f"/builds/{b['id']}", {"data": {"type": "builds", "id": b["id"], "attributes": {"usesNonExemptEncryption": False}}})
            say(f"- build {a.get('version')}: set usesNonExemptEncryption=false")
    cmd_builds()

def cmd_crashes():
    """TestFlight crash reports testers shared (betaFeedbackCrashSubmissions) with the top of each crash log."""
    aid = app_id()
    d = call("GET", f"/apps/{aid}/betaFeedbackCrashSubmissions", params={"limit": 5, "sort": "-createdDate"})
    say(f"- crash submissions: {len(d.get('data', []))} (app {aid})")
    for c in d.get("data", []):
        a = c["attributes"]
        say(f"== crash {c['id']} {a.get('createdDate')} {a.get('deviceModel')} iOS {a.get('osVersion')} comment: {a.get('comment')}")
        try:
            log = call("GET", f"/betaFeedbackCrashSubmissions/{c['id']}/crashLog").get("data", {}).get("attributes", {}).get("logText", "")
        except RuntimeError as e:
            log = f"(no log: {e})"
        lines = log.splitlines()
        # exception header + the crashed thread
        keep = [l for l in lines[:40]]
        crashed = False
        for l in lines:
            if "Crashed:" in l: crashed = True
            if crashed:
                keep.append(l)
                if not l.strip(): break
        for l in keep[:120]: say("    " + l)

def cmd_diag():
    """Screenshot feedback comments + Xcode Organizer diagnostics (hangs etc.) for the latest builds."""
    aid = app_id()
    try:
        d = call("GET", f"/apps/{aid}/betaFeedbackScreenshotSubmissions", params={"limit": 10, "sort": "-createdDate"})
        say(f"- screenshot feedback: {len(d.get('data', []))}")
        for c in d.get("data", []):
            a = c["attributes"]
            say(f"  {a.get('createdDate')} build? {a.get('appPlatform')} {a.get('deviceModel')} comment: {a.get('comment')}")
    except RuntimeError as e:
        say(f"- screenshot feedback: {e}")
    b = call("GET", "/builds", params={"filter[app]": aid, "sort": "-uploadedDate", "limit": 6})
    for bd in b.get("data", []):
        v = bd["attributes"].get("version")
        for t in ("HANGS", "DISK_WRITES", "LAUNCHES"):
            try:
                sig = call("GET", f"/builds/{bd['id']}/diagnosticSignatures", params={"filter[diagnosticType]": t, "limit": 10})
            except RuntimeError as e:
                say(f"- build {v} {t}: {e}"); continue
            for x in sig.get("data", []):
                a = x["attributes"]
                say(f"- build {v} {t} weight {a.get('weight')} sig {a.get('signature')}")
                try:
                    logs = call("GET", f"/diagnosticSignatures/{x['id']}/logs", params={"limit": 1})
                    say("    " + str(logs)[:3000])
                except RuntimeError as e:
                    say(f"    logs: {e}")

def cmd_certs():
    """List signing certificates (type, name, created via, expiry). Read-only."""
    d = call("GET", "/certificates", params={"limit": 200, "fields[certificates]": "certificateType,displayName,name,expirationDate,platform,serialNumber,activated"})
    rows = d.get("data", [])
    say(f"- certificates: {len(rows)}")
    for c in rows:
        a = c["attributes"]
        say(f"  {c['id']} {a.get('certificateType')} '{a.get('displayName')}' name='{a.get('name')}' exp {a.get('expirationDate')} serial {a.get('serialNumber')}")

def _api_dev_certs():
    d = call("GET", "/certificates", params={"limit": 200, "fields[certificates]": "certificateType,displayName"})
    return [c["id"] for c in d.get("data", [])
            if c["attributes"].get("certificateType") in ("DEVELOPMENT", "IOS_DEVELOPMENT")
            and c["attributes"].get("displayName") == "Created via API"]

def cmd_certs_snapshot():
    """Before a signed build: remember the throw-away 'Created via API' dev certs that already exist."""
    ids = _api_dev_certs()
    with open(os.environ.get("CERT_SNAPSHOT", "/tmp/certs_before.txt"), "w") as f:
        f.write("\n".join(ids))
    say(f"- api dev certs before build: {len(ids)}")

def cmd_certs_revoke_new():
    """After a signed build: revoke only the 'Created via API' dev cert(s) this run created (runner keychain is gone anyway)."""
    try:
        before = set(open(os.environ.get("CERT_SNAPSHOT", "/tmp/certs_before.txt")).read().split())
    except FileNotFoundError:
        say("- no snapshot, nothing revoked"); return
    for cid in _api_dev_certs():
        if cid not in before:
            call("DELETE", f"/certificates/{cid}")
            say(f"- revoked this run's cert {cid}")

def cmd_certs_revoke_api():
    """One-off cleanup (Igor approved Dec 10): revoke ALL throw-away 'Created via API' development certs."""
    ids = _api_dev_certs()
    for cid in ids:
        call("DELETE", f"/certificates/{cid}")
    say(f"- revoked {len(ids)} 'Created via API' development certificates")

# Age rating (Igor asked me to fill it himself, Dec 12 01:00 MSK). Cartoon puzzle game:
# no violence/horror/etc., has ads, no paid random items (seeds are earned only), no chat/UGC/web.
AGE_SKIP = {"kidsAgeBand", "ageRatingOverride", "ageRatingOverrideV2", "koreaAgeRatingOverride",
            "developerAgeRatingInfoUrl", "seventeenPlus", "gracRatingClassificationNumber"}
AGE_YES = {"advertising"}  # seeds are earned only, never sold → no loot box

def _age_decls():
    out = []
    for info in call("GET", f"/apps/{app_id()}/appInfos").get("data", []):
        st = info["attributes"].get("appStoreState") or info["attributes"].get("state")
        d = call("GET", f"/appInfos/{info['id']}/ageRatingDeclaration").get("data")
        if d: out.append((st, d))
    # The submission checks the version's own declaration too (it can differ from the appInfo one).
    try:
        v, _ = editable_version()
        if v:
            d = call("GET", f"/appStoreVersions/{v['id']}/ageRatingDeclaration").get("data")
            if d and d["id"] not in {x[1]["id"] for x in out}: out.append(("version " + v["attributes"].get("versionString", ""), d))
    except Exception as e:
        say(f"- version age declaration: {e}")
    return out

def cmd_age_show():
    for st, d in _age_decls():
        say(f"- appInfo state {st}, decl {d['id']}")
        for k, v in sorted(d["attributes"].items()):
            say(f"  - {k}: {v}")

def cmd_age_set():
    for st, d in _age_decls():
        attrs = {}
        for k, v in d["attributes"].items():
            if k in AGE_SKIP: continue
            if k in AGE_YES: attrs[k] = True
            elif isinstance(v, bool) or (v is None and k in ("gambling", "unrestrictedWebAccess", "messagingAndChat",
                    "userGeneratedContent", "parentalControls", "ageAssurance", "healthOrWellnessTopics",
                    "datingAndRelationships", "sharedLocation", "socialMedia", "socialMediaAgeRestricted", "lootBox")):
                attrs[k] = False
            elif isinstance(v, str) or v is None:
                attrs[k] = "NONE"
        for k in AGE_YES: attrs[k] = True
        try:
            call("PATCH", f"/ageRatingDeclarations/{d['id']}",
                 {"data": {"type": "ageRatingDeclarations", "id": d["id"], "attributes": attrs}})
            say(f"- {st}: age rating set ({len(attrs)} answers)")
        except Exception as e:
            say(f"- {st}: PATCH failed: {e}")
    cmd_age_show()

# ---- Store listing (texts + screenshots). Never submits for review. ----
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
# our l10n/appstore_metadata.json codes -> App Store Connect locale codes (identical today, kept explicit)
ASC_LOCALE = {k: k for k in ["en-US", "ru", "de-DE", "fr-FR", "es-ES", "es-MX", "it", "pt-BR", "ja", "ko", "zh-Hans",
                             "zh-Hant", "tr", "pl", "nl-NL", "sv", "id", "th", "vi", "uk", "ar-SA", "en-GB", "hi", "ms"]}

def store_meta():
    p = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "l10n", "appstore_metadata.json")
    return json.load(open(p, encoding="utf-8"))

def _state(a):
    return a.get("appVersionState") or a.get("appStoreState") or a.get("state")

def editable_version(create=False):
    aid = app_id()
    vs = call("GET", f"/apps/{aid}/appStoreVersions", params={"filter[platform]": "IOS", "limit": 20}).get("data", [])
    for v in vs:
        if v["attributes"].get("appStoreState") in EDITABLE or v["attributes"].get("appVersionState") in EDITABLE:
            return v, vs
    if not create: return None, vs
    v = call("POST", "/appStoreVersions", {"data": {"type": "appStoreVersions",
        "attributes": {"platform": "IOS", "versionString": "1.0.0"},
        "relationships": {"app": {"data": {"type": "apps", "id": aid}}}}})["data"]
    say(f"- created appStoreVersion 1.0.0 ({v['id']})")
    return v, vs

def editable_info():
    infos = call("GET", f"/apps/{app_id()}/appInfos").get("data", [])
    for i in infos:
        if _state(i["attributes"]) in EDITABLE: return i, infos
    # a never-released app has a single appInfo; use it if nothing else matched
    return (infos[0] if len(infos) == 1 else None), infos

def cmd_meta_show():
    aid = app_id()
    app = call("GET", f"/apps/{aid}")["data"]["attributes"]
    say(f"- App `{app.get('name')}` primaryLocale {app.get('primaryLocale')}")
    v, vs = editable_version()
    for x in vs:
        say(f"- version {x['attributes'].get('versionString')}: {_state(x['attributes'])} / {x['attributes'].get('appStoreState')} ({x['id']})")
    info, infos = editable_info()
    for i in infos: say(f"- appInfo {i['id']}: {_state(i['attributes'])}")
    if info:
        locs = paged(f"/v1/appInfos/{info['id']}/appInfoLocalizations")
        say(f"- appInfo localizations ({len(locs)}): " + ", ".join(
            f"{l['attributes']['locale']}[n{len(l['attributes'].get('name') or '')}/s{len(l['attributes'].get('subtitle') or '')}"
            f"{'/pp' if l['attributes'].get('privacyPolicyUrl') else ''}]" for l in locs))
    if v:
        locs = paged(f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations")
        say(f"- version {v['attributes'].get('versionString')} localizations ({len(locs)}): " + ", ".join(
            f"{l['attributes']['locale']}[d{len(l['attributes'].get('description') or '')}/k{len((l['attributes'].get('keywords') or '').encode())}"
            f"/p{len(l['attributes'].get('promotionalText') or '')}{'/su' if l['attributes'].get('supportUrl') else ''}]" for l in locs))

def _upsert(kind, parent_rel, parent_type, parent_id, have, locale, attrs):
    if locale in have:
        call("PATCH", f"/{kind}/{have[locale]}", {"data": {"type": kind, "id": have[locale], "attributes": attrs}})
        return "updated"
    call("POST", f"/{kind}", {"data": {"type": kind, "attributes": dict(attrs, locale=locale),
        "relationships": {parent_rel: {"data": {"type": parent_type, "id": parent_id}}}}})
    return "created"

def _whats_new(vs):
    path = os.path.join(os.path.dirname(__file__), "..", "..", "l10n", f"whats_new_{vs}.json")
    if not vs or not os.path.exists(path): return {}
    with open(path) as f: return json.load(f)

def cmd_meta_push(only=None):
    m = store_meta()
    aid = app_id()
    primary = call("GET", f"/apps/{aid}")["data"]["attributes"].get("primaryLocale")
    v, _ = editable_version(create=True)
    info, _ = editable_info()
    if not info: raise RuntimeError("no editable appInfo")
    say(f"- primaryLocale {primary}; version {v['attributes'].get('versionString')} ({_state(v['attributes'])}); appInfo {info['id']}")
    have_i = {l["attributes"]["locale"]: l["id"] for l in paged(f"/v1/appInfos/{info['id']}/appInfoLocalizations")}
    have_v = {l["attributes"]["locale"]: l["id"] for l in paged(f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations")}
    locs = list(m["locales"])
    if primary in m["locales"]: locs.remove(primary); locs.insert(0, primary)   # primary first
    errors = 0
    for ours in locs:
        if only and ours not in only: continue
        L = m["locales"][ours]; loc = ASC_LOCALE.get(ours, ours); res = []
        try:
            res.append("info " + _upsert("appInfoLocalizations", "appInfo", "appInfos", info["id"], have_i, loc, {
                "name": L["name"], "subtitle": L["subtitle"], "privacyPolicyUrl": L.get("privacy_url") or m["privacy_url"]}))
        except Exception as e:
            errors += 1; res.append(f"info ERROR {e}")
        try:
            attrs = {"description": L["description"], "keywords": L["keywords"], "promotionalText": L["promotional_text"],
                     "supportUrl": L.get("support_url") or m["support_url"]}
            # Marketing URL: AdMob finds app-ads.txt at the root of this domain (needed for every app with ads).
            if L.get("marketing_url") or m.get("marketing_url"): attrs["marketingUrl"] = L.get("marketing_url") or m["marketing_url"]
            # "What's new" for updates: l10n/whats_new_<version>.json (the first version has none).
            wn = _whats_new(v["attributes"].get("versionString", ""))
            if wn.get(ours): attrs["whatsNew"] = wn[ours]
            res.append("version " + _upsert("appStoreVersionLocalizations", "appStoreVersion", "appStoreVersions", v["id"], have_v, loc, attrs))
        except Exception as e:
            errors += 1; res.append(f"version ERROR {e}")
        say(f"- {loc}: " + "; ".join(res))
    say(f"- done, {errors} errors")
    if errors: raise RuntimeError(f"{errors} locale errors")

SHOT_TYPES = ["APP_IPHONE_67", "APP_IPAD_PRO_3GEN_129"]

def cmd_event_prep(start=None):
    """In-App Event from l10n/iae_winter.json + store/event/card.png (1920x1080) and details.png (1080x1920).
    Creates the event as a draft or updates it (found by its reference name); never submits it.
    `start` = first day of the event, YYYY-MM-DD (default: tomorrow). It ends on Jan 18, 23:59 UTC."""
    import hashlib, datetime
    root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    cfg = json.load(open(os.path.join(root, "l10n", "iae_winter.json"), encoding="utf-8"))
    aid = app_id()
    day = start or (datetime.datetime.utcnow() + datetime.timedelta(days=1)).strftime("%Y-%m-%d")
    end = os.environ.get("EVENT_END") or "2027-01-18T12:00:00+00:00"
    terr = [t for t in territories() if t not in ("CHN", "KOR")]   # the app itself is not sold in these two
    sched = [{"territories": terr, "publishStart": day + "T00:00:00+00:00", "eventStart": day + "T00:00:00+00:00", "eventEnd": end}]
    attrs = {"referenceName": cfg["reference"], "badge": "SPECIAL_EVENT", "deepLink": cfg["deep_link"],
             "purchaseRequirement": "NO_COST_ASSOCIATED", "primaryLocale": "en-US", "priority": "NORMAL",
             "purpose": "KEEP_ACTIVE_USERS_INFORMED", "territorySchedules": sched}
    ev = next((e for e in paged(f"/v1/apps/{aid}/appEvents") if e["attributes"].get("referenceName") == cfg["reference"]), None)
    if ev:
        call("PATCH", f"/appEvents/{ev['id']}", {"data": {"type": "appEvents", "id": ev["id"], "attributes": attrs}})
        say(f"- event {ev['id']} updated (state {ev['attributes'].get('eventState')})")
    else:
        ev = call("POST", "/appEvents", {"data": {"type": "appEvents", "attributes": attrs,
                  "relationships": {"app": {"data": {"type": "apps", "id": aid}}}}})["data"]
        say(f"- event {ev['id']} created")
    say(f"- schedule: {day} .. {end}, territories {len(terr)}, link {cfg['deep_link']}")
    have = {l["attributes"]["locale"]: l for l in paged(f"/v1/appEvents/{ev['id']}/localizations")}
    files = {"EVENT_CARD": os.path.join(root, "store", "event", "card.png"),
             "EVENT_DETAILS_PAGE": os.path.join(root, "store", "event", "details.png")}
    for loc, (name, short, long_) in cfg["locales"].items():
        try:
            a = {"name": name, "shortDescription": short, "longDescription": long_}
            if loc in have:
                lid = have[loc]["id"]
                call("PATCH", f"/appEventLocalizations/{lid}", {"data": {"type": "appEventLocalizations", "id": lid, "attributes": a}})
            else:
                lid = call("POST", "/appEventLocalizations", {"data": {"type": "appEventLocalizations", "attributes": {"locale": loc, **a},
                           "relationships": {"appEvent": {"data": {"type": "appEvents", "id": ev["id"]}}}}})["data"]["id"]
            old = paged(f"/v1/appEventLocalizations/{lid}/appEventScreenshots")
            got = {o["attributes"].get("appEventAssetType") for o in old
                   if (o["attributes"].get("assetDeliveryState") or {}).get("state") in ("COMPLETE", "UPLOAD_COMPLETE")}
            up = 0
            for kind, path in files.items():
                if kind in got and os.environ.get("EVENT_REPLACE") != "1": continue
                for o in old:
                    if o["attributes"].get("appEventAssetType") == kind: call("DELETE", f"/appEventScreenshots/{o['id']}")
                data = open(path, "rb").read()
                sh = call("POST", "/appEventScreenshots", {"data": {"type": "appEventScreenshots",
                          "attributes": {"fileName": os.path.basename(path), "fileSize": len(data), "appEventAssetType": kind},
                          "relationships": {"appEventLocalization": {"data": {"type": "appEventLocalizations", "id": lid}}}}})["data"]
                for op in sh["attributes"].get("uploadOperations") or []:
                    hdr = {h["name"]: h["value"] for h in op.get("requestHeaders") or []}
                    r = requests.request(op["method"], op["url"], data=data[op["offset"]: op["offset"] + op["length"]], headers=hdr, timeout=120)
                    if r.status_code >= 400: raise RuntimeError(f"upload -> {r.status_code}")
                call("PATCH", f"/appEventScreenshots/{sh['id']}", {"data": {"type": "appEventScreenshots", "id": sh["id"],
                     "attributes": {"uploaded": True}}})
                up += 1
            say(f"- {loc}: texts set, images uploaded {up}, kept {len(got) if os.environ.get('EVENT_REPLACE') != '1' else 0}")
        except Exception as e:
            say(f"- {loc}: ERROR {e}")
    e2 = call("GET", f"/appEvents/{ev['id']}")["data"]["attributes"]
    say(f"- state: {e2.get('eventState')}; not submitted (it goes to review together with the version)")


def cmd_shots_push(only=None):
    """Screenshots from $SHOTS_DIR/<locale>/<displayType>/*.png (default store/screens), sorted by name, max 10.
    Replaces every screenshot in each set it uploads to (they are all ours), so reruns are idempotent."""
    import hashlib
    root = os.environ.get("SHOTS_DIR") or "store/screens"
    v, _ = editable_version()
    if not v: raise RuntimeError("no editable appStoreVersion")
    have_v = {l["attributes"]["locale"]: l["id"] for l in paged(f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations")}
    if not os.path.isdir(root): raise RuntimeError(f"no screenshots folder {root}")
    for ours in sorted(os.listdir(root)):
        if only and ours not in only: continue
        loc = ASC_LOCALE.get(ours, ours)
        if loc not in have_v: say(f"- {loc}: no version localization (run meta_push first)"); continue
        sets = {s["attributes"]["screenshotDisplayType"]: s["id"]
                for s in paged(f"/v1/appStoreVersionLocalizations/{have_v[loc]}/appScreenshotSets")}
        for t in SHOT_TYPES:
            d = os.path.join(root, ours, t)
            files = sorted(f for f in os.listdir(d) if f.lower().endswith((".png", ".jpg", ".jpeg"))) if os.path.isdir(d) else []
            if not files: continue
            files = files[:10]
            try:
                sid = sets.get(t) or call("POST", "/appScreenshotSets", {"data": {"type": "appScreenshotSets",
                    "attributes": {"screenshotDisplayType": t},
                    "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": have_v[loc]}}}}})["data"]["id"]
                old = paged(f"/v1/appScreenshotSets/{sid}/appScreenshots")
                for o in old: call("DELETE", f"/appScreenshots/{o['id']}")
                ok = 0
                for fn in files:
                    data = open(os.path.join(d, fn), "rb").read()
                    s = call("POST", "/appScreenshots", {"data": {"type": "appScreenshots",
                        "attributes": {"fileName": fn, "fileSize": len(data)},
                        "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": sid}}}}})["data"]
                    for op in s["attributes"].get("uploadOperations") or []:
                        hdr = {h["name"]: h["value"] for h in op.get("requestHeaders") or []}
                        chunk = data[op["offset"]: op["offset"] + op["length"]]
                        r = requests.request(op["method"], op["url"], data=chunk, headers=hdr, timeout=120)
                        if r.status_code >= 400: raise RuntimeError(f"upload {fn} -> {r.status_code}")
                    call("PATCH", f"/appScreenshots/{s['id']}", {"data": {"type": "appScreenshots", "id": s["id"],
                        "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
                    ok += 1
                say(f"- {loc} {t}: removed {len(old)}, uploaded {ok}/{len(files)}")
            except Exception as e:
                say(f"- {loc} {t}: ERROR {e}")
    # processing is async: report states
    for loc, lid in have_v.items():
        if only and loc not in only: continue
        for s in paged(f"/v1/appStoreVersionLocalizations/{lid}/appScreenshotSets"):
            shots = paged(f"/v1/appScreenshotSets/{s['id']}/appScreenshots")
            st = [((x["attributes"].get("assetDeliveryState") or {}).get("state")) for x in shots]
            if shots: say(f"  - {loc} {s['attributes']['screenshotDisplayType']}: {len(shots)} ({', '.join(sorted(set(map(str, st))))})")

def cmd_review_show():
    """Pre-submission check: review contact (masked), version fields, build, IAP/sub states."""
    v, _ = editable_version()
    if not v: say("- no editable version"); return
    a = v["attributes"]
    say(f"- version {a.get('versionString')} state {a.get('appStoreState')} release {a.get('releaseType')} copyright {a.get('copyright')!r}")
    try:
        d = call("GET", f"/appStoreVersions/{v['id']}/appStoreReviewDetail").get("data")
    except Exception as e:
        d = None; say(f"- review detail: {e}")
    if d:
        r = d["attributes"]
        mask = lambda x: (x[:3] + "*" * max(0, len(x) - 5) + x[-2:]) if x else "MISSING"
        say(f"- contact first={'set' if r.get('contactFirstName') else 'MISSING'} last={'set' if r.get('contactLastName') else 'MISSING'} "
            f"phone={mask(r.get('contactPhone') or '')} email={'set' if r.get('contactEmail') else 'MISSING'} "
            f"demoRequired={r.get('demoAccountRequired')} notes={len(r.get('notes') or '')} chars")
    else:
        say("- review detail: MISSING")
    b = call("GET", f"/appStoreVersions/{v['id']}/build").get("data")
    say(f"- build attached: {b['attributes'].get('version') if b else 'NONE'}")

# ---- App Review prep / IAP status / IAP review shots / build attach / submit ----
REVIEW_NOTES = """Bloomplot is a logic puzzle game (place one flower per row, column and garden bed; flowers never touch). No login or demo account is needed: the game starts immediately. Progress is stored on the device with optional iCloud sync.

In-app purchases: 7 consumable products only (no subscriptions, no non-consumables). They are coins, dew (used for magic watering cans) and a one-time starter pack with coins, dew and 3 of each booster. Nothing random is sold: mystery seeds are earned by playing and are never for sale.
- Shop: tap the basket "Shop" icon at the top-right of the home (garden) screen, or the "+" next to the coin or dew counter at the top.
- Restore purchases: Settings (gear icon on the home screen). All products are consumables, so there is nothing to re-deliver: what was bought is part of the saved progress, which iCloud restores on a new device.

Ads: optional rewarded video ads only, shown when the player taps a "watch ad" button for a bonus. No banner or interstitial ads. The app does not track users and does not show the App Tracking Transparency prompt. In the EEA/UK, the Google UMP consent form is shown; Privacy options are in Settings.
Game Center is optional (two leaderboards: total stars and best clean streak); the game is fully playable without signing in.
Local notifications are optional. The permission is asked once, a few seconds after the player wins level 10 or the first daily puzzle. If allowed, the game schedules at most five local reminders: the daily puzzle (9:00), a daily streak about to break (20:00), a flower race ending soon, and two come-back notes (2 and 5 days after the last visit). At most one reminder is shown per day. Settings has a Reminders switch that removes all of them; if notifications are turned off in iOS Settings, the switch shows off and a tap opens the system page. No remote push notifications are used.\nIn-App Event "Winter Garden": until January 18 the Daily Puzzle gives double coins and dew. The Daily Puzzle opens at level 10 (about ten minutes of play). The event link bloomplot://daily opens the Daily Puzzle window; before level 10 the Daily button in the garden hops and shows the level that opens it.
There is no user-generated content, chat or social feature between players. Daily results can be shared as a spoiler-free text via the system share sheet."""

def cmd_review_prep():
    v, _ = editable_version()
    if not v: raise RuntimeError("no editable appStoreVersion")
    d = call("GET", f"/appStoreVersions/{v['id']}/appStoreReviewDetail").get("data")
    if not d: raise RuntimeError("no appStoreReviewDetail yet (fill the review contact in App Store Connect first)")
    r = call("PATCH", f"/appStoreReviewDetails/{d['id']}", {"data": {"type": "appStoreReviewDetails", "id": d["id"],
        "attributes": {"demoAccountRequired": False, "notes": REVIEW_NOTES}}})["data"]["attributes"]
    say(f"- review detail: demoAccountRequired={r.get('demoAccountRequired')}, notes {len(r.get('notes') or '')} chars (contact untouched)")
    if "copyright" in v["attributes"]:
        a = call("PATCH", f"/appStoreVersions/{v['id']}", {"data": {"type": "appStoreVersions", "id": v["id"],
            "attributes": {"copyright": "2026 Igor Baturin"}}})["data"]["attributes"]
        say(f"- version {a.get('versionString')}: copyright {a.get('copyright')!r}")
    else:
        say("- copyright field not on appStoreVersions in this API version; not set")
    cmd_review_show()

def _total(path, params=None):
    """Count of a to-many relationship (uses meta.paging.total, falls back to len)."""
    p = dict(params or {}); p["limit"] = 1
    j = call2("GET", path, params=p)
    return (j.get("meta") or {}).get("paging", {}).get("total", len(j.get("data", [])))

def _get_one(path):
    try:
        return call2("GET", path).get("data")
    except RuntimeError as e:
        if "404" in str(e): return None
        raise

def _shot_state(s):
    if not s: return "none"
    return ((s["attributes"].get("assetDeliveryState") or {}).get("state")) or "?"

def _iap_rows():
    aid = app_id()
    rows = []
    for x in paged(f"/v1/apps/{aid}/inAppPurchasesV2"):
        i = x["id"]; a = x["attributes"]
        sched = _get_one(f"/v2/inAppPurchases/{i}/iapPriceSchedule")
        prices = _total(f"/v1/inAppPurchasePriceSchedules/{sched['id']}/manualPrices") if sched else 0
        av = _get_one(f"/v2/inAppPurchases/{i}/inAppPurchaseAvailability")
        terr = _total(f"/v1/inAppPurchaseAvailabilities/{av['id']}/availableTerritories") if av else 0
        rows.append({"kind": "iap", "id": i, "pid": a.get("productId"), "state": a.get("state"), "type": a.get("inAppPurchaseType"),
                     "shot": _get_one(f"/v2/inAppPurchases/{i}/appStoreReviewScreenshot"),
                     "locs": _total(f"/v2/inAppPurchases/{i}/inAppPurchaseLocalizations"),
                     "prices": prices, "terr": terr, "reviewNote": bool(a.get("reviewNote"))})
    subs = []
    for g in paged(f"/v1/apps/{aid}/subscriptionGroups"):
        gl = _total(f"/v1/subscriptionGroups/{g['id']}/subscriptionGroupLocalizations")
        for x in paged(f"/v1/subscriptionGroups/{g['id']}/subscriptions"):
            i = x["id"]; a = x["attributes"]
            av = _get_one(f"/v1/subscriptions/{i}/subscriptionAvailability")
            terr = _total(f"/v1/subscriptionAvailabilities/{av['id']}/availableTerritories") if av else 0
            subs.append({"kind": "sub", "id": i, "pid": a.get("productId"), "state": a.get("state"), "type": a.get("subscriptionPeriod"),
                         "group": g["attributes"].get("referenceName"), "groupLocs": gl,
                         "shot": _get_one(f"/v1/subscriptions/{i}/appStoreReviewScreenshot"),
                         "locs": _total(f"/v1/subscriptions/{i}/subscriptionLocalizations"),
                         "prices": _total(f"/v1/subscriptions/{i}/prices"), "terr": terr,
                         "reviewNote": bool(a.get("reviewNote"))})
    return rows, subs

def _blockers(r):
    out = []
    if r["state"] == "MISSING_METADATA":
        if not r["shot"]: out.append("no review screenshot")
        elif _shot_state(r["shot"]) != "COMPLETE": out.append(f"review screenshot {_shot_state(r['shot'])}")
        if not r["locs"]: out.append("no localizations")
        if not r["prices"]: out.append("no price")
        if not r["terr"]: out.append("no territories")
        if r["kind"] == "sub" and not r["groupLocs"]: out.append("subscription group has no localization")
        if not out: out.append("MISSING_METADATA but all checked fields present (check ASC page: e.g. tax category / agreements)")
    elif r["state"] in ("REJECTED", "DEVELOPER_ACTION_NEEDED", "DEVELOPER_REMOVED_FROM_SALE", "REMOVED_FROM_SALE"):
        out.append(f"state {r['state']}")
    return out

def cmd_iap_status():
    rows, subs = _iap_rows()
    from collections import Counter
    for title, lst in (("In-app purchases", rows), ("Subscriptions", subs)):
        say(f"#### {title}: {len(lst)} " + str(dict(Counter(r['state'] for r in lst))))
        for r in lst:
            b = _blockers(r)
            say(f"- {r['pid']} [{r['type']}] {r['state']} shot={_shot_state(r['shot'])} locs={r['locs']} prices={r['prices']} "
                f"territories={r['terr']}" + (f" group={r['group']}(locs {r['groupLocs']})" if r['kind'] == 'sub' else "")
                + (f"  BLOCKER: {', '.join(b)}" if b else ""))
    nb = sum(1 for r in rows + subs if _blockers(r))
    say(f"- blockers: {nb} of {len(rows) + len(subs)} products; READY_TO_SUBMIT: {sum(1 for r in rows + subs if r['state'] == 'READY_TO_SUBMIT')}")

def cmd_iap_shots():
    """App Review screenshot for every IAP/subscription without one, from store/review/ (map.json: {productId: file, default: file})."""
    import hashlib
    root = os.environ.get("REVIEW_SHOTS_DIR") or "store/review"
    m = json.load(open(os.path.join(root, "map.json")))
    rows, subs = _iap_rows()
    done = skipped = failed = 0
    for r in rows + subs:
        if r["shot"] and _shot_state(r["shot"]) in ("COMPLETE", "UPLOAD_COMPLETE"):
            skipped += 1; continue
        fn = m.get(r["pid"]) or m.get("default")
        if not fn: say(f"- {r['pid']}: no file mapped"); failed += 1; continue
        try:
            if r["shot"]:   # a broken/unfinished one: replace it
                call("DELETE", (f"/inAppPurchaseAppStoreReviewScreenshots/" if r["kind"] == "iap" else "/subscriptionAppStoreReviewScreenshots/") + r["shot"]["id"])
            data = open(os.path.join(root, fn), "rb").read()
            kind, rel, rtype = (("inAppPurchaseAppStoreReviewScreenshots", "inAppPurchaseV2", "inAppPurchases") if r["kind"] == "iap"
                                else ("subscriptionAppStoreReviewScreenshots", "subscription", "subscriptions"))
            s = call("POST", f"/{kind}", {"data": {"type": kind, "attributes": {"fileName": os.path.basename(fn), "fileSize": len(data)},
                "relationships": {rel: {"data": {"type": rtype, "id": r["id"]}}}}})["data"]
            for op in s["attributes"].get("uploadOperations") or []:
                hdr = {h["name"]: h["value"] for h in op.get("requestHeaders") or []}
                up = requests.request(op["method"], op["url"], data=data[op["offset"]: op["offset"] + op["length"]], headers=hdr, timeout=120)
                if up.status_code >= 400: raise RuntimeError(f"upload -> {up.status_code}")
            call("PATCH", f"/{kind}/{s['id']}", {"data": {"type": kind, "id": s["id"],
                "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
            say(f"- {r['pid']}: uploaded {fn}"); done += 1
        except Exception as e:
            say(f"- {r['pid']}: ERROR {e}"); failed += 1
    say(f"- uploaded {done}, already had one {skipped}, failed {failed}")
    if failed: raise RuntimeError(f"{failed} screenshot failures")

def cmd_attach_build(number=None):
    if not number: raise RuntimeError("usage: attach_build <buildNumber>")
    aid = app_id()
    v, _ = editable_version()
    if not v: raise RuntimeError("no editable appStoreVersion")
    deadline = time.time() + 30 * 60; b = None
    while True:
        d = call("GET", "/builds", params={"filter[app]": aid, "filter[version]": number, "include": "preReleaseVersion", "limit": 5})
        pre = {x["id"]: x["attributes"].get("version") for x in d.get("included", []) if x["type"] == "preReleaseVersions"}
        b = d["data"][0] if d.get("data") else None
        st = b["attributes"].get("processingState") if b else "NOT_FOUND"
        if st == "VALID": break
        if st in ("FAILED", "INVALID"): raise RuntimeError(f"build {number} is {st}")
        if time.time() > deadline: raise RuntimeError(f"build {number} still {st} after 30 min")
        print(f"  build {number}: {st}, waiting", flush=True); time.sleep(60)
    a = b["attributes"]
    short = pre.get((b.get("relationships", {}).get("preReleaseVersion", {}).get("data") or {}).get("id"), "?")
    enc = a.get("usesNonExemptEncryption")
    say(f"- build {short} ({number}) VALID, expired {a.get('expired')}, usesNonExemptEncryption {enc}"
        + (" (Info.plist ITSAppUsesNonExemptEncryption=false answers it)" if enc is False else
           " (NOT answered: run `compliance`)" if enc is None else ""))
    if short != "?" and short != v["attributes"].get("versionString"):
        say(f"- WARNING: build marketing version {short} != store version {v['attributes'].get('versionString')}")
    call("PATCH", f"/appStoreVersions/{v['id']}/relationships/build", {"data": {"type": "builds", "id": b["id"]}})
    cur = call("GET", f"/appStoreVersions/{v['id']}/build").get("data")
    say(f"- version {v['attributes'].get('versionString')}: build attached = {cur['attributes'].get('version') if cur else 'NONE'}")

def cmd_submit(confirm=None):
    _diag = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "App", "Sources", "Diag.swift")
    if os.path.exists(_diag): sys.exit("App/Sources/Diag.swift (the test-build hang finder) is still in the code: remove it before a store submit")
    """Submits IAPs/subscriptions that are READY_TO_SUBMIT plus the editable version to App Review.
    Runs only as `submit yes`; anything else is a dry run."""
    real = confirm == "yes"
    say(f"- mode: {'SUBMIT' if real else 'DRY RUN (use `submit yes`)'}")
    aid = app_id()
    v, _ = editable_version()
    if not v: raise RuntimeError("no editable appStoreVersion")
    va = v["attributes"]
    bld = call("GET", f"/appStoreVersions/{v['id']}/build").get("data")
    say(f"- version {va.get('versionString')} {va.get('appStoreState')} release {va.get('releaseType')} build {bld['attributes'].get('version') if bld else 'NONE'}")
    if not bld: raise RuntimeError("no build attached (run attach_build <n>)")
    rows, subs = _iap_rows()
    for r in rows + subs:
        if r["state"] != "READY_TO_SUBMIT":
            say(f"- {r['pid']}: {r['state']}, not submitted" + (f" ({', '.join(_blockers(r))})" if _blockers(r) else "")); continue
        kind, rel, rtype = (("inAppPurchaseSubmissions", "inAppPurchaseV2", "inAppPurchases") if r["kind"] == "iap"
                            else ("subscriptionSubmissions", "subscription", "subscriptions"))
        if not real: say(f"- would POST /{kind} for {r['pid']}"); continue
        if "noiap" in sys.argv[1:] or "noiap" in " ".join(sys.argv[1:]): continue
        time.sleep(1.5)
        try:
            call("POST", f"/{kind}", {"data": {"type": kind, "relationships": {rel: {"data": {"type": rtype, "id": r["id"]}}}}})
            say(f"- {r['pid']}: submitted ({kind})")
        except RuntimeError as e:
            say(f"- {r['pid']}: submission ERROR {e}")
    open_states = ["READY_FOR_REVIEW", "WAITING_FOR_REVIEW", "IN_REVIEW", "UNRESOLVED_ISSUES"]
    ex = call("GET", "/reviewSubmissions", params={"filter[app]": aid, "filter[platform]": "IOS",
                                                   "filter[state]": ",".join(open_states), "limit": 5}).get("data", [])
    for x in ex: say(f"- existing reviewSubmission {x['id']}: {x['attributes'].get('state')}")
    if any(x["attributes"].get("state") in ("WAITING_FOR_REVIEW", "IN_REVIEW") for x in ex):
        say("- already submitted, nothing to do"); return
    if not real:
        say("- would create reviewSubmission (IOS), add item appStoreVersion, PATCH submitted=true"); return
    rs = next((x for x in ex if x["attributes"].get("state") == "READY_FOR_REVIEW"), None)
    if not rs:
        rs = call("POST", "/reviewSubmissions", {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
            "relationships": {"app": {"data": {"type": "apps", "id": aid}}}}})["data"]
        say(f"- reviewSubmission created {rs['id']}")
    items = call("GET", f"/reviewSubmissions/{rs['id']}/items", params={"include": "appStoreVersion", "limit": 50}).get("data", [])
    if not any(((i.get("relationships", {}).get("appStoreVersion") or {}).get("data") or {}).get("id") == v["id"] for i in items):
        it = call("POST", "/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
            "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": rs["id"]}},
            "appStoreVersion": {"data": {"type": "appStoreVersions", "id": v["id"]}}}}})["data"]
        say(f"- item added {it['id']} (appStoreVersion {va.get('versionString')})")
    else:
        say("- version already an item of this submission")
    # The In-App Event drafts go to review together with the version (their link and prize live in this build).
    for ev in paged(f"/v1/apps/{aid}/appEvents"):
        if ev["attributes"].get("eventState") not in ("DRAFT", "READY_FOR_REVIEW", "REJECTED"): continue
        try:
            it = call("POST", "/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
                "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": rs["id"]}},
                "appEvent": {"data": {"type": "appEvents", "id": ev["id"]}}}}})["data"]
            say(f"- item added {it['id']} (event {ev['attributes'].get('referenceName')})")
        except RuntimeError as e:
            say(f"- event {ev['attributes'].get('referenceName')}: NOT added: {e}")
    # Phased release: the update reaches players over 7 days and can be paused (anyone can still update by hand).
    try:
        call("POST", "/appStoreVersionPhasedReleases", {"data": {"type": "appStoreVersionPhasedReleases",
             "attributes": {"phasedReleaseState": "INACTIVE"},
             "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": v["id"]}}}}})
        say("- phased release on (7 days)")
    except RuntimeError as e:
        say(f"- phased release: {str(e)[:160]}")
    s = call("PATCH", f"/reviewSubmissions/{rs['id']}", {"data": {"type": "reviewSubmissions", "id": rs["id"],
        "attributes": {"submitted": True}}})["data"]
    say(f"- reviewSubmission {rs['id']}: {s['attributes'].get('state')}")
    v2 = call("GET", f"/appStoreVersions/{v['id']}")["data"]["attributes"]
    say(f"- version state now {v2.get('appStoreState')}")

def cmd_new_version(vs="1.0.1"):
    """After the previous version is live: open the next version (then meta_push, attach_build, submit with the owner's OK)."""
    v, vs_all = editable_version()
    if v: say(f"- editable version already exists: {v['attributes'].get('versionString')} ({_state(v['attributes'])})"); return
    v = call("POST", "/appStoreVersions", {"data": {"type": "appStoreVersions",
        "attributes": {"platform": "IOS", "versionString": vs},
        "relationships": {"app": {"data": {"type": "apps", "id": app_id()}}}}})["data"]
    say(f"- created appStoreVersion {vs} ({v['id']})")

def cmd_set_version(vs="1.0.0"):
    """Make the store version string match the build's CFBundleShortVersionString."""
    v, _ = editable_version()
    call("PATCH", f"/appStoreVersions/{v['id']}", {"data": {"type": "appStoreVersions", "id": v["id"], "attributes": {"versionString": vs}}})
    say(f"- version string -> {vs}")

def cmd_store_basics():
    """Category Games > Puzzle + Casual, price Free (USA base), availability. (Content rights declaration is the owner's to answer.)"""
    aid = app_id()
    info = editable_info()
    info = info[0] if isinstance(info, tuple) else info
    try:
        call("PATCH", f"/appInfos/{info['id']}", {"data": {"type": "appInfos", "id": info["id"], "relationships": {
            "primaryCategory": {"data": {"type": "appCategories", "id": "GAMES"}},
            "primarySubcategoryOne": {"data": {"type": "appCategories", "id": "GAMES_PUZZLE"}},
            "primarySubcategoryTwo": {"data": {"type": "appCategories", "id": "GAMES_CASUAL"}}}}})
        say("- category: Games / Puzzle, Casual")
    except Exception as e: say(f"- category ERROR {e}")
    try:
        pts = call("GET", f"/apps/{aid}/appPricePoints", params={"filter[territory]": "USA", "limit": 5}).get("data", [])
        free = next(p for p in pts if float(p["attributes"].get("customerPrice") or 0) == 0)
        call("POST", "/appPriceSchedules", {"data": {"type": "appPriceSchedules", "relationships": {
                "app": {"data": {"type": "apps", "id": aid}},
                "baseTerritory": {"data": {"type": "territories", "id": "USA"}},
                "manualPrices": {"data": [{"type": "appPrices", "id": "${p0}"}]}}},
            "included": [{"type": "appPrices", "id": "${p0}", "attributes": {"startDate": None},
                          "relationships": {"appPricePoint": {"data": {"type": "appPricePoints", "id": free["id"]}}}}]})
        say("- price: Free")
    except Exception as e: say(f"- price ERROR {e}")
    try:
        terr = [t["id"] for t in paged("/v1/territories", {"limit": 200})]
        call("POST", "/appAvailabilities", {"data": {"type": "appAvailabilities", "attributes": {"availableInNewTerritories": True},
            "relationships": {"app": {"data": {"type": "apps", "id": aid}},
                              "availableTerritories": {"data": [{"type": "territories", "id": t} for t in terr]}}}})
        say(f"- availability: {len(terr)} territories")
    except Exception as e: say(f"- availability: {e}")

def cmd_gc_version():
    """Enable Game Center for the editable store version (gameCenterAppVersions -> appStoreVersion)."""
    v, _ = editable_version()
    try:
        cur = call("GET", f"/appStoreVersions/{v['id']}/gameCenterAppVersion").get("data")
    except Exception as e:
        cur = None; say(f"- current: {str(e)[:200]}")
    if cur: say(f"- already linked: {cur['id']}"); return
    r = call("POST", "/gameCenterAppVersions", {"data": {"type": "gameCenterAppVersions",
        "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": v["id"]}}}}})
    say(f"- Game Center enabled for version: {r['data']['id']}")

def cmd_iap_submit(limit=None):
    """POST inAppPurchaseSubmissions / subscriptionSubmissions for READY_TO_SUBMIT products (throttled)."""
    rows, subs = _iap_rows()
    n = 0
    for r in rows + subs:
        if r["state"] != "READY_TO_SUBMIT": continue
        kind, rel, rtype = (("inAppPurchaseSubmissions", "inAppPurchaseV2", "inAppPurchases") if r["kind"] == "iap"
                            else ("subscriptionSubmissions", "subscription", "subscriptions"))
        time.sleep(2)
        try:
            call("POST", f"/{kind}", {"data": {"type": kind, "relationships": {rel: {"data": {"type": rtype, "id": r["id"]}}}}})
            say(f"- {r['pid']}: submitted")
        except RuntimeError as e:
            say(f"- {r['pid']}: ERROR {str(e)[:700]}")
        n += 1
        if limit and n >= int(limit): break

def cmd_cancel_review():
    """Withdraw the waiting reviewSubmission (to add first-time IAPs), version goes back to editable."""
    ex = call("GET", "/reviewSubmissions", params={"filter[app]": app_id(), "filter[platform]": "IOS"}).get("data", [])
    for x in ex:
        st = x["attributes"].get("state")
        if st in ("WAITING_FOR_REVIEW", "READY_FOR_REVIEW"):
            call("PATCH", f"/reviewSubmissions/{x['id']}", {"data": {"type": "reviewSubmissions", "id": x["id"], "attributes": {"canceled": True}}})
            say(f"- reviewSubmission {x['id']} ({st}) canceled")
        else:
            say(f"- reviewSubmission {x['id']}: {st}")

def cmd_versions():
    aid = app_id()
    for v in call("GET", f"/apps/{aid}/appStoreVersions", params={"limit": 20}).get("data", []):
        a = v["attributes"]
        b = call("GET", f"/appStoreVersions/{v['id']}/build").get("data")
        say(f"- {a.get('platform')} {a.get('versionString')} appStoreState={a.get('appStoreState')} appVersionState={a.get('appVersionState')} build={b['attributes'].get('version') if b else None} created={a.get('createdDate')}")
    for x in call("GET", "/reviewSubmissions", params={"filter[app]": aid, "limit": 10}).get("data", []):
        say(f"- reviewSubmission {x['id'][:8]} {x['attributes'].get('state')} submitted={x['attributes'].get('submittedDate')}")
    for b in call("GET", "/builds", params={"filter[app]": aid, "sort": "-uploadedDate", "limit": 3}).get("data", []):
        say(f"- build {b['attributes'].get('version')} processing={b['attributes'].get('processingState')}")

def cmd_sub_items():
    aid = app_id()
    for x in call("GET", "/reviewSubmissions", params={"filter[app]": aid, "limit": 3}).get("data", []):
        if x["attributes"].get("state") != "UNRESOLVED_ISSUES": continue
        r = requests.get(API + f"/reviewSubmissions/{x['id']}/items", headers={"Authorization": "Bearer " + token()}, timeout=60)
        from collections import Counter
        c = Counter()
        for it in r.json().get("data", []):
            kinds = [k for k, v in (it.get("relationships") or {}).items() if (v.get("data") if isinstance(v, dict) else None)]
            st = it["attributes"].get("state")
            c[(st, ",".join(kinds))] += 1
            if "appStoreVersion" in kinds: say(f"- VERSION ITEM {it['id']}: {json.dumps(it['attributes'])}")
        say(f"- items of {x['id'][:8]}: {dict(c)}")
    v = call("GET", f"/apps/{aid}/appStoreVersions", params={"limit": 1}).get("data", [])[0]
    b = call("GET", f"/appStoreVersions/{v['id']}/build").get("data")
    r = requests.get(API + f"/builds/{b['id']}", params={"include": "buildBundles"}, headers={"Authorization": "Bearer " + token()}, timeout=60)
    say(f"- build attrs: {json.dumps(r.json().get('data',{}).get('attributes',{}))[:800]}")

def cmd_resubmit():
    """Re-sends the review submission in UNRESOLVED_ISSUES (it already holds the
    version + IAPs) after a new build was attached, e.g. after an INVALID_BINARY."""
    aid = app_id()
    subs = call("GET", "/reviewSubmissions", params={"filter[app]": aid, "limit": 20}).get("data", [])
    for x in subs:  # an EMPTY draft submission blocks the resubmit: drop it
        if x["attributes"].get("state") == "READY_FOR_REVIEW":
            n = len(call("GET", f"/reviewSubmissions/{x['id']}/items").get("data", []))
            if n == 0:
                try:
                    call("PATCH", f"/reviewSubmissions/{x['id']}", {"data": {"type": "reviewSubmissions", "id": x["id"], "attributes": {"canceled": True}}})
                    say(f"- empty draft {x['id'][:8]} canceled")
                except Exception as e:
                    say(f"- empty draft {x['id'][:8]} not canceled: {str(e)[:200]}")
    for x in subs:
        if x["attributes"].get("state") == "UNRESOLVED_ISSUES":
            items = call("GET", f"/reviewSubmissions/{x['id']}/items", params={"limit": 50}).get("data", [])
            for it in items:  # a REJECTED version item must be marked resolved first
                if it["attributes"].get("state") == "REJECTED":
                    call("PATCH", f"/reviewSubmissionItems/{it['id']}", {"data": {"type": "reviewSubmissionItems", "id": it["id"], "attributes": {"resolved": True}}})
                    say(f"- item {it['id'][:8]} REJECTED -> resolved")
            say(f"- resubmitting {x['id'][:8]} with {len(items)} items")
            r = call("PATCH", f"/reviewSubmissions/{x['id']}", {"data": {"type": "reviewSubmissions", "id": x["id"], "attributes": {"submitted": True}}})
            say(f"- now: {r.get('data',{}).get('attributes',{}).get('state')}")
            return
    say("- no UNRESOLVED_ISSUES submission")

def cmd_app_avail(confirm=None):
    """Show app availability (v2); with `yes` and none set, make the app available in all territories."""
    aid = app_id()
    r = requests.get(API2 + f"/v1/apps/{aid}/appAvailabilityV2", headers={"Authorization": "Bearer " + token()}, timeout=60)
    say(f"- GET appAvailabilityV2: {r.status_code}")
    n = 0
    if r.status_code == 200 and r.json().get("data"):
        av = r.json()["data"]
        say(f"- availableInNewTerritories={av['attributes'].get('availableInNewTerritories')}")
        rr = requests.get(API2 + f"/v2/appAvailabilities/{av['id']}/territoryAvailabilities", params={"limit": 200},
                          headers={"Authorization": "Bearer " + token()}, timeout=60).json()
        avail = [x for x in rr.get("data", []) if x["attributes"].get("available")]
        n = len(avail)
        say(f"- territories listed {len(rr.get('data', []))}, available {n}; states {sorted(set(str(x['attributes'].get('contentStatuses')) for x in rr.get('data', [])))[:5]}")
    if n == 0 and confirm == "yes":
        # Mainland China needs a game ISBN licence, Korea a GRN rating: leave both out until we have them.
        terr = territories(); off = {"CHN", "KOR"}
        body = {"data": {"type": "appAvailabilities", "attributes": {"availableInNewTerritories": True},
                         "relationships": {"app": {"data": {"type": "apps", "id": aid}},
                                           "territoryAvailabilities": {"data": [{"type": "territoryAvailabilities", "id": f"${{{t}}}"} for t in terr]}}},
                "included": [{"type": "territoryAvailabilities", "id": f"${{{t}}}", "attributes": {"available": t not in off},
                              "relationships": {"territory": {"data": {"type": "territories", "id": t}}}} for t in terr]}
        call2("POST", "/v2/appAvailabilities", body)
        say(f"- app made available in {len(terr) - len(off)} territories (not {sorted(off)})")

if __name__ == "__main__":
    argv = (" ".join(sys.argv[1:]) or "status").split()
    c, args = argv[0], argv[1:]
    try:
        if c in ("meta_push", "shots_push"):
            {"meta_push": cmd_meta_push, "shots_push": cmd_shots_push}[c](set(",".join(args).split(",")) - {""} or None)
        elif c == "event_prep":
            cmd_event_prep(args[0] if args else None)
        elif c == "new_version":
            cmd_new_version(args[0] if args else "1.0.1")
        elif c in ("attach_build", "submit", "iap_submit", "app_avail"):
            {"attach_build": cmd_attach_build, "submit": cmd_submit, "iap_submit": cmd_iap_submit, "app_avail": cmd_app_avail}[c](args[0] if args else None)
        else:
            {"review_prep": cmd_review_prep, "iap_status": cmd_iap_status, "iap_shots": cmd_iap_shots, "status": cmd_status, "bundle": cmd_bundle, "testflight": cmd_testflight,
             "iaps": cmd_iaps, "iap_locs": cmd_iap_locs, "builds": cmd_builds, "compliance": cmd_compliance, "subs": cmd_subs, "gamecenter": cmd_gamecenter, "crashes": cmd_crashes, "certs": cmd_certs, "diag": cmd_diag, "certs_snapshot": cmd_certs_snapshot, "certs_revoke_new": cmd_certs_revoke_new, "certs_revoke_api": cmd_certs_revoke_api, "age_show": cmd_age_show, "review_show": cmd_review_show, "age_set": cmd_age_set,
             "meta_show": cmd_meta_show, "set_version": cmd_set_version, "store_basics": cmd_store_basics, "gc_version": cmd_gc_version, "cancel_review": cmd_cancel_review, "versions": cmd_versions, "sub_items": cmd_sub_items, "resubmit": cmd_resubmit}[c]()
        code = 0
    except Exception as e:
        say(f"- ERROR: {e}"); code = 1
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as f:
            f.write(f"### asc {c}\n" + "\n".join(OUT) + "\n")
    sys.exit(code)
