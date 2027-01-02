#!/usr/bin/env python3
"""assets/taximeter/*.png -> out_taximeter/*.dds untuk texture dictionary "taxi_meter" (taksimeter.lua).

  1. python3 tools/buat_tekstur_taximeter.py
  2. OpenIV: buat taxi_meter.ytd, Import semua DDS (nama tekstur = nama file tanpa .dds)
  3. ytd2otd -> bungkus taxi_meter.otd + setup2.xml (GROUP_TAXIMETER) menjadi dlc.rpf
  4. Server: <folder relay.py>/unduhan/taximeter/dlc.rpf, info.txt: dict=taxi_meter
Butuh: pip install pillow
"""
import os, glob
from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SRC = os.path.join(ROOT, "assets", "taximeter")
OUT = os.path.join(ROOT, "out_taximeter")

def ukuran(nama):                       # pangkat dua; sprite digambar dengan rasio asli oleh script
    if nama == "bg": return (1024, 512)
    if nama.startswith("lampu_"): return (64, 64)
    return (64, 128)

os.makedirs(OUT, exist_ok=True)
for f in sorted(glob.glob(os.path.join(SRC, "*.png"))):
    n = os.path.splitext(os.path.basename(f))[0]
    Image.open(f).convert("RGBA").resize(ukuran(n), Image.LANCZOS).save(os.path.join(OUT, n + ".dds"), pixel_format="DXT5")
    print("ok", n)
