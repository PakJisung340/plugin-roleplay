-- toko_baju.lua: port esx_clotheshop (ESX) untuk PS4, aktif selama mode Roleplay.
--
-- Isi esx_clotheshop yang dibawa persis:
--   * 14 toko baju (Config.Shops) dengan ikon peta (sprite 73, warna 47, skala 0.8) dan satu NPC penjaga di tiap toko
--     (A_F_M_BevHills_02, berdiri diam, kebal, WORLD_HUMAN_STAND_IMPATIENT_UPRIGHT) - qtarget "Beli baju" -> D-pad KANAN di depan NPC.
--   * Menu utama "welcome ! what do you want to do ?" dengan tiga pilihan:
--       1. Toko pakaian (shop_clothes)  : menu skin terbatas (kaus dalam, baju, dekal, lengan, celana, sepatu, kalung, topi, kacamata,
--                                         rompi, topeng, tas, jam tangan - semua beserta warnanya) -> "setujui pembelian ini?" ya / tidak
--                                         -> uang cukup: pakaian tersimpan, bayar Config.Price (1500), lalu "mau beri nama outfit-mu?"
--                                         -> ya: ketik nama, outfit masuk lemari. Tidak / uang kurang: pakaian dikembalikan seperti semula.
--       2. Ganti baju - lemari pakaian  : pilih outfit tersimpan -> langsung dipakai dan disimpan (gratis).
--       3. Hapus outfit - lemari pakaian: pilih outfit -> dihapus dari lemari.
--
-- Perbedaan dari esx_clotheshop asli:
--   * NUI / menu ESX -> menu kotak (seperti toko_senjata.lua); menu skin terbatas memakai tampilan menu skin roleplay.lua
--     (kamera mengelilingi karakter, L1/R1 memutar).
--   * Uang = uang tunai job.lua (JOB.uang). esx_datastore 'property' (dressing) -> lemari pakaian yang ikut tersimpan di database PC
--     bersama data karakter (roleplay.lua: ROLEPLAY.simpanLemari), maksimal ROLEPLAY.maksLemari() outfit karena paket UDP dibatasi 1500 byte.
--   * Batal (tombol O) dari menu skin terbatas mengembalikan pakaian lama (di aslinya pakaian percobaan tertinggal tanpa bayar).
--   * Tidak bisa dipakai saat berseragam kerja (duty ON): matikan duty di ruang ganti dulu.
--
-- Cara main: berdiri di depan NPC penjual baju (ikon baju di peta), tekan D-pad KANAN. D-pad atas/bawah pilih, X ok, O kembali.
--
-- Skrip lain:  TOKO_BAJU.terbuka()

local N = Native

---------------------------------------------------------------- pengaturan
local HARGA          = 1500      -- Config.Price
local JARAK_AKSI     = 1.8       -- meter dari NPC (qtarget distance = 1.5)
local JARAK_MUNCUL   = 110.0     -- NPC dibuat saat pemain sedekat ini (asli: semua dibuat sekaligus; PS4 tidak kuat 14 ped jauh)
local JARAK_HILANG   = 160.0     -- NPC dihapus lagi saat pemain sejauh ini
local MODEL_NPC      = "a_f_m_bevhills_02"
local SKENARIO       = "WORLD_HUMAN_STAND_IMPATIENT_UPRIGHT"

-- x, y, z = titik ikon peta (Config.Shops); nx, ny, nz, h = tempat NPC berdiri (lokasiTokob di client/main.lua)
local TOKO = {
  { x = 72.254,    y = -1399.102, z = 29.38, nx = 72.254,    ny = -1399.102, nz = 28.50, h = 335.19 },
  { x = -703.776,  y = -152.258,  z = 37.42, nx = -703.776,  ny = -152.258,  nz = 36.50, h = 33.32 },
  { x = -167.863,  y = -298.969,  z = 39.74, nx = -167.863,  ny = -298.969,  nz = 38.50, h = 66.62 },
  { x = 428.694,   y = -800.106,  z = 29.50, nx = 428.694,   ny = -800.106,  nz = 28.50, h = 210.78 },
  { x = -829.413,  y = -1073.710, z = 11.33, nx = -829.413,  ny = -1073.710, nz = 10.50, h = 77.18 },
  { x = -1447.797, y = -242.461,  z = 49.83, nx = -1447.797, ny = -242.461,  nz = 48.50, h = 141.05 },
  { x = 11.632,    y = 6514.224,  z = 31.88, nx = 11.632,    ny = 6514.224,  nz = 30.50, h = 117.92 },
  { x = 123.646,   y = -219.440,  z = 54.56, nx = 123.646,   ny = -219.440,  nz = 53.50, h = 335.19 },
  { x = 1696.291,  y = 4829.312,  z = 42.07, nx = 1696.291,  ny = 4829.312,  nz = 41.50, h = 33.32 },
  { x = 618.093,   y = 2759.629,  z = 42.09, nx = 618.093,   ny = 2759.629,  nz = 41.50, h = 66.62 },
  { x = 1190.550,  y = 2713.441,  z = 38.23, nx = 1190.550,  ny = 2713.441,  nz = 37.50, h = 210.78 },
  { x = -1193.429, y = -772.262,  z = 17.33, nx = -1193.429, ny = -772.262,  nz = 16.50, h = 77.18 },
  { x = -3172.496, y = 1048.133,  z = 20.87, nx = -3172.496, ny = 1048.133,  nz = 19.50, h = 141.05 },
  { x = -1108.441, y = 2708.923,  z = 19.11, nx = -1108.441, ny = 2708.923,  nz = 18.50, h = 117.92 },
}

-- bagian yang bisa diubah di toko (urutan sama dengan daftar di client/main.lua)
local KUNCI_TOKO = {
  "tshirt_1", "tshirt_2", "torso_1", "torso_2", "decals_1", "decals_2", "arms", "pants_1", "pants_2", "shoes_1", "shoes_2",
  "chain_1", "chain_2", "helmet_1", "helmet_2", "glasses_1", "glasses_2", "bproof_1", "bproof_2", "mask_1", "mask_2",
  "bags_1", "bags_2", "watches_1", "watches_2",
}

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

TOKO_BAJU = {}
local sibuk = false
function TOKO_BAJU.terbuka() return sibuk end

---------------------------------------------------------------- blip (ikon peta toko baju)
local blips = {}
local blipCek = 0

local function buatBlip(t)
  local b = N.ADD_BLIP_FOR_COORD(t.x, t.y, t.z)
  N.SET_BLIP_SPRITE(b, 73)
  N.SET_BLIP_DISPLAY(b, 4)
  N.SET_BLIP_SCALE(b, 0.8)
  N.SET_BLIP_COLOUR(b, 47)
  N.SET_BLIP_AS_SHORT_RANGE(b, true)
  N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME("Toko Baju")
  N.END_TEXT_COMMAND_SET_BLIP_NAME(b)
  if BLIP_AMAN then BLIP_AMAN[b] = true end
  return b
end

-- REMOVE_BLIP menerima POINTER ke handle blip (lihat job.lua); handle langsung = crash.
local bufBlip = native.alloc(4)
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
    if not (b and ya(N.DOES_BLIP_EXIST(b))) then return false end
  end
  return true
end

local function pasangBlip()
  for _, b in ipairs(blips) do hapusBlip(b) end
  blips = {}
  for i, t in ipairs(TOKO) do blips[i] = buatBlip(t) end
end

-- Blip bawaan game ("Discount Store") disembunyikan terus-menerus dari thread sendiri (tiap 50 ms), karena skrip toko bawaan game
-- bisa menyalakannya lagi. Blip milik skrip ini ada di BLIP_AMAN, jadi tidak ikut.
--   1) semua blip sprite 73 yang bukan BLIP_AMAN: display 0 + alpha 0
--   2) tiap 1 detik: blip sprite APA PUN (kecuali pangkas rambut 71, tato 75, Ammu-Nation 110, topeng 362, utara/pemain/waypoint)
--      yang berada <= 15 m dari titik toko baju dan bukan BLIP_AMAN ikut disembunyikan (jaga-jaga kalau sprite Discount Store bukan 73)
--   3) sekali per sesi: blip dekat toko pertama dicatat di log (sprite, display) supaya kelihatan kalau masih ada yang lolos
local KEEP_SPRITE = { [4] = true, [6] = true, [8] = true, [71] = true, [75] = true, [110] = true, [362] = true }
local RADIUS_HIDE = 15.0

local function sembunyikan(b)
  N.SET_BLIP_DISPLAY(b, 0)
  N.SET_BLIP_ALPHA(b, 0)
end

local function hideSprite73()
  local b = N.GET_FIRST_BLIP_INFO_ID(73)
  local n = 0
  while b and b ~= 0 and ya(N.DOES_BLIP_EXIST(b)) and n < 200 do
    if not (BLIP_AMAN and BLIP_AMAN[b]) then sembunyikan(b) end
    b, n = N.GET_NEXT_BLIP_INFO_ID(73), n + 1
  end
end

local sudahLog = false
local function hideDekatToko()
  for sprite = 1, 850 do
    if not KEEP_SPRITE[sprite] then
      local b = N.GET_FIRST_BLIP_INFO_ID(sprite)
      local n = 0
      while b and b ~= 0 and ya(N.DOES_BLIP_EXIST(b)) and n < 100 do
        if not (BLIP_AMAN and BLIP_AMAN[b]) then
          local ok, x, y = pcall(N.GET_BLIP_INFO_ID_COORD, b)
          if ok and type(x) == "number" and type(y) == "number" then
            for i, t in ipairs(TOKO) do
              if (t.x - x) ^ 2 + (t.y - y) ^ 2 <= RADIUS_HIDE ^ 2 then
                if not sudahLog and i == 1 then log("toko_baju: blip bawaan dekat toko 1: sprite " .. sprite .. " handle " .. tostring(b)) end
                sembunyikan(b)
                break
              end
            end
          end
        end
        b, n = N.GET_NEXT_BLIP_INFO_ID(sprite), n + 1
      end
    end
  end
  sudahLog = true
end

CreateThread(function()
  local tFull = 0
  while true do
    if aktif() then
      local ok, err = pcall(hideSprite73)
      if not ok and not sudahLog then log("toko_baju: hideSprite73 galat: " .. tostring(err)); sudahLog = true end
      if GetGameTimer() >= tFull then
        tFull = GetGameTimer() + 1000
        pcall(hideDekatToko)
      end
    end
    Wait(50)
  end
end)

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

-- keyboard layar (dialog 'outfit_name'); return nama bersih (maks 16 karakter) atau nil kalau dibatalkan / kosong
local function inputNama()
  N.DISPLAY_ONSCREEN_KEYBOARD(0, "FMMC_KEY_TIP8", "", "", "", "", "", 16)
  local status = 0
  while status == 0 do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    N.HIDE_HUD_AND_RADAR_THIS_FRAME()
    Wait(0)
    status = N.UPDATE_ONSCREEN_KEYBOARD()
  end
  if status ~= 1 then return nil end
  local t = tostring(N.GET_ONSCREEN_KEYBOARD_RESULT() or "")
  t = t:gsub("[^%w _%-%.]", "")
  t = t:gsub("^%s+", ""):gsub("%s+$", "")
  t = t:sub(1, 16)
  if t == "" then return nil end
  return t
end

---------------------------------------------------------------- baju khusus job
-- Isi BAJU_JOB: pakaian nomor "dari".."sampai" hanya boleh dipakai job yang terdaftar di "job"; job lain otomatis dilepas.
-- kelamin: "pria" / "wanita". bagian: baju, kaus, lengan, celana, sepatu, masker, tas, kalung, rompi, dekal.
-- job: 1 Polisi, 2 Mechanic, 3 Medis, 4 Taxi, 5 Pedagang, 13-17 mafia; atau nama job, mis. "DECEIVER".
local BAJU_JOB = {
  -- jaket addon DECEIVER: "terakhir = 1" = 1 nomor paling akhir (baru berlaku setelah paket "baju" terpasang)
  { kelamin = "pria", bagian = "baju", terakhir = 1, job = { "DECEIVER" } },
  -- { kelamin = "pria", bagian = "lengan", dari = 0, sampai = 0, job = { "DECEIVER" } },  -- ganti 0 dengan nomor baju DECEIVER, lalu hapus tanda -- di depan
  -- { kelamin = "pria",   bagian = "baju",   dari = 400, sampai = 405, job = { 1 } },        -- contoh: hanya Polisi
  -- { kelamin = "wanita", bagian = "celana", dari = 150, sampai = 150, job = { 13, 14 } },   -- contoh: hanya mafia 1 dan 2
}

local KOMPONEN_JOB = { masker = 1, lengan = 3, celana = 4, tas = 5, sepatu = 6, kalung = 7, kaus = 8, rompi = 9, dekal = 10, baju = 11 }
-- pengganti saat dilepas (nomor bawaan GTA, "polos"); bagian yang tidak ada di sini memakai 0
local POLOS = { pria = { baju = 15, kaus = 15, lengan = 15, celana = 21, sepatu = 34 },
                wanita = { baju = 15, kaus = 15, lengan = 15, celana = 15, sepatu = 35 } }

local function bolehJob(daftar)
  local saya = JOB and JOB.job and JOB.job() or 0
  local nama = (JOB and JOB.namaJob and JOB.namaJob(saya) or ""):lower()
  for _, j in ipairs(daftar) do            -- isi boleh nomor job atau nama job (untuk mafia custom)
    if j == saya or (type(j) == "string" and j:lower() == nama) then return true end
  end
  return false
end

local function kelaminPed(ped)
  local model = N.GET_ENTITY_MODEL(ped) & 0xFFFFFFFF
  return (model == (native.joaat("mp_m_freemode_01") & 0xFFFFFFFF) and "pria")
      or (model == (native.joaat("mp_f_freemode_01") & 0xFFFFFFFF) and "wanita") or nil
end

-- rentang nomor yang dikunci untuk satu baris BAJU_JOB
local function rentang(ped, a, k)
  if not a.terakhir then return a.dari, a.sampai end
  if not (UNDUH_DLC and UNDUH_DLC.terpasang.baju) then return -1, -2 end   -- paket belum terpasang: jangan kunci apa pun
  local sampai = N.GET_NUMBER_OF_PED_DRAWABLE_VARIATIONS(ped, k) - 1
  return sampai - a.terakhir + 1, sampai
end

-- nama isian menu toko untuk tiap bagian
local KUNCI_BAGIAN = { masker = "mask_1", lengan = "arms", celana = "pants_1", tas = "bags_1", sepatu = "shoes_1",
                       kalung = "chain_1", kaus = "tshirt_1", rompi = "bproof_1", dekal = "decals_1", baju = "torso_1" }

-- true kalau pilihan BARU di toko memuat pakaian yang bukan untuk job pemain
local function dilarangBeli(v, asli)
  local ped = me()
  local kelamin = kelaminPed(ped)
  for _, a in ipairs(BAJU_JOB) do
    local k, kunci = KOMPONEN_JOB[a.bagian], KUNCI_BAGIAN[a.bagian]
    if k and a.kelamin == kelamin and v[kunci] ~= asli[kunci] and not bolehJob(a.job) then
      local dari, sampai = rentang(ped, a, k)
      local d = tonumber(v[kunci])
      if d and d >= dari and d <= sampai then return true end
    end
  end
  return false
end

CreateThread(function()
  local siapSejak, tLapor = nil, 0
  while true do
    if aktif() and #BAJU_JOB > 0 then
      siapSejak = siapSejak or GetGameTimer()
      if GetGameTimer() - siapSejak > 5000 then        -- tunggu data job termuat dulu
        local ped = me()
        local kelamin = kelaminPed(ped)
        for _, a in ipairs(BAJU_JOB) do
          local k = KOMPONEN_JOB[a.bagian]
          if k and a.kelamin == kelamin and not bolehJob(a.job) then
            local d = N.GET_PED_DRAWABLE_VARIATION(ped, k)
            local dari, sampai = rentang(ped, a, k)
            if d >= dari and d <= sampai then
              N.SET_PED_COMPONENT_VARIATION(ped, k, POLOS[kelamin][a.bagian] or 0, 0, 2)
              if GetGameTimer() >= tLapor then
                tLapor = GetGameTimer() + 4000
                lapor("pakaian ini khusus job tertentu")
              end
            end
          end
        end
      end
    else
      siapSejak = nil
    end
    Wait(500)
  end
end)

---------------------------------------------------------------- alur toko
local function pasang(v, simpan) return ROLEPLAY.setPakaian and ROLEPLAY.setPakaian(v, simpan) end

-- 1. toko pakaian
local function beliBaju()
  local asli = ROLEPLAY.pakaian and ROLEPLAY.pakaian()
  local v = ROLEPLAY.pakaian and ROLEPLAY.pakaian()
  if not (asli and v) then lapor("Karakter belum siap") return end

  local lanjut = ROLEPLAY.menuPakaian(v, KUNCI_TOKO, "TOKO PAKAIAN",
    "Atas/bawah: pilih   Kiri/kanan: ubah   L1/R1: putar   X: lanjut   O: batal")
  if not lanjut then pasang(asli, false) return end                       -- batal: pakaian lama kembali

  if dilarangBeli(v, asli) then                                            -- khusus job: tidak bisa dibeli, uang tidak dipotong
    pasang(asli, false)
    lapor("Pakaian ini khusus job tertentu\nkamu tidak bisa membelinya")
    return
  end

  local j = tanya("Setujui pembelian ini?  " .. rupiah(HARGA), { "Ya", "Tidak" })
  if j ~= 1 then pasang(asli, false) return end                           -- tidak: esx_skin:getLastSkin

  if uangSaya() < HARGA then                                              -- esx_eden_clotheshop:checkMoney
    pasang(asli, false)
    lapor("uang tidak cukup\nBaju " .. rupiah(HARGA))
    return
  end
  JOB.kurangUang(HARGA)                                                   -- esx_eden_clotheshop:pay
  pasang(v, true)                                                         -- esx_skin:save
  lapor("Kamu membayar " .. rupiah(HARGA))

  local lem = ROLEPLAY.lemari()                                           -- esx_datastore 'property' -> lemari pakaian
  if #lem >= ROLEPLAY.maksLemari() then
    lapor("Lemari pakaian penuh (maks " .. ROLEPLAY.maksLemari() .. " outfit)\nhapus satu outfit dulu untuk menyimpan")
    return
  end
  if tanya("Mau beri nama outfit-mu?", { "Ya", "Tidak" }) ~= 1 then return end
  local nama = inputNama()
  if not nama then lapor("Nama outfit kosong\noutfit tidak disimpan") return end
  lem[#lem + 1] = { nama = nama, v = v }
  ROLEPLAY.simpanLemari(lem)                                              -- esx_eden_clotheshop:saveOutfit
  lapor("Outfit tersimpan di lemarimu\nTerima kasih sudah berkunjung!")
end

-- 2. ganti baju dari lemari (menu tetap terbuka setelah memilih, seperti aslinya)
local function pakaiLemari()
  while true do
    local lem = ROLEPLAY.lemari()
    if #lem == 0 then lapor("Lemari pakaian kosong") return end
    local label = {}
    for i, o in ipairs(lem) do label[i] = o.nama end
    local p = tanya("Ganti baju - lemari pakaian", label)
    if p == 0 then return end
    local v = ROLEPLAY.pakaian()
    if not v then return end
    for _, k in ipairs(ROLEPLAY.KUNCI_BAJU) do                            -- skinchanger:loadClothes: hanya bagian pakaian
      if lem[p].v[k] ~= nil then v[k] = lem[p].v[k] end
    end
    pasang(v, true)                                                       -- esx_skin:setLastSkin + esx_skin:save
    lapor("Outfit dari lemarimu dipakai\nTerima kasih sudah berkunjung!")
  end
end

-- 3. hapus outfit
local function hapusLemari()
  local lem = ROLEPLAY.lemari()
  if #lem == 0 then lapor("Lemari pakaian kosong") return end
  local label = {}
  for i, o in ipairs(lem) do label[i] = o.nama end
  local p = tanya("Hapus outfit - lemari pakaian", label)
  if p == 0 then return end
  table.remove(lem, p)                                                    -- esx_eden_clotheshop:deleteOutfit
  ROLEPLAY.simpanLemari(lem)
  lapor("Outfit ini sudah dihapus dari lemarimu")
end

local function bukaToko()
  if sibuk then return end
  if not (ROLEPLAY.siap and ROLEPLAY.siap() and ROLEPLAY.pakaian and ROLEPLAY.pakaian()) then lapor("Karakter belum siap") return end
  if ROLEPLAY.berseragam and ROLEPLAY.berseragam() then lapor("Lepas seragam kerja dulu\nduty OFF di ruang ganti") return end
  if ya(N.IS_PED_IN_ANY_VEHICLE(me(), false)) then lapor("Turun dari kendaraan dulu") return end
  sibuk = true
  local ok, err = pcall(function()
    local p = tanya("Selamat datang! Mau apa?", { "Toko pakaian", "Ganti baju - lemari pakaian", "Hapus outfit - lemari pakaian" })
    if p == 1 then beliBaju()
    elseif p == 2 then pakaiLemari()
    elseif p == 3 then hapusLemari() end
  end)
  if not ok then
    log("toko_baju: galat: " .. tostring(err))
    N.RENDER_SCRIPT_CAMS(false, false, 0, true, true)                      -- kalau galat terjadi di tengah menu skin: lepas kamera + lepas beku
    N.FREEZE_ENTITY_POSITION(me(), false)
    lapor("Toko baju gagal dijalankan")
  end
  sibuk = false
end

---------------------------------------------------------------- ruang ganti dinas (job.lua): job whitelist saat duty, gratis
function TOKO_BAJU.lokerDinas()
  if sibuk then return end
  if not (ROLEPLAY.siap and ROLEPLAY.siap() and ROLEPLAY.berseragam()) then lapor("Seragam belum terpasang\ncoba lagi sebentar") return end
  if ya(N.IS_PED_IN_ANY_VEHICLE(me(), false)) then lapor("Turun dari kendaraan dulu") return end
  sibuk = true
  local ok, err = pcall(function()
    local p = tanya("Ruang ganti dinas (gratis)", { "Pilih pakaian", "Pakai outfit dari lemari", "Seragam standar" })
    if p == 0 then return end
    if p == 3 then LOKER_DINAS.simpan(nil); lapor("Seragam standar dipakai") return end
    local asli, v = ROLEPLAY.pakaianDipakai(), ROLEPLAY.pakaianDipakai()
    if not v then return end
    if p == 1 then
      if not ROLEPLAY.menuPakaian(v, KUNCI_TOKO, "RUANG GANTI",
        "Atas/bawah: pilih   Kiri/kanan: ubah   L1/R1: putar   X: simpan   O: batal") then
        LOKER_DINAS.segarkan() return
      end
    else
      local lem = ROLEPLAY.lemari()
      if #lem == 0 then lapor("Lemari pakaian kosong") return end
      local label = {}
      for i, o in ipairs(lem) do label[i] = o.nama end
      local n = tanya("Outfit dari lemari", label)
      if n == 0 then return end
      for _, k in ipairs(KUNCI_TOKO) do
        if lem[n].v[k] ~= nil then v[k] = lem[n].v[k] end
      end
    end
    if dilarangBeli(v, asli) then
      LOKER_DINAS.segarkan()
      lapor("Pakaian ini khusus job tertentu")
      return
    end
    if not ROLEPLAY.berseragam() then return end           -- duty sudah mati selagi memilih
    if LOKER_DINAS.simpan(v, KUNCI_TOKO) then lapor("Pakaian dinas tersimpan")
    else lapor("Pakaian dinas gagal disimpan") end
  end)
  if not ok then
    log("toko_baju: galat ruang ganti dinas: " .. tostring(err))
    N.RENDER_SCRIPT_CAMS(false, false, 0, true, true)
    N.FREEZE_ENTITY_POSITION(me(), false)
    ROLEPLAY.menuSkin = false
    lapor("Ruang ganti gagal dijalankan")
  end
  sibuk = false
end

---------------------------------------------------------------- lemari pakaian di kamar motel (motel.lua)
-- Sama dengan "Player Clothing" lsrp-motels: pakai outfit / hapus outfit. Outfit-nya sama dengan lemari toko baju.
function TOKO_BAJU.lemariKamar()
  if sibuk then return end
  if not (ROLEPLAY.siap and ROLEPLAY.siap() and ROLEPLAY.pakaian and ROLEPLAY.pakaian()) then lapor("Karakter belum siap") return end
  if ROLEPLAY.berseragam and ROLEPLAY.berseragam() then lapor("Lepas seragam kerja dulu\nduty OFF di ruang ganti") return end
  sibuk = true
  CreateThread(function()
    local ok, err = pcall(function()
      while true do
        local p = tanya("Lemari baju", { "Ganti baju", "Hapus outfit" })
        if p == 1 then pakaiLemari()
        elseif p == 2 then hapusLemari()
        else return end
      end
    end)
    if not ok then log("toko_baju: galat lemari kamar: " .. tostring(err)) end
    sibuk = false
  end)
end

---------------------------------------------------------------- loop utama
CreateThread(function()
  log("toko_baju: script jalan")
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
          teks("D-pad KANAN: Beli baju", 0.5, 0.90, 0.40, 255)
          if AKSI and AKSI.tekan() then CreateThread(bukaToko) end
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
