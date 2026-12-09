-- SPDX-License-Identifier: MIT
-- MinimapBundle
-- Collector: finds the minimap buttons other addons made, takes them off the minimap
-- into the panel, and puts them back exactly as they were when asked.
--
-- Two kinds of button are found:
--   * buttons registered with LibDBIcon, the library most addons use (DBM,
--     TradeSkillMaster, ...), read from the library's own list
--   * buttons an addon built by hand and parented to the minimap, recognised by
--     shape: a named, clickable, icon-sized Button that is not one of the game's
--     own and not a map pin
--   * frames the user names with /bundle add, if they may be moved at all (not
--     the game's protected or forbidden frames, not the minimap or the screen
--     itself)
-- A button hidden by its own addon stays hidden; it just is not given a place.
--
-- The buttons are kept in the order the panel shows them: favorites first, then
-- by name or in the user's own order.

local _, ns = ...

local Collector = {}
ns.Collector = Collector

local LIBDBICON_PREFIX = "LibDBIcon10_"
local MIN_SIZE, MAX_SIZE = 20, 50 -- map pins are smaller, bars and panels larger

-- The game's own frames on and around the minimap. Never touched.
local BLIZZARD = {
	MinimapBackdrop = true, MinimapCluster = true, HybridMinimap = true,
	MinimapZoomIn = true, MinimapZoomOut = true, MinimapToggleButton = true,
	MiniMapTracking = true, MiniMapTrackingButton = true, MiniMapTrackingFrame = true,
	MiniMapMailFrame = true, MiniMapWorldMapButton = true, MiniMapBattlefieldFrame = true,
	MiniMapLFGFrame = true, MiniMapInstanceDifficulty = true, MiniMapChallengeMode = true,
	MiniMapVoiceChatFrame = true, GuildInstanceDifficulty = true,
	GameTimeFrame = true, TimeManagerClockButton = true, AddonCompartmentFrame = true,
	QueueStatusButton = true, QueueStatusMinimapButton = true,
	ExpansionLandingPageMinimapButton = true, GarrisonLandingPageMinimapButton = true,
}

-- Names that belong to map pins and trackers rather than launcher buttons.
local PIN_PATTERNS = { "%d$", "^GatherMatePin", "^GatherLite", "^HandyNotes", "^Questie", "^TomTom", "POI", "^pMiniMap" }

-- Nicer names for buttons whose frame name says little.
local ALIASES = { wl = "Wowhead Looter" }

local entries = {} -- every button found, in the order the panel shows them
local byFrame = {}
local byKey = {}

local libCallbackRegistered = false

-- ---------------------------------------------------------------------------
-- Finding
-- ---------------------------------------------------------------------------

local function GetLibDBIcon()
	local libStub = _G.LibStub
	if not libStub then
		return nil
	end
	local ok, lib = pcall(libStub, "LibDBIcon-1.0", true)
	if ok and type(lib) == "table" and lib.GetButtonList and lib.GetMinimapButton then
		return lib
	end
	return nil
end

function Collector.HasLibrary()
	return GetLibDBIcon() ~= nil
end

local function LooksLikePin(name)
	for i = 1, #PIN_PATTERNS do
		if string.find(name, PIN_PATTERNS[i]) then
			return true
		end
	end
	return false
end

-- Is this child of the minimap an addon's launcher button?
-- (Called under pcall: a frame addons may not touch raises an error when asked.)
local function IsLauncher(frame)
	if frame:IsForbidden() then
		return false
	end
	local name = frame:GetName()
	if type(name) ~= "string" or name == "" or name == ns.BUTTON_NAME or BLIZZARD[name] then
		return false
	end
	if not frame:IsObjectType("Button") or frame:IsProtected() then
		return false
	end
	if string.sub(name, 1, #LIBDBICON_PREFIX) ~= LIBDBICON_PREFIX and LooksLikePin(name) then
		return false
	end
	local width, height = frame:GetSize()
	if type(width) ~= "number" or type(height) ~= "number"
		or width < MIN_SIZE or width > MAX_SIZE or height < MIN_SIZE or height > MAX_SIZE then
		return false
	end
	return (frame:GetScript("OnClick") or frame:GetScript("OnMouseUp") or frame:GetScript("OnMouseDown")) ~= nil
end

-- True for a frame added by hand (/bundle add) that the scan would not find by
-- itself: it is taken in only while the settings in use list it (another
-- character's settings may not). nil for one the scan finds anyway.
local function ByHandOnly(frame)
	local ok, isLauncher = pcall(IsLauncher, frame)
	return not (ok and isLauncher) or nil
end

-- May this frame, named by hand (/bundle add), go into the panel? Returns true,
-- or false and why: "missing", "kind", "self", "game", "forbidden", "protected"
-- or "inside" (the panel sits in it). Only a plain "yes" from the game blocks:
-- a frame that cannot answer is asked again by the move itself, under pcall.
local function CheckTake(frame, name)
	if type(frame) ~= "table" or type(frame.GetObjectType) ~= "function" then
		return false, frame == nil and "missing" or "kind"
	end
	if frame.IsForbidden and frame:IsForbidden() == true then
		return false, "forbidden"
	end
	if not frame:IsObjectType("Frame") then
		return false, "kind"
	end
	if frame == ns.button or frame == ns.Popup.GetFrame() then
		return false, "self"
	end
	-- The screen, the minimap and the game's own frames round it, by name or by what they are.
	if BLIZZARD[name] or frame == UIParent or frame == WorldFrame or frame == Minimap or frame == _G.MinimapCluster then
		return false, "game"
	end
	if frame.IsProtected and frame:IsProtected() == true then
		return false, "protected"
	end
	-- The panel itself sits in this frame (or in a frame inside it).
	local parent = ns.Popup.GetFrame()
	while parent do
		if parent == frame then
			return false, "inside"
		end
		parent = parent:GetParent()
	end
	return true
end

function Collector.CanTake(frame, name)
	local ok, may, why = pcall(CheckTake, frame, name)
	if not ok then
		return false, "forbidden"
	end
	return may, why
end

-- "GatherPathForeverMinimapButton" -> "Gather Path Forever"
local function Label(frame, name, libName)
	if type(frame.displayName) == "string" and frame.displayName ~= "" then
		return frame.displayName
	end
	local object = frame.dataObject
	if type(object) == "table" and type(object.label) == "string" and object.label ~= "" then
		return object.label
	end
	local text = libName or name
	if string.sub(text, 1, #LIBDBICON_PREFIX) == LIBDBICON_PREFIX then
		text = string.sub(text, #LIBDBICON_PREFIX + 1)
	end
	for _, suffix in ipairs({ "_MinimapButton", "MinimapButton", "MiniMapButton", "MinimapIcon", "Minimap", "Button" }) do
		if #text > #suffix and string.sub(text, -#suffix) == suffix then
			text = string.sub(text, 1, #text - #suffix)
			break
		end
	end
	text = ALIASES[text] or text
	text = string.gsub(text, "(%l)(%u)", "%1 %2")
	return text
end

-- ---------------------------------------------------------------------------
-- Taking a button and putting it back
-- ---------------------------------------------------------------------------

-- Gives a taken button its place in the panel (entry.x, entry.y from the top
-- left of the panel, set by the panel's layout).
function Collector.Place(entry)
	local container = ns.Popup.GetFrame()
	if not container or not entry.collected or not entry.x then
		return
	end
	local frame = entry.frame
	entry.busy = true
	frame:ClearAllPoints()
	frame:SetPoint("CENTER", container, "TOPLEFT", entry.x, entry.y)
	-- LibDBIcon can fade a button out when the mouse leaves the minimap; in the
	-- panel it should simply be visible.
	if type(frame.fadeOut) == "table" and frame.fadeOut.Stop then
		pcall(frame.fadeOut.Stop, frame.fadeOut)
	end
	if frame:GetAlpha() < 1 then
		frame:SetAlpha(1)
	end
	entry.busy = false
end

local function Take(entry)
	local container = ns.Popup.GetFrame()
	local frame = entry.frame
	entry.busy = true
	if not entry.collected and frame:GetParent() ~= container then
		local home = { parent = frame:GetParent(), strata = frame:GetFrameStrata(), level = frame:GetFrameLevel(), points = {} }
		for i = 1, frame:GetNumPoints() do
			home.points[i] = { frame:GetPoint(i) }
		end
		home.dragStart = frame:GetScript("OnDragStart")
		home.dragStop = frame:GetScript("OnDragStop")
		entry.home = home
	end
	frame:SetParent(container)
	-- LibDBIcon pins its buttons to one strata and level; inside the panel they
	-- must sit above the panel instead.
	frame:SetFixedFrameStrata(false)
	frame:SetFixedFrameLevel(false)
	frame:SetFrameStrata(container:GetFrameStrata())
	frame:SetFrameLevel(container:GetFrameLevel() + 5)
	-- To its own addon, dragging means "move me round the minimap". In the panel
	-- it means "move me to another place in the panel" (Popup.lua).
	frame:SetScript("OnDragStart", entry.dragStart)
	frame:SetScript("OnDragStop", entry.dragStop)
	if not entry.home.dragStart and not entry.dragRegistered then
		-- A button with no drag handler of its own may never have asked to be told
		-- about drags.
		entry.dragRegistered = true
		frame:RegisterForDrag("LeftButton")
	end
	entry.collected = true
	entry.busy = false
end

local function PutBack(entry)
	if not entry.collected then
		return
	end
	local frame, home = entry.frame, entry.home
	entry.busy = true
	entry.collected = false
	entry.x, entry.y = nil, nil
	frame:SetParent(home.parent or Minimap)
	frame:SetFrameStrata(home.strata)
	frame:SetFrameLevel(home.level)
	if entry.libName then
		frame:SetFixedFrameStrata(true)
		frame:SetFixedFrameLevel(true)
	end
	-- Its own drag handlers back (none, if it had none).
	if frame:GetScript("OnDragStart") == entry.dragStart then
		frame:SetScript("OnDragStart", home.dragStart)
	end
	if frame:GetScript("OnDragStop") == entry.dragStop then
		frame:SetScript("OnDragStop", home.dragStop)
	end
	frame:ClearAllPoints()
	for i = 1, #home.points do
		local point = home.points[i]
		frame:SetPoint(point[1], point[2], point[3], point[4], point[5])
	end
	entry.busy = false
	-- The library knows best where its own button belongs and whether it may be
	-- dragged. Whether it is shown stays as its addon last left it.
	if entry.libName then
		local shown = frame:IsShown()
		local lib = GetLibDBIcon()
		if lib and lib.Refresh then
			pcall(lib.Refresh, lib, entry.libName)
		end
		if frame:IsShown() ~= shown then
			frame:SetShown(shown)
		end
	end
end

-- Other addons re-anchor their button whenever they refresh it. While the button
-- is in the panel, those moves are undone straight away.
local function InstallHooks(entry)
	local frame = entry.frame
	hooksecurefunc(frame, "SetPoint", function()
		if entry.collected and not entry.busy then
			Collector.Place(entry)
		end
	end)
	hooksecurefunc(frame, "SetParent", function(_, parent)
		if entry.collected and not entry.busy and parent ~= ns.Popup.GetFrame() then
			Take(entry)
			Collector.Place(entry)
		end
	end)
	-- LibDBIcon hands a button its drag handlers again on every refresh and unlock
	-- (and takes them away on lock). Whatever it last set is kept for when the
	-- button goes back; in the panel, dragging keeps meaning "move within the panel".
	hooksecurefunc(frame, "SetScript", function(_, script, handler)
		if not entry.collected or entry.busy or (script ~= "OnDragStart" and script ~= "OnDragStop") then
			return
		end
		local ours
		if script == "OnDragStart" then
			ours = entry.dragStart
		else
			ours = entry.dragStop
		end
		if handler == ours then
			return
		end
		if script == "OnDragStart" then
			entry.home.dragStart = handler
		else
			entry.home.dragStop = handler
		end
		entry.busy = true
		frame:SetScript(script, ours)
		entry.busy = false
	end)
end

local function AddFrame(frame, libName)
	local entry = byFrame[frame]
	if entry then
		return entry
	end
	local name = frame:GetName()
	if type(name) ~= "string" or name == "" then
		if not libName then
			return nil
		end
		name = LIBDBICON_PREFIX .. libName
	end
	entry = { frame = frame, key = name, libName = libName, label = Label(frame, name, libName), collected = false }
	-- What a drag on the button does while it is in the panel.
	entry.dragStart = function(_, mouseButton)
		ns.Safe("drag", ns.Popup.BeginDrag, entry, mouseButton)
	end
	entry.dragStop = function()
		ns.Safe("drag", ns.Popup.EndDrag)
		-- A library button draws its icon pressed in while the mouse button is
		-- down; its own drag handler, which is not running, would let it out again.
		if libName and frame.isMouseDown and type(frame.icon) == "table" and type(frame.icon.UpdateCoord) == "function" then
			frame.isMouseDown = false
			pcall(frame.icon.UpdateCoord, frame.icon)
		end
	end
	byFrame[frame] = entry
	byKey[name] = entry
	entries[#entries + 1] = entry -- at the end for now; Collector.Sort gives it its place
	InstallHooks(entry)
	return entry
end

-- ---------------------------------------------------------------------------
-- Order
-- ---------------------------------------------------------------------------
-- Favorites first. After that: by name (A to Z, or Z to A), or in the user's own
-- order, which is the list of frame names in ns.profile.order.

-- Puts the buttons in the order the settings ask for.
function Collector.Sort()
	local favorites, mode = ns.profile.favorites, ns.settings.sort
	local ranks
	if mode == "custom" then
		local order = ns.profile.order
		ranks = {}
		for i = 1, #order do
			ranks[order[i]] = i
		end
		-- A button the saved order has not met goes to the end of it. (When the
		-- user first switches to their own order, that is every button, in the
		-- order they were just shown in.)
		for i = 1, #entries do
			local key = entries[i].key
			if not ranks[key] then
				order[#order + 1] = key
				ranks[key] = #order
			end
		end
	end
	table.sort(entries, function(a, b)
		local favoriteA, favoriteB = favorites[a.key] == true, favorites[b.key] == true
		if favoriteA ~= favoriteB then
			return favoriteA
		end
		if ranks then
			return ranks[a.key] < ranks[b.key]
		end
		local labelA, labelB = string.lower(a.label), string.lower(b.label)
		if labelA ~= labelB then
			if mode == "reverse" then
				return labelA > labelB
			end
			return labelA < labelB
		end
		return a.key < b.key
	end)
end

-- Writes the buttons' present sequence to the saved order. Names in the saved
-- order whose buttons are not here this session (an addon that is switched off)
-- keep their place behind the same neighbour.
local function SaveOrder()
	local present = {}
	for i = 1, #entries do
		present[entries[i].key] = true
	end
	local followers, last = {}, ""
	local old = ns.profile.order
	for i = 1, #old do
		local key = old[i]
		if present[key] then
			last = key
		else
			followers[last] = followers[last] or {}
			table.insert(followers[last], key)
		end
	end
	local order = {}
	for _, key in ipairs(followers[""] or {}) do
		order[#order + 1] = key
	end
	for i = 1, #entries do
		local key = entries[i].key
		order[#order + 1] = key
		for _, follower in ipairs(followers[key] or {}) do
			order[#order + 1] = follower
		end
	end
	ns.profile.order = order
end

-- A button's place in the order (1 is first).
function Collector.IndexOf(entry)
	for i = 1, #entries do
		if entries[i] == entry then
			return i
		end
	end
	return nil
end

-- Puts a button at a place in the order (1 is first). Favorites stay ahead of
-- the rest: a button moved across that line stops at it. If anything moved, the
-- result becomes the user's own order and true is returned.
function Collector.MoveTo(entry, place)
	local from = Collector.IndexOf(entry)
	if not from or type(place) ~= "number" then
		return false
	end
	place = math.max(1, math.min(#entries, math.floor(place)))
	local before = {}
	for i = 1, #entries do
		before[i] = entries[i]
	end
	table.remove(entries, from)
	table.insert(entries, place, entry)
	local favorites = ns.profile.favorites
	local sequence, rest = {}, {}
	for i = 1, #entries do
		local item = entries[i]
		if favorites[item.key] then
			sequence[#sequence + 1] = item
		else
			rest[#rest + 1] = item
		end
	end
	for i = 1, #rest do
		sequence[#sequence + 1] = rest[i]
	end
	local changed = false
	for i = 1, #sequence do
		entries[i] = sequence[i]
		if sequence[i] ~= before[i] then
			changed = true
		end
	end
	if not changed then
		return false
	end
	SaveOrder()
	ns.settings.sort = "custom"
	return true
end

-- The button a user means by what they typed: its frame name, or its label or
-- frame name in any letter case, or a part of either that fits one button only.
-- Returns the button, or nil and the list of buttons it could be.
function Collector.Find(text)
	if byKey[text] then
		return byKey[text]
	end
	local wanted = string.lower(text)
	for i = 1, #entries do
		local entry = entries[i]
		if string.lower(entry.label) == wanted or string.lower(entry.key) == wanted then
			return entry
		end
	end
	local matches = {}
	for i = 1, #entries do
		local entry = entries[i]
		if string.find(string.lower(entry.label), wanted, 1, true) or string.find(string.lower(entry.key), wanted, 1, true) then
			matches[#matches + 1] = entry
		end
	end
	if #matches == 1 then
		return matches[1]
	end
	return nil, matches
end

-- ---------------------------------------------------------------------------
-- Public
-- ---------------------------------------------------------------------------

function Collector.Entries()
	return entries
end

function Collector.Get(key)
	return byKey[key]
end

-- Takes or returns buttons so that reality matches the settings. A button that
-- cannot be taken (its addon did something odd to it) is put back as far as it
-- will go and left alone from then on; it does not stop the others.
function Collector.Apply()
	if not ns.Popup.GetFrame() then
		return
	end
	local enabled = ns.settings.enabled
	for i = 1, #entries do
		local entry = entries[i]
		-- A frame only taken in because it was added by hand (/bundle add) is
		-- taken while the settings in use have it (another character's may not).
		local wanted = enabled and not ns.profile.excluded[entry.key]
			and (not entry.byHand or ns.profile.manual[entry.key] == true)
		if wanted and not entry.collected and not entry.broken then
			if not ns.Safe("take " .. entry.key, Take, entry) then
				entry.broken = true
				if entry.home then
					entry.collected = true
					pcall(PutBack, entry)
				end
				entry.collected = false
			end
		elseif not wanted and entry.collected then
			ns.Safe("put back " .. entry.key, PutBack, entry)
		end
		entry.busy = false
	end
	ns.Popup.Refresh()
end

function Collector.OnIconCreated()
	ns.QueueScan(0)
end

-- Looks for buttons it has not seen yet, then applies the settings.
-- Returns how many new ones it found.
function Collector.Scan()
	if not ns.Popup.GetFrame() then
		return 0
	end
	local before = #entries

	local lib = GetLibDBIcon()
	if lib then
		if not libCallbackRegistered and lib.RegisterCallback then
			libCallbackRegistered = pcall(lib.RegisterCallback, Collector, "LibDBIcon_IconCreated", "OnIconCreated")
		end
		local names = lib:GetButtonList()
		for i = 1, #names do
			local frame = lib:GetMinimapButton(names[i])
			if type(frame) == "table" and not byFrame[frame] and frame ~= ns.button then
				AddFrame(frame, names[i])
			end
		end
	end

	for _, parent in ipairs({ Minimap, _G.MinimapBackdrop }) do
		local children = { parent:GetChildren() }
		for i = 1, #children do
			local frame = children[i]
			if not byFrame[frame] then
				local ok, isLauncher = pcall(IsLauncher, frame)
				if ok and isLauncher then
					AddFrame(frame)
				end
			end
		end
	end

	for name in pairs(ns.profile.manual) do
		local frame = rawget(_G, name)
		if not byFrame[frame] and Collector.CanTake(frame, name) then
			local entry = AddFrame(frame)
			if entry then
				entry.byHand = ByHandOnly(frame)
			end
		end
	end

	local found = #entries - before
	if found > 0 then
		Collector.Sort()
	end
	Collector.Apply()
	if found > 0 then
		ns.Options.Refresh()
	end
	return found
end

-- /bundle add <frame name>: for a button the scan does not recognise. Returns
-- true, or false and why (see Collector.CanTake).
function Collector.AddByName(name)
	local frame = rawget(_G, name)
	local entry = byFrame[frame]
	if not entry then
		local may, why = Collector.CanTake(frame, name)
		if not may then
			return false, why
		end
		entry = AddFrame(frame)
		if not entry then
			return false, "kind"
		end
		entry.byHand = ByHandOnly(frame)
	end
	ns.profile.manual[entry.key] = true
	ns.profile.excluded[entry.key] = nil
	Collector.Sort()
	Collector.Apply()
	return true
end

-- /bundle remove <frame name>: stops taking in a frame (it goes back where it
-- was, and stays there). Returns false when no button has that name.
function Collector.RemoveByName(name)
	if not byKey[name] and not ns.profile.manual[name] then
		return false
	end
	ns.profile.manual[name] = nil
	ns.profile.excluded[name] = true
	Collector.Apply()
	return true
end
