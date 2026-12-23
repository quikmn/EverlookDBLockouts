-- Offline tests for EverlookDB Lockouts: the counting rules on plain tables, then the whole addon loaded in TOC order
-- against wowmock.lua and game.lua, played like an evening: farm, leave, reset, go in again, die, disconnect, be
-- refused, in a group whose leader resets, on another character.
local ROOT = ...
local ADDON = "EverlookDBLockouts"
local ns = {}
local failures, passes = {}, 0

local function step(name, fn)
	local ok, err = pcall(fn)
	if ok then passes = passes + 1; print("  ok   " .. name)
	else failures[#failures + 1] = name .. ": " .. tostring(err); print("  FAIL " .. name .. "\n         " .. tostring(err)) end
end
local function check(cond, msg) if not cond then error(msg or "check failed", 2) end end
local function eq(a, b, what) if a ~= b then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
local function strip(s) return (tostring(s):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function said(n, s)
	for i = n + 1, #MOCK.log do if strip(MOCK.log[i]):find(s, 1, true) then return true end end
	return false
end
local function errors()
	local out = {}
	for _, l in ipairs(MOCK.log) do if tostring(l):find("ERRORHANDLER", 1, true) then out[#out + 1] = l end end
	return out
end

local ALLOWED = { EverlookDBLockoutsDB = true }
local writes = {}
local env = setmetatable({}, { __index = _G, __newindex = function(_, k, v) writes[k] = true; _G[k] = v end })

local function load(into)
	for line in assert(io.open(ROOT .. "/EverlookDBLockouts.toc")):read("*a"):gmatch("[^\r\n]+") do
		if not line:match("^%s*#") and line:match("%.lua%s*$") then
			local rel = line:gsub("\\", "/"):gsub("%s+$", "")
			local chunk = assert(loadfile(ROOT .. "/" .. rel))
			if not rel:find("^Libs/") then setfenv(chunk, env) end
			chunk(ADDON, into)
		end
	end
end
-- a fresh start of the addon, as after a login or a /reload: the saved table goes through a copy, like the game's file
local function copy(t) if type(t) ~= "table" then return t end local o = {}; for k, v in pairs(t) do o[k] = copy(v) end return o end
local function start(keep, reload)
	if keep then MOCK.Fire("PLAYER_LOGOUT") end
	for _, w in ipairs(MOCK.widgets) do w.__events = {} end
	MOCK.timers, MOCK.tickers = {}, {}
	EverlookDBLockoutsDB = keep and copy(EverlookDBLockoutsDB) or nil
	ns = {}
	LibStub = nil -- the game starts with no libraries, so each one registers again
	load(ns)
	MOCK.Fire("ADDON_LOADED", ADDON)
	MOCK.Fire("PLAYER_LOGIN")
	MOCK.Fire("PLAYER_ENTERING_WORLD", not reload, reload or false)
	MOCK.RunTimers()
end
local function fresh() G.here, G.saved, G.pos = nil, {}, { 0, 0, 0, 1 }; G.Pass(30 * 86400); start(false) end
local function count(d, char) return ns.StatusOf(d.map, char).n end
local function text() return strip(ns.Counter.Text()) end

------------------------------------------------------------------------
print("The rules")
step("loads, and writes no global but its saved table and slash", function()
	fresh()
	check(ns.Runs and ns.app and ns.Counter)
	for k in pairs(writes) do check(ALLOWED[k], "wrote global " .. k) end
	eq(#errors(), 0, "errors")
end)

step("your example: farm, leave, reset, go in again = 2 this hour", function()
	fresh()
	eq(text(), "No runs this hour")
	G.Go(G.DM); eq(count(G.DM), 1)
	G.Pass(17 * 60); G.Go(nil); eq(count(G.DM), 1)
	G.Reset(G.DM); eq(count(G.DM), 1, "a reset alone is no run")
	G.Pass(60); G.Go(G.DM); eq(count(G.DM), 2)
	eq(text(), "Dire Maul 2/5 42m")
end)

step("dying, a repair and a failed reset go on with the same run", function()
	fresh()
	G.Go(G.DM); G.Pass(300); G.Go(nil); G.Pass(120); G.Go(G.DM)
	eq(count(G.DM), 1, "corpse run")
	G.Go(nil); G.Say("Cannot reset Dire Maul.  There are players still inside the instance."); G.Go(G.DM)
	eq(count(G.DM), 1, "failed reset")
	eq(ns.Runs.Time(ns.active, G.now), 300, "time outside is not counted")
end)

step("each dungeon has its own count", function()
	fresh()
	for _ = 1, 3 do G.Go(G.DM); G.Pass(120); G.Go(nil); G.Reset(G.DM) end
	G.Go(G.STRAT); eq(count(G.STRAT), 1); eq(count(G.DM), 3)
	eq(text(), "Stratholme 1/5 1h 00m")
	G.Pass(60); G.Go(nil); G.Reset(G.STRAT); G.Reset(G.DM); G.Go(G.DM); eq(count(G.DM), 4)
end)

step("full after 5: says when the next slot opens, and that it opened", function()
	fresh()
	for i = 1, 5 do G.Go(G.DM); G.Pass(300); G.Go(nil); G.Reset(G.DM); if i < 5 then eq(ns.StatusOf(429).full, nil) end end
	local st = ns.StatusOf(429)
	check(st.full, "full"); eq(st.wait, 3600 - 1500, "wait")
	eq(text(), "Dire Maul 5/5 35m")
	G.Tick(); local n = #MOCK.log
	G.Pass(2100); G.Tick()
	eq(ns.StatusOf(429).full, nil); check(said(n, "Dire Maul is open again."), "said it's open")
	eq(count(G.DM), 4)
end)

step("runs fall out of the hour, the history keeps them", function()
	fresh()
	G.Go(G.DM); G.Pass(600); G.Go(nil); G.Reset(G.DM); G.Pass(3000)
	eq(count(G.DM), 0); eq(#ns.data.runs, 1); eq(text(), "No runs this hour")
end)

step("back after more than an hour: a new run, marked as a guess", function()
	fresh()
	G.Go(G.DM); G.Pass(600); G.Go(nil); G.Pass(3700)
	local n = #MOCK.log
	G.Go(G.DM); eq(count(G.DM), 1); eq(#ns.data.runs, 2); eq(ns.active.why, "away")
	check(said(n, "Not sure this one is new"), "says so")
	check(strip(ns.Counter.RunLine(ns.active)):find("?", 1, true), "question mark")
end)

------------------------------------------------------------------------
print("In a group")
step("the leader reset without us hearing it: the boss that dies again splits the run", function()
	fresh()
	G.Go(G.DM); G.Gold(5000); G.Pass(600); G.Boss(344); G.Boss(346); G.Go(nil); G.Pass(120)
	G.Go(G.DM); eq(count(G.DM), 1, "looks like the same run so far")
	G.Gold(700); G.Pass(200); G.Boss(343); eq(count(G.DM), 1, "a boss not killed yet proves nothing")
	G.Pass(100); G.Boss(344)
	eq(count(G.DM), 2)
	local a, b = ns.data.runs[1], ns.data.runs[2]
	eq(a.gold, 5000, "gold stays with its run"); eq(b.gold, 700)
	eq(ns.Runs.Kills(a), 2); eq(ns.Runs.Kills(b), 2)
	eq(a.time, 600); eq(ns.Runs.Time(b, G.now), 300)
	eq(b.t, a.out + 120, "it began when we came back"); eq(ns.active, b)
	G.Pass(50); G.Go(nil); eq(b.time, 350)
end)

step("the same boss twice in one visit is one run", function()
	fresh()
	G.Go(G.DM); G.Boss(344); G.Boss(344); eq(count(G.DM), 1)
end)

------------------------------------------------------------------------
print("Messages")
step("the reset line by two events, and one line per dungeon", function()
	fresh()
	G.Go(G.STRAT); G.Pass(60); G.Go(nil); G.Go(G.DM); G.Pass(60); G.Go(nil)
	for _, d in ipairs({ G.DM, G.STRAT }) do
		MOCK.Fire("CHAT_MSG_SYSTEM", d.name .. " has been reset.", ""); MOCK.Fire("SYSMSG", d.name .. " has been reset.", 1, 1, 0)
	end
	MOCK.RunTimers()
	for _, r in ipairs(ns.data.runs) do eq(r.closed, "reset"); eq(r.unclear, nil) end
end)

step("a reset line for a dungeon we never saw, next to our own: no doubt", function()
	fresh()
	G.Go(G.DM); G.Go(nil)
	MOCK.Fire("CHAT_MSG_SYSTEM", "Maraudon has been reset.", ""); MOCK.Fire("CHAT_MSG_SYSTEM", "Dire Maul has been reset.", "")
	MOCK.RunTimers(); eq(ns.data.runs[1].closed, "reset")
end)

step("a reset line whose name fits nothing: the next visit is a new run with a question mark", function()
	fresh()
	G.Go(G.DM); G.Go(nil); G.Say("Eldre'Thalas has been reset."); G.Pass(60); G.Go(G.DM)
	eq(count(G.DM), 2); eq(ns.active.why, "unclear")
end)

step("... but not for a dungeon whose own reset failed", function()
	fresh()
	G.Go(G.DM); G.Go(nil)
	MOCK.Fire("CHAT_MSG_SYSTEM", "Maraudon has been reset.", "")
	MOCK.Fire("CHAT_MSG_SYSTEM", "Cannot reset Dire Maul.  There are players offline in your party.", "")
	MOCK.RunTimers(); G.Go(G.DM); eq(count(G.DM), 1)
end)

step("other languages: the pattern comes from the game's own text", function()
	eq(("Düsterbruch wurde zurückgesetzt."):match(ns.Pattern("%s wurde zurückgesetzt.")), "Düsterbruch")
	eq(("L'instance Hache-Tripes a été réinitialisée (oui)."):match(ns.Pattern("L'instance %1$s a été réinitialisée (oui).")), "Hache-Tripes")
	eq(ns.Pattern("no name here"), nil); eq(ns.Pattern(nil), nil)
end)

step("hidden (secret) texts and names never break it", function()
	fresh()
	MOCK.Fire("CHAT_MSG_SYSTEM", MOCK.Secret("x"), ""); MOCK.Fire("UI_ERROR_MESSAGE", 1, MOCK.Secret("x"))
	G.here = { map = MOCK.Secret(1), name = MOCK.Secret("x"), kind = "party" }
	MOCK.Fire("PLAYER_ENTERING_WORLD", false, false); MOCK.RunTimers()
	eq(#ns.data.runs, 0); eq(#errors(), 0, "errors")
end)

------------------------------------------------------------------------
print("The limit")
step("refused with fewer counted: full, with the longest it can last", function()
	fresh()
	G.Go(G.DM, G.EAST); G.Pass(60); G.Go(nil); G.Reset(G.DM); G.Pass(60)
	MOCK.Fire("UI_ERROR_MESSAGE", 5, "You have entered too many instances recently.")
	MOCK.Fire("CHAT_MSG_SYSTEM", "You have entered too many instances recently.", "")
	local st = ns.StatusOf(429)
	check(st.full and st.refused, "full"); eq(st.wait, nil); eq(st.atMost, 3600)
	eq(#ns.data.facts, 1, "the same refusal by two events is one"); eq(ns.data.facts[1].mine, 1)
	eq(text(), "Dire Maul 1/5 up to 1h 00m")
	G.Pass(600); G.Go(G.DM); eq(ns.StatusOf(429).full, nil, "it let us in after all")
end)

step("refused at a dungeon not run yet: known by its entrance", function()
	fresh()
	G.pos = { 3392, -3370, 0, 0 }
	eq(ns.DungeonHere(), 329)
	MOCK.Fire("UI_ERROR_MESSAGE", 5, "You have entered too many instances recently.")
	eq(ns.data.facts[1].map, 329)
	G.pos = { 0, 0, 0, 0 }; eq(ns.DungeonHere(), nil, "far from everything")
end)

step("let in at 5 of 5: written down, the limit may be higher", function()
	fresh()
	for _ = 1, 5 do G.Go(G.DM); G.Go(nil); G.Reset(G.DM) end
	eq(#ns.data.facts, 0)
	G.Go(G.DM); eq(#ns.data.facts, 1); eq(ns.data.facts[1].kind, "let in"); eq(ns.data.facts[1].mine, 5)
	SlashCmdList.EVERLOOKLOCKOUTS("log")
end)

------------------------------------------------------------------------
print("Logging out")
step("/reload and a disconnect inside: the same run, the same visit after a reload", function()
	fresh()
	G.Go(G.DM); G.Boss(344); G.Pass(100); start(true, true)
	eq(count(G.DM), 1); eq(ns.active.visit, 1); G.Pass(50)
	eq(ns.Runs.Time(ns.active, G.now), 150)
	G.Boss(344); eq(count(G.DM), 1, "the same visit, so no split")
	start(true); eq(count(G.DM), 1); eq(ns.active.visit, 2)
end)

step("logged out inside, back outside: the visit ended at the logout", function()
	fresh()
	G.Go(G.DM); G.Pass(100); local t = G.now
	MOCK.Fire("PLAYER_LOGOUT"); G.Pass(900); G.here = nil
	local saved = copy(EverlookDBLockoutsDB); start(false); EverlookDBLockoutsDB = saved
	ns.LoadSaved(); ns.settled = nil; ns.Where()
	eq(ns.data.runs[1].out, t); eq(ns.data.runs[1].time, 100)
	G.Reset(G.DM); G.Go(G.DM); eq(count(G.DM), 2)
end)

step("another character: its own count, listed beside yours, one history", function()
	fresh()
	G.Go(G.DM); G.Pass(60); G.Go(nil)
	local name = UnitName
	UnitName = function() return "Alt" end
	start(true); G.Go(G.DM)
	eq(count(G.DM), 1); eq(ns.Runs.Status(ns.data.runs, nil, 429, G.now, 5).n, 2, "both")
	GameTooltip:SetOwner(); ns.Counter.Tooltip(GameTooltip)
	check(table.concat(MOCK.tip, "\n"):find("Tester, same dungeon | 1 this hour", 1, true), "tooltip names the other")
	UnitName = name
end)

------------------------------------------------------------------------
print("Wings, raids, corrections")
step("a boss names the wing, the door remembers it, and it never changes the count", function()
	fresh()
	G.Go(G.DM, G.EAST); eq(ns.active.wing, nil); G.Boss(344); eq(ns.active.wing, "East")
	G.Go(nil); G.Reset(G.DM); G.Go(G.DM, G.WEST); eq(ns.active.wing, nil, "another door")
	G.Go(nil); G.Reset(G.DM); G.Go(G.DM, G.EAST); eq(ns.active.wing, "East"); eq(ns.active.wingBy, "door")
	eq(count(G.DM), 3)
	G.Boss(350); eq(ns.active.wing, "West", "the boss knows better than the door")
	G.Boss(344); eq(ns.active.wing, "West + East")
end)

step("farming trash only: you name the wing once", function()
	fresh()
	G.Go(G.DM, G.EAST); ns.CycleWing(ns.active); eq(ns.active.wing, "East")
	G.Boss(350); eq(ns.active.wing, "East", "what you said stays")
	G.Go(nil); G.Reset(G.DM); G.Go(G.DM, G.EAST); eq(ns.active.wing, "East")
	ns.CycleWing(ns.active); ns.CycleWing(ns.active); ns.CycleWing(ns.active); eq(ns.active.wing, nil, "back to none")
end)

step("a saved raid goes on for days and has no hourly count", function()
	fresh()
	G.Go(G.MC); G.Boss(663); G.saved = { { name = "Molten Core", map = 409, left = 5 * 86400, done = 1 } }
	MOCK.Fire("UPDATE_INSTANCE_INFO"); G.Go(nil); G.Pass(86400); G.saved[1].left = 4 * 86400
	G.Go(G.MC); eq(#ns.data.runs, 1, "one run"); eq(count(G.MC), 0)
	eq(#ns.Locks(), 1); eq(ns.Locks()[1].lock.done, 1)
	for _, l in ipairs(ns.data.locks[ns.char]) do for _, v in pairs(l) do check(v ~= 123456, "the lockout ID is not kept") end end
	G.Go(nil); G.Pass(5 * 86400); eq(#ns.Locks(), 0, "over")
	G.saved = {}; G.Go(G.MC); eq(#ns.data.runs, 2, "a new week")
end)

step("add and remove a run by hand", function()
	fresh()
	G.Go(G.DM); G.Pass(60); G.Go(nil)
	ns.Runs.Add(ns.data.runs, { char = ns.char, map = 429, name = "Dire Maul", kind = "party" }, G.now)
	eq(count(G.DM), 2); ns.Runs.Remove(ns.data.runs, ns.data.runs[2]); eq(count(G.DM), 1)
	G.Go(G.DM); eq(count(G.DM), 1, "the real one goes on")
end)

------------------------------------------------------------------------
print("What you see")
step("the box folds into the minimap button and back", function()
	fresh(); G.Go(G.DM)
	local C = ns.Counter
	eq(C.Where(), "box"); check(C.box:IsShown()); eq(C.button, nil, "no minimap button yet")
	C.box.fold:GetScript("OnClick")(C.box.fold)
	eq(C.Where(), "minimap"); check(not C.box:IsShown()); check(C.button:IsShown()); eq(strip(C.button.count:GetText()), "1")
	C.button:GetScript("OnClick")(C.button, "LeftButton")
	check(C.box:IsShown()); check(not C.button:IsShown())
	C.button:GetScript("OnClick")(C.button, "RightButton"); check(ns.app:IsShown(), "right-click: the window"); ns.app:Close()
end)

step("with EverlookDB Bar: the plugin only, placed once", function()
	fresh()
	local placed, at = 0, nil
	MOCK.loaded.EverlookBar = true
	EverlookBar = { API = { GetPlacement = function() return at end, Place = function(n, bar, group) placed = placed + 1; at = 1; return n == "EverlookDBLockouts" and bar == 1 and group == "right" end } }
	start(false)
	eq(placed, 1); eq(ns.Counter.Where(), "bar"); eq(ns.Counter.box, nil); eq(ns.Counter.button, nil)
	G.Go(G.DM)
	local obj = LibStub("LibDataBroker-1.1"):GetDataObjectByName("EverlookDBLockouts")
	eq(strip(obj.text), "Dire Maul 1/5 1h 00m")
	at = nil; start(true); eq(placed, 1, "taken off the bar, it stays off")
	MOCK.loaded.EverlookBar, EverlookBar = nil, nil
end)

step("every page opens and draws with runs, lockouts and alts", function()
	fresh()
	G.Go(G.DM, G.EAST); G.Boss(344); G.Gold(123456); G.Pass(900); G.Go(nil); G.Reset(G.DM); G.Go(G.DM, G.EAST); G.Go(nil)
	G.saved = { { name = "Molten Core", map = 409, left = 86400, done = 3 } }; MOCK.Fire("UPDATE_INSTANCE_INFO")
	SlashCmdList.EVERLOOKLOCKOUTS("")
	for _, id in ipairs({ "hour", "history", "locks", "settings" }) do ns.app:ShowSection(id); ns.app:Refresh() end
	ns.db.histAll = true; ns.app:ShowSection("history"); ns.app:Refresh()
	SlashCmdList.EVERLOOKLOCKOUTS("count"); SlashCmdList.EVERLOOKLOCKOUTS("status")
	GameTooltip:SetOwner(); ns.Counter.Tooltip(GameTooltip, { "hint" })
	eq(#errors(), 0, "errors: " .. tostring(errors()[1]))
end)

step("EverlookDB's Dungeons page can ask how many runs of a dungeon this hour", function()
	fresh()
	local page = LibStub("EverlookUI-1").homePages and LibStub("EverlookUI-1").homePages.EverlookDBLockouts
	check(page and page.runs, "no runs on its home page")
	local n, cap = page.runs(429)
	eq(n, 0); eq(cap, 5)
	G.Go(G.DM); G.Go(nil); G.Reset(G.DM); G.Go(G.DM); G.Go(nil)
	n, cap = page.runs(429)
	eq(n, 2, "runs this hour"); eq(cap, 5)
	eq((page.runs(36)), 0, "another dungeon")
end)

step("resetting the settings keeps the history", function()
	fresh(); G.Go(G.DM); G.Go(nil); ns.db.cap = 10
	SlashCmdList.EVERLOOKLOCKOUTS("reset"); SlashCmdList.EVERLOOKLOCKOUTS("reset")
	eq(ns.db.cap, 5); eq(#ns.data.runs, 1)
	SlashCmdList.EVERLOOKLOCKOUTS("reset history"); SlashCmdList.EVERLOOKLOCKOUTS("reset history"); eq(#ns.data.runs, 0)
end)

step("a client without the lockout functions, the position or the events still counts", function()
	local a, b, c = GetNumSavedInstances, UnitPosition, RequestRaidInfo
	GetNumSavedInstances, UnitPosition, RequestRaidInfo = nil, nil, nil
	MOCK.unknownEvents = { SYSMSG = true, UPDATE_INSTANCE_INFO = true, UI_INFO_MESSAGE = true }
	fresh(); G.Go(G.DM); G.Go(nil); G.Reset(G.DM); G.Go(G.DM); eq(count(G.DM), 2)
	GetNumSavedInstances, UnitPosition, RequestRaidInfo, MOCK.unknownEvents = a, b, c, nil
end)

step("no errors anywhere", function() eq(#errors(), 0, "errors: " .. tostring(errors()[1])) end)

print(("%d passed, %d failed"):format(passes, #failures))
return #failures
