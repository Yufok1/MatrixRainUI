# MatrixRainUI

Matrix Rain Omni's rain, in Lua, on black behind Blizzard's menus and windows
in WoW: Forever (Interface 16001). Its own addon; Goblin Eye is untouched.

## The rain

It follows Matrix Rain Omni (Yufok1/Matrix-Rain-HTML-Background, commit
9b00bc8) detail for detail: glyphs stamped where the head passes and never
moved, the same stepped or smooth fade, the same 3D lattice and depth sizes.
Size changes only by font size; nothing warps, ripples or stretches, and the
rain only ever runs on straight axes.

- **Flow:** Single, Counterflow or Crossflow, with the suite's detours and
  rank stagger, plus Reverse.
- **Characters:** katakana, matrix, binary, hex, symbols or your own.
- **Color:** one color, or a palette (default, neon, prism, pastel,
  hyperneon, aurora, bassstorm, crystal, vaporwave, inferno, zen) with the
  golden-ratio birth color and color drift.
- **Pattern:** classic, rainbow, pentad, chaos or harmonic.
- **Trails:** even or varied lengths, stepped or smooth fade.
- **Speed, density and font size.**
- **View:** 3D or flat, with a fixed camera. Switching glides between the two
  over four seconds the way the suite does: each new head is drawn at the
  depth of the moment, so the heads carry the parallax in and the trails
  behind them stay where they were drawn. Glyphs stay upright and
  pixel-sharp.
- **Share codes:** `/mrui export` gives a code, `/mrui import <code>` loads
  one, including the suite's own MR17 codes.

## It plays along

- **Movement steers it:** forward = toward you, back = away, strafe left =
  sweeps right, strafe right = sweeps left. Turning while you run keeps it
  coming toward you; turning on the spot sweeps it sideways. Standing still
  lets it fall.
- **Presses react:** a jump sends bright heads up, an action or hotkey
  flashes its own color and turns the hue a little, casting speeds the rain.
- **Auto when idle:** leave the game alone with a window open and Auto
  changes the look the way the suite's Auto does, with Cloud if you keep it
  on. Any input hands the rain back to you at once: the movement keys steer
  it straight away, numbers like font size glide back, and if Cloud was
  showing, each head turns into rain going your way from where it is.
  Autorun and running with both mouse buttons count as moving.

## The windows

- Each Blizzard window's decorative backdrop art is hidden and painted black;
  buttons, slots, icons, portraits, maps, models, text and tooltips stay as
  they are. Windows whose picture is the content (the flight master's map,
  maps, barber shop, cut scenes, anything screen-sized) are left completely
  alone. WINDOWS.md lists every window: what goes black, what stays, why.
- Other addons' windows are left alone. Bag addons (Bagnon, AdiBags,
  ArkInventory, Baganator, BetterBags) replace Blizzard's bags with their own
  window, so the bags get rain only with those turned off.
- Text stays readable on black: anything Blizzard draws in dark parchment
  ink (quest text, gossip options, books, mail, merchants, trainers) is
  redrawn light with its hue kept and a black shadow. Behind text the rain
  dims to 22% so the words stand clear.
- Windows that load during combat get their rain once combat ends.

## What did not come over

- Audio-driven features: WoW gives addons no sound to listen to.
- The suite's glow, contrast and the morph tween between looks; chaos's
  jitter and harmonic's wave, which would move glyphs off their straight
  lines.
- Weather: rain in the game world is not something an addon can draw over.

## Settings

Options > AddOns > MatrixRainUI has every setting, grouped, with Reset.
Or `/mrui`:

`on | off | auto on/off | cloud on/off | reactions on/off | palette <name> |
color <name or #hex> | pattern <name> | chars <set> | custom <text> |
flow single/counterflow/crossflow | direction follow/down/up/left/right/toward/away |
reverse | view 3d/flat |
speed/density/font/strength <number> | trails even/varied | fade stepped/smooth |
export | import <code> | reset`

Checks: `probe` and `stats` (cost; how far into the rain the open windows see), `budget <number>` (glyph copies all open windows share, 10000 by default; lower is lighter on the game), `text` (each open window's text and
anything still too dark), `art` (art hidden in each open window), `leave`
(leave the open windows as Blizzard draws them; again to undo, or
`/mrui leave <WindowName>`), `steer` (print each movement key as it lands).

## Building and testing

Tests: `lua5.1 tests/run.lua`.
Cost: `lua5.1 tools/cost.lua [3d|flat]`.
Glyph textures: `python3 -I tools/build_atlas.py <addon dir> <noto woff> <jetbrains woff>`
(the fontsource npm packages' 400 weight woff files).

## Licenses

MIT (LICENSE). Katakana glyphs from Noto Sans JP and Latin glyphs from
JetBrains Mono, both under the SIL Open Font License 1.1
(LICENSES/Noto-OFL.txt, LICENSES/JetBrainsMono-OFL.txt). The glyph coverage
math follows Rezmason/matrix, MIT (LICENSES/Rezmason-MIT.txt).
