-- rumah.lua: port esx_property (ESX) untuk PS4, dengan blip dan marker seperti motel.lua.
-- Daftar rumah / apartemen dan posisinya ada di rumah_data.lua. Pemiliknya HANYA diatur admin lewat admin_gui.py
-- (sama dengan esx_property dengan EnablePlayerManagement = true: admin yang jadi agen properti). Data di PC: rumah.json (relay.py).
-- Di dalam rumah: titik menu (undang pemain, ganti baju, berangkas) hanya untuk pemilik, dan pintu keluar. Tiap rumah terpisah: relay hanya
-- memperlihatkan pemain yang berada di rumah yang sama.
-- Garasi rumah: titiknya diatur admin ("Set garasi"). Marker + ikon hanya untuk pemilik; menu ambil / simpan memakai garasi.lua.
-- Paket: kirim "p<id> l | m <no> | k | u <no> <ID>", terima "p" (daftar).
local N = Native

local BATAS = 60.0                    -- lebih jauh dari ini dari semua titik dalam = sudah tidak di rumah
local POLL_MS, POLL_DALAM_MS = 10000, 3000

local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function lapor(s) native.notify(s) end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function jarak(x, y, z, p) return math.sqrt((x - p.x) ^ 2 + (y - p.y) ^ 2 + (z - p.z) ^ 2) end
-- titik data esx_property ada yang setinggi lantai, ada yang setinggi badan: jarak datar + selisih tinggi yang longgar
local function diTitik(x, y, z, p, r) return (x - p.x) ^ 2 + (y - p.y) ^ 2 < r * r and math.abs(z - p.z) < 2.5 end

-- harga yang ditampilkan di marker (sama untuk semua rumah); pembayarannya diurus admin
local HARGA_PERMANEN, HARGA_SEWA = "Rp 500.000", "Rp 100.000"

local status = {}                     -- no rumah -> { st = 1 milikku | 2 milik orang | 3 diundang, menit = sisa (-1 = dibeli) }
local siap, kunciLemari = false, nil  -- siap: daftar dari relay sudah diterima
local blips, tandaBlip, pollAt = {}, "", 0
local menu, sibuk = nil, false        -- menu: { judul=, info=, item = { {teks, fn} }, sel= }
local garasi = {}                     -- no rumah milikku -> { x=, y=, z=, h= }
local calon = {}                      -- pemain di depan pintu ({id=, nama=})
local sudahDiundang = {}
local dalam = nil                     -- { u = unit, pintu = pintu, tamu = bool } selama di rumah

local function kirim(p) if ROLEPLAY and ROLEPLAY.kirimRumah then ROLEPLAY.kirimRumah(p) end end
local function st(no) return status[no] and status[no].st or 0 end

RUMAH = {}
function RUMAH.terbuka() return menu ~= nil or sibuk end
-- dipakai roleplay.lua: posisi yang disimpan selama di dalam rumah = depan pintunya (interior belum tentu dimuat saat masuk lagi)
function RUMAH.posisiLuar() return dalam and dalam.pintu.luar or nil end

-- dipakai garasi.lua: garasi rumahku yang berada dalam jarak r dari (x, y, z), bentuknya sama dengan garasi mafia
function RUMAH.garasi(x, y, z, r)
  if dalam then return nil end
  for _, g in pairs(garasi) do
    if jarak(x, y, z, g) < r then
      local m = { g.x, g.y, g.z }
      return { nama = "Garasi_Rumah", Marker = m, Spawner = { g.x, g.y, g.z - 1.0 }, Deleter = m, Heading = g.h }
    end
  end
  return nil
end

-- status pintu (untuk blip dan marker): 1 ada rumahku, 3 aku diundang, 0 masih ada yang dijual, 2 semua milik orang
local function statusPintu(p)
  local punya, undang, kosong = false, false, false
  for _, u in ipairs(p.unit) do
    local s = st(u.no)
    if s == 1 then punya = true elseif s == 3 then undang = true elseif s == 0 then kosong = true end
  end
  return punya and 1 or (undang and 3 or (kosong and 0 or 2))
end

local WARNA_MARKER = { [0] = { 60, 120, 220 }, [1] = { 60, 200, 90 }, [2] = { 200, 60, 60 }, [3] = { 230, 190, 40 } }

---------------------------------------------------------------- blip di peta
local function hapusBlip()
  for _, b in ipairs(blips) do
    if ya(N.DOES_BLIP_EXIST(b)) then
      local buf = native.alloc(4); native.poke(buf, "i32", b); N.REMOVE_BLIP(buf)
    end
    if BLIP_AMAN then BLIP_AMAN[b] = nil end
  end
  blips, tandaBlip = {}, ""
end

-- ikon hanya untuk rumah yang kubeli / kusewa; rumah lain dan undangan tidak tampil di peta
local function pasangBlip()
  local punya = {}
  for _, p in ipairs(RUMAH_PINTU) do
    if statusPintu(p) == 1 then punya[#punya + 1] = p end
  end
  local titik, ada = {}, {}              -- garasi rumahku (apartemen satu gedung berbagi satu titik)
  for _, g in pairs(garasi) do
    local k = string.format("%.0f:%.0f", g.x, g.y)
    if not ada[k] then ada[k] = true; titik[#titik + 1] = { x = g.x, y = g.y, z = g.z, k = k } end
  end
  table.sort(titik, function(a, b) return a.k < b.k end)
  local tanda = {}
  for _, p in ipairs(punya) do tanda[#tanda + 1] = p.nama end
  for _, g in ipairs(titik) do tanda[#tanda + 1] = g.k end
  tanda = table.concat(tanda, ",")
  if tanda == tandaBlip then
    local lengkap = true
    for _, b in ipairs(blips) do
      if ya(N.DOES_BLIP_EXIST(b)) then N.SET_BLIP_DISPLAY(b, 4); N.SET_BLIP_ALPHA(b, 255) else lengkap = false end
    end
    if lengkap then return end
  end
  hapusBlip()
  tandaBlip = tanda
  for _, p in ipairs(punya) do
    local b = N.ADD_BLIP_FOR_COORD(p.pintu.x, p.pintu.y, p.pintu.z)
    if BLIP_AMAN then BLIP_AMAN[b] = true end
    N.SET_BLIP_SPRITE(b, 357)
    N.SET_BLIP_DISPLAY(b, 4)
    N.SET_BLIP_COLOUR(b, 2)
    N.SET_BLIP_SCALE(b, 0.8)
    N.SET_BLIP_AS_SHORT_RANGE(b, false)
    N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
    N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME("Rumahku")
    N.END_TEXT_COMMAND_SET_BLIP_NAME(b)
    blips[#blips + 1] = b
  end
  for _, g in ipairs(titik) do
    local b = N.ADD_BLIP_FOR_COORD(g.x, g.y, g.z)
    if BLIP_AMAN then BLIP_AMAN[b] = true end
    N.SET_BLIP_SPRITE(b, 290)                             -- sama dengan ikon garasi umum, warna hijau
    N.SET_BLIP_DISPLAY(b, 2)                              -- garasi.lua: Display 4 tidak muncul di PS4 untuk ikon ini
    N.SET_BLIP_COLOUR(b, 2)
    N.SET_BLIP_SCALE(b, 0.8)
    N.SET_BLIP_AS_SHORT_RANGE(b, false)
    N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
    N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME("Garasi Rumahku")
    N.END_TEXT_COMMAND_SET_BLIP_NAME(b)
    blips[#blips + 1] = b
  end
end

---------------------------------------------------------------- balasan relay
local function namaUnit(no)
  for _, p in ipairs(RUMAH_PINTU) do
    for _, u in ipairs(p.unit) do if u.no == no then return u.nama end end
  end
  return "rumah " .. no
end

function RUMAH.daftar(isi)
  local t, c, gr = {}, {}, {}
  for baris in tostring(isi):gmatch("[^\n]+") do
    local k = baris:match("^#(H%x+)$")
    local idc, namac = baris:match("^%+(%x+)|(.*)$")
    if k then kunciLemari = "0-" .. k
    elseif idc then c[#c + 1] = { id = idc, nama = namac }
    else
      local no, s, menit = baris:match("^(%d+)|(%d)|(%-?%d+)$")
      if no then t[tonumber(no)] = { st = tonumber(s), menit = tonumber(menit) } end
      local gn, gx, gy, gz, gh = baris:match("^g(%d+)|(%-?[%d%.]+)|(%-?[%d%.]+)|(%-?[%d%.]+)|(%-?[%d%.]+)$")
      if gn then gr[tonumber(gn)] = { x = tonumber(gx), y = tonumber(gy), z = tonumber(gz), h = tonumber(gh) } end
    end
  end
  status, calon, garasi, siap = t, c, gr, true
  local ada = {}
  for no, r in pairs(t) do
    if r.st == 3 then
      ada[no] = true
      if not sudahDiundang[no] then lapor("kamu diundang masuk\n" .. namaUnit(no)) end
    end
  end
  sudahDiundang = ada
end

---------------------------------------------------------------- masuk / keluar rumah
local function pindah(p)
  local ped = N.PLAYER_PED_ID()
  N.FREEZE_ENTITY_POSITION(ped, true)
  N.REQUEST_COLLISION_AT_COORD(p.x, p.y, p.z)
  N.SET_ENTITY_COORDS(ped, p.x, p.y, p.z, false, false, false, false)   -- seperti esx_property: z dianggap tinggi lantai
  Wait(900)
  N.FREEZE_ENTITY_POSITION(ped, false)
end

local petaDimuat = false
local function idInterior(p) local id = N.GET_INTERIOR_AT_COORDS(p.x, p.y, p.z); return (id and id ~= 0) and id or nil end

local function cabutIpl(u)
  for _, n in ipairs(u.ipl) do pcall(N.REMOVE_IPL, n) end
end

local function interiorSiap(u)
  if not petaDimuat and (#u.ipl > 0 or not idInterior(u.dalam)) then
    petaDimuat = true
    log("rumah: memuat peta online (ON_ENTER_MP)")
    pcall(N.ON_ENTER_MP)
    Wait(1500)
  end
  for _, n in ipairs(u.ipl) do
    log("rumah: REQUEST_IPL " .. n)
    N.REQUEST_IPL(n)
    local t = GetGameTimer()
    while not ya(N.IS_IPL_ACTIVE(n)) and GetGameTimer() - t < 5000 do Wait(0) end
  end
  local t = GetGameTimer()
  local id = idInterior(u.dalam)
  while not id and GetGameTimer() - t < 2000 do Wait(100); id = idInterior(u.dalam) end
  log("rumah: interior " .. u.nama .. " = " .. tostring(id))
  if not id then cabutIpl(u); return false end
  N.PIN_INTERIOR_IN_MEMORY(id); N.REFRESH_INTERIOR(id)
  return true
end

local function masuk(p, u)
  N.DO_SCREEN_FADE_OUT(400); Wait(450)
  if interiorSiap(u) then
    dalam = { u = u, pintu = p, tamu = st(u.no) == 3 }
    kirim("m " .. u.no)                -- pisahkan dulu, baru pindah
    pindah(u.dalam)
    pollAt = 0
  else
    lapor("interior rumah ini tidak tersedia di game ini")
  end
  N.DO_SCREEN_FADE_IN(400)
end

local function keluar(pindahkan)
  if not dalam then return end
  local u, p = dalam.u, dalam.pintu
  if pindahkan then
    N.DO_SCREEN_FADE_OUT(400); Wait(450)
    pindah(p.luar)
  end
  dalam, menu = nil, nil
  cabutIpl(u)
  kirim("k")
  if pindahkan then N.DO_SCREEN_FADE_IN(400) end
end

local function jalankan(fn)
  if sibuk then return end
  sibuk = true
  CreateThread(function()
    local ok, e = pcall(fn)
    if not ok then log("rumah: galat " .. tostring(e)); N.DO_SCREEN_FADE_IN(200) end
    sibuk = false
  end)
end

---------------------------------------------------------------- gambar + menu
local function teks(s, x, y, skala, r, g, b)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(0.0, skala)
  N.SET_TEXT_COLOUR(r or 255, g or 255, b or 255, 255)
  N.SET_TEXT_CENTRE(true)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(s)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y, 0)
end

-- marker ditaruh di lantai tempat pemain berdiri kalau tingginya dekat dengan titik data
local function marker(p, pz, c)
  local z = p.z
  if math.abs(pz - 1.0 - z) < 2.0 then z = pz - 1.0 end
  N.DRAW_MARKER(1, p.x, p.y, z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.8, 0.8, 0.4, c[1], c[2], c[3], 110,
    false, false, 2, false, nil, nil, false)
end

local function sisa(menit)
  if menit < 0 then return "milik sendiri" end
  return string.format("sisa sewa %d hari %d jam", menit // 1440, (menit % 1440) // 60)
end

local function bukaMenu(judul, info, item) menu = { judul = judul, info = info, item = item, sel = 1 } end

local TAMPIL = 8                       -- baris menu yang tampil sekaligus (apartemen bisa puluhan kamar)
local function gambarMenu()
  local n = #menu.item
  N.DISABLE_ALL_CONTROL_ACTIONS(0)
  if tekan(172) then menu.sel = menu.sel - 1 end
  if tekan(173) then menu.sel = menu.sel + 1 end
  menu.sel = (menu.sel - 1) % n + 1
  local awal = math.max(1, math.min(menu.sel - TAMPIL // 2, n - TAMPIL + 1))
  local baris = math.min(n, TAMPIL)
  local tinggi = 0.10 + 0.045 * baris
  local y = 0.42 - tinggi / 2
  N.DRAW_RECT(0.5, 0.42, 0.40, tinggi, 0, 0, 0, 190)
  teks(menu.judul, 0.5, y + 0.008, 0.48)
  teks(menu.info, 0.5, y + 0.045, 0.32, 180, 180, 180)
  for i = 1, baris do
    local k = awal + i - 1
    local yy = y + 0.042 + i * 0.045
    if k == menu.sel then N.DRAW_RECT(0.5, yy + 0.017, 0.39, 0.042, 70, 104, 135, 255) end
    teks(menu.item[k][1], 0.5, yy, 0.38)
  end
  if tekan(202) then menu = nil
  elseif tekan(201) then
    local fn = menu.item[menu.sel][2]
    menu = nil
    if fn then fn() end
  end
end

-- menu di pintu: satu baris per rumah yang bisa kumasuki
local function menuPintu(p)
  local item = {}
  for _, u in ipairs(p.unit) do
    local s = st(u.no)
    if s == 1 or s == 3 then
      local ket = s == 3 and "diundang" or sisa(status[u.no].menit)
      item[#item + 1] = { "Masuk " .. u.nama .. " (" .. ket .. ")", function() jalankan(function() masuk(p, u) end) end }
    end
  end
  bukaMenu(p.nama, "X: pilih   O: tutup", item)
end

local function menuUndang()
  local item, no = {}, dalam.u.no
  for _, c in ipairs(calon) do
    item[#item + 1] = { c.nama, function() kirim("u " .. no .. " " .. c.id); lapor("undangan dikirim ke " .. c.nama) end }
  end
  if #item == 0 then item[1] = { "tidak ada pemain di depan pintu" } end
  bukaMenu("Undang pemain", "X: undang   O: tutup", item)
end

local function menuDalam()
  bukaMenu(dalam.u.nama, "X: pilih   O: tutup", {
    { "Undang pemain", menuUndang },
    { "Pakaian", function() if TOKO_BAJU then TOKO_BAJU.lemariKamar() end end },
    { "Berangkas rumah", function() if kunciLemari then INVENTORY.bukaBagasi(kunciLemari, "RUMAH") end end },
  })
end

local function sibukLain()
  return (INVENTORY and INVENTORY.terbuka and INVENTORY.terbuka()) or (PHONE and PHONE.terbuka and PHONE.terbuka())
    or (TOKO_BAJU and TOKO_BAJU.terbuka()) or (MOTEL and MOTEL.terbuka())
end

local function petunjuk(s) teks("D-pad KANAN: " .. s, 0.5, 0.9, 0.42) end
local function aksi() return AKSI and AKSI.tekan() end

---------------------------------------------------------------- loop utama
local function diDalam(x, y, z)
  local u, m = dalam.u, status[dalam.u.no]
  marker(u.keluar, z, WARNA_MARKER[2])
  if not dalam.tamu then marker(u.menu, z, WARNA_MARKER[1]) end
  -- tamu hanya bisa keluar
  if not dalam.tamu and m and diTitik(x, y, z, u.menu, 1.3) then
    petunjuk("menu rumah")
    if aksi() then menuDalam() end
  elseif diTitik(x, y, z, u.keluar, 1.3) then
    petunjuk("keluar rumah")
    if aksi() then jalankan(function() keluar(true) end) end
  end
end

local function diLuar(x, y, z)
  local dekat
  for _, p in ipairs(RUMAH_PINTU) do
    if jarak(x, y, z, p.pintu) < 25.0 then
      marker(p.pintu, z, WARNA_MARKER[statusPintu(p)])
      if diTitik(x, y, z, p.pintu, 1.3) then dekat = p end
    end
  end
  if not dekat or sibukLain() then return end
  local s = statusPintu(dekat)
  if s == 1 or s == 3 then
    petunjuk(s == 3 and (dekat.nama .. " (diundang)") or dekat.nama)
    if aksi() then menuPintu(dekat) end
  elseif s == 2 then
    teks(dekat.nama .. ": sudah dimiliki orang lain", 0.5, 0.9, 0.42)
  else
    teks(dekat.nama, 0.5, 0.82, 0.42)
    teks("Permanen " .. HARGA_PERMANEN .. "  |  Sewa 1 minggu " .. HARGA_SEWA, 0.5, 0.86, 0.42)
    teks("hubungi admin", 0.5, 0.9, 0.42)
  end
end

local function dekatPintu(x, y, z)
  for _, p in ipairs(RUMAH_PINTU) do if jarak(x, y, z, p.pintu) < 25.0 then return true end end
  return false
end

CreateThread(function()
  while true do
    local tunggu = 500
    if aktif() then
      local now = GetGameTimer()
      if now >= pollAt then
        pollAt = now + (dalam and POLL_DALAM_MS or POLL_MS)
        if dalam then kirim("m " .. dalam.u.no) end
        kirim("l")
      end
      if siap then pasangBlip() end
      local ped = N.PLAYER_PED_ID()
      local x, y, z = N.GET_ENTITY_COORDS(ped, true)
      if sekarat() then
        menu = nil
        if dalam then keluar(false) end                       -- pingsan di dalam: lepas dari rumah
      elseif sibuk then
        tunggu = 0
      elseif dalam then
        tunggu = 0
        local u, s = dalam.u, st(dalam.u.no)
        if jarak(x, y, z, u.dalam) > BATAS and jarak(x, y, z, u.keluar) > BATAS and jarak(x, y, z, u.menu) > BATAS then
          keluar(false)                                       -- dipindahkan (admin / respawn)
        elseif s ~= 1 and s ~= 3 then
          lapor(dalam.tamu and "undangan berakhir" or "kepemilikan rumah sudah habis")
          menu = nil
          jalankan(function() keluar(true) end)
        elseif menu then
          gambarMenu()
        elseif not sibukLain() then
          diDalam(x, y, z)
        end
      elseif siap and menu then
        tunggu = 0
        gambarMenu()
      elseif siap and not ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) and dekatPintu(x, y, z) then
        tunggu = 0
        diLuar(x, y, z)
      end
    else
      if #blips > 0 then hapusBlip() end
      status, siap, menu, dalam, kunciLemari, pollAt, petaDimuat = {}, false, nil, nil, nil, 0, false
      calon, sudahDiundang, garasi = {}, {}, {}
    end
    Wait(tunggu)
  end
end)
