-- jisung_admin.lua: menu jisung_admin versi PS4. Buka: L1 + X (juga saat admin sedang sekarat).
-- Heal / Revive (diri sendiri atau dari admin lain) saat sekarat langsung membangunkan dengan darah, lapar, dan haus penuh.
-- Hanya untuk admin di server.cfg (PC). Aksi ke teman diteruskan relay.py.

local N = Native

local CUACA = { "auto", "EXTRASUNNY", "CLEAR", "NEUTRAL", "SMOG", "FOGGY", "OVERCAST", "CLOUDS", "CLEARING",
  "RAIN", "THUNDER", "SNOW", "BLIZZARD", "SNOWLIGHT", "XMAS", "HALLOWEEN" }
local JAM = { 6, 9, 12, 15, 18, 21, 0 }
local SENJATA = { "appistol", "assaultrifle", "bullpupshotgun", "carbinerifle", "combatpistol", "compactrifle",
  "revolver", "heavysniper", "heavysniper_mk2", "hominglauncher", "machinepistol", "microsmg", "minismg",
  "molotov", "pistol", "pistol50", "pumpshotgun", "smg", "sniperrifle", "specialcarbine", "stungun" }
local SKIN = { "mp_m_freemode_01", "mp_f_freemode_01", "a_m_y_hipster_01", "s_m_y_cop_01", "u_m_y_zombie_01", "a_c_husky" }
local UANG = { 500, 1000, 5000, 10000, 50000, 100000, 1000000 }
local OBJEK = { "prop_barrier_work05", "prop_roadcone02a", "prop_mp_ramp_02", "prop_bench_01a", "prop_beach_fire" }

local on = {}          -- tombol nyala/mati
local pesan = ""
local mobilKu

local function me() return N.PLAYER_PED_ID() end
local function mobil()
  if N.IS_PED_IN_ANY_VEHICLE(me(), false) then return N.GET_VEHICLE_PED_IS_IN(me(), false) end
end
local function yangDigerakkan() return mobil() or me() end

local function muat(nama)
  local model = native.joaat(nama)
  if not N.IS_MODEL_IN_CDIMAGE(model) then return nil end
  N.REQUEST_MODEL(model)
  local t = GetGameTimer()
  while not N.HAS_MODEL_LOADED(model) do
    if GetGameTimer() - t > 5000 then return nil end
    Wait(0)
  end
  return model
end

-- yang dipindah saat teleport: mobil hanya kalau aku sopirnya. Sebagai pembonceng cukup badanku (mobilnya dipegang PS4 sopir).
local function yangDipindah()
  local v = mobil()
  if v and N.GET_PED_IN_VEHICLE_SEAT(v, -1) == me() then return v end
  return me()
end

local function pindah(x, y, z)
  N.SET_ENTITY_COORDS_NO_OFFSET(yangDipindah(), x, y, z, false, false, false)
end

-- duduk lagi di mobil pemain sopirId setelah teleport. Mobil tiruannya baru muncul setelah posisi baru sampai lewat server.
local function naikLagi(sopirId, kursi, x, y)
  CreateThread(function()
    N.FREEZE_ENTITY_POSITION(me(), true)            -- jangan jatuh selagi tanah belum termuat
    local batas = GetGameTimer() + 10000
    while GetGameTimer() < batas do
      local P = ROLEPLAY.semua()[sopirId]
      local r = P and P.remote
      if r and P.veh and N.DOES_ENTITY_EXIST(P.veh) and math.abs(r.x - x) < 150.0 and math.abs(r.y - y) < 150.0 then
        local isi = N.GET_PED_IN_VEHICLE_SEAT(P.veh, kursi)
        if isi ~= 0 and isi ~= nil and isi ~= me() then
          for k = 0, (N.GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS(P.veh) or 0) - 1 do
            local p = N.GET_PED_IN_VEHICLE_SEAT(P.veh, k)
            if p == 0 or p == nil then kursi = k; break end
          end
        end
        N.FREEZE_ENTITY_POSITION(me(), false)
        N.SET_PED_INTO_VEHICLE(me(), P.veh, kursi)
        return
      end
      Wait(200)
    end
    N.FREEZE_ENTITY_POSITION(me(), false)
  end)
end

-- catat siapa saja yang semobil denganku SEBELUM teleport
local function semobil()
  local v = mobil()
  if not v then return nil end
  local g = { penumpang = {} }
  for k = -1, (N.GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS(v) or 0) - 1 do
    local ped = N.GET_PED_IN_VEHICLE_SEAT(v, k)
    if ped == me() then
      g.kursiku = k
      if k == -1 then g.sopir = ROLEPLAY.id() end
    elseif ped and ped ~= 0 then
      for id, P in pairs(ROLEPLAY.semua()) do
        if P.ped == ped then
          g.penumpang[#g.penumpang + 1] = { id = id, kursi = k }
          if k == -1 then g.sopir = id end
        end
      end
    end
  end
  return g
end

-- setelah teleport: suruh yang tadi semobil ikut pindah
local function ajak(g, x, y, z)
  if not g or not g.sopir then return end
  for _, p in ipairs(g.penumpang) do
    local cmd = string.format("ikut %s %.2f %.2f %.2f %d", g.sopir, x, y, z, p.kursi)
    ROLEPLAY.kirimKe(p.id, cmd)
    CreateThread(function() Wait(400); ROLEPLAY.kirimKe(p.id, cmd) end)      -- diulang: paket UDP bisa hilang
  end
  if g.kursiku and g.kursiku >= 0 then naikLagi(g.sopir, g.kursiku, x, y) end
end

local function teleport(x, y, z)
  local g = semobil()
  pindah(x, y, z)
  ajak(g, x, y, z)
end

local ikutTerakhir = 0

local function pulihkan()
  -- sedang sekarat: kematian.lua menahan darah di 101, jadi bangunkan lewat sistem itu (darah penuh)
  if KEMATIAN and KEMATIAN.sekarat and KEMATIAN.tolong then KEMATIAN.tolong(true); return end
  N.SET_ENTITY_HEALTH(me(), N.GET_ENTITY_MAX_HEALTH(me()))
end

local sedangHidupkan = false
local function hidupkan()
  -- sekarat: transisi layar hitam sudah dijalankan kematian.lua
  if KEMATIAN and KEMATIAN.sekarat then pulihkan(); return end
  if sedangHidupkan then return end
  sedangHidupkan = true
  CreateThread(function()
    local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
    N.DO_SCREEN_FADE_OUT(1500)
    local t = GetGameTimer()
    while not ya(N.IS_SCREEN_FADED_OUT()) and GetGameTimer() - t < 3000 do Wait(0) end
    if ya(N.IS_ENTITY_DEAD(me())) then
      local x, y, z = N.GET_ENTITY_COORDS(me(), true)
      N.NETWORK_RESURRECT_LOCAL_PLAYER(x, y, z, N.GET_ENTITY_HEADING(me()), true, false)
      Wait(0)
    end
    pulihkan()
    Wait(2500)
    N.DO_SCREEN_FADE_IN(2500)
    sedangHidupkan = false
  end)
end

local function beriSenjata(nama)
  if INVENTORY and INVENTORY.bisaBawaSenjata and not INVENTORY.bisaBawaSenjata(nama) then
    native.notify("tidak bisa bawa lebih dari " .. INVENTORY.maksSenjata() .. " senjata\ninventory senjata penuh")
    return
  end
  N.GIVE_WEAPON_TO_PED(me(), native.joaat("weapon_" .. nama), 250, false, true)
end

-- lewat SINKRON_DUNIA (sinkron_dunia.lua) supaya jadwal jam / cuaca otomatis ikut perintah admin
local function aturCuaca(nama)
  if SINKRON_DUNIA then SINKRON_DUNIA.aturCuaca(nama) end
  if tostring(nama):lower() ~= "auto" then N.SET_WEATHER_TYPE_NOW_PERSIST(nama) end
end
local function aturJam(h)
  if SINKRON_DUNIA then SINKRON_DUNIA.aturJam(h) else N.SET_CLOCK_TIME(h, 0, 0) end
end
local function bekukanWaktu(v)
  if SINKRON_DUNIA then SINKRON_DUNIA.bekukan(v) else N.PAUSE_CLOCK(v) end
end

local dariGui                                 -- diisi setelah menu di bawah dibuat

---------------------------------------------------------------- tulisan "keluar kota" melayang di tempat pemain keluar
local LAMA_TULISAN = 30000      -- ms tulisan bertahan
local JARAK_BACA   = 20.0       -- meter: lebih jauh dari ini tidak digambar
local tulisanKeluar = {}        -- [id pemain] = { x, y, z, nama, id, sampai }

local function baris(teks, dy)
  N.SET_TEXT_FONT(4); N.SET_TEXT_SCALE(0.35, 0.35); N.SET_TEXT_COLOUR(255, 255, 255, 255)
  N.SET_TEXT_CENTRE(true); N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(teks)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(0.0, dy)
end

CreateThread(function()
  while true do
    local jeda = 500
    if next(tulisanKeluar) then
      jeda = 0
      local now = GetGameTimer()
      local px, py, pz = N.GET_ENTITY_COORDS(N.PLAYER_PED_ID(), true)
      for id, t in pairs(tulisanKeluar) do
        if now >= t.sampai or not ROLEPLAY.aktif() then
          tulisanKeluar[id] = nil
        elseif (px - t.x) ^ 2 + (py - t.y) ^ 2 + (pz - t.z) ^ 2 <= JARAK_BACA ^ 2 then
          N.SET_DRAW_ORIGIN(t.x, t.y, t.z + 0.3, 0)
          baris("~r~KELUAR KOTA", 0.0)
          baris(t.nama .. "  (ID " .. t.id .. ")", 0.028)
          N.CLEAR_DRAW_ORIGIN()
        end
      end
    end
    Wait(jeda)
  end
end)

-- perintah yang datang dari admin lain (relay.py sudah memeriksa bahwa pengirimnya admin)
ROLEPLAY.perintah = function(isi)
  if not ROLEPLAY.aktif() then return end
  local pesan = isi:match("^notif (.+)$")          -- pengumuman dari PC server (kirim_notif.bat lewat relay.py)
  if pesan then
    if NOTIF and NOTIF.layar then NOTIF.layar(pesan) else native.notify("PENGUMUMAN\n" .. pesan) end
    return
  end
  local pribadi = isi:match("^pesan (.+)$")        -- pesan pribadi dari admin_gui.py
  if pribadi then
    if NOTIF and NOTIF.layar then NOTIF.layar(pribadi, 8000, "PESAN PRIBADI") else native.notify("PESAN PRIBADI\n" .. pribadi) end
    return
  end
  local id, x, y, z, nama = isi:match("^keluar3d (%x+) (%S+) (%S+) (%S+) (.+)$")   -- pemain keluar di dekatku (relay.py)
  if id then
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    if x and y and z then
      tulisanKeluar[id] = { x = x, y = y, z = z, nama = nama, id = id, sampai = GetGameTimer() + LAMA_TULISAN }
    end
    return
  end
  local cmd, a, b, c, d, e = table.unpack((function()
    local t = {}
    for w in isi:gmatch("%S+") do t[#t+1] = w end
    return t
  end)())
  if cmd == "freeze" then on.dibekukan = a == "1"; N.FREEZE_ENTITY_POSITION(yangDigerakkan(), on.dibekukan)
  elseif cmd == "bring" and tonumber(a) and tonumber(b) and tonumber(c) then teleport(tonumber(a), tonumber(b), tonumber(c))
  elseif cmd == "ikut" and a and tonumber(b) and tonumber(c) and tonumber(d) and tonumber(e) then
    if GetGameTimer() - ikutTerakhir < 3000 then return end      -- kiriman ulang
    ikutTerakhir = GetGameTimer()
    local x, y, z, kursi = tonumber(b), tonumber(c), tonumber(d), math.tointeger(tonumber(e))
    if not kursi then return end
    pindah(x, y, z + 0.5)
    if kursi >= 0 then naikLagi(a, kursi, x, y) end
  elseif cmd == "heal" then pulihkan()
  elseif cmd == "revive" then hidupkan()
  elseif cmd == "gaib" and a then                    -- admin "Tidak terlihat": "gaib <id admin> <0/1>"
    local P = ROLEPLAY.semua()[a]
    if P then P.gaibSampai = b == "1" and GetGameTimer() + 4000 or nil end
  elseif cmd == "kill" then N.SET_ENTITY_HEALTH(me(), 0)
  elseif cmd == "slap" then N.APPLY_FORCE_TO_ENTITY(me(), 1, 0.0, 0.0, 12.0, 0.0, 0.0, 0.0, 0, false, true, true, false, true)
  elseif cmd == "weapon" and a then beriSenjata(a)
  elseif cmd == "weather" and a then aturCuaca(a)
  elseif cmd == "time" and tonumber(a) then aturJam(math.tointeger(tonumber(a)))
  elseif cmd == "blackout" then N.SET_ARTIFICIAL_LIGHTS_STATE(a == "1")
  elseif cmd == "freezetime" then bekukanWaktu(a == "1")
  elseif (cmd == "addmoney" or cmd == "setmoney") and tonumber(a) and JOB then
    local n = math.max(0, math.min(math.floor(tonumber(a)), 100000000))
    if cmd == "addmoney" and JOB.tambahUang then JOB.tambahUang(n); native.notify("admin menambah uangmu\n+$" .. n)
    elseif cmd == "setmoney" and JOB.setUang then JOB.setUang(n); native.notify("admin mengatur uangmu\n$" .. n) end
  elseif (cmd == "addbank" or cmd == "setbank") and tonumber(a) and BANK then
    local n = math.max(0, math.min(math.floor(tonumber(a)), 100000000))
    if cmd == "addbank" then BANK.tambah(n); native.notify("admin menambah saldo bankmu\n+$" .. n)
    elseif BANK.atur then BANK.atur(n); native.notify("admin mengatur saldo bankmu\n$" .. n) end
  elseif cmd == "hapusinv" and a then
    if INVENTORY and INVENTORY.hapusAdmin then INVENTORY.hapusAdmin(a); native.notify("admin menghapus isi inventorymu") end
  elseif cmd == "giveitem" and a and tonumber(b) then
    if INVENTORY and INVENTORY.beriAdmin then INVENTORY.beriAdmin(a, tonumber(b), "admin") end
  elseif cmd == "givelisensi" and a then
    if a == "senjata" and TOKO_SENJATA and TOKO_SENJATA.setIzin then
      TOKO_SENJATA.setIzin(true); native.notify("admin memberimu lisensi senjata")
    elseif (a == "sim_mobil" or a == "sim_motor") and SIM and SIM.setSIM then
      SIM.setSIM(SIM.bitmask() | (a == "sim_mobil" and 1 or 2))      -- 1 = mobil, 2 = motor (sama dengan relay.py)
      native.notify("admin memberimu SIM " .. (a == "sim_mobil" and "mobil" or "motor"))
    end
  elseif cmd == "givevehicle" and a then
    if VEHICLESHOP and VEHICLESHOP.beri then VEHICLESHOP.beri(a, "admin", b) end
  elseif cmd == "setjob" and tonumber(a) then
    if JOB and JOB.setJob then JOB.setJob(a, true, b) end     -- job + grade ditetapkan admin (tanpa grade = boss)
  elseif cmd == "gui" and a and dariGui then dariGui(a, b)
  end
end

---------------------------------------------------------------- isi menu
local function aksi(label, fn) return { label, fn } end

local function daftar(isi, fn)
  local m = {}
  for _, v in ipairs(isi) do m[#m+1] = aksi(tostring(v), function() fn(v) end) end
  return m
end

local function saklar(label, key, ubah)
  return { label, function()
    on[key] = not on[key]
    if ubah then ubah(on[key]) end
  end, key = key }
end

local function dunia(cmd, nilai) ROLEPLAY.kirim(cmd .. " " .. nilai) end   -- samakan di teman

-- submenu job lalu grade (nama diambil dari job.lua / job_titik.lua); kirim(id, grade) dipanggil saat dipilih, 0 = pengangguran.
-- Job tanpa grade (job bebas) langsung dikirim.
local function menuAturJob(kirim)
  local m = {}
  for i = 1, (JOB and JOB.jumlah and JOB.jumlah() or 0) do
    if not JOB.tampil or JOB.tampil(i) then                     -- slot mafia kosong disembunyikan
      local d = TITIK and TITIK[i]
      if d and d.grade and #d.grade > 0 then
        m[#m+1] = { JOB.namaJob(i), buat = function()
          local g = {}
          for n, e in ipairs(d.grade) do                        -- grade mulai dari 0 (terendah)
            g[#g+1] = aksi((n - 1) .. " - " .. e[2], function() kirim(i, n - 1) end)
          end
          return g
        end }
      else
        m[#m+1] = aksi(JOB.namaJob(i), function() kirim(i) end)
      end
    end
  end
  m[#m+1] = aksi("Pengangguran", function() kirim(0) end)
  return m
end

-- kendaraan DLC dari server (resources/*/resource.cfg): isinya diisi ulang di tempat tiap daftar dari server berubah.
-- Mobil yang dimunculkan didaftarkan ke mobil_dunia.lua sebagai kendaraan dinas, jadi terlihat semua pemain (juga saat parkir).
local mobilAdmin                              -- satu mobil admin saja: relay membatasi kendaraan dinas per pemain
local bufHapusMobil

local function hapusMobilAdmin()
  local v = mobilAdmin
  mobilAdmin = nil
  if not (v and N.DOES_ENTITY_EXIST(v)) then return end
  local sopir = N.GET_PED_IN_VEHICLE_SEAT(v, -1)
  if sopir and sopir ~= 0 and sopir ~= me() then return end       -- sedang dibawa pemain lain: biarkan
  if DUNIA and DUNIA.lepasEntitas then DUNIA.lepasEntitas(v) end   -- hilang juga di layar pemain lain
  bufHapusMobil = bufHapusMobil or native.alloc(4)
  N.SET_ENTITY_AS_MISSION_ENTITY(v, true, true)
  native.poke(bufHapusMobil, "i32", v)
  N.DELETE_VEHICLE(bufHapusMobil)
end

local function munculkanMobil(d)
  hapusMobilAdmin()
  local ok, hasil = RESOURCE.munculkan(d)
  if not ok then pesan = hasil; return end
  mobilAdmin, mobilKu = hasil, hasil
  if DUNIA and DUNIA.daftarDinas then
    DUNIA.daftarDinas(hasil, { ganti = function(baru) mobilAdmin, mobilKu = baru, baru end })
    if MODIF and MODIF.simpan then MODIF.simpan(hasil) end
  end
  pesan = d.label .. " siap"
end

local MENU_SERVER = {}
local versiMenuServer = -1
local function isiMenuServer()
  for i = #MENU_SERVER, 1, -1 do MENU_SERVER[i] = nil end
  for _, d in ipairs(RESOURCE and RESOURCE.kendaraan or {}) do
    MENU_SERVER[#MENU_SERVER + 1] = aksi(d.label, function() munculkanMobil(d) end)
  end
  if #MENU_SERVER == 0 then
    MENU_SERVER[1] = aksi("(belum ada kendaraan DLC)", function() pesan = "Daftar belum diunduh atau kosong" end)
  end
  versiMenuServer = RESOURCE and RESOURCE.versi or -1
end
isiMenuServer()

local KENDARAAN = {
  { "Munculkan mobil", MENU_SERVER },
  aksi("Hapus kendaraan yang dikendarai", function()
    local v = mobil()
    if not v then pesan = "Kamu tidak sedang di dalam kendaraan"; return end
    local sopir = N.GET_PED_IN_VEHICLE_SEAT(v, -1)
    if sopir and sopir ~= 0 and sopir ~= me() then pesan = "Kamu harus di kursi sopir"; return end
    if DUNIA and DUNIA.lepasEntitas then DUNIA.lepasEntitas(v) end   -- hilang juga di layar pemain lain
    if v == mobilKu then mobilKu = nil end
    local buf = native.alloc(4)
    N.SET_ENTITY_AS_MISSION_ENTITY(v, true, true)
    native.poke(buf, "i32", v)
    N.DELETE_VEHICLE(buf)
    native.free(buf)
    pesan = "Kendaraan dihapus"
  end),
  aksi("Perbaiki", function() local v = mobil(); if v then N.SET_VEHICLE_FIXED(v); N.SET_VEHICLE_ENGINE_ON(v, true, true, false); if DUNIA and DUNIA.siarPerbaikan then DUNIA.siarPerbaikan(v) end end end),
  aksi("Bersihkan", function() local v = mobil(); if v then N.SET_VEHICLE_DIRT_LEVEL(v, 0.0) end end),
  aksi("Max performa", function()
    local v = mobil(); if not v then return end
    N.SET_VEHICLE_MOD_KIT(v, 0)
    for _, t in ipairs({ 11, 12, 13, 15, 16 }) do N.SET_VEHICLE_MOD(v, t, N.GET_NUM_VEHICLE_MODS(v, t) - 1, false) end
    N.TOGGLE_VEHICLE_MOD(v, 18, true)
    if MODIF and MODIF.simpan then MODIF.simpan(v) end
  end),
  aksi("Max semua tuning", function()
    local v = mobil(); if not v then return end
    N.SET_VEHICLE_MOD_KIT(v, 0)
    for t = 0, 16 do
      local n = N.GET_NUM_VEHICLE_MODS(v, t)
      if n > 0 then N.SET_VEHICLE_MOD(v, t, n - 1, false) end
    end
    N.TOGGLE_VEHICLE_MOD(v, 18, true)
    if MODIF and MODIF.simpan then MODIF.simpan(v) end
  end),
}

-- Beri item: huruf awal -> item -> jumlah. Dibangun saat menu dibuka (katalog item ada di inventory.lua), kirim(kode, jumlah) dipanggil di akhir.
local JUMLAH_ITEM = { 1, 2, 5, 10, 25, 50, 99 }
local function menuBeriItem(kirim)
  local grup, urut = {}, {}
  for _, it in ipairs(INVENTORY and INVENTORY.katalog and INVENTORY.katalog() or {}) do
    local h = it.nama:sub(1, 1):upper()
    if not h:match("%a") then h = "#" end
    if not grup[h] then grup[h] = {}; urut[#urut + 1] = h end
    local kode = it.kode
    grup[h][#grup[h] + 1] = { it.nama, buat = function()
      return daftar(JUMLAH_ITEM, function(n) kirim(kode, n) end)
    end }
  end
  table.sort(urut)
  local m = {}
  for _, h in ipairs(urut) do m[#m + 1] = { h, grup[h] } end
  if #m == 0 then m[1] = aksi("(inventory.lua belum aktif)", function() pesan = "Daftar item belum tersedia" end) end
  return m
end

-- Beri kendaraan: daftar dari resource.cfg server. Masuk ke garasi pemain (plat baru), bukan muncul di jalan.
-- keyboard layar; return "ABC123", atau nil kalau dibatalkan / format salah
local function ketikPlat()
  N.DISPLAY_ONSCREEN_KEYBOARD(0, "FMMC_KEY_TIP8", "", "", "", "", "", 7)
  local status = 0
  while status == 0 do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    Wait(0)
    status = N.UPDATE_ONSCREEN_KEYBOARD()
  end
  local s = status == 1 and tostring(N.GET_ONSCREEN_KEYBOARD_RESULT() or "") or nil
  Wait(200)                                   -- supaya tombol konfirmasi tidak terbaca lagi oleh menu
  if not s then pesan = "Dibatalkan"; return nil end
  local h, d = s:upper():match("^%s*(%a%a%a) ?(%d%d%d)%s*$")
  if not h then pesan = "Format plat: ABC 123"; return nil end
  return h .. d
end

local function pilihPlat(kirim, model)
  return {
    aksi("Plat acak", function() kirim(model) end),
    aksi("Plat custom (ketik)", function()
      local plat = ketikPlat()
      if plat then kirim(model, plat) end
    end),
  }
end

local function menuBeriKendaraan(kirim)
  local m = {}
  for _, d in ipairs(RESOURCE and RESOURCE.kendaraan or {}) do
    local id = d.id
    m[#m + 1] = { d.label, buat = function() return pilihPlat(kirim, id) end }
  end
  if #m == 0 then m[1] = aksi("(resource.cfg kosong / belum diunduh)", function() pesan = "Daftar belum diunduh atau kosong" end) end
  return m
end

local UTILITY = {
  { "Beri item sendiri", buat = function()
      return menuBeriItem(function(kode, n)
        if INVENTORY and INVENTORY.beriAdmin and INVENTORY.beriAdmin(kode, n, "admin") then pesan = "Item masuk x" .. n else pesan = "Inventory penuh / item tidak valid" end
      end)
    end },
  { "Beri kendaraan sendiri", buat = function()
      return menuBeriKendaraan(function(model, plat)
        if VEHICLESHOP and VEHICLESHOP.beri and VEHICLESHOP.beri(model, "admin", plat) then pesan = "Kendaraan masuk garasi" else pesan = "Gagal (lihat notifikasi)" end
      end)
    end },
  { "Menu kendaraan", KENDARAAN },
  { "Atur job sendiri", buat = function()
      return menuAturJob(function(i, g)
        if JOB and JOB.setJob and JOB.setJob(i, false, g) then pesan = "Job dan grade diatur" else pesan = "job.lua belum aktif" end
      end)
    end },
  { "Tambah uang sendiri", daftar(UANG, function(n)
      if JOB and JOB.tambahUang then JOB.tambahUang(n); pesan = "Uang +" .. n else pesan = "job.lua belum aktif" end
    end) },
  { "Set uang sendiri", daftar({ 0, 1000, 10000, 100000, 1000000 }, function(n)
      if JOB and JOB.setUang then JOB.setUang(n); pesan = "Uang diatur " .. n else pesan = "job.lua belum aktif" end
    end) },
  { "Ganti skin", daftar(SKIN, function(nama)
      local model = muat(nama)
      if not model then pesan = "Model gagal dimuat"; return end
      N.SET_PLAYER_MODEL(N.PLAYER_ID(), model)
      N.SET_PED_DEFAULT_COMPONENT_VARIATION(me())
      N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
    end) },
  aksi("Isi makan & minum", function()
    if STATUS then STATUS.isi(); pesan = "Makan dan minum penuh" else pesan = "status.lua belum aktif" end
  end),
  saklar("No Clip", "noclip", function(nyala)
    local e = yangDigerakkan()
    N.FREEZE_ENTITY_POSITION(e, nyala)
    N.SET_ENTITY_COLLISION(e, not nyala, not nyala)
  end),
  aksi("Teleport ke waypoint", function()
    local blip = N.GET_FIRST_BLIP_INFO_ID(8)
    if not N.DOES_BLIP_EXIST(blip) then pesan = "Pasang waypoint dulu"; return end
    local x, y = N.GET_BLIP_INFO_ID_COORD(blip)
    local g = semobil()
    local e, out, z = yangDipindah(), native.alloc(4), nil
    N.FREEZE_ENTITY_POSITION(e, true)
    for h = 1000, 0, -50 do           -- cari ketinggian sampai tanah termuat
      pindah(x, y, h + 0.0)
      N.REQUEST_COLLISION_AT_COORD(x, y, h + 0.0)
      Wait(50)
      if N.GET_GROUND_Z_FOR_3D_COORD(x, y, h + 0.0, out, false) then z = native.peek(out, "f32"); break end
    end
    native.free(out)
    pindah(x, y, (z or 200.0) + 1.0)
    N.FREEZE_ENTITY_POSITION(e, false)
    ajak(g, x, y, (z or 200.0) + 1.0)
  end),
  aksi("Bunuh diri", function() N.SET_ENTITY_HEALTH(me(), 0) end),
  aksi("Revive", hidupkan),
  aksi("Heal", pulihkan),
  aksi("Armor", function() N.SET_PED_ARMOUR(me(), 100) end),
  { "Ambil senjata", daftar(SENJATA, beriSenjata) },
  aksi("Isi peluru senjata", function()
    N.ADD_AMMO_TO_PED(me(), N.GET_SELECTED_PED_WEAPON(me()), 1000)
  end),
  saklar("Peluru tak habis", "peluru", function(v) N.SET_PED_INFINITE_AMMO_CLIP(me(), v) end),
  saklar("Stamina tak habis", "stamina", function(v) JISUNG_INF_STAMINA = v end),   -- dibaca hud.lua
  saklar("God Mode", "god", function(v)
    N.SET_PLAYER_INVINCIBLE(N.PLAYER_ID(), v); N.SET_ENTITY_INVINCIBLE(me(), v)
  end),
  saklar("Tidak terlihat", "gaib", function(v) N.SET_ENTITY_VISIBLE(me(), not v, false) end),
  saklar("Tampilkan koordinat", "koordinat"),
}

local DUNIA = {
  { "Cuaca", daftar(CUACA, function(c) aturCuaca(c); dunia("weather", c) end) },
  { "Jam", daftar(JAM, function(h) aturJam(h); dunia("time", h) end) },
  saklar("Blackout", "blackout", function(v) N.SET_ARTIFICIAL_LIGHTS_STATE(v); dunia("blackout", v and 1 or 0) end),
  saklar("Bekukan waktu", "waktu", function(v) bekukanWaktu(v); dunia("freezetime", v and 1 or 0) end),
  { "Munculkan objek", daftar(OBJEK, function(nama)
      local model = muat(nama)
      if not model then pesan = "Model gagal dimuat"; return end
      local x, y, z = N.GET_ENTITY_COORDS(me(), true)
      local h = math.rad(N.GET_ENTITY_HEADING(me()))
      N.CREATE_OBJECT(model, x - math.sin(h) * 3.0, y + math.cos(h) * 3.0, z - 1.0, false, false, true)
      N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
    end) },
  { "Hapus kendaraan", daftar({ 5, 20, 50, 100 }, function(r)
      local x, y, z = N.GET_ENTITY_COORDS(me(), true)
      N.CLEAR_AREA_OF_VEHICLES(x, y, z, r + 0.0, false, false, false, false, false, false)
    end) },
}

---------------------------------------------------------------- perintah admin_gui.py: "gui <label_menu> [nilai]"
-- Menjalankan isi menu yang sama di PS4 pemain tujuan. saklar: nilai 1/0; submenu: nilai = label pilihan.
dariGui = function(label, nilai)
  label = label:gsub("_", " ")
  CreateThread(function()                     -- beberapa aksi memakai Wait()
    if label == "mobil" then                  -- munculkan kendaraan DLC (nilai = id)
      for _, d in ipairs(RESOURCE and RESOURCE.kendaraan or {}) do
        if d.id == nilai then munculkanMobil(d) end
      end
      return
    end
    for _, menu in ipairs({ UTILITY, KENDARAAN, DUNIA }) do
      for _, item in ipairs(menu) do
        if item[1] == label then
          if item.key then
            if (on[item.key] == true) ~= (nilai == "1") then item[2]() end
          elseif type(item[2]) == "function" then item[2]()
          elseif type(item[2]) == "table" then
            for _, pilih in ipairs(item[2]) do
              if pilih[1] == nilai then pilih[2]() end
            end
          end
          return
        end
      end
    end
  end)
end

---------------------------------------------------------------- player list
local function cariPemain(id)
  for _, p in ipairs(ROLEPLAY.daftar()) do if p.id == id then return p end end
end

-- kirim perintah ke satu pemain; gagal kalau dia sudah keluar dari server
local function keTarget(id, cmd)
  if not cariPemain(id) then pesan = "Pemain sudah keluar"; return end
  ROLEPLAY.kirimKe(id, cmd)
  pesan = "Terkirim"
end

---------------------------------------------------------------- spectate
-- Ped admin disembunyikan 3 m di bawah target (supaya server mengirim datanya), kamera mengelilingi target.
-- relay.py diberi tahu ("spectate 1") supaya ped admin tidak dikirim ke pemain lain.
local tumpukan = {}   -- menu yang sedang terbuka; kosong = tertutup
local spec            -- { id, nama, cam, asal, ... } selama spectate

local function berhentiSpectate()
  local s = spec
  if not s then return end
  spec = nil
  N.RENDER_SCRIPT_CAMS(false, false, 0, true, true)
  N.DESTROY_CAM(s.cam, false)
  N.SET_ENTITY_COORDS_NO_OFFSET(me(), s.x, s.y, s.z, false, false, false)
  N.SET_ENTITY_HEADING(me(), s.h)
  N.SET_ENTITY_COLLISION(me(), true, true)
  N.FREEZE_ENTITY_POSITION(me(), on.dibekukan == true)
  N.SET_ENTITY_VISIBLE(me(), not on.gaib, false)
  N.SET_ENTITY_INVINCIBLE(me(), on.god == true)
  CreateThread(function()
    Wait(700)                        -- posisi asli sampai dulu di server, baru admin ditampilkan lagi
    if not spec then ROLEPLAY.spectate = nil; ROLEPLAY.kirim("spectate 0") end
  end)
end

local function mulaiSpectate(id)
  local p
  for _, q in ipairs(ROLEPLAY.daftar()) do if q.id == id then p = q end end
  if not p then pesan = "Pemain sudah keluar"; return end
  if mobil() then pesan = "Keluar dari kendaraan dulu"; return end
  if on.noclip then pesan = "Matikan No Clip dulu"; return end
  if KEMATIAN and KEMATIAN.sekarat then pesan = "Tidak bisa saat sekarat"; return end
  local x, y, z = N.GET_ENTITY_COORDS(me(), true)
  local cam = N.CREATE_CAM("DEFAULT_SCRIPTED_CAMERA", true)
  spec = { id = id, nama = p.nama, cam = cam, x = x, y = y, z = z, h = N.GET_ENTITY_HEADING(me()),
           tx = p.x, ty = p.y, tz = p.z, yaw = 0.0, pitch = -15.0, jarak = 5.0, mulai = GetGameTimer(), lapor = 0, minta = 0 }
  ROLEPLAY.spectate = true           -- roleplay.lua: posisi tidak disimpan, tidak dianggap AFK
  ROLEPLAY.kirim("spectate 1")
  N.RENDER_SCRIPT_CAMS(true, false, 0, true, true)
  tumpukan = {}
end

local function langkahSpectate()
  local s, now = spec, GetGameTimer()
  N.DISABLE_ALL_CONTROL_ACTIONS(0)
  if now - s.lapor >= 2000 then s.lapor = now; ROLEPLAY.kirim("spectate 1") end     -- diulang: paket UDP bisa hilang
  if now - s.minta >= 1000 then s.minta = now; ROLEPLAY.mintaDaftar() end
  local p
  for _, q in ipairs(ROLEPLAY.daftar()) do if q.id == s.id then p = q end end
  if (now - s.mulai > 3000 and not p) or (now - s.mulai > 500 and N.IS_DISABLED_CONTROL_JUST_PRESSED(0, 202)) then
    berhentiSpectate(); return
  end
  local P = ROLEPLAY.semua()[s.id]
  if P and P.ped and N.DOES_ENTITY_EXIST(P.ped) then s.tx, s.ty, s.tz = N.GET_ENTITY_COORDS(P.ped, true)
  elseif P and P.remote then s.tx, s.ty, s.tz = P.remote.x, P.remote.y, P.remote.z
  elseif p then s.tx, s.ty, s.tz = p.x, p.y, p.z end

  local e = me()
  N.FREEZE_ENTITY_POSITION(e, true)
  N.SET_ENTITY_COLLISION(e, false, false)
  N.SET_ENTITY_VISIBLE(e, false, false)
  N.SET_ENTITY_INVINCIBLE(e, true)
  N.SET_ENTITY_COORDS_NO_OFFSET(e, s.tx, s.ty, s.tz - 3.0, false, false, false)

  -- stik kanan: putar kamera, L2 / R2: jauh / dekat
  s.yaw = s.yaw - N.GET_DISABLED_CONTROL_NORMAL(0, 1) * 3.0
  s.pitch = math.max(-70.0, math.min(20.0, s.pitch - N.GET_DISABLED_CONTROL_NORMAL(0, 2) * 2.0))
  local zoom = (N.IS_DISABLED_CONTROL_PRESSED(0, 228) and 1 or 0) - (N.IS_DISABLED_CONTROL_PRESSED(0, 229) and 1 or 0)
  s.jarak = math.max(2.0, math.min(20.0, s.jarak + zoom * 0.15))
  local yw, pt = math.rad(s.yaw), math.rad(s.pitch)
  N.SET_CAM_COORD(s.cam, s.tx + math.sin(yw) * math.cos(pt) * s.jarak, s.ty - math.cos(yw) * math.cos(pt) * s.jarak,
    s.tz + 0.6 - math.sin(pt) * s.jarak)
  N.POINT_CAM_AT_COORD(s.cam, s.tx, s.ty, s.tz + 0.6)
end

-- pengaturan untuk satu pemain yang dipilih dari Player List
local function menuPemain(id)
  return {
    aksi("Spectate", function() mulaiSpectate(id) end),
    aksi("Datangi (goto)", function()
      local p = cariPemain(id)
      if p then teleport(p.x + 2.0, p.y, p.z + 0.5) else pesan = "Pemain sudah keluar" end
    end),
    aksi("Tarik ke sini (bring)", function()
      local x, y, z = N.GET_ENTITY_COORDS(me(), true)
      keTarget(id, string.format("bring %.2f %.2f %.2f", x + 2.0, y, z + 0.5))
    end),
    aksi("Bekukan", function() keTarget(id, "freeze 1") end),
    aksi("Lepaskan", function() keTarget(id, "freeze 0") end),
    aksi("Heal", function() keTarget(id, "heal") end),
    aksi("Revive", function() keTarget(id, "revive") end),
    aksi("Slay", function() keTarget(id, "kill") end),
    aksi("Slap", function() keTarget(id, "slap") end),
    { "Beri senjata", daftar(SENJATA, function(s) keTarget(id, "weapon " .. s) end) },
    { "Beri item", buat = function()
        return menuBeriItem(function(kode, n) keTarget(id, "giveitem " .. kode .. " " .. n) end)
      end },
    { "Beri kendaraan", buat = function()
        return menuBeriKendaraan(function(model, plat) keTarget(id, "givevehicle " .. model .. (plat and (" " .. plat) or "")) end)
      end },
    { "Tambah uang", daftar(UANG, function(n) keTarget(id, "addmoney " .. n) end) },
    { "Set uang", daftar({ 0, 1000, 10000, 100000, 1000000 }, function(n) keTarget(id, "setmoney " .. n) end) },
    { "Atur job & grade", buat = function()
        return menuAturJob(function(i, g) keTarget(id, "setjob " .. i .. (g and (" " .. g) or "")) end)
      end },
    aksi("Kick", function()
      if cariPemain(id) then ROLEPLAY.kick(id); pesan = "Terkirim" else pesan = "Pemain sudah keluar" end
    end),
    { "Banned", {                                           -- relay.py yang menyimpan ke banned.json lalu mengeluarkannya
        aksi("1 jam",    function() keTarget(id, "ban 60") end),
        aksi("1 hari",   function() keTarget(id, "ban 1440") end),
        aksi("7 hari",   function() keTarget(id, "ban 10080") end),
        aksi("Permanen", function() keTarget(id, "ban 0") end),
      } },
  }
end

-- isi Player List dari daftar terbaru di server; dibangun ulang tiap daftar berubah
local function menuDaftar()
  local m = {}
  for _, p in ipairs(ROLEPLAY.daftar()) do
    m[#m + 1] = { p.nama .. "  #" .. (p.no and tostring(p.no) or p.id:sub(-4)), menuPemain(p.id) }
  end
  if #m == 0 then m[1] = aksi("(belum ada pemain lain)", function() pesan = "Server hanya berisi kamu" end) end
  return m
end

local UTAMA = {
  { "Player List", nil, daftar = true },
  { "Utility Menu", UTILITY },
  { "World Menu", DUNIA },
}

---------------------------------------------------------------- tampilan dan tombol
local function teks(s, x, y, skala, warna)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(warna, warna, warna, 255)
  N.SET_TEXT_CENTRE(true)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(s)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

local function tekan(c) return N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c) end
local function tahan(c) return N.IS_DISABLED_CONTROL_PRESSED(0, c) end

JISUNG_ADMIN = JISUNG_ADMIN or {}
function JISUNG_ADMIN.terbuka() return #tumpukan > 0 or spec ~= nil end   -- dipakai inventory.lua
local terakhirMinta = 0

local function gambar()
  local atas = tumpukan[#tumpukan]
  local m, sel = atas.menu, atas.sel
  local awal = math.max(1, math.min(sel - 6, #m - 11))
  local jumlah = math.min(#m, 12)
  N.DRAW_RECT(0.83, 0.15 + jumlah * 0.022 + 0.04, 0.27, jumlah * 0.044 + 0.14, 0, 0, 0, 190)
  teks(atas.judul or "JISUNG ADMIN", 0.83, 0.09, 0.7, 255)
  for i = awal, awal + jumlah - 1 do
    local item, y = m[i], 0.15 + (i - awal) * 0.044
    local pilih = i == sel
    if pilih then N.DRAW_RECT(0.83, y + 0.017, 0.26, 0.04, 240, 240, 240, 255) end
    local label = item[1]
    if item.key then label = label .. (on[item.key] and "  [ON]" or "  [OFF]")
    elseif type(item[2]) == "table" or item.daftar or item.buat then label = label .. "  >" end
    teks(label, 0.83, y, 0.36, pilih and 10 or 230)
  end
  teks(pesan, 0.83, 0.16 + jumlah * 0.044, 0.33, 255)
end

local function jalankanMenu()
  if #tumpukan == 0 then
    if tahan(205) and tekan(201) and not (OBROLAN and OBROLAN.sibuk and OBROLAN.sibuk()) then tumpukan = { { menu = UTAMA, sel = 1 } }; pesan = "" end   -- L1 + X
    return
  end
  N.DISABLE_ALL_CONTROL_ACTIONS(0)
  -- selama Player List atau menu pemain terbuka, minta daftar terbaru ke server tiap 1 detik
  local perluDaftar
  for _, t in ipairs(tumpukan) do if t.minta then perluDaftar = true end end
  if perluDaftar and GetGameTimer() - terakhirMinta >= 1000 then
    terakhirMinta = GetGameTimer(); ROLEPLAY.mintaDaftar()
  end
  local atas = tumpukan[#tumpukan]
  if atas.daftar and atas.versi ~= ROLEPLAY.versiDaftar() then   -- daftar berubah: bangun ulang, pilihan tetap
    atas.versi, atas.menu = ROLEPLAY.versiDaftar(), menuDaftar()
    atas.sel = math.min(atas.sel, #atas.menu)
  end
  if tekan(172) then atas.sel = (atas.sel - 2) % #atas.menu + 1 end
  if tekan(173) then atas.sel = atas.sel % #atas.menu + 1 end
  gambar()
  if tekan(202) then tumpukan[#tumpukan] = nil                 -- O: kembali / tutup
  elseif tekan(201) then                                       -- X: pilih
    local item = atas.menu[atas.sel]
    pesan = ""
    if item.daftar then
      terakhirMinta = 0                                          -- minta daftar langsung saat dibuka
      tumpukan[#tumpukan+1] = { menu = menuDaftar(), sel = 1, daftar = true, minta = true, judul = "PLAYER LIST", versi = ROLEPLAY.versiDaftar() }
    elseif item.buat then                                      -- submenu dibangun saat dibuka (daftar item / kendaraan panjang)
      tumpukan[#tumpukan+1] = { menu = item.buat(), sel = 1, judul = item[1], minta = atas.minta }
    elseif type(item[2]) == "table" then
      local masuk = { menu = item[2], sel = 1 }
      if atas.daftar then masuk.minta = true; masuk.judul = item[1] end   -- menu pemain: daftar tetap diperbarui (posisi untuk goto)
      tumpukan[#tumpukan+1] = masuk
    else item[2]() end
  end
end

local function terbang()
  local e = yangDigerakkan()
  local x, y, z = N.GET_ENTITY_COORDS(e, true)
  local _, _, yaw = N.GET_GAMEPLAY_CAM_ROT(2)
  local a, v = math.rad(yaw), tahan(21) and 3.0 or 1.0          -- tahan X: lebih cepat
  local maju = (tahan(32) and 1 or 0) - (tahan(33) and 1 or 0)   -- stik kiri
  local naik = (tahan(229) and 1 or 0) - (tahan(228) and 1 or 0) -- R2 naik, L2 turun
  if #tumpukan > 0 then maju, naik = 0, 0 end
  N.SET_ENTITY_HEADING(e, yaw)
  N.SET_ENTITY_COORDS_NO_OFFSET(e, x - math.sin(a) * maju * v, y + math.cos(a) * maju * v, z + naik * v, false, false, false)
end

local function matikanSemua()
  berhentiSpectate()
  local function off(key, fn) if on[key] then fn() end end
  off("noclip", function() local e = yangDigerakkan(); N.FREEZE_ENTITY_POSITION(e, false); N.SET_ENTITY_COLLISION(e, true, true) end)
  off("god", function() N.SET_PLAYER_INVINCIBLE(N.PLAYER_ID(), false); N.SET_ENTITY_INVINCIBLE(me(), false) end)
  off("gaib", function() N.SET_ENTITY_VISIBLE(me(), true, false) end)
  off("peluru", function() N.SET_PED_INFINITE_AMMO_CLIP(me(), false) end)
  off("stamina", function() JISUNG_INF_STAMINA = false end)
  on.noclip, on.god, on.gaib, on.peluru, on.stamina, on.koordinat = nil, nil, nil, nil, nil, nil
  tumpukan = {}
end

CreateThread(function()
  local dulu = false
  while true do
    if RESOURCE and RESOURCE.versi ~= versiMenuServer then isiMenuServer() end
    local boleh = ROLEPLAY.aktif() and ROLEPLAY.admin
    if boleh and spec then
      local ok, err = pcall(langkahSpectate)
      if not ok then log("roleplay spectate: " .. tostring(err)); berhentiSpectate()
      elseif spec then teks("SPECTATE: " .. spec.nama .. "   |   stik kanan: putar   L2/R2: zoom   O: berhenti", 0.5, 0.92, 0.4, 255) end
    elseif boleh then
      local ok, err = pcall(jalankanMenu)
      if not ok then tumpukan = {}; log("roleplay: error menu admin: " .. tostring(err)) end
      if on.noclip then terbang() end
      if on.koordinat then
        local x, y, z = N.GET_ENTITY_COORDS(me(), true)
        teks(string.format("X %.2f  Y %.2f  Z %.2f  H %.1f", x, y, z, N.GET_ENTITY_HEADING(me())), 0.5, 0.02, 0.4, 255)
      end
    elseif dulu then matikanSemua()
    end
    if not boleh and on.noclip then terbang() end     -- no clip yang dinyalakan dari admin_gui untuk pemain biasa
    dulu = boleh
    -- beri tahu pemain lain (diulang tiap detik: paket UDP bisa hilang, dan pemain yang baru datang ikut tahu)
    local gaib = (boleh and (on.gaib or ROLEPLAY.spectate)) and true or false
    if ROLEPLAY.aktif() and ROLEPLAY.id() and (gaib ~= (on.gaibKirim or false)
        or (gaib and GetGameTimer() - (on.gaibAt or 0) >= 1000)) then
      on.gaibKirim, on.gaibAt = gaib, GetGameTimer()
      ROLEPLAY.kirim("gaib " .. ROLEPLAY.id() .. (gaib and " 1" or " 0"))
    end
    Wait(0)
  end
end)
