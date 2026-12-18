"""StudyYield (Dedicated Study tracker) against the stubbed WoW API: a cast is recorded from the
loot message (and from the bags when there's no message), valued with CraftPath's scan price,
auction and vendor sales are matched to the oldest unsold essences (this character's first),
mail isn't counted twice, used essences count at their value then, and the window's views
fit. Also runs without CraftPath, on TradeSkillMaster's price."""
import os
import sys

from lupa import lua51

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_addon  # noqa: E402  (stubbed WoW API)

SY_ROOT = os.path.join(check_addon.ROOT, "..", "StudyYield")

EXTRA = r"""
C_Container.GetContainerNumSlots = function(bag) return (bag == 0) and 4 or 0 end
C_Container.GetContainerItemInfo = function(bag, slot)
  local e = __sybag[bag] and __sybag[bag][slot]
  if e then return { hyperlink = "|cffffffff|Hitem:" .. e.id .. "::::|h[" .. e.n .. "]|h|r", stackCount = e.q, itemID = e.id } end
end
__sybag = { [0] = {} }
C_Spell = { GetSpellName = function(id) return id == 9001 and "Dedicated Study" or "Hearthstone" end }
__invoices = {}
__mail = setmetatable({}, { __index = function() return {} end })
function GetInboxNumItems() return #__invoices end
function GetInboxInvoiceInfo(i) local v = __invoices[i]; if v then return "seller", v.item, "Bob", v.bid, 0, 0, v.cut, 0, 0, 0, v.count end end
function GetInboxHeaderInfo(i) return nil, nil, "Auction House", "Auction successful", 0, 0, 29.5 end
function UnitClass() return "Warrior", "WARRIOR" end
"""


def load(with_craftpath, prefill=False):
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(check_addon.STUBS)
    lua.execute(EXTRA)
    if prefill:
        lua.execute('__sybag[0][4] = { n = "Essence of Fire", id = 7078, q = 2 }; __sybag[0][1] = { n = "Copper Bar", id = 2840, q = 9 }')
    loader = lua.eval("function(src, name) return assert(loadstring(src, name)) end")
    if with_craftpath:
        toc = open(os.path.join(check_addon.ROOT, "CraftPath.toc"), encoding="utf-8").read().splitlines()
        ns = lua.table()
        for rel in [l.strip().replace("\\", "/") for l in toc if l.strip() and not l.startswith("##")]:
            with open(os.path.join(check_addon.ROOT, rel), encoding="utf-8") as fh:
                loader(fh.read(), "@" + rel)("CraftPath", ns)
    toc = open(os.path.join(SY_ROOT, "StudyYield.toc"), encoding="utf-8").read().splitlines()
    assert not any(l.startswith("## RequiredDeps") for l in toc), "StudyYield must work without CraftPath"
    sy = lua.table()
    for rel in [l.strip().replace("\\", "/") for l in toc if l.strip() and not l.startswith("##")]:
        with open(os.path.join(SY_ROOT, rel), encoding="utf-8") as fh:
            loader(fh.read(), "@StudyYield/" + rel)("StudyYield", sy)
    G = lua.globals()
    if with_craftpath:
        G.__fire("ADDON_LOADED", "CraftPath")
    G.__fire("ADDON_LOADED", "StudyYield")
    G.__fire("PLAYER_LOGIN")
    return lua, G, sy


def cast(G, loot_lines):
    G.__fire("UNIT_SPELLCAST_START", "player", "guid", 9001)
    G.__fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 9001)
    for line in loot_lines:
        G.__fire("CHAT_MSG_LOOT", line)
    G.__runTimers()


def link(item_id, name):
    return "|cffffffff|Hitem:%d::::::::60:::::|h[%s]|h|r" % (item_id, name)


def main():
    lua, G, sy = load(True)
    cp = G.CraftPathAPI
    now = G.time()
    cp.db.prices["Essence of Fire"] = lua.table_from({"p": 50000, "t": now})
    cp.db.prices["Essence of Earth"] = lua.table_from({"p": 30000, "t": now})
    db = G.StudyYieldDB
    assert db is not None and db.settings.announce

    # other spells are ignored
    G.__fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 8690)
    G.__runTimers()
    assert len(db.casts) == 0

    # a cast with two loot messages
    cast(G, ["You receive item: %sx3." % link(7078, "Essence of Fire"),
             "You receive item: %s." % link(7076, "Essence of Earth")])
    assert len(db.casts) == 1, len(db.casts)
    assert len(db.lots) == 2
    fire_lot = db.lots[1]
    assert fire_lot.n == "Essence of Fire" and fire_lot.q == 3 and fire_lot.item == 7078
    assert fire_lot.v == 50000 and fire_lot.src == "CraftPath scan", (fire_lot.v, fire_lot.src)
    me = sy.CharKey()
    assert db.chars[me].casts == 1 and db.chars[me].lastCast == now
    assert any("Essence of Fire" in str(m) for m in G.__chat.values()), "no chat message"

    # no loot message: what appeared in the bags during the cast
    G.__advance(23 * 3600)
    G.__sybag[0][1] = lua.table_from({"n": "Essence of Fire", "id": 7078, "q": 1})
    G.__fire("UNIT_SPELLCAST_START", "player", "guid", 9001)
    G.__sybag[0][1].q = 3
    G.__sybag[0][2] = lua.table_from({"n": "Essence of Water", "id": 7080, "q": 2})
    G.__fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 9001)
    G.__runTimers()
    assert len(db.casts) == 2 and len(db.lots) == 4
    got = {db.lots[i].n: db.lots[i].q for i in (3, 4)}
    assert got == {"Essence of Fire": 2, "Essence of Water": 1 + 1}, got

    # a skill-up cast (not all tradeskills at 300 yet)
    G.__advance(23 * 3600)
    G.__fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 9001)
    G.__fire("CHAT_MSG_SKILL", "Your skill in Cooking has been increased to 251.")
    G.__runTimers()
    assert len(db.casts) == 3 and len(db.lots) == 4 and "Cooking" in db.casts[3].skill

    # loot that arrives a moment before the cast reports success
    G.__advance(23 * 3600)
    G.__fire("UNIT_SPELLCAST_START", "player", "guid", 9001)
    G.__fire("CHAT_MSG_LOOT", "You receive item: %sx2." % link(7078, "Essence of Fire"))
    G.__fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 9001)
    G.__runTimers()
    early = db.casts[4]
    assert early["items"][1].n == "Essence of Fire" and early["items"][1].q == 2
    db.casts[4] = None; db.lots[5] = None; db.chars[sy.CharKey()].casts = 3

    # an alt's essences (sold from this character later)
    sy.RecordCast(lua.table_from({1: lua.table_from({"n": "Essence of Fire", "id": 7078, "q": 4})}), None,
                  lua.table_from({"ch": "Alt-Forever", "t": now - 100, "quiet": True}))
    alt_lot = db.lots[5]
    assert alt_lot.ch == "Alt-Forever"

    # auction sale of 6 Essence of Fire: this character's oldest first (3 then 2), then the alt's 1
    G.__invoices[1] = lua.table_from({"item": "Essence of Fire", "bid": 600000, "cut": 30000, "count": 6})
    G.__fire("MAIL_INBOX_UPDATE")
    G.__fire("MAIL_INBOX_UPDATE")  # the same mail again: not counted twice
    assert fire_lot.sold == 3 and db.lots[3].sold == 2 and alt_lot.sold == 1, (fire_lot.sold, db.lots[3].sold, alt_lot.sold)
    assert fire_lot.sales[1].g == 285000 and alt_lot.sales[1].ch == me
    # sales of items Dedicated Study never gave are ignored
    G.__invoices[2] = lua.table_from({"item": "Copper Bar", "bid": 100, "cut": 5, "count": 1})
    G.__fire("MAIL_INBOX_UPDATE")

    # vendor sale of the Essence of Water
    lua.execute("""
      MerchantFrame = CreateFrame("Frame", "MerchantFrame"); MerchantFrame:Show()
      C_Item.GetItemInfo = function(x) if x == 7080 or x == "Essence of Water" then return "Essence of Water", nil,nil,nil,nil,nil,nil,nil,nil,nil, 1000 end end
    """)
    G.__fire("MERCHANT_SHOW")
    G.C_Container.UseContainerItem(0, 2)
    water = db.lots[4]
    assert water.sold == 2 and water.sales[1].how == "vendor" and water.sales[1].g == 2000
    lua.execute("MerchantFrame:Hide()")

    # the alt marks its last 3 as used for crafting
    sy.MarkUsed(alt_lot)
    assert sy.Open(alt_lot) == 0 and alt_lot.used == 3

    s = sy.Summary()
    # sold: 600000-30000 for fire + 2000 water; used 3 x 50000; held: 1 Earth at 30000
    assert s.soldFor == 572000 and s.usedValue == 150000 and s.held == 1 and s.heldNow == 30000, \
        (s.soldFor, s.usedValue, s.held, s.heldNow)
    assert s.earned == 572000 + 150000 + 30000 and s.casts == 4 and s.skillCasts == 1
    assert s.chars["Alt-Forever"].got == 4
    mine = sy.Summary(me)
    assert mine.casts == 3

    # ---- essences from elsewhere stay apart ----
    n_lots = len(db.lots)
    # bought on the auction house (CraftPath's purchase tracking)
    cp.Shopping.Record("Essence of Fire", 5, 200000)
    bought = db.lots[n_lots + 1]
    assert bought.src == "paid" and bought["from"] == "bought" and bought.v == 40000 and bought.q == 5
    # not an essence: ignored
    cp.Shopping.Record("Copper Bar", 5, 200)
    assert len(db.lots) == n_lots + 1
    # selling 2 Fire now: this character's study Fire is all gone, so it's the bought ones
    G.__invoices[3] = lua.table_from({"item": "Essence of Fire", "bid": 90000, "cut": 4500, "count": 2})
    G.__fire("MAIL_INBOX_UPDATE")
    assert bought.sold == 2 and sy.Summary().soldFor == 572000, sy.Summary().soldFor
    # a transmute: 1 Essence of Air in, 1 Essence of Water out; air from Dedicated Study is used
    G.__sybag[0][3] = lua.table_from({"n": "Essence of Air", "id": 7082, "q": 1})
    sy.RecordCast(lua.table_from({1: lua.table_from({"n": "Essence of Air", "id": 7082, "q": 1})}), None,
                  lua.table_from({"quiet": True}))
    air = db.lots[len(db.lots)]
    G.__fire("UNIT_SPELLCAST_START", "player", "guid", 17563)
    G.__sybag[0][3] = None
    G.__fire("CHAT_MSG_LOOT", "You create: %s." % link(7080, "Essence of Water"))
    G.__fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 17563)
    G.__runTimers()
    made = db.lots[len(db.lots)]
    assert made["from"] == "made" and made.n == "Essence of Water" and made.q == 1
    assert air.used == 1 and air.usedFor == "Hearthstone"  # (the stub names every other spell Hearthstone)
    # looted from a mob, outside a Dedicated Study cast
    G.__fire("CHAT_MSG_LOOT", "You receive loot: %s." % link(7076, "Essence of Earth"))
    assert db.lots[len(db.lots)]["from"] == "looted"
    # items handed to you (mail, purchases) aren't counted twice
    G.__fire("CHAT_MSG_LOOT", "You receive item: %sx2." % link(7076, "Essence of Earth"))
    # other loot is ignored
    G.__fire("CHAT_MSG_LOOT", "You receive loot: %s." % link(2840, "Copper Bar"))
    assert db.lots[len(db.lots)].n == "Essence of Earth"
    s2 = sy.Summary()
    assert s2.other.got == 5 + 1 + 1 and s2.other.held == 3 + 1 + 1, (s2.other.got, s2.other.held)

    # slash: a missed cast added by hand, and the total
    G.SlashCmdList.STUDYYIELD("add 2 " + link(7082, "Essence of Air"))
    assert db.lots[len(db.lots)].n == "Essence of Air" and db.lots[len(db.lots)].q == 2
    G.SlashCmdList.STUDYYIELD("total")

    # the window: every view fits
    G.SlashCmdList.STUDYYIELD("")
    assert G.StudyYieldFrame.__shown
    check_addon.check_layout(G, "StudyYieldFrame")
    frames = lambda: [G.__frames[i] for i in range(1, len(G.__frames) + 1)]
    for tab in ("Items", "Characters", "History", "Summary"):
        b = [f for f in frames() if f.__text == tab and f.__kind == "Button"][-1]
        b.Click(b)
        check_addon.check_layout(G, "StudyYieldFrame")
        texts = [f.__text for f in frames() if isinstance(f.__text, str)]
        if tab == "History":
            assert any("skill-up" in t for t in texts) and any("sold" in t for t in texts), "History view"
        if tab == "Characters":
            assert any("Alt-Forever" in t for t in texts)
    G.SlashCmdList.STUDYYIELD("")
    assert not G.StudyYieldFrame.__shown

    # a mail sale from a stale price source doesn't break with no lots left
    sy.RecordSale("Essence of Fire", 50, 10, "ah")

    # ---- without CraftPath: TradeSkillMaster's price ----
    lua2, G2, sy2 = load(False)
    lua2.execute("""TSM_API = { GetCustomPriceValue = function(src, item)
      if item == "i:7078" and src == "DBMarket" then return 44000 end end }""")
    cast(G2, ["You receive item: %sx2." % link(7078, "Essence of Fire")])
    lot = G2.StudyYieldDB.lots[1]
    assert lot.v == 44000 and lot.src == "TSM realm market value", (lot.v, lot.src)

    # ---- what you already had is used up first ----
    lua3, G3, sy3 = load(False, prefill=True)
    db3 = G3.StudyYieldDB
    before = db3.lots[1]
    assert before["from"] == "before" and before.n == "Essence of Fire" and before.q == 2
    G3.__fire("PLAYER_LOGIN")  # logging in again doesn't count them twice
    assert len(db3.lots) == 1
    lua3.execute("BANK_CONTAINER = -1")
    G3.__sybag[-1] = lua3.table_from({1: lua3.table_from({"n": "Living Essence", "id": 12803, "q": 4})})
    lua3.execute("local f = C_Container.GetContainerNumSlots; C_Container.GetContainerNumSlots = function(b) if b == -1 then return 1 end return f(b) end")
    G3.__fire("BANKFRAME_OPENED")
    G3.__fire("BANKFRAME_OPENED")
    assert len(db3.lots) == 2 and db3.lots[2].n == "Living Essence" and db3.lots[2].q == 4
    cast(G3, ["You receive item: %sx3." % link(7078, "Essence of Fire")])
    study = db3.lots[3]
    assert sy3.RecordSale("Essence of Fire", 3, 300000, "ah") == 1  # 2 of the 3 were already in the bags
    assert before.sold == 2 and study.sold == 1
    assert sy3.Summary().soldFor == 100000
    G2.SlashCmdList.STUDYYIELD("")
    check_addon.check_layout(G2, "StudyYieldFrame")
    print("StudyYield: OK")


if __name__ == "__main__":
    main()
