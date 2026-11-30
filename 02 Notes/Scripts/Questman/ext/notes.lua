-- Questman add-on "Notes": the Notes tab (your own notes, categories, clickable mentions, pins on the HUD).
-- DATA side (M.provider): the notes live in the SAVE GAME (onSave / onLoad), exactly like TodoNotes does it.
-- UI side (M.ui): the tab itself; it edits the live state table handed out by I.QuestmanData.notesState().
local M = {}

function M.provider(P)
    local Store = require('scripts.questman.notesStore')
    local state = Store.new()
    local seeded = false
    local hud

    -- Old versions kept the notes in a persistent storage section shared by all saves. Seed a save that has no
    -- notes of its own from it ONCE, so nothing you wrote before is lost.
    local function seedFromLegacy()
        if seeded then return end
        seeded = true
        if #state.notes > 0 then return end
        pcall(function()
            local storage = require('openmw.storage')
            local sec = storage.playerSection('Questman/Notes')
            local raw = sec:get('notes')
            if type(raw) == 'table' then Store.importLegacy(state, raw) end
        end)
    end

    local ok, h = pcall(function()
        return require('scripts.questman.notesHud').create { state = function() return state end }
    end)
    hud = ok and h or { refresh = function() end, update = function() end, onMode = function() end, reload = function() end }

    P.onLoad(function(d)
        d = d or {}
        Store.fill(state, d.notesData)
        seeded = d.notesData ~= nil
        seedFromLegacy()
        pcall(hud.reload)
    end)
    P.onSave(function()
        seedFromLegacy()
        return { notesData = Store.serialize(state) }
    end)
    P.addInterface {
        notesState = function() seedFromLegacy(); return state end,
        notesChanged = function() pcall(hud.refresh) end,
        notesReloadHud = function() pcall(hud.reload) end,
    }
    P.onUpdate(function(dt) pcall(hud.update, dt) end)
    -- who you talk to: remembered (name + the place you stood in) so the Notes editor can offer them
    local function whereAmI()
        local self = require('openmw.self')
        local cell = self.cell
        if not cell then return '' end
        local w = cell.name or ''
        if w == '' then
            local reg = cell.region
            if type(reg) == 'string' and reg ~= '' then
                reg = reg:gsub('%s+region$', ''):gsub('(%a)([%w\']*)', function(f, r) return f:upper() .. r end)
                w = reg
            end
            if cell.gridX then w = (w ~= '' and (w .. ' ') or '') .. '(' .. cell.gridX .. ',' .. cell.gridY .. ')' end
        end
        return w
    end
    P.onEvent('UiModeChanged', function(data)
        pcall(hud.onMode, data and data.newMode)
        pcall(function()
            if not data or data.newMode ~= 'Dialogue' or not data.arg or data.oldMode ~= nil then return end
            local types = require('openmw.types')
            local actor = data.arg
            if not types.NPC.objectIsInstance(actor) then return end
            local rec = types.NPC.record(actor)
            Store.contact(state, actor.recordId, rec and rec.name or actor.recordId, whereAmI())
        end)
    end)
end

function M.ui(U)
    local I = require('openmw.interfaces')
    local notesPage = require('scripts.questman.notesPage')
    notesPage.init {
        getMenu = U.getMenu, nodeByPath = U.nodeByPath, panesPath = U.panesPath, L = U.L, components = U.components,
        sizes = U.sizes, scrollPane = U.scrollPane, applyScrollPane = U.applyScrollPane, searchBox = U.searchBox,
        rebuild = U.rebuild, openTopic = U.openTopic, openQuest = U.openQuest,
        getTopics = U.getTopics, getQuests = U.getQuests,
        state = function() return I.QuestmanData.notesState() end,
        changed = function() if I.QuestmanData.notesChanged then I.QuestmanData.notesChanged() end end,
    }
    U.addPage {
        key = 'notes',
        label = function() return notesPage.label('tab') end,
        build = notesPage.buildPage,
        scrollBy = notesPage.scrollBy,
        isTyping = notesPage.isTyping,
    }
end

return M
