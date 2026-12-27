//
//  YXAccountLoginUI.m
//  随心下 —— 账号登录通用弹窗（移植自云析 iOS 的 AccountsView.swift 中 ManualCookieView / PasswordLoginView）
//

#import "YXAccountLoginUI.h"
#import "YXAccountStore.h"
#import "YXDrives.h"
#import "YXModels.h"
#import "YXUtil.h"
#import "YXUI.h"

static NSString *LoginDisplayName(BOOL isVideo, NSInteger platform) {
    return isVideo ? YXVideoPlatformName((YXVideoPlatform)platform) : YXSharePlatformName((YXSharePlatform)platform);
}

void YXValidateAndSaveAccount(BOOL isVideo, NSInteger platform, NSString *cookie, void (^completion)(NSString *, NSError *)) {
    NSString *value = cookie ?: @"";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSString *nickname = isVideo
            ? [[YXAccountStore shared] validateVideo:(YXVideoPlatform)platform cookie:value error:&error]
            : [[YXAccountStore shared] validateDrive:(YXSharePlatform)platform cookie:value error:&error];
        if (nickname != nil) {
            [[YXAccountStore shared] saveKey:YXAccountStorageKey(isVideo, platform) nickname:nickname cookie:value];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(nickname, error);
        });
    });
}

void YXPresentManualCookieLogin(UIViewController *host, BOOL isVideo, NSInteger platform, void (^onDone)(void)) {
    if (!host) return;
    NSString *name = LoginDisplayName(isVideo, platform);
    NSArray<NSString *> *required = isVideo ? YXVideoPlatformRequiredCookies((YXVideoPlatform)platform) : YXSharePlatformRequiredCookies((YXSharePlatform)platform);
    NSMutableString *message = [NSMutableString stringWithFormat:@"在电脑浏览器登录 %@ 后，打开开发者工具 › 网络，复制任意请求头里的完整 Cookie 粘贴到这里。", name];
    if (required.count) [message appendFormat:@"\n需要包含：%@", [required componentsJoinedByString:@"、"]];

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"填写 %@ Cookie", name]
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"粘贴完整 Cookie";
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    }];
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *raw = weakAlert.textFields.firstObject.text ?: @"";
        NSString *value = [YXTrim(raw) stringByReplacingOccurrencesOfString:@"\n" withString:@""];
        if (value.length == 0) return;
        // 先关弹窗再校验
        dispatch_async(dispatch_get_main_queue(), ^{
            YXValidateAndSaveAccount(isVideo, platform, value, ^(NSString *nickname, NSError *error) {
                UIViewController *top = host.navigationController ?: host;
                if (nickname == nil) {
                    YXShowAlert(top, @"Cookie 校验未通过", error.localizedDescription.length ? error.localizedDescription : @"请确认已登录且复制完整");
                } else {
                    if (onDone) onDone();
                    YXShowAlert(top, @"登录成功", nickname.length ? [NSString stringWithFormat:@"%@：%@", name, nickname] : name);
                }
            });
        });
    }]];
    [host presentViewController:alert animated:YES completion:nil];
}

void YXPresentPasswordLogin(UIViewController *host, BOOL isVideo, NSInteger platform, void (^onDone)(void)) {
    if (!host) return;
    NSString *name = LoginDisplayName(isVideo, platform);
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"登录%@", name]
                                                                   message:@"账号密码只用于向官方服务器换取登录凭证，不会保存密码。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"手机号 / 邮箱";
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.keyboardType = UIKeyboardTypeEmailAddress;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"密码";
        field.secureTextEntry = YES;
    }];
    __weak UIAlertController *weakAlert = alert;
    __weak UIViewController *weakHost = host;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"登录" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *account = YXTrim(weakAlert.textFields.firstObject.text ?: @"");
        NSString *password = weakAlert.textFields.lastObject.text ?: @"";
        if (account.length == 0 || password.length == 0) return;
        YXShowBusy(weakHost, YES, @"正在登录…");
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSError *error = nil;
            NSString *token = nil;
            if (!isVideo && (YXSharePlatform)platform == YXSharePlatformPan123) {
                token = YXPan123PasswordLogin(account, password, &error);
            } else {
                error = YXError(@"该平台不支持账号密码登录");
            }
            NSString *nickname = nil;
            if (token.length) {
                nickname = [[YXAccountStore shared] validateDrive:(YXSharePlatform)platform cookie:token error:&error];
                if (nickname != nil) [[YXAccountStore shared] saveKey:YXAccountStorageKey(NO, platform) nickname:nickname cookie:token];
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                UIViewController *h = weakHost;
                YXShowBusy(h, NO, nil);
                if (!h) return;
                if (nickname != nil) {
                    if (onDone) onDone();
                    YXShowAlert(h, @"登录成功", nickname.length ? [NSString stringWithFormat:@"%@：%@", name, nickname] : name);
                } else {
                    YXShowAlert(h, @"登录失败", error.localizedDescription.length ? error.localizedDescription : @"账号或密码不正确");
                }
            });
        });
    }]];
    [host presentViewController:alert animated:YES completion:nil];
}