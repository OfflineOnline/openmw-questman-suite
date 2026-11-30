-- questman Notes: pure data model (no OpenMW dependencies, unit testable).
-- The state lives in the SAVE GAME (like TodoNotes does): the data side returns serialize(state) from onSave and
-- hands the saved table back to fill(state, data) in onLoad. fill() mutates the table IN PLACE so every
-- reference the UI side holds stays valid after a load.
local S = {}
S.VERSION = 3
S.MAX_NOTES = 500
S.MAX_TEXT = 6000
S.MAX_RECENT = 12
S.CATS = { 'trainer', 'place', 'npc', 'quest', 'item', 'other' }
S.POSITIONS = { 'tr', 'r', 'br', 'bl', 'tl' }
local CAT_OK = {}
for _, c in ipairs(S.CATS) do CAT_OK[c] = true end
local POS_OK = {}
for _, p in ipairs(S.POSITIONS) do POS_OK[p] = true end

-- at most n bytes of s; a multi-byte UTF-8 character that would be cut in half is dropped as a whole
local function clip(s, n)
    s = tostring(s or '')
    local head = s:sub(1, n)
    if #head == #s then return s end
    local tail = head:match('[\192-\255][\128-\191]*$')        -- the last character started in `head`
    if tail then
        local lead = tail:byte(1)
        local len = lead >= 240 and 4 or lead >= 224 and 3 or 2
        if #tail < len then head = head:sub(1, #head - #tail) end
    end
    return head
end

local function defaultHud()
    return { on = true, pos = 'tr', size = 16, width = 300, bg = true, hideDone = true, quests = true }
end

function S.new()
    return { notes = {}, nextId = 1, collapsed = {}, selected = nil, lastCat = 'trainer', hud = defaultHud(), qhud = {}, recent = {} }
end

local function clear(t) for k in pairs(t) do t[k] = nil end end

local function clamp(v, lo, hi, def)
    v = tonumber(v)
    if not v then return def end
    return math.max(lo, math.min(hi, v))
end

-- One raw note (from a save or from the old persistent storage) -> clean note, or nil.
function S.cleanNote(n)
    if type(n) ~= 'table' then return nil end
    return {
        id = tonumber(n.id) or 0,
        title = clip(n.title, 120), cat = CAT_OK[n.cat] and n.cat or 'other', skill = clip(n.skill, 40),
        where = clip(n.where, 200), text = clip(n.text, S.MAX_TEXT), auto = n.auto == true,
        pinned = n.pinned == true, done = n.done == true,
    }
end

-- Replace the content of `st` with saved data (nil / garbage -> empty state). In place.
function S.fill(st, data)
    clear(st.notes); clear(st.collapsed)
    st.qhud = st.qhud or {}; clear(st.qhud)
    st.recent = st.recent or {}; clear(st.recent)
    st.nextId, st.selected, st.lastCat = 1, nil, 'trainer'
    st.hud = defaultHud()
    if type(data) ~= 'table' then return st end
    local seen = {}
    if type(data.notes) == 'table' then
        for _, raw in ipairs(data.notes) do
            if #st.notes >= S.MAX_NOTES then break end
            local n = S.cleanNote(raw)
            if n then
                if n.id < 1 or seen[n.id] then n.id = 0 end   -- repaired below
                if n.id > 0 then seen[n.id] = true; if n.id >= st.nextId then st.nextId = n.id + 1 end end
                st.notes[#st.notes + 1] = n
            end
        end
        for _, n in ipairs(st.notes) do   -- give repaired notes fresh ids
            if n.id == 0 then n.id = st.nextId; st.nextId = st.nextId + 1 end
        end
    end
    if type(data.collapsed) == 'table' then
        for _, c in ipairs(S.CATS) do if data.collapsed[c] == true then st.collapsed[c] = true end end
        if data.collapsed.pquests == true then st.collapsed.pquests = true end
    end
    if type(data.qhud) == 'table' then
        for id, v in pairs(data.qhud) do if v == true and type(id) == 'string' then st.qhud[id] = true end end
    end
    for _, n in ipairs(st.notes) do if n.id == data.selected then st.selected = n.id end end
    if CAT_OK[data.lastCat] then st.lastCat = data.lastCat end
    if type(data.recent) == 'table' then
        for _, r in ipairs(data.recent) do
            if #st.recent >= S.MAX_RECENT then break end
            if type(r) == 'table' and type(r.id) == 'string' and r.id ~= '' then
                st.recent[#st.recent + 1] = { id = r.id, name = clip(r.name, 80), where = clip(r.where, 200) }
            end
        end
    end
    local h = type(data.hud) == 'table' and data.hud or {}
    st.hud.on = h.on ~= false
    st.hud.pos = POS_OK[h.pos] and h.pos or 'tr'
    st.hud.size = clamp(h.size, 12, 28, 16)
    st.hud.width = clamp(h.width, 160, 700, 300)
    st.hud.bg = h.bg ~= false
    st.hud.hideDone = h.hideDone ~= false
    st.hud.quests = h.quests ~= false
    return st
end

-- Plain table for onSave (numbers, strings, booleans, tables only).
function S.serialize(st)
    local out = { version = S.VERSION, nextId = st.nextId, selected = st.selected, lastCat = st.lastCat,
                  collapsed = {}, notes = {}, hud = {}, qhud = {}, recent = {} }
    for k, v in pairs(st.collapsed) do if v then out.collapsed[k] = true end end
    for i, n in ipairs(st.notes) do
        out.notes[i] = { id = n.id, title = n.title, cat = n.cat, skill = n.skill, where = n.where, text = n.text,
                         auto = n.auto, pinned = n.pinned, done = n.done }
    end
    for k, v in pairs(st.hud) do out.hud[k] = v end
    for id, v in pairs(st.qhud or {}) do if v then out.qhud[id] = true end end
    for i, r in ipairs(st.recent or {}) do out.recent[i] = { id = r.id, name = r.name, where = r.where } end
    return out
end

-- Notes written by the old versions (persistent storage section, shared by all saves): list of raw notes.
function S.importLegacy(st, rawNotes)
    if type(rawNotes) ~= 'table' then return 0 end
    local added = 0
    for _, raw in ipairs(rawNotes) do
        if #st.notes >= S.MAX_NOTES then break end
        local n = S.cleanNote(raw)
        if n then
            n.id = st.nextId; st.nextId = st.nextId + 1
            st.notes[#st.notes + 1] = n
            added = added + 1
        end
    end
    return added
end

-- Remember somebody you just talked to (newest first, no duplicates, capped).
function S.contact(st, id, name, where)
    if type(id) ~= 'string' or id == '' then return end
    st.recent = st.recent or {}
    for i, r in ipairs(st.recent) do
        if r.id == id then table.remove(st.recent, i); break end
    end
    table.insert(st.recent, 1, { id = id, name = clip(name or '', 80) ~= '' and clip(name, 80) or id, where = clip(where or '', 200) })
    while #st.recent > S.MAX_RECENT do table.remove(st.recent) end
end

function S.find(st, id)
    for i, n in ipairs(st.notes) do if n.id == id then return n, i end end
end

-- Notes that belong on the HUD.
function S.hudNotes(st)
    local out = {}
    for _, n in ipairs(st.notes) do
        if n.pinned and not (n.done and st.hud.hideDone) then out[#out + 1] = n end
    end
    return out
end

return S
