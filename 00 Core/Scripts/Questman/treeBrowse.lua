-- Questman add-on helper: treeBrowse -- a browse tab with a NESTED tree (landscape / region / city ...) and expandable
-- "buildings" (an item that has child items, e.g. a house with a cellar). Part of Questman Core (one copy for the NPCs,
-- Places and Treasures add-ons). With nothing selected, the detail pane also shows the state of the world index.
-- cfg fields:
--     path     = function(item) -> { 'Vvardenfell', 'Bitter Coast', 'Seyda Neen' }   (nested group titles, outermost first)
--     parentId = function(item) -> id of the item this one sits inside, or nil            (building -> inner cells)
--     groupSort= function(titleA, titleB, depth) -> bool                                  (optional)
-- Click on a building row selects it AND folds / unfolds its inner cells. P.select(id) unfolds everything above the item.

local ui = require('openmw.ui')
local util = require('openmw.util')
local I = require('openmw.interfaces')
local async = require('openmw.async')

local uiSearch = require('scripts.questman.uiSearch')
local uiScroll = require('scripts.questman.uiScroll')
local core = require('openmw.core')
local worldData = require('scripts.questman.worldData')
local coreL10n = core.l10n('QuestmanCore')

local v2 = util.vector2
local M = {}

local ROW_H = 20
local LIST_FRAC = 0.46
local ROW_CAP = 500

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
    local itemsNow = {}

    local function cb(fn) return async:callback(fn) end
    function P.label(key, args) return cfg.l10n(key, args) end

    local function textOf(item) return cfg.searchText and cfg.searchText(item) or '' end

    local function filterPred()
        for _, f in ipairs(cfg.filters or {}) do
            if f.key == S.filter then return f.pred end
        end
        return function() return true end
    end

    local function pathOf(it)
        if cfg.path then
            local p = cfg.path(it)
            if p and #p > 0 then return p end
        end
        return { cfg.groupOf and cfg.groupOf(it) or it.group or '?' }
    end

    local function buildRows()
        itemsNow = cfg.items() or {}
        local pred = filterPred()
        local list, byId = {}, {}
        S.total = #itemsNow
        for _, it in ipairs(itemsNow) do
            if pred(it) then list[#list + 1] = it; byId[it.id] = it end
        end
        S.shown = #list
        local rows = {}
        local function isDone(it) return cfg.isDone and cfg.isDone(it) end
        if uiSearch.isActive(S.query) then
            local found = uiSearch.search(uiSearch.index(list, function(it) return textOf(it) end), S.query)
            local n = 0
            for _, bucket in ipairs({ found.byName, found.byText }) do
                for _, it in ipairs(bucket) do
                    n = n + 1
                    if n > ROW_CAP then break end
                    rows[#rows + 1] = { item = it, depth = 1, nkids = 0 }
                end
            end
            S.shown = #found.byName + #found.byText
            if S.shown > ROW_CAP then rows[#rows + 1] = { more = S.shown - ROW_CAP } end
        else
            local root = { kids = {}, kidList = {}, items = {}, depth = 0 }
            local kidsOf = {}
            for _, it in ipairs(list) do
                local pid = cfg.parentId and cfg.parentId(it)
                if pid and pid ~= it.id and byId[pid] then
                    local t = kidsOf[pid]; if not t then t = {}; kidsOf[pid] = t end
                    t[#t + 1] = it
                end
            end
            local function weight(it)      -- 1 + inner cells (for the counters)
                local n, d = 1, isDone(it) and 1 or 0
                for _, k in ipairs(kidsOf[it.id] or {}) do local a2, b2 = weight(k); n = n + a2; d = d + b2 end
                return n, d
            end
            for _, it in ipairs(list) do
                local pid = cfg.parentId and cfg.parentId(it)
                if not (pid and pid ~= it.id and byId[pid]) then
                    local node, key = root, ''
                    local tot, done = weight(it)
                    for d, title in ipairs(pathOf(it)) do
                        key = key .. '\1' .. title
                        local ch = node.kids[title]
                        if not ch then
                            ch = { title = title, key = key, depth = d, kids = {}, kidList = {}, items = {}, done = 0, total = 0 }
                            node.kids[title] = ch; node.kidList[#node.kidList + 1] = ch
                        end
                        ch.total = ch.total + tot; ch.done = ch.done + done
                        node = ch
                    end
                    node.items[#node.items + 1] = it
                end
            end
            local n, capped = 0, false
            local function byName(a2, b2)
                local x, y = (a2.name or ''):lower(), (b2.name or ''):lower()
                if x ~= y then return uiSearch.lessIgnoreCase(a2.name or '', b2.name or '') end
                return tostring(a2.id) < tostring(b2.id)
            end
            local function emitItem(it, depth)
                if n >= ROW_CAP then capped = true; return end
                n = n + 1
                local kids = kidsOf[it.id]
                local key = 'b:' .. it.id
                local folded = kids and not S.open[key]
                local tot, done = weight(it)
                rows[#rows + 1] = { item = it, depth = depth, nkids = kids and #kids or 0, folded = folded, bkey = key, done = done, total = tot }
                if kids and not folded then
                    table.sort(kids, byName)
                    for _, k in ipairs(kids) do emitItem(k, depth + 1) end
                end
            end
            local function emit(node)
                local gs = cfg.groupSort
                table.sort(node.kidList, function(x, y)
                    if gs then return gs(x.title, y.title, x.depth) end
                    return uiSearch.lessIgnoreCase(x.title, y.title)
                end)
                for _, ch in ipairs(node.kidList) do
                    local folded = not S.open[ch.key]
                    rows[#rows + 1] = { header = ch.title, key = ch.key, depth = ch.depth, done = ch.done, total = ch.total, folded = folded }
                    if not folded then emit(ch) end
                end
                table.sort(node.items, byName)
                for _, it in ipairs(node.items) do emitItem(it, node.depth + 1) end
            end
            emit(root)
            if capped then rows[#rows + 1] = { more = S.shown - ROW_CAP } end
        end
        S.rows = rows
        S.hL = #rows * ROW_H
    end

    -- the toggle buttons wrap onto several rows when the list column is too narrow for them (~8 px per character)
    local function toggleLayout(listW)
        local rows, row, w = {}, {}, 0
        for _, t in ipairs(cfg.toggles or {}) do
            local ok, txt = pcall(t.label)
            local bw = (ok and #txt or 12) * 8 + 16
            if #row > 0 and w + bw > listW - 2 * U.L.ICON_MARGIN then rows[#rows + 1] = row; row, w = {}, 0 end
            row[#row + 1] = t; w = w + bw + U.L.TAB_GAP
        end
        if #row > 0 then rows[#rows + 1] = row end
        return rows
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
        for _, it in ipairs(itemsNow) do if it.id == S.selectedId then return it end end
        return nil
    end
    function P.selected() return selectedItem() end
    function P.select(id)
        S.selectedId = id; S.offD = 0
        for _, it in ipairs(cfg.items() or {}) do
            if it.id == id then
                local key = ''
                for _, title in ipairs(pathOf(it)) do key = key .. '\1' .. title; S.open[key] = true end
                local pid, guard = cfg.parentId and cfg.parentId(it), 0
                while pid and guard < 20 do
                    S.open['b:' .. pid] = true; guard = guard + 1
                    local par
                    for _, o in ipairs(itemsNow) do if o.id == pid then par = o; break end end
                    pid = par and cfg.parentId and cfg.parentId(par) or nil
                end
                break
            end
        end
    end
    function P.filter() return S.filter end
    function P.setFilter(key) S.filter = key; S.offL = 0 end

    local refreshList

    -- header row: indent, optional icon (cfg.headerIcon(title, depth) -> texture path), the title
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
        if row.more then
            return { type = ui.TYPE.Flex, props = { horizontal = true, size = v2(W, ROW_H), autoSize = false, arrange = ui.ALIGNMENT.Center },
                     content = ui.content { { props = { size = v2(U.L.ICON_MARGIN + 6, 0) } },
                         { type = ui.TYPE.Text, template = I.MWUI.templates.textNormal,
                           props = { text = '... ' .. cfg.l10n('more_rows', { n = row.more }), textColor = c.GRAY, textSize = 14 } } } }
        end
        if row.header then
            local t = row.header
            local label = (row.folded and '+ ' or '- ') .. t .. ' (' .. (cfg.isDone and (row.done .. '/') or '') .. row.total .. ')'
            return {
                type = ui.TYPE.Flex,
                props = { horizontal = true, size = v2(W, ROW_H), autoSize = false, arrange = ui.ALIGNMENT.Center },
                content = ui.content(headerCells(row, label)),
                events = { mouseClick = cb(function() S.open[row.key] = (not S.open[row.key]) or nil; refreshList() end) },
            }
        end
        local it = row.item
        local sel = it.id == S.selectedId
        local text, color, tag, tagColor = cfg.row(it, sel)
        if row.nkids and row.nkids > 0 then
            text = (row.folded and '+ ' or '- ') .. text .. ' (' .. (cfg.isDone and (row.done .. '/') or '') .. row.total .. ')'
        end
        local cells = { { props = { size = v2(U.L.PAD + 6 + ((row.depth or 1) - 1) * 12, 0) } } }
        local icons = cfg.rowIcons and cfg.rowIcons(it) or nil          -- small role icons before the name
        if icons then
            for _, path in ipairs(icons) do
                local ok, tex = pcall(ui.texture, { path = path })
                if ok and tex then cells[#cells + 1] = { type = ui.TYPE.Image, props = { resource = tex, size = v2(16, 16) } }; cells[#cells + 1] = { props = { size = v2(2, 0) } } end
            end
        end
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
                if row.bkey then S.open[row.bkey] = (not S.open[row.bkey]) or nil end
                if cfg.onSelect then pcall(cfg.onSelect, it) end
                U.rebuild()
            end) },
        }
    end

    local function rowNodes(W)
        local nodes = {}
        for i, row in ipairs(S.rows) do nodes[i] = rowNode(row, W) end
        return nodes
    end

    local function counterText() return S.shown .. ' / ' .. S.total end

    refreshList = function()
        local menu = U.getMenu()
        if not menu then return end
        local listW, _, viewH = dims(U.sizes())
        buildRows()
        S.offL = uiScroll.clamp(S.offL, S.hL, viewH)
        local inner = N(pre .. 'LeftCol', pre .. 'List', pre .. 'ListVp', pre .. 'ListInner')
        if inner then
            inner.content = ui.content(rowNodes(listW - U.L.BAR_W))
            inner.props.position = v2(0, -S.offL)
        end
        local bar = N(pre .. 'LeftCol', pre .. 'List', pre .. 'ListBar')
        if bar then
            local t = uiScroll.thumb(S.hL, viewH, viewH - 2 * U.L.ARROW_H, S.offL)
            bar.props = bar.props or {}
            bar.props.visible = t.visible
        end
        local counter = N(pre .. 'LeftCol', pre .. 'Status', pre .. 'Counter')
        if counter then counter.props.text = counterText() end
        pcall(menu.update, menu)
    end
    P.refresh = refreshList

    local function applyL()
        local menu = U.getMenu()
        if not menu then return end
        local _, _, viewH = dims(U.sizes())
        S.offL = U.applyScrollPane {
            offset = S.offL, contentH = S.hL, viewH = viewH, el = menu, find = U.nodeByPath,
            inner = pagePath(pre .. 'LeftCol', pre .. 'List', pre .. 'ListVp', pre .. 'ListInner'),
            thumb = pagePath(pre .. 'LeftCol', pre .. 'List', pre .. 'ListBar', 'thumb'),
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
    function P.rows() return S.rows end
    function P.open(key) S.open[key] = true end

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
        local function indent(node, height)
            push({ type = ui.TYPE.Flex, props = { horizontal = true, autoSize = true },
                   content = ui.content { { props = { size = v2(U.L.PAD, 0) } }, node } }, height)
        end
        local sel = selectedItem()
        local ok, err = pcall(cfg.detail, sel, indent, IW)
        if not ok then push(c.paragraph(tostring(err), IW), 40) end
        if not sel then pcall(P.indexPanel, indent, IW) end
        S.hD = h
        S.offD = uiScroll.clamp(S.offD, S.hD, H)
        return U.scrollPane(pre .. 'Detail', W, H, nodes, S.hD, S.offD,
            function(d) S.offD = uiScroll.clamp(S.offD + d, S.hD, H); applyD() end,
            function() S.active = 'detail' end, U.L.SCROLL_SLACK)
    end

    -- the world index: state, size, rebuild / report buttons
    function P.indexPanel(push, W)
        local st = worldData.status()
        local function para(t, col) push(c.paragraph(t, W, col), uiScroll.estimateTextHeight(t, W) + 2) end
        push({ props = { size = v2(0, 14) } }, 14)
        push(c.subtitle(coreL10n('index_title')), U.L.TITLE_H)
        if st.state == 'scanning' then
            para(coreL10n('index_scanning', { pct = math.floor((st.fraction or 0) * 100) }))
            para(coreL10n('index_scanning_hint'), c.GRAY)
            return
        end
        if st.state == 'ready' and st.stats then
            local s2 = st.stats
            para(coreL10n('index_ready', { plugins = s2.readable or s2.plugins or 0, npcs = s2.npcs or 0, places = s2.places or 0,
                                           items = s2.items or 0, books = s2.books or 0, quests = s2.quests or 0, seconds = s2.seconds or 0 }))
        elseif st.state == 'off' then
            para(coreL10n('index_off'))
            return
        elseif st.legacy then
            para(coreL10n('index_legacy'))
        else
            para(coreL10n('index_none'))
        end
        local I2 = require('openmw.interfaces')
        local data = I2.QuestmanData
        if data and data.worldAvailable and data.worldAvailable() then
            push({ props = { size = v2(0, 6) } }, 6)
            local gap = { props = { size = v2(8, 0) } }
            push({ type = ui.TYPE.Flex, props = { horizontal = true }, content = ui.content {
                c.button(coreL10n('index_rebuild'), function() data.worldRebuild(); U.rebuild() end, { width = 170, height = 18 }),
                gap,
                c.button(coreL10n('index_report'), function() data.worldReport(); ui.showMessage(coreL10n('index_report_done')) end, { width = 170, height = 18 }),
            } }, 22)
            para(coreL10n('index_rebuild_hint'), c.GRAY)
        end
    end

    function P.buildPage(s)
        local L = U.L
        buildRows()
        local listW, detailW, listViewH = dims(s)
        S.offL = uiScroll.clamp(S.offL, S.hL, listViewH)
        local list = U.scrollPane(pre .. 'List', listW, listViewH, rowNodes(listW - L.BAR_W), S.hL, S.offL,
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
                trow[#trow + 1] = c.button(t.label(), function() t.onClick(); U.rebuild() end,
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
        return {
            name = pre .. 'Page', type = ui.TYPE.Flex,
            props = { horizontal = true, size = v2(s.innerW, s.contentH), autoSize = false },
            content = ui.content {
                { name = pre .. 'LeftCol', type = ui.TYPE.Flex,
                  props = { horizontal = false, size = v2(listW, s.contentH), autoSize = false },
                  content = ui.content((function() local t = { filterRow }; for _, r in ipairs(toggleRows) do t[#t + 1] = r end; t[#t + 1] = searchRow; t[#t + 1] = list; t[#t + 1] = status; return t end)()) },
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
