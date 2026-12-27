-- headset.lua: selama Roleplay wajib memakai headset / mic di controller. Belum tercolok = kamera di atas awan
-- (seperti pilih spawn), layar digelapkan, kontrol mati, dan ada tulisan info.
local N = Native
local WAJIB_HEADSET = true     -- false = matikan aturan ini
local GELAP = 150              -- 0 = pemandangan awan terang, 255 = hitam penuh

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end

local function teks(str, y, skala)
  N.SET_TEXT_FONT(4); N.SET_TEXT_SCALE(skala, skala); N.SET_TEXT_COLOUR(255, 255, 255, 255)
  N.SET_TEXT_CENTRE(true)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(0.5, y)
end

local cam, beku = nil, nil

-- kamera langit sendiri. Saat pilih spawn / menu skin sudah ada kameranya, jadi tidak dibuat (cukup ditutupi).
local function naikKeLangit()
  if cam or SPAWN_PILIH.jalan or ROLEPLAY.menuSkin then return end
  local ped = N.PLAYER_PED_ID()
  local x, y, z = N.GET_ENTITY_COORDS(ped, true)
  cam = N.CREATE_CAM_WITH_PARAMS("DEFAULT_SCRIPTED_CAMERA", x, y, z + 1500.0, -85.0, 0.0, 0.0, 100.0, false, 0)
  N.SET_CAM_ACTIVE(cam, true)
  N.RENDER_SCRIPT_CAMS(true, false, 1, true, true)
  beku = ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) and N.GET_VEHICLE_PED_IS_IN(ped, false) or ped
  N.FREEZE_ENTITY_POSITION(beku, true)
end

local function turun()
  if not cam then return end
  N.RENDER_SCRIPT_CAMS(false, false, 0, true, true)
  N.SET_CAM_ACTIVE(cam, false)
  N.DESTROY_CAM(cam, true)
  if beku and ya(N.DOES_ENTITY_EXIST(beku)) then N.FREEZE_ENTITY_POSITION(beku, false) end
  cam, beku = nil, nil
end

CreateThread(function()
  local tanpaSejak = nil
  while true do
    local kurang = false
    if WAJIB_HEADSET and ROLEPLAY and ROLEPLAY.aktif() and native.headset() == false then
      local now = GetGameTimer()
      tanpaSejak = tanpaSejak or now
      kurang = now - tanpaSejak >= 1000          -- jeda 1 detik supaya tidak berkedip
    else
      tanpaSejak = nil
    end
    if ROLEPLAY then ROLEPLAY.tanpaHeadset = kurang end   -- dibaca menu spawn / skin supaya tidak bisa dioperasikan
    if kurang then
      naikKeLangit()
      N.DISABLE_ALL_CONTROL_ACTIONS(0)
      N.HIDE_HUD_AND_RADAR_THIS_FRAME()
      N.SET_SCRIPT_GFX_DRAW_ORDER(7)
      N.DRAW_RECT(0.5, 0.5, 1.0, 1.0, 0, 0, 0, GELAP)
      teks("SAMBUNGKAN HEADSET ATAU MIC", 0.43, 0.9)
      teks("Colokkan headset / mic ke controller untuk melanjutkan", 0.53, 0.45)
    else
      turun()
    end
    Wait(0)
  end
end)
