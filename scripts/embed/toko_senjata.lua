-- toko_senjata.lua: port esx_weaponshop (ESX) untuk PS4 + sistem KARTU IJIN SENJATA, aktif selama mode Roleplay.
--
-- Aturan:
--   * Pemain baru (dan semua pemain yang belum punya) TIDAK punya kartu ijin senjata. Tanpa kartu, toko senjata tidak menjual apa pun,
--     dan menu ID Card > "Lihat lisensi" / "Tunjukkan lisensi" (lucky_menu.lua) memberi tahu bahwa kartunya belum ada.
--   * Dua cara mendapat kartu di toko senjata (Ammu-Nation):
--       1. Beli langsung (HARGA_IZIN).
--       2. Tes tembak di toko yang punya lapangan tembak (lapangan = true): berdiri di garis tembak, pilih "Tes tembak".
--          Toko meminjamkan pistol berisi 12 peluru. Ada 5 target bulat berwarna merah di depanmu; kena minimal LULUS_KENA target = lulus.
--          Bayar HARGA_UJI hanya kalau lulus; kalau gagal harus menunggu JEDA_GAGAL_MS sebelum mengulang.
--   * Setelah punya kartu: menu "Beli senjata" membuka daftar senjata (harga dari tabel weashops di esx_weaponshop/db.sql).
--
-- Cara main: berdiri di lingkaran biru di depan kasir toko (blip senjata di peta), tekan D-pad KANAN (sama seperti ATM / dealer).
--   D-pad atas/bawah pilih, X ok, O kembali.
--
-- Perbedaan dari esx_weaponshop asli: NUI HTML -> menu kotak (seperti menu job.lua); uang = uang tunai job.lua (JOB.uang);
-- Black Market (uang kotor + NPC IG_Ramp_Gang) tidak dibawa karena PS4 tidak punya akun black_money;
-- esx_license 'weapon' -> ROLEPLAY.simpanIzin (satu baris "izin_senjata=1" di database PC bersama data karakter, tanpa mengubah relay.py).
-- Tes tembak tidak ada di esx_weaponshop; target digambar sebagai marker (bukan prop) dan kena/tidak dihitung dari arah bidikan kamera
-- saat peluru berkurang, jadi tidak tergantung model prop atau interior lapangan tembak.
--
-- Skrip lain:  TOKO_SENJATA.punyaIzin()   TOKO_SENJATA.setIzin(true|false)   TOKO_SENJATA.terbuka()

local N = Native

---------------------------------------------------------------- pengaturan
local HARGA_IZIN    = 250000      -- beli kartu langsung
local HARGA_UJI     = 150000      -- kartu lewat tes tembak: dipotong hanya kalau LULUS
local PELURU_BELI   = 42          -- peluru yang ikut saat membeli senjata (sama dengan kode asli: addWeapon(weaponName, 42))
local JARAK_AKSI    = 1.6         -- meter dari titik kasir
local JARAK_GAMBAR  = 25.0        -- lingkaran digambar dalam jarak ini
local UJI_SENJATA   = "weapon_pistol"
local UJI_PELURU    = 12
local UJI_TARGET    = 5
local LULUS_KENA    = 3           -- minimal target kena untuk lulus
local UJI_RADIUS    = 0.60        -- meter: jarak garis bidikan ke pusat target yang dihitung kena (target digambar diameter 0.8)
local UJI_BATAS_MS  = 90000       -- tes dibatalkan kalau lewat waktu ini
local UJI_GERAK_MAKS = 4.0        -- tes dibatalkan kalau kamu menjauh sejauh ini dari garis tembak
local JEDA_GAGAL_MS = 60000       -- tunggu sebelum boleh mengulang tes
local MARKER_TARGET = 28          -- 28 = bola; kalau tidak tampil di game ganti 1 (silinder)

-- Titik kasir (koordinat Config.Zones.GunShop di esx_weaponshop/config.lua). lapangan = true: toko punya lapangan tembak -> menu "Tes tembak".
-- Tes tembak berjalan di mana pun kamu berdiri dalam LAPANGAN_RADIUS meter dari titik kasir (lapangan ada di dalam / bawah toko), arah target = arah
-- hadapmu saat tes dimulai. Ubah lapangan = true/false sesuka hati.
local LAPANGAN_RADIUS = 45.0
local TOKO = {
  { x = -662.1,  y = -935.3,  z = 20.8,  nama = "Ammu-Nation Little Seoul", lapangan = true },
  { x = 810.2,   y = -2157.3, z = 28.6,  nama = "Ammu-Nation Cypress Flats", lapangan = true },
  { x = 1693.4,  y = 3759.5,  z = 33.7,  nama = "Ammu-Nation Sandy Shores" },
  { x = -330.2,  y = 6083.8,  z = 30.4,  nama = "Ammu-Nation Paleto Bay" },
  { x = 252.3,   y = -50.0,   z = 68.9,  nama = "Ammu-Nation Hawick" },
  { x = 2567.6,  y = 294.3,   z = 107.7, nama = "Ammu-Nation Tataviam" },
  { x = -1117.5, y = 2698.6,  z = 17.5,  nama = "Ammu-Nation Route 68" },
  { x = 842.4,   y = -1033.4, z = 27.1,  nama = "Ammu-Nation La Mesa" },
}

-- Daftar jual (tabel weashops zone GunShop di db.sql). { kode game, nama tampil, harga }
local BARANG = {
  { "WEAPON_PISTOL", "Pistol", 450000 },
  { "WEAPON_VINTAGEPISTOL", "Vintage Pistol", 375000 },
  { "WEAPON_HATCHET", "Kapak", 210000 },
  { "WEAPON_DAGGER", "Belati", 180000 },
  { "WEAPON_KNIFE", "Pisau", 150000 },
  { "WEAPON_SWITCHBLADE", "Pisau Lipat", 195000 },
  { "WEAPON_FLASHLIGHT", "Senter", 150000 },
  { "WEAPON_HAMMER", "Palu", 225000 },
  { "WEAPON_CROWBAR", "Linggis", 240000 },
  { "WEAPON_BAT", "Pemukul", 165000 },
}

---------------------------------------------------------------- umum
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function me() return N.PLAYER_PED_ID() end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function lapor(s) native.notify(s) end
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

---------------------------------------------------------------- kartu ijin senjata (disimpan lewat roleplay.lua)
TOKO_SENJATA = {}
local izin, izinDimuat = false, false
local menu = nil                  -- { judul, item = { {label, fn} }, sel }
local sibukUji = false
local bolehUjiLagi = 0

function TOKO_SENJATA.punyaIzin() return izin end
function TOKO_SENJATA.terbuka() return menu ~= nil or sibukUji end

local function simpanIzin()
  if ROLEPLAY and ROLEPLAY.simpanIzin then ROLEPLAY.simpanIzin(izin) end
end

function TOKO_SENJATA.setIzin(v)                       -- dipakai skrip lain (mis. admin)
  izin = v == true
  simpanIzin()
end

local function muatIzin()
  if izinDimuat then return end
  if not (ROLEPLAY.siap and ROLEPLAY.siap()) then return end
  izinDimuat = true
  izin = (ROLEPLAY.izinAwal and ROLEPLAY.izinAwal()) == true
  log("toko_senjata: kartu ijin senjata = " .. tostring(izin))
end

---------------------------------------------------------------- blip
local blips = {}
local blipCek = 0

local function buatBlip(t)
  local b = N.ADD_BLIP_FOR_COORD(t.x, t.y, t.z)
  N.SET_BLIP_SPRITE(b, 110)
  N.SET_BLIP_DISPLAY(b, 4)
  N.SET_BLIP_SCALE(b, 0.7)
  N.SET_BLIP_COLOUR(b, 4)
  N.SET_BLIP_AS_SHORT_RANGE(b, true)
  N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(t.lapangan and "Toko Senjata + lapangan tembak" or "Toko Senjata")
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

---------------------------------------------------------------- menu (gaya sama dengan menu job.lua)
local function bukaMenu(judul, item) menu = { judul = judul, item = item, sel = 1 } end

local function gambarMenu()
  local m = menu
  local n = #m.item
  N.DRAW_RECT(0.17, 0.5, 0.30, 0.1 + n * 0.05, 15, 15, 15, 210)
  teks(m.judul, 0.17, 0.5 - (0.1 + n * 0.05) / 2 + 0.008, 0.50, 255)
  for i, it in ipairs(m.item) do
    local y = 0.5 - (n * 0.05) / 2 + (i - 1) * 0.05 + 0.02
    local pilih = i == m.sel
    if pilih then N.DRAW_RECT(0.17, y + 0.018, 0.29, 0.045, 240, 240, 240, 255) end
    teks(it[1], 0.17, y, 0.36, pilih and 10 or 230)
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
    CreateThread(function() it[2]() end)         -- aksi boleh menunggu (Wait) tanpa menahan gambar
  end
end

---------------------------------------------------------------- beli kartu / senjata
local menuToko

local function beliKartu()
  if izin then lapor("Kamu sudah punya kartu ijin senjata") return end
  if uangSaya() < HARGA_IZIN then lapor("uang tidak cukup\nKartu ijin senjata " .. rupiah(HARGA_IZIN)) return end
  JOB.kurangUang(HARGA_IZIN)
  izin = true
  simpanIzin()
  lapor("Kartu ijin senjata diterbitkan\n-" .. rupiah(HARGA_IZIN) .. "\n(lihat di menu ID Card)")
end

local function beliSenjata(b)
  if not izin then lapor("Butuh kartu ijin senjata") return end
  local ped = me()
  local hash = native.joaat(b[1]:lower())
  if ya(N.HAS_PED_GOT_WEAPON(ped, hash, false)) then lapor("Kamu sudah punya " .. b[2]) return end
  if INVENTORY and INVENTORY.bisaBawaSenjata and not INVENTORY.bisaBawaSenjata(b[1]) then
    lapor("tidak bisa bawa lebih dari " .. INVENTORY.maksSenjata() .. " senjata\ninventory senjata penuh")
    return
  end
  if uangSaya() < b[3] then lapor("uang tidak cukup\n" .. b[2] .. "  " .. rupiah(b[3])) return end
  JOB.kurangUang(b[3])
  N.GIVE_WEAPON_TO_PED(ped, hash, PELURU_BELI, false, false)
  lapor("Kamu membeli " .. b[2] .. "\n-" .. rupiah(b[3]))
end

local function menuSenjata(t)
  if not izin then
    lapor("Butuh kartu ijin senjata\nbeli kartu" .. (t.lapangan and " atau ikuti tes tembak" or "") .. " di toko ini")
    return
  end
  local item = {}
  for _, b in ipairs(BARANG) do
    item[#item + 1] = { b[2] .. "  " .. rupiah(b[3]), function() beliSenjata(b); menuSenjata(t) end }
  end
  item[#item + 1] = { "Kembali", function() menuToko(t) end }
  bukaMenu("BELI SENJATA", item)
end

---------------------------------------------------------------- tes tembak
-- Arah bidikan = arah kamera gameplay saat peluru berkurang. Target pertama yang dilewati garis itu dalam UJI_RADIUS dianggap kena.
local function targetTertembak(target)
  local ok, hasil = pcall(function()
    local cx, cy, cz = N.GET_GAMEPLAY_CAM_COORD()
    local rx, _, rz = N.GET_GAMEPLAY_CAM_ROT(2)
    local a, b = math.rad(rx), math.rad(rz)
    local c = math.abs(math.cos(a))
    local dx, dy, dz = -math.sin(b) * c, math.cos(b) * c, math.sin(a)
    local terbaik, terdekat = nil, 1e9
    for i, t in ipairs(target) do
      if not t.kena then
        local vx, vy, vz = t.x - cx, t.y - cy, t.z - cz
        local p = vx * dx + vy * dy + vz * dz
        if p > 0 then
          local qx, qy, qz = vx - p * dx, vy - p * dy, vz - p * dz
          if math.sqrt(qx * qx + qy * qy + qz * qz) <= UJI_RADIUS and p < terdekat then terbaik, terdekat = i, p end
        end
      end
    end
    return terbaik
  end)
  return ok and hasil or nil
end

local TATA_TARGET = { { 8, -2.0 }, { 11, 2.0 }, { 14, 0.0 }, { 17, -1.5 }, { 20, 1.5 } }   -- { maju, geser kanan(+) / kiri(-) } dalam meter

local function jalankanUji(t)
  local ped = me()
  local hash = native.joaat(UJI_SENJATA)
  local sudahPunya = ya(N.HAS_PED_GOT_WEAPON(ped, hash, false))
  local pelurulama = sudahPunya and (N.GET_AMMO_IN_PED_WEAPON(ped, hash) or 0) or 0
  N.GIVE_WEAPON_TO_PED(ped, hash, UJI_PELURU, false, true)
  N.SET_PED_AMMO(ped, hash, UJI_PELURU)
  N.SET_CURRENT_PED_WEAPON(ped, hash, true)

  local px, py, pz = N.GET_ENTITY_COORDS(ped, true)
  local h = math.rad(N.GET_ENTITY_HEADING(ped) or 0.0)
  local mx, my = -math.sin(h), math.cos(h)            -- arah depan
  local kx, ky = math.cos(h), math.sin(h)             -- arah kanan
  local target = {}
  for i = 1, UJI_TARGET do
    local d = TATA_TARGET[i] or { 8 + 3 * i, 0.0 }
    target[i] = { x = px + mx * d[1] + kx * d[2], y = py + my * d[1] + ky * d[2], z = pz + 0.35, kena = false }
  end

  local kena, tembak = 0, 0
  local mulai = GetGameTimer()
  local alasan = nil
  local ammoLalu = UJI_PELURU
  local aba = GetGameTimer()                          -- hitung mundur 3 detik
  while GetGameTimer() - aba < 3000 do
    teks("TES TEMBAK - bersiap... " .. (3 - (GetGameTimer() - aba) // 1000), 0.5, 0.12, 0.7, 255, 220, 80)
    Wait(0)
  end
  mulai = GetGameTimer()

  while true do
    local now = GetGameTimer()
    if sekarat() or ya(N.IS_PED_INJURED(ped)) then alasan = "kamu terluka" break end
    if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then alasan = "naik kendaraan" break end
    local x, y, z = N.GET_ENTITY_COORDS(ped, true)
    if jarak3(x, y, z, px, py, pz) > UJI_GERAK_MAKS then alasan = "menjauh dari garis tembak" break end
    if now - mulai > UJI_BATAS_MS then alasan = "waktu habis" break end
    if tekan(202) then alasan = "dibatalkan" break end

    local ammo = N.GET_AMMO_IN_PED_WEAPON(ped, hash) or ammoLalu
    while ammoLalu > ammo do                           -- satu peluru keluar per putaran
      ammoLalu = ammoLalu - 1
      tembak = tembak + 1
      local i = targetTertembak(target)
      if i then target[i].kena = true; kena = kena + 1 end
    end
    for _, tg in ipairs(target) do
      if not tg.kena then
        N.DRAW_MARKER(MARKER_TARGET, tg.x, tg.y, tg.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.8, 0.8, 0.8, 255, 60, 60, 170,
          false, false, 2, false, nil, nil, false)
      end
    end
    teks(string.format("TES TEMBAK   Kena %d/%d (lulus %d)   Peluru %d/%d", kena, UJI_TARGET, LULUS_KENA, math.max(ammo, 0), UJI_PELURU),
      0.5, 0.10, 0.5, 255)
    teks("O: batal", 0.5, 0.14, 0.35, 200)
    if kena >= UJI_TARGET or (ammo <= 0 and ammoLalu <= 0) then Wait(400) break end   -- semua kena, atau peluru habis
    Wait(0)
  end

  if sudahPunya then
    N.SET_PED_AMMO(ped, hash, pelurulama)              -- kembalikan peluru pistol milikmu
  else
    N.REMOVE_WEAPON_FROM_PED(ped, hash)                -- pistol pinjaman dikembalikan
  end

  if alasan then
    lapor("Tes tembak berhenti\n" .. alasan)
    bolehUjiLagi = GetGameTimer() + 5000
    return
  end
  if kena >= LULUS_KENA and uangSaya() < HARGA_UJI then
    lapor("Lulus, tapi uang tidak cukup\nKartu ijin senjata " .. rupiah(HARGA_UJI))
  elseif kena >= LULUS_KENA then
    JOB.kurangUang(HARGA_UJI)
    izin = true
    simpanIzin()
    lapor("LULUS tes tembak!\nkena " .. kena .. "/" .. UJI_TARGET .. "\nKartu ijin senjata diterbitkan")
  else
    bolehUjiLagi = GetGameTimer() + JEDA_GAGAL_MS
    lapor("Belum lulus\nkena " .. kena .. "/" .. UJI_TARGET .. " (butuh " .. LULUS_KENA .. ")\nulangi setelah " .. (JEDA_GAGAL_MS // 1000) .. " detik")
  end
end

local function ujiTembak(t)
  if izin then lapor("Kamu sudah punya kartu ijin senjata") return end
  local ped = me()
  local x, y, z = N.GET_ENTITY_COORDS(ped, true)
  if jarak3(x, y, z, t.x, t.y, t.z) > LAPANGAN_RADIUS then lapor("Tes tembak dilakukan di lapangan tembak toko") return end
  if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then lapor("Turun dari kendaraan dulu") return end
  local sisa = bolehUjiLagi - GetGameTimer()
  if sisa > 0 then lapor("Tunggu " .. (sisa // 1000 + 1) .. " detik sebelum tes lagi") return end
  if INVENTORY and INVENTORY.bisaBawaSenjata and not INVENTORY.bisaBawaSenjata(UJI_SENJATA) then
    lapor("Slot senjata penuh\nkosongkan satu senjata untuk memakai pistol tes")
    return
  end
  sibukUji = true
  local ok, err = pcall(jalankanUji, t)
  sibukUji = false
  if not ok then
    log("toko_senjata: tes tembak galat: " .. tostring(err))
    pcall(function() N.REMOVE_WEAPON_FROM_PED(me(), native.joaat(UJI_SENJATA)) end)
    lapor("Tes tembak gagal dijalankan")
  end
end

---------------------------------------------------------------- menu toko
function menuToko(t)
  local item = {}
  item[#item + 1] = { izin and "Beli senjata" or "Beli senjata (butuh kartu ijin)", function() menuSenjata(t) end }
  if izin then
    item[#item + 1] = { "Kartu ijin senjata: sudah punya", function() menuToko(t) end }
  else
    item[#item + 1] = { "Beli kartu ijin  " .. rupiah(HARGA_IZIN), function() beliKartu(); menuToko(t) end }
    if t.lapangan then
      item[#item + 1] = { "Tes tembak  " .. rupiah(HARGA_UJI), function() if uangSaya() < HARGA_UJI then lapor("uang tidak cukup\nTes tembak " .. rupiah(HARGA_UJI)) else ujiTembak(t) end end }
    end
  end
  item[#item + 1] = { "Tutup", function() end }
  bukaMenu(t.nama:upper(), item)
end

---------------------------------------------------------------- loop utama
CreateThread(function()
  log("toko_senjata: script jalan")
  while true do
    local tunggu = 400
    if aktif() then
      muatIzin()
      if not blipLengkap() and GetGameTimer() >= blipCek then
        blipCek = GetGameTimer() + 3000
        pasangBlip()
      end
      if sekarat() then
        menu = nil
      elseif menu then
        tunggu = 0
        jalankanMenu()
      elseif not sibukUji then
        local x, y, z = N.GET_ENTITY_COORDS(me(), true)
        local dekat
        for _, t in ipairs(TOKO) do
          local d = jarak3(x, y, z, t.x, t.y, t.z)
          if d < JARAK_GAMBAR then
            tunggu = 0
            N.DRAW_MARKER(1, t.x, t.y, t.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.5, 1.5, 0.6, 0, 155, 253, 110,
              false, false, 2, false, nil, nil, false)
          end
          if d < JARAK_AKSI then dekat = t end
        end
        if dekat then
          teks("D-pad KANAN: " .. dekat.nama, 0.5, 0.90, 0.40, 255)
          if AKSI and AKSI.tekan() then menuToko(dekat) end
        end
      end
    else
      menu = nil
      izinDimuat = false                               -- keluar roleplay: muat ulang kartu saat masuk lagi
      izin = false
    end
    Wait(tunggu)
  end
end)
