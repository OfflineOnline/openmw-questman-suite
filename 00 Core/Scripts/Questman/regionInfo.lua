-- Questman add-on helper: regionInfo -- where a place hangs in the place tree of the Places / NPCs / Treasures / Library tabs:
--     Tamriel > Province > District / Hold / Kingdom > Region > Place
-- (or Oblivion / Pocket realms / Dreams and visions / Mundus beyond Nirn / Nirn beyond Tamriel > realm > place for what is not on
-- Tamriel), and which icon a group title gets. The map itself is in geo.lua (Questman Core); the world index writes
-- "Province|District" into the landscape field of every list. Indexes written before Questman Suite 1.1 carry a landscape name
-- there instead; those are filed by region with the same tables until the index is rebuilt.
local G = require('scripts.questman.geo')

local M = {}

local GENERIC = { ['unsorted'] = true, ['uncharted'] = true, ['?'] = true, [''] = true, ['unnamed isle'] = true, ['skyrim'] = true,
                  ['wilderness region'] = true }
-- placeholder "landscapes" of the lists (NPCs placed only by a script, treasures handed out by a quest)
local SPECIAL = { ['script / quest'] = true, ['quest / script reward'] = true }

local function low(s) return (s or ''):lower() end
local function trimS(s) return ((s or ''):match('^%s*(.-)%s*$')) end

-- the province / district of an entry: "Province|District", or (old index) a landscape name
local function split(land, region, area)
    local bar = (land or ''):find('|', 1, true)
    if bar then
        local p, d = trimS(land:sub(1, bar - 1)), trimS(land:sub(bar + 1))
        return p ~= '' and p or nil, d ~= '' and d or nil
    end
    -- old index: landscape -> province, district from the place list / region / landscape
    local e = G.place(area)
    if e and e.prov then return e.prov, e.dist end
    local np = G.NAME_PREFIX[low(area):match('^(.-),') or low(area)]
    if np then return np[1], np[2] end
    local prov = G.province(land, region) or land
    local d, _, sea = G.regionDistrict(prov, region)
    local lp, ld = G.landDefault(land)
    d = G.settle(prov, area) or ((sea or not d) and ((lp == prov) and ld or nil) or d)
    return prov, d
end
M.split = split

-- "Solstheim, Raven Rock" under Solstheim -> "Raven Rock"
local function stripPrefix(area, ...)
    local la = low(area)
    for _, p in ipairs({ ... }) do
        if p and p ~= '' then
            local pp = low(p) .. ', '
            if la:sub(1, #pp) == pp and #area > #pp then return area:sub(#pp + 1) end
        end
    end
    return area
end

-- landscape / region / area of a list entry -> list of group titles from the root down
function M.path(land, region, area)
    land, region, area = land or '?', region or '?', area or '?'
    if land == '' then land = '?' end
    if region == '' then region = '?' end
    if area == '' then area = '?' end
    if SPECIAL[low(land)] then return { land } end
    local prov, dist = split(land, region, area)
    if not prov or low(prov) == 'unsorted' or prov == '?' then
        if low(area) == 'hidden and unused places' then return { 'Hidden and unused places' } end
        local t = { 'Location unknown' }
        if not GENERIC[low(area)] then t[2] = area end
        return t
    end
    local root = G.rootOf(prov)
    local t = { root }
    if not G.isSelfRoot(prov) then t[#t + 1] = prov end
    if dist then t[#t + 1] = dist end
    local lr = low(region)
    if not GENERIC[lr] and lr ~= low(prov) and lr ~= low(dist) and lr ~= G.base(dist) and lr ~= low(root) then
        t[#t + 1] = region
    end
    area = stripPrefix(area, dist, prov, region)
    local la = low(area)
    if not GENERIC[la] and la ~= low(dist) and la ~= low(prov) and la ~= low(region) then t[#t + 1] = area end
    return t
end

-- the place tree path as one line for a detail panel: "Morrowind > Vvardenfell District > Bitter Coast > Seyda Neen"
-- (the root "Tamriel" is left out; the other roots stay: "Pocket realms > Clockwork City")
function M.line(land, region, area, sep)
    local t = M.path(land, region, area)
    if t[1] == G.TAMRIEL and #t > 1 then table.remove(t, 1) end
    return table.concat(t, sep or ' > ')
end
-- the same without the place itself (a spoiler-safe hint: "Morrowind > Vvardenfell District > Bitter Coast")
function M.regionLine(land, region, sep)
    return M.line(land, region, '?', sep)
end

local PATH = 'Icons/QuestmanRegions/'
local ICONS = {
    mountain = { 'Colovian Highlands', 'Kvetchi Pass', "Boethiah's Spine", 'Velothi Mountains', 'Ilumat Highlands', 'Sundered Hills', 'Kilkreath Mountains',
                 'Valstaag Highlands', 'West Gash', 'Moesring Mountains', 'LoKKen', 'Uld Vraech', 'Molkadh Mountains', "Ogre's Tooth Mountains",
                 'Hirsing Mountains', 'Red Mountain' },
    coast = { 'Nedothril', 'Sacred Lands', 'Strident Coast', "Azura's Coast", 'Bitter Coast', 'Ascadian Bluffs', 'Old Ebonheart', 'Firemoth',
              'Cove', 'Kilhaven', 'Dolmolag Peninsula', 'Nebet Peninsula', 'Nedweisra Peninsula', "Reaver's Shore", 'Felsaad Coast', 'Saintsport' },
    ash = { 'Dagon Urul', 'Sundered Scar', 'Armun Ashlands', 'Ashlands', 'Molag Amur', 'Molag Mar', 'Deadlands' },
    forest = { 'Aanthirin', 'Lan Orethan', 'Othreleth Woods', 'Vorndgad Forest', 'Solitude Forest', 'Hirstaang Forest', 'Brodir Grove', 'Ascadian Isles' },
    grass = { 'Goldmoor', 'Dragonfields', 'Falkheim', 'Molag Ruhn', 'Sunad Mora', 'Orethan Fields', 'Coronati Basin', 'Kartur Dale', 'Deshaan Plains',
              'Grey Plains', 'Lorchwuir Heath', 'Midkarth', 'Grazelands', 'Helnim Fields', 'Balachen Corridor', 'Eastmarch' },
    island = { 'Temaris Isle', 'Padomaic Isles', 'Telvanni Isles', 'Saros Archipelago', 'Unnamed Isle', 'Stirk Isle', 'Sheogorad', 'Dunbal',
               'Chain Isles', 'Solstheim' },
    sea = { 'Padomaic Ocean', 'Sea of Ghosts', 'Inner Sea', 'Lake Boethiah', 'Abecean Sea', 'Eltheric Ocean' },
    swamp = { 'Mephalan Vales', 'Clambering Moor', 'Grey Meadows', 'Arnesia', 'Mudflats', 'Dasek Marsh', 'Ouadavohr' },
    ice = { 'Great Valley', 'Julan-Shar', 'Isinfier Plains', 'Fjollvint', 'Thirsk', 'Ysheim' },
    canyon = { 'Riddle-Lands', 'Shipal-Shin', 'Roth Roryn', 'Aranyon Pass', 'Valley of Mephala', 'Druadach Highlands', 'Brennan Bluffs', "Devil's Den" },
    land = { 'Tamriel', 'Morrowind', 'Skyrim', 'Cyrodiil', 'Hammerfell', 'High Rock', 'Black Marsh', 'Elsweyr', 'Valenwood', 'Summerset Isles' },
    globe = { 'Nirn beyond Tamriel' },
    stars = { 'Mundus beyond Nirn', 'Between the stars', 'Orbit of Nirn' },
    realm = { 'Oblivion', 'Pocket realms' },
    dream = { 'Dreams and visions' },
}
local iconOf, districtNames = {}, {}
for cat, list in pairs(ICONS) do for _, n in ipairs(list) do iconOf[n:lower()] = cat end end
for _, ds in pairs(G.REGION) do for d in pairs(ds) do districtNames[d:lower()] = true end end
for _, t in pairs(G.SETTLE) do for _, d in pairs(t) do districtNames[d:lower()] = true end end
for _, e in pairs(G.PLACE) do if e.dist then districtNames[e.dist:lower()] = e.prov and G.isSelfRoot(e.prov) and 'realm' or true end end

-- icon texture for a group title; nil = no icon
function M.icon(title)
    local k = low(title)
    local cat = iconOf[k]
    if not cat then
        local d = districtNames[k]
        if d == 'realm' then cat = 'realm'
        elseif d then cat = 'district'
        elseif k == 'unsorted' or k == 'uncharted' or k == 'wilderness' or k == '?' or k == 'hidden and unused places' or k == 'location unknown' then cat = 'generic' end
    end
    return cat and (PATH .. cat .. '.png') or nil
end

-- ordering of group titles: the roots in their own order, then the provinces of Tamriel in theirs; Vvardenfell District and
-- Solstheim first among their siblings; seas, Wilderness and the catch-all groups last; the rest alphabetical
local ROOT_RANK, PROV_RANK = {}, {}
for i, r in ipairs(G.ROOTS) do ROOT_RANK[r:lower()] = i end
ROOT_RANK['location unknown'] = #G.ROOTS + 1
ROOT_RANK['hidden and unused places'] = #G.ROOTS + 2
for i, p in ipairs(G.PROVINCES) do PROV_RANK[p:lower()] = i end
PROV_RANK['padomaic isles'] = 1
local FIRST = { ['vvardenfell district'] = true }
local function last(s)
    return s == 'wilderness' or s == 'unsorted' or s == 'uncharted' or s == 'test and technical cells' or s == '(not in the list)'
        or s == 'script / quest' or s == 'quest / script reward' or s == 'hidden and unused places'
end
function M.less(a, b, depth, unknownTitle)
    local la, lb = low(a), low(b)
    if depth <= 1 then
        local x, y = ROOT_RANK[la], ROOT_RANK[lb]
        if x and y and x ~= y then return x < y end
        if (x ~= nil) ~= (y ~= nil) then return x ~= nil end
    elseif depth == 2 then
        local x, y = PROV_RANK[la], PROV_RANK[lb]
        if x and y and x ~= y then return x < y end
        if (x ~= nil) ~= (y ~= nil) then return x ~= nil end
    end
    if last(la) ~= last(lb) then return last(lb) end
    local sa, sb = G.SEA[la] == true, G.SEA[lb] == true
    if sa ~= sb then return sb end
    if FIRST[la] ~= FIRST[lb] then return FIRST[la] == true end
    if unknownTitle and (a == unknownTitle) ~= (b == unknownTitle) then return b == unknownTitle end
    return la < lb
end
return M
