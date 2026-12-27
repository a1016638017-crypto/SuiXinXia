//
//  YXShareBrowserViewController.m
//  随心下 —— 网盘分享内容浏览（移植自云析 iOS 的 ShareBrowserView.swift）
//

#import "YXShareBrowserViewController.h"
#import "YXAccountStore.h"
#import "YXDownloadManager.h"
#import "YXUI.h"
#import "YXUtil.h"
#import <AVKit/AVKit.h>

@interface YXShareBrowserViewController () <UITableViewDataSource, UITableViewDelegate, UISearchResultsUpdating>
@property (nonatomic, strong) YXShareSession *session;
@property (nonatomic, strong) id<YXShareResolver> resolver;
@property (nonatomic, copy) NSString *cookie;

@property (nonatomic, strong) NSMutableArray<NSString *> *crumbIds;
@property (nonatomic, strong) NSMutableArray<NSString *> *crumbNames;
@property (nonatomic, copy) NSArray<YXShareFile *> *allFiles;
@property (nonatomic, copy) NSArray<YXShareFile *> *visibleFiles;
@property (nonatomic, assign) BOOL isLoading;
@property (nonatomic, copy) NSString *loadError;
@property (nonatomic, copy) NSString *searchText;
@property (nonatomic, assign) BOOL selecting;
@property (nonatomic, strong) NSMutableSet<NSString *> *selected;

@property (nonatomic, strong) UILabel *headerTitleLabel;
@property (nonatomic, strong) UILabel *headerCountLabel;
@property (nonatomic, strong) UIActivityIndicatorView *headerSpinner;
@property (nonatomic, strong) UIScrollView *crumbScroll;
@property (nonatomic, strong) UIStackView *crumbStack;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *bottomBar;
@property (nonatomic, strong) UIButton *selectAllButton;
@property (nonatomic, strong) UIButton *downloadAllButton;
@property (nonatomic, strong) UISearchController *searchController;
@property (nonatomic, strong) UIView *overlay;
@property (nonatomic, strong) UILabel *overlayLabel;
@property (nonatomic, assign) BOOL working;
@end

@implementation YXShareBrowserViewController

- (instancetype)initWithSession:(YXShareSession *)session resolver:(id<YXShareResolver>)resolver {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _session = session;
        _resolver = resolver;
        _cookie = [[YXAccountStore shared] cookieForKey:YXAccountStorageKey(NO, session.platform)] ?: @"";
        _crumbIds = [NSMutableArray arrayWithObject:session.rootId ?: @""];
        _crumbNames = [NSMutableArray arrayWithObject:session.title.length ? session.title : @"分享"];
        _allFiles = @[];
        _visibleFiles = @[];
        _selected = [NSMutableSet set];
        _searchText = @"";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.title = self.session.title;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    [self buildUI];

    UISearchController *search = [[UISearchController alloc] initWithSearchResultsController:nil];
    search.searchResultsUpdater = self;
    search.obscuresBackgroundDuringPresentation = NO;
    search.searchBar.placeholder = @"搜索文件";
    self.navigationItem.searchController = search;
    self.navigationItem.hidesSearchBarWhenScrolling = YES;
    self.definesPresentationContext = YES;
    self.searchController = search;

    [self loadCurrentDirectory];
}

#pragma mark - 界面搭建

- (void)buildUI {
    UIView *header = [UIView new];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    header.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    header.layer.cornerRadius = 18;
    header.layer.cornerCurve = kCACornerCurveContinuous;
    [self.view addSubview:header];

    UIView *dot = [UIView new];
    dot.translatesAutoresizingMaskIntoConstraints = NO;
    dot.backgroundColor = YXSharePlatformTint(self.session.platform);
    dot.layer.cornerRadius = 6;
    [header addSubview:dot];

    self.headerTitleLabel = [UILabel new];
    self.headerTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.headerTitleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    self.headerTitleLabel.numberOfLines = 2;
    self.headerTitleLabel.text = self.session.title;
    [header addSubview:self.headerTitleLabel];

    self.headerCountLabel = [UILabel new];
    self.headerCountLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.headerCountLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
    self.headerCountLabel.textColor = [UIColor secondaryLabelColor];
    [header addSubview:self.headerCountLabel];

    self.headerSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.headerSpinner.translatesAutoresizingMaskIntoConstraints = NO;
    self.headerSpinner.hidesWhenStopped = YES;
    [header addSubview:self.headerSpinner];

    self.crumbScroll = [UIScrollView new];
    self.crumbScroll.translatesAutoresizingMaskIntoConstraints = NO;
    self.crumbScroll.showsHorizontalScrollIndicator = NO;
    [self.view addSubview:self.crumbScroll];

    self.crumbStack = [UIStackView new];
    self.crumbStack.translatesAutoresizingMaskIntoConstraints = NO;
    self.crumbStack.axis = UILayoutConstraintAxisHorizontal;
    self.crumbStack.spacing = 4;
    self.crumbStack.alignment = UIStackViewAlignmentCenter;
    [self.crumbScroll addSubview:self.crumbStack];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = 64;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"file"];
    UIRefreshControl *refresh = [UIRefreshControl new];
    [refresh addTarget:self action:@selector(onRefresh) forControlEvents:UIControlEventValueChanged];
    self.tableView.refreshControl = refresh;
    [self.view addSubview:self.tableView];

    // 底部操作栏
    self.bottomBar = [UIView new];
    self.bottomBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.bottomBar.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    [self.view addSubview:self.bottomBar];

    self.selectAllButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.selectAllButton setTitle:@"全选" forState:UIControlStateNormal];
    [self.selectAllButton setTitleColor:YXAccentColor() forState:UIControlStateNormal];
    self.selectAllButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    self.selectAllButton.backgroundColor = [YXAccentColor() colorWithAlphaComponent:0.12];
    self.selectAllButton.layer.cornerRadius = 14;
    self.selectAllButton.contentEdgeInsets = UIEdgeInsetsMake(10, 14, 10, 14);
    [self.selectAllButton addTarget:self action:@selector(onSelectAll) forControlEvents:UIControlEventTouchUpInside];
    self.selectAllButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.bottomBar addSubview:self.selectAllButton];

    self.downloadAllButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.downloadAllButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.downloadAllButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [self.downloadAllButton setTitleColor:[[UIColor whiteColor] colorWithAlphaComponent:0.6] forState:UIControlStateDisabled];
    self.downloadAllButton.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    self.downloadAllButton.backgroundColor = YXAccentColor();
    self.downloadAllButton.layer.cornerRadius = 14;
    self.downloadAllButton.layer.cornerCurve = kCACornerCurveContinuous;
    [self.downloadAllButton addTarget:self action:@selector(onDownloadAll) forControlEvents:UIControlEventTouchUpInside];
    [self.bottomBar addSubview:self.downloadAllButton];

    // 正在取直链遮罩
    self.overlay = [UIView new];
    self.overlay.translatesAutoresizingMaskIntoConstraints = NO;
    self.overlay.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.35];
    self.overlay.hidden = YES;
    [self.view addSubview:self.overlay];

    UIView *box = [UIView new];
    box.translatesAutoresizingMaskIntoConstraints = NO;
    box.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    box.layer.cornerRadius = 18;
    box.layer.cornerCurve = kCACornerCurveContinuous;
    [self.overlay addSubview:box];

    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    spinner.translatesAutoresizingMaskIntoConstraints = NO;
    [spinner startAnimating];
    [box addSubview:spinner];

    self.overlayLabel = [UILabel new];
    self.overlayLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.overlayLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    self.overlayLabel.textAlignment = NSTextAlignmentCenter;
    self.overlayLabel.numberOfLines = 0;
    [box addSubview:self.overlayLabel];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [header.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [header.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],

        [dot.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:14],
        [dot.topAnchor constraintEqualToAnchor:header.topAnchor constant:18],
        [dot.widthAnchor constraintEqualToConstant:12],
        [dot.heightAnchor constraintEqualToConstant:12],

        [self.headerTitleLabel.leadingAnchor constraintEqualToAnchor:dot.trailingAnchor constant:10],
        [self.headerTitleLabel.topAnchor constraintEqualToAnchor:header.topAnchor constant:12],
        [self.headerTitleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:header.trailingAnchor constant:-48],

        [self.headerCountLabel.leadingAnchor constraintEqualToAnchor:self.headerTitleLabel.leadingAnchor],
        [self.headerCountLabel.topAnchor constraintEqualToAnchor:self.headerTitleLabel.bottomAnchor constant:4],
        [self.headerCountLabel.trailingAnchor constraintLessThanOrEqualToAnchor:header.trailingAnchor constant:-14],
        [self.headerCountLabel.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-12],

        [self.headerSpinner.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-14],
        [self.headerSpinner.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],

        [self.crumbScroll.topAnchor constraintEqualToAnchor:header.bottomAnchor constant:6],
        [self.crumbScroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.crumbScroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.crumbScroll.heightAnchor constraintEqualToConstant:34],

        [self.crumbStack.leadingAnchor constraintEqualToAnchor:self.crumbScroll.contentLayoutGuide.leadingAnchor constant:18],
        [self.crumbStack.trailingAnchor constraintEqualToAnchor:self.crumbScroll.contentLayoutGuide.trailingAnchor constant:-18],
        [self.crumbStack.topAnchor constraintEqualToAnchor:self.crumbScroll.contentLayoutGuide.topAnchor],
        [self.crumbStack.bottomAnchor constraintEqualToAnchor:self.crumbScroll.contentLayoutGuide.bottomAnchor],
        [self.crumbStack.heightAnchor constraintEqualToAnchor:self.crumbScroll.frameLayoutGuide.heightAnchor],

        [self.tableView.topAnchor constraintEqualToAnchor:self.crumbScroll.bottomAnchor constant:2],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],

        [self.bottomBar.topAnchor constraintEqualToAnchor:self.tableView.bottomAnchor],
        [self.bottomBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.bottomBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.bottomBar.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [self.downloadAllButton.topAnchor constraintEqualToAnchor:self.bottomBar.topAnchor constant:10],
        [self.downloadAllButton.trailingAnchor constraintEqualToAnchor:self.bottomBar.trailingAnchor constant:-16],
        [self.downloadAllButton.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-10],
        [self.downloadAllButton.heightAnchor constraintEqualToConstant:48],

        [self.selectAllButton.centerYAnchor constraintEqualToAnchor:self.downloadAllButton.centerYAnchor],
        [self.selectAllButton.leadingAnchor constraintEqualToAnchor:self.bottomBar.leadingAnchor constant:16],
        [self.selectAllButton.trailingAnchor constraintEqualToAnchor:self.downloadAllButton.leadingAnchor constant:-10],

        [self.overlay.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.overlay.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.overlay.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.overlay.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [box.centerXAnchor constraintEqualToAnchor:self.overlay.centerXAnchor],
        [box.centerYAnchor constraintEqualToAnchor:self.overlay.centerYAnchor],
        [box.widthAnchor constraintGreaterThanOrEqualToConstant:200],

        [spinner.topAnchor constraintEqualToAnchor:box.topAnchor constant:20],
        [spinner.centerXAnchor constraintEqualToAnchor:box.centerXAnchor],

        [self.overlayLabel.topAnchor constraintEqualToAnchor:spinner.bottomAnchor constant:12],
        [self.overlayLabel.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:18],
        [self.overlayLabel.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-18],
        [self.overlayLabel.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-20],
    ]];
}

#pragma mark - 刷新界面状态

- (void)refreshChrome {
    self.title = self.crumbNames.lastObject ?: self.session.title;
    self.headerTitleLabel.text = self.session.title;

    if (self.isLoading) {
        [self.headerSpinner startAnimating];
        self.headerCountLabel.text = @"加载中…";
    } else {
        [self.headerSpinner stopAnimating];
        if (self.loadError.length) {
            self.headerCountLabel.text = @"加载失败";
        } else {
            NSInteger folders = 0;
            long long size = 0;
            for (YXShareFile *f in self.allFiles) {
                if (f.isDir) folders += 1; else size += MAX(0, f.size);
            }
            NSInteger files = (NSInteger)self.allFiles.count - folders;
            NSMutableString *text = [NSMutableString stringWithFormat:@"%ld 个文件", (long)files];
            if (folders > 0) [text appendFormat:@" · %ld 个文件夹", (long)folders];
            if (size > 0) [text appendFormat:@" · %@", YXFormatBytes(size)];
            [text appendFormat:@" · %@", YXSharePlatformName(self.session.platform)];
            self.headerCountLabel.text = text;
        }
    }

    [self rebuildBreadcrumb];

    NSArray<YXShareFile *> *downloadable = [self downloadableFiles];
    BOOL hasFiles = !self.isLoading && self.loadError.length == 0 && downloadable.count > 0;
    self.bottomBar.hidden = !hasFiles;
    self.selectAllButton.hidden = !self.selecting;
    if (self.selecting) {
        [self.downloadAllButton setTitle:[NSString stringWithFormat:@"下载所选（%ld）", (long)self.selected.count] forState:UIControlStateNormal];
        self.downloadAllButton.enabled = self.selected.count > 0;
        [self.selectAllButton setTitle:(self.selected.count == downloadable.count ? @"取消全选" : @"全选") forState:UIControlStateNormal];
    } else {
        [self.downloadAllButton setTitle:[NSString stringWithFormat:@"全部下载（%ld）", (long)downloadable.count] forState:UIControlStateNormal];
        self.downloadAllButton.enabled = YES;
    }
    self.navigationItem.rightBarButtonItem = hasFiles
        ? [[UIBarButtonItem alloc] initWithTitle:(self.selecting ? @"完成" : @"选择") style:UIBarButtonItemStylePlain target:self action:@selector(onToggleSelecting)]
        : nil;
}

- (void)rebuildBreadcrumb {
    for (UIView *v in self.crumbStack.arrangedSubviews) {
        [self.crumbStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    for (NSUInteger i = 0; i < self.crumbNames.count; i++) {
        if (i > 0) {
            UILabel *sep = [UILabel new];
            sep.text = @"›";
            sep.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
            sep.textColor = [UIColor tertiaryLabelColor];
            [self.crumbStack addArrangedSubview:sep];
        }
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        BOOL isLast = (i == self.crumbNames.count - 1);
        [b setTitle:(i == 0 ? @"全部" : self.crumbNames[i]) forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:14 weight:(isLast ? UIFontWeightSemibold : UIFontWeightRegular)];
        [b setTitleColor:(isLast ? [UIColor labelColor] : YXAccentColor()) forState:UIControlStateNormal];
        b.tag = (NSInteger)i;
        b.enabled = !isLast;
        [b addTarget:self action:@selector(onCrumbTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.crumbStack addArrangedSubview:b];
    }
}

- (NSArray<YXShareFile *> *)downloadableFiles {
    NSMutableArray<YXShareFile *> *list = [NSMutableArray array];
    for (YXShareFile *f in self.visibleFiles) if (!f.isDir) [list addObject:f];
    return list;
}

- (void)recomputeVisible {
    NSMutableArray<YXShareFile *> *sorted = [NSMutableArray array];
    for (YXShareFile *f in self.allFiles) if (f.isDir) [sorted addObject:f];
    for (YXShareFile *f in self.allFiles) if (!f.isDir) [sorted addObject:f];
    NSString *query = YXTrim(self.searchText ?: @"");
    if (query.length) {
        NSMutableArray<YXShareFile *> *filtered = [NSMutableArray array];
        for (YXShareFile *f in sorted) {
            if ([f.name rangeOfString:query options:NSCaseInsensitiveSearch].location != NSNotFound) [filtered addObject:f];
        }
        self.visibleFiles = filtered;
    } else {
        self.visibleFiles = sorted;
    }
    [self.tableView reloadData];
}

#pragma mark - 加载目录

- (void)onRefresh {
    [self loadCurrentDirectory];
}

- (void)loadCurrentDirectory {
    if (self.isLoading) {
        [self.tableView.refreshControl endRefreshing];
        return;
    }
    self.isLoading = YES;
    self.loadError = @"";
    [self.selected removeAllObjects];
    [self refreshChrome];

    NSString *dirId = self.crumbIds.lastObject ?: @"";
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSArray<YXShareFile *> *files = [self.resolver listSession:self.session dirId:dirId cookie:self.cookie error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            s.isLoading = NO;
            [s.tableView.refreshControl endRefreshing];
            if (files) {
                s.allFiles = files;
                s.loadError = @"";
            } else {
                s.allFiles = @[];
                s.loadError = error.localizedDescription.length ? error.localizedDescription : @"加载失败";
                if ([s.loadError containsString:@"会话已失效"] || [s.loadError containsString:@"重新解析"]) {
                    s.loadError = [s.loadError stringByAppendingString:@"\n请返回「解析」页重新打开分享链接"];
                }
            }
            [s.selected removeAllObjects];
            [s recomputeVisible];
            [s refreshChrome];
        });
    });
}

#pragma mark - 表格

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.visibleFiles.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"file" forIndexPath:indexPath];
    YXShareFile *file = self.visibleFiles[indexPath.row];
    cell.textLabel.text = file.name.length ? file.name : @"未命名";
    cell.textLabel.numberOfLines = 2;
    cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    cell.textLabel.textColor = [UIColor labelColor];

    if (file.isDir) {
        cell.detailTextLabel.text = @"文件夹";
        cell.imageView.image = [UIImage systemImageNamed:@"folder.fill"];
        cell.imageView.tintColor = [UIColor systemOrangeColor];
    } else {
        NSMutableArray<NSString *> *parts = [NSMutableArray array];
        if (file.size > 0) [parts addObject:YXFormatBytes(file.size)];
        if (file.modified.length) [parts addObject:file.modified];
        cell.detailTextLabel.text = parts.count ? [parts componentsJoinedByString:@" · "] : @" ";
        cell.imageView.image = [UIImage systemImageNamed:@"doc.fill"];
        cell.imageView.tintColor = YXAccentColor();
    }
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];

    if (self.selecting && !file.isDir) {
        cell.accessoryType = [self.selected containsObject:file.fileId] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        cell.tintColor = YXAccentColor();
    } else {
        cell.accessoryType = file.isDir ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)self.visibleFiles.count) return;
    YXShareFile *file = self.visibleFiles[indexPath.row];
    if (self.selecting) {
        if (file.isDir) return;
        if ([self.selected containsObject:file.fileId]) [self.selected removeObject:file.fileId];
        else [self.selected addObject:file.fileId];
        [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
        [self refreshChrome];
    } else if (file.isDir) {
        [self.crumbIds addObject:file.fileId ?: @""];
        [self.crumbNames addObject:file.name.length ? file.name : @"文件夹"];
        self.searchController.searchBar.text = @"";
        self.searchText = @"";
        [self loadCurrentDirectory];
    } else {
        [self presentActionsForFile:file];
    }
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.selecting || indexPath.row >= (NSInteger)self.visibleFiles.count) return nil;
    YXShareFile *file = self.visibleFiles[indexPath.row];
    if (file.isDir) return nil;
    __weak typeof(self) weakSelf = self;
    UIContextualAction *action = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"下载"
                                                                       handler:^(UIContextualAction *a, UIView *v, void (^completion)(BOOL)) {
        __strong typeof(weakSelf) s = weakSelf;
        if (s) [s downloadFiles:@[file]];
        completion(YES);
    }];
    action.backgroundColor = YXAccentColor();
    return [UISwipeActionsConfiguration configurationWithActions:@[action]];
}

#pragma mark - 搜索

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    self.searchText = searchController.searchBar.text ?: @"";
    [self recomputeVisible];
    [self refreshChrome];
}

#pragma mark - 选择

- (void)onToggleSelecting {
    self.selecting = !self.selecting;
    [self.selected removeAllObjects];
    [self.tableView reloadData];
    [self refreshChrome];
}

- (void)onSelectAll {
    NSArray<YXShareFile *> *downloadable = [self downloadableFiles];
    if (self.selected.count == downloadable.count) {
        [self.selected removeAllObjects];
    } else {
        for (YXShareFile *f in downloadable) [self.selected addObject:f.fileId];
    }
    [self.tableView reloadData];
    [self refreshChrome];
}

- (void)onDownloadAll {
    NSArray<YXShareFile *> *targets;
    if (self.selecting) {
        NSMutableArray<YXShareFile *> *picked = [NSMutableArray array];
        for (YXShareFile *f in self.visibleFiles) {
            if (!f.isDir && [self.selected containsObject:f.fileId]) [picked addObject:f];
        }
        targets = picked;
    } else {
        targets = [self downloadableFiles];
    }
    if (targets.count == 0) return;
    [self downloadFiles:targets];
}

#pragma mark - 文件操作

- (void)presentActionsForFile:(YXShareFile *)file {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:file.name message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"下载" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        __strong typeof(weakSelf) s = weakSelf;
        if (s) [s downloadFiles:@[file]];
    }]];
    if ([self isPlayableFile:file]) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"在线播放" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            __strong typeof(weakSelf) s = weakSelf;
            if (s) [s playFile:file];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"复制直链" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        __strong typeof(weakSelf) s = weakSelf;
        if (s) [s copyLinkForFile:file];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
    [self presentViewController:sheet animated:YES completion:nil];
}

- (BOOL)isPlayableFile:(YXShareFile *)file {
    NSString *ext = [[file.name pathExtension] lowercaseString];
    NSSet *media = [NSSet setWithArray:@[@"mp4", @"m3u8", @"mov", @"m4v", @"ts", @"mp3", @"m4a", @"aac", @"wav", @"flac"]];
    return [media containsObject:ext];
}

- (void)setWorkingText:(NSString *)text {
    self.working = (text != nil);
    self.overlayLabel.text = text ?: @"";
    self.overlay.hidden = (text == nil);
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

- (void)downloadFiles:(NSArray<YXShareFile *> *)targets {
    if (targets.count == 0 || self.working) return;
    self.selecting = NO;
    [self.selected removeAllObjects];
    [self.tableView reloadData];
    [self refreshChrome];
    [self setWorkingText:(targets.count > 1 ? [NSString stringWithFormat:@"正在获取直链 1/%ld", (long)targets.count] : @"正在获取直链…")];

    id<YXShareResolver> resolver = self.resolver;
    YXShareSession *session = self.session;
    NSString *cookie = self.cookie;
    NSInteger batchCount = (NSInteger)targets.count;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray<YXDownloadLink *> *links = [NSMutableArray array];
        NSString *lastError = nil;
        for (NSInteger i = 0; i < batchCount; i++) {
            YXShareFile *file = targets[(NSUInteger)i];
            if (batchCount > 1) {
                NSString *progressText = [NSString stringWithFormat:@"正在获取直链 %ld/%ld", (long)(i + 1), (long)batchCount];
                dispatch_async(dispatch_get_main_queue(), ^{ weakSelf.overlayLabel.text = progressText; });
            }
            NSError *error = nil;
            YXDownloadLink *link = [resolver downloadLinkForSession:session file:file cookie:cookie error:&error];
            if (link && link.url.length) {
                if (link.fileName.length == 0) link.fileName = file.name;
                [links addObject:link];
            } else {
                lastError = error.localizedDescription.length ? error.localizedDescription : @"获取直链失败";
            }
            // 蓝奏等平台有频控，批量取链之间稍作间隔
            if (batchCount > 1) [NSThread sleepForTimeInterval:0.35];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            [s setWorkingText:nil];
            if (links.count == 0) {
                YXShowAlert(s, @"获取直链失败", lastError ?: @"没有取到下载直链");
                return;
            }
            if (links.count == 1 && batchCount == 1) {
                YXDownloadLink *link = links.firstObject;
                NSString *name = link.fileName.length ? link.fileName : targets.firstObject.name;
                NSInteger threads = YXDefaultDownloadThreads();
                [s enqueueLink:link name:name threads:threads];
                YXShowToast(s, [NSString stringWithFormat:@"已加入下载：%@（%@ · 默认 %ld 线程）", name, YXFormatBytes(link.size), (long)threads]);
            } else {
                NSInteger threads = YXDefaultDownloadThreads();
                for (YXDownloadLink *link in links) [s enqueueLink:link name:link.fileName threads:threads];
                if ((NSInteger)links.count == batchCount) {
                    YXShowAlert(s, @"已加入下载", [NSString stringWithFormat:@"%ld 个文件 · %ld 线程\n可在「下载」页查看进度", (long)links.count, (long)threads]);
                } else {
                    YXShowAlert(s, @"部分文件未加入", [NSString stringWithFormat:@"已加入 %ld 个，%ld 个失败\n%@", (long)links.count, (long)(batchCount - (NSInteger)links.count), lastError ?: @""]);
                }
            }
        });
    });
}

- (void)playFile:(YXShareFile *)file {
    if (self.working) return;
    [self setWorkingText:@"正在获取播放地址…"];
    id<YXShareResolver> resolver = self.resolver;
    YXShareSession *session = self.session;
    NSString *cookie = self.cookie;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        YXDownloadLink *link = [resolver downloadLinkForSession:session file:file cookie:cookie error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            [s setWorkingText:nil];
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
    [self setWorkingText:@"正在获取直链…"];
    id<YXShareResolver> resolver = self.resolver;
    YXShareSession *session = self.session;
    NSString *cookie = self.cookie;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        YXDownloadLink *link = [resolver downloadLinkForSession:session file:file cookie:cookie error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            [s setWorkingText:nil];
            if (!link || link.url.length == 0) {
                YXShowAlert(s, @"获取直链失败", error.localizedDescription.length ? error.localizedDescription : @"没有取到下载直链");
                return;
            }
            [UIPasteboard generalPasteboard].string = link.url;
            YXShowAlert(s, @"直链已复制", @"网盘直链需要带上请求头（Cookie / UA / Referer）才能下载，建议直接点「下载」。");
        });
    });
}

#pragma mark - 面包屑点击

- (void)onCrumbTapped:(UIButton *)sender {
    NSInteger index = sender.tag;
    if (index < 0 || index >= (NSInteger)self.crumbNames.count - 1) return;
    while ((NSInteger)self.crumbNames.count > index + 1) {
        [self.crumbNames removeLastObject];
        [self.crumbIds removeLastObject];
    }
    self.searchController.searchBar.text = @"";
    self.searchText = @"";
    [self loadCurrentDirectory];
}

@end