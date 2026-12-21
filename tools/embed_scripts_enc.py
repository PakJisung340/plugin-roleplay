#!/usr/bin/env python3
"""
tools/embed_scripts_enc.py — Tanam scripts/embed/*.lua ke src/embedded_scripts.h
SUDAH TERENKRIPSI (AES-256-CTR), menggantikan langkah lama yang menanam Lua
sebagai teks polos.

Dipakai saat build (lihat .github/workflows/build-prx.yml, langkah
"Tanam script Lua ke plugin"):

    python3 tools/embed_scripts_enc.py scripts/embed src/embedded_scripts.h src/embedded_key.h

Key AES-256 dibuat baru secara acak tiap kali dijalankan (kecuali --key diisi),
lalu DICETAK ke layar/log build. Key yang sama juga ditanam (dalam bentuk
terpecah dua bagian yang di-XOR) ke src/embedded_key.h supaya plugin bisa
mendekripsi sendiri saat start di PS4 — jadi kamu TIDAK perlu masukkan key
manual di konsol, cukup simpan key yang tercetak untuk catatan/debug.

Format tiap entry di embedded_scripts.h:
    nama file, ciphertext (sama panjang dengan plaintext, CTR tidak perlu padding),
    IV 16 byte (counter awal, acak per file), CRC32 dari PLAINTEXT (untuk
    memastikan dekripsi di plugin menghasilkan isi yang benar).

PENTING (baca juga catatan di src/aes256_ctr.h):
    - Ini melindungi dari "buka file .prx lalu strings/grep", bukan proteksi
      mutlak terhadap reverse engineering. Setelah didekripsi ke memori saat
      plugin jalan, isinya tetap bisa diambil lewat memory dump.
    - Key ditanam di binary (meski dipecah/di-XOR). Siapa pun yang sabar
      membongkar logika shv_lua.c bisa merekonstruksi key itu. Tujuannya
      menaikkan biaya analisis, bukan membuatnya mustahil.
"""

import argparse
import binascii
import os
import re
import struct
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
    ap.add_argument("out_key_h", help="src/embedded_key.h")
    ap.add_argument("--key", help="key hex 64 karakter (32 byte); kalau kosong, dibuat acak")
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
        "/* GENERATED oleh tools/embed_scripts_enc.py - jangan diedit */",
        "/* Script Lua di sini TERENKRIPSI AES-256-CTR, didekripsi saat plugin start (lihat shv_lua.c). */",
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
        print(f"tertanam (terenkripsi): {n} ({len(plain)} byte, crc32=0x{crc:08X})")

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

    # Key ditanam terpecah: A acak, B = key XOR A. Plugin menyusun ulang: key = A ^ B.
    # Ini BUKAN enkripsi key yang kuat, cuma supaya key tidak nongol utuh lewat
    # strings/grep satu blok 32-byte polos. Lihat catatan di aes256_ctr.h.
    a = os.urandom(KEY_LEN)
    b = bytes(x ^ y for x, y in zip(key, a))
    key_h = [
        "/* GENERATED oleh tools/embed_scripts_enc.py - jangan diedit */",
        "#ifndef SHV_EMBEDDED_KEY_H",
        "#define SHV_EMBEDDED_KEY_H",
        c_array("SHV_KEY_A", a),
        c_array("SHV_KEY_B", b),
        "#define SHV_EMBED_KEY_READY 1",
        "#endif",
    ]
    with open(args.out_key_h, "w") as f:
        f.write("\n".join(key_h) + "\n")
    print(f"ditulis {args.out_key_h}")

    print()
    print("=" * 64)
    print("  KEY AES-256 build ini (SIMPAN untuk catatan/debug):")
    print(f"  {key.hex()}")
    print("  (Key ini SUDAH ditanam ke embedded_key.h secara terpecah, jadi")
    print("   PRX hasil build tetap bisa jalan sendiri di PS4 tanpa kamu")
    print("   masukkan key manual. Simpan baris di atas hanya untuk arsip.)")
    print("=" * 64)


if __name__ == "__main__":
    main()
