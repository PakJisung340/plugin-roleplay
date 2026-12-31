-- notif.lua: pengganti NUI untuk resource pNotify (notifikasi) dan progressBars (bar progres) milik FiveM.
-- PS4 tidak punya NUI/HTML, jadi tampilannya ditiru dengan DRAW_RECT + teks bawaan game:
--   pNotify     : tema "metroui", layout "topRight" (kanan atas, lebar 325 px, jarak 20 px dari tepi), masuk/keluar
--                 geser dari kanan (gta_effects), garis timeout 3 px di bawah tiap notifikasi, maksimal 5 tampil sekaligus.
--   progressBars: bar 15% lebar layar, tinggi 30 px, di bawah tengah layar, latar hitam transparan + isi biru, teks putih.
--
-- Semua skrip lain otomatis ikut: native.notify(...) dialihkan ke sini (tidak lagi ke notifikasi sistem PS4 yang dibatasi 8x per sesi).
-- Jenis notifikasi (sukses / gagal / peringatan / info) ditebak dari isi teks, atau lewat kode warna: ~g~ sukses, ~r~ gagal, ~o~ / ~y~ peringatan.
--
-- Skrip lain:
--   NOTIF.kirim(teks, tipe, ms)   tipe: "success" | "error" | "warning" | "info" | "alert" (kosong = ditebak), ms = lama tampil (bawaan 5000)
--   NOTIF.kirim(teks, tipe, ms, "gta")  tema "gta" dari pNotify (latar gelap, garis warna di atas)
--   NOTIF.bersih()                hapus semua notifikasi
--   PROGRES.gambar(label, f)      gambar satu frame bar progres, f = 0..1 (dipanggil tiap frame oleh skrip yang menunggu)
--   PROGRES.mulai(ms, label)      bar berjalan sendiri selama ms (sama seperti startUI(time, text) di resource asli)
--   PROGRES.henti()  PROGRES.aktif()

local N = Native
local floor = math.floor
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end

---------------------------------------------------------------- pengaturan (satuan px pada layar 1920 x 1080)
local REF_W, REF_H = 1920, 1080
local FONT        = 4
local TEKS_LH     = 0.105          -- kalibrasi tinggi baris teks, sama dengan bank.lua / hud.lua
local SK          = 0.21 * 100 / 1080   -- skala teks per px tinggi layar 1080 (kalibrasi sama dengan bank.lua)

local TIMEOUT_MS  = 5000           -- pNotify: timeout bawaan
local MAKS_TAMPIL = 5              -- pNotify: SetQueueMax
local ANIM_MS     = 500            -- lama animasi masuk / keluar
local LEBAR       = 325            -- #noty_layout__topRight width
local MARGIN_ATAS, MARGIN_KANAN = 20, 20
local JARAK       = 8              -- margin 4px atas + 4px bawah antar notifikasi
local PADDING     = 8              -- .noty_body padding 0.5em
local UKURAN_TEKS = 16             -- font-size 16px
local TINGGI_BARIS = 20
local ALPHA       = 204            -- opacity 0.8 (gta_effects_open)

-- warna tema metroui: { latar r,g,b, teks r,g,b }
local WARNA = {
  success = { 0x31, 0x62, 0x00, 255, 255, 255 },
  error   = { 0x66, 0x06, 0x00, 255, 255, 255 },
  warning = { 0xcf, 0x56, 0x00, 255, 255, 255 },
  info    = { 0x1b, 0xa1, 0xe2, 255, 255, 255 },
  alert   = { 255, 255, 255, 0x1d, 0x1d, 0x1d },
}

-- warna garis atas tema gta (themes.css pNotify)
local GARIS_GTA = {
  success = { 0xa0, 0xb5, 0x5c }, error = { 0xca, 0x5a, 0x65 }, warning = { 0xe8, 0x9f, 0x3c },
  info = { 0x74, 0x73, 0xe8 }, alert = { 0xd1, 0xd1, 0xd1 },
}

---------------------------------------------------------------- gambar: dasar
local function nx(px) return px / REF_W end
local function ny(px) return px / REF_H end

local function R(x, y, w, h, r, g, b, a)         -- kotak berdasarkan sudut kiri-atas (px)
  if w <= 0 or h <= 0 then return end
  N.SET_SCRIPT_GFX_DRAW_ORDER(7)
  N.DRAW_RECT(nx(x + w / 2), ny(y + h / 2), nx(w), ny(h), floor(r), floor(g), floor(b), floor(a or 255))
end

local lebarCache, lebarJumlah = {}, 0
local function lebar(txt, f)
  local key = txt .. "|" .. f
  local c = lebarCache[key]
  if c then return c end
  local s = f * SK
  N.SET_TEXT_FONT(FONT)
  N.SET_TEXT_SCALE(0.0, s)
  N.BEGIN_TEXT_COMMAND_GET_SCREEN_WIDTH_OF_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(txt)
  local w = tonumber(N.END_TEXT_COMMAND_GET_SCREEN_WIDTH_OF_DISPLAY_TEXT(true))
  local px
  if not w or w <= 0 or w > 1 then px = #txt * f * 0.5 else px = w * REF_W end
  lebarJumlah = lebarJumlah + 1
  if lebarJumlah > 400 then lebarCache, lebarJumlah = {}, 0 end
  lebarCache[key] = px
  return px
end

-- teks: (x, yc) = kiri dan tengah vertikal (px); tengah = true -> x adalah titik tengah
local function T(txt, x, yc, f, r, g, b, a, tengah)
  if txt == "" then return end
  local s = f * SK
  N.SET_SCRIPT_GFX_DRAW_ORDER(7)
  N.SET_TEXT_FONT(FONT)
  N.SET_TEXT_SCALE(0.0, s)
  N.SET_TEXT_COLOUR(floor(r), floor(g), floor(b), floor(a or 255))
  if tengah then N.SET_TEXT_CENTRE(true) end
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(txt)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(nx(x), ny(yc) - s * TEKS_LH / 2, 0)
end

---------------------------------------------------------------- pNotify
NOTIF = {}
local aktif, antri = {}, {}

-- kode warna GTA (~g~ dst) dibaca dulu untuk menentukan jenis, lalu dibuang dari teks
local KODE_JENIS = { g = "success", r = "error", o = "warning", y = "warning", b = "info", s = "info" }

local POLA_GAGAL  = { "gagal", "tidak cukup", "tidak tersedia", "tidak ada pemain", "ditolak", "terlarang", "penuh",
                      "server mati", "tidak merespons", "tidak terbaca", "tidak terdeteksi", "tidak termuat", "tidak aktif",
                      "belum tersimpan", "nama minimal", "isi nama", "isi jumlah", "failed", "not enough", "error" }
local POLA_PERINGATAN = { "afk", "peringatan", "kritis", "sekarat", "kalibrasi", "menunggu", "diproses", "disabled", " off" }
local POLA_SUKSES = { "berhasil", "siap", "menyetor", "menarik", "transfer masuk", "dimuat", "sadar", "enabled", " on",
                      "ditambah", "menambah", "mengatur", "successful", "loaded", "masuk sesi" }

local function mengandung(s, daftar)
  for _, p in ipairs(daftar) do if s:find(p, 1, true) then return true end end
  return false
end

local function tebakJenis(teks)
  local k = teks:match("~(%a)~")
  if k and KODE_JENIS[k] then return KODE_JENIS[k] end
  local s = " " .. teks:lower() .. " "
  if mengandung(s, POLA_GAGAL) then return "error" end
  if mengandung(s, POLA_PERINGATAN) then return "warning" end
  if mengandung(s, POLA_SUKSES) then return "success" end
  return "info"
end

local function bungkus(teks, maxw, f)
  local out = {}
  for para in (teks .. "\n"):gmatch("(.-)\n") do
    local baris = ""
    for kata in para:gmatch("%S+") do
      local coba = baris == "" and kata or (baris .. " " .. kata)
      if baris ~= "" and lebar(coba, f or UKURAN_TEKS) > maxw then out[#out + 1] = baris; baris = kata else baris = coba end
    end
    out[#out + 1] = baris
  end
  while #out > 1 and out[#out] == "" do out[#out] = nil end
  while #out > 6 do out[#out] = nil end
  return out
end

local function buat(teks, tipe, ms, tema)
  teks = tostring(teks or "Empty Notification"):gsub("~n~", "\n"):sub(1, 256)
  local jenis = WARNA[tipe or ""] and tipe or tebakJenis(teks)
  teks = teks:gsub("~%a~", "")
  local baris = bungkus(teks, LEBAR - 2 * PADDING)
  return {
    baris = baris, tipe = jenis, ms = ms or TIMEOUT_MS, tema = tema,
    h = #baris * TINGGI_BARIS + 2 * PADDING,
    t0 = nil, y = nil,
  }
end

function NOTIF.kirim(teks, tipe, ms, tema)
  local n = buat(teks, tipe, ms, tema)
  if #aktif >= MAKS_TAMPIL then antri[#antri + 1] = n
  else n.t0 = GetGameTimer(); aktif[#aktif + 1] = n end
end

function NOTIF.bersih() aktif, antri = {}, {} end

local function ease(t)                         -- cubic-bezier(0.215, 0.61, 0.355, 1) ~ easeOutCubic
  t = 1 - t
  return 1 - t * t * t
end

local function gambarNotif(now)
  local target = MARGIN_ATAS
  for _, n in ipairs(aktif) do
    local umur = now - n.t0
    local geser, alpha = 0, 1
    if umur < ANIM_MS then                      -- masuk: geser dari kanan
      local e = ease(umur / ANIM_MS)
      geser, alpha = (1 - e) * (LEBAR + MARGIN_KANAN), e
    elseif umur > n.ms - ANIM_MS then           -- keluar: geser ke kanan
      local t = math.min(1, (umur - (n.ms - ANIM_MS)) / ANIM_MS)
      geser, alpha = t * t * (LEBAR + MARGIN_KANAN), 1 - t
    end
    n.y = n.y and (n.y + (target - n.y) * 0.25) or target
    local x = REF_W - MARGIN_KANAN - LEBAR + geser
    local w = WARNA[n.tipe]
    local a = ALPHA * alpha
    R(x - 2, n.y - 2, LEBAR + 4, n.h + 4, 0, 0, 0, 18 * alpha)                    -- box-shadow tipis
    local gta = n.tema == "gta"
    if gta then
      local g = GARIS_GTA[n.tipe]
      w = { 40, 40, 40, 255, 255, 255 }
      R(x, n.y, LEBAR, n.h, w[1], w[2], w[3], a)
      R(x, n.y, LEBAR, 2, g[1], g[2], g[3], a)
    else
      R(x, n.y, LEBAR, n.h, w[1], w[2], w[3], a)
    end
    for i, b in ipairs(n.baris) do
      T(b, x + PADDING, n.y + PADDING + TINGGI_BARIS * (i - 0.5), UKURAN_TEKS, w[4], w[5], w[6], 255 * alpha)
    end
    local sisa = math.max(0, 1 - umur / n.ms)                                      -- garis timeout 3 px
    if gta then R(x, n.y + n.h - 1, LEBAR * sisa, 1, 255, 255, 255, a)
    else R(x, n.y + n.h - 3, LEBAR * sisa, 3, 0, 0, 0, 51 * alpha) end
    target = target + n.h + JARAK
  end
end

local function urusNotif(now)
  for i = #aktif, 1, -1 do
    if now - aktif[i].t0 >= aktif[i].ms then table.remove(aktif, i) end
  end
  while #aktif < MAKS_TAMPIL and #antri > 0 do
    local n = table.remove(antri, 1)
    n.t0 = now
    aktif[#aktif + 1] = n
  end
end

---------------------------------------------------------------- pengumuman selayar (kirim_notif.bat)
local LAYAR_MS    = 6000           -- lama pengumuman tampil
local FADE_MS     = 500            -- lama teks muncul / hilang, sekaligus lama blur masuk / keluar
local layar, blurNyala = nil, false

local function blur(on)
  if on == blurNyala then return end
  blurNyala = on
  if on then N.TRIGGER_SCREENBLUR_FADE_IN(FADE_MS + 0.0)
  else N.TRIGGER_SCREENBLUR_FADE_OUT(FADE_MS + 0.0) end
end

function NOTIF.layar(pesan, ms, judul)
  pesan = tostring(pesan or ""):gsub("~%a~", "")
  layar = { baris = bungkus(pesan, 1500, 44), t0 = GetGameTimer(), ms = ms or LAYAR_MS, judul = judul or "PENGUMUMAN" }
  N.PLAY_SOUND_FRONTEND(-1, "CHECKPOINT_PERFECT", "HUD_MINI_GAME_SOUNDSET", true)
end

local function urusLayar(now)
  if not layar then return end
  local umur = now - layar.t0
  if umur >= layar.ms or (ROLEPLAY and not ROLEPLAY.aktif()) then layar = nil; blur(false); return end
  if ya(N.IS_PAUSE_MENU_ACTIVE()) then blur(false); return end
  local sisa = layar.ms - umur
  blur(sisa > FADE_MS)                                  -- blur mulai hilang bersamaan dengan teks
  local a = math.max(0, math.min(1, umur / FADE_MS, sisa / FADE_MS))
  N.HIDE_HUD_AND_RADAR_THIS_FRAME()
  R(0, 0, REF_W, REF_H, 0, 0, 0, 120 * a)
  local n = #layar.baris
  local y = REF_H / 2 - n * 32
  T(layar.judul, REF_W / 2, y - 80, 76, 255, 196, 0, 255 * a, true)
  R(REF_W / 2 - 220, y - 22, 440, 4, 255, 196, 0, 255 * a)
  for i, b in ipairs(layar.baris) do
    T(b, REF_W / 2, y + 64 * (i - 0.5), 44, 255, 255, 255, 255 * a, true)
  end
end

---------------------------------------------------------------- progressBars
PROGRES = {}
local prog = nil                               -- { t0, ms, label }

-- #pbar_outerdiv: kiri 42.5%, lebar 15%, tinggi 30 px, margin-top 45.5% (dari lebar) -> y = 873 px pada 1920 x 1080
function PROGRES.gambar(label, f)
  f = math.max(0, math.min(1, tonumber(f) or 0))
  local w, h = REF_W * 0.15, 30
  local x, y = REF_W * 0.425, REF_W * 0.455
  R(x, y, w, h, 0, 0, 0, 64)                   -- rgba(0,0,0,0.25)
  R(x, y, w * f, h, 0, 161, 255, 242)          -- rgba(0,161,255,0.95)
  T(tostring(label or ""), x + w / 2, y + h / 2, 17, 255, 255, 255, 255, true)
end

function PROGRES.mulai(ms, label) prog = { t0 = GetGameTimer(), ms = math.max(1, tonumber(ms) or 1000), label = label } end
function PROGRES.henti() prog = nil end
function PROGRES.aktif() return prog ~= nil end

-- nama yang sama dengan resource asli (progressBars/client.lua), kalau ada skrip lain yang memanggilnya
function startUI(time, text) PROGRES.mulai(time, text) end

---------------------------------------------------------------- semua notifikasi lewat sini
local asli = native.notify
native.notify = function(s)
  local ok = pcall(NOTIF.kirim, s)
  if not ok and asli then pcall(asli, s) end
end

CreateThread(function()
  while true do
    local now = GetGameTimer()
    urusNotif(now)
    urusLayar(now)
    if prog and now - prog.t0 >= prog.ms then prog = nil end
    if #aktif > 0 or prog then
      if not ya(N.IS_PAUSE_MENU_ACTIVE()) then
        gambarNotif(now)
        if prog then PROGRES.gambar(prog.label, (now - prog.t0) / prog.ms) end
      end
    end
    Wait(0)
  end
end)
