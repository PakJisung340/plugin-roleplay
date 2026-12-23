-- bus.lua: job Supir Bus (id 18), port lucky_bis (esx-blarglebus) ke plugin Roleplay.
-- Ambil job di Job Center -> datangi terminal (ikon bus) -> D-pad KANAN mulai rute -> berhenti di tiap halte
-- -> setelah halte terakhir kembali ke terminal untuk bayaran. Batalkan: D-pad KANAN di terminal (bayaran penumpang ditarik).
-- Penumpang NPC hanya terlihat di layar sopir.

local N = Native
local ID_JOB, R_TERMINAL, R_HALTE = 18, 6.0, 8.0
local MODEL_BUS = { "bus", "coach", "airbus" }
local PED = { "a_m_y_business_01", "a_f_y_business_01", "a_m_m_business_01", "a_f_m_downtown_01",
              "a_m_y_hipster_01", "a_f_y_tourist_01", "a_m_m_farmer_01", "a_f_y_hipster_02" }

local RUTE = {
  { nama = "Rute Kantor Gubernur", kapasitas = 1, upah = 15000, perOrang = 1000,
    pintu = { 2, 3 }, awal = { x = -347.08, y = 1156.25, z = 325.54, h = 14.36 }, jalur = {
      { nama = "Rute Kantor Gubernur", warna = 1, halte = {
        { x = -299.15, y = -1514.86, z = 28.57, turun = "none" },
        { x = -1096.13, y = -2018.57, z = 13.21, turun = "none" },
        { x = 928.88, y = -2185.19, z = 30.25, turun = "all" },
        { x = 855.44, y = -1642.8, z = 30.22, turun = "some" },
        { x = 1257.92, y = -1299.34, z = 35.55, turun = "some" },
        { x = 737.14, y = -995.82, z = 27.61, turun = "all" },
        { x = 391.14, y = -1085.46, z = 29.41, turun = "some" },
        { x = 256.73, y = -1121.2, z = 29.37, turun = "some" },
        { x = 275.76, y = -592.99, z = 43.25, turun = "some" },
        { x = 271.72, y = -220.22, z = 53.97, turun = "all" },
      } },
    } },
  { nama = "Rute Danau Buatan", kapasitas = 1, upah = 15000, perOrang = 1000,
    pintu = { 2, 3 }, awal = { x = 1710.76, y = 3771.75, z = 34.41, h = 303.45 }, jalur = {
      { nama = "Rute Danau Buatan", warna = 2, halte = {
        { x = 301.72, y = 2611.77, z = 44.48, turun = "none" },
        { x = 1105.7, y = 2678.06, z = 38.54, turun = "none" },
        { x = 1807.49, y = 3328.98, z = 41.69, turun = "none" },
        { x = 1850.48, y = 3651.9, z = 34.11, turun = "all" },
        { x = 1679.06, y = 4935.43, z = 42.07, turun = "some" },
        { x = 1681.85, y = 4819.56, z = 42.02, turun = "some" },
        { x = -413.75, y = 6053.12, z = 31.58, turun = "all" },
        { x = -229.9, y = 6291.31, z = 31.46, turun = "some" },
        { x = 1772.69, y = 3356.06, z = 40.2, turun = "some" },
        { x = 1224.7, y = 2726.07, z = 38, turun = "some" },
        { x = 320.57, y = 2654.44, z = 44.47, turun = "all" },
        { x = -405.6, y = 1194.94, z = 325.88, turun = "all" },
      } },
    } },
  { nama = "Rute Bandara", kapasitas = 1, upah = 7500, perOrang = 1000,
    pintu = { 2, 3 }, awal = { x = -974.41, y = -2703.57, z = 13.87, h = 60.47 }, jalur = {
      { nama = "Rute Bandara", warna = 1, halte = {
        { x = 167.35, y = -1353.94, z = 29.3, turun = "none" },
        { x = -1042.85, y = -2727.64, z = 20.17, turun = "none" },
        { x = 209.46, y = -1349.54, z = 29.27, turun = "all" },
        { x = -413.82, y = 1171.33, z = 325.83, turun = "none" },
      } },
    } },
  { nama = "Rute Panam", kapasitas = 1, upah = 20000, perOrang = 1000,
    pintu = { 0, 1, 2, 3 }, awal = { x = 653.93, y = 676.51, z = 128.91, h = 160.73 }, jalur = {
      { nama = "Rute Panam", warna = 82, halte = {
        { x = 1184.98, y = -722.35, z = 59.26, turun = "all" },
        { x = -1010.64, y = -2745.42, z = 20.17, turun = "some" },
        { x = -412.68, y = 1171.16, z = 325.83, turun = "none" },
        { x = -120.67, y = 1866.65, z = 198.35, turun = "none" },
        { x = -2522.58, y = 2341.1, z = 33.06, turun = "some" },
        { x = -2206.47, y = 4292.54, z = 48.27, turun = "some" },
        { x = -418.31, y = 6056.69, z = 31.51, turun = "some" },
        { x = -230.16, y = 6292.21, z = 31.45, turun = "some" },
        { x = 181.23, y = 6567.1, z = 32.1, turun = "some" },
        { x = 2000.8, y = 5169.03, z = 46.88, turun = "some" },
        { x = 1906.42, y = 3701.71, z = 32.81, turun = "some" },
        { x = 1811.56, y = 3292.92, z = 42.88, turun = "some" },
        { x = 706.31, y = 643.53, z = 129.11, turun = "all" },
      } },
    } },
  { nama = "Rute Kota", kapasitas = 1, upah = 5000, perOrang = 100,
    pintu = { 0, 1, 2, 3 }, awal = { x = 297.47, y = -1204.28, z = 29.2, h = 0.16 }, jalur = {
      { nama = "Metro Yellow Line", warna = 42, halte = {
        { x = 263.72, y = -1194.29, z = 29.36, turun = "all" },
        { x = -267.23, y = -824.22, z = 32.29, turun = "some", nama = "Peaceful St / Vespucci Blvd" },
        { x = -216.59, y = -600.56, z = 34.26, turun = "some", nama = "Arcadius Business Center" },
        { x = -249.45, y = -337.03, z = 29.97, turun = "some", nama = "Rockford Plaza" },
        { x = -526.28, y = -263.56, z = 35.45, turun = "some", nama = "Carcer Way" },
        { x = -642.27, y = -135.75, z = 37.83, turun = "some", nama = "Rockford Dr / Eastbourne Way" },
        { x = -932.5, y = -120.26, z = 37.78, turun = "some", nama = "Del Perro Blvd / Mad Wayne Thunder Dr" },
        { x = -681.75, y = -381.34, z = 34.23, turun = "some", nama = "Dorset Dr / Palomino Ave" },
        { x = -504.84, y = -671.51, z = 33.49, turun = "some", nama = "San Andreas Ave / Calais Ave" },
        { x = -248.19, y = -712.17, z = 33.96, turun = "some", nama = "Peaceful St / San Andreas Blvd" },
        { x = -250.18, y = -887.75, z = 31.07, turun = "some", nama = "Vespucci Blvd / Alta St" },
        { x = 263.55, y = -1210.43, z = 29.34, turun = "all" },
      } },
      { nama = "Bus Kota", warna = 83, halte = {
        { x = 263.72, y = -1194.29, z = 29.36, turun = "all" },
        { x = 321.73, y = -241.98, z = 53.96, turun = "some", nama = "Hawick Ave / Meteor St" },
        { x = -698.02, y = -0.5, z = 38.24, turun = "some", nama = "Del Perro Blvd / Rockford Dr" },
        { x = -932.5, y = -120.26, z = 37.78, turun = "some", nama = "Del Perro Blvd / Mad Wayne Thunder Dr" },
        { x = -1281.36, y = -317.15, z = 36.78, turun = "some", nama = "Del Perro Blvd / Morningwood Blvd" },
        { x = -1528.36, y = -463.6, z = 35.85, turun = "some", nama = "Del Perro Plaza" },
        { x = -1475.44, y = -635.47, z = 31.05, turun = "some", nama = "Marathon Ave / Bay City Ave" },
        { x = -692.29, y = -671.16, z = 31.29, turun = "some", nama = "San Andreas Ave / Ginger St" },
        { x = -504.84, y = -671.51, z = 33.49, turun = "some", nama = "San Andreas Ave / Calais Ave" },
        { x = -179.1, y = -818.28, z = 31.06, turun = "some", nama = "Alta St at Gruppe Sechs" },
        { x = 263.55, y = -1210.43, z = 29.34, turun = "all" },
      } },
      { nama = "Metro Red Line", warna = 39, halte = {
        { x = 263.72, y = -1194.29, z = 29.36, turun = "all" },
        { x = 355.22, y = -1067.85, z = 29.98, turun = "some", nama = "Vespucci Blvd / Sinner St" },
        { x = 788.66, y = -775.82, z = 26.77, turun = "some", nama = "Popular St" },
        { x = 321.73, y = -241.98, z = 53.96, turun = "some", nama = "Hawick Ave / Meteor St" },
        { x = 187.66, y = -187.29, z = 54.09, turun = "some", nama = "Hawick Ave / Alta Pl" },
        { x = 303.45, y = -765.8, z = 29.31, turun = "some", nama = "Strawberry Ave" },
        { x = -248.19, y = -712.17, z = 33.96, turun = "some", nama = "Peaceful St / San Andreas Blvd" },
        { x = -250.18, y = -887.75, z = 31.07, turun = "some", nama = "Vespucci Blvd / Alta St" },
        { x = 263.55, y = -1210.43, z = 29.34, turun = "all" },
      } },
      { nama = "Metro Purple Line", warna = 148, halte = {
        { x = 263.72, y = -1194.29, z = 29.36, turun = "all" },
        { x = 66.21, y = -966.08, z = 29.36, turun = "some", nama = "Vespucci Blvd / Elgin Ave" },
        { x = -713.26, y = -823.87, z = 23.55, turun = "some", nama = "Vespucci Blvd / Ginger St" },
        { x = -735.37, y = -750.29, z = 26.87, turun = "some", nama = "Ginger St" },
        { x = -1169.33, y = -396.87, z = 35.54, turun = "some", nama = "Marathon Ave" },
        { x = -1413.72, y = -566.55, z = 30.83, turun = "some", nama = "Marathon Ave / Properity St" },
        { x = -1418.33, y = -91.11, z = 52.45, turun = "some", nama = "W Eclipse Blvd / Cougar Ave" },
        { x = -681.75, y = -381.34, z = 34.23, turun = "some", nama = "Dorset Dr / Palomino Ave" },
        { x = -504.84, y = -671.51, z = 33.49, turun = "some", nama = "San Andreas Ave / Calais Ave" },
        { x = -179.1, y = -818.28, z = 31.06, turun = "some", nama = "Alta St at Gruppe Sechs" },
        { x = 263.55, y = -1210.43, z = 29.34, turun = "all" },
      } },
      { nama = "Metro Downtown East", warna = 41, halte = {
        { x = 263.72, y = -1194.29, z = 29.36, turun = "all" },
        { x = 355.22, y = -1067.85, z = 29.98, turun = "some", nama = "Vespucci Blvd / Sinner St" },
        { x = 115.34, y = -780.97, z = 31.82, turun = "some", nama = "San Andreas Ave at FIB" },
        { x = -179.1, y = -818.28, z = 31.06, turun = "some", nama = "Alta St at Gruppe Sechs" },
        { x = 355.22, y = -1067.85, z = 29.98, turun = "some", nama = "Vespucci Blvd / Sinner St" },
        { x = 115.34, y = -780.97, z = 31.82, turun = "some", nama = "San Andreas Ave at FIB" },
        { x = -179.1, y = -818.28, z = 31.06, turun = "some", nama = "Alta St at Gruppe Sechs" },
        { x = 355.22, y = -1067.85, z = 29.98, turun = "some", nama = "Vespucci Blvd / Sinner St" },
        { x = 115.34, y = -780.97, z = 31.82, turun = "some", nama = "San Andreas Ave at FIB" },
        { x = -179.1, y = -818.28, z = 31.06, turun = "some", nama = "Alta St at Gruppe Sechs" },
        { x = 263.55, y = -1210.43, z = 29.34, turun = "all" },
      } },
      { nama = "Metro Downtown West", warna = 12, halte = {
        { x = 263.72, y = -1194.29, z = 29.36, turun = "all" },
        { x = -713.26, y = -823.87, z = 23.55, turun = "some", nama = "Vespucci Blvd / Ginger St" },
        { x = -735.37, y = -750.29, z = 26.87, turun = "some", nama = "Ginger St" },
        { x = -692.29, y = -671.16, z = 31.29, turun = "some", nama = "San Andreas Ave / Ginger St" },
        { x = -504.84, y = -671.51, z = 33.49, turun = "some", nama = "San Andreas Ave / Calais Ave" },
        { x = -248.19, y = -712.17, z = 33.96, turun = "some", nama = "Peaceful St / San Andreas Blvd" },
        { x = -713.26, y = -823.87, z = 23.55, turun = "some", nama = "Vespucci Blvd / Ginger St" },
        { x = -735.37, y = -750.29, z = 26.87, turun = "some", nama = "Ginger St" },
        { x = -692.29, y = -671.16, z = 31.29, turun = "some", nama = "San Andreas Ave / Ginger St" },
        { x = -504.84, y = -671.51, z = 33.49, turun = "some", nama = "San Andreas Ave / Calais Ave" },
        { x = -248.19, y = -712.17, z = 33.96, turun = "some", nama = "Peaceful St / San Andreas Blvd" },
        { x = 263.55, y = -1210.43, z = 29.34, turun = "all" },
      } },
    } },
}

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function me() return N.PLAYER_PED_ID() end
local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end
local function supir() return ROLEPLAY and ROLEPLAY.aktif() and JOB and JOB.job() == ID_JOB end
local function lapor(s) native.notify(s) end

local tugas                     -- rute yang sedang jalan
local blips, blipTujuan = {}, nil
local buf = native.alloc(4)

local function hapus(e, fn)
  if not ada(e) then return end
  if fn == "DELETE_VEHICLE" and DUNIA and DUNIA.lepasEntitas then DUNIA.lepasEntitas(e) end
  N.SET_ENTITY_AS_MISSION_ENTITY(e, true, true)
  native.poke(buf, "i32", e)
  N[fn](buf)
end

local function buatBlip(p, sprite, warna, nama)
  local b = N.ADD_BLIP_FOR_COORD(p.x, p.y, p.z)
  N.SET_BLIP_SPRITE(b, sprite)
  N.SET_BLIP_COLOUR(b, warna)
  N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(nama)
  N.END_TEXT_COMMAND_SET_BLIP_NAME(b)
  BLIP_AMAN[b] = true
  return b
end

local function hapusBlip(b)
  if not b then return end
  BLIP_AMAN[b] = nil
  if ya(N.DOES_BLIP_EXIST(b)) then native.poke(buf, "i32", b); N.REMOVE_BLIP(buf) end
end

local function tujuan(p, nama)
  hapusBlip(blipTujuan)
  blipTujuan = buatBlip(p, 1, 5, nama)
  N.SET_BLIP_ROUTE(blipTujuan, true)
end

local function teks(s, y, skala)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(255, 255, 255, 255)
  N.SET_TEXT_CENTRE(true)
  N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(s)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(0.5, y)
end

local function jarakKe(p)
  local x, y, z = N.GET_ENTITY_COORDS(me(), true)
  return math.sqrt((x - p.x) ^ 2 + (y - p.y) ^ 2), math.abs(z - p.z)
end

local function lingkaran(p, r)
  local d, dz = jarakKe(p)
  if d < 80.0 then
    N.DRAW_MARKER(1, p.x, p.y, p.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, r, r, 1.0, 20, 200, 20, 110,
      false, false, 2, false, nil, nil, false)
  end
  return d < r and dz < 5.0
end

local function muat(nama)
  local m = native.joaat(nama)
  if not ya(N.IS_MODEL_IN_CDIMAGE(m)) then return nil end
  N.REQUEST_MODEL(m)
  local t = GetGameTimer()
  while not ya(N.HAS_MODEL_LOADED(m)) and GetGameTimer() - t < 5000 do Wait(0) end
  return ya(N.HAS_MODEL_LOADED(m)) and m or nil
end

local function selesaiRute()
  local t = tugas
  if not t then return end
  tugas = nil
  for _, p in ipairs(t.penumpang) do hapus(p, "DELETE_PED") end
  for _, p in ipairs(t.menunggu) do hapus(p, "DELETE_PED") end
  for _, p in ipairs(t.turun) do hapus(p, "DELETE_PED") end
  hapus(t.bus, "DELETE_VEHICLE")
  hapusBlip(blipTujuan); blipTujuan = nil
end

-- tunggu sambil tetap bisa dibatalkan (ganti job / keluar roleplay / bus hilang)
local function tunggu(t, ms, sampai)
  local t0 = GetGameTimer()
  while GetGameTimer() - t0 < ms do
    if tugas ~= t or not supir() or not ada(t.bus) then return false end
    if sampai and sampai() then return true end
    Wait(0)
  end
  return tugas == t
end

local function siapkanPenumpang(t, h)
  local kosong = t.rute.kapasitas - (h.turun == "none" and #t.penumpang or 0)
  if t.nomor == #t.jalur.halte or kosong <= 0 then return end
  for _ = 1, math.random(1, kosong) do
    local m = muat(PED[math.random(#PED)])
    if m then
      local p = N.CREATE_PED(4, m, h.x + math.random() * 3 - 1.5, h.y + math.random() * 3 - 1.5, h.z - 0.5,
        math.random(0, 359) + 0.0, false, false)
      N.SET_MODEL_AS_NO_LONGER_NEEDED(m)
      if ada(p) then
        N.SET_ENTITY_AS_MISSION_ENTITY(p, true, true)        -- supaya tidak ikut disapu roleplay.lua
        N.SET_BLOCKING_OF_NON_TEMPORARY_EVENTS(p, true)
        t.menunggu[#t.menunggu + 1] = p
      end
    end
  end
end

local function keHalte(t, n)
  t.nomor = n
  local h = t.jalur.halte[n]
  t.siap = false
  tujuan(h, h.nama or ("Halte " .. n))
end

local function layaniHalte(t)
  local h = t.jalur.halte[t.nomor]
  local terakhir = t.nomor == #t.jalur.halte
  if not tunggu(t, 60000, function() return N.GET_ENTITY_SPEED(t.bus) < 0.5 end) then return end
  for _, d in ipairs(t.rute.pintu) do N.SET_VEHICLE_DOOR_OPEN(t.bus, d, false, false) end
  -- turun
  local jumlah = 0
  if terakhir or h.turun == "all" then jumlah = #t.penumpang
  elseif h.turun == "some" and #t.penumpang > 0 then local perlu = #t.menunggu - (t.rute.kapasitas - #t.penumpang)     -- beri tempat untuk yang menunggu
    jumlah = math.random(math.min(math.max(1, perlu), #t.penumpang), #t.penumpang) end
  for _ = 1, jumlah do
    local p = table.remove(t.penumpang)
    if ada(p) then N.TASK_LEAVE_VEHICLE(p, t.bus, 0); t.turun[#t.turun + 1] = p end
  end
  if jumlah > 0 and not tunggu(t, 5000) then return end
  for _, p in ipairs(t.turun) do
    if ada(p) then N.TASK_GO_STRAIGHT_TO_COORD(p, h.x + 8.0, h.y + 8.0, h.z, 1.0, 8000, 0.0, 0.5) end
  end
  -- naik
  local naik = 0
  local maks = N.GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS(t.bus) or 0
  for _, p in ipairs(t.menunggu) do
    local kursi
    for k = 0, maks - 1 do
      if ya(N.IS_VEHICLE_SEAT_FREE(t.bus, k)) then kursi = k; if k >= 1 then break end end
    end
    if kursi and ada(p) then
      N.TASK_ENTER_VEHICLE(p, t.bus, 10000, kursi, 1.0, 1, 0)
      if not tunggu(t, 10000, function() return ya(N.IS_PED_IN_VEHICLE(p, t.bus, false)) end) then return end
      if not ya(N.IS_PED_IN_VEHICLE(p, t.bus, false)) then N.SET_PED_INTO_VEHICLE(p, t.bus, kursi) end
      t.penumpang[#t.penumpang + 1] = p
      naik = naik + 1
    else
      hapus(p, "DELETE_PED")
    end
  end
  t.menunggu = {}
  N.SET_VEHICLE_DOORS_SHUT(t.bus, false)
  if naik > 0 then
    local uang = naik * t.rute.perOrang
    JOB.tambahUang(uang); t.dibayar = t.dibayar + uang
    lapor(naik .. " penumpang naik\n+$" .. uang)
  end
  if terakhir then
    t.pulang = true
    tujuan(t.rute.awal, "Terminal")
    lapor("rute selesai\nkembali ke terminal")
  else
    keHalte(t, t.nomor + 1)
  end
end

local function mulaiRute(r)
  local model = muat(MODEL_BUS[math.random(#MODEL_BUS)]) or muat("bus")   -- acak tiap mulai rute
  if not model then lapor("bus gagal dimuat"); return end
  local a = r.awal
  local v = N.CREATE_VEHICLE(model, a.x, a.y, a.z, a.h + 0.0, false, false, false)
  N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
  if not ada(v) then lapor("bus gagal dibuat"); return end
  local jalur = r.jalur[math.random(#r.jalur)]
  N.SET_ENTITY_AS_MISSION_ENTITY(v, true, true)
  N.SET_VEHICLE_ON_GROUND_PROPERLY(v, 5.0)
  N.SET_VEHICLE_COLOURS(v, jalur.warna, jalur.warna)
  N.SET_PED_INTO_VEHICLE(me(), v, -1)
  local t = { rute = r, jalur = jalur, bus = v, penumpang = {}, menunggu = {}, turun = {}, dibayar = 0, mulai = GetGameTimer() }
  tugas = t
  if DUNIA and DUNIA.daftarDinas then pcall(DUNIA.daftarDinas, v, { ganti = function(baru) t.bus = baru end }) end
  keHalte(t, 1)
  lapor(jalur.nama .. "\njalan ke halte pertama")
end

-- bus dinas dilindungi dari sapuan mobil kosong di roleplay.lua
do
  local lama = JOB.kendaraanDinas
  function JOB.kendaraanDinas()
    local d = lama and lama() or {}
    if tugas and ada(tugas.bus) then d[#d + 1] = tugas.bus end
    return d
  end
end

local function langkah()
  local t = tugas
  if not t then
    for _, r in ipairs(RUTE) do
      if lingkaran(r.awal, R_TERMINAL) then
        teks("[D-pad Kanan] Mulai " .. r.nama, 0.88, 0.45)
        if AKSI.tekan() then mulaiRute(r) end
      end
    end
    return
  end
  if not ada(t.bus) then selesaiRute(); lapor("bus hilang, rute dibatalkan"); return end
  local diBus = N.GET_VEHICLE_PED_IS_IN(me(), false) == t.bus
  local sisa = t.pulang and "kembali ke terminal" or ("halte " .. t.nomor .. "/" .. #t.jalur.halte)
  teks(t.jalur.nama .. " | " .. sisa .. " | $" .. t.dibayar, 0.03, 0.4)
  if not diBus then teks("Naik ke bus untuk melanjutkan", 0.84, 0.45) end

  -- batalkan di terminal (10 detik pertama dikunci supaya tidak langsung batal)
  if not t.pulang and GetGameTimer() - t.mulai > 10000 and lingkaran(t.rute.awal, R_TERMINAL) then
    teks("[D-pad Kanan] Batalkan rute (-$" .. t.dibayar .. ")", 0.88, 0.45)
    if AKSI.tekan() then JOB.kurangUang(t.dibayar); selesaiRute(); lapor("rute dibatalkan"); return end
  end

  if t.pulang then
    if lingkaran(t.rute.awal, R_TERMINAL) and diBus and N.GET_ENTITY_SPEED(t.bus) < 0.5 then
      local upah = t.rute.upah
      selesaiRute()
      JOB.tambahUang(upah)
      lapor("rute tuntas\nbonus +$" .. upah)
    end
    return
  end

  local h = t.jalur.halte[t.nomor]
  if not t.siap and jarakKe(h) < 100.0 then
    t.siap = true
    for _, p in ipairs(t.turun) do hapus(p, "DELETE_PED") end
    t.turun = {}
    siapkanPenumpang(t, h)
  end
  if lingkaran(h, R_HALTE) and diBus then layaniHalte(t) end
end

CreateThread(function()
  local terpasang = false
  while true do
    if supir() then
      if not terpasang or not ya(N.DOES_BLIP_EXIST(blips[1] or 0)) then
        for _, b in ipairs(blips) do hapusBlip(b) end
        blips = {}
        for _, r in ipairs(RUTE) do blips[#blips + 1] = buatBlip(r.awal, 513, 2, "Terminal Bus: " .. r.nama) end
        terpasang = true
      end
      local ok, e = pcall(langkah)
      if not ok then
        if type(log) == "function" then log("roleplay: bus: " .. tostring(e)) end
        selesaiRute()
        Wait(1000)
      end
      Wait(0)
    else
      selesaiRute()
      for _, b in ipairs(blips) do hapusBlip(b) end
      blips, terpasang = {}, false
      Wait(1000)
    end
  end
end)
