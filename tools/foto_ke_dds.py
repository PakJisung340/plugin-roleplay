#!/usr/bin/env python3
"""Ubah gambar foto menjadi DDS untuk texture dictionary "phone_foto" (tekstur bernama f<id>, 256x256 DXT1 = ~32 KB per foto).

Taruh gambar di  foto/masuk/<id>.png  (atau .jpg), <id> = nomor foto di Galeri (tampil sebagai "Foto #<id>").
  python3 tools/foto_ke_dds.py            -> foto/dds/f<id>.dds untuk semua gambar di foto/masuk
  python3 tools/foto_ke_dds.py --tandai   -> tulis foto/terpasang.txt (semua id di foto/dds). Jalankan SETELAH dlc.rpf baru ada di unduhan/foto/.

Langkah berikutnya sama dengan paket "kartu" (lihat tools/buat_tekstur_kartu.py):
  1. OpenIV: buat phone_foto.ytd, Import semua DDS di foto/dds (nama tekstur = f<id>, tanpa .dds).
  2. Ubah ke format PS4 dengan konverter ytd2otd milikmu, bungkus bersama setup2.xml (GROUP_FOTO) menjadi dlc.rpf.
  3. Taruh di server: unduhan/foto/dlc.rpf, lalu  python3 tools/foto_ke_dds.py --tandai
Catatan: paket yang SUDAH terpasang di PS4 tidak bisa diganti saat game berjalan; paket foto yang diperbarui baru terpakai setelah game dijalankan ulang
(sifat unduh_dlc.lua). Foto baru yang belum ada di paket tetap tampil sebagai kartu catatan sampai paket diperbarui.
Butuh: pip install pillow
"""
import os, re, sys
from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
MASUK = os.path.join(ROOT, "foto", "masuk")
KELUAR = os.path.join(ROOT, "foto", "dds")
TERPASANG = os.path.join(ROOT, "foto", "terpasang.txt")
UKURAN = 256


def tengah_persegi(im):
    w, h = im.size
    s = min(w, h)
    return im.crop(((w - s) // 2, (h - s) // 2, (w - s) // 2 + s, (h - s) // 2 + s))


def main():
    if "--tandai" in sys.argv:
        ids = sorted(int(m.group(1)) for f in os.listdir(KELUAR) if (m := re.fullmatch(r"f(\d+)\.dds", f)))
        with open(TERPASANG, "w", encoding="utf-8") as f:
            f.write("\n".join(str(i) for i in ids) + "\n")
        print("terpasang.txt:", len(ids), "foto")
        return
    os.makedirs(MASUK, exist_ok=True)
    os.makedirs(KELUAR, exist_ok=True)
    n = 0
    for nama in sorted(os.listdir(MASUK)):
        m = re.fullmatch(r"(\d+)\.(png|jpg|jpeg)", nama, re.I)
        if not m:
            continue
        im = tengah_persegi(Image.open(os.path.join(MASUK, nama)).convert("RGBA")).resize((UKURAN, UKURAN), Image.LANCZOS)
        im.save(os.path.join(KELUAR, "f%d.dds" % int(m.group(1))), pixel_format="DXT1")
        n += 1
        print("ok f%d.dds" % int(m.group(1)))
    print(n, "foto diubah ->", KELUAR)


main()
