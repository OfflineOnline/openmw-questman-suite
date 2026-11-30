-- Questman world index: a small TES3 plugin reader (.esm / .esp / .omwaddon) on top of any file handle that offers
-- read(n) and seek(whence, offset) -- openmw.vfs handles in the game, io handles in the tests.
-- Plain Lua 5.1, no bit library: OpenMW's sandbox does not promise one.
local byte, sub, find = string.byte, string.sub, string.find
local floor = math.floor

local M = {}

-- 4-character record / subrecord name -> number (compared as numbers: no string is created per subrecord)
function M.tag(s)
    local a, b, c, d = byte(s, 1, 4)
    return a + b * 256 + c * 65536 + d * 16777216
end

function M.u32(buf, i)
    local a, b, c, d = byte(buf, i, i + 3)
    return a + b * 256 + c * 65536 + d * 16777216
end
function M.i32(buf, i)
    local v = M.u32(buf, i)
    if v >= 2147483648 then v = v - 4294967296 end
    return v
end
function M.u16(buf, i)
    local a, b = byte(buf, i, i + 1)
    return a + b * 256
end
function M.f32(buf, i)
    local b1, b2, b3, b4 = byte(buf, i, i + 3)
    local sign = b4 >= 128 and -1 or 1
    local exp = (b4 % 128) * 2 + floor(b3 / 128)
    local mant = ((b3 % 128) * 256 + b2) * 256 + b1
    if exp == 0 then
        if mant == 0 then return 0 end
        return sign * mant * 2 ^ -149
    end
    if exp == 255 then return 0 end
    return sign * (1 + mant / 8388608) * 2 ^ (exp - 127)
end

-- cp1252 -> UTF-8 (the engine hands Lua UTF-8; plugins store Windows-1252 for English games)
local CP = { 0x20AC, 0x81, 0x201A, 0x192, 0x201E, 0x2026, 0x2020, 0x2021, 0x2C6, 0x2030, 0x160, 0x2039,
             0x152, 0x8D, 0x17D, 0x8F, 0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x2DC, 0x2122,
             0x161, 0x203A, 0x153, 0x9D, 0x17E, 0x178 }
local char = string.char
local conv = {}
for c = 128, 255 do
    local cp = c
    if c < 0xA0 then cp = CP[c - 0x80 + 1] end
    if cp < 0x800 then conv[char(c)] = char(0xC0 + floor(cp / 64), 0x80 + cp % 64)
    else conv[char(c)] = char(0xE0 + floor(cp / 4096), 0x80 + floor(cp / 64) % 64, 0x80 + cp % 64) end
end
function M.utf8(s)
    if find(s, '[\128-\255]') then return (s:gsub('[\128-\255]', conv)) end
    return s
end

-- the zero-terminated string stored in buf[i .. i+len-1]
function M.cstr(buf, i, len)
    if len <= 0 then return '' end
    local last = i + len - 1
    local z = find(buf, '\0', i, true)
    if z and z <= last then last = z - 1 end
    if last < i then return '' end
    return M.utf8(sub(buf, i, last))
end

-- ---- buffered reader ---------------------------------------------------------------------------------------------
local Reader = {}
Reader.__index = Reader

function M.reader(fh, chunk)
    return setmetatable({ fh = fh, buf = '', pos = 1, base = 0, chunk = chunk or 1048576, eof = false }, Reader)
end

-- make sure n bytes are buffered at self.pos; false when the file ends first
function Reader:fill(n)
    local have = #self.buf - self.pos + 1
    if have >= n then return true end
    if self.eof then return false end
    local rest = have > 0 and sub(self.buf, self.pos) or ''
    self.base = self.base + self.pos - 1
    local want = n - have
    if want < self.chunk then want = self.chunk end
    local s = self.fh:read(want)
    if not s or s == '' then
        self.eof = true
        self.buf, self.pos = rest, 1
        return #rest >= n
    end
    if #s < want then self.eof = true end
    self.buf, self.pos = rest .. s, 1
    return #self.buf >= n
end

function Reader:tell() return self.base + self.pos - 1 end

function Reader:skip(n)
    local have = #self.buf - self.pos + 1
    if n <= have then self.pos = self.pos + n; return end
    self:seekTo(self.base + self.pos - 1 + n)
end

function Reader:seekTo(off)
    self.fh:seek('set', off)
    self.base, self.buf, self.pos, self.eof = off, '', 1, false
end

M.Reader = Reader
return M
