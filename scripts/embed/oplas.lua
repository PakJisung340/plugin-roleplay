-- oplas.lua: port esx_plasticsurgery (HumanTree92 / Velociti Entertainment, GPL-3.0) untuk PS4.
--   * Titik operasi plastik di Pillbox (Config.Locations). D-pad KANAN di lingkaran, atau KOTAK pada Tiket Oplas di inventory.
--   * Butuh 1 item "tiketoplas". Dibeli di Warung hanya kalau tidak ada Medis yang duty; kalau ada, diminta ke Medis.
--   * Beda dengan aslinya: tiket baru terpakai saat hasil DISIMPAN (batal = tiket tidak hilang), tanpa biaya tambahan.

local N = Native

local TITIK_OP   = { x = 327.01, y = -581.78, z = 43.32 }
local JARAK_AKSI = 1.8
local KUNCI_OPLAS = { "face", "face2", "mix", "skin", "eye", "hair_1", "hair_2", "hair_c1", "hair_c2",
                      "brow", "beard", "age", "lipstick" }

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function me() return N.PLAYER_PED_ID() end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function lapor(s) native.notify(s) end

local function jarak()
  local x, y, z = N.GET_ENTITY_COORDS(me(), true)
  return math.sqrt((x - TITIK_OP.x) ^ 2 + (y - TITIK_OP.y) ^ 2 + (z - TITIK_OP.z) ^ 2)
end

local function teks(str)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(0.40, 0.40)
  N.SET_TEXT_COLOUR(255, 255, 255, 255)
  N.SET_TEXT_CENTRE(true)
  N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(0.5, 0.90)
end

OPLAS = {}
local sibuk = false
function OPLAS.terbuka() return sibuk end

local function operasi()
  local asli, v = ROLEPLAY.pakaian(), ROLEPLAY.pakaian()
  if not (asli and v) then lapor("Karakter belum siap"); return end
  local simpan = ROLEPLAY.menuPakaian(v, KUNCI_OPLAS, "OPERASI PLASTIK",
    "Atas/bawah: pilih   Kiri/kanan: ubah   L1/R1: putar   X: simpan (tiket terpakai)   O: batal")
  if simpan and not sekarat() and INVENTORY.kurang("tiketoplas", 1) then
    ROLEPLAY.setPakaian(v, true)
    lapor("Operasi plastik selesai")
  else
    ROLEPLAY.setPakaian(asli, false)
  end
end

-- true = menu operasi dibuka
function OPLAS.buka()
  if sibuk or not aktif() or sekarat() then return false end
  if jarak() > JARAK_AKSI then lapor("pakai tiket ini di meja\noperasi plastik Pillbox"); return false end
  if not (INVENTORY and INVENTORY.jumlah("tiketoplas") >= 1) then lapor("Kamu Tidak Memiliki Tiket"); return false end
  if ROLEPLAY.berseragam and ROLEPLAY.berseragam() then lapor("Lepas seragam kerja dulu\nduty OFF di ruang ganti"); return false end
  if ya(N.IS_PED_IN_ANY_VEHICLE(me(), false)) then lapor("Turun dari kendaraan dulu"); return false end
  sibuk = true
  CreateThread(function()
    local ok, err = pcall(operasi)
    if not ok then
      log("oplas: galat: " .. tostring(err))
      N.RENDER_SCRIPT_CAMS(false, false, 0, true, true)
      N.FREEZE_ENTITY_POSITION(me(), false)
      ROLEPLAY.menuSkin = false
    end
    sibuk = false
  end)
  return true
end

CreateThread(function()
  while true do
    local tunggu = 500
    if aktif() and not sibuk then
      local d = jarak()
      if d < 30.0 then
        tunggu = 0
        N.DRAW_MARKER(24, TITIK_OP.x, TITIK_OP.y, TITIK_OP.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 0.7,
          255, 255, 255, 100, false, true, 2, false, nil, nil, false)
        if d < JARAK_AKSI and not sekarat() then
          teks("D-pad KANAN: Operasi plastik (Tiket Oplas)")
          if AKSI and AKSI.tekan() then OPLAS.buka() end
        end
      end
    end
    Wait(tunggu)
  end
end)
