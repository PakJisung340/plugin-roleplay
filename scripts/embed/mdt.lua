-- mdt.lua: tablet MDT polisi (tata letak mengikuti bub-mdt, GPL-3.0). Isi dan tampilan disusun mdt_server.py;
-- script ini hanya menggambar kotak/teks, menggerakkan kursor, membuka keyboard, dan memasang waypoint.
-- Buka: L1 + SEGITIGA > Menu polisi > Tablet MDT (Polisi yang sedang duty).
-- Tombol: analog = kursor, D-pad = lompat antar tombol, L1/R1 = ganti halaman, X = pilih, O = kembali / tutup.
local N = Native

local ULANG_MS, ULANG_MAKS = 1500, 3
local LEBAR_PX, TINGGI_PX = 1750, 900                  -- kanvas asli bub-mdt
local SX = 0.92 / LEBAR_PX
local SY = 0.92 * (16 / 9) / LEBAR_PX                   -- perbandingan sisi tetap sama di layar 16:9
local X0, Y0 = 0.04, (1 - TINGGI_PX * SY) / 2
local KECEPATAN = 1100                                  -- kursor, px kanvas per detik

local buka = false
local hal = nil                -- { kotak, teks, klik, balik }
local seq = 0
local tunggu = nil             -- { seq, paket, at, coba, potongan }
local mengetik = false
local galat = nil
local kx, ky = 875, 450        -- posisi kursor
local lalu = 0
local menu = 1                 -- halaman sidebar aktif (untuk L1/R1)

MDT = {}

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) or ya(N.IS_CONTROL_JUST_PRESSED(0, c)) end
-- job 1 = MDT polisi (mdt_server.py), job 3 = tablet medis (medis_server.py)
local function boleh()
  return ROLEPLAY ~= nil and ROLEPLAY.aktif() and JOB ~= nil and (JOB.job() == 1 or JOB.job() == 3) and JOB.duty()
end

function MDT.terbuka() return buka end

local function tutup() buka, hal, tunggu, galat = false, nil, nil, nil end

local function minta(cmd)
  if tunggu then return end                             -- satu permintaan sekaligus
  seq = seq + 1
  tunggu = { seq = tostring(seq), paket = seq .. " " .. cmd, at = GetGameTimer(), coba = 1, potongan = {} }
  galat = nil
  ROLEPLAY.kirimMDT(tunggu.paket)
end

function MDT.buka()
  if not boleh() then native.notify("Tablet hanya untuk Polisi / Medis yang sedang duty"); return end
  buka, hal, tunggu, menu = true, nil, nil, 1
  kx, ky, lalu = 875, 450, GetGameTimer()
  seq = math.max(seq, math.floor(GetGameTimer()) % 1000000000)
  ROLEPLAY.lapor(JOB.job(), JOB.duty(), ROLEPLAY.ping())   -- supaya server langsung tahu aku sedang duty
  minta("utama")
end

local function warna(hex)
  local v = tonumber(hex, 16) or 0
  return (v >> 16) & 255, (v >> 8) & 255, v & 255
end

-- logo Polri / Rumah Sakit: tekstur "polri" dan "rs" di dictionary kartu_id (tools/buat_tekstur_kartu.py), posisi di atas sidebar
local DICT = "kartu_id"
local function gambarLogo(nama)
  if nama == "rs" then                                   -- alas putih: logo biru terbaca, palang lama tertutup
    N.DRAW_RECT(X0 + 120 * SX, Y0 + 86 * SY, 150 * SX, 150 * SY, 255, 255, 255, 255)
  end
  if ya(N.HAS_STREAMED_TEXTURE_DICT_LOADED(DICT)) then
    N.DRAW_SPRITE(DICT, nama, X0 + 120 * SX, Y0 + 86 * SY, 150 * SX, 150 * SY, 0.0, 255, 255, 255, 255)
  else                                                   -- DLC kartu belum termuat
    N.REQUEST_STREAMED_TEXTURE_DICT(DICT, false)
  end
end

local function susun(isi)
  local h = { kotak = {}, teks = {}, klik = {}, balik = "-" }
  local notif, titik = nil, nil
  for b in isi:gmatch("[^\n]+") do
    local f = {}
    for v in (b .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = v end
    local j = f[1]
    local x, y = tonumber(f[2]) or 0, tonumber(f[3]) or 0
    if j == "R" then
      local w, t = tonumber(f[4]) or 0, tonumber(f[5]) or 0
      local r, g, bl = warna(f[6])
      h.kotak[#h.kotak + 1] = { X0 + (x + w / 2) * SX, Y0 + (y + t / 2) * SY, w * SX, math.max(t * SY, 0.0015), r, g, bl }
    elseif j == "S" then
      local r, g, bl = warna(f[5])
      h.teks[#h.teks + 1] = { X0 + x * SX, Y0 + y * SY, (tonumber(f[4]) or 17) / 48, r, g, bl, f[6] == "1", f[7] or "" }
    elseif j == "C" or j == "K" then
      local k = { x = x, y = y, w = tonumber(f[4]) or 0, h = tonumber(f[5]) or 0 }
      if j == "C" then k.cmd = f[6] else k.maks, k.cmd, k.ketik = math.tointeger(tonumber(f[6])) or 60, f[7], true end
      h.klik[#h.klik + 1] = k
    elseif j == "O" then h.balik = f[2]
    elseif j == "N" then notif = f[2]
    elseif j == "W" then titik = { x, y }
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
  hal, tunggu = h, nil
  if notif then native.notify(notif) end
  if titik then N.SET_NEW_WAYPOINT(titik[1] + 0.0, titik[2] + 0.0) end
end

local function tulis(s, x, y, skala, r, g, b, tengah)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(r, g, b, 255)
  N.SET_TEXT_CENTRE(tengah)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(s)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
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
        tulis(tostring(ext.teks) .. "_", 0.5, 0.915, 0.4, 255, 255, 255, true)
      end
    end
    local t = status == 1 and tostring(N.GET_ONSCREEN_KEYBOARD_RESULT() or "") or ""
    t = t:gsub("[^A-Za-z0-9 _.,%-]", ""):sub(1, baris.maks):match("^%s*(.-)%s*$")
    Wait(250)                                           -- O pembatal jangan sekalian menutup tablet
    mengetik = false
    if buka and t:match("%S") then minta(baris.cmd .. " " .. t) end
  end)
end

local function ditunjuk()
  if not hal then return nil end
  for i = #hal.klik, 1, -1 do                           -- yang digambar belakangan menang
    local k = hal.klik[i]
    if kx >= k.x and kx <= k.x + k.w and ky >= k.y and ky <= k.y + k.h then return k end
  end
end

-- D-pad: pindahkan kursor ke tombol terdekat pada arah itu
local function lompat(dx, dy)
  if not hal then return end
  local terbaik, nilai
  for _, k in ipairs(hal.klik) do
    local ax, ay = k.x + k.w / 2 - kx, k.y + k.h / 2 - ky
    local maju, samping = ax * dx + ay * dy, math.abs(ax * dy) + math.abs(ay * dx)
    if maju > 4 and (not nilai or maju + samping * 2.5 < nilai) then terbaik, nilai = k, maju + samping * 2.5 end
  end
  if terbaik then kx, ky = terbaik.x + terbaik.w / 2, terbaik.y + terbaik.h / 2 end
end

local function gantiHalaman(arah)
  if not hal or tunggu then return end
  local daftar = {}
  for _, k in ipairs(hal.klik) do if k.x == 14 then daftar[#daftar + 1] = k.cmd end end
  if #daftar == 0 then return end
  menu = (menu - 1 + arah) % #daftar + 1
  minta(daftar[menu])
end

local function gambar(k)
  if not hal then
    N.DRAW_RECT(0.5, 0.5, 0.92, TINGGI_PX * SY, 28, 29, 31, 255)
    tulis(galat or "Memuat MDT...", 0.5, 0.48, 0.5, 255, 255, 255, true)
    return
  end
  for _, q in ipairs(hal.kotak) do N.DRAW_RECT(q[1], q[2], q[3], q[4], q[5], q[6], q[7], 255) end
  if JOB.job() == 1 then gambarLogo("polri") elseif JOB.job() == 3 then gambarLogo("rs") end
  if k then                                             -- sorotan hover
    N.DRAW_RECT(X0 + (k.x + k.w / 2) * SX, Y0 + (k.y + k.h / 2) * SY, k.w * SX, k.h * SY, 255, 255, 255, 40)
  end
  for _, t in ipairs(hal.teks) do tulis(t[8], t[1], t[2], t[3], t[4], t[5], t[6], t[7]) end
  local status = tunggu and "Memuat..." or galat
  if status then tulis(status, 0.5, Y0 + TINGGI_PX * SY + 0.006, 0.34, 255, 220, 120, true) end
  local x, y = X0 + kx * SX, Y0 + ky * SY               -- kursor
  N.DRAW_RECT(x, y, 0.0076, 0.0136, 0, 0, 0, 255)
  N.DRAW_RECT(x, y, 0.0048, 0.0086, 255, 255, 255, 255)
end

local function gerak()
  local now = GetGameTimer()
  local dt = math.min(50, now - lalu) / 1000
  lalu = now
  local ax, ay = N.GET_DISABLED_CONTROL_NORMAL(0, 30), N.GET_DISABLED_CONTROL_NORMAL(0, 31)
  if math.abs(ax) < 0.15 then ax = 0 end
  if math.abs(ay) < 0.15 then ay = 0 end
  kx = math.max(0, math.min(LEBAR_PX, kx + ax * math.abs(ax) * KECEPATAN * dt))
  ky = math.max(0, math.min(TINGGI_PX, ky + ay * math.abs(ay) * KECEPATAN * dt))
end

local function jalan()
  if not boleh() or (KEMATIAN and KEMATIAN.sekarat) or (JOB.diborgol and JOB.diborgol()) then tutup(); return end
  N.DISABLE_ALL_CONTROL_ACTIONS(0)
  N.HIDE_HUD_AND_RADAR_THIS_FRAME()
  local now = GetGameTimer()
  if tunggu and now - tunggu.at > ULANG_MS then
    if tunggu.coba >= ULANG_MAKS then
      tunggu, galat = nil, "Server tidak menjawab. O tutup, X coba lagi."
    else
      tunggu.coba, tunggu.at = tunggu.coba + 1, now
      ROLEPLAY.kirimMDT(tunggu.paket)
    end
  end
  gerak()
  if tekan(172) then lompat(0, -1) end
  if tekan(173) then lompat(0, 1) end
  if tekan(174) then lompat(-1, 0) end
  if tekan(175) then lompat(1, 0) end
  local k = ditunjuk()
  gambar(k)
  if tekan(205) then gantiHalaman(-1) end
  if tekan(206) then gantiHalaman(1) end
  if tekan(202) then
    if hal and hal.balik ~= "-" and not galat then minta(hal.balik) else tutup() end
  elseif tekan(201) then
    if galat then minta("utama"); return end
    if not k or tunggu then return end
    if k.ketik then ketik(k) else
      if k.x == 14 then
        local i = 0
        for _, c in ipairs(hal.klik) do if c.x == 14 then i = i + 1; if c == k then menu = i end end end
      end
      minta(k.cmd)
    end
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
