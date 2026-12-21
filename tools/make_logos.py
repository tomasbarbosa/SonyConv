#!/usr/bin/env python3
"""Gera as 3 propostas de logótipo (docs/logos). Corre dentro de docs/logos: python3 ../../tools/make_logos.py"""
from PIL import Image, ImageDraw, ImageFont, ImageFilter
import math
S = 1024; SS = 2; W = S * SS
F = '/usr/share/fonts/truetype/dejavu/'

def finish(img, name):
    img = img.resize((S, S), Image.LANCZOS).convert('RGB')
    img.save(name)
    return img

def rounded_mask(size, r):
    m = Image.new('L', (size, size), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, size - 1, size - 1], radius=r, fill=255)
    return m

# ---------- A) Estúdio: gradiente laranja, objetiva branca com seta para baixo
def estudio():
    img = Image.new('RGB', (W, W))
    d = ImageDraw.Draw(img)
    for y in range(W):
        t = y / W
        c = (int(255 - 20 * t), int(150 - 60 * t), int(70 - 40 * t))
        d.line([(0, y), (W, y)], fill=c)
    cx, cy = W / 2, W / 2 + 20 * SS
    # corpo da câmara (contorno arredondado)
    bw, bh = 640 * SS, 440 * SS
    d.rounded_rectangle([cx - bw/2, cy - bh/2, cx + bw/2, cy + bh/2], radius=110 * SS, outline='white', width=46 * SS)
    d.rounded_rectangle([cx - 190*SS, cy - bh/2 - 70*SS, cx - 40*SS, cy - bh/2 + 10*SS], radius=26*SS, fill='white')
    # objetiva
    r = 150 * SS
    d.ellipse([cx - r, cy - r, cx + r, cy + r], outline='white', width=46 * SS)
    # seta para baixo dentro da objetiva
    aw = 34 * SS
    d.line([(cx, cy - 70*SS), (cx, cy + 50*SS)], fill='white', width=aw)
    d.polygon([(cx - 70*SS, cy + 10*SS), (cx + 70*SS, cy + 10*SS), (cx, cy + 90*SS)], fill='white')
    return finish(img, 'A_estudio.png')

# ---------- B) Película: fundo escuro quente, fotograma com perfurações, "S" serif e luz vermelha
def pelicula():
    img = Image.new('RGB', (W, W), (20, 17, 15))
    glow = Image.new('RGB', (W, W), (0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse([W*0.15, -W*0.35, W*0.85, W*0.45], fill=(150, 30, 22))
    glow = glow.filter(ImageFilter.GaussianBlur(170 * SS))
    img = Image.blend(img, glow, 0.55)
    d = ImageDraw.Draw(img)
    # tira de película
    x0, x1 = 170*SS, W - 170*SS
    y0, y1 = 250*SS, W - 250*SS
    d.rectangle([x0, y0, x1, y1], fill=(10, 8, 7))
    for i in range(8):
        px = x0 + 40*SS + i * ((x1 - x0 - 80*SS) / 7) - 22*SS
        for py in (y0 + 28*SS, y1 - 68*SS):
            d.rounded_rectangle([px, py, px + 44*SS, py + 40*SS], radius=8*SS, fill=(239, 230, 216))
    # fotograma (papel)
    fx0, fy0, fx1, fy1 = x0 + 70*SS, y0 + 110*SS, x1 - 70*SS, y1 - 110*SS
    d.rectangle([fx0, fy0, fx1, fy1], fill=(239, 230, 216))
    d.rectangle([fx0 + 18*SS, fy0 + 18*SS, fx1 - 18*SS, fy1 - 18*SS], fill=(28, 22, 19))
    font = ImageFont.truetype(F + 'DejaVuSerif-Bold.ttf', 330 * SS)
    d.text((W/2, (fy0 + fy1)/2 + 6*SS), 'S', font=font, fill=(242, 232, 220), anchor='mm')
    # ponto vermelho (luz de laboratório)
    d.ellipse([fx1 - 90*SS, fy0 + 40*SS, fx1 - 40*SS, fy0 + 90*SS], fill=(226, 70, 58))
    mono = ImageFont.truetype(F + 'DejaVuSansMono.ttf', 30 * SS)
    d.text((fx0 + 10*SS, fy1 + 16*SS), '24A', font=mono, fill=(226, 70, 58))
    d.text((fx1 - 10*SS, fy1 + 16*SS), 'A6000', font=mono, fill=(168, 153, 138), anchor='ra')
    return finish(img, 'B_pelicula.png')

# ---------- C) ASCII: câmara desenhada com caracteres, gradiente vermelho → azul do AlbumBG
def ascii_logo():
    cell = 38 * SS
    cols = W // cell
    # silhueta da câmara (máscara de brilho)
    m = Image.new('L', (W, W), 0)
    md = ImageDraw.Draw(m)
    cx, cy = W/2, W/2 + 20*SS
    md.rounded_rectangle([cx - 340*SS, cy - 220*SS, cx + 340*SS, cy + 230*SS], radius=90*SS, fill=205)
    md.rounded_rectangle([cx - 210*SS, cy - 300*SS, cx - 50*SS, cy - 200*SS], radius=20*SS, fill=205)
    md.ellipse([cx - 175*SS, cy - 165*SS, cx + 175*SS, cy + 185*SS], fill=70)
    md.ellipse([cx - 115*SS, cy - 105*SS, cx + 115*SS, cy + 125*SS], fill=255)
    md.ellipse([cx - 55*SS, cy - 45*SS, cx + 55*SS, cy + 65*SS], fill=20)
    md.ellipse([cx + 220*SS, cy - 180*SS, cx + 280*SS, cy - 120*SS], fill=255)
    m = m.filter(ImageFilter.GaussianBlur(10 * SS))
    img = Image.new('RGB', (W, W), (0, 0, 0))
    d = ImageDraw.Draw(img)
    font = ImageFont.truetype(F + 'DejaVuSansMono-Bold.ttf', int(cell * 1.15))
    ramp = ' .:-+=*#%@'
    for gy in range(cols):
        for gx in range(cols):
            x, y = gx * cell + cell // 2, gy * cell + cell // 2
            v = m.getpixel((x, y)) / 255
            # fundo: pontos muito ténues
            if v < 0.05:
                ch, col = ('.' if (gx * 7 + gy * 3) % 4 == 0 else ' '), (80, 16, 8)
            else:
                ch = ramp[min(len(ramp) - 1, int(v * (len(ramp) - 1) + 0.5))]
                # paleta da capa vermelha do AlbumBG ("sala"): vermelho escuro → laranja → quase branco quente
                stops = [(0.0, (120, 18, 8)), (0.45, (214, 52, 24)), (0.75, (255, 140, 90)), (1.0, (255, 214, 180))]
                for (a, ca), (b, cb) in zip(stops, stops[1:]):
                    if v <= b:
                        k = (v - a) / (b - a)
                        col = tuple(int(ca[i] + (cb[i] - ca[i]) * k) for i in range(3))
                        break
            if ch != ' ':
                d.text((x, y), ch, font=font, fill=col, anchor='mm')
    return finish(img, 'C_ascii.png')

ims = [estudio(), pelicula(), ascii_logo()]
# folha de comparação: em tamanho de ícone com a máscara do iOS + rótulos
T = 360; pad = 50
sheet = Image.new('RGB', (pad + 3 * (T + pad), T + 2 * pad + 70), (242, 242, 247))
sd = ImageDraw.Draw(sheet)
lab = ImageFont.truetype(F + 'DejaVuSans.ttf', 30)
for i, (im, name) in enumerate(zip(ims, ['A · Estúdio', 'B · Película', 'C · ASCII'])):
    icon = im.resize((T, T), Image.LANCZOS)
    x = pad + i * (T + pad)
    sheet.paste(icon, (x, pad), rounded_mask(T, int(T * 0.2237)))
    sd.text((x + T / 2, pad + T + 40), name, font=lab, fill=(28, 28, 30), anchor='mm')
sheet.save('logos_comparacao.png')
print('ok')
