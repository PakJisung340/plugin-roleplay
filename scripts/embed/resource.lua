-- resource.lua: resource server (kendaraan custom).
-- Daftar kendaraan diunduh dari relay.py (resources/*/resource.cfg) otomatis saat masuk Roleplay,
-- dan diperiksa ulang tiap 30 detik. Paket "R" dibaca oleh roleplay.lua lalu diteruskan ke sini.
--
-- Catatan: yang diunduh hanya RESEP (model, warna, tuning, plat). Model addon harus sudah terpasang
-- di game pemain; kalau belum, kendaraan itu ditolak dengan pesan, bukan crash.

local N = Native

RESOURCE = { kendaraan = {}, versi = 0 }      -- versi naik tiap daftar diperbarui (dipakai menu admin)

local ULANG_MS, CEK_MS, MAKS_POTONG = 700, 30000, 200
local pasang                                  -- versi resource yang sudah terpasang
local unduh                                   -- unduhan berjalan: { ver, total, bagian = {}, punya }
local lastReq, lastCek = 0, 0

local function truthy(v) return v == true or (type(v) == "number" and v ~= 0) end
local function angka(s) local n = tonumber(s); return n and math.tointeger(n) end

local function daftarAngka(s)
  local t = {}
  for w in (s or ""):gmatch("[^,]+") do
    local n = angka(w)
    if n then t[#t + 1] = n end
  end
  return t
end

-- satu baris "kendaraan kunci=nilai ..." jadi tabel; nil kalau tidak lengkap
local function bacaBaris(baris, resource)
  local t = {}
  for w in baris:gmatch("%S+") do t[#t + 1] = w end
  if t[1] ~= "kendaraan" then return nil end
  local k = {}
  for i = 2, #t do
    local kunci, nilai = t[i]:match("^([a-z0-9_]+)=(.+)$")
    if kunci then k[kunci] = nilai end
  end
  if not (k.id and k.model) then return nil end
  local d = { id = k.id, model = k.model, resource = resource,
              label = (k.label or k.id):gsub("_", " "), mod = {} }
  d.warna = daftarAngka(k.warna)
  d.acak = k.warna == "acak"                    -- warna=acak: warna baru tiap dimunculkan
  d.mutiara = daftarAngka(k.mutiara)
  d.neon = daftarAngka(k.neon)
  d.extra = k.extra and daftarAngka(k.extra) or nil
  d.roda, d.livery, d.jendela = angka(k.roda), angka(k.livery), angka(k.jendela)
  d.platindeks = angka(k.platindeks)
  d.harga = angka(k.harga)                      -- harga Rupiah, hanya ditampilkan di car dealer
  d.turbo = k.turbo == "1"
  if k.plat then d.plat = k.plat:gsub("_", " "):sub(1, 8) end
  for tipe, idx in (k.mod or ""):gmatch("(%d+):(%-?%d+)") do d.mod[tonumber(tipe)] = tonumber(idx) end
  return d
end

local function selesai()
  local bagian = {}
  for i = 0, unduh.total - 1 do bagian[#bagian + 1] = unduh.bagian[i] end
  local teks, ver = table.concat(bagian), unduh.ver
  local baru, resource = {}, "?"
  for baris in teks:gmatch("[^\n]+") do
    local nama = baris:match("^resource (%S+)$")
    if nama then resource = nama
    else
      local d = bacaBaris(baris, resource)
      if d then baru[#baru + 1] = d end
    end
  end
  RESOURCE.kendaraan = baru
  RESOURCE.versi = RESOURCE.versi + 1
  pasang, unduh = ver, nil
  log("resource: " .. #baru .. " kendaraan, versi " .. ver)
end

-- dipanggil roleplay.lua untuk tiap paket "R": "<versi> <nomor>/<total> <isi>"
function RESOURCE.paket(isi)
  local ver, i, total, bagian = isi:match("^(%x+) (%d+)/(%d+) (.*)$")
  i, total = tonumber(i), tonumber(total)
  if not (ver and i and total) or total < 1 or total > MAKS_POTONG or i >= total then return end
  if ver == pasang then return end                       -- sudah terbaru
  if not unduh or unduh.ver ~= ver or unduh.total ~= total then
    unduh = { ver = ver, total = total, bagian = {}, punya = 0 }   -- versi berubah di tengah jalan: ulang
  end
  if not unduh.bagian[i] then unduh.bagian[i] = bagian; unduh.punya = unduh.punya + 1 end
  lastReq = 0                                            -- langsung minta potongan berikutnya
  if unduh.punya == total then selesai() end
end

---------------------------------------------------------------- munculkan kendaraan
local function terapkan(v, d)
  N.SET_VEHICLE_MOD_KIT(v, 0)
  if d.roda then N.SET_VEHICLE_WHEEL_TYPE(v, d.roda) end     -- sebelum mod velg
  if d.warna[1] then N.SET_VEHICLE_COLOURS(v, d.warna[1], d.warna[2] or d.warna[1]) end
  if d.mutiara[1] then N.SET_VEHICLE_EXTRA_COLOURS(v, d.mutiara[1], d.mutiara[2] or 0) end
  if d.acak then
    local w = math.random(0, 160)
    N.SET_VEHICLE_COLOURS(v, w, w)
    N.SET_VEHICLE_EXTRA_COLOURS(v, w, d.mutiara[2] or 0)    -- mutiara ikut warna baru, warna velg tetap
  end
  for tipe, idx in pairs(d.mod) do
    local n = N.GET_NUM_VEHICLE_MODS(v, tipe) or 0
    if idx >= -1 and idx < n then N.SET_VEHICLE_MOD(v, tipe, idx, false) end
  end
  if d.turbo then N.TOGGLE_VEHICLE_MOD(v, 18, true) end
  if d.livery then N.SET_VEHICLE_LIVERY(v, d.livery) end
  if d.plat then N.SET_VEHICLE_NUMBER_PLATE_TEXT(v, d.plat) end
  if d.platindeks then N.SET_VEHICLE_NUMBER_PLATE_TEXT_INDEX(v, d.platindeks) end
  if d.jendela then N.SET_VEHICLE_WINDOW_TINT(v, d.jendela) end
  if d.neon[3] then
    for sisi = 0, 3 do N.SET_VEHICLE_NEON_ENABLED(v, sisi, true) end
    N.SET_VEHICLE_NEON_COLOUR(v, d.neon[1], d.neon[2], d.neon[3])
  end
  if d.extra then
    local nyala = {}
    for _, e in ipairs(d.extra) do nyala[e] = true end
    for e = 1, 12 do
      if truthy(N.DOES_EXTRA_EXIST(v, e)) then N.SET_VEHICLE_EXTRA(v, e, nyala[e] and 0 or 1) end   -- 0 = nyala
    end
  end
end

RESOURCE.terapkan = terapkan                    -- dipakai vehicleshop.lua (preview Kendaraan Import)

-- samakan tampilan resource.cfg pada salinan kendaraan (layar pemain lain / keluar garasi), dicari dari hash model.
-- Teks plat dan warna acak tidak disentuh: keduanya datang dari sinkron / data garasi.
function RESOURCE.samakan(v, model)
  local h = (math.tointeger(model) or 0) & 0xFFFFFFFF
  for _, d in ipairs(RESOURCE.kendaraan or {}) do
    if (native.joaat(d.model) & 0xFFFFFFFF) == h then
      local s = {}
      for k, n in pairs(d) do s[k] = n end
      s.plat = nil
      if d.acak then s.acak, s.warna, s.mutiara = false, {}, {} end
      pcall(terapkan, v, s)
      return
    end
  end
end

-- harus dipanggil dari thread yang boleh Wait(). return true, kendaraan | false, pesan galat
function RESOURCE.munculkan(d)
  local me = N.PLAYER_PED_ID()
  local model = native.joaat(d.model)
  if not truthy(N.IS_MODEL_IN_CDIMAGE(model)) then return false, "model belum terpasang di game ini" end
  N.REQUEST_MODEL(model)
  local t = GetGameTimer()
  while not truthy(N.HAS_MODEL_LOADED(model)) do
    if GetGameTimer() - t > 6000 then return false, "model gagal dimuat" end
    Wait(0)
  end
  local x, y, z = N.GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS(me, 0.0, 5.0, 0.0)
  local v = N.CREATE_VEHICLE(model, x, y, z, N.GET_ENTITY_HEADING(me), false, false, false)
  N.SET_MODEL_AS_NO_LONGER_NEEDED(model)
  if not v or v == 0 then return false, "kendaraan gagal dibuat" end
  N.SET_ENTITY_AS_MISSION_ENTITY(v, true, true)             -- supaya tidak disapu pembersih traffic
  terapkan(v, d)
  N.SET_VEHICLE_ON_GROUND_PROPERLY(v, 5.0)
  N.SET_PED_INTO_VEHICLE(me, v, -1)
  return true, v
end

---------------------------------------------------------------- unduh
CreateThread(function()
  while true do
    local now = GetGameTimer()
    if ROLEPLAY and ROLEPLAY.aktif() and ROLEPLAY.kirimResource then
      if now - lastReq >= ULANG_MS then
        if unduh then                                       -- minta potongan pertama yang belum datang
          for i = 0, unduh.total - 1 do
            if not unduh.bagian[i] then lastReq = now; ROLEPLAY.kirimResource(i); break end
          end
        elseif not pasang or now - lastCek >= CEK_MS then  -- belum punya, atau cek versi berkala
          lastReq, lastCek = now, now
          ROLEPLAY.kirimResource(0)
        end
      end
    elseif pasang or unduh then                             -- keluar dari Roleplay: bersihkan
      pasang, unduh = nil, nil
      RESOURCE.kendaraan = {}
      RESOURCE.versi = RESOURCE.versi + 1
    end
    Wait(0)
  end
end)

---------------------------------------------------------------- tes pack DLC (HANYA aktif kalau file flag ada)
-- Buat /data/GoldHEN/scripthook/cinema/dlc_test.txt (BUKAN folder Roleplay: native.readfile hanya memetakan nama "mabar_*" ke Roleplay) berisi:
--   baris 1: awalan path pack, berakhir "/", contoh /data/GoldHEN/Roleplay/dlc/uji/   (di dalamnya harus ada dlc.rpf)
--   baris 2 (opsional): kata "proses" -> setelah pack diterima, daftar pack juga diproses (mount + setup2.xml)
-- Tahap 1 hanya mendaftarkan pack. Tahap 2 (proses) adalah yang berisiko crash kalau dlc.rpf bukan format PS4 yang benar.
-- Setiap langkah dicatat ke roleplay.log dengan awalan "dlc:". Dijalankan sekali per proses game.
CreateThread(function()
  local isi = native.readfile("dlc_test")
  if not isi or isi == "" then return end                              -- tidak ada flag: tidak melakukan apa-apa
  local awalan = isi:match("^%s*(%S+)")
  local proses = isi:match("\n%s*proses") ~= nil
  log("dlc: flag tes ada, awalan=" .. tostring(awalan) .. (proses and ", dengan proses" or ", hanya daftar"))
  while not (ROLEPLAY and ROLEPLAY.aktif()) do Wait(500) end           -- tunggu masuk Roleplay
  Wait(8000)                                                            -- beri waktu game selesai memuat
  local ok, pesan = native.dlc_tambah(awalan)
  log("dlc: tambah -> " .. tostring(ok) .. " | " .. tostring(pesan))
  native.notify("dlc tambah: " .. tostring(pesan))
  if ok and proses then
    Wait(3000)
    log("dlc: memproses daftar pack (kalau game mati setelah baris ini, penyebabnya ProcessList / format dlc.rpf)")
    local ok2, pesan2 = native.dlc_proses()
    log("dlc: proses -> " .. tostring(ok2) .. " | " .. tostring(pesan2))
    native.notify("dlc proses: " .. tostring(pesan2))
  end
end)
