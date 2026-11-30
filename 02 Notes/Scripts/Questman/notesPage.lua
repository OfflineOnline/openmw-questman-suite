-- questman: "Notes" tab (PLAYER context). Your own notes, grouped by category, with a "+" button to add one.
--
-- Left:  search box + "+" button, then the notes grouped under collapsible category headers.
-- Right: editor for the selected note -- title, category chips, (for trainers) a skill picker, "where"
--        line, free text, and a live list of clickable links to every topic / quest the note mentions.
--
-- WHY a separate module: ui.lua's main chunk is at Lua 5.1's 200-local cap, so the page lives here and
-- ui.lua only holds ONE local for it. ui.lua hands us what we need through M.init(ctx).
--
-- Storage: the notes live in the SAVE GAME. The data side (ext/notes.lua) owns the state table and writes it in onSave /
-- reads it in onLoad (the same way TodoNotes does); this page edits that live table (ctx.state()) and calls
-- ctx.changed() so the pinned HUD list follows.

local ui = require('openmw.ui')
local util = require('openmw.util')
local core = require('openmw.core')
local I = require('openmw.interfaces')
local async = require('openmw.async')

local uiSearch = require('scripts.questman.uiSearch')
local uiScroll = require('scripts.questman.uiScroll')

local v2 = util.vector2
local l10n = core.l10n('QuestmanNotes')

local M = {}
local ctx   -- injected by ui.lua (M.init)

-- ---- constants ---------------------------------------------------------------------------------------
local CATS = { 'trainer', 'place', 'npc', 'quest', 'item', 'other' }   -- display order of the groups + chips
local LIST_FRAC = 0.32     -- list pane share of the window width (fixed: no divider drag on this page)
local ROW_H = 20           -- list row height (note rows and category headers)
local FIELD_H = 24         -- single-line edit field height
local BTN_H = 18           -- inner height of a components.button (outer = +2*4 frame = 26)
local BTN_OUTER_H = 26
local LABEL_W = 64         -- width of the "Title:" / "Where:" / "Skill:" label column
local MAX_MENTIONS = 40    -- hard cap while scanning

-- Vanilla skills, used only if core.stats.Skill.records can't be read.
local FALLBACK_SKILLS = {
    'block', 'armorer', 'mediumarmor', 'heavyarmor', 'bluntweapon', 'longblade', 'axe', 'spear', 'athletics',
    'enchant', 'destruction', 'alteration', 'illusion', 'conjuration', 'mysticism', 'restoration', 'alchemy',
    'unarmored', 'security', 'sneak', 'acrobatics', 'lightarmor', 'shortblade', 'marksman', 'mercantile',
    'speechcraft', 'handtohand',
}

-- ---- state -------------------------------------------------------------------------------------------
local S = {
    notes = nil,          -- array of notes (the shared state's table)
    nextId = 1,
    selected = nil,       -- selected note id
    query = '',           -- list search text
    collapsed = {},       -- [catKey] = true when that group is folded
    lastCat = 'trainer',  -- category a new note starts in
    offset = 0,           -- list scroll
    contentH = 0,         -- full list content height
    rows = {},            -- the displayed list rows (headers + notes)
    shown = 0,            -- note rows displayed (status counter)
    typing = false,       -- an edit field has keyboard focus (ui.lua then ignores its hotkeys)
    armed = false,        -- the Delete button was clicked once ("Really?")
    pickOpen = false,     -- the recent-contacts list is unfolded
    reveal = false,       -- scroll the selected note into view on the next build
    selQuest = nil,       -- id of the selected Questman-pinned quest (not saved)
    links = {},           -- mentions of the selected note (see computeMentions)
    linkRows = 3,         -- link rows reserved in the editor
}

-- ---- helpers -----------------------------------------------------------------------------------------
local function cb(fn) return async:callback(fn) end

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

local function cat(key)
    for _, c in ipairs(CATS) do if c == key then return key end end
    return 'other'
end

function M.label(key, args) return l10n(key, args) end
local function catLabel(key) return l10n('cat_' .. key) end   -- Notes' OWN categories (trainer / place / npc ...)

-- Skills as { id, name }, sorted by their localized name. Built once.
local skillList, skillNames
local function skills()
    if skillList then return skillList end
    local list = {}
    pcall(function()
        for _, rec in ipairs(core.stats.Skill.records) do
            if rec.id and rec.name and rec.name ~= '' then list[#list + 1] = { id = rec.id, name = rec.name } end
        end
    end)
    if #list == 0 then
        for _, id in ipairs(FALLBACK_SKILLS) do list[#list + 1] = { id = id, name = id:sub(1, 1):upper() .. id:sub(2) } end
    end
    table.sort(list, function(a, b) return uiSearch.lessIgnoreCase(a.name, b.name) end)
    skillList, skillNames = list, {}
    for _, sk in ipairs(list) do skillNames[sk.id] = sk.name end
    return list
end

local function skillName(id)
    skills()
    return skillNames[id] or id
end

local function displayTitle(n)
    return (n.title ~= '') and n.title or l10n('untitled')
end

local function noteById(id)
    if not S.notes or not id then return nil end
    for _, n in ipairs(S.notes) do if n.id == id then return n end end
    return nil
end

-- Quests pinned in Questman (star in the Quests tab), plus any quest already pinned to the HUD.
local PICK_MAX = 6
local function PICK_EXTRA()   -- height taken by the recent-contacts button / list (shrinks the mentions box)
    local r = #((S.st and S.st.recent) or {})
    if r == 0 then return 0 end
    return (BTN_OUTER_H + 4) + (S.pickOpen and math.min(r, PICK_MAX) * (BTN_OUTER_H + 2) or 0)
end

local function clipText(s, n)   -- shorten for a button label; never leaves half a UTF-8 character behind
    s = tostring(s or '')
    if #s <= n then return s end
    local head = s:sub(1, n)
    local tail = head:match('[\192-\255][\128-\191]*$')
    if tail then
        local lead = tail:byte(1)
        if #tail < (lead >= 240 and 4 or lead >= 224 and 3 or 2) then head = head:sub(1, #head - #tail) end
    end
    return head .. '...'
end

-- What the NPC add-on's generated list knows about somebody (trained skills with levels), if it is installed.
local function trainerInfo(id)
    local out
    pcall(function()
        local D = require('scripts.questman.npcData')
        if not D.available() then return end
        local it = D.byId(id)
        if it and it.info and it.info.T then out = { skills = it.info.T, levels = it.info.TL or {} } end
    end)
    return out
end

local function pinnedQuests()
    local out = {}
    pcall(function()
        for _, q in ipairs(ctx.getQuests() or {}) do
            if q.pinned or (S.st and S.st.qhud[q.id]) then out[#out + 1] = q end
        end
    end)
    table.sort(out, function(a, b) return uiSearch.lessIgnoreCase(a.name or '', b.name or '') end)
    return out
end

local function questById(id)
    for _, q in ipairs(pinnedQuests()) do if q.id == id then return q end end
end

-- ---- state (shared with the data side, saved with the save game) -------------------------------------------
local function sync()
    local st = ctx.state()
    S.st = st
    S.notes = st.notes          -- same tables as the data side: edits are saved automatically
    S.collapsed = st.collapsed
    S.nextId = st.nextId
    S.selected = st.selected
    S.lastCat = st.lastCat
end
local function loadNotes() sync() end

local function touchHud(n)
    if n and not n.pinned then return end
    pcall(ctx.changed)
end

local function saveNotes(n)
    if S.st then S.st.nextId = S.nextId end
    touchHud(n)
end

local function saveMeta()
    if S.st then S.st.selected = S.selected; S.st.lastCat = S.lastCat end
end

-- ---- mentions: topics / quests named inside a note --------------------------------------------------
local function isWordChar(c)
    return c ~= nil and c ~= '' and c:match('[%w_\128-\255]') ~= nil
end

-- `needle` occurs in `hay` as a whole word (so "work" does not match "network").
local function containsWord(hay, needle)
    local from = 1
    while true do
        local a, b = hay:find(needle, from, true)
        if not a then return false end
        if not isWordChar(a > 1 and hay:sub(a - 1, a - 1) or '') and not isWordChar(hay:sub(b + 1, b + 1)) then
            return true
        end
        from = a + 1
    end
end

-- Generic vanilla dialogue topics that would match ordinary words in almost any note ("training", "work").
local GENERIC_TOPICS = {
    ['work'] = true, ['training'] = true, ['travel'] = true, ['services'] = true, ['service'] = true,
    ['background'] = true, ['latest rumors'] = true, ['little advice'] = true, ['little secret'] = true,
    ['specific place'] = true, ['my trade'] = true, ['spells'] = true, ['spell'] = true, ['opinion'] = true,
    ['join'] = true, ['rumors'] = true, ['friends'] = true, ['persuasion'] = true,
}

local lowCache = setmetatable({}, { __mode = 'k' })
local function lowName(item)
    local c = lowCache[item]
    if c == nil then c = uiSearch.lower(item.name or ''); lowCache[item] = c end
    return c
end

-- Every accumulated topic and every quest whose full name appears in the note's title / where / text.
-- Longer (more specific) names first. Never throws: a data-layer hiccup just means no links.
local function computeMentions(n)
    local out = {}
    pcall(function()
        local hay = uiSearch.lower(n.title .. '\n' .. n.where .. '\n' .. n.text)
        if #hay < 4 then return end
        local seen = {}
        local function scan(list, kind)
            for _, item in ipairs(list or {}) do
                local low = lowName(item)
                if #low >= 4 and not GENERIC_TOPICS[low] and not seen[kind .. low] and containsWord(hay, low) then
                    seen[kind .. low] = true
                    out[#out + 1] = { kind = kind, id = item.id, name = item.name }
                    if #out >= MAX_MENTIONS then return end
                end
            end
        end
        scan(ctx.getQuests(), 'quest')
        scan(ctx.getTopics(), 'topic')
    end)
    table.sort(out, function(a, b)
        if #a.name ~= #b.name then return #a.name > #b.name end
        return uiSearch.lessIgnoreCase(a.name, b.name)
    end)
    return out
end

-- ---- node lookup -------------------------------------------------------------------------------------
-- Full path (from the root) of a node inside the notes page.
local function pagePath(...)
    local path = {}
    for _, p in ipairs(ctx.panesPath) do path[#path + 1] = p end
    path[#path + 1] = 'notesPage'
    for _, p in ipairs({ ... }) do path[#path + 1] = p end
    return path
end
local function N(...) return ctx.nodeByPath(unpack(pagePath(...))) end

-- ---- list --------------------------------------------------------------------------------------------
local function searchTextOf(item)
    local n = item.note
    return n.where .. '\n' .. n.text .. '\n' .. catLabel(n.cat) .. '\n' .. (n.skill ~= '' and skillName(n.skill) or '')
end

local function sortGroup(group, key)
    table.sort(group, function(a, b)
        if key == 'trainer' then
            local sa, sb = a.skill ~= '' and skillName(a.skill) or '~', b.skill ~= '' and skillName(b.skill) or '~'
            if sa ~= sb then return uiSearch.lessIgnoreCase(sa, sb) end
        end
        return uiSearch.lessIgnoreCase(displayTitle(a), displayTitle(b))
    end)
end

-- Fills S.rows / S.contentH / S.shown. Searching = one flat ranked list (name hits first); otherwise
-- notes sit under their category header, folded groups only show the header.
local function buildRows()
    local rows = {}
    if uiSearch.isActive(S.query) then
        -- fresh proxy items each time: uiSearch caches the lowered name/text per item table, and notes are edited
        local items = {}
        for i, n in ipairs(S.notes) do items[i] = { name = displayTitle(n), note = n } end
        for _, q in ipairs(pinnedQuests()) do items[#items + 1] = { name = q.name or '?', quest = q } end
        local found = uiSearch.search(uiSearch.index(items, function(item) return item.note and searchTextOf(item) or '' end), S.query)
        for _, it in ipairs(found.byName) do rows[#rows + 1] = { note = it.note, quest = it.quest } end
        for _, it in ipairs(found.byText) do rows[#rows + 1] = { note = it.note, quest = it.quest } end
        S.shown = #rows
    else
        local pq = pinnedQuests()
        if #pq > 0 then
            local folded = S.collapsed.pquests == true
            rows[#rows + 1] = { header = 'pquests', count = #pq, folded = folded }
            if not folded then for _, q in ipairs(pq) do rows[#rows + 1] = { quest = q } end end
        end
        for _, key in ipairs(CATS) do
            local group = {}
            for _, n in ipairs(S.notes) do if n.cat == key then group[#group + 1] = n end end
            if #group > 0 then
                sortGroup(group, key)
                local folded = S.collapsed[key] == true
                rows[#rows + 1] = { header = key, count = #group, folded = folded }
                if not folded then
                    for _, n in ipairs(group) do rows[#rows + 1] = { note = n } end
                end
            end
        end
        S.shown = #S.notes   -- folded groups still count
    end
    S.rows = rows
    S.contentH = #rows * ROW_H
end

local function listDims(s)
    local listW = math.max(160, math.floor(s.innerW * LIST_FRAC))
    local detailW = s.innerW - listW - ctx.L.DETAIL_GAP - 2
    return listW, detailW, s.contentH - ctx.L.SEARCH_H - ctx.L.STATUS_H
end

local function counterText() return S.shown .. ' / ' .. #S.notes end

local refreshList   -- forward (row click handlers reach it)

local function selectNote(id)
    S.selected = id
    S.selQuest = nil
    S.armed = false
    saveMeta()
    ctx.rebuild()
end

local function rowNode(row, W)
    local c = ctx.components
    if row.header then
        local key = row.header
        local label = (row.folded and '+ ' or '- ') .. catLabel(key) .. ' (' .. row.count .. ')'
        return {
            type = ui.TYPE.Flex,
            props = { horizontal = true, size = v2(W, ROW_H), autoSize = false, arrange = ui.ALIGNMENT.Center },
            content = ui.content {
                { props = { size = v2(ctx.L.ICON_MARGIN + 2, 0) } },
                c.subtitle(label),
            },
            events = { mouseClick = cb(function()
                S.collapsed[key] = (not S.collapsed[key]) or nil
                saveMeta()
                refreshList()
            end) },
        }
    end
    if row.quest then
        local q = row.quest
        local on = S.st.qhud[q.id] == true
        local sel = (S.selected == nil and S.selQuest == q.id)
        local cells = {
            { props = { size = v2(ctx.L.PAD + 6, 0) } },
            { type = ui.TYPE.Text, template = I.MWUI.templates.textNormal,
              props = { text = (on and '* ' or '') .. (q.name or '?'), textColor = sel and c.WHITE or c.fontColors().normal } },
        }
        return {
            type = ui.TYPE.Flex,
            props = { horizontal = true, size = v2(W, ROW_H), autoSize = false, arrange = ui.ALIGNMENT.Center },
            content = ui.content(cells),
            events = { mouseClick = cb(function()
                S.selected = nil; S.selQuest = q.id; S.armed = false; S.pickOpen = false
                saveMeta(); ctx.rebuild()
            end) },
        }
    end
    local n = row.note
    local id = n.id
    local color = (id == S.selected) and c.WHITE or c.fontColors().normal
    if n.done then color = c.GRAY end
    local mark = (n.done and '[x] ' or '') .. (n.pinned and '* ' or '')
    local cells = {
        { props = { size = v2(ctx.L.PAD + 6, 0) } },
        { type = ui.TYPE.Text, template = I.MWUI.templates.textNormal, props = { text = mark .. displayTitle(n), textColor = color } },
    }
    if n.where ~= '' then
        cells[#cells + 1] = { props = { size = v2(6, 0) } }
        cells[#cells + 1] = { type = ui.TYPE.Text, template = I.MWUI.templates.textNormal,
                              props = { text = n.where:gsub('%s*\n.*$', ''), textColor = c.GRAY, textSize = 14 } }
    end
    return {
        type = ui.TYPE.Flex,
        props = { horizontal = true, size = v2(W, ROW_H), autoSize = false, arrange = ui.ALIGNMENT.Center },
        content = ui.content(cells),
        events = { mouseClick = cb(function() selectNote(id) end) },
    }
end

local function rowNodes(W)
    local nodes = {}
    for i, row in ipairs(S.rows) do nodes[i] = rowNode(row, W) end
    return nodes
end

-- Partial refresh of ONLY the list (title / search typing): keeps the focused edit field alive.
refreshList = function()
    local menu = ctx.getMenu()
    if not menu or not S.notes then return end
    local s = ctx.sizes()
    local listW, _, viewH = listDims(s)
    buildRows()
    S.offset = uiScroll.clamp(S.offset, S.contentH, viewH)
    local inner = N('noteLeftCol', 'noteList', 'noteListVp', 'noteListInner')
    if inner then
        inner.content = ui.content(rowNodes(listW - ctx.L.BAR_W))
        inner.props.position = v2(0, -S.offset)
    end
    local bar = N('noteLeftCol', 'noteList', 'noteListBar')
    if bar then
        local t = uiScroll.thumb(S.contentH, viewH, viewH - 2 * ctx.L.ARROW_H, S.offset)
        bar.props = bar.props or {}
        bar.props.visible = t.visible
    end
    local counter = N('noteLeftCol', 'noteStatus', 'noteCounter')
    if counter then counter.props.text = counterText() end
    pcall(menu.update, menu)
end

local function applyOffset()
    local menu = ctx.getMenu()
    if not menu then return end
    local _, _, viewH = listDims(ctx.sizes())
    S.offset = ctx.applyScrollPane {
        offset = S.offset, contentH = S.contentH, viewH = viewH, el = menu, find = ctx.nodeByPath,
        inner = pagePath('noteLeftCol', 'noteList', 'noteListVp', 'noteListInner'),
        thumb = pagePath('noteLeftCol', 'noteList', 'noteListBar', 'thumb'),
    }
end

-- Mouse wheel over the page scrolls the list.
function M.scrollBy(delta)
    if not S.notes then return end
    local _, _, viewH = listDims(ctx.sizes())
    S.offset = uiScroll.clamp(S.offset + delta, S.contentH, viewH)
    applyOffset()
end

function M.isTyping() return S.typing end

-- ---- actions -----------------------------------------------------------------------------------------
local function addNote()
    loadNotes()
    local n = { id = S.nextId, title = '', cat = S.lastCat, skill = '', where = '', text = '', auto = true }
    S.nextId = S.nextId + 1
    S.notes[#S.notes + 1] = n
    S.selected = n.id
    S.query = ''
    S.collapsed[n.cat] = nil
    S.armed = false
    S.reveal = true
    S.pickOpen = #(S.st.recent or {}) > 0 and (n.cat == 'trainer' or n.cat == 'npc')
    saveNotes(n)
    saveMeta()
    ctx.rebuild()
end

local function deleteNote(n)
    if not S.armed then   -- first click arms ("Really?"), second deletes
        S.armed = true
        ctx.rebuild()
        return
    end
    for i, x in ipairs(S.notes) do
        if x.id == n.id then table.remove(S.notes, i); break end
    end
    S.selected = nil
    S.armed = false
    saveNotes()
    saveMeta()
    ctx.rebuild()
end

local function setCategory(n, key)
    n.cat = key
    if n.title == '' and n.where == '' and n.text == '' then S.pickOpen = #(S.st.recent or {}) > 0 and (key == 'trainer' or key == 'npc') end
    S.lastCat = key
    S.collapsed[key] = nil
    S.armed = false
    S.reveal = true
    saveNotes(n)
    saveMeta()
    ctx.rebuild()
end

-- Fill a note from somebody you talked to: where they stand, their name, and (trainers) what they teach.
local function skillIdFor(name)
    local key = tostring(name):lower():gsub('[%s%-]', '')
    for _, sk in ipairs(skills()) do
        if sk.id:lower():gsub('[%s%-]', '') == key or sk.name:lower():gsub('[%s%-]', '') == key then return sk.id end
    end
end

local function applyContact(n, ct)
    if ct.where and ct.where ~= '' then n.where = ct.where end
    local line = ct.name
    local info = trainerInfo(ct.id)
    if n.cat == 'trainer' and info then
        local parts = {}
        for i, sk in ipairs(info.skills) do parts[#parts + 1] = sk .. (info.levels[i] and (' ' .. info.levels[i]) or '') end
        line = ct.name .. ' - ' .. table.concat(parts, ', ')
        local sid = skillIdFor(info.skills[1])
        if sid then
            n.skill = sid
            if n.auto or n.title == '' then n.title = skillName(sid); n.auto = true end
        end
    elseif n.cat == 'npc' or (n.cat == 'trainer' and n.title == '') then
        if n.auto or n.title == '' then n.title = ct.name; n.auto = true end
    end
    if n.cat ~= 'npc' and not n.text:find(ct.name, 1, true) then
        n.text = (n.text ~= '' and (n.text .. '\n') or '') .. line
    end
    S.pickOpen = false
    S.armed = false
    S.reveal = true
    saveNotes(n)
    ctx.rebuild()
end

-- Step through the skills: 0 = none, then every skill, wrapping. A note whose title is still automatic
-- (never typed by hand) is renamed after the skill, so picking "Armorer" gives a note called "Armorer".
local function cycleSkill(n, dir)
    local list = skills()
    local idx = 0
    for i, sk in ipairs(list) do if sk.id == n.skill then idx = i; break end end
    idx = (idx + dir) % (#list + 1)
    n.skill = (idx == 0) and '' or list[idx].id
    if n.auto or n.title == '' then
        n.title = (idx == 0) and '' or list[idx].name
        n.auto = true
    end
    S.armed = false
    S.reveal = true
    saveNotes(n)
    ctx.rebuild()
end

-- ---- detail (editor) ---------------------------------------------------------------------------------
local function label(text)
    return {
        type = ui.TYPE.Widget, props = { size = v2(LABEL_W, FIELD_H) },
        content = ui.content {
            { type = ui.TYPE.Text, template = I.MWUI.templates.textNormal,
              props = { text = text, textColor = ctx.components.LABEL_COLOR,
                        relativePosition = v2(0, 0.5), anchor = v2(0, 0.5) } },
        },
    }
end

-- A bordered single-line edit field. The change handler writes the typed text back into the field's own
-- props first (else menu:update() re-syncs it to the stale layout and blanks it -- see ui.lua searchBox).
local function editLine(name, text, width, onChange)
    local input
    input = {
        name = name,
        template = I.MWUI.templates.textEditLine,
        props = {
            text = text, textColor = ctx.components.WHITE,
            relativeSize = v2(1, 0), size = v2(-12, 0), position = v2(6, 0),
            relativePosition = v2(0, 0.5), anchor = v2(0, 0.5),
        },
        events = {
            textChanged = cb(function(t) input.props.text = t; onChange(t) end),
            focusGain = cb(function() S.typing = true end),
            focusLoss = cb(function() S.typing = false end),
        },
    }
    return { type = ui.TYPE.Widget, props = { size = v2(width, FIELD_H) }, content = ctx.components.framed { input } }
end

-- Clickable mention rows (topics / quests the note names) inside the fixed-height 'noteLinks' box.
local function linkNodes(W)
    local c = ctx.components
    local nodes = {}
    local links = S.links
    local room = S.linkRows
    local shown = (#links > room) and (room - 1) or #links
    for i = 1, shown do
        local lk = links[i]
        local text = (lk.kind == 'quest') and (l10n('link_quest') .. lk.name) or lk.name
        local go = (lk.kind == 'quest') and ctx.openQuest or ctx.openTopic
        local id = lk.id
        nodes[#nodes + 1] = {
            type = ui.TYPE.Flex,
            props = { horizontal = true, size = v2(W, ctx.L.TPC_ROW_H), autoSize = false, arrange = ui.ALIGNMENT.Center },
            content = ui.content { c.link(text, function() go(id) end) },
        }
    end
    if #links > shown then
        nodes[#nodes + 1] = c.textLine(l10n('link_more', { count = #links - shown }), c.GRAY)
    elseif #links == 0 then
        nodes[#nodes + 1] = c.textLine(l10n('links_none'), c.GRAY)
    end
    return nodes
end

local function refreshLinks(n)
    S.links = computeMentions(n)
    local box = N('noteDetail', 'noteForm', 'noteLinks')
    local menu = ctx.getMenu()
    if box and menu then
        box.content = ui.content(linkNodes(box.props.size.x))
        pcall(menu.update, menu)
    end
end

-- While typing, re-scan for mentions only at word ends (a scan per letter would be wasteful).
local function maybeRefreshLinks(n, typed)
    if typed == '' or not isWordChar(typed:sub(-1)) then refreshLinks(n) end
end

-- HUD settings (shown when no note is selected)
local POS_ORDER = { 'tr', 'r', 'br', 'bl', 'tl' }
local SIZES = { 14, 16, 18, 20, 24 }
local WIDTHS = { 220, 300, 380, 460, 560 }

local function cycle(list, cur)
    for i, v in ipairs(list) do if v == cur then return list[i % #list + 1] end end
    return list[1]
end

local function buildHudView(W, H)
    local c = ctx.components
    local PAD = ctx.L.PAD
    local IW = W - 2 * PAD - ctx.L.BAR_W
    local h = S.st.hud
    local rows = {}
    local function push(node) rows[#rows + 1] = node end
    local function gap(x) push({ props = { size = v2(0, x) } }) end
    local function onoff(v) return v and l10n('on') or l10n('off') end
    local function change(fn) fn(); touchHud(); ctx.rebuild() end
    local function row(text, active, fn)
        push({ type = ui.TYPE.Flex, props = { horizontal = true, size = v2(IW, BTN_OUTER_H), autoSize = false },
               content = ui.content { c.button(text, function() change(fn) end, { width = IW - 8, height = BTN_H, active = active }) } })
    end
    push(c.paragraph(#S.notes == 0 and l10n('empty_hint') or l10n('select_hint'), IW))
    gap(10)
    push(c.subtitle(l10n('hud_title')))
    gap(4)
    row(l10n('hud_show') .. ': ' .. onoff(h.on), h.on, function() h.on = not h.on end)
    row(l10n('hud_pos') .. ': ' .. l10n('hud_pos_' .. h.pos), false, function() h.pos = cycle(POS_ORDER, h.pos) end)
    row(l10n('hud_size') .. ': ' .. h.size, false, function() h.size = cycle(SIZES, h.size) end)
    row(l10n('hud_width') .. ': ' .. h.width, false, function() h.width = cycle(WIDTHS, h.width) end)
    row(l10n('hud_bg') .. ': ' .. onoff(h.bg), h.bg, function() h.bg = not h.bg end)
    row(l10n('hud_hide_done') .. ': ' .. onoff(h.hideDone), h.hideDone, function() h.hideDone = not h.hideDone end)
    row(l10n('hud_quests') .. ': ' .. onoff(h.quests), h.quests, function() h.quests = not h.quests end)
    gap(6)
    push(c.paragraph(l10n('hud_hint'), IW))
    return {
        name = 'noteDetail', type = ui.TYPE.Widget, props = { size = v2(W, H) },
        content = ui.content {
            { name = 'noteForm', type = ui.TYPE.Flex,
              props = { horizontal = false, autoSize = true, position = v2(PAD, ctx.L.DETAIL_DY + 4) },
              content = ui.content(rows) },
        },
    }
end

-- A quest you starred in the Quests tab: its newest journal entry and a button that puts it on the HUD list.
local function buildQuestView(q, W, H)
    local c = ctx.components
    local PAD = ctx.L.PAD
    local IW = W - 2 * PAD - ctx.L.BAR_W
    local on = S.st.qhud[q.id] == true
    local e = q.entries and q.entries[#q.entries]
    local text = e and e.text or ''
    if #text > 900 then text = clipText(text, 900) end
    local rows = {}
    local function push(node) rows[#rows + 1] = node end
    local function gap(x) push({ props = { size = v2(0, x) } }) end
    push(c.subtitle(q.name or '?'))
    gap(4)
    push(c.textLine(q.completed and l10n('quest_done') or l10n('quest_active'), c.GRAY))
    gap(6)
    push({ type = ui.TYPE.Flex, props = { horizontal = true, size = v2(IW, BTN_OUTER_H), autoSize = false },
           content = ui.content {
               c.button(on and l10n('quest_unpin') or l10n('quest_pin'), function()
                   S.st.qhud[q.id] = (not on) or nil; touchHud(); ctx.rebuild()
               end, { width = math.floor(IW / 2) - 8, height = BTN_H, active = on }),
               { props = { size = v2(6, 0) } },
               c.button(l10n('quest_open'), function() ctx.openQuest(q.id) end,
                        { width = math.floor(IW / 2) - 8, height = BTN_H }),
           } })
    gap(8)
    if text ~= '' then
        push(c.textLine(l10n('quest_latest'), c.LABEL_COLOR))
        gap(2)
        push(c.paragraph(text, IW))
    end
    return {
        name = 'noteDetail', type = ui.TYPE.Widget, props = { size = v2(W, H) },
        content = ui.content {
            { name = 'noteForm', type = ui.TYPE.Flex,
              props = { horizontal = false, autoSize = true, position = v2(PAD, ctx.L.DETAIL_DY + 4) },
              content = ui.content(rows) },
        },
    }
end

local function buildDetail(W, H)
    local c = ctx.components
    local n = noteById(S.selected)
    if not n then
        local q = S.selQuest and questById(S.selQuest)
        if q then return buildQuestView(q, W, H) end
        return buildHudView(W, H)
    end

    local PAD = ctx.L.PAD
    local IW = W - 2 * PAD - ctx.L.BAR_W        -- editor width: leave the same right margin the other panes' bars use
    local trainer = (n.cat == 'trainer')
    S.linkRows = clamp(math.floor((H - 372 - PICK_EXTRA()) / ctx.L.TPC_ROW_H), 2, 4)
    S.links = computeMentions(n)

    local rows = {}
    local used = 0
    local function push(node, h) rows[#rows + 1] = node; used = used + h end
    local function gap(h) push({ props = { size = v2(0, h) } }, h) end

    -- Title + Delete
    local delW = 70
    local titleW = IW - LABEL_W - delW - 8 - 6
    push({
        type = ui.TYPE.Flex, props = { horizontal = true, size = v2(IW, BTN_OUTER_H), autoSize = false, arrange = ui.ALIGNMENT.Center },
        content = ui.content {
            label(l10n('field_title')),
            editLine('noteTitleInput', n.title, titleW, function(t)
                n.title = t
                n.auto = false   -- typed by hand: stop renaming after the skill
                saveNotes(n)
                refreshList()
                maybeRefreshLinks(n, t)
            end),
            { props = { size = v2(6, 0) } },
            c.button(S.armed and l10n('delete_confirm') or l10n('delete'), function() deleteNote(n) end,
                     { width = delW, height = BTN_H, active = S.armed }),
        },
    }, BTN_OUTER_H)
    gap(4)

    -- Pin to the HUD / done / HUD settings
    do
        local bw = math.floor((IW - 2 * 6) / 3) - 8
        push({
            type = ui.TYPE.Flex, props = { horizontal = true, size = v2(IW, BTN_OUTER_H), autoSize = false },
            content = ui.content {
                c.button(n.pinned and l10n('unpin') or l10n('pin'), function()
                    n.pinned = not n.pinned; saveNotes(); ctx.rebuild()
                end, { width = bw, height = BTN_H, active = n.pinned }),
                { props = { size = v2(6, 0) } },
                c.button(n.done and l10n('undone') or l10n('done'), function()
                    n.done = not n.done; saveNotes(n); ctx.rebuild()
                end, { width = bw, height = BTN_H, active = n.done }),
                { props = { size = v2(6, 0) } },
                c.button(l10n('hud_btn'), function()
                    S.selected = nil; S.selQuest = nil; saveMeta(); ctx.rebuild()
                end, { width = bw, height = BTN_H }),
            },
        }, BTN_OUTER_H)
        gap(2)
    end

    -- Category chips: 3 per row, equal width.
    local perRow, chipGap = 3, ctx.L.TAB_GAP
    local chipW = math.floor((IW - chipGap * (perRow - 1)) / perRow) - 8
    for first = 1, #CATS, perRow do
        local cells = {}
        for i = first, math.min(first + perRow - 1, #CATS) do
            local key = CATS[i]
            if i > first then cells[#cells + 1] = { props = { size = v2(chipGap, 0) } } end
            cells[#cells + 1] = c.button(catLabel(key), function() setCategory(n, key) end,
                                         { width = chipW, height = BTN_H, active = (n.cat == key) })
        end
        push({
            type = ui.TYPE.Flex, props = { horizontal = true, size = v2(IW, BTN_OUTER_H), autoSize = false },
            content = ui.content(cells),
        }, BTN_OUTER_H)
        gap(2)
    end
    gap(2)

    -- Recent contacts: pick somebody you talked to; their place (and for trainers their skills) is filled in.
    local recent = S.st.recent or {}
    if #recent > 0 then
        push({
            type = ui.TYPE.Flex, props = { horizontal = true, size = v2(IW, BTN_OUTER_H), autoSize = false },
            content = ui.content { c.button(l10n(S.pickOpen and 'pick_close' or 'pick_btn'), function()
                S.pickOpen = not S.pickOpen; ctx.rebuild()
            end, { width = IW - 8, height = BTN_H, active = S.pickOpen }) },
        }, BTN_OUTER_H)
        gap(2)
        if S.pickOpen then
            for i = 1, math.min(#recent, PICK_MAX) do
                local ct = recent[i]
                local label = ct.name .. ((ct.where or '') ~= '' and ('  -  ' .. ct.where) or '')
                push({
                    type = ui.TYPE.Flex, props = { horizontal = true, size = v2(IW, BTN_OUTER_H), autoSize = false },
                    content = ui.content { c.button(clipText(label, 56), function() applyContact(n, ct) end,
                                                    { width = IW - 8, height = BTN_H }) },
                }, BTN_OUTER_H)
                gap(2)
            end
        end
        gap(2)
    end

    -- Skill picker (trainers): [<] name [>]
    if trainer then
        local arrowW = 12
        local nameW = IW - LABEL_W - 2 * (arrowW + 8) - 2 * 4
        push({
            type = ui.TYPE.Flex, props = { horizontal = true, size = v2(IW, BTN_OUTER_H), autoSize = false, arrange = ui.ALIGNMENT.Center },
            content = ui.content {
                label(l10n('field_skill')),
                c.button('<', function() cycleSkill(n, -1) end, { width = arrowW, height = BTN_H }),
                { props = { size = v2(4, 0) } },
                c.button(n.skill ~= '' and skillName(n.skill) or l10n('skill_none'),
                         function() cycleSkill(n, 1) end, { width = nameW, height = BTN_H, active = n.skill ~= '' }),
                { props = { size = v2(4, 0) } },
                c.button('>', function() cycleSkill(n, 1) end, { width = arrowW, height = BTN_H }),
            },
        }, BTN_OUTER_H)
        gap(4)
    end

    -- Where
    push({
        type = ui.TYPE.Flex, props = { horizontal = true, size = v2(IW, FIELD_H), autoSize = false, arrange = ui.ALIGNMENT.Center },
        content = ui.content {
            label(l10n('field_where')),
            editLine('noteWhereInput', n.where, IW - LABEL_W, function(t)
                n.where = t
                saveNotes(n)
                refreshList()
                maybeRefreshLinks(n, t)
            end),
        },
    }, FIELD_H)
    gap(4)

    -- Body label, then the multi-line body (takes whatever height is left), then the mentions box.
    push(c.textLine(l10n('field_text'), c.LABEL_COLOR), ctx.L.LINE_ROW)
    local linksH = ctx.L.LINE_ROW + 2 + S.linkRows * ctx.L.TPC_ROW_H
    local bodyH = math.max(60, H - used - linksH - 6 - 6 - 4)   -- top inset, gap below the body, bottom margin

    local body
    body = {
        name = 'noteBody',
        template = I.MWUI.templates.textEditLine,
        props = {
            text = n.text, textColor = c.WHITE,
            multiline = true, wordWrap = true, autoSize = false,
            size = v2(IW - 12, bodyH - 8), position = v2(6, 4),
        },
        events = {
            textChanged = cb(function(t)
                body.props.text = t
                n.text = t
                saveNotes(n)
                maybeRefreshLinks(n, t)
            end),
            focusGain = cb(function() S.typing = true end),
            focusLoss = cb(function() S.typing = false; refreshLinks(n) end),
        },
    }
    push({ type = ui.TYPE.Widget, props = { size = v2(IW, bodyH) }, content = c.framed { body } }, bodyH)
    gap(6)

    push(c.subtitle(l10n('links_title')), ctx.L.LINE_ROW)
    gap(2)
    push({
        name = 'noteLinks', type = ui.TYPE.Flex,
        props = { horizontal = false, size = v2(IW, S.linkRows * ctx.L.TPC_ROW_H), autoSize = false },
        content = ui.content(linkNodes(IW)),
    }, S.linkRows * ctx.L.TPC_ROW_H)

    return {
        name = 'noteDetail', type = ui.TYPE.Widget, props = { size = v2(W, H) },
        content = ui.content {
            { name = 'noteForm', type = ui.TYPE.Flex,
              props = { horizontal = false, autoSize = true, position = v2(PAD, ctx.L.DETAIL_DY + 4) },
              content = ui.content(rows) },
        },
    }
end

-- ---- page --------------------------------------------------------------------------------------------
local function buildSearchRow(listW)
    local c = ctx.components
    local plus = {
        type = ui.TYPE.Widget,
        props = { size = v2(ctx.L.ICON_SZ, ctx.L.SEARCH_H) },
        events = { mouseClick = cb(addNote) },
        content = c.framed {
            { type = ui.TYPE.Text, template = I.MWUI.templates.textNormal,
              props = { text = '+', textSize = 20, textColor = c.WHITE,
                        relativePosition = v2(0.5, 0.5), anchor = v2(0.5, 0.5) } },
        },
    }
    c.attachTooltip(plus, l10n('add_tip'))
    return {
        name = 'noteSearchRow', type = ui.TYPE.Flex,
        props = { horizontal = true, size = v2(listW, ctx.L.SEARCH_H), autoSize = false, arrange = ui.ALIGNMENT.Center },
        content = ui.content {
            { props = { size = v2(ctx.L.ICON_MARGIN, 0) } },
            ctx.searchBox('noteSearch', function() return S.query end, function(text)
                S.query = text
                S.offset = 0
                refreshList()
            end),
            { props = { size = v2(ctx.L.ICON_MARGIN, 0) } },
            plus,
        },
    }
end

local function buildStatusStrip(listW)
    local c = ctx.components
    return {
        name = 'noteStatus', type = ui.TYPE.Widget, props = { size = v2(listW, ctx.L.STATUS_H) },
        content = ui.content {
            { template = I.MWUI.templates.horizontalLine },
            { name = 'noteCounter', type = ui.TYPE.Text, template = I.MWUI.templates.textNormal,
              props = { text = counterText(), textColor = c.GRAY, textSize = 14,
                        position = v2(-2, 0), relativePosition = v2(1, 0.5), anchor = v2(1, 0.5) } },
        },
    }
end

-- The page node ('notesPage'); ui.lua puts it in the 'panes' content.
function M.buildPage(s)
    loadNotes()
    S.typing = false   -- every widget is new: none has key focus
    local listW, detailW, listViewH = listDims(s)
    buildRows()
    if S.reveal then   -- bring the selected note into view (just added / re-categorised)
        S.reveal = false
        for i, row in ipairs(S.rows) do
            if row.note and row.note.id == S.selected then
                local top, bottom = (i - 1) * ROW_H, i * ROW_H
                if top < S.offset then S.offset = top
                elseif bottom > S.offset + listViewH then S.offset = bottom - listViewH end
                break
            end
        end
    end
    S.offset = uiScroll.clamp(S.offset, S.contentH, listViewH)
    local L = ctx.L
    local list = ctx.scrollPane('noteList', listW, listViewH, rowNodes(listW - L.BAR_W), S.contentH, S.offset,
        function(d) S.offset = uiScroll.clamp(S.offset + d, S.contentH, listViewH); applyOffset() end,
        function() end)
    return {
        name = 'notesPage', type = ui.TYPE.Flex,
        props = { horizontal = true, size = v2(s.innerW, s.contentH), autoSize = false },
        content = ui.content {
            {
                name = 'noteLeftCol', type = ui.TYPE.Flex,
                props = { horizontal = false, size = v2(listW, s.contentH), autoSize = false },
                content = ui.content { buildSearchRow(listW), list, buildStatusStrip(listW) },
            },
            {   -- fixed divider (the Quests / Topics dividers drag; this page keeps a constant split)
                type = ui.TYPE.Flex, props = { horizontal = true }, external = { stretch = 1 },
                content = ui.content {
                    { template = I.MWUI.templates.verticalLine, external = { stretch = 1 } },
                    { props = { size = v2(L.DETAIL_GAP, 0) } },
                },
            },
            buildDetail(detailW, s.contentH),
        },
    }
end

-- ctx: getMenu() -> Element|nil, nodeByPath(...), panesPath (table), L, components, sizes(), scrollPane(...),
--      applyScrollPane(cfg), searchBox(name, getQuery, onChange), rebuild(), openTopic(id), openQuest(id),
--      getTopics() -> list, getQuests() -> list
function M.init(c) ctx = c end   -- also needs c.state() -> shared notes state, c.changed() -> refresh the HUD

return M
