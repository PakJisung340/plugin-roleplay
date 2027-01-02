-- gerak.lua: port pincang.lua, tunjuk.lua, angkat.lua (FiveM) untuk PS4, aktif selama mode Roleplay.
--
--   Pincang      : otomatis. Darah <= 159 jalan pincang, pulih saat darah > 160 (mis. setelah diobati medis).
--   Angkat tangan: tahan L1 + tekan D-pad KIRI. Tekan lagi untuk menurunkan. Senjata tidak bisa dipakai saat tangan naik.
--   Menunjuk     : tahan L1 + tekan D-pad KANAN. Tekan lagi untuk berhenti. Arah jari mengikuti kamera.
--   Jongkok      : tekan L3 (klik stik kiri). Tekan lagi untuk berdiri. Menggantikan "mengendap" (stealth) bawaan GTA, yang
--                  dimatikan selama mode Roleplay. Berdiri sendiri saat naik kendaraan, jatuh, sekarat, angkat tangan / menunjuk.
--                  Sprint dan lompat tidak bisa selama jongkok. Ikut terlihat oleh pemain lain (dikirim di paket "G").
--
-- Tombol sengaja tidak bentrok dengan yang sudah dipakai: L1+X (menu admin), L1+D-pad atas (scoreboard),
-- L1+SEGITIGA (menu job), D-pad kanan tanpa L1 (aksi job, bank, dealer; saat sekarat = sinyal ke medis).
-- Sinkron: semua status di bawah dikirim ke relay (paket "G") dan diterapkan ke ped pemain lain di layar masing-masing:
--   pincang, angkat tangan, menunjuk, gerak mulut, jongkok, sekarat (animasi mati), diborgol, tersetrum (jatuh),
--   animasi dari menu (emote), pakaian yang dilepas lewat menu Pakaian, serta mesin / pintu / warna kendaraan yang kukemudikan.
--   Gerak mulut  : otomatis saat push-to-talk (klik trackpad kanan) ditahan; dikirim di paket "G" yang sama (field ke-7),
--                  jadi hanya pemain yang dekat (yang menerima "G") yang melihat mulut karakter bergerak.
-- Format paket "G": "<pincang><angkat><tunjuk> <pitch> <heading> <terhalang> <bicara> <jongkok><sekarat><borgol><setrum> <emote|-> <pakaianLepas> <mesin,pintu,warna1,warna2|-> <kerja|-> m:<lompat><panjat><renang><guling><sprint>,<yaw>,<pitch>"
--   Keadaan gerak (field "m:"): lompat 0/1, panjat (memanjat / melompati pagar) 0/1, renang 0 tidak / 1 permukaan / 2 di bawah air,
--   guling 0 tidak / 1 depan / 2 belakang / 3 kiri / 4 kanan, sprint 0/1. yaw = arah pandang kiri(+)/kanan(-) terhadap badan, 0..180 (90 = lurus),
--   pitch = arah pandang atas(+)/bawah(-), 0..90 (45 = lurus). Dibulatkan per 5 derajat supaya paket tidak dikirim terus-menerus.
-- Ped tiruan di layar pemain lain: kepala menoleh mengikuti yaw/pitch itu, lalu lompat / panjat / renang / guling / sprint ikut tampil.
-- Relay.py HARUS versi terbaru (regex paket "G" diperluas); relay lama menolak paket ini sehingga semua animasi teman hilang.

local N = Native

---------------------------------------------------------------- pengaturan
local TOMBOL_MOD    = 205    -- L1 (ditahan)
local TOMBOL_ANGKAT = 174    -- D-pad kiri
local TOMBOL_TUNJUK = 175    -- D-pad kanan
local DARAH_PINCANG = 159    -- sama atau di bawah ini: pincang
local DARAH_PULIH   = 160    -- di atas ini: normal lagi
local TOMBOL_JONGKOK = 36    -- L3 (INPUT_DUCK): "mengendap" bawaan GTA dimatikan, dipakai untuk jongkok
local SET_JONGKOK    = "move_ped_crouched"
local STRAFE_JONGKOK = "move_ped_crouched_strafing"
local SET_PINCANG   = "move_m@injured"
local DICT_ANGKAT   = "missminuteman_1ig_2"
local ANIM_ANGKAT   = "handsup_enter"
local DICT_TUNJUK   = "anim@mp_point"
local DICT_MATI     = "dead"
local ANIM_MATI     = "dead_a"
local DICT_BORGOL   = "mp_arresting"
local ANIM_BORGOL   = "idle"
local DICT_MULUT    = "mp_facial"
local ANIM_MULUT    = "mic_chatter"
local DICT_MULUT_OFF = "facials@gen_male@variations@normal"
local ANIM_MULUT_OFF = "mood_normal_1"
local MULUT_ULANG_MS = 1000   -- anim mulut diulang tiap ini selama bicara (klip bisa berhenti sendiri)
local MULUT_KADALUARSA_MS = 2000   -- pemain lain: data posisi lebih tua dari ini = anggap sudah berhenti bicara
local DICT_GULING = "move_strafe@roll_fps"    -- guling tempur; nama klip di bawah: depan, belakang, kiri, kanan (urutan = angka 1..4 di paket)
local ANIM_GULING = { "combatroll_fwd_p1_00", "combatroll_bwd_p1_00", "combatroll_left_p1_00", "combatroll_right_p1_00" }
local LIHAT_JARAK   = 10.0   -- meter: titik bidik tiruan untuk kepala pemain lain
local LIHAT_FLAG    = 17     -- TASK_LOOK_AT_COORD: 1 putar pelan (halus) + 16 batas putar kepala diperlebar
local LIHAT_ULANG_MS = 100   -- perintah menoleh diperbarui tiap ini
local LIHAT_HALUS   = 0.18   -- 0..1: seberapa cepat arah kepala mengejar data baru, per frame

---------------------------------------------------------------- alat bantu
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function me() return N.PLAYER_PED_ID() end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function tahan(c) return ya(N.IS_DISABLED_CONTROL_PRESSED(0, c)) end
local function dikaki(ped) return ya(N.IS_PED_ON_FOOT(ped)) and not ya(N.IS_PED_RAGDOLL(ped)) and not sekarat() end

local function muatAnim(dict)
  N.REQUEST_ANIM_DICT(dict)
  local t = GetGameTimer()
  while not ya(N.HAS_ANIM_DICT_LOADED(dict)) and GetGameTimer() - t < 2000 do Wait(0) end
  return ya(N.HAS_ANIM_DICT_LOADED(dict))
end

---------------------------------------------------------------- tangga
-- Pengirim: selama memanjat tangga (task game CTaskClimbLadder) dikirim lewat field "kerja" di paket G, jadi relay.py tidak
-- berubah. Penerima: klip naik / turun / diam dipilih dari kecepatan vertikal pemain itu; posisinya diikuti roleplay.lua.
local TANGGA = { task = 1, dict = "laddersbase", kirim = "a:laddersbase:climb_up:1" }

function TANGGA.aku()
  local ped = me()
  return not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) and ya(N.GET_IS_TASK_ACTIVE(ped, TANGGA.task))
end

function TANGGA.lepas(S, ped, P)
  if P then P.tangga = nil end
  if not S.tangga then return end
  if ped and ya(N.DOES_ENTITY_EXIST(ped)) then
    N.FREEZE_ENTITY_POSITION(ped, false)
    N.STOP_ANIM_TASK(ped, TANGGA.dict, S.tangga, 2.0)
  end
  S.tangga, S.tanggaAt = nil, nil
  if P then P.lastTask = 0 end
end

function TANGGA.teman(S, ped, P)
  if not (P and P.remote) then return end
  -- kecepatan vertikal dari perubahan ketinggian kiriman (kecepatan dari game bisa 0 saat memanjat)
  local r = P.remote
  if not S.tanggaAt or r.at - S.tanggaAt >= 100 then
    S.vz = (S.tanggaAt and r.at - S.tanggaAt < 1000) and (r.z - S.tanggaZ) * 1000.0 / (r.at - S.tanggaAt) or (r.vz or 0.0)
    S.tanggaZ, S.tanggaAt = r.z, r.at
  end
  local vz = GetGameTimer() - r.at > 600 and 0.0 or S.vz
  local klip = vz > 0.15 and "climb_up" or (vz < -2.5 and "slide_climb_down") or (vz < -0.15 and "climb_down") or "base_left_hand_up"
  if not muatAnim(TANGGA.dict) then return end
  if not S.tangga then N.CLEAR_PED_TASKS(ped) end          -- hentikan task jalan yang masih tersisa
  P.tangga = true
  N.FREEZE_ENTITY_POSITION(ped, true)                      -- tidak ditarik gravitasi; posisi diatur roleplay.lua
  if S.tangga ~= klip or not ya(N.IS_ENTITY_PLAYING_ANIM(ped, TANGGA.dict, klip, 3)) then
    S.tangga = klip
    N.TASK_PLAY_ANIM(ped, TANGGA.dict, klip, 8.0, -8.0, -1, 1, 0.0, false, false, false)
  end
end

---------------------------------------------------------------- gerak mulut
local function mulutOn(ped)
  N.REQUEST_ANIM_DICT(DICT_MULUT)
  if ya(N.HAS_ANIM_DICT_LOADED(DICT_MULUT)) then N.PLAY_FACIAL_ANIM(ped, ANIM_MULUT, DICT_MULUT) end
end

local function mulutOff(ped)
  N.REQUEST_ANIM_DICT(DICT_MULUT_OFF)
  if ya(N.HAS_ANIM_DICT_LOADED(DICT_MULUT_OFF)) then N.PLAY_FACIAL_ANIM(ped, ANIM_MULUT_OFF, DICT_MULUT_OFF) end
end

local bicara = false          -- true selama aku menahan push-to-talk (dikirim ke pemain lain)

CreateThread(function()       -- mulut karakterku sendiri
  local nyala, ulang = false, 0
  while true do
    local tekan = aktif() and native.ptt and native.ptt() and not sekarat() and true or false
    local now = GetGameTimer()
    if tekan then
      if not nyala or now - ulang >= MULUT_ULANG_MS then ulang = now; mulutOn(me()) end
      nyala = true
    elseif nyala then
      nyala = false
      mulutOff(me())
    end
    bicara = tekan
    Wait(100)
  end
end)

---------------------------------------------------------------- pincang (pincang.lua)
local pincang = false
local jongkok = false          -- diisi di bagian jongkok di bawah; saat jongkok gaya jalan jongkok yang dipakai

local function pincangOn()
  pincang = true
  N.REQUEST_ANIM_SET(SET_PINCANG)
  local t = GetGameTimer()
  while not ya(N.HAS_ANIM_SET_LOADED(SET_PINCANG)) and GetGameTimer() - t < 2000 do Wait(0) end
  if not jongkok then N.SET_PED_MOVEMENT_CLIPSET(me(), SET_PINCANG, 1.0) end
end

local function pincangOff()
  pincang = false
  if jongkok then return end                  -- gaya jalan jongkok tetap; saat berdiri tidak ada yang perlu dipulihkan
  local ped = me()
  N.RESET_PED_MOVEMENT_CLIPSET(ped, 0.0)
  N.RESET_PED_WEAPON_MOVEMENT_CLIPSET(ped)
  N.RESET_PED_STRAFE_CLIPSET(ped)
end

-- dipakai status.lua: efek mabuk tidak menimpa gaya jalan jongkok / pincang
function GERAK_GAYA_KHUSUS() return jongkok or pincang end

---------------------------------------------------------------- jongkok (L3)
local function jongkokOn()
  N.REQUEST_ANIM_SET(SET_JONGKOK)
  N.REQUEST_ANIM_SET(STRAFE_JONGKOK)
  local t = GetGameTimer()
  while not (ya(N.HAS_ANIM_SET_LOADED(SET_JONGKOK)) and ya(N.HAS_ANIM_SET_LOADED(STRAFE_JONGKOK))) and GetGameTimer() - t < 2000 do Wait(0) end
  if not ya(N.HAS_ANIM_SET_LOADED(SET_JONGKOK)) then native.notify("jongkok gagal\nanimasi tidak termuat"); return end
  jongkok = true
  local ped = me()
  N.SET_PED_MOVEMENT_CLIPSET(ped, SET_JONGKOK, 0.55)
  N.SET_PED_STRAFE_CLIPSET(ped, STRAFE_JONGKOK)
end

local function jongkokOff()
  if not jongkok then return end
  jongkok = false
  local ped = me()
  N.RESET_PED_MOVEMENT_CLIPSET(ped, 0.55)
  N.RESET_PED_STRAFE_CLIPSET(ped)
  if pincang then N.SET_PED_MOVEMENT_CLIPSET(ped, SET_PINCANG, 1.0) end   -- masih pincang: kembali ke gaya pincang
end

-- menu / UI lain yang sedang terbuka: L3 tidak boleh ikut menggeser jongkok
local function adaMenuTerbuka()
  for _, m in ipairs({ { RADIO or {}, "terbuka" }, { INVENTORY, "terbuka" }, { JISUNG_ADMIN, "terbuka" }, { OBROLAN, "sibuk" }, { BANK, "terbuka" },
                       { VEHICLESHOP, "terbuka" }, { GARASI, "terbuka" }, { JOB, "menuTerbuka" }, { LUCKY_MENU, "terbuka" }, { BARBERSHOP, "terbuka" } }) do
    local t = m[1]
    if t and t[m[2]] and t[m[2]]() then return true end
  end
  return ya(N.IS_PAUSE_MENU_ACTIVE())
end

---------------------------------------------------------------- angkat tangan (angkat.lua)
local angkat = false

local function angkatOn()
  local ped = me()
  if not muatAnim(DICT_ANGKAT) then return end
  N.TASK_PLAY_ANIM(ped, DICT_ANGKAT, ANIM_ANGKAT, 8.0, 8.0, -1, 50, 0.0, false, false, false)
  angkat = true
end

local function angkatOff()
  angkat = false
  N.STOP_ANIM_TASK(me(), DICT_ANGKAT, ANIM_ANGKAT, 1.0)
end

---------------------------------------------------------------- menunjuk (tunjuk.lua)
local menunjuk = false
local sPitch, sHead, sBlok = 50, 50, 0          -- arah jari terakhir (0..100) untuk dikirim ke teman
local ptrHit, ptrAkhir, ptrNormal, ptrEntitas = native.alloc(4), native.alloc(32), native.alloc(32), native.alloc(4)

local tunjukMulai = 0

local function tunjukOn()
  local ped = me()
  if not muatAnim(DICT_TUNJUK) then native.notify("tunjuk gagal\nanimasi tidak termuat"); return end
  N.SET_PED_CURRENT_WEAPON_VISIBLE(ped, false, true, true, true)
  N.SET_PED_CONFIG_FLAG(ped, 36, true)
  N.TASK_MOVE_NETWORK_BY_NAME(ped, "task_mp_pointing", 0.5, false, DICT_TUNJUK, 24)
  -- jaringan gerak baru aktif beberapa frame setelah dimulai: tunggu dulu, jangan langsung dianggap gagal
  local t = GetGameTimer()
  while not ya(N.IS_TASK_MOVE_NETWORK_ACTIVE(ped)) and GetGameTimer() - t < 1500 do Wait(10) end
  local aktifNet = ya(N.IS_TASK_MOVE_NETWORK_ACTIVE(ped))
  N.REMOVE_ANIM_DICT(DICT_TUNJUK)
  if not aktifNet then
    N.SET_PED_CONFIG_FLAG(ped, 36, false)
    N.SET_PED_CURRENT_WEAPON_VISIBLE(ped, true, true, true, true)
    native.notify("tunjuk gagal\njaringan gerak tidak aktif")
    return
  end
  tunjukMulai = GetGameTimer()
  menunjuk = true
end

local function tunjukOff()
  local ped = me()
  menunjuk = false
  N.REQUEST_TASK_MOVE_NETWORK_STATE_TRANSITION(ped, "Stop")
  if not ya(N.IS_PED_INJURED(ped)) then N.CLEAR_PED_SECONDARY_TASK(ped) end
  if not ya(N.IS_PED_IN_ANY_VEHICLE(ped, true)) then N.SET_PED_CURRENT_WEAPON_VISIBLE(ped, true, true, true, true) end
  N.SET_PED_CONFIG_FLAG(ped, 36, false)
  N.CLEAR_PED_SECONDARY_TASK(ped)
end

-- apakah ada benda di depan tangan (jari ditekuk kalau terhalang); galat native dianggap tidak terhalang
local function terhalang(ped, x, y, z)
  local ok, hasil = pcall(function()
    native.poke(ptrHit, "i32", 0)
    local ray = N.START_SHAPE_TEST_CAPSULE(x, y, z - 0.2, x, y, z + 0.2, 0.4, 95, ped, 7)
    N.GET_SHAPE_TEST_RESULT(ray, ptrHit, ptrAkhir, ptrNormal, ptrEntitas)
    return native.peek(ptrHit, "i32") ~= 0
  end)
  return ok and hasil or false
end

local function perbaruiTunjuk(ped)
  local pitch = N.GET_GAMEPLAY_CAM_RELATIVE_PITCH()
  if pitch < -70.0 then pitch = -70.0 elseif pitch > 42.0 then pitch = 42.0 end
  pitch = (pitch + 70.0) / 112.0

  local head = N.GET_GAMEPLAY_CAM_RELATIVE_HEADING()
  local c, s = math.cos(math.rad(head)), math.sin(math.rad(head))
  if head < -180.0 then head = -180.0 elseif head > 180.0 then head = 180.0 end
  head = (head + 180.0) / 360.0

  local x, y, z = N.GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS(ped, (c * -0.2) - (s * (0.4 * head + 0.3)),
                                                           (s * -0.2) + (c * (0.4 * head + 0.3)), 0.6)
  local blokir = terhalang(ped, x, y, z)
  sPitch, sHead, sBlok = math.floor(pitch * 100 + 0.5), math.floor(head * 100 + 0.5), blokir and 1 or 0
  N.SET_TASK_MOVE_NETWORK_SIGNAL_FLOAT(ped, "Pitch", pitch)
  N.SET_TASK_MOVE_NETWORK_SIGNAL_FLOAT(ped, "Heading", head * -1.0 + 1.0)
  N.SET_TASK_MOVE_NETWORK_SIGNAL_BOOL(ped, "isBlocked", blokir)
  N.SET_TASK_MOVE_NETWORK_SIGNAL_BOOL(ped, "isFirstPerson", N.GET_CAM_VIEW_MODE_FOR_CONTEXT(N.GET_CAM_ACTIVE_VIEW_MODE_CONTEXT()) == 4)
end

---------------------------------------------------------------- loop
local function bersihkan()
  if jongkok then jongkokOff() end
  if pincang then pincangOff() end
  if angkat then angkatOff() end
  if menunjuk then tunjukOff() end
end

CreateThread(function()                       -- pincang: cukup dicek 4x per detik
  local ulang = 0
  while true do
    if aktif() then
      local hp = N.GET_ENTITY_HEALTH(me())
      if hp <= DARAH_PINCANG and not pincang then pincangOn()
      elseif pincang and hp > DARAH_PULIH then pincangOff()
      elseif pincang then
        ulang = ulang + 1
        if ulang >= 8 then ulang = 0; if not jongkok then N.SET_PED_MOVEMENT_CLIPSET(me(), SET_PINCANG, 1.0) end end   -- game kadang mereset gaya jalan
      end
    elseif pincang then
      pincangOff()
    end
    Wait(250)
  end
end)

CreateThread(function()                       -- angkat tangan, menunjuk, jongkok: tiap frame
  local cekAnim, cekJongkok = 0, 0
  while true do
    if aktif() then
      local ped = me()

      -- jongkok: L3 (tanpa L1). Mengendap bawaan GTA dimatikan: input L3 dibuang dan mode stealth dipaksa mati.
      N.DISABLE_CONTROL_ACTION(0, TOMBOL_JONGKOK, true)
      if ya(N.GET_PED_STEALTH_MOVEMENT(ped)) then N.SET_PED_STEALTH_MOVEMENT(ped, false, "DEFAULT_ACTION") end
      if tekan(TOMBOL_JONGKOK) and not tahan(TOMBOL_MOD) and not adaMenuTerbuka() then
        if jongkok then jongkokOff()
        elseif dikaki(ped) and not angkat and not menunjuk then jongkokOn() end
      end
      if jongkok then
        local now = GetGameTimer()
        if not dikaki(ped) or angkat or menunjuk then jongkokOff()
        else
          N.DISABLE_CONTROL_ACTION(0, 21, true)                 -- sprint
          N.DISABLE_CONTROL_ACTION(0, 22, true)                 -- lompat
          if now - cekJongkok >= 1000 then                      -- game kadang mereset gaya jalan (ganti senjata dll.)
            cekJongkok = now
            N.SET_PED_MOVEMENT_CLIPSET(ped, SET_JONGKOK, 0.55)
            N.SET_PED_STRAFE_CLIPSET(ped, STRAFE_JONGKOK)
          end
        end
      end

      if tahan(TOMBOL_MOD) then
        if tekan(TOMBOL_ANGKAT) then
          if angkat then angkatOff()
          elseif dikaki(ped) then
            if menunjuk then tunjukOff() end
            angkatOn()
          end
        elseif tekan(TOMBOL_TUNJUK) then
          if menunjuk then tunjukOff()
          elseif dikaki(ped) then
            if angkat then angkatOff() end
            tunjukOn()
          end
        end
      end

      if angkat then
        for _, c in ipairs({ 24, 25, 140, 141, 142, 257 }) do N.DISABLE_CONTROL_ACTION(0, c, true) end   -- tembak, bidik, pukul
        local now = GetGameTimer()
        if not dikaki(ped) then angkatOff()
        elseif now - cekAnim >= 500 then
          cekAnim = now
          if not ya(N.IS_ENTITY_PLAYING_ANIM(ped, DICT_ANGKAT, ANIM_ANGKAT, 3)) then angkat = false end   -- dibatalkan job/animasi lain
        end
      end

      if menunjuk then
        if not dikaki(ped) or (GetGameTimer() - tunjukMulai > 500 and not ya(N.IS_TASK_MOVE_NETWORK_ACTIVE(ped))) then tunjukOff()
        else perbaruiTunjuk(ped) end
      end
    elseif angkat or menunjuk or jongkok then
      bersihkan()
    end
    Wait(0)
  end
end)

---------------------------------------------------------------- sinkron dengan teman
-- bagian kendaraan di paket: "mesin,pintu,warna1,warna2,lampu,sirine,livery" (hanya kalau aku sopir), selain itu "-".
-- pintu = bitmask pintu 0..5 (4 = kap mesin, 5 = bagasi) yang terbuka. Warna dibaca ulang tiap 1 detik saja.
local ptrW1, ptrW2 = native.alloc(4), native.alloc(4)
local ptrL1, ptrL2 = native.alloc(4), native.alloc(4)
local vehWarna, vehWarnaAt, vehWarnaDi = "0,0", 0, nil

local function kendaraanSaya(now)
  local ped = me()
  if not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then return "-" end
  local v = N.GET_VEHICLE_PED_IS_IN(ped, false)
  if not v or v == 0 or N.GET_PED_IN_VEHICLE_SEAT(v, -1) ~= ped then return "-" end
  local pintu = 0
  for i = 0, 5 do
    if (N.GET_VEHICLE_DOOR_ANGLE_RATIO(v, i) or 0.0) > 0.1 then pintu = pintu | (1 << i) end
  end
  if vehWarnaDi ~= v or now - vehWarnaAt >= 1000 then
    vehWarnaDi, vehWarnaAt = v, now
    native.poke(ptrW1, "i32", 0); native.poke(ptrW2, "i32", 0)
    N.GET_VEHICLE_COLOURS(v, ptrW1, ptrW2)
    local w1, w2 = native.peek(ptrW1, "i32"), native.peek(ptrW2, "i32")
    if w1 < 0 or w1 > 255 then w1 = 0 end
    if w2 < 0 or w2 > 255 then w2 = 0 end
    vehWarna = w1 .. "," .. w2
  end
  native.poke(ptrL1, "i32", 0); native.poke(ptrL2, "i32", 0)
  N.GET_VEHICLE_LIGHTS_STATE(v, ptrL1, ptrL2)
  local lampu = native.peek(ptrL2, "i32") ~= 0 and 2 or (native.peek(ptrL1, "i32") ~= 0 and 1 or 0)   -- 0 mati, 1 menyala, 2 lampu jauh
  local livery = math.max(0, math.min(98, (N.GET_VEHICLE_LIVERY(v) or -1) + 1))
  return string.format("%d,%d,%s,%d,%d,%d", ya(N.GET_IS_VEHICLE_ENGINE_RUNNING(v)) and 1 or 0, pintu, vehWarna,
    lampu, ya(N.IS_VEHICLE_SIREN_ON(v)) and 1 or 0, livery)
end

-- ANIMASI KERJA: script job (job.lua, pekerjaan.lua) memanggil KERJA_SINKRON.mulai({dict, anim, flag}) atau
-- KERJA_SINKRON.mulai({skenario = "..."}) saat mulai memutar animasi kerja, dan KERJA_SINKRON.selesai() saat berhenti.
-- Animasinya ikut dikirim di paket G (field ke-10) dan diputar persis sama di ped tiruanku di layar pemain lain.
local kerjaSaya_ = nil
KERJA_SINKRON = {}
function KERJA_SINKRON.mulai(spec)
  kerjaSaya_ = nil
  if type(spec) ~= "table" then return end
  if spec.skenario then
    if tostring(spec.skenario):match("^[%w_%-]+$") and #spec.skenario <= 48 then kerjaSaya_ = "s:" .. spec.skenario end
  else
    local d, a, f = tostring(spec[1]), tostring(spec[2]), math.tointeger(tonumber(spec[3] or 49)) or 49
    if d:match("^[%w_@%-]+$") and a:match("^[%w_@%-]+$") and #d <= 64 and #a <= 48 and f >= 0 and f <= 999 then
      kerjaSaya_ = string.format("a:%s:%s:%d", d, a, f)
    end
  end
end
function KERJA_SINKRON.selesai() kerjaSaya_ = nil end
function KERJA_SINKRON.pulihkan(s) kerjaSaya_ = s end
function KERJA_SINKRON.sedang() return kerjaSaya_ end
-- SINKRON OTOMATIS: animasi script lain (HP, ATM, bensin, makan, senjata, dll) dikenali dari apa yang sedang dimainkan pedku,
-- lalu dikirim lewat field "kerja" yang sama. Animasi baru cukup ditambahkan di daftar ini: { dict, anim, flag [, anim yang dikirim] }.
local ANIMSYNC = { prop = {}, daftar = {
  { "cellphone@", "cellphone_call_listen_base", 49 },
  { "cellphone@", "cellphone_text_read_base", 49 },
  { "cellphone@", "cellphone_text_in", 49, "cellphone_text_read_base" },
  { "amb@prop_human_atm@male@idle_a", "idle_b", 49 },
  { "timetable@gardener@filling_can", "gar_ig_5_filling_can", 50 },
  { "mp_player_inteat@burger", "mp_player_int_eat_burger", 49 },
  { "mp_player_intdrink", "loop_bottle", 49 },
  { "amb@world_human_clipboard@male@idle_a", "idle_c", 49 },
  { "mp_common", "givetake1_a", 48 }, { "mp_common", "givetake1_b", 48 }, { "mp_common", "givetake2_a", 48 },
  { "anim@mp_player_intmenu@key_fob@", "fob_click", 48 },
  { "reaction@intimidation@cop@unarmed", "intro", 50 }, { "reaction@intimidation@cop@unarmed", "outro", 50 },
  { "reaction@intimidation@1h", "intro", 50 }, { "reaction@intimidation@1h", "outro", 50 },
  { "rcmjosh4", "josh_leadout_cop2", 48 },
  { "missfinale_c2mcs_1", "fin_c2_mcs_1_camman", 49 }, { "nm", "firemans_carry", 33 },
  { "anim@arena@celeb@flat@paired@no_props@", "piggyback_c_player_a", 49 },   -- gendong punggung (carry.lua)
  { "anim@arena@celeb@flat@paired@no_props@", "piggyback_c_player_b", 33 },
  { "clothingtie", "try_tie_positive_a", 49 },      -- memakai bulletproof (inventory.lua)
  { "anim@heists@box_carry@", "idle", 49 },           -- polisi memegang tahanan (seret.lua)
}, skenario = { "WORLD_HUMAN_STAND_IMPATIENT_UPRIGHT", "CODE_HUMAN_MEDIC_TEND_TO_DEAD" } }

function ANIMSYNC.deteksi()
  if LUCKY_MENU and LUCKY_MENU.emote and LUCKY_MENU.emote() then return nil end   -- emote sudah punya jalur sendiri
  local ped = N.PLAYER_PED_ID()
  -- isi peluru adalah tugas game (bukan TASK_PLAY_ANIM), jadi dikirim sebagai gerakan isi ulang badan atas
  if ya(N.IS_PED_RELOADING(ped)) then return "a:weapons@pistol@pistol:reload_aim:48" end
  for _, d in ipairs(ANIMSYNC.daftar) do
    if ya(N.IS_ENTITY_PLAYING_ANIM(ped, d[1], d[2], 3)) then return string.format("a:%s:%s:%d", d[1], d[4] or d[2], d[3]) end
  end
  for _, s in ipairs(ANIMSYNC.skenario) do
    if ya(N.IS_PED_USING_SCENARIO(ped, s)) then return "s:" .. s end
  end
end

-- prop ponsel di ped tiruan (anim "read_base" / "call_listen_base" hanya dipakai ponsel; radio punya prop sendiri)
function ANIMSYNC.hapus(p)
  if not p or p == 0 then return end
  pcall(function()
    if ya(N.DOES_ENTITY_EXIST(p)) then
      N.SET_ENTITY_AS_MISSION_ENTITY(p, true, true)
      ANIMSYNC.buf = ANIMSYNC.buf or native.alloc(8)
      native.poke(ANIMSYNC.buf, "i32", p)
      N.DELETE_OBJECT(ANIMSYNC.buf)
    end
  end)
end
function ANIMSYNC.pasang(ped, anim, dict)
  local tablet = dict == "amb@code_human_in_bus_passenger_idles@female@tablet@idle_a"   -- tablet menu pause (pausemenu.lua)
  if not tablet and anim ~= "cellphone_text_read_base" and anim ~= "cellphone_call_listen_base"
     and anim ~= "cellphone_photo_idle" and not (dict == "cellphone@self" and anim == "selfie") then return end
  if ANIMSYNC.prop[ped] then return end
  ANIMSYNC.prop[ped] = 0
  CreateThread(function()
    local mdl = native.joaat(tablet and "prop_cs_tablet" or "prop_npc_phone_02")
    N.REQUEST_MODEL(mdl)
    local t = GetGameTimer()
    while not ya(N.HAS_MODEL_LOADED(mdl)) and GetGameTimer() - t < 1000 do Wait(0) end
    if ANIMSYNC.prop[ped] ~= 0 then return end
    if not (ya(N.HAS_MODEL_LOADED(mdl)) and ya(N.DOES_ENTITY_EXIST(ped))) then ANIMSYNC.prop[ped] = nil return end
    local x, y, z = N.GET_ENTITY_COORDS(ped, true)
    local p = N.CREATE_OBJECT(mdl, x, y, z + 0.2, false, false, false)
    if not p or p == 0 then ANIMSYNC.prop[ped] = nil return end
    N.ATTACH_ENTITY_TO_ENTITY(p, ped, N.GET_PED_BONE_INDEX(ped, 28422), tablet and -0.05 or 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, true, true, false, true, 1, true)
    ANIMSYNC.prop[ped] = p
  end)
end
function ANIMSYNC.lepas(ped)
  local p = ANIMSYNC.prop[ped]
  ANIMSYNC.prop[ped] = nil
  ANIMSYNC.hapus(p)
end
CreateThread(function()                  -- ped pemain lain hilang: propnya ikut dibuang
  while true do
    Wait(1000)
    for ped in pairs(ANIMSYNC.prop) do
      if not ya(N.DOES_ENTITY_EXIST(ped)) then ANIMSYNC.lepas(ped) end
    end
  end
end)

local function kerjaSaya()
  if TANGGA.aku() then return TANGGA.kirim end
  return kerjaSaya_ or ANIMSYNC.deteksi() or "-"
end

local function emoteSaya()
  local e = LUCKY_MENU and LUCKY_MENU.emote and LUCKY_MENU.emote() or nil
  if e and #e <= 12 and e:match("^[a-z0-9]+$") then return e end
  return "-"
end

-- keadaan gerak + arah pandang (field "m:" di paket G)
local function gerakSaya()
  local ped = me()
  local l, p, r, g, s = 0, 0, 0, 0, 0
  if not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) and not TANGGA.aku() then
    l = ya(N.IS_PED_JUMPING(ped)) and 1 or 0
    p = (ya(N.IS_PED_CLIMBING(ped)) or ya(N.IS_PED_VAULTING(ped))) and 1 or 0
    if ya(N.IS_PED_SWIMMING_UNDER_WATER(ped)) then r = 2 elseif ya(N.IS_PED_SWIMMING(ped)) then r = 1 end
    s = ya(N.IS_PED_SPRINTING(ped)) and 1 or 0
    if r == 0 and l == 0 and p == 0 then
      for i, nama in ipairs(ANIM_GULING) do
        if ya(N.IS_ENTITY_PLAYING_ANIM(ped, DICT_GULING, nama, 3)) then g = i; break end
      end
    end
  end
  local yaw, pit = N.GET_GAMEPLAY_CAM_RELATIVE_HEADING(), N.GET_GAMEPLAY_CAM_RELATIVE_PITCH()
  if yaw < -90.0 then yaw = -90.0 elseif yaw > 90.0 then yaw = 90.0 end
  if pit < -45.0 then pit = -45.0 elseif pit > 45.0 then pit = 45.0 end
  local qy = math.floor(yaw / 5.0 + 0.5) * 5 + 90
  local qp = math.floor(pit / 5.0 + 0.5) * 5 + 45
  return string.format("m:%d%d%d%d%d,%d,%d", l, p, r, g, s, qy, qp)
end

local function bendera()
  local diborgol = JOB ~= nil and JOB.diborgol ~= nil and JOB.diborgol() and true or false
  local setrum = TASER ~= nil and TASER.tersetrum ~= nil and TASER.tersetrum() and true or false
  return string.format("%d%d%d%d", jongkok and 1 or 0, sekarat() and 1 or 0, diborgol and 1 or 0, setrum and 1 or 0)
end

---------------------------------------------------------------- jatuh (ragdoll), termasuk tertabrak kendaraan pemain lain
JATUH = {}
local TABRAK_LAJU    = 3.0     -- m/s: kendaraan minimal secepat ini supaya orang yang tersentuh jatuh
local TEBAK_MS       = 700     -- di layar penabrak: korban langsung jatuh selama ini sambil menunggu kabar dari korban
local TEBAK_JEDA_MS  = 2500

-- korban: kalau mobil pemain lain yang melaju menyentuhku, aku jatuh. Status ragdoll-ku lalu dikirim lewat paket "G".
CreateThread(function()
  while true do
    if aktif() and ROLEPLAY.semua and not sekarat() then
      local me = N.PLAYER_PED_ID()
      if dikaki(me) and not ya(N.IS_ENTITY_ATTACHED(me)) then
        for _, P in pairs(ROLEPLAY.semua()) do
          local r = P.remote
          if r and P.veh and ya(N.DOES_ENTITY_EXIST(P.veh)) then
            local vx, vy = r.vx or 0, r.vy or 0
            if vx * vx + vy * vy >= TABRAK_LAJU * TABRAK_LAJU and ya(N.IS_ENTITY_TOUCHING_ENTITY(me, P.veh)) then
              N.SET_PED_TO_RAGDOLL(me, 2000, 3000, 0, false, false, false)
              N.SET_ENTITY_VELOCITY(me, vx * 0.8, vy * 0.8, 2.0)
              break
            end
          end
        end
      end
    end
    Wait(0)
  end
end)

local function selesaiJatuh(P)
  if P.jatuhPed and ya(N.DOES_ENTITY_EXIST(P.jatuhPed)) then
    N.SET_ENTITY_PROOFS(P.jatuhPed, false, false, false, false, false, false, false, false)
    N.SET_PED_CAN_RAGDOLL(P.jatuhPed, false)
  end
  P.jatuhPed = nil
end

-- dipanggil roleplay.lua untuk ped tiruan yang berjalan kaki. true = sedang jatuh / bangun, jangan dipindah atau diberi task
function JATUH.tahan(now, P, tx, ty, tz)
  local ped, r = P.ped, P.remote
  local lapor = P.gerakRaw ~= nil and P.gerakRaw:find(" j:1", 1, true) ~= nil

  -- tebakan di layar penabrak: mobilku menyentuh dia, jatuhkan sekarang juga
  if not lapor and now - (P.tebakAt or 0) >= TEBAK_JEDA_MS then
    local me = N.PLAYER_PED_ID()
    if ya(N.IS_PED_IN_ANY_VEHICLE(me, false)) then
      local v = N.GET_VEHICLE_PED_IS_IN(me, false)
      if N.GET_PED_IN_VEHICLE_SEAT(v, -1) == me and (tonumber(N.GET_ENTITY_SPEED(v)) or 0) >= TABRAK_LAJU
         and ya(N.IS_ENTITY_TOUCHING_ENTITY(ped, v)) then
        P.tebakAt = now
      end
    end
  end
  local tebak = now - (P.tebakAt or -TEBAK_MS) < TEBAK_MS

  if lapor or tebak then
    if P.jatuhPed ~= ped then
      P.jatuhPed, P.ragAt = ped, 0
      N.CLEAR_PED_TASKS(ped)
      N.SET_PED_CAN_RAGDOLL(ped, true)
      -- jatuhnya sendiri tidak dihitung sebagai damage dariku (peluru dan pukulan tetap dihitung)
      N.SET_ENTITY_PROOFS(ped, false, false, false, true, false, false, false, false)
    end
    if now - P.ragAt >= 400 then
      P.ragAt = now
      N.SET_PED_TO_RAGDOLL(ped, 800, 1200, 0, false, false, false)
    end
    -- tarik badan yang jatuh ke posisi asli korban, tanpa membatalkan ragdoll
    local x, y, z = N.GET_ENTITY_COORDS(ped, true)
    local ex, ey, ez = tx - x, ty - y, tz - z
    if lapor and ex * ex + ey * ey > 0.36 then
      N.SET_ENTITY_VELOCITY(ped, r.vx + ex * 3.0, r.vy + ey * 3.0, r.vz + ez)
    end
    return true
  end

  if P.jatuhPed then
    if P.jatuhPed == ped and (ya(N.IS_PED_RAGDOLL(ped)) or ya(N.IS_PED_GETTING_UP(ped))) then return true end
    selesaiJatuh(P)
    P.lastTask = 0
  end
  return false
end

---------------------------------------------------------------- naik kendaraan (buka pintu + animasi naik)
-- Pengirim menambahkan "n:<kursi>,<x>,<y>,<z>,<model>" selama sedang naik. Penerima menyuruh ped tiruan naik ke kendaraan
-- yang sama lewat task game, jadi pintu terbuka dan animasinya sama.
NAIK = {}
local NAIK_MAKS_MS = 4000      -- animasi di layar penerima boleh selesai paling lama segini sejak mulai

local function naikSaya()
  local ped = me()
  if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) or ya(N.IS_PED_RAGDOLL(ped)) then return nil end
  local v = N.GET_VEHICLE_PED_IS_TRYING_TO_ENTER(ped)
  if not v or v == 0 or not ya(N.DOES_ENTITY_EXIST(v)) then return nil end
  local x, y, z = N.GET_ENTITY_COORDS(v, true)
  return string.format("n:%d,%d,%d,%d,%d", N.GET_SEAT_PED_IS_TRYING_TO_ENTER(ped), math.floor(x + 0.5), math.floor(y + 0.5),
    math.floor(z + 0.5), N.GET_ENTITY_MODEL(v))
end

local function cariKendaraan(x, y, z, model)
  local terbaik, hasil = 8.0, nil
  local function coba(v)
    if not v or v == 0 or not ya(N.DOES_ENTITY_EXIST(v)) then return end
    if (N.GET_ENTITY_MODEL(v) & 0xFFFFFFFF) ~= (model & 0xFFFFFFFF) then return end
    local vx, vy, vz = N.GET_ENTITY_COORDS(v, true)
    local j = math.sqrt((vx - x) ^ 2 + (vy - y) ^ 2 + (vz - z) ^ 2)
    if j < terbaik then terbaik, hasil = j, v end
  end
  coba(N.GET_VEHICLE_PED_IS_IN(N.PLAYER_PED_ID(), true))              -- mobilku (sedang / terakhir kunaiki)
  for _, Q in pairs(ROLEPLAY.semua()) do coba(Q.veh) end              -- mobil yang disetir pemain lain
  for _, k in ipairs(ROLEPLAY.parkir or {}) do coba(k.veh) end           -- kendaraan yang ditinggal pengemudinya
  if DUNIA and DUNIA.cari then coba(DUNIA.cari(x, y, z, model)) end   -- mobil parkir
  return hasil
end

-- dipanggil roleplay.lua. true = ped tiruan sedang naik, jangan dipindah / didudukkan paksa
function NAIK.tahan(now, P)
  local ped, r = P.ped, P.remote
  local k, x, y, z, model
  if P.gerakRaw then k, x, y, z, model = P.gerakRaw:match(" n:(%-?%d+),(%-?%d+),(%-?%d+),(%-?%d+),(%-?%d+)") end
  local N_ = P.naik
  if N_ and N_.ped ~= ped then N_, P.naik = nil, nil end

  if k and not N_ then
    if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then return false end
    local v = cariKendaraan(tonumber(x), tonumber(y), tonumber(z), tonumber(model))
    if not v then return false end
    local kursi = tonumber(k)
    local isi = N.GET_PED_IN_VEHICLE_SEAT(v, kursi)
    if isi and isi ~= 0 then return false end                 -- kursi terisi: jangan sampai menarik orang keluar
    local px, py, pz = N.GET_ENTITY_COORDS(ped, true)
    local vx, vy, vz = N.GET_ENTITY_COORDS(v, true)
    if math.sqrt((px - vx) ^ 2 + (py - vy) ^ 2 + (pz - vz) ^ 2) > 8.0 then return false end
    N_ = { ped = ped, veh = v, kursi = kursi, mulai = now }
    P.naik = N_
    N.SET_PED_MOVE_RATE_OVERRIDE(ped, 1.0)
    N.CLEAR_PED_TASKS(ped)
    N.TASK_ENTER_VEHICLE(ped, v, NAIK_MAKS_MS, kursi, 2.0, 1, 0)
  end
  if not N_ then return false end

  local ada_ = ya(N.DOES_ENTITY_EXIST(N_.veh))
  local duduk = ada_ and N.GET_PED_IN_VEHICLE_SEAT(N_.veh, N_.kursi) == ped
  -- pengirim sudah duduk di layarnya sendiri: jangan tunggu animasi selesai, langsung dudukkan
  if ada_ and not duduk and r.veh ~= 0 then
    if r.veh == -1 then P.naik = nil; return false end        -- penumpang: kursinya diatur roleplay.lua
    local isi = N.GET_PED_IN_VEHICLE_SEAT(N_.veh, N_.kursi)
    if not isi or isi == 0 then N.SET_PED_INTO_VEHICLE(ped, N_.veh, N_.kursi); duduk = true end
  end
  local batal = not k and r.veh == 0                          -- pengirim tidak jadi naik
  if ada_ and not duduk and not batal and now - N_.mulai < NAIK_MAKS_MS then return true end

  if duduk and N_.kursi == -1 then
    if r.veh == 0 then return now - N_.mulai < NAIK_MAKS_MS end   -- tunggu kiriman posisinya sebagai pengemudi
    -- mobil parkir yang dia naiki dipakai terus sebagai mobilnya (tidak dibuat mobil kedua di tempat yang sama)
    if not P.veh and DUNIA and DUNIA.serahkan and DUNIA.serahkan(N_.veh) then
      P.veh, P.vehModel = N_.veh, r.veh
      if PVP and PVP.lindungiMobil then PVP.lindungiMobil(P.veh) end
    end
  elseif not duduk and not k then
    N.CLEAR_PED_TASKS(ped)
  end
  if not k then P.naik = nil end                              -- satu kali per kejadian naik
  P.lastTask = 0
  return false
end

---------------------------------------------------------------- klakson
-- pengemudi menambahkan "h:1" selama klakson ditekan; penerima membunyikan klakson di mobil tiruannya
local function klaksonSaya()
  local ped = me()
  if not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then return false end
  local v = N.GET_VEHICLE_PED_IS_IN(ped, false)
  return N.GET_PED_IN_VEHICLE_SEAT(v, -1) == ped and ya(N.IS_HORN_ACTIVE(v))
end

CreateThread(function()
  local nada = native.joaat("HELDDOWN")
  local berikut = {}                                       -- id pemain -> kapan klakson diperpanjang
  while true do
    if aktif() and ROLEPLAY.semua then
      local now = GetGameTimer()
      for id, P in pairs(ROLEPLAY.semua()) do
        if P.gerakRaw and P.gerakRaw:find(" h:1", 1, true) and now - (P.lastRecv or 0) < 1000
           and P.veh and ya(N.DOES_ENTITY_EXIST(P.veh)) and now >= (berikut[id] or 0) then
          berikut[id] = now + 250
          N.START_VEHICLE_HORN(P.veh, 400, nada, false)
        end
      end
    end
    Wait(50)
  end
end)

-- kirim: tiap status berubah (maks 10x/detik saat menunjuk) dan sebagai denyut tiap 2,5 detik
local lastPayload, lastKirim, lastJatuh, lastNaik, lastKlakson = "", 0, false, false, false
CreateThread(function()
  while true do
    if aktif() and ROLEPLAY.kirimGerak then
      local now = GetGameTimer()
      local lepas = LUCKY_MENU and LUCKY_MENU.lepasMask and LUCKY_MENU.lepasMask() or 0
      local payload = string.format("%d%d%d %d %d %d %d %s %s %d %s", pincang and 1 or 0, angkat and 1 or 0, menunjuk and 1 or 0,
        menunjuk and sPitch or 50, menunjuk and sHead or 50, menunjuk and sBlok or 0, bicara and 1 or 0,
        bendera(), emoteSaya(), lepas, kendaraanSaya(now)) .. " " .. kerjaSaya() .. " " .. gerakSaya()
      local naik = naikSaya()
      if naik then payload = payload .. " " .. naik end
      local klakson = klaksonSaya()
      if klakson then payload = payload .. " h:1" end
      local jatuh = ya(N.IS_PED_RAGDOLL(N.PLAYER_PED_ID()))
      if jatuh then payload = payload .. " j:1" end
      local ubah = jatuh ~= lastJatuh or (naik ~= nil) ~= lastNaik or klakson ~= lastKlakson   -- kirim saat itu juga
      -- selama jatuh diulang tiap 200 ms (paket UDP bisa hilang)
      if ubah or (payload ~= lastPayload and now - lastKirim >= 100) or now - lastKirim >= ((jatuh or naik or klakson) and 200 or 2500) then
        lastPayload, lastKirim, lastJatuh, lastNaik, lastKlakson = payload, now, jatuh, naik ~= nil, klakson
        ROLEPLAY.kirimGerak(payload)
      end
    end
    Wait(50)
  end
end)

-- terima: terapkan ke ped SEMUA pemain lain (status per pemain di st[id]). Dicek ulang bila ped dibuat ulang,
-- atau animasinya terhapus tugas lain.
local st = {}

local function berhentiEmote(ped, nama)
  local def = LUCKY_MENU and LUCKY_MENU.def and LUCKY_MENU.def(nama)
  if LUCKY_MENU and LUCKY_MENU.hapusProp then LUCKY_MENU.hapusProp(ped) end     -- prop emote (payung, kopi, dll)
  if not def then return end
  if def.scenario then N.CLEAR_PED_TASKS(ped) else N.STOP_ANIM_TASK(ped, def[1], def[2], 1.0) end
end

-- animasi kerja pemain lain: "a:<dict>:<anim>:<flag>" atau "s:<skenario>"
local function mulaiKerja(ped, kj)
  local d, a, f = kj:match("^a:([%w_@%-]+):([%w_@%-]+):(%d+)$")
  if d then
    if not muatAnim(d) then return false end
    if RADIO and RADIO.animTeman(a) then RADIO.propPasang(ped) end
    ANIMSYNC.pasang(ped, a, d)
    N.TASK_PLAY_ANIM(ped, d, a, 8.0, -8.0, -1, tonumber(f), 0.0, false, false, false)
    return true
  end
  local sc = kj:match("^s:([%w_%-]+)$")
  if sc then
    N.CLEAR_PED_TASKS(ped)
    N.TASK_START_SCENARIO_IN_PLACE(ped, sc, 0, true)
    return true
  end
  return false
end

local function kerjaMain(ped, kj)             -- animasi / skenario kerja masih berjalan di ped ini?
  local d, a = kj:match("^a:([%w_@%-]+):([%w_@%-]+):%d+$")
  if d then return ya(N.IS_ENTITY_PLAYING_ANIM(ped, d, a, 3)) end
  return ya(N.IS_PED_USING_ANY_SCENARIO(ped))
end

local function berhentiKerja(ped, kj, ganti)
  ANIMSYNC.lepas(ped)
  local rd, ra = kj:match("^a:([%w_@%-]+):([%w_@%-]+):%d+$")
  if rd and RADIO and RADIO.animTeman(ra) then return RADIO.propLepas(ped, rd, ganti) end
  if not (ped and kj and ya(N.DOES_ENTITY_EXIST(ped))) then return end
  local d, a = kj:match("^a:([%w_@%-]+):([%w_@%-]+):%d+$")
  if d then N.STOP_ANIM_TASK(ped, d, a, 1.0) else N.CLEAR_PED_TASKS_IMMEDIATELY(ped) end   -- skenario: prop ikut hilang
end

local function temanReset(ped, S)
  TANGGA.lepas(S, ped)
  if ped and ya(N.DOES_ENTITY_EXIST(ped)) then
    N.SET_PED_MOVE_RATE_OVERRIDE(ped, 1.0)
    if S.guling and S.guling > 0 then N.STOP_ANIM_TASK(ped, DICT_GULING, ANIM_GULING[S.guling], 1.0) end
    if S.pincang or S.jongkok then N.RESET_PED_MOVEMENT_CLIPSET(ped, 0.0) end
    if S.jongkok then N.RESET_PED_STRAFE_CLIPSET(ped) end
    if S.angkat then N.STOP_ANIM_TASK(ped, DICT_ANGKAT, ANIM_ANGKAT, 1.0) end
    if S.sekarat then N.STOP_ANIM_TASK(ped, DICT_MATI, ANIM_MATI, 1.0) end
    if S.borgol then N.STOP_ANIM_TASK(ped, DICT_BORGOL, ANIM_BORGOL, 1.0) end
    if S.emote then pcall(berhentiEmote, ped, S.emote) end
    if S.kerja then pcall(berhentiKerja, ped, S.kerja) end
    if S.tunjuk then
      N.REQUEST_TASK_MOVE_NETWORK_STATE_TRANSITION(ped, "Stop")
      N.CLEAR_PED_SECONDARY_TASK(ped)
      N.SET_PED_CONFIG_FLAG(ped, 36, false)
    end
  end
  if S.bicara and ped and ya(N.DOES_ENTITY_EXIST(ped)) then mulutOff(ped) end
  S.pincang, S.angkat, S.tunjuk, S.bicara = false, false, false, false
  S.jongkok, S.sekarat, S.borgol, S.setrum, S.emote, S.lepas, S.kerja = false, false, false, false, nil, 0, nil
  S.loncat, S.panjat, S.guling, S.renang, S.lyaw, S.lpit = false, false, 0, 0, nil, nil
end

local function proses(S, ped, raw, P)
    if ped ~= S.ped then                       -- ped baru / hilang: status lama tidak berlaku lagi
      S.ped, S.pincang, S.angkat, S.tunjuk, S.bicara = ped, false, false, false, false
      S.jongkok, S.sekarat, S.borgol, S.setrum, S.emote, S.lepas, S.lepasMenunggu, S.vehRef = false, false, false, false, nil, 0, false, nil
      S.kerja, S.tangga, S.tanggaAt = nil, nil, nil
      S.loncat, S.panjat, S.guling, S.renang, S.lyaw, S.lpit = false, false, 0, 0, nil, nil
    end
    local ml, mp, mr, mg, ms, tyaw, tpit = 0, 0, 0, 0, 0, nil, nil
    local p, a, t, pitch, head, blok, bc = 0, 0, 0, 50, 50, 0, 0
    local jg, sk, bg, sr, emo, lps, kend, kj = 0, 0, 0, 0, nil, 0, nil, nil
    if raw then
      -- format: "<PAT> <pitch> <heading> <terhalang> <bicara> <jsbt> <emote|-> <pakaianLepas> <kendaraan|->" (field setelah <terhalang> opsional)
      local tok = {}
      for w in raw:gmatch("%S+") do tok[#tok + 1] = w end
      local m1, m2, m3 = (tok[1] or ""):match("^([01])([01])([01])$")
      if m1 and tonumber(tok[2]) and tonumber(tok[3]) and (tok[4] or ""):match("^[01]$") then
        p, a, t = tonumber(m1), tonumber(m2), tonumber(m3)
        pitch, head, blok = tonumber(tok[2]), tonumber(tok[3]), tonumber(tok[4])
        bc = tonumber(tok[5] or "") or 0
        local fl = tok[6] or ""
        local f1, f2, f3, f4 = fl:match("^([01])([01])([01])([01])$")
        if f1 then
          jg, sk, bg, sr = tonumber(f1), tonumber(f2), tonumber(f3), tonumber(f4)
          emo = (tok[7] and tok[7] ~= "-" and tok[7]:match("^[a-z0-9]+$")) and tok[7] or nil
          lps = tonumber(tok[8] or "") or 0
          kend = tok[9]
          kj = (tok[10] and (tok[10]:match("^a:[%w_@%-]+:[%w_@%-]+:%d+$") or tok[10]:match("^s:[%w_%-]+$"))) or nil   -- animasi kerja
          for i = 10, math.min(#tok, 12) do         -- keadaan gerak + arah pandang: "m:<lompat><panjat><renang><guling><sprint>,<yaw>,<pitch>"
            local a1, a2, a3, a4, a5, yy, pp = tok[i]:match("^m:([01])([01])([012])([0-4])([01]),(%d+),(%d+)$")
            if a1 then
              ml, mp, mr, mg, ms = tonumber(a1), tonumber(a2), tonumber(a3), tonumber(a4), tonumber(a5)
              tyaw, tpit = tonumber(yy) - 90, tonumber(pp) - 45
              break
            end
          end
        end
      end
    end
    if GetGameTimer() - (S.recv or 0) > MULUT_KADALUARSA_MS then bc = 0 end   -- pemain diam/hilang: mulut berhenti
    if ped then
      local now = GetGameTimer()
      local dimobil = ya(N.IS_PED_IN_ANY_VEHICLE(ped, false))
      if dimobil then
        if not (kj and kj:find("cellphone_text_to_call", 1, true)) then kj = nil end   -- radio tetap tampil di kendaraan
      end
      if dimobil then a, t, jg, sk, bg, sr, emo = 0, 0, 0, 0, 0, 0, nil; ml, mp, mr, mg, ms = 0, 0, 0, 0, 0 end
      if sk == 1 then bg, emo, kj = 0, nil, nil end          -- sekarat menang atas borgol / emote / animasi kerja
      if SERET and SERET.menangkap(ped) then bg = 0 end    -- animasi tangkap (seret.lua) jangan ditimpa animasi borgol
      if bg == 1 or emo then kj = nil end                    -- borgol dan emote lebih diutamakan dari animasi kerja

      -- keadaan gerak: dibaca roleplay.lua (updateSatu) untuk kecepatan jalan / renang; lompat, panjat, guling dimulai di sini sekali per kejadian
      if P then P.mf = { loncat = ml, panjat = mp, renang = mr, guling = mg, sprint = ms } end
      local rag = ya(N.IS_PED_RAGDOLL(ped))
      if ml == 1 and not S.loncat and not rag and sk == 0 then N.TASK_JUMP(ped, false, false, false) end
      S.loncat = (ml == 1)
      if mp == 1 and not S.panjat and not rag and sk == 0 then N.TASK_CLIMB(ped, false) end
      S.panjat = (mp == 1)
      if mg > 0 and S.guling ~= mg and not rag and sk == 0 and ANIM_GULING[mg] and muatAnim(DICT_GULING) then
        N.TASK_PLAY_ANIM(ped, DICT_GULING, ANIM_GULING[mg], 8.0, -8.0, 900, 0, 0.0, false, false, false)
      end
      S.guling = mg
      if mr > 0 and (S.renang or 0) == 0 then N.SET_PED_DIES_IN_WATER(ped, false) end
      if mr == 2 and (S.renang or 0) ~= 2 then N.SET_PED_MAX_TIME_UNDERWATER(ped, 600.0) end
      S.renang = mr

      -- kepala menoleh ke arah pandang pemain itu (halus: dikejar pelan tiap frame, perintah diulang tiap LIHAT_ULANG_MS)
      if tyaw and sk == 0 and t == 0 and not rag then
        S.lyaw = (S.lyaw or tyaw) + (tyaw - (S.lyaw or tyaw)) * LIHAT_HALUS
        S.lpit = (S.lpit or tpit) + (tpit - (S.lpit or tpit)) * LIHAT_HALUS
        if now - (S.cekLihat or 0) >= LIHAT_ULANG_MS then
          S.cekLihat = now
          local px, py, pz = N.GET_ENTITY_COORDS(ped, true)
          local h = math.rad(N.GET_ENTITY_HEADING(ped) + S.lyaw)
          local pr = math.rad(S.lpit)
          local jd = LIHAT_JARAK * math.cos(pr)
          N.TASK_LOOK_AT_COORD(ped, px - math.sin(h) * jd, py + math.cos(h) * jd, pz + 0.65 + math.sin(pr) * LIHAT_JARAK, 600, LIHAT_FLAG, 2)
        end
      end

      -- tangga: ditangani terpisah dari animasi kerja
      if kj and kj:find("^a:laddersbase:") then
        kj = nil
        TANGGA.teman(S, ped, P)
      else
        TANGGA.lepas(S, ped, P)
      end

      -- animasi kerja (job.lua / pekerjaan.lua): putar yang sama dengan pemain itu, ulangi kalau terhapus tugas lain
      if kj then
        if S.kerja ~= kj then
          if S.kerja then pcall(berhentiKerja, ped, S.kerja, true) end
          S.kerja, S.cekKerja = kj, now
          pcall(mulaiKerja, ped, kj)
        elseif now - (S.cekKerja or 0) >= 500 then
          S.cekKerja = now
          local ok, main = pcall(kerjaMain, ped, kj)
          if ok and not main then pcall(mulaiKerja, ped, kj) end
        end
      elseif S.kerja then
        pcall(berhentiKerja, ped, S.kerja)
        S.kerja = nil
      end

      -- gerak mulut
      if bc == 1 then
        if not S.bicara or now - S.cekMulut >= MULUT_ULANG_MS then S.cekMulut = now; mulutOn(ped) end
        S.bicara = true
      elseif S.bicara then
        S.bicara = false
        mulutOff(ped)
      end

      -- jongkok (gaya jalan jongkok; kalau jongkok, gaya pincang ditahan dulu)
      if jg == 1 then
        if not S.jongkok or now - S.cekJongkok >= 1000 then
          if not S.jongkok then
            N.REQUEST_ANIM_SET(SET_JONGKOK)
            N.REQUEST_ANIM_SET(STRAFE_JONGKOK)
          end
          if ya(N.HAS_ANIM_SET_LOADED(SET_JONGKOK)) and ya(N.HAS_ANIM_SET_LOADED(STRAFE_JONGKOK)) then
            S.jongkok, S.cekJongkok = true, now
            N.SET_PED_MOVEMENT_CLIPSET(ped, SET_JONGKOK, 0.55)
            N.SET_PED_STRAFE_CLIPSET(ped, STRAFE_JONGKOK)
          end
        end
      elseif S.jongkok then
        S.jongkok = false
        N.RESET_PED_MOVEMENT_CLIPSET(ped, 0.55)
        N.RESET_PED_STRAFE_CLIPSET(ped)
        if S.pincang then S.cekPincang = now; N.SET_PED_MOVEMENT_CLIPSET(ped, SET_PINCANG, 1.0) end   -- masih pincang: kembali ke gaya pincang
      end

      -- pincang
      if p == 1 and (not S.pincang or now - S.cekPincang >= 2000) then
        if not S.pincang then
          N.REQUEST_ANIM_SET(SET_PINCANG)
          if ya(N.HAS_ANIM_SET_LOADED(SET_PINCANG)) then S.pincang = true end
        end
        if S.pincang and not S.jongkok then S.cekPincang = now; N.SET_PED_MOVEMENT_CLIPSET(ped, SET_PINCANG, 1.0) end
      elseif p == 0 and S.pincang then
        S.pincang = false
        if not S.jongkok then N.RESET_PED_MOVEMENT_CLIPSET(ped, 0.0) end
      end

      -- sekarat: berbaring dengan animasi mati (kecuali sedang kugendong: animasinya diatur carry.lua)
      if CARRY and CARRY.temanDigendong and CARRY.temanDigendong() and ROLEPLAY.pedTeman() == ped then
        S.sekarat = false
      elseif sk == 1 then
        if not S.sekarat or now - S.cekMati >= 500 then
          S.cekMati = now
          if not ya(N.IS_ENTITY_PLAYING_ANIM(ped, DICT_MATI, ANIM_MATI, 3)) and muatAnim(DICT_MATI) then
            N.TASK_PLAY_ANIM(ped, DICT_MATI, ANIM_MATI, 8.0, -8.0, -1, 1, 0.0, false, false, false)
          end
          S.sekarat = true
        end
      elseif S.sekarat then
        S.sekarat = false
        N.STOP_ANIM_TASK(ped, DICT_MATI, ANIM_MATI, 1.0)
      end

      -- diborgol: tangan di belakang
      if bg == 1 then
        if not S.borgol or now - S.cekBorgol >= 500 then
          S.cekBorgol = now
          if not ya(N.IS_ENTITY_PLAYING_ANIM(ped, DICT_BORGOL, ANIM_BORGOL, 3)) and muatAnim(DICT_BORGOL) then
            N.TASK_PLAY_ANIM(ped, DICT_BORGOL, ANIM_BORGOL, 8.0, -8.0, -1, 49, 0.0, false, false, false)
          end
          S.borgol = true
        end
      elseif S.borgol then
        S.borgol = false
        N.STOP_ANIM_TASK(ped, DICT_BORGOL, ANIM_BORGOL, 1.0)
      end

      -- tersetrum: jatuh (ragdoll) selama pengirim tersetrum
      if sr == 1 then
        if now - S.cekSetrum >= 1000 then
          S.cekSetrum = now
          N.SET_PED_TO_RAGDOLL(ped, 3000, 3000, 0, false, false, false)
        end
        S.setrum = true
      elseif S.setrum then
        S.setrum = false
      end

      -- berbaring di kasur (kasur.lua): roleplay.lua membekukan ped tiruan di posisi pengirim
      if P then P.rebah = (emo == "kasurrs") and ped or nil end

      -- animasi dari menu (emote)
      if emo then
        local def = LUCKY_MENU and LUCKY_MENU.def and LUCKY_MENU.def(emo)
        if def then
          -- animasi berulang: cek tiap 0,5 detik kalau terhapus tugas lain (emote dpemotes membawa penanda loop sendiri)
          local ulang = (not def.scenario) and (def.loop ~= nil and def.loop or (def[4] ~= nil and def[4] < 0))
          if S.emote ~= emo then
            if S.emote then pcall(berhentiEmote, ped, S.emote) end
            S.emote, S.cekEmote = emo, now
            if LUCKY_MENU.mulai then pcall(LUCKY_MENU.mulai, ped, def) end     -- animasi / scenario + prop (lucky_menu.lua)
          elseif ulang and now - S.cekEmote >= 500 then
            S.cekEmote = now
            if not ya(N.IS_ENTITY_PLAYING_ANIM(ped, def[1], def[2], 3)) and LUCKY_MENU.ulangi then
              pcall(LUCKY_MENU.ulangi, ped, def)
            end
          end
        end
      elseif S.emote then
        pcall(berhentiEmote, ped, S.emote)
        S.emote = nil
      end

      -- pakaian yang dilepas lewat menu Pakaian: kalau ada yang dipasang lagi, tampilan dipasang ulang dulu
      if P then P.lepas = lps end      -- dibaca roleplay.lua (cek ulang baju pemain lain)
      if lps ~= S.lepas then
        if (S.lepas & ~lps) ~= 0 and P then P.skinTerapan = nil end
        S.lepas, S.lepasMenunggu = lps, true
      end
      if P and S.skinRef ~= P.skinRaw then S.skinRef, S.lepasMenunggu = P.skinRaw, (S.lepas ~= 0) end   -- tampilan baru terpasang: lepaskan lagi
      if S.lepasMenunggu and P and P.skinRaw and P.skinTerapan == P.skinRaw then
        S.lepasMenunggu = false
        if S.lepas ~= 0 and LUCKY_MENU and LUCKY_MENU.terapkanLepas then pcall(LUCKY_MENU.terapkanLepas, ped, S.lepas) end
      end

      -- kendaraan yang dikemudikan pemain itu: mesin, pintu, warna
      if kend and P and P.veh and ya(N.DOES_ENTITY_EXIST(P.veh)) then
        local mesin, dm, c1, c2, lm, sr2, lv = kend:match("^([01]),(%d+),(%d+),(%d+),([012]),([01]),(%d+)$")
        if mesin then
          local veh = P.veh
          if S.vehRef ~= veh then S.vehRef, S.vehKey, S.vehLampu, S.cekVeh = veh, nil, nil, 0 end
          if S.vehKey ~= kend or now - S.cekVeh >= 2000 then
            local berubah = S.vehKey ~= kend
            S.vehKey, S.cekVeh = kend, now
            dm = tonumber(dm)
            if berubah then N.SET_VEHICLE_COLOURS(veh, tonumber(c1), tonumber(c2)) end
            -- hanya disetel kalau memang beda: menyetel ulang sirine / livery / lampu tiap 2 detik membuat kendaraan dinas berkedip
            local liv = tonumber(lv) - 1
            if liv >= 0 and N.GET_VEHICLE_LIVERY(veh) ~= liv then N.SET_VEHICLE_LIVERY(veh, liv) end
            if ya(N.IS_VEHICLE_SIREN_ON(veh)) ~= (sr2 == "1") then N.SET_VEHICLE_SIREN(veh, sr2 == "1") end
            if S.vehLampu ~= lm then
              S.vehLampu = lm
              N.SET_VEHICLE_LIGHTS(veh, lm == "0" and 1 or 2)
              N.SET_VEHICLE_FULLBEAM(veh, lm == "2")
            end
            if ya(N.GET_IS_VEHICLE_ENGINE_RUNNING(veh)) ~= (mesin == "1") then
              N.SET_VEHICLE_ENGINE_ON(veh, mesin == "1", true, mesin ~= "1")
            end
            for i = 0, 5 do
              local buka = ((dm >> i) & 1) == 1
              local sudah = (N.GET_VEHICLE_DOOR_ANGLE_RATIO(veh, i) or 0.0) > 0.1
              if buka and not sudah then N.SET_VEHICLE_DOOR_OPEN(veh, i, false, false)
              elseif sudah and not buka then N.SET_VEHICLE_DOOR_SHUT(veh, i, false) end
            end
          end
        end
      end

      -- angkat tangan
      if a == 1 then
        if not S.angkat or now - S.cekAnim >= 500 then
          S.cekAnim = now
          if not ya(N.IS_ENTITY_PLAYING_ANIM(ped, DICT_ANGKAT, ANIM_ANGKAT, 3)) and muatAnim(DICT_ANGKAT) then
            N.TASK_PLAY_ANIM(ped, DICT_ANGKAT, ANIM_ANGKAT, 8.0, 8.0, -1, 50, 0.0, false, false, false)
          end
          S.angkat = true
        end
      elseif S.angkat then
        S.angkat = false
        N.STOP_ANIM_TASK(ped, DICT_ANGKAT, ANIM_ANGKAT, 1.0)
      end

      -- menunjuk
      if t == 1 then
        if not S.tunjuk or not ya(N.IS_TASK_MOVE_NETWORK_ACTIVE(ped)) then
          if muatAnim(DICT_TUNJUK) then
            N.SET_PED_CURRENT_WEAPON_VISIBLE(ped, false, true, true, true)
            N.SET_PED_CONFIG_FLAG(ped, 36, true)
            N.TASK_MOVE_NETWORK_BY_NAME(ped, "task_mp_pointing", 0.5, false, DICT_TUNJUK, 24)
            N.REMOVE_ANIM_DICT(DICT_TUNJUK)
            S.tunjuk = true
          end
        end
        if S.tunjuk and ya(N.IS_TASK_MOVE_NETWORK_ACTIVE(ped)) then
          N.SET_TASK_MOVE_NETWORK_SIGNAL_FLOAT(ped, "Pitch", pitch / 100.0)
          N.SET_TASK_MOVE_NETWORK_SIGNAL_FLOAT(ped, "Heading", (head / 100.0) * -1.0 + 1.0)
          N.SET_TASK_MOVE_NETWORK_SIGNAL_BOOL(ped, "isBlocked", blok == 1)
          N.SET_TASK_MOVE_NETWORK_SIGNAL_BOOL(ped, "isFirstPerson", false)
        end
      elseif S.tunjuk then
        S.tunjuk = false
        N.REQUEST_TASK_MOVE_NETWORK_STATE_TRANSITION(ped, "Stop")
        N.CLEAR_PED_SECONDARY_TASK(ped)
        N.SET_PED_CONFIG_FLAG(ped, 36, false)
        N.SET_PED_CURRENT_WEAPON_VISIBLE(ped, true, true, true, true)
      end
    end
end

CreateThread(function()
  while true do
    local semua = aktif() and ROLEPLAY.semua and ROLEPLAY.semua() or nil
    if semua then
      for id, P in pairs(semua) do
        local ped = P.ped and ya(N.DOES_ENTITY_EXIST(P.ped)) and P.ped or nil
        local S = st[id]
        if not S then
          S = { ped = nil, pincang = false, angkat = false, tunjuk = false, bicara = false, cekPincang = 0, cekAnim = 0, cekMulut = 0,
                jongkok = false, sekarat = false, borgol = false, setrum = false, emote = nil, lepas = 0, lepasMenunggu = false,
                cekJongkok = 0, cekMati = 0, cekBorgol = 0, cekSetrum = 0, cekEmote = 0, cekVeh = 0 }
          st[id] = S
        end
        S.recv = P.lastRecv
        proses(S, ped, P.gerakRaw, P)
      end
    end
    for id, S in pairs(st) do                          -- pemain sudah hilang: bersihkan sisa animasinya
      if not (semua and semua[id]) then temanReset(S.ped, S); st[id] = nil end
    end
    Wait(0)
  end
end)
