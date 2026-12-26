-- penjara.lua: port esx_qalle-jail ke mode Roleplay. Polisi memenjarakan / membebaskan lewat menu POLISI (job.lua).
-- Sisa hukuman ikut tersimpan di data karakter (baris "penjara=<menit>"), dihitung hanya selama pemain online.
local N = Native

PENJARA = { napi = {} }        -- napi[id] = { menit, nama, at }: daftar tahanan yang sedang online (dipakai menu polisi)

local SEL   = { x = 1722.99255, y = 2540.17529, z = 45.00713, h = 179.8 }
local KELUAR = { x = 1847.707, y = 2586.0083, z = 45.00718 }
local BATAS = 60.0             -- menjauh lebih dari ini dari sel = dikembalikan
local KERJA = { { x = 1729.0, y = 2540.2 }, { x = 1717.0, y = 2540.2 }, { x = 1723.0, y = 2534.2 } }
local KERJA_MS, JEDA_MS = 15000, 60000
local BAJU  = { m = { tshirt_1 = 14, tshirt_2 = 0, torso_1 = 64, torso_2 = 0, arms = 9, pants_1 = 40, pants_2 = 0, shoes_1 = 72, shoes_2 = 0 },
                f = { tshirt_1 = 15, tshirt_2 = 0, torso_1 = 2, torso_2 = 6, arms = 2, pants_1 = 2, pants_2 = 0, shoes_1 = 35, shoes_2 = 0 } }

local sisa = 0                 -- milidetik
local dimuat = false
local tAktif, tLalu, tKabar, tBaju = nil, nil, 0, 0
local kerja, siapKerja = nil, { 0, 0, 0 }
local blip = nil

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function lapor(s) native.notify(s) end
local function menit() return math.ceil(sisa / 60000) end
local function simpan() ROLEPLAY.simpanPenjara(menit()) end

local function teks(str, x, y, skala)
  N.SET_TEXT_FONT(4); N.SET_TEXT_SCALE(skala, skala); N.SET_TEXT_COLOUR(255, 255, 255, 230)
  N.SET_TEXT_CENTRE(true); N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

local function keSel()
  local ped = N.PLAYER_PED_ID()
  N.REQUEST_COLLISION_AT_COORD(SEL.x, SEL.y, SEL.z)
  N.SET_ENTITY_COORDS_NO_OFFSET(ped, SEL.x, SEL.y, SEL.z, false, false, false)
  N.SET_ENTITY_HEADING(ped, SEL.h)
  N.FREEZE_ENTITY_POSITION(ped, true)
  local t = GetGameTimer()
  while not ya(N.HAS_COLLISION_LOADED_AROUND_ENTITY(ped)) and GetGameTimer() - t < 4000 do Wait(0) end
  N.FREEZE_ENTITY_POSITION(ped, false)
end

function PENJARA.ditahan() return sisa > 0 end

function PENJARA.masuk(mnt, alasan)
  mnt = math.max(1, math.min(120, math.floor(tonumber(mnt) or 0)))
  sisa = mnt * 60000
  simpan()
  tBaju, tKabar = 0, 0
  lapor("kamu dipenjara " .. mnt .. " menit\n" .. (alasan or ""))
  local nama = (ROLEPLAY.nama() or "Warga"):gsub("[^%w _.,%-]", "")
  ROLEPLAY.kirimJob(("penjara_umum " .. mnt .. " " .. nama .. " - " .. (alasan or "")):sub(1, 80), "*")
  CreateThread(keSel)
end

function PENJARA.bebas()
  if sisa <= 0 then return end
  sisa, kerja = 0, nil
  simpan()
  ROLEPLAY.lepasSeragam()
  ROLEPLAY.kirimJob("napi_bebas", "*")
  local ped = N.PLAYER_PED_ID()
  N.SET_ENTITY_COORDS_NO_OFFSET(ped, KELUAR.x, KELUAR.y, KELUAR.z, false, false, false)   -- titik bebas
  lapor("kamu dibebaskan, jaga sikap di luar")
end

local function tiapFrame()
  local now = GetGameTimer()
  if not blip then
    blip = N.ADD_BLIP_FOR_COORD(KELUAR.x, KELUAR.y, KELUAR.z)
    N.SET_BLIP_SPRITE(blip, 188); N.SET_BLIP_COLOUR(blip, 49); N.SET_BLIP_SCALE(blip, 0.8)
    N.SET_BLIP_AS_SHORT_RANGE(blip, true)
    if BLIP_AMAN then BLIP_AMAN[blip] = true end
  end
  if not dimuat then
    tAktif = tAktif or now
    if now - tAktif < 10000 then return end              -- tunggu spawn selesai
    dimuat, tLalu = true, now
    sisa = (ROLEPLAY.penjaraNow or 0) * 60000
    if sisa > 0 then lapor("masa hukumanmu belum selesai: " .. menit() .. " menit") end
  end
  local lewat = now - (tLalu or now); tLalu = now
  if sisa <= 0 then return end

  local lama = menit()
  sisa = sisa - lewat
  if sisa <= 0 then sisa = 1; PENJARA.bebas(); return end
  if menit() ~= lama then simpan() end
  if now - tKabar > 20000 then
    tKabar = now
    local nama = (ROLEPLAY.nama() or "Warga"):gsub("[^%w _.,%-]", "")
    ROLEPLAY.kirimJob(("napi " .. menit() .. " " .. nama):sub(1, 80), "*")
  end
  if KEMATIAN and KEMATIAN.sekarat then return end        -- biarkan alur medis; setelah pulih ditarik ke sel lagi

  local ped = N.PLAYER_PED_ID()
  if now - tBaju > 30000 then tBaju = now; ROLEPLAY.pasangSeragam(BAJU) end
  N.SET_CURRENT_PED_WEAPON(ped, native.joaat("weapon_unarmed"), true)
  for _, c in ipairs({ 24, 25, 37, 140, 141, 142, 257 }) do N.DISABLE_CONTROL_ACTION(0, c, true) end
  local x, y, z = N.GET_ENTITY_COORDS(ped, true)
  if (x - SEL.x) ^ 2 + (y - SEL.y) ^ 2 > BATAS ^ 2 or math.abs(z - SEL.z) > 25.0 then keSel(); return end

  teks("PENJARA: " .. menit() .. " menit lagi", 0.5, 0.03, 0.5)
  if kerja then
    local k = KERJA[kerja.i]
    if (x - k.x) ^ 2 + (y - k.y) ^ 2 > 4.0 then kerja = nil; lapor("kerja dibatalkan"); return end
    teks("bekerja... " .. math.floor((now - kerja.t) / KERJA_MS * 100) .. "%", 0.5, 0.88, 0.45)
    if now - kerja.t >= KERJA_MS then
      siapKerja[kerja.i], kerja = now + JEDA_MS, nil
      local upah = math.random(13, 21)
      if JOB then JOB.tambahUang(upah) end
      lapor("upah kerja penjara $" .. upah)
    end
    return
  end
  for i, k in ipairs(KERJA) do
    if now >= siapKerja[i] then
      N.DRAW_MARKER(1, k.x, k.y, SEL.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 0.4, 255, 190, 0, 150, false, false, 2, false, 0, 0, false)
      if (x - k.x) ^ 2 + (y - k.y) ^ 2 < 1.5 then
        teks("[D-pad Kanan] Kerja", 0.5, 0.88, 0.45)
        if ya(N.IS_CONTROL_JUST_PRESSED(0, 175)) then kerja = { i = i, t = now } end
      end
    end
  end
end

---------------------------------------------------------------- penjaga bawaan GTA di Bolingbroke
-- Berlaku untuk SEMUA pemain di area penjara (napi, polisi, pengunjung), supaya tidak ada NPC yang menembak.
local AREA   = { x = 1700.0, y = 2550.0, r = 400.0 }
local GRUP_NPC = { "PRISONER", "PRIVATE_SECURITY", "SECURITY_GUARD", "ARMY", "COP" }
local MAKS_PED = 64
local bufDaftar, bufHapus = nil, nil
local tDamai, tSapu = -100000, -100000
local kebal = false            -- true selama pedku kubuat kebal peluru karena berada di area penjara

-- Penembak yang tidak terlihat (jauh / bukan ped) tidak bisa disapu, jadi pedku dibuat kebal peluru di area ini.
-- Damage antar pemain tetap jalan: pvp.lua mengurangi darah korban langsung, bukan lewat peluru lokal.
-- urutan: peluru, api, ledakan, tabrakan, pukulan, uap, p7, tenggelam
local blokir = nil             -- area tanpa skenario NPC (penjaga menara / patroli tidak dimunculkan game)
local function aturKebal(mau)
  if not (mau or kebal) then return end
  if mau ~= kebal then
    N.SET_EVERYONE_IGNORE_PLAYER(N.PLAYER_ID(), mau)          -- NPC tidak membidik / bereaksi padaku
    if mau then
      blokir = N.ADD_SCENARIO_BLOCKING_AREA(AREA.x - AREA.r, AREA.y - AREA.r, 0.0, AREA.x + AREA.r, AREA.y + AREA.r, 200.0,
        false, true, true, true)
    elseif blokir then
      N.REMOVE_SCENARIO_BLOCKING_AREA(blokir, false); blokir = nil
    end
  end
  kebal = mau
  N.SET_ENTITY_PROOFS(N.PLAYER_PED_ID(), mau, false, false, false, false, false, false, false)
end

-- hapus NPC bersenjata di sekitarku. Pemain lain (ped tiruan) tidak disentuh.
local function sapuPenjaga()
  bufDaftar = bufDaftar or native.alloc((MAKS_PED * 2 + 2) * 4)
  bufHapus = bufHapus or native.alloc(4)
  local me = N.PLAYER_PED_ID()
  local tiruan = {}
  for _, P in pairs(ROLEPLAY.semua()) do if P.ped then tiruan[P.ped] = true end end
  for i = 0, MAKS_PED * 2 + 1 do native.poke(bufDaftar, "i32", 0, i * 4) end
  native.poke(bufDaftar, "i32", MAKS_PED)
  local n = math.min(math.tointeger(N.GET_PED_NEARBY_PEDS(me, bufDaftar, -1)) or 0, MAKS_PED)
  local daftar = {}
  for i = 1, n do daftar[#daftar + 1] = native.peek(bufDaftar, "i32", i * 8) end
  for _, p in ipairs(daftar) do
    if p ~= 0 and p ~= me and not tiruan[p] and ya(N.DOES_ENTITY_EXIST(p))
       and not ya(N.IS_PED_A_PLAYER(p)) and ya(N.IS_PED_ARMED(p, 7)) then
      N.SET_ENTITY_AS_MISSION_ENTITY(p, true, true)
      native.poke(bufHapus, "i32", p)
      N.DELETE_PED(bufHapus)
    end
  end
end

local function amankanPenjara(now)
  local x, y = N.GET_ENTITY_COORDS(N.PLAYER_PED_ID(), true)
  if (x - AREA.x) ^ 2 + (y - AREA.y) ^ 2 > AREA.r ^ 2 then aturKebal(false); return end
  aturKebal(true)                                            -- tiap frame: ped bisa berganti (ganti model / respawn)
  if now - tDamai >= 1000 then
    tDamai = now
    N.TERMINATE_ALL_SCRIPTS_WITH_THIS_NAME("restrictedareas")   -- skrip area terlarang: penjaga + alarm
    N.TERMINATE_ALL_SCRIPTS_WITH_THIS_NAME("re_prison")
    N.STOP_ALARM("PRISON_ALARMS", true)
    local pemain = native.joaat("PLAYER")
    for _, g in ipairs(GRUP_NPC) do
      local h = native.joaat(g)
      N.SET_RELATIONSHIP_BETWEEN_GROUPS(1, h, pemain)           -- 1 = hormat: tidak menyerang pemain
      N.SET_RELATIONSHIP_BETWEEN_GROUPS(1, pemain, h)
    end
  end
  if now - tSapu >= 250 then
    tSapu = now
    -- seluruh area, bukan cuma ped terdekat (penjaga menara jauh). Ped pemain lain = mission entity, tidak ikut terhapus.
    N.CLEAR_AREA_OF_PEDS(AREA.x, AREA.y, 45.0, AREA.r, 1)
    N.CLEAR_AREA_OF_COPS(AREA.x, AREA.y, 45.0, AREA.r, 0)
    sapuPenjaga()
  end
end

CreateThread(function()
  local lapsErr, lapsErr2 = false, false
  while true do
    if aktif() then
      local okA, eA = pcall(amankanPenjara, GetGameTimer())
      if not okA and not lapsErr2 then lapsErr2 = true; log("roleplay penjara (penjaga): " .. tostring(eA)) end
      local ok, e = pcall(tiapFrame)
      if not ok and not lapsErr then lapsErr = true; log("roleplay penjara: " .. tostring(e)) end
    else
      pcall(aturKebal, false)
      dimuat, tAktif, sisa, kerja = false, nil, 0, nil
    end
    Wait(0)
  end
end)
