#!/usr/bin/env python3
"""Tekstur UI bank (bank.lua) meniru new_banking: texture dictionary "bank_ui".
  python3 tools/buat_tekstur_bank.py -> out_bank/png/*.png (pratinjau) dan out_bank/dds/*.dds
Lanjut: OpenIV -> bank_ui.ytd (Import DDS) -> ytd2otd -> dlc.rpf -> server unduhan/bank/dlc.rpf, info.txt: dict=bank_ui
Teks diambil dari bank.lua (bahasa "id"). Butuh: pip install pillow"""
import math, os, re
from PIL import Image, ImageDraw, ImageFont, ImageChops

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SRC, OUT = os.path.join(ROOT, "assets", "bank"), os.path.join(ROOT, "out_bank")
LOGO = "JISUNG PATCH"
K = 2   # digambar 2x lalu diperkecil
lua = open(os.path.join(ROOT, "scripts", "embed", "bank.lua"), encoding="utf-8").read()
S = dict(re.findall(r'(\w+) = "((?:[^"\\]|\\.)*)"', re.search(r'\n  id = \{(.*?)\n  \},', lua, re.S).group(1)))

def hx(h): return (h >> 16 & 255, h >> 8 & 255, h & 255)
def p(v): return int(round(v * K))
def font(f, n): return ImageFont.truetype(os.path.join(SRC, f), p(n))
def H(n): return font("Vision-Heavy.otf", n)
def B(n): return font("Bariol_Regular.otf", n)
FA = {"s": "fa-solid-900.ttf", "r": "fa-regular-400.ttf", "b": "fa-brands-400.ttf"}
def aset(n): return Image.open(os.path.join(SRC, n)).convert("RGBA")

def lapis(im): return Image.new("RGBA", im.size, (0, 0, 0, 0))
def kotak(im, x, y, w, h, c, a=255):
    l = lapis(im); ImageDraw.Draw(l).rectangle([p(x), p(y), p(x + w) - 1, p(y + h) - 1], fill=c + (a,)); im.alpha_composite(l)
def teks(im, x, y, s, f, c, anchor="lm"):
    ImageDraw.Draw(im).text((p(x), p(y)), s, font=f, fill=c + (255,), anchor=anchor)
def bayang(im, x, y, w, h):
    for i in range(10, 0, -1): kotak(im, x - i * 2, y - i * 2, w + i * 4, h + i * 4, hx(0xe0e0e0), 14)
    kotak(im, x, y, w, h, (255, 255, 255))

def gradien(w, h, a, b):
    g = Image.new("RGBA", (w, h))
    d = ImageDraw.Draw(g)
    for x in range(w):
        t = x / (w - 1)
        d.line([(x, 0), (x, h)], fill=tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3)) + (255,))
    return g

def jajar(im, cx, cy, w, h, skew, rot, a, klip):
    ts, cs, sn = math.tan(math.radians(skew)), math.cos(math.radians(rot)), math.sin(math.radians(rot))
    pts = []
    for kx, ky in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        x, y = kx * w / 2, ky * h / 2
        x += y * ts
        pts.append((p(cx + x * cs - y * sn), p(cy + x * sn + y * cs)))
    l = lapis(im); ImageDraw.Draw(l).polygon(pts, fill=(255, 255, 255, a))
    m = Image.new("L", im.size, 0); ImageDraw.Draw(m).rectangle([0, 0, p(klip[0]), p(klip[1])], fill=255)
    l.putalpha(ImageChops.multiply(l.getchannel("A"), m)); im.alpha_composite(l)

def ikon(im, gaya, kode, x, y, ukuran, c, a=255, rot=0):
    n = p(ukuran * 2)
    g = Image.new("L", (n, n), 0)
    ImageDraw.Draw(g).text((n / 2, n / 2), chr(kode), font=font(FA[gaya], ukuran), fill=a, anchor="mm")
    g = g.rotate(-rot, resample=Image.BICUBIC)
    i = Image.new("RGBA", (n, n), c + (0,)); i.putalpha(g)
    l = lapis(im); l.paste(i, (p(x) - n // 2, p(y) - n // 2)); im.alpha_composite(l)

WARNA = {"biru": (0x3a93e5, 0x14416a), "ungu": (0xa555e9, 0x380f5a), "oranye": (0xe5873b, 0x5b2c06),
         "hijau": (0x7cb732, 0x3a5d0d), "abu": (0xa0a0a0, 0x333435)}
def tombol(im, x, y, w, warna, judul, sub, besar=None, kecil=None):
    utama, muda = map(hx, WARNA[warna])
    b = Image.new("RGBA", (p(w), p(77)), utama + (255,))
    if besar: ikon(b, besar[0], besar[1], 40, 40, 110, (255, 255, 255), 26, 10)
    tx = 20
    if kecil:
        ikon(b, kecil[0], kecil[1], 33, 30, 22, (255, 255, 255)); tx = 64
    teks(b, tx, 29, judul.upper(), H(22), (255, 255, 255)); teks(b, tx, 53, sub, B(15), muda)
    im.alpha_composite(b, (p(x), p(y)))

def logo(im, x, y, ukuran, lebar, tebal, tengah=False):
    teks(im, x, y, LOGO, font("Vision-Black.otf", ukuran), (0, 0, 0), "mm" if tengah else "lm")
    kotak(im, x - lebar / 2 if tengah else x, y + ukuran * 0.65, lebar, tebal, (225, 0, 0))

def dasar():
    return Image.new("RGBA", (900 * K, 600 * K), hx(0xf9f9f9) + (255,))

def topbar(im):
    im.paste(gradien(900 * K, 59 * K, hx(0xc8db2b), hx(0x268f3a)), (0, 0))
    for c in ((-51, 37, 460, 120, -11), (391, -20, 430, 120, -10), (820, 55, 200, 60, -10)):
        jajar(im, c[0], c[1], c[2], c[3], 33, c[4], 51, (900, 59))
    logo(im, 20, 23, 17, 108, 5)
    teks(im, 848, 30, S["keluar"], B(20), (255, 255, 255), "rm")
    ikon(im, "s", 0xf2f5, 868, 30, 15, (255, 255, 255))

def umum():
    im = dasar(); topbar(im)
    bayang(im, 60, 119, 483, 263)
    kurva = aset("curve.png"); kurva = kurva.resize((p(551), p(179)), Image.LANCZOS)
    iris = kurva.crop((p(34), 0, p(34 + 483), p(179)))
    im.alpha_composite(iris, (p(60), p(119 + 263 - 179)))
    teks(im, 100, 168, S["selamat"], B(16), hx(0x414141)); teks(im, 100, 238, S["saldo"], B(16), hx(0x414141))
    for y, w, kunci, ik in ((119, "biru", "setor", ("r", 0xf3d1)), (212, "ungu", "tarik", ("r", 0xf09d)),
                            (305, "oranye", "transfer", ("s", 0xf362))):
        tombol(im, 603, y, 236, w, S[kunci + "_t"], S[kunci + "_s"], ik, ik)
    bayang(im, 60, 442, 360, 98)
    teks(im, 80, 473, S["percaya"].upper(), H(16), hx(0x181818))
    teks(im, 80, 496, S["percaya1"], B(16), hx(0x7e7e7e)); teks(im, 80, 516, S["percaya2"], B(16), hx(0x7e7e7e))
    im.alpha_composite(aset("circle.png").resize((p(75), p(75)), Image.LANCZOS), (p(334), p(453)))
    bayang(im, 480, 442, 360, 98)
    teks(im, 496, 468, S["sosial"].upper(), H(16), (0, 0, 0))
    for i, k in enumerate((0xf39e, 0xf0d5, 0xf09e, 0xf099, 0xf16d)):
        ikon(im, "s" if k == 0xf09e else "b", k, 508 + i * 62, 510, 24, hx(0x333333))
    return im

def sub(layar):
    im = dasar(); topbar(im)
    warna = {"setor": "biru", "tarik": "ungu", "transfer": "oranye"}[layar]
    tombol(im, 60, 119, 464, warna, S["ban_%s_t" % layar], S["ban_%s_s" % layar])
    tombol(im, 584, 119, 236, "abu", S["kembali_t"], S["kembali_s"], ("s", 0xf0c9), ("s", 0xf060))
    if layar == "transfer":
        for x, t in ((60, S["tanya_transfer"]), (480, S["tanya_ke"])):
            bayang(im, x, 256, 360, 147); teks(im, x + 30, 296, t, B(17), hx(0x414141))
    else:
        bayang(im, 60, 256, 780, 147); teks(im, 90, 296, S["tanya_" + layar], B(17), hx(0x414141))
    tombol(im, 60, 463, 236, "hijau", S["ok_t"], S["ok_" + layar], ("s", 0xf00c), ("s", 0xf00c))
    return im

def tunggu():
    im = dasar()
    g = gradien(p(1000), p(450), hx(0xd8ed2e), hx(0x268f3a))
    for x, y, w, h in ((278.5, 50, 627, 150), (1028.5, 133, 397, 70), (170.5, 401, 397, 70), (470.5, 451, 397, 70)):
        jajar(g, x, y, w, h, 33, -1, 26, (1000, 450))
    r = g.rotate(8, resample=Image.BICUBIC, expand=True)
    im.alpha_composite(r, (p(430) - r.width // 2, p(155) - r.height // 2))
    logo(im, 450, 105, 40, 318, 14, True)
    d = ImageDraw.Draw(im)
    putih, gelap = (255, 255, 255), hx(0x414141)
    for y, potongan in ((255, [(S["sidik_a"], gelap), (S["sidik_b"], putih)]),
                        (291, [(S["sidik_c"], putih), (S["sidik_d"], gelap), (S.get("sidik_e", ""), putih)])):
        potongan = [q for q in potongan if q[0]]
        total = sum(d.textlength(t + " ", font=B(30)) for t, _ in potongan) - d.textlength(" ", font=B(30))
        x = 450 - total / K / 2
        for t, c in potongan:
            teks(im, x, y, t, B(30), c); x += d.textlength(t + " ", font=B(30)) / K
    return im

def sidik(isi):
    """sidik jari 128 x 128 satuan desain, isi 0..1"""
    n = p(128)
    im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    lingkar = [p(4), p(4), p(124), p(124)]
    ImageDraw.Draw(im).ellipse(lingkar, fill=(249, 249, 249, 255))
    fp = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    fp.paste(aset("fingerprint.jpg").resize((p(120), p(120)), Image.LANCZOS), (p(4), p(4)))
    m = Image.new("L", (n, n), 0); d = ImageDraw.Draw(m); d.ellipse(lingkar, fill=51)
    if isi > 0:
        atas = Image.new("L", (n, n), 0); ImageDraw.Draw(atas).rectangle([0, p(124 - 120 * isi), n, n], fill=255)
        bulat = Image.new("L", (n, n), 0); ImageDraw.Draw(bulat).ellipse(lingkar, fill=255)
        m = ImageChops.lighter(m, ImageChops.multiply(atas, bulat))
    fp.putalpha(m); im.alpha_composite(fp)
    if isi > 0:
        y = 124 - 123 * isi
        kotak(im, 4, max(4, y), 120, 3, hx(0xa5a5a5))
        bulat = Image.new("L", (n, n), 0); ImageDraw.Draw(bulat).ellipse([0, 0, n - 1, n - 1], fill=255)
        im.putalpha(ImageChops.multiply(im.getchannel("A"), bulat))
    ImageDraw.Draw(im).ellipse([p(2), p(2), p(126), p(126)], outline=hx(0x7cb732) + (255,), width=p(4))
    return im

def simpan(nama, im, ukuran, fmt):
    for d in ("png", "dds"): os.makedirs(os.path.join(OUT, d), exist_ok=True)
    im.resize((900, 600) if nama.startswith("bg_") else ukuran, Image.LANCZOS).save(os.path.join(OUT, "png", nama + ".png"))
    im.resize(ukuran, Image.LANCZOS).save(os.path.join(OUT, "dds", nama + ".dds"), pixel_format=fmt)

simpan("bg_tunggu", tunggu(), (1024, 1024), "DXT1")
simpan("bg_umum", umum(), (1024, 1024), "DXT1")
for l in ("setor", "tarik", "transfer"): simpan("bg_" + l, sub(l), (1024, 1024), "DXT1")
for i in range(9): simpan("fp_%d" % i, sidik(i / 8), (256, 256), "DXT5")
print("selesai:", OUT)
