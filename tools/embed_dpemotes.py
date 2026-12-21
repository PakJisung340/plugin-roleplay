#!/usr/bin/env python3
"""embed_dpemotes.py: ubah dpemotes/Client/AnimationList.lua menjadi scripts/embed/emote_dp.lua (data emote untuk lucky_menu.lua).

Pakai:
    python3 tools/embed_dpemotes.py <AnimationList.lua> [scripts/embed/emote_dp.lua]

Yang diambil : DP.Emotes, DP.Dances, DP.PropEmotes (animasi biasa, scenario, dan animasi + prop).
Yang dilewati: DP.Shared (butuh dua pemain), DP.Expressions, DP.Walks, serta animasi custom (stream FiveM) yang tidak ada di GTA V PS4.
Urutan item = urutan nama (huruf kecil) per kategori, jadi kode emote ("e<nomor>") sama di semua PS4 selama file ini sama.
Kode emote dikirim ke pemain lain lewat paket "G" (relay.py menerima [a-z0-9]{1,12}); pemain lain memutar animasi yang sama dari tabel ini.
"""
import re
import sys

# kamus animasi yang bukan bawaan GTA V (hanya ada di server FiveM): dilewati
CUSTOM_AWAL = ("custom@", "timee@", "psadbor", "swingspiderman", "2_rakat")
BAGIAN = (("Emotes", "emote"), ("Dances", "dance"), ("PropEmotes", "prop"))


def buang_komentar(t):
    return re.sub(r"--[^\n]*", "", t)


def cocok_kurung(t, mulai):
    """t[mulai] == '{' -> indeks kurung tutup pasangannya (abaikan isi string)"""
    d, i, n = 0, mulai, len(t)
    while i < n:
        c = t[i]
        if c == '"':
            i = t.index('"', i + 1)
        elif c == "{":
            d += 1
        elif c == "}":
            d -= 1
            if d == 0:
                return i
        i += 1
    raise ValueError("kurung tidak seimbang")


def bagian(t, nama):
    m = re.search(r"^DP\.%s\s*=\s*\{" % nama, t, re.M)
    if not m:
        return ""
    a = m.end() - 1
    return t[a:cocok_kurung(t, a) + 1]


def angka(s):
    v = float(s)
    return int(v) if v == int(v) else v


def placement(opsi, kunci):
    m = re.search(r"(?<![A-Za-z])%s\s*=\s*\{([^}]*)\}" % kunci, opsi)
    if not m:
        return None
    v = [angka(x) for x in m.group(1).replace("\n", " ").split(",") if x.strip()]
    return v if len(v) == 6 else None


def prop(opsi, nm, bone, plc):
    m = re.search(r"""(?<![A-Za-z])%s\s*=\s*["']([^"']+)["']""" % nm, opsi)
    b = re.search(r"(?<![A-Za-z])%s\s*=\s*(\d+)" % bone, opsi)
    p = placement(opsi, plc)
    if not (m and b and p):
        return None
    return [m.group(1), int(b.group(1))] + p


def label_bersih(s, cadangan):
    s = re.sub(r"~[a-zA-Z]~", "", s)
    s = s.encode("ascii", "ignore").decode()
    s = re.sub(r"\s+", " ", s).strip(" -")
    s = s.replace('"', "'").replace("\\", "")
    return (s or cadangan)[:30]


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def lua_num(v):
    return repr(v) if isinstance(v, float) else str(v)


def baca(t):
    hasil, lewat = [], 0
    for sec, kat in BAGIAN:
        isi = bagian(t, sec)
        for m in re.finditer(r'\[\s*"([^"]+)"\s*\]\s*=\s*\{', isi):
            a = m.end() - 1
            b = cocok_kurung(isi, a)
            badan = isi[a:b + 1]
            s = re.match(r'\{\s*"([^"]*)"\s*,\s*"([^"]*)"\s*,\s*"([^"]*)"', badan)
            if not s:
                lewat += 1
                print("tidak terbaca:", sec, m.group(1), file=sys.stderr)
                continue
            d, an, lb = s.groups()
            nama = label_bersih(lb, m.group(1))
            opsi = badan[s.end():]
            e = {"k": kat, "n": nama, "kunci": m.group(1)}
            if d in ("Scenario", "MaleScenario", "ScenarioObject"):
                e["s"] = an
                e["so"] = d == "ScenarioObject"
            else:
                if d.startswith(CUSTOM_AWAL):
                    lewat += 1
                    continue
                loop = re.search(r"EmoteLoop\s*=\s*true", opsi) is not None
                mv = re.search(r"EmoteMoving\s*=\s*(true|false)", opsi)
                stuck = re.search(r"EmoteStuck\s*=\s*true", opsi) is not None
                # sama dengan OnEmotePlay() di dpemotes/Client/Emote.lua
                if loop:
                    flag = 51 if (mv and mv.group(1) == "true") else 1
                elif mv and mv.group(1) == "true":
                    flag = 51
                elif mv and mv.group(1) == "false":
                    flag = 0
                elif stuck:
                    flag = 50
                else:
                    flag = 0
                du = re.search(r"EmoteDuration\s*=\s*(\d+)", opsi)
                e.update(d=d, a=an, f=flag, l=int(du.group(1)) if du else -1)
                ps = []
                p1 = prop(opsi, "Prop", "PropBone", "PropPlacement")
                if p1:
                    ps.append(p1)
                    p2 = prop(opsi, "SecondProp", "SecondPropBone", "SecondPropPlacement")
                    if p2:
                        ps.append(p2)
                if ps:
                    e["p"] = ps
            hasil.append(e)
    return hasil, lewat


def tulis(hasil, keluar, sumber):
    urut = {"emote": 0, "dance": 1, "prop": 2}
    hasil.sort(key=lambda e: (urut[e["k"]], e["n"].lower(), e["kunci"].lower()))
    o = [
        "-- emote_dp.lua: DIHASILKAN oleh tools/embed_dpemotes.py dari %s - jangan diedit tangan." % sumber,
        "-- Data emote dpemotes (Emotes / Dances / PropEmotes) untuk menu Animasi di lucky_menu.lua. Dimuat sebelum lucky_menu.lua (embed.txt).",
        "-- Item: k = kategori, n = nama, d/a = dict/anim, f = flag TASK_PLAY_ANIM, l = lama ms (-1 = sampai dihentikan),",
        "--       s = scenario (so = scenario di belakang pemain), p = prop { model, tulang, x, y, z, rx, ry, rz } (maks 2)",
        "DPEMOTE = {",
    ]
    for i, e in enumerate(hasil, 1):
        f = ["k=%s" % lua_str(e["k"]), "n=%s" % lua_str(e["n"])]
        if "s" in e:
            f.append("s=%s" % lua_str(e["s"]))
            if e["so"]:
                f.append("so=true")
        else:
            f += ["d=%s" % lua_str(e["d"]), "a=%s" % lua_str(e["a"]), "f=%d" % e["f"], "l=%d" % e["l"]]
            if "p" in e:
                f.append("p={%s}" % ",".join("{%s,%d,%s}" % (lua_str(p[0]), p[1], ",".join(lua_num(x) for x in p[2:])) for p in e["p"]))
        o.append("  { %s }," % ", ".join(f))
    o.append("}")
    open(keluar, "w", encoding="utf-8", newline="\n").write("\n".join(o) + "\n")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    sumber = sys.argv[1]
    keluar = sys.argv[2] if len(sys.argv) > 2 else "scripts/embed/emote_dp.lua"
    hasil, lewat = baca(buang_komentar(open(sumber, encoding="utf-8", errors="replace").read()))
    tulis(hasil, keluar, sumber.replace("\\", "/").split("/")[-1])
    n = {}
    for e in hasil:
        n[e["k"]] = n.get(e["k"], 0) + 1
    print("ditulis %s: %d emote %s, dilewati %d (custom / tidak terbaca)" % (keluar, len(hasil), n, lewat))
