//
//  YXShareBrowserViewController.m
//  随心下 —— 网盘分享文件浏览器（重构版）
//  文件目录导航、缓存与并发请求防串页、搜索、多选、文件夹递归下载、在线播放 / 复制直链
//

#import "YXShareBrowserViewController.h"
#import "YXAccountStore.h"
#import "YXDownloadManager.h"
#import "YXUI.h"
#import "YXUtil.h"
#import <AVKit/AVKit.h>

#pragma mark - 小工具

static UIImage *YXShareLogoImage(NSString *key) {
    if (key.length == 0) return nil;
    static NSMutableDictionary<NSString *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });
    UIImage *img = cache[key];
    if (img) return img;
    NSString *path = [[NSBundle mainBundle] pathForResource:key ofType:@"png" inDirectory:@"PlatformLogos"];
    if (path.length) img = [UIImage imageWithContentsOfFile:path];
    if (img) cache[key] = img;
    return img;
}

static NSString *YXShareFileKey(YXShareFile *file) {
    if (file.fileId.length) return file.fileId;
    return [NSString stringWithFormat:@"%@#%d", file.name ?: @"", file.isDir ? 1 : 0];
}

static NSString *YXSharePathExtension(YXShareFile *file) {
    return file.isDir ? @"" : [[file.name pathExtension] lowercaseString];
}

static BOOL YXShareFileIsPlayable(YXShareFile *file) {
    static NSSet<NSString *> *media;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        media = [NSSet setWithArray:@[@"mp4", @"m3u8", @"mov", @"m4v", @"ts", @"mp3", @"m4a", @"aac", @"wav", @"flac"]];
    });
    return [media containsObject:YXSharePathExtension(file)];
}

/// 文件图标：文件夹固定蓝色；文件按类型给不同颜色与 SF Symbol
static void YXShareFileVisual(YXShareFile *file, NSString **outSymbol, UIColor **outTint) {
    if (file.isDir) {
        if (outSymbol) *outSymbol = @"folder.fill";
        if (outTint) *outTint = [UIColor systemBlueColor];
        return;
    }
    NSString *ext = YXSharePathExtension(file);
    NSString *symbol = @"doc.fill";
    UIColor *tint = [UIColor systemGrayColor];
    NSSet *video = [NSSet setWithArray:@[@"mp4", @"mov", @"m4v", @"mkv", @"avi", @"ts", @"flv", @"wmv", @"webm", @"rmvb"]];
    NSSet *audio = [NSSet setWithArray:@[@"mp3", @"m4a", @"flac", @"wav", @"aac", @"ogg", @"ape"]];
    NSSet *image = [NSSet setWithArray:@[@"jpg", @"jpeg", @"png", @"gif", @"heic", @"webp", @"bmp", @"tiff"]];
    NSSet *doc = [NSSet setWithArray:@[@"pdf", @"doc", @"docx", @"txt", @"md", @"rtf", @"pages", @"xls", @"xlsx", @"numbers", @"csv", @"ppt", @"pptx", @"key"]];
    NSSet *archive = [NSSet setWithArray:@[@"zip", @"rar", @"7z", @"tar", @"gz", @"bz2", @"xz"]];
    NSSet *code = [NSSet setWithArray:@[@"json", @"xml", @"html", @"css", @"js", @"py", @"sh", @"java", @"c", @"cpp", @"h", @"swift", @"m", @"ipa", @"apk"]];
    if ([video containsObject:ext]) {
        symbol = @"play.rectangle.fill"; tint = [UIColor systemPurpleColor];
    } else if ([audio containsObject:ext]) {
        symbol = @"music.note"; tint = [UIColor systemPinkColor];
    } else if ([image containsObject:ext]) {
        symbol = @"photo.fill"; tint = [UIColor systemGreenColor];
    } else if ([ext isEqualToString:@"pdf"]) {
        symbol = @"doc.richtext.fill"; tint = [UIColor systemRedColor];
    } else if ([doc containsObject:ext]) {
        symbol = @"doc.text.fill"; tint = [UIColor systemBlueColor];
    } else if ([archive containsObject:ext]) {
        symbol = @"archivebox.fill"; tint = [UIColor systemOrangeColor];
    } else if ([code containsObject:ext]) {
        symbol = @"chevron.left.forwardslash.chevron.right"; tint = [UIColor systemIndigoColor];
    }
    if (outSymbol) *outSymbol = symbol;
    if (outTint) *outTint = tint;
}

#pragma mark - 目录路径节点

@interface YXShareCrumb : NSObject
@property (nonatomic, copy) NSString *dirId;
@property (nonatomic, copy) NSString *name;
+ (instancetype)crumbWithId:(NSString *)dirId name:(NSString *)name;
@end
@implementation YXShareCrumb
+ (instancetype)crumbWithId:(NSString *)dirId name:(NSString *)name {
    YXShareCrumb *c = [YXShareCrumb new];
    c.dirId = dirId ?: @"";
    c.name = name.length ? name : @"文件夹";
    return c;
}
@end

#pragma mark - 文件列表 Cell

@interface YXShareFileCell : UITableViewCell
@property (nonatomic, strong) UIView *iconBox;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) UIView *accessoryHost;
@property (nonatomic, strong) UIImageView *chevronView;
@property (nonatomic, strong) UIView *selectCircle;
@property (nonatomic, strong) UIImageView *checkView;
- (void)configureWithFile:(YXShareFile *)file selecting:(BOOL)selecting selected:(BOOL)selected;
@end

@implementation YXShareFileCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (!self) return nil;
    self.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    self.selectionStyle = UITableViewCellSelectionStyleDefault;

    self.iconBox = [UIView new];
    self.iconBox.translatesAutoresizingMaskIntoConstraints = NO;
    self.iconBox.layer.cornerRadius = 11;
    self.iconBox.layer.cornerCurve = kCACornerCurveContinuous;

    self.iconView = [UIImageView new];
    self.iconView.translatesAutoresizingMaskIntoConstraints = NO;
    self.iconView.contentMode = UIViewContentModeScaleAspectFit;
    [self.iconBox addSubview:self.iconView];

    self.nameLabel = [UILabel new];
    self.nameLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.nameLabel.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightMedium];
    self.nameLabel.textColor = [UIColor labelColor];
    self.nameLabel.numberOfLines = 2;
    self.nameLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;

    self.detailLabel = [UILabel new];
    self.detailLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.detailLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightRegular];
    self.detailLabel.textColor = [UIColor secondaryLabelColor];
    self.detailLabel.numberOfLines = 1;
    self.detailLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    self.accessoryHost = [UIView new];
    self.accessoryHost.translatesAutoresizingMaskIntoConstraints = NO;

    self.chevronView = [UIImageView new];
    self.chevronView.translatesAutoresizingMaskIntoConstraints = NO;
    self.chevronView.image = [UIImage systemImageNamed:@"chevron.right"
                              withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold]];
    self.chevronView.tintColor = [UIColor tertiaryLabelColor];
    self.chevronView.contentMode = UIViewContentModeCenter;

    self.selectCircle = [UIView new];
    self.selectCircle.translatesAutoresizingMaskIntoConstraints = NO;
    self.selectCircle.layer.cornerRadius = 11;
    self.selectCircle.layer.borderWidth = 1.5;
    self.selectCircle.layer.borderColor = [UIColor systemGray3Color].CGColor;

    self.checkView = [UIImageView new];
    self.checkView.translatesAutoresizingMaskIntoConstraints = NO;
    self.checkView.image = [UIImage systemImageNamed:@"checkmark"
                           withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightBold]];
    self.checkView.tintColor = [UIColor whiteColor];
    self.checkView.contentMode = UIViewContentModeCenter;
    self.checkView.hidden = YES;
    [self.selectCircle addSubview:self.checkView];

    [self.accessoryHost addSubview:self.chevronView];
    [self.accessoryHost addSubview:self.selectCircle];

    [self.contentView addSubview:self.iconBox];
    [self.contentView addSubview:self.nameLabel];
    [self.contentView addSubview:self.detailLabel];
    [self.contentView addSubview:self.accessoryHost];

    [NSLayoutConstraint activateConstraints:@[
        [self.iconBox.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [self.iconBox.widthAnchor constraintEqualToConstant:42],
        [self.iconBox.heightAnchor constraintEqualToConstant:42],
        [self.iconBox.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
        [self.iconBox.topAnchor constraintGreaterThanOrEqualToAnchor:self.contentView.topAnchor constant:8],
        [self.iconBox.bottomAnchor constraintLessThanOrEqualToAnchor:self.contentView.bottomAnchor constant:-8],

        [self.iconView.centerXAnchor constraintEqualToAnchor:self.iconBox.centerXAnchor],
        [self.iconView.centerYAnchor constraintEqualToAnchor:self.iconBox.centerYAnchor],
        [self.iconView.widthAnchor constraintEqualToConstant:22],
        [self.iconView.heightAnchor constraintEqualToConstant:22],

        [self.nameLabel.leadingAnchor constraintEqualToAnchor:self.iconBox.trailingAnchor constant:12],
        [self.nameLabel.trailingAnchor constraintEqualToAnchor:self.accessoryHost.leadingAnchor constant:-8],
        [self.nameLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:11],

        [self.detailLabel.leadingAnchor constraintEqualToAnchor:self.nameLabel.leadingAnchor],
        [self.detailLabel.trailingAnchor constraintEqualToAnchor:self.nameLabel.trailingAnchor],
        [self.detailLabel.topAnchor constraintEqualToAnchor:self.nameLabel.bottomAnchor constant:3],
        [self.detailLabel.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-11],

        [self.accessoryHost.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-14],
        [self.accessoryHost.widthAnchor constraintEqualToConstant:24],
        [self.accessoryHost.heightAnchor constraintEqualToConstant:24],
        [self.accessoryHost.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],

        [self.chevronView.centerXAnchor constraintEqualToAnchor:self.accessoryHost.centerXAnchor],
        [self.chevronView.centerYAnchor constraintEqualToAnchor:self.accessoryHost.centerYAnchor],
        [self.chevronView.widthAnchor constraintEqualToConstant:16],
        [self.chevronView.heightAnchor constraintEqualToConstant:16],

        [self.selectCircle.centerXAnchor constraintEqualToAnchor:self.accessoryHost.centerXAnchor],
        [self.selectCircle.centerYAnchor constraintEqualToAnchor:self.accessoryHost.centerYAnchor],
        [self.selectCircle.widthAnchor constraintEqualToConstant:22],
        [self.selectCircle.heightAnchor constraintEqualToConstant:22],

        [self.checkView.centerXAnchor constraintEqualToAnchor:self.selectCircle.centerXAnchor],
        [self.checkView.centerYAnchor constraintEqualToAnchor:self.selectCircle.centerYAnchor],
        [self.checkView.widthAnchor constraintEqualToConstant:16],
        [self.checkView.heightAnchor constraintEqualToConstant:16],
    ]];
    return self;
}

- (void)configureWithFile:(YXShareFile *)file selecting:(BOOL)selecting selected:(BOOL)selected {
    NSString *symbol = @"doc.fill";
    UIColor *tint = [UIColor systemGrayColor];
    YXShareFileVisual(file, &symbol, &tint);
    self.iconView.image = [UIImage systemImageNamed:symbol
                             withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightMedium]];
    self.iconView.tintColor = tint;
    self.iconBox.backgroundColor = [tint colorWithAlphaComponent:0.13];

    self.nameLabel.text = file.name.length ? file.name : @"未命名";

    if (file.isDir) {
        self.detailLabel.text = file.modified.length ? [NSString stringWithFormat:@"文件夹 · %@", file.modified] : @"文件夹";
    } else {
        NSMutableArray<NSString *> *parts = [NSMutableArray array];
        if (file.size > 0) [parts addObject:YXFormatBytes(file.size)];
        if (file.modified.length) [parts addObject:file.modified];
        self.detailLabel.text = parts.count ? [parts componentsJoinedByString:@" · "] : @"文件";
    }

    if (selecting) {
        self.chevronView.hidden = YES;
        self.selectCircle.hidden = NO;
        self.checkView.hidden = !selected;
        self.selectCircle.backgroundColor = selected ? YXAccentColor() : [UIColor clearColor];
        self.selectCircle.layer.borderWidth = selected ? 0 : 1.5;
        self.selectCircle.layer.borderColor = [UIColor systemGray3Color].CGColor;
    } else {
        self.selectCircle.hidden = YES;
        self.checkView.hidden = YES;
        self.chevronView.hidden = !file.isDir;
    }
}

@end

#pragma mark - 文件浏览器主控制器

@interface YXShareBrowserViewController () <UITableViewDataSource, UITableViewDelegate, UISearchResultsUpdating>
@property (nonatomic, strong) YXShareSession *session;
@property (nonatomic, strong) id<YXShareResolver> resolver;
@property (nonatomic, copy) NSString *cookie;

@property (nonatomic, strong) NSMutableArray<YXShareCrumb *> *crumbs;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSArray<YXShareFile *> *> *dirCache;
@property (nonatomic, copy) NSArray<YXShareFile *> *allFiles;
@property (nonatomic, copy) NSArray<YXShareFile *> *visibleFiles;
@property (nonatomic, assign) NSInteger requestSerial;
@property (nonatomic, assign) BOOL isLoading;
@property (nonatomic, copy) NSString *loadError;
@property (nonatomic, copy) NSString *searchText;
@property (nonatomic, assign) BOOL selecting;
@property (nonatomic, strong) NSMutableSet<NSString *> *selected;

@property (nonatomic, strong) UIView *tableHeaderContainer;
@property (nonatomic, strong) UILabel *headerTitleLabel;
@property (nonatomic, strong) UILabel *headerMetaLabel;
@property (nonatomic, strong) UIView *crumbScrollContainer;
@property (nonatomic, strong) UIScrollView *crumbScroll;
@property (nonatomic, strong) UIStackView *crumbStack;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *tableBackgroundView;
@property (nonatomic, strong) UIImageView *bgIconView;
@property (nonatomic, strong) UIActivityIndicatorView *bgSpinner;
@property (nonatomic, strong) UILabel *bgTitleLabel;
@property (nonatomic, strong) UILabel *bgMessageLabel;
@property (nonatomic, strong) UIButton *bgRetryButton;
@property (nonatomic, strong) UIView *bottomBar;
@property (nonatomic, strong) UIButton *selectAllButton;
@property (nonatomic, strong) UIButton *downloadButton;
@property (nonatomic, strong) UISearchController *searchController;
@property (nonatomic, strong) UIView *overlay;
@property (nonatomic, strong) UILabel *overlayLabel;
@property (nonatomic, strong) UIButton *overlayCancelButton;
@property (nonatomic, assign) BOOL working;
@property (nonatomic, assign) BOOL workingCancelled;
@end

@implementation YXShareBrowserViewController

- (instancetype)initWithSession:(YXShareSession *)session resolver:(id<YXShareResolver>)resolver {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _session = session;
        _resolver = resolver;
        _cookie = [[YXAccountStore shared] cookieForKey:YXAccountStorageKey(NO, session.platform)] ?: @"";
        _crumbs = [NSMutableArray arrayWithObject:[YXShareCrumb crumbWithId:session.rootId ?: @""
                                                                       name:session.title.length ? session.title : @"分享"]];
        _dirCache = [NSMutableDictionary dictionary];
        _allFiles = @[];
        _visibleFiles = @[];
        _selected = [NSMutableSet set];
        _searchText = @"";
        _requestSerial = 0;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    [self buildUI];

    UISearchController *search = [[UISearchController alloc] initWithSearchResultsController:nil];
    search.searchResultsUpdater = self;
    search.obscuresBackgroundDuringPresentation = NO;
    search.searchBar.placeholder = @"搜索当前文件夹";
    search.searchBar.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.navigationItem.searchController = search;
    self.navigationItem.hidesSearchBarWhenScrolling = YES;
    self.definesPresentationContext = YES;
    self.searchController = search;

    [self loadCurrentDirectory];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.navigationController.navigationBar.prefersLargeTitles = YES;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self sizeTableHeaderIfNeeded];
    if (!self.bottomBar.hidden && self.bottomBar.bounds.size.width > 0) {
        self.bottomBar.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bottomBar.bounds cornerRadius:18].CGPath;
    }
}

#pragma mark - 界面搭建

- (void)buildUI {
    [self buildBreadcrumbBar];
    [self buildTableView];
    [self buildTableHeader];
    [self buildBottomBar];
    [self buildOverlay];
}

- (void)buildBreadcrumbBar {
    // 固定在导航栏下方的路径条
    self.crumbScroll = [UIScrollView new];
    self.crumbScroll.translatesAutoresizingMaskIntoConstraints = NO;
    self.crumbScroll.showsHorizontalScrollIndicator = NO;
    self.crumbScroll.alwaysBounceHorizontal = YES;
    [self.view addSubview:self.crumbScroll];

    self.crumbStack = [UIStackView new];
    self.crumbStack.translatesAutoresizingMaskIntoConstraints = NO;
    self.crumbStack.axis = UILayoutConstraintAxisHorizontal;
    self.crumbStack.spacing = 4;
    self.crumbStack.alignment = UIStackViewAlignmentCenter;
    [self.crumbScroll addSubview:self.crumbStack];

    [NSLayoutConstraint activateConstraints:@[
        [self.crumbScroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:2],
        [self.crumbScroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.crumbScroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.crumbScroll.heightAnchor constraintEqualToConstant:40],

        [self.crumbStack.leadingAnchor constraintEqualToAnchor:self.crumbScroll.contentLayoutGuide.leadingAnchor constant:16],
        [self.crumbStack.trailingAnchor constraintEqualToAnchor:self.crumbScroll.contentLayoutGuide.trailingAnchor constant:-16],
        [self.crumbStack.topAnchor constraintEqualToAnchor:self.crumbScroll.contentLayoutGuide.topAnchor],
        [self.crumbStack.bottomAnchor constraintEqualToAnchor:self.crumbScroll.contentLayoutGuide.bottomAnchor],
        [self.crumbStack.heightAnchor constraintEqualToAnchor:self.crumbScroll.frameLayoutGuide.heightAnchor],
    ]];
}

- (void)buildTableView {
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 68;
    self.tableView.separatorInset = UIEdgeInsetsMake(0, 70, 0, 0);
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.sectionHeaderTopPadding = 8;
    self.tableView.contentInset = UIEdgeInsetsMake(0, 0, 24, 0);
    [self.tableView registerClass:[YXShareFileCell class] forCellReuseIdentifier:@"file"];

    UIRefreshControl *refresh = [UIRefreshControl new];
    [refresh addTarget:self action:@selector(onRefresh) forControlEvents:UIControlEventValueChanged];
    self.tableView.refreshControl = refresh;

    [self.view addSubview:self.tableView];

    // 空状态 / 加载 / 错误占位
    UIView *bg = [UIView new];
    bg.backgroundColor = [UIColor clearColor];
    self.tableBackgroundView = bg;
    self.tableBackgroundView.hidden = YES;

    UIView *mediaBox = [UIView new];
    mediaBox.translatesAutoresizingMaskIntoConstraints = NO;
    self.bgIconView = [UIImageView new];
    self.bgIconView.translatesAutoresizingMaskIntoConstraints = NO;
    self.bgIconView.tintColor = [UIColor tertiaryLabelColor];
    self.bgIconView.contentMode = UIViewContentModeScaleAspectFit;
    self.bgSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    self.bgSpinner.translatesAutoresizingMaskIntoConstraints = NO;
    self.bgSpinner.hidesWhenStopped = YES;
    [mediaBox addSubview:self.bgIconView];
    [mediaBox addSubview:self.bgSpinner];
    [NSLayoutConstraint activateConstraints:@[
        [mediaBox.widthAnchor constraintEqualToConstant:56],
        [mediaBox.heightAnchor constraintEqualToConstant:56],
        [self.bgIconView.centerXAnchor constraintEqualToAnchor:mediaBox.centerXAnchor],
        [self.bgIconView.centerYAnchor constraintEqualToAnchor:mediaBox.centerYAnchor],
        [self.bgIconView.widthAnchor constraintEqualToConstant:44],
        [self.bgIconView.heightAnchor constraintEqualToConstant:44],
        [self.bgSpinner.centerXAnchor constraintEqualToAnchor:mediaBox.centerXAnchor],
        [self.bgSpinner.centerYAnchor constraintEqualToAnchor:mediaBox.centerYAnchor],
    ]];

    self.bgTitleLabel = [UILabel new];
    self.bgTitleLabel.font = [UIFont systemFontOfSize:19 weight:UIFontWeightSemibold];
    self.bgTitleLabel.textColor = [UIColor labelColor];
    self.bgTitleLabel.textAlignment = NSTextAlignmentCenter;
    self.bgTitleLabel.numberOfLines = 0;

    self.bgMessageLabel = [UILabel new];
    self.bgMessageLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightRegular];
    self.bgMessageLabel.textColor = [UIColor secondaryLabelColor];
    self.bgMessageLabel.textAlignment = NSTextAlignmentCenter;
    self.bgMessageLabel.numberOfLines = 0;

    self.bgRetryButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.bgRetryButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.bgRetryButton setTitle:@"重试" forState:UIControlStateNormal];
    [self.bgRetryButton setTitleColor:YXAccentColor() forState:UIControlStateNormal];
    self.bgRetryButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    self.bgRetryButton.backgroundColor = [YXAccentColor() colorWithAlphaComponent:0.12];
    self.bgRetryButton.layer.cornerRadius = 12;
    self.bgRetryButton.contentEdgeInsets = UIEdgeInsetsMake(9, 24, 9, 24);
    self.bgRetryButton.hidden = YES;
    [self.bgRetryButton addTarget:self action:@selector(onRetryTapped) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[mediaBox, self.bgTitleLabel, self.bgMessageLabel, self.bgRetryButton]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 8;
    [stack setCustomSpacing:12 afterView:mediaBox];
    [stack setCustomSpacing:16 afterView:self.bgMessageLabel];
    [bg addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.centerXAnchor constraintEqualToAnchor:bg.centerXAnchor],
        [stack.centerYAnchor constraintEqualToAnchor:bg.centerYAnchor constant:-8],
        [stack.leadingAnchor constraintGreaterThanOrEqualToAnchor:bg.leadingAnchor constant:32],
        [stack.trailingAnchor constraintLessThanOrEqualToAnchor:bg.trailingAnchor constant:-32],
        [self.bgMessageLabel.widthAnchor constraintLessThanOrEqualToConstant:280],
    ]];
    self.tableView.backgroundView = bg;

    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.crumbScroll.bottomAnchor constant:2],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
}

- (void)buildTableHeader {
    UIView *header = [UIView new];
    header.frame = CGRectMake(0, 0, MAX(320, UIScreen.mainScreen.bounds.size.width), 100);
    self.tableHeaderContainer = header;

    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 18;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.25].CGColor;
    [header addSubview:card];

    UIView *logoBox = [UIView new];
    logoBox.translatesAutoresizingMaskIntoConstraints = NO;
    logoBox.layer.cornerRadius = 13;
    logoBox.layer.cornerCurve = kCACornerCurveContinuous;
    UIColor *platformTint = YXSharePlatformTint(self.session.platform);
    logoBox.backgroundColor = [platformTint colorWithAlphaComponent:0.13];
    [card addSubview:logoBox];

    UIImage *logo = YXShareLogoImage(YXSharePlatformKey(self.session.platform));
    UIImageView *logoView = [[UIImageView alloc] initWithImage:logo];
    logoView.translatesAutoresizingMaskIntoConstraints = NO;
    logoView.contentMode = UIViewContentModeScaleAspectFit;
    logoView.layer.cornerRadius = 8;
    logoView.clipsToBounds = YES;
    if (logo) {
        [logoBox addSubview:logoView];
    } else {
        UIImageView *fallback = [UIImageView new];
        fallback.translatesAutoresizingMaskIntoConstraints = NO;
        fallback.image = [UIImage systemImageNamed:@"externaldrive.fill"
                            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightMedium]];
        fallback.tintColor = platformTint;
        fallback.contentMode = UIViewContentModeScaleAspectFit;
        [logoBox addSubview:fallback];
        logoView = fallback;
    }

    self.headerTitleLabel = [UILabel new];
    self.headerTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.headerTitleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    self.headerTitleLabel.textColor = [UIColor labelColor];
    self.headerTitleLabel.numberOfLines = 2;
    self.headerTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    self.headerTitleLabel.text = self.session.title.length ? self.session.title : @"分享文件";
    [card addSubview:self.headerTitleLabel];

    self.headerMetaLabel = [UILabel new];
    self.headerMetaLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.headerMetaLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightRegular];
    self.headerMetaLabel.textColor = [UIColor secondaryLabelColor];
    self.headerMetaLabel.numberOfLines = 1;
    self.headerMetaLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [card addSubview:self.headerMetaLabel];

    [NSLayoutConstraint activateConstraints:@[
        [card.topAnchor constraintEqualToAnchor:header.topAnchor constant:8],
        [card.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16],
        [card.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16],
        [card.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-8],

        [logoBox.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [logoBox.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [logoBox.widthAnchor constraintEqualToConstant:44],
        [logoBox.heightAnchor constraintEqualToConstant:44],

        [logoView.centerXAnchor constraintEqualToAnchor:logoBox.centerXAnchor],
        [logoView.centerYAnchor constraintEqualToAnchor:logoBox.centerYAnchor],
        [logoView.widthAnchor constraintEqualToConstant:30],
        [logoView.heightAnchor constraintEqualToConstant:30],

        [self.headerTitleLabel.leadingAnchor constraintEqualToAnchor:logoBox.trailingAnchor constant:12],
        [self.headerTitleLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [self.headerTitleLabel.topAnchor constraintEqualToAnchor:card.topAnchor constant:13],

        [self.headerMetaLabel.leadingAnchor constraintEqualToAnchor:self.headerTitleLabel.leadingAnchor],
        [self.headerMetaLabel.trailingAnchor constraintEqualToAnchor:self.headerTitleLabel.trailingAnchor],
        [self.headerMetaLabel.topAnchor constraintEqualToAnchor:self.headerTitleLabel.bottomAnchor constant:4],
        [self.headerMetaLabel.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-13],
    ]];

    self.tableView.tableHeaderView = header;
}

- (void)buildBottomBar {
    self.bottomBar = [UIView new];
    self.bottomBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.bottomBar.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    self.bottomBar.layer.cornerRadius = 18;
    self.bottomBar.layer.cornerCurve = kCACornerCurveContinuous;
    self.bottomBar.layer.borderWidth = 0.5;
    self.bottomBar.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.3].CGColor;
    self.bottomBar.layer.shadowColor = [UIColor blackColor].CGColor;
    self.bottomBar.layer.shadowOpacity = 0.08;
    self.bottomBar.layer.shadowRadius = 14;
    self.bottomBar.layer.shadowOffset = CGSizeMake(0, 4);
    self.bottomBar.hidden = YES;
    [self.view addSubview:self.bottomBar];

    self.selectAllButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.selectAllButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.selectAllButton setTitle:@"全选" forState:UIControlStateNormal];
    [self.selectAllButton setTitleColor:YXAccentColor() forState:UIControlStateNormal];
    [self.selectAllButton setTitleColor:[[UIColor tertiaryLabelColor] colorWithAlphaComponent:0.8] forState:UIControlStateDisabled];
    self.selectAllButton.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    self.selectAllButton.backgroundColor = [YXAccentColor() colorWithAlphaComponent:0.11];
    self.selectAllButton.layer.cornerRadius = 13;
    self.selectAllButton.layer.cornerCurve = kCACornerCurveContinuous;
    [self.selectAllButton addTarget:self action:@selector(onSelectAll) forControlEvents:UIControlEventTouchUpInside];

    self.downloadButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.downloadButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.downloadButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [self.downloadButton setTitleColor:[[UIColor whiteColor] colorWithAlphaComponent:0.55] forState:UIControlStateDisabled];
    self.downloadButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    self.downloadButton.backgroundColor = YXAccentColor();
    self.downloadButton.layer.cornerRadius = 13;
    self.downloadButton.layer.cornerCurve = kCACornerCurveContinuous;
    [self.downloadButton addTarget:self action:@selector(onDownloadPressed) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *barStack = [[UIStackView alloc] initWithArrangedSubviews:@[self.selectAllButton, self.downloadButton]];
    barStack.translatesAutoresizingMaskIntoConstraints = NO;
    barStack.axis = UILayoutConstraintAxisHorizontal;
    barStack.spacing = 8;
    barStack.alignment = UIStackViewAlignmentFill;
    [self.bottomBar addSubview:barStack];

    [NSLayoutConstraint activateConstraints:@[
        [self.bottomBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [self.bottomBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [self.bottomBar.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-8],
        [self.bottomBar.heightAnchor constraintEqualToConstant:58],

        [barStack.topAnchor constraintEqualToAnchor:self.bottomBar.topAnchor constant:8],
        [barStack.bottomAnchor constraintEqualToAnchor:self.bottomBar.bottomAnchor constant:-8],
        [barStack.leadingAnchor constraintEqualToAnchor:self.bottomBar.leadingAnchor constant:8],
        [barStack.trailingAnchor constraintEqualToAnchor:self.bottomBar.trailingAnchor constant:-8],

        [self.selectAllButton.widthAnchor constraintEqualToConstant:82],
    ]];
}

- (void)buildOverlay {
    self.overlay = [UIView new];
    self.overlay.translatesAutoresizingMaskIntoConstraints = NO;
    self.overlay.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.32];
    self.overlay.hidden = YES;
    [self.view addSubview:self.overlay];

    UIView *box = [UIView new];
    box.translatesAutoresizingMaskIntoConstraints = NO;
    box.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    box.layer.cornerRadius = 20;
    box.layer.cornerCurve = kCACornerCurveContinuous;
    [self.overlay addSubview:box];

    UIView *spinnerBox = [UIView new];
    spinnerBox.translatesAutoresizingMaskIntoConstraints = NO;
    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    spinner.translatesAutoresizingMaskIntoConstraints = NO;
    [spinner startAnimating];
    [spinnerBox addSubview:spinner];
    [NSLayoutConstraint activateConstraints:@[
        [spinnerBox.heightAnchor constraintEqualToConstant:38],
        [spinner.centerXAnchor constraintEqualToAnchor:spinnerBox.centerXAnchor],
        [spinner.centerYAnchor constraintEqualToAnchor:spinnerBox.centerYAnchor],
    ]];

    self.overlayLabel = [UILabel new];
    self.overlayLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    self.overlayLabel.textColor = [UIColor labelColor];
    self.overlayLabel.textAlignment = NSTextAlignmentCenter;
    self.overlayLabel.numberOfLines = 0;

    self.overlayCancelButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.overlayCancelButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.overlayCancelButton setTitle:@"取消" forState:UIControlStateNormal];
    [self.overlayCancelButton setTitleColor:YXAccentColor() forState:UIControlStateNormal];
    [self.overlayCancelButton setTitleColor:[UIColor tertiaryLabelColor] forState:UIControlStateDisabled];
    self.overlayCancelButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    self.overlayCancelButton.backgroundColor = [YXAccentColor() colorWithAlphaComponent:0.11];
    self.overlayCancelButton.layer.cornerRadius = 12;
    self.overlayCancelButton.layer.cornerCurve = kCACornerCurveContinuous;
    self.overlayCancelButton.hidden = YES;
    [self.overlayCancelButton addTarget:self action:@selector(onCancelWorking) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[spinnerBox, self.overlayLabel, self.overlayCancelButton]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 12;
    [box addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [self.overlay.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.overlay.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.overlay.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.overlay.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [box.centerXAnchor constraintEqualToAnchor:self.overlay.centerXAnchor],
        [box.centerYAnchor constraintEqualToAnchor:self.overlay.centerYAnchor],
        [box.widthAnchor constraintEqualToConstant:250],

        [stack.topAnchor constraintEqualToAnchor:box.topAnchor constant:18],
        [stack.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:18],
        [stack.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-18],
        [stack.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-18],

        [self.overlayCancelButton.heightAnchor constraintEqualToConstant:38],
    ]];
}

- (void)sizeTableHeaderIfNeeded {
    UIView *header = self.tableHeaderContainer;
    if (!header || !self.tableView) return;
    CGFloat width = self.tableView.bounds.size.width;
    if (width <= 0) return;
    if (fabs(header.frame.size.width - width) > 0.5) {
        CGRect f = header.frame;
        f.size.width = width;
        header.frame = f;
    }
    [header setNeedsLayout];
    [header layoutIfNeeded];
    CGSize fit = [header systemLayoutSizeFittingSize:CGSizeMake(width, UILayoutFittingCompressedSize.height)
                     withHorizontalFittingPriority:UILayoutPriorityRequired
                           verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    CGFloat height = ceil(fit.height);
    if (height > 0 && fabs(header.frame.size.height - height) > 0.5) {
        CGRect f = header.frame;
        f.size = CGSizeMake(width, height);
        header.frame = f;
        self.tableView.tableHeaderView = header;
    }
}

#pragma mark - 路径 / 缓存

- (NSString *)currentCacheKey {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (YXShareCrumb *c in self.crumbs) [parts addObject:c.dirId ?: @""];
    return [parts componentsJoinedByString:@"\x1f"];
}

- (void)rebuildBreadcrumb {
    for (UIView *v in self.crumbStack.arrangedSubviews) {
        [self.crumbStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    for (NSUInteger i = 0; i < self.crumbs.count; i++) {
        if (i > 0) {
            UIImageView *sep = [UIImageView new];
            sep.translatesAutoresizingMaskIntoConstraints = NO;
            sep.image = [UIImage systemImageNamed:@"chevron.right"
                         withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:9 weight:UIImageSymbolWeightSemibold]];
            sep.tintColor = [UIColor tertiaryLabelColor];
            sep.contentMode = UIViewContentModeCenter;
            [sep.widthAnchor constraintEqualToConstant:8].active = YES;
            [sep.heightAnchor constraintEqualToConstant:16].active = YES;
            [self.crumbStack addArrangedSubview:sep];
        }
        YXShareCrumb *crumb = self.crumbs[i];
        BOOL isLast = (i == self.crumbs.count - 1);
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.translatesAutoresizingMaskIntoConstraints = NO;
        [b setTitle:(i == 0 ? @"根目录" : crumb.name) forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:13.5 weight:(isLast ? UIFontWeightSemibold : UIFontWeightMedium)];
        b.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [b setTitleColor:(isLast ? YXAccentColor() : [UIColor secondaryLabelColor]) forState:UIControlStateNormal];
        b.backgroundColor = isLast ? [YXAccentColor() colorWithAlphaComponent:0.12] : [UIColor tertiarySystemFillColor];
        b.layer.cornerRadius = 11;
        b.layer.cornerCurve = kCACornerCurveContinuous;
        b.contentEdgeInsets = UIEdgeInsetsMake(6, 12, 6, 12);
        b.tag = (NSInteger)i;
        b.enabled = !isLast;
        [b.widthAnchor constraintLessThanOrEqualToConstant:190].active = YES;
        [b addTarget:self action:@selector(onCrumbTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.crumbStack addArrangedSubview:b];
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.crumbScroll layoutIfNeeded];
        CGFloat maxX = MAX(0, self.crumbScroll.contentSize.width - self.crumbScroll.bounds.size.width);
        [self.crumbScroll setContentOffset:CGPointMake(maxX, 0) animated:NO];
    });
}

#pragma mark - 状态刷新

- (void)refreshChrome {
    NSString *navTitle = (self.crumbs.count > 1) ? self.crumbs.lastObject.name : @"分享文件";
    self.navigationItem.title = navTitle;
    self.headerTitleLabel.text = self.session.title.length ? self.session.title : @"分享文件";

    NSString *platformName = YXSharePlatformName(self.session.platform);
    if (self.isLoading) {
        self.headerMetaLabel.text = [NSString stringWithFormat:@"%@ · 正在读取目录…", platformName];
    } else if (self.loadError.length) {
        self.headerMetaLabel.text = [NSString stringWithFormat:@"%@ · 加载失败", platformName];
    } else {
        NSInteger folders = 0;
        NSInteger files = 0;
        long long size = 0;
        for (YXShareFile *f in self.allFiles) {
            if (f.isDir) folders += 1;
            else {
                files += 1;
                if (f.size > 0) size += f.size;
            }
        }
        NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithObject:platformName];
        if (folders > 0) [parts addObject:[NSString stringWithFormat:@"%ld 个文件夹", (long)folders]];
        if (files > 0) [parts addObject:[NSString stringWithFormat:@"%ld 个文件", (long)files]];
        if (size > 0) [parts addObject:YXFormatBytes(size)];
        if (folders == 0 && files == 0) [parts addObject:@"空文件夹"];
        self.headerMetaLabel.text = [parts componentsJoinedByString:@" · "];
    }

    [self rebuildBreadcrumb];

    BOOL hasAny = !self.isLoading && self.loadError.length == 0 && self.allFiles.count > 0;
    self.bottomBar.hidden = !hasAny;
    self.selectAllButton.hidden = !self.selecting;

    if (hasAny) {
        self.selectAllButton.enabled = self.visibleFiles.count > 0;
        BOOL allVisibleSelected = self.visibleFiles.count > 0;
        for (YXShareFile *f in self.visibleFiles) {
            if (![self.selected containsObject:YXShareFileKey(f)]) {
                allVisibleSelected = NO;
                break;
            }
        }
        [self.selectAllButton setTitle:(allVisibleSelected ? @"取消全选" : @"全选") forState:UIControlStateNormal];
        if (self.selecting) {
            [self.downloadButton setTitle:[NSString stringWithFormat:@"下载所选（%ld 项）", (long)self.selected.count]
                                 forState:UIControlStateNormal];
            self.downloadButton.enabled = self.selected.count > 0;
        } else if (self.searchText.length > 0) {
            [self.downloadButton setTitle:[NSString stringWithFormat:@"下载结果（%ld 项）", (long)self.visibleFiles.count]
                                 forState:UIControlStateNormal];
            self.downloadButton.enabled = self.visibleFiles.count > 0;
        } else {
            [self.downloadButton setTitle:[NSString stringWithFormat:@"全部下载（%ld 项）", (long)self.visibleFiles.count]
                                 forState:UIControlStateNormal];
            self.downloadButton.enabled = self.visibleFiles.count > 0;
        }
    }

    UIBarButtonItem *right = nil;
    if (hasAny) {
        right = [[UIBarButtonItem alloc] initWithTitle:(self.selecting ? @"完成" : @"选择")
                                                 style:UIBarButtonItemStylePlain
                                                target:self
                                                action:@selector(onToggleSelecting)];
        right.enabled = !self.working;
    }
    self.navigationItem.rightBarButtonItem = right;

    // 表格底部留白，避免最后一行被悬浮操作栏遮挡
    CGFloat bottomInset = self.bottomBar.hidden ? 24 : 88;
    UIEdgeInsets inset = self.tableView.contentInset;
    if (fabs(inset.bottom - bottomInset) > 0.5) {
        inset.bottom = bottomInset;
        self.tableView.contentInset = inset;
        self.tableView.verticalScrollIndicatorInsets = inset;
    }

    [self refreshBackgroundState];
}

- (void)refreshBackgroundState {
    UIView *bg = self.tableBackgroundView;
    if (!bg) return;
    NSString *query = YXTrim(self.searchText ?: @"");

    if (self.isLoading) {
        bg.hidden = NO;
        self.bgIconView.hidden = YES;
        self.bgRetryButton.hidden = YES;
        [self.bgSpinner startAnimating];
        self.bgTitleLabel.text = @"正在读取目录";
        self.bgMessageLabel.text = @"请稍候…";
        return;
    }
    [self.bgSpinner stopAnimating];
    if (self.loadError.length) {
        bg.hidden = NO;
        self.bgIconView.hidden = NO;
        self.bgIconView.image = [UIImage systemImageNamed:@"exclamationmark.triangle"
                                    withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:40 weight:UIImageSymbolWeightRegular]];
        self.bgTitleLabel.text = @"目录加载失败";
        self.bgMessageLabel.text = self.loadError;
        self.bgRetryButton.hidden = NO;
        return;
    }
    if (self.allFiles.count == 0) {
        bg.hidden = NO;
        self.bgIconView.hidden = NO;
        self.bgIconView.image = [UIImage systemImageNamed:@"folder"
                                    withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:40 weight:UIImageSymbolWeightRegular]];
        self.bgTitleLabel.text = @"这个文件夹是空的";
        self.bgMessageLabel.text = @"返回上一级看看，或下拉刷新";
        self.bgRetryButton.hidden = YES;
        return;
    }
    if (query.length > 0 && self.visibleFiles.count == 0) {
        bg.hidden = NO;
        self.bgIconView.hidden = NO;
        self.bgIconView.image = [UIImage systemImageNamed:@"magnifyingglass"
                                    withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:40 weight:UIImageSymbolWeightRegular]];
        self.bgTitleLabel.text = @"没有找到匹配的文件";
        self.bgMessageLabel.text = [NSString stringWithFormat:@"当前文件夹中没有包含「%@」的项目", query];
        self.bgRetryButton.hidden = YES;
        return;
    }
    bg.hidden = YES;
}

#pragma mark - 目录加载

- (void)recomputeVisible {
    NSArray<YXShareFile *> *source = self.allFiles ?: @[];
    NSArray<YXShareFile *> *sorted = [source sortedArrayUsingComparator:^NSComparisonResult(YXShareFile *a, YXShareFile *b) {
        if (a.isDir != b.isDir) return a.isDir ? NSOrderedAscending : NSOrderedDescending;
        NSComparisonResult r = [(a.name ?: @"") localizedStandardCompare:(b.name ?: @"")];
        if (r == NSOrderedSame) return [(a.fileId ?: @"") compare:(b.fileId ?: @"")];
        return r;
    }];
    NSString *query = YXTrim(self.searchText ?: @"");
    if (query.length) {
        NSMutableArray<YXShareFile *> *filtered = [NSMutableArray array];
        for (YXShareFile *f in sorted) {
            if ([(f.name ?: @"") rangeOfString:query options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound) {
                [filtered addObject:f];
            }
        }
        self.visibleFiles = filtered;
    } else {
        self.visibleFiles = sorted;
    }
    [self.tableView reloadData];
}

- (void)loadCurrentDirectory {
    self.selecting = NO;
    [self.selected removeAllObjects];
    [self.tableView.refreshControl endRefreshing];
    self.loadError = @"";

    NSString *key = [self currentCacheKey];
    NSString *dirId = self.crumbs.lastObject.dirId ?: @"";
    NSArray<YXShareFile *> *cached = self.dirCache[key];
    NSInteger token = ++self.requestSerial;

    if (cached) {
        self.isLoading = NO;
        self.allFiles = cached;
        [self recomputeVisible];
        [self refreshChrome];
        [self fetchDirectoryWithKey:key dirId:dirId token:token silent:YES notifyFailure:NO];
    } else {
        self.isLoading = YES;
        self.allFiles = @[];
        self.visibleFiles = @[];
        [self.tableView reloadData];
        [self refreshChrome];
        [self fetchDirectoryWithKey:key dirId:dirId token:token silent:NO notifyFailure:NO];
    }
}

- (void)fetchDirectoryWithKey:(NSString *)key
                        dirId:(NSString *)dirId
                        token:(NSInteger)token
                       silent:(BOOL)silent
                notifyFailure:(BOOL)notify {
    YXShareSession *session = self.session;
    id<YXShareResolver> resolver = self.resolver;
    NSString *cookie = self.cookie;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSArray<YXShareFile *> *files = [resolver listSession:session dirId:dirId cookie:cookie error:&error];
        NSString *message = error.localizedDescription.length ? error.localizedDescription : @"加载失败";
        dispatch_async(dispatch_get_main_queue(), ^{
            YXShareBrowserViewController *s = weakSelf;
            if (!s || token != s.requestSerial) return;
            [s.tableView.refreshControl endRefreshing];
            if (files) {
                s.dirCache[key] = files;
                s.isLoading = NO;
                s.loadError = @"";
                s.allFiles = files;
                if (s.selected.count > 0) {
                    NSMutableSet<NSString *> *valid = [NSMutableSet set];
                    for (YXShareFile *f in files) [valid addObject:YXShareFileKey(f)];
                    [s.selected intersectSet:valid];
                }
                [s recomputeVisible];
                [s refreshChrome];
            } else {
                NSString *shownMessage = message;
                if ([shownMessage containsString:@"会话已失效"] || [shownMessage containsString:@"重新解析"]) {
                    shownMessage = [shownMessage stringByAppendingString:@"\n请返回「解析」页重新打开分享链接"];
                }
                if (s.allFiles.count > 0) {
                    // 已有缓存内容：刷新失败时保留当前列表，不打断浏览
                    s.isLoading = NO;
                    if (notify) YXShowToast(s, [NSString stringWithFormat:@"刷新失败：%@", message]);
                    [s refreshChrome];
                } else {
                    s.isLoading = NO;
                    s.loadError = shownMessage;
                    s.allFiles = @[];
                    s.visibleFiles = @[];
                    [s.selected removeAllObjects];
                    [s.tableView reloadData];
                    [s refreshChrome];
                }
            }
        });
    });
}

- (void)onRefresh {
    NSString *key = [self currentCacheKey];
    NSString *dirId = self.crumbs.lastObject.dirId ?: @"";
    NSInteger token = ++self.requestSerial;
    self.loadError = @"";
    BOOL hasContent = self.allFiles.count > 0;
    if (!hasContent) self.isLoading = YES;
    [self refreshChrome];
    [self fetchDirectoryWithKey:key dirId:dirId token:token silent:hasContent notifyFailure:YES];
}

- (void)onRetryTapped {
    NSString *key = [self currentCacheKey];
    [self.dirCache removeObjectForKey:key];
    [self loadCurrentDirectory];
}

- (void)openFolder:(YXShareFile *)file {
    if (!file.isDir) return;
    [self resetSearch];
    self.selecting = NO;
    [self.selected removeAllObjects];
    [self.crumbs addObject:[YXShareCrumb crumbWithId:file.fileId ?: @""
                                               name:file.name.length ? file.name : @"文件夹"]];
    [self loadCurrentDirectory];
}

- (void)resetSearch {
    if (self.searchController.isActive) {
        self.searchController.active = NO;
    }
    self.searchController.searchBar.text = @"";
    self.searchText = @"";
}

- (void)onCrumbTapped:(UIButton *)sender {
    NSInteger index = sender.tag;
    if (index < 0 || index >= (NSInteger)self.crumbs.count - 1) return;
    while ((NSInteger)self.crumbs.count > index + 1) [self.crumbs removeLastObject];
    [self resetSearch];
    [self loadCurrentDirectory];
}

#pragma mark - 表格数据源 / 代理

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.visibleFiles.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (self.allFiles.count == 0) return nil;
    return self.searchText.length ? @"搜索结果" : @"当前目录";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (self.allFiles.count == 0) return nil;
    if (self.searchText.length) {
        return [NSString stringWithFormat:@"仅在当前文件夹内搜索，共找到 %ld 项", (long)self.visibleFiles.count];
    }
    BOOL hasFolder = NO;
    for (YXShareFile *f in self.allFiles) {
        if (f.isDir) { hasFolder = YES; break; }
    }
    return hasFolder ? @"长按可使用快捷操作；下载文件夹会自动包含其中的全部文件。"
                     : @"长按可使用快捷操作，点选文件可下载、播放或复制直链。";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    YXShareFileCell *cell = [tableView dequeueReusableCellWithIdentifier:@"file" forIndexPath:indexPath];
    if (indexPath.row >= (NSInteger)self.visibleFiles.count) return cell;
    YXShareFile *file = self.visibleFiles[indexPath.row];
    BOOL selected = self.selecting && [self.selected containsObject:YXShareFileKey(file)];
    [cell configureWithFile:file selecting:self.selecting selected:selected];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)self.visibleFiles.count) return;
    YXShareFile *file = self.visibleFiles[indexPath.row];
    if (self.selecting) {
        NSString *key = YXShareFileKey(file);
        if ([self.selected containsObject:key]) [self.selected removeObject:key];
        else [self.selected addObject:key];
        [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
        [self refreshChrome];
        return;
    }
    if (file.isDir) {
        [self openFolder:file];
    } else {
        [self presentActionsForFile:file];
    }
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.selecting || indexPath.row >= (NSInteger)self.visibleFiles.count) return nil;
    YXShareFile *file = self.visibleFiles[indexPath.row];
    __weak typeof(self) weakSelf = self;
    UIContextualAction *action = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
                                                                         title:(file.isDir ? @"下载文件夹" : @"下载")
                                                                       handler:^(UIContextualAction *a, UIView *v, void (^completion)(BOOL)) {
        YXShareBrowserViewController *s = weakSelf;
        if (s) [s downloadItems:@[file]];
        completion(YES);
    }];
    action.backgroundColor = YXAccentColor();
    return [UISwipeActionsConfiguration configurationWithActions:@[action]];
}

- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath point:(CGPoint)point {
    if (self.selecting || indexPath.row >= (NSInteger)self.visibleFiles.count) return nil;
    YXShareFile *file = self.visibleFiles[indexPath.row];
    __weak typeof(self) weakSelf = self;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu * _Nullable(NSArray<UIMenuElement *> *suggestedActions) {
        YXShareBrowserViewController *s = weakSelf;
        if (!s) return nil;
        NSMutableArray<UIMenuElement *> *actions = [NSMutableArray array];
        if (file.isDir) {
            [actions addObject:[UIAction actionWithTitle:@"打开文件夹"
                                                    image:[UIImage systemImageNamed:@"folder"]
                                               identifier:nil
                                                  handler:^(UIAction *a) { [s openFolder:file]; }]];
            [actions addObject:[UIAction actionWithTitle:@"下载文件夹"
                                                    image:[UIImage systemImageNamed:@"arrow.down.circle"]
                                               identifier:nil
                                                  handler:^(UIAction *a) { [s downloadItems:@[file]]; }]];
        } else {
            [actions addObject:[UIAction actionWithTitle:@"下载"
                                                    image:[UIImage systemImageNamed:@"arrow.down.circle"]
                                               identifier:nil
                                                  handler:^(UIAction *a) { [s downloadItems:@[file]]; }]];
            if (YXShareFileIsPlayable(file)) {
                [actions addObject:[UIAction actionWithTitle:@"在线播放"
                                                        image:[UIImage systemImageNamed:@"play.circle"]
                                                   identifier:nil
                                                      handler:^(UIAction *a) { [s playFile:file]; }]];
            }
            [actions addObject:[UIAction actionWithTitle:@"复制直链"
                                                    image:[UIImage systemImageNamed:@"link"]
                                               identifier:nil
                                                  handler:^(UIAction *a) { [s copyLinkForFile:file]; }]];
        }
        return [UIMenu menuWithTitle:@"" children:actions];
    }];
}

#pragma mark - 搜索

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    self.searchText = searchController.searchBar.text ?: @"";
    [self recomputeVisible];
    [self refreshChrome];
}

#pragma mark - 选择

- (void)onToggleSelecting {
    if (self.working) return;
    self.selecting = !self.selecting;
    [self.selected removeAllObjects];
    [self.tableView reloadData];
    [self refreshChrome];
}

- (void)onSelectAll {
    if (self.visibleFiles.count == 0) return;
    BOOL allSelected = YES;
    for (YXShareFile *f in self.visibleFiles) {
        if (![self.selected containsObject:YXShareFileKey(f)]) {
            allSelected = NO;
            break;
        }
    }
    for (YXShareFile *f in self.visibleFiles) {
        NSString *key = YXShareFileKey(f);
        if (allSelected) [self.selected removeObject:key];
        else [self.selected addObject:key];
    }
    [self.tableView reloadData];
    [self refreshChrome];
}

- (void)onDownloadPressed {
    if (self.working) return;
    NSArray<YXShareFile *> *targets = nil;
    if (self.selecting) {
        NSMutableArray<YXShareFile *> *picked = [NSMutableArray array];
        for (YXShareFile *f in self.allFiles) {
            if ([self.selected containsObject:YXShareFileKey(f)]) [picked addObject:f];
        }
        targets = picked;
    } else {
        targets = self.visibleFiles;
    }
    if (targets.count == 0) return;
    [self downloadItems:targets];
}

#pragma mark - 文件操作

- (void)presentActionsForFile:(YXShareFile *)file {
    NSMutableArray<NSString *> *info = [NSMutableArray array];
    if (!file.isDir && file.size > 0) [info addObject:YXFormatBytes(file.size)];
    if (file.modified.length) [info addObject:file.modified];
    NSString *subtitle = info.count ? [info componentsJoinedByString:@" · "] : nil;

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:(file.name.length ? file.name : @"未命名")
                                                                   message:subtitle
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"下载" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        YXShareBrowserViewController *s = weakSelf;
        if (s) [s downloadItems:@[file]];
    }]];
    if (YXShareFileIsPlayable(file)) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"在线播放" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            YXShareBrowserViewController *s = weakSelf;
            if (s) [s playFile:file];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"复制直链" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        YXShareBrowserViewController *s = weakSelf;
        if (s) [s copyLinkForFile:file];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
    [self presentViewController:sheet animated:YES completion:nil];
}

#pragma mark - 遮罩与取消

- (void)setWorkingText:(NSString *)text cancellable:(BOOL)cancellable {
    self.working = (text != nil);
    self.overlayLabel.text = text ?: @"";
    self.overlay.hidden = (text == nil);
    self.overlayCancelButton.hidden = !cancellable;
    self.overlayCancelButton.enabled = YES;
    [self.overlayCancelButton setTitle:@"取消" forState:UIControlStateNormal];
    if (text != nil) {
        self.workingCancelled = NO;
        self.navigationItem.hidesBackButton = YES;
        self.navigationController.interactivePopGestureRecognizer.enabled = NO;
        self.navigationItem.rightBarButtonItem.enabled = NO;
        self.searchController.searchBar.userInteractionEnabled = NO;
        self.navigationController.navigationBar.userInteractionEnabled = NO;
        self.tabBarController.tabBar.userInteractionEnabled = NO;
    } else {
        self.workingCancelled = NO;
        self.navigationItem.hidesBackButton = NO;
        self.navigationController.interactivePopGestureRecognizer.enabled = YES;
        self.navigationItem.rightBarButtonItem.enabled = YES;
        self.searchController.searchBar.userInteractionEnabled = YES;
        self.navigationController.navigationBar.userInteractionEnabled = YES;
        self.tabBarController.tabBar.userInteractionEnabled = YES;
    }
}

- (void)onCancelWorking {
    if (!self.working) return;
    self.workingCancelled = YES;
    self.overlayCancelButton.enabled = NO;
    [self.overlayCancelButton setTitle:@"正在取消…" forState:UIControlStateNormal];
    self.overlayLabel.text = @"正在取消…";
}

#pragma mark - 文件夹展开 / 批量下载

- (NSArray<YXShareFile *> *)flattenItems:(NSArray<YXShareFile *> *)items
                                resolver:(id<YXShareResolver>)resolver
                                 session:(YXShareSession *)session
                                  cookie:(NSString *)cookie
                               lastError:(NSString **)outError
                             isCancelled:(BOOL (^)(void))isCancelled
                                progress:(void (^)(NSString *text))progress {
    NSMutableArray<YXShareFile *> *files = [NSMutableArray array];
    NSMutableArray<YXShareFile *> *queue = [NSMutableArray array];
    NSMutableSet<NSString *> *visited = [NSMutableSet set];
    NSString *lastErr = nil;

    for (YXShareFile *item in items) {
        if (item.isDir) {
            NSString *key = item.fileId.length ? item.fileId : YXShareFileKey(item);
            if (![visited containsObject:key]) {
                [visited addObject:key];
                [queue addObject:item];
            }
        } else {
            [files addObject:item];
        }
    }

    NSUInteger index = 0;
    while (index < queue.count) {
        if (isCancelled && isCancelled()) {
            if (outError) *outError = lastErr;
            return nil;
        }
        YXShareFile *folder = queue[index];
        index++;
        if (progress) {
            progress([NSString stringWithFormat:@"正在读取文件夹 %lu/%lu…", (unsigned long)index, (unsigned long)queue.count]);
        }
        if (folder.fileId.length == 0) {
            lastErr = [NSString stringWithFormat:@"文件夹「%@」缺少标识，已跳过", folder.name ?: @"未命名"];
            continue;
        }
        NSError *error = nil;
        NSArray<YXShareFile *> *children = [resolver listSession:session dirId:folder.fileId cookie:cookie error:&error];
        if (!children) {
            lastErr = error.localizedDescription.length ? error.localizedDescription : @"读取子文件夹失败";
            continue;
        }
        for (YXShareFile *child in children) {
            if (child.isDir) {
                NSString *key = child.fileId.length ? child.fileId : YXShareFileKey(child);
                if (![visited containsObject:key]) {
                    [visited addObject:key];
                    [queue addObject:child];
                }
            } else {
                [files addObject:child];
            }
        }
        if (files.count >= 2000) {
            lastErr = @"文件数量超过 2000 个，请分批选择下载";
            break;
        }
    }
    if (outError) *outError = lastErr;
    return files;
}

- (void)enqueueLink:(YXDownloadLink *)link name:(NSString *)name threads:(NSInteger)threads {
    NSString *fileName = name.length ? name : (link.fileName.length ? link.fileName : @"download");
    [[YXDownloadManager shared] startTaskWithURL:link.url
                                        fileName:fileName
                                      totalBytes:MAX(0, link.size)
                                          source:YXSharePlatformName(self.session.platform)
                                         threads:threads
                                        audioURL:nil
                                       audioSize:0
                                         headers:link.headers
                                    audioHeaders:nil];
}

- (void)downloadItems:(NSArray<YXShareFile *> *)items {
    if (items.count == 0 || self.working) return;
    self.selecting = NO;
    [self.selected removeAllObjects];
    [self.tableView reloadData];
    [self refreshChrome];

    BOOL hasFolder = NO;
    for (YXShareFile *f in items) {
        if (f.isDir) { hasFolder = YES; break; }
    }
    NSString *initialText = hasFolder ? @"正在读取文件夹…" : (items.count > 1 ? @"正在获取直链…" : @"正在获取直链…");
    [self setWorkingText:initialText cancellable:YES];

    id<YXShareResolver> resolver = self.resolver;
    YXShareSession *session = self.session;
    NSString *cookie = self.cookie;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        BOOL (^isCancelled)(void) = ^BOOL {
            YXShareBrowserViewController *s = weakSelf;
            return (!s) || s.workingCancelled;
        };

        NSString *scanError = nil;
        NSArray<YXShareFile *> *files = items;
        if (hasFolder) {
            files = [weakSelf flattenItems:items
                                  resolver:resolver
                                   session:session
                                    cookie:cookie
                                 lastError:&scanError
                               isCancelled:isCancelled
                                  progress:^(NSString *text) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    YXShareBrowserViewController *s = weakSelf;
                    if (s && s.working && !s.workingCancelled) s.overlayLabel.text = text;
                });
            }];
        }

        if (isCancelled()) {
            dispatch_async(dispatch_get_main_queue(), ^{
                YXShareBrowserViewController *s = weakSelf;
                if (!s) return;
                [s setWorkingText:nil cancellable:NO];
                YXShowToast(s, @"已取消");
            });
            return;
        }
        if (!files) {
            dispatch_async(dispatch_get_main_queue(), ^{
                YXShareBrowserViewController *s = weakSelf;
                if (!s) return;
                [s setWorkingText:nil cancellable:NO];
                YXShowAlert(s, @"读取文件夹失败", scanError ?: @"请稍后重试");
            });
            return;
        }
        if (files.count == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                YXShareBrowserViewController *s = weakSelf;
                if (!s) return;
                [s setWorkingText:nil cancellable:NO];
                YXShowAlert(s, @"没有可下载的文件", scanError ?: @"所选文件夹里没有文件");
            });
            return;
        }

        NSInteger batchCount = (NSInteger)files.count;
        NSMutableArray<YXDownloadLink *> *links = [NSMutableArray array];
        NSString *lastError = scanError;
        for (NSInteger i = 0; i < batchCount; i++) {
            if (isCancelled()) break;
            YXShareFile *file = files[(NSUInteger)i];
            if (batchCount > 1) {
                NSString *text = [NSString stringWithFormat:@"正在获取直链 %ld/%ld", (long)(i + 1), (long)batchCount];
                dispatch_async(dispatch_get_main_queue(), ^{
                    YXShareBrowserViewController *s = weakSelf;
                    if (s && s.working && !s.workingCancelled) s.overlayLabel.text = text;
                });
            }
            NSError *error = nil;
            YXDownloadLink *link = [resolver downloadLinkForSession:session file:file cookie:cookie error:&error];
            if (link && link.url.length) {
                if (link.fileName.length == 0) link.fileName = file.name;
                [links addObject:link];
            } else {
                lastError = error.localizedDescription.length ? error.localizedDescription : @"获取直链失败";
            }
            if (batchCount > 1) {
                // 蓝奏等平台有频控，批量取链之间稍作间隔
                [NSThread sleepForTimeInterval:0.3];
            }
        }
        BOOL cancelledAtEnd = isCancelled();

        dispatch_async(dispatch_get_main_queue(), ^{
            YXShareBrowserViewController *s = weakSelf;
            if (!s) return;
            [s setWorkingText:nil cancellable:NO];
            if (cancelledAtEnd) {
                YXShowToast(s, @"已取消");
                return;
            }
            if (links.count == 0) {
                YXShowAlert(s, @"获取直链失败", lastError ?: @"没有取到下载直链");
                return;
            }
            NSInteger threads = YXDefaultDownloadThreads();
            if (links.count == 1 && batchCount == 1) {
                YXDownloadLink *link = links.firstObject;
                NSString *name = link.fileName.length ? link.fileName : files.firstObject.name;
                [s enqueueLink:link name:name threads:threads];
                YXShowToast(s, [NSString stringWithFormat:@"已加入下载：%@（%@ · 默认 %ld 线程）", name, YXFormatBytes(link.size), (long)threads]);
                return;
            }
            for (YXDownloadLink *link in links) [s enqueueLink:link name:link.fileName threads:threads];
            if ((NSInteger)links.count == batchCount) {
                YXShowAlert(s, @"已加入下载", [NSString stringWithFormat:@"%ld 个文件 · %ld 线程\n可在「下载」页查看进度", (long)links.count, (long)threads]);
            } else {
                YXShowAlert(s, @"部分文件未加入", [NSString stringWithFormat:@"已加入 %ld 个，%ld 个失败\n%@",
                                                   (long)links.count,
                                                   (long)(batchCount - (NSInteger)links.count),
                                                   lastError ?: @""]);
            }
        });
    });
}

- (void)playFile:(YXShareFile *)file {
    if (self.working) return;
    [self setWorkingText:@"正在获取播放地址…" cancellable:NO];
    id<YXShareResolver> resolver = self.resolver;
    YXShareSession *session = self.session;
    NSString *cookie = self.cookie;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        YXDownloadLink *link = [resolver downloadLinkForSession:session file:file cookie:cookie error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            YXShareBrowserViewController *s = weakSelf;
            if (!s) return;
            [s setWorkingText:nil cancellable:NO];
            if (!link || link.url.length == 0) {
                YXShowAlert(s, @"无法播放", error.localizedDescription.length ? error.localizedDescription : @"没有取到播放地址");
                return;
            }
            NSURL *url = [NSURL URLWithString:link.url];
            if (!url) { YXShowAlert(s, @"无法播放", @"播放地址无效"); return; }
            NSDictionary *options = link.headers.count ? @{@"AVURLAssetHTTPHeaderFieldsKey": link.headers} : nil;
            AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:options];
            AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:asset];
            AVPlayerViewController *player = [AVPlayerViewController new];
            player.player = [AVPlayer playerWithPlayerItem:item];
            [s presentViewController:player animated:YES completion:^{ [player.player play]; }];
        });
    });
}

- (void)copyLinkForFile:(YXShareFile *)file {
    if (self.working) return;
    [self setWorkingText:@"正在获取直链…" cancellable:NO];
    id<YXShareResolver> resolver = self.resolver;
    YXShareSession *session = self.session;
    NSString *cookie = self.cookie;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        YXDownloadLink *link = [resolver downloadLinkForSession:session file:file cookie:cookie error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            YXShareBrowserViewController *s = weakSelf;
            if (!s) return;
            [s setWorkingText:nil cancellable:NO];
            if (!link || link.url.length == 0) {
                YXShowAlert(s, @"获取直链失败", error.localizedDescription.length ? error.localizedDescription : @"没有取到下载直链");
                return;
            }
            [UIPasteboard generalPasteboard].string = link.url;
            YXShowAlert(s, @"直链已复制", @"网盘直链需要带上请求头（Cookie / UA / Referer）才能下载，建议直接点「下载」。");
        });
    });
}

@end