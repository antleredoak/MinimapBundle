# Credits

## Original work

All of MinimapBundle's code, its tests and its icon are original, by AntleredOak, under the MIT license (see [LICENSE](LICENSE)). The icon (`Media/MinimapBundle.tga`, and `docs/logo.png` at 512 px: a brass ring in green mist, with three round buttons gathered on the land inside it, painted in the style of the game's own icons) is drawn from scratch by `tests/make_textures.py`; it uses no game art. It is a sibling of ClearView's icon, by the same author, and drawn with the same painting code.

MinimapBundle uses no libraries. The minimap button (`MinimapButton.lua`) is its own small code, shared with the author's other addons.

## The game's own art and templates

Used by name while the game runs; none of it is shipped with the addon. All of it belongs to Blizzard Entertainment.

- The bundle button's frame: the game's tracking-button border, background and highlight (file IDs 136430, 136467, 136477), and the round mask that cuts the icon to fit its ring (`Interface\CharacterFrame\TempPortraitAlphaMask`).
- The panel: the game's tooltip look (`TooltipBackdropTemplate`); the favorite star (the auction house's atlases `auctionhouse-icon-favorite` and `auctionhouse-icon-favorite-off`).
- The settings window: the templates `ButtonFrameTemplate`, `MinimalSliderWithSteppersTemplate`, `WowStyle1DropdownTemplate`, `UIPanelButtonTemplate`, and on older clients `DefaultPanelTemplate`, `UIPanelCloseButtonDefaultAnchors`, `UICheckButtonTemplate` and `UISliderTemplateWithLabels`; the atlases `checkbox-minimal`, `checkmark-minimal` and `Options_HorizontalDivider`; the tick-box sound.

## Facts taken from other projects

No code was copied from these. They were read for facts.

- [ForeverAPI](https://github.com/zmarotrix/ForeverAPI) by Maro (MIT): which functions, events and widget methods WoW Forever has, and a dump of the frames the game has at login.
- Blizzard's interface code, as published in [wow-ui-source](https://github.com/Gethe/wow-ui-source) (branch `forever`): the minimap's own frames, the templates and atlases above.
- [LibDBIcon-1.0](https://www.curseforge.com/wow/addons/libdbicon-1-0), which many addons use for their minimap buttons: how its buttons are named (`LibDBIcon10_<name>`), how they are made and refreshed, and the functions and callback it offers (`GetButtonList`, `GetMinimapButton`, `Refresh`, `LibDBIcon_IconCreated`), so that MinimapBundle can find its buttons and give them back. MinimapBundle does not include or need it; it talks to it only when another addon has loaded it.

## Test tools

- [lupa](https://pypi.org/project/lupa/): runs the addon in Lua 5.1 from Python, in a stand-in client written for these tests.
- [luacheck](https://github.com/lunarmodules/luacheck): static checks of the Lua code.
- GitHub Actions: runs the tests on every push and publishes the releases.
- [Pillow](https://python-pillow.org/) and [NumPy](https://numpy.org/): draw the icon.
