-- seret.lua: polisi memegang orang yang diborgol dari belakang dan membawanya berjalan.
-- Pesan lewat paket "J": "seret 1" (minta + detak tiap 2 dtk), "seret ok", "seret gagal", "seret 0" (polisi melepas),
-- "seret lepas" (yang dipegang terlepas sendiri). Di kedua PS4 ped yang dipegang ditempel di depan ped polisi.
local N = Native

local JARAK_MULAI, DEPAN = 3.0, 0.45                        -- jarak mulai (m), posisi di depan polisi (m)
local LIB_POLISI, ANIM_POLISI = "anim@heists@box_carry@", "idle"          -- kedua tangan ke depan (dikenali gerak.lua)
local LIB_JALAN,  ANIM_JALAN  = "anim@move_m@prisoner_cuffed", "walk"     -- kaki yang dipegang ikut melangkah

SERET = {}
local peran, lawan                       -- nil | "minta" | "bawa" (polisi) | "dibawa"; lawan = ID pemain lain
local mintaAt, detakAt, cekAt = 0, 0, 0
local lx, ly, lz, lt, gerakSampai = nil, nil, nil, 0, 0

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function me() return N.PLAYER_PED_ID() end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function lapor(s) native.notify(s) end
local function kirim(isi, id) if id then ROLEPLAY.kirimJob("seret " .. isi, id) end end
local function diKendaraan(p) return ya(N.IS_PED_IN_ANY_VEHICLE(p, false)) end

local function pedLawan()
  local P = lawan and ROLEPLAY.semua()[lawan]
  local p = P and P.ped
  if p and ya(N.DOES_ENTITY_EXIST(p)) then return p end
end

local function jarakKe(p)
  local ax, ay, az = N.GET_ENTITY_COORDS(me(), true)
  local bx, by, bz = N.GET_ENTITY_COORDS(p, true)
  return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2)
end

local function mainkan(p, lib, anim, flag)
  if ya(N.IS_ENTITY_PLAYING_ANIM(p, lib, anim, 3)) then return end
  N.REQUEST_ANIM_DICT(lib)
  if ya(N.HAS_ANIM_DICT_LOADED(lib)) then            -- belum termuat: dicoba lagi di putaran berikutnya
    N.TASK_PLAY_ANIM(p, lib, anim, 8.0, -8.0, -1, flag, 0.0, false, false, false)
  end
end

local function selesai()
  local lama, tp = peran, pedLawan()
  peran = nil
  if lama == "bawa" then
    N.STOP_ANIM_TASK(me(), LIB_POLISI, ANIM_POLISI, 1.0)
    if tp then N.DETACH_ENTITY(tp, true, false); N.STOP_ANIM_TASK(tp, LIB_JALAN, ANIM_JALAN, 1.0) end
  elseif lama == "dibawa" then
    N.DETACH_ENTITY(me(), true, false)
    N.STOP_ANIM_TASK(me(), LIB_JALAN, ANIM_JALAN, 1.0)
  end
  lawan, lx = nil, nil
end

---------------------------------------------------------------- animasi tangkap saat diborgol (port esx_ruskiarrest by Ruski)
-- Pesan "seret tangkap" dari polisi. Di kedua PS4: tahanan ditempel di depan polisi sebentar, keduanya memainkan animasi berpasangan.
local DICT_TANGKAP = "mp_arrest_paired"
local ANIM_PENANGKAP, ANIM_DITANGKAP = "cop_p2_back_left", "crook_p2_back_left"
local JARAK_TANGKAP, TEMPEL_MS, TANGKAP_MS = 3.0, 950, 3500
local tangkapSampai, tangkapPed = 0, nil          -- tangkapPed = ped pemain lawan

-- true kalau ped ini sedang memainkan animasi tangkap (animasi borgol jangan menimpanya)
function SERET.menangkap(p)
  return p ~= nil and GetGameTimer() < tangkapSampai and (p == me() or p == tangkapPed)
end

local function mainTangkap(polisi, tahanan, lain)
  tangkapSampai, tangkapPed = GetGameTimer() + TANGKAP_MS, lain
  CreateThread(function()
    N.REQUEST_ANIM_DICT(DICT_TANGKAP)
    local t = GetGameTimer()
    while not ya(N.HAS_ANIM_DICT_LOADED(DICT_TANGKAP)) and GetGameTimer() - t < 1500 do Wait(10) end
    if not (aktif() and ya(N.HAS_ANIM_DICT_LOADED(DICT_TANGKAP))
            and ya(N.DOES_ENTITY_EXIST(polisi)) and ya(N.DOES_ENTITY_EXIST(tahanan))) then return end
    N.ATTACH_ENTITY_TO_ENTITY(tahanan, polisi, 11816, -0.1, 0.45, 0.0, 0.0, 0.0, 20.0, false, false, false, false, 20, false)
    N.TASK_PLAY_ANIM(tahanan, DICT_TANGKAP, ANIM_DITANGKAP, 8.0, -8.0, TANGKAP_MS, 33, 0.0, false, false, false)
    N.TASK_PLAY_ANIM(polisi, DICT_TANGKAP, ANIM_PENANGKAP, 8.0, -8.0, TANGKAP_MS, 33, 0.0, false, false, false)
    Wait(TEMPEL_MS)
    if ya(N.DOES_ENTITY_EXIST(tahanan)) then N.DETACH_ENTITY(tahanan, true, false) end
  end)
end

function SERET.tangkap()                                -- menu polisi "Borgol"
  if peran then return end
  local id, tp = ROLEPLAY.temanId(), ROLEPLAY.pedTeman()
  if not (id and tp) or jarakKe(tp) > JARAK_TANGKAP or sekarat() or diKendaraan(me()) or diKendaraan(tp) then return end
  mainTangkap(me(), tp, tp)
  kirim("tangkap", id)
end

-- true kalau ped ini sedang kupegang: roleplay.lua tidak boleh memindahkannya
function SERET.memegang(p)
  if p == nil then return false end
  if p ~= me() and SERET.menangkap(p) then return true end
  return peran == "bawa" and p == pedLawan()
end
function SERET.sedang() return peran end

function SERET.mulai()                                  -- menu polisi "Seret"
  if peran then return end
  local id, tp = ROLEPLAY.temanId(), ROLEPLAY.pedTeman()
  if not (id and tp) or jarakKe(tp) > JARAK_MULAI then lapor("dekati orang yang diborgol"); return end
  if diKendaraan(me()) or diKendaraan(tp) then lapor("harus sama-sama di luar kendaraan"); return end
  peran, lawan, mintaAt = "minta", id, GetGameTimer()
  kirim("1", id)
end

function SERET.berhenti()                               -- menu polisi "Berhenti seret"
  if peran == "bawa" or peran == "minta" then kirim("0", lawan); selesai() end
end

function SERET.lepasDiri()                              -- borgol dilepas / dimasukkan mobil (job.lua)
  if peran == "dibawa" then kirim("lepas", lawan); selesai() end
end

function SERET.pesan(t, dari)
  if not (dari and aktif()) then return end
  local apa = t[2]
  if apa == "tangkap" then
    local P = ROLEPLAY.semua()[dari]
    local p = P and P.ped
    if not peran and not sekarat() and not diKendaraan(me()) and p and ya(N.DOES_ENTITY_EXIST(p))
       and not diKendaraan(p) and jarakKe(p) <= 6.0 then
      mainTangkap(p, me(), p)
    end
  elseif apa == "1" then
    if peran == "dibawa" and dari == lawan then detakAt = GetGameTimer(); kirim("ok", dari); return end
    local P = ROLEPLAY.semua()[dari]
    local p = P and P.ped
    if not peran and JOB and JOB.diborgol() and not sekarat() and not diKendaraan(me())
       and p and ya(N.DOES_ENTITY_EXIST(p)) and jarakKe(p) <= 6.0 then
      peran, lawan, detakAt = "dibawa", dari, GetGameTimer()
      N.CLEAR_PED_TASKS(me())
      kirim("ok", dari)
      lapor("kamu dipegang polisi")
    else kirim("gagal", dari) end
  elseif dari ~= lawan then
    return
  elseif apa == "ok" then
    if peran == "minta" then peran, detakAt = "bawa", GetGameTimer(); lapor("memegang tahanan") end
  elseif apa == "gagal" then
    if peran == "minta" or peran == "bawa" then selesai(); lapor("tidak bisa diseret\nharus diborgol dan berdiri") end
  elseif apa == "0" then
    if peran == "dibawa" then selesai(); lapor("kamu dilepaskan") end
  elseif apa == "lepas" then
    if peran == "bawa" or peran == "minta" then selesai() end
  end
end

CreateThread(function()
  while true do
    local tunggu = 200
    if not aktif() then
      if peran then selesai() end
    elseif peran == "minta" then
      if GetGameTimer() - mintaAt > 3000 then selesai(); lapor("tidak ada balasan") end
    elseif peran then
      tunggu = 0
      local now, ped, tp = GetGameTimer(), me(), pedLawan()
      if not tp or sekarat() or diKendaraan(ped) or diKendaraan(tp) or (peran == "dibawa" and now - detakAt > 8000) then
        if peran == "bawa" then SERET.berhenti() else SERET.lepasDiri() end
      else
        local polisi, tahanan = ped, tp
        if peran == "dibawa" then polisi, tahanan = tp, ped end
        if peran == "bawa" then
          for _, c in ipairs({ 21, 22, 23, 24, 25, 140, 141, 142, 257 }) do N.DISABLE_CONTROL_ACTION(0, c, true) end
          if now - detakAt >= 2000 then detakAt = now; kirim("1", lawan) end
        else
          N.DISABLE_ALL_CONTROL_ACTIONS(0)
          N.ENABLE_CONTROL_ACTION(0, 1, true)
          N.ENABLE_CONTROL_ACTION(0, 2, true)
        end
        if now - cekAt >= 150 then
          cekAt = now
          if not ya(N.IS_ENTITY_ATTACHED_TO_ENTITY(tahanan, polisi)) then
            N.ATTACH_ENTITY_TO_ENTITY(tahanan, polisi, 0, 0.0, DEPAN, 0.0, 0.0, 0.0, 0.0, false, false, false, false, 2, true)
          end
          local x, y, z = N.GET_ENTITY_COORDS(polisi, true)
          if lx and now > lt and math.sqrt((x - lx) ^ 2 + (y - ly) ^ 2 + (z - lz) ^ 2) * 1000 / (now - lt) > 0.35 then
            gerakSampai = now + 400
          end
          lx, ly, lz, lt = x, y, z, now
          if peran == "bawa" then mainkan(ped, LIB_POLISI, ANIM_POLISI, 49) end
          if now < gerakSampai then mainkan(tahanan, LIB_JALAN, ANIM_JALAN, 1)
          else N.STOP_ANIM_TASK(tahanan, LIB_JALAN, ANIM_JALAN, 1.0) end
        end
      end
    end
    Wait(tunggu)
  end
end)
