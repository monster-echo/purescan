# PureScan 测试

## 单元 + 集成（Hypium，模拟器/真机）

```bash
# 1. 构建主 HAP 与测试 HAP
hvigorw --mode module -p module=entry@default -p product=default assembleHap --no-daemon
hvigorw --mode module -p module=entry@ohosTest -p product=default assembleHap --no-daemon

# 2. 安装（未签名 HAP 仅模拟器可直装；真机需签名）
hdc install -r entry/build/default/outputs/default/entry-default-unsigned.hap
hdc install -r entry/build/default/outputs/ohosTest/entry-ohosTest-unsigned.hap

# 3. 运行
hdc shell aa test -b com.purescan.app -m entry_test -s unittest OpenHarmonyTestRunner -w 30
```

当前用例位于 `entry/src/ohosTest/ets/test/`，覆盖纯逻辑单元测试与跨模块服务集成测试。

## UI 冒烟（hdc + uitest）

```bash
HDC_TARGET=127.0.0.1:5555 python3 tests/ui/smoke.py
```

脚本会启动 App、处理隐私/引导，然后断言主界面关键文本。当前环境没有 `Driver.create()` 的 uitest daemon 时也能运行。

## 说明

- 模拟器没有真实相机/麦克风/生物识别，涉及这些硬件的能力只验证降级路径。
- 测试 HAP 使用 `entry_test` 模块，不修改主 HAP。
