-- sinkron_dunia.lua: jam dan cuaca SAMA di semua pemain Roleplay, tanpa perlu mengubah relay.py.
--
-- Cara kerja: server (relay.py) memegang jam game dan cuaca, lalu menyiarkannya ke semua pemain (paket "w", tiap 5 detik dan saat admin
-- mengubahnya). PS4 hanya memasangnya, jadi semua pemain melihat jam dan cuaca yang sama, termasuk yang masuk belakangan.
--   * Jam   : 1 detik nyata = 30 detik game. Dikoreksi tiap 1 detik kalau meleset > 45 detik game.
--   * Cuaca : berganti tiap 15 menit nyata, dipilih server. Admin bisa mengunci cuaca; pilih Cuaca "auto" untuk kembali ke jadwal.
--   * Admin : menu Jam / Cuaca / Bekukan waktu di jisung_admin.lua mengubah keadaan SERVER, berlaku untuk semua pemain dan tersimpan (dunia.json).
-- Cadangan: kalau relay.py lama (tidak mengirim paket "w" selama 15 detik), tiap PS4 menghitung sendiri dari jam sistem (UTC) dengan
-- rumus yang sama. Kalau jam sistem juga tidak terbaca, sinkron mati dan jam game berjalan sendiri seperti biasa.

local N = Native

local DETIK_GAME   = 30        -- detik game per detik nyata
local TOLERANSI    = 45        -- selisih (detik game) yang masih dibiarkan
local CUACA_DETIK  = 900       -- lama satu cuaca (detik nyata)
local CEK_MS       = 1000
local CUACA = {                -- { nama, bobot }
  { "EXTRASUNNY", 28 }, { "CLEAR", 20 }, { "CLOUDS", 14 }, { "OVERCAST", 10 }, { "SMOG", 6 },
  { "FOGGY", 3 }, { "CLEARING", 5 }, { "RAIN", 8 }, { "THUNDER", 3 }, { "NEUTRAL", 3 },
}

SINKRON_DUNIA = {}

local buf = {}
for i = 1, 6 do buf[i] = native.alloc(4) end

local offset = 0               -- detik game, diatur admin lewat aturJam
local beku = false             -- true: admin membekukan waktu
local cuacaAdmin = nil         -- nama cuaca pilihan admin (nil = ikuti jadwal)
local cuacaTerakhir = nil
local gagal, mati = 0, false
local sudahLapor = false
local pertama = true
local srv = nil                -- paket terakhir dari server: { detik, cuaca, beku, at }
local BASI_MS = 15000          -- tidak ada paket server selama ini = pakai jam sistem

-- hari sejak 1970-01-01 untuk tanggal kalender (algoritma days_from_civil)
local function hariSipil(y, m, d)
  if m <= 2 then y = y - 1 end
  local era = (y >= 0 and y or y - 399) // 400
  local yoe = y - era * 400
  local doy = (153 * (m + (m > 2 and -3 or 9)) + 2) // 5 + d - 1
  local doe = yoe * 365 + yoe // 4 - yoe // 100 + doy
  return era * 146097 + doe - 719468
end

-- detik sejak 1970 (UTC), atau nil kalau jam sistem tidak terbaca / tidak masuk akal
local function epoch()
  for _, nama in ipairs({ "GET_UTC_TIME", "GET_POSIX_TIME" }) do
    local fn = N[nama]
    if fn then
      for i = 1, 6 do native.poke(buf[i], "i32", 0) end
      local ok = pcall(fn, buf[1], buf[2], buf[3], buf[4], buf[5], buf[6])
      if ok then
        local y, mo, d = native.peek(buf[1], "i32"), native.peek(buf[2], "i32"), native.peek(buf[3], "i32")
        local h, mi, s = native.peek(buf[4], "i32"), native.peek(buf[5], "i32"), native.peek(buf[6], "i32")
        if y >= 2024 and y <= 2100 and mo >= 1 and mo <= 12 and d >= 1 and d <= 31 and h >= 0 and h <= 23 and mi >= 0 and mi <= 59 and s >= 0 and s <= 60 then
          return hariSipil(y, mo, d) * 86400 + h * 3600 + mi * 60 + s
        end
      end
    end
  end
  return nil
end

SINKRON_DUNIA.epoch = epoch    -- dipakai pajak.lua

---------------------------------------------------------------- jam dunia nyata (WIB) untuk layar HP dan HUD
-- Hanya tampilan: siang / malam di dunia game tetap memakai jam game di atas.
local ZONA = 7 * 3600          -- WIB = UTC+7
local nyata = nil              -- paket "j" terakhir: { detik, at }

function SINKRON_DUNIA.terimaJam(isi)
  local d = tonumber(tostring(isi or ""):match("^(%d+)$"))
  if d and d <= 86399 then nyata = { detik = d, at = GetGameTimer() } end
end

-- jam, menit. Urutan: jam server, lalu jam sistem PS4, lalu jam game kalau keduanya tidak ada.
function JAM_NYATA()
  local d
  if nyata then
    d = (nyata.detik + (GetGameTimer() - nyata.at) // 1000) % 86400
  else
    local e = epoch()
    if not e then return tonumber(N.GET_CLOCK_HOURS()) or 0, tonumber(N.GET_CLOCK_MINUTES()) or 0 end
    d = (e + ZONA) % 86400
  end
  return d // 3600, (d % 3600) // 60
end

-- bilangan acak deterministik dari bilangan bulat (sama di semua PS4)
local function acak(n)
  local x = (n * 2654435761) % 4294967296
  x = ((x ~ (x >> 15)) * 2246822519) % 4294967296
  x = x ~ (x >> 13)
  return x
end

local function cuacaJadwal(e)
  local total = 0
  for _, c in ipairs(CUACA) do total = total + c[2] end
  local r = acak(e // CUACA_DETIK) % total
  for _, c in ipairs(CUACA) do
    if r < c[2] then return c[1] end
    r = r - c[2]
  end
  return CUACA[1][1]
end

local function detikGame(e) return (e * DETIK_GAME + offset) % 86400 end

local function pasangCuaca(nama)
  if nama ~= cuacaTerakhir then
    cuacaTerakhir = nama
    N.SET_WEATHER_TYPE_NOW_PERSIST(nama)
  end
end

local function tickServer(now)
  local target = srv.beku and srv.detik or (srv.detik + (now - srv.at) * DETIK_GAME // 1000) % 86400
  local h, m, s = tonumber(N.GET_CLOCK_HOURS()) or 0, tonumber(N.GET_CLOCK_MINUTES()) or 0, tonumber(N.GET_CLOCK_SECONDS()) or 0
  local selisih = (target - (h * 3600 + m * 60 + s) + 43200) % 86400 - 43200
  if srv.beku then
    if pertama or math.abs(selisih) > 2 then N.SET_CLOCK_TIME(target // 3600, (target % 3600) // 60, target % 60) end
    N.PAUSE_CLOCK(true)
  else
    if pertama or math.abs(selisih) > TOLERANSI then
      N.PAUSE_CLOCK(false)
      N.SET_CLOCK_TIME(target // 3600, (target % 3600) // 60, target % 60)
    end
  end
  pasangCuaca(srv.cuaca)
  pertama = false
end

local function tick()
  local now = GetGameTimer()
  if srv and now - srv.at < BASI_MS then
    if mati then mati = false end
    gagal = 0
    return tickServer(now)
  end
  local e = epoch()
  if not e then
    gagal = gagal + 1
    if gagal >= 3 and not mati then
      mati = true
      log("roleplay: sinkron_dunia mati, tidak ada paket server dan jam sistem tidak terbaca")
      if not sudahLapor then sudahLapor = true; native.notify("sinkron jam/cuaca mati\njam sistem tidak terbaca") end
    end
    return
  end
  if mati then mati = false; log("roleplay: sinkron_dunia aktif lagi (jam sistem)") end
  gagal = 0

  if not beku then
    local target = detikGame(e)
    local h, m, s = tonumber(N.GET_CLOCK_HOURS()) or 0, tonumber(N.GET_CLOCK_MINUTES()) or 0, tonumber(N.GET_CLOCK_SECONDS()) or 0
    local selisih = (target - (h * 3600 + m * 60 + s) + 43200) % 86400 - 43200
    if pertama or math.abs(selisih) > TOLERANSI then
      N.PAUSE_CLOCK(false)
      N.SET_CLOCK_TIME(target // 3600, (target % 3600) // 60, target % 60)
    end
  end
  pasangCuaca(cuacaAdmin or cuacaJadwal(e))
  pertama = false
end

-- paket "w" dari server (roleplay.lua): "<detik game> <CUACA> <beku 0/1>"
function SINKRON_DUNIA.terima(isi)
  local d, c, b = tostring(isi or ""):match("^(%d+) ([A-Z]+) ([01])$")
  d = tonumber(d)
  if not d or d > 86399 then return end
  if not srv then log("roleplay: sinkron_dunia: paket server diterima") end
  srv = { detik = d, cuaca = c, beku = b == "1", at = GetGameTimer() }
end

---------------------------------------------------------------- dipanggil jisung_admin.lua
function SINKRON_DUNIA.aturJam(h)
  local e = epoch()
  if e then offset = (h * 3600 - e * DETIK_GAME) % 86400 end
  N.SET_CLOCK_TIME(h, 0, 0)
end

function SINKRON_DUNIA.aturCuaca(nama)
  nama = tostring(nama or "")
  if nama:lower() == "auto" then
    cuacaAdmin, cuacaTerakhir = nil, nil           -- tick berikutnya memasang cuaca jadwal
    return
  end
  cuacaAdmin, cuacaTerakhir = nama, nama
  N.SET_WEATHER_TYPE_NOW_PERSIST(nama)
end

function SINKRON_DUNIA.bekukan(v)
  beku = v == true
  N.PAUSE_CLOCK(beku)
  if not beku then pertama = true end              -- lepas beku: langsung samakan lagi
end

function SINKRON_DUNIA.aktif() return srv ~= nil and GetGameTimer() - srv.at < BASI_MS or (not mati and gagal == 0) end

CreateThread(function()
  while true do
    if ROLEPLAY ~= nil and ROLEPLAY.aktif() then
      local ok, err = pcall(tick)
      if not ok then log("roleplay: sinkron_dunia error: " .. tostring(err)) end
    else
      pertama = true                                -- keluar sesi: masuk lagi langsung disamakan
      cuacaTerakhir = nil
    end
    Wait(CEK_MS)
  end
end)
