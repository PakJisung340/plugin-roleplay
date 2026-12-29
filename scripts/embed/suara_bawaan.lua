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

---------------------------------------------------------------- bar jarak suara (D-pad bawah: 1 -> 2 -> 3 -> 1)
local JARAK = { 5.0, 15.0, 30.0 }   -- meter untuk bar 1, 2, 3
local TOMBOL_BAWAH, TOMBOL_L1 = 173, 205
SUARA = { level = 2 }
local levelLain = {}                -- id pemain -> bar suaranya
local kirimLagi = 0

function SUARA.terima(dari, lv)
  lv = math.tointeger(tonumber(lv))
  if dari and JARAK[lv] then levelLain[dari] = lv end
end

local function menuTerbuka()
  return (PHONE and PHONE.terbuka and PHONE.terbuka()) or (INVENTORY and INVENTORY.terbuka and INVENTORY.terbuka())
    or (JOB and JOB.menuTerbuka and JOB.menuTerbuka()) or (CARRY and CARRY.menuTerbuka and CARRY.menuTerbuka()) or ya(N.IS_PAUSE_MENU_ACTIVE())
end

-- penuh sampai seperempat jarak, lalu mengecil sampai hilang di batas bar
local function volume(d, batas)
  if d >= batas then return 0 end
  local dekat = batas * 0.25
  if d <= dekat then return 255 end
  return math.floor(255 * math.sqrt((batas - d) / (batas - dekat)))     -- voice.c mengkuadratkan nilainya
end

CreateThread(function()             -- tombol
  while true do
    if ROLEPLAY ~= nil and ROLEPLAY.aktif() and ya(N.IS_CONTROL_JUST_PRESSED(0, TOMBOL_BAWAH))
        and not ya(N.IS_CONTROL_PRESSED(0, TOMBOL_L1)) and not menuTerbuka() then   -- L1 + bawah = inventory
      SUARA.level = SUARA.level % #JARAK + 1
      kirimLagi = 0
    end
    Wait(0)
  end
end)

CreateThread(function()             -- kabarkan barku, atur volume pemain lain sesuai bar dan jarak mereka
  while true do
    if ROLEPLAY ~= nil and ROLEPLAY.aktif() then
      if GetGameTimer() >= kirimLagi then
        kirimLagi = GetGameTimer() + 5000           -- diulang supaya pemain yang baru masuk ikut tahu
        ROLEPLAY.kirimJob("suara " .. SUARA.level, "*")
      end
      local x, y, z = N.GET_ENTITY_COORDS(N.PLAYER_PED_ID(), true)
      for id, P in pairs(ROLEPLAY.semua()) do
        local r, lv = P.remote, levelLain[id]
        if r and lv and native.volsuara then
          local d = math.sqrt((r.x - x) ^ 2 + (r.y - y) ^ 2 + (r.z - z) ^ 2)
          native.volsuara(id, volume(d, JARAK[lv]))
        end
      end
    end
    Wait(100)
  end
end)
