-- Questman: the place list of the world index (every enterable / named place) as plain tables. Parsed on first use and
-- again whenever a new index is written. Used by Places, Treasures, Library, Landmass and Location.
local X = require('scripts.questman.extUtil')
local W = require('scripts.questman.worldData')

local M = {}
local list, byKey, builtFor

local function raw()
    local d = W.dataset('places')
    if type(d) == 'table' and type(d.places) == 'string' then return d end
    return nil
end

function M.available() local d = raw(); return d ~= nil and #d.places > 10 end

local function build()
    list, byKey = {}, {}
    local d = raw()
    if not d then return end
    local mods = d.mods or {}
    X.eachLine(d.places, function(f)
        local it
        if #f >= 8 then      -- key, name, kind, landscape, region, city, parent, mod
            it = { id = f[1], name = f[2], interior = f[3] == 'i', land = f[4], region = f[5], area = f[6],
                   parent = (f[7] ~= '' and f[7] or nil), mod = mods[tonumber(f[8]) or 0], known = true }
        elseif #f >= 6 then  -- old generator output
            it = { id = f[1], name = f[2], interior = f[3] == 'i', land = '?', area = f[4], region = f[5], mod = mods[tonumber(f[6]) or 0], known = true }
        else return end
        list[#list + 1] = it
        byKey[it.id] = it
    end)
end

local function fresh()
    local st = W.stamp()
    if not list or builtFor ~= st then builtFor = st; build() end
end
function M.list() fresh() return list end
function M.byKey(k) fresh() return byKey[k] end
function M.stamp() return W.stamp() end
-- the "Province|District" of a place (cell name, lower case; a landscape name in indexes before Questman Suite 1.1), or nil
function M.landOf(k) fresh() local p = byKey[k]; return p and p.land or nil end
-- every city / settlement name of the index (named outdoor places), for the Location add-on
function M.cityNames()
    fresh()
    local out, seen = {}, {}
    for _, p in ipairs(list) do
        local a = p.area
        if a and a ~= '' and a ~= 'Wilderness' and a ~= 'Unsorted' and a ~= 'Test and technical cells' and a ~= 'Hidden and unused places'
                and not seen[a:lower()] then
            seen[a:lower()] = true
            out[#out + 1] = a
        end
    end
    return out
end

return M
