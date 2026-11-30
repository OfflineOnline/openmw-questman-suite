BookWorm - Questman Bridge  (optional add-on for the Questman Suite Library - REQUIRES BookWorm)
==========================
You do NOT need this to use the Library. It is only for players who already used BookWorm and want to keep their
reading progress.
For: BookWorm 1.0.2 by zerac (https://www.nexusmods.com/morrowind/mods/58212) + the Questman Library add-on.
Needed ONCE: to move your BookWorm reading progress into the Questman Library. Afterwards remove it together with BookWorm.

HOW TO USE
  1. Install this as its own mod and put it directly BELOW BookWorm in MO2's left pane (so this file wins). No plugin.
  2. Load your save: the Library takes your progress over (a message tells you how many books and letters).
  3. Save, then untick BookWorm and this bridge.

WHAT IT IS
  BookWorm's scripts\BookWorm\player.lua (version 1.0.2) with two small additions, nothing else changed:
    1. BookWorm's interface (I.BookWorm) also hands out its reading lists (and markRead / unmarkRead), so the Library
       can copy them - that is the take-over.
    2. BookWorm's keys (K, L, P ...) do nothing while the Questman window is open, so typing in a Questman search box
       can no longer open the BookWorm library on top of it.
  The file keeps BookWorm's script path, so your saved progress loads exactly as before.

BOOKWORM UPDATES
  This file is BookWorm 1.0.2's player.lua. With a newer BookWorm, use the bridge only for the one take-over load.

LICENSE
  BookWorm is GPLv3 (c) zerac; this modified file is GPLv3 as well - see LICENSE (copied from BookWorm).
