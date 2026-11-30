-- Questman world index: builds the index in the background (player script, data side). Driven by Questman Core:
--   index.start(force)   look at the load order; rebuild when it changed (or when force)
--   index.frame(dt)      called every frame (also while paused) -- advances the build by a small time slice
-- The plugins are read through openmw.vfs (the game's own data folders, the same files the game loads), so this needs
-- no paths and no external tool. The result is cached in the player storage, keyed by the load order (file names +
-- sizes) and the lists in world/config.lua / userConfig.lua -- so it is built once, not on every load.
local core = require('openmw.core')
local vfs = require('openmw.vfs')
local ui = require('openmw.ui')
local I = require('openmw.interfaces')
local scan = require('scripts.questman.world.scan')
local W = require('scripts.questman.worldData')

local M = {}
local sec = W.storageSection
local l10n = core.l10n('QuestmanCore')

-- time per frame the build may use: small while you play, more while a menu has paused the game
local BUDGET_PLAY, BUDGET_MENU = 0.004, 0.020

local co, wantForce
local sliceEnd = 0
local lastWrite = 0
local count = 0
local quiet = false

local function now() return core.getRealTime() end
local function paused()
    local ok, m = pcall(function() return I.UI.getMode() end)
    return ok and m ~= nil
end

local function tick()
    count = count + 1
    if count % 32 == 0 and now() > sliceEnd then coroutine.yield() end
end

local function hash(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
    return h
end

-- A hash of the index code itself (scan.lua, esm.lua, config.lua, geo.lua and your userGeo.lua): an update of the suite that changes how the
-- index is built rebuilds it on the next load, even if nobody remembered to raise scan.VERSION.
local CODE_FILES = { 'scripts/questman/world/scan.lua', 'scripts/questman/world/esm.lua', 'scripts/questman/world/config.lua',
                     'scripts/questman/geo.lua', 'scripts/questman/usergeo.lua', 'scripts/questman/userGeo.lua' }
local function codeHash()
    local h = 5381
    for _, path in ipairs(CODE_FILES) do
        local ok, fh = pcall(vfs.open, path)
        if ok and fh then
            while true do
                local okR, chunk = pcall(fh.read, fh, 65536)
                if not okR or not chunk or chunk == '' then break end
                for i = 1, #chunk do h = (h * 33 + chunk:byte(i)) % 4294967296 end
                tick()
            end
            pcall(fh.close, fh)
        end
    end
    return h
end

local function config()
    local base = require('scripts.questman.world.config')
    local okU, user = pcall(require, 'scripts.questman.world.userConfig')
    if not okU or type(user) ~= 'table' then user = {} end
    local cfg = {}
    for _, k in ipairs({ 'landscapes', 'regions', 'renames', 'itemsInclude', 'itemsExclude', 'categories' }) do
        cfg[k] = (type(user[k]) == 'string' and (user[k] .. '\n') or '') .. (base[k] or '')
    end
    cfg.hostileFight = tonumber(user.hostileFight) or base.hostileFight or 90
    cfg.enabled = user.enabled ~= false
    cfg.check = user.check or base.check
    return cfg
end

local PLUGIN_EXT = { esm = true, esp = true, omwaddon = true, omwgame = true }

local function fileSize(name)
    local h = vfs.open(name)
    if not h then return nil end
    local ok, n = pcall(h.seek, h, 'end')
    pcall(h.close, h)
    return ok and n or nil
end

local RECORD_NAMES = { 'Weapon', 'Armor', 'Clothing', 'Book', 'Miscellaneous', 'Potion' }
local function nameOf(kind, id)
    local types = require('openmw.types')
    if kind == 'npc' then
        local r = types.NPC.record(id)
        return r and r.name
    end
    for _, t in ipairs(RECORD_NAMES) do
        local T = types[t]
        if T then
            local ok, r = pcall(T.record, id)
            if ok and r then return r.name end
        end
    end
    return nil
end

local function setProgress(f, phase, force)
    local t = now()
    if not force and t - lastWrite < 0.5 then return end
    lastWrite = t
    sec:set('progress', { running = true, f = f, phase = phase })
end

local function job(force)
    -- the load order as the game sees it
    local files, sizes, sig = {}, {}, {}
    for _, name in ipairs(core.contentFiles.list) do
        local ext = (name:match('%.([^%.]+)$') or ''):lower()
        if PLUGIN_EXT[ext] then
            local n = fileSize(name)
            files[#files + 1] = name
            sizes[#sizes + 1] = n or 0
            sig[#sig + 1] = name:lower() .. ':' .. tostring(n or -1)
        end
        tick()
    end
    local cfg = config()
    if cfg.enabled == false then                       -- switched off in userConfig.lua
        sec:set('progress', { off = true })
        return
    end
    local cfgText = table.concat({ cfg.landscapes, cfg.regions, cfg.renames, cfg.itemsInclude, cfg.itemsExclude, cfg.categories,
                                   tostring(cfg.hostileFight) }, '\1')
    local signature = ('v%d|%d|%d|%d|%s'):format(scan.VERSION, codeHash(), hash(cfgText), #files, tostring(hash(table.concat(sig, '\n'))))
    if not force and sec:get('sig') == signature then
        sec:set('progress', nil)
        return
    end
    if not quiet then ui.showMessage(l10n('index_start')) end
    setProgress(0, 'start', true)
    local t0 = now()
    local out = scan.run {
        plugins = files, sizes = sizes,
        open = function(name) return vfs.open(name) end,
        config = cfg, tick = tick, nameOf = nameOf,
        progress = function(f, phase) setProgress(f, phase) end,
    }
    local stamp = (sec:get('stamp') or 0) + 1
    sec:set('mods', out.mods)
    sec:set('npcs', out.npcs)
    sec:set('places', out.places)
    sec:set('items', out.items)
    sec:set('books', out.books)
    sec:set('landPlugins', out.landPlugins)
    sec:set('landRegions', out.landRegions)
    sec:set('sources', out.sources)
    sec:set('categories', out.categories)
    sec:set('questInfo', out.questInfo or '')   -- Questman Suite: per-quest faction / category (faction analysis)
    sec:set('factions', out.factions or '')
    sec:set('report', out.report)
    out.stats.seconds = math.floor((now() - t0) * 10 + 0.5) / 10
    sec:set('stats', out.stats)
    sec:set('sig', signature)
    sec:set('stamp', stamp)          -- last: readers rebuild when the stamp changes
    sec:set('progress', nil)
    print('[questman] world index built: ' .. out.report:match('^[^\n]*'))
    if not quiet then
        ui.showMessage(l10n('index_done', { npcs = out.stats.npcs, places = out.stats.places, items = out.stats.items, books = out.stats.books }))
    end
end

-- Start a check (and a rebuild when needed). force = rebuild even if nothing changed.
function M.start(force, silent)
    if co then wantForce = wantForce or force; return end
    quiet = silent == true
    co = coroutine.create(job)
    wantForce = force
end

function M.running() return co ~= nil end

function M.frame()
    if not co then return end
    sliceEnd = now() + (paused() and BUDGET_MENU or BUDGET_PLAY)
    local ok, err = coroutine.resume(co, wantForce)
    if not ok then
        print('[questman] world index failed: ' .. tostring(err))
        sec:set('progress', nil)
        co = nil
        return
    end
    if coroutine.status(co) == 'dead' then co = nil end
end

-- the report of the last build, line by line into openmw.log
function M.printReport()
    print('[questman] ---- world index report ----')
    for line in ((sec:get('report') or '(no index yet)') .. '\n'):gmatch('([^\n]*)\n') do print('[questman] ' .. line) end
end

return M
