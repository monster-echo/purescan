# UI smoke test

```bash
HDC_TARGET=127.0.0.1:5555 python3 tests/ui/smoke.py
# 或在安装主 HAP 时
HDC_TARGET=127.0.0.1:5555 HAP=entry/build/default/outputs/default/entry-default-unsigned.hap python3 tests/ui/smoke.py --install
```
