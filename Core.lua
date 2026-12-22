-- EverlookDB Lockouts: core. Saved data, events, and reading the game. The counting rules are in Runs.lua.
-- Every game call goes through ns.Call (missing function or an error gives nil) and every value through ns.Num or
-- ns.Str (secret values and odd types give nil), so a change in the client never breaks the addon.
local ADDON, ns = ...
local R = ns.Runs

ns.NAME = "EverlookDB Lockouts"
ns.SLASH = "/elock"
ns.SLASH_ID = "EVERLOOKLOCKOUTS"
ns.PREFIX = "EverlookDBLockouts" -- global frame names and the LibDataBroker name
ns.SAVED = "EverlookDBLockoutsDB"
ns.ICON = "Interface\\Icons\\INV_Misc_PocketWatch_01"

local UI = LibStub("EverlookUI-1")
ns.UI = UI

------------------------------------------------------------------------
-- Safe values and calls
------------------------------------------------------------------------
local issecret = issecretvalue or function() return false end

function ns.Num(v)
	if v == nil or issecret(v) or type(v) ~= "number" or v ~= v then return nil end
	return v
end
function ns.Str(v)
	if v == nil or issecret(v) or type(v) ~= "string" then return nil end
	return v
end
local Num, Str = ns.Num, ns.Str

local function after(ok, ...) if ok then return ... end return nil end
function ns.Call(fn, ...)
	if type(fn) ~= "function" then return nil end
	return after(pcall(fn, ...))
end

-- Server time: the same clock on every character, and it doesn't jump when the computer's clock is set.
function ns.Now() return Num((ns.Call(GetServerTime))) or time() end

function ns:Print(msg)
	if ns.app then ns.app:Print(msg) else DEFAULT_CHAT_FRAME:AddMessage(ns.NAME .. ": " .. tostring(msg)) end
end

------------------------------------------------------------------------
-- Saved data. Settings and history are apart, so resetting the settings never touches the history.
------------------------------------------------------------------------
ns.DEFAULTS = {
	show = "auto",    -- the counter: "auto" (the small box, unless EverlookDB Bar shows it), "box", "minimap" or "bar"
	cap = 5,          -- runs per dungeon and hour
	chat = true,      -- a chat line for each new run
	open = true,      -- a chat line when a full dungeon opens again
	angle = 215,      -- the minimap button's place around the minimap (degrees)
	scale = 1,        -- the box's size
}
local LISTS = {
	runs = true,   -- every run, oldest first (Runs.lua)
	doors = true,  -- [map] = { { c, x, y, wing } }: where you stood when you went in, and the wing behind it
	locks = true,  -- [character] = { { name, diff, map, till, done, total, raid } }: the game's own list of saved instances
	full = true,   -- [character] = { [map] = when the game last said "too many instances" }
	facts = true,  -- what the hourly limit turned out to be: refusals, and entries at or over the limit
	log = true,    -- the last signals from the game, for finding a wrong count
}
ns.LISTS = LISTS

function ns.LoadSaved()
	local db = type(_G[ns.SAVED]) == "table" and _G[ns.SAVED] or {}
	_G[ns.SAVED] = db
	for k in pairs(LISTS) do if type(db[k]) ~= "table" then db[k] = {} end end
	if type(db.set) ~= "table" then db.set = {} end
	for k, v in pairs(ns.DEFAULTS) do if db.set[k] == nil then db.set[k] = v end end
	ns.data, ns.db = db, db.set
end

local LOG_MAX, FACTS_MAX = 200, 30
function ns.Log(what, detail)
	local log = ns.data and ns.data.log
	if not log then return end
	log[#log + 1] = ("%s  %s%s"):format(date("%m-%d %H:%M:%S", ns.Now()), what, detail and (": " .. tostring(detail)) or "")
	while #log > LOG_MAX do table.remove(log, 1) end
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------
local frame = CreateFrame("Frame")
local handlers = {}
frame:SetScript("OnEvent", function(_, event, ...)
	for _, fn in ipairs(handlers[event] or {}) do
		local ok, err = pcall(fn, event, ...)
		if not ok then local h = geterrorhandler and geterrorhandler(); if h then h(err) end end
	end
end)
-- Runs fn(event, ...) on the event. An event this client doesn't know is skipped quietly.
function ns.On(event, fn)
	if not handlers[event] then
		if not pcall(frame.RegisterEvent, frame, event) then return false end
		handlers[event] = {}
	end
	table.insert(handlers[event], fn)
	return true
end

------------------------------------------------------------------------
-- Where you are
------------------------------------------------------------------------
-- The dungeon or raid you are in: { map, name, kind, diff }, or nil outside.
function ns.Inside()
	if type(GetInstanceInfo) ~= "function" then return nil end
	local ok, name, kind, diff, _, _, _, _, map = pcall(GetInstanceInfo)
	if not ok then return nil end
	name, kind, diff, map = Str(name), Str(kind), Num(diff), Num(map)
	if (kind ~= "party" and kind ~= "raid") or not map then return nil end
	return { map = map, name = name or ("Map " .. map), kind = kind, diff = diff ~= 0 and diff or nil }
end

-- Where you last stood outside: it names the door you went in by, and the dungeon the game refused you at.
local DOOR_FRESH, DOOR_NEAR, DOORS_MAX, ENTRANCE_NEAR = 20, 25, 12, 300
function ns.NoteOutside()
	if ns.active or ns.Inside() then return end
	local x, y, _, c = ns.Call(UnitPosition, "player")
	x, y, c = Num(x), Num(y), Num(c)
	if x and y and c then ns.outside = { x = x, y = y, c = c, at = ns.Now() } end
end

local function dist(p, c, x, y) return p.c == c and math.sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2) or math.huge end

-- The door you just used, as an index in data.doors[map]; a new one is added. nil when it isn't known.
function ns.Door(map)
	local p = ns.outside
	if not p or ns.Now() - p.at > DOOR_FRESH then return nil end
	local doors = ns.data.doors[map] or {}
	ns.data.doors[map] = doors
	local best, bestD
	for i, d in ipairs(doors) do
		local far = dist(p, d.c, d.x, d.y)
		if far <= DOOR_NEAR and (not bestD or far < bestD) then best, bestD = i, far end
	end
	if best then return best end
	if #doors >= DOORS_MAX then return nil end
	doors[#doors + 1] = { c = p.c, x = math.floor(p.x + 0.5), y = math.floor(p.y + 0.5) }
	return #doors
end

-- The dungeon whose entrance you stand at: the doors you have used, then EverlookDB's entrances.
function ns.DungeonHere()
	ns.NoteOutside()
	local p = ns.outside
	if not p then return nil end
	local best, bestD
	local function try(map, c, x, y)
		local far = dist(p, c, x, y)
		if far <= ENTRANCE_NEAR and (not bestD or far < bestD) then best, bestD = map, far end
	end
	for map, doors in pairs(ns.data.doors) do for _, d in ipairs(doors) do try(map, d.c, d.x, d.y) end end
	for map, d in pairs(ns.Dungeons) do if d.at then try(map, d.at[1], d.at[2], d.at[3]) end end
	return best
end

------------------------------------------------------------------------
-- Wings. Only a label, in this order: what you said, a boss that lives in one wing only, the door you used.
------------------------------------------------------------------------
function ns.Wings(map) return ns.Dungeons[map] and ns.Dungeons[map].wings end

local function learnDoor(r)
	local d = r.door and (ns.data.doors[r.map] or {})[r.door]
	if d and r.wing and not r.wing:find("+", 1, true) then d.wing = r.wing end
end

function ns.WingFromDoor(r)
	if r.wing then return end
	local d = r.door and (ns.data.doors[r.map] or {})[r.door]
	if d and d.wing then r.wing, r.wingBy = d.wing, "door" end
end

function ns.WingFromBoss(r, enc)
	local d = ns.Dungeons[r.map]
	local wing = d and d.boss and d.boss[enc]
	if not wing or r.wingBy == "you" then return end
	if r.wingBy == "boss" and r.wing then
		-- one copy holds every wing: a second wing in the same run is named too
		if not (" + " .. r.wing .. " + "):find(" + " .. wing .. " + ", 1, true) then r.wing = r.wing .. " + " .. wing end
		return
	end
	r.wing, r.wingBy = wing, "boss"
	learnDoor(r) -- the first boss is in the wing you came in by
end

-- The next wing of this dungeon (then none), set by you; the door remembers it.
function ns.CycleWing(r)
	local wings = ns.Wings(r.map)
	if not wings then return false end
	local at = 0
	for i, w in ipairs(wings) do if w == r.wing then at = i end end
	r.wing = wings[at + 1]
	r.wingBy = r.wing and "you" or nil
	if r.wing then learnDoor(r) end
	ns.Changed()
	return true
end

------------------------------------------------------------------------
-- Coming and going
------------------------------------------------------------------------
function ns.Cap() return Num(ns.db.cap) or 5 end
function ns.RefusedAt(char, map) return ns.data.full[char] and ns.data.full[char][map] end
function ns.StatusOf(map, char)
	char = char or ns.char
	return R.Status(ns.data.runs, char, map, ns.Now(), ns.Cap(), ns.RefusedAt(char, map))
end

local function fact(kind, map, name, mine, all)
	local f = ns.data.facts
	f[#f + 1] = { at = ns.Now(), kind = kind, map = map, name = name, mine = mine, all = all, cap = ns.Cap() }
	while #f > FACTS_MAX do table.remove(f, 1) end
end

local function announce(r)
	if not ns.db.chat or r.kind == "raid" then return end
	local st = ns.StatusOf(r.map)
	local s = ("%s: run %d of %d this hour."):format(R.Label(r), st.n, st.cap)
	if st.n >= st.cap and st.wait then s = s .. " The next one opens in " .. R.Wait(st.wait) .. "." end
	if R.GUESS[r.why] then s = s .. " Not sure this one is new (" .. R.WHY[r.why] .. "): " .. ns.SLASH .. " to correct it." end
	ns:Print(s)
end

function ns.Changed()
	if ns.Counter then ns.Counter.Draw() end
	if ns.app and ns.app:IsShown() then ns.app:Refresh() end
end

-- Reads where you are and enters or leaves the run. Safe to call at any time and as often as you like.
function ns.Where(reload)
	if not (ns.data and ns.char) then return end
	local here, now = ns.Inside(), ns.Now()
	local a = ns.active
	if a and not (here and here.map == a.map) then
		R.Leave(a, now)
		ns.Log("left", R.Label(a))
		ns.active = nil
		ns.AskLocks()
		ns.Changed()
		a = nil
	end
	if not here then
		-- logged out inside, logged in outside: that visit ended when you logged out
		if not ns.settled then
			ns.settled = true
			for i = #ns.data.runs, 1, -1 do
				local r = ns.data.runs[i]
				if r.t < now - R.LOOK_BACK then break end
				if r.char == ns.char and not r.out then r.out, r.since = r.seen or r.t, nil end
			end
		end
		return
	end
	ns.settled = true
	if a then
		a.diff = a.diff or here.diff
		return
	end
	local before = R.InHour(ns.data.runs, ns.char, here.map, now)
	here.char, here.reload = ns.char, reload
	here.door = not reload and ns.Door(here.map) or nil
	local r, new = R.Enter(ns.data.runs, here, now)
	ns.active, ns.money = r, Num((ns.Call(GetMoney)))
	if new then
		ns.WingFromDoor(r)
		if r.kind ~= "raid" and #before >= ns.Cap() then
			fact("let in", r.map, r.name, #before, #R.InHour(ns.data.runs, nil, here.map, now) - 1)
		end
		announce(r)
	end
	ns.Log(new and "new run" or "same run", ("%s, map %d, difficulty %s, door %s%s"):format(R.Label(r), r.map, tostring(r.diff),
		tostring(here.door), new and (", " .. (R.WHY[r.why] or r.why)) or ""))
	ns.Changed()
end

------------------------------------------------------------------------
-- What the game says
------------------------------------------------------------------------
-- A game text with one %s as a pattern: "%s has been reset." -> "^(.+) has been reset%.$". Every language has its own.
function ns.Pattern(fmt)
	if type(fmt) ~= "string" or not fmt:find("%%%d?%$?s") then return nil end
	local p = fmt:gsub("%%%d?%$?s", "\1"):gsub("[%(%)%.%+%-%*%?%[%]%^%$%%]", "%%%0"):gsub("\1", "(.+)", 1):gsub("\1", ".+")
	return "^" .. p .. "$"
end

local resetDone, tooMany
local resetFailed = {}
local function readStrings()
	resetDone = ns.Pattern(_G.INSTANCE_RESET_SUCCESS) or "^(.+) has been reset%.$"
	for i, k in ipairs({ "INSTANCE_RESET_FAILED", "INSTANCE_RESET_FAILED_OFFLINE", "INSTANCE_RESET_FAILED_ZONING" }) do
		resetFailed[i] = ns.Pattern(_G[k]) or false
	end
	tooMany = Str(_G.TRANSFER_ABORT_TOO_MANY_INSTANCES) or "You have entered too many instances recently."
end
readStrings()

-- One reset covers every dungeon you left, each with its own line, and a line can reach us by two events. A line that
-- fits a run closes it at once. When the whole burst is in and none fitted, the runs left outside in the last hour
-- can't be trusted to go on: they are marked, and coming back counts as a new run with a question mark.
local burst
function ns.OnReset(name, failed)
	local key = R.Plain(name)
	if not burst then
		burst = { seen = {}, failed = {}, closed = 0, other = 0 }
		C_Timer.After(2, function()
			local b = burst
			burst = nil
			if b.closed > 0 or b.other == 0 then return end
			local _, open = R.Reset(ns.data.runs, ns.char, "", ns.Now())
			for _, r in ipairs(open) do
				if r.kind ~= "raid" and ns.Now() - r.out <= R.AWAY and not b.failed[R.Plain(r.name)] then r.unclear = true end
			end
		end)
	end
	if burst.seen[key] then return end
	burst.seen[key] = true
	if failed then
		burst.failed[key] = true
		ns.Log("reset failed", name)
		return
	end
	local closed = R.Reset(ns.data.runs, ns.char, name, ns.Now())
	burst.closed, burst.other = burst.closed + closed, burst.other + (closed == 0 and 1 or 0)
	ns.Log("reset line", ("%s, %d run%s closed"):format(name, closed, closed == 1 and "" or "s"))
	ns.Changed()
end

local refusedAt = 0
function ns.OnRefused(event)
	local now = ns.Now()
	if now - refusedAt < 5 then return end -- the same refusal, said in two places
	refusedAt = now
	local map = ns.DungeonHere()
	local last = ns.data.runs[#ns.data.runs]
	if not map and last and last.char == ns.char then map = last.map end
	ns.Log("refused", ("%s, map %s"):format(event, tostring(map)))
	if not map then return end
	local mine, all = #R.InHour(ns.data.runs, ns.char, map, now), #R.InHour(ns.data.runs, nil, map, now)
	ns.data.full[ns.char] = ns.data.full[ns.char] or {}
	ns.data.full[ns.char][map] = now
	local r = R.Last(ns.data.runs, ns.char, map)
	fact("refused", map, r and r.name or nil, mine, all)
	ns.Changed()
end

function ns.OnText(event, text)
	text = Str(text)
	if not text or not ns.char then return end
	if text == tooMany then ns.OnRefused(event) return end
	for _, p in ipairs(resetFailed) do
		local name = p and text:match(p)
		if name then ns.OnReset(name, true) return end
	end
	local name = text:match(resetDone)
	if name then ns.OnReset(name) end
end

function ns.OnBoss(enc, name)
	enc = Num(enc)
	local a = ns.active
	if not (enc and a) then return end
	local r, split = R.Boss(ns.data.runs, a, enc, ns.Now())
	ns.active = r
	ns.WingFromBoss(r, enc)
	ns.Log(split and "boss again, new run" or "boss", ("%s (%d), %s"):format(Str(name) or "?", enc, R.Label(r)))
	if split then announce(r) end
	ns.AskLocks()
	ns.Changed()
end

function ns.OnMoney()
	local now = Num((ns.Call(GetMoney)))
	if now and ns.money and ns.active then R.Gold(ns.active, now - ns.money) end
	ns.money = now or ns.money
end

------------------------------------------------------------------------
-- The game's own list of saved instances (raids, and dungeons with a daily lock). The lockout's ID is never kept.
------------------------------------------------------------------------
function ns.AskLocks()
	if type(RequestRaidInfo) ~= "function" or ns.asking then return end
	ns.asking = true
	C_Timer.After(2, function() ns.asking = nil; ns.Call(RequestRaidInfo) end)
end

function ns.ReadLocks()
	if not (ns.char and type(GetNumSavedInstances) == "function" and type(GetSavedInstanceInfo) == "function") then return end
	local now, list = ns.Now(), {}
	for i = 1, Num((ns.Call(GetNumSavedInstances))) or 0 do
		local ok, name, _, left, diffId, locked, extended, _, raid, _, diff, total, done, _, map = pcall(GetSavedInstanceInfo, i)
		name, left = ok and Str(name) or nil, ok and Num(left) or nil
		if name and left and left > 0 and not issecret(locked) and not issecret(extended) and (locked or extended) then
			local till = now + left
			list[#list + 1] = { name = name, diff = Str(diff), map = Num(map), till = till, total = Num(total), done = Num(done),
				raid = not issecret(raid) and raid and true or nil }
			for j = #ns.data.runs, 1, -1 do
				local r = ns.data.runs[j]
				if r.t < now - R.LOOK_BACK then break end
				if r.char == ns.char and not r.closed and (r.map == Num(map) or r.name == name) and (not r.diff or r.diff == Num(diffId)) then
					r.lock = till
					break
				end
			end
		end
	end
	ns.data.locks[ns.char] = #list > 0 and list or nil
	ns.Changed()
end

-- Every lockout that still runs, yours first, then by when it ends.
function ns.Locks()
	local now, out = ns.Now(), {}
	for char, list in pairs(ns.data.locks) do
		for _, l in ipairs(list) do
			if l.till > now then out[#out + 1] = { char = char, mine = char == ns.char, lock = l } end
		end
	end
	table.sort(out, function(a, b)
		if a.mine ~= b.mine then return a.mine end
		if a.char ~= b.char then return a.char < b.char end
		return a.lock.till < b.lock.till
	end)
	return out
end

------------------------------------------------------------------------
-- A full dungeon opens again: said once
------------------------------------------------------------------------
local waiting = {}
function ns.CheckOpen()
	for _, e in ipairs(R.Recent(ns.data.runs, ns.char, ns.Now())) do
		if ns.StatusOf(e.map).full then waiting[e.map] = e.name end
	end
	for map, name in pairs(waiting) do
		if not ns.StatusOf(map).full then
			waiting[map] = nil
			if ns.db.open then ns:Print(name .. " is open again.") end
		end
	end
end

------------------------------------------------------------------------
-- Start
------------------------------------------------------------------------
function ns.CharKey()
	local name = Str((ns.Call(UnitName, "player")))
	local realm = Str((ns.Call(GetRealmName)))
	return name and (realm and realm ~= "" and (name .. " - " .. realm) or name) or nil
end
function ns.ShortName(char) return (tostring(char):gsub(" %- .*$", "")) end

ns.On("ADDON_LOADED", function(_, name)
	if name ~= ADDON then return end
	ns.LoadSaved()
	if ns.OnLoaded then ns.OnLoaded() end
end)

ns.On("PLAYER_LOGIN", function()
	ns.char = ns.CharKey()
	if not ns.char or not ns.data then return end
	readStrings()
	ns.On("PLAYER_ENTERING_WORLD", function(_, _, reload)
		reload = reload == true
		ns.Where(reload)
		-- now and then the game names the dungeon a moment late
		C_Timer.After(1, function() ns.Where(reload) end)
	end)
	ns.On("ZONE_CHANGED_NEW_AREA", function() ns.Where() end)
	ns.On("PLAYER_LEAVING_WORLD", function() ns.NoteOutside() end)
	ns.On("PLAYER_LOGOUT", function() if ns.active then R.Pause(ns.active, ns.Now()) end end)
	ns.On("PLAYER_MONEY", function() ns.OnMoney() end)
	ns.On("ENCOUNTER_END", function(_, enc, name, _, _, success)
		if Num(success) == 1 then ns.OnBoss(enc, name) end
	end)
	ns.On("CHAT_MSG_SYSTEM", function(e, text) ns.OnText(e, text) end)
	ns.On("SYSMSG", function(e, text) ns.OnText(e, text) end)
	ns.On("UI_ERROR_MESSAGE", function(e, _, text) ns.OnText(e, text) end)
	ns.On("UI_INFO_MESSAGE", function(e, _, text) ns.OnText(e, text) end)
	ns.On("UPDATE_INSTANCE_INFO", function() ns.ReadLocks() end)
	ns.Counter.Start()
	ns.AskLocks()
	-- one slow clock: where you stand outside (for the door), and the minutes on the counter
	local ticks = 0
	C_Timer.NewTicker(2, function()
		ticks = ticks + 1
		ns.NoteOutside()
		if ticks % 5 == 0 then ns.CheckOpen(); ns.Changed() end
	end)
end)
