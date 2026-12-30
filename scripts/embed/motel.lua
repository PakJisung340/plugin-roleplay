-- motel.lua: port lsrp-motels (ESX) untuk PS4.
-- Kamar motel HANYA ditambahkan admin lewat admin_gui.py (posisi pintu = posisi pemain yang dipilih). Data di PC: motel.json (relay.py).
-- Sewa Rp 50.000 per minggu HANYA lewat admin. Semua marker kamar terlihat; kalau sudah menyewa, hanya marker kamarku.
-- Di dalam kamar: lemari (isi ikut pemainnya, dipegang relay), ganti baju (outfit toko baju) dan pintu keluar. Tiap kamar terpisah: relay hanya
-- memperlihatkan pemain yang berada di kamar yang sama.
-- Paket: kirim "m<id> l | m <no> | k | b <no>", terima "m" (daftar).
local N = Native

local HARGA = 50000                                   -- sama dengan relay.py: SEWA_HARGA
local DALAM  = { x = 151.25, y = -1007.74, z = -99.00 }   -- Config lsrp-motels: roomLoc / roomExit
local LEMARI = { x = 151.83, y = -1001.32, z = -99.00 }   -- Config lsrp-motels: Inventory
local BAJU   = { x = 151.32, y = -1003.05, z = -99.00 }   -- Config lsrp-motels: Menu (dipakai untuk ganti baju)
local BLIP_TETAP = { x = 324.55, y = -212.44, z = 54.15 }   -- Pink Cage (Config lsrp-motels): ikon selalu ada
local UNDANG = { x = 154.47, y = -1005.92, z = -99.00 }   -- Config lsrp-motels: BedStash (dipakai untuk undang pemain)
local BATAS = 26.0                                    -- lebih jauh dari ini dari pintu dalam = sudah tidak di kamar
local MUAT_PETA_MP = true      -- interior motel milik peta online. Kalau game mati saat MASUK kamar, ubah jadi false
local POLL_MS, POLL_DALAM_MS = 10000, 3000

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function lapor(s) native.notify(s) end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function jarak(x, y, z, p) return math.sqrt((x - p.x) ^ 2 + (y - p.y) ^ 2 + (z - p.z) ^ 2) end
local function uang(n) return "Rp " .. tostring(math.floor(n)) end

local daftar, kunciLemari = {}, nil      -- daftar: { {no=, x=, y=, z=, status=0|1|2, menit=, nama=}, ... }
local blips, pollAt = {}, 0
local menu, sibuk = nil, false           -- menu: { no=, sel= }
local calon, menuU = {}, nil             -- pemain di depan pintu ({id=, nama=}); menuU = { sel= } saat memilih tamu
local sudahDiundang = {}                 -- no kamar yang undangannya sudah diberitahukan
local dalam = nil                        -- { no=, nama=, pintu={x,y,z} } selama di kamar

local function kirim(p) if ROLEPLAY and ROLEPLAY.kirimMotel then ROLEPLAY.kirimMotel(p) end end
local function cari(no) for _, m in ipairs(daftar) do if m.no == no then return m end end end

MOTEL = {}
function MOTEL.terbuka() return menu ~= nil or menuU ~= nil or sibuk end

---------------------------------------------------------------- blip di peta
local tandaBlip = ""
local function hapusBlip()
  for _, b in ipairs(blips) do
    if ya(N.DOES_BLIP_EXIST(b)) then
      local buf = native.alloc(4); native.poke(buf, "i32", b); N.REMOVE_BLIP(buf)
    end
    if BLIP_AMAN then BLIP_AMAN[b] = nil end
  end
  blips, tandaBlip = {}, ""
end

-- Satu ikon per motel (kamar berjarak <= 60 m digabung) supaya peta tidak penuh. Kamar milikku punya ikon sendiri.
local function kelompok()
  local t = { { x = BLIP_TETAP.x, y = BLIP_TETAP.y, z = BLIP_TETAP.z, status = 0 } }
  for _, m in ipairs(daftar) do
    local g
    if m.status ~= 1 then
      for _, q in ipairs(t) do
        if q.status ~= 1 and jarak(m.x, m.y, m.z, q) <= 60.0 then g = q; break end
      end
    end
    if not g then t[#t + 1] = { x = m.x, y = m.y, z = m.z, status = m.status }
    elseif m.status == 0 then g.status = 0 end          -- masih ada kamar kosong
  end
  return t
end

local function pasangBlip()
  local ikon = kelompok()
  local t = {}
  for _, m in ipairs(ikon) do t[#t + 1] = string.format("%.0f:%.0f:%d", m.x, m.y, m.status) end
  t = table.concat(t, ",")
  if t == tandaBlip then
    local lengkap = true
    for _, b in ipairs(blips) do
      if ya(N.DOES_BLIP_EXIST(b)) then N.SET_BLIP_DISPLAY(b, 4); N.SET_BLIP_ALPHA(b, 255) else lengkap = false end
    end
    if lengkap then return end
  end
  hapusBlip()
  tandaBlip = t
  for _, m in ipairs(ikon) do
    local b = N.ADD_BLIP_FOR_COORD(m.x, m.y, m.z)
    if BLIP_AMAN then BLIP_AMAN[b] = true end
    N.SET_BLIP_SPRITE(b, 475)
    N.SET_BLIP_DISPLAY(b, 4)                      -- tampil di peta dan radar untuk semua pemain
    N.SET_BLIP_COLOUR(b, m.status == 1 and 2 or (m.status == 2 and 1 or 3))
    N.SET_BLIP_SCALE(b, 0.8)
    N.SET_BLIP_AS_SHORT_RANGE(b, false)
    N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
    N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(m.status == 1 and "Kamar motelku" or "Motel")
    N.END_TEXT_COMMAND_SET_BLIP_NAME(b)
    blips[#blips + 1] = b
  end
end

---------------------------------------------------------------- balasan relay
function MOTEL.daftar(isi)
  local t, c = {}, {}
  for baris in tostring(isi):gmatch("[^\n]+") do
    local k = baris:match("^#(M%x+)$")
    local idc, namac = baris:match("^%+(%x+)|(.*)$")
    if k then kunciLemari = "0-" .. k
    elseif idc then c[#c + 1] = { id = idc, nama = namac }
    else
      local no, x, y, z, st, menit, nama = baris:match("^(%d+)|(%-?[%d%.]+)|(%-?[%d%.]+)|(%-?[%d%.]+)|(%d)|(%d+)|(.*)$")
      if no then
        t[#t + 1] = { no = tonumber(no), x = tonumber(x), y = tonumber(y), z = tonumber(z),
                      status = tonumber(st), menit = tonumber(menit), nama = nama }
      end
    end
  end
  daftar, calon = t, c
  local ada = {}
  for _, r in ipairs(t) do
    if r.status == 3 then
      ada[r.no] = true
      if not sudahDiundang[r.no] then lapor("kamu diundang masuk\n" .. r.nama) end
    end
  end
  sudahDiundang = ada
end

---------------------------------------------------------------- masuk / keluar kamar
local function pindah(p)
  local ped = N.PLAYER_PED_ID()
  N.DO_SCREEN_FADE_OUT(400); Wait(450)
  N.FREEZE_ENTITY_POSITION(ped, true)
  N.REQUEST_COLLISION_AT_COORD(p.x, p.y, p.z)
  N.SET_ENTITY_COORDS_NO_OFFSET(ped, p.x, p.y, p.z, false, false, false)
  Wait(900)
  N.FREEZE_ENTITY_POSITION(ped, false)
  N.DO_SCREEN_FADE_IN(400)
end

local petaDimuat = false
local function interiorSiap()
  local id = N.GET_INTERIOR_AT_COORDS(DALAM.x, DALAM.y, DALAM.z)
  if (not id or id == 0) and MUAT_PETA_MP and not petaDimuat then
    petaDimuat = true
    log("motel: memuat peta online (ON_ENTER_MP)")
    if not PETA_MP_SIAP then pcall(N.ON_ENTER_MP) end
    Wait(1500)
    id = N.GET_INTERIOR_AT_COORDS(DALAM.x, DALAM.y, DALAM.z)
  end
  log("motel: interior = " .. tostring(id))
  if not id or id == 0 then return false end
  N.PIN_INTERIOR_IN_MEMORY(id); N.REFRESH_INTERIOR(id)
  return true
end

local function masuk(m)
  if not interiorSiap() then lapor("interior motel tidak tersedia di game ini"); return end
  dalam = { no = m.no, nama = m.nama, tamu = m.status == 3, pintu = { x = m.x, y = m.y, z = m.z } }
  kirim("m " .. m.no)                  -- pisahkan dulu, baru pindah
  pindah(DALAM)
  pollAt = 0
end

local function keluar(pindahkan)
  if not dalam then return end
  local p = dalam.pintu
  dalam, menuU = nil, nil
  if pindahkan then pindah(p) end
  kirim("k")
end

local function jalankan(fn)
  if sibuk then return end
  sibuk = true
  CreateThread(function()
    local ok, e = pcall(fn)
    if not ok then log("motel: galat " .. tostring(e)); N.DO_SCREEN_FADE_IN(200) end
    sibuk = false
  end)
end

---------------------------------------------------------------- gambar
local function teks(s, x, y, skala, r, g, b)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(0.0, skala)
  N.SET_TEXT_COLOUR(r or 255, g or 255, b or 255, 255)
  N.SET_TEXT_CENTRE(true)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(s)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y, 0)
end

local function marker(p, r, g, b)
  N.DRAW_MARKER(1, p.x, p.y, p.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.8, 0.8, 0.4, r, g, b, 110,
    false, false, 2, false, nil, nil, false)
end

local function sisa(menit) return string.format("%d hari %d jam", menit // 1440, (menit % 1440) // 60) end

local function menuPintu()
  local m = cari(menu.no)
  if not m then menu = nil; return end
  if m.status ~= 1 and m.status ~= 3 then menu = nil; return end
  local pilihan = { { "Masuk kamar", function() jalankan(function() masuk(m) end) end } }
  N.DISABLE_ALL_CONTROL_ACTIONS(0)
  if tekan(172) then menu.sel = menu.sel - 1 end
  if tekan(173) then menu.sel = menu.sel + 1 end
  menu.sel = (menu.sel - 1) % #pilihan + 1
  N.DRAW_RECT(0.5, 0.42, 0.34, 0.10 + 0.045 * #pilihan, 0, 0, 0, 190)
  local y = 0.42 - (0.10 + 0.045 * #pilihan) / 2
  teks(m.nama, 0.5, y + 0.008, 0.48)
  teks(m.status == 3 and "kamu diundang" or ("sisa " .. sisa(m.menit)), 0.5, y + 0.045, 0.32, 180, 180, 180)
  for i, p in ipairs(pilihan) do
    local yy = y + 0.042 + i * 0.045
    if i == menu.sel then N.DRAW_RECT(0.5, yy + 0.017, 0.33, 0.042, 70, 104, 135, 255) end
    teks(p[1], 0.5, yy, 0.38)
  end
  if tekan(202) then menu = nil
  elseif tekan(201) then
    local aksi = pilihan[menu.sel][2]
    menu = nil
    aksi()
  end
end

local function menuUndang()
  local n = math.max(#calon, 1)
  N.DISABLE_ALL_CONTROL_ACTIONS(0)
  if tekan(172) then menuU.sel = menuU.sel - 1 end
  if tekan(173) then menuU.sel = menuU.sel + 1 end
  menuU.sel = (menuU.sel - 1) % n + 1
  local tinggi = 0.10 + 0.045 * n
  local y = 0.42 - tinggi / 2
  N.DRAW_RECT(0.5, 0.42, 0.34, tinggi, 0, 0, 0, 190)
  teks("Undang pemain", 0.5, y + 0.008, 0.48)
  teks("X: undang   O: tutup", 0.5, y + 0.045, 0.32, 180, 180, 180)
  if #calon == 0 then teks("tidak ada pemain di depan pintu", 0.5, y + 0.087, 0.38) end
  for i, c in ipairs(calon) do
    local yy = y + 0.042 + i * 0.045
    if i == menuU.sel then N.DRAW_RECT(0.5, yy + 0.017, 0.33, 0.042, 70, 104, 135, 255) end
    teks(c.nama, 0.5, yy, 0.38)
  end
  if tekan(202) then menuU = nil
  elseif tekan(201) and calon[menuU.sel] then
    local c = calon[menuU.sel]
    kirim("u " .. dalam.no .. " " .. c.id)
    lapor("undangan dikirim ke " .. c.nama)
    menuU = nil
  end
end

local function sibukLain()
  return (INVENTORY and INVENTORY.terbuka and INVENTORY.terbuka()) or (PHONE and PHONE.terbuka and PHONE.terbuka())
    or (TOKO_BAJU and TOKO_BAJU.terbuka())
end

CreateThread(function()
  while true do
    local tunggulama = 500
    if aktif() then
      local now = GetGameTimer()
      if now >= pollAt then
        pollAt = now + (dalam and POLL_DALAM_MS or POLL_MS)
        if dalam then kirim("m " .. dalam.no) end
        kirim("l")
      end
      pasangBlip()
      local ped = N.PLAYER_PED_ID()
      local x, y, z = N.GET_ENTITY_COORDS(ped, true)
      if sekarat() then
        menu, menuU = nil, nil
        if dalam then keluar(false) end                       -- pingsan di dalam: lepas dari kamar
      elseif sibuk then
        tunggulama = 0
      elseif dalam then
        tunggulama = 0
        local m = cari(dalam.no)
        if jarak(x, y, z, DALAM) > BATAS then
          keluar(false)                                       -- dipindahkan (admin / respawn)
        elseif m and m.status ~= 1 and m.status ~= 3 then
          lapor(dalam.tamu and "undangan berakhir" or "sewa kamar sudah habis")
          jalankan(function() keluar(true) end)
        elseif menuU then
          menuUndang()
        elseif not sibukLain() then
          marker(DALAM, 200, 60, 60)
          if not dalam.tamu then                              -- lemari, baju, undang: hanya pemilik
            marker(LEMARI, 60, 120, 220)
            marker(BAJU, 60, 200, 90)
            marker(UNDANG, 230, 190, 40)
          end
          if jarak(x, y, z, DALAM) < 1.3 then
            teks("D-pad KANAN: keluar kamar", 0.5, 0.9, 0.42)
            if AKSI and AKSI.tekan() then jalankan(function() keluar(true) end) end
          elseif dalam.tamu then                              -- tamu hanya bisa keluar
          elseif jarak(x, y, z, UNDANG) < 1.3 then
            teks("D-pad KANAN: undang pemain", 0.5, 0.9, 0.42)
            if AKSI and AKSI.tekan() then menuU = { sel = 1 } end
          elseif jarak(x, y, z, BAJU) < 0.9 then              -- jarak BAJU-LEMARI 1,8 m: dicek lebih dulu
            teks("D-pad KANAN: ganti baju", 0.5, 0.9, 0.42)
            if AKSI and AKSI.tekan() and TOKO_BAJU then TOKO_BAJU.lemariKamar() end
          elseif jarak(x, y, z, LEMARI) < 1.3 then
            teks("D-pad KANAN: buka lemari", 0.5, 0.9, 0.42)
            if AKSI and AKSI.tekan() and kunciLemari then INVENTORY.bukaBagasi(kunciLemari, "MOTEL") end
          end
        end
      elseif menu then
        tunggulama = 0
        local m = cari(menu.no)
        if not m or jarak(x, y, z, m) > 3.0 then menu = nil else menuPintu() end
      elseif not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then
        local punya = false
        for _, m in ipairs(daftar) do if m.status == 1 then punya = true end end
        local dekat, dDekat = nil, 1.3                        -- teks hanya untuk pintu terdekat (jarak pintu ~2 m)
        for _, m in ipairs(daftar) do
          local d = jarak(x, y, z, m)
          if d < 25.0 and (not punya or m.status == 1 or m.status == 3) then
            tunggulama = 0
            if m.status == 1 then marker(m, 60, 200, 90) elseif m.status == 3 then marker(m, 230, 190, 40) elseif m.status == 2 then marker(m, 200, 60, 60) else marker(m, 60, 120, 220) end
            if d < dDekat then dekat, dDekat = m, d end
          end
        end
        if dekat and not sibukLain() then
          if dekat.status == 1 then
            teks("D-pad KANAN: " .. dekat.nama, 0.5, 0.9, 0.42)
            if AKSI and AKSI.tekan() then menu = { no = dekat.no, sel = 1 } end
          elseif dekat.status == 3 then
            teks("D-pad KANAN: masuk " .. dekat.nama .. " (diundang)", 0.5, 0.9, 0.42)
            if AKSI and AKSI.tekan() then menu = { no = dekat.no, sel = 1 } end
          elseif dekat.status == 2 then
            teks(dekat.nama .. ": disewa orang lain", 0.5, 0.9, 0.42)
          else
            teks(dekat.nama, 0.5, 0.86, 0.42)
            teks("Sewa kamar 1 minggu Rp 50.000 - hubungi admin", 0.5, 0.9, 0.42)
          end
        end
      end
    else
      if #blips > 0 then hapusBlip() end
      daftar, menu, dalam, kunciLemari, pollAt, petaDimuat = {}, nil, nil, nil, 0, false
      calon, menuU, sudahDiundang = {}, nil, {}
    end
    Wait(tunggulama)
  end
end)
