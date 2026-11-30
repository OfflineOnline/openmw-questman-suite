-- Questman Suite: geo -- the political map behind the Places / NPCs / Treasures / Library trees:
--     Tamriel > Province > District / Hold / Kingdom / polity > Region > Place > House > Room
-- and, for what does not lie on Tamriel, the realm it lies in (Nirn beyond Tamriel, Mundus beyond Nirn, Oblivion, pocket realms,
-- dreams and visions). Third Era lore as Project Tamriel / Tamriel Rebuilt set it down (PT wiki: "Regions (Morrowind)",
-- "Settlements (Morrowind / Skyrim / High Rock / Hammerfell / Cyrodiil)", "Holds (Skyrim)", "Kingdom of Anvil", "Padomaic Isles"),
-- UESP for the vanilla game, and the readmes / dialogue of the mods themselves for their own places.
-- Pure Lua (no openmw.*): the world scan and the UI both use it. Names are matched ignoring case.
-- Edit freely; a wrong or missing entry is the place to fix a place that sits in the wrong branch.
local G = {}

-- ------------------------------------------------------------------------------------------- top of the tree
G.TAMRIEL = 'Tamriel'
G.ROOTS = { 'Tamriel', 'Nirn beyond Tamriel', 'Mundus beyond Nirn', 'Oblivion', 'Pocket realms', 'Dreams and visions' }
-- a "province" that is a whole branch of its own (no Tamriel above it, no province level below it)
G.SELF_ROOT = { ['oblivion'] = 'Oblivion', ['pocket realms'] = 'Pocket realms', ['dreams and visions'] = 'Dreams and visions',
                ['mundus beyond nirn'] = 'Mundus beyond Nirn' }
-- provinces / lands that are not on the continent of Tamriel
G.ROOT_OF = { ['padomaic isles'] = 'Nirn beyond Tamriel', ['akavir'] = 'Nirn beyond Tamriel', ['yokuda'] = 'Nirn beyond Tamriel',
              ['atmora'] = 'Nirn beyond Tamriel', ['pyandonea'] = 'Nirn beyond Tamriel', ['thras'] = 'Nirn beyond Tamriel' }
G.PROVINCES = { 'Morrowind', 'Skyrim', 'Cyrodiil', 'Hammerfell', 'High Rock', 'Black Marsh', 'Elsweyr', 'Valenwood', 'Summerset Isles' }

-- ------------------------------------------------------------------------------------------- landscapes of the world index
-- landscape (see world/config.lua) -> { province, district }   (district nil = decided by region / settlement / nearest place)
G.LAND = {
    ['vvardenfell'] = { 'Morrowind', 'Vvardenfell District' },
    ['tamriel rebuilt'] = { 'Morrowind' },
    ['morrowind'] = { 'Morrowind' },
    ['solstheim'] = { 'Skyrim', 'Solstheim' },      -- Third Era: Solstheim belongs to Skyrim (given to Morrowind only in 4E 5)
    ['skyrim'] = { 'Skyrim' },
    ['markarth'] = { 'Skyrim', 'The Reach' },
    ['project cyrodiil'] = { 'Cyrodiil' },
    ['cyrodiil'] = { 'Cyrodiil' },
    ["stros m'kai"] = { 'Hammerfell', 'Crownlands' },
    ['hammerfell'] = { 'Hammerfell' },
    ['chain isles'] = { 'Hammerfell', 'Chain Isles' },
    ['high rock'] = { 'High Rock' },
    ['padomaic isles'] = { 'Padomaic Isles' },
    ['southern sea'] = { 'Morrowind', 'Vvardenfell District' },   -- off-map cells of Dwemer Legacy Reforged (below Arkngthunch-Sturdumz)
}
-- a cell called "<prefix>, <place>" lies on that landmass, whatever landscape / region its plugin gave it
G.NAME_PREFIX = { ['solstheim'] = { 'Skyrim', 'Solstheim' } }
-- provinces whose undecided wilderness / places take the district of the nearest settlement. High Rock and Hammerfell are left
-- out: Project Tamriel has not drawn their polity borders yet, so a guess could put a place into the wrong kingdom
G.NEAREST = { ['Morrowind'] = true, ['Skyrim'] = true, ['Cyrodiil'] = true }

-- ------------------------------------------------------------------------------------------- regions
-- region -> province, whatever landscape the cells were built in (a region that crosses a project border)
G.REGION_PROVINCE = {
    ['sundered scar'] = 'Morrowind', ['orethan fields'] = 'Morrowind', ['alt orethan'] = 'Morrowind', ['uld vraech'] = 'Morrowind',
    ['old ebonheart'] = 'Morrowind', ['temaris isle'] = 'Padomaic Isles', ['temaris isles'] = 'Padomaic Isles',
}
-- regions whose name exists in one province only decide the province even where a mod's outdoor cells were filed under
-- another landscape ("Velothi Mountains", "Grey Plains", "Druadach Highlands", "Sundered Hills", "Brennan Bluffs" and the
-- seas are shared between provinces and are left out)
for _, r in ipairs({ 'Ascadian Isles', 'Ashlands', "Azura's Coast", 'Bitter Coast', 'Grazelands', 'Molag Amur', 'Molag Mar', 'Red Mountain',
                     'Sheogorad', 'West Gash', 'Dunbal', 'Kilhaven', 'Cove', 'Odai Plateau', "Boethiah's Spine", 'Dagon Urul', 'Molag Ruhn',
                     'Sunad Mora', 'Telvanni Isles', 'Helnim Fields', 'Aranyon Pass', 'Mephalan Vales', 'Sacred Lands', 'Nedothril',
                     'Lan Orethan', 'Aanthirin', 'Coronati Basin', 'Thirr Valley', 'Othreleth Woods', 'Shipal-Shin', 'Armun Ashlands',
                     'Roth Roryn', 'Roth-Roryn', 'Kartur Dale', 'Clambering Moor', 'Grey Meadows', 'Julan-Shar', 'Great Valley',
                     'Saros Archipelago', 'Mudflats', 'Deshaan Plains', 'Urush-Nal', 'Ilumat Highlands', 'Arnesia' }) do
    G.REGION_PROVINCE[r:lower()] = 'Morrowind'
end
for _, r in ipairs({ 'Hirstaang Forest', 'Felsaad Coast', 'Isinfier Plains', 'Moesring Mountains', 'Brodir Grove', 'LoKKen', 'Thirsk',
                     'Eastmarch', 'Hirsing Mountains', "Reaver's Shore", 'Ysheim', 'Fjollvint', 'Lorchwuir Heath', 'Midkarth', 'Vorndgad Forest' }) do
    G.REGION_PROVINCE[r:lower()] = 'Skyrim'
end
for _, r in ipairs({ 'Strident Coast', 'Stirk Isle', 'Colovian Highlands', 'Kvetchi Pass', 'Dasek Marsh' }) do G.REGION_PROVINCE[r:lower()] = 'Cyrodiil' end
for _, r in ipairs({ "Devil's Den", "Ogre's Tooth Mountains", 'Saintsport', 'Goldmoor' }) do G.REGION_PROVINCE[r:lower()] = 'Hammerfell' end
-- seas and oceans: shared by the provinces around them; their open water hangs directly under the province
G.SEA = { ['sea of ghosts'] = true, ['padomaic ocean'] = true, ['abecean sea'] = true, ['inner sea'] = true, ['eltheric ocean'] = true,
          ['lake boethiah'] = true, ['topal bay'] = true, ['iliac bay'] = true, ['southern sea'] = true }
-- province -> district -> regions (PT wiki "Regions (Morrowind)" etc.). A region listed under two districts is split between
-- them by the nearest settlement whose district is known.
G.REGION = {
    ['Morrowind'] = {
        ['Vvardenfell District'] = { 'Ascadian Isles', 'Ashlands', "Azura's Coast", 'Bitter Coast', 'Grazelands', 'Molag Amur', 'Red Mountain',
                                     'Sheogorad', 'West Gash', 'Dunbal', 'Kilhaven', 'Cove', 'Firemoth', 'Odai Plateau', 'Molag Mar' },
        ['Telvannis District'] = { "Boethiah's Spine", 'Dagon Urul', 'Molag Ruhn', 'Sunad Mora', 'Telvanni Isles', 'Helnim Fields', 'Aranyon Pass', 'Scath Anud' },
        ['Mournhold District'] = { 'Mephalan Vales', 'Sacred Lands', 'Nedothril', 'Lan Orethan', 'Orethan Fields', 'Alt Orethan', 'Sundered Scar',
                                   'Aanthirin', 'Valley of Mephala', 'Ascadian Bluffs' },
        ['Deshaan District'] = { 'Mudflats', 'Deshaan Plains', 'Urush-Nal', 'Ilumat Highlands', 'Arnesia', 'Arnesian Jungle', 'Dejasyte', 'Amber Forest' },
        ['Narsis District'] = { 'Coronati Basin', 'Thirr Valley', 'Othreleth Woods', 'Shipal-Shin' },
        ['Velothis District'] = { 'Armun Ashlands', 'Roth Roryn', 'Roth-Roryn', 'Kartur Dale', 'Clambering Moor', 'Grey Meadows', 'Julan-Shar',
                                  'Great Valley', 'Velothi Mountains', 'Uld Vraech', 'Saros Archipelago', 'Ascadian Bluffs' },
        ['Old Ebonheart'] = { 'Old Ebonheart' },
    },
    ['Skyrim'] = {
        ['Eastmarch Hold'] = { 'Eastmarch', 'Hirsing Mountains', 'Velothi Mountains', 'Dunmeth Pass' },
        ["Winter's Hold"] = { "Reaver's Shore", 'Ysheim', 'Winterhold' },
        ['The Reach'] = { 'Druadach Highlands', 'Lorchwuir Heath', 'Midkarth', 'Vorndgad Forest', 'Sundered Hills', 'Kilkreath Mountains',
                          'Grey Plains', 'Solitude Forest', 'Falkheim' },
        ['Haafinheim'] = { 'Fjollvint', 'Kilkreath Mountains', 'Solitude Forest' },
        ['Solstheim'] = { 'Hirstaang Forest', 'Felsaad Coast', 'Isinfier Plains', 'Moesring Mountains', 'Brodir Grove', 'LoKKen', 'Thirsk' },
    },
    ['Cyrodiil'] = {
        ['Kingdom of Anvil'] = { 'Strident Coast', 'Stirk Isle', 'Brennan Bluffs', 'Dasek Marsh' },
        ['Kingdom of Sutch'] = { 'Colovian Highlands', 'Brennan Bluffs', 'Strident Coast', 'Dasek Marsh' },
        ['Kingdom of Kvatch'] = { 'Kvetchi Pass', 'Dasek Marsh', 'Brennan Bluffs', 'Colovian Highlands' },
    },
    ['Hammerfell'] = {
        ['Republic of Rihad'] = { 'Goldmoor' },
        ['Crownlands'] = { "Devil's Den", "Ogre's Tooth Mountains", 'Saintsport' },
    },
    ['Padomaic Isles'] = {
        ['Cathnoquey Territory'] = { 'Temaris Isle', 'Temaris Isles' },
    },
}
-- the first district listed for a region is its default when no settlement close by decides
G.REGION_FIRST = { ['Cyrodiil'] = { ['brennan bluffs'] = 'Kingdom of Sutch', ['dasek marsh'] = 'Kingdom of Kvatch', ['strident coast'] = 'Kingdom of Anvil',
                                    ['colovian highlands'] = 'Kingdom of Sutch' },
                   ['Skyrim'] = { ['kilkreath mountains'] = 'The Reach', ['solitude forest'] = 'The Reach' } }

-- ------------------------------------------------------------------------------------------- settlements -> district
-- Generated from the PT wiki settlement pages, plus the places of the released content that the pages do not list.
G.SETTLE = {
    ['Morrowind'] = {
        ["tear"] = "Deshaan District",
        ["ald horak"] = "Deshaan District",
        ["rathendis"] = "Deshaan District",
        ["silnion"] = "Deshaan District",
        ["alavelis"] = "Deshaan District",
        ["eastwatch keep"] = "Deshaan District",
        ["taj-meeya"] = "Deshaan District",
        ["taj-pedesh"] = "Deshaan District",
        ["taj-xa-thaxi"] = "Deshaan District",
        ["subo-lathla"] = "Deshaan District",
        ["almalexia"] = "Mournhold District",
        ["akamora"] = "Mournhold District",
        ["mervayan"] = "Mournhold District",
        ["othrenis"] = "Mournhold District",
        ["sailen"] = "Mournhold District",
        ["vhul"] = "Mournhold District",
        ["aimrah"] = "Mournhold District",
        ["aldahn"] = "Mournhold District",
        ["angaden"] = "Mournhold District",
        ["dayn"] = "Mournhold District",
        ["dondril"] = "Mournhold District",
        ["duldor"] = "Mournhold District",
        ["enravel"] = "Mournhold District",
        ["eroth"] = "Mournhold District",
        ["evos"] = "Mournhold District",
        ["felms ithul"] = "Mournhold District",
        ["gnadar"] = "Mournhold District",
        ["hadruhn"] = "Mournhold District",
        ["hla bulor"] = "Mournhold District",
        ["imreni"] = "Mournhold District",
        ["keladan"] = "Mournhold District",
        ["marog"] = "Mournhold District",
        ["meralag"] = "Mournhold District",
        ["nagorul"] = "Mournhold District",
        ["rilsoan"] = "Mournhold District",
        ["sadavel"] = "Mournhold District",
        ["saveri"] = "Mournhold District",
        ["seitur"] = "Mournhold District",
        ["selyn"] = "Mournhold District",
        ["tahvel"] = "Mournhold District",
        ["terevoth"] = "Mournhold District",
        ["ulammu"] = "Mournhold District",
        ["varon"] = "Mournhold District",
        ["velonith"] = "Mournhold District",
        ["ammar"] = "Mournhold District",
        ["black gate"] = "Mournhold District",
        ["dreynim"] = "Mournhold District",
        ["gorne"] = "Mournhold District",
        ["ida vano"] = "Mournhold District",
        ["nanaav"] = "Mournhold District",
        ["nan iban"] = "Mournhold District",
        ["nethril"] = "Mournhold District",
        ["roa dyr"] = "Mournhold District",
        ["yassind"] = "Mournhold District",
        ["yed neyn"] = "Mournhold District",
        ["bal foyen"] = "Mournhold District",
        ["hlan oek"] = "Mournhold District",
        ["gol mok"] = "Mournhold District",
        ["indal-ruhn"] = "Mournhold District",
        ["idathren"] = "Mournhold District",
        ["savrethi distillery"] = "Mournhold District",
        ["mundrethi plantation"] = "Mournhold District",
        ["nav andaram"] = "Mournhold District",
        ["oran plantation"] = "Mournhold District",
        ["vathras plantation"] = "Mournhold District",
        ["erethan"] = "Mournhold District",
        ["tel tarulin"] = "Mournhold District",
        ["necrom"] = "Mournhold District",
        ["almas thirr"] = "Mournhold District",
        ["ministry of doctrine"] = "Mournhold District",
        ["darvonis"] = "Mournhold District",
        ["fort sallowmoth"] = "Mournhold District",
        ["fort umbermoth"] = "Mournhold District",
        ["narsis"] = "Narsis District",
        ["kragenmoor"] = "Narsis District",
        ["andrethis"] = "Narsis District",
        ["hlerynhul"] = "Narsis District",
        ["othmura"] = "Narsis District",
        ["reluran"] = "Narsis District",
        ["shipal-sharai"] = "Narsis District",
        ["fervinthil"] = "Narsis District",
        ["hla rud"] = "Narsis District",
        ["ilanaam"] = "Narsis District",
        ["narun"] = "Narsis District",
        ["sadrathim"] = "Narsis District",
        ["salvelis"] = "Narsis District",
        ["adavrin plantation"] = "Narsis District",
        ["edalvel plantation"] = "Narsis District",
        ["fifth family plantation"] = "Narsis District",
        ["narusa plantation"] = "Narsis District",
        ["old dren plantation"] = "Narsis District",
        ["vedas plantation"] = "Narsis District",
        ["ald iuval"] = "Narsis District",
        ["ald marak"] = "Narsis District",
        ["riverkeep"] = "Narsis District",
        ["septim's gate pass"] = "Narsis District",
        ["shadowgate pass"] = "Narsis District",
        ["stormgate pass"] = "Narsis District",
        ["ayahali"] = "Narsis District",
        ["gan-ettu"] = "Narsis District",
        ["hunza"] = "Narsis District",
        ["kuzali"] = "Narsis District",
        ["ussiran"] = "Narsis District",
        ["yandaran"] = "Narsis District",
        ["uddanu"] = "Narsis District",
        ["port telvannis"] = "Telvannis District",
        ["llothanis"] = "Telvannis District",
        ["ranyon-ruhn"] = "Telvannis District",
        ["tel muthada"] = "Telvannis District",
        ["velothis haven"] = "Telvannis District",
        ["alt bosara"] = "Telvannis District",
        ["andar mok"] = "Telvannis District",
        ["ashamul"] = "Telvannis District",
        ["bahrammu"] = "Telvannis District",
        ["baldrahn"] = "Telvannis District",
        ["bal oyra"] = "Telvannis District",
        ["drethil"] = "Telvannis District",
        ["tel gilan"] = "Telvannis District",
        ["tel sathas"] = "Telvannis District",
        ["tel vysera"] = "Telvannis District",
        ["tel darys"] = "Telvannis District",
        ["tel drevis"] = "Telvannis District",
        ["tel govam"] = "Telvannis District",
        ["tel mothrivra"] = "Telvannis District",
        ["tel nalvi"] = "Telvannis District",
        ["tel natu"] = "Telvannis District",
        ["tel onoria"] = "Telvannis District",
        ["tel ouada"] = "Telvannis District",
        ["tel rivus"] = "Telvannis District",
        ["tel savel"] = "Telvannis District",
        ["the hive"] = "Telvannis District",
        ["tel arad"] = "Telvannis District",
        ["tel falvon"] = "Telvannis District",
        ["tel haresi"] = "Telvannis District",
        ["tel sharan"] = "Telvannis District",
        ["tel udra"] = "Telvannis District",
        ["behemoth sacrarium"] = "Telvannis District",
        ["firewatch"] = "Telvannis District",
        ["helnim"] = "Telvannis District",
        ["nivalis"] = "Telvannis District",
        ["kirimannit"] = "Telvannis District",
        ["tamunilu"] = "Telvannis District",
        ["blacklight"] = "Velothis District",
        ["julan-shar"] = "Velothis District",
        ["silgrad"] = "Velothis District",
        ["veranis"] = "Velothis District",
        ["cormaris"] = "Velothis District",
        ["falen mar"] = "Velothis District",
        ["ald ranil"] = "Velothis District",
        ["bal nera"] = "Velothis District",
        ["bodrum"] = "Velothis District",
        ["hainat gan"] = "Velothis District",
        ["hulyn"] = "Velothis District",
        ["ildrim"] = "Velothis District",
        ["mandul"] = "Velothis District",
        ["rhanim"] = "Velothis District",
        ["sunmul"] = "Velothis District",
        ["uman"] = "Velothis District",
        ["ald oyra"] = "Velothis District",
        ["ald umbeil"] = "Velothis District",
        ["althandas"] = "Velothis District",
        ["dunmeth pass"] = "Velothis District",
        ["malahk pass"] = "Velothis District",
        ["orothi clanstead"] = "Velothis District",
        ["arvud"] = "Velothis District",
        ["menaan"] = "Velothis District",
        ["omaynis"] = "Velothis District",
        ["armun pass"] = "Velothis District",
        ["salobar estate"] = "Velothis District",
        ["selethis"] = "Velothis District",
        ["cormoran sacrarium"] = "Velothis District",
        ["hassanour"] = "Velothis District",
        ["uvandas"] = "Velothis District",
        ["fort ashmoth"] = "Velothis District",
        ["fort firemoth"] = "Velothis District",
        ["rift pass"] = "Velothis District",
        ["starwatch keep"] = "Velothis District",
        ["sulphurwatch keep"] = "Velothis District",
        ["ishanuran"] = "Velothis District",
        ["obainat"] = "Velothis District",
        ["volenaryon"] = "Velothis District",
        ["kushimmu"] = "Velothis District",
        ["akgun"] = "Velothis District",
        ["bozhan"] = "Velothis District",
        ["dunkreath"] = "Velothis District",
        ["eskarath"] = "Velothis District",
        ["hjolfrstad"] = "Velothis District",
        ["skoghal"] = "Velothis District",
        ["ystralond"] = "Velothis District",
        ["kolenhal"] = "Velothis District",
        ["ald relaras"] = "Velothis District",
        ["hlomaseth"] = "Velothis District",
        ["valenhal"] = "Velothis District",
        ["old ebonheart"] = "Old Ebonheart",
        ["khalaan"] = "Old Ebonheart",
    },
    ['Skyrim'] = {
        ["helgen"] = "Falkreath Hold",
        ["hal norvold"] = "Falkreath Hold",
        ["neugrad"] = "Falkreath Hold",
        ["rimgrad"] = "Falkreath Hold",
        ["oakwood"] = "Falkreath Hold",
        ["harfstel lodge"] = "Falkreath Hold",
        ["ashokar"] = "Falkreath Hold",
        ["shagohk"] = "Falkreath Hold",
        ["snowhawk"] = "Haafinheim",
        ["hraggstad"] = "Haafinheim",
        ["morthal"] = "Haafinheim",
        ["dragonbridge"] = "Haafinheim",
        ["drajken"] = "Haafinheim",
        ["dunbarrow"] = "Haafinheim",
        ["fingeir's rock"] = "Haafinheim",
        ["hjalvyk"] = "Haafinheim",
        ["skold"] = "Haafinheim",
        ["valmund"] = "Haafinheim",
        ["ysel"] = "Haafinheim",
        ["askaregg"] = "Haafinheim",
        ["dunstad"] = "Haafinheim",
        ["nimalten"] = "Hrothgar Hold",
        ["karthwasten"] = "The Reach",
        ["dragonstar"] = "The Reach",
        ["karthgad"] = "The Reach",
        ["beorinhal"] = "The Reach",
        ["fenbru"] = "The Reach",
        ["ruari"] = "The Reach",
        ["mairager"] = "The Reach",
        ["old hrol'dan"] = "The Reach",
        ["criaglorc"] = "The Reach",
        ["cairac"] = "The Reach",
        ["haimtir"] = "The Reach",
        ["bailcnoss"] = "The Reach",
        ["merduibh"] = "The Reach",
        ["lugrash"] = "The Reach",
        ["nargozh"] = "The Reach",
        ["lainalten"] = "White Hold",
    },
    ['High Rock'] = {
        ["grannod"] = "Carthan",
        ["jodby"] = "Carthan",
        ["cascabel"] = "Cascabel",
        ["caulhold"] = "Caulhold",
        ["farrun"] = "Creaghain",
        ["cethern"] = "Creaghain",
        ["dunlain"] = "Creaghain",
        ["mattoch hall"] = "Creaghain",
        ["broken wing"] = "The Crossing",
        ["azra's crossing"] = "The Crossing",
        ["evermore"] = "Evermore",
        ["fort bellmoth"] = "Evermore",
        ["wren"] = "Evermore",
        ["wyl crannoch"] = "Faithach",
        ["morthom"] = "Faithach",
        ["llyrath"] = "Haafinheim",
        ["jehanna"] = "Jehanna",
        ["mauldern"] = "Jehanna",
        ["oirrad"] = "Jehanna",
        ["marivon"] = "Marivon",
        ["wyl neidre"] = "Neidre",
        ["trident hall"] = "Serre Isle",
        ["briscyl"] = "Serre Isle",
        ["snowline"] = "Teorain",
        ["bridfort"] = "Blackwaste",
        ["grimsdyke"] = "Blackwaste",
        ["wayrest"] = "The Boulland",
        ["brason"] = "The Boulland",
        ["haumard"] = "The Boulland",
        ["kingsfield estate"] = "The Boulland",
        ["chandel"] = "Chandel",
        ["sarbeck"] = "Cranning Bank",
        ["gavaudon"] = "Gavaudon",
        ["lirenne"] = "Lirenne",
        ["caerdan"] = "Otranta",
        ["sorone"] = "Sorone",
        ["ardem"] = "Sorone",
        ["laquedel"] = "Argelond",
        ["carais"] = "Argelond",
        ["gythan"] = "Argelond",
        ["cytilla"] = "Cytilla",
        ["northpoint"] = "Faucond",
        ["ansegis"] = "Faucond",
        ["dromhal"] = "Faucond",
        ["mileas"] = "Faucond",
        ["normar"] = "Faucond",
        ["tuemont"] = "Faucond",
        ["white haven"] = "The Havens",
        ["oldgate"] = "Orwynal",
        ["orwynhal"] = "Orwynal",
        ["bastermont"] = "Bastermont",
        ["camlorn"] = "Bourigand",
        ["oloine"] = "Bourigand",
        ["tethis"] = "Bourigand",
        ["umbington"] = "Bourigand",
        ["chascalt"] = "Chascalt",
        ["shornhelm"] = "Charelan",
        ["argerac"] = "Charelan",
        ["bailad"] = "Charelan",
        ["gedemont"] = "Charelan",
        ["kraholt"] = "Charelan",
        ["torrecan"] = "Charelan",
        ["ardwall"] = "Griffin's Gap",
        ["moonguard"] = "Orbas",
        ["orbas"] = "Orbas",
        ["orval"] = "Orval",
        ["carn prae"] = "Praelas",
        ["tyraviecroft"] = "Praelas",
        ["rensiber"] = "Rensiber",
        ["alcaire"] = "Alcaire",
        ["ambelle"] = "Ambelle",
        ["anticlere"] = "Anticlere",
        ["bhoriane"] = "Bhoriane",
        ["daenia"] = "Daenia",
        ["ashkeep"] = "Daenia",
        ["daggerfall"] = "Daggerfall",
        ["merbridge"] = "Daggerfall",
        ["tambeth"] = "Daggerfall",
        ["whitefort"] = "Daggerfall",
        ["balfiera"] = "Direnni Castellum",
        ["dwynnen"] = "Dwynnen",
        ["glenpoint"] = "Glenpoint",
        ["corwich"] = "Glenumbra",
        ["kambria"] = "Kambria",
        ["grimtry garden"] = "Kambria",
        ["tulune"] = "Lune",
        ["menevia"] = "Menevia",
        ["northmoor"] = "Northmoor",
        ["calder"] = "Northmoor",
        ["phrygias"] = "Rygia",
        ["shalgora"] = "Shalgora",
        ["sensford"] = "Shalgora",
        ["ilessa"] = "Ilessan Hills",
        ["urvaius"] = "Urvaius",
        ["baulfry"] = "Volcia",
        ["koegria"] = "Volcia",
        ["ykalon"] = "Ykalon",
        ["orsinium"] = "Orsinium",
        ["khurag"] = "Orsinium",
        ["norvulk"] = "Orsinium",
        ["ogozh"] = "Orsinium",
        ["thulga"] = "Orsinium",
        ["wrothgaria"] = "Orsinium",
        ["wroth naga"] = "Orsinium",
        ["yashub"] = "Orsinium",
        ["turikhaz"] = "Orsinium",
        ["reyhead"] = "Orsinium",
        ["wind keep"] = "Orsinium",
        ["jaladnia"] = "Orsinium",
        ["kanikh"] = "Orsinium",
        ["mournoth"] = "Orsinium",
        ["pordon"] = "Pordon",
        ["atangessus"] = "Bjoulsae River Tribes",
        ["diuilla"] = "Bjoulsae River Tribes",
        ["vipuro"] = "Bjoulsae River Tribes",
        ["curcagni"] = "Bjoulsae River Tribes",
        ["esugannetiacus"] = "Bjoulsae River Tribes",
        ["milatucos"] = "Bjoulsae River Tribes",
        ["fort applemoth"] = "Empire of Tamriel",
        ["whitewatch keep"] = "Empire of Tamriel",
        ["fort cotta"] = "Empire of Tamriel",
        ["fort hadrach"] = "Empire of Tamriel",
        ["orangecross viaduct"] = "Empire of Tamriel",
        ["fort dewmoth"] = "Empire of Tamriel",
        ["fort bearmoth"] = "Empire of Tamriel",
        ["fort lacemoth"] = "Empire of Tamriel",
        ["fort heartmoth"] = "Empire of Tamriel",
        ["cragwatch keep"] = "Empire of Tamriel",
        ["broken rock prison"] = "Empire of Tamriel",
        ["fort daggermoth"] = "Empire of Tamriel",
        ["fort owlmoth"] = "Empire of Tamriel",
        ["moonwatch keep"] = "Empire of Tamriel",
        ["thunderwatch keep"] = "Empire of Tamriel",
        ["fort woollymoth"] = "Empire of Tamriel",
        ["aghuroz"] = "Orc Nomads",
        ["ghezhum"] = "Orc Nomads",
        ["vhakran"] = "Orc Nomads",
    },
    ['Hammerfell'] = {
        ["hegathe"] = "Crownlands",
        ["stros m'kai"] = "Crownlands",
        ["gilane"] = "Crownlands",
        ["volen-ij"] = "Host of Volen-ij",
        ["nemshur"] = "Host of Volen-ij",
        ["phiraj"] = "Host of Volen-ij",
        ["ragaij"] = "Host of Volen-ij",
        ["syroplex"] = "Host of Volen-ij",
        ["rihad"] = "Republic of Rihad",
        ["chas gada"] = "Republic of Rihad",
        ["helkati"] = "Republic of Rihad",
        ["cerezhar"] = "Republic of Rihad",
        ["gysonai"] = "Republic of Rihad",
        ["roulai"] = "Republic of Rihad",
        ["taso"] = "Republic of Rihad",
        ["yekanaam"] = "Republic of Rihad",
        ["at-selin"] = "Republic of Rihad",
        ["heldorn"] = "Ra-Habi Company Charter",
    },
}
local function addSettle(prov, d, list) local t = G.SETTLE[prov]; if not t then t = {}; G.SETTLE[prov] = t end
    for _, n in ipairs(list) do t[n:lower()] = d end end
-- capitals (not bullet lines on the wiki pages) and released places the pages do not name
addSettle('Skyrim', 'Eastmarch Hold', { 'Windhelm', 'Windhelm Docks', 'Little Dock', 'Dunmeth Pass' })
addSettle('Skyrim', 'Falkreath Hold', { 'Falkreath' })
addSettle('Skyrim', 'Haafinheim', { 'Haafingar', 'Kogmenthist', 'Hjelmgaard', 'Vvardaguul', 'Morasil Skarr', 'Snowhawk Peak', 'Fjollvint' })
addSettle('Skyrim', 'Hrothgar Hold', { 'Hrothgar', 'Nimalten' })
addSettle('Skyrim', 'The Pale', { 'Dawnstar', 'Danstrar' })
addSettle('Skyrim', 'The Reach', { 'Markarth Side', 'Dragonstar East', 'Tsunholm', 'Karthwasten', 'Nargozh Camp', 'Lugrash Camp', 'Uramok Camp' })
addSettle('Skyrim', 'The Rift', { 'Riften' })
addSettle('Skyrim', 'White Hold', { 'Whiterun', 'Lainalten' })
addSettle('Skyrim', "Winter's Hold", { 'Winterhold', 'Kynholm', 'King Wulfharth Shrine' })
addSettle('Morrowind', 'Mournhold District', { 'Mournhold', 'Mournhold Temple', 'Sennahanib Camp', 'Necrom Lighthouse' })
addSettle('Morrowind', 'Velothis District', { 'Ishanuran Camp', 'Obainat Camp', 'Armun Pass Outpost', 'Dusara', 'Volenaryon' })
addSettle('Morrowind', 'Narsis District', { 'Gan-Ettu Camp', 'Hunza Camp', 'Ussiran Camp' })
addSettle('Morrowind', 'Old Ebonheart', { 'Ebon Tower', 'Old Ebonheart, Docks' })
addSettle('Morrowind', 'Telvannis District', { 'Tel Chendzel', 'Gah Sadrith', 'Isle of Arches', 'Sadas Plantation', 'Yashazmus', 'Bthzundcheft' })
-- Cyrodiil: the three Colovian kingdoms of the released Strident Coast (PT: Kingdom of Anvil, Abecean Shores, PC_Sutch, PC_Kvatch)
addSettle('Cyrodiil', 'Kingdom of Anvil', { 'Anvil', 'Goldstone', 'Fort Telodrach', 'Archad', 'Salthearth', 'Beldaburo', 'Garlas Malatar', 'Charach',
    'Stirk', 'Brina Cross', 'Marav', 'Hal Sadek', 'Thresvy', 'Valsar', 'Eumaeus', 'Olomachus', 'Old Thraswatch', 'Garlas Agea', 'Fort Heath',
    'Mischarstette', 'Talgiana Orchard', 'Wavemoth Legion Fort', 'Swordmoth Legion Fort', 'Duskwatch Keep', 'Wormusoel' })
addSettle('Cyrodiil', 'Kingdom of Sutch', { 'Sutch', 'Thyra', 'Thyra Quarry', 'Isvorhal', 'Seppaki', "Talan's Vineyard", 'Oloman Mine', 'Fort Quintilla',
    'Strachus', 'Mecarus', 'Crowhaven', 'Blood Dome Temple of the Hand', 'Nafilenus Viaduct', 'Hal Verovar', 'Rachav', 'Sarvil', 'Castle Sarvil',
    'Ardent Order Temple', 'Black Hills Vineyard', 'Enmas', 'Hastrel Mine', 'Ontus', 'Stonehammer', 'Trumbe', 'Varollon', 'Varondo' })
addSettle('Cyrodiil', 'Kingdom of Kvatch', { 'Kvatch', 'Istirus', 'Miscarcand', 'Wolfsblood Winery', 'Tarrich', 'Richtonhal', 'Linnath', 'Four Towers',
    'Fort Herald', 'Free Estates Vineyard', 'Hechulus Ranch', 'Nissius Farm' })
addSettle('High Rock', 'Bjoulsae River Tribes', { 'Diuilla' })
-- PT Discord (hr427): Fort Thian = the Haafinheim border post near Marivon (a Nord fort in occupied Jehanna); Kergall = "Mauldern,
-- Kergall (de jure)" in the realm list of Jehanna; Mizor = a wizard tower "right next to Snowline" (Teorain); Edourac = the camp
-- of the Cafni Reachmen
addSettle('High Rock', 'Haafinheim', { 'Fort Thian' })
addSettle('High Rock', 'Jehanna', { 'Kergall' })
addSettle('High Rock', 'Teorain', { 'Mizor' })
addSettle('High Rock', 'Cafni Reachmen', { 'Edourac' })
addSettle('High Rock', 'Empire of Tamriel', { 'Fort Cotta' })
addSettle('High Rock', 'Orc Nomads', { 'Ghezhum Camp', 'Ghezhum' })
addSettle('Hammerfell', 'Chain Isles', { 'Oro', 'Nabasi', "Corsair's Cay", 'Ancira', 'Puviquinand' })
addSettle('Padomaic Isles', 'Cathnoquey Territory', { 'Eloisa', "Capumoc's Nest", 'Rudder Rock Reef' })

-- ------------------------------------------------------------------------------------------- places the map alone cannot place
-- Matched against a cell's full name, then the part before ", " / ": ". Fields:
--   prov / dist  province (or realm group) and district;  region  region (omitted = none)
--   area         the place the cells are grouped under (default: the matched name)
--   city         put the cells into this already known place (looked up by name)
--   cell         put the cells into the place this cell is in
--   tech = true  a developer / holding cell: not a place
--   force = true    the entry wins even over a door that ties the rooms to a place on Tamriel (a realm behind a portal)
--   outdoor = true  the entry also applies to an outdoor place of that name (without it, only rooms are matched, so a
--                town that happens to share a name with a dream realm stays where it is)
--   why          where the entry comes from (shown nowhere; for whoever maintains this list)
G.PLACE = {
    -- Tribunal: Mournhold is the capital in the Mournhold District; its region is Orethan (Alt Orethan in TR_Mainland)
    ['mournhold'] = { prov = 'Morrowind', dist = 'Mournhold District', region = 'Orethan Fields', area = 'Mournhold', why = 'UESP Tribunal, PT Orethan Fields' },
    ['mournhold temple'] = { prov = 'Morrowind', dist = 'Mournhold District', region = 'Orethan Fields', area = 'Mournhold' },
    ['old mournhold'] = { prov = 'Morrowind', dist = 'Mournhold District', region = 'Orethan Fields', area = 'Mournhold', why = 'ruins under Mournhold' },
    ['norenen-dur'] = { prov = 'Morrowind', dist = 'Mournhold District', region = 'Orethan Fields', area = 'Mournhold', why = 'Daedric ruin under Mournhold (UESP)' },
    ['norenen-dur shrine of webs'] = { prov = 'Morrowind', dist = 'Mournhold District', region = 'Orethan Fields', area = 'Mournhold' },
    ['bamz-amschend'] = { prov = 'Morrowind', dist = 'Mournhold District', region = 'Orethan Fields', area = 'Mournhold', why = 'Dwemer ruin under Mournhold (UESP)' },
    ['dark spring'] = { prov = 'Dreams and visions', dist = 'Dark Spring', why = 'Moonlight on the Odai River: a dream realm tethered to the mortal plane' },
    ['hazy cavern'] = { prov = 'Dreams and visions', dist = 'Dark Spring', why = 'Moonlight on the Odai River: where you wake inside the dream' },
    -- Clockwork City: under the ruined city of Sotha Sil (Arnesia, Deshaan District); PT: "very possibly its own pocket realm now"
    ['sotha sil'] = { prov = 'Pocket realms', dist = 'Clockwork City', area = 'Clockwork City', why = 'UESP Tribunal / PT Sotha Sil (City)' },
    ['magas volar'] = { prov = 'Oblivion', dist = 'Magas Volar', why = "UESP: a Daedric shrine in a small realm of Oblivion (Amulet of Daedric Teleportation, Tel Fyr)" },
    ['grytewake'] = { prov = 'Morrowind', dist = 'Vvardenfell District', region = 'Bitter Coast', area = 'Grytewake', why = 'UESP' },
    ['ahemussa camp'] = { city = 'Ahemmusa Camp', why = 'Beautiful Cities of Morrowind spells the camp with one m' },
    -- vanilla Morrowind: the dreams Dagoth Ur sends
    ['a disturbing dream'] = { prov = 'Dreams and visions', dist = 'Dreams of Dagoth Ur', area = 'A Disturbing Dream' },
    ['a second disturbing dream'] = { prov = 'Dreams and visions', dist = 'Dreams of Dagoth Ur', area = 'A Second Disturbing Dream' },
    ['a third disturbing dream'] = { prov = 'Dreams and visions', dist = 'Dreams of Dagoth Ur', area = 'A Third Disturbing Dream' },
    ['a fourth disturbing dream'] = { prov = 'Dreams and visions', dist = 'Dreams of Dagoth Ur', area = 'A Fourth Disturbing Dream' },
    ['a fifth disturbing dream'] = { prov = 'Dreams and visions', dist = 'Dreams of Dagoth Ur', area = 'A Fifth Disturbing Dream' },
    ['a sudden memory'] = { prov = 'Dreams and visions', dist = 'A Sudden Memory', why = 'Basic Chargen: a memory of the prison ship' },
    -- mods
    ['the garden'] = { prov = 'Dreams and visions', dist = 'The Garden of Dreams', area = 'The Garden', why = 'The Garden of Dreams: entered by sleeping (Monastery of Mephala)' },
    ['the greenhouse'] = { prov = 'Dreams and visions', dist = 'The Garden of Dreams', area = 'The Greenhouse' },
    ['the nebula between worlds'] = { prov = 'Dreams and visions', dist = 'The Garden of Dreams', area = 'The Nebula Between Worlds' },
    ['x32 ice cave'] = { tech = true },
    ['dreamscape'] = { prov = 'Dreams and visions', dist = 'Dreamscape', why = "TR: Shrine of Veloth's Passage, Necrom; AATL" },
    ['venom'] = { prov = 'Dreams and visions', dist = 'Venom', why = 'Camonna Tong - Puppet Master: the poisoned visions of Orvas' },
    ["skooma cat's garden"] = { prov = 'Dreams and visions', dist = "Skooma Cat's Garden", why = 'In the Footsteps of the Past' },
    ['galerion'] = { prov = 'Mundus beyond Nirn', dist = 'Between the stars', area = 'Galerion', why = 'Beyond the Firmament: the starship Galerion' },
    ['ophidira'] = { prov = 'Mundus beyond Nirn', dist = 'Between the stars', area = 'Ophidira', why = 'Beyond the Firmament: reached from the Galerion' },
    ['arkngdamz-drunulal'] = { prov = 'Mundus beyond Nirn', dist = 'Orbit of Nirn', area = 'Arkngdamz-Drunulal',
                               why = 'readme / dialogue: a Dwemer satellite that orbits Nirn like Masser and Secunda' },
    ['deadlands'] = { prov = 'Oblivion', dist = 'Deadlands', why = "Death and Taxes: Mehrunes Dagon's realm" },
    -- Astrologian's Guild: Dwemer pylons in the Twilight Citadel and in Sealock Cave open portals to other realms ("every star is
    -- another realm"); the guild has to close them because they "release Daedra" - the castle realm of the Dremora and the
    -- Infernal Realm are Daedric, the others are only called pylon realms
    ['twilight realm'] = { force = true, prov = 'Oblivion', dist = 'Twilight Realm', why = 'Astrologian\'s Guild: a pylon realm ruled by a Dremora lord; its portals "release Daedra"' },
    ['infernal realm'] = { force = true, prov = 'Oblivion', dist = 'Infernal Realm', why = "Astrologian's Guild: beyond the gates of the Twilight Wizard's Tower" },
    ['tel meridiem'] = { force = true, prov = 'Pocket realms', dist = 'Tel Meridiem', why = 'Astrologian\'s Guild journal: "the pylon ... leads to a Telvanni styled realm"' },
    ['twilight temple'] = { force = true, prov = 'Pocket realms', dist = 'Twilight Temple', why = 'Astrologian\'s Guild journal: "the pylon realm"' },
    ["twilight wizard's tower"] = { force = true, prov = 'Pocket realms', dist = "Twilight Wizard's Tower", why = "Astrologian's Guild: behind a pylon in Sealock Cave" },
    ['physiomiasmic demesne'] = { prov = 'Pocket realms', dist = 'Physiomiasmic Demesne', why = 'Death and Taxes: the Curia\'s pocket-dimension laboratory' },
    ['death and taxes after party'] = { prov = 'Pocket realms', dist = 'Physiomiasmic Demesne', area = 'After Party',
                                        why = 'Death and Taxes: conjured by Pontifex Faltorena of the Curia' },
    ['drakeus'] = { city = 'Ebonheart', why = 'Death and Taxes: a cave system buried below Ebonheart, reached by teleport' },
    ['lerian tomb'] = { prov = 'Morrowind', dist = 'Vvardenfell District', region = 'Sheogorad', area = 'Lerian Tomb',
                        why = 'Death and Taxes dialogue: "It\'s underground, not too far from the village" (Dagon Fel)' },
    ['indoril mansion'] = { prov = 'Pocket realms', dist = 'Indoril Mansion', why = 'readme: "located in another dimension" (Mournhold Temple)' },
    ["fyr's pocket plane"] = { prov = 'Pocket realms', dist = "Fyr's Pocket Plane", why = 'In the Footsteps of the Past' },

    ['vmj test realm'] = { tech = true },
    ['the eidolon of purity'] = { prov = 'Pocket realms', dist = 'The Eidolon of Purity', why = 'The Popular Plague: a strange realm entered through a scale' },
    ['vardarai'] = { prov = 'Morrowind', area = 'Vardarai',
                     why = 'Mage Robes journal: a cave system "below the ground" where the robe caravan was robbed, on the road from Septim\'s Gate Pass to Kartur Dale' },
    ['scarlet undercroft'] = { prov = 'Morrowind', dist = 'Vvardenfell District', region = 'Bitter Coast', area = 'Scarlet Undercroft',
                               why = 'Alessian Inquisition: amulet from the shipwreck off the Bitter Coast; its exit prayer returns you to the Bitter Coast' },
    ['subfuscous cupola'] = { prov = 'Pocket realms', dist = 'Subfuscous Cupola', why = 'Skyrim: Home of the Nords: entered through a bottle (Karthwasten)' },
    ["dral's sanctum"] = { prov = 'Pocket realms', dist = "Dral's Sanctum", why = 'TR: a pocket realm (quest script "pocrel")' },
    ['deep waters'] = { prov = 'Pocket realms', dist = 'Deep Waters', why = 'TR quest The Rift: "the rift to a pocket realm", opened in Ald Volos; no air inside' },
    ['the space gone missing'] = { prov = 'Pocket realms', dist = 'The Space Gone Missing',
                                   why = 'TR Narsis Mages Guild: "a place that neither of us can reach without Passwall"' },
    ['khalaan'] = { force = true, prov = 'Oblivion', dist = 'Khalaan',
                    why = 'TR Old Ebonheart Mages Guild: the Indoril Raathim "pulled their city into Oblivion"; reached by propylon, "return to Tamriel?"' },
    ['vorthas uldun'] = { force = true, prov = 'Oblivion', dist = 'Vorthas Uldun', why = 'TR: "the realm of Vorthas Uldun, ruled by Lord Methats Uldun"' },
    ['vertikalitat'] = { force = true, prov = 'Pocket realms', dist = 'Vertikalitat', why = "Aether Pirate's Discovery: 'this realm', reached by the aethership portal" },
    ['a ship at sea'] = { prov = 'Morrowind', region = 'Sea of Ghosts', area = 'A Ship at Sea', why = 'Vvardenfell Brotherhood: the ship sails to Dagon Fel' },
    ['kora-dur'] = { prov = 'Morrowind', dist = 'Vvardenfell District', region = 'Ashlands', area = 'Kora-Dur', why = 'Melodies and Moonlight: a cavern east of Kogoruhn' },
    ["kora-dur'"] = { prov = 'Morrowind', dist = 'Vvardenfell District', region = 'Ashlands', area = 'Kora-Dur' },
    ['fort frostmoth'] = { outdoor = true, prov = 'Skyrim', dist = 'Solstheim', region = 'Hirstaang Forest', area = 'Fort Frostmoth',
                           why = 'Solstheim mods move the island; the old Bloodmoon cells keep the name out at sea' },
    ['raven rock'] = { outdoor = true, prov = 'Skyrim', dist = 'Solstheim', region = 'Hirstaang Forest', area = 'Raven Rock' },
    ['osabi'] = { outdoor = true, prov = 'Hammerfell', dist = 'Kingdom of Dragonstar', region = 'Druadach Highlands', area = 'Osabi',
                  why = 'PT Hammerfell lore channel: "the Hammerfell lands it [Dragonstar West] still controls (like Belkwasa and Osabi)"' },
    ['massama'] = { force = true, prov = 'Morrowind', dist = 'Vvardenfell District', region = 'Grazelands', area = 'Massama',
                    why = 'Secrets of the Crystal City: the hidden city behind Massama Cave (Grazelands)' },
    ['abyss'] = { city = 'Craterhold', why = 'Into the Abyss: the abyss under Craterhold' },
    ['the blue whistle'] = { city = 'Craterhold' },
    ['ancestral refuge'] = { prov = 'Morrowind', dist = 'Vvardenfell District', region = 'Ashlands', area = 'Ancestral Refuge', why = "readme: on the hill near Ald'ruhn" },
    ['volenfell'] = { outdoor = true, cell = 'arkngthunch-sturdumz ruins', why = 'Dwemer Legacy Reforged: a cavern below Arkngthunch-Sturdumz (the mod keeps it off the map)' },
    ['arkngthunch-sturdumz'] = { cell = 'arkngthunch-sturdumz ruins' },
    ['nostromo'] = { cell = 'arkngthunch-sturdumz ruins' },
    ['bthal-mzahn abyssal vessel'] = { cell = 'arkngthunch-sturdumz ruins' },
    ['evos'] = { prov = 'Morrowind', dist = 'Mournhold District', area = 'Evos' },
    ['sennahanib camp'] = { prov = 'Morrowind', dist = 'Mournhold District', region = 'Orethan Fields', area = 'Sennahanib Camp',
                            why = 'TR dialogue: "in the northeast Orethan Fields" (camp removed from the map for now)' },
    ['necrom lighthouse'] = { city = 'Necrom' },
    ['mundrethi plantation'] = { city = 'Mundrethi Plantation' },
    ['ishanuran'] = { city = 'Ishanuran Camp' },
    ['dusara'] = { prov = 'Morrowind', dist = 'Velothis District', region = 'Roth Roryn', area = 'Dusara',
                   why = 'TR dialogue: a hamlet of Velothis; TR claim "RR: Dusara" (Roth Roryn)' },
    ['tirigan camp'] = { prov = 'Morrowind', dist = 'Velothis District', region = 'Armun Ashlands', area = 'Tirigan Camp', why = 'TR claim "Armun Wastes 01 - Tirigan Camp"' },
    ['meralag'] = { prov = 'Morrowind', dist = 'Mournhold District', region = 'Orethan Fields', area = 'Meralag', why = 'TR claim "Orethan Heartlands 05 - Meralag"' },
    ['nafilenus viaduct'] = { prov = 'Cyrodiil', dist = 'Kingdom of Sutch', region = 'Brennan Bluffs', area = 'Nafilenus Viaduct' },
    ['rihad'] = { outdoor = true, prov = 'Hammerfell', dist = 'Republic of Rihad', region = 'Abecean Sea', area = 'Rihad', why = 'PT: Republic of Rihad' },
    ['dragonstar west'] = { outdoor = true, prov = 'Hammerfell', dist = 'Kingdom of Dragonstar', region = 'Druadach Highlands', area = 'Dragonstar West',
                            why = 'Dragonstar is split: the west half is Redguard (Hammerfell), the east half Nord (The Reach)' },
    ['heldorn'] = { outdoor = true, prov = 'Hammerfell', dist = 'Ra-Habi Company Charter', region = 'Dragonfields', area = 'Heldorn',
                    why = 'PT Settlements (High Rock): Ra-Habi Company Charter, capital Heldorn "in Hammerfell"' },
    ['undisclosed location'] = { prov = 'Morrowind', dist = 'Vvardenfell District', area = 'Undisclosed Location', why = 'Fons: a magical invitation' },
    -- developer / holding cells that have a normal looking name
    ['character stuff wonderland'] = { tech = true }, ['clutter warehouse - everything must go!'] = { tech = true },
    ['redoran interior'] = { tech = true }, ['redoran interior2'] = { tech = true }, ['npc containment'] = { tech = true },
    ['aaaa manor'] = { tech = true }, ['ashlander tent'] = { tech = true }, ['surane leoriane backup cell'] = { tech = true },
    ['firewatch ext merchants'] = { tech = true }, ['bjtl bitter fatleg'] = { tech = true }, ['bjtl bitterblade'] = { tech = true },
    ['wefm - sc: weapon'] = { tech = true }, ['ffrens depot'] = { tech = true }, ['old navy lighthouse'] = { tech = true }, ['solstheim'] = { tech = true },
    ['i4-306 (unassigned dwemer ruin)'] = { tech = true }, ['i3-376-ind'] = { tech = true },
}

-- ------------------------------------------------------------------------------------------- your own entries
-- scripts/questman/userGeo.lua (copy userGeo.example.lua): your places, settlements and region districts win over the
-- built-in ones; the world index rebuilds itself when that file changes.
do
    local ok, U = pcall(require, 'scripts.questman.userGeo')
    if ok and type(U) == 'table' then
        for k, v in pairs(type(U.places) == 'table' and U.places or {}) do
            if type(k) == 'string' and type(v) == 'table' then G.PLACE[k:lower()] = v end
        end
        for prov, t in pairs(type(U.settlements) == 'table' and U.settlements or {}) do
            if type(t) == 'table' then
                G.SETTLE[prov] = G.SETTLE[prov] or {}
                for n, d in pairs(t) do if type(n) == 'string' and type(d) == 'string' then G.SETTLE[prov][n:lower()] = d end end
            end
        end
        for prov, ds in pairs(type(U.regions) == 'table' and U.regions or {}) do
            if type(ds) == 'table' then
                G.REGION[prov] = G.REGION[prov] or {}
                for d, list in pairs(ds) do
                    if type(list) == 'table' then
                        -- a region named here leaves the districts it had before
                        for _, r in ipairs(list) do
                            for d2, l2 in pairs(G.REGION[prov]) do
                                for i = #l2, 1, -1 do if l2[i]:lower() == tostring(r):lower() and d2 ~= d then table.remove(l2, i) end end
                            end
                        end
                        G.REGION[prov][d] = G.REGION[prov][d] or {}
                        for _, r in ipairs(list) do table.insert(G.REGION[prov][d], tostring(r)) end
                    end
                end
            end
        end
        for k, v in pairs(type(U.regionProvince) == 'table' and U.regionProvince or {}) do G.REGION_PROVINCE[tostring(k):lower()] = v end
        for k, v in pairs(type(U.landscapes) == 'table' and U.landscapes or {}) do G.LAND[tostring(k):lower()] = v end
    end
end

-- ------------------------------------------------------------------------------------------- lookups
local function low(s) return s and s:lower() or nil end
local regionDistrict, regionCands = {}, {}       -- province -> lower region -> district / { districts }
for prov, ds in pairs(G.REGION) do
    regionDistrict[prov], regionCands[prov] = {}, {}
    for d, list in pairs(ds) do
        for _, r in ipairs(list) do
            local k = r:lower()
            local c = regionCands[prov][k]
            if not c then c = {}; regionCands[prov][k] = c end
            c[#c + 1] = d
        end
    end
    for k, c in pairs(regionCands[prov]) do
        table.sort(c)
        local first = G.REGION_FIRST[prov] and G.REGION_FIRST[prov][k]
        regionDistrict[prov][k] = first or c[1]
        if #c == 1 then regionCands[prov][k] = nil end
    end
end

-- landscape -> province, district (nil, nil for a landscape this table does not know)
function G.landDefault(land)
    local t = G.LAND[low(land or '')]
    if t then return t[1], t[2] end
    return nil, nil
end
-- province for a cell of landscape `land` in region `region`
function G.province(land, region)
    local p = G.REGION_PROVINCE[low(region or '')]
    if p then return p end
    return (G.landDefault(land))
end
-- district of a region: district, candidates (a list when the region lies in several districts), isSea
function G.regionDistrict(prov, region)
    local k = low(region or '')
    if G.SEA[k] then return nil, nil, true end
    local d = regionDistrict[prov] and regionDistrict[prov][k]
    return d, regionCands[prov] and regionCands[prov][k] or nil, false
end
local SUFFIX = { ' camp', ' plantation', ' outpost', ' ruin', ' ruins', ' spa', ' quarry', ' docks', ' estate' }
function G.settle(prov, name)
    local t = G.SETTLE[prov or '']
    if not t or not name then return nil end
    local k = name:lower()
    if t[k] then return t[k] end
    for _, s in ipairs(SUFFIX) do
        if #k > #s and k:sub(-#s) == s and t[k:sub(1, -#s - 1)] then return t[k:sub(1, -#s - 1)] end
    end
    return nil
end
-- override for a cell name: the full name, then the part before ", " / ": " (both levels: "A, B: C" -> "A, B", "A")
function G.place(name)
    if not name or name == '' then return nil end
    local k = name:lower():gsub('^%s+', ''):gsub('%s+$', '')
    local e = G.PLACE[k]
    if e then return e, k end
    local p = k:match('^(.-):%s') or k
    if p ~= k and G.PLACE[p] then return G.PLACE[p], p end
    local q = p:match('^(.-),') 
    if q and G.PLACE[q] then return G.PLACE[q], q end
    q = k:match('^(.-),')
    if q and G.PLACE[q] then return G.PLACE[q], q end
    return nil
end
-- the root branch a province hangs in
function G.rootOf(prov)
    local k = low(prov or '')
    return G.SELF_ROOT[k] or G.ROOT_OF[k] or G.TAMRIEL
end
function G.isSelfRoot(prov) return G.SELF_ROOT[low(prov or '')] ~= nil end
-- "Eastmarch Hold" -> "eastmarch", "Mournhold District" -> "mournhold", "Kingdom of Anvil" -> "anvil"
function G.base(d)
    local k = low(d or '')
    k = k:gsub(' district$', ''):gsub(' hold$', ''):gsub('^kingdom of ', ''):gsub('^republic of ', ''):gsub(' territory$', '')
    return k
end
return G
