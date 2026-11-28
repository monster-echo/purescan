#!/bin/bash
# 纯逻辑模块的宿主机单测：用 TypeScript 编译到 .test-out，再用 node 跑 tests/*.test.ts。
# 不依赖 DevEco / 模拟器，几秒钟出结果。用法：tests/run.sh
#
# 找 tsc 的顺序：
#   1) $TSC 环境变量（CI 直接指到 DevEco 自带的 typescript）；
#   2) DevEco Studio 自带：/Applications/DevEco-Studio.app/Contents/tools/ohpm/node_modules/typescript/lib/tsc.js
#   3) 本机 node_modules/typescript（npm i -D typescript 后）
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

NODE_BIN="${NODE:-$(command -v node || true)}"
if [ -z "$NODE_BIN" ]; then
  NODE_BIN="$HOME/.local/node/bin/node"
fi

if [ -n "${TSC:-}" ]; then
  TSC_PATH="$TSC"
elif [ -f /Applications/DevEco-Studio.app/Contents/tools/ohpm/node_modules/typescript/lib/tsc.js ]; then
  TSC_PATH=/Applications/DevEco-Studio.app/Contents/tools/ohpm/node_modules/typescript/lib/tsc.js
elif [ -f "$ROOT/node_modules/typescript/lib/tsc.js" ]; then
  TSC_PATH="$ROOT/node_modules/typescript/lib/tsc.js"
elif [ -f "$HOME/node_modules/typescript/lib/tsc.js" ]; then
  TSC_PATH="$HOME/node_modules/typescript/lib/tsc.js"
else
  TSC_PATH="$(ls -1 /tmp/*/node_modules/typescript/lib/tsc.js 2>/dev/null | head -1 || true)"
fi

if [ -z "${TSC_PATH:-}" ] || [ ! -f "$TSC_PATH" ]; then
  echo "❌ 找不到 tsc；请设置 TSC=/path/to/typescript/lib/tsc.js 或 npm i -D typescript" >&2
  exit 2
fi

rm -rf .test-out
"$NODE_BIN" "$TSC_PATH" -p tests/tsconfig.json
echo "== compiled =="
STATUS=0
for t in tests/*.test.ts; do
  name="$(basename "$t" .test.ts)"
  echo "--- $name ---"
  if ! "$NODE_BIN" ".test-out/tests/$name.test.js"; then STATUS=1; fi
done
rm -rf .test-out
if [ $STATUS -eq 0 ]; then echo "✅ all host tests passed"; else echo "❌ some host tests failed"; fi
exit $STATUS
