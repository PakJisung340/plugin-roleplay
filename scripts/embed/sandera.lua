-- sandera.lua: port TakeHostage (Robbster / rubbertoe98) untuk PS4. Khusus job mafia (custom).
--   Penyandera : pegang pistol berpeluru, dekati pemain (maks 3 m), L1 + SEGITIGA > "Sandera".
--                KOTAK = lepaskan, SEGITIGA = bunuh.
--   Sandera    : otomatis menempel ke penyandera, tidak bisa bergerak.
-- Pesan lewat paket "J": "sandera 1|ok|gagal|tahan|lepas|bunuh|batal"

local N = Native
local JARAK_MAKS, JARAK_TERIMA = 3.0, 6.0
local TUNGGU_MS, PUTUS_MS = 3000, 4000
local LIB = "anim@gangops@hostage@"
local PISTOL = { "WEAPON_PISTOL", "WEAPON_PISTOL50", "WEAPON_REVOLVER", "WEAPON_APPISTOL",
                 "WEAPON_HEAVYPISTOL", "WEAPON_DOUBLEACTION", "WEAPON_COMBATPISTOL" }

SANDERA = {}
local peran, pasangan = nil, nil          -- nil | "minta" | "penyandera" | "sandera"; ID teman
local mintaAt, cekAt, tahanAt, terimaAt = 0, 0, 0, 0

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function me() return N.PLAYER_PED_ID() end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function lapor(s) native.notify(s) end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function tahan(c) return ya(N.IS_DISABLED_CONTROL_PRESSED(0, c)) end
local function kirim(isi, ke)
  ke = ke or pasangan
  if ke and ROLEPLAY and ROLEPLAY.kirimJob then ROLEPLAY.kirimJob("sandera " .. isi, ke) end
end

function SANDERA.jadiSandera() return peran == "sandera" end   -- sandera tidak bisa buka menu job
function SANDERA.sedang() return peran == "penyandera" or peran == "sandera" end

local function muat(dict)
  N.REQUEST_ANIM_DICT(dict)
  local t = GetGameTimer()
  while not ya(N.HAS_ANIM_DICT_LOADED(dict)) and GetGameTimer() - t < 2000 do Wait(0) end
  return ya(N.HAS_ANIM_DICT_LOADED(dict))
end

local function mainkan(ped, dict, anim, flag, lama)
  if muat(dict) then N.TASK_PLAY_ANIM(ped, dict, anim, 8.0, -8.0, lama or -1, flag, 0.0, false, false, false) end
end

-- ped pasangan, hanya kalau dia masih pemain terdekat
local function pedPasangan()
  if pasangan and ROLEPLAY.temanId() == pasangan then return ROLEPLAY.pedTeman() end
end

local function jarakKe(tp)
  local ax, ay, az = N.GET_ENTITY_COORDS(me(), true)
  local bx, by, bz = N.GET_ENTITY_COORDS(tp, true)
  return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2)
end

local function bebasBergerak(ped)
  return ya(N.IS_PED_ON_FOOT(ped)) and not ya(N.IS_PED_RAGDOLL(ped)) and not sekarat()
    and not (CARRY and CARRY.sedang and CARRY.sedang())
end

local function pistol()
  local ped = me()
  for _, w in ipairs(PISTOL) do
    local h = native.joaat(w)
    if ya(N.HAS_PED_GOT_WEAPON(ped, h, false)) and (N.GET_AMMO_IN_PED_WEAPON(ped, h) or 0) > 0 then return h end
  end
end

local function tempel(entitas, ke)
  N.ATTACH_ENTITY_TO_ENTITY(entitas, ke, 0, -0.24, 0.11, 0.0, 0.5, 0.5, 0.0, false, false, false, false, 2, false)
end

-- selesai di sisiku (tanpa mengirim apa pun)
local function selesai()
  local lama, tp = peran, pedPasangan()
  peran, pasangan = nil, nil
  if lama == "penyandera" then
    N.CLEAR_PED_SECONDARY_TASK(me())
    if tp then
      N.DETACH_ENTITY(tp, true, false)
      N.STOP_ANIM_TASK(tp, LIB, "victim_idle", 1.0)
    end
  elseif lama == "sandera" then
    N.DETACH_ENTITY(me(), true, false)
    N.CLEAR_PED_SECONDARY_TASK(me())
  end
end

---------------------------------------------------------------- aksi penyandera (dipanggil menu job)
function SANDERA.mulai()
  if peran then lapor("kamu sedang menyandera"); return end
  if not (JOB and JOB.mafia(JOB.jobku and JOB.jobku())) then lapor("khusus mafia"); return end
  local ped = me()
  if not bebasBergerak(ped) then lapor("tidak bisa menyandera sekarang"); return end
  local senjata = pistol()
  if not senjata then lapor("butuh pistol berpeluru"); return end
  local id, tp = ROLEPLAY.temanId(), ROLEPLAY.pedTeman()
  if not (id and tp) or jarakKe(tp) > JARAK_MAKS then lapor("tidak ada pemain di dekatmu"); return end
  N.SET_CURRENT_PED_WEAPON(ped, senjata, true)
  peran, pasangan, mintaAt = "minta", id, GetGameTimer()
  kirim("1")
end

function SANDERA.lepas()
  if peran ~= "penyandera" then lapor("kamu tidak sedang menyandera"); return end
  kirim("lepas"); kirim("lepas")                       -- dua kali: UDP bisa hilang
  selesai()
  mainkan(me(), "reaction@shove", "shove_var_a", 48, 1500)
end

function SANDERA.bunuh()
  if peran ~= "penyandera" then lapor("kamu tidak sedang menyandera"); return end
  if not pistol() then lapor("pelurumu habis"); return end
  local tp = pedPasangan()
  kirim("bunuh"); kirim("bunuh")
  selesai()
  mainkan(me(), LIB, "perp_fail", 48, 1500)
  if tp then
    local x, y, z = N.GET_ENTITY_COORDS(tp, true)
    N.SET_PED_SHOOTS_AT_COORD(me(), x, y, z + 0.6, true)
  end
end

---------------------------------------------------------------- pesan dari teman
PESAN_EKSTRA = PESAN_EKSTRA or {}
PESAN_EKSTRA.sandera = function(t, dari)
  local isi = t[2]
  if isi == "1" then
    local ped, tp = me(), ROLEPLAY.pedTeman()
    if peran or not aktif() or ROLEPLAY.temanId() ~= dari or not tp or jarakKe(tp) > JARAK_TERIMA
       or not bebasBergerak(ped) then
      kirim("gagal", dari)
      return
    end
    peran, pasangan, cekAt, terimaAt = "sandera", dari, 0, GetGameTimer()
    kirim("ok")
    lapor("kamu disandera")
    return
  end
  if isi == "ok" and not (peran == "minta" or peran == "penyandera") then kirim("batal", dari); return end
  if dari ~= pasangan then return end                  -- hanya pasanganku yang didengar
  if isi == "ok" and peran == "minta" then
    peran, cekAt, tahanAt = "penyandera", 0, 0
    lapor("sandera ditahan\nKOTAK lepas, SEGITIGA bunuh")
  elseif isi == "gagal" and peran == "minta" then
    selesai(); lapor("pemain itu tidak bisa disandera sekarang")
  elseif isi == "tahan" and peran == "sandera" then
    terimaAt = GetGameTimer()
  elseif isi == "lepas" and peran == "sandera" then
    selesai(); mainkan(me(), "reaction@shove", "shoved_back", 0, 1000); lapor("kamu dilepaskan")
  elseif isi == "bunuh" and peran == "sandera" then
    selesai(); N.SET_ENTITY_HEALTH(me(), 0)            -- kematian.lua: masuk sekarat
  elseif isi == "batal" then
    selesai()
  end
end

---------------------------------------------------------------- loop
local function teks(str)
  N.SET_TEXT_FONT(4); N.SET_TEXT_SCALE(0.42, 0.42); N.SET_TEXT_COLOUR(255, 255, 255, 255)
  N.SET_TEXT_CENTRE(true); N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(0.5, 0.9)
end

-- selama menyandera / disandera, anggap "ada menu terbuka": inventory, gendong, dan aksi D-pad ikut tertahan
local terpasang = false
local function pasangKait()
  if terpasang or not (CARRY and JOB) then return end
  terpasang = true
  local menuJob, digendong, gendong = JOB.menuTerbuka, CARRY.temanDigendong, CARRY.sedang
  local menuGendong = CARRY.menuTerbuka
  JOB.menuTerbuka = function() return SANDERA.sedang() or menuJob() end
  CARRY.menuTerbuka = function() return peran == "sandera" or menuGendong() end
  -- dibaca roleplay.lua: posisi ped sandera diatur script ini, dan pemain terdekat tidak berpindah
  CARRY.temanDigendong = function() return peran == "penyandera" or digendong() end
  CARRY.sedang = function() return SANDERA.sedang() or gendong() end
end

local function jalankan(now)
  local ped, tp = me(), pedPasangan()
  if peran == "minta" then
    if now - mintaAt > TUNGGU_MS then selesai(); lapor("gagal menyandera\nteman tidak membalas") end
    return
  end
  if not tp or sekarat() or ya(N.IS_PED_RAGDOLL(ped)) or ya(N.IS_PED_IN_ANY_VEHICLE(ped, false))
     or (peran == "sandera" and now - terimaAt > PUTUS_MS) then
    kirim("batal"); selesai(); return
  end
  if peran == "penyandera" then
    for _, c in ipairs({ 21, 22, 23, 24, 25, 37, 47, 58, 140, 141, 142, 257, 263, 264 }) do
      N.DISABLE_CONTROL_ACTION(0, c, true)
    end
    N.DISABLE_PLAYER_FIRING(N.PLAYER_ID(), true)
    teks("KOTAK: lepaskan     SEGITIGA: bunuh")
    if not tahan(205) then                             -- L1 + SEGITIGA tetap menu job
      if tekan(203) then SANDERA.lepas(); return
      elseif tekan(204) then SANDERA.bunuh(); return end
    end
    if now - tahanAt >= 1000 then tahanAt = now; kirim("tahan") end
  else
    N.DISABLE_ALL_CONTROL_ACTIONS(0)                   -- hanya bisa menoleh
    N.ENABLE_CONTROL_ACTION(0, 1, true)
    N.ENABLE_CONTROL_ACTION(0, 2, true)
  end
  if now - cekAt >= 400 then
    cekAt = now
    local korban = peran == "penyandera" and tp or ped
    local pelaku = peran == "penyandera" and ped or tp
    if not ya(N.IS_ENTITY_ATTACHED_TO_ENTITY(korban, pelaku)) then tempel(korban, pelaku) end
    if not ya(N.IS_ENTITY_PLAYING_ANIM(korban, LIB, "victim_idle", 3)) then mainkan(korban, LIB, "victim_idle", 49) end
    if peran == "penyandera" and not ya(N.IS_ENTITY_PLAYING_ANIM(ped, LIB, "perp_idle", 3)) then
      mainkan(ped, LIB, "perp_idle", 49)
    end
  end
end

CreateThread(function()
  while true do
    pasangKait()
    if aktif() then
      if peran then jalankan(GetGameTimer()) end
    elseif peran then
      selesai()
    end
    Wait(0)
  end
end)
