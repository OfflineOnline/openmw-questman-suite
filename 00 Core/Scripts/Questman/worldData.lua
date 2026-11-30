-- Questman: read access to the world index (NPCs, places, unique items, books, landmass, quest sources).
-- The index is built in the game by world/index.lua and kept in the player storage (shared by all saves, rebuilt when the
-- load order changes). Every add-on reads it through this module:
--   W.dataset(kind)   kind = 'npcs' | 'places' | 'items' | 'books' | 'land' | 'sources' | 'factions'
--                     -> a table shaped like the old generated files ({ mods = {...}, npcs = "tsv" } ...), or nil
--   W.stamp()         changes every time a new index is written (cache key)
--   W.status()        { state = 'ready' | 'scanning' | 'none' | 'off', fraction, phase, stats, report }
-- If the in-game index does not exist yet, data files of the old offline tools (questNpcData.lua ...) are used when present.
local storage = require('openmw.storage')

local M = {}
M.SECTION = 'QuestmanWorldIndex'
local sec = storage.playerSection(M.SECTION)

local LEGACY = { npcs = 'questNpcData', places = 'questPlaceData', items = 'questTreasureData', books = 'questBookData',
                 land = 'questLandData', sources = 'questSourcesData', factions = 'questFactionData' }

local function copy(key)
    local ok, v = pcall(sec.getCopy, sec, key)
    if ok then return v end
    return nil
end

function M.stamp() return sec:get('stamp') or 0 end

function M.ready() return sec:get('stamp') ~= nil and sec:get('sig') ~= nil end

local legacyCache = {}
local function legacy(kind)
    if legacyCache[kind] == nil then
        local ok, d = pcall(require, 'scripts.questman.' .. LEGACY[kind])
        legacyCache[kind] = (ok and type(d) == 'table') and d or false
    end
    return legacyCache[kind] or nil
end

function M.dataset(kind)
    if not LEGACY[kind] then return nil end
    if M.ready() then
        if kind == 'land' then return { mods = copy('mods') or {}, plugins = sec:get('landPlugins') or '', regions = sec:get('landRegions') or '' } end
        if kind == 'sources' then return { sources = copy('sources') or {}, categories = sec:get('categories') or '' } end
        if kind == 'factions' then return { quests = sec:get('questInfo') or '', factions = sec:get('factions') or '' } end
        local s = sec:get(kind)
        if type(s) == 'string' then return { mods = copy('mods') or {}, [kind] = s } end
    end
    return legacy(kind)
end

-- true while the index is being built (or about to be)
function M.status()
    local p = copy('progress')
    local st = { stats = copy('stats'), report = sec:get('report') }
    if p and p.running then
        st.state, st.fraction, st.phase = 'scanning', p.f or 0, p.phase
    elseif M.ready() then
        st.state = 'ready'
    elseif p and p.off then
        st.state = 'off'
    else
        st.state = 'none'
    end
    st.legacy = not M.ready() and legacy('npcs') ~= nil
    return st
end

M.storageSection = sec
return M
