-- narkoba.lua: port lucky_drugs (turunan esx_drugs, (C) Jérémie N'gadi, GPL-3.0) untuk PS4. KHUSUS JOB MAFIA.
--   * 4 barang, masing-masing punya ladang, tempat kemas, dan tempat jual sendiri (12 titik, Config.CircleZones).
--   * Blip dan marker hanya muncul (dan bisa dipakai) kalau job pemain Mafia. D-pad KANAN: panen / kemas / jual.
--   * 3 bahan = 1 bungkus (maks 30 bungkus). Harga jual naik menurut jumlah Polisi yang duty, dibayar uang tunai.

local N = Native

local POLISI_MIN  = 0        -- minimal polisi duty untuk panen / kemas / jual (RequiredCops di config)
local LAMA_PANEN  = 2500
local LAMA_KEMAS  = 3000
local LAMA_JUAL   = 3000
local BAHAN_PER_BUNGKUS, BUNGKUS_MAKS = 3, 30
local JUMLAH_TANAMAN = 10
local MUNCUL_LAGI = 20000    -- ms sebelum titik panen yang sudah diambil muncul lagi
local JARAK_PANEN, JARAK_AKSI = 1.6, 3.0

local function v(x, y, z) return { x = x, y = y, z = z } end
-- harga[n] = harga per bungkus saat ada n-1 polisi duty (angka terakhir berlaku untuk lebih banyak lagi)
local BARANG = {
  { nama = "Kecubung", bahan = "weed",  bungkus = "ganjakantong",  prop = "prop_weed_02", warna = 2,
    ladang = v(310.91, 4290.87, 45.15), kemas = v(-2187.59, 4250.89, 48.94), jual = v(-1172.14, -1571.77, 4.66),
    harga = { 100, 1000, 1100, 1200, 1300 } },
  { nama = "Micin",    bahan = "coke",  bungkus = "kokainkantong", prop = "bkr_prop_coke_tablepowder", warna = 4,
    ladang = v(2265.71, 4920.44, 40.94), kemas = v(176.08, 2230.73, 90.06), jual = v(-53.60, -2523.03, 7.40),
    harga = { 300, 3000, 3100, 3200, 3300, 3400 } },
  { nama = "Sianida",  bahan = "meth",  bungkus = "methkantong",   prop = "bkr_prop_meth_acetone", warna = 3,
    ladang = v(289.05, -2430.67, 8.04), kemas = v(2766.26, 1553.03, 24.50), jual = v(254.32, 374.09, 105.61),
    harga = { 400, 4000, 4100, 4200, 4300, 4400 } },
  { nama = "Borax",    bahan = "opium", bungkus = "opiumkantong",  prop = "bkr_prop_fakeid_binbag_01", warna = 5,
    ladang = v(-2175.45, 5181.44, 16.32), kemas = v(2329.88, 2571.9, 46.68), jual = v(162.57, -2199.75, 6.45),
    harga = { 200, 2000, 2100, 2200, 2300, 2400 } },
}
local JENIS = { { kunci = "ladang", nama = "Ladang", sprite = 496 }, { kunci = "kemas", nama = "Kemas", sprite = 478 },
                { kunci = "jual", nama = "Jual", sprite = 500 } }

local function ya(x) return x == true or (type(x) == "number" and x ~= 0) end
local function me() return N.PLAYER_PED_ID() end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function lapor(s) native.notify(s) end
local function mafia() return JOB ~= nil and JOB.mafia(JOB.job()) end
-- boleh panen + kemas: mafia, warga biasa (0), dan job non-WL. Job WL 1-5 (Polisi, Mechanic, Medis, Taxi, Pedagang) tidak.
local function bisaOlah()
  if JOB == nil then return false end
  local id = math.tointeger(JOB.job()) or 0
  return id == 0 or id >= 6
end
local function jarak(x, y, z, p) return math.sqrt((x - p.x) ^ 2 + (y - p.y) ^ 2 + (z - p.z) ^ 2) end

local function teks(str)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(0.40, 0.40)
  N.SET_TEXT_COLOUR(255, 255, 255, 255)
  N.SET_TEXT_CENTRE(true)
  N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(0.5, 0.90)
end

local function marker(p, z, ukuran, r, g, b)
  N.DRAW_MARKER(1, p.x, p.y, z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, ukuran, ukuran, 0.5, r, g, b, 110,
    false, true, 2, false, nil, nil, false)
end

local function jumlahPolisi()
  local n = 0
  for _, p in ipairs((ROLEPLAY.papan and ROLEPLAY.papan()) or {}) do
    if p.job == 1 and p.duty then n = n + 1 end
  end
  return n
end

local mintaAt = 0
local function segarPapan()
  if ROLEPLAY.mintaPapan and GetGameTimer() >= mintaAt then mintaAt = GetGameTimer() + 5000; ROLEPLAY.mintaPapan() end
end

local function cukupPolisi()
  if jumlahPolisi() >= POLISI_MIN then return true end
  lapor("Tidak cukup polisi, harus ada " .. POLISI_MIN .. " polisi duty")
  return false
end

---------------------------------------------------------------- blip (hanya mafia)
local blips = {}
local bufBlip = native.alloc(4)      -- REMOVE_BLIP menerima POINTER ke handle blip

local function hapusBlip()
  for _, b in ipairs(blips) do
    if ya(N.DOES_BLIP_EXIST(b)) then native.poke(bufBlip, "i32", b); N.REMOVE_BLIP(bufBlip) end
    if BLIP_AMAN then BLIP_AMAN[b] = nil end
  end
  blips = {}
end

local function pasangBlip()
  for _, d in ipairs(BARANG) do
    for _, j in ipairs(JENIS) do
      local p = d[j.kunci]
      local b = N.ADD_BLIP_FOR_COORD(p.x, p.y, p.z)
      if b and b ~= 0 then
        N.SET_BLIP_SPRITE(b, j.sprite)
        N.SET_BLIP_DISPLAY(b, 2)
        N.SET_BLIP_COLOUR(b, d.warna)
        N.SET_BLIP_SCALE(b, 0.7)
        N.SET_BLIP_AS_SHORT_RANGE(b, false)   -- terlihat dari jauh, sama seperti blip Markas
        N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
        N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(j.nama .. " " .. d.nama)
        N.END_TEXT_COMMAND_SET_BLIP_NAME(b)
        if BLIP_AMAN then BLIP_AMAN[b] = true end
        blips[#blips + 1] = b
      end
    end
  end
end

local function blipLengkap()
  if #blips == 0 then return false end
  for _, b in ipairs(blips) do
    if not ya(N.DOES_BLIP_EXIST(b)) then return false end
  end
  return true
end

---------------------------------------------------------------- tanaman di ladang (objek lokal)
local ladangAktif            -- { d = barang, titik = { {x,y,z,obj,kembali} } }
local bufTanah, bufObj = native.alloc(4), native.alloc(4)

local function hapusObj(t)
  if t.obj and ya(N.DOES_ENTITY_EXIST(t.obj)) then
    N.SET_ENTITY_AS_MISSION_ENTITY(t.obj, true, true)
    native.poke(bufObj, "i32", t.obj)
    N.DELETE_OBJECT(bufObj)
  end
  t.obj = nil
end

local function tutupLadang()
  if not ladangAktif then return end
  for _, t in ipairs(ladangAktif.titik) do hapusObj(t) end
  ladangAktif = nil
end

local function bukaLadang(d)
  tutupLadang()
  local titik = {}
  for i = 1, JUMLAH_TANAMAN do                  -- melingkar, jarak dari pusat 4..12 m (tetap, bukan acak)
    local a, r = i * 2.399963, 4.0 + (i % 3) * 4.0
    titik[i] = { x = d.ladang.x + math.cos(a) * r, y = d.ladang.y + math.sin(a) * r, z = d.ladang.z - 1.0, kembali = 0 }
  end
  ladangAktif = { d = d, titik = titik }
end

-- paling banyak satu objek per putaran (hindari tersendat); tanah dicari ulang sampai collision termuat
local function isiLadang()
  local L, now = ladangAktif, GetGameTimer()
  local model = native.joaat(L.d.prop)
  local adaModel = ya(N.IS_MODEL_IN_CDIMAGE(model))
  if adaModel then N.REQUEST_MODEL(model) end
  for _, t in ipairs(L.titik) do
    if not t.tanah and ya(N.GET_GROUND_Z_FOR_3D_COORD(t.x, t.y, L.d.ladang.z + 15.0, bufTanah, false)) then
      t.z, t.tanah = native.peek(bufTanah, "f32"), true
    end
    if adaModel and t.tanah and not t.obj and now >= t.kembali and ya(N.HAS_MODEL_LOADED(model)) then
      local o = N.CREATE_OBJECT(model, t.x, t.y, t.z, false, false, false)
      if o and o ~= 0 then
        N.PLACE_OBJECT_ON_GROUND_PROPERLY(o)
        N.FREEZE_ENTITY_POSITION(o, true)
        t.obj = o
      end
      return
    end
  end
end

---------------------------------------------------------------- aksi
local sibuk = false
NARKOBA = {}
function NARKOBA.terbuka() return sibuk end

-- progress bar; false kalau dibatalkan (O), mati, pindah job, atau menjauh
local function tunggu(label, ms, p)
  local t = GetGameTimer()
  while GetGameTimer() - t < ms do
    local x, y, z = N.GET_ENTITY_COORDS(me(), true)
    if not aktif() or sekarat() or not bisaOlah() or jarak(x, y, z, p) > JARAK_AKSI + 1.0 then return false end
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    N.ENABLE_CONTROL_ACTION(0, 1, true); N.ENABLE_CONTROL_ACTION(0, 2, true)
    if ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, 202)) then return false end
    if PROGRES and PROGRES.gambar then PROGRES.gambar(label .. " (O: batal)", (GetGameTimer() - t) / ms) end
    Wait(0)
  end
  return true
end

local function animasi()
  local dict = "creatures@rottweiler@tricks@"
  N.REQUEST_ANIM_DICT(dict)
  local t = GetGameTimer()
  while not ya(N.HAS_ANIM_DICT_LOADED(dict)) and GetGameTimer() - t < 2000 do Wait(0) end
  if ya(N.HAS_ANIM_DICT_LOADED(dict)) then N.TASK_PLAY_ANIM(me(), dict, "petting_franklin", 8.0, -8.0, -1, 49, 0.0, false, false, false) end
end

local function panen(d, t)
  if not cukupPolisi() then return end
  if not INVENTORY.muat(d.bahan, 1) then lapor("inventory penuh"); return end
  animasi()
  if tunggu("Memanen " .. d.nama, LAMA_PANEN, t) and INVENTORY.tambah(d.bahan, 1) then
    hapusObj(t)
    t.kembali = GetGameTimer() + MUNCUL_LAGI
    lapor(d.nama .. " +1 (" .. INVENTORY.jumlah(d.bahan) .. ")")
  end
end

local function kemas(d)
  while cukupPolisi() do
    if INVENTORY.jumlah(d.bungkus) >= BUNGKUS_MAKS then lapor("bungkusan sudah terlalu banyak"); return end
    if INVENTORY.jumlah(d.bahan) < BAHAN_PER_BUNGKUS then lapor(d.nama .. " tidak cukup (butuh " .. BAHAN_PER_BUNGKUS .. ")"); return end
    animasi()
    if not tunggu("Mengemas " .. d.nama, LAMA_KEMAS, d.kemas) then return end
    if not INVENTORY.kurang(d.bahan, BAHAN_PER_BUNGKUS) then return end
    if not INVENTORY.tambah(d.bungkus, 1) then INVENTORY.tambah(d.bahan, BAHAN_PER_BUNGKUS); lapor("inventory penuh"); return end
  end
end

-- laporan ke polisi duty saat ada penjualan: hanya nama daerah, tanpa blip / waypoint
local DAERAH = { "Vespucci Beach", "Elysian Island", "Vinewood", "Banning" }   -- urutan sama dengan BARANG (titik jual)
local LAPOR_JEDA = 60000       -- ms: penjualan beruntun di satu titik hanya dilaporkan sekali per menit
local laporAt = {}
local function laporTransaksi(d)
  for i, b in ipairs(BARANG) do
    if b == d and GetGameTimer() >= (laporAt[i] or 0) and ROLEPLAY.kirimJob then
      laporAt[i] = GetGameTimer() + LAPOR_JEDA
      ROLEPLAY.kirimJob("ilegal " .. i, "*")
    end
  end
end
function NARKOBA.daerah(i) return DAERAH[i] end

local function jual(d)
  while mafia() and cukupPolisi() do
    if INVENTORY.jumlah(d.bungkus) < 1 then lapor("Tidak ada bungkus " .. d.nama .. " untuk dijual"); return end
    laporTransaksi(d)
    if not tunggu("Menjual " .. d.nama, LAMA_JUAL, d.jual) then return end
    if not INVENTORY.kurang(d.bungkus, 1) then return end
    local harga = d.harga[math.min(#d.harga, jumlahPolisi() + 1)]
    JOB.tambahUang(harga)
    lapor("Terjual 1 bungkus " .. d.nama .. "  +$" .. harga)
  end
end

local function mulai(fn, ...)
  if sibuk or not INVENTORY then return end
  if ya(N.IS_PED_IN_ANY_VEHICLE(me(), false)) then lapor("Turun dari kendaraan dulu"); return end
  sibuk = true
  local arg = { ... }
  CreateThread(function()
    local ok, err = pcall(fn, table.unpack(arg))
    if not ok then log("narkoba: galat: " .. tostring(err)) end
    N.CLEAR_PED_TASKS(me())
    sibuk = false
  end)
end

---------------------------------------------------------------- loop utama
CreateThread(function()
  while true do
    local jeda = 500
    if aktif() and bisaOlah() then
      if not mafia() then
        if #blips > 0 then hapusBlip() end                      -- blip peta khusus mafia
      elseif not blipLengkap() then hapusBlip(); pasangBlip() end   -- pasang ulang kalau ada yang hilang
      segarPapan()
      local x, y, z = N.GET_ENTITY_COORDS(me(), true)
      local dekatLadang, petunjuk, aksi
      for _, d in ipairs(BARANG) do
        if jarak(x, y, z, d.ladang) < 60.0 then dekatLadang = d end
        for _, j in ipairs({ "kemas", "jual" }) do
          local p = d[j]
          local jr = jarak(x, y, z, p)
          if jr < 30.0 and (j ~= "jual" or mafia()) then   -- jual: khusus mafia
            jeda = 0
            marker(p, p.z - 1.0, 2.0, j == "jual" and 60 or 70, j == "jual" and 200 or 140, j == "jual" and 90 or 255)
            if jr < JARAK_AKSI then
              petunjuk = "D-pad KANAN: " .. (j == "jual" and "Jual " or "Kemas ") .. d.nama
              aksi = function() mulai(j == "jual" and jual or kemas, d) end
            end
          end
        end
      end
      if dekatLadang then
        jeda = 0
        if not ladangAktif or ladangAktif.d ~= dekatLadang then bukaLadang(dekatLadang) end
        isiLadang()
        local now = GetGameTimer()
        for _, t in ipairs(ladangAktif.titik) do
          if now >= t.kembali then
            marker(t, t.z, 0.8, 80, 220, 80)
            local dx, dy = x - t.x, y - t.y
            if dx * dx + dy * dy < JARAK_PANEN * JARAK_PANEN and math.abs(z - t.z) < 3.0 then
              petunjuk = "D-pad KANAN: Panen " .. dekatLadang.nama
              aksi = function() mulai(panen, dekatLadang, t) end
            end
          end
        end
      else
        tutupLadang()
      end
      if aksi and not sibuk and not sekarat() then
        teks(petunjuk)
        if AKSI and AKSI.tekan() then aksi() end
      end
    else
      if #blips > 0 then hapusBlip() end       -- job WL / tidak aktif: blip dan tanaman dihapus
      tutupLadang()
    end
    Wait(jeda)
  end
end)

---------------------------------------------------------------- pintu geser di dekat tempat jual Micin (untuk SEMUA pemain)
-- Nama model pintunya belum diketahui: dicari dengan sinar ke 8 arah, lalu dibuka kuncinya dan dibuat otomatis.
local PINTU = { x = -53.60, y = -2523.03, z = 7.40, area = 40.0, sinar = 10.0, buka = 7.0 }
local pintuSudah = {}                     -- hash pintu -> true (sudah didaftarkan)
local ptrHit, ptrAkhir, ptrNormal, ptrEnt = native.alloc(8), native.alloc(16), native.alloc(16), native.alloc(8)

local function bukaPintu(ent)
  local model = N.GET_ENTITY_MODEL(ent)
  local x, y, z = N.GET_ENTITY_COORDS(ent, true)
  if jarak(x, y, z, PINTU) > PINTU.area then return end
  N.SET_STATE_OF_CLOSEST_DOOR_OF_TYPE(model, x, y, z, false, 0.0, false)
  -- posisi dibulatkan 4 m: daun pintu yang sedang bergeser tidak didaftarkan berulang
  local id = native.joaat(string.format("pintu_micin_%d_%d_%d", model, math.floor(x / 4), math.floor(y / 4)))
  if not pintuSudah[id] then
    pintuSudah[id] = true
    N.ADD_DOOR_TO_SYSTEM(id, model, x, y, z, false, false, false)
    log(string.format("[pintu micin] model=%d (0x%08X) di %.2f %.2f %.2f", model, model & 0xFFFFFFFF, x, y, z))
  end
  N.DOOR_SYSTEM_SET_AUTOMATIC_DISTANCE(id, PINTU.buka, false, true)
  N.DOOR_SYSTEM_SET_DOOR_STATE(id, 0, false, true)          -- 0 = tidak terkunci
end

local function cariPintu()
  local ped = me()
  local x, y, z = N.GET_ENTITY_COORDS(ped, true)
  if jarak(x, y, z, PINTU) > PINTU.area then return end
  for i = 0, 7 do
    local a = i * math.pi / 4
    native.poke(ptrHit, "i32", 0)
    native.poke(ptrEnt, "i32", 0)
    local ray = N.START_SHAPE_TEST_CAPSULE(x, y, z, x + math.cos(a) * PINTU.sinar, y + math.sin(a) * PINTU.sinar, z, 0.6, 16, ped, 7)
    N.GET_SHAPE_TEST_RESULT(ray, ptrHit, ptrAkhir, ptrNormal, ptrEnt)
    local ent = native.peek(ptrEnt, "i32")
    if native.peek(ptrHit, "i32") ~= 0 and ent and ent ~= 0 and ya(N.IS_ENTITY_AN_OBJECT(ent)) then bukaPintu(ent) end
  end
end

CreateThread(function()
  local sudahLapor = false
  while true do
    if aktif() then
      local ok, err = pcall(cariPintu)
      if not ok and not sudahLapor then sudahLapor = true; log("narkoba: pintu micin: " .. tostring(err)) end
    end
    Wait(500)
  end
end)
