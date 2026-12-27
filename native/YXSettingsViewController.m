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

static NSString *const kYXKeyThreads = @"defaultThreads";

@interface YXSettingsViewController ()
@end

@implementation YXSettingsViewController

/// 版本号一律从 Info.plist 读取（CFBundleShortVersionString + CFBundleVersion），改版本只改 Info.plist 即可
- (NSString *)versionDisplayText {
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    NSString *shortVersion = [info[@"CFBundleShortVersionString"] isKindOfClass:[NSString class]] ? info[@"CFBundleShortVersionString"] : @"2.8.7";
    NSString *buildVersion = [info[@"CFBundleVersion"] isKindOfClass:[NSString class]] ? info[@"CFBundleVersion"] : @"";
    if (buildVersion.length > 0) return [NSString stringWithFormat:@"%@（构建 %@）· 全功能版", shortVersion, buildVersion];
    return [NSString stringWithFormat:@"%@ · 全功能版", shortVersion];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"设置";
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"cell"];
}

#pragma mark - 输入事件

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

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 4;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 3;   // 默认线程数 / 视频、图片默认保存到相册 / 保存位置
    if (section == 1) return 1;   // 开屏公益广告开关
    if (section == 2) return 2;   // 应用反馈 / 赞赏
    return 2;                     // 版本 / 开源协议
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"下载";
    if (section == 1) return @"开屏公益广告";
    if (section == 2) return @"支持与反馈";
    return @"关于";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) {
        return @"默认线程数 = 同时建立的分片连接数（aria2 的 -s / -x，最多 32）：所有下载入口（视频 / 图片 / 动图 / 网盘 / 直链）点击后都直接按这个线程数下载，不再弹窗选择。\n「视频 / 图片默认保存到相册」默认开启：视频（MP4 / MOV 以及 DASH 合轨后的 MP4）和图片（JPG / PNG / GIF / HEIC 等）下载完成后自动存进系统「照片」；动图会合成为实况照片存入相册。第一次会弹系统授权框申请「添加照片」权限；如果之前拒绝过，会提示去系统设置里打开。HLS 合并出的 .ts 相册不支持，只保存在「文件 › 我的 iPhone › 随心下」。";
    }
    if (section == 1) {
        return @"开屏公益广告默认开启，按次交替全屏展示：第 1 次展示随包的 130 张「中国文明网 · 新时代网络文明公益广告」随机海报，第 2 次展示「宝贝回家公益寻亲」随机寻亲信息（可点「换一条」），第 3 次全国文明库、第 4 次宝贝回家，依次交替；右上角有「跳过 N」按钮，全国文明库海报 3 秒自动跳过、宝贝回家寻亲页 5 秒自动跳过；断网或加载失败会退回缓存或直接跳过，不影响进入主界面。\n提示：海报与寻亲信息均来自公开公益渠道，仅供公益传播，请勿改动或商用。";
    }
    if (section == 2) {
        return @"「应用反馈」会在系统浏览器打开反馈问卷；「赞赏」弹出赞赏码，可点「保存赞赏码到相册」保存到系统照片。";
    }
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    NSString *ver = [info[@"CFBundleShortVersionString"] isKindOfClass:[NSString class]] ? info[@"CFBundleShortVersionString"] : @"";
    NSString *build = [info[@"CFBundleVersion"] isKindOfClass:[NSString class]] ? info[@"CFBundleVersion"] : @"";
    return [NSString stringWithFormat:@"随心下 v%@（构建 %@）· 纯 Objective-C 全功能版：网盘解析（夸克 / UC / 123 / 百度 / 115 / 光鸭 / 139 / 迅雷 / 蓝奏）+ 视频平台解析（抖音 / 快手 / 微博 / AcFun / B站 / 小红书 / Pixiv）+ 账号网页登录 + 多分辨率选择 + 多线程分片 / DASH 合轨 / HLS 下载 + 直链下载 + 断点续传 + 内置音乐搜索 / 在线播放 / 下载（本机直连网易云 / QQ音乐 / 酷狗 / 酷我 / 咪咕，无需服务器）+ 音乐会员账号登录（网易云 / QQ音乐）+ 开屏公益广告。\n基于开源项目「云析 YunX」（https://github.com/CYQawa/YunX，CYQawa）修改并移植为纯 Objective-C，遵循 GNU AGPL-3.0-or-later；点「开源协议与署名」查看完整开源声明与许可全文。本应用仅供学习交流，所解析内容的版权归原作者及平台所有，请遵守各平台用户协议。", ver, build];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

    if (indexPath.section == 0 && indexPath.row == 0) {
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

    if (indexPath.section == 0 && indexPath.row == 1) {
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

    if (indexPath.section == 1 && indexPath.row == 0) {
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

    if (indexPath.section == 2) {
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.textLabel.text = indexPath.row == 0 ? @"应用反馈" : @"赞赏";
        return cell;
    }

    if (indexPath.section == 0) {
        // 保存位置
        cell.textLabel.text = @"保存位置";
        UILabel *value = [UILabel new];
        value.text = @"文件 › 我的 iPhone › 随心下";
        value.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        value.textColor = [UIColor secondaryLabelColor];
        [value sizeToFit];
        cell.accessoryView = value;
    } else if (indexPath.row == 0) {
        cell.textLabel.text = @"版本";
        UILabel *value = [UILabel new];
        value.text = [self versionDisplayText];
        value.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        value.textColor = [UIColor secondaryLabelColor];
        [value sizeToFit];
        cell.accessoryView = value;
    } else {
        cell.textLabel.text = @"开源协议与署名";
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 3 && indexPath.row == 1) {
        // 开源协议与署名（云析 YunX · AGPL-3.0）
        [self.navigationController pushViewController:[YXLicensesViewController new] animated:YES];
        return;
    }
    if (indexPath.section != 2) return;
    if (indexPath.row == 0) {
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
