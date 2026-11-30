-- Questman add-on "Landmass filter": filter the Quests tab by landmass (Morrowind / Solstheim / Skyrim / Cyrodiil / ...),
-- or by the landmass you are standing on right now ("Current landmass").
-- Where a quest belongs, best first:
--   1. your own list           landmassOverrides.lua   (quests / plugins / id prefixes)
--   2. Questman's own add-on   Morrowind, Tribunal, Tamriel Rebuilt -> Morrowind; Bloodmoon -> Solstheim; Project Cyrodiil; Skyrim
--   3. the mod behind the quest (needs the Mod Sources add-on) -> the landmass of that plugin's cells (world index of
--      Questman Core; without it those quests are "Unsorted")
-- Your position is turned into a landmass with the regions / place lists of the world index as well. Nothing is saved
-- in the save game by this add-on.
local core = require('openmw.core')
local questList = require('scripts.questman.questList')
local W = require('scripts.questman.worldData')

local l10n = core.l10n('QuestmanLandmass')

local M = {}

local UNSORTED, OTHER = '?', 'Other'

-- landscape names of the world index -> what the filter shows
local PROVINCE = {
    ['vvardenfell'] = 'Morrowind', ['tamriel rebuilt'] = 'Morrowind', ['morrowind'] = 'Morrowind',
    ['solstheim'] = 'Solstheim',
    ['skyrim'] = 'Skyrim',
    ['project cyrodiil'] = 'Cyrodiil', ['cyrodiil'] = 'Cyrodiil',
    ['hammerfell'] = 'Hammerfell', ['high rock'] = 'High Rock',
    ['padomaic isles'] = 'Padomaic Isles',
    ["stros m'kai"] = 'Hammerfell', ['chain isles'] = 'Hammerfell',   -- Abecean Sea islands of Hammerfell
    ['southern sea'] = 'Morrowind', ['markarth'] = 'Skyrim',
}
local okGeo, geo = pcall(require, 'scripts.questman.geo')
local function province(land)
    if not land or land == '' then return nil end
    -- Questman Suite 1.1: the place lists carry "Province|District" ("Skyrim|Solstheim", "Pocket realms|Clockwork City")
    local bar = land:find('|', 1, true)
    if bar then
        local p, d = land:sub(1, bar - 1), land:sub(bar + 1)
        if p == 'Skyrim' and d == 'Solstheim' then return 'Solstheim' end     -- a landmass of its own for this filter
        if okGeo and geo.isSelfRoot(p) then return nil end                   -- a realm beyond Nirn: keep the last landmass
        if p == '' or p == 'Unsorted' then return nil end
        return p
    end
    return PROVINCE[land:lower()] or OTHER
end

-- Questman's own add-on slugs
local ADDON_PROV = {
    morrowind = 'Morrowind', tribunal = 'Morrowind', tamriel_rebuilt = 'Morrowind',
    bloodmoon = 'Solstheim', project_cyrodiil = 'Cyrodiil', province_skyrim = 'Skyrim',
}
-- quest id prefixes that are certain
local PREFIX = { pc_ = 'Cyrodiil', pc_m1 = 'Cyrodiil', tr_ = 'Morrowind' }

local function tsv(s)
    local t = {}
    for line in (s or ''):gmatch('[^\r\n]+') do
        local k, v = line:match('^(.-)\t(.+)$')
        if k then t[k] = v end
    end
    return t
end

-- ------------------------------------------------------------------------------------------ data (loaded once per context)
local data, dataFor
local okSrc, questSources = pcall(require, 'scripts.questman.questSources')   -- Mod Sources add-on (optional)
local okPl, placeData = pcall(require, 'scripts.questman.placeData')
local function load()
    if data and dataFor == W.stamp() then return data end
    dataFor = W.stamp()
    data = { plugins = {}, regions = {}, ov = { quests = {}, plugins = {}, prefixes = {} } }
    local d = W.dataset('land')
    if type(d) == 'table' then data.plugins = tsv(d.plugins); data.regions = tsv(d.regions) end
    local ok
    ok, d = pcall(require, 'scripts.questman.landmassOverrides')
    if ok and type(d) == 'table' then
        for k, v in pairs(d.quests or {}) do data.ov.quests[tostring(k):lower()] = v end
        for k, v in pairs(d.plugins or {}) do data.ov.plugins[tostring(k):lower()] = v end
        for k, v in pairs(d.prefixes or {}) do data.ov.prefixes[tostring(k):lower()] = v end
    end
    return data
end

-- landmass of a named cell, from the place list of the world index
local function placeLand(key)
    if not okPl then return nil end
    local l = placeData.landOf(key)
    if l == '' then return nil end
    return l
end

local function plain(v) return v and v:lower() or nil end

-- the landmass a quest belongs to
local function classify(q)
    local D = load()
    local id = (q.id or ''):lower()
    local ov = D.ov.quests[id]
    if ov then return province(ov) or ov end
    local best
    -- longest matching id prefix of the override list, then the built-in ones
    for p, v in pairs(D.ov.prefixes) do
        if id:sub(1, #p) == p and (not best or #p > #best.p) then best = { p = p, v = v } end
    end
    if best then return province(best.v) or best.v end
    local a = q.addon
    if a and ADDON_PROV[a] then return ADDON_PROV[a] end
    if a and a:sub(1, 4) == 'src_' and okSrc and questSources.plugins then
        local list = questSources.plugins(a)            -- "A.esp, B.esp": the first one that has a landmass decides
        for plug in (list or ''):gmatch('[^,]+') do
            plug = plug:match('^%s*(.-)%s*$'):lower()
            local l = D.ov.plugins[plug] or D.plugins[plug]
            if l then return province(l) or l end
        end
    end
    for p, v in pairs(PREFIX) do
        if id:sub(1, #p) == p then return v end
    end
    return UNSORTED
end

-- the landmass of the cell the player stands in (nil = unknown)
local function landOfCell(cell)
    if not cell then return nil end
    local D = load()
    local land
    local ext = cell.isExterior
    if ext == nil then ext = not cell.hasWater and (cell.gridX ~= nil) end
    if ext then
        local rid = cell.region
        if rid and rid ~= '' then land = D.regions[rid:lower()] end
        if not land and cell.name and cell.name ~= '' then land = placeLand(cell.name:lower()) end
    else
        local name = cell.name
        if name and name ~= '' then
            local k = name:lower()
            land = placeLand(k)
            if not land then
                local city = k:match('^(.-),')
                if city then land = placeLand(city) end
            end
        end
    end
    return province(land)
end

-- ------------------------------------------------------------------------------------------ shared by both contexts
local hereFn = function() return nil end

local function registerListSide()
    questList.registerAxis('landmass', function(q) return q.landmass or UNSORTED end)
    questList.registerAxis('landhere', function(q)
        local h = hereFn()
        return (h and q.landmass == h) and 'here' or 'other'
    end)
end

local ORDER = { Morrowind = 1, Solstheim = 2, Skyrim = 3, Cyrodiil = 4, Hammerfell = 5, ['High Rock'] = 6, ['Padomaic Isles'] = 7, [OTHER] = 8 }

function M.provider(P)
    local self = require('openmw.self')
    local cur, last
    hereFn = function() return cur end
    registerListSide()

    local cache, cacheFor = {}, nil   -- questId -> { addon, land }
    P.onStamp(function(q)
        if cacheFor ~= W.stamp() then cacheFor = W.stamp(); cache = {} end
        local c = cache[q.id]
        if c and c.addon == q.addon then q.landmass = c.land; return end
        local l = classify(q)
        cache[q.id] = { addon = q.addon, land = l }
        q.landmass = l
    end)

    local timer = 0
    P.onUpdate(function(dt)
        timer = timer + dt
        if timer < 1 then return end
        timer = 0
        local cell = self.cell
        if cell == last then return end
        last = cell
        local l = landOfCell(cell)
        if l then cur = l end        -- unknown places keep the last known landmass
    end)

    P.onFilterOptions(function(c, opts)
        local counts = c.landmass or {}
        local keys = {}
        for k in pairs(counts) do if k ~= UNSORTED then keys[#keys + 1] = k end end
        table.sort(keys, function(a, b)
            local oa, ob = ORDER[a] or 99, ORDER[b] or 99
            if oa ~= ob then return oa < ob end
            return a < b
        end)
        if cur and (counts[cur] or 0) > 0 then
            table.insert(opts, #opts + 1, { axis = 'landhere', key = 'here', label = l10n('here', { land = cur }), count = counts[cur] })
        end
        for _, k in ipairs(keys) do opts[#opts + 1] = { axis = 'landmass', key = k, label = k, count = counts[k] } end
        if counts[UNSORTED] then
            opts[#opts + 1] = { axis = 'landmass', key = UNSORTED, label = l10n('unsorted'), count = counts[UNSORTED] }
        end
    end)

    P.addInterface {
        landHere = function() return cur end,
        landOfQuest = function(id) return cache[id] and cache[id].land end,
    }
end

function M.ui(U)
    local I = require('openmw.interfaces')
    hereFn = function()
        local f = I.QuestmanData and I.QuestmanData.landHere
        return f and f() or nil
    end
    registerListSide()
    U.setAxisLabel('landmass', function() return l10n('axis_landmass') end)
    U.setAxisLabel('landhere', function() return l10n('axis_here') end)
end

M._classify, M._landOfCell, M._province = classify, landOfCell, province   -- for tests
return M
