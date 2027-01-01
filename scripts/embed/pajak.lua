-- pajak.lua: pajak kendaraan harian. Tiap 24 jam (waktu nyata) dipotong otomatis dari saldo bank.
--   * Tarif = PERSEN dari harga dealer (vehicleshop.lua), dijumlahkan untuk semua kendaraan milik.
--   * Kendaraan di luar katalog dealer (Kendaraan Import / resource) memakai PAJAK_NON_DEALER.
--   * Saldo kurang: dipotong sebisanya, sisanya jadi tunggakan dan ditagih di hari berikutnya.
--   * Offline beberapa hari: saat masuk hanya ditagih SATU hari.
--   * Disimpan di database PC bersama data karakter: pajak=<waktu tagihan terakhir>, pajak_hutang=<tunggakan>.

local PERSEN           = 1        -- persen harga dealer per hari (Faggio $19, Zentorno $15.000)
local PAJAK_NON_DEALER = 0        -- pajak tetap per hari untuk kendaraan non-dealer
local HARI             = 86400    -- detik antar tagihan (untuk uji coba bisa diisi 60)
local HUTANG_MAKS      = 999999999

local function grup(n)            -- 15000 -> "15,000"
  local s = tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return (s:gsub("^,", ""))
end

local function kabar(s, tipe)
  if NOTIF and NOTIF.kirim then NOTIF.kirim(s, tipe, 8000) else native.notify(s) end   -- kanan atas (notif.lua)
end

local function sekarang()         -- detik sejak 1970 dari jam PS4
  local t = SINKRON_DUNIA and SINKRON_DUNIA.epoch and SINKRON_DUNIA.epoch()
  if t then return t end
  local ok, w = pcall(os.time)
  return ok and w or nil
end

local function totalPajak(milik)
  local harga = {}
  local _, katalog = VEHICLESHOP.katalog()
  for _, v in ipairs(katalog) do harga[native.joaat(v.model) & 0xFFFFFFFF] = v.price end
  local total = 0
  for _, k in ipairs(milik) do
    local h = harga[k.model & 0xFFFFFFFF]
    total = total + (h and math.floor(h * PERSEN / 100 + 0.5) or PAJAK_NON_DEALER)
  end
  return total
end

local function periksa()
  -- saldo dan daftar kendaraan WAJIB sudah dimuat: memotong sebelum itu bisa menimpa saldo dengan 0
  if not (ROLEPLAY and ROLEPLAY.aktif() and ROLEPLAY.siap()) then return end
  if not (BANK and BANK.dimuat and VEHICLESHOP and VEHICLESHOP.siap()) then return end
  local now = sekarang()
  if not now then return end

  local milik = VEHICLESHOP.milik()
  local terakhir, hutang = ROLEPLAY.pajakNow or 0, ROLEPLAY.pajakHutang or 0

  if #milik == 0 and hutang == 0 then                 -- tidak punya kendaraan: hitungan berhenti
    if terakhir ~= 0 then ROLEPLAY.simpanPajak(0, 0) end
  elseif terakhir == 0 then                           -- baru punya kendaraan: tagihan pertama 24 jam lagi
    ROLEPLAY.simpanPajak(now, hutang)
    local total = totalPajak(milik)
    if total > 0 then
      kabar("Pajak kendaraan $" .. grup(total) .. " per hari\nDipotong otomatis dari bank, pertama 24 jam lagi", "info")
    end
  elseif terakhir > now + 300 then                    -- jam PS4 dimundurkan: mulai hitung ulang
    ROLEPLAY.simpanPajak(now, hutang)
  elseif now - terakhir >= HARI then
    local tagihan = math.min(totalPajak(milik) + hutang, HUTANG_MAKS)
    local bayar = math.min(BANK.saldo(), tagihan)
    local sisa = tagihan - bayar
    ROLEPLAY.pajakNow, ROLEPLAY.pajakHutang = now, sisa
    BANK.kurang(bayar)                                -- satu kali simpan: saldo + catatan pajak
    if tagihan == 0 then return end
    if sisa == 0 then
      kabar("Pajak kendaraan dibayar $" .. grup(bayar) .. "\nSisa saldo bank $" .. grup(BANK.saldo()), "success")
    else
      kabar("Saldo bank tidak cukup untuk pajak\nDibayar $" .. grup(bayar) .. ", tunggakan $" .. grup(sisa), "warning")
    end
  end
end

CreateThread(function()
  while true do
    Wait(5000)
    local ok, err = pcall(periksa)
    if not ok then log("pajak: " .. tostring(err)) end
  end
end)
