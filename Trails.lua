-- Roads of Azeroth by DinX: learned paths.
-- WoW gives add-ons no data for hills, walls or water, so the arrow points in a
-- straight line. This learns from where you really walk instead: every few yards
-- your position (the same one the coordinates show) is kept as a point, and
-- points you walked between are linked. The data is account wide, so all your
-- characters learn together and use it. When following walked paths is shorter
-- than going straight over unknown ground, the arrow steers along them.
-- Roads: paths you walk often count shorter (your main roads), paths that run
-- close together count as one road, and a full continent folds quiet side lanes
-- into the busy road next to them. A route search runs in small slices.
-- Read only: it never moves your character and sends nothing anywhere.
local _, ns = ...
local RoA = ns.RoA
local L = RoA.L

local T = RoA:NewModule("Trails")

local STEP = 10          -- yards between recorded points
local SNAP = 7           -- join an existing point this close
local MAX_LINK = 30      -- longer jumps (teleport, flight, loading) break the trail
local OFF_COST = 1.6     -- unknown ground counts this much longer than a walked path
local NEAR = 80          -- look for paths this far from you and from the target
local DIRECT = 40        -- closer than this: just go straight
local LOOKAHEAD = 20     -- steer to a path point at least this far ahead
local MAX_POINTS = 20000 -- per continent; when full, quiet side lanes of busy roads are folded in
local MERGE = 12         -- folding: a once-walked point this close to a busier one joins it
local JOIN = 16          -- paths this close count as one road (both sides of a road, crossings; points lie up to 12 yd apart)
local JOIN_COST = 1.2    -- the step between two such paths
local ROAD_BONUS = 0.3   -- your main roads count up to 30% shorter than a path walked once
local ROAD_VISITS = 6    -- ... from this many walks on
local CELL = 50          -- grid cell size for finding points nearby
local RECORD_EVERY = 0.5 -- seconds
local ROUTE_EVERY = 1    -- seconds between route searches
local KEEP_PATH = 10     -- while you stay on the way found, search again only after this many seconds
local ON_PATH = 25       -- yards from the way found that still count as on it
local NO_PATH_EVERY = 3  -- seconds between searches while no way along paths was found
local MAX_EXPAND = 6000  -- points looked at per search at most
local SLICE = 200        -- points looked at per update (the rest on the next updates)

local IsSecret = RoA.IsSecret
local sqrt, floor, huge = math.sqrt, math.floor, math.huge

local function enabled()
	return RoA.char and RoA.char.nav and RoA.char.nav.trails ~= false
end

local function store()
	RoA.db.trails = type(RoA.db.trails) == "table" and RoA.db.trails or {}
	return RoA.db.trails
end

-- one continent: { p = { [id] = { north, west, visits } }, l = { [id] = { [id2] = true } }, next = n }
local function continent(cont)
	local s = store()
	local key = tostring(cont)
	local c = s[key]
	if type(c) ~= "table" then
		c = { p = {}, l = {}, next = 1 }
		s[key] = c
	end
	return c
end

local function dist(an, aw, bn, bw)
	local dn, dw = an - bn, aw - bw
	return sqrt(dn * dn + dw * dw)
end

---------------------------------------------------------------------------
-- Grid: points by 50-yard cell, built when first needed
---------------------------------------------------------------------------
local grids = {}

local function cellKey(n, w)
	return floor(n / CELL) .. ":" .. floor(w / CELL)
end

local function grid(cont)
	local key = tostring(cont)
	local g = grids[key]
	if g then return g end
	g = {}
	for id, pt in pairs(continent(cont).p) do
		local k = cellKey(pt[1], pt[2])
		g[k] = g[k] or {}
		g[k][#g[k] + 1] = id
	end
	grids[key] = g
	return g
end

local function addToGrid(cont, id, pt)
	local g = grid(cont)
	local k = cellKey(pt[1], pt[2])
	g[k] = g[k] or {}
	g[k][#g[k] + 1] = id
end

-- calls fn(id, pt, d) for every point within r yards
local function around(cont, n, w, r, fn)
	local c = continent(cont)
	local g = grid(cont)
	local n0, n1 = floor((n - r) / CELL), floor((n + r) / CELL)
	local w0, w1 = floor((w - r) / CELL), floor((w + r) / CELL)
	for a = n0, n1 do
		for b = w0, w1 do
			local list = g[a .. ":" .. b]
			if list then
				for i = 1, #list do
					local id = list[i]
					local pt = c.p[id]
					if pt then
						local d = dist(n, w, pt[1], pt[2])
						if d <= r then fn(id, pt, d) end
					end
				end
			end
		end
	end
end

local function nearest(cont, n, w, r)
	local best, bestD
	around(cont, n, w, r, function(id, _, d)
		if not bestD or d < bestD then best, bestD = id, d end
	end)
	return best, bestD
end

---------------------------------------------------------------------------
-- Joins: points of other paths close by (worked out when needed, not saved).
-- Walking both sides of a road or crossing a path leaves two lines of points
-- that never got linked; for the route they are one road.
---------------------------------------------------------------------------
local joins = {} -- [cont key][id] = { [other id] = yards }

local function joinsOf(cont, id, pt)
	local key = tostring(cont)
	local m = joins[key]
	if not m then m = {} joins[key] = m end
	local j = m[id]
	if j then return j end
	j = {}
	local linked = continent(cont).l[id]
	around(cont, pt[1], pt[2], JOIN, function(other, _, d)
		if other ~= id and not (linked and linked[other]) then j[other] = d end
	end)
	m[id] = j
	return j
end

-- a new point: the points near it that already know their joins learn it too
local function addJoins(cont, id, pt)
	local m = joins[tostring(cont)]
	if not m then return end
	around(cont, pt[1], pt[2], JOIN, function(other, _, d)
		if other ~= id and m[other] then m[other][id] = d end
	end)
end

---------------------------------------------------------------------------
-- Room: count the points; when a continent is full, fold quiet side lanes
---------------------------------------------------------------------------
local counts = {} -- [cont key] = points
T.compacted = {} -- [cont key] = true: folded once this session

local function count(cont)
	local key = tostring(cont)
	if not counts[key] then
		local n = 0
		for _ in pairs(continent(cont).p) do n = n + 1 end
		counts[key] = n
	end
	return counts[key]
end

local function link(c, a, b)
	c.l[a] = c.l[a] or {}
	c.l[b] = c.l[b] or {}
	c.l[a][b] = true
	c.l[b][a] = true
end

-- A point walked once with a busier point within MERGE yards is a side lane of
-- that road: it is folded into the busier one (its links move along). Returns
-- how many points were folded.
function T:Compact(cont)
	local c = continent(cont)
	local folded = 0
	local ids = {}
	for id, pt in pairs(c.p) do
		if (pt[3] or 1) <= 1 then ids[#ids + 1] = id end
	end
	for _, id in ipairs(ids) do
		local pt = c.p[id]
		if pt then
			local into, intoD
			around(cont, pt[1], pt[2], MERGE, function(other, o, d)
				if other ~= id and (o[3] or 1) >= 2 and (not intoD or d < intoD) then into, intoD = other, d end
			end)
			if into then
				local target = c.p[into]
				for nb in pairs(c.l[id] or {}) do
					c.l[nb] = c.l[nb] or {}
					c.l[nb][id] = nil
					local b = c.p[nb]
					if nb ~= into and b and dist(b[1], b[2], target[1], target[2]) <= MAX_LINK then link(c, nb, into) end
				end
				c.l[id] = nil
				c.p[id] = nil
				folded = folded + 1
			end
		end
	end
	local key = tostring(cont)
	grids[key], joins[key], counts[key] = nil, nil, nil
	return folded
end

---------------------------------------------------------------------------
-- Recording
---------------------------------------------------------------------------
local prev, prevCont, prevN, prevW

local function breakTrail()
	prev, prevCont, prevN, prevW = nil, nil, nil, nil
end

local function canRecord()
	if not enabled() then return false end
	if IsInInstance and select(1, IsInInstance()) then return false end
	if UnitOnTaxi and UnitOnTaxi("player") then return false end
	if IsFlying and IsFlying() then return false end
	if UnitInVehicle and UnitInVehicle("player") then return false end
	return true
end

local function record()
	if not canRecord() then return breakTrail() end
	local AR = RoA.Arrow
	if not (AR and AR.PlayerPos) then return breakTrail() end
	local cont, n, w = AR.PlayerPos() -- (no "a and f()": that keeps only the first value)
	if not cont then return breakTrail() end
	if cont ~= prevCont then breakTrail() end
	if prevN and dist(n, w, prevN, prevW) < STEP then return end
	local c = continent(cont)
	local id = nearest(cont, n, w, SNAP)
	if id then
		local pt = c.p[id]
		pt[3] = (pt[3] or 1) + 1
	else
		if count(cont) >= MAX_POINTS then
			-- full: fold quiet side lanes once (out of combat), else stop growing
			local key = tostring(cont)
			if InCombatLockdown and InCombatLockdown() then return end
			if T.compacted[key] then return end
			T.compacted[key] = true
			T:Compact(cont)
			return breakTrail() -- the next step starts a fresh line
		end
		id = c.next
		c.next = id + 1
		local pt = { floor(n + 0.5), floor(w + 0.5), 1 }
		c.p[id] = pt
		addToGrid(cont, id, pt)
		addJoins(cont, id, pt)
		counts[tostring(cont)] = count(cont) + 1
	end
	if prev and prev ~= id and prevCont == cont then
		local a = c.p[prev]
		local b = c.p[id]
		if a and b and dist(a[1], a[2], b[1], b[2]) <= MAX_LINK then link(c, prev, id) end
	end
	prev, prevCont, prevN, prevW = id, cont, n, w
end

---------------------------------------------------------------------------
-- Route search (Dijkstra with a small binary heap)
---------------------------------------------------------------------------
local function heapPush(h, id, cost)
	local i = #h + 1
	h[i] = { id, cost }
	while i > 1 do
		local p = floor(i / 2)
		if h[p][2] <= h[i][2] then break end
		h[p], h[i] = h[i], h[p]
		i = p
	end
end

local function heapPop(h)
	local top = h[1]
	if not top then return end
	local last = table.remove(h)
	if #h > 0 then
		h[1] = last
		local i = 1
		while true do
			local l, r, m = i * 2, i * 2 + 1, i
			if h[l] and h[l][2] < h[m][2] then m = l end
			if h[r] and h[r][2] < h[m][2] then m = r end
			if m == i then break end
			h[i], h[m] = h[m], h[i]
			i = m
		end
	end
	return top[1], top[2]
end

-- true inside a coroutine (Lua 5.1: running() is nil on the main thread; 5.2+: a flag)
local function inCoroutine()
	local co, main = coroutine.running()
	return co ~= nil and not main
end

-- A step between two linked points: shorter on your main roads (walked often)
local function roadFactor(a, b)
	local v = math.min(a[3] or 1, b[3] or 1)
	return 1 - ROAD_BONUS * math.min(1, (v - 1) / ROAD_VISITS)
end
T.RoadFactor = roadFactor

-- Best way from (pn, pw) to (tn, tw): a list of point ids, the real length
-- in yards, or nil when going straight is as good.
local function search(cont, pn, pw, tn, tw)
	local straight = dist(pn, pw, tn, tw)
	if straight < DIRECT then return end
	local c = continent(cont)
	local cost, from, real = {}, {}, {}
	local heap = {}
	local any = false
	around(cont, pn, pw, NEAR, function(id, _, d)
		cost[id] = d * OFF_COST
		real[id] = d
		heapPush(heap, id, cost[id])
		any = true
	end)
	if not any then return end
	local goals = {}
	local anyGoal = false
	around(cont, tn, tw, NEAR, function(id, _, d)
		goals[id] = d
		anyGoal = true
	end)
	if not anyGoal then return end

	local limit = straight * OFF_COST
	local best, bestCost, bestReal = nil, limit * 0.95, nil
	local done = {}
	local expanded = 0
	while true do
		local id, k = heapPop(heap)
		if not id or k >= bestCost then break end
		expanded = expanded + 1
		if expanded > MAX_EXPAND then break end -- keep every search short: the best found so far
		if expanded % SLICE == 0 and inCoroutine() then coroutine.yield() end
		if not done[id] then
			done[id] = true
			local g = goals[id]
			if g then
				local total = k + g * OFF_COST
				if total < bestCost then best, bestCost, bestReal = id, total, real[id] + g end
			end
			local a = c.p[id]
			local function try(nb, step, factor)
				local nk = k + step * factor
				if not cost[nb] or nk < cost[nb] then
					cost[nb], from[nb], real[nb] = nk, id, real[id] + step
					heapPush(heap, nb, nk)
				end
			end
			for nb in pairs(c.l[id] or {}) do
				local b = c.p[nb]
				if b and not done[nb] then try(nb, dist(a[1], a[2], b[1], b[2]), roadFactor(a, b)) end
			end
			for nb, d in pairs(joinsOf(cont, id, a)) do
				if c.p[nb] and not done[nb] then try(nb, d, JOIN_COST) end
			end
		end
	end
	if not best then return end
	local path = {}
	local id = best
	while id do
		table.insert(path, 1, id)
		id = from[id]
	end
	return path, bestReal
end

---------------------------------------------------------------------------
-- Steering: where the arrow should point now
---------------------------------------------------------------------------
local cache = { at = 0 }
local job -- the search running in slices, if any

-- Returns the point to steer to (north, west) and the path length in yards,
-- or nil to go straight to the target.
local function onPath(cont, path, pn, pw)
	local c = continent(cont)
	for _, id in ipairs(path) do
		local pt = c.p[id]
		if pt and dist(pn, pw, pt[1], pt[2]) <= ON_PATH then return true end
	end
	return false
end

function T:Steer(cont, pn, pw, tn, tw)
	if not enabled() or not cont then return end
	local now = GetTime()
	local moved = cache.pn and dist(pn, pw, cache.pn, cache.pw) or huge
	local sameTarget = cache.cont == cont and cache.tn == tn and cache.tw == tw
	local age = now - cache.at
	local fresh = sameTarget and ((age < ROUTE_EVERY and moved < 5)
		-- on the way found: keep it a while; no way found: try again now and then
		or (cache.path and age < KEEP_PATH and onPath(cont, cache.path, pn, pw))
		or (not cache.path and age < NO_PATH_EVERY and moved < ON_PATH))
	-- a search runs in small slices over several updates, so the game never stutters;
	-- meanwhile the way found before keeps steering (same target only)
	if not fresh and not (job and job.cont == cont and job.tn == tn and job.tw == tw) then
		job = { co = coroutine.create(search), cont = cont, tn = tn, tw = tw, pn = pn, pw = pw, at = now, first = true }
	end
	if job then
		local ok, path, length
		if job.first then
			job.first = nil
			ok, path, length = coroutine.resume(job.co, cont, job.pn, job.pw, tn, tw)
		else
			ok, path, length = coroutine.resume(job.co)
		end
		if not ok or coroutine.status(job.co) == "dead" then
			if not ok then path, length = nil, nil end
			cache.cont, cache.tn, cache.tw, cache.pn, cache.pw, cache.at = job.cont, job.tn, job.tw, job.pn, job.pw, job.at
			cache.path, cache.length = path, length
			job = nil
		end
	end
	if not (cache.cont == cont and cache.tn == tn and cache.tw == tw) then return end
	local path = cache.path
	if not path then return end
	local c = continent(cont)
	-- the path point closest to you, then the first one far enough ahead
	local k, kd = 1, huge
	for i, id in ipairs(path) do
		local pt = c.p[id]
		if pt then
			local d = dist(pn, pw, pt[1], pt[2])
			if d < kd then k, kd = i, d end
		end
	end
	for i = k, #path do
		local pt = c.p[path[i]]
		if pt and dist(pn, pw, pt[1], pt[2]) >= LOOKAHEAD then
			return pt[1], pt[2], cache.length
		end
	end
	-- end of the path: the target is next
end

-- The learned data of one continent (read only), or nil when there is none.
function T:Data(cont)
	local c = store()[tostring(cont)]
	if type(c) == "table" and type(c.p) == "table" and type(c.l) == "table" then return c end
end

function T:Stats()
	local points, conts = 0, 0
	for _, c in pairs(store()) do
		if type(c) == "table" and type(c.p) == "table" then
			conts = conts + 1
			for _ in pairs(c.p) do points = points + 1 end
		end
	end
	return points, conts
end

function T:Clear()
	RoA.db.trails = {}
	wipe(grids)
	wipe(joins)
	wipe(counts)
	wipe(T.compacted)
	breakTrail()
	cache = { at = 0 }
	job = nil
end

function T:OnEnable()
	store()
	local f = CreateFrame("Frame")
	local wait = 0
	f:SetScript("OnUpdate", function(_, elapsed)
		wait = wait - elapsed
		if wait > 0 then return end
		wait = RECORD_EVERY
		local ok, err = pcall(record)
		if not ok and RoA.debug then RoA:Print("trails: " .. tostring(err)) end
	end)
	RoA:On("PLAYER_ENTERING_WORLD", breakTrail)
end
