-- Questman add-on "Treasures": a tab with the unique / legendary items of your load order (from the world index):
-- where each one lies, who carries it, which mod added it, and whether you have found it. "Found" is noticed by looking
-- into your inventory in the background (so it works for EXISTING saves for everything you carry or wear right now);
-- items you stored away earlier can be ticked by hand. Saved under treasureFound (own key).
local core = require('openmw.core')

local M = {}
local l10n = core.l10n('QuestmanTreasures')

-- ============================================================================================ provider (data) side
function M.provider(P)
    local types = require('openmw.types')
    local self = require('openmw.self')
    local D = require('scripts.questman.treasureData')
    local state = { found = {}, group = 'type', hide = true, topics = true, hints = {} }

    P.onLoad(function(d)
        state.found = d.treasureFound or {}
        state.group = d.treasureGroup2 or 'type'
        if d.treasureSpoil ~= nil then state.hide = d.treasureSpoil else state.hide = true end   -- LotD style: nothing is given away
        state.hints = d.treasureHints or {}
        if d.treasureTopics2 ~= nil then state.topics = d.treasureTopics2 end
    end)
    P.onSave(function()
        return { treasureFound = state.found, treasureGroup2 = state.group, treasureSpoil = state.hide, treasureHints = state.hints, treasureTopics2 = state.topics }
    end)

    local ids, idx, idsFor = nil, 1, nil
    P.onUpdate(function()
        if not ids or idsFor ~= D.stamp() then           -- (again) when a new world index arrives
            idsFor = D.stamp()
            ids, idx = {}, 1
            for _, it in ipairs(D.list()) do ids[#ids + 1] = it.id end
        end
        if #ids == 0 then return end
        local ok, inv = pcall(types.Actor.inventory, self)
        if not ok or not inv then return end
        for _ = 1, 40 do                                    -- a slice per frame: the whole list every second or so
            local id = ids[idx]
            idx = idx % #ids + 1
            if not state.found[id] then
                local ok2, n = pcall(inv.countOf, inv, id)
                if ok2 and n and n > 0 then
                    local cell = self.cell and self.cell.name
                    state.found[id] = { t = core.getGameTime(), c = (cell and cell ~= '') and cell or nil }
                end
            end
        end
    end)

    P.addInterface {
        treasureState = function() return state end,
        treasureHint = function(id, level) state.hints[id] = level end,
        treasureSet = function(id, on)
            if on then state.found[id] = state.found[id] or { t = core.getGameTime(), m = true } else state.found[id] = nil end
        end,
    }
end

-- ============================================================================================ window side
function M.ui(U)
    local ui = require('openmw.ui')
    local util = require('openmw.util')
    local self = require('openmw.self')
    local I = require('openmw.interfaces')
    local X = require('scripts.questman.extUtil')
    local B = require('scripts.questman.treeBrowse')
    local RI = require('scripts.questman.regionInfo')
    local D = require('scripts.questman.treasureData')
    local c = U.components
    local v2 = util.vector2
    local ROWH = 20

    local function L(k, a) return l10n(k, a) end
    local function state() return I.QuestmanData.treasureState() end
    local function isFound(it) return state().found[it.id] ~= nil end

    local function curCell() local ok, n = pcall(function() return self.cell and self.cell.name end); return ok and n or nil end
    local placeData = X.try('scripts.questman.placeData')   -- optional: the Places add-on knows which area the current cell is in
    local function hereArea()
        local cn = curCell()
        if not cn or cn == '' then return nil end
        local p = placeData and placeData.byKey(cn:lower())
        return p and p.area or nil
    end

    -- Nothing is given away until you found the item or asked for hints: while "Names: hidden" an unfound item shows only
    -- its rank and type; each hint step uncovers a bit more (1 = landscape + region, 2 = city, 3 = everything).
    local function hintOf(it) return state().hints[it.id] or 0 end
    local function revealed(it) return not state().hide or isFound(it) or hintOf(it) >= 3 end
    local proxies, proxiesFor = {}, nil
    local function visible()
        local st = state()
        local out = {}
        if proxiesFor ~= D.stamp() then proxiesFor = D.stamp(); proxies = {} end
        for _, it in ipairs(D.list()) do
            if revealed(it) then
                out[#out + 1] = it
            else
                local p = proxies[it.id]
                if not p then
                    p = { id = it.id, name = L('hidden_name'), area = it.area, region = it.region, land = it.land, mod = it.mod, kind = it.kind, tier = it.tier,
                          value = it.value, ench = it.ench, srcs = {}, known = true, hidden = true, real = it }
                    proxies[it.id] = p
                end
                out[#out + 1] = p
            end
        end
        return out
    end

    local page
    local function detail(it, push, W)
        if not it then
            local k = D.available() and 'select_hint' or 'no_data'
            push(c.paragraph(L(k), W), X.paraH(L(k), W))
            return
        end
        local st = state()
        local e = st.found[it.id]
        local hidden = it.hidden and not e
        push(c.subtitle(hidden and L('hidden_name') or it.name), U.L.TITLE_H)
        local tcol = it.tier == 1 and X.GOLD or c.LABEL_COLOR
        push(c.labelValue(L('status') .. ':', L(e and 'st_met' or 'st_todo'), e and X.GREEN or c.LABEL_COLOR), ROWH)
        if e and e.t then
            local txt = e.c and L('found_info', { day = X.day(e.t), cell = e.c }) or L('found_info_nocell', { day = X.day(e.t) })
            push(c.labelValue(L('found_when') .. ':', txt, c.LABEL_COLOR), ROWH)
        end
        push({ props = { size = v2(0, 4) } }, 4)
        push(c.labelValue(L('rank') .. ':', L('tier_' .. it.tier), tcol), ROWH)
        if hidden then
            local h = hintOf(it)
            push(c.labelValue(L('type') .. ':', L('type_' .. it.kind), c.LABEL_COLOR), ROWH)
            if h >= 1 then local t = L('region_l') .. ': ' .. RI.regionLine(it.land, it.region); push(c.paragraph(t, W), X.paraH(t, W)) end
            if h >= 2 then push(c.labelValue(L('city_l') .. ':', it.area, c.LABEL_COLOR), ROWH) end
            push(c.paragraph(L('hidden_hint'), W), X.paraH(L('hidden_hint'), W))
            push({ props = { size = v2(0, 6) } }, 6)
            local function btn0(text, fn) return c.button(text, fn, { width = 230, height = 18 }) end
            local function after0() U.touchTopics(); U.rebuild() end
            if h < 1 then push(btn0(L('hint_1'), function() I.QuestmanData.treasureHint(it.id, 1); after0() end), 22); push({ props = { size = v2(0, 4) } }, 4) end
            if h < 2 then push(btn0(L('hint_2'), function() I.QuestmanData.treasureHint(it.id, 2); after0() end), 22); push({ props = { size = v2(0, 4) } }, 4) end
            push(btn0(L('hint_3'), function() I.QuestmanData.treasureHint(it.id, 3); after0() end), 22)
            push({ props = { size = v2(0, 4) } }, 4)
            push(btn0(L('btn_met'), function() I.QuestmanData.treasureSet(it.id, true); after0() end), 22)
            return
        end
        push(c.labelValue(L('type') .. ':', L('type_' .. it.kind) .. (it.ench and (', ' .. L('enchanted')) or ''), c.LABEL_COLOR), ROWH)
        push(c.labelValue(L('value') .. ':', tostring(it.value), c.LABEL_COLOR), ROWH)
        push(c.labelValue(L('origin') .. ':', it.mod or L('vanilla'), it.mod and X.BLUE or c.LABEL_COLOR), ROWH)
        local wh = L('area') .. ': ' .. RI.line(it.land, it.region, it.area)
        push(c.paragraph(wh, W), X.paraH(wh, W))
        if #it.srcs > 0 then
            push({ props = { size = v2(0, 6) } }, 6)
            push(c.textLine(L('sources') .. ':', c.LABEL_COLOR), ROWH)
            for _, s in ipairs(it.srcs) do
                local txt = '  ' .. L('src_' .. s.kind) .. ': ' .. s.text
                push(c.paragraph(txt, W), X.paraH(txt, W))
            end
        end
        push({ props = { size = v2(0, 8) } }, 8)
        local function btn(text, fn) return c.button(text, fn, { width = 230, height = 18 }) end
        local function after() U.touchTopics(); U.rebuild() end
        push(e and btn(L('btn_unmet'), function() I.QuestmanData.treasureSet(it.id, false); after() end)
                or btn(L('btn_met'), function() I.QuestmanData.treasureSet(it.id, true); after() end), 22)
        local inTopics = U.getActivePage() == 'topics'
        push({ props = { size = v2(0, 4) } }, 4)
        push(btn(L(inTopics and 'btn_tab' or 'btn_topics'), function()
            if inTopics then page.select(it.id); U.goToPage('treasures') else U.openTopic('item:' .. it.id) end
        end), 22)
    end

    local function groupSort(a, b, depth) return RI.less(a, b, depth, L('unknown_group')) end
    local function pathOf(it)
        local g = state().group
        if g == 'tier' then return { L('tier_' .. it.tier) } end
        if g == 'tree' and not it.hidden then return RI.path(it.land or '?', it.region ~= '' and it.region or '?', it.area ~= '' and it.area or '?') end
        if g == 'mod' and not it.hidden then return { it.mod or L('vanilla') } end
        return { L('type_' .. it.kind) }          -- spoiler-safe default: sections like a museum
    end
    local GROUPS = { 'type', 'tier', 'tree', 'mod' }

    page = B.create {
        name = 'trs', U = U, l10n = L,
        items = visible,
        searchText = function(it) return it.hidden and '' or (it.name .. ' ' .. it.area .. ' ' .. (it.mod or '')) end,
        path = pathOf,
        groupSort = groupSort,
        headerIcon = function(title) return RI.icon(title) end,
        isDone = isFound,
        filters = {
            { key = 'all', label = 'filter_all', pred = function() return true end },
            { key = 'todo', label = 'filter_todo', pred = function(it) return not isFound(it) end },
            { key = 'met', label = 'filter_met', pred = isFound },
            { key = 'art', label = 'filter_art', pred = function(it) return it.tier == 1 end },
            { key = 'here', label = 'filter_here', pred = function(it) local a = hereArea(); return a ~= nil and not it.hidden and it.area == a end },
        },
        toggles = {
            { label = function() return L('group_' .. state().group) end,
              onClick = function()
                  local st = state()
                  for i, g in ipairs(GROUPS) do if g == st.group then st.group = GROUPS[i % #GROUPS + 1]; break end end
              end },
            { label = function() return L(state().hide and 'spoilers_hide' or 'spoilers_show') end,
              onClick = function() local st = state(); st.hide = not st.hide; U.touchTopics() end },
            { label = function() return L(state().topics and 'topics_all' or 'topics_off') end,
              onClick = function() local st = state(); st.topics = not st.topics; U.touchTopics() end },
        },
        row = function(it)
            local f = isFound(it)
            local tag = (it.mod and '[M] ' or '') .. L('type_' .. it.kind)
            local col = f and X.GREEN or (it.tier == 1 and X.GOLD or nil)
            local nm = it.name .. ((not it.hidden and it.dupTag) and (' - ' .. it.dupTag) or '')
            return (f and '[x] ' or '[ ] ') .. nm, col, tag, it.mod and X.BLUE or nil
        end,
        detail = detail,
        summary = function()
            local met, total = 0, 0
            for _, it in ipairs(visible()) do total = total + 1; if isFound(it) then met = met + 1 end end
            return L('summary', { met = met, total = total })
        end,
    }

    U.addPage { key = 'treasures', label = function() return L('tab') end, build = page.buildPage, scrollBy = page.scrollBy, isTyping = page.isTyping }

    local entries, entriesFor = {}, nil
    U.addTopicSource {
        list = function()
            if not state().topics then return {} end
            if entriesFor ~= D.stamp() then entriesFor = D.stamp(); entries = {} end
            local out = {}
            for _, it in ipairs(visible()) do
                if isFound(it) then
                    local e = entries[it.id]
                    if not e then
                        e = { id = 'item:' .. it.id, name = it.name .. (it.dupTag and (' - ' .. it.dupTag) or ''), color = X.GOLD, search = it.name .. ' ' .. it.area,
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
