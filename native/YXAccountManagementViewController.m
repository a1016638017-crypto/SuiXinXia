//
//  YXAccountManagementViewController.m
//  随心下 —— 高级管理（二级账号管理）与账号资料编辑
//

#import "YXAccountManagementViewController.h"
#import "YXUserAccountManager.h"
#import "YXAccountAvatar.h"
#import "YXUsageTracker.h"
#import "YXUI.h"

static NSDictionary<NSString *, NSNumber *> *YXAccountDefaultPermissions(void) {
    return @{
        YXPermissionAnnouncementPublish: @YES,
        YXPermissionAnnouncementEdit: @YES,
        YXPermissionAnnouncementDelete: @YES,
    };
}

static NSDictionary<NSString *, NSNumber *> *YXAccountNormalizedPermissions(id raw) {
    NSMutableDictionary<NSString *, NSNumber *> *out = [YXAccountDefaultPermissions() mutableCopy];
    if ([raw isKindOfClass:[NSDictionary class]]) {
        for (id key in (NSDictionary *)raw) {
            if (![key isKindOfClass:[NSString class]]) continue;
            id value = ((NSDictionary *)raw)[key];
            BOOL enabled = YES;
            if ([value isKindOfClass:[NSNumber class]]) enabled = [(NSNumber *)value boolValue];
            else if ([value isKindOfClass:[NSString class]]) {
                NSString *text = [(NSString *)value lowercaseString];
                enabled = ([text isEqualToString:@"true"] || [text isEqualToString:@"1"] || [text isEqualToString:@"yes"] || [text isEqualToString:@"on"]);
            }
            out[(NSString *)key] = @(enabled);
        }
    }
    return [out copy];
}

static NSString *YXPermissionSummary(NSDictionary<NSString *, NSNumber *> *permissions) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if ([permissions[YXPermissionAnnouncementPublish] boolValue]) [parts addObject:@"发布"];
    if ([permissions[YXPermissionAnnouncementEdit] boolValue]) [parts addObject:@"编辑"];
    if ([permissions[YXPermissionAnnouncementDelete] boolValue]) [parts addObject:@"删除"];
    if (parts.count == 0) return @"二级权限 · 暂无云公告权限";
    return [NSString stringWithFormat:@"二级权限 · %@", [parts componentsJoinedByString:@" / "]];
}

#pragma mark - 二级账号列表单元格

@interface YXManagedAccountCell : UITableViewCell
@property (nonatomic, strong) UIImageView *avatarView;
@property (nonatomic, strong) UIImageView *placeholderIcon;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@end

@implementation YXManagedAccountCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(nullable NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        self.avatarView = [UIImageView new];
        self.avatarView.translatesAutoresizingMaskIntoConstraints = NO;
        self.avatarView.backgroundColor = YXAccentColor();
        self.avatarView.layer.cornerRadius = 22;
        self.avatarView.layer.cornerCurve = kCACornerCurveContinuous;
        self.avatarView.clipsToBounds = YES;
        self.avatarView.contentMode = UIViewContentModeScaleAspectFill;
        [self.contentView addSubview:self.avatarView];

        self.placeholderIcon = [UIImageView new];
        self.placeholderIcon.translatesAutoresizingMaskIntoConstraints = NO;
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightMedium];
        self.placeholderIcon.image = [UIImage systemImageNamed:@"person.fill" withConfiguration:cfg];
        self.placeholderIcon.tintColor = [UIColor whiteColor];
        self.placeholderIcon.contentMode = UIViewContentModeScaleAspectFit;
        [self.avatarView addSubview:self.placeholderIcon];

        self.titleLabel = [UILabel new];
        self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        self.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        self.titleLabel.textColor = [UIColor labelColor];
        self.titleLabel.numberOfLines = 1;
        [self.contentView addSubview:self.titleLabel];

        self.subtitleLabel = [UILabel new];
        self.subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        self.subtitleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
        self.subtitleLabel.textColor = [UIColor secondaryLabelColor];
        self.subtitleLabel.numberOfLines = 1;
        [self.contentView addSubview:self.subtitleLabel];

        [NSLayoutConstraint activateConstraints:@[
            [self.avatarView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
            [self.avatarView.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [self.avatarView.widthAnchor constraintEqualToConstant:44],
            [self.avatarView.heightAnchor constraintEqualToConstant:44],
            [self.placeholderIcon.centerXAnchor constraintEqualToAnchor:self.avatarView.centerXAnchor],
            [self.placeholderIcon.centerYAnchor constraintEqualToAnchor:self.avatarView.centerYAnchor],
            [self.placeholderIcon.widthAnchor constraintEqualToConstant:25],
            [self.placeholderIcon.heightAnchor constraintEqualToConstant:25],
            [self.titleLabel.leadingAnchor constraintEqualToAnchor:self.avatarView.trailingAnchor constant:14],
            [self.titleLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:14],
            [self.titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.contentView.trailingAnchor constant:-8],
            [self.subtitleLabel.leadingAnchor constraintEqualToAnchor:self.titleLabel.leadingAnchor],
            [self.subtitleLabel.topAnchor constraintEqualToAnchor:self.titleLabel.bottomAnchor constant:3],
            [self.subtitleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.contentView.trailingAnchor constant:-8],
            [self.subtitleLabel.bottomAnchor constraintLessThanOrEqualToAnchor:self.contentView.bottomAnchor constant:-12],
        ]];
    }
    return self;
}

- (void)configureWithUsername:(NSString *)username avatarBase64:(nullable NSString *)avatarBase64 permissions:(nullable NSDictionary<NSString *, NSNumber *> *)permissions {
    self.titleLabel.text = username;
    self.subtitleLabel.text = YXPermissionSummary(YXAccountNormalizedPermissions(permissions));
    UIImage *avatar = YXAvatarImageFromBase64(avatarBase64);
    if (avatar) {
        self.avatarView.image = avatar;
        self.placeholderIcon.hidden = YES;
    } else {
        self.avatarView.image = nil;
        self.placeholderIcon.hidden = NO;
    }
}

@end

#pragma mark - 高级管理列表

@interface YXAccountManagementViewController ()
@property (nonatomic, strong) NSArray<NSDictionary *> *accounts;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, copy, nullable) NSString *loadError;
@property (nonatomic, assign) NSInteger totalUsers;
@property (nonatomic, assign) BOOL statsLoaded;
@property (nonatomic, copy, nullable) NSString *statsError;
@end

@implementation YXAccountManagementViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"高级管理";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 72;
    [self.tableView registerClass:[YXManagedAccountCell class] forCellReuseIdentifier:@"managedAccount"];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd
                                                                                           target:self
                                                                                           action:@selector(onAddTapped)];
    UIRefreshControl *refresh = [UIRefreshControl new];
    [refresh addTarget:self action:@selector(onRefreshPulled:) forControlEvents:UIControlEventValueChanged];
    self.refreshControl = refresh;
    self.accounts = @[];
    YXUsageTracker *tracker = [YXUsageTracker shared];
    self.totalUsers = tracker.cachedTotalUsers;
    self.statsLoaded = (tracker.cachedTotalUsers > 0);
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onUsageStatsChanged:)
                                                 name:YXUsageStatsDidChangeNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    YXUserAccountManager *manager = [YXUserAccountManager shared];
    if (!manager.canManageAccounts) {
        [self.navigationController popViewControllerAnimated:NO];
        return;
    }
    [self loadAccounts];
    [self loadUsageStats];
}

- (void)onRefreshPulled:(UIRefreshControl *)refresh {
    [self loadAccounts];
    [self loadUsageStats];
}

- (void)onUsageStatsChanged:(NSNotification *)notification {
    (void)notification;
    YXUsageTracker *tracker = [YXUsageTracker shared];
    self.totalUsers = tracker.cachedTotalUsers;
    self.statsLoaded = (tracker.cachedTotalUsers > 0);
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone];
}

- (void)loadUsageStats {
    __weak typeof(self) weakSelf = self;
    [[YXUsageTracker shared] fetchTotalUsersWithCompletion:^(NSInteger totalUsers, BOOL fromCache, NSString * _Nullable errorMessage) {
        YXAccountManagementViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        (void)fromCache;
        if (totalUsers > 0 || errorMessage.length == 0) {
            strongSelf.totalUsers = totalUsers;
            strongSelf.statsLoaded = YES;
            strongSelf.statsError = nil;
        } else if (!strongSelf.statsLoaded) {
            strongSelf.statsError = errorMessage;
        }
        [strongSelf.tableView reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone];
    }];
}

- (void)loadAccounts {
    YXUserAccountManager *manager = [YXUserAccountManager shared];
    if (!manager.canManageAccounts) {
        [self.navigationController popViewControllerAnimated:NO];
        return;
    }
    self.loading = (self.accounts.count == 0);
    self.loadError = nil;
    [self updateBackgroundView];
    __weak typeof(self) weakSelf = self;
    [manager fetchLevel2AccountsWithCompletion:^(NSArray<NSDictionary *> * _Nullable accounts, NSString * _Nullable message) {
        YXAccountManagementViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.loading = NO;
        [strongSelf.refreshControl endRefreshing];
        if (accounts) {
            strongSelf.accounts = accounts;
            strongSelf.loadError = nil;
        } else {
            strongSelf.loadError = message ?: @"读取账号列表失败";
        }
        [strongSelf.tableView reloadData];
        [strongSelf updateBackgroundView];
    }];
}

- (void)updateBackgroundView {
    // 空状态与加载状态改为在二级账号分组中显示占位行，保证顶部「使用统计」始终可见
    self.tableView.backgroundView = nil;
}

- (void)onAddTapped {
    YXAccountEditViewController *editor = [[YXAccountEditViewController alloc] initWithMode:YXAccountEditModeCreateLevel2
                                                                           originalUsername:nil
                                                                              initialUsername:nil
                                                                         initialAvatarBase64:nil
                                                                       initialPermissions:nil];
    [self.navigationController pushViewController:editor animated:YES];
}

#pragma mark - Table view

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 1;   // 总使用人数
    return MAX(1, (NSInteger)self.accounts.count);
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"使用统计";
    return [NSString stringWithFormat:@"二级账号（%lu）", (unsigned long)self.accounts.count];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) {
        return @"每台设备安装并首次打开 App 计为 1 人（无需登录）；同一安装内重复打开不会重复计数，卸载重装会重新计数。";
    }
    return @"一级权限可在此新增、编辑或移除二级账号，并配置云公告发布、编辑（含置顶）、删除权限（默认全部开启）。移除账号后该账号将无法登录，已登录设备会自动下线。";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.text = @"总使用人数";
        cell.textLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
        cell.textLabel.textColor = [UIColor labelColor];
        cell.imageView.image = [UIImage systemImageNamed:@"person.3.fill"];
        cell.imageView.tintColor = YXAccentColor();

        NSString *value = nil;
        if (self.statsLoaded) {
            value = [NSString stringWithFormat:@"%ld 人", (long)self.totalUsers];
        } else if (self.statsError.length > 0) {
            value = @"读取失败";
        } else {
            value = @"读取中…";
        }
        cell.detailTextLabel.text = value;
        cell.detailTextLabel.font = [UIFont monospacedDigitSystemFontOfSize:17 weight:UIFontWeightSemibold];
        cell.detailTextLabel.textColor = self.statsLoaded ? [UIColor labelColor] : [UIColor secondaryLabelColor];
        return cell;
    }

    if (self.accounts.count == 0) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.numberOfLines = 0;
        cell.textLabel.textAlignment = NSTextAlignmentCenter;
        cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
        cell.textLabel.textColor = [UIColor secondaryLabelColor];
        if (self.loading) {
            cell.textLabel.text = @"正在读取二级账号…";
        } else if (self.loadError.length > 0) {
            cell.textLabel.text = [NSString stringWithFormat:@"%@\n下拉可重试", self.loadError];
        } else {
            cell.textLabel.text = @"暂无二级账号\n点击右上角「+」新增";
        }
        return cell;
    }

    YXManagedAccountCell *cell = [tableView dequeueReusableCellWithIdentifier:@"managedAccount" forIndexPath:indexPath];
    NSDictionary *account = self.accounts[(NSUInteger)indexPath.row];
    [cell configureWithUsername:account[@"username"] ?: @"" avatarBase64:account[@"avatar"] permissions:account[@"permissions"]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) return;
    if (self.accounts.count == 0 || indexPath.row >= (NSInteger)self.accounts.count) return;
    NSDictionary *account = self.accounts[(NSUInteger)indexPath.row];
    NSString *username = account[@"username"] ?: @"";
    YXAccountEditViewController *editor = [[YXAccountEditViewController alloc] initWithMode:YXAccountEditModeEditLevel2
                                                                           originalUsername:username
                                                                              initialUsername:username
                                                                         initialAvatarBase64:account[@"avatar"]
                                                                       initialPermissions:account[@"permissions"]];
    [self.navigationController pushViewController:editor animated:YES];
}

@end

#pragma mark - 账号编辑表单

@interface YXAccountEditViewController () <UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, assign) YXAccountEditMode mode;
@property (nonatomic, copy, nullable) NSString *originalUsername;
@property (nonatomic, copy) NSString *avatarBase64;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *permissions;
@property (nonatomic, strong) NSArray<NSString *> *permissionKeys;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *contentStack;
@property (nonatomic, strong) UIButton *avatarButton;
@property (nonatomic, strong) UIImageView *avatarImageView;
@property (nonatomic, strong) UIImageView *avatarPlaceholder;
@property (nonatomic, strong) UITextField *usernameField;
@property (nonatomic, strong) UITextField *passwordField;
@property (nonatomic, strong) UILabel *errorLabel;
@property (nonatomic, strong) UIButton *saveButton;
@property (nonatomic, strong) UIButton *deleteButton;
@property (nonatomic, assign) BOOL busy;
@end

@implementation YXAccountEditViewController

- (instancetype)initWithMode:(YXAccountEditMode)mode
            originalUsername:(nullable NSString *)originalUsername
               initialUsername:(nullable NSString *)initialUsername
          initialAvatarBase64:(nullable NSString *)initialAvatarBase64
        initialPermissions:(nullable NSDictionary<NSString *, NSNumber *> *)initialPermissions {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _mode = mode;
        _originalUsername = [originalUsername copy];
        _permissionKeys = @[
            YXPermissionAnnouncementPublish,
            YXPermissionAnnouncementEdit,
            YXPermissionAnnouncementDelete,
        ];
        _permissions = [YXAccountNormalizedPermissions(initialPermissions) mutableCopy];
        if (mode == YXAccountEditModeEditSelf) {
            YXUserAccountManager *manager = [YXUserAccountManager shared];
            _originalUsername = [manager.username copy];
            _avatarBase64 = [(manager.avatarBase64 ?: @"") copy];
        } else {
            _avatarBase64 = [(initialAvatarBase64 ?: @"") copy];
        }
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    if (self.mode == YXAccountEditModeCreateLevel2) self.title = @"新增二级账号";
    else if (self.mode == YXAccountEditModeEditLevel2) self.title = @"编辑二级账号";
    else self.title = @"编辑个人资料";

    self.scrollView = [UIScrollView new];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    self.scrollView.alwaysBounceVertical = YES;
    [self.view addSubview:self.scrollView];

    self.contentStack = [[UIStackView alloc] init];
    self.contentStack.translatesAutoresizingMaskIntoConstraints = NO;
    self.contentStack.axis = UILayoutConstraintAxisVertical;
    self.contentStack.alignment = UIStackViewAlignmentFill;
    self.contentStack.spacing = 18;
    [self.scrollView addSubview:self.contentStack];

    [NSLayoutConstraint activateConstraints:@[
        [self.scrollView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor],
        [self.contentStack.topAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.topAnchor constant:24],
        [self.contentStack.leadingAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.leadingAnchor constant:20],
        [self.contentStack.trailingAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.trailingAnchor constant:-20],
        [self.contentStack.bottomAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.bottomAnchor constant:-28],
    ]];

    [self buildAvatarSection];
    [self buildFieldsCard];
    if (self.mode != YXAccountEditModeEditSelf) {
        [self buildPermissionsSection];
    }
    [self buildHintLabel];
    [self buildErrorLabel];
    [self buildActionButtons];
    [self refreshAvatarDisplay];

    YXUserAccountManager *manager = [YXUserAccountManager shared];
    NSString *name = nil;
    if (self.mode == YXAccountEditModeEditSelf) name = manager.username;
    else if (self.mode == YXAccountEditModeEditLevel2) name = self.originalUsername;
    self.usernameField.text = name ?: @"";
    if (self.mode == YXAccountEditModeCreateLevel2) {
        self.passwordField.placeholder = @"密码（至少 10 位，含大小写字母、数字、特殊符号）";
    } else {
        self.passwordField.placeholder = @"新密码（留空则不修改）";
    }
}

- (void)buildAvatarSection {
    UIStackView *avatarStack = [[UIStackView alloc] init];
    avatarStack.axis = UILayoutConstraintAxisVertical;
    avatarStack.alignment = UIStackViewAlignmentCenter;
    avatarStack.spacing = 10;

    self.avatarButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.avatarButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.avatarButton.backgroundColor = YXAccentColor();
    self.avatarButton.layer.cornerRadius = 44;
    self.avatarButton.layer.cornerCurve = kCACornerCurveContinuous;
    self.avatarButton.clipsToBounds = YES;
    [self.avatarButton addTarget:self action:@selector(onAvatarTapped) forControlEvents:UIControlEventTouchUpInside];
    [NSLayoutConstraint activateConstraints:@[
        [self.avatarButton.widthAnchor constraintEqualToConstant:88],
        [self.avatarButton.heightAnchor constraintEqualToConstant:88],
    ]];

    self.avatarImageView = [UIImageView new];
    self.avatarImageView.translatesAutoresizingMaskIntoConstraints = NO;
    self.avatarImageView.userInteractionEnabled = NO;
    self.avatarImageView.contentMode = UIViewContentModeScaleAspectFill;
    self.avatarImageView.clipsToBounds = YES;
    self.avatarImageView.layer.cornerRadius = 44;
    [self.avatarButton addSubview:self.avatarImageView];

    self.avatarPlaceholder = [UIImageView new];
    self.avatarPlaceholder.translatesAutoresizingMaskIntoConstraints = NO;
    self.avatarPlaceholder.userInteractionEnabled = NO;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:38 weight:UIImageSymbolWeightMedium];
    self.avatarPlaceholder.image = [UIImage systemImageNamed:@"person.fill" withConfiguration:cfg];
    self.avatarPlaceholder.tintColor = [UIColor whiteColor];
    self.avatarPlaceholder.contentMode = UIViewContentModeScaleAspectFit;
    [self.avatarButton addSubview:self.avatarPlaceholder];

    [NSLayoutConstraint activateConstraints:@[
        [self.avatarImageView.topAnchor constraintEqualToAnchor:self.avatarButton.topAnchor],
        [self.avatarImageView.leadingAnchor constraintEqualToAnchor:self.avatarButton.leadingAnchor],
        [self.avatarImageView.trailingAnchor constraintEqualToAnchor:self.avatarButton.trailingAnchor],
        [self.avatarImageView.bottomAnchor constraintEqualToAnchor:self.avatarButton.bottomAnchor],
        [self.avatarPlaceholder.centerXAnchor constraintEqualToAnchor:self.avatarButton.centerXAnchor],
        [self.avatarPlaceholder.centerYAnchor constraintEqualToAnchor:self.avatarButton.centerYAnchor],
    ]];

    UILabel *hint = [UILabel new];
    hint.text = @"点击设置头像";
    hint.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    hint.textColor = YXAccentColor();
    hint.textAlignment = NSTextAlignmentCenter;
    [avatarStack addArrangedSubview:self.avatarButton];
    [avatarStack addArrangedSubview:hint];
    [self.contentStack addArrangedSubview:avatarStack];
}

- (UIView *)fieldRowWithIcon:(NSString *)iconName field:(UITextField *)field {
    UIView *row = [UIView new];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    UIImageView *icon = [UIImageView new];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightMedium];
    icon.image = [UIImage systemImageNamed:iconName withConfiguration:cfg];
    icon.tintColor = [UIColor secondaryLabelColor];
    icon.contentMode = UIViewContentModeScaleAspectFit;
    [row addSubview:icon];
    field.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:field];
    [NSLayoutConstraint activateConstraints:@[
        [row.heightAnchor constraintEqualToConstant:52],
        [icon.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:14],
        [icon.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:20],
        [icon.heightAnchor constraintEqualToConstant:20],
        [field.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:10],
        [field.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [field.heightAnchor constraintEqualToConstant:44],
        [field.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-14],
    ]];
    return row;
}

- (UIView *)separatorLine {
    UIView *line = [UIView new];
    line.translatesAutoresizingMaskIntoConstraints = NO;
    line.backgroundColor = [UIColor separatorColor];
    [line.heightAnchor constraintEqualToConstant:1.0 / UIScreen.mainScreen.scale].active = YES;
    return line;
}

- (void)buildFieldsCard {
    self.usernameField = [UITextField new];
    self.usernameField.placeholder = @"用户名";
    self.usernameField.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    self.usernameField.textColor = [UIColor labelColor];
    self.usernameField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.usernameField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.usernameField.spellCheckingType = UITextSpellCheckingTypeNo;
    self.usernameField.textContentType = UITextContentTypeUsername;
    self.usernameField.returnKeyType = UIReturnKeyNext;
    self.usernameField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.usernameField.accessibilityLabel = @"用户名";

    self.passwordField = [UITextField new];
    self.passwordField.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    self.passwordField.textColor = [UIColor labelColor];
    self.passwordField.secureTextEntry = YES;
    self.passwordField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.passwordField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.passwordField.spellCheckingType = UITextSpellCheckingTypeNo;
    self.passwordField.textContentType = UITextContentTypeNewPassword;
    self.passwordField.returnKeyType = UIReturnKeyDone;
    self.passwordField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.passwordField.accessibilityLabel = @"密码";

    UIStackView *fieldsStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self fieldRowWithIcon:@"person" field:self.usernameField],
        [self separatorLine],
        [self fieldRowWithIcon:@"lock" field:self.passwordField],
    ]];
    fieldsStack.axis = UILayoutConstraintAxisVertical;
    fieldsStack.alignment = UIStackViewAlignmentFill;
    fieldsStack.spacing = 0;
    fieldsStack.translatesAutoresizingMaskIntoConstraints = NO;

    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 16;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    [card addSubview:fieldsStack];
    [NSLayoutConstraint activateConstraints:@[
        [fieldsStack.topAnchor constraintEqualToAnchor:card.topAnchor],
        [fieldsStack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [fieldsStack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [fieldsStack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
    ]];
    [self.contentStack addArrangedSubview:card];
    [self.contentStack setCustomSpacing:10 afterView:card];
}

- (void)buildPermissionsSection {
    UILabel *sectionTitle = [UILabel new];
    sectionTitle.text = @"权限管理";
    sectionTitle.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    sectionTitle.textColor = [UIColor secondaryLabelColor];
    [self.contentStack addArrangedSubview:sectionTitle];
    [self.contentStack setCustomSpacing:8 afterView:sectionTitle];

    NSArray<NSString *> *titles = @[@"发布云公告", @"编辑云公告", @"删除云公告"];
    NSArray<NSString *> *subtitles = @[@"允许新建并发布云公告", @"允许修改公告内容与置顶状态", @"允许删除已有云公告"];
    NSMutableArray<UIView *> *rows = [NSMutableArray array];
    for (NSUInteger i = 0; i < self.permissionKeys.count; i++) {
        NSString *key = self.permissionKeys[i];
        UIView *row = [UIView new];
        row.translatesAutoresizingMaskIntoConstraints = NO;

        UILabel *titleLabel = [UILabel new];
        titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        titleLabel.text = i < titles.count ? titles[i] : key;
        titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
        titleLabel.textColor = [UIColor labelColor];
        [row addSubview:titleLabel];

        UILabel *subtitleLabel = [UILabel new];
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        subtitleLabel.text = i < subtitles.count ? subtitles[i] : @"";
        subtitleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
        subtitleLabel.textColor = [UIColor secondaryLabelColor];
        subtitleLabel.numberOfLines = 0;
        [row addSubview:subtitleLabel];

        UISwitch *sw = [UISwitch new];
        sw.translatesAutoresizingMaskIntoConstraints = NO;
        sw.onTintColor = YXAccentColor();
        sw.tag = (NSInteger)i;
        sw.on = [self.permissions[key] boolValue];
        [sw addTarget:self action:@selector(onPermissionSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        [row addSubview:sw];

        [NSLayoutConstraint activateConstraints:@[
            [row.heightAnchor constraintGreaterThanOrEqualToConstant:58],
            [titleLabel.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
            [titleLabel.topAnchor constraintEqualToAnchor:row.topAnchor constant:10],
            [titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:sw.leadingAnchor constant:-10],
            [subtitleLabel.leadingAnchor constraintEqualToAnchor:titleLabel.leadingAnchor],
            [subtitleLabel.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:2],
            [subtitleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:sw.leadingAnchor constant:-10],
            [subtitleLabel.bottomAnchor constraintLessThanOrEqualToAnchor:row.bottomAnchor constant:-10],
            [sw.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
            [sw.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        ]];
        [rows addObject:row];
        if (i + 1 < self.permissionKeys.count) {
            [rows addObject:[self separatorLine]];
        }
    }

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:rows];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;

    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 16;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    [card addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
    ]];
    [self.contentStack addArrangedSubview:card];
    [self.contentStack setCustomSpacing:8 afterView:card];

    UILabel *hint = [UILabel new];
    hint.text = @"二级账号默认全部开启；关闭后对应操作将不可用。后续新增权限也会出现在这里，一级权限账号始终拥有全部权限。";
    hint.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    hint.textColor = [UIColor secondaryLabelColor];
    hint.numberOfLines = 0;
    [self.contentStack addArrangedSubview:hint];
    [self.contentStack setCustomSpacing:18 afterView:hint];
}

- (void)onPermissionSwitchChanged:(UISwitch *)sender {
    if (sender.tag < 0 || sender.tag >= (NSInteger)self.permissionKeys.count) return;
    NSString *key = self.permissionKeys[(NSUInteger)sender.tag];
    self.permissions[key] = @(sender.isOn);
}

- (void)buildHintLabel {
    UILabel *hint = [UILabel new];
    hint.text = @"密码需超过 9 个字符（至少 10 位），且同时包含数字、大写字母、小写字母和特殊符号。密码只能重设，无法查看。";
    hint.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    hint.textColor = [UIColor secondaryLabelColor];
    hint.numberOfLines = 0;
    [self.contentStack addArrangedSubview:hint];
}

- (void)buildErrorLabel {
    self.errorLabel = [UILabel new];
    self.errorLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    self.errorLabel.textColor = [UIColor systemRedColor];
    self.errorLabel.numberOfLines = 0;
    self.errorLabel.hidden = YES;
    [self.contentStack addArrangedSubview:self.errorLabel];
}

- (UIButton *)actionButtonWithTitle:(NSString *)title color:(UIColor *)color {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    button.backgroundColor = color;
    button.layer.cornerRadius = 14;
    button.layer.cornerCurve = kCACornerCurveContinuous;
    [button.heightAnchor constraintEqualToConstant:50].active = YES;
    return button;
}

- (void)buildActionButtons {
    NSString *saveTitle = (self.mode == YXAccountEditModeCreateLevel2) ? @"新增账号" : @"保存修改";
    self.saveButton = [self actionButtonWithTitle:saveTitle color:YXAccentColor()];
    [self.saveButton addTarget:self action:@selector(onSaveTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.contentStack addArrangedSubview:self.saveButton];

    if (self.mode == YXAccountEditModeEditLevel2) {
        self.deleteButton = [UIButton buttonWithType:UIButtonTypeSystem];
        self.deleteButton.translatesAutoresizingMaskIntoConstraints = NO;
        [self.deleteButton setTitle:@"移除该二级账号" forState:UIControlStateNormal];
        [self.deleteButton setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
        self.deleteButton.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
        self.deleteButton.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        self.deleteButton.layer.cornerRadius = 14;
        self.deleteButton.layer.cornerCurve = kCACornerCurveContinuous;
        [self.deleteButton.heightAnchor constraintEqualToConstant:50].active = YES;
        [self.deleteButton addTarget:self action:@selector(onDeleteTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.contentStack addArrangedSubview:self.deleteButton];
    }
}

- (void)refreshAvatarDisplay {
    UIImage *image = YXAvatarImageFromBase64(self.avatarBase64);
    if (image) {
        self.avatarImageView.image = image;
        self.avatarImageView.hidden = NO;
        self.avatarPlaceholder.hidden = YES;
    } else {
        self.avatarImageView.image = nil;
        self.avatarImageView.hidden = YES;
        self.avatarPlaceholder.hidden = NO;
    }
}

#pragma mark - 头像选择

- (void)onAvatarTapped {
    if (self.busy) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"设置头像"
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"从相册选择" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [weakSelf presentPhotoPicker];
    }]];
    if (self.avatarBase64.length > 0) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"恢复默认头像" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
            YXAccountEditViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            strongSelf.avatarBase64 = @"";
            [strongSelf refreshAvatarDisplay];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    if (self.popoverPresentationController) {
        self.popoverPresentationController.sourceView = self.avatarButton;
        self.popoverPresentationController.sourceRect = self.avatarButton.bounds;
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)presentPhotoPicker {
    if (![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypePhotoLibrary]) {
        [self showError:@"当前设备无法访问相册"];
        return;
    }
    UIImagePickerController *picker = [UIImagePickerController new];
    picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
    picker.allowsEditing = YES;
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey,id> *)info {
    UIImage *image = info[UIImagePickerControllerEditedImage] ?: info[UIImagePickerControllerOriginalImage];
    __weak typeof(self) weakSelf = self;
    [picker dismissViewControllerAnimated:YES completion:^{
        YXAccountEditViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        NSString *encoded = YXAvatarBase64FromImage(image);
        if (encoded.length == 0) {
            [strongSelf showError:@"头像处理失败，请换一张图片重试"];
            return;
        }
        strongSelf.avatarBase64 = encoded;
        [strongSelf refreshAvatarDisplay];
    }];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - 保存 / 移除

- (void)showError:(nullable NSString *)message {
    self.errorLabel.text = message ?: @"";
    self.errorLabel.hidden = (message.length == 0);
}

- (void)onSaveTapped {
    if (self.busy) return;
    [self.view endEditing:YES];
    [self showError:nil];
    NSString *username = [self.usernameField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
    NSString *usernameError = [YXUserAccountManager validationMessageForUsername:username];
    if (usernameError.length > 0) {
        [self showError:usernameError];
        return;
    }
    NSString *password = self.passwordField.text ?: @"";
    if (self.mode == YXAccountEditModeCreateLevel2 && password.length == 0) {
        [self showError:@"请输入密码"];
        return;
    }
    if (password.length > 0) {
        NSString *pwError = [YXUserAccountManager validationMessageForPassword:password];
        if (pwError.length > 0) {
            [self showError:pwError];
            return;
        }
    }
    self.busy = YES;
    self.saveButton.enabled = NO;
    self.deleteButton.enabled = NO;
    __weak typeof(self) weakSelf = self;
    YXUserAccountManager *manager = [YXUserAccountManager shared];
    void (^completion)(BOOL, NSString * _Nullable) = ^(BOOL success, NSString * _Nullable message) {
        YXAccountEditViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.busy = NO;
        strongSelf.saveButton.enabled = YES;
        strongSelf.deleteButton.enabled = YES;
        if (!success) {
            [strongSelf showError:message ?: @"保存失败，请稍后重试"];
            return;
        }
        NSString *toast = (strongSelf.mode == YXAccountEditModeCreateLevel2) ? @"已新增二级账号" : @"已保存";
        YXShowToast(strongSelf, toast);
        [strongSelf.navigationController popViewControllerAnimated:YES];
    };

    if (self.mode == YXAccountEditModeCreateLevel2) {
        [manager createLevel2AccountWithUsername:username
                                        password:password
                                    avatarBase64:self.avatarBase64
                                     permissions:[self.permissions copy]
                                      completion:completion];
    } else if (self.mode == YXAccountEditModeEditLevel2) {
        [manager updateLevel2AccountWithOriginalUsername:self.originalUsername ?: @""
                                             newUsername:username
                                             newPassword:password.length > 0 ? password : nil
                                            avatarBase64:self.avatarBase64
                                             permissions:[self.permissions copy]
                                              completion:completion];
    } else {
        [manager updateOwnUsername:username
                       newPassword:password.length > 0 ? password : nil
                      avatarBase64:self.avatarBase64
                        completion:completion];
    }
}

- (void)onDeleteTapped {
    if (self.busy) return;
    NSString *username = self.originalUsername ?: @"";
    if (username.length == 0) return;
    UIAlertController *confirm = [UIAlertController alertControllerWithTitle:@"移除二级账号"
                                                                     message:[NSString stringWithFormat:@"确定移除二级账号「%@」吗？移除后该账号将无法登录，已登录设备会自动下线。", username]
                                                              preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [confirm addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [confirm addAction:[UIAlertAction actionWithTitle:@"移除账号" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        YXAccountEditViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.busy = YES;
        strongSelf.saveButton.enabled = NO;
        strongSelf.deleteButton.enabled = NO;
        [[YXUserAccountManager shared] removeLevel2AccountWithUsername:username completion:^(BOOL success, NSString * _Nullable message) {
            YXAccountEditViewController *s = weakSelf;
            if (!s) return;
            s.busy = NO;
            s.saveButton.enabled = YES;
            s.deleteButton.enabled = YES;
            if (!success) {
                [s showError:message ?: @"移除账号失败"];
                return;
            }
            YXShowToast(s, @"已移除二级账号");
            [s.navigationController popViewControllerAnimated:YES];
        }];
    }]];
    [self presentViewController:confirm animated:YES completion:nil];
}

@end
