-- fishing.lua: port esx_fishing untuk PS4. Mancing di perairan mana saja, hasil ikan Indonesia (acak) untuk dijual di Fish Market.
-- Pancing + Umpan dibeli di Warung Umum (job.lua). Mulai: pakai Pancing (buka pancingan), lalu pakai Umpan
-- (pasang umpan = lempar). Tanpa umpan tidak bisa mancing. Satu lemparan = 1 umpan.

local N = Native

-- { kode inventory, nama, harga jual, peluang dari 100 }
local IKAN = {
  { "mujair", "Mujair", 250, 14 },
  { "nila", "Nila", 300, 13 },
  { "lele", "Ikan Lele", 300, 12 },
  { "kembung", "Kembung", 350, 10 },
  { "bandeng", "Bandeng", 400, 9 },
  { "ikanmas", "Ikan Mas", 450, 9 },
  { "patin", "Patin", 500, 8 },
  { "tongkol", "Tongkol", 600, 7 },
  { "pompano", "Bawal Bintang", 700, 6 },
  { "gurame", "Gurame", 900, 5 },
  { "tenggiri", "Tenggiri", 1200, 3 },
  { "kakapmerah", "Kakap Merah", 1500, 3 },
  { "kerapu", "Kerapu", 2500, 1 },
}
local TUNGGU_MS   = 12000      -- lama menunggu ikan menggigit
local TARIK_MS    = 20000      -- batas waktu menekan X setelah menggigit
local PERIODE_MS  = 4400       -- satu putaran bar naik + turun
local BATAS       = 0.90       -- tekan X saat bar >= 90% (hijau)
-- animasi saja (bukan skenario): joran di tangan dipasang senjata.lua, jadi pemain lain juga melihatnya
local DICT_MANCING = "amb@world_human_stand_fishing@idle_a"
local ANIM_MANCING = "idle_c"

local PASAR = { x = -1845.09, y = -1197.11, z = 19.186, r = 2.0, nama = "Fish Market" }

local sibuk, jualAt = false, 0
local dibuka, menuAt = false, 0                 -- pancingan sedang dibuka (dipegang), kapan menu terakhir terbuka
local blips = {}
local bufAir = native.alloc(4)
FISHING = {}

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function me() return N.PLAYER_PED_ID() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function notif(s) native.notify(s) end

local function teks(s, x, y, skala)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(255, 255, 255, 255)
  N.SET_TEXT_DROP_SHADOW()
  N.SET_TEXT_CENTRE(true)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(s)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

local function jarak(t)
  local x, y, z = N.GET_ENTITY_COORDS(me(), true)
  return math.sqrt((x - t.x) ^ 2 + (y - t.y) ^ 2 + (z - t.z) ^ 2)
end

local function marker(t, s)
  N.DRAW_MARKER(1, t.x, t.y, t.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, s, s, 0.5, 255, 165, 0, 150,
    false, false, 2, false, nil, nil, false)
end

local function pasangBlip(i, t, sprite, warna)
  if blips[i] and ya(N.DOES_BLIP_EXIST(blips[i])) then return end
  local b = N.ADD_BLIP_FOR_COORD(t.x, t.y, t.z)
  N.SET_BLIP_SPRITE(b, sprite)
  N.SET_BLIP_COLOUR(b, warna)
  N.SET_BLIP_AS_SHORT_RANGE(b, true)
  N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(t.nama)
  N.END_TEXT_COMMAND_SET_BLIP_NAME(b)
  BLIP_AMAN = BLIP_AMAN or {}
  BLIP_AMAN[b] = true            -- supaya tidak disembunyikan roleplay.lua
  blips[i] = b
end

local function bolehLanjut()
  return ROLEPLAY.aktif() and not sekarat() and not ya(N.IS_PED_RAGDOLL(me()))
end

local function tahanTombol()
  for _, c in ipairs({ 21, 22, 23, 24, 25, 30, 31, 140, 141, 142, 257 }) do N.DISABLE_CONTROL_ACTION(0, c, true) end
end

local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) or ya(N.IS_CONTROL_JUST_PRESSED(0, c)) end

-- ada permukaan air di depan pemain? (laut, danau, sungai, kolam)
local function adaAir()
  local ped = me()
  local _, _, pz = N.GET_ENTITY_COORDS(ped, true)
  for _, d in ipairs({ 2.0, 4.0, 7.0, 10.0 }) do
    local x, y = N.GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS(ped, 0.0, d, 0.0)
    local h
    if ya(N.GET_WATER_HEIGHT_NO_WAVES(x, y, pz + 2.0, bufAir)) then
      h = native.peek(bufAir, "f32")
    elseif N.TEST_VERTICAL_PROBE_AGAINST_ALL_WATER(x, y, pz + 2.0, 0, bufAir) == 1 then   -- 1 = kena air
      h = native.peek(bufAir, "f32")
    end
    if h and h <= pz + 1.0 and h >= pz - 20.0 then
      -- laut bisa "ada" di bawah daratan: tolak kalau tanah di titik itu lebih tinggi dari air
      local tanah = ya(N.GET_GROUND_Z_FOR_3D_COORD(x, y, pz + 2.0, bufAir, false)) and native.peek(bufAir, "f32")
      if not tanah or tanah < h then return true end
    end
  end
  return false
end

-- putar animasi memancing; dipanggil tiap frame supaya diulang kalau terhapus tugas lain
local function animMancing(ped)
  if ya(N.IS_ENTITY_PLAYING_ANIM(ped, DICT_MANCING, ANIM_MANCING, 3)) then return end
  if not ya(N.HAS_ANIM_DICT_LOADED(DICT_MANCING)) then N.REQUEST_ANIM_DICT(DICT_MANCING); return end
  N.TASK_PLAY_ANIM(ped, DICT_MANCING, ANIM_MANCING, 8.0, -8.0, -1, 1, 0.0, false, false, false)
end

local function ikanAcak()
  local r, total = math.random(100), 0
  for _, i in ipairs(IKAN) do
    total = total + i[4]
    if r <= total then return i end
  end
  return IKAN[1]
end

-- ikan pertama di inventory (urutan tabel IKAN), itu yang dijual berikutnya
local function ikanDipunya()
  for _, i in ipairs(IKAN) do
    if INVENTORY.jumlah(i[1]) > 0 then return i end
  end
end

local function mancing()
  local ped = me()
  animMancing(ped)
  if KERJA_SINKRON then KERJA_SINKRON.mulai({ DICT_MANCING, ANIM_MANCING, 1 }) end   -- pemain lain melihat animasinya (gerak.lua)
  notif("umpan dilempar\ntunggu ikan menggigit (O = batal)")
  Wait(500)                      -- jeda supaya tombol dari inventory tidak ikut terbaca

  local t, batal = GetGameTimer(), false
  while GetGameTimer() - t < TUNGGU_MS do
    if not bolehLanjut() then batal = true; break end
    tahanTombol()
    animMancing(ped)
    teks("Menunggu ikan...   O: batal", 0.5, 0.9, 0.42)
    if tekan(202) then batal = true; INVENTORY.tambah("umpan", 1); break end   -- batal sebelum digigit: umpan kembali
    Wait(0)
  end

  if not batal then
    t = GetGameTimer()
    local hasil = "lepas"
    while GetGameTimer() - t < TARIK_MS do
      if not bolehLanjut() then hasil = "batal"; break end
      tahanTombol()
      animMancing(ped)
      local f = ((GetGameTimer() - t) % PERIODE_MS) / PERIODE_MS * 2
      if f > 1 then f = 2 - f end
      local hijau = f >= BATAS
      N.DRAW_RECT(0.5, 0.12, 0.204, 0.028, 0, 0, 0, 200)
      N.DRAW_RECT(0.4 + f * 0.1, 0.12, f * 0.2, 0.018, hijau and 80 or 255, hijau and 230 or 60, 60, 230)
      N.DRAW_RECT(0.4 + BATAS * 0.2, 0.12, 0.002, 0.028, 255, 255, 255, 255)
      teks("Ikan menggigit! Tekan X saat bar HIJAU", 0.5, 0.06, 0.45)
      if tekan(202) then hasil = "batal"; break end
      if tekan(201) then hasil = hijau and "dapat" or "lepas"; break end
      Wait(0)
    end
    if hasil == "dapat" then
      local i = ikanAcak()
      if INVENTORY.tambah(i[1], 1) then notif("kamu dapat 1 " .. i[2])
      else notif("inventory penuh\nikan dilepas") end
    elseif hasil == "lepas" then
      notif("ikannya lepas!")
    end
  end

  N.STOP_ANIM_TASK(ped, DICT_MANCING, ANIM_MANCING, 1.0)
  if KERJA_SINKRON then KERJA_SINKRON.selesai() end
  sibuk = false
end

local function tutup(pesan)
  dibuka = false
  if pesan then notif(pesan) end
end

-- pancingan hanya bisa dipegang saat berdiri dengan tangan kosong
local function bisaPegang(ped)
  return not sekarat() and ya(N.IS_PED_ON_FOOT(ped)) and not ya(N.IS_PED_SWIMMING(ped)) and not ya(N.IS_PED_RAGDOLL(ped))
end

-- tiap frame selama pancingan dibuka tapi belum dilempar
local function pegangPancing()
  local ped = me()
  if not bisaPegang(ped) or ya(N.IS_PED_ARMED(ped, 7)) or INVENTORY.jumlah("pancing") < 1 then return tutup("pancingan disimpan") end
  if INVENTORY.terbuka() or (JOB.menuTerbuka and JOB.menuTerbuka()) then menuAt = GetGameTimer(); return end
  if jarak(PASAR) >= PASAR.r then
    if INVENTORY.jumlah("umpan") > 0 then teks("Buka inventory, pakai Umpan untuk melempar   O: simpan pancingan", 0.5, 0.9, 0.42)
    else teks("Tidak ada umpan, beli di Warung Umum   O: simpan pancingan", 0.5, 0.9, 0.42) end
  end
  -- jeda setelah menu ditutup supaya O penutup inventory tidak ikut menyimpan pancingan
  if GetGameTimer() - menuAt > 500 and tekan(202) then tutup("pancingan disimpan") end
end

-- dipakai senjata.lua: selama pancingan dipegang / dipakai, pancing di punggung disembunyikan
function FISHING.sedang() return sibuk or dibuka end

-- dipanggil inventory.lua saat Pancing dipakai. true = pancingan dibuka / disimpan (inventory ditutup).
function FISHING.buka()
  if sibuk or not ROLEPLAY.aktif() then return false end
  if dibuka then tutup("pancingan disimpan"); return true end
  local ped = me()
  if not bisaPegang(ped) then notif("berdiri dulu untuk memancing"); return false end
  if INVENTORY.jumlah("pancing") < 1 then return false end
  N.SET_CURRENT_PED_WEAPON(ped, native.joaat("WEAPON_UNARMED"), true)
  dibuka, menuAt = true, GetGameTimer()
  if INVENTORY.jumlah("umpan") > 0 then notif("pancingan dibuka\npasang Umpan dari inventory")
  else notif("pancingan dibuka\nkamu tidak punya umpan") end
  return true
end

-- dipanggil inventory.lua saat Umpan dipakai. true = umpan dipasang dan dilempar (inventory ditutup).
function FISHING.pasangUmpan()
  if sibuk or not ROLEPLAY.aktif() then return false end
  if not dibuka then notif("buka pancingan dulu\nbaru pasang umpan"); return false end
  local ped = me()
  if not bisaPegang(ped) then notif("berdiri dulu untuk memancing"); return false end
  if INVENTORY.jumlah("pancing") < 1 then return false end
  if INVENTORY.jumlah("umpan") < 1 then notif("umpan habis\nbeli di Warung Umum"); return false end
  if not adaAir() then notif("tidak ada air di depanmu\nhadapkan badan ke air"); return false end
  if not INVENTORY.kurang("umpan", 1) then return false end
  sibuk = true
  CreateThread(mancing)
  return true
end

local function jual()
  if GetGameTimer() < jualAt then return end
  jualAt = GetGameTimer() + 500
  local i = ikanDipunya()
  if not (i and INVENTORY.kurang(i[1], 1)) then notif("kamu tidak punya ikan"); return end
  JOB.tambahUang(i[3])
  notif(i[2] .. " terjual $" .. i[3])
end

CreateThread(function()
  local cekBlip = 0
  while true do
    if ROLEPLAY and ROLEPLAY.aktif() and INVENTORY and JOB then
      if GetGameTimer() >= cekBlip then
        cekBlip = GetGameTimer() + 3000
        pasangBlip(1, PASAR, 356, 75)
      end
      if dibuka and not sibuk then pegangPancing() end
      if not sibuk and not sekarat() and not INVENTORY.terbuka() and not (JOB.menuTerbuka and JOB.menuTerbuka())
         and not ya(N.IS_PED_IN_ANY_VEHICLE(me(), false)) then
        local d = jarak(PASAR)
        if d < 20.0 then marker(PASAR, 3.0) end
        if d < PASAR.r then
          local i = ikanDipunya()
          teks(i and ("[D-pad Kanan] jual 1 " .. i[2] .. " ($" .. i[3] .. ")") or "Kamu tidak punya ikan untuk dijual", 0.5, 0.9, 0.42)
          if AKSI and AKSI.tekan() then jual() end
        end
      end
    else
      sibuk = false
      if dibuka then tutup() end
    end
    Wait(0)
  end
end)
