-- Questman add-on "NPCs": a tab with every NPC of your load order (from the world index) and whether you have
-- talked to them; their names also appear in blue at the BOTTOM of the Topics tab, so you can click one to see where
-- they stand and what they told you. Hostile NPCs are marked; anyone can be skipped by hand.
--   * Talking is noticed from now on (dialogue window opens). For an EXISTING save: people who spoke a topic line in your
--     journal count as "heard of", and the "mark this whole area as met" button catches up in bulk.
--   * Saved in the save game under npcMet / npcFlag (own keys, nothing else is touched).
local core = require('openmw.core')

local M = {}
local l10n = core.l10n('QuestmanNPCs')

-- ============================================================================================ provider (data) side
function M.provider(P)
    local types = require('openmw.types')
    local self = require('openmw.self')
    local state = { met = {}, flag = {}, seen = {}, topicsAll = true, group = 'tree', showGeneric = false, role = 'all', showWhere = false }

    P.onLoad(function(d)
        state.met = d.npcMet or {}
        state.flag = d.npcFlag or {}
        state.seen = d.npcSeen or {}
        if d.npcTopics2 ~= nil then state.topicsAll = d.npcTopics2 else state.topicsAll = true end
        state.group = (d.npcGroup == 'mod' or d.npcGroup == 'faction') and d.npcGroup or 'tree'
        state.showGeneric = d.npcGeneric == true
        state.showWhere = d.npcShowWhere == true
    end)
    P.onSave(function()
        return { npcMet = state.met, npcFlag = state.flag, npcSeen = state.seen, npcTopics2 = state.topicsAll,
                 npcGroup = state.group, npcGeneric = state.showGeneric, npcShowWhere = state.showWhere }
    end)

    P.onEvent('UiModeChanged', function(data)
        if not data or data.newMode ~= 'Dialogue' or not data.arg then return end
        if data.oldMode ~= nil then return end                 -- coming back from barter / training: same conversation
        local actor = data.arg
        if not types.NPC.objectIsInstance(actor) then return end
        local id = actor.recordId
        local rec = types.NPC.record(actor)
        local e = state.met[id] or { n = 0 }
        e.n = e.n + 1
        e.nm = rec and rec.name or id
        e.t = e.t or core.getGameTime()
        e.c = e.c or (self.cell and self.cell.name ~= '' and self.cell.name) or nil
        state.met[id] = e
        state.flag[id] = nil
    end)

    -- hostile NPCs attack on sight, so they can't be talked to: being near one (or it being dead) counts as "seen"
    local okN, nearby = pcall(require, 'openmw.nearby')
    local okD, DD = pcall(require, 'scripts.questman.npcData')
    local acc = 0
    P.onUpdate(function(dt)
        acc = acc + dt
        if acc < 1 then return end
        acc = 0
        if not okN or not okD or not DD.available() then return end
        local ok = pcall(function()
            local pos = self.position
            for _, a in ipairs(nearby.actors) do
                if a ~= self.object and types.NPC.objectIsInstance(a) then
                    local it = DD.byId(a.recordId)
                    if it and it.hostile then
                        local dead = false
                        pcall(function() dead = types.Actor.isDead(a) end)
                        if dead or (a.position - pos):length() < 2200 then
                            local e = state.seen[a.recordId]
                            if not e then e = { t = core.getGameTime(), c = (self.cell and self.cell.name ~= '' and self.cell.name) or nil }; state.seen[a.recordId] = e end
                            if dead then e.k = true end
                        end
                    end
                end
            end
        end)
    end)

    P.addInterface {
        npcState = function() return state end,
        npcSetFlag = function(id, f) state.flag[id] = f end,
        npcClearMet = function(id) state.met[id] = nil; state.flag[id] = nil end,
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
    local D = require('scripts.questman.npcData')
    local c = U.components
    local v2 = util.vector2
    local ROWH = 20
    local ORANGE = util.color.rgb(0.95, 0.60, 0.25)

    local function L(k, a) return l10n(k, a) end
    local function state() return I.QuestmanData.npcState() end

    -- ---- what the journal knows (existing saves): speakers of topic lines -> "heard of"
    local heard, heardFor, toldBy = {}, nil, {}
    local function scanJournal()
        local topics = U.getTopics()
        if topics == heardFor then return end
        heardFor, heard, toldBy = topics, {}, {}
        for _, t in ipairs(topics) do
            for _, e in ipairs(t.entries or {}) do
                local a = e.actor
                if a and a ~= '' then
                    local k = a:lower()
                    heard[k] = true
                    local l = toldBy[k]
                    if not l then l = {}; toldBy[k] = l end
                    if #l < 16 then l[#l + 1] = { topic = t.name, tid = t.id, text = (e.text or ''):gsub('[@#]', '') } end
                end
            end
        end
    end

    -- ---- the item list: generated data + people met that the data does not know
    local items, extraFor = {}, nil
    local nameCount = {}
    local entries = {}                                  -- Topics-tab entries per NPC id (see the bottom)
    local function entriesReset() entries = {} end
    local function allItems()
        local st = state()
        local base = D.list()
        local n = 0
        for _ in pairs(st.met) do n = n + 1 end
        local key = tostring(D.stamp()) .. ':' .. n             -- new world index or new people met: rebuild
        if extraFor == key and #items > 0 then return items end
        if extraFor and extraFor:match('^[^:]*') ~= key:match('^[^:]*') then entriesReset() end
        extraFor = key
        items = {}
        nameCount = {}
        for _, it in ipairs(base) do
            items[#items + 1] = it
            nameCount[it.lname] = (nameCount[it.lname] or 0) + 1
        end
        for id, e in pairs(st.met) do
            if not D.byId(id) then
                items[#items + 1] = { id = id, name = e.nm or id, lname = (e.nm or id):lower(), race = '', class = '', faction = '',
                                      svc = '', level = 0, places = e.c and { e.c } or {}, area = L('unknown_group'),
                                      region = L('unknown_group'), land = L('unknown_group'), known = false }
            end
        end
        return items
    end

    local function statusOf(it)
        local st = state()
        local f = st.flag[it.id]
        if st.met[it.id] or f == 'met' then return 'met' end
        if f == 'skip' then return 'skip' end
        if it.hostile and st.seen[it.id] then return 'seen' end
        if nameCount[it.lname] == 1 and heard[it.lname] then return 'heard' end
        if it.hostile then return 'hostile' end
        return 'todo'
    end

    local function curCell() local ok, n = pcall(function() return self.cell and self.cell.name end); return ok and n or nil end
    local function isHere(it)
        local cn = curCell()
        if not cn or cn == '' then return false end
        for _, p in ipairs(it.places) do if p == cn then return true end end
        return false
    end

    -- where an NPC lives is only shown once you have met or seen them (or switched the spoiler on)
    local function revealed(it)
        if state().showWhere or it.known == false then return true end
        local s = statusOf(it)
        return s == 'met' or s == 'seen' or s == 'hostile'
    end

    local function visible()
        scanJournal()
        local st = state()
        local out = {}
        for _, it in ipairs(allItems()) do
            if (st.showGeneric or not it.generic) and (st.role == 'all' or (it.roles and it.roles[st.role])) then out[#out + 1] = it end
        end
        return out
    end

    -- ---- detail (also drawn inside the Topics tab)
    local page
    local armedArea
    local function detail(it, push, W)
        if not it then
            push(c.paragraph(L(D.available() and 'select_hint' or 'no_data'), W), X.paraH(L(D.available() and 'select_hint' or 'no_data'), W))
            return
        end
        scanJournal()
        local st = state()
        local s = statusOf(it)
        push(c.subtitle(it.name), U.L.TITLE_H)
        local color = s == 'met' and X.GREEN or s == 'seen' and ORANGE or s == 'heard' and X.LIME or s == 'hostile' and X.RED or s == 'skip' and X.GRAY or c.LABEL_COLOR
        push(c.labelValue(L('status') .. ':', L('st_' .. s), color), ROWH)
        local met = st.met[it.id]
        if met and met.t then
            push(c.labelValue(L('met_when') .. ':', L('met_info', { day = X.day(met.t), cell = met.c or '?', n = met.n or 1 }), c.LABEL_COLOR), ROWH)
        end
        local seenE = st.seen[it.id]
        if seenE and it.hostile and s == 'seen' then
            push(c.labelValue(L('seen_when') .. ':', L(seenE.k and 'seen_dead' or 'seen_info', { day = X.day(seenE.t or 0), cell = seenE.c or '?' }), c.LABEL_COLOR), ROWH)
        end
        push({ props = { size = v2(0, 4) } }, 4)
        local line = {}
        if it.race ~= '' then line[#line + 1] = it.race end
        if it.class ~= '' then line[#line + 1] = it.class end
        if it.level > 0 then line[#line + 1] = L('level') .. ' ' .. it.level end
        if #line > 0 then push(c.textLine(table.concat(line, ', ')), ROWH) end
        if it.faction ~= '' then push(c.labelValue(L('faction') .. ':', it.faction, c.LABEL_COLOR), ROWH) end
        do
            local inf = it.info or {}
            local function para(label, text) local t = label .. ': ' .. text; push(c.paragraph(t, W), X.paraH(t, W)) end
            if inf.T then
                local t = {}
                for i, n in ipairs(inf.T) do t[i] = n .. (inf.TL and inf.TL[i] and (' (' .. inf.TL[i] .. ')') or '') end
                para(L(inf.TL and 'r_train' or 'r_train_est'), table.concat(t, ', '))
            end
            if inf.B then para(L('r_buys'), table.concat(inf.B, ', ')) end
            if inf.I then para(L('r_stock'), table.concat(inf.I, ', ')) end
            if inf.S then para(L('r_spells'), table.concat(inf.S, ', ')) end
            if inf.R or it.svc:find('r', 1, true) then para(L('r_service'), L('r_repair')) end
            if inf.M then para(L('r_service'), L('r_make')) end
            if inf.E then para(L('r_service'), L('r_ench')) end
            if inf.V then para(L('r_travel'), table.concat(inf.V, ', ')) end
            if it.roles and (it.roles.priest or it.roles.healer or it.roles.publican or it.roles.bard) then
                local t = {}
                for _, k in ipairs({ 'priest', 'healer', 'publican', 'bard' }) do if it.roles[k] then t[#t + 1] = L('role_' .. k) end end
                para(L('r_also'), table.concat(t, ', '))
            end
        end
        if it.essential then push(c.textLine(L('essential'), X.GRAY), ROWH) end
        if it.known ~= false then
            push(c.labelValue(L('origin') .. ':', it.mod or L('vanilla'), it.mod and X.BLUE or c.LABEL_COLOR), ROWH)
            local where = L('area') .. ': ' .. RI.line(it.land, it.region, it.area)
            push(c.paragraph(where, W), X.paraH(where, W))
            if not revealed(it) then push(c.textLine(L('where_hidden'), X.GRAY), ROWH) end
            if it.orphan then push(c.paragraph(L('orphan_hint'), W), X.paraH(L('orphan_hint'), W)) end
            if it.moved then push(c.paragraph(L('moved_hint'), W), X.paraH(L('moved_hint'), W)) end
        end
        if #it.places > 0 and revealed(it) then
            push(c.textLine(L('where') .. ':', c.LABEL_COLOR), ROWH)
            for _, p in ipairs(it.places) do push(c.paragraph('  ' .. p, W), X.paraH('  ' .. p, W)) end
        end
        -- buttons
        push({ props = { size = v2(0, 8) } }, 8)
        local function btn(text, fn) return c.button(text, fn, { width = 190, height = 18 }) end
        local gap = { props = { size = v2(8, 0) } }
        local function after() U.touchTopics(); U.rebuild() end
        local b1 = (s == 'met')
            and btn(L('btn_unmet'), function() I.QuestmanData.npcClearMet(it.id); after() end)
            or btn(L('btn_met'), function() I.QuestmanData.npcSetFlag(it.id, 'met'); after() end)
        local b2 = (s == 'skip')
            and btn(L('btn_unskip'), function() I.QuestmanData.npcSetFlag(it.id, nil); after() end)
            or btn(L('btn_skip'), function() I.QuestmanData.npcSetFlag(it.id, 'skip'); after() end)
        push({ type = ui.TYPE.Flex, props = { horizontal = true }, content = ui.content { b1, gap, b2 } }, 22)
        if it.known ~= false and it.area ~= '' then
            local armed = armedArea == (it.land or '') .. '|' .. it.area
            push({ props = { size = v2(0, 4) } }, 4)
            push(btn(L(armed and 'btn_area_sure' or 'btn_area'), function()
                if not armed then armedArea = (it.land or '') .. '|' .. it.area; U.rebuild(); return end
                armedArea = nil
                for _, o in ipairs(allItems()) do
                    if o.area == it.area and o.land == it.land and not o.generic and statusOf(o) == 'todo' then I.QuestmanData.npcSetFlag(o.id, 'met') end
                end
                after()
            end), 22)
        end
        local inTopics = U.getActivePage() == 'topics'
        push({ props = { size = v2(0, 4) } }, 4)
        push(btn(L(inTopics and 'btn_tab' or 'btn_topics'), function()
            if inTopics then page.select(it.id); U.goToPage('npcs') else U.openTopic('npc:' .. it.id) end
        end), 22)
        -- what they told you
        push({ props = { size = v2(0, 10) } }, 10)
        push(c.subtitle(L('told_you')), U.L.TITLE_H)
        local told = toldBy[it.lname]
        if not told or #told == 0 or nameCount[it.lname] ~= 1 then
            push(c.textLine(L('told_none'), X.GRAY), ROWH)
        else
            local seenLink, links = {}, {}
            for _, e in ipairs(told) do
                -- how it came about: the topic you asked about (blue, click = jump to that topic)
                push(c.textLine(L('told_asked'), X.GRAY), ROWH)
                if e.tid and U.openTopic then
                    local tid = e.tid
                    push(c.link('  ' .. e.topic, function() U.openTopic(tid) end), ROWH)
                else
                    push(c.textLine('  ' .. e.topic, X.AMBER), ROWH)
                end
                local txt = '"' .. X.trunc(e.text, 700) .. '"'
                push(c.paragraph(txt, W), X.paraH(txt, W))
                push({ props = { size = v2(0, 6) } }, 6)
                if e.tid and I.QuestmanData and I.QuestmanData.getTopicLinks then
                    local ok, lk = pcall(I.QuestmanData.getTopicLinks, e.tid)
                    if ok and type(lk) == 'table' then
                        for _, l in ipairs(lk) do
                            if l.id and not seenLink[l.id] and #links < 10 then seenLink[l.id] = true; links[#links + 1] = l end
                        end
                    end
                end
            end
            if #links > 0 then
                push(c.textLine(L('told_related'), c.LABEL_COLOR), ROWH)
                for _, l in ipairs(links) do
                    local id = l.id
                    push(c.link('  ' .. (l.name or id), function() if U.openTopic then U.openTopic(id) end end), ROWH)
                end
            end
        end
    end

    -- ---- the tab
    local function groupSort(a, b, depth) return RI.less(a, b, depth, L('unknown_group')) end
    local function pathOf(it)
        local g = state().group
        if g == 'mod' then return { it.mod or L('vanilla'), it.area ~= '' and it.area or '?' } end
        if g == 'faction' then return { it.faction ~= '' and it.faction or '-' } end
        return RI.path(it.land or '?', it.region ~= '' and it.region or '?', it.area ~= '' and it.area or '?')
    end
    local GROUPS = { 'tree', 'mod', 'faction' }

    page = B.create {
        name = 'npc', U = U, l10n = L,
        items = visible,
        searchText = function(it)
            if not revealed(it) then return table.concat({ it.name, it.race, it.class, it.faction, it.area }, ' ') end
            return table.concat({ it.name, it.race, it.class, it.faction, it.area, table.concat(it.places, ' ') }, ' ')
        end,
        path = pathOf,
        groupSort = groupSort,
        headerIcon = function(title) return RI.icon(title) end,
        isDone = function(it) local s = statusOf(it); return s == 'met' or s == 'seen' end,
        filters = {
            { key = 'all', label = 'filter_all', pred = function() return true end },
            { key = 'todo', label = 'filter_todo', pred = function(it) local s = statusOf(it); return s == 'todo' or s == 'heard' end },
            { key = 'met', label = 'filter_met', pred = function(it) return statusOf(it) == 'met' end },
            { key = 'skip', label = 'filter_skip', pred = function(it) local s = statusOf(it); return s == 'hostile' or s == 'skip' or s == 'seen' end },
            { key = 'here', label = 'filter_here', pred = isHere },
        },
        toggles = {
            { label = function() return L('group_' .. state().group) end,
              onClick = function()
                  local st = state()
                  for i, g in ipairs(GROUPS) do if g == st.group then st.group = GROUPS[i % #GROUPS + 1]; break end end
              end },
            { label = function() return L('role_' .. (state().role or 'all')) end,
              onClick = function()
                  local st = state()
                  local order = { 'all', 'trainer', 'merchant', 'repair', 'spells', 'enchant', 'travel', 'priest', 'healer', 'publican', 'bard' }
                  for i, k in ipairs(order) do if k == st.role then st.role = order[i % #order + 1]; break end end
                  st.role = st.role or 'all'
                  U.touchTopics()
              end },
            { label = function() return L(state().showWhere and 'where_shown' or 'where_off') end,
              onClick = function() local st = state(); st.showWhere = not st.showWhere end },
            { label = function() return L(state().showGeneric and 'guards_shown' or 'guards_hidden') end,
              onClick = function() local st = state(); st.showGeneric = not st.showGeneric end },
            { label = function() return L(state().topicsAll and 'topics_met' or 'topics_off') end,
              onClick = function() local st = state(); st.topicsAll = not st.topicsAll; U.touchTopics() end },
        },
        row = function(it)
            local s = statusOf(it)
            local mark = s == 'met' and '[x] ' or s == 'seen' and '[o] ' or s == 'heard' and '[~] ' or s == 'hostile' and '[!] ' or s == 'skip' and '[-] ' or '[ ] '
            local col = s == 'met' and X.GREEN or s == 'seen' and ORANGE or s == 'heard' and X.LIME or s == 'hostile' and X.RED or s == 'skip' and X.GRAY or nil
            local tag = (it.mod and '[M] ' or '') .. (revealed(it) and it.places[1] or '')
            return mark .. it.name, col, tag
        end,
        rowIcons = function(it)
            local out = {}
            local s = statusOf(it)
            if s == 'seen' then out[#out + 1] = 'Icons/QuestmanRegions/role_seen.png' elseif s == 'hostile' then out[#out + 1] = 'Icons/QuestmanRegions/role_hostile.png' end
            if it.roles then for _, k in ipairs(it.roles) do if #out < 4 and k ~= 'guard' then out[#out + 1] = 'Icons/QuestmanRegions/role_' .. k .. '.png' end end end
            return out
        end,
        detail = detail,
        summary = function()
            local met, total, hostile, skip = 0, 0, 0, 0
            for _, it in ipairs(visible()) do
                local s = statusOf(it)
                if s == 'hostile' then hostile = hostile + 1
                elseif s == 'skip' then skip = skip + 1
                else total = total + 1; if s == 'met' or s == 'seen' then met = met + 1 end end
            end
            return L('summary', { met = met, total = total, hostile = hostile, skip = skip })
        end,
    }

    U.addPage { key = 'npcs', label = function() return L('tab') end, build = page.buildPage, scrollBy = page.scrollBy, isTyping = page.isTyping }

    -- ---- names in blue at the bottom of the Topics tab
    U.addTopicSource {
        list = function()
            local st = state()
            local out = {}
            if not st.topicsAll then return out end
            scanJournal()
            for _, it in ipairs(visible()) do
                local s = statusOf(it)
                if s == 'met' or s == 'seen' then
                    local e = entries[it.id]
                    if not e then
                        e = { id = 'npc:' .. it.id, name = it.name, color = X.BLUE, search = it.name .. ' ' .. table.concat(it.places, ' '),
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
