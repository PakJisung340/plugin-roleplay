-- senjata.lua: port recoilku.lua (FiveM, "lucky_skin") untuk PS4, aktif selama mode Roleplay.
-- Senjata yang dimiliki tapi tidak sedang dipegang tampil di badan (punggung / pinggang). Begitu dipegang, propnya hilang.
-- Tanpa ESX dan tanpa event inventory: milik senjata dicek langsung dari ped (HAS_PED_GOT_WEAPON) tiap 0,5 detik,
-- jadi otomatis ikut job.lua / inventory.lua / admin yang memberi atau mengambil senjata.
-- Tidak ada tombol.
--
-- Holster (port esx_holsterweapon by Guy293, tweak Campinchris & Jougito): saat mengeluarkan / menyarungkan senjata di daftar
-- HOLSTER_SENJATA diputar animasi tarik / simpan. Polisi (job.lua, job id 1) pakai animasi polisi yang lebih cepat,
-- warga biasa pakai animasi umum. Selama animasi tarik, menembak / membidik / memukul dinonaktifkan sebentar.
--
-- Sinkron: daftar senjata yang tampil di badanmu dikirim ke teman lewat paket "J" ("senjata <bitmask hex>") dan ditempel
-- di ped teman di layarmu, sama seperti versi FiveM di mana prop-nya terlihat pemain lain.

local N = Native

---------------------------------------------------------------- pengaturan
local TULANG = 24818                -- SKEL_Spine3 (punggung)
local SIKLUS_MS = 500
local KIRIM_ULANG_MS = 6000         -- kirim ulang daftar ke teman tiap sekian ms (kalau ped teman dibuat ulang)
local KADALUARSA_MS = 20000         -- daftar teman dianggap basi kalau tidak ada kabar selama ini

-- { weapon, model prop, x, y, z, rotX, rotY, rotZ }  (diambil dari recoilku.lua)
local SENJATA = {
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
  -- bukan senjata: Pancing dari inventory. Urutan = bit di paket "senjata": entri baru HANYA boleh ditambah di paling akhir.
  { "ITEM_PANCING", "prop_fishing_rod_01", -0.20, -0.17, 0.10, 0.0, 140.0, 0.0 },        -- di punggung, ujung ke atas
  { "ITEM_PANCING_TANGAN", "prop_fishing_rod_01", 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 60309 }, -- dipegang (tangan kiri)
}

---------------------------------------------------------------- alat bantu
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end
local function samaHash(a, b)
  local ia, ib = math.tointeger(a), math.tointeger(b)
  return ia ~= nil and ib ~= nil and (ia & 0xFFFFFFFF) == (ib & 0xFFFFFFFF)
end

local hashSenjata, hashModel = {}, {}
for i, d in ipairs(SENJATA) do
  hashSenjata[i] = native.joaat(d[1])
  hashModel[i] = native.joaat(d[2])
end

local idbuf = native.alloc(4)
local function hapusObjek(o)
  if ada(o) then
    N.SET_ENTITY_AS_MISSION_ENTITY(o, true, true)
    native.poke(idbuf, "i32", o)
    N.DELETE_OBJECT(idbuf)
  end
end

local function muatModel(h)
  if not ya(N.IS_MODEL_IN_CDIMAGE(h)) then return false end
  N.REQUEST_MODEL(h)
  local t = GetGameTimer()
  while not ya(N.HAS_MODEL_LOADED(h)) and GetGameTimer() - t < 1500 do Wait(0) end
  return ya(N.HAS_MODEL_LOADED(h))
end

---------------------------------------------------------------- set prop di satu ped
local function buatSet() return { ped = nil, obj = {}, gagal = {} } end

local function bersihkan(s)
  for i, o in pairs(s.obj) do hapusObjek(o); s.obj[i] = nil end
  s.ped = nil
end

local function pasang(s, ped, i)
  local d = SENJATA[i]
  if not muatModel(hashModel[i]) then s.gagal[i] = GetGameTimer() + 30000; return end   -- model tidak ada: jangan dicoba tiap siklus
  local o = N.CREATE_OBJECT(hashModel[i], 1.0, 1.0, 1.0, false, false, false)
  if not ada(o) then return end
  N.ATTACH_ENTITY_TO_ENTITY(o, ped, N.GET_PED_BONE_INDEX(ped, d[9] or TULANG), d[3], d[4], d[5], d[6], d[7], d[8],
    true, true, false, false, 2, true)
  N.SET_MODEL_AS_NO_LONGER_NEEDED(hashModel[i])
  s.obj[i] = o
end

-- samakan prop di ped dengan daftar yang diinginkan mau = { [indeks] = true }
local function selaraskan(s, ped, mau)
  if s.ped ~= ped then bersihkan(s); s.ped = ped end
  for i, o in pairs(s.obj) do
    if not mau[i] or not ada(o) or not ya(N.IS_ENTITY_ATTACHED_TO_ENTITY(o, ped)) then hapusObjek(o); s.obj[i] = nil end
  end
  local now = GetGameTimer()
  for i in pairs(mau) do
    if not s.obj[i] and now >= (s.gagal[i] or 0) then pasang(s, ped, i) end
  end
end

---------------------------------------------------------------- senjataku
local function punyaPancing(ped)
  if not (INVENTORY and INVENTORY.jumlah and INVENTORY.jumlah("pancing") > 0) then return false end
  if FISHING and FISHING.sedang() then return false end        -- sedang dipegang
  return not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false))
end

local function pegangPancing(ped)
  return FISHING ~= nil and FISHING.sedang() and not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false))
end

local maskSaya = 0

CreateThread(function()
  local milik = buatSet()
  while true do
    if aktif() then
      local ped = N.PLAYER_PED_ID()
      local pegang = N.GET_SELECTED_PED_WEAPON(ped)
      local mau, mask = {}, 0
      for i, h in ipairs(hashSenjata) do
        local tampil
        if SENJATA[i][1] == "ITEM_PANCING" then tampil = punyaPancing(ped)
        elseif SENJATA[i][1] == "ITEM_PANCING_TANGAN" then tampil = pegangPancing(ped)
        else tampil = ya(N.HAS_PED_GOT_WEAPON(ped, h, false)) and not samaHash(pegang, h) end
        if tampil then
          mau[i] = true
          mask = mask | (1 << (i - 1))
        end
      end
      selaraskan(milik, ped, mau)
      maskSaya = mask
    else
      bersihkan(milik)
      maskSaya = 0
    end
    Wait(SIKLUS_MS)
  end
end)

---------------------------------------------------------------- kirim ke teman
CreateThread(function()
  local terakhir, kirimAt, adaTeman = -1, 0, false
  while true do
    if aktif() and ROLEPLAY.kirimJob then
      local now = GetGameTimer()
      local teman = ROLEPLAY.semua and next(ROLEPLAY.semua()) ~= nil     -- ada pemain lain yang terlihat
      if teman and (maskSaya ~= terakhir or now - kirimAt >= KIRIM_ULANG_MS or not adaTeman) then
        terakhir, kirimAt = maskSaya, now
        ROLEPLAY.kirimJob(string.format("senjata %x", maskSaya), "~")      -- ke semua pemain yang melihatku
      end
      adaTeman = teman
    else
      adaTeman = false
    end
    Wait(300)
  end
end)

---------------------------------------------------------------- senjata pemain lain (ditempel ke ped mereka di layarku)
local maskTeman = {}          -- id pemain -> { m = mask, at = waktu kabar terakhir }

PESAN_EKSTRA = PESAN_EKSTRA or {}
PESAN_EKSTRA.senjata = function(t, dari)
  local m = tonumber(t[2] or "", 16)
  if m and dari then maskTeman[dari] = { m = m, at = GetGameTimer() } end
end

CreateThread(function()
  local sets = {}           -- id pemain -> set prop senjata di pedmu
  while true do
    local semua = aktif() and ROLEPLAY.semua and ROLEPLAY.semua() or nil
    local now = GetGameTimer()
    if semua then
      for id, P in pairs(semua) do
        local tp = P.ped and ya(N.DOES_ENTITY_EXIST(P.ped)) and P.ped or nil
        local info = maskTeman[id]
        if tp and info and now - info.at < KADALUARSA_MS then
          local mau = {}
          for i = 1, #SENJATA do
            if (info.m >> (i - 1)) & 1 == 1 then mau[i] = true end
          end
          sets[id] = sets[id] or buatSet()
          selaraskan(sets[id], tp, mau)
        elseif sets[id] then
          bersihkan(sets[id])
        end
      end
    end
    for id, set in pairs(sets) do                       -- pemain sudah hilang: buang propnya
      if not (semua and semua[id]) then bersihkan(set); sets[id] = nil; maskTeman[id] = nil end
    end
    Wait(SIKLUS_MS)
  end
end)

---------------------------------------------------------------- holster (port esx_holsterweapon)
local JOB_POLISI = 1                    -- id job polisi di job.lua
local JEDA_POLISI_MS = 700              -- Config.CooldownPolice
local JEDA_UMUM_MS = 1700               -- Config.cooldown

-- daftar senjata yang memakai animasi holster (Config.Weapons)
local HOLSTER_SENJATA = {
  "WEAPON_PISTOL", "WEAPON_COMBATPISTOL", "WEAPON_APPISTOL", "WEAPON_PISTOL50", "WEAPON_SNSPISTOL",
  "WEAPON_SPECIALCARBINE", "WEAPON_HEAVYPISTOL", "WEAPON_VINTAGEPISTOL", "WEAPON_MARKSMANPISTOL",
  "WEAPON_MACHINEPISTOL", "WEAPON_PISTOL_MK2", "WEAPON_SNSPISTOL_MK2", "WEAPON_WRENCH", "WEAPON_FLAREGUN",
  "WEAPON_STUNGUN", "WEAPON_BATTLEAXE", "WEAPON_REVOLVER",
}
local holsterHash = {}
for _, n in ipairs(HOLSTER_SENJATA) do holsterHash[native.joaat(n) & 0xFFFFFFFF] = true end
local HASH_TANPA_SENJATA = native.joaat("WEAPON_UNARMED")

local DICT_POLISI = "reaction@intimidation@cop@unarmed"
local DICT_POLISI2 = "rcmjosh4"
local DICT_UMUM = "reaction@intimidation@1h"

local holsterBlokir = false

local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end

local function muatAnim(dict)
  if ya(N.HAS_ANIM_DICT_LOADED(dict)) then return true end
  N.REQUEST_ANIM_DICT(dict)
  local t = GetGameTimer()
  while not ya(N.HAS_ANIM_DICT_LOADED(dict)) and GetGameTimer() - t < 2000 do Wait(0) end
  return ya(N.HAS_ANIM_DICT_LOADED(dict))
end

local function main(ped, dict, anim, blend, flag)
  if muatAnim(dict) then
    N.TASK_PLAY_ANIM(ped, dict, anim, blend, 2.0, -1, flag, 0.0, false, false, false)
  end
end

local function senjataHolster(ped)
  local h = math.tointeger(N.GET_SELECTED_PED_WEAPON(ped))
  return h ~= nil and holsterHash[h & 0xFFFFFFFF] == true
end

local function polisi() return JOB ~= nil and JOB.job ~= nil and JOB.job() == JOB_POLISI end

-- animasi tarik senjata
local function tarik(ped, pol)
  holsterBlokir = true
  N.SET_PED_CURRENT_WEAPON_VISIBLE(ped, false, true, true, true)
  if pol then
    main(ped, DICT_POLISI, "intro", 8.0, 50)
    Wait(JEDA_POLISI_MS)
    N.SET_PED_CURRENT_WEAPON_VISIBLE(ped, true, true, true, true)
    main(ped, DICT_POLISI2, "josh_leadout_cop2", 8.0, 48)
    Wait(400)
  else
    main(ped, DICT_UMUM, "intro", 5.0, 50)
    Wait(1250)
    N.SET_PED_CURRENT_WEAPON_VISIBLE(ped, true, true, true, true)
    Wait(JEDA_UMUM_MS)
  end
  N.CLEAR_PED_TASKS(ped)
  holsterBlokir = false
end

-- animasi simpan senjata
local function simpan(ped, pol)
  if pol then
    main(ped, DICT_POLISI2, "josh_leadout_cop2", 8.0, 48)
    Wait(500)
    main(ped, DICT_POLISI, "outro", 8.0, 50)
    Wait(60)
  else
    main(ped, DICT_UMUM, "outro", 8.0, 50)
    Wait(JEDA_UMUM_MS)
  end
  N.CLEAR_PED_TASKS(ped)
end

CreateThread(function()
  local disarung = true                 -- true = senjata sedang disarungkan
  while true do
    Wait(0)
    if not aktif() or sekarat() then
      disarung, holsterBlokir = true, false
      Wait(250)
    else
      local ped = N.PLAYER_PED_ID()
      if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then
        disarung, holsterBlokir = true, false
      elseif math.tointeger(N.GET_VEHICLE_PED_IS_TRYING_TO_ENTER(ped)) ~= 0
          or ya(N.IS_PED_IN_PARACHUTE_FREE_FALL(ped)) or (math.tointeger(N.GET_PED_PARACHUTE_STATE(ped)) or -1) > 0 then
        -- mau naik kendaraan / terjun payung: simpan senjata dulu (sama seperti versi FiveM)
        local h = math.tointeger(N.GET_SELECTED_PED_WEAPON(ped))
        if h and (h & 0xFFFFFFFF) ~= (HASH_TANPA_SENJATA & 0xFFFFFFFF) then
          N.SET_CURRENT_PED_WEAPON(ped, HASH_TANPA_SENJATA, true)
        end
      elseif senjataHolster(ped) then
        if disarung then
          tarik(ped, polisi())
          disarung = false
        end
      elseif not disarung then
        simpan(ped, polisi())
        disarung = true
      end
    end
  end
end)

-- TIDAK BISA MENEMBAK DI DALAM KENDARAAN (sopir maupun penumpang): drive-by dimatikan, tembak / bidik dari kendaraan diblokir.
-- Kontrol: 24 serang, 25 bidik, 68 / 91 bidik di kendaraan (sopir / penumpang), 69 / 70 / 92 serang di kendaraan,
-- 114 / 331 serang di kendaraan terbang, 257 serang 2. Kontrol mengemudi (gas, rem, klakson) tidak disentuh.
local KONTROL_KENDARAAN = { 24, 25, 68, 69, 70, 91, 92, 114, 257, 331 }
CreateThread(function()
  local blok = false
  while true do
    local ped = N.PLAYER_PED_ID()
    if aktif() and ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then
      blok = true
      N.SET_PLAYER_CAN_DO_DRIVE_BY(N.PLAYER_ID(), false)
      N.DISABLE_PLAYER_FIRING(N.PLAYER_ID(), true)
      for _, c in ipairs(KONTROL_KENDARAAN) do N.DISABLE_CONTROL_ACTION(0, c, true) end
      Wait(0)
    else
      if blok then                                         -- turun dari kendaraan: drive-by dikembalikan seperti semula
        blok = false
        N.SET_PLAYER_CAN_DO_DRIVE_BY(N.PLAYER_ID(), true)
      end
      Wait(150)
    end
  end
end)

-- selama animasi tarik: tidak bisa menembak / membidik / memukul / ganti senjata
CreateThread(function()
  while true do
    if holsterBlokir then
      for _, c in ipairs({ 24, 25, 140, 141, 142, 23, 37 }) do N.DISABLE_CONTROL_ACTION(0, c, true) end
      N.DISABLE_PLAYER_FIRING(N.PLAYER_ID(), true)
      Wait(0)
    else
      Wait(100)
    end
  end
end)

-- selama memegang senjata api / peledak: tidak bisa memukul pakai gagang (dari weapon-dmg.lua)
CreateThread(function()
  while true do
    if aktif() and ya(N.IS_PED_ARMED(N.PLAYER_PED_ID(), 6)) then
      for _, c in ipairs({ 140, 141, 142 }) do N.DISABLE_CONTROL_ACTION(0, c, true) end
      Wait(0)
    else
      Wait(100)
    end
  end
end)
