-- sewa_sepeda.lua: sewa sepeda (port rjm_bikerental, aslinya FiveM + ESX).
-- Berdiri di marker, tekan D-pad KANAN: pilih sepeda. Kembalikan: naik sepeda sewaanmu ke titik sewa, D-pad KANAN (uang kembali 50%).
-- Sinkron: sepeda didaftarkan lewat DUNIA.daftarDinas() (mobil_dunia.lua), jadi terlihat semua pemain, juga saat diparkir.
-- Dimuat setelah job.lua (memakai JOB, AKSI, BLIP_AMAN) dan mobil_dunia.lua.

local N = Native

local TITIK_SEWA = {
  { x = -1043.27808, y = -2728.91479, z = 19.5375767 },
  { x = -736.2414,   y = -1304.77576, z = 4.423563 },
}
local SEPEDA = {   -- { model, nama, harga } (sama dengan config.lua aslinya)
  { "bmx", "BMX", 45 }, { "cruiser", "Cruiser", 25 }, { "scorcher", "Scorcher", 80 },
  { "fixter", "Fixter", 50 }, { "tribike", "Tribike", 60 },
}
local JARAK_GAMBAR, JARAK_PAKAI = 50.0, 1.5
local BLIP_SPRITE, BLIP_WARNA = 226, 2

SEWA = {}
local sewa            -- { v, harga } sepeda yang sedang kusewa
local menu            -- { sel }
local sibuk = false
local blips = {}
local bufHapus = native.alloc(4)

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function me() return N.PLAYER_PED_ID() end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function lapor(s) native.notify(s) end

function SEWA.terbuka() return menu ~= nil end

-- supaya sapuan mobil kosong di roleplay.lua tidak menghapus sepeda sewaan saat pemain turun
do
  local lama = JOB.kendaraanDinas
  function JOB.kendaraanDinas()
    local t = lama and lama() or {}
    if sewa and ada(sewa.v) then t[#t + 1] = sewa.v end
    return t
  end
end

local function teks(str, x, y, skala)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(255, 255, 255, 255)
  N.SET_TEXT_CENTRE(true)
  N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

local function hapusSepeda()
  if sewa and ada(sewa.v) then
    if DUNIA and DUNIA.lepasEntitas then DUNIA.lepasEntitas(sewa.v) end   -- hilang juga di layar pemain lain
    N.SET_ENTITY_AS_MISSION_ENTITY(sewa.v, true, true)
    native.poke(bufHapus, "i32", sewa.v)
    N.DELETE_VEHICLE(bufHapus)
  end
  sewa = nil
end

local function ambil(s)
  if sibuk then return end
  sibuk = true
  local ok, e = pcall(function()
    if JOB.uang() < s[3] then lapor("uang tidak cukup ($" .. s[3] .. ")"); return end
    local model = native.joaat(s[1])
    if not ya(N.IS_MODEL_IN_CDIMAGE(model)) then lapor("sepeda tidak tersedia"); return end
    N.REQUEST_MODEL(model)
    local t = GetGameTimer()
    while not ya(N.HAS_MODEL_LOADED(model)) and GetGameTimer() - t < 5000 do Wait(0) end
    if not ya(N.HAS_MODEL_LOADED(model)) then lapor("sepeda gagal dimuat"); return end
    local ped = me()
    local x, y, z = N.GET_ENTITY_COORDS(ped, true)
    local v = N.CREATE_VEHICLE(model, x, y, z, N.GET_ENTITY_HEADING(ped), false, false, false)
    N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
    if not ada(v) then lapor("sepeda gagal dibuat"); return end
    hapusSepeda()                                   -- satu sewaan per pemain: sepeda lama ditarik
    N.SET_ENTITY_AS_MISSION_ENTITY(v, true, true)
    N.SET_VEHICLE_ON_GROUND_PROPERLY(v, 5.0)
    N.SET_PED_INTO_VEHICLE(ped, v, -1)
    JOB.kurangUang(s[3])
    sewa = { v = v, harga = s[3] }
    if DUNIA and DUNIA.daftarDinas then
      local milik = sewa
      pcall(DUNIA.daftarDinas, v, { ganti = function(baru) milik.v = baru end })
    end
    lapor("kamu menyewa " .. s[2] .. "\n-$" .. s[3])
  end)
  sibuk = false
  if not ok and type(log) == "function" then pcall(log, "sewa_sepeda: " .. tostring(e)) end
end

local function kembalikan()
  if not sewa then return end
  local uang = sewa.harga // 2
  hapusSepeda()
  JOB.tambahUang(uang)
  lapor("sepeda dikembalikan\n+$" .. uang)
end

local function jalankanMenu()
  N.DISABLE_ALL_CONTROL_ACTIONS(0)
  local n = #SEPEDA
  if tekan(172) then menu.sel = (menu.sel - 2) % n + 1 end
  if tekan(173) then menu.sel = menu.sel % n + 1 end
  local tinggi = 0.1 + n * 0.05
  N.DRAW_RECT(0.17, 0.5, 0.28, tinggi, 15, 15, 15, 210)
  teks("SEWA SEPEDA", 0.17, 0.5 - tinggi / 2 + 0.008, 0.55)
  for i, s in ipairs(SEPEDA) do
    local y = 0.5 - (n * 0.05) / 2 + (i - 1) * 0.05 + 0.02
    if i == menu.sel then N.DRAW_RECT(0.17, y + 0.018, 0.27, 0.045, 25, 140, 25, 255) end
    teks(s[2] .. "  $" .. s[3], 0.17, y, 0.38)
  end
  if tekan(202) then menu = nil
  elseif tekan(201) then
    local s = SEPEDA[menu.sel]
    menu = nil
    CreateThread(function() ambil(s) end)
  end
end

local function hapusBlips()
  for _, b in ipairs(blips) do
    if ya(N.DOES_BLIP_EXIST(b)) then
      native.poke(bufHapus, "i32", b)
      N.REMOVE_BLIP(bufHapus)
    end
    BLIP_AMAN[b] = nil
  end
  blips = {}
end

local function pasangBlips()
  hapusBlips()
  for _, p in ipairs(TITIK_SEWA) do
    local b = N.ADD_BLIP_FOR_COORD(p.x, p.y, p.z)
    N.SET_BLIP_SPRITE(b, BLIP_SPRITE)
    N.SET_BLIP_DISPLAY(b, 2)
    N.SET_BLIP_COLOUR(b, BLIP_WARNA)
    N.SET_BLIP_AS_SHORT_RANGE(b, false)
    N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
    N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME("Sewa Sepeda")
    N.END_TEXT_COMMAND_SET_BLIP_NAME(b)
    BLIP_AMAN[b] = true
    blips[#blips + 1] = b
  end
end

CreateThread(function()
  local blipCek = 0
  while true do
    if aktif() then
      if GetGameTimer() >= blipCek then          -- dipasang ulang kalau hilang
        blipCek = GetGameTimer() + 3000
        if #blips == 0 or not ya(N.DOES_BLIP_EXIST(blips[1])) then pasangBlips() end
      end
      local ped = me()
      local x, y, z = N.GET_ENTITY_COORDS(ped, true)
      local dekat = false
      for _, p in ipairs(TITIK_SEWA) do
        local jr = math.sqrt((x - p.x) ^ 2 + (y - p.y) ^ 2 + (z - p.z) ^ 2)
        if jr < JARAK_GAMBAR then
          N.DRAW_MARKER(38, p.x, p.y, p.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.5, 0.5, 0.5, 25, 255, 25, 150,
            false, true, 2, false, nil, nil, false)
          if jr < JARAK_PAKAI then dekat = true end
        end
      end
      if KEMATIAN and KEMATIAN.sekarat then menu = nil end
      if menu then
        if dekat then jalankanMenu() else menu = nil end
      elseif dekat and not sibuk then
        if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then
          if sewa and N.GET_VEHICLE_PED_IS_IN(ped, false) == sewa.v then
            teks("[D-pad Kanan] Kembalikan sepeda", 0.5, 0.9, 0.42)
            if AKSI.tekan() then kembalikan() end
          end
        else
          teks("[D-pad Kanan] Sewa sepeda", 0.5, 0.9, 0.42)
          if AKSI.tekan() then menu = { sel = 1 } end
        end
      end
    elseif #blips > 0 or sewa then               -- keluar dari Roleplay: bersihkan
      menu = nil
      hapusSepeda()
      hapusBlips()
    end
    Wait(0)
  end
end)
