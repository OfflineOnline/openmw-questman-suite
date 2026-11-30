-- questman Notes: the pinned list on the HUD (data side). Shows your pinned notes and, optionally, the latest
-- journal entry of every quest you pinned in Questman (ctrl+click). Drawn on the 'HUD' layer, so it sits under
-- all windows and hides with the game's own HUD toggle (F11).
local ui = require('openmw.ui')
local util = require('openmw.util')
local I = require('openmw.interfaces')
local Store = require('scripts.questman.notesStore')

local v2 = util.vector2
local GOLD = util.color.rgb(0.98, 0.78, 0.30)
local TEXT = util.color.rgb(0.87, 0.83, 0.70)
local BLACK = util.color.rgb(0, 0, 0)
local MAX_LINES = 8     -- one pinned item never gets taller than this

local ANCHOR = {   -- relativePosition, anchor, offset
    tr = { v2(1, 0), v2(1, 0), v2(-10, 120) },
    r  = { v2(1, 0.5), v2(1, 0.5), v2(-10, 0) },
    br = { v2(1, 1), v2(1, 1), v2(-10, -150) },
    bl = { v2(0, 1), v2(0, 1), v2(10, -150) },
    tl = { v2(0, 0), v2(0, 0), v2(10, 120) },
}

local M = {}

-- Wrapped line count estimate (fonts can't be measured from Lua): chars per line from the text size.
local function lineCount(text, width, size)
    local per = math.max(8, math.floor(width / (size * 0.5)))
    local n = 0
    for line in (text .. '\n'):gmatch('(.-)\n') do n = n + math.max(1, math.ceil(#line / per)) end
    return n, per
end

function M.create(env)   -- env.state() -> notes state
    local self = {}
    local el
    local questItems = {}
    local acc, lastHud = 0, nil

    local function hudVisible()
        local f = I.UI and I.UI.isHudVisible
        if type(f) ~= 'function' then return true end
        local ok, shown = pcall(f)
        return not ok or shown ~= false
    end

    local function refreshQuests()
        local out = {}
        local st = env.state()
        if st.hud.quests and next(st.qhud or {}) then
            pcall(function()
                local Q = I.QuestmanData
                if not Q or not Q.getQuests then return end
                if Q.invalidate then Q.invalidate() end
                for _, q in ipairs(Q.getQuests()) do
                    if st.qhud[q.id] and not q.completed then
                        local e = q.entries and q.entries[#q.entries]
                        out[#out + 1] = { title = q.name or '?', text = e and e.text or '' }
                    end
                end
            end)
        end
        questItems = out
    end

    local function items()
        local st = env.state()
        local out = {}
        for _, n in ipairs(Store.hudNotes(st)) do
            out[#out + 1] = { title = (n.title ~= '' and n.title or nil), text = n.text, where = n.where, done = n.done }
        end
        for _, q in ipairs(questItems) do out[#out + 1] = q end
        return out
    end

    local function destroy()
        if el then pcall(function() el:destroy() end); el = nil end
    end

    function self.refresh()
        destroy()
        local st = env.state()
        local h = st.hud
        if not h.on then return end
        local list = items()
        if #list == 0 then return end
        local W, size = h.width, h.size
        local lh = math.floor(size * 1.3)
        local children, y = {}, 6
        for _, it in ipairs(list) do
            local head = it.title
            if it.where and it.where ~= '' then head = (head and (head .. ' - ') or '') .. it.where:gsub('%s*\n.*$', '') end
            if head then
                children[#children + 1] = { type = ui.TYPE.Text, props = {
                    text = head, textSize = size, textColor = it.done and TEXT or GOLD,
                    position = v2(6, y), size = v2(W, lh), autoSize = false } }
                y = y + lh
            end
            local body = it.text or ''
            local lines, per = lineCount(body, W, size)
            if lines > MAX_LINES then
                lines = MAX_LINES
                body = body:sub(1, per * MAX_LINES - 3) .. '...'
            end
            if body ~= '' then
                children[#children + 1] = { type = ui.TYPE.Text, props = {
                    text = body, textSize = size, textColor = TEXT, multiline = true, wordWrap = true,
                    position = v2(6, y), size = v2(W, lines * lh), autoSize = false } }
                y = y + lines * lh
            end
            y = y + 6
        end
        if h.bg then
            table.insert(children, 1, { type = ui.TYPE.Image, props = {
                resource = ui.texture { path = 'white' }, color = BLACK, alpha = 0.55, relativeSize = v2(1, 1) } })
        end
        local a = ANCHOR[h.pos] or ANCHOR.tr
        lastHud = hudVisible()
        el = ui.create {
            layer = 'HUD', type = ui.TYPE.Widget,
            props = { size = v2(W + 12, y + 2), relativePosition = a[1], anchor = a[2], position = a[3], visible = lastHud },
            content = ui.content(children),
        }
    end

    -- per frame: follow the game's HUD toggle (F11) cheaply
    function self.update(dt)
        acc = acc + (dt or 0)
        if acc < 0.5 then return end
        acc = 0
        if el and hudVisible() ~= lastHud then self.refresh() end
    end

    -- a menu closed / dialogue ended: the journal may have moved on
    function self.onMode(newMode)
        if newMode == nil then
            refreshQuests()
            self.refresh()
        end
    end

    function self.reload()
        refreshQuests()
        self.refresh()
    end

    return self
end

return M
