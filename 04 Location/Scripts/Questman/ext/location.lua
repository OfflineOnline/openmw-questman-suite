-- Questman add-on "Location": every quest gets a best-guess place (from its newest journal entries); filter and sort
-- by it, and tag quests with an unknown place yourself (type it into the "Location" field of the quest detail pane).
-- Your tags are saved in the save game under the key `userLoc`.
local core = require('openmw.core')
local questList = require('scripts.questman.questList')
local places = require('scripts.questman.questLocation')

local l10n = core.l10n('QuestmanLocation')
local NONE = '?'   -- filter key for "no known location"

local M = {}

local function registerListSide()
    questList.registerAxis('location', function(q) return q.location or NONE end)
end

function M.provider(P)
    registerListSide()
    local userLoc, locCache = {}, {}     -- questId -> typed place ; questId -> { stage, loc }

    local W = require('scripts.questman.worldData')
    local function guess(q)
        local c = locCache[q.id]
        local idx = W.stamp()                       -- a new world index knows more places: guess again
        if c and c.stage == q.stage and c.idx == idx then return c.loc end
        local texts = {}
        local entries = P.rawQuestEntries(q.id)
        for i = #entries, math.max(1, #entries - 5), -1 do texts[#texts + 1] = entries[i].text or '' end
        local loc = places.locate(texts, 6)
        locCache[q.id] = { stage = q.stage, loc = loc, idx = idx }
        return loc
    end

    P.onStamp(function(q)
        q.locationManual = userLoc[q.id] ~= nil
        q.location = userLoc[q.id] or guess(q)
    end)
    P.onSave(function() return { userLoc = userLoc } end)
    P.onLoad(function(data) userLoc = data.userLoc or {}; locCache = {} end)
    P.onFilterOptions(function(c, opts)
        local counts = c.location or {}
        local keys = {}
        for k in pairs(counts) do if k ~= NONE then keys[#keys + 1] = k end end
        table.sort(keys, function(a, b)
            if counts[a] ~= counts[b] then return counts[a] > counts[b] end
            return a < b
        end)
        for _, k in ipairs(keys) do opts[#opts + 1] = { axis = 'location', key = k, label = k, count = counts[k] } end
        if counts[NONE] then   -- quests with no known place: filter them, then tag them in the detail pane
            opts[#opts + 1] = { axis = 'location', key = NONE, label = l10n('group_no_location'), count = counts[NONE] }
        end
    end)
    P.addInterface {
        setLocation = function(id, text)
            if not id then return end
            userLoc[id] = places.canonical(text)
            P.dbg('setLocation', id, '->', tostring(userLoc[id]))
        end,
    }
end

function M.ui(U)
    registerListSide()
    local ui = require('openmw.ui')
    local util = require('openmw.util')
    local I = require('openmw.interfaces')
    local async = require('openmw.async')
    local v2 = util.vector2
    local typing = false

    U.setAxisLabel('location', function() return l10n('filter_axis_location') end)
    U.addTypingCheck(function() return typing end)
    U.addSortMode {
        key = 'location',
        label = function() return l10n('sort_location') end,
        group = function(order)
            return questList.groupBy(order, function(q)
                if q.location then return 'loc:' .. q.location, q.location, 1 end
                return '@noloc', l10n('group_no_location'), 2
            end)
        end,
    }
    -- the "Location" line of the detail pane: an edit field showing the guess (or your own tag)
    U.addDetailRows(function(quest, push, s)
        local components = U.components
        typing = false   -- the field is rebuilt here, so it starts unfocused
        local fieldW = math.min(240, s.detailVpW - 140)
        local input
        input = {
            template = I.MWUI.templates.textEditLine,
            props = { text = quest.location or '', textColor = components.WHITE,
                      relativeSize = v2(1, 0), size = v2(-12, 0), position = v2(6, 0),
                      relativePosition = v2(0, 0.5), anchor = v2(0, 0.5) },
            events = {
                textChanged = async:callback(function(t)
                    input.props.text = t
                    I.QuestmanData.setLocation(quest.id, t)   -- saved at once; the list refreshes on focus loss
                end),
                focusGain = async:callback(function() typing = true end),
                focusLoss = async:callback(function()
                    typing = false
                    U.refreshList(); U.refreshDetail()
                end),
            },
        }
        local label = quest.locationManual and l10n('location_label') or l10n('location_label_auto')
        local labelNode = { type = ui.TYPE.Text, template = I.MWUI.templates.textNormal,
                            props = { text = label .. ':', textColor = components.LABEL_COLOR } }
        components.attachTooltip(labelNode, l10n('location_tip'))
        push({ type = ui.TYPE.Flex,
               props = { horizontal = true, size = v2(s.detailVpW - 2, 26), autoSize = false, arrange = ui.ALIGNMENT.Center },
               content = ui.content {
                   labelNode, { props = { size = v2(8, 0) } },
                   { type = ui.TYPE.Widget, props = { size = v2(fieldW, 24) }, content = components.framed { input } },
               } }, 26)
    end)
end
return M
