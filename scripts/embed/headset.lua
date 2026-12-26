-- headset.lua: selama Roleplay wajib memakai headset di controller. Tidak tercolok = layar hitam + kontrol mati.
local N = Native
local WAJIB_HEADSET = true     -- false = matikan aturan ini

local function teks(str, y, skala)
  N.SET_TEXT_FONT(4); N.SET_TEXT_SCALE(skala, skala); N.SET_TEXT_COLOUR(255, 255, 255, 255)
  N.SET_TEXT_CENTRE(true)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(0.5, y)
end

CreateThread(function()
  local tanpaSejak = nil
  while true do
    if WAJIB_HEADSET and ROLEPLAY and ROLEPLAY.aktif() and native.headset() == false then
      local now = GetGameTimer()
      tanpaSejak = tanpaSejak or now
      if now - tanpaSejak >= 1000 then          -- jeda 1 detik supaya tidak berkedip
        N.DISABLE_ALL_CONTROL_ACTIONS(0)
        N.HIDE_HUD_AND_RADAR_THIS_FRAME()
        N.SET_SCRIPT_GFX_DRAW_ORDER(7)
        N.DRAW_RECT(0.5, 0.5, 1.0, 1.0, 0, 0, 0, 255)
        teks("PASANG HEADSET TERLEBIH DAHULU", 0.44, 0.9)
        teks("Colokkan headset ke controller untuk melanjutkan", 0.53, 0.45)
      end
    else
      tanpaSejak = nil
    end
    Wait(0)
  end
end)
