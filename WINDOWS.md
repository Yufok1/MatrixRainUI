# What MatrixRainUI does to each window (0.3.0)

Rule: only decorative backdrop art goes black (parchment, stone, wood, the
frame's backdrop and the race or class art behind a model). Anything you read
or click stays exactly as Blizzard draws it: maps, icons, portraits, item and
spell slots, buttons, tabs, bars, sliders, edit boxes, scroll bars, models,
emblems, selection and highlight marks, talent branches and arrows. Dark
parchment text is redrawn light with its hue kept.

Kept by name anywhere: textures and frames whose names contain Icon, Portrait,
Map, Preview, Swatch, Highlight, Selected, Selection, Glow, Flash, Emblem,
Spark, Fill, Arrow, Branch or Pin. Kept by kind: buttons, item buttons,
check buttons, status bars, sliders, edit boxes, scroll bars, cooldowns,
color pickers, model scenes, cinematic models, the minimap.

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
