Questman Suite - add-ons for Questman (OpenMW)
==============================================

One download, pick what you want in the installer. Everything plugs into Questman's window (press X).
Needs: OpenMW 0.50 or newer, and Questman 1.6 (Nexus mod 59493) installed as its own mod.


WHAT YOU CAN PICK
-----------------
  Core (always)        The hooks the add-ons plug into, and the WORLD INDEX (see below). Changes nothing visible by itself.
  Mod Sources          Quests of mods get their own entry instead of piling up in "Other": a row per mod in the Progress
                       tab, a filter entry, and a category guess (guild / house questline, Daedric, Vampire, Bounty ...).
  Postponed            Pause a quest (Shift+click or the pause button): it sinks to the bottom, Filter > Status lists them.
  Location             Filter and sort quests by where they send you; type your own place for quests nobody can place.
                       Knows every settlement of your load order (from the world index), not only the vanilla towns.
  Progress Green       Finished rows of the Progress tab turn green.
  Landmass Filter      Filter quests by landmass (Morrowind / Solstheim / Skyrim / Cyrodiil / ...) or "where I am now".
  Notes                Your own notes tab, pinned notes and quests on the HUD, recent contacts, trainer skills.
  NPCs                 Every NPC of your load order: met / heard of / hostile, what they offer, where they live.
  Places               Every interior and named place: visited or not, as a tree
                       Tamriel > Province > District / Hold / Kingdom > Region > Place > Building (see THE PLACE TREE).
  Treasures            Unique and legendary items, spoiler-free (hint buttons), found automatically when you pick them up.
  Library              Every book and letter, a reading tracker based on BookWorm (use it instead of BookWorm), read any
                       book you have read again. GPLv3, see below.
  (BookWorm Bridge)    SEPARATE optional download, needs BookWorm: takes your BookWorm reading progress over into the
                       Library once. The Library itself does not need BookWorm.


THE WORLD INDEX (new - no more tools to run)
--------------------------------------------
NPCs, Places, Treasures, the Library's "where to find it", the Landmass filter, Mod Sources and Location need to know
what is in your plugins. Older versions needed an external program (QuestWorld.exe / QuestSources / Python) with paths
to your mod folders. Now Questman reads your plugins INSIDE THE GAME:

  * A few seconds after you load a save, Questman checks your load order. If it is new or changed, it reads every
    plugin once, in the background (a few milliseconds per frame while you play, faster while a menu is open).
    A message tells you when it starts and when it is done. On a big modlist this takes about a minute of play.
  * The result is kept outside your saves (OpenMW's player storage), so it is built once per load order, not per save.
    Add, remove or update a plugin and it is rebuilt by itself.
  * It reads exactly the files the game loads (openmw.vfs) - nothing is downloaded, written into your mod folders or
    sent anywhere. Your saves stay as small as before: the index never touches game objects.
  * The NPCs / Places / Treasures tabs show its state when nothing is selected, with "Rebuild index" and
    "Index report to log" (landscapes found, mods found, a check of a few NPCs).

Factions and categories (Core, no add-on needed): the index also reads every FACTION record of your load order and, for
every quest of Tamriel Rebuilt, Project Cyrodiil, Skyrim and any other mod, works out which faction it belongs to - from
the quest name ("Ratcatchers Guild: Catch a Rat"), the faction commands in the scripts that start it (PCJoinFaction,
PCRaiseRank ...; a reputation reward like ModPCFacRep counts less - many side quests pay one) and the player-faction
filter of its dialogue. Checked against the quest lists of the UESP wiki: Tamriel Rebuilt 1012 of 1014, Project
Cyrodiil 161 of 162, Skyrim: Home of the Nords 97 of 99 quests land in the same faction / category as there.
So the Progress tab and the filter show
  * province guilds as what they are: Cyrodiil Fighters Guild, Skyrim Thieves Guild, Hammerfell Mages Guild ... (the
    names come from Tamriel_Data), each with its own count and its own "highest rank reached" check - and the vanilla
    ones as Morrowind Fighters Guild, Morrowind Mages Guild ...;
  * mod factions with their own row: Ratcatchers Guild, Astrologians Guild, Kingdom of Anvil side jobs, Bear Clan ...
  * a category for quests the id rules left as miscellaneous: guild / house questline, Bounty, Daedric, Vampire,
    Werewolf, Escort, Delivery, Treasure Hunts, Companion, Pilgrimages (from name, journal text and scripts);
  * categories split by province when two or more provinces have quests in them: Morrowind / Cyrodiil / Skyrim
    Bounty Quests, Cyrodiil Guild Faction Quests, Skyrim Miscellaneous Quests ...
It never overrides a faction that Questman's own rules give a quest, unless it is the same faction's province version.

Developer test cells (ToddTest, T_Test_PC, DAT_Test ...) are not places: what exists only there is left out, or shown as
"Script / quest". NPCs who wait in a holding cell until a script brings them in (many quest NPCs) are shown where the
script moves them, with a note in their details.

THE PLACE TREE (Places, NPCs, Treasures, Library "by place")
------------------------------------------------------------
Everything is filed the way the world is divided in the Third Era, as Project Tamriel and Tamriel Rebuilt draw it:

  Tamriel > Province > District / Hold / Kingdom / polity > Region > Place > Building > Room

  Morrowind    Vvardenfell District, Mournhold District, Telvannis District, Narsis District, Velothis District,
               Deshaan District, Old Ebonheart (the Imperial zone around the Ebon Tower); seas (Sea of Ghosts, Padomaic
               Ocean) hang directly under the province. Mournhold, Old Mournhold, Norenen-dur and Bamz-Amschend are in
               Mournhold District.
  Skyrim       the nine holds of the Third Era (Eastmarch Hold, Haafinheim, The Reach, Winter's Hold ...) and Solstheim,
               which belongs to Skyrim until the Fourth Era.
  Cyrodiil     the Colovian kingdoms of the Strident Coast: Kingdom of Anvil, Kingdom of Sutch, Kingdom of Kvatch;
               the Abecean Sea under the province.
  Hammerfell   Crownlands (Stros M'Kai), Republic of Rihad, Chain Isles, Kingdom of Dragonstar (the west half of the
               city), Ra-Habi Company Charter (Heldorn).
  High Rock    Jehanna, Marivon, Haafinheim (its border fort), Teorain, Cafni Reachmen, Bjoulsae River Tribes, Orc Nomads,
               the Imperial forts - ruins and wizard towers no realm claims hang directly under their region.

What is not on Tamriel gets its own branch, researched from the mods themselves:
  Nirn beyond Tamriel   the Padomaic Isles (Cathnoquey Territory / Temaris Isle) and the open Padomaic Ocean
  Mundus beyond Nirn    the Dwemer station Arkngdamz-Drunulal in orbit, the starship Galerion and Ophidira
  Oblivion              the Deadlands, Magas Volar, Khalaan and Vorthas Uldun, the Twilight and Infernal Realms
  Pocket realms         the Clockwork City, Indoril Mansion, Fyr's Pocket Plane, Deep Waters, Vertikalitat ...
  Dreams and visions    Dagoth Ur's dreams, The Garden of Dreams, Dark Spring, Dreamscape, Venom ...
Rooms no door leads to and no script or dialogue sends you to (cut or unfinished content) are kept apart in "Hidden and
unused places"; empty name-holder cells, developer and holding cells are no places at all.

The district of a place comes from the settlement lists of the Project Tamriel wiki, then its region; where a region
lies in two districts (Brennan Bluffs, Dasek Marsh, Kilkreath Mountains ...), the nearest settlement whose district is
known decides. The tables are in scripts/questman/geo.lua. To add or correct something, copy
scripts/questman/userGeo.example.lua to userGeo.lua in the same folder: your entries win, survive updates, and the index
rebuilds itself when you change them.

Tuning (optional): copy  scripts/questman/world/userConfig.example.lua  to  userConfig.lua  in the same folder and edit
it: which landscape a landmass mod belongs to, region names, nicer mod names, items that must (not) count as unique,
quest categories, or  enabled = false  to switch the index off. Your file survives updates; changes are noticed on load.


INSTALL
-------
Mod Organizer 2 / Vortex: install the archive and tick what you want in the installer. Put the suite BELOW Questman 1.6
(it must win over Questman's files). If you use the Library, also tick QuestmanLibrary.omwscripts (in MO2's plugin list
it shows as QuestmanLibrary.omwscripts.esp).

By hand: copy the contents of "00 Core" and of every component folder you want into one folder, add it as a data folder
after Questman's, and enable QuestmanLibrary.omwscripts in the launcher if you copied the Library.


COMING FROM THE SEPARATE ADD-ONS
--------------------------------
  * Disable / remove: QuestmanCore, QuestmanNotes, QuestmanPostponed, QuestmanLocation, QuestmanProgressGreen,
    QuestmanLandmass, QuestmanNPCs, QuestmanPlaces, QuestmanTreasures, QuestmanLibrary, Questman Mod Sources, and the
    QuestmanWorldData tool. Old QuestmanExtras / Checklist / Notes mods as well.
  * Your progress is kept: every add-on uses the same save keys as before, and NPC / place / item ids are the same.
  * The old generated data files (questNpcData.lua, questPlaceData.lua, ...) are no longer needed. If they are still
    somewhere in your data folders they are used until the in-game index is ready, then ignored.
  * Mod names now come from the plugin file names (plus a built-in list of nicer names), because the game does not know
    your MO2 folder names. A saved "filter by mod" may need to be picked again once.


IF QUESTMAN UPDATES
-------------------
Core contains Questman 1.6's ui.lua, questProvider.lua, questList.lua and questMetadata.lua with small additions (the
hooks). A newer Questman needs a matching Core - until then keep Questman 1.6.


TROUBLESHOOTING
---------------
  * Something broke after installing: untick components one at a time; every add-on is wrapped so it cannot take the
    window down, and the error is printed to openmw.log with "[questman]".
  * A tab says "No ... list yet": wait a minute after loading, or press "Rebuild index" on the NPCs tab.
  * Somebody / something is missing: "Index report to log", then look at openmw.log. Plugins the index could not read
    are listed at the top.
  * Non-English games: names come from the game's own records; only place names inside the plugins are read as
    Windows-1252.

Save keys used: postponed, userLoc, notesData, npcMet, npcFlag, npcSeen, npc*, placeVisited, placeGone, place*,
treasureFound, treasureHints, treasure*, libGroup, libHide, libTopics, libHints (+ the Library tracker's booksRead /
notesRead). Removing a component never touches the others.

LICENSES AND CREDITS
--------------------
  * Questman by its author (Nexus 59493). Core contains modified copies of four Questman scripts.
  * Library and BookWorm Bridge: based on BookWorm for OpenMW by zerac (Nexus 58212) and, like BookWorm, licensed under
    the GNU GPL v3 - see docs/LICENSE (GPLv3).txt and docs/Questman Library - credits and license.txt. The Bridge is
    BookWorm 1.0.2's player.lua with two small additions.
  * Notes: keeping the notes inside the save game was inspired by TodoNotes (Nexus 60610); no code of it is included.
