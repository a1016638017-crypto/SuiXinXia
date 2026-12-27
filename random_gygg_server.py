# -*- coding: utf-8 -*-
"""随机竖版公益广告海报接口（Python 3，单文件，无第三方依赖）

数据源：中国文明网「新时代网络文明公益广告」平面作品（仅竖版海报）
启动：python3 random_gygg_server.py
调用：http://localhost:8000/random.jpg   （每次返回一张随机竖版公益广告海报）

依赖同目录的 wenming_posters.json（竖版海报清单，可用 build_wenming_posters.py 重新生成）
"""
import json
import random
import urllib.request
from pathlib import Path
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

BASE = Path(__file__).resolve().parent
POSTERS = json.loads((BASE / "wenming_posters.json").read_text(encoding="utf-8"))["posters"]
UA = ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/126 Safari/537.36")


def image_mime(data):
    """按文件头判断图片格式（清单里 JPEG / PNG 都有）"""
    if data[:3] == b"\xff\xd8\xff":
        return "image/jpeg"
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return "image/png"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp"
    if data[:6] in (b"GIF87a", b"GIF89a"):
        return "image/gif"
    return "application/octet-stream"


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.split("?")[0] not in ("/", "/random.jpg"):
            self.send_error(404)
            return
        for _ in range(3):                      # 下载失败就换一张，最多试 3 次
            poster = random.choice(POSTERS)
            try:
                req = urllib.request.Request(poster["img"], headers={"User-Agent": UA})
                img = urllib.request.urlopen(req, timeout=20).read()
                self.send_response(200)
                self.send_header("Content-Type", image_mime(img))
                self.send_header("Content-Length", str(len(img)))
                self.send_header("Cache-Control", "no-store")     # 不缓存，刷新就换一张
                self.send_header("Access-Control-Allow-Origin", "*")
                self.end_headers()
                self.wfile.write(img)
                return
            except Exception:
                continue
        self.send_error(502, "海报图片下载失败，请重试")

    def log_message(self, *args):   # 保持控制台干净，可删
        pass


if __name__ == "__main__":
    print(f"已加载 {len(POSTERS)} 张竖版公益广告海报")
    print("随机竖版公益广告接口已启动： http://localhost:8000/random.jpg")
    ThreadingHTTPServer(("0.0.0.0", 8000), Handler).serve_forever()