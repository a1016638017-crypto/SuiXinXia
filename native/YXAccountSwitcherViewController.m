//
//  YXAccountSwitcherViewController.m
//  随心下 —— 已保存账号切换与添加账号页面
//

#import "YXAccountSwitcherViewController.h"
#import "YXUserAccountManager.h"
#import "YXAccountLoginViewController.h"
#import "YXAccountAvatar.h"
#import "YXUI.h"

static NSString *const kYXSavedAccountCellID = @"YXSavedAccountCell";

@interface YXSavedAccountCell : UITableViewCell
@property (nonatomic, strong) UIView *avatarContainer;
@property (nonatomic, strong) UIImageView *avatarView;
@property (nonatomic, strong) UIImageView *placeholderIcon;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) UIImageView *accessoryIcon;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
- (void)configureWithSummary:(NSDictionary<NSString *, id> *)summary busy:(BOOL)busy;
@end

@implementation YXSavedAccountCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(nullable NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.selectionStyle = UITableViewCellSelectionStyleDefault;
        self.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];

        _avatarContainer = [UIView new];
        _avatarContainer.translatesAutoresizingMaskIntoConstraints = NO;
        _avatarContainer.backgroundColor = [UIColor systemGray3Color];
        _avatarContainer.layer.cornerRadius = 24;
        _avatarContainer.layer.cornerCurve = kCACornerCurveContinuous;
        _avatarContainer.clipsToBounds = YES;
        [self.contentView addSubview:_avatarContainer];

        _avatarView = [UIImageView new];
        _avatarView.translatesAutoresizingMaskIntoConstraints = NO;
        _avatarView.contentMode = UIViewContentModeScaleAspectFill;
        _avatarView.clipsToBounds = YES;
        [_avatarContainer addSubview:_avatarView];

        _placeholderIcon = [UIImageView new];
        _placeholderIcon.translatesAutoresizingMaskIntoConstraints = NO;
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:21 weight:UIImageSymbolWeightMedium];
        _placeholderIcon.image = [UIImage systemImageNamed:@"person.fill" withConfiguration:cfg];
        _placeholderIcon.tintColor = [UIColor whiteColor];
        _placeholderIcon.contentMode = UIViewContentModeScaleAspectFit;
        [_avatarContainer addSubview:_placeholderIcon];

        _nameLabel = [UILabel new];
        _nameLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _nameLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        _nameLabel.textColor = [UIColor labelColor];
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_nameLabel];

        _detailLabel = [UILabel new];
        _detailLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _detailLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
        _detailLabel.textColor = [UIColor secondaryLabelColor];
        _detailLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_detailLabel];

        _accessoryIcon = [UIImageView new];
        _accessoryIcon.translatesAutoresizingMaskIntoConstraints = NO;
        _accessoryIcon.contentMode = UIViewContentModeScaleAspectFit;
        [self.contentView addSubview:_accessoryIcon];

        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        _spinner.translatesAutoresizingMaskIntoConstraints = NO;
        _spinner.hidesWhenStopped = YES;
        [self.contentView addSubview:_spinner];

        [NSLayoutConstraint activateConstraints:@[
            [_avatarContainer.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
            [_avatarContainer.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [_avatarContainer.widthAnchor constraintEqualToConstant:48],
            [_avatarContainer.heightAnchor constraintEqualToConstant:48],

            [_avatarView.topAnchor constraintEqualToAnchor:_avatarContainer.topAnchor],
            [_avatarView.leadingAnchor constraintEqualToAnchor:_avatarContainer.leadingAnchor],
            [_avatarView.trailingAnchor constraintEqualToAnchor:_avatarContainer.trailingAnchor],
            [_avatarView.bottomAnchor constraintEqualToAnchor:_avatarContainer.bottomAnchor],

            [_placeholderIcon.centerXAnchor constraintEqualToAnchor:_avatarContainer.centerXAnchor],
            [_placeholderIcon.centerYAnchor constraintEqualToAnchor:_avatarContainer.centerYAnchor],
            [_placeholderIcon.widthAnchor constraintEqualToConstant:24],
            [_placeholderIcon.heightAnchor constraintEqualToConstant:24],

            [_nameLabel.leadingAnchor constraintEqualToAnchor:_avatarContainer.trailingAnchor constant:12],
            [_nameLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:13],
            [_nameLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_accessoryIcon.leadingAnchor constant:-10],

            [_detailLabel.leadingAnchor constraintEqualToAnchor:_nameLabel.leadingAnchor],
            [_detailLabel.topAnchor constraintEqualToAnchor:_nameLabel.bottomAnchor constant:4],
            [_detailLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_accessoryIcon.leadingAnchor constant:-10],

            [_accessoryIcon.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
            [_accessoryIcon.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [_accessoryIcon.widthAnchor constraintEqualToConstant:22],
            [_accessoryIcon.heightAnchor constraintEqualToConstant:22],

            [_spinner.centerXAnchor constraintEqualToAnchor:_accessoryIcon.centerXAnchor],
            [_spinner.centerYAnchor constraintEqualToAnchor:_accessoryIcon.centerYAnchor],
        ]];
    }
    return self;
}

- (void)configureWithSummary:(NSDictionary<NSString *, id> *)summary busy:(BOOL)busy {
    NSString *username = summary[@"username"] ?: @"";
    NSString *displayName = summary[@"display_name"] ?: username;
    BOOL isCurrent = [summary[@"is_current"] boolValue];
    NSInteger level = [summary[@"permission_level"] integerValue];
    NSString *levelText = (level == 1 ? @"一级权限" : (level == 2 ? @"二级权限" : @"三级权限"));
    self.nameLabel.text = displayName.length > 0 ? displayName : username;
    self.detailLabel.text = [NSString stringWithFormat:@"@%@ · %@", username, levelText];

    UIImage *photo = YXAvatarImageFromBase64(summary[@"avatar"]);
    self.avatarView.image = photo;
    self.avatarView.hidden = (photo == nil);
    self.placeholderIcon.hidden = (photo != nil);
    self.avatarContainer.backgroundColor = (photo ? [UIColor systemGray3Color] : (isCurrent ? YXAccentColor() : [UIColor systemGray3Color]));

    if (busy) {
        self.accessoryIcon.hidden = YES;
        [self.spinner startAnimating];
    } else {
        [self.spinner stopAnimating];
        self.accessoryIcon.hidden = NO;
        if (isCurrent) {
            UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightSemibold];
            self.accessoryIcon.image = [UIImage systemImageNamed:@"checkmark.circle.fill" withConfiguration:cfg];
            self.accessoryIcon.tintColor = YXAccentColor();
        } else {
            UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold];
            self.accessoryIcon.image = [UIImage systemImageNamed:@"chevron.right" withConfiguration:cfg];
            self.accessoryIcon.tintColor = [UIColor tertiaryLabelColor];
        }
    }
    self.selectionStyle = isCurrent ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
}

@end

@interface YXAccountSwitcherViewController ()
@property (nonatomic, copy) NSArray<NSDictionary<NSString *, id> *> *accounts;
@property (nonatomic, assign) BOOL switching;
@property (nonatomic, copy, nullable) NSString *busyUsername;
@end

@implementation YXAccountSwitcherViewController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"切换账号";
    self.tableView.rowHeight = 74;
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    [self.tableView registerClass:[YXSavedAccountCell class] forCellReuseIdentifier:kYXSavedAccountCellID];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onAccountChanged:)
                                                 name:YXUserAccountDidChangeNotification
                                               object:nil];
    [self reloadAccounts];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (!self.switching) [self reloadAccounts];
}

- (void)reloadAccounts {
    self.accounts = [[YXUserAccountManager shared] savedAccountSummaries];
    [self.tableView reloadData];
}

- (void)onAccountChanged:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.isViewLoaded) return;
        if (self.switching) return;
        [self reloadAccounts];
    });
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return (NSInteger)self.accounts.count;
    return 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"本机已保存的账号";
    return nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"本机最多保存 2 个账号；左滑可移除非当前账号。切换前会向云端校验登录状态，若账号已在其他设备登录或凭证失效，需要重新输入密码登录。";
    if (section == 1) return @"添加账号后会立即登录并切换到新账号，原账号仍保留在本机列表中。同一账号仅限一台设备在线；退出登录会清除本机全部账号凭证。";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        NSDictionary<NSString *, id> *summary = self.accounts[(NSUInteger)indexPath.row];
        YXSavedAccountCell *cell = [tableView dequeueReusableCellWithIdentifier:kYXSavedAccountCellID forIndexPath:indexPath];
        NSString *username = summary[@"username"] ?: @"";
        BOOL busy = (self.busyUsername.length > 0 && [self.busyUsername isEqualToString:username]);
        [cell configureWithSummary:summary busy:busy];
        return cell;
    }
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"addCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"addCell"];
        cell.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    }
    BOOL full = (self.accounts.count >= [YXUserAccountManager maximumSavedAccountCount]);
    cell.textLabel.text = (full ? @"添加账号（已达上限 2 个）" : @"添加账号");
    cell.textLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
    cell.textLabel.textColor = (full ? [UIColor tertiaryLabelColor] : YXAccentColor());
    cell.imageView.image = [UIImage systemImageNamed:@"plus.circle.fill"];
    cell.imageView.tintColor = (full ? [UIColor tertiaryLabelColor] : YXAccentColor());
    cell.selectionStyle = (self.switching ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault);
    return cell;
}

#pragma mark - UITableViewDelegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.switching) return;
    if (indexPath.section == 1) {
        [self onAddAccountTapped];
        return;
    }
    NSDictionary<NSString *, id> *summary = self.accounts[(NSUInteger)indexPath.row];
    if ([summary[@"is_current"] boolValue]) return;
    [self confirmSwitchToSummary:summary];
}

- (nullable UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section != 0 || self.switching) return nil;
    NSDictionary<NSString *, id> *summary = self.accounts[(NSUInteger)indexPath.row];
    if ([summary[@"is_current"] boolValue]) return nil;
    NSString *username = summary[@"username"] ?: @"";
    __weak typeof(self) weakSelf = self;
    UIContextualAction *remove = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                                         title:@"移除"
                                                                       handler:^(UIContextualAction * _Nonnull action, __kindof UIView * _Nonnull sourceView, void (^ _Nonnull completionHandler)(BOOL)) {
        completionHandler(YES);
        [weakSelf confirmRemoveSavedUsername:username];
    }];
    UISwipeActionsConfiguration *cfg = [UISwipeActionsConfiguration configurationWithActions:@[remove]];
    cfg.performsFirstActionWithFullSwipe = NO;
    return cfg;
}

#pragma mark - 操作

- (void)confirmSwitchToSummary:(NSDictionary<NSString *, id> *)summary {
    NSString *username = summary[@"username"] ?: @"";
    NSString *displayName = summary[@"display_name"] ?: username;
    NSString *title = [NSString stringWithFormat:@"切换到「%@」？", displayName.length > 0 ? displayName : username];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:@"切换前会向云端校验该账号的登录状态，通过后立即切换；云公告等管理权限将按新账号生效。\n若该账号已在其他设备登录，需要重新输入密码。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"切换" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [weakSelf performSwitchToUsername:username];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)performSwitchToUsername:(NSString *)username {
    if (self.switching) return;
    self.switching = YES;
    self.busyUsername = username;
    [self.tableView reloadData];
    __weak typeof(self) weakSelf = self;
    [[YXUserAccountManager shared] switchToSavedAccountWithUsername:username completion:^(BOOL success, NSString * _Nullable message) {
        YXAccountSwitcherViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.switching = NO;
        strongSelf.busyUsername = nil;
        [strongSelf reloadAccounts];
        if (success) {
            YXShowToast(strongSelf, @"已切换账号");
        } else {
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"无法切换账号"
                                                                           message:message ?: @"请稍后重试"
                                                                    preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
            [strongSelf presentViewController:alert animated:YES completion:nil];
        }
    }];
}

- (void)onAddAccountTapped {
    NSUInteger maxCount = [YXUserAccountManager maximumSavedAccountCount];
    if (self.accounts.count >= maxCount) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"已达账号上限"
                                                                       message:[NSString stringWithFormat:@"本机最多保存 %lu 个账号。请先左滑移除一个非当前账号；当前账号如需更换请使用「退出登录」。", (unsigned long)maxCount]
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    YXAccountLoginViewController *login = [YXAccountLoginViewController new];
    login.forcesLoginForm = YES;
    login.popsOnLoginSuccess = YES;
    login.loginPageTitle = @"添加账号";
    __weak typeof(self) weakSelf = self;
    login.onLoginSuccess = ^{
        YXAccountSwitcherViewController *strongSelf = weakSelf;
        if (strongSelf) {
            [strongSelf reloadAccounts];
            YXShowToast(strongSelf, @"账号已添加并切换");
        }
    };
    [self.navigationController pushViewController:login animated:YES];
}

- (void)confirmRemoveSavedUsername:(NSString *)username {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"移除已保存账号「%@」？", username]
                                                                   message:@"移除后本机不再保存该账号的用户名、头像与登录凭证，下次使用需要重新输入用户名和密码。当前登录账号不受影响。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"移除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        [[YXUserAccountManager shared] removeSavedAccountWithUsername:username completion:^(BOOL success, NSString * _Nullable message) {
            YXAccountSwitcherViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            [strongSelf reloadAccounts];
            if (success) YXShowToast(strongSelf, @"已移除保存的账号");
            else {
                UIAlertController *err = [UIAlertController alertControllerWithTitle:@"无法移除账号"
                                                                             message:message ?: @"请稍后重试"
                                                                      preferredStyle:UIAlertControllerStyleAlert];
                [err addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
                [strongSelf presentViewController:err animated:YES completion:nil];
            }
        }];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
