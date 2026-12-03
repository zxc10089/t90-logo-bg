# -*- coding: utf-8 -*-
"""把官方固件与某个改好的包做逐字节对比，导出"补丁集"（只含我们自己的改动）。

产物：
  patches/vXX.json      站点补丁（addr / orig / new）+ 追加页信息
  patches/vXX_page.bin  追加到 payload 末尾的 2 KiB 钩子页（我们自己的代码）

用法：python tools/make_patchset.py <official.atk> <patched.atk> <out_dir> <tag>
"""
import hashlib
import json
import pathlib
import struct
import sys

BASE = 0x08005000
PAGE_LEN = 2048


def main():
    official, patched, outdir, tag = sys.argv[1:5]
    a = pathlib.Path(official).read_bytes()
    b = pathlib.Path(patched).read_bytes()
    outdir = pathlib.Path(outdir)
    outdir.mkdir(parents=True, exist_ok=True)

    hdr_a, pa = a[:13], bytes(x ^ 0xFF for x in a[13:])
    hdr_b, pb = b[:13], bytes(x ^ 0xFF for x in b[13:])
    fa = list(struct.unpack("<HBBBBIBBB", hdr_a))
    fb = list(struct.unpack("<HBBBBIBBB", hdr_b))
    # 13 字节头只有第 6 项（payload 长度）会变
    assert fa[:5] == fb[:5] and fa[6:] == fb[6:], "除长度外，头必须一致"
    assert fa[5] == len(pa) and fb[5] == len(pb), "头里的长度必须等于 payload 长度"
    print("header: %s → 长度 %d → %d" % (fa, fa[5], fb[5]))

    # 站点补丁：官方 payload 范围内的逐字节差异
    sites = {}
    for i in range(len(pa)):
        if pa[i] != pb[i]:
            sites[i] = (pa[i], pb[i])
    runs = []
    for i in sorted(sites):
        if runs and i == runs[-1][1]:
            runs[-1][1] = i + 1
        else:
            runs.append([i, i + 1])

    patch_sites = []
    for s, e in runs:
        patch_sites.append({
            "addr": "0x%08X" % (s + BASE),
            "orig": pa[s:e].hex(),
            "new": pb[s:e].hex(),
        })

    assert len(pb) == len(pa) + PAGE_LEN, "改造包的 payload 应比官方多 2048 B"
    page = bytearray(pb[len(pa):])
    flag_off = 0x7FE
    mode = page[flag_off]
    page[flag_off] = 0                      # 存档时清零，由 apply 时按 --mode 写入
    page_path = outdir / ("%s_page.bin" % tag)
    page_path.write_bytes(bytes(page))

    doc = {
        "tag": tag,
        "source_md5": hashlib.md5(a).hexdigest(),
        "result_md5": hashlib.md5(b).hexdigest(),
        "payload_len": len(pa),
        "append": {"offset": len(pa), "addr": "0x%08X" % (len(pa) + BASE),
                   "length": PAGE_LEN,
                   "file": page_path.name,
                   "flag_offset": flag_off,
                   "mode": mode,
                   "sha256": hashlib.sha256(bytes(page)).hexdigest()},
        "sites": patch_sites,
    }
    (outdir / ("%s.json" % tag)).write_text(json.dumps(doc, indent=1, ensure_ascii=False), encoding="utf-8")
    print("%s: %d 站点补丁，页 %d B，结果 md5 %s" % (tag, len(patch_sites), PAGE_LEN, doc["result_md5"]))


if __name__ == "__main__":
    main()
