-- barbershop.lua: port esx_barbershop untuk PS4, aktif selama mode Roleplay.
--   * 7 tempat cukur dengan ikon peta (sprite 71, warna 51) dan NPC tukang cukur (S_F_M_Fembarber). D-pad KANAN di depan NPC.
--   * Menu skin terbatas (rambut, warna, jenggot, alis, lipstik) -> bayar $5000. Batal / uang kurang: tampilan kembali.
--   * SINKRON: ROLEPLAY.setPakaian mengirim tampilan ke pemain lain lewat relay dan menyimpannya di database PC.
--   * Ikon pangkas rambut bawaan game disembunyikan supaya blip tidak dobel.
--   * Riasan lain dan anting dari esx_barbershop tidak ada di sistem skin roleplay.lua, jadi tidak ikut.

local N = Native

local HARGA          = 5000      -- Config.Price
local JARAK_AKSI     = 1.8
local JARAK_MUNCUL   = 110.0
local JARAK_HILANG   = 160.0
local MODEL_NPC      = "s_f_m_fembarber"
local SKENARIO       = "WORLD_HUMAN_STAND_IMPATIENT_UPRIGHT"

-- x, y, z = ikon peta (Config.Shops); nx, ny, nz, h = tempat NPC (lokasiCukur)
local TOKO = {
  { x = -814.3,  y = -183.8,  z = 36.6, nx = -813.99,  ny = -183.33,  nz = 36.70, h = 117.92 },
  { x = 136.8,   y = -1708.4, z = 28.3, nx = 136.79,   ny = -1708.34, nz = 28.50, h = 141.05 },
  { x = -1282.6, y = -1116.8, z = 6.0,  nx = -1282.52, ny = -1116.84, nz = 6.10,  h = 77.18 },
  { x = 1931.5,  y = 3729.7,  z = 31.8, nx = 1931.4,   ny = 3729.78,  nz = 31.89, h = 210.78 },
  { x = 1212.8,  y = -472.9,  z = 65.2, nx = 1212.8,   ny = -472.87,  nz = 65.20, h = 66.62 },
  { x = -32.9,   y = -152.3,  z = 56.1, nx = -32.52,   ny = -152.24,  nz = 56.08, h = 335.19 },
  { x = -278.1,  y = 6228.5,  z = 30.7, nx = -278.05,  ny = 6228.5,   nz = 30.70, h = 33.32 },
}

local KUNCI_CUKUR = { "hair_1", "hair_2", "hair_c1", "hair_c2", "beard", "brow", "lipstick" }

---------------------------------------------------------------- umum
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function me() return N.PLAYER_PED_ID() end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function lapor(s) native.notify(s) end
local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end
local function jarak3(ax, ay, az, bx, by, bz) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2) end

local function rupiah(n)
  local s = tostring(math.floor(n or 0)):reverse():gsub("(%d%d%d)", "%1."):reverse()
  return "$" .. (s:gsub("^%.", ""))
end

local function uangSaya() return (JOB and JOB.uang and JOB.uang()) or 0 end

local function teks(str, x, y, skala, r, g, b, kiri)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(r or 255, g or r or 255, b or r or 255, 255)
  N.SET_TEXT_CENTRE(not kiri)
  N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

BARBERSHOP = {}
local sibuk = false
function BARBERSHOP.terbuka() return sibuk end

---------------------------------------------------------------- NPC penjual (dibuat hanya saat pemain dekat)
local bufPed = native.alloc(4)

local function hapusNpc(t)
  if ada(t.ped) then
    N.SET_ENTITY_AS_MISSION_ENTITY(t.ped, true, true)
    native.poke(bufPed, "i32", t.ped)
    N.DELETE_PED(bufPed)
  end
  t.ped = nil
end

local function buatNpc(t)
  local model = native.joaat(MODEL_NPC)
  if not ya(N.IS_MODEL_IN_CDIMAGE(model)) then return end
  N.REQUEST_MODEL(model)
  local w = GetGameTimer()
  while not ya(N.HAS_MODEL_LOADED(model)) and GetGameTimer() - w < 5000 do Wait(0) end
  if not ya(N.HAS_MODEL_LOADED(model)) then return end
  local p = N.CREATE_PED(1, model, t.nx, t.ny, t.nz, t.h, false, false)   -- false = hanya ada di PS4 ini (lokal)
  N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
  if not ada(p) then return end
  N.SET_PED_COMBAT_ATTRIBUTES(p, 46, true)
  N.SET_PED_FLEE_ATTRIBUTES(p, 0, false)
  N.SET_BLOCKING_OF_NON_TEMPORARY_EVENTS(p, true)
  N.SET_ENTITY_AS_MISSION_ENTITY(p, true, true)
  N.SET_ENTITY_INVINCIBLE(p, true)
  N.FREEZE_ENTITY_POSITION(p, true)
  N.TASK_START_SCENARIO_IN_PLACE(p, SKENARIO, 0, true)
  t.ped = p
end

---------------------------------------------------------------- menu (gaya sama dengan toko_senjata.lua / job.lua)
local function gambarMenu(judul, label, sel)
  local n = #label
  N.DRAW_RECT(0.17, 0.5, 0.30, 0.1 + n * 0.05, 15, 15, 15, 210)
  teks(judul, 0.17, 0.5 - (0.1 + n * 0.05) / 2 + 0.008, 0.50, 255)
  for i, lb in ipairs(label) do
    local y = 0.5 - (n * 0.05) / 2 + (i - 1) * 0.05 + 0.02
    local pilih = i == sel
    if pilih then N.DRAW_RECT(0.17, y + 0.018, 0.29, 0.045, 240, 240, 240, 255) end
    teks(lb, 0.17, y, 0.36, pilih and 10 or 230)
  end
end

-- menu yang ditunggu: return nomor pilihan (X), 0 kalau batal (O) / sekarat / keluar roleplay
local function tanya(judul, label)
  local sel, buka = 1, GetGameTimer()
  while true do
    if not aktif() or sekarat() then return 0 end
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    if tekan(172) then sel = (sel - 2) % #label + 1 end
    if tekan(173) then sel = sel % #label + 1 end
    gambarMenu(judul, label, sel)
    if GetGameTimer() - buka > 200 then            -- tekanan X dari menu sebelumnya jangan ikut terhitung
      if tekan(202) then return 0 end
      if tekan(201) then return sel end
    end
    Wait(0)
  end
end

---------------------------------------------------------------- blip
local blips, blipCek = {}, 0
local bufBlip = native.alloc(4)      -- REMOVE_BLIP menerima POINTER ke handle blip

local function hapusBlip(b)
  if b and ya(N.DOES_BLIP_EXIST(b)) then
    native.poke(bufBlip, "i32", b)
    N.REMOVE_BLIP(bufBlip)
  end
  if b and BLIP_AMAN then BLIP_AMAN[b] = nil end
end

local function blipLengkap()
  if #blips < #TOKO then return false end
  for _, b in ipairs(blips) do
    if not ya(N.DOES_BLIP_EXIST(b)) then return false end
  end
  return true
end

local function pasangBlip()
  for _, b in ipairs(blips) do hapusBlip(b) end
  blips = {}
  for i, t in ipairs(TOKO) do
    local b = N.ADD_BLIP_FOR_COORD(t.x, t.y, t.z)
    N.SET_BLIP_SPRITE(b, 71)
    N.SET_BLIP_DISPLAY(b, 4)
    N.SET_BLIP_SCALE(b, 0.8)
    N.SET_BLIP_COLOUR(b, 51)
    N.SET_BLIP_AS_SHORT_RANGE(b, true)
    N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
    N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME("Barbershop")
    N.END_TEXT_COMMAND_SET_BLIP_NAME(b)
    if BLIP_AMAN then BLIP_AMAN[b] = true end
    blips[i] = b
  end
end

-- ikon pangkas rambut bawaan game (sprite 71 yang bukan milik skrip) disembunyikan supaya tidak dobel
local function sembunyikanBawaan()
  local b = N.GET_FIRST_BLIP_INFO_ID(71)
  local n = 0
  while b and b ~= 0 and ya(N.DOES_BLIP_EXIST(b)) and n < 200 do
    if not (BLIP_AMAN and BLIP_AMAN[b]) then
      N.SET_BLIP_DISPLAY(b, 0)
      N.SET_BLIP_ALPHA(b, 0)
    end
    b, n = N.GET_NEXT_BLIP_INFO_ID(71), n + 1
  end
end

CreateThread(function()
  while true do
    if aktif() then pcall(sembunyikanBawaan) end
    Wait(50)
  end
end)

---------------------------------------------------------------- alur cukur
local function cukur()
  local asli, v = ROLEPLAY.pakaian(), ROLEPLAY.pakaian()
  if not (asli and v) then lapor("Karakter belum siap") return end
  local lanjut = ROLEPLAY.menuPakaian(v, KUNCI_CUKUR, "BARBERSHOP",
    "Atas/bawah: pilih   Kiri/kanan: ubah   L1/R1: putar   X: lanjut   O: batal")
  if not lanjut or tanya("Setujui pembelian ini?  " .. rupiah(HARGA), { "Ya", "Tidak" }) ~= 1 then
    ROLEPLAY.setPakaian(asli, false)
    return
  end
  if uangSaya() < HARGA then
    ROLEPLAY.setPakaian(asli, false)
    lapor("uang tidak cukup\nCukur " .. rupiah(HARGA))
    return
  end
  JOB.kurangUang(HARGA)
  ROLEPLAY.setPakaian(v, true)
  lapor("Kamu membayar " .. rupiah(HARGA))
end

local function bukaCukur()
  if sibuk then return end
  if not (ROLEPLAY.siap and ROLEPLAY.siap() and ROLEPLAY.pakaian and ROLEPLAY.pakaian()) then lapor("Karakter belum siap") return end
  if ROLEPLAY.berseragam and ROLEPLAY.berseragam() then lapor("Lepas seragam kerja dulu\nduty OFF di ruang ganti") return end
  if ya(N.IS_PED_IN_ANY_VEHICLE(me(), false)) then lapor("Turun dari kendaraan dulu") return end
  sibuk = true
  local ok, err = pcall(cukur)
  if not ok then
    log("barbershop: galat: " .. tostring(err))
    N.RENDER_SCRIPT_CAMS(false, false, 0, true, true)
    N.FREEZE_ENTITY_POSITION(me(), false)
    ROLEPLAY.menuSkin = false
    lapor("Barbershop gagal dijalankan")
  end
  sibuk = false
end

---------------------------------------------------------------- loop utama
CreateThread(function()
  log("barbershop: script jalan")
  local bersih = true
  while true do
    local tunggu = 500
    if aktif() then
      bersih = false
      if not blipLengkap() and GetGameTimer() >= blipCek then
        blipCek = GetGameTimer() + 3000
        pasangBlip()
      end
      if not sibuk then
        local x, y, z = N.GET_ENTITY_COORDS(me(), true)
        local dekat
        local dibuat = false                           -- paling banyak satu NPC dibuat per putaran (hindari tersendat)
        for _, t in ipairs(TOKO) do
          local d = jarak3(x, y, z, t.nx, t.ny, t.nz + 1.0)
          if d < JARAK_MUNCUL then
            if not ada(t.ped) and not dibuat and GetGameTimer() >= (t.tunda or 0) then
              dibuat = true
              buatNpc(t)
              if not ada(t.ped) then t.tunda = GetGameTimer() + 8000 end
            end
          elseif d > JARAK_HILANG and t.ped then
            hapusNpc(t)
          end
          if d < JARAK_AKSI + 6.0 then tunggu = 0 end
          if d < JARAK_AKSI then dekat = t end
        end
        if dekat and not sekarat() then
          teks("D-pad KANAN: Potong rambut", 0.5, 0.90, 0.40, 255)
          if AKSI and AKSI.tekan() then CreateThread(bukaCukur) end
        end
      end
    elseif not bersih then
      bersih = true                                    -- keluar roleplay: NPC dihapus, ikon peta dilepas
      sibuk = false
      for _, t in ipairs(TOKO) do pcall(hapusNpc, t) end
      for _, b in ipairs(blips) do pcall(hapusBlip, b) end
      blips = {}
    end
    Wait(tunggu)
  end
end)
