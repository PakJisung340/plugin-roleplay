-- bank.lua: ATM dan bank untuk mode Roleplay. Port dari resource new_banking (FiveM/ESX), disesuaikan untuk PS4/Velora:
-- tanpa NPC teller. Tampilannya meniru UI-en.html milik new_banking (layar sidik jari, menu utama, setor / tarik / transfer),
-- digambar dengan DRAW_RECT + teks bawaan game karena PS4 tidak punya NUI/HTML. Lokasi ATM dan bank diambil dari resource
-- aslinya. Pengganti ATM/toko bawaan GTA (yang dimatikan di roleplay.lua).
--
-- Cara pakai: berdiri di dekat ATM (semua prop ATM di peta ikut terdeteksi) atau loket bank (ikon Bank di peta), tekan D-pad KANAN.
--   Layar sidik jari: X memindai, O keluar.
--   Menu utama: atas/bawah pilih Deposit / Withdraw / Transfer, X ok, O keluar.
--   Setor / tarik / transfer: atas/bawah pindah (Back, kolom jumlah, Confirm), kiri/kanan jumlah cepat,
--   X pada kolom jumlah = ketik angka lewat keyboard layar, X pada Confirm = jalankan, O kembali.
-- Teks UI: ganti BAHASA ("en" persis seperti HTML, "id" Indonesia) di bagian teks UI.
-- Saldo bank tersimpan di database PC bersama karakter (baris "bank=" di players.json), terpisah dari uang tunai (job.lua).
--
-- Skrip lain: BANK.saldo()  BANK.tambah(n)  BANK.kurang(n)  BANK.terbuka()

local N = Native

-- REMOVE_BLIP menerima POINTER ke handle blip (Blip*), bukan nilainya. Memberi angka handle langsung = game membaca alamat memori
-- sembarang dan crash (terjadi saat ganti job: blip job lama dihapus). Sama seperti DELETE_VEHICLE: handle di-poke ke buffer dulu.
local bufBlipHapus = native.alloc(4)
local function hapusBlipAman(b)
  native.poke(bufBlipHapus, "i32", b)
  N.REMOVE_BLIP(bufBlipHapus)
end

---------------------------------------------------------------- pengaturan
local RADIUS_ATM   = 1.6
local RADIUS_BANK  = 2.2
local TAMPIL_JARAK = 14.0     -- titik ATM / bank dianggap "dekat" kalau sedekat ini (tanpa marker)
local BATAS_UANG   = 100000000
local PILIHAN      = { 100, 500, 1000, 5000, 10000, 50000 }   -- jumlah cepat di menu setor / tarik / transfer
local TUNGGU_TF_MS = 6000     -- transfer dibatalkan dan dikembalikan kalau teman tidak membalas selama ini
local DICT_ATM, ANIM_ATM = "amb@prop_human_atm@male@idle_a", "idle_b"

-- { x, y, z } ATM (dari resource new_banking)
local ATM = {
  { -386.73, 6045.95, 31.50 }, { 23.76, 6537.09, 32.93 }, { 265.40, -985.99, 29.37 },
  { -284.04, 6224.39, 31.19 }, { -425.39, 1207.80, 325.76 }, { -694.53, 5787.05, 17.96 },
  { -694.01, 5800.79, 17.96 }, { -1390.95, -590.35, 30.32 }, { -135.16, 6365.74, 31.10 },
  { -110.75, 6467.70, 31.78 }, { -97.30, 6455.42, 31.78 }, { -95.49, 6457.15, 31.78 },
  { 155.89, 6642.87, 31.78 }, { 174.67, 6637.22, 31.78 }, { 1703.14, 6426.78, 32.73 },
  { 1735.11, 6411.03, 35.16 }, { 1702.84, 4933.59, 42.05 }, { 1967.33, 3744.29, 32.27 },
  { 1822.63, 3683.03, 34.24 }, { 1174.53, 2705.28, 38.03 }, { 540.04, 2671.01, 42.18 },
  { 2564.40, 2585.10, 38.02 }, { 2558.68, 349.60, 108.05 }, { 2558.05, 389.48, 108.66 },
  { 1768.31, 3331.26, 42.68 }, { 1770.13, 3332.07, 42.68 }, { 1077.69, -775.80, 58.22 },
  { 1139.02, -469.89, 66.79 }, { 1168.97, -457.24, 66.64 }, { 1153.88, -326.54, 69.25 },
  { 381.28, 323.25, 103.27 }, { 236.46, 217.47, 106.84 }, { 265.00, 212.17, 106.78 },
  { 285.20, 143.57, 104.97 }, { 157.77, 233.54, 106.45 }, { -164.57, 233.51, 94.92 },
  { -1827.04, 785.52, 138.02 }, { -1409.39, -99.26, 52.47 }, { -1205.35, -325.58, 37.87 },
  { -1215.64, -332.23, 37.88 }, { -2072.41, -316.96, 13.35 }, { -2975.72, 379.77, 14.99 },
  { -2962.60, 482.19, 15.76 }, { -2955.70, 488.72, 15.49 }, { -3044.22, 595.24, 7.59 },
  { -3144.13, 1127.41, 20.87 }, { -3241.10, 996.69, 12.50 }, { -3241.11, 1009.15, 12.88 },
  { -1305.40, -706.24, 25.35 }, { -538.23, -854.42, 29.23 }, { -711.16, -818.96, 23.77 },
  { -717.61, -915.88, 19.27 }, { -526.57, -1222.90, 18.43 }, { -256.83, -719.65, 33.44 },
  { -203.55, -861.59, 30.20 }, { 112.41, -776.16, 31.43 }, { 112.93, -818.71, 31.39 },
  { 119.90, -883.83, 31.19 }, { 149.46, -1038.95, 29.37 }, { -846.30, -340.40, 38.69 },
  { -1204.35, -324.39, 37.88 }, { -1216.27, -331.46, 37.77 }, { -56.19, -1752.53, 29.45 },
  { -261.69, -2012.64, 30.12 }, { -273.00, -2025.60, 30.20 }, { 314.19, -278.62, 54.17 },
  { -351.53, -49.53, 49.04 }, { 24.59, -946.06, 29.36 }, { -254.11, -692.48, 33.62 },
  { -1570.20, -546.65, 34.95 }, { -1415.91, -211.82, 46.50 }, { -1430.11, -211.01, 46.50 },
  { 33.23, -1347.85, 29.50 }, { 129.22, -1292.35, 29.27 }, { 287.64, -1282.65, 29.66 },
  { 289.01, -1256.55, 29.44 }, { 295.84, -895.64, 29.22 }, { 1686.75, 4815.81, 42.01 },
  { -302.41, -829.95, 32.42 }, { 5.13, -919.95, 29.56 }, { -1110.99, -836.29, 19.00 },
  { 903.59, -163.91, 74.17 }, { 315.10, -593.68, 43.28 }, { 953.62, -968.45, 39.51 },
  { 2683.11, 3286.56, 55.24 }, { 1836.22, 3681.06, 34.27 }, { -1074.07, -827.74, 19.04 },
  { 1968.08, 3743.53, 32.34 }, { 1701.23, 6426.57, 32.76 },
}

-- loket bank (Maze, Fleeca, Pacific Standard, dst). Pengganti NPC teller di resource aslinya.
local BANK_LOKET = {
  { 150.27, -1040.20, 29.37 }, { -1212.98, -330.84, 37.79 }, { -2962.58, 482.63, 15.70 },
  { -112.20, 6469.30, 31.63 }, { 314.19, -278.62, 54.17 }, { -351.53, -49.53, 49.04 },
  { 237.39, 217.81, 106.29 }, { 1175.06, 2706.64, 38.09 },
}

---------------------------------------------------------------- alat bantu
local floor = math.floor
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end
local function lapor(s) native.notify(s) end
local function me() return N.PLAYER_PED_ID() end

local function uang(n) return tostring(floor(n)) .. " $" end

-- teks petunjuk dekat ATM (di luar UI)
local function teks(str, x, y, skala, r, g, b)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(r or 255, g or r or 255, b or r or 255, 255)
  N.SET_TEXT_CENTRE(true)
  N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(str)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

---------------------------------------------------------------- teks UI
-- "en" = teks persis seperti UI-en.html (new_banking), "id" = terjemahan Indonesia.
local BAHASA = "id"
local STR = {
  en = {
    keluar = "Leave ATM", selamat = "Welcome", saldo = "Account balance:",
    setor_t = "Deposit", setor_s = "To your account",
    tarik_t = "Withdraw", tarik_s = "From your account",
    transfer_t = "Transfer", transfer_s = "To a person",
    percaya = "You trust us!", percaya1 = "The number of accounts has", percaya2 = "increased by 7% since 2017",
    sosial = "Social Media",
    ban_setor_t = "Deposit your money", ban_setor_s = "The most future-proof bank in Los Santos",
    ban_tarik_t = "Pay out your money", ban_tarik_s = "From your account",
    ban_transfer_t = "Transfer your money", ban_transfer_s = "To a person",
    kembali_t = "Back", kembali_s = "To the main menu",
    tanya_setor = "How much would you like to deposit ?",
    tanya_tarik = "How much would you like to pay out ?",
    tanya_transfer = "How much would you like to transfer ?",
    tanya_ke = "Recipient player ID ?",
    ke_ada = "Online player", ke_kosong = "Nobody online",
    ok_t = "Confirm", ok_setor = "Your deposit", ok_tarik = "Your payout", ok_transfer = "Your bank transfer",
    sidik_a = "Please", sidik_b = "confirm it", sidik_c = "with", sidik_d = "your", sidik_e = "Fingerprint",
    info_tunai = "Cash: ", info_saldo = "Balance: ",
    petunjuk_tunggu = "X: Scan fingerprint        O: Leave",
    petunjuk_umum = "Up/Down: Select        X: OK        O: Leave ATM",
    petunjuk_sub = "Up/Down: Move     Left/Right: Quick amount     X: Select / Type     O: Back",
    m_isi = "Enter an amount first", m_tunai_kurang = "Not enough cash",
    m_penuh = "Your bank account is full", m_saldo_kurang = "Not enough money in your account",
    m_setor = "You deposited %s\nBank balance %s", m_tarik = "You withdrew %s\nBank balance %s",
    m_tf_proses = "Previous transfer is still being processed", m_tf_sepi = "No other player is online", m_tf_id = "No online player with that ID",
    m_tf_kirim = "Transferring %s...", m_tf_masuk = "Incoming transfer\n+%s\nBank balance %s",
    m_tf_ok = "Transfer of %s successful\nBank balance %s", m_tf_gagal = "Transfer failed\n%s was returned",
  },
  id = {
    keluar = "Keluar ATM", selamat = "Selamat datang", saldo = "Saldo rekening:",
    setor_t = "Setor", setor_s = "Ke rekeningmu",
    tarik_t = "Tarik", tarik_s = "Dari rekeningmu",
    transfer_t = "Transfer", transfer_s = "Ke seseorang",
    percaya = "Kamu percaya kami!", percaya1 = "Jumlah rekening naik", percaya2 = "7% sejak 2017",
    sosial = "Media Sosial",
    ban_setor_t = "Setor uangmu", ban_setor_s = "Bank paling siap masa depan di Los Santos",
    ban_tarik_t = "Tarik uangmu", ban_tarik_s = "Dari rekeningmu",
    ban_transfer_t = "Transfer uangmu", ban_transfer_s = "Ke seseorang",
    kembali_t = "Kembali", kembali_s = "Ke menu utama",
    tanya_setor = "Berapa yang ingin kamu setor ?",
    tanya_tarik = "Berapa yang ingin kamu tarik ?",
    tanya_transfer = "Berapa yang ingin kamu transfer ?",
    tanya_ke = "ID pemain tujuan ?",
    ke_ada = "Pemain online", ke_kosong = "Tidak ada yang online",
    ok_t = "Konfirmasi", ok_setor = "Setoranmu", ok_tarik = "Penarikanmu", ok_transfer = "Transfer banknya",
    sidik_a = "Silakan", sidik_b = "konfirmasi", sidik_c = "dengan", sidik_d = "sidik jarimu", sidik_e = "",
    info_tunai = "Tunai: ", info_saldo = "Saldo: ",
    petunjuk_tunggu = "X: Pindai sidik jari        O: Keluar",
    petunjuk_umum = "Atas/Bawah: Pilih        X: OK        O: Keluar ATM",
    petunjuk_sub = "Atas/Bawah: Pindah     Kiri/Kanan: Jumlah cepat     X: Pilih / Ketik     O: Kembali",
    m_isi = "Isi jumlahnya dulu", m_tunai_kurang = "Uang tunai tidak cukup",
    m_penuh = "Saldo bank sudah penuh", m_saldo_kurang = "Saldo bank tidak cukup",
    m_setor = "Kamu menyetor %s\nSaldo bank %s", m_tarik = "Kamu menarik %s\nSaldo bank %s",
    m_tf_proses = "Transfer sebelumnya masih diproses", m_tf_sepi = "Tidak ada pemain lain online", m_tf_id = "Tidak ada pemain online dengan ID itu",
    m_tf_kirim = "Mentransfer %s...", m_tf_masuk = "Transfer masuk\n+%s\nSaldo bank %s",
    m_tf_ok = "Transfer %s berhasil\nSaldo bank %s", m_tf_gagal = "Transfer gagal\nUang %s dikembalikan",
  },
}
local S = STR[BAHASA] or STR.en

---------------------------------------------------------------- saldo
BANK = {}
local saldo = 0
local ui = nil            -- UI terbuka: { layar = "tunggu"|"umum"|"setor"|"tarik"|"transfer", sel, jml, sidik, sembunyi }
local alert = nil         -- pesan hijau/oranye di atas panel: { tipe = "ok"|"gagal", s, sampai }
local transfer = nil      -- transfer yang menunggu balasan teman: { n, at }

local function simpan() if ROLEPLAY and ROLEPLAY.simpanBank then ROLEPLAY.simpanBank(saldo) end end

function BANK.saldo() return saldo end
function BANK.atur(n) saldo = math.max(0, math.min(BATAS_UANG, math.floor(n))); simpan() end   -- dari admin
function BANK.terbuka() return ui ~= nil end
function BANK.tambah(n) saldo = math.min(BATAS_UANG, saldo + math.max(0, math.floor(n))); simpan() end
function BANK.kurang(n)
  local k = math.min(saldo, math.max(0, math.floor(n)))
  saldo = saldo - k; simpan()
  return k
end

-- pesan: kalau UI terbuka tampil sebagai bar di atas panel (seperti #result di HTML), kalau tidak lewat notifikasi
local function pesan(tipe, s)
  if NOTIF and NOTIF.kirim then NOTIF.kirim(s, tipe == "ok" and "success" or "error"); return end   -- tampilan pNotify (notif.lua)
  if ui then alert = { tipe = tipe, s = (s:gsub("\n", "   ")), sampai = GetGameTimer() + 5000 }
  else lapor(s) end
end

---------------------------------------------------------------- blip bank (ikon Bank di peta, tampil sejak masuk server)
local blipBank = {}
local function pasangBlipBank()
  for _, b in ipairs(blipBank) do
    if b and ya(N.DOES_BLIP_EXIST(b)) then hapusBlipAman(b) end
    if b then BLIP_AMAN[b] = nil end
  end
  blipBank = {}
  for _, p in ipairs(BANK_LOKET) do
    local b = N.ADD_BLIP_FOR_COORD(p[1], p[2], p[3])
    N.SET_BLIP_SPRITE(b, 108)
    N.SET_BLIP_COLOUR(b, 2)
    N.SET_BLIP_DISPLAY(b, 2)
    N.SET_BLIP_SCALE(b, 0.7)
    N.SET_BLIP_AS_SHORT_RANGE(b, true)
    N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
    N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME("Bank")
    N.END_TEXT_COMMAND_SET_BLIP_NAME(b)
    BLIP_AMAN[b] = true
    blipBank[#blipBank + 1] = b
  end
end

local function blipBankLengkap()
  if #blipBank == 0 then return false end
  for _, b in ipairs(blipBank) do
    if not (b and ya(N.DOES_BLIP_EXIST(b))) then return false end
  end
  return true
end

---------------------------------------------------------------- GAMBAR: dasar
-- Satuan desain = px pada UI-en.html (panel 900 x 600). SK = tinggi layar per px desain.
local SK = 0.56 * (16 / 9) / 900        -- panel selebar 56% layar pada 16:9
local ASPECT = 16 / 9
local TEKS_K, TEKS_LH, FONT = 0.21, 0.105, 4    -- kalibrasi teks sama dengan hud.lua
local PX0, PY0 = 0, 0
local lebarCache = {}

local function hitungLayout()
  local a = tonumber(N.GET_SCREEN_ASPECT_RATIO())
  if a and a > 1.0 and a < 4.0 then ASPECT = a end
  PX0 = 0.5 - 900 * SK / ASPECT / 2
  PY0 = 0.5 - 600 * SK / 2 - 0.02        -- sedikit ke atas: ruang untuk petunjuk tombol di bawah panel
  lebarCache = {}
end
local function nx(px) return px * SK / ASPECT end
local function ny(px) return px * SK end

local function hex(h) return { (h >> 16) & 255, (h >> 8) & 255, h & 255 } end
local C = {
  putih = { 255, 255, 255 }, hitam = { 0, 0, 0 }, latar = hex(0xf9f9f9), teks = hex(0x414141),
  abuTeks = hex(0x7e7e7e), hijauTua = hex(0x181818),
  uang = hex(0x28903a), nama = hex(0xa9cc2e), dolar = hex(0xe1e0e0),
  hijau = hex(0x7cb732), oranye = hex(0xe5873b),
}
local BTN = {                          -- { warna tombol, warna teks kecil }
  biru   = { hex(0x3a93e5), hex(0x14416a) },
  ungu   = { hex(0xa555e9), hex(0x380f5a) },
  oranye = { hex(0xe5873b), hex(0x5b2c06) },
  hijau  = { hex(0x7cb732), hex(0x3a5d0d) },
  abu    = { hex(0xa0a0a0), hex(0x333435) },
}
local GRAD_ATAS  = { hex(0xc8db2b), hex(0x268f3a) }     -- topbar
local GRAD_TUNGGU = { hex(0xd8ed2e), hex(0x268f3a) }    -- layar sidik jari

local LOGO_TEKS = "JISUNG PATCH"           -- tulisan pada logo (topbar dan layar sidik jari)

local function campur(a, b, t)
  if t < 0 then t = 0 elseif t > 1 then t = 1 end
  return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

-- rect berdasarkan sudut kiri-atas (px desain, relatif ke panel)
local function R(x, y, w, h, c, a)
  if w <= 0 or h <= 0 then return end
  N.DRAW_RECT(PX0 + nx(x + w / 2), PY0 + ny(y + h / 2), nx(w), ny(h),
    floor(c[1] + 0.5), floor(c[2] + 0.5), floor(c[3] + 0.5), a or 255)
end

-- rect dipotong ke kotak klip { x0, y0, x1, y1 } (seperti overflow: hidden)
local function Rk(x, y, w, h, c, a, k)
  local x0, y0 = math.max(x, k[1]), math.max(y, k[2])
  local x1, y1 = math.min(x + w, k[3]), math.min(y + h, k[4])
  R(x0, y0, x1 - x0, y1 - y0, c, a)
end

local function garis(x, y, w, h, t, c, a)      -- bingkai di luar kotak
  R(x - t, y - t, w + 2 * t, t, c, a); R(x - t, y + h, w + 2 * t, t, c, a)
  R(x - t, y, t, h, c, a); R(x + w, y, t, h, c, a)
end

local function sombra(x, y, w, h)              -- box-shadow lembut
  for i = 3, 1, -1 do R(x - i * 3, y - i * 3, w + i * 6, h + i * 6, hex(0xdcdcdc), 8) end
end

local function gradienH(x, y, w, h, g, lebarStrip, a)
  local n = math.max(1, floor(w / lebarStrip))
  local sw = w / n
  for i = 0, n - 1 do R(x + i * sw, y, sw + 0.6, h, campur(g[1], g[2], (i + 0.5) / n), a) end
end

-- teks: (x, yc) = kiri dan tengah vertikal; rata = "tengah" | "kanan" | nil
local function lebar(txt, f)
  local key = txt .. "|" .. f
  local c = lebarCache[key]
  if c then return c end
  local s = f * SK * 100 * TEKS_K
  N.SET_TEXT_FONT(FONT)
  N.SET_TEXT_SCALE(0.0, s)
  N.BEGIN_TEXT_COMMAND_GET_SCREEN_WIDTH_OF_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(txt)
  local w = tonumber(N.END_TEXT_COMMAND_GET_SCREEN_WIDTH_OF_DISPLAY_TEXT(true))
  local px
  if not w or w <= 0 or w > 1 then px = #txt * f * 0.5 else px = w * ASPECT / SK end
  lebarCache[key] = px
  return px
end

local function T(txt, x, yc, f, c, rata, a)
  if txt == "" then return end
  local s = f * SK * 100 * TEKS_K
  if rata == "kanan" then x = x - lebar(txt, f); rata = nil end
  N.SET_TEXT_FONT(FONT)
  N.SET_TEXT_SCALE(0.0, s)
  N.SET_TEXT_COLOUR(c[1], c[2], c[3], a or 255)
  if rata == "tengah" then N.SET_TEXT_CENTRE(true) end
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(txt)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(PX0 + nx(x), PY0 + ny(yc) - s * TEKS_LH / 2, 0)
end

-- beberapa potongan teks berwarna berbeda dalam satu baris, rata tengah di cx
local function Tbaris(cx, yc, f, potongan)
  local sp = f * 0.3
  local total = 0
  for i, p in ipairs(potongan) do total = total + lebar(p[1], f) + (i > 1 and sp or 0) end
  local x = cx - total / 2
  for _, p in ipairs(potongan) do
    T(p[1], x, yc, f, p[2])
    x = x + lebar(p[1], f) + sp
  end
end

-- isi poligon cembung (titik px desain) dengan strip horizontal, dipotong ke klip
local function isiPoligon(p, c, a, k, baris)
  local miny, maxy = math.huge, -math.huge
  for i = 1, #p do
    if p[i][2] < miny then miny = p[i][2] end
    if p[i][2] > maxy then maxy = p[i][2] end
  end
  miny, maxy = math.max(miny, k[2]), math.min(maxy, k[4])
  local n = #p
  local y = miny
  while y < maxy do
    local h = math.min(baris, maxy - y)
    local ym = y + h / 2
    local lo, hi = math.huge, -math.huge
    for i = 1, n do
      local p1, p2 = p[i], p[i % n + 1]
      local ya_, yb_ = p1[2], p2[2]
      if (ya_ <= ym and yb_ > ym) or (yb_ <= ym and ya_ > ym) then
        local xx = p1[1] + (ym - ya_) / (yb_ - ya_) * (p2[1] - p1[1])
        if xx < lo then lo = xx end
        if xx > hi then hi = xx end
      end
    end
    lo, hi = math.max(lo, k[1]), math.min(hi, k[3])
    if hi > lo then R(lo, y, hi - lo, h, c, a) end
    y = y + h
  end
end

-- jajaran genjang: pusat (cx, cy), lebar w, tinggi h, skewX derajat, rotasi derajat (seperti CSS)
local function jajar(cx, cy, w, h, skewDeg, rotDeg)
  local ts = math.tan(math.rad(skewDeg))
  local rr = math.rad(rotDeg)
  local cs, sn = math.cos(rr), math.sin(rr)
  local pts = {}
  for _, k in ipairs({ { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } }) do
    local x, y = k[1] * w / 2, k[2] * h / 2
    x = x + y * ts
    pts[#pts + 1] = { cx + x * cs - y * sn, cy + x * sn + y * cs }
  end
  return pts
end

-- cincin dari kotak-kotak kecil (sudut dalam radian, 0 = kanan, searah jarum jam)
local function cincin(cx, cy, r, tebal, c, a, a0, a1)
  a0, a1 = a0 or 0, a1 or (2 * math.pi)
  local n = math.max(8, floor((a1 - a0) * r / 2.5))
  for i = 0, n do
    local t = a0 + (a1 - a0) * i / n
    R(cx + math.cos(t) * r - tebal / 2, cy + math.sin(t) * r - tebal / 2, tebal, tebal, c, a)
  end
end

---------------------------------------------------------------- GAMBAR: ikon (pengganti FontAwesome)
local function ikon(jenis, cx, cy, k, c, a, klip)
  local function r(x, y, w, h) Rk(cx + x * k, cy + y * k, w * k, h * k, c, a, klip) end
  if jenis == "uang" then
    r(-18, -11, 36, 4); r(-18, 7, 36, 4); r(-18, -11, 4, 22); r(14, -11, 4, 22); r(-5, -5, 10, 10)
  elseif jenis == "kartu" then
    r(-18, -12, 36, 3); r(-18, 9, 36, 3); r(-18, -12, 3, 24); r(15, -12, 3, 24); r(-18, -5, 36, 5)
  elseif jenis == "tukar" then
    r(-16, -9, 26, 4); r(8, -14, 3, 12); r(11, -12, 3, 8); r(14, -10, 3, 4)
    r(-10, 5, 26, 4); r(-11, 2, 3, 12); r(-14, 4, 3, 8); r(-17, 6, 3, 4)
  elseif jenis == "cek" then
    r(-14, 0, 5, 5); r(-9, 5, 5, 5); r(-4, 10, 5, 5); r(1, 5, 5, 5); r(6, 0, 5, 5); r(11, -5, 5, 5); r(16, -10, 5, 5)
  elseif jenis == "bar" then
    r(-16, -10, 32, 5); r(-16, -2, 32, 5); r(-16, 6, 32, 5)
  elseif jenis == "panah" then
    r(-12, -2, 26, 4); r(-8, -6, 4, 4); r(-12, -2, 4, 4); r(-8, 2, 4, 4)
  end
end

-- bingkai pilihan: semua pilihan selalu punya kotak; yang sedang dipilih bingkainya tebal gelap + garis putih di dalam
local BINGKAI_GELAP = { 20, 20, 20 }
local function bingkaiPilihan(x, y, w, h, tipis, pilih)
  if pilih then
    garis(x, y, w, h, 6, BINGKAI_GELAP, 255)
    R(x, y, w, 3, C.putih); R(x, y + h - 3, w, 3, C.putih); R(x, y, 3, h, C.putih); R(x + w - 3, y, 3, h, C.putih)
  else
    garis(x, y, w, h, 3, tipis, 255)
    R(x, y, w, 1, C.putih, 90); R(x, y + h - 1, w, 1, C.putih, 90); R(x, y, 1, h, C.putih, 90); R(x + w - 1, y, 1, h, C.putih, 90)
  end
end

-- tombol .btn (236 x 77): warna, ikon besar pudar, ikon kecil, judul HURUF BESAR + subjudul
local function tombol(x, y, w, h, kunci, judul, sub, besar, kecil, pilih, statis)
  local wr = BTN[kunci]
  local klip = { x, y, x + w, y + h }
  R(x, y, w, h, wr[1])
  if besar then ikon(besar, x + 38, y + 39, pilih and 4.9 or 4.2, C.putih, 22, klip) end
  local tx = x + 20
  if kecil then
    ikon(kecil, x + 33, y + 31, 0.7, C.putih, 255, klip)
    tx = x + 20 + 22 + 20 + 4
  end
  T(string.upper(judul), tx, y + 29.5, 22, C.putih)
  T(sub, tx, y + 52, 15, wr[2])
  if not statis then bingkaiPilihan(x, y, w, h, wr[2], pilih) end
end

---------------------------------------------------------------- GAMBAR: topbar
local function topbar()
  gradienH(0, 0, 900, 59, GRAD_ATAS, 15)
  local klip = { 0, 0, 900, 59 }
  isiPoligon(jajar(-51, 37, 460, 120, 33, -11), C.putih, 51, klip, 3)
  isiPoligon(jajar(391, -20, 430, 120, 33, -10), C.putih, 51, klip, 3)
  isiPoligon(jajar(820, 55, 200, 60, 33, -10), C.putih, 51, klip, 3)
  -- logo INDOGUYS BANK (logo-top.png, 108 x 32)
  T(LOGO_TEKS, 20, 24, 15, C.hitam)
  R(20, 34, 108, 5, { 225, 0, 0 })
  -- Leave ATM >
  local tw = lebar(S.keluar, 20)
  T(S.keluar, 845 - tw, 29.5, 20, C.putih)
  T(">", 866, 29.5, 16, C.putih)
end

---------------------------------------------------------------- GAMBAR: layar umum
local KURVA
local KURVA_TITIK = { { 50, 127 }, { 180, 162 }, { 303, 127 }, { 495, 14 } }
local function buatKurva()
  local kp = { { 0, 136 }, { 50, 126 }, { 115, 150 }, { 180, 162 }, { 240, 148 }, { 303, 127 }, { 370, 118 },
               { 420, 80 }, { 470, 30 }, { 495, 14 }, { 520, 12 }, { 551, 18 } }
  local function cr(p0, p1, p2, p3, t)
    local t2, t3 = t * t, t * t * t
    return 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
  end
  KURVA = {}
  for i = 1, #kp - 1 do
    local p0, p1, p2, p3 = kp[math.max(i - 1, 1)], kp[i], kp[i + 1], kp[math.min(i + 2, #kp)]
    local n = math.max(2, floor(math.abs(p2[1] - p1[1]) / 3))
    for j = 0, n - 1 do
      local t = j / n
      local x, y = cr(p0[1], p1[1], p2[1], p3[1], t), cr(p0[2], p1[2], p2[2], p3[2], t)
      if x >= 34 and x <= 34 + 483 - 5 then   -- gambar 551 px di tengah kotak 483 px: sisi kiri-kanan terpotong
        KURVA[#KURVA + 1] = { 60 + x - 34, 203 + y, campur(hex(0xb9d82b), hex(0x2e9a3a), x / 551) }
      end
    end
  end
end

local function gambarKurva()
  if not KURVA then buatKurva() end
  for _, p in ipairs(KURVA) do R(p[1] - 2.5, p[2] - 2.5, 5, 5, p[3]) end
  for _, d in ipairs(KURVA_TITIK) do
    local x, y = 60 + d[1] - 34, 203 + d[2]
    if x > 66 and x < 537 then
      R(x - 9, y - 3, 18, 6, C.putih); R(x - 6, y - 7, 12, 14, C.putih); R(x - 3, y - 9, 6, 18, C.putih)
      R(x - 4, y - 2, 8, 4, hex(0x4a9f2a)); R(x - 2, y - 4, 4, 8, hex(0x4a9f2a))
    end
  end
end

---------------------------------------------------------------- GAMBAR: versi tekstur (bank_ui, tools/buat_tekstur_bank.py)
local TEX = { tCek = -10000, tMinta = -10000, versi = -1 }
-- true kalau dictionary termuat; tidak menunggu. Diminta ulang tiap 3 detik / saat ada DLC baru.
local function teksturSiap()
  local now = GetGameTimer()
  if now - TEX.tCek < 100 then return TEX.siap end
  TEX.tCek = now
  TEX.siap = ya(N.HAS_STREAMED_TEXTURE_DICT_LOADED("bank_ui"))
  local vd = UNDUH_DLC and UNDUH_DLC.versi or 0
  if not TEX.siap and (now - TEX.tMinta >= 3000 or vd ~= TEX.versi) then
    TEX.tMinta, TEX.versi = now, vd
    N.REQUEST_STREAMED_TEXTURE_DICT("bank_ui", false)
  end
  return TEX.siap
end

local function S_(nama, x, y, w, h)
  N.DRAW_SPRITE("bank_ui", nama, PX0 + nx(x + w / 2), PY0 + ny(y + h / 2), nx(w), ny(h), 0.0, 255, 255, 255, 255)
end

local function pilihan(x, y, w, h, kunci, pilih)
  if pilih then bingkaiPilihan(x, y, w, h, BTN[kunci] and BTN[kunci][2] or { 120, 120, 120 }, true) end
end

-- isi yang berubah-ubah saja; sisanya sudah ada di gambar latar
local function layarTekstur(u)
  local L = u.layar
  if L == "tunggu" then
    S_("bg_tunggu", 0, 0, 900, 600)
    local p = u.sidik and math.min(1, (GetGameTimer() - u.sidik) / 1200) or 0
    S_("fp_" .. floor(p * 8 + 0.5), 386, 434, 128, 128)
  elseif L == "umum" then
    S_("bg_umum", 0, 0, 900, 600)
    T((ROLEPLAY and ROLEPLAY.nama and ROLEPLAY.nama()) or "", 100, 192, 25, C.nama)
    local m = tostring(floor(saldo))
    T("$", 100, 282, 36, C.dolar)
    T(m, 100 + lebar("$", 36) + 6, 282, 36, C.uang)
    pilihan(603, 119, 236, 77, "biru", u.sel == 1)
    pilihan(603, 212, 236, 77, "ungu", u.sel == 2)
    pilihan(603, 305, 236, 77, "oranye", u.sel == 3)
  else
    S_("bg_" .. L, 0, 0, 900, 600)
    pilihan(584, 119, 236, 77, "abu", u.sel == 1)
    local nilai = u.jml[L] or 0
    local teksNilai, warna = "$" .. nilai, nilai > 0 and C.uang or C.hijau
    if L == "transfer" then
      T(teksNilai, 240, 345, 34, warna, "tengah")
      local p = BANK.cariPemain(u.ke)
      local teks = u.ke and ("ID " .. u.ke .. (p and (" - " .. p.nama) or " - ?")) or "ID -"
      T(teks, 660, 345, 24, p and C.uang or C.hijau, "tengah")
      pilihan(60, 256, 360, 147, nil, u.sel == 2)
      pilihan(480, 256, 360, 147, nil, u.sel == 3)
    else
      T(teksNilai, 450, 345, 56, warna, "tengah")
      local info = L == "setor" and (S.info_tunai .. uang(JOB and JOB.uang and JOB.uang() or 0)) or (S.info_saldo .. uang(saldo))
      T(info, 810, 286, 15, C.abuTeks, "kanan")
      pilihan(60, 256, 780, 147, nil, u.sel == 2)
    end
    pilihan(60, 463, 236, 77, "hijau", u.sel == (L == "transfer" and 4 or 3))
  end
end

local function layarUmum(u)
  R(0, 0, 900, 600, C.latar)
  topbar()
  -- kotak saldo
  sombra(60, 119, 483, 263); R(60, 119, 483, 263, C.putih)
  gambarKurva()
  local nama = (ROLEPLAY and ROLEPLAY.nama and ROLEPLAY.nama()) or ""
  T(S.selamat, 100, 168, 16, C.teks)
  T(nama, 100, 192, 25, C.nama)
  T(S.saldo, 100, 238, 16, C.teks)
  local m = tostring(floor(saldo))
  T(m, 100, 282, 36, C.uang)
  T("$", 100 + lebar(m, 36) + 10, 282, 36, C.dolar)
  -- tiga tombol
  tombol(603, 119, 236, 77, "biru", S.setor_t, S.setor_s, "uang", "uang", u.sel == 1)
  tombol(603, 212, 236, 77, "ungu", S.tarik_t, S.tarik_s, "kartu", "kartu", u.sel == 2)
  tombol(603, 305, 236, 77, "oranye", S.transfer_t, S.transfer_s, "tukar", "tukar", u.sel == 3)
  -- kotak "You trust us!"
  sombra(60, 442, 360, 98); R(60, 442, 360, 98, C.putih)
  T(string.upper(S.percaya), 80, 476, 16, C.hijauTua)
  T(S.percaya1, 80, 495, 15, C.abuTeks)
  T(S.percaya2, 80, 513, 15, C.abuTeks)
  cincin(371.5, 490.5, 33, 5, hex(0xeeeeee), 255)
  cincin(371.5, 490.5, 33, 5, hex(0xb0d12b), 255, -math.pi / 2 + 0.15, -math.pi / 2 + 2 * math.pi * 0.78)
  T("+ 7%", 371.5, 490.5, 15, C.uang, "tengah")
  -- kotak "Social Media"
  sombra(480, 442, 360, 98); R(480, 442, 360, 98, C.putih)
  T(S.sosial, 496, 457, 16, C.hitam)
  local ik = { "f", "G+", "rss", "t", "ig" }
  for i, s in ipairs(ik) do T(s, 496 + (i - 1) * (275 / 4), 484, 16, hex(0x333333)) end
end

---------------------------------------------------------------- GAMBAR: layar setor / tarik / transfer
local function kotakInput(x, y, w, tanya, pilih, bisa)
  sombra(x, y, w, 147); R(x, y, w, 147, C.putih)
  T(tanya, x + 30, y + 40, 17, C.teks)
  if bisa then bingkaiPilihan(x, y, w, 147, { 120, 120, 120 }, pilih) end
end

local function layarSub(u)
  local L = u.layar
  R(0, 0, 900, 600, C.latar)
  topbar()
  local kunci = L == "setor" and "biru" or L == "tarik" and "ungu" or "oranye"
  tombol(60, 119, 464, 77, kunci, S["ban_" .. L .. "_t"], S["ban_" .. L .. "_s"], nil, nil, false, true)
  tombol(584, 119, 236, 77, "abu", S.kembali_t, S.kembali_s, "bar", "panah", u.sel == 1)
  local nilai = u.jml[L] or 0
  local teksNilai, warna = nilai > 0 and (tostring(nilai) .. " $") or "0 $", nilai > 0 and C.uang or C.hijau
  if L == "transfer" then
    kotakInput(60, 256, 360, S.tanya_transfer, u.sel == 2, true)
    T(teksNilai, 240, 341, 26, warna, "tengah")
    kotakInput(480, 256, 360, S.tanya_ke, u.sel == 3, true)
    local p = BANK.cariPemain(u.ke)
    local teks = u.ke and ("ID " .. u.ke .. (p and (" - " .. p.nama) or " - ?")) or "ID -"
    T(teks, 660, 341, 24, p and C.uang or C.hijau, "tengah")
  else
    kotakInput(60, 256, 780, S["tanya_" .. L], u.sel == 2, true)
    T(teksNilai, 450, 341, 38, warna, "tengah")
    local info = L == "setor" and (S.info_tunai .. uang(JOB and JOB.uang and JOB.uang() or 0)) or (S.info_saldo .. uang(saldo))
    T(info, 810, 286, 15, C.abuTeks, "kanan")
  end
  tombol(60, 463, 236, 77, "hijau", S.ok_t, S["ok_" .. L], "cek", "cek", u.sel == (L == "transfer" and 4 or 3))
end

---------------------------------------------------------------- GAMBAR: layar sidik jari
local FP
local function buatFP()
  FP = {}
  for ring = 1, 8 do
    local r = ring * 7
    local n = math.max(6, floor(2 * math.pi * r / 4.5))
    for i = 0, n - 1 do
      local ang = 2 * math.pi * i / n
      local gate = (ring * 37 + floor(ang * 9)) % 5
      local celah = (ring % 3 == 0) and ang > 1.1 and ang < 1.9
      if gate ~= 0 and not celah then
        local x, y = math.cos(ang) * r * 0.92, math.sin(ang) * r * 1.1 - 3
        if x * x + y * y < 57 * 57 then
          FP[#FP + 1] = { x, y, campur(hex(0xb9d82b), hex(0x2e9a3a), (x + 60) / 120) }
        end
      end
    end
  end
end

local function layarTunggu(u)
  R(0, 0, 900, 600, C.latar)
  -- gradien hijau miring (kotak 1000x450 diputar -8 derajat, sisi bawahnya miring)
  for i = 0, 59 do
    local x = i * 15
    local xc = x + 7.5
    local yb = 447.4 - 0.1405 * (xc + 33.8)
    local dx, dy = xc - 430, yb / 2 - 155
    local xb = dx * 0.9903 - dy * 0.1392 + 500
    R(x, 0, 15.6, yb, campur(GRAD_TUNGGU[1], GRAD_TUNGGU[2], xb / 1000))
  end
  local function bg2p(xb, yb)
    local dx, dy = xb - 500, yb - 225
    return dx * 0.9903 + dy * 0.1392 + 430, -dx * 0.1392 + dy * 0.9903 + 155
  end
  local klip = { 0, 0, 900, 600 }
  for _, s in ipairs({ { 278.5, 50, 627, 150 }, { 1028.5, 133, 397, 70 }, { 170.5, 401, 397, 70 }, { 470.5, 451, 397, 70 } }) do
    local px, py = bg2p(s[1], s[2])
    isiPoligon(jajar(px, py, s[3], s[4], 33, -9), C.putih, 26, klip, 4)
  end
  -- logo besar (logo-big.png 318 x 93)
  T(LOGO_TEKS, 450, 110, 36, C.hitam, "tengah")
  R(291, 137, 318, 14, { 230, 0, 0 })
  -- "Please confirm it / with your Fingerprint"
  Tbaris(450, 253, 30, { { S.sidik_a, C.teks }, { S.sidik_b, C.putih } })
  local baris2 = { { S.sidik_c, C.putih }, { S.sidik_d, C.teks } }
  if S.sidik_e ~= "" then baris2[3] = { S.sidik_e, C.putih } end
  Tbaris(450, 289, 30, baris2)
  -- sidik jari: lingkaran 120 px, border 4 px
  if not FP then buatFP() end
  local cx, cy = 450, 498
  local p = u.sidik and math.min(1, (GetGameTimer() - u.sidik) / 1200) or 0
  local yPotong = cy + 60 - p * 120
  for _, t in ipairs(FP) do
    R(cx + t[1] - 2, cy + t[2] - 2, 4, 4, t[3], 51)
    if cy + t[2] >= yPotong then R(cx + t[1] - 2, cy + t[2] - 2, 4, 4, t[3], 255) end
  end
  cincin(cx, cy, 62, 4, C.hijau, 255)
  if u.sidik then      -- garis abu-abu naik mengikuti pengisian
    local yb = cy + 60 - p * 126
    local d = yb + 1.5 - cy
    if math.abs(d) < 60 then
      local hw = math.min(63, math.sqrt(60 * 60 - d * d))
      R(cx - hw, yb, hw * 2, 3, hex(0xa5a5a5))
    end
  end
end

---------------------------------------------------------------- GAMBAR: gabungan
local function gambarAlert()
  if not alert then return end
  if GetGameTimer() > alert.sampai then alert = nil; return end
  R(0, 20, 900, 69, alert.tipe == "ok" and C.hijau or C.oranye)
  T(alert.s, 40, 54.5, 16, C.putih)
end

local function gambarUI()
  local u = ui
  N.DRAW_RECT(0.5, 0.5, 1.0, 1.0, 0, 0, 0, 128)        -- body.active: latar gelap 50%
  if teksturSiap() then layarTekstur(u)
  elseif u.layar == "tunggu" then layarTunggu(u)
  elseif u.layar == "umum" then layarUmum(u)
  else layarSub(u) end
  gambarAlert()
  local petunjuk = u.layar == "tunggu" and S.petunjuk_tunggu or (u.layar == "umum" and S.petunjuk_umum or S.petunjuk_sub)
  T(petunjuk, 450, 622, 15, C.putih, "tengah")
end

---------------------------------------------------------------- kontrol UI
local function tutupMenu()
  ui, alert = nil, nil
  local ped = me()
  if ya(N.IS_ENTITY_PLAYING_ANIM(ped, DICT_ATM, ANIM_ATM, 3)) then N.CLEAR_PED_TASKS(ped) end
end

---------------------------------------------------------------- aksi bank
local function setor(n)
  local tunai = JOB and JOB.uang and JOB.uang() or 0
  if n < 1 then pesan("gagal", S.m_isi); return end
  if tunai < n then pesan("gagal", S.m_tunai_kurang); return end
  if saldo + n > BATAS_UANG then pesan("gagal", S.m_penuh); return end
  JOB.kurangUang(n)
  BANK.tambah(n)
  pesan("ok", string.format(S.m_setor, uang(n), uang(saldo)))
end

local function tarik(n)
  if n < 1 then pesan("gagal", S.m_isi); return end
  if saldo < n then pesan("gagal", S.m_saldo_kurang); return end
  BANK.kurang(n)
  JOB.tambahUang(n)
  pesan("ok", string.format(S.m_tarik, uang(n), uang(saldo)))
end

-- cari pemain online dari nomor ID di scoreboard
function BANK.cariPemain(no)
  if not (no and ROLEPLAY and ROLEPLAY.papan) then return nil end
  for _, p in ipairs(ROLEPLAY.papan()) do
    if p.no == no then return p end
  end
end

local function kirim(n, no)
  local p = BANK.cariPemain(no)
  if not p or no == ROLEPLAY.nomor() then pesan("gagal", S.m_tf_id); return end
  BANK.kirimKe(n, p.id)
end

-- transfer ke pemain tertentu (ID pemain 16 hex), dipakai ponsel (phone.lua). Sama dengan kirim(), tetapi tujuannya bukan pemain terdekat.
function BANK.kirimKe(n, tujuan)
  n = math.tointeger(tonumber(n))
  if not n or n < 1 then pesan("gagal", S.m_isi); return end
  if saldo < n then pesan("gagal", S.m_saldo_kurang); return end
  if transfer then pesan("gagal", S.m_tf_proses); return end
  BANK.kurang(n)
  transfer = { n = n, at = GetGameTimer() }
  ROLEPLAY.kirimJob("bank_tf " .. n, tujuan)
  pesan("ok", string.format(S.m_tf_kirim, uang(n)))
end

-- jumlah lewat keyboard layar (angka saja)
local function ketikJumlah(layar, isiID)
  local u = ui
  if not u or u.sembunyi then return end
  u.sembunyi = true
  N.DISPLAY_ONSCREEN_KEYBOARD(0, "FMMC_KEY_TIP8", "", "", "", "", "", 9)
  local status = 0
  while status == 0 and ui == u do
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    Wait(0)
    status = N.UPDATE_ONSCREEN_KEYBOARD()
  end
  if status == 1 and ui == u then
    local d = (tostring(N.GET_ONSCREEN_KEYBOARD_RESULT() or ""):gsub("%D", ""))
    local n = floor(tonumber(d) or 0)
    if isiID then
      u.ke = n > 0 and n or nil
      if ROLEPLAY.mintaPapan then ROLEPLAY.mintaPapan() end
    else
      u.jml[layar] = math.min(n, BATAS_UANG)
    end
  end
  if ui == u then u.sembunyi = false end
end

-- kiri/kanan di kolom jumlah: loncat antar jumlah cepat
local function geserJumlah(layar, arah)
  local u = ui
  local v = u.jml[layar] or 0
  local n = v
  if arah > 0 then
    for _, p in ipairs(PILIHAN) do if p > v then n = p; break end end
  else
    n = 0
    for _, p in ipairs(PILIHAN) do if p < v then n = p end end
  end
  u.jml[layar] = n
end

local function jalankanUI()
  N.DISABLE_ALL_CONTROL_ACTIONS(0)
  local u = ui
  if u.sembunyi then return end
  gambarUI()
  local now = GetGameTimer()
  if u.layar == "tunggu" then
    if u.sidik then
      if now - u.sidik >= 1400 then u.layar, u.sel, u.sidik = "umum", 1, nil end
    elseif tekan(201) then u.sidik = now
    elseif tekan(202) then tutupMenu() end
    return
  end
  if u.layar == "umum" then
    if tekan(172) then u.sel = math.max(1, u.sel - 1) end
    if tekan(173) then u.sel = math.min(3, u.sel + 1) end
    if tekan(202) then tutupMenu(); return end
    if tekan(201) then u.layar, u.sel = ({ "setor", "tarik", "transfer" })[u.sel], 2 end
    return
  end
  -- setor / tarik: sel 1 = Back, 2 = jumlah, 3 = Confirm. transfer: 3 = ID pemain, 4 = Confirm
  local L = u.layar
  local akhir = L == "transfer" and 4 or 3
  if L == "transfer" and ROLEPLAY.mintaPapan and now >= (u.cekPapan or 0) then
    u.cekPapan = now + 2000
    ROLEPLAY.mintaPapan()                        -- daftar ID pemain online tetap segar
  end
  if tekan(172) then u.sel = math.max(1, u.sel - 1) end
  if tekan(173) then u.sel = math.min(akhir, u.sel + 1) end
  if u.sel == 2 then
    if tekan(174) then geserJumlah(L, -1) end
    if tekan(175) then geserJumlah(L, 1) end
  end
  if tekan(202) then u.layar, u.sel = "umum", 1; return end
  if tekan(201) then
    if u.sel == 1 then u.layar, u.sel = "umum", 1
    elseif u.sel == 2 then CreateThread(function() ketikJumlah(L) end)
    elseif L == "transfer" and u.sel == 3 then CreateThread(function() ketikJumlah(L, true) end)
    else
      local n = u.jml[L] or 0
      u.jml[L] = 0
      u.layar, u.sel = "umum", 1
      if L == "setor" then setor(n) elseif L == "tarik" then tarik(n) else kirim(n, u.ke) end
    end
  end
end

local lokasiAktif = nil
local function bukaBank(nama)
  if sekarat() or ui then return end
  if (JOB and JOB.menuTerbuka and JOB.menuTerbuka()) or (INVENTORY and INVENTORY.terbuka and INVENTORY.terbuka()) then return end
  lokasiAktif = nama
  local ped = me()
  if ya(N.IS_PED_ON_FOOT(ped)) and not ya(N.IS_PED_RAGDOLL(ped)) then
    N.REQUEST_ANIM_DICT(DICT_ATM)
    local t = GetGameTimer()
    while not ya(N.HAS_ANIM_DICT_LOADED(DICT_ATM)) and GetGameTimer() - t < 1500 do Wait(0) end
    if ya(N.HAS_ANIM_DICT_LOADED(DICT_ATM)) then
      N.TASK_PLAY_ANIM(ped, DICT_ATM, ANIM_ATM, 1.0, 1.0, -1, 49, 0.0, false, false, false)
    end
  end
  hitungLayout()
  ui = { layar = "tunggu", sel = 1, jml = { setor = 0, tarik = 0, transfer = 0 } }
end

---------------------------------------------------------------- transfer antar pemain (lewat relay, paket "J"; dipanggil JOB.pesan)
function BANK.terima(n)
  n = math.tointeger(tonumber(n))
  if not n or n < 1 or n > BATAS_UANG then return end
  BANK.tambah(n)
  pesan("ok", string.format(S.m_tf_masuk, uang(n), uang(saldo)))
  ROLEPLAY.kirimJob("bank_ok " .. n)
end

function BANK.balasan(n)
  n = math.tointeger(tonumber(n))
  if transfer and n == transfer.n then
    pesan("ok", string.format(S.m_tf_ok, uang(n), uang(saldo)))
    transfer = nil
  end
end

---------------------------------------------------------------- semua prop ATM di dunia (selain daftar koordinat di atas)
local MODEL_ATM = { "prop_atm_01", "prop_atm_02", "prop_atm_03", "prop_fleeca_atm", "v_5_b_atm1", "v_5_b_atm2" }
local RADIUS_PROP = 1.9
local hashAtm
local atmProp = {}          -- ATM terdekat tiap model dalam jarak TAMPIL_JARAK: { x, y, z, tanpaMarker }
local atmCek = 0

local function pindaiAtmProp(x, y, z)
  local now = GetGameTimer()
  if now < atmCek then return end
  atmCek = now + 300
  if not hashAtm then
    hashAtm = {}
    for i, nama in ipairs(MODEL_ATM) do hashAtm[i] = native.joaat(nama) end
  end
  atmProp = {}
  for _, h in ipairs(hashAtm) do
    local o = N.GET_CLOSEST_OBJECT_OF_TYPE(x, y, z, TAMPIL_JARAK, h, false, false, false)
    if o and o ~= 0 then
      local ox, oy, oz = N.GET_ENTITY_COORDS(o, true)
      if type(ox) == "number" then
        local dobel = false                        -- sudah ada lingkaran dari daftar koordinat: jangan gambar dua kali
        for _, p in ipairs(ATM) do
          local dx, dy = ox - p[1], oy - p[2]
          if dx * dx + dy * dy < 2.5 * 2.5 then dobel = true; break end
        end
        atmProp[#atmProp + 1] = { ox, oy, oz, dobel }
      end
    end
  end
end

---------------------------------------------------------------- loop
local function titikDekat()
  local x, y, z = N.GET_ENTITY_COORDS(me(), true)
  local dekat
  for _, p in ipairs(BANK_LOKET) do
    local dx, dy = x - p[1], y - p[2]
    local d2 = dx * dx + dy * dy
    if d2 < TAMPIL_JARAK * TAMPIL_JARAK then
      if d2 < RADIUS_BANK * RADIUS_BANK and math.abs(z - p[3]) < 3.0 then dekat = "BANK" end
    end
  end
  for _, p in ipairs(ATM) do
    local dx, dy = x - p[1], y - p[2]
    local d2 = dx * dx + dy * dy
    if d2 < TAMPIL_JARAK * TAMPIL_JARAK then
      if d2 < RADIUS_ATM * RADIUS_ATM and math.abs(z - p[3]) < 2.0 then dekat = dekat or "ATM" end
    end
  end
  pindaiAtmProp(x, y, z)
  for _, p in ipairs(atmProp) do
    local dx, dy = x - p[1], y - p[2]
    local d = math.sqrt(dx * dx + dy * dy)
    if d < RADIUS_PROP and math.abs(z - p[3]) < 2.5 then dekat = dekat or "ATM" end
  end
  return dekat
end

CreateThread(function()
  local dulu, blipCek = false, 0
  while true do
    if aktif() then
      if not dulu then
        dulu = true
        saldo = (ROLEPLAY.bankAwal and ROLEPLAY.bankAwal()) or 0
        transfer = nil
        log("bank: dimuat saldo=" .. saldo)
        BANK.dimuat = true                    -- dibaca pajak.lua
      end
      if not blipBankLengkap() and GetGameTimer() >= blipCek then
        blipCek = GetGameTimer() + 3000
        pasangBlipBank()
      end
      if transfer and GetGameTimer() - transfer.at > TUNGGU_TF_MS then   -- teman tidak membalas: kembalikan
        BANK.tambah(transfer.n)
        pesan("gagal", string.format(S.m_tf_gagal, uang(transfer.n)))
        transfer = nil
      end
      if sekarat() then
        if ui then tutupMenu() end
      elseif ui then
        jalankanUI()
      elseif not (JOB and JOB.menuTerbuka and JOB.menuTerbuka()) and not (INVENTORY and INVENTORY.terbuka and INVENTORY.terbuka()) then
        local tempat = titikDekat()
        if tempat then
          N.DISABLE_CONTROL_ACTION(0, 23, true)
          teks(tempat == "BANK" and "[D-pad Kanan] Akses Bank" or "[D-pad Kanan] Pakai ATM", 0.5, 0.9, 0.42, 255)
          if AKSI and AKSI.tekan() then CreateThread(function() bukaBank(tempat) end) end
        end
      end
    elseif dulu then
      dulu, ui, alert, transfer = false, nil, nil, nil
      BANK.dimuat = false
      saldo = 0
      for _, b in ipairs(blipBank) do
        if b and ya(N.DOES_BLIP_EXIST(b)) then hapusBlipAman(b) end
        if b then BLIP_AMAN[b] = nil end
      end
      blipBank = {}
    end
    Wait(0)
  end
end)
