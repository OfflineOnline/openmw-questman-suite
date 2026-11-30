-- Questman world index: reads every plugin of the load order and builds the lists the NPCs / Places / Treasures /
-- Library / Landmass / Mod Sources add-ons show. This is the in-game version of the old offline tools (QuestWorld and
-- QuestSources): same rules, same output format, but it runs inside OpenMW through openmw.vfs, so nobody has to set paths
-- or run an .exe. Pure Lua: it gets its plugins and file access from the caller (see world/index.lua), which also slices
-- the work across frames through opts.tick().
--
--   local out = scan.run {
--       plugins = { 'Morrowind.esm', ... },       -- load order (enabled content files)
--       open = function(name) return handle end, -- handle:read(n), handle:seek(whence, off), handle:close()
--       config = { landscapes = text, regions = text, renames = text, itemsInclude = text, itemsExclude = text,
--                  categories = text, hostileFight = 90, check = 'Fargoth,Caius Cosades' },
--       tick = function() end,                    -- called very often; may coroutine.yield()
--       progress = function(fraction, phase) end,
--   }
--   out.mods, out.npcs, out.places, out.items, out.books, out.landPlugins, out.landRegions, out.sources,
--   out.categories, out.report, out.stats
local E = require('scripts.questman.world.esm')

local u32, i32, u16, f32, cstr, utf8, tag = E.u32, E.i32, E.u16, E.f32, E.cstr, E.utf8, E.tag
local byte, sub, find, lower, fmt, gsub = string.byte, string.sub, string.find, string.lower, string.format, string.gsub
local floor, concat, insert, sort = math.floor, table.concat, table.insert, table.sort

local M = {}
M.VERSION = 7   -- bump when the output changes, so caches are rebuilt

-- ------------------------------------------------------------------------------------------------- small helpers
local function trim(s) return (s:match('^%s*(.-)%s*$')) end
local function ieq(a, b) return a ~= nil and b ~= nil and lower(a) == lower(b) end

-- "key = value" lines (first match wins, like the .txt files of the old tools); '#' starts a comment line
function M.parseKV(text)
    local list = {}
    for line in (text or ''):gmatch('[^\r\n]+') do
        local l = trim(line)
        if l ~= '' and l:sub(1, 1) ~= '#' then
            local eq = l:find('=', 1, true)
            if eq then list[#list + 1] = { key = lower(trim(l:sub(1, eq - 1))), val = trim(l:sub(eq + 1)) } end
        end
    end
    return list
end
local function kvGet(list, key)
    for _, kv in ipairs(list) do if kv.key == key then return kv.val end end
    return nil
end
function M.parseList(text)
    local list = {}
    for line in (text or ''):gmatch('[^\r\n]+') do
        local l = trim(line)
        if l ~= '' and l:sub(1, 1) ~= '#' then list[#list + 1] = lower(l) end
    end
    return list
end
-- '*' and '?' wildcards, whole string
local function glob(p, s)
    local pat = '^' .. p:gsub('[%^%$%(%)%%%.%[%]%+%-]', '%%%0'):gsub('%*', '.*'):gsub('%?', '.') .. '$'
    return s:find(pat) ~= nil
end
M.glob = glob

-- one TSV cell: no tabs / newlines, and nothing that could close the [==[ ]==] block
local function san(s)
    if s == nil then return '' end
    s = tostring(s)
    if find(s, '[\t\r\n%]]') then s = gsub(gsub(s, '[\t\r\n]', ' '), '%]=', ')=') end
    return s
end
local function slugify(t)
    local parts = {}
    for w in lower(t):gmatch('[a-z0-9]+') do parts[#parts + 1] = w end
    if #parts == 0 then return 'mod' end
    return concat(parts, '_')
end
M.slugify = slugify

-- "TR_HOLD_Bazhthum" -> "Bazhthum", underscores -> spaces
local function cleanName(s)
    local r = s
    local a, b, c = byte(r, 1, 3)
    if a and b and c and (a == 84 or a == 116 or a == 80 or a == 112) and (b == 82 or b == 114 or b == 67 or b == 99) and c == 95 then
        local p = find(r, '_', 4, true)
        r = p and sub(r, p + 1) or sub(r, 4)
    end
    return trim((gsub(r, '_', ' ')))
end
-- A mod title from a plugin file name. OpenMW hands Lua the content file names in lower case, so without an entry in
-- the renames list "smuggler's market.esp" must still become "Smuggler's Market".
local TITLE_ACR = {}
for w in ('oaab tr pc shotn bcom npc npcs mwse ui hd ai fg mg tg il mt eec ncgd gmst aatl abot tes3 pt btb rr ekm sm pi omw td bm mw'):gmatch('%S+') do TITLE_ACR[w] = true end
local TITLE_SMALL = {}
for w in ('a an and the of in on at to for or by with from'):gmatch('%S+') do TITLE_SMALL[w] = true end
local TITLE_KEEP_TAG = { oaab = true, bcom = true, tr = true, pc = true, shotn = true, aatl = true, npc = true, ekm = true, abot = true }
function M.prettyTitle(stem)
    local t = stem
    local tag, rest = t:match('^(%a%a%a?%a?%a?)_(.+)$')               -- author tag: "dm_indalenwoe" -> "indalenwoe"
    if tag and #rest >= 6 and not TITLE_KEEP_TAG[lower(tag)] then t = rest end
    t = t:gsub('_', ' ')
    t = t:gsub('%s*%-%s*%d%d%d+[%w%.%-]*%s*$', '')                      -- "- 12345-1-0" (Nexus file names)
    t = t:gsub('[%s%-]*%(?[vV]?%d+%.[%d%.]*%a?%)?%s*$', '')             -- versions "v3.2", "1.0.4"
    t = t:gsub('%s*[%(%[][Oo][Pp][Ee][Nn] ?[Mm][Ww][^%)%]]*[%)%]]%s*$', '')
    t = trim((t:gsub('%s+', ' ')))
    if t == '' then t = stem end
    if t == lower(t) then
        local out, i = {}, 0
        for w in t:gmatch('%S+') do
            i = i + 1
            local lw = lower(w)
            if TITLE_ACR[lw] then w = w:upper()
            elseif i > 1 and TITLE_SMALL[lw] then w = lw
            else w = w:gsub('^(%p*)(%a)', function(p, c) return p .. c:upper() end) end
            out[#out + 1] = w
        end
        t = concat(out, ' ')
    end
    return t
end

local function hasGamePrefix(n) local p = lower(sub(n, 1, 3)); return p == 'tr_' or p == 'pc_' end
-- Questman Suite 1.1: the name a cell is shown with: "TR_..." / "PC_..." / "HR_..." / "HF_..." editor prefixes go, and so do the
-- [square brackets] Project Tamriel puts around names still in development ("HR_Heldorn, [Acrobat's House]" -> "Heldorn, Acrobat's House")
local DEV_PREFIX = { hr = true, hf = true, pi = true, sky = true, pt = true, shotn = true }
local LANDMASS_PREFIX = { solstheim = true, skyrim = true, vvardenfell = true, cyrodiil = true, morrowind = true, hammerfell = true }
local function placeTitle(n)
    local t = n
    if hasGamePrefix(t) then t = cleanName(t)
    else
        local tag, rest = t:match('^(%a+)_(.+)$')
        if tag and DEV_PREFIX[lower(tag)] then t = rest end
    end
    t = trim((gsub(gsub(t, '%[([^%]]*)%]', '%1'), '%s+', ' ')))
    -- "Solstheim, Raven Rock Mine" / "Skyrim, Leif Barrow": the tree already shows the landmass
    local pre, rest = t:match('^(%a+), (.+)$')
    if pre and LANDMASS_PREFIX[lower(pre)] then t = rest end
    t = gsub(t, '[,%s]+$', '')                 -- "The Garden," (a mod's hub cell)
    if t == '' then return n end
    return t
end
M.placeTitle = placeTitle
M.GEO = require('scripts.questman.geo')   -- Questman Suite 1.1: the political map (province / district) of every place
local function stripRegion(n)
    local r = n
    if #r > 7 and lower(sub(r, -7)) == ' region' then r = sub(r, 1, -8) end
    if lower(sub(r, 1, 11)) == 'solstheim, ' then r = sub(r, 12) end
    return r
end
-- position of the first ", " style separator when the prefix before it is 3..39 bytes long, else nil
local function commaPrefix(name)
    local p = find(name, ',', 1, true)
    if p and p - 1 >= 3 and p - 1 < 40 then return sub(name, 1, p - 1) end
    return nil
end

-- record / subrecord tags
local T = {}
for _, n in ipairs({ 'TES3', 'MAST', 'NAME', 'FNAM', 'DELE', 'DATA', 'RNAM', 'CNAM', 'ANAM', 'NPDT', 'FLAG', 'AIDT', 'DODT',
                     'DNAM', 'NPCS', 'NPCO', 'INAM', 'ENAM', 'WPDT', 'AODT', 'CTDT', 'BKDT', 'MCDT', 'ALDT', 'BNAM', 'ONAM',
                     'SCHD', 'SCTX', 'CLDT', 'RADT', 'CELL', 'RGNN', 'MVRF', 'CNDT', 'FRMR', 'QSTN',
                     'NPC_', 'WEAP', 'ARMO', 'CLOT', 'BOOK', 'MISC', 'ALCH', 'CONT', 'LEVI', 'DIAL', 'INFO', 'SCPT', 'REGN',
                     'CLAS', 'RACE', 'SPEL', 'FACT', 'FADT', 'SCRI' }) do T[n] = tag(n) end

local TY_NPC, TY_WEAP, TY_ARMO, TY_CLOT, TY_BOOK, TY_MISC, TY_ALCH, TY_CONT, TY_LEVI = 1, 2, 3, 4, 5, 6, 7, 8, 9
local BASE_TYPE = { [T.NPC_] = TY_NPC, [T.WEAP] = TY_WEAP, [T.ARMO] = TY_ARMO, [T.CLOT] = TY_CLOT, [T.BOOK] = TY_BOOK,
                    [T.MISC] = TY_MISC, [T.ALCH] = TY_ALCH, [T.CONT] = TY_CONT, [T.LEVI] = TY_LEVI }
local OTHER = { [T.DIAL] = 'dial', [T.INFO] = 'info', [T.SCPT] = 'scpt', [T.REGN] = 'regn', [T.CLAS] = 'clas',
                [T.RACE] = 'race', [T.SPEL] = 'spel', [T.FACT] = 'fact' }
local function isItem(t) return t ~= nil and t >= TY_WEAP and t <= TY_ALCH end
local NONE = setmetatable({}, { __newindex = function() error('shared empty list') end })

local VANILLA = { ['morrowind.esm'] = true, ['tribunal.esm'] = true, ['bloodmoon.esm'] = true }
-- the factions of Morrowind / Tribunal / Bloodmoon (Tamriel_Data re-defines several of them; they stay the plain names)
local VANILLA_FACT = {}
for _, n in ipairs({ 'fighters guild', 'mages guild', 'thieves guild', 'morag tong', 'imperial legion', 'imperial cult',
    'east empire company', 'temple', 'hlaalu', 'redoran', 'telvanni', 'blades', 'camonna tong', 'ashlanders', 'twin lamps',
    'census and excise', 'clan aundae', 'clan berne', 'clan quarra', 'hands of almalexia', 'royal guard', 'sixth house',
    'nerevarine', 'talos cult', 'dark brotherhood', 'skaal' }) do VANILLA_FACT[n] = true end

-- quest categories (QuestSources)
local FNAME = { 'Fighters Guild', 'Mages Guild', 'Thieves Guild', 'Morag Tong', 'Imperial Legion', 'Imperial Cult',
    'East Empire Company', 'House Hlaalu', 'House Redoran', 'House Telvanni', 'House Indoril', 'Ja-Natta Syndicate', 'Ordinators',
    'Kingdom of Anvil', 'Itinerant Priests', 'Tribunal Temple' }
local NF = #FNAME
local FSUB = { 'fightersguild', 'magesguild', 'thievesguild', 'moragtong', 'imperiallegion', 'imperialcult', 'eastempire',
    'hlaalu', 'redoran', 'telvanni', 'houseindoril', 'janatta', 'ordinators', 'kingdomanvil', 'itinerantpriests', 'temple' }
local FPFX = { { 'fighters guild', "fighter's guild", 'fg' }, { 'mages guild', "mage's guild", 'mg' }, { 'thieves guild', 'thief guild', 'tg' },
    { 'morag tong', 'mt' }, { 'imperial legion', 'legion', 'il' }, { 'imperial cult', 'cult', 'ic' }, { 'east empire company', 'eec' },
    { 'house hlaalu', 'hlaalu' }, { 'house redoran', 'redoran' }, { 'house telvanni', 'telvanni' }, { 'house indoril', 'indoril' },
    { 'ja-natta syndicate', 'ja-natta' }, { 'ordinators', 'ordinator' }, { 'kingdom of anvil', 'anvil' }, { 'itinerant priests' },
    { 'tribunal temple', 'temple' } }
local CATN = { 'Main Quest', 'Daedric Quests', 'Vampire Quests', 'Bounty' }
local CAT_MISC = 'Miscellaneous Quests'
local DAEDRA = { 'azura', 'boethiah', 'mehrunes dagon', 'malacath', 'mephala', 'molag bal', 'sheogorath', 'hircine', 'namira',
    'nocturnal', 'meridia', 'clavicus vile', 'peryite', 'vaermina', 'hermaeus mora', 'jyggalag', 'sanguine', 'daedric prince', 'daedric shrine' }
local FCMDS = { 'pcjoinfaction', 'pcraiserank', 'pclowerrank', 'modfactionreputation', 'modpcfacrep', 'setpcfacrep' }

local function factionOf(fid)
    local n = lower((fid or ''):gsub('[^%w]', ''))
    if n == '' then return nil end
    for i = 1, NF do if find(n, FSUB[i], 1, true) then return i end end
    return nil
end
local function isWordByte(c) return c ~= nil and (c == 95 or c >= 128 or (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122)) end
local function countDaedra(s)
    local l, total = lower(s), 0
    for _, d in ipairs(DAEDRA) do
        local p = 1
        while true do
            local a, e = find(l, d, p, true)
            if not a then break end
            if not isWordByte(byte(l, a - 1)) and not isWordByte(byte(l, e + 1)) then total = total + 1 end
            p = e + 1
        end
    end
    return total
end
local function nameHasPrefix(l, w)
    if sub(l, 1, 4) == 'the ' and sub(l, 5, 4 + #w) == w then l = sub(l, 5) end
    if sub(l, 1, #w) ~= w then return false end
    l = l:sub(#w + 1):gsub('^%s+', '')
    return sub(l, 1, 1) == ':' or sub(l, 1, 1) == '-' or sub(l, 1, 3) == '\226\128\147' or sub(l, 1, 3) == '\226\128\148'
end
-- the first faction command (by position) whose argument names a known faction -> faction index, note
local function scriptFaction(sc)
    local l = lower(sc)
    local hits = {}
    for ci, cmd in ipairs(FCMDS) do
        local p = 1
        while true do
            local a = find(l, cmd, p, true)
            if not a then break end
            hits[#hits + 1] = { p = a, c = ci }
            p = a + 1
        end
    end
    if #hits == 0 then return nil, nil end
    sort(hits, function(x, y) if x.p ~= y.p then return x.p < y.p end return x.c < y.c end)
    for _, h in ipairs(hits) do
        local p, cmd = h.p, FCMDS[h.c]
        do
                local r = p + #cmd
                r = l:match('^[ \t]*()', r)
                if sub(l, r, r) == ',' then r = r + 1 end
                r = l:match('^[ \t]*()', r)
                local arg, stop
                if sub(sc, r, r) == '"' then
                    local q = find(sc, '"', r + 1, true)
                    if q and q - r - 1 <= 127 then arg = sub(sc, r + 1, q - 1); stop = q + 1 end
                else
                    local a = sc:match('^[%w_][%w_ ]*', r)
                    if a then
                        local nx = sub(sc, r + #a, r + #a)
                        if nx == '' or nx == ',' or nx == '\r' or nx == '\n' then arg = (a:gsub(' +$', '')); stop = r + #a end
                    end
                end
                if arg then
                    local f = factionOf(arg)
                    if f then
                        local len = stop - p
                        if len > 40 then len = 40 end
                        return f, sub(sc, p, p + len - 1)
                    end
                end
        end
    end
    return nil, nil
end
-- Questman Suite: the raw arguments of every player-faction command in a script ("PCRaiseRank T_Cyr_FightersGuild",
-- "ModPCFacRep 5 T_Glb_RatcatchersGuild"), lower case, numbers dropped. Matched against the real FACT records later.
local FJOIN = { 'pcjoinfaction', 'pcraiserank', 'pclowerrank', 'pcexpell', 'pcclearexpelled', 'modpcfacrep', 'setpcfacrep' }
-- a reputation reward (ModPCFacRep 5 "Temple") is what many side quests pay: weaker evidence than a rank command
local FREP = { modpcfacrep = true, setpcfacrep = true }
-- Questman Suite: keyword groups of journal text (category guesses). One count per journal entry and group.
local KW = {
    { 'wolf', { 'werewolf', 'lycanthrop' } },
    { 'vamp', { 'vampir' } },
    { 'escort', { 'escort', 'safely to', 'accompany' } },
    { 'deliver', { 'deliver', 'courier', 'package', 'parcel' } },
    { 'treasure', { 'treasure' } },
    { 'pilgrim', { 'pilgrimage' } },
}
function M.journalKeywords(text, into)
    local l = lower(text)
    for _, g in ipairs(KW) do
        for _, w in ipairs(g[2]) do
            if find(l, w, 1, true) then into[g[1]] = (into[g[1]] or 0) + 1; break end
        end
    end
end
-- script hints of the lines that move a quest on: e = AIEscort, f = AIFollow, c = a "companion" variable,
-- w = BecomeWerewolf
function M.scriptHints(sc)
    local l = lower(sc)
    return (find(l, 'aiescort', 1, true) and 'e' or '') .. (find(l, 'aifollow', 1, true) and 'f' or '')
        .. (find(l, 'companion', 1, true) and 'c' or '') .. (find(l, 'becomewerewolf', 1, true) and 'w' or '')
end
-- the faction arguments of the faction commands in a script: rank commands (join / raise / lower / expel), then
-- reputation commands (a second list)
function M.scriptFactionArgs(sc)
    local l = lower(sc)
    local out, rep
    for _, cmd in ipairs(FJOIN) do
        local p = 1
        while true do
            local a, e = find(l, cmd, p, true)
            if not a then break end
            p = e + 1
            if not isWordByte(byte(l, a - 1)) and not isWordByte(byte(l, e + 1)) then
                local line = l:match('^[^\r\n;]*', e + 1) or ''
                local function put(w)
                    if FREP[cmd] then rep = rep or {}; rep[#rep + 1] = w else out = out or {}; out[#out + 1] = w end
                end
                for q in line:gmatch('"([^"]*)"') do put(trim(q)) end
                line = line:gsub('"[^"]*"', ',')
                for w in line:gmatch('[^,%s][^,]*') do
                    w = trim(w)
                    if w ~= '' and not w:match('^[%-%d%.]+$') then put(w) end
                end
            end
        end
    end
    return out, rep
end
local function scriptBare(sc)
    local l = lower(sc)
    for _, name in ipairs({ 'pcjoinfaction', 'pcraiserank' }) do
        local p = 1
        while true do
            local a, e = find(l, name, p, true)
            if not a then break end
            if not isWordByte(byte(l, a - 1)) and not isWordByte(byte(l, e + 1)) then
                local r = l:match('^[ \t]*()', e + 1)
                local c = sub(l, r, r)
                if c == '' or c == '\r' or c == '\n' or c == ';' then return true end
            end
            p = e + 1
        end
    end
    return false
end

local ARTIFACTS = {}
for _, n in ipairs({ "auriel's bow", "azura's star", 'boots of blinding speed', "cuirass of the savior's hide", 'daedric crescent',
    'eltonbrand', 'fang of haynekhtnamet', 'goldbrand', 'helm of oreyn bearclaw', 'hopesfire', 'keening', "lord's mail", 'mace of molag bal',
    "mehrunes' razor", 'moon-and-star', 'ring of phynaster', 'skull crusher', 'spell breaker', 'sunder', 'trueflame', 'volendrung', 'wraithguard',
    'ebony mail', 'ice blade of the monarch', 'bloodworm helm', 'gauntlet of glory', 'boots of the apostle', 'ring of the wind', 'staff of magnus',
    'robe of st. roris', 'cloudcleaver', "denstagmer's ring" }) do ARTIFACTS[n] = true end

local SKILLN = { 'Block', 'Armorer', 'Medium Armor', 'Heavy Armor', 'Blunt Weapon', 'Long Blade', 'Axe', 'Spear', 'Athletics', 'Enchant',
    'Destruction', 'Alteration', 'Illusion', 'Conjuration', 'Mysticism', 'Restoration', 'Alchemy', 'Unarmored', 'Security', 'Sneak',
    'Acrobatics', 'Light Armor', 'Short Blade', 'Marksman', 'Mercantile', 'Speechcraft', 'Hand-to-hand' }
local SKILLSPEC = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2 }
local MERCH_BITS = { { 0x1, 'weapons' }, { 0x2, 'armor' }, { 0x4, 'clothing' }, { 0x8, 'books' }, { 0x10, 'ingredients' },
    { 0x20, 'lockpicks' }, { 0x40, 'probes' }, { 0x80, 'lights' }, { 0x100, 'apparatus' }, { 0x200, 'repair items' },
    { 0x400, 'misc items' }, { 0x1000, 'magic items' }, { 0x2000, 'potions' } }
local MERCH_MASK = 0x1 + 0x2 + 0x4 + 0x8 + 0x10 + 0x20 + 0x40 + 0x80 + 0x100 + 0x200 + 0x400 + 0x1000 + 0x2000
local function has(flags, bit) return floor(flags / bit) % 2 == 1 end
local function hasAny(flags, mask)
    local b = 1
    while b <= mask do
        if has(mask, b) and has(flags, b) then return true end
        b = b * 2
    end
    return false
end

-- =================================================================================================== the scan
-- Questman Suite: faction analysis (see the call in M.run). A separate function: M.run is at Lua's upvalue limit.
function M.analyzeFactions(c)
    local owners, qnameOf, settersOf, facts, bases, plugins, pluginLand = c.owners, c.qnameOf, c.settersOf, c.facts, c.bases, c.plugins, c.pluginLand
    local modTitles, modIndex, qdae, qkw, tick = c.modTitles, c.modIndex, c.qdae, c.qkw or {}, c.tick
    local questInfoLines, factionLines = {}, {}
    local QUAL = { { 'cyrodiil', 'cyr' }, { 'skyrim', 'sky' }, { 'hammerfell', 'ham' }, { 'high rock', 'hr' },
        { 'morrowind', 'mw' }, { 'vvardenfell', 'mw' }, { 'elsweyr', 'els' }, { 'valenwood', 'val' }, { 'black marsh', 'bm' },
        { 'summerset', 'sum' }, { 'padomaic isles', 'pi' } }
    local PROVNAME = { cyr = 'Cyrodiil', sky = 'Skyrim', ham = 'Hammerfell', hr = 'High Rock', mw = 'Morrowind', els = 'Elsweyr',
        val = 'Valenwood', bm = 'Black Marsh', sum = 'Summerset', pi = 'Padomaic Isles' }
    local IDPROV = { { 't_cyr_', 'cyr' }, { 't_sky_', 'sky' }, { 't_ham_', 'ham' }, { 't_hr_', 'hr' }, { 't_els_', 'els' },
        { 't_val_', 'val' }, { 't_pi_', 'pi' }, { 't_mw_', 'mw' } }
    local QIDPROV = { { 'pc_', 'cyr' }, { 'sky_', 'sky' }, { 'tr_', 'mw' }, { 'ham_', 'ham' }, { 'hf_', 'ham' }, { 'hr_', 'hr' },
        { 'pi_', 'pi' } }
    local LANDPROV = { cyrodiil = 'cyr', skyrim = 'sky', hammerfell = 'ham', ['high rock'] = 'hr', morrowind = 'mw',
        vvardenfell = 'mw', solstheim = 'sol', ['padomaic isles'] = 'pi', ['tamriel rebuilt'] = 'mw', ['project cyrodiil'] = 'cyr',
        ["stros m'kai"] = 'ham', ['chain isles'] = 'ham', markarth = 'sky' }
    local function stripQual(l)
        for _, q in ipairs(QUAL) do
            if sub(l, 1, #q[1] + 1) == q[1] .. ' ' then return sub(l, #q[1] + 2), q[2] end
        end
        return l, nil
    end
    -- "Great House Hlaalu" / "House Hlaalu" / "Cyrodiil Fighters Guild" / "Clan Khulari" -> order-free word key
    local function baseKey(name)
        local l = lower(name or ''):gsub("['\226\128\153]", '')
        l = l:gsub('^%s+', ''):gsub('^the ', ''):gsub('^great house ', 'house ')
        local prov
        l, prov = stripQual(l)
        local w = {}
        for t in l:gmatch('[%w]+') do if t ~= 'of' and t ~= 'the' then w[#w + 1] = t end end
        sort(w)
        return concat(w, ' '), prov
    end
    local valid, byBase = {}, {}
    for fid, f in pairs(facts) do tick()
        if not f.deleted and not f.hidden and f.name and f.name ~= '' and sub(f.name, 1, 1) ~= '<' then
            local key, nprov = baseKey(f.name)
            local prov = nprov
            for _, ip in ipairs(IDPROV) do if sub(fid, 1, #ip[1]) == ip[1] then prov = prov or ip[2]; break end end
            f.key, f.prov = key, prov
            f.vanilla = VANILLA[plugins[f.first].lname] or VANILLA_FACT[fid] or false
            local ln = lower(f.name)
            f.house = sub(ln, 1, 6) == 'house ' or sub(ln, 1, 12) == 'great house ' or nil
            valid[fid] = f
            if key ~= '' then byBase[key] = byBase[key] or {}; insert(byBase[key], f) end
        end
    end
    -- A mod faction with exactly the name of a vanilla faction and no province ("Camonna Tong", cs_camonnatong) is the
    -- same organisation for the player: its quests count for the vanilla faction (one row, not two "Camonna Tong").
    local alias, vanByName = {}, {}
    for fid, f in pairs(valid) do tick() if f.vanilla then vanByName[lower(f.name)] = f end end
    for fid, f in pairs(valid) do tick()
        local v = (not f.vanilla and not f.prov) and vanByName[lower(f.name)] or nil
        if v and v ~= f then alias[fid] = v.id end
    end
    for key, l in pairs(byBase) do tick()
        local keep = {}
        for _, f in ipairs(l) do if not alias[f.id] then keep[#keep + 1] = f end end
        sort(keep, function(a, b) return a.id < b.id end)
        byBase[key] = keep
    end
    -- the province a quest belongs to: its id prefix (pc_ / sky_ / tr_ ...), else where the NPCs who move it on
    -- stand, else the landscape of the plugin's outdoor cells
    local provCache = {}
    local function questProv(lid, o)
        local cached = provCache[lid]
        if cached ~= nil then return cached or nil end
        local r
        for _, q in ipairs(QIDPROV) do if sub(lid, 1, #q[1]) == q[1] then r = q[2]; break end end
        if not r and c.actorLand then
            local votes, best, bn = {}, nil, 0
            for _, st in ipairs(settersOf[lid] or {}) do
                if st.actor then
                    local land = c.actorLand(st.actor)
                    local p = land and LANDPROV[lower(land)]
                    if p then votes[p] = (votes[p] or 0) + 1 end
                end
            end
            for p, n in pairs(votes) do if n > bn or (n == bn and p < best) then best, bn = p, n end end
            r = best
        end
        if not r and o then
            local land = pluginLand[owners[o].plugin]
            r = land and LANDPROV[lower(land)] or nil
        end
        provCache[lid] = r or false
        return r
    end
    local function namePrefix(name)
        local l = lower(name or '')
        local c = find(l, ':', 1, true)
        if not c or c > 48 then
            c = find(l, ' - ', 1, true) or find(l, ' \226\128\147 ', 1, true)
            if not c or c > 48 then return nil end
        end
        return sub(l, 1, c - 1)
    end
    -- companion mods: one NPC speaks most of the lines that move the mod's quests on, the mod has a companion script
    -- (follower share) and at least 3 quests (Dras, Ineone, Sabrina, Fons ...)
    local companionPlugin = {}
    do
        local perPlugin = {}
        for _, own in ipairs(owners) do tick()
            local t = perPlugin[own.plugin]
            if not t then t = { quests = 0, lines = 0, by = {} }; perPlugin[own.plugin] = t end
            t.quests = t.quests + 1
            for _, st in ipairs(settersOf[own.lid] or {}) do
                if st.actor and st.actor ~= '' then t.lines = t.lines + 1; t.by[st.actor] = (t.by[st.actor] or 0) + 1 end
            end
        end
        for pi, t in pairs(perPlugin) do tick()
            local top = 0
            for _, n in pairs(t.by) do if n > top then top = n end end
            local builtin = c.builtinSlug and c.builtinSlug(plugins[pi].lname)
            if not builtin and c.compPlugins and c.compPlugins[pi] and t.quests >= 3 and t.lines >= 10 and top >= 0.6 * t.lines then
                companionPlugin[pi] = true
            end
        end
    end
    -- no faction: category from the quest name, its journal text, the scripts that move it on and the mod's own name
    local function catGuess(lid, qn, sets, plugin)
        local ln, cat = lower(qn), nil
        local bb = ln:gsub('^%s+', '')
        local kw = qkw[lid] or {}
        local hint, compActor = '', false
        local builtin = plugin and c.builtinSlug and c.builtinSlug(plugins[plugin].lname)
        for _, st in ipairs(sets) do
            if st.hints then hint = hint .. st.hints end
            -- a mod quest moved on by a follower NPC (companion script) is a companion quest; not for the big
            -- province projects, where temporary followers are escorts
            if not builtin and st.actor and c.actorCompanion and c.actorCompanion(st.actor) then compActor = true end
        end
        local function has(...) for _, w in ipairs({ ... }) do if find(ln, w, 1, true) then return true end end end
        local title = builtin and '' or lower(plugin and (modTitles[modIndex(plugin)] or plugins[plugin].stem) or '')
        local function titleHas(...) for _, w in ipairs({ ... }) do if find(title, w, 1, true) then return true end end end
        -- strongest first: the quest's own name, then the mod's title ("Wishmaster Clavicus Vile Questline", a vampire
        -- mod), then the journal text and the scripts of the lines that move the quest on
        local head = bb:match('^([^:]*):') or ''          -- "Imperial Bounty: Goliath Crab" -> "imperial bounty"
        local function headWord(w) return find(' ' .. head .. ' ', '[^%w]' .. w .. '[^%w]') ~= nil end
        if sub(ln, 1, 10) == 'main quest' or sub(ln, 1, 14) == 'the main quest' then cat = 'Main Quest'
        elseif ((sub(bb, 1, 6) == 'bounty' or sub(bb, 1, 6) == 'wanted') and not isWordByte(byte(bb, 7)))
            or headWord('bounty') or headWord('wanted') then cat = 'Bounty'
        -- 1. the name
        elseif has('werewolf', 'lycanthrop') then cat = 'Werewolf Quests'
        elseif has('vampir') then cat = 'Vampire Quests'
        elseif qn ~= '' and countDaedra(qn) > 0 then cat = 'Daedric Quests'
        elseif has('escort') then cat = 'Escort Quests'
        elseif has('companion', 'follower') then cat = 'Companion Quests'
        elseif has('deliver', 'courier', 'package', 'parcel', 'letter for', 'letter to', 'missive') then cat = 'Delivery Quests'
        elseif has('treasure', 'buried', 'hidden cache', 'lost cache') then cat = 'Treasure Hunts'
        elseif has('pilgrim', 'shrine') then cat = 'Pilgrimages'
        -- 2. the mod
        elseif titleHas('werewolf') then cat = 'Werewolf Quests'
        elseif titleHas('vampire') and not titleHas('hunter') then cat = 'Vampire Quests'
        elseif title ~= '' and countDaedra(title) > 0 then cat = 'Daedric Quests'
        elseif titleHas('companion', 'follower', 'mercenary') or compActor or (plugin and companionPlugin[plugin]) then
            cat = 'Companion Quests'
        -- 3. the journal text and the scripts
        elseif (kw.wolf or 0) >= 2 or find(hint, 'w', 1, true) then cat = 'Werewolf Quests'
        elseif (kw.vamp or 0) >= 2 then cat = 'Vampire Quests'
        elseif qn ~= '' and (qdae[lid] or 0) >= 4 then cat = 'Daedric Quests'
        elseif find(hint, 'e', 1, true) or ((find(hint, 'f', 1, true) or find(hint, 'c', 1, true)) and (kw.escort or 0) >= 1) then
            cat = 'Escort Quests'
        elseif (kw.deliver or 0) >= 3 then cat = 'Delivery Quests'
        elseif (kw.treasure or 0) >= 2 then cat = 'Treasure Hunts'
        elseif (kw.pilgrim or 0) >= 2 then cat = 'Pilgrimages' end
        return cat
    end
    local used, nInfo = {}, 0
    for o, own in ipairs(owners) do tick()
        local lid = own.lid
        local q = qnameOf[lid]
        local qn = q and q.text or ''
        local score, strong = {}, {}
        local function add(fid, n, st)
            local f = valid[alias[fid] or fid]
            if not f then return false end
            score[f.id] = (score[f.id] or 0) + n
            if st then strong[f.id] = (strong[f.id] or '') .. st end
            return true
        end
        local dn, fn, an, cm, rp = 0, 0, 0, 0, 0
        -- a player-faction filter only counts when at least half of the lines that move the quest on carry it: one
        -- extra branch "if you are in the Navy" does not make a jail-break quest a Navy quest
        local sets = settersOf[lid] or {}
        local dcount = {}
        for _, st in ipairs(sets) do
            if st.dnam ~= '' then local k = lower(st.dnam); dcount[k] = (dcount[k] or 0) + 1 end
        end
        for _, st in ipairs(sets) do
            if dn < 6 and st.dnam ~= '' and dcount[lower(st.dnam)] * 2 >= #sets and add(lower(st.dnam), 3, 'd') then dn = dn + 3 end
            if fn < 3 and st.fnam ~= '' and add(lower(st.fnam), 1) then fn = fn + 1 end
            if an < 2 and st.actor then
                local bb = bases[st.actor]
                if bb and bb.fac and add(lower(bb.fac), 1) then an = an + 1 end
            end
            if cm < 4 and st.fargs then
                for _, a in ipairs(st.fargs) do if add(a, 4, 'j') then cm = cm + 4; break end end
            end
            if rp < 2 and st.frep then
                for _, a in ipairs(st.frep) do if add(a, 2) then rp = rp + 2; break end end
            end
        end
        local np = namePrefix(qn)
        if np then
            local pk = baseKey(np)
            local cands = byBase[pk]
            if not cands and find(pk, ' ', 1, true) then
                -- "Itinerant Priests: ..." -> "Order of Itinerant Priests": every word of the prefix in one faction name
                local best, bestN
                for key, l in pairs(byBase) do
                    local all = true
                    for w in pk:gmatch('%S+') do
                        if not find(' ' .. key .. ' ', ' ' .. w .. ' ', 1, true) then all = false; break end
                    end
                    if all and (not bestN or #key < bestN) then best, bestN = l, #key end
                end
                cands = best
            end
            if cands then
                local pool = {}
                for _, f in ipairs(cands) do if score[f.id] then pool[#pool + 1] = f end end
                if #pool == 0 then pool = cands end
                local pick
                if #pool == 1 then pick = pool[1]
                else
                    local qp = questProv(lid, o)
                    for _, f in ipairs(pool) do if f.prov and f.prov == qp then pick = f; break end end
                    if not pick then for _, f in ipairs(pool) do if not f.prov then pick = f; break end end end
                end
                if pick then add(pick.id, 6, 'n') end
            end
        end
        local top, second = nil, 0
        for fid, n in pairs(score) do
            if not top or n > score[top] or (n == score[top] and fid < top) then
                if top then second = math.max(second, score[top]) end
                top = fid
            else second = math.max(second, n) end
        end
        if top and score[top] >= 4 and strong[top] and score[top] > second then
            -- evidence letters: n = quest name, j = faction command, d = player-faction filter
            local ev = strong[top]
            questInfoLines[#questInfoLines + 1] = lid .. '\tf\t' .. top .. '\t' .. score[top] .. '\t'
                .. (find(ev, 'n', 1, true) and 'n' or '') .. (find(ev, 'j', 1, true) and 'j' or '') .. (find(ev, 'd', 1, true) and 'd' or '')
            used[top] = true
            nInfo = nInfo + 1
        else
            local cat = catGuess(lid, qn, sets, own.plugin)
            if cat then questInfoLines[#questInfoLines + 1] = lid .. '\tc\t' .. cat; nInfo = nInfo + 1 end
        end
    end
    -- vanilla quests (Morrowind / Tribunal / Bloodmoon): no faction guess (Questman's rules know them), category only
    local isOwner = {}
    for _, own in ipairs(owners) do isOwner[own.lid] = true end
    for lid, q in pairs(qnameOf) do tick()
        if not isOwner[lid] then
            local cat = catGuess(lid, q.text or '', settersOf[lid] or {}, nil)
            if cat then questInfoLines[#questInfoLines + 1] = lid .. '\tc\t' .. cat; nInfo = nInfo + 1 end
        end
    end
    -- province of mod quests that their id does not tell (from the landscape of the defining plugin)
    for o, own in ipairs(owners) do tick()
        local qp = questProv(own.lid, o)
        local byId = false
        for _, q in ipairs(QIDPROV) do if sub(own.lid, 1, #q[1]) == q[1] then byId = true; break end end
        if qp and not byId and qp ~= 'mw' then questInfoLines[#questInfoLines + 1] = own.lid .. '\tp\t' .. qp end
    end
    -- labels: the faction's own name; two used factions with the SAME name get told apart (province or mod)
    local byName = {}
    for fid in pairs(used) do tick()
        local f = valid[fid]
        local k = lower(f.name)
        byName[k] = byName[k] or {}; insert(byName[k], f)
    end
    local function emit(f, label, qualified)
        factionLines[#factionLines + 1] = concat({ f.id, san(label), f.house and '1' or '0', f.prov or '', qualified and '1' or '0' }, '\t')
    end
    local emitted = {}
    for _, l in pairs(byName) do tick()
        for _, f in ipairs(l) do
            local label, qualified = f.name, false
            if #l > 1 and not f.vanilla then
                local _, nprov = stripQual(lower(f.name))
                if f.prov and not nprov and PROVNAME[f.prov] then label = PROVNAME[f.prov] .. ' ' .. f.name
                else label = f.name .. ' (' .. (modTitles[modIndex(f.first)] or plugins[f.first].stem) .. ')' end
                qualified = true
            end
            emit(f, label, qualified); emitted[f.id] = true
        end
    end
    -- province twins of the vanilla factions, for quests the id rules gave a vanilla faction ("Fighters Guild" in a
    -- Project Cyrodiil quest -> T_Cyr_FightersGuild): vanilla id <TAB> = <TAB> province <TAB> twin id
    for _, l in pairs(byBase) do tick()
        local van
        for _, f in ipairs(l) do if f.vanilla then van = f; break end end
        if van then
            for _, f in ipairs(l) do
                if f ~= van and f.prov then
                    factionLines[#factionLines + 1] = van.id .. '\t=\t' .. f.prov .. '\t' .. f.id
                    if not emitted[f.id] then emit(f, f.name, false); emitted[f.id] = true end
                end
            end
        end
    end
    sort(questInfoLines); sort(factionLines)
    return questInfoLines, factionLines, nInfo
end

function M.run(opts)
    local GEO, placeTitle = M.GEO, M.placeTitle      -- (locals: M.run is at the upvalue limit)
    local cfg = opts.config or {}
    local tick = opts.tick or function() end
    local progress = opts.progress or function() end
    local hostileFight = cfg.hostileFight or 90
    local landMap = M.parseKV(cfg.landscapes)
    local regList = M.parseKV(cfg.regions)
    local renames = M.parseKV(cfg.renames)
    local catOv = M.parseKV(cfg.categories)
    local incl, excl = M.parseList(cfg.itemsInclude), M.parseList(cfg.itemsExclude)
    local prettify = opts.prettify ~= false

    -- ---- plugins
    local plugins = {}
    local totalBytes = 0
    for _, name in ipairs(opts.plugins or {}) do
        local stem = name:gsub('%.[^%.]*$', '')
        plugins[#plugins + 1] = { name = name, lname = lower(name), stem = stem, masters = {}, cells = {}, size = 0 }
    end
    for _, p in ipairs(opts.sizes or {}) do totalBytes = totalBytes + p end
    if totalBytes <= 0 then totalBytes = 1 end
    local doneBytes, totalCellBytes, nrec = 0, 0, 0
    local function report(phase, frac) progress(frac, phase) end

    -- ---- model
    local bases, baseList = {}, {}          -- lid -> base ; creation order
    local cellMap, cells = {}, {}           -- key -> index ; cells[i]
    local refMap = {}                       -- ref key -> index
    local rBase, rCell = {}, {}             -- dense: base record (or false), cell index
    local rDel, rDoor = {}, {}              -- sparse: deleted refs, doors { x, y, dnam }
    local nrefs = 0
    local rewards = {}                      -- { item, how }
    local placedIds, talkIds = {}, {}
    local regions = {}                      -- { id, name, plugin }
    local clsMap, raceMap, spelMap = {}, {}, {}
    local areas, areaMap, areaByName = {}, {}, {}   -- areaByName: lower-case name -> non-wild area indices
    local landNames, landIdx = {}, {}
    -- quest sources
    local jdefs, qnames, qdae, setters = {}, {}, {}, {}
    local qkw = {}                          -- Questman Suite: lid -> { keyword group -> journal entries }
    local facts = {}                        -- Questman Suite: lower FACT id -> { id, name, hidden, deleted, first, last }
    local compScripts = {}                  -- Questman Suite: lower script id -> true when it has a "companion" variable
    local compPlugins = {}                  -- Questman Suite: plugin index -> true when it has such a script

    local function landId(n)
        local i = landIdx[n]
        if i then return i end
        landNames[#landNames + 1] = n
        landIdx[n] = #landNames
        return #landNames
    end
    local function isVanillaLand(l) return l ~= nil and (landNames[l] == 'Vvardenfell' or landNames[l] == 'Solstheim') end
    local function pluginLand(pi)
        if not pi then return nil end
        local pl = plugins[pi]
        local stem = lower(pl.stem)
        for _, kv in ipairs(landMap) do if kv.key == pl.lname or kv.key == stem then return kv.val end end
        local ln = pl.lname
        if ln == 'morrowind.esm' then return 'Vvardenfell' end
        if ln == 'bloodmoon.esm' then return 'Solstheim' end
        if ln == 'tr_mainland.esm' or ln == 'tr_preview.esm' then return 'Tamriel Rebuilt' end
        if ln == 'cyrodiil_main.esm' or ln == 'cyr_main.esm' then return 'Project Cyrodiil' end
        if ln == 'sky_main.esm' then return 'Skyrim' end
        return nil
    end
    local function pluginLandExplicit(pi)
        if not pi then return false end
        local pl = plugins[pi]
        local stem = lower(pl.stem)
        for _, kv in ipairs(landMap) do if kv.key == pl.lname or kv.key == stem then return true end end
        return false
    end

    local function baseSlot(lid, pi, ty)
        local b = bases[lid]
        if not b then
            b = { id = lid, first = pi, cells = NONE, nrefs = 0 }
            bases[lid] = b
            baseList[#baseList + 1] = b
        else          -- a later record replaces the earlier one (keeps the FIRST plugin as origin)
            b.inv, b.name, b.race, b.cls, b.fac, b.deleted, b.value, b.ench, b.scroll = nil, nil, nil, nil, nil, nil, nil, nil, nil
            b.fight, b.level, b.flags, b.services, b.ntravel, b.skills, b.autocalc, b.travel, b.spells = nil, nil, nil, nil, nil, nil, nil, nil, nil
        end
        b.type, b.last = ty, pi
        return b
    end
    local function cellSlot(key, pi)
        local i = cellMap[key]
        if not i then
            cells[#cells + 1] = { key = key, first = pi, doors = {} }
            i = #cells
            cellMap[key] = i
        end
        return i
    end

    -- "additem <id>" in a dialogue result / script = a reward;  "PlaceAtPC / PlaceAtMe <id>" = placed by a script
    local function scanAddItem(sc, how)
        local l = lower(sc)
        local p = 1
        while true do
            local a = find(l, 'additem', p, true)
            if not a then break end
            local r = sc:match('^[%s,]*()', a + 7)
            if sub(sc, r, r) == '"' then r = r + 1 end
            local id = sc:match('^[^%s",]+', r)
            if id then rewards[#rewards + 1] = { item = lower(id), how = how }; p = r + #id else p = a + 7 end
        end
    end
    local function scanPlace(sc)
        local l = lower(sc)
        local p = 1
        while true do
            local a = find(l, 'placeat', p, true)
            if not a then break end
            local r = sc:match('^%a*()', a + 7)
            r = sc:match('^[%s,]*()', r)
            local id
            if sub(sc, r, r) == '"' then
                r = r + 1
                local q = find(sc, '"', r, true)
                id = q and sub(sc, r, q - 1) or sub(sc, r)
            else
                id = sc:match('^[^%s,]*', r)
            end
            if id and id ~= '' then placedIds[#placedIds + 1] = lower(id); p = r + #id else p = a + 7 end
        end
    end
    -- Questman Suite: "<id>"->PositionCell x, y, z, r, "<cell>" = a script moves that NPC there (quest NPCs who wait in a
    -- holding cell until their quest starts); a bare PositionCell moves whoever runs the script; player->PositionCell
    -- sends the player to a place (a pocket realm, a dream): a real place, never a developer test cell
    local moveTo, localMove, playerDest = {}, {}, {}
    local function scanMove(sc, scriptName)
        if not find(lower(sc), 'positioncell', 1, true) then return end
        for line in string.gmatch(sc .. '\n', '([^\r\n]*)[\r\n]') do
            local ll = lower(line)
            local a = find(ll, 'positioncell', 1, true)
            local cmt = find(ll, ';', 1, true)
            if a and (not cmt or cmt > a) then
                local rest = sub(line, a + 12)
                local cell
                for q in string.gmatch(rest, '"([^"]*)"') do cell = q end
                if not cell then cell = rest:match('([^%s,]+)%s*$') end
                local x, y = rest:match('^[%s,]*(%-?[%d%.]+)[%s,]+(%-?[%d%.]+)')
                if cell and cell ~= '' then
                    local mv = { cell = cell, x = tonumber(x), y = tonumber(y) }
                    local who = trim(sub(line, 1, a - 1))
                    local tgt = who:match('^(.-)%->$')
                    local list
                    if tgt then
                        tgt = lower(trim(tgt)):gsub('^"(.*)"$', '%1')
                        if tgt == 'player' then playerDest[lower(cell)] = true
                        elseif tgt ~= '' then list = moveTo[tgt]; if not list then list = {}; moveTo[tgt] = list end end
                    elseif who == '' and scriptName and scriptName ~= '' then
                        local k = lower(scriptName)
                        list = localMove[k]; if not list then list = {}; localMove[k] = list end
                    end
                    if list and #list < 6 then list[#list + 1] = mv end
                end
            end
        end
    end
    local function scanJournalScript(sc, pi, dnam, fnam, actor)
        local l = lower(sc)
        local cached, scFac, note, bare, fargs, frep, hints = false, nil, nil, false, nil, nil, nil
        local p = 1
        while true do
            local a = find(l, 'journal', p, true)
            if not a then break end
            local r = sc:match('^%s*()', a + 7)
            if sub(sc, r, r) == ',' then r = r + 1 end
            r = sc:match('^%s*()', r)
            if sub(sc, r, r) == '"' then r = r + 1 end
            local id = sc:match('^[^%s",]+', r)
            if not id then p = a + 1
            else
                local after = r + #id
                if sub(sc, after, after) == '"' then after = after + 1 end
                after = sc:match('^%s*()', after)
                if sub(sc, after, after) == ',' then after = after + 1 end
                after = sc:match('^%s*()', after)
                if sc:match('^%d', after) then
                    if not cached then scFac, note = scriptFaction(sc); bare = scriptBare(sc); fargs, frep = M.scriptFactionArgs(sc); hints = M.scriptHints(sc); cached = true end
                    setters[#setters + 1] = { lid = lower(id), dnam = dnam, fnam = fnam, scFac = scFac, note = note, bare = bare, plugin = pi,
                                              fargs = fargs, frep = frep, actor = actor, hints = hints }
                    p = after
                else
                    p = a + 1
                end
            end
        end
    end

    -- ------------------------------------------------------------------------------------------- pass 1: records
    local function rawId(b, d, len)       -- NPCS / NPCO ids: raw bytes up to the first zero, lower case
        local s = sub(b, d, d + len - 1)
        local z = find(s, '\0', 1, true)
        if z then s = sub(s, 1, z - 1) end
        return lower(s)
    end

    local function pass1(pi)
        local pl = plugins[pi]
        local fh = opts.open(pl.name)
        if not fh then return false end
        local r = E.reader(fh)
        if not r:fill(16) or sub(r.buf, r.pos, r.pos + 3) ~= 'TES3' then fh:close(); return false end
        local hsize = u32(r.buf, r.pos + 4)
        if not r:fill(16 + hsize) then fh:close(); return false end
        do
            local b, p = r.buf, r.pos + 16
            local e = p + hsize
            while p + 8 <= e do
                local nm, sz = u32(b, p), u32(b, p + 4)
                local d = p + 8
                if d + sz > e then sz = e - d end
                if nm == T.MAST then pl.masters[#pl.masters + 1] = cstr(b, d, sz) end
                p = d + sz
            end
        end
        r:skip(16 + hsize)
        local dialName, dialOk = nil, false          -- QuestWorld's view of the current DIAL
        local curId, curType = nil, -2               -- QuestSources' view
        local lastBytes = r:tell()
        while r:fill(16) do
            local b, p = r.buf, r.pos
            local rt, size = u32(b, p), u32(b, p + 4)
            local ty, other = BASE_TYPE[rt], OTHER[rt]
            if rt == T.CELL then
                pl.cells[#pl.cells + 1] = r:tell()
                totalCellBytes = totalCellBytes + 16 + size
                r:skip(16 + size)
            elseif not ty and not other then
                r:skip(16 + size)
            else
                if not r:fill(16 + size) then break end
                b = r.buf
                local s = r.pos + 16
                local e = s + size
                if other == 'dial' then
                    local did, dtype, del = nil, -2, false
                    local sp = s
                    while sp + 8 <= e do
                        local nm, sz = u32(b, sp), u32(b, sp + 4)
                        local d = sp + 8
                        if d + sz > e then sz = e - d end
                        if nm == T.NAME then did = cstr(b, d, sz)
                        elseif nm == T.DATA and sz > 0 then dtype = byte(b, d)
                        elseif nm == T.DELE then del = true; dtype = -1 end
                        sp = d + sz
                    end
                    dialName, dialOk = did, not del
                    curId, curType = did, dtype
                    if did and dtype == 4 then jdefs[#jdefs + 1] = { lid = lower(did), disp = did, plugin = pi } end
                elseif other == 'info' then
                    local text, script, dnam, fnam, qstn, onam = nil, nil, nil, nil, false, nil
                    local sp = s
                    while sp + 8 <= e do
                        local nm, sz = u32(b, sp), u32(b, sp + 4)
                        local d = sp + 8
                        if d + sz > e then sz = e - d end
                        if nm == T.NAME then text = cstr(b, d, sz > 65536 and 65536 or sz)
                        elseif nm == T.BNAM then script = cstr(b, d, sz)
                        elseif nm == T.DNAM then dnam = cstr(b, d, sz)
                        elseif nm == T.FNAM then fnam = cstr(b, d, sz)
                        elseif nm == T.ONAM then onam = lower(cstr(b, d, sz)); if dialOk then talkIds[#talkIds + 1] = onam end
                        elseif nm == T.QSTN then qstn = true end
                        sp = d + sz
                    end
                    if dialOk and script and script ~= '' then
                        scanAddItem(script, 'Given in dialogue "' .. (dialName or '?') .. '"')
                        scanPlace(script)
                        scanMove(script, nil)
                    end
                    if curId and curType ~= -2 and curType ~= -1 then
                        if curType == 4 then
                            local lid = lower(curId)
                            local jk = lid .. '\0' .. pi           -- journal entries this plugin writes for the quest
                            qkw[jk] = (qkw[jk] or 0) + 1
                            if qstn and text and text ~= '' then qnames[#qnames + 1] = { lid = lid, text = text, plugin = pi }
                            elseif text and text ~= '' then
                                local n = countDaedra(text)
                                if n > 0 then qdae[lid] = (qdae[lid] or 0) + n end
                                local kw = qkw[lid]
                                if not kw then kw = {}; qkw[lid] = kw end
                                M.journalKeywords(text, kw)
                            end
                        elseif script and script ~= '' and find(lower(script), 'journal', 1, true) then
                            scanJournalScript(script, pi, dnam or '', fnam or '', onam)
                        end
                    end
                elseif other == 'scpt' then
                    local name, text
                    local sp = s
                    while sp + 8 <= e do
                        local nm, sz = u32(b, sp), u32(b, sp + 4)
                        local d = sp + 8
                        if d + sz > e then sz = e - d end
                        if nm == T.SCHD and sz >= 32 then name = cstr(b, d, 32)
                        elseif nm == T.SCTX then text = cstr(b, d, sz) end
                        sp = d + sz
                    end
                    if text and text ~= '' then
                        scanAddItem(text, 'Given by script ' .. (name or '?'))
                        scanPlace(text)
                        scanMove(text, name)
                        -- Questman Suite: a "companion" variable = a follower NPC's script (companion share)
                        if name and find(lower(text), 'companion', 1, true) then compScripts[lower(name)] = true; compPlugins[pi] = true end
                    end
                elseif other == 'regn' then
                    local id, nm2
                    local sp = s
                    while sp + 8 <= e do
                        local nm, sz = u32(b, sp), u32(b, sp + 4)
                        local d = sp + 8
                        if d + sz > e then sz = e - d end
                        if nm == T.NAME then id = lower(cstr(b, d, sz)) elseif nm == T.FNAM then nm2 = cstr(b, d, sz) end
                        sp = d + sz
                    end
                    if id then regions[#regions + 1] = { id = id, name = nm2 or id, plugin = pi } end
                elseif other == 'fact' then   -- Questman Suite: factions (id, display name, hidden-from-player flag)
                    local fid, fname, fdel, fflags = nil, nil, false, 0
                    local sp = s
                    while sp + 8 <= e do
                        local nm, sz = u32(b, sp), u32(b, sp + 4)
                        local d = sp + 8
                        if d + sz > e then sz = e - d end
                        if nm == T.NAME then fid = lower(cstr(b, d, sz))
                        elseif nm == T.FNAM then fname = cstr(b, d, sz)
                        elseif nm == T.FADT and sz >= 240 then fflags = u32(b, d + 236)
                        elseif nm == T.DELE then fdel = true end
                        sp = d + sz
                    end
                    if fid then
                        local f = facts[fid]
                        if not f then f = { id = fid, first = pi }; facts[fid] = f end
                        f.name, f.hidden, f.deleted, f.last = fname or f.name, fflags % 2 == 1, fdel, pi
                    end
                elseif other then          -- clas / race / spel
                    local cid, cname, cdel = nil, nil, false
                    local cl = { spec = 0, major = {}, minor = {} }
                    local ra = { sk = { -1, -1, -1, -1, -1, -1, -1 }, bonus = { 0, 0, 0, 0, 0, 0, 0 } }
                    local sp = s
                    while sp + 8 <= e do
                        local nm, sz = u32(b, sp), u32(b, sp + 4)
                        local d = sp + 8
                        if d + sz > e then sz = e - d end
                        if nm == T.NAME then cid = lower(cstr(b, d, sz))
                        elseif nm == T.FNAM then cname = cstr(b, d, sz)
                        elseif nm == T.DELE then cdel = true
                        elseif other == 'clas' and nm == T.CLDT and sz >= 60 then
                            cl.spec = i32(b, d + 8)
                            for k = 0, 4 do cl.minor[k + 1] = i32(b, d + 12 + k * 8); cl.major[k + 1] = i32(b, d + 16 + k * 8) end
                        elseif other == 'race' and nm == T.RADT and sz >= 56 then
                            for k = 0, 6 do ra.sk[k + 1] = i32(b, d + k * 8); ra.bonus[k + 1] = i32(b, d + 4 + k * 8) end
                        end
                        sp = d + sz
                    end
                    if cid and not cdel then
                        if other == 'clas' then cl.id, cl.name = cid, cname; clsMap[cid] = cl
                        elseif other == 'race' then ra.id = cid; raceMap[cid] = ra
                        else spelMap[cid] = { id = cid, name = cname } end
                    end
                else                      -- a base record
                    local id, name, race, cls, fac, del, scri
                    local fight, level, flags, services, ntravel, value, ench, scroll = 0, 0, 0, 0, 0, 0, false, 0
                    local inv, lev, trav, spl, skl
                    local sp = s
                    while sp + 8 <= e do
                        local nm, sz = u32(b, sp), u32(b, sp + 4)
                        local d = sp + 8
                        if d + sz > e then sz = e - d end
                        if nm == T.NAME then id = lower(cstr(b, d, sz))
                        elseif nm == T.FNAM then name = cstr(b, d, sz)
                        elseif nm == T.DELE then del = true
                        elseif ty == TY_NPC then
                            if nm == T.RNAM then race = cstr(b, d, sz)
                            elseif nm == T.CNAM then cls = cstr(b, d, sz)
                            elseif nm == T.ANAM then fac = cstr(b, d, sz)
                            elseif nm == T.SCRI then scri = lower(cstr(b, d, sz))
                            elseif nm == T.NPDT and sz >= 2 then
                                level = u16(b, d)
                                if sz >= 52 then skl = { byte(b, d + 10, d + 36) } end
                            elseif nm == T.FLAG and sz >= 4 then flags = u32(b, d)
                            elseif nm == T.AIDT and sz >= 12 then fight = byte(b, d + 2); services = u32(b, d + 8)
                            elseif nm == T.DODT then ntravel = ntravel + 1
                            elseif nm == T.DNAM and ntravel > 0 then trav = trav or {}; trav[#trav + 1] = cstr(b, d, sz)
                            elseif nm == T.NPCS and sz >= 1 then spl = spl or {}; spl[#spl + 1] = rawId(b, d, sz > 32 and 32 or sz)
                            elseif nm == T.NPCO and sz >= 36 then inv = inv or {}; inv[#inv + 1] = rawId(b, d + 4, 32) end
                        elseif ty == TY_CONT then
                            if nm == T.NPCO and sz >= 36 and i32(b, d) >= 0 then inv = inv or {}; inv[#inv + 1] = rawId(b, d + 4, 32) end
                        elseif ty == TY_LEVI then
                            if nm == T.INAM then lev = lev or {}; lev[#lev + 1] = lower(cstr(b, d, sz)) end
                        else
                            if nm == T.ENAM and sz > 0 and byte(b, d) ~= 0 then ench = true
                            elseif ty == TY_WEAP and nm == T.WPDT and sz >= 8 then value = i32(b, d + 4)
                            elseif ty == TY_ARMO and nm == T.AODT and sz >= 12 then value = i32(b, d + 8)
                            elseif ty == TY_CLOT and nm == T.CTDT and sz >= 10 then value = u16(b, d + 8)
                            elseif ty == TY_BOOK and nm == T.BKDT and sz >= 12 then value = i32(b, d + 4); scroll = i32(b, d + 8)
                            elseif (ty == TY_MISC and nm == T.MCDT) or (ty == TY_ALCH and nm == T.ALDT) then
                                if sz >= 8 then value = i32(b, d + 4) end
                            end
                        end
                        sp = d + sz
                    end
                    if id then
                        if ty == TY_LEVI then
                            for _, li in ipairs(lev or {}) do
                                local bb = bases[li]
                                if bb then bb.inlev = true
                                else
                                    bb = { id = li, inlev = true, cells = NONE, nrefs = 0 }
                                    bases[li] = bb
                                    baseList[#baseList + 1] = bb
                                end
                            end
                        else
                            local bb = baseSlot(id, pi, ty)
                            if bb.first == nil then bb.first = pi end    -- placeholder created by a leveled list
                            bb.name, bb.deleted, bb.inv = name, del or nil, inv
                            if ty == TY_NPC then
                                bb.race, bb.cls, bb.fac, bb.script = race, cls, fac, scri
                                bb.fight, bb.level, bb.flags, bb.services, bb.ntravel = fight, level, flags, services, ntravel
                                bb.skills, bb.autocalc, bb.travel, bb.spells = skl, has(flags, 0x10), trav, spl
                            elseif ty ~= TY_CONT then
                                bb.value, bb.ench, bb.scroll = value, ench or nil, scroll
                            end
                        end
                    end
                end
                r:skip(16 + size)
            end
            tick()
            nrec = nrec + 1
            if nrec % 512 == 0 then
                local now = r:tell()
                doneBytes = doneBytes + (now - lastBytes)
                lastBytes = now
                report('records', 0.45 * math.min(1, doneBytes / totalBytes))
            end
        end
        doneBytes = doneBytes + (r:tell() - lastBytes)
        fh:close()
        return true
    end

    -- ------------------------------------------------------------------------------------------- pass 2: cells
    local function flushRef(pi, ci, rkey, baseId, rdel, hasDodt, dx, dy, dnam, moved, mgx, mgy)
        local base = baseId and bases[baseId] or nil
        local target = ci
        if moved then
            local k = 'e:' .. mgx .. ',' .. mgy
            local had = cellMap[k]
            target = cellSlot(k, pi)
            if not had then cells[target].gx = mgx; cells[target].gy = mgy end
        end
        if not rdel then local tc = cells[target]; tc.nref = (tc.nref or 0) + 1 end   -- Questman Suite 1.1: how much is in the cell
        local want = hasDodt or (base ~= nil and (base.type == TY_NPC or isItem(base.type) or base.type == TY_CONT))
        local ex = refMap[rkey]
        if ex then
            local old = rBase[ex]
            if base and old and old ~= base and old.type == TY_NPC then     -- a mod swaps this NPC for another record
                old.lastcell1 = rCell[ex]; old.swapped = true
            end
            rCell[ex] = target
            rDel[ex] = rdel or nil
            if base then rBase[ex] = base end
            if hasDodt then rDoor[ex] = { dx, dy, dnam } end
        elseif want and not rdel then
            nrefs = nrefs + 1
            local i = nrefs
            refMap[rkey] = i
            rBase[i] = base or false
            rCell[i] = target
            if hasDodt then rDoor[i] = { dx, dy, dnam } end
        end
    end

    local function pass2(pi, mast)
        local pl = plugins[pi]
        if #pl.cells == 0 then return end
        local fh = opts.open(pl.name)
        if not fh then return end
        local r = E.reader(fh)
        for _, off in ipairs(pl.cells) do
            local inBuf = off >= r.base and off < r.base + #r.buf
            if inBuf then r.pos = off - r.base + 1 else r:seekTo(off) end
            if not r:fill(16) then break end
            local size = u32(r.buf, r.pos + 4)
            if not r:fill(16 + size) then break end
            local b = r.buf
            local s = r.pos + 16
            local e = s + size
            local sp = s
            local cname, region, cflags, gx, gy, cdel = nil, nil, 0, 0, 0, false
            local pm, pmx, pmy, pmRef = false, 0, 0, 0
            while sp + 8 <= e do
                local nm, sz = u32(b, sp), u32(b, sp + 4)
                if nm == T.FRMR then break end
                local d = sp + 8
                if d + sz > e then sz = e - d end
                if nm == T.NAME then cname = cstr(b, d, sz)
                elseif nm == T.DATA and sz >= 12 then cflags = u32(b, d); gx = i32(b, d + 4); gy = i32(b, d + 8)
                elseif nm == T.RGNN then region = lower(cstr(b, d, sz))
                elseif nm == T.DELE then cdel = true
                elseif nm == T.MVRF and sz >= 4 then pm = true; pmRef = u32(b, d) % 16777216
                elseif nm == T.CNDT and sz >= 8 and pm then pmx = i32(b, d); pmy = i32(b, d + 4) end
                sp = d + sz
            end
            local interior = cflags % 2 == 1
            local ci
            if interior then
                if cname and cname ~= '' then
                    ci = cellSlot('i:' .. lower(cname), pi)
                    local c = cells[ci]
                    c.interior = true; c.name = cname; c.deleted = cdel
                end
            else
                ci = cellSlot('e:' .. gx .. ',' .. gy, pi)
                local c = cells[ci]
                c.interior = false; c.gx = gx; c.gy = gy; c.deleted = cdel
                local ln = pluginLand(pi)
                if ln and ln ~= 'Vvardenfell' and ln ~= 'Solstheim' then c.touch = landId(ln) end
                if cname and cname ~= '' then c.name = cname end
                if region and region ~= '' then c.region = region end
            end
            if ci then
                -- references. RefNum high byte: 0 = created by THIS plugin, k = reference of master k (1-based)
                local inRef, skipRef, rkey = false, false, 0
                local baseId, rdel, hasDodt, dx, dy, dnam, moved, mgx, mgy = nil, false, false, 0, 0, nil, false, 0, 0
                local function flush()
                    if inRef and not skipRef then flushRef(pi, ci, rkey, baseId, rdel, hasDodt, dx, dy, dnam, moved, mgx, mgy) end
                    inRef, skipRef, baseId, rdel, hasDodt, dx, dy, dnam, moved = false, false, nil, false, false, 0, 0, nil, false
                end
                while sp + 8 <= e do
                    local nm, sz = u32(b, sp), u32(b, sp + 4)
                    local d = sp + 8
                    if d + sz > e then sz = e - d end
                    if nm == T.FRMR and sz >= 4 then
                        flush()
                        local rn = u32(b, d)
                        local hb, low = floor(rn / 16777216), rn % 16777216
                        local origin = pi
                        if hb >= 1 and hb <= #pl.masters then
                            origin = mast[hb]
                            if not origin then skipRef = true end     -- master not in the load order: the game ignores it
                        end
                        rkey = (origin or pi) * 16777216 + low
                        inRef = true
                        if pm and pmRef == low then moved = true; mgx = pmx; mgy = pmy end
                        pm = false
                    elseif nm == T.MVRF and sz >= 4 then pm = true; pmRef = u32(b, d) % 16777216
                    elseif nm == T.CNDT and sz >= 8 and pm then pmx = i32(b, d); pmy = i32(b, d + 4)
                    elseif inRef then
                        if nm == T.NAME then baseId = lower(cstr(b, d, sz))
                        elseif nm == T.DELE then rdel = true
                        elseif nm == T.DODT and sz >= 8 then hasDodt = true; dx = f32(b, d); dy = f32(b, d + 4)
                        elseif nm == T.DNAM then dnam = cstr(b, d, sz) end
                    end
                    sp = d + sz
                    tick()
                end
                flush()
            end
            doneBytes = doneBytes + 16 + size
            report('cells', 0.45 + 0.45 * math.min(1, doneBytes / math.max(1, totalCellBytes)))
            tick()
        end
        fh:close()
    end

    -- ------------------------------------------------------------------------------------------- read everything
    local readable = {}
    for pi = 1, #plugins do
        local ok = pass1(pi)
        plugins[pi].skip = not ok
        readable[#readable + 1] = ok and plugins[pi].name or nil
    end
    for _, id in ipairs(talkIds) do local b = bases[id]; if b then b.talks = true end end
    doneBytes = 0
    for pi = 1, #plugins do
        local pl = plugins[pi]
        if not pl.skip then
            local mast = {}
            for m, mn in ipairs(pl.masters) do
                local ln = lower(mn)
                for j = #plugins, 1, -1 do
                    if not plugins[j].skip and plugins[j].lname == ln then mast[m] = j; break end
                end
            end
            pass2(pi, mast)
        end
    end
    report('places', 0.9)

    for i = 1, nrefs do tick()
        if not rDel[i] then
            if rDoor[i] then local c = cells[rCell[i]]; c.doors[#c.doors + 1] = i end
            local b = rBase[i]
            if b then
                b.nrefs = b.nrefs + 1
                if b.cells == NONE then b.cells = {} end
                b.cells[#b.cells + 1] = rCell[i]
            end
        end
    end
    for i = 1, nrefs do tick()      -- where a removed NPC used to stand
        local b = rBase[i]
        if rDel[i] and b and b.type == TY_NPC then b.lastcell1 = rCell[i] end
    end
    for _, id in ipairs(placedIds) do local b = bases[id]; if b then b.scripted = true end end
    tick()

    -- ------------------------------------------------------------------------------------------- mods (titles)
    local modTitles, modIdx = {}, {}
    local modOf = {}
    local function modIndex(pi)
        if not pi then return 0 end
        if modOf[pi] ~= nil then return modOf[pi] end
        local pl = plugins[pi]
        local ln = pl.lname
        local title
        if VANILLA[ln] then modOf[pi] = 0; return 0 end
        if ln == 'tr_mainland.esm' or ln == 'tr_preview.esm' then title = 'Tamriel Rebuilt'
        elseif ln == 'tamriel_data.esm' then title = 'Tamriel Data'
        elseif ln == 'cyrodiil_main.esm' or ln == 'cyr_main.esm' then title = 'Project Cyrodiil'
        elseif ln == 'sky_main.esm' then title = 'Skyrim: Home of the Nords'
        else
            title = kvGet(renames, ln) or kvGet(renames, lower(pl.stem))
            if not title then
                title = prettify and M.prettyTitle(pl.stem) or pl.stem
            end
        end
        local i = modIdx[title]
        if not i then modTitles[#modTitles + 1] = title; i = #modTitles; modIdx[title] = i end
        modOf[pi] = i
        return i
    end

    -- ------------------------------------------------------------------------------------------- places tree
    local function regLookup(lname, settle)
        local k = settle and ('@' .. lname) or lname
        return kvGet(regList, k)
    end
    local function regionName(rid)
        if not rid then return nil end
        for i = #regions, 1, -1 do if regions[i].id == rid then return regions[i].name end end
        -- no REGN record: Title Case the id (a-z after a space or at the start)
        local out, up = {}, true
        for ch in rid:gsub('_', ' '):gmatch('.') do
            if up and ch:match('%l') then ch = ch:upper() end
            up = ch == ' '
            out[#out + 1] = ch
        end
        return concat(out)
    end
    local function regionOwner(rid)
        for _, rg in ipairs(regions) do
            if rg.id == rid then local l = pluginLand(rg.plugin); return l and landId(l) or nil end
        end
        return nil
    end
    local regionLikeName
    local function areaId(name, region, wild, land, prov, dist)
        local key = wild and (tostring(land) .. '|' .. (region or '') .. '|' .. (dist or '') .. '|~' .. name) or (tostring(land) .. '|' .. name)
        local i = areaMap[key]
        if i then
            local a = areas[i]
            if a.prov == nil and prov ~= nil then a.prov, a.dist = prov, dist end
            return i
        end
        areas[#areas + 1] = { name = name, region = region or name, wild = wild, land = land, prov = prov, dist = dist }
        areaMap[key] = #areas
        if not wild then
            local ln = lower(name)
            local l = areaByName[ln]
            if not l then l = {}; areaByName[ln] = l end
            l[#l + 1] = #areas
        end
        return #areas
    end
    local function extCellAt(gx, gy)
        if gx == 0 then gx = 0 end          -- no "-0" in the key
        if gy == 0 then gy = 0 end
        return cellMap['e:' .. gx .. ',' .. gy]
    end

    local allow, allowAny = {}, {}
    local function assignLands()
        for _, c in ipairs(cells) do tick()
            if not c.interior then
                local n = pluginLand(c.first)
                if n then c.land = landId(n); c.lk = true end
            end
        end
        -- a vanilla outdoor cell whose region belongs to Tamriel Rebuilt / Project Cyrodiil / Skyrim lies on THEIR landmass
        for _, c in ipairs(cells) do tick()
            if not c.interior and c.region then
                if c.land == nil or isVanillaLand(c.land) then
                    local ow = regionOwner(c.region)
                    if ow and not isVanillaLand(ow) then c.land = ow; c.lk = true end
                end
            end
        end
        -- a vanilla-island cell that a big landscape mod also edits is that mod's land only when the cells around it are the mod's
        do
            local nl = {}
            for ci, c in ipairs(cells) do tick()
                if not c.interior and c.touch and isVanillaLand(c.land) then
                    local nv, nt = 0, 0
                    for dx = -3, 3 do
                        for dy = -3, 3 do
                            if dx ~= 0 or dy ~= 0 then
                                local ni = extCellAt(c.gx + dx, c.gy + dy)
                                if ni and cells[ni].lk then
                                    if cells[ni].land == c.touch then nt = nt + 1
                                    elseif isVanillaLand(cells[ni].land) then nv = nv + 1 end
                                end
                            end
                        end
                    end
                    if nt > nv then nl[ci] = c.touch end
                end
            end
            for ci, l in pairs(nl) do cells[ci].land = l end
        end
        -- regions named in the regions list: a vanilla-island cell in one of those regions lies in that landscape
        for _, c in ipairs(cells) do tick()
            if not c.interior and c.region and isVanillaLand(c.land) then
                local rn = lower(cleanName(stripRegion(regionName(c.region))))
                local L = regLookup(rn, false)
                if L and L ~= 'Vvardenfell' and L ~= 'Solstheim' then c.land = landId(L); c.lk = true end
            end
        end
        for _, c in ipairs(cells) do tick()
            if not c.interior and c.land == nil then
                local found
                -- rings of radius 1..16, only the ring's own cells (same order as a full-square scan: dx, then dy)
                for rr = 1, 16 do tick()
                    for dx = -rr, rr do
                        local step = (dx == -rr or dx == rr) and 1 or 2 * rr
                        for dy = -rr, rr, step do
                            local ni = extCellAt(c.gx + dx, c.gy + dy)
                            if ni and cells[ni].lk then found = cells[ni].land; break end
                        end
                        if found then break end
                    end
                    if found then break end
                end
                if found then c.land = found
                else
                    local stem = c.first and plugins[c.first].stem or 'Other'
                    c.land = landId(cleanName(stem))
                end
            end
        end
        -- which landscapes may a plugin's rooms belong to: the ones its own outdoor cells are in
        for _, c in ipairs(cells) do tick()
            if not c.interior and c.first then
                allow[c.first] = allow[c.first] or {}
                allow[c.first][c.land] = true
                allowAny[c.first] = true
            end
        end
    end
    local function extRegion(ci)
        local c = cells[ci]
        if c.regname then return c.regname end
        local rid = c.region
        if rid then local ow = regionOwner(rid); if ow and ow ~= c.land then rid = nil end end
        local rr = 1
        while rr <= 40 and not rid do
            for dx = -rr, rr do
                for dy = -rr, rr do
                    if math.abs(dx) == rr or math.abs(dy) == rr then
                        local ni = extCellAt(c.gx + dx, c.gy + dy)
                        if ni and cells[ni].region and cells[ni].land == c.land then
                            local ow = regionOwner(cells[ni].region)
                            if not (ow and ow ~= c.land) then rid = cells[ni].region; break end
                        end
                    end
                end
                if rid then break end
            end
            rr = rr + 1
        end
        if not rid then rid = c.region end
        if not rid then c.regname = 'Uncharted'; return c.regname end
        c.regname = cleanName(stripRegion(regionName(rid)))
        return c.regname
    end
    local function cityOfExterior(c)
        local pre = commaPrefix(c.name)
        if pre then
            local t = cleanName(pre)
            -- "Solstheim, Castle Karstaag": the landmass is no place; the part after it is (Questman Suite 1.1)
            if (c.land and ieq(t, landNames[c.land])) or GEO.NAME_PREFIX[lower(t)] then
                local rest = cleanName(trim(sub(c.name, #pre + 2)))
                return rest ~= '' and rest or cleanName(c.name)
            end
            return t
        end
        return cleanName(c.name)
    end
    -- Questman Suite 1.1: an outdoor cell named like a region ("Abecean Sea Region") or after a landmass ("Solstheim" out at sea)
    -- is wilderness, not a place
    function regionLikeName(nm, rg)
        local ln = lower(trim(nm))
        if #ln > 7 and sub(ln, -7) == ' region' then return true end
        return GEO.LAND[ln] ~= nil or ln == 'vvardenfell' or ln == 'solstheim'
    end
    -- Questman Suite 1.1: the political map. Every outdoor cell gets a province and a district (geo.lua): a settlement's own
    -- entry first, then its region; where a region lies in several districts, or its district is not known, the nearest
    -- settlement whose district is certain decides (breadth first through the outdoor cells of the same province, 30 cells
    -- at most). Open sea keeps no district unless its landscape has one.
    local function assignGeo()
        local seeds, pending = {}, {}
        for ci, c in ipairs(cells) do tick()
            if not c.interior then
                local L = landNames[c.land]
                local rg = extRegion(ci)
                local prov = GEO.province(L, rg) or L
                local lp, ld = GEO.landDefault(L)
                local fixed = (lp == prov) and ld or nil
                local d, cands, sea = GEO.regionDistrict(prov, rg)
                local nm = c.name and c.name ~= '' and not regionLikeName(c.name, rg) and cityOfExterior(c) or nil
                local pe = nm and GEO.PLACE[lower(nm)] or nil
                if pe and not pe.outdoor then pe = nil end     -- (most entries are for rooms; outdoor ones are marked)
                local np = c.name and commaPrefix(c.name)
                np = np and GEO.NAME_PREFIX[lower(trim(np))] or GEO.NAME_PREFIX[lower(c.name or '')]
                if np and not (pe and pe.prov) then pe = { prov = np[1], dist = np[2] } end
                local definite, seed
                if pe and pe.prov then
                    prov, definite, seed = pe.prov, pe.dist, pe.dist ~= nil
                    c.georeg = pe.region
                else
                    local sd = nm and GEO.settle(prov, nm)
                    if sd then definite, seed = sd, true
                    elseif sea then
                        definite = fixed
                        if not definite and nm and GEO.NEAREST[prov] then pending[#pending + 1] = ci; c.gcand = true; c.gmax = 12 end
                    elseif d and not cands then definite, seed = d, true
                    elseif fixed and not cands then definite, seed = fixed, true
                    elseif GEO.NEAREST[prov] then pending[#pending + 1] = ci; c.gcand = cands or true; c.gdef = d; c.gmax = 30
                    else definite = d end
                end
                c.prov, c.dist = prov, definite
                if seed and definite then
                    local sp = seeds[prov]
                    if not sp then sp = {}; seeds[prov] = sp end
                    local sd = sp[definite]
                    if not sd then sd = {}; sp[definite] = sd end
                    sd[#sd + 1] = ci
                end
            end
        end
        if #pending == 0 then return end
        local need = {}
        for _, ci in ipairs(pending) do need[cells[ci].prov] = true end
        local best, bestN = {}, {}
        for prov in pairs(need) do
            local ds = {}
            for d in pairs(seeds[prov] or {}) do ds[#ds + 1] = d end
            sort(ds)
            for _, d in ipairs(ds) do
                local steps, queue, qh = {}, {}, 1
                for _, ci in ipairs(seeds[prov][d]) do steps[ci] = 0; queue[#queue + 1] = ci end
                while qh <= #queue do tick()
                    local ci = queue[qh]; qh = qh + 1
                    local c, n = cells[ci], steps[ci]
                    if n < 30 then
                        for dx = -1, 1 do
                            for dy = -1, 1 do
                                if dx ~= 0 or dy ~= 0 then
                                    local ni = extCellAt(c.gx + dx, c.gy + dy)
                                    if ni and steps[ni] == nil and cells[ni].prov == prov then
                                        steps[ni] = n + 1
                                        queue[#queue + 1] = ni
                                        local nc = cells[ni]
                                        if nc.gcand and n + 1 <= nc.gmax and (bestN[ni] == nil or n + 1 < bestN[ni]) then
                                            local ok = nc.gcand == true
                                            if not ok then for _, x in ipairs(nc.gcand) do if x == d then ok = true; break end end end
                                            if ok then best[ni] = d; bestN[ni] = n + 1 end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        for _, ci in ipairs(pending) do
            local c = cells[ci]
            c.dist = best[ci] or c.gdef
            c.gcand, c.gdef, c.gmax = nil, nil, nil
        end
    end
    local function extArea(ci)
        local c = cells[ci]
        if c.area then return c.area end
        local rg = extRegion(ci)
        local wild = not (c.name and c.name ~= '') or regionLikeName(c.name, rg)
        c.wild = wild
        c.area = wild and areaId('Wilderness', rg, true, c.land, c.prov, c.dist) or areaId(cityOfExterior(c), rg, false, c.land, c.prov, c.dist)
        if not wild then
            areas[c.area].ext = true
            if c.georeg then areas[c.area].region = c.georeg end
        end
        return c.area
    end
    local function cellLabel(ci)
        local c = cells[ci]
        if c.name and c.name ~= '' then return c.name end
        return fmt('Wilderness (%s %d,%d)', extRegion(ci) or '?', c.gx, c.gy)
    end
    local function canTake(ci, land)
        local p = cells[ci].first
        if not p or not allowAny[p] then return true end
        return land ~= nil and allow[p][land] == true
    end
    local function findCity(name, landPref)
        local best
        for _, i in ipairs(areaByName[lower(name)] or NONE) do
            local a = areas[i]
            if not a.wild then                   -- (an area keeps its wild flag; the list holds non-wild ones only)
                if a.land == landPref then return i end
                if not best then best = i end
            end
        end
        return best
    end
    local function cellArea(ci) local c = cells[ci]; if c.interior then return c.area end; return extArea(ci) end
    -- Questman Suite: developer test cells (ToddTest, T_Test_PC, GVEA_TestingCell ...) are no place to find anything
    local TEST_AREA = 'Test and technical cells'
    local function isTestCell(ci)
        local a = ci and cells[ci] and cellArea(ci)
        return a ~= nil and areas[a] ~= nil and areas[a].name == TEST_AREA
    end
    -- out of the player's reach: a test cell, or an interior no door leads to (a holding cell, an unused cell)
    local function offWorld(ci)
        local c = ci and cells[ci]
        local a = c and cellArea(ci)
        local ar = a and areas[a]
        return not ar or ar.name == TEST_AREA or (c.interior and (ar.name == 'Unsorted' or ar.unreached == true))
    end
    -- "c|<cell>", "n|<npc> (<cell>)", "k|<corpse> (<cell>)" -> is that cell a test cell?
    local function testSource(sx)
        local k = sub(sx, 1, 1)
        if k ~= 'c' and k ~= 'n' and k ~= 'k' then return false end
        local lab = sub(sx, 3)
        if k ~= 'c' then
            lab = lab:match('%(([^()]*)%)%s*$') or lab
        end
        local ci = cellMap['i:' .. lower(trim(lab))]
        return ci ~= nil and isTestCell(ci)
    end
    local function cellLand(ci) local c = cells[ci]; return c.land or landId('Unsorted') end
    local function doorDest(i)
        local dr = rDoor[i]
        local dn = dr[3]
        local di
        if dn and dn ~= '' then di = cellMap['i:' .. lower(dn)] end
        local ei = extCellAt(floor(dr[1] / 8192), floor(dr[2] / 8192))
        if di then
            if ei and cells[ei].name and ieq(cells[ei].name, dn) then return nil, ei end
            return di, nil
        end
        return nil, ei
    end

    local function resolveAreas()
        local techName
        assignLands()
        assignGeo()
        for ci, c in ipairs(cells) do tick() if not c.interior then extArea(ci) end end
        tick()
        -- 1. interiors with an exit door to the outside
        for ci, c in ipairs(cells) do tick()
            if c.interior then
                for _, ri in ipairs(c.doors) do
                    if not rDel[ri] then
                        local di, ei = doorDest(ri)
                        if not di and ei then
                            local a, L = cells[ei].area, cells[ei].land
                            if canTake(ci, L) and (c.area == nil or (c.wild and not areas[a].wild)) then
                                c.area = a; c.land = L; c.wild = areas[a].wild
                            end
                        end
                    end
                end
            end
        end
        -- 2. doors in an outdoor cell that lead inside
        for _, c in ipairs(cells) do tick()
            if not c.interior then
                for _, ri in ipairs(c.doors) do
                    local dn = rDoor[ri][3]
                    if not rDel[ri] and dn and dn ~= '' then
                        local di = cellMap['i:' .. lower(dn)]
                        if di then
                            local d, a = cells[di], c.area
                            if canTake(di, c.land) and (d.area == nil or (d.wild and not areas[a].wild)) then
                                d.area = a; d.land = c.land; d.wild = areas[a].wild
                            end
                        end
                    end
                end
            end
        end
        tick()
        -- 2b. a room called "City, Something" belongs in City (a real named outdoor place the plugin may build in)
        for ci, c in ipairs(cells) do tick()
            if c.interior and c.area == nil and c.name and not c.deleted then
                local pre = commaPrefix(c.name)
                if pre then
                    local nm = lower(cleanName(trim(pre)))
                    local pn = pluginLand(c.first)
                    local pl = pn and landId(pn) or nil
                    local pick
                    for _, i in ipairs(areaByName[nm] or NONE) do
                        local a = areas[i]
                        if not a.wild and canTake(ci, a.land) then
                            if a.land == pl then pick = i; break end
                            if not pick then pick = i end
                        end
                    end
                    if pick then c.area = pick; c.land = areas[pick].land; c.wild = false; c.parent = nil end
                end
            end
        end
        tick()
        -- 3. spread through the doors between interiors (breadth first): the cell you came through is the "building"
        local adj = {}
        for ci, c in ipairs(cells) do tick()
            if c.interior then
                for _, ri in ipairs(c.doors) do
                    if not rDel[ri] then
                        local di = doorDest(ri)
                        if di then
                            adj[ci] = adj[ci] or {}; adj[ci][#adj[ci] + 1] = di
                            adj[di] = adj[di] or {}; adj[di][#adj[di] + 1] = ci
                        end
                    end
                end
            end
        end
        for round = 0, 1 do
            if round == 1 then       -- rooms still without a place: believe any exit door (the plugin builds in that landscape too)
                for _, c in ipairs(cells) do tick()
                    if c.interior and c.area == nil then
                        for _, ri in ipairs(c.doors) do
                            if not rDel[ri] then
                                local di, ei = doorDest(ri)
                                if not di and ei then
                                    local a, L = cells[ei].area, cells[ei].land
                                    local p = c.first
                                    if p then allow[p] = allow[p] or {}; allow[p][L] = true; allowAny[p] = true end
                                    c.area = a; c.land = L; c.wild = areas[a].wild
                                    break
                                end
                            end
                        end
                    end
                end
            end
            local queue, qh = {}, 1
            for ci, c in ipairs(cells) do tick() if c.interior and c.area then queue[#queue + 1] = ci end end
            while qh <= #queue do
                local ci = queue[qh]; qh = qh + 1
                local c = cells[ci]
                for _, ni in ipairs(adj[ci] or {}) do
                    local n = cells[ni]
                    if n.interior and n.area == nil and canTake(ni, c.land) then
                        n.area = c.area; n.land = c.land; n.wild = c.wild; n.parent = ci
                        queue[#queue + 1] = ni
                    end
                end
            end
            tick()
        end
        -- 4. names: "House: Cellar" sits in "House"; "City, Place" only when City really is a named outdoor place
        for pass = 0, 1 do
            for ci, c in ipairs(cells) do tick()
                if c.interior and c.name and not c.deleted then
                    local colon = find(c.name, ': ', 1, true)
                    if colon and colon - 1 >= 3 and c.parent == nil then
                        local pi = cellMap['i:' .. lower(trim(sub(c.name, 1, colon - 1)))]
                        if pi and pi ~= ci and cells[pi].area and (c.area == nil or c.area == cells[pi].area) and canTake(ci, cells[pi].land) then
                            c.parent = pi; c.area = cells[pi].area; c.land = cells[pi].land; c.wild = cells[pi].wild
                        end
                    end
                    if not (c.area and not c.wild) and pass == 1 then
                        local pre = commaPrefix(c.name)
                        if pre then
                            local a = findCity(cleanName(trim(pre)), c.land)
                            if a and canTake(ci, areas[a].land) then c.area = a; c.land = areas[a].land; c.wild = false; c.parent = nil end
                        end
                    end
                end
            end
        end
        tick()
        -- 5. which landscape do each plugin's resolved rooms mostly sit in? (for rooms no door and no name could place)
        local votes = {}
        for _, c in ipairs(cells) do tick()
            if c.interior and c.area and c.first and c.land then
                votes[c.first] = votes[c.first] or {}
                votes[c.first][c.land] = (votes[c.first][c.land] or 0) + 1
            end
        end
        local function bestVote(p)
            local L, best = nil, 0
            local v = p and votes[p]
            if v then for l = 1, #landNames do if (v[l] or 0) > best then best = v[l]; L = l end end end
            return L
        end
        -- 5b. (Questman Suite 1.1) rooms that no door reaches: the curated list of geo.lua (Mournhold, the Clockwork City,
        --     dream and pocket realms, ...), then the rooms of the same "Name, ..." group that a door did reach, then a
        --     place of exactly that name
        local extByName
        local function extNamed(k)
            if not extByName then
                extByName = {}
                for ci, c in ipairs(cells) do
                    if not c.interior and c.name and c.name ~= '' then
                        local n = lower(c.name)
                        if not extByName[n] then extByName[n] = ci end
                    end
                end
            end
            return extByName[k]
        end
        local curatedArea = {}
        local function placeArea(e, key, ci)       -- area index for a geo.lua PLACE entry, or nil
            local c = cells[ci]
            if e.city then return findCity(e.city, c.land) end
            if e.cell then
                local ti = cellMap['i:' .. e.cell] or extNamed(e.cell)
                if ti and ti ~= ci then return cellArea(ti) end
                return nil
            end
            if e.prov then
                local L = c.land or bestVote(c.first)
                local nm = e.area
                if not nm then nm = trim(sub(c.name, 1, #key)); nm = trim((nm:gsub("[,:']+$", ''))) end
                -- one place per curated name, whichever plugin's rooms come first (Tribunal, Immersive Mournhold ...)
                local ck = lower(e.prov .. '|' .. (e.dist or '') .. '|' .. nm)
                local a = curatedArea[ck]
                if not a then
                    a = areaId(nm, e.region or '', false, L or landId('Unsorted'))
                    curatedArea[ck] = a
                    local ar = areas[a]
                    ar.prov, ar.dist, ar.region, ar.curated = e.prov, e.dist, e.region or '', true
                elseif L and landNames[areas[a].land] == 'Unsorted' then
                    areas[a].land = L
                end
                return a
            end
            return nil
        end
        local hiddenArea
        local function isTechPlace(e, key, name) return e ~= nil and e.tech == true and key == lower(trim(name)) end   -- exact names only
        -- rooms no door from outside leads to are reachable only when a script / dialogue line sends the player into their
        -- group of connected rooms (PositionCell); the rest is cut or unfinished content
        local reach = {}
        do
            local seen = {}
            for ci, c in ipairs(cells) do tick()
                if c.interior and c.area == nil and not seen[ci] then
                    local q, qh, any = { ci }, 1, false
                    seen[ci] = true
                    while qh <= #q do
                        local x = q[qh]; qh = qh + 1
                        local cx = cells[x]
                        if cx.name and playerDest[lower(cx.name)] then any = true end
                        for _, ni in ipairs(adj[x] or NONE) do
                            if not seen[ni] and cells[ni].interior and cells[ni].area == nil then seen[ni] = true; q[#q + 1] = ni end
                        end
                    end
                    for _, x in ipairs(q) do reach[x] = any end
                end
            end
        end
        -- "Hidden and unused places" of a province / district; a named group of rooms gets its own entry in it
        -- (region "Hidden and unused places", place = the group's name), so the tree shows "... > Hidden and unused places >
        -- Serasith Cavern" and the name stays known to the Location add-on. Kept out of the name index on purpose.
        function hiddenArea(prov, dist, L, name)
            L = L or landId('Unsorted')
            local ck = lower('hidden|' .. tostring(prov) .. '|' .. tostring(dist) .. '|' .. tostring(L) .. '|' .. (name or ''))
            local a = curatedArea[ck]
            if not a then
                areas[#areas + 1] = { name = name or 'Hidden and unused places', region = name and 'Hidden and unused places' or 'Unsorted',
                                      wild = false, land = L, prov = prov, dist = dist, curated = prov ~= nil, unreached = true }
                a = #areas
                curatedArea[ck] = a
            end
            return a
        end
        -- an (almost) empty room without doors that nothing sends the player to: a name holder for scripts ("Khalaan",
        -- "Galisa's Pike", "Sotha Sil,", "Galerion" with a single marker), or a stub another mod fills ("Ossuary of Ayem" in Ineone)
        for ci, c in ipairs(cells) do tick()
            if c.interior and c.area == nil and c.name and not c.deleted and (c.nref or 0) <= 3 and #c.doors == 0 and not reach[ci]
                    and (not find(c.name, ',', 1, true) or find(c.name, ',%s*$')) then      -- a bare name, not "Place, Room"
                local L = bestVote(c.first) or landId('Unsorted')
                c.area = areaId(TEST_AREA, 'Unsorted', false, L); c.land = L; c.wild = false
            end
        end
        do
            local groupArea = {}            -- "prefix" -> area of a placed room of that group
            for _, c in ipairs(cells) do tick()
                if c.interior and c.area and c.name and not c.deleted then
                    local pre = commaPrefix(c.name)
                    if pre then
                        local k = lower(trim(pre))
                        if not groupArea[k] and areas[c.area].name ~= TEST_AREA then groupArea[k] = c.area end
                    end
                end
            end
            for ci, c in ipairs(cells) do tick()
                if c.interior and c.area == nil and c.name and not c.deleted then
                    local e, key = GEO.place(c.name)
                    local a
                    -- 1. a room of a "Name, ..." group whose other rooms a door reaches belongs with them
                    local pre = commaPrefix(c.name) or c.name:match('^(.-):%s')
                    local k = pre and lower(trim(pre))
                    if k and not isTechPlace(e, key, c.name) then a = groupArea[k] end
                    -- 2. the researched list of geo.lua
                    if not a and e and not e.tech then
                        a = placeArea(e, key, ci)
                        if a and not reach[ci] then     -- a researched place nothing leads to: hidden, but in its district
                            a = hiddenArea(areas[a].prov or e.prov, areas[a].dist or e.dist, areas[a].land, areas[a].name)
                        end
                    end
                    -- 3. a place of exactly that name
                    if not a and not isTechPlace(e, key, c.name) then
                        local i = findCity(cleanName(trim(c.name)), c.land) or (pre and findCity(cleanName(trim(pre)), c.land))
                        if i then a = i end
                    end
                    if a then
                        c.area = a; c.land = areas[a].land; c.wild = areas[a].wild
                        local colon = find(c.name, ': ', 1, true)
                        local pi = colon and cellMap['i:' .. lower(trim(sub(c.name, 1, colon - 1)))]
                        c.parent = (pi and pi ~= ci) and pi or nil
                    end
                end
            end
            for _, c in ipairs(cells) do tick()
                if c.interior and c.area and areas[c.area].curated then c.land = areas[c.area].land end
            end
            -- a room whose "House: ..." parent was placed only now
            for ci, c in ipairs(cells) do tick()
                if c.interior and c.area and c.parent == nil and c.name and not c.deleted then
                    local colon = find(c.name, ': ', 1, true)
                    local pi = colon and cellMap['i:' .. lower(trim(sub(c.name, 1, colon - 1)))]
                    if pi and pi ~= ci and cells[pi].area == c.area then c.parent = pi end
                end
            end
        end
        -- 6. "Prefix, Place" groups of 2+ rooms that nothing placed: their own city, region unknown
        do
            local cnt = {}
            for pass = 0, 1 do
                for ci, c in ipairs(cells) do tick()
                    if c.interior and c.area == nil and c.name then
                        local pre = commaPrefix(c.name)
                        if pre then
                            local nm = cleanName(trim(pre))
                            local L = bestVote(c.first)
                            for l = 1, #landNames do if ieq(landNames[l], nm) then L = l end end
                            if not L then L = landId('Unsorted') end
                            local key = L .. '|' .. lower(nm)
                            if pass == 0 then cnt[key] = (cnt[key] or 0) + 1
                            elseif (cnt[key] or 0) >= 2 and not ieq(landNames[L], nm) then
                                if reach[ci] then c.area = areaId(nm, 'Unsorted', false, L)
                                else c.area = hiddenArea(nil, nil, L, placeTitle(nm)) end   -- a group nothing leads to
                                c.land = L; c.wild = false
                            end
                        end
                    end
                end
            end
        end
        -- 7. the rest.  Developer test cells (T_Test_PC, ToddTest, DAT_Test ...) go to their own area even when a door
        --    leads out of them into a town; "Akuband, Test of Disorder" (a part of a real place) does not
        local function testWord(name)           -- "test" as its own part of the name: T_Test_PC, ToddTest, Test Cell, md24_TestCell
            local ln = lower(name)
            local p = 1
            while true do
                local a = find(ln, 'test', p, true)
                if not a then return false end
                local w = sub(name, a, a + 3)
                local before, after = sub(name, a - 1, a - 1), sub(name, a + 4, a + 4)
                local startOk = a == 1 or not before:match('%a') or w == 'Test' or w == 'TEST'
                local endOk = after == '' or not after:match('%a') or after:match('%u') ~= nil
                    or sub(ln, a + 4, a + 6) == 'ing' or sub(ln, a + 4, a + 7) == 'cell'
                    or (after == 's' and not sub(ln, a + 5, a + 5):match('%a'))
                if startOk and endOk and sub(ln, a, a + 8) ~= 'testament' then return true end
                p = a + 4
            end
        end
        local function devCell(name)            -- a test cell by its name alone
            local ln = lower(name)
            if find(ln, ',', 1, true) then return false end
            return find(ln, 'debug', 1, true) ~= nil or find(ln, 'dummy', 1, true) ~= nil or ln == 'toddtest'
                or find(ln, '_test', 1, true) ~= nil or find(ln, 'test_', 1, true) ~= nil or find(ln, 'testcell', 1, true) ~= nil
                or find(ln, 'test cell', 1, true) ~= nil or find(ln, 'testingcell', 1, true) ~= nil or find(ln, 'testing cell', 1, true) ~= nil
        end
        -- Questman Suite 1.1: an editor id used as a room name ("favela", "OAAB_Caves", "000HelnimSkriak1", "BazaarAptsOld",
        -- "i3-376-Ind"): a developer / holding cell
        function techName(name)
            local ln = lower(name)
            if name == ln and find(name, '%a') then return true end
            if find(name, '_', 1, true) or find(ln, '^%d%d') or find(ln, '^i%d+%-%d') then return true end
            if not find(name, ' ', 1, true) and find(name, '%l%u') then return true end
            return find(ln, 'deleteme', 1, true) ~= nil or find(ln, 'scriptholder', 1, true) ~= nil or find(ln, 'backup cell', 1, true) ~= nil
        end
        for _, c in ipairs(cells) do tick()
            if c.interior and c.area ~= nil and c.name and devCell(c.name) then
                local L = c.land or areas[c.area].land or landId('Unsorted')
                c.area = areaId('Test and technical cells', 'Unsorted', false, L); c.land = L; c.wild = false
            end
        end
        for ci, c in ipairs(cells) do tick()
            if c.interior and c.area == nil then
                local L = bestVote(c.first)
                if c.name then
                    local pre = commaPrefix(c.name)
                    if pre then for l = 1, #landNames do if ieq(landNames[l], trim(pre)) then L = l end end end
                end
                if not L then L = landId('Unsorted') end
                local nm = c.name or ''
                local ln = lower(nm)
                -- a cell no door leads to: a test cell by name; a holding / storage cell unless a script sends the player
                -- there (a pocket realm, a dream: a real place)
                local e, key = GEO.place(nm)
                if devCell(nm) or isTechPlace(e, key, nm) or (not playerDest[ln] and (techName(nm) or testWord(nm) or find(ln, 'holding', 1, true) or find(ln, 'pocket', 1, true) or find(ln, 'template', 1, true)
                        or find(ln, '_cell', 1, true) or find(ln, 'dump', 1, true) or find(ln, 'storage', 1, true) or sub(nm, 1, 1) == '_')) then
                    c.area = areaId('Test and technical cells', 'Unsorted', false, L); c.land = L; c.wild = false
                else
                    -- Questman Suite 1.1: a real room nothing could place gets a place of its own name (no "Unsorted" heap);
                    -- unless a script sends the player there, it stays out of reach for the NPC / treasure lists as before
                    if reach[ci] or playerDest[ln] then
                        local pre = commaPrefix(nm) or nm:match('^(.-):%s')
                        local an = placeTitle(trim((gsub(pre or nm, "[,:']+%s*$", ''))))
                        if an == '' then an = nm end
                        c.area = areaId(an, 'Unsorted', false, L)
                    else
                        c.area = hiddenArea(nil, nil, L, nil)
                    end
                    c.land = L; c.wild = false
                end
            end
        end
        tick()
        -- 8. the regions list: named settlements and regions of the big landscape mods decide their landscape
        local lock = {}
        for _, c in ipairs(cells) do tick() if c.area and pluginLandExplicit(c.first) then lock[c.area] = true end end
        for a, ar in ipairs(areas) do tick()
            local newL
            if not ar.wild and not ar.unreached then
                local v = regLookup(lower(ar.name), true)
                if v then
                    local bar = find(v, '|', 1, true)
                    local rg
                    local lname = v
                    if bar then lname = sub(v, 1, bar - 1); rg = trim(sub(v, bar + 1)) end
                    newL = landId(trim(lname))
                    if rg and rg ~= '' and rg ~= ar.region then ar.region = rg; if not ar.curated then ar.prov, ar.dist = nil, nil end end
                end
            end
            if not newL and not lock[a] and not ar.unreached then
                local v = regLookup(lower(ar.region), false)
                if v then
                    local L = landId(v)
                    if L ~= ar.land and v ~= 'Vvardenfell' and v ~= 'Solstheim' then newL = L end
                end
            end
            if newL and newL ~= ar.land then
                ar.land = newL
                if not ar.curated then ar.prov, ar.dist = nil, nil end
                for _, c in ipairs(cells) do tick() if c.area == a then c.land = newL end end
            end
        end
        -- 9. (Questman Suite 1.1) places of the curated list that a door chain filed somewhere else, then the province and
        --    district of every place that has none yet (rooms placed by name, the regions list, the groups of step 6)
        local remap = {}
        for a, ar in ipairs(areas) do tick()
            local e = not ar.wild and not ar.curated and GEO.PLACE[lower(ar.name)] or nil
            if e and ar.ext and not e.outdoor then e = nil end   -- an outdoor place of that name: only entries marked outdoor
            if e and not e.tech then
                if e.city or e.cell then
                    local t
                    if e.city then t = findCity(e.city, ar.land)
                    else
                        local ti = cellMap['i:' .. e.cell] or extNamed(e.cell)
                        t = ti and cellArea(ti) or nil
                    end
                    if t and t ~= a then remap[a] = t end
                elseif e.prov then
                    ar.prov, ar.dist, ar.curated = e.prov, e.dist, true
                    if e.region then ar.region = e.region end
                end
            end
        end
        if next(remap) then
            for _, c in ipairs(cells) do tick()
                local t = c.area and remap[c.area]
                if t then c.area = t; c.land = areas[t].land; c.wild = areas[t].wild end
            end
        end
        -- entries marked force: the rooms of a realm that a door ties to Tamriel all the same (Khalaan, pulled into Oblivion,
        -- behind the propylon of the Raathim tomb in Old Ebonheart)
        local forced = {}
        for ci, c in ipairs(cells) do tick()
            if c.interior and c.name and not c.deleted and c.area and areas[c.area].name ~= TEST_AREA and not areas[c.area].unreached then
                local e, key = GEO.place(c.name)
                if e and e.force and e.prov and not e.tech then
                    local a = placeArea(e, key, ci)
                    if a then c.area = a; c.land = areas[a].land; c.wild = false; forced[ci] = true end
                end
            end
        end
        for ci in pairs(forced) do
            local c = cells[ci]
            if c.parent and cells[c.parent].area ~= c.area then c.parent = nil end
        end
        for _, ar in ipairs(areas) do tick()
            if ar.prov == nil then
                local L = landNames[ar.land] or 'Unsorted'
                local prov = GEO.province(L, ar.region) or L
                local lp, ld = GEO.landDefault(L)
                local d, cands, sea = GEO.regionDistrict(prov, ar.region)
                local sd = not ar.wild and GEO.settle(prov, ar.name) or nil
                if sd then d = sd
                elseif sea or not d then d = (lp == prov) and ld or nil end
                ar.prov, ar.dist = prov, d
            end
        end
    end
    resolveAreas()
    report('lists', 0.93)

    -- Questman Suite 1.1: the landscape field of the lists now carries the political map: "Province|District"
    -- ("Morrowind|Vvardenfell District", "Skyrim|Solstheim", "Pocket realms|Clockwork City", "Cyrodiil|" ...)
    local function geoOf(a)
        local ar = areas[a]
        if not ar then return 'Unsorted|' end
        return (ar.prov or landNames[ar.land] or 'Unsorted') .. '|' .. (ar.dist or '')
    end
    local function areaTriple(a, ci)
        local ar = areas[a]
        return ar.name, ar.region, geoOf(a)
    end

    -- ------------------------------------------------------------------------------------------- NPCs
    local function npcInfo(b)
        local out = {}
        local sv = b.services or 0
        if has(sv, 0x4000) then                        -- trainer: the NPC's three best skills
            local val, approx = {}, false
            if b.skills and not b.autocalc then
                for k = 1, 27 do val[k] = b.skills[k] or 0 end
            else
                approx = true
                local c = b.cls and clsMap[lower(b.cls)] or nil
                local ra = b.race and raceMap[lower(b.race)] or nil
                for k = 1, 27 do
                    local v = 5
                    if c then
                        for j = 1, 5 do
                            if c.major[j] == k - 1 then v = v + 25 + (b.level - 1) * 0.8 end
                            if c.minor[j] == k - 1 then v = v + 10 + (b.level - 1) * 0.5 end
                        end
                        if c.spec == SKILLSPEC[k] then v = v + 5 end
                    end
                    if ra then for j = 1, 7 do if ra.sk[j] == k - 1 then v = v + ra.bonus[j] end end end
                    val[k] = v + (k - 1) * 0.0001
                end
            end
            local pick, used = {}, {}
            for n = 1, 3 do
                local best, bk = -1, nil
                for k = 1, 27 do if not used[k] and val[k] > best then best = val[k]; bk = k end end
                if bk then pick[n] = bk; used[bk] = true end
            end
            local names, lv = {}, {}
            for n = 1, 3 do if pick[n] then names[#names + 1] = SKILLN[pick[n]]; lv[#lv + 1] = tostring(floor(val[pick[n]])) end end
            out[#out + 1] = 'T=' .. concat(names, '^')
            if not approx then out[#out + 1] = 'TL=' .. concat(lv, '^') end
        end
        local function item(s) return (gsub(san(s), '[;%^=]', ' ')) end
        if hasAny(sv, MERCH_MASK) then
            local t = {}
            for _, cb in ipairs(MERCH_BITS) do if has(sv, cb[1]) then t[#t + 1] = cb[2] end end
            out[#out + 1] = 'B=' .. concat(t, '^')
            local st, seen = {}, {}
            for _, iid in ipairs(b.inv or {}) do
                if #st >= 7 then break end
                local ib = bases[iid]
                if ib and ib.name and ib.name ~= '' and sub(iid, 1, 4) ~= 'gold' and not seen[ib.name] then
                    seen[ib.name] = true
                    st[#st + 1] = item(ib.name)
                end
            end
            if #st > 0 then out[#out + 1] = 'I=' .. concat(st, '^') end
        end
        if has(sv, 0x800) then
            local t = {}
            for _, sid in ipairs(b.spells or {}) do
                if #t >= 8 then break end
                local s = spelMap[sid]
                if s and s.name then t[#t + 1] = item(s.name) end
            end
            if #t > 0 then out[#out + 1] = 'S=' .. concat(t, '^') end
        end
        if has(sv, 0x20000) then out[#out + 1] = 'R=1' end
        if has(sv, 0x8000) then out[#out + 1] = 'M=1' end
        if has(sv, 0x10000) then out[#out + 1] = 'E=1' end
        if b.travel and #b.travel > 0 then
            local t, seen = {}, {}
            for _, d in ipairs(b.travel) do
                if #t >= 8 then break end
                if d ~= '' and not seen[d] then seen[d] = true; t[#t + 1] = item(d) end
            end
            if #t > 0 then out[#out + 1] = 'V=' .. concat(t, '^') end
        end
        return concat(out, ';')
    end

    local nameOf = opts.nameOf
    local function displayName(kind, b)
        if nameOf then
            local ok, n = pcall(nameOf, kind, b.id)
            if ok and type(n) == 'string' and n ~= '' then return n end
        end
        return b.name
    end

    local npcLines = {}
    do
        local nameCount = {}
        for _, b in ipairs(baseList) do tick()
            if b.type == TY_NPC and not b.deleted and b.name and b.name ~= '' then
                local l = lower(b.name); nameCount[l] = (nameCount[l] or 0) + 1
            end
        end
        for _, b in ipairs(baseList) do tick()
            if b.type == TY_NPC and not b.deleted and b.name and b.name ~= '' and b.id ~= 'player' then
                local orphan = b.nrefs <= 0
                -- an NPC standing in test / holding cells only is met nowhere: list it like an NPC without placement
                -- (only when a script places it, it talks or it offers services)
                local testOnly = #b.cells > 0
                for _, ci in ipairs(b.cells) do if not isTestCell(ci) then testOnly = false; break end end
                local last = b.lastcell1
                if last and isTestCell(last) then last = nil end
                if testOnly then orphan = true end
                -- an NPC who waits out of reach (holding cell) until a script moves them: the places the script moves them to
                local moved
                local m1, m2 = moveTo[b.id], b.script and localMove[b.script]
                if m1 or m2 then
                    local reach = false
                    for _, ci in ipairs(b.cells) do if not offWorld(ci) then reach = true; break end end
                    if not reach then
                        moved = {}
                        for _, l in ipairs({ m1 or NONE, m2 or NONE }) do
                            for _, mv in ipairs(l) do
                                local ci = cellMap['i:' .. lower(mv.cell)]
                                if not ci and mv.x and mv.y then ci = extCellAt(floor(mv.x / 8192), floor(mv.y / 8192)) end
                                if ci and not offWorld(ci) then moved[#moved + 1] = ci end
                            end
                        end
                        if #moved == 0 then moved = nil else orphan = false end
                    end
                end
                if not orphan or (last or b.scripted or b.talks or (b.services or 0) ~= 0) then
                    local fl = {}
                    if has(b.flags, 2) then fl[#fl + 1] = 'e' end
                    if b.fight >= hostileFight then fl[#fl + 1] = 'h' end
                    if (b.cls and ieq(b.cls, 'Guard')) or (nameCount[lower(b.name)] or 0) >= 5 then fl[#fl + 1] = 'g' end
                    if has(b.flags, 1) then fl[#fl + 1] = 'f' end
                    if orphan then fl[#fl + 1] = 'o' end
                    if moved then fl[#fl + 1] = 'm' end
                    local sv = {}
                    local s = b.services
                    if has(s, 0x4000) then sv[#sv + 1] = 't' end
                    if hasAny(s, MERCH_MASK) then sv[#sv + 1] = 'm' end
                    if has(s, 0x20000) then sv[#sv + 1] = 'r' end
                    if has(s, 0x800) then sv[#sv + 1] = 's' end
                    if has(s, 0x8000) or has(s, 0x10000) then sv[#sv + 1] = 'c' end
                    if b.ntravel > 0 then sv[#sv + 1] = 'v' end
                    local cl, clSeen = {}, {}
                    local area, land
                    -- placements in test cells do not count
                    local live = moved or b.cells
                    if not moved and #b.cells > 0 then
                        live = {}
                        for _, ci in ipairs(b.cells) do if not isTestCell(ci) then live[#live + 1] = ci end end
                    end
                    for _, ci in ipairs(live) do
                        if #cl >= 3 then break end
                        if not area then area = cellArea(ci); land = cellLand(ci) end
                        local lab = cellLabel(ci)
                        if not clSeen[lab] then clSeen[lab] = true; cl[#cl + 1] = lab end
                    end
                    local cj
                    local an, rg, ln = 'Unsorted', 'Unsorted', 'Unsorted'
                    if orphan then
                        if last then
                            local ci = last
                            area = cellArea(ci); land = cellLand(ci)
                            local lab = cellLabel(ci)
                            if not clSeen[lab] then clSeen[lab] = true; cl[#cl + 1] = lab end
                            cj = san(cl[1])
                        else
                            an, rg, ln = 'Script / quest', 'Script / quest', 'Script / quest'
                        end
                    end
                    if not cj then
                        local t = {}
                        for i, l in ipairs(cl) do t[i] = san(l) end
                        cj = concat(t, '|')
                    end
                    if area then
                        local ar = areas[area]
                        an, rg, ln = ar.name, ar.region, geoOf(area)
                    end
                    npcLines[#npcLines + 1] = concat({ san(b.id), san(displayName('npc', b)), san(b.race), san(b.cls), san(b.fac),
                        concat(fl), concat(sv), tostring(b.level), tostring(modIndex(b.first)), cj, san(an), san(rg), san(ln), san(npcInfo(b)) }, '\t')
                end
            end
            tick()
        end
    end
    report('lists', 0.95)

    -- ------------------------------------------------------------------------------------------- places
    local placeLines = {}
    do
        local seen = {}
        for ci, c in ipairs(cells) do tick()
            if not c.deleted and c.name and c.name ~= '' then
                local lk = lower(c.name)
                if not seen[lk] and not isTestCell(ci) then
                    seen[lk] = true
                    local a = cellArea(ci)
                    local an, rg = 'Unsorted', 'Unsorted'
                    local L
                    if a then an, rg = areas[a].name, areas[a].region end
                    if a and areas[a].land then L = areas[a].land else L = cellLand(ci) end
                    local pk = ''
                    if c.interior and c.parent and cells[c.parent].name and not cells[c.parent].deleted then pk = lower(cells[c.parent].name) end
                    if c.interior and pk ~= '' and pk == lk then pk = '' end
                    placeLines[#placeLines + 1] = concat({ san(lk), san(placeTitle(c.name)), c.interior and 'i' or 'e',
                        san(a and geoOf(a) or landNames[L]), san(rg), san(an), san(pk), tostring(modIndex(c.first)) }, '\t')
                end
            end
            if ci % 256 == 0 then tick() end
        end
    end

    -- ------------------------------------------------------------------------------------------- landmass lookup
    local landPluginLines, landRegionLines = {}, {}
    local pluginLand = {}                   -- plugin index -> landscape name (Questman Suite: faction analysis)
    do
        local pc, rc, rkeys = {}, {}, {}
        for ci, c in ipairs(cells) do tick()
            if not c.deleted then
                local a = cellArea(ci)
                local L = (a and areas[a].land) or cellLand(ci)
                if L then
                    if c.first and (not c.interior or (c.name and c.name ~= '')) then
                        pc[c.first] = pc[c.first] or {}
                        pc[c.first][L] = (pc[c.first][L] or 0) + (c.interior and 1 or 2)
                    end
                    if not c.interior and c.region and c.region ~= '' then
                        local rk = lower(c.region)
                        if not rc[rk] then rc[rk] = {}; rkeys[#rkeys + 1] = rk end
                        rc[rk][L] = (rc[rk][L] or 0) + 1
                    end
                end
            end
        end
        local function best(t)
            local b, bn = nil, 0
            for l = 1, #landNames do if (t[l] or 0) > bn then bn = t[l]; b = l end end
            return b
        end
        for pi, pl in ipairs(plugins) do
            local b = pc[pi] and best(pc[pi])
            if b then landPluginLines[#landPluginLines + 1] = san(pl.lname) .. '\t' .. san(landNames[b]); pluginLand[pi] = landNames[b] end
        end
        for _, rk in ipairs(rkeys) do
            local b = best(rc[rk])
            if b then landRegionLines[#landRegionLines + 1] = san(rk) .. '\t' .. san(landNames[b]) end
        end
    end
    tick()

    -- ------------------------------------------------------------------------------------------- unique items
    local itemLines = {}
    do
        local function srcAdd(it, s)
            it.srcset = it.srcset or {}
            if it.srcset[s] then return end
            it.srcset[s] = true
            it.srcs = it.srcs or {}
            it.srcs[#it.srcs + 1] = s
        end
        for _, h in ipairs(baseList) do tick()
            if not h.deleted and (h.type == TY_NPC or h.type == TY_CONT) and h.inv and #h.cells > 0 then
                for _, iid in ipairs(h.inv) do
                    local it = bases[iid]
                    if it and isItem(it.type) and not it.deleted then
                        for c = 1, math.min(#h.cells, 3) do
                            srcAdd(it, fmt('%s|%s (%s)', h.type == TY_NPC and 'n' or 'k', san((h.name and h.name ~= '') and h.name or h.id), san(cellLabel(h.cells[c]))))
                        end
                    end
                end
            end
        end
        for _, it in ipairs(baseList) do tick()
            if isItem(it.type) then
                for c = 1, math.min(#it.cells, 6) do srcAdd(it, 'c|' .. san(cellLabel(it.cells[c]))) end
            end
        end
        for _, rw in ipairs(rewards) do tick()
            local it = bases[rw.item]
            if it and isItem(it.type) then srcAdd(it, 's|' .. san(rw.how)) end
        end
        tick()
        local nameCount = {}
        for _, b in ipairs(baseList) do tick()
            if isItem(b.type) and not b.deleted and b.name and b.name ~= '' then
                local l = lower(b.name); nameCount[l] = (nameCount[l] or 0) + 1
            end
        end
        for _, b in ipairs(baseList) do tick()
            if isItem(b.type) and not b.deleted and b.name and b.name ~= '' then
                local excluded = false
                for _, p in ipairs(excl) do if glob(p, b.id) then excluded = true; break end end
                if not excluded then
                    local forced = false
                    for _, p in ipairs(incl) do if glob(p, b.id) then forced = true; break end end
                    local ln = lower(b.name)
                    local dup = (nameCount[ln] or 0) > 1
                    -- sources in test cells (a TR test container, Todd's test cell) do not count; an item found ONLY there
                    -- cannot be found in the game at all
                    local srcs, testOnly = {}, false
                    for _, sx in ipairs(b.srcs or {}) do if not testSource(sx) then srcs[#srcs + 1] = sx end end
                    local liveCells = {}
                    for _, ci in ipairs(b.cells) do if not isTestCell(ci) then liveCells[#liveCells + 1] = ci end end
                    if (#(b.srcs or {}) > 0 or #b.cells > 0) and #srcs == 0 and #liveCells == 0 then testOnly = true end
                    local nsrc = #srcs
                    local art = ARTIFACTS[ln] or find(b.id, 'artifact', 1, true) or find(b.id, 'legend', 1, true)
                    local tier = 0
                    local t = b.type
                    if testOnly and not forced then tier = 0
                    elseif forced then tier = 2
                    elseif not b.inlev and not dup and nsrc >= 1 then
                        if art or (b.ench and b.value >= 8000) or (nsrc <= 1 and b.value >= 15000) then tier = 1
                        elseif nsrc <= 1 and t ~= TY_BOOK and t ~= TY_MISC and t ~= TY_ALCH and (b.ench or b.value >= 1500) then tier = 2
                        elseif nsrc <= 1 and (t == TY_MISC or t == TY_ALCH) and b.value >= 1500 then tier = 2
                        elseif nsrc <= 1 and t == TY_BOOK and b.ench and b.value >= 500 then tier = 2 end
                    elseif not b.inlev and art and nsrc >= 1 and not testOnly then tier = 1 end
                    if tier > 0 then
                        local tc = t == TY_WEAP and 'w' or t == TY_ARMO and 'a' or t == TY_CLOT and 'c' or t == TY_BOOK and 'b' or t == TY_MISC and 'm' or 'p'
                        local sl = {}
                        for k = 1, math.min(nsrc, 5) do sl[k] = srcs[k] end
                        local an, rg, lnd = 'Quest / script reward', 'Quest / script reward', 'Quest / script reward'
                        if #liveCells > 0 then
                            local ci = liveCells[1]
                            local a = cellArea(ci)
                            if a then an, rg, lnd = areaTriple(a, ci) end
                        else
                            for _, s in ipairs(srcs) do
                                local k = sub(s, 1, 1)
                                if k == 'k' or k == 'n' then
                                    local lab = s:match('.*%((.*)$')
                                    if lab then
                                        if sub(lab, -1) == ')' then lab = sub(lab, 1, -2) end
                                        local ci = cellMap['i:' .. lower(lab)]
                                        if ci and cells[ci].area then an, rg, lnd = areaTriple(cells[ci].area, ci) end
                                    end
                                    break
                                end
                            end
                        end
                        itemLines[#itemLines + 1] = concat({ san(b.id), san(displayName('item', b)), tc, tostring(tier), tostring(b.value), b.ench and '1' or '0',
                            tostring(modIndex(b.first)), san(lnd), san(an), san(rg), concat(sl, '\t') }, '\t')
                    end
                end
            end
        end
    end
    tick()

    -- ------------------------------------------------------------------------------------------- books (Library)
    local bookLines = {}
    do
        local function bookOk(b) return b and b.type == TY_BOOK and not b.deleted and not b.ench end
        local bs, copies, rewarded = {}, {}, {}
        for _, h in ipairs(baseList) do tick()
            if not h.deleted and (h.type == TY_NPC or h.type == TY_CONT) and #h.cells > 0 and h.inv then
                local kind = h.type == TY_CONT and 'k' or (has(h.services, 0x8) and 'm' or 'n')
                local seenInv = {}
                for _, iid in ipairs(h.inv) do
                    local bk = bases[iid]
                    if bookOk(bk) and not seenInv[iid] then
                        copies[bk] = (copies[bk] or 0) + #h.cells
                        bs[bk] = bs[bk] or {}
                        for c = 1, math.min(#h.cells, 2) do
                            bs[bk][#bs[bk] + 1] = { kind = kind, holder = (h.name and h.name ~= '') and h.name or h.id, cell = h.cells[c] }
                        end
                    end
                    if bookOk(bk) then seenInv[iid] = true end
                end
            end
        end
        for _, b in ipairs(baseList) do tick()
            if bookOk(b) then
                copies[b] = (copies[b] or 0) + #b.cells
                bs[b] = bs[b] or {}
                for c = 1, math.min(#b.cells, 8) do bs[b][#bs[b] + 1] = { kind = 'c', cell = b.cells[c] } end
            end
        end
        for _, rw in ipairs(rewards) do tick()
            local bk = bases[rw.item]
            if bookOk(bk) then
                rewarded[bk] = true
                bs[bk] = bs[bk] or {}
                bs[bk][#bs[bk] + 1] = { kind = 's', holder = rw.how }
            end
        end
        tick()
        local RANK = { m = 0, c = 1, k = 2, n = 3 }
        for _, b in ipairs(baseList) do tick()
            if bookOk(b) then
                local v = bs[b] or {}
                for k, s in ipairs(v) do
                    local named = s.cell and cells[s.cell].name and cells[s.cell].name ~= ''
                    local base = RANK[s.kind] or 5
                    if s.kind == 'c' and not named then base = 4 end
                    if s.cell and isTestCell(s.cell) then base = 9 end      -- test cells last
                    s.rank = base * 100000 + k
                end
                sort(v, function(x, y) return x.rank < y.rank end)
                local parts, seen, ns, firstCell = {}, {}, 0, nil
                for _, s in ipairs(v) do
                    if ns >= 5 then break end
                    if ns > 0 and s.cell and isTestCell(s.cell) then break end   -- a test cell only when nothing else
                    local holder = gsub(san(s.holder or ''), '|', '/')
                    local cl = gsub(san(s.cell and cellLabel(s.cell) or ''), '|', '/')
                    local one = s.kind .. '|' .. holder .. '|' .. cl
                    if not seen[one] then
                        seen[one] = true
                        parts[#parts + 1] = '\t' .. one
                        ns = ns + 1
                        if not firstCell and s.cell then firstCell = s.cell end
                    end
                end
                local lnd, rg, an = '', '', ''
                if firstCell then
                    local a = cellArea(firstCell)
                    if a then an, rg, lnd = areaTriple(a, firstCell) end
                end
                local fl = (b.inlev and 'l' or '') .. (rewarded[b] and 'r' or '') .. (b.scripted and 'p' or '')
                bookLines[#bookLines + 1] = concat({ san(b.id), tostring(modIndex(b.first)), fl, tostring(copies[b] or 0), san(lnd), san(rg), san(an) }, '\t') .. concat(parts)
            end
        end
    end
    tick()
    report('quests', 0.97)

    -- ------------------------------------------------------------------------------------------- quest sources
    local sources, categoryLines = {}, {}
    local questInfoLines, factionLines = {}, {}
    local nQuestInfo = 0
    local nModQuests = 0
    do
        -- transitive masters
        local byName = {}
        for i = #plugins, 1, -1 do if not plugins[i].skip and not byName[plugins[i].lname] then byName[plugins[i].lname] = i end end
        local direct = {}
        for i, pl in ipairs(plugins) do
            direct[i] = {}
            for _, m in ipairs(pl.masters) do local k = byName[lower(m)]; if k and k ~= i then direct[i][#direct[i] + 1] = k end end
        end
        local closure = {}
        local function clo(i, stack)
            if closure[i] then return closure[i] end
            stack = stack or {}
            if stack[i] then return {} end
            stack[i] = true
            local set = {}
            for _, k in ipairs(direct[i]) do
                set[k] = true
                for x in pairs(clo(k, stack)) do set[x] = true end
            end
            stack[i] = nil
            closure[i] = set
            return set
        end
        -- who owns each journal id: grouped by id (sorted), candidates in plugin order
        local defsById, order = {}, {}
        for _, j in ipairs(jdefs) do tick()
            if not defsById[j.lid] then defsById[j.lid] = {}; order[#order + 1] = j.lid end
            insert(defsById[j.lid], j)
        end
        sort(order)
        local owners = {}
        for _, lid in ipairs(order) do tick()
            local defs = defsById[lid]
            sort(defs, function(a, b) return a.plugin < b.plugin end)
            local cand, vanilla = {}, false
            for _, j in ipairs(defs) do
                if not plugins[j.plugin].skip and cand[#cand] ~= j.plugin then cand[#cand + 1] = j.plugin end
                if VANILLA[plugins[j.plugin].lname] then vanilla = true end
            end
            if #cand > 0 and not vanilla then
                -- the owner is a plugin no other candidate depends on; among several (two unrelated mods both define the
                -- journal, e.g. a companion mod adding lines to another mod's quest) the one writing most of its journal
                -- entries -- not simply the one that loads first
                local pick, best = cand[1], -1
                for a = 1, #cand do
                    local root = true
                    for b2 = 1, #cand do if b2 ~= a and clo(cand[a])[cand[b2]] then root = false; break end end
                    if root then
                        local n = qkw[lid .. '\0' .. cand[a]] or 0
                        if n > best then pick, best = cand[a], n end
                    end
                end
                owners[#owners + 1] = { lid = lid, plugin = pick, disp = defs[1].disp }
            end
        end
        nModQuests = #owners
        tick()
        local function builtinSlug(ln)
            if ln == 'tr_mainland.esm' or ln == 'tr_preview.esm' or ln == 'tamriel_data.esm' then return 'tamriel_rebuilt' end
            if ln == 'cyrodiil_main.esm' or ln == 'cyr_main.esm' then return 'project_cyrodiil' end
            if ln == 'sky_main.esm' then return 'province_skyrim' end
            return nil
        end
        local srcList, srcByKey, srcOf = {}, {}, {}
        for o, own in ipairs(owners) do tick()
            local pl = plugins[own.plugin]
            local key, title
            local bi = builtinSlug(pl.lname)
            if bi then key = bi
            else
                local mi = modIndex(own.plugin)
                title = modTitles[mi] or pl.stem
                key = 'src_' .. slugify(title)
                local ex = srcByKey[key]
                if ex and ex.title and ex.title ~= title then key = key .. '_' .. slugify(pl.stem) end
            end
            local src = srcByKey[key]
            if not src then
                src = { key = key, title = title, plugins = {}, pset = {}, ids = {}, order = #srcList + 1 }
                srcByKey[key] = src
                srcList[#srcList + 1] = src
            end
            if not src.pset[pl.name] then src.pset[pl.name] = true; src.plugins[#src.plugins + 1] = pl.name end
            src.ids[#src.ids + 1] = own.lid
            srcOf[o] = src
        end
        -- categories
        local qnameOf = {}
        for _, q in ipairs(qnames) do tick()
            local cur = qnameOf[q.lid]
            if not cur or q.plugin < cur.plugin then qnameOf[q.lid] = q end
        end
        local settersOf = {}
        for _, s in ipairs(setters) do tick() settersOf[s.lid] = settersOf[s.lid] or {}; insert(settersOf[s.lid], s) end
        for _, l in pairs(settersOf) do tick()
            for i, s in ipairs(l) do s.seq = i end
            sort(l, function(a, b) if a.plugin ~= b.plugin then return a.plugin < b.plugin end return a.seq < b.seq end)
        end
        local ovs = {}
        for _, kv in ipairs(catOv) do
            local lv = lower(kv.val)
            local o = { pat = kv.key }
            if lv == 'main' then o.kind, o.val = 'c', 'Main Quest'
            elseif lv == 'daedric' then o.kind, o.val = 'c', 'Daedric Quests'
            elseif lv == 'vampire' then o.kind, o.val = 'c', 'Vampire Quests'
            elseif lv == 'bounty' then o.kind, o.val = 'c', 'Bounty'
            elseif lv == 'misc' then o.kind, o.val = 'c', CAT_MISC
            elseif factionOf(kv.val) then o.kind, o.val = 'f', FNAME[factionOf(kv.val)] end
            if o.kind then ovs[#ovs + 1] = o end
        end
        local cats = {}
        for o, own in ipairs(owners) do tick()
            local lid = own.lid
            local q = qnameOf[lid]
            local name = q and q.text or ''
            local forced
            for _, ov in ipairs(ovs) do
                local hit
                if sub(ov.pat, 1, 4) == 'src:' then
                    local s = srcOf[o]
                    hit = lower(s.title or s.key) == trim(sub(ov.pat, 5))
                else hit = glob(ov.pat, lid) end
                if hit then forced = { lid = lid, kind = ov.kind, value = ov.val } end
            end
            if forced then cats[#cats + 1] = forced
            elseif not cfg.noCategories then
                local score = {}
                for k = 1, NF + 4 do score[k] = 0 end
                local ln = lower(name)
                for f = 1, NF do
                    local hit = false
                    for _, w in ipairs(FPFX[f]) do if nameHasPrefix(ln, w) then score[f] = score[f] + 6; hit = true; break end end
                    if hit then break end
                end
                if sub(ln, 1, 10) == 'main quest' or sub(ln, 1, 14) == 'the main quest' then score[NF + 1] = score[NF + 1] + 6 end
                if countDaedra(name) > 0 then score[NF + 2] = score[NF + 2] + 4
                elseif (qdae[lid] or 0) >= 4 then score[NF + 2] = score[NF + 2] + 4 end
                if find(ln, 'vampir', 1, true) then score[NF + 3] = score[NF + 3] + 4 end
                do
                    local bb = ln:gsub('^%s+', '')
                    if (sub(bb, 1, 6) == 'bounty' or sub(bb, 1, 6) == 'wanted') and not isWordByte(byte(bb, 7)) then score[NF + 4] = score[NF + 4] + 4 end
                end
                local dn, fn, sc = 0, 0, 0
                for _, st in ipairs(settersOf[lid] or {}) do
                    local f = factionOf(st.dnam)
                    if f and dn < 6 then dn = dn + 3; score[f] = score[f] + 3 end
                    f = factionOf(st.fnam)
                    if f and fn < 3 then fn = fn + 1; score[f] = score[f] + 1 end
                    if sc < 4 then
                        if st.scFac then sc = sc + 4; score[st.scFac] = score[st.scFac] + 4
                        elseif st.bare and factionOf(st.fnam) then sc = sc + 4; local ff = factionOf(st.fnam); score[ff] = score[ff] + 4 end
                    end
                end
                local top
                for k = 1, NF + 4 do if score[k] > 0 and (not top or score[k] > score[top]) then top = k end end
                if top and score[top] >= 4 then
                    local ntop = 0
                    for k = 1, NF + 4 do if score[k] == score[top] then ntop = ntop + 1 end end
                    if ntop == 1 then
                        cats[#cats + 1] = { lid = lid, kind = top <= NF and 'f' or 'c', value = top <= NF and FNAME[top] or CATN[top - NF] }
                    end
                end
            end
        end

        -- Questman Suite: FACTION ANALYSIS. The category guess above only knows a fixed list of vanilla factions. This pass
        -- works with the REAL faction records of the load order instead, so province guilds ("Cyrodiil Fighters Guild",
        -- T_Cyr_FightersGuild) and mod factions (Ratcatchers Guild, Astrologians Guild, ...) are found as what they are.
        -- Evidence per quest: the quest name ("Ratcatchers Guild: Catch a Rat") +6, player-faction commands in the scripts
        -- that set the journal (PCRaiseRank / PCJoinFaction / ModPCFacRep ...) +4, the player-faction filter of those
        -- dialogue lines +3, the speaker's faction filter +1 and the speaker's own faction +1. Output: one line per quest,
        --   id <TAB> f <TAB> faction id <TAB> score <TAB> evidence      or      id <TAB> c <TAB> category
        -- and the factions used: id <TAB> label <TAB> house(1|0) <TAB> province <TAB> qualified(1|0).
        if not cfg.noFactions then
            local function actorLand(id)       -- landscape name of the cell an NPC stands in (first placement)
                if opts.actorLandOf then return opts.actorLandOf(id) end   -- tests: the game's own placement data
                local bb = bases[id]
                if not bb or not bb.cells or bb.cells == NONE or #bb.cells == 0 then return nil end
                local c = cells[bb.cells[1]]
                return c and c.land and landNames[c.land] or nil
            end
            local function actorCompanion(id)  -- the NPC runs a companion (follower) script
                local bb = bases[id]
                return bb and bb.script and compScripts[bb.script] or false
            end
            local qi, fl, n = M.analyzeFactions({ owners = owners, qnameOf = qnameOf, settersOf = settersOf, facts = facts, bases = bases,
                plugins = plugins, pluginLand = pluginLand, modTitles = modTitles, modIndex = modIndex, qdae = qdae, qkw = qkw, tick = tick,
                actorLand = actorLand, actorCompanion = actorCompanion, builtinSlug = builtinSlug, compPlugins = compPlugins })
            questInfoLines, factionLines, nQuestInfo = qi, fl, n
        end
        sort(cats, function(a, b) return a.lid < b.lid end)
        for _, c in ipairs(cats) do categoryLines[#categoryLines + 1] = c.lid .. '\t' .. c.kind .. '\t' .. c.value end
        sort(srcList, function(a, b)
            local x, y = lower(a.title or a.key), lower(b.title or b.key)
            if x ~= y then return x < y end
            return a.order < b.order
        end)
        for _, s in ipairs(srcList) do
            sources[#sources + 1] = { key = s.key, title = s.title, plugin = concat(s.plugins, ', '), ids = concat(s.ids, '\n'), count = #s.ids }
        end
    end
    tick()

    -- ------------------------------------------------------------------------------------------- report
    local rep = {}
    do
        rep[#rep + 1] = fmt('Questman world index: %d plugins (%d readable), %d NPCs, %d places, %d unique items, %d books, %d mod quests.',
            #plugins, #readable, #npcLines, #placeLines, #itemLines, #bookLines, nModQuests)
        local unreadable = {}
        for _, pl in ipairs(plugins) do if pl.skip then unreadable[#unreadable + 1] = pl.name end end
        if #unreadable > 0 then rep[#rep + 1] = 'Not readable (not a TES3 plugin, or not in the data folders): ' .. concat(unreadable, ', ') end
        rep[#rep + 1] = ''
        rep[#rep + 1] = 'Landscapes:'
        for i, n in ipairs(landNames) do
            local ne, nc = 0, 0
            for _, c in ipairs(cells) do tick() if c.land == i then if c.interior then nc = nc + 1 else ne = ne + 1 end end end
            rep[#rep + 1] = fmt('  %s: %d outdoor cells, %d interiors', n, ne, nc)
        end
        rep[#rep + 1] = ''
        rep[#rep + 1] = 'Mods found:'
        for _, t in ipairs(modTitles) do rep[#rep + 1] = '  ' .. t end
        if cfg.check and cfg.check ~= '' then
            rep[#rep + 1] = ''
            rep[#rep + 1] = 'NPC check:'
            for nm in cfg.check:gmatch('[^,]+') do
                nm = trim(nm)
                local hits = 0
                for _, b in ipairs(baseList) do tick()
                    if b.type == TY_NPC and b.name and (ieq(b.name, nm) or ieq(b.id, nm)) then
                        hits = hits + 1
                        local where = {}
                        for k = 1, math.min(#b.cells, 3) do
                            local ci = b.cells[k]
                            local a = cellArea(ci)
                            where[#where + 1] = cellLabel(ci) .. (a and (' -> ' .. (landNames[areas[a].land] or '?') .. ' / ' .. areas[a].region .. ' / ' .. areas[a].name) or '')
                        end
                        rep[#rep + 1] = fmt('  %s [id %s] deleted=%s placed=%d removed-from=%s placed-by-script=%s  %s', b.name, b.id, tostring(b.deleted == true),
                            b.nrefs, b.lastcell1 and cellLabel(b.lastcell1) or '-', tostring(b.scripted == true), concat(where, ' | '))
                    end
                end
                if hits == 0 then rep[#rep + 1] = '  ' .. nm .. ': NO NPC RECORD WITH THIS NAME FOUND' end
            end
        end
    end

    report('done', 1)
    local function block(lines) if #lines == 0 then return '' end return concat(lines, '\n') .. '\n' end
    return {
        mods = modTitles,
        npcs = block(npcLines),
        places = block(placeLines),
        items = block(itemLines),
        books = block(bookLines),
        landPlugins = block(landPluginLines),
        landRegions = block(landRegionLines),
        sources = sources,
        categories = block(categoryLines),
        questInfo = block(questInfoLines),
        factions = block(factionLines),
        report = concat(rep, '\n'),
        stats = { plugins = #plugins, readable = #readable, npcs = #npcLines, places = #placeLines, items = #itemLines,
                  books = #bookLines, quests = nModQuests, sources = #sources, refs = nrefs, cells = #cells },
    }
end

return M
