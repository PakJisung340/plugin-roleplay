-- modif.lua: modifikasi kendaraan (pribadi, dinas, maupun lainnya) oleh Mechanic (menu di titik bengkel, job.lua).
-- Hasilnya disimpan relay.py di modif.json (kunci model + plat) dan dipasang di layar SEMUA pemain.
-- Paket: kirim "g<id> g <model> <plat>" | "g<id> t <idSopir>" | "g<id> s <model> <plat> <mod>" | "g<id> n <0|1>" (NOS)
--        balasan "g p <model> <plat> <mod|->" | "g t <idSopir> <model> <mod|->" | "g ok" | "g tolak" | "g n <idSopir> <0|1>"
-- <mod> = "kunci:nilai,..."; kunci 0..16 bagian, 17 nitrous (flag has nitrous), 18 turbo, 22 xenon, 23 velg, 100 tipe velg, 101 kaca, 102 plat, 200/201 warna.

local N = Native
MODIF = {}

-- titik modifikasi (ganti di sini kalau mau dipindah); h = arah hadap kendaraan saat dimodif
MODIF.POS = { x = -338.24, y = -138.10, z = 38.60, h = 271.6 }
local data, ditanya = {}, {}        -- "model-plat" -> mod; kunci -> kapan terakhir ditanyakan
local sopir = {}                    -- idSopir -> { model, mod }
local terpasang = {}                -- entitas -> "kunci=mod" yang sudah dipasang
local menu = nil                    -- menu yang sedang terbuka
local punyaNos = {}                 -- entitas -> true kalau kendaraan punya NOS (flag has nitrous)

-- NOS: tahan LINGKARAN saat menyetir
local NOS = { TOMBOL = 80, HABIS = 3.0, ISI = 15.0, TENAGA = 2.0, DORONG = 1.8,
              AKSEL = 12.0, MAKS = 75.0 }   -- AKSEL: tambahan kecepatan (m/detik per detik); MAKS: batas (75 = 270 km/jam)
local tangki = {}                   -- entitas -> isi tabung 0.0..1.0
local nyala, siap, lalu = nil, false, 0
local terkirimNos, kirimNosAt = false, 0
local nosTeman, apiTeman = {}, {}   -- idSopir -> kapan terakhir lapor menyala; idSopir -> entitas yang apinya menyala
local bufA, bufB = native.alloc(4), native.alloc(4)

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function me() return N.PLAYER_PED_ID() end
local function lapor(s) native.notify(s) end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function hash32(m) return (math.tointeger(m) or 0) & 0xFFFFFFFF end
local function i32(v)
  v = (math.tointeger(v) or 0) & 0xFFFFFFFF
  if v >= 0x80000000 then v = v - 0x100000000 end
  return v
end
local function kirim(s)
  local id = ROLEPLAY.id and ROLEPLAY.id()
  if id then native.udp_send("MABAR1g" .. id .. " " .. s) end
end

local function urai(s)
  local t = {}
  for k, v in (s or ""):gmatch("(%d+):(%-?%d+)") do t[tonumber(k)] = tonumber(v) end
  return t
end

local function gabung(t)
  local kunci, out = {}, {}
  for k in pairs(t) do kunci[#kunci + 1] = k end
  table.sort(kunci)
  for _, k in ipairs(kunci) do out[#out + 1] = k .. ":" .. t[k] end
  return table.concat(out, ",")
end

local function warna(v)
  N.GET_VEHICLE_COLOURS(v, bufA, bufB)
  return native.peek(bufA, "i32") or 0, native.peek(bufB, "i32") or 0
end

-- NOS hanya untuk mobil (motor, sepeda, perahu, heli, pesawat tidak bisa)
local function mobil(v) return ya(N.IS_THIS_MODEL_A_CAR(N.GET_ENTITY_MODEL(v))) end

local function pasang(v, t)
  N.SET_VEHICLE_MOD_KIT(v, 0)
  if t[100] then N.SET_VEHICLE_WHEEL_TYPE(v, t[100]) end     -- tipe velg harus sebelum velg
  for k = 0, 16 do if t[k] then N.SET_VEHICLE_MOD(v, k, t[k], false) end end
  if t[23] then N.SET_VEHICLE_MOD(v, 23, t[23], false) end
  if t[17] then
    local nos = t[17] == 1 and mobil(v)             -- data NOS lama di motor diabaikan
    N.TOGGLE_VEHICLE_MOD(v, 17, nos)
    punyaNos[v] = nos or nil
  end
  if t[18] then N.TOGGLE_VEHICLE_MOD(v, 18, t[18] == 1) end
  if t[22] then N.TOGGLE_VEHICLE_MOD(v, 22, t[22] == 1) end
  if t[101] then N.SET_VEHICLE_WINDOW_TINT(v, t[101]) end
  if t[102] then N.SET_VEHICLE_NUMBER_PLATE_TEXT_INDEX(v, t[102]) end
  if t[200] and t[201] then N.SET_VEHICLE_COLOURS(v, t[200], t[201]) end
end

-- keadaan kendaraan sekarang (dipakai sebagai isi awal menu dan untuk membatalkan)
local function baca(v)
  N.SET_VEHICLE_MOD_KIT(v, 0)
  local t = {}
  for k = 0, 16 do t[k] = i32(N.GET_VEHICLE_MOD(v, k)) end
  t[23] = i32(N.GET_VEHICLE_MOD(v, 23))
  t[17] = (mobil(v) and (punyaNos[v] or ya(N.IS_TOGGLE_MOD_ON(v, 17)))) and 1 or 0
  t[18] = ya(N.IS_TOGGLE_MOD_ON(v, 18)) and 1 or 0
  t[22] = ya(N.IS_TOGGLE_MOD_ON(v, 22)) and 1 or 0
  t[100] = math.max(0, i32(N.GET_VEHICLE_WHEEL_TYPE(v)))
  t[101] = math.max(0, i32(N.GET_VEHICLE_WINDOW_TINT(v)))
  t[102] = math.max(0, i32(N.GET_VEHICLE_NUMBER_PLATE_TEXT_INDEX(v)))
  t[200], t[201] = warna(v)
  return t
end

---------------------------------------------------------------- menu
local NAMA = { [11] = "Mesin", [12] = "Rem", [13] = "Transmisi", [15] = "Suspensi", [16] = "Armor",
  [0] = "Spoiler", [1] = "Bumper depan", [2] = "Bumper belakang", [3] = "Side skirt", [4] = "Knalpot", [5] = "Rangka",
  [6] = "Grill", [7] = "Kap mesin", [8] = "Fender kiri", [9] = "Fender kanan", [10] = "Atap", [14] = "Klakson" }
local URUTAN = { 11, 12, 13, 15, 16, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 14 }

local function susunBaris(v, t)
  local b = {}
  local function tambah(k, nama, min, max) b[#b + 1] = { k = k, nama = nama, min = min, max = max } end
  for _, k in ipairs(URUTAN) do                    -- hanya bagian yang tersedia untuk model ini
    local n = i32(N.GET_NUM_VEHICLE_MODS(v, k))
    if n > 0 then tambah(k, NAMA[k], -1, n - 1) end
  end
  if mobil(v) then tambah(17, "Nitrous (NOS)", 0, 1) end
  tambah(18, "Turbo", 0, 1)
  tambah(22, "Lampu xenon", 0, 1)
  tambah(100, "Tipe velg", 0, 7)
  local velg = i32(N.GET_NUM_VEHICLE_MODS(v, 23))
  if velg > 0 then tambah(23, "Velg", -1, velg - 1) end
  tambah(101, "Kaca film", 0, 5)
  tambah(102, "Jenis plat", 0, 5)
  tambah(200, "Warna utama", 0, 159)
  tambah(201, "Warna kedua", 0, 159)
  b[#b + 1] = { nama = "SIMPAN", simpan = true }
  b[#b + 1] = { nama = "BATAL", batal = true }
  return b
end

local function teks(str, x, y, skala, w)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(w, w, w, 255)
  N.SET_TEXT_CENTRE(true)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

local function label(b, t)
  if not b.k then return b.nama end
  local v = t[b.k] or 0
  local isi
  if b.k == 17 or b.k == 18 or b.k == 22 then isi = v == 1 and "ON" or "OFF"
  elseif b.k >= 100 then isi = tostring(v)
  else isi = v < 0 and "Standar" or ((v + 1) .. "/" .. (b.max + 1)) end
  return b.nama .. "   < " .. isi .. " >"
end

local function gambar(m)
  local TAMPIL = 10
  local awal = math.max(1, math.min(m.sel - 4, #m.baris - TAMPIL + 1))
  local n = math.min(TAMPIL, #m.baris)
  local tinggi = 0.09 + n * 0.045
  local atas = 0.5 - tinggi / 2
  N.DRAW_RECT(0.18, 0.5, 0.3, tinggi, 15, 15, 15, 210)
  teks("MODIFIKASI  " .. m.sel .. "/" .. #m.baris, 0.18, atas + 0.008, 0.45, 255)
  for i = 0, n - 1 do
    local b = m.baris[awal + i]
    local y = atas + 0.055 + i * 0.045
    local pilih = awal + i == m.sel
    if pilih then N.DRAW_RECT(0.18, y + 0.017, 0.29, 0.042, 240, 240, 240, 255) end
    teks(label(b, m.t), 0.18, y, 0.36, pilih and 10 or 230)
  end
end

local function lepas(m)
  if m and ada(m.v) then N.FREEZE_ENTITY_POSITION(m.v, false) end
end

local function tutup(simpan)
  local m = menu
  menu = nil
  lepas(m)
  if not m then return end
  if not simpan then                                 -- batal: pemain lain kembali melihat tampilan semula
    for _ = 1, 2 do kirim("v " .. m.kunci:gsub("%-", " ") .. " " .. gabung(m.awal)) end
  end
  if not ada(m.v) then return end
  if simpan then
    local s = gabung(m.t)
    data[m.kunci] = s
    terpasang[m.v] = m.kunci .. "=" .. s
    local model, plat = m.kunci:match("^(%d+)%-(%d+)$")
    for _ = 1, 2 do kirim("s " .. model .. " " .. plat .. " " .. s) end     -- dua kali: UDP bisa hilang
  else
    pasang(m.v, m.awal)
  end
end

local function jalankan()
  local m = menu
  N.DISABLE_ALL_CONTROL_ACTIONS(0)
  N.ENABLE_CONTROL_ACTION(0, 1, true); N.ENABLE_CONTROL_ACTION(0, 2, true)   -- kamera tetap bisa diputar
  if N.GET_PED_IN_VEHICLE_SEAT(m.v, -1) ~= me() then tutup(false); return end   -- keluar dari kursi sopir: batal
  if tekan(172) then m.sel = (m.sel - 2) % #m.baris + 1 end
  if tekan(173) then m.sel = m.sel % #m.baris + 1 end
  local b = m.baris[m.sel]
  local arah = (tekan(175) and 1) or (tekan(174) and -1) or 0
  if arah ~= 0 and b.k then
    local nilai = (m.t[b.k] or 0) + arah
    if nilai > b.max then nilai = b.min elseif nilai < b.min then nilai = b.max end
    m.t[b.k] = nilai
    pasang(m.v, m.t)                                   -- langsung terlihat
    if b.k == 100 then                                 -- ganti tipe velg: daftar velg berubah
      m.t[23] = -1
      pasang(m.v, m.t)
      m.baris = susunBaris(m.v, m.t)
      for i, c in ipairs(m.baris) do if c.k == 100 then m.sel = i end end
    end
  end
  gambar(m)
  -- realtime: kirim pilihan ke pemain lain begitu berubah (paling cepat tiap 200 ms), diulang tiap 1 dtk karena UDP bisa hilang
  local now, isi = GetGameTimer(), gabung(m.t)
  local lewat = now - (m.kirimAt or 0)
  if (isi ~= m.terkirim and lewat >= 200) or lewat >= 1000 then
    m.kirimAt, m.terkirim = now, isi
    local model, plat = m.kunci:match("^(%d+)%-(%d+)$")
    kirim("v " .. model .. " " .. plat .. " " .. isi)
  end
  if tekan(202) then tutup(false)
  elseif tekan(201) then
    if b.simpan then tutup(true); lapor("modifikasi disimpan")
    elseif b.batal then tutup(false) end
  end
end

---------------------------------------------------------------- NOS
-- dorongan nyata: pengali torsi saja hampir tidak terasa, apalagi saat mobil sudah kencang
local function dorongNos(v, dt)
  if not ya(N.IS_VEHICLE_ON_ALL_WHEELS(v)) or not ya(N.GET_IS_VEHICLE_ENGINE_RUNNING(v)) then return end
  if (tonumber(N.GET_VEHICLE_ENGINE_HEALTH(v)) or 1000.0) < 200.0 then return end      -- mesin rusak parah: tanpa boost
  local _, maju = N.GET_ENTITY_SPEED_VECTOR(v, true)
  maju = tonumber(maju) or 0.0
  if maju > 0.5 and maju < NOS.MAKS then N.SET_VEHICLE_FORWARD_SPEED(v, math.min(NOS.MAKS, maju + NOS.AKSEL * dt)) end
end

-- dipakai kerusakan.lua: tanpa ini pengali torsi NOS tertimpa setiap frame
function MODIF.tenagaNos(v) return (nyala == v) and NOS.DORONG or 1.0 end

local function matikanNos()
  if nyala then
    N.ANIMPOSTFX_STOP("RaceTurbo")
    if ada(nyala) then N.SET_OVERRIDE_NITROUS_LEVEL(nyala, false, 0.0, 0.0, 0.0, false) end
  end
  nyala = nil
end

-- menu lain yang juga memakai LINGKARAN (tombol kembali)
local function adaMenu()
  for _, m in ipairs({ { RADIO, "terbuka" }, { INVENTORY, "terbuka" }, { JISUNG_ADMIN, "terbuka" }, { OBROLAN, "sibuk" },
                       { JOB, "menuTerbuka" }, { GARASI, "terbuka" } }) do
    local t = m[1]
    if t and t[m[2]] and t[m[2]]() then return true end
  end
  return false
end

local function jalankanNos(now)
  local dt = math.min(0.1, math.max(0, now - lalu) / 1000)
  lalu = now
  local ped = me()
  local v = ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) and N.GET_VEHICLE_PED_IS_IN(ped, false) or nil
  if not (v and ada(v) and punyaNos[v] and N.GET_PED_IN_VEHICLE_SEAT(v, -1) == ped)
     or (KEMATIAN and KEMATIAN.sekarat) or adaMenu() then
    matikanNos(); siap = false; return
  end
  N.DISABLE_CONTROL_ACTION(0, NOS.TOMBOL, true)
  if not ya(N.HAS_NAMED_PTFX_ASSET_LOADED("veh_xs_vehicle_mods")) then
    N.REQUEST_NAMED_PTFX_ASSET("veh_xs_vehicle_mods")          -- efek api NOS
  end
  local isi = tangki[v] or 1.0
  -- hanya menyala kalau tombol BARU ditekan di kendaraan (bukan sisa menutup menu)
  if tekan(NOS.TOMBOL) then siap = true end
  local tahan = siap and ya(N.IS_DISABLED_CONTROL_PRESSED(0, NOS.TOMBOL))
  if tahan and isi > 0.0 then
    isi = math.max(0.0, isi - dt / NOS.HABIS)
    if nyala ~= v then N.ANIMPOSTFX_PLAY("RaceTurbo", 0, false) end     -- efek layar, sekali tiap dinyalakan
    nyala = v
    dorongNos(v, dt)
    N.SET_OVERRIDE_NITROUS_LEVEL(v, true, isi, NOS.TENAGA, 1.0, false)
    N.SET_VEHICLE_CHEAT_POWER_INCREASE(v, NOS.DORONG)
  else
    siap = false
    matikanNos()
    isi = math.min(1.0, isi + dt / NOS.ISI)
  end
  tangki[v] = isi
  -- bar isi tabung
  N.DRAW_RECT(0.5, 0.94, 0.12, 0.012, 0, 0, 0, 160)
  if isi > 0.0 then N.DRAW_RECT(0.44 + 0.06 * isi, 0.94, 0.12 * isi, 0.008, 40, 170, 255, 230) end
end

-- beri tahu pemain lain: diulang tiap 250 ms selama menyala karena UDP bisa hilang
local function kabariNos(now)
  if nyala then
    if not terkirimNos or now - kirimNosAt >= 250 then
      terkirimNos, kirimNosAt = true, now
      kirim("n 1")
    end
  elseif terkirimNos then
    terkirimNos = false
    for _ = 1, 2 do kirim("n 0") end
  end
end

local function padamTeman(id)
  local v = apiTeman[id]
  if v and ada(v) then N.SET_OVERRIDE_NITROUS_LEVEL(v, false, 0.0, 0.0, 0.0, false) end
  apiTeman[id] = nil
end

-- pasang efek NOS di salinan kendaraan pemain lain
local function nosPemainLain(now)
  if not (next(nosTeman) or next(apiTeman)) then return end
  local mobil = {}
  for _, m in ipairs((ROLEPLAY.mobilTeman and ROLEPLAY.mobilTeman()) or {}) do mobil[m[1]] = m[2] end
  for id, v in pairs(apiTeman) do
    if mobil[id] ~= v or not nosTeman[id] then padamTeman(id) end
  end
  for id, at in pairs(nosTeman) do
    local v = mobil[id]
    if now - at > 1000 then                              -- tidak ada kabar lagi (putus / paket "0" hilang)
      nosTeman[id] = nil; padamTeman(id)
    elseif v and ada(v) then
      if not ya(N.HAS_NAMED_PTFX_ASSET_LOADED("veh_xs_vehicle_mods")) then
        N.REQUEST_NAMED_PTFX_ASSET("veh_xs_vehicle_mods")
      end
      N.SET_OVERRIDE_NITROUS_LEVEL(v, true, 1.0, NOS.TENAGA, 1.0, false)
      apiTeman[id] = v
    end
  end
end

---------------------------------------------------------------- dipanggil job.lua / roleplay.lua
function MODIF.terbuka() return menu ~= nil end

-- dipakai jisung_admin.lua: kirim tuning kendaraan yang sudah tercatat ke server supaya sama di semua layar
function MODIF.simpan(v)
  if not (v and ada(v)) then return end
  for _, m in ipairs((DUNIA and DUNIA.semua and DUNIA.semua()) or {}) do
    if m[1] == v then
      local model, plat = hash32(N.GET_ENTITY_MODEL(v)), m[2]
      local kunci, s = model .. "-" .. plat, gabung(baca(v))
      data[kunci] = s
      terpasang[v] = kunci .. "=" .. s
      for _ = 1, 2 do kirim("s " .. model .. " " .. plat .. " " .. s) end     -- dua kali: UDP bisa hilang
      return
    end
  end
end

function MODIF.buka()
  if menu then return end
  local ped = me()
  local v = ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) and N.GET_VEHICLE_PED_IS_IN(ped, false) or nil
  if not (v and ada(v) and N.GET_PED_IN_VEHICLE_SEAT(v, -1) == ped) then
    lapor("masuk ke kendaraan yang mau dimodif\n(duduk di kursi sopir)"); return
  end
  local plat = DUNIA and DUNIA.kenali and DUNIA.kenali(v) or nil      -- salinan mobil pelanggan: pakai plat aslinya
  for _, m in ipairs((DUNIA and DUNIA.semua and DUNIA.semua()) or {}) do
    if m[1] == v then plat = m[2]; break end
  end
  -- kendaraan yang belum tercatat (hasil spawn dll.) didaftarkan seperti kendaraan dinas, supaya punya plat dan terlihat pemain lain
  if not plat and DUNIA and DUNIA.daftarDinas then plat = DUNIA.daftarDinas(v) end
  if not plat then lapor("kendaraan ini tidak bisa dimodif"); return end
  Wait(100)                                            -- tombol X dari menu sebelumnya jangan ikut terbaca
  if not ada(v) then return end
  local t = baca(v)
  local awal = {}
  for k, n in pairs(t) do awal[k] = n end
  N.SET_ENTITY_HEADING(v, MODIF.POS.h)
  N.FREEZE_ENTITY_POSITION(v, true)                    -- kendaraan diam selama dimodif
  menu = { v = v, kunci = hash32(N.GET_ENTITY_MODEL(v)) .. "-" .. plat, t = t, awal = awal,
           baris = susunBaris(v, t), sel = 1 }
end

function MODIF.terima(isi)
  local pengemudi, on = isi:match("^ n (%x+) ([01])")
  if pengemudi then
    nosTeman[pengemudi] = on == "1" and GetGameTimer() or nil
    return
  end
  local model, plat, mod = isi:match("^ p (%d+) (%d+) (%S+)")
  if model then
    data[model .. "-" .. plat] = mod ~= "-" and mod or nil
    return
  end
  local id, m2, mod2 = isi:match("^ t (%x+) (%d+) (%S+)")
  if id then sopir[id] = mod2 ~= "-" and { model = tonumber(m2), mod = mod2 } or nil; return end
  local siapa, m3, p3, mod3 = isi:match("^ v (%x+) (%d+) (%d+) (%S+)")   -- pratinjau dari mekanik yang sedang memilih
  if siapa then
    sopir[siapa] = { model = tonumber(m3), mod = mod3 }
    data[m3 .. "-" .. p3] = mod3
    ditanya[siapa] = GetGameTimer()                  -- jangan tanya data tersimpan dulu, supaya pratinjau tidak tertimpa
    return
  end
  if isi == " tolak" then lapor("modifikasi ditolak server\nkamu harus Mechanic dan sedang duty") end
end

local function terapkan(v, kunci, mod)
  local tanda = kunci .. "=" .. mod
  if terpasang[v] ~= tanda then
    pasang(v, urai(mod))
    terpasang[v] = tanda
  end
end

local function periksa(now)
  for _, m in ipairs((DUNIA and DUNIA.semua and DUNIA.semua()) or {}) do
    local v, plat = m[1], m[2]
    if ada(v) and not (menu and menu.v == v) then
      local model = hash32(N.GET_ENTITY_MODEL(v))
      local kunci = model .. "-" .. plat
      if not ditanya[kunci] or now - ditanya[kunci] > 30000 then
        ditanya[kunci] = now
        kirim("g " .. model .. " " .. plat)
      end
      if data[kunci] then terapkan(v, kunci, data[kunci]) end
    end
  end
  -- kendaraan yang sedang disetir pemain lain (tidak punya plat di layarku): ditanyakan lewat ID sopirnya
  for _, m in ipairs((ROLEPLAY.mobilTeman and ROLEPLAY.mobilTeman()) or {}) do
    local id, v = m[1], m[2]
    if ada(v) then
      if not ditanya[id] or now - ditanya[id] > 5000 then ditanya[id] = now; kirim("t " .. id) end
      local s = sopir[id]
      if s and s.model == hash32(N.GET_ENTITY_MODEL(v)) then terapkan(v, id, s.mod) end
    end
  end
  for v in pairs(terpasang) do if not ada(v) then terpasang[v] = nil end end
  for v in pairs(punyaNos) do if not ada(v) then punyaNos[v], tangki[v] = nil, nil end end
end

CreateThread(function()
  local terakhir = 0
  while true do
    if aktif() then
      if menu then
        if not ada(menu.v) or (KEMATIAN and KEMATIAN.sekarat) then tutup(false) else jalankan() end
      end
      local now = GetGameTimer()
      if menu then matikanNos()
      else
        local ok, e = pcall(jalankanNos, now)
        if not ok and type(log) == "function" then pcall(log, "modif: nos: " .. tostring(e)) end
      end
      kabariNos(now)
      local ok2, e2 = pcall(nosPemainLain, now)
      if not ok2 and type(log) == "function" then pcall(log, "modif: nos teman: " .. tostring(e2)) end
      if now - terakhir >= 200 then
        terakhir = now
        local ok, e = pcall(periksa, now)
        if not ok and type(log) == "function" then pcall(log, "modif: error: " .. tostring(e)) end
      end
    else
      lepas(menu)
      matikanNos()
      for id in pairs(apiTeman) do padamTeman(id) end
      punyaNos, tangki, nosTeman, terkirimNos = {}, {}, {}, false
      menu, data, ditanya, sopir, terpasang = nil, {}, {}, {}, {}
    end
    Wait(0)
  end
end)
