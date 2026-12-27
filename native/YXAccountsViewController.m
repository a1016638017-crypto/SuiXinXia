//
//  YXAccountsViewController.m
//  随心下 —— 账号页（网盘 / 视频平台 / 音乐平台会员账号）
//

#import "YXAccountsViewController.h"
#import "YXWebLoginViewController.h"
#import "YXAccountLoginUI.h"
#import "YXAccountStore.h"
#import "YXMusicAccount.h"
#import "YXModels.h"
#import "YXUI.h"

@interface YXAccountCell : UITableViewCell
@property (nonatomic, strong) UIView *iconBox;
@property (nonatomic, strong) UIImageView *logoView;
@property (nonatomic, strong) UILabel *iconLabel;
@property (nonatomic, strong) UIView *statusDot;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) UIButton *actionButton;
@property (nonatomic, strong) UIImageView *checkView;
- (void)configureWithName:(NSString *)name
                  benefit:(NSString *)benefit
                  logoKey:(NSString *)logoKey
                available:(BOOL)available
                 loggedIn:(BOOL)loggedIn
                 nickname:(NSString *)nickname
                 canLogin:(BOOL)canLogin
                     tint:(UIColor *)tint;
@end

@implementation YXAccountCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        self.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];

        self.iconBox = [UIView new];
        self.iconBox.translatesAutoresizingMaskIntoConstraints = NO;
        self.iconBox.layer.cornerRadius = 10;
        self.iconBox.layer.cornerCurve = kCACornerCurveContinuous;
        [self.contentView addSubview:self.iconBox];

        self.logoView = [UIImageView new];
        self.logoView.translatesAutoresizingMaskIntoConstraints = NO;
        self.logoView.contentMode = UIViewContentModeScaleAspectFill;
        self.logoView.clipsToBounds = YES;
        self.logoView.layer.cornerRadius = 10;
        self.logoView.layer.cornerCurve = kCACornerCurveContinuous;
        [self.iconBox addSubview:self.logoView];

        self.iconLabel = [UILabel new];
        self.iconLabel.translatesAutoresizingMaskIntoConstraints = NO;
        self.iconLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        self.iconLabel.textAlignment = NSTextAlignmentCenter;
        [self.iconBox addSubview:self.iconLabel];

        self.statusDot = [UIView new];
        self.statusDot.translatesAutoresizingMaskIntoConstraints = NO;
        self.statusDot.backgroundColor = [UIColor systemGreenColor];
        self.statusDot.layer.cornerRadius = 5;
        self.statusDot.layer.borderWidth = 2;
        self.statusDot.layer.borderColor = [UIColor secondarySystemGroupedBackgroundColor].CGColor;
        [self.contentView addSubview:self.statusDot];

        self.titleLabel = [UILabel new];
        self.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        self.titleLabel.textColor = [UIColor labelColor];
        self.titleLabel.numberOfLines = 1;

        self.detailLabel = [UILabel new];
        self.detailLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
        self.detailLabel.textColor = [UIColor secondaryLabelColor];
        self.detailLabel.numberOfLines = 3;

        UIStackView *textStack = [UIStackView new];
        textStack.translatesAutoresizingMaskIntoConstraints = NO;
        textStack.axis = UILayoutConstraintAxisVertical;
        textStack.spacing = 3;
        [textStack addArrangedSubview:self.titleLabel];
        [textStack addArrangedSubview:self.detailLabel];

        self.actionButton = [UIButton buttonWithType:UIButtonTypeSystem];
        self.actionButton.translatesAutoresizingMaskIntoConstraints = NO;
        self.actionButton.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        self.actionButton.contentEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 14);
        self.actionButton.layer.cornerRadius = 17;
        self.actionButton.layer.cornerCurve = kCACornerCurveContinuous;
        [self.actionButton setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [self.actionButton setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

        self.checkView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle.fill"]];
        self.checkView.translatesAutoresizingMaskIntoConstraints = NO;
        self.checkView.tintColor = [UIColor systemGreenColor];
        self.checkView.contentMode = UIViewContentModeScaleAspectFit;
        [self.checkView.widthAnchor constraintEqualToConstant:22].active = YES;
        [self.checkView.heightAnchor constraintEqualToConstant:22].active = YES;

        UIStackView *row = [UIStackView new];
        row.translatesAutoresizingMaskIntoConstraints = NO;
        row.axis = UILayoutConstraintAxisHorizontal;
        row.alignment = UIStackViewAlignmentCenter;
        row.spacing = 12;
        [row addArrangedSubview:self.iconBox];
        [row addArrangedSubview:textStack];
        [row addArrangedSubview:self.actionButton];
        [row addArrangedSubview:self.checkView];
        [self.contentView addSubview:row];
        // 在线绿点必须盖在平台 Logo 之上，否则会被后添加的 row/iconBox 挡住
        [self.contentView bringSubviewToFront:self.statusDot];
        self.statusDot.layer.zPosition = 10;
        [textStack setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

        [NSLayoutConstraint activateConstraints:@[
            [self.iconBox.widthAnchor constraintEqualToConstant:40],
            [self.iconBox.heightAnchor constraintEqualToConstant:40],
            [self.logoView.topAnchor constraintEqualToAnchor:self.iconBox.topAnchor],
            [self.logoView.bottomAnchor constraintEqualToAnchor:self.iconBox.bottomAnchor],
            [self.logoView.leadingAnchor constraintEqualToAnchor:self.iconBox.leadingAnchor],
            [self.logoView.trailingAnchor constraintEqualToAnchor:self.iconBox.trailingAnchor],
            [self.iconLabel.centerXAnchor constraintEqualToAnchor:self.iconBox.centerXAnchor],
            [self.iconLabel.centerYAnchor constraintEqualToAnchor:self.iconBox.centerYAnchor],
            [self.statusDot.widthAnchor constraintEqualToConstant:10],
            [self.statusDot.heightAnchor constraintEqualToConstant:10],
            [self.statusDot.trailingAnchor constraintEqualToAnchor:self.iconBox.trailingAnchor constant:3],
            [self.statusDot.bottomAnchor constraintEqualToAnchor:self.iconBox.bottomAnchor constant:3],

            [row.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:12],
            [row.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-12],
            [row.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
            [row.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
            [self.actionButton.heightAnchor constraintEqualToConstant:34],
            [self.actionButton.widthAnchor constraintGreaterThanOrEqualToConstant:64],
        ]];
    }
    return self;
}

- (void)configureWithName:(NSString *)name
                  benefit:(NSString *)benefit
                  logoKey:(NSString *)logoKey
                available:(BOOL)available
                 loggedIn:(BOOL)loggedIn
                 nickname:(NSString *)nickname
                 canLogin:(BOOL)canLogin
                     tint:(UIColor *)tint {
    UIColor *brand = tint ?: YXAccentColor();
    // 平台 Logo 仅用于标识对应平台、说明兼容性，不代表官方或合作关系；找不到图标时退回中性首字标识
    NSString *logoPath = logoKey.length ? [[NSBundle mainBundle] pathForResource:logoKey ofType:@"png" inDirectory:@"PlatformLogos"] : nil;
    UIImage *platformLogo = logoPath ? [UIImage imageWithContentsOfFile:logoPath] : nil;
    if (platformLogo) {
        self.logoView.image = platformLogo;
        self.logoView.hidden = NO;
        self.iconLabel.hidden = YES;
        self.iconBox.backgroundColor = [UIColor clearColor];
        self.iconBox.layer.borderWidth = 0.5;
        self.iconBox.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.25].CGColor;
    } else {
        self.logoView.image = nil;
        self.logoView.hidden = YES;
        self.iconLabel.hidden = NO;
        self.iconBox.backgroundColor = available ? [brand colorWithAlphaComponent:0.14] : [UIColor tertiarySystemFillColor];
        self.iconBox.layer.borderWidth = 0.0;
        self.iconBox.layer.borderColor = nil;
        self.iconLabel.text = name.length ? [name substringToIndex:1] : @"?";
        self.iconLabel.textColor = available ? brand : [UIColor secondaryLabelColor];
    }
    self.titleLabel.text = name;
    self.titleLabel.textColor = available ? [UIColor labelColor] : [UIColor secondaryLabelColor];

    if (!available) {
        self.detailLabel.text = benefit.length ? benefit : @"即将支持";
    } else if (loggedIn) {
        NSString *who = nickname.length ? nickname : @"已登录";
        self.detailLabel.text = benefit.length ? [NSString stringWithFormat:@"已登录：%@\n%@", who, benefit] : [NSString stringWithFormat:@"已登录：%@", who];
    } else {
        self.detailLabel.text = benefit;
    }
    self.statusDot.hidden = !loggedIn;

    BOOL showButton = available && canLogin;
    self.actionButton.hidden = !showButton;
    self.checkView.hidden = !(available && !canLogin);
    if (showButton) {
        [self.actionButton setTitle:(loggedIn ? @"退出" : @"登录") forState:UIControlStateNormal];
        UIColor *tone = loggedIn ? [UIColor systemRedColor] : YXAccentColor();
        [self.actionButton setTitleColor:tone forState:UIControlStateNormal];
        self.actionButton.backgroundColor = [tone colorWithAlphaComponent:0.12];
    }
}

@end

@implementation YXAccountsViewController {
    NSArray<NSDictionary *> *_driveEntries;
    NSArray<NSDictionary *> *_videoEntries;
    NSArray<NSDictionary *> *_musicEntries;
    NSArray<NSArray<NSDictionary *> *> *_sections;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"账号";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.navigationController.navigationBar.prefersLargeTitles = YES;
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 78;
    [self.tableView registerClass:[YXAccountCell class] forCellReuseIdentifier:@"account"];
    [self rebuildEntries];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.navigationController.navigationBar.prefersLargeTitles = YES;
    [self rebuildEntries];
    [self.tableView reloadData];
}

#pragma mark - 条目

- (void)rebuildEntries {
    NSMutableArray<NSDictionary *> *drives = [NSMutableArray array];
    for (NSNumber *num in YXSharePlatformAll()) {
        YXSharePlatform p = (YXSharePlatform)num.integerValue;
        BOOL available = YXSharePlatformAvailable(p);
        BOOL passwordLogin = YXSharePlatformUsesPasswordLogin(p);
        BOOL canLogin = (YXSharePlatformLoginURL(p) != nil) || passwordLogin;
        [drives addObject:@{
            @"isVideo": @NO, @"isMusic": @NO, @"platform": @(p),
            @"name": YXSharePlatformName(p), @"benefit": YXSharePlatformLoginBenefit(p),
            @"logo": YXSharePlatformKey(p) ?: @"",
            @"available": @(available), @"canLogin": @(canLogin),
            @"manualOnly": @NO, @"passwordLogin": @(passwordLogin),
            @"tint": YXSharePlatformTint(p),
        }];
    }
    NSArray<NSDictionary *> *sortedDrives = [drives sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        BOOL av = [a[@"available"] boolValue], bv = [b[@"available"] boolValue];
        if (av == bv) return NSOrderedSame;
        return av ? NSOrderedAscending : NSOrderedDescending;
    }];

    NSMutableArray<NSDictionary *> *videos = [NSMutableArray array];
    for (NSNumber *num in YXVideoPlatformAll()) {
        YXVideoPlatform p = (YXVideoPlatform)num.integerValue;
        if (p == YXVideoPlatformYtdlp) continue;
        BOOL canLogin = YXVideoPlatformNeedsLogin(p);
        BOOL manualOnly = YXVideoPlatformManualCookieOnly(p);
        [videos addObject:@{
            @"isVideo": @YES, @"isMusic": @NO, @"platform": @(p),
            @"name": YXVideoPlatformName(p), @"benefit": YXVideoPlatformLoginBenefit(p),
            @"logo": YXVideoPlatformKey(p) ?: @"",
            @"available": @YES, @"canLogin": @(canLogin),
            @"manualOnly": @(manualOnly), @"passwordLogin": @NO,
            @"tint": YXVideoPlatformTint(p),
        }];
    }
    NSArray<NSDictionary *> *sortedVideos = [videos sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSInteger aAvailable = [a[@"available"] boolValue] ? 0 : 1;
        NSInteger bAvailable = [b[@"available"] boolValue] ? 0 : 1;
        if (aAvailable != bAvailable) return aAvailable < bAvailable ? NSOrderedAscending : NSOrderedDescending;
        NSInteger aCan = [a[@"canLogin"] boolValue] ? 1 : 0;
        NSInteger bCan = [b[@"canLogin"] boolValue] ? 1 : 0;
        if (aCan != bCan) return aCan < bCan ? NSOrderedAscending : NSOrderedDescending;
        return NSOrderedSame;
    }];

    NSMutableArray<NSDictionary *> *musics = [NSMutableArray array];
    for (NSDictionary *cfg in YXMusicAccountPlatforms()) {
        NSString *hex = cfg[@"tint"] ?: @"";
        unsigned int rgb = 0;
        [[NSScanner scannerWithString:hex] scanHexInt:&rgb];
        UIColor *tint = hex.length ? [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0 green:((rgb >> 8) & 0xFF) / 255.0 blue:(rgb & 0xFF) / 255.0 alpha:1.0] : YXAccentColor();
        [musics addObject:@{
            @"isVideo": @NO, @"isMusic": @YES, @"source": cfg[@"id"] ?: @"",
            @"name": cfg[@"name"] ?: @"音乐平台", @"benefit": cfg[@"benefit"] ?: @"",
            @"logo": cfg[@"id"] ?: @"",
            @"available": @YES, @"canLogin": @YES,
            @"manualOnly": @NO, @"passwordLogin": @NO,
            @"tint": tint,
        }];
    }

    _driveEntries = sortedDrives;
    _videoEntries = sortedVideos;
    _musicEntries = musics;
    _sections = @[sortedDrives, sortedVideos, musics];
}

- (NSDictionary *)entryAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section < 0 || indexPath.section >= (NSInteger)_sections.count) return nil;
    NSArray *arr = _sections[(NSUInteger)indexPath.section];
    if (indexPath.row < 0 || indexPath.row >= (NSInteger)arr.count) return nil;
    return arr[(NSUInteger)indexPath.row];
}

- (NSString *)storageKeyForEntry:(NSDictionary *)entry {
    if ([entry[@"isMusic"] boolValue]) return YXMusicAccountStorageKey(entry[@"source"]);
    return YXAccountStorageKey([entry[@"isVideo"] boolValue], [entry[@"platform"] integerValue]);
}

- (NSString *)storedNicknameForEntry:(NSDictionary *)entry {
    if ([entry[@"isMusic"] boolValue]) {
        return YXMusicAccountCookie(entry[@"source"]).length ? YXMusicAccountNickname(entry[@"source"]) : @"";
    }
    YXAccount *a = [[YXAccountStore shared] accountForKey:[self storageKeyForEntry:entry]];
    return a ? (a.nickname ?: @"") : nil;
}

- (BOOL)isLoggedInEntry:(NSDictionary *)entry {
    if ([entry[@"isMusic"] boolValue]) return YXMusicAccountCookie(entry[@"source"]).length > 0;
    return [[YXAccountStore shared] accountForKey:[self storageKeyForEntry:entry]] != nil;
}

#pragma mark - 表格

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return (NSInteger)_sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section < 0 || section >= (NSInteger)_sections.count) return 0;
    return (NSInteger)_sections[(NSUInteger)section].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"网盘";
    if (section == 1) return @"视频平台";
    return @"音乐平台（会员账号）";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    NSString *logoNote = @"页面中的平台名称与图标仅用于标识对应平台、说明兼容性，不代表官方授权、合作或隶属关系；相关商标与 Logo 归各平台权利人所有。";
    if (section == 0) return [NSString stringWithFormat:@"登录信息只保存在本机钥匙串，不会上传。未登录也能解析公开分享，登录后可获得更高清晰度与更多配额。%@", logoNote];
    if (section == 1) return logoNote;
    if (section == 2) return [NSString stringWithFormat:@"登录网易云或 QQ 音乐会员账号后，VIP 歌曲优先用你的账号权限播放与下载；Cookie 只存本机钥匙串。未登录时仍会自动换源。%@", logoNote];
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    YXAccountCell *cell = [tableView dequeueReusableCellWithIdentifier:@"account" forIndexPath:indexPath];
    NSDictionary *entry = [self entryAtIndexPath:indexPath];
    if (!entry) return cell;
    BOOL available = [entry[@"available"] boolValue];
    BOOL canLogin = [entry[@"canLogin"] boolValue];
    NSString *storedNickname = available ? [self storedNicknameForEntry:entry] : nil;
    BOOL loggedIn = available && [self isLoggedInEntry:entry];
    [cell configureWithName:(entry[@"name"] ?: @"")
                    benefit:(entry[@"benefit"] ?: @"")
                    logoKey:(entry[@"logo"] ?: @"")
                  available:available
                   loggedIn:loggedIn
                   nickname:storedNickname
                   canLogin:canLogin
                       tint:(entry[@"tint"] ?: YXAccentColor())];

    NSInteger flatIndex = (NSInteger)indexPath.section * 1000 + indexPath.row;
    cell.actionButton.tag = flatIndex;
    [cell.actionButton removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
    [cell.actionButton addTarget:self action:(loggedIn ? @selector(onLogout:) : @selector(onLogin:)) forControlEvents:UIControlEventTouchUpInside];
    return cell;
}

#pragma mark - 登录 / 退出

- (void)refreshList {
    [self rebuildEntries];
    [self.tableView reloadData];
}

- (void)onLogin:(UIButton *)sender {
    NSInteger section = sender.tag / 1000;
    NSInteger row = sender.tag % 1000;
    if (section < 0 || section >= (NSInteger)_sections.count) return;
    NSArray *arr = _sections[(NSUInteger)section];
    if (row < 0 || row >= (NSInteger)arr.count) return;
    NSDictionary *entry = arr[(NSUInteger)row];
    __weak typeof(self) weakSelf = self;
    if ([entry[@"isMusic"] boolValue]) {
        YXWebLoginViewController *vc = [[YXWebLoginViewController alloc] initWithMusicSource:entry[@"source"] ?: @""];
        vc.onLoggedIn = ^{ [weakSelf refreshList]; };
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }
    BOOL isVideo = [entry[@"isVideo"] boolValue];
    NSInteger platform = [entry[@"platform"] integerValue];
    if ([entry[@"passwordLogin"] boolValue]) {
        YXPresentPasswordLogin(self, isVideo, platform, ^{ [weakSelf refreshList]; });
    } else if ([entry[@"manualOnly"] boolValue]) {
        YXPresentManualCookieLogin(self, isVideo, platform, ^{ [weakSelf refreshList]; });
    } else {
        YXWebLoginViewController *vc = [[YXWebLoginViewController alloc] initWithIsVideo:isVideo platform:platform];
        vc.onLoggedIn = ^{ [weakSelf refreshList]; };
        [self.navigationController pushViewController:vc animated:YES];
    }
}

- (void)onLogout:(UIButton *)sender {
    NSInteger section = sender.tag / 1000;
    NSInteger row = sender.tag % 1000;
    if (section < 0 || section >= (NSInteger)_sections.count) return;
    NSArray *arr = _sections[(NSUInteger)section];
    if (row < 0 || row >= (NSInteger)arr.count) return;
    NSDictionary *entry = arr[(NSUInteger)row];
    if ([entry[@"isMusic"] boolValue]) {
        YXMusicAccountLogout(entry[@"source"] ?: @"");
    } else {
        [[YXAccountStore shared] removeKey:[self storageKeyForEntry:entry]];
    }
    [self refreshList];
}

@end
