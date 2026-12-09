-- SPDX-License-Identifier: MIT
-- More of the stand-in client for MinimapBundle: where frames are on screen
-- (anchors resolved to rectangles), the mouse and its buttons, the minimap and
-- the game's own frames round it (the protected ones refuse to be moved, as in
-- the game), other addons' minimap buttons (made by hand, or by a stand-in
-- LibDBIcon that behaves as the real library does), and the newer templates of
-- the settings window. Loaded after mock_base.lua.

-- type() of a secret value is the type of what it hides.
local baseType = type
function type(value)
	if M.IsSecret(value) then
		return baseType(value.secretValue)
	end
	return baseType(value)
end

-- ---------------------------------------------------------------------------
-- Widgets: extra methods
-- ---------------------------------------------------------------------------

local function ClassOf(obj)
	return getmetatable(obj)
end

local sampleTexture = UIParent:CreateTexture()
local sampleFont = UIParent:CreateFontString()
local Texture = ClassOf(sampleTexture)
local FontString = ClassOf(sampleFont)
local MaskTexture = ClassOf(UIParent:CreateMaskTexture())
local frameClasses = {}
local framesBefore = #M.frames
for _, kind in ipairs({ "Frame", "Button", "CheckButton", "Slider", "GameTooltip" }) do
	local f = CreateFrame(kind)
	f:Hide()
	frameClasses[#frameClasses + 1] = ClassOf(f)
end
local Frame = ClassOf(CreateFrame("Frame"))
local Button = ClassOf(CreateFrame("Button"))
local CheckButton = ClassOf(CreateFrame("CheckButton"))
for i = #M.frames, framesBefore + 1, -1 do -- the samples above are not part of the world
	table.remove(M.frames, i)
end

function Texture:SetVertexColor(r, g, b, a) self.vertexColor = { r, g, b, a or 1 } end
function FontString:SetTextColor(r, g, b, a) self.textColor = { r, g, b, a } end
function FontString:GetTextColor() local c = self.textColor or { 1, 1, 1, 1 }; return c[1], c[2], c[3], c[4] end
function FontString:SetShown(shown) self.shown = shown and true or false end
function Button:SetNormalAtlas(a) self.normalAtlas = a end
function Button:SetPushedAtlas(a) self.pushedAtlas = a end
function Button:SetFontObject(f) self.font = f end
function CheckButton:SetCheckedTexture(t) self.checkedTexture = t end
CheckButton.SetNormalAtlas, CheckButton.SetPushedAtlas = Button.SetNormalAtlas, Button.SetPushedAtlas
function CheckButton:SetEnabled(v) self.enabled = v and true or false end
function CheckButton:IsEnabled() return self.enabled ~= false end

for _, class in ipairs(frameClasses) do
	-- The game's frames answer whether addons may move them; addons' own never are.
	class.IsProtected = function(self) return self.protected == true, self.protected == true end
	class.IsForbidden = function(self)
		if self.secretForbidden then return M.Secret(false) end
		return self.forbidden == true
	end
	class.GetChildren = function(self)
		local children = {}
		for _, f in ipairs(M.frames) do
			if f.parent == self then children[#children + 1] = f end
		end
		return unpack(children)
	end
	-- Strata and level: a library may pin them (SetFixedFrameStrata); then changes are ignored, as in the game.
	class.SetFixedFrameStrata = function(self, v) self.fixedStrata = v and true or false end
	class.SetFixedFrameLevel = function(self, v) self.fixedLevel = v and true or false end
	class.SetFrameStrata = function(self, s)
		assert(rawtype(s) == "string", "SetFrameStrata: a string")
		if not self.fixedStrata then self.strata = s end
	end
	class.SetFrameLevel = function(self, l)
		assert(rawtype(l) == "number", "SetFrameLevel: a number")
		if not self.fixedLevel then self.level = l end
	end
	class.SetParent = function(self, parent)
		local p = parent
		while p do
			assert(p ~= self, "SetParent: a frame cannot be its own ancestor")
			p = p.parent
		end
		self.parent = parent
	end
	class.CreateAnimationGroup = function(self)
		local group = { playing = false }
		function group:Play() self.playing = true end
		function group:Stop() self.playing = false end
		function group:IsPlaying() return self.playing end
		function group:SetToFinalAlpha() end
		function group:CreateAnimation() return { SetFromAlpha = function() end, SetToAlpha = function() end, SetDuration = function() end, SetStartDelay = function() end } end
		return group
	end
end

-- ---------------------------------------------------------------------------
-- Where things are: anchors resolved to rectangles (left, bottom, width, height
-- in UIParent's units; every scale here is 1)
-- ---------------------------------------------------------------------------

local FRACTION = {
	TOPLEFT = { 0, 1 }, TOP = { 0.5, 1 }, TOPRIGHT = { 1, 1 },
	LEFT = { 0, 0.5 }, CENTER = { 0.5, 0.5 }, RIGHT = { 1, 0.5 },
	BOTTOMLEFT = { 0, 0 }, BOTTOM = { 0.5, 0 }, BOTTOMRIGHT = { 1, 0 },
}

function M.Rect(f, depth)
	depth = (depth or 0) + 1
	assert(depth < 60, "Rect: anchors go round in a circle")
	if f == UIParent or f == WorldFrame then
		return 0, 0, M.screenW, M.screenH
	end
	if f.cx then
		local w, h = f.width or 0, f.height or 0
		return f.cx - w / 2, f.cy - h / 2, w, h
	end
	local points = f.points
	if not points or #points == 0 then
		return nil
	end
	local xs, ys = {}, {} -- fraction -> position, from each anchor
	for _, p in ipairs(points) do
		local rl, rb, rw, rh = M.Rect(p[2] or f.parent, depth)
		if not rl then return nil end
		local to, from = FRACTION[p[3]], FRACTION[p[1]]
		assert(to and from, "Rect: unknown point")
		xs[from[1]] = rl + rw * to[1] + p[4]
		ys[from[2]] = rb + rh * to[2] + p[5]
	end
	local w, h = f.width or 0, f.height or 0
	local left, bottom
	if xs[0] and xs[1] then
		left, w = xs[0], xs[1] - xs[0]
	elseif xs[0] then
		left = xs[0]
	elseif xs[1] then
		left = xs[1] - w
	else
		left = xs[0.5] - w / 2
	end
	if ys[0] and ys[1] then
		bottom, h = ys[0], ys[1] - ys[0]
	elseif ys[0] then
		bottom = ys[0]
	elseif ys[1] then
		bottom = ys[1] - h
	else
		bottom = ys[0.5] - h / 2
	end
	-- A frame kept on the screen (SetClampedToScreen) is pushed back onto it, as
	-- the game does, wherever its anchors would put it.
	if f.clamped and not M.noClamp then
		left = math.max(0, math.min(left, M.screenW - w))
		bottom = math.max(0, math.min(bottom, M.screenH - h))
	end
	return left, bottom, w, h
end

-- Where a frame's anchors put it, before the game pushes it back onto the screen.
function M.UnclampedRect(f)
	M.noClamp = true
	local l, b, w, h = M.Rect(f)
	M.noClamp = false
	return l, b, w, h
end

local function Center(self)
	local l, b, w, h = M.Rect(self)
	if not l then return nil end
	return l + w / 2, b + h / 2
end
local function Left(self) local l = M.Rect(self); return l end
local function Bottom(self) local _, b = M.Rect(self); return b end
local function Top(self) local _, b, _, h = M.Rect(self); return b and b + h end
local function Right(self) local l, _, w = M.Rect(self); return l and l + w end

-- The mouse: over a rectangle, widened by the offsets (top, bottom, left, right).
local function IsMouseOver(self, top, bottom, left, right)
	if M.mouseOver ~= nil then -- a test that says outright what the mouse is over
		local f = M.mouseOver
		while f do
			if f == self then return true end
			f = f.parent
		end
		return false
	end
	local l, b, w, h = M.Rect(self)
	if not l then return false end
	local x, y = M.cursorX / M.uiScale, M.cursorY / M.uiScale
	return x >= l + (left or 0) and x <= l + w + (right or 0) and y >= b + (bottom or 0) and y <= b + h + (top or 0)
end

for _, class in ipairs({ Texture, FontString, MaskTexture }) do
	class.GetCenter, class.GetLeft, class.GetBottom, class.GetTop, class.GetRight = Center, Left, Bottom, Top, Right
	class.IsMouseOver = IsMouseOver
end
for _, class in ipairs(frameClasses) do
	class.GetCenter, class.GetLeft, class.GetBottom, class.GetTop, class.GetRight = Center, Left, Bottom, Top, Right
	class.IsMouseOver = IsMouseOver
end

-- Which frame the mouse would reach at a spot on the screen: of the shown frames
-- that take the mouse there, the one on top (highest strata, then level, then
-- the one made last), as the game decides it. Buttons take the mouse unless told
-- not to; other frames only when told to (EnableMouse).
local STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
local function StrataOf(f)
	while f do
		local s = rawget(f, "strata")
		if s then return s end
		f = rawget(f, "parent")
	end
	return "MEDIUM"
end
function M.MouseTarget(x, y)
	local best, bestStrata, bestLevel = nil, 0, -1
	for _, f in ipairs(M.frames) do
		if f ~= UIParent and f ~= WorldFrame then
			local mouse = rawget(f, "mouse")
			local class = getmetatable(f)
			if mouse == nil then
				mouse = class == Button or class == CheckButton
			end
			if mouse and f:IsVisible() then
				local l, b, w, h = M.Rect(f)
				if l and x >= l and x <= l + w and y >= b and y <= b + h then
					local strata, level = STRATA[StrataOf(f)] or 3, rawget(f, "level") or 0
					if strata > bestStrata or (strata == bestStrata and level >= bestLevel) then
						best, bestStrata, bestLevel = f, strata, level
					end
				end
			end
		end
	end
	return best
end

-- The cursor at the middle of a frame (or offset from it).
function M.PointAt(frame, dx, dy)
	local x, y = frame:GetCenter()
	assert(x, "PointAt: the frame has no place on screen")
	M.mouseOver = nil
	M.cursorX, M.cursorY = x + (dx or 0), y + (dy or 0)
end
function M.PointAway()
	M.mouseOver = nil
	M.cursorX, M.cursorY = 300, 300
end

-- Mouse buttons held down, and what the game says has the mouse.
M.mouseDown = {}
function IsMouseButtonDown(button)
	return M.mouseDown[button or "LeftButton"] == true
end
function GetMouseFoci()
	if M.focus then return { M.focus } end
	return {}
end

-- The mouse comes onto a button: its OnEnter runs (the game does this when the
-- cursor moves onto it).
function M.Enter(frame)
	M.PointAt(frame)
	local fn = frame:GetScript("OnEnter")
	if fn then fn(frame) end
end
function M.Leave(frame)
	local fn = frame:GetScript("OnLeave")
	if fn then fn(frame) end
end

-- A drag of a button: the mouse goes down on it and moves, so the game runs
-- OnDragStart; then the cursor moves to (x, y) over some frames; then the
-- mouse comes up and the game runs OnDragStop.
function M.BeginDrag(frame, button)
	button = button or "LeftButton"
	M.PointAt(frame)
	M.mouseDown[button] = true
	local down = frame:GetScript("OnMouseDown")
	if down then down(frame, button) end
	local fn = frame:GetScript("OnDragStart")
	if fn then fn(frame, button) end
end
function M.EndDrag(frame, button)
	button = button or "LeftButton"
	M.mouseDown[button] = false
	local fn = frame:GetScript("OnDragStop")
	if fn then fn(frame) end
end

-- ---------------------------------------------------------------------------
-- The newer UI pieces: atlases, the portrait frame, minimal slider, dropdown,
-- the tooltip backdrop. M.UseLegacyClient() takes them away, as on a client
-- without them.
-- ---------------------------------------------------------------------------

M.atlases = {
	["checkbox-minimal"] = { 30, 29 },
	["checkmark-minimal"] = { 30, 29 },
	["Options_HorizontalDivider"] = { 380, 2 },
	["auctionhouse-icon-favorite"] = { 13, 12 },
	["auctionhouse-icon-favorite-off"] = { 13, 12 },
}
C_Texture = {}
function C_Texture.GetAtlasInfo(name)
	local a = not M.noAtlases and M.atlases[name]
	if a then
		return { width = a[1], height = a[2], file = 12345, leftTexCoord = 0, rightTexCoord = 1, topTexCoord = 0, bottomTexCoord = 1 }
	end
	return nil
end
function Texture:SetAtlas(name, useSize)
	assert(rawtype(name) == "string", "SetAtlas: no name")
	assert(M.atlases[name] and not M.noAtlases, "SetAtlas: atlas not known to the client: " .. name)
	self.atlas = name
	self.texture = nil
	local a = M.atlases[name]
	if useSize and a then
		self.width, self.height = a[1], a[2]
	end
	return true
end
function Texture:GetAtlas() return self.atlas end
function Button:SetHighlightAtlas(name)
	assert(M.atlases[name] and not M.noAtlases, "SetHighlightAtlas: atlas not known to the client: " .. tostring(name))
	self.highlight = name
end

local function NewClass(name, base)
	local class = { __type = name, __is = { [name] = true } }
	for k, v in pairs(base) do
		if class[k] == nil and k ~= "__type" and k ~= "__is" and k ~= "__index" then class[k] = v end
	end
	for k in pairs(base.__is) do class.__is[k] = true end
	class.__index = class
	return class
end

-- Dropdown buttons: SetupMenu's generator is run into a list of radios; the
-- text is the chosen radio's.
local DropdownButton = NewClass("DropdownButton", Button)
function DropdownButton:SetupMenu(generator)
	self.generator = generator
	self:GenerateMenu()
end
local function UpdateText(self)
	self.text = nil
	for _, r in ipairs(self.radios) do
		if r.isSelected(r.data) then self.text = r.text end
	end
end
function DropdownButton:GenerateMenu()
	local radios = {}
	local root = {}
	function root:CreateRadio(text, isSelected, setSelected, data)
		radios[#radios + 1] = { text = text, isSelected = isSelected, setSelected = setSelected, data = data }
	end
	self.generator(self, root)
	self.radios = radios
	UpdateText(self)
	self.generated = (self.generated or 0) + 1
end
function DropdownButton:IsMenuOpen() return self.menuOpen == true end
-- The player opens the menu and picks the radio with this text.
function M.PickMenu(dropdown, text)
	dropdown:GenerateMenu()
	dropdown.menuOpen = true
	local found = false
	for _, r in ipairs(dropdown.radios) do
		if r.text == text then
			found = true
			r.setSelected(r.data)
		end
	end
	assert(found, "PickMenu: no choice called " .. tostring(text))
	dropdown.menuOpen = false
	UpdateText(dropdown)
end

local rawCreateFrame = CreateFrame
local extraClasses = { DropdownButton = DropdownButton }
function CreateFrame(kind, name, parent, template)
	if M.failFrames and name and M.failFrames[name] then
		error("CreateFrame failed for " .. name)
	end
	local class = extraClasses[kind]
	if not class then
		return rawCreateFrame(kind, name, parent, template)
	end
	local frame = setmetatable({ name = name, parent = parent, template = template, shown = true }, class)
	M.frames[#M.frames + 1] = frame
	if name then _G[name] = frame end
	if template then
		for t in string.gmatch(template, "[^,%s]+") do M.ApplyTemplate(frame, t) end
	end
	return frame
end

MinimalSliderWithSteppersMixin = {
	Event = { OnValueChanged = "OnValueChanged", OnInteractStart = "OnInteractStart", OnInteractEnd = "OnInteractEnd" },
	Label = { Left = 1, Right = 2, Top = 3, Min = 4, Max = 5 },
}
local modern = {}
modern.ButtonFrameTemplate = function(f)
	-- The inset: TOPLEFT 4, -60 to BOTTOMRIGHT -6, 26 (SharedUIPanelTemplates.xml).
	f.Inset = CreateFrame("Frame", f.name and (f.name .. "Inset") or nil, f)
	f.Inset:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -60)
	f.Inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 26)
	f.PortraitContainer = CreateFrame("Frame", nil, f)
	f.PortraitContainer.portrait = f.PortraitContainer:CreateTexture()
	f.TitleContainer = CreateFrame("Frame", nil, f)
	f.TitleContainer.TitleText = f.TitleContainer:CreateFontString(nil, "OVERLAY")
	f.CloseButton = CreateFrame("Button", nil, f)
	f.CloseButton:SetScript("OnClick", function() error("the game's close button: HideUIPanel") end)
	f.SetTitle = function(self, text) self.TitleContainer.TitleText:SetText(text) end
	f.SetPortraitToAsset = function(self, texture) self.PortraitContainer.portrait:SetTexture(texture) end
	f.SetPortraitTexCoord = function(self, ...) self.PortraitContainer.portrait:SetTexCoord(...) end
end
modern.MinimalSliderWithSteppersTemplate = function(f)
	f.Slider = CreateFrame("Slider", nil, f)
	f.Back = CreateFrame("Button", nil, f)
	f.Forward = CreateFrame("Button", nil, f)
	f.LeftText = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	f.RightText = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	f.Labels = { f.LeftText, f.RightText }
	f.callbacks = {}
	function f:RegisterCallback(event, fn, owner) self.callbacks[event] = { fn, owner } end
	function f:Init(value, lo, hi, steps, formatters)
		self.Slider:SetMinMaxValues(lo, hi)
		self.Slider:SetValueStep((hi - lo) / steps)
		self.steps = steps
		self.formatters = formatters
		self.Slider:SetValue(value)
		self:FormatValue(value)
		self.Slider:SetScript("OnValueChanged", function(_, v)
			self:FormatValue(v)
			local cb = self.callbacks.OnValueChanged
			if cb then cb[1](cb[2], v) end
		end)
	end
	function f:FormatValue(v)
		for id, fmt in pairs(self.formatters or {}) do
			if self.Labels[id] then self.Labels[id]:SetText(fmt(v)) end
		end
	end
	function f:SetValue(v) self.Slider:SetValue(v) end
	-- No GetValue here: the game's template has none (only its Slider has one).
	-- The player clicks the stepper on the right (one more) or the left (one less).
	function f:Step(forward)
		local step = self.Slider.step or 1
		self.Slider:SetValue(self.Slider:GetValue() + (forward and step or -step))
	end
end
modern.WowStyle1DropdownTemplate = function(f)
	assert(getmetatable(f).__type == "DropdownButton", "WowStyle1DropdownTemplate is a DropdownButton template")
end
-- The game's tooltip look (a NineSlice border), with its own colour setters.
modern.TooltipBackdropTemplate = function(f)
	f.SetBackdropColor = function(self, r, g, b, a) self.backdropColor = { r, g, b, a } end
	f.SetBackdropBorderColor = function(self, r, g, b, a) self.borderColor = { r, g, b, a } end
end
local applyTemplate = M.ApplyTemplate
function M.ApplyTemplate(frame, name)
	if name == "UIPanelButtonTemplate" then
		return
	end
	if modern[name] then
		assert(not M.legacy, "CreateFrame: Couldn't find inherited node \"" .. name .. "\"")
		return modern[name](frame)
	end
	return applyTemplate(frame, name)
end
C_XMLUtil = {}
function C_XMLUtil.GetTemplateInfo(name)
	if modern[name] and not M.legacy then
		return { type = "Frame", width = 0, height = 0, keyValues = {} }
	end
	return nil
end

function M.UseLegacyClient()
	M.legacy = true
	M.noAtlases = true
	MinimalSliderWithSteppersMixin = nil
	AddonCompartmentFrame = nil -- an older minimap: the button's ring art drawn at its older size
end

-- The newer minimap has the addon compartment button (WoW Forever does: dump).
AddonCompartmentFrame = CreateFrame("Button", "AddonCompartmentFrame", UIParent)
AddonCompartmentFrame:SetSize(20, 20)
AddonCompartmentFrame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -20, -20)

-- ---------------------------------------------------------------------------
-- The minimap and the game's frames round it
-- ---------------------------------------------------------------------------
-- The game's protected frames refuse to be moved, re-parented or re-layered by
-- an addon (the stand-in refuses always, so a slip shows up at once).

local REFUSED = {
	"Show", "Hide", "SetShown", "SetPoint", "ClearAllPoints", "SetAllPoints", "SetParent", "EnableMouse",
	"SetScale", "SetFrameStrata", "SetFrameLevel", "SetSize", "SetWidth", "SetHeight", "SetAlpha",
}
local function Protect(frame, label)
	frame.protected = true
	for _, method in ipairs(REFUSED) do
		rawset(frame, method, function()
			error("ADDON_ACTION_BLOCKED: " .. label .. ":" .. method .. "()")
		end)
	end
end

MinimapCluster = CreateFrame("Frame", "MinimapCluster", UIParent)
MinimapCluster:SetSize(200, 220)
MinimapCluster.cx, MinimapCluster.cy = 1800, 970
Minimap:SetParent(MinimapCluster)
Minimap:SetSize(140, 140)
Minimap.cx, Minimap.cy = 1800, 960

-- The game's own buttons on the minimap: named, clickable, icon-sized, never taken.
M.gameButtons = {}
for _, spec in ipairs({
	{ "GameTimeFrame", 40, -30, 30 }, { "MinimapZoomIn", 60, -55, 24 }, { "MinimapZoomOut", 70, -40, 24 },
	{ "ExpansionLandingPageMinimapButton", -60, -60, 40 }, { "QueueStatusButton", -70, 30, 30 },
}) do
	local b = CreateFrame("Button", spec[1], Minimap)
	b:SetSize(spec[4], spec[4])
	b:SetPoint("CENTER", Minimap, "CENTER", spec[2], spec[3])
	b:SetScript("OnClick", function() end)
	M.gameButtons[#M.gameButtons + 1] = b
end
-- A protected one (a secure button of the game's) on the minimap: never taken.
local secure = CreateFrame("Button", "MiniMapSecureThing", Minimap)
secure:SetSize(30, 30)
secure:SetPoint("CENTER", Minimap, "CENTER", 0, -70)
secure:SetScript("OnClick", function() end)
Protect(secure, "MiniMapSecureThing")
M.gameButtons[#M.gameButtons + 1] = secure
-- Frames of the game away from the minimap: a protected one, and a plain one.
PlayerFrame = CreateFrame("Button", "PlayerFrame", UIParent)
PlayerFrame:SetSize(230, 80)
PlayerFrame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 100, -100)
Protect(PlayerFrame, "PlayerFrame")
ChatFrame1 = CreateFrame("Frame", "ChatFrame1", UIParent)
ChatFrame1:SetSize(400, 180)
ChatFrame1:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 30, 100)
-- One the game says addons may not touch at all: asking it anything raises.
ForbiddenThing = CreateFrame("Frame", "ForbiddenThing", UIParent)
ForbiddenThing.forbidden = true
for _, method in ipairs({ "GetName", "IsObjectType", "IsProtected", "GetParent", "GetSize", "GetScript", "SetParent", "SetPoint", "GetFrameStrata" }) do
	rawset(ForbiddenThing, method, function() error("Attempt to access forbidden object from code tainted by an addon") end)
end

-- ---------------------------------------------------------------------------
-- Other addons' buttons
-- ---------------------------------------------------------------------------

M.handButtons = {}

-- A button an addon makes by hand and parents to the minimap. opts: size,
-- angle (degrees round the minimap), noClick, protected, displayName, parent,
-- drag (it has drag handlers of its own that move it round the minimap).
function M.HandButton(name, opts)
	opts = opts or {}
	local parent = opts.parent or Minimap
	local b = CreateFrame("Button", name, parent)
	local size = opts.size or 31
	b:SetSize(opts.width or size, opts.height or size)
	local angle = math.rad(opts.angle or 45)
	b:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * 75, math.sin(angle) * 75)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b.displayName = opts.displayName
	b.clicks = 0
	if not opts.noClick then
		b:SetScript("OnClick", function(self) self.clicks = self.clicks + 1 end)
	end
	if opts.drag then
		b:RegisterForDrag("LeftButton")
		b.ownDragStart = function(self) self.ownDragging = true end
		b.ownDragStop = function(self) self.ownDragging = false end
		b:SetScript("OnDragStart", b.ownDragStart)
		b:SetScript("OnDragStop", b.ownDragStop)
	end
	if opts.protected then
		Protect(b, name)
	end
	M.handButtons[#M.handButtons + 1] = b
	return b
end

-- The addon puts its button back where it likes it (as addons do when they refresh it).
function M.Reanchor(button, angle)
	angle = math.rad(angle or 45)
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * 75, math.sin(angle) * 75)
end

-- A stand-in for LibStub and LibDBIcon-1.0 (version 57's behaviour, from its
-- source: buttons "LibDBIcon10_<name>" on the minimap with strata and level
-- pinned, a fade-out animation, an icon with UpdateCoord, drag handlers that
-- Refresh, Lock and Unlock set again or take away, and the
-- "LibDBIcon_IconCreated" callback).
local libs = {}
LibStub = nil -- a new client has no library until an addon brings one
function M.InstallLibStub()
	LibStub = setmetatable({ libs = libs }, {
		__call = function(_, name, silent)
			if libs[name] then return libs[name] end
			if not silent then error("Cannot find a library instance of " .. tostring(name)) end
			return nil
		end,
	})
end

function M.InstallLibDBIcon()
	if not LibStub then M.InstallLibStub() end
	local lib = { objects = {}, callbacks = {}, refreshed = 0 }
	libs["LibDBIcon-1.0"] = lib
	local function dragStart(self) self.libDragging = true end
	local function dragStop(self) self.libDragging = false; self.isMouseDown = false; self.icon:UpdateCoord() end
	lib.dragStart, lib.dragStop = dragStart, dragStop
	local function place(button)
		local angle = math.rad(button.db.minimapPos or 225)
		button:ClearAllPoints()
		button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * 80, math.sin(angle) * 80)
	end
	function lib.RegisterCallback(target, event, method)
		lib.callbacks[#lib.callbacks + 1] = { target = target, event = event, method = method }
	end
	function lib:Register(name, object, db)
		db = db or {}
		local button = CreateFrame("Button", "LibDBIcon10_" .. name, Minimap)
		button:SetFrameStrata("MEDIUM")
		button:SetFixedFrameStrata(true)
		button:SetFrameLevel(8)
		button:SetFixedFrameLevel(true)
		button:SetSize(31, 31)
		button:RegisterForClicks("anyUp")
		button:RegisterForDrag("LeftButton")
		button.dataObject = object
		button.db = db
		button.clicks = 0
		button:SetScript("OnClick", function(self) self.clicks = self.clicks + 1 end)
		button:SetScript("OnMouseDown", function(self) self.isMouseDown = true; self.icon:UpdateCoord() end)
		button:SetScript("OnMouseUp", function(self) self.isMouseDown = false; self.icon:UpdateCoord() end)
		local icon = button:CreateTexture(nil, "ARTWORK")
		icon.coords = 0
		icon.UpdateCoord = function(self) self.coords = self.coords + 1; self.pressed = button.isMouseDown end
		button.icon = icon
		button.isMouseDown = false
		button.fadeOut = button:CreateAnimationGroup()
		if not db.lock then
			button:SetScript("OnDragStart", dragStart)
			button:SetScript("OnDragStop", dragStop)
		end
		self.objects[name] = button
		place(button)
		if db.hide then button:Hide() else button:Show() end
		for _, cb in ipairs(self.callbacks) do
			if cb.event == "LibDBIcon_IconCreated" then
				local fn = rawtype(cb.method) == "function" and cb.method or cb.target[cb.method]
				fn(cb.target, "LibDBIcon_IconCreated", button, name)
			end
		end
		return button
	end
	function lib:Refresh(name)
		local button = self.objects[name]
		if not button then return end
		self.refreshed = self.refreshed + 1
		place(button)
		if button.db.hide then button:Hide() else button:Show() end
		if not button.db.lock then
			button:SetScript("OnDragStart", dragStart)
			button:SetScript("OnDragStop", dragStop)
		else
			button:SetScript("OnDragStart", nil)
			button:SetScript("OnDragStop", nil)
		end
	end
	function lib:Lock(name)
		local button = self.objects[name]
		button.db.lock = true
		button:SetScript("OnDragStart", nil)
		button:SetScript("OnDragStop", nil)
	end
	function lib:Unlock(name)
		local button = self.objects[name]
		button.db.lock = false
		button:SetScript("OnDragStart", dragStart)
		button:SetScript("OnDragStop", dragStop)
	end
	function lib:Hide(name) self.objects[name]:Hide() end
	function lib:Show(name) self.objects[name]:Show(); place(self.objects[name]) end
	function lib:GetMinimapButton(name) return self.objects[name] end
	function lib:GetButtonList()
		local list = {}
		for name in pairs(self.objects) do list[#list + 1] = name end
		table.sort(list)
		return list
	end
	M.lib = lib
	return lib
end

-- An addon registers a LibDBIcon button (label shown by collectors).
function M.LibIcon(name, label, db)
	local lib = M.lib or M.InstallLibDBIcon()
	return lib:Register(name, { label = label }, db or {})
end

-- An addon that loads later: its button appears, then ADDON_LOADED fires.
function M.LoadLater(addonName, makeButton)
	local button = makeButton()
	M.Fire("ADDON_LOADED", addonName)
	return button
end

-- ---------------------------------------------------------------------------
-- Who is playing: the character's name and realm. M.character changes it for
-- the next Boot (logging in another character); nameUnknown, nameEmpty,
-- nameSecret and noRealm stand for a game that has not said yet.
-- ---------------------------------------------------------------------------

M.character = { name = "Testchar", realm = "Testrealm" }
function UnitName(token)
	assert(rawtype(token) == "string", "UnitName: a unit token")
	if token ~= "player" then return nil end
	local c = M.character
	if c.nameUnknown then return nil, nil end
	if c.nameEmpty then return "", nil end
	if c.nameSecret then return M.Secret(c.name), nil end
	return c.name, nil
end
function GetRealmName()
	if M.character.noRealm then return "" end
	return M.character.realm
end
