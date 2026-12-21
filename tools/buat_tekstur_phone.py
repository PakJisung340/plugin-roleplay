#!/usr/bin/env python3
"""Buat tekstur UI ponsel (phone.lua) HALUS dan siap dimasukkan ke YTD:  texture dictionary "phone_ui" dan "phone_bg".

  python3 tools/buat_tekstur_phone.py   -> out_phone/png/*.png (untuk dilihat) dan out_phone/dds/ui/*.dds, out_phone/dds/bg/*.dds

phone_ui : bentuk putih (ditint oleh skrip) bulat, rr_kotak, rr_wide, rr_tall  + ikon berwarna ic_*  (DXT5, alpha halus)
phone_bg : wallpaper bg1..bg6 (DXT1)
Digambar 4x lebih besar lalu diperkecil (anti-alias) supaya tepi tidak bergerigi / "burik".
Langkah selanjutnya (sama seperti paket kartu): OpenIV -> phone_ui.ytd dan phone_bg.ytd (Import DDS, nama tekstur = nama file tanpa .dds)
-> ytd2otd -> dlc.rpf, taruh di server: unduhan/phone/dlc.rpf  (opsional unduhan/phone/info.txt berisi:  dict=phone_ui)
Butuh: pip install pillow
"""
import math, os
from PIL import Image, ImageDraw, ImageFont, ImageFilter

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = os.path.join(ROOT, "out_phone")
SS = 4                      # faktor supersampling
IK = 128                    # ukuran ikon
FONT = None
for f in ("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", "C:/Windows/Fonts/arialbd.ttf", "/Library/Fonts/Arial Bold.ttf"):
    if os.path.exists(f):
        FONT = f
        break


def font(n):
    return ImageFont.truetype(FONT, n) if FONT else ImageFont.load_default()


def hx(h): return ((h >> 16) & 255, (h >> 8) & 255, h & 255)


def kanvas(w, h):
    return Image.new("RGBA", (w * SS, h * SS), (0, 0, 0, 0))


def kecil(im, w, h):
    return im.resize((w, h), Image.LANCZOS)


def kotak_bulat(d, box, r, fill):
    d.rounded_rectangle(box, radius=r, fill=fill)


# ------------------------------------------------------------------ bentuk putih
def bentuk():
    out = {}
    s = 256 * SS
    im = kanvas(256, 256); ImageDraw.Draw(im).ellipse((0, 0, s - 1, s - 1), fill=(255, 255, 255, 255)); out["bulat"] = kecil(im, 256, 256)
    im = kanvas(256, 256); ImageDraw.Draw(im).rounded_rectangle((0, 0, s - 1, s - 1), radius=int(s * 0.22), fill=(255, 255, 255, 255)); out["rr_kotak"] = kecil(im, 256, 256)
    # wide 4:1 dan tall 1:2: sudut dibuat bulat sama besar dengan rr_kotak saat ditampilkan (radius ~ 0.22 x sisi pendek... dibatasi)
    w, h = 512, 128
    im = kanvas(w, h); ImageDraw.Draw(im).rounded_rectangle((0, 0, w * SS - 1, h * SS - 1), radius=int(h * SS * 0.30), fill=(255, 255, 255, 255)); out["rr_wide"] = kecil(im, w, h)
    w, h = 256, 512
    im = kanvas(w, h); ImageDraw.Draw(im).rounded_rectangle((0, 0, w * SS - 1, h * SS - 1), radius=int(w * SS * 0.20), fill=(255, 255, 255, 255)); out["rr_tall"] = kecil(im, w, h)
    return out


# ------------------------------------------------------------------ ikon
def latar(warna_atas, warna_bawah):
    s = IK * SS
    g = Image.new("RGBA", (s, s))
    d = ImageDraw.Draw(g)
    a, b = hx(warna_atas), hx(warna_bawah)
    for y in range(s):
        t = y / (s - 1)
        d.line([(0, y), (s, y)], fill=tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3)) + (255,))
    m = Image.new("L", (s, s), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, s - 1, s - 1), radius=int(s * 0.225), fill=255)
    g.putalpha(m)
    return g


def ikon(nama, atas, bawah, gambar):
    im = latar(atas, bawah)
    d = ImageDraw.Draw(im)
    gambar(d, IK * SS)
    return kecil(im, IK, IK)


P = (255, 255, 255, 255)


def g_telepon(d, s):
    # gagang klasik: busur di kiri-bawah (cekung ke kanan-atas) dengan bantalan telinga / mulut di kedua ujung
    cx, cy, r = s * .64, s * .36, s * .40
    d.arc((cx - r, cy - r, cx + r, cy + r), 98, 172, fill=P, width=int(s * .13))
    for ang in (98, 172):
        x, y = cx + r * math.cos(math.radians(ang)), cy + r * math.sin(math.radians(ang))
        d.ellipse((x - s * .105, y - s * .105, x + s * .105, y + s * .105), fill=P)
    d.ellipse((s * .10, s * .22, s * .36, s * .48), fill=P)         # bantalan kiri-atas
    d.ellipse((s * .52, s * .64, s * .78, s * .90), fill=P)         # bantalan kanan-bawah


def g_kontak(d, s):
    d.ellipse((s * .36, s * .20, s * .64, s * .48), fill=P)
    d.pieslice((s * .22, s * .50, s * .78, s * 1.06), 180, 360, fill=P)


def g_pesan(d, s):
    d.rounded_rectangle((s * .17, s * .22, s * .83, s * .66), radius=int(s * .15), fill=P)
    d.polygon([(s * .30, s * .62), (s * .26, s * .82), (s * .50, s * .64)], fill=P)


def g_bank(d, s):
    d.polygon([(s * .5, s * .18), (s * .84, s * .38), (s * .16, s * .38)], fill=P)
    for i in range(4):
        x = s * (.22 + i * .165)
        d.rectangle((x, s * .44, x + s * .09, s * .70), fill=P)
    d.rectangle((s * .16, s * .75, s * .84, s * .82), fill=P)


def g_twitter(d, s):
    d.ellipse((s * .22, s * .30, s * .68, s * .72), fill=P)                                # badan burung
    d.ellipse((s * .56, s * .24, s * .80, s * .46), fill=P)                                # kepala
    d.polygon([(s * .78, s * .32), (s * .92, s * .36), (s * .78, s * .42)], fill=P)         # paruh
    d.polygon([(s * .24, s * .46), (s * .08, s * .30), (s * .36, s * .38)], fill=P)         # ekor
    d.ellipse((s * .66, s * .31, s * .71, s * .36), fill=hx(0x1d9bf0))                      # mata


def g_yellow(d, s):
    d.rounded_rectangle((s * .24, s * .16, s * .76, s * .84), radius=int(s * .06), fill=(40, 40, 40, 255))
    d.rounded_rectangle((s * .30, s * .20, s * .76, s * .80), radius=int(s * .04), fill=(255, 255, 255, 255))
    for i in range(4):
        y = s * (.30 + i * .14)
        d.rectangle((s * .38, y, s * .68, y + s * .05), fill=(40, 40, 40, 255))


def g_kalkulator(d, s):
    d.rounded_rectangle((s * .22, s * .14, s * .78, s * .86), radius=int(s * .07), fill=P)
    d.rounded_rectangle((s * .29, s * .21, s * .71, s * .37), radius=int(s * .03), fill=(60, 60, 60, 255))
    for r in range(3):
        for c in range(3):
            x, y = s * (.30 + c * .15), s * (.45 + r * .13)
            d.rounded_rectangle((x, y, x + s * .10, y + s * .08), radius=int(s * .02), fill=(255, 159, 10, 255) if c == 2 else (120, 120, 120, 255))


def g_gps(d, s):
    cx, cy, r = s * .5, s * .42, s * .24
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=P)
    d.polygon([(cx - r * .86, cy + r * .5), (cx + r * .86, cy + r * .5), (cx, s * .86)], fill=P)
    d.ellipse((cx - r * .45, cy - r * .45, cx + r * .45, cy + r * .45), fill=hx(0x0a84ff))


def g_setelan(d, s):
    cx, cy = s * .5, s * .5
    for i in range(8):
        a = math.radians(i * 45)
        x, y = cx + math.cos(a) * s * .30, cy + math.sin(a) * s * .30
        d.ellipse((x - s * .08, y - s * .08, x + s * .08, y + s * .08), fill=P)
    d.ellipse((cx - s * .27, cy - s * .27, cx + s * .27, cy + s * .27), fill=P)
    d.ellipse((cx - s * .12, cy - s * .12, cx + s * .12, cy + s * .12), fill=hx(0x6e6e73))


def g_kamera(d, s):
    d.rounded_rectangle((s * .14, s * .30, s * .86, s * .80), radius=int(s * .08), fill=(44, 44, 46, 255))
    d.rounded_rectangle((s * .36, s * .21, s * .64, s * .36), radius=int(s * .04), fill=(44, 44, 46, 255))
    d.ellipse((s * .31, s * .37, s * .69, s * .75), fill=(99, 99, 102, 255))
    d.ellipse((s * .37, s * .43, s * .63, s * .69), fill=hx(0x0a84ff))
    d.ellipse((s * .45, s * .51, s * .55, s * .61), fill=(10, 10, 12, 255))
    d.ellipse((s * .74, s * .36, s * .80, s * .42), fill=(255, 159, 10, 255))


def g_galeri(d, s):
    k, g = s * .26, s * .04
    cx, cy = s * .5, s * .5
    for (dx, dy, c) in ((-1, -1, 0xff453a), (1, -1, 0xff9f0a), (-1, 1, 0x30d158), (1, 1, 0x0a84ff)):
        x0 = cx + (g / 2 if dx > 0 else -g / 2 - k)
        y0 = cy + (g / 2 if dy > 0 else -g / 2 - k)
        d.rounded_rectangle((x0, y0, x0 + k, y0 + k), radius=int(s * .07), fill=hx(c) + (255,))


IKON = [
    ("ic_telepon", 0x5ee07a, 0x1fa83c, g_telepon), ("ic_kontak", 0xa5a5ab, 0x707075, g_kontak), ("ic_pesan", 0x5ee07a, 0x1fa83c, g_pesan),
    ("ic_bank", 0x2c2c2e, 0x0a0a0b, g_bank), ("ic_twitter", 0x4db8ff, 0x1d8bd8, g_twitter), ("ic_yellow", 0xffe34d, 0xe0b400, g_yellow),
    ("ic_kalkulator", 0xffb340, 0xe08000, g_kalkulator), ("ic_gps", 0x5aa9ff, 0x1c6fe0, g_gps), ("ic_setelan", 0xb4b4ba, 0x78787d, g_setelan),
    ("ic_kamera", 0xe3e3e8, 0xb4b4ba, g_kamera), ("ic_galeri", 0xffffff, 0xdcdce2, g_galeri),
]


# ------------------------------------------------------------------ wallpaper 256x512 (rasio layar ponsel 430:860)
def wallpaper(i, atas, bawah, aksen):
    w, h = 256, 512
    im = Image.new("RGB", (w, h))
    d = ImageDraw.Draw(im)
    a, b = hx(atas), hx(bawah)
    for y in range(h):
        t = y / (h - 1)
        d.line([(0, y), (w, y)], fill=tuple(int(a[k] + (b[k] - a[k]) * t) for k in range(3)))
    ov = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    od = ImageDraw.Draw(ov)
    c = hx(aksen)
    od.ellipse((-90, 40, 190, 320), fill=c + (70,))
    od.ellipse((90, 260, 360, 560), fill=c + (55,))
    od.ellipse((30, 180, 230, 380), fill=(255, 255, 255, 22))
    ov = ov.filter(ImageFilter.GaussianBlur(28))
    return Image.alpha_composite(im.convert("RGBA"), ov).convert("RGB")


WALL = [(0x1b2a4a, 0x070b14, 0x3a7bff), (0x3a1c4a, 0x0d0614, 0xff4fa3), (0x0f3d3a, 0x041413, 0x2fe0b5),
        (0x4a2a12, 0x140a04, 0xff9f0a), (0x2a2a2e, 0x050506, 0x8e8e93), (0x12304a, 0x1a0a2e, 0xbf5af2)]


def main():
    for sub in ("png/ui", "png/bg", "dds/ui", "dds/bg"):
        os.makedirs(os.path.join(OUT, sub), exist_ok=True)
    ui = dict(bentuk())
    for nama, a, b, g in IKON:
        ui[nama] = ikon(nama, a, b, g)
    for nama, im in ui.items():
        im.save(os.path.join(OUT, "png/ui", nama + ".png"))
        im.save(os.path.join(OUT, "dds/ui", nama + ".dds"), pixel_format="DXT5")
    for i, (a, b, c) in enumerate(WALL, 1):
        im = wallpaper(i, a, b, c)
        im.save(os.path.join(OUT, "png/bg", "bg%d.png" % i))
        im.save(os.path.join(OUT, "dds/bg", "bg%d.dds" % i), pixel_format="DXT1")
    print("ok:", len(ui), "tekstur phone_ui,", len(WALL), "tekstur phone_bg ->", OUT)


main()
