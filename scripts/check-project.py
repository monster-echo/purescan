#!/usr/bin/env python3
"""PureScan 工程静态验收：在无法调用 DevEco 编译的机器上，把「一定会挂构建」的问题先抓出来。

检查项：
  1. main_pages 里注册的每个路由页都存在，且 @Entry 页面都被注册；
  2. module.json5 / form_config / shortcuts 引用的 $string/$color/$media/$profile 资源真实存在；
  3. .ets/.ts 里 `$r('app.color.xxx')` / `$r('app.media.xxx')` 引用的资源名存在；
  4. 相对路径 import 全部能解析到 .ets / .ts 文件；
  5. 每个源码文件括号配平（忽略字符串与注释），且没有 TODO / 占位实现残留；
  6. sys.symbol 只使用已验证可用的名字（白名单在 scripts/sys_symbols.txt）。

用法：python3 scripts/check-project.py     退出码 0 = PASS
"""
from __future__ import annotations

import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ENTRY = os.path.join(ROOT, "entry")
ETS = os.path.join(ENTRY, "src", "main", "ets")
RES = os.path.join(ENTRY, "src", "main", "resources")
APP_RES = os.path.join(ROOT, "AppScope", "resources")

errors: list[str] = []
warnings: list[str] = []


def rel(path: str) -> str:
    return os.path.relpath(path, ROOT)


def load_json5(path: str) -> dict:
    """极简 json5：去掉 // 注释后再 json.loads（工程里的 json5 只有注释这一种扩展）。"""
    text = open(path, encoding="utf-8").read()
    lines = []
    for line in text.splitlines():
        if line.strip().startswith("//"):
            continue
        lines.append(re.sub(r"//.*$", "", line))
    return json.loads("\n".join(lines))


def walk_source() -> list[str]:
    out = []
    for base, _dirs, files in os.walk(ETS):
        for name in files:
            if name.endswith(".ets") or name.endswith(".ts"):
                out.append(os.path.join(base, name))
    return sorted(out)


# ---------------------------------------------------------------- 资源索引
def media_names() -> set[str]:
    names: set[str] = set()
    for base_dir in (os.path.join(RES, "base", "media"), os.path.join(APP_RES, "base", "media")):
        if not os.path.isdir(base_dir):
            continue
        for name in os.listdir(base_dir):
            names.add(os.path.splitext(name)[0])
    return names


def element_names(kind: str) -> set[str]:
    names: set[str] = set()
    path = os.path.join(RES, "base", "element", f"{kind}.json")
    if not os.path.isfile(path):
        return names
    data = json.load(open(path, encoding="utf-8"))
    for item in data.get(kind, []):
        names.add(item["name"])
    return names


def profile_names() -> set[str]:
    names: set[str] = set()
    base = os.path.join(RES, "base", "profile")
    if os.path.isdir(base):
        for name in os.listdir(base):
            names.add(os.path.splitext(name)[0])
    return names


# ---------------------------------------------------------------- 1. 路由
def check_routes() -> None:
    pages_path = os.path.join(RES, "base", "profile", "main_pages.json")
    pages = json.load(open(pages_path, encoding="utf-8"))["src"]
    entry_pages: set[str] = set()
    for path in walk_source():
        text = open(path, encoding="utf-8").read()
        if re.search(r"@Entry\b", text) and path.split("/ets/")[-1].startswith("pages/"):
            route = "pages/" + os.path.splitext(path.split("/pages/")[-1])[0]
            entry_pages.add(route)
    for route in pages:
        if not os.path.isfile(os.path.join(ETS, route + ".ets")):
            errors.append(f"main_pages 注册了不存在的页面: {route}")
    for route in sorted(entry_pages):
        if route not in pages:
            warnings.append(f"页面有 @Entry 但未在 main_pages 注册: {route}")


# ---------------------------------------------------------------- 2. 配置引用
def check_config_refs() -> None:
    strings = element_names("string")
    colors = element_names("color")
    media = media_names()
    profiles = profile_names()

    def check_ref(ref: str, where: str) -> None:
        if not ref.startswith("$"):
            return
        m = re.match(r"\$(\w+):(\w+)$", ref)
        if not m:
            return
        kind, name = m.group(1), m.group(2)
        if kind == "string" and name not in strings:
            errors.append(f"{where}: 字符串资源不存在 $string:{name}")
        if kind == "color" and name not in colors:
            errors.append(f"{where}: 颜色资源不存在 $color:{name}")
        if kind == "media" and name not in media:
            errors.append(f"{where}: 图片资源不存在 $media:{name}")
        if kind == "profile" and name not in profiles:
            errors.append(f"{where}: profile 资源不存在 $profile:{name}")

    module = load_json5(os.path.join(ENTRY, "src", "main", "module.json5"))
    for ability in module["module"].get("abilities", []):
        for key in ("icon", "label", "startWindowIcon", "startWindowBackground", "description"):
            if key in ability:
                check_ref(ability[key], "module.json5 abilities")
    for ext in module["module"].get("extensionAbilities", []):
        for key in ("icon", "label", "description"):
            if key in ext:
                check_ref(ext[key], "module.json5 extensionAbilities")
        for meta in ext.get("metadata", []):
            check_ref(meta.get("resource", ""), "module.json5 metadata")
    for perm in module["module"].get("requestPermissions", []):
        if perm.get("reason"):
            check_ref(perm["reason"], "module.json5 requestPermissions")
    for meta in module["module"].get("abilities", [{}])[0].get("metadata", []):
        check_ref(meta.get("resource", ""), "module.json5 shortcuts")

    form = json.load(open(os.path.join(RES, "base", "profile", "form_config.json"), encoding="utf-8"))
    for item in form["forms"]:
        for key in ("displayName", "description"):
            check_ref(item[key], "form_config")
        src = item["src"].replace("./", "")
        main_dir = os.path.join(ENTRY, "src", "main")
        if not os.path.isfile(os.path.join(main_dir, os.path.splitext(src)[0] + ".ets")):
            errors.append(f"form_config 引用的卡片页不存在: {src}")

    shortcuts_path = os.path.join(RES, "base", "profile", "shortcuts_config.json")
    if os.path.isfile(shortcuts_path):
        shortcuts = json.load(open(shortcuts_path, encoding="utf-8"))
        for item in shortcuts.get("shortcuts", []):
            check_ref(item.get("label", ""), "shortcuts_config")
            check_ref(item.get("icon", ""), "shortcuts_config")

    app = json.load(open(os.path.join(ROOT, "AppScope", "app.json5"), encoding="utf-8"))
    app_scope_strings = set()
    app_string_path = os.path.join(APP_RES, "base", "element", "string.json")
    if os.path.isfile(app_string_path):
        for item in json.load(open(app_string_path, encoding="utf-8"))["string"]:
            app_scope_strings.add(item["name"])
    if app["app"]["label"].startswith("$string:"):
        name = app["app"]["label"].split(":")[1]
        if name not in app_scope_strings:
            errors.append(f"AppScope app.json5: 字符串资源不存在 $string:{name}")
    check_ref(app["app"].get("icon", ""), "AppScope app.json5")


# ---------------------------------------------------------------- 3. $r 引用
def check_source_refs() -> None:
    colors = element_names("color")
    dark_colors_path = os.path.join(RES, "dark", "element", "color.json")
    dark_colors = set()
    if os.path.isfile(dark_colors_path):
        for item in json.load(open(dark_colors_path, encoding="utf-8"))["color"]:
            dark_colors.add(item["name"])
    media = media_names()
    sys_symbols = load_sys_symbols()

    for path in walk_source():
        text = open(path, encoding="utf-8").read()
        for m in re.finditer(r"\$r\('app\.color\.([A-Za-z0-9_]+)'\)", text):
            name = m.group(1)
            if name not in colors:
                errors.append(f"{rel(path)}: 颜色资源不存在 {name}")
            elif dark_colors and name not in dark_colors:
                warnings.append(f"{rel(path)}: 颜色 {name} 在 dark 模式未覆盖")
        for m in re.finditer(r"\$r\('app\.media\.([A-Za-z0-9_]+)'\)", text):
            name = m.group(1)
            if name not in media:
                errors.append(f"{rel(path)}: 图片资源不存在 {name}")
        for m in re.finditer(r"\$r\('sys\.symbol\.([A-Za-z0-9_]+)'\)", text):
            name = m.group(1)
            if sys_symbols and name not in sys_symbols:
                warnings.append(f"{rel(path)}: sys.symbol.{name} 不在已验证白名单中")


def load_sys_symbols() -> set[str]:
    path = os.path.join(ROOT, "scripts", "sys_symbols.txt")
    if not os.path.isfile(path):
        return set()
    names = set()
    for line in open(path, encoding="utf-8"):
        line = line.strip()
        if line and not line.startswith("#"):
            names.add(line)
    return names


# ---------------------------------------------------------------- 4. import
def resolve_import(from_path: str, spec: str) -> bool:
    base = os.path.dirname(from_path)
    target = os.path.normpath(os.path.join(base, spec))
    for ext in (".ets", ".ts", ".d.ts"):
        if os.path.isfile(target + ext):
            return True
    if os.path.isdir(target):
        for ext in (".ets", ".ts"):
            if os.path.isfile(os.path.join(target, "index" + ext)):
                return True
    return False


def check_imports() -> None:
    for path in walk_source():
        text = open(path, encoding="utf-8").read()
        for m in re.finditer(r"from\s+'(\.[^']+)'", text):
            spec = m.group(1)
            if not resolve_import(path, spec):
                errors.append(f"{rel(path)}: import 无法解析 {spec}")


# ---------------------------------------------------------------- 5. 括号 / 占位
def strip_strings_comments(text: str) -> str:
    """去掉注释、字符串与正则字面量的内容，只保留括号骨架。

    正则字面量必须单独识别：`/[",\n]/` 里的引号如果当成字符串开头，会把后面的代码全吞掉。
    """
    out = []
    i = 0
    n = len(text)
    in_line_comment = False
    in_block_comment = False
    quote = ""
    in_regex = False
    regex_class = False
    prev_significant = ""
    while i < n:
        ch = text[i]
        nxt = text[i + 1] if i + 1 < n else ""
        if in_line_comment:
            if ch == "\n":
                in_line_comment = False
                out.append(ch)
            i += 1
            continue
        if in_block_comment:
            if ch == "*" and nxt == "/":
                in_block_comment = False
                i += 2
                continue
            i += 1
            continue
        if quote:
            if ch == "\\":
                i += 2
                continue
            if ch == quote:
                quote = ""
            i += 1
            continue
        if in_regex:
            if ch == "\\":
                i += 2
                continue
            if ch == "[":
                regex_class = True
            elif ch == "]":
                regex_class = False
            elif ch == "/" and not regex_class:
                in_regex = False
                prev_significant = "/"
            i += 1
            continue
        if ch == "/" and nxt == "/":
            in_line_comment = True
            i += 2
            continue
        if ch == "/" and nxt == "*":
            in_block_comment = True
            i += 2
            continue
        if ch in ("'", '"', "`"):
            quote = ch
            i += 1
            continue
        # 正则字面量起点：前一个有效字符不是标识符/右括号/数字
        if ch == "/" and (prev_significant == "" or prev_significant in "=(,:[!&|?{};~+-*%<>"):
            in_regex = True
            regex_class = False
            i += 1
            continue
        if not ch.isspace():
            prev_significant = ch
        out.append(ch)
        i += 1
    return "".join(out)


def check_brackets() -> None:
    pairs = {"(": ")", "[": "]", "{": "}"}
    for path in walk_source():
        text = strip_strings_comments(open(path, encoding="utf-8").read())
        stack: list[str] = []
        line = 1
        ok = True
        for ch in text:
            if ch == "\n":
                line += 1
            elif ch in pairs:
                stack.append(ch)
            elif ch in pairs.values():
                if not stack:
                    errors.append(f"{rel(path)}:{line}: 多余的闭合符号 {ch}")
                    ok = False
                    break
                open_ch = stack.pop()
                if pairs[open_ch] != ch:
                    errors.append(f"{rel(path)}:{line}: 括号不匹配 {open_ch} vs {ch}")
                    ok = False
                    break
        if ok and stack:
            errors.append(f"{rel(path)}: 括号未闭合 {''.join(stack[:5])}")


def check_placeholders() -> None:
    for path in walk_source():
        text = open(path, encoding="utf-8").read()
        for marker in ("TODO", "占位实现", "FIXME"):
            if marker in text:
                errors.append(f"{rel(path)}: 残留 {marker}")


# ---------------------------------------------------------------- 6. ArkTS 语法红线
ARKTS_RULES: list[tuple[str, str]] = [
    (r"\btype\s+\w+\s*=\s*\{", "对象字面量不能用于类型声明（请改成 interface）"),
    (r"\b(?:let|const|private|public|readonly|@Param|@Local|@State|@Param)\s+\w+\s*:\s*\{",
     "对象字面量不能用作类型标注（请声明 interface）"),
    (r"\)\s*:\s*\{", "函数返回类型不能是对象字面量（请声明 interface）"),
    (r"\(\s*\w+\??\s*:\s*\{", "函数参数类型不能是对象字面量（请声明 interface）"),
    (r"\{\s*\.\.\.", "ArkTS 不支持对象展开运算符"),
    (r"\b(?:const|let)\s*[\[{]", "ArkTS 不支持解构变量声明"),
    (r"\bfor\s*\(\s*(?:const|let)\s*[\[{]", "ArkTS 不支持 for..of 解构"),
    (r":\s*any\b|\bas\s+any\b", "禁止使用 any 类型"),
    (r"\bawait\s+import\s*\(", "禁止动态 import"),
    (r"\bglobalThis\b", "ArkTS 不支持 globalThis"),
    (r"\b(?:const|let|private|public|readonly|static)\s+\w+\s*=\s*\{",
     "对象字面量缺少显式类型标注（请声明 interface 并写 `const x: T = {...}`）"),
    (r"\b(?:const|let|private|public|readonly|static)\s+\w+\s*=\s*\[\s*\{",
     "对象数组字面量缺少显式类型标注（请声明 interface）"),
    (r":\s*Function\b", "禁止使用 Function 类型"),
]


def check_arkts_rules() -> None:
    for path in walk_source():
        if not path.endswith(".ets"):
            continue
        text = open(path, encoding="utf-8").read()
        stripped = strip_strings_comments(text)
        for pattern, message in ARKTS_RULES:
            for m in re.finditer(pattern, stripped):
                line = stripped[:m.start()].count("\n") + 1
                errors.append(f"{rel(path)}:{line}: {message}")


# ---------------------------------------------------------------- 主流程
def main() -> int:
    if not os.path.isdir(ETS):
        print("❌ 找不到 entry/src/main/ets")
        return 2
    check_routes()
    check_config_refs()
    check_source_refs()
    check_imports()
    check_brackets()
    check_placeholders()
    check_arkts_rules()

    sources = walk_source()
    print(f"扫描源码 {len(sources)} 个文件")
    for warning in warnings:
        print(f"  ⚠ {warning}")
    if errors:
        print(f"\n❌ 发现 {len(errors)} 个问题：")
        for error in errors:
            print(f"  ✗ {error}")
        return 1
    print("\n✅ 结论：PASS（路由 / 资源 / import / 括号 / 占位 全部通过）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
