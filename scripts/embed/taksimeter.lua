-- taksimeter.lua: port esx_OptimizedTaximeter (UI sama dengan nui/meter.html + meter.css).
--   Sopir Taxi (duty) di taxi : L1 + SEGITIGA -> Argometer (ON/OFF, Mulai/Jeda, Reset).
--   Penumpang teman naik       : argo otomatis ON; turun = tarif ditagih (pesan tx_* di job.lua).
--   Penumpang melihat meter yang sama (pesan "tx_meter <tarif x100> <jeda> <gerak>").
-- Tekstur: dictionary "taxi_meter" (tools/buat_tekstur_taximeter.py). Belum terpasang = digambar dengan kotak.
local N = Native
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end

---------------------------------------------------------------- pengaturan
local TARIF_DASAR    = 200      -- argo awal ($)
local TARIF_PER_KM   = 1000     -- tambahan per km ($)
local BIAYA_BERHENTI = 7        -- tambahan tiap 2 detik saat berhenti (Config.OnStop asli, disesuaikan)
local AWALAN, AKHIRAN = "$", "/km"
local KENDARAAN      = { "taxi", "taxi4", "taxi3", "stretch", "airbus" }
local X0, Y0         = 1408, 680     -- posisi kiri-atas pada layar 1920x1080

local DICT = "taxi_meter"
local LEBAR = { ["0"]=28.77, ["1"]=28.77, ["2"]=28.77, ["3"]=28.77, ["4"]=28.77, ["5"]=28.77, ["6"]=28.77, ["7"]=28.77,
  ["8"]=28.77, ["9"]=28.77, ["$"]=25.45, ["."]=9.77, ["/"]=18.75, k=30.02, m=29.5, O=28.77, N=29.8, F=24.89 }
local NAMA = { ["$"]="c_dolar", ["."]="c_titik", ["/"]="c_garis", k="c_k", m="c_m", O="c_o", N="c_n", F="c_f" }

TAXIMETER = {}
local on, jeda, tarif = false, true, TARIF_DASAR + 0.0
local lx, ly, lz
local penumpang = {}            -- [id] = true
local lihat                     -- salinan di sisi penumpang: { tarif, jeda, gerak, at }

local function lapor(s) native.notify(s) end
local function ped() return N.PLAYER_PED_ID() end

function TAXIMETER.kendaraan(v)
  local m = math.tointeger(N.GET_ENTITY_MODEL(v))
  if not m then return false end
  for _, n in ipairs(KENDARAAN) do
    if (m & 0xFFFFFFFF) == (math.tointeger(native.joaat(n)) & 0xFFFFFFFF) then return true end
  end
  return false
end

local function kendaraanku()            -- taxi yang sedang kusetir, atau nil
  local p = ped()
  if not ya(N.IS_PED_IN_ANY_VEHICLE(p, false)) then return nil end
  local v = N.GET_VEHICLE_PED_IS_IN(p, false)
  if N.GET_PED_IN_VEHICLE_SEAT(v, -1) == p and TAXIMETER.kendaraan(v) then return v end
end

local function posisi() return N.GET_ENTITY_COORDS(ped(), true) end

local function kirim(msg)
  local ada = false
  for id in pairs(penumpang) do ada = true; ROLEPLAY.kirimJob(msg, id) end
  if not ada then                                   -- argo dinyalakan manual: teman di dekatku
    local r = ROLEPLAY.teman()
    if not r then return end
    local x, y, z = posisi()
    if (x - r.x) ^ 2 + (y - r.y) ^ 2 + (z - r.z) ^ 2 <= 36 then ROLEPLAY.kirimJob(msg) end
  end
end

local function nyalakan()
  on, jeda, tarif = true, true, TARIF_DASAR + 0.0
  lx, ly, lz = posisi()
end

function TAXIMETER.matikan()
  if not on then return end
  kirim("tx_meter -1 1 0")
  on, jeda, penumpang = false, true, {}
end

function TAXIMETER.reset() on, jeda, penumpang, lihat = false, true, {}, nil end

function TAXIMETER.toggle()
  if on then TAXIMETER.matikan()
  elseif kendaraanku() then nyalakan()
  else lapor("kamu tidak sedang menyetir taxi") end
end

function TAXIMETER.jeda()
  if not on then lapor("argometer belum menyala"); return end
  jeda = not jeda
  lx, ly, lz = posisi()
end

function TAXIMETER.ulang()
  if on then tarif = TARIF_DASAR + 0.0; lx, ly, lz = posisi() end
end

function TAXIMETER.menu(buka)           -- dipanggil job.lua (menu L1 + SEGITIGA)
  buka("ARGOMETER", {
    { on and "Argometer: ON  (matikan)" or "Argometer: OFF  (nyalakan)", function() TAXIMETER.toggle() end },
    { (on and not jeda) and "Jeda" or "Mulai", function() TAXIMETER.jeda() end },
    { "Reset tarif", function() TAXIMETER.ulang() end },
    { "Tutup", function() end },
  })
end

-- teman naik (tx_naik)
function TAXIMETER.naik(id)
  if not kendaraanku() then return end
  if not on or not next(penumpang) then nyalakan(); jeda = false; lapor("penumpang naik\nargo dimulai") end
  if id then penumpang[id] = true end
end

-- teman turun (tx_turun): mengembalikan tarif yang harus ditagih, atau nil
function TAXIMETER.turun(id)
  if id then penumpang[id] = nil end
  if not on then return nil end
  if not next(penumpang) then jeda = true end
  return math.floor(tarif)
end

-- sisi penumpang (tx_meter)
function TAXIMETER.terima(nilai, j, gerak)
  nilai = tonumber(nilai)
  if not nilai or nilai < 0 then lihat = nil; return end
  lihat = { tarif = nilai / 100, jeda = j == "1", gerak = gerak == "1", at = GetGameTimer() }
end

---------------------------------------------------------------- gambar
local function kotak(x, y, w, h, r, g, b)
  N.DRAW_RECT((X0 + x + w / 2) / 1920, (Y0 + y + h / 2) / 1080, w / 1920, h / 1080, r, g, b, 255)
end

local function sprite(nama, x, y, w, h)
  N.DRAW_SPRITE(DICT, nama, (X0 + x + w / 2) / 1920, (Y0 + y + h / 2) / 1080, w / 1920, h / 1080, 0.0, 255, 255, 255, 255)
end

local function tulis(s, x, y, skala, r, g, b, tengah)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(r, g, b, 255)
  N.SET_TEXT_CENTRE(tengah == true)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(s)
  N.END_TEXT_COMMAND_DISPLAY_TEXT((X0 + x) / 1920, (Y0 + y) / 1080)
end

local function angkaSprite(s, x, maks)          -- font OPTICalculator asli, diperkecil kalau melebihi kotak
  local total = 0
  for c in s:gmatch(".") do total = total + (LEBAR[c] or 0) end
  local k = math.min(1.0, maks / total)
  for c in s:gmatch(".") do
    local w = LEBAR[c]
    if w then
      sprite(NAMA[c] or ("c" .. c), x - 2 * k, 34.75 + 23.5 * (1 - k), (w + 4) * k, 47 * k)
      x = x + w * k
    end
  end
end

local function gambar(nilai, dijeda, gerak)
  local sTarif = AWALAN .. string.format("%06.2f", nilai)
  local sRate  = AWALAN .. TARIF_PER_KM .. AKHIRAN
  local sState = dijeda and "OFF" or "ON"
  local t = GetGameTimer()
  local nyala = gerak and (t % 1000 < 500) or (not gerak and t % 4000 < 2000)
  N.REQUEST_STREAMED_TEXTURE_DICT(DICT, false)
  if ya(N.HAS_STREAMED_TEXTURE_DICT_LOADED(DICT)) then
    sprite("bg", 0, 0, 505, 162)
    angkaSprite(sTarif, 26, 186)
    angkaSprite(sRate, 241, 148)
    angkaSprite(sState, 403.7, 84)
    sprite("lampu_off", 41, 104, 18, 18)
    if nyala then sprite(gerak and "lampu_hijau" or "lampu_merah", 41, 104, 18, 18) end
    return
  end
  kotak(0, 0, 505, 162, 30, 30, 30)
  kotak(3, 3, 499, 156, 128, 128, 128)
  kotak(9, 15, 487, 115, 0, 0, 0)
  kotak(16, 22, 200, 74, 42, 9, 9); kotak(221, 22, 172, 74, 42, 9, 9); kotak(398, 22, 91, 74, 42, 9, 9)
  for i, x in ipairs({ 24, 106, 188, 270, 348, 428 }) do
    kotak(x + 4, 136, 43, 16, 0, 0, 0); kotak(x, 140, 51, 8, 0, 0, 0)
    tulis(({ "ON", "START", "FINISH", "RESET", "SELECT", "CONFIG" })[i], x + 25.5, 136, 0.24, 255, 255, 255, true)
  end
  tulis("TAXIMETER HERMANDAD RP", 252, -1, 0.25, 255, 255, 255, true)
  tulis("A PAGAR", 116, 97, 0.28, 255, 255, 255, true)
  tulis("TARIFA", 306, 97, 0.28, 255, 255, 255, true)
  tulis("PAUSA", 444, 97, 0.28, 255, 255, 255, true)
  tulis(sTarif, 26, 32, 0.8, 255, 0, 0)
  tulis(sRate, 238, 32, 0.8, 255, 0, 0)
  tulis(sState, 406, 32, 0.8, 255, 0, 0)
  if nyala then kotak(43, 106, 14, 14, gerak and 40 or 230, gerak and 220 or 30, 30) end
end

CreateThread(function()
  local tBerhenti, tKirim, gerak = 0, 0, false
  while true do
    if ROLEPLAY and ROLEPLAY.aktif and ROLEPLAY.aktif() then
      local now = GetGameTimer()
      if on then
        local v = kendaraanku()
        if not v then TAXIMETER.matikan()                   -- sopir turun: argo mati untuk semua
        else
          local x, y, z = posisi()
          local d = math.sqrt((x - lx) ^ 2 + (y - ly) ^ 2 + (z - lz) ^ 2)
          lx, ly, lz = x, y, z
          if not jeda and d < 100 then tarif = tarif + d / 1000 * TARIF_PER_KM end   -- d besar = teleport
          gerak = N.GET_ENTITY_SPEED(v) >= 0.1
          if gerak or jeda then tBerhenti = now
          elseif now - tBerhenti >= 2000 then tBerhenti = now; tarif = tarif + BIAYA_BERHENTI end
          if now - tKirim >= 1000 then
            tKirim = now
            kirim(string.format("tx_meter %d %d %d", math.floor(tarif * 100), jeda and 1 or 0, gerak and 1 or 0))
          end
        end
      end
      if lihat and (now - lihat.at > 6000 or not ya(N.IS_PED_IN_ANY_VEHICLE(ped(), false))) then lihat = nil end
      if not ya(N.IS_PAUSE_MENU_ACTIVE()) then
        if on then gambar(tarif, jeda, gerak)
        elseif lihat then gambar(lihat.tarif, lihat.jeda, lihat.gerak) end
      end
    else
      TAXIMETER.reset()
    end
    Wait(0)
  end
end)
