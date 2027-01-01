-- mobil_dunia.lua: mobil pribadi TIDAK BOLEH hilang, untuk pemilik maupun pemain lain.
--
-- Masalah lama: mobil hanya ada selama dikendarai (pemain lain hanya melihat "bayangan" mobil yang sedang
-- disetir), dan sapuan CLEAR_AREA_OF_VEHICLES di roleplay.lua ikut menghapus mobil yang ditinggal.
--
-- Cara kerja sekarang:
--   * Tiap mobil pribadi punya satu catatan di relay.py (kunci = plat): model, posisi, warna, kondisi, pengemudi.
--   * Pemain yang turun / menaruh mobil melapor "parkir"; yang naik melapor "dikendarai". Mobil yang sedang
--     dikendarai pemain lain tidak digambar sebagai mobil parkir (dia sudah terlihat lewat paket posisinya).
--   * Relay mengirim snapshot mobil di sekitar tiap 2 detik; di sini bayangan mobil parkir dibuat / diperbarui /
--     dibuang mengikuti snapshot itu. Siapa pun bisa naik (mobil bisa dicuri), mobilnya tetap ada di dunia.
--   * Pengemudi putus / keluar server: relay memarkir mobilnya di tempat terakhir.
--   * Mobil yang entitasnya tiba-tiba lenyap (sapuan game, area baru, dll) dibuat ulang di tempat terakhirnya.
--   * Catatan di relay SENGAJA hanya di memori. Relay mati / restart = catatan kosong, dan mobil yang di database
--     karakter masih bertanda "di luar" (luar_N=1, tidak masuk garasi) otomatis jadi "hilang" -> ambil di Asuransi.
--
-- KENDARAAN DINAS (mobil job: polisi, medis, mekanik, kerja sipil): ikut sistem yang sama lewat DUNIA.daftarDinas().
--   * Plat angka khusus 900000000..999999999 (tidak bentrok dengan plat pribadi), dibuat otomatis dari ID pemain.
--   * Waktu pemain turun, kendaraan dinas tetap terlihat oleh semua pemain di dekatnya (sebelumnya hilang di layar pemain lain).
--   * Livery, sirine, lampu, mesin, dan pintu yang terbuka ikut disinkronkan, juga saat kendaraan parkir (perubahan langsung
--     dilaporkan, tidak menunggu laporan berkala). Sirine di kendaraan parkir menyala tanpa suara.
--   * Kendaraan dinas yang tidak dijaga siapa pun (pemain yang memegangnya keluar) dihapus relay setelah ~90 detik.
--   * Dikembalikan / duty off -> DUNIA.lepasEntitas() (sudah dipanggil job.lua dan pekerjaan.lua) -> hilang di semua layar.
--
-- Mobil lain yang dibuat script lain (spawn menu lain, mobil NPC) ikut tercatat begitu ada pemain yang mendorongnya.

local N = Native

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end
local function me() return N.PLAYER_PED_ID() end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function dist(ax, ay, az, bx, by, bz) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2) end
local function hash32(m) return (math.tointeger(m) or 0) & 0xFFFFFFFF end
local function catat(s) if type(log) == "function" then pcall(log, s) end end

local TICK_MS      = 150     -- seberapa sering memeriksa
local JEDA_PARKIR  = 3000    -- laporan "parkir" diulang tiap ini (UDP bisa hilang)
local JEDA_JALAN   = 1000    -- laporan "dikendarai" diulang tiap ini
local JARAK_BUAT   = 150.0   -- bayangan mobil dibuat kalau aku lebih dekat dari ini (collision peta sudah termuat)
local JARAK_BEKU   = 130.0   -- mobil kosong lebih jauh dari ini dibekukan supaya tidak jatuh menembus peta
local JARAK_LEPAS  = 100.0   -- ...dan dilepas lagi setelah aku sedekat ini
local JARAK_GESER  = 6.0     -- bayangan digeser ke posisi snapshot kalau selisihnya lebih dari ini
local MUDA_MS      = 8000    -- bayangan baru dibuat tidak dibuang oleh snapshot lama
local TOMB_MS      = 6000    -- setelah mobil sengaja dihapus (garasi / jual), snapshot lama tidak boleh menghidupkannya lagi
local COBA_MS      = 1500    -- jarak antar percobaan membuat ulang mobil yang lenyap
local MAKS_COBA    = 6

local dunia = {}             -- plat -> { e, auth, model, x, y, z, h, w1, w2, hp, lahir, lapor, beku, cobaAt, coba }
local target = {}            -- plat -> data snapshot yang bayangannya belum dibuat
local tomb = {}              -- plat -> waktu tombstone habis
local modelHilang = {}       -- model yang tidak ada di game ini (jangan dicoba terus)
local ownDunia = nil         -- { [plat] = true }: mobil milikku yang masih tercatat di relay; nil = belum dapat kabar
local sopirPlat = {}         -- ID pemain -> plat mobil yang sedang dia setir (baris state 2 dari relay)
local ownPos = {}            -- plat -> { x, y, z }: posisi mobil milikku menurut relay (baris "g|"), untuk GPS ponsel
local dinasKu = {}             -- plat -> { ganti = fungsi(entitasBaru) }: kendaraan dinas yang kudaftarkan (script job menunjuk ke entitasnya)
local dinasSeq = 0             -- nomor urut plat dinas yang kubuat sesi ini
local kusetir = nil          -- plat mobil yang sedang kusetir
local pendorong = {}         -- ID pemain lain yang sedang mendorong -> { plat, x, y, z, h, ay, oz, laju, at, ped }
local bufA, bufB = native.alloc(4), native.alloc(4)
local bufL1, bufL2 = native.alloc(4), native.alloc(4)
local idbuf = native.alloc(4)

DUNIA = {}

---------------------------------------------------------------- baca kondisi mobil
local function warna(v)
  local p, s = 0, 0
  pcall(function()
    N.GET_VEHICLE_COLOURS(v, bufA, bufB)
    local a, b = native.peek(bufA, "i32"), native.peek(bufB, "i32")
    if a and b and a >= 0 and b >= 0 and a < 1000 and b < 1000 then p, s = a, b end
  end)
  return p, s
end

local function hpMesin(v)
  local h = tonumber(N.GET_VEHICLE_ENGINE_HEALTH(v)) or 1000.0
  return math.max(0, math.min(1000, math.floor(h + 0.5)))
end

-- livery (nomor + 1, 0 = tanpa), bits (1 sirine, 2 lampu, 4 lampu jauh, 8 mesin hidup, 16 TERKUNCI), pintu (bitmask pintu 0..5 yang terbuka)
local function tampilan(v)
  local liv, bits, pintu = 0, 0, 0
  pcall(function()
    liv = math.max(0, math.min(98, math.floor((tonumber(N.GET_VEHICLE_LIVERY(v)) or -1) + 1)))
    native.poke(bufL1, "i32", 0); native.poke(bufL2, "i32", 0)
    N.GET_VEHICLE_LIGHTS_STATE(v, bufL1, bufL2)
    if ya(N.IS_VEHICLE_SIREN_ON(v)) then bits = bits | 1 end
    if native.peek(bufL1, "i32") ~= 0 then bits = bits | 2 end
    if native.peek(bufL2, "i32") ~= 0 then bits = bits | 4 end
    if ya(N.GET_IS_VEHICLE_ENGINE_RUNNING(v)) then bits = bits | 8 end
    local kunci = tonumber(N.GET_VEHICLE_DOOR_LOCK_STATUS(v)) or 0
    if kunci == 2 or kunci == 4 then bits = bits | 16 end      -- terkunci: ikut disiarkan supaya pemain lain tidak bisa naik / buka bagasi
    for i = 0, 5 do
      if (tonumber(N.GET_VEHICLE_DOOR_ANGLE_RATIO(v, i)) or 0.0) > 0.1 then pintu = pintu | (1 << i) end
    end
  end)
  return liv, bits, pintu
end

local function kunciTampil(liv, bits, pintu) return string.format("%d:%d:%d", liv or 0, bits or 0, pintu or 0) end

-- PENYOK BODI: bentuk penyok diambil di 8 titik badan mobil, tiap titik tingkat 0..3 (2 bit) -> satu angka 0..65535.
-- Di layar pemain lain penyoknya digambar ulang dengan SET_VEHICLE_DAMAGE (mirip, tidak persis sama). Setel angka di sini.
local TITIK_PENYOK = {                       -- posisi relatif mobil: x kanan, y depan, z atas
  { -0.8,  1.8, 0.1 }, { 0.0,  2.1, 0.1 }, { 0.8,  1.8, 0.1 },     -- depan kiri, depan, depan kanan
  { -1.0,  0.0, 0.2 }, { 1.0,  0.0, 0.2 },                         -- samping kiri, samping kanan
  { -0.8, -1.8, 0.2 }, { 0.0, -2.1, 0.2 }, { 0.8, -1.8, 0.2 },     -- belakang kiri, belakang, belakang kanan
}
local BATAS_PENYOK = { 0.02, 0.08, 0.18 }    -- dalam penyok (m) untuk tingkat 1, 2, 3
local DAYA_PENYOK  = { 150.0, 400.0, 900.0 } -- kekuatan gambar ulang untuk tingkat 1, 2, 3
local RADIUS_PENYOK = 100.0

local function ukurPenyok(e)
  local kode = 0
  for i, t in ipairs(TITIK_PENYOK) do
    local x, y, z = N.GET_VEHICLE_DEFORMATION_AT_POS(e, t[1], t[2], t[3])
    local dalam = math.sqrt((tonumber(x) or 0.0) ^ 2 + (tonumber(y) or 0.0) ^ 2 + (tonumber(z) or 0.0) ^ 2)
    local tk = 0
    for k, batas in ipairs(BATAS_PENYOK) do if dalam >= batas then tk = k end end
    kode = kode | (tk << ((i - 1) * 2))
  end
  return kode
end

local function gabungPenyok(a, b)            -- per titik ambil yang paling parah
  local hasil = 0
  for i = 0, #TITIK_PENYOK - 1 do hasil = hasil | (math.max((a >> (i * 2)) & 3, (b >> (i * 2)) & 3) << (i * 2)) end
  return hasil
end

-- hanya diukur ulang kalau ada kerusakan BARU, supaya penyok hasil gambar ulang tidak makin parah tiap dimuat
local function catatBodi(d, e)
  local b = tonumber(N.GET_VEHICLE_BODY_HEALTH(e))
  if not b then return end
  if b >= 999.5 then
    d.penyok = 0
  elseif not d.bodiUkur or b < d.bodiUkur - 0.5 then
    d.penyok = gabungPenyok(d.penyok or 0, ukurPenyok(e))
  end
  d.bodiUkur = b
  d.bodi = math.max(0, math.min(1000, math.floor(b + 0.5)))
end

-- pasang kerusakan ke mobil. lama = angka penyok yang sudah tergambar (titik yang tidak bertambah parah dilewati)
local function pasangKondisi(v, t, lama)
  local kode = t.penyok or 0
  for i, p in ipairs(TITIK_PENYOK) do
    local tk = (kode >> ((i - 1) * 2)) & 3
    if tk > (((lama or 0) >> ((i - 1) * 2)) & 3) then
      N.SET_VEHICLE_DAMAGE(v, p[1], p[2], p[3], DAYA_PENYOK[tk], RADIUS_PENYOK, true)
    end
  end
  -- nilai kesehatan dipasang SESUDAH penyok, karena SET_VEHICLE_DAMAGE ikut menguranginya
  N.SET_VEHICLE_ENGINE_HEALTH(v, (t.hp or 1000) + 0.0)
  N.SET_VEHICLE_BODY_HEALTH(v, (t.bodi or 1000) + 0.0)
end

local function simpanPose(d)
  local e = d.e
  local x, y, z = N.GET_ENTITY_COORDS(e, true)
  if x and x == x and y == y and z == z then d.x, d.y, d.z = x, y, z end
  d.h = tonumber(N.GET_ENTITY_HEADING(e)) or d.h or 0.0
  d.model = hash32(N.GET_ENTITY_MODEL(e))
  d.w1, d.w2 = warna(e)
  d.hp = hpMesin(e)
  catatBodi(d, e)
  d.liv, d.bits, d.pintu = tampilan(e)
  d.bbm = BENSIN and BENSIN.dapat and BENSIN.dapat(e) or d.bbm      -- isi bensin (bensin.lua), nil = belum diketahui
end

local function kosong(e)                       -- kursi sopir kosong
  local p = N.GET_PED_IN_VEHICLE_SEAT(e, -1)
  return p == nil or p == 0
end

local function kuTempati(e)                    -- aku sedang di dalamnya (sopir atau penumpang)
  return ya(N.IS_PED_IN_ANY_VEHICLE(me(), false)) and N.GET_VEHICLE_PED_IS_IN(me(), false) == e
end

---------------------------------------------------------------- lapor ke relay
local function kirim(plat, state, d)
  if not (ROLEPLAY and ROLEPLAY.kirimMobil) then return end
  if not (d.x and d.y and d.z and d.model) then return end
  ROLEPLAY.kirimMobil(string.format("%d %d %d %.1f %.1f %.1f %.1f %d %d %d %d %d %d %d %d %d %d",
    state, plat, d.model, d.x, d.y, d.z, d.h or 0.0, d.w1 or 0, d.w2 or 0, d.hp or 1000,
    d.dinas and 1 or 0, d.liv or 0, d.bits or 0, d.pintu or 0, d.bbm or 255,      -- bbm 255 = belum diketahui
    d.bodi or 1000, d.penyok or 0))
end

local function laporMobil(plat, state, d)
  if ada(d.e) then simpanPose(d) end
  kirim(plat, state, d)
  d.lapor = GetGameTimer()
  d.lapTampil = kunciTampil(d.liv, d.bits, d.pintu)       -- tampilan yang terakhir kulaporkan (untuk mendeteksi perubahan)
end

local function laporHapus(plat)               -- state 0: mobil keluar dari dunia (garasi / dijual / hancur)
  if ROLEPLAY and ROLEPLAY.kirimMobil then
    ROLEPLAY.kirimMobil(string.format("0 %d 0 0.0 0.0 0.0 0.0 0 0 0", plat))
  end
end

---------------------------------------------------------------- buat / hapus entitas
local function modelSiap(model)               -- true = siap, false = masih dimuat, nil = tidak ada di game ini
  if modelHilang[model] then return nil end
  if not ya(N.IS_MODEL_IN_CDIMAGE(model)) then modelHilang[model] = true; catat("mobil_dunia: model " .. model .. " tidak ada di game ini"); return nil end
  if ya(N.HAS_MODEL_LOADED(model)) then return true end
  N.REQUEST_MODEL(model)
  return false
end

local function hubungkanGarasi(plat, v)       -- supaya garasi.lua / vehicleshop.lua menunjuk ke entitas yang benar
  local t = VEHICLESHOP and VEHICLESHOP.diLuar and VEHICLESHOP.diLuar()
  if t and t[plat] ~= nil then t[plat] = v end
end

-- livery, sirine (lampu saja, tanpa suara), lampu, mesin, dan pintu bayangan mengikuti pemilik / pemegangnya
local function terapkanTampil(v, t)
  pcall(function()
    local bits, pintu = t.bits or 0, t.pintu or 0
    if (t.liv or 0) > 0 then N.SET_VEHICLE_LIVERY(v, t.liv - 1) end
    local sirine = (bits & 1) ~= 0
    N.SET_SIREN_WITH_NO_DRIVER(v, sirine)          -- tanpa ini lampu sirine tidak menyala di kendaraan kosong
    N.SET_VEHICLE_HAS_MUTED_SIRENS(v, true)        -- kendaraan parkir: lampu berkedip, tanpa suara sirine
    N.SET_VEHICLE_SIREN(v, sirine)
    -- kunci: bayangan di layar pemain lain ikut terkunci (tidak bisa dinaiki, bagasi tidak bisa dibuka) sampai pemiliknya membukanya
    local st = tonumber(N.GET_VEHICLE_DOOR_LOCK_STATUS(v)) or 0
    local terkunci = (bits & 16) ~= 0
    if terkunci and st ~= 2 and st ~= 4 then N.SET_VEHICLE_DOORS_LOCKED(v, 2)
    elseif not terkunci and (st == 2 or st == 4) then N.SET_VEHICLE_DOORS_LOCKED(v, 1) end
    local mesin = (bits & 8) ~= 0
    N.SET_VEHICLE_ENGINE_ON(v, mesin, true, not mesin)
    N.SET_VEHICLE_LIGHTS(v, (bits & 2) ~= 0 and 2 or 1)
    N.SET_VEHICLE_FULLBEAM(v, (bits & 4) ~= 0)
    for i = 0, 5 do
      local buka = ((pintu >> i) & 1) == 1
      local sudah = (tonumber(N.GET_VEHICLE_DOOR_ANGLE_RATIO(v, i)) or 0.0) > 0.1
      if buka and not sudah then N.SET_VEHICLE_DOOR_OPEN(v, i, false, false)
      elseif sudah and not buka then N.SET_VEHICLE_DOOR_SHUT(v, i, false) end
    end
  end)
end

local function platDari(v)
  for plat, d in pairs(dunia) do if d.e == v then return plat end end
end

---------------------------------------------------------------- anti mobil dobel
-- Setiap entitas yang pernah mewakili sebuah plat ditandai. Satu plat = satu mobil di layarku, sejauh apa pun posisinya.
local jejak = {}             -- entitas -> { plat, model }

local function tandai(e, plat)
  if ada(e) and plat then jejak[e] = { plat = plat, model = hash32(N.GET_ENTITY_MODEL(e)) } end
end

local function platJejak(e)
  local j = jejak[e]
  if not j then return nil end
  if ada(e) and hash32(N.GET_ENTITY_MODEL(e)) == j.model then return j.plat end
  jejak[e] = nil                                   -- entitas sudah hilang / nomornya dipakai benda lain
end

local function dipakaiTeman(e)                      -- mobil tiruan yang sedang disetir pemain lain
  for _, m in ipairs((ROLEPLAY.mobilTeman and ROLEPLAY.mobilTeman()) or {}) do
    if m[2] == e then return true end
  end
  return false
end

local function buang(e)
  if ROLEPLAY.lupakanParkir then ROLEPLAY.lupakanParkir(e) end
  jejak[e] = nil
  hapusEntitasLokal(e)
end

-- entitas yang sudah ada untuk mobil ini: (entitas, false), atau (nil, true) kalau harus menunggu
local function sudahAda(plat, t)
  local hasil
  for e in pairs(jejak) do
    if platJejak(e) == plat then
      if dipakaiTeman(e) then return nil, true end   -- kabar "sudah turun" belum sampai: jangan buat yang kedua
      if kosong(e) then hasil = e end
    end
  end
  if hasil then return hasil, false end
  -- mobil yang belum pernah berplat (mis. spawn menu) lalu didaftarkan orang lain: pakai mobil / salinanku yang di dekat situ
  local calon = { ROLEPLAY.mobilKu and ROLEPLAY.mobilKu.e }
  for _, k in ipairs(ROLEPLAY.parkir or {}) do calon[#calon + 1] = k.veh end
  for _, e in pairs(calon) do
    if ada(e) and not platDari(e) and not platJejak(e) and kosong(e) and hash32(N.GET_ENTITY_MODEL(e)) == hash32(t.model) then
      local x, y, z = N.GET_ENTITY_COORDS(e, true)
      if dist(x, y, z, t.x, t.y, t.z) < 12.0 then return e, false end
    end
  end
  return nil, false
end

-- aku penumpang di salinan LAMA padahal mobil aslinya sudah disetir teman: pindahkan aku ke mobil yang disetir itu
-- (hanya kalau masih dekat, <= 30 m), supaya salinan lama bisa dibuang
local function pindahkanAku(lama, baru)
  if not (kuTempati(lama) and ada(baru) and kosong(lama)) then return end
  local ax, ay, az = N.GET_ENTITY_COORDS(lama, true)
  local bx, by, bz = N.GET_ENTITY_COORDS(baru, true)
  if dist(ax, ay, az, bx, by, bz) > 30.0 then return end
  local maks = N.GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS(baru) or 0
  local kursi
  for k = 0, maks - 1 do
    local p = N.GET_PED_IN_VEHICLE_SEAT(baru, k)
    if p == nil or p == 0 or p == me() then
      if N.GET_PED_IN_VEHICLE_SEAT(lama, k) == me() then kursi = k; break end   -- kursi yang sama kalau kosong
      kursi = kursi or k
    end
  end
  if kursi then N.SET_PED_INTO_VEHICLE(me(), baru, kursi) end
end

-- sapuan: tandai mobil tercatat, lalu buang salinan kosong kalau plat yang sama sudah punya mobil lain
local function sapuDobel()
  local utama = {}
  for plat, d in pairs(dunia) do
    if ada(d.e) then tandai(d.e, plat); utama[plat] = d.e end
  end
  for e in pairs(jejak) do
    local plat = platJejak(e)
    if plat and dipakaiTeman(e) then
      local d = dunia[plat]
      if d and d.e ~= e and ada(d.e) and kosong(d.e) then
        pindahkanAku(d.e, e)
        if not kuTempati(d.e) then
          buang(d.e); dunia[plat] = nil             -- yang asli sedang disetir teman: bayangan parkirku dibuang
        end
      end
      utama[plat] = e
    end
  end
  for e in pairs(jejak) do
    local plat = platJejak(e)
    if plat and utama[plat] and utama[plat] ~= e and kosong(e) and not dipakaiTeman(e) then
      if dipakaiTeman(utama[plat]) then pindahkanAku(e, utama[plat]) end
      if not kuTempati(e) then buang(e) end
    end
  end
end

-- plat dinas memuat ID pembuatnya (lihat DUNIA.daftarDinas), jadi bisa dikenali lagi setelah masuk ulang
local function platDinasKu(plat)
  local idn = tonumber(((ROLEPLAY.id and ROLEPLAY.id()) or ""):sub(1, 5), 16)
  return idn ~= nil and plat >= 900000000 and (plat - 900000000) // 1000 == idn % 100000
end

-- nil = belum bisa (model masih dimuat) / gagal; selain itu entitas mobilnya
local function buatEntitas(plat, t)
  local v, tunggu
  v, tunggu = sudahAda(plat, t)                                  -- pakai yang sudah ada, di mana pun posisinya
  if tunggu then return nil end
  if v then
    if ROLEPLAY.lupakanParkir then ROLEPLAY.lupakanParkir(v) end
    N.FREEZE_ENTITY_POSITION(v, false)
    local x, y, z = N.GET_ENTITY_COORDS(v, true)
    if dist(x, y, z, t.x, t.y, t.z) > JARAK_GESER then
      N.SET_ENTITY_COORDS_NO_OFFSET(v, t.x, t.y, t.z, false, false, false)
      N.SET_ENTITY_HEADING(v, t.h)
    end
  elseif ROLEPLAY.serahParkir then
    v, tunggu = ROLEPLAY.serahParkir(t.model, t.x, t.y, t.z)
    if tunggu then return nil end
  end
  if not v and t.dinas then                     -- mobil asli yang belum tercatat di layarku (spawn menu lain): pakai itu
    local c = N.GET_CLOSEST_VEHICLE(t.x, t.y, t.z, 6.0, t.model, 127)
    if ada(c) and kosong(c) and not platDari(c) then v = c end
  end
  if not v then
    if not modelSiap(t.model) then return nil end
    v = N.CREATE_VEHICLE(t.model, t.x, t.y, t.z, t.h, false, false, false)
    N.SET_MODEL_AS_NO_LONGER_NEEDED(t.model)
  end
  if not ada(v) then return nil end
  N.SET_ENTITY_AS_MISSION_ENTITY(v, true, true)
  N.SET_VEHICLE_ON_GROUND_PROPERLY(v, 5.0)
  if RESOURCE and RESOURCE.samakan then RESOURCE.samakan(v, t.model) end   -- tuning resource.cfg, sebelum warna / tampilan sinkron
  local teks = VEHICLESHOP.angkaKePlat(plat)
  N.SET_VEHICLE_NUMBER_PLATE_TEXT(v, teks)
  VEHICLESHOP.catatPlat(v, teks)
  N.SET_VEHICLE_COLOURS(v, t.w1 or 0, t.w2 or 0)
  if (t.hp or 1000) < 1000 or (t.bodi or 1000) < 1000 or (t.penyok or 0) > 0 then pasangKondisi(v, t) end
  if t.bbm and BENSIN and BENSIN.set then BENSIN.set(v, t.bbm) end        -- isi bensin sama dengan yang dilaporkan relay
  terapkanTampil(v, t)
  tandai(v, plat)
  return v
end

local function hapusEntitasLokal(e)
  if not ada(e) then return end
  N.SET_ENTITY_AS_MISSION_ENTITY(e, true, true)
  native.poke(idbuf, "i32", e)
  N.DELETE_VEHICLE(idbuf)
end

---------------------------------------------------------------- API untuk script lain
-- Mobil pribadi baru saja dibuat (dealer / garasi / asuransi) dan aku duduk di dalamnya.
-- semua kendaraan bersama di layarku { {entitas, plat}, ... } (modif.lua)
function DUNIA.semua()
  local t = {}
  for plat, d in pairs(dunia) do if d.e then t[#t + 1] = { d.e, plat } end end
  return t
end

-- plat mobil yang sedang disetir pemain lain (nil = belum ada kabar / mobilnya tidak tercatat)
function DUNIA.platSopir(id) return sopirPlat[id] end
function DUNIA.platEntitas(e) return platDari(e) or platJejak(e) end

-- serahkan mobil parkir dengan plat INI kepada pemain yang menyetirnya
function DUNIA.ambilPlat(plat, model, x, y, z)
  local d = dunia[plat]
  if not (d and ada(d.e) and hash32(N.GET_ENTITY_MODEL(d.e)) == hash32(model)) then return nil end
  local e = d.e
  local vx, vy, vz = N.GET_ENTITY_COORDS(e, true)
  local p = N.GET_PED_IN_VEHICLE_SEAT(e, -1)
  if (p == nil or p == 0) and dist(vx, vy, vz, x, y, z) < 60.0 and DUNIA.serahkan(e) then return e end
end

function DUNIA.daftar(v, plat)
  if not (ada(v) and plat) then return end
  local d = { e = v, auth = true, lahir = GetGameTimer(), lapor = 0 }
  simpanPose(d)
  dunia[plat] = d
  target[plat] = nil
  tomb[plat] = nil
  if ownDunia then ownDunia[plat] = true end
  laporMobil(plat, 2, d)
end

-- Aku memakai SALINAN mobil pemain lain yang belum punya plat di layarku (mis. mekanik naik ke mobil pelanggan untuk dimodif):
-- cocokkan dengan mobil yang sudah tercatat (model sama, paling dekat), supaya tidak didaftarkan sebagai mobil kedua.
function DUNIA.kenali(v)
  if not (ada(v) and aktif()) then return nil end
  local ada_plat = platDari(v)
  if ada_plat then return ada_plat end
  local tanda = platJejak(v)
  local salinan = tanda ~= nil
  for _, k in ipairs(ROLEPLAY.parkir or {}) do salinan = salinan or k.veh == v end
  if not salinan then return nil end              -- kendaraan biasa / spawn: bukan salinan, biarkan
  local model = hash32(N.GET_ENTITY_MODEL(v))
  local x, y, z = N.GET_ENTITY_COORDS(v, true)
  local plat, terdekat = nil, 15.0
  local function coba(p, m, px, py, pz)
    if hash32(m) ~= model or not (px and py and pz) then return end
    local j = dist(x, y, z, px, py, pz)
    if j < terdekat then plat, terdekat = p, j end
  end
  if tanda then plat = tanda end
  for p, d in pairs(tanda and {} or dunia) do
    if not ada(d.e) then coba(p, d.model, d.x, d.y, d.z)
    elseif kosong(d.e) and not kuTempati(d.e) then coba(p, d.model, N.GET_ENTITY_COORDS(d.e, true)) end
  end
  for p, t in pairs(tanda and {} or target) do
    if not dunia[p] then coba(p, t.model, t.x, t.y, t.z) end
  end
  if not plat then return nil end
  local d = dunia[plat]
  if not d then
    local t = target[plat] or { dinas = plat >= 900000000 }
    d = { dinas = t.dinas, bbm = t.bbm }; dunia[plat] = d
  end
  if d.e and d.e ~= v then hapusEntitasLokal(d.e) end
  d.e, d.auth, d.lahir, d.lapor, d.beku = v, true, GetGameTimer(), 0, false
  simpanPose(d)
  target[plat] = nil
  ROLEPLAY.lupakanParkir(v)
  pcall(function()
    local teks = VEHICLESHOP.angkaKePlat(plat)
    N.SET_VEHICLE_NUMBER_PLATE_TEXT(v, teks)
    VEHICLESHOP.catatPlat(v, teks)
  end)
  hubungkanGarasi(plat, v)
  local k = dinasKu[plat]
  if k and k.ganti then pcall(k.ganti, v) end
  return plat
end

-- Perbaikan (mekanik / admin) harus terlihat di semua layar: kirim plat, model, dan posisi ke semua pemain.
function DUNIA.siarPerbaikan(v)
  if not (ada(v) and aktif() and ROLEPLAY.kirimJob) then return end
  local plat = DUNIA.kenali(v) or 0
  local x, y, z = N.GET_ENTITY_COORDS(v, true)
  local msg = string.format("fixkend %d %d %.1f %.1f %.1f", plat, hash32(N.GET_ENTITY_MODEL(v)), x, y, z)
  for _ = 1, 2 do ROLEPLAY.kirimJob(msg, "*") end             -- dua kali: UDP bisa hilang
end

-- diterima job.lua: perbaiki salinan / mobil yang sama di layarku
function DUNIA.terimaPerbaikan(t)
  local plat, model = math.tointeger(tonumber(t[2])), math.tointeger(tonumber(t[3]))
  local x, y, z = tonumber(t[4]), tonumber(t[5]), tonumber(t[6])
  if not (aktif() and plat and model and x and y and z) then return end
  local calon = {}                                             -- entitas tanpa plat (salinan / mobilku yang belum tercatat)
  local function tambah(v) if v and ada(v) and not platDari(v) then calon[v] = true end end
  for _, m in ipairs((ROLEPLAY.mobilTeman and ROLEPLAY.mobilTeman()) or {}) do tambah(m[2]) end
  for _, k in ipairs(ROLEPLAY.parkir or {}) do tambah(k.veh) end
  tambah(ROLEPLAY.mobilKu and ROLEPLAY.mobilKu.e)
  if ya(N.IS_PED_IN_ANY_VEHICLE(me(), false)) then tambah(N.GET_VEHICLE_PED_IS_IN(me(), false)) end

  local target_v = dunia[plat] and ada(dunia[plat].e) and dunia[plat].e
  if not target_v then                                         -- plat tidak dikenal: satu kendaraan model sama yang terdekat
    local terdekat = 8.0
    for v in pairs(calon) do
      if hash32(N.GET_ENTITY_MODEL(v)) == model then
        local vx, vy, vz = N.GET_ENTITY_COORDS(v, true)
        local j = dist(x, y, z, vx, vy, vz)
        if j < terdekat then target_v, terdekat = v, j end
      end
    end
  end
  if not target_v then return end
  N.SET_VEHICLE_FIXED(target_v)
  N.SET_VEHICLE_DEFORMATION_FIXED(target_v)
  N.SET_VEHICLE_ENGINE_HEALTH(target_v, 1000.0)
  N.SET_VEHICLE_BODY_HEALTH(target_v, 1000.0)
  N.SET_VEHICLE_PETROL_TANK_HEALTH(target_v, 1000.0)
  N.SET_VEHICLE_UNDRIVEABLE(target_v, false)
  N.SET_VEHICLE_DIRT_LEVEL(target_v, 0.0)
  local d = dunia[plat]
  if d then d.hp, d.bodi, d.penyok, d.bodiUkur = 1000, 1000, 0, 1000 end
  if target[plat] then target[plat].hp, target[plat].bodi, target[plat].penyok = 1000, 1000, 0 end
end

---------------------------------------------------------------- derek (flatbed)
local derekKu = nil          -- muatanku: { v, fb, plat, platFb, at }
local derekLain = {}         -- plat -> { at, dari, platFb, e }: mobil yang sedang diderek pemain lain

-- kendaraan kosong terdekat dari titik ini: pribadi, spawn admin, dinas, salinan, maupun yang belum tercatat
function DUNIA.cariDerek(x, y, z, fb)
  local hasil, terdekat = nil, 7.0
  local function coba(v)
    if not (v and ada(v)) or v == fb or not kosong(v) then return end
    local vx, vy, vz = N.GET_ENTITY_COORDS(v, true)
    local j = dist(x, y, z, vx, vy, vz)
    if j < terdekat then hasil, terdekat = v, j end
  end
  for _, d in pairs(dunia) do coba(d.e) end
  for _, k in ipairs(ROLEPLAY.parkir or {}) do coba(k.veh) end
  for v in pairs(KENDARAAN_PLUGIN or {}) do coba(v) end
  coba(N.GET_CLOSEST_VEHICLE(x, y, z, 7.0, 0, 127))
  coba(N.GET_CLOSEST_VEHICLE(x, y, z, 7.0, 0, 70))
  return hasil
end

local function platUntuk(v) return DUNIA.kenali(v) or DUNIA.daftarDinas(v) end

local function kirimDerek(on, k)
  if not (ROLEPLAY and ROLEPLAY.kirimJob) then return end
  local x, y, z = k.x, k.y, k.z
  if ada(k.v) then x, y, z = N.GET_ENTITY_COORDS(k.v, true) end
  if not x then return end
  ROLEPLAY.kirimJob(string.format("derek %d %d %d %d %.1f %.1f %.1f", on, k.plat, k.model, k.platFb, x, y, z), "*")
end

function DUNIA.derekMulai(v, fb)
  if not (ada(v) and ada(fb) and aktif()) then return end
  local plat, platFb = platUntuk(v), platUntuk(fb)
  if not plat then return end
  local d = dunia[plat]
  if d then d.auth, d.derek, d.beku = true, true, false end    -- selama diderek, posisinya aku yang melaporkan
  derekKu = { v = v, fb = fb, plat = plat, platFb = platFb or 0, model = hash32(N.GET_ENTITY_MODEL(v)), at = 0 }
end

function DUNIA.derekSelesai()
  local k = derekKu
  derekKu = nil
  if not k then return end
  local d = dunia[k.plat]
  if d then
    d.derek = nil
    if ada(d.e) then laporMobil(k.plat, 1, d) end             -- parkir di tempat diturunkan
  end
  kirimDerek(0, k); kirimDerek(0, k)                           -- dua kali: UDP bisa hilang
end

local function lepasDerekLain(plat, x, y, z)
  local r = derekLain[plat]
  derekLain[plat] = nil
  local d = dunia[plat]
  if d then d.derek = nil end
  local e = r and r.e
  if not (e and ada(e)) then return end
  N.DETACH_ENTITY(e, true, true)
  if x then
    N.SET_ENTITY_COORDS_NO_OFFSET(e, x, y, z, false, false, false)
    if d then d.x, d.y, d.z = x, y, z end
  end
  N.SET_VEHICLE_ON_GROUND_PROPERLY(e, 5.0)
end

-- diterima job.lua: "derek <1|0> <plat> <model> <platFlatbed> <x> <y> <z>"
function DUNIA.terimaDerek(t, dari)
  local on, plat, platFb = tonumber(t[2]), math.tointeger(tonumber(t[3])), math.tointeger(tonumber(t[5]))
  local x, y, z = tonumber(t[6]), tonumber(t[7]), tonumber(t[8])
  if not (aktif() and dari and on and plat and platFb and x and y and z) then return end
  if on == 0 then
    if derekLain[plat] then lepasDerekLain(plat, x, y, z) end
    return
  end
  local r = derekLain[plat] or {}
  r.at, r.dari, r.platFb = GetGameTimer(), dari, platFb
  derekLain[plat] = r
end

-- tempelkan salinan muatan ke salinan flatbed di layarku (diulang: salinan bisa baru muncul / dibuat ulang)
local function pasangDerek(now)
  for plat, r in pairs(derekLain) do
    if now - r.at > 6000 then
      lepasDerekLain(plat)                                     -- mekanik putus / tidak ada kabar
    else
      local d = dunia[plat]
      if d and ada(d.e) then
        d.auth, d.derek, r.e = false, true, d.e
        local fb
        for _, m in ipairs((ROLEPLAY.mobilTeman and ROLEPLAY.mobilTeman()) or {}) do
          if m[1] == r.dari then fb = m[2] end
        end
        if not (fb and ada(fb)) then fb = dunia[r.platFb] and dunia[r.platFb].e end
        if fb and ada(fb) and fb ~= d.e and not ya(N.IS_ENTITY_ATTACHED_TO_ENTITY(d.e, fb)) then
          N.FREEZE_ENTITY_POSITION(d.e, false)
          d.beku = false
          N.ATTACH_ENTITY_TO_ENTITY(d.e, fb, 20, -0.5, -5.0, 1.0, 0.0, 0.0, 0.0, false, false, false, false, 20, true)
        end
      end
    end
  end
end

CreateThread(function()
  while true do
    if aktif() then
      local now = GetGameTimer()
      local k = derekKu
      if k then
        if not (ada(k.v) and ada(k.fb) and ya(N.IS_ENTITY_ATTACHED_TO_ENTITY(k.v, k.fb))) then
          DUNIA.derekSelesai()                                 -- diturunkan / hilang lewat jalur lain
        elseif now - k.at >= 1000 then
          k.at = now
          k.x, k.y, k.z = N.GET_ENTITY_COORDS(k.v, true)
          local d = dunia[k.plat]
          if d and ada(d.e) then d.auth, d.derek = true, true; laporMobil(k.plat, 1, d) end
          kirimDerek(1, k)
        end
      end
      pasangDerek(now)
    else
      derekKu, derekLain = nil, {}
    end
    Wait(250)
  end
end)

-- Pemilik mengunci / membuka kendaraan (lucky_menu.lua): laporkan SEKARANG. Kalau entitasnya bayangan dari snapshot (bukan yang
-- kulaporkan), pemilik yang menguncinya otomatis jadi pemegang laporannya, supaya status kunci sampai ke semua pemain.
function DUNIA.dinasMilikku(v)              -- kendaraan dinas yang kuambil sendiri (juga setelah masuk ulang)
  local plat = v and platDari(v)
  local d = plat and dunia[plat]
  if not (d and d.dinas) then return false end
  local k = dinasKu[plat]
  return (k ~= nil and (k.ganti ~= nil or k.klaim == true)) or platDinasKu(plat)
end

function DUNIA.kunciUbah(v)
  local plat = v and platDari(v)
  local d = plat and dunia[plat]
  if not (d and ada(d.e)) then return end
  if not d.auth and not (ownDunia and ownDunia[plat]) and not DUNIA.dinasMilikku(v) then return end   -- mobil pribadi / dinasku
  d.auth = true
  laporMobil(plat, kosong(d.e) and 1 or 2, d)
end

-- Mobil sengaja dikeluarkan dari dunia (masuk garasi, dijual, disita). Pemanggil yang menghapus entitasnya.
function DUNIA.lepas(plat)
  if not plat then return end
  local utama = dunia[plat] and dunia[plat].e          -- yang ini dihapus oleh pemanggil
  for e in pairs(jejak) do
    if platJejak(e) == plat then
      if e ~= utama and kosong(e) and not kuTempati(e) and not dipakaiTeman(e) then buang(e) end
      jejak[e] = nil
    end
  end
  dunia[plat], target[plat] = nil, nil
  dinasKu[plat] = nil
  tomb[plat] = GetGameTimer() + TOMB_MS
  if ownDunia then ownDunia[plat] = nil end
  if kusetir == plat then kusetir = nil end
  laporHapus(plat); laporHapus(plat)         -- dua kali: UDP bisa hilang
end

-- Sama, tapi dicari lewat entitasnya. Mengembalikan plat kalau mobil itu memang tercatat.
-- Kendaraan yang sedang kudorong (lucky_menu.lua): kulaporkan posisinya. Mengembalikan platnya.
-- Berlaku untuk SEMUA kendaraan: yang belum tercatat (spawn admin / menu lain) didaftarkan dulu sebagai kendaraan sementara.
function DUNIA.dorong(v)
  local plat = platDari(v)
  if not plat then
    if ROLEPLAY.lupakanParkir then ROLEPLAY.lupakanParkir(v) end
    plat = DUNIA.daftarDinas(v)
    if not plat then return nil end
  end
  local d = dunia[plat]
  d.auth, d.dorongT, target[plat] = true, nil, nil
  DUNIA.kudorong = plat
  if GetGameTimer() - d.lapor >= 500 then laporMobil(plat, 1, d) end
  return plat
end

-- aku berhenti mendorong: posisi akhir langsung dilaporkan ke relay
function DUNIA.dorongSelesai(plat)
  DUNIA.kudorong = nil
  local d = plat and dunia[plat]
  if d and ada(d.e) and kosong(d.e) then laporMobil(plat, 1, d) end
end

local DICT_DORONG, ANIM_DORONG = "missfinale_c2ig_11", "pushcar_offcliff_m"

local function lepasPendorong(g)
  if ada(g.ped) then
    N.DETACH_ENTITY(g.ped, true, true)
    N.CLEAR_PED_TASKS(g.ped)
  end
  g.ped = nil
end

-- kabar dari pemain lain yang mendorong (job.lua). maju = false: dia sudah berhenti.
function DUNIA.didorong(dari, plat, x, y, z, h, ay, oz, maju)
  if not dari then return end
  local now = GetGameTimer()
  local g = pendorong[dari]
  if g and g.plat ~= plat then lepasPendorong(g); g = nil end
  local d = dunia[plat]
  if not maju then
    if g then lepasPendorong(g) end
    pendorong[dari] = nil
    if d and ada(d.e) and kosong(d.e) and plat ~= DUNIA.kudorong then
      N.SET_ENTITY_COORDS_NO_OFFSET(d.e, x, y, z, false, false, false)
      N.SET_ENTITY_HEADING(d.e, h)
      if math.abs(tonumber(N.GET_ENTITY_ROLL(d.e)) or 0.0) > 60.0 then N.SET_ENTITY_ROTATION(d.e, 0.0, 0.0, h, 2, true) end
      N.SET_VEHICLE_FORWARD_SPEED(d.e, 0.0)
      N.SET_VEHICLE_ON_GROUND_PROPERLY(d.e, 5.0)
      d.x, d.y, d.z, d.h, d.dorongT = x, y, z, h, nil
      target[plat] = nil
    end
    return
  end
  local laju = 0.0                              -- kecepatan asli dihitung dari dua kabar berurutan (0 kalau tertahan tembok)
  if g and now > g.at then laju = math.min(1.8, dist(g.x, g.y, g.z, x, y, z) * 1000.0 / (now - g.at)) end
  pendorong[dari] = { plat = plat, x = x, y = y, z = z, h = h, ay = ay, oz = oz, laju = laju, at = now, ped = g and g.ped }
end

-- tiap frame: mobil meluncur halus mengikuti pendorongnya, dan ped pendorong menempel dengan animasi dorong
local function jalankanDorong(now)
  local semua = ROLEPLAY.semua and ROLEPLAY.semua() or {}
  for id, g in pairs(pendorong) do
    local d = dunia[g.plat]
    if now - g.at > 1200 then                    -- kabar berhenti (putus / paket hilang)
      lepasPendorong(g)
      pendorong[id] = nil
    elseif d and ada(d.e) and kosong(d.e) then
      local v = d.e
      if g.plat ~= DUNIA.kudorong then
        d.dorongT, target[g.plat] = now + 1500, nil      -- jangan ditimpa snapshot / laporanku sendiri
        if d.beku then N.FREEZE_ENTITY_POSITION(v, false); d.beku = false end
        local arah = g.ay < 0 and 1.0 or -1.0
        local r = math.rad(g.h)
        local ux, uy = -math.sin(r) * arah, math.cos(r) * arah
        local maju = g.laju * math.min(0.4, (now - g.at) / 1000.0)
        local tx, ty = g.x + ux * maju, g.y + uy * maju
        local ex, ey, ez = N.GET_ENTITY_COORDS(v, true)
        if dist(ex, ey, ez, tx, ty, g.z) > 5.0 then
          N.SET_ENTITY_COORDS_NO_OFFSET(v, tx, ty, g.z, false, false, false)
          N.SET_ENTITY_HEADING(v, g.h)
        else
          local _, _, vz = N.GET_ENTITY_VELOCITY(v)
          local sekarang = N.GET_ENTITY_HEADING(v)
          local beda = (g.h - sekarang + 180.0) % 360.0 - 180.0
          if math.abs(beda) > 1.0 then N.SET_ENTITY_HEADING(v, (sekarang + beda * 0.15) % 360.0) end
          N.SET_VEHICLE_HANDBRAKE(v, false)
          N.SET_VEHICLE_FORWARD_SPEED(v, arah * g.laju)          -- roda ikut berputar
          N.SET_ENTITY_VELOCITY(v, ux * g.laju + (tx - ex) * 3.0, uy * g.laju + (ty - ey) * 3.0, vz or 0.0)
        end
      end
      local P = semua[id]
      local ped = P and P.ped
      if ada(ped) and not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then
        if g.ped ~= ped or not ya(N.IS_ENTITY_ATTACHED(ped)) then
          g.ped = ped
          N.CLEAR_PED_TASKS(ped)
          N.ATTACH_ENTITY_TO_ENTITY(ped, v, 0, 0.0, g.ay, g.oz, 0.0, 0.0, g.ay < 0 and 0.0 or 180.0,
            false, false, false, true, 2, true)
        end
        N.REQUEST_ANIM_DICT(DICT_DORONG)
        if ya(N.HAS_ANIM_DICT_LOADED(DICT_DORONG)) and not ya(N.IS_ENTITY_PLAYING_ANIM(ped, DICT_DORONG, ANIM_DORONG, 3)) then
          N.TASK_PLAY_ANIM(ped, DICT_DORONG, ANIM_DORONG, 4.0, -8.0, -1, 35, 0.0, false, false, false)
        end
      end
    else
      lepasPendorong(g)                           -- mobil belum ada di layarku / sudah ada sopirnya
    end
  end
end

-- roleplay.lua: true = ped pemain ini sedang menempel mendorong, jangan digerakkan dengan task jalan
function DUNIA.tahanDorong(P)
  local g = P and pendorong[P.id]
  return g ~= nil and g.ped == P.ped
end

function DUNIA.lepasEntitas(v)
  local plat = v and platDari(v)
  if plat then DUNIA.lepas(plat) end
  return plat
end

-- true kalau mobil ini mobil pribadi yang tercatat di dunia (dipakai job.lua: tidak boleh disita / diderek sembarangan)
-- Kendaraan dinas TIDAK dihitung "pribadi": polisi / mekanik tetap boleh menyita / menderek kendaraan dinas seperti sebelumnya.
function DUNIA.tercatat(v)
  local plat = v ~= nil and platDari(v) or nil
  return plat ~= nil and not (dunia[plat] and dunia[plat].dinas)
end

-- Kendaraan dinas (job) baru saja dibuat oleh script job: daftarkan supaya TERLIHAT pemain lain, juga setelah pemain turun.
-- opsi.ganti(entitasBaru) (opsional) dipanggil kalau entitas kendaraan ini diganti (mis. dicuri lalu diparkir pemain lain dan
-- bayangannya dibuat di layarku), supaya script job tetap menunjuk ke kendaraan yang benar. Mengembalikan plat angkanya.
-- Menghapus kendaraan: panggil DUNIA.lepasEntitas(v) (job.lua dan pekerjaan.lua sudah melakukannya).
function DUNIA.daftarDinas(v, opsi)
  if not (ada(v) and aktif()) then return nil end
  local idn = tonumber(((ROLEPLAY.id and ROLEPLAY.id()) or ""):sub(1, 5), 16) or 0
  local plat
  if dinasSeq == 0 then dinasSeq = math.floor(GetGameTimer()) % 1000 end   -- jangan menimpa plat yang kutinggal sebelum masuk lagi
  repeat
    dinasSeq = dinasSeq + 1
    plat = 900000000 + (idn % 100000) * 1000 + (dinasSeq % 1000)      -- 900000000..999999999
  until not (dunia[plat] or target[plat])
  local d = { e = v, auth = true, dinas = true, lahir = GetGameTimer(), lapor = 0 }
  simpanPose(d)
  dunia[plat] = d
  target[plat], tomb[plat] = nil, nil
  dinasKu[plat] = { ganti = opsi and opsi.ganti }
  pcall(function() N.SET_VEHICLE_NUMBER_PLATE_TEXT(v, VEHICLESHOP.angkaKePlat(plat)) end)   -- plat sama di layar semua pemain
  laporMobil(plat, kosong(v) and 1 or 2, d)
  return plat
end

-- Mobil dengan plat ini masih ada di dunia? (di mana pun, termasuk dicuri / diparkir jauh). Dipakai garasi.lua
-- untuk membedakan "di luar" dan "hilang" (-> Asuransi).
-- kendaraan baru dibeli / dijual antar pemain: perbarui daftar milik di dunia tanpa menunggu snapshot relay
function DUNIA.milikUbah(plat, punyaku)
  if ownDunia then ownDunia[plat] = punyaku or nil end
end

function DUNIA.adaDiDunia(plat)
  local d = dunia[plat]
  if d and ada(d.e) then return true end
  if ownDunia == nil then return true end    -- belum dapat kabar dari relay: jangan buru-buru dianggap hilang
  return ownDunia[plat] == true
end

-- Ada mobil tercatat dalam jarak r dari titik ini? (sapuan CLEAR_AREA_OF_VEHICLES di roleplay.lua dilewati kalau ya)
function DUNIA.adaDekat(x, y, z, r)
  for _, d in pairs(dunia) do
    if ada(d.e) then
      local ex, ey, ez = N.GET_ENTITY_COORDS(d.e, true)
      if ex and dist(x, y, z, ex, ey, ez) < r then return true end
    end
  end
  return false
end

-- posisi mobil milikku untuk GPS ponsel: dari relay (berlaku sejauh apa pun), cadangan dari entitas di layarku. nil = tidak diketahui
function DUNIA.posisi(plat)
  local p = ownPos[plat]
  if p then return p.x, p.y, p.z end
  local d = dunia[plat]
  if d and ada(d.e) then
    local x, y, z = N.GET_ENTITY_COORDS(d.e, true)
    return x, y, z
  end
end

---------------------------------------------------------------- snapshot dari relay (dipanggil roleplay.lua)
-- isi: baris pertama "#plat,plat,..." (mobil milikku yang masih ada), lalu "state|plat|model|x|y|z|h|w1|w2|hp|pengemudi|dinas|livery|bits|pintu|bbm"
-- dipakai gerak.lua (animasi naik pemain lain): mobil tercatat terdekat dengan model itu
function DUNIA.cari(x, y, z, model)
  local terbaik, hasil = 8.0, nil
  for _, d in pairs(dunia) do
    if ada(d.e) and hash32(d.model) == hash32(model) then
      local ex, ey, ez = N.GET_ENTITY_COORDS(d.e, true)
      local j = dist(x, y, z, ex, ey, ez)
      if j < terbaik then terbaik, hasil = j, d.e end
    end
  end
  return hasil
end

-- pemain lain menyetir mobil di dekat (x,y,z): bayangan parkir yang sama diserahkan, tidak dibuat mobil kedua
function DUNIA.ambil(model, x, y, z)
  local hasil, terdekat = nil, 3.0
  for _, d in pairs(dunia) do
    -- TIDAK dibatasi "not d.auth": mobil yang kupegang (kumunculkan / terakhir kusetir) juga harus diserahkan
    -- ke pemain yang sekarang menyetirnya, kalau tidak di layarku jadi dua mobil
    if ada(d.e) and hash32(d.model) == hash32(model) and kosong(d.e) then
      local vx, vy, vz = N.GET_ENTITY_COORDS(d.e, true)
      local j = dist(vx, vy, vz, x, y, z)
      if j < terdekat then hasil, terdekat = d.e, j end
    end
  end
  if hasil and DUNIA.serahkan(hasil) then return hasil end
end

-- mobil parkir (bayangan atau yang kupegang) yang baru dinaiki pemain lain diserahkan ke roleplay.lua sebagai mobil yang dia setir
function DUNIA.serahkan(e)
  for plat, d in pairs(dunia) do
    if d.e == e and N.GET_PED_IN_VEHICLE_SEAT(e, -1) ~= me() then
      tandai(e, plat)
      dunia[plat], target[plat] = nil, nil
      tomb[plat] = GetGameTimer() + 1500     -- snapshot lama jangan membuat bayangan kedua
      -- bayangan parkir bisa sedang dibekukan (jauh), mesinnya mati, sirinenya dibisukan. Kembalikan ke kondisi
      -- jalan sebelum diserahkan: kalau tetap beku, roda diam dan mobil cuma lompat-lompat saat disetir.
      pcall(function()
        N.FREEZE_ENTITY_POSITION(e, false)
        N.SET_VEHICLE_ENGINE_ON(e, true, true, false)
        N.SET_VEHICLE_HAS_MUTED_SIRENS(e, false)
      end)
      return true
    end
  end
  return false
end

function DUNIA.snapshot(isi)
  if not aktif() then return end
  local now = GetGameTimer()
  local idSaya = ROLEPLAY.id()
  local dalam = {}
  local kondisi = {}                       -- plat -> { bodi, penyok } dari baris "d|" (relay baru)
  for baris in isi:gmatch("[^\n]+") do
    local p, b, k = baris:match("^d|(%d+)|(%d+)|(%d+)$")
    if p then kondisi[math.tointeger(tonumber(p))] = { math.tointeger(tonumber(b)), math.tointeger(tonumber(k)) } end
  end
  for baris in isi:gmatch("[^\n]+") do
    local daftar = baris:match("^#([%d,]*)$")
    if daftar then
      local milikku = {}
      for p in daftar:gmatch("%d+") do milikku[math.tointeger(tonumber(p))] = true end
      ownDunia = milikku
      ownPos, sopirPlat = {}, {}
    elseif baris:sub(1, 2) == "g|" then
      local p, x, y, z = baris:match("^g|(%d+)|(%-?[%d%.]+)|(%-?[%d%.]+)|(%-?[%d%.]+)$")
      p = p and math.tointeger(tonumber(p))
      if p and tonumber(x) and tonumber(y) and tonumber(z) then ownPos[p] = { x = tonumber(x), y = tonumber(y), z = tonumber(z) } end
    else
      -- "state|plat|model|x|y|z|h|w1|w2|hp|pengemudi|dinas|livery|bits|pintu" (4 kolom terakhir tidak ada di relay lama)
      local st, plat, model, x, y, z, h, w1, w2, hp, drv, dn, lv, bt, pt, bb =
        baris:match("^(%d)|(%d+)|(%d+)|(%-?[%d%.]+)|(%-?[%d%.]+)|(%-?[%d%.]+)|(%-?[%d%.]+)|(%d+)|(%d+)|(%d+)|([%x%-]+)|?(%d*)|?(%d*)|?(%d*)|?(%d*)|?(%d*)$")
      plat = plat and math.tointeger(tonumber(plat))
      if plat and tonumber(x) and tonumber(y) and tonumber(z) then
        dalam[plat] = true
        local d = dunia[plat]
        if tonumber(st) == 2 then
          if drv ~= "-" and drv ~= idSaya then sopirPlat[drv] = plat end
          -- dikendarai pemain lain: bayangan parkirku dihapus (dia terlihat lewat paket posisinya). Kalau akulah
          -- pengemudinya, tidak ada yang perlu dilakukan.
          if drv ~= idSaya and d and ada(d.e) and plat ~= kusetir and not kuTempati(d.e) then
            hapusEntitasLokal(d.e)
            dunia[plat] = nil
          end
          -- tandai mobil tiruan yang disetirnya dengan plat ini, supaya sesudah dia turun tidak dibuat lagi
          for _, m in ipairs((ROLEPLAY.mobilTeman and ROLEPLAY.mobilTeman()) or {}) do
            if m[1] == drv and ada(m[2]) and hash32(N.GET_ENTITY_MODEL(m[2])) == hash32(math.tointeger(tonumber(model))) then tandai(m[2], plat) end
          end
          if drv ~= "-" and drv ~= idSaya and plat ~= kusetir and ROLEPLAY.buangSisa then
            ROLEPLAY.buangSisa(math.tointeger(tonumber(model)), tonumber(x), tonumber(y), tonumber(z), plat)
          end
          target[plat] = nil
        elseif not (tomb[plat] and now < tomb[plat]) then
          target[plat] = { model = math.tointeger(tonumber(model)), x = tonumber(x), y = tonumber(y), z = tonumber(z),
                           h = tonumber(h) or 0.0, w1 = math.tointeger(tonumber(w1)) or 0,
                           w2 = math.tointeger(tonumber(w2)) or 0, hp = math.tointeger(tonumber(hp)) or 1000,
                           dinas = dn == "1", liv = math.tointeger(tonumber(lv)) or 0,
                           bits = math.tointeger(tonumber(bt)) or 0, pintu = math.tointeger(tonumber(pt)) or 0 }
          local nb = tonumber(bb)                       -- bbm: 0..100, 255 / kosong = belum diketahui
          if nb and nb >= 0 and nb <= 100 then target[plat].bbm = nb end
          if kondisi[plat] then target[plat].bodi, target[plat].penyok = kondisi[plat][1], kondisi[plat][2] end
        end
      end
    end
  end
  -- bayangan yang tidak ada lagi di snapshot (keluar jangkauan / sudah dihapus) dibuang. Mobil yang kutanggung
  -- (auth) tidak pernah dibuang di sini: aku sendiri yang melaporkannya.
  for plat, d in pairs(dunia) do
    if not dalam[plat] and not d.auth and now - d.lahir > MUDA_MS and plat ~= kusetir and ada(d.e) and not kuTempati(d.e) then
      hapusEntitasLokal(d.e)
      dunia[plat] = nil
    end
  end
  for plat in pairs(target) do if not dalam[plat] then target[plat] = nil end end
end

---------------------------------------------------------------- loop
local function bersih()
  for _, g in pairs(pendorong) do lepasPendorong(g) end
  dunia, target, tomb, ownDunia, kusetir, dinasKu, pendorong = {}, {}, {}, nil, nil, {}, {}
  ownPos, sopirPlat = {}, {}
  DUNIA.kudorong = nil
  jejak = {}
end

local function tick(now)
  local ped = me()
  local px, py, pz = N.GET_ENTITY_COORDS(ped, true)

  -- 1. mobil mana yang sedang kusetir?
  local sedangDi
  if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then
    local v = N.GET_VEHICLE_PED_IS_IN(ped, false)
    if ada(v) and N.GET_PED_IN_VEHICLE_SEAT(v, -1) == ped then sedangDi = DUNIA.kenali(v) or platDari(v) end
    -- salinan parkir dibuat dengan sirine dibisukan: selama aku sopirnya, suaranya harus terdengar
    if ada(v) and N.GET_PED_IN_VEHICLE_SEAT(v, -1) == ped then N.SET_VEHICLE_HAS_MUTED_SIRENS(v, false) end
  end
  if sedangDi ~= kusetir then
    local lama = kusetir
    kusetir = sedangDi
    if lama then                               -- baru turun (atau pindah mobil)
      local d = dunia[lama]
      if d then
        if ada(d.e) and not ya(N.IS_ENTITY_DEAD(d.e)) then     -- mogok / rusak tetap ada di dunia
          d.auth = true
          laporMobil(lama, 1, d)               -- parkir di tempat ini
          if kosong(d.e) then N.SET_VEHICLE_HAS_MUTED_SIRENS(d.e, true) end   -- parkir: lampu saja, tanpa suara
        elseif ada(d.e) then                   -- meledak: keluar dari dunia (pemilik: ambil di Asuransi)
          DUNIA.lepas(lama)
        end                                    -- entitas sudah tidak ada: ditangani penjaga di bawah
      end
    end
    if sedangDi then
      local d = dunia[sedangDi]
      d.auth = true
      laporMobil(sedangDi, 2, d)               -- naik (milikku atau curian)
    end
  end

  -- 2. tiap mobil tercatat
  for plat, d in pairs(dunia) do
    -- nomor entitas bisa dipakai ulang game untuk mobil lain: jangan sampai posisi mobil itu dilaporkan sebagai plat ini
    if d.e and d.model and ada(d.e) and hash32(N.GET_ENTITY_MODEL(d.e)) ~= hash32(d.model) then d.e = nil end
    if ada(d.e) then
      if d.auth then
        if plat == kusetir then
          if now - d.lapor >= JEDA_JALAN then laporMobil(plat, 2, d) end
        elseif kosong(d.e) then
          if d.dorongT and now < d.dorongT then
            -- sedang didorong pemain lain: dia yang melaporkan posisinya
          elseif now - d.lapor >= JEDA_PARKIR then
            laporMobil(plat, 1, d)
          elseif now - d.lapor >= 250 then
            -- sirine / lampu / pintu / mesin berubah saat parkir: laporkan SEKARANG (tidak menunggu laporan berkala)
            local l, b, p = tampilan(d.e)
            if kunciTampil(l, b, p) ~= d.lapTampil then laporMobil(plat, 1, d) end
          end
        end
      end
      -- mobil kosong yang jauh dibekukan supaya tidak jatuh menembus peta (collision belum termuat)
      if plat ~= kusetir and kosong(d.e) and not d.derek then
        local ex, ey, ez = N.GET_ENTITY_COORDS(d.e, true)
        if ex then
          local jr = dist(px, py, pz, ex, ey, ez)
          if jr > JARAK_BEKU and not d.beku then N.FREEZE_ENTITY_POSITION(d.e, true); d.beku = true
          elseif jr < JARAK_LEPAS and d.beku then N.FREEZE_ENTITY_POSITION(d.e, false); d.beku = false end
        end
      end
    elseif d.auth then
      -- mobilku lenyap begitu saja (bukan lewat garasi / jual): buat ulang di tempat terakhirnya
      if not (tomb[plat] and now < tomb[plat]) and now - (d.cobaAt or 0) >= COBA_MS and (d.coba or 0) < MAKS_COBA then
        d.cobaAt = now
        if modelSiap(d.model) == nil then
          d.coba = MAKS_COBA                   -- modelnya tidak ada: menyerah
        else
          local v = buatEntitas(plat, d)
          if v then
            d.e, d.coba, d.lahir, d.beku = v, 0, now, false
            hubungkanGarasi(plat, v)
            local k = dinasKu[plat]
            if k and k.ganti then pcall(k.ganti, v) end
            catat("mobil_dunia: mobil " .. plat .. " lenyap, dibuat ulang di tempat terakhirnya")
          else
            d.coba = (d.coba or 0) + 1
          end
        end
      end
    else
      dunia[plat] = nil                        -- bayangan hilang: nanti dibuat ulang dari snapshot
    end
  end

  sapuDobel()

  -- kendaraan dinas yang kutinggal: kembalikan ke script job (diulang sampai job selesai dimuat)
  for plat, k in pairs(dinasKu) do
    local d = dunia[plat]
    if k.klaim and d and ada(d.e) and JOB and JOB.klaimDinas then
      local ok, g = pcall(JOB.klaimDinas, d.e, d.model)
      if ok and g then k.ganti, k.klaim = g, nil end
    end
  end

  -- 3. buat / geser bayangan mobil dari snapshot
  for plat, t in pairs(target) do
    local d = dunia[plat]
    if d and ada(d.e) then
      if not d.auth and not d.derek and plat ~= kusetir and kosong(d.e) and not kuTempati(d.e) then
        local ex, ey, ez = N.GET_ENTITY_COORDS(d.e, true)
        if ex and dist(ex, ey, ez, t.x, t.y, t.z) > JARAK_GESER then
          N.SET_ENTITY_COORDS_NO_OFFSET(d.e, t.x, t.y, t.z, false, false, false)
          N.SET_ENTITY_HEADING(d.e, t.h)
          N.SET_VEHICLE_ON_GROUND_PROPERLY(d.e, 5.0)
        end
        -- kerusakan berubah saat parkir (ditabrak / dirusak / diperbaiki): ikuti
        if t.bodi and (t.bodi ~= (d.bodi or 1000) or t.penyok ~= (d.penyok or 0) or t.hp ~= (d.hp or 1000)) then
          if t.bodi >= 1000 and t.penyok == 0 and ((d.bodi or 1000) < 1000 or (d.penyok or 0) > 0) then
            N.SET_VEHICLE_FIXED(d.e)
            N.SET_VEHICLE_DEFORMATION_FIXED(d.e)
            d.penyok, d.kt = 0, nil             -- tampilan (pintu, sirine) dipasang lagi di bawah
          end
          pasangKondisi(d.e, t, d.penyok)
          d.hp, d.bodi, d.penyok, d.bodiUkur = t.hp, t.bodi, t.penyok, t.bodi
        end
        local kt = kunciTampil(t.liv, t.bits, t.pintu)
        if d.kt ~= kt then                      -- pemiliknya menyalakan sirine / membuka pintu dst: ikuti
          d.kt = kt
          terapkanTampil(d.e, t)
        end
        if t.bbm and BENSIN and BENSIN.set then BENSIN.set(d.e, t.bbm) end   -- pemiliknya mengisi bensin: ikuti
      end
      target[plat] = nil
    elseif dist(px, py, pz, t.x, t.y, t.z) <= JARAK_BUAT and not (tomb[plat] and now < tomb[plat]) then
      if modelSiap(t.model) == nil then
        target[plat] = nil
      else
        local v = buatEntitas(plat, t)
        if v then
          dunia[plat] = { e = v, auth = false, model = t.model, x = t.x, y = t.y, z = t.z, h = t.h,
                          w1 = t.w1, w2 = t.w2, hp = t.hp, bodi = t.bodi, penyok = t.penyok, bodiUkur = t.bodi, lahir = now, lapor = now,
                          dinas = t.dinas, liv = t.liv, bits = t.bits, pintu = t.pintu, bbm = t.bbm, kt = kunciTampil(t.liv, t.bits, t.pintu) }
          hubungkanGarasi(plat, v)
          local k = dinasKu[plat]                -- kendaraan dinasku yang diganti bayangan: script job menunjuk ke entitas baru
          if k and k.ganti then pcall(k.ganti, v)
          elseif not k and t.dinas and platDinasKu(plat) then
            dunia[plat].auth = true              -- aku lagi yang menjaganya
            dinasKu[plat] = { klaim = true }
          end
          target[plat] = nil
        end
      end
    end
  end
end

CreateThread(function()
  local dulu = false
  while true do
    if aktif() then
      dulu = true
      local ok, err = pcall(tick, GetGameTimer())
      if not ok then catat("mobil_dunia: error: " .. tostring(err)) end
    elseif dulu then
      dulu = false
      bersih()
    end
    Wait(TICK_MS)
  end
end)

CreateThread(function()
  while true do
    if aktif() and next(pendorong) then
      local ok, err = pcall(jalankanDorong, GetGameTimer())
      if not ok then catat("mobil_dunia: dorong: " .. tostring(err)) end
      Wait(0)
    else
      Wait(100)
    end
  end
end)
