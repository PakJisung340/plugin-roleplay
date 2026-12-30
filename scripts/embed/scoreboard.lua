-- scoreboard.lua: port esx_scoreboard untuk PS4. Daftar warga di sesi Roleplay.
-- Tampilan mengikuti esx_scoreboard: strip tipis gelap, bar hijau jumlah job, tabel 4 kolom
-- (Nama | ID | Ping) x 4, dan baris info server di bawah. Muncul/hilang dengan fade.
-- Buka/tutup: tahan L1 lalu tekan D-pad atas.
--   L1 + X (menu admin) tidak dipakai di sini; D-pad atas tanpa L1 dibiarkan untuk menu lain.
-- Hanya tampil di Roleplay (setelah roleplay.lua aktif). Tutup otomatis saat menu pause terbuka.
-- Ganti tombol di bawah kalau bentrok dengan skrip lain (kode kontrol GTA V).
--
-- Data pemain: tiap PS4 melapor job/duty/ping ke relay (paket "O"), papan meminta daftar semua pemain
-- ke relay (paket "B"). Nama yang tampil = nama karakter yang dibuat waktu pertama masuk.
-- Jumlah job dihitung dari pemain yang sedang duty.

local N = Native

local TOMBOL_MOD   = 205   -- L1 (ditahan)
local TOMBOL_UTAMA = 172   -- D-pad atas

-- ukuran panel (fraksi layar), meniru esx_scoreboard: lebar 58vw, margin atas 2%
local LEBAR   = 0.58
local TOP     = 0.02
local X0      = 0.5
local KOLOM   = 4          -- 4 pemain per baris
local TINGGI_BARIS = 0.030
local MAKS_BARIS   = 14
local MIN_BARIS    = 3
local FADE_MS = 200

local terbuka = false
SCOREBOARD = { terbuka = function() return terbuka end }   -- dipakai phone.lua: ponsel tidak boleh dibuka saat papan skor tampil
local alfa = 0.0           -- 0..1 untuk fade in/out
local tAlfa = 0
local tMinta = 0
local tLapor = 0

local function truthy(v) return v == true or (type(v) == "number" and v ~= 0) end

local function tahan(c) return truthy(N.IS_DISABLED_CONTROL_PRESSED(0, c)) or truthy(N.IS_CONTROL_PRESSED(0, c)) end
local function tekan(c) return truthy(N.IS_DISABLED_CONTROL_JUST_PRESSED(0, c)) or truthy(N.IS_CONTROL_JUST_PRESSED(0, c)) end

local function a(n) return math.floor(n * alfa + 0.5) end

local function teks(s, x, y, skala, r, g, b, tengah)
  N.SET_TEXT_FONT(4)
  N.SET_TEXT_SCALE(skala, skala)
  N.SET_TEXT_COLOUR(r, g, b, a(255))
  N.SET_TEXT_DROP_SHADOW()
  N.SET_TEXT_CENTRE(tengah == true)
  N.BEGIN_TEXT_COMMAND_DISPLAY_TEXT("STRING")
  N.ADD_TEXT_COMPONENT_SUBSTRING_PLAYER_NAME(s)
  N.END_TEXT_COMMAND_DISPLAY_TEXT(x, y)
end

local function kotak(x, y, w, h, r, g, b, al)
  N.DRAW_RECT(x, y, w, h, r, g, b, a(al))
end

-- ikon job 8x8 (digambar dengan DRAW_RECT; kode teks ~BLIP_n~ tidak tergambar di PS4). Tiap kotak: { x, y, lebar, tinggi }
local IKON_SB = {
  [1] = { {3,0,2,3}, {0,1,3,1}, {5,1,3,1}, {0,2,2,1}, {6,2,2,1}, {0,3,1,2}, {7,3,1,2}, {1,4,1,2}, {6,4,1,2}, {3,5,2,3}, {2,6,1,1}, {5,6,1,1} },
  [2] = { {5,0,2,1}, {4,1,2,4}, {7,2,1,2}, {6,3,1,2}, {3,4,1,3}, {2,5,1,3}, {4,5,1,1}, {1,6,1,2}, {0,7,1,1} },
  [3] = { {2,0,4,8}, {0,2,2,4}, {6,2,2,4} },
  [4] = { {2,1,4,1}, {2,2,1,5}, {5,2,1,5}, {1,3,1,4}, {3,3,2,3}, {6,3,1,4}, {0,4,1,2}, {7,4,1,2} },
  [5] = { {2,0,1,1}, {5,0,1,1}, {1,1,1,1}, {4,1,1,1}, {2,2,1,1}, {5,2,1,1}, {0,4,7,3}, {7,6,1,1}, {1,7,5,1} },
  [6] = { {3,0,2,8}, {2,1,1,5}, {5,1,1,5}, {1,2,1,1}, {6,2,1,1}, {1,4,1,2}, {6,4,1,2}, {0,5,1,1}, {7,5,1,1} },
  [7] = { {2,1,3,2}, {1,2,1,4}, {5,2,1,4}, {7,2,1,2}, {0,3,1,2}, {3,3,2,4}, {6,3,1,2}, {2,4,1,3}, {7,5,1,1} },
  [8] = { {2,0,4,1}, {1,1,2,1}, {5,1,2,1}, {0,2,2,1}, {3,2,2,6}, {6,2,2,1}, {0,3,1,1}, {7,3,1,1} },
  [9] = { {3,0,2,8}, {2,2,1,6}, {5,2,1,6}, {1,3,1,4}, {6,3,1,4}, {0,4,1,2}, {7,4,1,2} },
  [10] = { {0,0,8,1}, {0,1,1,7}, {7,1,1,7}, {2,2,2,1}, {5,2,2,1}, {2,4,4,1}, {2,6,4,2}, {1,7,1,1}, {6,7,1,1} },
  [11] = { {0,0,7,4}, {7,1,1,2}, {5,4,2,3} },
  [12] = { {0,0,2,2}, {6,0,2,2}, {2,1,1,3}, {5,1,1,3}, {1,2,1,1}, {6,2,1,1}, {3,3,2,4}, {1,5,2,1}, {5,5,2,1}, {0,6,2,2}, {6,6,2,2}, {2,7,1,1}, {5,7,1,1} },
  [18] = { {1,0,6,1}, {0,1,1,6}, {7,1,1,6}, {1,3,6,2}, {2,5,4,2}, {1,6,1,2}, {6,6,1,2}, {2,7,1,1}, {5,7,1,1} },
}

local function gambarIkon(id, cx, atas)
  local ik = IKON_SB[id]
  if not ik then return end
  local sx, sy = 2 / 1280, 2 / 720          -- satu piksel ikon
  local kiri = cx - 4 * sx
  for i = 1, #ik do
    local r = ik[i]
    kotak(kiri + (r[1] + r[3] / 2) * sx, atas + (r[2] + r[4] / 2) * sy, r[3] * sx, r[4] * sy, 255, 255, 255, 255)
  end
end

local function jam(ms)
  local m = math.floor(ms / 60000)
  return string.format("%02dj %02dm", math.floor(m / 60), m % 60)
end

local function potong(s, maks)
  s = tostring(s or "")
  if #s > maks then return s:sub(1, maks - 1) .. "." end
  return s
end

-- warna ping seperti listener.js: <=150 hijau, 150-300 oranye, >=300 merah
local function warnaPing(p)
  if p >= 300 then return 255, 60, 60 end
  if p > 150 then return 255, 165, 0 end
  return 60, 200, 60
end

-- kumpulkan semua pemain: { {nama=, id=, ping=, jeda=, job=, duty=} , ... }
local function kumpulPemain()
  local daftar = {}
  local idSaya = ROLEPLAY.id() and tostring(ROLEPLAY.id()) or nil
  daftar[1] = {
    nama = ROLEPLAY.nama() or "Warga", id = (ROLEPLAY.nomor and ROLEPLAY.nomor()) or idSaya or "-", ping = ROLEPLAY.ping(),
    job = (JOB and JOB.job and JOB.job()) or 0, duty = (JOB and JOB.duty and JOB.duty()) and true or false,
  }
  local dekat = ROLEPLAY.semua and ROLEPLAY.semua() or {}
  for _, p in ipairs(ROLEPLAY.papan()) do
    if tostring(p.id) ~= idSaya then
      local P = dekat[p.id]                       -- pemain jeda (pause): tandai di kolom ping
      daftar[#daftar + 1] = { nama = "Warga", id = p.no or tostring(p.id), ping = p.ping, job = p.job, duty = p.duty,
                              jeda = P ~= nil and P.remote ~= nil and P.frozen or nil }
    end
  end
  return daftar
end

-- jumlah pemain per job (hanya yang sedang duty)
local function hitungJob(pemain)
  local hitung = {}
  for _, p in ipairs(pemain) do
    -- Reporter (10) dan Supir Bus (18) tidak punya tombol duty: dihitung selama memakai job itu
    if p.job and p.job > 0 and (p.duty or p.job == 10 or p.job == 18) then hitung[p.job] = (hitung[p.job] or 0) + 1 end
  end
  return hitung
end

local function gambar()
  local pemain = kumpulPemain()
  local jumlah = #pemain
  local baris = math.max(MIN_BARIS, math.min(MAKS_BARIS, math.ceil(jumlah / KOLOM)))

  -- tinggi tiap bagian
  local hStrip  = 0.004                -- strip gelap tipis (.header)
  local hJob    = 0.072                -- bar hijau (.jobs): ikon, nama, jumlah
  local hHead   = 0.040                -- baris judul tabel
  local hTabel  = baris * TINGGI_BARIS
  local hInfo   = 0.042                -- baris server info
  local total   = hStrip + hJob + hHead + hTabel + hInfo
  local kiri    = X0 - LEBAR / 2

  N.SET_SCRIPT_GFX_DRAW_ORDER(6)

  -- bayangan + latar utama (rgba 46,46,46,.85)
  kotak(X0, TOP + total / 2 + 0.002, LEBAR + 0.004, total + 0.004, 0, 0, 0, 90)
  kotak(X0, TOP + total / 2, LEBAR, total, 46, 46, 46, 217)

  -- .header: strip gelap #1C1C1C
  kotak(X0, TOP + hStrip / 2, LEBAR, hStrip, 28, 28, 28, 255)

  -- .jobs: bar hijau #3bb104
  local yJob = TOP + hStrip
  kotak(X0, yJob + hJob / 2, LEBAR, hJob, 59, 177, 4, 213)
  local ids = {}
  local namaJob = {}
  local nJob = (JOB and JOB.jumlah and JOB.jumlah()) or 0
  for i = 1, nJob do
    if not (JOB.mafia and JOB.mafia(i)) then ids[#ids + 1] = i; namaJob[i] = JOB.namaJob(i) end     -- job mafia tidak ditampilkan
  end
  nJob = #ids
  if nJob > 0 then
    local hitung = hitungJob(pemain)
    local lebarSel = LEBAR / nJob
    for i = 1, nJob do
      local cx = kiri + lebarSel * (i - 0.5)
      gambarIkon(ids[i], cx, yJob + 0.006)
      teks(namaJob[ids[i]], cx, yJob + 0.029, 0.30, 255, 255, 255, true)
      teks(tostring(hitung[ids[i]] or 0), cx, yJob + 0.047, 0.40, 255, 255, 255, true)
    end
  end

  -- tabel pemain: Nama | ID | Ping (x4)
  local yHead = yJob + hJob
  local lebarGrup = (LEBAR - 0.03) / KOLOM
  local gx0 = kiri + 0.015
  for k = 0, KOLOM - 1 do
    local gx = gx0 + k * lebarGrup
    teks("Nama", gx,         yHead + 0.010, 0.32, 255, 255, 255, false)
    teks("ID",   gx + 0.070, yHead + 0.010, 0.32, 255, 255, 255, false)
    teks("Ping", gx + 0.095, yHead + 0.010, 0.32, 255, 255, 255, false)
  end

  local yTabel = yHead + hHead
  for i, p in ipairs(pemain) do
    if i > baris * KOLOM then break end
    local r = math.floor((i - 1) / KOLOM)
    local k = (i - 1) % KOLOM
    local gx = gx0 + k * lebarGrup
    local y = yTabel + r * TINGGI_BARIS
    teks(potong(p.nama, 11), gx,         y, 0.34, 255, 255, 255, false)
    teks(tostring(p.id),     gx + 0.070, y, 0.34, 255, 255, 255, false)
    if p.jeda then
      teks("Jeda", gx + 0.095, y, 0.34, 255, 220, 100, false)
    elseif p.ping then
      local pr, pg, pb = warnaPing(p.ping)
      teks(tostring(math.floor(p.ping)), gx + 0.095, y, 0.34, pr, pg, pb, false)
      teks("ms", gx + 0.095 + 0.022, y, 0.34, 255, 255, 255, false)
    else
      teks("-", gx + 0.095, y, 0.34, 255, 255, 255, false)
    end
  end

  -- .serverinfo: tengah bawah
  local mulai = ROLEPLAY.mulai()
  local main = mulai and (GetGameTimer() - mulai) or 0
  local ping = ROLEPLAY.ping()
  local info = string.format("Warga: %d   |   Anda di Kota: %s   |   Ping: %s",
    jumlah, jam(main), ping and (math.floor(ping) .. " ms") or "-")
  teks(info, X0, TOP + total - hInfo + 0.010, 0.34, 255, 255, 255, true)
end

local function perbaruiAlfa(sekarang)
  local dt = sekarang - tAlfa
  tAlfa = sekarang
  if dt < 0 or dt > 200 then dt = 16 end
  local langkah = dt / FADE_MS
  if terbuka then alfa = math.min(1.0, alfa + langkah)
  else alfa = math.max(0.0, alfa - langkah) end
end

CreateThread(function()
  while true do
    local sekarang = GetGameTimer()
    if ROLEPLAY and ROLEPLAY.aktif() then
      local mod = tahan(TOMBOL_MOD)
      if mod and tekan(TOMBOL_UTAMA) and not (OBROLAN and OBROLAN.sibuk and OBROLAN.sibuk()) then
        terbuka = not terbuka
        if terbuka then tMinta = 0; tLapor = 0 end
      end
      if mod and tekan(201) then terbuka = false end         -- L1 + X membuka menu admin: tutup scoreboard
      if terbuka and truthy(N.IS_PAUSE_MENU_ACTIVE()) then terbuka = false; alfa = 0.0 end

      -- lapor job/duty/ping ke relay tiap 5 detik (langsung saat papan dibuka), minta papan tiap 3 detik selama terbuka
      if sekarang - tLapor > 5000 then
        tLapor = sekarang
        ROLEPLAY.lapor((JOB and JOB.job and JOB.job()) or 0, JOB and JOB.duty and JOB.duty(), ROLEPLAY.ping())
      end
      if terbuka and sekarang - tMinta > 3000 then
        tMinta = sekarang
        ROLEPLAY.mintaPapan()
      end
    elseif terbuka then
      terbuka = false
      alfa = 0.0
    end

    perbaruiAlfa(sekarang)
    if alfa > 0.0 and ROLEPLAY and ROLEPLAY.aktif() then gambar() end
    Wait(0)
  end
end)
