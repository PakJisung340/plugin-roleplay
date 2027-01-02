-- senjata_punggung.lua: senjata yang dibawa tapi tidak sedang dipegang ditempel di punggung (port dari recoilku.lua).
-- Objeknya lokal (tidak disinkronkan): hanya terlihat di layar pemilik senjata.
local N = Native
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end
local TULANG = 24818   -- SKEL_Spine3

-- { senjata, model, x, y, z, rx, ry, rz }
local DAFTAR = {
  { "WEAPON_KNIFE", "prop_w_me_knife_01", -0.22, -0.11, -0.13, 0.0, 0.0, 0.0 },
  { "WEAPON_DAGGER", "prop_w_me_dagger", -0.21, -0.11, -0.13, 0.0, 0.0, 0.0 },
  { "WEAPON_SWITCHBLADE", "w_me_switchblade", -0.24, -0.11, -0.13, 0.0, 0.0, 0.0 },
  { "WEAPON_CROWBAR", "w_me_crowbar", -0.24, -0.2, -0.11, 0.0, 20.0, 0.0 },
  { "WEAPON_WRENCH", "w_me_wrench", -0.24, -0.2, -0.13, 0.0, 20.0, 0.0 },
  { "WEAPON_GOLFCLUB", "prop_golf_iron_01", -0.24, -0.2, -0.09, 0.0, 200.0, 0.0 },
  { "WEAPON_NIGHTSTICK", "w_me_nightstick", -0.15, 0.1, 0.17, -100.0, -100.0, 10.0 },
  { "WEAPON_MOLOTOV", "w_ex_molotov", -0.3, 0.1, 0.17, 0.0, 90.0, 0.0 },
  { "WEAPON_FLASHLIGHT", "w_me_flashlight", -0.2, 0.14, 0.12, 0.0, -90.0, 0.0 },
  { "WEAPON_FLARE", "w_am_flare", -0.33, 0.14, 0.12, 0.0, 90.0, 0.0 },
  { "WEAPON_HAMMER", "prop_tool_hammer", -0.35, 0.0, 0.16, -100.0, 100.0, 10.0 },
  { "WEAPON_STONE_HATCHET", "w_me_stonehatchet", -0.1, -0.15, -0.0, 0.0, 90.0, 0.0 },
  { "WEAPON_HATCHET", "prop_w_me_hatchet", -0.1, -0.15, -0.0, 0.0, 90.0, 0.0 },
  { "WEAPON_BATTLEAXE", "w_me_battleaxe", -0.1, -0.15, -0.0, 0.0, 90.0, 0.0 },
  { "WEAPON_BAT", "w_me_bat", 0.3, -0.15, -0.2, 0.0, -50.0, 0.0 },
  { "WEAPON_FIREWORK", "w_lr_firework", 0.2, -0.15, -0.2, 0.0, 50.0, 0.0 },
  { "WEAPON_POOLCUE", "w_me_poolcue", 0.25, -0.13, 0.2, -150.0, -100.0, -70.0 },
  { "WEAPON_MACHETE", "prop_ld_w_me_machette", -0.17, -0.02, 0.17, -100.0, -100.0, 10.0 },
  { "WEAPON_PISTOL", "w_pi_pistol", -0.29, 0.02, -0.2, 90.0, -170.0, 0.0 },
  { "WEAPON_APPISTOL", "w_pi_appistol", -0.29, 0.02, -0.2, 90.0, -170.0, 0.0 },
  { "WEAPON_PISTOL50", "w_pi_pistol50", -0.2, -0.1, -0.03, 180.0, 160.0, 0.0 },
  { "WEAPON_VINTAGEPISTOL", "w_pi_vintage_pistol", -0.2, -0.1, -0.03, 180.0, 160.0, 0.0 },
  { "WEAPON_HEAVYPISTOL", "w_pi_heavypistol", -0.29, 0.02, -0.2, 90.0, -170.0, 0.0 },
  { "WEAPON_SNSPISTOL", "w_pi_sns_pistol", -0.2, -0.1, -0.03, 180.0, 160.0, 0.0 },
  { "WEAPON_FLAREGUN", "w_pi_flaregun", -0.2, -0.1, -0.03, 180.0, 160.0, 0.0 },
  { "WEAPON_REVOLVER", "w_pi_revolver", -0.2, -0.1, -0.03, 180.0, 160.0, 0.0 },
  { "WEAPON_STUNGUN", "w_pi_stungun", -0.25, 0.04, -0.2, 90.0, -170.0, 0.0 },
  { "WEAPON_COMBATPISTOL", "w_pi_combatpistol", -0.25, 0.04, -0.2, 90.0, -170.0, 0.0 },
  { "WEAPON_MACHINEPISTOL", "w_sb_compactsmg", 0.05, -0.2, -0.0, 0.0, 180.0, 0.0 },
  { "WEAPON_MINISMG", "w_sb_minismg", 0.05, -0.2, -0.0, 0.0, 180.0, 0.0 },
  { "WEAPON_MICROSMG", "w_sb_microsmg_luxe", 0.0, -0.2, -0.0, 0.0, 180.0, 0.0 },
  { "WEAPON_SMG", "w_sb_smg", 0.1, -0.2, -0.15, 90.0, 180.0, 0.0 },
  { "WEAPON_HEAVYSNIPER", "w_sr_heavysniper", 0.2, -0.2, 0.15, 90.0, 180.0, 0.0 },
  { "WEAPON_ASSAULTRIFLE", "w_ar_assaultrifle", 0.15, -0.2, -0.15, 90.0, 180.0, 0.0 },
  { "WEAPON_COMPACTRIFLE", "w_ar_assaultrifle_smg", 0.15, -0.2, -0.15, 90.0, 180.0, 0.0 },
  { "WEAPON_CARBINERIFLE", "w_ar_carbinerifle", 0.15, -0.2, -0.15, 90.0, 180.0, 0.0 },
  { "WEAPON_SPECIALCARBINE", "w_ar_specialcarbine", 0.08, -0.2, -0.15, 90.0, 180.0, 0.0 },
  { "WEAPON_PUMPSHOTGUN", "w_sg_pumpshotgun", -0.25, -0.11, -0.21, 90.0, -170.0, 0.0 },
  { "WEAPON_MUSKET", "w_ar_musket", 0.2, -0.2, 0.15, 90.0, 180.0, 0.0 },
}

local tempel, pedLama = {}, nil
local buf = native.alloc(4)

local function lepas(nama)
  local o = tempel[nama]
  if o and ada(o) then
    N.SET_ENTITY_AS_MISSION_ENTITY(o, true, true)
    native.poke(buf, "i32", o)
    N.DELETE_OBJECT(buf)
  end
  tempel[nama] = nil
end

local function lepasSemua() for nama in pairs(tempel) do lepas(nama) end end

local function pasang(ped, d)
  local model = native.joaat(d[2])
  if not ya(N.IS_MODEL_VALID(model)) then return end
  N.REQUEST_MODEL(model)
  local t = GetGameTimer()
  while not ya(N.HAS_MODEL_LOADED(model)) and GetGameTimer() - t < 1000 do Wait(0) end
  if not ya(N.HAS_MODEL_LOADED(model)) then return end
  local x, y, z = N.GET_ENTITY_COORDS(ped, true)
  local o = N.CREATE_OBJECT(model, x, y, z, false, false, false)
  N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
  if not ada(o) then return end
  N.ATTACH_ENTITY_TO_ENTITY(o, ped, N.GET_PED_BONE_INDEX(ped, TULANG), d[3], d[4], d[5], d[6], d[7], d[8],
    true, true, false, false, 2, true)
  tempel[d[1]] = o
end

CreateThread(function()
  while true do
    local ok, err = pcall(function()
      if not (ROLEPLAY and ROLEPLAY.aktif()) then lepasSemua(); return end
      local ped = N.PLAYER_PED_ID()
      if ped ~= pedLama then lepasSemua(); pedLama = ped end      -- respawn / ganti skin
      local dipegang = N.GET_SELECTED_PED_WEAPON(ped) & 0xFFFFFFFF
      for _, d in ipairs(DAFTAR) do
        local h = native.joaat(d[1])
        local perlu = ya(N.HAS_PED_GOT_WEAPON(ped, h, false)) and dipegang ~= (h & 0xFFFFFFFF)
        if not perlu then lepas(d[1])
        elseif not (tempel[d[1]] and ada(tempel[d[1]])) then pasang(ped, d) end
      end
    end)
    if not ok then log("senjata punggung: " .. tostring(err)) end
    Wait(500)
  end
end)
