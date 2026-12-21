-- suara_bawaan.lua: mematikan suara bawaan karakter pemain GTA (erangan / teriak kesakitan, "hey", batuk, napas, dialog
-- ambient) selama mode Roleplay, supaya yang terdengar hanya voice chat pemain. Berlaku untuk pedku sendiri DAN ped
-- tiruan pemain lain di layarku. Native ini hilang sendiri kalau model ped diganti / respawn, jadi dipasang ulang berkala.

local N = Native

local CEK_MS = 250

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end

local function matikan(ped)
  N.DISABLE_PED_PAIN_AUDIO(ped, true)                    -- erangan, teriak, batuk saat kena damage / jatuh
  N.STOP_PED_SPEAKING(ped, true)                         -- ped tidak boleh bicara sama sekali
  if ya(N.IS_AMBIENT_SPEECH_PLAYING(ped)) then N.STOP_CURRENT_PLAYING_AMBIENT_SPEECH(ped) end
end

CreateThread(function()
  while true do
    if ROLEPLAY ~= nil and ROLEPLAY.aktif() then
      matikan(N.PLAYER_PED_ID())
      local semua = ROLEPLAY.semua and ROLEPLAY.semua() or nil
      if semua then
        for _, P in pairs(semua) do
          if ada(P.ped) then matikan(P.ped) end
        end
      end
    end
    Wait(CEK_MS)
  end
end)
