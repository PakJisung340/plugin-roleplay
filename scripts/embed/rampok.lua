-- rampok.lua: perampokan warung dan bank (port lucky_robbery 1-3) .
-- Lockpick = item "dietrich". Dibeli mafia di Black Market; warga membeli dari mafia secara manual
-- (inventory: beri uang dan beri barang).
-- Berdiri di lingkaran merah, D-pad KANAN -> bobol kunci (kiri/kanan atur pin, tahan X putar, O batal)
-- -> bertahan di tempat sampai waktu habis. Hadiah, waktu, dan jarak diatur di bawah.

local N = Native
local ITEM           = "dietrich"
local MIN_POLISI     = { 2, 3, 5 }   -- polisi duty minimal: warung, bank kecil, bank besar
local COOLDOWN_MS    = 2400000    -- per tempat (Config.TimerBeforeNewRob = 2400 detik)
local WAKTU          = 300        -- detik bertahan (secondsRemaining)
local JARAK_MAKS     = 5.0        -- keluar sejauh ini = batal
local HADIAH         = { { 250000, 250000 }, { 350000, 350000 }, { 600000, 600000 } }   -- warung, bank kecil, bank besar

local TEMPAT = {
  { x = 1736.32, y = 6419.47, z = 35.03, jenis = 1, nama = "Warung (Paleto Bay)" },
  { x = 1961.24, y = 3749.46, z = 32.34, jenis = 1, nama = "Warung (Sandy Shores)" },
  { x = -709.17, y = -904.21, z = 19.21, jenis = 1, nama = "Warung (Little Seoul)" },
  { x = 1990.57, y = 3044.95, z = 47.21, jenis = 1, nama = "Warung (Sandy Shores)" },
  { x = -2959.33, y = 388.21, z = 14.0, jenis = 1, nama = "Warung (Great Ocean Highway)" },
  { x = 1126.8, y = -980.4, z = 45.41, jenis = 1, nama = "Warung (El Rancho Blvd)" },
  { x = -1219.85, y = -916.27, z = 11.32, jenis = 1, nama = "Warung (San Andreas Avenue)" },
  { x = -43.4, y = -1749.2, z = 29.42, jenis = 1, nama = "Warung (Grove Street)" },
  { x = 1160.67, y = -314.4, z = 69.2, jenis = 1, nama = "Warung (Mirror Park Boulevard)" },
  { x = 380.27, y = 332.14, z = 103.57, jenis = 1, nama = "Warung (Downtown Vinewood)" },
  { x = -3248.95, y = 1006.28, z = 12.83, jenis = 1, nama = "Warung (Chumas / Barbareno RD)" },
  { x = 544.4, y = 2663.54, z = 42.16, jenis = 1, nama = "Warung (Harmony)" },
  { x = -3047.8, y = 587.88, z = 7.91, jenis = 1, nama = "Warung (Banham Canyon)" },
  { x = -1479.28, y = -375.05, z = 39.16, jenis = 1, nama = "Warung (Morningwood)" },
  { x = -1828.02, y = 799.82, z = 138.16, jenis = 1, nama = "Warung (North Rockford)" },
  { x = 2674.5, y = 3288.06, z = 55.24, jenis = 1, nama = "Warung (Grand Senora Desert)" },
  { x = 1707.08, y = 4919.16, z = 42.06, jenis = 1, nama = "Warung (Grapeseed)" },
  { x = 29.93, y = -1340.09, z = 29.5, jenis = 1, nama = "Warung (Strawberry)" },
  { x = 1394.02, y = 3609.29, z = 34.98, jenis = 1, nama = "Warung (Sandy Shores)" },
  { x = -2544.93, y = 2306.29, z = 33.41, jenis = 1, nama = "Warung (Lago Zancudo)" },
  { x = -168.1, y = 6318.38, z = 30.6, jenis = 1, nama = "Warung (Paleto)" },
  { x = 147.05, y = -1044.94, z = 29.37, jenis = 2, nama = "BANK RAKYAT" },
  { x = -2957.67, y = 481.46, z = 15.7, jenis = 2, nama = "BANK NASIONAL" },
  { x = 311.29, y = -283.2, z = 54.17, jenis = 2, nama = "BANK RUSUN" },
  { x = -354.09, y = -54.03, z = 49.05, jenis = 2, nama = "BANK ELITE" },
  { x = -1211.6, y = -335.63, z = 37.78, jenis = 2, nama = "BANK KARNAVAL" },
  { x = 255.0, y = 225.86, z = 101.88, jenis = 3, nama = "BANK PRINCIPAL" },
}

local DICT, ANIM = "veh@break_in@0h@p_m_one@", "low_force_entry_ds"

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function me() return N.PLAYER_PED_ID() end
local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function tahan(c) return ya(N.IS_DISABLED_CONTROL_PRESSED(0, c)) end
local function lapor(s) native.notify(s) end

local bobol, rampok                     -- minigame, perampokan berjalan
local habis = {}                        -- nomor tempat -> waktu cooldown selesai
local blips, blipPolisi = {}, {}
local gagal = 0
local buf = native.alloc(4)

RAMPOK = {}
function RAMPOK.terbuka() return bobol ~= nil end

local function teks(s, x, y, skala)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(255, 255, 255, 255)
  N.SET_TEXT_CENTRE(true)
  N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(s)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

local function hapusBlip(b)
  if not b then return end
  BLIP_AMAN[b] = nil
  if ya(N.DOES_BLIP_EXIST(b)) then native.poke(buf, "i32", b); N.REMOVE_BLIP(buf) end
end

local function polisiDuty()
  local n = 0
  for _, p in ipairs((ROLEPLAY.papan and ROLEPLAY.papan()) or {}) do
    if p.job == 1 and p.duty then n = n + 1 end
  end
  return n
end

---------------------------------------------------------------- minigame bobol kunci
local function mulaiBobol(i)
  local t = TEMPAT[i]
  if JOB.job() == 1 then lapor("polisi tidak boleh merampok"); return end
  if rampok then lapor("kamu sedang merampok"); return end
  local sisa = ((habis[i] or 0) - GetGameTimer()) // 1000
  if sisa > 0 then lapor("baru saja dirampok\ntunggu " .. sisa .. " detik"); return end
  local minimal, ada_ = MIN_POLISI[t.jenis], polisiDuty()
  if ada_ < minimal then lapor("butuh " .. minimal .. " polisi on duty\nsekarang: " .. ada_); return end
  if INVENTORY.jumlah(ITEM) < 1 then lapor("tidak punya lockpick\nbeli dari mafia / black market"); return end
  bobol = { i = i, pin = 0.0, silinder = 0.0, solusi = math.random(-90, 89) + 0.0, kuat = 100.0, rusakAt = 0, mulai = GetGameTimer() }
  N.REQUEST_ANIM_DICT(DICT)
end

local function akhiriBobol()
  bobol = nil
  N.CLEAR_PED_TASKS(me())
end

-- Berita Langit Polisi otomatis: tampil di layar semua pemain begitu perampokan dimulai
local function beritaRampok(t)
  if OBROLAN and OBROLAN.berita then
    OBROLAN.berita(1, "TELAH TERJADI PERAMPOKAN DI " .. t.nama:upper() .. " WARGA DI HARAPKAN MENJAUH DARI LOKASI PERAMPOKAN")
  end
end

local function mulaiRampok(i)
  local t = TEMPAT[i]
  local h = HADIAH[t.jenis]
  rampok = { i = i, akhir = GetGameTimer() + WAKTU * 1000, hadiah = math.random(h[1], h[2]) }
  habis[i] = GetGameTimer() + COOLDOWN_MS
  ROLEPLAY.kirimJob("rampok_mulai " .. i, "*")
  beritaRampok(t)                              -- perampok sendiri juga melihat beritanya
  lapor("merampok " .. t.nama .. "\nalarm terkirim, bertahan!")
end

local function garis(cx, cy, derajat, panjang, rasio, r, g, b)
  local a = math.rad(derajat)
  for k = 1, 9 do
    local j = panjang * k / 9
    N.DRAW_RECT(cx + math.sin(a) * j / rasio, cy - math.cos(a) * j, 0.007 / rasio, 0.007, r, g, b, 255)
  end
end

local function jalankanBobol()
  local m = bobol
  N.DISABLE_ALL_CONTROL_ACTIONS(0)
  if not aktif() or sekarat() or tekan(202) then akhiriBobol(); return end
  if ya(N.HAS_ANIM_DICT_LOADED(DICT)) and not ya(N.IS_ENTITY_PLAYING_ANIM(me(), DICT, ANIM, 3)) then
    N.TASK_PLAY_ANIM(me(), DICT, ANIM, 8.0, -8.0, -1, 1, 0.0, false, false, false)
  end
  local dt = tonumber(N.GET_FRAME_TIME()) or 0.033
  local tekanX = tahan(201) and GetGameTimer() - m.mulai > 500
  if not tekanX then
    local geser = tonumber(N.GET_DISABLED_CONTROL_NORMAL(0, 30)) or 0.0
    if tahan(174) then geser = -0.6 elseif tahan(175) then geser = 0.6 end
    if math.abs(geser) > 0.15 then m.pin = math.max(-90.0, math.min(90.0, m.pin + geser * 90.0 * dt)) end
    m.silinder = math.max(0.0, m.silinder - 180.0 * dt)
  else
    -- makin jauh pin dari titik benar, makin sedikit silinder bisa berputar (solvePadding 4, maxDistFromSolve 45)
    local jauh = math.abs(m.pin - m.solusi)
    local batas = jauh <= 4 and 90.0 or math.max(0.0, (45.0 - jauh) / 45.0) * 90.0
    m.silinder = math.min(batas, m.silinder + 110.0 * dt)
    if m.silinder >= 90.0 then
      local i = m.i
      akhiriBobol()
      if INVENTORY.kurang(ITEM, 1) then mulaiRampok(i) end
      return
    end
    if m.silinder >= batas and GetGameTimer() >= m.rusakAt then
      m.rusakAt = GetGameTimer() + 150
      m.kuat = m.kuat - 10.0
      if m.kuat <= 0 then
        gagal = gagal + 1
        akhiriBobol()
        if math.random(1, 5) == 3 or gagal >= 3 then
          gagal = 0; INVENTORY.kurang(ITEM, 1); lapor("gagal! lockpick patah")
        else
          lapor("gagal! coba lagi")
        end
        return
      end
    end
  end
  local a = tonumber(N.GET_SCREEN_ASPECT_RATIO()) or (16 / 9)
  N.DRAW_RECT(0.5, 0.5, 0.34, 0.46, 0, 0, 0, 200)
  teks("BOBOL KUNCI", 0.5, 0.29, 0.55)
  garis(0.5, 0.5, m.pin, 0.13, a, 240, 200, 60)
  garis(0.5, 0.5, 90.0 + m.silinder, 0.09, a, 220, 220, 220)
  N.DRAW_RECT(0.5, 0.66, 0.2, 0.012, 60, 60, 60, 255)
  N.DRAW_RECT(0.4 + 0.001 * m.kuat, 0.66, 0.002 * m.kuat, 0.012, 220, 60, 60, 255)
  teks("Kiri/Kanan atur pin   Tahan X putar   O batal", 0.5, 0.68, 0.34)
end

---------------------------------------------------------------- pesan dari pemain lain (dipanggil JOB.pesan)
function RAMPOK.pesan(t, dari)
  local cmd, n = t[1], math.tointeger(tonumber(t[2]))
  if n and TEMPAT[n] then
    if cmd == "rampok_mulai" then
      habis[n] = GetGameTimer() + COOLDOWN_MS
      beritaRampok(TEMPAT[n])
      if JOB.job() == 1 and JOB.duty() then
        local p = TEMPAT[n]
        hapusBlip(blipPolisi[n])
        local b = N.ADD_BLIP_FOR_COORD(p.x, p.y, p.z)
        N.SET_BLIP_SPRITE(b, 161); N.SET_BLIP_SCALE(b, 2.0); N.SET_BLIP_COLOUR(b, 1)
        BLIP_AMAN[b], blipPolisi[n] = true, b
        N.SET_NEW_WAYPOINT(p.x, p.y)
        lapor("PERAMPOKAN!\n" .. p.nama)
      end
    elseif cmd == "rampok_selesai" or cmd == "rampok_batal" then
      if blipPolisi[n] then
        hapusBlip(blipPolisi[n]); blipPolisi[n] = nil
        lapor((cmd == "rampok_batal" and "perampokan batal\n" or "perampok berhasil kabur\n") .. TEMPAT[n].nama)
      end
    end
  end
end

---------------------------------------------------------------- loop
local function langkah()
  local now = GetGameTimer()
  if bobol then jalankanBobol(); return end

  local x, y, z = N.GET_ENTITY_COORDS(me(), true)
  if rampok then
    local t = TEMPAT[rampok.i]
    if sekarat() or (x - t.x) ^ 2 + (y - t.y) ^ 2 + (z - t.z) ^ 2 > JARAK_MAKS * JARAK_MAKS then
      ROLEPLAY.kirimJob("rampok_batal " .. rampok.i, "*")
      rampok = nil; lapor("perampokan dibatalkan!")
    elseif now >= rampok.akhir then
      JOB.tambahUang(rampok.hadiah)
      lapor("berhasil merampok\n+$" .. rampok.hadiah)
      ROLEPLAY.kirimJob("rampok_selesai " .. rampok.i, "*")
      rampok = nil
    else
      teks("WAKTU PERAMPOKAN " .. ((rampok.akhir - now) // 1000) .. " DETIK", 0.5, 0.08, 0.55)
    end
    return
  end

  for i, t in ipairs(TEMPAT) do
    local d = (x - t.x) ^ 2 + (y - t.y) ^ 2
    if d < 225.0 and math.abs(z - t.z) < 4.0 then
      N.DRAW_MARKER(1, t.x, t.y, t.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 0.8, 250, 0, 0, 100,
        false, false, 2, false, nil, nil, false)
      if d < 1.0 then
        teks("[D-pad Kanan] Rampok " .. t.nama, 0.5, 0.86, 0.45)
        if AKSI.tekan() then mulaiBobol(i) end
      end
    end
  end
end

CreateThread(function()
  local mintaAt = 0
  while true do
    if aktif() then
      if GetGameTimer() >= mintaAt then mintaAt = GetGameTimer() + 5000; ROLEPLAY.mintaPapan() end
      local ok, e = pcall(langkah)
      if not ok then
        if type(log) == "function" then log("roleplay: rampok: " .. tostring(e)) end
        bobol = nil
        Wait(1000)
      end
      Wait(0)
    else
      bobol, rampok = nil, nil
      for _, b in pairs(blipPolisi) do hapusBlip(b) end
      blipPolisi = {}
      Wait(1000)
    end
  end
end)
