-- SPDX-License-Identifier: MIT
-- MinimapBundle: gathers the minimap buttons of your other addons behind one
-- button. Point at the bundle button and they open in a panel beside it.
--
-- Core: namespace, saved settings, events, the bundle button, the slash command.
--   Collector.lua  finds the other addons' buttons, takes them off the minimap,
--                  keeps them in order, and puts them back exactly as they were
--   Popup.lua      the panel they sit in, when it opens and closes, and dragging
--                  a button to another place in it
--   Options.lua    the settings window
--
-- What the game allows (WoW Forever, interface 16001):
--   Only other addons' own buttons are gathered: plain frames, never the game's
--   protected ones, so they can be moved in and out of the panel even in combat.

local ADDON_NAME, ns = ...

ns.name = ADDON_NAME
ns.title = "MinimapBundle"
ns.version = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")) or "dev"
ns.BUTTON_NAME = "MinimapBundleButton"

local PREFIX = "|cffffd100MinimapBundle|r: "

-- ---------------------------------------------------------------------------
-- Utilities
-- ---------------------------------------------------------------------------

function ns.Print(msg)
	print(PREFIX .. tostring(msg))
end

-- Text from elsewhere (typed, or a frame's name), made safe to show in chat
-- ("|" starts the game's codes).
local function Echo(text)
	return (string.gsub(tostring(text), "|", "||"))
end
ns.Echo = Echo

local saidError = false
function ns.LogError(where, err)
	local db = ns.db
	if not db then
		return
	end
	local errors = db.errors
	errors[#errors + 1] = { time = time(), version = ns.version, where = tostring(where), message = tostring(err) }
	while #errors > 20 do
		table.remove(errors, 1)
	end
	-- The game shows addon errors only when its "Lua errors" option is on, so
	-- the first one each session is said in chat.
	if not saidError then
		saidError = true
		print(PREFIX .. "ran into an error (" .. Echo(where) .. "): " .. Echo(string.sub(tostring(err), 1, 160))
			.. " |cffffd100/bundle debug|r shows more.")
	end
end

-- Runs fn; a failure is logged and handed to the game's error handler, never rethrown.
function ns.Safe(where, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		pcall(ns.LogError, where, err)
		local handler = geterrorhandler and geterrorhandler()
		if handler then
			pcall(handler, err)
		end
	end
	return ok
end

-- For code that runs many times a second: each distinct error is logged once per
-- session, and only the first one is handed to the game's error handler.
local reported = {}
function ns.ReportOnce(where, err)
	local message = tostring(err)
	if reported[message] then
		return
	end
	reported[message] = true
	pcall(ns.LogError, where, message)
	if not reported.handed then
		reported.handed = true
		local handler = geterrorhandler and geterrorhandler()
		if handler then
			pcall(handler, message)
		end
	end
end

-- The game hides some values from addons ("secret values", mostly in combat and
-- in instances): they may be passed on but not compared, added or tested.
local function IsSecret(value)
	return issecretvalue ~= nil and issecretvalue(value) == true
end
ns.IsSecret = IsSecret

-- A number that can be used, or nil (missing, secret, NaN).
function ns.Plain(value)
	if type(value) ~= "number" or IsSecret(value) or value ~= value then
		return nil
	end
	return value
end

-- A string that can be used, or nil.
function ns.Text(value)
	if type(value) ~= "string" or IsSecret(value) then
		return nil
	end
	return value
end

-- A yes or no that can be used; nil when it is secret or not a boolean.
function ns.Known(value)
	if IsSecret(value) or type(value) ~= "boolean" then
		return nil
	end
	return value
end

-- Calls a game function; nil if it is missing or fails.
function ns.Call(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local result = { pcall(fn, ...) }
	if not result[1] then
		return nil
	end
	return unpack(result, 2, table.maxn(result))
end

-- The game's atlas (a named piece of its art), or nil when this client lacks it.
function ns.AtlasInfo(name)
	local get = C_Texture and C_Texture.GetAtlasInfo
	local info = ns.Call(get, name)
	if type(info) == "table" then
		return info
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

local frame = CreateFrame("Frame")
local handlers = {}

function ns.On(event, fn)
	local list = handlers[event]
	if not list then
		list = {}
		handlers[event] = list
		if not pcall(frame.RegisterEvent, frame, event) then
			pcall(ns.LogError, "register", event)
		end
	end
	list[#list + 1] = fn
end

frame:SetScript("OnEvent", function(_, event, ...)
	local list = handlers[event]
	if list then
		for i = 1, #list do
			ns.Safe(event, list[i], ...)
		end
	end
end)

-- ---------------------------------------------------------------------------
-- Saved data
-- ---------------------------------------------------------------------------
-- MinimapBundleDB (account-wide):
--   settings   enabled, hover, columns, closeDelay, sort
--   minimap    the bundle button: angle (degrees round the minimap), hide
--   excluded   [frame name] = true for buttons left on the minimap
--   manual     [frame name] = true for frames added by hand with /bundle add
--   favorites  [frame name] = true for buttons that come first in the panel
--   order      frame names in the user's own order (used when sort is "custom")
--   characters ["Name - Realm"] = a character's own settings (see "Settings for
--              all characters, or this character only" below)
--   schema     1
--   welcomed   the one-time chat line has been shown
--   errors     the last 20 errors, for /bundle debug

ns.DEFAULTS = {
	enabled = true, -- gather the buttons at all
	hover = true, -- open when the mouse is over the bundle button (otherwise: on click)
	columns = 4, -- buttons per row in the panel
	closeDelay = 0.4, -- seconds the panel stays after the mouse leaves
	sort = "name", -- the order in the panel: one of ns.SORT_MODES
}

-- The smallest and largest each number may be.
ns.LIMITS = {
	columns = { 1, 8 },
	closeDelay = { 0, 5 },
}

-- The order of the buttons in the panel. Favorites come first in all three.
--   name     by name, A to Z
--   reverse  by name, Z to A
--   custom   the user's own order, made by dragging buttons inside the panel
ns.SORT_MODES = { "name", "reverse", "custom" }
ns.SORT_LABELS = { name = "A to Z", reverse = "Z to A", custom = "My own order" }
ns.SORT_SHORT = { name = "A to Z", reverse = "Z to A", custom = "My own" }

local SCHEMA = 1
local DEFAULT_ANGLE = 225 -- the bundle button's place on the minimap's ring, in degrees
local KNOWN = {
	settings = true, minimap = true, excluded = true, manual = true, favorites = true, order = true,
	characters = true, schema = true, welcomed = true, errors = true,
}
local LISTS = { "excluded", "manual", "favorites" }

-- A number that is not NaN or infinite.
local function Finite(value)
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end
ns.Finite = Finite

local function Clamp(key, value)
	local limits = ns.LIMITS[key]
	return math.max(limits[1], math.min(limits[2], value))
end

-- The keys of one set of settings: the shared ones at the top of
-- MinimapBundleDB, or a character's own in MinimapBundleDB.characters.
local PROFILE_KEYS = { "settings", "minimap", "excluded", "manual", "favorites", "order" }

-- One set of settings made sound: every setting there, of the right kind and
-- within its limits; the lists of buttons; the order; the bundle button's place.
local function RepairProfile(p)
	for _, key in ipairs(PROFILE_KEYS) do
		if type(p[key]) ~= "table" then
			p[key] = {}
		end
	end
	local s = p.settings
	for key in pairs(s) do
		if ns.DEFAULTS[key] == nil then
			s[key] = nil
		end
	end
	for key, default in pairs(ns.DEFAULTS) do
		if type(s[key]) ~= type(default) then
			s[key] = default
		end
	end
	-- Numbers: finite and within their limits (buttons per row a whole number).
	s.columns = Finite(s.columns) and math.floor(Clamp("columns", s.columns)) or ns.DEFAULTS.columns
	s.closeDelay = Finite(s.closeDelay) and Clamp("closeDelay", s.closeDelay) or ns.DEFAULTS.closeDelay
	if not ns.SORT_LABELS[s.sort] then
		s.sort = ns.DEFAULTS.sort
	end
	-- The lists of buttons: frame names, each marked true.
	for _, list in ipairs(LISTS) do
		local t = p[list]
		for key, value in pairs(t) do
			if type(key) ~= "string" or key == "" or value ~= true then
				t[key] = nil
			end
		end
	end
	-- The saved order is a plain list of frame names, each of them once.
	local order, seen = {}, {}
	for i = 1, #p.order do
		local key = p.order[i]
		if type(key) == "string" and key ~= "" and not seen[key] then
			seen[key] = true
			order[#order + 1] = key
		end
	end
	p.order = order
	if not Finite(p.minimap.angle) then
		p.minimap.angle = DEFAULT_ANGLE
	end
	p.minimap.angle = p.minimap.angle % 360
	for key in pairs(p.minimap) do
		if key ~= "angle" then
			p.minimap[key] = nil
		end
	end
	p.minimap.hide = false -- the bundle button is the way in; it is never hidden while gathering is on
end

-- A copy of a saved value, tables and all (a character's own settings start as
-- a copy of the shared ones, and must not share tables with them).
local function Copy(value)
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in pairs(value) do
		out[k] = Copy(v)
	end
	return out
end

local function CopyProfile(from, to)
	for _, key in ipairs(PROFILE_KEYS) do
		to[key] = Copy(from[key])
	end
end

-- The characters' own settings: entries named "Name - Realm", each with
--   own       true while that character uses its own settings
--   settings, minimap, excluded, manual, favorites, order   its own (kept
--             when it goes back to the shared ones, for next time)
local CHARACTER_KEYS = { own = true }
for _, key in ipairs(PROFILE_KEYS) do
	CHARACTER_KEYS[key] = true
end

local function RepairCharacters(db)
	if type(db.characters) ~= "table" then
		db.characters = {}
	end
	local characters = db.characters
	for name, entry in pairs(characters) do
		if type(name) ~= "string" or name == "" or type(entry) ~= "table" then
			characters[name] = nil
		else
			for key in pairs(entry) do
				if not CHARACTER_KEYS[key] then
					entry[key] = nil
				end
			end
			entry.own = entry.own == true or nil
			if type(entry.settings) == "table" or entry.own then
				-- Its own settings: in use, or kept. Own, but lost (a damaged
				-- file): it starts again from the shared ones.
				if type(entry.settings) ~= "table" then
					CopyProfile(db, entry)
				end
				RepairProfile(entry)
			else
				for _, key in ipairs(PROFILE_KEYS) do
					entry[key] = nil
				end
			end
			if next(entry) == nil then
				characters[name] = nil
			end
		end
	end
end

local function InitDB()
	if type(MinimapBundleDB) ~= "table" then
		MinimapBundleDB = {}
	end
	local db = MinimapBundleDB
	for key in pairs(db) do
		if not KNOWN[key] then
			db[key] = nil
		end
	end
	if type(db.errors) ~= "table" then
		db.errors = {}
	end
	RepairProfile(db)
	RepairCharacters(db)
	local errors = {}
	for i = 1, #db.errors do
		if type(db.errors[i]) == "table" then
			errors[#errors + 1] = db.errors[i]
		end
	end
	while #errors > 20 do
		table.remove(errors, 1)
	end
	db.errors = errors
	db.welcomed = db.welcomed == true or nil
	db.schema = SCHEMA
	ns.db = db
	ns.UseProfile()
end

-- ---------------------------------------------------------------------------
-- Settings for all characters, or this character only
-- ---------------------------------------------------------------------------
-- The settings at the top of MinimapBundleDB (settings, minimap, excluded,
-- manual, favorites, order) are shared by every character on the account. A
-- character can have its own instead, in MinimapBundleDB.characters["Name -
-- Realm"]. The first time it takes them, they start as a copy of the shared
-- ones, so nothing changes until something is changed; going back to the
-- shared ones keeps its own for next time. ns.profile is the set in use
-- (MinimapBundleDB itself, or the character's entry), and ns.settings its
-- settings.

-- This character's name and realm ("Name - Realm"), or nil while the game has
-- not said them yet.
local function CharacterKey()
	local name = ns.Text(ns.Call(UnitName, "player"))
	local realm = ns.Text(ns.Call(GetRealmName))
	if not name or name == "" or not realm or realm == "" then
		return nil
	end
	return name .. " - " .. realm
end

-- Points ns.profile and ns.settings at the settings in use, and the bundle
-- button at its place in them.
function ns.UseProfile()
	local db = ns.db
	ns.character = ns.character or CharacterKey()
	local entry = ns.character and db.characters[ns.character]
	if entry and entry.own and type(entry.settings) == "table" then
		ns.profile = entry
	else
		ns.profile = db
	end
	ns.settings = ns.profile.settings
	local button = ns.button
	if button then
		button.settings = ns.profile.minimap
		button:SetShown(ns.settings.enabled)
		if ns.settings.enabled then
			ns.MinimapButton.Place(button)
		end
	end
end

-- Whether this character uses its own settings.
function ns.OwnSettings()
	return ns.profile ~= nil and ns.profile ~= ns.db
end

-- How many characters have their own settings in use (for /bundle debug).
function ns.CountOwnSettings()
	local n = 0
	for _, entry in pairs(ns.db.characters) do
		if entry.own then
			n = n + 1
		end
	end
	return n
end

-- Settings for all characters (own false) or this character only (own true).
-- The first time a character takes its own, they start as a copy of the
-- shared ones; going back keeps its own for next time. The buttons are then
-- gathered, left out and ordered as the settings in use say. False while the
-- game has not said the character's name.
function ns.SetOwnSettings(own)
	ns.character = ns.character or CharacterKey()
	local key = ns.character
	if not key then
		return false
	end
	local characters = ns.db.characters
	local entry = characters[key]
	if own then
		if not entry then
			entry = {}
			characters[key] = entry
		end
		if type(entry.settings) ~= "table" then
			CopyProfile(ns.db, entry)
		end
		entry.own = true
	elseif entry then
		entry.own = nil
	end
	ns.UseProfile()
	if not ns.settings.enabled then
		ns.Popup.Close(true)
	end
	ns.Collector.Scan() -- frames this character added by hand
	ns.Collector.Sort()
	ns.Collector.Apply()
	ns.Options.Refresh()
	return true
end

-- ---------------------------------------------------------------------------
-- The bundle button
-- ---------------------------------------------------------------------------

-- MinimapBundle's own icon, painted by tests/make_textures.py in the style of
-- the game's icons: a brass ring (the minimap) with three round buttons gathered
-- on the land inside it. Addon list, bundle button, window.
local MEDIA = "Interface\\AddOns\\" .. ADDON_NAME .. "\\Media\\"
ns.ICON = MEDIA .. "MinimapBundle"

-- The minimap button's ring art (the game's tracking border) does not have its
-- ring in the middle of the picture: the game's own frames put the icon 31%
-- across and 30% down it (the group loot spec ring, the help plate ring, the
-- world map's tracking pins). The shared button centres the icon on the button,
-- a little below the ring's middle. So the icon goes to the ring's middle,
-- cut round like the ring's opening.
local RING_X, RING_Y = 0.3125, 0.297
local ROUND_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
ns.RING_X, ns.RING_Y = RING_X, RING_Y

local function FitIcon(button)
	local icon, border = button.icon, button.border
	local size = border and ns.Plain(border:GetWidth())
	if not icon or not size or size <= 0 then
		return
	end
	icon:ClearAllPoints()
	icon:SetPoint("CENTER", button, "TOPLEFT", size * RING_X, -size * RING_Y)
	icon:SetTexCoord(0.03, 0.97, 0.03, 0.97)
	if type(button.CreateMaskTexture) == "function" and type(icon.AddMaskTexture) == "function" then
		local mask = button:CreateMaskTexture()
		mask:SetTexture(ROUND_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		mask:SetAllPoints(icon)
		icon:AddMaskTexture(mask)
		button.iconMask = mask
	end
end

-- The button glows (its highlight stays on) while the panel is open.
function ns.SetButtonLit(lit)
	local button = ns.button
	if not button or button.dragging then
		return
	end
	if lit then
		button:LockHighlight()
	else
		button:UnlockHighlight()
	end
end

local function CreateButton()
	ns.button = ns.MinimapButton.Create({
		name = ns.BUTTON_NAME,
		label = ns.title,
		settings = ns.profile.minimap,
		defaultAngle = DEFAULT_ANGLE,
		icon = ns.ICON,
		onClick = function(mouseButton)
			if mouseButton == "RightButton" then
				ns.Options.Toggle()
			else
				ns.Popup.TogglePinned()
			end
		end,
		onEnter = function()
			ns.Popup.OnButtonEnter()
		end,
		onLeave = function()
			GameTooltip:Hide()
		end,
		onDragStart = function()
			ns.Popup.Close(true)
		end,
	})
	ns.Safe("bundle button", FitIcon, ns.button)
	ns.button:SetShown(ns.settings.enabled)
end

-- ---------------------------------------------------------------------------
-- The favorite star
-- ---------------------------------------------------------------------------
-- The game's own star (the one the auction house marks favorites with). On a
-- client without that art, a gold dot stands in for it.

local STAR_ON, STAR_OFF = "auctionhouse-icon-favorite", "auctionhouse-icon-favorite-off"
ns.STAR_OFF = STAR_OFF

local hasStarArt

function ns.HasStarArt()
	if hasStarArt == nil then
		hasStarArt = ns.AtlasInfo(STAR_ON) ~= nil and ns.AtlasInfo(STAR_OFF) ~= nil
	end
	return hasStarArt
end

-- Draws the star on a texture: gold when filled, a faint outline otherwise.
function ns.DrawStar(texture, filled, size)
	if ns.HasStarArt() then
		texture:SetSize(size, size)
		texture:SetAtlas(filled and STAR_ON or STAR_OFF)
	else
		local dot = math.floor(size / 2)
		texture:SetSize(dot, dot)
		if filled then
			texture:SetColorTexture(1, 0.82, 0, 1)
		else
			texture:SetColorTexture(0.5, 0.5, 0.5, 1)
		end
	end
end

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------
-- Every change goes through here: saved, applied at once, and the panel and
-- the settings window updated. The slash command and the window use the same
-- setters.

local started = false
local scanQueued = false

-- Looks for new buttons a little later; several requests fold into one.
function ns.QueueScan(delay)
	if not started or scanQueued then
		return
	end
	scanQueued = true
	C_Timer.After(delay or 0.5, function()
		scanQueued = false
		ns.Safe("scan", ns.Collector.Scan)
	end)
end

-- Turns the whole thing on or off. Off puts every button back where it was.
function ns.SetEnabled(enabled)
	ns.settings.enabled = enabled and true or false
	if ns.button then
		ns.button:SetShown(ns.settings.enabled)
		if ns.settings.enabled then
			ns.MinimapButton.Place(ns.button)
		end
	end
	if not ns.settings.enabled then
		ns.Popup.Close(true)
	end
	ns.Collector.Scan()
	ns.Options.Refresh()
end

-- Opens the panel by pointing at the bundle button (true), or only by clicking it.
function ns.SetHover(hover)
	ns.settings.hover = hover and true or false
	ns.Options.Refresh()
end

-- Leaves one button on the minimap (excluded) or takes it into the bundle.
function ns.SetExcluded(key, excluded)
	if type(key) ~= "string" then
		return false
	end
	ns.profile.excluded[key] = excluded and true or nil
	ns.Collector.Apply()
	ns.Options.Refresh()
	return true
end

-- Buttons per row: a whole number from 1 to 8. Returns false for anything else
-- (NaN, infinite, a secret value).
function ns.SetColumns(columns)
	columns = ns.Plain(columns)
	if not Finite(columns) then
		return false
	end
	ns.settings.columns = math.floor(Clamp("columns", columns) + 0.5)
	ns.Popup.Refresh()
	ns.Options.Refresh()
	return true
end

-- Chooses the order of the panel: one of ns.SORT_MODES. Returns false for anything else.
function ns.SetSort(mode)
	if not ns.SORT_LABELS[mode] then
		return false
	end
	ns.settings.sort = mode
	ns.Collector.Sort()
	ns.Popup.Refresh()
	ns.Options.Refresh()
	return true
end

-- Makes a button a favorite (it comes first in the panel, with a star) or an
-- ordinary one again.
function ns.SetFavorite(key, favorite)
	if type(key) ~= "string" then
		return false
	end
	ns.profile.favorites[key] = favorite and true or nil
	ns.Collector.Sort()
	ns.Popup.Refresh()
	ns.Options.Refresh()
	return true
end

-- Puts a button at a place in the order (1 is first). From then on the panel
-- is in the user's own order. Returns true if anything moved.
function ns.MoveButton(key, place)
	local entry = ns.Collector.Get(key)
	if not entry or not ns.Collector.MoveTo(entry, place) then
		return false
	end
	ns.Popup.Refresh()
	ns.Options.Refresh()
	return true
end

-- The bundle button's place round the minimap, as the player sees it: degrees
-- clockwise from the top, like a clock's hand (0 at the top, 90 on the right,
-- 180 at the bottom, 270 on the left). The saved angle is the shared button's
-- own: counter-clockwise from the right, so 0 at the top is 90 saved.
function ns.GetPlace()
	return (90 - ns.profile.minimap.angle) % 360
end

-- The eight ways round the minimap, from the top, clockwise.
ns.PLACE_WORDS = { "top", "top right", "right", "bottom right", "bottom", "bottom left", "left", "top left" }

-- Which of the eight a place is nearest.
function ns.PlaceWord(place)
	return ns.PLACE_WORDS[math.floor(((place % 360) + 22.5) / 45) % 8 + 1]
end

-- Puts the bundle button at a place round the minimap (see GetPlace). Returns
-- false for anything that is not a plain, finite number.
function ns.SetPlace(place)
	place = ns.Plain(place)
	if not Finite(place) then
		return false
	end
	ns.profile.minimap.angle = (90 - place) % 360
	if ns.button then
		ns.MinimapButton.Place(ns.button)
	end
	ns.Popup.Refresh()
	ns.Options.Refresh()
	return true
end

-- The settings back to how they came, and the bundle button back in its first
-- place. The lists stay: favorites, the user's own order, the buttons left on
-- the minimap and the frames added by hand. Only the settings in use: this
-- character's own, or the shared ones.
function ns.ResetSettings()
	for key, default in pairs(ns.DEFAULTS) do
		ns.settings[key] = default
	end
	ns.profile.minimap.angle = DEFAULT_ANGLE
	ns.SetEnabled(true)
	ns.Collector.Sort()
	ns.Popup.Refresh()
	ns.Options.Refresh()
end

-- How many buttons are where: in the bundle, hidden there by their own addon,
-- left on the minimap.
function ns.Counts()
	local inBundle, hidden, left = 0, 0, 0
	local entries = ns.Collector.Entries()
	for i = 1, #entries do
		local entry = entries[i]
		if not entry.collected then
			left = left + 1
		elseif entry.frame:IsShown() then
			inBundle = inBundle + 1
		else
			hidden = hidden + 1
		end
	end
	return inBundle, hidden, left
end

-- ---------------------------------------------------------------------------
-- Start-up and rescans
-- ---------------------------------------------------------------------------

ns.On("ADDON_LOADED", function(name)
	if name == ADDON_NAME then
		InitDB()
	else
		ns.QueueScan(0.5) -- an addon that loads later may bring a button
	end
end)

ns.On("PLAYER_LOGIN", function()
	if not ns.db then
		InitDB()
	elseif not ns.character then
		ns.UseProfile() -- the character's name was not known yet when the settings were read
	end
	CreateButton()
	ns.Popup.Create()
	started = true
	if not ns.character then
		-- The game had not said the character's name yet: it is asked again
		-- every 2 seconds for a minute, and its own settings (if it has them)
		-- taken once it answers.
		local tries = 0
		local function Ask()
			tries = tries + 1
			ns.UseProfile()
			if ns.character then
				if ns.OwnSettings() then
					ns.SetOwnSettings(true) -- gathers, leaves out and orders as its own say
				end
			elseif tries < 30 then
				C_Timer.After(2, function()
					ns.Safe("character", Ask)
				end)
			end
		end
		C_Timer.After(2, function()
			ns.Safe("character", Ask)
		end)
	end
	if not ns.db.welcomed then
		-- Once: the other buttons have just left the minimap, so say where they went.
		ns.db.welcomed = true
		C_Timer.After(5, function()
			if ns.settings.enabled then
				ns.Print("your addons' minimap buttons are now behind the MinimapBundle button on the minimap. Point at it to open them, |cffffd100click|r it to keep them open, |cffffd100right-click|r it (or type |cffffd100/bundle|r) for settings.")
			end
		end)
	end
	-- Addons make their buttons at different moments around login, so look a few times.
	for _, delay in ipairs({ 0, 1, 3, 8 }) do
		C_Timer.After(delay, function()
			ns.Safe("scan", ns.Collector.Scan)
		end)
	end
end)

ns.On("PLAYER_ENTERING_WORLD", function()
	ns.QueueScan(1)
end)

-- ---------------------------------------------------------------------------
-- Slash command
-- ---------------------------------------------------------------------------

local function OnOff(value)
	return value and "|cff40ff40on|r" or "|cffff4040off|r"
end
ns.OnOff = OnOff

local function Plural(n, word)
	return n .. " " .. word .. (n == 1 and "" or "s")
end
ns.Plural = Plural

local function Y(text)
	return "|cffffd100" .. text .. "|r"
end

-- "The bundle button is at the bottom left of the minimap (225)".
local function PlaceText()
	local place = math.floor(ns.GetPlace() + 0.5) % 360
	return "The bundle button is at the " .. ns.PlaceWord(place) .. " of the minimap (" .. place .. ")"
end

-- What may be typed after /bundle place besides a number: the eight ways round
-- the minimap, with or without a space or a dash.
local PLACE_NAMES = {}
for i, word in ipairs(ns.PLACE_WORDS) do
	PLACE_NAMES[string.gsub(word, " ", "")] = (i - 1) * 45
end

local function PrintHelp()
	ns.Print("version " .. ns.version .. ". Commands (" .. Y("/bundle") .. " or " .. Y("/minimapbundle") .. "):")
	print("  " .. Y("/bundle") .. " - the settings window (also: right-click the bundle button)")
	print("  " .. Y("/bundle list") .. " - every minimap button it knows about, and where each one is")
	print("  " .. Y("/bundle on") .. ", " .. Y("off") .. " - gather the buttons, or put them all back on the minimap")
	print("  " .. Y("/bundle hover on") .. ", " .. Y("off") .. " - open by pointing at the bundle button, or only by clicking it")
	print("  " .. Y("/bundle columns <1 to 8>") .. " - buttons per row")
	print("  " .. Y("/bundle sort name") .. ", " .. Y("reverse") .. " or " .. Y("custom") .. " - the order: A to Z, Z to A, or your own (drag buttons inside the panel)")
	print("  " .. Y("/bundle place <0 to 359>") .. " or " .. Y("top") .. ", " .. Y("right") .. ", " .. Y("bottom left") .. " and so on - where the bundle button sits round the minimap, in degrees clockwise from the top (you can also drag it)")
	print("  " .. Y("/bundle favorite <button>") .. ", " .. Y("unfavorite <button>") .. " - favorites come first, marked with a star")
	print("  " .. Y("/bundle move <button> <place>") .. " - put a button at a place in the order (1 is first)")
	print("  " .. Y("/bundle leave <button>") .. ", " .. Y("take <button>") .. " - leave a button on the minimap, or take it back into the bundle")
	print("  " .. Y("/bundle add <frame name>") .. ", " .. Y("remove <frame name>") .. " - take in a button it does not find by itself, or stop")
	print("  " .. Y("/bundle profile all") .. " or " .. Y("character") .. " - settings shared by all your characters, or this character's own")
	print("  " .. Y("/bundle status") .. ", " .. Y("/bundle reset") .. " (settings back to how they came), " .. Y("/bundle debug") .. " (what to send when something is wrong)")
end

local function PrintList()
	local entries = ns.Collector.Entries()
	ns.Print(Plural(#entries, "minimap button") .. " found. Order: " .. ns.SORT_LABELS[ns.settings.sort] .. ".")
	for i = 1, #entries do
		local entry = entries[i]
		local where
		if entry.broken then
			where = "on the minimap (it could not be moved: " .. Y("/bundle debug") .. " says why)"
		elseif not entry.collected then
			where = "on the minimap" .. (ns.profile.excluded[entry.key] and " (left out)" or "")
		elseif entry.frame:IsShown() then
			where = "in the bundle"
		else
			where = "in the bundle, hidden by its own addon"
		end
		if ns.profile.favorites[entry.key] then
			where = where .. ", " .. Y("favorite")
		end
		print(string.format("  %d. %s |cff999999(%s)|r - %s", i, Echo(entry.label), Echo(entry.key), where))
	end
end

-- Whose settings are in use, in one line.
local function ProfileLine()
	if ns.OwnSettings() then
		return "Settings: this character's own (" .. Echo(ns.character) .. ")."
	end
	return "Settings: shared by all characters."
end

-- /bundle profile: the words for "all characters" (false) and "this character" (true).
local PROFILE_WORDS = {
	all = false, allcharacters = false, shared = false, account = false, everyone = false,
	character = true, thischaracter = true, char = true, me = true, own = true, mine = true,
}

local function HandleProfile(rest)
	local own = PROFILE_WORDS[string.lower(string.gsub(rest or "", "[%s%-_]", ""))]
	if own == nil then
		ns.Print(ProfileLine() .. " Use " .. Y("/bundle profile character") .. " to give this character its own, or "
			.. Y("/bundle profile all") .. " to share them with all your characters.")
		return
	end
	local had = ns.OwnSettings()
	if not ns.SetOwnSettings(own) then
		ns.Print("the game has not said this character's name yet. Try again in a moment.")
		return
	end
	if own then
		ns.Print("this character (" .. Echo(ns.character) .. ") has its own settings" .. (had and "" or ", starting from the shared ones")
			.. ". Changes now leave your other characters alone; " .. Y("/bundle profile all") .. " goes back to the shared ones.")
	else
		ns.Print("this character uses the settings shared by all characters" .. (had and (". Its own are kept for "
			.. Y("/bundle profile character") .. ".") or "."))
	end
end

local function PrintStatus()
	local inBundle, hidden, left = ns.Counts()
	ns.Print("version " .. ns.version .. ". Gathering " .. OnOff(ns.settings.enabled) .. ", open by pointing " .. OnOff(ns.settings.hover)
		.. ", " .. ns.settings.columns .. " per row, order " .. ns.SORT_LABELS[ns.settings.sort] .. ". " .. PlaceText() .. ".")
	print("  " .. ProfileLine() .. " (" .. Y("/bundle profile") .. ")")
	print("  " .. Plural(inBundle, "button") .. " in the bundle" .. (hidden > 0 and (", " .. hidden .. " hidden by its own addon") or "")
		.. ", " .. left .. " on the minimap. " .. (ns.Popup.IsOpen() and ("The panel is open" .. (ns.Popup.IsPinned() and " (kept open)." or ".")) or "The panel is closed."))
end

local function PrintDebug()
	local inBundle, hidden, left = ns.Counts()
	ns.Print("debug, version " .. ns.version .. ". Gathering " .. OnOff(ns.settings.enabled) .. "; " .. inBundle .. " in, "
		.. hidden .. " hidden, " .. left .. " on the minimap; LibDBIcon " .. (ns.Collector.HasLibrary() and "found" or "not found") .. ".")
	print(string.format("  %s Character: %s; %d with their own settings.", ProfileLine(), Echo(ns.character or "not known yet"),
		ns.CountOwnSettings()))
	local entries = ns.Collector.Entries()
	for i = 1, #entries do
		local entry = entries[i]
		local parent = ns.Call(entry.frame.GetParent, entry.frame)
		local parentName = parent and ns.Text(ns.Call(parent.GetName, parent)) or "?"
		print(string.format("  %s: %s, parent %s, shown %s%s%s", Echo(entry.key), entry.collected and "in" or "out",
			Echo(parentName), tostring(ns.Known(ns.Call(entry.frame.IsShown, entry.frame))),
			entry.libName and ", LibDBIcon" or "", ns.profile.manual[entry.key] and ", added by hand" or "")
			.. (entry.broken and ", could not be moved" or ""))
	end
	local errors = ns.db.errors
	if #errors == 0 then
		print("  No errors logged.")
	else
		print("  Last errors (newest last):")
		for i = math.max(1, #errors - 4), #errors do
			local e = errors[i]
			print("  " .. Echo(e.where) .. " (" .. Echo(e.version) .. "): " .. Echo(string.sub(tostring(e.message), 1, 200)))
		end
	end
end

-- What may be typed after /bundle sort.
local SORT_WORDS = {
	name = "name", az = "name", ["a-z"] = "name",
	reverse = "reverse", za = "reverse", ["z-a"] = "reverse",
	custom = "custom", mine = "custom", own = "custom",
}

-- The button a command names: by frame name, by label, or by part of either.
-- Says what is wrong and returns nil when there is no such button or several.
local function FindButton(text, command)
	if text == "" then
		ns.Print("say which button, for example " .. Y("/bundle " .. command .. " DBM") .. ". " .. Y("/bundle list") .. " shows their names.")
		return nil
	end
	local entry, candidates = ns.Collector.Find(text)
	if entry then
		return entry
	end
	if candidates and #candidates > 1 then
		local names = {}
		for i = 1, math.min(#candidates, 6) do
			names[i] = Echo(candidates[i].label)
		end
		ns.Print("\"" .. Echo(text) .. "\" could be " .. table.concat(names, ", ") .. (#candidates > 6 and ", ..." or "") .. ". Type more of the name.")
	else
		ns.Print("there is no button called \"" .. Echo(text) .. "\". " .. Y("/bundle list") .. " shows their names.")
	end
	return nil
end

-- Why /bundle add refused a frame, in words.
local REFUSED = {
	missing = "there is no frame called \"%s\" (names are case-sensitive). " .. Y("/bundle list") .. " shows the buttons it found.",
	self = "\"%s\" is MinimapBundle's own button.",
	game = "\"%s\" is part of the game's own minimap or screen, so it is left alone.",
	protected = "\"%s\" is one of the game's protected frames: addons may not move it.",
	forbidden = "\"%s\" may not be touched by addons.",
	inside = "\"%s\" holds the panel itself, so it cannot go into it.",
	kind = "\"%s\" is not a frame.",
}

local function HandleSlash(msg)
	if not ns.db or not started then
		return
	end
	msg = strtrim(msg or "")
	local command, rest = string.match(msg, "^(%S*)%s*(.-)$")
	command = string.lower(command)

	if command == "" or command == "options" or command == "config" or command == "settings" then
		ns.Options.Toggle()
	elseif command == "help" or command == "?" then
		PrintHelp()
	elseif command == "list" then
		ns.Collector.Scan()
		PrintList()
	elseif command == "status" then
		PrintStatus()
	elseif command == "debug" then
		ns.Collector.Scan()
		PrintDebug()
	elseif command == "on" or command == "off" then
		ns.SetEnabled(command == "on")
		ns.Print(command == "on" and "gathering minimap buttons." or "off: every button is back on the minimap. " .. Y("/bundle on") .. " gathers them again.")
	elseif command == "hover" then
		local value = string.lower(rest)
		if value ~= "on" and value ~= "off" then
			ns.Print("open by pointing is " .. OnOff(ns.settings.hover) .. ". Use " .. Y("/bundle hover on") .. " or " .. Y("off") .. ".")
			return
		end
		ns.SetHover(value == "on")
		ns.Print("open by pointing: " .. OnOff(ns.settings.hover) .. (ns.settings.hover and "." or ". Click the bundle button to open it."))
	elseif command == "columns" or command == "rows" then
		local value = tonumber(rest)
		if not Finite(value) or value < 1 or value > 8 then
			ns.Print("buttons per row is " .. ns.settings.columns .. ". Give a number from 1 to 8, for example " .. Y("/bundle columns 4") .. ".")
			return
		end
		ns.SetColumns(value)
		ns.Print("buttons per row: " .. ns.settings.columns .. ".")
	elseif command == "sort" or command == "order" then
		local mode = SORT_WORDS[string.lower(rest)]
		if not mode then
			ns.Print("the order is " .. ns.SORT_LABELS[ns.settings.sort] .. ". Use " .. Y("/bundle sort name") .. " (A to Z), " .. Y("reverse") .. " (Z to A) or " .. Y("custom") .. " (your own).")
			return
		end
		ns.SetSort(mode)
		ns.Print("order: " .. ns.SORT_LABELS[mode] .. (mode == "custom" and ". Drag a button inside the panel to move it." or "."))
	elseif command == "place" or command == "position" or command == "angle" then
		local word = string.gsub(string.lower(rest), "[%s%-]", "")
		local place = PLACE_NAMES[word] or tonumber(rest)
		if not Finite(place) or place < 0 or place > 360 then
			ns.Print(PlaceText() .. ". Give a number from 0 to 359 (clockwise from the top: 0 top, 90 right, 180 bottom, 270 left), or a word, for example "
				.. Y("/bundle place 45") .. " or " .. Y("/bundle place top right") .. ".")
			return
		end
		ns.SetPlace(place)
		ns.Print(PlaceText() .. ".")
	elseif command == "favorite" or command == "fav" or command == "unfavorite" or command == "unfav" then
		local favorite = (command == "favorite" or command == "fav")
		local entry = FindButton(rest, command)
		if not entry then
			return
		end
		ns.SetFavorite(entry.key, favorite)
		ns.Print(Echo(entry.label) .. (favorite and " is a favorite: it comes first in the panel." or " is no longer a favorite."))
	elseif command == "leave" or command == "take" then
		local entry = FindButton(rest, command)
		if not entry then
			return
		end
		ns.SetExcluded(entry.key, command == "leave")
		ns.Print(Echo(entry.label) .. (command == "leave" and " stays on the minimap." or " goes into the bundle."))
	elseif command == "move" then
		local name, place = string.match(rest, "^(.-)%s+(%d+)$")
		place = tonumber(place)
		if not name or name == "" or not place then
			ns.Print("give the button and its new place, for example " .. Y("/bundle move DBM 1") .. ". " .. Y("/bundle list") .. " shows the order.")
			return
		end
		local entry = FindButton(name, command)
		if not entry then
			return
		end
		local count = #ns.Collector.Entries()
		if place < 1 or place > count then
			ns.Print("give a place from 1 to " .. count .. ".")
			return
		end
		ns.MoveButton(entry.key, place)
		local now = ns.Collector.IndexOf(entry)
		local note = ""
		if now ~= place then
			note = ns.profile.favorites[entry.key] and " (favorites stay together at the front)" or " (favorites come first)"
		end
		ns.Print(Echo(entry.label) .. " is number " .. now .. " of " .. count .. note .. ". Order: " .. ns.SORT_LABELS[ns.settings.sort] .. ".")
	elseif command == "add" or command == "remove" then
		if rest == "" then
			ns.Print("give the frame's name, for example " .. Y("/bundle " .. command .. " SomeAddonMinimapButton") .. ".")
			return
		end
		if command == "add" then
			local ok, why = ns.Collector.AddByName(rest)
			if not ok then
				ns.Print(string.format(REFUSED[why] or REFUSED.missing, Echo(rest)))
				return
			end
			ns.Print("\"" .. Echo(rest) .. "\" added to the bundle.")
		else
			if not ns.Collector.RemoveByName(rest) then
				ns.Print("there is no button called \"" .. Echo(rest) .. "\" (frame names are case-sensitive). " .. Y("/bundle list") .. " shows them.")
				return
			end
			ns.Print("\"" .. Echo(rest) .. "\" is left on the minimap. " .. Y("/bundle take " .. Echo(rest)) .. " takes it back.")
		end
		ns.Options.Refresh()
	elseif command == "profile" or command == "profiles" then
		HandleProfile(rest)
	elseif command == "reset" then
		ns.ResetSettings()
		ns.Print("settings back to how they came, and the bundle button back in its first place. Your favorites, your own order and the buttons you left on the minimap are kept."
			.. (ns.OwnSettings() and " (This character's own settings; the shared ones are as they were.)" or ""))
	else
		ns.Print("unknown command \"" .. Echo(command) .. "\".")
		PrintHelp()
	end
end

SLASH_MINIMAPBUNDLE1 = "/bundle"
SLASH_MINIMAPBUNDLE2 = "/minimapbundle"
SlashCmdList["MINIMAPBUNDLE"] = function(msg)
	ns.Safe("slash", HandleSlash, msg)
end
