-- questman Core: extUtil -- small helpers shared by the World add-ons (NPCs, Places, Unique Items).
local util = require('openmw.util')
local M = {}

M.GREEN = util.color.rgb(0.45, 0.85, 0.45)
M.LIME = util.color.rgb(0.70, 0.88, 0.45)
M.AMBER = util.color.rgb(0.95, 0.80, 0.40)
M.RED = util.color.rgb(0.90, 0.35, 0.30)
M.BLUE = util.color.rgb(0.45, 0.65, 1.00)
M.GOLD = util.color.rgb(0.98, 0.78, 0.30)
M.GRAY = util.color.rgb(0.62, 0.62, 0.62)

-- Split one tab separated line, keeping empty fields.
function M.split(line)
    local out, n, pos = {}, 0, 1
    while true do
        local t = line:find('\t', pos, true)
        n = n + 1
        if not t then out[n] = line:sub(pos); break end
        out[n] = line:sub(pos, t - 1)
        pos = t + 1
    end
    return out
end

-- Call fn(fields) for every non-empty line of a generated TSV block.
function M.eachLine(text, fn)
    if type(text) ~= 'string' then return end
    for line in text:gmatch('[^\r\n]+') do
        if line ~= '' then fn(M.split(line)) end
    end
end

-- require() that never throws: returns the module or nil.
function M.try(name)
    local ok, m = pcall(require, name)
    if ok and type(m) == 'table' then return m end
    return nil
end

function M.lower(s) return (s or ''):lower() end

-- The installed add-ons: every scripts/questman/ext/<name>.lua in the data folders (found through the VFS, so any
-- add-on works, not only a fixed list of names). Sorted, so both sides load them in the same order.
local KNOWN = { 'notes', 'progress_green', 'postponed', 'location', 'library', 'curated', 'landmass', 'checklist', 'npcs', 'places', 'treasures' }
function M.addonNames()
    local names, seen = {}, {}
    local ok = pcall(function()
        local vfs = require('openmw.vfs')
        for path in vfs.pathsWithPrefix('scripts/questman/ext/') do
            local n = path:lower():match('^scripts/questman/ext/([%w_%-]+)%.lua$')
            if n and not seen[n] then seen[n] = true; names[#names + 1] = n end
        end
    end)
    if not ok or #names == 0 then                 -- no VFS listing: try the names we know
        for _, n in ipairs(KNOWN) do if not seen[n] then seen[n] = true; names[#names + 1] = n end end
    end
    -- the old Landmass add-on was called checklist.lua; never load both
    if seen.landmass and seen.checklist then
        for i, n in ipairs(names) do if n == 'checklist' then table.remove(names, i); break end end
    end
    local rank = {}
    for i, n in ipairs(KNOWN) do rank[n] = i end
    table.sort(names, function(a, b)            -- the known add-ons in their usual tab order, any others after them
        local ra, rb = rank[a] or 1000, rank[b] or 1000
        if ra ~= rb then return ra < rb end
        return a < b
    end)
    return names
end

-- "Day 123" for a game time in seconds.
function M.day(t)
    return math.floor((t or 0) / 86400)
end

-- Cheap height estimate of a wrapped paragraph (same rule the Topics tab uses).
function M.paraH(text, W)
    local uiScroll = require('scripts.questman.uiScroll')
    return uiScroll.estimateTextHeight(text or '', W) + 2
end

function M.trunc(s, n)
    s = s or ''
    if #s <= n then return s end
    return s:sub(1, n - 3) .. '...'
end

return M
