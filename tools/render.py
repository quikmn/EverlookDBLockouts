"""Draw the window's pages, the small box and the tooltip offline, with a made-up evening, to check the layout.

    python -P tools/render.py <out dir>

Uses the renderer in D:\\Dev\\EverlookUI\\tools.
"""
import sys
from pathlib import Path

from lupa import lua51

HERE = Path(__file__).resolve().parents[1]
UI = Path(r"D:\Dev\EverlookUI")
sys.path.insert(0, str(UI / "tools"))
import render  # noqa: E402
from render_addon import render_window, toc_files  # noqa: E402

out = Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)
lua = lua51.LuaRuntime(unpack_returned_tuples=True)
for p in (UI / "tests" / "wowmock.lua", UI / "tests" / "layout.lua", HERE / "tests" / "game.lua"):
    lua.execute(p.read_text(encoding="utf-8"))
lua.globals().MOCK.measure = lambda text, size, width: render.measure(text, size, width)
load = lua.eval("function(src, chunk, ...) return assert(loadstring(src, chunk))(...) end")
ns = lua.table()
for f in toc_files(HERE)[1]:
    load(f.read_text(encoding="utf-8"), "@" + f.name, "EverlookUI" if "EverlookUI" in f.parts else "EverlookDBLockouts", ns)
lua.globals().NS = ns
lua.execute('''
date, time = os.date, os.time
UnitName = function() return "Tester" end
GetMoney = function() return MOCK.money end
C_Timer.NewTicker = C_Timer.NewTicker or function() end
geterrorhandler = function() return function(e) print("ERROR", e) end end
MOCK.Fire("ADDON_LOADED", "EverlookDBLockouts"); MOCK.Fire("PLAYER_LOGIN")
local function run(d, door, mins, gold, bosses)
	G.Go(d, door); G.Pass(mins * 60); G.Gold(gold)
	for _, b in ipairs(bosses or {}) do G.Boss(b) end
	G.Go(nil); G.Pass(60); G.Reset(d)
end
for day = 1, 6 do
	for _ = 1, day % 3 + 2 do run(G.DM, G.EAST, 16, 91000, { 344, 343 }) end
	run(G.STRAT, nil, 38, 152000, { 484 }); G.Pass(80000)
end
run(G.STRAT, nil, 24, 64000, { 484 })
run(G.DM, G.EAST, 11, 83000, { 344 }); run(G.DM, G.EAST, 9, 78000)
G.saved = { { name = "Molten Core", map = 409, left = 3 * 86400 + 7200, done = 7 }, { name = "Onyxia's Lair", map = 249, left = 90000, done = 1, total = 1 } }
MOCK.Fire("UPDATE_INSTANCE_INFO")
G.Go(G.DM, G.EAST); G.Pass(420); NS.Changed()
SlashCmdList.EVERLOOKLOCKOUTS("")
''')
app = ns.app
for pid in ("hour", "history", "locks", "settings"):
    app.ShowSection(app, pid)
    app.Refresh(app)
    print(render_window(lua, app.window, out / f"{pid}.png"))
print(render_window(lua, ns.Counter.box, out / "box.png"))
lua.execute('NS.Counter.box.over = true; NS.Counter.box.fold:Show(); NS.Counter.SizeBox()')
print(render_window(lua, ns.Counter.box, out / "box-hover.png"))
lua.execute('MOCK.tip = {}; NS.Counter.Tooltip(GameTooltip, { "Click: this hour and the history", "Drag: move it" })')
tip = lua.globals().MOCK.tip
print("--- tooltip")
if tip:
    for i in range(1, len(tip) + 1):
        print(tip[i])
