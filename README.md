# Questman Suite

Add-ons for [Questman 1.6](https://www.nexusmods.com/morrowind/mods/59493) on OpenMW 0.50 or newer.
One download, and the installer lets you pick what you want. Everything plugs into Questman's window (press X).

Built on the [NEMAS](https://github.com/Sting-DR/Nerevar-Moon-and-Star) modlist. All data is read from your own load order inside the game, so it should work with any other modlist too.

## What you can pick

- **Core** (always): the hooks the add-ons plug into, and the world index (see below). It changes nothing visible by itself.
- **Mod Sources**: quests from mods get their own entry instead of piling up in "Other". You get a row per mod in the Progress tab, a filter entry and a category guess.
- **Postponed**: pause a quest with Shift+click and it sinks to the bottom.
- **Location**: filter and sort quests by where they send you. It knows every settlement in your load order.
- **Progress Green**: finished rows in the Progress tab turn green.
- **Landmass Filter**: filter quests by landmass (Morrowind, Solstheim, Skyrim, Cyrodiil ...) or by where you are now.
- **Notes**: your own notes tab, with pinned notes and quests on the HUD, recent contacts and trainer skills.
- **NPCs**: every NPC in your load order, whether you have met them, heard of them or found them hostile, what they offer and where they live.
- **Places**: every interior and named place, visited or not, as a tree: Tamriel > Province > District / Hold / Kingdom > Region > Place > Building.
- **Treasures**: unique and legendary items, kept spoiler-free with hint buttons. An item counts as found automatically when you pick it up.
- **Library**: every book and letter. A reading tracker based on BookWorm (use it instead of BookWorm). You can read again any book you have already read.
- **BookWorm Bridge** (`optional/`, separate download): moves your BookWorm reading progress into the Library once. Only for players who used BookWorm before.

## The world index

You no longer need to run any tools. A few seconds after you load a save, Questman checks your load order. If it is new or has changed, Questman reads every plugin once in the background, which takes about a minute of play on a big modlist.

The result is stored in OpenMW's player storage, outside your saves. It is rebuilt by itself whenever you add, remove or update a plugin. Nothing is downloaded, and nothing is written into your mod folders.

## Install

1. Download the archive from [Releases](../../releases).
2. Install it with Mod Organizer 2 or Vortex, then tick the components you want in the installer.
3. Put the suite **below Questman 1.6**, because it must win over Questman's files.
4. If you use the Library, also enable `QuestmanLibrary.omwscripts`. In MO2's plugin list it shows as `QuestmanLibrary.omwscripts.esp`.

To install by hand instead, copy the contents of `00 Core` and of every component folder you want into one folder. Add that folder as a data folder after Questman's.

The full readme (coming from the old separate add-ons, troubleshooting, save keys) and the changelog are in [`00 Core/docs`](00%20Core/docs).

## Repository layout

The repository has the same layout as the release archive. A release is just these folders zipped.

- `fomod/`: the installer.
- `00 Core` to `13 Library`: one folder per component, exactly as the installer copies it.
- `optional/BookWorm Bridge`: the separate optional download.

## Wrong place in the tree?

If a place lands in the wrong province or district, you can fix it yourself. Copy `00 Core/Scripts/Questman/userGeo.example.lua` to `userGeo.lua` and add an entry. Updates never overwrite that file.

Please also open an issue with the cell name and the mod it comes from, so the built-in map gets fixed for everyone.

## Credits and licenses

- **Questman** is by fixer_m ([Nexus 59493](https://www.nexusmods.com/morrowind/mods/59493)). Core contains modified copies of four Questman 1.6 scripts (`ui.lua`, `questProvider.lua`, `questList.lua`, `questMetadata.lua`) with small additions for the extension hooks. These files remain fixer_m's work and are not covered by this repository's license.
- **Library** and **BookWorm Bridge** are based on [BookWorm for OpenMW](https://www.nexusmods.com/morrowind/mods/58212) by zerac and, like BookWorm, are licensed under the GNU GPL v3. See `13 Library/docs`.
- **Notes**: keeping notes inside the save game was inspired by [TodoNotes](https://www.nexusmods.com/morrowind/mods/60610). It contains no TodoNotes code.
- Place data follows Project Tamriel, Tamriel Rebuilt and the UESP wiki.
- Everything else is under the MIT license, see [LICENSE](LICENSE).

## AI transparency

Made with the help of Claude (Anthropic).
