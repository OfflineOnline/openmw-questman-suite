-- Questman Suite: your own additions to the place tree (geo.lua). Copy this file to "userGeo.lua" in the same folder
-- (scripts/questman/) and edit it; an update of the suite never overwrites userGeo.lua. Your entries win over the built-in
-- ones, and the world index rebuilds itself on the next load after you change the file.
-- Names are matched ignoring case. Provinces: Morrowind, Skyrim, Cyrodiil, Hammerfell, High Rock, Padomaic Isles ...;
-- realms (a branch of their own): Oblivion, Pocket realms, Dreams and visions, Mundus beyond Nirn.
return {
    -- a place (cell name, or the part before ", " / ": ") the map cannot place, or places wrongly:
    --   prov / dist = province and district, region = region (optional), area = the place to group the cells under
    --   city = put the cells into this known place;  cell = put them where this cell is;  tech = true = not a place at all
    --   outdoor = true: also for an outdoor place of that name (otherwise only rooms are matched)
    places = {
        -- ['my mod lair'] = { prov = 'Morrowind', dist = 'Vvardenfell District', region = 'West Gash', area = 'My Mod Lair' },
        -- ['dream of the hist'] = { prov = 'Dreams and visions', dist = 'Dream of the Hist' },
        -- ['my secret cellar'] = { city = 'Balmora' },
        -- ['my holding cell'] = { tech = true },
    },
    -- settlement -> district, per province (a settlement's entry beats its region)
    settlements = {
        -- ['High Rock'] = { ['Fort Thian'] = 'Haafinheim' },
    },
    -- province -> district -> regions (a region listed here leaves the district it had before)
    regions = {
        -- ['High Rock'] = { ['Jehanna'] = { 'Grey Plains' } },
    },
    -- region -> province, whatever landscape its cells were built in
    regionProvince = {
        -- ['my island region'] = 'Morrowind',
    },
    -- landscape (see world/config.lua) -> { province, district }
    landscapes = {
        -- ['wyrmhaven'] = { 'Skyrim', "Winter's Hold" },
    },
}
