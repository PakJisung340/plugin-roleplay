-- tenang.lua: selama mode Roleplay aktif, bintang polisi bawaan GTA dimatikan (menembak tidak membuat wanted level,
-- polisi NPC tidak mengejar, dispatch mati) dan radio kendaraan dimatikan. Keluar roleplay: semua dikembalikan.
-- Penegakan hukum di server dilakukan pemain lewat job Polisi (job.lua), bukan polisi NPC.

local N = Native
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end

local function matikanBintang(pid)
  N.SET_MAX_WANTED_LEVEL(0)
  if (N.GET_PLAYER_WANTED_LEVEL(pid) or 0) > 0 then
    N.SET_PLAYER_WANTED_LEVEL(pid, 0, false)
    N.SET_PLAYER_WANTED_LEVEL_NOW(pid, false)
    N.CLEAR_PLAYER_WANTED_LEVEL(pid)
  end
  N.SET_POLICE_IGNORE_PLAYER(pid, true)
end

local function matikanDispatch(pid)
  N.SET_CREATE_RANDOM_COPS(false)
  N.SET_DISPATCH_COPS_FOR_PLAYER(pid, false)
  for i = 1, 15 do N.ENABLE_DISPATCH_SERVICE(i, false) end
end

local function matikanRadio()
  N.SET_FRONTEND_RADIO_ACTIVE(false)
  local ped = N.PLAYER_PED_ID()
  if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then
    N.SET_VEHICLE_RADIO_ENABLED(N.GET_VEHICLE_PED_IS_IN(ped, false), false)
    N.SET_RADIO_TO_STATION_NAME("OFF")
  end
end

-- parasut bawaan GTA: dicabut terus, dan tidak diberikan otomatis saat naik pesawat / helikopter
local function matikanParasut(pid)
  local ped = N.PLAYER_PED_ID()
  N.SET_AUTO_GIVE_PARACHUTE_WHEN_ENTER_PLANE(pid, false)
  local parasut = native.joaat("GADGET_PARACHUTE")
  if ya(N.HAS_PED_GOT_WEAPON(ped, parasut, false)) then N.REMOVE_WEAPON_FROM_PED(ped, parasut) end
  N.REMOVE_ALL_PICKUPS_OF_TYPE(native.joaat("PICKUP_PARACHUTE"))
end

-- jerigen bawaan GTA: pickup-nya dihapus dan tidak bisa dibawa (bensin plugin tidak memakai jerigen)
local function matikanJerigen()
  local ped = N.PLAYER_PED_ID()
  local jerigen = native.joaat("WEAPON_PETROLCAN")
  N.REMOVE_ALL_PICKUPS_OF_TYPE(native.joaat("PICKUP_WEAPON_PETROLCAN"))
  if ya(N.HAS_PED_GOT_WEAPON(ped, jerigen, false)) then N.REMOVE_WEAPON_FROM_PED(ped, jerigen) end
end

CreateThread(function()
  local dulu = false
  local lambat = 0
  while true do
    if aktif() then
      dulu = true
      local pid = N.PLAYER_ID()
      matikanBintang(pid)                                   -- tiap frame: bintang tidak sempat muncul saat menembak
      matikanRadio()
      matikanParasut(pid)
      N.DISABLE_PLAYER_VEHICLE_REWARDS(pid)                 -- tanpa ini naik mobil polisi dapat shotgun gratis (per frame)
      matikanJerigen()
      local now = GetGameTimer()
      if now - lambat >= 1000 then
        lambat = now
        matikanDispatch(pid)
      end
    elseif dulu then
      dulu = false
      local pid = N.PLAYER_ID()
      N.SET_MAX_WANTED_LEVEL(5)
      N.SET_POLICE_IGNORE_PLAYER(pid, false)
      N.SET_CREATE_RANDOM_COPS(true)
      N.SET_DISPATCH_COPS_FOR_PLAYER(pid, true)
      for i = 1, 15 do N.ENABLE_DISPATCH_SERVICE(i, true) end
      N.SET_FRONTEND_RADIO_ACTIVE(true)
      N.SET_AUTO_GIVE_PARACHUTE_WHEN_ENTER_PLANE(pid, true)
    end
    Wait(0)
  end
end)
