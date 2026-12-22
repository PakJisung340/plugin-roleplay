#!/usr/bin/env python3
"""Render tampilan asli tm1_pausemenu (web/build) menjadi tekstur "pausemenu" + tata letak untuk pausemenu.lua.

  python3 tools/buat_tekstur_pausemenu.py <folder tm1_pausemenu-main/web/build> <anton-latin-400-normal.woff2>

Hasil: out_pausemenu/pausemenu/*.dds, out_pausemenu/preview/*.png, scripts/embed/pausemenu_data.lua
Lalu: OpenIV buat pausemenu.ytd, Import semua DDS (nama tekstur = nama file), konversi ytd2otd,
bungkus dlc.rpf (group GROUP_PAUSEMENU di setup2.xml), taruh di unduhan/pausemenu/dlc.rpf di server.
Butuh: pip install pillow playwright && playwright install chromium
"""
import base64, functools, http.server, io, os, sys, threading
from PIL import Image
from playwright.sync_api import sync_playwright

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
BUILD, FONT = sys.argv[1], sys.argv[2]
OUT = os.path.join(ROOT, "out_pausemenu")

# Tombol server yang tampil di panel BINDINGS
BINDINGS = [("OPTIONS", "Menu jeda"), ("R3", "Menu interaksi"), ("D-pad atas", "Ponsel"),
            ("L1 + D-pad bawah", "Inventory"), ("L1 + D-pad atas", "Daftar warga"), ("L1 + D-pad kiri", "Angkat tangan"),
            ("L1 + D-pad kanan", "Menunjuk"), ("L3", "Jongkok"), ("L1 + R1", "Pesan / iklan"),
            ("L1 + Segitiga", "Menu job"), ("L1 + Kotak", "Gendong"), ("Tahan D-pad kiri", "Bicara di radio")]

LOCALE = dict(cashMoney="Uang Tunai", bankMoney="Uang Bank", map="Peta", bindings="Tombol",
              playersOnline="Pemain online", ems="Medis", police="Polisi", mechanic="Mekanik",
              blackMoney="", vipMoney="", settings="", discord="", cancel="", exit="", exitMsg="")
DATA = dict(playerName="NAMA", job="PENGANGGURAN", secondaryJob=None, cashMoney="0000000", bankMoney="0000000",
            blackMoney=None, vipMoney=None, playersOnline="64", playersMax="64", policeState="TIDAK TERSEDIA",
            emsState="TIDAK TERSEDIA", mechanicState="TIDAK TERSEDIA", website=None, youtubeURL=None,
            twitterURL=None, instagramURL=None, discordURL=None)


def tulis_dds(im, path):
    w, h = im.size
    hdr = bytearray(128)
    def u32(o, v): hdr[o:o + 4] = int(v).to_bytes(4, "little")
    hdr[0:4] = b"DDS "
    for o, v in ((4, 124), (8, 0x100F), (12, h), (16, w), (20, w * 4), (76, 32), (80, 0x41), (88, 32),
                 (92, 0xFF0000), (96, 0xFF00), (100, 0xFF), (104, 0xFF000000), (108, 0x1000)):
        u32(o, v)
    open(path, "wb").write(bytes(hdr) + im.tobytes("raw", "BGRA"))


def dua(n):
    p = 32
    while p * 1.4 < n:
        p *= 2
    return p


def simpan(nama, png, ukuran=None):
    im = Image.open(io.BytesIO(png)).convert("RGBA")
    im = im.resize(ukuran or (dua(im.width), dua(im.height)), Image.LANCZOS)
    tulis_dds(im, os.path.join(OUT, "pausemenu", nama + ".dds"))
    im.save(os.path.join(OUT, "preview", nama + ".png"))


def main():
    os.makedirs(os.path.join(OUT, "pausemenu"), exist_ok=True)
    os.makedirs(os.path.join(OUT, "preview"), exist_ok=True)
    H = functools.partial(http.server.SimpleHTTPRequestHandler, directory=BUILD)
    H.log_message = lambda *a: None
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    font = base64.b64encode(open(FONT, "rb").read()).decode()
    css = "@font-face{font-family:'Anton';src:url(data:font/woff2;base64,%s)}" % font
    kotak, teks = {}, {}
    with sync_playwright() as p:
        br = p.chromium.launch()
        pg = br.new_page(viewport={"width": 1920, "height": 1080})
        pg.route("**/fonts.g*/**", lambda r: r.abort())
        pg.goto("http://127.0.0.1:%d/index.html" % srv.server_port)
        pg.wait_for_selector("#mainContainer", state="attached")
        pg.add_style_tag(content=css + ".settings,.discord,.exit,.web-btn,.bottom-right,.bottom-center,.exit-popup-container{display:none!important}"
                         ".bindings{flex:1}.center-left-btns{display:flex;flex-direction:column}.center-right-btns{display:none}"
                         "#root{font-family:'Anton'}")
        pg.wait_for_timeout(300)
        pg.evaluate("""([d,l])=>{window.postMessage({action:'getData',data:{data:d,locale:l}},'*');
                       window.postMessage({action:'togglePauseMenu',data:{enabled:true}},'*')}""", [DATA, LOCALE])
        pg.evaluate("document.fonts.ready")
        pg.wait_for_timeout(900)
        pg.screenshot(path=os.path.join(OUT, "preview", "_utuh.png"))

        def rect(sel):
            return pg.eval_on_selector(sel, "e=>{const r=e.getBoundingClientRect();return [r.x,r.y,r.width,r.height]}")

        for k, sel in (("nama", "#player-name"), ("job", ".job-card span"), ("cash", ".cash #money"),
                       ("bank", ".info-card:not(.cash) #money"), ("players", ".bottom-card:nth-child(1) #info"),
                       ("police", ".police #info"), ("ems", ".ems #info"), ("mech", ".mechanic #info")):
            teks[k] = rect(sel)

        def ambil(nama, sel, m=16, sembunyi=None):
            x, y, w, h = rect(sel)
            st = pg.add_style_tag(content="*{visibility:hidden!important}%s,%s *{visibility:visible!important}" % (sel, sel)
                                  + ("%s{visibility:hidden!important}" % sembunyi if sembunyi else ""))
            clip = {"x": x - m, "y": y - m, "width": w + 2 * m, "height": h + 2 * m}
            simpan(nama, pg.screenshot(clip=clip, omit_background=True))
            st.evaluate("e=>e.remove()")
            kotak[nama] = [clip["x"], clip["y"], clip["width"], clip["height"]]

        ambil("map", ".center-button.map")
        ambil("bind", ".center-button.bindings")
        ambil("job", ".job-card", 0, ".job-card span")
        ambil("cash", ".info-card.cash", 0, "#money")
        ambil("bank", ".info-card:not(.cash)", 0, "#money")
        ambil("players", ".bottom-card:nth-child(1)", 12, "#info")
        ambil("police", ".bottom-card.police", 12, "#info")
        ambil("ems", ".bottom-card.ems", 12, "#info")
        ambil("mech", ".bottom-card.mechanic", 12, "#info")

        # latar gelap radial
        st = pg.add_style_tag(content="#root *{visibility:hidden!important}")
        simpan("latar", pg.screenshot(omit_background=True), (256, 128))
        st.evaluate("e=>e.remove()")

        # huruf Anton dengan bayangan (nama, uang, status)
        g = br.new_page(viewport={"width": 200, "height": 200})
        g.set_content("<style>%s body{margin:0}#g{display:inline-block;font:64px/96px 'Anton';color:#fff;white-space:pre;"
                      "padding:0 8px;text-shadow:1px 1px 8px #000d}</style><span id=g>A</span>" % css)
        g.evaluate("document.fonts.ready")
        huruf = {}
        for c in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.,-_$/:+'":
            g.eval_on_selector("#g", "(e,c)=>e.textContent=c", c)
            w = g.eval_on_selector("#g", "e=>e.getBoundingClientRect().width")
            simpan("g%d" % ord(c), g.screenshot(clip={"x": 0, "y": 0, "width": w, "height": 96}, omit_background=True), (64, 128))
            huruf[ord(c)] = w

        # panel BINDINGS (gaya sama dengan popup asli)
        baris = "".join("<div><b>%s</b><span>%s</span></div>" % b for b in BINDINGS)
        g.set_viewport_size({"width": 700, "height": 800})
        g.set_content("<style>%s body{margin:0}#p{width:520px;padding:32px;border-radius:10px;background:#494949;color:#fff;"
                      "font:20px/2 'Anton';text-transform:uppercase}h1{margin:0 0 12px;font:32px 'Anton';text-align:center}"
                      "div{display:flex;justify-content:space-between;border-top:1px solid #666}b{color:#f9d900;font-weight:400}"
                      "p{margin:16px 0 0;text-align:center;font-size:16px;color:#bbb}</style>"
                      "<div id=x></div><section id=p><h1>Daftar Tombol</h1>%s<p>Tekan O untuk kembali</p></section>"
                      "<style>#x{display:none}section div{display:flex}</style>" % (css, baris))
        g.evaluate("document.fonts.ready")
        el = g.query_selector("#p")
        bb = el.bounding_box()
        simpan("panel", el.screenshot(omit_background=True), (512, 512))
        kotak["panel"] = [960 - bb["width"] / 2, 540 - bb["height"] / 2, bb["width"], bb["height"]]
        br.close()
    srv.shutdown()

    f = lambda v: ",".join("%.1f" % n for n in v)
    o = ["-- GENERATED oleh tools/buat_tekstur_pausemenu.py - jangan diedit tangan. Satuan: piksel pada layar 1920x1080.",
         "PAUSEMENU_DATA = {",
         "  kotak = { %s }," % ", ".join("%s={%s}" % (k, f(v)) for k, v in kotak.items()),
         "  teks = { %s }," % ", ".join("%s={%s}" % (k, f(v)) for k, v in teks.items()),
         "  huruf = { %s }," % ", ".join("[%d]=%.1f" % (k, v) for k, v in huruf.items()),
         "}"]
    open(os.path.join(ROOT, "scripts", "embed", "pausemenu_data.lua"), "w").write("\n".join(o) + "\n")
    print(len(os.listdir(os.path.join(OUT, "pausemenu"))), "tekstur")


main()
