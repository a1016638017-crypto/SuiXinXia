//
//  YXSettingsViewController.m
//  随心下 —— 设置页
//

#import "YXSettingsViewController.h"
#import "YXDownloadManager.h"
#import "YXPhotoSaver.h"
#import "YXAdManager.h"
#import "YXUI.h"
#import "YXSupportViewController.h"
#import "YXLicensesViewController.h"
#import "YXPrivacyViewController.h"
#import "YXUpdateChecker.h"
#import "YXAnnouncements.h"
#import "YXUserAccountManager.h"
#import "YXAccountLoginViewController.h"
#import "YXAccountManagementViewController.h"
#import "YXAccountAvatar.h"

static NSString *const kYXKeyThreads = @"defaultThreads";

#pragma mark - 个人信息单元格

@interface YXAccountProfileCell : UITableViewCell
@property (nonatomic, strong) UIView *avatarContainer;
@property (nonatomic, strong) UIImageView *avatarIcon;
@property (nonatomic, strong) UIImageView *avatarPhoto;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@end

@implementation YXAccountProfileCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(nullable NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.selectionStyle = UITableViewCellSelectionStyleDefault;
        self.accessoryType = UITableViewCellAccessoryDisclosureIndicator;

        self.avatarContainer = [UIView new];
        self.avatarContainer.translatesAutoresizingMaskIntoConstraints = NO;
        self.avatarContainer.layer.cornerRadius = 22;
        self.avatarContainer.layer.cornerCurve = kCACornerCurveContinuous;
        self.avatarContainer.clipsToBounds = YES;
        [self.contentView addSubview:self.avatarContainer];

        self.avatarIcon = [UIImageView new];
        self.avatarIcon.translatesAutoresizingMaskIntoConstraints = NO;
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:21 weight:UIImageSymbolWeightMedium];
        self.avatarIcon.image = [UIImage systemImageNamed:@"person.fill" withConfiguration:cfg];
        self.avatarIcon.tintColor = [UIColor whiteColor];
        self.avatarIcon.contentMode = UIViewContentModeScaleAspectFit;
        [self.avatarContainer addSubview:self.avatarIcon];

        self.avatarPhoto = [UIImageView new];
        self.avatarPhoto.translatesAutoresizingMaskIntoConstraints = NO;
        self.avatarPhoto.contentMode = UIViewContentModeScaleAspectFill;
        self.avatarPhoto.clipsToBounds = YES;
        self.avatarPhoto.layer.cornerRadius = 22;
        self.avatarPhoto.layer.cornerCurve = kCACornerCurveContinuous;
        self.avatarPhoto.hidden = YES;
        [self.contentView addSubview:self.avatarPhoto];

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
            [self.avatarContainer.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
            [self.avatarContainer.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [self.avatarContainer.widthAnchor constraintEqualToConstant:44],
            [self.avatarContainer.heightAnchor constraintEqualToConstant:44],

            [self.avatarIcon.centerXAnchor constraintEqualToAnchor:self.avatarContainer.centerXAnchor],
            [self.avatarIcon.centerYAnchor constraintEqualToAnchor:self.avatarContainer.centerYAnchor],
            [self.avatarIcon.widthAnchor constraintEqualToConstant:26],
            [self.avatarIcon.heightAnchor constraintEqualToConstant:26],

            [self.avatarPhoto.topAnchor constraintEqualToAnchor:self.avatarContainer.topAnchor],
            [self.avatarPhoto.leadingAnchor constraintEqualToAnchor:self.avatarContainer.leadingAnchor],
            [self.avatarPhoto.trailingAnchor constraintEqualToAnchor:self.avatarContainer.trailingAnchor],
            [self.avatarPhoto.bottomAnchor constraintEqualToAnchor:self.avatarContainer.bottomAnchor],

            [self.titleLabel.leadingAnchor constraintEqualToAnchor:self.avatarContainer.trailingAnchor constant:14],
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

- (void)configureWithLoggedIn:(BOOL)loggedIn username:(nullable NSString *)username subtitle:(NSString *)subtitle avatarBase64:(nullable NSString *)avatarBase64 {
    self.avatarContainer.backgroundColor = loggedIn ? YXAccentColor() : [UIColor systemGray3Color];
    self.titleLabel.text = loggedIn && username.length > 0 ? username : @"未登录";
    self.titleLabel.textColor = loggedIn ? [UIColor labelColor] : [UIColor secondaryLabelColor];
    self.subtitleLabel.text = subtitle;
    UIImage *avatar = loggedIn ? YXAvatarImageFromBase64(avatarBase64) : nil;
    if (avatar) {
        self.avatarPhoto.image = avatar;
        self.avatarPhoto.hidden = NO;
        self.avatarIcon.hidden = YES;
    } else {
        self.avatarPhoto.image = nil;
        self.avatarPhoto.hidden = YES;
        self.avatarIcon.hidden = NO;
    }
}

@end

#pragma mark - 设置页

@interface YXSettingsViewController ()
@end

@implementation YXSettingsViewController

/// 版本号一律从 Info.plist 读取（CFBundleShortVersionString + CFBundleVersion），改版本只改 Info.plist 即可
- (NSString *)versionDisplayText {
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    NSString *shortVersion = [info[@"CFBundleShortVersionString"] isKindOfClass:[NSString class]] ? info[@"CFBundleShortVersionString"] : @"2.19.0";
    NSString *buildVersion = [info[@"CFBundleVersion"] isKindOfClass:[NSString class]] ? info[@"CFBundleVersion"] : @"";
    if (buildVersion.length > 0) return [NSString stringWithFormat:@"%@（构建 %@）· 全功能版", shortVersion, buildVersion];
    return [NSString stringWithFormat:@"%@ · 全功能版", shortVersion];
}

- (BOOL)showsAdvancedManagement {
    return [YXUserAccountManager shared].canManageAccounts;
}

- (NSInteger)sectionOffset {
    return [self showsAdvancedManagement] ? 1 : 0;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"设置";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.navigationController.navigationBar.prefersLargeTitles = YES;
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 52;
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"cell"];
    [self.tableView registerClass:[YXAccountProfileCell class] forCellReuseIdentifier:@"profile"];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onAccountChanged:)
                                                 name:YXUserAccountDidChangeNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)onAccountChanged:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.isViewLoaded) return;
        [self.tableView reloadData];
    });
}

#pragma mark - 输入事件

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.navigationController.navigationBar.prefersLargeTitles = YES;
    [self.tableView reloadData];
}

- (void)onSaveVideoToPhotosChanged:(UISwitch *)sender {
    BOOL enabled = sender.isOn;
    YXPhotoSetAutoSaveEnabled(enabled);
    if (!enabled) return;
    // 打开开关时顺手确认权限：没问过就弹系统授权框申请「添加照片」；之前拒绝过就引导去系统设置
    __weak typeof(self) weakSelf = self;
    YXPhotoRequestAddOnlyAccess(^(BOOL granted) {
        if (granted) return;
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"没有相册权限"
                                                                       message:@"已打开「视频 / 图片默认保存到相册」，但系统里还没允许「随心下」添加照片。到系统设置里打开后，下载完成的视频和图片才会自动存进相册。"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"去设置" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            NSURL *url = [NSURL URLWithString:UIApplicationOpenSettingsURLString];
            if (url) [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
        }]];
        [strongSelf presentViewController:alert animated:YES completion:nil];
    });
}

- (void)onSplashAdSwitchChanged:(UISwitch *)sender {
    YXAdSetEnabled(sender.isOn);
}

- (void)onThreadsChanged:(UISegmentedControl *)control {
    NSArray<NSNumber *> *options = @[@1, @4, @8, @16, @32];
    NSInteger index = MAX(0, MIN(control.selectedSegmentIndex, (NSInteger)options.count - 1));
    NSInteger threads = options[(NSUInteger)index].integerValue;
    [[NSUserDefaults standardUserDefaults] setInteger:threads forKey:kYXKeyThreads];
    [YXDownloadManager shared].defaultThreads = threads;
}

#pragma mark - 表格

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) return 74;
    return UITableViewAutomaticDimension;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 6 + [self sectionOffset];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    NSInteger offset = [self sectionOffset];
    if (section == 0) return 1;                         // 个人信息
    if (offset && section == 1) return 1;               // 高级管理（仅一级权限显示）
    NSInteger target = section - offset;
    if (target == 1) return 3;   // 默认线程数 / 视频、图片默认保存到相册 / 保存位置
    if (target == 2) return 1;   // 开屏公益广告开关
    if (target == 3) return 1;   // 云公告
    if (target == 4) return 3;   // 隐私政策 / 应用反馈 / 赞赏
    return 3;                    // 版本 / 检查更新 / 开源协议与署名
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    NSInteger offset = [self sectionOffset];
    if (section == 0) return @"个人信息";
    if (offset && section == 1) return @"账号管理";
    NSInteger target = section - offset;
    if (target == 1) return @"下载";
    if (target == 2) return @"开屏公益广告";
    if (target == 3) return @"云公告";
    if (target == 4) return @"隐私与支持";
    return @"关于";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    NSInteger offset = [self sectionOffset];
    if (section == 0) {
        return nil;
    }
    if (offset && section == 1) {
        return @"仅一级权限可见：新增、编辑或移除二级账号。";
    }
    NSInteger target = section - offset;
    if (target == 1) {
        return @"所有下载入口直接按默认线程数执行；视频 / 图片默认保存到相册（HLS 的 .ts 仅保存到「文件」）。";
    }
    if (target == 2) {
        return @"按次交替展示：全国文明库海报（3 秒跳过）与宝贝回家公益寻亲（5 秒跳过）。";
    }
    if (target == 3) {
        return @"查看管理员发布的最新云公告；管理云公告需登录管理员账号。";
    }
    if (target == 4) {
        return @"「隐私政策」说明本地信息、权限、第三方服务与你可行使的权利；「应用反馈」打开飞书问卷；「赞赏」可保存赞赏码到相册。";
    }
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    NSString *ver = [info[@"CFBundleShortVersionString"] isKindOfClass:[NSString class]] ? info[@"CFBundleShortVersionString"] : @"";
    NSString *build = [info[@"CFBundleVersion"] isKindOfClass:[NSString class]] ? info[@"CFBundleVersion"] : @"";
    return [NSString stringWithFormat:@"随心下 v%@（构建 %@）· AGPL-3.0-or-later\n基于「云析 YunX」移植，仅供学习交流，下载内容请 24 小时内删除。", ver, build];
}

- (UIImage *)symbolImage:(NSString *)name {
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightMedium];
    UIImage *img = [UIImage systemImageNamed:name withConfiguration:cfg];
    return [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

    if (indexPath.section == 0) {
        YXAccountProfileCell *cell = [tableView dequeueReusableCellWithIdentifier:@"profile" forIndexPath:indexPath];
        YXUserAccountManager *manager = [YXUserAccountManager shared];
        if (manager.isLoggedIn) {
            NSString *name = manager.displayName.length ? manager.displayName : manager.username;
            [cell configureWithLoggedIn:YES username:name subtitle:[NSString stringWithFormat:@"%@ · 点击查看个人信息", manager.permissionTitle] avatarBase64:manager.avatarBase64];
        } else {
            [cell configureWithLoggedIn:NO username:nil subtitle:@"点击登录账号" avatarBase64:nil];
        }
        return cell;
    }

    NSInteger offset = [self sectionOffset];
    NSInteger target = indexPath.section - offset;
    if (offset && indexPath.section == 1) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"cell" forIndexPath:indexPath];
        cell.textLabel.textColor = [UIColor labelColor];
        cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.accessoryView = nil;
        cell.imageView.tintColor = YXAccentColor();
        cell.imageView.contentMode = UIViewContentModeScaleAspectFit;
        cell.textLabel.text = @"高级管理";
        cell.imageView.image = [self symbolImage:@"person.2"];
        return cell;
    }

    if (target == 1 && indexPath.row == 0) {
        static NSString *threadCell = @"threads";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:threadCell];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:threadCell];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            UILabel *label = [UILabel new];
            label.translatesAutoresizingMaskIntoConstraints = NO;
            label.text = @"默认线程数";
            label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
            [cell.contentView addSubview:label];

            NSArray<NSString *> *titles = @[@"1", @"4", @"8", @"16", @"32"];
            UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:titles];
            seg.translatesAutoresizingMaskIntoConstraints = NO;
            seg.tag = 201;
            [seg addTarget:self action:@selector(onThreadsChanged:) forControlEvents:UIControlEventValueChanged];
            [cell.contentView addSubview:seg];
            [NSLayoutConstraint activateConstraints:@[
                [label.leadingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.leadingAnchor],
                [label.centerYAnchor constraintEqualToAnchor:cell.contentView.centerYAnchor],
                [seg.trailingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.trailingAnchor],
                [seg.centerYAnchor constraintEqualToAnchor:cell.contentView.centerYAnchor],
                [seg.leadingAnchor constraintGreaterThanOrEqualToAnchor:label.trailingAnchor constant:8],
                [seg.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:8],
                [seg.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-8],
            ]];
        }
        NSInteger current = [defaults integerForKey:kYXKeyThreads];
        if (current <= 0) current = 8;
        NSArray<NSNumber *> *options = @[@1, @4, @8, @16, @32];
        NSUInteger index = [options indexOfObject:@(current)];
        UISegmentedControl *seg = (UISegmentedControl *)[cell.contentView viewWithTag:201];
        if (index != NSNotFound) seg.selectedSegmentIndex = (NSInteger)index;
        return cell;
    }

    if (target == 1 && indexPath.row == 1) {
        // 视频 / 图片默认保存到相册（默认开启；没给过权限时申请「添加到照片」权限）
        static NSString *photoCell = @"saveVideoToPhotos";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:photoCell];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:photoCell];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = @"视频 / 图片默认保存到相册";
            cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
            cell.textLabel.numberOfLines = 1;
            UISwitch *sw = [UISwitch new];
            sw.onTintColor = YXAccentColor();
            [sw addTarget:self action:@selector(onSaveVideoToPhotosChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        }
        UISwitch *sw = (UISwitch *)cell.accessoryView;
        if (sw.isOn != YXPhotoAutoSaveEnabled()) [sw setOn:YXPhotoAutoSaveEnabled() animated:NO];
        return cell;
    }

    if (target == 2 && indexPath.row == 0) {
        static NSString *adSwitchCell = @"splashAdSwitch";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:adSwitchCell];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:adSwitchCell];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = @"启动时展示公益广告";
            cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
            UISwitch *sw = [UISwitch new];
            sw.onTintColor = YXAccentColor();
            [sw addTarget:self action:@selector(onSplashAdSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        }
        UISwitch *sw = (UISwitch *)cell.accessoryView;
        if (sw.isOn != YXAdEnabled()) [sw setOn:YXAdEnabled() animated:NO];
        return cell;
    }

    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"cell" forIndexPath:indexPath];
    cell.textLabel.textColor = [UIColor labelColor];
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.accessoryView = nil;
    cell.imageView.tintColor = YXAccentColor();
    cell.imageView.contentMode = UIViewContentModeScaleAspectFit;

    if (target == 3) {
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.textLabel.text = @"云公告";
        cell.imageView.image = [self symbolImage:@"megaphone"];
        return cell;
    }

    if (target == 4) {
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        if (indexPath.row == 0) {
            cell.textLabel.text = @"隐私政策";
            cell.imageView.image = [self symbolImage:@"hand.raised"];
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"应用反馈";
            cell.imageView.image = [self symbolImage:@"bubble.left.and.bubble.right"];
        } else {
            cell.textLabel.text = @"赞赏";
            cell.imageView.image = [self symbolImage:@"heart"];
        }
        return cell;
    }

    if (target == 1) {
        // 保存位置
        cell.textLabel.text = @"保存位置";
        cell.imageView.image = [self symbolImage:@"folder"];
        UILabel *value = [UILabel new];
        value.text = @"文件 › 我的 iPhone › 随心下";
        value.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        value.textColor = [UIColor secondaryLabelColor];
        [value sizeToFit];
        cell.accessoryView = value;
    } else if (indexPath.row == 0) {
        cell.textLabel.text = @"版本";
        cell.imageView.image = [self symbolImage:@"info.circle"];
        UILabel *value = [UILabel new];
        value.text = [self versionDisplayText];
        value.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        value.textColor = [UIColor secondaryLabelColor];
        [value sizeToFit];
        cell.accessoryView = value;
    } else if (indexPath.row == 1) {
        cell.textLabel.text = @"检查更新";
        cell.imageView.image = [self symbolImage:@"arrow.triangle.2.circlepath"];
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        cell.textLabel.text = @"开源协议与署名";
        cell.imageView.image = [self symbolImage:@"doc.text"];
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        // 个人信息 / 账号登录
        [self.navigationController pushViewController:[YXAccountLoginViewController new] animated:YES];
        return;
    }
    NSInteger offset = [self sectionOffset];
    if (offset && indexPath.section == 1) {
        // 高级管理（仅一级权限）
        if (![YXUserAccountManager shared].canManageAccounts) return;
        [self.navigationController pushViewController:[YXAccountManagementViewController new] animated:YES];
        return;
    }
    NSInteger target = indexPath.section - offset;
    if (target == 3 && indexPath.row == 0) {
        // 云公告
        [self.navigationController pushViewController:[YXAnnouncementsViewController new] animated:YES];
        return;
    }
    if (target == 5 && indexPath.row == 1) {
        // 手动检查更新
        [[YXUpdateChecker shared] checkForUpdatesManually:^(NSString * _Nullable message) {
            if (message.length) YXShowToast(self, message);
        }];
        return;
    }
    if (target == 5 && indexPath.row == 2) {
        // 开源协议与署名（云析 YunX · AGPL-3.0）
        [self.navigationController pushViewController:[YXLicensesViewController new] animated:YES];
        return;
    }
    if (target != 4) return;
    if (indexPath.row == 0) {
        // 隐私政策与个人信息说明
        [self.navigationController pushViewController:[YXPrivacyViewController new] animated:YES];
    } else if (indexPath.row == 1) {
        // 应用反馈 → 系统浏览器打开飞书问卷
        NSURL *url = [NSURL URLWithString:@"https://my.feishu.cn/share/base/form/shrcnrHlpS6q9aWECqqGcUAHddb"];
        if (url) [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
    } else {
        // 赞赏 → 弹出赞赏码（可保存到相册）
        YXSupportViewController *vc = [YXSupportViewController new];
        [self presentViewController:vc animated:YES completion:nil];
    }
}

@end