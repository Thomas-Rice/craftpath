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
