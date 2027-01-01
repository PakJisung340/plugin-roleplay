-- phone.lua: port gksphone (FiveM, NUI/HTML) untuk PS4. PS4 tidak punya NUI, jadi ponsel digambar dengan DRAW_SPRITE (ikon, bentuk
-- bulat, wallpaper dari texture dictionary "phone_ui" dan "phone_bg", dibuat tools/buat_tekstur_phone.py) + DRAW_RECT + teks game.
-- Tekstur dibuat tools/buat_tekstur_phone.py (anti-alias, halus) -> YTD -> paket unduhan/phone/dlc.rpf.
-- Selama dictionary belum termuat, ikon dan bentuk memakai kotak warna biasa; ponsel tetap bisa dipakai.
--
-- Buka  : D-pad ATAS (kapan saja di luar menu lain) atau pakai item "ponsel" dari inventory (KOTAK). Tidak lewat menu roda lagi.
--         Dari skrip lain: PHONE.buka()
-- Tombol: D-pad / stik = pilih, X = pilih, O = kembali (di layar utama = tutup), L1 / R1 = loncat satu halaman daftar,
--         Segitiga = sembunyikan ponsel (telepon tetap jalan), L1 + O (ponsel tertutup, sedang telepon) = tutup telepon.
-- Telepon: suara memakai push-to-talk bawaan plugin (tahan tombol bicara); relay meneruskan suara ke lawan bicara berapa pun jaraknya.
-- Aplikasi: Telepon, Kontak, Pesan (SMS), Bank, Twitter, Yellow Pages (iklan), Kalkulator, GPS, Setelan, KAMERA, GALERI, LAYANAN.
-- Layanan: job whitelist punya nomor telepon: 911 Polisi, 912 Medis, 913 Mechanic, 914 Taxi, 915 Pedagang (sama dengan phone_server.NOMOR_JOB).
--          X = telepon suara: semua anggota job itu yang sedang duty berdering, yang pertama menjawab tersambung (bisa juga diketik di keypad).
--          Kotak = kirim lokasi (paket job "layanan", ditangani job.lua): mereka dapat waypoint + blip, kamu diberi tahu saat ada yang menerima.
-- Animasi: ponsel naik dari bawah saat dibuka; karakter mengeluarkan ponsel (animasi + prop) saat membuka, menempelkan ke telinga saat telepon tersambung.
-- Kamera : kamera script (POV ponsel), layar penuh, sudut pandang dari ponsel; belakang / selfie, 7 filter, X jepret.
--          PS4 tidak punya cara membaca piksel layar, jadi yang tersimpan di server adalah CATATAN foto (filter, jam, lokasi, selfie).
-- Galeri : daftar foto + tampilan besar. Kalau server sudah punya tekstur fotonya (texture dictionary "phone_foto", nama tekstur f<id>,
--          dibuat tools/foto_ke_dds.py -> YTD -> paket unduhan/foto/dlc.rpf) gambarnya dipakai; kalau belum, kartu foto berisi data catatan.
-- Tukar nomor: Kontak > "Bagikan nomorku" mengirim nomormu ke pemain terdekat (paket job "nomor", diteruskan relay apa adanya).
--              Penerima mendapat notifikasi, lalu Kontak > "Nomor dibagikan" untuk menyimpan (atau simpan + balas nomornya).
-- Semua data (nomor, kontak, SMS, Twitter, Iklan, wallpaper) disimpan di server: phone.json (relay.py + phone_server.py), paket "H".
--
-- Skrip lain: PHONE.buka(), PHONE.tutup(), PHONE.terbuka(), PHONE.terima(isi) (dipanggil roleplay.lua untuk paket "H"),
--             PHONE.nomor() (nomor ponsel sendiri, nil sebelum sinkron)

local N = Native
local floor = math.floor
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local blokirSampai = 0
local function tekan(c) if GetGameTimer() < blokirSampai then return false end return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function tahan(c) return ya(N.IS_DISABLED_CONTROL_PRESSED(0, c)) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end

---------------------------------------------------------------- pengaturan
local PERLU_PONSEL = true       -- true: ponsel hanya bisa dibuka kalau punya item "ponsel" di inventory (false = semua pemain boleh)
local BUKA_PANAH = true         -- true: D-pad ATAS membuka ponsel (menu roda tidak lagi punya tombol Ponsel)
local MAKS_FOTO = 30            -- sama dengan phone_server.MAKS_FOTO
local POS_X, POS_Y = 0.80, 0.52 -- pusat ponsel di layar (0..1)
local TINGGI = 0.80             -- tinggi ponsel (bagian tinggi layar)
local WALLPAPER_JUMLAH = 6      -- sama dengan tools/buat_tekstur_phone.py dan relay (phone_server.WALLPAPER_JUMLAH)
local SINKRON_ULANG_MS = 30000  -- sinkron ulang penuh saat ponsel terbuka kalau data lebih tua dari ini
local TEKS_K, TEKS_LH, FONT = 0.21, 0.105, 4   -- kalibrasi teks (sama dengan bank.lua dan hud.lua)
local ANIM_HP = true            -- true: karakter memegang ponsel (animasi + prop) saat ponsel dibuka / telepon tersambung
local SLIDE_MS = 260            -- lama animasi ponsel naik dari bawah saat dibuka (ms); 0 = langsung muncul
local LAYANAN_JEDA_MS = 45000   -- jeda antar panggilan layanan (cegah spam)
local KODE_BANGUN = 1           -- naikkan kalau ingin memaksa tampilan lama (tidak dipakai)

-- lokasi GPS (x, y)
local LOKASI = {
  { "Bank Fleeca (Legion)", 149.9, -1040.5 }, { "Pacific Standard Bank", 247.0, 225.0 },
  { "Kantor Polisi", 428.2, -981.5 }, { "Rumah Sakit Pillbox", 298.6, -584.4 },
  { "Dealer Mobil", -33.0, -1102.0 }, { "Bandara LSIA", -1037.7, -2737.8 },
}

---------------------------------------------------------------- tekstur
local DICT = { phone_ui = { tCek = -10000, tMinta = -10000, versi = -1 }, phone_bg = { tCek = -10000, tMinta = -10000, versi = -1 },
                phone_foto = { tCek = -10000, tMinta = -10000, versi = -1 } }

-- true kalau dictionary termuat. Tidak menunggu (aman tiap frame). Diminta ulang tiap 3 detik / saat ada DLC baru; cek ulang tiap 100 ms
-- karena game bisa membuangnya dari memori (sprite lalu menjadi kotak putih).
local function dictSiap(nama)
  local s, now = DICT[nama], GetGameTimer()
  if s.siap then
    if now - (s.tVerif or 0) < 100 then return true end
    s.tVerif = now
    if ya(N.HAS_STREAMED_TEXTURE_DICT_LOADED(nama)) then return true end
    s.siap, s.tMinta = false, now
    N.REQUEST_STREAMED_TEXTURE_DICT(nama, false)
    return false
  end
  if now - s.tCek < 250 then return false end
  s.tCek = now
  local vd = UNDUH_DLC and UNDUH_DLC.versi or 0
  if now - s.tMinta >= 3000 or vd ~= s.versi then
    s.tMinta, s.versi = now, vd
    N.REQUEST_STREAMED_TEXTURE_DICT(nama, false)
  end
  if ya(N.HAS_STREAMED_TEXTURE_DICT_LOADED(nama)) then s.siap, s.tVerif = true, now end
  return s.siap == true
end

---------------------------------------------------------------- data
PHONE = {}
local data = { nomor = nil, bg = 1, kontak = {}, pesan = {}, twitter = {}, yellow = {}, dark = {}, foto = {}, sinkronAt = -100000 }
local ui = nil              -- { layar, sel, off, riwayat = {}, ... } kalau ponsel terbuka
local panggil = nil         -- { status = "ring"|"on", arah = "masuk"|"keluar", nomor, nama, mulai }
local pesawat = false
local senyap = false
local sedangMengetik = false
local tSinkronAwal = 0
local DERING_KELUAR_MS = 30000   -- tidak diangkat selama ini: telepon diputus
local DERING_MASUK_MS = 35000    -- cadangan di sisi penerima kalau kabar putus dari server hilang
local soundDering = nil
local masukNomor = {}     -- nomor yang dibagikan pemain lain, belum disimpan: { nomor, nama, dari }

local function lapor(teks, tipe)
  if NOTIF and NOTIF.kirim then NOTIF.kirim(teks, tipe or "info") end
end

local function kirim(p)
  if ROLEPLAY and ROLEPLAY.kirimPonsel then ROLEPLAY.kirimPonsel(p) end
end

local function bersih(s, maks)
  s = tostring(s or "")
  s = s:gsub("[|~]", ""):gsub("[^\32-\123]", ""):gsub("%s+", " ")
  s = s:gsub("^ ", ""):gsub(" $", "")
  return s:sub(1, maks or 90)
end

local function namaKontak(nomor)
  for _, k in ipairs(data.kontak) do if k.nomor == nomor then return k.nama end end
  return nomor
end

local function posisi()
  local a, b, c = N.GET_ENTITY_COORDS(N.PLAYER_PED_ID(), true)
  if type(a) == "table" then return tonumber(a.x or a[1]) or 0, tonumber(a.y or a[2]) or 0, tonumber(a.z or a[3]) or 0 end
  return tonumber(a) or 0, tonumber(b) or 0, tonumber(c) or 0
end

---------------------------------------------------------------- berbagi lokasi
-- Pesan lokasi = SMS "@LOK <lid> <x> <y> <live 0/1>"; posisi live datang lewat baris "L" (phone_server.py).
local LOK = { live = {}, tanda = {}, buf = native.alloc(4) }   -- live[lid] = { x, y, sampai, tUpdate, arah, lawan }; tanda[nomor] = blip

function LOK.baca(teks)
  local lid, x, y, lv = tostring(teks):match("^@LOK (%d+) (%-?%d+) (%-?%d+) ([01])$")
  if not lid then return nil end
  local l = LOK.live[tonumber(lid)]
  return { x = l and l.x or tonumber(x), y = l and l.y or tonumber(y), live = lv == "1", aktif = l }
end

function LOK.ringkas(teks)
  local p = LOK.baca(teks)
  if not p then return teks end
  return p.live and "Lokasi live" or "Lokasi"
end

function LOK.jarak(p)
  local x, y = posisi()
  local d = math.sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2)
  if d >= 1000 then return string.format("%.1f km dari kamu", d / 1000) end
  return floor(d) .. " m dari kamu"
end

-- satu blip per pengirim, di lokasi TERAKHIR-nya; tetap ada sesudah live selesai
function LOK.hapusTanda(nomor)
  local b = LOK.tanda[nomor]
  if not b then return end
  BLIP_AMAN[b] = nil
  if ya(N.DOES_BLIP_EXIST(b)) then
    native.poke(LOK.buf, "i32", b)                 -- REMOVE_BLIP menerima pointer, bukan handle
    N.REMOVE_BLIP(LOK.buf)
  end
  LOK.tanda[nomor] = nil
end

function LOK.tandai(nomor, x, y)
  local b = LOK.tanda[nomor]
  if b and ya(N.DOES_BLIP_EXIST(b)) then
    N.SET_BLIP_COORDS(b, x + 0.0, y + 0.0, 0.0)
    return
  end
  if b then BLIP_AMAN[b] = nil end
  b = N.ADD_BLIP_FOR_COORD(x + 0.0, y + 0.0, 0.0)
  N.SET_BLIP_SPRITE(b, 1)
  N.SET_BLIP_COLOUR(b, 3)
  N.SET_BLIP_AS_SHORT_RANGE(b, false)
  N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME("Lokasi " .. namaKontak(nomor))
  N.END_TEXT_COMMAND_SET_BLIP_NAME(b)
  BLIP_AMAN[b] = true
  LOK.tanda[nomor] = b
end

-- live selesai: titik terakhir disimpan di pesan obrolannya
function LOK.selesai(lid, x, y)
  for _, p in ipairs(data.pesan) do
    if p.teks:match("^@LOK " .. lid .. " ") then p.teks = string.format("@LOK %d %d %d 1", lid, x, y) end
  end
  LOK.live[lid] = nil
end

function LOK.update(v)
  local lid, x, y, sisa, arah, lawan = v:match("^(%d+)|(%-?%d+)|(%-?%d+)|(%d+)|([io])|(%d+)$")
  if not lid then return end
  lid, x, y, sisa = tonumber(lid), tonumber(x), tonumber(y), tonumber(sisa)
  if sisa <= 0 then
    LOK.selesai(lid, x, y)
    if arah == "i" and LOK.tanda[lawan] then LOK.tandai(lawan, x, y) end
    return
  end
  local l = LOK.live[lid] or {}
  LOK.live[lid] = l
  local now = GetGameTimer()
  l.x, l.y, l.arah, l.lawan, l.sampai, l.tUpdate = x, y, arah, lawan, now + sisa * 1000, now
  if arah == "i" then LOK.tandai(lawan, x, y) end
end

-- live tanpa paket penutup (relay restart) berakhir di titik terakhir; keluar roleplay: semua tanda dibuang
function LOK.periksa()
  local now = GetGameTimer()
  for lid, l in pairs(LOK.live) do
    if now >= l.sampai or now - l.tUpdate > 20000 then LOK.selesai(lid, l.x, l.y) end
  end
  if not aktif() then
    for nomor in pairs(LOK.tanda) do LOK.hapusTanda(nomor) end
  end
end

local function uang(n) return "$" .. tostring(floor(n or 0)) end

local function belumDibaca()
  local n = 0
  for _, p in ipairs(data.pesan) do if p.arah == "i" and not p.baca then n = n + 1 end end
  return n
end

local function bunyi(nama, set)
  if senyap then return end
  N.PLAY_SOUND_FRONTEND(-1, nama, set or "Phone_SoundSet_Default", true)
end

local function stopDering()
  if not soundDering then return end
  N.STOP_SOUND(soundDering)
  N.RELEASE_SOUND_ID(soundDering)
  soundDering = nil
end

-- nada dering pakai sound ID sendiri supaya bisa dihentikan (bunyi() dengan ID -1 tidak bisa di-stop)
local function bunyiDering(nama)
  stopDering()
  if senyap then return end
  if log then log("telp: dering 1 " .. nama) end
  soundDering = N.GET_SOUND_ID()
  N.PLAY_SOUND_FRONTEND(soundDering, nama, "Phone_SoundSet_Default", true)
  if log then log("telp: dering 2 ok") end
end

---------------------------------------------------------------- tata letak (satuan "pp": badan ponsel 470 x 900, layar 430 x 860)
local ASPECT = 16 / 9
local SK = TINGGI / 900                     -- tinggi layar per pp
local CX, CY = POS_X, POS_Y
local SX0, SY0 = 0, 0                       -- pojok kiri-atas LAYAR (koordinat layar 0..1)
local SYB = 0                               -- SY0 dasar (SY0 sendiri bergeser saat animasi buka)
local lebarCache = {}

local function hitungLayout()
  local a = tonumber(N.GET_SCREEN_ASPECT_RATIO())
  if a and a > 1.0 and a < 4.0 then ASPECT = a end
  SK = TINGGI / 900
  SX0 = CX - 215 * SK / ASPECT
  SY0 = CY - 430 * SK
  SYB = SY0
  lebarCache = {}
end

local function nx(pp) return pp * SK / ASPECT end
local function ny(pp) return pp * SK end

local function hex(h) return { (h >> 16) & 255, (h >> 8) & 255, h & 255 } end
local C = {
  putih = hex(0xffffff), hitam = hex(0x000000), bg = hex(0x111114), kartu = hex(0x26262b), pilih = hex(0x3a3a42),
  biru = hex(0x0a84ff), hijau = hex(0x30d158), merah = hex(0xff453a), oranye = hex(0xff9f0a),
  abu = hex(0x8e8e93), abuTua = hex(0x48484c), badan = hex(0x0c0c0e), tombol = hex(0x333338),
  masuk = hex(0x0a84ff), keluar = hex(0x2c2c31), twit = hex(0x1d9bf0),
}

local SHAPE_AR = { bulat = 1.0, rr_kotak = 1.0, rr_wide = 4.0, rr_tall = 0.5 }

-- kotak biasa (kiri-atas, pp relatif ke LAYAR)
local function R(x, y, w, h, c, a)
  if w <= 0 or h <= 0 then return end
  N.DRAW_RECT(SX0 + nx(x + w / 2), SY0 + ny(y + h / 2), nx(w), ny(h), c[1], c[2], c[3], a or 255)
end

-- bentuk sprite bertint (phone_ui); cadangan kotak biasa
local function S(shape, x, y, w, h, c, a)
  if w <= 0 or h <= 0 then return end
  if dictSiap("phone_ui") then
    N.DRAW_SPRITE("phone_ui", shape, SX0 + nx(x + w / 2), SY0 + ny(y + h / 2), nx(w), ny(h), 0.0, c[1], c[2], c[3], a or 255)
  else
    R(x, y, w, h, c, a)
  end
end

-- kotak bulat: pilih texture dengan rasio terdekat supaya sudut tidak melar
local function RR(x, y, w, h, c, a)
  local r = w / h
  local shape = (r >= 2.4) and "rr_wide" or (r <= 0.7) and "rr_tall" or "rr_kotak"
  S(shape, x, y, w, h, c, a)
end

-- badan ponsel: bingkai hitam bulat (relatif ke layar: mulai -20, -20). Lengkung bingkai dan layar sepusat, jadi sudut
-- layar tidak keluar dari bingkai.
local R_LAYAR = 46                 -- radius sudut layar (pp)
local R_BADAN = R_LAYAR + 20       -- radius sudut bingkai (maks 68 supaya sudut kotak layar tetap di dalam bingkai)

-- kotak sudut bulat dengan radius pasti
local function KB(x, y, w, h, r, c, a)
  if not dictSiap("phone_ui") then R(x, y, w, h, c, a); return end
  local d = r * 2
  S("bulat", x, y, d, d, c, a); S("bulat", x + w - d, y, d, d, c, a)
  S("bulat", x, y + h - d, d, d, c, a); S("bulat", x + w - d, y + h - d, d, d, c, a)
  R(x + r, y, w - d, h, c, a)
  R(x, y + r, r, h - d, c, a); R(x + w - r, y + r, r, h - d, c, a)
end

local function badan()
  local logam = hex(0x8d8f94)
  R(-31, 150, 6, 50, logam); R(-31, 220, 6, 90, logam); R(455, 250, 6, 130, logam)   -- tombol samping
  KB(-26, -26, 482, 912, R_BADAN + 6, logam)                                         -- rangka titanium
  KB(-20, -20, 470, 900, R_BADAN, C.badan)
end

-- dipanggil SESUDAH isi layar digambar: menutup empat sudut layar dengan warna bingkai mengikuti lengkungan
local function sudutLayar()
  if not dictSiap("phone_ui") then return end       -- cadangan tanpa tekstur: bingkai dan layar sama-sama kotak
  local langkah = 4
  for y = 0, R_LAYAR - 1, langkah do
    local t = math.min(langkah, R_LAYAR - y)
    local d = R_LAYAR - y - t / 2
    local w = R_LAYAR - math.sqrt(math.max(0, R_LAYAR * R_LAYAR - d * d))
    if w >= 0.5 then
      R(0, y, w, t, C.badan); R(430 - w, y, w, t, C.badan)
      R(0, 860 - y - t, w, t, C.badan); R(430 - w, 860 - y - t, w, t, C.badan)
    end
  end
end

local WARNA_IKON = { ic_telepon = C.hijau, ic_kontak = C.abu, ic_pesan = C.hijau, ic_bank = C.hitam, ic_twitter = C.twit,
                     ic_yellow = hex(0xf5d300), ic_kalkulator = C.oranye, ic_gps = C.biru, ic_setelan = C.abu }

local function ikonKhusus(nama, cx, cy, s, a)
  local x, y = cx - s / 2, cy - s / 2
  if nama == "ic_kamera" then
    RR(x, y, s, s, hex(0xd1d1d6), a)
    RR(x + s * 0.12, y + s * 0.30, s * 0.76, s * 0.52, hex(0x2c2c2e), a)
    RR(x + s * 0.36, y + s * 0.20, s * 0.28, s * 0.16, hex(0x2c2c2e), a)
    S("bulat", cx - s * 0.19, cy + s * 0.05 - s * 0.19, s * 0.38, s * 0.38, hex(0x636366), a)
    S("bulat", cx - s * 0.13, cy + s * 0.05 - s * 0.13, s * 0.26, s * 0.26, hex(0x0a84ff), a)
    S("bulat", cx - s * 0.05, cy + s * 0.05 - s * 0.05, s * 0.10, s * 0.10, C.hitam, a)
    return true
  elseif nama == "ic_layanan" then
    RR(x, y, s, s, C.merah, a)
    RR(cx - s * 0.09, cy - s * 0.28, s * 0.18, s * 0.56, C.putih, a)
    RR(cx - s * 0.28, cy - s * 0.09, s * 0.56, s * 0.18, C.putih, a)
    return true
  elseif nama == "ic_galeri" then
    RR(x, y, s, s, hex(0xf2f2f7), a)
    local k, g = s * 0.30, s * 0.05
    RR(cx - k - g / 2, cy - k - g / 2, k, k, C.merah, a)
    RR(cx + g / 2, cy - k - g / 2, k, k, C.oranye, a)
    RR(cx - k - g / 2, cy + g / 2, k, k, C.hijau, a)
    RR(cx + g / 2, cy + g / 2, k, k, C.biru, a)
    return true
  end
end

local function IC(nama, cx, cy, s, a)
  if nama == "ic_dark" then                                 -- topeng hantu, digambar kode
    RR(cx - s / 2, cy - s / 2, s, s, hex(0x14181c), a)
    S("bulat", cx - s * 0.27, cy - s * 0.32, s * 0.54, s * 0.54, C.hijau, a)
    R(cx - s * 0.27, cy - s * 0.05, s * 0.54, s * 0.33, C.hijau, a)
    S("bulat", cx - s * 0.16, cy - s * 0.14, s * 0.11, s * 0.13, C.hitam, a)
    S("bulat", cx + s * 0.05, cy - s * 0.14, s * 0.11, s * 0.13, C.hitam, a)
    return
  end
  if nama == "ic_layanan" then ikonKhusus(nama, cx, cy, s, a); return end   -- digambar kode, tanpa tekstur
  if (nama == "ic_kamera" or nama == "ic_galeri") and not dictSiap("phone_ui") then ikonKhusus(nama, cx, cy, s, a); return end   -- cadangan bila phone_ui belum termuat
  if dictSiap("phone_ui") then
    N.DRAW_SPRITE("phone_ui", nama, SX0 + nx(cx), SY0 + ny(cy), nx(s), ny(s), 0.0, 255, 255, 255, a or 255)
  else
    R(cx - s / 2, cy - s / 2, s, s, WARNA_IKON[nama] or C.abu, a)
  end
end

local function lebarTeks(txt, f)
  local key = txt .. "|" .. f
  local c = lebarCache[key]
  if c then return c end
  local s = f * SK * 100 * TEKS_K
  N.SET_TEXT_FONT(FONT)
  N.SET_TEXT_SCALE(0.0, s)
  N.BEGIN_TEXT_COMMAND_GET_SCREEN_WIDTH_OF_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(txt)
  local w = tonumber(N.END_TEXT_COMMAND_GET_SCREEN_WIDTH_OF_DISPLAY_TEXT(true))
  local px
  if not w or w <= 0 or w > 1 then px = #txt * f * 0.5 else px = w * ASPECT / SK end
  lebarCache[key] = px
  return px
end

-- teks: (x, yc) = kiri dan tengah vertikal (pp); rata = "tengah" | "kanan" | nil
local function T(txt, x, yc, f, c, rata, a)
  txt = tostring(txt)
  if txt == "" then return end
  local s = f * SK * 100 * TEKS_K
  if rata == "kanan" then x = x - lebarTeks(txt, f); rata = nil end
  N.SET_TEXT_FONT(FONT)
  N.SET_TEXT_SCALE(0.0, s)
  c = c or C.putih
  N.SET_TEXT_COLOUR(c[1], c[2], c[3], a or 255)
  if rata == "tengah" then N.SET_TEXT_CENTRE(true) end
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(txt)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(SX0 + nx(x), SY0 + ny(yc) - s * TEKS_LH / 2, 0)
end

-- potong teks supaya muat lebar tertentu (pp)
local function potong(txt, f, lebar)
  txt = tostring(txt)
  if lebarTeks(txt, f) <= lebar then return txt end
  while #txt > 1 and lebarTeks(txt .. "..", f) > lebar do txt = txt:sub(1, -2) end
  return txt .. ".."
end

-- bagian akhir teks yang muat, untuk kolom yang sedang diketik
local function ekor(txt, f, lebar)
  while #txt > 0 and lebarTeks(txt .. "_", f) > lebar do txt = txt:sub(2) end
  return txt .. "_"
end

-- bungkus teks per baris (jumlah karakter maksimal per baris)
local function bungkus(str, maks)
  local baris, cur = {}, ""
  for kata0 in tostring(str):gmatch("%S+") do
    local kata = kata0
    while #kata > maks do
      if cur ~= "" then baris[#baris + 1] = cur; cur = "" end
      baris[#baris + 1] = kata:sub(1, maks)
      kata = kata:sub(maks + 1)
    end
    if cur == "" then cur = kata
    elseif #cur + 1 + #kata <= maks then cur = cur .. " " .. kata
    else baris[#baris + 1] = cur; cur = kata end
  end
  if cur ~= "" then baris[#baris + 1] = cur end
  if #baris == 0 then baris[1] = "" end
  return baris
end

---------------------------------------------------------------- keyboard layar
-- return teks (sudah dibersihkan) atau nil kalau dibatalkan. angka = hanya digit.
local gambarSaatKetik                        -- diisi dekat loop utama
local function ketik(angka, maks, awal)
  sedangMengetik = true
  N.DISPLAY_ONSCREEN_KEYBOARD(0, "FMMC_KEY_TIP8", "", awal or "", "", "", "", maks or 60)
  local ext = KETIK_EXT                        -- keyboard external: ponsel tetap digambar, teks muncul di kolomnya
  if ext then ext.sendiri = true end
  local status = 0
  while status == 0 do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    Wait(0)
    status = N.UPDATE_ONSCREEN_KEYBOARD()
    if ext and ui and status == 0 then gambarSaatKetik(ext) end
  end
  sedangMengetik = false
  if ext then blokirSampai = GetGameTimer() + 250 end   -- O pembatal jangan sekalian menutup layar
  if status ~= 1 then return nil end
  local s = tostring(N.GET_ONSCREEN_KEYBOARD_RESULT() or "")
  if angka then s = s:gsub("%D", "") else s = bersih(s, maks) end
  if s == "" then return nil end
  return s
end

---------------------------------------------------------------- terima data dari server (paket "H")
local function parsePesan(v)
  local ts, arah, lawan, teks, baca = v:match("^(%d+)|(%a)|(%d+)|(.*)|([01])$")
  if not ts then return nil end
  return { ts = tonumber(ts), arah = arah, lawan = lawan, teks = teks, baca = baca == "1" }
end

local function keLayar(nama)
  if ui and ui.layar == nama then return end
  if ui then ui.riwayat[#ui.riwayat + 1] = { layar = ui.layar, sel = ui.sel, off = ui.off }; ui.layar, ui.sel, ui.off = nama, 1, 0 end
end

local transferTunggu = nil   -- { nomor, n } menunggu hasil cari nomor ("W")

-- gabungkan satu tweet / iklan: tidak dobel, urut waktu, maks 40. true = benar-benar baru
local function gabungFeed(daftar, baru)
  for _, p in ipairs(daftar) do
    if p.ts == baru.ts and p.nama == baru.nama and p.teks == baru.teks then return false end
  end
  local i = #daftar + 1
  while i > 1 and daftar[i - 1].ts > baru.ts do i = i - 1 end
  table.insert(daftar, i, baru)
  while #daftar > 40 do table.remove(daftar, 1) end
  return true
end

function PHONE.terima(isi)
  isi = tostring(isi or "")
  local penuh = isi:sub(1, 2) == "N "
  if penuh then data.kontak, data.pesan, data.twitter, data.yellow, data.foto = {}, {}, {}, {}, {} end
  for baris in (isi .. "\n"):gmatch("(.-)\n") do
    local t, v = baris:sub(1, 1), baris:sub(3)
    if t == "N" then
      local nomor, bg = v:match("^(%d+)|(%d+)$")
      if nomor then data.nomor, data.bg, data.sinkronAt = nomor, tonumber(bg) or 1, GetGameTimer() end
    elseif t == "K" then
      local n, nama = v:match("^(%d+)|(.*)$")
      if n then
        for i = #data.kontak, 1, -1 do if data.kontak[i].nomor == n then table.remove(data.kontak, i) end end
        data.kontak[#data.kontak + 1] = { nomor = n, nama = nama }
      end
    elseif t == "P" then
      local p = parsePesan(v)
      if p then data.pesan[#data.pesan + 1] = p end
    elseif t == "Z" then data.dark = {}                   -- DarkChat: daftar baru menyusul
    elseif t == "z" then
      local ts, nama, teks = v:match("^(%d+)|([^|]*)|(.*)$")
      if ts then data.dark[#data.dark + 1] = { ts = tonumber(ts), nama = nama, teks = teks } end
    elseif t == "T" or t == "t" then                       -- t = kiriman ulang (tanpa notifikasi)
      local ts, nama, teks = v:match("^(%d+)|([^|]*)|(.*)$")
      if ts then
        local baru = gabungFeed(data.twitter, { ts = tonumber(ts), nama = nama, teks = teks })
        if baru and t == "T" and not penuh then                 -- tweet baru: tampil di kiri layar
          if OBROLAN and OBROLAN.twit then OBROLAN.twit(nama, teks)
          else lapor("Twitter @" .. nama .. "\n" .. teks, "info") end
        end
      end
    elseif t == "Y" or t == "y" then
      local ts, nama, nomor, teks = v:match("^(%d+)|([^|]*)|(%d+)|(.*)$")
      if ts then
        local baru = gabungFeed(data.yellow, { ts = tonumber(ts), nama = nama, nomor = nomor, teks = teks })
        if baru and t == "Y" and not penuh then              -- iklan baru: tampil di kiri atas
          if OBROLAN and OBROLAN.iklan then OBROLAN.iklan(nama, nomor, teks)
          else lapor("Iklan " .. nama .. ": " .. teks, "warning") end
        end
      end
    elseif t == "m" then                                   -- SMS baru: <dari>|<nama pengirim>|<teks>
      local dari, nama, teks = v:match("^(%d+)|([^|]*)|(.*)$")
      if dari then
        local lihat = ui and ui.layar == "thread" and ui.lawan == dari
        local lok = LOK.baca(teks)
        if lok then LOK.tandai(dari, lok.x, lok.y) end
        data.pesan[#data.pesan + 1] = { ts = 0, arah = "i", lawan = dari, teks = teks, baca = lihat and true or false }
        if lihat then kirim("mb " .. dari) else
          lapor("Pesan dari " .. namaKontak(dari) .. "\n" .. potong(LOK.ringkas(teks), 14, 700), "info")
          bunyi("Text_Arrive_Tone")
        end
      end
    elseif t == "o" then                                   -- lokasi yang baru kukirim
      local nomor, teks = v:match("^(%d+)|(.*)$")
      if nomor then data.pesan[#data.pesan + 1] = { ts = 0, arah = "o", lawan = nomor, teks = teks, baca = true } end
    elseif t == "L" then
      LOK.update(v)
    elseif t == "X" then
      lapor(v, "error")
    elseif t == "R" then                                   -- telepon masuk
      local nomor, nama = v:match("^(%d+)|(.*)$")
      if nomor then
        if log then log("telp: masuk dari " .. nomor) end
        if panggil or pesawat or not aktif() or sekarat() then kirim("cx")
        else
          panggil = { status = "ring", arah = "masuk", nomor = nomor, nama = namaKontak(nomor) ~= nomor and namaKontak(nomor) or nama, mulai = GetGameTimer(), dering = 0 }
          PHONE.buka("panggilan")
        end
      end
    elseif t == "S" then                                   -- status telepon
      local st, info = v:match("^(%a+)|?(.*)$")
      if log then log("telp: status " .. tostring(st)) end
      if st == "on" and panggil then
        panggil.status, panggil.mulai = "on", GetGameTimer()
      elseif st == "ring" and panggil then
        panggil.dering = 0
      elseif st == "end" or st == "gagal" then
        if panggil then bunyi("Hang_Up") end
        if info and info ~= "" then lapor(info, st == "gagal" and "error" or "info") end
        panggil = nil
        if ui and ui.layar == "panggilan" then ui.layar, ui.sel, ui.off = "home", 1, 0; ui.riwayat = {} end
      end
    elseif t == "W" then                                   -- hasil cari nomor (transfer bank / cek lawan telepon)
      local nomor, id = v:match("^(%d+)|(%x+)|")
      if nomor and panggil and panggil.cek == nomor then panggil.idTujuan = id end
      if nomor and transferTunggu and transferTunggu.nomor == nomor then
        local tf = transferTunggu
        transferTunggu = nil
        if BANK and BANK.kirimKe then BANK.kirimKe(tf.n, id) else lapor("Bank belum siap", "error") end
      end
    elseif t == "F" then                                   -- foto: <id>|<ts>|<filter>|<jam menit>|<selfie>|<tekstur ada>|<lokasi>
      local id, ts, fl, jam, sf, tk, lok = v:match("^(%d+)|(%d+)|(%d+)|(%d+)|([01])|([01])|(.*)$")
      if id then
        id = tonumber(id)
        local baru = true
        local rec = { id = id, ts = tonumber(ts), filter = tonumber(fl), jam = tonumber(jam), selfie = sf == "1", tekstur = tk == "1", lokasi = lok }
        for i, f in ipairs(data.foto) do if f.id == id then data.foto[i], baru = rec, false; break end end
        if baru then
          data.foto[#data.foto + 1] = rec
          table.sort(data.foto, function(a, b) return a.id < b.id end)
          if not penuh then lapor("Foto tersimpan di Galeri", "success") end
        end
      end
    elseif t == "D" then                                   -- foto dihapus
      local id = tonumber(v:match("^(%d+)"))
      for i = #data.foto, 1, -1 do if data.foto[i].id == id then table.remove(data.foto, i) end end
      if ui and ui.layar == "foto" then ui.layar = "galeri" end
    elseif t == "E" then
      transferTunggu = nil
      if panggil and panggil.cek and not panggil.idTujuan and panggil.status == "ring" then
        kirim("cx"); panggil = nil                           -- nomor tidak bisa dihubungi
      end
      for i = #data.pesan, 1, -1 do                        -- pesan yang ditolak server: buang
        if data.pesan[i].tunggu then table.remove(data.pesan, i); break end
      end
      lapor(v, "error")
    end
  end
end

function PHONE.nomor() return data.nomor end

-- dipanggil job.lua (JOB.pesan, perintah "nomor") saat pemain lain membagikan nomornya: isi = "<nomor> <nama>", dari = ID pengirim
function PHONE.terimaNomor(isi, dari)
  local nomor, nama = tostring(isi or ""):match("^(%d+)[| ](.*)$")
  if not nomor or #nomor < 3 or #nomor > 12 or nomor == data.nomor then return end
  nama = bersih(nama, 16)
  if nama == "" then nama = "Warga" end
  for i = #masukNomor, 1, -1 do if masukNomor[i].nomor == nomor then table.remove(masukNomor, i) end end
  local t = { nomor = nomor, nama = nama, dari = dari }
  masukNomor[#masukNomor + 1] = t
  while #masukNomor > 10 do table.remove(masukNomor, 1) end
  lapor(nama .. " membagikan nomornya\nbuka ponsel > Kontak untuk menyimpan", "info")
  bunyi("Text_Arrive_Tone")
  if ui and (ui.layar == "home" or ui.layar == "kontak" or ui.layar == "bagi") then
    ui.tawaran = t
    keLayar("nomor_aksi")
    blokirSampai = GetGameTimer() + 600                      -- tombol X yang sedang ditekan tidak langsung menyimpan
  end
end
function PHONE.terbuka() return ui ~= nil end

---------------------------------------------------------------- kamera: state + pembersihan (dipanggil dari mana saja ponsel ditutup)
local FILTER = {                       -- { nama, timecycle modifier atau nil, warna kartu galeri }
  { "Normal", nil, 0x3a3a42 }, { "Cerah", "phone_cam1", 0x2f6fb5 }, { "Hangat", "phone_cam3", 0xb5712f },
  { "Dingin", "phone_cam6", 0x2f9ab5 }, { "Film", "NG_filmic02", 0x6b4f8a }, { "Retro", "phone_cam8", 0x8a6b4f },
  { "Hitam putih", "CAMERA_BW", 0x666666 },
}
local kam = nil     -- { selfie, filter, geserX, geserY, jarak, flash, tJepret, filterAktif }

-- pose memotret / selfie: dimainkan di pedku dan dikirim ke pemain lain lewat KERJA_SINKRON.
-- Pilihan pertama dicoba dulu; kalau tidak jalan di game, pakai cadangan (animasi HP yang pasti ada).
local KAM_POSE = {
  selfie   = { { "cellphone@self", "selfie" },          { "cellphone@", "cellphone_text_read_base" } },
  belakang = { { "cellphone@", "cellphone_photo_idle" }, { "cellphone@", "cellphone_text_read_base" } },
}
local poseKe = { selfie = 1, belakang = 1 }

local function kamAnimStop()
  if not (kam and kam.pose) then return end
  N.STOP_ANIM_TASK(N.PLAYER_PED_ID(), kam.pose[1], kam.pose[2], 2.0)
  kam.pose = nil
  if KERJA_SINKRON then KERJA_SINKRON.selesai() end
end

local function kamAnim(now)
  local ped = N.PLAYER_PED_ID()
  if not ya(N.IS_PED_ON_FOOT(ped)) or ya(N.IS_PED_RAGDOLL(ped)) or ya(N.IS_PED_SWIMMING(ped)) then kamAnimStop(); return end
  local jenis = kam.selfie and "selfie" or "belakang"
  local p = KAM_POSE[jenis][poseKe[jenis]]
  if kam.pose ~= p then
    kamAnimStop()
    kam.pose, kam.tPose, kam.tMain = p, now, 0
  end
  N.REQUEST_ANIM_DICT(p[1])
  local main = ya(N.IS_ENTITY_PLAYING_ANIM(ped, p[1], p[2], 3))
  if main then
    kam.tPose = now
    if KERJA_SINKRON then KERJA_SINKRON.mulai({ p[1], p[2], 49 }) end
  elseif now - kam.tPose > 1500 and poseKe[jenis] < #KAM_POSE[jenis] then
    poseKe[jenis] = poseKe[jenis] + 1
    if log then log("kamera: animasi " .. p[2] .. " tidak jalan, pakai cadangan") end
  elseif ya(N.HAS_ANIM_DICT_LOADED(p[1])) and now - kam.tMain > 500 then
    kam.tMain = now
    N.TASK_PLAY_ANIM(ped, p[1], p[2], 4.0, -4.0, -1, 49, 0.0, false, false, false)
  end
end

local function kamBersih()
  if not kam then return end
  kamAnimStop()
  if kam.cam then
    N.RENDER_SCRIPT_CAMS(false, false, 0, true, true)
    N.DESTROY_CAM(kam.cam, false)
  end
  if kam.filterAktif then N.CLEAR_TIMECYCLE_MODIFIER() end
  kam = nil
end

---------------------------------------------------------------- komponen layar
local function statusBar(gelap)
  local j, m = JAM_NYATA()
  KB(150, 12, 130, 38, 19, C.hitam)                                  -- dynamic island
  T(string.format("%02d:%02d", j, m), 72, 31, 19, C.putih, "tengah")
  if pesawat then T("Pesawat", 318, 31, 13, C.oranye, "tengah")
  else for i = 1, 4 do R(288 + i * 8, 39 - i * 4, 5, i * 4, C.putih) end end
  KB(352, 22, 40, 18, 6, C.putih)
  R(355, 25, 34, 12, C.badan); R(356, 26, 28, 10, C.putih); R(393, 27, 3, 8, C.putih)
  R(150, 849, 130, 5, C.putih, 220)                                  -- garis home
end

local function judul(teks, kanan)
  statusBar()
  KB(14, 60, 96, 42, 21, C.kartu); T("< HOME", 62, 81, 16, C.biru, "tengah")
  KB(374, 60, 42, 42, 21, C.kartu); T("X", 395, 81, 17, C.putih, "tengah")
  T(potong(teks, 22, 240), 242, kanan and 73 or 81, 22, C.putih, "tengah")
  if kanan then T(potong(kanan, 12, 240), 242, 95, 12, C.abu, "tengah") end
  R(0, 106, 430, 1, C.abuTua, 170)
end

local function petunjuk(teks)
  T(teks or "X pilih    O kembali", 215, 830, 13, C.abu, "tengah")
end

local function navAngka(n)
  if tekan(172) then ui.sel = ui.sel - 1; if ui.sel < 1 then ui.sel = n end end
  if tekan(173) then ui.sel = ui.sel + 1; if ui.sel > n then ui.sel = 1 end end
end

-- daftar vertikal: items = { { judul, sub, ikon, warna, aksi } }
local function gambarDaftar(items, y0, tinggi, maks)
  local n = #items
  if n == 0 then return end
  if ui.sel > n then ui.sel = n end
  if ui.sel < 1 then ui.sel = 1 end
  if ui.sel <= ui.off then ui.off = ui.sel - 1 end
  if ui.sel > ui.off + maks then ui.off = ui.sel - maks end
  for i = 1, maks do
    local it = items[ui.off + i]
    if not it then break end
    local y = y0 + (i - 1) * tinggi
    local pilih = ui.off + i == ui.sel
    RR(14, y, 402, tinggi - 8, pilih and C.pilih or C.kartu)
    if pilih then R(14, y + 10, 4, tinggi - 28, C.biru) end
    local xt = 34
    local ym = y + (tinggi - 8) / 2
    if it.ikon then IC(it.ikon, 52, ym, 46); xt = 88 end
    if it.badge then                                           -- lingkaran warna + huruf (tanpa tekstur)
      S("bulat", 29, ym - 23, 46, 46, it.badge[1])
      T(it.badge[2], 52, ym, 24, C.putih, "tengah")
      xt = 88
    end
    local lk = it.kanan and (lebarTeks(it.kanan, 15) + 16) or 0   -- sisakan ruang untuk teks kanan supaya tidak menumpuk judul
    local lebar = 396 - xt - lk
    if it.sub then
      T(potong(it.judul, 19, lebar), xt, ym - 13, 19, it.warna or C.putih)
      T(potong(it.sub, 14, 396 - xt), xt, ym + 13, 14, it.subWarna or C.abu)
    else
      T(potong(it.judul, 19, lebar), xt, ym, 19, it.warna or C.putih)
    end
    if it.kanan then T(it.kanan, 400, ym, 15, it.kananWarna or C.abu, "kanan") end
  end
  if n > maks then                                            -- penunjuk gulir
    local th = maks * tinggi - 8
    R(422, y0, 3, th, C.abuTua)
    R(422, y0 + th * ui.off / n, 3, th * maks / n, C.abu)
  end
end

local function navDaftar(items, maks)
  local n = #items
  if n == 0 then return end
  if tekan(172) then ui.sel = ui.sel - 1; if ui.sel < 1 then ui.sel = n end end
  if tekan(173) then ui.sel = ui.sel + 1; if ui.sel > n then ui.sel = 1 end end
  if tekan(205) then ui.sel = math.max(1, ui.sel - maks) end
  if tekan(206) then ui.sel = math.min(n, ui.sel + maks) end
  if tekan(201) then
    local it = items[ui.sel]
    if it and it.aksi then it.aksi(it) end
  end
end

local function kembali()
  if ui.layar == "kamera" then kamBersih() end
  local r = ui.riwayat[#ui.riwayat]
  if r then
    ui.riwayat[#ui.riwayat] = nil
    ui.layar, ui.sel, ui.off = r.layar, r.sel, r.off
  else
    PHONE.tutup()
  end
end

---------------------------------------------------------------- layar: home
local APPS = {
  { "Telepon", "ic_telepon", "telepon" }, { "Kontak", "ic_kontak", "kontak" }, { "Pesan", "ic_pesan", "pesan" },
  { "Bank", "ic_bank", "bank" }, { "Twitter", "ic_twitter", "twitter" }, { "Yellow", "ic_yellow", "yellow" },
  { "Kalkulator", "ic_kalkulator", "kalkulator" }, { "GPS", "ic_gps", "gps" }, { "Setelan", "ic_setelan", "setelan" },
  { "Kamera", "ic_kamera", "kamera" }, { "Galeri", "ic_galeri", "galeri" }, { "Layanan", "ic_layanan", "layanan" },
  { "DarkChat", "ic_dark", "darkchat" },
}

local function gambarWallpaper(gelap)
  if dictSiap("phone_bg") then
    N.DRAW_SPRITE("phone_bg", "bg" .. tostring(data.bg or 1), SX0 + nx(215), SY0 + ny(430), nx(430), ny(860), 0.0, 255, 255, 255, 255)
    R(0, 0, 430, 860, C.hitam, gelap or 70)
  else
    R(0, 0, 430, 430, hex(0x1b2a4a)); R(0, 430, 430, 430, hex(0x0c1220))
    R(0, 0, 430, 860, C.hitam, gelap or 30)
  end
end

local function home()
  gambarWallpaper(60)
  statusBar()
  local j, m = JAM_NYATA()
  T(string.format("%02d:%02d", j, m), 215, 120, 64, C.putih, "tengah")
  T(data.nomor and ("Nomor " .. data.nomor) or "Menyambung ke server...", 215, 168, 15, C.putih, "tengah", 200)
  local baca = belumDibaca()
  for i, a in ipairs(APPS) do
    local kol, bar = (i - 1) % 3, floor((i - 1) / 3)
    local cx, cy = 78 + kol * 137, 250 + bar * 122
    if i == ui.sel then RR(cx - 60, cy - 50, 120, 116, C.putih, 55) end
    IC(a[2], cx, cy, 80)
    T(a[1], cx, cy + 53, 15, C.putih, "tengah")
    if a[3] == "pesan" and baca > 0 then
      S("bulat", cx + 26, cy - 54, 34, 34, C.merah)
      T(tostring(math.min(baca, 99)), cx + 43, cy - 37, 15, C.putih, "tengah")
    end
  end
  if panggil then
    RR(14, 782, 402, 44, C.hijau)
    T("Sedang telepon: " .. panggil.nama, 215, 804, 17, C.putih, "tengah")
  end
  petunjuk("X buka   O tutup   Segitiga sembunyi")
  local n = #APPS
  if tekan(174) then ui.sel = ui.sel - 1; if ui.sel < 1 then ui.sel = n end end
  if tekan(175) then ui.sel = ui.sel + 1; if ui.sel > n then ui.sel = 1 end end
  if tekan(172) then ui.sel = ui.sel - 3; if ui.sel < 1 then ui.sel = ui.sel + 3 * floor((n - ui.sel) / 3) end end
  if tekan(173) then ui.sel = ui.sel + 3; if ui.sel > n then ui.sel = (ui.sel - 1) % 3 + 1 end end
  if tekan(201) then
    local a = APPS[ui.sel]
    if a[3] == "telepon" and panggil then keLayar("panggilan") else keLayar(a[3]) end
  end
  if tekan(202) then PHONE.tutup() end
end

---------------------------------------------------------------- layar: telepon (keypad)
local KEYPAD = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "<", "0", "TELP" }

local function mulaiTelepon(nomor, nama)
  if pesawat then lapor("Mode pesawat aktif", "warning"); return end
  if panggil then lapor("Kamu sedang dalam panggilan", "warning"); return end
  if not nomor or #nomor < 3 then lapor("Nomor terlalu pendek", "error"); return end
  if nomor == data.nomor then lapor("Itu nomormu sendiri", "warning"); return end
  panggil = { status = "ring", arah = "keluar", nomor = nomor, nama = nama or namaKontak(nomor), mulai = GetGameTimer(), dering = 0 }
  if log then log("telp: mulai panggil " .. nomor) end
  kirim("c " .. nomor)
  if not nomor:match("^91[1-5]$") then                       -- nomor layanan diurus server
    panggil.cek = nomor                                      -- cek apakah pemilik nomor sedang online
    panggil.papanLama = ROLEPLAY and ROLEPLAY.papan and ROLEPLAY.papan()
    kirim("w " .. nomor)
    if ROLEPLAY and ROLEPLAY.mintaPapan then ROLEPLAY.mintaPapan() end
  end
  if ui then keLayar("panggilan") else PHONE.buka("panggilan") end
end

local function telepon()
  judul("Telepon")
  ui.nomorTulis = ui.nomorTulis or ""
  RR(14, 108, 402, 74, C.kartu)
  local nomor = sedangMengetik and KETIK_EXT and (KETIK_EXT.teks:gsub("%D", ""):sub(1, 12) .. "_") or ui.nomorTulis
  T(nomor == "" and "Ketik nomor" or nomor, 215, 145, 34, nomor == "" and C.abuTua or C.putih, "tengah")
  for i, k in ipairs(KEYPAD) do
    local kol, bar = (i - 1) % 3, floor((i - 1) / 3)
    local cx, cy = 88 + kol * 127, 250 + bar * 118
    local pilih = i == ui.sel
    local warna = (k == "TELP") and C.hijau or (k == "<") and C.keluar or C.tombol
    S("bulat", cx - 48, cy - 48, 96, 96, warna)
    if pilih then S("bulat", cx - 54, cy - 54, 108, 108, C.putih, 70) end
    if k == "TELP" then T("Telp", cx, cy, 24, C.putih, "tengah")
    elseif k == "<" then T("Hapus", cx, cy, 19, C.putih, "tengah")
    else T(k, cx, cy, 40, C.putih, "tengah") end
  end
  petunjuk("X tekan    O kembali    Segitiga ketik nomor")
  if tekan(172) then ui.sel = ui.sel - 3; if ui.sel < 1 then ui.sel = ui.sel + 12 end end
  if tekan(173) then ui.sel = ui.sel + 3; if ui.sel > 12 then ui.sel = ui.sel - 12 end end
  if tekan(174) then ui.sel = ui.sel - 1; if ui.sel < 1 then ui.sel = 12 end end
  if tekan(175) then ui.sel = ui.sel + 1; if ui.sel > 12 then ui.sel = 1 end end
  if tekan(204) then
    local s = ketik(true, 12, ui.nomorTulis)
    if s then ui.nomorTulis = s:sub(1, 12) end
  end
  if tekan(201) then
    local k = KEYPAD[ui.sel]
    if k == "<" then ui.nomorTulis = ui.nomorTulis:sub(1, -2)
    elseif k == "TELP" then mulaiTelepon(ui.nomorTulis)
    elseif #ui.nomorTulis < 12 then ui.nomorTulis = ui.nomorTulis .. k end
  end
  if tekan(202) then kembali() end
end

---------------------------------------------------------------- layar: panggilan
local function detik(ms) return string.format("%02d:%02d", floor(ms / 60000), floor(ms / 1000) % 60) end

local function tutupPanggilan()
  if panggil then kirim("cx"); bunyi("Hang_Up"); panggil = nil end
end

local function layarPanggilan()
  if not panggil then if ui.layar == "panggilan" then kembali() end return end
  statusBar()
  S("bulat", 135, 150, 160, 160, C.kartu)
  T(string.sub(panggil.nama, 1, 1):upper(), 215, 230, 80, C.putih, "tengah")
  T(potong(panggil.nama, 30, 400), 215, 360, 30, C.putih, "tengah")
  if panggil.nama ~= panggil.nomor then T(panggil.nomor, 215, 396, 17, C.abu, "tengah") end
  local now = GetGameTimer()
  local ket
  if panggil.status == "on" then ket = "Berbicara  " .. detik(now - panggil.mulai)
  elseif panggil.arah == "masuk" then ket = "Telepon masuk"
  else ket = "Memanggil..." end
  T(ket, 215, 440, 20, panggil.status == "on" and C.hijau or C.abu, "tengah")
  if panggil.status == "on" then
    local bicara = native and native.ptt and native.ptt()
    T(bicara and "Mic aktif - kamu bicara" or "Tahan tombol bicara (PTT) untuk berbicara", 215, 490, 15, bicara and C.hijau or C.abu, "tengah")
  end
  if panggil.status == "ring" and panggil.arah == "masuk" then
    S("bulat", 70, 600, 110, 110, C.hijau)
    T("Jawab", 125, 655, 19, C.putih, "tengah")
    S("bulat", 250, 600, 110, 110, C.merah)
    T("Tolak", 305, 655, 19, C.putih, "tengah")
    petunjuk("X jawab    O tolak")
  else
    S("bulat", 160, 600, 110, 110, C.merah)
    T("Tutup", 215, 655, 19, C.putih, "tengah")
    petunjuk("O tutup telepon    Segitiga sembunyikan")
  end
  -- dering
  if panggil.status == "ring" and now - (panggil.dering or 0) > 3000 then
    panggil.dering = now
    bunyiDering(panggil.arah == "masuk" and "Remote_Ring" or "Dial_and_Remote_Ring")
  end
  if tekan(201) and panggil.status == "ring" and panggil.arah == "masuk" then kirim("ca") end
  if tekan(202) then
    tutupPanggilan()
    kembali()
  end
end

---------------------------------------------------------------- layar: kontak
local function menuKontak(k)
  ui.kontakPilih = k
  keLayar("kontak_aksi")
end

local function tambahKontak()
  local nama = ketik(false, 16)
  if not nama then return end
  local nomor = ketik(true, 12)
  if not nomor then return end
  if #nomor < 3 then lapor("Nomor terlalu pendek", "error"); return end
  for i, k in ipairs(data.kontak) do if k.nomor == nomor then table.remove(data.kontak, i); break end end
  data.kontak[#data.kontak + 1] = { nomor = nomor, nama = nama }
  kirim("k+ " .. nomor .. "|" .. nama)
  lapor("Kontak " .. nama .. " disimpan", "success")
end

local function kontakUrut()                -- salinan daftar kontak, urut abjad
  local t = {}
  for i, k in ipairs(data.kontak) do t[i] = k end
  table.sort(t, function(a, b) return a.nama:lower() < b.nama:lower() end)
  return t
end

local function kontak()
  judul("Kontak", #data.kontak .. " kontak")
  local items = { { judul = "+ Tambah kontak", warna = C.biru, aksi = tambahKontak } }
  items[#items + 1] = { judul = "Bagikan nomorku", sub = "ke pemain terdekat", ikon = "ic_kontak", warna = C.biru, aksi = function() keLayar("bagi") end }
  if #masukNomor > 0 then
    items[#items + 1] = { judul = "Nomor dibagikan", kanan = #masukNomor .. " baru", ikon = "ic_kontak", warna = C.hijau, aksi = function() keLayar("nomor_masuk") end }
  end
  for _, k in ipairs(kontakUrut()) do
    items[#items + 1] = { judul = k.nama, sub = k.nomor, ikon = "ic_kontak", aksi = function() menuKontak(k) end }
  end
  gambarDaftar(items, 108, 76, 9)
  petunjuk("X pilih    O kembali    L1/R1 halaman")
  navDaftar(items, 9)
  if tekan(202) then kembali() end
end

local function kontakAksi()
  local k = ui.kontakPilih
  if not k then kembali(); return end
  judul(k.nama, k.nomor)
  local items = {
    { judul = "Telepon", ikon = "ic_telepon", aksi = function() mulaiTelepon(k.nomor, k.nama) end },
    { judul = "Kirim pesan", ikon = "ic_pesan", aksi = function() ui.lawan = k.nomor; keLayar("thread") end },
    { judul = "Hapus kontak", warna = C.merah, aksi = function()
        for i, x in ipairs(data.kontak) do if x.nomor == k.nomor then table.remove(data.kontak, i); break end end
        kirim("k- " .. k.nomor)
        lapor("Kontak dihapus", "success")
        kembali()
      end },
  }
  gambarDaftar(items, 108, 76, 9)
  petunjuk()
  navDaftar(items, 9)
  if tekan(202) then kembali() end
end

---------------------------------------------------------------- layar: tukar nomor
local JARAK_BAGI = 8.0          -- meter: pemain yang bisa dikirimi nomor

local function simpanKontak(nomor, nama)
  for i, k in ipairs(data.kontak) do if k.nomor == nomor then table.remove(data.kontak, i); break end end
  data.kontak[#data.kontak + 1] = { nomor = nomor, nama = nama }
  kirim("k+ " .. nomor .. "|" .. nama)
end

local function kirimNomorKe(id, label)
  if not data.nomor then lapor("Nomor ponselmu belum tersinkron", "error"); return end
  if not (ROLEPLAY and ROLEPLAY.kirimJob) then return end
  local now = GetGameTimer()
  ui.tBagi = ui.tBagi or {}                                   -- jeda 3 detik per penerima (cegah spam)
  if now - (ui.tBagi[id] or -10000) < 3000 then lapor("Tunggu sebentar", "warning"); return end
  ui.tBagi[id] = now
  local nama = bersih((ROLEPLAY.nama and ROLEPLAY.nama()) or "Warga", 16)
  nama = nama:gsub("[^A-Za-z0-9 _.%-]", "")                     -- relay.py membuang paket job yang berisi karakter lain
  if nama == "" then nama = "Warga" end
  ROLEPLAY.kirimJob("nomor " .. data.nomor .. " " .. nama, id)
  lapor("Nomormu dikirim ke " .. label, "success")
end

-- pemain lain dalam JARAK_BAGI (urut ID supaya daftar tidak melompat): { {id=, nama=, jarak=}, ... }
local function pemainDekatPonsel()
  local hasil = {}
  if not (ROLEPLAY and ROLEPLAY.semua) then return hasil end
  local x, y, z = N.GET_ENTITY_COORDS(N.PLAYER_PED_ID(), true)
  local now = GetGameTimer()
  local papan = (ROLEPLAY.papan and ROLEPLAY.papan()) or {}
  for id, P in pairs(ROLEPLAY.semua()) do
    local r = P.remote
    if r and now - (P.lastRecv or 0) < 2000 then
      local d = math.sqrt((x - r.x) ^ 2 + (y - r.y) ^ 2 + (z - r.z) ^ 2)
      if d <= JARAK_BAGI then
        local nama, no = "Warga", nil
        for _, p in ipairs(papan) do if p.id == id then nama, no = p.nama or "Warga", p.no; break end end
        local label = (no and no > 0 and ("ID " .. no) or ("ID " .. tostring(id):sub(1, 4))) .. " - " .. nama
        hasil[#hasil + 1] = { id = id, label = label, jarak = d }
      end
    end
  end
  table.sort(hasil, function(a, b) return a.id < b.id end)
  return hasil
end

local function layarBagi()
  judul("Bagikan nomor", data.nomor and ("Nomormu " .. data.nomor) or "belum tersinkron")
  local now = GetGameTimer()
  if now - (ui.bagiAt or -10000) > 500 then
    ui.bagiAt = now
    ui.bagiDaftar = pemainDekatPonsel()
  end
  if now - (ui.bagiPapanAt or -10000) > 4000 then            -- minta nama pemain ke relay (papan skor)
    ui.bagiPapanAt = now
    if ROLEPLAY and ROLEPLAY.mintaPapan then ROLEPLAY.mintaPapan() end
  end
  local items = {}
  for _, d in ipairs(ui.bagiDaftar or {}) do
    items[#items + 1] = { judul = d.label, sub = string.format("%d m darimu", math.floor(d.jarak + 0.5)), ikon = "ic_kontak",
                          aksi = function() kirimNomorKe(d.id, d.label) end }
  end
  if #items == 0 then
    T("Tidak ada pemain dalam " .. floor(JARAK_BAGI) .. " meter.", 215, 400, 16, C.abu, "tengah")
    T("Dekati pemain yang mau kamu beri nomor.", 215, 430, 14, C.abuTua, "tengah")
  else
    gambarDaftar(items, 108, 76, 9)
    navDaftar(items, 9)
  end
  petunjuk("X kirim nomor    O kembali")
  if tekan(202) then kembali() end
end

local function hapusTawaran(t)
  for i = #masukNomor, 1, -1 do if masukNomor[i] == t then table.remove(masukNomor, i) end end
end

local function layarNomorMasuk()
  judul("Nomor dibagikan", #masukNomor .. " nomor")
  local items = {}
  for i = #masukNomor, 1, -1 do
    local t = masukNomor[i]
    items[#items + 1] = { judul = t.nama, sub = t.nomor, ikon = "ic_kontak", aksi = function() ui.tawaran = t; keLayar("nomor_aksi") end }
  end
  if #items == 0 then T("Tidak ada nomor masuk.", 215, 400, 16, C.abu, "tengah")
  else gambarDaftar(items, 108, 76, 9); navDaftar(items, 9) end
  petunjuk("X pilih    O kembali")
  if tekan(202) then kembali() end
end

local function layarNomorAksi()
  local t = ui.tawaran
  if not t then kembali(); return end
  judul(t.nama, t.nomor)
  local function selesai() hapusTawaran(t); ui.tawaran = nil; kembali() end
  local function bukaKontak()                                 -- ke daftar Kontak, kursor di kontak yang baru disimpan
    hapusTawaran(t); ui.tawaran = nil
    local sel = 2 + (#masukNomor > 0 and 1 or 0)              -- baris di atas daftar: Tambah, Bagikan, (Nomor dibagikan)
    for i, k in ipairs(kontakUrut()) do
      if k.nomor == t.nomor then sel = sel + i; break end
    end
    ui.layar, ui.sel, ui.off = "kontak", sel, 0
    ui.riwayat = { { layar = "home", sel = 1, off = 0 } }
  end
  local items = {
    { judul = "Simpan kontak", ikon = "ic_kontak", aksi = function()
        simpanKontak(t.nomor, t.nama); lapor("Kontak " .. t.nama .. " disimpan", "success"); bukaKontak()
      end },
    { judul = "Simpan dan kirim nomorku", ikon = "ic_pesan", aksi = function()
        simpanKontak(t.nomor, t.nama); lapor("Kontak " .. t.nama .. " disimpan", "success")
        if t.dari then kirimNomorKe(t.dari, t.nama) end
        bukaKontak()
      end },
    { judul = "Abaikan", warna = C.merah, aksi = selesai },
  }
  gambarDaftar(items, 108, 76, 9)
  petunjuk()
  navDaftar(items, 9)
  if tekan(202) then ui.tawaran = nil; kembali() end
end

---------------------------------------------------------------- layar: pesan
function PHONE.kirimSms(nomor, teks)
  teks = bersih(teks, 90)
  if teks == "" then return end
  if pesawat then lapor("Mode pesawat aktif", "warning"); return end
  data.pesan[#data.pesan + 1] = { ts = 0, arah = "o", lawan = nomor, teks = teks, baca = true, tunggu = true }
  kirim("m " .. nomor .. "|" .. teks)
end

local function percakapan()
  local urut, peta = {}, {}
  for i, p in ipairs(data.pesan) do
    local c = peta[p.lawan]
    if not c then c = { lawan = p.lawan, baru = 0 }; peta[p.lawan] = c; urut[#urut + 1] = c end
    c.akhir, c.idx = p, i
    if p.arah == "i" and not p.baca then c.baru = c.baru + 1 end
  end
  table.sort(urut, function(a, b) return a.idx > b.idx end)
  return urut
end

local function pesan()
  judul("Pesan", belumDibaca() > 0 and (belumDibaca() .. " baru") or nil)
  local items = { { judul = "+ Pesan baru", warna = C.biru, aksi = function() keLayar("pilih_kontak") end } }
  for _, c in ipairs(percakapan()) do
    items[#items + 1] = {
      judul = namaKontak(c.lawan), sub = (c.akhir.arah == "o" and "Kamu: " or "") .. LOK.ringkas(c.akhir.teks), ikon = "ic_pesan",
      kanan = c.baru > 0 and (c.baru .. " baru") or nil, warna = c.baru > 0 and C.hijau or C.putih,
      aksi = function() ui.lawan = c.lawan; keLayar("thread") end,
    }
  end
  gambarDaftar(items, 108, 76, 9)
  petunjuk("X buka    O kembali    L1/R1 halaman")
  navDaftar(items, 9)
  if tekan(202) then kembali() end
end

-- "Pesan baru": pilih penerima dari daftar kontak, lalu masuk ke obrolannya (O dari obrolan kembali ke daftar Pesan)
local function pilihKontak()
  judul("Kepada", #data.kontak .. " kontak")
  local function buka(nomor) ui.lawan = nomor; ui.layar, ui.sel, ui.off = "thread", 1, 0 end
  local items = {}
  for _, k in ipairs(kontakUrut()) do
    items[#items + 1] = { judul = k.nama, sub = k.nomor, ikon = "ic_kontak", aksi = function() buka(k.nomor) end }
  end
  items[#items + 1] = { judul = "Ketik nomor lain", sub = #data.kontak == 0 and "daftar kontak masih kosong" or nil,
                        warna = C.biru, aksi = function()
      local nomor = ketik(true, 12)
      if nomor then buka(nomor) end
    end }
  gambarDaftar(items, 108, 76, 9)
  petunjuk("X pilih    O kembali    L1/R1 halaman")
  navDaftar(items, 9)
  if tekan(202) then kembali() end
end

local function thread()
  local lawan = ui.lawan
  if not lawan then kembali(); return end
  if not ui.dibaca or ui.dibaca ~= lawan then
    ui.dibaca = lawan
    local ada = false
    for _, p in ipairs(data.pesan) do if p.lawan == lawan and p.arah == "i" and not p.baca then p.baca = true; ada = true end end
    if ada then kirim("mb " .. lawan) end
    ui.geser = 0
  end
  judul(potong(namaKontak(lawan), 30, 330), lawan ~= namaKontak(lawan) and lawan or nil)
  -- kumpulkan pesan percakapan ini
  local msgs = {}
  for _, p in ipairs(data.pesan) do if p.lawan == lawan then msgs[#msgs + 1] = p end end
  local y = 740
  local i = #msgs - (ui.geser or 0)
  while i >= 1 and y > 118 do
    local p = msgs[i]
    local lok = LOK.baca(p.teks)
    local baris = bungkus(p.teks, 27)
    if lok then
      local status = not lok.live and "Lokasi" or lok.aktif and ("LIVE " .. detik(math.max(0, lok.aktif.sampai - GetGameTimer()))) or "Live berakhir"
      baris = { status, LOK.jarak(lok) }
    end
    local h = #baris * 24 + 46
    if y - h < 112 and i < #msgs - (ui.geser or 0) then break end    -- jangan menimpa header
    local masuk = p.arah == "i"
    local a = p.tunggu and 140 or 255
    y = y - h
    KB(16, y, 398, h, 16, hex(masuk and 0x24553a or 0x2b4a6b), a)    -- garis tepi
    KB(18, y + 2, 394, h - 4, 14, hex(0x10161a), a)
    T(masuk and potong(namaKontak(lawan), 16, 270) or "Kamu", 34, y + 21, 16, masuk and C.hijau or C.twit)
    local ts = tonumber(p.ts) or 0
    if ts > 0 then                                                   -- jam WIB
      local menit = floor((ts + 7 * 3600) / 60) % 1440
      T(string.format("%02d:%02d", floor(menit / 60), menit % 60), 396, y + 21, 14, C.abu, "kanan")
    end
    for b, tx in ipairs(baris) do T(tx, 34, y + 34 + (b - 0.5) * 24, 16, C.putih) end
    y = y - 10
    i = i - 1
  end
  if #msgs == 0 then T("Belum ada pesan. Tekan X untuk menulis.", 215, 400, 16, C.abu, "tengah") end
  KB(14, 768, 300, 52, 26, C.kartu)
  KB(322, 768, 94, 52, 26, C.merah); T("KIRIM", 369, 794, 17, C.putih, "tengah")
  local e = sedangMengetik and KETIK_EXT
  if e then
    T(ekor(e.teks, 17, 260), 34, 794, 17, C.putih)
  else
    T("X  Tulis pesan...", 34, 794, 17, C.abu)
  end
  petunjuk("X tulis   Kotak lokasi   O kembali")
  if tekan(203) then keLayar("lokasi") end
  if tekan(172) then ui.geser = math.min((ui.geser or 0) + 1, math.max(0, #msgs - 1)) end
  if tekan(173) then ui.geser = math.max((ui.geser or 0) - 1, 0) end
  if tekan(201) then
    local teks = ketik(false, 90)
    if teks then PHONE.kirimSms(lawan, teks); ui.geser = 0 end
  end
  if tekan(202) then ui.dibaca = nil; kembali() end
end

-- menu lokasi dari dalam obrolan (Kotak)
function LOK.menu()
  local lawan = ui.lawan
  if not lawan then kembali(); return end
  judul("Lokasi", potong(namaKontak(lawan), 15, 110))
  local function bagi(menit)
    if pesawat then lapor("Mode pesawat aktif", "warning"); return end
    kirim("lk " .. lawan .. "|" .. menit)
    ui.geser = 0
    kembali()
  end
  local items = {
    { judul = "Kirim lokasi saat ini", ikon = "ic_gps", aksi = function() bagi(0) end },
    { judul = "Lokasi live 5 menit", ikon = "ic_gps", aksi = function() bagi(5) end },
    { judul = "Lokasi live 15 menit", ikon = "ic_gps", aksi = function() bagi(15) end },
  }
  for i = #data.pesan, 1, -1 do                  -- lokasi terakhir dari lawan bicara
    local p = data.pesan[i]
    local lok = p.lawan == lawan and p.arah == "i" and LOK.baca(p.teks)
    if lok then
      local sedangLive = false
      for _, l in pairs(LOK.live) do
        if l.arah == "i" and l.lawan == lawan then lok.x, lok.y, sedangLive = l.x, l.y, true end
      end
      if LOK.tanda[lawan] and not sedangLive then
        items[#items + 1] = { judul = "Hapus tanda di peta", warna = C.merah, aksi = function() LOK.hapusTanda(lawan); kembali() end }
      end
      items[#items + 1] = { judul = "Tandai lokasinya di peta", sub = LOK.jarak(lok), ikon = "ic_gps", aksi = function()
          N.SET_NEW_WAYPOINT(lok.x + 0.0, lok.y + 0.0)
          lapor("Waypoint dipasang ke " .. namaKontak(lawan), "success")
        end }
      break
    end
  end
  for _, l in pairs(LOK.live) do
    if l.arah == "o" and l.lawan == lawan then
      items[#items + 1] = { judul = "Hentikan lokasi live", warna = C.merah, aksi = function() kirim("lx " .. lawan); kembali() end }
      break
    end
  end
  gambarDaftar(items, 108, 76, 9)
  petunjuk()
  navDaftar(items, 9)
  if ui and tekan(202) then kembali() end
end

---------------------------------------------------------------- layar: bank
local function transferKe(nomor)
  local n = ketik(true, 9)
  n = n and math.tointeger(tonumber(n))
  if not n or n < 1 then return end
  if not (BANK and BANK.saldo and BANK.kirimKe) then lapor("Bank belum siap", "error"); return end
  if BANK.saldo() < n then lapor("Saldo bank tidak cukup", "error"); return end
  transferTunggu = { nomor = nomor, n = n }
  kirim("w " .. nomor)
  lapor("Mencari penerima...", "info")
end

local function transferKeID()
  local no = ketik(true, 9)
  no = no and math.tointeger(tonumber(no))
  if not no then return end
  if not (BANK and BANK.cariPemain and BANK.kirimKe and BANK.saldo) then lapor("Bank belum siap", "error"); return end
  local p = BANK.cariPemain(no)
  if not p or no == ROLEPLAY.nomor() then lapor("Tidak ada pemain online dengan ID itu", "error"); return end
  lapor("Penerima: " .. p.nama .. " (ID " .. no .. ")", "info")
  local n = ketik(true, 9)
  n = n and math.tointeger(tonumber(n))
  if n and n > 0 then BANK.kirimKe(n, p.id) end
end

local function bank()
  judul("Bank")
  if ROLEPLAY and ROLEPLAY.mintaPapan and GetGameTimer() >= (ui.cekPapan or 0) then
    ui.cekPapan = GetGameTimer() + 2000
    ROLEPLAY.mintaPapan()                        -- daftar ID pemain online tetap segar
  end
  RR(14, 108, 402, 170, C.kartu)
  T("Saldo bank", 34, 138, 16, C.abu)
  T(uang(BANK and BANK.saldo and BANK.saldo() or 0), 34, 190, 44, C.hijau)
  local tunai = JOB and JOB.uang and JOB.uang() or 0
  T("Uang tunai " .. uang(tunai), 34, 244, 17, C.putih)
  local items = {
    { judul = "Transfer ke ID pemain", ikon = "ic_bank", aksi = transferKeID },
    { judul = "Transfer ke kontak", ikon = "ic_kontak", aksi = function() keLayar("bank_kontak") end },
  }
  gambarDaftar(items, 300, 76, 6)
  T("Transfer hanya ke pemain yang sedang online.", 215, 470, 14, C.abu, "tengah")
  petunjuk()
  navDaftar(items, 6)
  if tekan(202) then kembali() end
end

local function bankKontak()
  judul("Pilih penerima")
  local items = {}
  for _, k in ipairs(data.kontak) do
    items[#items + 1] = { judul = k.nama, sub = k.nomor, ikon = "ic_kontak", aksi = function() transferKe(k.nomor) end }
  end
  if #items == 0 then T("Belum ada kontak.", 215, 300, 17, C.abu, "tengah") end
  gambarDaftar(items, 108, 76, 9)
  petunjuk()
  navDaftar(items, 9)
  if tekan(202) then kembali() end
end

---------------------------------------------------------------- layar: twitter / yellow pages
local function feed(jenis)
  local isTwit = jenis == "twitter"
  judul(isTwit and "Twitter" or "Yellow Pages")
  local sumber = isTwit and data.twitter or data.yellow
  if GetGameTimer() - (data.tFeed or -100000) > 8000 then data.tFeed = GetGameTimer(); kirim("tl") end   -- segarkan selama layar terbuka
  local items = { { judul = isTwit and "+ Cuit baru" or "+ Pasang iklan", warna = isTwit and C.twit or hex(0xf5d300), aksi = function()
      local teks = ketik(false, 90)
      if teks then kirim((isTwit and "t " or "y ") .. teks) end
    end } }
  for i = #sumber, 1, -1 do
    local p = sumber[i]
    if isTwit then
      items[#items + 1] = { judul = "@" .. p.nama, sub = p.teks, ikon = "ic_twitter" }
    else
      items[#items + 1] = { judul = p.nama .. "  " .. p.nomor, sub = p.teks, ikon = "ic_yellow", aksi = function() menuKontak({ nomor = p.nomor, nama = p.nama }) end }
    end
  end
  gambarDaftar(items, 108, 76, 9)
  petunjuk(isTwit and "X pilih    O kembali" or "X telepon / pesan    O kembali")
  navDaftar(items, 9)
  if tekan(202) then kembali() end
end

---------------------------------------------------------------- layar: darkchat (iklan gelap anonim)
function LOK.darkchat()
  judul("DarkChat")
  if GetGameTimer() - (data.tDark or -100000) > 5000 then data.tDark = GetGameTimer(); kirim("dl") end
  local n = #data.dark
  ui.geser = math.max(0, math.min(ui.geser or 0, n - 1))
  local y, i = 752, n - ui.geser
  while i >= 1 do
    local p = data.dark[i]
    local baris = bungkus(p.teks, 33)
    local h = #baris * 24 + 46
    if y - h < 112 then break end
    y = y - h
    KB(16, y, 398, h, 16, hex(0x24553a))
    KB(18, y + 2, 394, h - 4, 14, hex(0x10161a))
    T(p.nama, 34, y + 21, 16, C.hijau)
    local menit = floor((p.ts + 7 * 3600) / 60) % 1440            -- jam WIB
    T(string.format("%02d:%02d", floor(menit / 60), menit % 60), 396, y + 21, 14, C.abu, "kanan")
    for b, tx in ipairs(baris) do T(tx, 34, y + 34 + (b - 0.5) * 24, 16, C.putih) end
    y = y - 10
    i = i - 1
  end
  if n == 0 then T("Belum ada iklan gelap.", 215, 400, 16, C.abu, "tengah") end
  KB(14, 768, 300, 52, 26, C.kartu)
  KB(322, 768, 94, 52, 26, C.merah); T("KIRIM", 369, 794, 17, C.putih, "tengah")
  local e = sedangMengetik and KETIK_EXT
  if e then T(ekor(e.teks, 17, 260), 34, 794, 17, C.putih)
  else T("X  Pesan terenkripsi...", 34, 794, 17, C.abu) end
  petunjuk("X tulis    Atas/bawah gulir    O kembali")
  if tekan(172) then ui.geser = ui.geser + 1 end
  if tekan(173) then ui.geser = ui.geser - 1 end
  if tekan(201) then
    local teks = ketik(false, 90)
    if teks then
      if pesawat then lapor("Mode pesawat aktif", "warning")
      else kirim("dk " .. teks); data.tDark = GetGameTimer(); if ui then ui.geser = 0 end end
    end
  end
  if ui and tekan(202) then kembali() end
end

---------------------------------------------------------------- layar: kalkulator
local KAL = { { "C", "+/-", "%", "/" }, { "7", "8", "9", "x" }, { "4", "5", "6", "-" }, { "1", "2", "3", "+" }, { "0", "00", ".", "=" } }
local kal = { tampil = "0", a = nil, op = nil, baru = true }

local function fmt(x)
  local s = string.format("%.10g", x)
  if #s > 12 then s = string.format("%.6g", x) end
  return s
end

local function hitung(a, op, b)
  if op == "+" then return a + b elseif op == "-" then return a - b
  elseif op == "x" then return a * b
  elseif op == "/" then if b == 0 then return nil end return a / b end
  return b
end

local function kalTekan(k)
  if k:match("^%d+$") or k == "." then
    if kal.baru then kal.tampil = (k == ".") and "0." or (k:gsub("^0+$", "0")); kal.baru = false
    elseif k == "." then if not kal.tampil:find("%.") then kal.tampil = kal.tampil .. "." end
    elseif #kal.tampil < 12 then kal.tampil = (kal.tampil == "0") and k:gsub("^0+$", "0") or kal.tampil .. k end
  elseif k == "C" then kal = { tampil = "0", baru = true }
  elseif k == "+/-" then
    local v = tonumber(kal.tampil) or 0
    kal.tampil = fmt(-v)
  elseif k == "%" then kal.tampil = fmt((tonumber(kal.tampil) or 0) / 100); kal.baru = true
  elseif k == "=" or k == "+" or k == "-" or k == "x" or k == "/" then
    local v = tonumber(kal.tampil) or 0
    if kal.op and kal.a and not kal.baru then
      local r = hitung(kal.a, kal.op, v)
      if r == nil then kal = { tampil = "Error", baru = true }; return end
      kal.a, kal.tampil = r, fmt(r)
    else
      kal.a = v
    end
    kal.op = (k ~= "=") and k or nil
    if k == "=" then kal.a = nil end
    kal.baru = true
  end
end

local function kalkulator()
  statusBar()
  RR(14, 70, 402, 150, C.kartu)
  T(kal.tampil, 400, 170, #kal.tampil > 9 and 40 or 56, C.putih, "kanan")
  if kal.op then T(fmt(kal.a or 0) .. " " .. kal.op, 400, 105, 17, C.abu, "kanan") end
  for bar = 1, 5 do
    for kol = 1, 4 do
      local k = KAL[bar][kol]
      local idx = (bar - 1) * 4 + kol
      local x, y = 14 + (kol - 1) * 102, 240 + (bar - 1) * 112
      local warna = (kol == 4) and C.oranye or (bar == 1) and C.abu or C.tombol
      if idx == ui.sel then RR(x - 5, y - 5, 98, 98, C.putih, 80) end
      RR(x, y, 88, 88, warna)
      T(k, x + 44, y + 44, 30, C.putih, "tengah")
    end
  end
  petunjuk("X tekan    O kembali")
  if tekan(172) then ui.sel = ui.sel - 4; if ui.sel < 1 then ui.sel = ui.sel + 20 end end
  if tekan(173) then ui.sel = ui.sel + 4; if ui.sel > 20 then ui.sel = ui.sel - 20 end end
  if tekan(174) then ui.sel = ui.sel - 1; if ui.sel < 1 then ui.sel = 20 end end
  if tekan(175) then ui.sel = ui.sel + 1; if ui.sel > 20 then ui.sel = 1 end end
  if tekan(201) then kalTekan(KAL[floor((ui.sel - 1) / 4) + 1][(ui.sel - 1) % 4 + 1]) end
  if tekan(202) then kembali() end
end

---------------------------------------------------------------- layar: GPS
-- GPS > Kendaraan saya: kendaraan pribadi di luar garasi (tandai posisinya) dan yang di impound (tandai asuransi terdekat).
-- Ditaruh di tabel LOK supaya tidak menambah variabel local di file ini.
function LOK.gpsKendaraan()
  judul("Kendaraan Saya")
  local items = {}
  local daftar = GARASI and GARASI.kendaraanGps and GARASI.kendaraanGps() or {}
  for _, st in ipairs({ "luar", "hilang" }) do
    for _, k in ipairs(daftar) do
      if k.status == st then
        local it = { judul = k.plat .. " - " .. k.nama, ikon = "ic_gps" }
        if st == "hilang" then
          local px, py = posisi()
          local nama, x, y = GARASI.asuransiTerdekat(px, py)
          it.sub, it.subWarna = "Impound - " .. nama .. ", " .. LOK.jarak({ x = x, y = y }), C.oranye
          it.aksi = function()
            N.SET_NEW_WAYPOINT(x + 0.0, y + 0.0)
            lapor("Tujuan GPS: " .. nama .. " (ambil " .. k.plat .. ")", "success")
          end
        elseif k.x then
          it.sub = "Di luar garasi - " .. LOK.jarak(k)
          it.aksi = function()
            N.SET_NEW_WAYPOINT(k.x + 0.0, k.y + 0.0)
            lapor("Tujuan GPS: " .. k.nama .. " " .. k.plat, "success")
          end
        else
          it.sub = "Di luar garasi - mencari posisi..."
          it.aksi = function() lapor("Posisi " .. k.plat .. " belum diterima dari server", "warning") end
        end
        items[#items + 1] = it
      end
    end
  end
  if #items == 0 then
    T("Semua kendaraanmu ada di garasi.", 215, 400, 16, C.abu, "tengah")
  end
  gambarDaftar(items, 108, 76, 9)
  petunjuk()
  navDaftar(items, 9)
  if ui and tekan(202) then kembali() end
end

local function gps()
  judul("GPS")
  local items = { { judul = "Kendaraan saya", sub = "Di luar garasi dan impound", ikon = "ic_gps",
                    aksi = function() keLayar("gps_kendaraan") end } }
  for _, l in ipairs(LOKASI) do
    items[#items + 1] = { judul = l[1], ikon = "ic_gps", aksi = function()
        N.SET_NEW_WAYPOINT(l[2] + 0.0, l[3] + 0.0)
        lapor("Tujuan GPS: " .. l[1], "success")
      end }
  end
  items[#items + 1] = { judul = "Hapus tujuan GPS", warna = C.merah, aksi = function()
      N.SET_WAYPOINT_OFF()
      lapor("Tujuan GPS dihapus", "info")
    end }
  gambarDaftar(items, 108, 76, 9)
  petunjuk()
  navDaftar(items, 9)
  if tekan(202) then kembali() end
end

---------------------------------------------------------------- layar: setelan
local function setelan()
  judul("Setelan")
  local items = {
    { judul = "Nomor saya", sub = data.nomor or "belum tersambung", ikon = "ic_setelan" },
    { judul = "Wallpaper", kanan = "< " .. tostring(data.bg) .. " / " .. WALLPAPER_JUMLAH .. " >", ikon = "ic_setelan", aksi = function()
        data.bg = data.bg % WALLPAPER_JUMLAH + 1
        kirim("bg " .. data.bg)
      end },
    { judul = "Mode pesawat", kanan = pesawat and "Aktif" or "Mati", ikon = "ic_setelan", aksi = function()
        pesawat = not pesawat
        if pesawat then tutupPanggilan(); kirim("lx *") end
      end },
    { judul = "Nada dering dan notifikasi", kanan = senyap and "Mati" or "Aktif", ikon = "ic_setelan", aksi = function() senyap = not senyap end },
    { judul = "Sinkron ulang dengan server", ikon = "ic_setelan", aksi = function() kirim("n"); lapor("Menyinkronkan...", "info") end },
  }
  gambarDaftar(items, 108, 76, 9)
  petunjuk("X ubah    O kembali")
  navDaftar(items, 9)
  if ui.sel == 2 then
    if tekan(174) then data.bg = (data.bg - 2) % WALLPAPER_JUMLAH + 1; kirim("bg " .. data.bg) end
    if tekan(175) then data.bg = data.bg % WALLPAPER_JUMLAH + 1; kirim("bg " .. data.bg) end
  end
  if tekan(202) then kembali() end
end

---------------------------------------------------------------- layar: kamera
-- Viewfinder layar penuh memakai kamera script (stik kanan = lihat, stik kiri = jalan tetap bisa).
-- Selfie: stik kanan geser bidikan, D-pad atas / bawah dekat / jauh.
-- X jepret, Segitiga belakang / selfie, kiri / kanan (atau L1 / R1) ganti filter, O kembali ke ponsel.
-- Nama timecycle modifier di FILTER adalah filter kamera ponsel bawaan GTA; kalau satu nama tidak dikenal game, filter itu tampil seperti Normal.
local function namaLokasi()
  local x, y = posisi()
  local terbaik, jarak = nil, 700.0
  for _, l in ipairs(LOKASI) do
    local d = math.sqrt((l[2] - x) ^ 2 + (l[3] - y) ^ 2)
    if d < jarak then terbaik, jarak = l[1], d end
  end
  return bersih(terbaik and ("Dekat " .. terbaik) or "Los Santos", 30)
end

local function layarRect(x, y, w, h, r, g, b, a) N.DRAW_RECT(x + w / 2, y + h / 2, w, h, r, g, b, a or 255) end

local function layarTeks(txt, x, y, skala, c, tengah)
  N.SET_TEXT_FONT(4); N.SET_TEXT_SCALE(0.0, skala)
  c = c or C.putih
  N.SET_TEXT_COLOUR(c[1], c[2], c[3], 255)
  if tengah then N.SET_TEXT_CENTRE(true) end
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(txt)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y, 0)
end

local function layarBulat(cx, cy, tinggi, c, a)
  if dictSiap("phone_ui") then
    N.DRAW_SPRITE("phone_ui", "bulat", cx, cy, tinggi / ASPECT, tinggi, 0.0, c[1], c[2], c[3], a or 255)
  else
    N.DRAW_RECT(cx, cy, tinggi / ASPECT, tinggi, c[1], c[2], c[3], a or 255)
  end
end

local function kamFilter(arah)
  kam.filter = (kam.filter - 1 + arah) % #FILTER + 1
  local m = FILTER[kam.filter][2]
  if m then N.SET_TIMECYCLE_MODIFIER(m); kam.filterAktif = true
  elseif kam.filterAktif then N.CLEAR_TIMECYCLE_MODIFIER(); kam.filterAktif = false end
end

-- foto sungguhan lewat fungsi Snapmatic bawaan game: ambil gambar -> simpan ke Galeri GTA -> salinan kecil untuk ditampilkan di ponsel.
-- Status native: 0 = berhasil, 1 = masih proses, 2 = gagal.
local memotret = false
local fotoMemori = nil          -- { jam, filter } foto yang salinannya masih ada di memori game (hanya foto terakhir)

local function tungguFoto(cekStatus)
  local t = GetGameTimer()
  while GetGameTimer() - t < 8000 do
    local st = cekStatus()
    if st == 0 then return true end
    if st == 2 then return false end
    Wait(0)
  end
  return false
end

local function ambilGambar(jam, filter)
  memotret = true
  CreateThread(function()
    local ok, e = pcall(function()
      Wait(100)                                   -- tunggu bingkai dan tombol hilang dari layar
      N.FREE_MEMORY_FOR_HIGH_QUALITY_PHOTO()
      if not (ya(N.BEGIN_TAKE_HIGH_QUALITY_PHOTO()) and tungguFoto(N.GET_STATUS_OF_TAKE_HIGH_QUALITY_PHOTO)) then
        memotret = false; lapor("Gagal mengambil gambar", "error"); return
      end
      memotret = false
      local tersimpan = ya(N.SAVE_HIGH_QUALITY_PHOTO(0)) and tungguFoto(N.GET_STATUS_OF_SAVE_HIGH_QUALITY_PHOTO)
      fotoMemori = nil
      N.FREE_MEMORY_FOR_LOW_QUALITY_PHOTO()
      if ya(N.BEGIN_CREATE_LOW_QUALITY_COPY_OF_PHOTO(0)) and tungguFoto(N.GET_STATUS_OF_CREATE_LOW_QUALITY_COPY_OF_PHOTO) then
        fotoMemori = { jam = jam, filter = filter }
      end
      N.FREE_MEMORY_FOR_HIGH_QUALITY_PHOTO()
      lapor(tersimpan and "Foto tersimpan di Galeri GTA" or "Foto tidak bisa disimpan ke Galeri GTA", tersimpan and "success" or "error")
    end)
    memotret = false
    if not ok and log then log("kamera: " .. tostring(e)) end
  end)
end

-- album: semua foto yang tersimpan di Galeri GTA (lama dan baru), dimuat satu per satu dari penyimpanan game
local album = { slot = {}, i = 1, sibuk = false, pesan = "", tampil = false }

local function albumMuat(arah)          -- arah nil = baca ulang daftar, mulai dari foto pertama di daftar
  if album.sibuk or memotret then return end
  album.sibuk, album.tampil, album.pesan = true, false, "Memuat foto..."
  CreateThread(function()
    local ok, e = pcall(function()
      if not arah then
        album.slot, album.i = {}, 1
        N.CLEAR_STATUS_OF_SORTED_LIST_OPERATION()
        local daftarOk = ya(N.QUEUE_OPERATION_TO_CREATE_SORTED_LIST_OF_PHOTOS(false))
          and tungguFoto(function() return N.GET_STATUS_OF_SORTED_LIST_OPERATION(false) end)
        if not daftarOk then album.pesan = "Galeri GTA tidak bisa dibaca"; return end
        for slot = 0, (tonumber(N.GET_MAXIMUM_NUMBER_OF_PHOTOS()) or 0) - 1 do
          if ya(N.DOES_THIS_PHOTO_SLOT_CONTAIN_A_VALID_PHOTO(slot)) then album.slot[#album.slot + 1] = slot end
        end
      elseif #album.slot > 0 then
        album.i = (album.i - 1 + arah) % #album.slot + 1
      end
      local slot = album.slot[album.i]
      if not slot then album.pesan = "Belum ada foto di Galeri GTA"; return end
      fotoMemori = nil
      N.FREE_MEMORY_FOR_LOW_QUALITY_PHOTO()
      N.FREE_MEMORY_FOR_HIGH_QUALITY_PHOTO()
      if ya(N.LOAD_HIGH_QUALITY_PHOTO(slot))
        and tungguFoto(function() return N.GET_LOAD_HIGH_QUALITY_PHOTO_STATUS(slot) end)
        and ya(N.BEGIN_CREATE_LOW_QUALITY_COPY_OF_PHOTO(0))
        and tungguFoto(N.GET_STATUS_OF_CREATE_LOW_QUALITY_COPY_OF_PHOTO) then
        album.tampil, album.pesan = true, ""
      else
        album.pesan = "Foto ini gagal dimuat"
      end
      N.FREE_MEMORY_FOR_HIGH_QUALITY_PHOTO()
    end)
    album.sibuk = false
    if not ok then album.pesan = "Foto gagal dimuat"; if log then log("album: " .. tostring(e)) end end
  end)
end

local function jepret()
  local now = GetGameTimer()
  if #data.foto >= MAKS_FOTO then lapor("Galeri penuh (" .. MAKS_FOTO .. " foto). Hapus foto lama dulu.", "error"); return end
  if memotret or album.sibuk or now - kam.tJepret < 2500 then return end
  kam.tJepret, kam.flash = now, now
  bunyi("Camera_Shoot", "Phone_SoundSet_Franklin")
  local hh, mm = JAM_NYATA()
  local jam = hh * 60 + mm
  kirim(string.format("f+ %d|%d|%d|%s", kam.filter, jam, kam.selfie and 1 or 0, namaLokasi()))
  ambilGambar(jam, kam.filter)
end

-- kamera script: belakang = dari depan wajah ke arah pandang, selfie = dari depan karakter menghadap wajah
local function kamPosisi()
  local ped = N.PLAYER_PED_ID()
  local hx, hy, hz = N.GET_PED_BONE_COORDS(ped, 31086, 0.0, 0.0, 0.0)     -- tulang kepala
  if kam.selfie then
    local d = 0.9 * kam.jarak
    local x, y, z = N.GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS(ped, math.sin(kam.geserX) * d, math.cos(kam.geserX) * d, 0.0)
    N.SET_CAM_COORD(kam.cam, x, y, hz + 0.05 + kam.geserY * 0.5)
    N.POINT_CAM_AT_COORD(kam.cam, hx, hy, hz)
    N.SET_CAM_FOV(kam.cam, 55.0)
  else
    local rx, _, rz = N.GET_GAMEPLAY_CAM_ROT(2)               -- arah pandang tetap diatur stik kanan
    local a = math.rad(rz)
    N.STOP_CAM_POINTING(kam.cam)
    N.SET_CAM_COORD(kam.cam, hx - math.sin(a) * 0.35, hy + math.cos(a) * 0.35, hz + 0.05)
    N.SET_CAM_ROT(kam.cam, rx, 0.0, rz, 2)
    N.SET_CAM_FOV(kam.cam, 50.0)
    N.SET_ENTITY_LOCALLY_INVISIBLE(ped)                       -- badanku tidak menutupi lensa (pemain lain tetap melihatku)
  end
end

local function kamera()
  if not kam then
    kam = { selfie = false, filter = 1, geserX = 0.0, geserY = 0.0, jarak = 1.0, flash = -10000, tJepret = -10000 }
    kam.cam = N.CREATE_CAM("DEFAULT_SCRIPTED_CAMERA", true)
    pcall(function() N.SET_CAM_NEAR_CLIP(kam.cam, 0.05) end)   -- tidak tersedia di 1.59: diabaikan
    kamPosisi()
    N.SET_CAM_ACTIVE(kam.cam, true)
    N.RENDER_SCRIPT_CAMS(true, false, 0, true, true)
  end
  local now = GetGameTimer()
  N.HIDE_HUD_AND_RADAR_THIS_FRAME()
  kamAnim(now)

  -- lihat + jalan tetap hidup walau semua kontrol dimatikan oleh loop ponsel
  N.ENABLE_CONTROL_ACTION(0, 30, true); N.ENABLE_CONTROL_ACTION(0, 31, true)
  if not kam.selfie then
    N.ENABLE_CONTROL_ACTION(0, 1, true); N.ENABLE_CONTROL_ACTION(0, 2, true)
  else
    -- selfie: stik kanan geser bidikan, D-pad atas / bawah dekat / jauh
    local ax = tonumber(N.GET_DISABLED_CONTROL_NORMAL(0, 220)) or 0.0
    local ay = tonumber(N.GET_DISABLED_CONTROL_NORMAL(0, 221)) or 0.0
    if math.abs(ax) > 0.12 then
      kam.geserX = math.max(-1.0, math.min(1.0, kam.geserX + ax * 0.02))
    end
    if math.abs(ay) > 0.12 then
      kam.geserY = math.max(-1.0, math.min(1.0, kam.geserY - ay * 0.02))
    end
    local d = (tahan(173) and 0.01 or 0.0) - (tahan(172) and 0.01 or 0.0)
    if d ~= 0.0 then
      kam.jarak = math.max(0.6, math.min(1.6, kam.jarak + d))
    end
  end

  kamPosisi()

  if memotret then return end       -- layar bersih selagi gambar diambil

  -- bingkai
  local L, R_, A, B = 0.05, 0.95, 0.07, 0.80
  local tebal, panjang = 0.003, 0.028
  local tx = tebal / ASPECT
  for _, kx in ipairs({ L, R_ }) do
    for _, ky in ipairs({ A, B }) do
      local ax = (kx == L) and kx or (kx - panjang / ASPECT)
      local ay = (ky == A) and ky or (ky - tebal)
      layarRect(ax, ay, panjang / ASPECT, tebal, 255, 255, 255, 230)                    -- garis mendatar sudut
      local vx = (kx == L) and kx or (kx - tx)
      local vy = (ky == A) and ky or (ky - panjang)
      layarRect(vx, vy, tx, panjang, 255, 255, 255, 230)                                -- garis tegak sudut
    end
  end
  for i = 1, 2 do                                                                      -- grid sepertiga
    layarRect(L + (R_ - L) * i / 3, A, tx * 0.5, B - A, 255, 255, 255, 45)
    layarRect(L, A + (B - A) * i / 3, R_ - L, tebal * 0.5, 255, 255, 255, 45)
  end

  -- bar atas / bawah
  layarRect(0, 0, 1, 0.045, 0, 0, 0, 150)
  layarTeks(kam.selfie and "SELFIE" or "KAMERA", 0.5, 0.008, 0.38, C.putih, true)
  layarTeks(string.format("%02d:%02d", JAM_NYATA()), 0.06, 0.008, 0.36, C.putih)
  layarTeks(#data.foto .. " / " .. MAKS_FOTO, 0.90, 0.008, 0.36, C.putih)
  layarRect(0, 0.84, 1, 0.16, 0, 0, 0, 170)
  layarTeks("< " .. FILTER[kam.filter][1] .. " >", 0.5, 0.848, 0.42, C.putih, true)
  layarBulat(0.5, 0.925, 0.085, C.putih, 255)
  layarBulat(0.5, 0.925, 0.068, hex(0x1c1c1e), 255)
  layarBulat(0.5, 0.925, 0.058, (now - kam.tJepret < 2500) and C.abu or C.putih, 255)
  layarTeks("Kiri/kanan filter    Segitiga selfie    O kembali", 0.5, 0.963, 0.30, C.abu, true)
  layarTeks("X", 0.5 - 0.004, 0.906, 0.34, C.hitam)

  -- kilat
  local dt = now - kam.flash
  if dt < 350 then layarRect(0, 0, 1, 1, 255, 255, 255, math.floor(235 * (1 - dt / 350))) end

  if tekan(201) then jepret() end
  if tekan(174) or tekan(205) then kamFilter(-1) end
  if tekan(175) or tekan(206) then kamFilter(1) end
  if tekan(204) then
    kam.selfie = not kam.selfie
  end
  if tekan(202) then kembali() end
end

---------------------------------------------------------------- layar: galeri
local function fotoGambar(f, x, y, w, h)      -- x, y, w, h dalam pp relatif ke layar ponsel
  if f.tekstur and dictSiap("phone_foto") then
    N.DRAW_SPRITE("phone_foto", "f" .. f.id, SX0 + nx(x + w / 2), SY0 + ny(y + h / 2), nx(w), ny(h), 0.0, 255, 255, 255, 255)
    return true
  end
  local fl = FILTER[f.filter] or FILTER[1]
  R(x, y, w, h, hex(fl[3]))
  R(x, y + h * 0.62, w, h * 0.38, C.hitam, 90)
  return false
end

local function jamTeks(m) return string.format("%02d:%02d", floor(m / 60) % 24, m % 60) end

local function galeri()
  judul("Galeri", #data.foto .. "/" .. MAKS_FOTO)
  local daftar = {}
  for i = #data.foto, 1, -1 do daftar[#daftar + 1] = data.foto[i] end      -- terbaru dulu
  local n = #daftar
  if n == 0 then
    T("Belum ada foto.", 215, 380, 20, C.abu, "tengah")
    T("Ambil foto lewat aplikasi Kamera.", 215, 416, 15, C.abu, "tengah")
    petunjuk("Kotak gambar foto    O kembali")
    if tekan(203) then keLayar("album"); albumMuat() end
    if tekan(202) then kembali() end
    return
  end
  if ui.sel > n then ui.sel = n end
  if ui.sel < 1 then ui.sel = 1 end
  local BARIS = 5
  local baris = floor((ui.sel - 1) / 3)
  if baris < ui.off then ui.off = baris end
  if baris > ui.off + BARIS - 1 then ui.off = baris - BARIS + 1 end
  for bar = 0, BARIS - 1 do
    for kol = 0, 2 do
      local i = (ui.off + bar) * 3 + kol + 1
      local f = daftar[i]
      if f then
        local x, y = 14 + kol * 134, 108 + bar * 134
        if i == ui.sel then R(x - 4, y - 4, 132, 132, C.putih) end
        local gambar = fotoGambar(f, x, y, 124, 124)
        if not gambar then
          T("#" .. f.id, x + 8, y + 18, 14, C.putih)
          T(jamTeks(f.jam), x + 8, y + 108, 15, C.putih)
          T((FILTER[f.filter] or FILTER[1])[1], x + 116, y + 108, 12, C.putih, "kanan")
        end
      end
    end
  end
  petunjuk("X buka    Kotak gambar foto    O kembali")
  if tekan(203) then keLayar("album"); albumMuat(); return end
  if tekan(172) then ui.sel = math.max(1, ui.sel - 3) end
  if tekan(173) then ui.sel = math.min(n, ui.sel + 3) end
  if tekan(174) then ui.sel = math.max(1, ui.sel - 1) end
  if tekan(175) then ui.sel = math.min(n, ui.sel + 1) end
  if tekan(201) then ui.fotoId = daftar[ui.sel].id; keLayar("foto") end
  if tekan(202) then kembali() end
end

local function fotoDetail()
  local daftar = {}
  for i = #data.foto, 1, -1 do daftar[#daftar + 1] = data.foto[i] end
  local idx
  for i, f in ipairs(daftar) do if f.id == ui.fotoId then idx = i; break end end
  if not idx then kembali(); return end
  local f = daftar[idx]
  statusBar()
  T("Foto #" .. f.id, 215, 70, 22, C.putih, "tengah")
  fotoGambar(f, 15, 100, 400, 400)
  local terbaru = daftar[1]
  local adaGambar = fotoMemori and f == terbaru and f.jam == fotoMemori.jam and f.filter == fotoMemori.filter
  if not (f.tekstur and dictSiap("phone_foto")) then
    T("(gambar foto belum tersedia di server;", 215, 292, 14, C.putih, "tengah", 200)
    T("yang tampil hanya catatan foto)", 215, 316, 14, C.putih, "tengah", 200)
  end
  RR(14, 516, 402, 150, C.kartu)
  T(potong(f.lokasi, 20, 380), 34, 546, 20, C.putih)
  T("Jam " .. jamTeks(f.jam) .. "    " .. (f.selfie and "Selfie" or "Kamera belakang"), 34, 586, 16, C.abu)
  T("Filter: " .. (FILTER[f.filter] or FILTER[1])[1], 34, 622, 16, C.abu)
  T((idx) .. " / " .. #daftar, 400, 546, 15, C.abu, "kanan")
  if ui.hapusTunggu and GetGameTimer() - ui.hapusTunggu < 3000 then
    RR(14, 690, 402, 60, C.merah)
    T("Tekan Kotak lagi untuk menghapus", 215, 720, 17, C.putih, "tengah")
  else
    ui.hapusTunggu = nil
  end
  petunjuk(adaGambar and "X lihat gambar    Kotak hapus    O kembali" or "Kiri/kanan foto lain    Kotak hapus    O kembali")
  if adaGambar and tekan(201) then keLayar("lihatfoto"); return end
  if tekan(174) and idx < #daftar then ui.fotoId = daftar[idx + 1].id; ui.hapusTunggu = nil end
  if tekan(175) and idx > 1 then ui.fotoId = daftar[idx - 1].id; ui.hapusTunggu = nil end
  if tekan(203) then
    if ui.hapusTunggu then kirim("f- " .. f.id); ui.hapusTunggu = nil
    else ui.hapusTunggu = GetGameTimer() end
  end
  if tekan(202) then ui.hapusTunggu = nil; kembali() end
end

---------------------------------------------------------------- layar: layanan (panggil job whitelist)
-- X = tulis pesan. Lokasi dikirim lewat paket job "layanan <job> <x> <y> <z> <nomor>", teksnya lewat "layanan_pesan <job> <teks>",
-- ke SEMUA pemain; hanya anggota job itu yang sedang duty bereaksi (job.lua). Tidak ada telepon suara. Kotak = batalkan.
local SERVIS = {
  { id = 1, nomor = "911", nama = "Polisi",   sub = "Kejahatan, keributan, kecelakaan", warna = hex(0x2f6fd6), huruf = "P" },
  { id = 3, nomor = "912", nama = "Medis",    sub = "Ambulans, pasien terluka",         warna = hex(0xd9382f), huruf = "M" },
  { id = 2, nomor = "913", nama = "Mechanic", sub = "Mobil rusak, derek",               warna = hex(0xe08a1e), huruf = "K" },
  { id = 4, nomor = "914", nama = "Taxi",     sub = "Jemput ke lokasimu",               warna = hex(0xe6c619), huruf = "T" },
  { id = 5, nomor = "915", nama = "Pedagang", sub = "Panggil pedagang ke lokasimu",     warna = hex(0x2fa86b), huruf = "D" },
}
local layanan = {}   -- [job id] = { status = "kirim" | "terima", at = waktu }
local layananAkhir = -100000

function PHONE.layananDiterima(id)
  local l = id and layanan[id]
  if not l or l.status == "terima" then return end
  if GetGameTimer() - l.at > 120000 then return end
  l.status = "terima"
  for _, v in ipairs(SERVIS) do
    if v.id == id then lapor(v.nama .. " menerima panggilanmu\nunit menuju lokasimu", "success"); break end
  end
  bunyi("Text_Arrive_Tone")
end

local function batalLayanan(v)
  if not layanan[v.id] then return end
  layanan[v.id] = nil
  if ROLEPLAY and ROLEPLAY.kirimJob then ROLEPLAY.kirimJob("layanan_batal", "*") end
  lapor("Panggilan " .. v.nama .. " dibatalkan", "info")
end

-- kirim pesan ke layanan: teks + lokasi ke petugas yang sedang duty (tanpa telepon suara)
local function pesanLayanan(v)
  if pesawat then lapor("Mode pesawat aktif", "warning"); return end
  local now = GetGameTimer()
  if now - layananAkhir < LAYANAN_JEDA_MS then
    lapor("Tunggu " .. math.ceil((LAYANAN_JEDA_MS - (now - layananAkhir)) / 1000) .. " detik sebelum mengirim lagi", "warning")
    return
  end
  if not (ROLEPLAY and ROLEPLAY.kirimJob) then lapor("Server belum siap", "error"); return end
  local teks = ketik(false, 60)
  if not teks then return end
  teks = teks:gsub("[^A-Za-z0-9_ .,%-]", "")            -- karakter yang diterima relay untuk paket job
  teks = teks:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
  if teks == "" then lapor("Pesan kosong", "warning"); return end
  local x, y, z = posisi()
  local nomor = (data.nomor and data.nomor:match("^%d+$")) or "0"
  ROLEPLAY.kirimJob(string.format("layanan %d %d %d %d %s", v.id, floor(x + 0.5), floor(y + 0.5), floor(z + 0.5), nomor), "*")
  ROLEPLAY.kirimJob(string.format("layanan_pesan %d %s", v.id, teks), "*")
  layanan[v.id], layananAkhir = { status = "kirim", at = GetGameTimer() }, GetGameTimer()
  lapor("Pesan ke " .. v.nama .. " terkirim", "success")
end

local function layarLayanan()
  judul("Layanan", "kirim pesan ke petugas")
  local now = GetGameTimer()
  local items = {}
  for _, v in ipairs(SERVIS) do
    local l = layanan[v.id]
    if l and now - l.at >= 300000 then layanan[v.id], l = nil, nil end
    local it = { judul = v.nama .. "  " .. v.nomor, sub = v.sub, badge = { v.warna, v.huruf }, aksi = function() pesanLayanan(v) end }
    if l and l.status == "terima" then it.kanan, it.kananWarna = "Diterima", C.hijau
    elseif l and now - l.at > 60000 then it.kanan, it.kananWarna = "Belum ada", C.oranye
    elseif l then it.kanan, it.kananWarna = "Menunggu", C.oranye end
    items[#items + 1] = it
  end
  gambarDaftar(items, 116, 80, 8)
  RR(14, 530, 402, 116, C.kartu)
  T("Cara kerja", 34, 556, 16, C.putih)
  T("X: tulis pesan ke petugas yang sedang duty.", 34, 584, 14, C.abu)
  T("Lokasimu ikut terkirim (waypoint).", 34, 606, 14, C.abu)
  T("Kotak: batalkan pesan yang sedang menunggu.", 34, 628, 14, C.abu)
  petunjuk("X pesan    Kotak batal    O kembali")
  navDaftar(items, 8)
  if tekan(203) and SERVIS[ui.sel] then batalLayanan(SERVIS[ui.sel]) end
  if tekan(202) then kembali() end
end

---------------------------------------------------------------- buka / tutup
local function lihatFoto()
  if not fotoMemori then kembali(); return end
  N.HIDE_HUD_AND_RADAR_THIS_FRAME()
  N.DRAW_LOW_QUALITY_PHOTO_TO_PHONE(false, 0)
  layarTeks("O kembali", 0.5, 0.955, 0.34, C.putih, true)
  if tekan(202) then kembali() end
end

local function layarAlbum()
  N.HIDE_HUD_AND_RADAR_THIS_FRAME()
  if album.tampil then
    N.DRAW_LOW_QUALITY_PHOTO_TO_PHONE(false, 0)
  else
    layarRect(0, 0, 1, 1, 0, 0, 0, 230)
    layarTeks(album.pesan, 0.5, 0.48, 0.45, C.putih, true)
  end
  local nomor = #album.slot > 0 and (album.i .. " / " .. #album.slot .. "    ") or ""
  layarTeks(nomor .. "Kiri/kanan foto lain    O kembali", 0.5, 0.955, 0.34, C.putih, true)
  if tekan(174) then albumMuat(-1) end
  if tekan(175) then albumMuat(1) end
  if tekan(202) then kembali() end
end

local LAYAR = {
  home = home, telepon = telepon, panggilan = layarPanggilan, kontak = kontak, kontak_aksi = kontakAksi, pesan = pesan, thread = thread,
  pilih_kontak = pilihKontak, lokasi = LOK.menu,
  bagi = layarBagi, nomor_masuk = layarNomorMasuk, nomor_aksi = layarNomorAksi,
  bank = bank, bank_kontak = bankKontak, darkchat = function() LOK.darkchat() end, twitter = function() feed("twitter") end, yellow = function() feed("yellow") end,
  kalkulator = kalkulator, gps = gps, gps_kendaraan = LOK.gpsKendaraan, setelan = setelan, kamera = kamera, galeri = galeri, foto = fotoDetail, lihatfoto = lihatFoto, album = layarAlbum, layanan = layarLayanan,
}

local function bisaBuka()
  if not aktif() or sekarat() then return false end
  if MDT and MDT.terbuka() then return false end
  if BENSIN and BENSIN.terbuka() then return false end
  if BANK and BANK.terbuka and BANK.terbuka() then return false end
  if INVENTORY and INVENTORY.terbuka and INVENTORY.terbuka() then return false end
  if PERLU_PONSEL and INVENTORY and INVENTORY.jumlah and INVENTORY.jumlah("ponsel") < 1 and not panggil then
    lapor("Kamu tidak punya ponsel", "error")
    return false
  end
  return true
end

function PHONE.buka(layar)
  if ui then
    if layar and ui.layar ~= layar then kamBersih(); ui.layar, ui.sel, ui.off, ui.riwayat = layar, 1, 0, {} end
    return
  end
  if not bisaBuka() then return end
  hitungLayout()
  blokirSampai = GetGameTimer() + 250                       -- tekan pembuka (D-pad atas / KOTAK) tidak ikut memilih aplikasi
  ui = { layar = layar or "home", sel = 1, off = 0, riwayat = {}, tBuka = GetGameTimer() }
  if layar and layar ~= "home" then ui.riwayat = { { layar = "home", sel = 1, off = 0 } } end
  if GetGameTimer() - data.sinkronAt > SINKRON_ULANG_MS or not data.nomor then kirim("n") end
  bunyi("Pull_Out", "Phone_SoundSet_Default")
end

-- pesan warga ke layanan ikut masuk ke aplikasi Pesan petugas, atas nama nomor pengirim
function PHONE.pesanLayananMasuk(nomor, teks)
  data.pesan[#data.pesan + 1] = { ts = 0, arah = "i", lawan = nomor, teks = teks, baca = false }
end

function PHONE.bukaPesan(nomor)
  PHONE.buka("pesan")
  if ui then ui.lawan = nomor; keLayar("thread") end
end

function PHONE.tutup()
  if not ui then return end
  kamBersih()
  ui = nil
  bunyi("Put_Away", "Phone_SoundSet_Default")
end

---------------------------------------------------------------- animasi karakter (ponsel di tangan)
-- Tidak pernah menunggu (aset diminta tiap frame sampai siap), jadi menggambar ponsel tidak tersendat.
-- Mode: "baca" = melihat layar, "telp" = ponsel di telinga, nil = simpan ponsel. Hanya saat berdiri di darat.
local HP_DICT, HP_PROP, HP_BONE = "cellphone@", "prop_npc_phone_02", 28422
local hp = { prop = nil, mode = nil, tMode = 0, keluar = nil }
local hpBuf = native.alloc(4)
local HP_ANIMS = { "cellphone_text_in", "cellphone_text_read_base", "cellphone_text_out", "cellphone_call_listen_base" }

local function hpMain(ped, anim, flag, blend)
  N.TASK_PLAY_ANIM(ped, HP_DICT, anim, blend or 3.0, -1.0, -1, flag, 0.0, false, false, false)
end

local function hpBuangProp()
  local p = hp.prop
  hp.prop = nil
  if not p or p == 0 then return end
  pcall(function()
    if ya(N.DOES_ENTITY_EXIST(p)) then
      N.SET_ENTITY_AS_MISSION_ENTITY(p, true, true)
      native.poke(hpBuf, "i32", p)
      N.DELETE_OBJECT(hpBuf)
    end
  end)
end

local function hpBersih(ped)
  if hp.mode then
    for _, a in ipairs(HP_ANIMS) do N.STOP_ANIM_TASK(ped, HP_DICT, a, 1.0) end
    N.SET_MODEL_AS_NO_LONGER_NEEDED(native.joaat(HP_PROP))
  end
  hpBuangProp()
  hp.mode, hp.keluar = nil, nil
end

local function hpTick(mau)
  if not ANIM_HP then return end
  local ped = N.PLAYER_PED_ID()
  if not ya(N.IS_PED_ON_FOOT(ped)) or ya(N.IS_PED_RAGDOLL(ped)) or ya(N.IS_ENTITY_DEAD(ped)) or ya(N.IS_PED_SWIMMING(ped)) then
    if hp.mode or hp.prop then hpBersih(ped) end
    return
  end
  local now = GetGameTimer()
  if mau then
    hp.keluar = nil
    local mdl = native.joaat(HP_PROP)
    N.REQUEST_ANIM_DICT(HP_DICT)
    N.REQUEST_MODEL(mdl)
    if not (ya(N.HAS_ANIM_DICT_LOADED(HP_DICT)) and ya(N.HAS_MODEL_LOADED(mdl))) then return end
    if not hp.prop then
      local x, y, z = N.GET_ENTITY_COORDS(ped, true)
      local p = N.CREATE_OBJECT(mdl, x, y, z + 0.2, false, false, false)
      if p and p ~= 0 then
        N.ATTACH_ENTITY_TO_ENTITY(p, ped, N.GET_PED_BONE_INDEX(ped, HP_BONE), 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, true, true, false, true, 1, true)
        hp.prop = p
      end
    end
    if hp.mode ~= mau then
      hp.mode, hp.tMode = mau, now
      if log then log("telp: animasi " .. mau) end
      if mau == "telp" then hpMain(ped, "cellphone_call_listen_base", 49) else hpMain(ped, "cellphone_text_in", 50) end
    elseif now - hp.tMode > 450 then                        -- setelah animasi masuk: tahan pose (diputar ulang kalau dibatalkan skrip lain)
      local a = (mau == "telp") and "cellphone_call_listen_base" or "cellphone_text_read_base"
      if not ya(N.IS_ENTITY_PLAYING_ANIM(ped, HP_DICT, a, 3)) then hpMain(ped, a, 49, 1.0) end
    end
  elseif hp.mode then
    if not hp.keluar then
      hp.keluar = now
      hpMain(ped, "cellphone_text_out", 50)                 -- simpan ponsel
    elseif now - hp.keluar > 450 then
      hpBersih(ped)
    end
  elseif hp.prop then
    hpBuangProp()
  end
end

-- dipanggil tiap putaran loop, ponsel terbuka maupun tertutup
local function periksaPanggilan()
  if panggil and panggil.status == "ring" then
    local now = GetGameTimer()
    local lama = now - panggil.mulai
    if panggil.arah == "keluar" then
      local papan = ROLEPLAY and ROLEPLAY.papan and ROLEPLAY.papan()
      if panggil.idTujuan and papan and papan ~= panggil.papanLama and lama > 1500 then
        local online = false
        for _, p in ipairs(papan) do if p.id == panggil.idTujuan then online = true; break end end
        panggil.idTujuan, panggil.cek = nil, nil
        if not online then lapor("Nomor tidak aktif (pemain offline)", "error"); tutupPanggilan() end
      end
      if panggil and lama > DERING_KELUAR_MS then lapor("Tidak diangkat, telepon diputus", "warning"); tutupPanggilan() end
    elseif lama > DERING_MASUK_MS then
      lapor("Panggilan tak terjawab: " .. panggil.nama, "warning"); tutupPanggilan()
    end
  end
  if not (panggil and panggil.status == "ring") then stopDering() end
end

-- gambar ulang layar selagi mengetik dengan keyboard external (tombol stik diabaikan)
gambarSaatKetik = function(ext)
  local f = LAYAR[ui.layar]
  if not f then return end
  local simpan = blokirSampai
  blokirSampai = math.maxinteger
  local penuh = ui.layar == "kamera" or ui.layar == "lihatfoto" or ui.layar == "album"
  if not penuh then
    badan()
    if ui.layar ~= "home" then R(0, 0, 430, 860, C.bg) end
  end
  local ok, e = pcall(f)
  if not ok and log then log("phone: gambar saat mengetik: " .. tostring(e)) end
  if ui and ui.layar ~= "thread" and ui.layar ~= "darkchat" and ui.layar ~= "telepon" then     -- layar tanpa kolom tetap: baris isian di bawah
    RR(14, 770, 402, 50, C.kartu)
    T(ekor(ext.teks, 18, 370), 30, 795, 18, C.putih)
  end
  if not penuh then sudutLayar() end
  blokirSampai = simpan
end

---------------------------------------------------------------- loop
CreateThread(function()
  while true do
    periksaPanggilan()
    if ui then
      Wait(0)
      if not ui then
        -- ditutup dari luar (PHONE.tutup) selagi menunggu frame
      elseif not aktif() or sekarat() then
        if panggil and sekarat() then tutupPanggilan() end
        kamBersih()
        ui = nil
      elseif not sedangMengetik then
        N.DISABLE_ALL_CONTROL_ACTIONS(0)
        local geser = 0                                      -- animasi buka: ponsel naik dari bawah (ease-out)
        if ui.tBuka then
          local k = SLIDE_MS > 0 and (GetGameTimer() - ui.tBuka) / SLIDE_MS or 1
          if k >= 1 then ui.tBuka = nil else geser = (1 - k) ^ 3 * 0.55 end
        end
        SY0 = SYB + geser
        local penuhLayar = ui.layar == "kamera" or ui.layar == "lihatfoto" or ui.layar == "album"
        if not penuhLayar then
          badan()
          if ui.layar ~= "home" then R(0, 0, 430, 860, C.bg) end
        end
        if kam and ui.layar ~= "kamera" then kamBersih() end   -- layar diganti dari luar (mis. telepon masuk)
        local f = LAYAR[ui.layar]
        if f then
          local ok, e = pcall(f)
          if not ok and ui then
            if log then log("phone: layar " .. tostring(ui.layar) .. " error: " .. tostring(e)) end
            lapor("Ponsel error: " .. tostring(e):sub(1, 80), "error")
            kamBersih()
            ui.layar, ui.sel, ui.off, ui.riwayat = "home", 1, 0, {}
          end
        else
          ui.layar = "home"
        end
        if not penuhLayar then sudutLayar() end
        if kam then
          if hp.mode or hp.prop then hpBersih(N.PLAYER_PED_ID()) end   -- ponsel di tangan jangan menutupi lensa
        elseif ui then hpTick((panggil and panggil.status == "on") and "telp" or "baca") else hpTick(nil) end
        if ui and tekan(204) and ui.layar ~= "telepon" and ui.layar ~= "kamera" then          -- Segitiga: sembunyikan (telepon tetap jalan)
          if panggil then panggil.sembunyi = true end
          PHONE.tutup()
        end
      end
    elseif panggil then
      Wait(0)
      if panggil then                -- lawan bisa menutup selama Wait(0)
      local now = GetGameTimer()
      hpTick(panggil.status == "on" and "telp" or nil)
      -- ponsel tertutup tetapi sedang telepon: spanduk kecil, L1 + O menutup telepon
      N.DRAW_RECT(0.5, 0.045, 0.30, 0.04, 20, 120, 50, 200)
      N.SET_TEXT_FONT(4); N.SET_TEXT_SCALE(0.0, 0.34); N.SET_TEXT_COLOUR(255, 255, 255, 255); N.SET_TEXT_CENTRE(true)
      N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
      N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME((panggil.status == "on" and "Telepon " .. detik(now - panggil.mulai) or "Menghubungi") .. " - " .. panggil.nama .. "   (L1 + O tutup)")
      N.END_TEXT_COMMAND_DISPLAY_TEXT(0.5, 0.030, 0)
      if panggil.status == "ring" and panggil.arah == "masuk" then            -- telepon masuk waktu ponsel tertutup / belum bisa dibuka
        if now - (panggil.dering or 0) > 3000 then panggil.dering = now; bunyiDering("Remote_Ring") end
        if not panggil.sembunyi and now - (panggil.cobaBuka or 0) > 1000 then panggil.cobaBuka = now; PHONE.buka("panggilan") end
      end
      if tahan(205) and tekan(202) then tutupPanggilan() end
      end
    elseif hp.mode or hp.prop then
      Wait(0)
      hpTick(nil)                                            -- selesaikan animasi simpan ponsel
    else
      Wait(300)
      -- sinkron pertama setelah masuk Roleplay supaya nomor dan SMS belum dibaca langsung ada
      if aktif() and not data.nomor and GetGameTimer() - tSinkronAwal > 6000 then
        tSinkronAwal = GetGameTimer()
        kirim("n")
      end
    end
  end
end)

---------------------------------------------------------------- pembuka: D-pad ATAS
-- IS_CONTROL_JUST_PRESSED (bukan versi "disabled") karena di luar ponsel kontrol tidak dimatikan.
-- Kontrol 27 (telepon bawaan game, juga D-pad atas) dimatikan supaya telepon bawaan game tidak ikut terbuka.
-- Daftar semua menu / layar penuh milik skrip lain. Selama salah satu terbuka, D-pad atas TIDAK membuka ponsel
-- (D-pad atas dipakai menu-menu itu untuk memilih). Menu baru: tambahkan satu baris di tabel MENU_LAIN.
local MENU_LAIN = { { "BOOMBOX", "terbuka" },
  { "INVENTORY", "terbuka" }, { "LUCKY_MENU", "terbuka" }, { "BANK", "terbuka" }, { "GARASI", "terbuka" },
  { "JISUNG_ADMIN", "terbuka" }, { "JOB", "menuTerbuka" }, { "SIM", "terbuka" }, { "TATO", "terbuka" },
  { "TOKO_BAJU", "terbuka" }, { "BARBERSHOP", "terbuka" }, { "TOKO_SENJATA", "terbuka" }, { "VEHICLESHOP", "terbuka" }, { "SCOREBOARD", "terbuka" },
  { "OBROLAN", "sibuk" }, { "MOTEL", "terbuka" }, { "SEWA", "terbuka" }, { "CARRY", "menuTerbuka" }, { "RUMAH", "terbuka" }, { "KUIS_RP", "aktif" }, { "RADIO", "terbuka" },
}

local menuTerakhirAt = -100000       -- terakhir kali ada menu lain terbuka (menu yang baru tertutup masih memblokir sebentar)
local MENU_JEDA_MS = 350

local function menuLainTerbukaLangsung()
  if MODIF and MODIF.terbuka and MODIF.terbuka() then return true end   -- menu modif mekanik memakai D-pad atas
  for _, m in ipairs(MENU_LAIN) do
    local t = _G[m[1]]
    local f = type(t) == "table" and t[m[2]]
    if f then
      local ok, buka = pcall(f)
      if ok and buka then return true end
    end
  end
  if ROLEPLAY then
    if ROLEPLAY.menuSkin then return true end                              -- menu pakaian / skin
    if ROLEPLAY.siap and not ROLEPLAY.siap() then return true end          -- masih memilih gender / nama / skin awal
  end
  if tahan(205) or ya(N.IS_CONTROL_PRESSED(0, 205)) then return true end   -- L1 ditahan: kombinasi milik skrip lain (mis. L1 + D-pad atas = papan skor)
  if ya(N.IS_PAUSE_MENU_ACTIVE()) then return true end
  return false
end

-- true kalau ada menu lain terbuka, atau baru saja tertutup (menutup menu dengan tombol yang sama jangan langsung membuka ponsel)
local function menuLainTerbuka()
  local now = GetGameTimer()
  if menuLainTerbukaLangsung() then menuTerakhirAt = now; return true end
  return now - menuTerakhirAt < MENU_JEDA_MS
end

CreateThread(function()
  while true do
    Wait(0)
    if BUKA_PANAH and not ui and not sedangMengetik and aktif() and not sekarat() then
      N.DISABLE_CONTROL_ACTION(0, 27, true)
      local blokir = menuLainTerbuka()                       -- dicek tiap frame supaya jeda setelah menu tertutup akurat
      if (ya(N.IS_CONTROL_JUST_PRESSED(0, 172)) or ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, 172))) and not blokir then
        PHONE.buka()
      end
    else
      Wait(100)
    end
  end
end)

CreateThread(function()
  while true do
    Wait(1000)
    LOK.periksa()
  end
end)
