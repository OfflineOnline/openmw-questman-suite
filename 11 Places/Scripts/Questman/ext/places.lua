-- Questman add-on "Places": a tab listing every enterable / named place of your load order (from the world index),
-- grouped by city or region, with a [M] mark for places added by a mod and the day you last visited. Visits are noticed
-- from now on; for an EXISTING save use "Mark this whole area as visited". Names can be hidden until you have been there.
-- Saved in the save game under placeVisited / placeFlag.
local core = require('openmw.core')

local M = {}
local l10n = core.l10n('QuestmanPlaces')

-- ============================================================================================ provider (data) side
function M.provider(P)
    local self = require('openmw.self')
    local state = { visited = {}, group = 'tree', hide = true, outdoors = true, topics = true, here = nil, gone = {}, showGone = false }

    P.onLoad(function(d)
        state.visited = d.placeVisited or {}
        state.gone = d.placeGone or {}
        state.group = d.placeGroup == 'mod' and 'mod' or 'tree'
        if d.placeSpoil ~= nil then state.hide = d.placeSpoil else state.hide = true end   -- names stay hidden until visited
        if d.placeOutdoors ~= nil then state.outdoors = d.placeOutdoors end
        if d.placeTopics2 ~= nil then state.topics = d.placeTopics2 else state.topics = true end
    end)
    P.onSave(function()
        return { placeVisited = state.visited, placeGone = state.gone, placeGroup = state.group, placeSpoil = state.hide,
                 placeOutdoors = state.outdoors, placeTopics2 = state.topics }
    end)

    local timer, last = 0, nil
    P.onUpdate(function(dt)
        timer = timer + dt
        if timer < 0.5 then return end
        timer = 0
        local cell = self.cell
        if not cell then return end
        local name = cell.name
        if not name or name == '' then state.here = nil; last = nil; return end
        local key = name:lower()
        state.here = key
        if key == last then return end
        last = key
        local now = core.getGameTime()
        local e = state.visited[key]
        if not e then e = { f = now, n = 0 }; state.visited[key] = e end
        e.t = now
        e.n = (e.n or 0) + 1
    end)

    P.addInterface {
        placeState = function() return state end,
        placeGone = function(key, on) if on then state.gone[key] = true else state.gone[key] = nil end end,
        placeSet = function(key, on, nameFallback)
            if on then
                local now = core.getGameTime()
                local e = state.visited[key] or { f = now, n = 0 }
                e.t = e.t or now; e.n = math.max(1, e.n or 0); e.m = true; e.nm = e.nm or nameFallback
                state.visited[key] = e
            else
                state.visited[key] = nil
            end
        end,
    }
end

-- ============================================================================================ window side
function M.ui(U)
    local ui = require('openmw.ui')
    local util = require('openmw.util')
    local I = require('openmw.interfaces')
    local X = require('scripts.questman.extUtil')
    local B = require('scripts.questman.treeBrowse')
    local RI = require('scripts.questman.regionInfo')
    local D = require('scripts.questman.placeData')
    local c = U.components
    local v2 = util.vector2
    local ROWH = 20

    local function L(k, a) return l10n(k, a) end
    local function state() return I.QuestmanData.placeState() end

    local items, extraFor = {}, nil
    local proxies, entries = {}, {}                 -- hidden-name stand-ins / Topics-tab entries, per place key
    local function allItems()
        local st = state()
        local n = 0
        for _ in pairs(st.visited) do n = n + 1 end
        local key = tostring(D.stamp()) .. ':' .. n             -- new world index or new visits: rebuild
        if extraFor == key and #items > 0 then return items end
        if extraFor and extraFor:match('^[^:]*') ~= key:match('^[^:]*') then proxies = {}; entries = {} end
        extraFor = key
        items = {}
        for _, it in ipairs(D.list()) do items[#items + 1] = it end
        for key, e in pairs(st.visited) do          -- visited places the generated list does not know
            if not D.byKey(key) then
                items[#items + 1] = { id = key, name = e.nm or key, area = L('unknown_group'), region = L('unknown_group'), land = L('unknown_group'),
                                      interior = true, known = false }
            end
        end
        return items
    end

    local function isVisited(it) return state().visited[it.id] ~= nil end
    local function hereArea()
        local k = state().here
        if not k then return nil end
        local p = D.byKey(k)
        return p and p.area or nil
    end

    local function visible()
        local st = state()
        local out = {}
        for _, it in ipairs(allItems()) do
            if (st.outdoors or it.interior) and (st.showGone or not st.gone[it.id]) then
                if st.hide and not isVisited(it) then
                    local p = proxies[it.id]
                    if not p then
                        p = { id = it.id, name = L('hidden_name'), area = it.area, region = it.region, land = it.land, parent = it.parent, mod = it.mod,
                              interior = it.interior, known = it.known, hidden = true, real = it }
                        proxies[it.id] = p
                    end
                    out[#out + 1] = p
                else
                    out[#out + 1] = it
                end
            end
        end
        return out
    end

    local page
    local armedArea
    local function detail(it, push, W)
        if not it then
            local k = D.available() and 'select_hint' or 'no_data'
            push(c.paragraph(L(k), W), X.paraH(L(k), W))
            return
        end
        local st = state()
        local e = st.visited[it.id]
        local hidden = it.hidden and not e
        push(c.subtitle(hidden and L('hidden_name') or it.name), U.L.TITLE_H)
        push(c.labelValue(L('status') .. ':', L(e and 'st_met' or 'st_todo'), e and X.GREEN or c.LABEL_COLOR), ROWH)
        push({ props = { size = v2(0, 4) } }, 4)
        if hidden then
            local wh = L('area') .. ': ' .. RI.line(it.land, it.region, it.area)
            push(c.paragraph(wh, W), X.paraH(wh, W))
            push(c.paragraph(L('hidden_hint'), W), X.paraH(L('hidden_hint'), W))
            return
        end
        push(c.labelValue(L('kind') .. ':', L(it.interior and 'kind_i' or 'kind_e'), c.LABEL_COLOR), ROWH)
        local wh = L('area') .. ': ' .. RI.line(it.land, it.region, it.area)
        push(c.paragraph(wh, W), X.paraH(wh, W))
        if it.parent then
            local par = D.byKey(it.parent)
            if par then push(c.labelValue(L('inside') .. ':', par.name, c.LABEL_COLOR), ROWH) end
        end
        if it.known ~= false then
            push(c.labelValue(L('origin') .. ':', it.mod or L('vanilla'), it.mod and X.BLUE or c.LABEL_COLOR), ROWH)
        end
        if e then
            if e.f then push(c.labelValue(L('first') .. ':', L('day', { day = X.day(e.f) }), c.LABEL_COLOR), ROWH) end
            if e.t then push(c.labelValue(L('last') .. ':', L('day', { day = X.day(e.t) }) .. '  (' .. L('times', { n = e.n or 1 }) .. ')', c.LABEL_COLOR), ROWH) end
        end
        -- how much of the area is done
        local tot, met = 0, 0
        for _, o in ipairs(allItems()) do
            if o.area == it.area and o.land == it.land then tot = tot + 1; if isVisited(o) then met = met + 1 end end
        end
        push(c.labelValue(L('in_area') .. ':', L('in_area_n', { met = met, total = tot }), c.LABEL_COLOR), ROWH)
        push({ props = { size = v2(0, 8) } }, 8)
        local function btn(text, fn) return c.button(text, fn, { width = 230, height = 18 }) end
        local function after() U.touchTopics(); U.rebuild() end
        push(e and btn(L('btn_unmet'), function() I.QuestmanData.placeSet(it.id, false); after() end)
                or btn(L('btn_met'), function() I.QuestmanData.placeSet(it.id, true, it.name); after() end), 22)
        if it.known ~= false then
            local armed = armedArea == (it.land or "") .. "|" .. it.area
            push({ props = { size = v2(0, 4) } }, 4)
            push(btn(L(armed and 'btn_area_sure' or 'btn_area'), function()
                if not armed then armedArea = (it.land or "") .. "|" .. it.area; U.rebuild(); return end
                armedArea = nil
                for _, o in ipairs(allItems()) do
                    if o.area == it.area and o.land == it.land and not isVisited(o) then I.QuestmanData.placeSet(o.id, true, o.name) end
                end
                after()
            end), 22)
        end
        if it.known ~= false then
            local isGone = st.gone[it.id]
            push({ props = { size = v2(0, 4) } }, 4)
            push(btn(L(isGone and 'btn_real' or 'btn_gone'), function() I.QuestmanData.placeGone(it.id, not isGone); after() end), 22)
            if isGone then push(c.paragraph(L('gone_hint'), W), X.paraH(L('gone_hint'), W)) end
        end
        local inTopics = U.getActivePage() == 'topics'
        push({ props = { size = v2(0, 4) } }, 4)
        push(btn(L(inTopics and 'btn_tab' or 'btn_topics'), function()
            if inTopics then page.select(it.id); U.goToPage('places') else U.openTopic('place:' .. it.id) end
        end), 22)
    end

    local function groupSort(a, b, depth) return RI.less(a, b, depth, L('unknown_group')) end
    local function pathOf(it)
        if state().group == 'mod' then return { it.mod or L('vanilla'), it.area ~= '' and it.area or '?' } end
        return RI.path(it.land or '?', it.region ~= '' and it.region or '?', it.area ~= '' and it.area or '?')
    end
    local GROUPS = { 'tree', 'mod' }

    page = B.create {
        name = 'plc', U = U, l10n = L,
        items = visible,
        searchText = function(it) return (it.hidden and '' or (it.name .. ' ' .. RI.line(it.land, it.region, it.area, ' ') .. ' ' .. (it.mod or ''))) end,
        path = pathOf,
        parentId = function(it) return it.parent end,
        groupSort = groupSort,
        headerIcon = function(title) return RI.icon(title) end,
        isDone = function(it) return isVisited(it) end,
        filters = {
            { key = 'all', label = 'filter_all', pred = function() return true end },
            { key = 'todo', label = 'filter_todo', pred = function(it) return not isVisited(it) end },
            { key = 'met', label = 'filter_met', pred = isVisited },
            { key = 'here', label = 'filter_here', pred = function(it) local a = hereArea(); return a ~= nil and it.area == a end },
        },
        toggles = {
            { label = function() return L('group_' .. state().group) end,
              onClick = function()
                  local st = state()
                  for i, g in ipairs(GROUPS) do if g == st.group then st.group = GROUPS[i % #GROUPS + 1]; break end end
              end },
            { label = function() return L(state().hide and 'spoilers_hide' or 'spoilers_show') end,
              onClick = function() local st = state(); st.hide = not st.hide; U.touchTopics() end },
            { label = function() return L(state().outdoors and 'outdoors_on' or 'outdoors_off') end,
              onClick = function() local st = state(); st.outdoors = not st.outdoors; U.touchTopics() end },
            { label = function()
                  local n = 0; for _ in pairs(state().gone) do n = n + 1 end
                  return L(state().showGone and 'gone_shown' or 'gone_hidden', { n = n })
              end,
              onClick = function() local st = state(); st.showGone = not st.showGone; U.touchTopics() end },
            { label = function() return L(state().topics and 'topics_all' or 'topics_off') end,
              onClick = function() local st = state(); st.topics = not st.topics; U.touchTopics() end },
        },
        row = function(it)
            local v = state().visited[it.id]
            local tag, tagColor = '', nil
            if state().gone[it.id] then return '[?] ' .. it.name, X.GRAY, tag, tagColor end
            if it.mod then tag = '[M]'; tagColor = X.BLUE end
            if v and v.t then tag = (tag ~= '' and (tag .. ' ') or '') .. L('day', { day = X.day(v.t) }) end
            return (v and '[x] ' or '[ ] ') .. it.name, v and X.GREEN or nil, tag, tagColor
        end,
        detail = detail,
        summary = function()
            local met, total = 0, 0
            for _, it in ipairs(visible()) do total = total + 1; if isVisited(it) then met = met + 1 end end
            return L('summary', { met = met, total = total })
        end,
    }

    U.addPage { key = 'places', label = function() return L('tab') end, build = page.buildPage, scrollBy = page.scrollBy, isTyping = page.isTyping }

    U.addTopicSource {
        list = function()
            if not state().topics then return {} end
            local out = {}
            for _, it in ipairs(visible()) do
                if isVisited(it) then
                    local e = entries[it.id]
                    if not e then
                        e = { id = 'place:' .. it.id, name = it.name, color = X.AMBER, search = it.name .. ' ' .. it.area,
                              detail = function(push, W) detail(it, push, W) end }
                        entries[it.id] = e
                    end
                    out[#out + 1] = e
                end
            end
            table.sort(out, function(a, b) return a.name:lower() < b.name:lower() end)
            return out
        end,
    }
end

return M
