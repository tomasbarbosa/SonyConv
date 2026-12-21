#!/usr/bin/env python3
"""Gera ios/SonyConv/Resources/albumbg.html a partir do repositório AlbumBG.

    git clone https://github.com/tomasbarbosa/albumbg /tmp/albumbg
    python3 tools/build_albumbg.py /tmp/albumbg

O HTML gerado é autónomo (imagens embutidas como data: URL), para a WKWebView da app
o abrir sem rede. A animação corre sozinha (sem scroll): capa vermelha ("sala"),
e ao fim de ~5 s a passagem para a capa azul ("boca"), em ciclo.
"""
import base64
import os
import sys

SECONDS_TO_SWITCH = 5.0   # o AlbumBG muda de capa aos 9,8 s do seu tempo; aceleramos para ~5 s
CROSS_AT = 9.8

src = sys.argv[1] if len(sys.argv) > 1 else "../albumbg"
out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(__file__), "..", "ios", "SonyConv", "Resources", "albumbg.html")

js = open(os.path.join(src, "albumbg.js"), encoding="utf-8").read()


def patch(old, new):
    global js
    if old not in js:
        sys.exit(f"albumbg.js mudou: não encontrei {old!r}")
    js = js.replace(old, new, 1)


patch("image: 'assets/sala.jpg',", "image: (window.__ALBUMBG_IMAGES || {}).sala || 'assets/sala.jpg',")
patch("image: 'assets/boca.jpg',", "image: (window.__ALBUMBG_IMAGES || {}).boca || 'assets/boca.jpg',")
patch("  morph: 2.4,", "  morph: 2.4,\n  speed: Number(ds.speed) || 1,          // velocidade do modo automático (SonyConv)")
patch("else cur = amb % TOTAL;", "else cur = (amb * CFG.speed) % TOTAL;")


# dentro de <script> inline, "</script" fecharia o bloco antes do tempo
js = js.replace("</script", "<\\/script")


def data_url(name):
    with open(os.path.join(src, "assets", name), "rb") as f:
        return "data:image/jpeg;base64," + base64.b64encode(f.read()).decode()


html = f"""<!DOCTYPE html>
<html lang="pt">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover">
<style>html {{ background: #0b0302; }} body {{ margin: 0; height: 100vh; overflow: hidden; }}</style>
</head>
<body>
<script>window.__ALBUMBG_IMAGES = {{ sala: "{data_url('sala.jpg')}", boca: "{data_url('boca.jpg')}" }};</script>
<script data-presets="sala,boca" data-scroll="false" data-cell="8" data-speed="{CROSS_AT / SECONDS_TO_SWITCH:.3f}">
{js}
</script>
</body>
</html>
"""
os.makedirs(os.path.dirname(out), exist_ok=True)
with open(out, "w", encoding="utf-8") as f:
    f.write(html)
print(f"{out}: {len(html) // 1024} KB")
