-- luacheck settings for MinimapBundle (https://github.com/lunarmodules/luacheck)
std = "lua51"
max_line_length = false
exclude_files = { "tests/" }

-- What the addon sets: its saved variables and its slash command.
globals = {
	"MinimapBundleDB",
	"SLASH_MINIMAPBUNDLE1",
	"SLASH_MINIMAPBUNDLE2",
	"SlashCmdList",
}

-- What it reads from the game.
read_globals = {
	"AddonCompartmentFrame", "C_AddOns", "C_Texture", "C_Timer", "C_XMLUtil", "CreateFrame", "GameTooltip",
	"GetCursorPosition", "GetMinimapShape", "GetMouseFoci", "GetTime", "IsMouseButtonDown", "MinimalSliderWithSteppersMixin",
	"GetRealmName", "Minimap", "UnitName", "PlaySound", "SOUNDKIT", "UIParent", "UISpecialFrames", "WorldFrame", "geterrorhandler", "hooksecurefunc",
	"issecretvalue", "strtrim", "time", "tinsert",
}
