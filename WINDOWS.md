# What MatrixRainUI does to each window (0.3.5)

Rule: only decorative backdrop art goes black (parchment, stone, wood, the
frame's backdrop and the race or class art behind a model). Anything you read
or click stays exactly as Blizzard draws it: maps, icons, portraits, item and
spell slots, buttons, tabs, bars, sliders, edit boxes, scroll bars, models,
emblems, selection and highlight marks, talent branches and arrows. Dark
parchment text is redrawn light with its hue kept.

Large art always goes black, whatever it is called: anything covering a
quarter of the window or more, and anything in the backdrop layer bigger than
a small badge. That includes the race or class art behind the character
model (0.2.2 and 0.3.0 wrongly kept it).

Kept by name, while small (under a quarter of the window): textures and
frames whose names contain Icon, Portrait, Map, Preview, Swatch, Highlight,
Selected, Selection, Glow, Flash, Emblem, Spark, Fill, Arrow, Branch or Pin.
Kept at any size: frames with Map in their name. Kept by kind: buttons, item
buttons, check buttons, status bars, sliders, edit boxes, scroll bars,
cooldowns, color pickers, cinematic models, the minimap. Models draw
themselves and are never hidden; only the backdrop around them goes.

## Left completely alone (no rain, nothing touched)

| Window | Why |
| --- | --- |
| TaxiFrame (flight master map) | the map is the window |
| FlightMapFrame | the map is the window |
| WorldMapFrame, QuestMapFrame | map |
| BattlefieldMapFrame, BattlefieldMinimap | battleground and zone map |
| Minimap, MinimapCluster | map |
| BarberShopFrame, CharacterCustomizeFrame | built around your character in the world |
| CinematicFrame, MovieFrame | cut scenes |
| Any window found through UIPanelWindows whose name has Map, Barber, Customiz, Cinematic, Movie, Choice, Mission, Landing, Renown, Perks, Talking, Covenant, Garrison, Azerite or Scrapping | maps, mission tables, choice cards and full-screen scenes are pictures |
| Any Blizzard window that covers most of the screen | a scene, not a menu |
| Any window you name with `/mrui leave` | your call |

## Rain behind it

| Window | Goes black | Stays |
| --- | --- | --- |
| GameMenuFrame, SettingsPanel, Interface/Video/Audio options, KeyBindingFrame, MacroFrame, AddonList, HelpFrame, ChatConfigFrame, TimeManagerFrame, StaticPopup1-4 | dialog backdrop | every control, list row, icon (macro icons, popup item icon), text |
| CharacterFrame, InspectFrame | sheet backdrop, race art behind the model | the model, every gear slot, portrait, stats text, tabs, reputation and skill bars |
| DressUpFrame | race art behind the model | the model, buttons |
| TabardFrame | backdrop | the model, emblem and color pickers, buttons |
| PetStableFrame | backdrop | pet model, slots, portrait |
| SpellBookFrame, PlayerSpellsFrame, ProfessionsBookFrame | book pages | spell buttons and icons, tabs, rank text (lightened) |
| TalentFrame, PlayerTalentFrame, ClassTalentFrame | backdrop and the spec painting behind the tree | talent buttons, branches, arrows, rank counts |
| QuestLogFrame, QuestLogDetailFrame, QuestLogPopupDetailFrame | parchment | quest list rows, objectives and reward items, text (lightened), buttons |
| QuestFrame, GossipFrame | parchment | NPC portrait, ! and ? icons, options, reward items, text (lightened) |
| ItemTextFrame (books, plaques, letters) | page material | text (lightened), page buttons |
| PetitionFrame, GuildRegistrarFrame, ArenaRegistrarFrame | parchment | text (lightened), buttons |
| MerchantFrame | backdrop | item slots and icons, prices, tabs, buttons |
| BankFrame, GuildBankFrame | backdrop | every slot, tabs, money |
| MailFrame, OpenMailFrame | backdrop, letter parchment | mail rows, item attachments, text (lightened) |
| TradeFrame | backdrop | both sides' slots, money |
| AuctionFrame, AuctionHouseFrame | backdrop | item rows and icons, filters, search |
| ClassTrainerFrame, TradeSkillFrame, CraftFrame, ProfessionsFrame | backdrop | skill rows, icons, reagent slots, bars |
| FriendsFrame, WhoFrame, GuildFrame, CommunitiesFrame, RaidFrame | backdrop | every list row, class icons, tabs |
| LFGParentFrame, LFDParentFrame, PVEFrame, PVPFrame, PVPUIFrame, HonorFrame, BattlefieldFrame | backdrop | role and rank icons, list rows, bars, buttons |
| AchievementFrame | parchment | achievement rows and icons, progress bars, category list |
| CollectionsJournal | backdrop | mount, pet and toy models and icons, lists |
| EncounterJournal | backdrop, lore painting | instance buttons, boss models, ability icons, map |
| LootFrame, GroupLootHistoryFrame | backdrop | item rows and icons |
| CalendarFrame | month backdrop | day buttons, holiday art on the days, event icons |
| ContainerFrame1-13, ContainerFrameCombinedBags (Blizzard bags) | bag backdrop | every slot, the bag's own icon, money |

Bag addons (Bagnon, AdiBags, ArkInventory, Baganator, BetterBags) replace
Blizzard's bag windows with their own, so their bags get no rain.

In game: `/mrui art` lists the art hidden in each open window, `/mrui text`
lists any text still too dark, `/mrui leave` leaves the open windows as
Blizzard draws them (again to undo).

## Fixed in 0.3.5

- Quest titles in a quest giver's list (the rows with the ! and ? marks)
  were invisible. Blizzard writes their black ink inside the text itself
  ("|cff000000Title|r"), so the font's color, which MatrixRainUI already
  lightened, didn't matter. Dark color codes inside any text in a
  blackened window are now swapped for the same light ink, also when the
  list is filled again, and put back when the rain is turned off.

## Changed in 0.3.4

- The turning camera views (Corkscrew, Gyroscope, Showcase) are gone; the
  camera is always Fixed. `/mrui camera` now only says so.
- Cloud lets go from where it is. When you move (or Auto ends), each head
  turns from its swirl into rain going your way over about a third of a
  second, starting where it is. Nothing jumps back to where it was before
  the Cloud began.
- Flat and 3D glide into each other over four seconds with the suite's
  ease, from wherever the view is (turning back halfway starts from the
  halfway point). Drawn trails stay put; new heads carry the depth in. The
  glyph budget is set for the deeper end when the glide starts, so going
  into 3D never costs more than the budget.
- Auto hands everything back the moment you press a movement key: your own
  direction, flow and the rest at once with crisp turns (Auto's slow,
  staggered turns stayed on after it ended), and the rain's pace follows
  your run straight away instead of after two seconds. Autorun and running
  with both mouse buttons now count as moving, so Auto no longer starts
  while you run that way.

## Fixed in 0.3.3

- Lag with several windows open. Each window drew its own full view of the
  rain, so two or three windows cost two or three times as much (about
  35,000 glyphs for three). All open windows now share one budget of
  glyph copies (10,000; `/mrui budget <number>` changes it). When more
  windows are open the eye sees less far into the rain: the farthest,
  smallest and dimmest layers go first, fading out nearer instead of at
  the far edge. One window of ordinary size still sees almost the whole
  depth.
- Windows also share one pool of textures, so opening and closing many
  windows no longer keeps making new ones, and windows are looked over
  one at a time instead of all in the same frame.
- Copies too faint to show (rounded to no brightness) are no longer drawn.
- Any error while a window opens or closes, or in an event, now stops the
  rain once with a line in chat, the same as an error while it draws.
- The lowest brightness is 20%.

## Fixed in 0.3.2

- The Forever client hides some values from addons (secret values), your
  run speed among them. 0.3.1 compared the speed and stopped the rain; 0.3.0
  failed on it every frame. Every value the rain reads from the game (speed,
  facing, window and text sizes, text colors, text, alpha, event arguments)
  is now checked first. A hidden value is skipped: without speed the
  movement keys steer the rain, without facing mouse turns are left out, and
  text or art whose details are hidden is left as Blizzard draws it.

## Fixed in 0.3.1

- The art behind your character on the character sheet (and behind any
  model) goes black again, and so does any large art that only kept its
  place because of a word in its name.
- Moving while Cloud was letting go could make the rain fail every frame and
  hang the game. Streams that switch on at that moment now start as plain
  rain. If the rain ever hits an error again, it stops once, says so in chat,
  and leaves the game alone; /reload starts it again.

## New in 0.3.0

The window list and what goes black are the same as 0.2.2. 0.3.0 adds two
surfaces of its own, both inside windows above:

- **MatrixRainUI's options page** sits in Blizzard's Settings window, which
  gets rain behind it like any dialog. Every checkbox, slider, dropdown and
  label on the page is a control and stays as it is.
- **The share-code box** (`/mrui export`, `/mrui import`, or the Share
  buttons) is a Blizzard StaticPopup: its backdrop goes black, the text box
  and buttons stay, and the code is white text, so it reads on black.

Nothing in 0.3.0 hides more art than 0.2.2. The new reactions only listen
(hooks that run after Blizzard's own movement, jump and action calls, a
spell-cast event, and a key listener that passes every key on), so no
window, button or key binding changes.
