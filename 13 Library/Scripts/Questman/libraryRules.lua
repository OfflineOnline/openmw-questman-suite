-- Part of the Questman Library (Questman Suite). Based on BookWorm for OpenMW by zerac
-- (https://www.nexusmods.com/morrowind/mods/58212). Licensed under the GNU GPL v3 -- see docs/LICENSE (GPLv3).txt.
-- Questman Library: which books count, and the skill schools -- shared by the tracker (libraryPlayer.lua) and the
-- Library tab. The rule is BookWorm's, so a progress taken over from BookWorm means exactly the same books:
-- every readable book or letter, except enchanted ones (spell scrolls) and a few blank papers / chargen props.
local M = {}

M.BLACKLIST = {
    ['sc_paper plain'] = true, ['sc_paper_plain_01'] = true, ['sc_note_01'] = true, ['sc_scroll'] = true,
    ['bk_a1_1_caiuspackage'] = true, ['bk_a1_1_caiusorders'] = true, ['char_gen_sheet'] = true, ['char_gen_papers'] = true,
    ['chargen statssheet'] = true, ['sc_messenger_note'] = true, ['text_paper_roll_01'] = true, ['t_sc_blank'] = true,
    ['t_sc_crumpledpaper_01'] = true,
}

M.SCHOOL = {
    armorer = 'combat', athletics = 'combat', axe = 'combat', block = 'combat', bluntweapon = 'combat', heavyarmor = 'combat',
    longblade = 'combat', mediumarmor = 'combat', spear = 'combat',
    alchemy = 'magic', alteration = 'magic', conjuration = 'magic', destruction = 'magic', enchant = 'magic', illusion = 'magic',
    mysticism = 'magic', restoration = 'magic', unarmored = 'magic',
    acrobatics = 'stealth', lightarmor = 'stealth', marksman = 'stealth', mercantile = 'stealth', security = 'stealth',
    shortblade = 'stealth', sneak = 'stealth', speechcraft = 'stealth', handtohand = 'stealth',
}

-- rec = types.Book record (or nil), id = lower-case record id
function M.trackable(rec, id)
    if not rec or type(id) ~= 'string' or M.BLACKLIST[id] then return false end
    return rec.enchant == nil or rec.enchant == ''
end

-- the skill a book teaches: lower-case id, display name, school ('combat' | 'magic' | 'stealth' | 'unknown'); nil if none
function M.skill(rec)
    local sk = rec and rec.skill
    if sk == nil or sk == '' then return nil end
    local core = require('openmw.core')
    local id = tostring(sk):lower()
    local school, name = M.SCHOOL[id], nil
    pcall(function()
        local r = core.stats.Skill.record(id)
        if r then
            name = r.name
            if not school and (r.specialization == 'combat' or r.specialization == 'magic' or r.specialization == 'stealth') then school = r.specialization end
        end
    end)
    if not name or name == '' then name = (id:gsub('^%l', string.upper)) end
    return id, name, school or 'unknown'
end

return M
