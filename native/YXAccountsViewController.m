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

@implementation YXAccountsViewController {
    NSArray<NSDictionary *> *_driveEntries;
    NSArray<NSDictionary *> *_videoEntries;
    NSArray<NSDictionary *> *_musicEntries;
    NSArray<NSArray<NSDictionary *> *> *_sections;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"账号";
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 78;
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"account"];
    [self rebuildEntries];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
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
    if (section == 0) return @"登录信息仅保存在本机钥匙串中，不会上传到任何服务器。未登录也能解析各平台的公开分享，登录后可拿到更高清晰度 / 更多配额。";
    if (section == 2) return @"登录网易云音乐 / QQ 音乐会员账号后，搜索里的 VIP 歌曲会优先用你的账号权限解析播放和下载；Cookie 只存本机钥匙串，不会上传。未登录时 VIP 歌曲仍会自动换源到酷我。酷狗、咪咕因官方要求客户端签名，网页 Cookie 无法解锁会员曲目，暂不支持。";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"account" forIndexPath:indexPath];
    NSDictionary *entry = [self entryAtIndexPath:indexPath];
    if (!entry) return cell;
    BOOL available = [entry[@"available"] boolValue];
    BOOL canLogin = [entry[@"canLogin"] boolValue];
    NSString *name = entry[@"name"];
    NSString *benefit = entry[@"benefit"];
    NSInteger flatIndex = (NSInteger)indexPath.section * 1000 + indexPath.row;

    NSString *storedNickname = available ? [self storedNicknameForEntry:entry] : nil;
    BOOL loggedIn = available && [self isLoggedInEntry:entry];

    NSString *tag = nil;
    UIColor *tagColor = nil;
    if (!available) { tag = @"即将支持"; tagColor = [UIColor systemOrangeColor]; }
    else if (loggedIn) { tag = storedNickname.length ? storedNickname : @"已登录"; tagColor = [UIColor systemGreenColor]; }

    NSMutableAttributedString *title = [[NSMutableAttributedString alloc] initWithString:name attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName: [UIColor labelColor],
    }];
    if (tag.length) {
        [title appendAttributedString:[[NSAttributedString alloc] initWithString:[@"  ·  " stringByAppendingString:tag] attributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightMedium],
            NSForegroundColorAttributeName: tagColor,
        }]];
    }
    cell.textLabel.attributedText = title;
    cell.textLabel.numberOfLines = 2;
    cell.textLabel.textColor = available ? [UIColor labelColor] : [UIColor secondaryLabelColor];
    cell.detailTextLabel.text = benefit;
    cell.detailTextLabel.numberOfLines = 3;
    cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    if (available && canLogin) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        [button setTitle:(loggedIn ? @"退出" : @"登录") forState:UIControlStateNormal];
        UIColor *tint = loggedIn ? [UIColor systemRedColor] : (entry[@"tint"] ?: YXAccentColor());
        [button setTitleColor:tint forState:UIControlStateNormal];
        button.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        button.backgroundColor = [tint colorWithAlphaComponent:0.12];
        button.contentEdgeInsets = UIEdgeInsetsMake(8, 16, 8, 16);
        button.layer.cornerRadius = 16;
        button.tag = flatIndex;
        [button addTarget:self action:(loggedIn ? @selector(onLogout:) : @selector(onLogin:)) forControlEvents:UIControlEventTouchUpInside];
        [button sizeToFit];
        cell.accessoryView = button;
    } else if (available) {
        UIImageView *check = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle.fill"]];
        check.tintColor = [UIColor systemGreenColor];
        [check sizeToFit];
        cell.accessoryView = check;
    } else {
        cell.accessoryView = nil;
    }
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
