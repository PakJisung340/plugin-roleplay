-- gta_mati.lua: selama Roleplay, matikan fitur story mode yang tersisa (cuci mobil, vending, bioskop, strip club, hobi,
-- area terlarang militer / bandara, internet & saham, stunt jump, berburu, kamera sinematik).
-- Nama skrip yang ternyata jalan dicatat sekali di roleplay.log ("gta_mati: menghentikan ...").
local N = Native

local SKRIP = {
  "carwash1", "carwash2", "ob_vend1", "ob_vend2",                      -- cuci mobil, vending machine
  "cinema", "stripclub", "stripperhome",                               -- bioskop, strip club
  "golf", "golf_mp", "launcher_golf", "tennis", "launcher_tennis", "tennis_ambient",
  "darts", "launcher_darts", "yoga", "launcher_yoga", "triathlonsp", "launcher_triathlon",
  "launcher_offroadracing", "launcher_pilotschool", "launcher_range",  -- hobi / aktivitas
  "launcher_hunting", "hunting_ambient",                               -- berburu
  "restrictedareas", "re_armybase",                                    -- area terlarang: militer, bandara
  "appinternet", "stock_controller",                                   -- internet (properti) dan saham
  -- misi taksi bawaan (saat menyetir kendaraan taxi). Job Taxi roleplay (job.lua) tidak terpengaruh.
  "controller_taxi", "taxilauncher", "taxiservice", "taxitutorial", "taxi_procedural", "taxi_clowncar",
  "taxi_cutyouin", "taxi_deadline", "taxi_followcar", "taxi_gotyounow", "taxi_gotyourback",
  "taxi_needexcitement", "taxi_takeiteasy", "taxi_taketobest",
}

local tercatat = {}

CreateThread(function()
  local cek = 0
  while true do
    if ROLEPLAY and ROLEPLAY.aktif() then
      local now = GetGameTimer()
      if now - cek >= 500 then
        cek = now
        for _, nama in ipairs(SKRIP) do
          if not tercatat[nama] then
            local n = N.GET_NUMBER_OF_THREADS_RUNNING_THE_SCRIPT_WITH_THIS_HASH(native.joaat(nama))
            if type(n) == "number" and n > 0 then tercatat[nama] = true; log("gta_mati: menghentikan " .. nama) end
          end
          N.TERMINATE_ALL_SCRIPTS_WITH_THIS_NAME(nama)
        end
        N.SET_STUNT_JUMPS_CAN_TRIGGER(false)
        N.SET_CINEMATIC_BUTTON_ACTIVE(false)
      end
      N.DISABLE_CONTROL_ACTION(0, 80, true)          -- kamera sinematik di kendaraan
    end
    Wait(0)
  end
end)
