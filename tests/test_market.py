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


if __name__ == "__main__":
    test_merge_ledgers()
    test_daily_plan()
    print("Daily plan tests passed.")
