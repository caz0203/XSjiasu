#!/usr/bin/env python3
"""生成「文件下载助手」图标。

构图（对照参考图）：近白冷调底 + 蓝色渐变文件夹 + 白色纸页（右上折角）+ 前面板立体包边。
输出 1024 及 iOS 所需全套尺寸，以及启动页透明 logo。
"""
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageChops

S = 3                      # 超采样倍数
W = 1024 * S
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Resources", "icons")
os.makedirs(OUT, exist_ok=True)

# ---------------- 基础工具 ----------------
def rr(box, radius):
    m = Image.new("L", (W, W), 0)
    ImageDraw.Draw(m).rounded_rectangle([int(v * S) for v in box], radius=int(radius * S), fill=255)
    return m


def poly(points):
    m = Image.new("L", (W, W), 0)
    ImageDraw.Draw(m).polygon([(int(x * S), int(y * S)) for x, y in points], fill=255)
    return m


def gradient(c1, c2, p1=(0.0, 0.0), p2=(1.0, 1.0)):
    yy, xx = np.mgrid[0:W, 0:W].astype(np.float32) / W
    dx, dy = p2[0] - p1[0], p2[1] - p1[1]
    t = ((xx - p1[0]) * dx + (yy - p1[1]) * dy) / (dx * dx + dy * dy + 1e-6)
    t = np.clip(t, 0.0, 1.0)[..., None]
    a = np.array(c1, dtype=np.float32)
    b = np.array(c2, dtype=np.float32)
    return Image.fromarray((a * (1 - t) + b * t).astype(np.uint8), "RGB")


def solid(color):
    return Image.new("RGB", (W, W), color)


def paste(base, mask, color_img):
    base.paste(color_img, (0, 0), mask)


def shade(base, mask, color, alpha):
    base.paste(color, (0, 0), mask.point(lambda v: int(v * alpha)))


# ---------------- 背景：近白冷调 ----------------
bg = gradient((255, 255, 255), (232, 240, 250), p1=(0.0, 0.0), p2=(0.42, 1.0))
glow = Image.new("L", (W, W), 0)
ImageDraw.Draw(glow).ellipse([-W * 0.30, -W * 0.40, W * 0.80, W * 0.70], fill=115)
glow = glow.filter(ImageFilter.GaussianBlur(170 * S / 3))
bg = Image.composite(solid((255, 255, 255)), bg, glow)
img = bg.convert("RGB")

# ---------------- 几何 ----------------
FOLD = 96                                   # 纸页折角
BACK_TAB = rr((136, 198, 468, 330), 54)
BACK_BODY = rr((136, 252, 888, 796), 56)
back = ImageChops.lighter(BACK_TAB, BACK_BODY)

PAGE = (256, 222, 772, 540)
PAGE_R = 22
paper_full = rr(PAGE, PAGE_R)
paper = ImageChops.subtract(paper_full, poly([
    (PAGE[2] - FOLD, PAGE[1] - 6), (PAGE[2] + 6, PAGE[1] - 6), (PAGE[2] + 6, PAGE[1] + FOLD),
]))
front = rr((126, 356, 898, 790), 58)
front_lip = ImageChops.offset(front, 0, int(11 * S))

# ---------------- 整体投影 ----------------
shadow = ImageChops.lighter(back, front).filter(ImageFilter.GaussianBlur(26 * S))
shadow = ImageChops.offset(shadow, 0, int(16 * S))
shade(img, shadow, (16, 34, 64), 0.26)

# ---------------- 背板 ----------------
paste(img, back, gradient((48, 208, 250), (12, 122, 236), p1=(0.16, 0.0), p2=(0.86, 1.0)))
# 背板内缘提亮，让标签页有厚度
rim = ImageChops.subtract(back, ImageChops.offset(back, 0, int(7 * S)))
shade(img, ImageChops.multiply(rim, back), (188, 236, 255), 0.55)

# ---------------- 纸页 ----------------
paper_shadow = paper.filter(ImageFilter.GaussianBlur(9 * S))
paper_shadow = ImageChops.offset(paper_shadow, 0, int(6 * S))
shade(img, paper_shadow, (110, 143, 182), 0.28)

paste(img, paper, gradient((255, 255, 255), (232, 240, 250), p1=(0.1, 0.0), p2=(0.6, 1.0)))
# 纸页描边：白纸在近白底上需要一圈浅灰边才能立住
pw = int(2 * S)
outline = ImageChops.subtract(
    paper.filter(ImageFilter.MaxFilter(pw * 2 + 1)), paper)
shade(img, outline, (203, 217, 234), 0.85)

# 折角背面
flap = poly([
    (PAGE[2] - FOLD, PAGE[1]), (PAGE[2], PAGE[1] + FOLD), (PAGE[2] - FOLD, PAGE[1] + FOLD),
])
paste(img, flap, gradient((214, 226, 242), (240, 246, 253), p1=(0.9, 0.0), p2=(0.2, 1.0)))
flap_edge = ImageChops.subtract(flap, flap.filter(ImageFilter.MinFilter(pw * 2 + 1)))
shade(img, flap_edge, (188, 204, 226), 0.62)

# ---------------- 前面板：立体包边 ----------------
paste(img, front_lip, gradient((10, 74, 176), (4, 48, 132), p1=(0.2, 0.0), p2=(0.8, 1.0)))
paste(img, front, gradient((58, 208, 252), (8, 96, 226), p1=(0.22, 0.0), p2=(0.82, 1.0)))

# 顶部玻璃高光带
hl = ImageChops.multiply(front, gradient((255, 255, 255), (0, 0, 0),
                                         p1=(0.30, 0.0), p2=(0.30, 0.30)).convert("L"))
shade(img, hl, (255, 255, 255), 0.34)

# 上/左侧棱光
stroke = Image.new("L", (W, W), 0)
ImageDraw.Draw(stroke).rounded_rectangle(
    [int(126 * S), int(356 * S), int(898 * S), int(790 * S)], radius=int(58 * S),
    outline=255, width=int(3 * S))
edge_fade = gradient((255, 255, 255), (0, 0, 0), p1=(0.05, 0.0), p2=(0.80, 1.0)).convert("L")
stroke = ImageChops.multiply(stroke, edge_fade)
shade(img, stroke, (255, 255, 255), 0.60)

# 底部压暗收口
bot = ImageChops.multiply(front, gradient((0, 0, 0), (255, 255, 255),
                                          p1=(0.5, 0.80), p2=(0.5, 1.0)).convert("L"))
shade(img, bot, (3, 40, 112), 0.20)

# ---------------- 输出 ----------------
icon = img.resize((1024, 1024), Image.LANCZOS)
icon.save(os.path.join(OUT, "AppIcon1024.png"))

sizes = {
    "AppIcon60x60@2x.png": 120, "AppIcon60x60@3x.png": 180,
    "AppIcon60x60@2x~ipad.png": 120, "AppIcon76x76@2x~ipad.png": 152,
    "AppIcon40x40@2x.png": 80, "AppIcon40x40@3x.png": 120,
    "AppIcon29x29@2x.png": 58, "AppIcon29x29@3x.png": 87,
    "AppIcon20x20@2x.png": 40, "AppIcon20x20@3x.png": 60,
}
for name, size in sizes.items():
    icon.resize((size, size), Image.LANCZOS).save(os.path.join(OUT, name))

# 启动页 logo：透明底只留文件夹
glyph = Image.new("RGBA", (W, W), (0, 0, 0, 0))
glyph.paste(img, (0, 0), ImageChops.lighter(back, front))
glyph = glyph.crop(glyph.getbbox())
canvas = Image.new("RGBA", (glyph.width + 40 * S, glyph.height + 40 * S), (0, 0, 0, 0))
canvas.alpha_composite(glyph, (20 * S, 20 * S))
canvas = canvas.resize((220, 220), Image.LANCZOS)
canvas.save(os.path.join(OUT, "LaunchLogo.png"))

print("icons done:", icon.size, "launch:", canvas.size)
