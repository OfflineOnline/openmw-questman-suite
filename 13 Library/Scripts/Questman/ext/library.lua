-- Part of the Questman Library (Questman Suite). Based on BookWorm for OpenMW by zerac
-- (https://www.nexusmods.com/morrowind/mods/58212). Licensed under the GNU GPL v3 -- see docs/LICENSE (GPLv3).txt.
-- Questman add-on "Library": a tab with every book and letter of your load order and which of them you have read.
-- Reading progress comes from the Library's own tracker (libraryPlayer.lua -- everything BookWorm did; it takes over
-- your BookWorm progress once). Read entries are green; pick one and "Read this book" opens it again even when it is
-- not in your pack, and when you close it you are back in the Library where you left it. Titles you have not read stay
-- hidden ("???") until you read them, ask for a hint or switch "Titles" to shown -- the same spoiler rule as Treasures.
-- Where a book can be found comes from the world index of Questman Core (built in the game), optional.
--   * Saved here: only the tab's settings and hints, under libGroup / libHide / libTopics / libHints.
local core = require('openmw.core')

local M = {}
local l10n = core.l10n('QuestmanLibrary')

-- ============================================================================================ provider (data) side
function M.provider(P)
    local I = require('openmw.interfaces')
    local storage = require('openmw.storage')
    local noteSet = storage.playerSection('Settings/QuestmanLibrary/Notify')
    local state = { group = 'type', hide = true, topics = false, hints = {} }
    local gen = 0          -- bumped on every load: the window side rebuilds its catalog then
    local back = nil       -- "back to the Library after reading": nil | 'asked' | 'reading' | 'reopen'
    local askedAt = 0      -- real time of the click; a book that has not opened 10 s later is no longer waited for

    P.onLoad(function(d)
        state.group = (d.libGroup == 'mod' or d.libGroup == 'place') and d.libGroup or 'type'
        if d.libHide ~= nil then state.hide = d.libHide == true else state.hide = true end
        state.topics = d.libTopics == true
        state.hints = type(d.libHints) == 'table' and d.libHints or {}
        gen = gen + 1
        back = nil
    end)
    P.onSave(function()
        return { libGroup = state.group, libHide = state.hide, libTopics = state.topics, libHints = state.hints }
    end)

    -- Library -> "Read" -> BookWorm opens the book (Interface -> Book) -> the book is closed (Book -> nothing):
    -- reopen the Library on the next unpaused frame. Anything else in between (inventory, main menu ...) cancels it.
    P.onEvent('UiModeChanged', function(data)
        if not back then return end
        local m = data and data.newMode
        if back == 'asked' then
            if (m == 'Book' or m == 'Scroll') and core.getRealTime() - askedAt < 10 then back = 'reading'
            elseif m ~= 'Interface' then back = nil end
        elseif back == 'reading' then
            if m == nil then back = 'reopen'
            elseif m ~= 'Book' and m ~= 'Scroll' then back = nil end
        end
    end)
    P.onUpdate(function()
        if back ~= 'reopen' then return end
        back = nil
        local ok, mode = pcall(function() return I.UI.getMode() end)
        if not ok or mode ~= nil then return end
        local w = I.QuestmanWindow
        if w and w.libraryReopen then pcall(w.libraryReopen) end
    end)

    P.addInterface {
        libraryState = function() return state end,
        libraryGeneration = function() return gen end,
        libraryHint = function(id, level) state.hints[id] = level end,
        libraryReadStart = function()
            local ok, on = pcall(noteSet.get, noteSet, 'returnAfter')
            if ok and on == false then back = nil; return end          -- setting "Back to the Library after reading" off
            back = 'asked'; askedAt = core.getRealTime()
        end,
    }
end

-- ============================================================================================ window side
function M.ui(U)
    local ui = require('openmw.ui')
    local util = require('openmw.util')
    local types = require('openmw.types')
    local self = require('openmw.self')
    local I = require('openmw.interfaces')
    local X = require('scripts.questman.extUtil')
    local uiSearch = require('scripts.questman.uiSearch')
    local B = require('scripts.questman.libraryBrowse')
    local D = require('scripts.questman.libraryData')
    local RI = X.try('scripts.questman.regionInfo')        -- shared with Places / Treasures (same place tree), optional
    local placeData = X.try('scripts.questman.placeData')  -- Places add-on: which city the current cell belongs to, optional
    local c = U.components
    local v2 = util.vector2
    local ROWH = 20
    local BOOK_COLOR = util.color.rgb(0.80, 0.70, 0.95)    -- read books at the bottom of the Topics tab
    local SCHOOL_COLOR = { combat = util.color.rgb(0.90, 0.45, 0.35), magic = util.color.rgb(0.50, 0.70, 1.00),
                           stealth = util.color.rgb(0.55, 0.85, 0.50) }

    local function L(k, a) return l10n(k, a) end
    local ST                                                -- the provider's state table (one table for the whole session)
    local function state()
        if not ST then ST = I.QuestmanData.libraryState() end
        return ST
    end
    local function gap(h) return { props = { size = v2(0, h) } }, h end

    local SEP
    local function fmtW(w)                      -- 2.5 -> "2.5" ("2,5" in German: l10n key num_dec)
        local s = string.format('%.1f', tonumber(w) or 0)
        local d = L('num_dec')
        if type(d) == 'string' and #d >= 1 and #d <= 3 and d ~= 'num_dec' and d ~= '.' then s = s:gsub('%.', d) end
        return s
    end
    local function fmtN(n)                      -- 4709 -> "4,709" ("4.709" in German: l10n key num_sep)
        if not SEP then
            local s = L('num_sep')
            SEP = (type(s) == 'string' and #s >= 1 and #s <= 3 and s ~= 'num_sep') and s or ','
        end
        local out = tostring(math.floor(n or 0)):reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', '')
        if SEP ~= ',' then out = out:gsub(',', SEP) end
        return out
    end

    -- ---- reading progress: the Library's own tracker (or, without it, BookWorm through the bridge) -------------------
    local function iface(name)
        local ok, t = pcall(function() return I[name] end)
        if ok and t and type(t.getBooksRead) == 'function' and type(t.getNotesRead) == 'function' then return t end
        return nil
    end
    local function bridge() return iface('QuestmanBooks') or iface('BookWorm') end
    local function canRead()                                    -- something that can open a book you do not carry
        local t = iface('QuestmanBooks')
        if t and type(t.read) == 'function' then return true end
        local ok, bw = pcall(function() return I.BookWorm end)
        return ok and bw ~= nil
    end

    -- ---- per-build snapshot: what is read / carried, numbers for the summary --------------------------------------
    local snap = { readB = {}, readN = {}, readCount = 0, rank = {}, carried = {}, hereCell = nil, hereArea = nil, counts = nil, bridge = nil }
    local catGen = -1
    local entries = {}     -- Topics tab entries per book id (they hold the catalog item, so they go with it)

    local function catalog()
        local g = 0
        pcall(function() g = I.QuestmanData.libraryGeneration() end)
        if g ~= catGen then D.reset(); entries = {}; catGen = g end
        return D.catalog(bridge())
    end

    local function takeSnapshot()
        local bw = bridge()
        snap.bridge = bw
        snap.readB, snap.readN = {}, {}
        if bw then
            local ok1, b = pcall(bw.getBooksRead)
            local ok2, n = pcall(bw.getNotesRead)
            snap.readB = (ok1 and type(b) == 'table') and b or {}
            snap.readN = (ok2 and type(n) == 'table') and n or {}
        end
        local cat = catalog()
        local order = {}
        for _, tab in ipairs({ snap.readB, snap.readN }) do
            for id, t in pairs(tab) do
                if not cat.byId[id] then D.ensure(id, bw) end
                if cat.byId[id] then order[#order + 1] = { id = id, t = tonumber(t) or 0 } end
            end
        end
        table.sort(order, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.id < b.id end)
        snap.readCount = #order
        snap.rank = {}
        for i, e in ipairs(order) do snap.rank[e.id] = i end
        snap.newFrom = math.max(1, #order - 4)                  -- the 5 read last are tagged "new", like BookWorm's list
        snap.carried = {}
        pcall(function()
            for _, obj in ipairs(types.Actor.inventory(self):getAll(types.Book)) do snap.carried[obj.recordId:lower()] = true end
        end)
        snap.hereCell, snap.hereArea = nil, nil
        pcall(function()
            local cn = self.cell and self.cell.name
            if cn and cn ~= '' then
                snap.hereCell = cn:lower()
                local p = placeData and placeData.byKey(snap.hereCell)
                snap.hereArea = p and p.area or nil
            end
        end)
        snap.counts = nil
        return cat
    end

    -- the cities a book can be found in: the first place's, plus every other place the Places add-on knows (cached on the item)
    local function areasOf(it)
        local a = it.areas
        if not a then
            a = {}
            if it.area then a[it.area] = true end
            for _, s in ipairs(it.srcs or {}) do
                local p = s.lcell and placeData and placeData.byKey(s.lcell)
                if p and p.area and p.area ~= '' then a[p.area] = true end
            end
            it.areas = a
        end
        return a
    end

    local function isRead(it) return snap.rank[it.id] ~= nil end
    local function isNew(it) local r = snap.rank[it.id]; return r ~= nil and r >= (snap.newFrom or 1) end
    local function isCarried(it) return snap.carried[it.id] == true end
    local function hintOf(it) return tonumber(state().hints[it.id]) or 0 end
    local function revealed(it) return not state().hide or isRead(it) or isCarried(it) or hintOf(it) >= 3 end

    local function counts()
        if snap.counts then return snap.counts end
        local k = { tr = 0, tt = 0, lr = 0, lt = 0, combat = { 0, 0 }, magic = { 0, 0 }, stealth = { 0, 0 }, unknown = { 0, 0 }, lore = { 0, 0 } }
        for _, it in ipairs(catalog().list) do
            local r = isRead(it) and 1 or 0
            if it.kind == 'letter' then
                k.lt = k.lt + 1; k.lr = k.lr + r
            else
                k.tt = k.tt + 1; k.tr = k.tr + r
                local b = it.kind == 'skill' and (k[it.school] or k.unknown) or k.lore
                b[2] = b[2] + 1; b[1] = b[1] + r
            end
        end
        snap.counts = k
        return k
    end

    -- ---- labels -------------------------------------------------------------------------------------------------------
    local function kindLabel(it)
        if it.kind == 'letter' then return L('kind_letter') end
        if it.kind == 'skill' then return L('kind_skill') end
        return L('kind_book')
    end
    local function modLabel(it)
        if not it.hasData then return L('mod_unknown') end
        if it.vanilla or not it.mod then return L('mod_vanilla') end
        return it.mod
    end
    local function kindTag(it)
        if it.kind == 'skill' then return it.skillName or '', SCHOOL_COLOR[it.school] end
        if it.kind == 'letter' then return L('tag_letter'), nil end
        return '', nil
    end

    -- ---- group paths --------------------------------------------------------------------------------------------------
    -- group titles, resolved on first use (not while the script loads)
    local T, FIRST, LAST
    local function titles()
        if T then return T end
        T = { skill = L('sec_skill'), books = L('sec_books'), letters = L('sec_letters'), hidden = L('grp_hidden'),
              reward = L('place_reward'), loot = L('place_loot'), none = L('place_none'), nodata = L('place_nodata'),
              modUnknown = L('mod_unknown'), vanilla = L('mod_vanilla') }
        FIRST = { [T.vanilla] = 0, [T.skill] = 1, [T.books] = 2, [T.letters] = 3,
                  [L('school_combat')] = 1, [L('school_magic')] = 2, [L('school_stealth')] = 3, [L('school_unknown')] = 4 }
        LAST = { ['#'] = 1, [T.reward] = 2, [T.loot] = 3, [T.none] = 4, [T.nodata] = 5, [T.modUnknown] = 6, [T.hidden] = 7 }
        return T
    end
    local function sectionOf(it) local t = titles(); return it.kind == 'skill' and t.skill or (it.kind == 'letter' and t.letters or t.books) end
    local function typePath(it, rev)
        if it.kind == 'skill' then return { titles().skill, L('school_' .. (it.school or 'unknown')), it.skillName or '?' } end
        if rev then return { sectionOf(it), it.letter } end
        return { sectionOf(it) }
    end
    local pathCache = setmetatable({}, { __mode = 'k' })
    local function pathOf(it)
        local g, rev = state().group, revealed(it)
        local pc = pathCache[it]
        if pc and pc.g == g and pc.rev == rev then return pc.path end
        local path, t = nil, titles()
        if g == 'mod' then
            path = rev and { modLabel(it), sectionOf(it) } or { t.hidden, sectionOf(it) }
        elseif g == 'place' then
            if not rev then path = { t.hidden, sectionOf(it) }
            elseif not it.hasData then path = { t.nodata }
            elseif it.land then
                path = RI and RI.path(it.land, it.region or '?', it.area or '?') or { it.land, it.region or '?', it.area or '?' }
            elseif it.reward then path = { t.reward }
            elseif it.loot then path = { t.loot }
            else path = { t.none } end
        else
            path = typePath(it, rev)
        end
        pathCache[it] = { g = g, rev = rev, path = path }
        return path
    end

    local function groupSort(a, b, depth)
        titles()
        local la, lb = LAST[a], LAST[b]
        if (la ~= nil) ~= (lb ~= nil) then return lb ~= nil end
        if la and lb and la ~= lb then return la < lb end
        local fa, fb = FIRST[a], FIRST[b]
        if (fa ~= nil) ~= (fb ~= nil) then return fa ~= nil end
        if fa and fb and fa ~= fb then return fa < fb end
        if state().group == 'place' and RI then return RI.less(a, b, depth, T.none) end
        return uiSearch.lessIgnoreCase(a, b)
    end

    -- ---- actions ------------------------------------------------------------------------------------------------------
    local page
    local confirmUnmark = nil
    local function after() U.touchTopics(); U.rebuild() end

    local function readBook(it)
        local t = iface('QuestmanBooks')
        if t and type(t.read) == 'function' then
            pcall(I.QuestmanData.libraryReadStart)
            pcall(t.read, it.id)
        elseif canRead() then                                    -- no tracker: BookWorm's own remote reading
            pcall(I.QuestmanData.libraryReadStart)
            self:sendEvent('BookWorm_RemoteRead', { recordId = it.id })
        end
    end
    local function markRead(it, on)
        local bw = bridge()
        if not bw then return end
        local f = bw.unmarkRead
        if on then f = bw.markRead end
        if type(f) ~= 'function' then return end
        local ok, done = pcall(f, it.id)
        if ok and done ~= false then ui.showMessage(L(on and 'msg_marked' or 'msg_unmarked', { name = it.name })) end
        confirmUnmark = nil
        after()
    end

    -- ---- detail -------------------------------------------------------------------------------------------------------
    local function para(push, text, W) push(c.paragraph(text, W), X.paraH(text, W)) end
    local function btn(text, fn) return c.button(text, fn, { width = 230, height = 18 }) end
    local function pushBtn(push, text, fn) push(btn(text, fn), 22); push(gap(4)) end

    local function warnings(push, W)
        if snap.bridge then return end
        push(c.textLine(L('warn_title'), X.AMBER), ROWH)
        para(push, L('warn_no_tracker'), W)
        push(gap(8))
    end
    -- BookWorm still installed: did the take-over work, can it go now?
    local function bookwormInfo(push, W)
        local t = iface('QuestmanBooks')
        if not t or type(t.bookwormInstalled) ~= 'function' then return end
        local okI, installed = pcall(t.bookwormInstalled)
        if not okI or not installed then return end
        local okB, bridged = pcall(t.bookwormBridged)
        if okB and bridged then
            push(c.textLine(L('bw_title'), X.GREEN), ROWH)
            para(push, L('bw_done'), W)
        else
            push(c.textLine(L('bw_title'), X.AMBER), ROWH)
            para(push, L('bw_no_bridge'), W)
        end
        push(gap(8))
    end

    local function focusOn(section, school)
        local st = state()
        st.group = 'type'
        page.focus(titles()[section])
        if school then page.open({ titles().skill, L('school_' .. school) }) end
        U.rebuild()
    end
    local function intro(push, W)
        warnings(push, W)
        bookwormInfo(push, W)
        local k = counts()
        local function line(label, pair, col, onClick)
            local pct = pair[2] > 0 and math.floor(pair[1] * 100 / pair[2]) or 0
            push(c.labelValue(label .. ':', fmtN(pair[1]) .. ' / ' .. fmtN(pair[2]) .. '  (' .. pct .. '%)', col or c.LABEL_COLOR, onClick), ROWH)
        end
        line(L('count_lore'), k.lore, nil, function() focusOn('books') end)
        line(L('school_combat'), k.combat, SCHOOL_COLOR.combat, function() focusOn('skill', 'combat') end)
        line(L('school_magic'), k.magic, SCHOOL_COLOR.magic, function() focusOn('skill', 'magic') end)
        line(L('school_stealth'), k.stealth, SCHOOL_COLOR.stealth, function() focusOn('skill', 'stealth') end)
        if k.unknown[2] > 0 then line(L('school_unknown'), k.unknown, nil, function() focusOn('skill', 'unknown') end) end
        line(L('count_letters'), { k.lr, k.lt }, nil, function() focusOn('letters') end)
        push(gap(8))
        para(push, L('intro'), W)
        if not D.dataAvailable() then push(gap(6)); para(push, L('no_data_intro'), W) end
    end

    local SRC = { m = 'src_m', c = 'src_c', k = 'src_k', n = 'src_n', s = 'src_s' }
    local function placeLines(it, push, W)
        if not it.hasData then para(push, L('no_data'), W); return end
        if it.land then
            local wh = L('where') .. ': ' .. (RI and RI.line(it.land, it.region or '?', it.area or '?') or (it.land .. ' / ' .. (it.region or '?') .. ' / ' .. (it.area or '?')))
            para(push, wh, W)
        end
        if (it.copies or 0) > 0 then push(c.labelValue(L('copies') .. ':', fmtN(it.copies), c.LABEL_COLOR), ROWH) end
        if it.srcs and #it.srcs > 0 then
            push(gap(4))
            push(c.textLine(L('sources') .. ':', c.LABEL_COLOR), ROWH)
            for _, s in ipairs(it.srcs) do
                local key = SRC[s.kind] or 'src_c'
                local txt = '  ' .. L(key, { who = s.who or '?', cell = s.cell or '?' })
                para(push, txt, W)
            end
        end
        if it.loot then para(push, L('src_loot'), W) end
        if it.scripted then para(push, L('src_script'), W) end
        if (not it.srcs or #it.srcs == 0) and not it.loot and not it.scripted then para(push, L('src_none'), W) end
    end

    local function detail(it, push, W)
        if not it then intro(push, W); return end
        warnings(push, W)
        local read, carried = isRead(it), isCarried(it)
        local bw, br = canRead(), snap.bridge
        if not revealed(it) then
            local h = hintOf(it)
            push(c.subtitle(L('hidden_name')), U.L.TITLE_H)
            push(c.labelValue(L('status') .. ':', L('st_unread'), c.LABEL_COLOR), ROWH)
            push(c.labelValue(L('type') .. ':', it.kind == 'skill' and L('type_skill', { skill = it.skillName or '?' }) or kindLabel(it), c.LABEL_COLOR), ROWH)
            if it.hasData and it.land then
                if h >= 1 then para(push, L('region_l') .. ': ' .. (RI and RI.regionLine(it.land, it.region or '?') or (it.land .. ' / ' .. (it.region or '?'))), W) end
                if h >= 2 then push(c.labelValue(L('city_l') .. ':', it.area or '?', c.LABEL_COLOR), ROWH) end
            end
            push(gap(4))
            para(push, L('hidden_hint'), W)
            push(gap(6))
            local function hint(level) pcall(I.QuestmanData.libraryHint, it.id, level); after() end
            if it.hasData and it.land then
                if h < 1 then pushBtn(push, L('hint_1'), function() hint(1) end) end
                if h < 2 then pushBtn(push, L('hint_2'), function() hint(2) end) end
            end
            pushBtn(push, L('hint_3'), function() hint(3) end)
            if br then pushBtn(push, L('btn_mark'), function() markRead(it, true) end) end
            return
        end
        push(c.subtitle(it.name), U.L.TITLE_H)
        if read then
            push(c.labelValue(L('status') .. ':', L('st_read', { n = fmtN(snap.rank[it.id]) }), X.GREEN), ROWH)
        elseif carried then
            push(c.labelValue(L('status') .. ':', L('st_carried'), X.AMBER), ROWH)
        else
            push(c.labelValue(L('status') .. ':', L('st_unread'), c.LABEL_COLOR), ROWH)
        end
        push(gap(4))
        if it.kind == 'skill' then
            push(c.labelValue(L('type') .. ':', L('type_skill', { skill = it.skillName or '?' }) .. ' (' .. L('school_' .. (it.school or 'unknown')) .. ')',
                SCHOOL_COLOR[it.school] or c.LABEL_COLOR), ROWH)
        else
            push(c.labelValue(L('type') .. ':', kindLabel(it), c.LABEL_COLOR), ROWH)
        end
        push(c.labelValue(L('value') .. ':', fmtN(it.value) .. '   ' .. L('weight') .. ': ' .. fmtW(it.weight), c.LABEL_COLOR), ROWH)
        push(c.labelValue(L('origin') .. ':', modLabel(it), (it.hasData and not it.vanilla) and X.BLUE or c.LABEL_COLOR), ROWH)
        push(gap(4))
        placeLines(it, push, W)
        if read then
            local ex = D.excerpt(it.id, 320, it.name)
            if ex ~= '' then
                push(gap(8))
                push(c.textLine(L('excerpt') .. ':', c.LABEL_COLOR), ROWH)
                para(push, ex, W)
            end
        end
        push(gap(10))
        if bw and (read or carried) then pushBtn(push, L(it.kind == 'letter' and 'btn_read_letter' or 'btn_read_book'), function() readBook(it) end) end
        if br then
            if read then
                if confirmUnmark == it.id then
                    pushBtn(push, L('btn_unmark_confirm'), function() markRead(it, false) end)
                else
                    pushBtn(push, L('btn_unmark'), function() confirmUnmark = it.id; U.rebuild() end)
                end
            else
                pushBtn(push, L('btn_mark'), function() markRead(it, true) end)
            end
        end
        if read and state().topics then
            local inTopics = U.getActivePage() == 'topics'
            pushBtn(push, L(inTopics and 'btn_tab' or 'btn_topics'), function()
                if inTopics then page.select(it.id); U.goToPage('library') else U.openTopic('book:' .. it.id) end
            end)
        end
    end

    -- ---- the page -----------------------------------------------------------------------------------------------------
    local GROUPS = { 'type', 'mod', 'place' }
    page = B.create {
        name = 'lib', U = U, l10n = L,
        items = function() return takeSnapshot().list end,
        path = pathOf,
        groupSort = groupSort,
        headerIcon = function(title) return (state().group == 'place' and RI) and RI.icon(title) or nil end,
        isDone = isRead,
        isHidden = function(it) return not revealed(it) end,
        sortKey = function(it) return it.sortKey end,
        searchText = function(it)
            if not isRead(it) then return modLabel(it) end
            return modLabel(it) .. '\n' .. D.plainText(it.id)        -- the text of books you have read is searchable too
        end,
        searchKey = function() return snap.readCount end,                -- one more book read = its text joins the search
        filters = {
            { key = 'all', label = 'filter_all', pred = function() return true end },
            { key = 'unread', label = 'filter_unread', pred = function(it) return not isRead(it) end },
            { key = 'read', label = 'filter_read', pred = isRead },
            { key = 'skill', label = 'filter_skill', pred = function(it) return it.kind == 'skill' end },
            -- books to find in the city you are in -- unread ones too (as "???" while titles are hidden): what is left to collect here
            { key = 'here', label = 'filter_here', pred = function(it)
                if not snap.hereCell or not it.srcs then return false end
                for _, s in ipairs(it.srcs) do if s.lcell == snap.hereCell then return true end end
                return snap.hereArea ~= nil and areasOf(it)[snap.hereArea] == true
            end },
        },
        toggles = {
            { label = function() return L('group_' .. state().group) end,
              onClick = function()
                  local st = state()
                  for i, g in ipairs(GROUPS) do if g == st.group then st.group = GROUPS[i % #GROUPS + 1]; break end end
              end },
            { label = function() return L(state().hide and 'titles_hidden' or 'titles_shown') end,
              onClick = function() local st = state(); st.hide = not st.hide; U.touchTopics() end },
            { label = function() return L(state().topics and 'topics_on' or 'topics_off') end,
              onClick = function() local st = state(); st.topics = not st.topics; U.touchTopics() end },
        },
        row = function(it)
            if not revealed(it) then
                local tag, col = kindTag(it)
                return L('hidden_name'), c.GRAY, (tag ~= '' and tag or kindLabel(it)), col or c.GRAY
            end
            local tag, tagCol = kindTag(it)
            if isRead(it) then
                if isNew(it) then return '[x] ' .. it.name, X.GREEN, L('tag_new') .. (tag ~= '' and (', ' .. tag) or ''), tagCol or X.LIME end
                return '[x] ' .. it.name, X.GREEN, tag, tagCol
            end
            if isCarried(it) then return '[ ] ' .. it.name, X.AMBER, L('tag_carried') .. (tag ~= '' and (', ' .. tag) or ''), tagCol or X.AMBER end
            return '[ ] ' .. it.name, nil, tag, tagCol
        end,
        onSelect = function() confirmUnmark = nil end,
        detail = detail,
        summary = function()
            local k = counts()
            return L('summary', { tr = fmtN(k.tr), tt = fmtN(k.tt), lr = fmtN(k.lr), lt = fmtN(k.lt) })
        end,
    }

    U.addPage { key = 'library', label = function() return L('tab') end, build = page.buildPage, scrollBy = page.scrollBy, isTyping = page.isTyping }

    -- Back from reading: open the window again on this tab, where you left it.
    -- The tracker's K / L keys: open the Library on the books / the letters; again = close (like BookWorm's library).
    local keySection = nil
    U.addWindowInterface {
        libraryReopen = function()
            if U.isOpen() then return end
            U.open()
            if U.isOpen() and U.getActivePage() ~= 'library' then U.goToPage('library') end
        end,
        libraryKey = function(section)
            local sec = section == 'letters' and 'letters' or 'books'
            if U.isOpen() then
                if U.isSearchFocused() or U.anyTyping() then return end    -- the letter is being typed somewhere
                if U.getActivePage() == 'library' and keySection == sec then U.close(); return end
                keySection = sec
                state().group = 'type'
                page.focus(titles()[sec])
                if U.getActivePage() == 'library' then U.rebuild() else U.goToPage('library') end
                return
            end
            local okM, mode = pcall(function() return I.UI.getMode() end)
            if not okM or mode ~= nil then return end
            U.open()
            if not U.isOpen() then return end
            keySection = sec
            state().group = 'type'
            page.focus(titles()[sec])
            if U.getActivePage() ~= 'library' then U.goToPage('library') else U.rebuild() end
        end,
    }

    -- Read books at the bottom of the Topics tab (off by default: "Topics" toggle)
    U.addTopicSource {
        list = function()
            if not state().topics then return {} end
            local cat = takeSnapshot()
            local out = {}
            for _, it in ipairs(cat.list) do
                if isRead(it) then
                    local e = entries[it.id]
                    if not e then
                        e = { id = 'book:' .. it.id, name = it.name, color = BOOK_COLOR, search = it.name,
                              detail = function(push, W) takeSnapshot(); detail(it, push, W) end }
                        entries[it.id] = e
                    end
                    out[#out + 1] = e
                end
            end
            table.sort(out, function(a, b) return uiSearch.lessIgnoreCase(a.name, b.name) end)
            return out
        end,
    }
end

return M
