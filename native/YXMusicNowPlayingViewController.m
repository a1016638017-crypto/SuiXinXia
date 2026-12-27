//
//  YXMusicNowPlayingViewController.m
//  随心下 —— 播放页（全新界面）
//  专辑封面模糊背景 + 大封面 + 沉浸式深色歌词面板 + 进度条 + 上一首 / 播放 / 下一首
//

#import "YXMusicNowPlayingViewController.h"
#import "YXMusicPlayer.h"
#import "YXMusicApi.h"
#import "YXRemoteImage.h"
#import "YXUI.h"
#import <QuartzCore/QuartzCore.h>

@interface YXMusicNowPlayingViewController ()
@property (nonatomic, strong) UIImageView *bgImageView;
@property (nonatomic, strong) CAGradientLayer *gradientLayer;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UIView *coverWrap;
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, strong) UILabel *leftTimeLabel;
@property (nonatomic, strong) UILabel *rightTimeLabel;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UIButton *prevButton;
@property (nonatomic, strong) UIButton *nextButton;
@property (nonatomic, strong) UITextView *lyricsView;
@property (nonatomic, assign) BOOL dragging;
@property (nonatomic, assign) BOOL navWasHidden;
@end

@implementation YXMusicNowPlayingViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];
    self.navigationItem.title = @"正在播放";

    // 背景：封面铺满 + 深色模糊 + 渐变遮罩
    self.bgImageView = [[UIImageView alloc] init];
    self.bgImageView.translatesAutoresizingMaskIntoConstraints = NO;
    self.bgImageView.contentMode = UIViewContentModeScaleAspectFill;
    self.bgImageView.clipsToBounds = YES;
    self.bgImageView.alpha = 0.85;
    [self.view addSubview:self.bgImageView];

    UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
    blur.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:blur];

    self.gradientLayer = [CAGradientLayer layer];
    self.gradientLayer.colors = @[(id)[UIColor colorWithWhite:0 alpha:0.15].CGColor,
                                  (id)[UIColor colorWithWhite:0 alpha:0.55].CGColor,
                                  (id)[UIColor colorWithWhite:0 alpha:0.88].CGColor];
    self.gradientLayer.locations = @[@0.0, @0.55, @1.0];
    [self.view.layer addSublayer:self.gradientLayer];

    // 顶部栏
    self.closeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.closeButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.closeButton setImage:[UIImage systemImageNamed:@"chevron.down"] forState:UIControlStateNormal];
    self.closeButton.tintColor = [UIColor whiteColor];
    self.closeButton.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    self.closeButton.layer.cornerRadius = 17;
    [self.closeButton addTarget:self action:@selector(onClose) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.closeButton];

    UILabel *barTitle = [UILabel new];
    barTitle.translatesAutoresizingMaskIntoConstraints = NO;
    barTitle.text = @"正在播放";
    barTitle.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    barTitle.textColor = [UIColor colorWithWhite:1 alpha:0.65];
    barTitle.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:barTitle];

    // 封面（带阴影的外层 + 圆角图片）
    self.coverWrap = [UIView new];
    self.coverWrap.translatesAutoresizingMaskIntoConstraints = NO;
    self.coverWrap.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    self.coverWrap.layer.cornerRadius = 22;
    self.coverWrap.layer.cornerCurve = kCACornerCurveContinuous;
    self.coverWrap.layer.shadowColor = [UIColor blackColor].CGColor;
    self.coverWrap.layer.shadowOpacity = 0.55;
    self.coverWrap.layer.shadowRadius = 26;
    self.coverWrap.layer.shadowOffset = CGSizeMake(0, 14);
    [self.view addSubview:self.coverWrap];

    self.coverView = [[UIImageView alloc] init];
    self.coverView.translatesAutoresizingMaskIntoConstraints = NO;
    self.coverView.contentMode = UIViewContentModeScaleAspectFill;
    self.coverView.clipsToBounds = YES;
    self.coverView.layer.cornerRadius = 22;
    self.coverView.layer.cornerCurve = kCACornerCurveContinuous;
    self.coverView.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
    self.coverView.image = [UIImage systemImageNamed:@"music.note"];
    self.coverView.tintColor = [UIColor colorWithWhite:1 alpha:0.5];
    [self.coverWrap addSubview:self.coverView];

    // 歌名 / 歌手
    self.titleLabel = [UILabel new];
    self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.titleLabel.font = [UIFont systemFontOfSize:21 weight:UIFontWeightBold];
    self.titleLabel.textColor = [UIColor whiteColor];
    self.titleLabel.textAlignment = NSTextAlignmentCenter;
    self.titleLabel.numberOfLines = 1;
    [self.view addSubview:self.titleLabel];

    self.artistLabel = [UILabel new];
    self.artistLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.artistLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    self.artistLabel.textColor = [UIColor colorWithWhite:1 alpha:0.68];
    self.artistLabel.textAlignment = NSTextAlignmentCenter;
    self.artistLabel.numberOfLines = 1;
    [self.view addSubview:self.artistLabel];

    // 进度条
    self.slider = [UISlider new];
    self.slider.translatesAutoresizingMaskIntoConstraints = NO;
    self.slider.minimumTrackTintColor = [UIColor whiteColor];
    self.slider.maximumTrackTintColor = [UIColor colorWithWhite:1 alpha:0.22];
    self.slider.thumbTintColor = [UIColor whiteColor];
    [self.slider addTarget:self action:@selector(onSliderBegan) forControlEvents:UIControlEventTouchDown];
    [self.slider addTarget:self action:@selector(onSliderChanged) forControlEvents:UIControlEventValueChanged];
    [self.slider addTarget:self action:@selector(onSliderEnded) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [self.view addSubview:self.slider];

    self.leftTimeLabel = [UILabel new];
    self.leftTimeLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.leftTimeLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];
    self.leftTimeLabel.textColor = [UIColor colorWithWhite:1 alpha:0.55];
    self.leftTimeLabel.text = @"00:00";
    [self.view addSubview:self.leftTimeLabel];

    self.rightTimeLabel = [UILabel new];
    self.rightTimeLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.rightTimeLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];
    self.rightTimeLabel.textColor = [UIColor colorWithWhite:1 alpha:0.55];
    self.rightTimeLabel.textAlignment = NSTextAlignmentRight;
    self.rightTimeLabel.text = @"00:00";
    [self.view addSubview:self.rightTimeLabel];

    // 控制按钮
    self.prevButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.prevButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.prevButton setImage:[UIImage systemImageNamed:@"backward.end.fill"] forState:UIControlStateNormal];
    self.prevButton.tintColor = [UIColor whiteColor];
    [self.prevButton addTarget:self action:@selector(onPrev) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.prevButton];

    self.playButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.playButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.playButton setImage:[UIImage systemImageNamed:@"play.fill"] forState:UIControlStateNormal];
    self.playButton.tintColor = [UIColor blackColor];
    self.playButton.backgroundColor = [UIColor whiteColor];
    self.playButton.layer.cornerRadius = 32;
    self.playButton.layer.shadowColor = [UIColor blackColor].CGColor;
    self.playButton.layer.shadowOpacity = 0.3;
    self.playButton.layer.shadowRadius = 12;
    self.playButton.layer.shadowOffset = CGSizeMake(0, 6);
    [self.playButton addTarget:self action:@selector(onPlayPause) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.playButton];

    self.nextButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.nextButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.nextButton setImage:[UIImage systemImageNamed:@"forward.end.fill"] forState:UIControlStateNormal];
    self.nextButton.tintColor = [UIColor whiteColor];
    [self.nextButton addTarget:self action:@selector(onNext) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.nextButton];

    // 歌词卡片（毛玻璃）
    UIVisualEffectView *lyricsBlur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    lyricsBlur.translatesAutoresizingMaskIntoConstraints = NO;
    lyricsBlur.layer.cornerRadius = 20;
    lyricsBlur.layer.cornerCurve = kCACornerCurveContinuous;
    lyricsBlur.clipsToBounds = YES;
    [self.view addSubview:lyricsBlur];

    UILabel *lyricTitle = [UILabel new];
    lyricTitle.translatesAutoresizingMaskIntoConstraints = NO;
    lyricTitle.text = @"歌词";
    lyricTitle.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    lyricTitle.textColor = [UIColor colorWithWhite:1 alpha:0.55];
    [lyricsBlur.contentView addSubview:lyricTitle];

    self.lyricsView = [[UITextView alloc] init];
    self.lyricsView.translatesAutoresizingMaskIntoConstraints = NO;
    self.lyricsView.editable = NO;
    self.lyricsView.selectable = NO;
    self.lyricsView.backgroundColor = [UIColor clearColor];
    self.lyricsView.textContainerInset = UIEdgeInsetsMake(4, 0, 8, 0);
    self.lyricsView.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    self.lyricsView.textColor = [UIColor colorWithWhite:1 alpha:0.9];
    self.lyricsView.text = @"加载歌词中…";
    [lyricsBlur.contentView addSubview:self.lyricsView];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.bgImageView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.bgImageView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.bgImageView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.bgImageView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [blur.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [blur.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [blur.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [blur.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [self.closeButton.topAnchor constraintEqualToAnchor:safe.topAnchor constant:6],
        [self.closeButton.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:18],
        [self.closeButton.widthAnchor constraintEqualToConstant:34],
        [self.closeButton.heightAnchor constraintEqualToConstant:34],
        [barTitle.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [barTitle.centerYAnchor constraintEqualToAnchor:self.closeButton.centerYAnchor],

        [self.coverWrap.topAnchor constraintEqualToAnchor:self.closeButton.bottomAnchor constant:14],
        [self.coverWrap.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.coverWrap.widthAnchor constraintEqualToConstant:210],
        [self.coverWrap.heightAnchor constraintEqualToConstant:210],

        [self.coverView.topAnchor constraintEqualToAnchor:self.coverWrap.topAnchor],
        [self.coverView.leadingAnchor constraintEqualToAnchor:self.coverWrap.leadingAnchor],
        [self.coverView.trailingAnchor constraintEqualToAnchor:self.coverWrap.trailingAnchor],
        [self.coverView.bottomAnchor constraintEqualToAnchor:self.coverWrap.bottomAnchor],

        [self.titleLabel.topAnchor constraintEqualToAnchor:self.coverWrap.bottomAnchor constant:18],
        [self.titleLabel.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:28],
        [self.titleLabel.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-28],

        [self.artistLabel.topAnchor constraintEqualToAnchor:self.titleLabel.bottomAnchor constant:4],
        [self.artistLabel.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:28],
        [self.artistLabel.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-28],

        [self.slider.topAnchor constraintEqualToAnchor:self.artistLabel.bottomAnchor constant:10],
        [self.slider.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:24],
        [self.slider.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-24],

        [self.leftTimeLabel.topAnchor constraintEqualToAnchor:self.slider.bottomAnchor constant:-2],
        [self.leftTimeLabel.leadingAnchor constraintEqualToAnchor:self.slider.leadingAnchor constant:2],
        [self.rightTimeLabel.topAnchor constraintEqualToAnchor:self.slider.bottomAnchor constant:-2],
        [self.rightTimeLabel.trailingAnchor constraintEqualToAnchor:self.slider.trailingAnchor constant:-2],

        [self.playButton.topAnchor constraintEqualToAnchor:self.leftTimeLabel.bottomAnchor constant:10],
        [self.playButton.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.playButton.widthAnchor constraintEqualToConstant:64],
        [self.playButton.heightAnchor constraintEqualToConstant:64],

        [self.prevButton.centerYAnchor constraintEqualToAnchor:self.playButton.centerYAnchor],
        [self.prevButton.trailingAnchor constraintEqualToAnchor:self.playButton.leadingAnchor constant:-30],
        [self.prevButton.widthAnchor constraintEqualToConstant:48],
        [self.prevButton.heightAnchor constraintEqualToConstant:48],

        [self.nextButton.centerYAnchor constraintEqualToAnchor:self.playButton.centerYAnchor],
        [self.nextButton.leadingAnchor constraintEqualToAnchor:self.playButton.trailingAnchor constant:30],
        [self.nextButton.widthAnchor constraintEqualToConstant:48],
        [self.nextButton.heightAnchor constraintEqualToConstant:48],

        [lyricsBlur.topAnchor constraintEqualToAnchor:self.playButton.bottomAnchor constant:14],
        [lyricsBlur.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:18],
        [lyricsBlur.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-18],
        [lyricsBlur.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-10],

        [lyricTitle.topAnchor constraintEqualToAnchor:lyricsBlur.contentView.topAnchor constant:12],
        [lyricTitle.leadingAnchor constraintEqualToAnchor:lyricsBlur.contentView.leadingAnchor constant:18],

        [self.lyricsView.topAnchor constraintEqualToAnchor:lyricTitle.bottomAnchor constant:2],
        [self.lyricsView.leadingAnchor constraintEqualToAnchor:lyricsBlur.contentView.leadingAnchor constant:14],
        [self.lyricsView.trailingAnchor constraintEqualToAnchor:lyricsBlur.contentView.trailingAnchor constant:-14],
        [self.lyricsView.bottomAnchor constraintEqualToAnchor:lyricsBlur.contentView.bottomAnchor constant:-8],
    ]];

    [self configureSymbolSizes];
    [self refreshAll];
}

- (void)configureSymbolSizes {
    UIImageSymbolConfiguration *small = [UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightSemibold];
    [self.prevButton setPreferredSymbolConfiguration:small forImageInState:UIControlStateNormal];
    [self.nextButton setPreferredSymbolConfiguration:small forImageInState:UIControlStateNormal];
    UIImageSymbolConfiguration *big = [UIImageSymbolConfiguration configurationWithPointSize:26 weight:UIImageSymbolWeightBold];
    [self.playButton setPreferredSymbolConfiguration:big forImageInState:UIControlStateNormal];
    UIImageSymbolConfiguration *closeCfg = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightBold];
    [self.closeButton setPreferredSymbolConfiguration:closeCfg forImageInState:UIControlStateNormal];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.gradientLayer.frame = self.view.bounds;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navWasHidden = self.navigationController.navigationBarHidden;
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(onStateChanged) name:YXMusicPlayerStateDidChange object:nil];
    [nc addObserver:self selector:@selector(onProgress) name:YXMusicPlayerProgressDidChange object:nil];
    [nc addObserver:self selector:@selector(onLyrics) name:YXMusicPlayerLyricsDidChange object:nil];
    [self refreshAll];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.navigationController setNavigationBarHidden:self.navWasHidden animated:animated];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (void)onClose {
    [self.navigationController popViewControllerAnimated:YES];
}

- (NSString *)fmt:(NSTimeInterval)t {
    if (t < 0 || isnan(t) || isinf(t)) t = 0;
    NSInteger s = (NSInteger)t;
    return [NSString stringWithFormat:@"%02ld:%02ld", (long)(s / 60), (long)(s % 60)];
}

- (void)refreshAll {
    YXMusicPlayer *p = [YXMusicPlayer shared];
    NSDictionary *song = p.currentSong;
    if (!song) {
        self.titleLabel.text = @"未在播放";
        self.artistLabel.text = @"";
        return;
    }
    self.titleLabel.text = [song[@"name"] isKindOfClass:[NSString class]] ? song[@"name"] : @"未知歌曲";
    NSString *artist = [song[@"artist"] isKindOfClass:[NSString class]] ? song[@"artist"] : @"未知歌手";
    self.artistLabel.text = artist;
    NSURL *coverURL = [YXMusicApi coverURLForSong:song];
    self.coverView.image = [UIImage systemImageNamed:@"music.note"];
    self.bgImageView.image = nil;
    self.bgImageView.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1.0];
    if (coverURL) {
        YXSetRemoteImage(self.coverView, coverURL.absoluteString, nil);
        YXSetRemoteImage(self.bgImageView, coverURL.absoluteString, nil);
    }
    [self updatePlayButton];
    [self onProgress];
    [self onLyrics];
}

- (void)updatePlayButton {
    YXMusicPlayer *p = [YXMusicPlayer shared];
    [self.playButton setImage:[UIImage systemImageNamed:(p.isPlaying ? @"pause.fill" : @"play.fill")] forState:UIControlStateNormal];
}

- (void)onStateChanged {
    [self refreshAll];
}

- (void)onProgress {
    if (self.dragging) return;
    YXMusicPlayer *p = [YXMusicPlayer shared];
    double duration = p.duration > 0 ? p.duration : 0;
    double cur = MAX(0, MIN(p.currentTime, duration > 0 ? duration : p.currentTime));
    self.slider.maximumValue = duration > 0 ? duration : 1;
    self.slider.value = duration > 0 ? (float)cur : 0;
    self.leftTimeLabel.text = [self fmt:cur];
    self.rightTimeLabel.text = [self fmt:duration];
}

- (void)onLyrics {
    YXMusicPlayer *p = [YXMusicPlayer shared];
    self.lyricsView.text = p.lyricsText.length ? p.lyricsText : @"（暂无歌词）";
}

- (void)onSliderBegan { self.dragging = YES; }
- (void)onSliderChanged {
    double t = self.slider.value;
    self.leftTimeLabel.text = [self fmt:t];
    self.rightTimeLabel.text = [self fmt:[YXMusicPlayer shared].duration];
}
- (void)onSliderEnded {
    self.dragging = NO;
    [[YXMusicPlayer shared] seekToTime:self.slider.value];
}
- (void)onPlayPause { [[YXMusicPlayer shared] togglePlayPause]; [self updatePlayButton]; }
- (void)onPrev { [[YXMusicPlayer shared] playPrevious]; }
- (void)onNext { [[YXMusicPlayer shared] playNext]; }

@end
