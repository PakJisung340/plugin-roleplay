#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
tools/embed_scripts_enc_nokey.py — Tanam scripts/embed/*.lua ke src/embedded_scripts.h,
TERENKRIPSI AES-256-CTR, TANPA menanam key apa pun ke dalam PRX.

Beda dengan tools/embed_scripts_enc.py (versi lama):
  - versi lama: key ditanam di src/embedded_key.h (dipecah A/B, di-XOR saat start),
    jadi file .prx bisa mendekripsi dirinya sendiri — tapi itu berarti siapa pun
    yang membongkar .prx (seperti contoh "roleplay.prx" yang kamu unggah sebelumnya)
    bisa merekonstruksi key itu dari dalam binary-nya sendiri.
  - versi ini: src/embedded_key.h yang dihasilkan SAMA SEKALI TIDAK berisi byte key.
    Key HANYA ditampilkan sekali di layar + ditulis ke satu file lokal yang KAMU pegang
    sendiri (tidak ikut dikompail ke .prx, tidak ikut di-zip, tidak ikut jadi artifact CI).
    Supaya plugin tetap bisa jalan di PS4, key itu kamu taruh MANUAL sebagai file
    terpisah di konsol (lihat --key-on-console-path di bawah) — bukan di dalam .prx.

Pakai:
    python3 tools/embed_scripts_enc_nokey.py scripts/embed src/embedded_scripts.h \
        src/embedded_key.h --save-key-to kunci/roleplay_build123.key.txt

    (opsional) --key <hex 64 karakter>   pakai key lama/tetap, bukan bikin baru
    (opsional) --key-on-console-path     ubah nama file key di PS4 (default: key.bin,
                                          cocok dengan path yang dibaca shv_lua.c)

Setelah dijalankan:
    1. Key build ini ditampilkan SEKALI di layar dan ditulis ke --save-key-to.
       SIMPAN file itu baik-baik (offline, jangan di-commit, jangan diupload
       sebagai artifact CI/CD — lihat catatan di README_KEY_EKSTERNAL.md).
    2. Ambil isi file --save-key-to (64 karakter hex), ubah jadi 32 byte biner,
       lalu salin ke konsol sebagai  /data/GoldHEN/Roleplay/key.bin  (contoh
       helper ada di tools/make_key_bin.py).
    3. .prx hasil build HANYA berisi ciphertext — tanpa key.bin di konsol,
       script tertanam TIDAK akan jalan (plugin akan log "key eksternal tidak
       ada" dan lanjut ke scripts.txt/main.lua biasa, bukan crash).

CATATAN JUJUR (baca juga README_KEY_EKSTERNAL.md):
    - Ini menutup celah "buka .prx lalu bongkar -> key ikut ketemu" (yang tadi
      kamu lihat sendiri bisa dilakukan terhadap build lama).
    - Ini TIDAK melindungi dari seseorang yang mengambil key.bin langsung dari
      konsolmu (lewat FTP/GoldHEN) atau men-dump memori plugin saat jalan
      (plaintext tetap singgah di RAM selama script dieksekusi). Tidak ada
      skema proteksi software yang mustahil ditembus oleh orang yang menguasai
      perangkatnya sendiri — tujuan tool ini menaikkan biaya, bukan membuat
      mustahil.
"""

import argparse
import os
import re
import sys
import zlib

KEY_LEN = 32
IV_LEN = 16


def aes256_key_expand(key: bytes):
    sbox = _SBOX
    rcon = _RCON
    rk = bytearray(key)
    bytes_generated = 32
    rcon_iter = 0
    while bytes_generated < (15 * 16):
        temp = bytearray(rk[bytes_generated - 4:bytes_generated])
        if bytes_generated % 32 == 0:
            t = temp[0]
            temp[0] = sbox[temp[1]] ^ rcon[rcon_iter]
            rcon_iter += 1
            temp[1] = sbox[temp[2]]
            temp[2] = sbox[temp[3]]
            temp[3] = sbox[t]
        elif bytes_generated % 32 == 16:
            temp = bytearray(sbox[b] for b in temp)
        for i in range(4):
            rk.append(rk[bytes_generated - 32 + i] ^ temp[i])
        bytes_generated += 4
    return bytes(rk)


def _mul(a, b):
    p = 0
    for _ in range(8):
        if b & 1:
            p ^= a
        hi = a & 0x80
        a = (a << 1) & 0xFF
        if hi:
            a ^= 0x1B
        b >>= 1
    return p


def aes256_encrypt_block(round_key: bytes, block: bytearray):
    for i in range(16):
        block[i] ^= round_key[i]
    for rnd in range(1, 15):
        for i in range(16):
            block[i] = _SBOX[block[i]]
        t = block[1]; block[1] = block[5]; block[5] = block[9]; block[9] = block[13]; block[13] = t
        t = block[2]; block[2] = block[10]; block[10] = t
        t = block[6]; block[6] = block[14]; block[14] = t
        t = block[15]; block[15] = block[11]; block[11] = block[7]; block[7] = block[3]; block[3] = t
        if rnd != 14:
            for c in range(4):
                a0, a1, a2, a3 = block[c*4], block[c*4+1], block[c*4+2], block[c*4+3]
                block[c*4]   = _mul(a0, 2) ^ _mul(a1, 3) ^ a2 ^ a3
                block[c*4+1] = a0 ^ _mul(a1, 2) ^ _mul(a2, 3) ^ a3
                block[c*4+2] = a0 ^ a1 ^ _mul(a2, 2) ^ _mul(a3, 3)
                block[c*4+3] = _mul(a0, 3) ^ a1 ^ a2 ^ _mul(a3, 2)
        for i in range(16):
            block[i] ^= round_key[rnd*16 + i]
    return block


def aes256_ctr(key: bytes, iv16: bytes, data: bytes) -> bytes:
    round_key = aes256_key_expand(key)
    counter = bytearray(iv16)
    out = bytearray(len(data))
    off = 0
    while off < len(data):
        ks = aes256_encrypt_block(round_key, bytearray(counter))
        chunk = min(16, len(data) - off)
        for i in range(chunk):
            out[off + i] = data[off + i] ^ ks[i]
        off += chunk
        for i in range(15, -1, -1):
            counter[i] = (counter[i] + 1) & 0xFF
            if counter[i]:
                break
    return bytes(out)


_SBOX = bytes.fromhex(
    "637c777bf26b6fc53001672bfed7ab76"
    "ca82c97dfa5947f0add4a2af9ca472c0"
    "b7fd9326363ff7cc34a5e5f171d83115"
    "04c723c31896059a071280e2eb27b275"
    "09832c1a1b6e5aa0523bd6b329e32f84"
    "53d100ed20fcb15b6acbbe394a4c58cf"
    "d0efaafb434d338545f9027f503c9fa8"
    "51a3408f929d38f5bcb6da2110fff3d2"
    "cd0c13ec5f974417c4a77e3d645d1973"
    "60814fdc222a908846eeb814de5e0bdb"
    "e0323a0a4906245cc2d3ac629195e479"
    "e7c8376d8dd54ea96c56f4ea657aae08"
    "ba78252e1ca6b4c6e8dd741f4bbd8b8a"
    "703eb5664803f60e613557b986c11d9e"
    "e1f8981169d98e949b1e87e9ce5528df"
    "8ca1890dbfe6426841992d0fb054bb16"
)
_RCON = bytes.fromhex("0102040810204080" "1b366cd8ab4d9a")


def sanitize_name(n: str) -> str:
    if "/" in n or ".." in n or not re.match(r"^[A-Za-z0-9_.-]+\.lua$", n):
        sys.exit("nama script tidak valid: " + n)
    return n


def c_array(ident: str, data: bytes) -> str:
    lines = [f"static const unsigned char {ident}[] = {{"]
    for k in range(0, len(data), 24):
        lines.append(",".join(str(b) for b in data[k:k + 24]) + ",")
    if not data:
        lines.append("0,")
    lines.append("};")
    return "\n".join(lines)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("embed_dir", help="folder scripts/embed")
    ap.add_argument("out_scripts_h", help="src/embedded_scripts.h")
    ap.add_argument("out_key_h", help="src/embedded_key.h (akan ditulis TANPA byte key)")
    ap.add_argument("--key", help="key hex 64 karakter (32 byte); kalau kosong, dibuat acak")
    ap.add_argument("--save-key-to", required=True,
                     help="file LOKAL (di luar git/CI) untuk menyimpan key hex build ini")
    ap.add_argument("--key-on-console-path", default="key.bin",
                     help="nama file key di konsol, relatif ke SHV_DIR (default: key.bin)")
    args = ap.parse_args()

    d = args.embed_dir
    names = []
    lst = os.path.join(d, "embed.txt")
    if os.path.exists(lst):
        for line in open(lst, encoding="utf-8", errors="replace"):
            line = line.strip()
            if line and not line.startswith("#"):
                names.append(line)
    else:
        names = sorted(f for f in os.listdir(d) if f.endswith(".lua"))

    key = bytes.fromhex(args.key) if args.key else os.urandom(KEY_LEN)
    if len(key) != KEY_LEN:
        sys.exit(f"key harus {KEY_LEN} byte ({KEY_LEN*2} hex char)")

    out = [
        "/* GENERATED oleh tools/embed_scripts_enc_nokey.py - jangan diedit */",
        "/* Script Lua di sini TERENKRIPSI AES-256-CTR. Key TIDAK ada di file ini maupun di",
        "   mana pun dalam .prx - dibaca dari file eksternal di konsol saat runtime. */",
        "#ifndef SHV_EMBEDDED_SCRIPTS_H",
        "#define SHV_EMBEDDED_SCRIPTS_H",
    ]
    items = []
    for i, n in enumerate(names):
        n = sanitize_name(n)
        p = os.path.join(d, n)
        if not os.path.exists(p):
            sys.exit("script tidak ditemukan: " + p)
        plain = open(p, "rb").read()
        iv = os.urandom(IV_LEN)
        cipher = aes256_ctr(key, iv, plain)
        crc = zlib.crc32(plain) & 0xFFFFFFFF

        out.append(c_array(f"SHV_EMB_{i}", cipher))
        out.append(f"static const unsigned char SHV_EMB_{i}_IV[{IV_LEN}] = {{" +
                    ",".join(str(b) for b in iv) + "};")
        items.append(
            f'    {{ "{n}", SHV_EMB_{i}, {len(cipher)}, SHV_EMB_{i}_IV, 0x{crc:08X}UL }}'
        )
        print(f"tertanam (terenkripsi, key eksternal): {n} ({len(plain)} byte, crc32=0x{crc:08X})")

    out.append(
        "typedef struct { const char *name; const unsigned char *data; unsigned len; "
        "const unsigned char *iv; unsigned crc32; } shv_embedded;"
    )
    out.append("static const shv_embedded SHV_EMBED[] = {")
    out += [it + "," for it in items] if items else ["    { 0, 0, 0, 0, 0 }"]
    out.append("};")
    out.append(f"#define SHV_EMBED_N {len(items)}")
    out.append("#endif")
    with open(args.out_scripts_h, "w") as f:
        f.write("\n".join(out) + "\n")
    print(f"ditulis {args.out_scripts_h} - {len(items)} script terenkripsi")

    # TIDAK ADA byte key di sini sama sekali - cuma penanda mode + path file di konsol.
    key_h = [
        "/* GENERATED oleh tools/embed_scripts_enc_nokey.py - jangan diedit */",
        "/* SENGAJA tidak ada byte key di file ini. Key dibaca saat runtime dari",
        "   SHV_DIR \"/" + args.key_on_console_path + "\" di konsol (lihat shv_lua.c). */",
        "#ifndef SHV_EMBEDDED_KEY_H",
        "#define SHV_EMBEDDED_KEY_H",
        "#define SHV_EMBED_KEY_EXTERNAL 1",
        '#define SHV_EMBED_KEY_FILE "' + args.key_on_console_path + '"',
        "#endif",
    ]
    with open(args.out_key_h, "w") as f:
        f.write("\n".join(key_h) + "\n")
    print(f"ditulis {args.out_key_h} (tanpa key)")

    os.makedirs(os.path.dirname(os.path.abspath(args.save_key_to)) or ".", exist_ok=True)
    with open(args.save_key_to, "w") as f:
        f.write(key.hex() + "\n")
    try:
        os.chmod(args.save_key_to, 0o600)
    except OSError:
        pass

    print()
    print("=" * 64)
    print("  KEY AES-256 build ini (HANYA ditampilkan sekali, SIMPAN sendiri):")
    print(f"  {key.hex()}")
    print(f"  Juga ditulis ke: {args.save_key_to}  (JANGAN commit / upload file ini)")
    print()
    print("  File .prx hasil build TIDAK berisi key ini sama sekali.")
    print(f"  Supaya plugin bisa jalan, buat /data/GoldHEN/Roleplay/{args.key_on_console_path}")
    print("  di konsol berisi 32 byte biner dari key di atas, misalnya dengan:")
    print(f"      python3 tools/make_key_bin.py {args.save_key_to} {args.key_on_console_path}")
    print("  lalu salin file itu ke konsol lewat FTP/GoldHEN (bukan lewat .prx).")
    print("=" * 64)


if __name__ == "__main__":
    main()
