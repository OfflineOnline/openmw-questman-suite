-- Questman add-on "Location": place list + matching used by the Location filter / sort and the manual tags.
--  * locate(texts)   best-guess "where do I have to go" place for a quest, from its newest journal texts
--  * canonical(text) normalise a place the player typed (known place -> its canonical name)

local M = {}

-- ---- places ----------------------------------------------------------------
-- 'Name' or 'Name = alias, alias'. Vanilla towns/regions, Tribunal, Bloodmoon, plus the biggest Tamriel Rebuilt /
-- Project Cyrodiil / Skyrim towns. Add your own in questPlacesUser.lua. Every settlement of the world index (Questman Core)
-- is added after these, so places of your mods are found as well.
local BUILTIN = {
    -- Vvardenfell towns
    'Seyda Neen', 'Balmora', 'Caldera', "Ald'ruhn = Ald-ruhn, Ald ruhn", 'Vivec = Vivec City', 'Suran', 'Pelagiad',
    'Gnisis', 'Sadrith Mora', 'Ebonheart', 'Molag Mar', 'Tel Branora', 'Tel Aruhn', 'Tel Mora', 'Tel Fyr',
    'Maar Gan', 'Khuul', 'Dagon Fel', 'Hla Oad', 'Gnaar Mok', 'Ald Velothi', 'Vos', 'Ghostgate', 'Ald Sotha',
    'Fort Moonmoth', 'Fort Buckmoth', 'Fort Darius', 'Wolverine Hall', 'Holamayan', 'Kogoruhn', 'Marandus',
    'Ahemmusa Camp', 'Erabenimsun Camp', 'Urshilaku Camp', 'Zainab Camp', 'Mount Kand', 'Odai Plateau',
    -- Vvardenfell regions
    'Bitter Coast', "Azura's Coast", 'West Gash', 'Ascadian Isles', 'Grazelands', 'Ashlands', 'Red Mountain',
    'Molag Amur', 'Sheogorad',
    -- Mournhold / Solstheim
    'Mournhold', 'Raven Rock', 'Fort Frostmoth', 'Thirsk', 'Skaal Village', 'Solstheim',
    -- Tamriel Rebuilt
    'Almas Thirr', 'Andothren', 'Akamora', 'Bal Foyen', 'Bosmora', 'Gah Sadrith', 'Helnim', 'Idathren',
    'Llothanis', 'Narsis', 'Necrom', 'Old Ebonheart', 'Omaynis', 'Port Telvannis', 'Ranyon-ruhn = Ranyon ruhn',
    'Roa Dyr', 'Tel Ouada', 'Teyn', 'Vhul', 'Firewatch', 'Othmura', 'Mundrethi Plantation', 'Sailen', 'Hlersis',
    'Indal-ruhn',
    -- Project Cyrodiil / mainland / Skyrim
    'Imperial City', 'Anvil', 'Kvatch', 'Chorrol', 'Cheydinhal', 'Skingrad', 'Bruma', 'Leyawiin', 'Bravil',
    'Karthwasten', 'Dragonstar', 'Markarth',
}

local function norm(s)
    s = s:lower():gsub('\226\128\153', ''):gsub("['`]", ''):gsub('%-', '')
    return s
end

local places      -- { { name = 'Balmora', pats = { 'balmora', ... } } }
local byFirst     -- first word of a pattern -> { { pat, name }, ... }, longest pattern first
local odd         -- patterns that do not start with a letter / digit (checked the slow way)
local builtFor
local okPl, placeData = pcall(require, 'scripts.questman.placeData')   -- Questman Core: the world index

-- single words that are a settlement's name somewhere but mean something else in a journal line
local COMMON = {}
for w in ([[the docks temple tower towers camp cave caves mine mines shrine farm farms ruin ruins island isle harbor harbour market
            bridge road roads lake river mountain mountains forest woods hall halls manor plantation ship wreck house tomb tombs outpost
            stronghold village tavern inn castle fort keep grotto lighthouse estate barrow crypt sewers sewer arena prison
            outskirts wilderness unsorted]]):gmatch('%S+') do COMMON[w] = true end

local function indexStamp() return okPl and placeData.stamp and placeData.stamp() or 0 end

local function compile()
    places, byFirst, odd = {}, {}, {}
    builtFor = indexStamp()
    local seen = {}
    local function add(spec)
        local name, rest = spec:match('^%s*(.-)%s*=%s*(.-)%s*$')
        if not name then name = spec:match('^%s*(.-)%s*$') end
        if name == '' or seen[name:lower()] then return end
        seen[name:lower()] = true
        local pats = { norm(name) }
        if rest then
            for alias in rest:gmatch('[^,]+') do
                alias = alias:match('^%s*(.-)%s*$')
                if alias ~= '' then pats[#pats + 1] = norm(alias) end
            end
        end
        local p = { name = name, pats = pats }
        places[#places + 1] = p
        for _, pat in ipairs(pats) do
            local first = pat:match('^%w+')
            if first then
                local l = byFirst[first]
                if not l then l = {}; byFirst[first] = l end
                l[#l + 1] = { pat = pat, name = name }
            else
                odd[#odd + 1] = { pat = pat, name = name }
            end
        end
    end
    local ok, user = pcall(require, 'scripts.questman.questPlacesUser')
    if ok and type(user) == 'table' then for _, s in ipairs(user) do add(s) end end
    for _, s in ipairs(BUILTIN) do add(s) end
    -- every settlement of your load order (named outdoor places of the world index): mod towns get a location too
    if okPl and placeData.cityNames then
        local okC, names = pcall(placeData.cityNames)
        if okC and type(names) == 'table' then
            for _, n in ipairs(names) do
                local ln = n:lower()
                local oneWord = not ln:find('[%s%-]')
                if #n >= 4 and n:match('^%u') and not (oneWord and COMMON[ln]) then add(n) end
            end
        end
    end
    for _, l in pairs(byFirst) do table.sort(l, function(x, y) return #x.pat > #y.pat end) end
end
local function fresh() if not places or builtFor ~= indexStamp() then compile() end end

local function isWord(c) return c ~= '' and c:match('%w') ~= nil end

-- Earliest place mentioned in `text` (longest wins on a tie, so "Old Ebonheart" beats "Ebonheart").
local function firstPlace(text)
    local t = norm(text)
    local bestPos, bestLen, bestName
    for s, w in t:gmatch('()(%w+)') do
        if bestPos and s > bestPos then break end
        local l = byFirst[w:lower()]
        if l then
            for _, c in ipairs(l) do           -- longest first: the first hit is the best one at this position
                local e = s + #c.pat - 1
                if t:sub(s, e) == c.pat and not isWord(t:sub(e + 1, e + 1)) then
                    bestPos, bestLen, bestName = s, #c.pat, c.name
                    break
                end
            end
            if bestPos == s then break end
        end
    end
    for _, c in ipairs(odd) do                  -- the few patterns that start with a symbol
        local s, e = t:find(c.pat, 1, true)
        if s and (not bestPos or s < bestPos or (s == bestPos and #c.pat > bestLen))
           and not isWord(t:sub(s - 1, s - 1)) and not isWord(t:sub(e + 1, e + 1)) then
            bestPos, bestLen, bestName = s, #c.pat, c.name
        end
    end
    return bestName
end

-- Normalise a place the player typed: a known place (or alias) gets its canonical name, anything else keeps
-- what was typed with each word capitalised. '' -> nil (clears the tag).
function M.canonical(text)
    text = (text or ''):match('^%s*(.-)%s*$')
    if text == '' then return nil end
    fresh()
    local n = norm(text)
    for _, p in ipairs(places) do
        for _, pat in ipairs(p.pats) do if pat == n then return p.name end end
    end
    return (text:gsub('(%a)([%w]*)', function(a, b) return a:upper() .. b end))
end

-- `texts` = the quest's journal entry texts, NEWEST FIRST. The newest entry that names a known place wins
-- (at most `depth` entries are looked at): it says where the quest currently wants you to go.
function M.locate(texts, depth)
    fresh()
    for i = 1, math.min(#texts, depth or 6) do
        local p = firstPlace(texts[i] or '')
        if p then return p end
    end
    return nil
end

return M
