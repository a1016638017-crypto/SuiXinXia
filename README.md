# 随心下 · 纯 Objective-C 全功能版 v2.10.2（Linux 交叉编译直出未签名 IPA）

> 源码仓库：https://github.com/a1016638017-crypto/SuiXinXia （公开仓库，AGPL-3.0-or-later；完整源码同时随安装包附带「随心下-ObjC版源码.zip」）
>
> 版本号：`CFBundleShortVersionString = 2.10.2`，`CFBundleVersion = 37`（定义在 `native/Info.plist`；App 内「设置 › 版本」直接读取 Info.plist 显示，不再写死）。以后升版本只改 `Info.plist` 这两个字段即可。

## v2.10.2 更新（修复账号页在线绿点被 Logo 遮挡）

- 修复账号页已登录平台的在线绿点被平台 Logo 盖住的问题：调整视图层级，让绿点始终绘制在 Logo 之上，并微调位置到图标右下角。
- 版本号 `2.10.2`（构建 `37`）。

## v2.10.1 更新（支持范围恢复旧版、账号页真实 Logo、修复下载中滑动删除回弹）

- 解析页「支持范围」恢复为旧版紧凑文字说明，不再使用图标卡片。
- 账号页接入 19 个平台真实 Logo（网盘 / 视频 / 音乐），随 App 内置打包，不依赖联网加载；缺省时仍回退为文字图标。
- 修复正在下载的任务左滑删除时「一滑就卡回去」：下载进度刷新改为原地更新可见卡片，不再高频 reloadData 打断滑动手势；删除时先完成系统滑动收起动画，再刷新列表，进行中任务会立即停止并清掉临时分片与文件。
- 版本号 `2.10.1`（构建 `36`）。

## v2.10.0 更新（Apple / iOS 原生风格 UI 整体改造）

- 全应用强调色从青绿色统一为系统蓝（System Blue），导航栏、标签栏、开关、进度条、按钮统一由 UIKit 原生外观控制；导航栏使用半透明材质与系统大标题，SF Pro 字重层级更清晰。
- 解析首页：去掉自定义青色大标题与高饱和按钮，改用原生大标题「解析」；输入卡片、提取码框、按钮圆角与层级收敛，次要按钮改系统填充灰；「支持范围」从大段密排文字改为带 SF Symbols 的轻量分组卡片。
- 音乐页：去掉自定义 Hero 标题，改为原生大标题「音乐」；搜索框阴影减淡，音源胶囊选中态统一为系统蓝，热门 / 历史标签去掉生硬描边，结果卡片与迷你播放器保持轻量卡片质感。
- 下载页：原生大标题 + 简洁状态栏，空状态改为 SF Symbol + 标题 + 说明的居中有层级布局，并修正「选择线程数」的过时文案；任务卡片字号与状态行更贴近系统列表。
- 账号页：重写为原生设置风格自定义单元格（平台色圆角图标、登录状态绿点、轻量登录 / 退出按钮），底部说明精简为 1–2 句；设置页补充原生 SF Symbols 图标并统一系统分组背景。
- 版本号 `2.10.0`（构建 `35`）。

## v2.9.5 更新（所有下载严格按用户线程数 + 修复更新弹窗自动消失）

- 应用内更新下载不再自行限制为 8 线程，严格使用「设置 › 下载 › 默认线程数」里用户选择的线程数：选 8 就走 8 线程，选 32 就走 32 线程（分片数仍按文件大小自动适配）。
- HLS 流下载、DASH 音轨同样移除 8 线程 / 单线程限制，统一遵循默认线程数设置（最高 32 线程）；直链 / 网盘 / 视频结果 / yt-dlp / 音乐 / 应用更新全部走同一个用户默认线程数。
- 修复启动更新弹窗过几秒自动消失：开屏公益广告 / 用户协议展示期间不再把更新弹窗叠在它们上面，改为等全屏页面关闭后再把弹窗挂在主界面上，并修复弹窗状态残留导致后续不再弹出的问题。
- 版本号 `2.9.5`（构建 `34`）。

## v2.9.4 更新（开屏文明网海报完整显示）

- 全国文明网公益海报由「铺满屏幕裁切」改为「等比完整显示」：整张海报都能看到，不再裁掉上下或左右内容；比例不一致留下的区域用同一张海报的深色模糊背景补齐，不会出现突兀黑边。
- 版本号 `2.9.4`（构建 `33`）。

## v2.9.3 更新（音乐页空状态界面优化）

- 重做音乐页空状态：顶部图标、标题与副标题居中，下方改为统一圆角「搜索发现」卡片，最近搜索与热门搜索共用左对齐自动换行标签，去掉原来左右错位、重复标签和散乱居中的排版。
- 空状态改为可滚动区域，最近搜索较多时不会被底部迷你播放器遮挡。
- 版本号 `2.9.3`（构建 `32`）。

## v2.8.7 更新（宝贝回家开屏 5 秒自动跳过）

- 开屏公益广告按来源区分停留时长：全国文明库海报仍为 3 秒自动跳过，宝贝回家公益寻亲全屏页改为 5 秒自动跳过（右上角「跳过 N」倒计时同步显示 5 秒，点按钮仍可立即跳过）。
- 版本号 `2.8.7`（构建 `25`）。

## v2.9.2 更新（应用内下载更新包、QQ 音乐搜索修复与卡片排版）

- 弹窗「立即更新」改为**应用内下载**：版本清单 `update.json` 新增 `ipa_url`（GitHub Release 附件直链）、`ipa_name`、`ipa_size`、`ipa_sha256` 四个字段；点「立即更新」后先探测直链大小与 Range 支持，再交给 App 内置多线程下载引擎（`YXDownloadManager`，严格按设置里的默认线程数），并自动切到「下载」页显示进度，不再跳浏览器、不需要登录 GitHub。清单缺少 `ipa_url` 时会匿名请求 GitHub Releases API 解析附件直链兜底。
- 下载完成后自动校验 SHA-256（`ipa_sha256`）：不一致立即删除并提示校验失败；校验通过（或清单未提供哈希）提示去「下载」页点该任务，用签名工具（ESign / SideStore / AltStore 等）安装。
- 修复 QQ 音乐搜索：旧 `client_search_cp` 接口已返回 HTTP 500，改用官方 `musicu.fcg` 的 `DoSearchForQQMusicMobile` 接口（每次请求随机 QIMEI36），并加 `smartbox_new.fcg` 兜底；不再卡 5–6 秒后弹红色 HTTP 500。
- 下载记录卡片改为严格上下等距居中的自适应布局：已完成时进度条高度归零，文字上下留白一致，不再偏上。
- 版本号 `2.9.2`（构建 `31`）。

## v2.9.1 更新（修复下载记录卡片文字偏上）

- 下载页任务卡片改为纵向 UIStackView + 自适应行高：已完成状态隐藏进度条后自动收起，不再保留固定 92 高度造成的底部大留白/文字整体偏上；完成态标题与状态行垂直居中，间距更舒适。
- 版本号 `2.9.1`（构建 `30`）。

## v2.9.0 更新（GitHub 云端更新检查）

- 新增 `YXUpdateChecker`：完全基于公开 GitHub 仓库的云端更新检查，无需服务器与 Token。主路径请求 `raw.githubusercontent.com/.../main/update.json?t=时间戳`，失败/超时自动用 GitHub Releases API 兜底；单次请求 3 秒超时，自动检查失败/超时完全静默跳过，绝不打扰用户。
- 判断规则：`enabled=false` 不提示；当前版本 < `minimum_version` 强制更新；当前版本 < `latest_version` 且 `force=true` 强制更新；当前版本 < `latest_version` 可选更新（同一版本 24 小时内只自动提醒一次）；版本比较使用 `NSNumericSearch`。
- 可选更新弹窗：「立即更新」打开 GitHub Release 页，「稍后再说」关闭；强制更新只有「立即更新」按钮，且回前台会再次检查。
- 设置页「关于」新增「检查更新」入口：手动检查会提示「已是最新版本」/「暂时无法连接更新服务，请稍后再试」，有关闭时提示「当前已关闭更新检查」；界面版本号仍读取自 Info.plist。
- 仓库根目录新增 `update.json` 版本清单；IPA 作为 GitHub Releases 附件发布，不提交到 Git。
- 版本号 `2.9.0`（构建 `29`）。

## v2.8.10 更新（修复协议页进入开源许可后无法返回）

- 首次启动《用户协议与免责声明》点击「查看开源许可与署名」改为在当前导航栈中压入并显示系统导航栏，顶部带「返回」按钮；返回协议页后自动恢复隐藏导航栏。不再需要大退 App。
- 版本号 `2.8.10`（构建 `28`）。

## v2.8.9 更新（法律合规与开源许可完善）

- 首次启动新增《用户协议与免责声明》全屏页面：需点击「同意并继续」后才能进入，明确「仅供学习交流、下载内容 24 小时内自行删除、不得商用/传播、合法合规使用、无担保免责」等条款，可查看开源许可与署名；同意状态保存在本机，之后不再重复弹出。
- 完善「开源许可与署名」页面与 `NOTICE.md`：明确本应用 AGPL-3.0-or-later 许可、云析 YunX 署名与移植修改清单、完整对应源码提供方式（随安装包附带源码包，也可索取）、未包含代码的 aria2 / yt-dlp / go-music-dl 说明、音乐平台接口与会员权限说明、中国文明网公益海报与宝贝回家寻亲数据版权归属（公益素材不适用 AGPL）、系统框架与商标声明、无担保与侵权处理条款。
- 版本号 `2.8.9`（构建 `27`）。

## v2.8.8 更新（设置页说明文案精简）

- 精简设置页各分组底部说明：下载、开屏公益广告、支持与反馈、关于四处长文案改为简短一行/两行，只保留必要信息。
- 版本号 `2.8.8`（构建 `26`）。

## v2.8.6 更新（开屏公益广告改为全国文明库 / 宝贝回家交替）

- 开屏公益广告按次交替：第 1 次展示「全国优秀广播电视公益广告作品库」随机海报，第 2 次展示「宝贝回家公益寻亲」随机寻亲信息（全屏寻人启事：照片、姓名、性别、出生日期、走失时间、走失地点、体貌特征、宝贝回家联系方式与「换一条」按钮），第 3 次全国文明库、第 4 次宝贝回家……交替序号保存在本机，重启后接着交替。
- 宝贝回家接口为全屏原生页面，展示照片与文字一一对应；无照片记录显示「暂无照片」，走失地点只有 `,,` 时显示「不详」，字段兼容 `birth_time` / `birthday`；请求带 Bearer Token 并做 1.3 秒节流与 429 重试；接口失败时优先展示上次缓存，再退回全国文明库海报。
- 接口 Token 不写入源码与公开仓库：构建时从环境变量 `ISTERO_TOKEN` 或本机 `~/.config/suixinxia/istero_token.txt` 读取并混淆注入编译产物；未配置 Token 时编译出的包会自动退回只展示全国文明库海报。
- 版本号 `2.8.6`（构建 `24`）。

## v2.8.5 更新（开屏公益广告改为真全屏）

- 修复开屏公益广告显示成卡片式弹窗的问题：在 present 之前显式指定 `UIModalPresentationFullScreen`，铺满整个屏幕（含刘海与底部安全区）、隐藏状态栏，海报采用等比铺满（`ScaleAspectFill`）不留黑边，右上角保留「跳过 N」倒计时按钮，3 秒自动跳过。
- 版本号 `2.8.5`（构建 `23`）。

## v2.8.4 更新（底部新增「音乐」标签页）

- 移除解析页右上角搜索放大镜，底部切换栏新增「音乐」标签页，点底部「音乐」即可直接进入音乐搜索 / 播放 / 下载界面；分享音乐链接仍可在解析页粘贴解析。
- 版本号 `2.8.4`（构建 `22`）。

## v2.8.3 更新（音乐搜索历史）

- 音乐搜索页新增「最近搜索」：自动记录每次搜索的歌名 / 歌手关键词（去重、最新的排最前），最多保存 10 条；点击历史词条可一键重新搜索，右侧「清空」可一键清除；历史保存在本机 NSUserDefaults，重启 App 仍保留。
- 版本号 `2.8.3`（构建 `21`）。

## v2.8.2 更新（音乐音源标签与提示重做）

- **音源筛选标签重做**：不再使用系统 UIButton（iOS 26 下会出现红色胶囊里套蓝色方块的样式问题），改为自绘胶囊控件：未选中为白底细描边 + 品牌色圆点，选中为品牌色实心胶囊 + 白字白点；高度 34、圆角 17。
- **Toast 提示重做**：全局 Toast 改为带内边距的圆角浮层，宽度限制在 48–320pt 之间并自动折行，文字不再贴边或被拉得过宽；同一时间只显示一条；空搜索提示缩短为「请输入歌名 / 歌手 / 音乐链接」。
- 版本号 `2.8.2`（构建 `20`）。

## v2.8.1 更新（修复音乐下载点到别的歌）

- 修复音乐搜索结果列表复用后，点击下载按钮实际下载到上下其他行歌曲的问题：下载按钮的复用标识与行号分开存储，点击时始终按当前行取歌。
- 版本号 `2.8.1`（构建 `19`）。

## v2.8.0 更新（账号页新增音乐会员账号）

- **账号页新增「音乐平台（会员账号）」分区**：支持登录 **网易云音乐**、**QQ 音乐** 会员账号（网页登录自动抓 Cookie，或右上角「手动填写 Cookie」粘贴），Cookie 只存本机钥匙串，可随时退出。
- **会员歌曲解析接入登录态**：登录后搜索网易云 / QQ 音乐 VIP 歌曲时，播放地址解析（网易云 `enhance/player/url` 带 `MUSIC_U`；QQ 音乐 vkey 带 Cookie + 登录 QQ 号 `uin`）会优先用你的会员账号权限获取完整音频，播放器与下载请求同时附带 Cookie；未登录或账号无会员权限时仍自动换源酷我。
- **酷狗 / 咪咕暂不支持会员账号登录**：酷狗完整取流需要官方客户端 token / 签名，咪咕需登录态 + 专用签名，网页 Cookie 无法解锁会员曲目，因此未放进账号页避免误导。
- 版本号 `2.8.0`（构建 `18`）。

## v2.7.3 更新（音源扩展：酷狗 / 咪咕）

- 新增 **酷狗音乐** 与 **咪咕音乐** 两个内置音源：顶部音源标签变为网易云 / QQ 音乐 / 酷狗 / 酷我 / 咪咕（已保存旧选择的用户升级后自动补上新增音源），标签使用各自品牌色。
- 酷狗：本机直连 mobilecdn 搜索、krcs 歌词；播放 / 下载受限时自动按「歌名 歌手」换源到酷我。咪咕：搜索走公开搜索接口，歌词直取，VIP 或需登录歌曲同样自动换源酷我。
- 无封面的搜索结果（如酷狗）改用音源色卡片占位，不再显示纯灰方块。
- **汽水音乐 / Apple Music / Spotify / Jamendo / 5sing 暂未加入**：汽水音乐搜索需要官方客户端签名且音频带 DRM 加密，未登录只能拿到 60 秒试听片段；Apple Music / Spotify 需要账号授权与 DRM 播放；Jamendo 需要开发者 Client ID。这些都无法在不登录、不搭服务器的前提下稳定直连，故不做「只能搜不能播」的假音源。
- 版本号 `2.7.3`（构建 `17`）。

## v2.7.2 更新（音乐 UI 全新重写）

- **音乐搜索页整体重做**：顶部大标题「发现音乐」+ 副标题；悬浮胶囊搜索条（放大镜 + 搜索按钮）；网易云 / QQ 音乐 / 酷我音源改用带各品牌色的圆角标签；结果改为圆角卡片列表（封面 54、歌名 + VIP 金色标、歌手 · 专辑 · 来源、圆形下载按钮，正在播放的歌曲整卡高亮描边）；空状态提供「晴天 / 稻香 / 起风了 / 夜曲」一键推荐；加载中顶部状态行提示。
- **底部悬浮迷你播放器**：圆角悬浮卡片 + 阴影、封面、歌名歌手、播放/暂停、下一首与底部进度条，点击进入播放页；列表自动预留底部空间避免遮挡。
- **播放页整体重做**：专辑封面铺满的深色模糊背景 + 渐变遮罩、带阴影的大封面、居中歌名歌手、白色进度条与时间、圆形白色播放键、上一首 / 下一首；歌词放进毛玻璃圆角卡片；隐藏系统导航栏，改为左上角圆角关闭按钮 + 顶部「正在播放」。
- 功能不变：本机直连三平台搜索 / 分享链接解析 / 播放 / 自动换源 / 下载 / 歌词。
- 版本号 `2.7.2`（构建 `16`）。

## v2.7.1 更新（音乐改为本机内置，不再需要服务端）

- **音乐引擎完全内置在本机**：`YXMusicApi` 直接调用网易云音乐 / QQ 音乐 / 酷我音乐的公开接口完成搜索、分享链接解析（单曲 / 歌单 / 专辑）、播放地址解析（VIP / 版权受限自动换源到酷我）、歌词获取；不依赖任何外部服务端，设置页的「音乐服务」区已移除。
- **解析页支持音乐链接**：粘贴网易云（含 163cn.tv 短链）/ QQ 音乐 / 酷我分享链接到首页输入框，识别为「音乐链接」，点「开始解析」直接进入音乐列表并播放 / 下载。
- **音乐搜索入口改为右上角放大镜**：解析页导航栏右上角放大镜图标 → 音乐搜索页（原首页音乐入口卡片已移除）。
- 播放页封面 / 歌词 / 进度条 / 上下首保留，后台音频播放保留；下载按直链扩展名保存到「文件 › 我的 iPhone › 随心下」。
- 版本号 `2.7.1`（构建 `15`）。

## v2.7.0 更新（音乐搜索 / 播放 / 下载 · 接入 go-music-dl）

- 首页新增「音乐搜索与下载」入口卡片 → `YXMusicViewController`：搜索歌名 / 歌手或粘贴分享链接，多音源标签（网易云 / QQ / 酷狗 / 酷我 / 咪咕 / 汽水 / 5sing / Jamendo / Apple Music / Spotify，默认前四个并记忆选择），结果列表含封面、歌名、歌手、来源、VIP 标记与下载按钮。
- 底部迷你播放器 + `YXMusicNowPlayingViewController` 播放页（封面、LRC 歌词、进度条、上一首 / 下一首 / 暂停），`YXMusicPlayer` 基于 AVPlayer，支持后台音频。
- 下载：`YXMusicApi` 探测 Content-Type 决定扩展名，用 `embed=1` 下载带封面 / 歌词的完整音频，复用多线程下载引擎，任务来源标为「音乐·平台名」。
- 设置 › 新增「音乐服务」区：音乐服务地址（如 `http://IP:8080`）、音乐 API Key、测试连接（`/music/healthz`）。
- `YXMusicApi`：`/music/api/music/search`、`/playlist`、`/album` JSON 接口 + 官方 `stream=1` / `embed=1` / `lyric` / `cover_proxy` 地址拼接（`extra` 原样带回）。
- 服务端配套：go-music-dl fork 已开源自 https://github.com/a1726168979-hash/go-music-dl （分支 `suixinxia-music-api`，新增 `internal/web/music_json.go` 注册 `/music/api/music/*` 与 `MUSIC_API_KEY` 校验）；部署文件见 `随心下-服务端部署/`。
- 开源许可页补充 go-music-dl（AGPL-3.0，独立服务、不打包进 App）说明。
- 版本号 `2.7.0`（构建 `14`）。

## v2.6.1 更新（开源合规标注）

- 设置 › 关于 › **「开源协议与署名」** 可点击进入新页面 `YXLicensesViewController`：列明本应用基于 **云析 YunX（Copyright CYQawa/YunX 及贡献者，https://github.com/CYQawa/YunX，GNU AGPL-3.0-or-later）**，逐项列出移植的 9 个网盘解析器 / 7 个视频解析器 / 无头 WebView / 登录 / 下载引擎等模块、修改说明、AGPL 源码提供方式；并说明 aria2（仅参数语义参考，未含代码）、yt-dlp（App 内已不再调用）、Apple 系统框架、公益海报内容来源。
- 页面底部按钮可查看随包的 **GNU AGPL-3.0 许可全文**（`LICENSE-AGPL-3.0.txt`，随 `Info.plist` 同目录打包）。
- 源码包根目录新增 `LICENSE`（AGPL-3.0 全文）与 `NOTICE.md`（开源署名清单）。
- 版本号 `2.6.1`（构建 `13`）。

## v2.6.0 更新

- 设置页新增「支持与反馈」区：`应用反馈`（openURL 打开发帖问卷）、`赞赏`（`YXSupportViewController.h/.m` 弹窗展示随包 `reward_qr.jpg`，含「保存赞赏码到相册」按钮，走 `YXPhotoSaveImage` 权限与相册保存流程）。构建脚本复制 `reward_qr.jpg` 进 bundle。
- 版本号 `2.6.0`（构建 `12`）。

## v2.5.1 更新

- 设置页「开屏公益广告」区只保留开关（移除「广告图片接口地址」行与 `editAdServerURL`）；`YXAdManager` 移除自定义地址 API 与分支，固定使用随包 `wenming_posters.json` 竖版海报清单。
- 版本号 `2.5.1`（构建 `11`）。

## v2.5.0 更新

- 开屏公益广告数据源替换为中国文明网「新时代网络文明公益广告」竖版海报：`native/wenming_posters.json`（130 张，构建脚本会拷进 app bundle）随包附带；`YXAdManager` 启动时随机抽 1 张（失败换下一张，最多 3 张）下载 https://www.wenming.cn 原图，`aspectFit` 全屏显示（竖版不裁切）；旧 16:9 视频封面接口逻辑移除；缓存文件名换为 `last_poster.img` 避免复用旧缓存。源码包内附 `random_gygg_server.py` / `wenming_posters.json` / `build_wenming_posters.py` / 新版教程（可选自建服务）。
- 版本号 `2.5.0`（构建 `10`）。

## v2.4.1 更新

- 清理所有「选线程」遗留文案（网盘菜单改为「下载」、结果页改为「点选即直接下载」、直链下载按钮去掉「线程」字样、解析页提示说明统一线程在设置里改）。
- 设置页移除「yt-dlp 解析服务」整个分区（地址 / API Key / 测试连接）；`YXSettingsViewController` 重写为三区：下载 / 开屏公益广告 / 关于。解析页对非内置平台链接不再走 yt-dlp，改为直接按直链探测下载。
- 版本号 `2.4.1`（构建 `9`）。

## v2.4.0 更新

- **开屏公益广告**（`YXAdManager.h/.m`，`YXAppDelegate` 启动时调用）：随机取全国优秀广播电视公益广告作品库封面（默认内置直连 `program_info_search` 列表接口 → 随机 `ProgramThumbArray[0].ImageUrl`；也可在设置填自建 `random.jpg` 服务地址），全屏展示并标注「公益广告 · 非商业」+ 来源说明，右上角「跳过 N」按钮倒计时，3 秒自动跳过或点击立即跳过；失败/断网直接放行；缓存最近一张图兜底。设置页新增「开屏公益广告」区（开关默认开、接口地址）。
- 版本号 `2.4.0`（构建 `8`）。

## v2.3.0 更新

- **动图（实况照片）**：参照云析 Android 端补齐——抖音图文解析改用云析新版提取 JS（SSR / 钩子 / DOM 三源 + 每张图的 `video.playAddr[].src` 动图资源 + DOM 按 Swiper 内 video 兜底）；微博用 `pics[].videoSrc`。动图下载 = 静图任务自动补下 `_动态原片` 文件；相册开关打开时由 `YXLivePhotoMaker` 合成 iOS Live Photo（静图 MakerApple 17 + MOV `com.apple.quicktime.content.identifier`）并用 `PHAssetResourceTypePairedVideo` 写入相册，失败降级为图片 + 视频分别保存。删除任务时同时清扫 `_动态原片.*`。新增 `-framework ImageIO`。
- **点击即下载**：移除所有下载入口的线程选择弹窗（视频结果页 / 图片 / 动图 / 网盘 / 直链 / yt-dlp），统一按 `YXDefaultDownloadThreads()`（设置里的默认线程数，默认 8）入队并弹轻提示。
- 版本号 `2.3.0`（构建 `7`）。

## v2.2.2 更新

- 「视频默认保存到相册」开关扩展为 **「视频 / 图片默认保存到相册」**（默认开启、NSUserDefaults key 不变）：开关打开时视频与图片（jpg / jpeg / png / gif / heic / heif / bmp / tif / tiff 等）下载完成后都自动存入系统相册，未授权自动申请，被拒提示去设置（`YXPhotoSaver` 新增 `YXPhotoCanSaveImagePath / YXPhotoSaveImage / YXPhotoSaveMedia`）。
- 版本号 `2.2.2`（构建 `6`）。

## v2.2.1 更新

- 下载页去掉每行常驻的红色垃圾桶按钮（v2.2.0 新增的那个），恢复干净列表。
- 删除任务统一走 **左滑 → 红色「删除」按钮（支持左滑到底直接触发）**：下载中 / 已暂停 / 失败 / 已完成都可滑删；删除 = 取消在途连接 + 清临时分片 + 删记录 + 删「随心下」文件夹里的文件本体（含 1s / 3.5s 延迟复扫防合轨回写）。右上角「清空已完成（含文件）」保留。
- 版本号 `2.2.1`（构建 `5`）。

## v2.2.0 更新

1. **「视频默认保存到相册」开关**：设置页「下载」分区（默认线程数下方、保存位置上方）新增 `视频默认保存到相册` 开关，**默认开启**（`NSUserDefaults` 键 `autoSaveVideoToPhotos`，缺省 `YES`）。视频下载完成后（MP4 / MOV 等以及 DASH 合轨后的 MP4）自动用系统 `Photos` 框架存入相册（add-only 权限 `PHAccessLevelAddOnly`），下载列表状态显示「已保存到相册」，同时 toast 提示「已保存到相册：文件名」。
2. **相册权限申请**：从未授权时首次保存（或在设置页把开关打开时）自动弹系统「允许随心下添加照片？」授权框；如果用户之前拒绝过，弹窗提示并可一键「去设置」跳转系统设置；拒绝授权不丢文件，视频仍保存在「文件 › 我的 iPhone › 随心下」。Info.plist 补了 `NSPhotoLibraryAddUsageDescription` / `NSPhotoLibraryUsageDescription`，构建脚本增加 `-framework Photos`。HLS 合并出来的 `.ts` 相册不支持，只保存在 App 文件夹里（静默跳过）。
3. **小红书登录修复（照搬云析开源实现）**：不再自造 `user/me` 严格校验（之前导致真实登录后仍提示「游客」）。`XhsValidateCookie` 改为与云析 `XhsParser.validateCookie` 等价：带登录 Cookie + Chrome 桌面 UA 请求 `https://www.xiaohongshu.com/explore`，最终 URL 含 `/login`、`website-login`、`captcha` 判为未登录，否则视为登录成功；网页登录页注入 `width=1280` 桌面视口脚本（对应云析 `loginViewportWidth`）。
4. 版本号 `2.2.0`（构建 `4`），界面内版本号仍从 Info.plist 读取。（其中常驻垃圾桶按钮已在 v2.2.1 移除，改为左滑删除）

## v2.1.0 更新
- **视频结果页改版**：顶部是一张 16:9 的**可预览视频卡片**——点中央播放按钮后直接在这张卡片里用 AVPlayer 播放预览（原生进度条 / 全屏 / 音量），不再是封面图跳全屏；下方依次为「头像 + 作者名 + 发布时间」→「标题」→「正文」，与设计稿一致。B站分轨高清会提示预览无声（下载后自动合轨）。
- **修复小红书未登录被误判登录成功**：小红书未登录也会种下 `web_session` 等游客 Cookie，且 `user/me` 对游客可能返回 `success=true` 但 `user_id` 为空。现在校验必须同时满足：Cookie 带 `web_session`、`success=true`、`code=0`、非 `guest`、`user_id` 为真实账号 ID（≥16 位）、有昵称或红书号，否则一律视为未登录（不保存、不退出）。网页登录也改为**离开登录页后才自动抓取** + 同凭证 6 秒冷却，校验不通过绝不弹「登录成功」、绝不自动退出。
- **正在下载的任务也能删**：下载中 / 已暂停 / 失败 / 已完成都能左滑删除（v2.2.1 起去掉常驻按钮，只保留左滑删除）。删除时先把任务标记为「已删除」并置为终态，取消所有在途连接，临时分片目录与文件本体立即删除，并在 1 秒、3.5 秒后各再清扫一次，防止在途的下载 / 分片合并 / DASH 合轨回调把文件又写回「随心下」目录。
- **删除 = 删除文件本体**：删除已完成任务会同时删除 `文件 › 我的 iPhone › 随心下` 里的文件；右上角菜单改为「清空已完成（含文件）」，确认后连记录带文件一起删。

本目录是在 **没有 macOS / Xcode 的 Linux 环境** 里直接生成 iOS 可执行文件并手动组装 IPA 的「随心下」**全功能实现**。
全部源码为 Objective-C（UIKit + Foundation + WebKit + AVFoundation + AVKit + Security），不依赖 Swift 运行时，因此可以用 `clang` + `ld64.lld` + iPhoneOS SDK 交叉编译。

功能对标云析 iOS 完整版（`../随心下-iOS/`，SwiftUI）的全部已移植模块：**9 个网盘解析器 + 7 个视频平台解析器 + 无头 WebView 兜底 + 账号网页登录（Cookie 存钥匙串）+ 多线程分片 / DASH 合轨 / HLS 分片合并下载 + yt-dlp 服务端 + 直链下载 + 解析历史**，界面全部用 UIKit 重写，四个标签页：**解析 / 下载 / 账号 / 设置**。

## 目录结构（`native/`，29 个 `.m`，约 1.1 万行）

```
随心下-ObjC版/
├── build-native-ipa.sh          # 一键构建：语法预检 → 编译 → 链接 → 组装 .app → 打 IPA → 校验 Mach-O
├── SuiXinXia-unsigned.ipa       # 产物（未签名，arm64，iOS 15.0+）
└── native/
    ├── main.m / YXAppDelegate.h/.m           # 入口 + 四标签页（解析 / 下载 / 账号 / 设置）
    ├── YXModels.h/.m                         # 数据模型 + 链接识别 YXLinkDetector（先视频→再网盘→否则 yt-dlp）
    ├── YXUtil.h/.m                           # 正则 / JSON 访问器 / 格式化 / MD5 / CRC32 / AES-128-CBC / gzip / base64url
    ├── YXHTTP.h/.m                           # NSURLSession 封装（超时 / 重定向 / 自动解压 / Cookie / UA）
    ├── YXHeadlessWebView.h/.m                # 无头 WKWebView（执行平台 JS 签名 / 取数，供短链和抖音 / 小红书兜底）
    ├── YXDrives.h / YXDrives.m               # 网盘解析协议 + 注册表（9 平台）
    ├── YXDrivesQuarkUC.m                     # 夸克 / UC
    ├── YXDrivesPan123Baidu.m                 # 123 云盘 / 百度网盘（含 123 账号密码登录）
    ├── YXDrivesPan115Guangya.m               # 115 / 光鸭
    ├── YXDrivesC139.m                        # 中国移动云盘 139（含 AES 加解密）
    ├── YXDrivesXunlei.m                      # 迅雷（sub 接口 + 令牌 / 账号校验）
    ├── YXDrivesLanzou.m                      # 蓝奏云（acw_sc__v2 挑战、filemoreajax 分页、ajaxm 取链）
    ├── YXVideoParsers.h / YXVideoInternal.h  # 视频解析入口 + 内部公共工具（VRequest 等）
    ├── YXVideoParsers.m                      # 公共工具 + 分发 + 短链展开 + 快手 / AcFun / 微博
    ├── YXVideoParsers2.m                     # 抖音（SSR + ttwid / 4 档探测 + WebView 兜底）/ B站（DASH 分轨、单文件）/ 小红书 / Pixiv
    ├── YXAccountStore.h/.m                   # 钥匙串存 Cookie / 账号 + 各平台 Cookie 校验
    ├── YXDownloadManager.h/.m                # 多线程分片引擎：Range 分片并发 / 断点续传 / DASH 合轨 / HLS 分片合并 / 任务持久化
    ├── YXApi.h/.m                            # 与「随心下-ytdlp服务端」通信（/api/parse、/health）
    ├── YXResultViewController.h/.m           # yt-dlp 结果页（封面 / 标题 / 各分辨率格式 → 选线程下载）
    ├── YXShareBrowserViewController.h/.m     # 网盘分享浏览页（标题卡 / 面包屑 / 搜索 / 多选 / 全选 / 批量取链 / 在线播放 / 复制直链）
    ├── YXVideoResultViewController.h/.m      # 视频结果页（顶部内嵌 AVPlayer 可播放预览 → 头像 / 作者 / 发布时间 → 标题 → 正文 → 清晰度列表 / 图片网格 / 下载）
    ├── YXResolveViewController.h/.m          # 解析页（粘贴 / 识别提示 / 提取码 / 四级分发 / 直链探测 / 解析历史）
    ├── YXDownloadsViewController.h/.m        # 下载页（进度 / 速度 / 线程 / HLS 片段 / 暂停继续 / 分享 / 删除）
    ├── YXAccountsViewController.h/.m         # 账号页（网盘 + 视频平台两段，登录 / 退出 / 已登录标识）
    ├── YXAccountLoginUI.h/.m                 # 账号登录弹窗（手动 Cookie / 账号密码）
    ├── YXWebLoginViewController.h/.m         # 网页登录（非持久化 WKWebView 抓 Cookie，进度条，手动 Cookie 兜底）
    ├── YXRemoteImage.h/.m                    # 远程图片加载（NSCache + 防错位）
    ├── YXSettingsViewController.h/.m         # 设置（yt-dlp 服务地址 / API Key / 测试连接 / 默认线程数）
    ├── YXUI.h/.m                             # 配色、字节/速度格式化、弹窗、线程数选择（1/4/8/16/32）、全屏忙碌遮罩
    ├── Info.plist                            # 显示名「随心下」、Bundle ID com.suixinxia.app、iOS 15.0+、文件共享、ATS 放行
    └── AppIcon60x60@2x.png / AppIcon60x60@3x.png / AppIcon1024.png
```

## 构建

```bash
cd 随心下-ObjC版
./build-native-ipa.sh                    # 默认找 $HOME/.tmp/iossdk 或 .sdk，找不到会自动下载 iPhoneOS 26.5 SDK
# 或指定：
CLANG_BIN=/path/to/clang SDK_DIR=/path/to/iPhoneOS26.5.sdk ./build-native-ipa.sh
```

依赖：`clang`（任意支持 `-target arm64-apple-ios` 的版本，例如 Swift 工具链自带的 clang 17）、同目录或 PATH 里的 `ld64.lld`（来自 `lld`）、`curl`、`unzip`、`zip`、`python3`。

脚本做的事（与手工流程一致）：

1. `clang -target arm64-apple-ios15.0 -isysroot $SDK -fobjc-arc -O2 -fsyntax-only` 逐个预检 29 个 `.m`；
2. 同参数 `-c` 编译为 arm64 Mach-O `.o`；
3. `-fuse-ld=lld` 链接，`-framework UIKit Foundation QuartzCore CoreGraphics AVFoundation CoreMedia AVKit WebKit Security -lz`；
4. 组装 `build/Payload/SuiXinXia.app/{SuiXinXia, Info.plist, AppIcon*.png}`；
5. `zip -qr SuiXinXia-unsigned.ipa Payload`；
6. 用 `file` + Python 解析 Mach-O 打印 `LC_BUILD_VERSION`（platform=2 iOS、minos=15.0、sdk=26.5）校验。

> 构建纪律（与用户给出的方法一致）：不用 `-flto` / `-O3` / `-dead_strip`；必须保留 `-fobjc-arc`；framework 与 `#import` 对应；不能编 Swift、不能带 App Extension、不能签名。

## 安装

未签名 IPA 不能直接安装到普通 iPhone，任选其一：

| 工具 | 说明 |
|---|---|
| **Sideloadly**（Windows / macOS） | 装好 iTunes 或 Apple Devices → 把 ipa 拖进窗口 → 填个人 Apple ID → Start，7 天后重签 |
| **AltStore / SideStore** | 同样用个人 Apple ID 重签 |
| **ESign / 轻松签**（手机上） | 导入 ipa，用证书自签 |
| **TrollStore** | 仅限支持的系统版本，可直接装未签名 ipa |

## 功能

### 解析页（四级分发）
- 粘贴分享链接 / 整段分享文案 → 实时识别：视频平台 / 网盘 / yt-dlp / 未识别；
- 网盘：自动提取提取码，没有就显示提取码输入框 → 打开分享 → **分享浏览页**（标题卡、目录面包屑、搜索、多选 / 全选、左滑下载、批量取链、在线播放、复制直链、全部下载）；需要登录的平台在取链时自动带上钥匙串里的 Cookie；
- 视频：抖音 / 快手 / 微博 / AcFun / B站 / 小红书 / Pixiv → **视频结果页**（封面、作者、正文、清晰度列表含大小 / 是否分轨 / HLS、图片网格与动图、全部下载；选清晰度后弹线程选择）；
- 其它任意链接：走「设置」里的 yt-dlp 服务（1000+ 站点）→ 结果页选分辨率下载；
- 直链：探测文件名 / 大小 / 是否支持 Range → 选 1/4/8/16/32 线程 → 下载；
- **解析历史**：最近 30 条（默认显示 8 条），点按回填并重新解析，右侧菜单可复制链接 / 删除，可一键清空。

### 网盘（9 个内置）
夸克 / UC / 123 云盘 / 百度网盘 / 115 / 光鸭 / 中国移动 139 / 迅雷 / 蓝奏云；蓝奏云优享显示「即将支持」。

### 视频平台（7 个内置）
抖音 / 快手 / 微博 / AcFun / 哔哩哔哩 / 小红书 / Pixiv：
- B站：DASH 分轨（视频轨 + 音轨分别下载后 AVFoundation 自动合轨为 mp4），未登录仅低清；
- 抖音 / 小红书：内置接口 + 无头 WKWebView 执行页面 JS 兜底；
- HLS（m3u8）：解析主播放列表选最高带宽 → 并行下载分片 → 顺序合并为 `.ts` 保存。

### 账号页
- 网盘与视频平台两段列表，显示「已登录 / 昵称 / 即将支持」；
- 网页登录：非持久化 WKWebView 打开平台登录页，登录后自动（或点「我已登录」）抓取 Cookie → 校验（拿昵称）→ 存本机钥匙串；
- 也支持手动粘贴 Cookie（部分平台仅支持手动）；123 云盘支持账号密码登录；
- 退出登录即从钥匙串删除。

### 下载引擎（等价 aria2 的多线程下载）
- Range 分片并发（每片 ≥256KB，首片多 1 字节避免整除误差）、每任务独立线程数；
- 断点续传：暂停保留已完成分片，继续只补没下完的段；服务器不支持 Range 自动退化为单连接；
- DASH 合轨：先视频轨、再音轨、AVFoundation 自动合成 mp4；
- HLS：分片并行下载后合并为 `.ts`（进度按片段数显示）；
- 未知大小回填、任务持久化（重启后未完成保留为已暂停）、全部暂停 / 继续、清空已完成、左滑删除、已完成点按预览 / 分享；
- 文件保存在「文件 › 我的 iPhone › 随心下」，支持访达 / iTunes 文件共享拷出。

## 与云析 Android / SwiftUI 完整版的关系（如实说明）

- 解析器算法逐条移植自 `../随心下-iOS/SuiXinXia/Core/`（该工程又移植自云析 Android 仓库 [CYQawa/YunX](https://github.com/CYQawa/YunX)），**底层请求 / 签名 / 取链逻辑未改**，只把 Swift 写成 Objective-C；
- iOS 沙盒禁止 App 起子进程，所以 yt-dlp 仍跑在自建的「随心下-ytdlp服务端」（官方 pypi 包），aria2 由内置多线程引擎等价替代；
- 安卓版独有的「Gopeed 内核」「应用内上传到网盘」「应用内更新」在上游 YunX-iOS 也未移植，本版同样没有；
- HLS 结果为 `.ts`（未做 remux 成 mp4）；个别平台接口随时可能因风控 / 改版失效，失效时可走 yt-dlp 服务端。

## 已验证 / 未验证

- 已验证（Linux）：29 个 `.m` 全部 `-fsyntax-only` 0 error；全部编译为 arm64 `.o`；链接 `NOUNDEFS`（所有符号已解析）；`file` 显示 `Mach-O 64-bit arm64 executable`；`LC_BUILD_VERSION`：platform=2(iOS)、minos=15.0、sdk=26.5；二进制内含全部界面类与解析器类（YXShareBrowserViewController / YXVideoResultViewController / YXAccountsViewController / YXWebLoginViewController / YXQuarkResolver / YXLanzouResolver / YXC139Resolver / YXParseDouyin / YXParseBilibili / YXParseXhs / YXParsePixiv / WKWebView / AVPlayerViewController / SecItemAdd 等）；zip 完整、可执行文件权限 0755。
- 未验证：真机 / 模拟器运行（本机没有 macOS 与 iOS 运行环境），以及各网盘 / 视频平台接口在真实网络下的可用性（取决于平台风控与账号状态）。