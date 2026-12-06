-- Roads of Azeroth by DinX: where you gathered.
-- Remembers the spot of every ore node you mine (account wide, per map) and in
-- which zones you skin beasts. Shows the ore nodes as small dots on the world
-- map and the minimap, and can make a route through the known nodes of a zone.
-- Read-only: it only listens to your own casts and loot. It never casts, loots,
-- targets or moves anything. A click on a dot points the arrow there, nothing more.
local _, ns = ...
local RoA = ns.RoA
local L = RoA.L
local S = RoA.Style
local IsSecret = RoA.IsSecret

local G = RoA:NewModule("Gather")

G.MERGE_YD = 25        -- casts this close count as one node
G.FALLBACK_YD = 2500   -- map size when the client gives none
G.SAME_VISIT = 45      -- s: more casts on the same node within this time are one visit
G.PENDING = 10         -- s: loot this soon after a cast tells which ore it was
G.MAX_PER_MAP = 400
G.ROUTE_MAX = 15       -- stops in a node route
local MM_TICK = 0.1
local MM_DOT = 8
local MM_MAX = 60
local MAP_DOT = 10
local MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

---------------------------------------------------------------------------
-- Ores (item IDs are the same in every language; names are a fallback)
---------------------------------------------------------------------------
G.ORES = {
	copper = { item = 2770, req = 1, color = { 0.90, 0.55, 0.30 }, name = "Copper" },
	tin = { item = 2771, req = 65, color = { 0.75, 0.80, 0.70 }, name = "Tin" },
	incendicite = { item = 3340, req = 65, color = { 0.95, 0.35, 0.20 }, name = "Incendicite" },
	silver = { item = 2775, req = 75, color = { 0.85, 0.88, 0.95 }, name = "Silver" },
	bloodstone = { item = 4278, req = 75, color = { 0.80, 0.15, 0.20 }, name = "Lesser Bloodstone" },
	iron = { item = 2772, req = 125, color = { 0.65, 0.50, 0.45 }, name = "Iron" },
	indurium = { item = 5833, req = 150, color = { 0.55, 0.65, 0.85 }, name = "Indurium" },
	gold = { item = 2776, req = 155, color = { 1.00, 0.82, 0.20 }, name = "Gold" },
	mithril = { item = 3858, req = 175, color = { 0.40, 0.85, 0.55 }, name = "Mithril" },
	truesilver = { item = 7911, req = 230, color = { 0.55, 0.85, 1.00 }, name = "Truesilver" },
	darkiron = { item = 11370, req = 230, color = { 0.45, 0.30, 0.55 }, name = "Dark Iron" },
	thorium = { item = 10620, req = 245, color = { 0.30, 0.75, 0.70 }, name = "Thorium" },
}
local ORE_BY_ITEM = {}
for key, o in pairs(G.ORES) do ORE_BY_ITEM[o.item] = key end
-- name fragments, longest first ("truesilver" before "silver", "dark iron" before "iron")
local NAME_KEYS = {
	{ "truesilver", "truesilver" }, { "dark iron", "darkiron" }, { "incendicite", "incendicite" },
	{ "bloodstone", "bloodstone" }, { "indurium", "indurium" }, { "thorium", "thorium" },
	{ "mithril", "mithril" }, { "copper", "copper" }, { "silver", "silver" }, { "iron", "iron" },
	{ "gold", "gold" }, { "tin", "tin" },
	-- Dutch client
	{ "echtzilver", "truesilver" }, { "koper", "copper" }, { "zilver", "silver" }, { "ijzer", "iron" },
	{ "goud", "gold" },
}

-- Gathering casts (all ranks); unknown IDs are matched by the spell's name.
local SPELLS = {
	[2575] = "mining", [2576] = "mining", [3564] = "mining", [10248] = "mining",
	[8613] = "skinning", [8617] = "skinning", [8618] = "skinning", [10768] = "skinning",
}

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
	local ok, a, b, c, d = pcall(fn, ...)
	if ok then return a, b, c, d end
end

local function guard(tag, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok and RoA.debug then RoA:Print("Gather " .. tag .. ":", tostring(err)) end
	return ok
end

local function cfg()
	local c = RoA.char
	if not c then return {} end
	if type(c.gather) ~= "table" then c.gather = {} end
	local g = c.gather
	if g.enabled == nil then g.enabled = true end
	if g.mapPins == nil then g.mapPins = true end
	if g.minimap == nil then g.minimap = true end
	return g
end
G.Config = cfg

-- account data: { mining = { [mapID] = { node, ... } }, skin = { [mapID] = zone } }
function G:Data()
	local db = RoA.db
	if not db then return end
	if type(db.gather) ~= "table" then db.gather = {} end
	local d = db.gather
	d.version = 1
	if type(d.mining) ~= "table" then d.mining = {} end
	if type(d.skin) ~= "table" then d.skin = {} end
	return d
end

local function spellName(id)
	if C_Spell and C_Spell.GetSpellName then
		local n = str(try(C_Spell.GetSpellName, id))
		if n then return n end
	end
	if C_Spell and C_Spell.GetSpellInfo then
		local info = try(C_Spell.GetSpellInfo, id)
		if type(info) == "table" and str(info.name) then return info.name end
	end
	if GetSpellInfo then return str((try(GetSpellInfo, id))) end
end

local nameKind
local kindCache = {} -- [spellID] = kind or false (one name lookup per spell)
local function kindOf(spellID)
	spellID = num(spellID)
	if not spellID then return end
	if SPELLS[spellID] then return SPELLS[spellID] end
	local k = kindCache[spellID]
	if k ~= nil then return k or nil end
	if not nameKind then
		nameKind = { Mining = "mining", Skinning = "skinning" }
		local m, s = spellName(2575), spellName(8613)
		if m then nameKind[m] = "mining" end
		if s then nameKind[s] = "skinning" end
	end
	local n = spellName(spellID)
	k = n and nameKind[n] or nil
	kindCache[spellID] = k or false
	return k
end
G.KindOf = kindOf

-- ore key from a node or item name ("Copper Vein", "Ooze Covered Mithril Deposit")
function G.OreFromName(name)
	name = str(name)
	if not name then return end
	name = name:lower()
	for _, k in ipairs(NAME_KEYS) do
		if name:find(k[1], 1, true) then return k[2] end
	end
end

function G.OreFromItem(link)
	local id
	if type(link) == "number" then id = link
	elseif str(link) then id = tonumber(link:match("item:(%d+)")) end
	return id and ORE_BY_ITEM[id]
end

function G.OreName(key)
	local o = G.ORES[key]
	return o and L[o.name] or L["Unknown ore"]
end

---------------------------------------------------------------------------
-- Positions
---------------------------------------------------------------------------
local function playerSpot()
	if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return end
	local m = num(try(C_Map.GetBestMapForUnit, "player"))
	if not m then return end
	local pos = try(C_Map.GetPlayerMapPosition, m, "player")
	if not pos or IsSecret(pos) or not pos.GetXY then return end
	local x, y = try(pos.GetXY, pos)
	x, y = num(x), num(y)
	if not x or not y or (x == 0 and y == 0) or x < 0 or x > 1 or y < 0 or y > 1 then return end
	return m, x, y
end
G.PlayerSpot = playerSpot

local sizeCache = {}
-- map width and height in yards
function G.MapSize(mapID)
	local s = sizeCache[mapID]
	if s then return s[1], s[2] end
	local w, h
	if C_Map and C_Map.GetMapWorldSize then
		w, h = try(C_Map.GetMapWorldSize, mapID)
		w, h = num(w), num(h)
	end
	if not (w and h and w > 0 and h > 0) then
		local A = RoA.Arrow
		local c1, n1, w1, c2, n2, w2
		if A and A.WorldPos then
			c1, n1, w1 = A.WorldPos(mapID, 0, 0)
			c2, n2, w2 = A.WorldPos(mapID, 1, 1)
		end
		if c1 and c1 == c2 and math.abs(w1 - w2) > 1 then
			w, h = math.abs(w1 - w2), math.abs(n1 - n2)
		else
			return G.FALLBACK_YD, G.FALLBACK_YD -- not cached: try again later
		end
	end
	sizeCache[mapID] = { w, h }
	return w, h
end

local function yards(a, b, w, h)
	local dx, dy = (a.x - b.x) * w, (a.y - b.y) * h
	return (dx * dx + dy * dy) ^ 0.5
end

---------------------------------------------------------------------------
-- Nodes: merge close spots into one node with a count
---------------------------------------------------------------------------
-- Adds a visit at x, y to list (nodes of one map). Returns the node and
-- whether it is new. ore may be nil (not known yet: counted as "unknown").
function G.Merge(list, x, y, ore, w, h, radius, now)
	radius = radius or G.MERGE_YD
	local p = { x = x, y = y }
	local best, bestD
	for _, n in ipairs(list) do
		local d = yards(n, p, w, h)
		if d <= radius and (not bestD or d < bestD) then best, bestD = n, d end
	end
	ore = ore or "unknown"
	if best then
		local c = best.c or 1
		-- move the node a little toward the new spot (average, capped so it settles)
		local k = 1 / math.min(c + 1, 10)
		best.x = best.x + (x - best.x) * k
		best.y = best.y + (y - best.y) * k
		best.c = c + 1
		best.o = best.o or {}
		best.o[ore] = (best.o[ore] or 0) + 1
		best.t = now or best.t
		return best, false
	end
	local n = { x = x, y = y, c = 1, o = { [ore] = 1 }, t = now }
	list[#list + 1] = n
	return n, true
end

-- Fold nodes that drifted together; drop the least visited when the map is full.
function G.Compact(list, w, h, radius, max)
	radius = radius or G.MERGE_YD
	local i = 1
	while i <= #list do
		local a = list[i]
		local j = i + 1
		while j <= #list do
			local b = list[j]
			if yards(a, b, w, h) <= radius then
				local ca, cb = a.c or 1, b.c or 1
				a.x = (a.x * ca + b.x * cb) / (ca + cb)
				a.y = (a.y * ca + b.y * cb) / (ca + cb)
				a.c = ca + cb
				a.o = a.o or {}
				for k, v in pairs(b.o or {}) do a.o[k] = (a.o[k] or 0) + v end
				a.t = math.max(a.t or 0, b.t or 0)
				table.remove(list, j)
			else
				j = j + 1
			end
		end
		i = i + 1
	end
	max = max or G.MAX_PER_MAP
	if #list > max then
		table.sort(list, function(p, q)
			if (p.c or 1) ~= (q.c or 1) then return (p.c or 1) > (q.c or 1) end
			return (p.t or 0) > (q.t or 0)
		end)
		for k = #list, max + 1, -1 do list[k] = nil end
	end
	return list
end

-- the ore seen most on a node (known ores before "unknown")
function G.MainOre(node)
	local best, bc
	for k, v in pairs(node.o or {}) do
		local score = v + (k == "unknown" and 0 or 1000)
		if not bc or score > bc then best, bc = k, score end
	end
	return best or "unknown"
end

-- Change one "unknown" visit of a node into ore (when the loot told us).
local function setOre(node, ore)
	if not (node and ore) then return end
	node.o = node.o or {}
	local u = node.o.unknown
	if u and u > 0 then
		node.o.unknown = u > 1 and u - 1 or nil
		node.o[ore] = (node.o[ore] or 0) + 1
	end
end

---------------------------------------------------------------------------
-- Recording (from the player's own casts)
---------------------------------------------------------------------------
local sent         -- { kind, name, at } from UNIT_SPELLCAST_SENT
local pending      -- { node, ore, at } after a mining cast: loot may tell the ore
local lastVisit    -- { node, at }
G.dataVersion = 0

local function changed()
	G.dataVersion = G.dataVersion + 1
	if G.RefreshMap then guard("map", G.RefreshMap) end
end

local function now() return GetTime and GetTime() or 0 end
local function stamp() return time and time() or 0 end

-- the name of the thing under the mouse (the node), from the game tooltip
local function tooltipName()
	if not (GameTooltip and GameTooltip.IsShown and try(GameTooltip.IsShown, GameTooltip)) then return end
	local fs = _G.GameTooltipTextLeft1
	return fs and fs.GetText and str(try(fs.GetText, fs))
end

function G:OnSent(unit, target, _, spellID)
	if IsSecret(unit) or unit ~= "player" then return end
	local kind = kindOf(spellID)
	if not kind then return end
	sent = { kind = kind, name = str(target) or tooltipName(), at = now() }
end

function G:RecordMining(m, x, y, name)
	local d = self:Data()
	if not d then return end
	d.mining[m] = d.mining[m] or {}
	local list = d.mining[m]
	local w, h = G.MapSize(m)
	local ore = G.OreFromName(name)
	-- more casts on the same node (a node gives 2-3) are one visit
	local t = now()
	if lastVisit and t - lastVisit.at < G.SAME_VISIT and lastVisit.map == m
		and yards(lastVisit.node, { x = x, y = y }, w, h) <= G.MERGE_YD then
		lastVisit.at = t
		pending = { node = lastVisit.node, ore = ore or lastVisit.ore, at = t, counted = false }
		return lastVisit.node, false
	end
	local node, new = G.Merge(list, x, y, ore, w, h, G.MERGE_YD, stamp())
	if new and #list > G.MAX_PER_MAP then G.Compact(list, w, h, G.MERGE_YD, G.MAX_PER_MAP) end
	if name and not node.n then node.n = name end
	lastVisit = { node = node, at = t, map = m, ore = ore }
	pending = { node = node, ore = ore, at = t, counted = true }
	changed()
	return node, new
end

function G:RecordSkinning(m, x, y, name)
	local d = self:Data()
	if not d then return end
	local z = d.skin[m]
	if type(z) ~= "table" then
		z = { c = 0, b = {}, g = {} }
		d.skin[m] = z
	end
	z.c = (z.c or 0) + 1
	z.t = stamp()
	z.b = z.b or {}
	z.g = z.g or {}
	if name then z.b[name] = (z.b[name] or 0) + 1 end
	-- coarse heat: a 10 x 10 grid over the zone
	if x and y then
		local cell = ("%d,%d"):format(math.min(9, math.floor(x * 10)), math.min(9, math.floor(y * 10)))
		z.g[cell] = (z.g[cell] or 0) + 1
	end
	return z
end

function G:OnSucceeded(unit, _, spellID)
	if IsSecret(unit) or unit ~= "player" or not cfg().enabled then return end
	local kind = kindOf(spellID)
	if not kind then return end
	local name = sent and sent.kind == kind and now() - sent.at < G.PENDING and sent.name or nil
	sent = nil
	local m, x, y = playerSpot()
	if not m then return end
	if kind == "mining" then
		self:RecordMining(m, x, y, name)
	else
		self:RecordSkinning(m, x, y, name)
	end
end

-- An ore in the loot soon after a mining cast tells which ore the node was.
function G:OnOreLooted(ore)
	if not (ore and pending and now() - pending.at < G.PENDING) then return end
	local node = pending.node
	if not pending.ore and pending.counted then setOre(node, ore) end
	if lastVisit and lastVisit.node == node then lastVisit.ore = ore end
	pending.ore = ore
	if not node.n then node.n = G.OreName(ore) end
	changed()
end

function G:OnLootOpened()
	if not (pending and GetNumLootItems and GetLootSlotLink) then return end
	local n = num(try(GetNumLootItems)) or 0
	for i = 1, n do
		local ore = G.OreFromItem(try(GetLootSlotLink, i))
		if ore then return self:OnOreLooted(ore) end
	end
end

local selfPrefix
function G:OnChatLoot(msg)
	msg = str(msg)
	if not (msg and pending) then return end
	-- only your own loot ("You receive loot: ...")
	if selfPrefix == nil then
		local f = str(LOOT_ITEM_SELF)
		selfPrefix = f and f:match("^(.-)%%s") or false
	end
	if selfPrefix and selfPrefix ~= "" and msg:sub(1, #selfPrefix) ~= selfPrefix then return end
	local ore = G.OreFromItem(msg)
	if ore then self:OnOreLooted(ore) end
end

---------------------------------------------------------------------------
-- Queries
---------------------------------------------------------------------------
function G:Nodes(mapID)
	local d = self:Data()
	return d and mapID and d.mining[mapID] or nil
end

function G:Stats()
	local d = self:Data()
	local nodes, maps, skins = 0, 0, 0
	if d then
		for _, list in pairs(d.mining) do
			maps = maps + 1
			nodes = nodes + #list
		end
		for _, z in pairs(d.skin) do skins = skins + (z.c or 0) end
	end
	return nodes, maps, skins
end

-- zones where you skinned most: array of { mapID, count, beast }
function G:SkinZones(max)
	local d = self:Data()
	local out = {}
	if not d then return out end
	for m, z in pairs(d.skin) do
		local beast, bc
		for b, c in pairs(z.b or {}) do if not bc or c > bc then beast, bc = b, c end end
		out[#out + 1] = { mapID = m, count = z.c or 0, beast = beast }
	end
	table.sort(out, function(a, b) return a.count > b.count end)
	for i = #out, (max or 5) + 1, -1 do out[i] = nil end
	return out
end

-- best known node of an ore on a map, nearest to x, y (or most visited)
function G:BestNode(mapID, ore, x, y)
	local list = self:Nodes(mapID)
	if not list then return end
	local w, h = G.MapSize(mapID)
	local best, score
	for _, n in ipairs(list) do
		if not ore or (n.o and n.o[ore]) then
			local s = x and -yards(n, { x = x, y = y }, w, h) or (n.c or 1)
			if not score or s > score then best, score = n, s end
		end
	end
	return best
end

---------------------------------------------------------------------------
-- A route through the known nodes (nearest neighbour, then 2-opt)
---------------------------------------------------------------------------
-- nodes: array of { x, y }; returns an array of indices in walking order
function G.PlanRoute(nodes, sx, sy, w, h)
	w, h = w or 1, h or 1
	local n = #nodes
	if n == 0 then return {} end
	local function d(a, b) local dx, dy = (a.x - b.x) * w, (a.y - b.y) * h return (dx * dx + dy * dy) ^ 0.5 end
	local start = { x = sx or nodes[1].x, y = sy or nodes[1].y }
	local left, order = {}, {}
	for i = 1, n do left[i] = true end
	local cur = start
	for _ = 1, n do
		local bi, bd
		for i in pairs(left) do
			local dd = d(cur, nodes[i])
			if not bd or dd < bd or (dd == bd and i < bi) then bi, bd = i, dd end
		end
		left[bi] = nil
		order[#order + 1] = bi
		cur = nodes[bi]
	end
	-- 2-opt on the open path from the start
	local function pt(k) return k == 0 and start or nodes[order[k]] end
	local improved, guardN = true, 0
	while improved and guardN < 50 do
		improved, guardN = false, guardN + 1
		for i = 1, n - 1 do
			for j = i + 1, n do
				local a, b, c = pt(i - 1), pt(i), pt(j)
				local e = j < n and pt(j + 1) or nil
				local before = d(a, b) + (e and d(c, e) or 0)
				local after = d(a, c) + (e and d(b, e) or 0)
				if after < before - 0.01 then
					local lo, hi = i, j
					while lo < hi do order[lo], order[hi] = order[hi], order[lo] lo, hi = lo + 1, hi - 1 end
					improved = true
				end
			end
		end
	end
	return order
end

-- Puts the known nodes of the zone you are in (ores you can mine) in the GPS route.
function G:RouteHere(skill)
	local NV = RoA.Nav
	local m, px, py = playerSpot()
	if not (NV and NV.Add and m) then return 0 end
	local list = self:Nodes(m) or {}
	skill = skill or (RoA.Mining and RoA.Mining.Skill and RoA.Mining:Skill()) or 300
	local pick = {}
	for _, n in ipairs(list) do
		local ore = G.MainOre(n)
		local o = G.ORES[ore]
		if not o or o.req <= skill then pick[#pick + 1] = n end
	end
	-- most visited first, then walk them in a short order
	table.sort(pick, function(a, b) return (a.c or 1) > (b.c or 1) end)
	for i = #pick, G.ROUTE_MAX + 1, -1 do pick[i] = nil end
	self:ClearRoute(true)
	if #pick == 0 then
		RoA:Print(L["No known ore nodes in this zone yet. Mine a few and they show up."])
		return 0
	end
	local w, h = G.MapSize(m)
	local order = G.PlanRoute(pick, px, py, w, h)
	local cfgN = RoA.char and RoA.char.nav
	local added = 0
	for _, i in ipairs(order) do
		local n = pick[i]
		local title = L["Ore: %s (%dx)"]:format(G.OreName(G.MainOre(n)), n.c or 1)
		local idx = NV:Add(m, n.x, n.y, title, "custom")
		if not idx then break end
		if cfgN and type(cfgN.queue) == "table" and cfgN.queue[idx] then cfgN.queue[idx].gather = true end
		added = added + 1
	end
	RoA:Print(L["Route through %d ore nodes. The arrow points the way; walking is up to you."]:format(added))
	if NV.IsActive and not NV:IsActive() then
		RoA:Print(L["Turn on the GPS (Navigation) to see the route."])
	end
	return added
end

-- Removes the stops a node route put in the GPS route.
function G:ClearRoute(quiet)
	local q = RoA.char and RoA.char.nav and RoA.char.nav.queue
	if type(q) ~= "table" then return 0 end
	local n = 0
	for i = #q, 1, -1 do
		if type(q[i]) == "table" and q[i].gather then
			table.remove(q, i)
			n = n + 1
		end
	end
	if n > 0 and RoA.Nav and RoA.Nav.RebuildNow then RoA.Nav:RebuildNow() end
	if not quiet then RoA:Print(L["Node route cleared."]) end
	return n
end

-- Points the arrow (or the GPS) at a spot: one click, one target.
function G.PointTo(m, x, y, title)
	local NV = RoA.Nav
	if NV and NV.OwnsArrow and NV:OwnsArrow() and NV.SetOverride and NV:SetOverride(m, x, y, title, "custom") then
		return true
	end
	local A = RoA.Arrow
	if A and A.SetTarget then A:SetTarget(m, x, y, title) return true end
end

---------------------------------------------------------------------------
-- Dots (shared look)
---------------------------------------------------------------------------
local function dot(parent, size)
	local p = CreateFrame("Button", nil, parent)
	p:SetSize(size, size)
	p.ring = p:CreateTexture(nil, "BACKGROUND")
	p.ring:SetSize(size + 2, size + 2)
	p.ring:SetPoint("CENTER")
	p.fill = p:CreateTexture(nil, "ARTWORK")
	p.fill:SetSize(size - 2, size - 2)
	p.fill:SetPoint("CENTER")
	for _, t in ipairs({ p.ring, p.fill }) do
		t:SetColorTexture(1, 1, 1, 1)
		if p.CreateMaskTexture then
			local mask = p:CreateMaskTexture()
			mask:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
			mask:SetAllPoints(t)
			t:AddMaskTexture(mask)
		end
	end
	p.ring:SetVertexColor(0, 0, 0, 0.9)
	return p
end

local function paint(p, node)
	local o = G.ORES[G.MainOre(node)]
	local c = o and o.color or { 0.7, 0.7, 0.7 }
	p.fill:SetVertexColor(c[1], c[2], c[3], 1)
	p:SetAlpha((node.c or 1) > 1 and 1 or 0.75)
end

local function ago(t)
	if not (t and time) then return end
	local s = time() - t
	if s < 3600 then return L["%d min ago"]:format(math.max(1, math.floor(s / 60))) end
	if s < 86400 * 2 then return L["%d h ago"]:format(math.floor(s / 3600)) end
	return L["%d days ago"]:format(math.floor(s / 86400))
end

local function nodeTooltip(owner, node, mapClick)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:AddLine(node.n or G.OreName(G.MainOre(node)), 1, 1, 1)
	local parts = {}
	for k, v in pairs(node.o or {}) do parts[#parts + 1] = ("%s %d"):format(G.OreName(k), v) end
	table.sort(parts)
	local m = S.colors.muted
	GameTooltip:AddLine(L["Mined %d time(s): %s"]:format(node.c or 1, table.concat(parts, ", ")), m[1], m[2], m[3], true)
	local a = ago(node.t)
	if a then GameTooltip:AddLine(L["Last time: %s"]:format(a), m[1], m[2], m[3]) end
	if mapClick then
		GameTooltip:AddLine(L["Click: point the arrow here. Shift-click: forget this node."], 0.4, 0.8, 1, true)
	end
	GameTooltip:Show()
end

---------------------------------------------------------------------------
-- World map
---------------------------------------------------------------------------
local WMF
local mapPins = {}
local shownMap, shownScale, shownW, shownVersion
G.mapPins = mapPins

local function canvas()
	if not WMF then return end
	local c = WMF.GetCanvas and try(WMF.GetCanvas, WMF)
	return c or (WMF.ScrollContainer and WMF.ScrollContainer.Child)
end

local function mapPinClick(self)
	local node, m = self.node, self.mapID
	if not node then return end
	if IsShiftKeyDown and IsShiftKeyDown() then
		local list = G:Nodes(m)
		for i = #(list or {}), 1, -1 do
			if list[i] == node then table.remove(list, i) end
		end
		GameTooltip:Hide()
		changed()
		return
	end
	G.PointTo(m, node.x, node.y, node.n or G.OreName(G.MainOre(node)))
end

local function mapPin(i, c)
	local p = mapPins[i]
	if not p then
		p = dot(c, MAP_DOT)
		p:SetScript("OnEnter", function(self) nodeTooltip(self, self.node, true) end)
		p:SetScript("OnLeave", function() GameTooltip:Hide() end)
		p:SetScript("OnClick", mapPinClick)
		mapPins[i] = p
	end
	if p:GetParent() ~= c then p:SetParent(c) end
	p:SetFrameLevel(math.min(9000, c:GetFrameLevel() + 4990))
	return p
end

function G:HideMapPins()
	for _, p in ipairs(mapPins) do p:Hide() end
end

function G:MapPinsShown()
	local n = 0
	for _, p in ipairs(mapPins) do if p:IsShown() then n = n + 1 end end
	return n
end

function G:DrawMapPins()
	shownMap, shownScale, shownW, shownVersion = nil, nil, nil, G.dataVersion
	self:HideMapPins()
	WMF = WMF or WorldMapFrame
	local g = cfg()
	if not (g.enabled and g.mapPins and WMF and WMF:IsShown()) then return end
	local c = canvas()
	local mapID = WMF.GetMapID and num(try(WMF.GetMapID, WMF))
	if not (c and mapID) then return end
	local w, h = c:GetWidth(), c:GetHeight()
	local scale = c:GetScale()
	shownMap, shownScale, shownW = mapID, scale, w
	local i = 0
	for _, node in ipairs(self:Nodes(mapID) or {}) do
		if node.x >= 0 and node.x <= 1 and node.y >= 0 and node.y <= 1 then
			i = i + 1
			local p = mapPin(i, c)
			p.node, p.mapID = node, mapID
			paint(p, node)
			p:SetScale(1 / math.max(0.01, scale))
			p:ClearAllPoints()
			p:SetPoint("CENTER", c, "TOPLEFT", node.x * w * scale, -node.y * h * scale)
			p:Show()
		end
	end
end

function G.RefreshMap()
	if WMF and WMF:IsShown() then G:DrawMapPins() end
end

-- redraw when the map, its zoom, its size or the data changes (while open)
function G:MapTick()
	WMF = WMF or WorldMapFrame
	if not (WMF and WMF:IsShown()) then
		if shownMap then self:HideMapPins() shownMap = nil end
		return
	end
	local c = canvas()
	local mapID = WMF.GetMapID and num(try(WMF.GetMapID, WMF))
	if mapID ~= shownMap or shownVersion ~= G.dataVersion
		or (c and (c:GetScale() ~= shownScale or c:GetWidth() ~= shownW)) then
		self:DrawMapPins()
	end
end

---------------------------------------------------------------------------
-- Minimap: nodes near you (no edge markers: only what fits on the minimap)
---------------------------------------------------------------------------
local mm
local mmPins = {}
local worldCache = {} -- [node] = { x, y, cont, n, w }
local contCache = {}  -- [mapID] = continent or false

local function nodeWorld(m, node)
	local wc = worldCache[node]
	if wc and wc[1] == node.x and wc[2] == node.y then return wc[3], wc[4], wc[5] end
	local A = RoA.Arrow
	if not (A and A.WorldPos) then return end
	local cont, n, w = A.WorldPos(m, node.x, node.y)
	if not cont then return end
	worldCache[node] = { node.x, node.y, cont, n, w }
	return cont, n, w
end

local function mapCont(m)
	local c = contCache[m]
	if c == nil then
		local A = RoA.Arrow
		c = A and A.WorldPos and A.WorldPos(m, 0.5, 0.5) or false
		contCache[m] = c
	end
	return c or nil
end

local function mmDot(i)
	local p = mmPins[i]
	if not p then
		p = dot(mm, MM_DOT)
		p:EnableMouse(true)
		if p.SetPassThroughButtons and not (InCombatLockdown and InCombatLockdown()) then
			pcall(p.SetPassThroughButtons, p, "LeftButton", "RightButton")
		end
		p:SetScript("OnEnter", function(self) nodeTooltip(self, self.node, false) end)
		p:SetScript("OnLeave", function() GameTooltip:Hide() end)
		mmPins[i] = p
	end
	return p
end

local function mmHide()
	for _, p in ipairs(mmPins) do p:Hide() end
end

local function mmGetCVar(name)
	local fn = C_CVar and C_CVar.GetCVar or GetCVar
	return fn and str(try(fn, name))
end

function G:MinimapUpdate()
	local A = RoA.Arrow
	local pc, pn, pw
	if A and A.PlayerPos then pc, pn, pw = A.PlayerPos() end
	local d = self:Data()
	if not (pc and d and Minimap and mm) then return mmHide() end
	local NV = RoA.Nav
	local radiusYd = NV and NV.MinimapRadius and num(try(NV.MinimapRadius)) or 233
	local square = NV and NV.MinimapSquare and try(NV.MinimapSquare) or false
	local rotate = mmGetCVar("rotateMinimap") == "1"
	local cosF, sinF = 1, 0
	if rotate then
		local f = GetPlayerFacing and num(try(GetPlayerFacing))
		if not f then return mmHide() end
		cosF, sinF = math.cos(f), math.sin(f)
	end
	local radiusPx = (num(Minimap:GetWidth()) or 140) / 2
	local scale = radiusPx / radiusYd
	local limit = radiusPx - MM_DOT / 2 - 1
	local count = 0
	for m, list in pairs(d.mining) do
		if mapCont(m) == pc then
			for _, node in ipairs(list) do
				local cont, n, w = nodeWorld(m, node)
				if cont == pc and math.abs(n - pn) < radiusYd and math.abs(w - pw) < radiusYd then
					local x, y = -(w - pw) * scale, (n - pn) * scale
					if rotate then x, y = x * cosF + y * sinF, -x * sinF + y * cosF end
					local inside
					if square then inside = math.max(math.abs(x), math.abs(y)) <= limit
					else inside = (x * x + y * y) ^ 0.5 <= limit end
					if inside and count < MM_MAX then
						count = count + 1
						local p = mmDot(count)
						p.node = node
						paint(p, node)
						p:ClearAllPoints()
						p:SetPoint("CENTER", mm, "CENTER", x, y)
						p:Show()
					end
				end
			end
		end
	end
	for i = count + 1, #mmPins do mmPins[i]:Hide() end
	return count
end

local mmAcc = 0
local function mmOnUpdate(self, elapsed)
	mmAcc = mmAcc + elapsed
	if mmAcc < MM_TICK then return end
	mmAcc = 0
	if not guard("minimap", G.MinimapUpdate, G) then
		mmHide()
		self:SetScript("OnUpdate", nil)
	end
end

function G:ApplyMinimap()
	if not Minimap then return end
	local g = cfg()
	local want = g.enabled and g.minimap and true or false
	if not mm then
		if not want then return end
		mm = CreateFrame("Frame", nil, Minimap)
		mm:SetAllPoints(Minimap)
		mm:EnableMouse(false)
		mm:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 4)
		G.minimapFrame = mm
	end
	if want then
		mm:Show()
		mm:SetScript("OnUpdate", mmOnUpdate)
	else
		mm:SetScript("OnUpdate", nil)
		mmHide()
		mm:Hide()
	end
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
function G:OnInit()
	cfg()
	local d = self:Data()
	if not d then return end
	-- tidy once per session: fold nodes that drifted together
	for m, list in pairs(d.mining) do
		if type(list) ~= "table" then
			d.mining[m] = nil
		else
			local w, h = G.MapSize(m)
			G.Compact(list, w, h, G.MERGE_YD, G.MAX_PER_MAP)
		end
	end
end

function G:OnEnable()
	cfg()
	RoA:On("UNIT_SPELLCAST_SENT", function(_, ...) guard("sent", G.OnSent, G, ...) end)
	RoA:On("UNIT_SPELLCAST_SUCCEEDED", function(_, ...) guard("cast", G.OnSucceeded, G, ...) end)
	RoA:On("LOOT_OPENED", function() guard("loot", G.OnLootOpened, G) end)
	RoA:On("CHAT_MSG_LOOT", function(_, msg) guard("chatloot", G.OnChatLoot, G, msg) end)
	RoA:Listen("SETTINGS", function(group)
		if group == "gather" then
			guard("settings", function()
				G:ApplyMinimap()
				G:DrawMapPins()
			end)
		end
	end)
	self:ApplyMinimap()
	if C_Timer and C_Timer.NewTicker then
		C_Timer.NewTicker(0.25, function() guard("maptick", G.MapTick, G) end)
	end
end

---------------------------------------------------------------------------
-- Dutch
---------------------------------------------------------------------------
RoA.AddTranslations({
	["Copper"] = "Koper",
	["Tin"] = "Tin",
	["Incendicite"] = "Incendiciet",
	["Silver"] = "Zilver",
	["Lesser Bloodstone"] = "Kleine bloedsteen",
	["Iron"] = "IJzer",
	["Indurium"] = "Indurium",
	["Gold"] = "Goud",
	["Mithril"] = "Mithril",
	["Truesilver"] = "Echtzilver",
	["Dark Iron"] = "Donker ijzer",
	["Thorium"] = "Thorium",
	["Unknown ore"] = "Onbekend erts",
	["No known ore nodes in this zone yet. Mine a few and they show up."] = "Nog geen ertsplekken bekend in deze zone. Hak er een paar en ze verschijnen.",
	["Ore: %s (%dx)"] = "Erts: %s (%dx)",
	["Route through %d ore nodes. The arrow points the way; walking is up to you."] = "Route langs %d ertsplekken. De pijl wijst de weg; lopen doe je zelf.",
	["Turn on the GPS (Navigation) to see the route."] = "Zet de GPS aan (Navigatie) om de route te zien.",
	["Node route cleared."] = "Ertsroute gewist.",
	["%d min ago"] = "%d min geleden",
	["%d h ago"] = "%d u geleden",
	["%d days ago"] = "%d dagen geleden",
	["Mined %d time(s): %s"] = "%d keer gehakt: %s",
	["Last time: %s"] = "Laatste keer: %s",
	["Click: point the arrow here. Shift-click: forget this node."] = "Klik: de pijl wijst hierheen. Shift-klik: deze plek vergeten.",
})
