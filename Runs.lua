-- EverlookDB Lockouts: the counting rules. Nothing here talks to the game: every function gets the saved runs, what
-- happened and the time, so tests/run.lua can play any evening through it.
--
-- A run is one copy of a dungeon or raid. The game has no function that says how many you made, so they are counted:
--   1. entering a dungeon with no open run there starts one;
--   2. the game's "Dire Maul has been reset." closes the run, and the next visit starts a new one;
--   3. a boss that already died in the run dies again after you came back: the dungeon was reset without the message
--      (only the group leader is sure to see it). The visit since you came back becomes its own run;
--   4. coming back after more than AWAY seconds outside starts a new run, marked as a guess. A saved raid goes on until
--      its lockout ends.
-- Everything else (a corpse run, a repair, /reload, a disconnect, a failed reset) goes on with the same run.
--
-- The limit is per dungeon, not over all of them (Blizzard's hotfix of 20 November 2026: "reset and enter each dungeon a
-- maximum of 5 times per hour"). A wing is only a label: it never decides what counts.
--
-- run = { char, map, name, kind = "party" | "raid", diff,
--         t = entered, out = left (nil while inside), time = seconds inside, since = inside since (not yet in time),
--         gold = copper gained inside, boss = { [encounter ID] = the visit it died in },
--         visit = which visit this is, vt / vg / vtime = when it began, its gold, its seconds,
--         wing, wingBy = "boss" | "door" | "you", door = index in db.doors[map],
--         why = why it counts as a new run (R.WHY), closed = why it is over, lock = when its lockout ends }
local _, ns = ...
local R = {}
ns.Runs = R

R.HOUR = 3600
R.AWAY = 3600
R.LOOK_BACK = 8 * 86400 -- open runs older than this are never touched again (a raid lockout lasts a week)

R.WHY = {
	first = "no open run here", reset = "reset", boss = "a boss died again, so it was reset",
	away = "more than an hour away", unclear = "a reset message I could not match", difficulty = "another difficulty",
	you = "added by you",
}
R.GUESS = { away = true, unclear = true }

local function max(a, b) return a > b and a or b end

-- The newest run of this character in this map, and its index.
function R.Last(runs, char, map)
	for i = #runs, 1, -1 do
		local r = runs[i]
		if r.char == char and r.map == map then return r, i end
	end
end

-- Seconds inside, up to now.
function R.Time(r, now) return (r.time or 0) + (r.since and max(0, now - r.since) or 0) end

local function stopClock(r, now)
	if not r.since then return end
	local s = max(0, now - r.since)
	r.time, r.vtime, r.since = (r.time or 0) + s, (r.vtime or 0) + s, nil
end

local function newRun(runs, o, now, why)
	local r = { char = o.char, map = o.map, name = o.name, kind = o.kind, diff = o.diff, t = now, time = 0, gold = 0,
		boss = {}, visit = 1, vt = now, vg = 0, vtime = 0, since = now, why = why, door = o.door }
	runs[#runs + 1] = r
	return r
end

-- Why coming to this place would be a new run, or nil when the run goes on.
function R.WhyNew(r, o, now)
	if not r then return "first" end
	if r.closed then return r.closed end
	if r.diff and o.diff and r.diff ~= o.diff then return "difficulty" end
	if r.lock and r.lock > now then return nil end
	if r.unclear then return "unclear" end
	if now - (r.out or r.seen or r.t) > R.AWAY then return "away" end
	return nil
end

-- You are inside: o = { char, map, name, kind, diff, door, reload = true after a /reload }. Returns the run, and true
-- when it is a new one.
function R.Enter(runs, o, now)
	local r = R.Last(runs, o.char, o.map)
	local why = R.WhyNew(r, o, now)
	if why then
		if r and not r.closed then r.closed = why end
		return newRun(runs, o, now, why), true
	end
	if not o.reload then
		r.back = r.out or r.seen or now -- when the visit before this one ended (a split puts it back)
		r.visit, r.vt, r.vg, r.vtime = (r.visit or 1) + 1, now, 0, 0
		r.vdoor = o.door
	end
	r.out, r.seen, r.since = nil, nil, now
	r.diff, r.name = r.diff or o.diff, o.name or r.name
	return r, false
end

function R.Leave(r, now)
	stopClock(r, now)
	r.out = now
end

-- Logging out or reloading inside: keep the clock's seconds, still inside as far as we know.
function R.Pause(r, now)
	stopClock(r, now)
	r.seen = now
end

function R.Gold(r, copper)
	r.gold = (r.gold or 0) + copper
	r.vg = (r.vg or 0) + copper
end

-- A boss died. Returns the run it belongs to (a new one by rule 3), and true when it was split off.
function R.Boss(runs, r, enc, now)
	local visit = r.visit or 1
	local before = r.boss[enc]
	if not (before and before < visit) then
		r.boss[enc] = visit
		return r, false
	end
	local running = r.since ~= nil
	stopClock(r, now)
	local n = newRun(runs, r, r.vt, "boss")
	n.gold, n.vg, n.time, n.vtime = r.vg or 0, r.vg or 0, r.vtime or 0, r.vtime or 0
	n.since = running and now or nil
	n.door = r.vdoor
	r.gold, r.time = (r.gold or 0) - n.gold, max(0, (r.time or 0) - n.time)
	for e, v in pairs(r.boss) do
		if v == visit then n.boss[e] = 1 end
	end
	for e in pairs(n.boss) do r.boss[e] = nil end
	r.out, r.closed, r.visit = r.back or r.vt, "boss", visit - 1
	n.boss[enc] = 1
	return n, true
end

local function plain(s) return (tostring(s or ""):lower():gsub("[%s%p]+", "")) end
R.Plain = plain

-- "<name> has been reset." Closes this character's open runs there and returns how many. A name that fits no run
-- closes nothing: the open runs outside are marked unclear, so coming back counts as a new run with a question mark.
function R.Reset(runs, char, name, now)
	local want, closed, open = plain(name), 0, {}
	for i = #runs, 1, -1 do
		local r = runs[i]
		if r.t < now - R.LOOK_BACK then break end
		if r.char == char and not r.closed and r.out then
			if plain(r.name) == want then
				r.closed, closed = "reset", closed + 1
			else
				open[#open + 1] = r
			end
		end
	end
	return closed, open
end

-- The runs of this dungeon that count now, oldest first.
function R.InHour(runs, char, map, now)
	local list = {}
	for i = #runs, 1, -1 do
		local r = runs[i]
		if r.t <= now - R.HOUR then
			-- a split run is saved after a later one now and then: look a little further back, not through years
			if r.t <= now - 2 * R.HOUR then break end
		elseif r.map == map and (char == nil or r.char == char) and r.kind ~= "raid" then
			table.insert(list, r)
		end
	end
	table.sort(list, function(a, b) return a.t < b.t end)
	return list
end

-- Where you stand with one dungeon: { n, cap, list, full, wait = seconds until you can enter again (0: now; nil: not
-- known), clears = seconds until the oldest run stops counting }. refused: when the game last said no.
function R.Status(runs, char, map, now, cap, refused)
	local list = R.InHour(runs, char, map, now)
	local n = #list
	local st = { n = n, cap = cap, list = list, wait = 0 }
	if n > 0 then st.clears = list[1].t + R.HOUR - now end
	if n >= cap then
		st.full, st.wait = true, list[n - cap + 1].t + R.HOUR - now
	elseif refused and now - refused < R.HOUR and not (n > 0 and list[n].t > refused) then
		-- the game refused you with fewer runs counted: some were missed, and when they were isn't known
		st.full, st.refused, st.wait = true, true, nil
		st.atMost = refused + R.HOUR - now
	end
	return st
end

-- Dungeons with a run in the last hour, the latest first: { { map, name, t }, ... }
function R.Recent(runs, char, now)
	local out, seen = {}, {}
	for i = #runs, 1, -1 do
		local r = runs[i]
		if r.t <= now - 2 * R.HOUR then break end
		if r.t > now - R.HOUR and r.char == char and r.kind ~= "raid" then
			local e = seen[r.map]
			if not e then
				e = { map = r.map, name = r.name, t = r.t }
				seen[r.map] = e
				out[#out + 1] = e
			elseif r.t > e.t then e.t = r.t end
		end
	end
	table.sort(out, function(a, b) return a.t > b.t end)
	return out
end

-- Totals of the runs entered at or after from (char nil: every character): n, time, gold, and the same per dungeon.
function R.Totals(runs, char, from, now)
	local all, by, order = { n = 0, time = 0, gold = 0 }, {}, {}
	for _, r in ipairs(runs) do
		if r.t >= from and (char == nil or r.char == char) then
			local e = by[r.map]
			if not e then
				e = { map = r.map, name = r.name, n = 0, time = 0, gold = 0 }
				by[r.map] = e
				order[#order + 1] = e
			end
			for _, x in ipairs({ all, e }) do
				x.n, x.time, x.gold = x.n + 1, x.time + R.Time(r, now), x.gold + (r.gold or 0)
			end
		end
	end
	table.sort(order, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.name < b.name end)
	return all, order
end

function R.Remove(runs, run)
	for i = #runs, 1, -1 do
		if runs[i] == run then table.remove(runs, i) return true end
	end
	return false
end

-- A run you made that wasn't counted: entered and left now, and closed.
function R.Add(runs, o, now)
	local r = newRun(runs, o, now, "you")
	r.since, r.out, r.closed = nil, now, "you"
	return r
end

------------------------------------------------------------------------
-- Words
------------------------------------------------------------------------
function R.Span(s)
	s = math.floor(max(0, s or 0))
	if s < 60 then return "<1m" end
	local m = math.floor(s / 60)
	if m < 60 then return m .. "m" end
	local h = math.floor(m / 60)
	if h < 24 then return ("%dh %02dm"):format(h, m % 60) end
	return ("%dd %dh"):format(math.floor(h / 24), h % 24)
end

-- A wait, rounded up: "12m" is never said with 12 and a half to go.
function R.Wait(s) return R.Span(math.ceil(max(0, s or 0) / 60) * 60) end

function R.Money(c)
	local sign = c < 0 and "-" or ""
	c = math.floor(math.abs(c))
	local g, s = math.floor(c / 10000), math.floor(c / 100) % 100
	if g >= 100 or (g > 0 and s == 0) then return sign .. g .. "g" end
	if g > 0 then return ("%s%dg %ds"):format(sign, g, s) end
	if s > 0 then return sign .. s .. "s" end
	return sign .. (c % 100) .. "c"
end

function R.Label(r) return r.wing and ("%s (%s)"):format(r.name or "?", r.wing) or r.name or "?" end
function R.Kills(r) local n = 0; for _ in pairs(r.boss or {}) do n = n + 1 end return n end
