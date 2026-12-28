//
//  YXAppDelegate.m
//  随心下 —— 五个标签页：解析 / 音乐 / 下载 / 账号 / 设置
//

#import "YXAppDelegate.h"
#import "YXResolveViewController.h"
#import "YXDownloadsViewController.h"
#import "YXMusicViewController.h"
#import "YXAccountsViewController.h"
#import "YXSettingsViewController.h"
#import "YXDownloadManager.h"
#import "YXUI.h"
#import "YXAdManager.h"
#import "YXAgreementViewController.h"
#import "YXUpdateChecker.h"
#import "YXUserAccountManager.h"
#import "YXUsageTracker.h"

@implementation YXAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults objectForKey:@"defaultThreads"] == nil) {
        [defaults setInteger:8 forKey:@"defaultThreads"];
    }
    [YXDownloadManager shared].defaultThreads = [defaults integerForKey:@"defaultThreads"];

    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.backgroundColor = [UIColor systemBackgroundColor];
    self.window.tintColor = YXAccentColor();

    // ===== Apple 风格全局外观：原生半透明导航栏 / 标签栏、SF Pro 字重层级、系统蓝强调色 =====
    UINavigationBarAppearance *navAppearance = [UINavigationBarAppearance new];
    [navAppearance configureWithDefaultBackground];
    navAppearance.titleTextAttributes = @{
        NSFontAttributeName: [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName: [UIColor labelColor],
    };
    navAppearance.largeTitleTextAttributes = @{
        NSFontAttributeName: [UIFont systemFontOfSize:34 weight:UIFontWeightBold],
        NSForegroundColorAttributeName: [UIColor labelColor],
    };
    UINavigationBar *appNavBar = [UINavigationBar appearance];
    appNavBar.standardAppearance = navAppearance;
    appNavBar.compactAppearance = navAppearance;
    appNavBar.scrollEdgeAppearance = navAppearance;
    appNavBar.tintColor = YXAccentColor();
    appNavBar.prefersLargeTitles = YES;

    UITabBarAppearance *tabAppearance = [UITabBarAppearance new];
    [tabAppearance configureWithDefaultBackground];
    UITabBarItemAppearance *stacked = tabAppearance.stackedLayoutAppearance;
    stacked.normal.iconColor = [UIColor secondaryLabelColor];
    stacked.normal.titleTextAttributes = @{
        NSForegroundColorAttributeName: [UIColor secondaryLabelColor],
        NSFontAttributeName: [UIFont systemFontOfSize:10 weight:UIFontWeightMedium],
    };
    stacked.selected.iconColor = YXAccentColor();
    stacked.selected.titleTextAttributes = @{
        NSForegroundColorAttributeName: YXAccentColor(),
        NSFontAttributeName: [UIFont systemFontOfSize:10 weight:UIFontWeightSemibold],
    };
    UITabBar *appTabBar = [UITabBar appearance];
    appTabBar.standardAppearance = tabAppearance;
    appTabBar.scrollEdgeAppearance = tabAppearance;
    appTabBar.tintColor = YXAccentColor();

    UITabBarController *tab = [[UITabBarController alloc] init];
    tab.tabBar.tintColor = YXAccentColor();

    UINavigationController *resolveNav = [[UINavigationController alloc] initWithRootViewController:[YXResolveViewController new]];
    resolveNav.navigationBar.prefersLargeTitles = YES;
    resolveNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"解析"
                                                          image:[UIImage systemImageNamed:@"link"]
                                                            tag:0];

    UINavigationController *musicNav = [[UINavigationController alloc] initWithRootViewController:[YXMusicViewController new]];
    musicNav.navigationBar.prefersLargeTitles = YES;
    musicNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"音乐"
                                                        image:[UIImage systemImageNamed:@"music.note.list"]
                                                          tag:1];

    UINavigationController *downloadsNav = [[UINavigationController alloc] initWithRootViewController:[YXDownloadsViewController new]];
    downloadsNav.navigationBar.prefersLargeTitles = YES;
    downloadsNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"下载"
                                                            image:[UIImage systemImageNamed:@"arrow.down.circle"]
                                                              tag:2];

    UINavigationController *accountsNav = [[UINavigationController alloc] initWithRootViewController:[YXAccountsViewController new]];
    accountsNav.navigationBar.prefersLargeTitles = YES;
    accountsNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"账号"
                                                           image:[UIImage systemImageNamed:@"person.crop.circle"]
                                                             tag:3];

    UINavigationController *settingsNav = [[UINavigationController alloc] initWithRootViewController:[YXSettingsViewController new]];
    settingsNav.navigationBar.prefersLargeTitles = YES;
    settingsNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"设置"
                                                           image:[UIImage systemImageNamed:@"gearshape"]
                                                             tag:4];

    tab.viewControllers = @[resolveNav, musicNav, downloadsNav, accountsNav, settingsNav];

    // 启动时激活一次下载引擎（恢复上次未完成的任务为「已暂停」）
    (void)[YXDownloadManager shared];

    self.window.rootViewController = tab;
    [self.window makeKeyAndVisible];

    // 启动账号会话管理：恢复本地登录状态，并在前台轮询云端会话（同一账号在其他设备登录时自动下线并提示）
    (void)[YXUserAccountManager shared];

    // 安装首次打开统计：每次安装首次打开 App 向云端 usage_stats.json +1（无需登录；失败静默跳过，下次启动重试）
    [[YXUsageTracker shared] recordLaunchIfNeeded];

    // 大退重进时若仍处于强制更新锁定（旧版本未更新）：立即切到「下载」页并保持底部标签栏锁定
    [[YXUpdateChecker shared] enforcePersistedForceUpdateLockIfNeeded];

    // 首次启动先展示用户协议与免责声明（同意后记住，不再重复弹）；随后展示开屏公益广告
    dispatch_async(dispatch_get_main_queue(), ^{
        YXPresentFirstLaunchAgreementIfNeeded(tab, ^{
            // 强制更新锁定状态下跳过开屏公益广告，直接停留在下载页等待更新
            if (![[YXUpdateChecker shared] isForceUpdateLocked]) {
                // 开屏公益广告：全国文明库海报（3 秒跳过）与宝贝回家公益寻亲（5 秒跳过）交替展示（可在「设置 › 开屏公益广告」关闭）
                YXAdShowSplashAd(tab);
            }
            // 云端更新检查：延迟 1 秒自动检查一次，并监听回前台；3 秒超时/失败静默跳过
            [[YXUpdateChecker shared] start];
        });
    });
    return YES;
}

@end