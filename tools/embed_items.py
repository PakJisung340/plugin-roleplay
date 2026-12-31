#!/usr/bin/env python3
"""Ubah foto ikon item (assets/items/*.png) menjadi scripts/embed/ikon_item.lua.

GTA V tidak bisa menggambar PNG langsung dari file, jadi tiap foto diperkecil lalu dipecah menjadi kotak-kotak
berwarna (DRAW_RECT). PENTING: PS4 hanya menggambar sekitar 400 DRAW_RECT per frame, sisanya dibuang. Karena itu tiap
item dibuat dalam 4 tingkat detail dengan batas jumlah kotak (lihat tools/ikon_enc.py):
  k = darurat (paling kecil)   t = sangat kecil   s = kecil (grid saat ramai)   m = sedang (grid saat lega)   b = besar (panel rincian)
inventory.lua memilih tingkat yang muat di sisa jatah kotak tiap frame (RECTB di rectbudget.lua).
Cara pakai (dari folder repo):  python3 tools/embed_items.py        Butuh: pip install pillow numpy
Tambah item baru: taruh PNG di assets/items/, tambahkan namanya di KODE di bawah, jalankan ulang.
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ikon_enc as E

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SRC = os.path.join(ROOT, "assets", "items")
OUT = os.path.join(ROOT, "scripts", "embed", "ikon_item.lua")

LOD = [("k", 8, 5), ("t", 14, 7), ("s", 30, 10), ("m", 56, 12), ("b", 110, 14)]   # (nama, batas jumlah kotak, jumlah warna)
NCOL = 12                                              # warna per ikon
TERANG_MIN = 105                                       # foto senjata yang gelap diangkat supaya terlihat di latar gelap
ALPHA_GAMBAR = 80
LATAR = (24, 30, 37)                                   # warna latar kotak inventory

# kode item di inventory.lua -> nama file di assets/items (tanpa .png). Selain ini nama kode = nama file.
ALIAS = {"uang": "cash", "roti": "bread", "air": "water"}
KODE = ["uang", "roti", "burger", "air", "soda"]
KODE += [f[:-4] for f in sorted(os.listdir(SRC)) if f.startswith("WEAPON_") and f.endswith(".png")]
KODE += ["mujair", "nila", "lele", "kembung", "bandeng", "ikanmas", "patin", "tongkol", "pompano", "gurame", "tenggiri", "kakapmerah", "kerapu"]   # ikan (tools/gambar_ikan.py)
KODE += ["kembangapi1", "kembangapi2", "kembangapi3"]   # petasan (tools/gambar_petasan.py)

def main():
    o = ["-- GENERATED oleh tools/embed_items.py dari assets/items/*.png - jangan diedit tangan.",
         "-- Tiap item: t/s/m/b = ikon dengan jumlah kotak makin banyak. { lebar, tinggi, palet hex, data }.",
         "-- Data = 5 huruf per kotak: x, y, lebar, tinggi, nomor warna (alfabet base64 0-9A-Za-z+/). Urutan data = urutan gambar (cat berlapis).",
         "IKON_ITEM = IKON_ITEM or {}"]
    total = 0
    for kode in KODE:
        nf = ALIAS.get(kode, kode)
        p = os.path.join(SRC, nf + ".png")
        if not os.path.exists(p):
            sys.exit("ERROR: assets/items/%s.png tidak ada" % nf)
        im = E.siapkan(p, LATAR, TERANG_MIN, ALPHA_GAMBAR)
        bag, info = [], []
        for nama, batas, ncol in LOD:
            s, g, pal, rects = E.cocok(im, batas, ncol, LATAR, TERANG_MIN, ALPHA_GAMBAR)
            bag.append("%s=%s" % (nama, E.serialisasi(g, pal, rects)))
            info.append("%s:%d" % (nama, len(rects)))
            total += len(rects)
        o.append('IKON_ITEM["%s"]={%s}' % (kode, ",".join(bag)))
        print("%-22s %s" % (kode, " ".join(info)))
    open(OUT, "w", encoding="utf-8").write("\n".join(o) + "\n")
    print("ditulis", OUT, "-", len(KODE), "item,", total, "kotak,", os.path.getsize(OUT), "byte")

main()
