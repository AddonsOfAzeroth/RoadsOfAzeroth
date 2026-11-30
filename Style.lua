-- Roads of Azeroth by DinX: shared flat look
local ADDON, ns = ...
local RoA = ns.RoA

local S = {}
RoA.Style = S

S.flat = "Interface\\Buttons\\WHITE8x8"
-- Roboto (Apache License 2.0, see media\LICENSE-Roboto.txt) reads better than the
-- game font at small sizes; "wow" in the settings brings the game font back.
S.ROBOTO = "Interface\\AddOns\\" .. ADDON .. "\\media\\Roboto-Regular.ttf"

-- A font file added while the game runs is only found after a restart; until
-- then (or if it is missing) fall back to the game font so no text disappears.
local probe
local function usable(path)
	probe = probe or UIParent:CreateFontString(nil, "OVERLAY")
	local ok = pcall(probe.SetFont, probe, path, 12, "")
	return ok and probe:GetFont() ~= nil and (probe:GetFont()):lower():find("roboto", 1, true) ~= nil
end
S.font = usable(S.ROBOTO) and S.ROBOTO or STANDARD_TEXT_FONT
S.flags = "" -- "" = clean text with a soft shadow, "OUTLINE" = thick black outline

function S:LoadFont(db)
	self.font = (db and db.font == "wow" or not usable(self.ROBOTO)) and STANDARD_TEXT_FONT or self.ROBOTO
	self.flags = (db and db.fontOutline) and "OUTLINE" or ""
end

-- Font, flags and a soft shadow in one go (flags: nil = the chosen style).
function S:ApplyFont(fs, size, flags)
	fs:SetFont(self.font, size or 12, flags or self.flags)
	fs:SetShadowColor(0, 0, 0, 1)
	fs:SetShadowOffset(1, -1)
end
S.colors = {
	bg = { 0.04, 0.05, 0.08, 0.85 },
	border = { 0, 0, 0, 1 },
	edge = { 0.16, 0.19, 0.25, 1 },
	accent = { 0.41, 0.80, 0.94 },    -- mage blue
	text = { 0.91, 0.93, 0.95 },
	muted = { 0.60, 0.65, 0.71 },
	warn = { 0.95, 0.30, 0.30 },
	hint = { 1.00, 0.82, 0.25 },
	proc = { 0.85, 0.45, 1.00 },
	xp = { 0.58, 0.36, 0.86 },
	rested = { 0.25, 0.55, 0.95 },
}

-- 1px black border plus dark fill, the classic "ElvUI" panel.
function S:Backdrop(frame, alpha)
	if not frame.SetBackdrop then Mixin(frame, BackdropTemplateMixin) end
	frame:SetBackdrop({ bgFile = self.flat, edgeFile = self.flat, edgeSize = 1 })
	local c = self.colors.bg
	frame:SetBackdropColor(c[1], c[2], c[3], alpha or c[4])
	frame:SetBackdropBorderColor(0, 0, 0, 1)
end

function S:Font(parent, size, layer)
	local fs = parent:CreateFontString(nil, layer or "OVERLAY")
	self:ApplyFont(fs, size)
	fs:SetTextColor(unpack(self.colors.text))
	return fs
end

function S:StatusBar(parent, color)
	local bar = CreateFrame("StatusBar", nil, parent)
	bar:SetStatusBarTexture(self.flat)
	if color then bar:SetStatusBarColor(unpack(color)) end
	local bg = bar:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.1, 0.1, 0.12, 0.9)
	bar.bg = bg
	return bar
end

-- Square icon with border, used for reminders and the rotation hint.
function S:Icon(parent, size)
	local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	f:SetSize(size, size)
	self:Backdrop(f, 1)
	local tex = f:CreateTexture(nil, "ARTWORK")
	tex:SetPoint("TOPLEFT", 1, -1)
	tex:SetPoint("BOTTOMRIGHT", -1, 1)
	tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	f.icon = tex
	return f
end

---------------------------------------------------------------------------
-- Movers: any frame can be dragged while the frames are unlocked.
-- Position is saved in RoA.char.points[key]; defaultFn(frame) places it otherwise.
---------------------------------------------------------------------------
S.movers = {}

function S:ApplyPoint(frame, key)
	local m = self.movers[key]
	if InCombatLockdown() and frame:IsProtected() then return end
	frame:ClearAllPoints()
	local pt = RoA.char.points[key]
	if pt then
		frame:SetPoint(pt[1], UIParent, pt[3], pt[4], pt[5])
	elseif m and m.defaultFn then
		m.defaultFn(frame)
	end
end

-- Re-anchor a frame by its top edge (TOPLEFT or TOPRIGHT of the screen,
-- whichever side is nearer), so a change in height grows it downward.
function S:AnchorTop(frame, key)
	local left, right, top = frame:GetLeft(), frame:GetRight(), frame:GetTop()
	if not (left and right and top) then return end
	-- all in the frame's own units (its scale may differ from UIParent's)
	local k = UIParent:GetEffectiveScale() / frame:GetEffectiveScale()
	local w, h = UIParent:GetWidth() * k, UIParent:GetHeight() * k
	local pt
	if (left + right) / 2 > w / 2 then
		pt = { "TOPRIGHT", "UIParent", "TOPRIGHT", math.floor(right - w + 0.5), math.floor(top - h + 0.5) }
	else
		pt = { "TOPLEFT", "UIParent", "TOPLEFT", math.floor(left + 0.5), math.floor(top - h + 0.5) }
	end
	RoA.char.points[key] = pt
	frame:ClearAllPoints()
	frame:SetPoint(pt[1], UIParent, pt[3], pt[4], pt[5])
end

---------------------------------------------------------------------------
-- Resize: a grip in the bottom-right corner (shown with the movers, or always
-- on windows) makes a frame wider or taller so more fits; text keeps its size.
-- The frame decides what a size means. The top-left corner stays put.
-- S:Sizing(frame, key, o) builds the options for the usual case and applies a
-- saved size; o: default = { w, h }, min = { w, h }, max = { w, h },
-- axis = "x" (width only), apply(w, h) (nil, nil = back to default).
---------------------------------------------------------------------------
local function sizes()
	RoA.char.sizes = RoA.char.sizes or {}
	return RoA.char.sizes
end

function S:SavedSize(key)
	local s = sizes()[key]
	if type(s) == "table" then return s[1], s[2] end
end

local function pinTopLeft(frame)
	local left, top = frame:GetLeft(), frame:GetTop()
	if not (left and top) then return end
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
end

local function savePoint(frame, key)
	local left, top = frame:GetLeft(), frame:GetTop()
	if left and top then
		RoA.char.points[key] = { "TOPLEFT", "UIParent", "BOTTOMLEFT", math.floor(left + 0.5), math.floor(top + 0.5) }
	end
end

function S:Sizing(frame, key, o)
	local apply = o.apply or function(w, h)
		frame:SetSize(w or o.default[1], h or o.default[2])
	end
	local w, h = self:SavedSize(key)
	if w and not (InCombatLockdown() and frame:IsProtected()) then apply(w, h) end
	return {
		key = key, axis = o.axis, min = o.min, max = o.max,
		get = function() return frame:GetWidth(), frame:GetHeight() end,
		set = function(nw, nh) sizes()[key] = { nw, nh } apply(nw, nh) end,
		reset = function() sizes()[key] = nil apply(nil, nil) end,
	}
end

local function clamp(v, lo, hi) return math.floor(math.max(lo, math.min(hi, v)) + 0.5) end

-- opts: from S:Sizing, plus parent (the grip's parent) and save(frame)
function S:AddSizeGrip(frame, opts)
	local save = opts.save or function(f) if opts.key then savePoint(f, opts.key) end end
	local grip = CreateFrame("Button", nil, opts.parent or frame)
	grip:SetSize(14, 14)
	grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
	grip:SetFrameLevel((opts.parent or frame):GetFrameLevel() + 20)
	for i = 0, 2 do
		local t = grip:CreateTexture(nil, "OVERLAY")
		t:SetColorTexture(self.colors.muted[1], self.colors.muted[2], self.colors.muted[3], 0.9)
		t:SetSize(2 + i * 4, 1)
		t:SetPoint("BOTTOMRIGHT", -1, 2 + i * 3)
	end
	local function blocked() return InCombatLockdown() and frame:IsProtected() end
	local function done()
		save(frame)
		RoA:Fire("SIZE", opts.key)
	end
	grip:SetScript("OnEnter", function(g)
		GameTooltip:SetOwner(g, "ANCHOR_RIGHT")
		GameTooltip:SetText(RoA.L["Drag: make it bigger so more fits. Double-click: default size."], 1, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	grip:SetScript("OnLeave", function() GameTooltip:Hide() end)
	grip:SetScript("OnMouseDown", function(g)
		if blocked() then return end
		pinTopLeft(frame)
		local x0, y0 = GetCursorPosition()
		local es = frame:GetEffectiveScale()
		local w0, h0 = opts.get()
		local lw, lh = w0, h0
		g:SetScript("OnUpdate", function()
			if blocked() then return end
			local x, y = GetCursorPosition()
			local w = clamp(w0 + (x - x0) / es, opts.min[1], opts.max[1])
			local h = opts.axis == "x" and h0 or clamp(h0 + (y0 - y) / es, opts.min[2], opts.max[2])
			if w ~= lw or h ~= lh then
				lw, lh = w, h
				opts.set(w, h)
			end
		end)
	end)
	grip:SetScript("OnMouseUp", function(g)
		if not g:GetScript("OnUpdate") then return end
		g:SetScript("OnUpdate", nil)
		done()
	end)
	grip:SetScript("OnDoubleClick", function()
		if blocked() or not opts.reset then return end
		pinTopLeft(frame)
		opts.reset()
		done()
	end)
	return grip
end

-- sizing (optional): from S:Sizing; the frame then gets a resize grip with its mover
function S:RegisterMover(frame, key, label, defaultFn, anchorTop, sizing)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	local o = CreateFrame("Frame", nil, frame, "BackdropTemplate")
	o:SetAllPoints()
	o:SetFrameStrata("DIALOG")
	o:EnableMouse(true)
	o:RegisterForDrag("LeftButton")
	o:SetBackdrop({ bgFile = self.flat, edgeFile = self.flat, edgeSize = 1 })
	o:SetBackdropColor(0.41, 0.80, 0.94, 0.25)
	o:SetBackdropBorderColor(0.41, 0.80, 0.94, 1)
	local t = self:Font(o, 11)
	t:SetPoint("CENTER")
	t:SetText(label)
	o:SetScript("OnDragStart", function()
		if InCombatLockdown() then return end
		frame:StartMoving()
	end)
	o:SetScript("OnDragStop", function()
		frame:StopMovingOrSizing()
		if anchorTop then
			S:AnchorTop(frame, key)
			return
		end
		local p, _, rp, x, y = frame:GetPoint()
		RoA.char.points[key] = { p, "UIParent", rp, math.floor(x + 0.5), math.floor(y + 0.5) }
	end)
	o:Hide()
	self.movers[key] = { frame = frame, overlay = o, anchorTop = anchorTop, defaultFn = defaultFn }
	if sizing then
		sizing.parent = o
		sizing.save = function(f) if anchorTop then S:AnchorTop(f, key) else savePoint(f, key) end end
		self:AddSizeGrip(frame, sizing)
	end
	self:Scaled(frame) -- the UI scale, before the saved point is applied
	self:ApplyPoint(frame, key)
end

function S:UpdateMovers()
	local show = not RoA:FramesLocked() and not InCombatLockdown()
	for _, m in pairs(self.movers) do m.overlay:SetShown(show) end
end

function S:ResetMovers()
	for key, m in pairs(self.movers) do
		RoA.char.points[key] = nil
		self:ApplyPoint(m.frame, key)
	end
end

RoA:Listen("SETTINGS", function(group) if group == "bars" then S:UpdateMovers() end end)
RoA:On("PLAYER_REGEN_DISABLED", function() for _, m in pairs(S.movers) do m.overlay:Hide() end end)
RoA:On("PLAYER_REGEN_ENABLED", function() S:UpdateMovers() end)

local function kill(region)
	if region then
		region:SetAlpha(0)
		if region.Hide then region:Hide() end
	end
end

-- Flatten a LibActionButton / ActionButtonTemplate button.
function S:SkinButton(btn)
	if btn.__ckSkinned then return end
	btn.__ckSkinned = true

	local icon = btn.icon or btn.Icon
	if btn.IconMask and icon then
		icon:RemoveMaskTexture(btn.IconMask)
		btn.IconMask:Hide()
	end
	kill(btn:GetNormalTexture())
	hooksecurefunc(btn, "SetNormalTexture", function(b)
		local nt = b:GetNormalTexture()
		if nt then nt:SetAlpha(0) end
	end)
	if btn.SetNormalAtlas then
		hooksecurefunc(btn, "SetNormalAtlas", function(b)
			local nt = b:GetNormalTexture()
			if nt then nt:SetAlpha(0) end
		end)
	end
	kill(btn.NormalTexture)
	kill(btn.SlotArt)
	kill(btn.SlotBackground)
	kill(btn.Border)
	kill(btn.FloatingBG)
	if btn.RightDivider then kill(btn.RightDivider) end
	if btn.BottomDivider then kill(btn.BottomDivider) end

	if icon then
		icon:ClearAllPoints()
		icon:SetPoint("TOPLEFT", 1, -1)
		icon:SetPoint("BOTTOMRIGHT", -1, 1)
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end

	local bg = btn:CreateTexture(nil, "BACKGROUND", nil, -8)
	bg:SetAllPoints()
	bg:SetColorTexture(0, 0, 0, 1)
	local inner = btn:CreateTexture(nil, "BACKGROUND", nil, -7)
	inner:SetPoint("TOPLEFT", 1, -1)
	inner:SetPoint("BOTTOMRIGHT", -1, 1)
	inner:SetColorTexture(0.10, 0.12, 0.17, 1)

	if btn.cooldown then
		btn.cooldown:ClearAllPoints()
		btn.cooldown:SetPoint("TOPLEFT", 1, -1)
		btn.cooldown:SetPoint("BOTTOMRIGHT", -1, 1)
		btn.cooldown:SetSwipeColor(0, 0, 0, 0.75)
	end

	local hl = btn:GetHighlightTexture()
	if hl then
		hl:SetColorTexture(1, 1, 1, 0.15)
		hl:SetPoint("TOPLEFT", 1, -1)
		hl:SetPoint("BOTTOMRIGHT", -1, 1)
	end
	local pushed = btn:GetPushedTexture()
	if pushed then
		pushed:SetColorTexture(0.9, 0.8, 0.1, 0.3)
		pushed:SetPoint("TOPLEFT", 1, -1)
		pushed:SetPoint("BOTTOMRIGHT", -1, 1)
	end
	if btn.GetCheckedTexture and btn:GetCheckedTexture() then
		local ch = btn:GetCheckedTexture()
		ch:SetColorTexture(0.41, 0.80, 0.94, 0.25)
		ch:SetPoint("TOPLEFT", 1, -1)
		ch:SetPoint("BOTTOMRIGHT", -1, 1)
	end
end

---------------------------------------------------------------------------
-- UI scale: one value for every window and bar of the Addons of Azeroth,
-- like ElvUI's UI scale. Casters of Azeroth owns it (its db.uiScale); without
-- Casters our own db.uiScale counts. A frame stays at its spot on the screen
-- when the scale changes; protected frames change only out of combat.
-- S:Scaled(frame, base, save): base = the frame's own scale (number or
-- function, the UI scale multiplies it), save(frame) = store the new spot
-- after a change, for frames with a saved point of their own.
---------------------------------------------------------------------------
S.SCALE_MIN, S.SCALE_MAX = 0.6, 1.5
S.scaled = setmetatable({}, { __mode = "k" })
S.scaleSave = setmetatable({}, { __mode = "k" })

local function casters()
	local c = _G.CastersOfAzeroth
	if type(c) == "table" and type(c.db) == "table" then return c end
end

local function validScale(v)
	if type(v) ~= "number" or v ~= v then return nil end
	if v < S.SCALE_MIN then return S.SCALE_MIN end
	if v > S.SCALE_MAX then return S.SCALE_MAX end
	return v
end

-- true when Casters of Azeroth holds the value (its General page has the control)
function S:ScaleFromCasters()
	local c = casters()
	return c ~= nil and c ~= RoA
end

function S:UIScale()
	local c = casters()
	local db = c and c.db or RoA.db
	return validScale(db and db.uiScale) or 1
end

-- choices for a settings page: 60% to 150%, plus the current value if it is in between
function S:ScaleChoices(current)
	local list, found = {}, false
	for i = 6, 15 do
		local v = i / 10
		if current and math.abs(current - v) < 0.001 then found, v = true, current end
		list[#list + 1] = v
	end
	if current and not found then list[#list + 1] = current table.sort(list) end
	for i, v in ipairs(list) do list[i] = { v, ("%d%%"):format(math.floor(v * 100 + 0.5)) } end
	return list
end

local secret = issecretvalue or function() return false end

local function blocked(frame)
	return InCombatLockdown() and frame:IsProtected()
end

-- only a frame hung on the screen by one point can be put back at its spot
local function onScreen(frame)
	if frame:GetNumPoints() ~= 1 then return false end
	local _, rel = frame:GetPoint(1)
	return rel == nil or rel == UIParent
end

local function wanted(frame)
	local base = S.scaled[frame]
	if type(base) == "function" then base = base() end
	if type(base) ~= "number" or secret(base) then base = 1 end
	return base * S:UIScale()
end

local function round(v) return math.floor(v * 10 + 0.5) / 10 end

local function applyScale(frame, keep)
	local want = wanted(frame)
	local cur = frame:GetScale()
	if not secret(cur) and math.abs(cur - want) < 0.0001 then return end
	local x, y
	if keep and onScreen(frame) then
		local left, top = frame:GetLeft(), frame:GetTop()
		if left and top and not secret(left) and not secret(top) then
			local es = frame:GetEffectiveScale()
			x, y = left * es, top * es -- screen pixels
		end
	end
	frame:SetScale(want)
	if not x then return end
	local es = frame:GetEffectiveScale()
	x, y = round(x / es), round(y / es)
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
	-- a dragged frame keeps its spot after a reload too
	for key, m in pairs(S.movers) do
		if m.frame == frame and RoA.char.points[key] then
			if m.anchorTop then
				S:AnchorTop(frame, key)
			else
				RoA.char.points[key] = { "TOPLEFT", "UIParent", "BOTTOMLEFT", x, y }
			end
		end
	end
	local save = S.scaleSave[frame]
	if save then pcall(save, frame) end
end

local waiting
local function later(fn)
	if RoA.OutOfCombat then
		RoA:OutOfCombat("aoa-uiscale", fn)
	else
		waiting = fn
	end
end
RoA:On("PLAYER_REGEN_ENABLED", function()
	local fn = waiting
	waiting = nil
	if fn then fn() end
end)

-- keep: true when the scale changed now (frames stay put), false on load
function S:ApplyScale(keep)
	if self:ScaleFromCasters() and type(RoA.db) == "table" then
		RoA.db.uiScale = self:UIScale() -- remembered for when Casters is off
	end
	local wait = false
	for frame in pairs(self.scaled) do
		if blocked(frame) then wait = true else applyScale(frame, keep) end
	end
	if wait then later(function() S:ApplyScale(keep) end) end
end

function S:Scaled(frame, base, save)
	if type(frame) ~= "table" or not frame.SetScale then return frame end
	self.scaled[frame] = base or self.scaled[frame] or true
	if save then self.scaleSave[frame] = save end
	if blocked(frame) then
		later(function() S:ApplyScale(false) end)
	else
		applyScale(frame, false)
	end
	return frame
end

-- a frame's point the way saved settings keep it: { point, "UIParent", relPoint, x, y }
function S:PointOf(frame)
	local p, _, rp, x, y = frame:GetPoint(1)
	if p then return { p, "UIParent", rp, x, y } end
end

-- leave a frame at its own scale (e.g. one that holds Blizzard's frames)
function S:Unscaled(frame)
	if type(frame) ~= "table" then return end
	self.scaled[frame] = nil
	self.scaleSave[frame] = nil
	if frame.SetScale and not blocked(frame) then frame:SetScale(1) end
end

local function onScaleSetting(group)
	if group == "scale" then S:ApplyScale(true) end
end
RoA:Listen("SETTINGS", onScaleSetting)
RoA:On("PLAYER_LOGIN", function()
	local c = casters()
	if c and c ~= RoA and c.Listen then c:Listen("SETTINGS", onScaleSetting) end
	S:ApplyScale(false)
end)
