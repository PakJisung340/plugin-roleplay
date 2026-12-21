#!/usr/bin/env python3
"""assets/menu/radio.png -> out_radio/radio.dds (DXT5, 512x1024). Masukkan ke radio_ui.ytd dengan nama tekstur "radio"."""
import os
from PIL import Image
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = os.path.join(ROOT, "out_radio")
os.makedirs(OUT, exist_ok=True)
im = Image.open(os.path.join(ROOT, "assets", "menu", "radio.png")).convert("RGBA")
im.resize((512, 1024), Image.LANCZOS).save(os.path.join(OUT, "radio.dds"), pixel_format="DXT5")
print("jadi:", os.path.join(OUT, "radio.dds"))
