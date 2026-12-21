-- taser.lua: port taser.lua (FiveM) untuk PS4, aktif selama mode Roleplay.
-- Kena setrum (stun gun): karakter jatuh (ragdoll), layar merah + kamera bergetar, lalu pemulihan layar kusam beberapa detik.
-- Tidak ada tombol; efeknya otomatis. Versi asli memakai Wait() panjang di dalam loop; di sini dibuat tanpa memblokir.

local N = Native

---------------------------------------------------------------- pengaturan
local RAGDOLL_MS     = 3000      -- lama jatuh tiap terdeteksi tersetrum
local JEDA_PULIH_MS  = 3000      -- setelah setrum berhenti: tunggu ini lalu layar jadi kusam
local TOTAL_PULIH_MS = 28000     -- layar kusam sampai (dihitung sejak setrum berhenti), lalu kembali normal
local EFEK_SETRUM    = "REDMIST_blend"
local EFEK_PULIH     = "hud_def_desat_Trevor"
local GETAR          = "FAMILY5_DRUG_TRIP_SHAKE"

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end

local tersetrum = false
local tahap, berakhirAt = 0, 0    -- tahap 0 = normal, 1 = menunggu layar kusam, 2 = layar kusam

TASER = {}
function TASER.tersetrum() return tersetrum end     -- dipakai gerak.lua: pemain lain melihat karakterku jatuh saat tersetrum

local function bersihkanEfek()
  N.CLEAR_TIMECYCLE_MODIFIER()
  N.STOP_GAMEPLAY_CAM_SHAKING(true)
  tersetrum, tahap = false, 0
end

CreateThread(function()
  while true do
    if aktif() then
      local ped = N.PLAYER_PED_ID()
      local now = GetGameTimer()
      local stun = not sekarat() and ya(N.IS_PED_BEING_STUNNED(ped, 0))
      if stun then
        N.SET_PED_TO_RAGDOLL(ped, RAGDOLL_MS, RAGDOLL_MS, 0, false, false, false)
        if not tersetrum then
          tersetrum, tahap = true, 0
          N.SET_TIMECYCLE_MODIFIER(EFEK_SETRUM)
          N.SHAKE_GAMEPLAY_CAM(GETAR, 1.0)
        end
      elseif tersetrum then
        tersetrum, tahap, berakhirAt = false, 1, now
      end
      if tahap == 1 and now - berakhirAt >= JEDA_PULIH_MS then
        N.SET_TIMECYCLE_MODIFIER(EFEK_PULIH)
        N.STOP_GAMEPLAY_CAM_SHAKING(true)
        tahap = 2
      elseif tahap == 2 and now - berakhirAt >= TOTAL_PULIH_MS then
        bersihkanEfek()
      end
    elseif tersetrum or tahap ~= 0 then
      bersihkanEfek()
    end
    Wait(0)
  end
end)
