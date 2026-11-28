#!/bin/bash
# 命令行构建 PureScan（DevEco Studio 自带工具链，不依赖 IDE 打开工程）。
#
# 用法:
#   scripts/build.sh           构建 debug HAP（保留 hilog，装机验收用）
#   scripts/build.sh release   构建 release HAP（混淆关闭，签名由发布流程负责）
#   scripts/build.sh clean     清理后重新构建
#
# 产物: entry/build/default/outputs/default/entry-default-unsigned.hap
# 仓库 build-profile 不含 signingConfigs，未签名属正常；装机前需用 hap-sign-tool 签名
# （签名材料 *.p7b/*.p12 一律放在本地 .local/，绝不入库）。
set -euo pipefail

MODE="${1:-debug}"
PROJ="$(cd "$(dirname "$0")/.." && pwd)"

export DEVECO_SDK_HOME="${DEVECO_SDK_HOME:-/Applications/DevEco-Studio.app/Contents/sdk}"
export DEVECO_HOME="${DEVECO_HOME:-/Applications/DevEco-Studio.app/Contents}"
export NODE_HOME="$DEVECO_HOME/tools/node"
export PATH="$DEVECO_HOME/tools/node/bin:$DEVECO_HOME/tools/hvigor/bin:$DEVECO_HOME/tools/ohpm/bin:$PATH"

if [ ! -d "$DEVECO_HOME" ]; then
  echo "❌ 找不到 DevEco Studio: $DEVECO_HOME" >&2
  echo "   请安装 DevEco Studio，或通过 DEVECO_HOME 环境变量指定安装路径。" >&2
  exit 2
fi

cd "$PROJ"

case "$MODE" in
  clean)
    hvigorw clean --no-daemon
    exit 0
    ;;
  debug) BUILD_MODE="debug" ;;
  release) BUILD_MODE="release" ;;
  *)
    echo "用法: $0 [debug|release|clean]" >&2
    exit 2
    ;;
esac

"$DEVECO_HOME/tools/ohpm/bin/ohpm" install --all
hvigorw --mode module -p module=entry@default -p product=default -p buildMode="$BUILD_MODE" assembleHap --no-daemon

OUT=$(find "$PROJ/entry/build" -name '*-unsigned.hap' -type f | head -1)
[ -n "$OUT" ] || { echo "❌ 未找到产物 HAP" >&2; exit 1; }
echo "✅ HAP: $OUT ($(stat -f%z "$OUT") bytes, buildMode=$BUILD_MODE)"
