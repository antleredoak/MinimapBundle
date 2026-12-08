-- SPDX-License-Identifier: MIT
-- MinimapBundle
-- Popup: the panel the gathered buttons sit in.
--
-- It opens beside the bundle button, on the side away from the minimap (or,
-- where the screen's edge leaves no room for it there, on another side, never
-- over the button), when the mouse is over that button, and closes shortly after
-- the mouse has left both the button and the panel. Clicking the bundle button pins it open (the border
-- turns gold) until it is clicked again.
--
-- Favorites come first and carry a small star. Dragging a button inside the
-- panel moves it to another place; the others make room as it goes.

local _, ns = ...

local Popup = {}
ns.Popup = Popup

local CELL = 36 -- room for one button
local PADDING = 9
local GAP = 2 -- between the bundle button and the panel
local FADE_SECONDS = 0.12
local HOVER_MARGIN = 8 -- the mouse may stray this far outside the panel
local LAYOUT_SECONDS = 0.25 -- how often an open panel re-checks which buttons are shown

local STAR_SIZE = 12 -- the favorite star, on the top left corner of a cell
local STAR_INSET = 12 -- from the middle of the cell to the middle of the star
local DRAG_REACH = CELL -- a drag still counts this far outside the panel

local BORDER_NORMAL = { 0.55, 0.55, 0.6, 1 }
local BORDER_PINNED = { 1, 0.82, 0, 1 }

local frame, emptyText
local marks -- sits above the buttons and carries the stars; lets the mouse through
local catcher -- covers the panel while a button is dragged, so nothing under it reacts
local held -- a soft gold square behind the button being dragged
local stars = {} -- star textures, reused
local shownEntries = {} -- the buttons that have a cell, in order
local gridColumns, gridRows = 1, 1
local dragEntry, dragMouseButton -- the button being dragged, and with which mouse button
local pinned = false
local closing = false
local alpha = 0
local lastOver = 0
local sinceLayout = 0
local layoutSignature
local anchorPoint = "TOPRIGHT"
local placedFor -- where the bundle button and the screen were when the panel was put in its place

local function HasTemplate(name)
	if not (C_XMLUtil and C_XMLUtil.GetTemplateInfo) then
		return false
	end
	local ok, info = pcall(C_XMLUtil.GetTemplateInfo, name)
	return ok and info ~= nil
end

function Popup.GetFrame()
	return frame
end

function Popup.IsOpen()
	return frame ~= nil and frame:IsShown() and not closing
end

function Popup.IsPinned()
	return pinned
end

-- For the tests: the star textures, the square behind a dragged button, and
-- the cover that takes the mouse during a drag.
function Popup.Marks()
	return stars, held, catcher
end

local function UpdateBorder()
	local color = pinned and BORDER_PINNED or BORDER_NORMAL
	frame:SetBackdropBorderColor(color[1], color[2], color[3], color[4])
end

-- ---------------------------------------------------------------------------
-- Layout: a grid, filled row by row in the Collector's order
-- ---------------------------------------------------------------------------

-- A star on each favorite's cell, and the gold square behind a dragged button.
local function UpdateMarks()
	local favorites = ns.profile.favorites
	local used = 0
	for i = 1, #shownEntries do
		local entry = shownEntries[i]
		if favorites[entry.key] then
			used = used + 1
			local star = stars[used]
			if not star then
				star = marks:CreateTexture(nil, "OVERLAY")
				ns.DrawStar(star, true, STAR_SIZE)
				stars[used] = star
			end
			star:ClearAllPoints()
			star:SetPoint("CENTER", frame, "TOPLEFT", entry.x - STAR_INSET, entry.y + STAR_INSET)
			star:Show()
		end
	end
	for i = used + 1, #stars do
		stars[i]:Hide()
	end
	if dragEntry and dragEntry.collected and dragEntry.x then
		held:ClearAllPoints()
		held:SetPoint("CENTER", frame, "TOPLEFT", dragEntry.x, dragEntry.y)
		held:Show()
	else
		held:Hide()
	end
end

-- Returns true when the panel was laid out again (its size may have changed).
local function Layout(force)
	local entries = ns.Collector.Entries()
	local favorites = ns.profile.favorites
	local shown, parts = {}, {}
	for i = 1, #entries do
		local entry = entries[i]
		if entry.collected and entry.frame:IsShown() then
			shown[#shown + 1] = entry
			parts[#parts + 1] = (favorites[entry.key] and "*" or "") .. entry.key
		end
	end
	local columns = math.max(1, math.min(#shown, ns.settings.columns))
	local signature = columns .. "|" .. table.concat(parts, "|")
	if signature == layoutSignature and not force then
		return false
	end
	layoutSignature = signature
	shownEntries = shown

	if #shown == 0 then
		gridColumns, gridRows = 1, 1
		frame:SetSize(190, 40)
		emptyText:Show()
		UpdateMarks()
		return true
	end
	emptyText:Hide()
	local rows = math.ceil(#shown / columns)
	gridColumns, gridRows = columns, rows
	frame:SetSize(PADDING * 2 + columns * CELL, PADDING * 2 + rows * CELL)
	for i = 1, #shown do
		local entry = shown[i]
		local column = (i - 1) % columns
		local row = math.floor((i - 1) / columns)
		entry.x = PADDING + column * CELL + CELL / 2
		entry.y = -(PADDING + row * CELL + CELL / 2)
		ns.Collector.Place(entry)
	end
	UpdateMarks()
	return true
end

-- Where the panel goes: the side of the bundle button it opens on ("LEFT",
-- "RIGHT", "UP" or "DOWN"), and the edge the two share ("TOP" or "BOTTOM" when
-- it opens sideways, "LEFT" or "RIGHT" when up or down). Gives the panel's
-- point, the button's point it hangs from, and the gap between them.
local function Anchor(side, edge)
	if side == "LEFT" then
		return edge .. "RIGHT", edge .. "LEFT", -GAP, 0
	elseif side == "RIGHT" then
		return edge .. "LEFT", edge .. "RIGHT", GAP, 0
	elseif side == "DOWN" then
		return "TOP" .. edge, "BOTTOM" .. edge, 0, -GAP
	end
	return "BOTTOM" .. edge, "TOP" .. edge, 0, GAP
end

local OPPOSITE = { LEFT = "RIGHT", RIGHT = "LEFT", UP = "DOWN", DOWN = "UP" }
local SLACK = 0.5 -- a panel this little over the screen's edge still counts as on it

-- How far across (0 left, 1 right) and up (0 bottom, 1 top) a point is on a frame.
local function Across(point)
	return string.find(point, "LEFT", 1, true) and 0 or string.find(point, "RIGHT", 1, true) and 1 or 0.5
end
local function Up(point)
	return string.find(point, "TOP", 1, true) and 1 or string.find(point, "BOTTOM", 1, true) and 0 or 0.5
end

-- Where the bundle button is, how big it is drawn and how big the screen is:
-- when any of it changes (the minimap moved in Edit Mode, the button moved, the
-- interface scale changed), the open panel looks for its place again.
local function Situation()
	local button = ns.button
	local x, y = button:GetCenter()
	return string.format("%s %s %s %s %s %s", tostring(x), tostring(y), tostring(button:GetEffectiveScale()),
		tostring(UIParent:GetEffectiveScale()), tostring(UIParent:GetWidth()), tostring(UIParent:GetHeight()))
end

-- Puts the panel beside the bundle button: away from the minimap when there is
-- room for it there, and otherwise on another side, towards the middle of the
-- screen. The game keeps a panel that would go off the screen on it by pushing
-- it back, and a panel pushed back onto the bundle button would sit over it and
-- take its clicks: the button could not be clicked or dragged any more. So the
-- panel never goes where it does not fit.
local function Position()
	local button = ns.button
	local buttonX, buttonY = button:GetCenter()
	local mapX, mapY = Minimap:GetCenter()
	local left, bottom = button:GetLeft(), button:GetBottom()
	local buttonScale, parentScale = button:GetEffectiveScale(), UIParent:GetEffectiveScale()
	placedFor = Situation()
	frame:ClearAllPoints()
	if not buttonX or not mapX or not left or not bottom or not buttonScale or buttonScale == 0
		or not parentScale or parentScale == 0 then
		anchorPoint = "TOPRIGHT"
		frame:SetPoint("TOPRIGHT", button, "BOTTOMLEFT", 0, 0)
		return
	end
	-- Buttons keep the size they have on the minimap.
	local ratio = buttonScale / parentScale
	frame:SetScale(ratio)

	-- In the screen's units: the bundle button, the panel's size, the screen.
	local boxLeft, boxBottom = left * ratio, bottom * ratio
	local boxWidth, boxHeight = button:GetWidth() * ratio, button:GetHeight() * ratio
	local width, height = frame:GetWidth() * ratio, frame:GetHeight() * ratio
	local screenWidth, screenHeight = UIParent:GetWidth(), UIParent:GetHeight()

	local onUpperHalf = buttonY * ratio > screenHeight / 2
	local onRightHalf = buttonX * ratio > screenWidth / 2
	local sideEdge = onUpperHalf and "TOP" or "BOTTOM" -- opening sideways, the panel grows towards the middle
	local upEdge = onRightHalf and "RIGHT" or "LEFT" -- and opening up or down, too
	local towardsMiddleY = onUpperHalf and "DOWN" or "UP"
	local towardsMiddleX = onRightHalf and "LEFT" or "RIGHT"

	-- First choice: away from the minimap. The button is on its left or right,
	-- or on a diagonal (the first place it is given): sideways. Above or below it:
	-- up or down. Then the other way round, towards the middle of the screen; then
	-- away from the middle; last, back over the minimap.
	local dx, dy = buttonX - mapX, buttonY - mapY
	local sides
	if math.abs(dx) + 1 >= math.abs(dy) then
		local away = dx < 0 and "LEFT" or "RIGHT"
		sides = { away, towardsMiddleY, OPPOSITE[towardsMiddleY], OPPOSITE[away] }
	else
		local away = dy < 0 and "DOWN" or "UP"
		sides = { away, towardsMiddleX, OPPOSITE[towardsMiddleX], OPPOSITE[away] }
	end

	local chosen, pushed
	for _, side in ipairs(sides) do
		local edge = (side == "LEFT" or side == "RIGHT") and sideEdge or upEdge
		local point, relativePoint, x, y = Anchor(side, edge)
		-- Where the panel's bottom left corner would be.
		local panelLeft = boxLeft + boxWidth * Across(relativePoint) + x * ratio - width * Across(point)
		local panelBottom = boxBottom + boxHeight * Up(relativePoint) + y * ratio - height * Up(point)
		if panelLeft >= -SLACK and panelBottom >= -SLACK
			and panelLeft + width <= screenWidth + SLACK and panelBottom + height <= screenHeight + SLACK then
			chosen = { point, relativePoint, x, y }
			break
		end
		if not pushed then
			-- It does not fit. Where the game would push it: still clear of the button?
			local pushedLeft = math.max(0, math.min(panelLeft, screenWidth - width))
			local pushedBottom = math.max(0, math.min(panelBottom, screenHeight - height))
			local covers = pushedLeft < boxLeft + boxWidth - SLACK and pushedLeft + width > boxLeft + SLACK
				and pushedBottom < boxBottom + boxHeight - SLACK and pushedBottom + height > boxBottom + SLACK
			if not covers then
				pushed = { point, relativePoint, x, y }
			end
		end
	end
	-- Nowhere it fits whole (a screen smaller than the panel): pushed back, but
	-- clear of the button; failing even that, towards the middle of the screen.
	chosen = chosen or pushed or { Anchor(sides[2], (sides[2] == "LEFT" or sides[2] == "RIGHT") and sideEdge or upEdge) }
	anchorPoint = chosen[1]
	frame:SetPoint(chosen[1], button, chosen[2], chosen[3], chosen[4])
end

-- Re-does the layout now (settings changed, a button was taken or returned).
function Popup.Refresh()
	if not frame then
		return
	end
	Layout(true)
	if frame:IsShown() then
		Position()
	end
end

-- ---------------------------------------------------------------------------
-- Opening and closing
-- ---------------------------------------------------------------------------

function Popup.Open()
	if not frame or not ns.settings.enabled then
		return
	end
	ns.Collector.Scan()
	Layout(true)
	Position()
	closing = false
	lastOver = GetTime()
	if not frame:IsShown() then
		alpha = 0
		frame:SetAlpha(0)
		frame:Show()
	end
	UpdateBorder()
	ns.SetButtonLit(true)
end

-- immediate: no fade (the bundle button is being dragged, or bundling was turned off).
function Popup.Close(immediate)
	if not frame then
		return
	end
	Popup.EndDrag()
	pinned = false
	ns.SetButtonLit(false)
	if not frame:IsShown() then
		return
	end
	if immediate then
		closing = false
		alpha = 0
		frame:Hide()
	else
		closing = true
	end
end

-- Click on the bundle button.
function Popup.TogglePinned()
	if not frame or not ns.settings.enabled then
		return
	end
	if pinned then
		pinned = false
		if ns.settings.hover then
			-- Stays while the mouse is here, then closes by itself.
			lastOver = GetTime()
			UpdateBorder()
		else
			Popup.Close()
		end
	else
		Popup.Open()
		pinned = true
		UpdateBorder()
	end
end

local function Tooltip()
	local count = 0
	local entries = ns.Collector.Entries()
	for i = 1, #entries do
		if entries[i].collected and entries[i].frame:IsShown() then
			count = count + 1
		end
	end
	if Popup.IsOpen() then
		-- Under the panel when it hangs down, above it when it stands up, so it
		-- covers neither the panel nor the button.
		local down = string.sub(anchorPoint, 1, 3) == "TOP"
		local side = string.find(anchorPoint, "RIGHT", 1, true) and "RIGHT" or "LEFT"
		GameTooltip:SetOwner(ns.button, "ANCHOR_NONE")
		if down then
			GameTooltip:SetPoint("TOP" .. side, frame, "BOTTOM" .. side, 0, -2)
		else
			GameTooltip:SetPoint("BOTTOM" .. side, frame, "TOP" .. side, 0, 2)
		end
	else
		GameTooltip:SetOwner(ns.button, "ANCHOR_LEFT")
	end
	GameTooltip:AddLine(ns.title, 1, 0.82, 0)
	GameTooltip:AddLine(count .. " addon button" .. (count == 1 and "" or "s"), 1, 1, 1)
	GameTooltip:AddLine(" ")
	if pinned then
		GameTooltip:AddLine("Click: let it close again", 0.6, 0.6, 0.6)
	elseif ns.settings.hover then
		GameTooltip:AddLine("Click: keep it open", 0.6, 0.6, 0.6)
	else
		GameTooltip:AddLine("Click: open", 0.6, 0.6, 0.6)
	end
	GameTooltip:AddLine("Right-click: options", 0.6, 0.6, 0.6)
	GameTooltip:AddLine("Drag: move this button", 0.6, 0.6, 0.6)
	GameTooltip:AddLine("Drag a button in the panel: rearrange", 0.6, 0.6, 0.6)
	GameTooltip:Show()
end

-- The mouse came onto the bundle button.
function Popup.OnButtonEnter()
	if ns.settings.hover and ns.settings.enabled then
		Popup.Open()
	end
	Tooltip()
end

-- Menus and dropdowns open on these layers, above everything else.
local MENU_STRATA = { FULLSCREEN_DIALOG = true, TOOLTIP = true }

local function StrataOf(focus)
	if focus:IsForbidden() then
		return nil
	end
	return focus:GetFrameStrata()
end

-- Is the mouse on a menu? A gathered button's right-click menu reaches outside
-- the panel; closing the panel would hide the button and take its menu with it.
local function IsMouseOnMenu()
	if not GetMouseFoci then
		return false
	end
	local ok, foci = pcall(GetMouseFoci)
	if not ok or type(foci) ~= "table" then
		return false
	end
	for i = 1, #foci do
		local focus = foci[i]
		if type(focus) == "table" and focus ~= WorldFrame then
			-- Some of the game's frames may not be touched by addons at all; asking
			-- one anything raises an error, so the question is asked under pcall.
			local okStrata, strata = pcall(StrataOf, focus)
			if okStrata and MENU_STRATA[strata] then
				return true
			end
		end
	end
	return false
end

local function IsMouseNear()
	return dragEntry ~= nil
		or ns.button:IsMouseOver()
		or frame:IsMouseOver(HOVER_MARGIN, -HOVER_MARGIN, -HOVER_MARGIN, HOVER_MARGIN)
		or IsMouseOnMenu()
end

-- ---------------------------------------------------------------------------
-- Dragging a button to another place in the panel
-- ---------------------------------------------------------------------------
-- The Collector gives every gathered button drag handlers that call BeginDrag
-- and EndDrag. While the mouse button is held, the dragged button takes the cell
-- under the mouse and the others close up behind it.

function Popup.IsDragging()
	return dragEntry ~= nil
end

function Popup.BeginDrag(entry, mouseButton)
	if not frame or not frame:IsShown() or not entry.collected or not entry.x then
		return
	end
	if closing then
		closing = false
		ns.SetButtonLit(true)
	end
	dragEntry = entry
	dragMouseButton = mouseButton or "LeftButton"
	lastOver = GetTime()
	GameTooltip:Hide()
	-- With the catcher under the mouse, the buttons get no mouse-over: their
	-- tooltips close and stay closed until the drag is over.
	catcher:Show()
	UpdateMarks()
end

function Popup.EndDrag()
	if not dragEntry then
		return
	end
	dragEntry = nil
	lastOver = GetTime()
	catcher:Hide()
	UpdateMarks()
end

-- One step of a drag: which cell is the mouse over, and is that a new place?
local function DragStep()
	local entry = dragEntry
	if not entry.collected or not entry.frame:IsShown() then
		Popup.EndDrag() -- its addon hid it, or it was left out, in mid-drag
		return
	end
	if not IsMouseButtonDown(dragMouseButton) then
		Popup.EndDrag() -- the release was missed
		return
	end
	local scale = frame:GetEffectiveScale()
	local cursorX, cursorY = GetCursorPosition()
	local left, top = frame:GetLeft(), frame:GetTop()
	if not cursorX or not left or not top or not scale or scale == 0 then
		return
	end
	local x = cursorX / scale - left
	local y = top - cursorY / scale
	if x < -DRAG_REACH or y < -DRAG_REACH or x > frame:GetWidth() + DRAG_REACH or y > frame:GetHeight() + DRAG_REACH then
		return -- well outside the panel: leave things as they are
	end
	local column = math.max(0, math.min(gridColumns - 1, math.floor((x - PADDING) / CELL)))
	local row = math.max(0, math.min(gridRows - 1, math.floor((y - PADDING) / CELL)))
	local target = shownEntries[math.min(#shownEntries, row * gridColumns + column + 1)]
	if target and target ~= entry then
		-- Taking the target's place in the order puts the dragged button in its cell.
		ns.MoveButton(entry.key, ns.Collector.IndexOf(target))
	end
end

local function OnUpdate(self, elapsed)
	-- Fade in and out.
	if closing then
		alpha = alpha - elapsed / FADE_SECONDS
		if alpha <= 0 then
			alpha = 0
			closing = false
			self:Hide()
			return
		end
		self:SetAlpha(alpha)
		return
	elseif alpha < 1 then
		alpha = math.min(1, alpha + elapsed / FADE_SECONDS)
		self:SetAlpha(alpha)
	end

	if dragEntry then
		DragStep()
	end

	-- A button may have been shown or hidden by its addon while the panel is open:
	-- the panel then changes size. Or the minimap was moved. Either way the panel
	-- may no longer fit where it is.
	sinceLayout = sinceLayout + elapsed
	if sinceLayout >= LAYOUT_SECONDS then
		sinceLayout = 0
		if Layout(false) or Situation() ~= placedFor then
			Position()
		end
	end

	-- Close once the mouse has been away long enough.
	if not pinned then
		local now = GetTime()
		if IsMouseNear() then
			lastOver = now
		elseif now - lastOver >= ns.settings.closeDelay then
			Popup.Close()
		end
	end
end

-- ---------------------------------------------------------------------------
-- Building
-- ---------------------------------------------------------------------------

function Popup.Create()
	if frame then
		return frame
	end
	-- The game's own tooltip panel when the client has it, a plain dark box otherwise.
	local native = HasTemplate("TooltipBackdropTemplate")
	frame = CreateFrame("Frame", "MinimapBundlePopup", UIParent, native and "TooltipBackdropTemplate" or nil)
	frame:Hide()
	frame:SetSize(190, 40)
	frame:SetFrameStrata("HIGH")
	frame:SetFrameLevel(20)
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true) -- clicks between the buttons do not fall through to the world

	if native and frame.SetBackdropColor and frame.SetBackdropBorderColor then
		frame:SetBackdropColor(0.05, 0.05, 0.07, 0.95)
	else
		local background = frame:CreateTexture(nil, "BACKGROUND")
		background:SetAllPoints(frame)
		background:SetColorTexture(0.05, 0.05, 0.07, 0.95)
		local edges = {}
		for i, anchors in ipairs({
			{ "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" },
			{ "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" },
		}) do
			local edge = frame:CreateTexture(nil, "BORDER")
			edge:SetPoint(anchors[1], frame, anchors[1], 0, 0)
			edge:SetPoint(anchors[2], frame, anchors[2], 0, 0)
			if i <= 2 then
				edge:SetHeight(1)
			else
				edge:SetWidth(1)
			end
			edges[i] = edge
		end
		frame.SetBackdropBorderColor = function(_, r, g, b, a)
			for i = 1, #edges do
				edges[i]:SetColorTexture(r, g, b, a)
			end
		end
	end

	emptyText = frame:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	emptyText:SetPoint("CENTER", frame, "CENTER", 0, 0)
	emptyText:SetText("No addon buttons found yet")
	emptyText:Hide()

	-- Behind the buttons: marks the one being dragged.
	held = frame:CreateTexture(nil, "ARTWORK")
	held:SetSize(CELL - 2, CELL - 2)
	held:SetColorTexture(1, 0.82, 0, 0.22)
	held:Hide()

	-- Above the buttons (which sit five levels over the panel): the stars.
	marks = CreateFrame("Frame", nil, frame)
	marks:SetAllPoints(frame)
	marks:SetFrameLevel(frame:GetFrameLevel() + 40)

	-- Above everything in the panel, and only while a button is dragged.
	catcher = CreateFrame("Frame", nil, frame)
	catcher:SetAllPoints(frame)
	catcher:SetFrameLevel(frame:GetFrameLevel() + 50)
	catcher:EnableMouse(true)
	catcher:Hide()
	-- A click here can only mean a drag was left hanging: let go of it.
	catcher:SetScript("OnMouseDown", function()
		ns.Safe("drag", Popup.EndDrag)
	end)

	frame:SetScript("OnUpdate", function(self, elapsed)
		ns.Safe("popup", OnUpdate, self, elapsed)
	end)
	UpdateBorder()
	return frame
end
