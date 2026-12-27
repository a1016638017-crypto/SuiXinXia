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

@implementation YXAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults objectForKey:@"defaultThreads"] == nil) {
        [defaults setInteger:8 forKey:@"defaultThreads"];
    }
    [YXDownloadManager shared].defaultThreads = [defaults integerForKey:@"defaultThreads"];

    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.backgroundColor = [UIColor systemBackgroundColor];

    UITabBarController *tab = [[UITabBarController alloc] init];
    tab.tabBar.tintColor = YXAccentColor();

    UINavigationController *resolveNav = [[UINavigationController alloc] initWithRootViewController:[YXResolveViewController new]];
    resolveNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"解析"
                                                          image:[UIImage systemImageNamed:@"link"]
                                                            tag:0];

    UINavigationController *musicNav = [[UINavigationController alloc] initWithRootViewController:[YXMusicViewController new]];
    musicNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"音乐"
                                                        image:[UIImage systemImageNamed:@"music.note.list"]
                                                          tag:1];

    UINavigationController *downloadsNav = [[UINavigationController alloc] initWithRootViewController:[YXDownloadsViewController new]];
    downloadsNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"下载"
                                                            image:[UIImage systemImageNamed:@"arrow.down.circle"]
                                                              tag:2];

    UINavigationController *accountsNav = [[UINavigationController alloc] initWithRootViewController:[YXAccountsViewController new]];
    accountsNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"账号"
                                                           image:[UIImage systemImageNamed:@"person.crop.circle"]
                                                             tag:3];

    UINavigationController *settingsNav = [[UINavigationController alloc] initWithRootViewController:[YXSettingsViewController new]];
    settingsNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"设置"
                                                           image:[UIImage systemImageNamed:@"gearshape"]
                                                             tag:4];

    tab.viewControllers = @[resolveNav, musicNav, downloadsNav, accountsNav, settingsNav];

    // 启动时激活一次下载引擎（恢复上次未完成的任务为「已暂停」）
    (void)[YXDownloadManager shared];

    self.window.rootViewController = tab;
    [self.window makeKeyAndVisible];

    // 开屏公益广告：随机公益广告封面 + 右上角「跳过」按钮，3 秒自动跳过（可在「设置 › 开屏公益广告」关闭）
    YXAdShowSplashAd(tab);
    return YES;
}

@end