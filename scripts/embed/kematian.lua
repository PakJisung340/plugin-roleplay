-- kematian.lua: sistem sekarat -> pilihan pemain -> rumah sakit untuk mode Roleplay.
--   1. HP habis: pemain tidak benar-benar mati. Dia jatuh (ragdoll), lalu berbaring dengan animasi mati.
--      Layar blur, bar darah KOSONG. Tidak ada hitung mundur: pemain tetap sekarat sampai ditolong atau memilih koma.
--   2. Pilihan [D-pad Kanan] kirim sinyal: tunggu medis datang. Kalau TIDAK ADA medis on duty, dokter NPC lokal
--      datang setelah sinyal dikirim, lalu pemain bangun di tempat (setengah darah).
--   3. Pilihan [tahan D-pad Kiri] koma: pindah ke rumah sakit terdekat dengan HP, lapar, dan haus penuh.
--      Barang di inventory hilang.
-- Aktif hanya selama Roleplay. Server mati / di-kick: semua dibersihkan dan tidak ada yang tersisa.

local N = Native

local KOMA_TAHAN_MS = 2000    -- tombol koma harus ditahan selama ini supaya tidak terpencet tidak sengaja
local BLUR_MS       = 1000    -- lama layar menjadi blur saat mulai sekarat
local RAGDOLL_MS    = 2500    -- lama jatuh sebelum berbaring
local AMBANG_HP     = 101     -- HP segini atau kurang dianggap mati (HP pemain: 100 = mati)
local HP_SEKARAT    = 101     -- HP ditahan di sini selama sekarat (satu angka di atas mati = bar kosong)
local GELAP_ALPHA   = 170     -- gelapnya layar saat bangun di rumah sakit (0 terang .. 255 hitam penuh)
local GELAP_MS      = 9000    -- lama layar gelap itu menghilang pelan-pelan
local DICT, ANIM    = "dead", "dead_a"

-- Dokter NPC lokal (hanya muncul kalau tidak ada medis on duty)
local DOKTER_MODEL     = "s_m_m_doctor_01"
local DOKTER_CADANGAN  = "s_m_m_paramedic_01"   -- dipakai kalau model di atas tidak ada
local DOKTER_TUNGGU_MS = 1500     -- paling lama menunggu data daftar medis dari server sebelum dokter muncul (biasanya < 0,3 dtk)
local DOKTER_JARAK     = 1.2      -- dokter langsung muncul sedekat ini dari pemain
local DOKTER_RAWAT_MS  = 8000     -- lama progress bar merawat
local DOKTER_HILANG_MS = 1500     -- dokter menghilang sekian ms setelah pemain bangun
local DOKTER_MACET_MS  = 25000    -- kalau dokter belum sampai setelah ini, dipindah ke dekat pemain
local DOKTER_PERIKSA_MS = 3000    -- cek ulang daftar medis on duty tiap sekian ms

-- Pemain dibawa ke rumah sakit yang paling dekat dengan tempat dia koma. Ubah koordinat di sini.
local RUMAH_SAKIT = {
  { nama = "Central Los Santos Medical", x =  341.0,  y = -1397.3, z = 32.5,  h = 48.5 },
  { nama = "Pillbox Hill Medical",       x =  318.50, y =  -573.75, z = 43.32, h = 70.0 },
  { nama = "Mount Zonah Medical",        x = -449.67, y =  -340.83, z = 34.5, h = 82.0 },
  { nama = "Sandy Shores Medical",       x = 1839.6,  y =  3672.9, z = 34.3,  h = 210.0 },
  { nama = "Paleto Bay Medical",         x = -247.8,  y =  6331.2, z = 32.4,  h = 220.0 },
}

KEMATIAN = { sekarat = false, sinyal = 0 }   -- sinyal: 0 belum dikirim, 1 terkirim, 2 diterima medis     -- dibaca roleplay.lua (posisi tidak disimpan) dan hud.lua (bar darah dikosongkan)
local ditolong = false
local infoSinyal, infoSampai = nil, 0     -- pesan singkat di bawah tulisan sekarat
local TOMBOL_SINYAL = 175                 -- D-pad kanan
local JEDA_SINYAL_MS = 10000              -- boleh kirim ulang setelah ini
local TOMBOL_KOMA = 174                   -- D-pad kiri (ditahan)

-- dipanggil job.lua saat medis di server menerima sinyal kita
function KEMATIAN.sinyalDiterima()
  if KEMATIAN.sekarat then KEMATIAN.sinyal = 2 end
end

-- Dipanggil sistem job medis nanti kalau medis sudah sampai dan menolong pemain: dia bangun di tempat.
-- Belum ada yang memanggilnya. Mengembalikan true kalau pemain memang sedang sekarat.
-- penuh = true (dipakai menu admin: Heal / Revive): bangun dengan darah penuh, lapar dan haus penuh.
local tolongPenuh = false
function KEMATIAN.tolong(penuh)
  if not KEMATIAN.sekarat then return false end
  ditolong = true
  tolongPenuh = penuh and true or false
  return true
end

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function me() return N.PLAYER_PED_ID() end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end

local komaTahan = 0           -- 0..1, lama tombol koma ditahan (untuk digambar)
local gelapMulai = 0          -- 0 = tidak ada layar gelap

local function teks(str, x, y, scale, r, g, b)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(scale, scale)
  N.SET_TEXT_COLOUR(r, g, b, 255)
  N.SET_TEXT_CENTRE(true)
  N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

local function terdekat(x, y)
  local best, bd
  for _, rs in ipairs(RUMAH_SAKIT) do
    local d = (rs.x - x) ^ 2 + (rs.y - y) ^ 2
    if not bd or d < bd then best, bd = rs, d end
  end
  return best
end

-- gambar: tulisan hitung mundur + layar makin gelap saat sekarat, dan layar gelap yang memudar setelah koma
CreateThread(function()
  while true do
    if aktif() then
      if KEMATIAN.sekarat then
        teks("KAMU SEKARAT", 0.5, 0.72, 0.9, 220, 30, 30)
        if KEMATIAN.dokter == "rawat" then
          teks("Dokter sedang menolongmu", 0.5, 0.795, 0.55, 120, 230, 120)
        elseif KEMATIAN.dokter == "datang" then
          teks("Dokter datang menolongmu", 0.5, 0.795, 0.55, 235, 235, 120)
        elseif KEMATIAN.sinyal > 0 then
          teks("Menunggu medis datang", 0.5, 0.795, 0.55, 235, 235, 235)
        else
          teks("Pilih: kirim sinyal atau koma", 0.5, 0.795, 0.55, 235, 235, 235)
        end
        if KEMATIAN.dokter ~= "rawat" then
          local kirim = KEMATIAN.sinyal > 0 and "Kirim ulang sinyal" or "Kirim sinyal ke medis"
          teks("[D-pad Kanan] " .. kirim, 0.5, 0.845, 0.42, 235, 235, 235)
          if komaTahan > 0 then
            teks(string.format("Koma... %d%%", math.floor(komaTahan * 100)), 0.5, 0.885, 0.42, 255, 120, 120)
          else
            teks("[Tahan D-pad Kiri] Koma (barang hilang)", 0.5, 0.885, 0.42, 255, 120, 120)
          end
        end
        if infoSinyal and GetGameTimer() < infoSampai then
          teks(infoSinyal, 0.5, 0.925, 0.4, 255, 200, 90)
        elseif KEMATIAN.sinyal == 2 then
          teks("Medis menerima sinyalmu", 0.5, 0.925, 0.4, 120, 230, 120)
        elseif KEMATIAN.sinyal == 1 then
          teks("Sinyal terkirim", 0.5, 0.925, 0.4, 235, 235, 235)
        end
      end
      if gelapMulai > 0 then
        local t = (GetGameTimer() - gelapMulai) / GELAP_MS
        if t >= 1 then gelapMulai = 0
        else N.DRAW_RECT(0.5, 0.5, 1.0, 1.0, 0, 0, 0, math.floor(GELAP_ALPHA * (1.0 - t))) end
      end
    end
    Wait(0)
  end
end)

-- skrip respawn bawaan story mode dimatikan supaya tidak muncul "Wasted" dan pindah rumah sakit sendiri
CreateThread(function()
  while true do
    if aktif() then N.TERMINATE_ALL_SCRIPTS_WITH_THIS_NAME("respawn_controller") end
    Wait(200)
  end
end)

---------------------------------------------------------------- dokter NPC lokal
local dokter = nil                 -- { ped, fase = "datang" | "rawat", lahir, rawatAt }
local bufDokter = native.alloc(4)

-- true kalau ada pemain LAIN yang sedang bekerja sebagai Medis (job 3) dan duty
local function adaMedisDuty()
  local papan = ROLEPLAY.papan and ROLEPLAY.papan() or {}
  for _, p in ipairs(papan) do
    if p.job == 3 and p.duty then return true end
  end
  return false
end

local function adaPed(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end

local function hapusPed(e)
  if adaPed(e) then
    N.SET_ENTITY_AS_MISSION_ENTITY(e, true, true)
    native.poke(bufDokter, "i32", e)
    N.DELETE_PED(bufDokter)
  end
end

-- tunda = ms sebelum dokter dihapus (0 = langsung)
local function hapusDokter(tunda)
  local d = dokter
  dokter = nil
  KEMATIAN.dokter = nil
  if not d then return end
  if tunda and tunda > 0 then
    CreateThread(function() Wait(tunda); hapusPed(d.ped) end)
  else
    hapusPed(d.ped)
  end
end

local function minta_model_dokter()
  local m = native.joaat(DOKTER_MODEL)
  if not ya(N.IS_MODEL_IN_CDIMAGE(m)) then m = native.joaat(DOKTER_CADANGAN) end
  N.REQUEST_MODEL(m)
  return m
end

-- buat dokter di dekat pemain. return true kalau berhasil
local function munculkanDokter(pasien)
  local model = minta_model_dokter()
  if not ya(N.HAS_MODEL_LOADED(model)) then return false end
  local px, py, pz = N.GET_ENTITY_COORDS(pasien, true)
  local x, y = N.GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS(pasien, DOKTER_JARAK, 0.4, 0.0)   -- di samping pemain
  local z = pz - 0.95                                                                       -- titik kaki
  local h = N.GET_HEADING_FROM_VECTOR_2D(px - x, py - y)
  local d = N.CREATE_PED(26, model, x, y, z, h, false, false)  -- false = hanya ada di PS4 ini (lokal)
  N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
  if not d or d == 0 then return false end
  N.SET_ENTITY_AS_MISSION_ENTITY(d, true, true)
  N.SET_ENTITY_INVINCIBLE(d, true)
  N.SET_BLOCKING_OF_NON_TEMPORARY_EVENTS(d, true)
  N.SET_PED_FLEE_ATTRIBUTES(d, 0, false)
  N.SET_PED_CAN_RAGDOLL(d, false)
  N.SET_PED_CAN_BE_TARGETTED(d, false)
  N.TASK_GO_TO_ENTITY(d, pasien, -1, 1.2, 2.0, 1073741824, 0)  -- berlari kecil ke pasien
  N.SET_PED_KEEP_TASK(d, true)
  dokter = { ped = d, fase = "datang", lahir = GetGameTimer(), rawatAt = 0 }
  KEMATIAN.dokter = "datang"
  log("kematian: dokter NPC muncul (tidak ada medis on duty)")
  return true
end

local function mulaiRawat(pasien)
  local d = dokter.ped
  dokter.fase, dokter.rawatAt = "rawat", GetGameTimer()
  KEMATIAN.dokter = "rawat"
  N.CLEAR_PED_TASKS_IMMEDIATELY(d)
  N.TASK_TURN_PED_TO_FACE_ENTITY(d, pasien, 800)
  Wait(300)
  if adaPed(d) then
    N.TASK_START_SCENARIO_IN_PLACE(d, "CODE_HUMAN_MEDIC_TEND_TO_DEAD", 0, true)
  end
end

local function gambarProgres(f)
  if PROGRES and PROGRES.gambar then
    PROGRES.gambar("Dokter sedang menolongmu", f)
  else
    N.DRAW_RECT(0.5, 0.93, 0.22, 0.02, 0, 0, 0, 190)
    N.DRAW_RECT(0.39 + 0.11 * f, 0.93, 0.22 * f, 0.012, 240, 240, 240, 255)
  end
end

-- Suara mati bawaan GTA V (teriak/erangan kesakitan, suara bicara ped, scene audio kematian) dimatikan selama sekarat.
-- Kalau di game masih ada suara mati yang terdengar, tambahkan nama scene audionya di SCENE_MATI.
local SCENE_MATI = { "DEATH_SCENE" }
local function matikanSuaraMati(ped)
  N.DISABLE_PED_PAIN_AUDIO(ped, true)
  N.STOP_PED_SPEAKING(ped, true)
  N.STOP_CURRENT_PLAYING_AMBIENT_SPEECH(ped)
  for _, nm in ipairs(SCENE_MATI) do
    if ya(N.IS_AUDIO_SCENE_ACTIVE(nm)) then N.STOP_AUDIO_SCENE(nm) end
  end
end

local function bersihkan(ped)
  hapusDokter(0)
  if not (ROLEPLAY and ROLEPLAY.aktif()) then             -- di Roleplay suara bawaan tetap mati (suara_bawaan.lua)
    N.DISABLE_PED_PAIN_AUDIO(ped, false)                 -- suara kesakitan normal lagi setelah pulih
    N.STOP_PED_SPEAKING(ped, false)
  end
  if KEMATIAN.sekarat and JOB and JOB.kabar then JOB.kabar("pulih") end   -- medis tahu pasien sudah tidak sekarat
  N.TRIGGER_SCREENBLUR_FADE_OUT(500)
  N.SET_PLAYER_HEALTH_RECHARGE_MULTIPLIER(N.PLAYER_ID(), 1.0)
  N.SET_ENTITY_INVINCIBLE(ped, false)
  N.SET_PLAYER_INVINCIBLE(N.PLAYER_ID(), false)
  N.FREEZE_ENTITY_POSITION(ped, false)
  N.REMOVE_ANIM_DICT(DICT)
  KEMATIAN.sekarat = false
end

-- koma: semua item dan senjata di inventory hilang. Uang tidak disentuh (disimpan job.lua)
local function hilangkanBarang()
  if INVENTORY and INVENTORY.hapusAdmin then INVENTORY.hapusAdmin("semua") end
end

-- px, py: tempat pingsan (dipakai saat koma karena keluar server); kosong = posisi sekarang
local function koma(px, py)
  hilangkanBarang()                                      -- paling dulu: keluar server di tengah transisi tidak menyelamatkan barang
  hapusDokter(0)
  N.TRIGGER_SCREENBLUR_FADE_OUT(1500)
  N.DO_SCREEN_FADE_OUT(1500)
  local t = GetGameTimer()
  while not ya(N.IS_SCREEN_FADED_OUT()) and GetGameTimer() - t < 3000 do Wait(0) end
  if not aktif() then bersihkan(me()); return end

  local ped = me()
  local x, y = N.GET_ENTITY_COORDS(ped, true)
  local rs = terdekat(px or x, py or y)
  N.CLEAR_PED_TASKS_IMMEDIATELY(ped)
  N.FREEZE_ENTITY_POSITION(ped, true)
  N.SET_ENTITY_COORDS_NO_OFFSET(ped, rs.x, rs.y, rs.z, false, false, false)
  N.SET_ENTITY_HEADING(ped, rs.h)
  t = GetGameTimer()
  repeat
    N.REQUEST_COLLISION_AT_COORD(rs.x, rs.y, rs.z)
    Wait(0)
  until (GetGameTimer() - t > 800 and ya(N.HAS_COLLISION_LOADED_AROUND_ENTITY(ped))) or GetGameTimer() - t > 6000

  N.SET_ENTITY_HEALTH(ped, N.GET_ENTITY_MAX_HEALTH(ped))
  N.CLEAR_PED_BLOOD_DAMAGE(ped)
  N.RESET_PED_VISIBLE_DAMAGE(ped)
  if STATUS and STATUS.isi then STATUS.isi() end         -- sadar di rumah sakit: lapar dan haus penuh
  bersihkan(ped)

  Wait(1200)                                             -- layar tetap hitam sebentar
  gelapMulai = GetGameTimer()
  N.DO_SCREEN_FADE_IN(1500)
  native.notify("kamu sadar di " .. rs.nama .. "\nbarang di inventory hilang, uang tetap")
  log("kematian: koma, dipindah ke " .. rs.nama)
end

local function sekarat()
  local ped = me()
  local x, y, z = N.GET_ENTITY_COORDS(ped, true)
  if ya(N.IS_ENTITY_DEAD(ped)) then                      -- mati sekaligus (ledakan dsb): hidupkan di tempat
    N.NETWORK_RESURRECT_LOCAL_PLAYER(x, y, z, N.GET_ENTITY_HEADING(ped), true, false)
    Wait(0)
    ped = me()
  end
  KEMATIAN.sekarat = true
  KEMATIAN.sinyal = 0
  if JOB and JOB.kabar then JOB.kabar("kritis") end                        -- diam-diam: medis di dekatnya bisa menolong, tanpa alarm
  N.SET_ENTITY_INVINCIBLE(ped, true)
  N.SET_PLAYER_INVINCIBLE(N.PLAYER_ID(), true)
  N.SET_ENTITY_HEALTH(ped, HP_SEKARAT)
  N.SET_PLAYER_HEALTH_RECHARGE_MULTIPLIER(N.PLAYER_ID(), 0.0)   -- darah tidak mengisi sendiri
  N.TRIGGER_SCREENBLUR_FADE_IN(BLUR_MS)
  ditolong = false
  if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then
    N.TASK_LEAVE_VEHICLE(ped, N.GET_VEHICLE_PED_IS_IN(ped, false), 16)
    Wait(700)
  end
  log("kematian: sekarat")

  local mulai = GetGameTimer()
  local ragdollSampai = mulai + RAGDOLL_MS
  N.SET_PED_TO_RAGDOLL(ped, RAGDOLL_MS, RAGDOLL_MS, 0, false, false, false)
  local cekAnim = 0
  local sinyalAt = -JEDA_SINYAL_MS
  local dokterBatal = false     -- batal = ada medis asli, dokter NPC tidak dipakai
  local periksaAt, audioAt, awal = 0, 0, mulai
  local tahanSejak, pilihKoma = nil, false
  komaTahan, infoSinyal = 0, nil
  hapusDokter(0)
  local versiAwal = ROLEPLAY.versiPapan and ROLEPLAY.versiPapan() or 0
  if ROLEPLAY.mintaPapan then ROLEPLAY.mintaPapan() end
  minta_model_dokter()                                   -- model dokter dimuat lebih dulu supaya bisa langsung muncul
  while aktif() do
    local now = GetGameTimer()
    if now - audioAt > 100 then audioAt = now; matikanSuaraMati(me()) end
    -- daftar medis sudah dijawab server (atau sudah lewat batas tunggu): baru boleh memutuskan dokter NPC perlu atau tidak
    local papanSiap = (ROLEPLAY.versiPapan and ROLEPLAY.versiPapan() ~= versiAwal) or now - awal > DOKTER_TUNGGU_MS
    if ditolong then break end
    ped = me()
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    N.ENABLE_CONTROL_ACTION(0, 1, true)                  -- kamera tetap bisa diputar
    N.ENABLE_CONTROL_ACTION(0, 2, true)
    if ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, TOMBOL_SINYAL)) and now - sinyalAt > JEDA_SINYAL_MS then
      sinyalAt = now
      KEMATIAN.sinyal = 1
      if ROLEPLAY.teman() or (ROLEPLAY.papan and #ROLEPLAY.papan() > 0) then      -- ada pemain lain online (walau jauh)
        local sx, sy, sz = N.GET_ENTITY_COORDS(ped, true)
        if JOB and JOB.kabar then JOB.kabar("sekarat", sx, sy, sz) end         -- alarm + blip + waypoint di medis
        log("kematian: sinyal ke medis dikirim")
      end
    end
    ---- koma: tombol harus ditahan, tidak bisa saat sedang dirawat
    if ya(N.IS_DISABLED_CONTROL_PRESSED(0, TOMBOL_KOMA)) and not (dokter and dokter.fase == "rawat") then
      tahanSejak = tahanSejak or now
      komaTahan = math.min(1.0, (now - tahanSejak) / KOMA_TAHAN_MS)
      if komaTahan >= 1.0 then pilihKoma = true; break end
    else
      tahanSejak, komaTahan = nil, 0
    end
    if now - cekAnim > 200 then
      local hp = N.GET_ENTITY_HEALTH(ped)
      if type(hp) == "number" and hp ~= HP_SEKARAT then N.SET_ENTITY_HEALTH(ped, HP_SEKARAT) end   -- bar tetap kosong
    end
    ---- dokter NPC lokal: hanya kalau tidak ada medis on duty
    if KEMATIAN.sinyal > 0 and papanSiap and not dokterBatal and not (dokter and dokter.fase == "rawat") then
      if now - periksaAt > DOKTER_PERIKSA_MS then
        periksaAt = now
        if ROLEPLAY.mintaPapan then ROLEPLAY.mintaPapan() end
        if adaMedisDuty() or KEMATIAN.sinyal == 2 then   -- ada medis asli (atau sudah menerima sinyal): dokter NPC batal
          dokterBatal = true
          hapusDokter(0)
        end
      end
    end
    if KEMATIAN.sinyal > 0 and papanSiap and not dokterBatal then
      if not dokter then
        munculkanDokter(ped)                               -- langsung muncul di samping pemain
      elseif not adaPed(dokter.ped) then
        dokter = nil; KEMATIAN.dokter = nil                -- dokter hilang (dihapus game): buat lagi
      elseif dokter.fase == "datang" then
        local dx, dy, dz = N.GET_ENTITY_COORDS(dokter.ped, true)
        local px, py, pz = N.GET_ENTITY_COORDS(ped, true)
        local jauh = math.sqrt((dx - px) ^ 2 + (dy - py) ^ 2 + (dz - pz) ^ 2)
        if jauh < 2.0 then
          mulaiRawat(ped)
        elseif now - dokter.lahir > DOKTER_MACET_MS then   -- dokter tersangkut: pindahkan ke samping pemain
          local ox, oy, oz = N.GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS(ped, 1.0, 0.0, 0.0)
          N.SET_ENTITY_COORDS_NO_OFFSET(dokter.ped, ox, oy, oz, false, false, false)
          dokter.lahir = now
        end
      elseif dokter.fase == "rawat" then
        local f = (now - dokter.rawatAt) / DOKTER_RAWAT_MS
        gambarProgres(math.min(1.0, f))
        if f >= 1.0 then
          ditolong = true                                  -- pemain bangun (setengah darah, lihat bawah)
          tolongPenuh = false
          KEMATIAN.dokter = nil
        end
      end
    end
    if now > ragdollSampai and now - cekAnim > 200 then
      cekAnim = now
      if not (CARRY and CARRY.sedang()) and not ya(N.IS_PED_RAGDOLL(ped)) and not ya(N.IS_ENTITY_PLAYING_ANIM(ped, DICT, ANIM, 3)) then
        N.REQUEST_ANIM_DICT(DICT)
        if ya(N.HAS_ANIM_DICT_LOADED(DICT)) then
          N.TASK_PLAY_ANIM(ped, DICT, ANIM, 8.0, -8.0, -1, 1, 0.0, false, false, false)
        end
      end
    end
    Wait(0)
  end
  if CARRY and CARRY.lepas then CARRY.lepas() end        -- sadar / koma saat digendong
  if not aktif() then bersihkan(me()); return end        -- server mati / kick: tidak ada koma, bersihkan saja
  if ditolong then                                       -- medis / dokter NPC sampai: bangun di tempat, tanpa koma
    N.DO_SCREEN_FADE_OUT(1500)                           -- transisi gelap: seperti hidup kembali
    local t = GetGameTimer()
    while not ya(N.IS_SCREEN_FADED_OUT()) and GetGameTimer() - t < 3000 do Wait(0) end
    if not aktif() then bersihkan(me()); N.DO_SCREEN_FADE_IN(500); return end
    hapusDokter(DOKTER_HILANG_MS)                        -- dokter NPC menghilang setelah pemain hidup
    ped = me()
    N.CLEAR_PED_TASKS_IMMEDIATELY(ped)
    bersihkan(ped)
    if tolongPenuh then
      N.SET_ENTITY_HEALTH(ped, N.GET_ENTITY_MAX_HEALTH(ped))
      if STATUS and STATUS.isi then STATUS.isi() end
    else
      N.SET_ENTITY_HEALTH(ped, 100 + math.floor((N.GET_ENTITY_MAX_HEALTH(ped) - 100) / 2))
    end
    log("kematian: ditolong " .. (tolongPenuh and "admin" or "medis"))
    tolongPenuh = false
    Wait(2500)                                           -- layar tetap hitam sebentar
    N.DO_SCREEN_FADE_IN(2500)                            -- pelan-pelan sadar
    return
  end
  if pilihKoma then koma() end
end

-- relay: pemain keluar server saat sekarat, jadi begitu masuk lagi langsung koma. Relay mengulang perintah sampai dijawab "koma_ok"
local sedangKoma = false
function KEMATIAN.komaPaksa(x, y)
  if sedangKoma or KEMATIAN.sekarat or not aktif() then return end
  if not (ROLEPLAY.siap() and INVENTORY and INVENTORY.sudahDimuat) then return end   -- tunggu karakter dan inventory termuat
  sedangKoma = true
  CreateThread(function()
    local ok, e = pcall(koma, x, y)
    if ok then ROLEPLAY.kirimJob("koma_ok", "~") else log("kematian: " .. tostring(e)) end
    Wait(3000)
    sedangKoma = false
  end)
end

CreateThread(function()
  while true do
    if aktif() and not KEMATIAN.sekarat and ROLEPLAY.mulai() and GetGameTimer() - ROLEPLAY.mulai() > 3000
       and not ya(N.IS_SCREEN_FADED_OUT()) then
      local ped = me()
      local hp = N.GET_ENTITY_HEALTH(ped)
      if ya(N.IS_ENTITY_DEAD(ped)) or (type(hp) == "number" and hp <= AMBANG_HP) then sekarat() end
    end
    Wait(0)
  end
end)
