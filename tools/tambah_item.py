#!/usr/bin/env python3
"""Tambahkan item dari tools/katalog_item.py ke proyek. Jalankan dari mana saja:  python3 tools/tambah_item.py [folder items/ sumber]
Membuat / memperbarui:
  assets/items/<kode>.png            salinan ikon (nama = kode item)
  scripts/embed/item_tambahan.lua    ITEM_TAMBAHAN (dipakai inventory.lua) + daftar ikon sprite (IKON_SPRITE.EKSTRA)
  tools/kode_item_baru.txt           kode + nama file ikon (dibaca tools/buat_tekstur_ikon.py untuk texture DLC)
  relay.py (kalau path diberikan)    blok BERAT_ITEM_TAMBAHAN di dalam relay.py
"""
import os, re, shutil, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from katalog_item import KATALOG

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "items")
RELAY = sys.argv[2] if len(sys.argv) > 2 else None
DST = os.path.join(ROOT, "assets", "items")
ADA = {"roti", "burger", "air", "soda", "uang", "kayu", "kayupotong", "papan", "ikan", "batu", "batucuci", "tembaga", "besi", "emas",
       "berlian", "minyak", "minyaksuling", "bensin", "wol", "kain", "pakaian", "ayamhidup", "ayampotong", "ayamkemas"}
HEWAN = {"boar": "Babi Hutan", "cormorant": "Kormoran", "coyote": "Koyote", "deer": "Rusa", "mlion": "Singa Gunung", "rabbit": "Kelinci"}
MUTU = {"bad": "Buruk", "good": "Bagus", "perfect": "Sempurna"}

rows = []
for h, nm in [(h, nm) for h in HEWAN for nm in MUTU]:
    rows.append(["leather_%s_%s" % (h, nm), "kulit%s%s" % (h, nm), "Kulit %s (%s)" % (HEWAN[h], MUTU[nm]), "0.3", "b", "0", "0"])
for ln in KATALOG.splitlines():
    ln = ln.strip()
    if not ln or ln.startswith("#"):
        continue
    p = ln.split("|")
    if len(p) == 5:
        p += ["0", "0"]          # baris jenis x (hanya ikon) tanpa lapar / haus
    if len(p) != 7:
        sys.exit("baris salah: " + ln)
    rows.append(p)

sudah, item, ikon = set(), [], []        # item: yang masuk DAFTAR; ikon: (kode, file asli)
for f, kode, nama, berat, jenis, lapar, haus in rows:
    kode = kode or re.sub(r"[^a-z0-9]", "", f.lower())
    if not re.fullmatch(r"[a-z0-9]+", kode):
        sys.exit("kode tidak valid: %r (huruf kecil / angka saja)" % kode)
    if kode in sudah:
        sys.exit("kode ganda: " + kode)
    sudah.add(kode)
    png = os.path.join(SRC, f + ".png")
    if not os.path.exists(png):
        sys.exit("ikon tidak ada: " + png)
    ikon.append((kode, png))
    if jenis == "x":
        if kode not in ADA:
            sys.exit("jenis x hanya untuk kode yang sudah ada: " + kode)
        continue
    if kode in ADA:
        sys.exit("kode bentrok dengan item yang sudah ada: " + kode)
    item.append((kode, nama, float(berat), int(lapar), int(haus), jenis))

os.makedirs(DST, exist_ok=True)
for kode, png in ikon:
    shutil.copyfile(png, os.path.join(DST, kode + ".png"))

def lua(s): return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'
o = ["-- GENERATED oleh tools/tambah_item.py dari tools/katalog_item.py - jangan diedit tangan (ubah katalognya lalu jalankan ulang).",
     "-- Item tambahan inventory: { kode, nama, berat kg, lapar, haus, jenis }  jenis: m makanan, n minuman, b barang (tidak bisa dipakai).",
     "-- Dibaca inventory.lua. Ikon sprite didaftarkan ke IKON_SPRITE.EKSTRA (ikon_sprite.lua harus dimuat lebih dulu), jadi tidak perlu mosaik kotak.",
     "ITEM_TAMBAHAN = {"]
for kode, nama, berat, lapar, haus, jenis in item:
    o.append("  { %s, %s, %s, %d, %d, %s }," % (lua(kode), lua(nama), repr(berat), lapar, haus, lua(jenis)))
o += ["}", "if IKON_SPRITE and IKON_SPRITE.EKSTRA then",
      "  for _, k in ipairs({ " + ", ".join(lua(k) for k, _ in ikon) + " }) do IKON_SPRITE.EKSTRA.item[k] = true end",
      "end", ""]
open(os.path.join(ROOT, "scripts", "embed", "item_tambahan.lua"), "w", encoding="utf-8").write("\n".join(o))
open(os.path.join(ROOT, "tools", "kode_item_baru.txt"), "w").write("\n".join(k for k, _ in ikon) + "\n")

if RELAY:
    blok = ["# --- BERAT_ITEM_TAMBAHAN: GENERATED oleh tools/tambah_item.py (sama dengan scripts/embed/item_tambahan.lua), satuan 1/100 kg",
            "BERAT_ITEM_TAMBAHAN = {"]
    baris, cur = [], "   "
    for kode, nama, berat, lapar, haus, jenis in item:
        t = ' "%s": %d,' % (kode, round(berat * 100))
        if len(cur) + len(t) > 118:
            baris.append(cur); cur = "   "
        cur += t
    baris.append(cur)
    blok += baris + ["}", "BERAT_ITEM.update(BERAT_ITEM_TAMBAHAN)", "# --- akhir BERAT_ITEM_TAMBAHAN"]
    s = open(RELAY, encoding="utf-8").read()
    s = re.sub(r"# --- BERAT_ITEM_TAMBAHAN:.*?# --- akhir BERAT_ITEM_TAMBAHAN\n", "", s, flags=re.S)
    m = re.search(r"BERAT_ITEM = \{.*?\n\}\n", s, flags=re.S)
    if not m:
        sys.exit("BERAT_ITEM tidak ditemukan di relay.py")
    s = s[:m.end()] + "\n".join(blok) + "\n" + s[m.end():]
    open(RELAY, "w", encoding="utf-8", newline="\n").write(s)
print("item baru: %d, ikon: %d (kulit %d dari generator)" % (len(item), len(ikon), len(HEWAN) * len(MUTU)))
