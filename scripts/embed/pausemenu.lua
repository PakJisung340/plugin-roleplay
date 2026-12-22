-- pausemenu.lua: port tm1_pausemenu (FiveM, NUI) untuk PS4. Pause bawaan GTA dimatikan selama sesi Roleplay.
-- Tampilan = tekstur "pausemenu" (unduhan/pausemenu/dlc.rpf), tata letak di pausemenu_data.lua
-- (keduanya dibuat tools/buat_tekstur_pausemenu.py). Menu Settings, Discord, Exit, Website, dan medsos sengaja tidak ada.
--
-- Tombol: OPTIONS = buka / tutup, D-pad kiri/kanan = pilih, X = buka, O = kembali / tutup.
-- Harus dimuat di AWAL embed.txt: selama menu terbuka, pembacaan tombol oleh skrip lain dimatikan (lihat KUNCI TOMBOL).
-- Saklar darurat: buat file scripthook/cinema/pausemenu_off.txt -> pause bawaan GTA kembali.

local N = Native
local DICT = "pausemenu"
local MAKS_PEMAIN = 64                              -- samakan dengan maks_pemain di server.cfg
local MIN_DINAS = { police = 1, ems = 1, mech = 1 } -- jumlah petugas duty minimal supaya "AVAILABLE"
local JOB_ID = { police = 1, mech = 2, ems = 3 }    -- id job di job.lua
local ANIM_MS = 200
local A_DICT, A_NAMA = "amb@code_human_in_bus_passenger_idles@female@tablet@idle_a", "idle_a"
local PROP, BONE = "prop_cs_tablet", 28422

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end

PAUSEMENU = {}
local buka, panel, peta = false, false, false
local sel, tBuka, tTutup, tMinta, tDict, siap = 2, 0, -10000, 0, -10000, false
local prop, animasi = nil, false

---------------------------------------------------------------- KUNCI TOMBOL
-- Skrip lain membaca tombol lewat Native.IS_...CONTROL_...; selama menu terbuka jawabannya selalu false.
local asli = {}
for _, k in ipairs({ "IS_CONTROL_PRESSED", "IS_CONTROL_JUST_PRESSED", "IS_CONTROL_JUST_RELEASED",
                     "IS_DISABLED_CONTROL_PRESSED", "IS_DISABLED_CONTROL_JUST_PRESSED", "IS_DISABLED_CONTROL_JUST_RELEASED" }) do
  local f = N[k]
  if f then
    asli[k] = f
    rawset(N, k, function(...)
      if buka or peta or GetGameTimer() - tTutup < ANIM_MS then return false end
      return f(...)
    end)
  end
end
local function tekan(c, g)
  local f = asli.IS_DISABLED_CONTROL_JUST_PRESSED
  return f ~= nil and ya(f(g or 0, c))
end
local function suara(nama) N.PLAY_SOUND_FRONTEND(-1, nama, "HUD_FRONTEND_DEFAULT_SOUNDSET", true) end

function PAUSEMENU.terbuka() return buka or peta end

---------------------------------------------------------------- animasi tablet
local function lepasTablet()
  if animasi then
    animasi = false
    N.STOP_ANIM_TASK(N.PLAYER_PED_ID(), A_DICT, A_NAMA, 2.0)
    if KERJA_SINKRON then KERJA_SINKRON.selesai() end
  end
  if prop then
    local p = prop
    prop = nil
    pcall(function()
      if ya(N.DOES_ENTITY_EXIST(p)) then
        N.SET_ENTITY_AS_MISSION_ENTITY(p, true, true)
        local buf = native.alloc(8)
        native.poke(buf, "i32", p)
        N.DELETE_OBJECT(buf)
      end
    end)
  end
end

local function pakaiTablet()
  CreateThread(function()
    local ped = N.PLAYER_PED_ID()
    if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) or ya(N.IS_PED_RAGDOLL(ped))
       or (KEMATIAN and KEMATIAN.sekarat) or (JOB and JOB.diborgol and JOB.diborgol())
       or (KERJA_SINKRON and KERJA_SINKRON.sedang()) then return end
    local mdl = native.joaat(PROP)
    N.REQUEST_ANIM_DICT(A_DICT)
    N.REQUEST_MODEL(mdl)
    local t = GetGameTimer()
    while not (ya(N.HAS_ANIM_DICT_LOADED(A_DICT)) and ya(N.HAS_MODEL_LOADED(mdl))) do
      if GetGameTimer() - t > 1000 then return end
      Wait(0)
    end
    if not buka then return end
    N.SET_CURRENT_PED_WEAPON(ped, native.joaat("WEAPON_UNARMED"), true)
    animasi = true
    N.TASK_PLAY_ANIM(ped, A_DICT, A_NAMA, 5.0, 5.0, -1, 49, 0.0, false, false, false)
    if KERJA_SINKRON then KERJA_SINKRON.mulai({ A_DICT, A_NAMA, 49 }) end
    local x, y, z = N.GET_ENTITY_COORDS(ped, true)
    prop = N.CREATE_OBJECT(mdl, x, y, z + 0.2, false, false, false)
    N.ATTACH_ENTITY_TO_ENTITY(prop, ped, N.GET_PED_BONE_INDEX(ped, BONE), -0.05, 0.0, 0.0, 0.0, 0.0, 0.0, true, true, false, true, 1, true)
    N.SET_MODEL_AS_NO_LONGER_NEEDED(mdl)
  end)
end

---------------------------------------------------------------- buka / tutup
local MENU_LAIN = { "INVENTORY", "PHONE", "BANK", "JOB", "OBROLAN", "LUCKY_MENU", "JISUNG_ADMIN", "VEHICLESHOP", "GARASI",
                    "SIM", "TATO", "BARBERSHOP", "TOKO_BAJU", "TOKO_SENJATA", "RADIO" }
local function adaMenu()
  if ROLEPLAY.menuSkin then return true end
  for _, nama in ipairs(MENU_LAIN) do
    local m = _G[nama]
    local f = m and (m.terbuka or m.menuTerbuka or m.sibuk)
    if type(f) == "function" and f() then return true end
  end
  return false
end

local function bukaMenu()
  buka, panel, sel, tBuka, tMinta = true, false, 2, GetGameTimer(), 0
  N.TRIGGER_SCREENBLUR_FADE_IN(200.0)
  pakaiTablet()
end

local function tutupMenu()
  if not buka then return end
  buka, panel, tTutup = false, false, GetGameTimer()
  N.TRIGGER_SCREENBLUR_FADE_OUT(200.0)
  lepasTablet()
end

-- MAP: frontend bawaan dibuka LANGSUNG di layar peta; O / OPTIONS menutup seluruhnya, jadi tab setelan / keluar tidak terjangkau.
local function bukaPeta()
  peta = true
  tutupMenu()
  CreateThread(function()
    local ok, err = pcall(function()
      N.ACTIVATE_FRONTEND_MENU(native.joaat("FE_MENU_VERSION_MP_PAUSE"), false, -1)
      local t = GetGameTimer()
      while not ya(N.IS_PAUSE_MENU_ACTIVE()) and GetGameTimer() - t < 2000 do Wait(0) end
      Wait(150)
      N.PAUSE_MENUCEPTION_GO_DEEPER(0)
      t = GetGameTimer()
      while ya(N.IS_PAUSE_MENU_ACTIVE()) do
        if GetGameTimer() - t > 300 and (tekan(202, 2) or tekan(200, 2) or tekan(199, 2)) then N.SET_FRONTEND_ACTIVE(false) end
        Wait(0)
      end
    end)
    if not ok then log("roleplay pausemenu: peta galat: " .. tostring(err)); N.SET_FRONTEND_ACTIVE(false) end
    peta, tTutup = false, GetGameTimer()
  end)
end

---------------------------------------------------------------- gambar
local skala, geser, alfa = 1.0, 0.0, 1.0          -- animasi masuk / keluar (scale 0.9 + geser 30 px, seperti aslinya)
local function posisi(x, y, w, h, besar)
  local s = besar or 1.0
  local cx, cy = 960 + (x + w / 2 - 960) * skala, 540 + (y + h / 2 - 540) * skala + geser
  return cx / 1920, cy / 1080, w * skala * s / 1920, h * skala * s / 1080
end
local function kotak(x, y, w, h, r, g, b, a)
  local cx, cy, lw, lh = posisi(x, y, w, h)
  N.DRAW_RECT(cx, cy, lw, lh, r, g, b, math.floor((a or 255) * alfa))
end
local function teksGame(s, cx, y, sk)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(0.0, sk)
  N.SET_TEXT_COLOUR(255, 255, 255, math.floor(255 * alfa))
  N.SET_TEXT_CENTRE(true)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(s)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(cx / 1920, (y + geser) / 1080, 0)
end
-- gambar tekstur; kalau DLC belum termuat, kotak warna cadangan
local function gambar(nama, warna, label, besar)
  local k = PAUSEMENU_DATA.kotak[nama]
  local cx, cy, w, h = posisi(k[1], k[2], k[3], k[4], besar)
  if siap then
    N.DRAW_SPRITE(DICT, nama, cx, cy, w, h, 0.0, 255, 255, 255, math.floor(255 * alfa))
  else
    N.DRAW_RECT(cx, cy, w, h, warna[1], warna[2], warna[3], math.floor(230 * alfa))
    if label then teksGame(label, k[1] + k[3] / 2, k[2] + 6, 0.32) end
  end
end
-- tulisan font Anton dari tekstur huruf, rata tengah di cx; tinggi = tinggi baris CSS dalam piksel
local function tulis(s, cx, y, tinggi)
  if not siap then return teksGame(s, cx, y - 2, tinggi / 55) end
  local H = PAUSEMENU_DATA.huruf
  local f = tinggi / 96                           -- tekstur huruf: 64 px pada baris 96 px
  s = s:upper()
  local lebar = 0
  for i = 1, #s do
    local w = H[s:byte(i)]
    lebar = lebar + (w and (w - 16) or 16)
  end
  local x = cx - lebar * f / 2
  for i = 1, #s do
    local b = s:byte(i)
    local w = H[b]
    if w then
      local px, py, pw, ph = posisi(x - 8 * f, y, w * f, tinggi)
      N.DRAW_SPRITE(DICT, "g" .. b, px, py, pw, ph, 0.0, 255, 255, 255, math.floor(255 * alfa))
    end
    x = x + (w and (w - 16) or 16) * f
  end
end
local function diKotak(s, nama, tinggi)
  local t = PAUSEMENU_DATA.teks[nama]
  tulis(s, t[1] + t[3] / 2, t[2] + t[4] / 2 - tinggi / 2, tinggi)
end

local function dinas()
  local n, total = { [1] = 0, [2] = 0, [3] = 0 }, 1
  local function hitung(job, duty) if duty and n[job] then n[job] = n[job] + 1 end end
  hitung(JOB and JOB.job and JOB.job() or 0, JOB and JOB.duty and JOB.duty())
  local saya = tostring(ROLEPLAY.id())
  for _, p in ipairs(ROLEPLAY.papan()) do
    if tostring(p.id) ~= saya then total = total + 1; hitung(p.job, p.duty) end
  end
  return n, total
end

local function gambarMenu(now)
  if now - tDict > 500 then
    tDict = now
    N.REQUEST_STREAMED_TEXTURE_DICT(DICT, false)
    siap = ya(N.HAS_STREAMED_TEXTURE_DICT_LOADED(DICT))
  end
  local t = math.min(1, (now - (buka and tBuka or tTutup)) / ANIM_MS)
  if not buka then t = 1 - t end
  alfa, skala, geser = t, 0.9 + 0.1 * t, -30 * (1 - t)
  N.HIDE_HUD_AND_RADAR_THIS_FRAME()
  N.SET_SCRIPT_GFX_DRAW_ORDER(7)

  -- latar gelap biru penuh layar (tidak ikut animasi skala)
  if siap then N.DRAW_SPRITE(DICT, "latar", 0.5, 0.5, 1.0, 1.0, 0.0, 255, 255, 255, math.floor(255 * alfa))
  else N.DRAW_RECT(0.5, 0.5, 1.0, 1.0, 4, 24, 75, math.floor(150 * alfa)) end

  if panel then                                   -- panel Bindings
    N.DRAW_RECT(0.5, 0.5, 1.0, 1.0, 0, 0, 0, 235)
    gambar("panel", { 73, 73, 73 }, "O = KEMBALI  (daftar tombol muncul setelah paket pausemenu terpasang)")
    return
  end

  local job = JOB and JOB.job and JOB.job() or 0
  tulis(ROLEPLAY.nama() or "Warga", 960, PAUSEMENU_DATA.teks.nama[2], PAUSEMENU_DATA.teks.nama[4])
  gambar("job", { 0, 0, 0 })
  diKotak(job == 2 and "Mekanik" or job > 0 and JOB.namaJob(job) or "Pengangguran", "job", 19.5)

  gambar("cash", { 0, 128, 0 }, "UANG TUNAI")
  gambar("bank", { 0, 125, 125 }, "UANG BANK")
  local function uang(n) return math.floor(tonumber(n) or 0) .. "$" end
  local c, b = PAUSEMENU_DATA.teks.cash, PAUSEMENU_DATA.teks.bank
  tulis(uang(JOB and JOB.uang and JOB.uang()), c[1] + c[3] / 2, c[2] - 3, 19.5)
  tulis(uang(BANK and BANK.saldo and BANK.saldo()), b[1] + b[3] / 2, b[2] - 3, 19.5)

  gambar("bind", { 72, 86, 240 }, "TOMBOL", sel == 1 and 1.05 or 1.0)
  gambar("map", { 60, 180, 200 }, "PETA", sel == 2 and 1.05 or 1.0)

  local n, total = dinas()
  gambar("players", { 0, 0, 0 }, "PEMAIN ONLINE")
  diKotak(total .. " / " .. MAKS_PEMAIN, "players", 24)
  for _, k in ipairs({ { "police", { 38, 38, 80 }, "POLISI" }, { "ems", { 165, 25, 18 }, "MEDIS" }, { "mech", { 145, 96, 24 }, "MEKANIK" } }) do
    gambar(k[1], k[2], k[3])
    diKotak(n[JOB_ID[k[1]]] >= MIN_DINAS[k[1]] and "Tersedia" or "Tidak tersedia", k[1], 24)
  end
end

---------------------------------------------------------------- loop utama
local function langkah()
  local now = GetGameTimer()
  if peta then return 0 end
  -- pause bawaan dimatikan tiap frame
  for g = 0, 2 do
    N.DISABLE_CONTROL_ACTION(g, 199, true)
    N.DISABLE_CONTROL_ACTION(g, 200, true)
  end
  N.SET_PAUSE_MENU_ACTIVE(false)
  if ya(N.IS_PAUSE_MENU_ACTIVE()) then N.SET_FRONTEND_ACTIVE(false) end

  local options = tekan(199) or tekan(200)
  if not buka then
    if options and now - tTutup > ANIM_MS and not adaMenu() then bukaMenu(); suara("SELECT") end
  else
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    if now - tMinta > 3000 then tMinta = now; ROLEPLAY.mintaPapan() end
    if now - tBuka > ANIM_MS then
      if options then tutupMenu(); suara("BACK")
      elseif tekan(202) then
        suara("BACK")
        if panel then panel = false else tutupMenu() end
      elseif not panel then
        if tekan(174) and sel ~= 1 then sel = 1; suara("NAV_LEFT_RIGHT")
        elseif tekan(175) and sel ~= 2 then sel = 2; suara("NAV_LEFT_RIGHT")
        elseif tekan(201) then
          suara("SELECT")
          if sel == 1 then panel = true else bukaPeta() end
        end
      end
    end
  end
  if buka or (not peta and now - tTutup < ANIM_MS) then gambarMenu(now) end
  return 0
end

CreateThread(function()
  local mati, tCek = false, -10000                 -- saklar darurat dibaca tiap 3 detik saja
  while true do
    local jeda = 250
    if GetGameTimer() - tCek > 3000 then tCek = GetGameTimer(); mati = native.readfile("pausemenu_off") ~= nil end
    if ROLEPLAY and ROLEPLAY.aktif() and not mati then
      local ok, hasil = pcall(langkah)
      if ok then jeda = hasil
      else
        log("roleplay pausemenu: " .. tostring(hasil))
        pcall(tutupMenu)
        jeda = 1000
      end
    else
      tutupMenu()
    end
    Wait(jeda)
  end
end)
