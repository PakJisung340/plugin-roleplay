-- status.lua: port esx_status + esx_basicneeds (lapar dan haus) untuk PS4.
-- Nilai 0..100, turun terus selama di Roleplay, disimpan ke database PC (lewat roleplay.lua,
-- bersama data karakter) tiap 10 detik, dan dimuat lagi saat masuk Roleplay.
-- Bar-nya digambar hud.lua di samping bar armor.
--
-- API untuk skrip lain (toko, kulkas, dan sebagainya):
--   STATUS.tambah("lapar", 30)   STATUS.tambah("haus", 40)   STATUS.kurang("haus", 10)
--   STATUS.set("lapar", 100)     STATUS.get("haus")          STATUS.isi()  -- isi keduanya penuh
-- Nama yang diterima: lapar/makan/hunger dan haus/minum/thirst.

local N = Native

local LAPAR_MENIT = 90      -- lama bar lapar dari penuh sampai kosong
local HAUS_MENIT  = 90      -- lama bar haus dari penuh sampai kosong
local SIMPAN_MS   = 10000   -- simpan ke database PC tiap ini
local HP_SEKARAT  = 101     -- saat lapar/haus habis, darah dijatuhkan ke angka ini; kematian.lua lalu membuat pemain pingsan/sekarat
local BAR_PULIH   = 15      -- bar yang masih kosong diisi segini setelah ditolong medis (supaya tidak langsung sekarat lagi)

STATUS = { lapar = 100.0, haus = 100.0, mabuk = 0.0, tampil = false }

local function notif(teks)
  if NOTIF and NOTIF.kirim then NOTIF.kirim(teks, "error", 6000) else native.notify(teks) end
end

local function truthy(v) return v == true or (type(v) == "number" and v ~= 0) end
local function jepit(v) return math.max(0.0, math.min(100.0, v)) end

local function kunci(n)
  n = tostring(n):lower()
  if n == "lapar" or n == "makan" or n == "hunger" then return "lapar" end
  if n == "haus" or n == "minum" or n == "thirst" then return "haus" end
end

---------------------------------------------------------------- mabuk (narkoba); dinetralkan dengan susu
local MABUK_MENIT = 5       -- lama mabuk penuh (100) hilang sendiri tanpa susu
local MABUK_FILTER = "spectator5"
local mb = { aktif = false, filter = nil, gaya = nil, gayaAt = 0 }

local function indeksFilter()
  local v = math.floor(tonumber(N.GET_TIMECYCLE_MODIFIER_INDEX()) or -1) % 4294967296
  if v >= 2147483648 then v = v - 4294967296 end
  return v
end

local function gayaKhusus()                 -- sedang jongkok / pincang (gerak.lua): gaya jalannya jangan ditimpa
  return GERAK_GAYA_KHUSUS ~= nil and GERAK_GAYA_KHUSUS()
end

local function matikanEfek()
  if not mb.aktif then return end
  mb.aktif = false
  if mb.filter and indeksFilter() == mb.filter then N.CLEAR_TIMECYCLE_MODIFIER() end
  N.STOP_GAMEPLAY_CAM_SHAKING(true)
  if mb.gaya and not gayaKhusus() then N.RESET_PED_MOVEMENT_CLIPSET(N.PLAYER_PED_ID(), 1.0) end
  mb.filter, mb.gaya = nil, nil
end

-- dipanggil tiap putaran loop: filter layar, kamera goyang, dan jalan sempoyongan mengikuti kadar mabuk
local function jalankanEfek(ped, now)
  local kadar = STATUS.mabuk / 100.0
  mb.aktif = true

  if indeksFilter() == -1 then              -- jangan timpa filter lain (mis. kamera ponsel)
    N.SET_TIMECYCLE_MODIFIER(MABUK_FILTER)
    mb.filter = indeksFilter()
  end
  if mb.filter and indeksFilter() == mb.filter then N.SET_TIMECYCLE_MODIFIER_STRENGTH(0.3 + 0.7 * kadar) end

  local goyang = 0.3 + 1.2 * kadar
  if not truthy(N.IS_GAMEPLAY_CAM_SHAKING()) then N.SHAKE_GAMEPLAY_CAM("DRUNK_SHAKE", goyang) end
  N.SET_GAMEPLAY_CAM_SHAKE_AMPLITUDE(goyang)

  local gaya = STATUS.mabuk >= 60.0 and "move_m@drunk@verydrunk" or "move_m@drunk@slightlydrunk"
  N.REQUEST_ANIM_SET(gaya)
  if truthy(N.HAS_ANIM_SET_LOADED(gaya)) and not gayaKhusus() and (mb.gaya ~= gaya or now >= mb.gayaAt) then
    N.SET_PED_MOVEMENT_CLIPSET(ped, gaya, 1.0)
    mb.gaya, mb.gayaAt = gaya, now + 1500   -- dipasang ulang berkala: game / skrip lain bisa meresetnya
  end
end

local function bar(v) if HUD_SetAlcohol then HUD_SetAlcohol(v) end end     -- kotak ungu (gelas) di HUD

function STATUS.tambahMabuk(v)
  STATUS.mabuk = math.max(0.0, math.min(100.0, STATUS.mabuk + (tonumber(v) or 0.0)))
  bar(STATUS.mabuk)
end

function STATUS.netralkan()
  STATUS.mabuk = 0.0
  bar(0.0)
  matikanEfek()
end

function STATUS.get(n) local k = kunci(n); return k and STATUS[k] end
function STATUS.set(n, v) local k = kunci(n); if k then STATUS[k] = jepit(tonumber(v) or 0.0) end end
function STATUS.tambah(n, v) local k = kunci(n); if k then STATUS[k] = jepit(STATUS[k] + (tonumber(v) or 0.0)) end end
function STATUS.kurang(n, v) STATUS.tambah(n, -(tonumber(v) or 0.0)) end
function STATUS.isi() STATUS.lapar, STATUS.haus = 100.0, 100.0 end

CreateThread(function()
  local aktifTadi, terakhir, simpan, mati = false, 0, 0, false
  local kritis, sekaratTadi = false, false
  while true do
    local now = GetGameTimer()
    if ROLEPLAY and ROLEPLAY.aktif() then
      if not aktifTadi then
        aktifTadi = true
        local awal = ROLEPLAY.statusAwal()                     -- dari database PC (nil = pemain baru: penuh)
        STATUS.lapar = awal and (awal.lapar + 0.0) or 100.0
        STATUS.haus  = awal and (awal.haus + 0.0) or 100.0
        terakhir, simpan = now, now
        kritis, sekaratTadi = false, false
        STATUS.netralkan()
        STATUS.tampil = true
        log("status: dimuat lapar=" .. math.floor(STATUS.lapar) .. " haus=" .. math.floor(STATUS.haus))
      end
      local dt = math.min(now - terakhir, 2000) / 1000.0   -- batasi supaya lonjakan waktu tidak menguras bar
      terakhir = now
      local ped = N.PLAYER_PED_ID()
      if truthy(N.IS_ENTITY_DEAD(ped)) then
        mati = true
        matikanEfek()
      else
        if mati then mati = false; STATUS.isi(); STATUS.netralkan() end        -- hidup lagi: lapar dan haus penuh (seperti esx_basicneeds)
        local sekarat = KEMATIAN ~= nil and KEMATIAN.sekarat
        if sekarat then
          sekaratTadi = true                               -- bar dibekukan selama sekarat
          matikanEfek()
        else
          if sekaratTadi then
            sekaratTadi, kritis = false, false
            -- bangun lagi (ditolong medis): bar yang masih kosong diisi sedikit. Kalau koma, kematian.lua sudah mengisi penuh.
            if STATUS.lapar <= 0.0 then STATUS.lapar = BAR_PULIH end
            if STATUS.haus  <= 0.0 then STATUS.haus  = BAR_PULIH end
          end
          STATUS.lapar = jepit(STATUS.lapar - 100.0 / (LAPAR_MENIT * 60) * dt)
          STATUS.haus  = jepit(STATUS.haus  - 100.0 / (HAUS_MENIT  * 60) * dt)
          if STATUS.mabuk > 0.0 then
            STATUS.mabuk = math.max(0.0, STATUS.mabuk - 100.0 / (MABUK_MENIT * 60) * dt)
            bar(STATUS.mabuk)
            if STATUS.mabuk > 0.0 then jalankanEfek(ped, now)
            else matikanEfek(); notif("Efek mabuk sudah hilang") end
          end
          local lapar0, haus0 = STATUS.lapar <= 0.0, STATUS.haus <= 0.0
          if lapar0 or haus0 then
            if not kritis then
              kritis = true
              if lapar0 and haus0 then notif("Kamu kelaparan dan kehausan!")
              elseif haus0 then notif("Kamu kehausan!")
              else notif("Kamu kelaparan!") end
            end
            -- jatuhkan darah: kematian.lua mendeteksi HP <= 101 dan memulai pingsan/sekarat
            local hp = N.GET_ENTITY_HEALTH(ped)
            if type(hp) == "number" and hp > HP_SEKARAT then N.SET_ENTITY_HEALTH(ped, HP_SEKARAT) end
          else
            kritis = false
          end
        end
      end
      if now - simpan >= SIMPAN_MS then
        simpan = now
        ROLEPLAY.simpanStatus(STATUS.lapar, STATUS.haus)
      end
    elseif aktifTadi then
      aktifTadi = false
      STATUS.tampil = false
      STATUS.netralkan()
    end
    Wait(250)
  end
end)
