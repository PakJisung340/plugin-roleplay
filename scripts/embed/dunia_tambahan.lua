-- dunia_tambahan.lua: port cl_helm.lua dan bagian cl_traficc.lua yang belum ada di plugin. Aktif selama mode Roleplay.
-- Kepadatan NPC / lalu lintas sudah diatur roleplay.lua, dispatch sudah dimatikan tenang.lua: tidak diulang di sini.
-- Berjalan di tiap PS4 untuk pedmu sendiri DAN ped pemain lain, jadi tampilannya sama di semua layar.

local N = Native

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end

local function aturPed(ped)
  N.SET_PED_CONFIG_FLAG(ped, 35, false)            -- helm tidak dipakai otomatis (cl_helm.lua)
  N.SET_PED_DROPS_WEAPONS_WHEN_DEAD(ped, false)    -- senjata tidak jatuh saat mati (cl_traficc.lua)
end

-- pintu kendaraan: status kunci 7 dibuat terkunci, sopir tidak bisa diseret keluar (cl_traficc.lua)
local function aturPintu(ped)
  local v = N.GET_VEHICLE_PED_IS_TRYING_TO_ENTER(ped)
  if not ada(v) then return end
  if N.GET_VEHICLE_DOOR_LOCK_STATUS(v) == 7 then N.SET_VEHICLE_DOORS_LOCKED(v, 2) end
  local sopir = N.GET_PED_IN_VEHICLE_SEAT(v, -1)
  if ada(sopir) then N.SET_PED_CAN_BE_DRAGGED_OUT(sopir, false) end
end

CreateThread(function()
  local berikut = 0
  while true do
    if ROLEPLAY and ROLEPLAY.aktif and ROLEPLAY.aktif() then
      local ped = N.PLAYER_PED_ID()
      pcall(aturPintu, ped)
      if GetGameTimer() >= berikut then
        berikut = GetGameTimer() + 500
        N.SET_PED_CONFIG_FLAG(ped, 184, true)        -- tidak pindah sendiri ke kursi sopir (cl_helm.lua)
        pcall(aturPed, ped)
        for _, P in pairs((ROLEPLAY.semua and ROLEPLAY.semua()) or {}) do
          if ada(P.ped) then pcall(aturPed, P.ped) end
        end
      end
      Wait(0)
    else
      Wait(500)
    end
  end
end)
