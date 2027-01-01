-- kerusakan.lua: port RealisticVehicleFailure (iEns, Jens Sandalgaard), lisensi CC BY-SA 4.0
-- https://github.com/iEns/RealisticVehicleFailure
-- Diubah: tanpa /repair, tanpa lokasi/blip mekanik; bagian handling (khusus FiveM) dan ban pecah acak (bawaannya mati) dibuang.
local N = Native

local cfg = {
  damageFactorEngine = 1.0, damageFactorBody = 1.0, damageFactorPetrolTank = 4.0, benturanMin = 10.0,
  degradingHealthSpeedFactor = 0.0, cascadingFailureSpeedFactor = 2.0,
  degradingFailureThreshold = 800.0, cascadingFailureThreshold = 250.0, engineSafeGuard = 100.0,
  torqueMultiplier = true, limpMode = false, limpModeMultiplier = 0.15,
  -- mesin baru mati (mogok) setelah mencapai batas tabrakan, sampai diperbaiki
  tabrakKeras = true,
  maksTabrak = 3,             -- kendaraan ori: tabrakan ke-3 = mogok
  tambahArmor = { 1, 2, 3, 4, 5 }, -- tambahan tabrakan untuk Armor level 1..5
  tambahMesin = { 0, 1, 1, 2 },    -- tambahan tabrakan untuk modif Mesin level 1..4
  sisaMesinMin = 500.0,       -- kesehatan mesin pada tabrakan terakhir sebelum mogok
  tabrakJeda = 2000,          -- ms: benturan beruntun dalam waktu ini dihitung satu tabrakan
  tabrakLaju = 7.0,           -- laju yang hilang mendadak (m/s), 7 = kira-kira 25 km/jam. Kecilkan = lebih gampang rusak
  tabrakRusakMin = 5.0,       -- harus ada kerusakan mesin+bodi sebanyak ini (ngerem biasa tidak dihitung)
  tabrakJendela = 400,        -- rentang waktu pemeriksaan (ms)
  preventVehicleFlip = true, sundayDriver = true, sundayDriverAcceleratorCurve = 7.5,
}
local KELAS = { [8] = 0.25, [9] = 0.7, [10] = 0.25, [14] = 0.5, [18] = 0.75, [19] = 0.75 }   -- kelas lain 1.0
local LEWATI = { [13] = true, [15] = true, [16] = true, [21] = true }                       -- sepeda, heli, pesawat, kereta

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function angka(v, d) return tonumber(v) or d end

local kend, kelas                       -- kendaraan yang sedang kusetir
local lalu = { e = 1000.0, b = 1000.0, t = 1000.0 }
local rem, mundurRem = false, false

local function kendaraanSetir()
  local ped = N.PLAYER_PED_ID()
  if not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then return nil end
  local v = N.GET_VEHICLE_PED_IS_IN(ped, false)
  if N.GET_PED_IN_VEHICLE_SEAT(v, -1) ~= ped then return nil end
  local c = angka(N.GET_VEHICLE_CLASS(v), 0)
  if LEWATI[c] then return nil end
  return v, c
end

local riwayat = {}                      -- { waktu, laju, mesin, bodi } beberapa saat terakhir

local function tabrakanKeras(laju, e, b)
  local kini = N.GET_GAME_TIMER()
  while riwayat[1] and kini - riwayat[1].w > cfg.tabrakJendela do table.remove(riwayat, 1) end
  for _, h in ipairs(riwayat) do
    if h.laju - laju >= cfg.tabrakLaju and (h.e - e) + (h.b - b) >= cfg.tabrakRusakMin then return true end
  end
  return false
end

local function matikanMesin(v)
  N.SET_VEHICLE_ENGINE_HEALTH(v, cfg.engineSafeGuard + 0.0)
  N.SET_VEHICLE_ENGINE_ON(v, false, true, true)
  N.SET_VEHICLE_UNDRIVEABLE(v, true)
  riwayat = {}
end

-- level modif terpasang: 0 = ori. Native bisa mengembalikan -1 sebagai 4294967295
local function levelModif(v, k)
  local m = math.tointeger(N.GET_VEHICLE_MOD(v, k)) or -1
  if m < 0 or m >= 0x80000000 then return 0 end
  return m + 1
end

local function batasTabrak(v)
  local function tambah(daftar, level) return daftar[math.min(level, #daftar)] or 0 end
  return cfg.maksTabrak + tambah(cfg.tambahArmor, levelModif(v, 16)) + tambah(cfg.tambahMesin, levelModif(v, 11))
end

local catatan = {}                      -- per kendaraan: { n = jumlah tabrakan, e = kesehatan mesin terakhir, w = waktu }

-- catat satu tabrakan; kembalikan kesehatan mesin yang berlaku sesudahnya
local function tabrak(v, mesin)
  local c = catatan[v] or { n = 0, w = -cfg.tabrakJeda }
  catatan[v] = c
  local kini = N.GET_GAME_TIMER()
  if kini - c.w >= cfg.tabrakJeda then c.n, c.w = c.n + 1, kini end
  riwayat = {}
  local maks = batasTabrak(v)
  if c.n >= maks then
    matikanMesin(v)
    c.e = cfg.engineSafeGuard + 0.0
  else
    -- turun bertahap sesuai batasnya; ori: 750 lalu 500
    local sisa = 1000.0 - (1000.0 - cfg.sisaMesinMin) * c.n / (maks - 1)
    c.e = math.min(mesin, sisa)
    N.SET_VEHICLE_ENGINE_HEALTH(v, c.e + 0.0)
  end
  return c.e
end

-- baru turun lalu naik lagi: kalau mesinnya sudah diperbaiki (atau handle dipakai kendaraan lain), hitungan mulai dari nol
local function cekCatatan(v, e)
  local c = catatan[v]
  if c and e > c.e + 1.0 then catatan[v] = nil end
end

local function hitung()
  local v, c = kendaraanSetir()
  if not v then
    -- pengemudi terlempar (motor / kaca depan) tepat saat menabrak: periksa sekali lagi kendaraan yang baru ditinggalkan
    if cfg.tabrakKeras and kend and ya(N.DOES_ENTITY_EXIST(kend)) then
      local e = angka(N.GET_VEHICLE_ENGINE_HEALTH(kend), 1000.0)
      local b = angka(N.GET_VEHICLE_BODY_HEALTH(kend), 1000.0)
      if tabrakanKeras(angka(N.GET_ENTITY_SPEED(kend), 0.0), e, b) then tabrak(kend, lalu.e) end
    end
    kend, riwayat = nil, {}
    return
  end
  local e = angka(N.GET_VEHICLE_ENGINE_HEALTH(v), 1000.0)
  local b = angka(N.GET_VEHICLE_BODY_HEALTH(v), 1000.0)
  local t = angka(N.GET_VEHICLE_PETROL_TANK_HEALTH(v), 1000.0)
  N.SET_VEHICLE_UNDRIVEABLE(v, e <= cfg.engineSafeGuard + 1 and not cfg.limpMode)
  if v ~= kend then                     -- baru naik: kerusakan lama tidak dikalikan lagi
    kend, kelas = v, c
    lalu.e, lalu.b, lalu.t = e, b, t
    riwayat = {}
    cekCatatan(v, e)
    return
  end
  local en, bn, tn = e, b, t
  local diperbaiki = e > lalu.e + 0.5 or b > lalu.b + 0.5    -- diperbaiki mekanik / admin / garasi: ikuti nilai barunya
  if diperbaiki then riwayat, catatan[v] = {}, nil end
  local laju = angka(N.GET_ENTITY_SPEED(v), 0.0)
  local keras = cfg.tabrakKeras and not diperbaiki and tabrakanKeras(laju, e, b)
  if not diperbaiki then
    -- kerusakan mesin akibat benturan (laju ikut turun) dibatalkan: yang menentukan hanya jumlah tabrakan.
    -- Kerusakan tanpa benturan (ditembak, terbakar) tetap berlaku.
    if e < lalu.e then
      for _, h in ipairs(riwayat) do
        if h.laju - laju >= 2.0 then en = lalu.e break end
      end
    end
    tn = math.max(t, 750.0)             -- cegah ledakan
    bn = math.max(b, 0.0)
  end
  if en ~= e then N.SET_VEHICLE_ENGINE_HEALTH(v, en + 0.0) end
  if bn ~= b then N.SET_VEHICLE_BODY_HEALTH(v, bn + 0.0) end
  if tn ~= t then N.SET_VEHICLE_PETROL_TANK_HEALTH(v, tn + 0.0) end
  lalu.e, lalu.b, lalu.t = en, bn, tn
  if keras then
    lalu.e = tabrak(v, en)
  else
    if catatan[v] then catatan[v].e = en end
    riwayat[#riwayat + 1] = { w = N.GET_GAME_TIMER(), laju = laju, e = en, b = bn }
  end
end

local function kurva(x, awal)           -- x 127..254 -> awal..1.0 (fscale versi ringkas)
  local n = math.max(0.0, math.min(1.0, (x - 127.0) / 127.0))
  local c = 10.0 ^ ((10.0 - cfg.sundayDriverAcceleratorCurve * 2.0) * -0.1)
  return awal + (n ^ c) * (1.0 - awal)
end

local function tiapFrame()
  local v = kend
  if not v or not ya(N.DOES_ENTITY_EXIST(v)) or kendaraanSetir() ~= v then return end
  local faktor = 1.0
  if cfg.torqueMultiplier and lalu.e < 900 then faktor = (lalu.e + 200.0) / 1100.0 end
  local laju = angka(N.GET_ENTITY_SPEED(v), 0.0)
  if cfg.sundayDriver and kelas ~= 14 then
    local gas = angka(N.GET_CONTROL_VALUE(2, 71), 127)
    local brk = angka(N.GET_CONTROL_VALUE(2, 72), 127)
    local _, maju = N.GET_ENTITY_SPEED_VECTOR(v, true)
    maju = angka(maju, 0.0)
    if maju >= 1.0 then
      if gas > 127 then faktor = faktor * kurva(gas, 0.1) end
      if brk > 127 then rem = true end
    elseif maju <= -1.0 then
      if brk > 127 then faktor = faktor * kurva(brk, 0.1) end
      if gas > 127 then mundurRem = true end
    elseif laju < 1.0 then              -- tahan lampu rem, jangan langsung mundur / maju
      if rem then
        N.DISABLE_CONTROL_ACTION(2, 72, true)
        N.SET_VEHICLE_FORWARD_SPEED(v, maju * 0.98)
        N.SET_VEHICLE_BRAKE_LIGHTS(v, true)
        if angka(N.GET_DISABLED_CONTROL_NORMAL(2, 72), 0.0) == 0 then rem = false end
      end
      if mundurRem then
        N.DISABLE_CONTROL_ACTION(2, 71, true)
        N.SET_VEHICLE_FORWARD_SPEED(v, maju * 0.98)
        N.SET_VEHICLE_BRAKE_LIGHTS(v, true)
        if angka(N.GET_DISABLED_CONTROL_NORMAL(2, 71), 0.0) == 0 then mundurRem = false end
      end
    end
  end
  if cfg.limpMode and lalu.e < cfg.engineSafeGuard + 5 then faktor = cfg.limpModeMultiplier end
  if MODIF and MODIF.tenagaNos then faktor = faktor * MODIF.tenagaNos(v) end   -- NOS menyala (modif.lua)
  N.SET_VEHICLE_CHEAT_POWER_INCREASE(v, faktor + 0.0)     -- pengali torsi mesin
  if cfg.preventVehicleFlip then
    local roll = angka(N.GET_ENTITY_ROLL(v), 0.0)
    if (roll > 75.0 or roll < -75.0) and laju < 2.0 then
      N.DISABLE_CONTROL_ACTION(2, 59, true)
      N.DISABLE_CONTROL_ACTION(2, 60, true)
    end
  end
end

local function jalankan(fn, jeda)
  CreateThread(function()
    local sudahLapor = false
    while true do
      if aktif() then
        local ok, err = pcall(fn)
        if not ok and not sudahLapor then sudahLapor = true; log("roleplay kerusakan: " .. tostring(err)) end
      end
      Wait(jeda)
    end
  end)
end
jalankan(hitung, 50)
jalankan(tiapFrame, 0)
