-- tato.lua: port xnTattoos (ESX) untuk PS4, aktif selama mode Roleplay. Data tato: tato_data.lua (dibuat tools/embed_tato.py).
--
-- Isi xnTattoos yang dibawa:
--   * 6 toko tato (Config.Shops) dengan ikon peta (sprite 75, warna 1, skala 0.8) dan satu NPC penato (U_M_Y_Tattoo_01) di tiap toko.
--   * Kategori tubuh: Kepala, Kaki kiri, Lengan kiri, Kaki kanan, Badan, Lengan kanan; tiap tato bisa dilihat dulu (pratinjau) sebelum dibeli.
--   * Kamera mengitari bagian tubuh yang dipilih (L1 ganti sudut). Karakter dilepas bajunya selama di toko (GetNaked), baju kembali saat keluar.
--   * Harga = ceil(Price / 20), minimal 100 (sama dengan aslinya). Beli = X pada tato yang belum dimiliki, hapus = X pada tato yang sudah dimiliki.
--
-- Perbedaan dari xnTattoos asli:
--   * NUI / JayMenu / qtarget -> menu kotak (seperti toko_baju.lua); D-pad KANAN di depan NPC.
--   * Uang = uang tunai job.lua (JOB.uang). Database MySQL users.tattoos -> database PC (relay.py): baris "tato=12,45,..." di data karakter
--     (isinya NOMOR tato di tato_data.lua), maksimal MAKS_TATO tato karena paket UDP database dibatasi 1500 byte.
--   * Tanpa "opacity" (menumpuk tato yang sama berkali-kali agar lebih pekat).
--   * SINKRON ANTAR PEMAIN: daftar tato dikirim ke relay (paket "t", seperti paket tampilan "V") dan dipasang di ped pemain lain.
--
-- Skrip lain:  TATO.terbuka()   TATO.pasangPemain(ped, model, raw)   TATO.pasangUlang()

local N = Native
local DATA = TATO_DATA
if not DATA then log("tato: tato_data.lua belum dimuat, script dihentikan") return end

---------------------------------------------------------------- pengaturan
local MAKS_TATO     = 20       -- batas tato per pemain (paket UDP database 1500 byte)
local JARAK_AKSI    = 1.8
local JARAK_MUNCUL  = 110.0
local JARAK_HILANG  = 160.0
local MODEL_NPC     = "u_m_y_tattoo_01"
local SKENARIO      = "WORLD_HUMAN_STAND_IMPATIENT_UPRIGHT"
local KIRIM_MS      = 3000     -- kirim ulang daftar tatoku ke pemain lain paling jarang tiap ini (sama dengan SKIN_MS roleplay.lua)
local ALAMAT_LABEL  = 0x9DCEE0 -- GET_FILENAME_FOR_AUDIO_CONVERSATION (= GetLabelText), alamat build 1.57 (velora_names.h)

-- x, y, z = titik ikon peta (Config.Shops); nx, ny, nz, h = tempat NPC berdiri (lokasiTatto di client.lua)
local TOKO = {
  { x = 1322.6,  y = -1651.9, z = 51.2, nx = 1321.87,  ny = -1654.22, nz = 51.30, h = 336.2 },
  { x = -1153.6, y = -1425.6, z = 4.9,  nx = -1155.05, ny = -1427.69, nz = 4.0,   h = 335.64 },
  { x = 322.1,   y = 180.4,   z = 103.5, nx = 324.59,  ny = 180.74,   nz = 102.6, h = 117.07 },
  { x = -3170.0, y = 1075.0,  z = 20.8, nx = -3170.07, ny = 1077.92,  nz = 19.8,  h = 203.78 },
  { x = 1864.6,  y = 3747.7,  z = 33.0, nx = 1864.6,   ny = 3747.7,   nz = 32.0,  h = 77.18 },
  { x = -293.7,  y = 6200.0,  z = 31.4, nx = -293.7,   ny = 6200.0,   nz = 30.4,  h = 244.05 },
}

-- urutan sama dengan ZONA di tools/embed_tato.py (Config.TattooCats): nama, sudut kamera (offset dari ped), titik yang dilihat
local ZONA = {
  { "Kepala",      { {0.0, 0.7, 0.7}, {0.7, 0.0, 0.7}, {0.0, -0.7, 0.7}, {-0.7, 0.0, 0.7} }, {0.0, 0.0, 0.5} },
  { "Kaki kiri",   { {-0.2, 0.7, -0.7}, {-0.7, 0.0, -0.7}, {-0.2, -0.7, -0.7} },             {-0.2, 0.0, -0.6} },
  { "Lengan kiri", { {-0.4, 0.5, 0.2}, {-0.7, 0.0, 0.2}, {-0.4, -0.5, 0.2} },                {-0.2, 0.0, 0.2} },
  { "Kaki kanan",  { {0.2, 0.7, -0.7}, {0.7, 0.0, -0.7}, {0.2, -0.7, -0.7} },                {0.2, 0.0, -0.6} },
  { "Badan",       { {0.0, 0.7, 0.2}, {0.0, -0.7, 0.2} },                                    {0.0, 0.0, 0.2} },
  { "Lengan kanan",{ {0.4, 0.5, 0.2}, {0.7, 0.0, 0.2}, {0.4, -0.5, 0.2} },                   {0.2, 0.0, 0.2} },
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
local function signed(h) return h >= 0x80000000 and h - 0x100000000 or h end

local MODEL_PRIA   = native.joaat("mp_m_freemode_01")
local MODEL_WANITA = native.joaat("mp_f_freemode_01")
-- return true (pria), false (wanita), nil (bukan karakter freemode: tato tidak dipasang)
local function jenisModel(model)
  local m = signed(model & 0xFFFFFFFF)
  if m == signed(MODEL_PRIA) then return true end
  if m == signed(MODEL_WANITA) then return false end
  return nil
end

local function rupiah(n)
  local s = tostring(math.floor(n or 0)):reverse():gsub("(%d%d%d)", "%1."):reverse()
  return "$" .. (s:gsub("^%.", ""))
end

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

-- harga di xnTattoos: math.ceil(Price / 20), kalau hasilnya 0 jadi 100
local function harga(idx)
  local e = DATA.daftar[idx]
  local p = math.ceil((e and e[6] or 0) / 20)
  return p == 0 and 100 or p
end

TATO = {}
local sibuk = false
function TATO.terbuka() return sibuk end

---------------------------------------------------------------- tato milikku + pemasangan ke ped
local dimiliki = {}                 -- daftar nomor tato milikku, urutan beli
local dimuat = false                -- true setelah dimuat dari database

local hashCache = {}
local function hash(s)
  local h = hashCache[s]
  if not h then h = native.joaat(s); hashCache[s] = h end
  return h
end

-- pasang daftar tato ke ped (hapus semua dulu, supaya tidak menumpuk), plus satu tato pratinjau
local function pasang(ped, daftar, pria, pratinjau)
  N.CLEAR_PED_DECORATIONS(ped)
  local function satu(idx)
    local e = DATA.daftar[idx]
    if not e then return end
    local h = pria and e[4] or e[5]
    if h ~= "" then N.ADD_PED_DECORATION_FROM_HASHES(ped, hash(DATA.koleksi[e[2]]), hash(h)) end
  end
  for _, idx in ipairs(daftar) do satu(idx) end
  if pratinjau then satu(pratinjau) end
end

local function pasangDiri()
  local ped = me()
  local pria = jenisModel(N.GET_ENTITY_MODEL(ped))
  if pria == nil then return end
  pasang(ped, dimiliki, pria)
end

-- "12,45,300" atau "-" -> daftar nomor yang sah (maks MAKS_TATO)
local function urai(raw)
  local t = {}
  for n in tostring(raw or ""):gmatch("%d+") do
    local idx = math.tointeger(tonumber(n))
    if idx and DATA.daftar[idx] and #t < MAKS_TATO then t[#t + 1] = idx end
  end
  return t
end

-- dipanggil roleplay.lua untuk ped pemain lain: raw = isi paket "t"
function TATO.pasangPemain(ped, model, raw)
  local pria = jenisModel(model)
  if pria == nil then return end
  pasang(ped, urai(raw), pria)
end

-- dipanggil roleplay.lua setelah baju / seragam diganti: tato dipasang lagi (tidak saat di toko, di sana tato diatur menu)
function TATO.pasangUlang()
  if dimuat and not sibuk then pcall(pasangDiri) end
end

---------------------------------------------------------------- kirim ke pemain lain (sinkron)
local kirimRaw, kirimAt = nil, -100000
local function kirim(paksa)
  if not (aktif() and ROLEPLAY.id()) then return end
  local raw = #dimiliki > 0 and table.concat(dimiliki, ",") or "-"
  local now = GetGameTimer()
  if not paksa and raw == kirimRaw and now - kirimAt < KIRIM_MS then return end
  kirimRaw, kirimAt = raw, now
  native.udp_send("MABAR1t" .. ROLEPLAY.id() .. " " .. raw)
end

local function simpan()
  if ROLEPLAY.simpanTato then ROLEPLAY.simpanTato(dimiliki) end
  kirim(true)
end

local function punya(idx)
  for i, v in ipairs(dimiliki) do if v == idx then return i end end
end

---------------------------------------------------------------- blip (ikon peta toko tato)
local blips = {}
local blipCek = 0

local function buatBlip(t)
  local b = N.ADD_BLIP_FOR_COORD(t.x, t.y, t.z)
  N.SET_BLIP_SPRITE(b, 75)
  N.SET_BLIP_DISPLAY(b, 4)
  N.SET_BLIP_SCALE(b, 0.8)
  N.SET_BLIP_COLOUR(b, 1)
  N.SET_BLIP_AS_SHORT_RANGE(b, true)
  N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME("Toko Tato")
  N.END_TEXT_COMMAND_SET_BLIP_NAME(b)
  if BLIP_AMAN then BLIP_AMAN[b] = true end
  return b
end

-- REMOVE_BLIP menerima POINTER ke handle blip (lihat job.lua); handle langsung = crash.
local bufBlip = native.alloc(4)
local function hapusBlip(b)
  if b and ya(N.DOES_BLIP_EXIST(b)) then
    native.poke(bufBlip, "i32", b)
    N.REMOVE_BLIP(bufBlip)
  end
  if b and BLIP_AMAN then BLIP_AMAN[b] = nil end
end

local function blipLengkap()
  if #blips < #TOKO then return false end
  for _, b in ipairs(blips) do
    if not (b and ya(N.DOES_BLIP_EXIST(b))) then return false end
  end
  return true
end

local function pasangBlip()
  for _, b in ipairs(blips) do hapusBlip(b) end
  blips = {}
  for i, t in ipairs(TOKO) do blips[i] = buatBlip(t) end
end

-- Blip bawaan game ("Tattoo Parlor", sprite 75) disembunyikan karena sudah ada ikon tato merah milik skrip ini.
-- Blip milik skrip ada di BLIP_AMAN, jadi tidak ikut disembunyikan. Dicek tiap 1 detik (skrip toko bawaan bisa menyalakannya lagi).
local function sembunyikanBlipBawaan()
  local b = N.GET_FIRST_BLIP_INFO_ID(75)
  local n = 0
  while b and b ~= 0 and ya(N.DOES_BLIP_EXIST(b)) and n < 100 do
    if not (BLIP_AMAN and BLIP_AMAN[b]) then
      N.SET_BLIP_DISPLAY(b, 0)
      N.SET_BLIP_ALPHA(b, 0)
    end
    b, n = N.GET_NEXT_BLIP_INFO_ID(75), n + 1
  end
end

CreateThread(function()
  while true do
    if aktif() then pcall(sembunyikanBlipBawaan) end
    Wait(1000)
  end
end)

---------------------------------------------------------------- NPC penato (dibuat hanya saat pemain dekat)
local bufPed = native.alloc(4)

local function hapusNpc(t)
  if ada(t.ped) then
    N.SET_ENTITY_AS_MISSION_ENTITY(t.ped, true, true)
    native.poke(bufPed, "i32", t.ped)
    N.DELETE_PED(bufPed)
  end
  t.ped = nil
end

local function buatNpc(t)
  local model = native.joaat(MODEL_NPC)
  if not ya(N.IS_MODEL_IN_CDIMAGE(model)) then return end
  N.REQUEST_MODEL(model)
  local w = GetGameTimer()
  while not ya(N.HAS_MODEL_LOADED(model)) and GetGameTimer() - w < 5000 do Wait(0) end
  if not ya(N.HAS_MODEL_LOADED(model)) then return end
  local p = N.CREATE_PED(1, model, t.nx, t.ny, t.nz, t.h, false, false)   -- false = hanya ada di PS4 ini (lokal)
  N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
  if not ada(p) then return end
  N.SET_PED_COMBAT_ATTRIBUTES(p, 46, true)
  N.SET_PED_FLEE_ATTRIBUTES(p, 0, false)
  N.SET_BLOCKING_OF_NON_TEMPORARY_EVENTS(p, true)
  N.SET_ENTITY_AS_MISSION_ENTITY(p, true, true)
  N.SET_ENTITY_INVINCIBLE(p, true)
  N.FREEZE_ENTITY_POSITION(p, true)
  N.TASK_START_SCENARIO_IN_PLACE(p, SKENARIO, 0, true)
  t.ped = p
end

---------------------------------------------------------------- nama tato (GetLabelText dari teks "TAT_MNU"; kalau gagal: "Tato <nomor>")
local teksSiap = false
local labelCache = {}

local function muatTeks()
  N.REQUEST_ADDITIONAL_TEXT("TAT_MNU", 9)
  local w = GetGameTimer()
  while not ya(N.HAS_ADDITIONAL_TEXT_LOADED(9)) and GetGameTimer() - w < 3000 do Wait(0) end
  teksSiap = ya(N.HAS_ADDITIONAL_TEXT_LOADED(9))
end

local function label(idx)
  local c = labelCache[idx]
  if c then return c end
  local e = DATA.daftar[idx]
  local t
  if teksSiap and e then
    local ok, r = pcall(Velora.invoke, ALAMAT_LABEL, "string", e[3])
    if ok and type(r) == "string" and r ~= "" and r ~= "NULL" then t = r:gsub("[^%w _%-%.]", ""):sub(1, 28) end
  end
  if not t or t == "" then t = "Tato " .. idx end
  labelCache[idx] = t
  return t
end

---------------------------------------------------------------- menu
local function gambarMenu(judul, label_, sel)
  local n = #label_
  N.DRAW_RECT(0.17, 0.5, 0.30, 0.1 + n * 0.05, 15, 15, 15, 210)
  teks(judul, 0.17, 0.5 - (0.1 + n * 0.05) / 2 + 0.008, 0.50, 255)
  for i, lb in ipairs(label_) do
    local y = 0.5 - (n * 0.05) / 2 + (i - 1) * 0.05 + 0.02
    local pilih = i == sel
    if pilih then N.DRAW_RECT(0.17, y + 0.018, 0.29, 0.045, 240, 240, 240, 255) end
    teks(lb, 0.17, y, 0.36, pilih and 10 or 230)
  end
end

-- menu yang ditunggu: return nomor pilihan (X), 0 kalau batal (O) / sekarat / keluar roleplay
local function tanya(judul, label_)
  local sel, buka = 1, GetGameTimer()
  while true do
    if not aktif() or sekarat() then return 0 end
    N.DISABLE_ALL_CONTROL_ACTIONS(0)
    N.HIDE_HUD_AND_RADAR_THIS_FRAME()
    if tekan(172) then sel = (sel - 2) % #label_ + 1 end
    if tekan(173) then sel = sel % #label_ + 1 end
    gambarMenu(judul, label_, sel)
    if GetGameTimer() - buka > 200 then            -- tekanan X dari menu sebelumnya jangan ikut terhitung
      if tekan(202) then return 0 end
      if tekan(201) then return sel end
    end
    Wait(0)
  end
end

-- beli / hapus tato idx (X di daftar). return true kalau daftar berubah
local function beliAtauHapus(idx)
  local i = punya(idx)
  if i then
    table.remove(dimiliki, i)
    simpan()
    lapor("Kamu menghapus tato\n" .. label(idx))
    return true
  end
  if #dimiliki >= MAKS_TATO then
    lapor("Tato sudah penuh (maks " .. MAKS_TATO .. ")\nhapus satu tato dulu")
    return false
  end
  local h = harga(idx)
  local uang = (JOB and JOB.uang and JOB.uang()) or 0
  if uang < h then
    lapor("Uang tidak cukup untuk tato ini\nHarga " .. rupiah(h))
    return false
  end
  JOB.kurangUang(h)
  dimiliki[#dimiliki + 1] = idx
  simpan()
  lapor("Kamu membeli tato\n" .. label(idx) .. " seharga " .. rupiah(h))
  return true
end

-- daftar tato satu bagian tubuh, dengan pratinjau di ped dan kamera yang mengitari bagian itu
local function menuZona(zi, pria)
  local daftar = {}
  for idx, e in ipairs(DATA.daftar) do
    if e[1] == zi and (pria and e[4] or e[5]) ~= "" then daftar[#daftar + 1] = idx end
  end
  if #daftar == 0 then lapor("Tidak ada tato di bagian ini") return end

  local ped = me()
  local z = ZONA[zi]
  local sel, sudut, buka = 1, 1, GetGameTimer()
  local x, y, zz = N.GET_ENTITY_COORDS(ped, true)
  local cam = N.CREATE_CAM_WITH_PARAMS("DEFAULT_SCRIPTED_CAMERA", x, y, zz, 0.0, 0.0, 0.0, 45.0, true, 2)
  N.RENDER_SCRIPT_CAMS(true, true, 500, true, true)

  local function arahkanKamera()
    local c, t = z[2][sudut], z[3]
    local cx, cy, cz = N.GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS(ped, c[1] + 0.0, c[2] + 0.0, c[3] + 0.0)
    local tx, ty, tz = N.GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS(ped, t[1] + 0.0, t[2] + 0.0, t[3] + 0.0)
    N.SET_CAM_COORD(cam, cx, cy, cz)
    N.POINT_CAM_AT_COORD(cam, tx, ty, tz)
  end
  arahkanKamera()

  local ok, err = pcall(function()
    local terlihat = -1                          -- tato yang sedang dipratinjau (nomor di daftar tato), -1 = belum
    local kotor = true                           -- true = pratinjau perlu dipasang ulang
    while true do
      if not aktif() or sekarat() then return end
      N.DISABLE_ALL_CONTROL_ACTIONS(0)
      N.HIDE_HUD_AND_RADAR_THIS_FRAME()

      local lama = sel
      if tekan(172) then sel = (sel - 2) % #daftar + 1 end
      if tekan(173) then sel = sel % #daftar + 1 end
      if tekan(174) then sel = math.max(1, sel - 10) end
      if tekan(175) then sel = math.min(#daftar, sel + 10) end
      if sel ~= lama then kotor = true end
      if tekan(205) then                           -- L1: ganti sudut kamera
        sudut = sudut % #z[2] + 1
        arahkanKamera()
      end

      local idx = daftar[sel]
      if kotor or terlihat ~= idx then
        terlihat, kotor = idx, false
        pasang(ped, dimiliki, pria, (not punya(idx)) and idx or nil)   -- yang sudah dimiliki sudah terlihat, tidak perlu ditambah lagi
      end

      if GetGameTimer() - buka > 400 then
        if tekan(202) then return end
        if tekan(201) and beliAtauHapus(idx) then kotor = true end
      end

      -- tampilan daftar
      N.DRAW_RECT(0.17, 0.5, 0.30, 0.72, 15, 15, 15, 210)
      teks(z[1], 0.17, 0.16, 0.7, 255)
      local awal = math.max(1, math.min(sel - 5, #daftar - 10))
      for i = awal, math.min(awal + 10, #daftar) do
        local ix, yy = daftar[i], 0.245 + (i - awal) * 0.049
        local on = i == sel
        if on then N.DRAW_RECT(0.17, yy + 0.018, 0.29, 0.045, 240, 240, 240, 255) end
        local sisi = punya(ix) and "  [DIPASANG]" or ("  " .. rupiah(harga(ix)))
        teks(label(ix) .. sisi, 0.17, yy, 0.36, on and 10 or 230)
      end
      teks(sel .. " / " .. #daftar .. "   Tato milikmu: " .. #dimiliki .. "/" .. MAKS_TATO .. "   Uang: " .. rupiah((JOB and JOB.uang and JOB.uang()) or 0),
           0.17, 0.80, 0.30, 255)
      teks("Atas/bawah: pilih   Kiri/kanan: loncat 10   L1: sudut kamera   X: beli / hapus   O: kembali", 0.5, 0.93, 0.38, 255)
      Wait(0)
    end
  end)

  N.RENDER_SCRIPT_CAMS(false, true, 500, true, true)
  N.DESTROY_CAM(cam, false)
  pcall(pasang, ped, dimiliki, pria)               -- hapus pratinjau, kembalikan ke tato milikku
  if not ok then error(err, 0) end
end

-- GetNaked: lepas pakaian selama di toko supaya tato terlihat. HANYA tampilan di ped: data pakaian karakter (curSkin) tidak
-- disentuh, jadi simpanan database saat beli tato tetap berisi pakaian asli. Yang dikembalikan = yang benar-benar dipakai.
local KOMPONEN = { 1, 3, 4, 5, 6, 7, 8, 9, 10, 11 }   -- topeng, lengan, celana, tas, sepatu, kalung, kaus, rompi, stiker, baju
local PROP     = { 0, 1, 6 }                           -- topi, kacamata, jam

local function catatPakaian(ped)
  local c = { komp = {}, prop = {} }
  for _, k in ipairs(KOMPONEN) do
    c.komp[k] = { N.GET_PED_DRAWABLE_VARIATION(ped, k), N.GET_PED_TEXTURE_VARIATION(ped, k) }
  end
  for _, k in ipairs(PROP) do
    local d = N.GET_PED_PROP_INDEX(ped, k)
    c.prop[k] = { d, d >= 0 and N.GET_PED_PROP_TEXTURE_INDEX(ped, k) or 0 }
  end
  return c
end

local function telanjang(ped, pria)
  local pakai = pria and { [8] = 15, [3] = 15, [11] = 91, [4] = 18, [6] = 5 }
                      or { [8] = 6,  [3] = 24, [11] = 15, [4] = 18, [6] = 5 }
  for _, k in ipairs(KOMPONEN) do N.SET_PED_COMPONENT_VARIATION(ped, k, pakai[k] or 0, 0, 2) end
  for _, k in ipairs(PROP) do N.CLEAR_PED_PROP(ped, k) end
end

local function pakaiLagi(ped, c)
  for _, k in ipairs(KOMPONEN) do N.SET_PED_COMPONENT_VARIATION(ped, k, c.komp[k][1], c.komp[k][2], 2) end
  for _, k in ipairs(PROP) do
    local d, t = c.prop[k][1], c.prop[k][2]
    if d >= 0 then N.SET_PED_PROP_INDEX(ped, k, d, t, true) else N.CLEAR_PED_PROP(ped, k) end
  end
end

local function bukaToko()
  if sibuk then return end
  if not (ROLEPLAY.siap and ROLEPLAY.siap()) then lapor("Karakter belum siap") return end
  if ROLEPLAY.berseragam and ROLEPLAY.berseragam() then lapor("Lepas seragam kerja dulu\nduty OFF di ruang ganti") return end
  if ya(N.IS_PED_IN_ANY_VEHICLE(me(), false)) then lapor("Turun dari kendaraan dulu") return end
  local ped = me()
  local pria = jenisModel(N.GET_ENTITY_MODEL(ped))
  if pria == nil then lapor("Karakter ini tidak bisa ditato") return end

  sibuk = true
  local asli                                       -- pakaian yang sedang dipakai, dicatat sebelum dilepas
  local ok, err = pcall(function()
    muatTeks()
    N.FREEZE_ENTITY_POSITION(ped, true)
    asli = catatPakaian(ped)
    telanjang(ped, pria)
    pasang(ped, dimiliki, pria)
    local nama = {}
    for i, z in ipairs(ZONA) do nama[i] = z[1] end
    while true do
      local p = tanya("Toko tato", nama)
      if p == 0 then break end
      menuZona(p, pria)
    end
  end)
  -- selalu dijalankan, walau menu galat: baju kembali, kamera lepas, karakter tidak beku
  N.RENDER_SCRIPT_CAMS(false, false, 0, true, true)
  N.FREEZE_ENTITY_POSITION(ped, false)
  if asli then pcall(pakaiLagi, me(), asli) end
  pcall(N.CLEAR_ADDITIONAL_TEXT, 9, true)
  teksSiap = false
  sibuk = false
  pcall(pasangDiri)
  if not ok then
    log("tato: galat: " .. tostring(err))
    lapor("Toko tato gagal dijalankan")
  end
end

---------------------------------------------------------------- loop utama
-- tato milikku: dimuat dari database setelah karakter siap, dipasang ulang kalau ped / modelku berganti, dan dikirim ke pemain lain
CreateThread(function()
  local pedLama, modelLama
  while true do
    if aktif() and ROLEPLAY.siap and ROLEPLAY.siap() then
      if not dimuat then
        dimuat = true
        dimiliki = {}
        for i, idx in ipairs((ROLEPLAY.tatoAwal and ROLEPLAY.tatoAwal()) or {}) do
          if DATA.daftar[idx] and i <= MAKS_TATO then dimiliki[#dimiliki + 1] = idx end
        end
        pedLama = nil
        log("tato: " .. #dimiliki .. " tato dimuat")
      end
      if not sibuk then
        local ped = me()
        local model = N.GET_ENTITY_MODEL(ped)
        if ped ~= pedLama or model ~= modelLama then
          pedLama, modelLama = ped, model
          pcall(pasangDiri)
        end
        kirim(false)
      end
    elseif not aktif() and dimuat then
      dimuat, kirimRaw = false, nil                    -- keluar roleplay: muat ulang dari database waktu masuk lagi
    end
    Wait(500)
  end
end)

CreateThread(function()
  log("tato: script jalan")
  local bersih = true
  while true do
    local tunggu = 500
    if aktif() then
      bersih = false
      if not blipLengkap() and GetGameTimer() >= blipCek then
        blipCek = GetGameTimer() + 3000
        pasangBlip()
      end
      if not sibuk then
        local x, y, z = N.GET_ENTITY_COORDS(me(), true)
        local dekat
        local dibuat = false                           -- paling banyak satu NPC dibuat per putaran (hindari tersendat)
        for _, t in ipairs(TOKO) do
          local d = jarak3(x, y, z, t.nx, t.ny, t.nz + 1.0)
          if d < JARAK_MUNCUL then
            if not ada(t.ped) and not dibuat and GetGameTimer() >= (t.tunda or 0) then
              dibuat = true
              buatNpc(t)
              if not ada(t.ped) then t.tunda = GetGameTimer() + 8000 end
            end
          elseif d > JARAK_HILANG and t.ped then
            hapusNpc(t)
          end
          if d < JARAK_AKSI + 6.0 then tunggu = 0 end
          if d < JARAK_AKSI then dekat = t end
        end
        if dekat and not sekarat() then
          teks("D-pad KANAN: Pasang tato", 0.5, 0.90, 0.40, 255)
          if AKSI and AKSI.tekan() then CreateThread(bukaToko) end
        end
      end
    elseif not bersih then
      bersih = true                                    -- keluar roleplay: NPC dihapus, ikon peta dilepas
      sibuk = false
      for _, t in ipairs(TOKO) do pcall(hapusNpc, t) end
      for _, b in ipairs(blips) do pcall(hapusBlip, b) end
      blips = {}
    end
    Wait(tunggu)
  end
end)
