# -*- coding: utf-8 -*-
"""从中国文明网「新时代网络文明公益广告」专题页生成“竖版海报”清单

用法：python3 build_wenming_posters.py
输出：同目录 wenming_posters.json（只保留 高>宽 的竖版图片）
"""
import io
import json
import re
import struct
import html
import time
import urllib.request
import urllib.parse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

LIST_URL = "http://www.wenming.cn/wmpy/xsdgygg/"
OUT = Path(__file__).resolve().parent / "wenming_posters.json"
UA = ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/126 Safari/537.36")


def http_get(url, headers=None, timeout=30):
    h = {"User-Agent": UA}
    if headers:
        h.update(headers)
    req = urllib.request.Request(url, headers=h)
    return urllib.request.urlopen(req, timeout=timeout).read()


def image_size(data):
    """不依赖 Pillow：从图片头部读宽高"""
    if data[:8] == b"\x89PNG\r\n\x1a\n" and len(data) >= 24:
        w, h = struct.unpack(">II", data[16:24])
        return w, h
    if data[:2] == b"\xff\xd8":  # JPEG
        i = 2
        while i + 9 < len(data):
            if data[i] != 0xFF:
                i += 1
                continue
            marker = data[i + 1]
            if marker in (0xD8, 0x01) or 0xD0 <= marker <= 0xD7:
                i += 2
                continue
            seg_len = struct.unpack(">H", data[i + 2:i + 4])[0]
            if marker in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7,
                          0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
                h, w = struct.unpack(">HH", data[i + 5:i + 9])
                return w, h
            i += 2 + seg_len
    if data[:6] in (b"GIF87a", b"GIF89a") and len(data) >= 10:
        w, h = struct.unpack("<HH", data[6:10])
        return w, h
    return None


def main():
    raw = http_get(LIST_URL).decode("utf-8", "ignore")

    # 主题 key -> 中文名
    names = {}
    for m in re.finditer(r'<li data-theme="([a-z]+)"[^>]*>\s*<a[^>]*>(.*?)</a>', raw, flags=re.S):
        names[m.group(1)] = re.sub(r"<[^>]+>", "", m.group(2)).strip()

    # 各主题区块的起始位置
    secs = [(m.start(), m.group(1)) for m in
            re.finditer(r'<div (?:id="section\d+" )?data-theme="([a-z]+)" class="inBox', raw)]

    def theme_of(pos):
        cur = None
        for p, k in secs:
            if p <= pos:
                cur = k
            else:
                break
        return cur

    # 只要 data-list="image" 的“平面”区块
    blocks = [(m.start(), m.group(1), m.group(2)) for m in
              re.finditer(r'<div data-list="(image|video|all)"[^>]*>(.*?)</div>\s*</div>', raw, flags=re.S)]

    works = []
    for pos, kind, body in blocks:
        if kind != "image":
            continue
        theme = names.get(theme_of(pos), "")
        for m in re.finditer(r'<div class="product_list"[^>]*>(.*?)</h3></div>', body, flags=re.S):
            seg = m.group(1)
            title = re.search(r'target="_blank">([^<]+)</a>', seg)
            num = re.search(r"编号：([^<]+)", seg)
            href = re.search(r'<a href="([^"]+)"', seg)
            if not href:
                continue
            page = urllib.parse.urljoin(LIST_URL, href.group(1))
            works.append({
                "title": html.unescape(title.group(1).strip()) if title else "",
                "no": num.group(1).strip() if num else "",
                "theme": theme,
                "page": page,
            })

    # 详情页去重
    seen, uniq = set(), []
    for w in works:
        if w["page"] not in seen:
            seen.add(w["page"])
            uniq.append(w)
    works = uniq

    # 抓详情页，找海报大图（排除二维码图）
    def fetch_detail(w):
        try:
            hh = http_get(w["page"]).decode("utf-8", "ignore")
            imgs = [urllib.parse.urljoin(w["page"], u)
                    for u in re.findall(r'<img[^>]+src="([^"]+)"', hh)
                    if "zxcode" not in u]
            w["images"] = imgs
        except Exception:
            w["images"] = []
        return w

    with ThreadPoolExecutor(8) as ex:
        works = list(ex.map(fetch_detail, works))

    # 用 Range 只取图片头部读尺寸
    def probe(item):
        w, url = item
        try:
            data = http_get(url, headers={"Range": "bytes=0-65535"}, timeout=30)
            size = image_size(data)
            if size and size[1] > size[0]:
                return {
                    "title": w["title"], "no": w["no"], "theme": w["theme"],
                    "page": w["page"], "img": url.replace("http://", "https://", 1),
                    "w": size[0], "h": size[1],
                }
        except Exception:
            pass
        return None

    tasks = [(w, u) for w in works for u in w["images"]]
    with ThreadPoolExecutor(16) as ex:
        posters = [p for p in ex.map(probe, tasks) if p]

    out = {
        "source": "中国文明网·新时代网络文明公益广告（平面作品，仅竖版）",
        "source_url": LIST_URL,
        "generated": time.strftime("%Y-%m-%d"),
        "count": len(posters),
        "posters": posters,
    }
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"平面作品 {len(works)} 件，图片 {len(tasks)} 张，竖版海报 {len(posters)} 张 -> {OUT.name}")


if __name__ == "__main__":
    main()