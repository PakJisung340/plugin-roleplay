-- vehicleshop.lua: dealer mobil untuk mode Roleplay. Port dari esx_vehicleshop (versi tanpa EnablePlayerManagement).
--
-- Sama seperti esx_vehicleshop:
--   * Blip dealer (sprite 326) + marker di pintu masuk showroom. Berdiri di marker, tekan D-pad KANAN: buka menu.
--   * Menu = satu baris per kategori. KIRI / KANAN ganti kendaraan di kategori itu (mobil contoh langsung muncul
--     di dalam showroom), X pilih, O keluar. Pilih -> konfirmasi "Tidak / Ya".
--   * Beli: uang tunai dipotong, mobil muncul di depan showroom (ShopOutside) dengan plat acak "LLL NNN",
--     pemain langsung duduk di kursi sopir. Kendaraan tercatat sebagai milik pemain (owned_vehicles).
--   * Jual kembali: bawa mobil milik sendiri ke zona ResellVehicle, tekan D-pad KANAN, dapat ResellPercentage % dari harga.
--   * Showroom memuat IPL shr_int, pemain tak terlihat dan dibekukan selama di dalam showroom (seperti aslinya).
--
-- Beda yang tidak bisa dihindari di PS4 (tidak ada server MySQL / ESX):
--   * Uang = uang tunai job.lua (JOB.uang / JOB.kurangUang / JOB.tambahUang).
--   * owned_vehicles disimpan di database PC (players.json) lewat roleplay.lua (kend_N, plat_N, wrn_N), maks KEND_MAKS.
--   * Plat unik hanya dicek terhadap kendaraan milik pemain sendiri (tidak ada tabel bersama).
--   * Bagian EnablePlayerManagement (pekerjaan cardealer, rental, stok, society) tidak ikut: di aslinya juga mati
--     (Config.EnablePlayerManagement = false). Config-nya tetap ada supaya mudah dibandingkan.

local N = Native

-- REMOVE_BLIP menerima POINTER ke handle blip (Blip*), bukan nilainya. Memberi angka handle langsung = game membaca alamat memori
-- sembarang dan crash (terjadi saat ganti job: blip job lama dihapus). Sama seperti DELETE_VEHICLE: handle di-poke ke buffer dulu.
local bufBlipHapus = native.alloc(4)
local function hapusBlipAman(b)
  native.poke(bufBlipHapus, "i32", b)
  N.REMOVE_BLIP(bufBlipHapus)
end

---------------------------------------------------------------- Config (sama dengan config.lua aslinya)
Config = Config or {}
local C = {}
C.DrawDistance               = 100.0
C.MarkerColor                = { r = 120, g = 120, b = 240 }
C.EnablePlayerManagement     = false
C.EnableOwnedVehicles        = true
C.EnableSocietyOwnedVehicles = false
C.ResellPercentage           = 50
C.LicenseEnable              = false      -- esx_license tidak ada di PS4
C.PlateLetters               = 3
C.PlateNumbers               = 3
C.PlateUseSpace              = true       -- bentuk plat: 'LLL NNN'
-- true = plugin ikut memuat showroom bawaan GTA (IPL shr_int + interior 7170). Matikan (false) kalau kamu sudah
-- memasang MLO car dealer sendiri di lokasi yang sama, supaya tidak dobel (pintu satu bisa dibuka, satunya terkunci).
C.MuatInteriorBawaan         = true

C.Zones = {
  ShopEntering    = { Pos = { x = -33.7, y = -1102.0, z = 25.4 }, Size = { x = 1.5, y = 1.5, z = 1.0 }, Type = 1 },
  ShopInside      = { Pos = { x = -47.5, y = -1097.2, z = 25.4 }, Size = { x = 1.5, y = 1.5, z = 1.0 }, Heading = -20.0, Type = -1 },
  ShopOutside     = { Pos = { x = -28.6, y = -1085.6, z = 25.5 }, Size = { x = 1.5, y = 1.5, z = 1.0 }, Heading = 330.0, Type = -1 },
  BossActions     = { Pos = { x = -32.0, y = -1114.2, z = 25.4 }, Size = { x = 1.5, y = 1.5, z = 1.0 }, Type = -1 },
  GiveBackVehicle = { Pos = { x = -44.6, y = -1080.7, z = 10.6 }, Size = { x = 3.0, y = 3.0, z = 1.0 }, Type = (C.EnablePlayerManagement and 1 or -1) },
  ResellVehicle   = { Pos = { x = -44.6, y = -1080.7, z = 10.6 }, Size = { x = 3.0, y = 3.0, z = 1.0 }, Type = 1 },
}

-- kategori (esx_vehicleshop.sql milik server ini): name, label
local KATEGORI = {
  { name = "compacts",       label = "Compact" },
  { name = "coupes",         label = "Coupes" },
  { name = "motorcycles",    label = "Motos" },
  { name = "muscle",         label = "Muscle" },
  { name = "offroad",        label = "Off Road" },
  { name = "sedans",         label = "Sedans" },
  { name = "sports",         label = "Sports" },
  { name = "sportsclassics", label = "Sports Classics" },
  { name = "super",          label = "Super" },
  { name = "suvs",           label = "Suv" },
  { name = "vans",           label = "Van" },
}

-- tabel `vehicles` (name, model, price, category). Model addon yang belum terpasang di game dilewati dengan pesan di log,
-- sama seperti aslinya ("vehicle ... does not exist"). Tambah / ubah baris sesuai server.
local KENDARAAN = {
  { name = "Blista",          model = "blista",    price = 15000,   category = "compacts" },
  { name = "Brioso R/A",      model = "brioso",    price = 18000,   category = "compacts" },
  { name = "Issi",            model = "issi2",     price = 18000,   category = "compacts" },
  { name = "Panto",           model = "panto",     price = 10000,   category = "compacts" },
  { name = "Prairie",         model = "prairie",   price = 30000,   category = "compacts" },
  { name = "Rhapsody",        model = "rhapsody",  price = 14000,   category = "compacts" },

  { name = "Cognoscenti Cabrio", model = "cogcabrio", price = 55000, category = "coupes" },
  { name = "Exemplar",        model = "exemplar",  price = 32000,   category = "coupes" },
  { name = "F620",            model = "f620",      price = 40000,   category = "coupes" },
  { name = "Felon",           model = "felon",     price = 42000,   category = "coupes" },
  { name = "Jackal",          model = "jackal",    price = 38000,   category = "coupes" },
  { name = "Oracle",          model = "oracle",    price = 55000,   category = "coupes" },
  { name = "Sentinel",        model = "sentinel",  price = 32000,   category = "coupes" },
  { name = "Zion",            model = "zion",      price = 36000,   category = "coupes" },

  { name = "Akuma",           model = "AKUMA",     price = 7500,    category = "motorcycles" },
  { name = "Bagger",          model = "bagger",    price = 13500,   category = "motorcycles" },
  { name = "Bati 801",        model = "bati",      price = 12000,   category = "motorcycles" },
  { name = "BF400",           model = "bf400",     price = 9500,    category = "motorcycles" },
  { name = "Carbon RS",       model = "carbonrs",  price = 18000,   category = "motorcycles" },
  { name = "Daemon",          model = "daemon",    price = 11500,   category = "motorcycles" },
  { name = "Double T",        model = "double",    price = 28000,   category = "motorcycles" },
  { name = "Faggio",          model = "faggio",    price = 1900,    category = "motorcycles" },
  { name = "Hexer",           model = "hexer",     price = 12000,   category = "motorcycles" },
  { name = "Nemesis",         model = "nemesis",   price = 5800,    category = "motorcycles" },
  { name = "PCJ-600",         model = "pcj",       price = 6200,    category = "motorcycles" },
  { name = "Ruffian",         model = "ruffian",   price = 6800,    category = "motorcycles" },
  { name = "Sanchez",         model = "sanchez",   price = 5300,    category = "motorcycles" },
  { name = "Vader",           model = "vader",     price = 7200,    category = "motorcycles" },

  { name = "Blade",           model = "blade",     price = 15000,   category = "muscle" },
  { name = "Buccaneer",       model = "buccaneer", price = 18000,   category = "muscle" },
  { name = "Dominator",       model = "dominator", price = 35000,   category = "muscle" },
  { name = "Dukes",           model = "dukes",     price = 28000,   category = "muscle" },
  { name = "Gauntlet",        model = "gauntlet",  price = 30000,   category = "muscle" },
  { name = "Phoenix",         model = "phoenix",   price = 12500,   category = "muscle" },
  { name = "Sabre Turbo",     model = "sabregt",   price = 20000,   category = "muscle" },
  { name = "Vigero",          model = "vigero",    price = 12500,   category = "muscle" },

  { name = "Bifta",           model = "bifta",     price = 12000,   category = "offroad" },
  { name = "Blazer",          model = "blazer",    price = 6500,    category = "offroad" },
  { name = "Bodhi",           model = "bodhi2",    price = 6500,    category = "offroad" },
  { name = "Dune Buggy",      model = "dune",      price = 8000,    category = "offroad" },
  { name = "Kamacho",         model = "kamacho",   price = 345000,  category = "offroad" },
  { name = "Rebel",           model = "rebel2",    price = 35000,   category = "offroad" },
  { name = "Sandking",        model = "sandking",  price = 55000,   category = "offroad" },

  { name = "Asea",            model = "asea",      price = 5500,    category = "sedans" },
  { name = "Asterope",        model = "asterope",  price = 12000,   category = "sedans" },
  { name = "Fugitive",        model = "fugitive",  price = 12000,   category = "sedans" },
  { name = "Glendale",        model = "glendale",  price = 6500,    category = "sedans" },
  { name = "Ingot",           model = "ingot",     price = 9000,    category = "sedans" },
  { name = "Intruder",        model = "intruder",  price = 7500,    category = "sedans" },
  { name = "Premier",         model = "premier",   price = 8000,    category = "sedans" },
  { name = "Primo",           model = "primo",     price = 9000,    category = "sedans" },
  { name = "Stanier",         model = "stanier",   price = 10000,   category = "sedans" },
  { name = "Stratum",         model = "stratum",   price = 10000,   category = "sedans" },
  { name = "Surge",           model = "surge",     price = 38000,   category = "sedans" },
  { name = "Tailgater",       model = "tailgater", price = 30000,   category = "sedans" },
  { name = "Washington",      model = "washington",price = 9000,    category = "sedans" },

  { name = "Banshee",         model = "banshee",   price = 70000,   category = "sports" },
  { name = "Buffalo",         model = "buffalo",   price = 12000,   category = "sports" },
  { name = "Carbonizzare",    model = "carbonizzare", price = 75000, category = "sports" },
  { name = "Comet",           model = "comet2",    price = 65000,   category = "sports" },
  { name = "Elegy",           model = "elegy2",    price = 38500,   category = "sports" },
  { name = "Feltzer",         model = "feltzer2",  price = 55000,   category = "sports" },
  { name = "Furore GT",       model = "furoregt",  price = 45000,   category = "sports" },
  { name = "Fusilade",        model = "fusilade",  price = 40000,   category = "sports" },
  { name = "Jester",          model = "jester",    price = 65000,   category = "sports" },
  { name = "Massacro",        model = "massacro",  price = 65000,   category = "sports" },
  { name = "Ninef",           model = "ninef",     price = 65000,   category = "sports" },
  { name = "Pariah",          model = "pariah",    price = 1420000, category = "sports" },
  { name = "Rapid GT",        model = "rapidgt",   price = 35000,   category = "sports" },
  { name = "Schwartzer",      model = "schwarzer", price = 80000,   category = "sports" },
  { name = "Sultan",          model = "sultan",    price = 15000,   category = "sports" },
  { name = "Surano",          model = "surano",    price = 50000,   category = "sports" },
  { name = "Verlierer",       model = "verlierer2",price = 70000,   category = "sports" },

  { name = "Casco",           model = "casco",     price = 30000,   category = "sportsclassics" },
  { name = "Coquette Classic",model = "coquette2", price = 40000,   category = "sportsclassics" },
  { name = "JB 700",          model = "jb700",     price = 25000,   category = "sportsclassics" },
  { name = "Pigalle",         model = "pigalle",   price = 20000,   category = "sportsclassics" },
  { name = "Stinger",         model = "stinger",   price = 80000,   category = "sportsclassics" },
  { name = "Stinger GT",      model = "stingergt", price = 75000,   category = "sportsclassics" },
  { name = "Z-Type",          model = "ztype",     price = 220000,  category = "sportsclassics" },

  { name = "Adder",           model = "adder",     price = 900000,  category = "super" },
  { name = "Bullet",          model = "bullet",    price = 90000,   category = "super" },
  { name = "Cheetah",         model = "cheetah",   price = 375000,  category = "super" },
  { name = "Entity XF",       model = "entityxf",  price = 425000,  category = "super" },
  { name = "FMJ",             model = "fmj",       price = 185000,  category = "super" },
  { name = "Infernus",        model = "infernus",  price = 180000,  category = "super" },
  { name = "Osiris",          model = "osiris",    price = 160000,  category = "super" },
  { name = "T20",             model = "t20",       price = 300000,  category = "super" },
  { name = "Turismo R",       model = "turismor",  price = 350000,  category = "super" },
  { name = "Vacca",           model = "vacca",     price = 120000,  category = "super" },
  { name = "Zentorno",        model = "zentorno",  price = 1500000, category = "super" },

  { name = "Baller",          model = "baller2",   price = 40000,   category = "suvs" },
  { name = "Cavalcade",       model = "cavalcade2",price = 55000,   category = "suvs" },
  { name = "Granger",         model = "granger",   price = 50000,   category = "suvs" },
  { name = "Huntley S",       model = "huntley",   price = 40000,   category = "suvs" },
  { name = "Landstalker",     model = "landstalker",price = 35000,  category = "suvs" },
  { name = "Radius",          model = "radi",      price = 29000,   category = "suvs" },
  { name = "Rocoto",          model = "rocoto",    price = 45000,   category = "suvs" },
  { name = "Seminole",        model = "seminole",  price = 25000,   category = "suvs" },
  { name = "XLS",             model = "xls",       price = 32000,   category = "suvs" },

  { name = "Bison",           model = "bison",     price = 45000,   category = "vans" },
  { name = "Bobcat XL",       model = "bobcatxl",  price = 32000,   category = "vans" },
  { name = "Gang Burrito",    model = "gburrito",  price = 45000,   category = "vans" },
  { name = "Journey",         model = "journey",   price = 6500,    category = "vans" },
  { name = "Minivan",         model = "minivan",   price = 13000,   category = "vans" },
  { name = "Paradise",        model = "paradise",  price = 19000,   category = "vans" },
  { name = "Rumpo",           model = "rumpo",     price = 15000,   category = "vans" },
  { name = "Surfer",          model = "surfer",    price = 12000,   category = "vans" },
  { name = "Youga",           model = "youga",     price = 10800,   category = "vans" },
}

local KEND_MAKS = 10          -- jumlah kendaraan milik per pemain (batas ukuran paket simpan di PC)

---------------------------------------------------------------- locale (teks server ini, dari locales/en.lua)
local L = {
  not_enough_money = "uangmu tidak cukup",
  buy_vehicle_shop = "beli %s seharga $%s?",
  car_dealer       = "car Dealership",
  buy_vehicle      = "Beli Kendaraan",
  shop_awaiting    = "kendaraan sedang dimuat, tunggu",
  shop_menu        = "tekan D-pad KANAN untuk mengakses menu",
  no               = "Tidak",
  yes              = "Ya",
  not_yours        = "kendaraan ini bukan milikmu",
  vehicle_purchased= "kamu membeli kendaraan",
  vehicle_belongs  = "kendaraan dengan plat %s sekarang milikmu",
  vehicle_sold_for = "%s terjual seharga $%s",
  sell_menu        = "tekan D-pad KANAN untuk menjual %s seharga $%s",
  garasi_penuh     = "kendaraan milikmu sudah penuh (maks %d), jual satu dulu",
}

---------------------------------------------------------------- alat bantu
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function me() return N.PLAYER_PED_ID() end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function tahan(c) return ya(N.IS_DISABLED_CONTROL_PRESSED(0, c)) end
local function lapor(s) native.notify(s) end
-- notifikasi jual antar pemain: pNotify tema gta (notif.lua)
local function laporJual(s, tipe)
  if NOTIF and NOTIF.kirim then NOTIF.kirim(s, tipe, 6000, "gta") else native.notify(s) end
end
local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end
local function jarak3(ax, ay, az, bx, by, bz) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2) end
local buf = native.alloc(4)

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

local function samaModel(a, b)
  local ia, ib = math.tointeger(a), math.tointeger(b)
  return ia ~= nil and ib ~= nil and (ia & 0xFFFFFFFF) == (ib & 0xFFFFFFFF)
end

local function hapusKendaraan(v)
  if ada(v) then
    if DUNIA and DUNIA.lepasEntitas then DUNIA.lepasEntitas(v) end   -- sengaja dihapus: keluarkan dari catatan dunia
    N.SET_ENTITY_AS_MISSION_ENTITY(v, true, true)
    native.poke(buf, "i32", v)
    N.DELETE_VEHICLE(buf)
  end
end

local function hash(nama) return native.joaat(nama) & 0xFFFFFFFF end

---------------------------------------------------------------- data: kendaraan (tabel `vehicles`) dan milik pemain (`owned_vehicles`)
local OLEH = {}                      -- hash model -> data kendaraan, untuk jual kembali
for _, v in ipairs(KENDARAAN) do OLEH[hash(v.model)] = v end

local milik = {}                     -- { {model = hash, plat = angka, warna = primer*1000+sekunder}, ... }
local termuat = false
local menjual = false       -- sedang proses jual kendaraan ke pemain lain

local function simpanMilik() ROLEPLAY.simpanKend(milik) end

-- plat <-> angka (database hanya menyimpan angka): "ABC 123" -> (A*676+B*26+C)*1000 + 123
local PEMBAGI = 1
for _ = 1, C.PlateNumbers do PEMBAGI = PEMBAGI * 10 end

local function platKeAngka(plat)
  local h, d = tostring(plat):match("^(%a+) ?(%d+)$")
  if not h or #h ~= C.PlateLetters or #d ~= C.PlateNumbers then return nil end
  local n = 0
  for i = 1, #h do n = n * 26 + (h:upper():byte(i) - 65) end
  return n * PEMBAGI + (math.tointeger(tonumber(d)) or 0)
end

local function platDipakai(angka)        -- esx_vehicleshop:isPlateTaken (hanya kendaraan milik pemain ini)
  for _, k in ipairs(milik) do if k.plat == angka then return true end end
  return false
end

local function rand(n) return math.random(0, n - 1) end

-- GeneratePlate(): huruf acak + angka acak, ulang sampai tidak dipakai
local function buatPlat()
  while true do
    local h = ""
    for _ = 1, C.PlateLetters do h = h .. string.char(65 + rand(26)) end
    local d = ""
    for _ = 1, C.PlateNumbers do d = d .. tostring(rand(10)) end
    local teksPlat = h .. (C.PlateUseSpace and " " or "") .. d
    local a = platKeAngka(teksPlat)
    if a and not platDipakai(a) then return teksPlat, a end
    Wait(2)
  end
end

local platSesi = {}                   -- entitas kendaraan -> plat, dicatat saat beli (cadangan: baca langsung dari game)
local diLuar = {}                     -- angka plat -> entitas kendaraan yang sedang keluar (dibeli di sini / dikeluarkan garasi.lua)

local function platKendaraan(v)          -- ESX.Math.Trim(GetVehicleNumberPlateText(v))
  local t = platSesi[v]
  if not t then
    -- GET_VEHICLE_NUMBER_PLATE_TEXT bertipe "int" di tabel nama, jadi dipanggil langsung sebagai string
    local ok, r = pcall(Velora.invoke, 0xB19F50, "string", v)
    if ok and type(r) == "string" then t = r end
  end
  return ((t or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

---------------------------------------------------------------- showroom
local sedangBelanja = false              -- IsInShopMenu
local previewTerakhir = {}               -- LastVehicles
local menu = nil                         -- menu yang sedang terbuka
local tindakan, pesanTindakan, dataTindakan   -- CurrentAction, CurrentActionMsg, CurrentActionData
local sibuk = false

local function hapusPreview()            -- DeleteShopInsideVehicles
  while #previewTerakhir > 0 do
    hapusKendaraan(previewTerakhir[1])
    table.remove(previewTerakhir, 1)
  end
end

local function tungguModel(model, nama)  -- WaitForVehicleToLoad
  if ya(N.HAS_MODEL_LOADED(model)) then return true end
  N.REQUEST_MODEL(model)
  local t = GetGameTimer()
  while not ya(N.HAS_MODEL_LOADED(model)) do
    if GetGameTimer() - t > 6000 then return false end
    teks(L.shop_awaiting, 0.5, 0.9, 0.42, 255)
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    Wait(0)
  end
  return true
end

local function rupiah(n)                        -- 150000000 -> "Rp 150.000.000"
  if not n then return "Hubungi admin" end
  return "Rp " .. grup(n):gsub(",", ".")
end

-- ESX.Game.SpawnLocalVehicle + TaskWarpPedIntoVehicle + FreezeEntityPosition
local function munculkanPreview(data)
  local z = C.Zones.ShopInside
  local model = native.joaat(data.model)
  if not tungguModel(model, data.model) then lapor("model gagal dimuat") return end
  if not sedangBelanja then return end      -- menu sudah ditutup selagi model dimuat: jangan buat mobil contoh
  hapusPreview()
  local v = N.CREATE_VEHICLE(model, z.Pos.x, z.Pos.y, z.Pos.z, z.Heading, false, false, false)
  N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
  if not ada(v) then return end
  N.SET_ENTITY_AS_MISSION_ENTITY(v, true, true)
  previewTerakhir[#previewTerakhir + 1] = v
  if data.resep and RESOURCE.terapkan then RESOURCE.terapkan(v, data.resep) end   -- warna / tuning resource.cfg
  N.SET_PED_INTO_VEHICLE(me(), v, -1)
  N.FREEZE_ENTITY_POSITION(v, true)
end

local function pulangDariShop()          -- kembali ke pintu masuk, pemain terlihat dan bebas lagi
  local p = me()
  local e = C.Zones.ShopEntering.Pos
  N.FREEZE_ENTITY_POSITION(p, false)
  N.SET_ENTITY_VISIBLE(p, true, false)
  N.SET_ENTITY_COORDS_NO_OFFSET(p, e.x, e.y, e.z, false, false, false)
end

local function tutupSemua()              -- keluar dari showroom, apa pun penyebabnya
  menu = nil
  hapusPreview()
  if sedangBelanja then pulangDariShop() end
  sedangBelanja = false
end

---------------------------------------------------------------- menu (gaya sama dengan job.lua; slider kategori seperti ESX menu 'slider')
-- bentuk menu: { judul, tipe = "slider" | "daftar", baris = {...}, sel, ... }
local function bukaMenu(m) m.sel = 1; menu = m end

local function gambarMenu()        -- menu daftar biasa (konfirmasi Tidak / Ya)
  local m = menu
  local n = #m.baris
  local tinggi = 0.1 + n * 0.05
  N.DRAW_RECT(0.17, 0.5, 0.28, tinggi, 15, 15, 15, 210)
  teks(m.judul, 0.17, 0.5 - tinggi / 2 + 0.008, 0.45, 255)
  for i, b in ipairs(m.baris) do
    local y = 0.5 - (n * 0.05) / 2 + (i - 1) * 0.05 + 0.02
    local pilih = i == m.sel
    if pilih then N.DRAW_RECT(0.17, y + 0.018, 0.27, 0.045, 240, 240, 240, 255) end
    teks(b.label, 0.17, y, 0.38, pilih and 10 or 230)
  end
end

local bukaShop, bukaKonfirmasi

-- gambar satu baris slider: nama kendaraan + harga (seperti '%s <span green>$%s</span>')
local function gambarMenuSlider()
  local m = menu
  local n = #m.baris
  local tinggi = 0.1 + n * 0.05
  local cx, lebar = 0.22, 0.40
  N.DRAW_RECT(cx, 0.5, lebar, tinggi, 15, 15, 15, 210)
  teks(m.judul, cx, 0.5 - tinggi / 2 + 0.008, 0.55, 255)
  for i, b in ipairs(m.baris) do
    local y = 0.5 - (n * 0.05) / 2 + (i - 1) * 0.05 + 0.02
    local pilih = i == m.sel
    if pilih then N.DRAW_RECT(cx, y + 0.018, lebar - 0.01, 0.045, 240, 240, 240, 255) end
    local w = pilih and 10 or 230
    teks(b.label, cx - lebar / 2 + 0.01, y, 0.36, w, w, w, true)
    local o = b.opsi[b.nilai + 1]
    if o then
      teks(pilih and "<" or "", cx + 0.02, y, 0.36, w, w, w, true)
      teks(o.nama, cx + 0.035, y, 0.34, w, w, w, true)
      local harga = o.import and rupiah(o.harga) or ("$" .. grup(o.harga))
      if pilih then teks(harga, cx + lebar / 2 - 0.085, y, 0.34, 20, 140, 20, true)
      else teks(harga, cx + lebar / 2 - 0.085, y, 0.34, 60, 220, 60, true) end
    else
      teks("-", cx + 0.035, y, 0.34, w, w, w, true)
    end
  end
end

local function jalankanMenu()
  N.DISABLE_ALL_CONTROL_ACTIONS(0)
  local m = menu
  if m.tipe == "slider" then
    if tekan(172) then m.sel = (m.sel - 2) % #m.baris + 1; if m.saatGanti then CreateThread(function() m.saatGanti(m.baris[m.sel]) end) end end
    if tekan(173) then m.sel = m.sel % #m.baris + 1;       if m.saatGanti then CreateThread(function() m.saatGanti(m.baris[m.sel]) end) end end
    local b = m.baris[m.sel]
    if #b.opsi > 0 then
      if tekan(174) then b.nilai = (b.nilai - 1) % #b.opsi; if m.saatGanti then CreateThread(function() m.saatGanti(b) end) end end
      if tekan(175) then b.nilai = (b.nilai + 1) % #b.opsi; if m.saatGanti then CreateThread(function() m.saatGanti(b) end) end end
    end
    gambarMenuSlider()
  else
    if tekan(172) then m.sel = (m.sel - 2) % #m.baris + 1 end
    if tekan(173) then m.sel = m.sel % #m.baris + 1 end
    gambarMenu()
  end
  if tekan(202) then
    local batal = m.saatBatal
    menu = nil
    if batal then CreateThread(batal) end
  elseif tekan(201) then
    local b = m.baris[m.sel]
    if m.tipe == "slider" then
      if #b.opsi > 0 then CreateThread(function() m.saatPilih(b) end) end
    else
      local fn = b.fn
      menu = nil
      CreateThread(fn)
    end
  end
end

---------------------------------------------------------------- beli
-- spawn mobil di depan showroom, duduk, atur plat, catat kepemilikan
local function keluarkanMobil(data)
  local z = C.Zones.ShopOutside
  local model = native.joaat(data.model)
  if not tungguModel(model, data.model) then return false end
  local v = N.CREATE_VEHICLE(model, z.Pos.x, z.Pos.y, z.Pos.z, z.Heading, false, false, false)
  N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
  if not ada(v) then lapor("kendaraan gagal dibuat") return false end
  N.SET_ENTITY_AS_MISSION_ENTITY(v, true, true)
  N.SET_VEHICLE_ON_GROUND_PROPERLY(v, 5.0)
  N.SET_PED_INTO_VEHICLE(me(), v, -1)
  if BENSIN and BENSIN.set then BENSIN.set(v, 100.0) end            -- mobil baru: tangki penuh (bensin.lua)
  local plat, angka = buatPlat()
  N.SET_VEHICLE_NUMBER_PLATE_TEXT(v, plat)
  platSesi[v] = plat
  diLuar[angka] = v
  if C.EnableOwnedVehicles then
    milik[#milik + 1] = { model = hash(data.model), plat = angka, warna = 0, luar = 1 }   -- luar = di luar garasi
    simpanMilik()
    if DUNIA and DUNIA.daftar then DUNIA.daftar(v, angka) end                           -- tercatat di dunia: tidak boleh hilang
  end
  lapor(L.vehicle_purchased)
  return true
end

-- esx_vehicleshop:buyVehicle (callback server): cukup uang -> potong
local function belanja(data)
  if SIM and SIM.bolehBeli then                                   -- wajib punya SIM (sim.lua): motor butuh SIM motor, lainnya SIM mobil
    local boleh, pesan = SIM.bolehBeli(data.category)
    if not boleh then lapor(pesan) return false end
  end
  if #milik >= KEND_MAKS and C.EnableOwnedVehicles then
    lapor(string.format(L.garasi_penuh, KEND_MAKS))
    return false
  end
  if JOB.uang() >= data.price then
    JOB.kurangUang(data.price)
    return true
  end
  lapor(L.not_enough_money)
  return false
end

bukaKonfirmasi = function(data, menuShop)
  bukaMenu({
    tipe = "daftar",
    judul = string.format(L.buy_vehicle_shop, data.name, grup(data.price)),
    baris = {
      { label = L.no,  fn = function() menu = menuShop end },
      { label = L.yes, fn = function()
          if belanja(data) then
            sedangBelanja = false
            hapusPreview()
            local p = me()
            N.FREEZE_ENTITY_POSITION(p, false)
            N.SET_ENTITY_VISIBLE(p, true, false)
            if not keluarkanMobil(data) then JOB.tambahUang(data.price) end   -- gagal dibuat: uang kembali
          else
            menu = menuShop                                                    -- uang kurang: tetap di menu belanja
          end
        end },
    },
    saatBatal = function() menu = menuShop end,
  })
end

bukaShop = function()
  if SIM and SIM.punya and not (SIM.punya("mobil") or SIM.punya("motor")) then      -- pemain baru belum punya SIM: showroom tidak dibuka
    lapor("Kamu belum punya SIM\nBuat SIM dulu di Sekolah Mengemudi (blip mobil di peta)\nuntuk bisa membeli kendaraan")
    return
  end
  sedangBelanja = true
  local p = me()
  N.FREEZE_ENTITY_POSITION(p, true)
  N.SET_ENTITY_VISIBLE(p, false, false)
  local i = C.Zones.ShopInside.Pos
  N.SET_ENTITY_COORDS_NO_OFFSET(p, i.x, i.y, i.z, false, false, false)

  local perKategori, baris, pertama = {}, {}, nil
  for _, k in ipairs(KATEGORI) do perKategori[k.name] = {} end
  for _, v in ipairs(KENDARAAN) do
    if perKategori[v.category] and ya(N.IS_MODEL_IN_CDIMAGE(native.joaat(v.model))) then
      table.insert(perKategori[v.category], v)
    else
      log("vehicleshop: vehicle \"" .. v.model .. "\" does not exist")
    end
  end
  for _, k in ipairs(KATEGORI) do
    local opsi = {}
    for _, v in ipairs(perKategori[k.name]) do
      opsi[#opsi + 1] = { nama = v.name, harga = v.price, data = v }
      if not pertama then pertama = v end
    end
    baris[#baris + 1] = { label = k.label, nilai = 0, opsi = opsi }
  end
  -- Kendaraan Import (resource.cfg): hanya dilihat, dibeli pakai uang asli lewat admin
  local impor = {}
  for _, d in ipairs(RESOURCE and RESOURCE.kendaraan or {}) do
    if ya(N.IS_MODEL_IN_CDIMAGE(native.joaat(d.model))) then
      local data = { model = d.model, name = d.label, resep = d }
      impor[#impor + 1] = { nama = d.label, harga = d.harga, data = data, import = true }
      if not pertama then pertama = data end
    end
  end
  baris[#baris + 1] = { label = "Kendaraan Import", nilai = 0, opsi = impor }
  if not pertama then
    lapor("tidak ada kendaraan yang bisa dijual")
    tutupSemua()
    return
  end

  local m
  m = {
    tipe = "slider",
    judul = L.car_dealer,
    baris = baris,
    saatPilih = function(b)
      local o = b.opsi[b.nilai + 1]
      if o.import then
        lapor(o.nama .. " - " .. rupiah(o.harga) .. "\nbeli pakai uang asli, hubungi admin")
        return
      end
      bukaKonfirmasi(o.data, m)
    end,
    saatBatal = function() tutupSemua(); tindakan, pesanTindakan, dataTindakan = "shop_menu", L.shop_menu, {} end,
    saatGanti = function(b)
      local o = b.opsi[b.nilai + 1]
      if o then munculkanPreview(o.data) end
    end,
  }
  bukaMenu(m)
  munculkanPreview(pertama)
end

---------------------------------------------------------------- jual kembali (esx_vehicleshop:resellVehicle)
local function cariMilik(angkaPlat, model)
  for i, k in ipairs(milik) do
    if k.plat == angkaPlat and (k.model & 0xFFFFFFFF) == (model & 0xFFFFFFFF) then return i end
  end
end

local function jualKembali(d)
  local angka = platKeAngka(d.plat)
  local idx = angka and cariMilik(angka, d.model)
  if not idx then lapor(L.not_yours) return end
  diLuar[angka] = nil
  table.remove(milik, idx)
  simpanMilik()
  JOB.tambahUang(d.harga)
  hapusKendaraan(d.kendaraan)
  lapor(string.format(L.vehicle_sold_for, d.label, grup(d.harga)))
end

---------------------------------------------------------------- zona (marker masuk / keluar, DrawMarker, hasEnteredMarker)
local blip
local zonaTerakhir, didalamZona = nil, false

local function masukZona(nama)
  if nama == "ShopEntering" then
    tindakan, pesanTindakan, dataTindakan = "shop_menu", L.shop_menu, {}
  elseif nama == "ResellVehicle" then
    local p = me()
    if ya(N.IS_PED_SITTING_IN_ANY_VEHICLE(p)) then
      local v = N.GET_VEHICLE_PED_IS_IN(p, false)
      if N.GET_PED_IN_VEHICLE_SEAT(v, -1) == p then
        local model = N.GET_ENTITY_MODEL(v)
        local data = OLEH[(math.tointeger(model) or 0) & 0xFFFFFFFF]
        if data then
          local harga = math.floor(data.price / 100 * C.ResellPercentage + 0.5)
          tindakan = "resell_vehicle"
          pesanTindakan = string.format(L.sell_menu, data.name, grup(harga))
          dataTindakan = { kendaraan = v, label = data.name, harga = harga, model = math.tointeger(model) & 0xFFFFFFFF, plat = platKendaraan(v) }
        end
      end
    end
  end
end

local function keluarZona()
  if not sedangBelanja then menu = nil end
  tindakan = nil
end

local function pasangBlip()
  if blip and ya(N.DOES_BLIP_EXIST(blip)) then return end
  local z = C.Zones.ShopEntering.Pos
  blip = N.ADD_BLIP_FOR_COORD(z.x, z.y, z.z)
  N.SET_BLIP_SPRITE(blip, 326)
  N.SET_BLIP_DISPLAY(blip, 4)
  N.SET_BLIP_SCALE(blip, 0.7)
  N.SET_BLIP_AS_SHORT_RANGE(blip, true)
  N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(L.car_dealer)
  N.END_TEXT_COMMAND_SET_BLIP_NAME(blip)
  BLIP_AMAN[blip] = true
end

local function hapusBlip()
  if blip and ya(N.DOES_BLIP_EXIST(blip)) then hapusBlipAman(blip) end
  if blip then BLIP_AMAN[blip] = nil end
  blip = nil
end

-- IPL showroom (shr_int) dan interiornya. Dipanggil tiap putaran loop (dibatasi 3 detik): peta bisa berganti di tengah
-- sesi (motel / rumah memanggil ON_ENTER_MP), jadi IPL dan lantainya dicek ulang, bukan dimuat sekali saja.
local interiorCek, interiorId = 0, nil
local function siapkanInterior()
  if not C.MuatInteriorBawaan or GetGameTimer() < interiorCek then return end
  interiorCek = GetGameTimer() + 3000
  local ok, err = pcall(function()
    local baru = not ya(N.IS_IPL_ACTIVE("shr_int"))
    if baru then
      N.REMOVE_IPL("fakeint")           -- tampak depan palsu tanpa lantai
      N.REQUEST_IPL("shr_int")
    end
    local p = C.Zones.ShopInside.Pos
    local id = N.GET_INTERIOR_AT_COORDS(p.x, p.y, p.z + 1.0)
    if not id or id == 0 then id = 7170 end
    if not ya(N.IS_VALID_INTERIOR(id)) then return end
    if baru or id ~= interiorId then
      interiorId = id
      N.PIN_INTERIOR_IN_MEMORY(id)
      N.ACTIVATE_INTERIOR_ENTITY_SET(id, "csr_beforeMission")
      N.ACTIVATE_INTERIOR_ENTITY_SET(id, "shutter_open")
      N.REFRESH_INTERIOR(id)
      log("vehicleshop: interior showroom = " .. tostring(id))
    end
  end)
  if not ok then log("vehicleshop: interior gagal: " .. tostring(err)) end
end

VEHICLESHOP = {}
function VEHICLESHOP.terbuka() return menu ~= nil or sedangBelanja or menjual end
function VEHICLESHOP.milik() return milik end
function VEHICLESHOP.siap() return termuat end          -- daftar milik sudah dimuat (pajak.lua)
function VEHICLESHOP.diShowroom() return sedangBelanja end   -- dibaca roleplay.lua: selama memilih, disembunyikan dari pemain lain
-- dipakai garasi.lua (garasi hanya menerima kendaraan yang tercatat di daftar milik ini)
function VEHICLESHOP.simpan() simpanMilik() end
function VEHICLESHOP.diLuar() return diLuar end
function VEHICLESHOP.platKeAngka(plat) return platKeAngka(plat) end
function VEHICLESHOP.platKendaraan(v) return platKendaraan(v) end
function VEHICLESHOP.catatPlat(v, plat) platSesi[v] = plat end
-- dipakai jisung_admin.lua (menu admin: Beri kendaraan): katalog dealer dan pemberian kendaraan ke garasi pemain ini.
function VEHICLESHOP.katalog() return KATEGORI, KENDARAAN end
-- kendaraan masuk daftar milik (status di garasi, plat baru), sama seperti hasil beli lalu disimpan. true kalau diproses.
-- platCustom (opsional): "ABC 123" / "abc123"; kosong = plat acak
function VEHICLESHOP.beri(id, siapa, platCustom)    -- id = id= di resource.cfg
  if not aktif() then return false end
  local model, data, warna = id, nil, 0
  for _, d in ipairs(RESOURCE and RESOURCE.kendaraan or {}) do
    if d.id == id then
      model, data = d.model, { name = d.label }
      if d.acak then local w = math.random(0, 160); warna = w * 1000 + w + 1
      elseif d.warna[1] then warna = d.warna[1] * 1000 + (d.warna[2] or d.warna[1]) + 1 end
      break
    end
  end
  if not data then                       -- kendaraan dealer (admin memberi ke pemain online)
    for _, v in ipairs(KENDARAAN) do if v.model == id then data = v break end end
  end
  local angkaCustom
  if platCustom then
    angkaCustom = platKeAngka(platCustom)
    if not angkaCustom then lapor("plat harus 3 huruf + 3 angka, contoh ABC 123"); return false end
    if platDipakai(angkaCustom) then lapor("plat " .. VEHICLESHOP.angkaKePlat(angkaCustom) .. " sudah dipakai"); return false end
  end
  if not data then lapor("kendaraan tidak dikenal: " .. tostring(model)); return false end
  if #milik >= KEND_MAKS then lapor(string.format(L.garasi_penuh, KEND_MAKS)); return false end
  if not ya(N.IS_MODEL_IN_CDIMAGE(native.joaat(model))) then lapor(data.name .. " belum terpasang di game"); return false end
  CreateThread(function()
    local angka = angkaCustom
    if not angka then local _; _, angka = buatPlat() end
    if #milik >= KEND_MAKS or platDipakai(angka) then return end
    milik[#milik + 1] = { model = hash(model), plat = angka, warna = warna, luar = 0 }
    simpanMilik()
    lapor((siapa or "admin") .. " memberimu " .. data.name .. "\nambil di Garasi, plat " .. VEHICLESHOP.angkaKePlat(angka))
  end)
  return true
end
-- kendaraan langsung muncul di koordinat pos ({x,y,z,h}), TIDAK masuk garasi: sama seperti keluarkanMobil (hasil beli) dan pemain hanya
-- dimasukkan ke kendaraan kalau naik = true. Tercatat sebagai milik pemain (status di luar garasi, plat baru) sehingga bisa disimpan ke garasi nanti.
-- Dipanggil dari thread (menunggu model dimuat). true kalau kendaraan berhasil dibuat.
function VEHICLESHOP.beriLangsung(model, pos, siapa, naik)
  if not aktif() then return false end
  local data
  for _, v in ipairs(KENDARAAN) do if v.model == model then data = v break end end
  if not data then lapor("kendaraan tidak dikenal: " .. tostring(model)); return false end
  if C.EnableOwnedVehicles and #milik >= KEND_MAKS then lapor(string.format(L.garasi_penuh, KEND_MAKS)); return false end
  local hm = native.joaat(model)
  if not ya(N.IS_MODEL_IN_CDIMAGE(hm)) then lapor(data.name .. " belum terpasang di game"); return false end
  if not tungguModel(hm, model) then return false end
  local v = N.CREATE_VEHICLE(hm, pos.x, pos.y, pos.z, pos.h or 0.0, false, false, false)
  N.SET_MODEL_AS_NO_LONGER_NEEDED(hm)
  if not ada(v) then lapor("kendaraan gagal dibuat"); return false end
  N.SET_ENTITY_AS_MISSION_ENTITY(v, true, true)
  N.SET_VEHICLE_ON_GROUND_PROPERLY(v, 5.0)
  if BENSIN and BENSIN.set then BENSIN.set(v, 100.0) end            -- tangki penuh (bensin.lua)
  local plat, angka = buatPlat()
  N.SET_VEHICLE_NUMBER_PLATE_TEXT(v, plat)
  platSesi[v] = plat
  diLuar[angka] = v
  if C.EnableOwnedVehicles then
    milik[#milik + 1] = { model = hash(model), plat = angka, warna = 0, luar = 1 }   -- luar = di luar garasi
    simpanMilik()
    if DUNIA and DUNIA.daftar then DUNIA.daftar(v, angka) end
  end
  if naik then
    N.SET_PED_INTO_VEHICLE(N.PLAYER_PED_ID(), v, -1)       -- langsung jadi pengendara
    N.SET_VEHICLE_ENGINE_ON(v, true, true, false)
  end
  lapor((siapa or "admin") .. " memberimu " .. data.name .. "\nplat " .. VEHICLESHOP.angkaKePlat(angka))
  return true
end
function VEHICLESHOP.dataModel(model)            -- nama di garasi: katalog dealer, lalu resource.cfg
  local h = (math.tointeger(model) or 0) & 0xFFFFFFFF
  if OLEH[h] then return OLEH[h] end
  for _, d in ipairs(RESOURCE and RESOURCE.kendaraan or {}) do
    if (native.joaat(d.model) & 0xFFFFFFFF) == h then return { name = d.label } end
  end
end
function VEHICLESHOP.angkaKePlat(n)       -- kebalikan platKeAngka: angka -> "ABC 123"
  local d = n % PEMBAGI
  local h = (n - d) // PEMBAGI
  local t = ""
  for _ = 1, C.PlateLetters do t = string.char(65 + h % 26) .. t; h = h // 26 end
  return t .. (C.PlateUseSpace and " " or "") .. string.format("%0" .. C.PlateNumbers .. "d", d)
end

---------------------------------------------------------------- jual kendaraan pribadi ke pemain lain (R3 > Jual)
-- Penjual: "jual_mobil <model> <plat> <warna> <bbm> <rsk>"  ->  pembeli menambah ke daftar miliknya, lalu membalas
-- "jual_ok <plat>" (atau "jual_tolak <plat> <alasan>"). relay.py memindahkan pemilik mobil di dunia saat melihat jual_ok.
local menunggu = {}          -- plat -> { id = pembeli, nama = , k = entri milik } (belum dibalas)
local diterima = {}          -- plat -> id penjual (kiriman ulang paket tidak menambah dua kali)

local function teksLayar(str, y, skala)
  N.SET_TEXT_FONT(4); N.SET_TEXT_SCALE(skala, skala); N.SET_TEXT_COLOUR(255, 255, 255, 255)
  N.SET_TEXT_CENTRE(true); N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(0.5, y)
end

local function ketikId()
  N.DISPLAY_ONSCREEN_KEYBOARD(0, "FMMC_KEY_TIP8", "", "", "", "", "", 4)
  local status = 0
  while status == 0 do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    teksLayar("Ketik ID pemain yang menerima kendaraan", 0.10, 0.45)
    Wait(0)
    status = N.UPDATE_ONSCREEN_KEYBOARD()
  end
  if status ~= 1 then return nil end
  return math.tointeger(tonumber(tostring(N.GET_ONSCREEN_KEYBOARD_RESULT()):match("^%s*(%d+)%s*$")))
end

local function cariPemain(no)
  local versi = ROLEPLAY.versiDaftar()
  ROLEPLAY.mintaDaftar()
  local t = GetGameTimer()
  while ROLEPLAY.versiDaftar() == versi and GetGameTimer() - t < 3000 do Wait(50) end
  if ROLEPLAY.versiDaftar() == versi then return nil, "server tidak merespons" end
  for _, p in ipairs(ROLEPLAY.daftar() or {}) do
    if p.no == no then return p end
  end
  return nil, "tidak ada pemain online dengan ID " .. no
end

local function konfirmasi(judul, ket)
  local t = GetGameTimer()
  while aktif() do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    N.DRAW_RECT(0.5, 0.5, 0.52, 0.18, 0, 0, 0, 210)
    teksLayar(judul, 0.43, 0.45)
    teksLayar(ket, 0.485, 0.36)
    teksLayar("X: Jual     O: Batal", 0.54, 0.34)
    if GetGameTimer() - t > 300 then
      if ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, 201)) then return true end
      if ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, 202)) then return false end
    end
    Wait(0)
  end
  return false
end

-- kendaraan yang sedang kunaiki -> entri milik (nil = bukan kendaraan pribadiku)
local function milikDinaiki()
  local ped = me()
  if not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then return nil, "Naik ke kendaraan pribadimu dulu" end
  local v = N.GET_VEHICLE_PED_IS_IN(ped, false)
  local angka = platKeAngka(platKendaraan(v))
  local idx = angka and cariMilik(angka, N.GET_ENTITY_MODEL(v))
  if not idx then return nil, L.not_yours end
  return milik[idx]
end

local function prosesJual()
  local k, galat = milikDinaiki()
  if not k then lapor(galat); return end
  if menunggu[k.plat] then lapor("penjualan kendaraan ini masih diproses") end
  local no = ketikId()
  if not no then return end
  local p, salah = cariPemain(no)
  if not p then lapor(salah); return end
  local nama = (VEHICLESHOP.dataModel(k.model) or {}).name or "Kendaraan"
  local plat = VEHICLESHOP.angkaKePlat(k.plat)
  if not konfirmasi("Jual " .. nama .. " (" .. plat .. ")", "ke [" .. no .. "] " .. p.nama .. "  -  kepemilikan langsung pindah") then return end
  k, galat = milikDinaiki()                              -- dicek lagi: bisa sudah turun selagi mengetik
  if not k or VEHICLESHOP.angkaKePlat(k.plat) ~= plat then lapor(galat or "kendaraan berubah, batal"); return end
  local angka = k.plat
  local bbm = (BENSIN and BENSIN.dapat and BENSIN.dapat(N.GET_VEHICLE_PED_IS_IN(me(), false))) or k.bbm or 100
  menunggu[angka] = { id = p.id, nama = p.nama, k = k }
  local paket = string.format("jual_mobil %d %d %d %d %s", k.model, angka, k.warna or 0, math.floor(bbm), k.rsk or "-")
  for _ = 1, 5 do                                        -- diulang: paket UDP bisa hilang
    if not menunggu[angka] then return end
    ROLEPLAY.kirimJob(paket, p.id)
    local t = GetGameTimer()
    while menunggu[angka] and GetGameTimer() - t < 1200 do Wait(100) end
  end
  if menunggu[angka] then lapor("tidak ada balasan dari " .. p.nama .. "\ncek lagi garasimu sebentar lagi") end
end

function VEHICLESHOP.jualPemain()
  if menjual or not aktif() or not termuat then return end
  menjual = true
  CreateThread(function()
    local ok, err = pcall(prosesJual)
    if not ok then log("vehicleshop: galat jual: " .. tostring(err)) end
    menjual = false
  end)
end

-- dipanggil job.lua: aku yang menerima kendaraan
function VEHICLESHOP.terimaJual(t, dari)
  local model, angka = math.tointeger(tonumber(t[2])), math.tointeger(tonumber(t[3]))
  if not (model and angka and dari and termuat) then return end
  local function balas(s) ROLEPLAY.kirimJob(s, dari) end
  if diterima[angka] == dari and cariMilik(angka, model) then balas("jual_ok " .. angka); return end
  if platDipakai(angka) then balas("jual_tolak " .. angka .. " plat"); return end
  if #milik >= KEND_MAKS then
    balas("jual_tolak " .. angka .. " penuh")
    laporJual(string.format(L.garasi_penuh, KEND_MAKS), "error")
    return
  end
  milik[#milik + 1] = { model = model, plat = angka, warna = math.tointeger(tonumber(t[4])) or 0,
                        bbm = tonumber(t[5]), rsk = (t[6] ~= "-") and t[6] or nil, luar = 1 }
  diLuar[angka] = 0                                      -- mobilnya masih di luar garasi
  diterima[angka] = dari
  simpanMilik()
  if DUNIA and DUNIA.milikUbah then DUNIA.milikUbah(angka, true) end
  balas("jual_ok " .. angka)
  laporJual(string.format(L.vehicle_belongs, VEHICLESHOP.angkaKePlat(angka)), "success")
end

-- dipanggil job.lua: balasan dari penerima
function VEHICLESHOP.balasanJual(cmd, t, dari)
  local angka = math.tointeger(tonumber(t[2]))
  local m = angka and menunggu[angka]
  if not (m and m.id == dari) then return end
  menunggu[angka] = nil
  if cmd == "jual_tolak" then
    laporJual("gagal: " .. (t[3] == "penuh" and ("garasi " .. m.nama .. " penuh") or (m.nama .. " sudah punya plat yang sama")), "error")
    return
  end
  local idx = cariMilik(angka, m.k.model)
  if idx then table.remove(milik, idx) end
  diLuar[angka] = nil
  diterima[angka] = nil
  simpanMilik()
  if DUNIA and DUNIA.milikUbah then DUNIA.milikUbah(angka, false) end
  laporJual("kendaraan " .. VEHICLESHOP.angkaKePlat(angka) .. " sekarang milik " .. m.nama, "success")
end

---------------------------------------------------------------- loop utama
CreateThread(function()
  pcall(function() math.randomseed(GetGameTimer()) end)
  local dulu = false
  while true do
    if aktif() then
      if not dulu then
        dulu = true
        local awal = ROLEPLAY.kendAwal and ROLEPLAY.kendAwal()
        milik = {}
        diLuar = {}
        for _, k in ipairs(awal or {}) do
          milik[#milik + 1] = k
          -- terakhir kali masih di luar garasi (server mati / keluar tanpa menyimpan): dianggap hilang -> Asuransi.
          -- 0 = penanda "keluar tapi entitasnya tidak ada"; garasi.lua membaca ini sebagai status "hilang".
          if (k.luar or 0) == 1 then diLuar[k.plat] = 0 end
        end
        termuat = true
        pasangBlip()
        log("vehicleshop: dimuat " .. #milik .. " kendaraan milik")
      end
      pasangBlip()
      siapkanInterior()

      if sekarat() then
        if sedangBelanja or menu then tutupSemua() end
        tindakan = nil
      else
        local p = me()
        local x, y, z = N.GET_ENTITY_COORDS(p, true)
        local masuk, zonaIni = false, nil
        if not sedangBelanja then
          for nama, zn in pairs(C.Zones) do
            if (nama == "GiveBackVehicle" or nama == "BossActions") and not C.EnablePlayerManagement then goto lanjut end
            local jr = jarak3(x, y, z, zn.Pos.x, zn.Pos.y, zn.Pos.z)
            if jr < C.DrawDistance then
              if zn.Type ~= -1 and jr < 40.0 then
                N.DRAW_MARKER(zn.Type, zn.Pos.x, zn.Pos.y, zn.Pos.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, zn.Size.x, zn.Size.y, zn.Size.z,
                  C.MarkerColor.r, C.MarkerColor.g, C.MarkerColor.b, 100, false, true, 2, false, nil, nil, false)
              end
              if jr < zn.Size.x then masuk, zonaIni = true, nama end
            end
            ::lanjut::
          end
          if (masuk and not didalamZona) or (masuk and zonaTerakhir ~= zonaIni) then
            didalamZona, zonaTerakhir = true, zonaIni
            masukZona(zonaIni)
          end
          if not masuk and didalamZona then
            didalamZona = false
            keluarZona()
          end
        end

        if menu then
          jalankanMenu()
        elseif tindakan and not sibuk then
          teks(pesanTindakan, 0.5, 0.9, 0.42, 255)
          if AKSI and AKSI.tekan() then
            local t, d = tindakan, dataTindakan
            tindakan = nil
            if t == "shop_menu" then CreateThread(bukaShop)
            elseif t == "resell_vehicle" then CreateThread(function() jualKembali(d) end) end
          end
        end
      end
    elseif dulu then                          -- keluar dari Roleplay: bersihkan
      dulu, termuat = false, false
      tutupSemua()
      tindakan, didalamZona, zonaTerakhir = nil, false, nil
      hapusBlip()
      milik = {}
      diLuar = {}
    end
    Wait(0)
  end
end)
