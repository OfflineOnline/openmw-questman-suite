-- Part of the Questman Library (Questman Suite). Based on BookWorm for OpenMW by zerac
-- (https://www.nexusmods.com/morrowind/mods/58212). Licensed under the GNU GPL v3 -- see docs/LICENSE (GPLv3).txt.
-- Questman Library (MENU): the settings page (Options > Scripts > Questman Library). Keys are typed as letters, like
-- BookWorm's. Read by the tracker (libraryPlayer.lua) from the same storage sections.
local I = require('openmw.interfaces')

I.Settings.registerPage {
    key = 'QuestmanLibrary',
    l10n = 'QuestmanLibrary',
    name = 'set_page',
    description = 'set_page_desc',
}

I.Settings.registerGroup {
    key = 'Settings/QuestmanLibrary/Keys',
    page = 'QuestmanLibrary',
    l10n = 'QuestmanLibrary',
    name = 'set_keys',
    permanentStorage = true,
    order = 1,
    settings = {
        { key = 'booksKey', renderer = 'textLine', name = 'set_books_key', description = 'set_books_key_desc', default = 'k' },
        { key = 'lettersKey', renderer = 'textLine', name = 'set_letters_key', description = 'set_letters_key_desc', default = 'l' },
        { key = 'unreadKey', renderer = 'textLine', name = 'set_unread_key', description = 'set_unread_key_desc', default = 'p' },
        { key = 'unreadMax', renderer = 'number', name = 'set_unread_max', description = 'set_unread_max_desc', default = 10,
          argument = { min = 1, max = 30, integer = true } },
    },
}

I.Settings.registerGroup {
    key = 'Settings/QuestmanLibrary/Notify',
    page = 'QuestmanLibrary',
    l10n = 'QuestmanLibrary',
    name = 'set_notify',
    permanentStorage = true,
    order = 2,
    settings = {
        { key = 'discover', renderer = 'checkbox', name = 'set_discover', description = 'set_discover_desc', default = true },
        { key = 'onRead', renderer = 'checkbox', name = 'set_on_read', description = 'set_on_read_desc', default = true },
        { key = 'throttle', renderer = 'checkbox', name = 'set_throttle', description = 'set_throttle_desc', default = true },
        { key = 'sounds', renderer = 'checkbox', name = 'set_sounds', description = 'set_sounds_desc', default = true },
        { key = 'skillBooks', renderer = 'checkbox', name = 'set_skill_books', description = 'set_skill_books_desc', default = true },
        { key = 'skillNames', renderer = 'checkbox', name = 'set_skill_names', description = 'set_skill_names_desc', default = true },
        { key = 'skillSound', renderer = 'checkbox', name = 'set_skill_sound', description = 'set_skill_sound_desc', default = true },
        { key = 'returnAfter', renderer = 'checkbox', name = 'set_return', description = 'set_return_desc', default = true },
    },
}
