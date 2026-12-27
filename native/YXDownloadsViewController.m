//
//  YXDownloadsViewController.m
//  随心下 —— 下载页（v2.2.1：去掉每行常驻的垃圾桶按钮；左滑进入「删除」操作，下载中 / 已暂停 / 失败 / 已完成都能滑删；删除 = 删记录 + 删文件本体 + 清临时分片）
//

#import "YXDownloadsViewController.h"
#import "YXDownloadManager.h"
#import "YXUI.h"

#pragma mark - 任务单元格

@interface YXDownloadCell : UITableViewCell
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UIProgressView *progressBar;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) NSLayoutConstraint *progressHeightConstraint;
- (void)configureWithTask:(YXTask *)task;
@end

@implementation YXDownloadCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.selectionStyle = UITableViewCellSelectionStyleDefault;

        self.nameLabel = [UILabel new];
        self.nameLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        self.nameLabel.numberOfLines = 2;
        self.nameLabel.textColor = [UIColor labelColor];

        self.progressBar = [UIProgressView new];
        self.progressBar.progressTintColor = YXAccentColor();
        self.progressBar.translatesAutoresizingMaskIntoConstraints = NO;
        self.progressHeightConstraint = [self.progressBar.heightAnchor constraintEqualToConstant:4];
        self.progressHeightConstraint.active = YES;

        self.statusLabel = [UILabel new];
        self.statusLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
        self.statusLabel.textColor = [UIColor secondaryLabelColor];
        self.statusLabel.numberOfLines = 2;

        // 纵向 StackView + 上下等距居中：标题与状态行整体严格垂直居中，卡片高度紧贴内容，不再出现底部留白
        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.nameLabel, self.progressBar, self.statusLabel]];
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        stack.axis = UILayoutConstraintAxisVertical;
        stack.alignment = UIStackViewAlignmentFill;
        stack.spacing = 8;
        [stack setCustomSpacing:6 afterView:self.nameLabel];
        [self.contentView addSubview:stack];

        UILayoutGuide *margins = self.contentView.layoutMarginsGuide;
        [NSLayoutConstraint activateConstraints:@[
            [stack.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [stack.topAnchor constraintGreaterThanOrEqualToAnchor:self.contentView.topAnchor constant:16],
            [stack.bottomAnchor constraintLessThanOrEqualToAnchor:self.contentView.bottomAnchor constant:-16],
            [stack.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor],
            [stack.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
            [self.contentView.heightAnchor constraintEqualToAnchor:stack.heightAnchor constant:32],
        ]];
    }
    return self;
}

- (void)configureWithTask:(YXTask *)task {
    self.nameLabel.text = task.fileName;
    self.progressBar.progress = (float)task.progress;
    BOOL hideProgress = (task.state == YXTaskStateCompleted);
    self.progressBar.hidden = hideProgress;
    self.progressHeightConstraint.constant = hideProgress ? 0 : 4;
    self.statusLabel.textColor = [UIColor secondaryLabelColor];

    switch (task.state) {
        case YXTaskStateCompleted:
            if (task.savedToPhotos) {
                self.statusLabel.text = [NSString stringWithFormat:@"已完成 · %@ · 已保存到相册 · 点按预览 / 分享", YXFormatBytes(task.totalBytes)];
            } else {
                self.statusLabel.text = [NSString stringWithFormat:@"已完成 · %@ · 点按预览 / 分享", YXFormatBytes(task.totalBytes)];
            }
            break;
        case YXTaskStateFailed:
            self.statusLabel.textColor = [UIColor systemOrangeColor];
            self.statusLabel.text = task.errorMessage.length ? [NSString stringWithFormat:@"失败：%@（点按重试）", task.errorMessage] : @"下载失败（点按重试）";
            break;
        case YXTaskStatePaused:
            if (task.kind == YXTaskKindHLS) {
                self.statusLabel.text = [NSString stringWithFormat:@"已暂停 · HLS 片段 %lld / %lld · 点按继续", task.receivedBytes, task.totalBytes];
            } else {
                self.statusLabel.text = [NSString stringWithFormat:@"已暂停 · %ld 线程 · %@ / %@ · 点按继续",
                                         (long)task.threads, YXFormatBytes(task.receivedBytes), YXFormatBytes(task.totalBytes)];
            }
            break;
        case YXTaskStateRunning:
        case YXTaskStateQueued: {
            if (task.errorMessage.length) {
                self.statusLabel.textColor = [UIColor systemOrangeColor];
                self.statusLabel.text = task.errorMessage;
                break;
            }
            if (task.kind == YXTaskKindHLS) {
                self.statusLabel.text = [NSString stringWithFormat:@"HLS 下载中 · 片段 %lld / %lld · %ld 路并行",
                                         task.receivedBytes, task.totalBytes, (long)task.threads];
                break;
            }
            NSString *stageSuffix = (task.kind == YXTaskKindDash && task.stage == 2) ? @" · 合轨中" : @"";
            self.statusLabel.text = [NSString stringWithFormat:@"%@%@ · %ld 线程 · %@ / %@ · %@",
                                     [task stateLabel], stageSuffix, (long)task.threads,
                                     YXFormatBytes(task.receivedBytes), YXFormatBytes(task.totalBytes), YXFormatSpeed(task.speed)];
            break;
        }
    }
}

@end

#pragma mark - 下载页

@interface YXDownloadsViewController () <YXDownloadManagerDelegate>
@property (nonatomic, copy) NSArray<YXTask *> *items;
@property (nonatomic, assign) BOOL showingEmptyState;
@property (nonatomic, assign) BOOL suppressReloadDuringSwipeDelete;
@end

@implementation YXDownloadsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"下载";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.navigationController.navigationBar.prefersLargeTitles = YES;
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 68;
    [self.tableView registerClass:[YXDownloadCell class] forCellReuseIdentifier:@"task"];
    [YXDownloadManager shared].delegate = self;

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis.circle"]
                                                                              menu:[self buildMenu]];
    [self reloadList];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.navigationController.navigationBar.prefersLargeTitles = YES;
    [self reloadList];
}

- (UIMenu *)buildMenu {
    __weak typeof(self) weakSelf = self;
    UIAction *resume = [UIAction actionWithTitle:@"全部继续" image:[UIImage systemImageNamed:@"play.fill"] identifier:nil handler:^(UIAction *a) {
        [[YXDownloadManager shared] resumeAll];
        [weakSelf reloadList];
    }];
    UIAction *pause = [UIAction actionWithTitle:@"全部暂停" image:[UIImage systemImageNamed:@"pause.fill"] identifier:nil handler:^(UIAction *a) {
        [[YXDownloadManager shared] pauseAll];
        [weakSelf reloadList];
    }];
    UIAction *clear = [UIAction actionWithTitle:@"清空已完成（含文件）" image:[UIImage systemImageNamed:@"trash.slash"] identifier:nil handler:^(UIAction *a) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        [s confirmClearCompleted];
    }];
    return [UIMenu menuWithChildren:@[resume, pause, clear]];
}

- (void)confirmClearCompleted {
    NSInteger completedCount = 0;
    for (YXTask *t in self.items) if (t.state == YXTaskStateCompleted) completedCount++;
    if (completedCount == 0) {
        YXShowAlert(self, @"没有已完成的任务", @"当前没有可清空的已完成记录");
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空已完成（含文件）"
                                                                   message:[NSString stringWithFormat:@"将删除 %ld 条已完成记录，并同时删除它们已下载到「随心下」文件夹里的文件本体，删除后无法恢复。", (long)completedCount]
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"全部删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [[YXDownloadManager shared] clearCompleted];
        [weakSelf reloadList];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - 数据

- (void)reloadList {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self reloadList]; });
        return;
    }
    YXDownloadManager *manager = [YXDownloadManager shared];
    NSArray<YXTask *> *all;
    @synchronized (manager) { all = [manager.tasks copy]; }
    NSMutableArray<YXTask *> *active = [NSMutableArray array];
    NSMutableArray<YXTask *> *completed = [NSMutableArray array];
    for (YXTask *task in all) {
        if (task.state == YXTaskStateCompleted) [completed addObject:task];
        else [active addObject:task];
    }
    [completed sortUsingComparator:^NSComparisonResult(YXTask *a, YXTask *b) {
        if (a.completedAt > b.completedAt) return NSOrderedAscending;
        if (a.completedAt < b.completedAt) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    NSArray<YXTask *> *oldItems = self.items ?: @[];
    NSArray<YXTask *> *newItems = [active arrayByAddingObjectsFromArray:completed];
    BOOL sameOrder = (oldItems.count == newItems.count);
    BOOL stateChanged = NO;
    if (sameOrder) {
        for (NSUInteger i = 0; i < newItems.count; i++) {
            if (oldItems[i] != newItems[i]) { sameOrder = NO; break; }
            if (oldItems[i].state != newItems[i].state || oldItems[i].savedToPhotos != newItems[i].savedToPhotos) {
                stateChanged = YES;
            }
        }
    }
    self.items = newItems;
    [self updateHeader];

    BOOL empty = (newItems.count == 0);
    if (empty != self.showingEmptyState) {
        self.showingEmptyState = empty;
        self.tableView.backgroundView = empty ? [self emptyStateView] : nil;
    }

    if (sameOrder && !stateChanged) {
        // 任务顺序与状态都没变（多数是下载进度刷新）：原地更新可见 cell，不调用 reloadData，
        // 否则持续刷新会把正在左滑的删除手势强行弹回。
        if (!empty) {
            for (NSIndexPath *ip in [self.tableView indexPathsForVisibleRows]) {
                if (ip.row < 0 || ip.row >= (NSInteger)newItems.count) continue;
                UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:ip];
                if ([cell isKindOfClass:[YXDownloadCell class]]) {
                    [(YXDownloadCell *)cell configureWithTask:newItems[(NSUInteger)ip.row]];
                }
            }
        }
    } else {
        [self.tableView reloadData];
    }
}

- (void)updateHeader {
    NSInteger running = 0;
    NSInteger activeCount = 0;
    double speed = 0;
    for (YXTask *task in self.items) {
        if (task.state == YXTaskStateCompleted) continue;
        activeCount++;
        if (task.state == YXTaskStateRunning) {
            running++;
            speed += task.speed;
        }
    }
    CGFloat width = UIScreen.mainScreen.bounds.size.width;
    UIView *header = self.tableView.tableHeaderView;
    UILabel *label = nil;
    if (!header) {
        header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 44)];
        label = [[UILabel alloc] initWithFrame:CGRectMake(20, 6, width - 40, 32)];
        label.tag = 9001;
        label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        label.textColor = [UIColor secondaryLabelColor];
        label.textAlignment = NSTextAlignmentLeft;
        [header addSubview:label];
        self.tableView.tableHeaderView = header;
    } else {
        label = [header viewWithTag:9001];
        label.frame = CGRectMake(20, 6, width - 40, 32);
    }
    if (running > 0) {
        label.text = [NSString stringWithFormat:@"%ld 个任务下载中 · 总速度 %@", (long)running, YXFormatSpeed(speed)];
    } else if (activeCount > 0) {
        label.text = [NSString stringWithFormat:@"%ld 个任务等待中", (long)activeCount];
    } else {
        label.text = @"当前没有进行中的下载";
    }
}

- (UIView *)emptyStateView {
    UIView *view = [[UIView alloc] initWithFrame:self.tableView.bounds];

    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.down.circle"]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.tintColor = YXAccentColor();
    icon.contentMode = UIViewContentModeScaleAspectFit;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:46 weight:UIImageSymbolWeightLight];
    icon.preferredSymbolConfiguration = cfg;
    [view addSubview:icon];

    UILabel *title = [UILabel new];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = @"暂无下载任务";
    title.font = [UIFont systemFontOfSize:20 weight:UIFontWeightSemibold];
    title.textColor = [UIColor labelColor];
    title.textAlignment = NSTextAlignmentCenter;
    [view addSubview:title];

    UILabel *sub = [UILabel new];
    sub.translatesAutoresizingMaskIntoConstraints = NO;
    sub.numberOfLines = 0;
    sub.textAlignment = NSTextAlignmentCenter;
    sub.font = [UIFont systemFontOfSize:14 weight:UIFontWeightRegular];
    sub.textColor = [UIColor secondaryLabelColor];
    sub.text = @"在「解析」页粘贴分享链接或直链\n解析预览后点击即可开始下载";
    [view addSubview:sub];

    [NSLayoutConstraint activateConstraints:@[
        [icon.centerXAnchor constraintEqualToAnchor:view.centerXAnchor],
        [icon.centerYAnchor constraintEqualToAnchor:view.centerYAnchor constant:-92],
        [icon.widthAnchor constraintEqualToConstant:52],
        [icon.heightAnchor constraintEqualToConstant:52],
        [title.topAnchor constraintEqualToAnchor:icon.bottomAnchor constant:14],
        [title.centerXAnchor constraintEqualToAnchor:view.centerXAnchor],
        [title.leadingAnchor constraintGreaterThanOrEqualToAnchor:view.leadingAnchor constant:24],
        [title.trailingAnchor constraintLessThanOrEqualToAnchor:view.trailingAnchor constant:-24],
        [sub.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:8],
        [sub.centerXAnchor constraintEqualToAnchor:view.centerXAnchor],
        [sub.leadingAnchor constraintGreaterThanOrEqualToAnchor:view.leadingAnchor constant:28],
        [sub.trailingAnchor constraintLessThanOrEqualToAnchor:view.trailingAnchor constant:-28],
    ]];
    return view;
}

#pragma mark - YXDownloadManagerDelegate

- (void)downloadManagerDidUpdate {
    if (self.suppressReloadDuringSwipeDelete) return;
    [self reloadList];
}

- (void)downloadManagerDidFinishTask:(YXTask *)task {
    // 列表已由 downloadManagerDidUpdate 刷新；这里只在失败时给个提醒
    if (task.state == YXTaskStateFailed && task.errorMessage.length) {
        // 轻提示由单元格里的错误文案展示，避免频繁弹窗打扰
    }
}

#pragma mark - UITableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.items.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    YXDownloadCell *cell = [tableView dequeueReusableCellWithIdentifier:@"task" forIndexPath:indexPath];
    [cell configureWithTask:self.items[(NSUInteger)indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    YXTask *task = self.items[(NSUInteger)indexPath.row];
    if (task.state == YXTaskStateCompleted) {
        NSURL *fileURL = [[YXDownloadManager shared] localURLForTask:task];
        if (!fileURL) {
            YXShowAlert(self, @"找不到文件", @"文件可能已被移动或删除，可在「文件」App 的「随心下」文件夹里确认");
            return;
        }
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[fileURL] applicationActivities:nil];
        share.popoverPresentationController.sourceView = tableView;
        share.popoverPresentationController.sourceRect = [tableView rectForRowAtIndexPath:indexPath];
        [self presentViewController:share animated:YES completion:nil];
    } else if (task.state == YXTaskStateRunning || task.state == YXTaskStateQueued) {
        [[YXDownloadManager shared] pauseTask:task];
        [self reloadList];
    } else {
        [[YXDownloadManager shared] resumeTask:task];
        [self reloadList];
    }
}

/// 左滑进入删除操作（和系统邮件 / 相册一样的滑动出红色「删除」按钮）：
/// 下载中 / 已暂停 / 失败 / 已完成的任务都可以滑，删除时取消在途连接、清临时分片，并同时删除文件本体
- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row < 0 || indexPath.row >= (NSInteger)self.items.count) return nil;
    YXTask *task = self.items[(NSUInteger)indexPath.row];
    __weak typeof(self) weakSelf = self;
    UIContextualAction *deleteAction = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                                               title:@"删除"
                                                                             handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) { completionHandler(NO); return; }
        // 先让系统的滑动收起动画走完，再删任务并刷新列表，避免删除按钮卡在半开状态
        s.suppressReloadDuringSwipeDelete = YES;
        [[YXDownloadManager shared] deleteTask:task removeFile:YES];
        completionHandler(YES);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            strongSelf.suppressReloadDuringSwipeDelete = NO;
            [strongSelf reloadList];
        });
    }];
    deleteAction.image = [UIImage systemImageNamed:@"trash"];
    deleteAction.backgroundColor = [UIColor systemRedColor];
    UISwipeActionsConfiguration *config = [UISwipeActionsConfiguration configurationWithActions:@[deleteAction]];
    config.performsFirstActionWithFullSwipe = YES;
    return config;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (self.items.count == 0) return nil;
    return @"点任务：进行中 → 暂停，已暂停 / 失败 → 继续，已完成 → 预览 / 分享\n向左滑动任务：滑出红色「删除」按钮，再点删除——同时删除文件本体（正在下载的任务也能滑删，会立即停止下载并清掉临时分片）\n右上角「清空已完成（含文件）」：一次删掉全部已完成记录及其文件";
}

@end