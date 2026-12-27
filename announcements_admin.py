#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
随心下 · 云公告管理工具

管理 announcements.json（支持多条公告）：
  - 标题 title
  - 发布作者 authors（可多名；留空 / 不设置时默认显示一名「随心下官方」）
  - 发布时间 published_at（新增时自动记录）
  - 自定义时间 time（可不填；不填 / 清空时 App 自动使用发布时间）
  - 正文 body

用法：
  python3 announcements_admin.py list
  python3 announcements_admin.py add --title "标题" [--authors "作者A,作者B"] [--time "2026-12-27 16:00"] [--pinned] --body "正文"
  python3 announcements_admin.py edit <id> [--title "..."] [--authors "A,B"] [--time "..."|--time ""] [--pinned|--unpin] [--body "..."]
  python3 announcements_admin.py delete <id>
  python3 announcements_admin.py publish [--message "提交说明"]

说明：
  - add/edit/delete 只改本地 announcements.json；执行 publish 才会通过 ../sync_github.sh 推送到 GitHub。
  - --authors "" 或省略：不设置作者，App 默认显示「随心下官方」。
  - --time "" 或省略：不设置自定义时间，App 自动使用发布时间。
  - 正文也可以用 --body-file 从文本文件读取。
"""
import argparse
import datetime
import json
import os
import subprocess
import sys
import uuid

HERE = os.path.dirname(os.path.abspath(__file__))
DATA_FILE = os.path.join(HERE, "announcements.json")
TZ = datetime.timezone(datetime.timedelta(hours=8))


def now_iso():
    return datetime.datetime.now(TZ).replace(microsecond=0).isoformat()


def load_data():
    if not os.path.exists(DATA_FILE):
        return {"announcements": []}
    with open(DATA_FILE, "r", encoding="utf-8") as f:
        data = json.load(f)
    if isinstance(data, list):
        data = {"announcements": data}
    data.setdefault("announcements", [])
    return data


def save_data(data):
    # 清理字段：空 authors / 空 time 不落盘（由 App 应用默认值）
    for item in data["announcements"]:
        if "authors" in item and not item.get("authors"):
            item.pop("authors", None)
        if "time" in item and not str(item.get("time") or "").strip():
            item.pop("time", None)
    with open(DATA_FILE, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
        f.write("\n")


def parse_authors(raw):
    if raw is None:
        return None
    raw = raw.strip()
    if not raw:
        return []
    names = []
    for part in raw.replace("，", ",").replace("、", ",").replace(";", ",").replace("；", ",").split(","):
        name = part.strip()
        if name and name not in names:
            names.append(name)
    return names


def find_item(data, key):
    for i, item in enumerate(data["announcements"]):
        if item.get("id") == key:
            return i, item
    # 支持 id 前缀匹配
    matches = [(i, it) for i, it in enumerate(data["announcements"]) if str(it.get("id", "")).startswith(key)]
    if len(matches) == 1:
        return matches[0]
    if len(matches) > 1:
        sys.exit(f"ID 前缀 \"{key}\" 匹配到多条公告，请填写完整 ID")
    return None, None


def read_body(args):
    if getattr(args, "body_file", None):
        with open(args.body_file, "r", encoding="utf-8") as f:
            return f.read().rstrip("\n")
    return getattr(args, "body", None)


def cmd_list(_args):
    data = load_data()
    items = data["announcements"]
    if not items:
        print("（暂无云公告）")
        return
    print(f"共 {len(items)} 条云公告：")
    for item in items:
        authors = "、".join(item.get("authors") or ["随心下官方"])
        display_time = (item.get("time") or "").strip() or item.get("published_at", "")
        pin = " [置顶]" if item.get("pinned") else ""
        print(f"- {item.get('id')} | {item.get('title', '')}{pin} | 作者: {authors} | 时间: {display_time}")


def cmd_add(args):
    if not args.title or not args.title.strip():
        sys.exit("新增公告需要 --title")
    body = read_body(args)
    if not body or not body.strip():
        sys.exit("新增公告需要 --body 或 --body-file")
    data = load_data()
    item = {
        "id": "ann-" + uuid.uuid4().hex[:10],
        "title": args.title.strip() or "未命名公告",
        "published_at": now_iso(),
        "body": body,
    }
    authors = parse_authors(args.authors)
    if authors:
        item["authors"] = authors
    if args.time is not None and args.time.strip():
        item["time"] = args.time.strip()
    if getattr(args, "pinned", False):
        pinned_count = sum(1 for x in data["announcements"] if x.get("pinned"))
        if pinned_count >= 3:
            sys.exit("最多只能置顶 3 条公告，请先取消其他公告的置顶")
        item["pinned"] = True
    data["announcements"].insert(0, item)
    save_data(data)
    print(f"已新增公告：{item['id']}（{item['title']}）")
    print("本地已保存；执行 publish 可推送到云端。")


def cmd_edit(args):
    data = load_data()
    idx, item = find_item(data, args.id)
    if item is None:
        sys.exit(f"未找到公告：{args.id}")
    changed = False
    if args.title is not None:
        item["title"] = args.title.strip() or "未命名公告"
        changed = True
    if args.authors is not None:
        authors = parse_authors(args.authors)
        if authors:
            item["authors"] = authors
        else:
            item.pop("authors", None)
        changed = True
    if args.time is not None:
        if args.time.strip():
            item["time"] = args.time.strip()
        else:
            item.pop("time", None)
        changed = True
    if getattr(args, "pinned", False):
        pinned_count = sum(1 for i, x in enumerate(data["announcements"]) if i != idx and x.get("pinned"))
        if pinned_count >= 3:
            sys.exit("最多只能置顶 3 条公告，请先取消其他公告的置顶")
        item["pinned"] = True
        changed = True
    if getattr(args, "unpin", False):
        item.pop("pinned", None)
        changed = True
    body = read_body(args)
    if body is not None:
        item["body"] = body
        changed = True
    if not changed:
        sys.exit("没有提供要编辑的字段（--title / --authors / --time / --body）")
    save_data(data)
    print(f"已编辑公告：{item.get('id')}（{item.get('title', '')}）")
    print("本地已保存；执行 publish 可推送到云端。")


def cmd_delete(args):
    data = load_data()
    idx, item = find_item(data, args.id)
    if item is None:
        sys.exit(f"未找到公告：{args.id}")
    data["announcements"].pop(idx)
    save_data(data)
    print(f"已删除公告：{item.get('id')}（{item.get('title', '')}）")
    print("本地已保存；执行 publish 可推送到云端。")


def cmd_publish(args):
    script = os.path.abspath(os.path.join(HERE, "..", "sync_github.sh"))
    if not os.path.exists(script):
        sys.exit(f"未找到同步脚本：{script}\n请把 announcements.json 提交到 GitHub 仓库 main 分支根目录（随心下-ObjC版/announcements.json）。")
    msg = args.message or "chore: update cloud announcements"
    subprocess.run(["bash", script, msg], check=True)

    # 再通过 GitHub 文件接口覆盖上传一次 announcements.json：
    # 每次覆盖都是新的文件版本，GitHub 原始地址会立刻返回新内容，避免等待 CDN 缓存过期。
    import base64
    repo = "a1016638017-crypto/SuiXinXia"
    path = "announcements.json"
    content_b64 = base64.b64encode(open(DATA_FILE, "rb").read()).decode()
    remote_sha = subprocess.check_output(
        ["gh", "api", f"repos/{repo}/contents/{path}?ref=main", "--jq", ".sha"],
        text=True,
    ).strip()
    payload = json.dumps({
        "message": (args.message or "chore: update cloud announcements") + " (overwrite)",
        "content": content_b64,
        "sha": remote_sha,
        "branch": "main",
    })
    resp = subprocess.run(
        ["gh", "api", "--method", "PUT", f"repos/{repo}/contents/{path}", "--input", "-"],
        input=payload, text=True, capture_output=True,
    )
    if resp.returncode != 0:
        sys.exit(f"覆盖上传 announcements.json 失败：{resp.stderr.strip() or resp.stdout.strip()}")
    print("云公告已发布并覆盖上传到 GitHub（main 分支）。App 下拉刷新即可立即看到。")


def add_common_content_args(p):
    p.add_argument("--title", help="公告标题")
    p.add_argument("--authors", help="发布作者，多名用逗号 / 顿号分隔；留空表示默认一名「随心下官方」")
    p.add_argument("--time", help="自定义显示时间（如 2026-12-27 16:00）；留空表示使用发布时间")
    p.add_argument("--body", help="公告正文")
    p.add_argument("--body-file", help="从文本文件读取公告正文")


def main():
    parser = argparse.ArgumentParser(description="随心下 · 云公告管理工具")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_list = sub.add_parser("list", help="列出全部云公告")
    p_list.set_defaults(func=cmd_list)

    p_add = sub.add_parser("add", help="新增一条云公告")
    add_common_content_args(p_add)
    p_add.add_argument("--pinned", action="store_true", help="置顶这条公告（最多 3 条）")
    p_add.set_defaults(func=cmd_add)

    p_edit = sub.add_parser("edit", help="编辑指定云公告")
    p_edit.add_argument("id", help="公告 id（或唯一前缀）")
    add_common_content_args(p_edit)
    pin_group = p_edit.add_mutually_exclusive_group()
    pin_group.add_argument("--pinned", action="store_true", help="置顶这条公告（最多 3 条）")
    pin_group.add_argument("--unpin", action="store_true", help="取消这条公告的置顶")
    p_edit.set_defaults(func=cmd_edit)

    p_delete = sub.add_parser("delete", help="删除指定云公告")
    p_delete.add_argument("id", help="公告 id（或唯一前缀）")
    p_delete.set_defaults(func=cmd_delete)

    p_pub = sub.add_parser("publish", help="把本地 announcements.json 推送到 GitHub")
    p_pub.add_argument("--message", default="", help="提交说明")
    p_pub.set_defaults(func=cmd_publish)

    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
