-- motel.lua: port lsrp-motels (ESX) untuk PS4.
-- Kamar motel HANYA ditambahkan admin lewat admin_gui.py (posisi pintu = posisi pemain yang dipilih). Data di PC: motel.json (relay.py).
-- Sewa $50.000 per minggu (waktu nyata), satu pemain satu kamar. Di pintu / di dalam kamar tekan D-pad KANAN.
-- Di dalam kamar: lemari (isi ikut pemainnya, dipegang relay), ganti baju (outfit toko baju) dan pintu keluar. Tiap kamar terpisah: relay hanya
-- memperlihatkan pemain yang berada di kamar yang sama.
-- Paket: kirim "m<id> l | m <no> | k | s <no> <seq> | b <no>", terima "m" (daftar) dan "n" (hasil sewa).
local N = Native

local HARGA = 50000                                   -- sama dengan relay.py: SEWA_HARGA
local DALAM  = { x = 151.25, y = -1007.74, z = -99.00 }   -- Config lsrp-motels: roomLoc / roomExit
local LEMARI = { x = 151.83, y = -1001.32, z = -99.00 }   -- Config lsrp-motels: Inventory
local BAJU   = { x = 151.32, y = -1003.05, z = -99.00 }   -- Config lsrp-motels: Menu (dipakai untuk ganti baju)
local BATAS = 26.0                                    -- lebih jauh dari ini dari pintu dalam = sudah tidak di kamar
local MUAT_PETA_MP = true      -- interior motel milik peta online. Kalau game mati saat MASUK kamar, ubah jadi false
local POLL_MS, POLL_DALAM_MS = 10000, 3000

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function lapor(s) native.notify(s) end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function jarak(x, y, z, p) return math.sqrt((x - p.x) ^ 2 + (y - p.y) ^ 2 + (z - p.z) ^ 2) end
local function uang(n) return "$" .. tostring(math.floor(n)) end

local daftar, kunciLemari = {}, nil      -- daftar: { {no=, x=, y=, z=, status=0|1|2, menit=, nama=}, ... }
local blips, pollAt = {}, 0
local menu, sibuk = nil, false           -- menu: { no=, sel= }
local dalam = nil                        -- { no=, nama=, pintu={x,y,z} } selama di kamar
local tunggu, seq = nil, 0               -- sewa yang menunggu balasan: { seq=, no=, kirimAt=, coba=, pesan= }

local function kirim(p) if ROLEPLAY and ROLEPLAY.kirimMotel then ROLEPLAY.kirimMotel(p) end end
local function cari(no) for _, m in ipairs(daftar) do if m.no == no then return m end end end

MOTEL = {}
function MOTEL.terbuka() return menu ~= nil or sibuk end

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
  local t = {}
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
  if t == tandaBlip then return end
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
  local t = {}
  for baris in tostring(isi):gmatch("[^\n]+") do
    local k = baris:match("^#(M%x+)$")
    if k then kunciLemari = "0-" .. k
    else
      local no, x, y, z, st, menit, nama = baris:match("^(%d+)|(%-?[%d%.]+)|(%-?[%d%.]+)|(%-?[%d%.]+)|(%d)|(%d+)|(.*)$")
      if no then
        t[#t + 1] = { no = tonumber(no), x = tonumber(x), y = tonumber(y), z = tonumber(z),
                      status = tonumber(st), menit = tonumber(menit), nama = nama }
      end
    end
  end
  daftar = t
end

local PESAN_HASIL = { terisi = "kamar sudah disewa orang lain", punya = "kamu sudah menyewa kamar lain",
                      maks = "sewa sudah dibayar sampai 4 minggu", tolak = "kamar tidak tersedia" }

function MOTEL.hasil(d)
  local s, hasil = tostring(d):match("^(%d+) (%a+)")
  if not (tunggu and tonumber(s) == tunggu.seq) then return end
  tunggu = nil
  if hasil == "ok" then lapor("sewa motel dibayar " .. uang(HARGA) .. "\nberlaku 1 minggu")
  else
    if JOB and JOB.tambahUang then JOB.tambahUang(HARGA) end
    lapor((PESAN_HASIL[hasil] or "sewa ditolak") .. "\nuang dikembalikan")
  end
  pollAt = 0
end

local function sewa(no)
  if tunggu then lapor("tunggu sebentar"); return end
  if not (JOB and JOB.uang and JOB.uang() >= HARGA) then lapor("uang tunai tidak cukup\nsewa " .. uang(HARGA) .. " per minggu"); return end
  if JOB.kurangUang(HARGA) ~= HARGA then return end
  if seq == 0 then seq = GetGameTimer() % 100000000 end
  seq = seq + 1
  local pesan = string.format("s %d %d", no, seq)
  tunggu = { seq = seq, no = no, kirimAt = GetGameTimer(), coba = 1, pesan = pesan }
  kirim(pesan)
end

local function prosesSewa(now)
  if not tunggu or now - tunggu.kirimAt < 1500 then return end
  if tunggu.coba >= 5 then
    tunggu = nil
    if JOB and JOB.tambahUang then JOB.tambahUang(HARGA) end
    lapor("server motel tidak merespons\nuang dikembalikan")
  else
    tunggu.coba, tunggu.kirimAt = tunggu.coba + 1, now
    kirim(tunggu.pesan)
  end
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
    pcall(N.ON_ENTER_MP)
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
  dalam = { no = m.no, nama = m.nama, pintu = { x = m.x, y = m.y, z = m.z } }
  kirim("m " .. m.no)                  -- pisahkan dulu, baru pindah
  pindah(DALAM)
  pollAt = 0
end

local function keluar(pindahkan)
  if not dalam then return end
  local p = dalam.pintu
  dalam = nil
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
  if not m or m.status == 2 then menu = nil; return end
  local pilihan = m.status == 1
    and { { "Masuk kamar", function() jalankan(function() masuk(m) end) end } }
    or { { "Sewa 1 minggu (" .. uang(HARGA) .. ")", function() sewa(m.no) end } }
  N.DISABLE_ALL_CONTROL_ACTIONS(0)
  if tekan(172) then menu.sel = menu.sel - 1 end
  if tekan(173) then menu.sel = menu.sel + 1 end
  menu.sel = (menu.sel - 1) % #pilihan + 1
  N.DRAW_RECT(0.5, 0.42, 0.34, 0.10 + 0.045 * #pilihan, 0, 0, 0, 190)
  local y = 0.42 - (0.10 + 0.045 * #pilihan) / 2
  teks(m.nama, 0.5, y + 0.008, 0.48)
  teks(m.status == 1 and ("sisa " .. sisa(m.menit)) or "kosong", 0.5, y + 0.045, 0.32, 180, 180, 180)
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
      prosesSewa(now)
      pasangBlip()
      if tunggu then tunggulama = 0 end
      local ped = N.PLAYER_PED_ID()
      local x, y, z = N.GET_ENTITY_COORDS(ped, true)
      if sekarat() then
        menu = nil
        if dalam then keluar(false) end                       -- pingsan di dalam: lepas dari kamar
      elseif sibuk then
        tunggulama = 0
      elseif dalam then
        tunggulama = 0
        local m = cari(dalam.no)
        if jarak(x, y, z, DALAM) > BATAS then
          keluar(false)                                       -- dipindahkan (admin / respawn)
        elseif m and m.status ~= 1 then
          lapor("sewa kamar sudah habis")
          jalankan(function() keluar(true) end)
        elseif not sibukLain() then
          marker(DALAM, 200, 60, 60)
          marker(LEMARI, 60, 120, 220)
          marker(BAJU, 60, 200, 90)
          if jarak(x, y, z, DALAM) < 1.3 then
            teks("D-pad KANAN: keluar kamar", 0.5, 0.9, 0.42)
            if AKSI and AKSI.tekan() then jalankan(function() keluar(true) end) end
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
        for _, m in ipairs(daftar) do
          local d = jarak(x, y, z, m)
          if d < 25.0 then
            tunggulama = 0
            if m.status == 1 then marker(m, 60, 200, 90) elseif m.status == 2 then marker(m, 200, 60, 60) else marker(m, 60, 120, 220) end
            if d < 1.3 and not sibukLain() then
              if m.status == 2 then teks(m.nama .. ": disewa orang lain", 0.5, 0.9, 0.42)
              else
                teks("D-pad KANAN: " .. m.nama, 0.5, 0.9, 0.42)
                if AKSI and AKSI.tekan() then menu = { no = m.no, sel = 1 } end
              end
            end
          end
        end
      end
    else
      if #blips > 0 then hapusBlip() end
      daftar, menu, dalam, tunggu, kunciLemari, pollAt, petaDimuat = {}, nil, nil, nil, nil, 0, false
    end
    Wait(tunggulama)
  end
end)
