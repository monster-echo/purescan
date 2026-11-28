#!/usr/bin/env python3
"""UI smoke test for PureScan via hdc + uitest.

Usage:
  HDC_TARGET=127.0.0.1:5555 python3 tests/ui/smoke.py
  HDC_TARGET=... HAP=entry/build/default/outputs/default/entry-default-unsigned.hap \
    python3 tests/ui/smoke.py --install

The script launches the app, dismisses the privacy/onboarding overlays if present,
then asserts the main screen contains the expected tab labels. It does not modify
app data beyond accepting the privacy prompt / finishing onboarding.
"""
import argparse
import json
import os
import subprocess
import sys
import tempfile
import time

HDC = os.environ.get('HDC', '/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains/hdc')
TARGET = os.environ.get('HDC_TARGET', '127.0.0.1:5555')
BUNDLE = 'com.purescan.app'
ABILITY = 'EntryAbility'
HAP = os.environ.get('HAP', 'entry/build/default/outputs/default/entry-default-unsigned.hap')
EXPECTED = ['文档库', '报销单', '设置']
PRIVACY = '同意并继续'
ONBOARDING = []


def run(args, check=True):
    proc = subprocess.run([HDC, '-t', TARGET] + args, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if check and proc.returncode != 0:
        raise RuntimeError('hdc failed: %s\n%s' % (' '.join(args), proc.stdout))
    return proc.stdout


def dump():
    remote = '/data/local/tmp/purescan_ui.json'
    run(['shell', 'uitest dumpLayout -p ' + remote])
    with tempfile.NamedTemporaryFile(suffix='.json', delete=False) as f:
        local = f.name
    try:
        run(['file', 'recv', remote, local])
        with open(local, encoding='utf-8') as f:
            return json.load(f)
    finally:
        try:
            os.unlink(local)
        except OSError:
            pass


def walk(node, out):
    if isinstance(node, dict):
        attrs = node.get('attributes')
        if isinstance(attrs, dict):
            text = attrs.get('text') or attrs.get('accessibilityText') or ''
            if text:
                out.append((text, attrs.get('bounds', '')))
        for value in node.values():
            walk(value, out)
    elif isinstance(node, list):
        for value in node:
            walk(value, out)


def texts_and_bounds():
    data = dump()
    out = []
    walk(data, out)
    return out


def bounds_center(bounds):
    # [x1,y1][x2,y2]
    left, top = bounds.split('][')[0].strip('[').split(',')
    right, bottom = bounds.split('][')[1].strip(']').split(',')
    return (int(left) + int(right)) // 2, (int(top) + int(bottom)) // 2


def click_text(label, nodes):
    for text, bounds in nodes:
        if text == label:
            x, y = bounds_center(bounds)
            run(['shell', 'uitest uiInput click %d %d' % (x, y)])
            return True
    return False


def has_text(label, nodes):
    return any(text == label for text, _ in nodes)


def wait_for_any(labels, attempts=8, delay=0.8):
    for _ in range(attempts):
        nodes = texts_and_bounds()
        if any(has_text(label, nodes) for label in labels):
            return nodes
        time.sleep(delay)
    return texts_and_bounds()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--install', action='store_true')
    parser.add_argument('--timeout', type=int, default=45)
    args = parser.parse_args()
    if args.install:
        run(['install', '-r', HAP])
    run(['shell', 'aa force-stop ' + BUNDLE], check=False)
    run(['shell', 'aa start -a %s -b %s' % (ABILITY, BUNDLE)])
    nodes = wait_for_any([PRIVACY] + EXPECTED, attempts=10)
    if has_text(PRIVACY, nodes):
        click_text(PRIVACY, nodes)
        nodes = wait_for_any(EXPECTED, attempts=8)
    # Complete onboarding if present (some apps have up to 3 steps).
    for _ in range(4):
        clicked = False
        for label in ONBOARDING:
            if has_text(label, nodes):
                click_text(label, nodes)
                time.sleep(0.9)
                nodes = texts_and_bounds()
                clicked = True
                break
        if not clicked:
            break
    nodes = wait_for_any(EXPECTED, attempts=10)
    missing = [label for label in EXPECTED if not has_text(label, nodes)]
    if missing:
        print('UI_SMOKE_FAIL missing=%s' % ','.join(missing))
        print('texts=%s' % json.dumps([t for t, _ in nodes], ensure_ascii=False)[:2000])
        run(['shell', 'snapshot_display -f /data/local/tmp/purescan_fail.jpeg'], check=False)
        return 1
    print('UI_SMOKE_PASS %s %s' % (BUNDLE, ','.join(EXPECTED)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
