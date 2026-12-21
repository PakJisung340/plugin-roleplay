-- Jatah DRAW_RECT per frame (dimuat PERTAMA lewat embed.txt, dipakai inventory.lua dan lucky_menu.lua).
--
-- Masalah yang diselesaikan: GTA V di PS4 hanya menggambar sekitar 400 DRAW_RECT per frame, sisanya DIBUANG tanpa pesan galat.
-- Ikon digambar dari kotak warna (ikon_item.lua / ikon_menu.lua), jadi kalau jumlah kotak ikon + HUD + slot lebih dari batas,
-- ikon yang digambar belakangan tampil kosong atau terpotong. Solusinya: tiap ikon punya beberapa tingkat detail
-- (k < t < s < m < b, makin besar makin banyak kotak) dan skrip memilih tingkat yang muat di sisa jatah frame itu.
--
-- KALAU MASIH ADA IKON YANG HILANG: turunkan LIMIT (mis. 360). Kalau semua ikon utuh dan mau lebih tajam: naikkan LIMIT (mis. 460).
RECTB = RECTB or {}
RECTB.LIMIT = 400        -- perkiraan batas DRAW_RECT per frame di PS4 (dari screenshot: ikon mulai hilang di kotak ke ~400)
RECTB.DASAR = 50         -- kotak yang dipakai skrip lain di frame yang sama (HUD, watermark, notifikasi)

local URUT = { "k", "t", "s", "m", "b" }
RECTB.URUT = URUT
-- jumlah kotak MAKSIMUM per tingkat (sama dengan LOD di tools/embed_items.py dan tools/embed_menu.py)
RECTB.NOMINAL_ITEM = { k = 10, t = 14, s = 30, m = 56, b = 110 }
RECTB.NOMINAL_MENU = { k = 10, t = 20, s = 40, b = 100 }

-- sisa jatah untuk ikon setelah dikurangi kotak non-ikon (`lain`: perkiraan kotak latar, bingkai, bar, dll di layar ini)
function RECTB.anggaran(lain)
  return math.max(0, RECTB.LIMIT - RECTB.DASAR - (lain or 0))
end

local function indeks(t) for i, v in ipairs(URUT) do if v == t then return i end end return 1 end

-- tingkat terbesar (tidak lebih dari `maks`) yang muat dalam `anggaran` untuk SATU ikon; paling kecil kalau tidak ada yang muat
function RECTB.terbesar(anggaran, nominal, maks)
  local hasil, batas = "k", indeks(maks or "b")
  for i = 1, batas do
    local t = URUT[i]
    if nominal[t] and nominal[t] <= anggaran then hasil = t end
  end
  return hasil
end

-- tingkat seragam untuk `n` ikon dalam `anggaran`, plus tingkat satu tangga lebih besar untuk ikon yang sedang dipilih
-- (kalau jatah masih cukup). Mengembalikan: tingkatUmum, tingkatTerpilih
function RECTB.rata(n, anggaran, nominal, maks)
  n = math.max(n, 1)
  local umum, batas = "k", indeks(maks or "b")
  local iu = 1
  for i = 1, batas do
    local t = URUT[i]
    if nominal[t] and nominal[t] * n <= anggaran then umum, iu = t, i end
  end
  local pilih = umum
  for i = iu + 1, batas do
    local t = URUT[i]
    if nominal[t] and nominal[t] + nominal[umum] * (n - 1) <= anggaran then pilih = t end
  end
  return umum, pilih
end

-- ambil data ikon untuk tingkat `tingkat`; kalau ikon itu tidak punya, turun ke tingkat yang lebih kecil
function RECTB.data(d, tingkat)
  if not d then return nil end
  for i = indeks(tingkat or "s"), 1, -1 do
    if d[URUT[i]] then return d[URUT[i]], URUT[i] end
  end
  for i = 1, #URUT do if d[URUT[i]] then return d[URUT[i]], URUT[i] end end
  return nil
end
