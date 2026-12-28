--[[
  watermark.lua (Velora) -- watermark teks pelangi di pojok kanan atas

  Mengikuti pola script yang terbukti jalan (joget_sadbor.lua):
    1. Tidak pakai Citizen.CreateThread / loop Wait. Velora memanggil
       fungsi GLOBAL onFrame() setiap frame, jadi menggambar cukup di situ.
    2. Semua native dipanggil lewat ncall (pcall + fallback ke _G).
    3. END_TEXT_COMMAND_DISPLAY_TEXT dipanggil dengan 3 argumen (x, y, 0).
]]

-- ============================================================
--  SAFE NATIVE ACCESS
-- ============================================================
local unpack = table.unpack or unpack
local missing = {}
local lastNativeErr = nil

local function lookup(name)
    local nat = _G.Native
    local f = nat and nat[name]
    if f == nil then f = _G[name] end
    return f
end

local function ncall(name, ...)
    local f = lookup(name)
    if not f then
        missing[name] = true
        return nil
    end
    local packed = { pcall(f, ...) }
    if not packed[1] then
        lastNativeErr = name .. ": " .. tostring(packed[2])
        return nil
    end
    return unpack(packed, 2)
end

-- N.NAMA_NATIVE(...) == ncall("NAMA_NATIVE", ...)
local N = setmetatable({}, {
    __index = function(t, name)
        local fn = function(...) return ncall(name, ...) end
        rawset(t, name, fn)
        return fn
    end,
})

-- ============================================================
--  KONFIGURASI
-- ============================================================
local servername = "JISUNG PATCH"
local offset     = { x = 0.900, y = 0.050 }
local rgb        = { r = 200, g = 200, b = 200 }
local alpha      = 255
local scale      = 0.5
local font       = 2
local bringontherainbows = true

local DEBUG = false   -- true = tampilkan overlay kuning kalau ada native yang hilang/error

-- ============================================================
--  HELPER
-- ============================================================
local function RGBRainbow(frequency)
    local curtime = (N.GET_GAME_TIMER() or 0) / 1000
    return {
        r = math.floor(math.sin(curtime * frequency + 0) * 127 + 128),
        g = math.floor(math.sin(curtime * frequency + 2) * 127 + 128),
        b = math.floor(math.sin(curtime * frequency + 4) * 127 + 128),
    }
end

local function drawWatermark()
    if bringontherainbows then
        rgb = RGBRainbow(1)
    end

    N.SET_TEXT_FONT(font)
    N.SET_TEXT_SCALE(0.0, scale)
    N.SET_TEXT_COLOUR(rgb.r, rgb.g, rgb.b, alpha)
    N.SET_TEXT_WRAP(0.0, 1.0)
    N.SET_TEXT_DROPSHADOW(2, 2, 0, 0, 0)
    N.SET_TEXT_EDGE(1, 0, 0, 0, 205)
    N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
    N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(servername)
    N.END_TEXT_COMMAND_DISPLAY_TEXT(offset.x, offset.y, 0)
end

local function drawDebug()
    local txt = "[WATERMARK]"
    local miss = {}
    for name in pairs(missing) do
        miss[#miss + 1] = name
        if #miss >= 3 then break end
    end
    if #miss > 0 then txt = txt .. "  MISSING: " .. table.concat(miss, ",") end
    if lastNativeErr then txt = txt .. "  NERR: " .. lastNativeErr:sub(1, 60) end

    N.SET_TEXT_FONT(4)
    N.SET_TEXT_SCALE(0.0, 0.3)
    N.SET_TEXT_COLOUR(255, 230, 0, 255)
    N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
    N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(txt)
    N.END_TEXT_COMMAND_DISPLAY_TEXT(0.01, 0.01, 0)
end

-- ============================================================
--  HOOK YANG DIPANGGIL VELORA (global)
-- ============================================================
local prevOnFrame = onFrame
function onFrame()
    if prevOnFrame then prevOnFrame() end      -- rantai onFrame script lain (Jisung Script / Jisung Menu)
    if not (ROLEPLAY and ROLEPLAY.aktif and ROLEPLAY.aktif()) then return end   -- hanya di sesi Roleplay
    pcall(drawWatermark)
    if DEBUG then pcall(drawDebug) end
end

local prevOnShutdown = onShutdown
function onShutdown()
    if prevOnShutdown then prevOnShutdown() end
end

-- Peta dibuka penuh (tanpa kabut), seperti setelah tamat. Diulang berkala karena game bisa mengembalikannya.
CreateThread(function()
    while true do
        if ROLEPLAY and ROLEPLAY.aktif and ROLEPLAY.aktif() then N.SET_MINIMAP_HIDE_FOW(true) end
        Wait(2000)
    end
end)
