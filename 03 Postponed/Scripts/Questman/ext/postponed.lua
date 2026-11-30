-- Questman add-on "Postponed": a third quest state next to pinned / hidden. Postponed quests sink to the bottom of
-- the active quests (just above the completed ones), carry a pause marker, and can be listed with Filter -> Status.
-- Toggle: the pause button in the quest detail pane, or Shift+click on a quest in the list.
-- Saved in the save game under the key `postponed` (same key as the old all-in-one Extras mod: nothing is lost).
local core = require('openmw.core')
local questList = require('scripts.questman.questList')

local l10n = core.l10n('QuestmanPostponed')
local ICON = 'Icons/questman/ui_postponed.dds'

local M = {}

local function registerListSide()   -- the same pure list rules are needed in both scripts (provider + window)
    questList.registerAxis('status', function(q) return q.postponed and 'postponed' or nil end)
    questList.addSortHook(function(a, b)
        if a.completed then return nil end
        if (a.postponed == true) ~= (b.postponed == true) then return b.postponed == true end
        return nil
    end)
end

function M.provider(P)
    registerListSide()
    local postponed = {}                                -- questId -> true
    P.onStamp(function(q) q.postponed = postponed[q.id] == true end)
    P.onSave(function() return { postponed = postponed } end)
    P.onLoad(function(data) postponed = data.postponed or {} end)
    P.onFilterOptions(function(c, opts)
        if c.status and c.status.postponed then
            opts[#opts + 1] = { axis = 'status', key = 'postponed', label = l10n('status_postponed'), count = c.status.postponed }
        end
    end)
    P.addInterface {
        isPostponed = function(id) return id ~= nil and postponed[id] == true end,
        togglePostpone = function(id)
            if not id then return end
            if postponed[id] then postponed[id] = nil else postponed[id] = true end
            P.dbg('togglePostpone', id, '->', tostring(postponed[id] == true))
        end,
    }
end

function M.ui(U)
    registerListSide()
    local I = require('openmw.interfaces')
    local input = require('openmw.input')
    U.setAxisLabel('status', function() return l10n('filter_axis_status') end)
    U.addRowMarker(function(q) return q.postponed and ICON or nil end)
    U.addRowClick(function(q)
        if input.isShiftPressed() then
            I.QuestmanData.togglePostpone(q.id)
            return true
        end
        return false
    end)
    U.addTitleButton(function(quest)
        return U.iconToggle(ICON, quest.postponed,
            function() I.QuestmanData.togglePostpone(quest.id); U.refreshList(); U.refreshDetail() end,
            function() return quest.postponed and l10n('unpostpone_quest') or l10n('postpone_quest') end)
    end)
end
return M
