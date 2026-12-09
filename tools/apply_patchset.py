# -*- coding: utf-8 -*-
"""把补丁集打到你自己的官方固件上，得到可直接刷入的 .atk。

用法：
    python tools/apply_patchset.py --source firmware_t90.atk \
        --patch patches/logo_bg.json --out t90_logo_bg.atk [--mode 2]

--mode：0 关闭 / 1 Logo 原色 / 2 压暗 50%（默认） / 3 压暗 75%

脚本会：
  1. 校验官方固件的 md5 是否与补丁集记录的一致（不一致直接拒绝）；
  2. 逐条校验站点原字节，再写入新字节；
  3. 追加补丁页并把开关字节写成 --mode；
  4. 更新 13 字节头里的 payload 长度；
  5. 输出文件，并打印 md5（与补丁集记录的 result_md5 对比即可）。
"""
import argparse
import hashlib
import json
import pathlib
import struct

BASE = 0x08005000


def md5(b):
    return hashlib.md5(b).hexdigest()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--source", required=True, help="官方固件 .atk")
    ap.add_argument("--patch", required=True, help="补丁集 json")
    ap.add_argument("--out", required=True, help="输出 .atk")
    ap.add_argument("--mode", type=int, default=2, choices=[0, 1, 2, 3])
    args = ap.parse_args()

    src = pathlib.Path(args.source).read_bytes()
    doc = json.loads(pathlib.Path(args.patch).read_text(encoding="utf-8"))

    if md5(src) != doc["source_md5"]:
        raise SystemExit("官方固件 md5 不匹配：期望 %s，实际 %s" % (doc["source_md5"], md5(src)))

    header = list(struct.unpack("<HBBBBIBBB", src[:13]))
    payload = bytearray(b ^ 0xFF for b in src[13:])
    assert len(payload) == doc["payload_len"], "payload 长度不符"

    for s in doc["sites"]:
        off = int(s["addr"], 16) - BASE
        orig = bytes.fromhex(s["orig"])
        new = bytes.fromhex(s["new"])
        if payload[off:off + len(orig)] != orig:
            raise SystemExit("站点 %s 原字节不符，固件版本不对？" % s["addr"])
        payload[off:off + len(new)] = new

    app = doc["append"]
    page_path = pathlib.Path(args.patch).parent / app["file"]
    page = bytearray(page_path.read_bytes())
    assert len(page) == app["length"], "补丁页长度与补丁集记录不符"
    flag = app["flag_offset"]
    assert page[flag] == 0, "补丁页的开关字节应为 0（未设置）"
    page[flag] = args.mode
    payload += page

    header[5] = len(payload)
    out = struct.pack("<HBBBBIBBB", *header) + bytes(b ^ 0xFF for b in payload)
    pathlib.Path(args.out).write_bytes(out)
    print("输出 %s  %d B  md5 %s  mode=%d" % (args.out, len(out), md5(out), args.mode))


if __name__ == "__main__":
    main()
