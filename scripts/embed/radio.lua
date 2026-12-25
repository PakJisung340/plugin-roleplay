-- radio.lua: port ls-radio (FiveM) untuk PS4. Pakai item "radio" di inventory untuk membukanya.
--   D-pad kiri/kanan = 1 MHz, atas/bawah = 0.1 MHz, X = sambung, KOTAK = putus, O = tutup. Bicara di radio: tahan D-pad KIRI (trackpad = jarak dekat, L1+kiri = angkat tangan).
-- Gambar radio: texture dictionary "radio_ui", tekstur "radio" (tools/buat_tekstur_radio.py), dikirim server lewat unduhan/radio/dlc.rpf.
--   Selama belum termuat, dipakai gambar cadangan dari kotak.
-- Saluran disimpan di relay.py: paket "r<id> <MHz x10>", balasan "r<ok|tolak> <MHz x10> <jumlah pemain>".
local N = Native
local DICT_HP, DICT_MOBIL = "cellphone@", "anim@cellphone@in_car@ps"
local PROP, BONE = "prop_cs_hand_radio", 28422
local SLIDE_MS, DENYUT_MS = 260, 3000
local MIN_F, MAKS_F = 10, 999                    -- MHz x10
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end

RADIO = {}
local buka, tBuka, tutupAt, frek = false, 0, nil, 110
local saluran, anggota, denyutAt, putusSisa = 0, 0, 0, 0
local dictAt, dictSiap = -10000, false
local propKu, dictKu = nil, nil
local propTeman = {}                             -- ped pemain lain -> prop radio
local buf = nil

local function hapusObjek(p)
  if not p or p == 0 then return end
  pcall(function()
    if ya(N.DOES_ENTITY_EXIST(p)) then
      N.SET_ENTITY_AS_MISSION_ENTITY(p, true, true)
      buf = buf or native.alloc(8)
      native.poke(buf, "i32", p)
      N.DELETE_OBJECT(buf)
    end
  end)
end

local function buatProp(ped)
  local mdl = native.joaat(PROP)
  N.REQUEST_MODEL(mdl)
  local t = GetGameTimer()
  while not ya(N.HAS_MODEL_LOADED(mdl)) and GetGameTimer() - t < 1000 do Wait(0) end
  if not ya(N.HAS_MODEL_LOADED(mdl)) then return nil end
  local x, y, z = N.GET_ENTITY_COORDS(ped, true)
  local p = N.CREATE_OBJECT(mdl, x, y, z + 0.2, false, false, false)
  if not p or p == 0 then return nil end
  N.ATTACH_ENTITY_TO_ENTITY(p, ped, N.GET_PED_BONE_INDEX(ped, BONE), 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, true, true, false, true, 1, true)
  return p
end

local function anim(ped, dict, nama)
  N.REQUEST_ANIM_DICT(dict)
  local t = GetGameTimer()
  while not ya(N.HAS_ANIM_DICT_LOADED(dict)) and GetGameTimer() - t < 1000 do Wait(0) end
  if ya(N.HAS_ANIM_DICT_LOADED(dict)) then N.TASK_PLAY_ANIM(ped, dict, nama, 3.0, -1.0, -1, 50, 0.0, false, false, false) end
end

---------------------------------------------------------------- dipakai gerak.lua (ped pemain lain)
function RADIO.animTeman(nama) return nama == "cellphone_text_in" or nama == "cellphone_text_to_call" end
function RADIO.propPasang(ped)
  if propTeman[ped] then return end
  CreateThread(function()
    propTeman[ped] = 0
    Wait(380)
    if propTeman[ped] == 0 then propTeman[ped] = buatProp(ped) end
  end)
end
function RADIO.propLepas(ped, dict, ganti)      -- ganti = langsung disusul animasi lain (mis. bicara)
  local p = propTeman[ped]
  propTeman[ped] = nil
  if ganti then hapusObjek(p); N.STOP_ANIM_TASK(ped, dict, "cellphone_text_in", 1.0); return end
  CreateThread(function()
    if ya(N.DOES_ENTITY_EXIST(ped)) then anim(ped, dict, "cellphone_text_out") end
    Wait(180)
    hapusObjek(p)
    if ya(N.DOES_ENTITY_EXIST(ped)) then N.STOP_ANIM_TASK(ped, dict, "cellphone_text_out", 1.0) end
  end)
end

---------------------------------------------------------------- bunyi radio (squelch bawaan GTA)
local function bunyi(nama) N.PLAY_SOUND_FRONTEND(-1, nama, "CB_RADIO_SFX", true) end
-- beri tahu pemain lain bahwa aku mulai / selesai bicara; hanya yang di saluran sama yang membunyikannya
local function siarBicara(f, mulai)
  if f ~= 0 and ROLEPLAY and ROLEPLAY.kirimJob then ROLEPLAY.kirimJob("radio_ptt " .. f .. " " .. (mulai and 1 or 0), "*") end
end

---------------------------------------------------------------- saluran
local function kirim(f)
  if ROLEPLAY and ROLEPLAY.kirimRadio then ROLEPLAY.kirimRadio(tostring(f)) end
end
local function mhz(f) return string.format("%.1f MHz", f / 10) end

local function putus(diam)
  if saluran == 0 then return end
  if not diam then native.notify("keluar dari radio " .. mhz(saluran)); bunyi("End_Squelch") end
  saluran, anggota, putusSisa, denyutAt = 0, 0, 3, 0     -- dikirim beberapa kali (UDP bisa hilang)
end

local function sambung()
  if saluran == frek then native.notify("kamu sudah di radio " .. mhz(frek)); return end
  saluran, anggota, denyutAt, putusSisa = frek, 0, 0, 0
end

local diumumkan = 0
function RADIO.terima(isi)
  local hasil, f, n = tostring(isi):match("^(%a+) (%d+) (%d+)$")
  f = tonumber(f)
  if not f or f ~= saluran then return end
  if hasil == "tolak" then
    saluran, anggota = 0, 0
    native.notify("tidak bisa masuk saluran terenkripsi")
    return
  end
  anggota = tonumber(n) or 0
  if diumumkan ~= saluran then diumumkan = saluran; native.notify("masuk radio " .. mhz(saluran)); bunyi("Start_Squelch") end
end

---------------------------------------------------------------- buka / tutup
function RADIO.terbuka() return buka end

-- dipanggil job.lua: pemain lain mulai / selesai bicara di radio
function RADIO.bicaraTeman(f, mulai)
  if saluran ~= 0 and f == saluran then bunyi(mulai and "Start_Squelch" or "End_Squelch") end
end

function RADIO.buka()
  if buka or not aktif() then return end
  if KEMATIAN and KEMATIAN.sekarat then return end
  buka, tBuka, tutupAt = true, GetGameTimer(), nil
  CreateThread(function()
    local ped = N.PLAYER_PED_ID()
    dictKu = ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) and DICT_MOBIL or DICT_HP
    anim(ped, dictKu, "cellphone_text_in")
    if KERJA_SINKRON then KERJA_SINKRON.mulai({ dictKu, "cellphone_text_in", 50 }) end
    Wait(380)
    if buka and not propKu then
      local p = buatProp(ped)
      if buka then propKu = p else hapusObjek(p) end
    end
  end)
end

function RADIO.tutup()
  if not buka then return end
  buka, tutupAt = false, GetGameTimer()
  if KERJA_SINKRON then KERJA_SINKRON.selesai() end
  CreateThread(function()
    local ped = N.PLAYER_PED_ID()
    local d = dictKu or DICT_HP
    anim(ped, d, "cellphone_text_out")
    Wait(180)
    if not buka then
      hapusObjek(propKu); propKu = nil
      N.STOP_ANIM_TASK(ped, d, "cellphone_text_out", 1.0)
    end
  end)
end

---------------------------------------------------------------- animasi bicara di radio (D-pad kiri), terlihat pemain lain
local BICARA_ANIM = "cellphone_text_to_call"   -- pose "call" ls-radio: radio dipegang di dekat mulut
local BICARA_DICT = DICT_HP                     -- di kendaraan diganti DICT_MOBIL
local bicara, cekBicara, kerjaLama = false, 0, nil
local saluranBicara = 0

-- menu lain memakai D-pad kiri untuk navigasi: selama terbuka, tombol radio dimatikan
local MENU = { "INVENTORY", "PHONE", "BANK", "JOB", "OBROLAN", "LUCKY_MENU", "JISUNG_ADMIN", "VEHICLESHOP", "GARASI",
               "SIM", "TATO", "BARBERSHOP", "TOKO_BAJU", "TOKO_SENJATA", "MOTEL", "RUMAH" }
local function adaMenu()
  for _, nama in ipairs(MENU) do
    local m = _G[nama]
    local f = m and (m.terbuka or m.menuTerbuka or m.sibuk)
    if type(f) == "function" and f() then return nama end
  end
  return ya(N.IS_PAUSE_MENU_ACTIVE()) and "PAUSE" or false
end

-- diagnosis ke roleplay.log: apa yang terbaca saat D-pad kiri ditekan di radio
local kiriLama, cekAnimAt = false, nil
local function catatTombol(tekan, kiri, ped)
  local d = ya(N.IS_CONTROL_PRESSED(0, 174)) or ya(N.IS_DISABLED_CONTROL_PRESSED(0, 174))
  if d and not kiriLama and saluran ~= 0 then
    log("roleplay radio: kiri ditekan, ptt=" .. tostring(tekan) .. " kiri=" .. tostring(kiri) .. " layar=" .. tostring(buka) .. " menu=" .. tostring(adaMenu()))
  end
  kiriLama = d
  if cekAnimAt and GetGameTimer() >= cekAnimAt then
    cekAnimAt = nil
    log("roleplay radio: animasi bicara jalan=" .. tostring(ya(N.IS_ENTITY_PLAYING_ANIM(ped, BICARA_DICT, BICARA_ANIM, 3))))
  end
end

local function urusBicara()
  if native.micradio then
    native.micradio(not buka and saluran ~= 0 and aktif() and not (KEMATIAN and KEMATIAN.sekarat) and not adaMenu())
  end
  local tekan, kiri = false, false
  if native.ptt then tekan, kiri = native.ptt() end
  local ped = N.PLAYER_PED_ID()
  catatTombol(tekan, kiri, ped)
  local mau = tekan and kiri and saluran ~= 0 and aktif()
    and not (KEMATIAN and KEMATIAN.sekarat) and not (JOB and JOB.diborgol and JOB.diborgol())
    and not ya(N.IS_PED_RAGDOLL(ped))
  if mau and not bicara then
    BICARA_DICT = ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) and DICT_MOBIL or DICT_HP
    N.REQUEST_ANIM_DICT(BICARA_DICT)
    if not ya(N.HAS_ANIM_DICT_LOADED(BICARA_DICT)) then return end     -- dicoba lagi frame berikutnya
    bicara, cekBicara = true, GetGameTimer()
    saluranBicara = saluran
    bunyi("Start_Squelch"); siarBicara(saluranBicara, true)
    kerjaLama = KERJA_SINKRON and KERJA_SINKRON.sedang()      -- dikembalikan setelah selesai bicara
    N.TASK_PLAY_ANIM(ped, BICARA_DICT, BICARA_ANIM, 8.0, -8.0, -1, 50, 0.0, false, false, false)
    if KERJA_SINKRON then KERJA_SINKRON.mulai({ BICARA_DICT, BICARA_ANIM, 50 }) end
    cekAnimAt = GetGameTimer() + 600
    CreateThread(function()                  -- prop radio di tangan selama bicara
      if propKu then return end
      local p = buatProp(ped)
      if (bicara or buka) and not propKu then propKu = p else hapusObjek(p) end
    end)
  elseif mau and GetGameTimer() - cekBicara >= 500 then      -- terhapus tugas lain (lari, ganti senjata): putar lagi
    cekBicara = GetGameTimer()
    if not ya(N.IS_ENTITY_PLAYING_ANIM(ped, BICARA_DICT, BICARA_ANIM, 3)) then
      N.TASK_PLAY_ANIM(ped, BICARA_DICT, BICARA_ANIM, 8.0, -8.0, -1, 50, 0.0, false, false, false)
    end
  elseif not mau and bicara then
    bicara = false
    bunyi("End_Squelch"); siarBicara(saluranBicara, false)
    N.STOP_ANIM_TASK(ped, BICARA_DICT, BICARA_ANIM, -4.0)
    if not buka then hapusObjek(propKu); propKu = nil end
    if buka then                                               -- layar radio masih terbuka: kembali memegang radio
      anim(ped, dictKu, "cellphone_text_in")
      if KERJA_SINKRON then KERJA_SINKRON.mulai({ dictKu, "cellphone_text_in", 50 }) end
    elseif KERJA_SINKRON then
      KERJA_SINKRON.pulihkan(kerjaLama)
    end
  end
end

---------------------------------------------------------------- gambar
local function teks(s, x, y, skala, r, g, b)
  N.SET_TEXT_FONT(0)
  N.SET_TEXT_SCALE(0.0, skala)
  N.SET_TEXT_COLOUR(r, g, b, 255)
  N.SET_TEXT_CENTRE(true)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(s)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y, 0)
end

local function gambarSiap(now)
  if now - dictAt > 1000 then
    dictAt = now
    N.REQUEST_STREAMED_TEXTURE_DICT("radio_ui", false)
    dictSiap = ya(N.HAS_STREAMED_TEXTURE_DICT_LOADED("radio_ui"))
  end
  return dictSiap
end

local function gambar(now)
  local t = buka and math.min(1, (now - tBuka) / SLIDE_MS) or 1 - math.min(1, (now - tutupAt) / SLIDE_MS)
  local e = 1 - (1 - t) * (1 - t)                -- ease-out, sama dengan ponsel
  local th = 0.74                                -- tinggi gambar di layar
  local lb = th * (350 / 750) / (16 / 9)
  local x0, y0 = 0.99 - lb, 1.0 - th * e
  local function kotak(px, py, pw, ph, r, g, b)  -- koordinat dalam piksel radio.png (350 x 750)
    N.DRAW_RECT(x0 + (px + pw / 2) / 350 * lb, y0 + (py + ph / 2) / 750 * th, pw / 350 * lb, ph / 750 * th, r, g, b, 255)
  end
  if gambarSiap(now) then
    N.DRAW_SPRITE("radio_ui", "radio", x0 + lb / 2, y0 + th / 2, lb, th, 0.0, 255, 255, 255, 255)
  else
    kotak(225, 30, 40, 270, 25, 25, 28)
    kotak(72, 285, 205, 450, 30, 30, 34)
    kotak(97, 413, 151, 109, 160, 170, 145)
  end
  local cx = x0 + 172.5 / 350 * lb
  local function baris(py) return y0 + py / 750 * th end
  teks("Frekuensi", cx, baris(418), 0.28, 20, 20, 20)
  teks(mhz(frek), cx, baris(442), 0.45, 0, 0, 0)
  teks(saluran == 0 and "tidak tersambung" or (mhz(saluran) .. " (" .. anggota .. ")"), cx, baris(490), 0.26, 20, 20, 20)
  teks("X sambung  KOTAK putus  O tutup  |  bicara: tahan arrow KIRI (radio ditutup)", x0 + lb / 2 - 0.05, baris(738), 0.26, 255, 255, 255)
end

local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end

local function input(now)
  N.DISABLE_ALL_CONTROL_ACTIONS(0)
  if now - tBuka < 250 then return end           -- tombol pembuka di inventory tidak ikut terbaca
  if tekan(175) then frek = math.min(MAKS_F, frek + 10) end
  if tekan(174) then frek = math.max(MIN_F, frek - 10) end
  if tekan(172) then frek = math.min(MAKS_F, frek + 1) end
  if tekan(173) then frek = math.max(MIN_F, frek - 1) end
  if tekan(201) then sambung() end
  if tekan(203) then putus() end
  if tekan(202) or tekan(200) then RADIO.tutup() end
end

CreateThread(function()
  while true do
    local now = GetGameTimer()
    if not aktif() then
      if buka then RADIO.tutup() end
      putus(true); diumumkan = 0
    else
      if (buka or saluran ~= 0) and ((KEMATIAN and KEMATIAN.sekarat)
          or (INVENTORY and INVENTORY.jumlah and INVENTORY.jumlah("radio") < 1)) then
        RADIO.tutup(); putus()
      end
      if now >= denyutAt then
        if saluran ~= 0 then denyutAt = now + DENYUT_MS; kirim(saluran)
        elseif putusSisa > 0 then denyutAt, putusSisa, diumumkan = now + 500, putusSisa - 1, 0; kirim(0) end
      end
    end
    for ped, p in pairs(propTeman) do            -- ped teman hilang tanpa sempat melepas prop
      if not ya(N.DOES_ENTITY_EXIST(ped)) then hapusObjek(p); propTeman[ped] = nil end
    end
    urusBicara()
    if buka then input(now) end
    if buka or (tutupAt and now - tutupAt < SLIDE_MS) then gambar(now) end
    Wait((buka or saluran ~= 0 or next(propTeman) or (tutupAt and now - tutupAt < SLIDE_MS)) and 0 or 250)
  end
end)
