-- Part of the Questman Library (Questman Suite). Based on BookWorm for OpenMW by zerac
-- (https://www.nexusmods.com/morrowind/mods/58212). Licensed under the GNU GPL v3 -- see docs/LICENSE (GPLv3).txt.
-- Questman Library helper: libraryBrowse -- the list + detail page of the Library tab. Same look and call as the
-- treeBrowse of the World add-ons (nested groups, filter buttons, toggle buttons, search, detail pane), but built for
-- thousands of entries:
--   * VIRTUALIZED: only the rows inside the viewport are real widgets (like the Quests list), so a group of 4000
--     books scrolls as smoothly as one of 40;
--   * entries whose title is still hidden (spoiler protection) are folded into ONE row per group
--     ("+ 412 not read yet") -- click it to see them as "???" rows;
--   * read entries come first in every group, then the rest, each alphabetical (cfg.sortKey).
-- Own module name, so it never replaces the treeBrowse.lua the NPCs / Places / Treasures add-ons share.
--
-- cfg = { name, U, l10n, items() -> list, path(it) -> { group titles }, groupSort(a, b, depth), headerIcon(title, depth),
--         isDone(it), isHidden(it), sortKey(it), searchText(it), searchKey(), filters = { {key,label,pred} }, toggles = { {label(),onClick(),active()} },
--         row(it, selected) -> text, color, tag, tagColor, detail(it, push, width), summary() }

local ui = require('openmw.ui')
local util = require('openmw.util')
local I = require('openmw.interfaces')
local async = require('openmw.async')

local uiSearch = require('scripts.questman.uiSearch')
local uiScroll = require('scripts.questman.uiScroll')

local v2 = util.vector2
local M = {}

local ROW_H = 20

-- 4709 -> "4,709" (the separator comes from the l10n key num_sep: "," in English, "." in German)
local function fmtN(n, sep)
    local s = tostring(math.floor(n or 0)):reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', '')
    if sep ~= ',' then s = s:gsub(',', sep) end
    return s
end
local LIST_FRAC = 0.46
local BUFFER = 6          -- rows rendered above / below the viewport

function M.create(cfg)
    local U, c = cfg.U, cfg.U.components
    local pre = cfg.name
    local S = {
        filter = cfg.filters and cfg.filters[1] and cfg.filters[1].key or 'all',
        query = '', open = {},
        offL = 0, hL = 0, offD = 0, hD = 0, active = 'list',
        rows = {}, shown = 0, total = 0, selectedId = nil,
    }
    local P = {}
    local itemsNow, byIdNow, byIdList, byIdN = {}, {}, nil, -1
    local SEP
    local function num(n)
        if not SEP then
            local ok, s = pcall(cfg.l10n, 'num_sep')
            SEP = (ok and type(s) == 'string' and #s >= 1 and #s <= 3 and s ~= 'num_sep') and s or ','
        end
        return fmtN(n, SEP)
    end

    local function cb(fn) return async:callback(fn) end
    -- uiSearch caches every item's lowered text per text function, for good. cfg.searchKey() changes when the
    -- searchable texts do (a book was read -> its text joins the search), and a new function = a fresh cache.
    local textOf, textKey
    local function textFn()
        local k = cfg.searchKey and cfg.searchKey() or 0
        if not textOf or k ~= textKey then
            textKey = k
            textOf = function(item) return cfg.searchText and cfg.searchText(item) or '' end
        end
        return textOf
    end
    local function isDone(it) return cfg.isDone ~= nil and cfg.isDone(it) == true end
    local function isHidden(it) return cfg.isHidden ~= nil and cfg.isHidden(it) == true end
    local function sortKey(it) return cfg.sortKey and cfg.sortKey(it) or (it.name or ''):lower() end

    local function filterPred()
        for _, f in ipairs(cfg.filters or {}) do
            if f.key == S.filter then return f.pred end
        end
        return function() return true end
    end

    local function pathOf(it)
        local p = cfg.path and cfg.path(it)
        if p and #p > 0 then return p end
        return { '?' }
    end

    local function itemOrder(a, b)
        local da, db = isDone(a), isDone(b)
        if da ~= db then return da end
        local ka, kb = sortKey(a), sortKey(b)
        if ka ~= kb then return ka < kb end
        return tostring(a.id) < tostring(b.id)
    end

    -- ---- rows ---------------------------------------------------------------------------------------------------
    local function buildRows()
        itemsNow = cfg.items() or {}
        if itemsNow ~= byIdList or #itemsNow ~= byIdN then           -- the id index only changes with the list
            byIdNow, byIdList, byIdN = {}, itemsNow, #itemsNow
            for _, it in ipairs(itemsNow) do byIdNow[it.id] = it end
        end
        local pred = filterPred()
        local list = {}
        S.total = #itemsNow
        for _, it in ipairs(itemsNow) do
            if pred(it) then list[#list + 1] = it end
        end
        S.shown = #list
        local rows = {}
        if uiSearch.isActive(S.query) then
            local searchable = {}                       -- a hidden title must not be findable by typing it
            for _, it in ipairs(list) do if not isHidden(it) then searchable[#searchable + 1] = it end end
            local found = uiSearch.search(uiSearch.index(searchable, textFn()), S.query)
            for _, bucket in ipairs({ found.byName, found.byText }) do
                for _, it in ipairs(bucket) do rows[#rows + 1] = { item = it, depth = 1 } end
            end
            S.shown = #rows
        else
            local root = { kids = {}, kidList = {}, items = {}, depth = 0, key = '' }
            for _, it in ipairs(list) do
                local node = root
                local done = isDone(it) and 1 or 0
                for d, title in ipairs(pathOf(it)) do
                    local ch = node.kids[title]
                    if not ch then
                        ch = { title = title, key = node.key .. '\1' .. title, depth = d, kids = {}, kidList = {}, items = {}, done = 0, total = 0 }
                        node.kids[title] = ch; node.kidList[#node.kidList + 1] = ch
                    end
                    ch.total = ch.total + 1; ch.done = ch.done + done
                    node = ch
                end
                node.items[#node.items + 1] = it
            end
            local gs = cfg.groupSort
            local function emit(node)
                table.sort(node.kidList, function(x, y)
                    if gs then return gs(x.title, y.title, x.depth) end
                    return uiSearch.lessIgnoreCase(x.title, y.title)
                end)
                for _, ch in ipairs(node.kidList) do
                    local folded = not S.open[ch.key]
                    rows[#rows + 1] = { header = ch.title, key = ch.key, depth = ch.depth, done = ch.done, total = ch.total, folded = folded }
                    if not folded then emit(ch) end
                end
                local shown, hidden = {}, {}
                for _, it in ipairs(node.items) do
                    if isHidden(it) then hidden[#hidden + 1] = it else shown[#shown + 1] = it end
                end
                table.sort(shown, itemOrder)
                for _, it in ipairs(shown) do rows[#rows + 1] = { item = it, depth = node.depth + 1 } end
                if #hidden > 0 then
                    local hkey = node.key .. '\2hidden'
                    local folded = not S.open[hkey]
                    rows[#rows + 1] = { fold = true, key = hkey, depth = node.depth + 1, n = #hidden, folded = folded }
                    if not folded then                      -- "???" rows: the list order (load order), nothing to sort by
                        for _, it in ipairs(hidden) do rows[#rows + 1] = { item = it, depth = node.depth + 2 } end
                    end
                end
            end
            emit(root)
        end
        S.rows = rows
        S.hL = #rows * ROW_H
    end

    -- the toggle buttons wrap onto several rows when the list column is too narrow for them (~8 px per character)
    local function toggleLayout(listW)
        local out, row, w = {}, {}, 0
        for _, t in ipairs(cfg.toggles or {}) do
            local ok, txt = pcall(t.label)
            local bw = (ok and #tostring(txt) or 12) * 8 + 16
            if #row > 0 and w + bw > listW - 2 * U.L.ICON_MARGIN then out[#out + 1] = row; row, w = {}, 0 end
            row[#row + 1] = t; w = w + bw + U.L.TAB_GAP
        end
        if #row > 0 then out[#out + 1] = row end
        return out
    end

    local function dims(s)
        local listW = math.max(200, math.floor(s.innerW * LIST_FRAC))
        local detailW = s.innerW - listW - U.L.DETAIL_GAP - 2
        local nrows = math.max(1, #toggleLayout(listW))
        return listW, detailW, s.contentH - U.L.SEARCH_H - 26 - 26 * nrows - 4 - U.L.STATUS_H
    end

    local function pagePath(...)
        local path = {}
        for _, p in ipairs(U.panesPath) do path[#path + 1] = p end
        path[#path + 1] = pre .. 'Page'
        for _, p in ipairs({ ... }) do path[#path + 1] = p end
        return path
    end
    local function N(...) return U.nodeByPath(unpack(pagePath(...))) end

    local function selectedItem()
        if not S.selectedId then return nil end
        return byIdNow[S.selectedId]
    end

    local refreshList

    -- ---- row widgets ---------------------------------------------------------------------------------------------
    local function headerCells(row, label)
        local cells = { { props = { size = v2(U.L.ICON_MARGIN + 2 + (row.depth - 1) * 12, 0) } } }
        local path = cfg.headerIcon and cfg.headerIcon(row.header, row.depth)
        if path then
            local ok, tex = pcall(ui.texture, { path = path })
            if ok and tex then
                cells[#cells + 1] = { type = ui.TYPE.Image, props = { resource = tex, size = v2(18, 18) } }
                cells[#cells + 1] = { props = { size = v2(4, 0) } }
            end
        end
        cells[#cells + 1] = c.subtitle(label)
        return cells
    end

    local function rowNode(row, W)
        if row.header then
            local label = (row.folded and '+ ' or '- ') .. row.header .. ' (' .. (cfg.isDone and (num(row.done) .. '/') or '') .. num(row.total) .. ')'
            return {
                type = ui.TYPE.Flex,
                props = { horizontal = true, size = v2(W, ROW_H), autoSize = false, arrange = ui.ALIGNMENT.Center },
                content = ui.content(headerCells(row, label)),
                events = { mouseClick = cb(function() S.open[row.key] = (not S.open[row.key]) or nil; refreshList() end) },
            }
        end
        if row.fold then
            local label = (row.folded and '+ ' or '- ') .. cfg.l10n('hidden_fold', { n = num(row.n) })
            return {
                type = ui.TYPE.Flex,
                props = { horizontal = true, size = v2(W, ROW_H), autoSize = false, arrange = ui.ALIGNMENT.Center },
                content = ui.content {
                    { props = { size = v2(U.L.PAD + 6 + ((row.depth or 1) - 1) * 12, 0) } },
                    { type = ui.TYPE.Text, template = I.MWUI.templates.textNormal, props = { text = label, textColor = c.GRAY } },
                },
                events = { mouseClick = cb(function() S.open[row.key] = (not S.open[row.key]) or nil; refreshList() end) },
            }
        end
        local it = row.item
        local sel = it.id == S.selectedId
        local text, color, tag, tagColor = cfg.row(it, sel)
        local cells = { { props = { size = v2(U.L.PAD + 6 + ((row.depth or 1) - 1) * 12, 0) } } }
        cells[#cells + 1] = { type = ui.TYPE.Text, template = I.MWUI.templates.textNormal,
              props = { text = text, textColor = sel and c.WHITE or color or c.fontColors().normal } }
        if tag and tag ~= '' then
            cells[#cells + 1] = { props = { size = v2(6, 0) } }
            cells[#cells + 1] = { type = ui.TYPE.Text, template = I.MWUI.templates.textNormal,
                                  props = { text = tag, textColor = tagColor or c.GRAY, textSize = 14 } }
        end
        return {
            type = ui.TYPE.Flex,
            props = { horizontal = true, size = v2(W, ROW_H), autoSize = false, arrange = ui.ALIGNMENT.Center },
            content = ui.content(cells),
            events = { mouseClick = cb(function()
                S.selectedId = it.id; S.offD = 0
                if cfg.onSelect then pcall(cfg.onSelect, it) end
                U.rebuild()
            end) },
        }
    end

    -- only the rows that intersect the viewport, after one spacer as tall as everything above them
    local function sliceNodes(W, offset, viewH)
        local n = #S.rows
        local firstVisible = math.floor((offset or 0) / ROW_H) + 1
        local first = math.max(1, firstVisible - BUFFER)
        local last = math.min(n, firstVisible + math.ceil(viewH / ROW_H) + BUFFER)
        local nodes = {}
        if first > 1 then nodes[#nodes + 1] = { props = { size = v2(0, (first - 1) * ROW_H) } } end
        for i = first, last do nodes[#nodes + 1] = rowNode(S.rows[i], W) end
        if #nodes == 0 then nodes[1] = { props = { size = v2(0, 0) } } end
        return nodes
    end

    local function counterText() return num(S.shown) .. ' / ' .. num(S.total) end

    -- partial refresh (keeps the search box focused): rows, scrollbar, counter
    refreshList = function()
        local menu = U.getMenu()
        if not menu then return end
        local listW, _, viewH = dims(U.sizes())
        buildRows()
        S.offL = uiScroll.clamp(S.offL, S.hL, viewH)
        local inner = N(pre .. 'LeftCol', pre .. 'List', pre .. 'ListVp', pre .. 'ListInner')
        if inner then
            inner.content = ui.content(sliceNodes(listW - U.L.BAR_W, S.offL, viewH))
            inner.props.position = v2(0, -S.offL)
        end
        local t = uiScroll.thumb(S.hL, viewH, viewH - 2 * U.L.ARROW_H, S.offL)
        local bar = N(pre .. 'LeftCol', pre .. 'List', pre .. 'ListBar')
        if bar then bar.props = bar.props or {}; bar.props.visible = t.visible end
        local thumb = N(pre .. 'LeftCol', pre .. 'List', pre .. 'ListBar', 'thumb')
        if thumb and thumb.props then
            thumb.props.size = v2(U.L.BAR_W - 5, t.height)
            thumb.props.position = v2(2, U.L.ARROW_H + t.top)
        end
        local counter = N(pre .. 'LeftCol', pre .. 'Status', pre .. 'Counter')
        if counter then counter.props.text = counterText() end
        pcall(menu.update, menu)
    end
    P.refresh = refreshList

    local function applyL()
        local menu = U.getMenu()
        if not menu then return end
        local listW, _, viewH = dims(U.sizes())
        S.offL = U.applyScrollPane {
            offset = S.offL, contentH = S.hL, viewH = viewH, el = menu, find = U.nodeByPath,
            inner = pagePath(pre .. 'LeftCol', pre .. 'List', pre .. 'ListVp', pre .. 'ListInner'),
            thumb = pagePath(pre .. 'LeftCol', pre .. 'List', pre .. 'ListBar', 'thumb'),
            renderSlice = function(off, vh) return sliceNodes(listW - U.L.BAR_W, off, vh) end,
        }
    end
    local function applyD()
        local menu = U.getMenu()
        if not menu then return end
        local s = U.sizes()
        S.offD = U.applyScrollPane {
            offset = S.offD, contentH = S.hD, viewH = s.contentH, el = menu, find = U.nodeByPath,
            inner = pagePath(pre .. 'Detail', pre .. 'DetailVp', pre .. 'DetailInner'),
            thumb = pagePath(pre .. 'Detail', pre .. 'DetailBar', 'thumb'),
        }
    end

    function P.scrollBy(delta)
        local s = U.sizes()
        if S.active == 'detail' then
            S.offD = uiScroll.clamp(S.offD + delta, S.hD, s.contentH)
            applyD()
        else
            local _, _, viewH = dims(s)
            S.offL = uiScroll.clamp(S.offL + delta, S.hL, viewH)
            applyL()
        end
    end

    function P.isTyping() return false end
    function P.selected() return selectedItem() end
    function P.filter() return S.filter end
    function P.setFilter(key) S.filter = key; S.offL = 0 end
    function P.rows() return S.rows end
    function P.state() return S end

    -- Select an entry and unfold everything above it (groups, and the "not read yet" fold when it sits in there);
    -- the list scrolls so the row is in view. The caller rebuilds / switches the page afterwards.
    function P.select(id)
        S.selectedId = id; S.offD = 0
        local it
        for _, o in ipairs(cfg.items() or {}) do if o.id == id then it = o; break end end
        if not it then return end
        if not cfg.filters or not filterPred()(it) then S.filter = cfg.filters and cfg.filters[1] and cfg.filters[1].key or S.filter end
        S.query = ''
        local key = ''
        for _, title in ipairs(pathOf(it)) do key = key .. '\1' .. title; S.open[key] = true end
        if isHidden(it) then S.open[key .. '\2hidden'] = true end
        buildRows()
        local _, _, viewH = dims(U.sizes())
        for i, row in ipairs(S.rows) do
            if row.item and row.item.id == id then
                S.offL = uiScroll.clamp((i - 1) * ROW_H - math.floor(viewH / 3), S.hL, viewH)
                break
            end
        end
    end

    -- Open one top-level group (e.g. "Letters and notes"), fold the other top-level groups, and scroll it to the top.
    function P.focus(title)
        for k in pairs(S.open) do
            if k:sub(1, 1) == '\1' and not k:find('[\1\2]', 2) then S.open[k] = nil end
        end
        local key = '\1' .. title
        S.open[key] = true
        S.query = ''
        buildRows()
        S.offL = 0
        for i, row in ipairs(S.rows) do
            if row.key == key then S.offL = (i - 1) * ROW_H; break end
        end
        local _, _, viewH = dims(U.sizes())
        S.offL = uiScroll.clamp(S.offL, S.hL, viewH)
    end

    -- Unfold a group path ({ 'Skill books', 'Combat' }).
    function P.open(path)
        local key = ''
        for _, title in ipairs(path or {}) do key = key .. '\1' .. title; S.open[key] = true end
    end

    -- ---- page ------------------------------------------------------------------------------------------------------
    local function buildDetail(W, H)
        local nodes, h = {}, 0
        local function push(node, height) nodes[#nodes + 1] = node; h = h + height end
        local IW = W - U.L.BAR_W - 2 * U.L.PAD
        push({ props = { size = v2(0, 4) } }, 4)
        if cfg.summary then
            local ok, txt = pcall(cfg.summary)
            if ok and txt and txt ~= '' then
                push(c.subtitle(txt), U.L.TITLE_H)
                push({ props = { size = v2(0, 6) } }, 6)
            end
        end
        local ok, err = pcall(cfg.detail, selectedItem(), function(node, height)
            push({ type = ui.TYPE.Flex, props = { horizontal = true, autoSize = true },
                   content = ui.content { { props = { size = v2(U.L.PAD, 0) } }, node } }, height)
        end, IW)
        if not ok then push(c.paragraph(tostring(err), IW), 40) end
        S.hD = h
        S.offD = uiScroll.clamp(S.offD, S.hD, H)
        return U.scrollPane(pre .. 'Detail', W, H, nodes, S.hD, S.offD,
            function(d) S.offD = uiScroll.clamp(S.offD + d, S.hD, H); applyD() end,
            function() S.active = 'detail' end, U.L.SCROLL_SLACK)
    end

    function P.buildPage(s)
        local L = U.L
        buildRows()
        local listW, detailW, listViewH = dims(s)
        S.offL = uiScroll.clamp(S.offL, S.hL, listViewH)
        local list = U.scrollPane(pre .. 'List', listW, listViewH, sliceNodes(listW - L.BAR_W, S.offL, listViewH), S.hL, S.offL,
            function(d) S.offL = uiScroll.clamp(S.offL + d, S.hL, listViewH); applyL() end,
            function() S.active = 'list' end)
        local function fbtn(f)
            return c.button(cfg.l10n(f.label), function() S.filter = f.key; S.offL = 0; U.rebuild() end,
                { active = S.filter == f.key })
        end
        local frow = { { props = { size = v2(L.ICON_MARGIN, 0) } } }
        for i, f in ipairs(cfg.filters or {}) do
            if i > 1 then frow[#frow + 1] = { props = { size = v2(L.TAB_GAP, 0) } } end
            frow[#frow + 1] = fbtn(f)
        end
        local filterRow = { type = ui.TYPE.Flex, props = { horizontal = true, size = v2(listW, 26), autoSize = false, arrange = ui.ALIGNMENT.Center },
                            content = ui.content(frow) }
        local toggleRows = {}
        for _, group in ipairs(toggleLayout(listW)) do
            local trow = { { props = { size = v2(L.ICON_MARGIN, 0) } } }
            for i, t in ipairs(group) do
                if i > 1 then trow[#trow + 1] = { props = { size = v2(L.TAB_GAP, 0) } } end
                local ok, txt = pcall(t.label)
                trow[#trow + 1] = c.button(ok and tostring(txt) or '?', function() t.onClick(); S.offL = 0; U.rebuild() end,
                    { active = t.active and t.active() or false })
            end
            toggleRows[#toggleRows + 1] = { type = ui.TYPE.Flex, props = { horizontal = true, size = v2(listW, 26), autoSize = false, arrange = ui.ALIGNMENT.Center },
                                            content = ui.content(trow) }
        end
        if #toggleRows == 0 then toggleRows[1] = { props = { size = v2(listW, 26) } } end
        local searchRow = {
            type = ui.TYPE.Flex, props = { horizontal = true, size = v2(listW, L.SEARCH_H), autoSize = false, arrange = ui.ALIGNMENT.Center },
            content = ui.content {
                { props = { size = v2(L.ICON_MARGIN, 0) } },
                U.searchBox(pre .. 'Search', function() return S.query end, function(text)
                    S.query = text; S.offL = 0; refreshList()
                end),
                { props = { size = v2(L.ICON_MARGIN, 0) } },
            },
        }
        local status = {
            name = pre .. 'Status', type = ui.TYPE.Widget, props = { size = v2(listW, L.STATUS_H) },
            content = ui.content {
                { template = I.MWUI.templates.horizontalLine },
                { name = pre .. 'Counter', type = ui.TYPE.Text, template = I.MWUI.templates.textNormal,
                  props = { text = counterText(), textColor = c.GRAY, textSize = 14,
                            position = v2(-2, 0), relativePosition = v2(1, 0.5), anchor = v2(1, 0.5) } },
            },
        }
        local left = { filterRow }
        for _, r in ipairs(toggleRows) do left[#left + 1] = r end
        left[#left + 1] = searchRow
        left[#left + 1] = list
        left[#left + 1] = status
        return {
            name = pre .. 'Page', type = ui.TYPE.Flex,
            props = { horizontal = true, size = v2(s.innerW, s.contentH), autoSize = false },
            content = ui.content {
                { name = pre .. 'LeftCol', type = ui.TYPE.Flex,
                  props = { horizontal = false, size = v2(listW, s.contentH), autoSize = false },
                  content = ui.content(left) },
                { type = ui.TYPE.Flex, props = { horizontal = true }, external = { stretch = 1 },
                  content = ui.content {
                      { template = I.MWUI.templates.verticalLine, external = { stretch = 1 } },
                      { props = { size = v2(L.DETAIL_GAP, 0) } },
                  } },
                buildDetail(detailW, s.contentH),
            },
        }
    end

    return P
end

return M
