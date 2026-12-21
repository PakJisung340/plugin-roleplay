#!/usr/bin/env python3
"""Ubah ikon roda menu (assets/menu/*.png, dari lucky_menu) menjadi scripts/embed/ikon_menu.lua.

Sama seperti embed_items.py: GTA V tidak bisa menggambar PNG dari file, jadi tiap gambar dipecah menjadi kotak warna
(DRAW_RECT) dengan batas jumlah kotak per tingkat detail, karena PS4 hanya menggambar sekitar 400 kotak per frame:
  k = darurat (paling kecil)   t = sangat kecil   s = kecil (tile biasa)   b = besar (tile yang sedang disorot)
lucky_menu.lua memilih tingkat yang muat di sisa jatah kotak (RECTB di rectbudget.lua).
Cara pakai (dari folder repo):  python3 tools/embed_menu.py        Butuh: pip install pillow numpy
Ikon baru: taruh PNG di assets/menu/ lalu tambahkan namanya (tanpa .png) di IKON di bawah, jalankan ulang.
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ikon_enc as E

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SRC = os.path.join(ROOT, "assets", "menu")
OUT = os.path.join(ROOT, "scripts", "embed", "ikon_menu.lua")

LOD = [("k", 10, 4), ("t", 20, 6), ("s", 40, 8), ("b", 100, 8)]    # (nama, batas jumlah kotak, jumlah warna)
NCOL = 8
TERANG_MIN = 110             # ikon gelap (HP, helm, kunci, topeng) diangkat supaya terlihat di tile gelap
ALPHA_GAMBAR = 80
LATAR = (22, 28, 36)         # warna tile menu

IKON = ["hp", "inventory", "pakaian", "animation", "document", "billing", "idcard", "mobil",
        "home", "changeseat", "engine", "doors", "trunk", "hood",
        "kembali", "kanan-depan", "kanan-belakang", "kiri-belakang", "kiri-depan",
        "cktp", "ktp", "csim", "sim", "csenjata", "senjata", "key", "trunke",
        "earphone", "helm", "celana", "baju", "kacamata", "sandal", "topeng"]

def main():
    o = ["-- GENERATED oleh tools/embed_menu.py dari assets/menu/*.png - jangan diedit tangan.",
         "-- Tiap ikon: t/s/b = ikon dengan jumlah kotak makin banyak. { lebar, tinggi, palet hex, data }.",
         "-- Data = 5 huruf per kotak: x, y, lebar, tinggi, nomor warna. Urutan data = urutan gambar (cat berlapis).",
         "IKON_MENU = IKON_MENU or {}"]
    total = 0
    for nama in IKON:
        p = os.path.join(SRC, nama + ".png")
        if not os.path.exists(p):
            sys.exit("ERROR: assets/menu/%s.png tidak ada" % nama)
        im = E.siapkan(p, LATAR, TERANG_MIN, ALPHA_GAMBAR)
        bag, info = [], []
        for lod, batas, ncol in LOD:
            s, g, pal, rects = E.cocok(im, batas, ncol, LATAR, TERANG_MIN, ALPHA_GAMBAR)
            bag.append("%s=%s" % (lod, E.serialisasi(g, pal, rects)))
            info.append("%s:%d" % (lod, len(rects)))
            total += len(rects)
        o.append('IKON_MENU["%s"]={%s}' % (nama, ",".join(bag)))
        print("%-16s %s" % (nama, " ".join(info)))
    open(OUT, "w", encoding="utf-8").write("\n".join(o) + "\n")
    print("ditulis", OUT, "-", len(IKON), "ikon,", total, "kotak,", os.path.getsize(OUT), "byte")

main()
