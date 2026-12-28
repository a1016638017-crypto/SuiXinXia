#!/usr/bin/env bash
#
# 随心下（纯 Objective-C 全功能版）—— Linux 沙箱无 Xcode 生成未签名 IPA 的构建脚本
# 功能：网盘解析（夸克/UC/123/百度/115/光鸭/139/迅雷/蓝奏）+ 视频解析（抖音/快手/微博/AcFun/B站/小红书/Pixiv+无头 WebView 兜底）
#       + 账号登录（网页登录抓 Cookie / 钥匙串存储）+ 多线程分片下载（DASH 合轨 / HLS 分片合并 / 断点续传）+ yt-dlp 服务端 + 直链下载
#
# 做法：
#   1) 用 clang（任意能生成 arm64 Mach-O 的 clang 均可，例如 Swift 工具链自带的 clang）
#   2) 链接器用 ld64.lld（GNU ld 无法生成 Mach-O）
#   3) 使用第三方裁剪的 iPhoneOS SDK（xybp888/iOS-SDKs，含公开头文件与 .tbd 链接桩）
#   4) 编译 arm64 Mach-O 可执行文件，手动组装 Payload/SuiXinXia.app/ 后 zip 成未签名 IPA
#
# 边界：只能编译纯 Objective-C / C / C++；不能编译 Swift 源码，不能包含 App Extension；
#       不能做代码签名（需用 Sideloadly / AltStore / ESign / TrollStore 安装）。
#
# 用法：
#   ./build-native-ipa.sh
# 可选环境变量：
#   CLANG_BIN=/path/to/clang    指定 clang
#   SDK_VER=26.5                指定 SDK 版本（默认 26.5）
#   SDK_DIR=/path/to/sdk        指定已有 SDK 目录（默认依次找 $HOME/.tmp/iossdk、$ROOT/.sdk，找不到则下载）
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NATIVE="$ROOT/native"
BUILD="$ROOT/build"
OBJ_DIR="$BUILD/obj"
APP_NAME="SuiXinXia"
BUNDLE_DIR="$BUILD/Payload/$APP_NAME.app"
OUT_IPA="$ROOT/${APP_NAME}-unsigned.ipa"
SDK_VER="${SDK_VER:-26.5}"
TARGET="arm64-apple-ios15.0"

echo "==> 随心下（ObjC 版）构建开始"
echo "    工程目录: $ROOT"

# ---------- 1. 定位 clang ----------
find_clang() {
  if [[ -n "${CLANG_BIN:-}" && -x "${CLANG_BIN}" ]]; then echo "${CLANG_BIN}"; return 0; fi
  if command -v clang >/dev/null 2>&1; then command -v clang; return 0; fi
  local swiftc_path candidate
  swiftc_path="$(command -v swiftc 2>/dev/null || true)"
  if [[ -n "$swiftc_path" ]]; then
    candidate="$(dirname "$(readlink -f "$swiftc_path")")/clang"
    if [[ -x "$candidate" ]]; then echo "$candidate"; return 0; fi
  fi
  for candidate in /usr/lib/llvm-*/bin/clang "$HOME"/.tmp/swift/*/usr/bin/clang; do
    if [[ -x "$candidate" ]]; then echo "$candidate"; return 0; fi
  done
  return 1
}

CLANG="$(find_clang || true)"
if [[ -z "$CLANG" || ! -x "$CLANG" ]]; then
  echo "!! 找不到 clang。请安装 clang（如 apt install clang lld），或设置 CLANG_BIN=/path/to/clang" >&2
  exit 1
fi
CLANG_DIR="$(dirname "$CLANG")"
export PATH="$CLANG_DIR:$PATH"
echo "    使用 clang: $CLANG ($("$CLANG" --version | head -n 1))"

LLD_PROG="$("$CLANG" -print-prog-name=ld64.lld 2>/dev/null || true)"
if [[ -z "$LLD_PROG" || ! -x "$LLD_PROG" ]]; then
  if command -v ld64.lld >/dev/null 2>&1; then
    LLD_PROG="$(command -v ld64.lld)"
  else
    echo "!! 找不到 ld64.lld。请安装 lld（apt install lld），或确认 clang 同目录下有 ld64.lld" >&2
    exit 1
  fi
fi
echo "    使用链接器: $LLD_PROG"

# ---------- 2. 准备 iPhoneOS SDK ----------
if [[ -z "${SDK_DIR:-}" ]]; then
  if [[ -d "$HOME/.tmp/iossdk/iPhoneOS${SDK_VER}.sdk/System/Library/Frameworks/UIKit.framework" ]]; then
    SDK_DIR="$HOME/.tmp/iossdk/iPhoneOS${SDK_VER}.sdk"
  elif [[ -d "$ROOT/.sdk/iPhoneOS${SDK_VER}.sdk/System/Library/Frameworks/UIKit.framework" ]]; then
    SDK_DIR="$ROOT/.sdk/iPhoneOS${SDK_VER}.sdk"
  else
    SDK_DIR="$ROOT/.sdk/iPhoneOS${SDK_VER}.sdk"
    mkdir -p "$ROOT/.sdk"
    SDK_ZIP="$ROOT/.sdk/iPhoneOS${SDK_VER}.sdk.zip"
    echo "==> 下载 iPhoneOS ${SDK_VER} SDK（约 50MB）…"
    curl -L --fail --retry 3 -o "$SDK_ZIP" \
      "https://github.com/xybp888/iOS-SDKs/releases/download/iOS${SDK_VER}-SDKs/iPhoneOS${SDK_VER}.sdk.zip"
    unzip -q -o "$SDK_ZIP" -d "$ROOT/.sdk"
  fi
fi
if [[ ! -d "$SDK_DIR/System/Library/Frameworks/UIKit.framework" ]]; then
  echo "!! SDK 无效：$SDK_DIR（缺 System/Library/Frameworks/UIKit.framework）" >&2
  exit 1
fi
echo "    使用 SDK: $SDK_DIR"

SDK_FLAGS=(-isysroot "$SDK_DIR"
           -F "$SDK_DIR/System/Library/SubFrameworks"
           -F "$SDK_DIR/System/Library/PrivateFrameworks")
# 说明：-O2 + -fobjc-arc；不用 -flto / -O3 / -dead_strip，避免把 Objective-C 类元数据裁掉
# 开屏「宝贝回家」接口 Token：不放进公开仓库/源码，构建时从环境变量或本机私有文件读取并做简单混淆生成头文件
rm -rf "$BUILD"
mkdir -p "$BUILD"
AD_TOKEN="${ISTERO_TOKEN:-}"
if [[ -z "$AD_TOKEN" && -f "$HOME/.config/suixinxia/istero_token.txt" ]]; then
  AD_TOKEN="$(tr -d '\r\n' < "$HOME/.config/suixinxia/istero_token.txt")"
fi
if [[ -z "$AD_TOKEN" && -f "$NATIVE/istero_token.txt" ]]; then
  AD_TOKEN="$(tr -d '\r\n' < "$NATIVE/istero_token.txt")"
fi
AD_TOKEN="${AD_TOKEN#Bearer }"
AD_TOKEN="${AD_TOKEN#bearer }"
python3 - "$BUILD/YXAdSecret.h" "$AD_TOKEN" <<'PYGEN'
import sys, base64
path, token = sys.argv[1], sys.argv[2].strip()
token = token[7:].strip() if token.lower().startswith("bearer ") else token
if token:
    # 分段 Base64 存储，运行时再解码拼接，避免 -O2 把异或混淆常量折叠成明文（明文字符串不会出现在源码与二进制中）
    raw = token.encode()
    parts = [raw[i:i+8] for i in range(0, len(raw), 8)]
    chunks = ", ".join('@"%s"' % base64.b64encode(p).decode() for p in parts)
    body = """#define YX_AD_HAS_ISTER_TOKEN 1
static inline NSString *YXAdTokenString(void) {
    static NSString *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSArray<NSString *> *chunks = @[%s];
        NSMutableString *m = [NSMutableString string];
        for (NSString *c in chunks) {
            NSData *d = [[NSData alloc] initWithBase64EncodedString:c options:0];
            NSString *part = d.length ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] : nil;
            if (part.length) [m appendString:part];
        }
        s = [m copy];
    });
    return s;
}
""" % chunks
else:
    body = "static inline NSString *YXAdTokenString(void) { return @\"\"; }\n"
open(path, "w").write(body)
PYGEN
echo "    宝贝回家接口 Token：$([[ -n "$AD_TOKEN" ]] && echo 已注入 || echo 未配置（开屏将退回全国文明库海报）)"

# 总使用人数统计写入凭证：同样不进入公开仓库/源码包，构建时从环境变量或本机私有文件读取
STATS_TOKEN="${GITHUB_STATS_TOKEN:-}"
if [[ -z "$STATS_TOKEN" && -f "$HOME/.config/suixinxia/github_token.txt" ]]; then
  STATS_TOKEN="$(tr -d '\r\n' < "$HOME/.config/suixinxia/github_token.txt")"
fi
if [[ -z "$STATS_TOKEN" && -f "$NATIVE/github_stats_token.txt" ]]; then
  STATS_TOKEN="$(tr -d '\r\n' < "$NATIVE/github_stats_token.txt")"
fi
STATS_TOKEN="${STATS_TOKEN#Bearer }"
STATS_TOKEN="${STATS_TOKEN#bearer }"
if [[ -n "$STATS_TOKEN" && ! "$STATS_TOKEN" =~ ^(gh[pousr]_[A-Za-z0-9]+|github_pat_[A-Za-z0-9_]+)$ ]]; then
  echo "    !! 总使用人数统计 Token 格式无效，已忽略（不会写入编译产物）"
  STATS_TOKEN=""
fi
python3 - "$BUILD/YXGithubSecret.h" "$STATS_TOKEN" <<'PYGEN_STATS'
import sys, base64
path, token = sys.argv[1], sys.argv[2].strip()
token = token[7:].strip() if token.lower().startswith("bearer ") else token
if token:
    raw = token.encode()
    parts = [raw[i:i+8] for i in range(0, len(raw), 8)]
    chunks = ", ".join('@"%s"' % base64.b64encode(p).decode() for p in parts)
    body = """#define YX_GITHUB_HAS_STATS_TOKEN 1
static inline NSString *YXGithubStatsTokenString(void) {
    static NSString *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSArray<NSString *> *chunks = @[%s];
        NSMutableString *m = [NSMutableString string];
        for (NSString *c in chunks) {
            NSData *d = [[NSData alloc] initWithBase64EncodedString:c options:0];
            NSString *part = d.length ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] : nil;
            if (part.length) [m appendString:part];
        }
        s = [m copy];
    });
    return s;
}
""" % chunks
else:
    body = """#define YX_GITHUB_HAS_STATS_TOKEN 0
static inline NSString *YXGithubStatsTokenString(void) { return @""; }
"""
open(path, "w").write(body)
PYGEN_STATS
echo "    总使用人数统计 Token：$([[ -n "$STATS_TOKEN" ]] && echo 已注入 || echo 未配置（首次打开计数会跳过写入）)"

COMMON_FLAGS=(-target "$TARGET" "${SDK_FLAGS[@]}" -I "$BUILD" -fobjc-arc -O2 -Wall
              -Wno-unused-parameter -Wno-deprecated-declarations)

# ---------- 3. 语法预检（快速暴露错误） ----------
echo "==> 语法预检（-fsyntax-only）"
for src in "$NATIVE"/*.m; do
  echo "    [check] $(basename "$src")"
  "$CLANG" "${COMMON_FLAGS[@]}" -fsyntax-only "$src"
done

# ---------- 4. 编译所有 .m 为 arm64 Mach-O .o ----------
echo "==> 编译 arm64 Mach-O 目标文件"
mkdir -p "$OBJ_DIR"
for src in "$NATIVE"/*.m; do
  name="$(basename "$src" .m)"
  echo "    [compile] $name.m"
  "$CLANG" "${COMMON_FLAGS[@]}" -c "$src" -o "$OBJ_DIR/$name.o"
done

# ---------- 5. 链接可执行文件 ----------
echo "==> 链接 $APP_NAME"
mkdir -p "$BUNDLE_DIR"
"$CLANG" -target "$TARGET" "${SDK_FLAGS[@]}" -fuse-ld=lld \
  -o "$BUNDLE_DIR/$APP_NAME" "$OBJ_DIR"/*.o \
  -framework UIKit \
  -framework Foundation \
  -framework QuartzCore \
  -framework CoreGraphics \
  -framework AVFoundation \
  -framework CoreMedia \
  -framework AVKit \
  -framework WebKit \
  -framework Security \
  -framework Photos \
  -framework ImageIO \
  -lz

# ---------- 6. 组装 .app 与 IPA ----------
echo "==> 组装 Payload/$APP_NAME.app"
cp "$NATIVE/Info.plist" "$BUNDLE_DIR/Info.plist"
cp "$NATIVE/AppIcon60x60@2x.png" "$BUNDLE_DIR/"
cp "$NATIVE/AppIcon60x60@3x.png" "$BUNDLE_DIR/"
cp "$NATIVE/AppIcon1024.png" "$BUNDLE_DIR/"
cp "$NATIVE/wenming_posters.json" "$BUNDLE_DIR/"       # 开屏公益海报清单（中国文明网竖版海报）
cp "$NATIVE/reward_qr.jpg" "$BUNDLE_DIR/"              # 赞赏码图片（赞赏弹窗展示 / 保存到相册）
mkdir -p "$BUNDLE_DIR/PlatformLogos"              # 平台 Logo（仅用于标识对应平台，免责声明见用户协议/许可页）
cp "$NATIVE"/PlatformLogos/*.png "$BUNDLE_DIR/PlatformLogos/"
cp "$NATIVE/LICENSE-AGPL-3.0.txt" "$BUNDLE_DIR/"        # 开源许可全文（云析 YunX · AGPL-3.0）

echo "==> 打包 $OUT_IPA"
rm -f "$OUT_IPA"
( cd "$BUILD" && zip -qr "$OUT_IPA" Payload )

# ---------- 7. 产物校验 ----------
echo "==> 校验产物"
file "$BUNDLE_DIR/$APP_NAME"
unzip -l "$OUT_IPA"

python3 - "$BUNDLE_DIR/$APP_NAME" <<'PY'
import struct, sys
path = sys.argv[1]
with open(path, 'rb') as f:
    data = f.read()
magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, reserved = struct.unpack_from('<IiiIIIII', data, 0)
assert magic == 0xfeedfacf, f"不是 64 位 Mach-O（magic={magic:#x}）"
assert cputype == 0x0100000c, f"不是 arm64（cputype={cputype:#x}）"
print(f"    Mach-O 64-bit  arm64  filetype={filetype}（2=EXECUTE）  ncmds={ncmds}")
off = 32
minos = sdk = platform = None
for _ in range(ncmds):
    cmd, cmdsize = struct.unpack_from('<II', data, off)
    if cmd == 0x32:  # LC_BUILD_VERSION
        platform, minos, sdk, ntools = struct.unpack_from('<IIII', data, off + 8)
        def ver(v): return f"{v >> 16}.{(v >> 8) & 0xff}.{v & 0xff}"
        minos, sdk = ver(minos), ver(sdk)
    off += cmdsize
assert platform == 2, f"LC_BUILD_VERSION platform 应为 2(iOS)，实际 {platform}"
print(f"    LC_BUILD_VERSION: platform=2(iOS)  minos={minos}  sdk={sdk}")
assert filetype == 2, "可执行文件类型应为 MH_EXECUTE(2)"
print("    ✔ Mach-O 校验通过")
PY

echo "==> 完成：$OUT_IPA"
echo "    安装方式：Sideloadly / AltStore / ESign（个人 Apple ID 重签，7 天有效）或 TrollStore"
echo "    注意：本包未签名，不能直接双击安装到普通 iPhone。"