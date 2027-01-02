-- carry.lua: port cl_carry.lua + sv_carry.lua (cmg2_animations, /carry) untuk PS4, aktif selama mode Roleplay.
--
--   Menggendong : dekati pemain lain (maks 3 m), tahan L1 + tekan KOTAK, pilih "Gendong" atau "Gendong punggung".
--                 Tekan L1 + KOTAK lagi untuk menurunkan.
--   Digendong   : otomatis begitu temanmu menggendong. Tahan L1 + KOTAK untuk memberontak / turun sendiri.
--
-- Pengganti perintah /carry di versi FiveM. Tombol dipilih supaya tidak bentrok dengan yang sudah dipakai:
-- L1+X (menu admin), L1+SEGITIGA (menu job), L1+D-pad (scoreboard / inventory / angkat tangan / menunjuk),
-- D-pad KANAN tanpa L1 (aksi job, bank, dealer). L1+KOTAK sebelumnya kosong (KOTAK dipakai inventory hanya saat inventory terbuka).
--
-- Cara kerja (pengganti server event sv_carry.lua): pesan "gendong ..." lewat paket "J" ke relay, diteruskan ke teman.
--   penggendong : minta "gendong 1" -> teman membalas "gendong_ok" -> animasi gendong + ped teman ditempel ke badanmu
--   digendong   : badanmu ditempel ke ped teman (penggendong) dan memainkan animasi "firemans_carry"
-- Berhenti otomatis kalau salah satu sekarat / jatuh / masuk mobil / teman hilang.

local N = Native

---------------------------------------------------------------- pengaturan
local TOMBOL_MOD     = 205     -- L1 (ditahan)
local TOMBOL_GENDONG = 203     -- KOTAK
local JARAK_MAKS     = 3.0     -- jarak maksimal untuk mulai menggendong (m)
local JARAK_TERIMA   = 6.0     -- jarak maksimal saat pesan sampai di teman (selisih waktu jaringan)
local TUNGGU_MS      = 3000    -- batas menunggu balasan teman
local LIB_BAWA,   ANIM_BAWA   = "missfinale_c2mcs_1", "fin_c2_mcs_1_camman"
local LIB_DIBAWA, ANIM_DIBAWA = "nm", "firemans_carry"
local GESER_X, GESER_Y, TINGGI, PUTAR = 0.27, 0.15, 0.63, 0.0     -- posisi yang digendong terhadap penggendong
local FLAG_BAWA, FLAG_DIBAWA = 49, 33

-- gaya gendong. 1 = carry (angka di atas), 2 = piggyback (port cl_piggyback.lua)
local LIB_PUNGGUNG = "anim@arena@celeb@flat@paired@no_props@"
local GAYA = {
  { nama = "Gendong (carry)", bawa = { LIB_BAWA, ANIM_BAWA }, dibawa = { LIB_DIBAWA, ANIM_DIBAWA },
    x = GESER_X, y = GESER_Y, z = TINGGI, rz = PUTAR },
  { nama = "Gendong punggung (piggyback)", bawa = { LIB_PUNGGUNG, "piggyback_c_player_a" }, dibawa = { LIB_PUNGGUNG, "piggyback_c_player_b" },
    x = 0.0, y = -0.07, z = 0.45, rz = 0.0 },
}
local gaya = 1             -- gaya yang sedang dipakai

---------------------------------------------------------------- alat bantu
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function me() return N.PLAYER_PED_ID() end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function tahan(c) return ya(N.IS_DISABLED_CONTROL_PRESSED(0, c)) end
local function lapor(s) native.notify(s) end
local function dikaki(ped) return ya(N.IS_PED_ON_FOOT(ped)) and not ya(N.IS_PED_RAGDOLL(ped)) and not sekarat() end
local function diborgol() return JOB ~= nil and JOB.diborgol ~= nil and JOB.diborgol() end
local function kabari(msg) if ROLEPLAY and ROLEPLAY.kirimJob then ROLEPLAY.kirimJob(msg) end end

local function muatAnim(dict)
  N.REQUEST_ANIM_DICT(dict)
  local t = GetGameTimer()
  while not ya(N.HAS_ANIM_DICT_LOADED(dict)) and GetGameTimer() - t < 2000 do Wait(0) end
  return ya(N.HAS_ANIM_DICT_LOADED(dict))
end

local function pedTeman() return ROLEPLAY and ROLEPLAY.pedTeman and ROLEPLAY.pedTeman() or nil end

local function jarakKeTeman()
  local tp = pedTeman()
  if not tp then return nil end
  local ax, ay, az = N.GET_ENTITY_COORDS(me(), true)
  local bx, by, bz = N.GET_ENTITY_COORDS(tp, true)
  return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2)
end

local function tempelkan(entitas, ke)
  local g = GAYA[gaya]
  N.ATTACH_ENTITY_TO_ENTITY(entitas, ke, 0, g.x, g.y, g.z, 0.5, 0.5, g.rz, false, false, false, false, 2, false)
end

local function mainkan(ped, lib, anim, flag)
  if muatAnim(lib) then N.TASK_PLAY_ANIM(ped, lib, anim, 8.0, -8.0, -1, flag, 0.0, false, false, false) end
end

local function sedangAnim(ped, lib, anim) return ya(N.IS_ENTITY_PLAYING_ANIM(ped, lib, anim, 3)) end

---------------------------------------------------------------- status
CARRY = {}
local peran = nil        -- nil | "minta" | "bawa" (aku menggendong) | "dibawa" (aku digendong)
local mintaAt, cekAt = 0, 0

function CARRY.temanDigendong() return peran == "bawa" end     -- dibaca roleplay.lua: posisi ped teman diatur script ini
function CARRY.sedang() return peran == "bawa" or peran == "dibawa" end
local pilihan = nil      -- nomor baris menu pilihan gaya (nil = menu tertutup)
function CARRY.menuTerbuka() return pilihan ~= nil end   -- dibaca inventory / obrolan / suara supaya tidak ikut terbuka

---------------------------------------------------------------- mulai / berhenti
local function mulaiBawa()
  peran, cekAt = "bawa", 0
  lapor("menggendong teman\nL1 + KOTAK untuk menurunkan")
end

local function mulaiDibawa()
  peran, cekAt = "dibawa", 0
  lapor(sekarat() and "kamu digendong" or "kamu digendong\nL1 + KOTAK untuk turun")
end

local function berhenti(beritahu)
  local lama = peran
  peran = nil
  if not lama then return end
  local ped = me()
  local g = GAYA[gaya]
  if lama == "bawa" then
    N.STOP_ANIM_TASK(ped, g.bawa[1], g.bawa[2], 1.0)
    N.CLEAR_PED_SECONDARY_TASK(ped)
    local tp = pedTeman()
    if tp then
      N.DETACH_ENTITY(tp, true, false)
      N.STOP_ANIM_TASK(tp, g.dibawa[1], g.dibawa[2], 1.0)
    end
  elseif lama == "dibawa" then
    N.STOP_ANIM_TASK(ped, g.dibawa[1], g.dibawa[2], 1.0)
    N.CLEAR_PED_SECONDARY_TASK(ped)
    N.DETACH_ENTITY(ped, true, false)
  end
  if beritahu then kabari("gendong 0") end
end

-- dipanggil kematian.lua saat yang pingsan sadar / koma: gendongan dilepas
function CARRY.lepas() if peran then berhenti(true) end end

local function minta(jenis)
  local ped = me()
  local d = jarakKeTeman()
  if not d then lapor("tidak ada pemain lain di dekatmu"); return end
  if d > JARAK_MAKS then lapor("dekati pemain itu dulu"); return end
  if not dikaki(ped) then lapor("tidak bisa menggendong sekarang"); return end
  if diborgol() then lapor("kamu sedang diborgol"); return end
  if SERET and SERET.sedang() then lapor("sedang memegang tahanan"); return end
  gaya = jenis
  peran, mintaAt = "minta", GetGameTimer()
  kabari("gendong 1 " .. jenis)
end

---------------------------------------------------------------- pesan dari teman (diteruskan JOB.pesan -> PESAN_EKSTRA)
PESAN_EKSTRA = PESAN_EKSTRA or {}

PESAN_EKSTRA.gendong = function(t)
  if t[2] == "1" then                                -- teman ingin menggendongku
    local ped = me()
    local d = jarakKeTeman()
    if peran or not aktif() or not d or d > JARAK_TERIMA or not (sekarat() or dikaki(ped)) or diborgol()
       or ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then
      kabari("gendong_gagal")
      return
    end
    gaya = GAYA[tonumber(t[3])] and tonumber(t[3]) or 1
    if sekarat() then                                 -- pingsan: hanya gaya bahu, ragdoll / animasi mati dihentikan dulu
      gaya = 1
      N.CLEAR_PED_TASKS_IMMEDIATELY(ped)
    end
    kabari("gendong_ok " .. gaya)
    mulaiDibawa()
  elseif peran then                                  -- "gendong 0": teman menurunkan / membatalkan
    local lama = peran
    berhenti(false)
    if lama == "bawa" or lama == "dibawa" then lapor(lama == "dibawa" and "kamu diturunkan" or "temanmu turun") end
  end
end

PESAN_EKSTRA.gendong_ok = function(t)
  if peran == "minta" then
    gaya = GAYA[tonumber(t[2])] and tonumber(t[2]) or gaya
    local tp = pedTeman()
    if tp then N.CLEAR_PED_TASKS_IMMEDIATELY(tp) end
    mulaiBawa()
  end
end

PESAN_EKSTRA.gendong_gagal = function()
  if peran == "minta" then
    peran = nil
    lapor("temanmu tidak bisa digendong sekarang")
  end
end

---------------------------------------------------------------- menu pilihan gaya (radial, sama dengan menu L1 + R1 di obrolan.lua)
local function teks(str, x, y, skala)
  N.SET_TEXT_FONT(4); N.SET_TEXT_SCALE(skala, skala); N.SET_TEXT_COLOUR(255, 255, 255, 255)
  N.SET_TEXT_CENTRE(true); N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

local function kotak(cx, cy, r, g, b, label, dipilih)
  local w, h = 0.15, 0.06
  local tepi = dipilih and 255 or 0
  N.DRAW_RECT(cx, cy, w + (dipilih and 0.006 or 0), h + (dipilih and 0.010 or 0), tepi, tepi, tepi, dipilih and 230 or 140)
  N.DRAW_RECT(cx, cy, w, h, r, g, b, 200)
  teks(label, cx, cy - 0.014, 0.34)
end

-- kiri = carry, kanan = piggyback (nomor = urutan di GAYA)
local SLOT = {
  { cx = 0.5 - 0.12, warna = { 255, 83, 19 }, label = "Gendong",  ket = "Gendong teman di bahu" },
  { cx = 0.5 + 0.12, warna = { 25, 150, 90 }, label = "Punggung", ket = "Gendong teman di punggung" },
}

local function jalankanMenu()
  N.DISABLE_ALL_CONTROL_ACTIONS(0)
  if sekarat() or ya(N.IS_PAUSE_MENU_ACTIVE()) or ya(N.IS_PED_IN_ANY_VEHICLE(me(), false)) or tekan(202) then pilihan = nil return end
  local sx = N.GET_DISABLED_CONTROL_NORMAL(0, 30) or 0.0
  if tekan(174) or sx < -0.5 then pilihan = 1 end
  if tekan(175) or sx > 0.5 then pilihan = 2 end
  N.DRAW_RECT(0.5, 0.5, 1.0, 1.0, 0, 0, 0, 90)
  for i, s in ipairs(SLOT) do kotak(s.cx, 0.5, s.warna[1], s.warna[2], s.warna[3], s.label, i == pilihan) end
  teks(SLOT[pilihan].ket .. "   |   X: Pilih   O: Batal", 0.5, 0.73, 0.30)
  if tekan(201) then
    local jenis = pilihan
    pilihan = nil
    minta(jenis)
  end
end

---------------------------------------------------------------- loop
CreateThread(function()
  while true do
    if aktif() then
      local ped = me()
      local now = GetGameTimer()

      if tahan(TOMBOL_MOD) and tekan(TOMBOL_GENDONG) then
        if pilihan then pilihan = nil
        elseif peran == nil then
          if not (JOB and JOB.menuTerbuka and JOB.menuTerbuka()) and not (INVENTORY and INVENTORY.terbuka and INVENTORY.terbuka()) then pilihan = 1 end
        elseif not (peran == "dibawa" and sekarat()) then berhenti(true) end   -- pingsan tidak bisa turun sendiri
      end
      if pilihan then jalankanMenu() end

      if peran == "minta" and now - mintaAt > TUNGGU_MS then
        peran = nil
        lapor("gendong gagal\nteman tidak membalas")
      end

      if peran == "bawa" or peran == "dibawa" then
        local tp = pedTeman()
        local tumbang = sekarat() or ya(N.IS_PED_RAGDOLL(ped))
        if peran == "dibawa" and sekarat() then tumbang = false end   -- yang pingsan tetap boleh digendong
        if not tp or tumbang or ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then
          berhenti(true)
        elseif peran == "bawa" then
          for _, c in ipairs({ 24, 25, 140, 141, 142, 257, 23 }) do N.DISABLE_CONTROL_ACTION(0, c, true) end   -- tembak, bidik, pukul, naik mobil
          if now - cekAt >= 400 then
            cekAt = now
            if not ya(N.IS_ENTITY_ATTACHED_TO_ENTITY(tp, ped)) then tempelkan(tp, ped) end
            local g = GAYA[gaya]
            if not sedangAnim(tp, g.dibawa[1], g.dibawa[2]) then mainkan(tp, g.dibawa[1], g.dibawa[2], FLAG_DIBAWA) end
            if not sedangAnim(ped, g.bawa[1], g.bawa[2]) then mainkan(ped, g.bawa[1], g.bawa[2], FLAG_BAWA) end
          end
        else
          N.DISABLE_ALL_CONTROL_ACTIONS(0)                -- yang digendong tidak bisa bergerak, hanya menoleh
          N.ENABLE_CONTROL_ACTION(0, 1, true)
          N.ENABLE_CONTROL_ACTION(0, 2, true)
          if now - cekAt >= 400 then
            cekAt = now
            if not ya(N.IS_ENTITY_ATTACHED_TO_ENTITY(ped, tp)) then tempelkan(ped, tp) end
            local g = GAYA[gaya]
            if not sedangAnim(ped, g.dibawa[1], g.dibawa[2]) then mainkan(ped, g.dibawa[1], g.dibawa[2], FLAG_DIBAWA) end
          end
        end
      end
    else
      pilihan = nil
      if peran then berhenti(false) end
    end
    Wait(0)
  end
end)
