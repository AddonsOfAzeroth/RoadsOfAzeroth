-- Roads of Azeroth by DinX: Mining skill guide.
-- Your Mining skill, the ore to mine now and the zones where it is found (for
-- your level and faction), which bars give skill when you smelt, and "show me
-- the way" to the nearest good zone. One click = one target for the arrow.
-- Read-only: it never casts, smelts, moves or trains anything.
local _, ns = ...
local RoA = ns.RoA
local L = RoA.L
local S = RoA.Style
local IsSecret = RoA.IsSecret

local M = RoA:NewModule("Mining")

local WIDTH = 320
local ROWS = 6
local LINE_H = 16

---------------------------------------------------------------------------
-- Data (classic). f = faction: a = Alliance side, h = Horde side, c = contested
---------------------------------------------------------------------------
M.ZONES = {
	[1426] = { name = "Dun Morogh", min = 1, max = 10, f = "a" },
	[1429] = { name = "Elwynn Forest", min = 1, max = 10, f = "a" },
	[1439] = { name = "Darkshore", min = 10, max = 20, f = "a" },
	[1436] = { name = "Westfall", min = 10, max = 20, f = "a" },
	[1432] = { name = "Loch Modan", min = 10, max = 20, f = "a" },
	[1411] = { name = "Durotar", min = 1, max = 10, f = "h" },
	[1412] = { name = "Mulgore", min = 1, max = 10, f = "h" },
	[1420] = { name = "Tirisfal Glades", min = 1, max = 10, f = "h" },
	[1413] = { name = "The Barrens", min = 10, max = 25, f = "h" },
	[1433] = { name = "Redridge Mountains", min = 15, max = 25, f = "a" },
	[1442] = { name = "Stonetalon Mountains", min = 15, max = 27, f = "c" },
	[1440] = { name = "Ashenvale", min = 18, max = 30, f = "c" },
	[1431] = { name = "Duskwood", min = 18, max = 30, f = "a" },
	[1437] = { name = "Wetlands", min = 20, max = 30, f = "a" },
	[1424] = { name = "Hillsbrad Foothills", min = 20, max = 30, f = "c" },
	[1417] = { name = "Arathi Highlands", min = 30, max = 40, f = "c" },
	[1443] = { name = "Desolace", min = 30, max = 40, f = "c" },
	[1434] = { name = "Stranglethorn Vale", min = 30, max = 45, f = "c" },
	[1418] = { name = "Badlands", min = 35, max = 45, f = "c" },
	[1425] = { name = "The Hinterlands", min = 40, max = 50, f = "c" },
	[1446] = { name = "Tanaris", min = 40, max = 50, f = "c" },
	[1427] = { name = "Searing Gorge", min = 43, max = 50, f = "c" },
	[1449] = { name = "Un'Goro Crater", min = 48, max = 55, f = "c" },
	[1428] = { name = "Burning Steppes", min = 50, max = 58, f = "c" },
	[1422] = { name = "Western Plaguelands", min = 51, max = 58, f = "c" },
	[1423] = { name = "Eastern Plaguelands", min = 53, max = 60, f = "c" },
	[1452] = { name = "Winterspring", min = 53, max = 60, f = "c" },
}

-- the ore to mine per skill range, with rare ores found in the same places
M.BRACKETS = {
	{ ore = "copper", from = 1, to = 65, zones = { 1429, 1426, 1436, 1432, 1439, 1411, 1412, 1420, 1413 } },
	{ ore = "tin", from = 65, to = 125, zones = { 1433, 1437, 1436, 1431, 1442, 1424, 1413, 1440 },
		rare = { { ore = "silver", from = 75 } } },
	{ ore = "iron", from = 125, to = 175, zones = { 1417, 1434, 1443, 1424 },
		rare = { { ore = "gold", from = 155 } } },
	{ ore = "mithril", from = 175, to = 245, zones = { 1425, 1418, 1446, 1427 },
		rare = { { ore = "gold", from = 155 }, { ore = "truesilver", from = 230 } } },
	{ ore = "thorium", from = 245, to = 300, zones = { 1449, 1452, 1428, 1423, 1422 },
		rare = { { ore = "truesilver", from = 230 } } },
}

-- smelting: from = needed skill, upto = about where it stops giving skill (~)
M.SMELT = {
	{ bar = "Copper Bar", from = 1, upto = 70 },
	{ bar = "Tin Bar", from = 65, upto = 75 },
	{ bar = "Bronze Bar", from = 65, upto = 115, tip = true },
	{ bar = "Silver Bar", from = 75, upto = 130, tip = true },
	{ bar = "Iron Bar", from = 125, upto = 160 },
	{ bar = "Gold Bar", from = 155, upto = 180, tip = true },
	{ bar = "Steel Bar", from = 165, upto = 190, tip = true },
	{ bar = "Mithril Bar", from = 175, upto = 230 },
	{ bar = "Truesilver Bar", from = 230, upto = 270 },
	{ bar = "Thorium Bar", from = 250, upto = 290 },
}

-- trainer ranks: the cap they give, and what they need
M.RANKS = {
	{ cap = 75, name = "Apprentice", skill = 0, level = 5 },
	{ cap = 150, name = "Journeyman", skill = 50, level = 10 },
	{ cap = 225, name = "Expert", skill = 125, level = 20 },
	{ cap = 300, name = "Artisan", skill = 200, level = 35 },
}

local SKILL_LINE = { mining = 186, skinning = 393 }
local SPELL = { mining = 2575, skinning = 8613 }
local NAMES = { mining = { "mining", "mijnbouw" }, skinning = { "skinning", "villen" } }

---------------------------------------------------------------------------
-- Safe helpers
---------------------------------------------------------------------------
local function num(v)
	if v == nil or IsSecret(v) or type(v) ~= "number" or v ~= v then return nil end
	return v
end

local function str(v)
	if v == nil or IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
	return v
end

local function try(fn, ...)
	if not fn then return end
	local ok, a, b, c, d, e, f, g, h = pcall(fn, ...)
	if ok then return a, b, c, d, e, f, g, h end
end

local function G() return RoA.Gather end

local function spellName(id)
	if C_Spell and C_Spell.GetSpellName then
		local n = str(try(C_Spell.GetSpellName, id))
		if n then return n end
	end
	if GetSpellInfo then return str((try(GetSpellInfo, id))) end
end

local function nameMatches(which, name)
	name = str(name)
	if not name then return false end
	name = name:lower()
	local sn = spellName(SPELL[which])
	if sn and sn:lower() == name then return true end
	for _, n in ipairs(NAMES[which]) do if n == name then return true end end
	return false
end

---------------------------------------------------------------------------
-- Skill: rank, cap (nil when not learned)
---------------------------------------------------------------------------
function M.ReadSkill(which)
	which = which or "mining"
	-- newer API: GetProfessions / GetProfessionInfo (skill line 186 = Mining)
	if GetProfessions and GetProfessionInfo then
		local list = { try(GetProfessions) }
		for i = 1, 6 do
			local idx = num(list[i])
			if idx then
				local name, _, rank, cap, _, _, line = try(GetProfessionInfo, idx)
				rank, cap, line = num(rank), num(cap), num(line)
				if rank and (line == SKILL_LINE[which] or (not line and nameMatches(which, name))) then
					return rank, cap
				end
			end
		end
	end
	-- classic: the skill lines in the character pane
	if GetNumSkillLines and GetSkillLineInfo then
		local n = num(try(GetNumSkillLines)) or 0
		for i = 1, n do
			local name, header, _, rank, _, _, cap = try(GetSkillLineInfo, i)
			if not header and nameMatches(which, name) then
				return num(rank), num(cap)
			end
		end
	end
end

function M:Skill()
	return (M.ReadSkill("mining"))
end

local function playerLevel()
	return UnitLevel and num(try(UnitLevel, "player")) or 1
end

local function playerFaction()
	local f = UnitFactionGroup and str(try(UnitFactionGroup, "player"))
	return f == "Horde" and "h" or "a"
end

---------------------------------------------------------------------------
-- The guide (pure: easy to test)
---------------------------------------------------------------------------
function M.ZoneName(mapID)
	if C_Map and C_Map.GetMapInfo then
		local info = try(C_Map.GetMapInfo, mapID)
		if type(info) == "table" and str(info.name) then return info.name end
	end
	local z = M.ZONES[mapID]
	return z and z.name or ("#" .. tostring(mapID))
end

-- skill (nil = not learned), level, faction ("a"/"h"), dist(mapID) -> yards or nil
function M.Guide(skill, level, faction, dist)
	level, faction = level or 1, faction or "a"
	local s = skill or 0
	local out = { skill = skill, learned = skill ~= nil }
	if s >= 300 then
		out.done = true
		return out
	end
	local b, nextB
	for i, br in ipairs(M.BRACKETS) do
		if s < br.to then b, nextB = br, M.BRACKETS[i + 1] break end
	end
	b = b or M.BRACKETS[#M.BRACKETS]
	out.ore, out.from, out.to = b.ore, b.from, b.to
	out.nextOre = nextB and nextB.ore
	out.rares = {}
	for _, r in ipairs(b.rare or {}) do
		out.rares[#out.rares + 1] = { ore = r.ore, from = r.from, ready = s >= r.from }
	end
	-- zones on your side, those that fit your level first, then the nearest
	local zones = {}
	for _, id in ipairs(b.zones) do
		local z = M.ZONES[id]
		if z and (z.f == "c" or z.f == faction) then
			zones[#zones + 1] = { mapID = id, name = z.name, min = z.min, max = z.max,
				fits = z.min <= level + 3, dist = dist and dist(id) or nil }
		end
	end
	table.sort(zones, function(p, q)
		if p.fits ~= q.fits then return p.fits end
		if (p.dist ~= nil) ~= (q.dist ~= nil) then return p.dist ~= nil end
		if p.dist and q.dist and p.dist ~= q.dist then return p.dist < q.dist end
		if p.fits then return p.max > q.max end -- among fitting: the higher one (better mobs, more nodes)
		return p.min < q.min
	end)
	out.zones = zones
	-- smelting that still gives skill now
	out.smelt = {}
	for _, sm in ipairs(M.SMELT) do
		if s >= sm.from and s < sm.upto then out.smelt[#out.smelt + 1] = sm end
	end
	return out
end

-- the next trainer rank when you are near your cap: rank, canTrainNow
function M.TrainerHint(rank, cap, level)
	if not (rank and cap) or cap >= 300 or rank < cap - 10 then return end
	for _, r in ipairs(M.RANKS) do
		if r.cap > cap then
			return r, rank >= r.skill and (level or 1) >= r.level
		end
	end
end

-- yards from you to a zone (same continent only)
function M.ZoneDistance(mapID)
	local A = RoA.Arrow
	if not (A and A.PlayerPos and A.WorldPos) then return end
	local pc, pn, pw = A.PlayerPos()
	if not pc then return end
	-- inside the zone: 0
	local here = C_Map and C_Map.GetBestMapForUnit and num(try(C_Map.GetBestMapForUnit, "player"))
	if here == mapID then return 0 end
	local c, n, w = A.WorldPos(mapID, 0.5, 0.5)
	if c ~= pc then return end
	return ((n - pn) ^ 2 + (w - pw) ^ 2) ^ 0.5
end

function M:Current()
	return M.Guide(M:Skill(), playerLevel(), playerFaction(), M.ZoneDistance)
end

---------------------------------------------------------------------------
-- Show me the way: the arrow (and the GPS) to a zone, or a known node in it
---------------------------------------------------------------------------
function M:ShowWay(mapID, ore)
	local guide
	if not mapID then
		guide = self:Current()
		if guide.done then return RoA:Print(L["Mining is at its maximum. Well done!"]) end
		local z = guide.zones and guide.zones[1]
		if not z then return RoA:Print(L["No zone known for this ore."]) end
		mapID, ore = z.mapID, guide.ore
	end
	local x, y = 0.5, 0.5
	local Gm = G()
	if Gm then
		local m, px, py = Gm.PlayerSpot()
		local node = Gm:BestNode(mapID, ore, m == mapID and px or nil, m == mapID and py or nil)
		if node then x, y = node.x, node.y end
	end
	local title = L["Mining: %s in %s"]:format(Gm and Gm.OreName(ore) or tostring(ore), M.ZoneName(mapID))
	local ok = Gm and Gm.PointTo(mapID, x, y, title)
	if ok then RoA:Print(L["The arrow points to %s."]:format(M.ZoneName(mapID))) end
	return ok
end

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------
local function color(c)
	local function b(v) return math.floor(math.max(0, math.min(1, v)) * 255 + 0.5) end
	return ("|cff%02x%02x%02x"):format(b(c[1]), b(c[2]), b(c[3]))
end

local function oreText(key)
	local Gm = G()
	local o = Gm and Gm.ORES[key]
	local name = Gm and Gm.OreName(key) or key
	return o and (color(o.color) .. name .. "|r") or name
end

local function distText(d)
	if not d then return "" end
	if d < 1 then return L["you are here"] end
	return L["%d yd"]:format(math.floor(d / 10 + 0.5) * 10)
end

local function button(parent, label, w, onClick, tip)
	local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
	b:SetSize(w, 20)
	S:Backdrop(b, 1)
	b.text = S:Font(b, 11)
	b.text:SetPoint("CENTER")
	b.text:SetText(label)
	b:SetScript("OnClick", onClick)
	b:SetScript("OnEnter", function(self)
		self:SetBackdropBorderColor(unpack(S.colors.accent))
		if tip then
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(tip, 1, 1, 1, true)
			GameTooltip:Show()
		end
	end)
	b:SetScript("OnLeave", function(self)
		self:SetBackdropBorderColor(0, 0, 0, 1)
		GameTooltip:Hide()
	end)
	return b
end

function M:Build()
	if self.frame then return self.frame end
	local f = CreateFrame("Frame", "RoadsOfAzerothMining", UIParent, "BackdropTemplate")
	f:SetSize(WIDTH, 200)
	f:SetFrameStrata("MEDIUM")
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) if not InCombatLockdown() then self:StartMoving() end end)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local p, _, rp, x, y = self:GetPoint()
		if p then RoA.char.points.mining = { p, "UIParent", rp, math.floor(x + 0.5), math.floor(y + 0.5) } end
	end)
	S:Backdrop(f, 0.92)
	f:Hide()

	f.title = S:Font(f, 13)
	f.title:SetPoint("TOPLEFT", 10, -8)
	f.title:SetTextColor(unpack(S.colors.accent))
	f.title:SetText(L["Mining"])
	f.skill = S:Font(f, 12)
	f.skill:SetPoint("TOPRIGHT", -30, -8)
	local close = CreateFrame("Button", nil, f)
	close:SetSize(22, 22)
	close:SetPoint("TOPRIGHT", -2, -3)
	local x = S:Font(close, 14)
	x:SetPoint("CENTER")
	x:SetText("X")
	close:SetScript("OnClick", function() f:Hide() end)

	local function line(size)
		local fs = S:Font(f, size or 12)
		fs:SetWidth(WIDTH - 20)
		fs:SetJustifyH("LEFT")
		if fs.SetWordWrap then fs:SetWordWrap(true) end
		return fs
	end
	f.next = line(13)     -- the one next step
	f.rare = line(11)
	f.train = line(11)
	f.whereLabel = line(11)
	f.whereLabel:SetText(L["Where (click: the arrow points there):"])
	f.whereLabel:SetTextColor(unpack(S.colors.muted))
	f.rows = {}
	for i = 1, ROWS do
		local r = CreateFrame("Button", nil, f)
		r:SetSize(WIDTH - 20, LINE_H)
		r.name = S:Font(r, 12)
		r.name:SetPoint("LEFT", 4, 0)
		r.info = S:Font(r, 11)
		r.info:SetPoint("RIGHT", -4, 0)
		r.info:SetTextColor(unpack(S.colors.muted))
		local hl = r:CreateTexture(nil, "BACKGROUND")
		hl:SetAllPoints()
		hl:SetColorTexture(0.41, 0.80, 0.94, 0.15)
		hl:Hide()
		r:SetScript("OnEnter", function() hl:Show() end)
		r:SetScript("OnLeave", function() hl:Hide() end)
		r:SetScript("OnClick", function(self) if self.zone then M:ShowWay(self.zone.mapID, self.ore) end end)
		f.rows[i] = r
	end
	f.way = button(f, L["Show me the way"], 120, function() M:ShowWay() end,
		L["The arrow points to the nearest good zone (a node you know there, else the middle of the zone)."])
	f.route = button(f, L["Route: nodes here"], 120, function()
		if RoA.Gather then RoA.Gather:RouteHere(M:Skill()) end
	end, L["Puts the ore nodes you know in this zone in your GPS route, in a short walking order."])
	f.clear = button(f, "x", 24, function() if RoA.Gather then RoA.Gather:ClearRoute() end end, L["Clear the node route"])
	f.smelt = line(11)
	f.skin = line(11)
	f.skin:SetTextColor(unpack(S.colors.muted))

	self.frame = f
	S:RegisterMover(f, "mining", L["Mining"], function(fr)
		fr:SetPoint("RIGHT", UIParent, "RIGHT", -260, 60)
	end)
	f:HookScript("OnShow", function() M:Update() end)
	return f
end

function M:Update()
	local f = self.frame
	if not (f and f:IsShown()) then return end
	local g = self:Current()
	local rank, cap = M.ReadSkill("mining")
	f.skill:SetText(rank and ("%d / %d"):format(rank, cap or 0) or L["not learned"])
	local y = -32
	local function place(fs, text)
		if not text or text == "" then fs:Hide() return end
		fs:SetText(text)
		fs:ClearAllPoints()
		fs:SetPoint("TOPLEFT", 10, y)
		fs:Show()
		y = y - math.max(LINE_H, (fs:GetStringHeight() or LINE_H) + 4)
	end
	-- the one next step
	local nextText
	if g.done then
		nextText = L["Mining is at its maximum. Well done!"]
	elseif not g.learned then
		nextText = L["Learn Mining at a trainer, then mine %s."]:format(oreText(g.ore))
	elseif g.nextOre then
		nextText = L["Mine %s until %d, then %s."]:format(oreText(g.ore), g.to, oreText(g.nextOre))
	else
		nextText = L["Mine %s until %d."]:format(oreText(g.ore), g.to)
	end
	place(f.next, nextText)
	local rares = {}
	for _, r in ipairs(g.rares or {}) do
		rares[#rares + 1] = r.ready and oreText(r.ore) or (oreText(r.ore) .. " " .. L["(from %d)"]:format(r.from))
	end
	place(f.rare, #rares > 0 and L["Rare here too: %s"]:format(table.concat(rares, ", ")) or nil)
	local tr, canNow = M.TrainerHint(rank, cap, playerLevel())
	local h = S.colors.hint
	place(f.train, tr and (color(h) .. L["Near your cap: train %s Mining (skill %d, level %d)."]:format(L[tr.name], tr.skill, tr.level)
		.. (canNow and "" or (" " .. L["Not yet."])) .. "|r") or nil)
	-- zones
	local zones = g.zones or {}
	if #zones > 0 then
		place(f.whereLabel, f.whereLabel:GetText())
	else
		f.whereLabel:Hide()
	end
	for i, r in ipairs(f.rows) do
		local z = zones[i]
		if z then
			r.zone, r.ore = z, g.ore
			r.name:SetText(M.ZoneName(z.mapID))
			local warn = S.colors.warn
			r.name:SetTextColor(unpack(z.fits and S.colors.text or warn))
			local lv = ("%d-%d"):format(z.min, z.max)
			r.info:SetText(z.dist and (lv .. "  " .. distText(z.dist)) or lv)
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", 10, y)
			r:Show()
			y = y - LINE_H
		else
			r.zone = nil
			r:Hide()
		end
	end
	y = y - 6
	f.way:ClearAllPoints()
	f.way:SetPoint("TOPLEFT", 10, y)
	f.way:SetShown(not g.done)
	f.route:ClearAllPoints()
	f.route:SetPoint("LEFT", f.way, "RIGHT", 6, 0)
	f.clear:ClearAllPoints()
	f.clear:SetPoint("LEFT", f.route, "RIGHT", 6, 0)
	y = y - 28
	local sm = {}
	for _, s in ipairs(g.smelt or {}) do
		sm[#sm + 1] = (s.tip and color(S.colors.hint) or "") .. L[s.bar] .. (s.tip and "|r" or "") .. (" (~%d)"):format(s.upto)
	end
	place(f.smelt, #sm > 0 and L["Smelting gives skill: %s"]:format(table.concat(sm, ", ")) or nil)
	-- skinning
	local srank, scap = M.ReadSkill("skinning")
	local Gm = G()
	local zones2 = Gm and Gm:SkinZones(1) or {}
	local skinText
	if srank then
		skinText = L["Skinning %d / %d"]:format(srank, scap or 0)
		if zones2[1] then skinText = skinText .. " · " .. L["most in %s (%d)"]:format(M.ZoneName(zones2[1].mapID), zones2[1].count) end
	end
	place(f.skin, skinText)
	f:SetHeight(-y + 6)
end

function M:Toggle()
	local f = self:Build()
	if f:IsShown() then f:Hide() else f:Show() M:Update() end
end

function M:OnEnable()
	for _, e in ipairs({ "SKILL_LINES_CHANGED", "CHAT_MSG_SKILL", "PLAYER_LEVEL_UP", "ZONE_CHANGED_NEW_AREA" }) do
		RoA:On(e, function() pcall(M.Update, M) end)
	end
	if C_Timer and C_Timer.NewTicker then
		C_Timer.NewTicker(2, function() pcall(M.Update, M) end) -- distances (only while shown)
	end
end

-- /roa mining [way|route|clear]
function M:Slash(arg)
	arg = arg or ""
	if arg == "way" then return self:ShowWay() end
	if arg == "route" then return RoA.Gather and RoA.Gather:RouteHere(self:Skill()) end
	if arg == "clear" then return RoA.Gather and RoA.Gather:ClearRoute() end
	self:Toggle()
end

---------------------------------------------------------------------------
-- Dutch
---------------------------------------------------------------------------
RoA.AddTranslations({
	["Mining"] = "Mijnbouw",
	["not learned"] = "niet geleerd",
	["Mining is at its maximum. Well done!"] = "Mijnbouw staat op het maximum. Goed gedaan!",
	["No zone known for this ore."] = "Geen zone bekend voor dit erts.",
	["Mining: %s in %s"] = "Mijnbouw: %s in %s",
	["The arrow points to %s."] = "De pijl wijst naar %s.",
	["you are here"] = "je bent hier",
	["Where (click: the arrow points there):"] = "Waar (klik: de pijl wijst erheen):",
	["Show me the way"] = "Wijs me de weg",
	["The arrow points to the nearest good zone (a node you know there, else the middle of the zone)."] = "De pijl wijst naar de dichtstbijzijnde goede zone (een ertsplek die je daar kent, anders het midden van de zone).",
	["Route: nodes here"] = "Route: erts hier",
	["Puts the ore nodes you know in this zone in your GPS route, in a short walking order."] = "Zet de ertsplekken die je in deze zone kent in je GPS-route, in een korte looproute.",
	["Clear the node route"] = "De ertsroute wissen",
	["Learn Mining at a trainer, then mine %s."] = "Leer Mijnbouw bij een trainer en hak dan %s.",
	["Mine %s until %d, then %s."] = "Hak %s tot %d, dan %s.",
	["Mine %s until %d."] = "Hak %s tot %d.",
	["(from %d)"] = "(vanaf %d)",
	["Rare here too: %s"] = "Hier ook zeldzaam: %s",
	["Near your cap: train %s Mining (skill %d, level %d)."] = "Bijna aan je maximum: train %s Mijnbouw (vaardigheid %d, level %d).",
	["Not yet."] = "Nog niet.",
	["Apprentice"] = "Apprentice",
	["Journeyman"] = "Journeyman",
	["Expert"] = "Expert",
	["Artisan"] = "Artisan",
	["Smelting gives skill: %s"] = "Smelten geeft vaardigheid: %s",
	["Copper Bar"] = "Koperstaaf",
	["Tin Bar"] = "Tinstaaf",
	["Bronze Bar"] = "Bronsstaaf",
	["Silver Bar"] = "Zilverstaaf",
	["Iron Bar"] = "IJzerstaaf",
	["Gold Bar"] = "Goudstaaf",
	["Steel Bar"] = "Staalstaaf",
	["Mithril Bar"] = "Mithrilstaaf",
	["Truesilver Bar"] = "Echtzilverstaaf",
	["Thorium Bar"] = "Thoriumstaaf",
	["Skinning %d / %d"] = "Villen %d / %d",
	["most in %s (%d)"] = "meest in %s (%d)",
})
