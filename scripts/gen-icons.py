#!/usr/bin/env python3
"""生成 PureScan 净扫的应用图标资产（分层图标 + 启动图标 + 应用内品牌标）。

设计语言（与 《需求与设计文档.md》 第 5 章一致）：
  * 92% 中性色 + 8% 唯一品牌色：图标只在品牌蓝与白、扫描绿之间用色。
  * 符号：纸张 + 四角扫描锁定框（`#16A34A`），代表「端侧边缘吸附扫描」。

产物：
  AppScope/resources/base/media/{background,foreground}.png   1024（分层图标）
  entry/src/main/resources/base/media/{background,foreground}.png  模块内同名副本
  entry/src/main/resources/base/media/startIcon.png           256（启动窗口图标）
  entry/src/main/resources/base/media/ic_brand_purescan.png   128（应用内品牌标）

用法：python3 scripts/gen-icons.py   （依赖 Pillow，macOS 自带字体即可）
"""
from __future__ import annotations

import math
import os

from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP_MEDIA = os.path.join(ROOT, "AppScope", "resources", "base", "media")
ENTRY_MEDIA = os.path.join(ROOT, "entry", "src", "main", "resources", "base", "media")

SIZE = 1024
S = 4  # 超采样倍数
W = SIZE * S

BRAND_TOP = (0x2E, 0x7B, 0xFF)
BRAND_BOTTOM = (0x08, 0x48, 0xCC)
BRAND_LIGHT = (0x6F, 0xA8, 0xFF)
SCAN_GREEN = (0x16, 0xA3, 0x4A)
INK = (0x09, 0x09, 0x0B)


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def gradient(size: int) -> Image.Image:
    """左上到右下的品牌蓝渐变，叠一层极轻的左上高光。"""
    img = Image.new("RGB", (size, size))
    px = img.load()
    for y in range(size):
        for x in range(size):
            t = (x / size * 0.55 + y / size * 0.45)
            base = lerp(BRAND_TOP, BRAND_BOTTOM, t)
            # 左上柔和高光
            d = math.hypot(x / size - 0.18, y / size - 0.12)
            hi = max(0.0, 1.0 - d / 0.55) * 0.16
            px[x, y] = lerp(base, BRAND_LIGHT, hi)
    return img


def rounded_rect(draw, box, radius, fill=None, outline=None, width=1):
    draw.rounded_rectangle(box, radius=radius, fill=fill, outline=outline, width=width)


def draw_corners(draw, cx, cy, half, arm, thick, color, radius=18):
    """四角扫描锁定框：只画 L 形的两条边，端点做圆角。"""
    x0, x1 = cx - half, cx + half
    y0, y1 = cy - half, cy + half
    # 左上
    draw.rounded_rectangle((x0, y0, x0 + arm, y0 + thick), radius=radius // 3, fill=color)
    draw.rounded_rectangle((x0, y0, x0 + thick, y0 + arm), radius=radius // 3, fill=color)
    # 右上
    draw.rounded_rectangle((x1 - arm, y0, x1, y0 + thick), radius=radius // 3, fill=color)
    draw.rounded_rectangle((x1 - thick, y0, x1, y0 + arm), radius=radius // 3, fill=color)
    # 左下
    draw.rounded_rectangle((x0, y1 - thick, x0 + arm, y1), radius=radius // 3, fill=color)
    draw.rounded_rectangle((x0, y1 - arm, x0 + thick, y1), radius=radius // 3, fill=color)
    # 右下
    draw.rounded_rectangle((x1 - arm, y1 - thick, x1, y1), radius=radius // 3, fill=color)
    draw.rounded_rectangle((x1 - thick, y1 - arm, x1, y1), radius=radius // 3, fill=color)


def sheet_motif(canvas: Image.Image, scale: float = 1.0, shadow: bool = True):
    """在 1024 画布中央画「纸张 + 绿色四角框 + 内容线 + 归档勾」。"""
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    cx, cy = W // 2, W // 2
    sw = int(390 * S * scale)
    sh = int(492 * S * scale)
    x0, y0 = cx - sw // 2, cy - sh // 2
    x1, y1 = cx + sw // 2, cy + sh // 2

    # 纸张投影（只在合成 startIcon 时用；分层前景保持透明干净）
    if shadow:
        shadow_layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
        sd = ImageDraw.Draw(shadow_layer)
        off = int(26 * S * scale)
        sd.rounded_rectangle((x0 + off, y0 + off, x1 + off, y1 + off), radius=int(40 * S * scale),
                             fill=(0, 0, 0, 90))
        shadow_layer = shadow_layer.filter(ImageFilter.GaussianBlur(int(26 * S * scale)))
        layer = Image.alpha_composite(layer, shadow_layer)
        draw = ImageDraw.Draw(layer)

    # 纸张本体
    rounded_rect(draw, (x0, y0, x1, y1), int(40 * S * scale), fill=(255, 255, 255, 255))

    # 折角（右上）
    fold = int(96 * S * scale)
    draw.polygon([(x1 - fold, y0), (x1, y0 + fold), (x1 - fold, y0 + fold)], fill=(238, 240, 245, 255))

    # 内容线（cobalt / neutral）
    pad = int(56 * S * scale)
    line_h = int(26 * S * scale)
    gap = int(40 * S * scale)
    y = y0 + pad
    widths = [0.86, 0.66, 0.92, 0.52]
    for i, wf in enumerate(widths):
        color = (10, 89, 247, 255) if i == 0 else (9, 9, 11, 42)
        draw.rounded_rectangle((x0 + pad, y, x0 + pad + int((sw - pad * 2) * wf), y + line_h),
                               radius=line_h // 2, fill=color)
        y += line_h + gap

    # 绿色四角吸附框（在纸张外圈一点，形成边缘锁定语义）
    half = int(258 * S * scale)
    arm = int(88 * S * scale)
    thick = int(22 * S * scale)
    draw_corners(draw, cx, cy, half, arm, thick, SCAN_GREEN + (255,))

    # 右下归档成功勾（绿色圆底 + 白勾），压在框角上
    r = int(64 * S * scale)
    ccx, ccy = x1 - int(6 * S * scale), y1 - int(6 * S * scale)
    draw.ellipse((ccx - r, ccy - r, ccx + r, ccy + r), fill=SCAN_GREEN + (255,))
    lw = int(11 * S * scale)
    draw.line([(ccx - int(26 * S * scale), ccy), (ccx - int(6 * S * scale), ccy + int(20 * S * scale)),
               (ccx + int(30 * S * scale), ccy - int(20 * S * scale))],
              fill=(255, 255, 255, 255), width=lw, joint="curve")
    return layer


def super_save(img: Image.Image, path: str, size: int):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.resize((size, size), Image.LANCZOS).save(path, optimize=True)
    print(f"  ✓ {os.path.relpath(path, ROOT)}")


def build_background() -> Image.Image:
    bg = gradient(W).convert("RGBA")
    # 极轻的底部加深，避免大图标发灰
    overlay = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    od = ImageDraw.Draw(overlay)
    od.rectangle((0, int(W * 0.62), W, W), fill=(0, 0, 0, 26))
    return Image.alpha_composite(bg, overlay)


def main():
    print("PureScan icon assets")
    background = build_background()

    # 分层图标：background 铺满、foreground 透明
    foreground = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    foreground = Image.alpha_composite(foreground, sheet_motif(foreground, scale=0.92, shadow=False))

    for media_dir in (APP_MEDIA, ENTRY_MEDIA):
        super_save(background, os.path.join(media_dir, "background.png"), SIZE)
        super_save(foreground, os.path.join(media_dir, "foreground.png"), SIZE)

    # 启动图标：背景 + 前景合成，去掉外圈安全区留白
    start = Image.alpha_composite(background, sheet_motif(background, scale=0.80, shadow=True))
    super_save(start, os.path.join(ENTRY_MEDIA, "startIcon.png"), 256)

    # 应用内品牌标：圆角方底 + 扫描角 + 中线（对应原型工作台里的纯线扫描符号）
    brand = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    mask = Image.new("L", (W, W), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, W, W), radius=int(W * 0.235), fill=255)
    brand = Image.composite(background, brand, mask)
    bd = ImageDraw.Draw(brand)
    ink = (255, 255, 255, 255)
    half = int(W * 0.265)
    arm = int(W * 0.115)
    thick = int(W * 0.042)
    draw_corners(bd, W // 2, W // 2, half, arm, thick, ink, radius=0)
    bd.rounded_rectangle((W // 2 - int(W * 0.135), W // 2 - thick // 2,
                          W // 2 + int(W * 0.135), W // 2 + thick // 2),
                         radius=thick // 2, fill=ink)
    super_save(brand, os.path.join(ENTRY_MEDIA, "ic_brand_purescan.png"), 128)
    print("done")


if __name__ == "__main__":
    main()
