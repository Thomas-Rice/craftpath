#!/usr/bin/env python3
"""Builds the data for the private WoW Forever market dashboard.

Reads, from the player's PC:
  * CraftPath's SavedVariables (CraftPath.lua): every auction price CraftPath has seen, with
    when it saw it, its daily-low history and its hour-by-hour notes (CraftPath 0.18+).
  * TSM's AppHelper data (AppData.lua): the realm's lowest buyout for every item, refreshed
    about hourly by the TSM app, plus the region's sales per day and its usual price.
  * TSM's SavedVariables (TradeSkillMaster.lua): what each character holds (bags, bank, mail,
    auctions), to say what to sell, and TSM's record of every auction buy and sale.
and keeps a longer history than the game does, in a state folder (history.json: a daily low
per item for 120 days; intraday.json: one price per item per hour for 30 days).

Writes, for the dashboard:
  market.json    {rows, meta}: one row per item worth following (signals, trends, best time,
                 cheapest and dearest weekday and the gain from buying on one, selling on the other)
  timing.json    {rows, meta}: hour-of-day and day-of-week pattern per item and for all
                 materials, as % against the item's usual price
  history.json   {days: [...], items: {name: [daily low or null, ...]}} for the page's charts
  intraday.json  {items: {name: [[unix hour, price], ...]}} for watched, held and flagged items
  trades.json    {rows, meta}: per item you bought on the auction house, what you paid, what you
                 sold for, profit on the ones sold (first in, first out) and what's still unsold
  plan.json      {rows, meta}: what to do today (sell, buy, list, your positions, avoid), one row
                 per action with the reason, and a one-line headline in meta

Usage:
  market_dashboard.py --cp CraftPath.lua --tsm-app AppData.lua --tsm-sv TradeSkillMaster.lua
                      --state DIR --out DIR [--watch watch.json] [--realm PvP-Horde]
"""
import argparse
import csv
import io
import glob
import json
import os
import re
import statistics
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
DATA_DIR = os.path.join(HERE, "..", "CraftPath", "Data")

HISTORY_DAYS = 120
INTRADAY_DAYS = 30
PAGE_HISTORY_DAYS = 60
PAGE_INTRADAY_DAYS = 21
USUAL_DAYS = 14          # "usual price" = median daily low over this many days
MIN_SOLD_PER_DAY = 20    # region sales a day for an item to be followed without other reason
MIN_PRICE = 500          # 5s: cheaper items aren't followed unless watched, held or a material
MIN_TIMING_POINTS, MIN_TIMING_DAYS = 10, 3
EVENT_DAYS = 14          # how long a supply change (data/market-events.json) is taken into account
FALLING_7D = -0.15       # a 7-day trend this low (or a fresh low) means "still falling": no Buy signal
GLITCH = 0.35            # a daily low under 35% of the days around it is a one-off listing, not a price
EVENTS_FILE = os.path.join(HERE, "..", "data", "market-events.json")


# --- reading -----------------------------------------------------------------------------

def lua_table(path, var):
    from lupa import lua51
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    with open(path, encoding="utf-8", errors="replace") as fh:
        lua.execute(fh.read())
    return lua, lua.globals()[var]


def to_py(lua_type, t):
    if lua_type(t) == "table":
        keys = list(t.keys())
        if keys and all(isinstance(k, int) for k in keys) and sorted(keys) == list(range(1, len(keys) + 1)):
            return [to_py(lua_type, t[k]) for k in sorted(keys)]
        return {str(k): to_py(lua_type, t[k]) for k in keys}
    return t


def read_craftpath(path):
    from lupa.lua51 import lua_type
    _, db = lua_table(path, "CraftPathDB")
    prices = to_py(lua_type, db["prices"]) if db["prices"] else {}
    history = to_py(lua_type, db["history"]) if db["history"] else {}
    timing = to_py(lua_type, db["timing"]) if db["timing"] else {}
    ids = to_py(lua_type, db["ids"]) if db["ids"] else {}
    return prices, history, timing, ids


def read_cp_watch(path):
    """The watchlist kept in game: (watched names, names unwatched in game)."""
    from lupa.lua51 import lua_type
    _, db = lua_table(path, "CraftPathDB")
    watch = to_py(lua_type, db["watch"]) if db["watch"] else {}
    unwatch = to_py(lua_type, db["unwatch"]) if db["unwatch"] else {}
    return ({n for n, on in (watch or {}).items() if on} if isinstance(watch, dict) else set(),
            set(unwatch) if isinstance(unwatch, dict) else set())


def read_tsm_app(path, realm):
    """{kind: {"t": downloadTime, "rows": {itemId: {field: value}}}} for the realm and region."""
    with open(path, encoding="utf-8") as fh:
        src = fh.read()
    out = {}
    pat = r'LoadData\("([A-Z_]+)","([^"]+)",\[\[return \{downloadTime=(\d+),fields=\{([^}]*)\},data=\{(.*?)\}\}\]\]'
    for m in re.finditer(pat, src, re.S):
        kind, where, dt, fields, data = m.groups()
        if where != realm and not kind.startswith(("AUCTIONDB_REGION", "AUCTIONDB_COMMODITY")):
            continue
        fields = [f.strip('"') for f in fields.split(",")]
        rows = {}
        for r in re.findall(r"\{([^{}]*)\}", data):
            parts = r.split(",")
            key = parts[0].strip('"')
            if not key.isdigit():
                continue
            vals = {}
            for f, v in zip(fields[1:], parts[1:]):
                try:
                    vals[f] = int(v, 32)
                except ValueError:
                    pass
            rows[int(key)] = vals
        out[kind] = {"t": int(dt), "rows": rows}
    return out


def read_holdings(path):
    """{itemId: {"total": n, "where": {"Character": n}}} across characters."""
    if not path or not os.path.exists(path):
        return {}
    with open(path, encoding="utf-8", errors="replace") as fh:
        s = fh.read()
    out = {}
    pat = r'\["s@([^"]*)@internalData@(bagQuantity|bankQuantity|mailQuantity|auctionQuantity|reagentBankQuantity)"\] = \{(.*?)\n\}'
    for m in re.finditer(pat, s, re.S):
        who = m.group(1).split(" - ")[0]
        for item, n in re.findall(r'\["i:(\d+)"\] = (\d+)', m.group(3)):
            e = out.setdefault(int(item), {"total": 0, "where": {}})
            e["total"] += int(n)
            e["where"][who] = e["where"].get(who, 0) + int(n)
    return out


def read_tsm_ledger(path):
    """TSM's auction buys and sales, oldest first: [(time, kind, item id, qty, price each)].
    Buy prices are what was paid; sale prices are what came in, after the auction cut."""
    if not path or not os.path.exists(path):
        return []
    with open(path, encoding="utf-8", errors="replace") as fh:
        s = fh.read()
    out = []
    for kind, field in (("buy", "csvBuys"), ("sell", "csvSales")):
        for m in re.finditer(r'\["r@[^"]*@internalData@%s"\] = "((?:[^"\\]|\\.)*)"' % field, s):
            text = m.group(1).encode("latin-1", "backslashreplace").decode("unicode_escape", "replace")
            for r in csv.DictReader(io.StringIO(text)):
                ident = re.match(r"i:(\d+)", r.get("itemString") or "")
                if not ident or r.get("source") != "Auction":
                    continue
                try:
                    out.append((int(r["time"]), kind, int(ident.group(1)), int(r["quantity"]), float(r["price"])))
                except (TypeError, ValueError):
                    continue
    out.sort()
    return out


def read_prophet_ledger(path, id_of):
    """Prophet's auction buys and sales (it records any auction purchase and every sale mail),
    in read_tsm_ledger's form. Sales with an unknown quantity (qx) are left out."""
    if not path or not os.path.exists(path):
        return []
    from lupa.lua51 import lua_type
    try:
        _, db = lua_table(path, "ProphetDB")
        events = to_py(lua_type, db["ledger"]["events"]) if db and db["ledger"] and db["ledger"]["events"] else []
    except Exception:  # noqa: BLE001 - a half-written file shouldn't stop the dashboard
        return []
    if isinstance(events, dict):
        events = [events[k] for k in sorted(events, key=int)]
    out = []
    for e in events:
        if not isinstance(e, dict) or e.get("k") not in ("buy", "sell") or e.get("qx"):
            continue
        item, q, gold = id_of.get(e.get("n")), e.get("q") or 0, e.get("g") or 0
        if item and q > 0 and gold:
            out.append((int(e["t"]), e["k"], int(item), int(q), abs(gold) / q))
    return out


def merge_ledgers(primary, extra):
    """TSM's records plus Prophet's, without counting a trade twice: an extra record matching a
    primary one (same kind, item and quantity, within 15 minutes, price within 3%) is dropped."""
    out = list(primary)
    for rec in extra:
        t, kind, item, q, price = rec
        if not any(k == kind and i == item and n == q and abs(tt - t) <= 900 and abs(p - price) <= 0.03 * max(p, price, 1)
                   for tt, k, i, n, p in primary):
            out.append(rec)
    out.sort()
    return out


def trades(ledger, name_of, held_of, price_of, since):
    """Per item bought on the auction house: bought/sold since `since`, profit on sales matched
    first in, first out against earlier buys, and unsold copies (capped at what you hold)."""
    per = {}
    for t, kind, item, q, price in ledger:
        e = per.setdefault(item, {"lots": [], "bought": 0, "spent": 0.0, "sold": 0, "earned": 0.0,
                                  "matched": 0, "cost": 0.0, "got": 0.0, "lastBuy": None, "lastSell": None})
        if kind == "buy":
            e["lots"].append([q, price])
            e["lastBuy"] = t
            if t >= since:
                e["bought"] += q
                e["spent"] += q * price
        else:
            left, cost, got = q, 0.0, 0
            while left and e["lots"]:
                lot = e["lots"][0]
                take = min(left, lot[0])
                cost, got, left, lot[0] = cost + take * lot[1], got + take, left - take, lot[0] - take
                if lot[0] <= 0:
                    e["lots"].pop(0)
            e["lastSell"] = t
            if t >= since:
                e["sold"] += q
                e["earned"] += q * price
                e["matched"] += got
                e["cost"] += cost
                e["got"] += got * price
    rows = []
    for item, e in per.items():
        if not e["lastBuy"] or (e["bought"] == 0 and e["sold"] == 0):
            continue
        held = held_of(item)
        lots = e["lots"]
        extra = sum(l[0] for l in lots) - held
        while extra > 0 and lots:  # the oldest copies went first (crafting, vendor, ...)
            take = min(extra, lots[0][0])
            lots[0][0] -= take
            extra -= take
            if lots[0][0] <= 0:
                lots.pop(0)
        unsold = sum(l[0] for l in lots)
        unsold_each = sum(l[0] * l[1] for l in lots) / unsold if unsold else None
        name = name_of.get(item) or "Item %d" % item
        now = price_of(name)
        rows.append({
            "item": name, "id": item,
            "bought": e["bought"], "avgBuy": round(e["spent"] / e["bought"]) if e["bought"] else None,
            "spent": round(e["spent"]),
            "sold": e["sold"], "avgSell": round(e["earned"] / e["sold"]) if e["sold"] else None,
            "earned": round(e["earned"]),
            "profit": round(e["got"] - e["cost"]) if e["matched"] else None, "matched": e["matched"],
            "profitEach": round((e["got"] - e["cost"]) / e["matched"]) if e["matched"] else None,
            "unsold": unsold, "unsoldEach": round(unsold_each) if unsold_each else None,
            "now": now, "unsoldGain": round(unsold * (now * 0.95 - unsold_each)) if unsold and now else None,
            "lastBuy": e["lastBuy"], "lastSell": e["lastSell"],
            "last": max(e["lastBuy"] or 0, e["lastSell"] or 0),
        })
    rows.sort(key=lambda r: -r["last"])
    return rows


def g(copper):
    """Copper as the game shows it: 1.25g, 34s, 7c."""
    if copper is None:
        return "?"
    copper = int(round(copper))
    if copper >= 10000:
        return "%.2fg" % (copper / 10000)
    if copper >= 100:
        return "%ds" % (copper // 100)
    return "%dc" % copper


def pc(v):
    return "%+d%%" % round(v * 100)


def pct(v):
    """A size without its sign, for 'x% above' and 'x% under'."""
    return "%d%%" % abs(round(v * 100))


RECIPE_RE = re.compile(r"^(Recipe|Pattern|Formula|Schematic|Plans|Manual|Design):")


def daily_plan(rows, trade_rows, weekday, watched):
    """Today's actions, most useful first in each group. weekday is 'Mon'...'Sun' (local)."""
    plan = []

    def add(group, r, action, why):
        plan.append({"group": group, "order": len([p for p in plan if p["group"] == group]),
                     "item": r["item"], "action": action, "why": why, "now": r.get("now")})

    by = {r["item"]: r for r in rows}
    # worth the trouble: 300+ sell a day across the region, usually 50s or more each
    busy = [r for r in rows if r["soldPerDay"] >= 300 and r["usual"] >= 5000 and not RECIPE_RE.match(r["item"])]

    # 1. Sell: things you hold that are well above their usual price, biggest value first
    sells = sorted([r for r in rows if r["held"] and r["signal"] == "Sell" and r["heldValue"] >= 10000],
                   key=lambda r: -r["heldValue"])
    for r in sells[:6]:
        add("Sell", r, "Sell %d at about %s" % (r["held"], g(r["now"])),
            "%s above its usual %s; worth about %s after the cut." % (pct(r["vsUsual"]), g(r["usual"]), g(r["heldValue"])))
    # ... and things you hold whose usual dearest day is today
    sold = {r["item"] for r in sells[:6]}
    for r in sorted([r for r in rows if r["held"] and r["item"] not in sold and r.get("dearDay") == weekday
                     and (r.get("seen") or 0) >= 2 and r["heldValue"] >= 10000 and not r.get("note")
                     and r["vsUsual"] >= 0], key=lambda r: -r["heldValue"])[:4]:
        add("List today", r, "List %d today" % r["held"],
            "%s is usually its dearest day (%s on the week, seen %d weeks); now %s." % (
                weekday, pc(r["dearPct"]), r["seen"], g(r["now"])))

    # 2. Buy: real discounts that have stopped falling, on markets busy enough to sell back into
    buys = sorted([r for r in busy if r["signal"] == "Buy"], key=lambda r: r["vsUsual"])[:5]
    for r in buys:
        dear = (" Usually dearest on %s." % r["dearDay"]) if r.get("dearDay") and (r.get("seen") or 0) >= 2 else ""
        add("Buy", r, "Buy at %s or less" % g(r["now"]),
            "%s under its usual %s, at its two-week low and no longer falling; about %s sell a day.%s" % (
                pct(r["vsUsual"]), g(r["usual"]), "{:,}".format(int(r["soldPerDay"])), dear))
    # ... and weekly flips whose cheap day is today
    bought = {r["item"] for r in buys}
    flips = [r for r in busy if r["item"] not in bought and r.get("cheapDay") == weekday and (r.get("seen") or 0) >= 2
             and 0.15 <= (r.get("flipGain") or 0) <= 1.5 and not r.get("falling") and not r.get("note")
             and r["signal"] not in ("High", "Sell")]
    for r in sorted(flips, key=lambda r: -r["flipGain"])[:4]:
        add("Buy", r, "Buy today, list on %s" % r["dearDay"],
            "%s is usually its cheapest day and %s its dearest: about %s after the cut (seen %d weeks). Now %s." % (
                weekday, r["dearDay"], pc(r["flipGain"]), r["seen"], g(r["now"])))

    # 3. Your positions: things you bought that you still hold
    for t in sorted([t for t in trade_rows if t["unsold"] and t["bought"] and t["unsoldEach"]
                     and not RECIPE_RE.match(t["item"])  # recipes are bought to learn, not to resell
                     and t["unsold"] * t["unsoldEach"] >= 10000], key=lambda t: -t["unsold"] * t["unsoldEach"])[:8]:
        r = by.get(t["item"], {"item": t["item"], "now": t["now"]})
        paid, now_p = t["unsoldEach"], t["now"]
        even = paid / 0.95
        if now_p is None:
            continue
        if now_p >= even * 1.05:
            action, why = "Sell", "Now %s; you paid %s each, so selling makes about %s on %d." % (
                g(now_p), g(paid), g(t["unsoldGain"]), t["unsold"])
        elif r.get("dearDay") == weekday and (r.get("seen") or 0) >= 2 and now_p >= even:
            action, why = "List today", "Usually dearest today; now %s against %s paid." % (g(now_p), g(paid))
        else:
            action = "Hold"
            why = "Now %s; you paid %s each. Break-even after the cut is %s." % (g(now_p), g(paid), g(even))
            if r.get("dearDay") and (r.get("seen") or 0) >= 2:
                why += " Usually dearest on %s." % r["dearDay"]
        add("Your positions", r, "%s %d" % (action, t["unsold"]), why)

    # 4. Avoid: watched items that are dear, still falling or waiting for a new price
    for r in [by[n] for n in sorted(watched) if n in by]:
        if r["signal"] == "High":
            add("Avoid", r, "Don't buy", "%s above its usual %s." % (pct(r["vsUsual"]), g(r["usual"])))
        elif r["signal"] == "Falling":
            add("Avoid", r, "Not yet", "Cheap (%s under usual) but still falling: wait for it to stop making new lows."
                % pct(r["vsUsual"]))
        elif r["signal"] == "Wait":
            add("Avoid", r, "Wait", "Its supply just changed (%s): its new price hasn't settled." % (r.get("note") or ""))

    moves = [r["chg1d"] for r in busy if r.get("chg1d") is not None]
    mood = statistics.median(moves) if moves else 0
    trend = "flat" if abs(mood) < 0.02 else ("up %d%%" % round(mood * 100) if mood > 0 else "down %d%%" % round(-mood * 100))
    n = lambda k: len([p for p in plan if p["group"] == k])
    parts = []
    if n("Sell") + n("List today"):
        parts.append("%d to sell or list" % (n("Sell") + n("List today")))
    if n("Buy"):
        parts.append("%d to buy" % n("Buy"))
    headline = "%s: %s. The market is %s since yesterday." % (
        weekday, ", ".join(parts) if parts else "nothing worth doing today", trend)
    return plan, headline


def materials():
    """Names of everything a CraftPath recipe uses or makes."""
    names = set()
    for f in glob.glob(os.path.join(DATA_DIR, "*.lua")):
        with open(f, encoding="utf-8") as fh:
            for line in fh:
                p = line.strip().split("|")
                if len(p) > 8 and p[1].isdigit():
                    names.add(p[0])
                    for part in p[8].split(";"):
                        names.add(part.split("*")[0])
    return names


# --- state ---------------------------------------------------------------------------------

def load_json(path, default):
    if os.path.exists(path):
        with open(path, encoding="utf-8") as fh:
            return json.load(fh)
    return default


def lua_value(v):
    """A Python value as Lua source (None becomes false so arrays keep their length)."""
    if v is None:
        return "false"
    if v is True:
        return "true"
    if v is False:
        return "false"
    if isinstance(v, int):
        return str(v)
    if isinstance(v, float):
        return repr(round(v, 4))
    if isinstance(v, str):
        return '"' + v.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "") + '"'
    if isinstance(v, (list, tuple)):
        return "{" + ",".join(lua_value(x) for x in v) + "}"
    if isinstance(v, dict):
        return "{" + ",".join("[" + lua_value(str(k)) + "]=" + lua_value(x) for k, x in v.items()) + "}"
    raise TypeError(type(v))


# The short field names CraftPath's Core/Market.lua reads (FIELDS there)
ADDON_FIELDS = {"now": "n", "usual": "u", "vsUsual": "v", "low14": "l", "high14": "h", "chg1d": "d1", "chg7d": "d7",
                "signal": "s", "falling": "fa", "note": "no", "soldPerDay": "sp", "held": "ho", "heldValue": "hv",
                "cheapDay": "cd", "dearDay": "dd", "cheapPct": "cp", "dearPct": "dp", "flipGain": "fg", "seen": "se",
                "bestTime": "bt", "bestPct": "bp"}
ADDON_HISTORY_DAYS = 60


def write_addon_data(folder, built, headline, plan, rows, hist_series, last_day, watch, trade_rows):
    """The market data as a tiny addon (_CraftPathMarket) so CraftPath's Market tab can show it in game.
    WoW only reads addon files at login or /reload, so the data is as fresh as the last update before that."""
    os.makedirs(folder, exist_ok=True)
    items = {}
    for r in rows:
        e = {short: r.get(long) for long, short in ADDON_FIELDS.items() if r.get(long) not in (None, "", False, 0)
             or long in ("now", "usual")}
        e["wk"] = [r.get("wk" + DAY_NAMES[w]) for w in range(1, 8)]
        if not any(x is not None for x in e["wk"]):
            del e["wk"]
        series = hist_series.get(r["item"])
        if series:
            hd = [int(x) if x else None for x in series[-ADDON_HISTORY_DAYS:]]
            while hd and hd[0] is None:
                hd.pop(0)
            if hd:
                e["hd"] = hd
        items[r["item"]] = e
    data = {
        "v": 1, "built": built, "histDay": last_day, "headline": headline,
        "plan": [{"g": p["group"], "i": p["item"], "a": p["action"], "w": p["why"]} for p in plan],
        "watch": sorted(watch),
        "trades": [{k: t.get(k) for k in ("item", "bought", "avgBuy", "sold", "avgSell", "profit", "unsold", "now",
                                          "unsoldGain")} for t in trade_rows[:200]],
        "items": items,
    }
    toc = ("## Interface: 16001, 120100\n## Title: CraftPath Market data\n"
           "## Notes: Written by the market dashboard's scheduled update. CraftPath's Market tab reads it.\n"
           "## Author: CraftPath\n## Version: %s\n\nData.lua\n"
           % time.strftime("%Y.%m.%d.%H%M", time.gmtime(built)))
    lua = ("-- Written by tools/market_dashboard.py at %s. Don't edit: the next update replaces it.\n"
           "CraftPathMarketData = %s\n" % (time.strftime("%Y-%m-%d %H:%M UTC", time.gmtime(built)), lua_value(data)))
    for name, text in (("_CraftPathMarket.toc", toc), ("Data.lua", lua)):
        path = os.path.join(folder, name)
        with open(path + ".tmp", "w", encoding="utf-8", newline="\n") as fh:
            fh.write(text)
        os.replace(path + ".tmp", path)
    return len(items)


def save_json(path, data):
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(data, fh, separators=(",", ":"), ensure_ascii=False)
    os.replace(tmp, path)


def note_day(hist, name, item_id, day, price):
    e = hist.setdefault(name, {"id": item_id, "d": {}})
    if item_id:
        e["id"] = item_id
    k = str(day)
    if price > 0 and (k not in e["d"] or price < e["d"][k]):
        e["d"][k] = int(price)


def note_hour(intra, name, hour, price):
    pts = intra.setdefault(name, [])
    for p in pts[-48:]:
        if p[0] == hour:
            if price < p[1]:
                p[1] = int(price)
            return
    pts.append([hour, int(price)])


# --- analysis ------------------------------------------------------------------------------

def local_clock(hour):
    lt = time.localtime(hour * 3600)
    return lt.tm_hour, (lt.tm_wday + 1) % 7 + 1  # weekday 1 = Sunday, as in WoW's date()


def timing_profile(pts, usual_at):
    """Hour-of-day and weekday ratios against the usual price at the time."""
    hs, hn, ws, wn = {}, {}, {}, {}
    days = set()
    for hour, price in pts:
        u = usual_at(hour // 24)
        if not u:
            continue
        r = price / u
        h, w = local_clock(hour)
        hs[h] = hs.get(h, 0) + r
        hn[h] = hn.get(h, 0) + 1
        ws[w] = ws.get(w, 0) + r
        wn[w] = wn.get(w, 0) + 1
        days.add(hour // 24)
    n = sum(hn.values())
    if n < MIN_TIMING_POINTS or len(days) < MIN_TIMING_DAYS:
        return None
    mean = sum(hs.values()) / n
    hours = {h: (hs[h] / hn[h] / mean - 1, hn[h]) for h in hs}
    wdays = {w: (ws[w] / wn[w] / mean - 1, wn[w]) for w in ws}
    best = worst = None
    for start in range(24):
        s = c = 0
        for k in range(3):
            h = (start + k) % 24
            if h in hs:
                s += hs[h]
                c += hn[h]
        if c < 2:
            continue
        pct = s / c / mean - 1
        if best is None or pct < best[1]:
            best = (start, pct)
        if worst is None or pct > worst[1]:
            worst = (start, pct)
    bd = min(((w, v[0]) for w, v in wdays.items() if v[1] >= 2), key=lambda x: x[1], default=None)
    wd = max(((w, v[0]) for w, v in wdays.items() if v[1] >= 2), key=lambda x: x[1], default=None)
    return {"n": n, "days": len(days), "hours": hours, "wdays": wdays, "best": best, "worst": worst,
            "bestDay": bd, "worstDay": wd}


DAY_NAMES = ["", "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
AH_CUT = 0.05


def clean_days(dm):
    """Drop one-off daily lows (a single silly listing) that are far under the days around them."""
    out = dict(dm)
    for d, v in dm.items():
        around = [dm[x] for x in range(d - 3, d + 4) if x != d and x in dm]
        if len(around) >= 3 and v < GLITCH * statistics.median(around):
            del out[d]
    return out


def load_events(today):
    """Supply changes from the last EVENT_DAYS days: {item: (first day of the change, note)}."""
    try:
        with open(EVENTS_FILE, encoding="utf-8") as fh:
            events = json.load(fh).get("events", [])
    except (OSError, ValueError):
        return {}
    out = {}
    for ev in events:
        try:
            day = int(time.mktime(time.strptime(ev["date"], "%Y-%m-%d")) // 86400)
        except (KeyError, ValueError):
            continue
        if today - day >= EVENT_DAYS:
            continue
        for kind, label in (("more", "more supply"), ("less", "less supply")):
            for item in ev.get(kind, []):
                out[item] = (day, "%s since %s (%s)" % (label, time.strftime("%d %b", time.strptime(ev["date"], "%Y-%m-%d")).lstrip("0"), ev.get("title", "")))
    return out


def weekly_profile(dm):
    """Day-of-week pattern from daily lows: each day against the median of the week around it
    (3 days either side), so a rising or falling market doesn't look like a cheap weekday.
    Returns {weekday 1..7 (Sunday first): (pct, n)} and how many weeks it spans."""
    by = {}
    days = sorted(dm)
    for d in days:
        win = [dm[k] for k in range(d - 3, d + 4) if k in dm]
        if len(win) < 4:
            continue
        med = statistics.median(win)
        if med <= 0:
            continue
        w = (time.gmtime(d * 86400).tm_wday + 1) % 7 + 1
        by.setdefault(w, []).append(min(3.0, max(0.33, dm[d] / med)))  # one odd listing can't swing it
    if not by:
        return {}, 0
    out = {w: (statistics.median(v) - 1, len(v)) for w, v in by.items()}
    weeks = (days[-1] - days[0] + 1) / 7
    return out, weeks


def weekly_flip(prof):
    """Cheapest and dearest weekday and the gain from buying on one and selling on the other,
    after the auction house cut. "seen" is how many times the less-seen of the two days was
    seen: 1 is an early hint, 3+ a pattern."""
    ok = dict(prof)
    if len(ok) < 5:
        return None
    cheap = min(ok, key=lambda w: ok[w][0])
    dear = max(ok, key=lambda w: ok[w][0])
    gain = (1 + ok[dear][0]) / (1 + ok[cheap][0]) * (1 - AH_CUT) - 1
    return {"cheapDay": DAY_NAMES[cheap], "cheapPct": round(ok[cheap][0], 4),
            "dearDay": DAY_NAMES[dear], "dearPct": round(ok[dear][0], 4), "flipGain": round(gain, 4),
            "seen": min(ok[cheap][1], ok[dear][1]),
            **{"wk" + DAY_NAMES[w]: (round(prof[w][0], 4) if w in prof else None) for w in range(1, 8)}}


def build(args):
    now = int(time.time())
    today = now // 86400
    cur_hour = now // 3600
    os.makedirs(args.state, exist_ok=True)
    os.makedirs(args.out, exist_ok=True)
    hist = load_json(os.path.join(args.state, "history.json"), {"items": {}})["items"]
    intra = load_json(os.path.join(args.state, "intraday.json"), {"items": {}})["items"]
    watch = load_json(args.watch, []) if args.watch else []
    # ... plus what you watch in game (CraftPath's Market tab), less what you unwatched there
    try:
        cp_watch, cp_unwatch = read_cp_watch(args.cp)
    except Exception:
        cp_watch, cp_unwatch = set(), set()
    watch = sorted((set(watch) - cp_unwatch) | cp_watch)
    if args.watch_out:
        save_json(args.watch_out, watch)

    prices, cp_hist, cp_timing, ids = read_craftpath(args.cp)
    name_of = {}
    for n, v in prices.items():
        if v.get("id"):
            name_of.setdefault(int(v["id"]), n)
    for n, i in ids.items():
        try:
            name_of.setdefault(int(i), n)
        except (TypeError, ValueError):
            pass
    id_of = {n: i for i, n in name_of.items()}

    # 1. CraftPath: daily lows, latest scan prices and hourly notes
    for name, h in cp_hist.items():
        for e in (h if isinstance(h, list) else []):
            note_day(hist, name, id_of.get(name), int(e["d"]), e["p"])
    for name, v in prices.items():
        if v.get("p") and v.get("t"):
            note_day(hist, name, v.get("id"), int(v["t"]) // 86400, v["p"])
            if int(v["t"]) // 86400 > today - INTRADAY_DAYS:
                note_hour(intra, name, int(v["t"]) // 3600, v["p"])
    for name, e in cp_timing.items():
        for p in (e.get("pts") or []):
            if isinstance(p, list) and len(p) == 2:
                note_hour(intra, name, int(p[0]) // 3600, p[1])
                note_day(hist, name, id_of.get(name), int(p[0]) // 86400, p[1])

    # 2. TSM realm snapshot (about hourly)
    app = read_tsm_app(args.tsm_app, args.realm) if args.tsm_app else {}
    realm = app.get("AUCTIONDB_NON_COMMODITY_DATA", {"t": 0, "rows": {}})
    tsm_hour = realm["t"] // 3600
    for item_id, r in realm["rows"].items():
        name = name_of.get(item_id)
        if name and r.get("minBuyout"):
            note_hour(intra, name, tsm_hour, r["minBuyout"])
            note_day(hist, name, item_id, realm["t"] // 86400, r["minBuyout"])
    region_sale = app.get("AUCTIONDB_REGION_SALE", {"rows": {}})["rows"]
    realm_hist = app.get("AUCTIONDB_NON_COMMODITY_HISTORICAL", {"rows": {}})["rows"]

    # 3. prune state
    for name in list(hist):
        d = hist[name]["d"]
        for k in [k for k in d if int(k) <= today - HISTORY_DAYS]:
            del d[k]
        if not d:
            del hist[name]
    for name in list(intra):
        intra[name] = [p for p in intra[name] if p[0] > cur_hour - INTRADAY_DAYS * 24]
        intra[name].sort()
        if not intra[name]:
            del intra[name]
    save_json(os.path.join(args.state, "history.json"), {"v": 1, "items": hist})
    save_json(os.path.join(args.state, "intraday.json"), {"v": 1, "items": intra})

    holdings = read_holdings(args.tsm_sv)
    mats = materials()
    events = load_events(today)
    watched = set(watch)

    def usual_fn(days_map):
        cache = {}

        def usual_at(day):
            if day not in cache:
                vals = [days_map[d] for d in range(day - USUAL_DAYS, day + 1) if d in days_map]
                cache[day] = statistics.median(vals) if len(vals) >= 3 else None
            return cache[day]
        return usual_at

    rows, timing_rows, flagged = [], [], set()
    for name, e in hist.items():
        item_id = e.get("id") or id_of.get(name)
        dm = clean_days({int(k): v for k, v in e["d"].items()})
        if not dm:
            continue
        last_day = max(dm)
        if last_day < today - 3:
            continue  # not seen for days
        held = holdings.get(item_id, {}).get("total", 0) if item_id else 0
        sale = region_sale.get(item_id, {}) if item_id else {}
        sold = round(sale.get("regionSoldPerDay", 0) / 100, 1)
        pts = intra.get(name, [])
        now_price = pts[-1][1] if pts and pts[-1][0] >= cur_hour - 36 else dm[last_day]
        recent = [dm[d] for d in range(today - USUAL_DAYS + 1, today + 1) if d in dm]
        if len(recent) < 2 and name not in watched and not held:
            continue
        # after a supply change, only days since it say what's usual now
        event = events.get(name)
        settled = True
        if event:
            since = [dm[d] for d in range(event[0], today + 1) if d in dm]
            settled = len(since) >= 3
            if settled:
                recent = since
        usual = statistics.median(recent) if recent else now_price
        is_mat = name in mats
        follow = name in watched or held or is_mat or (sold >= MIN_SOLD_PER_DAY and usual >= MIN_PRICE)
        if not follow:
            continue
        low14, high14 = (min(recent), max(recent)) if recent else (now_price, now_price)
        d7 = [dm[d] for d in range(today - 6, today + 1) if d in dm]
        prev7 = [dm[d] for d in range(today - 13, today - 6) if d in dm]
        d1 = dm.get(today - 1)
        chg1 = (now_price / d1 - 1) if d1 else None
        chg7 = (statistics.median(d7) / statistics.median(prev7) - 1) if d7 and prev7 else None
        vs = now_price / usual - 1 if usual else 0
        normal = realm_hist.get(item_id, {}).get("historical") if item_id else None
        # still falling: a weak week, or today a fresh low well under the last three days
        prev3 = [dm[d] for d in range(today - 3, today) if d in dm]
        falling = (chg7 is not None and chg7 <= FALLING_7D) or (bool(prev3) and now_price < min(prev3) * 0.95)
        signal = ""
        if len(recent) >= 4 and (sold >= 5 or name in watched or held):
            if vs <= -0.10 and now_price <= low14 * 1.05:
                signal = "Falling" if falling else "Buy"
            elif vs >= 0.15 or (now_price >= high14 * 0.97 and vs >= 0.05):
                signal = "Sell" if held else "High"
        if event and not settled and signal in ("Buy", "Falling"):
            signal = "Wait"  # its new price hasn't settled yet
        prof = timing_profile(pts, usual_fn(dm)) if pts else None
        row = {
            "item": name, "id": item_id, "now": int(now_price), "usual": int(usual),
            "vsUsual": round(vs, 4), "low14": int(low14), "high14": int(high14),
            "chg1d": None if chg1 is None else round(chg1, 4), "chg7d": None if chg7 is None else round(chg7, 4),
            "normal": normal, "soldPerDay": sold, "held": held,
            "heldValue": int(held * now_price * 0.95) if held else 0, "signal": signal,
            "material": is_mat, "watched": name in watched, "days": len(recent),
            "falling": falling, "note": event[1] if event else None,
            "bestTime": None, "bestPct": None, "bestDay": None, "bestDayPct": None,
        }
        wprof, weeks = weekly_profile(dm)
        flip = weekly_flip(wprof)
        row.update({"cheapDay": None, "cheapPct": None, "dearDay": None, "dearPct": None, "flipGain": None,
                    "seen": 0, **{"wk" + DAY_NAMES[w]: None for w in range(1, 8)}, "weeks": round(weeks, 1)})
        if flip:
            row.update(flip)
        if prof and prof["best"]:
            s, pct = prof["best"]
            row["bestTime"] = "%02d:00–%02d:00" % (s, (s + 3) % 24)
            row["bestPct"] = round(pct, 4)
            if prof["bestDay"]:
                row["bestDay"] = DAY_NAMES[prof["bestDay"][0]]
                row["bestDayPct"] = round(prof["bestDay"][1], 4)
        rows.append(row)
        if signal or name in watched or held:
            flagged.add(name)
        if prof and (name in watched or held or signal or is_mat):
            for h, (pct, n) in sorted(prof["hours"].items()):
                timing_rows.append({"item": name, "kind": "hour", "slot": h, "pct": round(pct, 4), "n": n})
            for w, (pct, n) in sorted(prof["wdays"].items()):
                timing_rows.append({"item": name, "kind": "day", "slot": w, "pct": round(pct, 4), "n": n})

    # all materials together: pool their hour/day ratios
    pool_h, pool_w = {}, {}
    for name in mats:
        pts = intra.get(name)
        if not pts or name not in hist:
            continue
        dm = {int(k): v for k, v in hist[name]["d"].items()}
        ua = usual_fn(dm)
        for hour, price in pts:
            u = ua(hour // 24)
            if not u:
                continue
            h, w = local_clock(hour)
            pool_h.setdefault(h, []).append(price / u)
            pool_w.setdefault(w, []).append(price / u)
    alln = sum(len(v) for v in pool_h.values())
    if alln:
        mean = sum(sum(v) for v in pool_h.values()) / alln
        for h, v in sorted(pool_h.items()):
            timing_rows.append({"item": "All materials", "kind": "hour", "slot": h, "pct": round(sum(v) / len(v) / mean - 1, 4), "n": len(v)})
        for w, v in sorted(pool_w.items()):
            timing_rows.append({"item": "All materials", "kind": "day", "slot": w, "pct": round(sum(v) / len(v) / mean - 1, 4), "n": len(v)})

    # top movers today also get a chart
    movers = sorted((r for r in rows if r["chg1d"] is not None and r["soldPerDay"] >= MIN_SOLD_PER_DAY),
                    key=lambda r: abs(r["chg1d"]), reverse=True)[:40]
    flagged |= {r["item"] for r in movers}

    with open(os.path.abspath(__file__), encoding="utf-8") as fh:
        code = fh.read()
    stamp = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now))
    meta = [
        {"label": "market_dashboard.py", "value": code, "type": "code", "lang": "python"},
        {"label": "Inputs", "value": "CraftPath scans (CraftPath.lua), TSM realm data (AppData.lua, %s), TSM holdings (TradeSkillMaster.lua)"
            % time.strftime("%Y-%m-%d %H:%M UTC", time.gmtime(realm["t"])) if realm["t"] else "CraftPath scans"},
        {"label": "Built", "value": stamp},
        {"label": "Prices", "value": "copper; usual = median daily low over the last %d days" % USUAL_DAYS},
    ]
    rows.sort(key=lambda r: r["item"])
    save_json(os.path.join(args.out, "market.json"), {"rows": rows, "meta": meta})
    save_json(os.path.join(args.out, "timing.json"), {"rows": timing_rows, "meta": meta[1:]})

    page_names = {r["item"] for r in rows}
    days = list(range(today - PAGE_HISTORY_DAYS + 1, today + 1))
    hist_out = {}
    for name in page_names:
        dm = clean_days({int(k): v for k, v in hist[name]["d"].items()})
        series = [dm.get(d) for d in days]
        if any(v is not None for v in series):
            hist_out[name] = series
    save_json(os.path.join(args.out, "history.json"), {"days": [d * 86400 for d in days], "items": hist_out})
    intra_out = {}
    for name in flagged:
        pts = [p for p in intra.get(name, []) if p[0] > cur_hour - PAGE_INTRADAY_DAYS * 24]
        if pts:
            intra_out[name] = [[p[0] * 3600, p[1]] for p in pts]
    save_json(os.path.join(args.out, "intraday.json"), {"items": intra_out})

    # your trades: TSM's record of what you bought and sold on the auction house (90 days)
    now_of = {r["item"]: r["now"] for r in rows}

    def price_now(name):
        if name in now_of:
            return now_of[name]
        dm = hist.get(name, {}).get("d") or {}
        return dm[max(dm, key=int)] if dm else None
    id_of = {v: k for k, v in name_of.items()}
    ledger = merge_ledgers(read_tsm_ledger(args.tsm_sv), read_prophet_ledger(args.prophet, id_of))
    trade_rows = trades(ledger, name_of,
                        lambda i: holdings.get(i, {}).get("total", 0), price_now, now - 90 * 86400)
    save_json(os.path.join(args.out, "trades.json"), {"rows": trade_rows, "meta": [
        {"label": "Inputs", "value": "TSM's auction buys and sales (TradeSkillMaster.lua) and Prophet's (Prophet.lua), "
                                    "last 90 days; "
                                    "holdings from TSM; prices now from the market rows"},
        {"label": "Built", "value": stamp},
        {"label": "Profit", "value": "each sale against the oldest copies bought before it (first in, first out); "
                                     "sale money is after the 5% cut; copper"}]})
    weekday = time.strftime("%a", time.localtime(now))
    plan, headline = daily_plan(rows, trade_rows, weekday, watched)
    save_json(os.path.join(args.out, "plan.json"), {"rows": plan, "meta": [
        {"label": "Headline", "value": headline},
        {"label": "Built", "value": stamp},
        {"label": "Rules", "value": "Sell: held, Sell signal, worth 50s+. List today: held, usually dearest today. "
                                    "Buy: Buy signals on busy markets, or weekly flips whose cheap day is today. "
                                    "Your positions: what you bought and still hold. Avoid: watched items that are "
                                    "dear, falling or waiting for a new price."}]})
    addon_items = 0
    if args.addon_out:
        addon_items = write_addon_data(args.addon_out, now, headline, plan, rows, hist_out, today, watch, trade_rows)
    print(json.dumps({"addonItems": addon_items, "rows": len(rows), "timingRows": len(timing_rows), "historyItems": len(hist_out),
                      "intradayItems": len(intra_out), "stateItems": len(hist), "built": stamp,
                      "trades": len(trade_rows), "plan": len(plan), "headline": headline,
                      "tsmData": realm["t"]}))


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--cp", required=True)
    ap.add_argument("--tsm-app")
    ap.add_argument("--tsm-sv")
    ap.add_argument("--prophet", help="Prophet.lua (SavedVariables), for auction buys TSM missed")
    ap.add_argument("--state", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--watch")
    ap.add_argument("--realm", default="PvP-Horde")
    ap.add_argument("--addon-out", help="folder for the _CraftPathMarket addon (Interface/AddOns/_CraftPathMarket)")
    ap.add_argument("--watch-out", help="write the merged watchlist (file + in game) here")
    build(ap.parse_args(argv))


if __name__ == "__main__":
    sys.exit(main())
