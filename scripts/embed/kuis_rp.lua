-- kuis_rp.lua: port mb_questions (ESX, NUI "antirpquestion") untuk PS4/Velora.
--
-- Pemain yang belum pernah lulus kuesioner roleplay langsung diberi kuis begitu karakternya siap:
--   * 10 soal pilihan A/B/C/D (isi soal sama dengan html/questions.js aslinya), urutan soal diacak tiap percobaan.
--   * Lulus kalau benar minimal LULUS_MIN (aslinya 8 dari 10).
--   * Tidak lulus: nilai ditampilkan, tekan X untuk mengulang dengan urutan soal baru.
--     (Aslinya pemain di-kick dari server. PS4 tidak bisa mengkick dirinya sendiri: kick hanya dari admin lewat relay.py,
--      jadi di sini kuis diulang sampai lulus. Kuis tidak bisa dilewati: semua kontrol game mati selama kuis.)
--   * Lulus: STARTER PACK -> motor BF400 (langsung muncul di samping titik kuis, plat acak, tercatat sebagai milik pemain,
--     TIDAK masuk Garasi), uang tunai $25.000, Nasi Padang x10, Es Teh x10.
--
-- Kuis TIDAK muncul otomatis saat masuk server. Kuis dibuka di titik kuis (marker kuning + ikon peta) di bandara LSIA dekat
-- tempat spawn pertama (gaya marker/blip sama seperti esx_dmvschool): dekati marker lalu tekan D-pad KANAN.
-- Marker dan ikon hanya ada selama pemain belum lulus.
--
-- Tanda "sudah lulus" disimpan di database PC bersama data karakter (baris "kuis_rp=1" di players.json, lewat
-- ROLEPLAY.simpanKuis di roleplay.lua), jadi starter pack hanya diberikan SEKALI per karakter. relay.py tidak perlu diubah.
--
-- Tombol: D-pad ATAS / BAWAH pilih jawaban, X jawab / lanjut, KOTAK tampilkan / sembunyikan clue.

local N = Native

---------------------------------------------------------------- pengaturan
local JUMLAH_SOAL = 10        -- nbQuestionToAnswer
local LULUS_MIN   = 8         -- nbAnswerNeeded
local HANYA_KARAKTER_BARU = false   -- true = pemain lama (yang sudah punya data job tersimpan) tidak diberi kuis / starter pack

local STARTER_UANG  = 25000
local STARTER_MOTOR = "bf400"                     -- harus ada di daftar KENDARAAN vehicleshop.lua

-- titik kuis (dekat spawn pertama di bandara, depan terminal LSIA: BANDARA di roleplay.lua = -1037.7, -2737.8, 20.17)
local TITIK_KUIS   = { x = -1035.0, y = -2733.6, z = 20.17 }
-- tempat motor starter muncul (pemain langsung didudukkan di atasnya)
local TITIK_MOTOR  = { x = -1028.24, y = -2731.38, z = 20.16, h = 247.3 }
local JARAK_GAMBAR = 100.0
local JARAK_AKSI   = 1.6
local STARTER_ITEM  = { { "nasipadang", 10, "Nasi Padang" }, { "esteh", 10, "Es Teh" } }

local TOMBOL_ATAS, TOMBOL_BAWAH, TOMBOL_OK, TOMBOL_CLUE = 172, 173, 201, 203

---------------------------------------------------------------- soal (html/questions.js)
local SOAL = {
  { "BERAPA JARAK DARI ZONA HIJAU KE ZONA PUTIH UNTUK MELAKUKAN TINDAK KEJAHATAN?",
    { "200 Mil", "300 Mil", "400 Mill", "600 Mill" }, 1 },
  { "BERAPA BANYAK MINIMAL POLISI UNTUK PERAMPOKAN BANK BESAR ?",
    { "8", "7", "6", "5" }, 1 },
  { "/report DI GUNAKAN KETIKA?",
    { "Membutuhkan dana di kota", "Minta di hidupin saat perang", "Untuk meminta Bantuan di saat bug", "Melaporkan  hal yang tidak penting" }, 3 },
  { "HAL PENTING APA YANG HARUS DI LAKUKAN PADA SETIAP WARGA?",
    { "Menghargai sesama player", "Mengumpulkan uang sebanyak banyaknya", "Perang setiap saat", "Merampok untuk mendapatkan uang" }, 1 },
  { "APA YANG AKAN ANDA LAKUKAN SEBAGAI WARGA BIASA APABILA DI TODONG SEKELOMPOK ORANG DENGAN MENGGUNAKAN SENJATA API?",
    { "Menantang atau melawan orang-orang yang menodong sendirian", "Keluar kota karena takut", "Menyerah karena takut", "Menghiraukan menganggap angin lewat" }, 3 },
  { "Apa yang akan anda lakukan sebagai warga biasa ketika terdampar di lokasi yang jauh dari garasi?",
    { "Menghubungi kawan di discord atau media lain untuk datang ke kota untuk menjemput", "Menghubungi Taxi untuk meminta jemputan",
      "Menggunakan /report untuk meminta di tarik oleh admin", "Menggunakan /ooc di ingame untuk meminta jemputan" }, 2 },
  { "Ketika anda melanggar aturan kota apa yang anda lakukan ?",
    { "Menerima hukuman sesuai aturan kota", "Membuat akun baru untuk masuk kota", "Membuat rusuh di discord", "Membawa masalah ini sampai ke OOC" }, 1 },
  { "Apa hal yang dilakukan anda menjadi warga baru di kota ?",
    { "Rusuh/memukul warga lain", "Berbicara kasar ke warga lain", "Langsung ikut perang, walaupun belum kenal secara IC", "Pergi ke JOB center,untuk memilih pekerjaan" }, 4 },
  { "Apa bila anda  berada di lokasi perampokan apa yang anda lakukan?",
    { "Pura pura tidak tau", "Menjauh dari lokasi perampokan", "Ikut ngerampok", "Keliling di lokasi perampokan" }, 2 },
  { "Apa yang akan kalian lakukan jika melakukan Fail RP?",
    { "Meminta Maaf dan tidak akan melakukannya lagi", "Melanjukan tindakan fail yang kalian lakukan",
      "Tidak merasa bersalah jika di laporkan oleh warga lain", "Berbuat onar di Discord" }, 1 },
}
local HURUF = { "A", "B", "C", "D" }
-- clue per soal, urutannya sama dengan SOAL
local CLUE = {
  "Cari jarak yang paling pendek di antara pilihan.",
  "Bank besar butuh polisi paling banyak di antara pilihan.",
  "Report dipakai untuk masalah teknis game, bukan urusan cerita RP.",
  "Kota nyaman kalau sesama pemain saling menjaga sikap.",
  "Fear RP: nyawa karaktermu lebih penting daripada gengsi.",
  "Cari cara di dalam kota (IC), memakai profesi warga lain.",
  "Warga yang bertanggung jawab berani menerima akibatnya.",
  "Warga baru sebaiknya cari penghasilan yang sah dulu.",
  "Warga biasa mengutamakan keselamatan dan tidak ikut campur.",
  "Akui kesalahanmu dan jangan diulangi.",
}
for i, s in ipairs(SOAL) do s.clue = CLUE[i] end
local lihatClue = false

---------------------------------------------------------------- alat bantu
local function ya(v) return v == true or (type(v) == "number" and v ~= 0) end
local function aktif() return ROLEPLAY ~= nil and ROLEPLAY.aktif() end
local function sekarat() return KEMATIAN ~= nil and KEMATIAN.sekarat end
local function tekan(c) return ya(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) end

local function jarak3(ax, ay, az, bx, by, bz) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2) end

local function rupiah(n)
  local s = tostring(math.floor(n or 0)):reverse():gsub("(%d%d%d)", "%1."):reverse()
  return "$" .. (s:gsub("^%.", ""))
end

local function teks(s, x, y, skala, r, g, b, tengah)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(r, g or r, b or r, 255)
  N.SET_TEXT_CENTRE(tengah and true or false)
  N.SET_TEXT_OUTLINE()
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(s)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

-- pecah kalimat jadi baris-baris pendek (lebar teks game tidak bisa diukur murah, jadi pakai jumlah huruf)
local function bungkus(s, maks)
  local baris, cur = {}, ""
  for kata in tostring(s):gmatch("%S+") do
    if cur ~= "" and #cur + #kata + 1 > maks then
      baris[#baris + 1] = cur
      cur = kata
    else
      cur = (cur == "") and kata or (cur .. " " .. kata)
    end
  end
  if cur ~= "" then baris[#baris + 1] = cur end
  return baris
end

---------------------------------------------------------------- status kuis
local fase = nil          -- nil (tidak aktif) | "intro" | "soal" | "hasil"
local daftar, nomor, pilih, benar = {}, 1, 1, 0
local lulus, hadiahSelesai = false, false
local hadiah = {}         -- baris teks hadiah untuk layar hasil
local pesanGagal = nil
local sedangBeri = false
local dibekukan = false

local function acak()
  local idx = {}
  for i = 1, #SOAL do idx[i] = i end
  for i = #idx, 2, -1 do
    local j = math.random(1, i)
    idx[i], idx[j] = idx[j], idx[i]
  end
  daftar = {}
  for i = 1, math.min(JUMLAH_SOAL, #SOAL) do daftar[i] = SOAL[idx[i]] end
  nomor, pilih, benar, lihatClue = 1, 1, 0, false
end

local function bekukan(nyala)
  local ped = N.PLAYER_PED_ID()
  if nyala and not dibekukan then
    dibekukan = true
    N.FREEZE_ENTITY_POSITION(ped, true)
  elseif not nyala and dibekukan then
    dibekukan = false
    N.FREEZE_ENTITY_POSITION(ped, false)
  end
end

---------------------------------------------------------------- hadiah (starter pack)
-- urutan: motor dulu (kalau daftar kendaraan penuh, belum ada yang diberikan dan pemain bisa mencoba lagi), lalu uang, lalu item,
-- terakhir tanda "sudah lulus" disimpan. Lebih baik pemain mencoba ulang daripada kehilangan hadiah tanpa tanda lulus.
local function beriItem(kode, n)
  if not (INVENTORY and INVENTORY.muat and INVENTORY.tambah) then return 0 end
  for k = n, 1, -1 do
    if INVENTORY.muat(kode, k) and INVENTORY.tambah(kode, k) then return k end
  end
  return 0
end

local function beriStarter()
  if sedangBeri or hadiahSelesai then return end
  sedangBeri, pesanGagal = true, nil
  CreateThread(function()
    local ok, err = pcall(function()
      if not (VEHICLESHOP and VEHICLESHOP.beriLangsung) then error("dealer belum siap") end
      if not VEHICLESHOP.beriLangsung(STARTER_MOTOR, TITIK_MOTOR, "starter pack", true) then
        pesanGagal = "Motor belum bisa diberikan (daftar kendaraan penuh atau model belum terpasang). Tekan X untuk mencoba lagi."
        return
      end
      local baris = { "Motor BF400 (kamu sudah duduk di atasnya)" }
      if JOB and JOB.tambahUang then
        JOB.tambahUang(STARTER_UANG)
        baris[#baris + 1] = rupiah(STARTER_UANG) .. " uang tunai"
      end
      for _, it in ipairs(STARTER_ITEM) do
        local masuk = beriItem(it[1], it[2])
        if masuk >= it[2] then
          baris[#baris + 1] = it[3] .. " x" .. masuk
        elseif masuk > 0 then
          baris[#baris + 1] = it[3] .. " x" .. masuk .. " (inventory penuh, sisa " .. (it[2] - masuk) .. " tidak masuk)"
        else
          baris[#baris + 1] = it[3] .. " x0 (inventory penuh)"
        end
      end
      hadiah = baris
      if ROLEPLAY and ROLEPLAY.simpanKuis then ROLEPLAY.simpanKuis() end
      hadiahSelesai = true
    end)
    if not ok then
      pesanGagal = "Starter pack gagal diberikan. Tekan X untuk mencoba lagi."
      native.notify("kuis: " .. tostring(err))
    end
    sedangBeri = false
  end)
end

---------------------------------------------------------------- gambar
local function latar(judul)
  N.DRAW_RECT(0.5, 0.5, 1.0, 1.0, 0, 0, 0, 205)
  N.DRAW_RECT(0.5, 0.5, 0.72, 0.80, 18, 22, 30, 240)
  N.DRAW_RECT(0.5, 0.115, 0.72, 0.07, 70, 104, 135, 255)       -- bar judul biru, warna sama dengan inventory
  teks(judul, 0.5, 0.093, 0.55, 255, 255, 255, true)
end

local function gambarIntro()
  latar("PERTANYAAN SEPUTAR ROLEPLAY")
  teks("JAWAB PERTANYAAN DENGAN BENAR", 0.5, 0.20, 0.60, 255, 210, 90, true)
  teks("MAKA ANDA AKAN MENDAPATKAN:", 0.5, 0.25, 0.60, 255, 210, 90, true)
  local hadiahInfo = { "Motor " .. STARTER_MOTOR:upper(), rupiah(STARTER_UANG) .. " uang tunai" }
  for _, it in ipairs(STARTER_ITEM) do hadiahInfo[#hadiahInfo + 1] = it[3] .. " x" .. it[2] end
  for i, b in ipairs(hadiahInfo) do
    local y = 0.34 + (i - 1) * 0.062
    N.DRAW_RECT(0.5, y + 0.020, 0.44, 0.052, 36, 42, 54, 255)
    teks(b, 0.5, y, 0.46, 255, 255, 255, true)
  end
  teks("Jawab benar minimal " .. LULUS_MIN .. " dari " .. #daftar .. " soal.", 0.5, 0.68, 0.42, 200, 200, 200, true)
  N.DRAW_RECT(0.5, 0.80, 0.30, 0.055, 235, 235, 235, 255)
  teks("X : MULAI", 0.5, 0.783, 0.45, 20, 20, 20, true)
end

local function gambarSoal()
  local s = daftar[nomor]
  latar("PERTANYAAN SEPUTAR ROLEPLAY")
  teks(string.format("Pertanyaan %d dari %d", nomor, #daftar), 0.17, 0.165, 0.38, 170, 200, 230, false)
  -- bar kemajuan
  N.DRAW_RECT(0.5, 0.205, 0.66, 0.008, 50, 60, 75, 255)
  local frac = (nomor - 1) / #daftar
  if frac > 0 then N.DRAW_RECT(0.17 + 0.66 * frac * 0.5, 0.205, 0.66 * frac, 0.008, 70, 104, 135, 255) end

  local y = 0.235
  for _, b in ipairs(bungkus(s[1], 66)) do
    teks(b, 0.17, y, 0.46, 255, 255, 255, false)
    y = y + 0.038
  end

  y = math.max(y + 0.025, 0.37)
  for i = 1, 4 do
    local baris = bungkus(HURUF[i] .. ".  " .. s[2][i], 60)
    local tinggi = 0.026 + #baris * 0.034
    local sel = (i == pilih)
    if sel then N.DRAW_RECT(0.5, y + tinggi * 0.5 - 0.004, 0.66, tinggi, 235, 235, 235, 255)
    else N.DRAW_RECT(0.5, y + tinggi * 0.5 - 0.004, 0.66, tinggi, 36, 42, 54, 255) end
    for j, b in ipairs(baris) do
      if sel then teks(b, 0.18, y + (j - 1) * 0.034 + 0.002, 0.42, 20, 20, 20, false)
      else teks(b, 0.18, y + (j - 1) * 0.034 + 0.002, 0.42, 225, 225, 225, false) end
    end
    y = y + tinggi + 0.012
  end
  if lihatClue and s.clue then
    for j, b in ipairs(bungkus("Clue: " .. s.clue, 70)) do teks(b, 0.5, 0.775 + (j - 1) * 0.034, 0.40, 255, 210, 90, true) end
  end
  teks("D-PAD ATAS / BAWAH : pilih      X : jawab      KOTAK : clue", 0.5, 0.855, 0.36, 170, 170, 170, true)
end

local function gambarHasil()
  latar("HASIL PERTANYAAN")
  local total = #daftar
  teks(string.format("Nilai kamu: %d dari %d benar", benar, total), 0.5, 0.20, 0.6, 255, 255, 255, true)
  if lulus then
    teks("SELAMAT, KAMU LULUS!", 0.5, 0.28, 0.65, 120, 220, 140, true)
    if hadiahSelesai then
      teks("Starter pack kamu:", 0.5, 0.37, 0.45, 235, 235, 235, true)
      for i, b in ipairs(hadiah) do teks(b, 0.5, 0.43 + (i - 1) * 0.052, 0.45, 255, 255, 255, true) end
      N.DRAW_RECT(0.5, 0.80, 0.30, 0.055, 235, 235, 235, 255)
      teks("X : TUTUP", 0.5, 0.783, 0.45, 20, 20, 20, true)
    else
      local y = 0.38
      for _, b in ipairs(bungkus(sedangBeri and "Memberikan starter pack..." or (pesanGagal or "Tekan X untuk menerima starter pack."), 60)) do
        teks(b, 0.5, y, 0.45, 235, 235, 235, true)
        y = y + 0.05
      end
      if not sedangBeri then
        N.DRAW_RECT(0.5, 0.80, 0.30, 0.055, 235, 235, 235, 255)
        teks("X : TERIMA", 0.5, 0.783, 0.45, 20, 20, 20, true)
      end
    end
  else
    teks("BELUM LULUS", 0.5, 0.28, 0.65, 235, 110, 110, true)
    teks("Minimal " .. LULUS_MIN .. " jawaban benar. Pelajari aturan kota lalu coba lagi.", 0.5, 0.38, 0.42, 235, 235, 235, true)
    N.DRAW_RECT(0.5, 0.80, 0.30, 0.055, 235, 235, 235, 255)
    teks("X : ULANGI", 0.5, 0.783, 0.45, 20, 20, 20, true)
  end
end

---------------------------------------------------------------- ikon peta titik kuis
local blipKuis = nil
local bufBlip = native.alloc(4)      -- REMOVE_BLIP menerima POINTER ke handle blip (lihat job.lua)

local function hapusBlipKuis()
  local b = blipKuis
  blipKuis = nil
  if b and ya(N.DOES_BLIP_EXIST(b)) then
    native.poke(bufBlip, "i32", b)
    N.REMOVE_BLIP(bufBlip)
  end
  if b and BLIP_AMAN then BLIP_AMAN[b] = nil end
end

local function pasangBlipKuis()
  local b = N.ADD_BLIP_FOR_COORD(TITIK_KUIS.x, TITIK_KUIS.y, TITIK_KUIS.z)
  N.SET_BLIP_SPRITE(b, 408)
  N.SET_BLIP_COLOUR(b, 5)
  N.SET_BLIP_DISPLAY(b, 4)
  N.SET_BLIP_SCALE(b, 1.0)
  N.SET_BLIP_AS_SHORT_RANGE(b, true)
  N.BEGIN_TEXT_COMMAND_SET_BLIP_NAME("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME("Pertanyaan Seputar Roleplay")
  N.END_TEXT_COMMAND_SET_BLIP_NAME(b)
  if BLIP_AMAN then BLIP_AMAN[b] = true end
  blipKuis = b
end

---------------------------------------------------------------- loop
local function menuLainTerbuka()
  for _, m in ipairs({ { INVENTORY, "terbuka" }, { JISUNG_ADMIN, "terbuka" }, { BANK, "terbuka" }, { VEHICLESHOP, "terbuka" },
                       { GARASI, "terbuka" }, { JOB, "menuTerbuka" }, { LUCKY_MENU, "terbuka" } }) do
    local t = m[1]
    if t and t[m[2]] and t[m[2]]() then return true end
  end
  return ya(N.IS_PAUSE_MENU_ACTIVE())
end

local function perluKuis()
  if not (aktif() and ROLEPLAY.siap and ROLEPLAY.siap()) then return false end
  if ROLEPLAY.sudahKuis and ROLEPLAY.sudahKuis() then return false end
  if HANYA_KARAKTER_BARU and ROLEPLAY.jobAwal and ROLEPLAY.jobAwal() ~= nil then return false end
  return true
end

local function selesai()
  fase, hadiahSelesai, lulus, sedangBeri, pesanGagal = nil, false, false, false, nil
  bekukan(false)
end

CreateThread(function()
  pcall(function() math.randomseed(GetGameTimer()) end)
  local siapSejak, blipCek = nil, 0
  while true do
    if not fase then
      local tunggu = 500
      if perluKuis() then
        siapSejak = siapSejak or GetGameTimer()
        -- ikon peta titik kuis (dipasang ulang kalau hilang)
        if (not blipKuis or not ya(N.DOES_BLIP_EXIST(blipKuis))) and GetGameTimer() >= blipCek then
          blipCek = GetGameTimer() + 3000
          blipKuis = nil
          pasangBlipKuis()
        end
        -- kuis TIDAK otomatis: pemain harus ke marker. Tunggu sebentar setelah karakter siap supaya job / inventory / dealer
        -- sudah memuat data tersimpannya (uang, item, garasi) sebelum kuis bisa dibuka.
        local ped = N.PLAYER_PED_ID()
        if not sekarat() and not menuLainTerbuka() then
          local x, y, z = N.GET_ENTITY_COORDS(ped, true)
          local d = jarak3(x, y, z, TITIK_KUIS.x, TITIK_KUIS.y, TITIK_KUIS.z)
          if d < JARAK_GAMBAR then
            tunggu = 0
            N.DRAW_MARKER(1, TITIK_KUIS.x, TITIK_KUIS.y, TITIK_KUIS.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.5, 1.5, 0.6, 204, 204, 0, 110,
              false, false, 2, false, nil, nil, false)
          end
          if d < JARAK_AKSI and GetGameTimer() - siapSejak > 4000
             and ya(N.IS_PED_ON_FOOT(ped)) and not ya(N.IS_PED_RAGDOLL(ped)) then
            teks("D-pad KANAN: Pertanyaan Seputar Roleplay", 0.5, 0.90, 0.40, 255, 255, 255, true)
            if AKSI and AKSI.tekan() then
              acak()
              fase = "intro"
            end
          end
        end
      else
        siapSejak = nil
        if blipKuis then pcall(hapusBlipKuis) end      -- sudah lulus / keluar roleplay: ikon peta dilepas
      end
      Wait(tunggu)
    else
      if not aktif() or (ROLEPLAY.sudahKuis and ROLEPLAY.sudahKuis() and fase ~= "hasil") then
        selesai()
      elseif sekarat() then
        bekukan(false)
        Wait(500)
      else
        bekukan(true)
        N.DISABLE_ALL_CONTROL_ACTIONS(0)
        N.HIDE_HUD_AND_RADAR_THIS_FRAME()
        if fase == "intro" then
          gambarIntro()
          if tekan(TOMBOL_OK) then fase = "soal" end
        elseif fase == "soal" then
          gambarSoal()
          if tekan(TOMBOL_ATAS) then pilih = (pilih - 2) % 4 + 1 end
          if tekan(TOMBOL_BAWAH) then pilih = pilih % 4 + 1 end
          if tekan(TOMBOL_CLUE) then lihatClue = not lihatClue end
          if tekan(TOMBOL_OK) then
            lihatClue = false
            if pilih == daftar[nomor][3] then benar = benar + 1 end
            if nomor >= #daftar then
              lulus = benar >= LULUS_MIN
              fase = "hasil"
              if lulus then beriStarter() end
            else
              nomor, pilih = nomor + 1, 1
            end
          end
        elseif fase == "hasil" then
          gambarHasil()
          if tekan(TOMBOL_OK) then
            if not lulus then
              acak()
              fase = "intro"
            elseif hadiahSelesai then
              selesai()
            elseif not sedangBeri then
              beriStarter()
            end
          end
        end
      end
      Wait(0)
    end
  end
end)

-- dibaca skrip lain kalau perlu (mis. menahan menu lain selama kuis)
KUIS_RP = { aktif = function() return fase ~= nil end }
