#!/usr/bin/env python3
"""Siapkan ikon item (assets/items/*.png) dan ikon menu (assets/menu/*.png) menjadi file .dds untuk texture dictionary
"ikon_item" dan "ikon_menu" (dipakai scripts/embed/ikon_sprite.lua lewat DRAW_SPRITE, tanpa memakan jatah DRAW_RECT).

Langkah:
  1. python3 tools/buat_tekstur_ikon.py            -> out_ikon/ikon_item/*.dds (256x128) dan out_ikon/ikon_menu/*.dds (128x128)
                                                      + preview/ (PNG hasil akhir untuk dicek) + daftar_texture.txt
  2. OpenIV: buat ikon_item.ytd dan ikon_menu.ytd, Import DDS semua file di foldernya (nama texture = nama file tanpa .dds;
     pilih format DXT5 + buat mipmap supaya kecil dan halus), lalu ubah ke format PS4 dengan ytd2otd milikmu -> ikon_item.otd, ikon_menu.otd.
  3. Taruh kedua .otd di folder stream yang sama dengan kartu_id.otd di dalam dlc.rpf kartu, bungkus ulang, ganti
     <folder relay.py>/unduhan/kartu/dlc.rpf. PS4 mengunduh versi baru otomatis; dipakai setelah game dijalankan ulang.
  4. Build ulang PRX (scripts/embed/ikon_sprite.lua sudah ada di embed.txt). Tanpa DLC, tampilan lama (kotak warna) tetap dipakai.

Aturan nama: item = kode item (uang, roti, burger, air, soda, WEAPON_*); menu = nama ikon dengan "-" diganti "_" (kanan-depan -> kanan_depan).
Ikon baru: taruh PNG di assets/..., tambahkan namanya di daftar bawah (dan di tools/embed_items.py / embed_menu.py untuk cadangan kotak),
atau isi IKON_SPRITE.EKSTRA di ikon_sprite.lua kalau tidak mau ikut cadangan kotak.
Butuh: pip install pillow numpy
"""
import os, sys
import numpy as np
from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SRC_ITEM = os.path.join(ROOT, "assets", "items")
SRC_MENU = os.path.join(ROOT, "assets", "menu")
OUT = os.path.join(ROOT, "out_ikon")

ITEM_W, ITEM_H = 256, 128       # rasio 2:1 (harus sama dengan JENIS.item.ar di ikon_sprite.lua)
MENU_W, MENU_H = 128, 128       # rasio 1:1
ISI = 0.94                      # gambar memenuhi sekian bagian kanvas (sisanya tepi transparan)
TERANG_MIN = 105                # foto gelap (senjata) dinaikkan supaya terlihat di slot gelap; menu: 110
ALIAS = {"uang": "cash", "roti": "bread", "air": "water"}
KODE = ["uang", "roti", "burger", "air", "soda"]
KODE += [f[:-4] for f in sorted(os.listdir(SRC_ITEM)) if f.startswith("WEAPON_") and f.endswith(".png")]
# item tambahan (tools/katalog_item.py -> tools/kode_item_baru.txt, dibuat tools/tambah_item.py); file ikon = assets/items/<kode>.png
_BARU = os.path.join(os.path.dirname(os.path.abspath(__file__)), "kode_item_baru.txt")
if os.path.exists(_BARU):
    KODE += [k for k in open(_BARU).read().split() if k not in KODE]
KODE += [k for k in ["mujair", "nila", "lele", "kembung", "bandeng", "ikanmas", "patin", "tongkol", "pompano", "gurame", "tenggiri", "kakapmerah", "kerapu"] if k not in KODE]   # ikan
KODE += [k for k in ["kembangapi1", "kembangapi2", "kembangapi3"] if k not in KODE]   # petasan
IKON_MENU = ["hp", "inventory", "pakaian", "animation", "document", "billing", "idcard", "mobil",
             "home", "changeseat", "engine", "doors", "trunk", "hood",
             "kembali", "kanan-depan", "kanan-belakang", "kiri-belakang", "kiri-depan",
             "cktp", "ktp", "csim", "sim", "csenjata", "senjata", "key", "trunke",
             "earphone", "helm", "celana", "baju", "kacamata", "sandal", "topeng"]


def tulis_dds_argb(im, path):
    """DDS tanpa kompresi A8R8G8B8 (paling aman dibaca OpenIV). OpenIV bisa memampatkannya ke DXT5 saat Import."""
    w, h = im.size
    px = im.convert("RGBA").tobytes("raw", "BGRA")
    hdr = bytearray(128)
    def u32(o, v): hdr[o:o + 4] = int(v).to_bytes(4, "little")
    hdr[0:4] = b"DDS "
    u32(4, 124); u32(8, 0x1 | 0x2 | 0x4 | 0x1000 | 0x8)      # CAPS|HEIGHT|WIDTH|PIXELFORMAT|PITCH
    u32(12, h); u32(16, w); u32(20, w * 4)
    u32(76, 32); u32(80, 0x1 | 0x40)                           # ALPHAPIXELS|RGB
    u32(88, 32); u32(92, 0x00FF0000); u32(96, 0x0000FF00); u32(100, 0x000000FF); u32(104, 0xFF000000)
    u32(108, 0x1000)
    open(path, "wb").write(bytes(hdr) + px)


def kanvas(png, w, h, terang_min):
    """Muat PNG, potong ke area terlihat, muat ke kanvas w x h (rasio dijaga, tepi transparan), naikkan kecerahan kalau gelap."""
    im = Image.open(png).convert("RGBA")
    bb = im.getchannel("A").point(lambda a: 255 if a > 8 else 0).getbbox()
    if bb:
        im = im.crop(bb)
    a = np.asarray(im).astype(np.float32)
    opaque = a[..., 3] > 8
    if opaque.any():
        # piksel transparan diberi warna rata-rata gambar supaya tepi tidak gelap/putih saat diperkecil
        a[~opaque, :3] = a[opaque, :3].mean(axis=0)
    im = Image.fromarray(a.astype(np.uint8), "RGBA")
    s = min(w * ISI / im.width, h * ISI / im.height)
    nw, nh = max(1, round(im.width * s)), max(1, round(im.height * s))
    im = im.resize((nw, nh), Image.LANCZOS)
    arr = np.asarray(im).astype(np.float32)
    al = arr[..., 3] > 24
    if al.any():
        lum = float((arr[..., :3][al] @ np.array([0.299, 0.587, 0.114])).mean())
        if 1 <= lum < terang_min:
            arr[..., :3] = np.clip(arr[..., :3] * min(terang_min / lum, 2.5), 0, 255)
    im = Image.fromarray(arr.astype(np.uint8), "RGBA")
    latar = tuple(int(v) for v in arr[..., :3][al].mean(axis=0)) + (0,) if al.any() else (0, 0, 0, 0)
    out = Image.new("RGBA", (w, h), latar)
    out.paste(im, ((w - nw) // 2, (h - nh) // 2))
    return out


def buat(nama_dict, daftar, src, w, h, terang_min, nama_tex, nama_file):
    d = os.path.join(OUT, nama_dict)
    pv = os.path.join(OUT, "preview", nama_dict)
    os.makedirs(d, exist_ok=True); os.makedirs(pv, exist_ok=True)
    tex = []
    for k in daftar:
        p = os.path.join(src, nama_file(k) + ".png")
        if not os.path.exists(p):
            sys.exit("ERROR: %s tidak ada" % p)
        im = kanvas(p, w, h, terang_min)
        t = nama_tex(k)
        tulis_dds_argb(im, os.path.join(d, t + ".dds"))
        im.save(os.path.join(pv, t + ".png"))
        tex.append(t)
    print("%-10s %3d texture %dx%d" % (nama_dict, len(tex), w, h))
    return tex


def main():
    os.makedirs(OUT, exist_ok=True)
    ti = buat("ikon_item", KODE, SRC_ITEM, ITEM_W, ITEM_H, TERANG_MIN, lambda k: k, lambda k: ALIAS.get(k, k))
    tm = buat("ikon_menu", IKON_MENU, SRC_MENU, MENU_W, MENU_H, 110, lambda k: k.replace("-", "_"), lambda k: k)
    with open(os.path.join(OUT, "daftar_texture.txt"), "w", encoding="utf-8") as f:
        f.write("ikon_item.ytd (%d):\n  %s\n\nikon_menu.ytd (%d):\n  %s\n" % (len(ti), "\n  ".join(ti), len(tm), "\n  ".join(tm)))
    mb = sum(os.path.getsize(os.path.join(dp, x)) for dp, _, fs in os.walk(OUT) for x in fs if x.endswith(".dds")) / 1048576
    print("DDS total %.1f MB (ARGB tanpa kompresi); setelah Import DXT5 di OpenIV jauh lebih kecil" % mb)
    print("ditulis", OUT)


main()
