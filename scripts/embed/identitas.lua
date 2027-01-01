-- identitas.lua: formulir pendaftaran identitas (port esx_identity ESX-Org, GPL v3) tampilan sama dengan aslinya (teks Indonesia), kontrol stik.
--   D-pad atas/bawah pilih, X ketik isian / Buat, kiri/kanan pilih Laki-laki/Perempuan. Wajib diisi, tidak bisa ditutup.
-- Dipanggil roleplay.lua: IDENTITAS.daftar(male, ganti) -> nama, lahir (angka YYYYMMDD), tinggi (cm), male
--   ganti(male) = pasang model karakter baru; tanpa ganti (karakter lama) jenis kelamin terkunci
local N = Native
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end

-- ukuran mengikuti style.css esx_identity (satuan px pada layar 1280 x 720)
local REF_W, REF_H = 1280, 720
local DW = 320                               -- .dialog: width 300 + padding 10
local DX, DY = (REF_W - DW) / 2, 8           -- di tengah, menempel atas
local DH = 301

local function kotak(x, y, w, h, r, g, b, a)
  N.DRAW_RECT((x + w / 2) / REF_W, (y + h / 2) / REF_H, w / REF_W, h / REF_H, r, g, b, a or 255)
end

-- (x, cy) = posisi px; cy = tengah baris teks
local function teks(s, x, cy, px, warna, tengah)
  local skala = px * 21 / REF_H
  N.SET_TEXT_FONT(0)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(warna, warna, warna, 255)
  N.SET_TEXT_CENTRE(tengah == true)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(s)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x / REF_W, cy / REF_H - skala * 0.105 / 2)
end

local function bingkai(x, y, w, h, t, r, g, b)
  kotak(x, y, w, t, r, g, b); kotak(x, y + h - t, w, t, r, g, b)
  kotak(x, y, t, h, r, g, b); kotak(x + w - t, y, t, h, r, g, b)
end

local function bulat(cx, cy, d, r, g, b)
  local n = 7
  for i = 0, n - 1 do
    local dy = (i + 0.5) / n * 2 - 1
    local w = d * math.sqrt(1 - dy * dy)
    kotak(cx - w / 2, cy - d / 2 + i * d / n, w, d / n, r, g, b)
  end
end

local function radio(cx, cy, dipilih, fokus)
  if fokus then bulat(cx, cy, 19, 80, 107, 230) end
  bulat(cx, cy, 13, 118, 118, 118)
  bulat(cx, cy, 10, 255, 255, 255)
  if dipilih then bulat(cx, cy, 7, 0, 117, 255) end
end

-- isian: { placeholder, nilai }; sel: 1-4 isian, 5 jenis kelamin, 6 tombol Create
local function gambar(isian, male, sel)
  for i = 12, 1, -1 do                        -- box-shadow 0 0 50px #000
    local s = i * 4
    kotak(DX - s, DY - s, DW + s * 2, DH + s * 2, 0, 0, 0, 10)
  end
  kotak(DX, DY, DW, DH, 241, 241, 241, 230)
  kotak(DX + 10, DY + 15, 299, 57, 80, 107, 230)              -- h1
  teks("Daftar", DX + 159.5, DY + 43.5, 32, 255, true)
  for i, f in ipairs(isian) do
    local y = DY + 93 + (i - 1) * 35
    kotak(DX + 10, y, 310, 33, 255, 255, 255)
    if sel == i then bingkai(DX + 10, y, 310, 33, 2, 0, 0, 0)
    else bingkai(DX + 10, y, 310, 33, 1, 118, 118, 118) end
    local kosong = f[2] == ""
    teks(kosong and f[1] or f[2], DX + 165, y + 16.5, 13.5, kosong and 117 or 0, true)
  end
  local ry = DY + 242
  radio(DX + 62, ry, male, sel == 5 and male)
  teks("Laki-laki", DX + 73, ry, 16, 0)
  radio(DX + 167, ry, not male, sel == 5 and not male)
  teks("Perempuan", DX + 178, ry, 16, 0)
  if sel == 6 then kotak(DX + 8, DY + 254, 304, 39, 0, 0, 0) end
  kotak(DX + 10, DY + 256, 300, 35, 80, 107, 230)             -- button
  teks("Buat", DX + 160, DY + 273.5, 13.5, 255, true)
end

-- hanya huruf, diawali huruf besar. nil = tidak sah
local function rapikan(s)
  s = tostring(s or ""):match("^%s*(.-)%s*$")
  if #s < 2 or #s > 13 or not s:match("^%a+$") then return nil end
  return s:sub(1, 1):upper() .. s:sub(2):lower()
end

local function ketik(awal, maks)
  N.DISPLAY_ONSCREEN_KEYBOARD(0, "FMMC_KEY_TIP8", "", awal or "", "", "", "", maks or 13)
  local status = 0
  while status == 0 do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    N.HIDE_HUD_AND_RADAR_THIS_FRAME()
    Wait(0)
    status = N.UPDATE_ONSCREEN_KEYBOARD()
  end
  if status == 1 then return tostring(N.GET_ONSCREEN_KEYBOARD_RESULT() or "") end
end

local function hariMaks(b, t)
  if b == 2 then return (t % 4 == 0 and (t % 100 ~= 0 or t % 400 == 0)) and 29 or 28 end
  return (b == 4 or b == 6 or b == 9 or b == 11) and 30 or 31
end

IDENTITAS = {}

-- "YYYY-MM-DD" -> angka YYYYMMDD; nil = tidak sah
local function bacaLahir(s)
  local t, b, h = tostring(s):match("^(%d%d%d%d)%-(%d%d?)%-(%d%d?)$")
  t, b, h = tonumber(t), tonumber(b), tonumber(h)
  if not t or t < 1940 or t > 2008 or b < 1 or b > 12 or h < 1 or h > hariMaks(b, t) then return nil end
  return t * 10000 + b * 100 + h
end

function IDENTITAS.daftar(male, ganti)
  local isian = {
    { "Nama depan", "" },
    { "Nama belakang", "" },
    { "Tanggal lahir (TTTT-BB-HH)", "" },
    { "Tinggi badan (140-200 cm)", "" },
  }
  local sel = 1
  local mulai = GetGameTimer()
  local function salah(t) native.notify("~r~" .. t) end
  while true do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    N.HIDE_HUD_AND_RADAR_THIS_FRAME()
    gambar(isian, male, sel)

    if not ROLEPLAY.tanpaHeadset and GetGameTimer() - mulai > 500 then
      local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
      if tekan(172) then sel = (sel - 2) % 6 + 1 end
      if tekan(173) then sel = sel % 6 + 1 end
      if sel == 5 and ganti then
        local mau = male
        if tekan(174) then mau = true elseif tekan(175) then mau = false end
        if mau ~= male then male = mau; ganti(male) end
      end
      if tekan(201) then
        if sel <= 4 then
          local s = ketik(isian[sel][2], sel <= 2 and 13 or (sel == 3 and 10 or 3))
          if s then
            s = s:match("^%s*(.-)%s*$")
            if sel <= 2 and s ~= "" then
              local n = rapikan(s)
              if n then isian[sel][2] = n else salah("Nama: 2-13 huruf, tanpa angka atau spasi") end
            else
              isian[sel][2] = s
            end
          end
          mulai = GetGameTimer()          -- X penutup keyboard jangan terbaca lagi
        elseif sel == 6 then
          local depan, belakang = isian[1][2], isian[2][2]
          local lahir, tinggi = bacaLahir(isian[3][2]), tonumber(isian[4][2])
          if depan == "" or belakang == "" then salah("Isi nama depan dan nama belakang dulu")
          elseif #depan + #belakang + 1 > 16 then salah("Nama lengkap maksimal 16 karakter")
          elseif not lahir then salah("Tanggal lahir tidak sah (TTTT-BB-HH, tahun 1940-2008)")
          elseif not tinggi or tinggi % 1 ~= 0 or tinggi < 140 or tinggi > 200 then salah("Tinggi badan harus 140-200 cm")
          else return depan .. " " .. belakang, lahir, math.floor(tinggi), male end
        end
      end
    end
    Wait(0)
  end
end
