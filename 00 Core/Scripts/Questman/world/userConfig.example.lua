-- Questman world index: YOUR settings. Copy this file to userConfig.lua (same folder) and edit that copy -- an update
-- of the suite never overwrites userConfig.lua. Every list uses the format of world/config.lua; your lines are read
-- BEFORE the built-in ones, so they win. The index notices a change here and rebuilds itself on the next load.
return {
    -- false = never build the world index (the NPCs / Places / Treasures tabs then stay empty)
    enabled = true,

    -- an NPC with this "fight" value or more counts as hostile (not counted in the NPC progress)
    -- hostileFight = 90,

    -- landscapes = [[
    -- My Island Mod.esp = Vvardenfell
    -- ]],

    -- regions = [[
    -- My Region = Tamriel Rebuilt
    -- @My Town = Tamriel Rebuilt | My Region
    -- ]],

    -- renames = [[
    -- my_quest_mod_v2.esp = My Quest Mod
    -- ]],

    -- itemsInclude = [[
    -- my_special_sword*
    -- ]],
    -- itemsExclude = [[
    -- ex_*_dummy
    -- ]],

    -- categories = [[
    -- cs_crab* = misc
    -- src:Some Guild Mod = Thieves Guild
    -- ]],
}
