-- EverlookDB Lockouts: the counter. One text, shown in one of three places:
--   a small box you can drag; its minus sign folds it into the minimap button, and a click on the button brings it back;
--   the minimap button, with the number of runs on it;
--   a LibDataBroker plugin, which EverlookDB Bar (or any other data-broker bar) shows.
-- With "auto" the box shows, unless EverlookDB Bar is loaded: its plugin says the same.
local _, ns = ...
local R, UI = ns.Runs, ns.UI
local U = UI.Util
local C = {}
ns.Counter = C

local function hexOf(c) return "|cff" .. U.Hex(c) end
local T -- the addon's theme (Options.lua makes the app after this file)
local MUTED, AMBER, RED, GREEN = hexOf(UI.Theme.muted), "|cffffb84d", hexOf(UI.Theme.danger), hexOf(UI.Theme.ok)

------------------------------------------------------------------------
-- What to show
------------------------------------------------------------------------
-- The dungeon the counter is about: the one you are in, else the last one with a run in this hour, else the one that
-- refused you. nil: nothing this hour.
function C.Current()
	local a = ns.active
	if a then return a.map, a.name, a end
	local e = R.Recent(ns.data.runs, ns.char, ns.Now())[1]
	if e then return e.map, e.name end
	return nil
end

-- Name, count and time as three texts, coloured: nearly full amber, full red.
function C.Parts()
	local map, name, run = C.Current()
	if not map then return MUTED .. "No runs this hour|r", "", "" end
	if run and run.kind == "raid" then return R.Label(run), "", MUTED .. R.Span(R.Time(run, ns.Now())) .. "|r" end
	local st = ns.StatusOf(map)
	local color = st.full and RED or st.n >= st.cap - 1 and AMBER or ""
	local count = color .. st.n .. "/" .. st.cap .. (color ~= "" and "|r" or "")
	local time = ""
	if st.full then
		time = st.wait and R.Wait(st.wait) or ("up to " .. R.Wait(st.atMost))
	elseif st.clears then
		time = R.Wait(st.clears)
	end
	if time ~= "" then time = (st.full and RED or MUTED) .. time .. "|r" end
	return name, count, time, st
end

function C.Text()
	local name, count, time = C.Parts()
	local s = name
	if count ~= "" then s = s .. " " .. count end
	if time ~= "" then s = s .. " " .. time end
	return s
end

-- One line for a run: when, wing (unless the row already names it), how long, bosses, gold.
function C.RunLine(r, noWing)
	local now = ns.Now()
	local s = date("%H:%M", r.t)
	if r.wing and not noWing then s = s .. "  " .. r.wing end
	s = s .. "  " .. R.Span(R.Time(r, now))
	if r == ns.active then s = s .. ", now" end
	local k = R.Kills(r)
	if k > 0 then s = s .. (", %d boss%s"):format(k, k == 1 and "" or "es") end
	if (r.gold or 0) ~= 0 then s = s .. ", " .. R.Money(r.gold) end
	if R.GUESS[r.why] then s = s .. " " .. AMBER .. "?|r" end
	return s
end

-- "2 of 5, the next slot opens in 12m"
function C.Say(st)
	if st.refused then return RED .. "The game says it's full|r (" .. st.n .. " counted). Open again in at most " .. R.Wait(st.atMost) end
	if st.full then return RED .. st.n .. " of " .. st.cap .. "|r, open again in " .. R.Wait(st.wait) end
	local s = st.n .. " of " .. st.cap
	if st.clears then s = s .. ", the oldest drops off in " .. R.Wait(st.clears) end
	return s
end

function C.Tooltip(tip, hints)
	local now = ns.Now()
	tip:AddLine(ns.NAME, 1, 1, 1)
	local recent = R.Recent(ns.data.runs, ns.char, now)
	if #recent == 0 then tip:AddLine("No dungeon runs in the last hour.", 0.75, 0.77, 0.82) end
	for i, e in ipairs(recent) do
		local st = ns.StatusOf(e.map)
		tip:AddDoubleLine(e.name, C.Say(st), 0.8, 0.74, 1, 0.9, 0.9, 0.92)
		if i <= 2 then
			for _, r in ipairs(st.list) do tip:AddLine("   " .. C.RunLine(r), 0.65, 0.68, 0.74) end
		end
	end
	-- your other characters, in the dungeon the counter is about
	local map = C.Current()
	if map then
		local others = {}
		for _, r in ipairs(R.InHour(ns.data.runs, nil, map, now)) do
			if r.char ~= ns.char then others[r.char] = (others[r.char] or 0) + 1 end
		end
		for char, n in pairs(others) do
			tip:AddDoubleLine(ns.ShortName(char) .. ", same dungeon", n .. " this hour", 0.65, 0.68, 0.74, 0.65, 0.68, 0.74)
		end
	end
	local d = date("*t", now)
	local today = R.Totals(ns.data.runs, ns.char, now - (d.hour * 3600 + d.min * 60 + d.sec), now)
	if today.n > 0 then
		tip:AddDoubleLine("Today", ("%d run%s, %s, %s"):format(today.n, today.n == 1 and "" or "s", R.Span(today.time), R.Money(today.gold)),
			0.65, 0.68, 0.74, 0.65, 0.68, 0.74)
	end
	for _, line in ipairs(hints or {}) do tip:AddLine(MUTED .. line .. "|r") end
end

------------------------------------------------------------------------
-- Where it shows
------------------------------------------------------------------------
local function barLoaded()
	local api = type(C_AddOns) == "table" and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
	return ns.Call(api, "EverlookBar") and true or false
end

-- "box", "minimap" or "bar"
function C.Where()
	local v = ns.db.show
	if v == "auto" then return barLoaded() and "bar" or "box" end
	return v
end

function C.SetShow(v)
	ns.db.show = v
	ns.Changed()
end

local function openWindow() if ns.app then ns.app:Toggle() end end

------------------------------------------------------------------------
-- The box
------------------------------------------------------------------------
local box
local BOX_H, PAD = 24, 8

local function savePlace()
	local l, t = box:GetLeft(), box:GetTop()
	if l and t then ns.db.boxX, ns.db.boxY = math.floor(l + 0.5), math.floor(t + 0.5) end
end

function C.PlaceBox()
	if not box then return end
	box:ClearAllPoints()
	if ns.db.boxX and ns.db.boxY then
		box:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", ns.db.boxX, ns.db.boxY)
	else
		box:SetPoint("TOP", UIParent, "TOP", 0, -120)
	end
end

local function makeBox()
	if box then return box end
	T = ns.app and ns.app.T or UI.Theme
	box = CreateFrame("Button", ns.PREFIX .. "Box", UIParent)
	box.eluiTheme = T
	box:SetHeight(BOX_H)
	box:SetFrameStrata("MEDIUM")
	box:RegisterForClicks("AnyUp")
	box.bg, box.edge = U.RoundBox(box, 6, { T.bg[1], T.bg[2], T.bg[3], 0.88 }, T.border)
	box.icon = box:CreateTexture(nil, "ARTWORK")
	box.icon:SetSize(14, 14)
	box.icon:SetPoint("LEFT", PAD, 0)
	box.icon:SetTexture(ns.ICON)
	box.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	local function text(size, color)
		local fs = UI.Text(box, size, color)
		fs:SetWordWrap(false)
		return fs
	end
	box.name = text(T.font, T.text)
	box.count = text(T.font + 1, T.text)
	box.time = text(T.fontSmall + 1, T.muted)
	box.name:SetPoint("LEFT", box.icon, "RIGHT", 6, 0)
	box.count:SetPoint("LEFT", box.name, "RIGHT", 8, 0)
	box.time:SetPoint("LEFT", box.count, "RIGHT", 6, 0)
	-- the minus sign: only while the mouse is over the box, over the time's end, so the box stays small
	box.fold = UI.IconButton(box, "minus", "Fold into the minimap button", function() C.SetShow("minimap") end, 18, "-")
	box.fold:SetPoint("RIGHT", -3, 0)
	box.fold:Hide()
	local function hover(on)
		box.over = on
		box.fold:SetShown(on)
		C.SizeBox()
	end
	box:SetScript("OnEnter", function(self)
		hover(true)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM", 0, -4)
		C.Tooltip(GameTooltip, { "Click: this hour and the history", "Drag: move it" })
		GameTooltip:Show()
	end)
	box:SetScript("OnLeave", function(self)
		GameTooltip:Hide()
		if not self:IsMouseOver() then hover(false) end
	end)
	box.fold:HookScript("OnLeave", function() if not box:IsMouseOver() then hover(false) end end)
	box:SetScript("OnClick", function() GameTooltip:Hide(); openWindow() end)
	UI.Movable(box, { onStart = function() GameTooltip:Hide() end, onMoved = savePlace })
	box:SetScale(ns.db.scale or 1)
	C.PlaceBox()
	C.box = box
	return box
end

local function widthOf(fs)
	local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
	return ns.Num(w) or 0
end

function C.SizeBox()
	if not box then return end
	local w = PAD + 14 + 6 + widthOf(box.name) + PAD
	if box.hasCount then w = w + 8 + widthOf(box.count) end
	if box.hasTime then w = w + 6 + widthOf(box.time) end
	if box.over then w = w + 18 end
	box:SetWidth(math.ceil(w))
end

function C.SetScale(v)
	ns.db.scale = v
	if box then box:SetScale(v) end
end

function C.ResetPlace()
	ns.db.boxX, ns.db.boxY = nil, nil
	C.PlaceBox()
end

------------------------------------------------------------------------
-- The minimap button
------------------------------------------------------------------------
local button
local function placeButton()
	local a = math.rad(ns.db.angle or 215)
	local r = (Minimap:GetWidth() or 140) / 2 + 10
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

local function makeButton()
	if button or not Minimap then return button end
	local b = CreateFrame("Button", ns.PREFIX .. "MinimapButton", Minimap)
	b:SetSize(31, 31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:RegisterForClicks("AnyUp")
	b:RegisterForDrag("LeftButton")
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetSize(20, 20)
	bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	bg:SetPoint("TOPLEFT", 7, -5)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetSize(17, 17)
	b.icon:SetPoint("TOPLEFT", 7, -6)
	b.icon:SetTexture(ns.ICON)
	b.icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
	local border = b:CreateTexture(nil, "OVERLAY")
	border:SetSize(53, 53)
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetPoint("TOPLEFT")
	b.count = b:CreateFontString(nil, "OVERLAY")
	b.count:SetFont(U.Font(), 11, "OUTLINE")
	b.count:SetPoint("BOTTOMRIGHT", -1, 2)
	b:SetScript("OnClick", function(_, mouse)
		GameTooltip:Hide()
		if mouse == "RightButton" then openWindow() else C.SetShow("box") end
	end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		C.Tooltip(GameTooltip, { "Click: the small box", "Right-click: this hour and the history" })
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetScript("OnDragStart", function(self)
		-- in a button drawer (EverlookDB Bar, MinimapButtonBag...) it is not ours to move around the minimap
		if self:GetParent() ~= Minimap then return end
		self:SetScript("OnUpdate", function()
			local mx, my = Minimap:GetCenter()
			local scale = Minimap:GetEffectiveScale()
			local cx, cy = GetCursorPosition()
			if not (mx and cx) then return end
			ns.db.angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx)) % 360
			placeButton()
		end)
	end)
	b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	button = b
	C.button = b
	placeButton()
	return b
end

------------------------------------------------------------------------
-- The plugin for EverlookDB Bar and other data-broker bars
------------------------------------------------------------------------
local ldb
local function makePlugin()
	local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
	if ldb or not LDB then return end
	ldb = LDB:NewDataObject(ns.PREFIX, {
		type = "data source", label = "Lockouts", text = "", icon = ns.ICON,
		OnClick = function() openWindow() end,
		OnTooltipShow = function(tip) C.Tooltip(tip, { "Click: this hour and the history" }) end,
	})
	C.ldb = ldb
end

-- The first time both are installed the plugin goes on the bar by itself. Once: taken off, it stays off.
local function placeOnBar()
	local API = type(EverlookBar) == "table" and EverlookBar.API
	if ns.db.placed or not (API and API.Place and API.GetPlacement) then return end
	if ns.Call(API.GetPlacement, ns.PREFIX) or ns.Call(API.Place, ns.PREFIX, 1, "right") then ns.db.placed = true end
end

------------------------------------------------------------------------
function C.Draw()
	if not (ns.data and ns.char and C.started) then return end
	if ldb then
		local s = C.Text()
		if ldb.text ~= s then ldb.text = s end
	end
	local where = C.Where()
	if where == "box" then
		makeBox()
		local name, count, time = C.Parts()
		if ns.active and ns.active.wing then name = R.Label(ns.active) end
		box.name:SetText(name)
		box.count:SetText(count)
		box.time:SetText(time)
		box.hasCount, box.hasTime = count ~= "", time ~= ""
		C.SizeBox()
	end
	if box then box:SetShown(where == "box") end
	if where == "minimap" then makeButton() end
	if button then
		button:SetShown(where == "minimap")
		local map, _, run = C.Current()
		local st = map and not (run and run.kind == "raid") and ns.StatusOf(map)
		button.count:SetText(st and st.n > 0 and ((st.full and RED or st.n >= st.cap - 1 and AMBER or "|cffffffff") .. st.n .. "|r") or "")
	end
end

function C.Start()
	C.started = true
	makePlugin()
	placeOnBar()
	C.Draw()
end
