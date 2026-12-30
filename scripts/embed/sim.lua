-- sim.lua: port esx_dmvschool (ESX) untuk PS4 + SIM WAJIB sebelum membeli kendaraan di dealer, aktif selama mode Roleplay.
--
-- Aturan:
--   * Pemain baru TIDAK punya SIM. Tanpa SIM, dealer (vehicleshop.lua) menolak membuka showroom / menjual kendaraan.
--   * SIM dibuat di Sekolah Mengemudi (blip mobil di peta, koordinat Config.Zones.DMVSchool esx_dmvschool). D-pad KANAN di lingkaran kuning:
--       Tes mengemudi langsung (tanpa tes teori): mobil (SIM mobil) atau motor (SIM motor). Ikuti checkpoint, patuhi batas kecepatan
--          (kota 50 / 80 / jalan tol 120 km/j) dan jangan merusak kendaraan. Lebih dari MAKS_SALAH pelanggaran = gagal.
--   * SIM mobil dibutuhkan untuk semua kendaraan dealer kecuali kategori motor, yang butuh SIM motor.
--   * SIM tersimpan di database PC bersama data karakter (ROLEPLAY.simpanSIM, satu baris "sim=<bitmask>" di players.json), jadi tidak hilang
--     saat keluar / masuk lagi dan relay.py tidak perlu diubah. Bitmask: 1 = mobil, 2 = motor, 8 = lulus teori (esx_license 'dmv').
--
-- Perbedaan dari esx_dmvschool asli: NUI HTML (soal) -> panel soal bergambar native; esx_license -> bitmask di atas; uang = uang tunai
-- job.lua (JOB.uang). HARGA diturunkan dari aslinya (teori $100, mobil $15.000, motor $10.000) karena pemain baru hanya punya $500
-- (START_UANG di job.lua); naikkan lagi di bawah kalau server mulai punya ekonomi yang lebih besar. SIM truk tidak dibawa.
--
-- Skrip lain:  SIM.punya("mobil"|"motor")   SIM.bolehBeli(kategoriDealer) -> ok, pesan   SIM.daftar()   SIM.setSIM(bitmask)   SIM.terbuka()

local N = Native

---------------------------------------------------------------- pengaturan
local HARGA_MOBIL   = 1500         -- Config.Prices.drive      (asli 15000)
local HARGA_MOTOR   = 1000         -- Config.Prices.drive_bike (asli 10000)
local MAKS_SALAH    = 5           -- Config.MaxErrors: pelanggaran sebanyak ini atau lebih = gagal
local BATAS_MS      = 20 * 60 * 1000   -- tes praktik dibatalkan kalau lewat waktu ini
local KELUAR_MAKS_MS = 12000      -- turun dari kendaraan lebih lama dari ini = gagal
local JARAK_AKSI    = 1.6
local JARAK_GAMBAR  = 25.0
local JARAK_CP      = 3.0         -- jarak kena checkpoint (asli 3.0)
local KONVERSI      = 3.6         -- Config.SpeedMultiplier: m/s -> km/j

local B_MOBIL, B_MOTOR = 1, 2

local SEKOLAH = { x = 239.471, y = -1380.960, z = 32.741 }                          -- Config.Zones.DMVSchool
local SPAWN   = { x = 249.409, y = -1407.230, z = 30.4094, h = 317.0 }               -- Config.Zones.VehicleSpawnPoint
local MODEL   = { mobil = "issi2", motor = "sanchez" }                               -- Config.VehicleModels
local BATAS   = { residence = 50, town = 80, freeway = 120 }                         -- Config.SpeedLimits

-- Config.CheckPoints. aksi: teks = pesan layar, henti = detik berhenti (FreezeEntityPosition), zona = ganti zona kecepatan, selesai = hapus mobil.
local CP = {
  { 255.139, -1400.731, 29.537, teks = "Titik berikutnya: batas kecepatan 50 km/j" },
  { 271.874, -1370.574, 30.932, teks = "Menuju titik berikutnya" },
  { 234.907, -1345.385, 29.542, teks = "Berhenti, ada pejalan kaki menyeberang", henti = 4 },
  { 217.821, -1410.520, 28.292, teks = "Berhenti, lihat ke kiri sebelum belok kanan (batas 80 km/j setelah ini)", henti = 6, zona = "town" },
  { 178.550, -1401.755, 27.725, teks = "Perhatikan lampu lalu lintas" },
  { 113.160, -1365.276, 27.725, teks = "Menuju titik berikutnya" },
  { -73.542, -1364.335, 27.789, teks = "Berhenti, ada kendaraan menyalip", henti = 6 },
  { -355.143, -1420.282, 27.868, teks = "Menuju titik berikutnya" },
  { -439.148, -1417.100, 27.704, teks = "Menuju titik berikutnya" },
  { -453.790, -1444.726, 27.665, teks = "Masuk jalan tol: batas kecepatan 120 km/j", zona = "freeway" },
  { -463.237, -1592.178, 37.519, teks = "Menuju titik berikutnya" },
  { -900.647, -1986.28, 26.109, teks = "Menuju titik berikutnya" },
  { 1225.759, -1948.792, 38.718, teks = "Menuju titik berikutnya" },
  { 1225.759, -1948.792, 38.718, teks = "Dalam kota: batas kecepatan 80 km/j", zona = "town" },
  { 1163.603, -1841.771, 35.679, teks = "Bagus, tetap waspada" },
  { 235.283, -1398.329, 28.921, selesai = true },
}

---------------------------------------------------------------- umum
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function me() return N.PLAYER_PED_ID() end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function lapor(s) native.notify(s) end
local function ada(e) return e ~= nil and e ~= 0 and ya(N.DOES_ENTITY_EXIST(e)) end
local function jarak3(ax, ay, az, bx, by, bz) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2) end

local function rupiah(n)
  local s = tostring(math.floor(n or 0)):reverse():gsub("(%d%d%d)", "%1."):reverse()
  return "$" .. (s:gsub("^%.", ""))
end

local function uangSaya() return (JOB and JOB.uang and JOB.uang()) or 0 end

local function teks(str, x, y, skala, r, g, b, kiri)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(r or 255, g or r or 255, b or r or 255, 255)
  N.SET_TEXT_CENTRE(not kiri)
  N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

-- pecah kalimat menjadi baris sepanjang maks karakter (soal panjang tidak muat satu baris)
local function bungkus(str, maks)
  local baris, cur = {}, ""
  for kata in str:gmatch("%S+") do
    if #cur > 0 and #cur + 1 + #kata > maks then baris[#baris + 1] = cur; cur = kata
    else cur = (#cur > 0) and (cur .. " " .. kata) or kata end
  end
  if #cur > 0 then baris[#baris + 1] = cur end
  return baris
end

---------------------------------------------------------------- SIM (disimpan lewat roleplay.lua)
SIM = {}
local bit = 0
local dimuat = false
local menu = nil                  -- { judul, item = { {label, fn} }, sel }
local sibuk = false               -- tes teori / praktik sedang jalan

local function punyaBit(b) return (bit & b) ~= 0 end
local function simpan() if ROLEPLAY and ROLEPLAY.simpanSIM then ROLEPLAY.simpanSIM(bit) end end

function SIM.terbuka() return menu ~= nil or sibuk end
function SIM.bitmask() return bit end
function SIM.punya(kat)
  if kat == "mobil" then return punyaBit(B_MOBIL) end
  if kat == "motor" then return punyaBit(B_MOTOR) end
  return false
end
function SIM.daftar()                                   -- dipakai lucky_menu.lua untuk kartu SIM
  local d = {}
  if punyaBit(B_MOBIL) then d[#d + 1] = "Mobil" end
  if punyaBit(B_MOTOR) then d[#d + 1] = "Motor" end
  return d
end
function SIM.setSIM(v)                                  -- dipakai skrip lain (mis. admin)
  bit = math.max(0, math.floor(tonumber(v) or 0))
  simpan()
end

-- Syarat beli di dealer. kategori = nama kategori vehicleshop.lua ("motorcycles", "sedans", ...).
function SIM.bolehBeli(kategori)
  if kategori == "motorcycles" then
    if SIM.punya("motor") then return true end
    return false, "Kamu belum punya SIM motor\nBuat dulu di Sekolah Mengemudi (lihat blip di peta)"
  end
  if SIM.punya("mobil") then return true end
  return false, "Kamu belum punya SIM mobil\nBuat dulu di Sekolah Mengemudi (lihat blip di peta)"
end

local function muat()
  if dimuat then return end
  if not (ROLEPLAY.siap and ROLEPLAY.siap()) then return end
  dimuat = true
  bit = (ROLEPLAY.simAwal and ROLEPLAY.simAwal()) or 0
  log("sim: bitmask SIM = " .. tostring(bit))
end

---------------------------------------------------------------- blip
local blip, blipCek = nil, 0
local bufBlip = native.alloc(4)

local function hapusBlip(b)
  if b and ya(N.DOES_BLIP_EXIST(b)) then
    native.poke(bufBlip, "i32", b)
    N.REMOVE_BLIP(bufBlip)
  end
  if b and BLIP_AMAN then BLIP_AMAN[b] = nil end
end

local function pasangBlip()
  hapusBlip(blip)
  blip = N.ADD_BLIP_FOR_COORD(SEKOLAH.x, SEKOLAH.y, SEKOLAH.z)
  N.SET_BLIP_SPRITE(blip, 408)
  N.SET_BLIP_DISPLAY(blip, 4)
  N.SET_BLIP_SCALE(blip, 1.0)
  N.SET_BLIP_AS_SHORT_RANGE(blip, true)
  N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME("Sekolah Mengemudi")
  N.END_TEXT_COMMAND_SET_BLIP_NAME(blip)
  if BLIP_AMAN then BLIP_AMAN[blip] = true end
end

---------------------------------------------------------------- menu (gaya sama dengan toko_senjata.lua / job.lua)
local function bukaMenu(judul, item) menu = { judul = judul, item = item, sel = 1 } end

local function gambarMenu()
  local m = menu
  local n = #m.item
  N.DRAW_RECT(0.17, 0.5, 0.34, 0.1 + n * 0.05, 15, 15, 15, 210)
  teks(m.judul, 0.17, 0.5 - (0.1 + n * 0.05) / 2 + 0.008, 0.50, 255)
  for i, it in ipairs(m.item) do
    local y = 0.5 - (n * 0.05) / 2 + (i - 1) * 0.05 + 0.02
    local pilih = i == m.sel
    if pilih then N.DRAW_RECT(0.17, y + 0.018, 0.33, 0.045, 240, 240, 240, 255) end
    teks(it[1], 0.17, y, 0.34, pilih and 10 or 230)
  end
end

local function jalankanMenu()
  N.DISABLE_ALL_CONTROL_ACTIONS(0)
  local m = menu
  if tekan(172) then m.sel = (m.sel - 2) % #m.item + 1 end
  if tekan(173) then m.sel = m.sel % #m.item + 1 end
  gambarMenu()
  if tekan(202) then menu = nil
  elseif tekan(201) then
    local it = m.item[m.sel]
    menu = nil
    CreateThread(function() it[2]() end)         -- aksi boleh menunggu (Wait) tanpa menahan gambar
  end
end

---------------------------------------------------------------- tes praktik
local bufVeh = native.alloc(4)
local function hapusMobilTes(v)
  if ada(v) then
    if DUNIA and DUNIA.lepasEntitas then DUNIA.lepasEntitas(v) end
    N.SET_ENTITY_AS_MISSION_ENTITY(v, true, true)
    native.poke(bufVeh, "i32", v)
    N.DELETE_VEHICLE(bufVeh)
  end
end

local function muatModel(nama)
  local model = native.joaat(nama)
  if ya(N.HAS_MODEL_LOADED(model)) then return model end
  N.REQUEST_MODEL(model)
  local t = GetGameTimer()
  while not ya(N.HAS_MODEL_LOADED(model)) do
    if GetGameTimer() - t > 6000 then return nil end
    teks("kendaraan tes sedang dimuat, tunggu", 0.5, 0.9, 0.42, 255)
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    Wait(0)
  end
  return model
end

local function jalankanPraktik(jenis)
  local namaModel = MODEL[jenis]
  local model = muatModel(namaModel)
  if not model then lapor("Model kendaraan tes gagal dimuat") return false end
  local ped = me()
  local v = N.CREATE_VEHICLE(model, SPAWN.x, SPAWN.y, SPAWN.z, SPAWN.h, false, false, false)
  N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
  if not ada(v) then lapor("Kendaraan tes gagal dibuat") return false end
  N.SET_ENTITY_AS_MISSION_ENTITY(v, true, true)
  N.SET_VEHICLE_ON_GROUND_PROPERLY(v, 5.0)
  if BENSIN and BENSIN.set then BENSIN.set(v, 100.0) end        -- kendaraan tes SIM: tangki selalu penuh
  N.SET_PED_INTO_VEHICLE(ped, v, -1)

  local cp, kesalahan, zona = 1, 0, "residence"
  local lewatBatas, bekuSampai = false, 0
  local hpTerakhir = N.GET_ENTITY_HEALTH(v) or 1000
  local mulai, turunSejak = GetGameTimer(), nil
  local alasan, selesai = nil, false
  local blipCp, blipUntuk = nil, 0
  lapor("Tes praktik dimulai\nikuti checkpoint, batas kecepatan 50 km/j\nmaks " .. (MAKS_SALAH - 1) .. " pelanggaran")

  while true do
    local now = GetGameTimer()
    if sekarat() or ya(N.IS_PED_INJURED(ped)) then alasan = "kamu terluka" break end
    if not ada(v) then alasan = "kendaraan hilang" break end
    if now - mulai > BATAS_MS then alasan = "waktu habis" break end
    if not ya(N.IS_PED_IN_VEHICLE(ped, v, false)) then
      turunSejak = turunSejak or now
      if now - turunSejak > KELUAR_MAKS_MS then alasan = "keluar dari kendaraan tes" break end
      teks("Kembali ke kendaraan tes!", 0.5, 0.12, 0.6, 255, 120, 120)
    else
      turunSejak = nil
    end

    local c = CP[cp]
    if not c then selesai = true break end

    if bekuSampai > 0 and now >= bekuSampai then            -- lepas berhenti paksa (FreezeEntityPosition)
      N.FREEZE_ENTITY_POSITION(v, false)
      bekuSampai = 0
      lapor("Bagus, silakan lanjut")
    end

    if blipUntuk ~= cp then                                  -- blip tujuan + rute untuk checkpoint ini
      hapusBlip(blipCp)
      blipCp = N.ADD_BLIP_FOR_COORD(c[1], c[2], c[3])
      pcall(function() N.SET_BLIP_ROUTE(blipCp, true) end)
      if BLIP_AMAN then BLIP_AMAN[blipCp] = true end
      blipUntuk = cp
    end

    local x, y, z = N.GET_ENTITY_COORDS(ped, true)
    local d = jarak3(x, y, z, c[1], c[2], c[3])
    if d <= 100.0 then
      N.DRAW_MARKER(1, c[1], c[2], c[3], 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.5, 1.5, 1.5, 102, 204, 102, 100,
        false, false, 2, false, nil, nil, false)
    end
    if d <= JARAK_CP then
      if c.selesai then selesai = true break end            -- titik terakhir (depan sekolah): tes selesai, mobil tes dihapus
      if c.zona then zona = c.zona end
      if c.teks then lapor(c.teks) end
      if c.henti then
        N.FREEZE_ENTITY_POSITION(v, true)
        bekuSampai = now + c.henti * 1000
      end
      cp = cp + 1
    end

    if ya(N.IS_PED_IN_VEHICLE(ped, v, false)) and bekuSampai == 0 then
      local kmj = (N.GET_ENTITY_SPEED(v) or 0.0) * KONVERSI
      local batas = BATAS[zona]
      if batas and kmj > batas then
        if not lewatBatas then
          lewatBatas = true
          kesalahan = kesalahan + 1
          lapor("Terlalu cepat! batas " .. batas .. " km/j\nPelanggaran " .. kesalahan .. "/" .. MAKS_SALAH)
        end
      else
        lewatBatas = false
      end
      local hp = N.GET_ENTITY_HEALTH(v) or hpTerakhir
      if hp < hpTerakhir then
        kesalahan = kesalahan + 1
        lapor("Kendaraan rusak!\nPelanggaran " .. kesalahan .. "/" .. MAKS_SALAH)
        hpTerakhir = hp                                      -- hindari pelanggaran bertumpuk
        Wait(1500)
      end
      teks(string.format("TES PRAKTIK   %d km/j (batas %d)   Pelanggaran %d/%d   Titik %d/%d",
        math.floor(kmj), batas or 0, kesalahan, MAKS_SALAH, math.min(cp, #CP), #CP), 0.5, 0.04, 0.38, 255)
    end
    if kesalahan >= MAKS_SALAH then alasan = "terlalu banyak pelanggaran" break end
    Wait(0)
  end

  hapusBlip(blipCp)
  N.FREEZE_ENTITY_POSITION(v, false)
  hapusMobilTes(v)
  N.SET_ENTITY_COORDS_NO_OFFSET(ped, SEKOLAH.x, SEKOLAH.y, SEKOLAH.z, false, false, false)   -- kembali ke depan sekolah

  if alasan then
    lapor("Tes praktik gagal\n" .. alasan)
    return false
  end
  if selesai then
    lapor("Tes mengemudi selesai\npelanggaran " .. kesalahan .. "/" .. MAKS_SALAH)
    return kesalahan < MAKS_SALAH
  end
  return false
end

local function tesPraktik(jenis)
  local harga = jenis == "motor" and HARGA_MOTOR or HARGA_MOBIL
  local b = jenis == "motor" and B_MOTOR or B_MOBIL
  if punyaBit(b) then lapor("Kamu sudah punya SIM " .. jenis) return end
  local ped = me()
  if ya(N.IS_PED_IN_ANY_VEHICLE(ped, false)) then lapor("Turun dari kendaraan dulu") return end
  if uangSaya() < harga then lapor("uang tidak cukup\nTes praktik " .. jenis .. " " .. rupiah(harga)) return end
  JOB.kurangUang(harga)
  lapor("Biaya tes praktik\n-" .. rupiah(harga))
  sibuk = true
  local ok, lulus = pcall(jalankanPraktik, jenis)
  sibuk = false
  if not ok then
    log("sim: tes praktik galat: " .. tostring(lulus))
    lapor("Tes praktik gagal dijalankan")
    return
  end
  if lulus then
    bit = bit | b
    simpan()
    lapor("LULUS! SIM " .. jenis:upper() .. " diterbitkan\n(lihat di menu ID Card)\nsekarang kamu bisa membeli kendaraan di dealer")
  else
    lapor("Belum lulus\nbiaya tidak dikembalikan, silakan ulangi")
  end
end

---------------------------------------------------------------- menu sekolah
local menuSekolah
function menuSekolah()
  local item = {}
  item[#item + 1] = { punyaBit(B_MOBIL) and "SIM mobil: sudah punya" or ("Tes mengemudi mobil  " .. rupiah(HARGA_MOBIL)),
    function() if not punyaBit(B_MOBIL) then tesPraktik("mobil") else menuSekolah() end end }
  item[#item + 1] = { punyaBit(B_MOTOR) and "SIM motor: sudah punya" or ("Tes mengemudi motor  " .. rupiah(HARGA_MOTOR)),
    function() if not punyaBit(B_MOTOR) then tesPraktik("motor") else menuSekolah() end end }
  item[#item + 1] = { "Tutup", function() end }
  bukaMenu("SEKOLAH MENGEMUDI", item)
end

---------------------------------------------------------------- loop utama
CreateThread(function()
  log("sim: script jalan")
  while true do
    local tunggu = 400
    if aktif() then
      muat()
      if not (blip and ya(N.DOES_BLIP_EXIST(blip))) and GetGameTimer() >= blipCek then
        blipCek = GetGameTimer() + 3000
        pasangBlip()
      end
      if sekarat() then
        menu = nil
      elseif menu then
        tunggu = 0
        jalankanMenu()
      elseif not sibuk then
        local x, y, z = N.GET_ENTITY_COORDS(me(), true)
        local d = jarak3(x, y, z, SEKOLAH.x, SEKOLAH.y, SEKOLAH.z)
        if d < JARAK_GAMBAR then
          tunggu = 0
          N.DRAW_MARKER(1, SEKOLAH.x, SEKOLAH.y, SEKOLAH.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.5, 1.5, 0.6, 204, 204, 0, 110,
            false, false, 2, false, nil, nil, false)
        end
        if d < JARAK_AKSI then
          teks("D-pad KANAN: Sekolah Mengemudi", 0.5, 0.90, 0.40, 255)
          if AKSI and AKSI.tekan() then menuSekolah() end
        end
      end
    else
      menu = nil
      dimuat = false                                   -- keluar roleplay: muat ulang SIM saat masuk lagi
      bit = 0
    end
    Wait(tunggu)
  end
end)
