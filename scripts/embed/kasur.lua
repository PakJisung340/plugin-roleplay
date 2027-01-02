-- kasur.lua: dekat kasur rumah sakit, D-pad KANAN untuk berbaring di atasnya; tekan lagi untuk bangun.
-- Animasinya dikirim lewat jalur emote (gerak.lua), jadi pemain lain juga melihatnya.
local N = Native

local EMOTE_KASUR = "kasurrs"     -- didefinisikan di lucky_menu.lua
local JARAK       = 1.8           -- jarak maksimal dari tengah kasur
local TINGGI      = 1.40          -- tinggi badan di atas titik bawah kasur: NAIKKAN kalau tenggelam, turunkan kalau melayang
local PUTAR       = 180.0         -- arah badan terhadap kasur: ganti 0.0 kalau kepala terbalik (di ujung kaki)

local MODEL_KASUR = { "v_med_bed1", "v_med_bed2", "v_med_emptybed", "v_med_cor_emblmtable" }
-- kasur yang bagian dari bangunan (bukan objek, petunjuk tidak muncul): isi koordinat PERMUKAAN-nya di sini
local TITIK_MANUAL = {
  -- { x = 0.0, y = 0.0, z = 0.0, h = 0.0 },
}

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function me() return N.PLAYER_PED_ID() end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end

local function teks(str)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(0.42, 0.42)
  N.SET_TEXT_COLOUR(255, 255, 255, 255)
  N.SET_TEXT_CENTRE(true)
  N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(0.5, 0.88)
end

-- mengembalikan posisi berbaring { x, y, z, h } untuk kasur terdekat, atau nil
local function cariKasur()
  local x, y, z = N.GET_ENTITY_COORDS(me(), true)
  local hasil, dekat = nil, JARAK
  for _, nama in ipairs(MODEL_KASUR) do
    local o = N.GET_CLOSEST_OBJECT_OF_TYPE(x, y, z, JARAK, native.joaat(nama), false, false, false)
    if o and o ~= 0 then
      local ox, oy, oz = N.GET_ENTITY_COORDS(o, true)
      local d = math.sqrt((ox - x) ^ 2 + (oy - y) ^ 2)
      if d <= dekat and math.abs(oz - z) < 2.0 then
        hasil, dekat = { x = ox, y = oy, z = oz + TINGGI, h = (N.GET_ENTITY_HEADING(o) + PUTAR) % 360.0 }, d
      end
    end
  end
  for _, t in ipairs(TITIK_MANUAL) do
    local d = math.sqrt((t.x - x) ^ 2 + (t.y - y) ^ 2)
    if d <= dekat and math.abs(t.z - z) < 2.0 then
      hasil, dekat = { x = t.x, y = t.y, z = t.z + 1.0, h = t.h }, d
    end
  end
  return hasil
end

local asal = nil          -- posisi sebelum berbaring; nil = tidak sedang berbaring
local mulaiAt = 0
local cekAnimAt = 0

local function bangun()
  local a = asal
  asal = nil
  local ped = me()
  N.FREEZE_ENTITY_POSITION(ped, false)
  -- sekarat / server mati: posisi dan animasi diurus sistem lain
  if sekarat() or not aktif() then return end
  if LUCKY_MENU.emote() == EMOTE_KASUR then LUCKY_MENU.hentikan() end
  N.SET_ENTITY_COORDS_NO_OFFSET(ped, a.x, a.y, a.z, false, false, false)
end

local function berbaring(k)
  local ped = me()
  local x, y, z = N.GET_ENTITY_COORDS(ped, true)
  LUCKY_MENU.mainkan(EMOTE_KASUR)
  if LUCKY_MENU.emote() ~= EMOTE_KASUR then return end     -- animasi gagal dimuat
  asal = { x = x, y = y, z = z }
  mulaiAt = GetGameTimer()
  N.FREEZE_ENTITY_POSITION(ped, true)
  N.SET_ENTITY_COORDS_NO_OFFSET(ped, k.x, k.y, k.z, false, false, false)
  N.SET_ENTITY_HEADING(ped, k.h)
end

CreateThread(function()
  local kasur, cekAt = nil, 0
  while true do
    local tunggu = 0
    if asal then
      if not aktif() or sekarat() or (GetGameTimer() - mulaiAt > 500 and LUCKY_MENU.emote() ~= EMOTE_KASUR) then
        bangun()                               -- dihentikan dari menu / stik / sekarat
      else
        -- animasi terhapus tugas lain (badan jadi berdiri): putar lagi
        if GetGameTimer() - cekAnimAt > 300 then
          cekAnimAt = GetGameTimer()
          local def = LUCKY_MENU.def(EMOTE_KASUR)
          if not ya(N.IS_ENTITY_PLAYING_ANIM(me(), def[1], def[2], 3)) then LUCKY_MENU.ulangi(me(), def) end
        end
        teks("[D-pad Kanan] Bangun")
        if AKSI.tekan() then bangun() end
      end
    elseif aktif() and not sekarat() and ya(N.IS_PED_ON_FOOT(me())) then
      if GetGameTimer() - cekAt > 300 then cekAt, kasur = GetGameTimer(), cariKasur() end
      if kasur then
        teks("[D-pad Kanan] Berbaring")
        if AKSI.tekan() then berbaring(kasur) end
      else
        tunggu = 300
      end
    else
      kasur, tunggu = nil, 300
    end
    Wait(tunggu)
  end
end)
