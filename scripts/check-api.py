#!/usr/bin/env python3
"""PureScan 共享 API 一致性检查。

静态检查器（check-project.py）只能验证 import 路径，验证不了「成员是否存在」。
这里用轻量正则从 services/*.ets 提取公开成员，再对照页面里 `store.xxx` / `files.xxx` /
`PdfExportService.xxx` 等调用点，提前抓出改名或笔误导致的编译错误。

用近似解析而非 AST：只查「对象名.成员」形式，允许漏报，尽量避免误报。
"""
from __future__ import annotations

import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ETS = os.path.join(ROOT, "entry", "src", "main", "ets")

errors: list[str] = []


def read(path: str) -> str:
    return open(path, encoding="utf-8").read()


def class_body(text: str, class_name: str) -> str:
    """取 `export class Xxx {` 到下一个顶层 `}`（用括号配平近似）。"""
    start = text.find(f"class {class_name}")
    if start < 0:
        return ""
    start = text.find("{", start)
    depth = 0
    for i in range(start, len(text)):
        if text[i] == "{":
            depth += 1
        elif text[i] == "}":
            depth -= 1
            if depth == 0:
                return text[start:i]
    return text[start:]


def members_of(path: str, class_name: str, extra: list[str] | None = None) -> set[str]:
    text = class_body(read(path), class_name)
    names: set[str] = set(extra or [])
    # 方法：两个空格缩进 + 可选 static/async/private/public + 名字(
    for m in re.finditer(r"^\s{2}(?:public\s+|private\s+|protected\s+|static\s+|async\s+|readonly\s+)*([A-Za-z_]\w*)\s*\(", text, re.M):
        names.add(m.group(1))
    # 字段（含 @Trace/@Local 装饰的下一行）
    for m in re.finditer(r"^\s{2}(?:@\w+\s+)?(?:public\s+|private\s+|protected\s+|static\s+|readonly\s+)*([A-Za-z_]\w*)\s*[:=]", text, re.M):
        names.add(m.group(1))
    return names


def walk(pattern: str = "**/*.ets") -> list[str]:
    out = []
    for base, _dirs, files in os.walk(ETS):
        for name in files:
            if name.endswith(".ets"):
                out.append(os.path.join(base, name))
    return sorted(out)


def check_object_calls(files: list[str], obj_patterns: list[str], known: set[str], label: str,
    allow: set[str] | None = None) -> None:
    allow_set = allow or set()
    for path in files:
        text = read(path)
        for pattern in obj_patterns:
            for m in re.finditer(pattern, text):
                member = m.group(1)
                if member in known or member in allow_set:
                    continue
                line = text[:m.start()].count("\n") + 1
                errors.append(f"{os.path.relpath(path, ROOT)}:{line}: {label}.{member} 不存在")


def main() -> int:
    services = os.path.join(ETS, "services")
    app_store = members_of(os.path.join(services, "AppStore.ets"), "AppStore",
        extra=["repo", "files", "getInstance", "init"])
    file_store = members_of(os.path.join(services, "FileStore.ets"), "FileStore")
    pdf_export = members_of(os.path.join(services, "PdfExportService.ets"), "PdfExportService")
    share = members_of(os.path.join(services, "ShareService.ets"), "ShareService")
    reminder = members_of(os.path.join(services, "ReminderService.ets"), "ReminderService")
    iap = members_of(os.path.join(services, "IapService.ets"), "IapService")
    pdf_import = members_of(os.path.join(services, "PdfImportService.ets"), "PdfImportService")
    vault = members_of(os.path.join(services, "VaultService.ets"), "VaultService")
    perm = members_of(os.path.join(services, "PermissionGuard.ets"), "PermissionGuard")
    cards = members_of(os.path.join(services, "HomeCards.ets"), "HomeCards")
    demo = members_of(os.path.join(services, "DemoSeeder.ets"), "DemoSeeder")
    backup = members_of(os.path.join(services, "BackupService.ets"), "BackupService")

    files = walk()
    # 只查 `this.store.xxx` / `this.store.files.xxx`：
    # 服务层里局部变量也叫 store / files（RDB、preferences 句柄），裸 store. 会误报。
    check_object_calls(files, [r"this\.store\.files\.([A-Za-z_]\w*)"], file_store, "FileStore")
    check_object_calls(files, [r"this\.store\.([A-Za-z_]\w*)"], app_store, "AppStore")
    check_object_calls(files, [r"\bPdfExportService\.([A-Za-z_]\w*)"], pdf_export, "PdfExportService")
    check_object_calls(files, [r"\bShareService\.([A-Za-z_]\w*)"], share, "ShareService")
    check_object_calls(files, [r"\bReminderService\.([A-Za-z_]\w*)"], reminder, "ReminderService")
    check_object_calls(files, [r"\bIapService\.([A-Za-z_]\w*)"], iap, "IapService")
    check_object_calls(files, [r"\bPdfImportService\.([A-Za-z_]\w*)"], pdf_import, "PdfImportService")
    check_object_calls(files, [r"\bVaultService\.([A-Za-z_]\w*)"], vault, "VaultService")
    check_object_calls(files, [r"\bPermissionGuard\.([A-Za-z_]\w*)"], perm, "PermissionGuard")
    check_object_calls(files, [r"\bHomeCards\.([A-Za-z_]\w*)"], cards, "HomeCards")
    check_object_calls(files, [r"\bDemoSeeder\.([A-Za-z_]\w*)"], demo, "DemoSeeder")
    check_object_calls(files, [r"\bBackupService\.([A-Za-z_]\w*)"], backup, "BackupService")

    print(f"检查 {len(files)} 个 .ets 文件的共享 API 调用")
    if errors:
        print(f"\n❌ {len(errors)} 个疑似成员不存在：")
        for error in errors:
            print(f"  ✗ {error}")
        return 1
    print("\n✅ 共享 API 一致：store / files / services 的调用点全部命中定义")
    return 0


if __name__ == "__main__":
    sys.exit(main())
