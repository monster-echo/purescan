#!/usr/bin/env python3
"""生成 PureScan 净扫的 UI 单色图标（fill 型 SVG，可用 Image.fillColor 着色）。

为什么全部用「填充」而不是「描边」：
  HarmonyOS Image 的 `fillColor` 只改 SVG 的 fill；描边路径不会被着色，
  所以 HDS 图标统一用 fill + fill-rule="evenodd" 的实心/镂空几何，
  这样明暗主题与语义色（品牌蓝 / 次要灰 / 警示红）都能直接 tint。

用法：python3 scripts/gen-ui-icons.py
产物：entry/src/main/resources/base/media/*.svg
"""
from __future__ import annotations

import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MEDIA = os.path.join(ROOT, "entry", "src", "main", "resources", "base", "media")

HEAD24 = '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none">\n'
HEAD16 = '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16" fill="none">\n'
HEAD48 = '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none">\n'
TAIL = '</svg>\n'


def svg(body: str, head: str = HEAD24) -> str:
    return head + body + TAIL


# ---------------------------------------------------------------- 基础导航类
def chevron_right() -> str:
    return svg('  <path d="M6 1.4L11.7 8L6 14.6L4.4 13.2L8.9 8L4.4 2.8L6 1.4Z" fill="#FFFFFF"/>\n', HEAD16)


def chevron_left() -> str:
    return svg('  <path d="M10 1.4L4.3 8L10 14.6L11.6 13.2L7.1 8L11.6 2.8L10 1.4Z" fill="#FFFFFF"/>\n', HEAD16)


def camera_scan() -> str:
    """扫描主入口：四角取景框 + 中心光圈。"""
    body = (
        '  <path d="M3.2 3.2H9.2V5.2H5.2V9.2H3.2V3.2Z" fill="#FFFFFF"/>\n'
        '  <path d="M14.8 3.2H20.8V9.2H18.8V5.2H14.8V3.2Z" fill="#FFFFFF"/>\n'
        '  <path d="M3.2 14.8H5.2V18.8H9.2V20.8H3.2V14.8Z" fill="#FFFFFF"/>\n'
        '  <path d="M18.8 14.8H20.8V20.8H14.8V18.8H18.8V14.8Z" fill="#FFFFFF"/>\n'
        '  <path fill-rule="evenodd" clip-rule="evenodd" '
        'd="M12 6.9a5.1 5.1 0 1 0 0 10.2 5.1 5.1 0 0 0 0-10.2Zm0 2.2a2.9 2.9 0 1 1 0 5.8 2.9 2.9 0 0 1 0-5.8Z" '
        'fill="#FFFFFF"/>\n'
    )
    return svg(body)


# ---------------------------------------------------------------- 底部 Tab
def tab_library() -> str:
    body = (
        '  <path fill-rule="evenodd" clip-rule="evenodd" '
        'd="M8 2.6h5.6L18.4 7.4V19a2.2 2.2 0 0 1-2.2 2.2H8A2.2 2.2 0 0 1 5.8 19V4.8A2.2 2.2 0 0 1 8 2.6Z'
        'M9 8.2v1.8h5.4V8.2H9Zm0 3.9v1.8h5.4v-1.8H9Zm0 3.9v1.8h3.4v-1.8H9Z" '
        'fill="#FFFFFF"/>\n'
        '  <path d="M14.6 2.8v4.2h4.1L14.6 2.8Z" fill="#FFFFFF" fill-opacity="0.5"/>\n'
    )
    return svg(body)


def tab_expense() -> str:
    body = (
        '  <path fill-rule="evenodd" clip-rule="evenodd" '
        'd="M6.4 2.4h11.2c.7 0 1.2.5 1.2 1.2v17.9l-3.1-2-2.3 2-2.4-2-2.2 2-3.1 2V3.6c0-.7.5-1.2 1.2-1.2Z'
        'M8.6 7.2v1.8h6.8V7.2H8.6Zm0 3.9v1.8h6.8v-1.8H8.6Zm0 3.9v1.8h4.2v-1.8H8.6Z" '
        'fill="#FFFFFF"/>\n'
    )
    return svg(body)


def tab_settings() -> str:
    """齿轮：外圈 8 齿 + 中心镂空。"""
    body = (
        '  <path fill-rule="evenodd" clip-rule="evenodd" '
        'd="M10.5 2h3l.5 2.4c.6.2 1.2.5 1.7.9l2.3-.9 2.1 2.1-.9 2.3c.4.5.7 1.1.9 1.7l2.4.5v3l-2.4.5c-.2.6-.5 1.2-.9 1.7l.9 2.3-2.1 2.1-2.3-.9c-.5.4-1.1.7-1.7.9l-.5 2.4h-3l-.5-2.4c-.6-.2-1.2-.5-1.7-.9l-2.3.9-2.1-2.1.9-2.3c-.4-.5-.7-1.1-.9-1.7L2 13.5v-3l2.4-.5c.2-.6.5-1.2.9-1.7l-.9-2.3 2.1-2.1 2.3.9c.5-.4 1.1-.7 1.7-.9L10.5 2Z'
        'M12 8.6a3.4 3.4 0 1 0 0 6.8 3.4 3.4 0 0 0 0-6.8Z" '
        'fill="#FFFFFF"/>\n'
    )
    return svg(body)


# ---------------------------------------------------------------- 文档分类 lead 图标
def cat_invoice() -> str:
    body = (
        '  <path fill-rule="evenodd" clip-rule="evenodd" '
        'd="M5.6 3.2h12.8c.5 0 .9.4.9.9v16.1l-2.5-1.7-1.9 1.7-1.9-1.7-1.9 1.7-1.9-1.7-1.9 1.7-1.9-1.7V4.1c0-.5.4-.9.9-.9Z'
        'M8.2 8v1.6h7.6V8H8.2Zm0 3.4v1.6h7.6v-1.6H8.2Zm0 3.4V16h4.6v-1.2H8.2Z" '
        'fill="#FFFFFF"/>\n'
    )
    return svg(body)


def cat_contract() -> str:
    body = (
        '  <path fill-rule="evenodd" clip-rule="evenodd" '
        'd="M7.2 2.4h6.4L19 7.8v13.1c0 .7-.5 1.2-1.2 1.2H7.2c-.7 0-1.2-.5-1.2-1.2V3.6c0-.7.5-1.2 1.2-1.2Z'
        'M8.8 8.9v1.6h5.2V8.9H8.8Zm0 3.4v1.6h6.4v-1.6H8.8Zm0 3.4v1.6h6.4v-1.6H8.8Z" '
        'fill="#FFFFFF"/>\n'
        '  <path d="M13.2 2.6v5.2h5.2L13.2 2.6Z" fill="#FFFFFF" fill-opacity="0.55"/>\n'
    )
    return svg(body)


def cat_vault() -> str:
    body = (
        '  <path fill-rule="evenodd" clip-rule="evenodd" '
        'd="M4 5.4h16c.9 0 1.6.7 1.6 1.6v10c0 .9-.7 1.6-1.6 1.6H4c-.9 0-1.6-.7-1.6-1.6v-10c0-.9.7-1.6 1.6-1.6Z'
        'M6.8 9a1.9 1.9 0 1 0 0 3.8 1.9 1.9 0 0 0 0-3.8Zm4.2 1v1.8h6.8V10H11Zm0 3.4v1.8h5.2v-1.8H11Z" '
        'fill="#FFFFFF"/>\n'
    )
    return svg(body)


def cat_receipt() -> str:
    body = (
        '  <path fill-rule="evenodd" clip-rule="evenodd" '
        'd="M3.4 11.2 5.6 9h12.8l2.2 2.2v2.2l-2.2 2.2H5.6l-2.2-2.2v-2.2Z'
        'M7.4 10.6v1.6h6V10.6h-6Zm0 2.8v1.4h4.2v-1.4H7.4Z" '
        'fill="#FFFFFF"/>\n'
        '  <path d="M3.4 11.2 5.6 9H3.4v2.2ZM20.6 11.2 18.4 9h2.2v2.2Z" fill="#FFFFFF" fill-opacity="0"/>\n'
    )
    return svg(body)


def cat_table() -> str:
    body = (
        '  <path fill-rule="evenodd" clip-rule="evenodd" '
        'd="M4.4 3.6h15.2c.7 0 1.2.5 1.2 1.2v14.4c0 .7-.5 1.2-1.2 1.2H4.4c-.7 0-1.2-.5-1.2-1.2V4.8c0-.7.5-1.2 1.2-1.2Z'
        'M5 8.4v1.6h14V8.4H5Zm0 3.6v1.6h14v-1.6H5Zm0 3.6v1.6h14v-1.6H5Z" '
        'fill="#FFFFFF"/>\n'
    )
    return svg(body)


def cat_other() -> str:
    return cat_contract()


# ---------------------------------------------------------------- 工具页
def tool_idcard() -> str:
    body = (
        '  <path fill-rule="evenodd" clip-rule="evenodd" '
        'd="M6.2 3.6h11.6c1 0 1.8.8 1.8 1.8v13.2c0 1-.8 1.8-1.8 1.8H6.2c-1 0-1.8-.8-1.8-1.8V5.4c0-1 .8-1.8 1.8-1.8Z'
        'M12 8.2a2.3 2.3 0 1 0 0 4.6 2.3 2.3 0 0 0 0-4.6Zm-4.4 8.4h8.8a4.2 4.2 0 0 0-8.8 0Z" '
        'fill="#FFFFFF"/>\n'
        '  <path d="M17.6 2.2v3.2h3.2L17.6 2.2Z" fill="#FFFFFF" fill-opacity="0.5"/>\n'
    )
    return svg(body)


def tool_import() -> str:
    body = (
        '  <path d="M11.1 2.8h1.8v9.4l3.1-3.1 1.3 1.3-5.3 5.3-5.3-5.3 1.3-1.3 3.1 3.1V2.8Z" fill="#FFFFFF"/>\n'
        '  <path d="M4 16.2h16v3.2c0 .6-.5 1.1-1.1 1.1H5.1c-.6 0-1.1-.5-1.1-1.1v-3.2Z" fill="#FFFFFF"/>\n'
    )
    return svg(body)


def tool_merge() -> str:
    body = (
        '  <path fill-rule="evenodd" clip-rule="evenodd" '
        'd="M3.4 3.2h6.2l4.4 4.4v11.5c0 .7-.5 1.2-1.2 1.2H3.4c-.7 0-1.2-.5-1.2-1.2V4.4c0-.7.5-1.2 1.2-1.2Z'
        'M4.8 8.6v1.5h5V8.6h-5Zm0 3.1v1.5h5v-1.5h-5Z" fill="#FFFFFF"/>\n'
        '  <path d="M14.2 2.4h6.4c.7 0 1.2.5 1.2 1.2v15.2c0 .7-.5 1.2-1.2 1.2h-6.4V2.4Z" fill="#FFFFFF" fill-opacity="0.55"/>\n'
    )
    return svg(body)


def tool_compress() -> str:
    body = (
        '  <path d="M9 2.8 12 5.8 15 2.8l1.3 1.3L12 8.4 7.7 4.1 9 2.8Z" fill="#FFFFFF"/>\n'
        '  <path d="M9 21.2 12 18.2 15 21.2l1.3-1.3L12 15.6l-4.3 4.3L9 21.2Z" fill="#FFFFFF"/>\n'
        '  <path d="M3.4 10.2h17.2v3.6H3.4v-3.6Z" fill="#FFFFFF"/>\n'
        '  <path d="M20.6 3.4h-4v1.6h2.4v2.4h1.6v-4ZM7.4 16.6H5v-2.4H3.4v4h4v-1.6ZM20.6 16.6h-1.6v2.4h-2.4v1.6h4v-4Z" fill="#FFFFFF" fill-opacity="0.55"/>\n'
    )
    return svg(body)


# ---------------------------------------------------------------- 隐私 / 空状态 / 品牌
def shield_offline() -> str:
    body = (
        '  <path fill-rule="evenodd" clip-rule="evenodd" '
        'd="M12 2.2 4.6 5.1v6.1c0 4.7 3.1 8.9 7.4 10.6 4.3-1.7 7.4-5.9 7.4-10.6V5.1L12 2.2Z'
        'M8.4 9.2h7.2v7.1H8.4V9.2Zm3.6 1.5c-1 0-1.8.8-1.8 1.8s.8 1.8 1.8 1.8 1.8-.8 1.8-1.8-.8-1.8-1.8-1.8Z" '
        'fill="#FFFFFF"/>\n'
    )
    return svg(body)


def empty_scan() -> str:
    body = (
        '  <path d="M6.4 6.4H14V4H6.4A2.4 2.4 0 0 0 4 6.4V14h2.4V6.4Z" fill="#FFFFFF" fill-opacity="0.75"/>\n'
        '  <path d="M17.6 6.4H10V4h7.6A2.4 2.4 0 0 1 20 6.4V14h-2.4V6.4Z" fill="#FFFFFF" fill-opacity="0.75"/>\n'
        '  <path d="M6.4 17.6H14V20H6.4A2.4 2.4 0 0 1 4 17.6V10h2.4v7.6Z" fill="#FFFFFF" fill-opacity="0.75"/>\n'
        '  <path d="M17.6 17.6H10V20h7.6a2.4 2.4 0 0 0 2.4-2.4V10h-2.4v7.6Z" fill="#FFFFFF" fill-opacity="0.75"/>\n'
        '  <path fill-rule="evenodd" clip-rule="evenodd" d="M12 8.4a3.6 3.6 0 1 0 0 7.2 3.6 3.6 0 0 0 0-7.2Zm0 1.7a1.9 1.9 0 1 1 0 3.8 1.9 1.9 0 0 1 0-3.8Z" fill="#FFFFFF"/>\n'
    )
    return svg(body, HEAD48)


def brand() -> str:
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none">\n'
        '  <defs>\n'
        '    <linearGradient id="brand" x1="6" y1="4" x2="44" y2="46" gradientUnits="userSpaceOnUse">\n'
        '      <stop offset="0" stop-color="#2E7BFF"/>\n'
        '      <stop offset="1" stop-color="#0848CC"/>\n'
        '    </linearGradient>\n'
        '  </defs>\n'
        '  <rect width="48" height="48" rx="12" fill="url(#brand)"/>\n'
        '  <path d="M12 12h7v2.6h-4.4V19H12v-7Z" fill="#FFFFFF"/>\n'
        '  <path d="M29 12h7v7h-2.6v-4.4H29V12Z" fill="#FFFFFF"/>\n'
        '  <path d="M12 29h2.6v4.4H19V36h-7v-7Z" fill="#FFFFFF"/>\n'
        '  <path d="M33.4 29H36v7h-7v-2.6h4.4V29Z" fill="#FFFFFF"/>\n'
        '  <path d="M18.8 22.8h10.4v2.4H18.8v-2.4Z" fill="#FFFFFF"/>\n'
        '</svg>\n'
    )


ICONS = {
    "ic_chevron_right.svg": chevron_right,
    "ic_chevron_left.svg": chevron_left,
    "ic_camera_scan.svg": camera_scan,
    "ic_tab_library.svg": tab_library,
    "ic_tab_expense.svg": tab_expense,
    "ic_tab_settings.svg": tab_settings,
    "ic_cat_invoice.svg": cat_invoice,
    "ic_cat_contract.svg": cat_contract,
    "ic_cat_vault.svg": cat_vault,
    "ic_cat_receipt.svg": cat_receipt,
    "ic_cat_table.svg": cat_table,
    "ic_cat_other.svg": cat_other,
    "ic_tool_idcard.svg": tool_idcard,
    "ic_tool_import.svg": tool_import,
    "ic_tool_merge.svg": tool_merge,
    "ic_tool_compress.svg": tool_compress,
    "ic_shield_offline.svg": shield_offline,
    "ic_empty_scan.svg": empty_scan,
}


def main():
    os.makedirs(MEDIA, exist_ok=True)
    for name, fn in ICONS.items():
        path = os.path.join(MEDIA, name)
        with open(path, "w", encoding="utf-8") as f:
            f.write(fn())
        print(f"  ✓ {os.path.relpath(path, ROOT)}")
    print(f"done: {len(ICONS)} icons（品牌标由 gen-icons.py 生成为 PNG）")


if __name__ == "__main__":
    main()
