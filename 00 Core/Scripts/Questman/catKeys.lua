-- Questman Suite: category keys and their display names, shared by the quest list, the Progress tab, the filter
-- and Notes.
--   * Questman's own categories keep their keys and texts (l10n context "Questman": cat_main_quest ...).
--   * The suite adds categories found by the world index (Werewolf, Escort, Delivery, ...; texts in "QuestmanCore").
--   * When the quests of one category come from two or more provinces of your load order, the key carries the
--     province: "bounty@cyr" -> "Cyrodiil Bounty Quests", "main_quest@mw" -> "Morrowind Main Quest".
local core = require('openmw.core')

local M = {}

local Lq = core.l10n('Questman')
local Lc = core.l10n('QuestmanCore')

-- category (English string, as questMetadata / the index give it) -> key. Questman's own first.
M.KEY = {
    ['Main Quest'] = 'main_quest',              ['Great House Quests'] = 'great_house',
    ['Guild Faction Quests'] = 'guild_faction', ['Vampire Quests'] = 'vampire',
    ['Daedric Quests'] = 'daedric',             ['Miscellaneous Quests'] = 'misc',
    ['Bounty'] = 'bounty',                      ['Narsis Arena'] = 'narsis_arena',
    ['Abecette Fight Pit'] = 'abecette_fight_pit',
    -- Questman Suite (world index)
    ['Werewolf Quests'] = 'werewolf',           ['Companion Quests'] = 'companion',
    ['Escort Quests'] = 'escort',               ['Delivery Quests'] = 'delivery',
    ['Treasure Hunts'] = 'treasure',            ['Pilgrimages'] = 'pilgrimage',
}
local OWN = { werewolf = true, companion = true, escort = true, delivery = true, treasure = true, pilgrimage = true }

-- province order for the rows: Morrowind first, then the Project Tamriel provinces
M.PROV_ORDER = { mw = 1, sol = 2, cyr = 3, sky = 4, ham = 5, hr = 6, pi = 7, els = 8, val = 9, bm = 10, sum = 11 }

function M.base(key) return key and (key:match('^[^@]+')) or key end
function M.prov(key) return key and key:match('@(.+)$') or nil end

local function baseLabel(base)
    if OWN[base] then return Lc('cat_' .. base) end
    return Lq('cat_' .. base)
end

function M.label(key)
    if not key then return '' end
    local base, prov = M.base(key), M.prov(key)
    local s = baseLabel(base)
    if prov then s = Lc('prov_' .. prov) .. ' ' .. s end
    return s
end

-- rank helper: same base rank for all provinces of a category, then the province order
function M.provRank(key)
    local p = M.prov(key)
    return p and (M.PROV_ORDER[p] or 50) or 0
end

return M
