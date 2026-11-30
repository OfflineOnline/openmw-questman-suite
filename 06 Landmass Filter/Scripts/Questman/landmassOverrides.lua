-- Your own landmass assignments for the "Landmass filter" add-on. Names are matched ignoring case.
-- Landmass values: Morrowind, Solstheim, Skyrim, Cyrodiil, Hammerfell, High Rock, Other (or any text you like).
return {
    -- one quest (journal id):                quests   = { ['ms_nuccius'] = 'Morrowind' },
    -- every quest of a mod (plugin file):    plugins  = { ['my quest mod.esp'] = 'Skyrim' },
    -- every quest whose id starts with ...:  prefixes = { ['sky_'] = 'Skyrim' },
    quests = {},
    plugins = {},
    prefixes = {},
}
