#!/bin/bash
# 一键复现全部离线验收：资源图标 + 演示扫描件 + 纯逻辑宿主单测 + 工程静态检查。
#
# 不依赖 DevEco SDK / 模拟器；在任意装了 Node 与 Python(Pillow) 的机器上可跑。
# 用法：scripts/verify.sh
set -euo pipefail
PROJ="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJ"

PY="${PY:-python3}"
if ! "$PY" -c "import PIL" >/dev/null 2>&1; then
  # 回退到本机已知带 Pillow 的 Python（例如 DSH 运行时 / Homebrew python）
  for CAND in python3.13 python3.12 python3.11 \
    "$HOME/.dsh/dsh-runtimes/dsh-primary-runtime/dependencies/python/bin/python3" \
    /opt/homebrew/bin/python3 /usr/local/bin/python3; do
    if command -v "$CAND" >/dev/null 2>&1 && "$CAND" -c "import PIL" >/dev/null 2>&1; then
      PY="$CAND"
      break
    fi
  done
fi
if ! "$PY" -c "import PIL" >/dev/null 2>&1; then
  echo "⚠ 跳过素材生成：$PY 没有 Pillow（可用 pip install pillow 后重跑）"
  SKIP_ASSETS=1
else
  SKIP_ASSETS=0
fi

if [ "$SKIP_ASSETS" = "0" ]; then
  echo "== 1/4 生成 UI 图标 =="
  "$PY" scripts/gen-ui-icons.py >/dev/null
  echo "== 2/4 生成应用图标 =="
  "$PY" scripts/gen-icons.py >/dev/null
  echo "== 3/4 生成演示扫描件 =="
  "$PY" scripts/gen-demo-papers.py >/dev/null
fi

echo "== 4/4 宿主单测 =="
# 让 tests/run.sh 自己按 DevEco → 项目 node_modules → /tmp 缓存 的顺序找 tsc
bash tests/run.sh

echo "== 静态工程检查 =="
"$PY" scripts/check-project.py
echo "== 共享 API 一致性 =="
"$PY" scripts/check-api.py

echo "✅ verify 完成"
