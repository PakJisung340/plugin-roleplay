-- bensin.lua: port esx_LegacyFuel untuk PS4/Velora, disinkronkan lewat sistem kendaraan dunia (mobil_dunia.lua + relay.py).
--
--   * Tiap kendaraan punya isi tangki 0..100 (%). Dikurangi tiap detik saat pemain menyetir dan mesin hidup, memakai tabel
--     Config.FuelUsage dan Config.Classes asli (pengali per kelas kendaraan). Isi 0 = mesin mati dan tidak bisa dihidupkan.
--     Kendaraan yang belum pernah dilihat isinya mulai acak 20-80% (sama seperti aslinya). Sepeda (kelas 13) tidak memakai bensin.
--   * Isi bensin: berdiri dekat pompa dengan kendaraan terakhir di dekatnya -> D-pad KANAN. Tiap 0,5 detik tangki bertambah
--     1,0-2,0 dan biaya bertambah (tambahan / 1,5), sama seperti aslinya. D-pad KANAN lagi = batal. Biaya dipotong saat selesai.
--   * Ikon peta SPBU (sprite 361) di semua pompa bensin Config.GasStations. Ikon SPBU bawaan game disembunyikan supaya tidak dobel.
--   * SINKRON: isi tangki ikut dilaporkan ke relay bersama data kendaraan dunia (BENSIN.dapat -> mobil_dunia.lua), dan dipasang
--     ke kendaraan di layar pemain lain (BENSIN.set). Mobil yang dicuri / diparkir pemain lain tetap berisi bensin yang sama.
--   * Menu pompa: isi kendaraan langsung, atau beli Drigen Bensin (item "drigen"). KOTAK di inventory = tuang ke kendaraan
--     terdekat (+HargaDrigen/IsiDrigen diatur di CONFIG). Drigen habis sekali pakai.
--   * Tidak dipakai (tidak ada di PS4): senjata jerrycan, qtarget, decor, ESX.
--     Uang diambil lewat JOB.uang / JOB.kurangUang.

local N = Native

---------------------------------------------------------------- pengaturan (dari esx_LegacyFuel/config.lua)
local CONFIG = {
  Boros           = 3.0,      -- pengali pemakaian: 1.0 = asli, makin besar makin cepat habis
  TampilHud       = true,     -- teks "BBM xx%" di panel mobil hud.lua
  TampilBlip      = true,     -- Config.ShowAllGasStations
  SembunyikanBlipBawaan = true,
  JarakPompa      = 5.0,      -- pumpDistance < 5.0
  JarakKendaraan  = 5.0,      -- kendaraan harus sedekat ini dari pemain
  PenuhDi         = 95.0,     -- GetVehicleFuelLevel < 95 baru boleh diisi
  BiayaBagi       = 0.5,      -- biaya = tambahan / BiayaBagi (0.5 = $2 per 1%)
  HargaDrigen     = 130,      -- isi 50% ($100) + wadah ($30)
  IsiDrigen       = 50,       -- % tangki per drigen
  LamaTuang       = 6000,     -- ms
}

-- RPM tidak bisa dibaca di PS4: beban mesin diperkirakan dari kecepatan (0..1) dengan batas kecepatan ini (m/s)
local KECEPATAN_MAKS = 45.0
local PENGGUNAAN = { [10] = 1.4, [9] = 1.2, [8] = 1.0, [7] = 0.9, [6] = 0.8, [5] = 0.7, [4] = 0.5, [3] = 0.4, [2] = 0.2, [1] = 0.1, [0] = 0.0 }
local KELAS = { [0] = 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, [13] = 0.0, [14] = 0.5, [15] = 0.5, [16] = 0.5,
                [17] = 0.5, [18] = 0.5, [19] = 0.5, [20] = 0.5, [21] = 0.5 }
local IDLE_INDEKS = 2          -- mesin hidup diam: dihitung seperti RPM 0.2

local MODEL_POMPA = { -2007231801, 1339433404, 1694452750, 1933174915, -462817101, -469694731, -164877493 }

local SPBU = {
  { 49.4187, 2778.793, 58.043 }, { 263.894, 2606.463, 44.983 }, { 1039.958, 2671.134, 39.550 }, { 1207.260, 2660.175, 37.899 },
  { 2539.685, 2594.192, 37.944 }, { 2679.858, 3263.946, 55.240 }, { 2005.055, 3773.887, 32.403 }, { 1687.156, 4929.392, 42.078 },
  { 1701.314, 6416.028, 32.763 }, { 179.857, 6602.839, 31.868 }, { -94.4619, 6419.594, 31.489 }, { -2554.996, 2334.40, 33.078 },
  { -1800.375, 803.661, 138.651 }, { -1437.622, -276.747, 46.207 }, { -2096.243, -320.286, 13.168 }, { -724.619, -935.1631, 19.213 },
  { -526.019, -1211.003, 18.184 }, { -70.2148, -1761.792, 29.534 }, { 265.648, -1261.309, 29.292 }, { 819.653, -1028.846, 26.403 },
  { 1208.951, -1402.567, 35.224 }, { 1181.381, -330.847, 69.316 }, { 620.843, 269.100, 103.089 }, { 2581.321, 362.039, 108.468 },
  { 176.631, -1562.025, 29.263 }, { -319.292, -1471.715, 30.549 }, { 1784.324, 3330.55, 41.253 },
}

local DICT_ISI, ANIM_ISI = "timetable@gardener@filling_can", "gar_ig_5_filling_can"
-- kontrol yang dimatikan saat mengisi (Config.DisableKeys)
local KONTROL_MATI = { 0, 22, 23, 24, 29, 30, 31, 37, 44, 56, 82, 140, 166, 167, 168, 170, 288, 289, 311, 323 }

---------------------------------------------------------------- alat bantu
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end
local function me() return N.PLAYER_PED_ID() end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function lapor(s) native.notify(s) end
local function hash32(m) return (math.tointeger(m) or 0) & 0xFFFFFFFF end
local function jarak3(ax, ay, az, bx, by, bz) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2) end
local function jepit(n, a, b) return math.max(a, math.min(b, n)) end

local function teks(s, x, y, skala, r, g, b, tengah)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(r, g or r, b or r, 255)
  N.SET_TEXT_CENTRE(tengah and true or false)
  N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(s)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

---------------------------------------------------------------- isi tangki per kendaraan
local tangki = {}            -- entitas kendaraan -> isi (0..100, boleh pecahan)
local modelPompa = {}
for i, m in ipairs(MODEL_POMPA) do modelPompa[i] = hash32(m) end

BENSIN = {}

-- isi tangki dibulatkan 0..100, nil = belum pernah diisi / diketahui (dipakai mobil_dunia.lua untuk melapor ke relay)
function BENSIN.dapat(v)
  local f = v ~= nil and tangki[v] or nil
  if f then return jepit(math.floor(f + 0.5), 0, 100) end
  return nil
end

-- pasang isi tangki (dari snapshot relay, dealer, dsb). Angka di luar 0..100 diabaikan.
function BENSIN.set(v, n)
  n = tonumber(n)
  if v and n and n >= 0 and n <= 100 then tangki[v] = n + 0.0 end
end

-- isi tangki; kalau belum ada, mulai acak 20-80% seperti LegacyFuel (hanya untuk kendaraan yang bukan sepeda)
function BENSIN.ambil(v)
  if not ada(v) then return nil end
  if tangki[v] == nil then
    if (tonumber(N.GET_VEHICLE_CLASS(v)) or 0) == 13 then return nil end
    tangki[v] = math.random(200, 800) / 10
  end
  return tangki[v]
end

---------------------------------------------------------------- pemakaian bensin saat menyetir
local function pakai(v)
  local f = BENSIN.ambil(v)
  if not f then return end
  local kelas = KELAS[tonumber(N.GET_VEHICLE_CLASS(v)) or 0] or 1.0
  if ya(N.GET_IS_VEHICLE_ENGINE_RUNNING(v)) and kelas > 0 then
    local v_ms = tonumber(N.GET_ENTITY_SPEED(v)) or 0.0
    local idx = jepit(math.floor(v_ms / KECEPATAN_MAKS * 10 + 0.5), IDLE_INDEKS, 10)
    f = math.max(0.0, f - PENGGUNAAN[idx] * kelas * CONFIG.Boros / 10)
    tangki[v] = f
  end
  if f <= 0.0 then N.SET_VEHICLE_ENGINE_ON(v, false, true, true) end       -- tangki kosong: mesin mati
end

CreateThread(function()
  math.randomseed(GetGameTimer())
  local bersihAt = 0
  while true do
    local tunggu = 500
    if aktif() then
      local ped = me()
      if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then
        tunggu = 1000
        local v = N.GET_VEHICLE_PED_IS_IN(ped, false)
        if ada(v) and N.GET_PED_IN_VEHICLE_SEAT(v, -1) == ped then
          pcall(pakai, v)
          if (tangki[v] or 1) <= 0.0 then tunggu = 200 end
        end
      end
      if GetGameTimer() >= bersihAt then                      -- buang catatan kendaraan yang sudah tidak ada
        bersihAt = GetGameTimer() + 15000
        for e in pairs(tangki) do if not ada(e) then tangki[e] = nil end end
      end
    end
    Wait(tunggu)
  end
end)

---------------------------------------------------------------- pompa bensin
local function pompaTerdekat(x, y, z)
  local obj, jar = nil, 1000.0
  for _, h in ipairs(modelPompa) do
    local o = N.GET_CLOSEST_OBJECT_OF_TYPE(x, y, z, CONFIG.JarakPompa, h, false, false, false)
    if ada(o) then
      local ox, oy, oz = N.GET_ENTITY_COORDS(o, true)
      local d = jarak3(x, y, z, ox, oy, oz)
      if d < jar then obj, jar = o, d end
    end
  end
  return obj, jar
end

local sibuk = false
local menu = false            -- menu SPBU terbuka (dicek AKSI, inventory, ponsel, menu R3)
function BENSIN.terbuka() return menu end

local function muatAnim()
  N.REQUEST_ANIM_DICT(DICT_ISI)
  local t = GetGameTimer()
  while not ya(N.HAS_ANIM_DICT_LOADED(DICT_ISI)) and GetGameTimer() - t < 2000 do Wait(0) end
  return ya(N.HAS_ANIM_DICT_LOADED(DICT_ISI))
end

-- fuel:refuelFromPump + fuel:startFuelUpTick
local function isiBensin(pompa, v)
  sibuk = true
  local ped = me()
  local ok, err = pcall(function()
    N.TASK_TURN_PED_TO_FACE_ENTITY(ped, v, 1000)
    Wait(1000)
    N.SET_CURRENT_PED_WEAPON(ped, -1569615261, true)           -- tangan kosong
    local animOk = muatAnim()
    if animOk then N.TASK_PLAY_ANIM(ped, DICT_ISI, ANIM_ISI, 2.0, 8.0, -1, 50, 0.0, false, false, false) end

    local isi = BENSIN.ambil(v) or 0.0
    local biaya, uang = 0.0, JOB.uang()
    local tick = GetGameTimer()
    local jalan = true
    while jalan do
      Wait(0)
      for _, k in ipairs(KONTROL_MATI) do N.DISABLE_CONTROL_ACTION(0, k, true) end
      if not ada(v) or not aktif() or sekarat() then break end
      if animOk and not ya(N.IS_ENTITY_PLAYING_ANIM(ped, DICT_ISI, ANIM_ISI, 3)) then
        N.TASK_PLAY_ANIM(ped, DICT_ISI, ANIM_ISI, 2.0, 8.0, -1, 50, 0.0, false, false, false)
      end

      if GetGameTimer() - tick >= 500 then
        tick = GetGameTimer()
        local tambah = math.random(10, 20) / 10.0
        local ekstra = tambah / CONFIG.BiayaBagi
        if isi + tambah >= 100.0 then tambah, jalan = 100.0 - isi, false end        -- tangki penuh
        if uang < biaya + ekstra then
          jalan = false                                                              -- uang habis: berhenti
          lapor("Tidak cukup uang")
        else
          isi, biaya = isi + tambah, biaya + ekstra
          if (tangki[v] or 0) <= 0.0 then N.SET_VEHICLE_ENGINE_ON(v, false, true, false) end   -- bisa dihidupkan lagi
          tangki[v] = isi
        end
      end

      local vx, vy, vz = N.GET_ENTITY_COORDS(v, true)
      local px, py, pz = N.GET_ENTITY_COORDS(ped, true)
      teks(string.format("D-pad KANAN: batal   BBM %.1f%%   Biaya $%.1f", isi, biaya), 0.5, 0.90, 0.40, 255, 255, 255, true)
      local sopir = N.GET_PED_IN_VEHICLE_SEAT(v, -1)
      if AKSI and AKSI.tekan() then jalan = false end
      if sopir ~= nil and sopir ~= 0 then jalan = false end                           -- ada yang naik kendaraannya
      if jarak3(px, py, pz, vx, vy, vz) > 8.0 then jalan = false end                  -- menjauh dari kendaraan
    end

    if biaya > 0 then JOB.kurangUang(math.ceil(biaya)) end
  end)
  if not ok then native.notify("bensin: " .. tostring(err)) end
  pcall(function()
    N.CLEAR_PED_TASKS(ped)
    N.REMOVE_ANIM_DICT(DICT_ISI)
  end)
  sibuk = false
end

---------------------------------------------------------------- drigen
local function kendaraanDekat(x, y, z)
  local function cocok(v)
    if not ada(v) or (tonumber(N.GET_VEHICLE_CLASS(v)) or 0) == 13 then return false end
    local vx, vy, vz = N.GET_ENTITY_COORDS(v, true)
    return jarak3(x, y, z, vx, vy, vz) < CONFIG.JarakKendaraan
  end
  local v = N.GET_PLAYERS_LAST_VEHICLE()
  if cocok(v) then return v end
  for _, bendera in ipairs({ 70, 127 }) do
    v = N.GET_CLOSEST_VEHICLE(x, y, z, CONFIG.JarakKendaraan, 0, bendera)
    if cocok(v) then return v end
  end
  return nil
end

-- kendaraan yang bisa dituangi, atau nil + alasan (dipanggil inventory.lua sebelum drigen dikurangi)
function BENSIN.cekDrigen()
  if sibuk then return nil, "sedang mengisi bensin" end
  local ped = me()
  if not ya(N.IS_PED_ON_FOOT(ped)) then return nil, "turun dari kendaraan dulu" end
  local v = kendaraanDekat(N.GET_ENTITY_COORDS(ped, true))
  if not v then return nil, "tidak ada kendaraan di dekatmu" end
  if (BENSIN.ambil(v) or 100.0) >= CONFIG.PenuhDi then return nil, "tangki masih penuh" end
  return v
end

-- tuang satu drigen; true = berhasil. O = batal (drigen dikembalikan oleh inventory.lua)
function BENSIN.tuang(v)
  sibuk = true
  local ped = me()
  local ok, hasil = pcall(function()
    N.TASK_TURN_PED_TO_FACE_ENTITY(ped, v, 1000)
    Wait(1000)
    N.SET_CURRENT_PED_WEAPON(ped, -1569615261, true)
    local animOk = muatAnim()
    if animOk then N.TASK_PLAY_ANIM(ped, DICT_ISI, ANIM_ISI, 2.0, 8.0, -1, 50, 0.0, false, false, false) end
    local t = GetGameTimer()
    while GetGameTimer() - t < CONFIG.LamaTuang do
      Wait(0)
      for _, k in ipairs(KONTROL_MATI) do N.DISABLE_CONTROL_ACTION(0, k, true) end
      if not ada(v) or not aktif() or sekarat() then return false end
      if ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, 202)) then return false end
      local px, py, pz = N.GET_ENTITY_COORDS(ped, true)
      local vx, vy, vz = N.GET_ENTITY_COORDS(v, true)
      if jarak3(px, py, pz, vx, vy, vz) > 8.0 then return false end
      if PROGRES then PROGRES.gambar("Menuang bensin (O batal)", (GetGameTimer() - t) / CONFIG.LamaTuang) end
    end
    local lama = BENSIN.ambil(v) or 0.0
    if lama <= 0.0 then N.SET_VEHICLE_ENGINE_ON(v, false, true, false) end
    tangki[v] = math.min(100.0, lama + CONFIG.IsiDrigen)
    lapor(string.format("Bensin ditambah, sekarang %d%%", BENSIN.dapat(v)))
    return true
  end)
  pcall(function()
    N.CLEAR_PED_TASKS(ped)
    N.REMOVE_ANIM_DICT(DICT_ISI)
  end)
  sibuk = false
  if not ok then log("bensin: galat tuang: " .. tostring(hasil)) end
  return ok and hasil == true
end

---------------------------------------------------------------- menu SPBU
local function beliDrigen()
  if not (INVENTORY and INVENTORY.muat("drigen", 1)) then lapor("Tas penuh"); return end
  if JOB.uang() < CONFIG.HargaDrigen then lapor("Tidak cukup uang"); return end
  if INVENTORY.tambah("drigen", 1) then
    JOB.kurangUang(CONFIG.HargaDrigen)
    lapor("Berhasil beli Drigen Bensin\n-$" .. CONFIG.HargaDrigen)
  end
end

local function menuSpbu(pompa, v)
  menu = true
  local pilih, t = 1, GetGameTimer()
  local isi = v and BENSIN.ambil(v)
  local daftar = {
    not v and "Isi kendaraan (dekatkan kendaraanmu)"
      or (isi >= CONFIG.PenuhDi and "Isi kendaraan (tangki penuh)")
      or string.format("Isi kendaraan  -  $%d (penuh sekitar $%d)", math.floor(1 / CONFIG.BiayaBagi), math.ceil((100 - isi) / CONFIG.BiayaBagi)),
    string.format("Beli Drigen (isi %d%%)  -  $%d", CONFIG.IsiDrigen, CONFIG.HargaDrigen),
    "Batal",
  }
  local aksi = nil
  while aktif() and not sekarat() do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    N.DRAW_RECT(0.5, 0.5, 0.40, 0.24, 0, 0, 0, 210)
    teks("SPBU", 0.5, 0.39, 0.55, 255, 196, 0, true)
    for i, s in ipairs(daftar) do
      if i == pilih then teks("> " .. s .. " <", 0.5, 0.43 + i * 0.045, 0.38, 255, 196, 0, true)
      else teks(s, 0.5, 0.43 + i * 0.045, 0.38, 255, 255, 255, true) end
    end
    if GetGameTimer() - t > 300 then
      if ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, 172)) then pilih = (pilih - 2) % #daftar + 1 end
      if ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, 173)) then pilih = pilih % #daftar + 1 end
      if ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, 201)) then aksi = pilih break end
      if ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, 202)) then break end
    end
    Wait(0)
  end
  menu = false
  if aksi == 1 then
    if not v then lapor("Tidak ada kendaraanmu di dekat pompa")
    elseif (BENSIN.ambil(v) or 100.0) >= CONFIG.PenuhDi then lapor("Tangki masih penuh")
    elseif JOB.uang() <= 0 then lapor("Tidak cukup uang")
    else CreateThread(function() isiBensin(pompa, v) end) end
  elseif aksi == 2 then
    beliDrigen()
  end
end

CreateThread(function()
  while true do
    local tunggu = 600
    if aktif() and not sibuk and not sekarat() then
      local ped = me()
      if ya(N.IS_PED_ON_FOOT(ped)) then
        local x, y, z = N.GET_ENTITY_COORDS(ped, true)
        local pompa = pompaTerdekat(x, y, z)
        if pompa then
          tunggu = 0
          teks("D-pad KANAN: SPBU", 0.5, 0.90, 0.40, 255, 255, 255, true)
          if AKSI and AKSI.tekan() then
            local v = N.GET_PLAYERS_LAST_VEHICLE()
            local dekat = false
            if ada(v) and (tonumber(N.GET_VEHICLE_CLASS(v)) or 0) ~= 13 then
              local vx, vy, vz = N.GET_ENTITY_COORDS(v, true)
              dekat = jarak3(x, y, z, vx, vy, vz) < CONFIG.JarakKendaraan
            end
            local ok, err = pcall(menuSpbu, pompa, dekat and v or nil)
            if not ok then menu = false; log("bensin: galat menu: " .. tostring(err)) end
          end
        end
      end
    end
    Wait(tunggu)
  end
end)

---------------------------------------------------------------- ikon peta SPBU
local blips = {}
local blipCek = 0
local bufBlip = native.alloc(4)      -- REMOVE_BLIP menerima POINTER ke handle blip (lihat job.lua)

local function hapusBlip(b)
  if b and ya(N.DOES_BLIP_EXIST(b)) then
    native.poke(bufBlip, "i32", b)
    N.REMOVE_BLIP(bufBlip)
  end
  if b and BLIP_AMAN then BLIP_AMAN[b] = nil end
end

local function buatBlip(p)
  local b = N.ADD_BLIP_FOR_COORD(p[1], p[2], p[3])
  N.SET_BLIP_SPRITE(b, 361)
  N.SET_BLIP_SCALE(b, 0.8)
  N.SET_BLIP_COLOUR(b, 1)
  N.SET_BLIP_DISPLAY(b, 4)
  N.SET_BLIP_AS_SHORT_RANGE(b, true)
  N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME("SPBU")
  N.END_TEXT_COMMAND_SET_BLIP_NAME(b)
  if BLIP_AMAN then BLIP_AMAN[b] = true end
  return b
end

local function blipLengkap()
  if #blips < #SPBU then return false end
  for _, b in ipairs(blips) do
    if not (b and ya(N.DOES_BLIP_EXIST(b))) then return false end
  end
  return true
end

local function pasangBlip()
  for _, b in ipairs(blips) do hapusBlip(b) end
  blips = {}
  for i, p in ipairs(SPBU) do blips[i] = buatBlip(p) end
end

-- ikon SPBU bawaan game (sprite 361, bukan milik skrip) disembunyikan supaya tidak dobel dengan ikon di atas
local function sembunyikanBawaan()
  local b = N.GET_FIRST_BLIP_INFO_ID(361)
  local n = 0
  while b and b ~= 0 and ya(N.DOES_BLIP_EXIST(b)) and n < 200 do
    if not (BLIP_AMAN and BLIP_AMAN[b]) then
      N.SET_BLIP_DISPLAY(b, 0)
      N.SET_BLIP_ALPHA(b, 0)
    end
    b, n = N.GET_NEXT_BLIP_INFO_ID(361), n + 1
  end
end

CreateThread(function()
  local bersih = true
  while true do
    if aktif() then
      bersih = false
      if CONFIG.TampilBlip and not blipLengkap() and GetGameTimer() >= blipCek then
        blipCek = GetGameTimer() + 3000
        pasangBlip()
      end
      if CONFIG.SembunyikanBlipBawaan then pcall(sembunyikanBawaan) end
    elseif not bersih then
      bersih = true                                  -- keluar roleplay: ikon peta dilepas
      sibuk = false
      for _, b in ipairs(blips) do pcall(hapusBlip, b) end
      blips = {}
      tangki = {}
    end
    Wait(1000)
  end
end)
