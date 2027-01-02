-- garasi.lua: garasi mobil untuk mode Roleplay. Port dari ic_garasi (esx_advancedgarage, bagian Car Garages + Car Pounds).
--
-- ATURAN UTAMA: hanya kendaraan PRIBADI (hasil beli di dealer / vehicleshop.lua, tercatat di daftar milik pemain)
-- yang bisa masuk garasi. Mobil lain (mobil job, hasil spawn admin, mobil NPC / curian, dll) ditolak di titik simpan.
--
-- Cara pakai (sama seperti aslinya):
--   * Blip garasi (sprite 290, satu per garasi dengan nama sendiri, tampil di peta dari jauh) + marker hijau. Berdiri di marker (jalan kaki), tekan D-pad KANAN: daftar kendaraanmu
--     yang ada di garasi -> X pilih -> mobil keluar di titik Spawner, kamu langsung duduk di kursi sopir.
--   * Bawa mobil ke marker merah (Deleter), duduk di kursi sopir, tekan D-pad KANAN: mobil masuk garasi.
--     Kalau mesin rusak, ada biaya perbaikan (UseDamageMult, sama seperti aslinya) sebelum mobil boleh disimpan.
--   * Mobil yang hilang / hancur / sudah terhapus dari map diambil lagi di Asuransi (Pound) dengan membayar CarPoundPrice.
--
-- Beda yang tidak bisa dihindari di PS4 (tidak ada server MySQL / ESX):
--   * Daftar milik = VEHICLESHOP.milik() (disimpan di database PC lewat roleplay.lua), termasuk tanda "di luar garasi"
--     (luar_N=1). Mobil yang keluar dari garasi / dealer tetap ada di dunia untuk semua pemain (lihat mobil_dunia.lua),
--     termasuk kalau dicuri. Kalau server mati / dijalankan ulang sementara mobil belum masuk garasi, mobil itu
--     otomatis berstatus "hilang" dan bisa diambil di Asuransi. Mobil yang sudah di garasi tetap aman di garasi.
--   * Garasi tidak dipisah per lokasi (Config.SeparateGarage = false): mobil yang disimpan di garasi mana pun bisa
--     diambil dari garasi mana pun.
--   * Yang tersimpan: model, plat, warna, dan isi bensin. Mod dan kerusakan tidak disimpan (mobil keluar dalam
--     keadaan mulus, seperti SetVehicleFixed di aslinya). Warna disimpan di field warna: 1 + primer*1000 + sekunder (0 = belum pernah disimpan).
--   * Garasi rumah (rumah.lua) memakai menu yang sama dan isi garasi yang sama.
--   * Garasi job (polisi / ambulans), pesawat dan perahu tidak ikut.
--   * "Kick pemain curang" tidak ada: kendaraan yang bukan milik cukup ditolak dengan pesan.

local N = Native

-- REMOVE_BLIP menerima POINTER ke handle blip (Blip*), bukan nilainya. Memberi angka handle langsung = game membaca alamat memori
-- sembarang dan crash (terjadi saat ganti job: blip job lama dihapus). Sama seperti DELETE_VEHICLE: handle di-poke ke buffer dulu.
local bufBlipHapus = native.alloc(4)
local function hapusBlipAman(b)
  native.poke(bufBlipHapus, "i32", b)
  N.REMOVE_BLIP(bufBlipHapus)
end

---------------------------------------------------------------- Config (dari config.lua ic_garasi)
local C = {}
C.DrawDistance   = 15.0
C.PointMarker    = { Type = 2, r = 0,   g = 255, b = 0,   x = 0.7, y = 0.7, z = 0.7 }   -- ambil kendaraan
C.DeleteMarker   = { Type = 1, r = 255, g = 0,   b = 0,   x = 3.0, y = 3.0, z = 0.7 }   -- simpan kendaraan
C.PoundMarker    = { Type = 1, r = 0,   g = 0,   b = 100, x = 1.5, y = 1.5, z = 1.0 }   -- asuransi
-- Display 2 = peta utama + minimap (nilai yang sama dengan blip bank / job yang terbukti tampil; Display 4 tidak muncul di PS4).
-- ShortRange false = tampil dari jauh.
C.GarageBlip     = { Sprite = 290, Color = 38, Scale = 1.0, Display = 2, ShortRange = false }
C.PoundBlip      = { Sprite = 67,  Color = 64, Scale = 1.0, Display = 2, ShortRange = false }
C.UseDamageMult  = true      -- true = biaya simpan mobil rusak lebih mahal
C.DamageMult     = 5         -- makin besar makin mahal
C.CarPoundPrice  = 5000     -- biaya ambil mobil di asuransi (juga dasar hitung biaya perbaikan)
C.UseCarBlips    = true

-- Marker = titik ambil (jalan kaki) | Spawner = tempat mobil muncul | Deleter = titik simpan | Heading = arah mobil muncul
local GARASI_LIST = {
  { nama = "Garasi_Polisi",   Marker = { 290.92, -337.38, 44.96 },       Spawner = { 290.92, -337.38, 44.96 },       Deleter = { 274.57, -330.24, 43.96 },       Heading = 158.61 },
  { nama = "Garasi_Rusun",    Marker = { 1737.84, 3719.28, 34.04 },      Spawner = { 1737.84, 3719.28, 33.04 },      Deleter = { 1722.66, 3713.74, 33.21 },      Heading = 35.28 },
  { nama = "Garasi_Pantai",   Marker = { -1658.58, -854.51, 9.4 },       Spawner = { -1658.58, -854.51, 9.4 },       Deleter = { -1671.12, -870.84, 8.0 },       Heading = 228.47 },
  { nama = "Garasi_Paradise", Marker = { -283.49, -888.87, 31.28 },      Spawner = { -286.78, -911.11, 30.45 },      Deleter = { -357.17, -880.98, 30.28 },      Heading = 35.28 },
  { nama = "Garasi_Perumnas", Marker = { -1039.71, -2679.3, 13.70 },     Spawner = { -1035.32, -2667.53, 12.70 },    Deleter = { -1047.7, -2655.44, 12.70 },     Heading = 236.78 },
  { nama = "Garasi_Kota",     Marker = { 128.78, 6622.99, 31.78 },       Spawner = { 128.78, 6622.99, 30.78 },       Deleter = { 126.36, 6608.41, 30.86 },       Heading = 234.61 },
  { nama = "Garasi_desa",     Marker = { 1020.05, -764.56, 58.03 },      Spawner = { 1020.05, -764.56, 57.03 },      Deleter = { 1020.05, -764.56, 57.03 },      Heading = 310.65 },
  { nama = "Garasi_Pedagang", Marker = { 1832.5152587891, 2542.0478515625, 45.880619049072 }, Spawner = { 1832.5152587891, 2542.0478515625, 44.880619049072 }, Deleter = { 1832.5152587891, 2542.0478515625, 44.880619049072 }, Heading = 271.28 },
  { nama = "Sandy_Shores",    Marker = { -392.33964355469, 1204.42341064453, 325.30107177734 }, Spawner = { -391.91964355469, 1206.14341064453, 324.30107177734 }, Deleter = { -412.07880859375, 1209.61930419922, 324.80107177734 }, Heading = 38.28 },
  { nama = "Paleto_Bay",      Marker = { 154.73, -1335.61, 29.42 },      Spawner = { 146.73, -1333.83, 28.72 },      Deleter = { 146.73, -1333.83, 28.72 },      Heading = 50.84 },
  { nama = "Garasi_Pelabuhan", Marker = { -744.8164, -1314.0531, 4.352412 },  Spawner = { -744.8164, -1314.0531, 4.352412 },  Deleter = { -741.662, -1308.613, 3.352404 },  Heading = 46.6 },
}

local ASURANSI_LIST = {
  { nama = "Los_Santos", Marker = { 252.29, 2596.87, 43.82 },                     Spawner = { 258.66, 2589.82, 43.95 },                     Heading = 6.54 },
  { nama = "Paleto_Bay", Marker = { -358.689453125, 6061.7368164063, 30.500108718872 }, Spawner = { -357.16009521484, 6070.4580078125, 31.498247146606 }, Heading = 317.33 },
  { nama = "Davis",      Marker = { 409.131378, -1622.89417, 28.7812977 },         Spawner = { 402.864075, -1631.91614, 28.73569 },            Heading = 230.0 },
}

---------------------------------------------------------------- locale (teks server ini, dari locales/en.lua)
local L = {
  blip_garage      = "Garasi Umum",
  blip_pound       = "Asuransi",
  garage_cars      = "Garasi Kendaraan",
  pound_cars       = "Asuransi : Biaya $%s",
  garage_no_cars   = "Kamu tidak memiliki Kendaraan di Garasi ini!",
  car_is_out       = "Kendaraan ini sedang di luar. Kalau hilang, ambil di Asuransi",
  pound_no_cars    = "Tidak ada kendaraanmu yang perlu diambil di Asuransi",
  press_to_enter   = "tekan D-pad KANAN untuk mengambil kendaraan",
  press_to_delete  = "tekan D-pad KANAN untuk menyimpan kendaraan",
  press_to_impound = "tekan D-pad KANAN untuk mengakses asuransi",
  not_enough_money = "uangmu tidak cukup",
  return_vehicle   = "Simpan Kendaraan",
  see_mechanic     = "Temui Mekanik",
  damaged_vehicle  = "Kendaraan Rusak!",
  visit_mechanic   = "Perbaiki dulu di mekanik, atau perbaiki sendiri",
  vehicle_in_garage= "kendaraanmu tersimpan di garasi",
  you_paid         = "kamu membayar $",
  driver_seat      = "Harus duduk di kursi sopir untuk menyimpan kendaraan!",
  no_vehicle       = "Tidak ada kendaraan untuk disimpan di garasi",
  not_personal     = "Kendaraan ini bukan kendaraan pribadi. Hanya kendaraan hasil beli di dealer yang bisa masuk garasi!",
  cant_take_out    = "Kendaraan ini tidak bisa dikeluarkan",
  spawn_failed     = "kendaraan gagal dibuat",
  model_failed     = "model gagal dimuat",
  model_wait       = "kendaraan sedang dimuat, tunggu",
  in_veh           = "Keluar dari kendaraan dulu untuk mengakses ini!",
}

---------------------------------------------------------------- alat bantu
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function me() return N.PLAYER_PED_ID() end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function lapor(s) native.notify(s) end
local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end
local function jarak3(ax, ay, az, bx, by, bz) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2) end
local bufA, bufB, bufDel = native.alloc(4), native.alloc(4), native.alloc(4)

local function grup(n)                       -- ESX.Math.GroupDigits: 15000 -> "15,000"
  local s = tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return (s:gsub("^,", ""))
end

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

local function hash32(m) return (math.tointeger(m) or 0) & 0xFFFFFFFF end

local function hapusKendaraan(v)
  if ada(v) then
    if DUNIA and DUNIA.lepasEntitas then DUNIA.lepasEntitas(v) end   -- sengaja dihapus: keluarkan dari catatan dunia
    N.SET_ENTITY_AS_MISSION_ENTITY(v, true, true)
    native.poke(bufDel, "i32", v)
    N.DELETE_VEHICLE(bufDel)
  end
end

local function tungguModel(model)
  if ya(N.HAS_MODEL_LOADED(model)) then return true end
  N.REQUEST_MODEL(model)
  local t = GetGameTimer()
  while not ya(N.HAS_MODEL_LOADED(model)) do
    if GetGameTimer() - t > 6000 then return false end
    teks(L.model_wait, 0.5, 0.9, 0.42, 255)
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    Wait(0)
  end
  return true
end

---------------------------------------------------------------- data kendaraan milik (dari vehicleshop.lua)
local function daftarMilik() return (VEHICLESHOP and VEHICLESHOP.milik and VEHICLESHOP.milik()) or {} end
local function diLuar() return (VEHICLESHOP and VEHICLESHOP.diLuar and VEHICLESHOP.diLuar()) or {} end

local function cariMilik(angkaPlat, model)
  for i, k in ipairs(daftarMilik()) do
    if k.plat == angkaPlat and hash32(k.model) == hash32(model) then return i, k end
  end
end

local function namaModel(model)
  local d = VEHICLESHOP and VEHICLESHOP.dataModel and VEHICLESHOP.dataModel(model)
  return d and d.name or "Kendaraan"
end

local function teksPlat(angka) return VEHICLESHOP.angkaKePlat(angka) end

-- Cek: apakah kendaraan v ini kendaraan pribadi pemain (hasil beli di dealer)?
-- 1) entitas yang kita / dealer keluarkan sendiri (paling kuat), 2) plat + model cocok dengan daftar milik.
-- Mengembalikan entri milik, atau nil kalau bukan kendaraan pribadi.
local function kendaraanPribadi(v)
  if not ada(v) then return nil end
  local model = hash32(N.GET_ENTITY_MODEL(v))
  for angka, e in pairs(diLuar()) do
    if e == v then
      local _, k = cariMilik(angka, model)
      if k then return k end
    end
  end
  local angka = VEHICLESHOP.platKeAngka(VEHICLESHOP.platKendaraan(v))
  if angka then
    local _, k = cariMilik(angka, model)
    if k then return k end
  end
  return nil
end

-- status satu kendaraan milik: "garasi" (tersimpan), "luar" (masih ada di map), "hilang" (keluar tapi sudah hilang / hancur)
local function statusKend(k)
  local e = diLuar()[k.plat]
  if e == nil then return "garasi" end
  -- masih tercatat di dunia (diparkir jauh, dicuri pemain lain, atau mobilnya belum termuat di sini): tetap "luar"
  if DUNIA and DUNIA.adaDiDunia and DUNIA.adaDiDunia(k.plat) then return "luar" end
  if ada(e) and hash32(N.GET_ENTITY_MODEL(e)) == hash32(k.model) and ya(N.IS_VEHICLE_DRIVEABLE(e, false)) then return "luar" end
  return "hilang"
end

---------------------------------------------------------------- spawn / simpan
local function warnaTersimpan(k)
  if k.warna and k.warna >= 1 then
    local w = k.warna - 1
    return w // 1000, w % 1000
  end
end

---------------------------------------------------------------- cek titik keluar
local ptrHit, ptrAkhir, ptrNormal, ptrEnt = native.alloc(4), native.alloc(24), native.alloc(24), native.alloc(4)

-- true = ada penghalang sepanjang badan kendaraan kalau dimunculkan di (x, y, z) menghadap h
-- tanda: 1 = tembok / bangunan, 2 = kendaraan, 16 = benda
local function terhalang(x, y, z, h, tanda)
  local ok, hasil = pcall(function()
    local r = math.rad(h)
    local ux, uy = -math.sin(r) * 1.6, math.cos(r) * 1.6
    native.poke(ptrHit, "i32", 0)
    local ray = N.START_SHAPE_TEST_CAPSULE(x - ux, y - uy, z, x + ux, y + uy, z, 0.45, tanda, me(), 7)
    for _ = 1, 10 do
      if N.GET_SHAPE_TEST_RESULT(ray, ptrHit, ptrAkhir, ptrNormal, ptrEnt) ~= 1 then break end   -- 1 = belum selesai
      Wait(0)
    end
    return native.peek(ptrHit, "i32") ~= 0
  end)
  return ok and hasil or false
end

-- arah keluar: arah titik garasi dulu; kalau mentok tembok, coba dibalik / diputar. nil = ada kendaraan di titik keluar
local function arahAman(titik)
  local x, y, z, h = titik.Spawner[1], titik.Spawner[2], titik.Spawner[3] + 1.0, titik.Heading or 0.0
  if terhalang(x, y, z, h, 2) then return nil end
  for _, putar in ipairs({ 0.0, 180.0, 90.0, 270.0 }) do
    local arah = (h + putar) % 360.0
    if not terhalang(x, y, z, arah, 19) then return arah end
  end
  lapor("titik garasi terlalu sempit, minta admin geser titiknya")
  return h
end

local function munculkan(k, titik)
  local arah = arahAman(titik)
  if not arah then lapor("ada kendaraan di titik keluar, pindahkan dulu") return false end
  local model = hash32(k.model)
  if not tungguModel(model) then lapor(L.model_failed) return false end
  local v = N.CREATE_VEHICLE(model, titik.Spawner[1], titik.Spawner[2], titik.Spawner[3], arah, false, false, false)
  N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
  if not ada(v) then lapor(L.spawn_failed) return false end
  N.SET_ENTITY_AS_MISSION_ENTITY(v, true, true)
  N.SET_VEHICLE_ON_GROUND_PROPERLY(v, 5.0)
  local plat = teksPlat(k.plat)
  N.SET_VEHICLE_NUMBER_PLATE_TEXT(v, plat)
  VEHICLESHOP.catatPlat(v, plat)
  if k.bbm and BENSIN and BENSIN.set then BENSIN.set(v, k.bbm) end   -- isi tangki saat terakhir disimpan
  if RESOURCE and RESOURCE.samakan then RESOURCE.samakan(v, model) end   -- kendaraan pemberian admin: pasang tuning resource.cfg
  local p, s = warnaTersimpan(k)
  if p then N.SET_VEHICLE_COLOURS(v, p, s) end
  N.SET_VEHICLE_FIXED(v)
  N.SET_VEHICLE_DEFORMATION_FIXED(v)
  N.SET_VEHICLE_UNDRIVEABLE(v, false)
  N.SET_VEHICLE_ENGINE_ON(v, true, true, false)
  local e, b, t = (k.rsk or ""):match("^(%d+),(%d+),(%d+)$")
  if e then                                   -- pasang lagi kerusakan yang tersimpan
    N.SET_VEHICLE_ENGINE_HEALTH(v, tonumber(e) + 0.0)
    N.SET_VEHICLE_BODY_HEALTH(v, tonumber(b) + 0.0)
    N.SET_VEHICLE_PETROL_TANK_HEALTH(v, tonumber(t) + 0.0)
  end
  N.SET_PED_INTO_VEHICLE(me(), v, -1)
  diLuar()[k.plat] = v
  k.luar = 1                                  -- di luar garasi: tersimpan di database, supaya server mati -> Asuransi
  VEHICLESHOP.simpan()
  if DUNIA and DUNIA.daftar then DUNIA.daftar(v, k.plat) end
  return true
end

local function simpanKeGarasi(v, k)
  local ped = me()
  -- ingat isi tangki (bensin.lua) supaya sama saat dikeluarkan lagi
  k.bbm = (BENSIN and BENSIN.dapat and BENSIN.dapat(v)) or k.bbm
  -- ingat kerusakan (mesin, bodi, tangki) supaya keluar garasi tetap rusak
  local function hp(x) return math.floor(math.max(0.0, math.min(1000.0, tonumber(x) or 1000.0)) + 0.5) end
  local e, b, t = hp(N.GET_VEHICLE_ENGINE_HEALTH(v)), hp(N.GET_VEHICLE_BODY_HEALTH(v)), hp(N.GET_VEHICLE_PETROL_TANK_HEALTH(v))
  k.rsk = (e < 1000 or b < 1000 or t < 1000) and (e .. "," .. b .. "," .. t) or nil
  -- ingat warna kendaraan supaya sama saat dikeluarkan lagi
  pcall(function()
    N.GET_VEHICLE_COLOURS(v, bufA, bufB)
    local p, s = native.peek(bufA, "i32"), native.peek(bufB, "i32")
    if p and s and p >= 0 and s >= 0 then k.warna = 1 + p * 1000 + s end
  end)
  N.TASK_LEAVE_VEHICLE(ped, v, 0)
  local t = GetGameTimer()
  while ya(N.IS_PED_SITTING_IN_ANY_VEHICLE(ped)) and GetGameTimer() - t < 4000 do Wait(0) end
  Wait(300)
  local lain = diLuar()[k.plat]                -- entitas lain yang tercatat untuk plat ini (salinan / dobel)
  hapusKendaraan(v)
  if lain and lain ~= v and ada(lain) and hash32(N.GET_ENTITY_MODEL(lain)) == hash32(k.model) then hapusKendaraan(lain) end
  if DUNIA and DUNIA.lepas then DUNIA.lepas(k.plat) end   -- lepas lewat PLAT juga, supaya tidak dibuat ulang dari catatan relay
  diLuar()[k.plat] = nil
  k.luar = 0
  VEHICLESHOP.simpan()
  lapor(L.vehicle_in_garage)
end

---------------------------------------------------------------- menu daftar (gaya sama dengan vehicleshop.lua)
local menu = nil
local sibuk = false

local function bukaMenu(m) m.sel = 1; menu = m end

local function gambarMenu()
  local m = menu
  local n = #m.baris
  local tinggi = 0.1 + n * 0.05
  N.DRAW_RECT(0.2, 0.5, 0.36, tinggi, 15, 15, 15, 210)
  teks(m.judul, 0.2, 0.5 - tinggi / 2 + 0.008, 0.45, 255)
  for i, b in ipairs(m.baris) do
    local y = 0.5 - (n * 0.05) / 2 + (i - 1) * 0.05 + 0.02
    local pilih = i == m.sel
    if pilih then N.DRAW_RECT(0.2, y + 0.018, 0.35, 0.045, 240, 240, 240, 255) end
    teks(b.label, 0.2, y, 0.36, pilih and 10 or 230)
  end
end

local function jalankanMenu()
  N.DISABLE_ALL_CONTROL_ACTIONS(0)
  local m = menu
  if tekan(172) then m.sel = (m.sel - 2) % #m.baris + 1 end
  if tekan(173) then m.sel = m.sel % #m.baris + 1 end
  gambarMenu()
  if tekan(202) then
    menu = nil
  elseif tekan(201) then
    local fn = m.baris[m.sel].fn
    menu = nil
    if fn then CreateThread(fn) end
  end
end

---------------------------------------------------------------- aksi per zona
-- ListOwnedCarsMenu: kendaraan milik yang ada di garasi
local function menuAmbil(titik)
  if #daftarMilik() == 0 then lapor(L.garage_no_cars) return end
  local baris = {}
  for _, k in ipairs(daftarMilik()) do
    local st = statusKend(k)
    local label = "| " .. teksPlat(k.plat) .. " - " .. namaModel(k.model) .. " |"
    if st == "garasi" then
      baris[#baris + 1] = { label = label, fn = function()
        sibuk = true
        munculkan(k, titik)
        sibuk = false
      end }
    else
      baris[#baris + 1] = { label = label .. "  (di luar)", fn = function() lapor(L.car_is_out) end }
    end
  end
  bukaMenu({ judul = L.garage_cars, baris = baris })
end

-- StoreOwnedCarsMenu: hanya kendaraan pribadi yang boleh masuk garasi
local function menuSimpan()
  local ped = me()
  if not ya(N.IS_PED_SITTING_IN_ANY_VEHICLE(ped)) then lapor(L.no_vehicle) return end
  local v = N.GET_VEHICLE_PED_IS_IN(ped, false)
  if N.GET_PED_IN_VEHICLE_SEAT(v, -1) ~= ped then lapor(L.driver_seat) return end

  local k = kendaraanPribadi(v)
  if not k then lapor(L.not_personal) return end          -- <== pembatasan: bukan kendaraan pribadi = ditolak

  sibuk = true
  simpanKeGarasi(v, k)                  -- rusak pun boleh disimpan; kerusakannya ikut tersimpan
  sibuk = false
end

-- ReturnOwnedCarsMenu: kendaraan yang hilang / hancur diambil di asuransi
local function menuAsuransi(titik)
  local baris = {}
  for _, k in ipairs(daftarMilik()) do
    if statusKend(k) == "hilang" then
      baris[#baris + 1] = { label = "| " .. teksPlat(k.plat) .. " - " .. namaModel(k.model) .. " | Return", fn = function()
          if JOB.uang() < C.CarPoundPrice then lapor(L.not_enough_money) return end
          sibuk = true
          local lama = diLuar()[k.plat]
          if lama then hapusKendaraan(lama) end              -- bangkai lama (kalau masih ada) dibersihkan dulu
          k.rsk = nil                                     -- tebusan asuransi: kendaraan kembali utuh
          if munculkan(k, titik) then
            JOB.kurangUang(C.CarPoundPrice)
            lapor(L.you_paid .. grup(C.CarPoundPrice))
          end
          sibuk = false
        end }
    end
  end
  if #baris == 0 then lapor(L.pound_no_cars) return end
  bukaMenu({ judul = string.format(L.pound_cars, grup(C.CarPoundPrice)), baris = baris })
end

---------------------------------------------------------------- blip
local blips = {}
local function pasangBlip(pos, info, nama)
  local b = N.ADD_BLIP_FOR_COORD(pos[1] + 0.0, pos[2] + 0.0, pos[3] + 0.0)
  N.SET_BLIP_SPRITE(b, info.Sprite)
  N.SET_BLIP_COLOUR(b, info.Color)
  N.SET_BLIP_DISPLAY(b, info.Display or 2)
  N.SET_BLIP_SCALE(b, info.Scale)
  N.SET_BLIP_AS_SHORT_RANGE(b, info.ShortRange == true)
  N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(nama)
  N.END_TEXT_COMMAND_SET_BLIP_NAME(b)
  BLIP_AMAN[b] = true
  blips[#blips + 1] = b
end

-- nama blip per lokasi: "Garasi_Polisi" -> "Garasi Polisi", "Sandy_Shores" -> "Garasi Sandy Shores", "Los_Santos" -> "Asuransi Los Santos"
local function namaBlip(awalan, g)
  local n = (tostring(g.nama or ""):gsub("_", " "))
  if n == "" then return awalan end
  if n:lower():sub(1, #awalan) == awalan:lower() then return n end
  return awalan .. " " .. n
end

local function pasangSemuaBlip()
  if #blips > 0 or not C.UseCarBlips then return end
  for _, g in ipairs(GARASI_LIST) do pasangBlip(g.Marker, C.GarageBlip, namaBlip("Garasi", g)) end
  for _, g in ipairs(ASURANSI_LIST) do pasangBlip(g.Marker, C.PoundBlip, namaBlip("Asuransi", g)) end
  local hidup = 0
  for _, b in ipairs(blips) do if ya(N.DOES_BLIP_EXIST(b)) then hidup = hidup + 1 end end
  log("garasi: blip dipasang " .. hidup .. "/" .. #blips)
end

-- ada blip yang hilang (dihapus game / script lain)? -> semuanya dipasang ulang
local function blipLengkap()
  for _, b in ipairs(blips) do
    if not ya(N.DOES_BLIP_EXIST(b)) then return false end
  end
  return true
end

local function hapusSemuaBlip()
  for _, b in ipairs(blips) do
    if ya(N.DOES_BLIP_EXIST(b)) then hapusBlipAman(b) end
    BLIP_AMAN[b] = nil
  end
  blips = {}
end

---------------------------------------------------------------- API
GARASI = {}
function GARASI.terbuka() return menu ~= nil or sibuk end

-- dipakai aplikasi GPS di ponsel (phone.lua): kendaraan milik yang tidak ada di garasi.
-- { { plat = "ABC 123", nama = ..., status = "luar" | "hilang", x = , y = , z = } }; x nil = posisi belum diketahui
function GARASI.kendaraanGps()
  local hasil = {}
  for _, k in ipairs(daftarMilik()) do
    local st = statusKend(k)
    if st ~= "garasi" then
      local e = { plat = teksPlat(k.plat), nama = namaModel(k.model), status = st }
      if st == "luar" then
        if DUNIA and DUNIA.posisi then e.x, e.y, e.z = DUNIA.posisi(k.plat) end
        local v = diLuar()[k.plat]
        if not e.x and ada(v) and hash32(N.GET_ENTITY_MODEL(v)) == hash32(k.model) then
          e.x, e.y, e.z = N.GET_ENTITY_COORDS(v, true)
        end
      end
      hasil[#hasil + 1] = e
    end
  end
  return hasil
end

-- titik asuransi (impound) terdekat dari (x, y): nama, x, y
function GARASI.asuransiTerdekat(x, y)
  local dekat, jarak
  for _, g in ipairs(ASURANSI_LIST) do
    local d = (g.Marker[1] - x) ^ 2 + (g.Marker[2] - y) ^ 2
    if not jarak or d < jarak then dekat, jarak = g, d end
  end
  return namaBlip("Asuransi", dekat), dekat.Marker[1], dekat.Marker[2]
end

local function gambarMarker(m, pos)
  N.DRAW_MARKER(m.Type, pos[1], pos[2], pos[3], 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, m.x, m.y, m.z,
    m.r, m.g, m.b, 100, false, true, 2, false, nil, nil, false)
end

---------------------------------------------------------------- loop utama (marker, pesan, tombol)
CreateThread(function()
  local dulu, blipCek = false, 0
  while true do
    if aktif() then
      if not dulu then
        dulu = true
        pasangSemuaBlip()
        log("garasi: siap, " .. #daftarMilik() .. " kendaraan milik")
      end
      pasangSemuaBlip()
      if GetGameTimer() >= blipCek then
        blipCek = GetGameTimer() + 5000
        if not blipLengkap() then hapusSemuaBlip(); pasangSemuaBlip() end
      end

      if sekarat() then
        menu = nil
      else
        local p = me()
        local x, y, z = N.GET_ENTITY_COORDS(p, true)
        local dalamMobil = ya(N.IS_PED_SITTING_IN_ANY_VEHICLE(p))
        local zona, data = nil, nil

        if not menu and not sibuk then
          for _, g in ipairs(GARASI_LIST) do
            local jr = jarak3(x, y, z, g.Marker[1], g.Marker[2], g.Marker[3])
            if jr < C.DrawDistance and not dalamMobil then
              gambarMarker(C.PointMarker, g.Marker)
              if jr < C.PointMarker.x then zona, data = "ambil", g end
            end
            local jr2 = jarak3(x, y, z, g.Deleter[1], g.Deleter[2], g.Deleter[3])
            if jr2 < C.DrawDistance and dalamMobil then
              gambarMarker(C.DeleteMarker, g.Deleter)
              if jr2 < C.DeleteMarker.x then zona, data = "simpan", g end
            end
          end
          local gm = JOB and JOB.garasiMafia and JOB.garasiMafia()     -- garasi mafia: kendaraan pribadi, hanya anggota
          if gm then
            local jr = jarak3(x, y, z, gm.Marker[1], gm.Marker[2], gm.Marker[3])
            if jr < C.DrawDistance then
              local m = dalamMobil and C.DeleteMarker or C.PointMarker
              gambarMarker(m, gm.Spawner)
              if jr < m.x then zona, data = dalamMobil and "simpan" or "ambil", gm end
            end
          end
          local gr = RUMAH and RUMAH.garasi and RUMAH.garasi(x, y, z, C.DrawDistance)   -- garasi rumah: hanya pemiliknya
          if gr then
            local m = dalamMobil and C.DeleteMarker or C.PointMarker
            gambarMarker(m, gr.Spawner)
            if jarak3(x, y, z, gr.Marker[1], gr.Marker[2], gr.Marker[3]) < m.x then
              zona, data = dalamMobil and "simpan" or "ambil", gr
            end
          end
          for _, g in ipairs(ASURANSI_LIST) do
            local jr = jarak3(x, y, z, g.Marker[1], g.Marker[2], g.Marker[3])
            if jr < C.DrawDistance and not dalamMobil then
              gambarMarker(C.PoundMarker, g.Marker)
              if jr < C.PoundMarker.x then zona, data = "asuransi", g end
            end
          end
        end

        if menu then
          jalankanMenu()
        elseif zona and not sibuk then
          teks(zona == "ambil" and L.press_to_enter or (zona == "simpan" and L.press_to_delete or L.press_to_impound),
               0.5, 0.9, 0.42, 255)
          if AKSI and AKSI.tekan() then
            if zona == "ambil" then CreateThread(function() menuAmbil(data) end)
            elseif zona == "simpan" then CreateThread(menuSimpan)
            else CreateThread(function() menuAsuransi(data) end) end
          end
        end
      end
    elseif dulu then                          -- keluar dari Roleplay: bersihkan
      dulu = false
      menu, sibuk = nil, false
      hapusSemuaBlip()
    end
    Wait(0)
  end
end)
