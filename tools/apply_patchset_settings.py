# -*- coding: utf-8 -*-
"""把功能增强版补丁集打到自己的官方固件上，得到可直接刷入的 .atk。

用法：
    python tools/apply_patchset_settings.py --source firmware_t90.atk \
        --patch patches/settings_bg.json --out t90_logo_bg_settings.atk

脚本会：
  1. 校验官方固件的 md5 是否与补丁集记录的一致（不一致直接拒绝）；
  2. 逐条校验站点原字节，再写入新字节；
  3. 追加 1,892 B 补丁页（整段为项目自写代码）；
  4. 按补丁集记录的构建日期更新 13 字节头（payload 长度 + 年/月/日）；
  5. 输出文件，并校验 md5 与补丁集记录的 result_md5 完全一致。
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
    ap.add_argument("--source", required=True, help="官方固件 .atk（1.1.7 / 2026-11-30）")
    ap.add_argument("--patch", required=True, help="补丁集 json")
    ap.add_argument("--out", required=True, help="输出 .atk")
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
    page = (pathlib.Path(args.patch).parent / app["file"]).read_bytes()
    assert len(page) == app["length"], "补丁页长度与补丁集记录不符"
    assert hashlib.sha256(page).hexdigest() == app["sha256"], "补丁页 sha256 不符"
    payload += page

    header[5] = len(payload)
    year, month, day = doc["build_date"]
    header[6], header[7], header[8] = year, month, day
    out = struct.pack("<HBBBBIBBB", *header) + bytes(b ^ 0xFF for b in payload)
    got = md5(out)
    print("输出 %s  %d B  md5 %s" % (args.out, len(out), got))
    if got != doc["result_md5"]:
        raise SystemExit("结果 md5 与补丁集记录不一致：期望 %s" % doc["result_md5"])
    pathlib.Path(args.out).write_bytes(out)


if __name__ == "__main__":
    main()