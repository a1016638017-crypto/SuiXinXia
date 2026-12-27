//
//  YXLicensesViewController.m
//  随心下 —— 开源许可与署名：列出所使用 / 移植的开源项目，并按 AGPL-3.0 要求标注版权、许可与修改说明，
//  可查看 GNU AGPL-3.0 许可全文（随包的 LICENSE-AGPL-3.0.txt）
//

#import "YXLicensesViewController.h"
#import "YXUI.h"

static NSString *const kYXLicenseSourceURL = @"https://github.com/CYQawa/YunX";

#pragma mark - AGPL 全文页

@interface YXLicenseTextViewController : UIViewController
@end

@implementation YXLicenseTextViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"GNU AGPL-3.0";
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    UITextView *textView = [[UITextView alloc] init];
    textView.translatesAutoresizingMaskIntoConstraints = NO;
    textView.editable = NO;
    textView.selectable = YES;
    textView.alwaysBounceVertical = YES;
    textView.textContainerInset = UIEdgeInsetsMake(16, 16, 24, 16);
    NSString *path = [[NSBundle mainBundle] pathForResource:@"LICENSE-AGPL-3.0" ofType:@"txt"];
    NSString *text = path.length ? [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil] : nil;
    if (text.length == 0) text = @"未能读取许可全文，请查看随源码包附带的 LICENSE 文件。";
    textView.text = text;
    textView.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    textView.textColor = [UIColor labelColor];
    textView.backgroundColor = [UIColor systemBackgroundColor];
    [self.view addSubview:textView];
    [NSLayoutConstraint activateConstraints:@[
        [textView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [textView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [textView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [textView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
}

@end

#pragma mark - 开源许可与署名页

@interface YXLicensesViewController () <UITextViewDelegate>
@end

@implementation YXLicensesViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"开源许可与署名";
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    UITextView *textView = [[UITextView alloc] init];
    textView.translatesAutoresizingMaskIntoConstraints = NO;
    textView.editable = NO;
    textView.selectable = YES;
    textView.alwaysBounceVertical = YES;
    textView.textContainerInset = UIEdgeInsetsMake(16, 18, 20, 18);
    textView.backgroundColor = [UIColor systemBackgroundColor];
    textView.delegate = self;
    textView.attributedText = [self buildNotice];
    [self.view addSubview:textView];

    UIButton *licenseButton = [UIButton buttonWithType:UIButtonTypeSystem];
    licenseButton.translatesAutoresizingMaskIntoConstraints = NO;
    [licenseButton setTitle:@"查看 GNU AGPL-3.0 许可全文" forState:UIControlStateNormal];
    [licenseButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    licenseButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    licenseButton.backgroundColor = YXAccentColor();
    licenseButton.layer.cornerRadius = 12;
    licenseButton.layer.cornerCurve = kCACornerCurveContinuous;
    [licenseButton addTarget:self action:@selector(onShowFullLicense) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:licenseButton];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [textView.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [textView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [textView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [textView.bottomAnchor constraintEqualToAnchor:licenseButton.topAnchor constant:-8],

        [licenseButton.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [licenseButton.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [licenseButton.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12],
        [licenseButton.heightAnchor constraintEqualToConstant:46],
    ]];
}

- (void)appendTitle:(NSString *)title body:(NSString *)body to:(NSMutableAttributedString *)out {
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
    ps.lineSpacing = 4;
    ps.paragraphSpacing = 8;
    [out appendAttributedString:[[NSAttributedString alloc] initWithString:[title stringByAppendingString:@"\n"]
                                                               attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold],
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

- (NSAttributedString *)buildNotice {
    NSMutableAttributedString *out = [[NSMutableAttributedString alloc] init];
    [self appendTitle:@"开源技术与许可声明"
                 body:@"「随心下」是开源项目「云析 YunX」的 iOS 纯 Objective-C 移植与修改版本。以下列明本应用使用的开源技术、版权归属与许可要求："
                   to:out];

    [self appendTitle:@"1. 云析 YunX（本应用基于的开源项目）"
                 body:@"版权 / 作者：CYQawa / YunX 项目及贡献者\n项目地址（Android）：https://github.com/CYQawa/YunX\n本项目参考的 iOS 版为其 SwiftUI 移植版（与 Android 版同一 AGPL-3.0 许可）\n许可：GNU Affero General Public License v3.0 or later（AGPL-3.0-or-later）\n\n移植并修改的模块：\n• 9 个网盘解析器：夸克 / UC / 123 云盘 / 百度网盘 / 115 网盘 / 光鸭云盘 / 139（和彩云）/ 迅雷 / 蓝奏云\n• 7 个视频 / 图集解析器：抖音 / 快手 / 微博 / AcFun / 哔哩哔哩 / 小红书 / Pixiv，含无界面 WKWebView 与提取脚本、Cookie 校验逻辑\n• 账号网页登录、手动 Cookie 登录（Keychain 存储）\n• 分享浏览页、视频结果页、账号页、解析页的界面与交互设计，以及数据模型、链接识别\n• 多线程分片下载 / 断点续传 / DASH 合轨 / HLS 分片合并等下载设计\n• 文本 / JSON / CRC32 / 139 加解密等工具函数\n\n修改说明：上述模块已用 Objective-C + UIKit 重写（原项目为 Swift/SwiftUI 与 Kotlin/Jetpack Compose），并新增 / 调整了相册自动保存、动图实况照片合成与保存、开屏公益广告、应用反馈与赞赏、直链探测下载、点击即下载等逻辑。\n\n按 AGPL-3.0 要求：本修改版同样以 AGPL-3.0-or-later 发布；完整对应源码随安装包一并提供（「随心下-ObjC版源码.zip」），任何再分发或修改后提供网络服务的行为均须继续遵循 AGPL-3.0（提供完整对应源码并保留本署名与许可声明）。"
                   to:out];

    [self appendTitle:@"2. 其他提及但未包含代码的项目"
                 body:@"• aria2（GPL-2.0-or-later）：仅在说明文案里借用 -s / -x 参数语义来描述「分片连接数」，本应用未包含其任何代码。\n• yt-dlp（Unlicense）：早期版本的可选 yt-dlp 解析服务端为独立 Python 服务、不在 App 内，当前版本 App 已不再调用。"
                   to:out];

    [self appendTitle:@"2.1 音乐功能说明"
                 body:@"本应用的音乐搜索、分享链接解析、在线播放与下载均在本机内直接调用各平台公开接口完成（网易云音乐 / QQ 音乐 / 酷狗音乐 / 酷我音乐 / 咪咕音乐），不依赖任何外部服务器，也未包含 go-music-dl 或其他第三方服务端代码。歌曲、歌词与封面的版权归各音乐平台及权利人所有，仅供个人学习交流使用。"
                   to:out];

    [self appendTitle:@"3. 系统框架"
                 body:@"UIKit、Foundation、AVFoundation、CoreMedia、AVKit、WebKit、Security、Photos、ImageIO、QuartzCore、CoreGraphics 等均为 Apple iOS 系统框架，随系统提供，不属于本应用再分发的开源组件。"
                   to:out];

    [self appendTitle:@"4. 内容与素材"
                 body:@"• 开屏公益海报来自「中国文明网 · 新时代网络文明公益广告」专题（竖版平面作品），供公众公益使用，版权归原制作机构所有，本应用仅作公益展示。\n• 开屏公益寻亲信息来自宝贝回家寻子网（baobeihuijia.com）公益寻亲信息（接口由起零数据提供），仅供公益寻人传播，请勿改动、商用或用于营销；相关权益归宝贝回家寻子网及权利人所有。\n• 本应用仅供学习交流，所解析内容的版权归原作者及平台所有，请遵守各平台用户协议。"
                   to:out];

    [self appendTitle:@"5. 许可全文"
                 body:@"点击下方按钮可查看 GNU AGPL-3.0 完整许可文本（随包附带 LICENSE-AGPL-3.0.txt）。"
                   to:out];

    // 项目链接可点击
    NSRange linkRange = [[out string] rangeOfString:kYXLicenseSourceURL];
    if (linkRange.location != NSNotFound) {
        [out addAttribute:NSLinkAttributeName value:kYXLicenseSourceURL range:linkRange];
    }
    return out;
}

- (void)onShowFullLicense {
    [self.navigationController pushViewController:[YXLicenseTextViewController new] animated:YES];
}

- (BOOL)textView:(UITextView *)textView shouldInteractWithURL:(NSURL *)URL inRange:(NSRange)characterRange interaction:(UITextItemInteraction)interaction {
    if (URL) [[UIApplication sharedApplication] openURL:URL options:@{} completionHandler:nil];
    return NO;
}

@end
