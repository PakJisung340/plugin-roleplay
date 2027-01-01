-- identitas.lua: formulir pendaftaran identitas (port esx_identity ESX-Org, GPL v3) dalam bahasa Indonesia, kontrol stik.
--   D-pad atas/bawah pilih, kiri/kanan ubah angka (tahan = cepat), X isi nama / daftar. Jenis kelamin digeser kiri/kanan. Wajib diisi, tidak bisa ditutup.
-- Dipanggil roleplay.lua: IDENTITAS.daftar(male, ganti) -> nama, lahir (angka YYYYMMDD), tinggi (cm), male
--   ganti(male) = pasang model karakter baru; tanpa ganti (karakter lama) jenis kelamin terkunci
local N = Native
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end

local function teks(s, x, y, skala, tengah)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(255, 255, 255, 255)
  N.SET_TEXT_CENTRE(tengah == true)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(s)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

-- hanya huruf, diawali huruf besar. nil = tidak sah
local function rapikan(s)
  s = tostring(s or ""):match("^%s*(.-)%s*$")
  if #s < 2 or #s > 13 or not s:match("^%a+$") then return nil end
  return s:sub(1, 1):upper() .. s:sub(2):lower()
end

local function ketik(awal)
  N.DISPLAY_ONSCREEN_KEYBOARD(0, "FMMC_KEY_TIP8", "", awal or "", "", "", "", 13)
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

function IDENTITAS.daftar(male, ganti)
  local depan, belakang = "", ""
  local hari, bulan, tahun, tinggi = 1, 1, 2000, 170
  local sel, pesan, ulang = 1, "", 0
  local mulai = GetGameTimer()
  local function putar(v, d, lo, hi)
    v = v + d
    if v > hi then return lo elseif v < lo then return hi end
    return v
  end
  while true do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    N.HIDE_HUD_AND_RADAR_THIS_FRAME()
    local now = GetGameTimer()
    local baris = {
      { "Nama depan", depan ~= "" and depan or "-" },
      { "Nama belakang", belakang ~= "" and belakang or "-" },
      { "Tanggal lahir", string.format("%02d", hari) },
      { "Bulan lahir", string.format("%02d", bulan) },
      { "Tahun lahir", tostring(tahun) },
      { "Tinggi badan", tinggi .. " cm" },
      { "Jenis kelamin", male and "Laki-laki" or "Perempuan" },
      { "DAFTAR", "" },
    }
    N.DRAW_RECT(0.5, 0.48, 0.36, 0.56, 10, 10, 10, 215)
    N.DRAW_RECT(0.5, 0.23, 0.36, 0.06, 80, 107, 230, 255)
    teks("PENDAFTARAN IDENTITAS", 0.5, 0.21, 0.55, true)
    for i, b in ipairs(baris) do
      local y = 0.275 + (i - 1) * 0.047
      if i == sel then N.DRAW_RECT(0.5, y + 0.019, 0.34, 0.043, 80, 107, 230, 190) end
      if i == 8 then
        teks(b[1], 0.5, y, 0.42, true)
      else
        teks(b[1], 0.34, y, 0.38)
        teks(b[2], 0.54, y, 0.38)
      end
    end
    teks(pesan, 0.5, 0.645, 0.32, true)
    teks("D-pad: pilih / ubah    X: isi nama / daftar", 0.5, 0.718, 0.30, true)

    if not ROLEPLAY.tanpaHeadset and now - mulai > 500 then
      local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
      if tekan(172) then sel = (sel - 2) % 8 + 1 end
      if tekan(173) then sel = sel % 8 + 1 end
      if sel == 7 and ganti and (tekan(174) or tekan(175)) then
        male = not male
        ganti(male)
      end
      local d = 0
      if ya(N.IS_DISABLED_CONTROL_PRESSED(0, 174)) then d = -1 end
      if ya(N.IS_DISABLED_CONTROL_PRESSED(0, 175)) then d = 1 end
      if d == 0 then ulang = 0
      elseif ulang == 0 or now > ulang then
        ulang = now + (ulang == 0 and 350 or 90)
        if sel == 3 then hari = putar(hari, d, 1, hariMaks(bulan, tahun))
        elseif sel == 4 then bulan = putar(bulan, d, 1, 12)
        elseif sel == 5 then tahun = putar(tahun, d, 1940, 2008)
        elseif sel == 6 then tinggi = putar(tinggi, d, 140, 200) end
        hari = math.min(hari, hariMaks(bulan, tahun))
      end
      if tekan(201) then
        if sel <= 2 then
          local s = ketik(sel == 1 and depan or belakang)
          if s then
            local n = rapikan(s)
            if not n then pesan = "Nama: 2-13 huruf, tanpa angka atau spasi"
            else
              pesan = ""
              if sel == 1 then depan = n else belakang = n end
            end
          end
          mulai = GetGameTimer()          -- X penutup keyboard jangan terbaca lagi
        elseif sel == 8 then
          if depan == "" or belakang == "" then pesan = "Isi nama depan dan nama belakang dulu"
          elseif #depan + #belakang + 1 > 16 then pesan = "Nama lengkap maksimal 16 karakter"
          else return depan .. " " .. belakang, tahun * 10000 + bulan * 100 + hari, tinggi, male end
        end
      end
    end
    Wait(0)
  end
end
