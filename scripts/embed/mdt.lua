-- mdt.lua: tablet MDT polisi (port bub-mdt, GPL-3.0). Semua data dan isi halaman datang dari mdt_server.py lewat relay;
-- script ini hanya menampilkan halaman, mengirim pilihan, membuka keyboard, dan memasang waypoint.
-- Buka: L1 + SEGITIGA > Menu polisi > Tablet MDT (Polisi yang sedang duty).
-- Tombol: D-pad atas/bawah pilih, X ok, O kembali / tutup.
local N = Native

local TAMPIL = 14              -- baris yang muat di layar
local ULANG_MS, ULANG_MAKS = 1500, 3

local buka = false
local hal = nil                -- { judul, induk, baris = { {jenis, teks, cmd, maks} } }
local sel, atas = 1, 1
local seq = 0
local tunggu = nil             -- { seq, paket, at, coba, potongan, jumlah }
local mengetik = false
local galat = nil

MDT = {}

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) or ya(N.IS_CONTROL_JUST_PRESSED(0, c)) end
local function boleh() return ROLEPLAY ~= nil and ROLEPLAY.aktif() and JOB ~= nil and JOB.job() == 1 and JOB.duty() end

function MDT.terbuka() return buka end

local function tutup() buka, hal, tunggu, galat = false, nil, nil, nil end

local function minta(cmd)
  if tunggu then return end                           -- satu permintaan sekaligus
  seq = seq + 1
  tunggu = { seq = tostring(seq), paket = seq .. " " .. cmd, at = GetGameTimer(), coba = 1, potongan = {} }
  galat = nil
  ROLEPLAY.kirimMDT(tunggu.paket)
end

function MDT.buka()
  if not boleh() then native.notify("MDT hanya untuk Polisi yang sedang duty"); return end
  buka, hal, tunggu = true, nil, nil
  seq = math.max(seq, math.floor(GetGameTimer()) % 1000000000)
  ROLEPLAY.lapor(JOB.job(), JOB.duty(), ROLEPLAY.ping())   -- supaya server langsung tahu aku sedang duty
  minta("utama")
end

local function susun(isi)
  local h = { judul = "MDT", baris = {} }
  local notif, titik = nil, nil
  for b in isi:gmatch("[^\n]+") do
    local f = {}
    for v in (b .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = v end
    local j = f[1]
    if j == "J" then h.judul = f[2] or ""
    elseif j == "P" then h.induk = f[2]
    elseif j == "T" then h.baris[#h.baris + 1] = { jenis = j, teks = f[2] or "" }
    elseif j == "B" or j == "K" then
      h.baris[#h.baris + 1] = { jenis = j, teks = f[2] or "", cmd = f[3], maks = math.tointeger(tonumber(f[4])) or 60 }
    elseif j == "N" then notif = f[2]
    elseif j == "W" then titik = { tonumber(f[2]), tonumber(f[3]) }
    end
  end
  return h, notif, titik
end

-- dipanggil roleplay.lua untuk paket "i": "<seq> <potongan>/<jumlah>\n<baris>"
function MDT.terima(d)
  local s, i, n, isi = d:match("^(%d+) (%d+)/(%d+)\n(.*)$")
  if not (buka and tunggu and s == tunggu.seq) then return end
  i, n = tonumber(i), tonumber(n)
  tunggu.potongan[i] = isi
  for k = 1, n do if not tunggu.potongan[k] then return end end
  local h, notif, titik = susun(table.concat(tunggu.potongan, "", 1, n))
  local samaHalaman = hal and hal.judul == h.judul
  hal, tunggu = h, nil
  if not samaHalaman then
    sel = 1
    for k, it in ipairs(h.baris) do if it.jenis ~= "T" then sel = k; break end end
  end
  sel = math.max(1, math.min(sel, #h.baris))
  atas = math.max(1, sel - TAMPIL + 1)
  if notif then native.notify(notif) end
  if titik and titik[1] and titik[2] then N.SET_NEW_WAYPOINT(titik[1] + 0.0, titik[2] + 0.0) end
end

local function ketik(baris)
  mengetik = true
  CreateThread(function()
    N.DISPLAY_ONSCREEN_KEYBOARD(0, "FMMC_KEY_TIP8", "", "", "", "", "", baris.maks)
    local ext = KETIK_EXT
    local status = 0
    while status == 0 do
      N.DISABLE_ALL_CONTROL_ACTIONS(0)
      Wait(0)
      status = N.UPDATE_ONSCREEN_KEYBOARD()
      if ext and status == 0 then                       -- keyboard external: tidak ada kotak bawaan game
        N.DRAW_RECT(0.5, 0.93, 0.5, 0.05, 0, 0, 0, 230)
        N.SET_TEXT_FONT(4); N.SET_TEXT_SCALE(0.4, 0.4); N.SET_TEXT_COLOUR(255, 255, 255, 255); N.SET_TEXT_CENTRE(true)
        N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
        N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(tostring(ext.teks) .. "_")
        N.END_TEXT_COMMAND_DISPLAY_TEXT(0.5, 0.915)
      end
    end
    local t = status == 1 and tostring(N.GET_ONSCREEN_KEYBOARD_RESULT() or "") or ""
    t = t:gsub("[^A-Za-z0-9 _.,%-]", ""):sub(1, baris.maks):match("^%s*(.-)%s*$")
    Wait(250)                                           -- O pembatal jangan sekalian menutup tablet
    mengetik = false
    if buka and t:match("%S") then minta(baris.cmd .. " " .. t) end
  end)
end

local function teks(s, x, y, skala, r, g, b)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(r, g, b, 255)
  N.SET_TEXT_CENTRE(false)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(s)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

local function gambar()
  N.DRAW_RECT(0.5, 0.5, 0.52, 0.76, 12, 18, 32, 235)
  N.DRAW_RECT(0.5, 0.15, 0.52, 0.06, 25, 70, 150, 255)
  teks(hal and hal.judul or "MDT KEPOLISIAN", 0.25, 0.128, 0.55, 255, 255, 255)
  local b = hal and hal.baris or {}
  for i = atas, math.min(#b, atas + TAMPIL - 1) do
    local it, y = b[i], 0.195 + (i - atas) * 0.04
    if i == sel and it.jenis ~= "T" then
      N.DRAW_RECT(0.5, y + 0.017, 0.50, 0.037, 230, 235, 245, 255)
      teks(it.teks, 0.255, y, 0.38, 10, 10, 10)
    elseif it.jenis == "T" then
      teks(it.teks, 0.255, y, 0.36, 170, 190, 220)
    else
      teks(it.teks, 0.255, y, 0.38, 255, 255, 255)
    end
  end
  local bawah = tunggu and "Memuat..." or galat
      or ("X pilih    O " .. ((hal and hal.induk) and "kembali" or "tutup") .. ((#b > TAMPIL) and "    (" .. sel .. "/" .. #b .. ")" or ""))
  teks(bawah, 0.255, 0.835, 0.34, 200, 200, 200)
end

-- atas / bawah melompat antar baris; baris teks ikut tergulung supaya bisa dibaca
local function geser(arah)
  local n = hal and #hal.baris or 0
  if n == 0 then return end
  sel = (sel - 1 + arah) % n + 1
  if sel < atas then atas = sel elseif sel > atas + TAMPIL - 1 then atas = sel - TAMPIL + 1 end
end

local function jalan()
  if not boleh() or (KEMATIAN and KEMATIAN.sekarat) or (JOB.diborgol and JOB.diborgol()) then tutup(); return end
  N.DISABLE_ALL_CONTROL_ACTIONS(0)
  local now = GetGameTimer()
  if tunggu and now - tunggu.at > ULANG_MS then
    if tunggu.coba >= ULANG_MAKS then
      tunggu, galat = nil, "Server tidak menjawab. O untuk tutup, X untuk coba lagi."
    else
      tunggu.coba, tunggu.at = tunggu.coba + 1, now
      ROLEPLAY.kirimMDT(tunggu.paket)
    end
  end
  gambar()
  if tekan(172) then geser(-1) end
  if tekan(173) then geser(1) end
  if tekan(202) then
    if hal and hal.induk and not galat then minta(hal.induk) else tutup() end
  elseif tekan(201) then
    if galat then minta("utama"); return end
    local it = hal and hal.baris[sel]
    if not it or tunggu then return end
    if it.jenis == "B" then minta(it.cmd) elseif it.jenis == "K" then ketik(it) end
  end
end

-- selama tablet terbuka, script lain (inventory, menu, dll) menganggap menu job sedang terbuka
if JOB and JOB.menuTerbuka then
  local menuJob = JOB.menuTerbuka
  JOB.menuTerbuka = function() return buka or menuJob() end
end

CreateThread(function()
  local lapsErr = false
  while true do
    if buka and not mengetik then
      local ok, e = pcall(jalan)
      if not ok then
        tutup()
        if not lapsErr then lapsErr = true; log("roleplay mdt: " .. tostring(e)) end
      end
    end
    Wait(0)
  end
end)
