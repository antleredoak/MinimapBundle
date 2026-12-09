# Changelog

## 1.2.0 (2026-12-08)

- New: settings for all characters, or one: **Settings for** at the top of the settings window (or `/bundle profile all` and `/bundle profile character`). **All characters** is how it was: every character of your account shares the same settings. **This character** gives the character you are playing its own, starting as a copy of the shared ones; the panel's settings, the bundle button's place, which buttons are in the bundle, favorites, your own order and the frames you added by hand then change for it alone. Going back to All characters keeps its own for next time. Reset puts back only the settings in use.
- The settings window is a little wider (500 instead of 470), for Settings for.

## 1.1.0 (2026-12-08)

- Fixed: with the bundle button on the top of the minimap (or on its right) and the minimap in the top right corner of the screen, the panel opened over the bundle button, so it could no longer be clicked, right-clicked or dragged. The panel now opens away from the minimap only where there is room for it, and otherwise on another side, never over the button. It also finds its place again when it grows while open, or when the minimap is moved in Edit Mode.
- New: **Place on the minimap** in the settings window, under "Bundle button": a slider that moves the bundle button round the minimap. It follows the button when you drag it.
- New: `/bundle place <0 to 359>` (clockwise from the top: 0 top, 90 right, 180 bottom, 270 left), or a word: `top`, `top right`, `right`, `bottom left` and so on. `/bundle status` says where the button is.
- Fixed: the "Buttons per row" slider raised an error each time the settings window refreshed.

## 1.0.0 (2026-12-07)

First release.

- Gathers your other addons' minimap buttons behind one button on the minimap: buttons made with LibDBIcon, buttons an addon made by hand, and any frame you name with `/bundle add`. The game's own minimap buttons are left alone.
- Point at the bundle button and the buttons open in a panel beside it, on the side away from the minimap; it closes a moment after the mouse leaves. Click the bundle button to keep it open. Prefer clicking? Turn off "Open on mouse-over".
- Buttons per row (1 to 8), and the order: A to Z, Z to A, or your own. Drag a button inside the panel to move it; the others make room. Favorites come first and carry a gold star.
- Leave any button on the minimap, or turn gathering off: every button goes back exactly where it was.
- A settings window in the game's own style: right-click the bundle button, or type `/bundle`.
- `/bundle` commands for everything the window does, plus `list`, `status` and `debug`.
