-- tenang.lua: selama mode Roleplay aktif, bintang polisi bawaan GTA dimatikan (menembak tidak membuat wanted level,
-- polisi NPC tidak mengejar, dispatch mati), radio kendaraan dan tombol sembunyi (R1) dimatikan. Keluar roleplay: semua dikembalikan.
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
  N.REMOVE_WEAPON_FROM_PED(ped, parasut)                   -- tanpa cek dulu: gadget tidak selalu terbaca HAS_PED_GOT_WEAPON
  N.DISABLE_CONTROL_ACTION(0, 144, true)                   -- 144 = buka parasut
  N.DISABLE_CONTROL_ACTION(0, 145, true)                   -- 145 = lepas parasut
  -- parasut cadangan / terlanjur terjun payung: batalkan, jadi jatuh biasa
  if ya(N.IS_PED_IN_PARACHUTE_FREE_FALL(ped)) or (math.tointeger(N.GET_PED_PARACHUTE_STATE(ped)) or -1) > 0 then
    N.CLEAR_PED_TASKS_IMMEDIATELY(ped)
  end
  N.REMOVE_ALL_PICKUPS_OF_TYPE(native.joaat("PICKUP_PARACHUTE"))
end

-- item lantai bawaan GTA (senjata, uang, amunisi, darah, armor, jerigen, dll.): pickup dihapus, tidak bisa dipungut.
-- Senjata, uang, dan armor dari plugin (inventory, job, menu admin) tidak memakai pickup, jadi tidak tersentuh.
local PICKUP_LANTAI = {
  "PICKUP_ARMOUR_STANDARD", "PICKUP_HEALTH_STANDARD", "PICKUP_HEALTH_SNACK", "PICKUP_PORTABLE_PACKAGE",
  "PICKUP_MONEY_CASE", "PICKUP_MONEY_DEP_BAG", "PICKUP_MONEY_MED_BAG", "PICKUP_MONEY_PAPER_BAG", "PICKUP_MONEY_PURSE",
  "PICKUP_MONEY_SECURITY_CASE", "PICKUP_MONEY_VARIABLE", "PICKUP_MONEY_WALLET",
  "PICKUP_AMMO_BULLET_MP", "PICKUP_AMMO_MISSILE_MP", "PICKUP_AMMO_GRENADELAUNCHER", "PICKUP_AMMO_GRENADELAUNCHER_MP",
  "PICKUP_VEHICLE_ARMOUR_STANDARD", "PICKUP_VEHICLE_HEALTH_STANDARD", "PICKUP_VEHICLE_MONEY_VARIABLE",
  "PICKUP_VEHICLE_WEAPON_PISTOL", "PICKUP_VEHICLE_WEAPON_COMBATPISTOL", "PICKUP_VEHICLE_WEAPON_APPISTOL",
  "PICKUP_VEHICLE_WEAPON_PISTOL50", "PICKUP_VEHICLE_WEAPON_MICROSMG", "PICKUP_VEHICLE_WEAPON_SMG",
  "PICKUP_VEHICLE_WEAPON_SAWNOFF", "PICKUP_VEHICLE_WEAPON_GRENADE", "PICKUP_VEHICLE_WEAPON_SMOKEGRENADE",
  "PICKUP_VEHICLE_WEAPON_STICKYBOMB", "PICKUP_VEHICLE_WEAPON_MOLOTOV",
}
for nama in ([[PISTOL COMBATPISTOL APPISTOL PISTOL50 SNSPISTOL HEAVYPISTOL VINTAGEPISTOL MARKSMANPISTOL REVOLVER FLAREGUN
  STUNGUN MICROSMG SMG ASSAULTSMG COMBATPDW MACHINEPISTOL MINISMG MG COMBATMG GUSENBERG ASSAULTRIFLE CARBINERIFLE
  ADVANCEDRIFLE SPECIALCARBINE BULLPUPRIFLE COMPACTRIFLE PUMPSHOTGUN SAWNOFFSHOTGUN ASSAULTSHOTGUN BULLPUPSHOTGUN
  HEAVYSHOTGUN DBSHOTGUN AUTOSHOTGUN MUSKET SNIPERRIFLE HEAVYSNIPER MARKSMANRIFLE GRENADELAUNCHER RPG MINIGUN
  FIREWORK RAILGUN HOMINGLAUNCHER COMPACTLAUNCHER GRENADE SMOKEGRENADE STICKYBOMB MOLOTOV PROXMINE PIPEBOMB
  PETROLCAN KNIFE NIGHTSTICK HAMMER BAT GOLFCLUB CROWBAR BOTTLE DAGGER HATCHET KNUCKLE MACHETE FLASHLIGHT
  SWITCHBLADE BATTLEAXE POOLCUE WRENCH]]):gmatch("%S+") do
  PICKUP_LANTAI[#PICKUP_LANTAI + 1] = "PICKUP_WEAPON_" .. nama
end
local PROP_LANTAI = { "prop_armour_pickup", "prop_bodyarmour_02", "prop_bodyarmour_03", "prop_bodyarmour_04",
  "prop_bodyarmour_05", "prop_bodyarmour_06", "w_am_jerrycan" }
local bufProp, cekItem, itemMati = nil, -100000, false

local function aturIzinPickup(pid, boleh)
  for _, nama in ipairs(PICKUP_LANTAI) do N.SET_PLAYER_PERMITTED_TO_COLLECT_PICKUPS_OF_TYPE(pid, native.joaat(nama), boleh) end
  for _, nama in ipairs(PROP_LANTAI) do N.SET_LOCAL_PLAYER_PERMITTED_TO_COLLECT_PICKUPS_WITH_MODEL(native.joaat(nama), boleh) end
end

local function matikanItemLantai(pid)
  local ped = N.PLAYER_PED_ID()
  local jerigen = native.joaat("WEAPON_PETROLCAN")
  if ya(N.HAS_PED_GOT_WEAPON(ped, jerigen, false)) then N.REMOVE_WEAPON_FROM_PED(ped, jerigen) end

  local now = GetGameTimer()
  if now - cekItem < 500 then return end
  cekItem = now

  if not itemMati then                       -- cukup sekali: sembunyikan prop bawaan map di seluruh peta
    itemMati = true
    for _, nama in ipairs(PROP_LANTAI) do N.CREATE_MODEL_HIDE(0.0, 0.0, 0.0, 10000.0, native.joaat(nama), true) end
  end
  aturIzinPickup(pid, false)
  for _, nama in ipairs(PICKUP_LANTAI) do N.REMOVE_ALL_PICKUPS_OF_TYPE(native.joaat(nama)) end

  -- sisa objek di dekat pemain (mis. pickup yang dijatuhkan NPC) dihapus satu per model tiap putaran
  bufProp = bufProp or native.alloc(4)
  local x, y, z = N.GET_ENTITY_COORDS(ped, true)
  for _, nama in ipairs(PROP_LANTAI) do
    local o = N.GET_CLOSEST_OBJECT_OF_TYPE(x, y, z, 60.0, native.joaat(nama), false, false, false)
    if o and o ~= 0 and ya(N.DOES_ENTITY_EXIST(o)) and not ya(N.IS_ENTITY_ATTACHED(o)) then
      N.SET_ENTITY_AS_MISSION_ENTITY(o, true, true)
      native.poke(bufProp, "i32", o)
      N.DELETE_OBJECT(bufProp)
    end
  end
end

local function pulihkanItemLantai(pid)
  if not itemMati then return end
  itemMati = false
  for _, nama in ipairs(PROP_LANTAI) do N.REMOVE_MODEL_HIDE(0.0, 0.0, 0.0, 10000.0, native.joaat(nama), false) end
  aturIzinPickup(pid, true)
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
      matikanItemLantai(pid)
      N.DISABLE_CONTROL_ACTION(0, 44, true)                 -- 44 = sembunyi / berlindung (R1) bawaan GTA; tombol R1 lain tetap jalan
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
      pulihkanItemLantai(pid)
    end
    Wait(0)
  end
end)
