# MatrixRainUI

Matrix Rain Omni's rain, in Lua, on black behind Blizzard's menus and windows
in WoW: Forever (Interface 16001). Its own addon; Goblin Eye is untouched.

- The rain follows Matrix Rain Omni (Yufok1/Matrix-Rain-HTML-Background,
  commit 9b00bc8) in its default view: 10 px columns, half on, 35 ms steps,
  40-step trails that never move, the same stepped fade, the same 3D lattice
  and depth sizes. Size changes only by font size; nothing warps or ripples.
- Moving steers it on straight axes only: forward = toward you, back = away,
  strafe or turn = left/right, standing still = down.
- Each Blizzard window's decorative backdrop art is hidden and painted black;
  buttons, slots, icons, portraits, maps, models, text and tooltips stay as
  they are. Windows whose picture is the content (the flight master's map,
  maps, barber shop, cut scenes, anything screen-sized) are left completely
  alone. WINDOWS.md lists every window: what goes black, what stays, why.
  Other addons' windows are left alone. Windows that load during combat get
  their rain once combat ends.
- Text stays readable on black: anything Blizzard draws in dark parchment
  ink (quest text, gossip options, books, mail, merchants, trainers) is
  redrawn light with its hue kept and a black shadow, the moment Blizzard
  sets it. Behind text the rain dims to 22% so the words stand clear.
- Camera: Fixed (default), Corkscrew, Gyroscope or Showcase, Matrix Rain
  Omni's own paths. The rain stays put and the camera turns around it; glyphs
  stay upright and flat to the screen. While it turns, every glyph moves every
  frame, so the faintest far specks are left out to keep the cost down.

Options > AddOns > MatrixRainUI, or `/mrui on | off | strength 10-100 |
color <name> | camera fixed/corkscrew/gyroscope/showcase | reset | probe | stats | text | art | leave`
(`text` lists each open window's text and anything still too dark, `art` the
art hidden in each open window, `leave` leaves the open windows as Blizzard
draws them; again to undo, or `/mrui leave <WindowName>`).

Tests: `lua5.1 tests/run.lua` (needs node for the camera check).
Glyph textures: `python3 -I tools/build_atlas.py <Matrix Rain Omni repo> .`

Licenses: MIT (LICENSE). Glyphs from Noto Sans Mono CJK JP under the SIL Open
Font License 1.1 (LICENSES/Noto-OFL.txt). The glyph coverage math follows
Rezmason/matrix, MIT (LICENSES/Rezmason-MIT.txt).
