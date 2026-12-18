"""Checks for tools/market_dashboard.py's signal rules: glitch lows, supply-change events."""
import os
import sys
import time

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "tools"))
import market_dashboard as md  # noqa: E402


def test_clean_days():
    dm = {1: 280000, 2: 281000, 3: 279000, 4: 7600, 5: 282000, 6: 288000}  # day 4: one 76s Arcanite listing
    out = md.clean_days(dm)
    assert 4 not in out and len(out) == 5
    assert md.clean_days({1: 100, 2: 60, 3: 50}) == {1: 100, 2: 60, 3: 50}  # a real fall stays


def test_events():
    with open(md.EVENTS_FILE, encoding="utf-8") as fh:
        import json
        events = json.load(fh)["events"]
    ev = events[0]
    day = int(time.mktime(time.strptime(ev["date"], "%Y-%m-%d")) // 86400)
    got = md.load_events(day + 1)
    assert got["Death Lotus"][0] == day and got["Death Lotus"][1].startswith("more supply")
    assert got["Devilsaur Leather"][1].startswith("less supply")
    assert md.load_events(day + md.EVENT_DAYS) == {} or "Death Lotus" not in md.load_events(day + md.EVENT_DAYS)


if __name__ == "__main__":
    test_clean_days()
    test_events()
    print("Market dashboard tests passed.")


def row(item, **kw):
    r = {"item": item, "now": 100, "usual": 100, "vsUsual": 0, "soldPerDay": 1000, "held": 0, "heldValue": 0,
         "signal": "", "seen": 0, "cheapDay": None, "dearDay": None, "flipGain": None, "falling": False,
         "note": None, "chg1d": 0, "dearPct": 0}
    r.update(kw)
    return r


def test_merge_ledgers():
    tsm = [(1000, "buy", 7, 3, 15000.0)]
    prophet = [(1100, "buy", 7, 3, 14999.0), (2000, "buy", 8, 1, 43000.0)]  # the same buy, and one TSM missed
    out = md.merge_ledgers(tsm, prophet)
    assert out == [(1000, "buy", 7, 3, 15000.0), (2000, "buy", 8, 1, 43000.0)]


def test_daily_plan():
    rows = [
        row("Gromsblood", now=7600, usual=6000, vsUsual=0.27, held=30, heldValue=216600, signal="Sell"),
        row("Elixir of Shadow Power", now=14000, usual=23400, vsUsual=-0.40, signal="Buy", seen=2, dearDay="Wed"),
        row("Cheap Junk", now=40, usual=80, vsUsual=-0.5, signal="Buy"),  # not worth the trouble
        row("Draught", now=9000, usual=9000, cheapDay="Tue", dearDay="Thu", seen=3, flipGain=0.3),
        row("Falling Thing", now=9000, usual=9000, cheapDay="Tue", dearDay="Thu", seen=3, flipGain=0.3, falling=True),
        row("Demonsage", now=13500, usual=5000, vsUsual=1.7, signal="High"),
    ]
    trades = [{"item": "Large Radiant Shard", "unsold": 3, "bought": 3, "unsoldEach": 15000, "now": 12500,
               "unsoldGain": -9000, "lastBuy": 1},
              {"item": "Recipe: Transmute Undeath to Water", "unsold": 1, "bought": 1, "unsoldEach": 1202500,
               "now": 484400, "unsoldGain": 0, "lastBuy": 1}]
    plan, headline = md.daily_plan(rows, trades, "Tue", {"Demonsage"})
    got = {(p["group"], p["item"]): p for p in plan}
    assert ("Sell", "Gromsblood") in got
    assert ("Buy", "Elixir of Shadow Power") in got and ("Buy", "Cheap Junk") not in got
    assert got[("Buy", "Draught")]["action"] == "Buy today, list on Thu"
    assert ("Buy", "Falling Thing") not in got
    assert got[("Your positions", "Large Radiant Shard")]["action"].startswith("Hold")
    assert not any(p["item"].startswith("Recipe:") for p in plan)
    assert got[("Avoid", "Demonsage")]["action"] == "Don't buy"
    assert "170% above" in got[("Avoid", "Demonsage")]["why"]
    assert headline.startswith("Tue: 1 to sell or list, 2 to buy")


def test_addon_data():
    """The in-game data file loads and CraftPath's Market.lua reads it the same as the dashboard."""
    import tempfile
    from lupa.lua51 import LuaRuntime
    rows = [row('Arcanite "Bar"', now=280000, usual=300000, vsUsual=-0.0667, signal="Buy", cheapDay="Tue",
                dearDay="Sat", flipGain=0.21, seen=3, wkSun=0.02, wkMon=-0.01, wkTue=-0.08, wkWed=None,
                wkThu=0.0, wkFri=0.03, wkSat=0.1, bestTime="06:00–09:00")]
    plan = [{"group": "Buy", "item": 'Arcanite "Bar"', "action": "Buy up to 3", "why": "cheap\ntoday"}]
    trades = [{"item": "Dreamfoil", "bought": 20, "avgBuy": 4000, "sold": 10, "avgSell": 5000, "profit": 9000,
               "unsold": 10, "now": 4500, "unsoldGain": 2750}]
    built = int(time.time())
    with tempfile.TemporaryDirectory() as d:
        n = md.write_addon_data(d, built, "Tue: 1 to buy", plan, rows,
                                {'Arcanite "Bar"': [None, 290000, None, 280000]}, 20000, {"Dreamfoil"}, trades)
        assert n == 1
        toc = open(os.path.join(d, "_CraftPathMarket.toc"), encoding="utf-8").read()
        assert "## Interface:" in toc and toc.strip().endswith("Data.lua")
        src = open(os.path.join(d, "Data.lua"), encoding="utf-8").read()
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(src)
    here = os.path.dirname(os.path.abspath(__file__))
    with open(os.path.join(here, "..", "CraftPath", "Core", "Market.lua"), encoding="utf-8") as fh:
        market = fh.read()
    lua.execute("time = os.time; date = os.date; wipe = function(t) for k in pairs(t) do t[k] = nil end return t end; ns = { db = { watch = {}, prices = {}, history = {} }, Fire = function() end, On = function() end, Listen = function() end, Prices = {} }")
    lua.eval("function(src) return loadstring(src, '@Market.lua') end")(market)("CraftPath", lua.globals().ns)
    M = lua.globals().ns.Market
    r = M.Item('Arcanite "Bar"')
    assert r.source == "dashboard" and r.now == 280000 and r.usual == 300000 and r.signal == "Buy"
    assert r.cheapDay == "Tue" and r.bestTime == "06:00–09:00" and abs(r.flipGain - 0.21) < 1e-9
    assert r.wk[3] == -0.08 and r.wk[4] is None  # Sun=1: Tue is 3; Wed had no data
    days = [(r.days[i][1], r.days[i][2]) for i in range(1, len(r.days) + 1)]
    assert days == [(19998, 290000), (20000, 280000)], days
    p, headline, src_ = M.Plan()
    assert p[1].item == 'Arcanite "Bar"' and p[1].why == "cheap\ntoday" and headline == "Tue: 1 to buy"
    assert M.IsWatched("Dreamfoil")
    assert lua.globals().CraftPathMarketData.trades[1].unsoldGain == 2750


if __name__ == "__main__":
    test_merge_ledgers()
    test_daily_plan()
    test_addon_data()
    print("Daily plan tests passed.")
