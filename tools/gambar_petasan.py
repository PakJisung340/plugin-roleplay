#!/usr/bin/env python3
"""Gambar ikon petasan / kembang api -> assets/items/kembangapi<1-3>.png. Butuh: pip install pillow"""
import os, math
from PIL import Image, ImageDraw
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "items")
S = 4
GARIS, KUNING, PUTIH = (60, 20, 20), (255, 205, 50), (250, 245, 230)

def P(p): return [(x*S, y*S) for x, y in p]

def ledakan(d, x, y, r, warna):
    for i in range(8):
        a = math.pi * i / 4
        d.line(P([(x+math.cos(a)*r*0.35, y+math.sin(a)*r*0.35), (x+math.cos(a)*r, y+math.sin(a)*r)]), warna, 8*S)

def roket(d, x, atas, lebar, tinggi, warna):
    d.line(P([(x, atas+tinggi), (x, 244)]), (200, 155, 90), 9*S)
    d.rectangle(P([(x-lebar/2, atas), (x+lebar/2, atas+tinggi)]), warna, GARIS, 4*S)
    for k in (0.28, 0.62):
        d.rectangle(P([(x-lebar/2+4, atas+tinggi*k), (x+lebar/2-4, atas+tinggi*k+14)]), KUNING)
    d.polygon(P([(x-lebar/2-9, atas), (x, atas-44), (x+lebar/2+9, atas)]), KUNING, GARIS)

def kotak(d, x0, y0, x1, y1, warna, n):
    w = (x1-x0) / n
    for i in range(n):
        d.rectangle(P([(x0+i*w+5, y0-30), (x0+(i+1)*w-5, y0)]), (70, 75, 95), PUTIH, 3*S)
    d.rectangle(P([(x0, y0), (x1, y1)]), warna, GARIS, 5*S)
    d.rectangle(P([(x0+6, y0+18), (x1-6, y0+34)]), KUNING)
    cx, cy = (x0+x1)/2, (y0+y1)/2 + 14
    ledakan(d, cx, cy, (y1-y0)*0.28, PUTIH)

def simpan(nama, gambar):
    im = Image.new("RGBA", (512*S, 256*S))
    gambar(ImageDraw.Draw(im))
    im.resize((512, 256), Image.LANCZOS).save(os.path.join(OUT, nama + ".png"))

def kecil(d):
    roket(d, 256, 70, 56, 110, (215, 45, 40))
    ledakan(d, 160, 70, 40, KUNING)

def sedang(d):
    kotak(d, 165, 100, 347, 238, (40, 105, 200), 4)
    ledakan(d, 200, 38, 34, (255, 90, 90)); ledakan(d, 312, 38, 34, KUNING)

def besar(d):
    roket(d, 70, 90, 44, 90, (60, 170, 90)); roket(d, 442, 90, 44, 90, (150, 70, 190))
    kotak(d, 120, 108, 392, 246, (205, 40, 40), 6)
    ledakan(d, 165, 40, 36, (90, 220, 255)); ledakan(d, 256, 34, 34, KUNING); ledakan(d, 347, 40, 36, (255, 120, 200))

simpan("kembangapi1", kecil); simpan("kembangapi2", sedang); simpan("kembangapi3", besar)
