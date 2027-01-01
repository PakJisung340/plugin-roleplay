-- boombox.lua: boombox untuk memutar lagu dari link YouTube.
--   R3 -> Animasi -> PROP -> Boombox. Selama membawanya: D-pad KANAN = putar lagu / taruh / matikan.
--   Di dekat boombox milik sendiri yang sudah ditaruh: D-pad KANAN = putar lagu / matikan / ambil.
-- Lagunya diunduh dan dikirim oleh server (boombox_server.py) lewat jalur suara voice chat, jadi terdengar di
-- headset / speaker controller oleh semua pemain di sekitar boombox.
--   PS4 -> relay : "MABAR1z<id> <k | x | t x y z h | a | s | u <link>>"
--   relay -> PS4 : "MABAR1z<no> <milik> <ditaruh> <status 0|1|2> <detik> <durasi> <x> <y> <z> <h> <judul>"
--                  "MABAR1z<no> hapus"
local N = Native
local MODEL = "prop_boombox_01"
local KANAN, ATAS, BAWAH, PILIH, BATAL = 175, 172, 173, 201, 202
local JARAK_PAKAI, JARAK_INFO = 2.0, 20.0
local KEDALUWARSA_MS, DENYUT_MS = 4000, 2000
local MAKS_LINK = 120

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function kirim(s) if ROLEPLAY and ROLEPLAY.kirimBoombox then ROLEPLAY.kirimBoombox(s) end end
local function membawa() return LUCKY_MENU ~= nil and LUCKY_MENU.emote() == "boombox" end

local daftar = {}              -- no -> data boombox dari server (+ objek lokal kalau ditaruh)
local menu = nil               -- { sel = n, pilihan = {...} } selama menu kecil terbuka
local mengetik = false
local dekatKu = nil            -- boombox milikku yang ditaruh dan ada di dekatku
local denyutAt, dulu = 0, false
local statusCatat
local bufHapus = native.alloc(4)
log("boombox jejak: script dimuat")

BOOMBOX = {}
function BOOMBOX.terbuka() return menu ~= nil or mengetik end
-- true = D-pad kanan sedang dipakai boombox, jadi aksi lain (ATM, job, dealer) jangan ikut jalan
function BOOMBOX.pakaiKanan() return menu ~= nil or mengetik or membawa() or dekatKu ~= nil end

local function hapusObjek(b)
  local o = b.objek
  b.objek = nil
  if ada(o) then
    log("boombox jejak: hapus objek")
    N.SET_ENTITY_AS_MISSION_ENTITY(o, true, true)
    native.poke(bufHapus, "i32", o)
    N.DELETE_OBJECT(bufHapus)
  end
end

function BOOMBOX.terima(isi)
  local no, sisa = tostring(isi):match("^(%d+) (.*)$")
  if not no then return end
  if sisa == "hapus" then
    if daftar[no] then hapusObjek(daftar[no]); daftar[no] = nil end
    return
  end
  local milik, taruh, st, detik, durasi, x, y, z, h, judul =
    sisa:match("^([01]) ([01]) ([012]) (%d+) (%d+) (%S+) (%S+) (%S+) (%S+) ?(.*)$")
  x, y, z, h = tonumber(x), tonumber(y), tonumber(z), tonumber(h)
  if not (milik and x and y and z and h) then return end
  if not daftar[no] then log("boombox jejak: data pertama dari server diterima") end
  local b = daftar[no] or {}
  daftar[no] = b
  b.milik, b.taruh, b.status = milik == "1", taruh == "1", tonumber(st)
  b.detik, b.durasi = tonumber(detik), tonumber(durasi)
  b.x, b.y, b.z, b.h = x, y, z, h
  b.judul, b.terimaAt = (judul or ""):gsub("~", ""):sub(1, 60), GetGameTimer()
end

---------------------------------------------------------------- objek boombox yang ditaruh
local function buatObjek(b)
  local mdl = native.joaat(MODEL)
  log("boombox jejak: minta model")
  N.REQUEST_MODEL(mdl)
  if not ya(N.HAS_MODEL_LOADED(mdl)) then return end        -- dicoba lagi putaran berikutnya
  log("boombox jejak: buat objek")
  local o = N.CREATE_OBJECT(mdl, b.x, b.y, b.z, false, false, false)
  if not ada(o) then return end
  N.SET_ENTITY_HEADING(o, b.h)
  pcall(N.PLACE_OBJECT_ON_GROUND_PROPERLY, o)
  N.FREEZE_ENTITY_POSITION(o, true)
  b.objek, b.ox, b.oy, b.oz = o, b.x, b.y, b.z
  log("boombox jejak: objek selesai")
end

CreateThread(function()
  while true do
    local now = GetGameTimer()
    for no, b in pairs(daftar) do
      if not aktif() or now - b.terimaAt > KEDALUWARSA_MS then
        hapusObjek(b); daftar[no] = nil
      elseif not b.taruh then
        hapusObjek(b)                                       -- sedang dibawa: prop-nya dari emote
      else
        if b.objek and (not ada(b.objek) or b.ox ~= b.x or b.oy ~= b.y or b.oz ~= b.z) then hapusObjek(b) end
        if not b.objek then buatObjek(b) end
      end
    end
    Wait(250)
  end
end)

---------------------------------------------------------------- aksi
-- ambil ID video (11 karakter) dari bentuk link apa pun, lalu susun ulang jadi link baku
local function rapikan(link)
  local kecil = link:lower()                               -- huruf besar otomatis di "Https" / "Youtu.be" tidak masalah
  if not kecil:find("youtu", 1, true) then return nil end
  for _, pola in ipairs({ "youtu%.be/", "[?&]v=", "/shorts/", "/live/", "/embed/" }) do
    local _, akhir = kecil:find(pola)
    if akhir then
      local id = link:sub(akhir + 1):match("^[%w_%-]+")     -- ID diambil dari teks asli (huruf besar/kecil berarti)
      if id and #id == 11 then return "https://www.youtube.com/watch?v=" .. id end
    end
  end
  return nil
end

local function mintaLink()
  mengetik = true
  CreateThread(function()
    local ok, err = pcall(function()
      log("boombox jejak: buka keyboard")
      N.DISPLAY_ONSCREEN_KEYBOARD(0, "FMMC_KEY_TIP8", "", "", "", "", "", MAKS_LINK)
      local status = 0
      while status == 0 do
        N.DISABLE_ALL_CONTROL_ACTIONS(0)
        Wait(0)
        status = N.UPDATE_ONSCREEN_KEYBOARD()
      end
      log("boombox jejak: keyboard ditutup")
      if status ~= 1 then return end
      local link = tostring(N.GET_ONSCREEN_KEYBOARD_RESULT() or ""):gsub("%s", ""):sub(1, MAKS_LINK)
      if link == "" then return end
      log("boombox jejak: terbaca [" .. link .. "]")
      local baku = rapikan(link)
      if not baku then native.notify("link tidak lengkap / bukan YouTube:\n" .. link:gsub("~", "-")) return end
      link = baku
      kirim("u " .. link)
      log("boombox jejak: link terkirim")
      native.notify("memuat lagu, tunggu sebentar...")
    end)
    if not ok then log("boombox: keyboard: " .. tostring(err)) end
    mengetik = false
  end)
end

local function taruh()
  log("boombox jejak: taruh")
  local ped = N.PLAYER_PED_ID()
  local x, y, z = N.GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS(ped, 0.0, 0.8, -0.95)
  local paket = string.format("t %.2f %.2f %.2f %.1f", x, y, z, N.GET_ENTITY_HEADING(ped))
  dulu = false                      -- jangan dianggap "disimpan" saat emote berhenti
  LUCKY_MENU.hentikan()
  CreateThread(function()
    for _ = 1, 3 do kirim(paket); Wait(150) end             -- UDP bisa hilang
  end)
end

local function ambil()
  log("boombox jejak: ambil")
  dekatKu = nil
  CreateThread(function()
    for _ = 1, 3 do kirim("a"); Wait(120) end
    LUCKY_MENU.mainkan("boombox")
  end)
end

local function milikku()
  for _, b in pairs(daftar) do if b.milik then return b end end
end

local function bukaMenu()
  log("boombox jejak: buka menu")
  local p = { { "Putar lagu (link YouTube)", mintaLink } }
  local b = milikku()
  if b and b.status > 0 then p[#p + 1] = { "Matikan lagu", function() kirim("s") end } end
  if membawa() then p[#p + 1] = { "Taruh boombox", taruh }
  else p[#p + 1] = { "Ambil boombox", ambil } end
  menu = { sel = 1, pilihan = p, bawa = membawa(), mulai = GetGameTimer() }
end

---------------------------------------------------------------- gambar
local function teks(s, x, y, skala, r, g, b)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(0.0, skala)
  N.SET_TEXT_COLOUR(r or 255, g or 255, b or 255, 255)
  N.SET_TEXT_CENTRE(true)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(s)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y, 0)
end

local function waktu(d) return string.format("%d:%02d", d // 60, d % 60) end

local function gambarLagu(b)
  N.DRAW_RECT(0.5, 0.068, 0.30, 0.082, 0, 0, 0, 150)
  if b.status == 1 then
    teks("BOOMBOX", 0.5, 0.033, 0.32, 0, 190, 255)
    teks("Memuat lagu...", 0.5, 0.062, 0.36)
    return
  end
  local detik = math.min(b.durasi, b.detik + (GetGameTimer() - b.terimaAt) // 1000)
  local porsi = b.durasi > 0 and detik / b.durasi or 0.0
  teks("SEDANG DIPUTAR   " .. waktu(detik) .. " / " .. waktu(b.durasi), 0.5, 0.030, 0.30, 0, 190, 255)
  teks(b.judul, 0.5, 0.054, 0.34)
  N.DRAW_RECT(0.5, 0.096, 0.28, 0.006, 80, 80, 80, 220)
  N.DRAW_RECT(0.36 + 0.14 * porsi, 0.096, 0.28 * porsi, 0.006, 0, 160, 255, 255)
end

local function gambarMenu()
  local n = #menu.pilihan
  N.DRAW_RECT(0.82, 0.5, 0.22, 0.05 * n + 0.08, 0, 0, 0, 170)
  local atas = 0.5 - 0.025 * n
  teks("BOOMBOX", 0.82, atas - 0.035, 0.40, 0, 190, 255)
  for i, p in ipairs(menu.pilihan) do
    local y = atas + (i - 1) * 0.05
    if i == menu.sel then N.DRAW_RECT(0.82, y + 0.025, 0.21, 0.046, 0, 144, 255, 160) end
    teks(p[1], 0.82, y + 0.008, 0.36)
  end
  teks("X = pilih    O = tutup", 0.82, atas + n * 0.05 + 0.006, 0.26, 200, 200, 200)
end

---------------------------------------------------------------- putaran utama
local function bolehTombol()
  if KEMATIAN and KEMATIAN.sekarat then return false end
  if ya(N.IS_PAUSE_MENU_ACTIVE()) then return false end
  if ya(N.IS_PED_IN_ANY_VEHICLE(N.PLAYER_PED_ID(), false)) then return false end
  if JOB and JOB.diborgol and JOB.diborgol() then return false end
  for _, m in ipairs({ { RADIO, "terbuka" }, { INVENTORY, "terbuka" }, { JISUNG_ADMIN, "terbuka" }, { OBROLAN, "sibuk" },
                       { BANK, "terbuka" }, { JOB, "menuTerbuka" }, { LUCKY_MENU, "terbuka" } }) do
    local t = m[1]
    if t and t[m[2]] and t[m[2]]() then return false end
  end
  return true
end

local function frame()
  local now = GetGameTimer()
  local bawa = membawa()
  if bawa and now - denyutAt >= DENYUT_MS then denyutAt = now; kirim("k") end
  if dulu and not bawa then                                  -- emote dihentikan: boombox disimpan, lagu mati
    CreateThread(function() for _ = 1, 3 do kirim("x"); Wait(150) end end)
  end
  if bawa and not dulu then denyutAt = now; kirim("k"); native.notify("D-pad kanan: menu boombox") end
  dulu = bawa

  local px, py, pz = N.GET_ENTITY_COORDS(N.PLAYER_PED_ID(), true)
  local lagu, jarakLagu, dekat = nil, JARAK_INFO, nil
  for _, b in pairs(daftar) do
    local d
    if b.milik and bawa then d = 0.0
    else
      local dx, dy, dz = b.x - px, b.y - py, b.z - pz
      d = math.sqrt(dx * dx + dy * dy + dz * dz)
    end
    if b.milik and b.status > 0 and d < jarakLagu then lagu, jarakLagu = b, d end   -- info lagu hanya untuk yang menyetel
    if b.milik and b.taruh and d <= JARAK_PAKAI then dekat = b end
  end
  dekatKu = (not bawa) and dekat or nil
  if lagu and lagu.status ~= statusCatat then            -- hanya saat status berubah, bukan tiap frame
    statusCatat = lagu.status
    log("boombox jejak: status lagu " .. tostring(statusCatat) .. (statusCatat == 2 and " (audio mulai)" or " (memuat)"))
  end
  if lagu then gambarLagu(lagu) end

  if menu then
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    gambarMenu()
    if not bolehTombol() or menu.bawa ~= bawa or (not bawa and not dekatKu) then menu = nil return end
    if now - menu.mulai < 200 then return end
    local n = #menu.pilihan
    if tekan(ATAS) then menu.sel = (menu.sel - 2) % n + 1 end
    if tekan(BAWAH) then menu.sel = menu.sel % n + 1 end
    if tekan(BATAL) then menu = nil
    elseif tekan(PILIH) then
      local aksi = menu.pilihan[menu.sel][2]
      menu = nil
      aksi()
    end
  elseif not mengetik and (bawa or dekatKu) then
    if dekatKu then teks("D-pad kanan: boombox", 0.5, 0.90, 0.34) end
    if tekan(KANAN) and not ya(N.IS_DISABLED_CONTROL_PRESSED(0, 205)) and bolehTombol() then bukaMenu() end
  end
end

CreateThread(function()
  while true do
    if aktif() then
      local ok, err = pcall(frame)
      if not ok then menu = nil; log("boombox: " .. tostring(err)); Wait(1000) end
    else
      menu, dekatKu, dulu = nil, nil, false
    end
    Wait(0)
  end
end)
