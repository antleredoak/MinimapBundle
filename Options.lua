-- SPDX-License-Identifier: MIT
-- MinimapBundle
-- The settings window, in the game's own style: a portrait frame with the icon
-- in its corner. Open it by right-clicking the bundle button or with /bundle.
--
--   above the inset  the switch, "Gathering: ON" or "OFF"; "Settings for": all
--                    characters, or this character only; and the version
--   Panel            "Open on mouse-over", "Buttons per row", "Order"
--   Bundle button    "Place on the minimap": where the bundle button sits round
--                    the minimap (it can also be dragged there)
--   Buttons          one row per minimap button found, in the panel's order, in
--                    two columns: a star (a favorite comes first in the panel), a
--                    tick box (ticked: in the bundle; unticked: stays on the
--                    minimap) and its name
--   the bottom bar   what is going on now, and "Scan again"
--
-- Explanations are in the tooltips. It is built from the game's newer templates
-- (portrait frame, minimal tick boxes, the minimal slider and the dropdown)
-- where this client has them, and from the older ones where it does not, so it
-- always opens.

local _, ns = ...

local Options = {}
ns.Options = Options

local WIDTH = 500 -- (470 before 1.2.0; wider for "Settings for" above the inset)
local INSET_TOP, INSET_BOTTOM = 60, 26 -- the inset's place in the window (ButtonFrameTemplate)
-- The icon in the window's portrait: left, right, top, bottom. The opening (x 2
-- to 60, y 0 to 58 of the 62 px picture) shows the icon from 3% to 97%.
local PORTRAIT_COORDS = { 0.03 - 2 * 0.94 / 58, 0.03 + 60 * 0.94 / 58, 0.03, 0.03 + 62 * 0.94 / 58 }
local LABEL_X, CONTROL_X = 14, 236 -- a setting's name, and its control
local ROW = 27 -- a setting's row
local PANEL_TOP = 40 -- the first setting, under the "Panel" title
local LIST_ROW = 24 -- a button's row in the list
local LIST_GAP = 8 -- between the settings and the "Buttons" title
local COLUMN_LEFT, COLUMN_GAP = 10, 6 -- the list's two columns in the inset
local STAR, BOX = 16, 22
local SLIDER_WIDTH, DROPDOWN_WIDTH = 170, 130
local PLACE_WIDTH = 120 -- narrower: its value is a word ("Bottom right")
local PROFILE_WIDTH = 130 -- "Settings for": All characters, This character
local PLACE_STEPS = 359 -- whole degrees, 0 to 359
local NOTE_SECONDS = 4 -- how long "Found 2 new buttons" stays in the status line
local WHITE = { 1, 1, 1 }
local GREY = { 0.5, 0.5, 0.5 }

local panel, inset, buildError
local rows = {} -- every row with a tooltip, for the hover highlight
local listRows = {} -- the buttons' rows, reused
local controls = {} -- [key] = control; control.refresh(control) shows the setting
local texts = {} -- [key] = font string
local buttons = {} -- [name] = button
local listTop, columnWidth = 0, 0
local masterText, statusText, countText, emptyText, versionText
local hovered, sinceHover, sinceStatus = nil, 0, 0
local note, noteUntil -- a short note in the status line, and until when
local refreshing = false

-- Which of the game's newer templates this client had (for tests and diagnosis).
Options.modern = {}

local function ClickSound()
	if SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
		pcall(PlaySound, SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	end
end

local function HasAtlas(name)
	return ns.AtlasInfo(name) ~= nil
end

-- A frame from one of the game's templates, or nil when this client does not have it.
local function TryFrame(kind, name, parent, template)
	local ok, made = pcall(CreateFrame, kind, name, parent, template)
	if ok and type(made) == "table" then
		return made
	end
	return nil
end

local function Color(fontString, c)
	fontString:SetTextColor(c[1], c[2], c[3])
end

local function HideTooltip(self)
	if GameTooltip:IsOwned(self) then
		GameTooltip:Hide()
	end
end

-- ---------------------------------------------------------------------------
-- Tick boxes
-- ---------------------------------------------------------------------------

-- The game's minimal tick box (as in its Settings panel), or the older one. The
-- minimal one draws its own tick, shown from the setting itself, so the tick
-- always matches what is saved.
local function NewCheckbox(parent, size)
	local check
	if HasAtlas("checkbox-minimal") and HasAtlas("checkmark-minimal") then
		check = CreateFrame("CheckButton", nil, parent)
		check:SetSize(size, size)
		check:SetNormalAtlas("checkbox-minimal")
		check:SetPushedAtlas("checkbox-minimal")
		local mark = check:CreateTexture(nil, "OVERLAY")
		mark:SetAtlas("checkmark-minimal")
		mark:SetAllPoints(check)
		mark:Hide()
		check.mark = mark
		Options.modern.checkbox = true
	else
		check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
		check:SetSize(size, size)
		if check.Text then
			check.Text:SetText("")
		end
	end
	return check
end

local function ShowTick(check, value)
	check:SetChecked(value == true)
	if check.mark then
		check.mark:SetShown(value == true)
	end
end

-- A tick box: get() gives its state, set(value) changes it; after a click it
-- shows what was saved, whatever happened.
local function Checkbox(parent, key, size, get, set)
	local check = NewCheckbox(parent, size)
	check.key = key
	check.get, check.set = get, set
	check:SetScript("OnClick", function(self)
		ClickSound()
		local value = self.get() ~= true
		ShowTick(self, value)
		ns.Safe("options", self.set, value)
		ShowTick(self, self.get())
	end)
	check.refresh = function(self)
		ShowTick(self, self.get())
	end
	controls[key] = check
	return check
end

-- ---------------------------------------------------------------------------
-- Rows: lit while the mouse is on them, with their tooltip; a click on a name
-- clicks its box
-- ---------------------------------------------------------------------------

local function NewRow(parent, height, title, tooltip)
	local row = CreateFrame("Frame", nil, parent)
	row:SetHeight(height)
	row.hover = row:CreateTexture(nil, "BACKGROUND")
	row.hover:SetAllPoints(row)
	row.hover:SetColorTexture(1, 1, 1, 0.07)
	row.hover:Hide()
	row.title, row.tooltip = title, tooltip
	row:EnableMouse(true)
	row:SetScript("OnMouseUp", function(self, mouseButton)
		if mouseButton == "LeftButton" and self.check and self.check:IsEnabled() then
			self.check:Click()
		end
	end)
	rows[#rows + 1] = row
	return row
end

-- A setting: its name in gold on the left, its control at CONTROL_X.
local function SettingRow(y, key, title, tooltip)
	local row = NewRow(inset, ROW, title, tooltip)
	row:SetPoint("TOPLEFT", inset, "TOPLEFT", 6, y)
	row:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -6, y)
	row.text = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	row.text:SetPoint("LEFT", row, "LEFT", LABEL_X - 6, 0)
	row.text:SetJustifyH("LEFT")
	row.text:SetText(title)
	texts[key] = row.text
	return row
end

-- A section's title, with the game's divider under it.
local function Section(y, title)
	local text = inset:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
	text:SetPoint("TOPLEFT", inset, "TOPLEFT", LABEL_X, y)
	text:SetText(title)
	local divider = inset:CreateTexture(nil, "ARTWORK")
	if HasAtlas("Options_HorizontalDivider") then
		divider:SetAtlas("Options_HorizontalDivider", true)
	else
		divider:SetColorTexture(1, 0.82, 0, 0.25)
		divider:SetHeight(1)
	end
	divider:SetPoint("TOPLEFT", inset, "TOPLEFT", 10, y - 24)
	divider:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -10, y - 24)
	return text
end

-- ---------------------------------------------------------------------------
-- The controls of the Panel section
-- ---------------------------------------------------------------------------

-- Buttons per row: the game's minimal slider with the number on its right, or
-- the older slider.
local function ColumnsControl(parent)
	local slider = TryFrame("Frame", nil, parent, "MinimalSliderWithSteppersTemplate")
	local mixin = MinimalSliderWithSteppersMixin
	if slider and mixin and type(slider.Init) == "function" and type(slider.RegisterCallback) == "function" then
		Options.modern.slider = true
		slider:SetSize(SLIDER_WIDTH, 20)
		local limits = ns.LIMITS.columns
		slider:Init(ns.settings.columns, limits[1], limits[2], limits[2] - limits[1], {
			[mixin.Label.Right] = function(value)
				return tostring(math.floor(value + 0.5))
			end,
		})
		slider:RegisterCallback(mixin.Event.OnValueChanged, function(_, value)
			value = math.floor(value + 0.5)
			if not refreshing and ns.settings.columns ~= value then
				ns.Safe("options", ns.SetColumns, value)
			end
		end, slider)
		-- The game's slider-with-steppers has no GetValue of its own; its Slider has.
		slider.refresh = function(self)
			if math.floor(self.Slider:GetValue() + 0.5) ~= ns.settings.columns then
				self:SetValue(ns.settings.columns)
			end
		end
	else
		if slider then
			slider:Hide()
		end
		slider = CreateFrame("Slider", nil, parent, "UISliderTemplateWithLabels")
		slider:SetSize(SLIDER_WIDTH - 24, 17)
		local limits = ns.LIMITS.columns
		slider:SetMinMaxValues(limits[1], limits[2])
		slider:SetValueStep(1)
		slider:SetObeyStepOnDrag(true)
		slider.Low:SetText("")
		slider.High:SetText("")
		slider.Text:SetText("")
		slider.valueText = slider:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		slider.valueText:SetPoint("LEFT", slider, "RIGHT", 8, 0)
		slider:SetScript("OnValueChanged", function(_, value)
			value = math.floor(value + 0.5)
			if not refreshing and ns.settings.columns ~= value then
				ns.Safe("options", ns.SetColumns, value)
			end
		end)
		slider.refresh = function(self)
			self:SetValue(ns.settings.columns)
			self.valueText:SetText(tostring(ns.settings.columns))
		end
	end
	controls.columns = slider
	return slider
end

-- "Bottom right": the nearest of the eight ways round the minimap.
local function PlaceLabel(value)
	local word = ns.PlaceWord(math.floor(value + 0.5))
	return string.upper(string.sub(word, 1, 1)) .. string.sub(word, 2)
end

-- The place shown: whole degrees, 0 to 359.
local function ShownPlace()
	return math.floor(ns.GetPlace() + 0.5) % 360
end

local function OnPlaceChanged(value)
	value = math.floor(value + 0.5) % 360
	if not refreshing and value ~= ShownPlace() then
		ns.Safe("options", ns.SetPlace, value)
	end
end

-- The bundle button's place round the minimap: the game's minimal slider, from
-- 0 (the top) clockwise to 359, its value named on the right; or the older one.
local function PlaceControl(parent)
	local slider = TryFrame("Frame", nil, parent, "MinimalSliderWithSteppersTemplate")
	local mixin = MinimalSliderWithSteppersMixin
	if slider and mixin and type(slider.Init) == "function" and type(slider.RegisterCallback) == "function" then
		slider:SetSize(PLACE_WIDTH, 20)
		slider:Init(ShownPlace(), 0, PLACE_STEPS, PLACE_STEPS, {
			[mixin.Label.Right] = PlaceLabel,
		})
		slider:RegisterCallback(mixin.Event.OnValueChanged, function(_, value)
			OnPlaceChanged(value)
		end, slider)
		slider.refresh = function(self)
			if math.floor(self.Slider:GetValue() + 0.5) ~= ShownPlace() then
				self:SetValue(ShownPlace())
			end
		end
	else
		if slider then
			slider:Hide()
		end
		slider = CreateFrame("Slider", nil, parent, "UISliderTemplateWithLabels")
		slider:SetSize(PLACE_WIDTH - 24, 17)
		slider:SetMinMaxValues(0, PLACE_STEPS)
		slider:SetValueStep(1)
		slider:SetObeyStepOnDrag(true)
		slider.Low:SetText("")
		slider.High:SetText("")
		slider.Text:SetText("")
		slider.valueText = slider:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		slider.valueText:SetPoint("LEFT", slider, "RIGHT", 8, 0)
		slider:SetScript("OnValueChanged", function(self, value)
			self.valueText:SetText(PlaceLabel(value))
			OnPlaceChanged(value)
		end)
		slider.refresh = function(self)
			self:SetValue(ShownPlace())
			self.valueText:SetText(PlaceLabel(ShownPlace()))
		end
	end
	controls.place = slider
	return slider
end

-- The next order (the older client's button steps through them).
local function NextSort()
	for i, mode in ipairs(ns.SORT_MODES) do
		if mode == ns.settings.sort then
			return ns.SORT_MODES[i % #ns.SORT_MODES + 1]
		end
	end
	return ns.SORT_MODES[1]
end

-- The order: the game's dropdown with short names, or a button that steps
-- through them.
local function SortControl(parent)
	local dropdown = TryFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	if dropdown and type(dropdown.SetupMenu) == "function" and type(dropdown.GenerateMenu) == "function" then
		Options.modern.dropdown = true
		dropdown:SetWidth(DROPDOWN_WIDTH)
		dropdown:SetupMenu(function(_, root)
			for _, mode in ipairs(ns.SORT_MODES) do
				root:CreateRadio(ns.SORT_SHORT[mode], function(value)
					return ns.settings.sort == value
				end, function(value)
					ns.Safe("options", ns.SetSort, value)
				end, mode)
			end
		end)
		dropdown.refresh = function(self)
			if not (type(self.IsMenuOpen) == "function" and self:IsMenuOpen()) then
				self:GenerateMenu()
			end
		end
	else
		if dropdown then
			dropdown:Hide()
		end
		dropdown = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
		dropdown:SetSize(DROPDOWN_WIDTH, 22)
		dropdown:SetScript("OnClick", function(self)
			ClickSound()
			ns.Safe("options", ns.SetSort, NextSort())
			self:SetText(ns.SORT_SHORT[ns.settings.sort])
		end)
		dropdown.refresh = function(self)
			self:SetText(ns.SORT_SHORT[ns.settings.sort])
		end
	end
	controls.sort = dropdown
	return dropdown
end

-- "Settings for": all characters, or this character only. The game's dropdown,
-- or on an older client a button that switches between the two.
local PROFILE_LABELS = { all = "All characters", character = "This character" }

local function ProfileWord()
	return ns.OwnSettings() and "character" or "all"
end

local function ChooseProfile(word)
	if not ns.SetOwnSettings(word == "character") then
		ns.Print("the game has not said this character's name yet. Try again in a moment.")
	end
end

local function ProfileControl(parent)
	local dropdown = TryFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	if dropdown and type(dropdown.SetupMenu) == "function" and type(dropdown.GenerateMenu) == "function" then
		Options.modern.dropdown = true
		dropdown:SetWidth(PROFILE_WIDTH)
		dropdown:SetupMenu(function(_, root)
			for _, word in ipairs({ "all", "character" }) do
				root:CreateRadio(PROFILE_LABELS[word], function(value)
					return ProfileWord() == value
				end, function(value)
					ns.Safe("options", ChooseProfile, value)
				end, word)
			end
		end)
		dropdown.refresh = function(self)
			if not (type(self.IsMenuOpen) == "function" and self:IsMenuOpen()) then
				self:GenerateMenu()
			end
		end
	else
		if dropdown then
			dropdown:Hide()
		end
		dropdown = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
		dropdown:SetSize(PROFILE_WIDTH, 22)
		dropdown:SetScript("OnClick", function(self)
			ClickSound()
			ns.Safe("options", ChooseProfile, ProfileWord() == "all" and "character" or "all")
			self:SetText(PROFILE_LABELS[ProfileWord()])
		end)
		dropdown.refresh = function(self)
			self:SetText(PROFILE_LABELS[ProfileWord()])
		end
	end
	controls.profile = dropdown
	return dropdown
end

local function ProfileTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText("Settings for", 1, 1, 1)
	GameTooltip:AddLine("All characters: every character on this account has the same settings: the panel, the bundle button's place, which buttons are in the bundle, favorites and your own order.", 1, 0.82, 0, true)
	GameTooltip:AddLine("This character: " .. (ns.character and ns.Echo(ns.character) or "this character")
		.. " keeps its own. The first time, they start as a copy of the shared ones; going back to All characters keeps them for next time.", 1, 0.82, 0, true)
	GameTooltip:Show()
end

local function BuildSettings()
	Section(-10, "Panel")
	local y = -PANEL_TOP
	local hover = SettingRow(y, "hover", "Open on mouse-over",
		"The panel opens while the pointer is on the bundle button, and closes a moment after it leaves both. Untick to open it only by clicking the bundle button.")
	hover.check = Checkbox(hover, "hover", BOX, function()
		return ns.settings.hover
	end, ns.SetHover)
	hover.check:SetPoint("LEFT", hover, "LEFT", CONTROL_X - 6, 0)
	y = y - ROW
	local columns = SettingRow(y, "columns", "Buttons per row",
		"How many buttons sit side by side in the panel, from 1 to 8. More rows are added as needed.")
	ColumnsControl(columns):SetPoint("LEFT", columns, "LEFT", CONTROL_X - 6, 0)
	y = y - ROW
	local order = SettingRow(y, "sort", "Order",
		"A to Z or Z to A by name, or your own order: drag a button inside the panel to move it, and the others make room. Favorites always come first.")
	SortControl(order):SetPoint("LEFT", order, "LEFT", CONTROL_X - 6, 0)
	y = y - ROW

	-- The bundle button itself.
	y = y - LIST_GAP
	Section(y, "Bundle button")
	y = y - (PANEL_TOP - 10)
	local place = SettingRow(y, "place", "Place on the minimap",
		"Where the bundle button sits round the minimap, from the top clockwise. You can also drag the button itself round the minimap, or type /bundle place with a number from 0 to 359 (0 top, 90 right, 180 bottom, 270 left).")
	PlaceControl(place):SetPoint("LEFT", place, "LEFT", CONTROL_X - 6, 0)
	y = y - ROW

	-- The buttons, under their title, with how many are where on the right.
	y = y - LIST_GAP
	Section(y, "Buttons")
	countText = inset:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	countText:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -14, y - 6)
	texts.count = countText
	listTop = y - 30
	emptyText = inset:CreateFontString(nil, "ARTWORK", "GameFontDisable")
	emptyText:SetPoint("TOPLEFT", inset, "TOPLEFT", LABEL_X, listTop - 6)
	emptyText:SetText("No addon buttons found yet. Addons that make one add it here.")
	texts.empty = emptyText
	columnWidth = math.floor((WIDTH - 10 - COLUMN_LEFT * 2 - COLUMN_GAP) / 2)
end

-- ---------------------------------------------------------------------------
-- The list of buttons
-- ---------------------------------------------------------------------------

local function ListTooltip(row)
	local entry = ns.Collector.Get(row.key)
	if not entry then
		return
	end
	local where
	if not entry.collected then
		where = ns.profile.excluded[entry.key] and "Left on the minimap." or "On the minimap."
	elseif entry.frame:IsShown() then
		where = "In the bundle."
	else
		where = "In the bundle, but its own addon hides it now."
	end
	GameTooltip:AddLine(ns.Echo(entry.key) .. (entry.libName and " (LibDBIcon)" or ""), 0.6, 0.6, 0.6)
	GameTooltip:AddLine(where, 1, 1, 1)
	GameTooltip:AddLine("Ticked: in the bundle. Unticked: it stays on the minimap.", 1, 0.82, 0, true)
	GameTooltip:AddLine(ns.profile.favorites[entry.key] and "A favorite: it comes first in the panel. Click the star to undo."
		or "Click the star to make it a favorite: favorites come first in the panel.", 1, 0.82, 0, true)
end

-- The star in front of a row: click to make the button a favorite or not.
local function NewStar(row)
	local star = CreateFrame("Button", nil, row)
	star:SetSize(STAR, STAR)
	star.icon = star:CreateTexture(nil, "ARTWORK")
	star.icon:SetPoint("CENTER", star, "CENTER", 0, 0)
	if ns.HasStarArt() then
		star:SetHighlightAtlas(ns.STAR_OFF, "ADD")
	end
	star:SetScript("OnClick", function(self)
		ClickSound()
		local key = self:GetParent().key
		ns.Safe("options", ns.SetFavorite, key, not ns.profile.favorites[key])
	end)
	star.refresh = function(self)
		ns.DrawStar(self.icon, ns.profile.favorites[self:GetParent().key] == true, STAR)
	end
	return star
end

local function NewListRow()
	local row = NewRow(inset, LIST_ROW)
	row:SetWidth(columnWidth)
	row.star = NewStar(row)
	row.star:SetPoint("LEFT", row, "LEFT", 4, 0)
	row.check = Checkbox(row, "row:" .. (#listRows + 1), BOX, function()
		return row.key ~= nil and not ns.profile.excluded[row.key]
	end, function(value)
		ns.SetExcluded(row.key, not value)
	end)
	row.check:SetPoint("LEFT", row, "LEFT", 4 + STAR + 4, 0)
	row.text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	row.text:SetPoint("LEFT", row, "LEFT", 4 + STAR + 4 + BOX + 4, 0)
	row.text:SetWidth(columnWidth - (4 + STAR + 4 + BOX + 4) - 4)
	row.text:SetJustifyH("LEFT")
	row.text:SetWordWrap(false)
	row.extra = ListTooltip
	listRows[#listRows + 1] = row
	return row
end

-- One row per button found, in the panel's order, in two columns.
local function RefreshList()
	local entries = ns.Collector.Entries()
	local half = math.ceil(#entries / 2)
	for i = 1, #entries do
		local entry = entries[i]
		local row = listRows[i] or NewListRow()
		local column = (i > half) and 1 or 0
		local line = (i > half) and (i - half - 1) or (i - 1)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", inset, "TOPLEFT", COLUMN_LEFT + column * (columnWidth + COLUMN_GAP), listTop - line * LIST_ROW)
		row.key = entry.key
		row.title = entry.label
		local label = ns.Echo(entry.label)
		local hiddenByAddon = entry.collected and not entry.frame:IsShown()
		if hiddenByAddon then
			label = label .. " |cff808080(hidden)|r"
		end
		row.text:SetText(label)
		Color(row.text, ns.settings.enabled and WHITE or GREY)
		row.check.refresh(row.check)
		row.check:SetEnabled(ns.settings.enabled)
		row.star.refresh(row.star)
		row:Show()
	end
	for i = #entries + 1, #listRows do
		listRows[i]:Hide()
		listRows[i].key = nil
	end
	emptyText:SetShown(#entries == 0)
	local inBundle, hidden, left = ns.Counts()
	countText:SetText((inBundle + hidden) .. " in the bundle, " .. left .. " on the minimap")
	-- The window grows with the list.
	local listHeight = math.max(1, half) * LIST_ROW
	panel:SetHeight(INSET_TOP + (-listTop) + listHeight + 10 + INSET_BOTTOM)
end

-- ---------------------------------------------------------------------------
-- Hover: the row under the mouse is lit and shows its tooltip
-- ---------------------------------------------------------------------------

local function SetHovered(row)
	if row == hovered then
		return
	end
	if hovered then
		hovered.hover:Hide()
		HideTooltip(hovered)
	end
	hovered = row
	if row then
		row.hover:Show()
		GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
		GameTooltip:SetText(ns.Echo(row.title or ""), 1, 1, 1)
		if row.tooltip then
			GameTooltip:AddLine(row.tooltip, 1, 0.82, 0, true)
		end
		if row.extra then
			row.extra(row)
		end
		GameTooltip:Show()
	end
end

local function UpdateHover()
	local over
	for _, row in ipairs(rows) do
		if row:IsVisible() and row:IsMouseOver() then
			over = row
			break
		end
	end
	SetHovered(over)
end
Options.UpdateHover = UpdateHover

-- ---------------------------------------------------------------------------
-- The window
-- ---------------------------------------------------------------------------

-- The game's portrait frame with its inset and button bar, or the plain panel.
local function NewWindow()
	local frame = TryFrame("Frame", "MinimapBundleOptions", UIParent, "ButtonFrameTemplate")
	if frame and type(frame.Inset) == "table" and type(frame.PortraitContainer) == "table" then
		Options.modern.frame = true
		if type(frame.SetPortraitToAsset) == "function" then
			pcall(frame.SetPortraitToAsset, frame, ns.ICON)
			-- The portrait's round opening is 58 px wide in a 62 px picture and
			-- sits 2 px above its middle (the template's mask: +2, 0 to -2, +4):
			-- fit the icon's middle 94% into the opening, centred on it.
			if type(frame.SetPortraitTexCoord) == "function" then
				pcall(frame.SetPortraitTexCoord, frame, PORTRAIT_COORDS[1], PORTRAIT_COORDS[2], PORTRAIT_COORDS[3], PORTRAIT_COORDS[4])
			end
		end
		if type(frame.CloseButton) == "table" then
			frame.CloseButton:SetScript("OnClick", function()
				frame:Hide()
			end)
		end
		return frame, frame.Inset
	end
	if frame then
		frame:Hide()
	end
	frame = CreateFrame("Frame", "MinimapBundleOptions", UIParent, "DefaultPanelTemplate")
	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButtonDefaultAnchors")
	close:SetScript("OnClick", function()
		frame:Hide()
	end)
	local area = CreateFrame("Frame", nil, frame)
	area:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -INSET_TOP)
	area:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, INSET_BOTTOM)
	return frame, area
end

-- The bottom bar: what is going on now (or a short note after a scan).
local function RefreshStatus()
	if not statusText then
		return
	end
	if note and noteUntil and GetTime() < noteUntil then
		statusText:SetText(note)
		return
	end
	note = nil
	if not ns.settings.enabled then
		statusText:SetText("Now: gathering is off; every button is on the minimap.")
	elseif ns.Popup.IsOpen() then
		statusText:SetText(ns.Popup.IsPinned() and "Now: the panel is kept open." or "Now: the panel is open.")
	elseif ns.settings.hover then
		statusText:SetText("Point at the bundle button to open the panel.")
	else
		statusText:SetText("Click the bundle button to open the panel.")
	end
end

-- The place slider follows the bundle button while it is dragged round the
-- minimap with the window open.
local function FollowPlace()
	local control = controls.place
	if not control then
		return
	end
	refreshing = true
	ns.Safe("options", control.refresh, control)
	refreshing = false
end

-- "Scan again": looks for buttons now, and says what it found.
local function ScanAgain()
	local found = ns.Collector.Scan()
	note = found > 0 and ("Found " .. ns.Plural(found, "new button") .. ".") or "No new buttons found."
	noteUntil = GetTime() + NOTE_SECONDS
	Options.Refresh()
end

local function Build()
	panel, inset = NewWindow()
	panel:Hide()
	panel:SetSize(WIDTH, 300)
	panel:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
	panel:SetFrameStrata("DIALOG")
	panel:SetToplevel(true)
	panel:EnableMouse(true)
	panel:SetMovable(true)
	panel:SetClampedToScreen(true)
	panel:RegisterForDrag("LeftButton")
	panel:SetScript("OnDragStart", function(self)
		self:StartMoving()
	end)
	panel:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
	end)
	if type(panel.SetTitle) == "function" then
		panel:SetTitle(ns.title)
	end
	if UISpecialFrames then
		tinsert(UISpecialFrames, "MinimapBundleOptions") -- Escape closes it
	end

	-- Above the inset: the switch, and the version.
	local master = Checkbox(panel, "enabled", 30, function()
		return ns.settings.enabled
	end, ns.SetEnabled)
	master:SetPoint("TOPLEFT", panel, "TOPLEFT", 62, -26)
	master:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Gathering", 1, 1, 1)
		GameTooltip:AddLine("On: your addons' minimap buttons sit in the panel behind the bundle button. Off: every one goes back where it was on the minimap, and the bundle button hides (/bundle on brings it back).", 1, 0.82, 0, true)
		GameTooltip:Show()
	end)
	master:SetScript("OnLeave", HideTooltip)
	masterText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	masterText:SetPoint("LEFT", master, "RIGHT", 2, 0)
	texts.master = masterText
	versionText = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	versionText:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -14, -36)
	versionText:SetText("v" .. tostring(ns.version))
	texts.version = versionText
	-- Left of the version: whose settings these are.
	local profile = ProfileControl(panel)
	profile:SetPoint("RIGHT", versionText, "LEFT", -12, 0)
	texts.profile = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	texts.profile:SetPoint("RIGHT", profile, "LEFT", -6, 0)
	texts.profile:SetText("Settings for")
	local profileHover = CreateFrame("Frame", nil, panel)
	profileHover:SetPoint("TOPLEFT", texts.profile, "TOPLEFT", -4, 6)
	profileHover:SetPoint("BOTTOMRIGHT", texts.profile, "BOTTOMRIGHT", 4, -6)
	profileHover:EnableMouse(true)
	profileHover:SetScript("OnEnter", ProfileTooltip)
	profileHover:SetScript("OnLeave", HideTooltip)
	buttons.profileHover = profileHover

	BuildSettings()

	-- The bar under the inset: what is going on now, and "Scan again".
	statusText = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	statusText:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 14, 9)
	texts.status = statusText
	local scan = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	scan:SetSize(120, 22)
	scan:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -8, 4)
	scan:SetText("Scan again")
	scan:SetScript("OnClick", function()
		ClickSound()
		ns.Safe("options", ScanAgain)
	end)
	scan:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Scan again", 1, 1, 1)
		GameTooltip:AddLine("Looks for minimap buttons now. It also looks by itself at login and whenever an addon loads; this is for a button that turned up later.", 1, 0.82, 0, true)
		GameTooltip:Show()
	end)
	scan:SetScript("OnLeave", HideTooltip)
	buttons.scan = scan

	-- Hooked, not set: the game's frame may have scripts of its own.
	panel:HookScript("OnShow", function()
		ns.Safe("options", ns.Collector.Scan)
		Options.Refresh()
	end)
	panel:HookScript("OnHide", function()
		SetHovered(nil)
	end)
	panel:HookScript("OnUpdate", function(_, elapsed)
		sinceHover = sinceHover + elapsed
		sinceStatus = sinceStatus + elapsed
		if sinceHover >= 0.05 then
			sinceHover = 0
			UpdateHover()
		end
		if sinceStatus >= 0.2 then
			sinceStatus = 0
			RefreshStatus()
			FollowPlace()
		end
	end)
end

-- ---------------------------------------------------------------------------
-- Showing the settings
-- ---------------------------------------------------------------------------

-- Copies the current settings into the controls (nothing until the window exists).
function Options.Refresh()
	if not panel then
		return
	end
	refreshing = true
	for key, control in pairs(controls) do
		if not string.find(key, "^row:") then -- the list's boxes: RefreshList
			ns.Safe("options", control.refresh, control)
		end
	end
	ns.Safe("options", RefreshList)
	refreshing = false
	if ns.settings.enabled then
		masterText:SetText("Gathering: ON")
		masterText:SetTextColor(0.25, 1, 0.25)
	else
		masterText:SetText("Gathering: OFF")
		masterText:SetTextColor(1, 0.3, 0.3)
	end
	-- The panel's settings do nothing while gathering is off: grey then.
	for _, key in ipairs({ "hover", "columns", "sort", "place" }) do
		Color(texts[key], ns.settings.enabled and { 1, 0.82, 0 } or GREY)
	end
	RefreshStatus()
end

-- Opens or closes the window. If it cannot be built on this client, says so and
-- points at the slash commands, which do everything the window does.
function Options.Toggle()
	if not panel and not buildError then
		local ok, err = pcall(Build)
		if not ok then
			buildError = tostring(err)
			pcall(ns.LogError, "options", err)
			if panel then
				pcall(panel.Hide, panel)
			end
			panel = nil
			statusText = nil
		end
	end
	if buildError then
		ns.Print("the settings window could not be built (" .. ns.Echo(buildError) .. "). |cffffd100/bundle help|r lists the same settings as commands.")
		return false
	end
	panel:SetShown(not panel:IsShown())
	return true
end

function Options.IsShown()
	return panel ~= nil and panel:IsShown()
end

-- ---------------------------------------------------------------------------
-- For the tests
-- ---------------------------------------------------------------------------

function Options.Frame()
	return panel
end

-- The inset's height, and how far down the content reaches in it.
function Options.Layout()
	if not panel then
		return nil
	end
	local entries = #ns.Collector.Entries()
	local listHeight = math.max(1, math.ceil(entries / 2)) * LIST_ROW
	return {
		inset = panel:GetHeight() - INSET_TOP - INSET_BOTTOM,
		content = -listTop + listHeight,
		columnWidth = columnWidth,
		width = panel:GetWidth(),
	}
end

function Options.Controls()
	return controls
end

function Options.Texts()
	return texts
end

function Options.Rows()
	return listRows
end

function Options.AllRows()
	return rows
end

function Options.Buttons()
	return buttons
end

function Options.PortraitCoords()
	return PORTRAIT_COORDS
end
