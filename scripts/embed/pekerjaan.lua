-- pekerjaan.lua: port esx_jobs + esx_joblisting (ESX) untuk PS4, aktif selama mode Roleplay.
-- Tujuh job BEBAS (id 6-12 di job.lua): Penebang Kayu, Nelayan, Penambang, Pengolah Minyak, Reporter, Tukang Jagal, Penjahit.
--
-- Cara main (tombol PS4):
--   * Pilih job di Job Center (job.lua, lingkaran biru di peta) atau di loket Job Center kantor Arcadius (D-pad KANAN).
--   * Datang ke ruang ganti (ikon job di peta), berdiri di lingkaran, D-pad KANAN > "Duty: ON". (Reporter tidak perlu duty.)
--     Duty ON otomatis: seragam kerja dipakai dan kendaraan dinas muncul di titik spawn (jaminan sama seperti ambil manual).
--   * Selama duty, zona kerja job-mu muncul sebagai lingkaran berwarna. Berdiri di dalamnya lalu tekan D-pad KANAN:
--       zona kerja     : bar progres berjalan, bahan masuk inventory (L1 + D-pad BAWAH). Diulang sampai kamu keluar zona,
--                        bahannya habis / penuh, atau tekan O.
--       zona antar     : barang di inventory ditukar uang tunai (tanpa kendaraan, cukup berdiri di marker).
--       ambil kendaraan: bayar JAMINAN, kendaraan kerja muncul di titik spawn. Satu kendaraan dalam satu waktu.
--       kembalikan     : bawa kendaraan kerja ke lingkaran merah, jaminan kembali sebanding kondisi mesin.
--   * Duty OFF atau ganti job: kendaraan kerja otomatis disimpan, jaminan dikembalikan sebanding kondisi mesin.
--   * Gaji tetap tidak ada (job bebas); penghasilan dari mengantar barang. Reporter hanya dapat kendaraan (tanpa jaminan).
--   * Gedung San Andreas Times (Arcadius): masuk lewat menu Job Center di Galileo (-429, 1110) (item "Masuk gedung"), keluar lewat lingkaran
--     kuning di dalam gedung; berlaku untuk semua orang. Bahan kerja bisa diberikan ke teman lewat inventory (R1) seperti item lain.
--
-- Perbedaan dari esx_jobs asli: ganti baju otomatis saat duty (bukan menu ruang ganti); tombol E -> D-pad KANAN, bar progres mythic_progbar -> PROGRES (notif.lua), item ESX ->
-- INVENTORY (inventory.lua, kode huruf kecil), jaminan lewat uang tunai (bukan rekening bank), pengembalian jaminan dihitung
-- jaminan x kondisi mesin (kode asli keliru: mengembalikan angka 0-1 saja).
-- Semua angka, koordinat, dan item ada di tabel DATA di bawah (diambil dari client/jobs/*.lua).

local N = Native

-- REMOVE_BLIP menerima POINTER ke handle blip (Blip*), bukan nilainya. Memberi angka handle langsung = game membaca alamat memori
-- sembarang dan crash (terjadi saat ganti job: blip job lama dihapus). Sama seperti DELETE_VEHICLE: handle di-poke ke buffer dulu.
local bufBlipHapus = native.alloc(4)
local function hapusBlipAman(b)
  native.poke(bufBlipHapus, "i32", b)
  N.REMOVE_BLIP(bufBlipHapus)
end

---------------------------------------------------------------- pengaturan
local JARAK_GAMBAR = 120.0       -- zona digambar dalam jarak ini
local CEK_BLIP_MS  = 3000        -- blip dipasang ulang kalau hilang
-- Animasi kerja tiap job (kunci = id job). default = dipakai semua langkah job itu; ["label zona"] = animasi khusus langkah tertentu.
-- { skenario = "NAMA" } = skenario bawaan game (props ikut muncul otomatis); { "dict", "anim", flag } = klip animasi biasa (49 = berulang, badan atas).
-- Job tanpa entri (atau animasi gagal dimuat) memakai ANIM_CADANGAN. Nelayan memancing dari atas perahu, jadi animasinya hanya
-- terlihat kalau kamu berdiri di darat (zona kerja di kendaraan memang tidak memutar animasi).
local ANIM_CADANGAN = { "missheistdockssetup1clipboard@base", "base", 49 }
local ANIMASI = {
  [6]  = { default = { skenario = "WORLD_HUMAN_HAMMERING" },                          -- Penebang Kayu: mengayun palu/kapak
           ["mengemas papan"] = { "mini@repair", "fixing_a_player", 49 } },
  [7]  = { default = { skenario = "WORLD_HUMAN_STAND_FISHING" } },                    -- Nelayan: memegang joran
  [8]  = { default = { skenario = "WORLD_HUMAN_CONST_DRILL" },                        -- Penambang: bor / palu pecah batu
           ["mencuci batu"]  = { skenario = "WORLD_HUMAN_BUM_WASH" },
           ["melebur batu"]  = { skenario = "WORLD_HUMAN_WELDING" } },
  [9]  = { default = { "timetable@gardener@filling_can", "gar_ig_5_filling_can", 49 } },   -- Pengolah Minyak: mengisi / menuang
  [10] = { default = { skenario = "WORLD_HUMAN_PAPARAZZI" } },                        -- Reporter: kamera
  [11] = { default = { skenario = "WORLD_HUMAN_GARDENER_PLANT" },                     -- Tukang Jagal: membungkuk menangkap ayam
           ["memotong ayam"] = { "mini@repair", "fixing_a_player", 49 },
           ["mengemas ayam"] = { "missheistdockssetup1clipboard@base", "base", 49 } },
  [12] = { default = { "timetable@maid@cleaning_surface@base", "base", 49 } },        -- Penjahit: tangan bekerja di meja kain
}
local function animasiKerja(idJob, label)
  local t = ANIMASI[idJob]
  return (t and (t[label] or t.default)) or ANIM_CADANGAN
end

-- gedung San Andreas Times: pintu keluar dan loket Job Center kedua (esx_joblisting Config.Zones). Pintu MASUK ada di Galileo, yang
-- sekarang titik Job Center utama (job.lua): pilih "Masuk gedung San Andreas Times" di menunya.
local GEDUNG_MASUK = { x = -139.09838867188, y = -620.74865722656, z = 167.82052612305 }   -- dari pintu Galileo (menu Job Center: "Masuk gedung")
local ZONA_UMUM = {
  { x = -139.45831298828, y = -617.32312011719, z = 167.82052612305, r = 3.0, label = "ke pintu masuk gedung (Galileo)",
    ke = { x = -429.15, y = 1110.83, z = 326.7 } },
  { x = -139.10403442383, y = -632.1767578125,  z = 168.82034301758, r = 3.0, label = "Job Center", jobcenter = true },
}

---------------------------------------------------------------- seragam kerja (skin_male / skin_female dari esx_jobs.sql)
-- Dipasang otomatis saat duty ON di ruang ganti (Reporter juga: duty-nya hanya untuk seragam + kendaraan), dilepas saat duty OFF / ganti job. Hanya tampilan sementara: tidak ikut tersimpan
-- ke karakter (roleplay.lua: ROLEPLAY.pasangSeragam). Kunci sama dengan menu karakter; -1 = tanpa topi / kacamata.
-- esx_jobs.sql hanya berisi seragam tailor, slaughterer, dan miner (miner wanita kosong). Job lain ('{}' di SQL) memakai pakaian job lain di bawah;
-- ganti angkanya di sini kalau mau pakaian khusus.
local SERAGAM = {
  [1] = {  -- polisi: pria jbib 10 + lowr 008; texture jbib mengikuti pangkat (lihat seragamUntuk)
    m = { tshirt_1 = 15, tshirt_2 = 0, torso_1 = 10, torso_2 = 0, arms = 0, pants_1 = 8, pants_2 = 0, shoes_1 = 25, shoes_2 = 0, decals_1 = 0, mask_1 = 0, chain_1 = 0, bproof_1 = 0, helmet_1 = -1, glasses_1 = -1, watches_1 = -1 },
    f = { tshirt_1 = 35, tshirt_2 = 0, torso_1 = 48, torso_2 = 0, arms = 0, shoes_1 = 25, shoes_2 = 0, decals_1 = 0, mask_1 = 0, chain_1 = 0, bproof_1 = 0, helmet_1 = -1, glasses_1 = -1, watches_1 = -1 },
  },
  [2] = {  -- mechanic: pria jbib 13 + lowr 005 (folder mp_m_freemode_01) + accs_005_u texture a
    m = { tshirt_1 = 5, tshirt_2 = 0, torso_1 = 13, torso_2 = 0, arms = 17, pants_1 = 5, pants_2 = 0, shoes_1 = 12, shoes_2 = 0, decals_1 = 0, mask_1 = 0, chain_1 = 0, helmet_1 = -1 },
    f = { tshirt_1 = 14, tshirt_2 = 0, torso_1 = 59, torso_2 = 0, arms = 18, pants_1 = 38, pants_2 = 0, shoes_1 = 24, shoes_2 = 0, decals_1 = 0, mask_1 = 0, chain_1 = 0, helmet_1 = -1 },
  },
  [3] = {  -- medis: pria jbib 15 + lowr 6 + accs 4; texture ketiganya mengikuti pangkat (lihat seragamUntuk)
    m = { tshirt_1 = 4, tshirt_2 = 0, torso_1 = 15, torso_2 = 0, arms = 85, pants_1 = 6, pants_2 = 0, shoes_1 = 25, shoes_2 = 0, decals_1 = 0, mask_1 = 0, chain_1 = 0, helmet_1 = -1 },
    f = { tshirt_1 = 14, tshirt_2 = 0, torso_1 = 258, torso_2 = 0, arms = 109, pants_1 = 99, pants_2 = 0, shoes_1 = 25, shoes_2 = 0, decals_1 = 0, mask_1 = 0, chain_1 = 0, helmet_1 = -1 },
  },
  [4] = {  -- taxi: kaus polo
    m = { tshirt_1 = 15, tshirt_2 = 0, torso_1 = 9, torso_2 = 0, arms = 0, pants_1 = 1, pants_2 = 0, shoes_1 = 1, shoes_2 = 0, decals_1 = 0, mask_1 = 0 },
    f = { tshirt_1 = 14, tshirt_2 = 0, torso_1 = 9, torso_2 = 0, arms = 9, pants_1 = 0, pants_2 = 0, shoes_1 = 3, shoes_2 = 0, decals_1 = 0, mask_1 = 0 },
  },
  [5] = {  -- pedagang: kaus santai
    m = { tshirt_1 = 15, tshirt_2 = 0, torso_1 = 0, torso_2 = 0, arms = 0, pants_1 = 1, pants_2 = 0, shoes_1 = 1, shoes_2 = 0, decals_1 = 0, mask_1 = 0 },
    f = { tshirt_1 = 14, tshirt_2 = 0, torso_1 = 0, torso_2 = 0, arms = 0, pants_1 = 0, pants_2 = 0, shoes_1 = 3, shoes_2 = 0, decals_1 = 0, mask_1 = 0 },
  },
  -- semua seragam sengaja tanpa bags_1: tas yang sedang dipakai pemain tidak dilepas / diganti saat duty
  [6] = {  -- lumberjack (memakai seragam miner)
    m = { tshirt_1 = 59, tshirt_2 = 1, torso_1 = 71, torso_2 = 0, arms = 2, pants_1 = 75, pants_2 = 7, shoes_1 = 51, shoes_2 = 1, mask_1 = 0, chain_1 = 0, helmet_1 = 0, glasses_1 = 15 },
    f = { tshirt_1 = 9, tshirt_2 = 0, torso_1 = 49, torso_2 = 0, arms = 72, pants_1 = 45, pants_2 = 0, shoes_1 = 24, shoes_2 = 0, mask_1 = 0, chain_1 = 0, helmet_1 = -1, glasses_1 = 5 },  -- cadangan: seragam slaughterer
  },
  [7] = {  -- fisherman (memakai seragam slaughterer)
    m = { tshirt_1 = 15, tshirt_2 = 0, torso_1 = 56, torso_2 = 0, arms = 67, pants_1 = 36, pants_2 = 0, shoes_1 = 12, shoes_2 = 0, mask_1 = 0, chain_1 = 0, helmet_1 = -1, glasses_1 = -1 },
    f = { tshirt_1 = 9, tshirt_2 = 0, torso_1 = 49, torso_2 = 0, arms = 72, pants_1 = 45, pants_2 = 0, shoes_1 = 24, shoes_2 = 0, mask_1 = 0, chain_1 = 0, helmet_1 = -1, glasses_1 = 5 },
  },
  [8] = {  -- miner
    m = { tshirt_1 = 59, tshirt_2 = 1, torso_1 = 71, torso_2 = 0, arms = 2, pants_1 = 75, pants_2 = 7, shoes_1 = 51, shoes_2 = 1, mask_1 = 0, chain_1 = 0, helmet_1 = 0, glasses_1 = 15 },
    f = { tshirt_1 = 9, tshirt_2 = 0, torso_1 = 49, torso_2 = 0, arms = 72, pants_1 = 45, pants_2 = 0, shoes_1 = 24, shoes_2 = 0, mask_1 = 0, chain_1 = 0, helmet_1 = -1, glasses_1 = 5 },  -- cadangan: seragam slaughterer
  },
  [9] = {  -- fueler (memakai seragam miner)
    m = { tshirt_1 = 59, tshirt_2 = 1, torso_1 = 71, torso_2 = 0, arms = 2, pants_1 = 75, pants_2 = 7, shoes_1 = 51, shoes_2 = 1, mask_1 = 0, chain_1 = 0, helmet_1 = 0, glasses_1 = 15 },
    f = { tshirt_1 = 9, tshirt_2 = 0, torso_1 = 49, torso_2 = 0, arms = 72, pants_1 = 45, pants_2 = 0, shoes_1 = 24, shoes_2 = 0, mask_1 = 0, chain_1 = 0, helmet_1 = -1, glasses_1 = 5 },  -- cadangan: seragam slaughterer
  },
  [10] = {  -- reporter (memakai seragam tailor)
    m = { tshirt_1 = 0, tshirt_2 = 0, torso_1 = 24, torso_2 = 0, arms = 1, pants_1 = 48, pants_2 = 0, shoes_1 = 36, shoes_2 = 0, mask_1 = 0, chain_1 = 0, helmet_1 = -1, glasses_1 = -1 },
    f = { tshirt_1 = 23, tshirt_2 = 4, torso_1 = 52, torso_2 = 0, arms = 5, pants_1 = 36, pants_2 = 0, shoes_1 = 42, shoes_2 = 1, mask_1 = 0, chain_1 = 0, helmet_1 = -1, glasses_1 = 5 },
  },
  [11] = {  -- slaughterer
    m = { tshirt_1 = 15, tshirt_2 = 0, torso_1 = 56, torso_2 = 0, arms = 67, pants_1 = 36, pants_2 = 0, shoes_1 = 12, shoes_2 = 0, mask_1 = 0, chain_1 = 0, helmet_1 = -1, glasses_1 = -1 },
    f = { tshirt_1 = 9, tshirt_2 = 0, torso_1 = 49, torso_2 = 0, arms = 72, pants_1 = 45, pants_2 = 0, shoes_1 = 24, shoes_2 = 0, mask_1 = 0, chain_1 = 0, helmet_1 = -1, glasses_1 = 5 },
  },
  [12] = {  -- tailor
    m = { tshirt_1 = 0, tshirt_2 = 0, torso_1 = 24, torso_2 = 0, arms = 1, pants_1 = 48, pants_2 = 0, shoes_1 = 36, shoes_2 = 0, mask_1 = 0, chain_1 = 0, helmet_1 = -1, glasses_1 = -1 },
    f = { tshirt_1 = 23, tshirt_2 = 4, torso_1 = 52, torso_2 = 0, arms = 5, pants_1 = 36, pants_2 = 0, shoes_1 = 42, shoes_2 = 1, mask_1 = 0, chain_1 = 0, helmet_1 = -1, glasses_1 = 5 },
  },
}

-- Seragam berpangkat: pangkat paling bawah (grade 0) = texture a, grade 1 = b, dan seterusnya. Kalau texture baju kurang dari
-- jumlah pangkat, pangkat di atasnya memakai texture terakhir. Tambah / hapus job di PAKAI_PANGKAT sesuai baju yang berpangkat.
local PAKAI_PANGKAT = { [1] = true, [2] = true, [3] = true }   -- polisi, mechanic, medis
local function seragamUntuk(job, grade)
  local t = SERAGAM[job]
  if not PAKAI_PANGKAT[job] then return t end
  local function salin(u, komponen, drawable, kunci)
    local jumlah = tonumber(N.GET_NUMBER_OF_PED_TEXTURE_VARIATIONS(N.PLAYER_PED_ID(), komponen, drawable)) or 0
    u[kunci] = math.max(0, math.min(grade or 0, jumlah - 1))
  end
  local hasil = {}
  for _, sisi in ipairs({ "m", "f" }) do
    local u = {}
    for k, x in pairs(t[sisi]) do u[k] = x end
    salin(u, 11, u.torso_1, "torso_2")
    if job == 2 then                          -- mechanic: huruf texture baju dan celana harus sama
      salin(u, 4, u.pants_1, "pants_2")
      local sama = math.min(u.torso_2, u.pants_2)
      u.torso_2, u.pants_2 = sama, sama
    end
    if job == 3 and sisi == "m" then           -- medis pria: celana (lowr) dan dalaman (accs) ikut warna pangkat
      salin(u, 4, u.pants_1, "pants_2")
      salin(u, 8, u.tshirt_1, "tshirt_2")
    end
    hasil[sisi] = u
  end
  return hasil
end

---------------------------------------------------------------- pakaian dinas pilihan sendiri (ruang ganti job whitelist 1-5)
-- Disimpan di PS4 per job + jenis kelamin, terpisah dari pakaian harian. Menimpa seragam standar selama duty.
LOKER_DINAS = {}
local function berkas(job, sisi) return "seragam_" .. job .. "_" .. sisi end

local function seragamDipakai(job, grade)
  local t = seragamUntuk(job, grade)
  if job > 5 then return t end
  local hasil = {}
  for _, sisi in ipairs({ "m", "f" }) do
    local d, u = native.readfile(berkas(job, sisi)), {}
    if d then
      for k, x in d:gmatch("([%w_]+)=(%-?%d+)") do u[k] = tonumber(x) end
    end
    -- simpanan lama berisi "tanpa tas": abaikan, supaya tas harian tetap dipakai
    if u.bags_1 == 0 then u.bags_1, u.bags_2 = nil, nil end
    hasil[sisi] = next(u) and u or t[sisi]
    -- simpanan lama yang masih memakai coverall heist (65 / 38) dipindah ke baju mechanic baru
    if job == 2 and sisi == "m" then
      local u, std = hasil[sisi], t.m
      if u.torso_1 == 65 then u.torso_1, u.torso_2 = std.torso_1, std.torso_2 end
      if u.pants_1 == 38 then u.pants_1, u.pants_2 = std.pants_1, std.pants_2 end
    end
    -- mechanic: baju / celana dinas standar yang tersimpan tetap mengikuti texture pangkat sekarang
    if job == 2 then
      local u, std = hasil[sisi], t[sisi]
      if u.torso_1 == std.torso_1 then u.torso_2 = std.torso_2 end
      if u.pants_1 == std.pants_1 then u.pants_2 = std.pants_2 end
    end
    -- mechanic pria: dalaman accs_005 selalu texture a (0), juga kalau pakaian dinas pilihan tersimpan beda
    if job == 2 and sisi == "m" and hasil[sisi].tshirt_1 == 5 then hasil[sisi].tshirt_2 = 0 end
    -- medis pria: huruf texture baju (jbib 15) dan celana (lowr 6) sama, mengikuti pangkat; dalaman accs_004 hanya punya texture a
    if job == 3 and sisi == "m" then
      local u, std = hasil[sisi], t.m
      if u.torso_1 == std.torso_1 then u.torso_2 = std.torso_2 end
      if u.pants_1 == std.pants_1 then
        local n = tonumber(N.GET_NUMBER_OF_PED_TEXTURE_VARIATIONS(N.PLAYER_PED_ID(), 4, u.pants_1)) or 0
        u.pants_2 = math.max(0, math.min(std.torso_2, n - 1))
      end
      if u.tshirt_1 == std.tshirt_1 then u.tshirt_2 = 0 end
    end
  end
  return hasil
end

-- v = pakaian yang dipilih (hanya kunci di daftar "kunci" yang disimpan); v = nil -> kembali ke seragam standar
function LOKER_DINAS.simpan(v, kunci)
  local job = JOB.job()
  local ped = N.GET_ENTITY_MODEL(N.PLAYER_PED_ID()) & 0xFFFFFFFF
  local sisi = ped == (native.joaat("mp_f_freemode_01") & 0xFFFFFFFF) and "f" or "m"
  local out = {}
  if v then
    -- tas hanya disimpan kalau dipilih beda dari tas harian
    local asli = ROLEPLAY.pakaian() or {}
    local tasSama = v.bags_1 == asli.bags_1 and v.bags_2 == asli.bags_2
    for _, k in ipairs(kunci) do
      if v[k] and not (tasSama and (k == "bags_1" or k == "bags_2")) then out[#out + 1] = k .. "=" .. math.floor(v[k]) end
    end
  end
  local ok = native.writefile(berkas(job, sisi), table.concat(out, " "))
  ROLEPLAY.pasangSeragam(seragamDipakai(job, JOB.grade()))
  return ok
end

-- pasang ulang seragam yang tersimpan (dipakai saat batal memilih)
function LOKER_DINAS.segarkan() ROLEPLAY.pasangSeragam(seragamDipakai(JOB.job(), JOB.grade())) end

local DATA = {
  [6] = {  -- Penebang Kayu (lumberjack)
    tanpaDuty = false,
    sprite = 237, warna = 4,
    ruangGanti = { x = 1200.63, y = -1276.87, z = 34.38, nama = "Ruang Ganti Penebang Kayu" },
    kendaraan = {
      [1] = { model = "phantom", trailer = "trailers" },
    },
    mulai = { [1] = { x = -534.32, y = 5373.79 } },   -- waypoint setelah kendaraan dinaiki
    zona = {
      { tipe = "kerja", x = -552.21, y = 5326.9, z = 72.59, r = 3, label = "memotong kayu", gps = { x = -501.38, y = 5280.53 }, waktu = 5000, hapus = 1, butuh = "kayu", blip = false,
        item = { { kode = "kayupotong", tambah = 1, maks = 20, peluang = 100 } } },
      { tipe = "antar", x = 1201.35, y = -1327.51, z = 34.22, r = 5, spawner = 1, label = "mengantar papan", gps = { x = -534.32, y = 5373.79 }, waktu = 500, hapus = 1, butuh = "papan", harga = 350, blip = true, blipNama = "Titik Pengantaran" },
      { tipe = "kerja", x = -501.38, y = 5280.53, z = 79.61, r = 3, label = "mengemas papan", gps = { x = 1201.35, y = -1327.51 }, waktu = 4000, hapus = 1, butuh = "kayupotong", blip = false,
        item = { { kode = "papan", tambah = 5, maks = 100, peluang = 100 } } },
      { tipe = "kembali", x = 1216.89, y = -1229.23, z = 34.4, r = 5, spawner = 1 },
      { tipe = "titik", x = 1194.62, y = -1286.95, z = 34.12, spawner = 1, h = 264.4 },
      { tipe = "ambil", x = 1191.96, y = -1261.77, z = 34.17, r = 3, spawner = 1, kaution = 200 },
      { tipe = "kerja", x = -534.32, y = 5373.79, z = 69.5, r = 3, label = "ambil kayu", gps = { x = -552.21, y = 5326.9 }, waktu = 3000, hapus = 1, blip = true, blipNama = "Tumpukan Kayu",
        item = { { kode = "kayu", tambah = 1, maks = 20, peluang = 100 } } },
    },
  },
  [7] = {  -- Nelayan (fisherman)
    tanpaDuty = false,
    sprite = 68, warna = 38,
    ruangGanti = { x = 868.39, y = -1639.75, z = 29.33, nama = "Ruang Ganti Nelayan" },
    kendaraan = {
      [1] = { model = "benson" },
      [2] = { model = "tug", perahu = true },
    },
    mulai = { [1] = { x = 3867.44, y = 4463.62 }, [2] = { x = 4435.21, y = 4829.6 } },   -- waypoint setelah kendaraan dinaiki
    zona = {
      { tipe = "kembali", x = 3859.43, y = 4448.83, z = 0.39, r = 10, spawner = 2, tp = { x = 3867.44, y = 4463.62, z = 1.72 } },
      { tipe = "titik", x = 3888.3, y = 4468.09, z = 0, spawner = 2, h = 270.1 },
      { tipe = "ambil", x = 3867.44, y = 4463.62, z = 1.72, r = 3, spawner = 2, kaution = 0 },
      { tipe = "antar", x = -1012.64, y = -1354.62, z = 5.54, r = 5, spawner = 2, label = "menjual ikan", waktu = 500, hapus = 1, butuh = "ikan", harga = 350, blip = true, blipNama = "Titik Pengantaran", gps = { x = 4435.21, y = 4829.6 } },
      { tipe = "kerja", x = 4435.21, y = 4829.6, z = 0.34, r = 110, label = "memancing ikan", waktu = 2000, hapus = 1, blip = true, blipNama = "Area Memancing", gps = { x = -1012.64, y = -1354.62 }, diKendaraan = true,
        item = { { kode = "ikan", tambah = 1, maks = 100, peluang = 100 } } },
      { tipe = "kembali", x = 863.23, y = -1718.28, z = 28.63, r = 5, spawner = 1 },
      { tipe = "titik", x = 859.35, y = -1656.21, z = 29.56, spawner = 1, h = 70.1 },
      { tipe = "ambil", x = 880.74, y = -1663.96, z = 29.37, r = 3, spawner = 1, kaution = 200 },
    },
  },
  [8] = {  -- Penambang (miner)
    tanpaDuty = false,
    sprite = 318, warna = 5,
    ruangGanti = { x = 892.35, y = -2172.77, z = 31.28, nama = "Ruang Ganti Penambang" },
    kendaraan = {
      [1] = { model = "hino", cadangan = "mule" },
    },
    mulai = { [1] = { x = 2962.4, y = 2746.2 } },   -- waypoint setelah kendaraan dinaiki
    zona = {
      { tipe = "antar", x = -169.48, y = -2659.16, z = 5, r = 5, spawner = 1, label = "menjual tembaga", waktu = 500, hapus = 1, butuh = "tembaga", harga = 200, blip = true, blipNama = "Pembeli Tembaga", gps = { x = -148.78, y = -1040.38 } },
      { tipe = "antar", x = -621.04, y = -228.53, z = 37.05, r = 5, spawner = 1, label = "menjual berlian", waktu = 500, hapus = 1, butuh = "berlian", harga = 2000, blip = true, blipNama = "Pembeli Berlian", gps = { x = 2962.4, y = 2746.2 } },
      { tipe = "kerja", x = 1109.14, y = -2007.87, z = 30.01, r = 5, label = "melebur batu", waktu = 4000, hapus = 1, butuh = "batucuci", blip = true, blipNama = "Peleburan", gps = { x = -169.48, y = -2659.16 },
        item = { { kode = "tembaga", tambah = 8, maks = 56, peluang = 100 }, { kode = "besi", tambah = 6, maks = 42, peluang = 100 }, { kode = "emas", tambah = 3, maks = 21, peluang = 100 }, { kode = "berlian", tambah = 1, maks = 50, peluang = 5 } } },
      { tipe = "antar", x = 261.48, y = 207.35, z = 109.28, r = 5, spawner = 1, label = "menjual emas", waktu = 500, hapus = 1, butuh = "emas", harga = 600, blip = true, blipNama = "Pembeli Emas", gps = { x = -621.04, y = -228.53 } },
      { tipe = "antar", x = -148.78, y = -1040.38, z = 26.27, r = 5, spawner = 1, label = "menjual besi", waktu = 500, hapus = 1, butuh = "besi", harga = 250, blip = true, blipNama = "Pembeli Besi", gps = { x = 261.48, y = 207.35 } },
      { tipe = "kerja", x = 2962.4, y = 2746.2, z = 42.39, r = 5, label = "menambang batu", waktu = 3000, hapus = 1, blip = true, blipNama = "Tambang Batu", gps = { x = 289.24, y = 2862.9 },
        item = { { kode = "batu", tambah = 1, maks = 50, peluang = 100 } } },
      { tipe = "kerja", x = 289.24, y = 2862.9, z = 42.64, r = 5, label = "mencuci batu", waktu = 5000, hapus = 1, butuh = "batu", blip = true, blipNama = "Cuci Batu", gps = { x = 1109.14, y = -2007.87 },
        item = { { kode = "batucuci", tambah = 1, maks = 40, peluang = 100 } } },
      { tipe = "kembali", x = 881.93, y = -2198.01, z = 29.51, r = 5, spawner = 1 },
      { tipe = "titik", x = 879.55, y = -2189.79, z = 29.51, spawner = 1, h = 90.1 },
      { tipe = "ambil", x = 884.86, y = -2176.51, z = 29.51, r = 5, spawner = 1, kaution = 200 },
    },
  },
  [9] = {  -- Pengolah Minyak (fueler)
    tanpaDuty = false,
    sprite = 436, warna = 5,
    ruangGanti = { x = 557.93, y = -2327.9, z = 4.82, nama = "Ruang Ganti Pengolah Minyak" },
    kendaraan = {
      [1] = { model = "phantom", trailer = "tanker" },
    },
    mulai = { [1] = { x = 609.58, y = 2856.74 } },   -- waypoint setelah kendaraan dinaiki
    zona = {
      { tipe = "antar", x = 491.4, y = -2163.37, z = 4.91, r = 10, spawner = 1, label = "mengantar bensin", waktu = 500, hapus = 1, butuh = "bensin", harga = 1500, blip = true, blipNama = "Titik Pengantaran", gps = { x = 609.58, y = 2856.74 } },
      { tipe = "kerja", x = 609.58, y = 2856.74, z = 38.9, r = 20, label = "mengebor minyak", waktu = 5000, hapus = 1, blip = true, blipNama = "Ladang Minyak", gps = { x = 2736.94, y = 1417.99 },
        item = { { kode = "minyak", tambah = 1, maks = 24, peluang = 100 } } },
      { tipe = "kerja", x = 265.75, y = -3013.39, z = 4.73, r = 10, label = "mencampur bensin", waktu = 5000, hapus = 1, butuh = "minyaksuling", blip = true, blipNama = "Pencampuran", gps = { x = 491.4, y = -2163.37 },
        item = { { kode = "bensin", tambah = 2, maks = 24, peluang = 100 } } },
      { tipe = "kerja", x = 2736.94, y = 1417.99, z = 23.48, r = 10, label = "menyuling minyak", waktu = 5000, hapus = 2, butuh = "minyak", blip = true, blipNama = "Penyulingan", gps = { x = 265.75, y = -3013.39 },
        item = { { kode = "minyaksuling", tambah = 1, maks = 24, peluang = 100 } } },
      { tipe = "kembali", x = 520.68, y = -2124.21, z = 4.98, r = 5, spawner = 1 },
      { tipe = "titik", x = 570.54, y = -2309.7, z = 4.9, spawner = 1, h = 0 },
      { tipe = "ambil", x = 554.59, y = -2314.43, z = 4.86, r = 3, spawner = 1, kaution = 200 },
    },
  },
  [10] = {  -- Reporter (reporter)
    tanpaDuty = true,
    sprite = 184, warna = 1,
    ruangGanti = { x = -583.8, y = -933.94, z = 23.88, nama = "Ruang Ganti Reporter" },
    kendaraan = {
      [1] = { model = "rumpo" },
    },
    zona = {
      { tipe = "kembali", x = -592.32, y = -908.85, z = 23.76, r = 5, spawner = 1 },
      { tipe = "titik", x = -592.32, y = -908.85, z = 23.76, spawner = 1, h = 270.34 },
      { tipe = "ambil", x = -590.86, y = -910.85, z = 23.87, r = 2, spawner = 1, kaution = 0 },
    },
  },
  [11] = {  -- Tukang Jagal (slaughterer)
    tanpaDuty = false,
    sprite = 256, warna = 5,
    ruangGanti = { x = -1071.13, y = -2003.78, z = 14.78, nama = "Ruang Ganti Tukang Jagal" },
    kendaraan = {
      [1] = { model = "biff" },
    },
    mulai = { [1] = { x = -62.9, y = 6241.46 } },   -- waypoint setelah kendaraan dinaiki
    zona = {
      { tipe = "kerja", x = -62.9, y = 6241.46, z = 30.09, r = 3, label = "menangkap ayam", gps = { x = -77.99, y = 6229.06 }, waktu = 3000, hapus = 1, blip = true, blipNama = "Kandang Ayam",
        item = { { kode = "ayamhidup", tambah = 1, maks = 20, peluang = 100 } } },
      { tipe = "antar", x = -596.15, y = -889.32, z = 24.5, r = 5, spawner = 1, label = "mengantar ayam", gps = { x = -62.9, y = 6241.46 }, waktu = 500, hapus = 1, butuh = "ayamkemas", harga = 350, blip = true, blipNama = "Titik Pengantaran" },
      { tipe = "kerja", x = -101.97, y = 6208.79, z = 30.02, r = 3, label = "mengemas ayam", gps = { x = -596.15, y = -889.32 }, waktu = 4000, hapus = 1, butuh = "ayampotong", blip = false,
        item = { { kode = "ayamkemas", tambah = 5, maks = 100, peluang = 100 } } },
      { tipe = "kerja", x = -77.99, y = 6229.06, z = 30.09, r = 3, label = "memotong ayam", gps = { x = -101.97, y = 6208.79 }, waktu = 5000, hapus = 1, butuh = "ayamhidup", blip = false,
        item = { { kode = "ayampotong", tambah = 1, maks = 20, peluang = 100 } } },
      { tipe = "kembali", x = -1061.51, y = -2008.35, z = 12.16, r = 5, spawner = 1 },
      { tipe = "titik", x = -1048.85, y = -2025.32, z = 12.16, spawner = 1, h = 130.1 },
      { tipe = "ambil", x = -1042.94, y = -2023.25, z = 12.16, r = 3, spawner = 1, kaution = 200 },
    },
  },
  [12] = {  -- Penjahit (tailor)
    tanpaDuty = false,
    sprite = 366, warna = 4,
    ruangGanti = { x = 706.73, y = -960.9, z = 29.39, nama = "Ruang Ganti Penjahit" },
    kendaraan = {
      [1] = { model = "youga2" },
    },
    mulai = { [1] = { x = 1978.92, y = 5171.7 } },   -- waypoint setelah kendaraan dinaiki
    zona = {
      { tipe = "kerja", x = 712.92, y = -970.58, z = 29.39, r = 3, label = "menjahit pakaian", waktu = 4000, hapus = 2, butuh = "kain", blip = false, gps = { x = 429.59, y = -807.34 },
        item = { { kode = "pakaian", tambah = 1, maks = 40, peluang = 100 } } },
      { tipe = "antar", x = 429.59, y = -807.34, z = 28.49, r = 5, spawner = 1, label = "mengantar pakaian", waktu = 500, hapus = 1, butuh = "pakaian", harga = 875, blip = true, blipNama = "Titik Pengantaran", gps = { x = 1978.92, y = 5171.7 } },
      { tipe = "kerja", x = 715.95, y = -959.63, z = 29.39, r = 3, label = "membuat kain", waktu = 5000, hapus = 1, butuh = "wol", blip = false, gps = { x = 712.92, y = -970.58 },
        item = { { kode = "kain", tambah = 2, maks = 80, peluang = 100 } } },
      { tipe = "kembali", x = 693.79, y = -963.01, z = 22.82, r = 3, spawner = 1 },
      { tipe = "titik", x = 767.98, y = -966.53, z = 26.26, spawner = 1, h = 6.15 },
      { tipe = "ambil", x = 740.8, y = -970.06, z = 23.46, r = 3, spawner = 1, kaution = 200 },
      { tipe = "kerja", x = 1978.92, y = 5171.7, z = 46.63, r = 3, label = "mengambil wol", waktu = 3000, hapus = 1, blip = true, blipNama = "Peternakan Domba", gps = { x = 715.95, y = -959.63 },
        item = { { kode = "wol", tambah = 1, maks = 40, peluang = 100 } } },
    },
  },
}

---------------------------------------------------------------- alat bantu
local buf = native.alloc(4)
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end
local function me() return N.PLAYER_PED_ID() end
local function lapor(s) native.notify(s) end
-- jejak crash: satu baris ke roleplay.log SEBELUM native berisiko, supaya baris terakhir sebelum game mati menunjuk penyebabnya
local function jejak(t) if type(log) == "function" then pcall(log, "roleplay: pekerjaan: " .. t) end end
local function jarak(ax, ay, az, bx, by, bz) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2) end
pcall(function() math.randomseed(GetGameTimer()) end)

local function rupiah(n)
  local s = tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1."):reverse()
  return "$" .. (s:gsub("^%.", ""))
end

local function teks(str, x, y, skala, r, g, b)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(r or 255, g or r or 255, b or r or 255, 255)
  N.SET_TEXT_CENTRE(true)
  N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

local function hapusEntitas(e, fn)
  if ada(e) then
    if fn == "DELETE_VEHICLE" and DUNIA and DUNIA.lepasEntitas then DUNIA.lepasEntitas(e) end   -- keluar dari dunia bersama: hilang di layar semua pemain
    N.SET_ENTITY_AS_MISSION_ENTITY(e, true, true)
    native.poke(buf, "i32", e)
    N[fn](buf)
  end
end

local function muatModel(nama)
  local model = native.joaat(nama)
  if not ya(N.IS_MODEL_IN_CDIMAGE(model)) then return nil end
  N.REQUEST_MODEL(model)
  local t = GetGameTimer()
  while not ya(N.HAS_MODEL_LOADED(model)) and GetGameTimer() - t < 5000 do Wait(0) end
  if not ya(N.HAS_MODEL_LOADED(model)) then return nil end
  return model
end

local function muatAnim(dict)
  if ya(N.HAS_ANIM_DICT_LOADED(dict)) then return true end
  N.REQUEST_ANIM_DICT(dict)
  local t = GetGameTimer()
  while not ya(N.HAS_ANIM_DICT_LOADED(dict)) and GetGameTimer() - t < 2000 do Wait(0) end
  return ya(N.HAS_ANIM_DICT_LOADED(dict))
end

-- job bebas yang sedang dipegang pemain (data DATA), atau nil
local function dataJob()
  if not (JOB and JOB.job) then return nil end
  local id = JOB.job()
  return DATA[id], id
end

-- true kalau zona job boleh dipakai sekarang (job bebas + duty, atau job tanpa duty)
local function bolehKerja()
  local d, id = dataJob()
  if not d then return nil end
  if d.tanpaDuty or (JOB.duty and JOB.duty()) then return d, id end
  return nil
end

---------------------------------------------------------------- kendaraan kerja
-- Interior kantor Arcadius (tujuan teleport "Masuk gedung"). Di esx_jobs aslinya interior ini dianggap sudah ada, tapi di PS4 IPL-nya
-- harus diminta sendiri, kalau tidak pemain jatuh ke ruang kosong. Script mencoba IPL di IPL_KANTOR_DAFTAR berurutan sampai interior di
-- koordinat kantor benar-benar ada, lalu mengingat yang berhasil. Urutan = prioritas tema (02b Executive, 02c, 02a, 01a Old Spice, 03a Power Broker).
local IPL_KANTOR_DAFTAR = { "ex_dt1_02_office_02b", "ex_dt1_02_office_02c", "ex_dt1_02_office_02a", "ex_dt1_02_office_01a", "ex_dt1_02_office_03a" }
local IPL_KANTOR = IPL_KANTOR_DAFTAR[1]
local KANTOR_XYZ = { x = -141.1987, y = -620.913, z = 168.8205 }
local kantorIpl = nil          -- IPL yang berhasil memunculkan interior (diisi otomatis)

local function idKantor()
  local id
  pcall(function() id = N.GET_INTERIOR_AT_COORDS(KANTOR_XYZ.x, KANTOR_XYZ.y, KANTOR_XYZ.z) end)
  if id and id ~= 0 then return id end
  return nil
end

-- tahan interior di memori + segarkan
local function pinKantor()
  local id = idKantor()
  if id then pcall(function() N.PIN_INTERIOR_IN_MEMORY(id); N.REFRESH_INTERIOR(id) end) end
  return id
end

-- minta IPL kantor, muat area sekitarnya walau pemain jauh, tunggu interior ada (maks ms). true kalau interior ada.
local function tungguKantor(ms)
  pcall(function() N.NEW_LOAD_SCENE_START_SPHERE(KANTOR_XYZ.x, KANTOR_XYZ.y, KANTOR_XYZ.z, 80.0, 0) end)
  local t, ok = GetGameTimer(), false
  while GetGameTimer() - t < ms do
    local id = idKantor()
    if id then
      local siap = false
      pcall(function() siap = ya(N.IS_INTERIOR_READY(id)) end)
      if siap then ok = true; break end
    end
    Wait(100)
  end
  pcall(function() N.NEW_LOAD_SCENE_STOP() end)
  return ok
end

local function muatKantor()
  if idKantor() and kantorIpl then pinKantor(); return true end
  for _, nama in ipairs(IPL_KANTOR_DAFTAR) do
    jejak("kantor: REQUEST_IPL " .. nama)
    pcall(function() N.REQUEST_IPL(nama) end)
    if tungguKantor(1500) then
      kantorIpl = nama
      pinKantor()
      return true
    end
    jejak("kantor: REMOVE_IPL " .. nama .. " (tidak memunculkan interior)")
    pcall(function() N.REMOVE_IPL(nama) end)      -- tidak memunculkan interior: cabut, coba kandidat berikutnya
  end
  return false
end

local kantorSiap = false

-- Semua IPL untuk lokasi yang dipakai script plugin ini. aktif = false untuk mematikan satu grup. muat = IPL yang diminta,
-- hapus = IPL versi lama / palsu yang dicabut, pin = titik interior yang ditahan di memori (supaya tidak hilang saat jauh).
-- Pillbox, kamar mayat, dan grup story mode di bawah belum terverifikasi di PS4: mengganti IPL saat game berjalan bisa membuat crash.
-- Mission Row tetap aktif = false di sini karena dimuat terpisah (butuh DLC mrpd).
-- Lokasi tanpa IPL khusus (bank Fleeca / Pacific Standard, toko 24/7 / LTD / Rob's, garasi, Mount Zonah, Sandy Shores, Paleto) memang
-- sudah tampil bawaan game, jadi tidak ada di sini. Showroom (shr_int) dimuat oleh vehicleshop.lua.
local IPL_LOKASI = {
  { nama = "Kantor Arcadius (Job Center / San Andreas Times)", aktif = false,   -- dimuat & diverifikasi saat "Masuk gedung" (muatKantor), bukan buta di awal sesi
   
    muat = { IPL_KANTOR }, pin = { { -141.1987, -620.913, 168.8205 } } },
  { nama = "Kandang ayam (Tukang Jagal)", aktif = true,
    hapus = { "CS1_02_cf_offmission" },
    muat = { "CS1_02_cf_onmission1", "CS1_02_cf_onmission2", "CS1_02_cf_onmission3", "CS1_02_cf_onmission4" } },
  { nama = "Pabrik pakaian (Penjahit)", aktif = true,
    muat = { "id2_14_during_door", "id2_14_during1" } },
  { nama = "Rumah Sakit Pillbox (job Medis)", aktif = true,
    muat = { "RC12B_HospitalInterior" }, pin = { { 308.5, -594.0, 43.3 } } },
  { nama = "Kamar mayat Pillbox", aktif = true,
    muat = { "coronertrash", "Coroner_Int_on" }, pin = { { 275.4, -1361.0, 24.5 } } },
  -- IPL bawaan story mode (tidak perlu ON_ENTER_MP). Kalau crash setelah salah satu dimuat, lihat baris "ipl mulai" terakhir di log
  -- lalu jadikan grup itu aktif = false.
  { nama = "Farmhouse", aktif = true, muat = { "farm", "farmint", "farm_props" } },
  { nama = "Lobi LifeInvader", aktif = true, muat = { "facelobby" } },
  { nama = "Terowongan", aktif = true, muat = { "v_tunnel_hole" } },
  { nama = "Kantor Polisi Mission Row (job Polisi)", aktif = false, mp = true,   -- butuh DLC mrpd terpasang
    muat = { "hei_dt1_19_interior_0_heist_police_dlc_milo_" }, pin = { { 441.0, -982.0, 30.7 } } },
}

local function siapkanSemuaIpl()
  jejak("siapkanSemuaIpl mulai")
  for _, g in ipairs(IPL_LOKASI) do
    if g.aktif then
      Wait(500)                       -- jeda antar grup supaya streaming tidak menumpuk
      jejak("ipl mulai: " .. g.nama)
      pcall(function()
        for _, n in ipairs(g.hapus or {}) do jejak("  REMOVE_IPL " .. n); N.REMOVE_IPL(n) end
        for _, n in ipairs(g.muat or {}) do jejak("  REQUEST_IPL " .. n); N.REQUEST_IPL(n) end
        if g.mp then            -- tunggu IPL aktif sebelum interiornya ditahan (maks 5 detik)
          for _, n in ipairs(g.muat or {}) do
            local t = GetGameTimer()
            while not ya(N.IS_IPL_ACTIVE(n)) and GetGameTimer() - t < 5000 do Wait(0) end
            jejak("  IPL " .. n .. " aktif: " .. tostring(ya(N.IS_IPL_ACTIVE(n))))
          end
        end
      end)
      for _, c in ipairs(g.pin or {}) do
        jejak("  pin interior " .. c[1] .. "," .. c[2])
        pcall(function()
          local id = N.GET_INTERIOR_AT_COORDS(c[1] + 0.0, c[2] + 0.0, c[3] + 0.0)
          if id and id ~= 0 then N.PIN_INTERIOR_IN_MEMORY(id); N.REFRESH_INTERIOR(id) end
        end)
      end
    end
  end
end

local function siapkanKantor()
  pcall(function() N.REQUEST_IPL(kantorIpl or IPL_KANTOR) end)
  pinKantor()
end

local function pindah(ke)
  local ped = me()
  jejak("pindah ke " .. ke.x .. "," .. ke.y .. "," .. ke.z)
  local kekantor = math.abs(ke.x - KANTOR_XYZ.x) < 40.0 and math.abs(ke.y - KANTOR_XYZ.y) < 40.0 and ke.z > 150.0
  -- tujuan di dalam gedung Arcadius: pastikan IPL + interiornya termuat dulu supaya tidak jatuh ke ruang kosong
  local ada = true
  if kekantor then
    ada = muatKantor()
    if not ada then lapor("interior kantor belum termuat\ncoba lagi sebentar") end
  end
  N.REQUEST_COLLISION_AT_COORD(ke.x + 0.0, ke.y + 0.0, ke.z + 0.0)
  N.SET_ENTITY_COORDS_NO_OFFSET(ped, ke.x + 0.0, ke.y + 0.0, ke.z + 0.0, false, false, false)
  if kekantor then
    pcall(function() N.FREEZE_ENTITY_POSITION(ped, true) end)       -- tahan di tempat sampai lantai termuat
    local t = GetGameTimer()
    while GetGameTimer() - t < 4000 do
      local siap = false
      pcall(function() siap = ya(N.HAS_COLLISION_LOADED_AROUND_ENTITY(ped)) end)
      if siap and idKantor() then break end
      if not idKantor() and GetGameTimer() - t > 1000 then muatKantor() end     -- setelah tiba, area sudah di-stream: coba lagi
      Wait(100)
    end
    pcall(function() N.FREEZE_ENTITY_POSITION(ped, false) end)
  end
end

local kend = nil          -- { v, trailer, spawner, kaution, hpMaks }
local sibuk = false       -- sedang bekerja (progres) atau mengurus kendaraan

-- ikut didaftarkan sebagai kendaraan dinas supaya sapuan mobil kosong di roleplay.lua tidak menghapusnya saat pemain turun
do
  local lama = JOB.kendaraanDinas
  function JOB.kendaraanDinas()
    local t = lama and lama() or {}
    if kend then
      if ada(kend.v) then t[#t + 1] = kend.v end
      if ada(kend.trailer) then t[#t + 1] = kend.trailer end
    end
    return t
  end
end

-- kendaraan kerja sipil yang ditinggal (keluar / putus) diambil lagi. Trailer tidak ikut (tidak disinkronkan).
do
  local lama = JOB.klaimDinas
  function JOB.klaimDinas(v, model)
    local d = DATA[JOB.job()]
    if not d then return lama and lama(v, model) end
    if kend and ada(kend.v) then return nil end
    for spawner, spec in pairs(d.kendaraan or {}) do
      for _, nama in pairs({ spec.model, spec.cadangan }) do
        if (native.joaat(nama) & 0xFFFFFFFF) == model then
          local kaut = 0
          for _, z in ipairs(d.zona) do
            if z.tipe == "ambil" and z.spawner == spawner then kaut = z.kaution or 0 end
          end
          kend = { v = v, spawner = spawner, kaution = kaut, hpMaks = 1000.0 }
          return function(baru) if kend then kend.v = baru end end
        end
      end
    end
  end
end

local function kondisiMesin(k)
  if not ada(k.v) then return 0.0 end
  local h = tonumber(N.GET_VEHICLE_ENGINE_HEALTH(k.v)) or 0.0
  return math.max(0.0, math.min(1.0, h / k.hpMaks))
end

local ruteTunda               -- titik kerja pertama, dipasang begitu pemain duduk di kendaraan kerja

local function waypoint(p) if p then N.SET_NEW_WAYPOINT(p.x + 0.0, p.y + 0.0) end end

-- hapus kendaraan kerja; refund = true -> jaminan kembali sebanding kondisi mesin
local function simpanKendaraan(refund)
  local k = kend
  if not k then return end
  kend, ruteTunda = nil, nil
  local kembali = 0
  if refund and k.kaution > 0 then
    kembali = math.floor(k.kaution * kondisiMesin(k) + 0.5)
    if kembali > 0 then JOB.tambahUang(kembali) end
  end
  if ada(k.trailer) then hapusEntitas(k.trailer, "DELETE_VEHICLE") end
  hapusEntitas(k.v, "DELETE_VEHICLE")
  if k.kaution > 0 then
    lapor(refund and ("jaminan kembali " .. rupiah(kembali) .. "\nkondisi mesin " .. math.floor(kondisiMesin(k) * 100 + 0.5) .. "%")
                   or "jaminan " .. rupiah(k.kaution) .. " tidak kembali")
  end
end

local function cariTitik(d, spawner)
  for _, z in ipairs(d.zona) do
    if z.tipe == "titik" and z.spawner == spawner then return z end
  end
end

local function ambilKendaraan(d, zn, otomatis)
  -- kendaraan dari spawner lain (truk -> perahu Nelayan) ditukar otomatis di bawah
  if kend and ada(kend.v) and kend.spawner == zn.spawner then lapor("kamu sudah punya kendaraan kerja\nkembalikan dulu"); return end
  local spec, titik = d.kendaraan[zn.spawner], cariTitik(d, zn.spawner)
  if not (spec and titik) then lapor("kendaraan tidak tersedia"); return end
  local kaut = zn.kaution or 0
  if kaut > 0 and JOB.uang() < kaut then lapor("uang tidak cukup\njaminan " .. rupiah(kaut)); return end
  local halang = N.GET_CLOSEST_VEHICLE(titik.x, titik.y, titik.z, 5.0, 0, 70)
  if ada(halang) then lapor("ada kendaraan menghalangi\ntitik muncul!"); return end

  sibuk = true
  if kend and ada(kend.v) then simpanKendaraan(true) end
  local model = muatModel(spec.model) or (spec.cadangan and muatModel(spec.cadangan))
  if not model then lapor("kendaraan tidak tersedia / gagal dimuat"); sibuk = false; return end
  local v = N.CREATE_VEHICLE(model, titik.x, titik.y, titik.z, titik.h + 0.0, false, false, false)
  N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
  if not ada(v) then lapor("kendaraan gagal dibuat"); sibuk = false; return end
  N.SET_ENTITY_AS_MISSION_ENTITY(v, true, true)
  if not spec.perahu then N.SET_VEHICLE_ON_GROUND_PROPERLY(v, 5.0) end
  N.SET_VEHICLE_NUMBER_PLATE_TEXT(v, "WORK" .. math.random(100, 900))

  local trailer
  if spec.trailer then
    local tm = muatModel(spec.trailer)
    if tm then
      trailer = N.CREATE_VEHICLE(tm, titik.x, titik.y, titik.z, titik.h + 0.0, false, false, false)
      N.SET_MODEL_AS_NO_LONGER_NEEDED(tm)
      if ada(trailer) then
        N.SET_ENTITY_AS_MISSION_ENTITY(trailer, true, true)
        N.ATTACH_VEHICLE_TO_TRAILER(v, trailer, 1.1)
      end
    end
  end

  if kaut > 0 then JOB.kurangUang(kaut) end
  local px, py, pz = N.GET_ENTITY_COORDS(me(), true)
  if otomatis and jarak(px, py, pz, titik.x, titik.y, titik.z) > 15.0 then   -- kendaraan dinas otomatis: duduk hanya kalau dekat, kalau tidak beri waypoint
    N.SET_NEW_WAYPOINT(titik.x + 0.0, titik.y + 0.0)
  else
    N.SET_PED_INTO_VEHICLE(me(), v, -1)
  end
  local hp = tonumber(N.GET_VEHICLE_ENGINE_HEALTH(v)) or 1000.0
  kend = { v = v, trailer = ada(trailer) and trailer or nil, spawner = zn.spawner, kaution = kaut, hpMaks = math.max(hp, 1.0) }
  -- daftarkan ke dunia bersama (mobil_dunia.lua): tetap terlihat pemain lain saat aku turun. Trailer tidak ikut disinkronkan.
  if DUNIA and DUNIA.daftarDinas then
    local ok, e = pcall(DUNIA.daftarDinas, v, { ganti = function(baru) if kend then kend.v = baru end end })
    if not ok and type(log) == "function" then pcall(log, "pekerjaan: daftarDinas gagal: " .. tostring(e)) end
  end
  ruteTunda = d.mulai and d.mulai[zn.spawner]
  lapor("kendaraan kerja siap" .. (kaut > 0 and ("\njaminan -" .. rupiah(kaut)) or ""))
  sibuk = false
end

local function kembalikanKendaraan(zn)
  if not (kend and ada(kend.v)) then lapor("kamu tidak punya kendaraan kerja"); return end
  if kend.spawner ~= zn.spawner then lapor("bukan titik pengembalian\nkendaraan ini"); return end
  local ped = me()
  if not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then lapor("kamu harus duduk di kendaraan"); return end
  local v = N.GET_VEHICLE_PED_IS_IN(ped, false)
  if v ~= kend.v or N.GET_PED_IN_VEHICLE_SEAT(v, -1) ~= ped then lapor("ini bukan kendaraan kerjamu\natau kamu bukan pengemudi"); return end
  if zn.tp then                     -- perahu: setelah dikembalikan, pemain dipindah ke dermaga (Teleport asli esx_jobs)
    simpanKendaraan(true)
    pindah(zn.tp)
    return
  end
  N.TASK_LEAVE_VEHICLE(ped, v, 0)
  Wait(800)
  simpanKendaraan(true)
end

---------------------------------------------------------------- bar progres
-- true kalau selesai, false kalau dibatalkan (O), keluar zona, sekarat, atau keluar roleplay. cek() = syarat tambahan tiap frame.
local function progres(label, ms, cek)
  local t0 = GetGameTimer()
  local selesai = true
  while GetGameTimer() - t0 < ms do
    if not aktif() or sekarat() then selesai = false; break end
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    if tekan(202) then selesai = false; break end
    if cek and not cek() then selesai = false; break end
    local f = (GetGameTimer() - t0) / ms
    if PROGRES and PROGRES.gambar then PROGRES.gambar(label, f)
    else
      N.DRAW_RECT(0.5, 0.9, 0.22, 0.02, 0, 0, 0, 190)
      N.DRAW_RECT(0.39 + 0.11 * f, 0.9, 0.22 * f, 0.012, 240, 240, 240, 255)
      teks(label, 0.5, 0.855, 0.42, 255)
    end
    Wait(0)
  end
  return selesai
end

---------------------------------------------------------------- kerja (zona "kerja")
local function didalamZona(zn)
  local x, y, z = N.GET_ENTITY_COORDS(me(), true)
  return jarak(x, y, z, zn.x, zn.y, zn.z) < zn.r
end

local NAMA_ITEM = {   -- kode inventory -> nama tampil (sama dengan inventory.lua)
  kayu = "Kayu", kayupotong = "Kayu Potong", papan = "Paket Papan", ikan = "Ikan", batu = "Batu", batucuci = "Batu Cuci",
  tembaga = "Tembaga", besi = "Besi", emas = "Emas", berlian = "Berlian", minyak = "Minyak Mentah",
  minyaksuling = "Minyak Suling", bensin = "Bensin", wol = "Wol", kain = "Kain", pakaian = "Pakaian",
  ayamhidup = "Ayam Hidup", ayampotong = "Ayam Potong", ayamkemas = "Ayam Kemasan",
}
local function nama(kode) return NAMA_ITEM[kode] or kode end

-- satu siklus kerja (server/main.lua Work): beri item, kurangi bahan.
-- return true kalau boleh lanjut; false + pesan kalau harus berhenti (bahan habis, batas bawa, inventory penuh)
local function siklusKerja(zn)
  if zn.butuh and INVENTORY.jumlah(zn.butuh) < (zn.hapus or 1) then
    return false, "bahan tidak cukup\n" .. nama(zn.butuh)
  end
  local utama = zn.item[1]
  if INVENTORY.jumlah(utama.kode) >= utama.maks then
    return false, "tidak bisa membawa lebih banyak\n" .. nama(utama.kode)
  end
  if not INVENTORY.muat(utama.kode, utama.tambah) then return false, "inventory penuh" end
  for _, it in ipairs(zn.item) do
    -- item lain (peleburan: besi, emas, berlian) dilewati diam-diam kalau sudah di batas / tidak muat / peluang gagal
    if INVENTORY.jumlah(it.kode) < it.maks and INVENTORY.muat(it.kode, it.tambah)
       and (it.peluang >= 100 or math.random(100) <= it.peluang) then
      INVENTORY.tambah(it.kode, it.tambah)
    end
  end
  if zn.butuh then INVENTORY.kurang(zn.butuh, zn.hapus or 1) end
  return true
end

local function kerja(d, zn)
  if not INVENTORY then lapor("inventory belum aktif"); return end
  local ped = me()
  if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) and not zn.diKendaraan then lapor("kamu harus berjalan kaki\nuntuk bekerja"); return end
  sibuk = true
  if zn.gps then N.SET_NEW_WAYPOINT(zn.gps.x + 0.0, zn.gps.y + 0.0) end   -- langkah berikutnya
  local _, idJob = dataJob()
  local def = animasiKerja(idJob, zn.label)
  jejak("kerja job " .. tostring(idJob) .. " '" .. tostring(zn.label) .. "' anim " .. tostring(def.skenario or def[1]))
  local main, skenario = false, def.skenario ~= nil
  local klip = not skenario and def or nil
  local function putar()
    if skenario then
      N.TASK_START_SCENARIO_IN_PLACE(me(), def.skenario, 0, true)
    else
      N.TASK_PLAY_ANIM(me(), klip[1], klip[2], 8.0, -8.0, -1, klip[3] or 49, 0.0, false, false, false)
    end
  end
  if not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then
    if not skenario and not muatAnim(klip[1]) then
      klip = muatAnim(ANIM_CADANGAN[1]) and ANIM_CADANGAN or nil   -- animasi job gagal dimuat: pakai clipboard
    end
    if skenario or klip then
      -- sisa animasi kerja sebelumnya dibuang, beri jeda beberapa frame sebelum mulai lagi
      N.CLEAR_PED_TASKS_IMMEDIATELY(me())
      Wait(200)
      putar()
      main = true
      if KERJA_SINKRON then                             -- pemain lain melihat animasi yang sama
        KERJA_SINKRON.mulai(skenario and { skenario = def.skenario } or { klip[1], klip[2], klip[3] or 49 })
      end
    end
  end
  local cekAnimAt, gagal = GetGameTimer(), 0
  local function jagaAnim()                             -- animasi terputus di tengah kerja: putar lagi
    if not main or GetGameTimer() - cekAnimAt < 1500 then return end
    cekAnimAt = GetGameTimer()
    if ya(N.IS_PED_RAGDOLL(me())) or ya(N.IS_PED_GETTING_UP(me())) then return end
    local jalan
    if skenario then jalan = ya(N.IS_PED_USING_ANY_SCENARIO(me()))
    else jalan = ya(N.IS_ENTITY_PLAYING_ANIM(me(), klip[1], klip[2], 3)) end
    jejak("anim kerja " .. tostring(skenario and def.skenario or klip[1]) .. " jalan=" .. tostring(jalan))
    if jalan then gagal = 0; return end
    gagal = gagal + 1
    -- skenario tetap tidak mau mulai: pakai klip animasi biasa
    if skenario and gagal >= 2 and muatAnim(ANIM_CADANGAN[1]) then
      skenario, klip = false, ANIM_CADANGAN
      N.CLEAR_PED_TASKS_IMMEDIATELY(me())
      if KERJA_SINKRON then KERJA_SINKRON.mulai({ klip[1], klip[2], klip[3] }) end
    end
    putar()
  end
  local cek = function()
    if not bolehKerja() then return false end
    if not (didalamZona(zn) and (zn.diKendaraan or not ya(N.IS_PED_IN_ANY_VEHICLE(me(), false)))) then return false end
    jagaAnim()
    return true
  end
  while cek() do
    if not progres(zn.label, zn.waktu, cek) then break end
    local ok, pesan = siklusKerja(zn)
    if not ok then lapor(pesan); break end
  end
  if main then
    if KERJA_SINKRON then KERJA_SINKRON.selesai() end
    if skenario then N.CLEAR_PED_TASKS_IMMEDIATELY(me()) else N.CLEAR_PED_TASKS(me()) end   -- skenario: props ikut hilang
  end
  sibuk = false
end

---------------------------------------------------------------- antar (zona "antar")
-- waypoint ke langkah berikutnya; pembeli yang barangnya tidak kamu bawa dilewati (mis. berlian tidak dapat)
local function ruteSesudahAntar(d, zn)
  local p = zn.gps
  for _ = 1, #d.zona do
    local lewati
    for _, z in ipairs(d.zona) do
      if p and z.tipe == "antar" and z.x == p.x and z.y == p.y and INVENTORY.jumlah(z.butuh) < (z.hapus or 1) then lewati = z.gps end
    end
    if not lewati then break end
    p = lewati
  end
  waypoint(p)
end

local function antar(d, zn)
  if not INVENTORY then lapor("inventory belum aktif"); return end
  if INVENTORY.jumlah(zn.butuh) < (zn.hapus or 1) then lapor("kamu tidak punya\n" .. nama(zn.butuh)); return end
  sibuk = true
  local jumlah, uang = 0, 0
  local cek = function() return bolehKerja() ~= nil and didalamZona(zn) end
  while cek() and INVENTORY.jumlah(zn.butuh) >= (zn.hapus or 1) do
    if not progres(zn.label, zn.waktu, cek) then break end
    if INVENTORY.kurang(zn.butuh, zn.hapus or 1) then
      JOB.tambahUang(zn.harga)
      jumlah, uang = jumlah + (zn.hapus or 1), uang + zn.harga
    end
  end
  if jumlah > 0 and INVENTORY.jumlah(zn.butuh) < (zn.hapus or 1) then ruteSesudahAntar(d, zn) end
  if jumlah > 0 then lapor("terjual " .. jumlah .. " " .. nama(zn.butuh) .. "\n+" .. rupiah(uang)) end
  sibuk = false
end

---------------------------------------------------------------- blip job
local blipsJob, blipUntuk, blipCek = {}, nil, 0

local function buatBlip(x, y, z, sprite, warna, nama)
  local b = N.ADD_BLIP_FOR_COORD(x + 0.0, y + 0.0, z + 0.0)
  N.SET_BLIP_SPRITE(b, sprite)
  N.SET_BLIP_DISPLAY(b, 2)
  N.SET_BLIP_COLOUR(b, warna)
  N.SET_BLIP_AS_SHORT_RANGE(b, false)
  N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(nama)
  N.END_TEXT_COMMAND_SET_BLIP_NAME(b)
  if BLIP_AMAN then BLIP_AMAN[b] = true end
  return b
end

local function hapusBlipJob()
  for _, b in ipairs(blipsJob) do
    if b and ya(N.DOES_BLIP_EXIST(b)) then hapusBlipAman(b) end
    if b and BLIP_AMAN then BLIP_AMAN[b] = nil end
  end
  blipsJob, blipUntuk = {}, nil
end

local function blipLengkap()
  if #blipsJob == 0 then return false end
  for _, b in ipairs(blipsJob) do
    if not (b and ya(N.DOES_BLIP_EXIST(b))) then return false end
  end
  return true
end

local function pasangBlipJob(d, id)
  hapusBlipJob()
  blipUntuk = id
  local g = d.ruangGanti
  jejak("blip job " .. tostring(id) .. ": ruang ganti")
  blipsJob[1] = buatBlip(g.x, g.y, g.z, d.sprite, d.warna, g.nama or "Ruang Ganti")
  for i, z in ipairs(d.zona) do
    if z.blip then
      jejak("blip job " .. tostring(id) .. ": zona " .. i)
      blipsJob[#blipsJob + 1] = buatBlip(z.x, z.y, z.z, d.sprite, d.warna, z.blipNama or z.label or "Titik Kerja")   -- nama tidak boleh nil
    end
  end
  jejak("blip job " .. tostring(id) .. ": selesai (" .. #blipsJob .. ")")
end

---------------------------------------------------------------- zona: marker, prompt, aksi
local WARNA = { kerja = { 204, 204, 0 }, antar = { 204, 204, 0 }, ambil = { 204, 204, 0 }, kembali = { 255, 0, 0 } }
local HINT = { kerja = "bekerja", antar = "mengantar", ambil = "ambil kendaraan kerja", kembali = "kembalikan kendaraan" }

local function gambarMarker(x, y, z, r, w)
  local s = math.min(r * 2.0, 30.0)
  N.DRAW_MARKER(1, x, y, z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, s, s, 1.0, w[1], w[2], w[3], 100,
    false, false, 2, false, nil, nil, false)
end

-- kendaraan dinas dimuat otomatis saat mulai kerja: kendaraan pertama job (zona \"ambil\" pertama), titik muncul dan jaminan sama dengan
-- ambil manual. Hanya kalau pemain sudah dekat titik muncul (< 80 m, supaya peta sudah termuat); selain itu ambil manual di lingkaran kuning.
local function muatKendaraanDinas(d)
  if kend and ada(kend.v) then return end
  local zn
  for _, z in ipairs(d.zona) do if z.tipe == "ambil" then zn = z; break end end
  if not zn then return end
  local titik = cariTitik(d, zn.spawner)
  if not titik then return end
  waypoint(zn)
  Wait(1200)                                          -- beri waktu baju berganti dulu
  if not (bolehKerja() and aktif() and not sekarat()) then return end
  local x, y, z = N.GET_ENTITY_COORDS(me(), true)
  if jarak(x, y, z, titik.x, titik.y, titik.z) > 80.0 then
    lapor("kendaraan dinas menunggu\ndi lingkaran kuning (ambil manual)")
    return
  end
  ambilKendaraan(d, zn, true)
end

local function jalankanZona(d, zn)
  if zn.tipe == "kerja" then kerja(d, zn)
  elseif zn.tipe == "antar" then antar(d, zn)
  elseif zn.tipe == "ambil" then ambilKendaraan(d, zn)
  elseif zn.tipe == "kembali" then kembalikanKendaraan(zn) end
end

-- Peleburan (penambang): interior bawaan "v_foundry". Di awal interiornya tidak aktif, jadi harus dibuka (CAP + DISABLE
-- = false) lalu IPL-nya diminta. Dimuat tiap PS4 sendiri (tidak disinkronkan), jadi harus dicek ulang: dipasang lagi kalau
-- peta berganti (ON_ENTER_MP dari casino / cayo / motel / rumah), interiornya belum siap, dan sekali lagi saat sudah dekat.
local LEBUR = { x = 1087.195, y = -1988.445, z = 28.649 }
local leburId, leburPeta, leburDekat, leburAt = nil, nil, false, 0

local function bukaLebur(id)
  pcall(function() N.CAP_INTERIOR(id, false) end)   -- tidak tersedia di 1.59
  N.DISABLE_INTERIOR(id, false)
  N.REQUEST_IPL("v_foundry")
  N.PIN_INTERIOR_IN_MEMORY(id)
  N.REFRESH_INTERIOR(id)
  Wait(1000)
  log("pekerjaan: interior v_foundry = " .. tostring(id) .. " ipl=" .. tostring(ya(N.IS_IPL_ACTIVE("v_foundry")))
      .. " siap=" .. tostring(ya(N.IS_INTERIOR_READY(id))) .. " mati=" .. tostring(ya(N.IS_INTERIOR_DISABLED(id)))
      .. " peta=" .. tostring(PETA_VERSI))
end

-- PETA_VERSI naik tiap ada script yang memuat peta online, supaya interior di bawah dipasang ulang
PETA_VERSI = PETA_VERSI or 0
do
  local asli = N.ON_ENTER_MP
  N.ON_ENTER_MP = function(...)
    PETA_VERSI = PETA_VERSI + 1
    return asli(...)
  end
end

CreateThread(function()
  while true do
    if aktif() then
      local ok, err = pcall(function()
        local x, y = N.GET_ENTITY_COORDS(me(), true)
        local j2 = (x - LEBUR.x) ^ 2 + (y - LEBUR.y) ^ 2
        if j2 > 200.0 ^ 2 then leburId, leburDekat = nil, false; return end
        local id = N.GET_INTERIOR_AT_COORDS(LEBUR.x, LEBUR.y, LEBUR.z) or 0
        if id == 0 then N.REQUEST_IPL("v_foundry"); leburId = nil; return end   -- belum ter-stream: coba lagi
        local now, dekat = GetGameTimer(), j2 < 80.0 ^ 2
        local baru = id ~= leburId or leburPeta ~= PETA_VERSI
        -- selama masih di dekatnya dan interiornya belum jadi, dicoba terus (tiap 6 detik), tidak berhenti setelah 5x.
        -- Yang sudah siap tidak disegarkan lagi, supaya tidak berkedip.
        local belumSiap = ya(N.IS_INTERIOR_DISABLED(id)) or not ya(N.IS_INTERIOR_READY(id))
        local ulang = dekat and belumSiap and now - leburAt >= 6000
        if baru or ulang or (dekat and not leburDekat) then
          leburId, leburPeta, leburAt = id, PETA_VERSI, now
          bukaLebur(id)
        end
        leburDekat = dekat
      end)
      if not ok then log("pekerjaan: v_foundry gagal: " .. tostring(err)) end
    end
    Wait(3000)
  end
end)

-- Pengaman peleburan: tahan pemain sampai lantainya siap, dan angkat lagi kalau terlanjur jatuh lewat lantai bolong.
CreateThread(function()
  local aman, sudahTahan = nil, false
  while true do
    local jeda = 1000
    if aktif() then
      local ok, err = pcall(function()
        local ped = me()
        local x, y, z = N.GET_ENTITY_COORDS(ped, true)
        local j2 = (x - LEBUR.x) ^ 2 + (y - LEBUR.y) ^ 2
        if j2 > 80.0 ^ 2 then
          sudahTahan = false
          if j2 < 200.0 ^ 2 and z > 20.0 and not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) and not ya(N.IS_PED_FALLING(ped)) then
            aman = { x = x, y = y, z = z }
          end
          return
        end
        jeda = 200
        local ent = ped
        if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then ent = N.GET_VEHICLE_PED_IS_IN(ped, false) end
        local function siap()
          local id = N.GET_INTERIOR_AT_COORDS(LEBUR.x, LEBUR.y, LEBUR.z) or 0
          return id ~= 0 and not ya(N.IS_INTERIOR_DISABLED(id)) and ya(N.IS_INTERIOR_READY(id))
        end
        local jatuh = z < 20.0 and aman ~= nil
        if not jatuh and (sudahTahan or siap()) then return end
        sudahTahan = true
        log("pekerjaan: peleburan ditahan, jatuh=" .. tostring(jatuh))
        N.FREEZE_ENTITY_POSITION(ent, true)
        if jatuh then N.SET_ENTITY_COORDS_NO_OFFSET(ent, aman.x, aman.y, aman.z + 0.5, false, false, false) end
        local t = GetGameTimer()
        while not siap() and GetGameTimer() - t < 8000 do
          local id = N.GET_INTERIOR_AT_COORDS(LEBUR.x, LEBUR.y, LEBUR.z) or 0
          if id ~= 0 then bukaLebur(id) else N.REQUEST_IPL("v_foundry"); Wait(500) end
        end
        N.REQUEST_COLLISION_AT_COORD(LEBUR.x, LEBUR.y, LEBUR.z)
        Wait(500)
        N.FREEZE_ENTITY_POSITION(ent, false)
        log("pekerjaan: peleburan dilepas, siap=" .. tostring(siap()))
      end)
      if not ok then log("pekerjaan: pengaman peleburan gagal: " .. tostring(err)) end
    end
    Wait(jeda)
  end
end)

-- Kantor polisi Mission Row: pola sama dengan v_foundry (hanya saat dekat, tanpa ON_ENTER_MP).
local POLISI = { x = 441.0, y = -982.0, z = 30.7 }
local POLISI_IPL = "hei_dt1_19_interior_0_heist_police_dlc_milo_"
local BUTUH_MRPD = false        -- false = tes interior bawaan tanpa DLC mrpd
local polisiId, polisiPeta = nil, nil
log("roleplay polisi: script siap v3, BUTUH_MRPD=" .. tostring(BUTUH_MRPD))
CreateThread(function()
  while true do
    if aktif() and (not BUTUH_MRPD or (UNDUH_DLC and UNDUH_DLC.terpasang.mrpd)) then
      local ok, err = pcall(function()
        local x, y = N.GET_ENTITY_COORDS(me(), true)
        if (x - POLISI.x) ^ 2 + (y - POLISI.y) ^ 2 > 200.0 ^ 2 then polisiId = nil; return end
        local id = N.GET_INTERIOR_AT_COORDS(POLISI.x, POLISI.y, POLISI.z) or 0
        -- sekali per interior / pergantian peta. Jangan diulang hanya karena IPL belum "aktif": REFRESH_INTERIOR yang
        -- berulang membuat kantor polisi berkedip.
        if id == polisiId and polisiPeta == PETA_VERSI then return end
        polisiId, polisiPeta = id, PETA_VERSI
        if id ~= 0 then
          pcall(function() N.CAP_INTERIOR(id, false) end)   -- tidak tersedia di 1.59
          N.DISABLE_INTERIOR(id, false)
        end
        log("pekerjaan: polisi REQUEST_IPL")
        N.REQUEST_IPL(POLISI_IPL)
        if id ~= 0 then
          N.PIN_INTERIOR_IN_MEMORY(id)
          N.REFRESH_INTERIOR(id)
        end
        log("pekerjaan: interior polisi = " .. tostring(id))
        local t = GetGameTimer()
        while not ya(N.IS_IPL_ACTIVE(POLISI_IPL)) and GetGameTimer() - t < 5000 do Wait(0) end
        log("roleplay polisi: interior=" .. tostring(id) .. " ipl_aktif=" .. tostring(ya(N.IS_IPL_ACTIVE(POLISI_IPL)))
            .. " mrpd=" .. tostring(UNDUH_DLC ~= nil and UNDUH_DLC.terpasang.mrpd == true))
      end)
      if not ok then log("pekerjaan: polisi gagal: " .. tostring(err)) end
    end
    Wait(3000)
  end
end)

CreateThread(function()
  local jejakJob = false
  local terakhirKerja = nil
  local terakhirGrade = nil
  local ipl = false
  while true do
    if aktif() then
      if not ipl then                       -- semua IPL lokasi script (lihat IPL_LOKASI)
        ipl = true
        CreateThread(function()       -- di thread sendiri + tunda: jangan bersamaan dengan memilih job / memuat blip
          Wait(8000)
          if aktif() then siapkanSemuaIpl() end
        end)
      end

      local d, id = dataJob()
      local duty = JOB and JOB.duty and JOB.duty()
      if id ~= jejakJob then jejakJob = id; jejak("job sekarang " .. tostring(id) .. " duty=" .. tostring(duty)) end

      -- ganti job / duty OFF: kendaraan kerja TETAP di tempat. Disimpan (jaminan kembali) lewat titik pengembalian,
      -- atau otomatis saat mengambil kendaraan kerja yang baru.

      -- duty ON di ruang ganti (bukan saat job dipilih di Job Center) -> seragam dipasang + kendaraan dinas dimuat otomatis; duty OFF / ganti job -> seragam dilepas
      local job = JOB and JOB.job and JOB.job()      -- job dinas 1-5 tidak punya DATA di sini, tapi punya seragam
      local kerjaId = nil
      if duty and d then kerjaId = id elseif duty and SERAGAM[job] then kerjaId = job end
      local grade = (PAKAI_PANGKAT[kerjaId] and JOB.grade) and JOB.grade() or nil   -- naik / turun pangkat saat duty: texture ikut ganti
      if kerjaId ~= terakhirKerja or grade ~= terakhirGrade then
        if terakhirKerja and ROLEPLAY.lepasSeragam then ROLEPLAY.lepasSeragam() end
        terakhirKerja, terakhirGrade = kerjaId, grade
        if kerjaId then
          if ROLEPLAY.pasangSeragam and SERAGAM[kerjaId] then ROLEPLAY.pasangSeragam(seragamDipakai(kerjaId, grade)); lapor("seragam kerja dipakai") end
          if d then CreateThread(function() muatKendaraanDinas(d) end) end
        end
      end

      if d then
        if blipUntuk ~= id or (not blipLengkap() and GetGameTimer() >= blipCek) then
          blipCek = GetGameTimer() + CEK_BLIP_MS
          pasangBlipJob(d, id)
        end
      elseif blipUntuk then
        hapusBlipJob()
      end

      -- kendaraan kerja hilang (meledak / terhapus)
      if kend and not ada(kend.v) and not sibuk then
        lapor("kendaraan kerja hilang\njaminan tidak kembali")
        kend, ruteTunda = nil, nil
      end

      if ruteTunda and kend and not sibuk and N.GET_VEHICLE_PED_IS_IN(me(), false) == kend.v then
        waypoint(ruteTunda)
        ruteTunda = nil
      end

      if not sekarat() then
        local x, y, z = N.GET_ENTITY_COORDS(me(), true)
        local dekat, label

        local dd = bolehKerja()
        if dd then
          local dikendaraan = ya(N.IS_PED_IN_ANY_VEHICLE(me(), false))
          local terdekat = 1e9
          for _, zn in ipairs(dd.zona) do
            if zn.tipe ~= "titik" then
              local jr = jarak(x, y, z, zn.x, zn.y, zn.z)
              if jr < JARAK_GAMBAR then gambarMarker(zn.x, zn.y, zn.z, zn.r, WARNA[zn.tipe]) end
              -- zona boleh saling tumpang tindih (Reporter: titik ambil di dalam titik kembali): di dalam kendaraan zona "ambil"
              -- dilewati, berjalan kaki zona "kembali" dilewati, lalu yang paling dekat menang
              local lewati = (dikendaraan and zn.tipe == "ambil") or (not dikendaraan and zn.tipe == "kembali")
              if jr < zn.r and not lewati and jr < terdekat then
                terdekat = jr
                dekat = function() jalankanZona(dd, zn) end
                label = zn.label or HINT[zn.tipe]
                if zn.tipe == "ambil" and zn.kaution > 0 then label = label .. " (jaminan " .. rupiah(zn.kaution) .. ")" end
              end
            end
          end
        end

        for _, zn in ipairs(ZONA_UMUM) do
          local jr = jarak(x, y, z, zn.x, zn.y, zn.z)
          if jr < JARAK_GAMBAR then gambarMarker(zn.x, zn.y, zn.z, zn.r, { 204, 204, 0 }) end
          if jr < zn.r and not dekat then
            dekat = function()
              if zn.jobcenter then
                if JOB and JOB.bukaJobCenter then JOB.bukaJobCenter() end
              else pindah(zn.ke) end
            end
            label = zn.label
          end
        end

        if dekat and not sibuk then
          teks("[D-pad Kanan] " .. label, 0.5, 0.9, 0.42, 255)
          if AKSI and AKSI.tekan() then
            local f = dekat
            CreateThread(function() f() end)       -- aksi boleh menunggu (Wait) tanpa menahan gambar
          end
        end
      end
    else
      if blipUntuk then hapusBlipJob() end
      if kend then kend = nil end
      terakhirKerja = nil
    end
    Wait(0)
  end
end)

-- dipakai job.lua: pintu masuk gedung San Andreas Times (dulu lingkaran di Galileo, kini item di menu Job Center)
PEKERJAAN = PEKERJAAN or {}
function PEKERJAAN.ruteRuangGanti(id) if DATA[id] then waypoint(DATA[id].ruangGanti) end end
function PEKERJAAN.masukGedung() CreateThread(function() pindah(GEDUNG_MASUK) end) end   -- thread sendiri: pindah() boleh menunggu (Wait)
