-- Questman Suite: the faction analysis of the world index (world/scan.lua, "FACTION ANALYSIS").
-- The index reads the REAL faction records of the load order and, per quest, the faction its scripts / dialogue / name
-- point at. This module hands that to questMetadata:
--   M.quest(lid)        -> { factionId, label, house, qualified, score, ev } | { category } | nil
--   M.twin(fid, lid)    -> the province twin of a vanilla faction for that quest ("fighters guild" in a pc_ quest ->
--                          T_Cyr_FightersGuild), as the same table shape, or nil
--   M.faction(fid)      -> { factionId, label, house, qualified, prov } or nil
-- Pure data: no engine calls besides the world index storage, reloaded whenever the index stamp changes.
local W = require('scripts.questman.worldData')

local M = {}

local quests, facs, twins, provs, loadedFor = {}, {}, {}, {}, nil

local QPROV = { { 'pc_', 'cyr' }, { 'sky_', 'sky' }, { 'tr_', 'mw' }, { 'ham_', 'ham' }, { 'hf_', 'ham' }, { 'hr_', 'hr' },
                { 'pi_', 'pi' } }

local function load()
    local st = W.stamp()
    if loadedFor == st then return end
    loadedFor = st
    quests, facs, twins, provs = {}, {}, {}, {}
    local ok, data = pcall(W.dataset, 'factions')
    if not ok or type(data) ~= 'table' then return end
    for line in (data.factions or ''):gmatch('[^\r\n]+') do
        local a, b, c, d, e = line:match('^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t?([^\t]*)$')
        if a and b == '=' then                                  -- vanilla id <TAB> = <TAB> province <TAB> twin id
            twins[a] = twins[a] or {}
            twins[a][c] = d
        elseif a then                                           -- id <TAB> label <TAB> house <TAB> province <TAB> qualified
            facs[a] = { factionId = a, label = b, house = c == '1', prov = d ~= '' and d or nil, qualified = e == '1' }
        end
    end
    for line in (data.quests or ''):gmatch('[^\r\n]+') do
        local id, kind, value, score, ev = line:match('^([^\t]+)\t(%a)\t([^\t]+)\t?([^\t]*)\t?([^\t]*)$')
        if id and kind == 'f' then quests[id] = { fid = value, score = tonumber(score) or 0, ev = ev or '' }
        elseif id and kind == 'c' then quests[id] = { category = value }
        elseif id and kind == 'p' then provs[id] = value end
    end
end

local function shape(fid, extra)
    local f = facs[fid]
    if not f then return nil end
    local r = { factionId = f.factionId, label = f.label, house = f.house, qualified = f.qualified, prov = f.prov }
    if extra then for k, v in pairs(extra) do r[k] = v end end
    return r
end

function M.faction(fid) load(); return fid and shape(fid:lower()) end

function M.quest(lid)
    load()
    local q = quests[lid]
    if not q then return nil end
    if q.category then return { category = q.category } end
    return shape(q.fid, { score = q.score, ev = q.ev })
end

function M.twin(fid, lid)
    load()
    if not fid or not lid then return nil end
    local t = twins[fid:lower()]
    if not t then return nil end
    for _, p in ipairs(QPROV) do
        if lid:sub(1, #p[1]) == p[1] then return t[p[2]] and shape(t[p[2]]) or nil end
    end
    return nil
end

-- The province a quest belongs to (category rows "Cyrodiil Bounty Quests"): the add-on, then the id prefix, then
-- the landscape of the mod's plugin (from the index); Morrowind when nothing else tells.
local ADDON_PROV = { morrowind = 'mw', tribunal = 'mw', bloodmoon = 'sol', tamriel_rebuilt = 'mw', project_cyrodiil = 'cyr',
                     province_skyrim = 'sky' }
function M.province(lid, addon)
    load()
    if addon and ADDON_PROV[addon] then return ADDON_PROV[addon] end
    if lid then
        for _, p in ipairs(QPROV) do if lid:sub(1, #p[1]) == p[1] then return p[2] end end
        if provs[lid] then return provs[lid] end
    end
    return 'mw'
end

-- Vanilla factions that have a province twin in the load order ("Fighters Guild" next to "Cyrodiil Fighters
-- Guild") read "Morrowind Fighters Guild": returns the province code 'mw' or nil.
function M.vanillaPrefix(fid)
    load()
    if fid and twins[fid:lower()] then return 'mw' end
    return nil
end

-- "Great House Hlaalu" / "Cyrodiil Fighters Guild" / "The Order" -> a word key without province / article, so the
-- logical faction names of the id rules ("House Hlaalu", "Fighters Guild") can be compared with real faction names
local QUAL = { 'cyrodiil ', 'skyrim ', 'hammerfell ', 'high rock ', 'morrowind ', 'elsweyr ', 'valenwood ', 'black marsh ',
               'summerset ', 'padomaic isles ' }
function M.baseKey(name)
    local l = (name or ''):lower():gsub("['\226\128\153]", ''):gsub('^%s+', ''):gsub('^the ', ''):gsub('^great house ', 'house ')
    for _, q in ipairs(QUAL) do if l:sub(1, #q) == q then l = l:sub(#q + 1); break end end
    local w = {}
    for t in l:gmatch('[%w]+') do if t ~= 'of' and t ~= 'the' then w[#w + 1] = t end end
    table.sort(w)
    return table.concat(w, ' ')
end

return M
