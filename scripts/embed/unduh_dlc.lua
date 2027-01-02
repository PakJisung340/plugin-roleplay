-- unduh_dlc.lua: unduh SEMUA paket DLC (dlc.rpf) yang ada di folder unduhan relay.py dan pasang.
-- Paket baru cukup ditaruh di folder server (unduhan/<nama>/dlc.rpf); tidak perlu mengubah skrip ini.
-- PS4 menanyakan daftar folder ke relay (nama khusus "_daftar") tiap CEK_MS, lalu mengunduh yang belum ada / berubah, satu per satu.
-- Cukup folder + dlc.rpf. Setelah dipasang, skrip menjalankan group GROUP_<NAMA> (didefinisikan di setup2.xml dlc.rpf).
-- Opsional unduhan/<nama>/info.txt:  dict=<texture dictionary untuk uji>  grup=<nama group lain>
-- Nama paket yang pernah dikenal dicatat di scripthook/cinema/dlc_daftar.txt, jadi paket yang sudah ada di PS4 tetap dipasang walau relay mati.
--
-- Server : taruh file di  <folder relay.py>/unduhan/<nama>/dlc.rpf
-- MODE "runtime" (bawaan, TANPA Orbx): disimpan di /data/GoldHEN/Roleplay/dlc/<nama>/dlc.rpf, lalu dipasang PRX ini saat game
--          berjalan lewat dlc_tambah() + dlc_proses() (setelah beberapa detik di dalam game, saat manajer DLC game sudah ada).
-- MODE "orbx": disimpan di /data/orbx/gta/rpf/dlc_addon/<nama>/dlc.rpf + baris <Item> otomatis ke /data/orbx/gta/dlclist.xml;
--          dimuat Orbx v1.4 saat game dijalankan (butuh orbx.prx terpasang).
-- Paket yang diperbarui saat paket lama sudah terpasang baru terpakai setelah game dijalankan ulang (engine tidak bisa melepas pack).
-- Versi paket dicatat di scripthook/cinema/dlc_<nama>_ver.txt.
-- Saklar darurat: buat file scripthook/cinema/dlc_off.txt -> script ini tidak melakukan apa pun.

local N = Native

local MODE = "runtime"                         -- "runtime" (tanpa Orbx) atau "orbx"
local TUNDA_PASANG_MS = 15000                   -- tunggu segini setelah Roleplay aktif sebelum dlc_tambah (manajer DLC game harus sudah ada)
local DAFTAR = { "kartu" }                      -- paket awal; sisanya ditemukan otomatis dari daftar server (dlc_daftar.txt)
local CEK_MS = 15000                            -- cek versi di server tiap segini (server berubah = unduh ulang)
local TICK_MS = 30                              -- jeda antar gelombang permintaan potongan
local GELOMBANG = 6                             -- potongan diminta per gelombang (~ 200 potongan/detik)
local TIMEOUT_MS = 20000                        -- unduhan tanpa kemajuan selama ini = dibatalkan, coba lagi nanti
local MAKS_POTONG = 67200
local FILE_POTONG = 1000                           -- ukuran potongan penuh dari relay.py (FILE_POTONG); offset tulis = nomor * ini
local WINDOW = 32                                  -- potongan yang boleh "menggantung" (diminta, belum datang) sekaligus; tunnel UDP membuang paket kalau dibanjiri
local RETRY_MS = 1500                              -- potongan yang belum datang segini lama diminta ulang

UNDUH_DLC = { terpasang = {}, versi = 0, tAktif = 0 }       -- terpasang[nama] = true setelah pack diterima engine; versi naik tiap ada yang terpasang

-- tahan = jaket 0 belum boleh dipasang (roleplay.lua). Awalnya benar kalau PS4 ini sudah mengenal paket "baju".
UNDUH_DLC.tahan = not native.readfile("dlc_off") and (native.readfile("dlc_daftar") or ""):find("baju", 1, true) ~= nil
local TAHAN_MAKS_MS, JEDA_LEPAS_MS = 90000, 5000      -- menyerah kalau pack gagal; jeda sesudah pack aktif
local JEDA_MAP_MS = 10000                             -- jeda sesudah pack selain pakaian aktif, sebelum loading ditutup

local st = {}   -- st[nama] = { lokal = crc hex tersimpan, mount = bool, coba = n, tCoba = ms, unduh = {...}, lastCek = ms }

local function berkasVer(nama) return "dlc_" .. nama .. "_ver" end

local dipasang = {}                             -- paket yang sudah diberikan ke engine sejak game dijalankan
local function tambahPaket(nama)                    -- daftarkan paket baru (dari server atau dlc_daftar.txt); true kalau baru
  if st[nama] then return false end
  if #DAFTAR >= 40 then return false end
  DAFTAR[#DAFTAR + 1] = nama
  st[nama] = { lokal = native.readfile(berkasVer(nama)), mount = dipasang[nama] == true, coba = 0, tCoba = -100000, lastCek = -100000 }
  return true
end

local function simpanDaftar()
  native.writefile("dlc_daftar", table.concat(DAFTAR, "\n"))
end

local DICT_UJI = { kartu = "kartu_id" }          -- dictionary yang harus termuat setelah paket aktif (untuk memastikan paket benar-benar bekerja)
local GRUP_AKTIF = { kartu = "GROUP_KARTU" }      -- content change set group di setup2.xml yang menyalakan isi paket saat runtime

local function dictAda(dict, ms)
  N.REQUEST_STREAMED_TEXTURE_DICT(dict, false)
  local t = GetGameTimer()
  while GetGameTimer() - t < ms do
    if N.HAS_STREAMED_TEXTURE_DICT_LOADED(dict) then return true end
    Wait(0)
  end
  return false
end

-- jumlah pakaian (drawable) per komponen di ped pemain sekarang; dipakai untuk membuktikan paket baju benar-benar menambah pakaian
local KOMPONEN_HITUNG = { 1, 3, 4, 6, 7, 8, 9, 10, 11 }      -- topeng, lengan, celana, sepatu, kalung, kaus dalam, rompi, dekal, baju
local function hitungPakaian()
  local ped = N.PLAYER_PED_ID()
  local t = {}
  for _, c in ipairs(KOMPONEN_HITUNG) do
    local ok, n = pcall(N.GET_NUMBER_OF_PED_DRAWABLE_VARIATIONS, ped, c)
    t[c] = (ok and tonumber(n)) or -1
  end
  return t
end
local function teksHitung(t)
  local a = {}
  for _, c in ipairs(KOMPONEN_HITUNG) do a[#a + 1] = "k" .. c .. "=" .. tostring(t[c]) end
  return table.concat(a, " ")
end

-- Setelah dlc_proses: kalau game belum menyalakan isi paket sendiri, jalankan group-nya lalu uji dictionary.
local function aktifkan(nama)
  local s = st[nama]
  s.perlu = nil
  if UNDUH_DLC.sibuk == nama then UNDUH_DLC.sibuk = nil end
  local dict, grup = DICT_UJI[nama], GRUP_AKTIF[nama]
  if not grup then grup = "GROUP_" .. nama:upper() end         -- default: group bernama GROUP_<NAMA> di setup2.xml
  if not dict and grup then               -- ada group tapi tidak ada dictionary uji: jalankan group langsung
    local ok, err = pcall(function() N.EXECUTE_CONTENT_CHANGESET_GROUP_FOR_ALL(native.joaat(grup)) end)
    log("roleplay unduh_dlc: group " .. grup .. " untuk " .. nama .. " -> " .. tostring(ok) .. " | " .. tostring(err))
    if nama:match("^baju") and s.hitung0 then
      Wait(1500)                                            -- beri waktu game membaca meta pakaian dari group
      local h1, tambah = hitungPakaian(), {}
      for _, c in ipairs(KOMPONEN_HITUNG) do
        if h1[c] > (s.hitung0[c] or 0) then tambah[#tambah + 1] = "k" .. c .. " +" .. (h1[c] - s.hitung0[c]) end
      end
      log("roleplay unduh_dlc: pakaian SESUDAH paket " .. nama .. ": " .. teksHitung(h1) .. " | " .. (#tambah > 0 and ("BERTAMBAH: " .. table.concat(tambah, ", ")) or "jumlah sama (normal untuk paket yang hanya mengganti tekstur bawaan)"))
    end
  end
  if dict then
    if dictAda(dict, 1500) then
      log("roleplay unduh_dlc: dictionary " .. dict .. " sudah termuat")
    elseif grup then
      log("roleplay unduh_dlc: dictionary " .. dict .. " belum ada, jalankan group " .. grup)
      local ok, err = pcall(function() N.EXECUTE_CONTENT_CHANGESET_GROUP_FOR_ALL(native.joaat(grup)) end)
      if not ok then log("roleplay unduh_dlc: EXECUTE_CONTENT_CHANGESET_GROUP_FOR_ALL galat: " .. tostring(err)) end
      Wait(1000)
      if dictAda(dict, 4000) then
        log("roleplay unduh_dlc: dictionary " .. dict .. " termuat")
      else
        log("roleplay unduh_dlc: dictionary " .. dict .. " TIDAK termuat - periksa content.xml, nama dictionary, dan folder platform di dlc.rpf")
        native.notify("dlc " .. nama .. ": dictionary tidak termuat")
        s.gagal = true
        return
      end
    end
  end
  UNDUH_DLC.terpasang[nama] = true
  UNDUH_DLC.versi = UNDUH_DLC.versi + 1
  -- layar loading ditahan dulu supaya game selesai membaca isi pack (map) sebelum pemain di-spawn
  local jeda = nama:match("^baju") and JEDA_LEPAS_MS or JEDA_MAP_MS
  UNDUH_DLC.lepasAt = math.max(UNDUH_DLC.lepasAt or 0, GetGameTimer() + jeda)
  native.notify("dlc " .. nama .. " aktif")
  -- paket pakaian (nama diawali "baju"): ped yang sudah ada belum tahu isinya, buat ulang model pemain supaya pakaian baru terbaca
  if nama:match("^baju") and ROLEPLAY and ROLEPLAY.segarkanPed then
    CreateThread(function()                              -- coba tiap 3 detik (belum bisa kalau di kendaraan / karakter belum siap)
      Wait(JEDA_LEPAS_MS + 500)                          -- tunggu jaket 0 dilepas dari tahanan dulu
      for coba = 1, 20 do
        local ok, hasil, alasan = pcall(ROLEPLAY.segarkanPed)
        log("roleplay unduh_dlc: segarkan ped untuk " .. nama .. " (coba " .. coba .. ") -> " .. tostring(ok) .. " | " .. tostring(hasil) .. " | " .. tostring(alasan))
        if ok and hasil == true then return end
        Wait(3000)
      end
    end)
  end
end

-- file dlc.rpf memang ada di PS4? (native lama tanpa dlc_ada: anggap ada)
local function fileAda(nama)
  local ok, ada = pcall(native.dlc_ada, nama, (MODE == "orbx") and "orbx" or nil)
  return (not ok) or ada == true
end

local function pasang(nama)
  local s = st[nama]
  if s.mount then return end
  local argMode = (MODE == "orbx") and "orbx" or nil
  local okAda, ada = pcall(native.dlc_ada, nama, argMode)
  if not okAda then log("roleplay unduh_dlc: native.dlc_ada tidak ada - PRX belum dibuild ulang dari shv_lua.c terbaru") s.mount = true return end
  if not ada then
    if not s.logBelum then s.logBelum = true; log("roleplay unduh_dlc: " .. nama .. " belum ada di PS4") end
    return
  end
  if MODE == "orbx" then
    s.mount = true
    log("roleplay unduh_dlc: " .. nama .. " ada di /data/orbx/gta/rpf/dlc_addon (dimuat game lewat Orbx saat boot)")
    UNDUH_DLC.terpasang[nama] = true
    return
  end
  -- VERIFIKASI: hanya paket yang ada di daftar VPS dan CRC-nya sama yang dipasang (s.dicek diisi paket() / selesai())
  if not (UNDUH_DLC.adaServer and UNDUH_DLC.adaServer[nama] and s.dicek) then return end
  -- MODE runtime: tunggu manajer DLC game, lalu tambah + proses (satu paket sekali jalan)
  if GetGameTimer() - UNDUH_DLC.tAktif < TUNDA_PASANG_MS then return end
  if UNDUH_DLC.sibuk and UNDUH_DLC.sibuk ~= nama then return end
  UNDUH_DLC.sibuk = nama
  if GetGameTimer() - s.tCoba < 5000 then return end
  s.tCoba, s.coba = GetGameTimer(), s.coba + 1
  if nama:match("^baju") and not s.hitung0 then s.hitung0 = hitungPakaian(); log("roleplay unduh_dlc: pakaian SEBELUM paket " .. nama .. ": " .. teksHitung(s.hitung0)) end
  local awalan = "/data/GoldHEN/Roleplay/dlc/" .. nama .. "/"
  local ok, pesan = native.dlc_tambah(awalan)
  log("roleplay unduh_dlc: tambah " .. nama .. " (coba " .. s.coba .. ") -> " .. tostring(ok) .. " | " .. tostring(pesan))
  if not ok then
    if s.coba >= 12 then s.mount, s.gagal = true, true; UNDUH_DLC.sibuk = nil; native.notify("dlc " .. nama .. ": gagal dipasang (" .. tostring(pesan) .. ")") end
    return
  end
  s.mount, dipasang[nama] = true, true
  log("roleplay unduh_dlc: memproses pack " .. nama .. " (kalau game mati setelah baris ini: periksa format dlc.rpf)")
  local ok2, pesan2 = native.dlc_proses()
  log("roleplay unduh_dlc: proses -> " .. tostring(ok2) .. " | " .. tostring(pesan2))
  if not ok2 then s.gagal = true; UNDUH_DLC.sibuk = nil return end
  s.perlu, s.tProses = true, GetGameTimer()                -- diaktifkan 1 detik lagi (aktifkan)
end

local function selesai(nama)
  local s = st[nama]
  local u = s.unduh
  s.unduh = nil
  -- potongan sudah ditulis satu per satu ke dlc.tmp (tidak ditumpuk di RAM Lua); native memeriksa CRC32 lalu mengganti nama jadi dlc.rpf
  local ok, pesan = native.dlc_tutup(nama, u.crc, (MODE == "orbx") and "orbx" or nil)
  log("roleplay unduh_dlc: simpan " .. nama .. " -> " .. tostring(ok) .. " | " .. tostring(pesan))
  if not ok then native.notify("dlc " .. nama .. ": " .. tostring(pesan)) return end
  native.writefile(berkasVer(nama), u.crc)
  s.lokal, s.dicek = u.crc, true
  for _, n2 in ipairs(DAFTAR) do st[n2].lastCek = -100000 end   -- paket lain boleh minta giliran unduh sekarang
  if s.mount and MODE == "runtime" then
    native.notify("dlc " .. nama .. " diperbarui - jalankan ulang game untuk memakai versi baru")
  elseif MODE == "orbx" then
    UNDUH_DLC.terpasang[nama] = true
    native.notify("dlc " .. nama .. " tersimpan - jalankan ulang game supaya dimuat")
  else
    native.notify("dlc " .. nama .. " selesai diunduh")
    pasang(nama)
  end
end

-- Catatan potongan yang sudah datang: 1 bit per potongan (64 per angka). Jangan pakai satu entri tabel per potongan:
-- di potongan ke-16385 Lua harus membesarkan tabel jadi 32768 slot sekaligus (~512 KB), gagal di PS4, unduhan macet di 16 MB.
local function sudahAda(u, i) return (u.bagian[i >> 6] or 0) & (1 << (i & 63)) ~= 0 end
local function tandai(u, i) u.bagian[i >> 6] = (u.bagian[i >> 6] or 0) | (1 << (i & 63)) end

-- paket "F" dari relay (roleplay.lua): "<nama> <crc> <nomor>/<total> " + isi biner
local function sedangUnduh(kecuali)
  for _, n in ipairs(DAFTAR) do if n ~= kecuali and st[n].unduh then return n end end
end

---------------------------------------------------------------- paket yang dihapus dari server
-- Paket yang belum dipasang langsung dihapus. Paket yang sedang terpasang TIDAK boleh dihapus selagi game jalan (engine masih
-- membacanya), jadi dicatat di dlc_hapus.txt dan dihapus saat game dijalankan berikutnya, sebelum sempat dipasang.
local function bacaHapus()
  local t = {}
  for n in (native.readfile("dlc_hapus") or ""):gmatch("[%w_%-]+") do t[n] = true end
  return t
end
local function simpanHapus(t)
  local a = {}
  for n in pairs(t) do a[#a + 1] = n end
  native.writefile("dlc_hapus", table.concat(a, "\n"))
end
local function hapusFile(nama)
  if not native.dlc_hapus or not native.dlc_hapus(nama) then return false end
  native.writefile(berkasVer(nama), "-")
  log("roleplay unduh_dlc: file paket " .. nama .. " dihapus dari PS4")
  return true
end
local function buangPaket(nama)
  for i = #DAFTAR, 1, -1 do if DAFTAR[i] == nama then table.remove(DAFTAR, i) end end
  st[nama] = nil
  if UNDUH_DLC.sibuk == nama then UNDUH_DLC.sibuk = nil end
  UNDUH_DLC.terpasang[nama] = nil
  UNDUH_DLC.versi = UNDUH_DLC.versi + 1
  simpanDaftar()
  if dipasang[nama] or not hapusFile(nama) then
    local t = bacaHapus(); t[nama] = true; simpanHapus(t)
    native.notify("dlc " .. nama .. " dihapus dari server, hilang setelah game dijalankan ulang")
  else
    native.notify("dlc " .. nama .. " dihapus")
  end
end
-- dipanggil sekali saat script mulai
local function hapusTertunda()
  local sisa = {}
  for nama in pairs(bacaHapus()) do
    if not hapusFile(nama) then sisa[nama] = true end
  end
  simpanHapus(sisa)
end

-- daftar paket dari server: satu baris per paket "nama dict grup" ("-" = kosong)
local function terimaDaftar(isi)
  local baru, ada = false, {}
  for nama, dict, grup in isi:gmatch("([%w_%-]+) ([%w_%-]+) ([%w_%-]+)") do
    if not nama:match("^[_%-]") then
      if dict ~= "-" then DICT_UJI[nama] = dict end
      if grup ~= "-" then GRUP_AKTIF[nama] = grup end
      ada[nama] = true
      local t = bacaHapus()
      if t[nama] then t[nama] = nil; simpanHapus(t) end          -- ditaruh lagi di server: batal dihapus
      if tambahPaket(nama) then baru = true; log("roleplay unduh_dlc: paket baru di server: " .. nama) end
    end
  end
  if baru then simpanDaftar() end
  UNDUH_DLC.adaServer = ada
  -- tidak ada di 2 daftar berturut-turut (~30 detik) = dihapus dari server. Daftar yang nyaris penuh bisa terpotong: abaikan.
  if MODE ~= "runtime" or #isi > 950 then return end
  local hilang = {}
  for _, nama in ipairs(DAFTAR) do
    local s = st[nama]
    if ada[nama] then s.hilang = 0
    else
      s.hilang = (s.hilang or 0) + 1
      if s.hilang >= 2 then hilang[#hilang + 1] = nama
      else
        UNDUH_DLC.cekUlang = true                       -- minta daftar sekali lagi 2 detik lagi sebagai konfirmasi
        log("roleplay unduh_dlc: verifikasi: " .. nama .. " tidak ada di VPS, dikonfirmasi ulang")
      end
    end
  end
  for _, nama in ipairs(hilang) do buangPaket(nama) end
end

-- selesai() dibungkus pcall: kalau galat (memori habis / batas instruksi), tercatat di log, dan loop utama mencoba lagi
-- untuk roleplay.lua (menahan layar sebelum pilih gender): "siap" | "tidak_ada" | "tunggu", persen unduhan (nil = tidak sedang mengunduh)
function UNDUH_DLC.statusBaju()
  if UNDUH_DLC.terpasang.baju then
    return GetGameTimer() >= (UNDUH_DLC.lepasAt or 0) and "siap" or "tunggu"
  end
  local s = st.baju
  if not s then return UNDUH_DLC.daftarDiterima and "tidak_ada" or "tunggu" end
  local u = s.unduh
  return "tunggu", u and (u.punya * 100 // u.total) or nil
end

-- untuk layar loading: SEMUA paket di server. "siap" | "tunggu", nomor selesai, jumlah, nama yang diunduh, persen, angka kemajuan
function UNDUH_DLC.statusSemua()
  if not UNDUH_DLC.daftarDiterima or not UNDUH_DLC.adaServer then return "tunggu", 0, 0, nil, nil, 0 end
  local beres, jumlah, unduh, persen, potong = 0, 0, nil, nil, 0
  for nama in pairs(UNDUH_DLC.adaServer) do
    local s = st[nama]
    if s then                                              -- nil = tidak didaftarkan (batas 40 paket)
      jumlah = jumlah + 1
      local u = s.unduh
      if u then unduh, persen, potong = nama, u.punya * 100 // u.total, u.punya
      elseif s.gagal or (s.dicek and UNDUH_DLC.terpasang[nama]) then beres = beres + 1 end
    end
  end
  local siap = beres >= jumlah and GetGameTimer() >= (UNDUH_DLC.lepasAt or 0)
  return siap and "siap" or "tunggu", beres, jumlah, unduh, persen, beres * 1000000 + potong
end

function UNDUH_DLC.rampung(nama)
  local ok, err = pcall(selesai, nama)
  if not ok then
    local f, d = native.meminfo()
    log("roleplay unduh_dlc: selesai(" .. nama .. ") GALAT: " .. tostring(err) .. " | meminfo " .. tostring(f) .. " " .. tostring(d))
    local u = st[nama].unduh
    if u then u.gagalRampung = (u.gagalRampung or 0) + 1 end
  end
end

function UNDUH_DLC.paket(isi)
  local nama, crc, i, total, pos = isi:match("^([%w_%-]+) (%x+) (%d+)/(%d+) ()")
  if nama == "_daftar" then terimaDaftar(isi:sub(pos)); UNDUH_DLC.daftarDiterima = true return end
  local s = nama and st[nama]
  if not s then return end
  i, total = tonumber(i), tonumber(total)
  if not (i and total) or total < 1 or total > MAKS_POTONG or i >= total then return end
  if not s.logTerima then s.logTerima = true; log("roleplay unduh_dlc: server menjawab " .. nama .. " crc " .. crc .. ", potongan " .. total .. ", lokal " .. tostring(s.lokal)) end
  if crc == s.lokal and fileAda(nama) then s.dicek = true return end   -- sudah terbaru (catatan versi saja tidak cukup: filenya harus ada di PS4)
  local u = s.unduh
  if not u and sedangUnduh(nama) then return end              -- satu unduhan sekali jalan; dicek lagi setelah yang lain selesai
  if not u and s.sisa and s.sisa.crc == crc and s.sisa.total == total then     -- lanjutkan unduhan yang tadi terputus
    u = s.sisa
    s.sisa, s.unduh = nil, u
    u.kemajuan, u.diminta = GetGameTimer(), {}
    log("roleplay unduh_dlc: " .. nama .. " dilanjutkan dari " .. u.punya .. "/" .. u.total .. " potongan")
  end
  if not u or u.crc ~= crc or u.total ~= total then
    if not native.dlc_tulis then
      if not s.logLama then s.logLama = true; log("roleplay unduh_dlc: native.dlc_tulis tidak ada - PRX belum dibuild ulang (shv_lua.c / platform_orbis.c terbaru)") end
      return
    end
    native.dlc_mulai(nama, (MODE == "orbx") and "orbx" or nil)              -- buang dlc.tmp lama
    u = { crc = crc, total = total, bagian = {}, punya = 0, bawah = 0, diminta = {}, logKe = 0, kemajuan = GetGameTimer() }
    s.unduh, s.sisa = u, nil
    native.notify("dlc " .. nama .. ": mengunduh " .. total .. " potongan")
  end
  if not sudahAda(u, i) then
    if not native.dlc_tulis(nama, i * FILE_POTONG, isi:sub(pos), (MODE == "orbx") and "orbx" or nil) then
      if not u.logTulis then u.logTulis = true; log("roleplay unduh_dlc: GAGAL menulis potongan " .. i .. " ke dlc.tmp (" .. nama .. ")") end
      return                                                   -- tidak dihitung; diminta ulang setelah RETRY_MS
    end
    tandai(u, i)
    u.diminta[i] = nil                                        -- supaya tabel permintaan tetap kecil
    u.punya = u.punya + 1
    u.kemajuan = GetGameTimer()
    local persen = u.punya * 4 // total                       -- log tiap 25% supaya kelihatan di roleplay.log unduhan jalan atau macet
    if persen > u.logKe and u.punya < total then u.logKe = persen; log("roleplay unduh_dlc: " .. nama .. " " .. u.punya .. "/" .. total .. " potongan") end
    if u.punya == total then UNDUH_DLC.rampung(nama) end
  end
end

CreateThread(function()
  log("roleplay unduh_dlc: script jalan")
  local awal = DAFTAR
  DAFTAR = {}
  hapusTertunda()
  for _, nama in ipairs(awal) do tambahPaket(nama) end
  for nama in (native.readfile("dlc_daftar") or ""):gmatch("[%w_%-]+") do tambahPaket(nama) end
  local lastDaftar = -100000
  local lastLoop = GetGameTimer()
  while true do
    local now = GetGameTimer()
    if now - lastLoop > 2500 then                           -- game sempat macet (loading / spawn): bukan salah jaringan, jangan hitung sebagai tidak ada kemajuan
      for _, n in ipairs(DAFTAR) do local uu = st[n].unduh; if uu then uu.kemajuan = now; uu.diminta = {} end end
    end
    lastLoop = now
    local tahan = st.baju ~= nil and not native.readfile("dlc_off")
      and (UNDUH_DLC.tAktif == 0 or now - UNDUH_DLC.tAktif < TAHAN_MAKS_MS)
    if UNDUH_DLC.terpasang.baju then tahan = tahan and now < (UNDUH_DLC.lepasAt or 0) end
    if UNDUH_DLC.tahan and not tahan and not UNDUH_DLC.terpasang.baju and ROLEPLAY and ROLEPLAY.segarkanPed then
      log("roleplay unduh_dlc: pack baju belum aktif setelah batas waktu, jaket asli dipasang")
      UNDUH_DLC.tahan = false
      CreateThread(function() pcall(ROLEPLAY.segarkanPed) end)
    end
    UNDUH_DLC.tahan = tahan
    if ROLEPLAY and ROLEPLAY.aktif() and ROLEPLAY.kirimFile and not native.readfile("dlc_off") then
      if not UNDUH_DLC.logAktif then UNDUH_DLC.logAktif = true; UNDUH_DLC.tAktif = GetGameTimer(); log("roleplay unduh_dlc: roleplay aktif, mulai (mode " .. MODE .. ")") end
      if now - lastDaftar >= ((UNDUH_DLC.cekUlang or not UNDUH_DLC.adaServer) and 2000 or CEK_MS) then
        lastDaftar, UNDUH_DLC.cekUlang = now, false
        ROLEPLAY.kirimFile("_daftar", 0)                    -- tanya server paket apa saja yang ada di folder unduhan
      end
      for _, nama in ipairs(DAFTAR) do
        local s = st[nama]
        if s.perlu and GetGameTimer() - s.tProses > 1000 then aktifkan(nama) end
        -- file dlc.rpf dihapus dari PS4 (sesudah pernah diunduh): lupakan versi lokal, minta ke server sekarang, pasang lagi setelah selesai
        if s.lokal and not s.unduh and now - (s.tFile or 0) >= 5000 then
          s.tFile = now
          if not fileAda(nama) then
            log("roleplay unduh_dlc: file " .. nama .. " hilang dari PS4, diunduh ulang")
            s.lokal, s.mount, s.logBelum, s.logTerima, s.lastCek = nil, false, nil, nil, -100000
            native.writefile(berkasVer(nama), "-")
          end
        end
        if not s.mount then pasang(nama) end                -- file sudah ada di PS4 (diunduh / disalin lewat FTP): pasang dulu, tidak perlu menunggu server
        local u = s.unduh
        if u and u.punya >= u.total then
          if (u.gagalRampung or 0) < 5 then
            if not u.logLengkap then u.logLengkap = true; log("roleplay unduh_dlc: " .. nama .. " lengkap " .. u.punya .. "/" .. u.total .. ", menyimpan") end
            UNDUH_DLC.rampung(nama)
          else
            s.unduh = nil                                    -- menyerah; unduh ulang dari awal saat server menjawab lagi
            s.lastCek = now - CEK_MS + 5000
            log("roleplay unduh_dlc: " .. nama .. " gagal disimpan 5x, unduhan dibuang")
          end
        elseif u then
          if now - u.kemajuan > TIMEOUT_MS then
            s.unduh, s.sisa = nil, u                         -- potongan yang sudah datang disimpan, dilanjutkan saat server menjawab lagi
            s.lastCek = now - CEK_MS + 5000                  -- tanya server lagi 5 detik lagi (bukan menunggu semenit)
            log("roleplay unduh_dlc: " .. nama .. " macet di " .. u.punya .. "/" .. u.total .. " potongan, dijeda lalu dilanjutkan")
          else
            -- minta potongan terendah yang belum datang; paling banyak WINDOW menggantung, yang lewat RETRY_MS diminta ulang
            while u.bawah < u.total and sudahAda(u, u.bawah) do u.bawah = u.bawah + 1 end
            local kirim, menggantung, i = 0, 0, u.bawah
            local batas = math.min(u.total - 1, i + 399)
            while i <= batas and kirim < GELOMBANG and menggantung < WINDOW do
              if not sudahAda(u, i) then
                local t0 = u.diminta[i]
                menggantung = menggantung + 1
                if not t0 or now - t0 >= RETRY_MS then ROLEPLAY.kirimFile(nama, i); u.diminta[i] = now; kirim = kirim + 1 end
              end
              i = i + 1
            end
          end
        elseif now - s.lastCek >= (s.dicek and CEK_MS or 3000) then     -- belum terverifikasi: tanya lebih sering
          s.lastCek = now
          if not s.logMinta then s.logMinta = true; log("roleplay unduh_dlc: minta " .. nama .. " ke server (versi lokal " .. tostring(s.lokal) .. ")") end
          ROLEPLAY.kirimFile(nama, 0)                       -- jawaban pertama menentukan: sama = diam, beda = unduh
        end
      end
    elseif UNDUH_DLC.adaServer and not (ROLEPLAY and ROLEPLAY.aktif()) then   -- keluar server: verifikasi ulang saat masuk lagi
      UNDUH_DLC.adaServer, UNDUH_DLC.daftarDiterima = nil, false
      for _, nama in ipairs(DAFTAR) do st[nama].dicek, st[nama].hilang, st[nama].lastCek = nil, 0, -100000 end
    end
    Wait(TICK_MS)
  end
end)
