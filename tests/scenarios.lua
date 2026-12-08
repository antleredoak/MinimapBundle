-- SPDX-License-Identifier: MIT
-- Scenarios for MinimapBundle. Each runs in a fresh client (see run.py, mock_base.lua, world.lua).

SCENARIOS, SCENARIO_NAMES = {}, {}
local count, failures, allowErrors

local function Scenario(name, fn)
	SCENARIOS[name] = fn
	SCENARIO_NAMES[#SCENARIO_NAMES + 1] = name
end

local function fail(msg) failures[#failures + 1] = msg end
local function ok(cond, msg)
	count = count + 1
	if not cond then fail(msg or "check failed") end
end
local function eq(actual, expected, msg)
	count = count + 1
	if actual ~= expected then
		fail((msg or "value") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
	end
end
local function near(actual, expected, eps, msg)
	count = count + 1
	if type(actual) ~= "number" or M.IsSecret(actual) or actual ~= actual or not (math.abs(actual - expected) <= (eps or 1e-6)) then
		fail((msg or "value") .. ": expected about " .. tostring(expected) .. ", got " .. tostring(actual))
	end
end

function RunScenario(name)
	count, failures, allowErrors = 0, {}, false
	local fine, err = xpcall(SCENARIOS[name], debug.traceback)
	if not fine then fail("error: " .. tostring(err)) end
	if not allowErrors and #M.errors > 0 then
		fail("errors reached the error handler: " .. table.concat(M.errors, " | "))
	end
	if not allowErrors and type(MinimapBundleDB) == "table" and type(MinimapBundleDB.errors) == "table" and #MinimapBundleDB.errors > 0 then
		fail("errors logged in MinimapBundleDB.errors: " .. tostring(MinimapBundleDB.errors[1].message))
	end
	return #failures == 0, count, failures
end

-- ---------------------------------------------------------------------------
-- Driving
-- ---------------------------------------------------------------------------

local function Wait(seconds) M.Run(seconds, 0.05) end

-- The usual set of other addons' buttons: two made by hand, two through
-- LibDBIcon. Made before MinimapBundle loads (as addons that load first do).
local function StandardButtons()
	M.HandButton("GatherPathMinimapButton", { angle = 20 })
	M.HandButton("TallyMinimapButton", { angle = 60, drag = true })
	M.LibIcon("DBM", "Deadly Boss Mods")
	M.LibIcon("TradeSkillMaster", "TradeSkillMaster")
end

-- A new client: the game starts again (a /reload, or the next login), with
-- nothing of the last one but the saved data the scenario passes on.
local function Reload()
	type = PRISTINE_TYPE
	assert(loadstring(MOCK_SOURCE, "@mock"))()
end

-- opts.db: saved data; opts.before: runs before the addon loads (makes other
-- addons' buttons; defaults to the usual set; false for none); opts.quick: no
-- settling; opts.legacy: a client without the newer templates; opts.reload:
-- start a new client first.
local function Boot(opts)
	opts = opts or {}
	if opts.reload then Reload() end
	MinimapBundleDB = opts.db
	if opts.legacy then M.UseLegacyClient() end
	if opts.before == nil then
		StandardButtons()
	elseif opts.before then
		opts.before()
	end
	local ns = M.LoadAddon(ADDON_NAME, ADDON_FILES)
	M.Start(ADDON_NAME)
	if not opts.quick then
		Wait(9) -- the scans at 0, 1, 3 and 8 s, and the welcome at 5
	end
	return ns
end
local function BootQuiet(opts)
	opts = opts or {}
	opts.db = opts.db or { welcomed = true }
	return Boot(opts)
end

local function Slash(text) SlashCmdList.MINIMAPBUNDLE(text) end

local function ChatCount(text)
	local n = 0
	for _, line in ipairs(M.chat) do
		if string.find(line, text, 1, true) then n = n + 1 end
	end
	return n
end
local function LastChat() return M.chat[#M.chat] or "" end
local function Said(text) return ChatCount(text) > 0 end

local function Tooltip()
	return table.concat(GameTooltip.lines or {}, "\n")
end

local function Popup() return MinimapBundlePopup end
local function Bundle() return MinimapBundleButton end
local function Open() return Popup():IsShown() and Popup():GetAlpha() > 0 end

local function In(frame) return frame:GetParent() == Popup() end
local function Names(ns)
	local out = {}
	for i, entry in ipairs(ns.Collector.Entries()) do out[i] = entry.key end
	return table.concat(out, ",")
end

-- Where a gathered button sits in the panel: its centre, from the panel's top left.
local function Cell(frame)
	local p, rel, relPoint, x, y = frame:GetPoint(1)
	if p ~= "CENTER" or rel ~= Popup() or relPoint ~= "TOPLEFT" then return nil end
	return x, y
end

-- The settings window, opened.
local function Window(ns)
	if not ns.Options.IsShown() then ns.Options.Toggle() end
	return ns.Options.Controls()
end
local function Row(ns, key)
	for _, row in ipairs(ns.Options.Rows()) do
		if row.key == key and row:IsShown() then return row end
	end
end

-- The mouse comes onto the bundle button, and stays there.
local function Hover()
	M.Enter(Bundle())
	Wait(0.3)
end
local function Away(seconds)
	M.PointAway()
	M.Leave(Bundle())
	Wait(seconds or 1)
end

-- Two frames share some of the screen (where the game shows them).
local function Overlap(a, b)
	local al, ab, aw, ah = M.Rect(a)
	local bl, bb, bw, bh = M.Rect(b)
	return al < bl + bw - 0.01 and al + aw > bl + 0.01 and ab < bb + bh - 0.01 and ab + ah > bb + 0.01
end

-- The panel right beside the button: 2 px from it on one side, alongside it on
-- the other, so the mouse goes straight from one to the other.
local function Beside(panel, button)
	local pl, pb, pw, ph = M.Rect(panel)
	local bl, bb, bw, bh = M.Rect(button)
	local across = math.min(math.abs(pl - (bl + bw)), math.abs(bl - (pl + pw)))
	local up = math.min(math.abs(pb - (bb + bh)), math.abs(bb - (pb + ph)))
	local alongUp = pb < bb + bh and pb + ph > bb
	local alongAcross = pl < bl + bw and pl + pw > bl
	return (across <= 2.01 and alongUp) or (up <= 2.01 and alongAcross)
end

-- Where its anchors put a frame fits on the screen (the game had nothing to push back).
local function OnScreen(frame)
	local l, b, w, h = M.UnclampedRect(frame)
	return l >= -0.5 and b >= -0.5 and l + w <= M.screenW + 0.5 and b + h <= M.screenH + 0.5
end

-- The mouse at the middle of the bundle button reaches the bundle button (and
-- not the panel, or anything else, on top of it).
local function Reachable()
	local x, y = Bundle():GetCenter()
	return M.MouseTarget(x, y) == Bundle()
end

-- The panel, or a button in it, is what the mouse reaches at the middle of the
-- bundle button. (A button an addon has left on the minimap may sit on the
-- bundle button: that is the player's own arrangement, not the panel's doing.)
local function PanelInTheWay()
	local x, y = Bundle():GetCenter()
	local f = M.MouseTarget(x, y)
	while f do
		if f == Popup() then return true end
		f = f:GetParent()
	end
	return false
end

local function Anchors(frame)
	local point, _, relPoint = frame:GetPoint(1)
	return point .. ">" .. relPoint
end

-- ---------------------------------------------------------------------------
-- Start-up: what is gathered and what is left alone
-- ---------------------------------------------------------------------------

Scenario("defaults: the other addons' buttons gathered, the game's own left alone", function()
	local ns = Boot({ before = function()
		StandardButtons()
		M.HandButton("QuestieFrame12", { size = 24 }) -- a map pin (a name ending in a number)
		M.HandButton("GatherMatePin", { size = 24 }) -- a gathering pin
		M.HandButton("NoClickMinimapThing", { noClick = true }) -- not a button anyone clicks
		M.HandButton("BigMinimapPanel", { size = 80 }) -- a panel, not a button
		M.HandButton("TinyMinimapDot", { size = 12 })
		M.HandButton("NarrowMinimapStrip", { width = 10, height = 30 })
		M.HandButton("FlatMinimapStrip", { width = 30, height = 10 })
		M.HandButton("WideMinimapStrip", { width = 70, height = 30 })
		M.HandButton("TallMinimapStrip", { width = 30, height = 70 })
		M.HandButton("BackdropMinimapButton", { parent = MinimapBackdrop })
	end })
	eq(Names(ns), "BackdropMinimapButton,LibDBIcon10_DBM,GatherPathMinimapButton,TallyMinimapButton,LibDBIcon10_TradeSkillMaster",
		"five found, A to Z by name, one of them on the minimap's backdrop")
	for _, name in ipairs({ "GatherPathMinimapButton", "TallyMinimapButton", "LibDBIcon10_DBM", "LibDBIcon10_TradeSkillMaster" }) do
		ok(In(_G[name]), name .. " is in the panel")
	end
	ok(In(BackdropMinimapButton), "the one on the backdrop too")
	eq(LibDBIcon10_DBM:GetFrameStrata(), Popup():GetFrameStrata(), "a library button, though its strata was pinned, sits on the panel's layer")
	for _, name in ipairs({ "QuestieFrame12", "GatherMatePin", "NoClickMinimapThing", "BigMinimapPanel", "TinyMinimapDot",
		"NarrowMinimapStrip", "FlatMinimapStrip", "WideMinimapStrip", "TallMinimapStrip" }) do
		eq(_G[name]:GetParent(), name == "BackdropMinimapButton" and MinimapBackdrop or Minimap, name .. " stays on the minimap")
		eq(ns.Collector.Get(name), nil, name .. " not even listed")
	end
	for _, b in ipairs(M.gameButtons) do
		eq(b:GetParent(), Minimap, b:GetName() .. ": the game's own stays")
	end
	eq(Bundle():GetParent(), Minimap, "the bundle button is on the minimap")
	ok(Bundle():IsShown(), "and shown")
	eq(ns.Collector.Get("MinimapBundleButton"), nil, "and never gathers itself")
	eq(MinimapBundleDB.schema, 1, "schema")
	eq(ns.settings.columns, 4, "4 per row")
	eq(ns.settings.sort, "name", "A to Z")
	eq(ns.settings.hover, true, "opens on pointing")
	ok(not Open(), "the panel waits to be opened")
	eq(ns.title, "MinimapBundle", "one word")
end)

Scenario("gathering saved as off: at login the bundle button hides and every button stays on the minimap", function()
	local ns = BootQuiet({ db = { welcomed = true, settings = { enabled = false } } })
	ok(not Bundle():IsShown(), "the bundle button is hidden")
	eq(TallyMinimapButton:GetParent(), Minimap, "buttons stay")
	eq(LibDBIcon10_DBM:GetParent(), Minimap, "library ones too")
	Slash("on")
	ok(Bundle():IsShown() and In(TallyMinimapButton), "/bundle on brings it all")
end)

Scenario("the welcome: once per account, naming the button and the command", function()
	Boot()
	eq(ChatCount("behind the MinimapBundle button"), 1, "said once")
	ok(Said("/bundle"), "names /bundle")
	ok(Said("right-click"), "names the right-click")
	eq(MinimapBundleDB.welcomed, true, "remembered")
	Boot({ db = MinimapBundleDB, reload = true })
	Wait(6)
	eq(#M.chat, 0, "nothing on the next login")
end)

Scenario("buttons that turn up later are found: the library's callback, another addon loading, a new zone", function()
	local ns = BootQuiet()
	eq(#ns.Collector.Entries(), 4, "four at first")
	M.LibIcon("Questie", "Questie") -- the library tells us at once
	Wait(0.2)
	ok(In(LibDBIcon10_Questie), "a library button is taken as soon as it is made")
	M.LoadLater("LateAddon", function() return M.HandButton("LateAddonMinimapButton", { angle = 100 }) end)
	Wait(0.3)
	ok(not In(LateAddonMinimapButton), "not before the half second after ADDON_LOADED")
	Wait(0.4)
	ok(In(LateAddonMinimapButton), "then taken")
	M.HandButton("ZoneMinimapButton", { angle = 140 })
	M.Fire("PLAYER_ENTERING_WORLD", false, true)
	Wait(1.2)
	ok(In(ZoneMinimapButton), "a loading screen looks again")
	eq(#ns.Collector.Entries(), 7, "seven now")
end)

Scenario("the shared minimap buttons of other addons (ClearView's, say) are gathered by name", function()
	local ns = BootQuiet({ before = function()
		local b = M.HandButton("ClearViewMinimapButton", { angle = 285, displayName = "ClearView" })
		b:RegisterForDrag("LeftButton")
	end })
	local entry = ns.Collector.Get("ClearViewMinimapButton")
	ok(entry ~= nil, "found")
	eq(entry and entry.label, "ClearView", "its label is the name it gives itself")
	ok(In(ClearViewMinimapButton), "in the panel")
end)

-- ---------------------------------------------------------------------------
-- The panel
-- ---------------------------------------------------------------------------

Scenario("pointing opens the panel beside the button, away from the minimap; it closes 0.4 s after the mouse leaves", function()
	local ns = BootQuiet()
	Hover()
	ok(Open(), "open while pointing")
	eq(Popup():GetAlpha(), 1, "faded in")
	ok(Bundle().highlightLocked, "the button glows while it is open")
	local point, rel, relPoint = Popup():GetPoint(1)
	eq(rel, Bundle(), "hangs from the bundle button")
	eq(point .. ">" .. relPoint, "TOPRIGHT>TOPLEFT", "the button is low left of the minimap: the panel opens to its left")
	ok(Popup():GetRight() <= Bundle():GetLeft(), "it does not cover the button")
	Wait(2)
	ok(Open(), "stays while the mouse stays")
	-- Onto the panel itself: still open.
	M.PointAt(Popup())
	M.Leave(Bundle())
	Wait(1)
	ok(Open(), "the mouse on the panel keeps it open")
	-- Just off its edge (8 px of grace): still open.
	M.cursorX, M.cursorY = Popup():GetLeft() - 6, Popup():GetTop() - 10
	Wait(1)
	ok(Open(), "a few pixels off the edge still count")
	M.PointAway()
	Wait(0.3)
	ok(Popup():IsShown(), "not yet after 0.3 s")
	Wait(0.4)
	ok(not Popup():IsShown(), "closed after 0.4 s and a short fade")
	ok(not Bundle().highlightLocked, "the glow goes")
end)

Scenario("a click keeps the panel open (gold border); another click lets it close", function()
	local ns = BootQuiet()
	Hover()
	Bundle():Click("LeftButton")
	ok(ns.Popup.IsPinned(), "kept open")
	eq(Popup().borderColor[1], 1, "gold border")
	Away(3)
	ok(Open(), "stays open with the mouse away")
	Hover()
	Bundle():Click("LeftButton")
	ok(not ns.Popup.IsPinned(), "let go")
	ok(Open(), "stays while the mouse is on the button")
	ok(Popup().borderColor[1] < 1, "the usual border")
	Away(1)
	ok(not Popup():IsShown(), "then closes by itself")
end)

Scenario("open on mouse-over off: pointing does nothing, a click opens it and keeps it open", function()
	local ns = BootQuiet()
	Slash("hover off")
	eq(ns.settings.hover, false, "off")
	ok(Said("Click the bundle button to open it."), "says how to open it now")
	Hover()
	ok(not Open(), "pointing does not open it")
	Bundle():Click("LeftButton")
	Wait(0.2)
	ok(Open() and ns.Popup.IsPinned(), "a click opens it and keeps it open")
	Away(2)
	ok(Open(), "stays")
	Hover()
	Bundle():Click("LeftButton")
	Wait(0.5)
	ok(not Popup():IsShown(), "the second click closes it at once (pointing would not keep it)")
	Slash("hover")
	ok(string.find(LastChat(), "Use", 1, true) ~= nil, "a bare /bundle hover says how")
end)

Scenario("the panel lays the buttons out in rows of the chosen width, each in the middle of its cell", function()
	local ns = BootQuiet({ before = function()
		for i = 1, 6 do M.HandButton("Addon" .. string.char(64 + i) .. "MinimapButton", { angle = i * 30 }) end
	end })
	Hover()
	near(Popup():GetWidth(), 9 * 2 + 4 * 36, 0.01, "four across")
	near(Popup():GetHeight(), 9 * 2 + 2 * 36, 0.01, "two rows")
	for i, entry in ipairs(ns.Collector.Entries()) do
		local x, y = Cell(entry.frame)
		local column, row = (i - 1) % 4, math.floor((i - 1) / 4)
		near(x, 9 + column * 36 + 18, 0.01, entry.key .. " across")
		near(y, -(9 + row * 36 + 18), 0.01, entry.key .. " down")
		eq(entry.frame:GetAlpha(), 1, entry.key .. " fully visible")
		ok(entry.frame:GetFrameLevel() > Popup():GetFrameLevel(), entry.key .. " above the panel")
	end
	Slash("columns 2")
	eq(ns.settings.columns, 2, "two")
	near(Popup():GetWidth(), 9 * 2 + 2 * 36, 0.01, "two across")
	near(Popup():GetHeight(), 9 * 2 + 3 * 36, 0.01, "three rows")
	Slash("columns 8")
	near(Popup():GetWidth(), 9 * 2 + 6 * 36, 0.01, "never wider than the buttons it has")
end)

Scenario("a button its own addon hides gets no cell; shown again, it gets its cell back", function()
	local ns = BootQuiet()
	Hover()
	TallyMinimapButton:Hide()
	Wait(0.3)
	near(Popup():GetWidth(), 9 * 2 + 3 * 36, 0.01, "three across now")
	eq(Cell(GatherPathMinimapButton), 9 + 18 + 36, "the next one closes up")
	TallyMinimapButton:Show()
	Wait(0.3)
	near(Popup():GetWidth(), 9 * 2 + 4 * 36, 0.01, "four again")
	Slash("list")
	ok(Said("in the bundle"), "list")
	TallyMinimapButton:Hide()
	Slash("list")
	ok(Said("hidden by its own addon"), "list names a hidden one")
	Slash("status")
	ok(Said("3 buttons in the bundle, 1 hidden by its own addon, 0 on the minimap."), "status counts it apart")
end)

Scenario("no buttons at all: a small panel says so", function()
	local ns = BootQuiet({ before = false })
	Hover()
	ok(Open(), "opens")
	near(Popup():GetWidth(), 190, 0.01, "a small panel")
	Bundle():GetScript("OnEnter")(Bundle())
	ok(string.find(Tooltip(), "0 addon buttons", 1, true) ~= nil, "the tooltip counts none")
end)

Scenario("the panel stays open while the mouse is on a menu a gathered button opened", function()
	local ns = BootQuiet()
	Hover()
	local menu = CreateFrame("Frame", "SomeMenu", UIParent)
	menu:SetFrameStrata("FULLSCREEN_DIALOG")
	M.PointAway()
	M.focus = menu
	Wait(2)
	ok(Open(), "the menu keeps it open")
	M.focus = WorldFrame
	Wait(1)
	ok(not Popup():IsShown(), "closes once the mouse leaves the menu")
	-- A menu the game forbids addons to ask about: no error, it simply does not count.
	Hover()
	M.PointAway()
	M.focus = ForbiddenThing
	Wait(1)
	ok(not Popup():IsShown(), "a forbidden frame under the mouse is not a menu")
end)

Scenario("the panel opens away from the minimap where there is room, and otherwise on another side, never off the screen", function()
	local ns = BootQuiet()
	local cases = {
		-- In the open, upper left of the middle: room everywhere, so always away from the minimap.
		{ 800, 700, 0, "TOPLEFT>TOPRIGHT", "in the open, right of the minimap: opens to the right" },
		{ 800, 700, 180, "TOPRIGHT>TOPLEFT", "left of it: to the left" },
		{ 800, 700, 270, "TOPLEFT>BOTTOMLEFT", "below it: downwards" },
		{ 800, 700, 90, "BOTTOMLEFT>TOPLEFT", "above it: upwards" },
		-- In the top right corner (where the game puts it): no room above it, or to its right.
		{ 1800, 960, 0, "TOPRIGHT>BOTTOMRIGHT", "top right corner, the button on its right: no room there, so downwards, growing left" },
		{ 1800, 960, 90, "TOPRIGHT>TOPLEFT", "the button on top: no room above, so to the left, hanging down" },
		{ 1800, 960, 180, "TOPRIGHT>TOPLEFT", "on its left: room there" },
		{ 1800, 960, 270, "TOPRIGHT>BOTTOMRIGHT", "below it: room there" },
		{ 1800, 960, 225, "TOPRIGHT>TOPLEFT", "the first place: to the left" },
		-- In the bottom left corner: no room below it, or to its left.
		{ 120, 120, 270, "BOTTOMLEFT>BOTTOMRIGHT", "bottom left corner, the button below: to the right, standing up" },
		{ 120, 120, 180, "BOTTOMLEFT>TOPLEFT", "the button on its left: upwards, growing right" },
		{ 120, 120, 90, "BOTTOMLEFT>TOPLEFT", "above it: room there" },
	}
	for _, case in ipairs(cases) do
		Minimap.cx, Minimap.cy = case[1], case[2]
		ns.db.minimap.angle = case[3]
		ns.MinimapButton.Place(Bundle())
		Hover()
		eq(Anchors(Popup()), case[4], case[5])
		ok(OnScreen(Popup()), case[5] .. ": on the screen")
		ok(not Overlap(Popup(), Bundle()), case[5] .. ": clear of the button")
		Away(1)
	end
end)

Scenario("the bundle button can always be clicked and dragged: wherever it and the minimap are, the open panel never covers it", function()
	local ns = BootQuiet()
	local spots = {
		{ 1800, 960, "top right" }, { 120, 960, "top left" }, { 120, 120, "bottom left" },
		{ 1800, 120, "bottom right" }, { 960, 540, "middle" }, { 960, 960, "top middle" },
	}
	for _, spot in ipairs(spots) do
		Minimap.cx, Minimap.cy = spot[1], spot[2]
		for _, columns in ipairs({ 1, 4 }) do
			ns.SetColumns(columns)
			for place = 0, 345, 15 do
				ns.SetPlace(place)
				Hover()
				local where = spot[3] .. ", " .. columns .. " per row, place " .. place
				ok(Open(), where .. ": open")
				ok(Reachable(), where .. ": the mouse reaches the bundle button")
				ok(not Overlap(Popup(), Bundle()), where .. ": the panel does not cover it")
				ok(Beside(Popup(), Bundle()), where .. ": the panel is right beside it")
				ok(OnScreen(Popup()), where .. ": the panel fits on the screen where it is put")
				Away(1)
			end
		end
	end
end)

Scenario("reported: the bundle button on top of a minimap in the top right corner could not be clicked or dragged once the panel opened", function()
	local ns = BootQuiet()
	Slash("place top")
	near(MinimapBundleDB.minimap.angle, 90, 1e-9, "on top of the minimap")
	Hover()
	ok(Open(), "pointing opens the panel")
	ok(not Overlap(Popup(), Bundle()), "the panel is not over the button")
	ok(Reachable(), "the mouse still reaches the button")
	-- The drag goes to whatever the mouse reaches there.
	local x, y = Bundle():GetCenter()
	local target = M.MouseTarget(x, y)
	M.BeginDrag(target)
	ok(not Popup():IsShown(), "the drag closes the panel")
	M.cursorX, M.cursorY = Minimap.cx - 100, Minimap.cy
	Wait(0.1)
	near(MinimapBundleDB.minimap.angle, 180, 0.01, "dragged round to the left")
	M.EndDrag(target)
	-- Clicks reach it too: keep it open, let it close, options.
	Slash("place top")
	Hover()
	Bundle():Click("LeftButton")
	ok(ns.Popup.IsPinned(), "kept open")
	ok(Reachable(), "kept open, the button can still be clicked")
	Bundle():Click("RightButton")
	ok(ns.Options.IsShown(), "right-click: the settings")
	ns.Options.Toggle()
	-- Only a click opens it: the same.
	Away(1)
	Bundle():Click("LeftButton")
	Wait(0.5)
	Slash("hover off")
	Bundle():Click("LeftButton")
	Wait(0.2)
	ok(Open() and ns.Popup.IsPinned(), "a click opened it")
	ok(Reachable(), "and the next click can reach the button")
	-- On the right of the minimap, against the screen's right edge: the same.
	Away(1)
	Bundle():Click("LeftButton")
	Wait(0.5)
	Slash("hover on")
	Slash("place right")
	Hover()
	ok(Reachable() and not Overlap(Popup(), Bundle()), "the button on the right: still reachable")
end)

Scenario("a panel that grows while open (an addon shows its button again) moves to where it fits, clear of the bundle button", function()
	local ns = BootQuiet()
	Minimap.cx, Minimap.cy = 960, 900
	Slash("columns 1")
	Slash("place top")
	LibDBIcon10_DBM:Hide()
	LibDBIcon10_TradeSkillMaster:Hide()
	TallyMinimapButton:Hide()
	Hover()
	eq(Anchors(Popup()), "BOTTOMLEFT>TOPLEFT", "one button: room above, so upwards")
	LibDBIcon10_DBM:Show()
	LibDBIcon10_TradeSkillMaster:Show()
	TallyMinimapButton:Show()
	Wait(0.3)
	near(Popup():GetHeight(), 9 * 2 + 4 * 36, 0.01, "four rows now")
	eq(Anchors(Popup()), "TOPLEFT>TOPRIGHT", "no room above any more: to the side, towards the middle")
	ok(not Overlap(Popup(), Bundle()), "clear of the button")
	ok(Reachable(), "the button can be clicked")
	ok(OnScreen(Popup()), "on the screen")
	TallyMinimapButton:Hide()
	LibDBIcon10_DBM:Hide()
	LibDBIcon10_TradeSkillMaster:Hide()
	Wait(0.3)
	eq(Anchors(Popup()), "BOTTOMLEFT>TOPLEFT", "small again: back above")
end)

Scenario("a panel kept open while the minimap is moved (Edit Mode) finds its place again, clear of the bundle button", function()
	local ns = BootQuiet()
	Minimap.cx, Minimap.cy = 800, 700
	Slash("place top")
	Hover()
	Bundle():Click("LeftButton")
	eq(Anchors(Popup()), "BOTTOMLEFT>TOPLEFT", "in the open: upwards")
	Away(1)
	ok(Open(), "kept open")
	-- The player drags the minimap into the top right corner.
	Minimap.cx, Minimap.cy = 1800, 960
	Wait(0.3)
	eq(Anchors(Popup()), "TOPRIGHT>TOPLEFT", "in the corner: to the left, hanging down")
	ok(not Overlap(Popup(), Bundle()), "clear of the button")
	ok(Reachable(), "so the click that lets it close reaches the button")
	Bundle():Click("LeftButton")
	Away(1)
	ok(not Popup():IsShown(), "closed")
	-- The interface scale changed with the panel open: it looks again too.
	Hover()
	Bundle():Click("LeftButton")
	local scale = M.uiScale
	M.uiScale = 0.8
	Wait(0.3)
	ok(ns.Popup.IsOpen(), "still open")
	M.uiScale = scale
	Wait(0.3)
	ok(not Overlap(Popup(), Bundle()), "clear of the button")
end)

Scenario("a screen too small for the panel on any side: the game pushes it onto the screen, still clear of the bundle button", function()
	local ns = BootQuiet({ before = function()
		for i = 1, 14 do M.HandButton("Many" .. string.char(64 + i) .. "MinimapButton", { angle = i * 24 }) end
	end })
	M.screenW, M.screenH = 800, 600
	Minimap.cx, Minimap.cy = 400, 300
	Slash("columns 1")
	Slash("place top")
	Hover()
	near(Popup():GetHeight(), 9 * 2 + 14 * 36, 0.01, "a tall panel")
	ok(not OnScreen(Popup()), "it fits nowhere as placed")
	eq(Anchors(Popup()), "TOPLEFT>TOPRIGHT", "beside the button, towards the middle")
	ok(not Overlap(Popup(), Bundle()), "pushed onto the screen, but not onto the button")
	ok(Reachable(), "the button can be clicked")
	ok(Beside(Popup(), Bundle()), "and the panel is right beside it")
	M.screenW, M.screenH = 1920, 1080
end)

Scenario("/bundle place: a number clockwise from the top, or a word; refusals say what to type", function()
	local ns = BootQuiet()
	Slash("place")
	ok(Said("The bundle button is at the bottom left of the minimap (225)."), "a bare /bundle place says where it is")
	ok(Said("/bundle place 45"), "with an example")
	local function At(dx, dy, what)
		local x, y = Bundle():GetCenter()
		near(x, Minimap.cx + dx, 0.01, what .. " across")
		near(y, Minimap.cy + dy, 0.01, what .. " up")
	end
	Slash("place 0")
	near(MinimapBundleDB.minimap.angle, 90, 1e-9, "0, the top, is the shared button's 90")
	At(0, 75, "0: the top")
	ok(Said("The bundle button is at the top of the minimap (0)."), "says so")
	Slash("place 90")
	At(75, 0, "90: the right")
	Slash("place 180")
	At(0, -75, "180: the bottom")
	Slash("place 270")
	At(-75, 0, "270: the left")
	Slash("place 360")
	At(0, 75, "360: the top again")
	Slash("place 45")
	near(ns.GetPlace(), 45, 1e-9, "45")
	ok(Said("at the top right of the minimap (45)"), "named")
	for _, case in ipairs({ { "top right", 45 }, { "bottom-left", 225 }, { "topleft", 315 }, { "RIGHT", 90 }, { "Bottom Right", 135 }, { "bottom", 180 } }) do
		Slash("place " .. case[1])
		near(ns.GetPlace(), case[2], 1e-9, "the word " .. case[1])
	end
	-- A dragged place is seldom a whole number: said rounded, 359.7 as the top.
	ns.SetPlace(44.6)
	Slash("place")
	ok(string.find(LastChat(), "at the top right of the minimap (45).", 1, true) ~= nil, "44.6 said as 45")
	ns.SetPlace(359.7)
	Slash("place")
	ok(string.find(LastChat(), "at the top of the minimap (0).", 1, true) ~= nil, "359.7 said as 0, the top")
	Slash("position 10")
	near(ns.GetPlace(), 10, 1e-9, "also /bundle position")
	Slash("angle 20")
	near(ns.GetPlace(), 20, 1e-9, "and /bundle angle")
	for _, bad in ipairs({ "nan", "inf", "1e309", "-5", "400", "north", "12 o'clock" }) do
		local before = #M.chat
		Slash("place " .. bad)
		near(ns.GetPlace(), 20, 1e-9, "\"" .. bad .. "\" refused")
		ok(#M.chat > before and string.find(LastChat(), "Give a number from 0 to 359", 1, true) ~= nil, "\"" .. bad .. "\": says what to type")
	end
	ok(ns.Finite(MinimapBundleDB.minimap.angle), "the saved angle stays a plain number")
	Slash("status")
	ok(Said("order A to Z. The bundle button is at the top of the minimap (20)."), "/bundle status says where it is")
	Slash("help")
	ok(Said("/bundle place <0 to 359>"), "/bundle help lists it")
	ok(ns.SetPlace(0 / 0) == false and ns.SetPlace(math.huge) == false and ns.SetPlace("10") == false, "the setter refuses NaN, infinity and text")
	near(ns.GetPlace(), 20, 1e-9, "unchanged")
	ok(ns.SetPlace(M.Secret(30)) == false, "and a secret value")
	Slash("off")
	Slash("place 100")
	near(ns.GetPlace(), 100, 1e-9, "kept while gathering is off")
	Slash("on")
	At(math.cos(math.rad(-10)) * 75, math.sin(math.rad(-10)) * 75, "there when it comes back")
	Slash("reset")
	near(ns.GetPlace(), 225, 1e-9, "reset: back to the bottom left")
end)

Scenario("an addon that moves or re-parents its button while it is gathered: put straight back in its cell", function()
	local ns = BootQuiet()
	Hover()
	local x, y = Cell(TallyMinimapButton)
	M.Reanchor(TallyMinimapButton, 200)
	local x2, y2 = Cell(TallyMinimapButton)
	eq(x2, x, "back in its cell across")
	eq(y2, y, "and down")
	TallyMinimapButton:SetParent(Minimap)
	ok(In(TallyMinimapButton), "taken back into the panel")
	eq(Cell(TallyMinimapButton), x, "in its cell")
	-- Its addon gives it another drag handler while it is in the panel: kept for when it goes back.
	local newDrag = function() end
	TallyMinimapButton:SetScript("OnDragStart", newDrag)
	eq(TallyMinimapButton:GetScript("OnDragStart"), ns.Collector.Get("TallyMinimapButton").dragStart, "in the panel, a drag still rearranges")
	Slash("leave tally")
	local _, rel, _, hx, hy = TallyMinimapButton:GetPoint(1)
	eq(rel, Minimap, "put back on the minimap, not where the panel had it")
	near(hx, math.cos(math.rad(60)) * 75, 0.01, "at its own place across")
	near(hy, math.sin(math.rad(60)) * 75, 0.01, "and up")
	eq(TallyMinimapButton:GetScript("OnDragStart"), newDrag, "with the drag handler its addon last gave it")
	Slash("take tally")
	-- A library button the library refreshes: back in its cell, its fade-out stopped.
	LibDBIcon10_DBM.fadeOut:Play()
	LibDBIcon10_DBM:SetAlpha(0)
	M.lib:Refresh("DBM")
	ok(In(LibDBIcon10_DBM), "still in the panel")
	ok(Cell(LibDBIcon10_DBM) ~= nil, "in a cell")
	Slash("columns 3")
	eq(LibDBIcon10_DBM:GetAlpha(), 1, "visible in the panel, though the library had faded it")
	ok(not LibDBIcon10_DBM.fadeOut:IsPlaying(), "its fade stopped")
end)

Scenario("the tooltip: the count and what each click does; beside the panel, covering neither", function()
	local ns = BootQuiet()
	Hover()
	local t = Tooltip()
	ok(string.find(t, "MinimapBundle", 1, true) == 1, "titled MinimapBundle")
	ok(string.find(t, "4 addon buttons", 1, true) ~= nil, "counts four")
	ok(string.find(t, "Click: keep it open", 1, true) ~= nil, "click")
	ok(string.find(t, "Right-click: options", 1, true) ~= nil, "right-click")
	local point, rel, relPoint = GameTooltip:GetPoint(1)
	eq(rel, Popup(), "anchored to the panel")
	eq(point .. ">" .. relPoint, "TOPRIGHT>BOTTOMRIGHT", "under it, since it hangs down")
	Bundle():Click("LeftButton")
	M.Enter(Bundle())
	ok(string.find(Tooltip(), "Click: let it close again", 1, true) ~= nil, "when kept open")
	Slash("hover off")
	Bundle():Click("LeftButton")
	Wait(0.5)
	M.Enter(Bundle())
	ok(string.find(Tooltip(), "Click: open", 1, true) ~= nil, "when only a click opens it")
	eq(GameTooltip:GetAnchorType(), "ANCHOR_LEFT", "beside the button when the panel is shut")
end)

Scenario("dragging the bundle button: the panel closes, the button goes round the minimap, the place is kept", function()
	local ns = BootQuiet()
	Hover()
	Bundle():Click("LeftButton")
	M.BeginDrag(Bundle())
	ok(not Popup():IsShown(), "the panel closes at once")
	ok(not ns.Popup.IsPinned(), "and is not kept open")
	M.cursorX, M.cursorY = Minimap.cx + 100, Minimap.cy
	Wait(0.1)
	near(MinimapBundleDB.minimap.angle, 0, 0.01, "dragged to the right")
	local x = Bundle():GetCenter()
	near(x, Minimap.cx + 75, 0.01, "on the minimap's edge")
	M.EndDrag(Bundle())
	Wait(0.1)
	near(MinimapBundleDB.minimap.angle, 0, 0.01, "kept")
	Slash("reset")
	near(MinimapBundleDB.minimap.angle, 225, 0.01, "reset puts it back")
end)

-- ---------------------------------------------------------------------------
-- The order
-- ---------------------------------------------------------------------------

Scenario("order: A to Z, Z to A, favorites first with a star", function()
	local ns = BootQuiet()
	eq(Names(ns), "LibDBIcon10_DBM,GatherPathMinimapButton,TallyMinimapButton,LibDBIcon10_TradeSkillMaster", "A to Z by label")
	Slash("sort reverse")
	eq(Names(ns), "LibDBIcon10_TradeSkillMaster,TallyMinimapButton,GatherPathMinimapButton,LibDBIcon10_DBM", "Z to A")
	Slash("favorite gather")
	eq(Names(ns), "GatherPathMinimapButton,LibDBIcon10_TradeSkillMaster,TallyMinimapButton,LibDBIcon10_DBM", "the favorite first")
	ok(Said("Gather Path is a favorite"), "said, with its readable name")
	Hover()
	local x, y = Cell(GatherPathMinimapButton)
	near(x, 27, 0.01, "in the first cell")
	ok(ns.db.favorites.GatherPathMinimapButton == true, "saved")
	Slash("unfavorite Gather Path")
	eq(ns.db.favorites.GatherPathMinimapButton, nil, "not any more")
	Slash("sort az")
	eq(ns.settings.sort, "name", "az means A to Z")
	Slash("sort sideways")
	ok(string.find(LastChat(), "/bundle sort name", 1, true) ~= nil, "a wrong word says what to type")
	eq(ns.settings.sort, "name", "and changes nothing")
end)

Scenario("in the panel: a gold star on each favorite's cell; a gold square and a cover while a button is dragged", function()
	local ns = BootQuiet()
	Slash("favorite tally")
	Slash("favorite DBM")
	Hover()
	local stars, held, catcher = ns.Popup.Marks()
	local shown = 0
	for _, star in ipairs(stars) do
		if star:IsShown() then
			shown = shown + 1
			eq(star.atlas, "auctionhouse-icon-favorite", "the game's gold star")
		end
	end
	eq(shown, 2, "two stars")
	local _, rel, relPoint, x, y = stars[1]:GetPoint(1)
	ok(rel == Popup() and relPoint == "TOPLEFT", "placed on the panel")
	near(x, 27 - 12, 0.01, "on the first cell's left")
	near(y, -27 + 12, 0.01, "and top")
	Slash("unfavorite DBM")
	shown = 0
	for _, star in ipairs(stars) do
		if star:IsShown() then shown = shown + 1 end
	end
	eq(shown, 1, "one star after one is undone")
	ok(not held:IsShown() and not catcher:IsShown(), "no drag marks")
	Bundle():Click("LeftButton")
	M.BeginDrag(GatherPathMinimapButton)
	ok(held:IsShown(), "the gold square behind the dragged button")
	ok(catcher:IsShown(), "and the cover, so no other button reacts")
	local _, _, _, hx, hy = held:GetPoint(1)
	local cx, cy = Cell(GatherPathMinimapButton)
	ok(hx == cx and hy == cy, "under the dragged button")
	M.EndDrag(GatherPathMinimapButton)
	ok(not held:IsShown() and not catcher:IsShown(), "gone when it ends")
	-- A click on the cover (a drag left hanging) lets go of it.
	M.BeginDrag(GatherPathMinimapButton)
	catcher:GetScript("OnMouseDown")(catcher, "LeftButton")
	ok(not ns.Popup.IsDragging() and not catcher:IsShown(), "a click on the cover ends a hanging drag")
	M.mouseDown.LeftButton = false
end)

Scenario("your own order: dragging a button onto another cell; the others make room; the place is kept", function()
	local ns = BootQuiet()
	Hover()
	Bundle():Click("LeftButton") -- keep it open
	local entries = ns.Collector.Entries()
	eq(entries[1].key, "LibDBIcon10_DBM", "DBM first")
	local tsm = LibDBIcon10_TradeSkillMaster
	M.BeginDrag(tsm)
	ok(ns.Popup.IsDragging(), "a drag in the panel")
	ok(not tsm.libDragging, "the library's own drag (round the minimap) does not run")
	-- Over the first cell.
	M.cursorX, M.cursorY = Popup():GetLeft() + 27, Popup():GetTop() - 27
	Wait(0.1)
	eq(Names(ns), "LibDBIcon10_TradeSkillMaster,LibDBIcon10_DBM,GatherPathMinimapButton,TallyMinimapButton", "it takes the first place, the others move along")
	eq(ns.settings.sort, "custom", "the order is your own now")
	eq(Cell(tsm), 27, "it sits in the first cell already")
	M.EndDrag(tsm)
	ok(not ns.Popup.IsDragging(), "done")
	eq(tsm.icon.pressed, false, "the library's icon is not left pressed in")
	eq(table.concat(MinimapBundleDB.order, ","), "LibDBIcon10_TradeSkillMaster,LibDBIcon10_DBM,GatherPathMinimapButton,TallyMinimapButton", "saved")
	-- After a reload, the same order.
	ns = Boot({ db = MinimapBundleDB, reload = true })
	eq(Names(ns), "LibDBIcon10_TradeSkillMaster,LibDBIcon10_DBM,GatherPathMinimapButton,TallyMinimapButton", "kept across a reload")
end)

Scenario("your own order keeps the places of buttons whose addons are off this session", function()
	local ns = BootQuiet({ db = { welcomed = true, settings = { sort = "custom" },
		order = { "TallyMinimapButton", "GoneAddonMinimapButton", "LibDBIcon10_DBM", "GatherPathMinimapButton", "LibDBIcon10_TradeSkillMaster" } } })
	eq(Names(ns), "TallyMinimapButton,LibDBIcon10_DBM,GatherPathMinimapButton,LibDBIcon10_TradeSkillMaster", "the saved order")
	Slash("move TradeSkill 1")
	eq(Names(ns), "LibDBIcon10_TradeSkillMaster,TallyMinimapButton,LibDBIcon10_DBM,GatherPathMinimapButton", "moved")
	eq(table.concat(MinimapBundleDB.order, ","), "LibDBIcon10_TradeSkillMaster,TallyMinimapButton,GoneAddonMinimapButton,LibDBIcon10_DBM,GatherPathMinimapButton",
		"the missing one stays behind the same neighbour")
end)

Scenario("/bundle move: a place in the order; favorites stay in front; refusals say what to type", function()
	local ns = BootQuiet()
	Slash("favorite DBM")
	Slash("move Tally 1")
	eq(Names(ns), "LibDBIcon10_DBM,TallyMinimapButton,GatherPathMinimapButton,LibDBIcon10_TradeSkillMaster", "after the favorite")
	ok(Said("Tally is number 2 of 4 (favorites come first)"), "says why it is second")
	Slash("move DBM 4")
	eq(ns.Collector.IndexOf(ns.Collector.Get("LibDBIcon10_DBM")), 1, "a favorite stays at the front")
	ok(Said("favorites stay together at the front"), "and says so")
	Slash("move Tally")
	ok(string.find(LastChat(), "/bundle move DBM 1", 1, true) ~= nil, "no place: an example")
	Slash("move Tally 9")
	ok(string.find(LastChat(), "from 1 to 4", 1, true) ~= nil, "out of range")
	Slash("move Nothing 1")
	ok(string.find(LastChat(), "no button called", 1, true) ~= nil, "no such button")
	Slash("move M 1")
	ok(string.find(LastChat(), "could be", 1, true) ~= nil, "a part of several names asks for more")
	Slash("favorite")
	ok(string.find(LastChat(), "say which button", 1, true) ~= nil, "no name")
	-- Names with a | in them are shown as they are, not as the game's codes.
	M.HandButton("PipeAMinimapButton", { displayName = "Pipe|A" })
	M.HandButton("PipeBMinimapButton", { displayName = "Pipe|B" })
	Slash("list")
	Slash("favorite Pipe")
	ok(string.find(LastChat(), "could be Pipe||A, Pipe||B", 1, true) ~= nil, "candidates escaped: " .. LastChat())
	Slash("favorite Pipe|A")
	ok(Said("Pipe||A is a favorite"), "the label escaped")
end)

Scenario("a drag whose release is missed, or that wanders off the panel, ends cleanly", function()
	local ns = BootQuiet()
	Hover()
	Bundle():Click("LeftButton")
	local before = Names(ns)
	M.BeginDrag(GatherPathMinimapButton)
	M.cursorX, M.cursorY = 100, 100 -- far away
	Wait(0.2)
	eq(Names(ns), before, "nothing moves while it is far off")
	M.mouseDown.LeftButton = false -- the release happened somewhere the button did not hear
	Wait(0.1)
	ok(not ns.Popup.IsDragging(), "the drag ends by itself")
	-- The library takes its drag handlers back on a refresh: in the panel, a drag still rearranges.
	M.lib:Unlock("DBM")
	eq(LibDBIcon10_DBM:GetScript("OnDragStart"), ns.Collector.Get("LibDBIcon10_DBM").dragStart, "the panel's drag stays")
	M.lib:Lock("DBM")
	eq(LibDBIcon10_DBM:GetScript("OnDragStart"), ns.Collector.Get("LibDBIcon10_DBM").dragStart, "even after a lock")
	Slash("off")
	eq(LibDBIcon10_DBM:GetScript("OnDragStart"), nil, "back on the minimap: locked, as the library last left it")
	Slash("on")
	M.lib:Unlock("DBM")
	Slash("off")
	eq(LibDBIcon10_DBM:GetScript("OnDragStart"), M.lib.dragStart, "unlocked: the library's drag is back")
end)

-- ---------------------------------------------------------------------------
-- Gathering on and off, leaving buttons out
-- ---------------------------------------------------------------------------

Scenario("off puts every button back exactly as it was; on gathers them again", function()
	local homes = {}
	local ns = BootQuiet({ before = function()
		StandardButtons()
		for _, name in ipairs({ "GatherPathMinimapButton", "TallyMinimapButton", "LibDBIcon10_DBM", "LibDBIcon10_TradeSkillMaster" }) do
			local f = _G[name]
			local p = { f:GetPoint(1) }
			homes[name] = { parent = f:GetParent(), strata = f:GetFrameStrata(), level = f:GetFrameLevel(), point = p, drag = f:GetScript("OnDragStart"), fixed = f.fixedStrata == true }
		end
	end })
	Hover()
	Slash("off")
	ok(Said("every button is back on the minimap"), "said")
	ok(not Popup():IsShown(), "the panel closes")
	ok(not Bundle():IsShown(), "the bundle button hides")
	for name, home in pairs(homes) do
		local f = _G[name]
		eq(f:GetParent(), home.parent, name .. ": its parent")
		eq(f:GetFrameStrata(), home.strata, name .. ": its strata")
		eq(f:GetFrameLevel(), home.level, name .. ": its level")
		local p = { f:GetPoint(1) }
		ok(p[1] == home.point[1] and p[2] == home.point[2] and p[3] == home.point[3] and p[4] == home.point[4] and p[5] == home.point[5], name .. ": its anchor")
		eq(f:GetScript("OnDragStart"), home.drag, name .. ": its own drag handler")
		eq(f.fixedStrata == true, home.fixed, name .. ": its strata pinned as before (the library's are)")
		ok(not ns.Collector.Get(name).collected, name .. " not gathered")
	end
	eq(M.lib.refreshed > 0, true, "the library was asked to put its buttons right")
	Hover()
	ok(not Open(), "nothing opens while off")
	Slash("on")
	ok(Bundle():IsShown(), "the bundle button is back")
	for name in pairs(homes) do
		ok(In(_G[name]), name .. " gathered again")
	end
	Slash("status")
	ok(Said("4 buttons in the bundle"), "status counts them")
end)

Scenario("leaving one button on the minimap: /bundle leave and take, and the window's box", function()
	local ns = BootQuiet()
	Slash("leave tally")
	eq(TallyMinimapButton:GetParent(), Minimap, "back on the minimap")
	eq(ns.db.excluded.TallyMinimapButton, true, "saved")
	ok(Said("Tally stays on the minimap."), "said")
	Slash("list")
	ok(Said("on the minimap (left out)"), "list says so")
	Slash("take tally")
	ok(In(TallyMinimapButton), "taken back")
	eq(ns.db.excluded.TallyMinimapButton, nil, "saved")
	Window(ns)
	local row = Row(ns, "TallyMinimapButton")
	ok(row ~= nil, "a row for it")
	row.check:Click()
	eq(TallyMinimapButton:GetParent(), Minimap, "unticking leaves it on the minimap")
	eq(row.check:GetChecked(), false, "unticked")
	ok(not row.check.mark:IsShown(), "no tick drawn")
	row:GetScript("OnMouseUp")(row, "LeftButton")
	ok(In(TallyMinimapButton), "a click on its name ticks it again")
	ok(row.check.mark:IsShown(), "tick drawn")
end)

-- ---------------------------------------------------------------------------
-- Frames named by hand
-- ---------------------------------------------------------------------------

Scenario("/bundle add takes in a frame the scan does not recognise; it is found again after a reload; remove lets it go", function()
	local ns = BootQuiet({ before = function()
		StandardButtons()
		M.HandButton("OddLauncher", { parent = MinimapBackdrop, size = 60, angle = 300 }) -- too big for the scan
	end })
	eq(OddLauncher:GetParent(), MinimapBackdrop, "not taken by itself")
	Slash("add OddLauncher")
	ok(In(OddLauncher), "taken in")
	ok(Said("\"OddLauncher\" added to the bundle."), "said")
	eq(MinimapBundleDB.manual.OddLauncher, true, "saved")
	Boot({ db = MinimapBundleDB, reload = true, before = function()
		M.HandButton("OddLauncher", { parent = MinimapBackdrop, size = 60, angle = 300 })
	end })
	ok(In(OddLauncher), "found again after a reload")
	Slash("remove OddLauncher")
	eq(OddLauncher:GetParent(), MinimapBackdrop, "back where it was")
	eq(MinimapBundleDB.manual.OddLauncher, nil, "forgotten")
	ok(Said("/bundle take OddLauncher"), "says how to take it back")
	Slash("remove NoSuchFrame")
	ok(string.find(LastChat(), "no button called \"NoSuchFrame\"", 1, true) ~= nil, "an unknown name")
end)

Scenario("/bundle add refuses the game's frames, the screen itself, and things that are not frames", function()
	local ns = BootQuiet()
	MinimapBundleNotAFrame = { GetObjectType = function() return "Table" end, IsObjectType = function() return false end }
	SomeTexture = UIParent:CreateTexture("SomeTexture")
	local cases = {
		{ "UIParent", "part of the game's own minimap or screen" },
		{ "Minimap", "part of the game's own minimap or screen" },
		{ "MinimapCluster", "part of the game's own minimap or screen" },
		{ "GameTimeFrame", "part of the game's own minimap or screen" },
		{ "PlayerFrame", "protected" },
		{ "MiniMapSecureThing", "protected" },
		{ "ForbiddenThing", "may not be touched" },
		{ "SomeTexture", "is not a frame" },
		{ "MinimapBundleNotAFrame", "is not a frame" },
		{ "MinimapBundleButton", "MinimapBundle's own button" },
		{ "MinimapBundlePopup", "MinimapBundle's own button" },
		{ "NoSuchFrameAtAll", "no frame called" },
	}
	for _, case in ipairs(cases) do
		Slash("add " .. case[1])
		ok(string.find(LastChat(), case[2], 1, true) ~= nil, case[1] .. ": " .. LastChat())
		eq(MinimapBundleDB.manual[case[1]], nil, case[1] .. " not saved")
	end
	eq(UIParent:GetParent(), nil, "the screen stays where it is")
	eq(Minimap:GetParent(), MinimapCluster, "the minimap stays")
	eq(#ns.Collector.Entries(), 4, "nothing new in the list")
	-- A frame that holds the panel (as UIParent does): refused even with a name the list does not know.
	ClusterAlias = MinimapCluster
	Slash("add ClusterAlias")
	ok(string.find(LastChat(), "part of the game's own minimap or screen", 1, true) ~= nil, "the minimap's cluster, by another name")
	ScreenHolder = UIParent
	Slash("add ScreenHolder")
	ok(Said("holds the panel itself") or Said("part of the game's own"), "a frame the panel sits in")
	-- Typed text with a | is shown as typed, not as a game code.
	Slash("add Bad|cffff0000Name")
	ok(string.find(LastChat(), "Bad||cffff0000Name", 1, true) ~= nil, "the | is doubled")
	Slash("add")
	ok(string.find(LastChat(), "/bundle add SomeAddonMinimapButton", 1, true) ~= nil, "no name: an example")
end)

Scenario("saved frames that may not be moved are ignored at load, without an error", function()
	local ns = BootQuiet({ db = { welcomed = true, manual = { UIParent = true, PlayerFrame = true, ForbiddenThing = true, Minimap = true, NotThere = true } } })
	eq(UIParent:GetParent(), nil, "the screen")
	eq(PlayerFrame:GetParent(), UIParent, "the player frame")
	eq(#ns.Collector.Entries(), 4, "only the real buttons")
	eq(#MinimapBundleDB.errors, 0, "no error")
end)

-- ---------------------------------------------------------------------------
-- The slash command
-- ---------------------------------------------------------------------------

Scenario("/bundle help, status, list and debug; an unknown command says what there is", function()
	local ns = BootQuiet()
	Slash("help")
	for _, word in ipairs({ "/bundle list", "/bundle on", "/bundle hover on", "/bundle columns", "/bundle sort name", "/bundle favorite",
		"/bundle move", "/bundle leave", "/bundle add", "/bundle status", "/bundle reset", "/bundle debug" }) do
		ok(Said(word), "help names " .. word)
	end
	Slash("status")
	ok(Said("Gathering |cff40ff40on|r"), "status: gathering on")
	ok(Said("4 per row, order A to Z"), "status: per row and order")
	ok(Said("The panel is closed."), "status: the panel")
	Slash("list")
	ok(Said("4 minimap buttons found. Order: A to Z."), "list: the count")
	ok(Said("1. Deadly Boss Mods |cff999999(LibDBIcon10_DBM)|r - in the bundle"), "list: each one")
	Slash("debug")
	ok(Said("LibDBIcon found"), "debug: the library")
	ok(Said("LibDBIcon10_DBM: in, parent MinimapBundlePopup, shown true, LibDBIcon"), "debug: each button")
	ok(Said("No errors logged."), "debug: no errors")
	Slash("dance")
	ok(Said("unknown command \"dance\""), "unknown")
	Slash("")
	ok(ns.Options.IsShown(), "a bare /bundle opens the window")
	Slash("")
	ok(not ns.Options.IsShown(), "and again closes it")
	eq(SLASH_MINIMAPBUNDLE1, "/bundle", "/bundle")
	eq(SLASH_MINIMAPBUNDLE2, "/minimapbundle", "/minimapbundle")
end)

Scenario("/bundle columns: 1 to 8; anything else is refused with an example", function()
	local ns = BootQuiet()
	for _, n in ipairs({ 1, 3, 8 }) do
		Slash("columns " .. n)
		eq(ns.settings.columns, n, "columns " .. n)
	end
	Slash("columns 2.6")
	eq(ns.settings.columns, 3, "rounded")
	for _, bad in ipairs({ "0", "9", "-1", "nan", "inf", "-inf", "four", "" }) do
		Slash("columns " .. bad)
		eq(ns.settings.columns, 3, "refused: " .. bad)
		ok(string.find(LastChat(), "/bundle columns 4", 1, true) ~= nil, "with an example: " .. bad)
	end
	eq(ns.SetColumns(0 / 0), false, "the setter refuses NaN")
	eq(ns.SetColumns(M.Secret(5)), false, "and a secret value")
	eq(ns.settings.columns, 3, "unchanged")
end)

Scenario("/bundle reset: the settings back, the button back in place, the lists kept", function()
	local ns = BootQuiet()
	Slash("off")
	Slash("hover off")
	Slash("columns 7")
	Slash("favorite tally")
	Slash("leave gather")
	Slash("move DBM 4")
	ns.db.minimap.angle = 10
	Slash("reset")
	eq(ns.settings.enabled, true, "on")
	eq(ns.settings.hover, true, "pointing opens it")
	eq(ns.settings.columns, 4, "four per row")
	eq(ns.settings.sort, "name", "A to Z")
	near(ns.db.minimap.angle, 225, 0.01, "the button's place")
	ok(Bundle():IsShown(), "the button shows")
	eq(ns.db.favorites.TallyMinimapButton, true, "favorites kept")
	eq(ns.db.excluded.GatherPathMinimapButton, true, "left-out buttons kept")
	eq(GatherPathMinimapButton:GetParent(), Minimap, "and still on the minimap")
	ok(#ns.db.order > 0, "the own order kept")
	ok(Said("Your favorites, your own order and the buttons you left on the minimap are kept."), "says what it kept")
end)

Scenario("nothing happens before login: the command waits for the addon to be ready", function()
	MinimapBundleDB = { welcomed = true }
	local ns = M.LoadAddon(ADDON_NAME, ADDON_FILES)
	Slash("list")
	eq(#M.chat, 0, "silent before login")
	M.Start(ADDON_NAME)
	Wait(1)
	Slash("list")
	ok(Said("minimap button"), "works after")
end)

-- ---------------------------------------------------------------------------
-- Saved data
-- ---------------------------------------------------------------------------

Scenario("saved data is repaired at load: wrong types, NaN, out of range, unknown keys, odd lists", function()
	local nan, inf = 0 / 0, 1 / 0
	local ns = BootQuiet({ db = {
		welcomed = "yes", schema = 7, leftover = { 1, 2 },
		settings = { enabled = "yes", hover = 1, columns = nan, closeDelay = -inf, sort = "random", oldKey = true },
		minimap = { angle = inf, hide = true, radius = 3 },
		excluded = { [1] = true, Good = true, Bad = "yes" },
		manual = "not a table",
		favorites = { TallyMinimapButton = true, [""] = true },
		order = { "A", "A", 3, "", "B" },
		errors = { "a string", { where = "x", message = "y" } },
	} })
	local db = MinimapBundleDB
	eq(db.leftover, nil, "unknown keys dropped")
	eq(db.settings.oldKey, nil, "unknown settings dropped")
	eq(db.settings.enabled, true, "enabled: a boolean")
	eq(db.settings.hover, true, "hover: a boolean")
	eq(db.settings.columns, 4, "columns: NaN reset")
	eq(db.settings.closeDelay, 0.4, "closeDelay: -inf reset")
	eq(db.settings.sort, "name", "sort: a known word")
	near(db.minimap.angle, 225, 0.01, "angle: inf reset")
	eq(db.minimap.hide, false, "the bundle button is never hidden")
	eq(db.minimap.radius, nil, "unknown button keys dropped")
	eq(db.excluded[1], nil, "lists: no number keys")
	eq(db.excluded.Bad, nil, "lists: only true")
	eq(db.excluded.Good, true, "lists: the good kept")
	eq(type(db.manual), "table", "manual: a table")
	eq(db.favorites[""], nil, "no empty names")
	eq(table.concat(db.order, ","), "A,B", "order: names, once each")
	eq(#db.errors, 1, "errors: only entries")
	eq(db.welcomed, true, "welcomed: \"yes\" did not count, so the welcome was said, and remembered")
	ok(Said("behind the MinimapBundle button"), "the welcome")
	eq(db.schema, 1, "schema")
	eq(#M.errors, 0, "no error on the way")
	ok(Bundle():IsShown(), "it all works")
	local x, y = Bundle():GetCenter()
	ok(x == x and y == y, "the button is somewhere real")
	MinimapBundleDB.errors = {} -- the one kept from the saved file was not this run's
end)

Scenario("numbers in range are kept, out of range clamped", function()
	BootQuiet({ db = { welcomed = true, settings = { columns = 12.7, closeDelay = 9 }, minimap = { angle = -90 } } })
	eq(MinimapBundleDB.settings.columns, 8, "columns clamped")
	eq(MinimapBundleDB.settings.closeDelay, 5, "closeDelay clamped")
	near(MinimapBundleDB.minimap.angle, 270, 0.01, "angle within a turn")
end)

Scenario("an earlier version's saved file loads as it is", function()
	local ns = BootQuiet({ db = {
		schema = 1, welcomed = true,
		settings = { enabled = true, hover = false, columns = 5, closeDelay = 0.4, sort = "custom" },
		minimap = { angle = 200.5, hide = false },
		excluded = { GatherPathMinimapButton = true }, manual = {}, favorites = { LibDBIcon10_DBM = true },
		order = { "TallyMinimapButton", "LibDBIcon10_TradeSkillMaster" }, errors = {},
	} })
	eq(ns.settings.hover, false, "hover kept")
	eq(ns.settings.columns, 5, "columns kept")
	eq(ns.settings.sort, "custom", "sort kept")
	near(ns.db.minimap.angle, 200.5, 0.001, "the button's place kept")
	eq(GatherPathMinimapButton:GetParent(), Minimap, "left out still")
	eq(Names(ns), "LibDBIcon10_DBM,TallyMinimapButton,LibDBIcon10_TradeSkillMaster,GatherPathMinimapButton", "favorite first, then the own order")
end)

-- ---------------------------------------------------------------------------
-- The settings window
-- ---------------------------------------------------------------------------

Scenario("the window: the game's portrait frame with the icon, the title, the version and the switch", function()
	local ns = BootQuiet()
	Bundle():Click("RightButton")
	ok(ns.Options.IsShown(), "right-click opens it")
	local f = MinimapBundleOptions
	eq(f.TitleContainer.TitleText.text, "MinimapBundle", "titled")
	eq(f.PortraitContainer.portrait.texture, ns.ICON, "the icon in the portrait")
	eq(ns.ICON, "Interface\\AddOns\\MinimapBundle\\Media\\MinimapBundle", "its own icon")
	ok(ns.Options.modern.frame and ns.Options.modern.checkbox and ns.Options.modern.slider and ns.Options.modern.dropdown, "the newer pieces")
	local texts = ns.Options.Texts()
	eq(texts.version.text, "v" .. TOC_VERSION, "the version")
	eq(texts.master.text, "Gathering: ON", "the switch")
	f.CloseButton:Click()
	ok(not ns.Options.IsShown(), "the close button hides it (not the game's HideUIPanel)")
	local found = false
	for _, name in ipairs(UISpecialFrames) do found = found or name == "MinimapBundleOptions" end
	ok(found, "Escape closes it")
	Bundle():Click("RightButton")
	local controls = ns.Options.Controls()
	controls.enabled:Click()
	eq(ns.settings.enabled, false, "the switch turns gathering off")
	eq(texts.master.text, "Gathering: OFF", "and says so")
	eq(TallyMinimapButton:GetParent(), Minimap, "buttons back")
	local row = Row(ns, "TallyMinimapButton")
	eq(row.check:IsEnabled(), false, "the list's boxes do nothing while off")
	controls.enabled:Click()
	ok(In(TallyMinimapButton), "on again")
end)

Scenario("the window's portrait: the icon's middle in the middle of the round opening", function()
	local ns = BootQuiet()
	Window(ns)
	local c = MinimapBundleOptions.PortraitContainer.portrait.texCoord
	ok(c ~= nil, "the portrait's coordinates are set")
	local left, right, top, bottom = c[1], c[2], c[3], c[4]
	local function X(u) return (u - left) / (right - left) * 62 end
	local function Y(v) return (v - top) / (bottom - top) * 62 end
	near(X(0.5), 31, 0.01, "across: the opening's middle (31)")
	near(Y(0.5), 29, 0.01, "down: the opening's middle (29), not the picture's (31)")
	near((2 - 0) / 62 * (right - left) + left, 0.03, 0.001, "the opening starts 3% into the icon")
	near(58 / 62 * (bottom - top) + top, 0.97, 0.001, "and ends 3% before its edge")
	near(right - left, bottom - top, 1e-9, "not stretched")
end)

Scenario("the window's settings work both ways, and follow the slash command", function()
	local ns = BootQuiet()
	local controls = Window(ns)
	controls.hover:Click()
	eq(ns.settings.hover, false, "hover box off")
	Slash("hover on")
	ok(controls.hover:GetChecked() and controls.hover.mark:IsShown(), "follows /bundle hover on")
	controls.columns:Step(true)
	eq(ns.settings.columns, 5, "the slider's stepper: five")
	eq(controls.columns.RightText.text, "5", "shows 5")
	Slash("columns 2")
	eq(math.floor(controls.columns.Slider:GetValue() + 0.5), 2, "follows /bundle columns")
	eq(controls.columns.RightText.text, "2", "shows 2")
	M.PickMenu(controls.sort, "Z to A")
	eq(ns.settings.sort, "reverse", "the dropdown")
	Slash("sort custom")
	eq(controls.sort.text, "My own", "follows /bundle sort, in a short word that fits")
	for _, mode in ipairs(ns.SORT_MODES) do
		ok(#ns.SORT_SHORT[mode] <= 7, "short label: " .. ns.SORT_SHORT[mode])
	end
end)

Scenario("the window's Place on the minimap: moves the button; follows /bundle place, a drag of the button, and reset", function()
	local ns = BootQuiet()
	local controls = Window(ns)
	local place = controls.place
	ok(place ~= nil, "there is a place slider")
	eq(math.floor(place.Slider:GetValue() + 0.5), 225, "it shows where the button is")
	eq(place.RightText.text, "Bottom left", "and names it")
	eq(ns.Options.Texts().place.text, "Place on the minimap", "its row")
	place:Step(true)
	near(ns.GetPlace(), 226, 1e-9, "a step: one degree clockwise")
	near(MinimapBundleDB.minimap.angle, 224, 1e-9, "saved the shared button's way round")
	place:SetValue(0) -- the player drags it to the left end
	near(ns.GetPlace(), 0, 1e-9, "dragged to 0")
	eq(place.RightText.text, "Top", "named Top")
	local x, y = Bundle():GetCenter()
	near(x, Minimap.cx, 0.01, "the button at the top, across")
	near(y, Minimap.cy + 75, 0.01, "and up")
	place:SetValue(359)
	near(ns.GetPlace(), 359, 1e-9, "the right end: 359")
	eq(place.RightText.text, "Top", "still named Top")
	Slash("place 135")
	eq(math.floor(place.Slider:GetValue() + 0.5), 135, "follows /bundle place")
	eq(place.RightText.text, "Bottom right", "named Bottom right")
	-- The button dragged round the minimap with the window open: the slider follows.
	M.BeginDrag(Bundle())
	M.cursorX, M.cursorY = Minimap.cx - 100, Minimap.cy
	Wait(0.3)
	eq(math.floor(place.Slider:GetValue() + 0.5), 270, "follows the drag as it goes")
	eq(place.RightText.text, "Left", "named Left")
	M.cursorX, M.cursorY = Minimap.cx - 100, Minimap.cy + 37
	Wait(0.1)
	M.EndDrag(Bundle())
	local dragged = math.deg(math.atan2(37, -100)) % 360
	Wait(0.5)
	eq(math.floor(place.Slider:GetValue() + 0.5), math.floor((90 - dragged) % 360 + 0.5), "follows to where it was let go")
	near(MinimapBundleDB.minimap.angle, dragged, 1e-9, "the drag's own place is kept: the slider following it does not round it")
	Slash("reset")
	eq(math.floor(place.Slider:GetValue() + 0.5), 225, "reset: back")
	-- Greyed, like the panel's settings, while gathering is off.
	Slash("off")
	eq(ns.Options.Texts().place.textColor[1], 0.5, "grey while off")
	Slash("on")
	eq(ns.Options.Texts().place.textColor[2], 0.82, "gold again")
	-- Every way round has a name, and the names are short enough to fit beside the slider.
	for value = 0, 359 do
		local name = place.formatters[MinimalSliderWithSteppersMixin.Label.Right](value)
		ok(#name <= 12, value .. ": a short name (" .. name .. ")")
	end
	-- The rows do not overlap one another.
	local rows = {}
	for _, row in ipairs(ns.Options.AllRows()) do
		if row:IsShown() then rows[#rows + 1] = row end
	end
	for i = 1, #rows do
		for j = i + 1, #rows do
			ok(not Overlap(rows[i], rows[j]), "rows " .. tostring(rows[i].title) .. " and " .. tostring(rows[j].title) .. " apart")
		end
	end
end)

Scenario("the window's list: a row per button in the panel's order, a star for favorites, grey when hidden", function()
	local ns = BootQuiet()
	Window(ns)
	local rows = ns.Options.Rows()
	eq(rows[1].key, "LibDBIcon10_DBM", "first row: the first in the panel")
	eq(rows[1].text.text, "Deadly Boss Mods", "its label")
	rows[3].star:Click()
	eq(ns.db.favorites[rows[1].key], true, "the star made the third a favorite, and it moved first")
	rows[1].star:Click()
	eq(ns.db.favorites.TallyMinimapButton, nil, "a second click undoes it")
	rows[3].star:Click()
	eq(rows[1].key, "TallyMinimapButton", "Tally first now")
	eq(rows[1].star.icon.atlas, "auctionhouse-icon-favorite", "a gold star")
	eq(rows[2].star.icon.atlas, "auctionhouse-icon-favorite-off", "the others an outline")
	TallyMinimapButton:Hide()
	ns.Options.Refresh()
	ok(string.find(rows[1].text.text, "(hidden)", 1, true) ~= nil, "a button its addon hides is marked")
	local texts = ns.Options.Texts()
	eq(texts.count.text, "4 in the bundle, 0 on the minimap", "the count")
	Slash("leave DBM")
	eq(texts.count.text, "3 in the bundle, 1 on the minimap", "follows")
	-- Hovering a row: lit, with its tooltip.
	M.mouseOver = rows[2]
	ns.Options.UpdateHover()
	ok(rows[2].hover:IsShown(), "lit")
	ok(string.find(Tooltip(), "Ticked: in the bundle", 1, true) ~= nil, "explains the box")
	ok(string.find(Tooltip(), "favorite", 1, true) ~= nil, "and the star")
	M.PointAway()
	ns.Options.UpdateHover()
	ok(not rows[2].hover:IsShown(), "unlit when the mouse leaves")
end)

Scenario("the window's rows: every setting and every button has a tooltip", function()
	local ns = BootQuiet()
	Window(ns)
	for _, row in ipairs(ns.Options.AllRows()) do
		if row:IsShown() then
			M.mouseOver = row
			ns.Options.UpdateHover()
			ok(GameTooltip:IsOwned(row) and #(GameTooltip.lines or {}) >= 2, "a tooltip for " .. tostring(row.title))
		end
	end
	M.PointAway()
	ns.Options.UpdateHover()
end)

Scenario("the window fits its contents, for none, one, a few and many buttons", function()
	for _, n in ipairs({ 0, 1, 7, 20 }) do
		local ns = BootQuiet({ reload = true, before = function()
			for i = 1, n do M.HandButton("Fit" .. string.char(64 + i) .. "MinimapButton", { angle = i * 15 }) end
		end })
		Window(ns)
		-- Measured from where things are, not from the addon's own sums.
		local _, _, insetWidth, insetHeight = M.Rect(MinimapBundleOptions.Inset)
		local lowest, widest = 0, 0
		local shown = 0
		for _, row in ipairs(ns.Options.Rows()) do
			if row:IsShown() then
				shown = shown + 1
				local _, rel, _, x, y = row:GetPoint(1)
				eq(rel, MinimapBundleOptions.Inset, "rows sit in the inset")
				lowest = math.max(lowest, -y + row:GetHeight())
				widest = math.max(widest, x + row:GetWidth())
			end
		end
		eq(shown, n, n .. " buttons: a row each")
		local places = {}
		for _, row in ipairs(ns.Options.Rows()) do
			if row:IsShown() then
				local _, _, _, x, y = row:GetPoint(1)
				local where = x .. "," .. y
				ok(not places[where], n .. " buttons: no two rows in one place (" .. where .. ")")
				places[where] = true
			end
		end
		local layout = ns.Options.Layout()
		lowest = math.max(lowest, layout.content)
		ok(lowest + 6 <= insetHeight, n .. " buttons: the list (" .. lowest .. ") fits the inset (" .. insetHeight .. ")")
		ok(insetHeight - lowest <= 30, n .. " buttons: no big empty space (" .. (insetHeight - lowest) .. ")")
		ok(widest <= insetWidth - 4, n .. " buttons: the two columns fit across (" .. widest .. " of " .. insetWidth .. ")")
		eq(ns.Options.Texts().empty:IsShown(), n == 0, n .. " buttons: the empty note only when there are none")
	end
end)

Scenario("Scan again: finds a button that turned up later, and says so", function()
	local ns = BootQuiet()
	Window(ns)
	M.HandButton("QuietMinimapButton", { angle = 330 })
	ns.Options.Buttons().scan:Click()
	ok(In(QuietMinimapButton), "taken")
	eq(ns.Options.Texts().status.text, "Found 1 new button.", "said in the status line")
	Wait(5)
	eq(ns.Options.Texts().status.text, "Point at the bundle button to open the panel.", "then the usual line")
	ns.Options.Buttons().scan:Click()
	eq(ns.Options.Texts().status.text, "No new buttons found.", "nothing new")
end)

Scenario("an older client: the older templates, and the window still does everything", function()
	local ns = BootQuiet({ legacy = true })
	local controls = Window(ns)
	ok(not ns.Options.modern.frame and not ns.Options.modern.slider and not ns.Options.modern.dropdown and not ns.Options.modern.checkbox, "the older pieces")
	eq(MinimapBundleOptions.TitleContainer.TitleText.text, "MinimapBundle", "titled")
	controls.hover:Click()
	eq(ns.settings.hover, false, "hover")
	controls.columns:SetValue(6)
	eq(ns.settings.columns, 6, "the older slider")
	eq(controls.columns.valueText.text, "6", "shows 6")
	controls.sort:Click()
	eq(ns.settings.sort, "reverse", "the button steps through the orders")
	eq(controls.sort.label, "Z to A", "and names it")
	eq(controls.place.valueText.text, "Bottom left", "the older place slider names the place")
	controls.place:SetValue(90)
	near(ns.GetPlace(), 90, 1e-9, "the older place slider")
	eq(controls.place.valueText.text, "Right", "shows Right")
	Slash("place 300")
	eq(controls.place:GetValue(), 300, "follows /bundle place")
	eq(controls.place.valueText.text, "Top left", "shows Top left")
	Slash("favorite tally")
	local row = Row(ns, "TallyMinimapButton")
	eq(row.star.icon.color and row.star.icon.color[1], 1, "a gold dot stands in for the star")
	local layout = ns.Options.Layout()
	ok(layout.content + 6 <= layout.inset, "fits")
	eq(Bundle().border:GetWidth(), 53, "the older ring art size")
	Bundle():Click("LeftButton")
	Wait(0.2)
	ok(Open(), "the panel works")
	ok(Popup().SetBackdropBorderColor ~= nil, "with its own border")
end)

Scenario("a window that cannot be built says so and points at the commands", function()
	local ns = BootQuiet()
	M.failFrames = { MinimapBundleOptions = true }
	allowErrors = true
	eq(ns.Options.Toggle(), false, "not built")
	ok(Said("/bundle help|r lists the same settings as commands"), "says what to use")
	ok(Said("ran into an error (options)"), "the error said once in chat")
	ok(Said("/bundle debug"), "with where to look")
	Bundle():Click("RightButton")
	eq(ChatCount("ran into an error"), 1, "said once only")
end)

-- ---------------------------------------------------------------------------
-- The bundle button's icon
-- ---------------------------------------------------------------------------

local function IconCentre(button)
	return button.icon:GetPoint(1)
end

Scenario("the bundle button's icon sits round in the middle of the button's ring", function()
	local ns = BootQuiet()
	local button = Bundle()
	eq(button.border:GetWidth(), 50, "the newer minimap: the ring art at 50 px")
	local point, relativeTo, relativePoint, x, y = IconCentre(button)
	ok(point == "CENTER" and relativeTo == button and relativePoint == "TOPLEFT", "placed from the button's corner")
	near(x, 50 * 0.3125, 0.01, "31% across the ring art")
	near(y, -50 * 0.297, 0.01, "30% down it")
	eq(button.icon:GetNumPoints(), 1, "one anchor")
	local c = button.icon.texCoord
	ok(c and c[1] == 0.03 and c[2] == 0.97 and c[3] == 0.03 and c[4] == 0.97, "its middle 94%")
	eq(button.icon:GetNumMaskTextures(), 1, "cut round")
	eq(button.icon.masks[1].texture, "Interface\\CharacterFrame\\TempPortraitAlphaMask", "by the game's round mask")
	eq(button.icon.texture, ns.ICON, "its own icon")
end)

Scenario("the bundle button's icon on an older minimap: the ring art at 53 px", function()
	local ns = BootQuiet({ legacy = true })
	local _, _, _, x, y = IconCentre(Bundle())
	near(x, 53 * 0.3125, 0.01, "31% across")
	near(y, -53 * 0.297, 0.01, "30% down")
	eq(Bundle().icon:GetNumMaskTextures(), 1, "cut round")
end)

-- ---------------------------------------------------------------------------
-- Errors and the game's rules
-- ---------------------------------------------------------------------------

Scenario("a button its addon broke does not stop the others; the error is said once, with /bundle debug", function()
	local ns = BootQuiet({ before = function()
		StandardButtons()
		local b = M.HandButton("BrokenMinimapButton", { angle = 10 })
		rawset(b, "SetFrameStrata", function() error("this addon's button is broken") end)
		local c = M.HandButton("AlsoBrokenMinimapButton", { angle = 30 })
		rawset(c, "SetFrameLevel", function() error("this one too") end)
	end })
	allowErrors = true
	for _, name in ipairs({ "GatherPathMinimapButton", "TallyMinimapButton", "LibDBIcon10_DBM", "LibDBIcon10_TradeSkillMaster" }) do
		ok(In(_G[name]), name .. " gathered all the same")
	end
	eq(ChatCount("ran into an error (take "), 1, "said once")
	eq(BrokenMinimapButton:GetParent(), Minimap, "the broken one is put back where it was")
	ok(ns.Collector.Get("BrokenMinimapButton").broken, "and left alone from then on")
	local logged = #MinimapBundleDB.errors
	Slash("off")
	Slash("on")
	Wait(1)
	eq(#MinimapBundleDB.errors, logged, "not tried again and again")
	Slash("list")
	ok(Said("it could not be moved"), "list says so")
	eq(ChatCount("ran into an error"), 1, "two broken buttons: still said once a session")
	ok(#MinimapBundleDB.errors >= 1, "logged")
	Slash("debug")
	ok(Said("Last errors (newest last):"), "debug lists them")
	ok(Said("this addon's button is broken") and Said("this one too"), "with the messages")
	for i = 1, 25 do ns.LogError("test", "number " .. i) end
	eq(#MinimapBundleDB.errors, 20, "the last 20 kept")
	eq(MinimapBundleDB.errors[20].message, "number 25", "the newest last")
end)

Scenario("the game's protected frames are never moved, in or out of combat", function()
	local ns = BootQuiet()
	M.combat = true
	Slash("off")
	Slash("on")
	Slash("add PlayerFrame")
	Hover()
	Bundle():Click("LeftButton")
	M.BeginDrag(TallyMinimapButton)
	M.cursorX, M.cursorY = Popup():GetLeft() + 27, Popup():GetTop() - 27
	Wait(0.2)
	M.EndDrag(TallyMinimapButton)
	eq(#M.errors, 0, "nothing blocked")
	eq(MiniMapSecureThing:GetParent(), Minimap, "the game's secure button stays")
	eq(PlayerFrame:GetParent(), UIParent, "the player frame stays")
end)

Scenario("one spelling, MinimapBundle, in everything the player reads", function()
	local ns = Boot()
	Slash("help")
	Slash("status")
	Slash("list")
	Slash("debug")
	Window(ns)
	M.Enter(Bundle())
	local said = table.concat(M.chat, "\n") .. "\n" .. Tooltip() .. "\n" .. tostring(MinimapBundleOptions.TitleContainer.TitleText.text)
	ok(string.find(said, "Minimap Bundle", 1, true) == nil, "no \"Minimap Bundle\" with a space anywhere")
	ok(string.find(said, "MinimapBundle", 1, true) ~= nil, "MinimapBundle is named")
end)

-- ---------------------------------------------------------------------------
-- Soak: random steps, checked against what should be
-- ---------------------------------------------------------------------------

local function Rng(seed)
	local state = seed
	return function(n)
		state = (state * 1103515245 + 12345) % 2147483648
		return math.floor(state / 65536) % n + 1 -- the high bits: the low ones alternate
	end
end

-- ---------------------------------------------------------------------------
-- Settings for all characters, or this character only
-- ---------------------------------------------------------------------------

local ME = "Testchar - Testrealm"
-- Logs in a character (after a reload, which starts the game again), with the usual buttons.
local function As(name, realm, extra)
	return function()
		M.character = { name = name, realm = realm or "Testrealm" }
		StandardButtons()
		if extra then extra() end
	end
end

Scenario("characters: shared by default; one character takes its own, starting from the shared ones", function()
	local ns = BootQuiet()
	eq(ns.OwnSettings(), false, "shared by default")
	eq(next(MinimapBundleDB.characters), nil, "no character has anything of its own yet")
	Slash("leave tally")
	Slash("profile character")
	eq(ns.OwnSettings(), true, "own")
	local mine = MinimapBundleDB.characters[ME]
	ok(mine ~= nil and mine.own == true, "saved under the character's name and realm")
	eq(mine.excluded.TallyMinimapButton, true, "started as a copy: Tally left out")
	ok(mine.excluded ~= MinimapBundleDB.excluded and mine.settings ~= MinimapBundleDB.settings, "a copy, not the same tables")
	eq(TallyMinimapButton:GetParent(), Minimap, "nothing changes: Tally still on the minimap")
	ok(Said("starting from the shared ones"), "says where they came from")
	Slash("take tally")
	Slash("favorite tradeskill")
	Slash("columns 2")
	ok(In(TallyMinimapButton), "its own: Tally in the bundle")
	eq(ns.Collector.Entries()[1].key, "LibDBIcon10_TradeSkillMaster", "its favorite first")
	eq(MinimapBundleDB.excluded.TallyMinimapButton, true, "the shared ones still leave it out")
	eq(MinimapBundleDB.favorites.LibDBIcon10_TradeSkillMaster, nil, "no favorite there")
	eq(MinimapBundleDB.settings.columns, 4, "the shared number per row")

	-- Another character on the same account: the shared ones.
	ns = Boot({ db = MinimapBundleDB, reload = true, before = As("Alt") })
	eq(ns.OwnSettings(), false, "another character: shared")
	eq(TallyMinimapButton:GetParent(), Minimap, "Tally left out")
	eq(ns.settings.columns, 4, "4 per row")
	eq(MinimapBundleDB.characters["Alt - Testrealm"], nil, "nothing saved for a character that did not ask")

	-- The first character again: its own.
	ns = Boot({ db = MinimapBundleDB, reload = true, before = As("Testchar") })
	eq(ns.OwnSettings(), true, "the first character again: own")
	ok(In(TallyMinimapButton), "Tally in the bundle")
	eq(ns.settings.columns, 2, "2 per row")
	eq(ns.Collector.Entries()[1].key, "LibDBIcon10_TradeSkillMaster", "its favorite first after a reload")

	-- Back to the shared ones, keeping its own; then its own again.
	Slash("profile all")
	eq(ns.OwnSettings(), false, "shared again")
	eq(TallyMinimapButton:GetParent(), Minimap, "Tally back on the minimap at once")
	eq(ns.Collector.Entries()[1].key, "LibDBIcon10_DBM", "no favorite: A to Z at once")
	eq(MinimapBundleDB.characters[ME].own, nil, "its own no longer in use")
	eq(MinimapBundleDB.characters[ME].settings.columns, 2, "but kept")
	ok(Said("Its own are kept"), "says they are kept")
	Slash("profile character")
	ok(In(TallyMinimapButton), "taken again: the kept ones")
	eq(ns.settings.columns, 2, "not a new copy")
	eq(ns.Collector.Entries()[1].key, "LibDBIcon10_TradeSkillMaster", "its favorite first again")
end)

Scenario("characters: gathering, the bundle button and its place follow the settings in use", function()
	local ns = BootQuiet()
	Slash("place bottom left")
	Slash("profile character")
	Slash("place top")
	Slash("off")
	eq(Bundle():IsShown(), false, "its own: gathering off, the bundle button hidden")
	eq(TallyMinimapButton:GetParent(), Minimap, "and every button on the minimap")
	ok(ns.button.settings == MinimapBundleDB.characters[ME].minimap, "the button keeps its place in this character's settings")
	Slash("profile all")
	eq(Bundle():IsShown(), true, "shared: gathering on, the button back")
	ok(In(TallyMinimapButton), "the buttons gathered again")
	eq(math.floor(ns.GetPlace() + 0.5), 225, "at the shared place")
	ok(ns.button.settings == MinimapBundleDB.minimap, "the shared place")
	Slash("profile character")
	eq(Bundle():IsShown(), false, "own again: off")
	Slash("on")
	eq(math.floor(ns.GetPlace() + 0.5), 0, "at its own place")
	eq(MinimapBundleDB.minimap.angle, 225, "the shared place untouched")
	-- Gathering off in the shared ones, on in its own: the panel can still be opened.
	Slash("profile all")
	Slash("off")
	Slash("profile character")
	eq(Bundle():IsShown(), true, "own: on")
	ok(In(TallyMinimapButton), "gathered")
end)

Scenario("characters: a frame added by hand belongs to the settings that added it", function()
	local function Odd()
		M.HandButton("OddLauncher", { parent = MinimapBackdrop, size = 60, angle = 300 }) -- too big for the scan
	end
	local ns = BootQuiet({ before = function() StandardButtons(); Odd() end })
	Slash("profile character")
	Slash("add OddLauncher")
	ok(In(OddLauncher), "added in its own")
	eq(MinimapBundleDB.manual.OddLauncher, nil, "not in the shared ones")
	Slash("profile all")
	eq(OddLauncher:GetParent(), MinimapBackdrop, "shared: back where it was")
	Slash("profile character")
	ok(In(OddLauncher), "own: taken in again")
	-- After a reload, on another character: not taken.
	ns = Boot({ db = MinimapBundleDB, reload = true, before = As("Alt", nil, Odd) })
	eq(OddLauncher:GetParent(), MinimapBackdrop, "another character: left alone")
	-- And on the first: found again from its own list, and still its own.
	ns = Boot({ db = MinimapBundleDB, reload = true, before = As("Testchar", nil, Odd) })
	ok(In(OddLauncher), "the first character: found again")
	Slash("profile all")
	eq(OddLauncher:GetParent(), MinimapBackdrop, "found from its own list: still not the shared ones'")
	-- Starting from the shared ones, its own list is looked through on the switch.
	ns = Boot({ db = MinimapBundleDB, reload = true, before = As("Testchar", nil, Odd) })
	eq(ns.OwnSettings(), false, "shared")
	eq(OddLauncher:GetParent(), MinimapBackdrop, "not taken")
	Slash("profile character")
	ok(In(OddLauncher), "own: taken in at the switch")
	-- A button the scan would find, added by hand before it did: gathered either way.
	local late = M.HandButton("LateMinimapButton", { angle = 100 })
	local lib = M.LibIcon("Lately", "Lately")
	Slash("add LateMinimapButton")
	Slash("add LibDBIcon10_Lately")
	ok(In(late) and In(lib), "added by hand in its own")
	Wait(1)
	Slash("profile all")
	ok(In(late), "a button the scan finds is gathered in the shared ones too")
	ok(In(lib), "and a library button")
end)

Scenario("characters: reset puts back only the settings in use", function()
	local ns = BootQuiet()
	Slash("columns 6")
	Slash("profile character")
	Slash("columns 2")
	Slash("reset")
	eq(ns.OwnSettings(), true, "still its own")
	eq(ns.settings.columns, 4, "its own back to how they came")
	eq(MinimapBundleDB.settings.columns, 6, "the shared ones untouched")
	ok(Said("This character's own settings"), "says whose")
end)

Scenario("characters: /bundle profile", function()
	local ns = BootQuiet()
	Slash("profile")
	ok(string.find(LastChat(), "Settings: shared by all characters.", 1, true) ~= nil, "says whose")
	ok(string.find(LastChat(), "/bundle profile character", 1, true) ~= nil, "and how to change it")
	for _, words in ipairs({ "this character", "Character", "me", "own", "char" }) do
		Slash("profile all")
		Slash("profile " .. words)
		eq(ns.OwnSettings(), true, "\"" .. words .. "\": its own")
	end
	for _, words in ipairs({ "all characters", "shared", "ALL", "account" }) do
		Slash("profile character")
		Slash("profile " .. words)
		eq(ns.OwnSettings(), false, "\"" .. words .. "\": shared")
	end
	Slash("profile maybe|cffff0000")
	eq(ns.OwnSettings(), false, "a refusal changes nothing")
	ok(string.find(LastChat(), "/bundle profile all", 1, true) ~= nil, "says what to type")
	ok(string.find(LastChat(), "|cffff0000", 1, true) == nil, "the typed text is not echoed raw")
	Slash("profiles character")
	eq(ns.OwnSettings(), true, "profiles works too")
	ok(string.find(LastChat(), ME, 1, true) ~= nil, "names the character")
	local before = ChatCount("Settings: this character's own (" .. ME .. ").")
	Slash("status")
	eq(ChatCount("Settings: this character's own (" .. ME .. ")."), before + 1, "status says whose")
	Slash("debug")
	ok(Said("1 with their own settings"), "debug counts them")
	Slash("help")
	ok(Said("/bundle profile all"), "help lists it")
end)

Scenario("characters: the name not known yet", function()
	local ns = BootQuiet({ db = { welcomed = true, characters = { [ME] = { own = true, settings = { columns = 2 }, excluded = { TallyMinimapButton = true } } } },
		before = function() M.character.nameUnknown = true; StandardButtons() end })
	eq(ns.OwnSettings(), false, "the shared ones until the game says who is playing")
	ok(In(TallyMinimapButton), "Tally gathered, as the shared ones say")
	Slash("profile character")
	ok(Said("has not said this character's name yet"), "a refusal says why")
	M.character.nameUnknown = nil
	Wait(3)
	eq(ns.OwnSettings(), true, "a moment after login its own are taken")
	eq(ns.settings.columns, 2, "its own setting")
	eq(TallyMinimapButton:GetParent(), Minimap, "and Tally left out, as its own say")
	-- Not known when the addon loads, known at login: its own at once.
	Reload()
	M.character.nameUnknown = true
	MinimapBundleDB = { welcomed = true, characters = { [ME] = { own = true, settings = { columns = 3 } } } }
	StandardButtons()
	ns = M.LoadAddon(ADDON_NAME, ADDON_FILES)
	M.Fire("ADDON_LOADED", ADDON_NAME)
	eq(ns.OwnSettings(), false, "at load: not known, shared")
	M.character.nameUnknown = nil
	M.Fire("PLAYER_LOGIN")
	eq(ns.OwnSettings(), true, "at login: its own, at once")
	eq(ns.settings.columns, 3, "its own setting")
	-- Secret, empty, no realm: not known; nothing saved.
	for _, how in ipairs({ "nameSecret", "nameEmpty", "noRealm" }) do
		ns = BootQuiet({ reload = true, before = function() M.character[how] = true; StandardButtons() end })
		Slash("profile character")
		eq(ns.OwnSettings(), false, how .. ": refused")
		eq(next(MinimapBundleDB.characters), nil, how .. ": nothing saved")
	end
end)

Scenario("characters: saved data repaired", function()
	local ns = BootQuiet({ db = { welcomed = true, characters = "x" } })
	eq(type(MinimapBundleDB.characters), "table", "not a table: an empty list")
	ns = BootQuiet({ reload = true, db = { welcomed = true, settings = { columns = 3 }, excluded = { TallyMinimapButton = true }, characters = {
		[5] = { own = true, settings = {} },
		[""] = { own = true, settings = {} },
		["A - R"] = "x",
		["B - R"] = { own = 1, excluded = { X = true } },
		[ME] = { own = true, junk = 1 },
		["D - R"] = { own = true, settings = { columns = 0 / 0, sort = "odd", nonsense = 1 }, minimap = { angle = 1 / 0, hide = true },
			favorites = { [3] = true, Y = "yes", Z = true }, order = { "Z", 4, "Z", "W" } },
		["E - R"] = { settings = { hover = false } },
	} } })
	local c = MinimapBundleDB.characters
	eq(c[5], nil, "a key that is not a name: dropped")
	eq(c[""], nil, "an empty name: dropped")
	eq(c["A - R"], nil, "not a table: dropped")
	eq(c["B - R"], nil, "not own, no settings: dropped")
	eq(c[ME].junk, nil, "unknown keys dropped")
	eq(c[ME].settings.columns, 3, "own but lost: a copy of the shared ones")
	eq(c[ME].excluded.TallyMinimapButton, true, "and of their lists")
	eq(ns.OwnSettings(), true, "and in use")
	local d = c["D - R"]
	eq(d.settings.columns, 4, "NaN: the default")
	eq(d.settings.sort, "name", "not an order: the default")
	eq(d.settings.nonsense, nil, "unknown settings dropped")
	eq(d.minimap.angle, 225, "infinite angle: the default")
	eq(d.minimap.hide, false, "the bundle button is never hidden")
	eq(d.favorites[3], nil, "a list key that is not a name: dropped")
	eq(d.favorites.Y, nil, "not true: dropped")
	eq(d.favorites.Z, true, "kept")
	eq(table.concat(d.order, ","), "Z,W", "the order: names, once each")
	eq(type(d.excluded), "table", "missing lists made")
	eq(c["E - R"].own, nil, "kept, not in use")
	eq(c["E - R"].settings.hover, false, "kept settings kept")
	eq(c["E - R"].settings.columns, 4, "and made whole")
	-- An older file (1.1.0): no characters at all.
	ns = BootQuiet({ reload = true, db = { welcomed = true, schema = 1, settings = { columns = 5 }, favorites = { TallyMinimapButton = true } } })
	eq(ns.OwnSettings(), false, "an older file: shared")
	eq(ns.settings.columns, 5, "its settings kept")
	eq(MinimapBundleDB.favorites.TallyMinimapButton, true, "and its lists")
end)

Scenario("characters: Settings for in the window", function()
	local ns = BootQuiet()
	Slash("leave tally")
	local controls = Window(ns)
	local profile = controls.profile
	ok(profile ~= nil, "a Settings for choice")
	eq(profile.text, "All characters", "shows All characters")
	eq(ns.Options.Texts().profile:GetText(), "Settings for", "its name")
	M.PickMenu(profile, "This character")
	eq(ns.OwnSettings(), true, "picking This character gives it its own")
	eq(profile.text, "This character", "and says so")
	local row = Row(ns, "TallyMinimapButton")
	eq(row.check:GetChecked(), false, "the list shows its own: Tally left out")
	row.check:Click()
	ok(In(TallyMinimapButton), "the window changes its own")
	eq(MinimapBundleDB.excluded.TallyMinimapButton, true, "not the shared ones")
	M.PickMenu(profile, "All characters")
	eq(row.check:GetChecked(), false, "back to the shared ones: the list follows at once")
	Slash("profile character")
	eq(profile.text, "This character", "follows the slash command")
	local hover = ns.Options.Buttons().profileHover
	hover:GetScript("OnEnter")(hover)
	ok(string.find(Tooltip(), ME, 1, true) ~= nil, "the tooltip names the character")
	ok(string.find(Tooltip(), "start as a copy", 1, true) ~= nil, "and says how it starts")
	hover:GetScript("OnLeave")(hover)
	-- An older client: a button that switches between the two.
	ns = BootQuiet({ reload = true, legacy = true })
	controls = Window(ns)
	eq(controls.profile:GetText(), "All characters", "older client: says All characters")
	controls.profile:Click()
	eq(ns.OwnSettings(), true, "a click gives it its own")
	eq(controls.profile:GetText(), "This character", "and says so")
	controls.profile:Click()
	eq(ns.OwnSettings(), false, "another click: shared")
end)

Scenario("soak: random steps; every button where the settings say, the game's own untouched", function()
	local rnd = Rng(SOAK_SEED)
	local ns = BootQuiet()
	local homes = {} -- the test's own record of where each button belongs on the minimap
	local function Remember(frame)
		homes[frame] = { parent = frame:GetParent(), point = { frame:GetPoint(1) } }
	end
	for _, name in ipairs({ "GatherPathMinimapButton", "TallyMinimapButton", "LibDBIcon10_DBM", "LibDBIcon10_TradeSkillMaster" }) do
		-- They are in the panel already: their homes are on the minimap, as made.
		homes[_G[name]] = true
	end
	local made = 4
	local seen = {}
	SOAK_SEEN = seen
	local function Count(what) seen[what] = (seen[what] or 0) + 1 end
	local labels = { "Alpha", "Bravo", "Charlie", "Delta", "Echo", "Foxtrot", "Golf", "Hotel", "India", "Juliet" }
	local history = {}
	local steps = {
		function() -- a new button turns up
			if made >= 14 then return "skip" end
			made = made + 1
			local name = labels[made - 4]
			if rnd(2) == 1 then
				local b = M.HandButton(name .. "MinimapButton", { angle = rnd(360), drag = rnd(2) == 1 })
				Remember(b)
				M.Fire("ADDON_LOADED", name)
			else
				local b = M.LibIcon(name, name)
				homes[b] = true
			end
			return "new button"
		end,
		function() -- its addon hides or shows a button
			local entries = ns.Collector.Entries()
			if #entries == 0 then return "skip" end
			local e = entries[rnd(#entries)]
			e.frame:SetShown(not e.frame:IsShown())
			return "hide/show"
		end,
		function() -- its addon re-anchors a button
			local entries = ns.Collector.Entries()
			if #entries == 0 then return "skip" end
			local e = entries[rnd(#entries)]
			if e.libName then
				M.lib:Refresh(e.libName)
			else
				local wasIn = e.collected
				M.Reanchor(e.frame, rnd(360))
				if not wasIn then Remember(e.frame) end
			end
			return "reanchor"
		end,
		function() Slash(ns.settings.enabled and "off" or "on"); return "on/off" end,
		function()
			local entries = ns.Collector.Entries()
			if #entries == 0 then return "skip" end
			local e = entries[rnd(#entries)]
			ns.SetExcluded(e.key, not ns.profile.excluded[e.key])
			return "leave/take"
		end,
		function()
			local entries = ns.Collector.Entries()
			if #entries == 0 then return "skip" end
			local e = entries[rnd(#entries)]
			ns.SetFavorite(e.key, not ns.profile.favorites[e.key])
			return "favorite"
		end,
		function() ns.SetSort(ns.SORT_MODES[rnd(3)]); return "sort" end,
		function() ns.SetColumns(rnd(8)); return "columns" end,
		function()
			local entries = ns.Collector.Entries()
			if #entries == 0 then return "skip" end
			ns.MoveButton(entries[rnd(#entries)].key, rnd(#entries))
			return "move"
		end,
		function() Hover(); return "point" end,
		function() Away(rnd(3) * 0.3); return "away" end,
		function() Bundle():Click("LeftButton"); return "click" end,
		function() -- a drag inside the panel (opened first, with a click, if need be)
			if not ns.settings.enabled then return "skip" end
			if not Open() then
				Bundle():Click("LeftButton")
				Wait(0.2)
				if not Open() then return "skip" end
			end
			local shown = {}
			for _, e in ipairs(ns.Collector.Entries()) do
				if e.collected and e.frame:IsShown() then shown[#shown + 1] = e end
			end
			if #shown < 2 then return "skip" end
			local e = shown[rnd(#shown)]
			M.BeginDrag(e.frame)
			local cols = math.min(#shown, ns.settings.columns)
			local target = rnd(#shown) - 1
			M.cursorX = Popup():GetLeft() + 9 + (target % cols) * 36 + 18
			M.cursorY = Popup():GetTop() - (9 + math.floor(target / cols) * 36 + 18)
			Wait(0.1)
			M.EndDrag(e.frame)
			return "drag"
		end,
		function() ns.SetHover(not ns.settings.hover); return "hover setting" end,
		function() -- the bundle button somewhere else round the minimap
			if rnd(2) == 1 then
				ns.SetPlace(rnd(360) - 1)
			else
				Slash("place " .. ns.PLACE_WORDS[rnd(8)])
			end
			return "place"
		end,
		function() -- the minimap somewhere else on the screen (Edit Mode)
			Minimap.cx, Minimap.cy = 100 + rnd(1720), 100 + rnd(880)
			return "minimap moved"
		end,
		function() -- the options window, opened or closed
			ns.Options.Toggle()
			return "window"
		end,
	}
	local function Check(step)
		local entries = ns.Collector.Entries()
		local keys = {}
		for i, e in ipairs(entries) do
			ok(not keys[e.key], step .. ": " .. e.key .. " listed once")
			keys[e.key] = true
			local wanted = ns.settings.enabled and not ns.profile.excluded[e.key]
			eq(e.collected, wanted, step .. ": " .. e.key .. " gathered as the settings say")
			if wanted then
				eq(e.frame:GetParent(), Popup(), step .. ": " .. e.key .. " in the panel")
				if Popup():IsShown() and e.frame:IsShown() then
					ok(Cell(e.frame) ~= nil, step .. ": " .. e.key .. " in a cell")
				end
			else
				local home = homes[e.frame]
				if type(home) == "table" then
					eq(e.frame:GetParent(), home.parent, step .. ": " .. e.key .. " back on the minimap")
					local p = { e.frame:GetPoint(1) }
					ok(p[2] == home.point[2] and p[4] == home.point[4] and p[5] == home.point[5], step .. ": " .. e.key .. " at its own place")
				else
					eq(e.frame:GetParent(), Minimap, step .. ": " .. e.key .. " back on the minimap")
				end
			end
			-- Favorites first.
			if i > 1 and ns.profile.favorites[e.key] then
				ok(ns.profile.favorites[entries[i - 1].key] == true, step .. ": favorites together at the front")
			end
		end
		for _, b in ipairs(M.gameButtons) do
			eq(b:GetParent(), Minimap, step .. ": the game's " .. b:GetName() .. " stays")
		end
		ok(Bundle():IsShown() == ns.settings.enabled, step .. ": the bundle button shows while gathering is on")
		local a = Popup():GetAlpha()
		ok(a >= 0 and a <= 1, step .. ": the panel's alpha in range")
		if not ns.settings.enabled then
			ok(not Open(), step .. ": no panel while off")
		end
		-- Wherever things are, the open panel never covers the bundle button.
		if Open() then
			ok(not Overlap(Popup(), Bundle()), step .. ": the panel clear of the bundle button")
			ok(not PanelInTheWay(), step .. ": nothing of the panel takes the bundle button's clicks")
			ok(OnScreen(Popup()), step .. ": the panel on the screen where it is put")
			ok(Beside(Popup(), Bundle()), step .. ": the panel right beside the bundle button")
		end
		-- The sorted part of the order.
		if ns.settings.sort ~= "custom" then
			for i = 2, #entries do
				local a, b = entries[i - 1], entries[i]
				if (ns.profile.favorites[a.key] == true) == (ns.profile.favorites[b.key] == true) then
					local la, lb = string.lower(a.label), string.lower(b.label)
					if ns.settings.sort == "name" then
						ok(la < lb or (la == lb and a.key < b.key), step .. ": A to Z")
					else
						ok(la > lb or (la == lb and a.key < b.key), step .. ": Z to A")
					end
				end
			end
		end
	end
	for i = 1, SOAK_STEPS do
		local what = steps[rnd(#steps)]()
		-- Every so often, settings for all characters or this character's own
		-- (other buttons left out, other favorites, order and place), outside
		-- the random walk so that it visits the same states as before.
		Count(what)
		if i % 97 == 0 then
			ns.SetOwnSettings(not ns.OwnSettings())
			Count("profile")
			what = what .. " + profile"
		end
		history[#history + 1] = what
		if #history > 6 then table.remove(history, 1) end
		Wait(0.3)
		local before = #failures
		Check(what)
		if #failures > before then
			fail("soak failed at step " .. i .. " after: " .. table.concat(history, ", "))
			return
		end
	end
	for _, what in ipairs({ "new button", "hide/show", "reanchor", "on/off", "leave/take", "favorite", "sort", "columns", "move", "point", "away", "click", "drag", "window", "place", "minimap moved" }) do
		ok((seen[what] or 0) >= math.min(5, SOAK_STEPS / 100), "the soak tried " .. what .. " (" .. tostring(seen[what]) .. ")")
	end
end)
