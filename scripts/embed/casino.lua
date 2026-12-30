-- casino.lua: Diamond Casino & Resort (DLC Diamond Casino). IPL dimuat saat dekat; masuk / keluar lewat D-pad KANAN.

local N = Native

-- false = tidak memanggil ON_ENTER_MP (uji crash saat mendekat)
local PAKAI_MP = false

local IPL = {
  "vw_casino_main", "vw_casino_garage", "vw_casino_carpark", "vw_casino_penthouse",
  "hei_dlc_windows_casino", "hei_dlc_windows_casino_lod", "hei_dlc_casino_aircon", "hei_dlc_casino_door",
  "vw_dlc_casino_door", "vw_dlc_casino_door_lod",
  "vw_ch3_additions", "vw_ch3_additions_long_0", "vw_ch3_additions_strm_0",
  "vw_casino_billboard", "vw_casino_billboard_lod",
}

local LUAR  = { x = 924.0,  y = 47.0,  z = 81.1 }    -- pintu depan casino
local DALAM = { x = 1089.6, y = 206.0, z = -49.0 }   -- lobi interior

local dimuat, sibuk = false, false

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function jarak(x, y, z, p) return math.sqrt((x - p.x) ^ 2 + (y - p.y) ^ 2 + (z - p.z) ^ 2) end

local function muat()
  if dimuat then return end
  dimuat = true                      -- ditandai dulu: thread lain tidak memuat dobel
  log("casino: memuat peta online + IPL")
  if PAKAI_MP then pcall(N.ON_ENTER_MP) end
  log("casino: tahap peta MP lewat, ON_ENTER_MP = " .. tostring(PAKAI_MP))
  Wait(1500)
  for _, nama in ipairs(IPL) do
    log("casino: REQUEST_IPL " .. nama)
    N.REQUEST_IPL(nama)
    Wait(100)
  end
  log("casino: semua IPL selesai diminta")
end

local function pindah(p)
  local ped = N.PLAYER_PED_ID()
  N.DO_SCREEN_FADE_OUT(400); Wait(450)
  muat()
  N.FREEZE_ENTITY_POSITION(ped, true)
  N.REQUEST_COLLISION_AT_COORD(p.x, p.y, p.z)
  N.SET_ENTITY_COORDS(ped, p.x, p.y, p.z, false, false, false, false)
  local id = N.GET_INTERIOR_AT_COORDS(p.x, p.y, p.z)
  if id and id ~= 0 then N.REFRESH_INTERIOR(id) end
  Wait(1200)
  N.FREEZE_ENTITY_POSITION(ped, false)
  N.DO_SCREEN_FADE_IN(400)
end

local function bantuan(s)
  N.BEGIN_TEXT_COMMAND_DISPLAY_HELP("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(s)
  N.END_TEXT_COMMAND_DISPLAY_HELP(0, false, false, -1)
end

CreateThread(function()
  while true do
    local tunggu = 500
    if not sibuk and ROLEPLAY and ROLEPLAY.aktif and ROLEPLAY.aktif() then
      local ped = N.PLAYER_PED_ID()
      local x, y, z = N.GET_ENTITY_COORDS(ped, true)
      local jl, jd = jarak(x, y, z, LUAR), jarak(x, y, z, DALAM)
      -- jd < 200: juga untuk pemain yang masuk server lagi saat posisinya di dalam casino
      if jl < 400.0 or jd < 200.0 then muat() end
      local titik, tujuan, teks
      if jl < 30.0 then titik, tujuan, teks = LUAR, DALAM, "D-pad KANAN: masuk casino"
      elseif jd < 30.0 then titik, tujuan, teks = DALAM, LUAR, "D-pad KANAN: keluar casino" end
      if titik then
        tunggu = 0
        N.DRAW_MARKER(1, titik.x, titik.y, titik.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.6, 1.6, 0.8, 200, 160, 40, 110,
          false, false, 2, false, nil, nil, false)
        if jarak(x, y, z, titik) < 2.0 and not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then
          bantuan(teks)
          if ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, 175)) or ya(N.IS_CONTROL_JUST_PRESSED(0, 175)) then
            sibuk = true
            CreateThread(function()
              local ok, e = pcall(pindah, tujuan)
              if not ok then log("casino: galat " .. tostring(e)); N.DO_SCREEN_FADE_IN(200) end
              sibuk = false
            end)
          end
        end
      end
    end
    Wait(tunggu)
  end
end)
