-- EverlookDB Lockouts: the window (/elock), its settings and the chat commands.
-- Pages: "This hour" (each dungeon, its runs, and corrections), "History", "Lockouts" and "Settings".
local ADDON, ns = ...
local R, C, UI = ns.Runs, ns.Counter, ns.UI

local app = UI:NewApp({
	name = ns.NAME,
	addon = ADDON,
	slash = ns.SLASH,
	aliases = { "/lockouts" },
	subtitle = "Dungeon runs",
	frameName = ns.PREFIX,
	accent = { 0.620, 0.660, 0.980 },
	tagline = "Dungeon runs per hour against the limit, a history of them, and your raid lockouts.",
	windowDesc = "this hour, the history and your lockouts",
	width = 760,
	position = function() return ns.db end,
	onShow = function() ns.AskLocks() end,
})
ns.app = app

------------------------------------------------------------------------
-- Settings (window and chat)
------------------------------------------------------------------------
app:Setting({ key = "show", type = "choice", label = "Show the counter as",
	desc = "Automatic: the small box, or only the plugin on EverlookDB Bar when that addon is loaded.",
	choices = {
		{ value = "auto", text = "Automatic" }, { value = "box", text = "Small box" },
		{ value = "minimap", text = "Minimap button" }, { value = "bar", text = "Only on a bar" },
	},
	keywords = { "minimap", "bar", "broker", "hide", "minimize", "icon", "frame" }, default = "auto",
	get = function() return ns.db.show end, set = function(v) C.SetShow(v) end })
app:Setting({ key = "scale", type = "number", label = "Size of the small box", min = 0.7, max = 2, step = 0.05, default = 1,
	keywords = { "scale", "bigger", "smaller" },
	get = function() return ns.db.scale end, set = function(v) C.SetScale(v) end })
app:Setting({ key = "cap", type = "number", label = "Runs per dungeon and hour", min = 1, max = 30, step = 1, default = 5,
	desc = "5 since Blizzard's hotfix of 20 November 2026 (it was 10). Change it here if they change it again.",
	keywords = { "limit", "maximum", "hour" },
	get = function() return ns.db.cap end, set = function(v) ns.db.cap = v; ns.Changed() end })
app:Setting({ key = "chat", type = "bool", label = "Say in chat which run this is", default = true,
	desc = "One line when you enter a new run: \"Dire Maul: run 3 of 5 this hour.\"",
	keywords = { "announce", "message" },
	get = function() return ns.db.chat end, set = function(v) ns.db.chat = v end })
app:Setting({ key = "open", type = "bool", label = "Say in chat when a full dungeon opens again", default = true,
	keywords = { "announce", "message", "ready", "alert" },
	get = function() return ns.db.open end, set = function(v) ns.db.open = v end })

------------------------------------------------------------------------
-- Page: this hour
------------------------------------------------------------------------
-- The dungeon "Add a run" is about: the one the counter shows, else the last one you ran.
local function addTarget()
	local map, name = C.Current()
	if map then return map, name end
	for i = #ns.data.runs, 1, -1 do
		local r = ns.data.runs[i]
		if r.char == ns.char and r.kind ~= "raid" then return r.map, r.name end
	end
end

app:Section("hour", "This hour", function(stack)
	UI.Header(stack, "This hour", "The limit is per dungeon, so each one has its own count.")
	UI.List(stack, {
		items = function() return R.Recent(ns.data.runs, ns.char, ns.Now()) end,
		title = function(e) return e.name end,
		detail = function(e) return C.Say(ns.StatusOf(e.map)) end,
		empty = "No dungeon runs in the last hour.",
	})
	UI.Header(stack, "Runs")
	UI.List(stack, {
		items = function()
			local out = {}
			for _, e in ipairs(R.Recent(ns.data.runs, ns.char, ns.Now())) do
				local list = R.InHour(ns.data.runs, ns.char, e.map, ns.Now())
				for i = #list, 1, -1 do out[#out + 1] = list[i] end
			end
			return out
		end,
		title = function(r) return r.name end,
		titleWidth = 170,
		detail = function(r) return C.RunLine(r, true) end,
		tooltip = function(r)
			local t = { R.Label(r), "Counted as a new run: " .. (R.WHY[r.why] or "?") .. "." }
			if R.GUESS[r.why] then t[#t + 1] = "This one is a guess. If it was the same run as before, Remove takes it off the count." end
			return t
		end,
		buttons = {
			{ label = function(r) return r.wing and "Wing: " .. r.wing or "Set wing" end, width = 130,
				shown = function(r) return ns.Wings(r.map) ~= nil end, onClick = function(r) ns.CycleWing(r) end },
			{ label = "Remove", width = 90, confirm = true, style = "plain", shown = function(r) return r ~= ns.active end,
				onClick = function(r) R.Remove(ns.data.runs, r); ns.Changed() end },
		},
		empty = "They are listed here as you make them.",
	})
	UI.ButtonRow(stack, {
		{ label = "Add a run", width = 120,
			desc = function()
				local _, name = addTarget()
				return name and ("Counts one more run of " .. name .. ", for one that was missed.") or "Counts a missed run of the dungeon you ran last."
			end,
			onClick = function()
				local map, name = addTarget()
				if not map then ns:Print("no dungeon yet: go into one first.") return end
				R.Add(ns.data.runs, { char = ns.char, map = map, name = name, kind = "party" }, ns.Now())
				ns.Changed()
			end },
	})
	UI.Note(stack, "A new run counts when you go in after a reset. Dying, a repair, a disconnect or a failed reset goes on with the same run.")
end, { icon = "clock" })

------------------------------------------------------------------------
-- Page: history
------------------------------------------------------------------------
local function who() if ns.db.histAll then return nil end return ns.char end
local function midnight(now)
	local d = date("*t", now)
	return now - (d.hour * 3600 + d.min * 60 + d.sec)
end
local function totalText(from)
	return function()
		local t = R.Totals(ns.data.runs, who(), from(ns.Now()), ns.Now())
		if t.n == 0 then return "none" end
		return ("%d run%s, %s inside, %s"):format(t.n, t.n == 1 and "" or "s", R.Span(t.time), R.Money(t.gold))
	end
end
local HISTORY_ROWS = 60

app:Setting({ key = "histall", type = "bool", label = "All my characters", default = false,
	desc = "The history of every character on this account, not only this one.",
	keywords = { "alts", "account", "history" },
	get = function() return ns.db.histAll and true or false end, set = function(v) ns.db.histAll = v or nil; ns.Changed() end })

app:Section("history", "History", function(stack)
	UI.Header(stack, "History", "Every run since you installed the addon. It stays on your computer.")
	app:Widget(stack, "histall")
	UI.Stat(stack, "Today", totalText(midnight))
	UI.Stat(stack, "Last 7 days", totalText(function(now) return midnight(now) - 6 * 86400 end))
	UI.Stat(stack, "Last 30 days", totalText(function(now) return midnight(now) - 29 * 86400 end))
	UI.Stat(stack, "Ever", totalText(function() return 0 end))
	UI.Header(stack, "Per dungeon")
	UI.List(stack, {
		items = function() local _, by = R.Totals(ns.data.runs, who(), 0, ns.Now()); return by end,
		title = function(e) return e.name end,
		detail = function(e)
			return ("%d run%s, %s a run, %s a run"):format(e.n, e.n == 1 and "" or "s", R.Span(e.time / e.n), R.Money(e.gold / e.n))
		end,
		empty = "No runs yet.",
	})
	UI.Header(stack, "Latest runs")
	UI.List(stack, {
		items = function()
			local out, c = {}, who()
			for i = #ns.data.runs, 1, -1 do
				local r = ns.data.runs[i]
				if c == nil or r.char == c then out[#out + 1] = r end
				if #out >= HISTORY_ROWS then break end
			end
			return out
		end,
		title = function(r) return R.Label(r) end,
		detail = function(r)
			return date("%d %b ", r.t) .. C.RunLine(r, true) .. (ns.db.histAll and ", " .. ns.ShortName(r.char) or "")
		end,
		empty = "No runs yet.",
	})
end, { icon = "book" })

------------------------------------------------------------------------
-- Page: lockouts
------------------------------------------------------------------------
app:Section("locks", "Lockouts", function(stack)
	UI.Header(stack, "Lockouts", "Raids and daily dungeons you are saved to, from the game itself.")
	UI.List(stack, {
		items = ns.Locks,
		title = function(e) return e.lock.name end,
		detail = function(e)
			local l = e.lock
			local s = "opens in " .. R.Wait(l.till - ns.Now())
			if l.total and l.total > 0 and l.done then s = ("%d of %d bosses, "):format(l.done, l.total) .. s end
			if l.diff and l.diff ~= "" then s = l.diff .. ", " .. s end
			return s .. (e.mine and "" or "  " .. ns.ShortName(e.char))
		end,
		empty = "You are not saved to anything.",
	})
	UI.Note(stack, "Your other characters show as they were when you last played them.")
end, { icon = "lock" })

------------------------------------------------------------------------
-- Page: settings
------------------------------------------------------------------------
app:Section("settings", "Settings", function(stack)
	UI.Header(stack, "Counter")
	app:Widget(stack, "show")
	app:Widget(stack, "scale")
	UI.ButtonRow(stack, { { label = "Reset position", width = 130, desc = "Puts the small box back at the top of the screen.", onClick = C.ResetPlace } })
	UI.Header(stack, "Counting")
	app:Widget(stack, "cap")
	UI.Header(stack, "Chat")
	app:Widget(stack, "chat")
	app:Widget(stack, "open")
end, { icon = "gear" })

------------------------------------------------------------------------
-- Chat commands
------------------------------------------------------------------------
app:Command("count", "count", "this hour's runs, in chat", function()
	local recent = R.Recent(ns.data.runs, ns.char, ns.Now())
	if #recent == 0 then ns:Print("no dungeon runs in the last hour.") return end
	for _, e in ipairs(recent) do ns:Print(e.name .. ": " .. C.Say(ns.StatusOf(e.map)) .. ".") end
end)

app:Command("log", "log", "what the game said lately and how it was counted, to find a wrong count", function()
	local lines = ns.LogLines()
	for i = math.max(1, #lines - 14), #lines do ns:Print(lines[i]) end
end)

-- What the limit turned out to be, then the signals (all of them are in the saved file too).
function ns.LogLines()
	local out = {}
	for _, f in ipairs(ns.data.facts) do
		out[#out + 1] = ("%s  %s %s with %d run%s of this character and %d of all characters in the hour (limit set to %d)"):format(
			date("%m-%d %H:%M", f.at), f.kind == "refused" and "REFUSED at" or "LET IN to", f.name or ("map " .. tostring(f.map)),
			f.mine, f.mine == 1 and "" or "s", f.all, f.cap)
	end
	for _, l in ipairs(ns.data.log) do out[#out + 1] = l end
	if #out == 0 then out[1] = "Nothing yet." end
	return out
end

app:StatusLines(function()
	local n = #ns.data.runs
	return { ("%d run%s in the history."):format(n, n == 1 and "" or "s"), "The counter: " .. (C.Text():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) .. "." }
end)

app:Reset(nil, "every " .. ns.NAME .. " setting (the history stays)", function()
	for k in pairs(ns.db) do ns.db[k] = nil end
	for k, v in pairs(ns.DEFAULTS) do ns.db[k] = v end
	ns.db.placed = true
	C.SetScale(ns.db.scale)
	C.PlaceBox()
	ns.Changed()
end)
app:Reset("history", "the whole history of every character", function()
	for k in pairs(ns.LISTS) do ns.data[k] = {} end
	ns.active = nil
	ns.Where()
	ns.Changed()
end)

------------------------------------------------------------------------
-- Its page in the EverlookDB window (/edb)
------------------------------------------------------------------------
if UI.RegisterHomePage then
	UI.RegisterHomePage({
		addon = ADDON,
		status = function() return (C.Text():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end,
		rows = {
			{ label = "This hour", icon = "clock", desc = "Each dungeon's count and its runs.", onClick = function() app:Open("hour") end },
			{ label = "History", icon = "book", desc = "Runs per day and per dungeon, with time and gold.", onClick = function() app:Open("history") end },
			{ label = "Lockouts", icon = "lock", desc = "Raids and daily dungeons you are saved to.",
				value = function() local n = #ns.Locks(); return n > 0 and tostring(n) or nil end, onClick = function() app:Open("locks") end },
		},
		open = function() app:Open("hour") end,
		settings = function() app:Open("settings") end,
		-- for EverlookDB's Dungeons page: runs of a dungeon this hour, and the limit (by instance map ID)
		runs = function(map)
			if not (ns.data and ns.char) then return nil end
			local st = ns.StatusOf(map)
			return st.n, st.cap
		end,
	})
end

-- Runs once the saved data is loaded (Core.lua, ADDON_LOADED).
function ns.OnLoaded() app:RegisterSlash(ns.SLASH_ID) end
