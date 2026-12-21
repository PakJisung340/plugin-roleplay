#!/usr/bin/env python3
"""Ubah assets/icon0.png menjadi src/embedded_icon.h (dipakai plugin untuk ikon notifikasi)."""
import os, sys
src = sys.argv[1] if len(sys.argv) > 1 else "assets/icon0.png"
out = sys.argv[2] if len(sys.argv) > 2 else "src/embedded_icon.h"
data = open(src, "rb").read()
if data[:8] != b"\x89PNG\r\n\x1a\n":
    sys.exit("ERROR: %s bukan file PNG asli (mungkin JPEG yang cuma diganti namanya). Ekspor ulang sebagai PNG." % src)
if len(data) > 200 * 1024:
    sys.exit("ERROR: %s terlalu besar (%d byte). Pakai PNG kecil, mis. 256x256 (maks 200 KB)." % (src, len(data)))
o = ["/* GENERATED oleh tools/embed_icon.py - jangan diedit */",
     "#ifndef SHV_EMBEDDED_ICON_H", "#define SHV_EMBEDDED_ICON_H",
     "static const unsigned char SHV_ICON[] = {"]
for k in range(0, len(data), 32):
    o.append(",".join(str(b) for b in data[k:k + 32]) + ",")
o += ["0};", "#define SHV_ICON_LEN %d" % len(data), "#endif"]
open(out, "w").write("\n".join(o) + "\n")
print("ditulis", out, "-", len(data), "byte")
