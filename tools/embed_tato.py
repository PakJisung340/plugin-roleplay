#!/usr/bin/env python3
"""Ubah daftar tato xnTattoos (assets/tato/AllTattoos.json) menjadi scripts/embed/tato_data.lua.

Cara pakai (dari folder repo):  python3 tools/embed_tato.py [AllTattoos.json]

PENTING: nomor tato yang disimpan di database pemain (tato=12,45,...) adalah URUTAN di file ini.
Tato baru HANYA boleh ditambah di AKHIR AllTattoos.json. Menyisipkan / menghapus / mengurutkan ulang
akan menggeser nomor dan mengubah tato yang sudah dimiliki pemain.
"""
import json, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "assets", "tato", "AllTattoos.json")
OUT = os.path.join(ROOT, "scripts", "embed", "tato_data.lua")

# urutan zona = urutan Config.TattooCats di xnTattoos (nomor zona dipakai tato.lua)
ZONA = ["ZONE_HEAD", "ZONE_LEFT_LEG", "ZONE_LEFT_ARM", "ZONE_RIGHT_LEG", "ZONE_TORSO", "ZONE_RIGHT_ARM"]
NAMA = re.compile(r"[A-Za-z0-9_]*")

data = json.load(open(SRC, encoding="utf-8"))
koleksi, baris = [], []
for i, t in enumerate(data, 1):
    for k in ("Collection", "Name", "HashNameMale", "HashNameFemale", "Zone"):
        if not NAMA.fullmatch(str(t.get(k, ""))):
            sys.exit("tato #%d: karakter tidak valid di %s: %r" % (i, k, t.get(k)))
    if t["Zone"] not in ZONA:
        sys.exit("tato #%d: zona tidak dikenal: %s" % (i, t["Zone"]))
    if t["Collection"] not in koleksi:
        koleksi.append(t["Collection"])
    baris.append('{%d,%d,"%s","%s","%s",%d}' % (ZONA.index(t["Zone"]) + 1, koleksi.index(t["Collection"]) + 1,
                                                 t["Name"], t["HashNameMale"], t["HashNameFemale"], int(t["Price"])))

o = ["-- GENERATED oleh tools/embed_tato.py dari assets/tato/AllTattoos.json - jangan diedit tangan.",
     "-- daftar[n] = { zona, koleksi, label, hash pria, hash wanita, harga asli }. n = nomor tato yang disimpan di database.",
     "TATO_DATA = {",
     "  koleksi = {" + ",".join('"%s"' % k for k in koleksi) + "},",
     "  daftar = {"]
o += ["    " + b + "," for b in baris]
o += ["  },", "}", ""]
open(OUT, "w", encoding="utf-8").write("\n".join(o))
print("ditulis %s: %d tato, %d koleksi, %d byte" % (OUT, len(baris), len(koleksi), os.path.getsize(OUT)))
