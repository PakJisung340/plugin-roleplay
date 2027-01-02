-- job.lua: sistem job untuk mode Roleplay. Jadwal, uang, dan dua belas job:
--   1 Polisi   2 Mechanic   3 Medis   4 Taxi   5 Pedagang                      (whitelist)
--   6 Penebang Kayu  7 Nelayan  8 Penambang  9 Pengolah Minyak  10 Reporter  11 Tukang Jagal  12 Penjahit
--                                                                           (bebas, port esx_joblisting + esx_jobs)
-- Fitur diadaptasi dari esx_policejob (lucky_polisi), esx_ambulancejob, esx_mechanicjob, esx_taxijob, lucky_pedagang.
--
-- Cara pakai di game (tombol PS4):
--   * Job 1-5 WHITELIST: didapat dari admin (menu jisung_admin > Player List > Atur job) atau direkrut oleh
--     pemain yang sudah ada di job itu (L1 + SEGITIGA dekat teman > "Rekrut teman").
--   * Job 6-12 BEBAS (esx_joblisting): pilih sendiri di Job Center (D-pad KANAN di lingkaran Job Center, atau di
--     kantor Arcadius lewat pekerjaan.lua). Isi kerjanya (zona, kendaraan, item) ada di pekerjaan.lua.
--   * Markas job (ikon di peta): berdiri di lingkaran, tekan D-pad KANAN: duty ON/OFF, pilih kendaraan, simpan kendaraan, armory.
--   * Helipad polisi (lingkaran kedua di markas polisi): ambil helikopter saat duty.
--   * L1 + SEGITIGA di mana saja: menu job (info, rekrut, tagihan, menu khusus job).
--   * Di lapangan, D-pad KANAN dekat teman / kendaraan = aksi job:
--       Polisi   : interaksi warga (cek ID, borgol, seret, masukkan/keluarkan mobil, denda), interaksi kendaraan
--                  (buka kunci, sita), taruh objek (kerucut, barikade, paku ban).
--       Medis    : tolong pasien (revive), obati kecil / besar, masukkan ke ambulans.
--       Mechanic : perbaiki, bersihkan, buka kunci, sita, flatbed (naik/turun kendaraan), taruh objek.
--       Taxi     : argo untuk teman (pemain lain) yang naik taxi.
--       Pedagang : jual barang ke teman.
--   * Warung Umum (lingkaran hijau + ikon toko di peta): siapa pun bisa beli makanan dan minuman, masuk inventory.
--   * Warung Pedagang (job Pedagang): blip tampil untuk semua warga; lingkarannya hanya untuk Pedagang.
--   * Semua job murni antar pemain: tidak ada misi dan tidak ada interaksi dengan NPC.
--   * Blip markas / Job Center tampil di peta sejak pemain masuk server (tidak menunggu set job).
--   * Menu: atas/bawah pilih, X ok, O kembali.
--
-- Uang dan job tersimpan di database PC (players.json) bersama karakter lewat roleplay.lua.
-- Pesan antar pemain lewat relay (paket "J", huruf/angka/spasi saja, maks 80 karakter). Semua angka dan lokasi ada di bagian pengaturan.

local N = Native

-- REMOVE_BLIP menerima POINTER ke handle blip (Blip*), bukan nilainya. Memberi angka handle langsung = game membaca alamat memori
-- sembarang dan crash (terjadi saat ganti job: blip job lama dihapus). Sama seperti DELETE_VEHICLE: handle di-poke ke buffer dulu.
local bufBlipHapus = native.alloc(4)
local function hapusBlipAman(b)
  native.poke(bufBlipHapus, "i32", b)
  N.REMOVE_BLIP(bufBlipHapus)
end

---------------------------------------------------------------- pengaturan
local START_UANG     = 2000        -- uang pemain baru
local GAJI_MS        = 600000     -- gaji dibayar tiap ini selama duty (10 menit)
local TOMBOL_MENU    = 204        -- SEGITIGA: dipakai hanya bersama L1 (menu job). Tombol aksi: AKSI.tekan() di bawah
local RADIUS         = 1.8        -- jarak berdiri di lingkaran
local TARIF_DASAR    = 200         -- taxi (antar teman): argo awal
local TARIF_METER    = 1.0       -- taxi (antar teman): tambahan per meter ($8 per 100 m)
-- obati kecil = darah + maksimal/8, obati besar = penuh (esx_ambulancejob:heal 'small' / 'big')
local BORGOL_MAKS_MS = 600000     -- borgol lepas sendiri setelah ini
local TAWARAN_MS     = 25000      -- tawaran / tagihan hangus setelah ini
-- (HUD job kini digambar ala esx_customui di gambarHud; uang tidak ditampilkan)

local OBJEK_MAKS     = 12         -- jumlah objek (kerucut, barikade, paku ban) yang boleh terpasang sekaligus
local TAGIHAN        = { 500, 1000, 2500, 5000, 10000 }

local JOBCENTER = { x = -429.15, y = 1110.83, z = 326.7, sprite = 351 }   -- Galileo (pintu gedung San Andreas Times; sebelumnya Legion Square)

-- id = urutan. base = lingkaran markas. armada = { { model, nama }, ... } (model addon yang belum terpasang akan ditolak sendiri).
local JOBS = {
  { id = 1, nama = "Polisi",   blip = "Kantor Polisi",       gaji = 2500, sprite = 60,  warna = 3,  base = { x = 454.6,  y = -1017.4, z = 28.4 },
    armada = { { "police", "Mobil patroli" }, { "police2", "Patroli Buffalo" }, { "police3", "Patroli Interceptor" },
               { "policeb", "Motor polisi" }, { "riot", "Mobil huru-hara" },
               { "mazda6", "Sedan polisi (addon)" }, { "r1200rtp", "Motor polantas (addon)" } },
    heli = { model = "polmav", nama = "Helikopter polisi", ambil = { x = 461.1, y = -981.5, z = 43.6 },
             spawn = { x = 449.5, y = -981.2, z = 43.7, h = 92.6 } } },
  { id = 2, nama = "Mechanic", blip = "Bengkel Mechanic",    gaji = 2000, sprite = 446, warna = 47, base = { x = -347.3, y = -133.4,  z = 39.0 },
    armada = { { "flatbed", "Truk derek (flatbed)" }, { "towtruck", "Mobil derek" }, { "slamvan3", "SlamVan" } } },
  { id = 3, nama = "Medis",    blip = "Rumah Sakit Pillbox", gaji = 2500, sprite = 61,  warna = 1,  base = { x = 299.3,  y = -582.3,  z = 43.26 },
    spawn = { x = 294.4, y = -585.6, z = 43.2, h = 338.6 },   -- kendaraan medis muncul di depan Pillbox Hill Medical Center
    armada = { { "ambulance", "Ambulans" } } },
  { id = 4, nama = "Taxi",     blip = "Pangkalan Taxi",      gaji = 1500, sprite = 198, warna = 5,  base = { x = 909.5,  y = -177.0,  z = 74.2 },
    armada = { { "taxi", "Taxi" } } },
  { id = 5, nama = "Pedagang", blip = "Warung Pedagang", gaji = 1000, sprite = 93,  warna = 17, base = { x = 195.2,  y = -934.0,  z = 30.7 },
    blipPos = { x = -695.6131, y = 5802.02148, z = 16.6521 },   -- blip peta: tampil untuk semua warga
    gudang = { x = -684.8158, y = 5792.74561, z = 16.6521 },     -- ambil barang jualan gratis (khusus Pedagang duty)
    armada = { { "bodhi2", "Tahu bulat" }, { "cruiser", "Sepeda cilok" } } },
  -- Job bebas (esx_jobs): bebas = true -> boleh dipilih sendiri di Job Center, tanpa gaji tetap (penghasilan dari mengantar barang),
  -- base = ruang ganti (duty ON/OFF di markas). Zona kerja, kendaraan, dan item ada di pekerjaan.lua. blip markas dipasang pekerjaan.lua.
  { id = 6,  nama = "Penebang Kayu",   bebas = true, gaji = 0, sprite = 237, warna = 4, blip = "Ruang Ganti Penebang",
    base = { x = 1200.63, y = -1276.87, z = 34.38 } },
  { id = 7,  nama = "Nelayan",         bebas = true, gaji = 0, sprite = 68,  warna = 38, blip = "Ruang Ganti Nelayan",
    base = { x = 868.39, y = -1639.75, z = 29.33 } },
  { id = 8,  nama = "Penambang",       bebas = true, gaji = 0, sprite = 318, warna = 5, blip = "Ruang Ganti Penambang",
    base = { x = 892.35, y = -2172.77, z = 31.28 } },
  { id = 9,  nama = "Pengolah Minyak", bebas = true, gaji = 0, sprite = 436, warna = 5, blip = "Ruang Ganti Pengolah Minyak",
    base = { x = 557.93, y = -2327.9, z = 4.82 } },
  { id = 10, nama = "Reporter",        bebas = true, gaji = 0, sprite = 184, warna = 1, blip = "San Andreas Times", tanpaDuty = true,
    base = { x = -583.8, y = -933.94, z = 23.88 } },
  { id = 11, nama = "Tukang Jagal",    bebas = true, gaji = 0, sprite = 256, warna = 5, blip = "Ruang Ganti Tukang Jagal",
    base = { x = -1071.13, y = -2003.78, z = 14.78 } },
  { id = 12, nama = "Penjahit",        bebas = true, gaji = 0, sprite = 366, warna = 4, blip = "Ruang Ganti Penjahit",
    base = { x = 706.73, y = -960.9, z = 29.39 } },
}
-- Job 13-17 = MAFIA. Nama dan markas dikirim relay.py (diatur admin lewat admin_gui.py tab Mafia); "aktif" false = slot belum dibuat.
for id = 13, 17 do
  JOBS[id] = { id = id, nama = "Mafia " .. (id - 12), mafia = true, aktif = false, gaji = 0, sprite = 84, warna = 40,
    armada = { { "schafter3", "Sedan" }, { "btype", "Roosevelt" }, { "sandking", "4x4" }, { "burrito3", "Van" }, { "mesa", "Mesa" } } }
  TITIK = TITIK or {}
  TITIK[id] = { stasiun = {}, grade = { { "soldato", "Soldato" }, { "capo", "Capo" }, { "consigliere", "Consigliere" },
                                        { "underboss", "Underboss" }, { "boss", "Bos" } } }
end

-- 18 = Supir Bus (port lucky_bis): job bebas tanpa duty; rute, penumpang, dan bayaran ada di bus.lua.
JOBS[18] = { id = 18, nama = "Supir Bus", bebas = true, gaji = 0, sprite = 513, warna = 2, tanpaDuty = true }

-- armory polisi (seperti Config.AuthorizedWeapons di lucky_polisi): { kode, nama, peluru }
local ARSENAL = {
  { "weapon_stungun",      "Stun gun",       120 },
  { "weapon_nightstick",   "Tongkat polisi", 1 },
  { "weapon_flashlight",   "Senter",         1 },
  { "weapon_pistol",       "Pistol",         120 },
  { "weapon_combatpistol", "Combat pistol",  120 },
  { "weapon_heavypistol",  "Heavy pistol",   120 },
  { "weapon_pumpshotgun",  "Pump shotgun",   60 },
  { "weapon_smg",          "SMG",            150 },
  { "weapon_carbinerifle", "Carbine rifle",  150 },
  { "weapon_advancedrifle", "Advanced rifle", 150 },
}
local PAKET_STANDAR = { "weapon_stungun", "weapon_nightstick", "weapon_combatpistol" }

local DENDA = {   -- seperti menu denda esx_policejob
  { "Pelanggaran lalu lintas", 1000 },
  { "Pelanggaran ringan",      2500 },
  { "Pelanggaran sedang",      5000 },
  { "Pelanggaran berat",       10000 },
}

local OBJEK_DEF = {   -- kode (dikirim ke teman) = { model, nama }
  kerucut  = { "prop_roadcone02a",    "Kerucut" },
  barikade = { "prop_barrier_work05", "Barikade" },
  paku     = { "p_ld_stinger_s",      "Paku ban" },
}

-- warung UMUM: siapa pun (tanpa job, tanpa NPC) bisa beli makanan dan minuman dengan uangnya sendiri.
-- Berdiri di lingkaran hijau, tekan D-pad KANAN. Barang masuk inventory (L1 + D-pad bawah). Harga memakai daftar BARANG di bawah.
-- Beda dengan Warung Pedagang (job Pedagang): itu markas kerja Pedagang, bukan warung umum.
local WARUNG = {
  { x = 25.7,   y = -1347.3, z = 29.5 },   -- 24/7 Strawberry
  { x = -47.0,  y = -1757.5, z = 29.4 },   -- LTD Grove Street
  { x = -707.5, y = -914.3,  z = 19.2 },   -- LTD Little Seoul
  -- warung lain di peta GTA V (blip + lingkaran beli sama seperti tiga di atas)
  { x = 373.9,   y = 325.9,   z = 103.6 },  -- 24/7 Vinewood (Clinton Ave)
  { x = 2557.5,  y = 382.3,   z = 108.6 },  -- 24/7 Tataviam (Palomino Fwy)
  { x = -3038.9, y = 585.95,  z = 7.9 },    -- LTD Chumash
  { x = -3241.9, y = 1001.5,  z = 12.8 },   -- 24/7 Chumash
  { x = 547.4,   y = 2671.7,  z = 42.2 },   -- 24/7 Harmony
  { x = 1961.5,  y = 3740.7,  z = 32.3 },   -- 24/7 Sandy Shores
  { x = 2678.9,  y = 3280.7,  z = 55.2 },   -- 24/7 Grand Senora (Senora Fwy)
  { x = 1729.2,  y = 6414.1,  z = 35.0 },   -- 24/7 Mount Chiliad (Paleto)
  { x = 1135.8,  y = -982.3,  z = 46.4 },   -- Rob's Liquor El Rancho
  { x = -1222.9, y = -907.0,  z = 12.3 },   -- Rob's Liquor Vespucci
  { x = -1487.6, y = -379.1,  z = 40.2 },   -- Rob's Liquor Morningwood
  { x = -2968.2, y = 390.9,   z = 15.0 },   -- Rob's Liquor Great Ocean Hwy
  { x = 1165.3,  y = 2709.4,  z = 38.2 },   -- Rob's Liquor Route 68
  { x = 1392.6,  y = 3604.7,  z = 34.98 },  -- Liquor Ace Sandy Shores
  { x = -1820.5, y = 792.5,   z = 138.1 },  -- LTD Richman Glen
  { x = 1698.4,  y = 4924.4,  z = 42.06 },  -- LTD Grapeseed
  { x = 1163.4,  y = -323.8,  z = 69.2 },   -- LTD Mirror Park
}

local BARANG = {   -- yang diambil Pedagang di gudang (gratis) lalu dijual ke teman
  { kode = "nasipadang", nama = "Nasi Padang", harga = 140,  lapar = 55, haus = 0 },
  { kode = "nasgor",     nama = "Nasi Goreng", harga = 100,  lapar = 45, haus = 0 },
  { kode = "esteh",      nama = "Es Teh",      harga = 35,   lapar = 0,  haus = 30 },
  { kode = "boba",       nama = "Boba",        harga = 60,   lapar = 5,  haus = 30 },
  { kode = "air",        nama = "Air mineral", harga = 40,   lapar = 0,  haus = 40 },
  { kode = "susu",       nama = "Susu",        harga = 45,   lapar = 10, haus = 25 },   -- penawar mabuk
  { kode = "radio",      nama = "Radio",       harga = 1200, lapar = 0,  haus = 0 },
  { kode = "ponsel",     nama = "HP",          harga = 2500, lapar = 0,  haus = 0 },
}

-- Barang Warung Umum (dibeli di lingkaran hijau). Terpisah dari BARANG: barang jualan Pedagang ada di BARANG.
-- lapar / haus harus sama dengan item_tambahan.lua (radio dan ponsel barang biasa, tidak bisa dimakan).
local WARUNG_BARANG = {
  { kode = "nasgor",     nama = "Nasi Goreng", harga = 130,   lapar = 45, haus = 0 },
  { kode = "nasipadang", nama = "Nasi Padang", harga = 180,   lapar = 55, haus = 0 },
  { kode = "esteh",      nama = "Es Teh",      harga = 50,   lapar = 0,  haus = 30 },
  { kode = "boba",       nama = "Boba",        harga = 80,   lapar = 5,  haus = 30 },
  { kode = "air",        nama = "Air mineral", harga = 50,   lapar = 0,  haus = 40 },
  { kode = "susu",       nama = "Susu",        harga = 60,   lapar = 10, haus = 25 },   -- penawar mabuk
  { kode = "radio",      nama = "Radio",       harga = 1500,  lapar = 0,  haus = 0 },
  { kode = "ponsel",     nama = "HP",          harga = 3000, lapar = 0,  haus = 0 },
  { kode = "pancing",    nama = "Pancing",     harga = 500,   lapar = 0,  haus = 0 },
  { kode = "umpan",      nama = "Umpan",       harga = 20,    lapar = 0,  haus = 0 },
  { kode = "kembangapi1", nama = "Kembang Api Kecil",  harga = 500,  lapar = 0,  haus = 0 },
  { kode = "kembangapi2", nama = "Kembang Api Sedang", harga = 2500, lapar = 0,  haus = 0 },
  { kode = "kembangapi3", nama = "Kembang Api Besar",  harga = 7500, lapar = 0,  haus = 0 },
  -- hanyaKosong = id job: barang cuma muncul kalau TIDAK ADA pemain job itu yang duty (2 = Mechanic, 3 = Medis)
  { kode = "perban",       nama = "Perban",        harga = 250,   lapar = 0, haus = 0, hanyaKosong = 3 },
  { kode = "kitperbaikan", nama = "Kit Perbaikan", harga = 15000, lapar = 0, haus = 0, hanyaKosong = 2 },
  { kode = "tiketoplas",   nama = "Tiket Oplas",   harga = 5000,  lapar = 0, haus = 0, hanyaKosong = 3 },
}

---------------------------------------------------------------- alat bantu
local buf = native.alloc(4)
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function me() return N.PLAYER_PED_ID() end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function tahan(c) return ya(N.IS_DISABLED_CONTROL_PRESSED(0, c)) end

-- Tombol aksi (ATM, bank, markas job, dealer, warung, aksi job): D-pad KANAN tanpa L1.
-- Dipakai juga oleh bank.lua dan vehicleshop.lua (job.lua dimuat lebih dulu). Tidak aktif saat sekarat, menu pause,
-- atau ada menu lain yang terbuka (inventory, admin, obrolan, bank, dealer, menu job) karena D-pad dipakai menu itu.
AKSI = { kode = 175 }
function AKSI.tekan()
  if not ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, AKSI.kode)) then return false end
  if ya(N.IS_DISABLED_CONTROL_PRESSED(0, 205)) then return false end       -- L1 + kanan = menunjuk (gerak.lua)
  if KEMATIAN and KEMATIAN.sekarat then return false end                    -- sekarat: kanan = sinyal medis
  if BOOMBOX and BOOMBOX.pakaiKanan() then return false end                 -- kanan = menu boombox
  if ya(N.IS_PAUSE_MENU_ACTIVE()) then return false end
  for _, m in ipairs({ { RADIO or {}, "terbuka" }, { INVENTORY, "terbuka" }, { JISUNG_ADMIN, "terbuka" }, { OBROLAN, "sibuk" },
                       { BANK, "terbuka" }, { VEHICLESHOP, "terbuka" }, { GARASI, "terbuka" }, { SEWA or {}, "terbuka" }, { JOB, "menuTerbuka" }, { MOTEL or {}, "terbuka" }, { RUMAH or {}, "terbuka" }, { MODIF or {}, "terbuka" },
                       { LUCKY_MENU, "terbuka" }, { RAMPOK or {}, "terbuka" }, { TOKO_SENJATA, "terbuka" }, { OPLAS or {}, "terbuka" }, { NARKOBA or {}, "terbuka" }, { TATO, "terbuka" }, { TOKO_BAJU or {}, "terbuka" }, { SIM, "terbuka" }, { BARBERSHOP, "terbuka" }, { BENSIN or {}, "terbuka" } }) do
    local t = m[1]
    if t and t[m[2]] and t[m[2]]() then return false end
  end
  return true
end

local function lapor(s) native.notify(s) end
local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end
local function samaModel(a, b)
  local ia, ib = math.tointeger(a), math.tointeger(b)
  return ia ~= nil and ib ~= nil and (ia & 0xFFFFFFFF) == (ib & 0xFFFFFFFF)
end
local function jarak(ax, ay, az, bx, by, bz) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2) end
pcall(function() math.randomseed(GetGameTimer()) end)
local function acak(r) return math.random(r[1], r[2]) end

local function rupiah(n)
  local s = tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1."):reverse()
  return "$" .. (s:gsub("^%.", ""))
end

local function angka(s, maks)
  local n = tonumber(s)
  if not n or n < 0 then return nil end
  return math.min(math.floor(n), maks)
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

-- hapus entitas lewat pointer (fn: "DELETE_PED", "DELETE_VEHICLE", "DELETE_OBJECT")
local function hapusEntitas(e, fn)
  if ada(e) then
    if fn == "DELETE_VEHICLE" and DUNIA and DUNIA.lepasEntitas then DUNIA.lepasEntitas(e) end
    N.SET_ENTITY_AS_MISSION_ENTITY(e, true, true)
    native.poke(buf, "i32", e)
    N[fn](buf)
  end
end

local buang = {}   -- entitas yang dihapus nanti: { e, fn, at }
local function buangNanti(e, fn, ms) if e then buang[#buang + 1] = { e = e, fn = fn, at = GetGameTimer() + ms } end end

local function muatModel(nama)
  local model = native.joaat(nama)
  if not ya(N.IS_MODEL_IN_CDIMAGE(model)) then return nil end
  N.REQUEST_MODEL(model)
  local t = GetGameTimer()
  while not ya(N.HAS_MODEL_LOADED(model)) and GetGameTimer() - t < 5000 do Wait(0) end
  if not ya(N.HAS_MODEL_LOADED(model)) then return nil end
  return model
end

-- kursi penumpang pertama yang kosong (kursi sopir tidak pernah dipilih), nil = penuh
local function kursiKosong(v)
  local maks = N.GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS(v) or 0
  for k = 0, maks - 1 do
    local p = N.GET_PED_IN_VEHICLE_SEAT(v, k)
    if p == 0 or p == nil then return k end
  end
  return nil
end

---------------------------------------------------------------- data pemain
local state = { job = 0, duty = false, uang = 0, grade = 0 }
JOB = {}

local function simpan() ROLEPLAY.simpanJob(state.job, state.uang, state.grade, state.asal, state.asalGrade) end
local function jobAktif() return JOBS[state.job] end
local function bekerja(id) return state.job == id and state.duty end

function JOB.uang() return state.uang end
function JOB.job() return state.job end
function JOB.grade() return state.grade end
function JOB.duty() return state.duty end
-- pilihan ganti pakaian di ruang ganti: job whitelist (1-5) yang sedang duty
function JOB.tambahLoker(item)
  if state.duty and state.job >= 1 and state.job <= 5 then
    item[#item + 1] = { "Ganti pakaian (gratis)", function() TOKO_BAJU.lokerDinas() end }
  end
end
function JOB.tambahUang(n) state.uang = state.uang + math.max(0, math.floor(n)); simpan() end
-- dipanggil jisung_admin.lua: admin menetapkan jumlah uang (tidak boleh negatif)
function JOB.setUang(n) state.uang = math.max(0, math.floor(tonumber(n) or 0)); simpan() end
-- mengurangi sebanyak mungkin sampai n; return jumlah yang benar-benar terpotong
function JOB.kurangUang(n)
  local k = math.min(state.uang, math.max(0, math.floor(n)))
  state.uang = state.uang - k; simpan()
  return k
end

---------------------------------------------------------------- blip
local blips, blipPasien = {}, nil
local blipLayanan, layananDari = nil, nil              -- panggilan warga dari ponsel (phone.lua > Layanan): blip + pengirimnya

local function buatBlip(x, y, z, sprite, warna, nama)
  local b = N.ADD_BLIP_FOR_COORD(x, y, z)
  N.SET_BLIP_SPRITE(b, sprite)
  N.SET_BLIP_DISPLAY(b, 2)
  N.SET_BLIP_COLOUR(b, warna)
  N.SET_BLIP_AS_SHORT_RANGE(b, false)
  N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(nama)
  N.END_TEXT_COMMAND_SET_BLIP_NAME(b)
  BLIP_AMAN[b] = true
  return b
end

local function hapusBlip(b)
  if b and ya(N.DOES_BLIP_EXIST(b)) then hapusBlipAman(b) end
  if b then BLIP_AMAN[b] = nil end
end

local function blipLengkap()
  if #blips == 0 then return false end
  for _, b in ipairs(blips) do
    if not (b and ya(N.DOES_BLIP_EXIST(b))) then return false end
  end
  return true
end

-- blip markas tidak bergantung pada job: dipasang sejak pemain masuk roleplay, dipasang ulang kalau hilang
local function pasangBlip()
  for _, b in ipairs(blips) do hapusBlip(b) end
  blips = {}
  if not aktif() then return end
  blips[1] = buatBlip(JOBCENTER.x, JOBCENTER.y, JOBCENTER.z, JOBCENTER.sprite, 0, "Job Center")
  -- kantor polisi, rumah sakit (Pillbox), warung pedagang, mechanic, dan taxi: tampil di peta SEMUA warga, apa pun jobnya
  for _, j in ipairs(JOBS) do
    if not j.bebas then   -- job bebas: blip dipasang pekerjaan.lua
      local dt = TITIK and TITIK[j.id]
      if j.blipPos then
        blips[#blips + 1] = buatBlip(j.blipPos.x, j.blipPos.y, j.blipPos.z, j.sprite, j.warna, j.blip)
      elseif dt then
        for _, st in ipairs(dt.stasiun) do
          local p = st.blip or (st.aksi and (st.aksi[2] or st.aksi[1])) or (st.cloak and st.cloak[1])
          if p then blips[#blips + 1] = buatBlip(p.x, p.y, p.z, j.sprite, j.warna, (j.blip or j.nama) .. (#dt.stasiun > 1 and (" " .. st.nama) or "")) end
        end
      else
        blips[#blips + 1] = buatBlip(j.base.x, j.base.y, j.base.z, j.sprite, j.warna, j.blip or ("Markas " .. j.nama))
      end
    end
  end
  for _, w in ipairs(WARUNG) do
    blips[#blips + 1] = buatBlip(w.x, w.y, w.z, 52, 2, "Warung Umum")
  end
end

---------------------------------------------------------------- menu
local menu = nil   -- { judul, item = { {label, fn} }, sel }

local function bukaMenu(judul, item) menu = { judul = judul, item = item, sel = 1 } end

local function gambarMenu()
  local m = menu
  local n = #m.item
  N.DRAW_RECT(0.17, 0.5, 0.28, 0.1 + n * 0.05, 15, 15, 15, 210)
  teks(m.judul, 0.17, 0.5 - (0.1 + n * 0.05) / 2 + 0.008, 0.55, 255)
  for i, it in ipairs(m.item) do
    local y = 0.5 - (n * 0.05) / 2 + (i - 1) * 0.05 + 0.02
    local pilih = i == m.sel
    if pilih then N.DRAW_RECT(0.17, y + 0.018, 0.27, 0.045, 240, 240, 240, 255) end
    teks(it[1], 0.17, y, 0.38, pilih and 10 or 230)
  end
end

local function jalankanMenu()
  N.DISABLE_ALL_CONTROL_ACTIONS(0)
  local m = menu
  if tekan(172) then m.sel = (m.sel - 2) % #m.item + 1 end
  if tekan(173) then m.sel = m.sel % #m.item + 1 end
  gambarMenu()
  if tekan(202) then menu = nil
  elseif tekan(201) then
    local it = m.item[m.sel]
    menu = nil
    CreateThread(function() it[2]() end)       -- aksi boleh menunggu (Wait) tanpa menahan gambar
  end
end

---------------------------------------------------------------- kendaraan, animasi, progres
local kendaraanKerja
local sibuk = false

local function hapusKendaraan()
  hapusEntitas(kendaraanKerja, "DELETE_VEHICLE")
  kendaraanKerja = nil
end

-- Kendaraan dinas (diambil di markas job) yang masih ada. Dipakai roleplay.lua: sapuan CLEAR_AREA_OF_VEHICLES tiap 2 detik
-- ikut menghapus mobil kosong, jadi kendaraan dinas HILANG begitu pemain turun. Sapuan dilewati kalau ada kendaraan dinas di dekat sini.
function JOB.kendaraanDinas()
  local t = {}
  if ada(kendaraanKerja) then t[#t + 1] = kendaraanKerja end
  return t
end

-- k = { model, nama }; titik (opsional) = { x, y, z, h } untuk helikopter di helipad
local function ambilKendaraan(j, k, titik)
  local model = muatModel(k[1])
  if not model then lapor("kendaraan tidak tersedia / gagal dimuat"); return end
  hapusKendaraan()
  local ped = me()
  local x, y, z, h
  titik = titik or j.spawn                  -- Medis: selalu muncul di titik spawn Pillbox
  if titik then x, y, z, h = titik.x, titik.y, titik.z, titik.h
  else
    x, y, z = N.GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS(ped, 0.0, 5.0, 0.0)
    h = N.GET_ENTITY_HEADING(ped)
  end
  local v = N.CREATE_VEHICLE(model, x, y, z, h, false, false, false)
  N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
  if not ada(v) then lapor("kendaraan gagal dibuat"); return end
  N.SET_ENTITY_AS_MISSION_ENTITY(v, true, true)
  N.SET_VEHICLE_ON_GROUND_PROPERLY(v, 5.0)
  N.SET_PED_INTO_VEHICLE(ped, v, -1)
  kendaraanKerja = v
  -- daftarkan ke dunia bersama (mobil_dunia.lua): tetap terlihat pemain lain saat aku turun, dan ikut sinkron (sirine, pintu, dst).
  -- ganti(): kalau kendaraan ini dicuri lalu diparkir pemain lain, entitas baru (bayangan) di layarku jadi kendaraan kerjaku lagi.
  if DUNIA and DUNIA.daftarDinas then
    local ok, e = pcall(DUNIA.daftarDinas, v, { ganti = function(baru) kendaraanKerja = baru end })
    if not ok and type(log) == "function" then pcall(log, "job: daftarDinas gagal: " .. tostring(e)) end
  end
  lapor(k[2] .. " siap")
end

local function animasi(dict, anim, flag)
  N.REQUEST_ANIM_DICT(dict)
  local t = GetGameTimer()
  while not ya(N.HAS_ANIM_DICT_LOADED(dict)) and GetGameTimer() - t < 2000 do Wait(0) end
  if ya(N.HAS_ANIM_DICT_LOADED(dict)) then
    N.TASK_PLAY_ANIM(me(), dict, anim, 8.0, -8.0, -1, flag, 0.0, false, false, false)
  end
end

-- return true kalau selesai, false kalau dibatalkan (tombol O, sekarat, keluar roleplay)
local function progres(label, ms, dict, anim)
  sibuk = true
  if dict then
    animasi(dict, anim, 1)
    if KERJA_SINKRON then KERJA_SINKRON.mulai({ dict, anim, 1 }) end      -- pemain lain melihat animasi kerja yang sama
  end
  local t0 = GetGameTimer()
  local selesai = true
  while GetGameTimer() - t0 < ms do
    if not aktif() or sekarat() then selesai = false; break end
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    if tekan(202) then selesai = false; break end
    local f = (GetGameTimer() - t0) / ms
    if PROGRES and PROGRES.gambar then PROGRES.gambar(label, f)      -- tampilan progressBars (notif.lua)
    else
      N.DRAW_RECT(0.5, 0.9, 0.22, 0.02, 0, 0, 0, 190)
      N.DRAW_RECT(0.39 + 0.11 * f, 0.9, 0.22 * f, 0.012, 240, 240, 240, 255)
      teks(label, 0.5, 0.855, 0.42, 255)
    end
    Wait(0)
  end
  if KERJA_SINKRON then KERJA_SINKRON.selesai() end
  N.CLEAR_PED_TASKS(me())
  sibuk = false
  return selesai
end

---------------------------------------------------------------- objek jalan (kerucut, barikade, paku ban)
local objek = {}        -- { e, kode, x, y, z }
local pakuCek = 0       -- jeda antar ban pecah

local function hapusObjek(i)
  local o = objek[i]
  if not o then return end
  hapusEntitas(o.e, "DELETE_OBJECT")
  table.remove(objek, i)
end

local function hapusSemuaObjek() while #objek > 0 do hapusObjek(1) end end

local function taruhObjek(kode, x, y, z, h)
  local d = OBJEK_DEF[kode]
  if not d then return end
  while #objek >= OBJEK_MAKS do hapusObjek(1) end
  local model = muatModel(d[1])
  if not model then lapor("objek gagal dimuat"); return end
  local o = N.CREATE_OBJECT(model, x, y, z, false, false, true)
  N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
  if not ada(o) then return end
  N.SET_ENTITY_HEADING(o, h)
  N.PLACE_OBJECT_ON_GROUND_PROPERLY(o)
  N.FREEZE_ENTITY_POSITION(o, true)
  objek[#objek + 1] = { e = o, kode = kode, x = x, y = y, z = z }
end

local function objekTerdekat(x, y, z, maks)
  local ib, jb = nil, maks
  for i, o in ipairs(objek) do
    local d = jarak(x, y, z, o.x, o.y, o.z)
    if d <= jb then ib, jb = i, d end
  end
  return ib
end

local function bulat(v) return math.floor(v * 10 + 0.5) end

---------------------------------------------------------------- duty
local borgol, borgolSampai = false, 0
local muatan = nil          -- mechanic: kendaraan yang sedang dinaikkan ke flatbed

local function dutyOff()
  if not state.duty then return end
  state.duty = false
  if state.job == 1 then
    for _, w in ipairs(ARSENAL) do N.REMOVE_WEAPON_FROM_PED(me(), native.joaat(w[1])) end
  elseif JOB.mafia(state.job) then
    for kode in pairs(JOB.pinjamanMafia) do N.REMOVE_WEAPON_FROM_PED(me(), native.joaat(kode)) end
    JOB.pinjamanMafia = {}
  end
  if ada(muatan) then N.DETACH_ENTITY(muatan, true, true) end
  muatan = nil
  -- kendaraan dinas SENGAJA tidak dihapus: tetap di tempat sampai disimpan atau diganti yang baru
end

local function ambilJob(id)
  if type(log) == "function" then pcall(log, "roleplay: job: ambilJob " .. tostring(id) .. " mulai") end
  dutyOff()
  state.job = id
  state.asal, state.asalGrade = 0, 0          -- ganti job lewat jalur lain (admin / rekrut): job semula hangus
  state.grade = 0                             -- direkrut / ganti job selalu mulai dari grade paling bawah
  simpan()
  local j = JOBS[id]
  lapor(j and ("kamu sekarang " .. j.nama) or "kamu sekarang pengangguran")
  if j and j.bebas then                      -- job non-WL: langsung pasang rute ke ruang ganti / terminal
    if JOB.ruteTerminal and id == 18 then JOB.ruteTerminal()
    elseif PEKERJAAN and PEKERJAAN.ruteRuangGanti then PEKERJAAN.ruteRuangGanti(id) end
  end
  if type(log) == "function" then pcall(log, "roleplay: job: ambilJob " .. tostring(id) .. " selesai") end
end

function JOB.diborgol() return borgol end              -- dipakai carry.lua: yang diborgol tidak boleh menggendong / digendong
function JOB.jobku() return state.job end            -- dipakai sandera.lua
function JOB.menuSandera()
  bukaMenu("SANDERA", {
    { "Sandera pemain terdekat", function() SANDERA.mulai() end },
    { "Lepaskan sandera", function() SANDERA.lepas() end },
    { "Bunuh sandera", function() SANDERA.bunuh() end },
    { "Tutup", function() end },
  })
end
function JOB.menuTerbuka() return menu ~= nil end   -- dipakai inventory.lua supaya tidak membuka di atas menu job
function JOB.bebas(id) return JOBS[id] ~= nil and JOBS[id].bebas == true end     -- job bebas (6-12): dipakai pekerjaan.lua
function JOB.jumlah() return #JOBS end
function JOB.namaJob(id) return JOBS[id] and JOBS[id].nama or "?" end
function JOB.ikonJob(id) return JOBS[id] and JOBS[id].sprite end     -- nomor sprite blip: dipakai scoreboard.lua
function JOB.mafia(id) return JOBS[id] ~= nil and JOBS[id].mafia == true end
function JOB.tampil(id) return JOBS[id] ~= nil and (not JOBS[id].mafia or JOBS[id].aktif) end   -- slot mafia kosong disembunyikan

-- dipanggil jisung_admin.lua: admin menetapkan job (0 = pengangguran)
function JOB.setJob(id, dariAdmin, grade)
  id = math.tointeger(tonumber(id))
  if id == nil or (id ~= 0 and not JOBS[id]) then return false end
  ambilJob(id)
  local d = TITIK and TITIK[id]
  if d then
    -- admin menunjuk job: jadi BOSS (grade tertinggi) supaya bisa merekrut dan mengatur pegawai lewat boss menu; grade eksplisit dihormati
    state.grade = math.max(0, math.min(#d.grade - 1, math.tointeger(tonumber(grade)) or (dariAdmin and #d.grade - 1 or 0)))
    simpan()
  end
  if dariAdmin then lapor("job ditetapkan admin") end
  return true
end

local function beriSenjata(kode, peluru, pesan)
  if INVENTORY and INVENTORY.bisaBawaSenjata and not INVENTORY.bisaBawaSenjata(kode) then
    lapor("tidak bisa bawa lebih dari " .. INVENTORY.maksSenjata() .. " senjata\ninventory senjata penuh")
    return
  end
  N.GIVE_WEAPON_TO_PED(me(), native.joaat(kode), peluru, false, false)
  if pesan then lapor(pesan) end
end

---------------------------------------------------------------- pesan dari teman (status)
local sekaratDari = {}              -- id pemain -> { x, y, z, at }: pasien yang menunggu medis (banyak pemain)
local tawaran                      -- tawaran untuk kita: { jenis = barang | rekrut | tagihan, at, ... }
local meter                        -- taxi: { tarif, x, y, z }
local penumpang = false            -- kita sedang naik taxi teman

local function cariBarang(kode)
  for _, b in ipairs(BARANG) do if b.kode == kode then return b end end
end

local function lepasBorgol()
  if SERET then SERET.lepasDiri() end
  if not borgol then return end
  borgol = false
  N.STOP_ANIM_TASK(me(), "mp_arresting", "idle", 1.0)
  N.REMOVE_ANIM_DICT("mp_arresting")
end

local function kabarkan(msg) ROLEPLAY.kirimJob(msg) end

local function dekatTeman(maks)
  local r = ROLEPLAY.teman()
  if not r then return nil end
  local x, y, z = N.GET_ENTITY_COORDS(me(), true)
  if jarak(x, y, z, r.x, r.y, r.z) <= maks then return r end
end

-- kirim ke teman hanya kalau dia ada di dekat kita
local function kePemainDekat(msg, maks)
  if not ROLEPLAY.teman() then lapor("teman belum ada"); return false end
  if not dekatTeman(maks or 6.0) then lapor("dekati temanmu dulu"); return false end
  kabarkan(msg)
  return true
end

-- dipanggil kematian.lua: pemain sendiri mulai sekarat / pulih
function JOB.kabar(apa, x, y, z)
  -- sinyal darurat ke SEMUA pemain (hanya medis yang sedang duty yang bereaksi); "kritis" hanya ke yang berada di dekatku
  if apa == "sekarat" then ROLEPLAY.kirimJob(string.format("sekarat %d %d %d", math.floor(x + 0.5), math.floor(y + 0.5), math.floor(z + 0.5)), "*")
  elseif apa == "kritis" then ROLEPLAY.kirimJob("kritis", "~")
  else ROLEPLAY.kirimJob("pulih", "*") end
end

-- pasien (sekarat) dari pemain terdekat, atau nil
local function pasienDekat()
  local id = ROLEPLAY.temanId and ROLEPLAY.temanId()
  local p = id and sekaratDari[id]
  if p and GetGameTimer() - (p.at or 0) < 600000 then return p end
end

local function perbaikiKendaraanku()
  local ped = me()
  if not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then return false end
  local v = N.GET_VEHICLE_PED_IS_IN(ped, false)
  local rusak = (N.GET_VEHICLE_BODY_HEALTH(v) or 1000.0) < 950.0 or (N.GET_VEHICLE_ENGINE_HEALTH(v) or 1000.0) < 950.0
  N.SET_VEHICLE_FIXED(v)
  N.SET_VEHICLE_DEFORMATION_FIXED(v)
  N.SET_VEHICLE_DIRT_LEVEL(v, 0.0)
  return rusak
end

-- polisi / medis memasukkan kita ke kendaraan terdekat, hanya kalau kita diborgol atau sekarat
local function masukMobil()
  if not (borgol or sekarat()) then return end
  local ped = me()
  if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then return end
  local x, y, z = N.GET_ENTITY_COORDS(ped, true)
  local v = JOB.cariKendaraan(x, y, z, 8.0)
  if not ada(v) then lapor("tidak ada kendaraan di dekatmu"); return end
  local k = kursiKosong(v)
  if not k then lapor("kendaraan penuh"); return end
  if SERET then SERET.lepasDiri() end
  N.SET_PED_INTO_VEHICLE(ped, v, k)
end

local function keluarMobil()
  if not (borgol or sekarat()) then return end
  local ped = me()
  if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then
    N.TASK_LEAVE_VEHICLE(ped, N.GET_VEHICLE_PED_IS_IN(ped, false), 16)
  end
end

local function obati(level)
  if sekarat() then kabarkan("heal_ok " .. level .. " 0"); return end
  local ped = me()
  local hp, mx = N.GET_ENTITY_HEALTH(ped), N.GET_ENTITY_MAX_HEALTH(ped)
  local baru = level == 2 and mx or math.min(mx, math.floor(hp + mx / 8))
  N.SET_ENTITY_HEALTH(ped, baru)
  lapor("kamu telah diobati")                          -- _U('healed')
  kabarkan("heal_ok " .. level .. " 1")
end

function JOB.pesan(isi, dari)
  if not aktif() then return end
  local t = {}
  for w in isi:gmatch("%S+") do t[#t + 1] = w end
  local cmd = t[1]
  if cmd == "suara" then                                -- suara_bawaan.lua: bar jarak suara pemain lain
    if SUARA then SUARA.terima(dari, t[2]) end
  elseif cmd == "radio_ptt" then                            -- radio.lua: bunyi radio saat teman bicara
    if RADIO then RADIO.bicaraTeman(tonumber(t[2]), t[3] == "1") end
  elseif cmd == "kembangapi" then                       -- kembang_api.lua: kembang api pemain lain
    if KEMBANGAPI then KEMBANGAPI.teman(t[2], tonumber(t[3]), tonumber(t[4]), tonumber(t[5])) end
  elseif cmd == "jual_mobil" then                        -- vehicleshop.lua: pemain lain menjual kendaraan kepadaku
    if VEHICLESHOP and VEHICLESHOP.terimaJual then VEHICLESHOP.terimaJual(t, dari) end
  elseif cmd == "jual_ok" or cmd == "jual_tolak" then
    if VEHICLESHOP and VEHICLESHOP.balasanJual then VEHICLESHOP.balasanJual(cmd, t, dari) end
  elseif cmd == "jual_umum" then                         -- relay.py: pengumuman transaksi kendaraan (kanan atas)
    local model, plat, penjual, pembeli = isi:match("^jual_umum (%d+) (%d+) ([^|]*)|(.*)$")
    if model and VEHICLESHOP and NOTIF then
      local d = VEHICLESHOP.dataModel and VEHICLESHOP.dataModel(math.tointeger(tonumber(model)))
      NOTIF.kirim("TRANSAKSI KENDARAAN\n" .. ((d and d.name) or "Kendaraan") .. " (" ..
                  VEHICLESHOP.angkaKePlat(math.tointeger(tonumber(plat))) .. ")\nPemilik: " .. penjual ..
                  "\nTerjual ke: " .. pembeli, "info", 8000, "gta")
    end
  elseif cmd == "kunci_mobil" then                      -- lucky_menu.lua: bunyi kunci mobil pemain lain
    if KUNCI_SUARA then KUNCI_SUARA.teman(tonumber(t[2]), tonumber(t[3])) end
  elseif cmd == "dorong_mobil" then                     -- lucky_menu.lua: mobil parkir didorong pemain lain
    local p, x, y, z, h = math.tointeger(tonumber(t[2])), tonumber(t[3]), tonumber(t[4]), tonumber(t[5]), tonumber(t[6])
    local ay, oz = tonumber(t[7]), tonumber(t[8])
    if p and x and y and z and h and ay and oz and DUNIA and DUNIA.didorong then
      DUNIA.didorong(dari, p, x + 0.0, y + 0.0, z + 0.0, h + 0.0, ay + 0.0, oz + 0.0, t[9] == "1")
    end
  elseif cmd == "ilegal" then                           -- narkoba.lua: ada penjualan barang haram
    local daerah = NARKOBA and NARKOBA.daerah(math.tointeger(tonumber(t[2])))
    if daerah and bekerja(1) then                       -- hanya polisi yang sedang duty, tanpa blip
      lapor("TRANSAKSI ILEGAL\nterdeteksi di daerah " .. daerah)
    end
  elseif cmd and cmd:sub(1, 7) == "rampok_" then
    if RAMPOK then RAMPOK.pesan(t, dari) end
  elseif cmd == "sekarat" then
    local x, y, z = tonumber(t[2]), tonumber(t[3]), tonumber(t[4])
    if not (x and y and z) then return end
    if dari then sekaratDari[dari] = { x = x + 0.0, y = y + 0.0, z = z + 0.0, at = GetGameTimer() } end
    if bekerja(3) then                                  -- sinyal dari pasien: hanya medis yang sedang duty
      hapusBlip(blipPasien)
      blipPasien = buatBlip(x + 0.0, y + 0.0, z + 0.0, 1, 1, "Pasien sekarat")
      N.SET_NEW_WAYPOINT(x + 0.0, y + 0.0)
      lapor("SINYAL DARURAT!\npasien sekarat, waypoint dipasang")
      kabarkan("sinyal_diterima")
    end
  elseif cmd == "kritis" then
    if dari then sekaratDari[dari] = sekaratDari[dari] or { x = 0.0, y = 0.0, z = 0.0, at = GetGameTimer() } end   -- tanpa alarm; cukup supaya medis di dekatnya bisa menolong
  elseif cmd == "layanan" then                          -- warga memanggil job lewat ponsel: "layanan <job> <x> <y> <z> <nomor ponsel>"
    local id, x, y, z = tonumber(t[2]), tonumber(t[3]), tonumber(t[4]), tonumber(t[5])
    if not (id and x and y and z) then return end
    if dari and bekerja(id) then                        -- hanya anggota job itu yang sedang duty
      hapusBlip(blipLayanan)
      local b = buatBlip(x + 0.0, y + 0.0, z + 0.0, 1, 5, "Panggilan warga")
      blipLayanan, layananDari = b, dari
      N.SET_NEW_WAYPOINT(x + 0.0, y + 0.0)
      JOB.catatPanggilan(id, dari, t[6] ~= "0" and t[6] or nil, x, y, z)
      lapor("PANGGILAN WARGA\nnomor " .. tostring(t[6] or "-") .. "\nwaypoint dipasang")
      kabarkan("layanan_ok " .. id)                     -- balasan otomatis ke pemanggil (balasKe = pengirim)
      CreateThread(function()
        Wait(300000)                                    -- blip hilang sendiri setelah 5 menit
        if blipLayanan == b then hapusBlip(b); blipLayanan, layananDari = nil, nil end
      end)
    end
  elseif cmd == "layanan_pesan" then                    -- teks dari warga: "layanan_pesan <job> <teks>"
    local id, teks = tonumber(t[2]), isi:match("^%S+%s+%S+%s+(.+)$")
    if dari and id and teks and bekerja(id) then JOB.catatPesan(id, dari, teks) end
  elseif cmd == "layanan_batal" then                    -- pemanggil membatalkan: blip miliknya dihapus
    if dari and dari == layananDari then hapusBlip(blipLayanan); blipLayanan, layananDari = nil, nil end
  elseif cmd == "layanan_ok" then                       -- ada petugas yang menerima panggilanku
    if PHONE and PHONE.layananDiterima then PHONE.layananDiterima(tonumber(t[2])) end
  elseif cmd == "sinyal_diterima" then
    if KEMATIAN and KEMATIAN.sinyalDiterima then KEMATIAN.sinyalDiterima() end
  elseif cmd == "pulih" then
    if dari then sekaratDari[dari] = nil end
    if next(sekaratDari) == nil then hapusBlip(blipPasien); blipPasien = nil end
  elseif cmd == "derek" then
    if DUNIA and DUNIA.terimaDerek then DUNIA.terimaDerek(t, dari) end
  elseif cmd == "fixkend" then
    if DUNIA and DUNIA.terimaPerbaikan then DUNIA.terimaPerbaikan(t) end
  elseif cmd == "koma_paksa" then                       -- hanya dari relay (ID nol): keluar server saat sekarat
    if dari == string.rep("0", 16) and KEMATIAN and KEMATIAN.komaPaksa then KEMATIAN.komaPaksa(tonumber(t[2]), tonumber(t[3])) end
  elseif cmd == "revive" then
    if KEMATIAN and KEMATIAN.tolong and KEMATIAN.tolong() then lapor("medis menolongmu") end
  elseif cmd == "heal" then
    obati(t[2] == "2" and 2 or 1)
  elseif cmd == "geledah" then                          -- polisi menggeledah kita: kirim isi inventory
    if dari and INVENTORY and INVENTORY.digeledah then INVENTORY.digeledah(t[2], dari) end
  elseif cmd == "geledah_isi" then                      -- balasan isi inventory warga yang digeledah
    if dari and INVENTORY and INVENTORY.terimaGeledah then INVENTORY.terimaGeledah(t, dari) end
  elseif cmd == "inv" then                              -- teman memberi item (inventory.lua)
    if INVENTORY then INVENTORY.terima(t[2], t[3], dari) end
  elseif cmd == "bank_tf" then                          -- teman mentransfer uang bank (bank.lua)
    if BANK then BANK.terima(t[2]) end
  elseif cmd == "mobil_hapus" then                      -- kendaraan teman masuk garasi / dihapus: "mobil_hapus <model> <x> <y> <z>"
    local m, x, y, z = tonumber(t[2]), tonumber(t[3]), tonumber(t[4]), tonumber(t[5])
    if dari and m and x and y and z and ROLEPLAY.hapusParkir then ROLEPLAY.hapusParkir(dari, math.tointeger(m), x, y, z) end
  elseif cmd == "nomor" then                            -- teman membagikan nomor ponselnya: "nomor <nomor>|<nama>" (phone.lua)
    if PHONE and PHONE.terimaNomor then PHONE.terimaNomor(isi:sub(7), dari) end
  elseif cmd == "kartu" then                            -- teman menunjukkan KTP / SIM / lisensi senjata (lucky_menu.lua)
    if LUCKY_MENU and LUCKY_MENU.terimaKartu then LUCKY_MENU.terimaKartu(isi:sub(7)) end
  elseif cmd == "dok" then                              -- teman menunjukkan / memberi salinan dokumen (lucky_menu.lua)
    if LUCKY_MENU and LUCKY_MENU.terimaDokumen then LUCKY_MENU.terimaDokumen(isi:sub(5), dari) end
  elseif cmd == "bank_ok" then
    if BANK then BANK.balasan(t[2]) end
  elseif cmd == "inv_ok" or cmd == "inv_penuh" then
    if INVENTORY then INVENTORY.balasan(cmd, t[2], t[3], dari) end
  elseif cmd == "heal_ok" then
    if t[3] == "1" then
      lapor("kamu telah mengobati pasien")             -- _U('heal_complete')
    else lapor("pasien tidak sadar") end               -- _U('player_not_conscious')
  elseif cmd == "masuk_mobil" then
    masukMobil()
  elseif cmd == "keluar_mobil" then
    keluarMobil()
  elseif cmd == "borgol" then
    if t[2] == "1" then
      borgol, borgolSampai = true, GetGameTimer() + BORGOL_MAKS_MS
      lapor("kamu diborgol")
    else
      if borgol then lapor("borgol dilepas") end
      lepasBorgol()
    end
  elseif cmd == "penjara" then
    local m = tonumber(t[2])
    if m and PENJARA then lepasBorgol(); PENJARA.masuk(m, table.concat(t, " ", 3)) end
  elseif cmd == "bebas" then
    if PENJARA then PENJARA.bebas() end
  elseif cmd == "napi" then
    if dari and PENJARA then PENJARA.napi[dari] = { menit = tonumber(t[2]) or 0, nama = table.concat(t, " ", 3), at = GetGameTimer() } end
  elseif cmd == "napi_bebas" then
    if dari and PENJARA then PENJARA.napi[dari] = nil end
  elseif cmd == "penjara_umum" then
    lapor("PENJARA (" .. tostring(t[2]) .. " menit)\n" .. table.concat(t, " ", 3))
  elseif cmd == "seret" then
    if SERET then SERET.pesan(t, dari) end
  elseif cmd == "cekid" then
    kabarkan("idinfo " .. state.job .. " " .. (ROLEPLAY.nama() or "Warga"))
  elseif cmd == "idinfo" then
    local id = angka(t[2], 99) or 0
    local nama = #t >= 3 and table.concat(t, " ", 3) or "Warga"
    lapor("KARTU ID\nnama: " .. nama .. "\npekerjaan: " .. (JOBS[id] and JOBS[id].nama or "pengangguran"))
  elseif cmd == "denda" then
    local n = angka(t[2], 50000)
    if n and n > 0 then
      local k = JOB.kurangUang(n)
      lapor("kamu didenda " .. rupiah(k))
    end
  elseif cmd == "objek" then
    local d = OBJEK_DEF[t[2] or ""]
    local x, y, z, h = tonumber(t[3]), tonumber(t[4]), tonumber(t[5]), tonumber(t[6])
    if d and x and y and z and h then taruhObjek(t[2], x / 10.0, y / 10.0, z / 10.0, h + 0.0) end
  elseif cmd == "objek_hapus" then
    local x, y, z = tonumber(t[2]), tonumber(t[3]), tonumber(t[4])
    if x and y and z then
      local i = objekTerdekat(x / 10.0, y / 10.0, z / 10.0, 1.5)
      if i then hapusObjek(i) end
    end
  elseif cmd == "jual" then
    local b = cariBarang(t[2])
    if b and not tawaran then tawaran = { jenis = "barang", barang = b, at = GetGameTimer(), dari = dari } end
  elseif cmd == "rekrut" then
    local id = angka(t[2], 99)
    local j = id and JOBS[id]
    if j then
      if state.job == id then kabarkan("rekrut_tolak 1")
      elseif tawaran then kabarkan("rekrut_tolak 2")
      else tawaran = { jenis = "rekrut", job = j, at = GetGameTimer(), dari = dari } end
    end
  elseif cmd == "rekrut_ok" then
    lapor("temanmu menerima rekrutan")
  elseif cmd == "rekrut_tolak" then
    lapor(t[2] == "1" and "temanmu sudah di job itu" or t[2] == "2" and "temanmu sedang sibuk" or "rekrutan ditolak")
  elseif cmd == "tagih" then
    local n = angka(t[2], 5000)
    if n and n > 0 then
      if tawaran then kabarkan("tagih_tolak 2")
      else tawaran = { jenis = "tagihan", jumlah = n, at = GetGameTimer(), dari = dari } end
    end
  elseif cmd == "tagih_ok" then
    local n = angka(t[2], 5000)
    if n and n > 0 and TITIK and TITIK[state.job] then
      ROLEPLAY.kirimSociety("d " .. state.job .. " " .. n)        -- seperti esx_billing: tagihan masuk kas society, bukan kantong pribadi
      lapor("tagihan dibayar\nkas society +" .. rupiah(n))
    elseif n and n > 0 then JOB.tambahUang(n); lapor("tagihan dibayar\n+" .. rupiah(n))
    else lapor("tagihan tidak dibayar (uang kosong)") end
  elseif cmd == "tagih_tolak" then
    lapor(t[2] == "2" and "temanmu sedang sibuk" or "tagihan ditolak")
  elseif cmd == "terima" then
    local b = cariBarang(t[2])
    if b then
      if INVENTORY then INVENTORY.kurang(b.kode, 1) end      -- stok penjual berkurang setelah pembeli menerima
      JOB.tambahUang(b.harga); lapor("terjual: " .. b.nama .. "\n+" .. rupiah(b.harga))
    end
  elseif cmd == "tolak" then
    lapor("tawaranmu ditolak")
  elseif cmd == "perbaiki" then
    local rusak = perbaikiKendaraanku()
    kabarkan("perbaiki_ok " .. (rusak and "1" or "0"))
    if rusak then lapor("kendaraanmu diperbaiki mechanic") end
  elseif cmd == "perbaiki_ok" then
    if t[2] == "1" then lapor("servis selesai")
    else lapor("kendaraan tidak rusak") end
  elseif cmd == "tx_naik" then
    if bekerja(4) and ya(N.IS_PED_IN_ANY_VEHICLE(me(), false)) then
      local x, y, z = N.GET_ENTITY_COORDS(me(), true)
      meter = { tarif = TARIF_DASAR + 0.0, x = x, y = y, z = z }
      lapor("penumpang naik\nargo dimulai")
    end
  elseif cmd == "tx_turun" then
    if meter then
      local tarif = math.floor(meter.tarif)
      meter = nil
      kabarkan("tx_bayar " .. tarif)
      lapor("penumpang turun\ntarif " .. rupiah(tarif))
    end
  elseif cmd == "tx_bayar" then
    local n = angka(t[2], 5000)
    if n then
      local k = JOB.kurangUang(n)
      kabarkan("tx_dibayar " .. k)
      lapor("kamu membayar taxi " .. rupiah(k))
    end
  elseif cmd == "tx_dibayar" then
    local n = angka(t[2], 5000)
    if n and n > 0 then JOB.tambahUang(n); lapor("tarif diterima\n+" .. rupiah(n)) end
  elseif PESAN_EKSTRA and PESAN_EKSTRA[cmd] then        -- pesan dari script lain (carry.lua, senjata.lua): PESAN_EKSTRA.<perintah>(t)
    PESAN_EKSTRA[cmd](t, dari)
  end
end

---------------------------------------------------------------- aksi lapangan
-- Medis (job whitelist) menolong dan mengobati tanpa item: inventory tidak diperiksa dan tidak dikurangi. Semua tindakan 10 detik.
local function aksiMedis()
  local sasaran = ROLEPLAY.temanId()
  if not (sasaran and sekaratDari[sasaran]) then lapor("pemain itu tidak pingsan"); return end   -- _U('player_not_unconscious')
  lapor("revive sedang berlangsung")                                                  -- _U('revive_inprogress')
  local ok = progres("Sedang Menyembuhkan", 10000, "mini@cpr@char_a@cpr_str", "cpr_pumpchest")
  if ok and sasaran and ROLEPLAY.temanId() == sasaran and dekatTeman(4.0) and sekaratDari[sasaran] then
    ROLEPLAY.kirimJob("revive", sasaran)
    lapor("kamu telah menolong pasien")
  end
end

local function aksiObati(level)
  if not dekatTeman(4.0) then lapor("dekati pasien dulu"); return end
  local sasaran = ROLEPLAY.temanId()
  if sasaran and sekaratDari[sasaran] then lapor("pasien tidak sadar, gunakan revive"); return end   -- _U('player_not_conscious')
  lapor("kamu sedang mengobati")                                                       -- _U('heal_inprogress')
  if not progres(level == 2 and "Sedang Menyembuhkan luka berat" or "Sedang menyembuhkan luka kecil", 10000,
                 "amb@medic@standing@tendtodead@idle_a", "idle_a") then return end
  if sasaran and ROLEPLAY.temanId() == sasaran and dekatTeman(5.0) then
    ROLEPLAY.kirimJob("heal " .. level, sasaran)
  end
end

-- GET_CLOSEST_VEHICLE flag 70 TIDAK menemukan mobil polisi dan sebagian kendaraan dinas, jadi dicari juga lewat daftar
-- kendaraan yang dikenal plugin (dinas / pribadi tercatat, salinan pemain lain, buatan plugin).
function JOB.cariKendaraan(x, y, z, maks, kecuali)
  local hasil, terdekat = nil, maks
  local function coba(v)
    if not (v and v ~= 0 and v ~= kecuali and ada(v)) then return end
    local vx, vy, vz = N.GET_ENTITY_COORDS(v, true)
    local j = jarak(x, y, z, vx, vy, vz)
    if j < terdekat then hasil, terdekat = v, j end
  end
  for _, m in ipairs((DUNIA and DUNIA.semua and DUNIA.semua()) or {}) do coba(m[1]) end
  for _, k in ipairs(ROLEPLAY.parkir or {}) do coba(k.veh) end
  for _, m in ipairs((ROLEPLAY.mobilTeman and ROLEPLAY.mobilTeman()) or {}) do coba(m[2]) end
  for v, model in pairs(KENDARAAN_PLUGIN or {}) do
    if ada(v) and N.GET_ENTITY_MODEL(v) == model then coba(v) end
  end
  coba(N.GET_CLOSEST_VEHICLE(x, y, z, maks, 0, 70))
  coba(N.GET_CLOSEST_VEHICLE(x, y, z, maks, 0, 127))
  return hasil
end

-- bolehKerja: kendaraan dinasku sendiri juga boleh (perbaikan), kalau tidak ada kendaraan lain di dekatku
local function kendaraanTerdekat(bolehKerja)
  local ped = me()
  if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then return nil end
  local x, y, z = N.GET_ENTITY_COORDS(ped, true)
  local v = JOB.cariKendaraan(x, y, z, 6.0, kendaraanKerja)
  if not v and bolehKerja then v = JOB.cariKendaraan(x, y, z, 6.0) end
  return v
end

local function milikTeman(v)
  local r = ROLEPLAY.teman()
  if not r then return false end
  local vx, vy, vz = N.GET_ENTITY_COORDS(v, true)
  return r.veh ~= 0 and r.veh ~= -1 and jarak(vx, vy, vz, r.x, r.y, r.z) < 6.0   -- hash model bisa negatif (int32), jadi bukan "> 0"
end

local function aksiServis(v)
  JOB.servisSelesai = false
  local punyaTeman = milikTeman(v)
  if not progres("Memperbaiki kendaraan...", 6000, "mini@repair", "fixing_a_ped") then return end
  JOB.servisSelesai = true
  if DUNIA and DUNIA.siarPerbaikan then DUNIA.siarPerbaikan(v) end     -- semua pemain ikut melihat mobilnya utuh
  if punyaTeman then
    N.SET_VEHICLE_FIXED(v)
    N.SET_VEHICLE_DEFORMATION_FIXED(v)
    kabarkan("perbaiki")
    return
  end
  N.SET_VEHICLE_FIXED(v)
  N.SET_VEHICLE_DEFORMATION_FIXED(v)
  N.SET_VEHICLE_UNDRIVEABLE(v, false)
  N.SET_VEHICLE_DIRT_LEVEL(v, 0.0)
  lapor("kendaraan sudah diperbaiki")
end

-- Kit Perbaikan dipakai dari inventory (warga biasa). Mechanic tetap memperbaiki lewat menu mekanik tanpa item.
-- true = kendaraan diperbaiki (item terpakai); false = tidak ada kendaraan / dibatalkan (item dikembalikan).
function JOB.pakaiKit()
  local v = kendaraanTerdekat(true)
  if not v then lapor("berdiri di dekat kendaraan yang mau diperbaiki"); return false end
  aksiServis(v)
  return JOB.servisSelesai == true
end

local function aksiBersih(v)
  if not progres("Membersihkan kendaraan...", 4000, "timetable@floyd@clean_kitchen@base", "base") then return end
  N.SET_VEHICLE_DIRT_LEVEL(v, 0.0)
  lapor("kendaraan bersih")
end

local function aksiBukaKunci(v)
  if not progres("Membuka kunci kendaraan...", 6000, "mini@repair", "fixing_a_ped") then return end
  N.SET_VEHICLE_DOORS_LOCKED(v, 1)
  if KUNCI_SUARA then KUNCI_SUARA.siar(v, 1) end            -- terbuka juga di layar pemain lain
  if DUNIA and DUNIA.kunciUbah then DUNIA.kunciUbah(v) end
  lapor("kendaraan terbuka")
end

local function aksiSita(v)
  if v == kendaraanKerja then lapor("ini kendaraan dinasmu sendiri"); return end
  if milikTeman(v) then lapor("kendaraan milik pemain lain tidak bisa disita"); return end
  if DUNIA and DUNIA.tercatat and DUNIA.tercatat(v) then lapor("kendaraan pribadi tidak bisa disita"); return end   -- mobil pribadi tercatat di dunia
  if not progres("Menyita kendaraan...", 8000, "mini@repair", "fixing_a_ped") then return end
  if v == muatan then muatan = nil end
  hapusEntitas(v, "DELETE_VEHICLE")
  lapor("kendaraan disita")
end

-- muatan masih benar-benar menempel? (kalau lepas lewat jalur lain, dianggap sudah turun)
function JOB.adaMuatan()
  if muatan and not (ada(muatan) and ada(JOB.fbMuat) and ya(N.IS_ENTITY_ATTACHED_TO_ENTITY(muatan, JOB.fbMuat))) then muatan = nil end
  return muatan ~= nil
end

-- flatbed untuk dimuati dari darat: truk yang terakhir dinaiki, truk dinas, atau flatbed terdekat (maks 20 m dari mobilnya)
function JOB.cariFlatbed(v)
  local model = native.joaat("flatbed")
  local vx, vy, vz = N.GET_ENTITY_COORDS(v, true)
  local function cocok(fb)
    if not ada(fb) or fb == v or not samaModel(N.GET_ENTITY_MODEL(fb), model) then return false end
    local x, y, z = N.GET_ENTITY_COORDS(fb, true)
    return jarak(vx, vy, vz, x, y, z) < 20.0
  end
  local fb = N.GET_VEHICLE_PED_IS_IN(me(), true)
  if cocok(fb) then return fb end
  if cocok(kendaraanKerja) then return kendaraanKerja end
  fb = N.GET_CLOSEST_VEHICLE(vx, vy, vz, 20.0, model, 70)
  if cocok(fb) then return fb end
end

function JOB.naikDerek(v, fb)
  if JOB.adaMuatan() then lapor("flatbed masih ada muatan, turunkan dulu"); return end
  if not (ada(v) and ada(fb)) or v == fb then lapor("tidak ada kendaraan yang bisa dinaikkan"); return end
  if samaModel(N.GET_ENTITY_MODEL(v), native.joaat("flatbed")) then lapor("flatbed tidak bisa mengangkut flatbed"); return end
  local sopir = N.GET_PED_IN_VEHICLE_SEAT(v, -1)
  if sopir and sopir ~= 0 then lapor("kendaraan masih ada sopirnya"); return end
  N.FREEZE_ENTITY_POSITION(v, false)                          -- mobil parkir jauh bisa sedang dibekukan
  N.ATTACH_ENTITY_TO_ENTITY(v, fb, 20, -0.5, -5.0, 1.0, 0.0, 0.0, 0.0, false, false, false, false, 20, true)
  Wait(100)
  if not ya(N.IS_ENTITY_ATTACHED_TO_ENTITY(v, fb)) then lapor("gagal menaikkan kendaraan, coba lagi"); return end
  muatan, JOB.fbMuat = v, fb
  if DUNIA and DUNIA.derekMulai then DUNIA.derekMulai(v, fb) end
  lapor("kendaraan dinaikkan ke flatbed")
end

function JOB.turunDerek()
  if not JOB.adaMuatan() then lapor("flatbed tidak ada muatan"); return end
  local v, fb = muatan, JOB.fbMuat
  N.DETACH_ENTITY(v, true, true)
  local x, y, z = N.GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS(fb, -0.5, -12.0, 0.0)
  N.SET_ENTITY_COORDS_NO_OFFSET(v, x, y, z, false, false, false)
  N.SET_VEHICLE_ON_GROUND_PROPERLY(v, 5.0)
  muatan = nil
  if DUNIA and DUNIA.derekSelesai then DUNIA.derekSelesai() end
  lapor("kendaraan diturunkan")
end

-- dari kursi sopir: angkut mobil yang ada di belakang truk
local function aksiFlatbed()
  local ped = me()
  if not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then return end
  local fb = N.GET_VEHICLE_PED_IS_IN(ped, false)
  if not samaModel(N.GET_ENTITY_MODEL(fb), native.joaat("flatbed")) then lapor("hanya untuk truk flatbed"); return end
  if JOB.adaMuatan() then JOB.turunDerek(); return end
  local x, y, z = N.GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS(fb, 0.0, -7.0, 0.0)
  local v = DUNIA and DUNIA.cariDerek and DUNIA.cariDerek(x, y, z, fb) or N.GET_CLOSEST_VEHICLE(x, y, z, 6.0, 0, 70)
  if not ada(v) or v == fb then lapor("tidak ada kendaraan di belakang flatbed"); return end
  JOB.naikDerek(v, fb)
end

local function dalamFlatbed()
  local ped = me()
  if not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then return false end
  local v = N.GET_VEHICLE_PED_IS_IN(ped, false)
  return samaModel(N.GET_ENTITY_MODEL(v), native.joaat("flatbed")) and N.GET_PED_IN_VEHICLE_SEAT(v, -1) == ped
end

---------------------------------------------------------------- menu job
local menuJobCenter, menuMarkas, menuUmum, menuPolisi, menuWarga, menuKendaraanPolisi, menuObjek
local menuMedis, menuMekanik, menuTagih, menuArmada, menuArsenal
function JOB.bukaJobCenter() if not menu then menuJobCenter() end end      -- dipakai pekerjaan.lua (loket Job Center kedua)

function menuJobCenter()
  local item = {}
  for _, j in ipairs(JOBS) do                       -- hanya job bebas (esx_joblisting)
    if j.bebas then
      local tanda = state.job == j.id and "  (job-mu)" or ""
      item[#item + 1] = { j.nama .. tanda, function()
        if state.job == j.id then lapor("kamu sudah jadi " .. j.nama); return end
        -- dari job whitelist (bukan bebas): ingat job + grade semula; pindah antar job bebas tidak menimpanya
        local asal, asalGrade = state.asal, state.asalGrade
        local lama = jobAktif()
        if lama and not lama.bebas then asal, asalGrade = state.job, state.grade end
        ambilJob(j.id)
        state.asal, state.asalGrade = asal or 0, asalGrade or 0
        simpan()
        lapor(j.tanpaDuty and j.id == 18 and "datangi terminal bus\nwaypoint dipasang" or "datangi ruang ganti\nwaypoint dipasang")
      end }
    end
  end
  local asal = JOBS[state.asal or 0]
  if asal and not asal.bebas and JOB.tampil(asal.id) then
    table.insert(item, 1, { "Kembali ke " .. asal.nama, function()
      local grade = state.asalGrade or 0       -- dibaca dulu: ambilJob mengosongkannya
      ambilJob(asal.id)
      state.grade = grade
      simpan()
    end })
  end
  -- Hanya daftar job bebas. Job whitelist (Polisi, Mechanic, Medis, Taxi, Pedagang) sengaja tidak ditampilkan di Job Center: ditetapkan admin / direkrut anggota.
  -- Tidak ada item "Tutup" / teleport: menu ditutup langsung dengan O (lihat tekan(202) di loop menu).
  bukaMenu("JOB CENTER", item)
end

function menuArmada(j)
  local item = {}
  for _, k in ipairs(j.armada) do
    item[#item + 1] = { k[2], function()
      if not state.duty then lapor("nyalakan duty dulu"); return end
      ambilKendaraan(j, k)
    end }
  end
  item[#item + 1] = { "Kembali", function() menuMarkas() end }
  bukaMenu(j.kendaraan and j.kendaraan:upper() or "PILIH KENDARAAN", item)
end

-- senjata yang boleh diambil sesuai grade (Config.AuthorizedWeapons lucky_polisi); grade tanpa daftar memakai grade di bawahnya
local function senjataBoleh()
  local d = TITIK and TITIK[1]
  if not (d and d.senjata) then return nil end
  for g = state.grade, 0, -1 do
    local e = d.grade[g + 1]
    if e and d.senjata[e[1]] then
      local set = {}
      for _, w in ipairs(d.senjata[e[1]]) do set[w] = true end
      return set
    end
  end
  return {}
end

---------------------------------------------------------------- brankas job: tampil di inventory (mode toko), dibayar uang tunai
-- { kode, nama, harga, maks dibawa }. Ubah harga di sini.
JOB.BRANKAS_JOB = {
  farmasi = { judul = "BRANKAS FARMASI", job = 3,
    { "perban", "Perban", 100, 20 }, { "medikit", "Medikit", 750, 5 }, { "tiketoplas", "Tiket Oplas", 2000, 5 } },
  mekanik = { judul = "BRANKAS MEKANIK", job = 2,
    { "kitperbaikan", "Kit Perbaikan", 6000, 5 } },
}

-- daftar = { judul, job, { kode, nama, harga, maks, peluru (khusus senjata) }, ... }
function JOB.bukaBrankasJob(daftar)
  if not bekerja(daftar.job) then lapor("brankas hanya untuk petugas yang sedang duty"); return end
  if not (INVENTORY and INVENTORY.bukaToko) then return end
  local barang = {}
  for _, d in ipairs(daftar) do
    barang[#barang + 1] = { kode = d[1], nama = d[2], harga = d[3], maks = d[4], peluru = d[5] }
  end
  INVENTORY.bukaToko(daftar.judul, barang, function(b, n)
    if not bekerja(daftar.job) then lapor("brankas hanya untuk petugas yang sedang duty"); return false end
    if b.peluru then                                           -- senjata: satu per jenis
      n = 1
      local sudah = N.HAS_PED_GOT_WEAPON(me(), native.joaat(b.kode:lower()), false)
      if sudah == true or (type(sudah) == "number" and sudah ~= 0) then lapor("sudah punya " .. b.nama); return false end
      if INVENTORY.bisaBawaSenjata and not INVENTORY.bisaBawaSenjata(b.kode:lower()) then lapor("inventory senjata penuh"); return false end
    else
      n = math.min(math.max(1, math.floor(tonumber(n) or 1)), b.maks - INVENTORY.jumlah(b.kode))
      if n < 1 then lapor("maksimal bawa " .. b.maks .. " " .. b.nama); return false end
    end
    local total = b.harga * n
    if state.uang < total then lapor("uang tidak cukup\n" .. b.nama .. "  " .. rupiah(total)); return false end
    if b.peluru then
      beriSenjata(b.kode:lower(), b.peluru)
    elseif not INVENTORY.tambah(b.kode, n) then
      lapor("inventory penuh"); return false
    end
    JOB.kurangUang(total)
    lapor(b.nama .. " x" .. n .. " diambil\n-" .. rupiah(total))
    return true
  end)
end

local HARGA_ARMORY = {
  weapon_stungun = 1000, weapon_nightstick = 500, weapon_flashlight = 200, weapon_pistol = 5000,
  weapon_combatpistol = 7500, weapon_heavypistol = 10000, weapon_pumpshotgun = 20000, weapon_smg = 25000,
  weapon_carbinerifle = 35000, weapon_advancedrifle = 45000,
}

function menuArsenal()
  local boleh = senjataBoleh()
  bukaMenu("ARMORY POLISI", {
    { "Buka brankas armory", function()
      local daftar = { judul = "BRANKAS ARMORY", job = 1,
        { "rompi", "Bulletproof", 5000, 2 }, { "peluru", "Peluru (Clip)", 1000, 5 } }
      for _, a in ipairs(ARSENAL) do
        if not boleh or boleh[a[1]] then daftar[#daftar + 1] = { a[1]:upper(), a[2], HARGA_ARMORY[a[1]], 1, a[3] } end
      end
      JOB.bukaBrankasJob(daftar)
    end },
    { "Kembalikan semua senjata", function()
      for _, a in ipairs(ARSENAL) do N.REMOVE_WEAPON_FROM_PED(me(), native.joaat(a[1])) end
      lapor("senjata dikembalikan")
    end },
    { "Tutup", function() end } })
end

JOB.pinjamanMafia = {}
function menuMafia()
  bukaMenu("MAFIA", {
    { "Borgol / ikat", function() if kePemainDekat("borgol 1", 6.0) then lapor("sandera diikat") end end },
    { "Lepas ikatan", function() kePemainDekat("borgol 0", 6.0) end },
    { "Seret", function() if SERET then SERET.mulai() end end },
    { "Berhenti seret", function() if SERET then SERET.berhenti() end end },
    { "Masukkan ke mobil", function() kePemainDekat("masuk_mobil", 8.0) end },
    { "Keluarkan dari mobil", function() kePemainDekat("keluar_mobil", 8.0) end },
    { "Cek kartu ID", function() kePemainDekat("cekid", 6.0) end },
    { "Tutup", function() end } })
end

function menuMarkas()
  local j = jobAktif()
  if not j then return end
  local item = {}
  if not j.mafia then
    item[#item + 1] = { state.duty and "Duty: ON  (matikan)" or "Duty: OFF  (nyalakan)", function()
      if state.duty then dutyOff(); lapor("duty selesai")
      else state.duty = true; lapor(j.gaji > 0 and "duty mulai\ngaji tiap 10 menit" or "duty mulai") end
    end }
  end
  if j.armada and not j.mafia then
    item[#item + 1] = { "Ambil kendaraan", function()
      if not state.duty then lapor("nyalakan duty dulu"); return end
      if #j.armada == 1 then ambilKendaraan(j, j.armada[1]) else menuArmada(j) end
    end }
    item[#item + 1] = { "Simpan kendaraan", function()
      if ada(kendaraanKerja) then hapusKendaraan(); lapor("kendaraan disimpan") else lapor("tidak ada kendaraan kerja") end
    end }
  end
  if j.mafia then
    item[#item + 1] = { "Boss menu", function() JOB.bukaBoss() end }
  end
  if j.id == 1 then
    item[#item + 1] = { "Armory", function() menuArsenal() end }
  end
  if j.id == 3 then
    item[#item + 1] = { "Brankas Farmasi", function() JOB.bukaBrankasJob(JOB.BRANKAS_JOB.farmasi) end }
  end
  JOB.tambahLoker(item)
  item[#item + 1] = { "Tutup", function() end }
  bukaMenu("MARKAS " .. j.nama:upper(), item)
end

function menuTagih()
  local item = {}
  for _, n in ipairs(TAGIHAN) do
    item[#item + 1] = { "Tagih " .. rupiah(n), function()
      if kePemainDekat("tagih " .. n, 6.0) then lapor("tagihan dikirim") end
    end }
  end
  item[#item + 1] = { "Tutup", function() end }
  bukaMenu("KIRIM TAGIHAN", item)
end

function menuObjek(daftar)
  local item = {}
  for _, kode in ipairs(daftar) do
    local d = OBJEK_DEF[kode]
    item[#item + 1] = { "Taruh " .. d[2]:lower(), function()
      local ped = me()
      local x, y, z = N.GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS(ped, 0.0, 2.0, 0.0)
      local h = N.GET_ENTITY_HEADING(ped)
      z = z - 0.9
      taruhObjek(kode, x, y, z, h)
      ROLEPLAY.kirimJob(string.format("objek %s %d %d %d %d", kode, bulat(x), bulat(y), bulat(z), math.floor(h + 0.5)), "~")
    end }
  end
  item[#item + 1] = { "Hapus objek terdekat", function()
    local x, y, z = N.GET_ENTITY_COORDS(me(), true)
    local i = objekTerdekat(x, y, z, 5.0)
    if not i then lapor("tidak ada objek di dekatmu"); return end
    local o = objek[i]
    ROLEPLAY.kirimJob(string.format("objek_hapus %d %d %d", bulat(o.x), bulat(o.y), bulat(o.z)), "~")
    hapusObjek(i)
  end }
  item[#item + 1] = { "Hapus semua objek", function()
    local n = #objek
    local salin = {}
    for i, o in ipairs(objek) do salin[i] = { o.x, o.y, o.z } end
    for _, c in ipairs(salin) do ROLEPLAY.kirimJob(string.format("objek_hapus %d %d %d", bulat(c[1]), bulat(c[2]), bulat(c[3])), "~") end
    hapusSemuaObjek()
    lapor(n .. " objek dihapus")
  end }
  item[#item + 1] = { "Tutup", function() end }
  bukaMenu("OBJEK JALAN", item)
end

function menuWarga()
  local item = {}
  item[#item + 1] = { "Cek kartu ID", function() kePemainDekat("cekid", 6.0) end }
  item[#item + 1] = { "Geledah warga", function()
    if not bekerja(1) then lapor("geledah hanya untuk polisi yang sedang duty"); return end
    if INVENTORY and INVENTORY.bukaGeledah then INVENTORY.bukaGeledah() end
  end }
  item[#item + 1] = { "Borgol", function() if kePemainDekat("borgol 1", 6.0) then if SERET then SERET.tangkap() end lapor("borgol dipasang") end end }
  item[#item + 1] = { "Lepas borgol", function() kePemainDekat("borgol 0", 6.0) end }
  item[#item + 1] = { "Seret", function() if SERET then SERET.mulai() end end }
  item[#item + 1] = { "Berhenti seret", function() if SERET then SERET.berhenti() end end }
  item[#item + 1] = { "Masukkan ke mobil", function() kePemainDekat("masuk_mobil", 8.0) end }
  item[#item + 1] = { "Keluarkan dari mobil", function() kePemainDekat("keluar_mobil", 8.0) end }
  for _, d in ipairs(DENDA) do
    item[#item + 1] = { "Denda " .. rupiah(d[2]) .. " (" .. d[1]:lower() .. ")", function()
      if kePemainDekat("denda " .. d[2], 10.0) then lapor("denda dikirim") end
    end }
  end
  item[#item + 1] = { "Kembali", function() menuPolisi() end }
  bukaMenu("INTERAKSI WARGA", item)
end

function menuKendaraanPolisi()
  local v = kendaraanTerdekat()
  local item = {}
  item[#item + 1] = { "Buka kunci kendaraan", function()
    local t = kendaraanTerdekat()
    if t then aksiBukaKunci(t) else lapor("dekati kendaraan dulu") end
  end }
  item[#item + 1] = { "Sita kendaraan", function()
    local t = kendaraanTerdekat()
    if t then aksiSita(t) else lapor("dekati kendaraan dulu") end
  end }
  item[#item + 1] = { "Kembali", function() menuPolisi() end }
  bukaMenu(v and "INTERAKSI KENDARAAN" or "KENDARAAN (DEKATI MOBIL)", item)
end

function menuPolisi()
  local item = {}
  if MDT then item[#item + 1] = { "Tablet MDT", function() MDT.buka() end } end
  item[#item + 1] = { "Interaksi warga", function() menuWarga() end }
  item[#item + 1] = { "Interaksi kendaraan", function() menuKendaraanPolisi() end }
  item[#item + 1] = { "Penjara", function() JOB.menuPenjara() end }
  item[#item + 1] = { "Taruh objek (kerucut, paku ban)", function() menuObjek({ "kerucut", "barikade", "paku" }) end }
  item[#item + 1] = { "Kirim tagihan", function() menuTagih() end }
  item[#item + 1] = { "Tutup", function() end }
  bukaMenu("POLISI", item)
end

---------------------------------------------------------------- pesan warga (kotak masuk per job)
JOB.pesanWarga = {}   -- [job id] = daftar { dari, nomor, teks, x, y, z }, terbaru di depan (maks 8)

function JOB.catatPanggilan(id, dari, nomor, x, y, z)
  local d = JOB.pesanWarga[id] or {}
  JOB.pesanWarga[id] = d
  table.insert(d, 1, { dari = dari, nomor = nomor, x = x, y = y, z = z })
  d[9] = nil
end

function JOB.catatPesan(id, dari, teks)
  local p
  for _, m in ipairs(JOB.pesanWarga[id] or {}) do
    if m.dari == dari and not m.teks then p = m; break end
  end
  if not p then JOB.catatPanggilan(id, dari); p = JOB.pesanWarga[id][1] end
  p.teks = teks
  -- aplikasi Pesan diisi server (phone_server.py > layanan), supaya permanen dan tidak dobel
  lapor("PESAN WARGA" .. (p.nomor and ("\ndari " .. p.nomor) or "") .. "\n" .. teks)
end

---------------------------------------------------------------- penjara (penjara.lua)
function JOB.menuPenjara()
  local item = {}
  item[#item + 1] = { "Penjarakan orang terdekat", function()
    local lama = {}
    for _, m in ipairs({ 5, 10, 15, 30, 60 }) do
      lama[#lama + 1] = { m .. " menit", function()
        local alasan = {}
        for _, a in ipairs({ "Pencurian", "Perampokan", "Penyerangan", "Pembunuhan", "Pelanggaran lalu lintas" }) do
          alasan[#alasan + 1] = { a, function()
            if kePemainDekat("penjara " .. m .. " " .. a, 6.0) then lapor("tersangka dikirim ke penjara") end
          end }
        end
        bukaMenu("ALASAN", alasan)
      end }
    end
    bukaMenu("LAMA HUKUMAN", lama)
  end }
  item[#item + 1] = { "Bebaskan tahanan", function()
    local daftar = {}
    for id, n in pairs(PENJARA and PENJARA.napi or {}) do
      if GetGameTimer() - n.at < 70000 then
        daftar[#daftar + 1] = { n.nama .. " (" .. n.menit .. " menit)", function()
          ROLEPLAY.kirimJob("bebas", id)
          PENJARA.napi[id] = nil
          lapor("tahanan dibebaskan")
        end }
      end
    end
    if #daftar == 0 then lapor("tidak ada tahanan yang online"); return end
    bukaMenu("TAHANAN", daftar)
  end }
  item[#item + 1] = { "Kembali", function() menuPolisi() end }
  bukaMenu("PENJARA", item)
end

function menuMedis()
  local item = {}
  if MDT then item[#item + 1] = { "Tablet Medis", function() MDT.buka() end } end
  if pasienDekat() then item[#item + 1] = { "Tolong pasien (revive)", function() aksiMedis() end } end
  item[#item + 1] = { "Obati luka ringan", function() aksiObati(1) end }
  item[#item + 1] = { "Obati luka berat", function() aksiObati(2) end }
  item[#item + 1] = { "Masukkan ke ambulans", function() kePemainDekat("masuk_mobil", 8.0) end }
  item[#item + 1] = { "Keluarkan dari ambulans", function() kePemainDekat("keluar_mobil", 8.0) end }
  item[#item + 1] = { "Kirim tagihan", function() menuTagih() end }
  item[#item + 1] = { "Tutup", function() end }
  bukaMenu("MEDIS", item)
end

function menuMekanik(v)
  local item = {}
  if v and ada(v) then
    item[#item + 1] = { "Perbaiki kendaraan", function() aksiServis(v) end }
    item[#item + 1] = { "Bersihkan kendaraan", function() aksiBersih(v) end }
    item[#item + 1] = { "Buka kunci kendaraan", function() aksiBukaKunci(v) end }
    item[#item + 1] = { "Sita kendaraan", function() aksiSita(v) end }
    if not JOB.adaMuatan() and not samaModel(N.GET_ENTITY_MODEL(v), native.joaat("flatbed")) then
      item[#item + 1] = { "Naikkan ke flatbed", function()
        local fb = JOB.cariFlatbed(v)
        if not fb then lapor("parkir flatbed dulu di dekat mobil ini"); return end
        JOB.naikDerek(v, fb)
      end }
    end
  end
  if JOB.adaMuatan() then item[#item + 1] = { "Turunkan dari flatbed", function() JOB.turunDerek() end } end
  item[#item + 1] = { "Taruh objek (kerucut, barikade)", function() menuObjek({ "kerucut", "barikade" }) end }
  item[#item + 1] = { "Kirim tagihan", function() menuTagih() end }
  item[#item + 1] = { "Tutup", function() end }
  bukaMenu("MEKANIK", item)
end

function menuUmum()
  local j = jobAktif()
  if not j or j.bebas then return end      -- menu job hanya untuk job whitelist / mafia (job bebas & pengangguran: tidak ada)
  local item = {}
  item[#item + 1] = { "Job: " .. (j and j.nama or "pengangguran") .. ((state.duty and not (j and j.mafia)) and " (duty)" or ""), function()
    lapor("job: " .. (j and j.nama or "pengangguran") .. "\nuang: " .. rupiah(state.uang))
  end }
  if j then
    if bekerja(1) then item[#item + 1] = { "Menu polisi", function() menuPolisi() end } end
    if bekerja(2) then item[#item + 1] = { "Menu mekanik", function() menuMekanik(kendaraanTerdekat(true)) end } end
    if j.mafia and state.duty then item[#item + 1] = { "Menu mafia", function() menuMafia() end } end
    if j.mafia and SANDERA then item[#item + 1] = { "Sandera", function() JOB.menuSandera() end } end
    if bekerja(3) then item[#item + 1] = { "Menu medis", function() menuMedis() end } end
    if bekerja(2) and dalamFlatbed() then
      item[#item + 1] = { "Flatbed: " .. (JOB.adaMuatan() and "turunkan" or "naikkan"), function() aksiFlatbed() end }
    end
    if not j.bebas and (not (TITIK and TITIK[j.id]) or state.grade == #TITIK[j.id].grade - 1) then      -- job bebas dipilih sendiri di Job Center; job whitelist: hanya boss yang merekrut (esx_society)
    item[#item + 1] = { "Rekrut teman jadi " .. j.nama, function()
      local r = ROLEPLAY.teman()
      if not r then lapor("teman belum ada"); return end
      local x, y, z = N.GET_ENTITY_COORDS(me(), true)
      if jarak(x, y, z, r.x, r.y, r.z) > 6.0 then lapor("dekati temanmu dulu"); return end
      ROLEPLAY.kirimJob("rekrut " .. j.id)
      lapor("tawaran rekrut dikirim")
    end }
    end
    if not j.mafia then
      item[#item + 1] = { "Kirim tagihan ke teman", function() menuTagih() end }
    end
  end
  item[#item + 1] = { "Tutup", function() end }
  bukaMenu("MENU JOB", item)
end

---------------------------------------------------------------- tawaran (sisi penerima)
local function jawabTawaran(terima)
  local tw = tawaran
  tawaran = nil
  local function kabarkan(msg) ROLEPLAY.kirimJob(msg, tw.dari) end    -- jawab ke pemain yang menawarkan
  if tw.jenis == "rekrut" then
    if terima then ambilJob(tw.job.id); kabarkan("rekrut_ok") else kabarkan("rekrut_tolak 0") end
    return
  end
  if tw.jenis == "tagihan" then
    if not terima then kabarkan("tagih_tolak 0"); return end
    local k = JOB.kurangUang(tw.jumlah)
    if k < tw.jumlah then lapor("uang tidak cukup, hanya terbayar " .. rupiah(k)) else lapor("kamu membayar tagihan " .. rupiah(k)) end
    kabarkan("tagih_ok " .. k)
    return
  end
  local b = tw.barang
  if not terima then kabarkan("tolak " .. b.kode); return end
  if state.uang < b.harga then
    lapor("uang tidak cukup")
    kabarkan("tolak " .. b.kode)
    return
  end
  local keInv = INVENTORY ~= nil and INVENTORY.jumlah ~= nil and INVENTORY.muat(b.kode, 1)
  if INVENTORY and not keInv then
    lapor("inventory penuh")
    kabarkan("tolak " .. b.kode)
    return
  end
  JOB.kurangUang(b.harga)
  if keInv then
    INVENTORY.tambah(b.kode, 1)           -- masuk inventory, dipakai lewat L1 + D-pad bawah
  elseif STATUS then
    if b.lapar > 0 then STATUS.tambah("lapar", b.lapar) end
    if b.haus > 0 then STATUS.tambah("haus", b.haus) end
  end
  lapor("kamu membeli " .. b.nama .. "\n-" .. rupiah(b.harga) .. (keInv and "\n(masuk inventory)" or ""))
  kabarkan("terima " .. b.kode)
end

---------------------------------------------------------------- gudang Pedagang (ambil barang jualan, gratis)
local GUDANG_MAKS = 10   -- paling banyak per jenis yang dibawa

local function ambilGudang(b, n)
  if not bekerja(5) then lapor("gudang hanya untuk Pedagang yang sedang duty"); return false end
  n = math.min(math.max(1, math.floor(tonumber(n) or 1)), GUDANG_MAKS - INVENTORY.jumlah(b.kode))
  if n < 1 then lapor("maksimal bawa " .. GUDANG_MAKS .. " " .. b.nama); return false end
  local total = b.harga * n
  if state.uang < total then lapor("uang tidak cukup\n" .. b.nama .. " x" .. n .. "  " .. rupiah(total)); return false end
  if not INVENTORY.tambah(b.kode, n) then lapor("inventory penuh"); return false end
  JOB.kurangUang(total)
  lapor(b.nama .. " x" .. n .. " diambil\n-" .. rupiah(total))
  return true
end

-- Tampil di inventory (mode toko): harga yang terlihat = harga jual ke pemain lain, dibandingkan dengan Warung Umum.
function JOB.menuGudang()
  if not bekerja(5) then lapor("gudang hanya untuk Pedagang yang sedang duty"); return end
  if not (INVENTORY and INVENTORY.bukaToko) then return end
  local daftar = {}
  for _, b in ipairs(BARANG) do                 -- modal = setengah harga jual ke pemain
    daftar[#daftar + 1] = { kode = b.kode, nama = b.nama, harga = b.harga // 2 }
  end
  INVENTORY.bukaToko("GUDANG PEDAGANG", daftar, ambilGudang)
end

---------------------------------------------------------------- warung (beli makanan dan minuman)
local menuWarung

-- true kalau barang boleh dijual sekarang. Papan pemain tidak memuat diriku sendiri, jadi dicek terpisah.
-- Selama papan belum pernah diterima dari server, barang bersyarat disembunyikan.
function JOB.bolehDijual(b)
  local id = b.hanyaKosong
  if not id then return true end
  if bekerja(id) then return false end
  if not (ROLEPLAY and ROLEPLAY.versiPapan and ROLEPLAY.versiPapan() > 0) then return false end
  for _, p in ipairs(ROLEPLAY.papan()) do
    if p.job == id and p.duty then return false end
  end
  return true
end

-- daftar barang warung saat ini. segar() mengisi ulang tabel yang sama selagi warung terbuka.
function JOB.daftarWarung()
  local daftar = {}
  local mintaAt = 0
  function daftar.segar()
    if ROLEPLAY and ROLEPLAY.mintaPapan and GetGameTimer() >= mintaAt then
      mintaAt = GetGameTimer() + 3000
      ROLEPLAY.mintaPapan()
    end
    local n = 0
    for _, b in ipairs(WARUNG_BARANG) do
      if JOB.bolehDijual(b) then n = n + 1; daftar[n] = b end
    end
    for k = #daftar, n + 1, -1 do daftar[k] = nil end
  end
  daftar.segar()
  return daftar
end

local function beliWarung(b, n)
  if not JOB.bolehDijual(b) then lapor(b.nama .. " tidak dijual\nada petugas yang sedang duty"); return false end
  n = math.max(1, math.floor(tonumber(n) or 1))
  local total = b.harga * n
  if state.uang < total then lapor("uang tidak cukup\n" .. b.nama .. " x" .. n .. "  " .. rupiah(total)); return false end
  local keInv = INVENTORY ~= nil and INVENTORY.muat ~= nil and INVENTORY.muat(b.kode, n)
  if INVENTORY and INVENTORY.muat and not keInv then lapor("inventory penuh"); return false end
  JOB.kurangUang(total)
  if keInv then
    INVENTORY.tambah(b.kode, n)
  elseif STATUS then
    for _ = 1, n do
      if b.lapar > 0 then STATUS.tambah("lapar", b.lapar) end
      if b.haus > 0 then STATUS.tambah("haus", b.haus) end
    end
  end
  lapor("kamu membeli " .. b.nama .. " x" .. n .. "\n-" .. rupiah(total) .. (keInv and "\n(masuk inventory)" or ""))
  return true
end

-- Warung Umum: tampilan inventory dua panel (kiri inventory pribadi, kanan barang warung) lewat inventory.lua.
-- Kalau inventory.lua tidak ada, jatuh ke menu job biasa.
function menuWarung()
  if INVENTORY and INVENTORY.bukaToko then
    INVENTORY.bukaToko("WARUNG", JOB.daftarWarung(), beliWarung)
    return
  end
  local item = {}
  for _, b in ipairs(JOB.daftarWarung()) do
    item[#item + 1] = { b.nama .. "  " .. rupiah(b.harga), function() beliWarung(b); menuWarung() end }
  end
  item[#item + 1] = { "Uangmu: " .. rupiah(state.uang), function() menuWarung() end }
  item[#item + 1] = { "Tutup", function() end }
  bukaMenu("WARUNG", item)
end

---------------------------------------------------------------- grade, titik duty / kendaraan, boss menu (esx_society)
-- Data grade dan titik ada di job_titik.lua (TITIK, disalin dari config script FiveM asli). Kas society, daftar pegawai, rekrut,
-- promosi dan pecat dipegang relay.py (paket "s"); di sini hanya menu dan penerimaan balasan.
local K = { kas = {}, hal = 0 }
local NOMINAL = { 1000, 5000, 10000, 50000, 100000, 500000 }
local BATAS_OBAT = { perban = 20, medikit = 5, tiketoplas = 5 }        -- limit item esx_ambulancejob.sql

function K.data() return TITIK and TITIK[state.job] end
function K.boss() local d = K.data(); return d ~= nil and state.grade == #d.grade - 1 end
function K.namaGrade(job, g)
  local d = TITIK and TITIK[job]; local e = d and d.grade[(g or 0) + 1]
  return e and e[2] or "?"
end
function K.kodeGrade() local d = K.data(); local e = d and d.grade[state.grade + 1]; return e and e[1] end

function K.toggleDuty()
  local j = jobAktif()
  if not j then return end
  if state.duty then dutyOff(); lapor("duty selesai")
  else state.duty = true; lapor(j.gaji > 0 and "duty mulai\ngaji tiap 10 menit" or "duty mulai") end
end

function K.menuDuty()
  local item = { { state.duty and "Duty: ON  (matikan)" or "Duty: OFF  (nyalakan)", function() K.toggleDuty() end } }
  JOB.tambahLoker(item)
  item[#item + 1] = { "Tutup", function() end }
  bukaMenu("RUANG GANTI", item)
end

-- kendaraan yang boleh diambil sesuai grade (Config.AuthorizedVehicles / AuthorizedHelicopters)
function K.kendaraanGrade(heli)
  local d = K.data(); local kode = K.kodeGrade()
  if not d then return {} end
  if d.kendSemua then return d.kendSemua end
  local tb = heli and d.heliKend or d.kend
  if not tb then return (jobAktif() and jobAktif().armada) or {} end
  local out = {}
  for _, k in ipairs(tb.Shared or {}) do out[#out + 1] = k end
  for _, k in ipairs(tb[kode] or {}) do out[#out + 1] = k end
  return out
end

-- Dipanggil mobil_dunia.lua setelah masuk lagi: kendaraan dinas yang dulu kutinggal jadi kendaraan kerjaku lagi.
-- Mengembalikan fungsi ganti(entitasBaru), atau nil kalau bukan kendaraan job ini / aku sudah punya kendaraan.
function JOB.klaimDinas(v, model)
  if ada(kendaraanKerja) then return nil end
  local j = jobAktif()
  if not j then return nil end
  local daftar = { j.heli and { j.heli.model } }
  for _, l in pairs({ j.armada or {}, K.kendaraanGrade(false), K.kendaraanGrade(true) }) do
    for _, k in ipairs(l) do daftar[#daftar + 1] = k end
  end
  for _, k in pairs(daftar) do
    if (native.joaat(k[1]) & 0xFFFFFFFF) == model then
      kendaraanKerja = v
      return function(baru) kendaraanKerja = baru end
    end
  end
end

function K.titikBebas(pts)
  for _, p in ipairs(pts) do
    if not ya(N.IS_ANY_VEHICLE_NEAR_POINT(p.x, p.y, p.z, 3.0)) then return p end
  end
end

-- polisi: selama kendaraan dinas masih keluar, titik pengambilan hanya bisa menyimpan
function K.masihKeluar() return state.job == 1 and ada(kendaraanKerja) end

function K.menuKendaraan(titik, heli)
  if K.masihKeluar() then
    bukaMenu("KENDARAAN DINAS", { { "Simpan kendaraan", function() K.simpanKendaraan() end }, { "Tutup", function() end } })
    return
  end
  if not state.duty then lapor("nyalakan duty dulu"); return end
  local daftar = K.kendaraanGrade(heli)
  if #daftar == 0 then lapor("tidak ada " .. (heli and "helikopter" or "kendaraan") .. " untuk grade " .. K.namaGrade(state.job, state.grade)); return end
  local item = {}
  for _, k in ipairs(daftar) do
    item[#item + 1] = { k[2], function()
      hapusKendaraan()
      local p = K.titikBebas(titik)
      if not p then lapor("tempat parkir penuh"); return end
      ambilKendaraan(jobAktif(), { k[1], k[2] }, p)
    end }
  end
  item[#item + 1] = { "Tutup", function() end }
  bukaMenu(heli and "HELIKOPTER" or "KENDARAAN DINAS", item)
end

function K.simpanKendaraan()
  if ada(kendaraanKerja) then hapusKendaraan(); lapor("kendaraan disimpan") else lapor("tidak ada kendaraan kerja") end
end

function K.menuFarmasi() JOB.bukaBrankasJob(JOB.BRANKAS_JOB.farmasi) end

-- satu titik Pillbox: duty + ruang ganti (seragam ikut duty), pengambilan barang, boss menu
function K.menuPusat()
  local item = {
    { state.duty and "Ruang ganti: duty OFF (lepas seragam)" or "Ruang ganti: duty ON (pakai seragam)", function() K.toggleDuty() end },
    { "Ambil barang", function() K.menuFarmasi() end } }
  JOB.tambahLoker(item)
  if K.boss() then item[#item + 1] = { "Boss menu", function() K.menuBoss() end } end
  item[#item + 1] = { "Tutup", function() end }
  bukaMenu("RUMAH SAKIT PILLBOX", item)
end

-- menu aksi job (ambulance: AmbulanceActions, mechanic: MechanicActions, taxi: TaxiActions, pedagang: PedagangActions)
function K.menuAksi(st)
  local item = { { state.duty and "Duty: ON  (matikan)" or "Duty: OFF  (nyalakan)", function() K.toggleDuty() end } }
  JOB.tambahLoker(item)
  if state.job == 2 and st.kend then
    item[#item + 1] = { "Ambil kendaraan", function() K.menuKendaraan(st.kend[1].p, false) end }
  end
  if state.job == 2 then                       -- locker mekanik: kit untuk dijual / diberikan ke warga (inventory, R1)
    item[#item + 1] = { "Brankas Mekanik", function() JOB.bukaBrankasJob(JOB.BRANKAS_JOB.mekanik) end }
  end
  if K.boss() then item[#item + 1] = { "Boss menu", function() K.menuBoss() end } end
  item[#item + 1] = { "Tutup", function() end }
  bukaMenu(jobAktif() and jobAktif().nama:upper() or "JOB", item)
end

---------------------------------------------------------------- boss menu (esx_society:openBossMenu)
function JOB.bukaBoss() K.menuBoss() end

function JOB.bukaBrankas() menuBrankas() end

-- Black market (port esx_blackmarket): hanya job mafia. Ubah barang dan harga di sini. Dibayar uang tunai.
JOB.PASAR_GELAP = {
  pos = { x = 1915.44, y = 582.79, z = 175.37 },
  barang = {
    { kode = "dietrich", nama = "Lockpick", harga = 2500 },
    { kode = "rompi", nama = "Bulletproof", harga = 30000 },
    { kode = "peluru", nama = "Peluru (Clip)", harga = 5000 },
  },
  senjata = {                                  -- per kategori: { kode, nama, harga, peluru }. Hanya pistol, SMG, dan senapan.
    { "Pistol", {
      { "weapon_pistol", "Pistol", 11500, 60 },
      { "weapon_combatpistol", "Combat pistol", 15000, 60 },
      { "weapon_appistol", "AP pistol", 45000, 90 },
      { "weapon_pistol50", "Pistol .50", 30000, 60 },
      { "weapon_heavypistol", "Heavy pistol", 34000, 60 },
      { "weapon_snspistol", "SNS pistol", 19000, 60 },
      { "weapon_vintagepistol", "Vintage pistol", 23000, 60 },
      { "weapon_revolver", "Revolver", 38000, 60 },
    } },
    { "SMG", {
      { "weapon_machinepistol", "Machine pistol", 56000, 90 },
      { "weapon_microsmg", "Micro SMG", 60000, 150 },
      { "weapon_minismg", "Mini SMG", 64000, 150 },
      { "weapon_smg", "SMG", 75000, 150 },
    } },
    { "Senapan", {
      { "weapon_assaultrifle", "Assault rifle", 113000, 120 },
      { "weapon_carbinerifle", "Carbine rifle", 120000, 120 },
      { "weapon_specialcarbine", "Special carbine", 132000, 120 },
      { "weapon_compactrifle", "Compact rifle", 105000, 120 },
      { "weapon_musket", "Musket", 45000, 30 },
      { "weapon_heavysniper", "Heavy sniper", 375000, 20 },
    } },
  },
}

function JOB.bukaPasarGelap()
  local j = jobAktif()
  if not (j and j.mafia) then return end
  local item = {}
  for _, b in ipairs(JOB.PASAR_GELAP.barang) do
    item[#item + 1] = { b.nama .. "  " .. rupiah(b.harga), function()
      if state.uang < b.harga then lapor("uang tidak cukup")
      elseif INVENTORY and INVENTORY.tambah(b.kode, 1) then
        JOB.kurangUang(b.harga); lapor("membeli " .. b.nama)
      else lapor("inventory penuh") end
      JOB.bukaPasarGelap()
    end }
  end
  for _, k in ipairs(JOB.PASAR_GELAP.senjata) do
    item[#item + 1] = { k[1], function() JOB.pasarSenjata(k) end }
  end
  item[#item + 1] = { "Tutup", function() end }
  bukaMenu("BLACK MARKET", item)
end

function JOB.pasarSenjata(k)          -- satu kategori senjata (dipisah supaya menu muat di layar)
  local item = {}
  for _, w in ipairs(k[2]) do
    item[#item + 1] = { w[2] .. "  " .. rupiah(w[3]), function()
      local punya = ya(N.HAS_PED_GOT_WEAPON(me(), native.joaat(w[1]), false))
      if state.uang < w[3] then lapor("uang tidak cukup")
      elseif punya and not JOB.pinjamanMafia[w[1]] then lapor("kamu sudah punya " .. w[2])
      elseif not punya and INVENTORY and INVENTORY.bisaBawaSenjata and not INVENTORY.bisaBawaSenjata(w[1]) then lapor("inventory senjata penuh")
      else
        JOB.kurangUang(w[3])
        JOB.pinjamanMafia[w[1]] = nil                -- dibeli = milik sendiri, tidak diambil lagi saat off duty
        N.GIVE_WEAPON_TO_PED(me(), native.joaat(w[1]), w[4], false, false)
        lapor("membeli " .. w[2])
      end
      JOB.pasarSenjata(k)
    end }
  end
  item[#item + 1] = { "Kembali", function() JOB.bukaPasarGelap() end }
  bukaMenu(k[1]:upper(), item)
end

function JOB.hapusBlipMafia()
  for _, b in ipairs(JOB.blipMafia or {}) do hapusBlip(b) end
  JOB.blipMafia, JOB.kunciBlipMafia = {}, nil
end

function JOB.segarBlipMafia()
  local j = jobAktif()
  local kunci = j and j.mafia and j.data and (j.id .. "|" .. j.data) or nil
  local utuh = kunci == JOB.kunciBlipMafia
  for _, b in ipairs(JOB.blipMafia or {}) do
    if not ya(N.DOES_BLIP_EXIST(b)) then utuh = false end
  end
  if utuh then return end
  JOB.hapusBlipMafia()
  if not kunci then return end
  local function pasang(p, sprite, warna, nama)
    if p then JOB.blipMafia[#JOB.blipMafia + 1] = buatBlip(p.x, p.y, p.z, sprite, warna, nama) end
  end
  pasang(j.base, j.sprite, j.warna, "Markas " .. j.nama)
  pasang(j.blackmarket, 110, 1, "Black Market")
  for _, p in ipairs(j.blipLain or {}) do pasang(p, p.sprite, p.warna, p.nama) end
  JOB.kunciBlipMafia = kunci
end

function JOB.garasiMafia()          -- dipakai garasi.lua
  local j = jobAktif()
  local g = j and j.mafia and j.garasi
  if not g then return nil end
  local m = { g.x, g.y, g.z }
  return { nama = "Garasi_" .. j.nama, Marker = m, Spawner = { g.x, g.y, g.z - 1.0 }, Deleter = m, Heading = g.h }
end

function menuBrankas()
  local j = jobAktif()
  if not (j and j.mafia) then return end
  ROLEPLAY.kirimSociety("m " .. j.id)
  local item = {
    { "Barang & senjata", function()
      if INVENTORY and INVENTORY.bukaBagasi then INVENTORY.bukaBagasi("0-F" .. j.id, "BRANKAS") end
    end },
    { "Setor uang", function() K.menuNominal(false) end },
  }
  if K.boss() then item[#item + 1] = { "Tarik uang", function() K.menuNominal(true) end } end
  item[#item + 1] = { "Tutup", function() end }
  bukaMenu("BRANKAS " .. j.nama:upper(), item)
end

function K.judulBoss() return "BOSS MENU - KAS " .. (K.kas[state.job] and rupiah(K.kas[state.job]) or "...") end

function K.menuBoss()
  if not K.data() then return end
  if not K.boss() then lapor("hanya boss yang bisa membuka menu ini"); return end
  ROLEPLAY.kirimSociety("m " .. state.job)
  bukaMenu(K.judulBoss(), {
    { "Tarik uang society", function() K.menuNominal(true) end },
    { "Setor uang society", function() K.menuNominal(false) end },
    { "Manajemen pegawai", function() K.menuPegawai() end },
    { "Tutup", function() end } })
  menu.tag = "boss"
end

function K.menuNominal(tarik)
  local item = {}
  for _, n in ipairs(NOMINAL) do
    item[#item + 1] = { rupiah(n), function()
      if tarik then
        ROLEPLAY.kirimSociety("w " .. state.job .. " " .. n)
      else
        if state.uang < n then lapor("uang tidak cukup"); return end
        JOB.kurangUang(n)
        ROLEPLAY.kirimSociety("d " .. state.job .. " " .. n)
        lapor("kamu menyetor " .. rupiah(n))
      end
      K.menuBoss()
    end }
  end
  item[#item + 1] = { "Kembali", function() if K.boss() then K.menuBoss() end end }
  bukaMenu(tarik and "JUMLAH YANG DITARIK" or "JUMLAH YANG DISETOR", item)
end

function K.menuPegawai()
  bukaMenu("MANAJEMEN PEGAWAI", {
    { "Daftar pegawai", function() K.hal = 0; ROLEPLAY.kirimSociety("l " .. state.job .. " 0") end },
    { "Rekrut pemain online", function() ROLEPLAY.kirimSociety("o " .. state.job) end },
    { "Kembali", function() K.menuBoss() end } })
end

function K.menuUbah(e)
  local item = {}
  for g, gr in ipairs(TITIK[state.job].grade) do
    item[#item + 1] = { gr[2] .. ((g - 1) == e.grade and "  (sekarang)" or ""), function()
      ROLEPLAY.kirimSociety(string.format("s %d %s %d", state.job, e.id, g - 1))
      lapor("kamu mengubah grade " .. e.nama .. " jadi " .. gr[2])
    end }
  end
  item[#item + 1] = { "Pecat", function()
    ROLEPLAY.kirimSociety(string.format("s %d %s -1", state.job, e.id))
    lapor("kamu memecat " .. e.nama)
  end }
  item[#item + 1] = { "Kembali", function() ROLEPLAY.kirimSociety("l " .. state.job .. " " .. K.hal) end }
  bukaMenu("UBAH " .. e.nama:upper(), item)
end

function K.tampilPegawai(hal, total, daftar)
  K.hal = hal
  local item = {}
  for _, e in ipairs(daftar) do
    item[#item + 1] = { e.nama .. " - " .. K.namaGrade(state.job, e.grade), function() K.menuUbah(e) end }
  end
  if hal > 0 then item[#item + 1] = { "Halaman sebelumnya", function() ROLEPLAY.kirimSociety("l " .. state.job .. " " .. (hal - 1)) end } end
  if (hal + 1) * 8 < total then item[#item + 1] = { "Halaman berikutnya", function() ROLEPLAY.kirimSociety("l " .. state.job .. " " .. (hal + 1)) end } end
  item[#item + 1] = { "Kembali", function() K.menuPegawai() end }
  bukaMenu("PEGAWAI (" .. total .. ")", item)
end

function K.tampilRekrut(daftar)
  local item = {}
  for _, e in ipairs(daftar) do
    item[#item + 1] = { e.nama, function()
      bukaMenu("REKRUT " .. e.nama:upper() .. "?", {
        { "Tidak", function() K.menuPegawai() end },
        { "Ya", function()
          ROLEPLAY.kirimSociety(string.format("s %d %s 0", state.job, e.id))
          lapor("kamu merekrut " .. e.nama)
        end } })
    end }
  end
  if #daftar == 0 then item[#item + 1] = { "(tidak ada pemain online lain)", function() K.menuPegawai() end } end
  item[#item + 1] = { "Kembali", function() K.menuPegawai() end }
  bukaMenu("REKRUT", item)
end

-- balasan / dorongan relay (roleplay.lua meneruskan paket "s")
function JOB.terimaSociety(p)
  local c, sisa = p:match("^(%a) (.*)$")
  if not c then return end
  if c == "k" then              -- "k 13|nama|markas|brankas|garasi|blip,blip" dari relay
    local id, n, m, b, g, bm, bl = sisa:match("^(%d+)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|(.*)$")
    local j = JOBS[tonumber(id) or 0]
    if not (j and j.mafia) then return end
    local function titik(s)
      local t = {}
      for v in s:gmatch("%S+") do t[#t + 1] = tonumber(v) end
      if #t >= 3 then return { x = t[1], y = t[2], z = t[3], h = t[4] or 0.0 } end
    end
    j.nama, j.aktif = n, true
    j.base, j.brankas, j.garasi = titik(m), titik(b), titik(g)
    j.blackmarket = titik(bm) or JOB.PASAR_GELAP.pos      -- belum diatur admin: lokasi bawaan esx_blackmarket
    j.blipLain = {}
    for e in bl:gmatch("[^,]+") do
      local s, w, x, y, z, nm = e:match("^(%d+) (%d+) (%S+) (%S+) (%S+) (.+)$")
      if s then j.blipLain[#j.blipLain + 1] = { sprite = tonumber(s), warna = tonumber(w), x = tonumber(x), y = tonumber(y), z = tonumber(z), nama = nm } end
    end
    j.data = sisa
  elseif c == "g" then           -- "g 13 nama1|nama2|..." : nama grade mafia dari admin
    local id, daftar = sisa:match("^(%d+) (.+)$")
    id = tonumber(id)
    if id and JOBS[id] and JOBS[id].mafia then
      local i = 0
      for n in daftar:gmatch("[^|]+") do
        i = i + 1
        if TITIK[id].grade[i] then TITIK[id].grade[i][2] = n end
      end
    end
  elseif c == "a" then           -- daftar mafia yang masih ada
    local ada = {}
    for id in sisa:gmatch("%d+") do ada[tonumber(id)] = true end
    for id = 13, 17 do
      if not ada[id] then
        local j = JOBS[id]
        j.aktif, j.base, j.brankas, j.garasi, j.blackmarket, j.blipLain, j.data = false, nil, nil, nil, nil, nil, nil
      end
    end
    JOB.segarBlipMafia()
  elseif c == "m" then
    local job, uang = sisa:match("^(%d+) (%d+)$")
    job, uang = tonumber(job), tonumber(uang)
    if job then
      K.kas[job] = uang
      if menu and menu.tag == "boss" and job == state.job then menu.judul = K.judulBoss() end
    end
  elseif c == "w" then
    local job, jml = sisa:match("^(%d+) (%d+)$")
    jml = tonumber(jml)
    if jml and jml > 0 then JOB.tambahUang(jml); lapor("kamu menarik " .. rupiah(jml))
    elseif job then lapor("kas society tidak cukup") end
  elseif c == "l" then
    local job, hal, total, daftar = sisa:match("^(%d+) (%d+) (%d+) ?(.*)$")
    if not job or tonumber(job) ~= state.job then return end
    local t = {}
    for e in (daftar or ""):gmatch("[^;]+") do
      local id, g, n = e:match("^(%x+)|(%d+)|(.*)$")
      if id then t[#t + 1] = { id = id, grade = tonumber(g), nama = n } end
    end
    K.tampilPegawai(tonumber(hal), tonumber(total), t)
  elseif c == "o" then
    local job, daftar = sisa:match("^(%d+) ?(.*)$")
    if not job or tonumber(job) ~= state.job then return end
    local t = {}
    for e in (daftar or ""):gmatch("[^;]+") do
      local id, n = e:match("^(%x+)|(.*)$")
      if id then t[#t + 1] = { id = id, nama = n } end
    end
    K.tampilRekrut(t)
  elseif c == "s" then
    local _, st = sisa:match("^(%d+) (%a+)$")
    if st == "gagal" then lapor("aksi ditolak server") end
    if st == "ok" and menu == nil and state.job > 0 then ROLEPLAY.kirimSociety("l " .. state.job .. " " .. K.hal) end
  elseif c == "t" then
    -- dorongan: boss mengubah job / grade-ku. "t <job baru> <grade baru> <job society>"
    local nj, ng, sj = sisa:match("^(%d+) (%d+) (%d+)$")
    nj, ng, sj = tonumber(nj), tonumber(ng), tonumber(sj)
    if not nj or (nj ~= 0 and not JOBS[nj]) then return end
    state.asal, state.asalGrade = 0, 0       -- keputusan boss / admin menghapus job semula
    -- relay mengulang dorongan ini sampai PS4 menyimpan job yang sama: kalau sudah sama, cukup simpan
    if nj == state.job and ng == state.grade then simpan(); return end
    if nj == 0 then
      dutyOff(); state.job, state.grade = 0, 0; simpan()
      lapor("kamu dipecat dari " .. (JOBS[sj] and JOBS[sj].nama or "job"))
    else
      local baruJob = state.job ~= nj
      if baruJob then dutyOff(); state.job = nj end
      local lama = state.grade
      state.grade = ng; simpan()
      if baruJob then lapor("kamu direkrut jadi " .. JOBS[nj].nama)
      elseif ng > lama then lapor("kamu dipromosikan jadi " .. K.namaGrade(nj, ng))
      else lapor("gradeMu sekarang " .. K.namaGrade(nj, ng)) end
    end
  end
end

---------------------------------------------------------------- loop utama (tiap frame)
local function titikDekat()
  local x, y, z = N.GET_ENTITY_COORDS(me(), true)
  local daftar = { { JOBCENTER, "Job Center", menuJobCenter, 80, 160, 255 } }
  local j = jobAktif()
  local dt = j and TITIK and TITIK[j.id]
  if dt then
    -- titik asli script FiveM: ruang ganti (duty), armory, kendaraan, helikopter, farmasi, menu aksi, boss, simpan kendaraan
    for _, st in ipairs(dt.stasiun) do
      for _, p in ipairs(st.pusat or {}) do daftar[#daftar + 1] = { p, "Menu rumah sakit", K.menuPusat, 255, 200, 60 } end
      for _, p in ipairs(st.cloak or {}) do daftar[#daftar + 1] = { p, "Ruang ganti (duty)", K.menuDuty, 255, 200, 60 } end
      for _, p in ipairs(st.armory or {}) do daftar[#daftar + 1] = { p, "Armory", menuArsenal, 255, 120, 60 } end
      for _, p in ipairs(st.aksi or {}) do daftar[#daftar + 1] = { p, "Menu " .. j.nama, function() K.menuAksi(st) end, 255, 200, 60 } end
      for _, p in ipairs(st.farmasi or {}) do daftar[#daftar + 1] = { p, "Farmasi", K.menuFarmasi, 120, 255, 200 } end
      for _, p in ipairs(st.boss or {}) do daftar[#daftar + 1] = { p, "Boss menu", K.menuBoss, 255, 60, 60 } end
      for _, v in ipairs(st.kend or {}) do daftar[#daftar + 1] = { v.s, K.masihKeluar() and "Simpan kendaraan" or "Ambil kendaraan", function() K.menuKendaraan(v.p, false) end, 120, 255, 160 } end
      for _, v in ipairs(st.heli or {}) do daftar[#daftar + 1] = { v.s, "Helipad", function() K.menuKendaraan(v.p, true) end, 120, 200, 255 } end
      for _, p in ipairs(st.simpan or {}) do daftar[#daftar + 1] = { p, "Simpan kendaraan", K.simpanKendaraan, 255, 90, 90 } end
    end
  elseif j and j.base then
    daftar[2] = { j.base, "Markas " .. j.nama, menuMarkas, 255, 200, 60 }
    if j.heli then
      daftar[3] = { j.heli.ambil, "Helipad", function()
        if not state.duty then lapor("nyalakan duty dulu"); return end
        ambilKendaraan(j, { j.heli.model, j.heli.nama }, j.heli.spawn)
      end, 120, 255, 160 }
    end
  end
  if j and j.mafia and j.base then daftar[#daftar + 1] = { j.base, "Markas " .. j.nama, menuMarkas, 200, 40, 40 } end
  if j and j.mafia and j.brankas then daftar[#daftar + 1] = { j.brankas, "Brankas " .. j.nama, function() JOB.bukaBrankas() end, 60, 200, 90 } end
  if j and j.mafia and j.blackmarket then daftar[#daftar + 1] = { j.blackmarket, "Black Market", function() JOB.bukaPasarGelap() end, 255, 0, 0 } end
  if j and j.gudang then daftar[#daftar + 1] = { j.gudang, "Gudang Pedagang", function() JOB.menuGudang() end, 180, 110, 255 } end
  for _, w in ipairs(WARUNG) do daftar[#daftar + 1] = { w, "Warung (beli makanan & minuman)", menuWarung, 90, 220, 90 } end
  if j and j.id == 2 and state.duty and MODIF then      -- titik modif (modif.lua): radius lebih lebar karena naik kendaraan
    daftar[#daftar + 1] = { MODIF.POS, "Modifikasi kendaraan", MODIF.buka, 255, 140, 0, 4.0 }
  end
  local dekat
  for _, d in ipairs(daftar) do
    local p = d[1]
    local jr = jarak(x, y, 0.0, p.x, p.y, 0.0)
    if jr < 30.0 then
      N.DRAW_MARKER(1, p.x, p.y, p.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.6, 1.6, 0.8, d[4], d[5], d[6], 110,
        false, false, 2, false, nil, nil, false)
    end
    if jr < (d[7] or RADIUS) and math.abs(z - p.z) < 3.0 then dekat = d end
  end
  return dekat
end

-- ikon job (pixel-art dari esx_customui/html/img/jobs; medis digambar manual). tiap run: { baris, kolom0, kolom1, r, g, b }
local IKON_JOB = {
  [0] = { {1,7,8,60,60,60},{1,8,12,60,84,84},{2,7,9,60,84,84},{2,9,11,60,60,84},{2,11,13,60,84,84},{3,6,7,60,60,84},{3,7,13,60,84,84},{4,7,14,60,84,84},{5,6,7,60,60,84},{5,7,8,60,84,84},{5,8,9,60,60,84},{5,9,11,60,84,84},{5,11,12,60,60,84},{5,12,14,60,84,84},{6,6,7,60,60,84},{6,7,8,60,84,84},{6,8,9,60,60,84},{6,9,11,60,84,84},{6,11,12,60,60,84},{6,12,14,60,84,84},{7,6,8,60,84,84},{7,8,9,60,60,84},{7,9,11,60,84,84},{7,11,12,60,60,84},{7,12,14,60,84,84},{8,7,9,60,84,84},{8,9,11,60,60,84},{8,11,12,60,84,84},{8,12,13,60,60,84},{9,8,9,60,84,84},{9,9,11,60,60,84},{9,11,12,60,84,84},{10,7,13,60,84,84},{11,6,7,60,60,60},{11,7,8,60,84,84},{11,8,12,60,60,60},{11,12,13,60,84,84},{11,13,14,60,60,60},{12,4,5,36,156,156},{12,5,6,36,108,132},{12,6,7,36,84,108},{12,8,11,36,108,108},{12,12,14,36,108,108},{12,15,16,36,132,156},{13,2,3,60,60,60},{13,3,4,60,84,84},{13,4,5,36,156,156},{13,5,6,36,132,156},{13,6,7,12,156,156},{13,7,8,36,156,156},{13,8,9,36,132,156},{13,9,10,12,156,156},{13,10,13,36,156,156},{13,13,14,12,156,156},{13,14,15,36,132,156},{13,15,16,36,156,156},{13,16,17,60,84,84},{13,17,18,60,60,84},{14,2,4,60,84,84},{14,4,5,36,156,156},{14,5,6,36,132,156},{14,7,8,36,132,156},{14,11,12,36,132,156},{14,15,16,12,156,156},{14,16,18,60,84,84},{15,2,4,60,84,84},{15,4,5,12,156,156},{15,5,6,36,156,156},{15,9,10,36,156,180},{15,15,16,36,156,156},{15,16,17,60,60,84},{15,17,18,60,84,84},{16,2,4,60,84,84},{16,4,5,36,156,156},{16,5,6,36,156,180},{16,9,10,36,180,180},{16,10,11,36,132,156},{16,13,14,36,132,156},{16,15,16,12,156,156},{16,16,18,60,84,84},{17,4,5,36,132,156},{17,5,6,36,156,156},{17,7,8,36,132,156},{17,9,10,36,156,156},{17,11,12,36,132,156},{17,15,16,36,156,156},{18,4,7,36,132,156},{18,7,8,36,156,180},{18,8,9,36,132,156},{18,10,11,36,132,156},{18,11,12,36,156,156},{18,12,14,36,132,156},{18,14,15,36,156,156},{18,15,16,36,132,156},{19,5,6,36,132,156} },
  [1] = { {0,8,9,60,84,108},{0,9,10,108,132,156},{0,10,11,132,132,156},{0,11,12,84,108,108},{0,12,13,60,84,108},{1,6,8,60,84,108},{1,8,9,84,108,132},{1,9,11,204,204,204},{1,11,12,108,132,156},{1,12,14,60,84,108},{2,5,6,60,84,108},{2,6,7,84,108,108},{2,7,8,60,84,108},{2,8,9,108,132,132},{2,9,10,204,204,204},{2,10,11,180,204,204},{2,11,12,132,132,156},{2,12,13,60,84,108},{2,13,14,60,108,108},{2,14,15,60,84,108},{3,5,9,60,84,108},{3,9,11,132,156,156},{3,11,15,60,84,108},{4,5,9,60,84,108},{4,9,11,36,60,84},{4,11,15,60,84,108},{5,6,7,60,84,108},{5,7,13,36,60,84},{5,13,14,60,84,108},{6,5,6,252,204,84},{6,6,7,228,204,108},{6,7,9,204,180,84},{6,9,11,180,156,84},{6,11,13,204,180,84},{6,13,14,228,204,108},{6,14,15,252,204,84},{7,5,6,252,180,84},{7,6,7,252,228,108},{7,7,8,252,204,84},{7,8,12,252,228,84},{7,12,13,252,204,84},{7,13,14,252,228,108},{7,14,15,252,180,84},{8,6,14,252,204,84},{9,7,8,252,228,108},{9,8,12,252,204,84},{9,12,13,252,228,108},{10,7,8,252,204,84},{10,8,9,252,204,108},{10,9,11,252,204,84},{10,11,12,252,204,108},{10,12,13,252,204,84},{11,7,8,252,180,60},{11,8,12,252,204,84},{11,12,13,228,180,84},{12,6,7,204,204,228},{12,7,8,228,204,180},{12,8,9,252,180,108},{12,9,11,252,180,84},{12,11,12,228,180,108},{12,12,13,228,204,180},{12,13,14,204,228,228},{13,4,6,60,84,108},{13,6,7,156,180,180},{13,7,8,204,228,252},{13,8,9,204,204,228},{13,9,11,204,180,156},{13,11,12,204,204,228},{13,12,13,204,228,252},{13,13,14,156,180,180},{13,14,16,60,84,108},{14,2,7,60,84,108},{14,7,8,180,204,204},{14,8,9,228,228,252},{14,9,11,108,132,156},{14,11,12,228,228,252},{14,12,13,180,204,204},{14,13,15,60,84,108},{14,15,16,60,108,108},{14,16,18,60,84,108},{15,0,1,60,84,108},{15,1,2,60,108,108},{15,2,7,60,84,108},{15,7,8,108,132,156},{15,8,9,204,204,228},{15,9,11,60,84,108},{15,11,12,204,204,228},{15,12,13,108,132,156},{15,13,14,36,84,84},{15,14,18,60,84,108},{15,18,19,60,108,108},{15,19,20,60,84,108},{16,0,8,60,84,108},{16,8,9,108,108,132},{16,9,11,60,84,84},{16,11,12,108,132,132},{16,12,13,60,84,108},{16,13,14,108,132,156},{16,14,15,180,180,204},{16,15,16,132,132,156},{16,16,20,60,84,108},{17,0,13,60,84,108},{17,13,15,180,180,204},{17,15,16,180,204,204},{17,16,20,60,84,108},{18,0,9,60,84,108},{18,9,11,60,84,84},{18,11,13,60,84,108},{18,13,14,156,180,180},{18,14,15,204,204,204},{18,15,16,180,180,180},{18,16,20,60,84,108},{19,0,9,60,84,108},{19,9,11,60,84,84},{19,11,14,60,84,108},{19,14,15,108,132,156},{19,15,16,84,108,108},{19,16,20,60,84,108} },
  [2] = { {0,11,12,36,108,180},{0,12,13,36,108,156},{1,9,15,60,132,204},{2,8,15,60,132,204},{2,15,16,60,156,204},{3,7,8,60,132,204},{3,8,9,60,156,204},{3,9,17,60,132,204},{4,7,17,60,132,204},{5,7,8,84,156,228},{5,8,9,84,180,252},{5,9,10,60,156,228},{5,10,11,60,132,204},{5,11,12,84,132,180},{5,12,13,84,132,156},{5,13,14,84,132,180},{5,14,15,60,156,204},{5,15,16,60,156,228},{5,16,17,84,180,252},{6,7,8,84,108,132},{6,8,9,108,156,204},{6,9,10,156,156,156},{6,10,11,180,156,132},{6,11,12,204,132,108},{6,12,13,180,132,84},{6,13,14,204,132,108},{6,14,15,180,132,108},{6,15,16,132,156,156},{6,16,17,84,132,180},{7,7,8,156,60,36},{7,8,9,204,156,108},{7,9,10,228,156,132},{7,10,11,204,156,132},{7,11,14,228,180,132},{7,14,15,204,156,132},{7,15,16,228,180,132},{7,16,17,180,84,60},{8,7,8,204,156,132},{8,8,9,228,180,156},{8,9,11,132,84,60},{8,11,12,228,180,156},{8,12,13,204,180,132},{8,13,14,204,156,108},{8,14,15,108,36,36},{8,15,16,204,156,132},{8,16,17,228,180,132},{8,17,18,204,156,132},{9,7,8,204,180,132},{9,8,9,228,180,132},{9,9,10,180,132,108},{9,10,11,180,156,108},{9,11,12,228,180,132},{9,12,13,204,180,132},{9,13,14,204,156,132},{9,14,15,180,132,108},{9,15,16,204,180,132},{9,16,17,228,180,156},{9,17,18,204,180,132},{10,8,11,228,180,132},{10,11,12,204,156,108},{10,12,13,204,132,84},{10,13,14,204,180,132},{10,14,16,228,180,132},{10,16,17,204,180,132},{11,4,5,108,108,132},{11,8,9,228,180,132},{11,9,14,204,180,132},{11,14,15,204,156,132},{11,15,16,228,180,156},{11,16,17,204,180,132},{12,0,1,108,108,132},{12,4,5,108,108,132},{12,8,9,204,180,132},{12,9,10,228,180,156},{12,10,14,204,132,108},{12,14,15,204,156,132},{12,15,16,228,180,132},{13,0,2,108,108,132},{13,4,5,108,132,132},{13,9,11,228,180,132},{13,11,14,204,156,132},{13,14,15,228,180,132},{14,0,1,108,108,132},{14,1,2,108,132,132},{14,2,3,108,108,132},{14,3,4,108,132,132},{14,4,5,108,108,132},{14,10,11,228,180,132},{14,11,13,204,180,132},{14,13,14,228,180,156},{14,14,15,204,156,132},{15,1,2,108,108,132},{15,2,3,108,132,132},{15,3,4,108,108,132},{15,9,10,204,204,204},{15,10,13,204,156,132},{15,13,14,228,180,132},{15,14,15,204,180,156},{16,2,3,108,132,132},{16,6,7,228,228,228},{16,7,8,84,132,180},{16,8,9,60,132,180},{16,9,10,228,228,228},{16,10,11,204,204,180},{16,11,13,228,180,156},{16,13,14,204,180,180},{16,14,15,228,228,228},{16,15,16,132,180,204},{16,16,17,12,108,156},{16,17,18,180,204,228},{16,18,19,228,228,228},{17,2,3,108,132,132},{17,5,7,204,228,228},{17,7,8,84,132,180},{17,8,9,36,108,156},{17,9,14,84,132,180},{17,14,15,60,132,180},{17,15,16,60,108,156},{17,16,17,12,84,156},{17,17,18,156,180,204},{17,18,19,228,228,252},{17,19,20,204,204,228},{18,2,3,108,132,132},{18,5,6,228,228,228},{18,6,7,204,228,228},{18,7,8,84,132,180},{18,8,13,36,108,156},{18,13,14,12,84,156},{18,14,15,132,180,204},{18,15,16,228,228,252},{18,16,17,108,156,180},{18,17,18,156,180,204},{18,18,19,228,228,228},{18,19,20,204,204,228},{19,2,3,108,132,132},{19,5,6,228,228,228},{19,6,7,204,228,228},{19,7,8,84,132,180},{19,8,14,36,108,156},{19,14,15,84,132,180},{19,15,16,132,180,204},{19,16,17,60,132,180},{19,17,18,156,180,204},{19,18,19,204,228,228},{19,19,20,204,204,228} },
  [3] = { {2,7,13,228,36,36},{3,7,13,228,36,36},{4,7,13,228,36,36},{5,7,13,228,36,36},{6,7,13,228,36,36},{7,2,18,228,36,36},{8,2,18,228,36,36},{9,2,18,228,36,36},{10,2,18,228,36,36},{11,2,18,228,36,36},{12,2,18,228,36,36},{13,7,13,228,36,36},{14,7,13,228,36,36},{15,7,13,228,36,36},{16,7,13,228,36,36},{17,7,13,228,36,36} },
  [4] = { {0,8,12,252,156,36},{1,5,15,252,156,36},{2,4,16,252,156,36},{3,3,17,252,156,36},{4,2,6,252,156,36},{4,6,14,252,132,36},{4,14,18,252,156,36},{5,1,5,252,156,36},{5,5,6,252,132,36},{5,6,7,252,180,108},{5,7,8,252,228,204},{5,8,12,252,228,180},{5,12,13,252,228,204},{5,13,14,252,180,108},{5,14,15,252,132,36},{5,15,19,252,156,36},{6,1,5,252,156,36},{6,5,6,252,156,60},{6,6,7,252,252,228},{6,7,8,252,180,132},{6,8,12,252,180,108},{6,12,13,252,180,132},{6,13,14,252,252,228},{6,14,15,252,156,60},{6,15,19,252,156,36},{7,1,4,252,156,36},{7,4,5,252,132,12},{7,5,6,252,204,132},{7,6,7,252,204,156},{7,7,13,252,132,12},{7,13,14,252,204,156},{7,14,15,252,204,132},{7,15,16,252,132,12},{7,16,19,252,156,36},{8,0,5,252,156,36},{8,5,6,252,252,228},{8,6,7,252,204,156},{8,7,13,252,180,108},{8,13,14,252,204,156},{8,14,15,252,252,228},{8,15,20,252,156,36},{9,0,4,252,156,36},{9,4,5,252,228,204},{9,5,7,252,228,228},{9,7,13,252,252,252},{9,13,15,252,228,228},{9,15,16,252,228,204},{9,16,20,252,156,36},{10,0,4,252,156,36},{10,4,5,252,252,228},{10,5,6,252,156,60},{10,6,7,252,180,84},{10,7,13,252,252,252},{10,13,14,252,180,84},{10,14,15,252,156,60},{10,15,16,252,252,228},{10,16,20,252,156,36},{11,0,4,252,156,36},{11,4,5,252,252,228},{11,5,6,252,228,204},{11,6,7,252,228,228},{11,7,13,252,252,252},{11,13,15,252,228,204},{11,15,16,252,252,228},{11,16,20,252,156,36},{12,1,4,252,156,36},{12,4,5,252,252,228},{12,5,15,252,252,252},{12,15,16,252,252,228},{12,16,19,252,156,36},{13,1,4,252,156,36},{13,4,5,252,180,108},{13,5,6,252,252,252},{13,6,7,252,252,228},{13,7,13,252,180,108},{13,13,14,252,252,228},{13,14,15,252,252,252},{13,15,16,252,180,108},{13,16,19,252,156,36},{14,1,5,252,156,36},{14,5,6,252,252,228},{14,6,7,252,228,204},{14,7,8,252,132,12},{14,8,12,252,132,36},{14,12,13,252,132,12},{14,13,14,252,228,204},{14,14,15,252,252,228},{14,15,18,252,156,36},{15,2,5,252,156,36},{15,5,7,252,156,60},{15,7,13,252,156,36},{15,13,15,252,156,60},{15,15,18,252,156,36},{16,3,5,252,156,36},{16,5,6,252,132,36},{16,6,14,252,156,36},{16,14,15,252,132,36},{16,15,17,252,156,36},{17,4,16,252,156,36},{18,6,14,252,156,36},{19,8,12,252,156,36} },
  [5] = { {0,7,9,12,228,252},{0,9,10,12,228,228},{0,10,13,12,228,252},{1,5,6,12,228,252},{1,6,7,12,252,252},{1,7,8,36,228,228},{1,8,9,12,228,228},{1,9,12,12,228,252},{1,12,14,12,252,252},{1,14,15,12,228,252},{2,3,4,12,228,252},{2,4,6,12,252,252},{2,6,7,36,228,204},{2,7,8,252,180,12},{2,8,9,132,228,156},{2,9,10,12,228,252},{2,10,11,12,228,228},{2,11,13,12,228,252},{2,13,14,12,228,228},{2,14,16,12,252,252},{2,16,17,12,228,252},{3,2,3,12,228,228},{3,3,4,12,252,252},{3,4,5,12,228,228},{3,5,6,12,228,252},{3,6,7,156,204,84},{3,7,8,252,132,12},{3,8,9,252,180,108},{3,9,10,60,228,180},{3,10,11,12,228,252},{3,11,12,12,228,228},{3,12,14,12,228,252},{3,14,15,12,228,228},{3,15,16,12,228,252},{3,16,17,12,252,252},{3,17,18,12,228,228},{4,2,3,12,252,252},{4,3,4,12,228,228},{4,4,5,12,228,252},{4,5,6,36,204,204},{4,6,7,252,132,12},{4,7,8,252,204,108},{4,8,9,252,204,180},{4,9,10,204,204,132},{4,10,11,12,204,204},{4,11,12,12,228,252},{4,12,13,12,228,228},{4,13,17,12,228,252},{4,17,18,12,252,252},{5,1,2,12,228,228},{5,2,5,12,228,252},{5,5,6,180,156,60},{5,6,7,228,156,12},{5,7,8,228,156,84},{5,8,9,228,156,108},{5,9,10,252,180,108},{5,10,11,156,180,108},{5,11,12,12,204,228},{5,12,16,12,228,252},{5,16,17,12,228,228},{5,17,18,12,252,252},{5,18,19,12,228,228},{6,1,2,12,252,252},{6,2,3,12,228,252},{6,3,5,12,228,228},{6,5,6,156,156,60},{6,6,7,228,180,60},{6,7,8,204,156,84},{6,8,9,180,132,60},{6,9,10,204,156,60},{6,10,11,204,180,84},{6,11,12,36,180,156},{6,12,13,12,180,204},{6,13,17,12,228,252},{6,17,18,12,228,228},{6,18,19,12,252,252},{7,0,1,12,228,228},{7,1,2,12,252,252},{7,2,3,60,156,156},{7,3,4,180,84,60},{7,4,5,156,84,60},{7,5,6,132,84,60},{7,6,7,156,60,36},{7,7,8,156,84,60},{7,8,12,156,36,36},{7,12,13,180,36,36},{7,13,14,132,84,84},{7,14,15,12,228,228},{7,15,18,12,228,252},{7,18,19,12,252,252},{7,19,20,12,228,252},{8,0,1,12,228,228},{8,1,2,12,228,252},{8,2,3,12,180,132},{8,3,4,60,108,36},{8,4,6,180,132,108},{8,6,7,180,156,108},{8,7,8,180,132,84},{8,8,9,180,132,132},{8,9,10,132,60,60},{8,10,11,36,108,60},{8,11,12,36,132,60},{8,12,13,60,84,60},{8,13,14,60,60,36},{8,14,15,12,180,156},{8,15,20,12,228,252},{9,0,1,12,228,228},{9,1,2,12,228,252},{9,2,3,12,204,156},{9,3,4,60,132,84},{9,4,5,180,156,180},{9,5,6,156,156,180},{9,6,7,180,180,180},{9,7,8,156,156,156},{9,8,9,132,180,180},{9,9,10,132,108,108},{9,10,11,12,132,84},{9,11,12,12,156,84},{9,12,13,12,60,60},{9,13,14,36,36,36},{9,14,15,12,108,84},{9,15,16,12,204,204},{9,16,20,12,228,252},{10,0,1,12,228,228},{10,1,2,12,228,252},{10,2,3,12,180,132},{10,3,4,84,204,132},{10,4,5,36,228,252},{10,5,6,12,228,228},{10,6,7,60,228,252},{10,7,8,36,228,252},{10,8,9,12,204,204},{10,9,10,60,204,204},{10,10,11,36,156,84},{10,11,12,12,132,60},{10,12,13,36,108,60},{10,13,14,36,60,60},{10,14,15,36,84,60},{10,15,16,12,156,108},{10,16,17,12,204,204},{10,17,18,12,228,228},{10,18,19,12,228,252},{10,19,20,12,228,228},{11,0,1,12,228,228},{11,1,2,12,252,252},{11,2,3,12,180,132},{11,3,4,12,180,108},{11,4,5,84,204,180},{11,5,6,60,204,156},{11,6,7,84,204,180},{11,7,8,60,204,156},{11,8,10,60,180,156},{11,10,11,12,132,84},{11,11,12,12,132,60},{11,12,13,36,156,132},{11,13,15,12,156,84},{11,15,16,12,132,60},{11,16,17,36,156,108},{11,17,18,84,204,228},{11,18,20,12,228,252},{12,0,1,12,228,228},{12,1,2,12,252,252},{12,2,3,84,228,132},{12,3,4,156,204,36},{12,4,5,132,180,60},{12,5,6,84,132,36},{12,6,7,108,156,36},{12,7,8,156,204,60},{12,8,9,156,180,36},{12,9,10,156,180,12},{12,10,12,180,180,36},{12,12,13,180,180,12},{12,13,14,132,132,36},{12,14,15,108,132,36},{12,15,16,180,180,36},{12,16,17,204,180,36},{12,17,18,156,204,84},{12,18,19,12,204,228},{12,19,20,12,228,228},{13,1,2,12,228,252},{13,2,3,180,132,84},{13,3,4,252,204,12},{13,4,5,156,132,60},{13,5,6,180,156,180},{13,6,7,156,132,132},{13,7,8,252,204,36},{13,8,12,252,204,12},{13,12,13,228,156,12},{13,13,14,132,108,108},{13,14,15,132,132,156},{13,15,16,180,132,12},{13,16,17,252,156,12},{13,17,18,180,108,36},{13,18,19,12,180,204},{14,1,2,12,228,228},{14,2,3,108,132,132},{14,3,4,84,132,132},{14,4,5,84,108,108},{14,5,6,252,252,252},{14,6,7,180,156,180},{14,7,8,36,132,108},{14,8,9,84,204,132},{14,9,11,84,180,132},{14,11,12,84,204,132},{14,12,13,36,108,84},{14,13,14,180,156,180},{14,14,15,228,204,204},{14,15,16,60,108,84},{14,16,17,84,156,132},{14,17,18,84,84,132},{14,18,19,12,180,180},{15,2,3,12,252,252},{15,3,4,12,204,228},{15,4,5,12,132,156},{15,5,6,84,108,108},{15,6,7,36,132,132},{15,7,12,12,180,204},{15,12,13,12,180,180},{15,13,14,36,108,108},{15,14,15,60,84,84},{15,15,16,12,156,156},{15,16,18,12,204,204},{16,2,3,12,228,228},{16,3,4,12,252,252},{16,4,5,12,204,204},{16,5,6,12,180,180},{16,6,7,12,180,204},{16,7,12,12,180,180},{16,12,14,12,180,204},{16,14,15,12,180,180},{16,15,16,12,180,204},{16,16,17,12,204,204},{16,17,18,12,180,180},{17,3,4,12,228,252},{17,4,5,12,252,252},{17,5,6,12,204,204},{17,6,14,12,180,180},{17,14,15,12,180,204},{17,15,16,12,204,204},{17,16,17,12,180,204},{18,5,6,12,228,252},{18,6,7,12,204,204},{18,7,8,12,180,204},{18,8,12,12,180,180},{18,12,13,12,180,204},{18,13,14,12,204,204},{18,14,15,12,180,204},{19,7,9,12,180,204},{19,9,11,12,180,180},{19,11,13,12,180,204} },
}
local IKON_N = 20

-- HUD job meniru esx_customui (.stat 220x30px: gradasi hitam kiri->transparan, lingkaran ikon 30px, teks job).
-- Uang TIDAK ditampilkan. Satuan px dihitung terhadap layar 1080 tinggi.
local HUD_KIRI, HUD_BAWAH = 0.80, 1.0 - 1 / 1080   -- left:80%, bottom:1px
local function gambarHud()
  local j = jobAktif()
  local dg = j and TITIK and TITIK[j.id]
  local label = (j and j.nama or "Pengangguran") .. (dg and (" - " .. (dg.grade[state.grade + 1] and dg.grade[state.grade + 1][2] or "")) or "") .. ((state.duty and not (j and j.mafia)) and " - Duty" or "")
  local a = tonumber(N.GET_SCREEN_ASPECT_RATIO())
  if not a or a < 1.0 or a > 4.0 then a = 16 / 9 end
  local uy = 1 / 1080
  local ux = uy / a
  local top = HUD_BAWAH - 30 * uy
  -- gradasi latar (0.65 -> 0 dari kiri ke kanan)
  local n, lebar = 14, 220
  local sw = lebar / n
  for i = 0, n - 1 do
    local alfa = math.floor(255 * 0.65 * (1 - (i + 0.5) / n))
    N.DRAW_RECT(HUD_KIRI + (i * sw + sw / 2) * ux, top + 15 * uy, sw * ux, 30 * uy, 0, 0, 0, alfa)
  end
  -- lingkaran ikon (diameter 30px) berpusat di tepi kiri kapsul
  local cx, cy = HUD_KIRI, top + 15 * uy
  for k = -7, 7 do
    local dy = (k + 0.5) * 2
    local half = math.sqrt(math.max(0, 15 * 15 - dy * dy))
    N.DRAW_RECT(cx, cy + dy * uy, half * 2 * ux, 2 * uy, 0, 0, 0, 166)
  end
  -- ikon 18px di tengah lingkaran
  local ik = IKON_JOB[j and j.id or 0]
  if ik and not (SCOREBOARD and SCOREBOARD.terbuka()) then   -- hemat jatah DRAW_RECT untuk ikon papan skor
    local ch, cw = 18 * uy / IKON_N, 18 * ux / IKON_N
    local l, t = cx - 9 * ux, cy - 9 * uy
    for i = 1, #ik do
      local r = ik[i]
      local w = (r[3] - r[2]) * cw
      N.DRAW_RECT(l + r[2] * cw + w / 2, t + r[1] * ch + ch / 2, w, ch, r[4], r[5], r[6], 255)
    end
  end
  teks(label, HUD_KIRI + 20 * ux, cy - 0.0125, 0.36, 255, 255, 255, true)
  -- nomor kantong (nomor ID di kota, sama dengan kolom ID di scoreboard): lingkaran di kiri ikon job
  if GetGameTimer() >= (JOB.tNomor or 0) then
    JOB.tNomor = GetGameTimer() + (ROLEPLAY.nomor() and 10000 or 2000)
    ROLEPLAY.mintaPapan()                -- relay membalas dengan daftar pemain + nomorku
  end
  local nx = HUD_KIRI - 36 * ux
  for k = -7, 7 do
    local dy = (k + 0.5) * 2
    local half = math.sqrt(math.max(0, 15 * 15 - dy * dy))
    N.DRAW_RECT(nx, cy + dy * uy, half * 2 * ux, 2 * uy, 0, 0, 0, 166)
  end
  teks(tostring(ROLEPLAY.nomor() or "-"), nx, cy - 0.0125, 0.36, 255, 255, 255)
  if meter then teks("Argo " .. rupiah(meter.tarif), 0.5, 0.05, 0.55, 255, 220, 80) end
  if borgol then teks("Kamu diborgol", 0.5, 0.05, 0.55, 255, 90, 90) end
end

CreateThread(function()
  local dulu = false
  local blipCek = 0
  while true do
    if aktif() then
      if not blipLengkap() and GetGameTimer() >= blipCek then   -- blip markas: ada sejak masuk, dipasang ulang kalau hilang
        blipCek = GetGameTimer() + 3000
        pasangBlip()
      end
      if not dulu then
        dulu = true
        local awal = ROLEPLAY.jobAwal()
        state.job = awal and awal.job or 0
        if not JOBS[state.job] then state.job = 0 end
        state.uang = awal and awal.uang or START_UANG
        state.grade = awal and awal.grade or 0
        state.asal, state.asalGrade = awal and awal.asal or 0, awal and awal.asalGrade or 0
        local dg = TITIK and TITIK[state.job]
        if not dg then state.grade = 0 elseif state.grade > #dg.grade - 1 then state.grade = #dg.grade - 1 end
        state.duty = false
        simpan()
        log("job: dimuat job=" .. state.job .. " uang=" .. state.uang)
      end
      if JOB.mafia(state.job) then state.duty = true end   -- mafia tidak memakai duty: selalu aktif
      gambarHud()
      if sekarat() then
        menu = nil
      elseif MODIF and MODIF.terbuka() then
        menu = nil                                       -- menu modif (modif.lua) sedang memakai D-pad
      elseif MDT and MDT.terbuka() then
        menu = nil                                       -- tablet MDT (mdt.lua) sedang memakai tombol
      elseif menu then
        jalankanMenu()
      elseif tawaran then
        N.DISABLE_CONTROL_ACTION(0, 22, true)
        JOB.tahanPukul = GetGameTimer() + 600            -- O dipakai menolak: jangan sampai ikut memukul
        local judul, tombol
        if tawaran.jenis == "rekrut" then
          judul = "Direkrut jadi " .. tawaran.job.nama .. (state.job > 0 and " (ganti job)" or "")
          tombol = "X terima     O tolak"
        elseif tawaran.jenis == "tagihan" then
          judul = "Tagihan " .. rupiah(tawaran.jumlah)
          tombol = "X bayar     O tolak"
        else
          judul = "Pedagang: " .. tawaran.barang.nama .. " " .. rupiah(tawaran.barang.harga)
          tombol = "X beli     O tolak"
        end
        N.DRAW_RECT(0.5, 0.86, 0.4, 0.09, 0, 0, 0, 200)
        teks(judul, 0.5, 0.825, 0.45, 255)
        teks(tombol, 0.5, 0.86, 0.4, 220)
        if tekan(201) then jawabTawaran(true)
        elseif tekan(202) then jawabTawaran(false)
        elseif GetGameTimer() - tawaran.at > TAWARAN_MS then jawabTawaran(false) end
      elseif not sibuk then
        if tahan(205) and tekan(TOMBOL_MENU) and not (SANDERA and SANDERA.jadiSandera()) then
          menuUmum()
        else
          local titik = titikDekat()
          if titik then
            -- aksi sudah di D-pad kanan, jadi tombol naik kendaraan (23) tidak perlu dikunci
            teks("[D-pad Kanan] " .. titik[2], 0.5, 0.9, 0.42, 255)
            if AKSI.tekan() then titik[3]() end
          end
        end
      end

      -- tetap berlaku sesaat setelah tawaran dijawab, selagi tombol O mungkin masih ditekan
      if GetGameTimer() < (JOB.tahanPukul or 0) then
        for _, c in ipairs({ 24, 25, 140, 141, 142, 257, 263, 264 }) do N.DISABLE_CONTROL_ACTION(0, c, true) end
      end

      if borgol then
        N.DISABLE_ALL_CONTROL_ACTIONS(0)
        for _, c in ipairs({ 1, 2, 30, 31 }) do N.ENABLE_CONTROL_ACTION(0, c, true) end   -- boleh jalan dan melihat
        if GetGameTimer() > borgolSampai then lepasBorgol() end
      end
    elseif dulu then
      dulu = false
      menu, tawaran, meter, penumpang = nil, nil, nil, false
      state.duty = false
      lepasBorgol()
      if ada(muatan) then N.DETACH_ENTITY(muatan, true, true) end
      muatan = nil
      kendaraanKerja = nil   -- keluar / putus: kendaraan dinas DITINGGAL di dunia, diambil lagi lewat JOB.klaimDinas
      hapusSemuaObjek()
      pasangBlip()
      hapusBlip(blipPasien); blipPasien = nil
      JOB.hapusBlipMafia()
    end
    Wait(0)
  end
end)

---------------------------------------------------------------- pencatat waktu (gaji, argo, penumpang, seret, paku ban, animasi borgol)
CreateThread(function()
  local gajiTerakhir = GetGameTimer()
  local cekPenumpang = 0
  while true do
    if aktif() then
      local now = GetGameTimer()

      if state.duty and state.job > 0 then
        if now - gajiTerakhir >= GAJI_MS then
          gajiTerakhir = now
          local j = jobAktif()
          if j and j.gaji > 0 then               -- job bebas (gaji 0): penghasilan dari mengantar barang
            JOB.tambahUang(j.gaji)
            lapor("gaji " .. j.nama .. "\n+" .. rupiah(j.gaji))
          end
        end
      else
        gajiTerakhir = now
      end

      if meter then                                       -- argo taxi: tambah sesuai jarak tempuh
        local x, y, z = N.GET_ENTITY_COORDS(me(), true)
        meter.tarif = meter.tarif + jarak(x, y, z, meter.x, meter.y, meter.z) * TARIF_METER
        meter.x, meter.y, meter.z = x, y, z
        if not ya(N.IS_PED_IN_ANY_VEHICLE(me(), false)) then meter = nil end   -- sopir keluar: argo batal
      end

      if now - cekPenumpang >= 500 then                   -- kita naik taxi milik teman?
        cekPenumpang = now
        local ped = me()
        local naik = false
        if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then
          local v = N.GET_VEHICLE_PED_IS_IN(ped, false)
          naik = samaModel(N.GET_ENTITY_MODEL(v), native.joaat("taxi")) and N.GET_PED_IN_VEHICLE_SEAT(v, -1) ~= ped
                 and ROLEPLAY.teman() ~= nil
        end
        if naik and not penumpang then penumpang = true; kabarkan("tx_naik")
        elseif not naik and penumpang then penumpang = false; kabarkan("tx_turun") end
      end

      for i = #buang, 1, -1 do                            -- entitas yang sudah waktunya dihapus
        local b = buang[i]
        if now >= b.at then hapusEntitas(b.e, b.fn); table.remove(buang, i) end
      end

      if #objek > 0 and now - pakuCek >= 200 then         -- paku ban memecahkan ban kendaraan yang melindasnya
        pakuCek = now
        local ped = me()
        if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then
          local v = N.GET_VEHICLE_PED_IS_IN(ped, false)
          local vx, vy, vz = N.GET_ENTITY_COORDS(v, true)
          for _, o in ipairs(objek) do
            if o.kode == "paku" and jarak(vx, vy, vz, o.x, o.y, o.z) < 3.0 then
              for ban = 0, 5 do N.SET_VEHICLE_TYRE_BURST(v, ban, true, 1000.0) end
              pakuCek = now + 4000
              break
            end
          end
        end
      end

      if borgol and not (SERET and SERET.menangkap(me())) and not ya(N.IS_ENTITY_PLAYING_ANIM(me(), "mp_arresting", "idle", 3)) then
        N.REQUEST_ANIM_DICT("mp_arresting")
        if ya(N.HAS_ANIM_DICT_LOADED("mp_arresting")) then
          N.TASK_PLAY_ANIM(me(), "mp_arresting", "idle", 8.0, -8.0, -1, 49, 0.0, false, false, false)
        end
      end
    end
    Wait(250)
  end
end)

---------------------------------------------------------------- L1 + SEGITIGA tidak boleh membuat karakter naik / turun kendaraan
-- SEGITIGA juga tombol naik (23) dan turun (75) bawaan GTA. Dikunci selama L1 ditahan, jadi sudah terkunci sebelum
-- SEGITIGA ditekan, dan tetap terkunci sampai SEGITIGA dilepas (walau L1 dilepas duluan).
CreateThread(function()
  local kunci = false
  while true do
    if ROLEPLAY and ROLEPLAY.aktif and ROLEPLAY.aktif() then
      local l1 = N.IS_DISABLED_CONTROL_PRESSED(0, 205)
      local segitiga = N.IS_DISABLED_CONTROL_PRESSED(0, TOMBOL_MENU)
      l1 = l1 == true or l1 == 1
      segitiga = segitiga == true or segitiga == 1
      kunci = l1 or (kunci and segitiga)
      if kunci then
        N.DISABLE_CONTROL_ACTION(0, 23, true)
        N.DISABLE_CONTROL_ACTION(0, 75, true)
      end
      Wait(0)
    else
      kunci = false
      Wait(500)
    end
  end
end)

---------------------------------------------------------------- kendaraan dinas job whitelist: hanya sesama job whitelist yang boleh menyetir
-- Berlaku untuk kendaraan DINAS (plat >= 900000000) yang modelnya ada di daftar kendaraan job 1-5. Mobil pribadi dengan model
-- yang sama tidak kena. Duduk sebagai penumpang tetap boleh. Duty ON / OFF tidak diperiksa, hanya job-nya.
-- (semua isinya di dalam fungsi: job.lua sudah dekat batas 200 local Lua)
CreateThread(function()
  local SEMUA_WHITELIST = true       -- true = job whitelist mana pun boleh (mis. polisi boleh menyetir ambulans); false = hanya job pemiliknya
  local daftar, lapLagi = nil, 0

  local function susun()             -- model (hash) -> { [id job] = true }
    local t = {}
    local function catat(model, id)
      local h = native.joaat(model) & 0xFFFFFFFF
      t[h] = t[h] or {}; t[h][id] = true
    end
    for id = 1, 5 do
      local j, d = JOBS[id], TITIK and TITIK[id]
      for _, k in ipairs(j.armada or {}) do catat(k[1], id) end
      if j.heli then catat(j.heli.model, id) end
      if d then
        for _, k in ipairs(d.kendSemua or {}) do catat(k[1], id) end
        for _, grup in ipairs({ d.kend or {}, d.heliKend or {} }) do
          for _, l in pairs(grup) do
            for _, k in ipairs(l) do catat(k[1], id) end
          end
        end
      end
    end
    return t
  end

  local function periksa()
    local ped = me()
    if not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then return 200 end
    local v = N.GET_VEHICLE_PED_IS_IN(ped, false)
    if N.GET_PED_IN_VEHICLE_SEAT(v, -1) ~= ped then return 0 end
    local plat = DUNIA and DUNIA.platEntitas and DUNIA.platEntitas(v)
    if not plat or plat < 900000000 then return 100 end
    daftar = daftar or susun()
    local boleh = daftar[(math.tointeger(N.GET_ENTITY_MODEL(v)) or 0) & 0xFFFFFFFF]
    if not boleh or boleh[state.job] or (SEMUA_WHITELIST and state.job >= 1 and state.job <= 5) then return 100 end
    N.TASK_LEAVE_VEHICLE(ped, v, 16)      -- 16 = langsung keluar, tanpa animasi buka pintu
    if GetGameTimer() >= lapLagi then
      lapLagi = GetGameTimer() + 3000
      lapor("kendaraan dinas: khusus job whitelist")
    end
    return 0
  end

  local sudahLapor = false
  while true do
    local jeda = 500
    if aktif() then
      local ok, hasil = pcall(periksa)
      if ok then jeda = hasil
      elseif not sudahLapor then sudahLapor = true; log("job: cek kendaraan dinas gagal: " .. tostring(hasil)) end
    end
    Wait(jeda)
  end
end)
