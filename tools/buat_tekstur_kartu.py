#!/usr/bin/env python3
"""Siapkan gambar kartu HD (assets/kartu/*.png) menjadi file .dds untuk dimasukkan ke texture dictionary "kartu_id".

Langkah:
  1. python3 tools/buat_tekstur_kartu.py          -> out_kartu/idcard.dds, license.dds, firearm.dds (512x256, DXT5)
  2. OpenIV: buat kartu_id.ytd (Import DDS, nama tekstur = idcard / license / firearm / polri / rs), lalu ubah ke format PS4
     dengan konverter ytd2otd milikmu, taruh di folder stream/ yang dimuat game.
  2b. Bungkus kartu_id.otd (dan setup2.xml) menjadi dlc.rpf PS4, taruh di server: <folder relay.py>/unduhan/kartu/dlc.rpf
      PS4 mengunduhnya otomatis saat masuk Roleplay (scripts/embed/unduh_dlc.lua), lalu memasangnya ke /data/GoldHEN/Roleplay/dlc/kartu/.
  3. Di game, lucky_menu.lua otomatis memakai DRAW_SPRITE bila dictionary "kartu_id" ada; kalau tidak ada, pakai kotak warna lama.
Butuh: pip install pillow
"""
import os
from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SRC = os.path.join(ROOT, "assets", "kartu")
OUT = os.path.join(ROOT, "out_kartu")
NAMA = ["idcard", "license", "firearm"]
FORMAT = "DXT5"           # "DXT5" (alpha halus) atau "DXT1" (paling kecil, tanpa alpha)
W, H = 512, 256          # pangkat dua (wajib bagus untuk GTA); sprite digambar dengan rasio kartu asli 457:272


def tulis_dds(im, path):
    """DDS terkompresi DXT5 (satu texture 512x256 = ~131 KB, dulu A8R8G8B8 tanpa kompresi = 524 KB; ukuran dlc.rpf ikut turun sekitar 4x).
    dlc.rpf besar (>~2 MB) sulit diunduh PS4 lewat tunnel UDP dan sering tidak pernah selesai. Pakai FORMAT = \"DXT1\" (65 KB, tanpa alpha) kalau mau lebih kecil lagi."""
    im.convert("RGBA").save(path, pixel_format=FORMAT)


def main():
    os.makedirs(OUT, exist_ok=True)
    for n in NAMA:
        im = Image.open(os.path.join(SRC, n + ".png")).convert("RGBA")
        im = im.resize((W, H), Image.LANCZOS)
        im.save(os.path.join(OUT, n + ".png"))
        tulis_dds(im, os.path.join(OUT, n + ".dds"))
        print("ok", n, im.size)
    # logo Polri untuk MDT (mdt.lua): assets/kartu/polri.png, persegi 256x256 berlatar transparan
    im = Image.open(os.path.join(SRC, "polri.png")).convert("RGBA").resize((256, 256), Image.LANCZOS)
    tulis_dds(im, os.path.join(OUT, "polri.dds"))
    print("ok polri", im.size)
    # logo Rumah Sakit untuk tablet medis (mdt.lua): assets/kartu/rs.png, persegi 256x256 berlatar transparan
    im = Image.open(os.path.join(SRC, "rs.png")).convert("RGBA").resize((256, 256), Image.LANCZOS)
    tulis_dds(im, os.path.join(OUT, "rs.dds"))
    print("ok rs", im.size)

main()
