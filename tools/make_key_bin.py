#!/usr/bin/env python3
"""
tools/make_key_bin.py — ubah file hex key (hasil embed_scripts_enc_nokey.py)
jadi file biner 32 byte untuk disalin manual ke konsol.

Pakai:
    python3 tools/make_key_bin.py kunci/roleplay_build123.key.txt key.bin

Lalu salin key.bin (BUKAN file .txt-nya) ke konsol di path:
    /data/GoldHEN/Roleplay/key.bin
(atau nama lain kalau kamu ganti --key-on-console-path saat embed).

File key.bin ini TIDAK PERNAH masuk ke .prx, ke git, atau ke artifact CI —
ini murni file yang kamu pindahkan sendiri lewat FTP/USB ke konsol.
"""
import sys

if len(sys.argv) != 3:
    sys.exit("pakai: python3 make_key_bin.py <file_hex_key> <output.bin>")

hexkey = open(sys.argv[1]).read().strip()
key = bytes.fromhex(hexkey)
if len(key) != 32:
    sys.exit(f"key harus 32 byte (64 hex char), ini {len(key)} byte")

with open(sys.argv[2], "wb") as f:
    f.write(key)
print(f"ditulis {sys.argv[2]} ({len(key)} byte) - salin ke konsol, jangan commit")
