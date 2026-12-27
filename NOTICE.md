# 随心下 · 开源许可与署名（NOTICE）

## 1. 云析 YunX（本项目基于的开源项目）

- 项目：云析 YunX（Android）及其 iOS 移植版
  - Android：https://github.com/CYQawa/YunX （Kotlin + Jetpack Compose）
  - iOS：SwiftUI 移植版（YunX iOS 源码）
- 许可：**GNU Affero General Public License v3.0 or later（AGPL-3.0-or-later）**
- 许可全文：见本目录 `LICENSE` / App 内「设置 › 关于 › 开源协议」/ `native/LICENSE-AGPL-3.0.txt`

「随心下」是云析 YunX 的 **纯 Objective-C（UIKit）移植与修改版本**，移植并修改的部分包括：

- 9 个网盘解析器：夸克、UC、123 云盘、百度网盘、115 网盘、光鸭云盘、139（和彩云）、迅雷、蓝奏云
- 7 个视频 / 图集平台解析器：抖音、快手、微博、AcFun、哔哩哔哩、小红书、Pixiv
- 无界面 WKWebView（HeadlessWebView）与各平台提取脚本、视频 HTTP / Cookie 校验逻辑
- 账号网页登录与手动 Cookie 登录（Keychain 存储）
- 分享浏览页、视频结果页、账号页、解析页等界面与数据模型、链接识别
- 多线程分片下载 / 断点续传、DASH 视频轨 + 音轨合轨、HLS 分片合并等下载设计
- 文本 / JSON / CRC32 / 139 加解密等工具函数

修改说明：以上模块用 Objective-C + UIKit 重写（原项目为 Swift/SwiftUI 与 Kotlin/Compose），并新增 / 调整了相册自动保存、动图实况照片合成与保存、开屏公益广告、应用反馈与赞赏、直链探测下载、点击即下载等逻辑。

按 AGPL-3.0 要求：本修改版同样以 **AGPL-3.0-or-later** 发布；完整对应源码随安装包一并提供（`随心下-ObjC版源码.zip`）。任何再分发 / 修改后提供网络服务的行为均须继续遵循 AGPL-3.0。

## 2. 其他提及但未包含代码的项目

- **aria2**（GPL-2.0-or-later）：仅在说明文案里借用 `-s / -x` 参数语义描述「分片连接数」，未包含其任何代码。
- **yt-dlp**（Unlicense）：早期版本的「随心下-ytdlp服务端」是可选的自建 Python 服务，不打包在 App 内；当前版本 App 已不再调用。

## 2.1 音乐功能说明

音乐搜索、分享链接解析、播放与下载在 App 本机内直接调用网易云音乐 / QQ 音乐 / 酷我音乐的公开接口实现，不包含 go-music-dl 或其他第三方服务端代码；歌曲、歌词、封面版权归各平台及权利人所有，仅供个人学习交流使用。

## 3. 系统框架

UIKit、Foundation、AVFoundation、CoreMedia、AVKit、WebKit、Security、Photos、ImageIO、QuartzCore、CoreGraphics 均为 Apple iOS 系统框架，随系统提供。

## 4. 内容与素材

- 开屏公益海报来自 **中国文明网「新时代网络文明公益广告」专题**（仅竖版平面作品），供公众公益使用，版权归原制作机构所有，App 内仅作公益展示。
- 本应用仅供学习交流，所解析内容的版权归原作者及平台所有，请遵守各平台用户协议。
