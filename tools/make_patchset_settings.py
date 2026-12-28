# -*- coding: utf-8 -*-
"""把官方固件与功能增强版成品做逐字节对比，导出 1,892 B 补丁页与站点补丁集。

产物：
  patches/settings_bg.json      站点补丁（addr / orig / new）+ 追加页信息 + 构建日期
  patches/settings_bg_page.bin  追加到 payload 末尾的 1,892 B 补丁页

用法：python tools/make_patchset_settings.py <official.atk> <settings.atk> <out_dir>
"""
import hashlib
import json
import pathlib
import struct
import sys

BASE = 0x08005000
PAGE_LEN = 1892


def main():
    official, patched, outdir = sys.argv[1:4]
    a = pathlib.Path(official).read_bytes()
    b = pathlib.Path(patched).read_bytes()
    outdir = pathlib.Path(outdir)
    outdir.mkdir(parents=True, exist_ok=True)

    hdr_a, pa = a[:13], bytes(x ^ 0xFF for x in a[13:])
    hdr_b, pb = b[:13], bytes(x ^ 0xFF for x in b[13:])
    fa = list(struct.unpack("<HBBBBIBBB", hdr_a))
    fb = list(struct.unpack("<HBBBBIBBB", hdr_b))
    # 13 字节头只有 payload 长度与构建日期会变
    assert fa[:5] == fb[:5] and fa[6] == fb[6], "除长度与日期外，头必须一致"
    assert fa[5] == len(pa) and fb[5] == len(pb), "头里的长度必须等于 payload 长度"
    assert len(pb) == len(pa) + PAGE_LEN, "改造包 payload 应比官方多 %d B" % PAGE_LEN
    print("header: %s → %s" % (fa, fb))

    runs = []
    for i in range(len(pa)):
        if pa[i] != pb[i]:
            if runs and i == runs[-1][1]:
                runs[-1][1] = i + 1
            else:
                runs.append([i, i + 1])
    sites = [{
        "addr": "0x%08X" % (s + BASE),
        "orig": pa[s:e].hex(),
        "new": pb[s:e].hex(),
    } for s, e in runs]

    page = pb[len(pa):]
    page_path = outdir / "settings_bg_page.bin"
    page_path.write_bytes(page)

    doc = {
        "tag": "settings_bg",
        "edition": "1.1.0 功能增强版",
        "source_md5": hashlib.md5(a).hexdigest(),
        "source_size": len(a),
        "result_md5": hashlib.md5(b).hexdigest(),
        "result_size": len(b),
        "payload_len": len(pa),
        "build_date": [fb[6], fb[7], fb[8]],
        "append": {
            "offset": len(pa),
            "addr": "0x%08X" % (len(pa) + BASE),
            "length": PAGE_LEN,
            "file": page_path.name,
            "sha256": hashlib.sha256(page).hexdigest(),
        },
        "sites": sites,
    }
    (outdir / "settings_bg.json").write_text(
        json.dumps(doc, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    print("settings_bg: %d 站点补丁（正文改动 %d B），页 %d B，结果 md5 %s"
          % (len(sites), sum(e - s for s, e in runs), PAGE_LEN, doc["result_md5"]))


if __name__ == "__main__":
    main()
