-- Questman: the NPC list of the world index (one TSV line per NPC) as plain tables. Parsed on first use and again
-- whenever a new index is written (Questman Core). Used by the NPCs and Notes add-ons.
local X = require('scripts.questman.extUtil')
local W = require('scripts.questman.worldData')

local M = {}
local list, byId, builtFor

local function raw()
    local d = W.dataset('npcs')
    if type(d) == 'table' and type(d.npcs) == 'string' then return d end
    return nil
end

function M.available()
    local d = raw()
    return d ~= nil and #d.npcs > 10
end

local function build()
    list, byId = {}, {}
    local d = raw()
    if not d then return end
    local mods = d.mods or {}
    X.eachLine(d.npcs, function(f)
        if #f < 12 then return end
        local it = {
            id = f[1], name = f[2], race = f[3], class = f[4], faction = f[5],
            essential = f[6]:find('e', 1, true) ~= nil, hostile = f[6]:find('h', 1, true) ~= nil,
            generic = f[6]:find('g', 1, true) ~= nil, female = f[6]:find('f', 1, true) ~= nil, orphan = f[6]:find('o', 1, true) ~= nil,
            moved = f[6]:find('m', 1, true) ~= nil,             -- waits out of reach until a script moves them (places = where to)
            svc = f[7], level = tonumber(f[8]) or 0, mod = mods[tonumber(f[9]) or 0],
            places = {}, area = f[11], region = f[12], land = f[13] or '?',
        }
        for p in (f[10] .. '|'):gmatch('([^|]*)|') do if p ~= '' then it.places[#it.places + 1] = p end end
        -- f[14]: what they offer in detail  (T trained skills, TL their levels, B buys/sells, S spells, I stock sample, R repair, M spellmaking, E enchanting, V travel)
        local info = {}
        for sec in (f[14] or ''):gmatch('[^;]+') do
            local k, v = sec:match('^(%u+)=(.*)$')
            if k then local l = {}; for x in v:gmatch('[^%^]+') do l[#l + 1] = x end; info[k] = l end
        end
        it.info = info
        local cl = (f[4] or ''):lower()
        local r = {}
        local function add(k) r[#r + 1] = k; r[k] = true end
        if info.T or it.svc:find('t', 1, true) then add('trainer') end
        if info.B or it.svc:find('m', 1, true) then add('merchant') end
        if info.R or it.svc:find('r', 1, true) or cl:find('smith', 1, true) then add('repair') end
        if info.S or it.svc:find('s', 1, true) then add('spells') end
        if info.M or info.E or it.svc:find('c', 1, true) then add('enchant') end
        if info.V or it.svc:find('v', 1, true) then add('travel') end
        if cl:find('priest', 1, true) then add('priest') end
        if cl:find('healer', 1, true) then add('healer') end
        if cl:find('publican', 1, true) then add('publican') end
        if cl:find('bard', 1, true) then add('bard') end
        if cl:find('guard', 1, true) or cl:find('ordinator', 1, true) then add('guard') end
        it.roles = r
        it.lname = it.name:lower()
        it.known = true
        list[#list + 1] = it
        byId[it.id] = it
    end)
end

local function fresh()
    local st = W.stamp()
    if not list or builtFor ~= st then builtFor = st; build() end
end
function M.list() fresh() return list end
function M.byId(id) fresh() return byId[id] end
function M.stamp() return W.stamp() end

return M
