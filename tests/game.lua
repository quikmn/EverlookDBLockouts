-- The part of the game this addon reads, on top of wowmock.lua (the family's shared mock). Tests move the player and the
-- clock: G.Go(dungeon or nil), G.Pass(seconds), G.Say(text), G.Boss(id), G.Login() ...
G = { now = os.time({ year = 2026, month = 12, day = 22, hour = 14, min = 0, sec = 0 }), here = nil, pos = { 0, 0, 0, 1 }, saved = {}, asked = 0 }

GetServerTime = function() return G.now end
GetRealmName = function() return "Everlook" end
GetInstanceInfo = function()
	local h = G.here
	if not h then return "Kalimdor", "none", 0, "", 0, 0, false, 1, 0 end
	return h.name, h.kind or "party", h.diff or 1, "Normal", 5, 0, false, h.map, 1
end
UnitPosition = function()
	if G.here then return nil end
	return unpack(G.pos)
end
RequestRaidInfo = function() G.asked = G.asked + 1 end
GetNumSavedInstances = function() return #G.saved end
GetSavedInstanceInfo = function(i)
	local s = G.saved[i]
	return s.name, 123456, s.left, s.diff or 9, s.locked ~= false, false, 0, s.raid ~= false, 40, s.diffName or "40 Player", s.total or 10, s.done or 0, false, s.map
end
INSTANCE_RESET_SUCCESS = "%s has been reset."
INSTANCE_RESET_FAILED = "Cannot reset %s.  There are players still inside the instance."
INSTANCE_RESET_FAILED_OFFLINE = "Cannot reset %s.  There are players offline in your party."
INSTANCE_RESET_FAILED_ZONING = "Cannot reset %s.  There are players in your party attempting to zone into an instance."
TRANSFER_ABORT_TOO_MANY_INSTANCES = "You have entered too many instances recently."
MOCK.money = 100000

G.DM = { map = 429, name = "Dire Maul" }
G.STRAT = { map = 329, name = "Stratholme" }
G.MC = { map = 409, name = "Molten Core", kind = "raid", diff = 9 }
G.EAST, G.WEST = { -3980, 777, 160, 1 }, { -3830, 1250, 160, 1 }

function G.Pass(s) G.now = G.now + s; MOCK.time = MOCK.time + s end
function G.Tick(n) for _ = 1, n or 5 do for _, fn in ipairs(MOCK.tickers) do fn() end end end
function G.Go(d, door)
	if door then G.pos = door end
	if d and not G.here then MOCK.Fire("PLAYER_LEAVING_WORLD") end
	G.here = d
	MOCK.Fire("PLAYER_ENTERING_WORLD", false, false)
	MOCK.RunTimers()
end
function G.Say(text) MOCK.Fire("CHAT_MSG_SYSTEM", text, ""); MOCK.RunTimers() end
function G.Reset(d) G.Say(d.name .. " has been reset.") end
function G.Boss(id, name) MOCK.Fire("ENCOUNTER_END", id, name or "Boss", 1, 5, 1); MOCK.RunTimers() end
function G.Gold(c) MOCK.money = MOCK.money + c; MOCK.Fire("PLAYER_MONEY") end
