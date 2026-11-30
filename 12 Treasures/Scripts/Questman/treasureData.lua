-- Questman Treasures: the unique-item list of the world index as plain tables. Parsed on first use and again whenever
-- a new index is written.
local X = require('scripts.questman.extUtil')
local W = require('scripts.questman.worldData')

local M = {}
local list, byId, builtFor

local function raw()
    local d = W.dataset('items')
    if type(d) == 'table' and type(d.items) == 'string' then return d end
    return nil
end

function M.available() local d = raw(); return d ~= nil and #d.items > 10 end

local function build()
    list, byId = {}, {}
    local d = raw()
    if not d then return end
    local mods = d.mods or {}
    X.eachLine(d.items, function(f)
        if #f < 9 then return end
        local new = #f >= 10 and not (f[10]:match('^%a|'))     -- new format: ..., mod, landscape, city, region, sources...
        local it = { id = f[1], name = f[2], kind = f[3], tier = tonumber(f[4]) or 2, value = tonumber(f[5]) or 0,
                     ench = f[6] == '1', mod = mods[tonumber(f[7]) or 0], srcs = {}, known = true }
        local first
        if new then it.land, it.area, it.region = f[8], f[9], f[10]; first = 11
        else it.land, it.area, it.region = '?', f[8], f[9]; first = 10 end
        for i = first, #f do
            local s = f[i]
            if s ~= '' then it.srcs[#it.srcs + 1] = { kind = s:sub(1, 1), text = s:sub(3) } end
        end
        list[#list + 1] = it
        byId[it.id] = it
    end)
    -- two different items with one name (Trueflame unlit / lit, a mod's replica of a vanilla artifact): a short tag
    -- tells them apart in the list - where it lies, or else which mod adds it
    local groups = {}
    for _, it in ipairs(list) do
        local k = it.name:lower()
        local g = groups[k]
        if not g then g = {}; groups[k] = g end
        g[#g + 1] = it
    end
    for _, g in pairs(groups) do
        if #g > 1 then
            local seen = {}
            for i, it in ipairs(g) do
                local tag = (it.area and it.area ~= '' and it.area ~= 'Quest / script reward' and it.area ~= 'Unsorted') and it.area
                    or it.mod or 'Morrowind'
                if seen[tag:lower()] then tag = tag .. ' #' .. i end
                seen[tag:lower()] = true
                it.dupTag = tag
            end
        end
    end
end

local function fresh()
    local st = W.stamp()
    if not list or builtFor ~= st then builtFor = st; build() end
end
function M.list() fresh() return list end
function M.byId(id) fresh() return byId[id] end
function M.stamp() return W.stamp() end

return M
