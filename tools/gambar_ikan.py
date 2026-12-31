#!/usr/bin/env python3
"""Gambar ikon ikan Indonesia (ilustrasi) -> assets/items/<kode>.png. Butuh: pip install pillow"""
import os, math
from PIL import Image, ImageDraw, ImageChops
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "items")
S = 4
W, H = 512, 256

def P(pts): return [(x * S, y * S) for x, y in pts]

def kurva(p, n=24):
    """Catmull-Rom tertutup: titik kontrol -> garis halus."""
    r = []
    for i in range(len(p)):
        a, b, c, d = p[i - 1], p[i], p[(i + 1) % len(p)], p[(i + 2) % len(p)]
        for k in range(n):
            t = k / n
            r.append(tuple(0.5 * (2*b[j] + (c[j]-a[j])*t + (2*a[j]-5*b[j]+4*c[j]-d[j])*t*t + (3*b[j]-a[j]-3*c[j]+d[j])*t*t*t) for j in (0, 1)))
    return r

# tg = setengah tinggi badan, atas / perut / sirip = warna
def ikan(kode, tg, atas, perut, sirip, corak=None, ekor="cagak", kumis=0, panjang=360, moncong=0, jenong=0, punggung="biasa"):
    im = Image.new("RGBA", (W*S, H*S))
    d = ImageDraw.Draw(im)
    x0, x1, cy = 40, 40 + panjang, 128
    gelap = tuple(int(v * 0.55) for v in sirip)
    # ekor
    e, et = x1 - 14, min(tg + 10, 82)
    if ekor == "cagak":
        d.polygon(P([(e, cy-12), (e+84, cy-et), (e+46, cy), (e+84, cy+et), (e, cy+12)]), sirip, gelap)
    else:
        d.polygon(P(kurva([(e, cy-14), (e+50, cy-et*0.7), (e+76, cy), (e+50, cy+et*0.7), (e, cy+14)])), sirip, gelap)
    # sirip punggung, dubur
    L = panjang
    if punggung == "duri":
        pts = [(x0+L*0.28, cy-tg*0.7)]
        for i in range(8):
            x = x0 + L*(0.30 + i*0.065)
            pts += [(x+6, cy-tg-30+i), (x+22, cy-tg-8+i*2)]
        d.polygon(P(pts + [(x0+L*0.84, cy-tg*0.4)]), sirip, gelap)
    else:
        d.polygon(P([(x0+L*0.34, cy-tg*0.8), (x0+L*0.50, cy-tg-34), (x0+L*0.62, cy-tg-8), (x0+L*0.82, cy-tg*0.45)]), sirip, gelap)
    d.polygon(P([(x0+L*0.56, cy+tg*0.7), (x0+L*0.64, cy+tg+28), (x0+L*0.82, cy+tg*0.4)]), sirip, gelap)
    # badan
    badan = kurva([(x0-moncong, cy+4), (x0+L*0.12, cy-tg*(0.62+jenong)), (x0+L*0.40, cy-tg), (x0+L*0.70, cy-tg*0.68),
                   (x1-10, cy-15), (x1-10, cy+15), (x0+L*0.70, cy+tg*0.68), (x0+L*0.40, cy+tg), (x0+L*0.12, cy+tg*0.56)])
    mask = Image.new("L", im.size); ImageDraw.Draw(mask).polygon(P(badan), 255)
    isi = Image.new("RGBA", im.size)
    g = ImageDraw.Draw(isi)
    top, bot = cy - tg, cy + tg
    for y in range(int(top*S)-8*S, int(bot*S)+8*S):
        t = min(1.0, max(0.0, ((y/S - top) / (bot - top) - 0.35) / 0.4))
        g.line([(0, y), (W*S, y)], tuple(int(a + (b-a)*t) for a, b in zip(atas, perut)) + (255,))
    if corak: corak(g, x0, L, cy, tg)
    isi.putalpha(mask)
    im.alpha_composite(isi)
    d.line(P(badan + badan[:1]), gelap, width=3*S, joint="curve")
    # insang, sirip dada, mulut, mata
    ix = x0 + L*0.23
    d.arc([(ix-34)*S, (cy-tg*0.62)*S, (ix+6)*S, (cy+tg*0.62)*S], -70, 70, gelap, 4*S)
    d.polygon(P(kurva([(ix+8, cy+10), (ix+62, cy+18), (ix+48, cy+tg*0.55+10), (ix+14, cy+26)])), sirip, gelap)
    d.line(P([(x0-moncong+2, cy+7), (x0-moncong+28, cy+13)]), gelap, width=4*S)
    mx, my = x0 + L*0.11, cy - tg*0.18
    for r, c in ((13, (245, 235, 190)), (8, (15, 15, 20))):
        d.ellipse([(mx-r)*S, (my-r)*S, (mx+r)*S, (my+r)*S], c)
    d.ellipse([(mx-5)*S, (my-5)*S, (mx-1)*S, (my-1)*S], (255, 255, 255))
    for i in range(kumis):
        d.line(P([(x0+6, cy+4+i*3), (x0-16-i*2, cy+12+i*14), (x0-6+i*26, cy+36+i*16)]), gelap, width=4*S, joint="curve")
    im.resize((W, H), Image.LANCZOS).save(os.path.join(OUT, kode + ".png"))

def titik(warna, r, jx, jy):
    def f(g, x0, L, cy, tg):
        for i in range(12):
            for j in range(-4, 5):
                x, y = x0 + L*0.26 + i*jx + (j % 2)*jx/2, cy + j*jy
                g.ellipse([(x-r)*S, (y-r)*S, (x+r)*S, (y+r)*S], warna)
    return f

def belang(warna, n, lebar, sampai=1.0, miring=8):
    def f(g, x0, L, cy, tg):
        for i in range(n):
            x = x0 + L*(0.30 + i*0.60/n)
            g.line(P([(x, cy-tg-5), (x+miring, cy-tg+2*tg*sampai)]), warna, width=lebar*S)
    return f

def garis(warna, ys, lebar):
    def f(g, x0, L, cy, tg):
        for k in ys:
            g.line(P([(x0+L*0.25, cy+k*tg), (x0+L, cy+k*tg*0.3)]), warna, width=lebar*S)
    return f

ikan("pompano", 74, (110,140,165), (238,240,232), (232,190,60), ekor="cagak", panjang=340, jenong=0.18)
ikan("lele", 40, (58,54,50), (176,158,120), (84,70,56), ekor="bulat", kumis=3, panjang=370)
ikan("nila", 68, (105,122,105), (215,212,190), (190,95,80), belang((55,70,60), 6, 13), ekor="bulat", panjang=340, punggung="duri")
ikan("mujair", 58, (62,68,52), (150,138,92), (80,72,45), titik((30,34,28), 6, 34, 30), ekor="bulat", panjang=335, punggung="duri")
ikan("gurame", 84, (150,120,105), (232,200,170), (165,100,80), belang((105,80,75), 4, 10), ekor="bulat", panjang=320, jenong=0.2)
ikan("ikanmas", 66, (222,100,20), (255,205,70), (240,70,35), titik((190,95,10), 8, 28, 20), kumis=1, panjang=340)
ikan("patin", 46, (70,96,125), (220,228,235), (105,120,140), kumis=2, panjang=370)
ikan("bandeng", 44, (120,160,180), (245,248,250), (150,170,185), panjang=365, moncong=6)
ikan("kembung", 46, (30,115,120), (225,232,215), (185,175,90), belang((12,55,75), 9, 8, 0.45, 18), panjang=350)
ikan("tongkol", 56, (24,44,92), (205,212,222), (45,55,85), garis((14,22,50), (-0.55, -0.28), 8), panjang=355, moncong=4)
ikan("tenggiri", 36, (60,100,115), (228,234,238), (80,100,115), belang((35,60,80), 12, 6, 0.75, 4), panjang=385, moncong=16)
ikan("kakapmerah", 70, (185,25,30), (245,130,110), (215,50,40), ekor="bulat", panjang=340, moncong=6, punggung="duri")
ikan("kerapu", 62, (110,80,50), (190,160,115), (120,85,50), titik((235,215,170), 7, 30, 26), ekor="bulat", panjang=350, moncong=10, punggung="duri")
