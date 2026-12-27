//
//  YXResolveViewController.m
//  随心下 —— 解析页：粘贴链接 → 自动识别 →
//    · 网盘分享（夸克 / UC / 123 / 百度 / 115 / 光鸭 / 139 / 迅雷 / 蓝奏）→ 打开分享 → 分享浏览页
//    · 视频平台（抖音 / 快手 / 微博 / AcFun / B站 / 小红书 / Pixiv）→ 解析 → 视频结果页
//    · 其它任意链接 → 当作直链探测文件名 / 大小 → 直接按默认线程下载
//

#import "YXResolveViewController.h"
#import "YXResultViewController.h"
#import "YXShareBrowserViewController.h"
#import "YXVideoResultViewController.h"
#import "YXMusicViewController.h"
#import "YXMusicApi.h"
#import "YXAccountStore.h"
#import "YXDownloadManager.h"
#import "YXDrives.h"
#import "YXVideoParsers.h"
#import "YXApi.h"
#import "YXUI.h"
#import "YXUtil.h"

static NSString *const kHistoryKey = @"resolveHistory";
static const NSUInteger kHistoryMax = 30;
static const NSUInteger kHistoryShow = 8;

@interface YXResolveViewController () <UITextViewDelegate>

@property (nonatomic, strong) UITextView *inputView;
@property (nonatomic, strong) UILabel *placeholderLabel;
@property (nonatomic, strong) UIView *pwdContainer;
@property (nonatomic, strong) UITextField *pwdField;
@property (nonatomic, strong) UILabel *detectLabel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *parseButton;
@property (nonatomic, strong) UIButton *directButton;
@property (nonatomic, strong) UIButton *pasteButton;
@property (nonatomic, strong) UIButton *clearButton;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UIStackView *historySection;
@property (nonatomic, strong) UIStackView *historyList;
@property (nonatomic, assign) BOOL busy;

@end

@implementation YXResolveViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.title = @"解析";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.navigationController.navigationBar.prefersLargeTitles = YES;
    [self buildUI];
    [self reloadHistoryUI];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.navigationController.navigationBar.prefersLargeTitles = YES;
}

#pragma mark - 界面

- (void)buildUI {
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    scroll.alwaysBounceVertical = YES;
    [self.view addSubview:scroll];

    UIStackView *stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 14;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:8],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.leadingAnchor constant:18],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.trailingAnchor constant:-18],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-28],
    ]];

    // 顶部说明：使用原生大标题（导航栏「解析」），内容区只保留一行简短说明
    UILabel *subtitle = [UILabel new];
    subtitle.text = @"粘贴链接 · 预览选清晰度 · 多线程下载";
    subtitle.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    subtitle.textColor = [UIColor secondaryLabelColor];
    [stack addArrangedSubview:subtitle];
    [stack setCustomSpacing:12 afterView:subtitle];

    // 输入卡片
    UIView *card = [UIView new];
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 20;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    [stack addArrangedSubview:card];

    self.inputView = [UITextView new];
    self.inputView.translatesAutoresizingMaskIntoConstraints = NO;
    self.inputView.backgroundColor = [UIColor clearColor];
    self.inputView.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    self.inputView.textColor = [UIColor labelColor];
    self.inputView.delegate = self;
    self.inputView.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.inputView.autocorrectionType = UITextAutocorrectionTypeNo;
    self.inputView.keyboardType = UIKeyboardTypeDefault;
    self.inputView.textContainerInset = UIEdgeInsetsMake(14, 12, 14, 12);
    [card addSubview:self.inputView];

    self.placeholderLabel = [UILabel new];
    self.placeholderLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.placeholderLabel.text = @"粘贴网盘 / 视频 / 音乐链接或整段分享文案";
    self.placeholderLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    self.placeholderLabel.textColor = [UIColor placeholderTextColor];
    self.placeholderLabel.numberOfLines = 2;
    self.placeholderLabel.userInteractionEnabled = NO;
    [card addSubview:self.placeholderLabel];

    // 识别结果
    self.detectLabel = [UILabel new];
    self.detectLabel.text = @"";
    self.detectLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    self.detectLabel.textColor = [UIColor secondaryLabelColor];
    self.detectLabel.numberOfLines = 0;
    [stack addArrangedSubview:self.detectLabel];

    // 提取码
    self.pwdContainer = [UIView new];
    self.pwdContainer.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    self.pwdContainer.layer.cornerRadius = 12;
    self.pwdContainer.layer.cornerCurve = kCACornerCurveContinuous;
    self.pwdContainer.hidden = YES;
    [stack addArrangedSubview:self.pwdContainer];

    UIImageView *keyIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"key.fill"]];
    keyIcon.translatesAutoresizingMaskIntoConstraints = NO;
    keyIcon.tintColor = [UIColor secondaryLabelColor];
    [self.pwdContainer addSubview:keyIcon];

    self.pwdField = [UITextField new];
    self.pwdField.translatesAutoresizingMaskIntoConstraints = NO;
    self.pwdField.placeholder = @"提取码（链接里没有就手动填，没有可不填）";
    self.pwdField.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    self.pwdField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.pwdField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.pwdField.returnKeyType = UIReturnKeyGo;
    [self.pwdField addTarget:self action:@selector(onParse) forControlEvents:UIControlEventEditingDidEndOnExit];
    [self.pwdContainer addSubview:self.pwdField];

    [NSLayoutConstraint activateConstraints:@[
        [self.inputView.topAnchor constraintEqualToAnchor:card.topAnchor constant:4],
        [self.inputView.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:4],
        [self.inputView.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-4],
        [self.inputView.heightAnchor constraintEqualToConstant:120],
        [self.inputView.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-2],
        [self.placeholderLabel.topAnchor constraintEqualToAnchor:card.topAnchor constant:17],
        [self.placeholderLabel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:17],
        [self.placeholderLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-17],

        [keyIcon.leadingAnchor constraintEqualToAnchor:self.pwdContainer.leadingAnchor constant:14],
        [keyIcon.centerYAnchor constraintEqualToAnchor:self.pwdContainer.centerYAnchor],
        [keyIcon.widthAnchor constraintEqualToConstant:20],
        [self.pwdField.leadingAnchor constraintEqualToAnchor:keyIcon.trailingAnchor constant:8],
        [self.pwdField.trailingAnchor constraintEqualToAnchor:self.pwdContainer.trailingAnchor constant:-12],
        [self.pwdField.topAnchor constraintEqualToAnchor:self.pwdContainer.topAnchor constant:6],
        [self.pwdField.bottomAnchor constraintEqualToAnchor:self.pwdContainer.bottomAnchor constant:-6],
        [self.pwdContainer.heightAnchor constraintEqualToConstant:48],
    ]];

    // 粘贴 / 清空
    UIStackView *toolRow = [UIStackView new];
    toolRow.axis = UILayoutConstraintAxisHorizontal;
    toolRow.spacing = 8;

    self.pasteButton = [self smallButtonWithTitle:@"从剪贴板粘贴" action:@selector(onPaste)];
    self.clearButton = [self smallButtonWithTitle:@"清空" action:@selector(onClear)];
    [toolRow addArrangedSubview:self.pasteButton];
    [toolRow addArrangedSubview:self.clearButton];
    UIView *spacer = [UIView new];
    [spacer setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [toolRow addArrangedSubview:spacer];
    [stack addArrangedSubview:toolRow];

    // 开始解析
    self.parseButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.parseButton setTitle:@"开始解析" forState:UIControlStateNormal];
    [self.parseButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [self.parseButton setTitleColor:[[UIColor whiteColor] colorWithAlphaComponent:0.6] forState:UIControlStateDisabled];
    self.parseButton.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    self.parseButton.backgroundColor = YXAccentColor();
    self.parseButton.layer.cornerRadius = 14;
    self.parseButton.layer.cornerCurve = kCACornerCurveContinuous;
    [self.parseButton.heightAnchor constraintEqualToConstant:50].active = YES;
    [self.parseButton addTarget:self action:@selector(onParse) forControlEvents:UIControlEventTouchUpInside];
    [stack addArrangedSubview:self.parseButton];

    // 直链下载
    self.directButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.directButton setTitle:@"直链下载（探测文件名 / 大小）" forState:UIControlStateNormal];
    [self.directButton setTitleColor:YXAccentColor() forState:UIControlStateNormal];
    self.directButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    self.directButton.backgroundColor = [UIColor tertiarySystemFillColor];
    self.directButton.layer.cornerRadius = 14;
    self.directButton.layer.cornerCurve = kCACornerCurveContinuous;
    [self.directButton.heightAnchor constraintEqualToConstant:46].active = YES;
    [self.directButton addTarget:self action:@selector(onDirect) forControlEvents:UIControlEventTouchUpInside];
    [stack addArrangedSubview:self.directButton];

    // 状态行
    UIStackView *statusRow = [UIStackView new];
    statusRow.axis = UILayoutConstraintAxisHorizontal;
    statusRow.spacing = 8;
    statusRow.alignment = UIStackViewAlignmentCenter;
    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.hidesWhenStopped = YES;
    [statusRow addArrangedSubview:self.spinner];
    self.statusLabel = [UILabel new];
    self.statusLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.statusLabel.textColor = [UIColor secondaryLabelColor];
    self.statusLabel.numberOfLines = 0;
    [statusRow addArrangedSubview:self.statusLabel];
    [stack addArrangedSubview:statusRow];
    [stack setCustomSpacing:18 afterView:statusRow];

    // 最近解析
    self.historySection = [UIStackView new];
    self.historySection.axis = UILayoutConstraintAxisVertical;
    self.historySection.spacing = 8;
    self.historySection.hidden = YES;
    [stack addArrangedSubview:self.historySection];

    UIStackView *histHeader = [UIStackView new];
    histHeader.axis = UILayoutConstraintAxisHorizontal;
    histHeader.alignment = UIStackViewAlignmentCenter;
    UILabel *histTitle = [UILabel new];
    histTitle.text = @"最近解析";
    histTitle.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    histTitle.textColor = [UIColor secondaryLabelColor];
    [histHeader addArrangedSubview:histTitle];
    UIView *histSpacer = [UIView new];
    [histSpacer setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [histHeader addArrangedSubview:histSpacer];
    UIButton *clearHistory = [UIButton buttonWithType:UIButtonTypeSystem];
    [clearHistory setTitle:@"清空" forState:UIControlStateNormal];
    [clearHistory setTitleColor:YXAccentColor() forState:UIControlStateNormal];
    clearHistory.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    [clearHistory addTarget:self action:@selector(onClearHistory) forControlEvents:UIControlEventTouchUpInside];
    [histHeader addArrangedSubview:clearHistory];
    [self.historySection addArrangedSubview:histHeader];

    UIView *histCard = [UIView new];
    histCard.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    histCard.layer.cornerRadius = 16;
    histCard.layer.cornerCurve = kCACornerCurveContinuous;
    [self.historySection addArrangedSubview:histCard];

    self.historyList = [UIStackView new];
    self.historyList.translatesAutoresizingMaskIntoConstraints = NO;
    self.historyList.axis = UILayoutConstraintAxisVertical;
    self.historyList.spacing = 0;
    [histCard addSubview:self.historyList];
    [NSLayoutConstraint activateConstraints:@[
        [self.historyList.topAnchor constraintEqualToAnchor:histCard.topAnchor constant:4],
        [self.historyList.leadingAnchor constraintEqualToAnchor:histCard.leadingAnchor constant:8],
        [self.historyList.trailingAnchor constraintEqualToAnchor:histCard.trailingAnchor constant:-8],
        [self.historyList.bottomAnchor constraintEqualToAnchor:histCard.bottomAnchor constant:-4],
    ]];

    // 支持范围：用轻量分组卡片 + SF Symbols 分行，替代原大段密排文字
    UILabel *hintTitle = [UILabel new];
    hintTitle.text = @"支持范围";
    hintTitle.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    hintTitle.textColor = [UIColor secondaryLabelColor];
    [stack addArrangedSubview:hintTitle];
    [stack setCustomSpacing:8 afterView:hintTitle];

    UIView *hintCard = [UIView new];
    hintCard.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    hintCard.layer.cornerRadius = 16;
    hintCard.layer.cornerCurve = kCACornerCurveContinuous;
    [stack addArrangedSubview:hintCard];

    UIStackView *infoStack = [UIStackView new];
    infoStack.translatesAutoresizingMaskIntoConstraints = NO;
    infoStack.axis = UILayoutConstraintAxisVertical;
    infoStack.spacing = 14;
    [hintCard addSubview:infoStack];
    [NSLayoutConstraint activateConstraints:@[
        [infoStack.topAnchor constraintEqualToAnchor:hintCard.topAnchor constant:16],
        [infoStack.leadingAnchor constraintEqualToAnchor:hintCard.leadingAnchor constant:16],
        [infoStack.trailingAnchor constraintEqualToAnchor:hintCard.trailingAnchor constant:-16],
        [infoStack.bottomAnchor constraintEqualToAnchor:hintCard.bottomAnchor constant:-16],
    ]];

    NSArray<NSDictionary *> *infos = @[
        @{@"icon": @"music.note", @"title": @"音乐", @"desc": @"网易云、QQ 音乐、酷我分享链接可直接解析；也可在「音乐」页搜索播放与下载。"},
        @{@"icon": @"folder", @"title": @"网盘", @"desc": @"支持夸克、UC、123、百度、115、139、迅雷等网盘，浏览目录后多选下载。"},
        @{@"icon": @"play.rectangle", @"title": @"视频", @"desc": @"抖音、快手、微博、B站、小红书等平台，解析后按清晰度点击即下载。"},
        @{@"icon": @"link", @"title": @"直链", @"desc": @"任意文件链接，自动探测文件名、大小与分片支持后按默认线程数下载。"},
        @{@"icon": @"person.crop.circle", @"title": @"账号", @"desc": @"需要登录的平台在「账号」页登录，Cookie 只保存在本机钥匙串。"},
        @{@"icon": @"gearshape", @"title": @"线程", @"desc": @"在「设置 › 下载 › 默认线程数」统一调整，所有下载都严格按你的设置执行。"},
    ];
    for (NSDictionary *info in infos) {
        UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:info[@"icon"]]];
        icon.translatesAutoresizingMaskIntoConstraints = NO;
        icon.tintColor = YXAccentColor();
        icon.contentMode = UIViewContentModeCenter;
        [icon.widthAnchor constraintEqualToConstant:22].active = YES;
        [icon.heightAnchor constraintEqualToConstant:22].active = YES;
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightMedium];
        icon.preferredSymbolConfiguration = cfg;

        UILabel *t = [UILabel new];
        t.text = info[@"title"];
        t.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        t.textColor = [UIColor labelColor];

        UILabel *d = [UILabel new];
        d.text = info[@"desc"];
        d.numberOfLines = 0;
        d.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
        d.textColor = [UIColor secondaryLabelColor];

        UIStackView *textStack = [UIStackView new];
        textStack.axis = UILayoutConstraintAxisVertical;
        textStack.spacing = 2;
        [textStack addArrangedSubview:t];
        [textStack addArrangedSubview:d];

        UIStackView *row = [UIStackView new];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.alignment = UIStackViewAlignmentTop;
        row.spacing = 12;
        [row addArrangedSubview:icon];
        [row addArrangedSubview:textStack];
        [infoStack addArrangedSubview:row];
    }
}

- (UIButton *)smallButtonWithTitle:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:YXAccentColor() forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    button.backgroundColor = [UIColor tertiarySystemFillColor];
    button.contentEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 14);
    button.layer.cornerRadius = 10;
    button.layer.cornerCurve = kCACornerCurveContinuous;
    [button.heightAnchor constraintEqualToConstant:36].active = YES;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

#pragma mark - 输入交互

- (void)onPaste {
    NSString *text = [UIPasteboard generalPasteboard].string;
    if (text.length == 0) {
        YXShowAlert(self, @"剪贴板是空的", @"先复制一条分享链接或直链，再回来粘贴");
        return;
    }
    self.inputView.text = text;
    [self textViewDidChange:self.inputView];
}

- (void)onClear {
    self.inputView.text = @"";
    self.pwdField.text = @"";
    [self textViewDidChange:self.inputView];
    if (!self.busy) [self setBusy:NO message:@""];
}

- (void)textViewDidChange:(UITextView *)textView {
    self.placeholderLabel.hidden = textView.text.length > 0;
    [self updateDetection];
}

- (void)updateDetection {
    NSString *text = YXTrim(self.inputView.text ?: @"");
    if (text.length == 0) {
        self.detectLabel.text = @"";
        self.pwdContainer.hidden = YES;
        return;
    }
    NSString *musicURL = [YXMusicApi firstURLInText:text];
    if (musicURL.length && [YXMusicApi isMusicLinkURL:musicURL]) {
        self.detectLabel.text = @"识别为 音乐链接 · 解析后可直接播放 / 下载";
        self.detectLabel.textColor = YXAccentColor();
        self.pwdContainer.hidden = YES;
        return;
    }
    YXDetectedLink *link = [YXLinkDetector detect:text];
    if (!link) {
        self.detectLabel.text = @"暂未识别到支持的链接（需包含 http(s) 网址）";
        self.detectLabel.textColor = [UIColor secondaryLabelColor];
        self.pwdContainer.hidden = YES;
        return;
    }
    BOOL unavailable = (link.kind == YXDetectedKindShare && !YXSharePlatformAvailable(link.share.platform));
    if (unavailable) {
        self.detectLabel.text = [NSString stringWithFormat:@"识别为 %@ · 即将支持", [link displayName]];
        self.detectLabel.textColor = [UIColor systemOrangeColor];
    } else if (link.kind == YXDetectedKindYtdlp) {
        self.detectLabel.text = [NSString stringWithFormat:@"识别为 %@ · 非内置平台，将按直链探测下载", [link displayName]];
        self.detectLabel.textColor = [UIColor systemOrangeColor];
    } else {
        self.detectLabel.text = [NSString stringWithFormat:@"识别为 %@", [link displayName]];
        self.detectLabel.textColor = YXAccentColor();
    }
    BOOL needsPwd = (link.kind == YXDetectedKindShare && link.share.pwd.length == 0);
    self.pwdContainer.hidden = !needsPwd;
}

- (void)setBusy:(BOOL)busy message:(NSString *)message {
    self.busy = busy;
    self.parseButton.enabled = !busy;
    self.directButton.enabled = !busy;
    self.parseButton.alpha = busy ? 0.6 : 1.0;
    if (message != nil) self.statusLabel.text = message;
    if (busy) [self.spinner startAnimating]; else [self.spinner stopAnimating];
}

#pragma mark - 解析

- (void)onParse {
    [self.view endEditing:YES];
    NSString *text = YXTrim(self.inputView.text ?: @"");
    if (text.length == 0) {
        YXShowAlert(self, @"请先粘贴链接", @"把网盘分享链接、视频链接或整段分享文案粘贴到输入框");
        return;
    }
    if (self.busy) return;
    NSString *musicURL = [YXMusicApi firstURLInText:text];
    if (musicURL.length && [YXMusicApi isMusicLinkURL:musicURL]) {
        [self startMusicParse:musicURL text:text];
        return;
    }
    YXDetectedLink *link = [YXLinkDetector detect:text];
    if (!link) {
        YXShowAlert(self, @"没有识别到链接", @"请粘贴包含 http(s) 链接的分享文案");
        return;
    }

    if (link.kind == YXDetectedKindShare) {
        [self startShareParse:link text:text];
    } else if (link.kind == YXDetectedKindVideo) {
        [self startVideoParse:link text:text];
    } else {
        // 非内置平台的网页链接：不再依赖外部 yt-dlp 服务，直接按直链探测下载（是文件就下，是网页就提示）
        [self probeAndDownloadDirect:link.url];
    }
}

/// 网盘分享：openShare → 分享浏览页
- (void)startShareParse:(YXDetectedLink *)link text:(NSString *)text {
    YXParsedShare *share = link.share;
    if (!YXSharePlatformAvailable(share.platform)) {
        YXShowAlert(self, @"暂不支持", [NSString stringWithFormat:@"%@ 暂不支持解析，敬请期待", YXSharePlatformName(share.platform)]);
        return;
    }
    NSString *pwd = share.pwd.length ? share.pwd : YXTrim(self.pwdField.text ?: @"");
    if (pwd.length) share.pwd = pwd;
    NSString *platformName = YXSharePlatformName(share.platform);
    [self setBusy:YES message:[NSString stringWithFormat:@"正在打开 %@ 分享…", platformName]];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        id<YXShareResolver> resolver = YXResolverForPlatform(share.platform, &error);
        YXShareSession *session = nil;
        if (resolver) {
            NSString *cookie = [[YXAccountStore shared] cookieForKey:YXAccountStorageKey(NO, share.platform)] ?: @"";
            session = [resolver openShare:share cookie:cookie error:&error];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            [s setBusy:NO message:nil];
            if (!session) {
                YXShowAlert(s, @"打开分享失败", error.localizedDescription.length ? error.localizedDescription : @"请检查分享链接是否有效");
                return;
            }
            [s addHistoryWithText:text title:session.title.length ? session.title : platformName platformName:platformName];
            YXShareBrowserViewController *vc = [[YXShareBrowserViewController alloc] initWithSession:session resolver:resolver];
            [s.navigationController pushViewController:vc animated:YES];
        });
    });
}

/// 内置视频平台：解析 → 视频结果页
- (void)startVideoParse:(YXDetectedLink *)link text:(NSString *)text {
    NSString *platformName = YXVideoPlatformName(link.videoPlatform);
    [self setBusy:YES message:[NSString stringWithFormat:@"正在解析 %@ 链接…", platformName]];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *cookie = [[YXAccountStore shared] cookieForKey:YXAccountStorageKey(YES, link.videoPlatform)] ?: @"";
        NSError *error = nil;
        YXVideoResult *result = YXParseVideo(link, cookie, &error);
        if (result && result.medias.count == 0) {
            result = nil;
            error = YXVideoError(YXVideoErrorKindUnknown, @"没有解析到可下载的媒体");
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            [s setBusy:NO message:nil];
            if (!result) {
                NSString *message = error.localizedDescription.length ? error.localizedDescription : @"解析失败，请稍后重试";
                YXShowAlert(s, [NSString stringWithFormat:@"%@ 解析失败", platformName], message);
                return;
            }
            NSString *title = result.title.length ? result.title : result.author;
            [s addHistoryWithText:text title:title platformName:platformName];
            YXVideoResultViewController *vc = [[YXVideoResultViewController alloc] initWithResult:result];
            [s.navigationController pushViewController:vc animated:YES];
        });
    });
}

#pragma mark - 音乐（本机内置解析）

- (void)startMusicParse:(NSString *)url text:(NSString *)text {
    [self setBusy:YES message:@"正在解析音乐链接…"];
    __weak typeof(self) weakSelf = self;
    [YXMusicApi parseMusicLink:url completion:^(NSArray<NSDictionary *> *songs, NSString *title, NSString *error) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        [s setBusy:NO message:nil];
        if (error.length || songs.count == 0) {
            YXShowAlert(s, @"音乐链接解析失败", error.length ? error : @"没有解析到歌曲，请切到底部「音乐」页搜索歌名");
            return;
        }
        [s addHistoryWithText:text title:title.length ? title : @"音乐" platformName:@"音乐"];
        YXMusicViewController *vc = [[YXMusicViewController alloc] initWithSongs:songs title:title autoPlay:(songs.count == 1)];
        [s.navigationController pushViewController:vc animated:YES];
    }];
}

#pragma mark - 直链下载

- (void)onDirect {
    [self.view endEditing:YES];
    NSString *url = [YXApi firstURLInText:self.inputView.text];
    if (!url) {
        YXShowAlert(self, @"请先粘贴直链", @"在输入框里粘贴 http(s) 文件 / 视频直链，再点「直链下载」");
        return;
    }
    [self probeAndDownloadDirect:url];
}

- (void)probeAndDownloadDirect:(NSString *)url {
    [self setBusy:YES message:@"正在探测直链（文件名 / 大小 / 是否支持分片）…"];
    __weak typeof(self) weakSelf = self;
    [[YXDownloadManager shared] probeURL:url completion:^(NSDictionary *info, NSString *errorMessage) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf setBusy:NO message:nil];
        if (errorMessage.length) {
            NSString *tips = [NSString stringWithFormat:@"%@\n\n如果这是网盘分享或视频平台链接，请点「开始解析」；如果是网页链接且无法直接下载，请复制实际的文件直链再试。", errorMessage];
            YXShowAlert(strongSelf, @"无法直接下载", tips);
            return;
        }
        [strongSelf confirmDirectDownload:url info:info];
    }];
}

- (void)confirmDirectDownload:(NSString *)url info:(NSDictionary *)info {
    NSString *name = YXStringify(info[@"fileName"], @"download");
    long long size = [info[@"size"] longLongValue];
    BOOL acceptsRanges = [info[@"acceptsRanges"] boolValue];
    // 点击即下载：不弹线程选择框，直接用「设置 › 下载 › 默认线程数」
    NSString *finalName = [name isEqualToString:@"download"]
        ? [NSString stringWithFormat:@"direct_%lld.bin", (long long)[[NSDate date] timeIntervalSince1970]]
        : name;
    NSInteger threads = YXDefaultDownloadThreads();
    [[YXDownloadManager shared] startTaskWithURL:url
                                        fileName:finalName
                                      totalBytes:size
                                          source:@"直链"
                                         threads:threads
                                        audioURL:nil
                                       audioSize:0
                                         headers:nil
                                    audioHeaders:nil];
    YXShowToast(self, [NSString stringWithFormat:@"已加入下载：%@（默认 %ld 线程，分片：%@）", finalName, (long)threads, acceptsRanges ? @"支持 Range" : @"单线程"]);
}

#pragma mark - 解析历史

- (NSArray<NSDictionary *> *)historyEntries {
    NSArray *raw = [[NSUserDefaults standardUserDefaults] arrayForKey:kHistoryKey];
    if (![raw isKindOfClass:[NSArray class]]) return @[];
    NSMutableArray *list = [NSMutableArray array];
    for (id item in raw) if ([item isKindOfClass:[NSDictionary class]]) [list addObject:item];
    return list;
}

- (void)addHistoryWithText:(NSString *)text title:(NSString *)title platformName:(NSString *)platformName {
    NSMutableArray *list = [[self historyEntries] mutableCopy];
    [list filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *item, NSDictionary *bindings) {
        return ![item[@"text"] isEqual:text];
    }]];
    [list insertObject:@{
        @"text": text ?: @"",
        @"title": title ?: @"",
        @"platform": platformName ?: @"",
        @"date": @([[NSDate date] timeIntervalSince1970]),
    } atIndex:0];
    if (list.count > kHistoryMax) [list removeObjectsInRange:NSMakeRange(kHistoryMax, list.count - kHistoryMax)];
    [[NSUserDefaults standardUserDefaults] setObject:list forKey:kHistoryKey];
    [self reloadHistoryUI];
}

- (void)onClearHistory {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kHistoryKey];
    [self reloadHistoryUI];
}

- (NSString *)relativeTime:(NSTimeInterval)timestamp {
    NSTimeInterval delta = [[NSDate date] timeIntervalSince1970] - timestamp;
    if (delta < 60) return @"刚刚";
    if (delta < 3600) return [NSString stringWithFormat:@"%ld 分钟前", (long)(delta / 60)];
    if (delta < 86400) return [NSString stringWithFormat:@"%ld 小时前", (long)(delta / 3600)];
    if (delta < 7 * 86400) return [NSString stringWithFormat:@"%ld 天前", (long)(delta / 86400)];
    return YXFormatDate((long long)timestamp);
}

- (void)replaceHistoryRowViews {
    for (UIView *v in self.historyList.arrangedSubviews) {
        [self.historyList removeArrangedSubview:v];
        [v removeFromSuperview];
    }
}

- (void)reloadHistoryUI {
    NSArray<NSDictionary *> *entries = [self historyEntries];
    [self replaceHistoryRowViews];
    self.historySection.hidden = (entries.count == 0);
    if (entries.count == 0) return;
    NSUInteger count = MIN(entries.count, kHistoryShow);
    __weak typeof(self) weakSelf = self;
    for (NSUInteger i = 0; i < count; i++) {
        NSDictionary *entry = entries[i];
        if (i > 0) {
            UIView *sep = [UIView new];
            sep.backgroundColor = [UIColor separatorColor];
            sep.translatesAutoresizingMaskIntoConstraints = NO;
            [sep.heightAnchor constraintEqualToConstant:0.5].active = YES;
            [self.historyList addArrangedSubview:sep];
        }
        UIView *row = [UIView new];
        row.translatesAutoresizingMaskIntoConstraints = NO;

        UILabel *titleLabel = [UILabel new];
        titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        NSString *title = YXStringify(entry[@"title"], @"");
        NSString *platform = YXStringify(entry[@"platform"], @"");
        titleLabel.text = title.length ? title : platform;
        titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
        titleLabel.numberOfLines = 1;
        [row addSubview:titleLabel];

        UILabel *subLabel = [UILabel new];
        subLabel.translatesAutoresizingMaskIntoConstraints = NO;
        double ts = [entry[@"date"] doubleValue];
        subLabel.text = [NSString stringWithFormat:@"%@ · %@", platform, [self relativeTime:ts]];
        subLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
        subLabel.textColor = [UIColor secondaryLabelColor];
        [row addSubview:subLabel];

        UIButton *tap = [UIButton buttonWithType:UIButtonTypeCustom];
        tap.translatesAutoresizingMaskIntoConstraints = NO;
        tap.tag = (NSInteger)i;
        [tap addTarget:self action:@selector(onHistoryTapped:) forControlEvents:UIControlEventTouchUpInside];
        [row addSubview:tap];

        UIButton *menu = [UIButton buttonWithType:UIButtonTypeSystem];
        menu.translatesAutoresizingMaskIntoConstraints = NO;
        [menu setImage:[UIImage systemImageNamed:@"ellipsis"] forState:UIControlStateNormal];
        menu.tintColor = [UIColor secondaryLabelColor];
        menu.showsMenuAsPrimaryAction = YES;
        NSString *entryText = YXStringify(entry[@"text"], @"");
        UIAction *copy = [UIAction actionWithTitle:@"复制链接" image:[UIImage systemImageNamed:@"doc.on.doc"] identifier:nil handler:^(UIAction *a) {
            [UIPasteboard generalPasteboard].string = entryText;
        }];
        UIAction *remove = [UIAction actionWithTitle:@"删除" image:[UIImage systemImageNamed:@"trash"] identifier:nil handler:^(UIAction *a) {
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            NSMutableArray *list = [[s historyEntries] mutableCopy];
            for (NSUInteger k = 0; k < list.count; k++) {
                if ([list[k][@"text"] isEqual:entry[@"text"]]) { [list removeObjectAtIndex:k]; break; }
            }
            [[NSUserDefaults standardUserDefaults] setObject:list forKey:kHistoryKey];
            [s reloadHistoryUI];
        }];
        remove.attributes = UIMenuElementAttributesDestructive;
        menu.menu = [UIMenu menuWithChildren:@[copy, remove]];
        [row addSubview:menu];

        [NSLayoutConstraint activateConstraints:@[
            [row.heightAnchor constraintGreaterThanOrEqualToConstant:58],
            [titleLabel.topAnchor constraintEqualToAnchor:row.topAnchor constant:9],
            [titleLabel.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:10],
            [titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:menu.leadingAnchor constant:-6],
            [subLabel.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:2],
            [subLabel.leadingAnchor constraintEqualToAnchor:titleLabel.leadingAnchor],
            [subLabel.bottomAnchor constraintEqualToAnchor:row.bottomAnchor constant:-9],
            [tap.topAnchor constraintEqualToAnchor:row.topAnchor],
            [tap.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
            [tap.trailingAnchor constraintEqualToAnchor:menu.leadingAnchor],
            [tap.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
            [menu.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-4],
            [menu.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [menu.widthAnchor constraintEqualToConstant:40],
            [menu.heightAnchor constraintEqualToConstant:44],
        ]];
        [self.historyList addArrangedSubview:row];
    }
}

- (void)onHistoryTapped:(UIButton *)sender {
    NSArray<NSDictionary *> *entries = [self historyEntries];
    NSInteger index = sender.tag;
    if (index < 0 || index >= (NSInteger)entries.count) return;
    NSString *text = YXStringify(entries[(NSUInteger)index][@"text"], @"");
    if (text.length == 0) return;
    self.inputView.text = text;
    self.pwdField.text = @"";
    [self textViewDidChange:self.inputView];
    [self onParse];
}


@end