-- roleplay.lua: sesi banyak pemain lewat relay.py, plus jalanan kosong dari NPC.
-- Ganti SERVER_IP kalau IP VPS berubah, lalu build ulang PRX.

local SERVER_IP = "116.212.73.219"
local PORT      = 47777
local SEND_MS   = 50      -- kirim 20x per detik
local LOST_MS   = 120000  -- teman dianggap keluar setelah diam selama ini (panjang, supaya pause/buka map tidak dianggap keluar)
local FREEZE_MS = 1500    -- data teman berhenti selama ini = dia sedang pause/buka map: tahan di tempat
local KOSONGKAN = true    -- false = lalu lintas normal
local BLOKIR_MOD = true   -- true = pemain yang memuat PRX di DAFTAR_BLOKIR tidak bisa Roleplay
-- Nama modul yang diblokir, TANPA .prx/.sprx, huruf besar/kecil bebas. Modul lain dibiarkan.
local DAFTAR_BLOKIR = { "scripthook", "beachmenu156", "velora", "oxagon_156", "dimz", "lsoplugin" }
local CEK_MOD_MS = 5000   -- periksa ulang selama roleplay (PRX yang dimuat belakangan ikut tertangkap)
local TANPA_PAUSE = true  -- true = pause/map tidak membekukan dunia (seperti GTA Online). Matikan kalau game error
local PING_MS   = 1000    -- cek server tiap 1 detik saat roleplay
local MATI_MS   = 20000   -- tidak ada balasan sama sekali selama ini = benar-benar putus

local MAGIC = "MABAR1"
-- Nomor build plugin ini. JANGAN diedit manual: workflow build-prx.yml mengisinya dengan nomor run GitHub Actions
-- (naik terus tiap build). Server menolak build yang lebih kecil dari MIN_BUILD miliknya (lihat cekBuild()).
local BUILD = 0
local FMT   = "<c7 i4 ffff fff i4 fff"   -- tag, model, x y z h, vx vy vz, model_mobil, rx ry rz
local SIZE  = string.packsize(FMT)
-- posisi dari relay: tag, ID pengirim (16 karakter hex), lalu isi yang sama dengan FMT
local FMT_IN  = "<c7 c16 i4 ffff fff i4 fff"
local SIZE_IN = string.packsize(FMT_IN)

local N = Native
local idbuf = native.alloc(4)

-- catat SEMUA kendaraan buatan plugin (semua script memanggil N.CREATE_VEHICLE), supaya sapuan helikopter
-- di bawah hanya menghapus helikopter bawaan game.
do                                            -- blok sendiri: script ini sudah mentok batas 200 variabel lokal
  local buatan = {}                           -- handle -> model
  local buatKendaraan = N.CREATE_VEHICLE
  N.CREATE_VEHICLE = function(model, ...)
    local v = buatKendaraan(model, ...)
    if v and v ~= 0 then buatan[v] = N.GET_ENTITY_MODEL(v) end
    return v
  end
  KENDARAAN_PLUGIN = buatan
end

-- KEYBOARD LAYAR (semua script lewat sini): string biasa hanya disalin ke slot sementara yang dipakai ulang oleh teks
-- HUD tiap frame, padahal keyboard sistem tetap terbuka berdetik-detik. Judul dan isi awal ditaruh di buffer TETAP
-- supaya tidak tertimpa selama keyboard terbuka. Tiap dibuka dicatat ke log (memori bebas) untuk melacak crash.
do
  local asli = N.DISPLAY_ONSCREEN_KEYBOARD
  local terbuka = false
  local judul, awal, kosong = native.alloc(64), native.alloc(256), native.alloc(4)
  local function isi(buf, teks, maks)
    teks = tostring(teks or ""):sub(1, maks)
    for i = 1, #teks do native.poke(buf, "u8", teks:byte(i), i - 1) end
    native.poke(buf, "u8", 0, #teks)
    return buf
  end
  -- Keyboard external tercolok: ketik langsung di kotak sendiri, keyboard layar PS4 tidak dibuka.
  local ext                                   -- { teks, maks, status } selama / sesudah mengetik lewat keyboard external
  local hasilAsli = N.GET_ONSCREEN_KEYBOARD_RESULT
  local function tulis(teks, x, y, skala)
    N.SET_TEXT_FONT(0); N.SET_TEXT_SCALE(skala, skala); N.SET_TEXT_COLOUR(255, 255, 255, 255)
    N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
    N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(teks)
    N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
  end
  -- kotak ketik di bawah layar: paling banyak 3 baris terakhir yang tampil
  local function kotakKetik()
    local t, baris = ext.teks .. "_", {}
    for i = 1, #t, 50 do baris[#baris + 1] = t:sub(i, i + 49) end
    while #baris > 3 do table.remove(baris, 1) end
    local tinggi = 0.085 + #baris * 0.03
    local atas = 0.93 - tinggi
    N.DRAW_RECT(0.5, atas + tinggi / 2, 0.5, tinggi, 15, 15, 15, 220)
    tulis(string.format("KETIK  (%d/%d)", #ext.teks, ext.maks), 0.26, atas + 0.008, 0.3)
    for i = 1, #baris do tulis(baris[i], 0.26, atas + 0.012 + i * 0.03, 0.35) end
    tulis("Enter = kirim    Esc / O = batal", 0.26, atas + tinggi - 0.033, 0.28)
  end
  local function ketikExt()
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    local _, baru = native.kbd_baca()
    for c in (baru or ""):gmatch(".") do
      if c == "\r" then ext.status = 1 break
      elseif c == "\27" then ext.status = 2 break
      elseif c == "\b" then ext.teks = ext.teks:sub(1, -2)
      elseif c ~= "~" and #ext.teks < ext.maks then ext.teks = ext.teks .. c end
    end
    local batal = N.IS_DISABLED_CONTROL_JUST_PRESSED(0, 202)          -- O di stik juga membatalkan
    if ext.status == 0 and batal and batal ~= 0 then ext.status = 2 end
    if ext.status ~= 0 then KETIK_EXT = nil
    elseif not ext.sendiri then kotakKetik() end   -- ponsel punya kolom sendiri, tidak perlu kotak
  end
  CreateThread(function()                     -- pantau terus supaya tahu keyboard external tercolok atau tidak
    while native.kbd_baca do
      if not terbuka and not (ext and ext.status == 0) then native.kbd_baca() end
      Wait(0)
    end
  end)
  N.GET_ONSCREEN_KEYBOARD_RESULT = function()
    if ext then return ext.teks end
    return hasilAsli()
  end
  N.DISPLAY_ONSCREEN_KEYBOARD = function(jenis, namaJudul, _, teksAwal, _, _, _, maks)
    maks = math.max(1, math.min(255, math.tointeger(maks) or 60))
    ext, KETIK_EXT = nil, nil
    if native.kbd_baca then
      if native.kbd_baca() then               -- ketikan sebelum kotak muncul dibuang
        ext = { teks = tostring(teksAwal or ""):sub(1, maks), maks = maks, status = 0 }
        KETIK_EXT = ext                       -- script yang punya kolom sendiri (ponsel) menampilkan teksnya di situ
        return
      end
      if not terbuka then native.kbd_tutup() end
      terbuka = true                          -- hentikan pemantauan selama keyboard layar terbuka
    end
    local f, d = 0, 0
    if native.meminfo then f, d = native.meminfo() end
    log(string.format("roleplay: keyboard: buka (maks %d, memori flex %d KB, direct %d KB)", maks, f // 1024, d // 1024))
    terbuka = true
    -- game bisa berhenti mengirim paket selama keyboard terbuka: beri tahu relay dulu supaya tidak dianggap putus
    for _ = 1, 3 do native.udp_send("MABAR1y1") end      -- tiga kali: UDP bisa hilang
    if native.ketik then native.ketik(true) end          -- thread C terus mengirim posisi selama keyboard terbuka
    return asli(jenis, isi(judul, namaJudul, 63), kosong, isi(awal, teksAwal, maks), kosong, kosong, kosong, maks)
  end
  local cek = N.UPDATE_ONSCREEN_KEYBOARD
  N.UPDATE_ONSCREEN_KEYBOARD = function()
    if ext then
      if ext.status == 0 then ketikExt() end
      return ext.status
    end
    local st = cek()
    if terbuka and st ~= 0 then
      if native.ketik then native.ketik(false) end
      for _ = 1, 3 do native.udp_send("MABAR1y0") end
    end
    if terbuka and st ~= 0 then terbuka = false; log("roleplay: keyboard: tutup (status " .. tostring(st) .. ")") end
    return st
  end
end

-- Banyak pemain: tiap pemain lain punya satu tabel di sini, kuncinya ID pemain (16 hex dari relay).
-- Isi: id, remote (posisi terakhir), ped, veh, pedModel, vehModel (entity di game ini), skinRaw, skinTerapan, gerakRaw,
--      lastRecv, lastTask, lastSeatTask, frozen (dia pause), jarak (ke aku), pergi (waktu hilang dari jangkauan)
local pemain = {}
local terdekat                                -- pemain terdekat: dipakai semua script lama yang bicara soal "teman"
local MAKS_TAMPIL = 16                        -- paling banyak segini ped pemain lain yang dibuat sekaligus (yang terdekat dulu)
local balasKe                                 -- ID pengirim pesan job yang sedang diproses: balasan otomatis ke dia
local penuhAt = -100000                       -- terakhir kali diberi tahu server penuh
local terapkanSkinTeman                       -- fungsi pemasang baju/wajah (diisi di bawah)
local SKIN_MS = 3000                          -- kirim ulang tampilan karakterku ke pemain lain paling jarang tiap 3 detik
local SKIN_CEK_MS = 500                       -- cek tiap ini: kalau pakaianku berubah, langsung dikirim
local akum = {}                               -- potongan daftar (papan skor / daftar admin) yang sedang dikumpulkan
local friendBlip
BLIP_AMAN = BLIP_AMAN or {}                  -- blip milik job.lua: tidak boleh disembunyikan hideBlips
local aktif = false                           -- true selama berada di roleplay
local lastServer = 0                          -- terakhir kali ada balasan dari server

-- harus di atas semua pemakainya: fungsi local yang dipakai sebelum didefinisikan dianggap global nil
local function dist(ax, ay, az, bx, by, bz)
  return math.sqrt((ax-bx)^2 + (ay-by)^2 + (az-bz)^2)
end
local dikick = false
local modMasuk                                -- diisi kalau PRX terlarang muncul di tengah sesi
local namaPemain                              -- nama karakter (diisi sekali saat pertama masuk Roleplay)
local curMale, curSkin                        -- karakter saat ini (dipakai untuk menyimpan status ke PC)
local jobAwal, jobNow                         -- {job=,uang=}: dari database PC / nilai terakhir (diatur job.lua)
local statusAwal, statusNow                   -- {lapar=,haus=}: dari database PC / nilai terakhir
local invAwal, invNow                         -- inventory {kode=jumlah}: dari database PC / nilai terakhir (diatur inventory.lua)
local izinAwal, izinNow                         -- kartu ijin senjata (true/false): dari database PC / nilai terakhir (diatur toko_senjata.lua)
local senjataAwal, senjataNow                 -- senjata yang dibawa {kode pendek=peluru}, mis. pistol=120: dari database PC / nilai terakhir (diatur inventory.lua)
local karakterSiap = false                    -- true setelah model + skin karakter terpasang (senjata baru boleh dipulihkan / dipantau)
local bankAwal, bankNow                       -- saldo bank (angka): dari database PC / nilai terakhir (diatur bank.lua)
local lemariAwal, lemariNow                   -- lemari pakaian { {nama=, v={kunci=nilai}}, ... }: dari database PC / nilai terakhir (diatur toko_baju.lua)
local kendAwal, kendNow                       -- kendaraan milik pemain { {model=,plat=,warna=}, ... }: dari database PC / nilai terakhir (diatur vehicleshop.lua)
local idPemain
ROLEPLAY = { admin = false }                     -- jembatan ke jisung_admin.lua
ROLEPLAY.BATAS_PING = 1500      -- ms: ping di atas ini dianggap terlalu tinggi
ROLEPLAY.LAMA_PING  = 20000     -- ms: diputus hanya kalau terus-menerus tinggi selama ini
-- Selama keluar sesi (keStoryMode) script lain TETAP melihat aktif() = true, jadi pembersihan mereka tidak jalan:
-- dunia dimuat ulang oleh save, dan log menunjukkan game mati saat pembersihan itu berjalan (langkah 5).
local sedangKeluar = false
function ROLEPLAY.aktif() return aktif or sedangKeluar end
-- Peta online cukup dimuat SEKALI per sesi game. Semua script (motel, rumah, casino, cayo) wajib lewat sini:
-- memanggil ON_ENTER_MP berulang mengganti ulang peta saat sedang dipakai dan bisa membuat crash.
local petaSiapAt = nil
function ROLEPLAY.petaOnline()               -- panggil hanya dari dalam CreateThread (memakai Wait)
  if not petaSiapAt then
    petaSiapAt = GetGameTimer() + 1500
    log("roleplay: memuat peta online (ON_ENTER_MP)")
    pcall(Native.ON_ENTER_MP)
  end
  while GetGameTimer() < petaSiapAt do Wait(0) end
end
local pingMs, pingKirim, mulaiMain = nil, nil, nil   -- ping server (perkiraan), waktu kirim "L" terakhir, waktu masuk Roleplay
function ROLEPLAY.id() return idPemain end
function ROLEPLAY.nama() return namaPemain end
function ROLEPLAY.statusAwal() return statusAwal end
function ROLEPLAY.ping() return pingMs end
function ROLEPLAY.mulai() return mulaiMain end
-- API "teman" lama = pemain terdekat. Untuk semua pemain: ROLEPLAY.semua()
function ROLEPLAY.temanJeda() local p = terdekat; return p ~= nil and p.remote ~= nil and (GetGameTimer() - p.lastRecv) > FREEZE_MS end
function ROLEPLAY.teman() return terdekat and terdekat.remote or nil end       -- data posisi pemain terdekat (ada .id)
function ROLEPLAY.temanId() return terdekat and terdekat.remote and terdekat.id or nil end
function ROLEPLAY.gerakTeman() return terdekat and terdekat.gerakRaw or nil end
function ROLEPLAY.semua() return pemain end                                   -- id -> data pemain (lihat daftar field di atas)
-- kirim perintah admin ke satu pemain (target = ID) atau ke semua pemain lain (kirim / target "*")
function ROLEPLAY.kirimKe(target, cmd) if aktif then native.udp_send(MAGIC .. "C" .. idPemain .. " " .. target .. " " .. cmd) end end
function ROLEPLAY.kirim(cmd) ROLEPLAY.kirimKe("*", cmd) end
function ROLEPLAY.kirimBJ(isi) if aktif then native.udp_send(MAGIC .. "K" .. idPemain .. " " .. isi) end end
function ROLEPLAY.kick(target) if aktif then native.udp_send(MAGIC .. "X" .. idPemain .. (target and (" " .. target) or "")) end end

-- daftar pemain online (khusus admin): { {id=, nama=, x=, y=, z=}, ... }, diisi balasan relay
local nomorSaya = nil                      -- nomor ID di kota milikku (dari server, urut dari 1)
function ROLEPLAY.nomor() return nomorSaya end
local daftarPemain, versiDaftar = {}, 0
function ROLEPLAY.daftar() return daftarPemain end
function ROLEPLAY.versiDaftar() return versiDaftar end
function ROLEPLAY.mintaDaftar() if aktif and idPemain then native.udp_send(MAGIC .. "P" .. idPemain) end end

-- papan skor (semua pemain): relay membalas "id|nama|job|duty|ping" per pemain lain.
-- nama = nama karakter yang dibuat waktu pertama masuk; job/duty/ping dilaporkan tiap PS4 lewat lapor().
local papanPemain, versiPapan = {}, 0
function ROLEPLAY.papan() return papanPemain end
function ROLEPLAY.versiPapan() return versiPapan end
function ROLEPLAY.mintaPapan() if aktif and idPemain then native.udp_send(MAGIC .. "B" .. idPemain) end end
-- lapor job (angka, 0 = pengangguran), duty (true/false) dan pingku ke relay
function ROLEPLAY.lapor(job, duty, ping)
  if aktif and idPemain then
    native.udp_send(MAGIC .. "O" .. idPemain .. " " .. (math.tointeger(job) or 0) .. " " .. (duty and 1 or 0) .. " " .. (ping and math.floor(ping) or -1))
  end
end

local function exists(e) return e ~= nil and e ~= 0 and N.DOES_ENTITY_EXIST(e) end
function ROLEPLAY.pedTeman() if terdekat and terdekat.ped and exists(terdekat.ped) then return terdekat.ped end end   -- ped pemain terdekat (untuk carry.lua)

local function delete(fn, e)
  if not exists(e) then return end
  N.SET_ENTITY_AS_MISSION_ENTITY(e, true, true)
  native.poke(idbuf, "i32", e)
  fn(idbuf)
end

local function dropPed(P) if not P then return end; delete(N.DELETE_PED, P.ped);     P.ped, P.pedModel, P.skinTerapan, P.senjataTerpasang, P.tatoTerapan, P.melee = nil, nil, nil, nil, nil, nil end
local function dropVeh(P) if not P then return end; delete(N.DELETE_VEHICLE, P.veh); P.veh, P.vehModel = nil, nil; if PVP and PVP.lepasMobil then PVP.lepasMobil(P) end end
ROLEPLAY.dropPed = dropPed                     -- dipakai pvp.lua: ped tiruan yang mati dibuat ulang

local function ambilPemain(id)
  local P = pemain[id]
  if not P then
    P = { id = id, lastRecv = GetGameTimer(), lastTask = 0, lastSeatTask = 0, frozen = false, pergi = GetGameTimer() }
    pemain[id] = P
  end
  return P
end

---------------------------------------------------------------- kendaraan yang ditinggal pengemudinya
-- Salinan kendaraan pemain lain TIDAK dihapus saat dia turun: tetap di tempat (penumpang tidak ikut keluar, kendaraan
-- addon tidak hilang), lalu dipakai lagi kalau dinaiki atau diambil alih mobil_dunia.lua.
ROLEPLAY.parkir = {}                                          -- { veh, model, pemilik }
do -- blok sendiri: batas 200 variabel lokal per file
local MAKS_PARKIR = 4                                         -- per pemain

local function samaModel(a, b) return (a & 0xFFFFFFFF) == (b & 0xFFFFFFFF) end
local function sopirKosong(v) local p = N.GET_PED_IN_VEHICLE_SEAT(v, -1); return p == 0 or p == nil end

function ROLEPLAY.tinggalkan(P)
  if exists(P.veh) then
    N.FREEZE_ENTITY_POSITION(P.veh, false)
    N.SET_ENTITY_VELOCITY(P.veh, 0.0, 0.0, 0.0)
    local daftar, punya = ROLEPLAY.parkir, {}
    daftar[#daftar + 1] = { veh = P.veh, model = P.vehModel, pemilik = P.id }
    for i = #daftar, 1, -1 do
      local k = daftar[i]
      if not exists(k.veh) then table.remove(daftar, i)
      elseif k.pemilik == P.id then
        punya[#punya + 1] = i
        if #punya > MAKS_PARKIR and sopirKosong(k.veh) then delete(N.DELETE_VEHICLE, k.veh); table.remove(daftar, i) end
      end
    end
  end
  P.veh, P.vehModel = nil, nil
  if PVP and PVP.lepasMobil then PVP.lepasMobil(P) end
end

-- kendaraan ini sekarang dicatat mobil_dunia.lua: keluarkan dari daftar salinan
function ROLEPLAY.lupakanParkir(v)
  for i = #ROLEPLAY.parkir, 1, -1 do
    if ROLEPLAY.parkir[i].veh == v then table.remove(ROLEPLAY.parkir, i) end
  end
end

-- salinan yang ditinggal, model sama dan di dekat (x,y,z), kursi sopir kosong: dikeluarkan dari daftar dan dikembalikan
function ROLEPLAY.ambilParkir(model, x, y, z, plat)
  for i = #ROLEPLAY.parkir, 1, -1 do
    local k = ROLEPLAY.parkir[i]
    if not exists(k.veh) then table.remove(ROLEPLAY.parkir, i)
    elseif samaModel(k.model, model) and sopirKosong(k.veh)
       and (not plat or ((DUNIA.platEntitas(k.veh)) or plat) == plat) then
      local vx, vy, vz = N.GET_ENTITY_COORDS(k.veh, true)
      if dist(vx, vy, vz, x, y, z) < 6.0 then table.remove(ROLEPLAY.parkir, i); return k.veh end
    end
  end
end

-- dipakai mobil_dunia.lua sebelum membuat mobil parkir: return (entitas lama atau nil, true kalau harus menunggu)
function ROLEPLAY.serahParkir(model, x, y, z)
  local v = ROLEPLAY.ambilParkir(model, x, y, z)
  if v then return v end
  for _, P in pairs(pemain) do
    if exists(P.veh) and samaModel(P.vehModel, model) then
      local vx, vy, vz = N.GET_ENTITY_COORDS(P.veh, true)
      if dist(vx, vy, vz, x, y, z) < 6.0 then
        if P.remote and P.remote.veh ~= 0 then return nil, true end   -- paket "sudah turun" belum sampai
        v = P.veh
        P.veh, P.vehModel = nil, nil
        if PVP and PVP.lepasMobil then PVP.lepasMobil(P) end
        return v
      end
    end
  end
end

-- hapus salinan milik pemain ini yang kosong; model diisi = hanya model itu di dekat (x,y,z)
function ROLEPLAY.hapusParkir(pemilik, model, x, y, z)
  for i = #ROLEPLAY.parkir, 1, -1 do
    local k = ROLEPLAY.parkir[i]
    local kena = exists(k.veh) and k.pemilik == pemilik and sopirKosong(k.veh)
    if kena and model then
      local vx, vy, vz = N.GET_ENTITY_COORDS(k.veh, true)
      kena = samaModel(k.model, model) and dist(vx, vy, vz, x, y, z) < 15.0
    end
    if kena then delete(N.DELETE_VEHICLE, k.veh); table.remove(ROLEPLAY.parkir, i) end
  end
end

-- ANTI DOBEL. Sisa = mobil kosong di layarku yang sebenarnya mobil yang sama dengan yang disetir pemain lain.
local function dipakaiTiruan(v)
  for _, P in pairs(pemain) do if P.veh == v then return true end end
  return false
end

local function tanpaOrang(v)                  -- sopir dan semua kursi penumpang kosong
  for k = -1, (N.GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS(v) or 0) - 1 do
    local p = N.GET_PED_IN_VEHICLE_SEAT(v, k)
    if p and p ~= 0 then return false end
  end
  return true
end

-- dipakai sebelum membuat salinan baru: pakai mobil kosong yang sudah ada (mis. mobil spawn-ku yang dipinjam)
function ROLEPLAY.cariSisa(model, x, y, z, plat, laju)
  local hasil, terdekat = nil, nil
  local function coba(v, batas)
    if not (v and exists(v)) or dipakaiTiruan(v) then return end
    if not samaModel(N.GET_ENTITY_MODEL(v), model) or not sopirKosong(v) then return end
    local p = DUNIA and DUNIA.platEntitas and DUNIA.platEntitas(v)
    if p and p ~= plat then return end        -- mobil berplat lain: bukan mobil ini
    local vx, vy, vz = N.GET_ENTITY_COORDS(v, true)
    local j = dist(vx, vy, vz, x, y, z)
    if j < batas and (not terdekat or j < terdekat) then hasil, terdekat = v, j end
  end
  local longgar = 8.0 + math.min(12.0, (laju or 0.0) * 0.5)     -- mobil melaju: paket datang terlambat
  coba(ROLEPLAY.mobilKu and ROLEPLAY.mobilKu.e, longgar)
  for _, k in ipairs(ROLEPLAY.parkir) do coba(k.veh, longgar) end
  coba(N.GET_CLOSEST_VEHICLE(x, y, z, 8.0, model, 127), 8.0)
  coba(N.GET_CLOSEST_VEHICLE(x, y, z, 8.0, model, 70), 8.0)
  if not hasil then return nil end
  if DUNIA and DUNIA.platEntitas and DUNIA.platEntitas(hasil) and not DUNIA.serahkan(hasil) then return nil end
  ROLEPLAY.lupakanParkir(hasil)
  -- jangan dianggap "mobilku hilang" saat salinan ini nanti dihapus
  if ROLEPLAY.mobilKu and ROLEPLAY.mobilKu.e == hasil then ROLEPLAY.mobilKu = nil end
  return hasil
end

-- relay bilang plat ini sedang disetir orang lain: sisa kosong di tempat parkirnya dibuang
function ROLEPLAY.buangSisa(model, x, y, z, plat)
  local calon = { ROLEPLAY.mobilKu and ROLEPLAY.mobilKu.e }
  for _, k in ipairs(ROLEPLAY.parkir) do calon[#calon + 1] = k.veh end
  for _, v in pairs(calon) do
    if exists(v) and not dipakaiTiruan(v) and samaModel(N.GET_ENTITY_MODEL(v), model) and tanpaOrang(v) then
      local p = DUNIA and DUNIA.platEntitas and DUNIA.platEntitas(v)
      local vx, vy, vz = N.GET_ENTITY_COORDS(v, true)
      if (not p or p == plat) and dist(vx, vy, vz, x, y, z) < 4.0 then
        ROLEPLAY.lupakanParkir(v)
        if ROLEPLAY.mobilKu and ROLEPLAY.mobilKu.e == v then ROLEPLAY.mobilKu = nil end
        delete(N.DELETE_VEHICLE, v)
      end
    end
  end
end

-- mobil terakhir yang kusetir: kalau lenyap (garasi / dihapus) selagi aku di dekatnya, beri tahu pemain lain
function ROLEPLAY.pantauMobilKu(me)
  local m = ROLEPLAY.mobilKu
  if N.IS_PED_IN_ANY_VEHICLE(me, false) then
    local v = N.GET_VEHICLE_PED_IS_IN(me, false)
    if N.GET_PED_IN_VEHICLE_SEAT(v, -1) == me then
      local x, y, z = N.GET_ENTITY_COORDS(v, true)
      if m and m.e ~= v and not exists(m.e) then m = nil end
      ROLEPLAY.mobilKu = { e = v, model = N.GET_ENTITY_MODEL(v), x = x, y = y, z = z }
      return
    end
  end
  if m and not exists(m.e) then
    local x, y, z = N.GET_ENTITY_COORDS(me, true)
    if dist(x, y, z, m.x, m.y, m.z) < 60.0 then
      local pesanHapus = string.format("mobil_hapus %d %.1f %.1f %.1f", m.model, m.x, m.y, m.z)
      CreateThread(function()                 -- UDP bisa hilang: kirim 3 kali (menghapus dua kali tidak berefek)
        for _ = 1, 3 do ROLEPLAY.kirimJob(pesanHapus, "*"); Wait(700) end
      end)
    end
    ROLEPLAY.mobilKu = nil
  end
end
end

-- pemain keluar jangkauan (atau keluar server): model dan mobilnya dihapus. Skin dan status gerak disimpan sebentar
-- supaya langsung benar kalau dia kembali.
local function lepasPemain(id)
  local P = pemain[id]
  if not P then return end
  dropPed(P); dropVeh(P)
  P.remote, P.frozen, P.pergi = nil, false, GetGameTimer()
  if terdekat == P then terdekat = nil end
end

-- pemain benar-benar hilang (tidak ada kabar terlalu lama)
local function temanKeluar(id)
  local P = pemain[id]
  if not P then return end
  dropPed(P); dropVeh(P)
  ROLEPLAY.hapusParkir(id)
  pemain[id] = nil
  if terdekat == P then terdekat = nil end
  log("roleplay: pemain " .. tostring(id) .. " hilang")
end

local function loaded(model)
  if not N.IS_MODEL_IN_CDIMAGE(model) then return false end
  N.REQUEST_MODEL(model)
  return N.HAS_MODEL_LOADED(model)
end

local function protect(e)
  N.SET_ENTITY_AS_MISSION_ENTITY(e, true, true)
  N.SET_ENTITY_INVINCIBLE(e, true)
end


-- penanda di kolom model_mobil: pengirim adalah PENUMPANG di mobil yang sedang disetir pemain lain
local PENUMPANG = -1

-- kursi penumpang (0, 1, 2, ...) pertama yang kosong; kursi sopir (-1) tidak pernah dipilih. nil = penuh.
local function kursiKosong(v, kecuali)
  local maks = N.GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS(v) or 0
  for k = 0, maks - 1 do
    local p = N.GET_PED_IN_VEHICLE_SEAT(v, k)
    if p == 0 or p == nil or p == kecuali then return k end
  end
  return nil
end

---------------------------------------------------------------- jalanan kosong
local lastBersih = 0
-- Helikopter, pesawat, dan truk NPC muncul dari "skenario" game, jadi tidak ikut hilang oleh pengganda kepadatan.
-- Model ditahan hanya untuk kemunculan NPC; kendaraan yang dibuat script (job, garasi, pemain lain) tetap bisa dibuat.
function ROLEPLAY.aturNpcBesar(mati)
  N.SET_DISTANT_CARS_ENABLED(not mati)            -- mobil / lampu palsu di kejauhan
  N.DISABLE_VEHICLE_DISTANTLIGHTS(mati)
  N.SET_FAR_DRAW_VEHICLES(not mati)
  for nama in ([[
    buzzard buzzard2 frogger frogger2 maverick polmav annihilator cargobob cargobob2 cargobob3 swift swift2 skylift
    savage valkyrie supervolito supervolito2 volatus jet cargoplane luxor luxor2 shamal vestra miljet nimbus velum
    velum2 mammatus duster dodo cuban800 stunt titan lazer besra blimp blimp2
    phantom packer hauler mixer mixer2 rubble tiptruck tiptruck2 dump flatbed mule mule2 mule3 benson pounder biff
    taxi trash trash2 firetruk stockade barracks barracks2 barracks3 towtruck towtruck2 boxville boxville2 boxville3 boxville4
  ]]):gmatch("%S+") do
    N.SET_VEHICLE_MODEL_IS_SUPPRESSED(native.joaat(nama), mati)
  end
  for _, g in ipairs({ "LSA_Planes", "SANDY_PLANES", "GRAPESEED_PLANES", "ng_planes" }) do
    N.SET_SCENARIO_GROUP_ENABLED(g, not mati)
  end
end

-- Mobil ekspedisi / kurir / truk gandeng NPC. Sapuan area di bawah dilewati kalau ada mobil pemain di dekat sini, jadi
-- yang ini dihapus satu per satu. Kendaraan buatan script (pemain, job, garasi) = "mission entity" dan tidak disentuh.
ROLEPLAY.EKSPEDISI = [[
  pony pony2 rumpo rumpo2 burrito burrito2 burrito3 burrito4 speedo speedo2 youga youga2 boxville boxville2 boxville3
  boxville4 mule mule2 mule3 benson pounder phantom packer hauler trailers trailers2 trailers3 trailerlogs tanker
  docktrailer trflat taxi
]]
function ROLEPLAY.sapuEkspedisi(x, y, z)
  ROLEPLAY.bufHapus = ROLEPLAY.bufHapus or native.alloc(4)
  local function benar(v) return v == true or (type(v) == "number" and v ~= 0) end
  local me = N.PLAYER_PED_ID()
  local punyaku = N.GET_VEHICLE_PED_IS_IN(me, true)
  for nama in ROLEPLAY.EKSPEDISI:gmatch("%S+") do
    local model = native.joaat(nama)
    N.SET_VEHICLE_MODEL_IS_SUPPRESSED(model, true)
    local v = N.GET_CLOSEST_VEHICLE(x, y, z, 250.0, model, 127)
    if v and v ~= 0 and v ~= punyaku and benar(N.DOES_ENTITY_EXIST(v)) and not benar(N.IS_ENTITY_A_MISSION_ENTITY(v))
       and not (DUNIA and DUNIA.tercatat and DUNIA.tercatat(v)) then
      local sopir = N.GET_PED_IN_VEHICLE_SEAT(v, -1)
      local adaSopir = sopir and sopir ~= 0
      if not (adaSopir and (benar(N.IS_PED_A_PLAYER(sopir)) or benar(N.IS_ENTITY_A_MISSION_ENTITY(sopir)))) then
        local hapus = { { v, N.DELETE_VEHICLE } }
        if adaSopir then table.insert(hapus, 1, { sopir, N.DELETE_PED }) end
        for _, e in ipairs(hapus) do
            N.SET_ENTITY_AS_MISSION_ENTITY(e[1], true, true)
            native.poke(ROLEPLAY.bufHapus, "i32", e[1])
            e[2](ROLEPLAY.bufHapus)
        end
      end
    end
  end
end

-- kendaraan yang tidak boleh disapu: pribadi & dinas tercatat, mobil terakhirku, salinan milik pemain lain
function ROLEPLAY.kendaraanDijaga()
  local t = {}
  for _, m in ipairs((DUNIA and DUNIA.semua and DUNIA.semua()) or {}) do t[m[1]] = true end
  for _, k in ipairs(ROLEPLAY.parkir or {}) do t[k.veh] = true end
  for _, m in ipairs((ROLEPLAY.mobilTeman and ROLEPLAY.mobilTeman()) or {}) do t[m[2]] = true end
  if ROLEPLAY.mobilKu then t[ROLEPLAY.mobilKu.e] = true end
  return t
end

-- Sapuan satu per satu untuk NPC yang lolos dari CLEAR_AREA: pejalan kaki, dan kendaraan yang disetir NPC (termasuk
-- taksi). Ped / kendaraan buatan script (pemain lain, petugas toko, medis, job) = "mission entity" dan tidak disentuh.
function ROLEPLAY.sapuNpc()
  local MAKS = 64
  local function benar(v) return v == true or (type(v) == "number" and v ~= 0) end
  local function npc(p)
    return p and p ~= 0 and benar(N.DOES_ENTITY_EXIST(p))
       and not benar(N.IS_PED_A_PLAYER(p)) and not benar(N.IS_ENTITY_A_MISSION_ENTITY(p))
  end
  local function hapus(fn, e)
    N.SET_ENTITY_AS_MISSION_ENTITY(e, true, true)
    native.poke(ROLEPLAY.bufHapus, "i32", e)
    fn(ROLEPLAY.bufHapus)
  end
  -- format daftar native: [0] = kapasitas, lalu satu handle tiap 8 byte mulai offset 8
  local function daftar(fn, ...)
    for i = 0, MAKS * 2 + 1 do native.poke(ROLEPLAY.bufDaftar, "i32", 0, i * 4) end
    native.poke(ROLEPLAY.bufDaftar, "i32", MAKS)
    local n = math.min(math.tointeger(fn(...)) or 0, MAKS)
    local t = {}
    for i = 1, n do t[#t + 1] = native.peek(ROLEPLAY.bufDaftar, "i32", i * 8) end
    return t
  end
  ROLEPLAY.bufHapus = ROLEPLAY.bufHapus or native.alloc(4)
  ROLEPLAY.bufDaftar = ROLEPLAY.bufDaftar or native.alloc((MAKS * 2 + 2) * 4)
  local me = N.PLAYER_PED_ID()
  local punyaku = N.GET_VEHICLE_PED_IS_IN(me, true)
  local dipakai = ROLEPLAY.kendaraanDijaga()
  -- semua kendaraan yang bukan buatan plugin dihapus: terparkir maupun disetir NPC, termasuk kendaraan skrip bawaan
  -- game (mission entity). Aman: buatan plugin, mobil pribadi tercatat, mobilku, dan yang berisi pemain.
  local function berisiPemain(v)
    for kursi = -1, 6 do
      local p = N.GET_PED_IN_VEHICLE_SEAT(v, kursi)
      if p and p ~= 0 and benar(N.IS_PED_A_PLAYER(p)) then return true end
    end
    return false
  end
  for _, v in ipairs(daftar(N.GET_PED_NEARBY_VEHICLES, me, ROLEPLAY.bufDaftar)) do
    if v and v ~= 0 and v ~= punyaku and not dipakai[v] and benar(N.DOES_ENTITY_EXIST(v))
       and KENDARAAN_PLUGIN[v] ~= N.GET_ENTITY_MODEL(v) and not (DUNIA and DUNIA.tercatat and DUNIA.tercatat(v))
       and not berisiPemain(v) then
      for kursi = -1, 6 do
        local p = N.GET_PED_IN_VEHICLE_SEAT(v, kursi)
        if p and p ~= 0 and p ~= me then hapus(N.DELETE_PED, p) end
      end
      hapus(N.DELETE_VEHICLE, v)
    end
  end
  for _, p in ipairs(daftar(N.GET_PED_NEARBY_PEDS, me, ROLEPLAY.bufDaftar, -1)) do
    if p ~= me and npc(p) then hapus(N.DELETE_PED, p) end
  end
end

-- helikopter bawaan game (mis. heli terjun payung di pelabuhan). Heli itu "mission entity", jadi tidak kena sapuan lain.
-- Yang tidak disentuh: buatan plugin (job, garasi, admin, pemain lain), mobil pribadi tercatat, dan yang berisi pemain.
function ROLEPLAY.sapuHeli()
  local function benar(v) return v == true or (type(v) == "number" and v ~= 0) end
  ROLEPLAY.bufHapus = ROLEPLAY.bufHapus or native.alloc(4)
  local function hapus(fn, e)
    N.SET_ENTITY_AS_MISSION_ENTITY(e, true, true)
    native.poke(ROLEPLAY.bufHapus, "i32", e)
    fn(ROLEPLAY.bufHapus)
  end
  local me = N.PLAYER_PED_ID()
  local punyaku = N.GET_VEHICLE_PED_IS_IN(me, true)
  local x, y, z = N.GET_ENTITY_COORDS(me, true)
  local dipakai = ROLEPLAY.kendaraanDijaga()
  for nama in ([[frogger frogger2 maverick buzzard buzzard2 swift swift2 supervolito supervolito2 volatus polmav]]):gmatch("%S+") do
    local model = native.joaat(nama)
    for _, flag in ipairs({ 127, 16384 }) do          -- 16384: pencarian yang ikut menemukan helikopter
      local v = N.GET_CLOSEST_VEHICLE(x, y, z, 300.0, model, flag)
      if v and v ~= 0 and v ~= punyaku and not dipakai[v] and benar(N.DOES_ENTITY_EXIST(v))
         and KENDARAAN_PLUGIN[v] ~= N.GET_ENTITY_MODEL(v) and not (DUNIA and DUNIA.tercatat and DUNIA.tercatat(v)) then
        local pilot = N.GET_PED_IN_VEHICLE_SEAT(v, -1)
        local adaPilot = pilot and pilot ~= 0
        if not (adaPilot and benar(N.IS_PED_A_PLAYER(pilot))) then
          if adaPilot then hapus(N.DELETE_PED, pilot) end
          hapus(N.DELETE_VEHICLE, v)
        end
      end
    end
  end
end

ROLEPLAY.tTahan = -100000
local function emptyFrame()
  N.SET_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME(0.0)
  N.SET_RANDOM_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME(0.0)
  N.SET_PARKED_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME(0.0)
  N.SET_PED_DENSITY_MULTIPLIER_THIS_FRAME(0.0)
  N.SET_SCENARIO_PED_DENSITY_MULTIPLIER_THIS_FRAME(0.0, 0.0)
  -- pengganda kepadatan hanya mencegah NPC BARU; mobil yang sudah terlanjur muncul (area baru yang
  -- ter-stream saat kamu berpindah) harus dihapus. Sapu sekitar pemain tiap 2 detik.
  local t = GetGameTimer()
  if t - ROLEPLAY.tTahan >= 10000 then ROLEPLAY.tTahan = t; ROLEPLAY.aturNpcBesar(true) end   -- diulang: game bisa menyetel ulang
  if t - (ROLEPLAY.tNpc or -100000) >= 500 then
    ROLEPLAY.tNpc = t
    local ok, e = pcall(ROLEPLAY.sapuNpc)
    if not ok and type(log) == "function" then pcall(log, "roleplay: sapuNpc error: " .. tostring(e)) end
    local okH, eH = pcall(ROLEPLAY.sapuHeli)
    if not okH and type(log) == "function" then pcall(log, "roleplay: sapuHeli error: " .. tostring(eH)) end
  end
  if t - lastBersih >= 2000 then
    lastBersih = t
    local x, y, z = N.GET_ENTITY_COORDS(N.PLAYER_PED_ID(), true)
    -- JANGAN menyapu kalau ada mobil pribadi di dekat sini: sapuan ini ikut menghapus mobil yang ditinggal pemiliknya
    -- (inilah yang membuat mobil "hilang sendiri" begitu pemain turun). Lalu lintas NPC tetap nol lewat pengganda
    -- kepadatan di atas, jadi sapuan hanya cadangan.
    -- kendaraan dinas (job) juga dilindungi: kalau tidak, dia hilang begitu pemain turun
    local dinasDekat = false
    if JOB and JOB.kendaraanDinas then
      for _, v in ipairs(JOB.kendaraanDinas()) do
        local vx, vy, vz = N.GET_ENTITY_COORDS(v, true)
        if vx and math.sqrt((vx - x) ^ 2 + (vy - y) ^ 2 + (vz - z) ^ 2) < 275.0 then dinasDekat = true; break end
      end
    end
    if not dinasDekat and not (DUNIA and DUNIA.adaDekat and DUNIA.adaDekat(x, y, z, 275.0)) then
      N.CLEAR_AREA_OF_VEHICLES(x, y, z, 250.0, false, false, false, false, false, false)
    end
    N.CLEAR_AREA_OF_PEDS(x, y, z, 250.0, 1)
    local okE, eE = pcall(ROLEPLAY.sapuEkspedisi, x, y, z)
    if not okE and type(log) == "function" then pcall(log, "roleplay: sapuEkspedisi error: " .. tostring(eE)) end
  end
end

local function emptyOnce()
  local x, y, z = N.GET_ENTITY_COORDS(N.PLAYER_PED_ID(), true)
  N.SET_GARBAGE_TRUCKS(false)
  N.SET_RANDOM_BOATS(false)
  N.SET_RANDOM_TRAINS(false)
  N.SET_CREATE_RANDOM_COPS(false)
  N.SET_ALL_VEHICLE_GENERATORS_ACTIVE(false)      -- mobil parkir dari generator
  N.SET_ALL_LOW_PRIORITY_VEHICLE_GENERATORS_ACTIVE(false)
  N.SET_NUMBER_OF_PARKED_VEHICLES(0)
  N.SET_VEHICLE_POPULATION_BUDGET(0)
  N.SET_PED_POPULATION_BUDGET(0)
  N.DELETE_ALL_TRAINS()
  N.CLEAR_AREA_OF_VEHICLES(x, y, z, 1000.0, false, false, false, false, false, false)
  N.CLEAR_AREA_OF_PEDS(x, y, z, 1000.0, 1)
end

---------------------------------------------------------------- kirim
local function sendState()
  local me = N.PLAYER_PED_ID()
  -- memilih kendaraan di dealer: mobil contoh tidak dikirim, dan posisi dikirim jauh di bawah tanah (di luar jarak
  -- lihat relay) supaya pemain lain tidak melihat aku maupun mobil contohnya
  if VEHICLESHOP and VEHICLESHOP.diShowroom and VEHICLESHOP.diShowroom() then
    local x, y, z = N.GET_ENTITY_COORDS(me, true)
    native.udp_send(string.pack(FMT, MAGIC .. "S", N.GET_ENTITY_MODEL(me),
      x, y, z - 600.0, 0.0, 0.0, 0.0, 0.0, 0, 0.0, 0.0, 0.0))
    return
  end
  local ent, vm, rx, ry, rz = me, 0, 0.0, 0.0, 0.0
  if N.IS_PED_IN_ANY_VEHICLE(me, false) then
    local v = N.GET_VEHICLE_PED_IS_IN(me, false)
    if N.GET_PED_IN_VEHICLE_SEAT(v, -1) == me then     -- hanya pengemudi yang mengirim mobil
      ent, vm = v, N.GET_ENTITY_MODEL(v)
      rx, ry, rz = N.GET_ENTITY_ROTATION(v, 2)
    end
  end
  ROLEPLAY.pantauMobilKu(me)
  -- penumpang: tanda PENUMPANG + nomor kursi (kursi + 1 di kolom rx) supaya pemain lain mendudukkanku di kursi yang sama
  if vm == 0 and N.IS_PED_IN_ANY_VEHICLE(me, false) then
    local v = N.GET_VEHICLE_PED_IS_IN(me, false)
    local sopir = N.GET_PED_IN_VEHICLE_SEAT(v, -1)
    if sopir ~= me then
      local dikenal = ROLEPLAY.mobilKu ~= nil and ROLEPLAY.mobilKu.e == v
      for _, k in ipairs(ROLEPLAY.parkir) do dikenal = dikenal or k.veh == v end
      for _, m in ipairs((DUNIA and DUNIA.semua and DUNIA.semua()) or {}) do dikenal = dikenal or m[1] == v end   -- mobil parkir bersama
      for _, P in pairs(pemain) do dikenal = dikenal or (exists(P.veh) and v == P.veh) or (exists(P.ped) and sopir == P.ped) end
      if dikenal then
        vm = PENUMPANG
        for k = 0, (N.GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS(v) or 0) - 1 do
          if N.GET_PED_IN_VEHICLE_SEAT(v, k) == me then rx = k + 1.0; break end
        end
      end
    end
  end
  local x, y, z    = N.GET_ENTITY_COORDS(ent, true)
  local vx, vy, vz = N.GET_ENTITY_VELOCITY(ent)
  native.udp_send(string.pack(FMT, MAGIC .. "S", N.GET_ENTITY_MODEL(me),
    x, y, z, N.GET_ENTITY_HEADING(ent), vx, vy, vz, vm, rx, ry, rz))
end

-- tembakan: tiap peluru keluar dari senjataku, kirim senjata + titik bidik (garis kamera 100 m) ke relay (paket "h"),
-- supaya pemain lain melihat ped tiruanku menembak (suara, peluru, asap) dan bukan diam saja.
-- PUKULAN: tiap ayunan langsung dikirim (dicek tiap frame) beserta ID lawan yang kupukul. Di layar pemain lain, ped tiruanku
-- BENAR-BENAR berkelahi dengan lawan itu lewat sistem melee game (TASK_PUT_PED_DIRECTLY_INTO_MELEE), bukan memutar animasi.
-- Damage pukulan tetap hanya lewat paket "d" (pvp.lua); pukulan ped tiruan sendiri dinolkan (SET_AI_MELEE_WEAPON_DAMAGE_MODIFIER),
-- jadi tidak ada damage ganda dan pukulan antar ped tiruan tidak terhitung sebagai damage dariku.
local TB = { TEMBAK_JEDA_MS = 25, BIDIK_JEDA_MS = 100, BIDIK_HILANG_MS = 450, PUKUL_JEDA_MS = 150, TEMBAK_BASI_MS = 400, lastTembak = 0, lastPukul = 0,
  PUKUL_NYATA = true,         -- true = berkelahi sungguhan (melee game); false = kembali ke animasi pukulan lama (ANIM_PUKUL)
  PUKUL_JENDELA_MS = 1100,    -- ped tiruan terus berkelahi selama masih ada ayunan baru dalam waktu ini, lalu berhenti
  PUKUL_JANGKAU = 2.6,        -- meter: lawan di depan penyerang sedekat ini dianggap sedang dipukul
  PUKUL_UDARA_ANIMASI = true, -- memukul udara (tidak ada lawan): true = tampilkan animasi pukulan, false = tidak tampil apa-apa
  TANPA_SENJATA = 0xA2719263, -- WEAPON_UNARMED
  dmgNol = false,
  ANIM_PUKUL = { "melee@unarmed@streamed_core", "heavy_punch_a", "heavy_punch_b" } }   -- cadangan: { dict, anim1, anim2 ... } bergantian
function TB.benar(v) return v == true or (type(v) == "number" and v ~= 0) end
-- ID pemain yang sedang kupukul: target melee dari game kalau dia ped tiruan, kalau tidak ped tiruan terdekat di depanku
function TB.lawanKu(me)
  local t = N.GET_MELEE_TARGET_FOR_PED(me)
  if t and t ~= 0 and exists(t) then
    for id, P in pairs(pemain) do if P.ped == t then return id end end
  end
  local mx, my, mz = N.GET_ENTITY_COORDS(me, true)
  local h = math.rad(N.GET_ENTITY_HEADING(me))
  local fx, fy = -math.sin(h), math.cos(h)
  local terbaik, hasil = TB.PUKUL_JANGKAU, nil
  for id, P in pairs(pemain) do
    if P.ped and exists(P.ped) then
      local x, y, z = N.GET_ENTITY_COORDS(P.ped, true)
      local dx, dy = x - mx, y - my
      local d = math.sqrt(dx * dx + dy * dy)
      if d < terbaik and d > 0.01 and (dx * fx + dy * fy) / d > 0.3 and math.abs(z - mz) < 2.0 then terbaik, hasil = d, id end
    end
  end
  return hasil
end

-- titik yang dibidik: 100 m di garis kamera
function TB.titikBidik()
  local cx, cy, cz = N.GET_GAMEPLAY_CAM_COORD()
  local rx, _, rz = N.GET_GAMEPLAY_CAM_ROT(2)
  local a, b = math.rad(rx), math.rad(rz)
  local c = math.abs(math.cos(a))
  return cx + (-math.sin(b) * c) * 100.0, cy + (math.cos(b) * c) * 100.0, cz + math.sin(a) * 100.0
end

function TB.kirim(now)
  if not idPemain then return end
  local me = N.PLAYER_PED_ID()
  local pukul = false
  if now - TB.lastTembak < TB.TEMBAK_JEDA_MS then return end
  if not TB.benar(N.IS_PED_SHOOTING(me)) then
    -- sedang membidik (belum menembak): kirim arah bidik (" a") supaya ped tiruanku sudah mengangkat senjata duluan
    if TB.benar(N.IS_PLAYER_FREE_AIMING(N.PLAYER_ID())) then
      local w = N.GET_SELECTED_PED_WEAPON(me)
      if (w & 0xFFFFFFFF) ~= TB.TANPA_SENJATA then
        if now - (TB.lastBidik or 0) >= TB.BIDIK_JEDA_MS then
          TB.lastBidik = now
          local tx, ty, tz = TB.titikBidik()
          native.udp_send(string.format("%sh%s %d %.1f %.1f %.1f a", MAGIC, idPemain, w, tx, ty, tz))
        end
        return
      end
    end
    -- memukul / senjata jarak dekat: satu paket per ayunan (ditandai " m"), dikirim segera beserta ID lawan ("-" = tidak ada)
    if now - TB.lastPukul < TB.PUKUL_JEDA_MS or not TB.benar(N.IS_PED_PERFORMING_MELEE_ACTION(me)) then return end
    TB.lastPukul = now
    local w = N.GET_SELECTED_PED_WEAPON(me)
    local fx, fy, fz = N.GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS(me, 0.0, 1.5, 0.3)
    local okL, lawan = pcall(TB.lawanKu, me)
    native.udp_send(string.format("%sh%s %d %.1f %.1f %.1f m %s", MAGIC, idPemain, w, fx, fy, fz, (okL and lawan) or "-"))
    return
  end
  TB.lastTembak = now
  local w = N.GET_SELECTED_PED_WEAPON(me)
  local tx, ty, tz = TB.titikBidik()
  native.udp_send(string.format("%sh%s %d %.1f %.1f %.1f", MAGIC, idPemain, w, tx, ty, tz))
end

---------------------------------------------------------------- terima
-- daftar panjang dari relay datang dalam beberapa paket "@nomor/total\n<baris>"; gabungkan, kembalikan teks utuh
-- setelah semua potongan masuk (nil kalau belum lengkap atau ada yang hilang)
local function kumpulPotong(huruf, isi)
  local i, t, badan = isi:match("^@(%d+)/(%d+)\n?(.*)$")
  if not i then return isi end                         -- format lama: utuh
  i, t = tonumber(i), tonumber(t)
  if i == 1 or not akum[huruf] then akum[huruf] = {} end
  local a = akum[huruf]
  a[#a + 1] = badan
  if i < t then return nil end
  akum[huruf] = nil
  if #a ~= t then return nil end                       -- ada potongan hilang: tunggu pengiriman berikutnya
  return table.concat(a, "\n")
end

local function receive(now, maxPkt)
  for _ = 1, maxPkt or 32 do
    local d = native.udp_recv()
    if not d then return end
    if d:sub(1, 6) == MAGIC then lastServer = now end   -- balasan apa pun = server hidup
    -- ping server: selisih kirim "L" sampai balasan pertama yang bukan posisi teman
    if pingKirim and (d:sub(1, 7) == MAGIC .. "D" or d:sub(1, 7) == MAGIC .. "N") then   -- balasan "L"
      pingMs = now - pingKirim; pingKirim = nil
      if pingMs <= ROLEPLAY.BATAS_PING then
        ROLEPLAY.pingBurukSejak = nil                 -- satu ping bagus = hitungan diulang
      else
        ROLEPLAY.pingBurukSejak = ROLEPLAY.pingBurukSejak or now
        if now - ROLEPLAY.pingBurukSejak >= ROLEPLAY.LAMA_PING then ROLEPLAY.pingTinggi = true end
      end
    end
    local jenis = d:sub(1, 7)
    if jenis == MAGIC .. "g" and MODIF then pcall(MODIF.terima, d:sub(8)) end   -- modif.lua
    if jenis == MAGIC .. "A" then ROLEPLAY.admin = d:sub(8, 8) == "1" end      -- dari server.cfg
    if jenis == MAGIC .. "w" and SINKRON_DUNIA and SINKRON_DUNIA.terima then SINKRON_DUNIA.terima(d:sub(8)) end   -- jam + cuaca dari server (sinkron_dunia.lua)
    if jenis == MAGIC .. "j" and SINKRON_DUNIA and SINKRON_DUNIA.terimaJam then SINKRON_DUNIA.terimaJam(d:sub(8)) end   -- jam nyata WIB
    if jenis == MAGIC .. "r" and RADIO then RADIO.terima(d:sub(8)) end   -- radio.lua
    if jenis == MAGIC .. "z" and BOOMBOX then BOOMBOX.terima(d:sub(8)) end   -- boombox.lua
    if jenis == MAGIC .. "Q" then
      dikick = true
      if d:sub(8) == "badai" then ROLEPLAY.badai = true end      -- Mode Badai: hanya admin yang bisa masuk
      if d:sub(8) == "putus" then ROLEPLAY.putus = true end       -- relay memutus karena paket tidak sampai
      if d:sub(8) == "mati" then ROLEPLAY.relayMati = true end      -- relay dimatikan, bukan kick
    end
    if jenis == MAGIC .. "E" and d:sub(8, 8) == "0" then dikick = true; ROLEPLAY.buildLama = d:sub(10) end   -- server mewajibkan build lebih baru
    if jenis == MAGIC .. "Y" then lepasPemain(d:sub(8)) end         -- server: pemain itu keluar / di luar jangkauan
    -- paket H polos (server penuh) sengaja tidak menampilkan notif; paket H berisi = data ponsel (ditangani di bawah)
    if jenis == MAGIC .. "V" then                                   -- tampilan karakter pemain lain
      local id, raw = d:sub(8):match("^(%x+) (.*)$")
      if id then ambilPemain(id).skinRaw = raw end
    end
    if jenis == MAGIC .. "G" then                                   -- status gerak pemain lain (pincang / angkat tangan / menunjuk)
      local id, raw = d:sub(8):match("^(%x+) (.*)$")
      if id then ambilPemain(id).gerakRaw = raw end
    end
    local isiDaftar = (jenis == MAGIC .. "B" or jenis == MAGIC .. "P") and kumpulPotong(jenis:sub(7), d:sub(8)) or nil
    if jenis == MAGIC .. "P" and isiDaftar then
      local baru = {}
      for baris in isiDaftar:gmatch("[^\n]+") do
        local id, nama, x, y, z, no = baris:match("^(%x+)|([^|]*)|(%-?[%d%.]+)|(%-?[%d%.]+)|(%-?[%d%.]+)|?(%d*)$")
        if id and tonumber(x) and tonumber(y) and tonumber(z) then
          baru[#baru + 1] = { id = id, nama = nama ~= "" and nama or "Warga", x = tonumber(x), y = tonumber(y), z = tonumber(z), no = tonumber(no) }
        end
      end
      daftarPemain, versiDaftar = baru, versiDaftar + 1
    end
    if jenis == MAGIC .. "B" and isiDaftar then
      local baru = {}
      for baris in isiDaftar:gmatch("[^\n]+") do
        local sendiri = baris:match("^#(%d+)$")
        if sendiri then nomorSaya = tonumber(sendiri) end
        local id, nama, job, duty, ping, no = baris:match("^(%x+)|([^|]*)|(%d+)|([01])|(%-?%d+)|?(%d*)$")
        if id then
          baru[#baru + 1] = { id = id, nama = nama ~= "" and nama or "Warga", job = tonumber(job), duty = duty == "1",
                              ping = tonumber(ping) >= 0 and tonumber(ping) or nil, no = tonumber(no) }
        end
      end
      papanPemain, versiPapan = baru, versiPapan + 1
    end
    if jenis == MAGIC .. "k" then                                   -- kondisi mobil pemain lain (mesin, bodi, tangki): asap / rusak ikut terlihat
      local id, e, b, t, ban = d:sub(8):match("^(%x+) (%d+) (%d+) (%d+) ?(%d*)$")
      if id then ambilPemain(id).kond = { e = tonumber(e) + 0.0, b = tonumber(b) + 0.0, t = tonumber(t) + 0.0, ban = math.tointeger(tonumber(ban)) or 0 } end
    end
    if jenis == MAGIC .. "t" then                                   -- tato pemain lain: "<id> <nomor,nomor,...>" atau "<id> -"
      local id, raw = d:sub(8):match("^(%x+) (.*)$")
      if id then ambilPemain(id).tatoRaw = raw end
    end
    if jenis == MAGIC .. "h" then                                   -- pemain lain menembak / memukul: "<id> <senjata> <x> <y> <z>"
      -- tembakan: "<id> <senjata> <x> <y> <z>"; pukulan: "<id> <senjata> <x> <y> <z> m <id lawan|->"
      local id, w, tx, ty, tz, pk, lw = d:sub(8):match("^(%x+) (%-?%d+) (%-?[%d%.]+) (%-?[%d%.]+) (%-?[%d%.]+)( ?m?) ?(%S*)$")
      local ai, aw, ax, ay, az = d:sub(8):match("^(%x+) (%-?%d+) (%-?[%d%.]+) (%-?[%d%.]+) (%-?[%d%.]+) a$")
      if ai and tonumber(ax) and tonumber(ay) and tonumber(az) then
        TB.bidik(ambilPemain(ai), now, math.tointeger(tonumber(aw)), tonumber(ax), tonumber(ay), tonumber(az))
      elseif id and tonumber(tx) and tonumber(ty) and tonumber(tz) and pk == "" then
        local P = ambilPemain(id)
        TB.bidik(P, now, math.tointeger(tonumber(w)), tonumber(tx), tonumber(ty), tonumber(tz))
        P.peluru = P.peluru or {}                      -- antrean: beberapa peluru dalam satu frame tidak saling menimpa
        if #P.peluru < 4 then P.peluru[#P.peluru + 1] = { x = tonumber(tx), y = tonumber(ty), z = tonumber(tz), at = now } end
      elseif id and tonumber(tx) and tonumber(ty) and tonumber(tz) then
        ambilPemain(id).tembak = { w = math.tointeger(tonumber(w)), x = tonumber(tx), y = tonumber(ty), z = tonumber(tz), at = now,
                                   pukul = pk ~= "", lawan = (lw ~= "" and lw ~= "-") and lw or nil }
      end
    end
    if jenis == MAGIC .. "d" and PVP and PVP.terima then            -- aku kena damage dari pemain lain
      local atk, jn, a, b, c = d:sub(8):match("^(%x+) ([pvt]) (%d+) (%d+) (%d+)$")
      if atk then
        local ok, e = pcall(PVP.terima, atk, jn, tonumber(a), tonumber(b), tonumber(c))
        if not ok then log("roleplay: PVP.terima error: " .. tostring(e)) end
      end
    end
    if jenis == MAGIC .. "U" then                                   -- snapshot mobil pribadi di sekitar (mobil_dunia.lua)
      local isiMobil = kumpulPotong("U", d:sub(8))
      if isiMobil and DUNIA and DUNIA.snapshot then
        local ok, e = pcall(DUNIA.snapshot, isiMobil)
        if not ok then log("roleplay: DUNIA.snapshot error: " .. tostring(e)) end
      end
    end
    if jenis == MAGIC .. "m" and MOTEL and MOTEL.daftar then            -- motel.lua: daftar kamar
      local isiMotel = kumpulPotong("m", d:sub(8))
      if isiMotel then pcall(MOTEL.daftar, isiMotel) end
    end
    if jenis == MAGIC .. "p" and RUMAH and RUMAH.daftar then            -- rumah.lua: kepemilikan rumah
      local isiRumah = kumpulPotong("p", d:sub(8))
      if isiRumah then pcall(RUMAH.daftar, isiRumah) end
    end
    if jenis == MAGIC .. "n" and MOTEL and MOTEL.hasil then pcall(MOTEL.hasil, d:sub(8)) end   -- motel.lua: hasil sewa
    if jenis == MAGIC .. "b" and INVENTORY and INVENTORY.bagasiPaket then            -- bagasi kendaraan: balasan / dorongan dari relay
      local ok, e = pcall(INVENTORY.bagasiPaket, d:sub(8))
      if not ok then log("roleplay: INVENTORY.bagasiPaket error: " .. tostring(e)) end
    end
    if jenis == MAGIC .. "o" and JATUHAN and JATUHAN.paket then            -- jatuhan.lua: barang di tanah
      local ok, e = pcall(JATUHAN.paket, d:sub(8))
      if not ok then log("roleplay: JATUHAN.paket error: " .. tostring(e)) end
    end
    if jenis == MAGIC .. "H" and PHONE and PHONE.terima then          -- ponsel (phone.lua): sinkron data, SMS, telepon
      local isiH = kumpulPotong("H", d:sub(8))
      if isiH then
        local okH, eH = pcall(PHONE.terima, isiH)
        if not okH then log("roleplay: PHONE.terima error: " .. tostring(eH)) end
      end
    end
    if jenis == MAGIC .. "i" and MDT then pcall(MDT.terima, d:sub(8)) end   -- mdt.lua: halaman tablet polisi
    if jenis == MAGIC .. "K" and BLACKJACK then BLACKJACK.terima(d:sub(8)) end
    if jenis == MAGIC .. "C" and ROLEPLAY.perintah then ROLEPLAY.perintah(d:sub(8)) end
    if jenis == MAGIC .. "T" and OBROLAN and OBROLAN.terima then OBROLAN.terima(d:sub(8)) end   -- bisik / iklan dari pemain lain
    if jenis == MAGIC .. "a" and OBROLAN and OBROLAN.terimaAdmin then OBROLAN.terimaAdmin(d:sub(8)) end   -- pesan admin / balasan
    if jenis == MAGIC .. "J" and JOB and JOB.pesan then             -- pesan job: "<id pengirim> <pesan>"
      local dari, isi = d:sub(8):match("^(%x+) (.*)$")
      if dari then
        balasKe = dari                                              -- balasan otomatis ke pengirimnya
        local ok, e = pcall(JOB.pesan, isi, dari)
        balasKe = nil
        if not ok then log("roleplay: JOB.pesan error: " .. tostring(e)) end
      end
    end
    if jenis == MAGIC .. "s" and JOB and JOB.terimaSociety then              -- society: balasan / dorongan dari relay
      local okS, eS = pcall(JOB.terimaSociety, d:sub(8))
      if not okS then log("roleplay: JOB.terimaSociety error: " .. tostring(eS)) end
    end
    if jenis == MAGIC .. "R" and RESOURCE and RESOURCE.paket then RESOURCE.paket(d:sub(8)) end   -- potongan resource server
    if jenis == MAGIC .. "f" and UNDUH_DLC and UNDUH_DLC.paket then UNDUH_DLC.paket(d:sub(8)) end   -- potongan file DLC dari server
    if #d == SIZE_IN and d:sub(1, 7) == MAGIC .. "S" then
      local _, id, m, x, y, z, h, vx, vy, vz, vm, rx, ry, rz = string.unpack(FMT_IN, d)
      local P = ambilPemain(id)
      if not P.remote then log("roleplay: pemain terlihat " .. id) end
      P.remote = { id=id, model=m, x=x, y=y, z=z, h=h, vx=vx, vy=vy, vz=vz, veh=vm, rx=rx, ry=ry, rz=rz, at=now }
      P.lastRecv, P.pergi = now, nil
    end
  end
end

---------------------------------------------------------------- karakter roleplay
local MODEL_PRIA   = native.joaat("mp_m_freemode_01")
local MODEL_WANITA = native.joaat("mp_f_freemode_01")
local BANDARA = { x = -1037.7, y = -2737.8, z = 20.17, h = 328.0 }   -- depan terminal LSIA

local function signed(h) return h >= 0x80000000 and h - 0x100000000 or h end

-- ped freemode wajib diberi head blend, kalau tidak wajahnya rusak
local function dressFreemode(p, model)
  N.SET_PED_DEFAULT_COMPONENT_VARIATION(p)
  if signed(model & 0xFFFFFFFF) == signed(MODEL_PRIA) then
    N.SET_PED_HEAD_BLEND_DATA(p, 0, 0, 0, 0, 0, 0, 0.0, 0.0, 0.0, false)
  elseif signed(model & 0xFFFFFFFF) == signed(MODEL_WANITA) then
    N.SET_PED_HEAD_BLEND_DATA(p, 21, 21, 0, 21, 21, 0, 0.0, 0.0, 0.0, false)
  end
end

---------------------------------------------------------------- tampilkan teman
-- Kecepatan asli (m/s) -> rasio gerak (MoveBlendRatio: 1 jalan, 2 lari, 3 sprint), diinterpolasi linear di antara titik-titik ini,
-- bukan lagi tiga tingkat. Kalau kaki ped tiruan terlihat meluncur / terlalu cepat, geser angka kecepatan di sini (kolom pertama).
local GH = {}                  -- satu tabel saja supaya tidak menambah variabel lokal (batas Lua 200 per file)
GH.RASIO_TABEL = { { 0.0, 0.0 }, { 0.3, 0.5 }, { 1.8, 1.0 }, { 3.8, 2.0 }, { 6.2, 3.0 } }
GH.RASIO_HALUS_MS = 120.0       -- konstanta waktu penghalusan rasio (makin kecil makin cepat menyusul)
GH.RATE_MIN, GH.RATE_MAX = 0.80, 1.35   -- batas SET_PED_MOVE_RATE_OVERRIDE (percepat / perlambat putaran animasi)

function GH.rasioDari(v)
  local t = GH.RASIO_TABEL
  if v <= t[1][1] then return t[1][2] end
  for i = 2, #t do
    if v <= t[i][1] then
      local a, b = t[i - 1], t[i]
      return a[2] + (b[2] - a[2]) * (v - a[1]) / (b[1] - a[1])
    end
  end
  return t[#t][2]
end

function GH.kecepatanDari(rasio)          -- kebalikan rasioDari: kecepatan yang "dimaksud" animasi pada rasio ini
  local t = GH.RASIO_TABEL
  if rasio <= t[1][2] then return t[1][1] end
  for i = 2, #t do
    if rasio <= t[i][2] then
      local a, b = t[i - 1], t[i]
      return a[1] + (b[1] - a[1]) * (rasio - a[2]) / (b[2] - a[2])
    end
  end
  return t[#t][1]
end

function GH.geserKe(ped, tx, ty, tz, k)   -- dekatkan ped ke target sebesar k (0..1), tanpa membersihkan task
  local x, y, z = N.GET_ENTITY_COORDS(ped, true)
  N.SET_ENTITY_COORDS_NO_OFFSET(ped, x + (tx - x) * k, y + (ty - y) * k, z + (tz - z) * k, false, false, false)
end

-- Haluskan posisi & putaran pemain lain: paket datang tidak rata (ping naik-turun), jadi target tidak boleh
-- langsung lompat ke paket terbaru. Tiap frame target meluncur searah kecepatannya, lalu selisihnya dikejar pelan.
function ROLEPLAY.haluskan(now, P, r, tx, ty, tz)
  local s = P.halus
  local laju = math.sqrt(r.vx * r.vx + r.vy * r.vy + r.vz * r.vz)
  local dt = s and (now - s.at) / 1000.0 or 0.0
  if not s or dt > 0.5 or s.veh ~= r.veh or dist(s.x, s.y, s.z, tx, ty, tz) > 8.0 + laju * 0.4 then
    s = { x = tx, y = ty, z = tz, rx = r.rx, ry = r.ry, rz = r.rz }   -- baru / teleport: langsung
    P.halus = s
  else
    local a = 1.0 - math.exp(-dt * 8.0)
    local age = math.min(now - r.at, 250) / 1000.0
    local maju = age < 0.25 and dt or 0.0                             -- paket telat: berhenti memperkirakan
    local x, y, z = s.x + r.vx * maju, s.y + r.vy * maju, s.z + r.vz * maju
    s.x, s.y, s.z = x + (tx - x) * a, y + (ty - y) * a, z + (tz - z) * a
    local function sudut(dari, ke) return dari + ((ke - dari + 180.0) % 360.0 - 180.0) * (1.0 - math.exp(-dt * 14.0)) end
    if r.veh ~= 0 then s.rx, s.ry, s.rz = sudut(s.rx, r.rx), sudut(s.ry, r.ry), sudut(s.rz, r.rz) end
  end
  s.at, s.veh = now, r.veh
  return s.x, s.y, s.z, s, laju
end

-- admin "Tidak terlihat": sembunyikan ped tiruannya (dan mobil yang dia setir) di layarku
function ROLEPLAY.terapkanGaib(now, P)
  local gaib = P.gaibSampai ~= nil and now < P.gaibSampai
  if not gaib and not P.disembunyikan then return end
  local baru = {}
  if gaib then
    for _, e in pairs({ P.ped, P.veh }) do
      if exists(e) then N.SET_ENTITY_VISIBLE(e, false, false); baru[e] = true end
    end
  end
  for e in pairs(P.disembunyikan or {}) do              -- sudah turun / gaib dimatikan: tampilkan lagi
    if not baru[e] and exists(e) then N.SET_ENTITY_VISIBLE(e, true, false) end
  end
  P.disembunyikan = gaib and baru or nil
end

-- ped tiruan yang berbaring di kasur: tanpa tabrakan, dibekukan, tidak diberi task jalan (supaya tidak berdiri / jatuh)
function ROLEPLAY.rebah(now, P, r)
  local ped = P.ped
  local rebah = ped and P.rebah == ped and P.pedModel == r.model and exists(ped) and not N.IS_PED_IN_ANY_VEHICLE(ped, false)
  if not rebah then
    if P.rebahPed then
      if exists(P.rebahPed) then
        N.FREEZE_ENTITY_POSITION(P.rebahPed, false)
        N.SET_ENTITY_COLLISION(P.rebahPed, true, true)
      end
      P.rebahPed, P.lastTask = nil, 0
    end
    return false
  end
  local def = LUCKY_MENU.def("kasurrs")
  if P.rebahPed ~= ped then
    P.rebahPed, P.rebahCek, P.frozen = ped, now, false
    P.rasio, P.rasioAt = 0.0, nil
    if P.rateAktif then P.rateAktif, P.rate = false, nil; N.SET_PED_MOVE_RATE_OVERRIDE(ped, 1.0) end
    N.CLEAR_PED_TASKS_IMMEDIATELY(ped)
    N.SET_ENTITY_COLLISION(ped, false, false)
    N.FREEZE_ENTITY_POSITION(ped, true)
    LUCKY_MENU.mulai(ped, def)
  elseif now - P.rebahCek >= 300 then
    P.rebahCek = now
    local main = N.IS_ENTITY_PLAYING_ANIM(ped, def[1], def[2], 3)
    if not main or main == 0 then LUCKY_MENU.ulangi(ped, def) end
  end
  N.SET_ENTITY_COORDS_NO_OFFSET(ped, r.x, r.y, r.z, false, false, false)
  N.SET_ENTITY_HEADING(ped, r.h)
  return true
end

local function updateSatu(now, P, dekat)
  local r = P.remote
  if now - P.lastRecv > LOST_MS then
    temanKeluar(P.id)
    return
  end

  if ROLEPLAY.rebah(now, P, r) then return end

  -- pemain pause / buka map: kirimannya berhenti. Tahan dia di tempat, jangan hilang dan jangan meluncur.
  if now - P.lastRecv > FREEZE_MS then
    if not P.frozen then
      P.frozen = true
      if exists(P.veh) then
        N.SET_ENTITY_VELOCITY(P.veh, 0.0, 0.0, 0.0)
        N.FREEZE_ENTITY_POSITION(P.veh, true)
      elseif exists(P.ped) then
        N.CLEAR_PED_TASKS(P.ped)
        N.FREEZE_ENTITY_POSITION(P.ped, true)
      end
    end
    return
  elseif P.frozen then                        -- data masuk lagi: lepas
    P.frozen = false
    if exists(P.veh) then N.FREEZE_ENTITY_POSITION(P.veh, false) end
    if exists(P.ped) then N.FREEZE_ENTITY_POSITION(P.ped, false) end
  end

  -- perkirakan posisi sekarang dari kecepatan (maks 0,25 detik ke depan)
  local age = math.min(now - r.at, 250) / 1000.0
  local tx, ty, tz = r.x + r.vx*age, r.y + r.vy*age, r.z + r.vz*age

  if P.ped and (not exists(P.ped) or P.pedModel ~= r.model) then dropPed(P) end
  if not P.ped then
    if not loaded(r.model) then return end
    local p = N.CREATE_PED(26, r.model, tx, ty, tz, r.h, false, false)
    if not p or p == 0 then return end
    P.ped, P.pedModel = p, r.model
    if PVP and PVP.lindungiPed then PVP.lindungiPed(P.ped) else protect(P.ped) end     -- pvp.lua: bisa dilukai pemain lain
    N.SET_BLOCKING_OF_NON_TEMPORARY_EVENTS(P.ped, true)
    -- ped tiruan = pemain sungguhan: jangan menghindar / minggir seperti NPC saat didekati pemain lain
    N.SET_PED_STEERS_AROUND_PEDS(P.ped, false)
    N.SET_PED_STEERS_AROUND_OBJECTS(P.ped, false)
    N.SET_PED_STEERS_AROUND_VEHICLES(P.ped, false)
    N.SET_PED_PATH_AVOID_FIRE(P.ped, false)
    -- diam saja saat didekati / disenggol pemain lain: tanpa loncat menghindar, terdorong, gestur, atau animasi iseng NPC
    N.SET_PED_CAN_EVASIVE_DIVE(P.ped, false)
    N.SET_PED_CAN_RAGDOLL_FROM_PLAYER_IMPACT(P.ped, false)
    N.SET_PED_CAN_PLAY_AMBIENT_ANIMS(P.ped, false)
    N.SET_PED_CAN_PLAY_AMBIENT_BASE_ANIMS(P.ped, false)
    N.SET_PED_CAN_PLAY_GESTURE_ANIMS(P.ped, false)
    N.SET_PED_CONFIG_FLAG(P.ped, 128, false)            -- tidak bisa terpancing emosi (CanBeAgitated)
    N.SET_PED_CONFIG_FLAG(P.ped, 208, true)             -- tidak bereaksi pada ledakan
    N.TASK_CLEAR_LOOK_AT(P.ped)                         -- kepala tidak menoleh mengikuti orang
    dressFreemode(P.ped, r.model)
    -- tidak ada blip (ikon merah) untuk pemain lain
    N.SET_MODEL_AS_NO_LONGER_NEEDED(r.model)
  end

  -- pasang baju/wajah pemain itu sesuai datanya (ulang kalau datanya berubah atau ped dibuat ulang)
  if exists(P.ped) and P.skinRaw and P.skinTerapan ~= P.skinRaw and terapkanSkinTeman then
    local ok = pcall(terapkanSkinTeman, P.ped, P.pedModel, P.skinRaw)
    P.skinTerapan = P.skinRaw                  -- sukses atau data rusak: jangan diulang tiap frame
    if not ok then log("roleplay: tampilan pemain gagal dipasang") end
    P.tatoTerapan = nil                        -- baju diganti: tato dipasang ulang di bawah
  end
  if exists(P.ped) then GH.cekBaju(P, now) end
  -- tato pemain itu (tato.lua): dipasang setelah baju/wajah, ulang kalau datanya berubah atau ped dibuat ulang
  if exists(P.ped) and P.tatoRaw and P.tatoTerapan ~= P.tatoRaw and TATO and TATO.pasangPemain then
    local okT = pcall(TATO.pasangPemain, P.ped, P.pedModel, P.tatoRaw)
    P.tatoTerapan = P.tatoRaw                  -- sukses atau data rusak: jangan diulang tiap frame
    if not okT then log("roleplay: tato pemain gagal dipasang") end
  end

  if P.veh and not exists(P.veh) then dropVeh(P)
  elseif P.veh and P.vehModel ~= r.veh then ROLEPLAY.tinggalkan(P) end   -- turun / ganti kendaraan: salinannya tetap ada
  if SERET and SERET.memegang(P.ped) then return end   -- sedang dipegang: posisinya diatur seret.lua
  if dekat and CARRY and CARRY.temanDigendong and CARRY.temanDigendong() then return end   -- sedang kugendong: posisinya diatur carry.lua

  -- sedang naik kendaraan (gerak.lua): biarkan animasi buka pintu dan naik selesai
  if NAIK and NAIK.tahan and NAIK.tahan(now, P) then return end
  if DUNIA and DUNIA.tahanDorong and DUNIA.tahanDorong(P) then return end   -- sedang mendorong kendaraan (mobil_dunia.lua)

  -- penumpang: dudukkan di kursi penumpang mobil yang dia naiki (mobil yang kusetir, atau mobil pemain lain di dekatnya)
  if r.veh == PENUMPANG then
    local me = N.PLAYER_PED_ID()
    local kini = N.IS_PED_IN_ANY_VEHICLE(P.ped, false) and N.GET_VEHICLE_PED_IS_IN(P.ped, false) or nil
    -- makin kencang, makin longgar (selisih ping); dibandingkan dengan posisi kiriman sopirnya, bukan mobil tiruan yang tertinggal
    local batas = 12.0 + math.min(40.0, math.sqrt(r.vx * r.vx + r.vy * r.vy + r.vz * r.vz))
    local tujuan, terbaik = nil, batas
    local function coba(v, x, y, z)
      if not v or not exists(v) then return end
      if not x then x, y, z = N.GET_ENTITY_COORDS(v, true) end
      local dd = dist(x, y, z, r.x, r.y, r.z)
      if v == kini then dd = dd - 15.0 end               -- sudah duduk di situ: jangan lompat-lompat
      if dd < terbaik then terbaik, tujuan = dd, v end
    end
    for _, Q in pairs(pemain) do
      local q = Q.remote
      if Q ~= P and Q.veh then
        if q and q.veh ~= 0 and q.veh ~= PENUMPANG then coba(Q.veh, q.x, q.y, q.z) else coba(Q.veh) end
      end
    end
    if N.IS_PED_IN_ANY_VEHICLE(me, false) then
      local mv = N.GET_VEHICLE_PED_IS_IN(me, false)
      if N.GET_PED_IN_VEHICLE_SEAT(mv, -1) == me then coba(mv) end
    end
    coba(ROLEPLAY.mobilKu and ROLEPLAY.mobilKu.e)         -- penumpang tetap duduk walau sopirnya sudah turun
    for _, k in ipairs(ROLEPLAY.parkir) do coba(k.veh) end
    for _, m in ipairs((DUNIA and DUNIA.semua and DUNIA.semua()) or {}) do coba(m[1]) end   -- termasuk kendaraan dinas yang diparkir
    if tujuan then
      local mau = math.floor((r.rx or 0) + 0.5) - 1       -- kursi aslinya (-1 = tidak diketahui: PRX lama)
      local bisa = false
      if mau >= 0 and mau < (N.GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS(tujuan) or 0) then
        local isi = N.GET_PED_IN_VEHICLE_SEAT(tujuan, mau)
        bisa = isi == 0 or isi == nil or isi == P.ped
      end
      if bisa then
        if N.GET_PED_IN_VEHICLE_SEAT(tujuan, mau) ~= P.ped then N.SET_PED_INTO_VEHICLE(P.ped, tujuan, mau) end
      elseif kini ~= tujuan then
        local k = kursiKosong(tujuan, P.ped)
        if k then N.SET_PED_INTO_VEHICLE(P.ped, tujuan, k) end
      end
      return
    end
  end

  if r.veh ~= 0 and r.veh ~= PENUMPANG then     -- hash model = int32 BERTANDA: separuh kendaraan hash-nya negatif, jadi jangan pakai "> 0"
    if not P.veh then
      local lama
      local plat = DUNIA and DUNIA.platSopir and DUNIA.platSopir(P.id)
      if plat then     -- plat yang dia setir diketahui: hanya mobil itu, jangan menarik mobil lain yang modelnya sama
        lama = DUNIA.ambilPlat(plat, r.veh, tx, ty, tz) or ROLEPLAY.ambilParkir(r.veh, tx, ty, tz, plat)
      else
        lama = ROLEPLAY.ambilParkir(r.veh, tx, ty, tz) or (DUNIA and DUNIA.ambil and DUNIA.ambil(r.veh, tx, ty, tz))
      end
      lama = lama or ROLEPLAY.cariSisa(r.veh, tx, ty, tz, plat, math.sqrt(r.vx * r.vx + r.vy * r.vy))
      if lama then
        P.veh, P.vehModel = lama, r.veh
        if PVP and PVP.lindungiMobil then PVP.lindungiMobil(P.veh) else protect(P.veh) end
      end
    end
    -- aku sudah duduk (penumpang) di mobil model itu yang belum bersopir: itulah mobilnya, jangan buat mobil kedua
    if not P.veh and N.IS_PED_IN_ANY_VEHICLE(N.PLAYER_PED_ID(), false) then
      local mv = N.GET_VEHICLE_PED_IS_IN(N.PLAYER_PED_ID(), false)
      local sopir = N.GET_PED_IN_VEHICLE_SEAT(mv, -1)
      if (sopir == nil or sopir == 0) and samaModel(N.GET_ENTITY_MODEL(mv), r.veh) then
        local vx, vy, vz = N.GET_ENTITY_COORDS(mv, true)
        if dist(vx, vy, vz, tx, ty, tz) < 25.0 then
          local bisa = DUNIA and DUNIA.serahkan and DUNIA.serahkan(mv)
          for _, k in ipairs(ROLEPLAY.parkir) do bisa = bisa or k.veh == mv end
          if bisa then
            ROLEPLAY.lupakanParkir(mv)
            P.veh, P.vehModel = mv, r.veh
            if PVP and PVP.lindungiMobil then PVP.lindungiMobil(P.veh) else protect(P.veh) end
          end
        end
      end
    end
    if not P.veh then
      if not loaded(r.veh) then return end
      local v = N.CREATE_VEHICLE(r.veh, tx, ty, tz, r.h, false, false, false)
      if not v or v == 0 then return end
      if RESOURCE and RESOURCE.samakan then RESOURCE.samakan(v, r.veh) end
      P.veh, P.vehModel = v, r.veh
      log("roleplay: salinan mobil dibuat, pemain " .. tostring(P.id) .. ", model " .. tostring(r.veh))   -- berulang terus = mobil dihapus lalu dibuat lagi (kedip)
      if PVP and PVP.lindungiMobil then PVP.lindungiMobil(P.veh) else protect(P.veh) end   -- pvp.lua: bisa rusak karena tembakan
      N.SET_MODEL_AS_NO_LONGER_NEEDED(r.veh)
    end

    -- sopir tidak boleh direbut: pemain yang menyusul otomatis duduk di kursi penumpang
    local me = N.PLAYER_PED_ID()
    N.SET_PED_CAN_BE_DRAGGED_OUT(P.ped, false)
    N.SET_PED_STAY_IN_VEHICLE_WHEN_JACKED(P.ped, true)
    if N.GET_PED_IN_VEHICLE_SEAT(P.veh, -1) == me then        -- terlanjur duduk di kursi sopir: pindah
      local k = kursiKosong(P.veh, P.ped)
      if k then N.SET_PED_INTO_VEHICLE(me, P.veh, k) end
    elseif N.GET_VEHICLE_PED_IS_TRYING_TO_ENTER(me) == P.veh  -- baru menuju pintu sopir: belokkan ke kursi penumpang
       and N.GET_SEAT_PED_IS_TRYING_TO_ENTER(me) == -1
       and now - P.lastSeatTask > 500 then
      local k = kursiKosong(P.veh, P.ped)
      if k then
        P.lastSeatTask = now
        N.TASK_ENTER_VEHICLE(me, P.veh, 10000, k, 1.0, 1, 0)
      end
    end
    if N.GET_PED_IN_VEHICLE_SEAT(P.veh, -1) ~= P.ped then N.SET_PED_INTO_VEHICLE(P.ped, P.veh, -1) end
    local x, y, z = N.GET_ENTITY_COORDS(P.veh, true)
    -- memindah posisi tiap frame membuat roda diam (terlihat saat bonceng). Pindah paksa hanya kalau tertinggal jauh;
    -- selisih kecil dikejar lewat kecepatan, dan SET_VEHICLE_FORWARD_SPEED memutar rodanya.
    local s, laju
    tx, ty, tz, s, laju = ROLEPLAY.haluskan(now, P, r, tx, ty, tz)
    local ex, ey, ez = tx - x, ty - y, tz - z
    -- diagnosa patah-patah: ringkasan tiap 2 detik selama mobil pemain lain melaju
    do
      local galat = dist(x, y, z, tx, ty, tz)
      P.dgMax = math.max(P.dgMax or 0.0, galat)
      if galat > 8.0 + laju * 0.3 then P.dgLompat = (P.dgLompat or 0) + 1 end
      if laju > 3.0 and now - (P.dgAt or 0) >= 2000 then
        local dobel = 0
        local function cek(v)
          if v and v ~= P.veh and exists(v) then
            local ax, ay, az = N.GET_ENTITY_COORDS(v, true)
            if dist(ax, ay, az, x, y, z) < 6.0 then dobel = dobel + 1 end
          end
        end
        for _, m in ipairs((DUNIA and DUNIA.semua and DUNIA.semua()) or {}) do cek(m[1]) end
        for _, k in ipairs(ROLEPLAY.parkir) do cek(k.veh) end
        log(string.format("patah: model=%s nyata=%.1f kirim=%.1f galatMax=%.2f lompat=%d dobel=%d sirine=%s roda=%s umurPaket=%d",
          tostring(r.veh), N.GET_ENTITY_SPEED(P.veh), laju, P.dgMax, P.dgLompat or 0, dobel,
          tostring(N.IS_VEHICLE_SIREN_ON(P.veh)), tostring(N.IS_VEHICLE_ON_ALL_WHEELS(P.veh)), math.floor(now - r.at)))
        P.dgAt, P.dgMax, P.dgLompat = now, 0.0, 0
      end
    end
    if dist(x, y, z, tx, ty, tz) > 8.0 + laju * 0.3 then
      N.SET_ENTITY_COORDS_NO_OFFSET(P.veh, tx, ty, tz, false, false, false)
      ex, ey, ez = 0.0, 0.0, 0.0
    end
    N.SET_ENTITY_ROTATION(P.veh, s.rx, s.ry, s.rz, 2, true)
    -- mobil yang sedang disetir pemain lain tidak boleh beku / direm tangan: roda diam dan mobil meluncur seperti melayang
    N.FREEZE_ENTITY_POSITION(P.veh, false)
    N.SET_VEHICLE_HANDBRAKE(P.veh, false)
    -- diagnosa (hanya saat aku bonceng): dicatat tiap 3 detik
    if N.IS_PED_IN_ANY_VEHICLE(me, false) and now - (P.diagAt or 0) >= 3000 and N.IS_PED_IN_ANY_VEHICLE(P.ped, false) then
      P.diagAt = now
      local mv = N.GET_VEHICLE_PED_IS_IN(me, false)
      log(string.format("bonceng: samaMobil=%s laju=%.1f kirim=%.1f semuaRoda=%s mesin=%s plat=%s", tostring(mv == P.veh),
        N.GET_ENTITY_SPEED(mv), laju, tostring(N.IS_VEHICLE_ON_ALL_WHEELS(mv)), tostring(N.GET_IS_VEHICLE_ENGINE_RUNNING(mv)),
        tostring(DUNIA and DUNIA.platEntitas and DUNIA.platEntitas(mv))))
    end
    local h = math.rad(s.rz)
    N.SET_VEHICLE_FORWARD_SPEED(P.veh, -r.vx * math.sin(h) + r.vy * math.cos(h))
    N.SET_ENTITY_VELOCITY(P.veh, r.vx + ex * 4.0, r.vy + ey * 4.0, r.vz + ez * 4.0)
    -- belok: sudut setir tidak dikirim, jadi ditebak dari cepatnya arah berubah antar paket (derajat / detik)
    if P.belokVeh ~= P.veh then P.belokVeh, P.belokAt, P.belok = P.veh, nil, 0.0 end
    if r.at ~= P.belokAt then
      local dt = P.belokAt and (r.at - P.belokAt) / 1000.0 or 0.0
      local setir = 0.0
      local maju = -r.vx * math.sin(math.rad(r.rz)) + r.vy * math.cos(math.rad(r.rz))
      if dt > 0.0 and dt < 0.5 and math.abs(maju) > 1.0 then
        local laju_belok = ((r.rz - P.belokRz + 180.0) % 360.0 - 180.0) / dt
        setir = math.max(-1.0, math.min(1.0, laju_belok / 40.0))     -- positif = belok kiri
        if maju < 0 then setir = -setir end                          -- mundur: setir terbalik
      end
      P.belok = (P.belok or 0.0) * 0.5 + setir * 0.5                 -- dihaluskan supaya tidak bergetar
      P.belokAt, P.belokRz = r.at, r.rz
    end
    N.SET_VEHICLE_STEER_BIAS(P.veh, P.belok + 0.0)                   -- kalau arahnya terbalik di game, ganti jadi -P.belok
    -- sepeda / motor: tanpa input, ped tiruan cuma duduk diam. Beri gas / rem pura-pura supaya game memainkan
    -- animasi mengayuh / berkendara sendiri (posisinya tetap diatur dari kiriman di atas)
    if now - (P.gasAt or 0) >= 400 and (N.IS_THIS_MODEL_A_BICYCLE(r.veh) or N.IS_THIS_MODEL_A_BIKE(r.veh)) then
      P.gasAt = now
      local v = math.sqrt(r.vx * r.vx + r.vy * r.vy)
      local aksi = v < 0.5 and 1 or (v < 6.0 and 9 or 23)      -- 1 rem, 9 gas pelan, 23 gas kencang
      if v >= 1.0 and P.belok > 0.25 then aksi = 7 elseif v >= 1.0 and P.belok < -0.25 then aksi = 8 end   -- 7 gas + kiri, 8 gas + kanan
      N.TASK_VEHICLE_TEMP_ACTION(P.ped, P.veh, aksi, 600)
    end
    return
  end

  -- jatuh / tertabrak (gerak.lua): biarkan ragdoll berjalan
  if JATUH and JATUH.tahan and not N.IS_PED_IN_ANY_VEHICLE(P.ped, false) and JATUH.tahan(now, P, tx, ty, tz) then return end

  tx, ty, tz = ROLEPLAY.haluskan(now, P, r, tx, ty, tz)
  if P.tangga then                             -- memanjat tangga (gerak.lua): ikuti posisinya persis, tanpa task jalan
    P.rasio, P.rasioAt = 0.0, nil
    if P.rateAktif then P.rateAktif, P.rate = false, nil; N.SET_PED_MOVE_RATE_OVERRIDE(P.ped, 1.0) end
    N.SET_ENTITY_COORDS_NO_OFFSET(P.ped, tx, ty, tz, false, false, false)
    N.SET_ENTITY_HEADING(P.ped, r.h)
    return
  end
  local x, y, z = N.GET_ENTITY_COORDS(P.ped, true)
  local err = dist(x, y, z, tx, ty, tz)
  local speed = math.sqrt(r.vx^2 + r.vy^2)
  local mf = P.mf                             -- keadaan gerak dari paket "G" (diisi gerak.lua): loncat, panjat, renang, guling, sprint
  TB.selesai(now, P)                          -- berhenti berkelahi kalau sudah tidak ada ayunan baru
  local berkelahi = P.melee and P.melee.aktif
  -- diam di tempat: tersenggol pemain lain bisa membuat kecepatan kiriman > 0.3 padahal posisinya tidak berubah.
  -- Jalan hanya dimainkan kalau posisi kirimannya benar-benar bergeser (> 15 cm dalam 0,35 detik terakhir)
  if not P.jx or dist(r.x, r.y, r.z, P.jx, P.jy, P.jz) > 0.15 then P.jx, P.jy, P.jz, P.jAt = r.x, r.y, r.z, r.at end
  local diam = r.at - P.jAt > 350
  if err > 6.0 or N.IS_PED_IN_ANY_VEHICLE(P.ped, false) then
    if N.IS_PED_IN_ANY_VEHICLE(P.ped, false) then N.CLEAR_PED_TASKS_IMMEDIATELY(P.ped) else N.CLEAR_PED_TASKS(P.ped) end
    N.SET_ENTITY_COORDS_NO_OFFSET(P.ped, tx, ty, tz, false, false, false)
    if P.melee then P.melee.aktif = false end   -- task melee ikut terhapus: dimulai lagi di ayunan berikutnya
  elseif berkelahi then
    -- sedang adu pukul: sistem melee game yang menggerakkan dan menghadapkan ped. Posisi hanya dijaga supaya tidak menyimpang jauh
    if err > 1.2 then N.SET_ENTITY_COORDS_NO_OFFSET(P.ped, tx, ty, tz, false, false, false) end
  elseif mf and (mf.loncat == 1 or mf.panjat == 1 or mf.guling > 0) then
    -- lompat / memanjat / berguling: klipnya dimulai gerak.lua. Jangan ditimpa task jalan, cukup jaga posisi supaya tidak menyimpang
    if err > 2.0 then GH.geserKe(P.ped, tx, ty, tz, 0.2) end
  elseif not (mf and mf.renang > 0) and TB.tahanBidik(now, P, speed, tx, ty, tz) then
    P.rasio, P.rasioAt = 0.0, nil
    if P.rateAktif then P.rateAktif, P.rate = false, nil; N.SET_PED_MOVE_RATE_OVERRIDE(P.ped, 1.0) end
  elseif mf and mf.renang == 2 then
    -- di bawah air: tidak ada task jalan, posisi diikuti halus
    if err > 0.15 then GH.geserKe(P.ped, tx, ty, tz, 0.3) end
    N.SET_ENTITY_HEADING(P.ped, r.h)
  elseif speed > 0.3 and not diam then
    -- rasio gerak berkelanjutan: target dari kecepatan asli, dikejar dengan penghalusan eksponensial (bukan loncat 1 -> 2 -> 3)
    local target = GH.rasioDari(speed)
    if mf and mf.sprint == 1 and speed > 4.5 and target < 2.9 then target = 2.9 end        -- sender sprint: tampil sprint
    if mf and mf.renang == 1 and target > 2.0 then target = 2.0 end                          -- renang di permukaan: maks. renang cepat
    local dt = P.rasioAt and math.min(now - P.rasioAt, 100) or 0
    P.rasioAt = now
    P.rasio = (P.rasio or target) + (target - (P.rasio or target)) * (1.0 - math.exp(-dt / GH.RASIO_HALUS_MS))
    local rasio = P.rasio
    if now - P.lastTask > 250 or math.abs(rasio - (P.rasioTask or 0)) > 0.35 then   -- task diperbarui sesekali; selebihnya rasio digeser per frame
      P.lastTask, P.rasioTask = now, rasio
      N.TASK_GO_STRAIGHT_TO_COORD(P.ped, r.x + r.vx*0.6, r.y + r.vy*0.6, r.z, rasio, 1000, r.h, 0.1)
    end
    N.SET_PED_DESIRED_MOVE_BLEND_RATIO(P.ped, rasio)
    -- putaran animasi disamakan dengan kecepatan asli: kaki tidak meluncur saat percepatan / perlambatan
    local nominal = math.max(GH.kecepatanDari(rasio), 0.5)
    local rate = math.max(GH.RATE_MIN, math.min(GH.RATE_MAX, speed / nominal))
    P.rate = (P.rate or rate) + (rate - (P.rate or rate)) * 0.25
    N.SET_PED_MOVE_RATE_OVERRIDE(P.ped, P.rate)
    P.rateAktif = true
    if err > 1.2 then GH.geserKe(P.ped, tx, ty, tz, 0.12) end   -- koreksi posisi pelan, bukan loncatan
  else
    P.rasio, P.rasioAt = 0.0, nil
    if P.rateAktif then                        -- baru berhenti: hentikan juga task jalan yang masih tersisa
      P.rateAktif, P.rate = false, nil
      N.SET_PED_MOVE_RATE_OVERRIDE(P.ped, 1.0)
      N.CLEAR_PED_TASKS(P.ped)
    end
    if err > 0.4 then N.SET_ENTITY_COORDS_NO_OFFSET(P.ped, tx, ty, tz, false, false, false) end
    if now - P.lastTask > 250 then N.SET_ENTITY_HEADING(P.ped, r.h) end
  end
end

-- lawan yang sedang dipukul ped tiruan P: ped milikku (kalau akulah lawannya), ped tiruan lain, atau yang terdekat di depannya
function TB.lawanTiruan(P, t)
  local me = N.PLAYER_PED_ID()
  local aku = not (KEMATIAN ~= nil and KEMATIAN.sekarat)   -- aku sedang sekarat / koma: tidak dijadikan lawan pukulan
  if t.lawan then
    if t.lawan == idPemain then return aku and me or nil end
    local Q = pemain[t.lawan]
    if Q and Q ~= P and exists(Q.ped) then return Q.ped end
  end
  -- lawan tidak disebut / tidak terlihat di layarku: yang terdekat di depan penyerang dalam jangkauan pukulan
  local px, py, pz = N.GET_ENTITY_COORDS(P.ped, true)
  local h = math.rad(N.GET_ENTITY_HEADING(P.ped))
  local fx, fy = -math.sin(h), math.cos(h)
  local terbaik, hasil = TB.PUKUL_JANGKAU + 0.4, nil
  local calon = aku and { me } or {}
  for _, Q in pairs(pemain) do if Q ~= P and exists(Q.ped) then calon[#calon + 1] = Q.ped end end
  for _, e in ipairs(calon) do
    local x, y, z = N.GET_ENTITY_COORDS(e, true)
    local dx, dy = x - px, y - py
    local d = math.sqrt(dx * dx + dy * dy)
    if d < terbaik and d > 0.01 and (dx * fx + dy * fy) / d > 0.2 and math.abs(z - pz) < 2.0 then terbaik, hasil = d, e end
  end
  return hasil
end

-- animasi pukulan lama: cadangan untuk PUKUL_NYATA = false, dan untuk memukul udara (tidak ada lawan untuk dilawan)
function TB.animasiPukul(P, t)
  N.REQUEST_ANIM_DICT(TB.ANIM_PUKUL[1])
  if TB.benar(N.HAS_ANIM_DICT_LOADED(TB.ANIM_PUKUL[1])) then
    N.TASK_TURN_PED_TO_FACE_COORD(P.ped, t.x, t.y, t.z, 200)
    local nama = TB.ANIM_PUKUL[2 + (P.pukulKe or 0) % (#TB.ANIM_PUKUL - 1)]
    P.pukulKe = (P.pukulKe or 0) + 1
    N.TASK_PLAY_ANIM(P.ped, TB.ANIM_PUKUL[1], nama, 8.0, -8.0, 600, 48, 0.0, false, false, false)
  end
end

-- ayunan dari pemain lain: ped tiruannya berkelahi sungguhan dengan lawannya (lihat catatan PUKULAN di atas)
function TB.pukul(now, P, t)
  local lawan = TB.PUKUL_NYATA and TB.lawanTiruan(P, t) or nil
  if not lawan then
    if (not TB.PUKUL_NYATA) or TB.PUKUL_UDARA_ANIMASI then TB.animasiPukul(P, t) end
    return
  end
  -- senjata di tangan sama dengan penyerangnya (tangan kosong, pentungan, pisau, ...)
  local w = t.w
  if w and w ~= 0 then
    if (w & 0xFFFFFFFF) ~= TB.TANPA_SENJATA and P.senjataTerpasang ~= w then
      N.GIVE_WEAPON_TO_PED(P.ped, w, 1, false, true)
      P.senjataTerpasang = w
    end
    N.SET_CURRENT_PED_WEAPON(P.ped, w, true)
  end
  local m = P.melee
  if not m then m = {}; P.melee = m end
  m.at = now                                            -- perpanjang waktu berkelahi
  -- sudah berkelahi dengan lawan yang sama: biarkan berjalan (jangan diulang tiap ayunan, nanti menyentak)
  if m.aktif and m.lawan == lawan and (now - m.mulai < 700 or TB.benar(N.IS_PED_IN_MELEE_COMBAT(P.ped))) then return end
  m.aktif, m.lawan, m.mulai = true, lawan, now
  if not TB.dmgNol then
    TB.dmgNol = true
    N.SET_AI_MELEE_WEAPON_DAMAGE_MODIFIER(0.0)          -- pukulan ped tiruan tidak melukai; damage asli datang lewat paket "d"
  end
  N.SET_PED_COMBAT_ATTRIBUTES(P.ped, 46, true)          -- BF_AlwaysFight
  N.SET_PED_COMBAT_ATTRIBUTES(P.ped, 5, true)           -- BF_CanFightArmedPedsWhenNotArmed
  N.TASK_PUT_PED_DIRECTLY_INTO_MELEE(P.ped, lawan, 0.0, -1.0, 0.0, 0)
end

-- tiap frame: berhenti berkelahi kalau sudah tidak ada ayunan baru
function TB.selesai(now, P)
  local m = P.melee
  if m and m.aktif and (now - m.at > TB.PUKUL_JENDELA_MS or not exists(P.ped)) then
    m.aktif = false
    if exists(P.ped) then N.CLEAR_PED_TASKS(P.ped) end
  end
end

function TB.bidik(P, now, w, x, y, z)
  if P.melee then P.melee.aktif = false end            -- membidik / menembak: berhenti adu pukul
  P.bidikan = { w = w, x = x, y = y, z = z, sampai = now + TB.BIDIK_HILANG_MS }
  -- muat aset senjata sejak dia membidik, supaya peluru pertama langsung berbunyi
  if w and not TB.benar(N.HAS_WEAPON_ASSET_LOADED(w)) then N.REQUEST_WEAPON_ASSET(w, 31, 0) end
end

function TB.pegang(P, w)
  if P.senjataTerpasang ~= w or P.senjataPed ~= P.ped then
    N.GIVE_WEAPON_TO_PED(P.ped, w, 9999, false, true)
    N.SET_PED_INFINITE_AMMO_CLIP(P.ped, true)
    P.senjataTerpasang, P.senjataPed = w, P.ped
  end
  N.SET_CURRENT_PED_WEAPON(P.ped, w, true)
end

-- ped tiruan membidik (diam atau sambil bergerak). true = task jalan biasa jangan menimpa bidikan
function TB.tahanBidik(now, P, speed, tx, ty, tz)
  local b = P.bidikan
  if not b or now > b.sampai then
    if P.modeBidik then P.modeBidik, P.bidikan, P.lastTask = nil, nil, 0; N.CLEAR_PED_TASKS(P.ped) end
    return false
  end
  if P.melee then P.melee.aktif = false end
  TB.pegang(P, b.w)
  local r = P.remote
  local mode = speed > 0.5 and "jalan" or "diam"
  local geser = P.modeBidik ~= mode or (b.x - P.bx) ^ 2 + (b.y - P.by) ^ 2 + (b.z - P.bz) ^ 2 > 2.25
  local umur = now - (P.bidikTask or 0)
  if P.modeBidik ~= mode or (geser and umur >= 100) or umur >= (mode == "jalan" and 300 or 1000) then
    P.modeBidik, P.bidikTask, P.bx, P.by, P.bz = mode, now, b.x, b.y, b.z
    if mode == "jalan" then
      N.TASK_GO_TO_COORD_WHILE_AIMING_AT_COORD(P.ped, r.x + r.vx * 0.6, r.y + r.vy * 0.6, r.z, b.x, b.y, b.z,
        GH.rasioDari(speed), false, 0.5, 4.0, false, 0, false, 0xC6EE6B4C)
    else
      N.TASK_AIM_GUN_AT_COORD(P.ped, b.x, b.y, b.z, 1500, false, false)
    end
  end
  local x, y, z = N.GET_ENTITY_COORDS(P.ped, true)
  if dist(x, y, z, tx, ty, tz) > 1.2 then GH.geserKe(P.ped, tx, ty, tz, 0.15) end
  return true
end

-- ped tiruan menembak: keluarkan peluru visual. DAMAGE PELURU INI NOL: damage asli tetap lewat paket "d" (pvp.lua),
-- jadi tidak dobel, dan tembakan antar ped tiruan tidak terhitung sebagai damage dariku.
function TB.terapkan(now, P)
  local antre = P.peluru
  -- aset senjata belum siap: tahan antrean (maks TEMBAK_BASI_MS) daripada keluar tanpa suara
  if antre and P.bidikan and not TB.benar(N.HAS_WEAPON_ASSET_LOADED(P.bidikan.w)) and now - antre[1].at < TB.TEMBAK_BASI_MS then
    antre = nil
  end
  if antre then
    P.peluru = nil
    if exists(P.ped) and P.bidikan then
      TB.pegang(P, P.bidikan.w)
      for _, t in ipairs(antre) do
        if now - t.at <= TB.TEMBAK_BASI_MS then
          local sx, sy, sz = N.GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS(P.ped, 0.25, 0.7, 0.55)
          N.SHOOT_SINGLE_BULLET_BETWEEN_COORDS(sx, sy, sz, t.x, t.y, t.z, 0, true, P.bidikan.w, P.ped, true, false, 1000.0)
        end
      end
    end
  end
  local t = P.tembak                                   -- pukulan
  if not t then return end
  P.tembak = nil
  if now - t.at > TB.TEMBAK_BASI_MS or not exists(P.ped) then return end
  if not TB.benar(N.IS_PED_IN_ANY_VEHICLE(P.ped, false)) then TB.pukul(now, P, t) end
end

-- semua pemain lain: pilih yang terdekat, batasi jumlah ped yang dibuat, lalu perbarui satu per satu
local function updateRemote(now)
  local mx, my, mz = N.GET_ENTITY_COORDS(N.PLAYER_PED_ID(), true)
  local daftar = {}
  for id, P in pairs(pemain) do
    if P.remote then
      P.jarak = dist(mx, my, mz, P.remote.x, P.remote.y, P.remote.z)
      daftar[#daftar + 1] = P
    elseif P.pergi and now - P.pergi > 120000 then
      pemain[id] = nil                         -- sudah lama pergi: lupakan
    end
  end
  table.sort(daftar, function(a, b) return a.jarak < b.jarak end)

  -- pemain terdekat; tidak berpindah-pindah kalau selisih kecil, dan terkunci selama gendong
  local kunci = CARRY and CARRY.sedang and CARRY.sedang() and terdekat and terdekat.remote
  if not kunci then
    local calon = daftar[1]
    if not (terdekat and terdekat.remote and (not calon or terdekat.jarak <= calon.jarak + 2.0)) then terdekat = calon end
  end

  for i, P in ipairs(daftar) do
    if i <= MAKS_TAMPIL or P == terdekat then
      updateSatu(now, P, P == terdekat)
      ROLEPLAY.terapkanGaib(now, P)
      local okT, eT = pcall(TB.terapkan, now, P)
      if not okT then log("roleplay: terapkanTembak error: " .. tostring(eT)) end
      if PVP and PVP.perbarui then
        local ok, e = pcall(PVP.perbarui, now, P)
        if not ok then log("roleplay: PVP.perbarui error: " .. tostring(e)) end
      end
    elseif P.ped or P.veh then
      dropPed(P); dropVeh(P)                   -- terlalu banyak orang: yang paling jauh tidak digambar
    end
  end
end

---------------------------------------------------------------- teks dan tombol layar
local function text(str, x, y, scale, shade)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(scale, scale)
  N.SET_TEXT_COLOUR(shade, shade, shade, 255)
  N.SET_TEXT_CENTRE(true)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

-- roleplay masuk otomatis: tunggu loading screen selesai dan ped pemain sudah ada
local function tungguDunia()
  local function belum()
    local ada = N.DOES_ENTITY_EXIST(N.PLAYER_PED_ID())
    return N.GET_IS_LOADING_SCREEN_ACTIVE() or not ada or ada == 0
  end
  while belum() do Wait(0) end
  local t = GetGameTimer()
  while GetGameTimer() - t < 1000 do Wait(0) end   -- beri waktu dunia tenang dulu
  log("roleplay: loading selesai, masuk otomatis")
end

-- dipanggil formulir identitas saat jenis kelamin digeser: ganti model karakter di tempat
local function gantiKelamin(male)
  local model = male and MODEL_PRIA or MODEL_WANITA
  N.REQUEST_MODEL(model)
  local t = GetGameTimer()
  while not N.HAS_MODEL_LOADED(model) and GetGameTimer() - t < 10000 do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    Wait(0)
  end
  if not N.HAS_MODEL_LOADED(model) then log("roleplay: model karakter gagal dimuat") return end
  N.SET_PLAYER_MODEL(N.PLAYER_ID(), model)
  Wait(0)
  dressFreemode(N.PLAYER_PED_ID(), model)
  N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
end

---------------------------------------------------------------- lokasi terakhir
local FILE_POS  = "mabar_pos"
local SIMPAN_MS = 2000    -- simpan posisi tiap 2 detik
local posTersimpan        -- isi file terakhir, supaya tidak menulis ulang kalau diam

local function savePos()
  local me = N.PLAYER_PED_ID()
  if N.IS_ENTITY_DEAD(me) or N.IS_SCREEN_FADED_OUT() then return end
  if KEMATIAN and KEMATIAN.sekarat then return end     -- jangan simpan posisi saat sekarat
  local ent = me
  if N.IS_PED_IN_ANY_VEHICLE(me, false) then ent = N.GET_VEHICLE_PED_IS_IN(me, false) end
  if ROLEPLAY.spectate then return end      -- ped admin sedang menumpang di posisi pemain lain
  -- jangan simpan posisi di udara, nanti pemain muncul lalu jatuh
  if N.IS_ENTITY_IN_AIR(ent) or N.IS_PED_FALLING(me) then return end
  local x, y, z = N.GET_ENTITY_COORDS(me, true)
  local luar = RUMAH and RUMAH.posisiLuar()    -- di dalam rumah: simpan posisi depan pintunya
  if luar then x, y, z = luar.x, luar.y, luar.z + 1.0 end
  local data = string.format("%.2f %.2f %.2f %.1f", x, y, z, N.GET_ENTITY_HEADING(me))
  if ROLEPLAY._sesi then data = data .. " " .. ROLEPLAY._sesi end    -- ID sesi relay: lokasi terakhir hanya berlaku selama relay yang sama hidup
  if data ~= posTersimpan and native.writefile(FILE_POS, data) then posTersimpan = data end
end

-- return nil kalau belum pernah disimpan atau file rusak
local function loadPos()
  local d = native.readfile(FILE_POS)
  if not d then return nil end
  local x, y, z, h, sesi = d:match("^(%S+) (%S+) (%S+) (%S+) ?(%x*)$")
  x, y, z, h = tonumber(x), tonumber(y), tonumber(z), tonumber(h)
  if not (x and y and z and h) then return nil end
  return { x = x, y = y, z = z, h = h, sesi = (sesi ~= "" and sesi or nil) }
end

local function spawnRoleplay(model, pos, tunda)
  N.DO_SCREEN_FADE_OUT(500)
  Wait(600)
  N.REQUEST_MODEL(model)
  local t = GetGameTimer()
  while not N.HAS_MODEL_LOADED(model) and GetGameTimer() - t < 10000 do Wait(0) end
  if N.HAS_MODEL_LOADED(model) then
    N.SET_PLAYER_MODEL(N.PLAYER_ID(), model)
    Wait(0)
    dressFreemode(N.PLAYER_PED_ID(), model)
    N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
  else
    log("roleplay: model karakter gagal dimuat")
  end

  local me = N.PLAYER_PED_ID()
  N.FREEZE_ENTITY_POSITION(me, true)
  local p = pos or BANDARA
  N.SET_ENTITY_COORDS_NO_OFFSET(me, p.x, p.y, p.z, false, false, false)
  N.SET_ENTITY_HEADING(me, p.h)
  t = GetGameTimer()
  repeat
    N.REQUEST_COLLISION_AT_COORD(p.x, p.y, p.z)
    Wait(0)
  until (GetGameTimer() - t > 1000 and N.HAS_COLLISION_LOADED_AROUND_ENTITY(me))
        or GetGameTimer() - t > 8000
  N.FREEZE_ENTITY_POSITION(me, false)
  if not tunda then N.DO_SCREEN_FADE_IN(800) end   -- tunda = layar tetap hitam sampai karakter selesai dipasang
  log(pos and string.format("roleplay: spawn di %.1f %.1f %.1f", p.x, p.y, p.z) or "roleplay: spawn di bandara")
end

---------------------------------------------------------------- bersihkan isi story mode
-- ikon toko yang tetap tampil: pakaian, pangkas rambut, tato, senjata, topeng
-- (Los Santos Customs, sprite 72, dihapus dari peta: tidak ada di daftar ini sehingga ikut disembunyikan hideBlips)
-- (ikon minimarket bawaan GTA, sprite 52, dihapus: yang tampil hanya Warung Umum buatan job.lua, yang masuk BLIP_AMAN)
local TOKO = { [71]=true, [73]=true, [75]=true, [110]=true, [362]=true }
local BIARKAN = { [4]=true, [6]=true, [8]=true }      -- utara, pemain, waypoint
local SCRIPT_STORY = { "mission_triggerer_a", "mission_triggerer_b", "mission_triggerer_c",
  "mission_triggerer_d", "savegame_bed", "autosave_controller" }
local KONTROL_WHEEL = { 12, 13, 14, 15, 16, 17, 37, 99, 100,   -- weapon wheel dan ganti senjata
                        81, 82, 83, 84, 85 }                  -- radio: wheel, stasiun, lagu
local SCRIPT_INTERAKSI = { "am_pi_menu", "pi_menu", "interaction_menu" }
local JARAK_GANDA = 25.0                                 -- ikon toko yang sejenis dalam radius ini dianggap kembar: hanya satu yang tampil
local function hideBlips()
  local kembar = {}                                     -- kembar[sprite] = { {x, y}, ... } blip yang dipertahankan
  for sprite = 1, 850 do
    if not BIARKAN[sprite] then
      local b = N.GET_FIRST_BLIP_INFO_ID(sprite)
      local n = 0
      while b and b ~= 0 and N.DOES_BLIP_EXIST(b) and n < 200 do
        if b ~= friendBlip and not BLIP_AMAN[b] then
          if not TOKO[sprite] then
            N.SET_BLIP_DISPLAY(b, 0)
          elseif sprite == 73 then
            N.SET_BLIP_DISPLAY(b, 0)                    -- ikon toko baju bawaan game: yang tampil hanya milik toko_baju.lua (BLIP_AMAN)
          else
            local ok, x, y = pcall(N.GET_BLIP_INFO_ID_COORD, b)
            if ok and type(x) == "number" and type(y) == "number" then
              local daftar = kembar[sprite]
              if not daftar then daftar = {}; kembar[sprite] = daftar end
              local ganda = false
              for _, q in ipairs(daftar) do
                if (q[1] - x) ^ 2 + (q[2] - y) ^ 2 < JARAK_GANDA ^ 2 then ganda = true; break end
              end
              if ganda then N.SET_BLIP_DISPLAY(b, 0) else daftar[#daftar + 1] = { x, y } end
            end
          end
        end
        b, n = N.GET_NEXT_BLIP_INFO_ID(sprite), n + 1
      end
    end
  end
end

---------------------------------------------------------------- pintu toko selalu terbuka
local PINTU_TOKO = {
  -- minimarket dan toko minuman
  "v_ilev_247door", "v_ilev_247door_r", "v_ilev_gasdoor", "v_ilev_gasdoor_r", "v_ilev_ml_door1",
  -- toko baju
  "v_ilev_clothmiddoor", "v_ilev_ch_glassdoor", "v_ilev_cs_door", "v_ilev_cs_door01", "v_ilev_cs_door01_r",
  "v_ilev_ch_glassdoor_r", "v_ilev_clothhighdoor", "v_ilev_clothlowdoor",
  -- pangkas rambut dan tato
  "v_ilev_bs_door", "v_ilev_hd_door_l", "v_ilev_hd_door_r", "v_ilev_ta_door", "v_ilev_ta_tatdoor",
  -- toko senjata
  "v_ilev_gc_door03", "v_ilev_gc_door04",
  -- bengkel
  "prop_com_ls_door_01", "v_ilev_carmod3door", "prop_id2_11_gdoor", "v_ilev_spraydoor", "lr_prop_supermod_door_01",
  -- car dealer (Premium Deluxe Motorsport): pintu depan kiri dan kanan
  "v_ilev_csr_door_l", "v_ilev_csr_door_r",
  -- peleburan penambang (v_foundry)
  "prop_ron_door_01",
  -- toko perhiasan Vangelico (Rockford Hills): pintu depan kiri dan kanan
  "p_jewel_door_l", "p_jewel_door_r1",
  -- kantor polisi Mission Row
  "v_ilev_rc_door2", "v_ilev_ph_gendoor002", "v_ilev_ph_gendoor005", "v_ilev_ph_cellgate", "v_ilev_gtdoor",
  -- Mission Row: pintu depan, ruang loker, senjata, dan pintu belakang
  "v_ilev_ph_door01", "v_ilev_ph_door002", "v_ilev_ph_gendoor004", "v_ilev_ph_gendoor006", "v_ilev_arm_secdoor", "v_ilev_gtdoor02",
}

-- Pintu MLO buatan sendiri (car dealer dll.) memakai nama model yang tidak ada di daftar atas.
-- Dua cara supaya tetap terbuka:
--   1) PINTU_KUSTOM: tambahkan nama model atau angka hash pintunya (lihat baris "[pintu]" di log saat berdiri di depan pintu).
--   2) Otomatis: di dalam AREA_PINTU_AUTO, benda yang sedang dihadap pemain (sinar 3 m ke depan) dibuka kuncinya
--      walau namanya tidak diketahui. Model, koordinat, dan hash-nya dicatat di log sekali per pintu.
local PINTU_KUSTOM = {
  -- "nama_model_pintu", 123456789,
}
local AREA_PINTU_AUTO = {            -- { x, y, z, radius meter }
    { 713.0, -965.0, 28.0, 70.0 },      -- pabrik pakaian Lester (job Penjahit)
  { -33.7, -1102.0, 25.4, 80.0 },    -- car dealer (sama dengan vehicleshop.lua: ShopEntering)
  { 1109.14, -2007.87, 30.0, 60.0 },   -- peleburan penambang (pekerjaan.lua)
  { 455.0, -990.0, 28.0, 45.0 },      -- kantor polisi Mission Row (loker dan penjara bawah)
  -- rumah sakit (koordinat sama dengan kematian.lua)
  { 341.0, -1397.3, 32.5, 80.0 },      -- Central Los Santos
  { 298.6, -584.5, 43.26, 80.0 },      -- Pillbox Hill
  { -449.67, -340.83, 34.5, 80.0 },    -- Mount Zonah
  { 1839.6, 3672.9, 34.3, 60.0 },      -- Sandy Shores
  { -247.8, 6331.2, 32.4, 60.0 },      -- Paleto Bay
}
local function truthy_ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local pintuTercatat = {}
local ptrPHit, ptrPAkhir, ptrPNormal, ptrPEnt

local function dalamAreaPintu(x, y, z)
  for _, a in ipairs(AREA_PINTU_AUTO) do
    local dx, dy, dz = x - a[1], y - a[2], z - a[3]
    if dx * dx + dy * dy + dz * dz <= a[4] * a[4] then return true end
  end
  return false
end

local function bukaPintuDihadap(ped, x, y, z)
  if not dalamAreaPintu(x, y, z) then return end
  local ok, err = pcall(function()
    if not ptrPHit then
      ptrPHit, ptrPAkhir, ptrPNormal, ptrPEnt = native.alloc(8), native.alloc(16), native.alloc(16), native.alloc(8)
    end
    native.poke(ptrPHit, "i32", 0)
    native.poke(ptrPEnt, "i32", 0)
    local x2, y2, z2 = N.GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS(ped, 0.0, 3.0, 0.3)
    local ray = N.START_SHAPE_TEST_CAPSULE(x, y, z + 0.3, x2, y2, z2, 0.6, 16, ped, 7)
    N.GET_SHAPE_TEST_RESULT(ray, ptrPHit, ptrPAkhir, ptrPNormal, ptrPEnt)
    if native.peek(ptrPHit, "i32") == 0 then return end
    local ent = native.peek(ptrPEnt, "i32")
    if not ent or ent == 0 or not truthy_ya(N.IS_ENTITY_AN_OBJECT(ent)) then return end
    local model = N.GET_ENTITY_MODEL(ent)
    local ex, ey, ez = N.GET_ENTITY_COORDS(ent, true)
    N.SET_STATE_OF_CLOSEST_DOOR_OF_TYPE(model, ex, ey, ez, false, 0.0, false)
    if not pintuTercatat[model] then
      pintuTercatat[model] = true
      log(string.format("[pintu] dibuka otomatis: model=%d (0x%08X) di %.2f %.2f %.2f", model, model & 0xFFFFFFFF, ex, ey, ez))
    end
  end)
  if not ok and not pintuTercatat.galat then pintuTercatat.galat = true; log("[pintu] galat: " .. tostring(err)) end
end

local rsSegarLagi = 0
local pabrikSegarLagi = 0
local function unlockShops()
  local ped = N.PLAYER_PED_ID()
  local x, y, z = N.GET_ENTITY_COORDS(ped, true)
  for _, name in ipairs(PINTU_TOKO) do
    -- membuka kunci pintu jenis ini yang paling dekat dengan pemain
    N.SET_STATE_OF_CLOSEST_DOOR_OF_TYPE(native.joaat(name), x, y, z, false, 0.0, false)
  end
  for _, m in ipairs(PINTU_KUSTOM) do
    N.SET_STATE_OF_CLOSEST_DOOR_OF_TYPE(type(m) == "number" and m or native.joaat(m), x, y, z, false, 0.0, false)
  end
  bukaPintuDihadap(ped, x, y, z)
  -- rumah sakit Pillbox Hill: interior bawaan GTA (IPL story mode, tanpa ON_ENTER_MP). Dimuat saat dekat.
  if (x - 307.17) ^ 2 + (y + 590.81) ^ 2 < 200.0 ^ 2 then
    local ubah = false
    -- cabut semua tampak luar berpintu tertutup, bukan hanya rc12b_default
    for _, nama in ipairs({ "rc12b_default", "rc12b_fixed", "rc12b_destroyed" }) do
      if truthy_ya(N.IS_IPL_ACTIVE(nama)) then N.REMOVE_IPL(nama); ubah = true; log("[rumahsakit] cabut " .. nama) end
    end
    if not truthy_ya(N.IS_IPL_ACTIVE("rc12b_hospitalinterior")) then
      N.REQUEST_IPL("rc12b_hospitalinterior"); ubah = true
    end
    -- jeda 15 detik: interior tidak boleh disegarkan terus-menerus (berkedip)
    if ubah and GetGameTimer() >= rsSegarLagi then
      rsSegarLagi = GetGameTimer() + 15000
      local id = N.GET_INTERIOR_AT_COORDS(307.17, -590.81, 43.28)
      if id and id ~= 0 then N.REFRESH_INTERIOR(id) end
      log("[rumahsakit] IPL Pillbox diperbarui, interior = " .. tostring(id))
    end
  end
  -- pabrik pakaian Lester (job Penjahit): cabut tampak luar tanpa interior, muat versi yang bisa dimasuki
  if (x - 713.0) ^ 2 + (y + 965.0) ^ 2 < 200.0 ^ 2 then
    local ubah = false
    for _, nama in ipairs({ "id2_14_pre_no_int", "id2_14_post_no_int", "id2_14_during2", "id2_14_on_fire" }) do
      if truthy_ya(N.IS_IPL_ACTIVE(nama)) then N.REMOVE_IPL(nama); ubah = true; log("[penjahit] cabut " .. nama) end
    end
    for _, nama in ipairs({ "id2_14_during_door", "id2_14_during1" }) do
      if not truthy_ya(N.IS_IPL_ACTIVE(nama)) then N.REQUEST_IPL(nama); ubah = true end
    end
    if ubah and GetGameTimer() >= pabrikSegarLagi then
      pabrikSegarLagi = GetGameTimer() + 15000
      local id = N.GET_INTERIOR_AT_COORDS(713.0, -965.0, 30.4)
      if id and id ~= 0 then N.PIN_INTERIOR_IN_MEMORY(id); N.REFRESH_INTERIOR(id) end
      log("[penjahit] IPL pabrik diperbarui, interior = " .. tostring(id))
    end
  end
  -- toko perhiasan Vangelico: interiornya IPL, dimuat saat dekat (dicek ulang karena peta bisa berganti di tengah sesi)
  if (x + 630.07) ^ 2 + (y + 236.33) ^ 2 < 200.0 ^ 2 and not truthy_ya(N.IS_IPL_ACTIVE("post_hiest_unload")) then
    N.REMOVE_IPL("jewel2fake")            -- tampak depan tiruan (toko tertutup / rusak)
    N.REMOVE_IPL("bh1_16_refurb")
    N.REQUEST_IPL("post_hiest_unload")
    local id = N.GET_INTERIOR_AT_COORDS(-630.07, -236.33, 38.06)
    if id and id ~= 0 then N.REFRESH_INTERIOR(id) end
    log("[perhiasan] IPL toko dimuat, interior = " .. tostring(id))
  end
end

-- Trackpad ditahan = push-to-talk (native.ptt, dibaca langsung dari pad oleh mic.c). Selama ditahan dan 0,6 detik
-- sesudahnya, interaction menu dijaga ketat: skripnya dimatikan TIAP FRAME (biasanya tiap 100 ms), kontrolnya
-- dimatikan, dan kalau menu tetap sempat terbuka (menu pause yang tadinya tidak aktif) langsung ditutup.
local pttAktif, pttSampai, pauseAwal, pttLog = false, 0, false, false
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end

local function penjagaTrackpad()
  local t = GetGameTimer()
  local tekan = native.ptt and native.ptt() and true or false
  if tekan then
    if not pttAktif then pauseAwal = ya(N.IS_PAUSE_MENU_ACTIVE()); pttLog = false end
    pttAktif, pttSampai = true, t + 600
  elseif pttAktif and t > pttSampai then
    pttAktif = false
  end
  if not pttAktif then return end
  for _, name in ipairs(SCRIPT_INTERAKSI) do N.TERMINATE_ALL_SCRIPTS_WITH_THIS_NAME(name) end
  for g = 0, 2 do
    N.DISABLE_CONTROL_ACTION(g, 244, true)
    N.DISABLE_CONTROL_ACTION(g, 217, true)
    N.DISABLE_CONTROL_ACTION(g, 218, true)
  end
  if not pauseAwal and ya(N.IS_PAUSE_MENU_ACTIVE()) then
    if not pttLog then
      pttLog = true
      log("roleplay: menu terbuka saat trackpad ditahan (versi " .. tostring(N.GET_CURRENT_FRONTEND_MENU_VERSION()) .. "), ditutup")
    end
    N.SET_FRONTEND_ACTIVE(false)
  end
end

---------------------------------------------------------------- ATM dan beli di warung bawaan GTA: dimatikan
-- Uang dan belanja hanya lewat sistem job.lua (Warung Umum, Pedagang). Tiga lapis supaya tetap mati walau satu lapis meleset:
--   1) skrip bawaan ATM dihentikan terus-menerus (nama di SCRIPT_ATM_TOKO; tambahkan di sini kalau di game masih ada yang jalan)
--   2) tombol aksi (38, 51, 52) dimatikan saat berdiri dekat ATM (prop ATM) atau dekat minimarket bawaan
--   3) ikon minimarket bawaan disembunyikan (lihat TOKO di atas)
-- Pengganti ATM: bank.lua (ATM dan loket bank dari resource new_banking). Pengganti belanja: Warung Umum di job.lua.
-- Toko pakaian, pangkas rambut, tato, senjata, dan bengkel TIDAK ikut dimatikan.
-- shop_controller: skrip story mode yang menghapus kendaraan DLC online (mis. BF400) begitu dinaiki, jadi ikut dimatikan.
-- terjun bebas bawaan (helikopter di pelabuhan): peluncurnya (launcher_basejumpheli) dan aktivitasnya (bj) ikut dimatikan
local SCRIPT_ATM_TOKO = { "atm_trigger", "shop_controller", "launcher_basejumpheli", "launcher_basejumppack", "bj",
  "taxilauncher", "taxiservice", "taxicontroller" }   -- layanan taksi bawaan
local SCRIPT_DIAGNOSA = { "atm_trigger", "shop_controller", "clothes_shop_sp", "clothes_shop_mp", "gunclub_shop", "carmod_shop" }
local MODEL_ATM = { "prop_atm_01", "prop_atm_02", "prop_atm_03", "prop_fleeca_atm" }
local KONTROL_ATM_TOKO = { 38, 51, 52, 175, 190 }   -- 175/190 = D-pad kanan (prompt beli toko bawaan). job.lua membaca IS_DISABLED_CONTROL_*, jadi Warung Umum tetap jalan
local RADIUS_ATM, RADIUS_TOKO = 2.2, 10.0
local TOKO_BAWAAN = {   -- minimarket 24/7, LTD, dan Rob's Liquor: { x, y, z }
  { 25.7, -1347.3, 29.5 }, { -47.0, -1757.5, 29.4 }, { -707.4, -914.3, 19.2 }, { 373.9, 326.9, 103.6 },
  { -1820.5, 792.5, 138.1 }, { -3038.9, 585.9, 7.9 }, { -3241.9, 1001.5, 12.8 }, { 547.4, 2671.7, 42.2 },
  { 1961.5, 3740.7, 32.3 }, { 2678.9, 3280.7, 55.2 }, { 1729.2, 6414.1, 35.0 }, { 1163.4, -323.8, 69.2 },
  { -1222.9, -907.2, 12.3 }, { -1487.5, -379.1, 40.2 }, { -2967.0, 391.5, 15.0 }, { 1135.8, -982.3, 46.4 },
}

local function matikanAtmToko()
  CreateThread(function()                  -- diagnosa sekali: skrip bawaan mana yang sedang jalan (lihat log)
    local ada = {}
    for _, name in ipairs(SCRIPT_DIAGNOSA) do
      local n = N.GET_NUMBER_OF_THREADS_RUNNING_THE_SCRIPT_WITH_THIS_HASH(native.joaat(name))
      if type(n) == "number" and n > 0 then ada[#ada + 1] = name .. "x" .. n end
    end
    log("roleplay: skrip bawaan yang jalan: " .. (#ada > 0 and table.concat(ada, ", ") or "(tidak ada dari daftar)"))
  end)
  CreateThread(function()
    local hashAtm = {}
    for i, nama in ipairs(MODEL_ATM) do hashAtm[i] = native.joaat(nama) end
    local dekat, cek, kantorPolisi = false, 0, false
    while aktif do
      local now = GetGameTimer()
      if now - cek >= 250 then
        cek = now
        for _, name in ipairs(SCRIPT_ATM_TOKO) do N.TERMINATE_ALL_SCRIPTS_WITH_THIS_NAME(name) end
        local x, y, z = N.GET_ENTITY_COORDS(N.PLAYER_PED_ID(), true)
        kantorPolisi = (x - 454.6) ^ 2 + (y + 1017.4) ^ 2 < 70.0 * 70.0
        dekat = false
        for _, h in ipairs(hashAtm) do
          local o = N.GET_CLOSEST_OBJECT_OF_TYPE(x, y, z, RADIUS_ATM, h, false, false, false)
          if o and o ~= 0 then dekat = true; break end
        end
        if not dekat then
          for _, t in ipairs(TOKO_BAWAAN) do
            local dx, dy = x - t[1], y - t[2]
            if dx * dx + dy * dy < RADIUS_TOKO * RADIUS_TOKO then dekat = true; break end
          end
        end
      end
      -- tulisan bawaan GTA ("Not enough cash") di sekitar garasi kantor polisi; script roleplay tidak memakai kotak bantuan
      if kantorPolisi then N.CLEAR_HELP(true) end
      if dekat then
        for _, c in ipairs(KONTROL_ATM_TOKO) do N.DISABLE_CONTROL_ACTION(0, c, true) end
        N.CLEAR_HELP(true)                                  -- hapus tulisan "tekan D-pad kanan" dari toko bawaan
      end
      Wait(0)
    end
  end)
end

local function disableStory()
  matikanAtmToko()
  CreateThread(function() while aktif do unlockShops(); Wait(500) end end)
  CreateThread(function()                  -- misi, tidur/save di rumah, autosave
    while aktif do
      for _, name in ipairs(SCRIPT_STORY) do N.TERMINATE_ALL_SCRIPTS_WITH_THIS_NAME(name) end
      N.SET_RANDOM_EVENT_FLAG(false)
      hideBlips()
      Wait(2000)
    end
  end)
  CreateThread(function()                  -- skrip interaction menu dihentikan terus-menerus
    while aktif do
      for _, name in ipairs(SCRIPT_INTERAKSI) do N.TERMINATE_ALL_SCRIPTS_WITH_THIS_NAME(name) end
      Wait(0)
    end
  end)
  CreateThread(function()                  -- ganti karakter dan HP (quick save) dimatikan
    while aktif do
      N.DISABLE_CONTROL_ACTION(0, 19, true)
      N.DISABLE_CONTROL_ACTION(0, 27, true)
      -- wheel senjata dan wheel radio dimatikan
      for _, c in ipairs(KONTROL_WHEEL) do N.DISABLE_CONTROL_ACTION(0, c, true) end
      N.HIDE_HUD_COMPONENT_THIS_FRAME(19)      -- wheel senjata
      N.HIDE_HUD_COMPONENT_THIS_FRAME(20)
      N.HIDE_HUD_COMPONENT_THIS_FRAME(2)       -- ikon senjata + tulisan peluru bawaan GTA V (pojok kanan atas)
      N.DISPLAY_AMMO_THIS_FRAME(false)
      N.SET_USER_RADIO_CONTROL_ENABLED(false)  -- wheel dan tombol ganti radio
      -- interaction menu (trackpad, tap maupun tahan): matikan di semua grup input
      for g = 0, 2 do
        N.DISABLE_CONTROL_ACTION(g, 244, true)
        N.DISABLE_CONTROL_ACTION(g, 217, true)
        N.DISABLE_CONTROL_ACTION(g, 218, true)
      end
      penjagaTrackpad()
      Wait(0)
    end
  end)
end

---------------------------------------------------------------- menu skin (gaya esx_skin)

-- { kunci, label, default, min, maks (angka/fungsi), jarak kamera, tinggi kamera }
local function last(n) return function() return math.max(n() - 1, 0) end end
local function drawables(c) return last(function() return N.GET_NUMBER_OF_PED_DRAWABLE_VARIATIONS(N.PLAYER_PED_ID(), c) end) end
local function propmax(c) return last(function() return N.GET_NUMBER_OF_PED_PROP_DRAWABLE_VARIATIONS(N.PLAYER_PED_ID(), c) end) end
local function proptex(c, key) return function(v)
  return math.max(N.GET_NUMBER_OF_PED_PROP_TEXTURE_VARIATIONS(N.PLAYER_PED_ID(), c, v[key]) - 1, 0) end end
local function textures(c, key) return function(v)
  return math.max(N.GET_NUMBER_OF_PED_TEXTURE_VARIATIONS(N.PLAYER_PED_ID(), c, v[key]) - 1, 0) end end

local ITEMS = {
  {"face",      "Wajah ibu",          0, 0, 45, 0.7, 0.65},
  {"face2",     "Wajah ayah",         0, 0, 45, 0.7, 0.65},
  {"mix",       "Kemiripan ayah %",  50, 0, 100, 0.7, 0.65},
  {"skin",      "Warna kulit",        0, 0, 45, 0.7, 0.65},
  {"hair_1",    "Rambut",             0, 0, drawables(2), 0.7, 0.65},
  {"hair_2",    "Variasi rambut",     0, 0, textures(2, "hair_1"), 0.7, 0.65},
  {"hair_c1",   "Warna rambut",       0, 0, 63, 0.7, 0.65},
  {"hair_c2",   "Highlight rambut",   0, 0, 63, 0.7, 0.65},
  {"eye",       "Warna mata",         0, 0, 31, 0.5, 0.68},
  {"brow",      "Alis",               0, 0, 33, 0.6, 0.68},
  {"beard",     "Jenggot (-1 = tanpa)", -1, -1, 28, 0.6, 0.65},
  {"age",       "Kerutan (-1 = tanpa)", -1, -1, 14, 0.6, 0.65},
  {"lipstick",  "Lipstik (-1 = tanpa)", -1, -1, 9, 0.6, 0.63},
  {"tshirt_1",  "Kaus dalam",        15, 0, drawables(8), 1.2, 0.25},
  {"tshirt_2",  "Warna kaus",         0, 0, textures(8, "tshirt_1"), 1.2, 0.25},
  {"torso_1",   "Baju / jaket",       0, 0, drawables(11), 1.2, 0.25},
  {"torso_2",   "Warna baju",         0, 0, textures(11, "torso_1"), 1.2, 0.25},
  {"arms",      "Lengan",             0, 0, drawables(3), 1.2, 0.25},
  {"pants_1",   "Celana",             0, 0, drawables(4), 1.3, -0.4},
  {"pants_2",   "Warna celana",       0, 0, textures(4, "pants_1"), 1.3, -0.4},
  {"shoes_1",   "Sepatu",             0, 0, drawables(6), 1.0, -0.8},
  {"shoes_2",   "Warna sepatu",       0, 0, textures(6, "shoes_1"), 1.0, -0.8},
  {"mask_1",    "Topeng",             0, 0, drawables(1), 0.8, 0.65},
  {"bags_1",    "Tas",                0, 0, drawables(5), 1.6, 0.1},
  {"chain_1",   "Kalung / dasi",      0, 0, drawables(7), 1.0, 0.4},
  {"helmet_1",  "Topi (-1 = tanpa)", -1, -1, propmax(0), 0.8, 0.7},
  {"glasses_1", "Kacamata (-1 = tanpa)", -1, -1, propmax(1), 0.6, 0.68},
  -- Komponen tambahan esx_clotheshop (toko_baju.lua). Elemen ke-8 = true: tidak muncul di menu pembuatan karakter,
  -- dan baris database hanya ditulis kalau nilainya bukan bawaan (hemat ukuran paket "W").
  {"decals_1",  "Dekal / emblem",     0, 0, drawables(10), 1.2, 0.25, true},
  {"decals_2",  "Warna dekal",        0, 0, textures(10, "decals_1"), 1.2, 0.25, true},
  {"bproof_1",  "Rompi",              0, 0, drawables(9), 1.2, 0.25, true},
  {"bproof_2",  "Warna rompi",        0, 0, textures(9, "bproof_1"), 1.2, 0.25, true},
  {"mask_2",    "Warna topeng",       0, 0, textures(1, "mask_1"), 0.8, 0.65, true},
  {"bags_2",    "Warna tas",          0, 0, textures(5, "bags_1"), 1.6, 0.1, true},
  {"chain_2",   "Warna kalung / dasi", 0, 0, textures(7, "chain_1"), 1.0, 0.4, true},
  {"helmet_2",  "Warna topi",         0, 0, proptex(0, "helmet_1"), 0.8, 0.7, true},
  {"glasses_2", "Warna kacamata",     0, 0, proptex(1, "glasses_1"), 0.6, 0.68, true},
  {"watches_1", "Jam tangan (-1 = tanpa)", -1, -1, propmax(6), 1.0, 0.1, true},
  {"watches_2", "Warna jam tangan",   0, 0, proptex(6, "watches_1"), 1.0, 0.1, true},
}

local ITEMS_MENU = {}                       -- menu pembuatan karakter: tanpa komponen tambahan
for _, it in ipairs(ITEMS) do if not it[8] then ITEMS_MENU[#ITEMS_MENU + 1] = it end end

-- Urutan pakaian yang disimpan di lemari (esx_clotheshop: skinchanger:loadClothes hanya menyentuh bagian pakaian, bukan wajah)
local KUNCI_BAJU = { "tshirt_1", "tshirt_2", "torso_1", "torso_2", "decals_1", "decals_2", "arms", "pants_1", "pants_2",
  "shoes_1", "shoes_2", "chain_1", "chain_2", "helmet_1", "helmet_2", "glasses_1", "glasses_2", "bproof_1", "bproof_2",
  "mask_1", "mask_2", "bags_1", "bags_2", "watches_1", "watches_2" }
local MAKS_LEMARI = 5                       -- batas outfit tersimpan: paket UDP database dibatasi 1500 byte (lihat udp_recv di shv_lua.c)

local function defaults()
  local v = {}
  for _, it in ipairs(ITEMS) do v[it[1]] = it[3] end
  return v
end

local function applySkin(v, ped)
  local p = ped or N.PLAYER_PED_ID()
  N.SET_PED_HEAD_BLEND_DATA(p, v.face, v.face2, 0, v.skin, v.skin, 0, v.mix/100.0, v.mix/100.0, 0.0, false)
  local function comp(c, d, t) N.SET_PED_COMPONENT_VARIATION(p, c, d, t or 0, 2) end
  comp(2, v.hair_1, v.hair_2); comp(8, v.tshirt_1, v.tshirt_2); comp(11, v.torso_1, v.torso_2)
  comp(3, v.arms); comp(4, v.pants_1, v.pants_2); comp(6, v.shoes_1, v.shoes_2)
  comp(1, v.mask_1, v.mask_2); comp(5, v.bags_1, v.bags_2); comp(7, v.chain_1, v.chain_2)
  comp(9, v.bproof_1, v.bproof_2); comp(10, v.decals_1, v.decals_2)
  N.SET_PED_HAIR_TINT(p, v.hair_c1, v.hair_c2)
  N.SET_HEAD_BLEND_EYE_COLOR(p, v.eye)
  local function overlay(id, i, colorType)
    N.SET_PED_HEAD_OVERLAY(p, id, i < 0 and 255 or i, 1.0)
    if colorType then N.SET_PED_HEAD_OVERLAY_TINT(p, id, colorType, colorType == 1 and v.hair_c1 or 0, 0) end
  end
  overlay(2, v.brow, 1); overlay(1, v.beard, 1); overlay(3, v.age); overlay(8, v.lipstick, 2)
  for _, pr in ipairs({ { 0, v.helmet_1, v.helmet_2 }, { 1, v.glasses_1, v.glasses_2 }, { 6, v.watches_1, v.watches_2 } }) do
    if pr[2] < 0 then N.CLEAR_PED_PROP(p, pr[1]) else N.SET_PED_PROP_INDEX(p, pr[1], pr[2], pr[3], true) end
  end
end

local function encodeSkin(male, v)
  local out = { "male=" .. (male and 1 or 0) }
  for _, it in ipairs(ITEMS) do
    if not (it[8] and v[it[1]] == it[3]) then out[#out+1] = it[1] .. "=" .. v[it[1]] end
  end
  if lemariNow then                                                -- lemari pakaian (toko_baju.lua): lem_N=<nilai,...> dan lemn_N=<nama>
    for i, o in ipairs(lemariNow) do
      local val = {}
      for j, k in ipairs(KUNCI_BAJU) do val[j] = o.v[k] or 0 end
      out[#out+1] = "lem_" .. i .. "=" .. table.concat(val, ",")
      out[#out+1] = "lemn_" .. i .. "=" .. o.nama
    end
  end
  if namaPemain and namaPemain ~= "" then out[#out+1] = "name=" .. namaPemain end   -- dibaca decodeSkin: diabaikan, aman
  if ROLEPLAY.lahir and ROLEPLAY.tinggi then out[#out+1] = "lahir=" .. ROLEPLAY.lahir; out[#out+1] = "tinggi=" .. ROLEPLAY.tinggi end   -- identitas.lua
  if statusNow then out[#out+1] = "lapar=" .. statusNow.lapar; out[#out+1] = "haus=" .. statusNow.haus end
  if jobNow then out[#out+1] = "job=" .. jobNow.job; out[#out+1] = "uang=" .. jobNow.uang; out[#out+1] = "grade=" .. (jobNow.grade or 0) end
  if jobNow and (jobNow.asal or 0) > 0 then out[#out+1] = "asal=" .. jobNow.asal; out[#out+1] = "asalgrade=" .. (jobNow.asalGrade or 0) end
  if bankNow then out[#out+1] = "bank=" .. bankNow end
  if (ROLEPLAY.pajakNow or 0) > 0 then out[#out+1] = "pajak=" .. ROLEPLAY.pajakNow end                   -- pajak.lua
  if (ROLEPLAY.pajakHutang or 0) > 0 then out[#out+1] = "pajak_hutang=" .. ROLEPLAY.pajakHutang end
  if (ROLEPLAY.penjaraNow or 0) > 0 then out[#out+1] = "penjara=" .. ROLEPLAY.penjaraNow end   -- sisa menit (penjara.lua)
  if ROLEPLAY.simNow then out[#out+1] = "sim=" .. ROLEPLAY.simNow end     -- SIM (sim.lua), bitmask
  if ROLEPLAY._tatoNow and #ROLEPLAY._tatoNow > 0 then out[#out+1] = "tato=" .. table.concat(ROLEPLAY._tatoNow, ",") end   -- nomor tato (tato.lua), maks 20
  if ROLEPLAY.kuisNow then out[#out+1] = "kuis_rp=1" end                 -- sudah lulus kuesioner + starter pack (kuis_rp.lua)
  if izinNow ~= nil then out[#out+1] = "izin_senjata=" .. (izinNow and 1 or 0) end   -- kartu ijin senjata (toko_senjata.lua); kunci ini masuk players.json
  if kendNow then                                                  -- kendaraan milik (vehicleshop.lua): kend_N=model, plat_N=plat, wrn_N=warna
    for i, k in ipairs(kendNow) do
      out[#out+1] = "kend_" .. i .. "=" .. k.model
      out[#out+1] = "plat_" .. i .. "=" .. k.plat
      out[#out+1] = "wrn_" .. i .. "=" .. k.warna
      if k.bbm then out[#out+1] = "bbm_" .. i .. "=" .. k.bbm end   -- isi bensin saat terakhir masuk garasi (0..100)
      if k.rsk then out[#out+1] = "rsk_" .. i .. "=" .. k.rsk end   -- kerusakan saat terakhir masuk garasi: mesin,bodi,tangki
      if (k.luar or 0) == 1 then out[#out+1] = "luar_" .. i .. "=1" end   -- mobil sedang di luar garasi; kalau server mati, masuk Asuransi
    end
  end
  if invNow then                                                   -- inventory: satu baris "inv_<kode>=<jumlah>" per item
    local kode = {}
    for k, n in pairs(invNow) do if n > 0 and k:match("^[a-z0-9]+$") then kode[#kode+1] = k end end
    table.sort(kode)
    for _, k in ipairs(kode) do out[#out+1] = "inv_" .. k .. "=" .. math.min(invNow[k], 9999) end
  end
  if senjataNow then                                               -- senjata: satu baris "wp_<nama>=<peluru>" per senjata (maks 3)
    local kode = {}
    for k in pairs(senjataNow) do if k:match("^[a-z0-9_]+$") then kode[#kode+1] = k end end
    table.sort(kode)
    for i, k in ipairs(kode) do
      if i > 3 then break end
      out[#out+1] = "wp_" .. k .. "=" .. math.max(0, math.min(math.floor(senjataNow[k]), 9999))
    end
  end
  return table.concat(out, "\n")
end

local function decodeSkin(d)
  if not d then return nil end
  local v, male = defaults(), d:match("male=(%d)")
  if not male then return nil end
  for k, n in d:gmatch("([%w_]+)=(%-?%d+)") do if v[k] then v[k] = math.tointeger(tonumber(n)) end end
  return male == "1", v
end

-- bentuk ringkas untuk dikirim ke teman: "male,nilai1,nilai2,..." sesuai urutan ITEMS
local function ringkasSkin(male, v)
  local out = { male and 1 or 0 }
  for _, it in ipairs(ITEMS) do out[#out + 1] = v[it[1]] end
  return table.concat(out, ",")
end

local function bacaRingkas(str)
  local vals = {}
  for x in str:gmatch("[^,]+") do
    local n = math.tointeger(tonumber(x))
    if not n then return nil end
    vals[#vals + 1] = n
  end
  if #vals ~= #ITEMS + 1 then return nil end
  local v = defaults()
  for i, it in ipairs(ITEMS) do v[it[1]] = vals[i + 1] end
  return vals[1] == 1, v
end

-- Baju DLC (mis. jaket DECEIVER) yang dipasang sebelum modelnya termuat tidak tergambar (badan kosong) sampai diganti.
-- Jadi: minta game memuat modelnya, lalu lepas sebentar dan pasang lagi. Diulang beberapa kali sesudah masuk.
-- ambil() mengembalikan ped dan skin yang seharusnya terpasang.
GH.segar = {}
function GH.segarBaju(kunci, ambil)
  local giliran = (GH.segar[kunci] or 0) + 1     -- panggilan baru menggantikan yang lama (mis. ped dibuat ulang)
  GH.segar[kunci] = giliran
  CreateThread(function()
    for _, jeda in ipairs({ 1000, 3000, 8000, 15000, 30000 }) do
      Wait(jeda)
      if GH.segar[kunci] ~= giliran then return end
      log("roleplay: segarBaju " .. tostring(kunci))
      local p, v = ambil()
      if not (p and v and exists(p)) then break end
      if not ROLEPLAY.menuSkin then
        N.SET_PED_PRELOAD_VARIATION_DATA(p, 11, v.torso_1, v.torso_2)
        local t = GetGameTimer()
        while GetGameTimer() - t < 5000 do
          local r = N.HAS_PED_PRELOAD_VARIATION_DATA_FINISHED(p)
          if r == true or (type(r) == "number" and r ~= 0) then break end
          Wait(0)
        end
        p, v = ambil()                              -- bisa berubah selama menunggu
        if not (p and v and exists(p)) then break end
        local r = N.HAS_PED_PRELOAD_VARIATION_DATA_FINISHED(p)
        if r == true or (type(r) == "number" and r ~= 0) then     -- belum termuat: coba lagi di putaran berikutnya
        -- lepas-pasang baju terlihat seperti kedip: cukup SEKALI untuk ped + baju yang sama
        local tanda = p .. "/" .. v.torso_1 .. "/" .. v.torso_2
        GH.sudahSegar = GH.sudahSegar or {}
        if GH.sudahSegar[kunci] == tanda then N.RELEASE_PED_PRELOAD_VARIATION_DATA(p); break end
        N.SET_PED_COMPONENT_VARIATION(p, 11, 15, 0, 2)
        Wait(100)
        p, v = ambil()
        if not (p and v and exists(p)) then break end
        N.SET_PED_COMPONENT_VARIATION(p, 11, v.torso_1, v.torso_2, 2)
        N.RELEASE_PED_PRELOAD_VARIATION_DATA(p)
        GH.sudahSegar[kunci] = tanda
        break
        end
      end
    end
  end)
end

terapkanSkinTeman = function(p, model, raw)
  local male, v = bacaRingkas(raw)
  if not v then return end
  local m = signed(model & 0xFFFFFFFF)
  if (male and m ~= signed(MODEL_PRIA)) or (not male and m ~= signed(MODEL_WANITA)) then return end   -- bukan karakter freemode
  applySkin(v, p)
  GH.segarBaju(p, function() return p, v end)
end

-- Pasang baju pemain lain bisa gagal (ped baru dibuat / baju belum termuat) atau tertimpa. Cek tiap 1,5 detik bagian yang
-- terpasang di pednya; yang tidak sama dengan kiriman dia (termasuk seragam dinas) dipasang lagi.
GH.KOMP_CEK = { { 8, "tshirt_1", "tshirt_2" }, { 11, "torso_1", "torso_2" }, { 3, "arms" }, { 4, "pants_1", "pants_2" },
  { 6, "shoes_1", "shoes_2" }, { 1, "mask_1", "mask_2" }, { 5, "bags_1", "bags_2" }, { 7, "chain_1", "chain_2" },
  { 9, "bproof_1", "bproof_2" }, { 10, "decals_1", "decals_2" } }
function GH.cekBaju(P, now)
  if not (P.skinRaw and P.skinTerapan == P.skinRaw) or (P.lepas or 0) ~= 0 then return end   -- lepas: sengaja dibuka lewat menu Pakaian
  if now - (P.bajuCek or 0) < 1500 then return end
  P.bajuCek = now
  local male, v = bacaRingkas(P.skinRaw)
  if not v or signed(P.pedModel & 0xFFFFFFFF) ~= signed(male and MODEL_PRIA or MODEL_WANITA) then return end
  local beda = false
  for _, c in ipairs(GH.KOMP_CEK) do
    local d, t = v[c[2]], c[3] and v[c[3]] or 0
    local dp = tonumber(N.GET_PED_DRAWABLE_VARIATION(P.ped, c[1]))
    local tp = tonumber(N.GET_PED_TEXTURE_VARIATION(P.ped, c[1]))
    if dp ~= d or tp ~= t then
      if P.bajuLog ~= P.skinRaw then
        P.bajuLog = P.skinRaw
        log("roleplay: baju pemain lain beda, komponen " .. c[1] .. " harusnya " .. d .. "/" .. t .. " terpasang " .. tostring(dp) .. "/" .. tostring(tp))
      end
      N.SET_PED_COMPONENT_VARIATION(P.ped, c[1], d, t, 2)
      beda = true
    end
  end
  if beda then P.tatoTerapan = nil end
end

-- Seragam kerja (pekerjaan.lua): penimpa tampilan SEMENTARA di atas karakter. curSkin tetap pakaian aslinya, jadi yang disimpan ke PC
-- (encodeSkin) tidak pernah berisi seragam; pemain lain melihat seragam lewat kirimSkin().
local seragam
local function skinEfektif()
  if not (curSkin and seragam) then return curSkin end
  local v = {}
  for k, x in pairs(curSkin) do v[k] = x end
  local u = seragam[curMale and "m" or "f"] or {}
  for k, x in pairs(u) do v[k] = x end
  for k in pairs(u) do                           -- seragam mengganti barang tanpa warna: warna lama tidak cocok, kembalikan ke 0
    local dasar = k:match("^(.+)_1$")
    if dasar and u[dasar .. "_2"] == nil and v[dasar .. "_2"] ~= nil then v[dasar .. "_2"] = 0 end
  end
  return v
end

local kirimSkin
do
-- Baca pakaian yang BENAR-BENAR terpasang di pedku sekarang (rambut, kaus, baju, lengan, celana, sepatu, topeng, tas, kalung,
-- topi, kacamata), jadi apa pun yang mengganti pakaian (menu Pakaian, seragam, script lain) ikut terkirim ke pemain lain.
-- Wajah / warna kulit / overlay tetap dari curSkin (tidak bisa dibaca balik dengan aman).
local function bil(x) x = tonumber(x); return x and math.floor(x) or nil end
local KOMP_LIVE = { { "hair_1", "hair_2", 2 }, { "tshirt_1", "tshirt_2", 8 }, { "torso_1", "torso_2", 11 },
                    { "pants_1", "pants_2", 4 }, { "shoes_1", "shoes_2", 6 }, { "mask_1", "mask_2", 1 },
                    { "bags_1", "bags_2", 5 }, { "chain_1", "chain_2", 7 }, { "bproof_1", "bproof_2", 9 },
                    { "decals_1", "decals_2", 10 } }
local KOMP_POLOS = { { "arms", 3 } }
local PROP_LIVE  = { { "helmet_1", 0, "helmet_2" }, { "glasses_1", 1, "glasses_2" }, { "watches_1", 6, "watches_2" } }
local function skinLive()
  local dasar = skinEfektif()
  if not dasar then return nil end
  local me = N.PLAYER_PED_ID()
  local m = signed(N.GET_ENTITY_MODEL(me) & 0xFFFFFFFF)
  if m ~= signed(MODEL_PRIA) and m ~= signed(MODEL_WANITA) then return dasar end   -- bukan karakter freemode
  local v = {}
  for k, x in pairs(dasar) do v[k] = x end
  for _, c in ipairs(KOMP_LIVE) do
    local a, b = bil(N.GET_PED_DRAWABLE_VARIATION(me, c[3])), bil(N.GET_PED_TEXTURE_VARIATION(me, c[3]))
    if a and b and a >= 0 and b >= 0 then v[c[1]], v[c[2]] = a, b end
  end
  for _, c in ipairs(KOMP_POLOS) do
    local a = bil(N.GET_PED_DRAWABLE_VARIATION(me, c[2]))
    if a and a >= 0 then v[c[1]] = a end
  end
  for _, c in ipairs(PROP_LIVE) do
    local a = bil(N.GET_PED_PROP_INDEX(me, c[2]))
    if a then
      v[c[1]] = a                              -- -1 = tidak memakai
      if a >= 0 then
        local t = bil(N.GET_PED_PROP_TEXTURE_INDEX(me, c[2]))
        if t and t >= 0 then v[c[3]] = t end
      end
    end
  end
  return v
end

local skinKirimRaw, skinKirimAt = nil, -100000
kirimSkin = function(paksa)
  if not (aktif and idPemain and curSkin) then return end
  local raw = ringkasSkin(curMale, skinLive())
  local now = GetGameTimer()
  if not paksa and raw == skinKirimRaw and now - skinKirimAt < SKIN_MS then return end   -- tidak berubah: cukup tiap SKIN_MS
  skinKirimRaw, skinKirimAt = raw, now
  native.udp_send(MAGIC .. "V" .. idPemain .. " " .. raw)
end
end

-- t = { m = {kunci = nilai}, f = {...} } atau nil (lepas). Dipanggil pekerjaan.lua saat duty ON / OFF.
function ROLEPLAY.pasangSeragam(t)
  seragam = t
  if not (aktif and curSkin) then return end
  local m = signed(N.GET_ENTITY_MODEL(N.PLAYER_PED_ID()) & 0xFFFFFFFF)
  if m ~= signed(MODEL_PRIA) and m ~= signed(MODEL_WANITA) then return end     -- bukan karakter freemode
  applySkin(skinEfektif())
  kirimSkin(true)
end
function ROLEPLAY.lepasSeragam() ROLEPLAY.pasangSeragam(nil) end
function ROLEPLAY.berseragam() return seragam ~= nil end
function ROLEPLAY.pakaianDipakai()                          -- tampilan sekarang, termasuk seragam (ruang ganti dinas)
  local v, t = skinEfektif(), {}
  if not v then return nil end
  for k, x in pairs(v) do t[k] = x end
  return t
end

---------------------------------------------------------------- database pemain di PC
-- kirim lalu tunggu balasan; diulang karena UDP bisa hilang
local function ask(msg, want)
  for _ = 1, 8 do
    native.udp_send(msg)
    local t = GetGameTimer()
    while GetGameTimer() - t < 700 do
      local d = native.udp_recv()
      if d and d:sub(1, 6) == MAGIC and want:find(d:sub(7, 7), 1, true) then
        return d:sub(7, 7), d:sub(8)
      end
      Wait(0)
    end
  end
  return nil
end

-- Cek build ke server SEBELUM minta ID. Kirim "E<build>", balasan "E1 <min>" = boleh, "E0 <min>" = build terlalu lama.
-- Build lama (sebelum fitur ini ada) tidak mengirim "E" sama sekali, jadi server tidak akan melayaninya.
-- return true | false, "lama" + build minimal | false, "server" (tidak membalas)
local function cekBuild()
  local kind, isi = ask(MAGIC .. "E" .. BUILD, "E")
  if not kind then return false, "server" end
  local ok, min = isi:match("^(%d)%s*(%d*)")
  if ok == "1" then return true, nil, nil, isi:match("^%d%s+%d*%s+(%x+)") end    -- balasan relay: "1 <min> <ID sesi relay>"
  return false, "lama", tonumber(min)
end

-- ID pemain berasal dari konsolnya sendiri (native.idmesin). Tidak ada file ID di PS4; database hanya di PC.
local function idSah(x) return type(x) == "string" and #x == 16 and x:match("^%x+$") ~= nil end

-- return id, alasan. alasan = "konsol" (ID konsol tidak terbaca) atau "server" (relay tidak membalas)
local function ambilId()
  local mesin
  -- ID konsol kadang belum siap saat script baru jalan: coba ulang tanpa MAC. Kalau MAC dipakai terlalu
  -- cepat, ID-nya beda dari boot sebelumnya dan pemain dianggap baru (karakter dibuat lagi).
  for i = 1, 20 do
    mesin = native.idmesin(false)
    if idSah(mesin) then break end
    log("roleplay: ID konsol belum terbaca, coba " .. i .. "/20")
    local t = GetGameTimer()
    while GetGameTimer() - t < 500 do Wait(0) end
  end
  if not idSah(mesin) then mesin = native.idmesin(true) end   -- terakhir: cadangan MAC
  if not idSah(mesin) then log("roleplay: ID konsol tidak terbaca"); return nil, "konsol" end
  local kind, id = ask(MAGIC .. "I" .. mesin, "I")
  if kind and idSah(id) then return id:lower() end
  log("roleplay: relay tidak membalas permintaan ID")
  return nil, "server"
end

-- udp_send memotong paket di 1400 byte (shv_lua.c). Data karakter yang lebih panjang dikirim per potongan:
-- "w<id> <cap> <ke> <jumlah>\n<isi>", digabung lagi oleh relay, dibalas "K" kalau lengkap.
ROLEPLAY._POTONG = 1200
function ROLEPLAY._paketSimpan(id, data)
  local P = ROLEPLAY._POTONG
  if #data <= P then return { MAGIC .. "W" .. id .. "\n" .. data } end
  ROLEPLAY._cap = ((ROLEPLAY._cap or math.floor(GetGameTimer())) + 1) % 1000000000
  local n, t = (#data + P - 1) // P, {}
  for i = 1, n do
    t[i] = MAGIC .. "w" .. id .. " " .. ROLEPLAY._cap .. " " .. i .. " " .. n .. "\n" .. data:sub((i - 1) * P + 1, i * P)
  end
  return t
end
function ROLEPLAY._kirimSimpan(id, data)
  for _, p in ipairs(ROLEPLAY._paketSimpan(id, data)) do native.udp_send(p) end
end

local function saveSkin(id, male, v)
  curMale, curSkin = male, v
  local data = encodeSkin(male, v)
  local paket, ok = ROLEPLAY._paketSimpan(id, data), false
  for _ = 1, 3 do
    for i = 1, #paket - 1 do native.udp_send(paket[i]) end
    if ask(paket[#paket], "K") then ok = true; break end
  end
  if ok then
    log("roleplay: karakter tersimpan di PC")
  else
    native.notify("roleplay: PC tidak merespons\nkarakter belum tersimpan")
  end
end

-- nama hanya huruf, angka, spasi, titik, strip, garis bawah; maks 16 karakter
local function bersihkanNama(t)
  t = tostring(t or ""):gsub("[^%w _%-%.]", "")
  t = t:gsub("^%s+", ""):gsub("%s+$", "")
  return t:sub(1, 16)
end

local function bacaNama(d)
  local n = d and d:match("\nname=([^\n]*)")
  n = bersihkanNama(n)
  -- nama berisi angka dianggap belum punya nama: pemain diminta mengisi identitas lagi saat masuk
  return n ~= "" and not n:match("%d") and n or nil
end

local function bacaStatus(d)
  local l = d and tonumber(d:match("\nlapar=(%d+)"))
  local h = d and tonumber(d:match("\nhaus=(%d+)"))
  if l and h then return { lapar = math.min(l, 100), haus = math.min(h, 100) } end
end

local function bacaInv(d)
  if not d then return nil end
  local t = {}
  for k, n in d:gmatch("\ninv_([a-z0-9]+)=(%d+)") do t[k] = math.min(tonumber(n), 9999) end
  return t
end

local function bacaIzin(d)
  return d ~= nil and d:match("\nizin_senjata=1") ~= nil
end

local function bacaSenjata(d)
  local t = {}
  if d then for k, n in d:gmatch("\nwp_([a-z0-9_]+)=(%d+)") do t[k] = math.min(tonumber(n), 9999) end end
  return t
end

local function bacaJob(d)
  local j = d and tonumber(d:match("\njob=(%d+)"))
  local u = d and tonumber(d:match("\nuang=(%d+)"))
  local g = d and tonumber(d:match("\ngrade=(%d+)"))
  local a = d and tonumber(d:match("\nasal=(%d+)"))              -- job whitelist semula (Job Center)
  local ag = d and tonumber(d:match("\nasalgrade=(%d+)"))
  if j and u then return { job = math.min(j, 99), uang = math.min(u, 999999999), grade = math.min(g or 0, 99),
                           asal = math.min(a or 0, 99), asalGrade = math.min(ag or 0, 99) } end
end

-- tato milik: baris "tato=12,45,300" (nomor di tato_data.lua)
function ROLEPLAY._bacaTato(d)
  local raw = d and d:match("\ntato=([%d,]+)")
  if not raw then return nil end
  local t = {}
  for n in raw:gmatch("%d+") do
    local i = math.tointeger(tonumber(n))
    if i and #t < 20 then t[#t + 1] = i end
  end
  return t
end

local function bacaBank(d)
  local b = d and tonumber(d:match("\nbank=(%d+)"))
  if b then return math.min(b, 999999999) end
end

-- kendaraan milik: baris "kend_N=model", "plat_N=plat", "wrn_N=warna", dan "luar_N=1" kalau sedang di luar garasi (N = 1..20)
local function bacaKend(d)
  if not d then return nil end
  local t = {}
  for i = 1, 20 do
    local m = tonumber(d:match("\nkend_" .. i .. "=(%d+)"))
    local p = tonumber(d:match("\nplat_" .. i .. "=(%d+)"))
    local w = tonumber(d:match("\nwrn_" .. i .. "=(%d+)"))
    local lr = tonumber(d:match("\nluar_" .. i .. "=(%d+)"))
    local bb = tonumber(d:match("\nbbm_" .. i .. "=(%d+)"))
    local rs = d:match("\nrsk_" .. i .. "=([%d,]+)")
    if m and p then t[#t + 1] = { rsk = rs, bbm = bb and math.min(math.tointeger(bb), 100), model = math.tointeger(m), plat = math.tointeger(p), warna = math.tointeger(w or 0) or 0, luar = (lr == 1) and 1 or 0 } end
  end
  return t
end

-- lemari pakaian: baris "lem_N=<nilai,...>" (urutan KUNCI_BAJU) dan "lemn_N=<nama>" (N = 1..MAKS_LEMARI)
local function bacaLemari(d)
  if not d then return nil end
  local t = {}
  for i = 1, MAKS_LEMARI do
    local csv = d:match("\nlem_" .. i .. "=([%-%d,]+)")
    local nama = d:match("\nlemn_" .. i .. "=([^\n]*)")
    if csv and nama then
      local v, j = {}, 0
      for x in csv:gmatch("[^,]+") do
        j = j + 1
        local n = math.tointeger(tonumber(x))
        if not (n and KUNCI_BAJU[j]) then v = nil; break end
        v[KUNCI_BAJU[j]] = n
      end
      if v and j == #KUNCI_BAJU then t[#t + 1] = { nama = nama:sub(1, 16), v = v } end
    end
  end
  return t
end

function ROLEPLAY.kendAwal() return kendAwal end
-- dipanggil vehicleshop.lua tiap kepemilikan kendaraan berubah: ikut tersimpan di database PC bersama data karakter
function ROLEPLAY.simpanKend(daftar)
  kendNow = {}
  for i, k in ipairs(daftar or {}) do kendNow[i] = { model = k.model, plat = k.plat, warna = k.warna, luar = k.luar, bbm = k.bbm, rsk = k.rsk } end
  if not (aktif and curSkin and idPemain) then return end
  ROLEPLAY._kirimSimpan(idPemain, encodeSkin(curMale, curSkin))
end

-- SIM (sim.lua): ikut tersimpan di database PC bersama data karakter
function ROLEPLAY.simAwal() return ROLEPLAY.simNow or 0 end
function ROLEPLAY.simpanSIM(v)
  ROLEPLAY.simNow = math.max(0, math.floor(v))
  if not (aktif and curSkin and idPemain) then return end
  ROLEPLAY._kirimSimpan(idPemain, encodeSkin(curMale, curSkin))
end
function ROLEPLAY.simpanPenjara(menit)
  ROLEPLAY.penjaraNow = math.max(0, math.floor(menit))
  if not (aktif and curSkin and idPemain) then return end
  ROLEPLAY._kirimSimpan(idPemain, encodeSkin(curMale, curSkin))
end
function ROLEPLAY.jobAwal() return jobAwal end
function ROLEPLAY.bankAwal() return bankAwal end
-- dipanggil bank.lua tiap saldo bank berubah: ikut tersimpan di database PC bersama data karakter
function ROLEPLAY.simpanBank(saldo)
  bankNow = math.max(0, math.floor(saldo))
  if not (aktif and curSkin and idPemain) then return end
  ROLEPLAY._kirimSimpan(idPemain, encodeSkin(curMale, curSkin))
end
-- dipanggil pajak.lua: waktu tagihan terakhir dan tunggakan pajak kendaraan
function ROLEPLAY.simpanPajak(waktu, hutang)
  ROLEPLAY.pajakNow, ROLEPLAY.pajakHutang = waktu, hutang
  if not (aktif and curSkin and idPemain) then return end
  ROLEPLAY._kirimSimpan(idPemain, encodeSkin(curMale, curSkin))
end
function ROLEPLAY.invAwal() return invAwal end
function ROLEPLAY.senjataAwal() return senjataAwal or {} end
function ROLEPLAY.siap() return karakterSiap end
function ROLEPLAY.izinAwal() return izinAwal end
-- kuesioner roleplay (kuis_rp.lua): tanda lulus ikut tersimpan di database PC bersama data karakter (baris "kuis_rp=1")
function ROLEPLAY.sudahKuis() return ROLEPLAY.kuisNow == true end
function ROLEPLAY.simpanKuis()
  ROLEPLAY.kuisNow = true
  if not (aktif and curSkin and idPemain) then return end
  ROLEPLAY._kirimSimpan(idPemain, encodeSkin(curMale, curSkin))
end
-- simpan kartu ijin senjata ke database PC (satu paket "W" bersama data karakter); dipanggil toko_senjata.lua tiap berubah
function ROLEPLAY.simpanIzin(v)
  izinNow = v and true or false
  if not (aktif and curSkin and idPemain) then return end
  ROLEPLAY._kirimSimpan(idPemain, encodeSkin(curMale, curSkin))
end
-- simpan senjata yang dibawa ke database PC (satu paket "W" bersama data karakter); dipanggil inventory.lua tiap berubah
function ROLEPLAY.simpanSenjata(t)
  senjataNow = {}
  for k, n in pairs(t or {}) do senjataNow[k] = n end
  senjataAwal = senjataNow              -- pemulihan setelah sekarat memakai daftar terbaru, bukan daftar saat masuk
  if not (aktif and curSkin and idPemain) then return end
  ROLEPLAY._kirimSimpan(idPemain, encodeSkin(curMale, curSkin))
end
-- simpan inventory ke database PC (satu paket "W" bersama data karakter); dipanggil inventory.lua tiap isi berubah
function ROLEPLAY.simpanInv(stok)
  invNow = {}
  for k, n in pairs(stok or {}) do invNow[k] = n end
  if not (aktif and curSkin and idPemain) then return end
  ROLEPLAY._kirimSimpan(idPemain, encodeSkin(curMale, curSkin))
end

-- tato (tato.lua): daftar nomor tato dimuat dari database PC dan disimpan lagi tiap berubah (satu paket "W" bersama data karakter)
function ROLEPLAY.tatoAwal() return ROLEPLAY._tatoAwal or {} end
function ROLEPLAY.simpanTato(daftar)
  local t = {}
  for i, n in ipairs(daftar or {}) do
    if i > 20 then break end
    t[#t + 1] = math.floor(n)
  end
  ROLEPLAY._tatoNow = t
  if not (aktif and curSkin and idPemain) then return end
  ROLEPLAY._kirimSimpan(idPemain, encodeSkin(curMale, curSkin))
end

-- dipanggil job.lua tiap job / uang berubah: ikut tersimpan di database PC bersama data karakter
function ROLEPLAY.simpanJob(job, uang, grade, asal, asalGrade)
  jobNow = { job = math.floor(job), uang = math.max(0, math.floor(uang)), grade = math.max(0, math.floor(grade or 0)),
             asal = math.floor(asal or 0), asalGrade = math.floor(asalGrade or 0) }
  if not (aktif and curSkin and idPemain) then return end
  ROLEPLAY._kirimSimpan(idPemain, encodeSkin(curMale, curSkin))
end

-- pesan job ke teman (medis, borgol, bayar, dst). Relay meneruskannya apa adanya.
function ROLEPLAY.kirimResource(nomor) if aktif then native.udp_send(MAGIC .. "R" .. nomor) end end
function ROLEPLAY.kirimFile(nama, nomor) if aktif then native.udp_send(MAGIC .. "f" .. nama .. " " .. nomor) end end
function ROLEPLAY.kirimGerak(payload) if aktif and idPemain then native.udp_send(MAGIC .. "G" .. idPemain .. " " .. payload) end end
-- laporan mobil pribadi (parkir / dikendarai / dihapus) ke relay; dipakai mobil_dunia.lua
-- damage ke pemain lain "<id korban> <p|v> <a> <b> <c>" dan kondisi mobil yang kusetir "<mesin> <bodi> <tangki>"; dipakai pvp.lua
function ROLEPLAY.kirimDamage(payload) if aktif and idPemain then native.udp_send(MAGIC .. "d" .. idPemain .. " " .. payload) end end
function ROLEPLAY.kirimKondisi(payload) if aktif and idPemain then native.udp_send(MAGIC .. "k" .. idPemain .. " " .. payload) end end
-- perintah bagasi kendaraan ke relay (inventory.lua): "v|c <kunci> <seq>" atau "s|t <kunci> <kode> <jumlah> <seq>"
function ROLEPLAY.kirimBagasi(payload) if aktif and idPemain then native.udp_send(MAGIC .. "b" .. idPemain .. " " .. payload) end end
-- perintah society ke relay (job.lua): "m <job>", "d <job> <jumlah>", "w <job> <jumlah>", "l <job> <halaman>", "o <job>", "s <job> <id> <grade>"
function ROLEPLAY.kirimMotel(payload) if aktif and idPemain then native.udp_send(MAGIC .. "m" .. idPemain .. " " .. payload) end end
function ROLEPLAY.kirimRumah(payload) if aktif and idPemain then native.udp_send(MAGIC .. "p" .. idPemain .. " " .. payload) end end
function ROLEPLAY.kirimAdmin(payload) if aktif and idPemain then native.udp_send(MAGIC .. "a" .. idPemain .. " " .. payload) end end
function ROLEPLAY.kirimRadio(payload) if aktif and idPemain then native.udp_send(MAGIC .. "r" .. idPemain .. " " .. payload) end end
function ROLEPLAY.kirimBoombox(payload) if aktif and idPemain then native.udp_send(MAGIC .. "z" .. idPemain .. " " .. payload) end end
function ROLEPLAY.kirimMDT(payload) if aktif and idPemain then native.udp_send(MAGIC .. "i" .. idPemain .. " " .. payload) end end
function ROLEPLAY.kirimSociety(payload) if aktif and idPemain then native.udp_send(MAGIC .. "s" .. idPemain .. " " .. payload) end end
-- perintah ponsel ke relay (phone.lua): "n", "m <nomor>|<teks>", "c <nomor>", ... (lihat phone_server.py)
function ROLEPLAY.kirimPonsel(payload) if aktif and idPemain then native.udp_send(MAGIC .. "H" .. idPemain .. " " .. payload) end end
-- kendaraan yang sedang disetir pemain lain { {idSopir, entitas}, ... } (modif.lua)
function ROLEPLAY.mobilTeman()
  local t = {}
  for id, P in pairs(pemain) do if P.veh then t[#t + 1] = { id, P.veh } end end
  return t
end
function ROLEPLAY.kirimMobil(payload) if aktif and idPemain then native.udp_send(MAGIC .. "U" .. idPemain .. " " .. payload) end end
function ROLEPLAY.kirimCurang(isi) if aktif and idPemain then native.udp_send(MAGIC .. "q" .. idPemain .. " " .. isi) end end   -- anticheat.lua
function ROLEPLAY.kirimChat(jenis, msg) if aktif and idPemain then native.udp_send(MAGIC .. "T" .. idPemain .. " " .. jenis .. " " .. msg) end end   -- jenis: "b" bisik, "i" iklan
-- tujuan: ID pemain, "*" (semua pemain), "~" (pemain yang melihatku). Tanpa tujuan: pengirim pesan yang sedang dibalas,
-- kalau tidak ada: pemain terdekat.
function ROLEPLAY.kirimJob(msg, tujuan)
  if not (aktif and idPemain) then return end
  tujuan = tujuan or balasKe or (terdekat and terdekat.remote and terdekat.id)
  if not tujuan then return end
  native.udp_send(MAGIC .. "J" .. idPemain .. " " .. tujuan .. " " .. msg)
end

-- simpan lapar/haus ke database PC (satu paket "W" bersama data karakter), tanpa menunggu balasan
function ROLEPLAY.simpanStatus(lapar, haus)
  statusNow = { lapar = math.floor(lapar + 0.5), haus = math.floor(haus + 0.5) }
  if not (aktif and curSkin and idPemain) then return end
  local data = encodeSkin(curMale, curSkin)
  ROLEPLAY._kirimSimpan(idPemain, data)
end

-- udp_recv hanya menampung 1500 byte: data karakter panjang diambil per potongan ("l<id> <ke>")
function ROLEPLAY._muatPotongan(id)
  local bagian, ke, jumlah = {}, 1, 1
  while ke <= jumlah do
    local isi
    for _ = 1, 5 do
      local kind, d = ask(MAGIC .. "l" .. id .. " " .. ke, "l")
      if kind then
        local i, n, x = d:match("^(%d+) (%d+)\n(.*)$")
        if tonumber(i) == ke then jumlah, isi = tonumber(n), x; break end
      end
    end
    if not isi then return nil end
    bagian[ke], ke = isi, ke + 1
  end
  return table.concat(bagian)
end

-- return online, male, skin (skin nil kalau pemain baru)
local function loadSkin(id)
  local kind, data = ask(MAGIC .. "L" .. id, "DNQ")
  if not kind then return false end                       -- server mati: tidak boleh masuk
  if kind == "Q" then dikick = true; ROLEPLAY.badai = data == "badai"; return false end     -- masa kick / Mode Badai
  if kind == "D" then
    if #data >= 1300 then                               -- mungkin terpotong: ambil utuh. Gagal = jangan masuk
      data = ROLEPLAY._muatPotongan(id)
      if not data then return false end
    end
    namaPemain = bacaNama(data)
    ROLEPLAY.lahir = math.tointeger(tonumber(data:match("\nlahir=(%d+)")))
    ROLEPLAY.tinggi = math.tointeger(tonumber(data:match("\ntinggi=(%d+)")))
    statusAwal = bacaStatus(data)
    jobAwal = bacaJob(data)
    invAwal = bacaInv(data)
    senjataAwal = bacaSenjata(data)
    izinAwal = bacaIzin(data)
    ROLEPLAY.kuisNow = data:match("\nkuis_rp=1") ~= nil     -- supaya simpan karakter sebelum kuis_rp.lua jalan tidak menghapus tandanya
    izinNow = izinAwal                   -- supaya simpan karakter sebelum toko_senjata.lua jalan tidak menghapus kartu
    senjataNow = senjataAwal             -- supaya simpan karakter sebelum senjata dipulihkan tidak menghapus daftarnya
    bankAwal = bacaBank(data)
    ROLEPLAY.pajakNow = math.tointeger(tonumber(data:match("\npajak=(%d+)")))
    ROLEPLAY.pajakHutang = math.tointeger(tonumber(data:match("\npajak_hutang=(%d+)")))
    ROLEPLAY.simNow = math.tointeger(tonumber(data:match("\nsim=(%d+)")))
    ROLEPLAY.penjaraNow = math.tointeger(tonumber(data:match("\npenjara=(%d+)")))
    ROLEPLAY._tatoAwal = ROLEPLAY._bacaTato(data)
    ROLEPLAY._tatoNow = ROLEPLAY._tatoAwal   -- supaya simpan karakter sebelum tato.lua jalan tidak menghapus tato
    kendAwal = bacaKend(data)
    lemariAwal = bacaLemari(data)
    lemariNow = lemariAwal               -- supaya simpan karakter sebelum toko_baju.lua jalan tidak menghapus lemari
    kendNow = kendAwal                   -- supaya simpan karakter sebelum vehicleshop.lua jalan tidak menghapus kendaraan
    bankNow = bankAwal                   -- supaya simpan karakter sebelum bank.lua jalan tidak menghapus saldo
    invNow = invAwal                     -- supaya simpan karakter sebelum inventory.lua jalan tidak menghapus isinya
    jobNow = jobAwal                     -- supaya simpan karakter sebelum job.lua jalan tidak menghapus job dan uang
    return true, decodeSkin(data)
  end
  -- tidak ada di players.json = pemain baru. Cadangan di PS4 sengaja diabaikan.
  namaPemain, statusAwal, jobAwal, jobNow, invAwal, invNow, bankAwal, bankNow, kendAwal, kendNow = nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
  senjataAwal, senjataNow = nil, nil
  lemariAwal, lemariNow = nil, nil
  ROLEPLAY._tatoAwal, ROLEPLAY._tatoNow = nil, nil
  ROLEPLAY.simNow = nil
  ROLEPLAY.pajakNow, ROLEPLAY.pajakHutang = nil, nil
  ROLEPLAY.penjaraNow = nil
  ROLEPLAY.lahir, ROLEPLAY.tinggi = nil, nil
  izinAwal, izinNow = nil, nil           -- pemain baru: belum punya kartu ijin senjata
  ROLEPLAY.kuisNow = false               -- pemain baru: belum lulus kuesioner
  return true
end

local function benar(v) return v == true or (type(v) == "number" and v ~= 0) end

-- header menu pause: baris 1 = nama karakter, baris 2 = hari + jam game, baris 3 = uang di kantong (job.lua)
local HARI = { "MINGGU", "SENIN", "SELASA", "RABU", "KAMIS", "JUMAT", "SABTU" }

local function uangKantong()
  if JOB and JOB.uang then return JOB.uang() end
  return jobNow and jobNow.uang or 0
end

local function teksUang(n)
  local s = tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1."):reverse()
  return "$" .. (s:gsub("^%.", ""))
end

local function teksHariJam()
  local h, m, d = N.GET_CLOCK_HOURS(), N.GET_CLOCK_MINUTES(), N.GET_CLOCK_DAY_OF_WEEK()
  if not (tonumber(h) and tonumber(m) and tonumber(d)) then return "" end
  return string.format("%s %02d:%02d", HARI[(math.floor(d) % 7) + 1], h, m)
end

-- return true kalau game menerima pengaturan header
local function pasangHeader()
  if not (aktif and namaPemain) then return false end
  if not benar(N.IS_PAUSE_MENU_ACTIVE()) then return false end
  if not benar(N.BEGIN_SCALEFORM_MOVIE_METHOD_ON_FRONTEND_HEADER("SET_HEADING_DETAILS")) then return false end
  N.SCALEFORM_MOVIE_METHOD_ADD_PARAM_PLAYER_NAME_STRING(namaPemain)
  N.SCALEFORM_MOVIE_METHOD_ADD_PARAM_PLAYER_NAME_STRING(teksHariJam())
  N.SCALEFORM_MOVIE_METHOD_ADD_PARAM_PLAYER_NAME_STRING(teksUang(uangKantong()))
  N.SCALEFORM_MOVIE_METHOD_ADD_PARAM_BOOL(false)
  N.END_SCALEFORM_MOVIE_METHOD()
  return true
end

-- cadangan: dipasang juga dari onFrame (titik lain dalam frame), kalau game menimpa header setelah thread kita
local prevOnFrameHeader = onFrame
function onFrame()
  if prevOnFrameHeader then prevOnFrameHeader() end
  pcall(pasangHeader)
end

-- nama di header menu pause diganti dengan nama karakter
-- Tiap kali menu pause dibuka, satu baris diagnosis ditulis ke roleplay.log.
local function jagaNamaPause()
  CreateThread(function()
    log("roleplay: penjaga nama pause jalan, nama=" .. tostring(namaPemain))
    local terbuka, mulai, coba, kena, dicatat = false, 0, 0, 0, false
    local function catat()
      log("roleplay: header pause: dicoba " .. coba .. "x, diterima " .. kena .. "x, nama=" .. tostring(namaPemain) .. ", uang=" .. tostring(uangKantong()))
      dicatat = true
    end
    while aktif do
      if benar(N.IS_PAUSE_MENU_ACTIVE()) then
        if not terbuka then terbuka, mulai, coba, kena, dicatat = true, GetGameTimer(), 0, 0, false; log("roleplay: menu pause terbuka") end
        if namaPemain then
          coba = coba + 1
          if pasangHeader() then kena = kena + 1 end
        end
        if not dicatat and GetGameTimer() - mulai > 2000 then catat() end
        Wait(0)
      else
        if terbuka then
          terbuka = false
          if not dicatat then catat() end
        end
        Wait(100)
      end
    end
  end)
end

-- daftar = tabel ITEMS yang ditampilkan (bawaan: ITEMS_MENU); bolehBatal: tombol O membatalkan (return false), X menyimpan (return true)
local function skinMenu(v, daftar, judul, petunjuk, bolehBatal)
  daftar = daftar or ITEMS_MENU
  judul = judul or "PENGATURAN SKIN"
  petunjuk = petunjuk or "Atas/bawah: pilih   Kiri/kanan: ubah   L1/R1: putar   X: simpan"
  local batal = false
  ROLEPLAY.menuSkin = true                                -- phone.lua: ponsel tidak boleh dibuka selama menu ini
  local me = N.PLAYER_PED_ID()
  local sel, opened, hold = 1, GetGameTimer(), 0
  local angle = N.GET_ENTITY_HEADING(me) + 90.0          -- di depan karakter
  N.FREEZE_ENTITY_POSITION(me, true)
  local x, y, z = N.GET_ENTITY_COORDS(me, true)
  local cam = N.CREATE_CAM_WITH_PARAMS("DEFAULT_SCRIPTED_CAMERA", x, y, z, 0.0, 0.0, 0.0, 45.0, true, 2)
  N.RENDER_SCRIPT_CAMS(true, true, 500, true, true)
  applySkin(v)

  while true do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    N.HIDE_HUD_AND_RADAR_THIS_FRAME()
    local function pressed(c) return not ROLEPLAY.tanpaHeadset and N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c) end

    if pressed(172) then sel = (sel - 2) % #daftar + 1 end
    if pressed(173) then sel = sel % #daftar + 1 end

    local it = daftar[sel]
    local max = type(it[5]) == "function" and it[5](v) or it[5]
    local dir = 0
    if N.IS_DISABLED_CONTROL_PRESSED(0, 174) then dir = -1 end
    if N.IS_DISABLED_CONTROL_PRESSED(0, 175) then dir = 1 end
    if dir == 0 then hold = 0
    elseif hold == 0 or GetGameTimer() > hold then       -- tahan untuk geser cepat
      hold = GetGameTimer() + (hold == 0 and 350 or 90)
      local n = v[it[1]] + dir
      if n > max then n = it[4] elseif n < it[4] then n = max end
      v[it[1]] = n
      -- ganti model barang: warnanya kembali ke 0
      local tex = ({ hair_1="hair_2", tshirt_1="tshirt_2", torso_1="torso_2", pants_1="pants_2", shoes_1="shoes_2",
                     decals_1="decals_2", bproof_1="bproof_2", mask_1="mask_2", bags_1="bags_2", chain_1="chain_2",
                     helmet_1="helmet_2", glasses_1="glasses_2", watches_1="watches_2" })[it[1]]
      if tex then v[tex] = 0 end
      applySkin(v)
    end

    -- L1/R1 memutar kamera
    if N.IS_DISABLED_CONTROL_PRESSED(0, 205) then angle = angle - 2.0 end
    if N.IS_DISABLED_CONTROL_PRESSED(0, 206) then angle = angle + 2.0 end
    local a = math.rad(angle)
    N.SET_CAM_COORD(cam, x + math.cos(a)*it[6], y + math.sin(a)*it[6], z + it[7])
    N.POINT_CAM_AT_COORD(cam, x, y, z + it[7])

    N.DRAW_RECT(0.17, 0.5, 0.28, 0.72, 15, 15, 15, 210)
    text(judul, 0.17, 0.16, 0.7, 255)
    local first = math.max(1, math.min(sel - 5, #daftar - 10))
    for i = first, math.min(first + 10, #daftar) do
      local row, yy = daftar[i], 0.245 + (i - first) * 0.049
      local on = i == sel
      if on then N.DRAW_RECT(0.17, yy + 0.018, 0.27, 0.045, 240, 240, 240, 255) end
      text(row[2] .. "   < " .. v[row[1]] .. " >", 0.17, yy, 0.38, on and 10 or 230)
    end
    text(petunjuk, 0.5, 0.93, 0.38, 255)

    if GetGameTimer() - opened > 600 and pressed(201) then break end
    if bolehBatal and GetGameTimer() - opened > 600 and pressed(202) then batal = true; break end
    Wait(0)
  end

  N.RENDER_SCRIPT_CAMS(false, true, 500, true, true)
  N.DESTROY_CAM(cam, false)
  N.FREEZE_ENTITY_POSITION(N.PLAYER_PED_ID(), false)
  ROLEPLAY.menuSkin = false
  return not batal
end

---------------------------------------------------------------- API toko baju (toko_baju.lua, port esx_clotheshop)
local function modelFreemode()
  local m = signed(N.GET_ENTITY_MODEL(N.PLAYER_PED_ID()) & 0xFFFFFFFF)
  return m == signed(MODEL_PRIA) or m == signed(MODEL_WANITA)
end

local function salinSkin(v)
  if not v then return nil end
  local t = {}
  for k, x in pairs(v) do t[k] = x end
  return t
end

function ROLEPLAY.pakaian() return salinSkin(curSkin) end      -- pakaian asli karakter (tanpa seragam kerja); nil kalau belum siap

-- esx_skin:openRestrictedMenu: menu skin hanya untuk kunci yang diberikan. v = salinan dari ROLEPLAY.pakaian() (diubah langsung).
-- return true = X (simpan), false = O (batal). Pemanggil yang menyimpan / mengembalikan lewat ROLEPLAY.setPakaian.
function ROLEPLAY.menuPakaian(v, kunci, judul, petunjuk)
  if not (aktif and curSkin and v and modelFreemode()) then return false end
  local daftar = {}
  for _, k in ipairs(kunci) do
    for _, it in ipairs(ITEMS) do if it[1] == k then daftar[#daftar + 1] = it; break end end
  end
  if #daftar == 0 then return false end
  return skinMenu(v, daftar, judul, petunjuk, true)
end

-- pasang v sebagai pakaian karakter (skinchanger:loadSkin); simpan = true -> ikut tersimpan di database PC (esx_skin:save)
function ROLEPLAY.setPakaian(v, simpan)
  if not (aktif and curSkin and v and modelFreemode()) then return false end
  curSkin = salinSkin(v)
  applySkin(skinEfektif())
  kirimSkin(true)
  if simpan and idPemain then ROLEPLAY._kirimSimpan(idPemain, encodeSkin(curMale, curSkin)) end
  return true
end

-- Dipanggil unduh_dlc.lua setelah paket DLC pakaian (nama diawali "baju") terpasang: model pemain dibuat ulang supaya pakaian DLC
-- terbaca engine, lalu pakaian karakter dipasang lagi. Posisi, arah, darah, armor dan senjata dikembalikan.
-- return true = berhasil; false, alasan = belum bisa (di kendaraan / karakter belum siap) -> unduh_dlc.lua mencoba lagi.
local SENJATA_SEGARKAN = { "WEAPON_APPISTOL", "WEAPON_ASSAULTRIFLE", "WEAPON_BAT", "WEAPON_BATTLEAXE", "WEAPON_CARBINERIFLE", "WEAPON_COMBATPISTOL",
  "WEAPON_CROWBAR", "WEAPON_DAGGER", "WEAPON_FIREWORK", "WEAPON_FLARE", "WEAPON_FLAREGUN", "WEAPON_FLASHLIGHT", "WEAPON_GOLFCLUB",
  "WEAPON_HAMMER", "WEAPON_HATCHET", "WEAPON_HEAVYPISTOL", "WEAPON_HEAVYSNIPER", "WEAPON_KNIFE", "WEAPON_MACHETE", "WEAPON_MACHINEPISTOL",
  "WEAPON_MICROSMG", "WEAPON_MINISMG", "WEAPON_MOLOTOV", "WEAPON_NIGHTSTICK", "WEAPON_PISTOL", "WEAPON_PISTOL50", "WEAPON_POOLCUE",
  "WEAPON_PUMPSHOTGUN", "WEAPON_REVOLVER", "WEAPON_SMG", "WEAPON_SNSPISTOL", "WEAPON_SPECIALCARBINE", "WEAPON_STUNGUN",
  "WEAPON_SWITCHBLADE", "WEAPON_VINTAGEPISTOL", "WEAPON_WRENCH" }
-- pulih = true: model sudah berubah jadi karakter story (Franklin dkk), pasang lagi model karakter pemain
function ROLEPLAY.segarkanPed(pulih)
  if not (aktif and curSkin and karakterSiap and (pulih or modelFreemode())) then return false, "karakter belum siap" end
  local ped = N.PLAYER_PED_ID()
  local divmobil = N.IS_PED_IN_ANY_VEHICLE(ped, false)
  if divmobil == true or (type(divmobil) == "number" and divmobil ~= 0) then return false, "pemain di kendaraan" end
  local model = N.GET_ENTITY_MODEL(ped)
  if pulih then model = curMale and MODEL_PRIA or MODEL_WANITA end
  local x, y, z = N.GET_ENTITY_COORDS(ped, true)
  local h = N.GET_ENTITY_HEADING(ped)
  local hp, ap = N.GET_ENTITY_HEALTH(ped), N.GET_PED_ARMOUR(ped)
  local senjata = {}
  for _, nama in ipairs(pulih and {} or SENJATA_SEGARKAN) do      -- senjata karakter story tidak ikut dibawa
    local hs = native.joaat(nama)
    local punya = N.HAS_PED_GOT_WEAPON(ped, hs, false)
    if punya == true or (type(punya) == "number" and punya ~= 0) then
      senjata[#senjata + 1] = { hs, math.max(0, math.floor(tonumber(N.GET_AMMO_IN_PED_WEAPON(ped, hs)) or 0)) }
    end
  end
  N.REQUEST_MODEL(model)
  local t = GetGameTimer()
  while not N.HAS_MODEL_LOADED(model) and GetGameTimer() - t < 5000 do Wait(0) end
  if not N.HAS_MODEL_LOADED(model) then return false, "model gagal dimuat" end
  N.SET_PLAYER_MODEL(N.PLAYER_ID(), model)
  Wait(0)
  ped = N.PLAYER_PED_ID()
  dressFreemode(ped, model)
  N.SET_ENTITY_COORDS_NO_OFFSET(ped, x, y, z, false, false, false)
  N.SET_ENTITY_HEADING(ped, h)
  N.SET_ENTITY_HEALTH(ped, hp)
  N.SET_PED_ARMOUR(ped, ap)
  for _, w in ipairs(senjata) do N.GIVE_WEAPON_TO_PED(ped, w[1], w[2], false, false) end
  N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
  applySkin(skinEfektif())
  kirimSkin(true)
  GH.segarBaju("aku", function() return N.PLAYER_PED_ID(), skinEfektif() end)
  return true
end

ROLEPLAY.KUNCI_BAJU = KUNCI_BAJU
function ROLEPLAY.maksLemari() return MAKS_LEMARI end
function ROLEPLAY.lemariAwal() return lemariAwal end
function ROLEPLAY.lemari()                                       -- salinan daftar outfit { {nama=, v={...}}, ... }
  local t = {}
  for i, o in ipairs(lemariNow or {}) do t[i] = { nama = o.nama, v = salinSkin(o.v) } end
  return t
end
-- simpan lemari ke database PC (satu paket "W" bersama data karakter); dipanggil toko_baju.lua tiap berubah
function ROLEPLAY.simpanLemari(daftar)
  lemariNow = {}
  for i, o in ipairs(daftar or {}) do
    if i > MAKS_LEMARI then break end
    lemariNow[i] = { nama = bersihkanNama(o.nama), v = salinSkin(o.v) or {} }
    if lemariNow[i].nama == "" then lemariNow[i].nama = "Outfit " .. i end
  end
  if not (aktif and curSkin and idPemain) then return end
  ROLEPLAY._kirimSimpan(idPemain, encodeSkin(curMale, curSkin))
end

---------------------------------------------------------------- cek PRX asing
-- return nama modul terlarang pertama yang termuat, atau nil (bersih / daftar tidak terbaca)
local terblokir = {}
for _, nama in ipairs(DAFTAR_BLOKIR) do terblokir[nama:lower()] = true end
local modulTercatat = {}   -- tiap nama cukup ditulis sekali ke log

local function modulTerlarang()
  local daftar = native.modules()
  if not daftar then log("roleplay: daftar modul tidak terbaca"); return nil end
  local kena
  for nama in daftar:gmatch("[^\n]+") do
    if not modulTercatat[nama] then
      modulTercatat[nama] = true
      log("roleplay: modul: " .. nama)
    end
    local dasar = nama:lower():gsub("%.s?prx$", "")
    if terblokir[dasar] then kena = kena or nama end
  end
  return kena
end

---------------------------------------------------------------- plugins.ini hanya boleh berisi roleplay.prx
-- Di bagian [CUSA00419] / [CUSA00411] satu-satunya baris yang boleh ada adalah roleplay.prx (baris kosong dan komentar diabaikan).
-- Mengembalikan nil kalau bersih, atau alasan penolakan. Fungsi di tabel ROLEPLAY (batas 200 variabel lokal per file).
function ROLEPLAY.cekPluginsIni()
  local bagianDicek = { ["[cusa00419]"] = true, ["[cusa00411]"] = true }   -- tambah ["[default]"] = true kalau mau ikut dicek
  local isi = native.pluginsini()
  if not isi then return "plugins.ini tidak terbaca" end
  isi = isi:gsub("^\239\187\191", ""):gsub("\r", "\n")
  local dicek = false
  for baris in isi:gmatch("[^\n]+") do
    baris = baris:match("^%s*(.-)%s*$")
    local bagian = baris:match("^%[.-%]")
    if bagian then
      dicek = bagianDicek[bagian:lower()] == true
    elseif dicek and baris ~= "" and not baris:match("^[;#]") and baris ~= "/data/GoldHEN/plugins/roleplay.prx" then
      return "plugin lain di plugins.ini:\n" .. (baris:match("[^/]*$") or baris)
    end
  end
end

---------------------------------------------------------------- dunia jalan terus saat pause
-- Pause single-player dilakukan engine hanya kalau game BUKAN sesi network. Jadi kita buka sesi
-- network solo: menu pause dan map tidak lagi membekukan dunia.
local sesiSolo = false
local function mulaiTanpaPause()
  if not TANPA_PAUSE then return end
  local ok, err = pcall(function()
    N.NETWORK_SESSION_HOST_SINGLE_PLAYER(-1)
    local t = GetGameTimer()
    while GetGameTimer() - t < 8000 do
      if N.NETWORK_IS_GAME_IN_PROGRESS() or N.NETWORK_IS_SESSION_STARTED() then sesiSolo = true; break end
      Wait(100)
    end
  end)
  log("roleplay: sesi solo tanpa pause " .. (sesiSolo and "AKTIF" or ("gagal " .. tostring(err))))
  if not sesiSolo then native.notify("roleplay: pause tetap membekukan dunia\n(sesi solo gagal dibuka)") end
end

local function akhiriTanpaPause()
  if not sesiSolo then return end
  sesiSolo = false
  pcall(function() N.NETWORK_SESSION_LEAVE_SINGLE_PLAYER() end)
end

---------------------------------------------------------------- di luar sesi roleplay
-- Fungsi ditaruh di tabel ROLEPLAY: batas 200 variabel local per file sudah hampir penuh.
-- Bekukan SEMUA script Lua (thread dan onFrame) sampai game ditutup, tanpa menjalankan pembersihan apa pun.
function ROLEPLAY.matikan()
  log("roleplay: semua script dimatikan (di luar sesi roleplay)")
  if __bekukan then __bekukan(math.maxinteger // 2) end
end

-- beri tahu pemain alasannya, lalu tutup game
function ROLEPLAY.keluarGame(alasan)
  log("roleplay: " .. alasan:gsub("\n", " ") .. ", menutup game")
  native.notify("roleplay: " .. alasan .. "\ngame akan ditutup")
  local t = GetGameTimer()
  while GetGameTimer() - t < 6000 do Wait(0) end
  if not (native.keluar and native.keluar()) then
    log("roleplay: gagal menutup game")
    native.notify("roleplay: " .. alasan .. "\ntutup game secara manual")
  end
  ROLEPLAY.matikan()
end

---------------------------------------------------------------- server mati
local function langkah(t) log("roleplay: keluar, " .. t) end

local function keStoryMode()
  if ROLEPLAY.sedangPutus then return end    -- cukup sekali (bisa dipanggil penjaga atau thread utama)
  ROLEPLAY.sedangPutus = true
  local alasan = modMasuk and ("PRX terlarang: " .. modMasuk)
                 or ROLEPLAY.buildLama and ("build kamu sudah lama\nwajib update ke build " .. ROLEPLAY.buildLama .. " atau lebih baru")
                 or ROLEPLAY.relayMati and "server mati"
                 or ROLEPLAY.badai and "Sedang Badai\nhanya admin yang bisa masuk"
                 or ROLEPLAY.putus and "koneksi internet terputus"
                 or dikick and "kamu di-kick admin"
                 or ROLEPLAY.pingTinggi and "ping terlalu tinggi" or "koneksi ke server terputus"
  langkah("1 lapor ke relay")
  if idPemain then pcall(native.udp_send, MAGIC .. "Z" .. idPemain) end   -- relay melepas slot dan memberi tahu teman
  aktif = false                              -- hentikan loop milik roleplay.lua sendiri
  karakterSiap = false
  sedangKeluar = true                        -- script lain masih melihat aktif() = true (tidak membersihkan apa pun)
  langkah("2 mic dan radio")
  pcall(native.micaktif, false)
  pcall(function() N.SET_USER_RADIO_CONTROL_ENABLED(true) end)
  langkah("3 sesi solo")
  pcall(akhiriTanpaPause)
  langkah("4 hapus teman dan tutup socket")
  pcall(function()
    -- pemain bisa sedang duduk di mobil bayangan (penumpang): keluarkan dulu sebelum mobilnya dihapus
    local me = N.PLAYER_PED_ID()
    for _, P in pairs(pemain) do
      if P.veh and exists(P.veh) and N.GET_VEHICLE_PED_IS_IN(me, false) == P.veh then N.CLEAR_PED_TASKS_IMMEDIATELY(me) end
    end
    for _, P in pairs(pemain) do dropPed(P); dropVeh(P) end
    for _, k in ipairs(ROLEPLAY.parkir) do delete(N.DELETE_VEHICLE, k.veh) end
    ROLEPLAY.parkir, ROLEPLAY.mobilKu = {}, nil
    pemain = {}; terdekat = nil; seragam = nil
  end)
  pcall(function()                           -- damage melee AI kembali normal di story mode
    if TB.dmgNol then N.RESET_AI_MELEE_WEAPON_DAMAGE_MODIFIER(); TB.dmgNol = false end
  end)
  pcall(native.udp_close)
  ROLEPLAY.keluarGame(alasan)
end

---------------------------------------------------------------- alamat server
-- Dibaca dari /data/GoldHEN/Roleplay/mabar_server.txt. Isi: "IP" atau "IP:PORT", jadi ganti alamat tidak perlu build ulang.
-- File tidak ada atau isinya salah -> pakai SERVER_IP dan PORT di atas.
local function alamatServer()
  local isi = native.readfile("mabar_server") or ""
  local ip, port = isi:match("(%d+%.%d+%.%d+%.%d+):?(%d*)")
  if not ip then return SERVER_IP, PORT end
  for angka in ip:gmatch("%d+") do
    if tonumber(angka) > 255 then return SERVER_IP, PORT end
  end
  port = tonumber(port) or PORT
  if port < 1 or port > 65535 then port = PORT end
  return ip, math.tointeger(port)
end

---------------------------------------------------------------- layar loading saat menghubungi server
local spinnerOn = false
local function layarMuat(teks)
  N.DO_SCREEN_FADE_OUT(500)
  local t = GetGameTimer()
  while not ya(N.IS_SCREEN_FADED_OUT()) and GetGameTimer() - t < 2000 do Wait(0) end
  N.FREEZE_ENTITY_POSITION(N.PLAYER_PED_ID(), true)
  N.BEGIN_TEXT_COMMAND_BUSYSPINNER_ON("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(teks)
  N.END_TEXT_COMMAND_BUSYSPINNER_ON(5)
  spinnerOn = true
end

local function layarSelesai()
  if spinnerOn then N.BUSYSPINNER_OFF(); spinnerOn = false end
  N.FREEZE_ENTITY_POSITION(N.PLAYER_PED_ID(), false)
  N.DO_SCREEN_FADE_IN(800)
end

---------------------------------------------------------------- utama
-- Selama persiapan (unduh DLC, pilih gender, nama, baju, spawn) loop utama belum jalan, padahal aktif() sudah true.
-- Penjaga ini yang mengirim ping dan memutus kalau server hilang, sampai loop utama mengambil alih.
function ROLEPLAY.jagaPersiapan(id)
  local lalu, ping = GetGameTimer(), 0
  lastServer = lalu
  while aktif and not ROLEPLAY.diLoop do
    local now = GetGameTimer()
    if now - lalu > 1000 then lastServer = now end     -- game sempat berhenti (jeda / tombol PS)
    lalu = now
    local ok, e = pcall(receive, now, 96)
    if not ok then log("roleplay: receive error: " .. tostring(e)) end
    if dikick or now - lastServer > MATI_MS then keStoryMode(); return end
    if now - ping >= PING_MS then ping = now; native.udp_send(MAGIC .. "L" .. id) end
    Wait(0)
  end
end

-- satu langkah loop utama; error dicatat saja supaya pemeriksaan koneksi tidak ikut mati
function ROLEPLAY.aman(nama, fn, ...)
  local ok, e = pcall(fn, ...)
  if not ok and e ~= ROLEPLAY["err_" .. nama] then
    ROLEPLAY["err_" .. nama] = e
    log("roleplay: " .. nama .. " error: " .. tostring(e))
  end
end

function ROLEPLAY.utama()
  log("roleplay: script jalan")
  tungguDunia()
  layarMuat("Menghubungkan ke server...")  -- layar hitam + loading sampai terhubung
  local kena = BLOKIR_MOD and modulTerlarang()
  if kena then
    log("roleplay: ditolak, PRX terlarang: " .. kena)
    layarSelesai()
    ROLEPLAY.keluarGame("PRX terlarang terdeteksi\n" .. kena)
    return
  end
  local iniKena = ROLEPLAY.cekPluginsIni()
  if iniKena then
    log("roleplay: ditolak, " .. iniKena:gsub("\n", " "))
    layarSelesai()
    ROLEPLAY.keluarGame(iniKena .. "\nbuka Roleplay Installer dulu")
    return
  end
  local ip, port = alamatServer()
  log("roleplay: server " .. ip .. ":" .. port)
  local ok, err = native.udp_open(ip, port)
  if not ok then layarSelesai(); ROLEPLAY.keluarGame("socket gagal\n" .. tostring(err)); return end
  local bOk, bAlasan, bMin, bSesi
  for coba = 1, 3 do                        -- jaringan bisa belum siap sesaat setelah game dibuka
    bOk, bAlasan, bMin, bSesi = cekBuild()
    if bOk or bAlasan == "lama" then break end
    log("roleplay: server belum membalas, percobaan " .. coba .. "/3")
  end
  ROLEPLAY._sesi = bSesi                    -- nil = relay lama (tanpa ID sesi): lokasi terakhir tidak pernah ditawarkan
  if not bOk then
    native.udp_close()
    layarSelesai()
    if bAlasan == "lama" then
      log("roleplay: ditolak, build " .. BUILD .. " terlalu lama (minimal " .. tostring(bMin) .. ")")
      ROLEPLAY.keluarGame("build kamu sudah lama (" .. BUILD .. ")\nwajib update ke build " .. tostring(bMin or "terbaru") .. " atau lebih baru")
    else
      ROLEPLAY.keluarGame("server mati")
    end
    return
  end
  log("roleplay: build " .. BUILD .. " diterima server")
  local id, alasan = ambilId()
  if not id then
    native.udp_close()
    layarSelesai()
    if alasan == "konsol" then
      ROLEPLAY.keluarGame("ID konsol tidak terbaca")
    else
      ROLEPLAY.keluarGame("server mati")
    end
    return
  end
  idPemain = id
  local online, male, skin = loadSkin(id)
  if not online then
    native.udp_close()
    layarSelesai()
    ROLEPLAY.keluarGame(ROLEPLAY.badai and "Sedang Badai\nhanya admin yang bisa masuk"
                        or dikick and "kamu di-kick admin\n(masa kick belum habis)" or "server mati")
    return
  end
  curMale, curSkin = male, skin
  karakterSiap = false
  aktif = true
  CreateThread(function() ROLEPLAY.jagaPersiapan(id) end)
  native.micaktif(true)
  mulaiMain = GetGameTimer()
  -- SEMUA paket DLC diunduh dan dipasang (unduh_dlc.lua) di layar loading, sebelum pilih gender / spawn.
  -- Paket dari server diterima lewat receive(), jadi dipanggil di sini.
  if UNDUH_DLC and UNDUH_DLC.statusSemua and not native.readfile("dlc_off") then
    layarMuat("Memeriksa DLC...")
    local mulai = GetGameTimer()
    local maju, lalu, teksLalu, status = mulai, -1, nil, nil
    local detak = 0
    while true do
      -- posisi belum dikirim di layar ini: kirim "L" tiap detik supaya relay tahu aku masih ada
      if GetGameTimer() - detak >= PING_MS then detak = GetGameTimer(); native.udp_send(MAGIC .. "L" .. id) end
      receive(GetGameTimer(), 200)
      local beres, jumlah, nama, persen, angka
      status, beres, jumlah, nama, persen, angka = UNDUH_DLC.statusSemua()
      if status ~= "tunggu" or dikick then break end
      local now = GetGameTimer()
      if angka ~= lalu then lalu, maju = angka, now end
      local t = nama and ("Mengunduh DLC " .. nama .. " " .. persen .. "% (" .. beres .. "/" .. jumlah .. " selesai)")
                or (jumlah > 0 and ("Memasang DLC (" .. beres .. "/" .. jumlah .. " selesai)") or "Memeriksa DLC...")
      if t ~= teksLalu then
        teksLalu = t
        N.BEGIN_TEXT_COMMAND_BUSYSPINNER_ON("STRING")
        N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(t)
        N.END_TEXT_COMMAND_BUSYSPINNER_ON(5)
      end
      if now - maju > 90000 then break end     -- 90 detik tanpa kemajuan (gagal / server tidak punya folder unduhan): lanjut saja
      Wait(0)
    end
    log("roleplay: tunggu dlc " .. (GetGameTimer() - mulai) .. " ms, status=" .. tostring(status))
  end

  local firstTime = skin == nil
  local model
  if firstTime then
    layarSelesai()                           -- sudah terhubung: layar terbuka untuk pendaftaran
    model, male, skin = MODEL_PRIA, true, defaults()    -- awal laki-laki, bisa digeser di formulir
    spawnRoleplay(model, nil)                -- pemain baru selalu di bandara (tanpa layar pilih spawn)
    namaPemain, ROLEPLAY.lahir, ROLEPLAY.tinggi, male = IDENTITAS.daftar(male, gantiKelamin)   -- identitas dulu, baru atur skin
    skinMenu(skin); saveSkin(id, male, skin)
  else
    model = male and MODEL_PRIA or MODEL_WANITA
    local pos = loadPos()                    -- lokasi terakhir hanya ditawarkan kalau ID sesi relay sama dengan yang tercatat bersama posisi itu
    local boleh = pos ~= nil and pos.sesi ~= nil and pos.sesi == ROLEPLAY._sesi
    local pilih = SPAWN_PILIH and SPAWN_PILIH.pilih and SPAWN_PILIH.pilih(boleh and pos or nil)
    spawnRoleplay(model, pilih, true)        -- layar tetap hitam sampai karakter terpasang
    applySkin(skinEfektif() or skin)
    layarSelesai()
    if not namaPemain then                   -- karakter lama yang belum punya nama
      namaPemain, ROLEPLAY.lahir, ROLEPLAY.tinggi = IDENTITAS.daftar(male)
      saveSkin(id, male, skin)
    end
  end
  karakterSiap = true                        -- model + skin sudah terpasang: senjata tersimpan boleh dipulihkan
  GH.segarBaju("aku", function() return N.PLAYER_PED_ID(), skinEfektif() end)
  jagaNamaPause()
  disableStory()
  CreateThread(function()                  -- jaga model: game kadang mengembalikan pemain jadi Michael / Franklin / Trevor
    local story = {}
    for _, n in ipairs({ "player_zero", "player_one", "player_two" }) do story[signed(native.joaat(n) & 0xFFFFFFFF)] = n end
    while aktif do
      local n = story[signed(N.GET_ENTITY_MODEL(N.PLAYER_PED_ID()) & 0xFFFFFFFF)]
      if n then
        log("roleplay: model berubah jadi " .. n .. " (penjara " .. tostring(ROLEPLAY.penjaraNow) .. "), dipulihkan")
        ROLEPLAY.aman("pulihModel", ROLEPLAY.segarkanPed, true)
      end
      Wait(1000)
    end
  end)
  mulaiTanpaPause()
  CreateThread(function() while aktif do savePos(); Wait(SIMPAN_MS) end end)
  native.notify("Roleplay berhasil masuk server")

  if KOSONGKAN then
    CreateThread(function() emptyOnce(); ROLEPLAY.tTahan = -100000; while aktif do emptyFrame(); Wait(0) end; ROLEPLAY.aturNpcBesar(false) end)
  end

  local lastSend, lastPing, lastCek, lastSkin = 0, 0, 0, 0
  local lastFrame = GetGameTimer()
  lastServer = lastFrame
  ROLEPLAY.diLoop = true
  while not ROLEPLAY.sedangPutus do
    local now = GetGameTimer()
    -- game sempat berhenti (jeda/tombol PS): beri waktu lagi sebelum memvonis server mati
    local resumed = now - lastFrame > 1000
    if resumed then lastServer = now; pingKirim, ROLEPLAY.pingBurukSejak = nil, nil end   -- jeda bukan ping tinggi
    lastFrame = now
    ROLEPLAY.aman("receive", receive, now, resumed and 2000 or 96)      -- habis pause: kuras paket menumpuk supaya posisi teman langsung terbaru
    if dikick or ROLEPLAY.pingTinggi or now - lastServer > MATI_MS then break end
    if BLOKIR_MOD and now - lastCek >= CEK_MOD_MS then
      lastCek = now
      modMasuk = modulTerlarang()
      if modMasuk then break end
    end
    -- satu "L" ditunggu dulu balasannya (maks 5 detik, lalu dianggap hilang) supaya ping tinggi terukur benar
    if now - lastPing >= PING_MS and (not pingKirim or now - pingKirim >= 5000) then lastPing = now; pingKirim = now; native.udp_send(MAGIC .. "L" .. id) end
    if now - lastSend >= SEND_MS then lastSend = now; ROLEPLAY.aman("sendState", sendState) end
    if now - lastSkin >= SKIN_CEK_MS then lastSkin = now; ROLEPLAY.aman("kirimSkin", kirimSkin) end
    ROLEPLAY.aman("TB.kirim", TB.kirim, now)
    ROLEPLAY.aman("updateRemote", updateRemote, now)
    if PVP and PVP.tick then
      local ok, e = pcall(PVP.tick, now)
      if not ok then log("roleplay: PVP.tick error: " .. tostring(e)) end
    end
    Wait(0)
  end
  keStoryMode()
end

-- Kalau thread utama error, jangan biarkan script lain terus jalan tanpa server: keluar.
CreateThread(function()
  local ok, e = pcall(ROLEPLAY.utama)
  if ok then return end
  log("roleplay: thread utama error: " .. tostring(e))
  if aktif then
    ROLEPLAY.putus = nil
    keStoryMode()
  else
    ROLEPLAY.keluarGame("script roleplay error")
  end
end)
