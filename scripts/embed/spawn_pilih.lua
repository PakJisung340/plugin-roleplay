-- spawn_pilih.lua: layar pilih lokasi spawn, port resource FiveM ip-spawnselect (client.lua + html).
--   * Kamera mulai dari langit (pos + 1500, menghadap ke bawah), pemain beku dan tidak terlihat.
--   * Menu di kiri atas: Bandara, Pelabuhan, dan "Lokasi Terakhir" (hanya kalau boleh, lihat di bawah).
--   * Pilih lokasi (X) -> kamera terbang ke atas lokasi itu lalu turun sampai 50 m di atas tanah; tombol hijau "Spawn" muncul.
--   * Spawn (X) -> menu memudar, layar hitam, kamera dilepas; roleplay.lua lalu memunculkan karakter di lokasi itu.
-- "Lokasi Terakhir" hanya ditawarkan kalau relay yang sama masih hidup sejak pemain terakhir main (roleplay.lua membandingkan
-- ID sesi relay dengan yang tercatat di file posisi). Relay baru nyala / sudah di-restart: hanya Bandara dan Pelabuhan.
--
-- Dipanggil roleplay.lua:  SPAWN_PILIH.pilih(posTerakhir)  -> tabel {x, y, z, h}, atau nil kalau keluar roleplay.
--   posTerakhir = {x, y, z, h} kalau boleh ditawarkan, nil kalau tidak.

local N = Native
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end

-- nilai asli client.lua
local CAM_Z1, CAM_Z2 = 1500.0, 50.0      -- tinggi kamera atas / akhir (di atas lokasi)
local TITIK1, TITIK2 = 75.0, 0.0         -- titik yang dilihat kamera atas / akhir (di atas lokasi)
local CAM1_MS, CAM2_MS = 500, 1000       -- lama kamera naik / turun

local LOKASI = {
  { label = "Bandara",   x = -1037.74, y = -2738.04, z = 20.1693, h = 282.91 },
  { label = "Pelabuhan", x = -724.07,  y = -1305.41, z = 5.1,     h = 0.0 },   -- resource asli tidak punya arah hadap untuk pelabuhan
}

-- tampilan html: tombol 28vh x 4.5vh di kiri 10vh, atas 2vh (layar PS4 16:9, jadi 1vh = 0.0056 lebar layar)
local LEBAR_TOMBOL, TINGGI_TOMBOL = 0.1575, 0.045
local X_TOMBOL = 0.05625 + LEBAR_TOMBOL / 2
local Y_ATAS, JARAK = 0.02, 0.0075

local function teks(str, x, y, skala, a)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(255, 255, 255, a)
  N.SET_TEXT_CENTRE(true)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

-- tombol: biasa rgba(10,10,10,.8), disorot (hover) merah rgba(177,36,36,.65), Spawn hijau rgba(32,158,16,.75 / .85)
local function gambarTombol(i, label, disorot, hijau, f)
  local y = Y_ATAS + TINGGI_TOMBOL / 2 + (i - 1) * (TINGGI_TOMBOL + JARAK)
  local r, g, b, a
  if hijau then
    r, g, b, a = 32, 158, 16, disorot and 217 or 191
  elseif disorot then
    r, g, b, a = 177, 36, 36, 166
  else
    r, g, b, a = 10, 10, 10, 204
  end
  N.DRAW_RECT(X_TOMBOL, y, LEBAR_TOMBOL, TINGGI_TOMBOL, r, g, b, math.floor(a * f))
  teks(label, X_TOMBOL, y - 0.0175, 0.36, math.floor(255 * f))
end

local function hancurkan(c)
  if c and c ~= 0 and ya(N.DOES_CAM_EXIST(c)) then
    N.SET_CAM_ACTIVE(c, false)
    N.DESTROY_CAM(c, true)
  end
end

SPAWN_PILIH = {}

function SPAWN_PILIH.pilih(posTerakhir)
  local daftar = {}
  for _, l in ipairs(LOKASI) do daftar[#daftar + 1] = l end
  if posTerakhir then
    daftar[#daftar + 1] = { label = "Lokasi Terakhir", x = posTerakhir.x, y = posTerakhir.y, z = posTerakhir.z, h = posTerakhir.h }
  end
  log("roleplay: pilih spawn, lokasi terakhir " .. (posTerakhir and "ditawarkan" or "tidak ditawarkan"))

  SPAWN_PILIH.jalan = true
  local ped = N.PLAYER_PED_ID()
  local px, py, pz = N.GET_ENTITY_COORDS(ped, true)
  -- kamera awal (spawnselector:setNui): di atas posisi pemain, menghadap ke bawah
  local cam = N.CREATE_CAM_WITH_PARAMS("DEFAULT_SCRIPTED_CAMERA", px, py, pz + CAM_Z1, -85.0, 0.0, 0.0, 100.0, false, 0)
  local cam2 = nil
  N.SET_CAM_ACTIVE(cam, true)
  N.RENDER_SCRIPT_CAMS(true, false, 1, true, true)
  N.FREEZE_ENTITY_POSITION(ped, true)
  N.SET_ENTITY_VISIBLE(ped, false, false)
  N.BUSYSPINNER_OFF()
  N.DO_SCREEN_FADE_IN(800)

  local sel = 1                 -- tombol yang disorot (D-pad atas / bawah)
  local terpilih = nil          -- lokasi yang sudah diklik (klikspawn)
  local fase, tFase = 0, 0      -- 1 = kamera naik (CAM1_MS), lalu turun
  local tujuan = nil            -- lokasi yang sedang dituju kamera
  local hasil = nil
  local tutup, tTutup = false, 0

  local function bersih()
    SPAWN_PILIH.jalan = false
    N.RENDER_SCRIPT_CAMS(false, false, 0, true, true)
    hancurkan(cam); hancurkan(cam2)
    cam, cam2 = nil, nil
    local p = N.PLAYER_PED_ID()
    N.SET_ENTITY_VISIBLE(p, true, false)
    N.FREEZE_ENTITY_POSITION(p, false)
  end

  while true do
    if not aktif() then bersih(); return nil end
    local now = GetGameTimer()
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    N.HIDE_HUD_AND_RADAR_THIS_FRAME()

    -- kamera: naik ke atas lokasi (SpawnAirport / SpawnPelabuhan), lalu turun dan pemain (tersembunyi) dipindah supaya area dimuat
    if fase == 1 and now - tFase >= CAM1_MS then
      hancurkan(cam)
      cam = N.CREATE_CAM_WITH_PARAMS("DEFAULT_SCRIPTED_CAMERA", tujuan.x, tujuan.y, tujuan.z + CAM_Z2, 300.0, 0.0, 0.0, 110.0, false, 0)
      N.POINT_CAM_AT_COORD(cam, tujuan.x, tujuan.y, tujuan.z + TITIK2)
      N.SET_CAM_ACTIVE_WITH_INTERP(cam, cam2, CAM2_MS, true, true)
      N.SET_ENTITY_COORDS_NO_OFFSET(N.PLAYER_PED_ID(), tujuan.x, tujuan.y, tujuan.z, false, false, false)
      fase = 0
    end

    -- menu
    local f = 1.0
    if tutup then f = math.max(0.0, 1.0 - (now - tTutup) / 500.0) end     -- body.fadeOut(500)
    local jumlah = #daftar + (terpilih and 1 or 0)
    for i, l in ipairs(daftar) do gambarTombol(i, l.label, i == sel and not tutup, false, f) end
    if terpilih then gambarTombol(#daftar + 1, "Spawn", sel == #daftar + 1 and not tutup, true, f) end

    if not tutup and not ROLEPLAY.tanpaHeadset then
      if tekan(172) then sel = (sel - 2) % jumlah + 1 end
      if tekan(173) then sel = sel % jumlah + 1 end
      if tekan(201) and fase == 0 then
        if sel <= #daftar then
          local l = daftar[sel]
          terpilih, tujuan = l, l
          log("roleplay: pilih spawn: " .. l.label)
          local baru = N.CREATE_CAM_WITH_PARAMS("DEFAULT_SCRIPTED_CAMERA", l.x, l.y, l.z + CAM_Z1, 300.0, 0.0, 0.0, 110.0, false, 0)
          N.POINT_CAM_AT_COORD(baru, l.x, l.y, l.z + TITIK1)
          N.SET_CAM_ACTIVE_WITH_INTERP(baru, cam, CAM1_MS, true, true)
          hancurkan(cam2)
          cam2 = baru
          fase, tFase = 1, now
        else
          tutup, tTutup = true, now
        end
      end
    elseif tutup and now - tTutup >= 500 then
      -- SpawnPlayer: layar hitam 500 ms, tunggu 1 detik, kamera dilepas
      N.DO_SCREEN_FADE_OUT(500)
      local t = GetGameTimer()
      while GetGameTimer() - t < 1000 do
        N.DISABLE_ALL_CONTROL_ACTIONS(0)
        Wait(0)
      end
      hasil = { x = terpilih.x, y = terpilih.y, z = terpilih.z, h = terpilih.h }
      bersih()
      log(string.format("roleplay: spawn dipilih: %s (%.1f %.1f %.1f)", terpilih.label, hasil.x, hasil.y, hasil.z))
      return hasil
    end
    Wait(0)
  end
end
