-- inventory.lua: port indoguys_inven (ESX, NUI) untuk PS4/Velora. Hanya inventory pribadi, tampilan mengikuti NUI aslinya:
-- layar digelapkan, panel kiri berisi grid slot (ikon, jumlah di kanan atas, nama di bar bawah) dengan bar berat biru #466887,
-- kolom tombol di tengah (jumlah / pakai / beri), panel kanan berisi rincian item yang dipilih.
-- Toko, gudang, dan server ESX/MySQL dari resource aslinya tidak ikut (tidak ada di Velora). Bagasi kendaraan ada (mode BAGASI di bawah).
--
-- Isi inventory:
--   * Uang Tunai  : slot selalu ada, jumlahnya = JOB.uang() (job.lua tetap sumber uang; bank, toko mobil, gaji tidak berubah)
--   * Senjata     : semua senjata yang dimiliki ped (dibaca langsung dari game, ikut job.lua / admin yang memberi senjata);
--                   jumlah di slot = peluru, KOTAK = pegang / simpan, R1 = beri ke pemain lain (senjata + sisa pelurunya pindah;
--                   penerima maksimal MAKS_SENJATA senjata, kalau penuh senjata dikembalikan; senjata pinjaman armory polisi tidak bisa diberi)
--   * Makanan     : roti, burger, air, soda (disimpan ke database PC bersama karakter, baris "inv_<kode>=<jumlah>")
--
-- Tombol:
--   Buka     : tahan L1 + tekan D-pad BAWAH  (tidak bentrok: L1+X admin, L1+atas scoreboard, L1+Segitiga menu job,
--              L1+kiri angkat tangan, L1+kanan menunjuk, D-pad kanan polos = sinyal medis)
--   Di dalam : D-pad pilih slot, L2/R2 ubah jumlah (uang berubah per $1.000), KOTAK pakai, R1 beri ke teman, O tutup
--   (lepas L1 setelah terbuka; selama terbuka semua kontrol game dimatikan, sama seperti menu job dan admin)
--
-- Mode TOKO (Warung Umum, dipanggil job.lua lewat INVENTORY.bukaToko): panel KIRI = inventory pribadi, panel KANAN = barang
-- warung (slot dengan harga). D-pad pilih (kiri di kolom paling kiri warung pindah ke inventory, kanan di kolom paling kanan
-- inventory pindah ke warung), L2/R2 jumlah, KOTAK beli (panel warung) atau pakai (panel inventory), O tutup.
--
-- Mode BAGASI (dipanggil lucky_menu.lua, tombol Bagasi, lewat INVENTORY.bukaBagasi): panel KIRI = inventory pemain, panel KANAN = isi bagasi
-- kendaraan. SEMUA kendaraan punya bagasi (milik sendiri, milik pemain lain, kendaraan umum) dan isinya dipakai bersama semua pemain:
-- datanya dipegang relay.py (bagasi.json), bukan PS4. Pemain lain yang membuka bagasi yang sama melihat perubahan langsung.
-- D-pad pilih (kanan di kolom paling kanan inventory pindah ke bagasi, kiri di kolom paling kiri bagasi kembali ke inventory),
-- L2/R2 jumlah, KOTAK pindahkan (simpan / ambil), O tutup. Hanya makanan dan bahan kerja yang bisa masuk (uang dan senjata tidak).
--
-- Cara dapat item: beli di Warung atau dari Pedagang (job.lua) masuk ke sini, bukan langsung dimakan. Skrip lain:
--   INVENTORY.tambah("roti", 2)  -> true kalau muat    INVENTORY.kurang("roti", 1)  INVENTORY.jumlah("roti")
--   INVENTORY.muat("roti", 2)    INVENTORY.berat()     INVENTORY.terbuka()

local N = Native

---------------------------------------------------------------- pengaturan
local TOMBOL_MOD   = 205     -- L1 (ditahan)
local TOMBOL_BUKA  = 173     -- D-pad bawah
local TOMBOL_PAKAI = 203     -- Kotak
local TOMBOL_BERI  = 206     -- R1
local TOMBOL_BUANG = 204     -- Segitiga
local TOMBOL_TUTUP = 202     -- O
local TOMBOL_KURANG, TOMBOL_TAMBAH = 207, 208   -- L2 / R2
local BERAT_MAKS   = 15.0    -- kg (Config.MaxWeight di resource aslinya). Uang dan senjata tidak ikut berat.
local JARAK_BERI   = 3.0     -- meter ke teman
local BAGASI_BERAT_MAKS = 50.0   -- kg isi satu bagasi (tampilan; batas sebenarnya di relay.py: BAGASI_BERAT_MAKS)
local BAGASI_POLL_MS    = 2000   -- segarkan isi bagasi tiap 2 detik selama terbuka
local BAGASI_ULANG_MS   = 1500   -- kirim ulang perintah bagasi kalau belum dibalas
local BAGASI_COBA_MAKS  = 5      -- setelah sekian kali tanpa balasan, kirim ulang diperlambat
local BAGASI_ULANG_LAMBAT_MS = 5000
local UANG_LANGKAH = 1000    -- L2/R2 pada slot uang
local UANG_MAKS_KIRIM = 100000000
local LAMA_MAKAN   = 2500    -- ms animasi makan/minum
local DICT_MAKAN, ANIM_MAKAN = "mp_player_inteat@burger", "mp_player_int_eat_burger"
local DICT_MINUM, ANIM_MINUM = "mp_player_intdrink", "loop_bottle"

-- kode harus sama dengan daftar barang Pedagang di job.lua. lapar/haus = tambahan bar saat dipakai.
local DAFTAR = {
  { kode = "roti",   nama = "Roti",        berat = 0.5, lapar = 35, haus = 0,  minum = false, ket = "Mengenyangkan" },
  { kode = "burger", nama = "Burger",      berat = 0.8, lapar = 60, haus = 0,  minum = false, ket = "Sangat mengenyangkan" },
  { kode = "air",    nama = "Air mineral", berat = 0.5, lapar = 0,  haus = 40, minum = true,  ket = "Menghilangkan haus" },
  { kode = "soda",   nama = "Soda",        berat = 0.5, lapar = 5,  haus = 30, minum = true,  ket = "Segar, sedikit mengenyangkan" },
}

-- Ikan hasil memancing (fishing.lua). Lele sudah ada di item_tambahan.lua. Berat juga ada di BERAT_ITEM relay.py.
for _, b in ipairs({
  { "mujair", "Mujair", 0.3 },
  { "nila", "Nila", 0.4 },
  { "kembung", "Kembung", 0.2 },
  { "bandeng", "Bandeng", 0.4 },
  { "ikanmas", "Ikan Mas", 0.5 },
  { "patin", "Patin", 0.8 },
  { "tongkol", "Tongkol", 0.7 },
  { "pompano", "Bawal Bintang", 0.5 },
  { "gurame", "Gurame", 0.8 },
  { "tenggiri", "Tenggiri", 1.0 },
  { "kakapmerah", "Kakap Merah", 1.0 },
  { "kerapu", "Kerapu", 1.2 },
}) do
  DAFTAR[#DAFTAR + 1] = { kode = b[1], nama = b[2], berat = b[3], lapar = 0, haus = 0, minum = false, bahan = true,
                          ket = "Jual di Fish Market" }
end

-- Bahan kerja dari pekerjaan.lua (port esx_jobs): disimpan di inventory seperti makanan, tapi tidak bisa dimakan / dipakai.
-- Kode harus huruf kecil / angka saja (dipakai sebagai baris "inv_<kode>" di database PC).
for _, b in ipairs({
  { "kayu", "Kayu", 0.3 }, { "kayupotong", "Kayu Potong", 0.3 }, { "papan", "Paket Papan", 0.05 },
  { "ikan", "Ikan", 0.05 },
  { "batu", "Batu", 0.15 }, { "batucuci", "Batu Cuci", 0.15 }, { "tembaga", "Tembaga", 0.05 }, { "besi", "Besi", 0.05 },
  { "emas", "Emas", 0.05 }, { "berlian", "Berlian", 0.02 },
  { "minyak", "Minyak Mentah", 0.25 }, { "minyaksuling", "Minyak Suling", 0.25 }, { "bensin", "Bensin", 0.25 },
  { "wol", "Wol", 0.1 }, { "kain", "Kain", 0.05 }, { "pakaian", "Pakaian", 0.1 },
  { "ayamhidup", "Ayam Hidup", 0.3 }, { "ayampotong", "Ayam Potong", 0.3 }, { "ayamkemas", "Ayam Kemasan", 0.05 },
}) do
  DAFTAR[#DAFTAR + 1] = { kode = b[1], nama = b[2], berat = b[3], lapar = 0, haus = 0, minum = false, bahan = true,
                          ket = "Bahan kerja (tidak bisa dipakai)" }
end

-- Item tambahan (makanan, minuman, bahan, barang): scripts/embed/item_tambahan.lua, dibuat tools/tambah_item.py dari tools/katalog_item.py.
-- { kode, nama, berat kg, lapar, haus, jenis }  jenis m = makanan, n = minuman, b = barang (tidak bisa dipakai, seperti bahan kerja).
-- Berat tiap kode juga harus ada di BERAT_ITEM relay.py (tools/tambah_item.py mengisinya sekaligus).
for _, b in ipairs(ITEM_TAMBAHAN or {}) do
  local kode, nama, berat, lapar, haus, jenis = b[1], b[2], b[3], b[4], b[5], b[6]
  local ada = false
  for _, d in ipairs(DAFTAR) do if d.kode == kode then ada = true break end end
  if not ada then
    if jenis == "b" then
      DAFTAR[#DAFTAR + 1] = { kode = kode, nama = nama, berat = berat, lapar = 0, haus = 0, minum = false, bahan = true,
                              ket = "Barang (tidak bisa dipakai)" }
    else
      DAFTAR[#DAFTAR + 1] = { kode = kode, nama = nama, berat = berat, lapar = lapar, haus = haus, minum = (jenis == "n"),
                              ket = (jenis == "n") and "Minuman" or "Makanan" }
    end
  end
end

-- Kembang api (kembang_api.lua): KOTAK = nyalakan. Berat juga ada di BERAT_ITEM relay.py.
for _, b in ipairs({ { "kembangapi1", "Kembang Api Kecil", 0.3 }, { "kembangapi2", "Kembang Api Sedang", 1.0 },
                     { "kembangapi3", "Kembang Api Besar", 2.0 } }) do
  DAFTAR[#DAFTAR + 1] = { kode = b[1], nama = b[2], berat = b[3], lapar = 0, haus = 0, minum = false, kembangapi = true,
                          ket = "Kembang api (KOTAK nyalakan)" }
  if IKON_ITEM then IKON_ITEM[b[1]] = IKON_ITEM[b[1]] or IKON_ITEM.WEAPON_FIREWORK end
end

-- Drigen Bensin: dibeli di SPBU (bensin.lua), KOTAK = tuang ke kendaraan terdekat. Berat juga ada di BERAT_ITEM relay.py.
DAFTAR[#DAFTAR + 1] = { kode = "drigen", nama = "Drigen Bensin", berat = 3.0, lapar = 0, haus = 0, minum = false, drigen = true,
                        ket = "Isi bensin kendaraan (KOTAK)" }
if IKON_SPRITE and IKON_SPRITE.EKSTRA then IKON_SPRITE.EKSTRA.item.drigen = true end

-- Ponsel: bukan bahan kerja. KOTAK di inventory membuka ponsel (phone.lua); D-pad atas juga membuka ponsel.
for _, d in ipairs(DAFTAR) do
  if d.kode == "pancing" then d.bahan, d.pancing, d.ket = false, true, "Pancing (KOTAK buka / simpan)" end
  if d.kode == "umpan" then d.bahan, d.umpanPancing, d.ket = false, true, "Umpan (buka pancingan, lalu KOTAK)" end
  if d.kode == "lele" then d.ket = "Jual di Fish Market" end
  if d.kode == "dietrich" then d.nama, d.ket = "Lockpick", "Alat bobol untuk merampok" end
  if d.kode == "radio" then d.bahan, d.radio, d.ket = false, true, "Radio (KOTAK buka)" end
  if d.kode == "ponsel" then d.bahan, d.ponsel, d.ket = false, true, "Ponsel (KOTAK buka, atau D-pad atas)" end
end

-- Item peluru: dipakai (KOTAK) sambil memegang senjata yang cocok. isi = peluru per 1 item, maks = batas total di senjata.
do
  local JENIS = {
    pistol   = { isi = 12, maks = 72,  senjata = "pistol combatpistol appistol pistol50 heavypistol snspistol vintagepistol" },
    revolver = { isi = 6,  maks = 36,  senjata = "revolver" },
    smg      = { isi = 30, maks = 150, senjata = "machinepistol microsmg minismg smg" },
    rifle    = { isi = 30, maks = 150, senjata = "assaultrifle carbinerifle specialcarbine compactrifle" },
    shotgun  = { isi = 8,  maks = 40,  senjata = "pumpshotgun" },
    sniper   = { isi = 5,  maks = 20,  senjata = "heavysniper" },
    buru     = { isi = 5,  maks = 30,  senjata = "musket" },
  }
  local cocok = {}                            -- nama pendek senjata -> { isi, maks }
  for _, j in pairs(JENIS) do
    for nama in j.senjata:gmatch("%S+") do cocok[nama] = j end
  end
  for _, d in ipairs(DAFTAR) do
    if d.kode == "peluru" then                -- satu item untuk semua senjata; jumlah isi mengikuti jenis senjata
      d.nama = "Peluru (Clip)"
      d.bahan, d.amunisi, d.ket = false, cocok, "Peluru (pegang senjata, lalu KOTAK)"
    elseif d.kode == "kitperbaikan" then
      d.bahan, d.kit, d.ket = false, true, "Perbaiki kendaraan (berdiri di dekatnya, KOTAK)"
    elseif d.kode == "rompi" then
      d.nama = "Bulletproof"
      d.bahan, d.rompi, d.ket = false, true, "Rompi anti peluru (KOTAK pakai, +setengah armor)"
    end
  end
end

-- senjata yang dikenali (sama dengan daftar di senjata.lua). { kode game, nama tampil }
local SENJATA = {
  { "WEAPON_PISTOL", "Pistol" }, { "WEAPON_COMBATPISTOL", "Combat Pistol" }, { "WEAPON_APPISTOL", "AP Pistol" },
  { "WEAPON_PISTOL50", "Pistol .50" }, { "WEAPON_HEAVYPISTOL", "Heavy Pistol" }, { "WEAPON_SNSPISTOL", "SNS Pistol" },
  { "WEAPON_VINTAGEPISTOL", "Vintage Pistol" }, { "WEAPON_REVOLVER", "Revolver" }, { "WEAPON_STUNGUN", "Taser" },
  { "WEAPON_FLAREGUN", "Flare Gun" }, { "WEAPON_MACHINEPISTOL", "Machine Pistol" }, { "WEAPON_MICROSMG", "Micro SMG" },
  { "WEAPON_MINISMG", "Mini SMG" }, { "WEAPON_SMG", "SMG" }, { "WEAPON_ASSAULTRIFLE", "Assault Rifle" },
  { "WEAPON_CARBINERIFLE", "Carbine Rifle" }, { "WEAPON_SPECIALCARBINE", "Special Carbine" },
  { "WEAPON_PUMPSHOTGUN", "Pump Shotgun" }, { "WEAPON_HEAVYSNIPER", "Heavy Sniper" },
  { "WEAPON_KNIFE", "Pisau" }, { "WEAPON_DAGGER", "Belati" }, { "WEAPON_SWITCHBLADE", "Pisau Lipat" },
  { "WEAPON_CROWBAR", "Linggis" }, { "WEAPON_WRENCH", "Kunci Inggris" }, { "WEAPON_GOLFCLUB", "Stik Golf" },
  { "WEAPON_NIGHTSTICK", "Pentungan" }, { "WEAPON_MOLOTOV", "Molotov" }, { "WEAPON_FLASHLIGHT", "Senter" },
  { "WEAPON_FLARE", "Flare" }, { "WEAPON_HAMMER", "Palu" }, { "WEAPON_HATCHET", "Kapak" },
  { "WEAPON_BATTLEAXE", "Kapak Perang" }, { "WEAPON_BAT", "Pemukul" }, { "WEAPON_FIREWORK", "Kembang Api" },
  { "WEAPON_POOLCUE", "Stik Biliar" }, { "WEAPON_MACHETE", "Golok" },
  { "WEAPON_COMPACTRIFLE", "Compact Rifle" }, { "WEAPON_MUSKET", "Musket" }, { "WEAPON_STONE_HATCHET", "Kapak Batu" },
}

-- ikon item: FOTO asli dari indoguys_inven/html/img/items (disalin ke assets/items), diperkecil lalu dipecah jadi kotak
-- warna oleh tools/embed_items.py -> scripts/embed/ikon_item.lua (IKON_ITEM, dimuat sebelum file ini lewat embed.txt).
-- Lima tingkat detail per item: k < t < s < m < b (makin besar makin banyak kotak). PS4 hanya menggambar ~400 DRAW_RECT per frame,
-- jadi gambar() memilih tingkat yang muat (lihat rectbudget.lua). Item tanpa foto tampil sebagai kotak warna + singkatan nama.
local ALFABET = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+/"
local IDX64 = {}
for i = 1, #ALFABET do IDX64[ALFABET:sub(i, i)] = i - 1 end
local cacheIkon = {}                 -- "kode|tingkat" -> { lebar, tinggi, {x,y,w,h,r,g,b}, ... } atau false

local function muatIkon(kode, tingkat)
  local d, tg = RECTB.data(IKON_ITEM and IKON_ITEM[kode], tingkat)
  if not d then return nil end
  local key = kode .. "|" .. tg
  local c = cacheIkon[key]
  if c ~= nil then return c or nil end
  local pal = {}
  for i = 1, #d[3], 6 do
    pal[#pal + 1] = { tonumber(d[3]:sub(i, i + 1), 16), tonumber(d[3]:sub(i + 2, i + 3), 16), tonumber(d[3]:sub(i + 4, i + 5), 16) }
  end
  c = { d[1], d[2] }
  local s = d[4]
  for i = 1, #s, 5 do
    local w = pal[IDX64[s:sub(i + 4, i + 4)] + 1]
    if w then
      c[#c + 1] = { IDX64[s:sub(i, i)], IDX64[s:sub(i + 1, i + 1)], IDX64[s:sub(i + 2, i + 2)], IDX64[s:sub(i + 3, i + 3)], w[1], w[2], w[3] }
    end
  end
  cacheIkon[key] = c
  return c
end

---------------------------------------------------------------- data
-- nama pendek (mis. "pistol") -> { kode game, nama tampil }; dipakai senjata yang disimpan di bagasi
local WP = {}
for _, d in ipairs(SENJATA) do WP[(d[1]:lower():gsub("^weapon_", ""))] = d end
local BERAT_SENJATA_BAGASI = 2.0   -- kg per senjata di bagasi (sama dengan relay.py)

local ITEM = {}
for _, it in ipairs(DAFTAR) do ITEM[it.kode] = it end

-- Obat dari esx_ambulancejob (esx_ambulancejob:useItem): bisa dipakai dari inventory.
--   perban  (bandage) : progress 10 detik "Menggunakan Perban", lalu darah +1/8 dari darah maksimal (heal 'small')
--   medikit (medikit) : progress 10 detik "Menggunakan P3K",    lalu darah penuh (heal 'big')
-- Animasi clipboard + prop prop_ld_health_pack di tangan, sama dengan versi FiveM. Item berkurang saat dipakai.
local OBAT = {
  perban  = { label = "Menggunakan Perban", besar = false, ket = "Obat luka kecil (+1/8 darah)" },
  medikit = { label = "Menggunakan P3K",    besar = true,  ket = "Obat luka besar (darah penuh)" },
}
for kode, o in pairs(OBAT) do
  local it = ITEM[kode]
  if it then it.bahan, it.obat, it.ket = false, o, o.ket end
end

-- Narkoba: bisa dipakai, menambah kadar mabuk (status.lua). Angka = tambahan bar mabuk (0..100) per 1 item.
do
  for kode, kadar in pairs({
    weed = 30, marijuana = 30, rumput = 30, daunkoka = 25, coke = 40, opium = 40, meth = 45, methbiru = 50,
    sabu = 45, lsd = 50, mdma = 45, metamdma = 50, jamurajaib = 40, ketamin = 50,
    ganjakantong = 60, rumputpak = 60, gorillapak = 60, kokainkantong = 70, kokainbata = 100, opiumkantong = 70,
    methkantong = 75, sabupak = 75, lsdkantong = 80, jamurkantong = 70,
  }) do
    local it = ITEM[kode]
    if it then it.bahan, it.mabuk, it.ket = false, kadar, "Narkoba (KOTAK pakai, bikin mabuk)" end
  end
  local susu = ITEM.susu
  if susu then susu.penawar, susu.ket = true, "Minuman, menetralkan mabuk" end
end

do   -- Tiket Oplas (oplas.lua)
  local it = ITEM.tiketoplas
  if it then it.bahan, it.oplas, it.ket = false, true, "Pakai di meja operasi plastik Pillbox" end
end

local HASH_SENJATA = {}
for i, d in ipairs(SENJATA) do HASH_SENJATA[i] = native.joaat(d[1]) end
local HASH_TANPA = native.joaat("WEAPON_UNARMED")

INVENTORY = {}
local stok = {}                 -- kode -> jumlah (makanan)
local terbuka, sel, jumlahBeri, bukaAt = false, 1, 1, 0
local barisAwal = 0             -- baris pertama yang terlihat di grid
local sibuk = false             -- sedang makan/minum
local cache, cacheAt = {}, -10000
local toko = nil                -- mode toko: { judul, barang, beli, fokus = "kanan" | "kiri", sel, jml }
local bgs = nil                 -- mode bagasi: { key, platTeks, fokus = "kiri" | "kanan", sel, jml, baris, daftar, isi = nil | {kode=jumlah}, mulai, pollAt }
local bgsTunda = {}             -- perintah bagasi yang menunggu balasan relay: seq -> { op, key, kode, n, kirimAt, coba, pesan }
local bgsSeq = 0
local gld = nil                 -- mode geledah: { id, label, seq, sel, baris, daftar = nil | {...}, bagian, kirimAt, coba }
local gldSeq = 0
local TOKO_MAKS = 20            -- paling banyak dibeli sekali tekan

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function tahan(c) return ya(N.IS_DISABLED_CONTROL_PRESSED(0, c)) end
local function notif(s) native.notify(s) end

local function samaHash(a, b)
  local ia, ib = math.tointeger(a), math.tointeger(b)
  return ia ~= nil and ib ~= nil and (ia & 0xFFFFFFFF) == (ib & 0xFFFFFFFF)
end

local function rupiah(n)
  local s = tostring(math.floor(n or 0)):reverse():gsub("(%d%d%d)", "%1."):reverse()
  return "$" .. (s:gsub("^%.", ""))
end

local function uangSaya() return (JOB and JOB.uang and JOB.uang()) or 0 end

-- memakai tas (komponen pakaian 5, "bags_1" > 0) menambah batas berat. Ubah angka TAS_BONUS untuk mengatur.
function INVENTORY.beratMaks()
  local TAS_BONUS = 15.0   -- kg
  local tas = tonumber(N.GET_PED_DRAWABLE_VARIATION(N.PLAYER_PED_ID(), 5)) or 0
  return tas > 0 and BERAT_MAKS + TAS_BONUS or BERAT_MAKS
end

-- warung: perbarui daftar barang (stok bersyarat) dan jaga pilihan tetap di dalam daftar
function INVENTORY.segarToko()
  if not (toko and toko.barang.segar) then return end
  toko.barang.segar()
  toko.sel = math.max(1, math.min(toko.sel, #toko.barang))
end

function INVENTORY.jumlah(kode) return stok[kode] or 0 end
function INVENTORY.terbuka() return terbuka end
function INVENTORY.tokoTerbuka() return terbuka and toko ~= nil end
function INVENTORY.berat()
  local b = 0.0
  for kode, n in pairs(stok) do if ITEM[kode] then b = b + ITEM[kode].berat * n end end
  return b
end
function INVENTORY.muat(kode, n)
  local it = ITEM[kode]
  n = math.floor(tonumber(n) or 0)
  if not it or n < 1 then return false end
  return INVENTORY.berat() + it.berat * n <= INVENTORY.beratMaks() + 0.0001
end

local function simpan()
  if ROLEPLAY and ROLEPLAY.simpanInv then ROLEPLAY.simpanInv(stok) end
end

function INVENTORY.tambah(kode, n)
  n = math.floor(tonumber(n) or 0)
  if not INVENTORY.muat(kode, n) then return false end
  stok[kode] = (stok[kode] or 0) + n
  simpan()
  cacheAt = -10000
  return true
end
function INVENTORY.kurang(kode, n)
  n = math.floor(tonumber(n) or 0)
  if n < 1 or (stok[kode] or 0) < n then return false end
  stok[kode] = stok[kode] - n
  if stok[kode] <= 0 then stok[kode] = nil end
  simpan()
  cacheAt = -10000
  return true
end

-- semua isi inventory, urut: uang, senjata, makanan. Tiap item: kode, nama, jenis, jml, berat, ket (+ rincian per jenis)
local function isi()
  local out = {}
  out[1] = { kode = "uang", nama = "Uang Tunai", jenis = "uang", jml = uangSaya(), berat = 0.0, ket = "Uang tunai di tanganmu" }
  if aktif() then
    local ped = N.PLAYER_PED_ID()
    local pegang = N.GET_SELECTED_PED_WEAPON(ped)
    for i, d in ipairs(SENJATA) do
      local h = HASH_SENJATA[i]
      if ya(N.HAS_PED_GOT_WEAPON(ped, h, false)) then
        out[#out + 1] = { kode = d[1], nama = d[2], jenis = "senjata", hash = h, berat = 0.0, ket = "Senjata",
                          jml = math.max(0, math.floor(tonumber(N.GET_AMMO_IN_PED_WEAPON(ped, h)) or 0)),
                          dipegang = samaHash(pegang, h) }
      end
    end
  end
  for _, it in ipairs(DAFTAR) do
    if (stok[it.kode] or 0) > 0 then
      out[#out + 1] = { kode = it.kode, nama = it.nama, jenis = "makanan", jml = stok[it.kode], berat = it.berat,
                        ket = it.ket, lapar = it.lapar, haus = it.haus, ref = it }
    end
  end
  return out
end

local function daftarItem()
  local t = GetGameTimer()
  if t - cacheAt > 250 then cache = isi(); cacheAt = t end
  cache[1].jml = uangSaya()            -- uang selalu langsung
  return cache
end

local function maksJumlah(it) return (it.jenis == "senjata") and 1 or math.max(1, it.jml) end
local function minJumlah(it) return it.jenis == "uang" and math.max(1, math.min(UANG_LANGKAH, it.jml)) or 1 end
local function langkahJumlah(it) return it.jenis == "uang" and UANG_LANGKAH or 1 end

---------------------------------------------------------------- bagasi: data (isi dipegang relay.py)
local function listBagasi(isi)
  local out = {}
  for _, it in ipairs(DAFTAR) do
    local n = isi and isi[it.kode]
    if n and n > 0 then
      out[#out + 1] = { kode = it.kode, nama = it.nama, jenis = "makanan", jml = n, berat = it.berat, ket = it.ket,
                        lapar = it.lapar, haus = it.haus, ref = it }
    end
  end
  for _, w in ipairs(isi and isi.senjata or {}) do       -- senjata tampil paling depan, satu slot per senjata
    table.insert(out, 1, { kode = WP[w.nama][1], nama = WP[w.nama][2], jenis = "senjata", pendek = w.nama,
                           peluru = w.peluru, jml = w.peluru, berat = BERAT_SENJATA_BAGASI, ket = "Senjata" })
  end
  return out
end

local function beratBagasi(isi)
  local b = 0.0
  for kode, n in pairs(isi or {}) do if ITEM[kode] then b = b + ITEM[kode].berat * n end end
  if isi and isi.senjata then b = b + #isi.senjata * BERAT_SENJATA_BAGASI end
  return b
end

local function parseIsiBagasi(s)
  local t = { senjata = {} }
  if s and s ~= "-" then
    for k, n in s:gmatch("([a-z0-9_]+)%.(%d+)") do
      local nama = k:match("^wp_(.+)$")
      if not nama then t[k] = tonumber(n)
      elseif WP[nama] then t.senjata[#t.senjata + 1] = { nama = nama, peluru = tonumber(n) } end
    end
  end
  return t
end

local function kirimBagasi(pesan) if ROLEPLAY and ROLEPLAY.kirimBagasi then ROLEPLAY.kirimBagasi(pesan) end end

local function seqBagasi()
  if bgsSeq == 0 then bgsSeq = (GetGameTimer() % 100000000) + 1 end      -- awal acak: seq unik antar sesi (relay mengingat 60 detik)
  bgsSeq = bgsSeq % 999999999 + 1
  return bgsSeq
end

-- kembalikan barang ke tas tanpa cek berat (barang tadi memang dari tas)
local function tambahPaksa(kode, n)
  stok[kode] = (stok[kode] or 0) + n
  simpan()
  cacheAt = -10000
end

local function namaBarang(kode)
  local wp = kode:match("^wp_(.+)$")
  if wp then return WP[wp] and WP[wp][2] or wp end
  return ITEM[kode] and ITEM[kode].nama or kode
end

-- batal simpan: barang / senjata kembali ke pemain (untuk senjata, n = jumlah peluru)
local function kembalikanKeTas(kode, n)
  local wp = kode:match("^wp_(.+)$")
  if wp then INVENTORY.pasangSenjata(wp, n) else tambahPaksa(kode, n) end
end

-- s = simpan ke bagasi, t = ambil dari bagasi. Dikirim ulang (seq sama) sampai dibalas relay; lihat prosesBagasi.
local function kirimOp(op, key, kode, n)
  local seq = seqBagasi()
  local pesan = string.format("%s %s %s %d %d", op, key, kode, n, seq)
  bgsTunda[seq] = { op = op, key = key, kode = kode, n = n, kirimAt = GetGameTimer(), coba = 1, pesan = pesan }
  kirimBagasi(pesan)
end

-- dipanggil terus (juga saat inventory sudah ditutup): kirim ulang perintah yang belum dibalas
local function prosesBagasi()
  local now = GetGameTimer()
  for seq, p in pairs(bgsTunda) do
    -- JANGAN pernah mengembalikan barang karena tidak ada balasan: relay bisa saja sudah memprosesnya (balasannya
    -- yang hilang / telat), sehingga barang jadi ganda. Kirim ulang terus (seq sama) sampai relay menjawab.
    local jeda = p.coba >= BAGASI_COBA_MAKS and BAGASI_ULANG_LAMBAT_MS or BAGASI_ULANG_MS
    if now - p.kirimAt >= jeda then
      p.coba, p.kirimAt = p.coba + 1, now
      if p.coba == BAGASI_COBA_MAKS then notif("server bagasi lambat\nmasih menunggu: " .. namaBarang(p.kode)) end
      kirimBagasi(p.pesan)
    end
  end
end

INVENTORY.kembalikan = kembalikanKeTas    -- dipakai jatuhan.lua
INVENTORY.namaBarang = namaBarang

-- dipanggil roleplay.lua untuk paket "MABAR1b": "<seq> <ok|penuh|kosong|tolak> <jumlah> <kunci> <isi>"
function INVENTORY.bagasiPaket(d)
  local seq, hasil, n, key, isi = tostring(d):match("^(%d+) (%a+) (%d+) (%d+%-[A-Z0-9]+) (%S+)$")
  if not seq then return end
  seq, n = tonumber(seq), tonumber(n)
  if bgs and bgs.key == key then bgs.isi = parseIsiBagasi(isi) end     -- setiap paket membawa isi terbaru
  local p = bgsTunda[seq]
  if not p then return end
  bgsTunda[seq] = nil
  local nama = namaBarang(p.kode)
  local wp = p.kode:match("^wp_(.+)$")
  if p.op == "s" then
    if hasil == "ok" then
      notif("disimpan ke bagasi: " .. nama .. (wp and "" or (" x" .. p.n)))
    else
      kembalikanKeTas(p.kode, p.n)
      notif((hasil == "penuh" and "bagasi penuh" or "bagasi menolak") .. "\n" .. nama .. " dikembalikan")
    end
  elseif wp then                                   -- ambil senjata: n = peluru (boleh 0)
    if hasil ~= "ok" then
      notif(nama .. " sudah tidak ada di bagasi")
    elseif not sekarat() and INVENTORY.bolehTerimaSenjata(wp) then
      INVENTORY.pasangSenjata(wp, n)
      notif("diambil dari bagasi: " .. nama)
    else
      kirimOp("s", p.key, p.kode, n)
      notif(nama .. " tidak bisa dibawa\ndikembalikan ke bagasi")
    end
  else
    if hasil == "ok" and n > 0 then
      if INVENTORY.tambah(p.kode, n) then
        notif("diambil dari bagasi: " .. nama .. " x" .. n)
      else
        kirimOp("s", p.key, p.kode, n)            -- inventory berubah dan tidak muat lagi: kembalikan ke bagasi
        notif("inventory penuh\n" .. nama .. " dikembalikan ke bagasi")
      end
    else
      notif(nama .. " sudah tidak ada di bagasi")
    end
  end
end

---------------------------------------------------------------- gambar (gaya NUI: layar gelap, slot transparan, aksen biru #466887)
local ASPECT = 16 / 9
local KOL, BARIS_TAMPIL = 5, 3
local SH, GAP_Y = 0.135, 0.004                       -- tinggi slot (13.5vh) dan jarak antar baris
local LABEL_Y, BAR_Y, GRID_Y = 0.160, 0.212, 0.268   -- judul panel, bar berat, awal grid

local function rect(l, t, w, h, r, g, b, a) N.DRAW_RECT(l + w / 2, t + h / 2, w, h, r, g, b, a) end

-- mode: nil = rata kiri di x, "t" = tengah di x, "k" = rata kanan, x = batas kanan
local function teks(str, x, y, skala, r, g, b, mode)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(r or 255, g or r or 255, b or r or 255, 255)
  if mode == "k" then
    N.SET_TEXT_RIGHT_JUSTIFY(true)
    N.SET_TEXT_WRAP(0.0, x)
    N.SET_TEXT_CENTRE(false)
  else
    N.SET_TEXT_CENTRE(mode == "t")
  end
  N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(mode == "k" and 0.0 or x, y)
end

local function bingkai(l, t, w, h, r, g, b, a)
  local ty = 0.0016
  local tx = ty / ASPECT
  rect(l, t, w, ty, r, g, b, a)
  rect(l, t + h - ty, w, ty, r, g, b, a)
  rect(l, t + ty, tx, h - 2 * ty, r, g, b, a)
  rect(l + w - tx, t + ty, tx, h - 2 * ty, r, g, b, a)
end

local function potong(s, maks)
  s = tostring(s or "")
  if #s > maks then return s:sub(1, maks - 1) .. "." end
  return s
end

-- ikon di dalam kotak (lebar kotak = pecahan layar horizontal, tinggi kotak = pecahan vertikal)
-- item tanpa foto (bahan kerja, beberapa senjata): kotak warna + singkatan nama, supaya tetap terlihat di slot
local function ikonPengganti(kode, l, t, kw, kh)
  local nama = (ITEM[kode] and ITEM[kode].nama) or tostring(kode):gsub("^WEAPON_", ""):gsub("_", " ")
  local huruf = nama:gsub("[^%w]", ""):sub(1, 2):upper()
  local h = 0
  for i = 1, #kode do h = (h * 31 + kode:byte(i)) % 360 end
  -- warna dari hash kode (HSV sederhana, terang sedang) -> tiap item punya warna tetap yang berbeda
  local f = h / 60
  local x = 1 - math.abs(f % 2 - 1)
  local r, g, b = 0, 0, 0
  if f < 1 then r, g, b = 1, x, 0 elseif f < 2 then r, g, b = x, 1, 0 elseif f < 3 then r, g, b = 0, 1, x
  elseif f < 4 then r, g, b = 0, x, 1 elseif f < 5 then r, g, b = x, 0, 1 else r, g, b = 1, 0, x end
  local function c(v) return math.floor(70 + v * 110) end
  local sisi = math.min(kh, kw * ASPECT) * 0.78
  local w = sisi / ASPECT
  local l0, t0 = l + (kw - w) / 2, t + (kh - sisi) / 2
  rect(l0, t0, w, sisi, c(r), c(g), c(b), 255)
  local skala = math.max(0.4, math.min(1.2, sisi * 7))     -- huruf ikut ukuran kotak (slot kecil / panel rincian)
  teks(huruf, l0 + w / 2, t0 + sisi / 2 - skala * 0.02, skala, 255, nil, nil, "t")
end

local tierGrid, tierPilih, tierRincian = "t", "t", "b"      -- diisi gambar() tiap frame sesuai sisa jatah kotak

local function ikon(kode, l, t, kw, kh, tingkat)
  if IKON_SPRITE and IKON_SPRITE.gambar("item", kode, l + kw / 2, t + kh / 2, kw, kh, ASPECT) then return end   -- texture dari DLC (ikon_sprite.lua)
  local ik = muatIkon(kode, tingkat)
  if not ik then ikonPengganti(kode, l, t, kw, kh) return end
  local gw, gh = ik[1], ik[2]
  local cy = math.min(kh / gh, kw * ASPECT / gw)
  local cx = cy / ASPECT
  local l0, t0 = l + (kw - gw * cx) / 2, t + (kh - gh * cy) / 2
  for i = 3, #ik do
    local r = ik[i]
    rect(l0 + r[1] * cx, t0 + r[2] * cy, r[3] * cx, r[4] * cy, r[5], r[6], r[7], 255)
  end
end

local function gambarSlot(l, t, sw, it, pilih)
  rect(l, t, sw, SH, 255, 255, 255, pilih and 20 or 8)
  if it or pilih then bingkai(l, t, sw, SH, 255, 255, 255, pilih and 140 or 26) end   -- slot kosong tanpa bingkai: hemat 4 kotak per slot
  if not it then return end
  ikon(it.kode, l + 0.002, t + 0.008, sw - 0.004, 0.082, pilih and tierPilih or tierGrid)
  local tinggiNama = 0.026
  rect(l, t + SH - tinggiNama, sw, tinggiNama, 24, 30, 37, 255)
  teks(string.upper(potong(it.nama, 12)), l + sw / 2, t + SH - tinggiNama + 0.005, 0.24, 247, nil, nil, "t")
  local txt
  if it.jenis == "uang" then txt = rupiah(it.jml)
  elseif it.jenis == "toko" then txt = rupiah(it.harga)
  elseif it.jenis == "senjata" then txt = it.jml > 0 and tostring(it.jml) or nil
  else txt = tostring(it.jml) end
  if txt then teks(txt, l + sw - 0.004, t + 0.004, 0.26, 255, nil, nil, "k") end
  if it.dipegang then teks("DIPEGANG", l + 0.004, t + 0.004, 0.22, 120, 220, 120) end
end

local function kotakTombol(cx, y, w, h, judul, nilai, petunjuk, biru)
  if biru then rect(cx - w / 2, y, w, h, 70, 104, 135, 255) else rect(cx - w / 2, y, w, h, 24, 26, 30, 200) end
  bingkai(cx - w / 2, y, w, h, 255, 255, 255, 30)
  teks(judul, cx, y + 0.006, 0.22, 215, nil, nil, "t")
  teks(nilai, cx, y + 0.026, 0.34, 255, nil, nil, "t")
  teks(petunjuk, cx, y + h - 0.021, 0.20, 175, nil, nil, "t")
end

-- panel kanan mode toko: grid barang warung + rincian barang terpilih
local function gambarPanelToko(kanan, pw, sw, gx)
  INVENTORY.segarToko()
  local t = toko
  local nT = #t.barang
  local awal = math.max(0, (t.sel - 1) // KOL - 1)            -- tampil 2 baris, digulir mengikuti pilihan
  for i = awal * KOL + 1, math.min(nT, (awal + 2) * KOL) do
    local b = t.barang[i]
    local br, k = (i - 1) // KOL - awal, (i - 1) % KOL
    gambarSlot(kanan + k * (sw + gx), GRID_Y + br * (SH + GAP_Y), sw,
               { kode = b.kode, nama = b.nama, jenis = "toko", harga = b.harga }, t.fokus == "kanan" and i == t.sel)
  end
  local b = t.barang[t.sel]
  local baris = math.min(2, math.ceil(nT / KOL))
  if b then
    local y = GRID_Y + baris * (SH + GAP_Y) + 0.02
    local x = kanan + 0.012
    local d = ITEM[b.kode]
    teks(string.upper(b.nama) .. "   " .. (t.barang.gudang and "" or rupiah(b.harga)), x, y, 0.42, 255)
    if t.barang.gudang then     -- gudang Pedagang: ambil gratis, tampilkan harga jual ke pemain lain
      teks("HARGA JUAL KE PEMAIN   " .. rupiah(b.harga), x, y + 0.040, 0.32, 120, 220, 120)
      teks(b.warung and ("WARUNG BIASA   " .. rupiah(b.warung) .. "   (LEBIH MURAH " .. rupiah(b.warung - b.harga) .. ")")
        or "TIDAK DIJUAL DI WARUNG BIASA", x, y + 0.072, 0.30, 230)
      teks("DIAMBIL GRATIS DARI GUDANG", x, y + 0.104, 0.28, 190)
    elseif d then
      teks(string.upper(d.ket or ""), x, y + 0.040, 0.26, 190)
      teks(string.format("BERAT   %.1f KG (SATUAN)", d.berat), x, y + 0.072, 0.30, 230)
      if d.lapar > 0 then teks("KENYANG   +" .. d.lapar, x, y + 0.104, 0.30, 251, 140, 0) end
      if d.haus > 0 then teks("HAUS   +" .. d.haus, x, y + 0.136, 0.30, 30, 136, 229) end
    end
  end
end

-- panel kanan mode bagasi: grid isi bagasi (bisa digulir)
local function gambarPanelBagasi(kanan, pw, sw, gx)
  local b = bgs
  if not b.isi then
    local lama = GetGameTimer() - b.mulai > 6000
    teks(lama and "SERVER TIDAK MERESPONS" or "MEMUAT BAGASI...", kanan + pw / 2, GRID_Y + 0.12, 0.40, 190, nil, nil, "t")
    return
  end
  local d = listBagasi(b.isi)
  b.daftar = d
  local n = #d
  if n == 0 then
    teks("BAGASI KOSONG", kanan + pw / 2, GRID_Y + 0.12, 0.45, 190, nil, nil, "t")
    teks("KOTAK di inventory: simpan barang ke bagasi", kanan + pw / 2, GRID_Y + 0.17, 0.26, 150, nil, nil, "t")
    return
  end
  local totalBaris = math.max(BARIS_TAMPIL, math.ceil(n / KOL))
  local barisSel = math.floor((b.sel - 1) / KOL)
  if barisSel < b.baris then b.baris = barisSel end
  if barisSel > b.baris + BARIS_TAMPIL - 1 then b.baris = barisSel - BARIS_TAMPIL + 1 end
  b.baris = math.max(0, math.min(b.baris, totalBaris - BARIS_TAMPIL))
  for br = 0, BARIS_TAMPIL - 1 do
    for k = 0, KOL - 1 do
      local idx = (b.baris + br) * KOL + k + 1
      gambarSlot(kanan + k * (sw + gx), GRID_Y + br * (SH + GAP_Y), sw, d[idx], b.fokus == "kanan" and idx == b.sel)
    end
  end
  if totalBaris > BARIS_TAMPIL then
    local th = BARIS_TAMPIL * (SH + GAP_Y) - GAP_Y
    local x = kanan + pw - 0.004 / ASPECT
    rect(x, GRID_Y, 0.003 / ASPECT, th, 255, 255, 255, 25)
    rect(x, GRID_Y + th * b.baris / totalBaris, 0.003 / ASPECT, th * BARIS_TAMPIL / totalBaris, 70, 104, 135, 255)
  end
end

-- panel kanan mode geledah: isi inventory warga (hanya lihat)
local function gambarPanelGeledah(kanan, pw, sw, gx)
  local g = gld
  local d = g.daftar
  if not d or #d == 0 then
    local pesan = d and "TIDAK MEMBAWA APA PUN" or (g.coba >= 4 and "WARGA TIDAK MERESPONS" or "MENGGELEDAH...")
    teks(pesan, kanan + pw / 2, GRID_Y + 0.12, 0.42, 190, nil, nil, "t")
    return
  end
  local n = #d
  local totalBaris = math.max(BARIS_TAMPIL, math.ceil(n / KOL))
  local barisSel = math.floor((g.sel - 1) / KOL)
  if barisSel < g.baris then g.baris = barisSel end
  if barisSel > g.baris + BARIS_TAMPIL - 1 then g.baris = barisSel - BARIS_TAMPIL + 1 end
  g.baris = math.max(0, math.min(g.baris, totalBaris - BARIS_TAMPIL))
  for br = 0, BARIS_TAMPIL - 1 do
    for k = 0, KOL - 1 do
      local idx = (g.baris + br) * KOL + k + 1
      gambarSlot(kanan + k * (sw + gx), GRID_Y + br * (SH + GAP_Y), sw, d[idx], idx == g.sel)
    end
  end
  if totalBaris > BARIS_TAMPIL then
    local th = BARIS_TAMPIL * (SH + GAP_Y) - GAP_Y
    local x = kanan + pw - 0.004 / ASPECT
    rect(x, GRID_Y, 0.003 / ASPECT, th, 255, 255, 255, 25)
    rect(x, GRID_Y + th * g.baris / totalBaris, 0.003 / ASPECT, th * BARIS_TAMPIL / totalBaris, 70, 104, 135, 255)
  end
end

local function gambar(daftar)
  local a = tonumber(N.GET_SCREEN_ASPECT_RATIO())
  if a and a > 1.0 and a < 4.0 then ASPECT = a end
  KOL = ASPECT >= 1.6 and 5 or 4
  local sw = 0.105 / ASPECT                       -- lebar slot 10.5vh
  local gx = 0.0016
  local pw = KOL * (sw + gx) - gx                 -- lebar panel
  local kiri = 0.5 - 0.06 - pw
  local kanan = 0.5 + 0.06

  rect(0.0, 0.0, 1.0, 1.0, 0, 0, 0, 128)          -- .inv-background

  ---- panel kiri: label, bar berat, grid
  teks("INVENTORY", kiri, LABEL_Y, 0.55, 255)
  local berat = INVENTORY.berat()
  local maks = INVENTORY.beratMaks()
  local frac = math.min(1.0, berat / maks)
  rect(kiri, BAR_Y, pw, 0.016, 24, 26, 30, 128)
  rect(kiri, BAR_Y, pw * frac, 0.016, frac >= 0.9 and 200 or 70, frac >= 0.9 and 70 or 104, frac >= 0.9 and 70 or 135, 255)
  teks(string.format("BERAT: %.1f / %.1f KG", berat, maks), kiri, BAR_Y + 0.019, 0.26, 235)

  local n = #daftar
  local totalBaris = math.max(BARIS_TAMPIL, math.ceil(n / KOL))
  local barisSel = math.floor((sel - 1) / KOL)
  if barisSel < barisAwal then barisAwal = barisSel end
  if barisSel > barisAwal + BARIS_TAMPIL - 1 then barisAwal = barisSel - BARIS_TAMPIL + 1 end
  barisAwal = math.max(0, math.min(barisAwal, totalBaris - BARIS_TAMPIL))

  ---- jatah kotak: PS4 membuang DRAW_RECT setelah ~400 per frame (ikon yang digambar belakangan jadi kosong/terpotong).
  -- Hitung dulu berapa kotak non-ikon dan berapa ikon yang tampil, lalu pilih tingkat detail ikon yang muat.
  local nIsi = 0
  for br = 0, BARIS_TAMPIL - 1 do
    for k = 0, KOL - 1 do if daftar[(barisAwal + br) * KOL + k + 1] then nIsi = nIsi + 1 end end
  end
  if toko then nIsi = nIsi + math.min(#toko.barang, KOL * BARIS_TAMPIL)
  elseif bgs and bgs.daftar then nIsi = nIsi + math.min(#bgs.daftar, KOL * BARIS_TAMPIL)
  elseif gld and gld.daftar then nIsi = nIsi + math.min(#gld.daftar, KOL * BARIS_TAMPIL) end
  local nSlot = KOL * BARIS_TAMPIL * ((toko or bgs or gld) and 2 or 1)
  local adaRincian = (not toko) and (not bgs) and (not gld) and daftar[sel] ~= nil
  local sisaKotak = RECTB.anggaran((adaRincian and 55 or 35) + 6 * nIsi + math.max(0, nSlot - nIsi))
  local jatahRincian = 0
  if adaRincian then
    jatahRincian = math.min(RECTB.NOMINAL_ITEM.b, math.max(RECTB.NOMINAL_ITEM.t, math.floor(sisaKotak * 0.45)))
    -- inventory penuh: grid dulu dapat jatah minimal (tingkat k tiap ikon), rincian dapat sisanya
    jatahRincian = math.max(RECTB.NOMINAL_ITEM.t, math.min(jatahRincian, sisaKotak - nIsi * RECTB.NOMINAL_ITEM.k))
    sisaKotak = sisaKotak - jatahRincian
  end
  tierGrid, tierPilih = RECTB.rata(nIsi, sisaKotak, RECTB.NOMINAL_ITEM, "m")
  tierRincian = RECTB.terbesar(jatahRincian, RECTB.NOMINAL_ITEM, "b")

  for br = 0, BARIS_TAMPIL - 1 do
    for k = 0, KOL - 1 do
      local idx = (barisAwal + br) * KOL + k + 1
      gambarSlot(kiri + k * (sw + gx), GRID_Y + br * (SH + GAP_Y), sw, daftar[idx],
                 idx == sel and ((toko == nil and bgs == nil and gld == nil) or (toko ~= nil and toko.fokus == "kiri") or (bgs ~= nil and bgs.fokus == "kiri")))
    end
  end
  if totalBaris > BARIS_TAMPIL then                -- penunjuk gulir
    local th = BARIS_TAMPIL * (SH + GAP_Y) - GAP_Y
    local x = kiri + pw + 0.004 / ASPECT
    rect(x, GRID_Y, 0.003 / ASPECT, th, 255, 255, 255, 25)
    rect(x, GRID_Y + th * barisAwal / totalBaris, 0.003 / ASPECT, th * BARIS_TAMPIL / totalBaris, 70, 104, 135, 255)
  end

  ---- panel kanan: rincian item terpilih
  local it = daftar[sel]
  teks(toko and toko.judul or (bgs and (bgs.key:sub(1, 3) == "0-F" and "BRANKAS MAFIA" or bgs.key:sub(1, 3) == "0-M" and "LEMARI MOTEL" or bgs.key:sub(1, 3) == "0-H" and "BERANGKAS RUMAH" or ("BAGASI  " .. bgs.platTeks)) or (gld and "GELEDAH") or "RINCIAN"), kanan, LABEL_Y, 0.55, 255)
  if toko then
    teks("UANGMU  " .. rupiah(uangSaya()), kanan, BAR_Y + 0.004, 0.30, 120, 220, 120)
  elseif bgs then
    local bb = beratBagasi(bgs.isi)
    local f = math.min(1.0, bb / BAGASI_BERAT_MAKS)
    rect(kanan, BAR_Y, pw, 0.016, 24, 26, 30, 128)
    rect(kanan, BAR_Y, pw * f, 0.016, f >= 0.9 and 200 or 70, f >= 0.9 and 70 or 104, f >= 0.9 and 70 or 135, 255)
    teks(string.format("BERAT BAGASI: %.1f / %.1f KG", bb, BAGASI_BERAT_MAKS), kanan, BAR_Y + 0.019, 0.26, 235)
  elseif gld then
    local b = gld.daftar and gld.daftar[gld.sel]
    teks(potong(gld.label, 32), kanan, BAR_Y - 0.004, 0.30, 120, 220, 120)
    if b then
      local jml = b.jenis == "uang" and rupiah(b.jml) or (b.jenis == "senjata" and (b.jml .. " peluru") or ("x" .. b.jml))
      teks(string.upper(b.nama) .. "   " .. jml, kanan, BAR_Y + 0.019, 0.28, 235)
    end
  elseif BANK and BANK.saldo then
    teks("SALDO BANK  " .. rupiah(BANK.saldo()), kanan, BAR_Y + 0.004, 0.30, 130, 170, 255)
  end
  local tinggiGrid = BARIS_TAMPIL * (SH + GAP_Y) - GAP_Y
  rect(kanan, GRID_Y, pw, tinggiGrid, 24, 26, 30, 128)
  bingkai(kanan, GRID_Y, pw, tinggiGrid, 255, 255, 255, 26)
  if toko then
    gambarPanelToko(kanan, pw, sw, gx)
  elseif bgs then
    gambarPanelBagasi(kanan, pw, sw, gx)
  elseif gld then
    gambarPanelGeledah(kanan, pw, sw, gx)
  elseif it then
    local bw = 0.15 / ASPECT * 1.6
    rect(kanan + 0.012, GRID_Y + 0.014, bw, 0.20, 255, 255, 255, 8)
    bingkai(kanan + 0.012, GRID_Y + 0.014, bw, 0.20, 255, 255, 255, 26)
    ikon(it.kode, kanan + 0.012 + 0.004, GRID_Y + 0.014 + 0.01, bw - 0.008, 0.18, tierRincian)
    local tx = kanan + 0.012 + bw + 0.012
    teks(string.upper(it.nama), tx, GRID_Y + 0.016, 0.55, 255)
    teks(string.upper(it.ket or ""), tx, GRID_Y + 0.056, 0.28, 190)
    local y = GRID_Y + 0.235
    if it.jenis == "uang" then
      teks("JUMLAH   " .. rupiah(it.jml), kanan + 0.012, y, 0.34, 120, 220, 120)
      teks("BERAT   0 KG", kanan + 0.012, y + 0.034, 0.30, 230)
      teks("KOTAK: tidak bisa dipakai     R1: beri uang (ketik nominal)", kanan + 0.012, y + 0.075, 0.26, 190)
    elseif it.jenis == "senjata" then
      teks("PELURU   " .. (it.jml > 0 and it.jml or "-"), kanan + 0.012, y, 0.34, 255)
      teks("STATUS   " .. (it.dipegang and "DIPEGANG" or "DISIMPAN"), kanan + 0.012, y + 0.034, 0.30, it.dipegang and 120 or 230, it.dipegang and 220 or 230, it.dipegang and 120 or 230)
      teks("KOTAK: " .. (it.dipegang and "simpan senjata" or "pegang senjata") .. "     R1: beri ke pemain lain", kanan + 0.012, y + 0.075, 0.26, 190)
    else
      teks(string.format("BERAT   %.1f KG (SATUAN)", it.berat), kanan + 0.012, y, 0.32, 230)
      if it.lapar > 0 then teks("KENYANG   +" .. it.lapar, kanan + 0.012, y + 0.034, 0.32, 251, 140, 0) end
      if it.haus > 0 then teks("HAUS   +" .. it.haus, kanan + 0.012, y + 0.068, 0.32, 30, 136, 229) end
      teks(it.ref and it.ref.bahan and "BAHAN KERJA     R1: beri ke pemain lain" or (it.ref and it.ref.ponsel and "KOTAK: buka ponsel     R1: beri ke pemain lain") or (it.ref and it.ref.radio and "KOTAK: buka radio     R1: beri ke pemain lain") or "KOTAK: pakai     R1: beri ke pemain lain", kanan + 0.012, y + 0.110, 0.26, 190)
    end
  end

  ---- tengah: kolom kontrol (jumlah / pakai / beri), panel #controls
  local cx, cw = 0.5, 0.082
  local bw2 = cw - 0.014
  rect(cx - cw / 2, GRID_Y + 0.01, cw, 0.355, 24, 26, 30, 128)
  local jml = it and (it.jenis == "uang" and rupiah(jumlahBeri) or tostring(jumlahBeri)) or "-"
  local aksi = "PAKAI"
  if it and it.jenis == "senjata" then aksi = it.dipegang and "SIMPAN" or "PEGANG" end
  if bgs then
    local dari = bgs.fokus == "kanan"
    kotakTombol(cx, GRID_Y + 0.025, bw2, 0.085, "JUMLAH", tostring(bgs.jml), "L2 / R2", true)
    kotakTombol(cx, GRID_Y + 0.13, bw2, 0.085, "AKSI", dari and "AMBIL" or "SIMPAN", "KOTAK", false)
    kotakTombol(cx, GRID_Y + 0.235, bw2, 0.085, "PINDAH", dari and "KE TAS" or "KE BAGASI", "D-PAD", true)
  elseif toko then
    local b = toko.barang[toko.sel]
    if toko.fokus == "kanan" then
      kotakTombol(cx, GRID_Y + 0.025, bw2, 0.085, "JUMLAH", tostring(toko.jml), "L2 / R2", true)
      kotakTombol(cx, GRID_Y + 0.13, bw2, 0.085, "AKSI", toko.barang.gudang and "AMBIL" or "BELI", "KOTAK", false)
      kotakTombol(cx, GRID_Y + 0.235, bw2, 0.085, "TOTAL", toko.barang.gudang and "GRATIS" or b and rupiah(b.harga * toko.jml) or "-", "", true)
    else
      kotakTombol(cx, GRID_Y + 0.025, bw2, 0.085, "JUMLAH", jml, "L2 / R2", true)
      kotakTombol(cx, GRID_Y + 0.13, bw2, 0.085, "AKSI", aksi, "KOTAK", false)
      kotakTombol(cx, GRID_Y + 0.235, bw2, 0.085, "BERI", "PEMAIN", "R1", true)
    end
  elseif gld then
    kotakTombol(cx, GRID_Y + 0.025, bw2, 0.085, "MODE", "GELEDAH", "", true)
    kotakTombol(cx, GRID_Y + 0.13, bw2, 0.085, "PILIH", "BARANG", "D-PAD", false)
    kotakTombol(cx, GRID_Y + 0.235, bw2, 0.085, "TUTUP", "SELESAI", "O", true)
  else
    kotakTombol(cx, GRID_Y + 0.018, bw2, 0.078, "JUMLAH", jml, "L2 / R2", true)
    kotakTombol(cx, GRID_Y + 0.102, bw2, 0.078, "AKSI", aksi, "KOTAK", false)
    kotakTombol(cx, GRID_Y + 0.186, bw2, 0.078, "BERI", "PEMAIN", "R1", true)
    kotakTombol(cx, GRID_Y + 0.270, bw2, 0.078, "BUANG", "JATUHKAN", "SEGITIGA", false)
  end

  ---- bawah: petunjuk tombol
  local petunjuk = "D-PAD: PILIH     L2 / R2: JUMLAH     KOTAK: PAKAI     R1: BERI     SEGITIGA: BUANG     O: TUTUP"
  if toko then
    petunjuk = toko.fokus == "kanan"
      and "D-PAD: PILIH     L2 / R2: JUMLAH     KOTAK: " .. (toko.barang.gudang and "AMBIL" or "BELI") .. "     D-PAD KIRI: INVENTORY     O: TUTUP"
      or "D-PAD: PILIH     KOTAK: PAKAI     R1: BERI     D-PAD KANAN: " .. toko.judul .. "     O: TUTUP"
  end
  if bgs then
    petunjuk = bgs.fokus == "kanan"
      and "D-PAD: PILIH     L2 / R2: JUMLAH     KOTAK: AMBIL KE TAS     D-PAD KIRI: INVENTORY     O: TUTUP"
      or "D-PAD: PILIH     L2 / R2: JUMLAH     KOTAK: SIMPAN KE BAGASI     D-PAD KANAN: BAGASI     O: TUTUP"
  end
  if gld then petunjuk = "D-PAD: LIHAT BARANG WARGA     O: TUTUP" end
  teks(petunjuk, 0.5, GRID_Y + tinggiGrid + 0.03, 0.28, 205, nil, nil, "t")
end

---------------------------------------------------------------- aksi
local function muatAnim(dict)
  N.REQUEST_ANIM_DICT(dict)
  local t = GetGameTimer()
  while not ya(N.HAS_ANIM_DICT_LOADED(dict)) and GetGameTimer() - t < 1500 do Wait(0) end
  return ya(N.HAS_ANIM_DICT_LOADED(dict))
end

local OBAT_MS = 10000
local OBAT_DICT, OBAT_ANIM = "amb@world_human_clipboard@male@idle_a", "idle_c"
local OBAT_PROP, OBAT_BONE = "prop_ld_health_pack", 18905
local propBuf = native.alloc(4)

local function pasangPropObat(ped)
  local ok, e = pcall(function()
    local model = native.joaat(OBAT_PROP)
    N.REQUEST_MODEL(model)
    local t = GetGameTimer()
    while not ya(N.HAS_MODEL_LOADED(model)) and GetGameTimer() - t < 1500 do Wait(0) end
    if not ya(N.HAS_MODEL_LOADED(model)) then return nil end
    local x, y, z = N.GET_ENTITY_COORDS(ped, true)
    local p = N.CREATE_OBJECT(model, x, y, z + 0.2, false, false, false)
    N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
    if not p or p == 0 then return nil end
    N.ATTACH_ENTITY_TO_ENTITY(p, ped, N.GET_PED_BONE_INDEX(ped, OBAT_BONE), 0.15, 0.08, 0.1, 180.0, 220.0, 0.0,
                              true, true, false, true, 1, true)
    return p
  end)
  return ok and e or nil
end

local function lepasPropObat(p)
  if not p or p == 0 then return end
  pcall(function()
    if ya(N.DOES_ENTITY_EXIST(p)) then
      N.SET_ENTITY_AS_MISSION_ENTITY(p, true, true)
      native.poke(propBuf, "i32", p)
      N.DELETE_OBJECT(propBuf)
    end
  end)
end

-- sama dengan esx_ambulancejob:heal: small = +maxHealth/8, big = penuh
local function pakaiObat(it)
  if sibuk or (stok[it.kode] or 0) < 1 then return end
  if sekarat() then notif("tidak bisa memakai " .. it.nama .. "\nsaat sekarat, tunggu medis"); return end
  if not INVENTORY.kurang(it.kode, 1) then return end
  sibuk = true
  CreateThread(function()
    local ped = N.PLAYER_PED_ID()
    local main = ya(N.IS_PED_ON_FOOT(ped)) and not ya(N.IS_PED_RAGDOLL(ped)) and muatAnim(OBAT_DICT)
    if main then N.TASK_PLAY_ANIM(ped, OBAT_DICT, OBAT_ANIM, 8.0, 8.0, OBAT_MS, 49, 0.0, false, false, false) end
    local prop = pasangPropObat(ped)
    local t, selesai = GetGameTimer(), true
    while GetGameTimer() - t < OBAT_MS do
      if not aktif() or sekarat() then selesai = false; break end
      N.DISABLE_CONTROL_ACTION(0, 24, true)      -- combat dimatikan, gerak jalan tetap boleh (sama dengan mythic_progbar)
      N.DISABLE_CONTROL_ACTION(0, 25, true)
      N.DISABLE_CONTROL_ACTION(0, 257, true)
      N.DISABLE_CONTROL_ACTION(0, 71, true)      -- tidak bisa menyetir selama proses
      N.DISABLE_CONTROL_ACTION(0, 72, true)
      if PROGRES and PROGRES.gambar then PROGRES.gambar(it.obat.label, (GetGameTimer() - t) / OBAT_MS) end
      Wait(0)
    end
    if main then N.STOP_ANIM_TASK(ped, OBAT_DICT, OBAT_ANIM, 1.0) end
    lepasPropObat(prop)
    if selesai then
      local mx = N.GET_ENTITY_MAX_HEALTH(ped)
      if it.obat.besar then
        N.SET_ENTITY_HEALTH(ped, mx)
      else
        N.SET_ENTITY_HEALTH(ped, math.min(mx, math.floor(N.GET_ENTITY_HEALTH(ped) + mx / 8)))
      end
      notif("kamu memakai 1x " .. it.nama)
    else
      INVENTORY.tambah(it.kode, 1)               -- batal (mati / keluar sesi): item dikembalikan
    end
    sibuk = false
  end)
end

-- Bulletproof: animasi merapikan baju di badan, armor bertambah setengah bar saat progress selesai. Batal = item dikembalikan.
-- Animasinya terdaftar di ANIMSYNC (gerak.lua) supaya pemain lain melihatnya juga.
local function pakaiRompi(it)
  if sibuk or (stok[it.kode] or 0) < 1 then return end
  if sekarat() then notif("tidak bisa memakai rompi saat sekarat"); return end
  local ped = N.PLAYER_PED_ID()
  if not ya(N.IS_PED_ON_FOOT(ped)) or ya(N.IS_PED_RAGDOLL(ped)) then notif("pakai rompi harus sambil berdiri"); return end
  if (tonumber(N.GET_PED_ARMOUR(ped)) or 0) >= 100 then notif("armor masih penuh"); return end
  if not INVENTORY.kurang(it.kode, 1) then return end
  sibuk, terbuka = true, false
  CreateThread(function()
    local dict, anim, lama = "clothingtie", "try_tie_positive_a", 5000
    local main = muatAnim(dict)
    if main then N.TASK_PLAY_ANIM(ped, dict, anim, 8.0, 8.0, lama, 49, 0.0, false, false, false) end
    local t, selesai = GetGameTimer(), true
    while GetGameTimer() - t < lama do
      if not aktif() or sekarat() or ya(N.IS_PED_RAGDOLL(ped)) then selesai = false; break end
      N.DISABLE_CONTROL_ACTION(0, 24, true)
      N.DISABLE_CONTROL_ACTION(0, 25, true)
      N.DISABLE_CONTROL_ACTION(0, 257, true)
      N.DISABLE_CONTROL_ACTION(0, 23, true)      -- tidak bisa masuk kendaraan selama memakai
      if PROGRES and PROGRES.gambar then PROGRES.gambar("Memakai Bulletproof", (GetGameTimer() - t) / lama) end
      Wait(0)
    end
    if main then N.STOP_ANIM_TASK(ped, dict, anim, 1.0) end
    if selesai then
      N.SET_PED_ARMOUR(ped, math.min(100, math.floor(tonumber(N.GET_PED_ARMOUR(ped)) or 0) + 50))   -- 1 rompi = setengah bar
      notif("bulletproof dipakai (+setengah armor)")
    else
      INVENTORY.tambah(it.kode, 1)
    end
    sibuk = false
  end)
end

local function pakaiKit(it)
  if sibuk or (stok[it.kode] or 0) < 1 then return end
  if sekarat() then notif("tidak bisa memperbaiki saat sekarat"); return end
  local ped = N.PLAYER_PED_ID()
  if not ya(N.IS_PED_ON_FOOT(ped)) or ya(N.IS_PED_RAGDOLL(ped)) then notif("turun dari kendaraan dulu"); return end
  if not (JOB and JOB.pakaiKit) then return end
  if not INVENTORY.kurang(it.kode, 1) then return end
  sibuk, terbuka = true, false
  CreateThread(function()
    local ok, selesai = pcall(JOB.pakaiKit)
    if not (ok and selesai) then INVENTORY.tambah(it.kode, 1) end
    sibuk = false
  end)
end

local function pakaiPeluru(it)
  if sibuk or (stok[it.kode] or 0) < 1 then return end
  if sekarat() then notif("tidak bisa mengisi peluru saat sekarat"); return end
  local ped = N.PLAYER_PED_ID()
  if not ya(N.IS_PED_ON_FOOT(ped)) or ya(N.IS_PED_RAGDOLL(ped)) then notif("isi peluru harus sambil berdiri"); return end
  local pegang, h, jenis, adaCocok = N.GET_SELECTED_PED_WEAPON(ped), nil, nil, false
  for i, d in ipairs(SENJATA) do
    if samaHash(pegang, HASH_SENJATA[i]) then
      h, jenis = HASH_SENJATA[i], it.amunisi[(d[1]:lower():gsub("^weapon_", ""))]
    end
  end
  if not h then notif("pegang senjata dulu"); return end
  if not jenis then notif(it.nama .. " tidak cocok\nuntuk senjata ini"); return end
  local total = math.max(0, math.floor(tonumber(N.GET_AMMO_IN_PED_WEAPON(ped, h)) or 0))
  if total >= jenis.maks then notif("peluru sudah penuh (maks " .. jenis.maks .. ")"); return end
  if not INVENTORY.kurang(it.kode, 1) then return end
  local tambah = math.min(20, jenis.maks - total)          -- 1 clip = 20 peluru (semua senjata)
  sibuk, terbuka = true, false                        -- tutup inventory supaya animasinya terlihat
  CreateThread(function()
    N.SET_PED_AMMO(ped, h, total + tambah)
    N.SET_AMMO_IN_CLIP(ped, h, 0)                     -- magasin dikosongkan supaya game memutar animasi reload asli senjata itu
    N.TASK_RELOAD_WEAPON(ped, true)
    local t = GetGameTimer()
    while GetGameTimer() - t < 5000 and aktif() and not sekarat()
      and (GetGameTimer() - t < 1500 or ya(N.IS_PED_RELOADING(ped))) do
      N.DISABLE_CONTROL_ACTION(0, 24, true)
      N.DISABLE_CONTROL_ACTION(0, 257, true)
      if PROGRES and PROGRES.gambar then PROGRES.gambar("Mengisi Peluru", (GetGameTimer() - t) / 2000) end
      Wait(0)
    end
    cacheAt = -10000
    notif("peluru +" .. tambah .. " (" .. (total + tambah) .. ")")
    sibuk = false
  end)
end

local function pakaiMakanan(it)
  if sibuk or (stok[it.kode] or 0) < 1 then return end
  if it.ponsel then
    if PHONE and PHONE.buka then terbuka = false; PHONE.buka() else notif("ponsel belum dimuat") end
    return
  end
  if it.radio then
    if RADIO then terbuka = false; RADIO.buka() else notif("radio belum dimuat") end
    return
  end
  if it.pancing then
    if FISHING and FISHING.buka() then terbuka = false end
    return
  end
  if it.umpanPancing then
    if FISHING and FISHING.pasangUmpan() then terbuka = false end
    return
  end
  if it.kembangapi then
    if KEMBANGAPI and KEMBANGAPI.pakai(it.kode, it.nama) then terbuka = false end
    return
  end
  if it.drigen then
    if sekarat() or not BENSIN then return end
    local v, galat = BENSIN.cekDrigen()
    if not v then notif(galat); return end
    if not INVENTORY.kurang(it.kode, 1) then return end
    sibuk, terbuka = true, false
    CreateThread(function()
      local ok, selesai = pcall(BENSIN.tuang, v)
      if not (ok and selesai) then INVENTORY.tambah(it.kode, 1) end
      sibuk = false
    end)
    return
  end
  if it.obat then return pakaiObat(it) end
  if it.oplas then
    if OPLAS and OPLAS.buka() then terbuka = false end
    return
  end
  if it.amunisi then return pakaiPeluru(it) end
  if it.rompi then return pakaiRompi(it) end
  if it.kit then return pakaiKit(it) end
  if it.bahan then notif(it.nama .. " adalah bahan kerja\ntidak bisa dipakai"); return end
  if it.mabuk and sekarat() then notif("tidak bisa memakai " .. it.nama .. "\nsaat sekarat"); return end
  if STATUS and not it.mabuk and not (it.penawar and STATUS.mabuk > 0) then
    local penuh = (it.lapar <= 0 or STATUS.lapar >= 95) and (it.haus <= 0 or STATUS.haus >= 95)
    if penuh then notif(it.minum and "kamu belum haus" or "kamu masih kenyang"); return end
  end
  if not INVENTORY.kurang(it.kode, 1) then return end
  sibuk = true
  CreateThread(function()
    local ped = N.PLAYER_PED_ID()
    local dict, anim = DICT_MAKAN, ANIM_MAKAN
    if it.minum then dict, anim = DICT_MINUM, ANIM_MINUM end
    local main = ya(N.IS_PED_ON_FOOT(ped)) and not ya(N.IS_PED_RAGDOLL(ped)) and muatAnim(dict)
    if main then N.TASK_PLAY_ANIM(ped, dict, anim, 8.0, 8.0, LAMA_MAKAN, 49, 0.0, false, false, false) end
    local t = GetGameTimer()
    while GetGameTimer() - t < LAMA_MAKAN and aktif() and not sekarat() do Wait(50) end
    if main then N.STOP_ANIM_TASK(ped, dict, anim, 1.0) end
    if STATUS and aktif() and not sekarat() then
      if it.lapar > 0 then STATUS.tambah("lapar", it.lapar) end
      if it.haus > 0 then STATUS.tambah("haus", it.haus) end
      if it.mabuk then
        STATUS.tambahMabuk(it.mabuk)
        notif("kamu memakai " .. it.nama .. "\nkamu mulai mabuk (minum susu untuk menetralkan)")
      elseif it.penawar and STATUS.mabuk > 0 then
        STATUS.netralkan()
        notif("kamu minum " .. it.nama .. "\nefek mabuk hilang")
      else
        notif("kamu memakai " .. it.nama)
      end
    else
      INVENTORY.tambah(it.kode, 1)     -- batal (mati / keluar sesi): item dikembalikan
    end
    sibuk = false
  end)
end

local function pakaiSenjata(it)
  local ped = N.PLAYER_PED_ID()
  if it.dipegang then
    N.SET_CURRENT_PED_WEAPON(ped, HASH_TANPA, true)
    notif("senjata disimpan")
  else
    N.SET_CURRENT_PED_WEAPON(ped, it.hash, true)
    notif("memegang " .. it.nama)
  end
  cacheAt = -10000
end

local function pakai(it)
  if it.jenis == "makanan" then pakaiMakanan(it.ref)
  elseif it.jenis == "senjata" then pakaiSenjata(it)
  else notif("uang tidak bisa dipakai\ngunakan BERI untuk memberi ke teman") end
end

---------------------------------------------------------------- memberi ke pemain lain
-- Alur (R1 di inventory): inventory ditutup -> cari pemain dalam JARAK_BERI -> kalau lebih dari satu muncul daftar pilihan (ID + nama)
-- -> uang: ketik nominal lewat keyboard layar -> animasi memberi (mp_common givetake1_a) -> barang / uang berpindah di tengah animasi.
-- Penerima otomatis memainkan animasi menerima (givetake1_b) saat barangnya masuk (INVENTORY.terima).
local DICT_BERI, ANIM_BERI, ANIM_TERIMA = "mp_common", "givetake1_a", "givetake1_b"
local LAMA_BERI    = 1600    -- ms animasi
local SERAH_BERI   = 700     -- ms setelah animasi mulai: saat itu barang berpindah (tangan terulur)
local animTerima = false

local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end

-- pemain lain dalam JARAK_BERI, terdekat dulu: { {id=, jarak=, ped=}, ... }
local function pemainDekat()
  local daftar = {}
  local semua = (ROLEPLAY and ROLEPLAY.semua and ROLEPLAY.semua()) or {}
  local x, y, z = N.GET_ENTITY_COORDS(N.PLAYER_PED_ID(), true)
  local now = GetGameTimer()
  for id, P in pairs(semua) do
    local r = P.remote
    if r and now - (P.lastRecv or 0) < 2000 then      -- data baru (bukan pemain yang sudah pergi / pause)
      local dx, dy, dz = x - r.x, y - r.y, z - r.z
      local d = math.sqrt(dx * dx + dy * dy + dz * dz)
      if d <= JARAK_BERI then daftar[#daftar + 1] = { id = id, jarak = d, ped = P.ped } end
    end
  end
  table.sort(daftar, function(a, b) return a.jarak < b.jarak end)
  return daftar
end

-- data papan skor (nama karakter + nomor ID di kota) untuk satu pemain, atau nil kalau belum diterima
local function infoPapan(id)
  for _, p in ipairs((ROLEPLAY and ROLEPLAY.papan and ROLEPLAY.papan()) or {}) do
    if p.id == id then return p end
  end
end

local function labelPemain(id, p)
  p = p or infoPapan(id)
  local no = p and p.no and p.no > 0 and ("ID " .. p.no) or ("ID " .. tostring(id):sub(1, 4))
  return no .. " - " .. (p and p.nama or "Warga")
end

-- isi nama pada daftar; minta papan skor ke relay dulu kalau ada yang belum diketahui (maks 0,7 detik)
local function isiNama(daftar)
  local perlu = false
  for _, d in ipairs(daftar) do if not infoPapan(d.id) then perlu = true end end
  if perlu and ROLEPLAY.mintaPapan and ROLEPLAY.versiPapan then
    local v0, t0 = ROLEPLAY.versiPapan(), GetGameTimer()
    ROLEPLAY.mintaPapan()
    while ROLEPLAY.versiPapan() == v0 and GetGameTimer() - t0 < 700 do Wait(0) end
  end
  for _, d in ipairs(daftar) do d.label = labelPemain(d.id) end
end

-- menu pilih penerima: return elemen daftar, atau nil kalau dibatalkan (O) / sekarat / keluar sesi
local function pilihPenerima(daftar)
  local s, buka = 1, GetGameTimer()
  while true do
    if not aktif() or sekarat() then return nil end
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    N.HIDE_HUD_AND_RADAR_THIS_FRAME()
    if tekan(172) then s = (s - 2) % #daftar + 1 end
    if tekan(173) then s = s % #daftar + 1 end

    local d = daftar[s]
    if ada(d.ped) then                                   -- panah hijau di atas kepala pemain yang dipilih
      local px, py, pz = N.GET_ENTITY_COORDS(d.ped, true)
      pcall(N.DRAW_MARKER, 2, px, py, pz + 1.25, 0.0, 0.0, 0.0, 180.0, 0.0, 0.0, 0.28, 0.28, 0.28, 120, 220, 120, 210,
        false, true, 2, false, nil, nil, false)
    end

    local n = #daftar
    local h = 0.11 + n * 0.05
    N.DRAW_RECT(0.5, 0.5, 0.34, h, 15, 15, 15, 215)
    teks("BERI KE SIAPA?", 0.5, 0.5 - h / 2 + 0.012, 0.46, 255, 255, 255, "t")
    for i, e in ipairs(daftar) do
      local y = 0.5 - (n * 0.05) / 2 + (i - 1) * 0.05 + 0.012
      local on = i == s
      if on then N.DRAW_RECT(0.5, y + 0.018, 0.33, 0.045, 240, 240, 240, 255) end
      teks(string.format("%s   (%.1f m)", e.label, e.jarak), 0.5, y, 0.34, on and 10 or 230, on and 10 or 230, on and 10 or 230, "t")
    end
    teks("Atas/bawah: pilih     X: beri     O: batal", 0.5, 0.5 + h / 2 - 0.036, 0.26, 190, 190, 190, "t")

    if GetGameTimer() - buka > 250 then
      if tekan(202) then return nil end
      if tekan(201) then return d end
    end
    Wait(0)
  end
end

-- nominal uang lewat keyboard layar (angka saja). return angka, atau nil kalau dibatalkan / kosong
local function inputNominal()
  N.DISPLAY_ONSCREEN_KEYBOARD(0, "FMMC_KEY_TIP8", "", "", "", "", "", 9)
  local status = 0
  while status == 0 do
    if not aktif() or sekarat() then return nil end
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    N.HIDE_HUD_AND_RADAR_THIS_FRAME()
    teks("Ketik jumlah uang yang diberikan (angka saja)     uangmu " .. rupiah(uangSaya()), 0.5, 0.06, 0.34, 255, 255, 255, "t")
    Wait(0)
    status = N.UPDATE_ONSCREEN_KEYBOARD()
  end
  if status ~= 1 then return nil end
  local d = (tostring(N.GET_ONSCREEN_KEYBOARD_RESULT() or ""):gsub("%D", ""))
  return math.tointeger(tonumber(d:sub(1, 9))) or nil
end

local function aman(ped) return ya(N.IS_PED_ON_FOOT(ped)) and not ya(N.IS_PED_RAGDOLL(ped)) end

-- animasi tangan (badan atas, tetap bisa bergerak). return true kalau dimainkan
local function mainAnimBeri(ped, anim)
  if not aman(ped) or not muatAnim(DICT_BERI) then return false end
  N.TASK_PLAY_ANIM(ped, DICT_BERI, anim, 8.0, -8.0, LAMA_BERI, 48, 0.0, false, false, false)
  return true
end

-- penerima: balik badan ke pemberi sebentar, lalu animasi menerima
local function animasiTerima(dari)
  if animTerima or sibuk or sekarat() then return end
  animTerima = true
  CreateThread(function()
    local ped = N.PLAYER_PED_ID()
    local P = dari and ROLEPLAY and ROLEPLAY.semua and ROLEPLAY.semua()[dari]
    if P and ada(P.ped) and aman(ped) then
      pcall(N.TASK_TURN_PED_TO_FACE_ENTITY, ped, P.ped, 500)
      Wait(450)
    end
    local main = mainAnimBeri(ped, ANIM_TERIMA)
    Wait(LAMA_BERI)
    if main then N.STOP_ANIM_TASK(ped, DICT_BERI, ANIM_TERIMA, 1.0) end
    animTerima = false
  end)
end

-- seluruh alur memberi. item = data makanan (it.ref) atau nil untuk uang, jml = jumlah makanan
local function alurBeri(uang, item, jml, senjata)
  local daftar = pemainDekat()
  if #daftar == 0 then notif("tidak ada pemain di dekatmu\n(maks " .. JARAK_BERI .. " m)"); return end
  isiNama(daftar)
  local target = daftar[1]
  if #daftar > 1 then
    target = pilihPenerima(daftar)
    if not target then return end
  end

  local n = jml
  if uang then
    n = inputNominal()
    if not n or n < 1 then notif("pemberian uang dibatalkan"); return end
    if n > UANG_MAKS_KIRIM then n = UANG_MAKS_KIRIM end
    if n > uangSaya() then notif("uangmu tidak cukup\nuangmu " .. rupiah(uangSaya())); return end
  elseif senjata then
    n = 1                                              -- senjata: satu per pemberian (peluru ikut)
  elseif n < 1 or (stok[item.kode] or 0) < n then
    return
  end

  -- penerima masih di dekat?
  local masih
  for _, d in ipairs(pemainDekat()) do if d.id == target.id then masih = d end end
  if not masih then notif(target.label .. " terlalu jauh"); return end

  local ped = N.PLAYER_PED_ID()
  if ada(masih.ped) and aman(ped) then
    pcall(N.TASK_TURN_PED_TO_FACE_ENTITY, ped, masih.ped, 600)
    Wait(550)
  end
  local mulai = GetGameTimer()
  local main = mainAnimBeri(ped, ANIM_BERI)
  while GetGameTimer() - mulai < SERAH_BERI and aktif() and not sekarat() do Wait(30) end
  if not aktif() or sekarat() then
    if main then N.STOP_ANIM_TASK(ped, DICT_BERI, ANIM_BERI, 1.0) end
    return
  end

  -- saat tangan terulur: barang / uang berpindah (dicek lagi, bisa berubah selama animasi)
  local ok = false
  if uang then
    local k = (JOB and JOB.kurangUang) and JOB.kurangUang(n) or 0
    if k and k >= 1 then
      ROLEPLAY.kirimJob("inv uang " .. k, target.id)
      notif("kamu memberi " .. rupiah(k) .. "\nke " .. target.label)
      cacheAt = -10000
      ok = true
    else
      notif("uangmu tidak cukup")
    end
  elseif senjata then
    ok = INVENTORY.serahSenjata(senjata, target)      -- senjata + pelurunya pindah; dikembalikan kalau penerima penuh
  elseif INVENTORY.kurang(item.kode, n) then       -- kurangi dulu; dikembalikan kalau penerima penuh
    ROLEPLAY.kirimJob("inv " .. item.kode .. " " .. n, target.id)
    notif("kamu memberi " .. item.nama .. " x" .. n .. "\nke " .. target.label)
    ok = true
  end
  while GetGameTimer() - mulai < LAMA_BERI and aktif() and not sekarat() do Wait(30) end
  if main then N.STOP_ANIM_TASK(ped, DICT_BERI, ANIM_BERI, 1.0) end
  if ok and not uang and item and (stok[item.kode] or 0) < jumlahBeri then jumlahBeri = math.max(1, stok[item.kode] or 1) end
  if ok and uang then jumlahBeri = 1 end
end

local function beri(it)
  if sibuk then return end
  local uang, item, jml, senjata = it.jenis == "uang", nil, 0, nil
  if it.jenis == "senjata" then
    if not (INVENTORY.senjataPribadi and INVENTORY.senjataPribadi(it.kode)) then
      notif("senjata dinas (pinjaman armory)\ntidak bisa diberikan")
      return
    end
    senjata = it
  elseif uang then
    if uangSaya() < 1 then notif("kamu tidak punya uang"); return end
  else
    item = it.ref
    jml = math.min(jumlahBeri, stok[item.kode] or 0)
    if jml < 1 then return end
  end
  if #pemainDekat() == 0 then notif("tidak ada pemain di dekatmu\n(maks " .. JARAK_BERI .. " m)"); return end
  terbuka = false                                   -- inventory ditutup: menu pilihan dan keyboard layar memakai layar penuh
  sibuk = true
  CreateThread(function()
    local ok, err = pcall(alurBeri, uang, item, jml, senjata)
    if not ok then log("inventory: galat memberi: " .. tostring(err)); notif("pemberian gagal") end
    sibuk = false
  end)
end

-- dipanggil JOB.pesan (paket "J" dari relay): "inv <kode> <n>" teman memberiku, "inv_penuh" / "inv_ok" balasannya
function INVENTORY.terima(kode, n, dari)
  n = math.floor(tonumber(n) or 0)
  local siapa = dari and labelPemain(dari) or "teman"
  if type(kode) == "string" and kode:sub(1, 3) == "wp_" then         -- senjata: "inv wp_<nama> <peluru>"
    if INVENTORY.terimaSenjata then INVENTORY.terimaSenjata(kode:sub(4), n, dari, siapa) end
    return
  end
  if kode == "uang" then
    if n >= 1 and n <= UANG_MAKS_KIRIM and JOB and JOB.tambahUang then
      JOB.tambahUang(n)
      cacheAt = -10000
      notif(siapa .. " memberimu " .. rupiah(n))
      animasiTerima(dari)
      ROLEPLAY.kirimJob("inv_ok uang " .. n)
    end
    return
  end
  if not ITEM[kode] or n < 1 or n > 99 then return end
  if INVENTORY.tambah(kode, n) then
    notif(siapa .. " memberimu " .. ITEM[kode].nama .. " x" .. n)
    animasiTerima(dari)
    ROLEPLAY.kirimJob("inv_ok " .. kode .. " " .. n)
  else
    notif("inventory penuh, " .. ITEM[kode].nama .. " ditolak")
    ROLEPLAY.kirimJob("inv_penuh " .. kode .. " " .. n)
  end
end
function INVENTORY.balasan(jenis, kode, n, dari)
  n = math.floor(tonumber(n) or 0)
  local siapa = dari and labelPemain(dari) or "teman"
  if type(kode) == "string" and kode:sub(1, 3) == "wp_" then
    if INVENTORY.balasanSenjata then INVENTORY.balasanSenjata(jenis, kode:sub(4), n, dari, siapa) end
    return
  end
  if kode == "uang" then
    if n >= 1 and jenis == "inv_ok" then notif(siapa .. " menerima " .. rupiah(n)) end
    return
  end
  if not ITEM[kode] or n < 1 then return end
  if jenis == "inv_penuh" then
    INVENTORY.tambah(kode, n)            -- penerima penuh: kembalikan (muat, karena baru saja dikurangi)
    notif("inventory " .. siapa .. " penuh\n" .. ITEM[kode].nama .. " dikembalikan")
  else
    notif(siapa .. " menerima " .. ITEM[kode].nama .. " x" .. n)
  end
end

---------------------------------------------------------------- loop
local function bisaBuka()
  if sekarat() or sibuk then return false end
  if OBROLAN and OBROLAN.sibuk and OBROLAN.sibuk() then return false end
  if JOB and JOB.menuTerbuka and JOB.menuTerbuka() then return false end
  if CARRY and CARRY.menuTerbuka and CARRY.menuTerbuka() then return false end
  if JISUNG_ADMIN and JISUNG_ADMIN.terbuka and JISUNG_ADMIN.terbuka() then return false end
  if BANK and BANK.terbuka and BANK.terbuka() then return false end
  if BENSIN and BENSIN.terbuka() then return false end
  if OPLAS and OPLAS.terbuka() then return false end
  if NARKOBA and NARKOBA.terbuka() then return false end
  if LUCKY_MENU and LUCKY_MENU.terbuka and LUCKY_MENU.terbuka() then return false end
  return true
end

local function pilih(daftar, baru)
  if baru == sel then return end
  sel = baru
  jumlahBeri = minJumlah(daftar[sel])
end

---------------------------------------------------------------- geledah (polisi melihat inventory warga)
-- polisi -> warga : "geledah <seq>"
-- warga -> polisi : "geledah_isi <seq> <bagian> <jumlahBagian> kode.n,kode.n"  (relay membatasi 80 karakter per pesan)

-- dipanggil job.lua di HP/PS4 warga yang digeledah
local gldDiberitahu = nil
function INVENTORY.digeledah(seq, dari)
  seq = math.tointeger(tonumber(seq))
  if not (seq and dari and aktif()) then return end
  local barang = {}
  for _, it in ipairs(isi()) do
    local kode = it.kode
    if it.jenis == "senjata" then kode = "wp_" .. kode:lower():gsub("^weapon_", "") end
    local n = math.floor(it.jml or 0)
    if it.jenis ~= "uang" or n > 0 then barang[#barang + 1] = kode .. "." .. n end
  end
  local bagian, s = {}, ""
  for _, b in ipairs(barang) do
    if s ~= "" and #s + #b + 1 > 50 then bagian[#bagian + 1] = s; s = "" end
    s = s == "" and b or (s .. "," .. b)
  end
  bagian[#bagian + 1] = s == "" and "-" or s
  for i, p in ipairs(bagian) do
    ROLEPLAY.kirimJob(string.format("geledah_isi %d %d %d %s", seq, i, #bagian, p), dari)
  end
  local tanda = dari .. seq
  if gldDiberitahu ~= tanda then gldDiberitahu = tanda; notif("kamu digeledah polisi") end
end

local function susunGeledah(bagian)
  local out = {}
  for k, n in table.concat(bagian, ","):gmatch("([a-z0-9_]+)%.(%d+)") do
    n = tonumber(n)
    local nama = k:match("^wp_(.+)$")
    local w, d = nama and WP[nama], ITEM[k]
    if k == "uang" then out[#out + 1] = { kode = k, nama = "Uang Tunai", jenis = "uang", jml = n }
    elseif w then out[#out + 1] = { kode = w[1], nama = w[2], jenis = "senjata", jml = n }
    elseif d then out[#out + 1] = { kode = k, nama = d.nama, jenis = "makanan", jml = n } end
  end
  return out
end

-- dipanggil job.lua di sisi polisi
function INVENTORY.terimaGeledah(t, dari)
  if not (gld and dari == gld.id and tonumber(t[2]) == gld.seq) then return end
  local i, total = math.tointeger(tonumber(t[3])), math.tointeger(tonumber(t[4]))
  if not (i and total and t[5] and i >= 1 and i <= total and total <= 20) then return end
  gld.bagian[i] = t[5]
  for k = 1, total do if not gld.bagian[k] then return end end
  gld.daftar = susunGeledah(gld.bagian)
  gld.sel = math.max(1, math.min(gld.sel, #gld.daftar))
end

local function mintaGeledah()
  gld.kirimAt, gld.coba = GetGameTimer(), gld.coba + 1
  ROLEPLAY.kirimJob("geledah " .. gld.seq, gld.id)
end

-- dipanggil job.lua (menu Polisi > Interaksi warga > Geledah warga): warga terdekat dalam JARAK_BERI
function INVENTORY.bukaGeledah()
  if terbuka or not aktif() or not bisaBuka() then return false end
  local dekat = pemainDekat()
  if not dekat[1] then notif("dekati warga yang akan digeledah"); return false end
  isiNama(dekat)
  if terbuka then return false end
  toko, bgs = nil, nil
  gldSeq = gldSeq + 1
  gld = { id = dekat[1].id, label = dekat[1].label, seq = gldSeq, sel = 1, baris = 0, bagian = {}, coba = 0, kirimAt = 0 }
  terbuka, sel, bukaAt, barisAwal, cacheAt = true, 1, GetGameTimer(), 0, -10000
  jumlahBeri = minJumlah(daftarItem()[1])
  mintaGeledah()
  return true
end

local function inputGeledah()
  if tekan(TOMBOL_TUTUP) then terbuka = false; return end
  local P = ROLEPLAY.semua and ROLEPLAY.semua()[gld.id]
  local r = P and P.remote
  local x, y, z = N.GET_ENTITY_COORDS(N.PLAYER_PED_ID(), true)
  if not r or (x - r.x) ^ 2 + (y - r.y) ^ 2 + (z - r.z) ^ 2 > 36.0 then      -- lebih dari 6 m
    terbuka = false
    notif("warga sudah menjauh")
    return
  end
  if not gld.daftar then
    if gld.coba < 4 and GetGameTimer() - gld.kirimAt > 1500 then mintaGeledah() end
    return
  end
  local n = #gld.daftar
  if n == 0 then return end
  if tekan(172) and gld.sel - KOL >= 1 then gld.sel = gld.sel - KOL end
  if tekan(173) then gld.sel = math.min(n, gld.sel + KOL) end
  if tekan(174) and gld.sel > 1 then gld.sel = gld.sel - 1 end
  if tekan(175) and gld.sel < n then gld.sel = gld.sel + 1 end
end

-- dipanggil job.lua (Warung Umum). barang = { { kode, nama, harga, lapar, haus }, ... }
-- beli(barang, jumlah) -> true kalau pembelian berhasil (uang dan inventory diurus job.lua)
function INVENTORY.bukaToko(judul, barang, beli)
  if terbuka or not aktif() or not bisaBuka() or type(barang) ~= "table" or #barang < 1 then return false end
  bgs, gld = nil, nil
  toko = { judul = judul or "WARUNG", barang = barang, beli = beli, fokus = "kanan", sel = 1, jml = 1 }
  terbuka, sel, bukaAt, barisAwal, cacheAt = true, 1, GetGameTimer(), 0, -10000
  jumlahBeri = minJumlah(daftarItem()[1])
  return true
end

local function inputToko(daftar)
  INVENTORY.segarToko()
  local t = toko
  local nT = #t.barang
  local n = #daftar
  if tekan(TOMBOL_TUTUP) then terbuka = false; return end
  if t.fokus == "kanan" then
    if tekan(172) and t.sel - KOL >= 1 then t.sel = t.sel - KOL end
    if tekan(173) and (t.sel - 1) // KOL < (nT - 1) // KOL then t.sel = math.min(nT, t.sel + KOL) end
    if tekan(174) then
      if (t.sel - 1) % KOL == 0 then t.fokus = "kiri" else t.sel = t.sel - 1 end
    end
    if tekan(175) and t.sel < nT and t.sel % KOL ~= 0 then t.sel = t.sel + 1 end
    if tekan(TOMBOL_KURANG) then t.jml = math.max(1, t.jml - 1) end
    if tekan(TOMBOL_TAMBAH) then t.jml = math.min(TOKO_MAKS, t.jml + 1) end
    if tekan(TOMBOL_PAKAI) and t.beli then
      t.beli(t.barang[t.sel], t.jml)
      cacheAt = -10000
    end
  else
    local it = daftar[sel]
    if tekan(172) and sel - KOL >= 1 then pilih(daftar, sel - KOL) end
    if tekan(173) then
      if sel + KOL <= n then pilih(daftar, sel + KOL)
      elseif math.floor((n - 1) / KOL) > math.floor((sel - 1) / KOL) then pilih(daftar, n) end
    end
    if tekan(174) and sel > 1 then pilih(daftar, sel - 1) end
    if tekan(175) then
      if sel % KOL == 0 or sel >= n then t.fokus = "kanan" else pilih(daftar, sel + 1) end
    end
    it = daftar[sel]
    if tekan(TOMBOL_KURANG) then jumlahBeri = math.max(minJumlah(it), jumlahBeri - langkahJumlah(it)) end
    if tekan(TOMBOL_TAMBAH) then jumlahBeri = math.min(maksJumlah(it), jumlahBeri + langkahJumlah(it)) end
    jumlahBeri = math.max(minJumlah(it), math.min(maksJumlah(it), jumlahBeri))
    if tekan(TOMBOL_PAKAI) then pakai(it) end
    if tekan(TOMBOL_BERI) then beri(it) end
  end
end

---------------------------------------------------------------- bagasi: aksi + input
local function simpanKeBagasi(it, n)
  local b = bgs
  if it.jenis == "uang" then notif("uang tidak bisa disimpan di bagasi"); return end
  if not b.isi then notif("memuat bagasi..."); return end
  if next(bgsTunda) then notif("tunggu sebentar"); return end
  if it.jenis == "senjata" then
    if not INVENTORY.senjataPribadi(it.kode) then notif("senjata dinas (pinjaman armory)\ntidak bisa disimpan"); return end
    if beratBagasi(b.isi) + BERAT_SENJATA_BAGASI > BAGASI_BERAT_MAKS + 0.0001 then notif("bagasi penuh"); return end
    local nama, peluru = INVENTORY.lepasSenjata(it.kode)       -- lepas dulu; kembali kalau relay menolak
    if nama then kirimOp("s", b.key, "wp_" .. nama, peluru) end
    return
  end
  local d = ITEM[it.kode]
  n = math.min(math.floor(n), stok[it.kode] or 0)
  if not d or n < 1 then return end
  if beratBagasi(b.isi) + d.berat * n > BAGASI_BERAT_MAKS + 0.0001 then notif("bagasi penuh"); return end
  if not INVENTORY.kurang(it.kode, n) then return end          -- keluarkan dari tas dulu; relay yang menentukan diterima / tidak
  kirimOp("s", b.key, it.kode, n)
end

local function ambilDariBagasi(it, n)
  local b = bgs
  if not b.isi then notif("memuat bagasi..."); return end
  if next(bgsTunda) then notif("tunggu sebentar"); return end
  if it.jenis == "senjata" then
    if not INVENTORY.bolehTerimaSenjata(it.pendek) then
      notif("tidak bisa diambil\nsudah punya senjata itu / sudah " .. INVENTORY.maksSenjata() .. " senjata")
      return
    end
    kirimOp("t", b.key, "wp_" .. it.pendek, it.peluru)
    return
  end
  n = math.min(math.floor(n), b.isi[it.kode] or 0)
  if n < 1 then return end
  if not INVENTORY.muat(it.kode, n) then notif("inventory penuh"); return end
  kirimOp("t", b.key, it.kode, n)
end

local function inputBagasi(daftar)
  local b = bgs
  local n = #daftar
  local d = listBagasi(b.isi)
  b.daftar = d
  local nB = #d
  local fokus0, sel0 = b.fokus, (b.fokus == "kanan") and b.sel or sel
  if tekan(TOMBOL_TUTUP) then terbuka = false; return end
  if b.fokus == "kanan" then
    if nB == 0 then b.fokus = "kiri"; return end
    b.sel = math.max(1, math.min(b.sel, nB))
    if tekan(172) and b.sel - KOL >= 1 then b.sel = b.sel - KOL end
    if tekan(173) then
      if b.sel + KOL <= nB then b.sel = b.sel + KOL
      elseif math.floor((nB - 1) / KOL) > math.floor((b.sel - 1) / KOL) then b.sel = nB end
    end
    if tekan(174) then
      if (b.sel - 1) % KOL == 0 then b.fokus = "kiri" else b.sel = b.sel - 1 end
    end
    if tekan(175) and b.sel < nB and b.sel % KOL ~= 0 then b.sel = b.sel + 1 end
    local it = d[b.sel]
    local maks = (it and it.jenis == "makanan") and it.jml or 1
    if tekan(TOMBOL_KURANG) then b.jml = b.jml - 1 end
    if tekan(TOMBOL_TAMBAH) then b.jml = b.jml + 1 end
    b.jml = math.max(1, math.min(maks, b.jml))
    if it and tekan(TOMBOL_PAKAI) then ambilDariBagasi(it, b.jml) end
  else
    if tekan(172) and sel - KOL >= 1 then pilih(daftar, sel - KOL) end
    if tekan(173) then
      if sel + KOL <= n then pilih(daftar, sel + KOL)
      elseif math.floor((n - 1) / KOL) > math.floor((sel - 1) / KOL) then pilih(daftar, n) end
    end
    if tekan(174) and sel > 1 then pilih(daftar, sel - 1) end
    if tekan(175) then
      if (sel % KOL == 0 or sel >= n) then
        if nB > 0 then b.fokus = "kanan"; b.sel = math.max(1, math.min(b.sel, nB)) end
      else pilih(daftar, sel + 1) end
    end
    local it = daftar[sel]
    local maks = (it and it.jenis == "makanan") and it.jml or 1
    if tekan(TOMBOL_KURANG) then b.jml = b.jml - 1 end
    if tekan(TOMBOL_TAMBAH) then b.jml = b.jml + 1 end
    b.jml = math.max(1, math.min(maks, b.jml))
    if it and tekan(TOMBOL_PAKAI) then simpanKeBagasi(it, b.jml) end
  end
  local sel1 = (b.fokus == "kanan") and b.sel or sel
  if fokus0 ~= b.fokus or sel0 ~= sel1 then b.jml = 1 end      -- ganti pilihan: jumlah kembali ke 1
  if b.fokus == "kanan" then                                   -- isi bagasi bisa berkurang karena pemain lain
    local it = d[b.sel]
    b.jml = math.max(1, math.min((it and it.jenis == "makanan") and it.jml or 1, b.jml))
  end
end

-- dipanggil lucky_menu.lua (tombol Bagasi). key = "<model>-<PLAT>" (lihat lucky_menu.lua), teksPlat = tampilan plat.
-- Mengembalikan true kalau terbuka. Penutupan pintu bagasi diurus pemanggil (menunggu INVENTORY.terbuka() jadi false).
function INVENTORY.bukaBagasi(key, teksPlat)
  if terbuka or not aktif() or not bisaBuka() or type(key) ~= "string" then return false end
  toko, gld = nil, nil
  local now = GetGameTimer()
  bgs = { key = key, platTeks = teksPlat or key, fokus = "kiri", sel = 1, jml = 1, baris = 0, daftar = {}, isi = nil, mulai = now, pollAt = now }
  terbuka, sel, bukaAt, barisAwal, cacheAt = true, 1, now, 0, -10000
  local daftar = daftarItem()
  for i, it in ipairs(daftar) do                      -- mulai di barang pertama yang bisa disimpan (bukan uang)
    if it.jenis ~= "uang" then sel = i; break end
  end
  jumlahBeri = minJumlah(daftar[sel])
  kirimBagasi(string.format("v %s %d", key, seqBagasi()))
  return true
end

CreateThread(function()
  local dimuat = false
  while true do
    local ok, err = pcall(function()
    if aktif() then
      prosesBagasi()
      if not dimuat then                                   -- sekali per sesi: muat dari database PC
        dimuat = true
        stok = {}
        local awal = ROLEPLAY.invAwal and ROLEPLAY.invAwal()
        if awal then for kode, n in pairs(awal) do if ITEM[kode] and n > 0 then stok[kode] = n end end end
        local jenis = 0
        for _ in pairs(stok) do jenis = jenis + 1 end
        INVENTORY.sudahDimuat = true
        log("inventory: dimuat " .. jenis .. " jenis item")
      end
      if not terbuka then
        toko, gld = nil, nil
        if bgs then                                        -- bagasi ditutup: beri tahu relay (berhenti mendorong pembaruan)
          kirimBagasi(string.format("c %s %d", bgs.key, seqBagasi()))
          bgs = nil
        end
        if tahan(TOMBOL_MOD) and tekan(TOMBOL_BUKA) and bisaBuka() then
          terbuka, sel, bukaAt, barisAwal, cacheAt = true, 1, GetGameTimer(), 0, -10000
          jumlahBeri = minJumlah(daftarItem()[1])
        end
      else
        N.DISABLE_ALL_CONTROL_ACTIONS(0)
        if bgs and GetGameTimer() - bgs.pollAt >= BAGASI_POLL_MS then      -- segarkan isi + tanda "masih membuka"
          bgs.pollAt = GetGameTimer()
          kirimBagasi(string.format("v %s %d", bgs.key, seqBagasi()))
        end
        local daftar = daftarItem()
        if sel > #daftar then sel = #daftar end
        if sel < 1 then sel = 1 end
        gambar(daftar)
        if sekarat() then terbuka = false
        elseif GetGameTimer() - bukaAt > 250 then          -- abaikan tekanan yang sama dengan yang membuka
          if toko then inputToko(daftar) elseif bgs then inputBagasi(daftar) elseif gld then inputGeledah() else
          local it = daftar[sel]
          local n = #daftar
          if tekan(TOMBOL_TUTUP) then terbuka = false
          else
            if tekan(172) and sel - KOL >= 1 then pilih(daftar, sel - KOL) end
            if tekan(173) then
              if sel + KOL <= n then pilih(daftar, sel + KOL)
              elseif math.floor((n - 1) / KOL) > math.floor((sel - 1) / KOL) then pilih(daftar, n) end
            end
            if tekan(174) and sel > 1 then pilih(daftar, sel - 1) end
            if tekan(175) and sel < n then pilih(daftar, sel + 1) end
            it = daftar[sel]
            if tekan(TOMBOL_KURANG) then jumlahBeri = math.max(minJumlah(it), jumlahBeri - langkahJumlah(it)) end
            if tekan(TOMBOL_TAMBAH) then jumlahBeri = math.min(maksJumlah(it), jumlahBeri + langkahJumlah(it)) end
            jumlahBeri = math.max(minJumlah(it), math.min(maksJumlah(it), jumlahBeri))
            if tekan(TOMBOL_PAKAI) then pakai(it) end
            if tekan(TOMBOL_BERI) then beri(it) end
            if it and tekan(TOMBOL_BUANG) and JATUHAN then JATUHAN.buang(it, jumlahBeri) end
          end
          end
        end
      end
    else
      dimuat, terbuka, toko, bgs, gld = false, false, nil, nil, nil
      stok = {}
      bgsTunda = {}
    end
    end)
    if not ok then terbuka = false; log("roleplay: error inventory: " .. tostring(err)) end
    Wait(0)
  end
end)

-- dipanggil lucky_menu.lua (roda R3, "inventoryhud"): buka inventory pribadi tanpa L1 + D-pad bawah
function INVENTORY.buka()
  if terbuka or not aktif() or not bisaBuka() then return false end
  toko, bgs, gld = nil, nil, nil
  terbuka, sel, bukaAt, barisAwal, cacheAt = true, 1, GetGameTimer(), 0, -10000
  jumlahBeri = minJumlah(daftarItem()[1])
  return true
end

---------------------------------------------------------------- senjata: maksimal 3, tersimpan di database PC
-- Daftar senjata yang dibawa (dengan sisa peluru) disimpan lewat ROLEPLAY.simpanSenjata dan dipulihkan tiap masuk Roleplay.
-- Format di database: baris "wp_<nama tanpa weapon_>=<peluru>", mis. wp_pistol=120.
-- Batas MAKS_SENJATA senjata sekaligus: senjata ke-4 dan seterusnya (yang paling baru diambil) otomatis dilepas.
-- Perlengkapan armory polisi (ARSENAL di job.lua) TIDAK dihitung dan TIDAK disimpan selama duty polisi menyala,
-- karena itu pinjaman dinas, bukan milik pribadi.
local MAKS_SENJATA = 3
local PENDEK, DARI_PENDEK, NAMA_TAMPIL = {}, {}, {}
for i, d in ipairs(SENJATA) do
  PENDEK[i] = (d[1]:lower():gsub("^weapon_", ""))
  DARI_PENDEK[PENDEK[i]] = i
  NAMA_TAMPIL[PENDEK[i]] = d[2]
end
local PINJAMAN_DUTY = { stungun = true, nightstick = true, flashlight = true, combatpistol = true,
                        pumpshotgun = true, smg = true, carbinerifle = true }
local SENJATA_CEK_MS, SENJATA_PELURU_MS, SENJATA_ULANG_MS = 1000, 5000, 30000

local function onDuty() return JOB ~= nil and JOB.duty ~= nil and ya(JOB.duty()) and JOB.job() == 1 end   -- pinjaman dinas hanya polisi

-- { nama pendek = peluru } semua senjata milik pribadi yang dikenali (pinjaman duty tidak ikut)
local function senjataDiBadan(ped)
  local t, duty = {}, onDuty()
  for i = 1, #SENJATA do
    local nama, h = PENDEK[i], HASH_SENJATA[i]
    if not (duty and PINJAMAN_DUTY[nama]) and ya(N.HAS_PED_GOT_WEAPON(ped, h, false)) then
      t[nama] = math.max(0, math.min(9999, math.floor(tonumber(N.GET_AMMO_IN_PED_WEAPON(ped, h)) or 0)))
    end
  end
  return t
end

local function samaSet(a, b, denganPeluru)
  for k, v in pairs(a) do if b[k] == nil or (denganPeluru and b[k] ~= v) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

local function urut(t)                       -- nama-nama dalam t, terurut abjad (hasil deterministik)
  local k = {}
  for nama in pairs(t) do k[#k + 1] = nama end
  table.sort(k)
  return k
end

CreateThread(function()
  local fase, mulaiAt, coba, terakhir, kirimAt, peluruAt = 0, 0, 0, nil, 0, 0
  local urutan = {}                          -- nama senjata menurut urutan diambil (yang terbaru paling belakang)
  -- fase 0 = menunggu karakter siap, 1 = memulihkan dari database, 2 = memantau dan menyimpan
  while true do
    if aktif() and ROLEPLAY.siap and ROLEPLAY.siap() and not sekarat() then
      local now = GetGameTimer()
      local ped = N.PLAYER_PED_ID()
      if fase == 0 then fase, mulaiAt, coba, urutan = 1, now, 0, {} end
      if fase == 1 then
        if now - mulaiAt >= 1500 + coba * 1000 then
          local awal = ROLEPLAY.senjataAwal and ROLEPLAY.senjataAwal() or {}
          local kurang, total = 0, 0
          for _, nama in ipairs(urut(awal)) do
            local i = DARI_PENDEK[nama]
            if i and total < MAKS_SENJATA then
              total = total + 1
              if not ya(N.HAS_PED_GOT_WEAPON(ped, HASH_SENJATA[i], false)) then
                N.GIVE_WEAPON_TO_PED(ped, HASH_SENJATA[i], awal[nama], false, false)
                N.SET_PED_AMMO(ped, HASH_SENJATA[i], awal[nama])
                kurang = kurang + 1
              end
            end
          end
          coba = coba + 1
          if kurang == 0 or coba >= 3 then
            log("senjata: dipulihkan " .. total .. " senjata dari database (percobaan " .. coba .. ")")
            fase, kirimAt, peluruAt = 2, now, now
            terakhir = senjataDiBadan(ped)
            urutan = urut(terakhir)
          end
        end
      elseif fase == 2 then
        local sekarang = senjataDiBadan(ped)
        -- perbarui urutan: yang hilang dibuang, yang baru ditaruh di belakang
        local baru = {}
        for _, nama in ipairs(urutan) do if sekarang[nama] ~= nil then baru[#baru + 1] = nama end end
        local ada = {}
        for _, nama in ipairs(baru) do ada[nama] = true end
        for _, nama in ipairs(urut(sekarang)) do if not ada[nama] then baru[#baru + 1] = nama end end
        urutan = baru
        -- kelebihan: lepas yang paling baru diambil
        if #urutan > MAKS_SENJATA then
          for idx = #urutan, MAKS_SENJATA + 1, -1 do
            local nama = urutan[idx]
            N.REMOVE_WEAPON_FROM_PED(ped, HASH_SENJATA[DARI_PENDEK[nama]])
            sekarang[nama] = nil
            urutan[idx] = nil
            notif("maksimal " .. MAKS_SENJATA .. " senjata\n" .. (NAMA_TAMPIL[nama] or nama) .. " dilepas")
          end
        end
        local ubah = not samaSet(sekarang, terakhir or {}, false)
        local ubahPeluru = not ubah and not samaSet(sekarang, terakhir or {}, true) and now - peluruAt >= SENJATA_PELURU_MS
        if ubah or ubahPeluru or now - kirimAt >= SENJATA_ULANG_MS then
          terakhir, kirimAt, peluruAt = sekarang, now, now
          if ROLEPLAY.simpanSenjata then ROLEPLAY.simpanSenjata(sekarang) end
        end
      end
    else
      fase, terakhir = 0, nil
    end
    Wait(SENJATA_CEK_MS)
  end
end)

-- Dipakai job.lua / jisung_admin.lua SEBELUM memberi senjata: false kalau sudah membawa MAKS_SENJATA senjata lain.
-- Senjata yang sudah dimiliki (hanya tambah peluru) dan pinjaman armory polisi saat duty selalu boleh.
-- dipakai jisung_admin.lua (menu admin: Beri item). Daftar semua item yang bisa disimpan: { {kode=, nama=}, ... } urut nama.
function INVENTORY.katalog()
  local t = {}
  for _, it in ipairs(DAFTAR) do t[#t + 1] = { kode = it.kode, nama = it.nama } end
  table.sort(t, function(a, b) return a.nama:upper() < b.nama:upper() end)
  return t
end

-- admin memberi item ke diri sendiri (menu) atau ke pemain ini (perintah "giveitem"). true kalau masuk; berat maksimal tetap berlaku.
function INVENTORY.beriAdmin(kode, n, siapa)
  n = math.floor(tonumber(n) or 0)
  local it = ITEM[kode]
  if not it or n < 1 or n > 99 then return false end
  if INVENTORY.tambah(kode, n) then
    notif((siapa or "admin") .. " memberimu " .. it.nama .. " x" .. n)
    return true
  end
  notif("inventory penuh, " .. it.nama .. " x" .. n .. " tidak masuk")
  return false
end

-- dipakai roleplay.lua saat model pemain dibuat ulang (SET_PLAYER_MODEL melepas semua senjata): catat lalu kembalikan.
function INVENTORY.catatSenjata()
  local t, ped = {}, N.PLAYER_PED_ID()
  for i = 1, #SENJATA do
    local h = HASH_SENJATA[i]
    if ya(N.HAS_PED_GOT_WEAPON(ped, h, false)) then
      t[#t + 1] = { h, math.max(0, math.floor(tonumber(N.GET_AMMO_IN_PED_WEAPON(ped, h)) or 0)) }
    end
  end
  return t
end
function INVENTORY.kembalikanSenjata(t)
  local ped = N.PLAYER_PED_ID()
  for _, w in ipairs(t or {}) do N.GIVE_WEAPON_TO_PED(ped, w[1], w[2], false, false) end
end

function INVENTORY.bisaBawaSenjata(kode)
  local nama = (tostring(kode):lower():gsub("^weapon_", ""))
  if onDuty() and PINJAMAN_DUTY[nama] then return true end
  if not DARI_PENDEK[nama] then return true end             -- senjata di luar daftar tidak dibatasi (tidak bisa dihitung)
  local t = senjataDiBadan(N.PLAYER_PED_ID())
  if t[nama] ~= nil then return true end
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  return n < MAKS_SENJATA
end
function INVENTORY.maksSenjata() return MAKS_SENJATA end

---------------------------------------------------------------- memberi senjata ke pemain lain (R1 di slot senjata)
-- Paket "J" ke penerima: "inv wp_<nama> <peluru>" (nama = nama senjata tanpa weapon_, mis. wp_pistol). Penerima membalas
-- "inv_ok wp_<nama> <peluru>" atau "inv_penuh wp_<nama> <peluru>" (senjata dikembalikan ke pemberi). relay.py tidak perlu diubah.
local function namaSenjata(kode) return (tostring(kode):lower():gsub("^weapon_", "")) end

-- false untuk senjata pinjaman armory polisi (saat duty) dan senjata di luar daftar
function INVENTORY.senjataPribadi(kode)
  local nama = namaSenjata(kode)
  if onDuty() and PINJAMAN_DUTY[nama] then return false end
  return DARI_PENDEK[nama] ~= nil
end

local function kembalikanSenjata(i, peluru)
  local ped, h = N.PLAYER_PED_ID(), HASH_SENJATA[i]
  local punya = ya(N.HAS_PED_GOT_WEAPON(ped, h, false))
  N.GIVE_WEAPON_TO_PED(ped, h, peluru, false, false)
  if not punya then N.SET_PED_AMMO(ped, h, peluru) end
  cacheAt = -10000
end

-- boleh menerima (dari pemain lain / bagasi): belum punya senjata itu dan masih ada tempat
function INVENTORY.bolehTerimaSenjata(nama)
  local i = DARI_PENDEK[nama]
  if not i or ya(N.HAS_PED_GOT_WEAPON(N.PLAYER_PED_ID(), HASH_SENJATA[i], false)) then return false end
  return INVENTORY.bisaBawaSenjata(nama)
end

-- lepas senjata pribadi dari badan; hasil: nama pendek, peluru (nil kalau tidak bisa)
function INVENTORY.lepasSenjata(kode)
  local nama = namaSenjata(kode)
  local i = DARI_PENDEK[nama]
  if not i or not INVENTORY.senjataPribadi(kode) then return nil end
  local ped, h = N.PLAYER_PED_ID(), HASH_SENJATA[i]
  if not ya(N.HAS_PED_GOT_WEAPON(ped, h, false)) then notif("senjata sudah tidak ada"); return nil end
  local peluru = math.max(0, math.min(9999, math.floor(tonumber(N.GET_AMMO_IN_PED_WEAPON(ped, h)) or 0)))
  N.REMOVE_WEAPON_FROM_PED(ped, h)
  if ROLEPLAY.simpanSenjata then ROLEPLAY.simpanSenjata(senjataDiBadan(ped)) end   -- simpan SEKARANG, jangan tunggu cek berkala
  cacheAt = -10000
  return nama, peluru
end

-- admin (perintah "hapusinv"): "semua", "inv_<kode>", atau "wp_<nama>"
function INVENTORY.hapusAdmin(apa)
  local semua = apa == "semua"
  local item, senjata = apa:match("^inv_([a-z0-9]+)$"), apa:match("^wp_([a-z0-9_]+)$")
  if semua or item then
    for kode in pairs(stok) do
      if semua or kode == item then stok[kode] = nil end
    end
    simpan()
  end
  if semua or senjata then
    local ped = N.PLAYER_PED_ID()
    for i = 1, #SENJATA do
      if semua or PENDEK[i] == senjata then N.REMOVE_WEAPON_FROM_PED(ped, HASH_SENJATA[i]) end
    end
    if ROLEPLAY.simpanSenjata then ROLEPLAY.simpanSenjata(senjataDiBadan(ped)) end
  end
  cacheAt = -10000
end

function INVENTORY.pasangSenjata(nama, peluru)
  local i = DARI_PENDEK[nama]
  if i then kembalikanSenjata(i, peluru) end
end

-- pemberi: senjata dilepas dari badan dan dikirim ke target ({id=, label=}). true kalau terkirim.
function INVENTORY.serahSenjata(it, target)
  local i = DARI_PENDEK[namaSenjata(it.kode)]
  if not i or not INVENTORY.senjataPribadi(it.kode) then return false end
  local ped, h = N.PLAYER_PED_ID(), HASH_SENJATA[i]
  if not ya(N.HAS_PED_GOT_WEAPON(ped, h, false)) then notif("senjata sudah tidak ada"); return false end
  local peluru = math.max(0, math.min(9999, math.floor(tonumber(N.GET_AMMO_IN_PED_WEAPON(ped, h)) or 0)))
  N.REMOVE_WEAPON_FROM_PED(ped, h)
  ROLEPLAY.kirimJob("inv wp_" .. PENDEK[i] .. " " .. peluru, target.id)
  notif("kamu memberi " .. NAMA_TAMPIL[PENDEK[i]] .. "\nke " .. target.label)
  cacheAt = -10000
  return true
end

-- penerima
function INVENTORY.terimaSenjata(nama, n, dari, siapa)
  local i = DARI_PENDEK[nama]
  if not i then return end
  local peluru = math.max(0, math.min(9999, math.floor(tonumber(n) or 0)))
  local tampil = NAMA_TAMPIL[nama] or nama
  if sekarat() or not (ROLEPLAY.siap and ROLEPLAY.siap()) or not INVENTORY.bolehTerimaSenjata(nama) then
    notif("sudah punya senjata itu / sudah " .. MAKS_SENJATA .. " senjata\n" .. tampil .. " ditolak")
    ROLEPLAY.kirimJob("inv_penuh wp_" .. nama .. " " .. peluru)
    return
  end
  kembalikanSenjata(i, peluru)
  notif(siapa .. " memberimu " .. tampil)
  animasiTerima(dari)
  ROLEPLAY.kirimJob("inv_ok wp_" .. nama .. " " .. peluru)
end

-- pemberi: balasan penerima
function INVENTORY.balasanSenjata(jenis, nama, n, dari, siapa)
  local i = DARI_PENDEK[nama]
  if not i then return end
  local tampil = NAMA_TAMPIL[nama] or nama
  if jenis == "inv_penuh" then
    kembalikanSenjata(i, math.max(0, math.min(9999, n)))           -- penerima menolak: senjata kembali
    notif(siapa .. " tidak bisa membawa " .. tampil .. "\nsenjata dikembalikan")
  else
    notif(siapa .. " menerima " .. tampil)
  end
end
