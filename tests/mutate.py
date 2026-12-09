# SPDX-License-Identifier: MIT
"""Mutation check for MinimapBundle: break one line at a time and see that the suite notices.

Usage:  python3 mutate.py --addon <MinimapBundle folder> --ui <wow-ui-source>/Interface/AddOns [--soak 600] [--jobs N]

Not listed, as equivalent in the stand-in:
  - the pcall round each LibDBIcon call (the stand-in library never fails);
  - the forbidden checks before asking a frame anything (the game's forbidden frames raise
    on every other question, and those questions are asked under pcall, which refuses them too);
  - the "the panel sits in it" check of /bundle add (only the screen holds the panel, and it
    is refused before, as the game's);
  - "gathering is off" in Popup.Open (both callers ask first);
  - the tick box showing what was saved after its click (every setter refreshes the window);
  - hiding the window's spare rows (the list of buttons never shrinks within a session);
  - "not started" in the slash command (before login the saved data is not there either);
  - the throttles of the window's hover and status lines (every test waits longer than both);
  - the fade's speed (the tests wait past it; only "open" and "closed" are checked);
  - either half alone of the place slider's "not while refreshing, and not the place it already
    shows" check (each half alone keeps the slider from saving what it was just set to);
  - the older place slider naming the place as it moves (the refresh after every setter names it);
  - the last resort of the panel's placement, towards the middle when even pushed back it would
    cover the button (it would need a screen smaller than the panel and the button together).
"""
import argparse, concurrent.futures, os, pathlib, shutil, subprocess, sys, tempfile

_p = argparse.ArgumentParser()
_p.add_argument("--addon", required=True)
_p.add_argument("--ui", required=True)
_p.add_argument("--soak", type=int, default=600)
_p.add_argument("--jobs", type=int, default=os.cpu_count() or 2)
_a = _p.parse_args()
SRC = pathlib.Path(_a.addon).resolve()
HERE = pathlib.Path(__file__).resolve().parent
NAME = next(SRC.glob("*.toc")).stem

M = [
    # Settings for all characters, or this character only
    ("Core.lua", "if type(name) ~= \"string\" or name == \"\" or type(entry) ~= \"table\" then", "if type(entry) ~= \"table\" then"),
    ("Core.lua", "\t\t\t\tif not CHARACTER_KEYS[key] then\n\t\t\t\t\tentry[key] = nil", "\t\t\t\tif false then\n\t\t\t\t\tentry[key] = nil"),
    ("Core.lua", "\t\t\tentry.own = entry.own == true or nil", "\t\t\tentry.own = entry.own or nil"),
    ("Core.lua", "\t\t\t\tif type(entry.settings) ~= \"table\" then\n\t\t\t\t\tCopyProfile(db, entry)", "\t\t\t\tif false then\n\t\t\t\t\tCopyProfile(db, entry)"),
    ("Core.lua", "\t\t\tif next(entry) == nil then\n\t\t\t\tcharacters[name] = nil", "\t\t\tif false then\n\t\t\t\tcharacters[name] = nil"),
    ("Core.lua", "\tif entry and entry.own and type(entry.settings) == \"table\" then\n\t\tns.profile = entry", "\tif entry and type(entry.settings) == \"table\" then\n\t\tns.profile = entry"),
    ("Core.lua", "\t\tbutton.settings = ns.profile.minimap\n", "\n"),
    ("Core.lua", "\t\tbutton:SetShown(ns.settings.enabled)\n\t\tif ns.settings.enabled then\n\t\t\tns.MinimapButton.Place(button)", "\t\tif ns.settings.enabled then\n\t\t\tns.MinimapButton.Place(button)"),
    ("Core.lua", "\t\tto[key] = Copy(from[key])", "\t\tto[key] = from[key]"),
    ("Core.lua", "\t\tif type(entry.settings) ~= \"table\" then\n\t\t\tCopyProfile(ns.db, entry)", "\t\tif true then\n\t\t\tCopyProfile(ns.db, entry)"),
    ("Core.lua", "\telseif entry then\n\t\tentry.own = nil", "\telseif false then\n\t\tentry.own = nil"),
    ("Core.lua", "\tlocal key = ns.character\n\tif not key then\n\t\treturn false", "\tlocal key = ns.character or \"?\"\n\tif not key then\n\t\treturn false"),
    ("Core.lua", "if not name or name == \"\" or not realm", "if not name or not realm"),
    ("Core.lua", "or not realm or realm == \"\" then", "or not realm then"),
    ("Core.lua", "\tns.Collector.Scan() -- frames this character added by hand\n", "\n"),
    ("Core.lua", "\tns.Collector.Scan() -- frames this character added by hand\n\tns.Collector.Sort()\n", "\tns.Collector.Scan() -- frames this character added by hand\n"),
    ("Core.lua", "\t\t\telseif tries < 30 then", "\t\t\telseif false then"),
    ("Core.lua", "\telseif not ns.character then\n\t\tns.UseProfile()", "\telseif false then\n\t\tns.UseProfile()"),
    ("Core.lua", "\t\t\t\tif ns.OwnSettings() then\n\t\t\t\t\tns.SetOwnSettings(true)", "\t\t\t\tif false then\n\t\t\t\t\tns.SetOwnSettings(true)"),
    ("Core.lua", "PROFILE_WORDS[string.lower(string.gsub(rest or \"\", \"[%s%-_]\", \"\"))]", "PROFILE_WORDS[string.lower(rest or \"\")]"),
    ("Core.lua", "\tcharacters = true, schema = true", "\tschema = true"),
    ("Core.lua", "\tRepairCharacters(db)\n", "\n"),
    ("Collector.lua", "\t\t\tand (not entry.byHand or ns.profile.manual[entry.key] == true)", "\t\t\tand true"),
    ("Collector.lua", "\treturn not (ok and isLauncher) or nil", "\treturn true"),
    ("Collector.lua", "\t\t\t\tentry.byHand = ByHandOnly(frame)\n", "\n"),
    ("Collector.lua", "\t\t\treturn false, \"kind\"\n\t\tend\n\t\tentry.byHand = ByHandOnly(frame)", "\t\t\treturn false, \"kind\"\n\t\tend"),
    ("Options.lua", "\t\t\t\t\treturn ProfileWord() == value", "\t\t\t\t\treturn value == \"all\""),
    ("Options.lua", "ProfileWord() == \"all\" and \"character\" or \"all\"", "\"character\""),
    # Core: helpers and errors
    ("Core.lua", "return (string.gsub(tostring(text), \"|\", \"||\"))", "return tostring(text)"),
    ("Core.lua", "\tif not saidError then\n\t\tsaidError = true", "\tif true then\n\t\tsaidError = true"),
    ("Core.lua", "\twhile #errors > 20 do\n\t\ttable.remove(errors, 1)\n\tend\n\t-- The game shows", "\t-- The game shows"),
    ("Core.lua", "\tif type(value) ~= \"number\" or IsSecret(value) or value ~= value then", "\tif type(value) ~= \"number\" then"),
    # Core: saved data
    ("Core.lua", "\t\tif not KNOWN[key] then\n\t\t\tdb[key] = nil", "\t\tif false then\n\t\t\tdb[key] = nil"),
    ("Core.lua", "\t\tif ns.DEFAULTS[key] == nil then\n\t\t\ts[key] = nil", "\t\tif false then\n\t\t\ts[key] = nil"),
    ("Core.lua", "\t\tif type(s[key]) ~= type(default) then", "\t\tif s[key] == nil then"),
    ("Core.lua", "\ts.columns = Finite(s.columns) and math.floor(Clamp(\"columns\", s.columns)) or ns.DEFAULTS.columns",
     "\ts.columns = s.columns"),
    ("Core.lua", "\ts.closeDelay = Finite(s.closeDelay) and Clamp(\"closeDelay\", s.closeDelay) or ns.DEFAULTS.closeDelay",
     "\ts.closeDelay = Finite(s.closeDelay) and s.closeDelay or ns.DEFAULTS.closeDelay"),
    ("Core.lua", "\tif not ns.SORT_LABELS[s.sort] then\n\t\ts.sort = ns.DEFAULTS.sort", "\tif false then\n\t\ts.sort = ns.DEFAULTS.sort"),
    ("Core.lua", "\t\t\tif type(key) ~= \"string\" or key == \"\" or value ~= true then", "\t\t\tif type(key) ~= \"string\" then"),
    ("Core.lua", "\t\tif type(key) == \"string\" and key ~= \"\" and not seen[key] then", "\t\tif type(key) == \"string\" and key ~= \"\" then"),
    ("Core.lua", "\tif not Finite(p.minimap.angle) then\n\t\tp.minimap.angle = DEFAULT_ANGLE\n\tend",
     "\tif type(db.minimap.angle) ~= \"number\" then\n\t\tdb.minimap.angle = DEFAULT_ANGLE\n\tend"),
    ("Core.lua", "\tp.minimap.angle = p.minimap.angle % 360\n", "\n"),
    ("Core.lua", "\t\tif type(db.errors[i]) == \"table\" then", "\t\tif true then"),
    ("Core.lua", "\tdb.welcomed = db.welcomed == true or nil", "\tdb.welcomed = db.welcomed"),
    ("Core.lua", "local DEFAULT_ANGLE = 225", "local DEFAULT_ANGLE = 285"),
    ("Core.lua", "\tif not ns.db.welcomed then\n\t\t-- Once", "\tif true then\n\t\t-- Once"),
    # Core: the bundle button and its icon
    ("Core.lua", "\ticon:SetPoint(\"CENTER\", button, \"TOPLEFT\", size * RING_X, -size * RING_Y)", "\ticon:SetPoint(\"CENTER\", button, \"CENTER\", 0, 0)"),
    ("Core.lua", "\ticon:SetTexCoord(0.03, 0.97, 0.03, 0.97)", "\ticon:SetTexCoord(0.05, 0.95, 0.05, 0.95)"),
    ("Core.lua", "\t\ticon:AddMaskTexture(mask)", "\t\t-- not masked"),
    ("Core.lua", "\tns.Safe(\"bundle button\", FitIcon, ns.button)\n", "\n"),
    ("Core.lua", "ns.ICON = MEDIA .. \"MinimapBundle\"", "ns.ICON = \"Interface\\\\Icons\\\\Trade_Engineering\""),
    ("Core.lua", "\t\t\tif mouseButton == \"RightButton\" then\n\t\t\t\tns.Options.Toggle()", "\t\t\tif mouseButton == \"LeftButton\" then\n\t\t\t\tns.Options.Toggle()"),
    ("Core.lua", "\t\tbutton:LockHighlight()", "\t\tbutton:UnlockHighlight()"),
    ("Core.lua", "\tns.button:SetShown(ns.settings.enabled)\nend", "\tns.button:SetShown(true)\nend"),
    # Core: setters
    ("Core.lua", "\t\tns.button:SetShown(ns.settings.enabled)\n\t\tif ns.settings.enabled then", "\t\tif ns.settings.enabled then"),
    ("Core.lua", "\tif not ns.settings.enabled then\n\t\tns.Popup.Close(true)\n\tend\n\tns.Collector.Scan()\n\tns.Options.Refresh()", "\tif false then\n\t\tns.Popup.Close(true)\n\tend\n\tns.Collector.Scan()\n\tns.Options.Refresh()"),
    ("Core.lua", "\tns.settings.hover = hover and true or false", "\tns.settings.hover = true"),
    ("Core.lua", "\tns.profile.excluded[key] = excluded and true or nil", "\tns.profile.excluded[key] = nil"),
    ("Core.lua", "\tns.settings.columns = math.floor(Clamp(\"columns\", columns) + 0.5)", "\tns.settings.columns = math.floor(Clamp(\"columns\", columns))"),
    ("Core.lua", "\tcolumns = ns.Plain(columns)\n", "\n"),
    ("Core.lua", "\tns.profile.favorites[key] = favorite and true or nil", "\tns.profile.favorites[key] = true"),
    ("Core.lua", "\tns.profile.minimap.angle = DEFAULT_ANGLE\n\tns.SetEnabled(true)", "\tns.SetEnabled(true)"),
    ("Core.lua", "\t\tns.settings[key] = default\n\tend\n\tns.profile.minimap.angle", "\tend\n\tns.profile.minimap.angle"),
    ("Core.lua", "\t\telseif entry.frame:IsShown() then\n\t\t\tinBundle = inBundle + 1", "\t\telseif true then\n\t\t\tinBundle = inBundle + 1"),
    # Core: the slash command
    ("Core.lua", "\t\tif not Finite(value) or value < 1 or value > 8 then", "\t\tif not value or value < 1 or value > 8 then"),
    ("Core.lua", "\t\tns.SetExcluded(entry.key, command == \"leave\")", "\t\tns.SetExcluded(entry.key, true)"),
    ("Core.lua", "\t\tif place < 1 or place > count then", "\t\tif place < 1 then"),
    ("Core.lua", "\t\t\tnames[i] = Echo(candidates[i].label)", "\t\t\tnames[i] = candidates[i].label"),
    ("Core.lua", "\t\t\t\tns.Print(string.format(REFUSED[why] or REFUSED.missing, Echo(rest)))", "\t\t\t\tns.Print(string.format(REFUSED.missing, Echo(rest)))"),
    ("Core.lua", "\t\t\tif not ns.Collector.RemoveByName(rest) then", "\t\t\tif false then"),
    ("Core.lua", "\t\tns.ResetSettings()\n", "\t\tns.profile.minimap.angle = DEFAULT_ANGLE\n"),
    ("Core.lua", "\telseif command == \"status\" then\n\t\tPrintStatus()", "\telseif command == \"status\" then\n\t\tPrintHelp()"),
    # Core: the bundle button's place
    ("Core.lua", "\treturn (90 - ns.profile.minimap.angle) % 360", "\treturn ns.profile.minimap.angle % 360"),
    ("Core.lua", "\tns.profile.minimap.angle = (90 - place) % 360", "\tns.profile.minimap.angle = place % 360"),
    ("Core.lua", "\tplace = ns.Plain(place)\n", "\n"),
    ("Core.lua", "\t\tns.MinimapButton.Place(ns.button)\n\tend\n\tns.Popup.Refresh()\n\tns.Options.Refresh()\n\treturn true", "\tend\n\tns.Popup.Refresh()\n\tns.Options.Refresh()\n\treturn true"),
    ("Core.lua", "\treturn ns.PLACE_WORDS[math.floor(((place % 360) + 22.5) / 45) % 8 + 1]", "\treturn ns.PLACE_WORDS[math.floor((place % 360) / 45) % 8 + 1]"),
    ("Core.lua", "\tPLACE_NAMES[string.gsub(word, \" \", \"\")] = (i - 1) * 45", "\tPLACE_NAMES[word] = (i - 1) * 45"),
    ("Core.lua", "\t\tlocal word = string.gsub(string.lower(rest), \"[%s%-]\", \"\")", "\t\tlocal word = string.lower(rest)"),
    ("Core.lua", "\t\tif not Finite(place) or place < 0 or place > 360 then", "\t\tif not place or place > 360 then"),
    ("Core.lua", "\t\tif not Finite(place) or place < 0 or place > 360 then", "\t\tif not Finite(place) or place < 0 then"),
    ("Core.lua", "\t\tif not Finite(place) or place < 0 or place > 360 then", "\t\tif not place or place < 0 or place > 360 then"),
    ("Core.lua", "\tlocal place = math.floor(ns.GetPlace() + 0.5) % 360\n\treturn", "\tlocal place = math.floor(ns.GetPlace())\n\treturn"),
    ("Core.lua", "\t\t.. \", \" .. ns.settings.columns .. \" per row, order \" .. ns.SORT_LABELS[ns.settings.sort] .. \". \" .. PlaceText() .. \".\")", "\t\t.. \", \" .. ns.settings.columns .. \" per row, order \" .. ns.SORT_LABELS[ns.settings.sort] .. \".\")"),
    ("Core.lua", "\t\tprint(\"  No errors logged.\")", "\t\tprint(\"  No errors.\")"),
    # Collector: finding
    ("Collector.lua", "or name == ns.BUTTON_NAME or BLIZZARD[name] then", "or name == ns.BUTTON_NAME then"),
    ("Collector.lua", "\tif not frame:IsObjectType(\"Button\") or frame:IsProtected() then", "\tif not frame:IsObjectType(\"Button\") then"),
    ("Collector.lua", "LooksLikePin(name) then\n\t\treturn false", "false then\n\t\treturn false"),
    ("Collector.lua", "\t\tor width < MIN_SIZE or width > MAX_SIZE", "\t\tor width > MAX_SIZE"),
    ("Collector.lua", "or width > MAX_SIZE or height < MIN_SIZE or height > MAX_SIZE then", "or height < MIN_SIZE then"),
    ("Collector.lua", "\treturn (frame:GetScript(\"OnClick\") or frame:GetScript(\"OnMouseUp\") or frame:GetScript(\"OnMouseDown\")) ~= nil", "\treturn true"),
    ("Collector.lua", "\tif not frame:IsObjectType(\"Frame\") then\n\t\treturn false, \"kind\"", "\tif false then\n\t\treturn false, \"kind\""),
    ("Collector.lua", "\tif frame == ns.button or frame == ns.Popup.GetFrame() then", "\tif frame == ns.button then"),
    ("Collector.lua", "or frame == Minimap or frame == _G.MinimapCluster then", "or frame == Minimap then"),
    ("Collector.lua", "\tif frame.IsProtected and frame:IsProtected() == true then\n\t\treturn false, \"protected\"", "\tif false then\n\t\treturn false, \"protected\""),
    ("Collector.lua", "\tif type(frame.displayName) == \"string\" and frame.displayName ~= \"\" then", "\tif false then"),
    ("Collector.lua", "\tif type(object) == \"table\" and type(object.label) == \"string\" and object.label ~= \"\" then", "\tif false then"),
    ("Collector.lua", "\ttext = string.gsub(text, \"(%l)(%u)\", \"%1 %2\")", "\ttext = text"),
    # Collector: taking and putting back
    ("Collector.lua", "\tframe:SetPoint(\"CENTER\", container, \"TOPLEFT\", entry.x, entry.y)", "\tframe:SetPoint(\"CENTER\", container, \"TOPLEFT\", entry.x, -entry.y)"),
    ("Collector.lua", "\t\tpcall(frame.fadeOut.Stop, frame.fadeOut)", "\t\t-- left playing"),
    ("Collector.lua", "\tif frame:GetAlpha() < 1 then\n\t\tframe:SetAlpha(1)", "\tif false then\n\t\tframe:SetAlpha(1)"),
    ("Collector.lua", "\tif not entry.collected and frame:GetParent() ~= container then", "\tif true then"),
    ("Collector.lua", "\tframe:SetFixedFrameStrata(false)\n\tframe:SetFixedFrameLevel(false)", "\tframe:SetFixedFrameLevel(false)"),
    ("Collector.lua", "\tframe:SetFrameLevel(container:GetFrameLevel() + 5)", "\tframe:SetFrameLevel(container:GetFrameLevel())"),
    ("Collector.lua", "\tframe:SetScript(\"OnDragStart\", entry.dragStart)\n\tframe:SetScript(\"OnDragStop\", entry.dragStop)\n\tif not",
     "\tif not"),
    ("Collector.lua", "\tframe:SetParent(home.parent or Minimap)", "\tframe:SetParent(Minimap)"),
    ("Collector.lua", "\tframe:SetFrameStrata(home.strata)\n", "\n"),
    ("Collector.lua", "\tframe:SetFrameLevel(home.level)\n", "\n"),
    ("Collector.lua", "\t\tframe:SetFixedFrameStrata(true)\n\t\tframe:SetFixedFrameLevel(true)", "\t\tframe:SetFixedFrameLevel(true)"),
    ("Collector.lua", "\t\tframe:SetScript(\"OnDragStart\", home.dragStart)", "\t\tframe:SetScript(\"OnDragStart\", nil)"),
    ("Collector.lua", "\t\tframe:SetPoint(point[1], point[2], point[3], point[4], point[5])", "\t\tframe:SetPoint(point[1], point[2], point[3], 0, 0)"),
    ("Collector.lua", "\t\t\tpcall(lib.Refresh, lib, entry.libName)", "\t\t\t-- not refreshed"),
    ("Collector.lua", "\t\tif entry.collected and not entry.busy then\n\t\t\tCollector.Place(entry)", "\t\tif false then\n\t\t\tCollector.Place(entry)"),
    ("Collector.lua", "\t\tif entry.collected and not entry.busy and parent ~= ns.Popup.GetFrame() then", "\t\tif false then"),
    ("Collector.lua", "\t\t\tentry.home.dragStart = handler", "\t\t\tentry.home.dragStart = entry.home.dragStart"),
    ("Collector.lua", "\t\tframe:SetScript(script, ours)\n", "\n"),
    ("Collector.lua", "\t\tif libName and frame.isMouseDown and", "\t\tif false and frame.isMouseDown and"),
    # Collector: order
    ("Collector.lua", "\t\tif favoriteA ~= favoriteB then\n\t\t\treturn favoriteA", "\t\tif false then\n\t\t\treturn favoriteA"),
    ("Collector.lua", "\t\t\tif mode == \"reverse\" then\n\t\t\t\treturn labelA > labelB", "\t\t\tif false then\n\t\t\t\treturn labelA > labelB"),
    ("Collector.lua", "\t\t\treturn ranks[a.key] < ranks[b.key]", "\t\t\treturn ranks[a.key] > ranks[b.key]"),
    ("Collector.lua", "\t\t\tfollowers[last] = followers[last] or {}\n\t\t\ttable.insert(followers[last], key)", "\t\t\tfollowers[last] = followers[last] or {}"),
    ("Collector.lua", "\t\tif favorites[item.key] then\n\t\t\tsequence[#sequence + 1] = item", "\t\tif false then\n\t\t\tsequence[#sequence + 1] = item"),
    ("Collector.lua", "\tSaveOrder()\n\tns.settings.sort = \"custom\"", "\tns.settings.sort = \"custom\""),
    ("Collector.lua", "\tSaveOrder()\n\tns.settings.sort = \"custom\"\n", "\tSaveOrder()\n"),
    ("Collector.lua", "\tif #matches == 1 then\n\t\treturn matches[1]", "\tif #matches >= 1 then\n\t\treturn matches[1]"),
    # Collector: apply, scan, by hand
    ("Collector.lua", "\t\tlocal wanted = enabled and not ns.profile.excluded[entry.key]", "\t\tlocal wanted = enabled"),
    ("Collector.lua", "\t\t\t\tentry.broken = true\n", "\n"),
    ("Collector.lua", "\t\t\t\t\tentry.collected = true\n\t\t\t\t\tpcall(PutBack, entry)", "\t\t\t\t\tentry.collected = true"),
    ("Collector.lua", "\t\t\tlibCallbackRegistered = pcall(lib.RegisterCallback, Collector, \"LibDBIcon_IconCreated\", \"OnIconCreated\")",
     "\t\t\tlibCallbackRegistered = true"),
    ("Collector.lua", "\tfor _, parent in ipairs({ Minimap, _G.MinimapBackdrop }) do", "\tfor _, parent in ipairs({ Minimap }) do"),
    ("Collector.lua", "\t\tif not byFrame[frame] and Collector.CanTake(frame, name) then", "\t\tif not byFrame[frame] and type(frame) == \"table\" then"),
    ("Collector.lua", "\tns.profile.manual[entry.key] = true\n", "\n"),
    ("Collector.lua", "\tns.profile.manual[name] = nil\n\tns.profile.excluded[name] = true\n\tCollector.Apply()\n\treturn true",
     "\tns.profile.manual[name] = nil\n\tCollector.Apply()\n\treturn true"),
    # Popup
    ("Popup.lua", "\tlocal color = pinned and BORDER_PINNED or BORDER_NORMAL", "\tlocal color = BORDER_NORMAL"),
    ("Popup.lua", "\t\tif favorites[entry.key] then\n\t\t\tused = used + 1", "\t\tif true then\n\t\t\tused = used + 1"),
    ("Popup.lua", "\t\tif entry.collected and entry.frame:IsShown() then\n\t\t\tshown[#shown + 1] = entry", "\t\tif entry.collected then\n\t\t\tshown[#shown + 1] = entry"),
    ("Popup.lua", "\tlocal columns = math.max(1, math.min(#shown, ns.settings.columns))", "\tlocal columns = math.max(1, ns.settings.columns)"),
    ("Popup.lua", "\t\tentry.y = -(PADDING + row * CELL + CELL / 2)", "\t\tentry.y = -(PADDING + row * CELL)"),
    # Popup: where the panel goes
    ("Popup.lua", "\t\treturn edge .. \"RIGHT\", edge .. \"LEFT\", -GAP, 0", "\t\treturn edge .. \"LEFT\", edge .. \"RIGHT\", GAP, 0"),
    ("Popup.lua", "\t\treturn \"TOP\" .. edge, \"BOTTOM\" .. edge, 0, -GAP", "\t\treturn \"BOTTOM\" .. edge, \"TOP\" .. edge, 0, GAP"),
    ("Popup.lua", "\treturn \"BOTTOM\" .. edge, \"TOP\" .. edge, 0, GAP", "\treturn \"TOP\" .. edge, \"TOP\" .. edge, 0, GAP"),
    ("Popup.lua", "\tif math.abs(dx) + 1 >= math.abs(dy) then", "\tif true then"),
    ("Popup.lua", "\tlocal sideEdge = onUpperHalf and \"TOP\" or \"BOTTOM\"", "\tlocal sideEdge = \"TOP\""),
    ("Popup.lua", "\tlocal upEdge = onRightHalf and \"RIGHT\" or \"LEFT\"", "\tlocal upEdge = \"RIGHT\""),
    ("Popup.lua", "\t\tsides = { away, towardsMiddleY, OPPOSITE[towardsMiddleY], OPPOSITE[away] }", "\t\tsides = { away, OPPOSITE[away], towardsMiddleY, OPPOSITE[towardsMiddleY] }"),
    ("Popup.lua", "\t\tsides = { away, towardsMiddleX, OPPOSITE[towardsMiddleX], OPPOSITE[away] }", "\t\tsides = { away, OPPOSITE[towardsMiddleX], towardsMiddleX, OPPOSITE[away] }"),
    ("Popup.lua", "\t\tif panelLeft >= -SLACK and panelBottom >= -SLACK\n", "\t\tif true or panelLeft >= -SLACK and panelBottom >= -SLACK\n"),
    ("Popup.lua", "and panelBottom + height <= screenHeight + SLACK then", "and true then"),
    ("Popup.lua", "\t\tlocal panelBottom = boxBottom + boxHeight * Up(relativePoint) + y * ratio - height * Up(point)", "\t\tlocal panelBottom = boxBottom + boxHeight * Up(relativePoint) + y * ratio"),
    ("Popup.lua", "\t\tlocal panelLeft = boxLeft + boxWidth * Across(relativePoint) + x * ratio - width * Across(point)", "\t\tlocal panelLeft = boxLeft + boxWidth * Across(relativePoint) + x * ratio"),
    ("Popup.lua", "\t\t\tif not covers then\n", "\t\t\tif true then\n"),
    ("Popup.lua", "\t\tif Layout(false) or Situation() ~= placedFor then", "\t\tif Layout(false) then"),
    ("Popup.lua", "\t\tif Layout(false) or Situation() ~= placedFor then", "\t\tif Situation() ~= placedFor then"),
    ("Popup.lua", "\t\tif ns.settings.hover then\n\t\t\t-- Stays", "\t\tif true then\n\t\t\t-- Stays"),
    ("Popup.lua", "\t\tpinned = true\n\t\tUpdateBorder()", "\t\tUpdateBorder()"),
    ("Popup.lua", "\tif ns.settings.hover and ns.settings.enabled then\n\t\tPopup.Open()", "\tif ns.settings.enabled then\n\t\tPopup.Open()"),
    ("Popup.lua", "\t\t\tif okStrata and MENU_STRATA[strata] then", "\t\t\tif false then"),
    ("Popup.lua", "\t\tor frame:IsMouseOver(HOVER_MARGIN, -HOVER_MARGIN, -HOVER_MARGIN, HOVER_MARGIN)", "\t\tor frame:IsMouseOver()"),
    ("Popup.lua", "\tif not IsMouseButtonDown(dragMouseButton) then\n\t\tPopup.EndDrag()", "\tif false then\n\t\tPopup.EndDrag()"),
    ("Popup.lua", "\t\treturn -- well outside the panel", "\t\t-- even well outside the panel"),
    ("Popup.lua", "\t\tns.MoveButton(entry.key, ns.Collector.IndexOf(target))", "\t\t-- not moved"),
    ("Popup.lua", "\t\telseif now - lastOver >= ns.settings.closeDelay then", "\t\telseif now - lastOver >= 3 then"),
    ("Popup.lua", "\tcatcher:Show()\n\tUpdateMarks()", "\tUpdateMarks()"),
    ("Popup.lua", "\t\tns.Safe(\"drag\", Popup.EndDrag)\n\tend)", "\tend)"),
    ("Popup.lua", "\t\tGameTooltip:AddLine(\"Click: keep it open\", 0.6, 0.6, 0.6)", "\t\tGameTooltip:AddLine(\"Click: open\", 0.6, 0.6, 0.6)"),
    ("Popup.lua", "\t\tif down then\n\t\t\tGameTooltip:SetPoint(\"TOP\" .. side, frame, \"BOTTOM\" .. side, 0, -2)", "\t\tif false then\n\t\t\tGameTooltip:SetPoint(\"TOP\" .. side, frame, \"BOTTOM\" .. side, 0, -2)"),
    # Options
    ("Options.lua", "\t\tcheck.mark:SetShown(value == true)", "\t\tcheck.mark:SetShown(true)"),
    ("Options.lua", "\t\tif mouseButton == \"LeftButton\" and self.check and self.check:IsEnabled() then", "\t\tif false then"),
    ("Options.lua", "\t\t\tif not refreshing and ns.settings.columns ~= value then\n\t\t\t\tns.Safe(\"options\", ns.SetColumns, value)\n\t\t\tend\n\t\tend, slider)",
     "\t\tend, slider)"),
    ("Options.lua", "\t\t\tif math.floor(self.Slider:GetValue() + 0.5) ~= ns.settings.columns then\n\t\t\t\tself:SetValue(ns.settings.columns)", "\t\t\tif false then\n\t\t\t\tself:SetValue(ns.settings.columns)"),
    # Options: the place slider
    ("Options.lua", "\t\t\tif math.floor(self.Slider:GetValue() + 0.5) ~= ShownPlace() then\n\t\t\t\tself:SetValue(ShownPlace())", "\t\t\tif false then\n\t\t\t\tself:SetValue(ShownPlace())"),
    ("Options.lua", "\tif not refreshing and value ~= ShownPlace() then", "\tif value ~= -1 then"),
    ("Options.lua", "\t\t\tRefreshStatus()\n\t\t\tFollowPlace()", "\t\t\tRefreshStatus()"),
    ("Options.lua", "\tfor _, key in ipairs({ \"hover\", \"columns\", \"sort\", \"place\" }) do", "\tfor _, key in ipairs({ \"hover\", \"columns\", \"sort\" }) do"),
    ("Options.lua", "local PLACE_STEPS = 359", "local PLACE_STEPS = 355"),
    ("Options.lua", "\t\t\tself:SetValue(ShownPlace())\n\t\t\tself.valueText:SetText(PlaceLabel(ShownPlace()))", "\t\t\tself.valueText:SetText(PlaceLabel(ShownPlace()))"),
    ("Options.lua", "\treturn string.upper(string.sub(word, 1, 1)) .. string.sub(word, 2)", "\treturn word"),
    ("Options.lua", "\t\t\tns.Safe(\"options\", ns.SetSort, NextSort())", "\t\t\tns.Safe(\"options\", ns.SetSort, \"name\")"),
    ("Options.lua", "end, mode)\n\t\t\tend\n\t\tend)\n\t\tdropdown.refresh = function(self)\n\t\t\tif not (type(self.IsMenuOpen) == \"function\" and self:IsMenuOpen()) then\n\t\t\t\tself:GenerateMenu()\n\t\t\tend\n\t\tend\n\telse", "end, mode)\n\t\t\tend\n\t\tend)\n\t\tdropdown.refresh = function(self)\n\t\t\tif not (type(self.IsMenuOpen) == \"function\" and self:IsMenuOpen()) then\n\t\t\tend\n\t\tend\n\telse"),
    ("Options.lua", "\t\tns.Safe(\"options\", ns.SetFavorite, key, not ns.profile.favorites[key])", "\t\tns.Safe(\"options\", ns.SetFavorite, key, true)"),
    ("Options.lua", "\t\tns.SetExcluded(row.key, not value)", "\t\tns.SetExcluded(row.key, value)"),
    ("Options.lua", "\t\tlocal column = (i > half) and 1 or 0", "\t\tlocal column = 0"),
    ("Options.lua", "\t\t\tlabel = label .. \" |cff808080(hidden)|r\"", "\t\t\tlabel = label"),
    ("Options.lua", "\t\trow.check:SetEnabled(ns.settings.enabled)", "\t\trow.check:SetEnabled(true)"),
    ("Options.lua", "\temptyText:SetShown(#entries == 0)", "\temptyText:SetShown(false)"),
    ("Options.lua", "\tcountText:SetText((inBundle + hidden) .. \" in the bundle, \" .. left .. \" on the minimap\")", "\tcountText:SetText(inBundle .. \" in the bundle, \" .. left .. \" on the minimap\")"),
    ("Options.lua", "\tpanel:SetHeight(INSET_TOP + (-listTop) + listHeight + 10 + INSET_BOTTOM)", "\tpanel:SetHeight(300)"),
    ("Options.lua", "\t\tif row:IsVisible() and row:IsMouseOver() then", "\t\tif row:IsVisible() then"),
    ("Options.lua", "\t\t\trow.extra(row)", "\t\t\t-- no more"),
    ("Options.lua", "\t\t\t\tpcall(frame.SetPortraitTexCoord, frame, PORTRAIT_COORDS[1], PORTRAIT_COORDS[2], PORTRAIT_COORDS[3], PORTRAIT_COORDS[4])", "\t\t\t\t-- left as it is"),
    ("Options.lua", "local PORTRAIT_COORDS = { 0.03 - 2 * 0.94 / 58, 0.03 + 60 * 0.94 / 58, 0.03, 0.03 + 62 * 0.94 / 58 }", "local PORTRAIT_COORDS = { 0.03 - 2 * 0.94 / 58, 0.03 + 60 * 0.94 / 58, 0, 62 * 0.94 / 58 }"),
    ("Options.lua", "\t\t\tframe.CloseButton:SetScript(\"OnClick\", function()\n\t\t\t\tframe:Hide()\n\t\t\tend)", "\t\t\tlocal _ = frame"),
    ("Options.lua", "\t\ttinsert(UISpecialFrames, \"MinimapBundleOptions\") -- Escape closes it", "\t\t-- Escape does nothing"),
    ("Options.lua", "\tnote = found > 0 and (\"Found \" .. ns.Plural(found, \"new button\") .. \".\") or \"No new buttons found.\"", "\tnote = \"No new buttons found.\""),
    ("Options.lua", "\tif note and noteUntil and GetTime() < noteUntil then", "\tif note then"),
    ("Options.lua", "\t\tmasterText:SetText(\"Gathering: OFF\")", "\t\tmasterText:SetText(\"Gathering: ON\")"),
    ("Options.lua", "\t\tif not string.find(key, \"^row:\") then -- the list's boxes: RefreshList\n\t\t\tns.Safe(\"options\", control.refresh, control)", "\t\tif false then\n\t\t\tns.Safe(\"options\", control.refresh, control)"),
]

def Try(item):
    i, (fname, old, new) = item
    tmp = pathlib.Path(tempfile.mkdtemp()) / NAME
    try:
        shutil.copytree(SRC, tmp, ignore=shutil.ignore_patterns("tests", ".git", "docs"))
        text = (tmp / fname).read_text()
        if text.count(old) != 1:
            return i, f"pattern found {text.count(old)} times in {fname}: {old[:60]!r}"
        (tmp / fname).write_text(text.replace(old, new))
        r = subprocess.run([sys.executable, str(HERE / "run.py"), "--addon", str(tmp), "--ui", _a.ui, "--soak", str(_a.soak)],
                           capture_output=True, text=True)
        return i, None if r.returncode != 0 else f"NOT caught: {fname}: {old[:80]!r}"
    finally:
        shutil.rmtree(tmp.parent, ignore_errors=True)


# The suite must pass unbroken at this soak length first, or every mutation would
# look caught.
_base = subprocess.run([sys.executable, str(HERE / "run.py"), "--addon", str(SRC), "--ui", _a.ui, "--soak", str(_a.soak)],
                       capture_output=True, text=True)
if _base.returncode != 0:
    print(_base.stdout[-2000:])
    sys.exit(f"the unbroken suite fails at --soak {_a.soak}: fix that first")

with concurrent.futures.ThreadPoolExecutor(max_workers=_a.jobs) as pool:
    results = sorted(pool.map(Try, enumerate(M, 1)))
missed = [(i, why) for i, why in results if why]
for i, why in missed:
    print(f"{i}: {why}")
print(f"{len(M) - len(missed)} of {len(M)} caught")
sys.exit(1 if missed else 0)
