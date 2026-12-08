<p align="center"><img src="docs/logo.png" width="128" alt="MinimapBundle icon"></p>

# MinimapBundle

Gathers your addons' minimap buttons behind one button. Point at it and they open in a small panel beside it.

Made for **World of Warcraft: Forever** (interface 16001).

## Features

- **One button instead of a ring of them.** Every addon's minimap button moves into a panel behind the MinimapBundle button: buttons made with LibDBIcon (Deadly Boss Mods, TradeSkillMaster, Questie and most others), buttons an addon made by hand, and any frame you name with `/bundle add`. The game's own minimap buttons (the clock, the zoom buttons, the group finder eye and so on) stay where they are.
- **Point to open.** The panel opens beside the bundle button, on the side away from the minimap where there is room (otherwise on another side, never over the button), and closes a moment after the mouse leaves. **Click** the bundle button to keep it open. Prefer clicking only? Turn off "Open on mouse-over".
- **Your order.** A to Z, Z to A, or your own: **drag a button inside the panel** and the others make room. **Favorites** come first and carry a gold star.
- **Buttons per row**, from 1 to 8.
- **Leave any button on the minimap**, or turn gathering off: every button goes back exactly where it was, with its own drag and position.
- A settings window in the game's own style, with every button listed: a star to make it a favorite, a box to keep it in the bundle.
- **Settings for all characters, or one.** At the top of the settings window, **Settings for** picks **All characters** (the same on every character of your account, as before) or **This character**: that character keeps its own, starting as a copy of the shared ones. The panel's settings, the bundle button's place, which buttons are in the bundle, favorites, your own order and the frames you added by hand all follow the choice.

## Install

- From **CurseForge**: install it for the **Forever** game version.
- From **GitHub**: download `MinimapBundle-<version>.zip` from the [Releases](https://github.com/antleredoak/MinimapBundle/releases) page and unzip it into the folder below.
- By hand: put the `MinimapBundle` folder in `World of Warcraft\_forever_\Interface\AddOns`, then start the game (or restart it if it was running).

## Use

- **Point** at the bundle button on the minimap: the panel opens. **Click** it to keep the panel open; click again to let it close.
- **Right-click** it for the settings window. **Drag** it to move it round the minimap, or set **Place on the minimap** in the settings window (or `/bundle place`).
- **Drag a button inside the panel** to put it somewhere else.
- About five seconds after your first login, one line in chat tells you this.

### Commands

`/bundle` or `/minimapbundle`:

| Command | What it does |
|---|---|
| `/bundle` | Opens the settings window |
| `/bundle list` | Every minimap button it knows about, and where each one is |
| `/bundle on`, `off` | Gathers the buttons, or puts them all back on the minimap |
| `/bundle hover on`, `off` | Opens the panel by pointing at the bundle button, or only by clicking it |
| `/bundle columns <1 to 8>` | Buttons per row |
| `/bundle sort name`, `reverse`, `custom` | The order: A to Z, Z to A, or your own |
| `/bundle place <0 to 359>`, or `top`, `top right`, `right` and so on | Where the bundle button sits round the minimap, in degrees clockwise from the top (0 top, 90 right, 180 bottom, 270 left) |
| `/bundle favorite <button>`, `unfavorite <button>` | Favorites come first, with a star |
| `/bundle move <button> <place>` | Puts a button at a place in the order (1 is first) |
| `/bundle leave <button>`, `take <button>` | Leaves a button on the minimap, or takes it back into the bundle |
| `/bundle add <frame name>`, `remove <frame name>` | Takes in a button it does not find by itself, or stops |
| `/bundle profile all`, `character` | Settings shared by all your characters, or this character's own |
| `/bundle status` | What it is doing now |
| `/bundle reset` | Settings back to how they came, and the bundle button back in its place (your favorites, your order and the buttons you left out are kept; only the settings in use: this character's own, or the shared ones) |
| `/bundle debug` | What to send when something is wrong |
| `/bundle help` | The list of commands |

A `<button>` can be its name as `/bundle list` shows it, or part of it: `/bundle favorite dbm`.

## What the game allows

- MinimapBundle only moves **other addons' own buttons**. The game's protected frames (action bars, unit frames, secure buttons) may not be moved by addons, so it never touches them, and `/bundle add` refuses them. That is also why gathering works the same in combat.
- A button its own addon hides stays hidden; it just gets no place in the panel until its addon shows it again.
- Some addons move their button back onto the minimap now and then. MinimapBundle puts it straight back in its place in the panel; if one keeps escaping, `/bundle debug` shows what it sees.
- A button that refuses to be moved at all is left on the minimap, and `/bundle list` says so.

## Privacy

MinimapBundle saves only its own settings, account-wide, in `MinimapBundleDB` in your SavedVariables folder: the settings, where the bundle button sits, which buttons are favorites or left on the minimap, your own order, the frames you added by hand, the same again for each character that has its own (under its name and realm), and the last 20 errors it met (for `/bundle debug`). It sends nothing anywhere: no chat messages, no addon messages, no network.

## Development

The `tests` folder runs the addon in a stand-in client, offline (it is left out of the package, as are `docs`, `tools` and the dot-files):

- `run.py`: every scenario, plus a random soak. Needs Python 3 and [lupa](https://pypi.org/project/lupa/) (Lua 5.1).
- `static.py`: checks every function, widget method, template, font, event and texture the addon names against the client, using [ForeverAPI](https://github.com/zmarotrix/ForeverAPI) and Blizzard's UI source ([wow-ui-source](https://github.com/Gethe/wow-ui-source), branch `forever`).
- `mutate.py`: breaks one line at a time and checks the suite notices.
- `make_textures.py`: draws the icon; `--check` compares it with the shipped file, and `--png docs/logo.png` writes the 512 px logo.

The tools are pinned in `tests/requirements.txt`. The game's API and UI source go next to the repository, not in it:

```
pip install -r tests/requirements.txt
git clone --depth 1 https://github.com/zmarotrix/ForeverAPI ../ForeverAPI
git clone --depth 1 --branch forever https://github.com/Gethe/wow-ui-source ../wow-ui-source
python3 tests/run.py --addon . --ui ../wow-ui-source/Interface/AddOns
python3 tests/static.py --addon . --api ../ForeverAPI/docs/api.json --ui ../wow-ui-source/Interface/AddOns
python3 tests/mutate.py --addon . --ui ../wow-ui-source/Interface/AddOns
luacheck .
python3 tools/package.py          # dist/MinimapBundle-<version>.zip, the files players install
```

### Builds and releases

`main` changes only through pull requests. GitHub Actions (`.github/workflows/build.yml`) runs all of the above on every pull request into `main` and again on every merge: the scenarios, two 10,000-step soaks, the check against the client, luacheck, the icon check, the zip built and tested again unzipped, and the mutation tests. A pull request can be merged once *Tests and package* and *Mutation tests* have passed. The zip is kept with each run, and each run's page sums up the numbers.

To release:

1. On a branch, raise `## Version:` in `MinimapBundle.toc` and add a `## <version> (<date>)` entry at the top of `CHANGELOG.md`.
2. Open a pull request into `main`. Once the tests pass, the workflow pushes the tag `v<version>-alpha.<n>` (a new one for each new push to the pull request), CurseForge builds an alpha file from it, and a comment on the pull request says how to get it: in the CurseForge app, right-click MinimapBundle, *Release Type*, *Alpha*; or the zip from the run.
3. Try the alpha in game, then merge. The workflow tests `main` again, pushes the tag `v<version>` and publishes a GitHub release on it, with the zip and the changelog entry as its notes; CurseForge builds the release from that tag.

A version that is released already is not released again: a pull request that does not raise the version makes no alpha, and merging it releases nothing.

### CurseForge

CurseForge builds its own file from each pushed tag, through a webhook on this repository (CurseForge's automatic packaging). The tag is only pushed once the tests pass, so only tested versions reach CurseForge. Its packager reads `.pkgmeta`: the package is named `MinimapBundle`, the folders `tests`, `docs` and `tools` and the dot-files are left out (the same files as the GitHub zip), and the changelog shown on CurseForge is `CHANGELOG.md`. A tag with "alpha" in its name (a pull request's `v<version>-alpha.<n>`) is an alpha; a tag with neither "alpha" nor "beta" in its name is a release.

## License and credits

MIT; see [LICENSE](LICENSE). Credits are in [CREDITS.md](CREDITS.md).

World of Warcraft and Blizzard Entertainment are trademarks or registered trademarks of Blizzard Entertainment, Inc. in the U.S. and/or other countries. MinimapBundle is not affiliated with or endorsed by Blizzard Entertainment.
