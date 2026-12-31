-- obrolan.lua: port iklanDanBisik (FiveM /bisik dan /iklan) untuk PS4. PS4 tidak punya chat, jadi pesan diketik lewat
-- keyboard layar dan tampil sebagai kotak pesan di kiri layar.
--
--   Tombol input hanya SATU: L1 + R1 -> muncul menu radial. Pilih jenis pesan, lalu ketik lewat keyboard layar.
--     Atas  : Pesan             -> dikirim ke pemain dalam 20 meter   ("Membisikan | nama : pesan", oranye)
--     Iklan tidak ada di radial: pasang lewat ponsel > Yellow Pages, tampil di kiri atas semua pemain (kuning).
--     Kiri  : Berita Langit Job -> dikirim ke semua pemain atas nama job-mu ("Berita Langit Polisi | nama : pesan");
--                                  tiap job punya warna sendiri. Hanya bisa dipakai kalau kamu punya job.
--     Bawah : Pesan ke Admin    -> dikirim ke admin (yang online langsung menerima, yang lain tersimpan di server)
--             Balas Pemain      -> (khusus admin, menggantikan Pesan ke Admin) daftar pesan pemain lalu balas
--     Paling bawah : Pengumuman -> (khusus admin, hanya muncul untuk admin) tampil di layar semua pemain
--   Di radial: stik kiri / D-pad pilih, X ok, O batal.
--   (tidak bentrok: L1+X admin, L1+D-pad scoreboard/inventory/angkat tangan/menunjuk, L1+Segitiga job, L1+Kotak gendong)
--
-- Relay membatasi 1 pesan per 2 detik per pemain dan panjang pesan maks 90 karakter.
--
-- Skrip lain: OBROLAN.tambah(jenis, nama, pesan)   jenis: "b" bisik, "i" iklan (hanya menampilkan di layar sendiri)

local N = Native
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function tahan(c) return ya(N.IS_DISABLED_CONTROL_PRESSED(0, c)) end

---------------------------------------------------------------- pengaturan
local TOMBOL_MOD   = 205     -- L1 (ditahan)
local TOMBOL_RADIAL = 206    -- R1 (L1 + R1 membuka radial)
local BERITA_WAJIB_DUTY = true   -- true: Berita Langit Job hanya saat duty
local TAG_BERITA   = "BLJ"   -- awalan tersembunyi di paket iklan (relay lama tetap meneruskannya sebagai iklan)
local MAKS_PESAN   = 90      -- karakter (sama dengan batas relay)
local JEDA_MS      = 2000    -- jeda antar pesan (relay juga membatasi)
local MAKS_TAMPIL  = 6       -- pesan yang tampil sekaligus
local MAKS_IKLAN   = 3       -- iklan Yellow Pages yang tampil sekaligus
local Y_IKLAN      = 0.03    -- kiri atas
local LAMA_MS      = 12000   -- lama tampil, 2 detik terakhir memudar
local PUDAR_MS     = 2000
local X, Y, LEBAR  = 0.012, 0.30, 0.30    -- kotak pesan: kiri layar, di atas minimap
local SKALA        = 0.30
local KARAKTER_BARIS = 50    -- batas karakter per baris sebelum dibungkus
local TINGGI_BARIS = 0.0215
local PAD          = 0.006

-- warna latar sama dengan aslinya: bisik rgba(255,83,19,0.4), iklan rgba(255,202,19,0.4)
local WARNA = { b = { 255, 83, 19, 102 }, i = { 255, 202, 19, 102 }, a = { 200, 35, 60, 130 }, r = { 25, 150, 90, 130 } }
local JUDUL = { b = "Membisikan", i = "Iklan", a = "Pesan ke Admin", r = "Balasan Admin" }
local MAKS_BALASAN = 200     -- balasan dari admin_gui boleh lebih panjang dari pesan biasa
-- warna Berita Langit per job (id job -> rgba), latar sama transparan 0.4
local WARNA_JOB = {
  [1] = { 40, 90, 220, 102 },    -- Polisi
  [2] = { 120, 120, 120, 102 },  -- Mechanic
  [3] = { 220, 40, 50, 102 },    -- Medis
  [4] = { 30, 170, 170, 102 },   -- Taxi
  [5] = { 150, 90, 200, 102 },   -- Pedagang
}

---------------------------------------------------------------- pesan di layar
OBROLAN = {}
local daftar = {}                       -- { baris = {...}, jenis =, at = }
local terakhirKirim = -100000

-- hapus karakter yang bukan teks biasa: yang tersisa hanya ASCII 0x20-0x7D, tanpa "~" (kode warna GTA)
local function bersihkan(s, maks)
  s = tostring(s or ""):gsub("~[%w_]-~", ""):gsub("[^\32-\125]", ""):gsub("%s+", " ")
  s = s:gsub("^ ", ""):gsub(" $", "")
  return s:sub(1, maks or MAKS_PESAN)
end

local function bungkus(str, lebar)
  lebar = lebar or KARAKTER_BARIS
  local baris, cur = {}, ""
  for kata0 in str:gmatch("%S+") do
    local kata = kata0
    while #kata > lebar do                          -- kata terlalu panjang: potong
      if cur ~= "" then baris[#baris + 1] = cur; cur = "" end
      baris[#baris + 1] = kata:sub(1, lebar)
      kata = kata:sub(lebar + 1)
    end
    if cur == "" then cur = kata
    elseif #cur + 1 + #kata <= lebar then cur = cur .. " " .. kata
    else baris[#baris + 1] = cur; cur = kata end
  end
  if cur ~= "" then baris[#baris + 1] = cur end
  return baris
end

function OBROLAN.tambah(jenis, nama, pesan, jobId)
  local warna, judul = WARNA[jenis], JUDUL[jenis]
  if jenis == "n" then                              -- berita langit job
    warna = WARNA_JOB[jobId] or WARNA.i
    judul = "Berita Langit " .. ((JOB and JOB.namaJob and JOB.namaJob(jobId)) or "Job")
  end
  if not warna then return end
  pesan = bersihkan(pesan, (jenis == "r" or jenis == "a") and MAKS_BALASAN or nil)
  if pesan == "" then return end
  nama = bersihkan(nama):gsub("|", "")
  if nama == "" then nama = "Warga" end
  daftar[#daftar + 1] = { baris = bungkus(judul .. " | " .. nama .. " : " .. pesan), warna = warna, at = GetGameTimer() }
  while #daftar > MAKS_TAMPIL do table.remove(daftar, 1) end
end

-- Berita Langit otomatis dari skrip (tanpa nama pengirim), mis. perampokan. Tidak dipotong batas panjang pesan ketikan.
function OBROLAN.berita(jobId, pesan)
  local judul = "Berita Langit " .. ((JOB and JOB.namaJob and JOB.namaJob(jobId)) or "Job")
  daftar[#daftar + 1] = { baris = bungkus(judul .. " | " .. bersihkan(pesan, 200)), warna = WARNA_JOB[jobId] or WARNA.i, at = GetGameTimer() }
  while #daftar > MAKS_TAMPIL do table.remove(daftar, 1) end
end

-- Tweet dari ponsel (phone.lua): kotak biru di kiri layar, sama seperti Berita Langit
function OBROLAN.twit(nama, pesan)
  nama = bersihkan(nama):gsub("|", "")
  if nama == "" then nama = "Warga" end
  pesan = bersihkan(pesan, 200)
  if pesan == "" then return end
  daftar[#daftar + 1] = { baris = bungkus("Twitter | @" .. nama .. " : " .. pesan), warna = { 29, 155, 240, 130 }, at = GetGameTimer() }
  while #daftar > MAKS_TAMPIL do table.remove(daftar, 1) end
end

-- Iklan Yellow Pages (phone.lua): kotak kuning di kiri ATAS, terpisah dari pesan lain
local iklan = {}
function OBROLAN.iklan(nama, nomor, pesan)
  nama = bersihkan(nama):gsub("|", "")
  if nama == "" then nama = "Warga" end
  pesan = bersihkan(pesan, 200)
  if pesan == "" then return end
  iklan[#iklan + 1] = { baris = bungkus("Yellow Pages | " .. nama .. " (" .. bersihkan(nomor, 12) .. ") : " .. pesan), warna = WARNA.i, at = GetGameTimer() }
  while #iklan > MAKS_IKLAN do table.remove(iklan, 1) end
end

---------------------------------------------------------------- tulisan bisikan di badan pemain
local BADAN_MS     = 7000    -- lama tulisan menempel di badan
local BADAN_Z      = 0.35    -- tinggi dari titik tengah badan (dada); 1.0 = di atas kepala
local BADAN_JARAK  = 5.0     -- meter; tulisan di badan hanya terlihat dari dekat
local BADAN_LEBAR  = 28      -- karakter per baris
local badan = {}             -- id pengirim ("aku" = diri sendiri) -> { baris = {...}, at = }

local function tempelBadan(id, pesan)
  pesan = bersihkan(pesan)
  if not id or pesan == "" then return end
  badan[id] = { baris = bungkus(pesan, BADAN_LEBAR), at = GetGameTimer() }    -- bisikan baru mengganti yang lama
end

-- paket dari relay: "<b|i>|<nama>|<pesan>", bisik ditambah "\127<id pengirim>"
function OBROLAN.terima(raw)
  raw = tostring(raw or "")
  local isiRaw, dari = raw:match("^(.*)\127(%x+)$")
  local jenis, nama, pesan = (isiRaw or raw):match("^([bi])|([^|]*)|(.*)$")
  if not jenis then return end
  if jenis == "b" then tempelBadan(dari, pesan) end
  local id, isi = tostring(pesan):match("^" .. TAG_BERITA .. "(%d) (.*)$")
  if jenis == "i" and id and WARNA_JOB[tonumber(id)] then OBROLAN.tambah("n", nama, isi, tonumber(id))
  else OBROLAN.tambah(jenis, nama, pesan) end
end

local function teks(str, x, y)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(SKALA, SKALA)
  N.SET_TEXT_COLOUR(255, 255, 255, 255)
  N.SET_TEXT_CENTRE(false)
  N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

local function gambarTumpukan(daftar, y)
  local now = GetGameTimer()
  local i = 1
  while i <= #daftar do                            -- buang yang sudah habis waktunya
    if now - daftar[i].at > LAMA_MS then table.remove(daftar, i) else i = i + 1 end
  end
  for _, m in ipairs(daftar) do
    local sisa = LAMA_MS - (now - m.at)
    local f = sisa < PUDAR_MS and math.max(0.0, sisa / PUDAR_MS) or 1.0
    local w = m.warna
    local h = #m.baris * TINGGI_BARIS + PAD * 2
    N.DRAW_RECT(X + LEBAR / 2, y + h / 2, LEBAR, h, w[1], w[2], w[3], math.floor(w[4] * f))
    for k, b in ipairs(m.baris) do
      N.SET_TEXT_COLOUR(255, 255, 255, math.floor(255 * f))
      teks(b, X + PAD, y + PAD + (k - 1) * TINGGI_BARIS)
    end
    y = y + h + 0.004
  end
end

local function gambar()
  gambarTumpukan(iklan, Y_IKLAN)
  gambarTumpukan(daftar, Y)
end

---------------------------------------------------------------- ketik dan kirim
local mengetik = false

function OBROLAN.sibuk() return mengetik end   -- dipakai AKSI.tekan() (job.lua)

local function bisaKetik()
  if mengetik or sekarat() then return false end
  if ya(N.IS_PAUSE_MENU_ACTIVE()) then return false end
  if JOB and JOB.menuTerbuka and JOB.menuTerbuka() then return false end
  if CARRY and CARRY.menuTerbuka and CARRY.menuTerbuka() then return false end
  if JISUNG_ADMIN and JISUNG_ADMIN.terbuka and JISUNG_ADMIN.terbuka() then return false end
  if BANK and BANK.terbuka and BANK.terbuka() then return false end
  if INVENTORY and INVENTORY.terbuka and INVENTORY.terbuka() then return false end
  if VEHICLESHOP and VEHICLESHOP.terbuka and VEHICLESHOP.terbuka() then return false end
  if GARASI and GARASI.terbuka and GARASI.terbuka() then return false end
  if MODIF and MODIF.terbuka() then return false end
  return true
end

local function ketik(jenis)
  mengetik = true
  local jobId = (jenis == "n") and JOB and JOB.job and JOB.job() or 0
  local maks = (jenis == "n") and (MAKS_PESAN - #TAG_BERITA - 2) or MAKS_PESAN
  N.DISPLAY_ONSCREEN_KEYBOARD(0, "FMMC_KEY_TIP8", "", "", "", "", "", maks)
  local status = 0
  while status == 0 do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    Wait(0)
    status = N.UPDATE_ONSCREEN_KEYBOARD()
  end
  if status == 1 then
    local pesan = bersihkan(N.GET_ONSCREEN_KEYBOARD_RESULT()):sub(1, maks)
    if pesan ~= "" and ROLEPLAY and ROLEPLAY.kirimChat then
      terakhirKirim = GetGameTimer()
      local nama = (ROLEPLAY.nama and ROLEPLAY.nama()) or "Warga"
      if jenis == "n" then
        ROLEPLAY.kirimChat("i", TAG_BERITA .. jobId .. " " .. pesan)      -- lewat jalur iklan, ditandai job
        OBROLAN.tambah("n", nama, pesan, jobId)
      else
        ROLEPLAY.kirimChat(jenis, pesan)
        OBROLAN.tambah(jenis, nama, pesan)                                -- pengirim juga melihat pesannya
        if jenis == "b" then tempelBadan("aku", pesan) end
      end
    end
  end
  mengetik = false
end

---------------------------------------------------------------- pesan admin + pengumuman
local kotakMasuk                      -- balasan relay untuk "daftar pesan": { {id=, online=, baru=, nama=, teks=}, ... }

local function isAdmin() return ROLEPLAY ~= nil and ROLEPLAY.admin == true end

-- paket dari relay (MABAR1a): "m|id|nama|teks" pesan baru (admin), "l|baris..." daftar (admin),
-- "r|nama admin|teks" balasan (pemain), "k|teks" keterangan
function OBROLAN.terimaAdmin(raw)
  local jenis, isi = tostring(raw or ""):match("^(%a)|(.*)$")
  if jenis == "m" then
    local _, nama, pesan = isi:match("^(%x+)|([^|]*)|(.*)$")
    if not pesan then return end
    OBROLAN.tambah("a", nama, pesan)
    native.notify("pesan baru dari " .. bersihkan(nama) .. "\nL1 + R1 > Balas Pemain")
  elseif jenis == "l" then
    local t = {}
    for baris in isi:gmatch("[^\n]+") do
      local id, on, baru, nama, pesan = baris:match("^(%x+)|([01])|([01])|([^|]*)|(.*)$")
      if id then t[#t + 1] = { id = id, online = on == "1", baru = baru == "1", nama = bersihkan(nama), teks = bersihkan(pesan) } end
    end
    kotakMasuk = t
  elseif jenis == "r" then
    local nama, pesan = isi:match("^([^|]*)|(.*)$")
    if not pesan then return end
    OBROLAN.tambah("r", nama, pesan)
    if NOTIF and NOTIF.layar then NOTIF.layar(bersihkan(pesan, MAKS_BALASAN), 8000, "BALASAN ADMIN") end
  elseif jenis == "k" then
    native.notify(bersihkan(isi, MAKS_BALASAN))
  end
end

local function ketikTeks(maks)
  N.DISPLAY_ONSCREEN_KEYBOARD(0, "FMMC_KEY_TIP8", "", "", "", "", "", maks)
  local status = 0
  while status == 0 do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    Wait(0)
    status = N.UPDATE_ONSCREEN_KEYBOARD()
  end
  if status ~= 1 then return nil end
  local pesan = bersihkan(N.GET_ONSCREEN_KEYBOARD_RESULT(), maks)
  if pesan == "" then return nil end
  return pesan
end

local function tulis(str, x, y, skala, tengah)
  N.SET_TEXT_FONT(4); N.SET_TEXT_SCALE(skala, skala); N.SET_TEXT_COLOUR(255, 255, 255, 255)
  N.SET_TEXT_CENTRE(tengah == true); N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

local function gambarBadan()
  if not next(badan) then return end
  local now = GetGameTimer()
  local aku = N.PLAYER_PED_ID()
  local mx, my, mz = N.GET_ENTITY_COORDS(aku, true)
  local semua = ROLEPLAY.semua and ROLEPLAY.semua() or {}
  for id, m in pairs(badan) do
    local sisa = BADAN_MS - (now - m.at)
    if sisa <= 0 then
      badan[id] = nil
    else
      local ped = aku
      if id ~= "aku" then ped = semua[id] and semua[id].ped end
      if ped and ya(N.DOES_ENTITY_EXIST(ped)) then
        local x, y, z = N.GET_ENTITY_COORDS(ped, true)
        if (x - mx) ^ 2 + (y - my) ^ 2 + (z - mz) ^ 2 <= BADAN_JARAK ^ 2 then
          local f = math.min(1.0, sisa / 1000)              -- 1 detik terakhir memudar
          local n = #m.baris
          local tinggi = n * TINGGI_BARIS + PAD
          N.SET_DRAW_ORIGIN(x, y, z + BADAN_Z, 0)
          for k, b in ipairs(m.baris) do
            N.SET_TEXT_FONT(4); N.SET_TEXT_SCALE(SKALA, SKALA); N.SET_TEXT_COLOUR(255, 255, 255, math.floor(255 * f))
            N.SET_TEXT_CENTRE(true); N.SET_TEXT_OUTLINE()
            N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
            N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(b)
            N.END_TEXT_COMMAND_DISPLAY_TEXT(0.0, -tinggi / 2 + (k - 1) * TINGGI_BARIS)
          end
          N.CLEAR_DRAW_ORIGIN()
        end
      end
    end
  end
end

-- daftar pesan pemain; mengembalikan entri yang dipilih atau nil
local function pilihPesan()
  kotakMasuk = nil
  ROLEPLAY.kirimAdmin("d")
  local mulai, sel = GetGameTimer(), 1
  while true do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    Wait(0)
    local daf = kotakMasuk
    if not daf and GetGameTimer() - mulai > 4000 then native.notify("pesan admin: server tidak merespons"); return nil end
    if daf and #daf == 0 then native.notify("belum ada pesan dari pemain"); return nil end
    N.DRAW_RECT(0.5, 0.5, 0.62, 0.56, 0, 0, 0, 200)
    tulis("PESAN PEMAIN", 0.5, 0.235, 0.45, true)
    if not daf then
      tulis("memuat...", 0.5, 0.48, 0.34, true)
    else
      if tekan(172) then sel = sel > 1 and sel - 1 or #daf end
      if tekan(173) then sel = sel < #daf and sel + 1 or 1 end
      for i, m in ipairs(daf) do
        local y = 0.29 + (i - 1) * 0.046
        if i == sel then N.DRAW_RECT(0.5, y + 0.016, 0.60, 0.042, 200, 35, 60, 180) end
        local ringkas = m.teks:len() > 55 and (m.teks:sub(1, 55) .. "...") or m.teks
        tulis((m.baru and "[BARU] " or "") .. m.nama .. (m.online and "" or " (offline)") .. " : " .. ringkas, 0.20, y, 0.30)
      end
      tulis(daf[sel].teks, 0.5, 0.68, 0.27, true)
    end
    tulis("Atas/bawah: pilih   X: Balas   O: Batal", 0.5, 0.735, 0.30, true)
    if GetGameTimer() - mulai > 200 then
      if tekan(202) then return nil end
      if daf and tekan(201) then
        if daf[sel].online then return daf[sel] end
        native.notify("pemain itu sedang offline")
      end
    end
  end
end

local function aksiAdmin(jenis)
  if not (ROLEPLAY and ROLEPLAY.kirimAdmin) then return end
  mengetik = true
  if jenis == "lapor" then
    local pesan = ketikTeks(MAKS_PESAN)
    if pesan then
      terakhirKirim = GetGameTimer()
      ROLEPLAY.kirimAdmin("l " .. pesan)
      OBROLAN.tambah("a", (ROLEPLAY.nama and ROLEPLAY.nama()) or "Warga", pesan)
    end
  elseif jenis == "umum" and isAdmin() then
    local pesan = ketikTeks(MAKS_PESAN)
    if pesan then
      terakhirKirim = GetGameTimer()
      ROLEPLAY.kirimAdmin("u " .. pesan)          -- relay menyiarkan ke semua pemain, termasuk pengirim
    end
  elseif jenis == "balas" and isAdmin() then
    local m = pilihPesan()
    local pesan = m and ketikTeks(MAKS_PESAN)
    if pesan then
      terakhirKirim = GetGameTimer()
      ROLEPLAY.kirimAdmin("b " .. m.id .. " " .. pesan)
    end
  end
  mengetik = false
end

---------------------------------------------------------------- radial
local function punyaJob()
  local j = JOB and JOB.job and JOB.job() or 0
  if not (j and j > 0 and WARNA_JOB[j]) then return false end
  if BERITA_WAJIB_DUTY and not (JOB.duty and JOB.duty()) then return false end
  return true
end

local function kotak(cx, cy, w, h, r, g, b, a, label, aktifSlot)
  N.DRAW_RECT(cx, cy, w + (aktifSlot and 0.006 or 0), h + (aktifSlot and 0.010 or 0), aktifSlot and 255 or 0, aktifSlot and 255 or 0, aktifSlot and 255 or 0, aktifSlot and 230 or 140)
  N.DRAW_RECT(cx, cy, w, h, r, g, b, a)
  N.SET_TEXT_FONT(4); N.SET_TEXT_SCALE(0.34, 0.34); N.SET_TEXT_COLOUR(255, 255, 255, 255)
  N.SET_TEXT_CENTRE(true); N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(label)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(cx, cy - 0.014)
end

-- mengembalikan "b", "n", "lapor", "balas", "umum" atau nil (batal)
local function radial()
  local slot = { atas = "b", kiri = "n", bawah = "lapor", umum = "umum" }
  local sel = "atas"
  local buka = GetGameTimer()
  while true do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    Wait(0)
    local sx, sy = N.GET_DISABLED_CONTROL_NORMAL(0, 30) or 0.0, N.GET_DISABLED_CONTROL_NORMAL(0, 31) or 0.0
    if math.abs(sx) > 0.5 or math.abs(sy) > 0.5 then
      if math.abs(sx) > math.abs(sy) then if sx < 0 then sel = "kiri" end
      elseif sy < 0 then sel = "atas"
      elseif sel ~= "umum" then sel = "bawah" end
    end
    local admin = isAdmin()
    slot.bawah = admin and "balas" or "lapor"
    if sel == "umum" and not admin then sel = "bawah" end
    if tekan(173) then sel = (admin and (sel == "bawah" or sel == "umum")) and "umum" or "bawah" end
    if tekan(172) then sel = sel == "umum" and "bawah" or "atas" elseif tekan(174) then sel = "kiri" end
    local berita = punyaJob()
    local wj = WARNA_JOB[JOB and JOB.job and JOB.job() or 0] or { 120, 120, 120, 102 }
    N.DRAW_RECT(0.5, 0.5, 1.0, 1.0, 0, 0, 0, 90)
    kotak(0.5, 0.40, 0.15, 0.06, WARNA.b[1], WARNA.b[2], WARNA.b[3], 200, "Pesan", sel == "atas")
    kotak(0.5 - 0.12, 0.5, 0.15, 0.06, wj[1], wj[2], wj[3], berita and 220 or 60, "Berita Langit Job", sel == "kiri")
    kotak(0.5, 0.60, 0.15, 0.06, WARNA.a[1], WARNA.a[2], WARNA.a[3], 200, admin and "Balas Pemain" or "Pesan ke Admin", sel == "bawah")
    if admin then kotak(0.5, 0.675, 0.15, 0.06, 40, 90, 200, 220, "Pengumuman", sel == "umum") end
    local ket = ({ bawah = admin and "Lihat dan balas pesan pemain" or "Kirim pesan ke admin server",
                   umum = "Pengumuman di layar semua pemain", atas = "Bisik ke pemain dalam 20 meter",
                   kiri = berita and "Berita Langit untuk semua pemain, atas nama jobmu" or "Butuh job dulu" })[sel]
    N.SET_TEXT_FONT(4); N.SET_TEXT_SCALE(0.30, 0.30); N.SET_TEXT_COLOUR(255, 255, 255, 255)
    N.SET_TEXT_CENTRE(true); N.SET_TEXT_OUTLINE()
    N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
    N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(ket .. "   |   X: Pilih   O: Batal")
    N.END_TEXT_COMMAND_DISPLAY_TEXT(0.5, 0.73)
    if GetGameTimer() - buka > 200 then
      if tekan(202) then return nil end
      if tekan(201) then
        local j = slot[sel]
        if j == "n" and not berita then native.notify("obrolan: kamu belum punya job")
        else return j end
      end
    end
  end
end

CreateThread(function()
  while true do
    if aktif() then
      if bisaKetik() and tahan(TOMBOL_MOD) and tekan(TOMBOL_RADIAL) then
        if GetGameTimer() - terakhirKirim < JEDA_MS then
          native.notify("obrolan: tunggu sebentar")
        else
          mengetik = true                       -- tahan skrip lain selama radial terbuka
          local jenis = radial()
          mengetik = false
          if jenis == "lapor" or jenis == "balas" or jenis == "umum" then aksiAdmin(jenis)
          elseif jenis then ketik(jenis) end
        end
      end
      if not ya(N.IS_PAUSE_MENU_ACTIVE()) then gambar(); gambarBadan() end
    elseif #daftar > 0 or #iklan > 0 or next(badan) then
      daftar, iklan, badan = {}, {}, {}
    end
    Wait(0)
  end
end)
