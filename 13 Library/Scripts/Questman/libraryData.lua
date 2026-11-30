-- Part of the Questman Library (Questman Suite). Based on BookWorm for OpenMW by zerac
-- (https://www.nexusmods.com/morrowind/mods/58212). Licensed under the GNU GPL v3 -- see docs/LICENSE (GPLv3).txt.
-- Questman Library: the book catalog -- every readable book and letter of your load order, exactly the set the
-- tracker counts (libraryRules: not enchanted, not a blank paper), read straight from the game's records. The world
-- index of Questman Core adds where each one can be found (which mod, how many copies, merchants, shelves, chests,
-- people, rewards). Built on the first look at the Library tab; rebuilt after a load and when a new index is written.
local types = require('openmw.types')
local X = require('scripts.questman.extUtil')
local W = require('scripts.questman.worldData')
local uiSearch = require('scripts.questman.uiSearch')
local R = require('scripts.questman.libraryRules')

local M = {}

-- ---- generated locations (optional) -------------------------------------------------------------------------------
local gen, genFor
local function genData()
    local st = W.stamp()
    if genFor == st then return gen end
    genFor, gen = st, nil
    local d = W.dataset('books')
    if not (type(d) == 'table' and type(d.books) == 'string') then return nil end
    local mods = d.mods or {}
    local t, n = {}, 0
    X.eachLine(d.books, function(f)        -- id, mod, flags, copies, landscape, region, city, places...
        if #f < 7 then return end
        local mi = tonumber(f[2]) or 0
        local fl = f[3] or ''
        local e = { mod = mi > 0 and mods[mi] or nil, vanilla = mi == 0, copies = tonumber(f[4]) or 0,
                    land = f[5] ~= '' and f[5] or nil, region = f[6] ~= '' and f[6] or nil, area = f[7] ~= '' and f[7] or nil,
                    loot = fl:find('l', 1, true) ~= nil, reward = fl:find('r', 1, true) ~= nil, scripted = fl:find('p', 1, true) ~= nil,
                    srcs = {} }
        for i = 8, #f do
            local s = f[i]
            if s and #s >= 2 then
                local who, cell = s:sub(3):match('^(.-)|(.*)$')
                if not who then who, cell = s:sub(3), '' end
                e.srcs[#e.srcs + 1] = { kind = s:sub(1, 1), who = who ~= '' and who or nil, cell = cell ~= '' and cell or nil,
                                        lcell = cell ~= '' and cell:lower() or nil }
            end
        end
        t[f[1]:lower()] = e
        n = n + 1
    end)
    if n > 0 then gen = t end
    return gen
end
function M.dataAvailable() return genData() ~= nil end

-- ---- names ----------------------------------------------------------------------------------------------------------
local function stripArticle(name)
    local l = name:lower()
    if l:sub(1, 4) == 'the ' then return name:sub(5) end
    if l:sub(1, 3) == 'an ' then return name:sub(4) end
    if l:sub(1, 2) == 'a ' then return name:sub(3) end
    return name
end
-- the letter a title is filed under ("The Lusty Argonian Maid" -> L, like BookWorm's A-Z bar); digits and the rest -> '#'
local function initialOf(name)
    local ch = stripArticle(name):match('[%a%d]')
    if not ch or ch:match('%d') then return '#' end
    return ch:upper()
end

local function makeItem(rec, id, g)
    local name = rec.name
    if type(name) ~= 'string' or name == '' then name = id end
    local it = { id = id, name = name, value = tonumber(rec.value) or 0, weight = tonumber(rec.weight) or 0 }
    if rec.isScroll then
        it.kind = 'letter'
    else
        local sk, skName, school = R.skill(rec)
        if sk then
            it.kind = 'skill'
            it.skill, it.skillName, it.school = sk, skName, school
        else
            it.kind = 'book'
        end
    end
    it.sortKey = uiSearch.lower(stripArticle(name))
    it.letter = initialOf(name)
    local e = g and g[id]
    if e then
        it.hasData = true
        it.mod, it.vanilla, it.copies = e.mod, e.vanilla, e.copies
        it.land, it.region, it.area = e.land, e.region, e.area
        it.loot, it.reward, it.scripted, it.srcs = e.loot, e.reward, e.scripted, e.srcs
    end
    return it
end

-- ---- catalog --------------------------------------------------------------------------------------------------------
local catalog
local function trackableWith(bw, rec, id)
    if bw and bw.isTrackable then
        local ok, r = pcall(bw.isTrackable, id)
        if ok then return r == true end
    end
    return R.trackable(rec, id)
end

-- bw = the reading tracker's interface (or nil): it decides which books count
local catalogFor
function M.catalog(bw)
    if catalog and catalogFor == W.stamp() then return catalog end
    catalogFor = W.stamp()
    local list, byId = {}, {}
    local g = genData()
    local ok, err = pcall(function()
        for _, rec in ipairs(types.Book.records) do
            local id = tostring(rec.id):lower()
            if not byId[id] and trackableWith(bw, rec, id) then
                local it = makeItem(rec, id, g)
                list[#list + 1] = it
                byId[id] = it
            end
        end
    end)
    if not ok then print('[questman] Library: reading the book records failed: ' .. tostring(err)) end
    catalog = { list = list, byId = byId }
    return catalog
end

-- A book that is on the reading list but not in the catalog (a record a script created after the catalog was built).
function M.ensure(id, bw)
    if not catalog or catalog.byId[id] then return end
    local ok, rec = pcall(types.Book.record, id)
    if not ok or not rec or not trackableWith(bw, rec, id) then return end
    local it = makeItem(rec, id, genData())
    catalog.list[#catalog.list + 1] = it
    catalog.byId[id] = it
end

function M.reset() catalog = nil end

-- ---- text -----------------------------------------------------------------------------------------------------------
-- The book's text without its HTML-ish markup (<BR>, <FONT ...>, <DIV ...>, <IMG ...>).
function M.plainText(id)
    local ok, rec = pcall(types.Book.record, id)
    if not ok or not rec or type(rec.text) ~= 'string' then return '' end
    local t = rec.text:gsub('\r', '')
    t = t:gsub('<[Bb][Rr]%s*/?>', '\n'):gsub('</?[Pp]%f[%s>][^>]*>', '\n'):gsub('<[^>]*>', '')
    t = t:gsub('&nbsp;', ' '):gsub('&lt;', '<'):gsub('&gt;', '>'):gsub('&quot;', '"'):gsub('&amp;', '&')
    t = t:gsub('[ \t]+', ' '):gsub(' *\n *', '\n'):gsub('\n\n\n+', '\n\n')
    return (t:gsub('^%s+', ''):gsub('%s+$', ''))
end

-- The opening of a book: about `n` characters, cut at a word, line breaks kept. Most books begin by repeating
-- their title; that first line is skipped when it is just the `title`.
local function squash(s) return uiSearch.lower((s:gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', ''))) end
function M.excerpt(id, n, title)
    local t = M.plainText(id)
    local first, rest = t:match('^([^\n]*)\n(.*)$')
    if first and title and squash(first) == squash(title) then t = rest:gsub('^%s+', '') end
    if #t <= n then return t end
    local cut = t:sub(1, n)
    cut = cut:match('^(.*)[ \n]') or (cut:gsub('[\128-\255]+$', ''))
    return (cut:gsub('%s+$', '')) .. ' ...'
end

return M
