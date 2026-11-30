-- Part of the Questman Library (Questman Suite). Based on BookWorm for OpenMW by zerac
-- (https://www.nexusmods.com/morrowind/mods/58212). Licensed under the GNU GPL v3 -- see docs/LICENSE (GPLv3).txt.
-- Questman Library (GLOBAL): reading a book you do not carry. The tracker asks for a temporary copy of the book; it is
-- created here (only a global script may create objects), opened in the book / scroll window, and removed again when
-- the window closes. "Take" in that window must not hand out a free copy: the inventory is counted before, and a copy
-- that turned up there while the window was open is taken away again.
local world = require('openmw.world')
local types = require('openmw.types')

local before = {}   -- [player id] = { [record id] = how many the player carried when the copy was made }

local function validPlayer(p) return p ~= nil and p:isValid() and types.Player.objectIsInstance(p) end

return {
    eventHandlers = {
        QuestmanLibrary_Conjure = function(d)
            if type(d) ~= 'table' or type(d.recordId) ~= 'string' or not validPlayer(d.player) then return end
            local id = d.recordId:lower()
            local okR, rec = pcall(types.Book.record, id)
            if not okR or not rec then return end
            local inv = types.Actor.inventory(d.player)
            before[d.player.id] = before[d.player.id] or {}
            before[d.player.id][id] = inv:countOf(id)
            local okC, obj = pcall(world.createObject, id, 1)
            if not okC or not obj then before[d.player.id][id] = nil; return end
            d.player:sendEvent('QuestmanLibrary_OpenConjured', { target = obj, recordId = id, mode = d.mode })
        end,

        QuestmanLibrary_Unconjure = function(d)
            if type(d) ~= 'table' or type(d.recordId) ~= 'string' or not validPlayer(d.player) then return end
            local id = d.recordId:lower()
            local mine = before[d.player.id]
            local had = mine and mine[id]
            if had == nil then return end
            mine[id] = nil
            local inv = types.Actor.inventory(d.player)
            if inv:countOf(id) > had then                   -- taken with "Take": remove that one copy again
                for _, item in ipairs(inv:getAll(types.Book)) do
                    if item.recordId == id and item ~= d.target and item:isValid() and item.count >= 1 then
                        item:remove(1)
                        break
                    end
                end
            end
            if d.target and d.target:isValid() and d.target.count > 0 then d.target:remove() end
        end,
    },
}
