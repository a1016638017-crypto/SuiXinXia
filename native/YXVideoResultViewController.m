//
//  YXVideoResultViewController.m
//  随心下 —— 视频 / 图集解析结果页（移植自云析 iOS 的 VideoResultView.swift）
//

#import "YXVideoResultViewController.h"
#import "YXRemoteImage.h"
#import "YXDownloadManager.h"
#import "YXUI.h"
#import "YXUtil.h"
#import <QuartzCore/QuartzCore.h>
#import <AVKit/AVKit.h>
#import <AVFoundation/AVFoundation.h>

#pragma mark - 全屏图片预览（图集帖预览框点按）

@interface YXImagePreviewViewController : UIViewController
@property (nonatomic, strong) YXVideoMedia *media;
@end

@implementation YXImagePreviewViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];
    UIImageView *iv = [UIImageView new];
    iv.translatesAutoresizingMaskIntoConstraints = NO;
    iv.contentMode = UIViewContentModeScaleAspectFit;
    [self.view addSubview:iv];
    [NSLayoutConstraint activateConstraints:@[
        [iv.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [iv.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [iv.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [iv.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
    ]];
    YXSetRemoteImage(iv, self.media.url, self.media.headers);
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTapped)];
    [self.view addGestureRecognizer:tap];
    UILabel *hint = [UILabel new];
    hint.translatesAutoresizingMaskIntoConstraints = NO;
    hint.text = @"轻点任意位置关闭";
    hint.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    hint.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.75];
    hint.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:hint];
    [NSLayoutConstraint activateConstraints:@[
        [hint.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-16],
        [hint.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [hint.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
    ]];
}

- (void)onTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

@interface YXVideoResultViewController ()
@property (nonatomic, strong) YXVideoResult *result;
@property (nonatomic, strong) NSArray<YXVideoMedia *> *videos;
@property (nonatomic, strong) NSArray<YXVideoMedia *> *images;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *contentStack;
@property (nonatomic, strong) UIImageView *heroImageView;
@property (nonatomic, strong) NSDictionary<NSString *, NSString *> *heroHeaders;
// 顶部内嵌预览播放器（点按封面后直接在卡片里播放）
@property (nonatomic, strong) UIView *previewCard;
@property (nonatomic, strong) AVPlayerViewController *previewPlayerVC;
@property (nonatomic, strong) AVPlayer *previewPlayer;
@property (nonatomic, strong) UIButton *previewTap;
@property (nonatomic, copy) NSArray<UIView *> *previewOverlayViews;
@property (nonatomic, assign) BOOL previewStarted;
@end

@implementation YXVideoResultViewController

- (instancetype)initWithResult:(YXVideoResult *)result {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _result = result;
        _videos = [result videos] ?: @[];
        _images = [result images] ?: @[];
        _heroHeaders = result.medias.firstObject.headers ?: @{};
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    [self buildUI];
    [self populate];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    // 离开页面暂停预览，避免后台继续出声
    if (self.previewPlayer) [self.previewPlayer pause];
}

#pragma mark - 界骨架

- (void)buildUI {
    self.scrollView = [UIScrollView new];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.alwaysBounceVertical = YES;
    self.scrollView.contentInset = UIEdgeInsetsMake(0, 0, 96, 0);
    [self.view addSubview:self.scrollView];

    self.contentStack = [UIStackView new];
    self.contentStack.translatesAutoresizingMaskIntoConstraints = NO;
    self.contentStack.axis = UILayoutConstraintAxisVertical;
    self.contentStack.spacing = 14;
    [self.scrollView addSubview:self.contentStack];

    [NSLayoutConstraint activateConstraints:@[
        [self.scrollView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.contentStack.topAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.topAnchor constant:10],
        [self.contentStack.leadingAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.leadingAnchor constant:16],
        [self.contentStack.trailingAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.trailingAnchor constant:-16],
        [self.contentStack.bottomAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.bottomAnchor constant:-20],
    ]];
}

- (void)populate {
    YXVideoResult *result = self.result;

    // ---- 顶部：可预览的视频（点按播放） ----
    YXVideoMedia *preview = [self previewMedia];
    BOOL canPlay = (preview != nil);

    UIView *previewCard = [UIView new];
    previewCard.translatesAutoresizingMaskIntoConstraints = NO;
    previewCard.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    previewCard.layer.cornerRadius = 20;
    previewCard.layer.cornerCurve = kCACornerCurveContinuous;
    previewCard.clipsToBounds = YES;
    [previewCard.heightAnchor constraintEqualToAnchor:previewCard.widthAnchor multiplier:9.0 / 16.0].active = YES;

    self.heroImageView = [UIImageView new];
    self.heroImageView.translatesAutoresizingMaskIntoConstraints = NO;
    self.heroImageView.contentMode = UIViewContentModeScaleAspectFill;
    self.heroImageView.clipsToBounds = YES;
    self.heroImageView.backgroundColor = [UIColor tertiarySystemFillColor];
    [previewCard addSubview:self.heroImageView];

    NSString *heroURL = result.cover.length ? result.cover : (self.images.firstObject.url ?: @"");
    YXSetRemoteImage(self.heroImageView, heroURL, self.heroHeaders);

    // 内嵌 AVPlayerViewController：点按封面后就在这张卡片里播放预览（原生播放控件 / 全屏 / 拖动进度）
    AVPlayerViewController *pvc = [AVPlayerViewController new];
    pvc.showsPlaybackControls = YES;
    pvc.videoGravity = AVLayerVideoGravityResizeAspect;
    pvc.view.backgroundColor = [UIColor blackColor];
    pvc.view.translatesAutoresizingMaskIntoConstraints = NO;
    pvc.view.hidden = YES;
    [self addChildViewController:pvc];
    [previewCard addSubview:pvc.view];
    [pvc didMoveToParentViewController:self];
    self.previewPlayerVC = pvc;

    UIView *dim = [UIView new];
    dim.translatesAutoresizingMaskIntoConstraints = NO;
    dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.26];
    dim.userInteractionEnabled = NO;
    [previewCard addSubview:dim];

    // 平台角标（左上）
    UIView *chip = [UIView new];
    chip.translatesAutoresizingMaskIntoConstraints = NO;
    chip.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    chip.layer.cornerRadius = 12;
    chip.userInteractionEnabled = NO;
    [previewCard addSubview:chip];
    UIView *dot = [UIView new];
    dot.translatesAutoresizingMaskIntoConstraints = NO;
    dot.backgroundColor = YXVideoPlatformTint(result.platform);
    dot.layer.cornerRadius = 4;
    [chip addSubview:dot];
    UILabel *chipLabel = [self whiteLabel:YXVideoPlatformName(result.platform) font:[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]];
    chipLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [chip addSubview:chipLabel];

    // 中央：播放图标 + 文案
    UIImageSymbolConfiguration *iconCfg = [UIImageSymbolConfiguration configurationWithPointSize:56 weight:UIImageSymbolWeightRegular];
    UIImageView *playIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:(canPlay ? @"play.circle.fill" : @"photo.on.rectangle.angled") withConfiguration:iconCfg]];
    playIcon.translatesAutoresizingMaskIntoConstraints = NO;
    playIcon.tintColor = [UIColor whiteColor];
    playIcon.contentMode = UIViewContentModeScaleAspectFit;
    playIcon.userInteractionEnabled = NO;
    [previewCard addSubview:playIcon];

    NSString *centerText;
    if (canPlay) {
        centerText = preview.quality.length ? [NSString stringWithFormat:@"可预览的视频 · %@", preview.quality] : @"可预览的视频";
    } else {
        centerText = [NSString stringWithFormat:@"图集 · 共 %ld 张图片", (long)self.images.count];
    }
    UILabel *centerLabel = [self whiteLabel:centerText font:[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]];
    centerLabel.translatesAutoresizingMaskIntoConstraints = NO;
    centerLabel.userInteractionEnabled = NO;
    centerLabel.textAlignment = NSTextAlignmentCenter;
    centerLabel.numberOfLines = 2;
    [previewCard addSubview:centerLabel];

    UIButton *previewTap = [UIButton buttonWithType:UIButtonTypeCustom];
    previewTap.translatesAutoresizingMaskIntoConstraints = NO;
    [previewTap addTarget:self action:@selector(onPreviewTapped) forControlEvents:UIControlEventTouchUpInside];
    [previewCard addSubview:previewTap];
    self.previewCard = previewCard;
    self.previewTap = previewTap;
    self.previewOverlayViews = @[dim, chip, playIcon, centerLabel];

    [NSLayoutConstraint activateConstraints:@[
        [self.heroImageView.topAnchor constraintEqualToAnchor:previewCard.topAnchor],
        [self.heroImageView.leadingAnchor constraintEqualToAnchor:previewCard.leadingAnchor],
        [self.heroImageView.trailingAnchor constraintEqualToAnchor:previewCard.trailingAnchor],
        [self.heroImageView.bottomAnchor constraintEqualToAnchor:previewCard.bottomAnchor],
        [dim.topAnchor constraintEqualToAnchor:previewCard.topAnchor],
        [dim.leadingAnchor constraintEqualToAnchor:previewCard.leadingAnchor],
        [dim.trailingAnchor constraintEqualToAnchor:previewCard.trailingAnchor],
        [dim.bottomAnchor constraintEqualToAnchor:previewCard.bottomAnchor],

        [chip.topAnchor constraintEqualToAnchor:previewCard.topAnchor constant:12],
        [chip.leadingAnchor constraintEqualToAnchor:previewCard.leadingAnchor constant:12],
        [chip.heightAnchor constraintEqualToConstant:24],
        [dot.leadingAnchor constraintEqualToAnchor:chip.leadingAnchor constant:8],
        [dot.centerYAnchor constraintEqualToAnchor:chip.centerYAnchor],
        [dot.widthAnchor constraintEqualToConstant:8],
        [dot.heightAnchor constraintEqualToConstant:8],
        [chipLabel.leadingAnchor constraintEqualToAnchor:dot.trailingAnchor constant:6],
        [chipLabel.trailingAnchor constraintEqualToAnchor:chip.trailingAnchor constant:-10],
        [chipLabel.centerYAnchor constraintEqualToAnchor:chip.centerYAnchor],

        [playIcon.centerXAnchor constraintEqualToAnchor:previewCard.centerXAnchor],
        [playIcon.centerYAnchor constraintEqualToAnchor:previewCard.centerYAnchor constant:-14],
        [playIcon.widthAnchor constraintEqualToConstant:64],
        [playIcon.heightAnchor constraintEqualToConstant:64],
        [centerLabel.topAnchor constraintEqualToAnchor:playIcon.bottomAnchor constant:8],
        [centerLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:previewCard.leadingAnchor constant:16],
        [centerLabel.trailingAnchor constraintLessThanOrEqualToAnchor:previewCard.trailingAnchor constant:-16],
        [centerLabel.centerXAnchor constraintEqualToAnchor:previewCard.centerXAnchor],

        [previewTap.topAnchor constraintEqualToAnchor:previewCard.topAnchor],
        [previewTap.leadingAnchor constraintEqualToAnchor:previewCard.leadingAnchor],
        [previewTap.trailingAnchor constraintEqualToAnchor:previewCard.trailingAnchor],
        [previewTap.bottomAnchor constraintEqualToAnchor:previewCard.bottomAnchor],

        [pvc.view.topAnchor constraintEqualToAnchor:previewCard.topAnchor],
        [pvc.view.leadingAnchor constraintEqualToAnchor:previewCard.leadingAnchor],
        [pvc.view.trailingAnchor constraintEqualToAnchor:previewCard.trailingAnchor],
        [pvc.view.bottomAnchor constraintEqualToAnchor:previewCard.bottomAnchor],
    ]];
    [self.contentStack addArrangedSubview:previewCard];
    [self.contentStack setCustomSpacing:18 afterView:previewCard];

    // ---- 作者行：头像 / 作者名 / 发布时间 ----
    UIStackView *authorRow = [UIStackView new];
    authorRow.axis = UILayoutConstraintAxisHorizontal;
    authorRow.spacing = 12;
    authorRow.alignment = UIStackViewAlignmentCenter;

    UIImageView *avatar = [UIImageView new];
    avatar.translatesAutoresizingMaskIntoConstraints = NO;
    avatar.backgroundColor = [UIColor tertiarySystemFillColor];
    avatar.layer.cornerRadius = 22;
    avatar.clipsToBounds = YES;
    avatar.contentMode = UIViewContentModeScaleAspectFill;
    [avatar.widthAnchor constraintEqualToConstant:44].active = YES;
    [avatar.heightAnchor constraintEqualToConstant:44].active = YES;
    if (result.avatar.length) {
        YXSetRemoteImage(avatar, result.avatar, self.heroHeaders);
    } else {
        avatar.image = [UIImage systemImageNamed:@"person.crop.circle.fill"];
        avatar.tintColor = [UIColor secondaryLabelColor];
        avatar.backgroundColor = [UIColor clearColor];
    }
    [authorRow addArrangedSubview:avatar];

    UIStackView *authorText = [UIStackView new];
    authorText.axis = UILayoutConstraintAxisVertical;
    authorText.spacing = 2;
    UILabel *authorLabel = [UILabel new];
    authorLabel.text = result.author.length ? result.author : @"未知作者";
    authorLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    authorLabel.textColor = [UIColor labelColor];
    [authorText addArrangedSubview:authorLabel];
    UILabel *dateLabel = [UILabel new];
    dateLabel.text = result.timestamp > 0 ? YXFormatDate(result.timestamp) : @"发布时间未知";
    dateLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
    dateLabel.textColor = [UIColor secondaryLabelColor];
    [authorText addArrangedSubview:dateLabel];
    [authorRow addArrangedSubview:authorText];
    [self.contentStack addArrangedSubview:authorRow];
    [self.contentStack setCustomSpacing:12 afterView:authorRow];

    // ---- 标题 ----
    UILabel *titleLabel = [UILabel new];
    titleLabel.text = result.title.length ? result.title : @"无标题";
    titleLabel.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    titleLabel.textColor = [UIColor labelColor];
    titleLabel.numberOfLines = 0;
    [self.contentStack addArrangedSubview:titleLabel];
    [self.contentStack setCustomSpacing:8 afterView:titleLabel];

    // ---- 正文 ----
    NSString *text = result.text ?: @"";
    if (text.length && ![text isEqualToString:result.title]) {
        UILabel *bodyLabel = [UILabel new];
        bodyLabel.text = text;
        bodyLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        bodyLabel.textColor = [UIColor labelColor];
        bodyLabel.numberOfLines = 0;
        [self.contentStack addArrangedSubview:bodyLabel];
        [self.contentStack setCustomSpacing:16 afterView:bodyLabel];
    }

    // ---- 提示 ----
    if (result.notice.length) {
        UILabel *notice = [UILabel new];
        notice.text = [@"ⓘ " stringByAppendingString:result.notice];
        notice.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
        notice.textColor = [UIColor systemOrangeColor];
        notice.numberOfLines = 0;
        [self.contentStack addArrangedSubview:notice];
    }

    // ---- 视频列表 ----
    if (self.videos.count) {
        [self.contentStack addArrangedSubview:[self sectionHeader:@"视频（点「下载」直接按默认线程下载）"]];
        for (NSUInteger i = 0; i < self.videos.count; i++) {
            [self.contentStack addArrangedSubview:[self videoCard:self.videos[i] index:i]];
        }
    }

    // ---- 图片网格 ----
    if (self.images.count) {
        [self.contentStack addArrangedSubview:[self sectionHeader:[NSString stringWithFormat:@"图片（%ld）", (long)self.images.count]]];
        [self.contentStack addArrangedSubview:[self imageGrid]];
    }

    // ---- 底部「全部下载」 ----
    UIView *bottomBar = [UIView new];
    bottomBar.translatesAutoresizingMaskIntoConstraints = NO;
    bottomBar.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    [self.view addSubview:bottomBar];

    UIButton *allButton = [UIButton buttonWithType:UIButtonTypeSystem];
    allButton.translatesAutoresizingMaskIntoConstraints = NO;
    [allButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    allButton.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    allButton.backgroundColor = YXAccentColor();
    allButton.layer.cornerRadius = 14;
    allButton.layer.cornerCurve = kCACornerCurveContinuous;
    NSInteger total = (NSInteger)(self.videos.count + self.images.count);
    NSString *allTitle = total > 1 ? [NSString stringWithFormat:@"全部下载（%ld）", (long)total] : @"下载";
    [allButton setTitle:allTitle forState:UIControlStateNormal];
    [allButton addTarget:self action:@selector(onDownloadAll) forControlEvents:UIControlEventTouchUpInside];
    [bottomBar addSubview:allButton];
    [NSLayoutConstraint activateConstraints:@[
        [bottomBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [bottomBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [bottomBar.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [allButton.topAnchor constraintEqualToAnchor:bottomBar.topAnchor constant:10],
        [allButton.leadingAnchor constraintEqualToAnchor:bottomBar.leadingAnchor constant:16],
        [allButton.trailingAnchor constraintEqualToAnchor:bottomBar.trailingAnchor constant:-16],
        [allButton.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-10],
        [allButton.heightAnchor constraintEqualToConstant:48],
    ]];
    if (total == 0) bottomBar.hidden = YES;
}

#pragma mark - 预览

/// 选一个能直接播放的清晰度：优先「单文件（自带音轨）」，其次 HLS（AVPlayer 原生支持），最后才是分轨高清
- (YXVideoMedia *)previewMedia {
    if (self.videos.count == 0) return nil;
    for (YXVideoMedia *m in self.videos) {
        if (!m.isHLS && m.audioURL.length == 0) return m;
    }
    for (YXVideoMedia *m in self.videos) {
        if (m.isHLS) return m;
    }
    return self.videos.firstObject;
}

- (void)onPreviewTapped {
    YXVideoMedia *media = [self previewMedia];
    if (!media) {
        if (self.images.count) [self presentImagePreview:self.images.firstObject];
        return;
    }
    if (self.previewStarted) return;   // 已经开始播放：交给原生播放控件
    NSURL *url = [NSURL URLWithString:media.url ?: @""];
    if (!url || url.scheme.length == 0) {
        YXShowAlert(self, @"无法预览", @"这条视频没有可用的播放地址，请直接下载后查看。");
        return;
    }
    NSDictionary *headers = media.headers ?: @{};
    AVURLAsset *asset = headers.count ? [AVURLAsset URLAssetWithURL:url options:@{@"AVURLAssetHTTPHeaderFieldsKey": headers}]
                                       : [AVURLAsset URLAssetWithURL:url options:nil];
    AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:asset];
    if (!self.previewPlayer) {
        self.previewPlayer = [AVPlayer playerWithPlayerItem:item];
        self.previewPlayerVC.player = self.previewPlayer;
    } else {
        [self.previewPlayer replaceCurrentItemWithPlayerItem:item];
    }
    @try {
        [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:nil];
        [[AVAudioSession sharedInstance] setActive:YES error:nil];
    } @catch (__unused NSException *e) {}

    self.previewStarted = YES;
    self.previewPlayerVC.view.hidden = NO;
    for (UIView *v in self.previewOverlayViews) v.hidden = YES;
    self.previewTap.hidden = YES;
    [self.previewPlayer play];

    // 分轨高清（纯视频轨）：预览没有声音，下载后会自动合轨成带声音的 MP4
    BOOL splitAudioOnly = (!media.isHLS && media.audioURL.length > 0);
    if (splitAudioOnly && self.previewCard) {
        UILabel *toast = [UILabel new];
        toast.translatesAutoresizingMaskIntoConstraints = NO;
        toast.text = @"分轨高清流：预览无声音，下载后自动合轨为 MP4";
        toast.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
        toast.textColor = [UIColor whiteColor];
        toast.backgroundColor = [UIColor colorWithWhite:0 alpha:0.62];
        toast.textAlignment = NSTextAlignmentCenter;
        toast.numberOfLines = 0;
        toast.layer.cornerRadius = 10;
        toast.layer.masksToBounds = YES;
        [self.previewCard addSubview:toast];
        [NSLayoutConstraint activateConstraints:@[
            [toast.topAnchor constraintEqualToAnchor:self.previewCard.topAnchor constant:46],
            [toast.leadingAnchor constraintEqualToAnchor:self.previewCard.leadingAnchor constant:16],
            [toast.trailingAnchor constraintEqualToAnchor:self.previewCard.trailingAnchor constant:-16],
            [toast.heightAnchor constraintGreaterThanOrEqualToConstant:34],
        ]];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [UIView animateWithDuration:0.3 animations:^{ toast.alpha = 0; } completion:^(BOOL finished) { [toast removeFromSuperview]; }];
        });
    }
}

- (void)presentImagePreview:(YXVideoMedia *)media {
    if (!media) return;
    YXImagePreviewViewController *vc = [YXImagePreviewViewController new];
    vc.media = media;
    vc.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:vc animated:YES completion:nil];
}

#pragma mark - 小组件

- (UILabel *)whiteLabel:(NSString *)text font:(UIFont *)font {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = font;
    label.textColor = [UIColor whiteColor];
    return label;
}

- (UIView *)whitePill:(NSString *)text {
    UILabel *label = [self whiteLabel:text font:[UIFont systemFontOfSize:11 weight:UIFontWeightSemibold]];
    label.textAlignment = NSTextAlignmentCenter;
    label.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.22];
    label.layer.cornerRadius = 8;
    label.layer.masksToBounds = YES;
    [label.widthAnchor constraintGreaterThanOrEqualToConstant:48].active = YES;
    [label.heightAnchor constraintEqualToConstant:20].active = YES;
    return label;
}

- (UIView *)cardView {
    UIView *card = [UIView new];
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 16;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    return card;
}

- (UILabel *)sectionHeader:(NSString *)text {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
    label.textColor = [UIColor labelColor];
    return label;
}

- (UILabel *)pillLabel:(NSString *)text color:(UIColor *)color {
    UILabel *label = [UILabel new];
    label.text = [@" " stringByAppendingString:text];
    label.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    label.textColor = color;
    label.backgroundColor = [color colorWithAlphaComponent:0.14];
    label.layer.cornerRadius = 6;
    label.layer.masksToBounds = YES;
    [label.heightAnchor constraintEqualToConstant:20].active = YES;
    [label.widthAnchor constraintGreaterThanOrEqualToConstant:34].active = YES;
    return label;
}

- (UIView *)videoCard:(YXVideoMedia *)media index:(NSUInteger)index {
    UIView *card = [self cardView];
    UIStackView *row = [UIStackView new];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    row.axis = UILayoutConstraintAxisHorizontal;
    row.spacing = 10;
    row.alignment = UIStackViewAlignmentCenter;
    [card addSubview:row];

    UIStackView *info = [UIStackView new];
    info.axis = UILayoutConstraintAxisVertical;
    info.spacing = 5;
    UILabel *name = [UILabel new];
    name.text = media.fileName.length ? media.fileName : @"视频";
    name.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    name.numberOfLines = 2;
    [info addArrangedSubview:name];

    UIStackView *tags = [UIStackView new];
    tags.axis = UILayoutConstraintAxisHorizontal;
    tags.spacing = 6;
    tags.alignment = UIStackViewAlignmentCenter;
    if (media.quality.length) [tags addArrangedSubview:[self pillLabel:media.quality color:YXAccentColor()]];
    if (media.audioURL.length) [tags addArrangedSubview:[self pillLabel:@"分轨合轨" color:[UIColor systemPurpleColor]]];
    if (media.isHLS) [tags addArrangedSubview:[self pillLabel:@"HLS 流" color:[UIColor systemOrangeColor]]];
    if (media.size > 0) {
        UILabel *size = [UILabel new];
        size.text = YXFormatBytes(media.size);
        size.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
        size.textColor = [UIColor secondaryLabelColor];
        [tags addArrangedSubview:size];
    }
    [info addArrangedSubview:tags];
    [row addArrangedSubview:info];

    UIButton *copy = [UIButton buttonWithType:UIButtonTypeSystem];
    [copy setTitle:@"复制" forState:UIControlStateNormal];
    copy.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    [copy setTitleColor:YXAccentColor() forState:UIControlStateNormal];
    copy.backgroundColor = [YXAccentColor() colorWithAlphaComponent:0.12];
    copy.contentEdgeInsets = UIEdgeInsetsMake(6, 10, 6, 10);
    copy.layer.cornerRadius = 12;
    copy.tag = (NSInteger)index;
    [copy addTarget:self action:@selector(onCopyMediaURL:) forControlEvents:UIControlEventTouchUpInside];
    [copy setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [row addArrangedSubview:copy];

    UIButton *download = [UIButton buttonWithType:UIButtonTypeSystem];
    [download setImage:[UIImage systemImageNamed:@"arrow.down.circle.fill"] forState:UIControlStateNormal];
    download.tintColor = YXAccentColor();
    download.tag = (NSInteger)index;
    [download addTarget:self action:@selector(onDownloadVideo:) forControlEvents:UIControlEventTouchUpInside];
    [download.widthAnchor constraintEqualToConstant:40].active = YES;
    [download.heightAnchor constraintEqualToConstant:40].active = YES;
    [download setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [row addArrangedSubview:download];

    [NSLayoutConstraint activateConstraints:@[
        [row.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [row.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [row.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-10],
        [row.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
    ]];
    return card;
}

- (UIView *)imageGrid {
    UIStackView *grid = [UIStackView new];
    grid.axis = UILayoutConstraintAxisVertical;
    grid.spacing = 6;

    NSMutableArray<UIStackView *> *rows = [NSMutableArray array];
    for (NSUInteger i = 0; i < self.images.count; i++) {
        if (i % 3 == 0) {
            UIStackView *r = [UIStackView new];
            r.axis = UILayoutConstraintAxisHorizontal;
            r.spacing = 6;
            r.distribution = UIStackViewDistributionFillEqually;
            r.alignment = UIStackViewAlignmentFill;
            [rows addObject:r];
            [grid addArrangedSubview:r];
        }
        UIStackView *row = rows.lastObject;
        [row addArrangedSubview:[self imageTile:self.images[i] index:i]];
    }
    NSUInteger remainder = self.images.count % 3;
    if (remainder != 0) {
        for (NSUInteger k = remainder; k < 3; k++) {
            UIView *filler = [UIView new];
            [rows.lastObject addArrangedSubview:filler];
        }
    }
    return grid;
}

- (UIView *)imageTile:(YXVideoMedia *)media index:(NSUInteger)index {
    UIView *tile = [UIView new];
    tile.backgroundColor = [UIColor tertiarySystemFillColor];
    tile.layer.cornerRadius = 10;
    tile.layer.cornerCurve = kCACornerCurveContinuous;
    tile.clipsToBounds = YES;
    [tile.heightAnchor constraintEqualToAnchor:tile.widthAnchor].active = YES;

    UIImageView *iv = [UIImageView new];
    iv.translatesAutoresizingMaskIntoConstraints = NO;
    iv.contentMode = UIViewContentModeScaleAspectFill;
    iv.clipsToBounds = YES;
    [tile addSubview:iv];
    [NSLayoutConstraint activateConstraints:@[
        [iv.topAnchor constraintEqualToAnchor:tile.topAnchor],
        [iv.leadingAnchor constraintEqualToAnchor:tile.leadingAnchor],
        [iv.trailingAnchor constraintEqualToAnchor:tile.trailingAnchor],
        [iv.bottomAnchor constraintEqualToAnchor:tile.bottomAnchor],
    ]];
    YXSetRemoteImage(iv, media.url, media.headers);

    if (media.motionURL.length) {
        UILabel *badge = [UILabel new];
        badge.translatesAutoresizingMaskIntoConstraints = NO;
        badge.text = @" 动图 ";
        badge.font = [UIFont systemFontOfSize:10 weight:UIFontWeightBold];
        badge.textColor = [UIColor whiteColor];
        badge.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
        badge.layer.cornerRadius = 6;
        badge.layer.masksToBounds = YES;
        [tile addSubview:badge];
        [NSLayoutConstraint activateConstraints:@[
            [badge.topAnchor constraintEqualToAnchor:tile.topAnchor constant:5],
            [badge.leadingAnchor constraintEqualToAnchor:tile.leadingAnchor constant:5],
        ]];
    }

    UIButton *tap = [UIButton buttonWithType:UIButtonTypeCustom];
    tap.translatesAutoresizingMaskIntoConstraints = NO;
    tap.tag = (NSInteger)index;
    [tap addTarget:self action:@selector(onImageTapped:) forControlEvents:UIControlEventTouchUpInside];
    [tile addSubview:tap];
    [NSLayoutConstraint activateConstraints:@[
        [tap.topAnchor constraintEqualToAnchor:tile.topAnchor],
        [tap.leadingAnchor constraintEqualToAnchor:tile.leadingAnchor],
        [tap.trailingAnchor constraintEqualToAnchor:tile.trailingAnchor],
        [tap.bottomAnchor constraintEqualToAnchor:tile.bottomAnchor],
    ]];
    return tile;
}

#pragma mark - 下载

- (void)enqueueMedia:(YXVideoMedia *)media threads:(NSInteger)threads {
    NSString *source = YXVideoPlatformName(self.result.platform);
    NSString *name = media.fileName.length ? media.fileName : @"download";
    if (media.kind == YXVideoMediaKindVideo && media.isHLS) {
        [[YXDownloadManager shared] startHlsTaskWithURL:media.url fileName:name source:source threads:threads headers:media.headers];
        return;
    }
    // 动图（实况照片）：静图任务里带上动态视频直链，下载完成后自动补下动态原片并合成为实况照片存入相册
    if (media.kind == YXVideoMediaKindImage && media.motionURL.length) {
        [[YXDownloadManager shared] startMotionImageTaskWithURL:media.url
                                                       fileName:name
                                                      motionURL:media.motionURL
                                                         source:source
                                                        threads:threads
                                                        headers:media.headers];
        return;
    }
    long long total = media.size > 0 ? media.size : 0;
    [[YXDownloadManager shared] startTaskWithURL:media.url
                                        fileName:name
                                      totalBytes:total
                                          source:source
                                         threads:threads
                                        audioURL:media.audioURL.length ? media.audioURL : nil
                                       audioSize:0
                                         headers:media.headers
                                    audioHeaders:media.audioURL.length ? media.audioHeaders : nil];
}

/// 点击即下载：不再弹线程选择框，直接用「设置 › 下载 › 默认线程数」入队
- (void)downloadMedia:(YXVideoMedia *)media {
    NSString *name = media.fileName.length ? media.fileName : @"download";
    NSInteger threads = YXDefaultDownloadThreads();
    [self enqueueMedia:media threads:threads];
    YXShowToast(self, [NSString stringWithFormat:@"已加入下载：%@（%@ · 默认 %ld 线程）", name, media.motionURL.length ? @"动图" : (media.kind == YXVideoMediaKindVideo ? @"视频" : @"图片"), (long)threads]);
}

- (void)onDownloadVideo:(UIButton *)sender {
    NSInteger index = sender.tag;
    if (index < 0 || index >= (NSInteger)self.videos.count) return;
    [self downloadMedia:self.videos[(NSUInteger)index]];
}

- (void)onCopyMediaURL:(UIButton *)sender {
    NSInteger index = sender.tag;
    if (index < 0 || index >= (NSInteger)self.videos.count) return;
    YXVideoMedia *media = self.videos[(NSUInteger)index];
    [UIPasteboard generalPasteboard].string = media.url ?: @"";
    YXShowAlert(self, @"直链已复制", @"该直链带有防盗链校验，需配合请求头（Referer / Cookie / UA）才能下载，建议直接点「下载」。");
}

- (void)onImageTapped:(UIButton *)sender {
    NSInteger index = sender.tag;
    if (index < 0 || index >= (NSInteger)self.images.count) return;
    YXVideoMedia *media = self.images[(NSUInteger)index];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:(media.quality.length ? [NSString stringWithFormat:@"%@ · %@", media.fileName, media.quality] : media.fileName)
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:(media.motionURL.length ? @"下载这张（动图）" : @"下载这张") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        __strong typeof(weakSelf) s = weakSelf;
        if (s) [s downloadMedia:media];
    }]];
    if (media.motionURL.length) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"只下载动态原片（视频）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            NSString *motionName = [[[media.fileName stringByDeletingPathExtension] stringByAppendingString:@"_动态原片.mp4"] copy];
            NSInteger threads = YXDefaultDownloadThreads();
            [[YXDownloadManager shared] startTaskWithURL:media.motionURL fileName:motionName totalBytes:0 source:YXVideoPlatformName(s.result.platform) threads:threads audioURL:nil audioSize:0 headers:media.headers audioHeaders:nil];
            YXShowToast(s, [NSString stringWithFormat:@"已加入下载：%@（默认 %ld 线程）", motionName, (long)threads]);
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"复制直链" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [UIPasteboard generalPasteboard].string = media.url ?: @"";
        YXShowAlert(weakSelf, @"直链已复制", @"该直链带有防盗链校验，需配合请求头才能下载，建议直接点「下载」。");
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = sender;
    sheet.popoverPresentationController.sourceRect = sender.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)onDownloadAll {
    NSArray<YXVideoMedia *> *all = self.result.medias ?: @[];
    if (all.count == 0) return;
    NSInteger threads = YXDefaultDownloadThreads();
    for (YXVideoMedia *media in all) [self enqueueMedia:media threads:threads];
    YXShowToast(self, [NSString stringWithFormat:@"已加入下载：%ld 个文件 · 默认 %ld 线程", (long)all.count, (long)threads]);
}

@end