//
//  YXPrivacyViewController.m
//  随心下 —— 隐私政策与个人信息说明（本地处理、第三方服务清单、权限说明、用户权利）
//

#import "YXPrivacyViewController.h"
#import "YXUI.h"
#import "YXAccountStore.h"
#import <WebKit/WebKit.h>

static NSString *const kYXPrivacyFeedbackURL = @"https://my.feishu.cn/share/base/form/shrcnrHlpS6q9aWECqqGcUAHddb";
static NSString *const kYXPrivacyIssuesURL = @"https://github.com/a1016638017-crypto/SuiXinXia/issues";
static NSString *const kYXPrivacyGitHubPolicyURL = @"https://docs.github.com/site-policy/privacy-policies/github-privacy-statement";

@interface YXPrivacyViewController () <UITextViewDelegate>
@end

@implementation YXPrivacyViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"隐私政策";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    UITextView *textView = [[UITextView alloc] init];
    textView.translatesAutoresizingMaskIntoConstraints = NO;
    textView.editable = NO;
    textView.selectable = YES;
    textView.alwaysBounceVertical = YES;
    textView.textContainerInset = UIEdgeInsetsMake(16, 18, 20, 18);
    textView.backgroundColor = [UIColor systemBackgroundColor];
    textView.delegate = self;
    textView.attributedText = [self buildPrivacyText];
    [self.view addSubview:textView];

    UIButton *clearButton = [UIButton buttonWithType:UIButtonTypeSystem];
    clearButton.translatesAutoresizingMaskIntoConstraints = NO;
    [clearButton setTitle:@"清除本地登录信息与缓存" forState:UIControlStateNormal];
    [clearButton setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
    clearButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    clearButton.backgroundColor = [[UIColor systemRedColor] colorWithAlphaComponent:0.10];
    clearButton.layer.cornerRadius = 12;
    clearButton.layer.cornerCurve = kCACornerCurveContinuous;
    [clearButton addTarget:self action:@selector(onClearLocalData) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:clearButton];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [textView.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [textView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [textView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [textView.bottomAnchor constraintEqualToAnchor:clearButton.topAnchor constant:-8],

        [clearButton.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [clearButton.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [clearButton.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12],
        [clearButton.heightAnchor constraintEqualToConstant:46],
    ]];
}

- (void)appendTitle:(NSString *)title body:(NSString *)body to:(NSMutableAttributedString *)out {
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
    ps.lineSpacing = 4;
    ps.paragraphSpacing = 8;
    [out appendAttributedString:[[NSAttributedString alloc] initWithString:[title stringByAppendingString:@"\n"]
                                                               attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName: [UIColor labelColor],
        NSParagraphStyleAttributeName: ps,
    }]];
    [out appendAttributedString:[[NSAttributedString alloc] initWithString:[body stringByAppendingString:@"\n\n"]
                                                               attributes:@{
        NSFontAttributeName: [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline],
        NSForegroundColorAttributeName: [UIColor secondaryLabelColor],
        NSParagraphStyleAttributeName: ps,
    }]];
}

- (NSAttributedString *)buildPrivacyText {
    NSMutableAttributedString *out = [[NSMutableAttributedString alloc] init];

    [self appendTitle:@"随心下隐私政策（生效日期：2026 年 12 月 28 日）"
                 body:@"感谢你使用「随心下」。本政策说明本 App 如何处理你的个人信息与设备数据。我们遵循合法、正当、必要和诚信原则，尽量少收集、尽量在本地处理。除可选的管理员账号登录（用于云公告管理与一级账号管理二级账号）外，本 App 不设普通用户账号系统，不接入第三方广告、统计或推送 SDK，也不会主动把你的 Cookie、下载记录或相册内容上传到开发者自建服务器。"
                   to:out];

    [self appendTitle:@"一、开发者与联系方式"
                 body:@"运营主体：随心下项目开发者（个人开发者）\n联系渠道：App 内「设置 › 隐私与支持 › 应用反馈」（飞书问卷），或 GitHub Issues：\nhttps://github.com/a1016638017-crypto/SuiXinXia/issues\n我们会在收到你的请求并核实后 15 个工作日内处理（法律法规另有规定的除外）。"
                   to:out];

    [self appendTitle:@"二、我们在设备本地处理的信息"
                 body:@"1. 平台登录信息：只有你主动登录视频、网盘或音乐平台时，App 才会通过平台网页登录或你手动粘贴的 Cookie 获取登录凭证，并保存到设备「钥匙串」中。这些凭证只用于向对应平台请求你有权访问的内容，开发者无法读取或获取。可以在「账号」页退出登录删除；卸载 App 后系统可能仍保留钥匙串数据，可在系统设置清除 App 数据或重装后退出登录。\n2. 下载与使用记录：你粘贴的分享链接、解析结果、下载任务与进度、设置项保存在 App 本机沙盒或 NSUserDefaults，用于断点续传、显示下载记录和记住偏好。可在下载页左滑删除任务，或卸载 App 清除。\n3. 云公告与公益内容缓存：云公告列表会缓存在本机缓存目录；开屏公益海报图片会缓存在本机。开屏「宝贝回家」公益寻亲信息仅在本次展示的内存中使用，不写入本地文件。\n4. 管理员账号与账号资料：只有你主动在「设置 › 个人信息」登录管理员账号时，App 才会读取你输入的用户名与密码。密码仅在本机用于与云端 users.json 中的 PBKDF2 加盐哈希校验，不会以明文上传或保存在本机；云端只保存加盐哈希与由密码派生密钥加密的发布凭证，任何界面和接口都不会显示或返回明文密码；修改密码时仅可重设，无法查看原密码。登录后，App 会在本机钥匙串保存账号、头像、发布凭证与随机生成的会话标识（「切换账号」功能最多在本机保存 2 个账号的凭证），并把用户名、随机设备标识、随机会话 ID 与登录时间写入 GitHub 仓库的 account_sessions.json，用于判断同一账号是否在其他设备登录（单设备登录互踢）；切换账号前会先向云端校验目标账号的登录状态。登录用户修改自己的头像、用户名、密码，或一级权限账号在「高级管理」中新增 / 修改 / 移除二级账号时，相关用户名与头像（你主动从相册选择并压缩后的头像图片，Base64 编码）会写入 GitHub 仓库的 users.json；该文件与 account_sessions.json 均位于公开仓库，头像与用户名公开可见，请勿使用包含敏感信息的照片或昵称。你可以随时在「设置 › 个人信息 › 编辑个人资料」修改或恢复默认头像，在「设置 › 个人信息 › 切换账号」管理本机已保存账号，在「设置 › 个人信息」退出登录清除本机保存的全部账号凭证；同一账号在其他设备登录后本机也会自动下线并提示。\n5. 安装使用统计：每次安装首次打开 App 时，App 会生成一个随机安装标识（UUID，不包含账号、手机号、设备型号、位置等个人信息），并将该随机标识与累计总使用人数写入 GitHub 仓库的 usage_stats.json，用于统计安装并打开 App 的总人数。同一安装内重复打开不会重复计数，卸载后重新安装会生成新的随机标识；该文件位于公开仓库，仅保存随机标识与累计人数。\n6. 剪贴板：只有你主动点击「粘贴」按钮时，App 才读取剪贴板中的链接文本；不会在后台自动读取剪贴板。"
                   to:out];

    [self appendTitle:@"三、系统权限说明"
                 body:@"• 照片（添加与选择头像）：当你在「设置 › 下载」开启「视频 / 图片默认保存到相册」，或下载完成自动保存、点击保存赞赏码时，App 会申请「仅添加照片」权限，用于把视频、图片、动图或赞赏码写入系统相册；当你主动点击「设置头像」时，App 才会申请相册读取权限并仅读取你选中的那一张图片，裁剪压缩为头像后保存到云端 users.json（公开可见）。App 不会扫描相册或上传未选中的照片；拒绝授权不影响下载到「文件」App，也可在 iPhone「设置 › 随心下 › 照片」中随时关闭。\n• 网络：用于访问你指定的视频、网盘、音乐平台页面与接口、GitHub 公告、更新与安装统计地址、管理员账号登录与单设备会话检查、公益寻亲接口及飞书反馈问卷。\n• 后台音频：仅在你使用音乐功能播放音频时保持播放；不用于后台采集信息。\n本 App 不申请通讯录、定位、麦克风、相机等与核心功能无关的权限。"
                   to:out];

    [self appendTitle:@"四、第三方服务与网络请求"
                 body:@"App 不会把你的个人信息出售给第三方。以下第三方会因你使用相关功能而收到必要的网络请求信息（如 IP 地址、设备型号、系统版本、User-Agent 等），并由其依据各自的隐私政策独立处理：\n• 视频 / 网盘 / 音乐平台（抖音、快手、微博、AcFun、哔哩哔哩、小红书、Pixiv、夸克、UC、百度网盘、123云盘、115、139、迅雷、蓝奏云、光鸭、网易云音乐、QQ音乐、酷狗音乐、酷我音乐、咪咕音乐等）：仅在你发起解析、搜索、登录或下载时请求对应平台；登录 Cookie 只发送给该平台。平台名称与平台 Logo 仅用于标识对应平台、说明兼容性，不代表官方授权或合作；相关商标与 Logo 归各平台权利人所有，本 App 与各平台无隶属、授权或合作关系。\n• GitHub（公告、更新、安装统计与管理员账号校验）：请求本仓库的公告/版本 JSON 文件以获取云公告和检查更新；在每次安装首次打开 App 时向 usage_stats.json 写入随机安装标识并更新总使用人数（公开可见，不含个人身份信息）；在你主动登录管理员账号时读取 users.json 进行加盐密码哈希校验，并在校验通过后读写 account_sessions.json 以维护单设备登录会话（其中包含用户名、随机设备标识、随机会话 ID 与登录时间，公开可见，但不含密码或发布凭证明文）。GitHub 服务器在境外，因此上述请求可能涉及网络信息跨境传输。GitHub 隐私声明：https://docs.github.com/site-policy/privacy-policies/github-privacy-statement\n• 中国文明网（开屏公益海报）：仅在你开启开屏公益广告并展示全国文明库海报时请求随机海报图片；部分图片可能由平台跳转到 HTTP 地址获取，请求包含 IP、设备型号、User-Agent 等网络信息。\n• 起零数据（公益寻亲接口 api.istero.com）：仅在你开启开屏公益广告并展示「宝贝回家」寻亲内容时请求一条随机寻亲信息与照片；请求包含 IP 等必要网络信息，内容仅在内存中展示。\n• 飞书问卷（应用反馈）：只有你主动点击「应用反馈」时，才会跳转系统浏览器打开飞书问卷；你填写的反馈内容由飞书和开发者接收，请勿填写无关的敏感个人信息。\n除上述情形及法律法规另有规定外，我们不会对外提供你的个人信息。"
                   to:out];

    [self appendTitle:@"五、保存期限与删除方式"
                 body:@"本地信息保存至你主动删除、退出登录或卸载 App 为止；云公告/公益海报缓存可在本页底部「清除本地登录信息与缓存」一键清除；下载文件可在下载页删除，相册中已保存的媒体需在系统相册中自行删除。管理员账号的用户名、头像与云端会话记录保存在 GitHub 仓库，退出登录会尽力删除当前会话记录，后续登录也会覆盖旧记录；头像可通过编辑个人资料恢复默认头像；随机安装标识保存在 usage_stats.json 且不关联个人身份，如需彻底删除可联系我们。第三方服务保存的信息按各第三方隐私政策处理。开发者没有自建服务器保存你的个人数据，因此不存在开发者端的账号注销流程。"
                   to:out];

    [self appendTitle:@"六、你的权利"
                 body:@"你有权查阅、复制、更正、补充、删除你的个人信息，撤回已同意的权限，或对个人信息处理提出投诉、举报。你可以通过本页底部按钮清除本地登录信息与缓存，在「设置 › 个人信息」修改头像 / 用户名 / 密码或退出管理员账号登录，或在「账号」页退出单个平台登录、在系统设置中关闭相册/网络权限、卸载 App。如需进一步协助，请通过「应用反馈」或 GitHub Issues 联系我们。"
                   to:out];

    [self appendTitle:@"七、未成年人保护"
                 body:@"本 App 主要面向个人学习交流。若你未满 18 周岁，请在父母或其他监护人同意和指导下使用；若你未满 14 周岁，处理相关个人信息依法需取得监护人同意，请在监护人陪同下阅读本政策并征得同意后再使用。本 App 不主动收集年龄、真实身份等个人信息。若监护人发现未成年人未经同意使用了本 App 或需要删除相关本地数据，可通过上述方式联系我们协助处理。"
                   to:out];

    [self appendTitle:@"八、信息安全与政策更新"
                 body:@"我们采用钥匙串存储登录凭证、管理员账号密码只做本地 PBKDF2 加盐校验且云端不保存明文密码、发布凭证经 AES-256-CBC 加密、限制网络权限并尽量使用 HTTPS 传输；但请注意，部分第三方平台接口或中国文明网海报图片可能由平台仅提供/跳转到 HTTP 服务，此时传输不加密，请避免在不可信 Wi-Fi 下登录或下载。若本政策发生重大变化，我们会在 App 内更新本页面并提高用户协议确认版本号，再次向你提示。\n\n如本政策与《用户协议与免责声明》不一致，以本政策关于个人信息保护的内容为准；本政策未涉及的内容适用《用户协议与免责声明》及开源许可与署名页面的说明。"
                   to:out];

    // 让邮箱之外的链接可点击
    NSArray<NSString *> *links = @[kYXPrivacyFeedbackURL, kYXPrivacyIssuesURL, kYXPrivacyGitHubPolicyURL];
    for (NSString *link in links) {
        NSRange r = [[out string] rangeOfString:link];
        if (r.location != NSNotFound) {
            [out addAttribute:NSLinkAttributeName value:link range:r];
        }
    }
    NSRange repoRange = [[out string] rangeOfString:@"https://github.com/a1016638017-crypto/SuiXinXia/issues"];
    if (repoRange.location != NSNotFound) {
        [out addAttribute:NSLinkAttributeName value:kYXPrivacyIssuesURL range:repoRange];
    }
    return out;
}

- (BOOL)textView:(UITextView *)textView shouldInteractWithURL:(NSURL *)URL inRange:(NSRange)characterRange interaction:(UITextItemInteraction)interaction {
    if (URL) [[UIApplication sharedApplication] openURL:URL options:@{} completionHandler:nil];
    return NO;
}

- (void)onClearLocalData {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清除本地登录信息与缓存？"
                                                                   message:@"将退出所有已登录的视频 / 网盘 / 音乐平台账号，清除网页登录 Cookie、Web 缓存、公益海报缓存与云公告缓存。\n\n不会删除已下载的文件、已保存到系统相册的图片/视频、云公告的服务器内容，也不会退出当前管理员账号登录状态。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"确认清除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        [weakSelf clearLocalData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)clearLocalData {
    [[YXAccountStore shared] removeAllKeys];
    [[NSURLCache sharedURLCache] removeAllCachedResponses];
    NSString *caches = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES) firstObject];
    if (caches.length) {
        NSString *adDir = [caches stringByAppendingPathComponent:@"YXAd"];
        [[NSFileManager defaultManager] removeItemAtPath:adDir error:nil];
        // 清掉旧版本可能留下的寻亲缓存文件
        NSDirectoryEnumerator *en = [[NSFileManager defaultManager] enumeratorAtPath:caches];
        for (NSString *rel in en) {
            NSString *name = rel.lastPathComponent;
            if ([name isEqualToString:@"last_baobei.json"] || [name isEqualToString:@"last_baobei_photo.img"]) {
                [[NSFileManager defaultManager] removeItemAtPath:[caches stringByAppendingPathComponent:rel] error:nil];
            }
        }
    }
    NSSet<NSString *> *types = [WKWebsiteDataStore allWebsiteDataTypes];
    __weak typeof(self) weakSelf = self;
    [[WKWebsiteDataStore defaultDataStore] removeDataOfTypes:types modifiedSince:[NSDate distantPast] completionHandler:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            YXShowToast(weakSelf, @"已清除本地登录信息与缓存");
        });
    }];
}

@end
