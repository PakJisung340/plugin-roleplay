#!/usr/bin/env python3
"""Pengubah gambar PNG -> kotak warna (DRAW_RECT) untuk ikon inventory dan roda menu.

Kenapa ada file ini:
  GTA V di PS4 hanya menggambar sekitar 400 DRAW_RECT per frame; sisanya DIBUANG tanpa pesan galat.
  Encoder lama memakai 150-1300 kotak per ikon, jadi ikon pertama lengkap, ikon berikutnya kosong/terpotong.
  Encoder ini membuat beberapa tingkat detail (LOD) per gambar, masing-masing dengan batas jumlah kotak:
  t = sangat kecil, s = kecil, m = sedang, b = besar. Skrip Lua memilih LOD sesuai sisa jatah kotak di frame itu.

Teknik hemat kotak (cat berlapis / "painter"):
  Warna digambar berurutan; piksel yang nanti ditimpa warna lain boleh ikut tertutup kotak warna sebelumnya
  ("don't care"), jadi satu kotak besar bisa menggantikan puluhan kotak kecil. Urutan warna dicari yang paling hemat.
  Format data tetap: 5 huruf per kotak = x, y, lebar, tinggi, nomor warna (alfabet base64). URUTAN DATA = URUTAN GAMBAR.
"""
import math
import numpy as np
from PIL import Image

ALFABET = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+/"
SISI_MAKS = 62          # koordinat 0..63 muat di satu huruf


def angkat_terang(rgb, a, latar, terang_min, alpha_gambar):
    """Gambar gelap (senjata hitam, HP, kunci) diangkat dengan gamma supaya terlihat di latar gelap."""
    arr = np.asarray(rgb).astype(float)
    m = np.asarray(a) > alpha_gambar
    if not m.any():
        return rgb
    lum = 0.299 * arr[..., 0] + 0.587 * arr[..., 1] + 0.114 * arr[..., 2]
    rata = max(float(lum[m].mean()), 1.0)
    if rata >= terang_min:
        return rgb
    gam = max(0.35, math.log(terang_min / 255.0) / math.log(rata / 255.0))
    lut = [int(round(255 * (i / 255.0) ** gam)) for i in range(256)]
    out = rgb.point(lut * 3)
    out.paste(Image.new("RGB", rgb.size, latar), (0, 0), a.point(lambda v: 255 if v <= alpha_gambar else 0))
    return out


def siapkan(path, latar, terang_min, alpha_gambar):
    """Muat PNG, potong ke area terlihat, naikkan kecerahan bila gelap. Hasil: (RGB, alpha) ukuran asli terpotong."""
    im = Image.open(path).convert("RGBA")
    bb = im.getchannel("A").point(lambda a: 255 if a > 24 else 0).getbbox()
    im = im.crop(bb)
    # kotak persegi kecil tepi supaya hasil resize tidak terpotong; alpha dipisah agar warna tepi tidak "kotor"
    return im


def kecilkan(im, sisi, latar, terang_min, alpha_gambar):
    w, h = im.size
    s = sisi / max(w, h)
    nw, nh = max(1, round(w * s)), max(1, round(h * s))
    im2 = im.resize((nw, nh), Image.LANCZOS)
    a = im2.getchannel("A")
    rgb = Image.new("RGB", im2.size, latar)
    rgb.paste(im2, (0, 0), a)
    rgb = angkat_terang(rgb, a, latar, terang_min, alpha_gambar)
    return rgb, a


def kuantisasi(rgb, a, ncol, alpha_gambar):
    """Palet hanya dari piksel yang digambar (latar transparan tidak ikut mengotori palet). Hasil: grid indeks (-1 = kosong), palet."""
    arr = np.asarray(rgb)
    am = np.asarray(a) > alpha_gambar
    h, w = am.shape
    if not am.any():
        return np.full((h, w), -1, int), []
    strip = Image.fromarray(arr[am].reshape(-1, 1, 3).astype(np.uint8))
    q = strip.quantize(ncol, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    pal = q.getpalette()[:ncol * 3]
    pal = [tuple(pal[i:i + 3]) for i in range(0, len(pal), 3)]
    # petakan ke warna palet terdekat (tanpa dithering)
    P = np.array(pal, float)
    flat = arr.reshape(-1, 3).astype(float)
    d = ((flat[:, None, :] - P[None, :, :]) ** 2).sum(2)
    idx = d.argmin(1).reshape(h, w)
    g = np.where(am, idx, -1)
    # buang warna yang tidak terpakai & rapatkan nomor
    pakai = sorted(set(int(v) for v in np.unique(g) if v >= 0))
    remap = {o: i for i, o in enumerate(pakai)}
    g2 = np.vectorize(lambda v: remap.get(int(v), -1))(g) if len(pakai) else g
    return g2.astype(int), [pal[o] for o in pakai]


def haluskan(g):
    """Piksel yang sendirian (tak ada tetangga warna sama) diganti warna mayoritas tetangga: lebih sedikit kotak, bentuk tetap."""
    h, w = g.shape
    out = g.copy()
    for y in range(h):
        for x in range(w):
            c = g[y, x]
            if c < 0:
                continue
            cnt = {}
            same = 0
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    if dy == 0 and dx == 0:
                        continue
                    yy, xx = y + dy, x + dx
                    if 0 <= yy < h and 0 <= xx < w and g[yy, xx] >= 0:
                        v = g[yy, xx]
                        cnt[v] = cnt.get(v, 0) + 1
                        if v == c:
                            same += 1
            if same <= 1 and cnt:
                v, n = max(cnt.items(), key=lambda kv: kv[1])
                if v != c and n >= 4:
                    out[y, x] = v
    return out


def tutup_warna(R, A):
    """Tutup semua piksel R dengan kotak yang hanya boleh berada di A (R subset A). Rakus: kotak dengan tutupan terbanyak dari titik awal."""
    h, w = R.shape
    unc = R.copy()
    run = np.zeros((h, w + 1), int)
    for x in range(w - 1, -1, -1):
        run[:, x] = np.where(A[:, x], run[:, x + 1] + 1, 0)
    rects = []
    while unc.any():
        ys, xs = np.nonzero(unc)
        y0, x0 = int(ys[0]), int(xs[0])
        P = np.zeros((h + 1, w + 1), int)
        P[1:, 1:] = unc.cumsum(0).cumsum(1)
        wmin = 10 ** 9
        best = (-1, 1, 1)
        for y in range(y0, h):
            wmin = min(wmin, int(run[y, x0]))
            if wmin <= 0:
                break
            hh = y - y0 + 1
            gain = int(P[y + 1, x0 + wmin] - P[y0, x0 + wmin] - P[y + 1, x0] + P[y0, x0])
            if gain > best[0]:
                best = (gain, wmin, hh)
        _, ww, hh = best
        rects.append((x0, y0, ww, hh))
        unc[y0:y0 + hh, x0:x0 + ww] = False
    return rects


def cat_berlapis(g, urutan):
    """Semua kotak (x,y,w,h,warna) dalam urutan gambar, memakai urutan warna `urutan` (pertama = paling bawah)."""
    out = []
    for i, c in enumerate(urutan):
        R = g == c
        later = np.isin(g, urutan[i + 1:]) if i + 1 < len(urutan) else np.zeros_like(R)
        A = R | later
        for (x, y, w, h) in tutup_warna(R, A):
            out.append((x, y, w, h, c))
    return out


def cari_urutan(g, pal):
    """Coba beberapa urutan warna (luas, kecerahan, tukar-tukar) dan ambil yang paling sedikit kotaknya."""
    warna = [c for c in range(len(pal)) if (g == c).any()]
    if not warna:
        return [], []
    luas = {c: int((g == c).sum()) for c in warna}
    lum = {c: 0.299 * pal[c][0] + 0.587 * pal[c][1] + 0.114 * pal[c][2] for c in warna}
    kandidat = [sorted(warna, key=lambda c: -luas[c]), sorted(warna, key=lambda c: luas[c]),
                sorted(warna, key=lambda c: lum[c]), sorted(warna, key=lambda c: -lum[c])]
    best, bu = None, None
    for u in kandidat:
        r = cat_berlapis(g, u)
        if best is None or len(r) < len(best):
            best, bu = r, u
    # perbaikan lokal: tukar dua warna bersebelahan selama menghemat kotak
    for _ in range(2):
        berubah = False
        for i in range(len(bu) - 1):
            u = list(bu)
            u[i], u[i + 1] = u[i + 1], u[i]
            r = cat_berlapis(g, u)
            if len(r) < len(best):
                best, bu, berubah = r, u, True
        if not berubah:
            break
    return best, bu


def encode(im, sisi, ncol, latar, terang_min, alpha_gambar):
    rgb, a = kecilkan(im, sisi, latar, terang_min, alpha_gambar)
    g, pal = kuantisasi(rgb, a, ncol, alpha_gambar)
    g = haluskan(g)
    rects, urutan = cari_urutan(g, pal)
    return g, pal, rects


def render(g, pal, rects, latar, skala=6):
    h, w = g.shape
    im = Image.new("RGB", (w, h), latar)
    px = im.load()
    for (x, y, ww, hh, c) in rects:
        for yy in range(y, y + hh):
            for xx in range(x, x + ww):
                px[xx, yy] = pal[c]
    return im.resize((w * skala, h * skala), Image.NEAREST)


def cocok(im, batas, ncol, latar, terang_min, alpha_gambar, sisi_min=4):
    """Resolusi terbesar (sisi terpanjang, petak) yang jumlah kotaknya <= batas. Pencarian biner (jumlah kotak naik dengan resolusi)."""
    lo, hi = sisi_min, SISI_MAKS
    terbaik = None
    while lo <= hi:
        mid = (lo + hi) // 2
        g, pal, rects = encode(im, mid, ncol, latar, terang_min, alpha_gambar)
        if len(rects) <= batas:
            terbaik = (mid, g, pal, rects)
            lo = mid + 1
        else:
            hi = mid - 1
    if terbaik is None:
        s = sisi_min
        g, pal, rects = encode(im, s, ncol, latar, terang_min, alpha_gambar)
        terbaik = (s, g, pal, rects)
    return terbaik


def serialisasi(g, pal, rects):
    h, w = g.shape
    # pakai ukuran grid sebenarnya (setelah dipotong oleh resize), bukan sisi
    ph = "".join("%02x%02x%02x" % tuple(c) for c in pal)
    data = "".join(ALFABET[x] + ALFABET[y] + ALFABET[ww] + ALFABET[hh] + ALFABET[c] for (x, y, ww, hh, c) in rects)
    return '{%d,%d,"%s","%s"}' % (w, h, ph, data)
