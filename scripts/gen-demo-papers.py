#!/usr/bin/env python3
"""生成 PureScan 净扫内置的演示扫描件（首次启动 / 恢复演示数据时使用）。

为什么要内置演示件：
  1. 新用户第一次打开就能看到「结构化的票据 + 报销统计 + 到期提醒」，而不是空库；
  2. 模拟器等没有端侧 OCR 模型的环境也能完整走通归档 / 报销包 / 保险箱链路；
  3. 应用市场截图与门店演示使用同一套素材，避免线上出现占位图。

产物：entry/src/main/resources/rawfile/demo/*.jpg  （A4 比例，长边 1754px，质量 82）

用法：python3 scripts/gen-demo-papers.py   （依赖 Pillow + macOS 中文字体）
"""
from __future__ import annotations

import math
import os
import random

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "entry", "src", "main", "resources", "rawfile", "demo")

W, H = 1240, 1754
INK = (24, 24, 27)
MUTED = (86, 90, 98)
LINE = (196, 198, 204)
RED = (196, 30, 30)
BLUE = (10, 89, 247)

FONT_TITLE = "/System/Library/Fonts/STHeiti Medium.ttc"
FONT_BODY = "/System/Library/Fonts/Hiragino Sans GB.ttc"
FONT_SERIF = "/System/Library/Fonts/Supplemental/Songti.ttc"
FONT_MONO = "/System/Library/Fonts/SFNSMono.ttf"
FONT_MONO_FALLBACK = "/System/Library/Fonts/Menlo.ttc"

_font_cache: dict = {}


def font(path: str, size: int, index: int = 0) -> ImageFont.FreeTypeFont:
    key = (path, size, index)
    if key not in _font_cache:
        _font_cache[key] = ImageFont.truetype(path, size, index=index)
    return _font_cache[key]


def body(size: int) -> ImageFont.FreeTypeFont:
    return font(FONT_BODY, size)


def title(size: int) -> ImageFont.FreeTypeFont:
    return font(FONT_TITLE, size)


def serif(size: int) -> ImageFont.FreeTypeFont:
    return font(FONT_SERIF, size)


def mono(size: int) -> ImageFont.FreeTypeFont:
    return font(FONT_MONO, size)


def paper(seed: int = 7) -> Image.Image:
    """一张带极轻纸张噪点与边缘阴影的扫描底。"""
    img = Image.new("RGB", (W, H), (253, 252, 250))
    rnd = random.Random(seed)
    noise = Image.new("L", (W, H))
    npx = noise.load()
    for y in range(0, H, 2):
        for x in range(0, W, 2):
            v = 246 + rnd.randint(0, 8)
            npx[x, y] = v
    noise = noise.resize((W, H), Image.BILINEAR)
    img = Image.composite(Image.new("RGB", (W, H), (255, 255, 255)), img, noise)
    draw = ImageDraw.Draw(img)
    # 扫描边缘的一点点暗角，模拟真实拍摄
    for i in range(26):
        alpha = int(18 * (1 - i / 26))
        draw.rectangle((i, i, W - 1 - i, H - 1 - i), outline=(235 - alpha, 233 - alpha, 229 - alpha))
    return img


def seal(img: Image.Image, cx: int, cy: int, r: int, text: str, sub: str = "发票专用章") -> None:
    """红色圆形印章：外环 + 五角星 + 环形文字（用逐字旋转近似）。"""
    draw = ImageDraw.Draw(img)
    draw.ellipse((cx - r, cy - r, cx + r, cy + r), outline=RED, width=6)
    draw.ellipse((cx - r + 12, cy - r + 12, cx + r - 12, cy + r - 12), outline=(RED[0], RED[1], RED[2]), width=2)
    # 五角星
    pts = []
    for i in range(10):
        ang = -math.pi / 2 + i * math.pi / 5
        rad = r * 0.26 if i % 2 == 0 else r * 0.11
        pts.append((cx + rad * math.cos(ang), cy + rad * math.sin(ang)))
    draw.polygon(pts, fill=RED)
    # 环形文字（顶部弧）
    f = serif(max(18, r // 6))
    n = len(text)
    span = math.radians(150)
    for i, ch in enumerate(text):
        ang = -math.pi / 2 - span / 2 + span * (i / max(1, n - 1))
        tx = cx + (r - 26) * math.cos(ang)
        ty = cy + (r - 26) * math.sin(ang)
        tile = Image.new("RGBA", (f.size * 2, f.size * 2), (0, 0, 0, 0))
        td = ImageDraw.Draw(tile)
        td.text((f.size, f.size), ch, font=f, fill=RED, anchor="mm")
        tile = tile.rotate(-math.degrees(ang) - 90, resample=Image.BICUBIC)
        img.paste(tile, (int(tx - f.size), int(ty - f.size)), tile)
    f2 = serif(max(16, r // 9))
    draw.text((cx, cy + r * 0.42), sub, font=f2, fill=RED, anchor="mm")


def kv(draw, x, y, label, value, label_w=210, size=27, gap=46):
    draw.text((x, y), label, font=body(size), fill=MUTED)
    draw.text((x + label_w, y), value, font=body(size), fill=INK)
    return y + gap


def dashed(draw, x0, y, x1):
    x = x0
    while x < x1:
        draw.line((x, y, min(x + 12, x1), y), fill=(150, 150, 150), width=2)
        x += 20


def finish(img: Image.Image, name: str, rotate: float = -0.25) -> None:
    """做成略带倾斜的扫描页并落盘。"""
    canvas = Image.new("RGB", (W + 40, H + 40), (226, 226, 228))
    img = img.rotate(rotate, resample=Image.BICUBIC, expand=False, fillcolor=(250, 249, 247))
    # 软阴影
    shadow = Image.new("RGBA", (W + 40, H + 40), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.rectangle((22, 24, W + 18, H + 18), fill=(0, 0, 0, 46))
    shadow = shadow.filter(ImageFilter.GaussianBlur(9))
    canvas = Image.alpha_composite(canvas.convert("RGBA"), shadow)
    canvas.paste(img, (12, 12))
    out = os.path.join(OUT, name)
    canvas.convert("RGB").save(out, "JPEG", quality=82, optimize=True)
    print(f"  ✓ {os.path.relpath(out, ROOT)}  {os.path.getsize(out) // 1024} KB")


# ---------------------------------------------------------------- 发票
def invoice_hotel() -> Image.Image:
    img = paper(11)
    d = ImageDraw.Draw(img)
    x, w = 70, W - 140
    d.text((x, 74), "增值税电子专用发票", font=title(46), fill=INK)
    d.text((x, 142), "（住宿服务 · 数电票）", font=body(24), fill=MUTED)
    d.text((W - 300, 78), "发票号码：", font=body(23), fill=MUTED)
    d.text((W - 300, 112), "26112000001849200001", font=mono(23), fill=INK)
    d.line((x, 200, x + w, 200), fill=LINE, width=3)
    y = 232
    y = kv(d, x, y, "购买方名称", "净扫数字科技（北京）有限公司")
    y = kv(d, x, y, "统一社会信用代码", "91110105MA01882911")
    y = kv(d, x, y, "销方名称", "北京全季酒店管理有限公司")
    y = kv(d, x, y, "销方税号", "91110108MA01776624")
    y = kv(d, x, y, "开票日期", "2026年11月26日")
    y += 18
    # 明细表
    d.line((x, y, x + w, y), fill=LINE, width=2)
    y += 16
    cols = [x, x + 300, x + 540, x + 660, x + 800, x + 950]
    headers = ["项目名称", "规格型号", "数量", "单价", "金额", "税率"]
    for i, hd in enumerate(headers):
        d.text((cols[i], y), hd, font=body(24), fill=MUTED)
    y += 44
    d.line((x, y, x + w, y), fill=LINE, width=2)
    y += 14
    row = ["*住宿服务*房费", "大床房", "1", "641.51", "641.51", "6%"]
    for i, v in enumerate(row):
        d.text((cols[i], y), v, font=body(24), fill=INK)
    y += 46
    d.line((x, y, x + w, y), fill=LINE, width=2)
    y += 26
    d.text((x + 560, y), "价税合计（小写）", font=body(24), fill=MUTED)
    d.text((x + 760, y - 4), "¥680.00", font=title(30), fill=INK)
    y += 54
    d.text((x, y), "价税合计（大写） 陆佰捌拾元整", font=body(24), fill=INK)
    y += 60
    d.text((x, y), "备注：住宿日期 2026-11-25 至 2026-11-26 · 单间含早", font=body(22), fill=MUTED)
    seal(img, W - 300, H - 280, 118, "北京全季酒店管理有限公司")
    d.text((x, H - 120), "开票人：张敏", font=body(23), fill=MUTED)
    d.text((W - 470, H - 120), "收款人：李静", font=body(23), fill=MUTED)
    return img


def invoice_flight() -> Image.Image:
    img = paper(12)
    d = ImageDraw.Draw(img)
    x, w = 64, W - 128
    d.text((x, 70), "航空运输电子客票行程单", font=title(44), fill=INK)
    d.text((x, 136), "ITINERARY / RECEIPT", font=mono(22), fill=MUTED)
    d.text((W - 330, 74), "填开日期  2026-11-24", font=body(22), fill=MUTED)
    d.text((W - 330, 108), "电子客票号  999-2489103821", font=mono(21), fill=INK)
    d.line((x, 188, x + w, 188), fill=LINE, width=3)
    y = 220
    y = kv(d, x, y, "旅客姓名", "陈明远 / CHEN MINGYUAN", 160)
    y = kv(d, x, y, "身份证件号", "110105198406******", 160)
    y = kv(d, x, y, "承运人", "中国国际航空股份有限公司 (CA)", 160)
    y = kv(d, x, y, "航程", "北京首都 T3 (PEK) → 上海虹桥 T2 (SHA)", 160)
    y = kv(d, x, y, "航班号 / 舱位", "CA1501 / 经济舱 Y", 160)
    y = kv(d, x, y, "出行日期", "2026-11-24  08:00", 160)
    y += 14
    d.line((x, y, x + w, y), fill=LINE, width=2)
    y += 24
    fares = [("票价", "CNY 1310.00"), ("民航发展基金", "CNY 50.00"), ("燃油附加费", "CNY 60.00")]
    for label, value in fares:
        d.text((x + 40, y), label, font=body(25), fill=MUTED)
        d.text((x + 420, y), value, font=mono(25), fill=INK)
        y += 52
    d.line((x, y, x + w, y), fill=LINE, width=2)
    y += 24
    d.text((x + 40, y), "合计", font=body(26), fill=INK)
    d.text((x + 400, y - 6), "¥ 1,420.00", font=title(34), fill=INK)
    d.text((x, H - 250), "签收：__________________", font=body(23), fill=MUTED)
    seal(img, W - 280, H - 300, 114, "中国国际航空股份有限公司", "客票专用章")
    d.text((x, H - 110), "本行程单仅作报销凭证使用，不作为登机凭证。", font=body(20), fill=MUTED)
    return img


def invoice_digital(name: str, no: str, date: str, seller: str, tax: str,
                    item: str, amount: str, seed: int) -> Image.Image:
    img = paper(seed)
    d = ImageDraw.Draw(img)
    x, w = 70, W - 140
    d.text((x, 74), "电子发票（普通发票）", font=title(44), fill=INK)
    d.text((W - 320, 78), "发票号码", font=body(22), fill=MUTED)
    d.text((W - 320, 112), no, font=mono(23), fill=INK)
    d.text((W - 320, 152), f"开票日期 {date}", font=body(22), fill=MUTED)
    d.line((x, 210, x + w, 210), fill=LINE, width=3)
    y = 244
    y = kv(d, x, y, "购买方", "净扫数字科技（北京）有限公司")
    y = kv(d, x, y, "统一社会信用代码", tax)
    y = kv(d, x, y, "销售方", seller)
    y += 10
    d.line((x, y, x + w, y), fill=LINE, width=2)
    y += 20
    d.text((x, y), "项目名称", font=body(23), fill=MUTED)
    d.text((x + 260, y), "数量", font=body(23), fill=MUTED)
    d.text((x + 380, y), "单价", font=body(23), fill=MUTED)
    d.text((x + 540, y), "金额", font=body(23), fill=MUTED)
    d.text((x + 700, y), "税率", font=body(23), fill=MUTED)
    y += 42
    d.line((x, y, x + w, y), fill=LINE, width=2)
    y += 14
    d.text((x, y), item, font=body(24), fill=INK)
    d.text((x + 260, y), "1", font=body(24), fill=INK)
    d.text((x + 380, y), amount, font=body(24), fill=INK)
    d.text((x + 540, y), amount, font=body(24), fill=INK)
    d.text((x + 700, y), "6%", font=body(24), fill=INK)
    y += 56
    d.line((x, y, x + w, y), fill=LINE, width=2)
    y += 26
    d.text((x + 520, y), "价税合计（小写）", font=body(24), fill=MUTED)
    d.text((x + 760, y - 4), f"¥{amount}", font=title(30), fill=INK)
    y += 62
    d.text((x, y), f"价税合计（大写） {amount} 元整", font=body(24), fill=INK)
    seal(img, W - 290, H - 300, 116, seller if len(seller) <= 12 else seller[:12], "发票专用章")
    d.text((x, H - 120), "开票人：系统自动开具", font=body(21), fill=MUTED)
    return img


def invoice_toll() -> Image.Image:
    img = paper(15)
    d = ImageDraw.Draw(img)
    x, w = 70, W - 140
    d.text((x, 80), "通行费电子发票", font=title(44), fill=INK)
    d.text((W - 320, 84), "发票号码", font=body(22), fill=MUTED)
    d.text((W - 320, 118), "26112000001849200001", font=mono(23), fill=RED)  # 故意与住宿发票重复，用于查重演示
    d.text((W - 320, 158), "开票日期 2026-11-27", font=body(22), fill=MUTED)
    d.line((x, 214, x + w, 214), fill=LINE, width=3)
    y = 250
    y = kv(d, x, y, "购买方", "净扫数字科技（北京）有限公司")
    y = kv(d, x, y, "销售方", "北京首都高速公路发展有限公司")
    y = kv(d, x, y, "通行区间", "首都机场高速 · 天竺收费站 → 五元桥")
    y = kv(d, x, y, "通行时间", "2026-11-27 19:42")
    y += 20
    d.line((x, y, x + w, y), fill=LINE, width=2)
    y += 30
    d.text((x + 480, y), "价税合计（小写）", font=body(24), fill=MUTED)
    d.text((x + 740, y - 4), "¥25.00", font=title(30), fill=INK)
    d.text((x, y + 70), "备注：该发票号码与已归档的住宿发票重复，报销包生成时会自动排除。", font=body(21), fill=MUTED)
    seal(img, W - 290, H - 300, 112, "北京首都高速公路发展有限公司"[:12], "通行费专用章")
    return img


# ---------------------------------------------------------------- 合同 / 证件 / 表格
def contract_lease() -> Image.Image:
    img = paper(21)
    d = ImageDraw.Draw(img)
    x, w = 110, W - 220
    d.text((W // 2, 92), "房屋租赁合同", font=title(52), fill=INK, anchor="ma")
    d.text((W // 2, 166), "（2026 年度 · 张江科学城 B 座 902 室）", font=body(24), fill=MUTED, anchor="ma")
    d.line((x, 218, x + w, 218), fill=LINE, width=2)
    y = 258
    d.text((x, y), "出租方（甲方）：上海张江高科园区置业有限公司", font=body(26), fill=INK)
    y += 46
    d.text((x, y), "承租方（乙方）：净扫数字工作室", font=body(26), fill=INK)
    y += 46
    d.text((x, y), "签署日期：2026 年 01 月 05 日", font=body(26), fill=INK)
    y += 56
    d.text((x, y), "第一条  租赁标的", font=title(27), fill=INK)
    y += 40
    d.text((x, y), "甲方将坐落于上海市浦东新区张江科学城 B 座 902 室的房屋出租给乙方办公使用，", font=body(24), fill=INK)
    y += 36
    d.text((x, y), "建筑面积 86.5 平方米，含独立工位 12 个与一间会议室。", font=body(24), fill=INK)
    y += 54
    d.text((x, y), "第二条  租赁期限", font=title(27), fill=INK)
    y += 40
    d.text((x, y), "租赁期限自 2026 年 01 月 06 日起至 2026 年 12 月 05 日止，共计 11 个月。", font=body(24), fill=INK)
    y += 36
    d.text((x, y), "期满前 30 日，乙方享有同等条件优先续租权，需以书面形式确认。", font=body(24), fill=INK)
    y += 54
    d.text((x, y), "第三条  租金及支付", font=title(27), fill=INK)
    y += 40
    d.text((x, y), "月租金人民币 18,600 元（含税），押二付一，每月 5 日前支付。", font=body(24), fill=INK)
    y += 54
    d.text((x, y), "第四条  违约与争议解决", font=title(27), fill=INK)
    y += 40
    d.text((x, y), "任何一方违约，应提前 15 日书面通知；争议提交上海仲裁委员会解决。", font=body(24), fill=INK)
    y += 100
    d.text((x, H - 300), "甲方（盖章）：______________", font=body(24), fill=INK)
    d.text((x + 560, H - 300), "乙方（盖章）：______________", font=body(24), fill=INK)
    d.text((x, H - 236), "日期：2026-01-05", font=body(24), fill=INK)
    d.text((x + 560, H - 236), "日期：2026-01-05", font=body(24), fill=INK)
    seal(img, x + 150, H - 260, 106, "上海张江高科园区置业有限公司"[:10], "合同专用章")
    d.text((x, H - 130), "合同编号：ZJGK-2026-0105-B902 · 原件扫描归档", font=body(20), fill=MUTED)
    return img


def contract_consulting() -> Image.Image:
    img = paper(22)
    d = ImageDraw.Draw(img)
    x, w = 110, W - 220
    d.text((W // 2, 100), "年度设计顾问技术服务协议", font=title(48), fill=INK, anchor="ma")
    d.text((W // 2, 172), "DESIGN CONSULTING AGREEMENT · 2026-2027", font=mono(22), fill=MUTED, anchor="ma")
    d.line((x, 220, x + w, 220), fill=LINE, width=2)
    y = 262
    d.text((x, y), "委托方（甲方）：杭州云栖智能科技有限公司", font=body(26), fill=INK)
    y += 46
    d.text((x, y), "顾问方（乙方）：林立设计事务所", font=body(26), fill=INK)
    y += 46
    d.text((x, y), "签署日期：2026 年 09 月 12 日", font=body(26), fill=INK)
    y += 56
    d.text((x, y), "一、服务内容", font=title(27), fill=INK)
    y += 40
    d.text((x, y), "乙方为甲方提供品牌视觉体系、产品界面与年度营销物料的顾问与交付服务。", font=body(24), fill=INK)
    y += 54
    d.text((x, y), "二、服务期限", font=title(27), fill=INK)
    y += 40
    d.text((x, y), "自 2026 年 09 月 12 日起至 2027 年 09 月 11 日止，服务期为 12 个月。", font=body(24), fill=INK)
    y += 54
    d.text((x, y), "三、合同金额与结算", font=title(27), fill=INK)
    y += 40
    d.text((x, y), "合同总额人民币壹拾贰万元整（¥120,000.00），分两期结算，各 50%。", font=body(24), fill=INK)
    y += 54
    d.text((x, y), "四、知识产权", font=title(27), fill=INK)
    y += 40
    d.text((x, y), "交付成果著作权归甲方所有，乙方保留署名与案例展示权。", font=body(24), fill=INK)
    y += 100
    d.text((x, H - 300), "甲方（盖章）：______________", font=body(24), fill=INK)
    d.text((x + 560, H - 300), "乙方（盖章）：______________", font=body(24), fill=INK)
    seal(img, x + 150, H - 262, 104, "杭州云栖智能科技有限公司"[:10], "合同专用章")
    d.text((x, H - 130), "本页为扫描件首页，续页共 6 页。", font=body(20), fill=MUTED)
    return img


def id_card() -> Image.Image:
    img = paper(31)
    d = ImageDraw.Draw(img)
    # 正反面合页：上下两张卡片
    def card(y0: int, front: bool):
        d.rounded_rectangle((90, y0, W - 90, y0 + 520), radius=26, fill=(252, 250, 244), outline=(198, 200, 206), width=3)
        d.rounded_rectangle((90, y0, W - 90, y0 + 96), radius=26, fill=(230, 238, 252))
        d.rectangle((90, y0 + 48, W - 90, y0 + 96), fill=(230, 238, 252))
        d.text((130, y0 + 34), "中华人民共和国居民身份证" if front else "签发机关 / 有效期限", font=title(30), fill=(40, 60, 100))
        if front:
            d.text((130, y0 + 140), "姓名   陈明远", font=body(31), fill=INK)
            d.text((130, y0 + 202), "性别   男        民族   汉", font=body(28), fill=INK)
            d.text((130, y0 + 264), "出生   1984 年 06 月 12 日", font=body(28), fill=INK)
            d.text((130, y0 + 326), "住址   北京市朝阳区建国门外大街甲 4 号", font=body(26), fill=INK)
            d.text((130, y0 + 388), "公民身份号码", font=body(26), fill=MUTED)
            d.text((130, y0 + 430), "110105  19840612  881X", font=mono(32), fill=INK)
            d.rounded_rectangle((W - 400, y0 + 170, W - 150, y0 + 450), radius=12,
                                fill=(226, 230, 236), outline=(198, 200, 206), width=2)
            d.text((W - 275, y0 + 360), "照片", font=body(26), fill=(150, 154, 162), anchor="mm")
        else:
            d.text((130, y0 + 140), "签发机关", font=body(26), fill=MUTED)
            d.text((300, y0 + 140), "北京市公安局朝阳分局", font=body(28), fill=INK)
            d.text((130, y0 + 216), "有效期限", font=body(26), fill=MUTED)
            d.text((300, y0 + 216), "2010.08.19 — 2030.08.19", font=body(28), fill=INK)
            d.text((130, y0 + 300), "芯片信息（端侧加密存储，仅本机可见）", font=body(22), fill=MUTED)
            d.rectangle((130, y0 + 340, W - 130, y0 + 470), fill=(248, 248, 246), outline=(200, 202, 208), width=2)
            for i in range(8):
                d.text((160 + i * 118, y0 + 396), "HUKS", font=mono(20), fill=(170, 174, 182))

    card(120, True)
    card(720, False)
    d.text((W // 2, 1330), "证件扫描件 · 已由 HUKS 硬件密钥 AES-256-GCM 加密后存入保险箱", font=body(22), fill=MUTED, anchor="ma")
    d.text((W // 2, 1380), "仅供本人办理业务使用，禁止外传", font=body(22), fill=RED, anchor="ma")
    return img


def passport() -> Image.Image:
    img = paper(41)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((80, 100, W - 80, H - 240), radius=20, fill=(249, 247, 241), outline=(200, 202, 208), width=3)
    d.text((120, 140), "中华人民共和国", font=title(38), fill=(120, 40, 40))
    d.text((120, 196), "PASSPORT  /  护照", font=title(30), fill=(120, 40, 40))
    d.text((W - 330, 150), "P", font=title(72), fill=(120, 40, 40))
    d.text((W - 330, 236), "CHN", font=mono(24), fill=(120, 40, 40))
    d.rounded_rectangle((700, 300, 1080, 780), radius=8, fill=(226, 230, 236), outline=(198, 200, 206), width=2)
    d.text((890, 540), "PHOTO", font=body(26), fill=(150, 154, 162), anchor="mm")
    y = 320
    for label, value in [("Name / 姓名", "CHEN MINGYUAN"),
                         ("Type / 类型", "P"),
                         ("Country Code / 国家码", "CHN"),
                         ("Passport No. / 护照号", "EJ829****"),
                         ("Sex / 性别", "M"),
                         ("Date of birth / 出生日期", "12 JUN 1984"),
                         ("Date of issue / 签发日期", "27 DEC 2016"),
                         ("Date of expiry / 有效期至", "26 DEC 2026"),
                         ("Authority / 签发机关", "BEIJING")]:
        d.text((140, y), label, font=body(22), fill=MUTED)
        d.text((430, y), value, font=mono(24) if any(c.isascii() for c in value) else body(24), fill=INK)
        y += 52
    d.line((120, H - 360, W - 120, H - 360), fill=LINE, width=2)
    d.text((140, H - 340), "P<CHNCHEN<<MINGYUAN<<<<<<<<<<<<<<<<<<<<<<<<<<", font=mono(18), fill=INK)
    d.text((140, H - 312), "EJ8290008CHN8406125M2612260<<<<<<<<<<<<<<<<<<<<02", font=mono(18), fill=INK)
    seal(img, W - 300, H - 300, 100, "中华人民共和国出入境管理局", "出入境专用章")
    d.text((120, H - 180), "本页为电子普通护照资料页扫描件 · 剩余有效期 28 天", font=body(22), fill=MUTED)
    return img


def travel_table() -> Image.Image:
    img = paper(51)
    d = ImageDraw.Draw(img)
    x, w = 70, W - 140
    d.text((W // 2, 90), "差旅费用明细表", font=title(46), fill=INK, anchor="ma")
    d.text((W // 2, 152), "2026 年 11 月 · 北京 → 上海", font=body(24), fill=MUTED, anchor="ma")
    d.line((x, 210, x + w, 210), fill=LINE, width=3)
    cols = [x, x + 120, x + 400, x + 560, x + 720, x + 900]
    headers = ["序号", "费用项目", "发生日期", "金额(元)", "发票张数", "备注"]
    y = 240
    for i, hd in enumerate(headers):
        d.text((cols[i], y), hd, font=body(24), fill=MUTED)
    y += 46
    d.line((x, y, x + w, y), fill=INK, width=2)
    rows = [
        ("1", "交通 - 飞机", "2026-11-24", "1,420.00", "1", "CA1501 经济舱"),
        ("2", "住宿 - 酒店", "2026-11-26", "680.00", "1", "2 晚含早"),
        ("3", "餐饮 - 商务", "2026-11-25", "240.00", "1", "客户招待"),
        ("4", "交通 - 市内", "2026-11-27", "120.00", "1", "网约车"),
        ("5", "交通 - 高速", "2026-11-27", "25.00", "1", "重复票号，待核"),
        ("6", "办公 - 打印", "2026-11-25", "36.00", "1", "会议材料"),
    ]
    for row in rows:
        y += 16
        for i, v in enumerate(row):
            d.text((cols[i], y), v, font=mono(25) if i in (0, 3, 4) else body(25), fill=INK)
        y += 38
        d.line((x, y, x + w, y), fill=(220, 222, 228), width=2)
    y += 34
    d.text((x + 400, y), "合计", font=title(28), fill=INK)
    d.text((x + 560, y), "2,521.00", font=title(30), fill=INK)
    d.text((x + 720, y), "6", font=title(28), fill=INK)
    seal(img, W - 280, H - 300, 104, "净扫数字科技（北京）有限公司"[:10], "财务专用章")
    d.text((x, H - 120), "制表：陈明远    审核：王姐    日期：2026-11-28", font=body(22), fill=MUTED)
    return img


DOCS = [
    ("demo_invoice_hotel.jpg", invoice_hotel, -0.22),
    ("demo_invoice_flight.jpg", invoice_flight, 0.18),
    ("demo_invoice_meal.jpg", lambda: invoice_digital(
        "meal", "26312000009931040002", "2026年11月25日",
        "上海新荣记餐饮管理有限公司", "91110105MA01882911",
        "*餐饮服务*餐费", "240.00", 13), -0.30),
    ("demo_invoice_taxi.jpg", lambda: invoice_digital(
        "taxi", "26119000004120880003", "2026年11月27日",
        "滴滴出行科技有限公司", "91110105MA01882911",
        "*运输服务*客运服务费", "120.00", 14), 0.24),
    ("demo_invoice_toll.jpg", invoice_toll, -0.16),
    ("demo_invoice_power.jpg", lambda: invoice_digital(
        "power", "25112000003366120004", "2025年08月12日",
        "国网北京市电力公司", "91110105MA01882911",
        "*供电*电费", "186.40", 17), -0.20),
    ("demo_contract_lease.jpg", contract_lease, 0.12),
    ("demo_contract_consulting.jpg", contract_consulting, -0.14),
    ("demo_idcard.jpg", id_card, 0.08),
    ("demo_passport.jpg", passport, -0.10),
    ("demo_table_travel.jpg", travel_table, 0.20),
]


def main():
    os.makedirs(OUT, exist_ok=True)
    print("PureScan demo papers")
    total = 0
    for name, builder, rotate in DOCS:
        finish(builder(), name, rotate)
        total += os.path.getsize(os.path.join(OUT, name))
    print(f"done: {len(DOCS)} pages, {total // 1024} KB")


if __name__ == "__main__":
    main()
