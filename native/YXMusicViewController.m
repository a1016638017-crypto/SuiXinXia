//
//  YXMusicViewController.m
//  随心下 —— 音乐搜索页（全新界面）
//  顶部大标题 + 胶囊搜索条 + 音源标签；结果卡片列表；空状态推荐；底部悬浮迷你播放器
//

#import "YXMusicViewController.h"
#import "YXMusicApi.h"
#import "YXMusicAccount.h"
#import "YXMusicPlayer.h"
#import "YXMusicNowPlayingViewController.h"
#import "YXDownloadManager.h"
#import "YXHTTP.h"
#import "YXRemoteImage.h"
#import "YXUI.h"

static NSString *const kYXMusicSearchHistoryKey = @"musicSearchHistory";
static const NSUInteger kYXMusicSearchHistoryLimit = 10;

static inline UIColor *YXMusicSourceColor(NSString *source) {
    if ([source isEqualToString:@"netease"]) return [UIColor colorWithRed:0.90 green:0.16 blue:0.22 alpha:1.0];
    if ([source isEqualToString:@"qq"])      return [UIColor colorWithRed:0.18 green:0.72 blue:0.46 alpha:1.0];
    if ([source isEqualToString:@"kugou"])   return [UIColor colorWithRed:0.17 green:0.48 blue:1.0 alpha:1.0];
    if ([source isEqualToString:@"kuwo"])    return [UIColor colorWithRed:0.96 green:0.60 blue:0.12 alpha:1.0];
    if ([source isEqualToString:@"migu"])    return [UIColor colorWithRed:0.98 green:0.25 blue:0.42 alpha:1.0];
    return [UIColor systemGrayColor];
}

@interface YXSourceChip : UIControl
@property (nonatomic, copy) NSString *sourceID;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UIView *dotView;
@property (nonatomic, strong) UIColor *brandColor;
- (instancetype)initWithSourceID:(NSString *)sid name:(NSString *)name color:(UIColor *)color;
@end

@implementation YXSourceChip
- (instancetype)initWithSourceID:(NSString *)sid name:(NSString *)name color:(UIColor *)color {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.sourceID = sid;
        self.brandColor = color;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        self.layer.cornerRadius = 17;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 1;

        self.dotView = [UIView new];
        self.dotView.translatesAutoresizingMaskIntoConstraints = NO;
        self.dotView.userInteractionEnabled = NO;
        self.dotView.layer.cornerRadius = 3;
        [self addSubview:self.dotView];

        self.nameLabel = [UILabel new];
        self.nameLabel.translatesAutoresizingMaskIntoConstraints = NO;
        self.nameLabel.userInteractionEnabled = NO;
        self.nameLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        self.nameLabel.text = name;
        [self addSubview:self.nameLabel];

        [NSLayoutConstraint activateConstraints:@[
            [self.dotView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:12],
            [self.dotView.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [self.dotView.widthAnchor constraintEqualToConstant:6],
            [self.dotView.heightAnchor constraintEqualToConstant:6],
            [self.nameLabel.leadingAnchor constraintEqualToAnchor:self.dotView.trailingAnchor constant:6],
            [self.nameLabel.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-14],
            [self.nameLabel.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [self.heightAnchor constraintEqualToConstant:34],
        ]];
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
        self.accessibilityLabel = name;
        self.accessibilityIdentifier = sid;
        [self updateChipStyle];
    }
    return self;
}

- (CGSize)intrinsicContentSize {
    CGSize ts = [self.nameLabel sizeThatFits:CGSizeMake(CGFLOAT_MAX, 24)];
    return CGSizeMake(12 + 6 + 6 + ceil(ts.width) + 14, 34);
}

- (void)setSelected:(BOOL)selected {
    [super setSelected:selected];
    [self updateChipStyle];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.72 : 1.0;
}

- (void)updateChipStyle {
    if (self.selected) {
        self.backgroundColor = self.brandColor;
        self.layer.borderColor = self.brandColor.CGColor;
        self.nameLabel.textColor = [UIColor whiteColor];
        self.dotView.backgroundColor = [UIColor colorWithWhite:1 alpha:0.92];
    } else {
        self.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        self.layer.borderColor = [UIColor separatorColor].CGColor;
        self.nameLabel.textColor = [UIColor labelColor];
        self.dotView.backgroundColor = self.brandColor;
    }
}
@end

@interface YXTagFlowView : UIView
@property (nonatomic, assign) CGFloat preferredWidth;
@property (nonatomic, assign) CGFloat hSpacing;
@property (nonatomic, assign) CGFloat vSpacing;
- (void)setTagViews:(NSArray<UIView *> *)views;
@end

@implementation YXTagFlowView {
    NSArray<UIView *> *_tagViews;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _tagViews = @[];
        _hSpacing = 8;
        _vSpacing = 8;
        self.backgroundColor = [UIColor clearColor];
    }
    return self;
}

- (BOOL)isOpaque { return NO; }

- (void)setTagViews:(NSArray<UIView *> *)views {
    for (UIView *old in _tagViews) [old removeFromSuperview];
    _tagViews = [views copy] ?: @[];
    for (UIView *v in _tagViews) [self addSubview:v];
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout];
}

- (CGFloat)flowHeightForWidth:(CGFloat)width applyLayout:(BOOL)apply {
    if (_tagViews.count == 0 || width <= 0) return 0;
    CGFloat x = 0, y = 0, rowHeight = 0;
    for (UIView *v in _tagViews) {
        CGSize fit = [v sizeThatFits:CGSizeMake(width, 34)];
        CGFloat w = MIN(MAX(ceil(fit.width), 44.0), width);
        CGFloat h = 34;
        if (x > 0 && x + w > width + 0.5) {
            x = 0;
            y += rowHeight + self.vSpacing;
            rowHeight = 0;
        }
        if (apply) v.frame = CGRectMake(x, y, w, h);
        x += w + self.hSpacing;
        rowHeight = MAX(rowHeight, h);
    }
    return y + rowHeight;
}

- (CGSize)intrinsicContentSize {
    CGFloat width = self.preferredWidth > 0 ? self.preferredWidth : self.bounds.size.width;
    if (width <= 0) return CGSizeMake(UIViewNoIntrinsicMetric, 0);
    CGFloat h = [self flowHeightForWidth:width applyLayout:NO];
    return CGSizeMake(UIViewNoIntrinsicMetric, ceil(h));
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    if (width <= 0) return;
    if (self.preferredWidth <= 0 || fabs(width - self.preferredWidth) > 0.5) {
        self.preferredWidth = width;
        [self invalidateIntrinsicContentSize];
    }
    [self flowHeightForWidth:width applyLayout:YES];
}

@end

@interface YXMusicViewController () <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>
@property (nonatomic, strong) UITextField *searchField;
@property (nonatomic, strong) UIButton *searchButton;
@property (nonatomic, strong) UIStackView *sourceStack;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *emptyState;
@property (nonatomic, strong) UIView *historyHeaderRow;
@property (nonatomic, strong) YXTagFlowView *historyFlow;
@property (nonatomic, strong) UIView *historyDivider;
@property (nonatomic, strong) UILabel *hotTitleLabel;
@property (nonatomic, strong) YXTagFlowView *hotFlow;
@property (nonatomic, copy) NSArray<NSString *> *hotWords;
@property (nonatomic, strong) NSMutableArray<NSString *> *searchHistory;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *songs;
@property (nonatomic, strong) NSMutableArray<YXSourceChip *> *sourceButtons;
@property (nonatomic, strong) NSMutableArray<NSString *> *selectedSources;

@property (nonatomic, strong) UIView *miniBar;
@property (nonatomic, strong) UIImageView *miniCover;
@property (nonatomic, strong) UILabel *miniTitle;
@property (nonatomic, strong) UILabel *miniArtist;
@property (nonatomic, strong) UIButton *miniPlayButton;
@property (nonatomic, strong) UIButton *miniNextButton;
@property (nonatomic, strong) UIProgressView *miniProgress;
@property (nonatomic, strong) NSLayoutConstraint *miniBottomConstraint;

@property (nonatomic, assign) BOOL searching;
@property (nonatomic, copy) NSArray<NSDictionary *> *preloadSongs;
@property (nonatomic, copy) NSString *preloadTitle;
@property (nonatomic, assign) BOOL autoPlayFirst;
@end

@implementation YXMusicViewController

- (instancetype)initWithSongs:(NSArray<NSDictionary *> *)songs title:(NSString *)title autoPlay:(BOOL)autoPlay {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _preloadSongs = [songs copy] ?: @[];
        _preloadTitle = [title copy] ?: @"音乐";
        _autoPlayFirst = autoPlay;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"音乐";
    self.navigationController.navigationBar.prefersLargeTitles = NO;
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.songs = [NSMutableArray array];
    self.sourceButtons = [NSMutableArray array];
    self.selectedSources = [[YXMusicApi selectedSourceIDs] mutableCopy];
    self.searchHistory = [NSMutableArray array];
    for (id item in [[NSUserDefaults standardUserDefaults] arrayForKey:kYXMusicSearchHistoryKey] ?: @[]) {
        if ([item isKindOfClass:[NSString class]] && [(NSString *)item length] > 0 && ![self.searchHistory containsObject:item]) {
            [self.searchHistory addObject:item];
            if (self.searchHistory.count >= kYXMusicSearchHistoryLimit) break;
        }
    }

    [self buildUI];
    [self reloadSourceButtons];
    [self refreshMiniPlayer];
    [self updateEmptyState];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(onPlayerState) name:YXMusicPlayerStateDidChange object:nil];
    [nc addObserver:self selector:@selector(onPlayerProgress) name:YXMusicPlayerProgressDidChange object:nil];
    [nc addObserver:self selector:@selector(onPlayerError:) name:YXMusicPlayerErrorDidChange object:nil];

    if (self.preloadSongs.count > 0) {
        [self.songs setArray:self.preloadSongs];
        self.title = self.preloadTitle.length ? self.preloadTitle : @"音乐";
        [self.tableView reloadData];
        [self updateEmptyState];
        self.statusLabel.text = self.searching ? @"" : [NSString stringWithFormat:@"共 %lu 首 · 点歌名播放，点右侧按钮下载", (unsigned long)self.songs.count];
        if (self.autoPlayFirst) [[YXMusicPlayer shared] playSongs:[self.songs copy] startIndex:0];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationController.navigationBar.prefersLargeTitles = NO;
    [self refreshMiniPlayer];
}

#pragma mark - 界面搭建

- (void)buildUI {
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;

    // ===== 顶部：标题 + 副标题 =====
    UILabel *heroTitle = [UILabel new];
    heroTitle.translatesAutoresizingMaskIntoConstraints = NO;
    heroTitle.text = @"发现音乐";
    heroTitle.font = [UIFont systemFontOfSize:28 weight:UIFontWeightHeavy];
    heroTitle.textColor = [UIColor labelColor];
    [self.view addSubview:heroTitle];

    UILabel *heroSub = [UILabel new];
    heroSub.translatesAutoresizingMaskIntoConstraints = NO;
    heroSub.text = @"网易云 · QQ · 酷狗 · 酷我 · 咪咕 · 本机直连";
    heroSub.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    heroSub.textColor = [UIColor secondaryLabelColor];
    [self.view addSubview:heroSub];

    // ===== 搜索条 =====
    UIView *searchWrap = [UIView new];
    searchWrap.translatesAutoresizingMaskIntoConstraints = NO;
    searchWrap.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    searchWrap.layer.cornerRadius = 23;
    searchWrap.layer.cornerCurve = kCACornerCurveContinuous;
    searchWrap.layer.shadowColor = [UIColor blackColor].CGColor;
    searchWrap.layer.shadowOpacity = 0.08;
    searchWrap.layer.shadowRadius = 10;
    searchWrap.layer.shadowOffset = CGSizeMake(0, 3);
    [self.view addSubview:searchWrap];

    UIImageView *searchIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"magnifyingglass"]];
    searchIcon.translatesAutoresizingMaskIntoConstraints = NO;
    searchIcon.tintColor = [UIColor secondaryLabelColor];
    [searchWrap addSubview:searchIcon];

    self.searchField = [UITextField new];
    self.searchField.translatesAutoresizingMaskIntoConstraints = NO;
    self.searchField.placeholder = @"歌名 / 歌手 / 粘贴音乐链接";
    self.searchField.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
    self.searchField.returnKeyType = UIReturnKeySearch;
    self.searchField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.searchField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.searchField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.searchField.delegate = self;
    [searchWrap addSubview:self.searchField];

    self.searchButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.searchButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.searchButton setTitle:@"搜索" forState:UIControlStateNormal];
    [self.searchButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.searchButton.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    self.searchButton.backgroundColor = YXAccentColor();
    self.searchButton.layer.cornerRadius = 16;
    self.searchButton.layer.cornerCurve = kCACornerCurveContinuous;
    [self.searchButton addTarget:self action:@selector(onSearchTapped) forControlEvents:UIControlEventTouchUpInside];
    [searchWrap addSubview:self.searchButton];

    [NSLayoutConstraint activateConstraints:@[
        [heroTitle.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [heroTitle.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [heroSub.topAnchor constraintEqualToAnchor:heroTitle.bottomAnchor constant:2],
        [heroSub.leadingAnchor constraintEqualToAnchor:heroTitle.leadingAnchor],

        [searchWrap.topAnchor constraintEqualToAnchor:heroSub.bottomAnchor constant:12],
        [searchWrap.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:18],
        [searchWrap.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-18],
        [searchWrap.heightAnchor constraintEqualToConstant:46],

        [searchIcon.leadingAnchor constraintEqualToAnchor:searchWrap.leadingAnchor constant:14],
        [searchIcon.centerYAnchor constraintEqualToAnchor:searchWrap.centerYAnchor],
        [searchIcon.widthAnchor constraintEqualToConstant:20],
        [searchIcon.heightAnchor constraintEqualToConstant:20],

        [self.searchField.leadingAnchor constraintEqualToAnchor:searchIcon.trailingAnchor constant:8],
        [self.searchField.centerYAnchor constraintEqualToAnchor:searchWrap.centerYAnchor],
        [self.searchField.heightAnchor constraintEqualToAnchor:searchWrap.heightAnchor],
        [self.searchField.trailingAnchor constraintEqualToAnchor:self.searchButton.leadingAnchor constant:-6],

        [self.searchButton.trailingAnchor constraintEqualToAnchor:searchWrap.trailingAnchor constant:-6],
        [self.searchButton.centerYAnchor constraintEqualToAnchor:searchWrap.centerYAnchor],
        [self.searchButton.widthAnchor constraintEqualToConstant:58],
        [self.searchButton.heightAnchor constraintEqualToConstant:32],
    ]];

    // ===== 音源标签 =====
    UIScrollView *sourceScroll = [UIScrollView new];
    sourceScroll.translatesAutoresizingMaskIntoConstraints = NO;
    sourceScroll.showsHorizontalScrollIndicator = NO;
    sourceScroll.alwaysBounceHorizontal = YES;
    [self.view addSubview:sourceScroll];

    self.sourceStack = [UIStackView new];
    self.sourceStack.translatesAutoresizingMaskIntoConstraints = NO;
    self.sourceStack.axis = UILayoutConstraintAxisHorizontal;
    self.sourceStack.spacing = 8;
    self.sourceStack.alignment = UIStackViewAlignmentCenter;
    [sourceScroll addSubview:self.sourceStack];
    [NSLayoutConstraint activateConstraints:@[
        [sourceScroll.topAnchor constraintEqualToAnchor:searchWrap.bottomAnchor constant:10],
        [sourceScroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [sourceScroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [sourceScroll.heightAnchor constraintEqualToConstant:36],
        [self.sourceStack.leadingAnchor constraintEqualToAnchor:sourceScroll.contentLayoutGuide.leadingAnchor constant:18],
        [self.sourceStack.trailingAnchor constraintEqualToAnchor:sourceScroll.contentLayoutGuide.trailingAnchor constant:-18],
        [self.sourceStack.topAnchor constraintEqualToAnchor:sourceScroll.contentLayoutGuide.topAnchor],
        [self.sourceStack.bottomAnchor constraintEqualToAnchor:sourceScroll.contentLayoutGuide.bottomAnchor],
        [self.sourceStack.heightAnchor constraintEqualToAnchor:sourceScroll.frameLayoutGuide.heightAnchor],
    ]];

    for (NSDictionary *src in [YXMusicApi allSources]) {
        NSString *sid = src[@"id"] ?: @"";
        YXSourceChip *chip = [[YXSourceChip alloc] initWithSourceID:sid name:src[@"name"] ?: @"" color:YXMusicSourceColor(sid)];
        [chip addTarget:self action:@selector(onSourceTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.sourceButtons addObject:chip];
        [self.sourceStack addArrangedSubview:chip];
    }

    // ===== 状态行 =====
    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.translatesAutoresizingMaskIntoConstraints = NO;
    self.spinner.hidesWhenStopped = YES;
    [self.view addSubview:self.spinner];

    self.statusLabel = [UILabel new];
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    self.statusLabel.textColor = [UIColor secondaryLabelColor];
    self.statusLabel.numberOfLines = 2;
    self.statusLabel.text = @"";
    [self.view addSubview:self.statusLabel];
    [NSLayoutConstraint activateConstraints:@[
        [self.spinner.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [self.spinner.topAnchor constraintEqualToAnchor:sourceScroll.bottomAnchor constant:8],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:self.spinner.trailingAnchor constant:6],
        [self.statusLabel.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [self.statusLabel.centerYAnchor constraintEqualToAnchor:self.spinner.centerYAnchor],
    ]];

    // ===== 结果列表 =====
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = 86;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.contentInset = UIEdgeInsetsMake(2, 0, 90, 0);
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.spinner.bottomAnchor constant:4],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    // ===== 空状态 =====
    [self buildEmptyState];

    // ===== 迷你播放器 =====
    [self buildMiniPlayer];
}

- (void)buildEmptyState {
    // 整片空状态放进可滚动区域：顶部对齐、内容居中，历史多时也不会被迷你播放器裁切
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.showsVerticalScrollIndicator = NO;
    scroll.alwaysBounceVertical = YES;
    scroll.backgroundColor = [UIColor clearColor];
    self.emptyState = scroll;
    [self.view addSubview:scroll];

    UIStackView *stack = [UIStackView new];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 0;
    [scroll addSubview:stack];

    // ===== 顶部欢迎区 =====
    UIView *iconCircle = [UIView new];
    iconCircle.translatesAutoresizingMaskIntoConstraints = NO;
    iconCircle.backgroundColor = [YXAccentColor() colorWithAlphaComponent:0.11];
    iconCircle.layer.cornerRadius = 38;
    [stack addArrangedSubview:iconCircle];
    [iconCircle.widthAnchor constraintEqualToConstant:76].active = YES;
    [iconCircle.heightAnchor constraintEqualToConstant:76].active = YES;

    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"music.note.list"]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.tintColor = YXAccentColor();
    icon.contentMode = UIViewContentModeScaleAspectFit;
    [iconCircle addSubview:icon];
    [NSLayoutConstraint activateConstraints:@[
        [icon.centerXAnchor constraintEqualToAnchor:iconCircle.centerXAnchor],
        [icon.centerYAnchor constraintEqualToAnchor:iconCircle.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:32],
        [icon.heightAnchor constraintEqualToConstant:32],
    ]];

    UILabel *title = [UILabel new];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = @"想听什么？";
    title.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold];
    title.textColor = [UIColor labelColor];
    title.textAlignment = NSTextAlignmentCenter;
    [stack addArrangedSubview:title];
    [stack setCustomSpacing:14 afterView:iconCircle];

    UILabel *sub = [UILabel new];
    sub.translatesAutoresizingMaskIntoConstraints = NO;
    sub.text = @"搜歌名、歌手，或粘贴音乐分享链接";
    sub.font = [UIFont systemFontOfSize:14 weight:UIFontWeightRegular];
    sub.textColor = [UIColor secondaryLabelColor];
    sub.textAlignment = NSTextAlignmentCenter;
    sub.numberOfLines = 2;
    [stack addArrangedSubview:sub];
    [stack setCustomSpacing:6 afterView:title];
    [sub.widthAnchor constraintLessThanOrEqualToConstant:300].active = YES;

    // ===== 搜索发现卡片（最近搜索 + 热门搜索，统一左对齐、自动换行） =====
    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 20;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 1;
    card.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.35].CGColor;
    [stack addArrangedSubview:card];
    [stack setCustomSpacing:24 afterView:sub];
    [card.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;

    UIStackView *cardStack = [UIStackView new];
    cardStack.translatesAutoresizingMaskIntoConstraints = NO;
    cardStack.axis = UILayoutConstraintAxisVertical;
    cardStack.alignment = UIStackViewAlignmentFill;
    cardStack.spacing = 0;
    [card addSubview:cardStack];
    [NSLayoutConstraint activateConstraints:@[
        [cardStack.topAnchor constraintEqualToAnchor:card.topAnchor constant:16],
        [cardStack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [cardStack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [cardStack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-16],
    ]];

    // 最近搜索标题行
    self.historyHeaderRow = [UIView new];
    self.historyHeaderRow.translatesAutoresizingMaskIntoConstraints = NO;
    [cardStack addArrangedSubview:self.historyHeaderRow];

    UILabel *hisTitle = [UILabel new];
    hisTitle.translatesAutoresizingMaskIntoConstraints = NO;
    hisTitle.text = @"最近搜索";
    hisTitle.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    hisTitle.textColor = [UIColor labelColor];
    [self.historyHeaderRow addSubview:hisTitle];

    UIButton *clearBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    clearBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [clearBtn setTitle:@"清空" forState:UIControlStateNormal];
    [clearBtn setTitleColor:[UIColor secondaryLabelColor] forState:UIControlStateNormal];
    clearBtn.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    clearBtn.contentEdgeInsets = UIEdgeInsetsMake(4, 10, 4, 0);
    [clearBtn addTarget:self action:@selector(onClearHistoryTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.historyHeaderRow addSubview:clearBtn];
    [NSLayoutConstraint activateConstraints:@[
        [hisTitle.topAnchor constraintEqualToAnchor:self.historyHeaderRow.topAnchor],
        [hisTitle.bottomAnchor constraintEqualToAnchor:self.historyHeaderRow.bottomAnchor],
        [hisTitle.leadingAnchor constraintEqualToAnchor:self.historyHeaderRow.leadingAnchor],
        [clearBtn.centerYAnchor constraintEqualToAnchor:hisTitle.centerYAnchor],
        [clearBtn.trailingAnchor constraintEqualToAnchor:self.historyHeaderRow.trailingAnchor],
        [clearBtn.heightAnchor constraintEqualToConstant:24],
    ]];

    self.historyFlow = [YXTagFlowView new];
    self.historyFlow.translatesAutoresizingMaskIntoConstraints = NO;
    self.historyFlow.preferredWidth = MAX(220, UIScreen.mainScreen.bounds.size.width - 44 - 32);
    [cardStack addArrangedSubview:self.historyFlow];
    [cardStack setCustomSpacing:10 afterView:self.historyHeaderRow];

    self.historyDivider = [UIView new];
    self.historyDivider.translatesAutoresizingMaskIntoConstraints = NO;
    self.historyDivider.backgroundColor = [[UIColor separatorColor] colorWithAlphaComponent:0.55];
    [cardStack addArrangedSubview:self.historyDivider];
    [self.historyDivider.heightAnchor constraintEqualToConstant:1].active = YES;
    [cardStack setCustomSpacing:14 afterView:self.historyFlow];
    [cardStack setCustomSpacing:14 afterView:self.historyDivider];

    // 热门搜索标题
    self.hotTitleLabel = [UILabel new];
    self.hotTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.hotTitleLabel.text = @"热门搜索";
    self.hotTitleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    self.hotTitleLabel.textColor = [UIColor labelColor];
    [cardStack addArrangedSubview:self.hotTitleLabel];

    self.hotFlow = [YXTagFlowView new];
    self.hotFlow.translatesAutoresizingMaskIntoConstraints = NO;
    self.hotFlow.preferredWidth = MAX(220, UIScreen.mainScreen.bounds.size.width - 44 - 32);
    [cardStack addArrangedSubview:self.hotFlow];
    [cardStack setCustomSpacing:10 afterView:self.hotTitleLabel];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.tableView.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:28],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-120],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:22],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-22],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-44],
    ]];

    self.hotWords = @[@"晴天", @"稻香", @"夜曲", @"七里香", @"告白气球", @"孤勇者"];
    [self refreshHistoryUI];
}

- (UIButton *)makeTagButtonWithTitle:(NSString *)title action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor labelColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    b.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    b.backgroundColor = [UIColor systemGroupedBackgroundColor];
    b.contentEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 14);
    b.layer.cornerRadius = 17;
    b.layer.cornerCurve = kCACornerCurveContinuous;
    b.layer.borderWidth = 1;
    b.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.45].CGColor;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    b.accessibilityLabel = title;
    return b;
}

#pragma mark - 搜索历史

- (void)refreshHistoryUI {
    NSMutableArray<UIView *> *hisTags = [NSMutableArray array];
    for (NSString *kw in self.searchHistory) {
        if (kw.length == 0) continue;
        UIButton *b = [self makeTagButtonWithTitle:kw action:@selector(onHistoryTapped:)];
        [hisTags addObject:b];
    }
    [self.historyFlow setTagViews:hisTags];
    BOOL hasHistory = (hisTags.count > 0);
    self.historyHeaderRow.hidden = !hasHistory;
    self.historyFlow.hidden = !hasHistory;
    self.historyDivider.hidden = !hasHistory;

    // 热门词过滤掉已经在最近搜索里的，避免同一页出现重复标签
    NSMutableArray<UIView *> *hotTags = [NSMutableArray array];
    for (NSString *w in self.hotWords) {
        BOOL duplicated = NO;
        for (NSString *old in self.searchHistory) {
            if ([old caseInsensitiveCompare:w] == NSOrderedSame) { duplicated = YES; break; }
        }
        if (duplicated) continue;
        UIButton *b = [self makeTagButtonWithTitle:w action:@selector(onSuggestionTapped:)];
        [hotTags addObject:b];
    }
    [self.hotFlow setTagViews:hotTags];
    BOOL hasHot = (hotTags.count > 0);
    self.hotTitleLabel.hidden = !hasHot;
    self.hotFlow.hidden = !hasHot;

    [self.historyFlow invalidateIntrinsicContentSize];
    [self.hotFlow invalidateIntrinsicContentSize];
}

- (void)saveSearchHistory {
    [[NSUserDefaults standardUserDefaults] setObject:[self.searchHistory copy] forKey:kYXMusicSearchHistoryKey];
}

- (void)recordSearchHistory:(NSString *)keyword {
    NSString *kw = [keyword stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (kw.length == 0) return;
    for (NSInteger i = (NSInteger)self.searchHistory.count - 1; i >= 0; i--) {
        NSString *old = self.searchHistory[(NSUInteger)i];
        if ([old caseInsensitiveCompare:kw] == NSOrderedSame) [self.searchHistory removeObjectAtIndex:(NSUInteger)i];
    }
    [self.searchHistory insertObject:kw atIndex:0];
    while (self.searchHistory.count > kYXMusicSearchHistoryLimit) [self.searchHistory removeLastObject];
    [self saveSearchHistory];
    [self refreshHistoryUI];
}

- (void)onHistoryTapped:(UIButton *)sender {
    NSString *kw = sender.currentTitle ?: @"";
    if (kw.length == 0) return;
    self.searchField.text = kw;
    [self onSearchTapped];
}

- (void)onClearHistoryTapped {
    [self.searchHistory removeAllObjects];
    [self saveSearchHistory];
    [self refreshHistoryUI];
}

- (void)buildMiniPlayer {
    self.miniBar = [UIView new];
    self.miniBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.miniBar.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    self.miniBar.layer.cornerRadius = 20;
    self.miniBar.layer.cornerCurve = kCACornerCurveContinuous;
    self.miniBar.layer.shadowColor = [UIColor blackColor].CGColor;
    self.miniBar.layer.shadowOpacity = 0.16;
    self.miniBar.layer.shadowRadius = 16;
    self.miniBar.layer.shadowOffset = CGSizeMake(0, 6);
    [self.view addSubview:self.miniBar];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onMiniBarTapped)];
    [self.miniBar addGestureRecognizer:tap];

    self.miniCover = [[UIImageView alloc] init];
    self.miniCover.translatesAutoresizingMaskIntoConstraints = NO;
    self.miniCover.contentMode = UIViewContentModeScaleAspectFill;
    self.miniCover.clipsToBounds = YES;
    self.miniCover.layer.cornerRadius = 12;
    self.miniCover.layer.cornerCurve = kCACornerCurveContinuous;
    self.miniCover.backgroundColor = [UIColor tertiarySystemFillColor];
    self.miniCover.image = [UIImage systemImageNamed:@"music.note"];
    self.miniCover.tintColor = [UIColor secondaryLabelColor];
    [self.miniBar addSubview:self.miniCover];

    self.miniTitle = [UILabel new];
    self.miniTitle.translatesAutoresizingMaskIntoConstraints = NO;
    self.miniTitle.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    self.miniTitle.textColor = [UIColor labelColor];
    [self.miniBar addSubview:self.miniTitle];

    self.miniArtist = [UILabel new];
    self.miniArtist.translatesAutoresizingMaskIntoConstraints = NO;
    self.miniArtist.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
    self.miniArtist.textColor = [UIColor secondaryLabelColor];
    [self.miniBar addSubview:self.miniArtist];

    self.miniPlayButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.miniPlayButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.miniPlayButton.tintColor = YXAccentColor();
    [self.miniPlayButton addTarget:self action:@selector(onMiniPlayTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.miniBar addSubview:self.miniPlayButton];

    self.miniNextButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.miniNextButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.miniNextButton.tintColor = [UIColor labelColor];
    [self.miniNextButton setImage:[UIImage systemImageNamed:@"forward.end.fill"] forState:UIControlStateNormal];
    [self.miniNextButton addTarget:self action:@selector(onMiniNextTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.miniBar addSubview:self.miniNextButton];

    self.miniProgress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleBar];
    self.miniProgress.translatesAutoresizingMaskIntoConstraints = NO;
    self.miniProgress.progressTintColor = YXAccentColor();
    self.miniProgress.trackTintColor = [UIColor systemFillColor];
    self.miniProgress.progress = 0;
    self.miniProgress.layer.cornerRadius = 1;
    self.miniProgress.clipsToBounds = YES;
    [self.miniBar addSubview:self.miniProgress];

    self.miniBottomConstraint = [self.miniBar.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-8];
    [NSLayoutConstraint activateConstraints:@[
        [self.miniBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [self.miniBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
        self.miniBottomConstraint,
        [self.miniBar.heightAnchor constraintEqualToConstant:66],

        [self.miniCover.leadingAnchor constraintEqualToAnchor:self.miniBar.leadingAnchor constant:10],
        [self.miniCover.centerYAnchor constraintEqualToAnchor:self.miniBar.centerYAnchor constant:-1],
        [self.miniCover.widthAnchor constraintEqualToConstant:46],
        [self.miniCover.heightAnchor constraintEqualToConstant:46],

        [self.miniTitle.leadingAnchor constraintEqualToAnchor:self.miniCover.trailingAnchor constant:10],
        [self.miniTitle.topAnchor constraintEqualToAnchor:self.miniBar.topAnchor constant:12],
        [self.miniTitle.trailingAnchor constraintLessThanOrEqualToAnchor:self.miniPlayButton.leadingAnchor constant:-8],

        [self.miniArtist.leadingAnchor constraintEqualToAnchor:self.miniTitle.leadingAnchor],
        [self.miniArtist.topAnchor constraintEqualToAnchor:self.miniTitle.bottomAnchor constant:2],
        [self.miniArtist.trailingAnchor constraintLessThanOrEqualToAnchor:self.miniPlayButton.leadingAnchor constant:-8],

        [self.miniPlayButton.trailingAnchor constraintEqualToAnchor:self.miniNextButton.leadingAnchor constant:-10],
        [self.miniPlayButton.centerYAnchor constraintEqualToAnchor:self.miniBar.centerYAnchor constant:-1],
        [self.miniPlayButton.widthAnchor constraintEqualToConstant:40],
        [self.miniPlayButton.heightAnchor constraintEqualToConstant:40],

        [self.miniNextButton.trailingAnchor constraintEqualToAnchor:self.miniBar.trailingAnchor constant:-16],
        [self.miniNextButton.centerYAnchor constraintEqualToAnchor:self.miniBar.centerYAnchor constant:-1],
        [self.miniNextButton.widthAnchor constraintEqualToConstant:36],
        [self.miniNextButton.heightAnchor constraintEqualToConstant:36],

        [self.miniProgress.leadingAnchor constraintEqualToAnchor:self.miniBar.leadingAnchor constant:14],
        [self.miniProgress.trailingAnchor constraintEqualToAnchor:self.miniBar.trailingAnchor constant:-14],
        [self.miniProgress.bottomAnchor constraintEqualToAnchor:self.miniBar.bottomAnchor constant:-8],
        [self.miniProgress.heightAnchor constraintEqualToConstant:2.5],
    ]];
}

#pragma mark - 音源标签

- (void)reloadSourceButtons {
    for (YXSourceChip *chip in self.sourceButtons) {
        chip.selected = [self.selectedSources containsObject:chip.sourceID ?: @""];
    }
}

- (void)onSourceTapped:(YXSourceChip *)sender {
    NSString *sid = sender.sourceID ?: @"";
    if (sid.length == 0) return;
    if ([self.selectedSources containsObject:sid]) {
        if (self.selectedSources.count <= 1) {
            YXShowToast(self, @"至少保留一个音源");
            return;
        }
        [self.selectedSources removeObject:sid];
    } else {
        [self.selectedSources addObject:sid];
    }
    [YXMusicApi setSelectedSourceIDs:self.selectedSources];
    [self reloadSourceButtons];
}

#pragma mark - 搜索

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    [self onSearchTapped];
    return YES;
}

- (void)onSuggestionTapped:(UIButton *)sender {
    self.searchField.text = sender.currentTitle ?: @"";
    [self onSearchTapped];
}

- (void)updateEmptyState {
    BOOL empty = self.songs.count == 0;
    self.emptyState.hidden = !empty;
    self.tableView.hidden = empty && self.searching;
}

- (void)onSearchTapped {
    [self.searchField resignFirstResponder];
    if (self.searching) return;
    NSString *raw = [self.searchField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (raw.length == 0) { YXShowToast(self, @"请输入歌名 / 歌手 / 音乐链接"); return; }

    NSString *shareURL = [YXMusicApi firstURLInText:raw];
    NSString *query = shareURL.length ? shareURL : raw;
    if (shareURL.length == 0) [self recordSearchHistory:raw];
    self.searching = YES;
    [self.spinner startAnimating];
    self.statusLabel.textColor = [UIColor secondaryLabelColor];
    self.statusLabel.text = shareURL.length ? @"正在解析分享链接…" : @"正在同时搜索多个音源…";
    self.searchButton.enabled = NO;
    self.searchButton.alpha = 0.5;
    self.emptyState.hidden = YES;
    self.tableView.hidden = NO;

    NSArray<NSString *> *sources = [self.selectedSources copy];
    __weak typeof(self) weakSelf = self;
    [YXMusicApi searchKeyword:query sources:sources completion:^(NSDictionary *result, NSString *error) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        s.searching = NO;
        s.searchButton.enabled = YES;
        s.searchButton.alpha = 1.0;
        [s.spinner stopAnimating];
        if (error.length) {
            s.statusLabel.textColor = [UIColor systemRedColor];
            s.statusLabel.text = error;
            [s.songs removeAllObjects];
            [s.tableView reloadData];
            s.emptyState.hidden = NO;
            YXShowToast(s, error);
            return;
        }
        NSArray *list = [result[@"songs"] isKindOfClass:[NSArray class]] ? result[@"songs"] : @[];
        NSMutableArray<NSDictionary *> *valid = [NSMutableArray array];
        for (id item in list) {
            if (![item isKindOfClass:[NSDictionary class]]) continue;
            NSDictionary *song = (NSDictionary *)item;
            if ([song[@"is_invalid"] isKindOfClass:[NSNumber class]] && [song[@"is_invalid"] boolValue]) continue;
            id sid = song[@"id"];
            if (![sid isKindOfClass:[NSString class]] && ![sid isKindOfClass:[NSNumber class]]) continue;
            [valid addObject:song];
        }
        [s.songs setArray:valid];
        [s.tableView reloadData];
        s.tableView.contentOffset = CGPointMake(0, -s.tableView.contentInset.top);
        [s updateEmptyState];

        NSString *type = [result[@"type"] isKindOfClass:[NSString class]] ? result[@"type"] : @"song";
        NSMutableString *status = [NSMutableString string];
        if ([type isEqualToString:@"playlist"] || [type isEqualToString:@"album"]) {
            NSDictionary *pl = [result[@"playlist"] isKindOfClass:[NSDictionary class]] ? result[@"playlist"] : nil;
            NSString *plName = [pl[@"name"] isKindOfClass:[NSString class]] ? pl[@"name"] : @"";
            [status appendFormat:@"%@%@ · %lu 首", [type isEqualToString:@"album"] ? @"专辑" : @"歌单", plName, (unsigned long)valid.count];
        } else if (valid.count > 0) {
            [status appendFormat:@"找到 %lu 首歌 · 点歌名播放", (unsigned long)valid.count];
        } else {
            [status appendString:@"没有找到歌曲，换个关键词试试"];
        }
        NSDictionary *errs = [result[@"errors"] isKindOfClass:[NSDictionary class]] ? result[@"errors"] : nil;
        if (errs.count > 0) {
            NSMutableArray *names = [NSMutableArray array];
            for (NSString *src in errs) [names addObject:[YXMusicApi sourceDisplayName:src]];
            [status appendFormat:@"（%@ 暂时不可用）", [names componentsJoinedByString:@"、"]];
        }
        s.statusLabel.textColor = [UIColor secondaryLabelColor];
        s.statusLabel.text = status;
    }];
}

#pragma mark - 表格

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.songs.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"song";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;

        UIView *card = [UIView new];
        card.tag = 201;
        card.translatesAutoresizingMaskIntoConstraints = NO;
        card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        card.layer.cornerRadius = 16;
        card.layer.cornerCurve = kCACornerCurveContinuous;
        [cell.contentView addSubview:card];

        UIImageView *cover = [[UIImageView alloc] init];
        cover.tag = 202;
        cover.translatesAutoresizingMaskIntoConstraints = NO;
        cover.contentMode = UIViewContentModeScaleAspectFill;
        cover.clipsToBounds = YES;
        cover.layer.cornerRadius = 12;
        cover.layer.cornerCurve = kCACornerCurveContinuous;
        cover.backgroundColor = [UIColor tertiarySystemFillColor];
        [card addSubview:cover];

        UIStackView *titleRow = [UIStackView new];
        titleRow.tag = 207;
        titleRow.translatesAutoresizingMaskIntoConstraints = NO;
        titleRow.axis = UILayoutConstraintAxisHorizontal;
        titleRow.spacing = 6;
        titleRow.alignment = UIStackViewAlignmentCenter;
        [card addSubview:titleRow];

        UILabel *title = [[UILabel alloc] init];
        title.tag = 203;
        title.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        title.textColor = [UIColor labelColor];
        [title setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [titleRow addArrangedSubview:title];

        UILabel *vip = [[UILabel alloc] init];
        vip.tag = 205;
        vip.text = @"VIP";
        vip.font = [UIFont systemFontOfSize:10 weight:UIFontWeightHeavy];
        vip.textColor = [UIColor colorWithRed:0.72 green:0.53 blue:0.12 alpha:1.0];
        vip.backgroundColor = [UIColor colorWithRed:1.0 green:0.84 blue:0.35 alpha:0.28];
        vip.textAlignment = NSTextAlignmentCenter;
        vip.layer.cornerRadius = 5;
        vip.layer.cornerCurve = kCACornerCurveContinuous;
        vip.clipsToBounds = YES;
        [vip.widthAnchor constraintEqualToConstant:30].active = YES;
        [vip.heightAnchor constraintEqualToConstant:16].active = YES;
        [vip setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [titleRow addArrangedSubview:vip];

        UILabel *sub = [[UILabel alloc] init];
        sub.tag = 204;
        sub.translatesAutoresizingMaskIntoConstraints = NO;
        sub.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
        sub.textColor = [UIColor secondaryLabelColor];
        [card addSubview:sub];

        UIButton *dl = [UIButton buttonWithType:UIButtonTypeSystem];
        dl.tag = 206;
        dl.translatesAutoresizingMaskIntoConstraints = NO;
        dl.tintColor = YXAccentColor();
        dl.backgroundColor = [YXAccentColor() colorWithAlphaComponent:0.12];
        dl.layer.cornerRadius = 18;
        dl.layer.cornerCurve = kCACornerCurveContinuous;
        [dl setImage:[UIImage systemImageNamed:@"arrow.down"] forState:UIControlStateNormal];
        [dl addTarget:self action:@selector(onDownloadTapped:) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:dl];

        [NSLayoutConstraint activateConstraints:@[
            [card.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:16],
            [card.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-16],
            [card.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:5],
            [card.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-5],

            [cover.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
            [cover.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
            [cover.widthAnchor constraintEqualToConstant:54],
            [cover.heightAnchor constraintEqualToConstant:54],

            [titleRow.leadingAnchor constraintEqualToAnchor:cover.trailingAnchor constant:12],
            [titleRow.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],
            [titleRow.trailingAnchor constraintEqualToAnchor:dl.leadingAnchor constant:-10],
            [titleRow.heightAnchor constraintEqualToConstant:20],

            [sub.leadingAnchor constraintEqualToAnchor:titleRow.leadingAnchor],
            [sub.topAnchor constraintEqualToAnchor:titleRow.bottomAnchor constant:5],
            [sub.trailingAnchor constraintEqualToAnchor:dl.leadingAnchor constant:-10],

            [dl.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12],
            [dl.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
            [dl.widthAnchor constraintEqualToConstant:36],
            [dl.heightAnchor constraintEqualToConstant:36],
        ]];
    }

    NSDictionary *song = self.songs[(NSUInteger)indexPath.row];
    UIView *card = [cell.contentView viewWithTag:201];
    UIImageView *cover = [card viewWithTag:202];
    UILabel *title = [card viewWithTag:203];
    UILabel *sub = [card viewWithTag:204];
    UILabel *vip = [card viewWithTag:205];
    UIButton *dl = [card viewWithTag:206];

    NSString *name = [song[@"name"] isKindOfClass:[NSString class]] ? song[@"name"] : @"未知歌曲";
    NSString *artist = [song[@"artist"] isKindOfClass:[NSString class]] ? song[@"artist"] : @"未知歌手";
    NSString *album = [song[@"album"] isKindOfClass:[NSString class]] ? song[@"album"] : @"";
    NSString *source = [song[@"source"] isKindOfClass:[NSString class]] ? song[@"source"] : @"";
    BOOL isVip = [song[@"is_vip"] isKindOfClass:[NSNumber class]] && [song[@"is_vip"] boolValue];

    title.text = name;
    vip.hidden = !isVip;
    NSMutableArray *bits = [NSMutableArray array];
    if (artist.length) [bits addObject:artist];
    if (album.length) [bits addObject:album];
    [bits addObject:[YXMusicApi sourceDisplayName:source]];
    sub.text = [bits componentsJoinedByString:@" · "];

    YXMusicPlayer *player = [YXMusicPlayer shared];
    NSDictionary *cur = player.currentSong;
    BOOL isCurrent = cur && [cur[@"id"] isEqual:song[@"id"]] && [cur[@"source"] isEqual:song[@"source"]];
    if (isCurrent) {
        card.backgroundColor = [YXAccentColor() colorWithAlphaComponent:0.10];
        card.layer.borderWidth = 1.2;
        card.layer.borderColor = [YXAccentColor() colorWithAlphaComponent:0.45].CGColor;
        title.textColor = YXAccentColor();
        dl.backgroundColor = YXAccentColor();
        dl.tintColor = [UIColor whiteColor];
    } else {
        card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        card.layer.borderWidth = 0;
        title.textColor = [UIColor labelColor];
        dl.backgroundColor = [YXAccentColor() colorWithAlphaComponent:0.12];
        dl.tintColor = YXAccentColor();
    }

    cover.image = [UIImage systemImageNamed:@"music.note"];
    NSURL *coverURL = [YXMusicApi coverURLForSong:song];
    if (coverURL) {
        cover.tintColor = [UIColor secondaryLabelColor];
        YXSetRemoteImage(cover, coverURL.absoluteString, nil);
    } else {
        UIColor *sc = YXMusicSourceColor(source);
        cover.image = nil;
        cover.backgroundColor = [sc colorWithAlphaComponent:0.14];
        cover.tintColor = sc;
        // 无封面时直接用音源色 + 音符图标占位
        UIImageView *ph = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"music.note"]];
        ph.tintColor = sc;
        ph.contentMode = UIViewContentModeScaleAspectFit;
        ph.frame = CGRectMake(15, 15, 24, 24);
        ph.tag = 301;
        [[cover viewWithTag:301] removeFromSuperview];
        [cover addSubview:ph];
    }
    [[cover viewWithTag:301] setHidden:coverURL != nil];
    if (coverURL) [[cover viewWithTag:301] removeFromSuperview];

    // 注意：按钮的 tag 固定为 206 用于复用查找，行号放 accessibilityIdentifier，避免复用后点到旧歌曲
    dl.accessibilityIdentifier = [NSString stringWithFormat:@"%ld", (long)indexPath.row];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= (NSInteger)self.songs.count) return;
    [[YXMusicPlayer shared] playSongs:[self.songs copy] startIndex:indexPath.row];
    [self.tableView reloadData];
}

#pragma mark - 下载

- (void)onDownloadTapped:(UIButton *)sender {
    NSInteger row = sender.accessibilityIdentifier.integerValue;
    if (row < 0 || row >= (NSInteger)self.songs.count) return;
    NSDictionary *song = self.songs[(NSUInteger)row];
    NSString *name = [song[@"name"] isKindOfClass:[NSString class]] ? song[@"name"] : @"未知歌曲";
    NSString *artist = [song[@"artist"] isKindOfClass:[NSString class]] ? song[@"artist"] : @"未知歌手";
    NSString *source = [song[@"source"] isKindOfClass:[NSString class]] ? song[@"source"] : @"";

    sender.enabled = NO;
    YXShowToast(self, @"正在准备下载…");
    __weak typeof(self) weakSelf = self;
    [YXMusicApi resolveDownloadForSong:song completion:^(NSURL *url, NSString *ext, NSString *error) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        sender.enabled = YES;
        if (!url) { YXShowToast(s, error.length ? error : @"无法获取下载地址"); return; }
        NSString *base = [NSString stringWithFormat:@"%@ - %@", artist, name];
        NSString *fileName = [base stringByAppendingPathExtension:(ext.length ? ext : @"mp3")];
        NSMutableDictionary *headers = [NSMutableDictionary dictionary];
        headers[@"User-Agent"] = YXUserAgentIPhone;
        if ([source isEqualToString:@"netease"]) headers[@"Referer"] = @"https://music.163.com/";
        else if ([source isEqualToString:@"qq"]) headers[@"Referer"] = @"https://y.qq.com/";
        else if ([source isEqualToString:@"migu"]) headers[@"Referer"] = @"https://music.migu.cn/";
        else if ([source isEqualToString:@"kugou"]) headers[@"Referer"] = @"https://www.kugou.com/";
        else headers[@"Referer"] = @"https://www.kuwo.cn/";
        NSString *musicCookie = YXMusicAccountCookie(source);
        if (musicCookie.length) headers[@"Cookie"] = musicCookie;
        [[YXDownloadManager shared] startTaskWithURL:url.absoluteString
                                            fileName:fileName
                                          totalBytes:0
                                              source:[NSString stringWithFormat:@"音乐·%@", [YXMusicApi sourceDisplayName:source]]
                                             threads:YXDefaultDownloadThreads()
                                            audioURL:nil
                                           audioSize:0
                                             headers:headers
                                        audioHeaders:nil];
        YXShowToast(s, [NSString stringWithFormat:@"已加入下载：%@", fileName]);
    }];
}

#pragma mark - 迷你播放器

- (void)onPlayerState {
    [self refreshMiniPlayer];
    [self.tableView reloadData];
}

- (void)onPlayerProgress {
    YXMusicPlayer *p = [YXMusicPlayer shared];
    double d = p.duration;
    self.miniProgress.progress = (d > 0) ? (float)MAX(0, MIN(1, p.currentTime / d)) : 0;
}

- (void)onPlayerError:(NSNotification *)note {
    NSString *msg = [note.object isKindOfClass:[NSString class]] ? note.object : @"播放失败";
    YXShowToast(self, msg);
}

- (void)refreshMiniPlayer {
    YXMusicPlayer *p = [YXMusicPlayer shared];
    NSDictionary *song = p.currentSong;
    if (!song) {
        self.miniBar.hidden = YES;
        self.tableView.contentInset = UIEdgeInsetsMake(2, 0, 12, 0);
        return;
    }
    self.miniBar.hidden = NO;
    self.tableView.contentInset = UIEdgeInsetsMake(2, 0, 96, 0);
    self.miniTitle.text = [song[@"name"] isKindOfClass:[NSString class]] ? song[@"name"] : @"未知歌曲";
    self.miniArtist.text = [song[@"artist"] isKindOfClass:[NSString class]] ? song[@"artist"] : @"未知歌手";
    [self.miniPlayButton setImage:[UIImage systemImageNamed:(p.isPlaying ? @"pause.fill" : @"play.fill")] forState:UIControlStateNormal];
    self.miniCover.image = [UIImage systemImageNamed:@"music.note"];
    self.miniCover.backgroundColor = [UIColor tertiarySystemFillColor];
    self.miniCover.tintColor = [UIColor secondaryLabelColor];
    NSURL *coverURL = [YXMusicApi coverURLForSong:song];
    if (coverURL) {
        YXSetRemoteImage(self.miniCover, coverURL.absoluteString, nil);
    } else {
        UIColor *sc = YXMusicSourceColor([song[@"source"] isKindOfClass:[NSString class]] ? song[@"source"] : @"");
        self.miniCover.backgroundColor = [sc colorWithAlphaComponent:0.16];
        self.miniCover.tintColor = sc;
    }
    [self onPlayerProgress];
}

- (void)onMiniPlayTapped {
    [[YXMusicPlayer shared] togglePlayPause];
    [self refreshMiniPlayer];
}

- (void)onMiniNextTapped {
    [[YXMusicPlayer shared] playNext];
    [self refreshMiniPlayer];
    [self.tableView reloadData];
}

- (void)onMiniBarTapped {
    if (![YXMusicPlayer shared].currentSong) return;
    YXMusicNowPlayingViewController *vc = [YXMusicNowPlayingViewController new];
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

@end
