//
//  YXDeveloperAuth.m
//  随心下 —— 云公告管理员权限校验（已统一改为管理员账号登录）
//

#import "YXDeveloperAuth.h"
#import "YXUserAccountManager.h"
#import "YXAccountLoginViewController.h"
#import "YXUI.h"

static BOOL gYXAdminGateActive = NO;

static NSString *YXNoAnnouncementPermissionMessage(void) {
    YXUserAccountManager *manager = [YXUserAccountManager shared];
    if (manager.permissionLevel == 2) {
        return @"当前账号未开启任何云公告管理权限，请在一级权限账号的「高级管理」中开启发布、编辑或删除权限。";
    }
    return @"当前账号为三级权限（普通用户），无法管理云公告。";
}

@implementation YXDeveloperAuth

+ (void)showSimpleAlertFrom:(nullable UIViewController *)presenter title:(NSString *)title message:(NSString *)message {
    UIViewController *host = presenter;
    if (!host || !host.view.window) host = YXTopViewController();
    if (!host) return;
    if ([host isKindOfClass:[UIAlertController class]]) host = host.presentingViewController ?: host;
    if (!host) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [host presentViewController:alert animated:YES completion:nil];
}

+ (void)verifyFromViewController:(UIViewController *)viewController
                      completion:(void (^)(BOOL success, NSString * _Nullable message))completion {
    if (!completion) return;
    YXUserAccountManager *manager = [YXUserAccountManager shared];
    if (manager.canManageAnnouncements) {
        completion(YES, nil);
        return;
    }
    if (manager.isLoggedIn && !manager.canManageAnnouncements) {
        [self showSimpleAlertFrom:viewController
                            title:@"无权限"
                          message:YXNoAnnouncementPermissionMessage()];
        completion(NO, @"当前账号没有云公告管理权限");
        return;
    }
    if (!viewController) {
        completion(NO, @"当前页面不可用");
        return;
    }
    if (gYXAdminGateActive) {
        completion(NO, @"正在登录管理员账号");
        return;
    }

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"需要管理员登录"
                                                                   message:@"管理云公告需要先登录管理员账号。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(viewController) weakVC = viewController;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
        completion(NO, @"已取消管理员登录");
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"去登录" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        gYXAdminGateActive = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.28 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIViewController *host = weakVC;
            if (!host || !host.view.window) {
                host = YXTopViewController();
                if ([host isKindOfClass:[UIAlertController class]]) host = host.presentingViewController ?: host;
            }
            if (!host) {
                gYXAdminGateActive = NO;
                completion(NO, @"当前页面不可用");
                return;
            }
            YXAccountLoginViewController *login = [YXAccountLoginViewController new];
            login.showsCancelButton = YES;
            login.dismissOnLoginSuccess = YES;
            login.onLoginSuccess = ^{
                gYXAdminGateActive = NO;
                YXUserAccountManager *mm = [YXUserAccountManager shared];
                if (mm.canManageAnnouncements) {
                    completion(YES, nil);
                } else {
                    [self showSimpleAlertFrom:weakVC
                                        title:@"无权限"
                                      message:YXNoAnnouncementPermissionMessage()];
                    completion(NO, @"当前账号没有云公告管理权限");
                }
            };
            login.onCancel = ^{
                gYXAdminGateActive = NO;
                completion(NO, @"已取消管理员登录");
            };
            UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:login];
            nav.modalPresentationStyle = UIModalPresentationPageSheet;
            nav.modalInPresentation = YES;
            [host presentViewController:nav animated:YES completion:nil];
        });
    }]];
    [viewController presentViewController:alert animated:YES completion:nil];
}

@end