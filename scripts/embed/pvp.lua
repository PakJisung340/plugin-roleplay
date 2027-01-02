-- pvp.lua: pemain bisa melukai / membunuh pemain lain, dan mobil bisa rusak / berasap karena tembakan atau tabrakan antar pemain.
--
-- Cara kerja (tiap pemain di layar pemain lain hanyalah ped / mobil tiruan lokal):
--   * PED: ped tiruan diberi darah sangat besar (PROXY_HP) dan tidak kebal. Tiap frame, darah yang berkurang = damage
--     yang KUBERIKAN (tembakan, pukulan, tabrakan mobilku). Setelah itu darahnya diisi penuh lagi. Damage dikirim ke
--     relay -> korban, yang mengurangi darahnya sendiri. Kalau darah korban habis, sistem sekarat -> koma
--     (kematian.lua) yang sudah ada langsung berjalan. Tembakan ke kepala dikali KEPALA_X.
--   * MOBIL: mobil tiruan kebal terhadap tabrakan dan api (kerusakan itu dihitung di layar pemiliknya sendiri), tapi
--     tidak kebal terhadap peluru / ledakan / pukulan. Kerusakan mesin, bodi, dan tangki yang kuberikan dikirim ke
--     pemilik mobil, yang menerapkannya ke mobil aslinya.
--   * TABRAKAN: kalau mobilku menabrak mobil pemain lain cukup keras, mobil mereka ikut rusak sesuai kecepatan
--     (di layar mereka mobil mereka juga rusak secara fisika; angka di bawah bisa disetel).
--   * KONDISI: pengemudi mengirim kondisi mobilnya (mesin, bodi, tangki) tiap 0,5 detik, supaya pemain lain melihat
--     mobil itu berasap / rusak di layar mereka. Mobil rusak mulai berasap di bawah ~400 mesin.
--   * relay.py memeriksa jarak, keterlihatan, dan batas jumlah damage. server.cfg "pvp 0" mematikan semuanya
--     di sisi server; PVP_AKTIF = false di bawah mematikannya di sisi pemain.

local N = Native

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end
local function catat(s) if type(log) == "function" then pcall(log, s) end end

---------------------------------------------------------------- pengaturan (silakan setel)
local PVP_AKTIF      = true
local PROXY_HP       = 2000     -- darah ped tiruan (cukup besar supaya ledakan satu frame pun tidak membunuhnya)
local BONE_KEPALA    = 31086    -- SKEL_Head
local KEPALA_X       = 3.0      -- pengali damage tembakan ke kepala
local DMG_MIN_PED    = 1        -- damage ped di bawah ini diabaikan
local DMG_MIN_MOBIL  = 4        -- kerusakan mobil (skala 0..1000) di bawah ini diabaikan
local FLUSH_MS       = 50      -- damage dikumpulkan dulu, dikirim paling sering segini (pukulan terasa langsung di lawan)
local KONDISI_MS     = 500      -- kondisi mobilku dikirim paling sering segini (kalau berubah)
local KONDISI_HB_MS  = 3000     -- ...dan paling jarang segini (walau tidak berubah)
local TABRAK_MIN     = 6.0      -- m/s: kecepatan tabrak minimal supaya mobil lawan rusak (~22 km/jam)
local TABRAK_NOL     = 5.0      -- m/s: kerusakan dihitung dari kecepatan di atas ini
local TABRAK_BODI    = 30.0     -- kerusakan bodi per (m/s di atas TABRAK_NOL)
local TABRAK_MAKS    = 700.0    -- kerusakan bodi maksimal sekali tabrak
local TABRAK_TURUN   = 4.0      -- m/s: lajuku harus turun sebanyak ini dalam 0,3 detik supaya dihitung benturan
local TABRAK_JARAK   = 5.5      -- meter: mobilku dianggap menabrak mobil pemain lain kalau sedekat ini saat benturan
local TABRAK_JEDA_MS = 1000     -- satu pemain tidak bisa kena "tabrakan" lagi dalam waktu ini
local LINDUNG_AWAL   = 10000    -- ms setelah masuk Roleplay: belum bisa dilukai pemain lain
local MAKS_DMG_PED   = 300
local PUKUL_DMG      = 8        -- damage sekali pukul tangan kosong (darah 100 poin = sekitar 13 pukulan)
local PUKUL_DMG_JEDA = 400      -- ms: satu ayunan hanya dihitung sekali
local TANGAN_KOSONG  = 0xA2719263
local TAJAM_DMG      = 20       -- damage sekali sabet / pukul dengan senjata jarak dekat (tidak langsung mati)

-- pengali damage per senjata yang KUPAKAI (dari weapon-dmg.lua). Tangan kosong tetap memakai PUKUL_DMG.
local PENGALI_SENJATA = {}
for nama, x in pairs({ WEAPON_APPISTOL = 0.7, WEAPON_MACHINEPISTOL = 0.6, WEAPON_REVOLVER = 0.00001,
                       WEAPON_PISTOL50 = 0.0, WEAPON_DOUBLEACTION = 0.00001 }) do
  PENGALI_SENJATA[native.joaat(nama) & 0xFFFFFFFF] = x
end

PVP = {}
function PVP.aktif() return PVP_AKTIF end

-- ban pecah: bitmask ban 0..5 (bit ke-i = ban nomor i)
local BAN_TUNGGU_MS = 3000     -- pecah yang tidak dikonfirmasi pemilik mobil selama ini dipulihkan lagi
local function banPecah(v, i) return ya(N.IS_VEHICLE_TYRE_BURST(v, i, false)) end
local function maskBan(v)
  local m = 0
  for i = 0, 5 do if banPecah(v, i) then m = m | (1 << i) end end
  return m
end

local boneBuf = native.alloc(4)
local UTUH = { e = 1000.0, b = 1000.0, t = 1000.0 }
local riwayat = {}                       -- { {waktu, laju}, ... } 300 ms terakhir
local kondisiAkhir = { e = -1, b = -1, t = -1, ban = 0, at = 0, hb = 0 }
local penyerang, penyerangAt = nil, 0    -- yang terakhir melukaiku

function PVP.penyerangTerakhir() return penyerang, penyerangAt end

---------------------------------------------------------------- pelindung ped / mobil tiruan (dipanggil roleplay.lua)
function PVP.lindungiPed(e)
  N.SET_ENTITY_AS_MISSION_ENTITY(e, true, true)
  if not PVP_AKTIF then N.SET_ENTITY_INVINCIBLE(e, true) return end
  N.SET_ENTITY_MAX_HEALTH(e, PROXY_HP)
  N.SET_ENTITY_HEALTH(e, PROXY_HP)
  N.SET_PED_SUFFERS_CRITICAL_HITS(e, false)   -- tembakan kepala dihitung lewat KEPALA_X, bukan mati seketika
  N.SET_PED_CAN_RAGDOLL(e, false)             -- posisinya diatur terus oleh roleplay.lua
end

function PVP.lindungiMobil(e)
  N.SET_ENTITY_AS_MISSION_ENTITY(e, true, true)
  if not PVP_AKTIF then N.SET_ENTITY_INVINCIBLE(e, true) return end
  N.SET_ENTITY_INVINCIBLE(e, false)
  -- bulletProof, fireProof, explosionProof, collisionProof, meleeProof, steamProof, p7, drownProof
  N.SET_ENTITY_PROOFS(e, false, true, false, true, false, false, false, false)
  N.SET_VEHICLE_ENGINE_HEALTH(e, 1000.0)
  N.SET_VEHICLE_BODY_HEALTH(e, 1000.0)
  N.SET_VEHICLE_PETROL_TANK_HEALTH(e, 1000.0)
end

-- mobil tiruan dihapus: lupakan hitungan kerusakannya
function PVP.lepasMobil(P)
  P.kond, P.tulis, P.dve, P.dvb, P.dvt, P.banAt, P.banDulu = nil, nil, nil, nil, nil, nil, nil
end

---------------------------------------------------------------- kirim
local function kirim(target, jenis, a, b, c)
  if not (ROLEPLAY and ROLEPLAY.kirimDamage) then return end
  local function f(x, m) return math.max(0, math.min(m, math.floor(x))) end
  ROLEPLAY.kirimDamage(string.format("%s %s %d %d %d", target, jenis, f(a, jenis == "p" and MAKS_DMG_PED or 999), f(b, 999), f(c, 999)))
end

local function kepala(ped)
  local ok, hasil = pcall(function()
    native.poke(boneBuf, "i32", 0)
    N.GET_PED_LAST_DAMAGE_BONE(ped, boneBuf)
    local tulang = native.peek(boneBuf, "i32")
    pcall(N.CLEAR_PED_LAST_DAMAGE_BONE, ped)
    return tulang == BONE_KEPALA
  end)
  return ok and hasil
end

local function sayaSekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end

---------------------------------------------------------------- damage yang kuberikan ke satu pemain (tiap frame, dari roleplay.lua)
function PVP.perbarui(now, P)
  if not PVP_AKTIF then return end

  -- ped: darah yang berkurang = damage dariku
  if P.ped and ada(P.ped) then
    local me = N.PLAYER_PED_ID()
    local tangan = not ya(N.IS_PED_IN_ANY_VEHICLE(me, false))
      and (N.GET_SELECTED_PED_WEAPON(me) & 0xFFFFFFFF) == TANGAN_KOSONG
    local function pukul()                                   -- damage pukulan tetap, apa pun animasi yang dipilih game
      if now - (P.pukulAt or 0) >= PUKUL_DMG_JEDA then
        P.pukulAt = now
        P.dp = (P.dp or 0) + PUKUL_DMG
      end
    end
    local dekat = not tangan and ya(N.IS_PED_PERFORMING_MELEE_ACTION(me))
    local function sabet()                                   -- pisau, tongkat, dll.: damage tetap
      if now - (P.pukulAt or 0) >= PUKUL_DMG_JEDA then
        P.pukulAt = now
        P.dp = (P.dp or 0) + TAJAM_DMG
      end
    end
    if ya(N.IS_ENTITY_DEAD(P.ped)) then
      if tangan then pukul()
      elseif dekat then sabet()
      else P.dp = (P.dp or 0) + 250 * (PENGALI_SENJATA[N.GET_SELECTED_PED_WEAPON(me) & 0xFFFFFFFF] or 1.0) end
      if ROLEPLAY.dropPed then ROLEPLAY.dropPed(P) end        -- dibuat ulang otomatis oleh roleplay.lua
    else
      local hp = tonumber(N.GET_ENTITY_HEALTH(P.ped))
      if hp and hp < PROXY_HP then
        local dmg = PROXY_HP - hp
        N.SET_ENTITY_HEALTH(P.ped, PROXY_HP)
        if tangan then
          pukul()
        elseif dekat then
          sabet()
        else
          if not ya(N.IS_PED_IN_ANY_VEHICLE(me, false)) then
            dmg = dmg * (PENGALI_SENJATA[N.GET_SELECTED_PED_WEAPON(me) & 0xFFFFFFFF] or 1.0)
          end
          if dmg >= DMG_MIN_PED then
            if kepala(P.ped) then dmg = dmg * KEPALA_X end
            P.dp = (P.dp or 0) + dmg
          end
        end
      end
    end
  end

  -- mobil: kerusakan yang kuberikan; lalu nilainya diisi ulang sesuai kondisi asli dari pemiliknya
  if P.veh and ada(P.veh) then
    local k = P.kond or UTUH
    local w = P.tulis or k                                    -- nilai yang terakhir kutulis ke mobil tiruan ini
    local e = tonumber(N.GET_VEHICLE_ENGINE_HEALTH(P.veh)) or w.e
    local b = tonumber(N.GET_VEHICLE_BODY_HEALTH(P.veh)) or w.b
    local t = tonumber(N.GET_VEHICLE_PETROL_TANK_HEALTH(P.veh)) or w.t
    if w.e - e >= DMG_MIN_MOBIL then P.dve = (P.dve or 0) + (w.e - e) end
    if w.b - b >= DMG_MIN_MOBIL then P.dvb = (P.dvb or 0) + (w.b - b) end
    if w.t - t >= DMG_MIN_MOBIL then P.dvt = (P.dvt or 0) + (w.t - t) end
    if math.abs(e - k.e) > 0.5 then N.SET_VEHICLE_ENGINE_HEALTH(P.veh, k.e) end
    if math.abs(b - k.b) > 0.5 then N.SET_VEHICLE_BODY_HEALTH(P.veh, k.b) end
    if math.abs(t - k.t) > 0.5 then N.SET_VEHICLE_PETROL_TANK_HEALTH(P.veh, k.t) end
    P.tulis = k

    -- ban: yang baru pecah di layarku (kutembak) dilaporkan ke sopirnya; selebihnya ikuti kondisi asli dari dia
    local asli = k.ban or 0
    P.banAt = P.banAt or {}
    local dulu = P.banDulu or 0               -- kondisi ban dari pemilik pada frame sebelumnya
    P.banDulu = asli
    local baru = 0
    for i = 0, 5 do
      local pecah, diDia = banPecah(P.veh, i), (asli & (1 << i)) ~= 0
      if diDia then
        P.banAt[i] = nil
        if not pecah then N.SET_VEHICLE_TYRE_BURST(P.veh, i, true, 1000.0) end
      elseif (dulu & (1 << i)) ~= 0 then        -- pemiliknya baru memperbaiki: ikut utuhkan, JANGAN dilaporkan sebagai tembakan
        if pecah then N.SET_VEHICLE_TYRE_FIXED(P.veh, i) end
        P.banAt[i] = nil
      elseif not pecah then
        P.banAt[i] = nil
      elseif not P.banAt[i] then
        P.banAt[i] = now
        if not sayaSekarat() then baru = baru | (1 << i) end
      elseif now - P.banAt[i] > BAN_TUNGGU_MS then       -- ditolak / paket hilang, atau sudah diperbaiki pemiliknya
        N.SET_VEHICLE_TYRE_FIXED(P.veh, i)
        P.banAt[i] = nil
      end
    end
    if baru ~= 0 then catat("pvp: ban " .. baru .. " milik " .. P.id .. " pecah, dikirim") end
    local tunggu = 0                                          -- belum dikonfirmasi: kirim ulang tiap detik (UDP bisa hilang)
    for i in pairs(P.banAt) do tunggu = tunggu | (1 << i) end
    if tunggu ~= 0 and (baru ~= 0 or now - (P.banKirim or 0) >= 1000) and not sayaSekarat() then
      P.banKirim = now
      kirim(P.id, "t", tunggu, 0, 0)
    end
  end

  -- kirim yang terkumpul
  if now - (P.dAt or 0) >= FLUSH_MS then
    P.dAt = now
    local boleh = not sayaSekarat()                           -- yang sekarat tidak bisa melukai orang
    local dp, de, db, dt = P.dp or 0, P.dve or 0, P.dvb or 0, P.dvt or 0
    if boleh and dp > 0 then kirim(P.id, "p", dp, 0, 0) end
    if boleh and de + db + dt > 0 then kirim(P.id, "v", de, db, dt) end
    P.dp, P.dve, P.dvb, P.dvt = 0, 0, 0, 0
  end
end

---------------------------------------------------------------- damage yang kuterima (dari relay, lewat roleplay.lua)
function PVP.terima(atk, jenis, a, b, c)
  if not (PVP_AKTIF and ROLEPLAY and ROLEPLAY.aktif()) then return end
  local mulai = ROLEPLAY.mulai and ROLEPLAY.mulai()
  if mulai and GetGameTimer() - mulai < LINDUNG_AWAL then return end
  if sayaSekarat() then return end
  local ped = N.PLAYER_PED_ID()
  if ya(N.GET_PLAYER_INVINCIBLE(N.PLAYER_ID())) or ya(N.IS_ENTITY_DEAD(ped)) then return end

  if jenis == "p" then
    local dmg = math.min(a or 0, MAKS_DMG_PED)
    local ar = tonumber(N.GET_PED_ARMOUR(ped)) or 0
    if ar > 0 then                                            -- rompi dulu
      local ambil = math.min(ar, dmg)
      N.SET_PED_ARMOUR(ped, math.floor(ar - ambil))
      dmg = dmg - ambil
    end
    if dmg > 0 then
      local hp = tonumber(N.GET_ENTITY_HEALTH(ped)) or 200
      N.SET_ENTITY_HEALTH(ped, math.max(100, math.floor(hp - dmg)))   -- 100 = batas mati; kematian.lua lanjut ke sekarat
      penyerang, penyerangAt = atk, GetGameTimer()
    end
    return
  end

  if jenis == "t" then                                       -- ban mobil yang sedang kusetir ditembak
    if not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then return end
    local v = N.GET_VEHICLE_PED_IS_IN(ped, false)
    if N.GET_PED_IN_VEHICLE_SEAT(v, -1) ~= ped then return end
    N.SET_VEHICLE_TYRES_CAN_BURST(v, true)
    for i = 0, 5 do
      if ((a or 0) & (1 << i)) ~= 0 and not banPecah(v, i) then N.SET_VEHICLE_TYRE_BURST(v, i, true, 1000.0) end
    end
    catat("pvp: ban ditembak " .. tostring(atk) .. ", diminta " .. tostring(a) .. ", sekarang pecah " .. maskBan(v))
    penyerang, penyerangAt = atk, GetGameTimer()
    return
  end

  -- jenis "v": rusak mesin / bodi / tangki mobil yang sedang kusetir
  if not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then return end
  local v = N.GET_VEHICLE_PED_IS_IN(ped, false)
  if N.GET_PED_IN_VEHICLE_SEAT(v, -1) ~= ped then return end
  local e = (tonumber(N.GET_VEHICLE_ENGINE_HEALTH(v)) or 1000.0) - (a or 0)
  local bd = (tonumber(N.GET_VEHICLE_BODY_HEALTH(v)) or 1000.0) - (b or 0)
  local t = (tonumber(N.GET_VEHICLE_PETROL_TANK_HEALTH(v)) or 1000.0) - (c or 0)
  N.SET_VEHICLE_ENGINE_HEALTH(v, math.max(e, -4000.0))
  N.SET_VEHICLE_BODY_HEALTH(v, math.max(bd, 0.0))
  N.SET_VEHICLE_PETROL_TANK_HEALTH(v, math.max(t, -1000.0))
  penyerang, penyerangAt = atk, GetGameTimer()
  if bd <= 0 or t <= 0 then N.EXPLODE_VEHICLE(v, true, false) end         -- hancur total / tangki bocor habis: meledak
end

---------------------------------------------------------------- tiap frame: kondisi mobilku + tabrakan
function PVP.tick(now)
  if not (PVP_AKTIF and ROLEPLAY and ROLEPLAY.aktif()) then return end
  local me = N.PLAYER_PED_ID()
  if not ya(N.IS_PED_IN_ANY_VEHICLE(me, false)) then
    riwayat = {}
    kondisiAkhir.e = -1
    return
  end
  local v = N.GET_VEHICLE_PED_IS_IN(me, false)
  if N.GET_PED_IN_VEHICLE_SEAT(v, -1) ~= me then return end            -- hanya pengemudi

  -- 1. kondisi mobilku untuk pemain lain
  if now - kondisiAkhir.at >= KONDISI_MS then
    local function f(x) return math.max(0, math.min(1000, math.floor((tonumber(x) or 1000.0) + 0.5))) end
    local e, b, t = f(N.GET_VEHICLE_ENGINE_HEALTH(v)), f(N.GET_VEHICLE_BODY_HEALTH(v)), f(N.GET_VEHICLE_PETROL_TANK_HEALTH(v))
    local berubah = math.abs(e - kondisiAkhir.e) >= 5 or math.abs(b - kondisiAkhir.b) >= 5 or math.abs(t - kondisiAkhir.t) >= 5
    local ban = maskBan(v)
    berubah = berubah or ban ~= kondisiAkhir.ban
    if (berubah or now - kondisiAkhir.hb >= KONDISI_HB_MS) and ROLEPLAY.kirimKondisi then
      kondisiAkhir.e, kondisiAkhir.b, kondisiAkhir.t, kondisiAkhir.hb = e, b, t, now
      kondisiAkhir.ban = ban
      ROLEPLAY.kirimKondisi(string.format("%d %d %d %d", e, b, t, ban))
    end
    kondisiAkhir.at = now
  end

  -- 2. tabrakan dengan mobil pemain lain
  local laju = tonumber(N.GET_ENTITY_SPEED(v)) or 0
  local vx, vy, vz = N.GET_ENTITY_VELOCITY(v)
  riwayat[#riwayat + 1] = { now, laju, vx, vy, vz }
  while riwayat[1] and now - riwayat[1][1] > 300 do table.remove(riwayat, 1) end
  local lajuMaks, sebelum = 0, nil
  for _, r in ipairs(riwayat) do if r[2] > lajuMaks then lajuMaks, sebelum = r[2], r end end   -- sebelum benturan (sesudahnya sudah turun)
  -- ban menyentuh jalan / trotoar juga dianggap "collided": tabrakan hanya kalau lajuku benar-benar turun mendadak
  if lajuMaks < TABRAK_MIN or lajuMaks - laju < TABRAK_TURUN or not ya(N.HAS_ENTITY_COLLIDED_WITH_ANYTHING(v)) then return end
  local mx, my, mz = N.GET_ENTITY_COORDS(v, true)
  for _, P in pairs(ROLEPLAY.semua()) do
    if P.remote and P.veh and ada(P.veh) and now - (P.tabrakAt or 0) >= TABRAK_JEDA_MS then
      local x, y, z = N.GET_ENTITY_COORDS(P.veh, true)
      if x and math.sqrt((x - mx) ^ 2 + (y - my) ^ 2 + (z - mz) ^ 2) <= TABRAK_JARAK then
        local r = P.remote
        -- selisih kecepatan (dengan arah): konvoi searah berdampingan = hampir nol
        local rel = math.sqrt((sebelum[3] - (r.vx or 0)) ^ 2 + (sebelum[4] - (r.vy or 0)) ^ 2 + (sebelum[5] - (r.vz or 0)) ^ 2)
        if rel >= TABRAK_MIN then
          local bodi = math.min(TABRAK_MAKS, (rel - TABRAK_NOL) * TABRAK_BODI)
          P.tabrakAt = now
          kirim(P.id, "v", bodi * 0.6, bodi, bodi * 0.15)
          catat(string.format("pvp: tabrakan ke %s, kecepatan %.1f m/s", P.id, rel))
        end
      end
    end
  end
end

---------------------------------------------------------------- free aim + tanpa pukulan gagang senjata
CreateThread(function()
  local modeAt = 0
  while true do
    if ROLEPLAY and ROLEPLAY.aktif() then
      if GetGameTimer() >= modeAt then                       -- diulang berkala: bisa kembali setelah respawn / ganti peta
        modeAt = GetGameTimer() + 2000
        N.SET_PLAYER_TARGETING_MODE(3)                       -- 3 = free aim
        N.SET_PLAYER_LOCKON(N.PLAYER_ID(), false)
      end
      if ya(N.IS_PED_ARMED(N.PLAYER_PED_ID(), 4)) then      -- memegang senjata api
        for _, c in ipairs({ 140, 141, 142, 263, 264 }) do N.DISABLE_CONTROL_ACTION(0, c, true) end
      end
      Wait(0)
    else
      Wait(500)
    end
  end
end)
