-- Part of the Questman Library (Questman Suite). Based on BookWorm for OpenMW by zerac
-- (https://www.nexusmods.com/morrowind/mods/58212). Licensed under the GNU GPL v3 -- see docs/LICENSE (GPLv3).txt.
-- Questman Library (PLAYER): the reading tracker -- everything BookWorm did, for the Library tab.
--   * A book or letter counts as read the moment its window opens (from the world, your pack, a shelf ...).
--   * Notices: looking at an unread book in the world, opening a container / corpse / merchant that has one, and your
--     own pack when you open the inventory -- with a message and a sound (skill books get their own).
--   * The unread list key (P): the unread titles in the container / merchant (incl. their shop chests) / your pack.
--   * K / L open the Library tab (books / letters); Shift+K / Shift+L write your reading list to openmw.log.
--   * Reading a book you do not carry: a temporary copy is made (libraryGlobal.lua) and removed when you close it.
--   * Your BookWorm progress is taken over on the first load while BookWorm + the "BookWorm - Questman Bridge" are
--     still installed (earliest date wins). While BookWorm is installed, it keeps its keys and messages and this
--     tracker only records; remove BookWorm afterwards and the tracker takes over.
-- Saved here (own script data): booksRead / notesRead = { [lower-case record id] = simulation time first read }.
local core = require('openmw.core')
local types = require('openmw.types')
local self = require('openmw.self')
local ui = require('openmw.ui')
local util = require('openmw.util')
local I = require('openmw.interfaces')
local input = require('openmw.input')
local ambient = require('openmw.ambient')
local storage = require('openmw.storage')
local camera = require('openmw.camera')
local nearby = require('openmw.nearby')
local async = require('openmw.async')
local R = require('scripts.questman.libraryRules')

local l10n = core.l10n('QuestmanLibrary')
local keySet = storage.playerSection('Settings/QuestmanLibrary/Keys')
local noteSet = storage.playerSection('Settings/QuestmanLibrary/Notify')

local booksRead, notesRead = {}, {}
local importPending = true      -- look for BookWorm's progress once after a load / new game
local imported = nil            -- { books, letters } of the last take-over (for the Library's info line)
local remote = nil              -- { id, target } while a temporary copy is open
local lastLooked = nil          -- the book under the crosshair (a book window opened without an object uses it)
local scan = { timer = 0, busy = false, lastId = nil }
local invMsg = nil              -- the last "new book in your pack" message (not repeated)
local lastMark = { id = nil, at = -1 }
local currentTarget = nil       -- the container / corpse / merchant open right now

local function L(k, a) return l10n(k, a) end
local function opt(section, key, default)
    local ok, v = pcall(section.get, section, key)
    if not ok or v == nil then return default end
    return v
end

-- ---- records ----------------------------------------------------------------------------------------------------
local function record(id)
    if type(id) ~= 'string' then return nil end
    local ok, rec = pcall(types.Book.record, id)
    return ok and rec or nil
end
local function trackable(id)
    if type(id) ~= 'string' then return false end
    local lid = id:lower()
    return R.trackable(record(lid), lid)
end
local function isNote(id) local rec = record(id); return rec ~= nil and rec.isScroll == true end
local function nameOf(id)
    local rec = record(id)
    local n = rec and rec.name
    return (type(n) == 'string' and n ~= '') and n or id
end
local function isReadId(id) return booksRead[id] ~= nil or notesRead[id] ~= nil end
-- the skill name for messages, or nil (also nil when "recognize skill books" is off)
local function skillFor(id)
    if not opt(noteSet, 'skillBooks', true) then return nil end
    local sk, name = R.skill(record(id))
    return sk and name or nil
end
-- "Long Blade tome" or "rare tome" for a skill book
local function skillLabel(skillName)
    if opt(noteSet, 'skillNames', true) then return L('lbl_skill_tome', { skill = skillName }) end
    return L('lbl_rare_tome')
end

-- ---- BookWorm: take over its progress, keep out of its way while it is installed -------------------------------
local function bookworm()
    local ok, bw = pcall(function() return I.BookWorm end)
    return ok and bw or nil
end
local function quiet() return bookworm() ~= nil end      -- BookWorm still installed: it shows its own messages / keys

local function importBookWorm()
    if not importPending then return end
    importPending = false
    local bw = bookworm()
    if not bw or type(bw.getBooksRead) ~= 'function' or type(bw.getNotesRead) ~= 'function' then return end
    local nb, nl = 0, 0
    for _, getter in ipairs({ bw.getBooksRead, bw.getNotesRead }) do
        local ok, list = pcall(getter)
        if ok and type(list) == 'table' then
            for rid, t in pairs(list) do
                local id = type(rid) == 'string' and rid:lower() or nil
                local ts = tonumber(t)
                if id and ts and trackable(id) then
                    local target = isNote(id) and notesRead or booksRead
                    local mine = target[id]
                    if mine == nil then
                        target[id] = ts
                        if target == notesRead then nl = nl + 1 else nb = nb + 1 end
                    elseif ts < mine then
                        target[id] = ts                     -- BookWorm saw it first: keep the earlier date
                    end
                end
            end
        end
    end
    if nb + nl > 0 then
        imported = { books = nb, letters = nl }
        ui.showMessage(L('msg_imported', { books = nb, letters = nl }))
    end
end

-- ---- marking ------------------------------------------------------------------------------------------------------
local function sound(isSkill)
    if not opt(noteSet, 'sounds', true) then return end
    if isSkill and opt(noteSet, 'skillSound', true) then ambient.playSound('skillraise') else ambient.playSound('Book Open') end
end

-- A book window opened: obj is the book (in the world, your pack, or the temporary copy)
local function markObject(obj)
    if type(obj) ~= 'table' and type(obj) ~= 'userdata' then return end
    local okT, id = pcall(function()                              -- (the book looked at may be gone by now)
        if obj.type ~= types.Book then return nil end
        return obj.recordId:lower()
    end)
    if not okT or not id or not trackable(id) then return end
    local target = isNote(id) and notesRead or booksRead
    local now = core.getRealTime()
    local repeatMsg = lastMark.id == id and now - lastMark.at < 0.5      -- one opening, reported twice
    lastMark.id, lastMark.at = id, now
    local show = opt(noteSet, 'onRead', true) and not quiet() and not repeatMsg
    if target[id] then
        if show and not (remote and remote.id == id) then ui.showMessage(L('msg_already', { name = nameOf(id) })) end
        return
    end
    target[id] = core.getSimulationTime()
    if show then
        local sk = (target == booksRead) and skillFor(id) or nil
        if sk then ui.showMessage(L('msg_marked_skill', { name = nameOf(id), label = skillLabel(sk) }))
        else ui.showMessage(L('msg_marked', { name = nameOf(id) })) end
    end
end

local function markId(id)
    if type(id) ~= 'string' then return false end
    local lid = id:lower()
    if not trackable(lid) then return false end
    local target = isNote(lid) and notesRead or booksRead
    if not target[lid] then target[lid] = core.getSimulationTime() end
    local bw = bookworm()                                         -- keep BookWorm's own list in step while it is there
    if bw and type(bw.markRead) == 'function' then pcall(bw.markRead, lid) end
    return true
end
local function unmarkId(id)
    if type(id) ~= 'string' then return false end
    local lid = id:lower()
    booksRead[lid] = nil
    notesRead[lid] = nil
    local bw = bookworm()
    if bw and type(bw.unmarkRead) == 'function' then pcall(bw.unmarkRead, lid) end
    return true
end

-- ---- "new book" notices ---------------------------------------------------------------------------------------------
-- the first (container) or last (your pack) unread book of an inventory -> message text, is it a skill book
local function unreadIn(inv, source, last)
    local msg, isSkill
    local ok, items = pcall(function() return inv:getAll(types.Book) end)   -- an ObjectList (userdata), not a table
    if not ok or items == nil then return nil end
    for _, item in ipairs(items) do
        local id = item.recordId:lower()
        if trackable(id) and not isReadId(id) then
            local name = nameOf(id)
            if isNote(id) then
                msg, isSkill = L('msg_new_letter_in', { source = source, name = name }), false
            else
                local sk = skillFor(id)
                if sk then msg, isSkill = L('msg_new_skill_in', { label = skillLabel(sk), source = source, name = name }), true
                else msg, isSkill = L('msg_new_book_in', { source = source, name = name }), false end
            end
            if not last then return msg, isSkill end
        end
    end
    return msg, isSkill
end

local function notify(msg, isSkill)
    if opt(noteSet, 'discover', true) then ui.showMessage(msg) end
    sound(isSkill)
end

local function ownerId(obj)
    local ok, id = pcall(function() return obj.owner and obj.owner.recordId end)
    return ok and type(id) == 'string' and id:lower() or nil
end
local function actorOrContainerInv(obj)
    local ok, inv = pcall(function()
        if types.Actor.objectIsInstance(obj) then return types.Actor.inventory(obj) end
        return types.Container.inventory(obj)
    end)
    return ok and inv or nil
end
local function isLocked(obj)
    local ok, locked = pcall(function() return types.Lockable.objectIsInstance(obj) and types.Lockable.isLocked(obj) end)
    return ok and locked == true
end
local function objName(obj)
    local ok, n = pcall(function() return obj.type.record(obj).name end)
    return (ok and type(n) == 'string' and n ~= '') and n or L('lbl_container')
end

-- the merchant's shop: chests they own nearby, and loose books of theirs
local function eachShopInventory(merchant, fn)
    local mid = merchant.recordId:lower()
    for _, c in ipairs(nearby.containers) do
        if ownerId(c) == mid then
            local okC, cap = pcall(types.Container.capacity, c)
            if okC and cap and cap > 0 then
                local inv = actorOrContainerInv(c)
                if inv and fn(inv, L('lbl_shop_stock', { name = objName(c) })) then return end
            end
        end
    end
    for _, it in ipairs(nearby.items) do
        if it.type == types.Book and ownerId(it) == mid then
            if fn({ getAll = function() return { it } end }, L('lbl_for_sale')) then return end
        end
    end
end

local function scanTarget(mode, obj)
    if quiet() or not obj or isLocked(obj) then return end
    local corpse = types.Actor.objectIsInstance(obj)
    local source = mode == 'Barter' and L('lbl_for_sale') or (corpse and L('lbl_to_loot') or L('lbl_in_container', { name = objName(obj):lower() }))
    local inv = actorOrContainerInv(obj)
    if inv then
        local msg, sk = unreadIn(inv, source, false)
        if msg then notify(msg, sk); return end
    end
    if mode == 'Barter' and types.NPC.objectIsInstance(obj) then
        eachShopInventory(obj, function(shopInv, label)
            local msg, sk = unreadIn(shopInv, label, false)
            if msg then notify(msg, sk); return true end
        end)
    end
end

local function questmanOpen()
    local ok, open = pcall(function() local w = I.QuestmanWindow; return w ~= nil and w.isOpen ~= nil and w.isOpen() end)
    return ok and open == true
end

local function scanPack()
    if quiet() or questmanOpen() then return end
    local msg, sk = unreadIn(types.Actor.inventory(self), L('lbl_in_pack'), true)
    if not msg then return end
    if opt(noteSet, 'throttle', true) then
        if msg == invMsg then return end
        invMsg = msg
    end
    notify(msg, sk)
end

-- looking at a book lying in the world (a ray from the camera, four times a second)
local function worldScan(dt)
    if quiet() then return end
    if scan.busy then                                            -- an answer that never came (cell change ...): try again
        if core.getRealTime() - (scan.since or 0) < 2 then return end
        scan.busy = false
    end
    local okM, mode = pcall(I.UI.getMode)
    if not okM or mode ~= nil then return end
    local cm = camera.getMode()
    if cm == camera.MODE.Vanity or cm == camera.MODE.Static then return end
    if input.isIdle() and cm ~= camera.MODE.Preview then return end
    scan.timer = scan.timer + dt
    if scan.timer < 0.25 then return end
    scan.timer = 0
    local from = camera.getPosition()
    local dir = camera.viewportToWorldVector(util.vector2(0.5, 0.5))
    local reach = 250 + (camera.getThirdPersonDistance() or 0)
    scan.busy, scan.since = true, core.getRealTime()
    local ok = pcall(nearby.asyncCastRenderingRay, async:callback(function(res)
        scan.busy = false
        local obj = res and res.hit and res.hitObject or nil
        if obj and obj.type ~= types.Book then obj = nil end
        lastLooked = obj
        if not obj then scan.lastId = nil; return end
        if obj.id == scan.lastId then return end
        scan.lastId = obj.id
        local id = obj.recordId:lower()
        if not trackable(id) or isReadId(id) then return end
        local name = nameOf(id)
        local msg, sk
        if isNote(id) then msg = L('msg_new_letter', { name = name })
        else
            sk = skillFor(id)
            msg = sk and L('msg_new_skill', { label = skillLabel(sk), name = name }) or L('msg_new_book', { name = name })
        end
        notify(msg, sk ~= nil)
    end), from, from + dir * reach, { ignore = self })
    if not ok then scan.busy = false end
end

-- ---- the unread list (P) --------------------------------------------------------------------------------------------
local function unreadList()
    local mode = I.UI.getMode()
    if mode ~= 'Container' and mode ~= 'Barter' and mode ~= 'Interface' then return end
    if mode == 'Interface' and questmanOpen() then return end
    local obj = (mode == 'Interface') and self or currentTarget
    if not obj then return end
    local names, seen = {}, {}
    local function collect(inv)
        local ok, items = pcall(function() return inv:getAll(types.Book) end)
        if not ok or items == nil then return end
        for _, item in ipairs(items) do
            local id = item.recordId:lower()
            if trackable(id) and not isReadId(id) then
                local n = nameOf(id)
                if not seen[n] then
                    seen[n] = true
                    local sk = (not isNote(id)) and skillFor(id) or nil
                    names[#names + 1] = sk and L('list_line_skill', { name = n, skill = sk }) or L('list_line', { name = n })
                end
            end
        end
    end
    local inv = actorOrContainerInv(obj)
    if inv then collect(inv) end
    if mode == 'Barter' and types.NPC.objectIsInstance(obj) then eachShopInventory(obj, function(i) collect(i) end) end
    if #names == 0 then ui.showMessage(L('list_none')); return end
    local max = math.max(1, math.floor(tonumber(opt(keySet, 'unreadMax', 10)) or 10))
    local lines = {}
    for i = 1, math.min(#names, max) do lines[i] = names[i] end
    if #names > max then lines[#lines + 1] = L('list_more', { n = #names - max }) end
    ui.showMessage(table.concat(lines, '\n'))
end

-- ---- export (Shift+K / Shift+L) --------------------------------------------------------------------------------------
local function export(letters)
    local list = letters and notesRead or booksRead
    local order = {}
    for id, t in pairs(list) do order[#order + 1] = { id = id, t = tonumber(t) or 0 } end
    table.sort(order, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.id < b.id end)
    local who = 'player'
    pcall(function() who = types.Player.record(self).name end)
    print(('--- Questman Library: %s of %s (%d) ---'):format(letters and 'letters' or 'books', tostring(who), #order))
    for i, e in ipairs(order) do
        local kind = 'Lore'
        if letters then kind = 'Letter' else
            local sk = R.skill(record(e.id))
            if sk then kind = (sk:gsub('^%l', string.upper)) end
        end
        print(('%4d [%0.1f] [%s] %s (%s)'):format(i, e.t, kind, nameOf(e.id), e.id))
    end
    ui.showMessage(L('msg_exported', { what = L(letters and 'lbl_letters' or 'lbl_books'), n = #order }))
end

-- ---- reading a book you do not carry ----------------------------------------------------------------------------------
local function readRemote(id)
    if type(id) ~= 'string' then return false end
    local lid = id:lower()
    if not record(lid) then return false end
    core.sendGlobalEvent('QuestmanLibrary_Conjure', { recordId = lid, player = self, mode = isNote(lid) and 'Scroll' or 'Book' })
    return true
end
local function cleanupRemote()
    if not remote then return end
    core.sendGlobalEvent('QuestmanLibrary_Unconjure', { recordId = remote.id, player = self, target = remote.target })
    remote = nil
end

-- ---- keys -----------------------------------------------------------------------------------------------------------
local function keyOf(section, key, default)
    local v = opt(section, key, default)
    return type(v) == 'string' and v:lower() or default
end

return {
    interfaceName = 'QuestmanBooks',
    interface = {
        version = 1,
        -- the live tables { [lower-case record id] = simulation time first read }; treat them as read-only
        getBooksRead = function() importBookWorm(); return booksRead end,
        getNotesRead = function() importBookWorm(); return notesRead end,
        isTrackable = function(id) return trackable(id) end,
        isRead = function(id) return type(id) == 'string' and isReadId(id:lower()) end,
        markRead = markId,
        unmarkRead = unmarkId,
        read = readRemote,                 -- open a book / letter you do not carry (true = asked for)
        bookwormInstalled = function() return bookworm() ~= nil end,
        bookwormBridged = function() local bw = bookworm(); return bw ~= nil and type(bw.getBooksRead) == 'function' end,
        lastImport = function() return imported end,
    },
    engineHandlers = {
        onInit = function()
            booksRead, notesRead = {}, {}
            importPending = true
        end,
        onSave = function() return { version = 1, booksRead = booksRead, notesRead = notesRead } end,
        onLoad = function(data)
            booksRead, notesRead = {}, {}
            if type(data) == 'table' then
                for _, pair in ipairs({ { data.booksRead, booksRead }, { data.notesRead, notesRead } }) do
                    if type(pair[1]) == 'table' then
                        for id, t in pairs(pair[1]) do
                            if type(id) == 'string' and tonumber(t) then pair[2][id:lower()] = tonumber(t) end
                        end
                    end
                end
            end
            importPending = true
            imported, remote, lastLooked, currentTarget, invMsg = nil, nil, nil, nil, nil
            scan.busy, scan.lastId, scan.timer = false, nil, 0
        end,
        onUpdate = function(dt)
            importBookWorm()
            worldScan(dt)
        end,
        onKeyPress = function(key)
            if quiet() then return end                                   -- BookWorm still has these keys
            local sym = type(key.symbol) == 'string' and key.symbol:lower() or ''
            if sym == '' then return end
            local books, letters = keyOf(keySet, 'booksKey', 'k'), keyOf(keySet, 'lettersKey', 'l')
            if sym == books or sym == letters then
                if input.isShiftPressed() then
                    if I.UI.getMode() == nil then export(sym == letters) end
                else
                    local w = I.QuestmanWindow
                    if w and w.libraryKey then pcall(w.libraryKey, sym == letters and 'letters' or 'books') end
                end
                return
            end
            if sym == keyOf(keySet, 'unreadKey', 'p') then unreadList() end
        end,
    },
    eventHandlers = {
        QuestmanLibrary_OpenConjured = function(d)
            if type(d) ~= 'table' or not d.target then return end
            if remote then cleanupRemote() end
            remote = { id = d.recordId, target = d.target }
            I.UI.setMode(d.mode == 'Scroll' and 'Scroll' or 'Book', { target = d.target })
        end,
        UiModeChanged = function(data)
            local m = data and data.newMode
            if m == 'Book' or m == 'Scroll' then
                markObject(data.arg or lastLooked)
            elseif remote then
                cleanupRemote()                                          -- the window of the temporary copy closed
            end
            if m == 'Container' or m == 'Barter' then
                currentTarget = data.arg
                scanTarget(m, data.arg)
            elseif m == nil or m == 'Interface' then
                currentTarget = nil
                if m == 'Interface' then scanPack() end
            end
        end,
    },
}
