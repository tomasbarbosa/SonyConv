#!/usr/bin/env python3
"""Gera ios/SonyConv/Resources/capas.html (fundo ASCII da página Câmara).

Junta tools/capas_src.html com as capas (reduzidas e embutidas em base64, para o
WebGL as poder ler dentro do WKWebView sem problemas de origem).
Uso: python3 tools/build_capas.py
"""
import base64
import io
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "ios" / "SonyConv" / "Resources"


def data_uri(path: Path, max_side: int = 720) -> str:
    im = Image.open(path).convert("RGB")
    im.thumbnail((max_side, max_side), Image.LANCZOS)
    buf = io.BytesIO()
    im.save(buf, "JPEG", quality=86, optimize=True)
    return "data:image/jpeg;base64," + base64.b64encode(buf.getvalue()).decode()


def main() -> None:
    html = (ROOT / "tools" / "capas_src.html").read_text(encoding="utf-8")
    for name in ("demo_sala", "demo_boca", "cover_flowerboy", "cover_strokes", "cover_alfredo2"):
        html = html.replace(f"@@{name}@@", data_uri(RES / f"{name}.jpg"))
    assert "@@" not in html, "falta uma capa"
    out = RES / "capas.html"
    out.write_text(html, encoding="utf-8")
    print(f"{out.relative_to(ROOT)}: {out.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main()
