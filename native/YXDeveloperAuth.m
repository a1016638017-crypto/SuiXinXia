//
//  YXDeveloperAuth.m
//  随心下 —— 云公告开发者身份验证弹窗
//

#import "YXDeveloperAuth.h"
#import "YXAnnouncementAdmin.h"

@interface YXDeveloperAuth () <UIDocumentPickerDelegate>
@property (nonatomic, weak) UIViewController *presenter;
@property (nonatomic, copy, nullable) void (^completion)(BOOL success, NSString * _Nullable message);
@property (nonatomic, assign) BOOL active;
@end

@implementation YXDeveloperAuth

static YXDeveloperAuth *gYXDeveloperAuth = nil;

+ (void)verifyFromViewController:(UIViewController *)viewController
                      completion:(void (^)(BOOL, NSString * _Nullable))completion {
    if (!completion) return;
    if ([YXAnnouncementAdmin shared].isVerified) {
        completion(YES, nil);
        return;
    }
    if (!viewController) {
        completion(NO, @"当前页面不可用");
        return;
    }
    if (!gYXDeveloperAuth) gYXDeveloperAuth = [YXDeveloperAuth new];
    if (gYXDeveloperAuth.active) {
        completion(NO, @"正在验证开发者身份");
        return;
    }
    gYXDeveloperAuth.active = YES;
    gYXDeveloperAuth.presenter = viewController;
    gYXDeveloperAuth.completion = completion;

    // 验证成功过的密钥保存在钥匙串；App 升级 / 重启后先自动用云端校验值复核，通过则无需再次选择文件
    NSString *savedKey = [[YXAnnouncementAdmin shared] savedDeveloperKey];
    if (savedKey.length > 0) {
        __weak typeof(gYXDeveloperAuth) weakAuth = gYXDeveloperAuth;
        [[YXAnnouncementAdmin shared] verifyKey:savedKey completion:^(BOOL success, NSString * _Nullable message) {
            YXDeveloperAuth *strongAuth = weakAuth;
            if (!strongAuth) return;
            if (success) {
                [strongAuth finishWithSuccess:YES message:nil];
                return;
            }
            NSString *msg = message ?: @"";
            if ([msg containsString:@"密钥不正确"] || [msg containsString:@"配置异常"] || [msg containsString:@"解密失败"]) {
                [[YXAnnouncementAdmin shared] clearSavedDeveloperKey];
                [strongAuth showPickAlertWithMessage:[NSString stringWithFormat:@"已保存的开发者密钥已失效：%@\n请重新选择密钥文件。", msg]];
            } else {
                [strongAuth showPickAlertWithMessage:[NSString stringWithFormat:@"自动验证失败：%@\n可以重试或重新选择密钥文件。", msg.length ? msg : @"请重试"]];
            }
        }];
        return;
    }
    [gYXDeveloperAuth showPickAlertWithMessage:@"请选择开发者验证密钥文件。\nApp 会读取云端保存的校验值进行对比，正确即可通过；验证状态会安全保存在本机，升级后无需重复验证。"];
}

- (void)showPickAlertWithMessage:(NSString *)message {
    UIViewController *vc = self.presenter;
    if (!vc) {
        [self finishWithSuccess:NO message:@"页面已关闭"];
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"开发者身份验证"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"选择密钥文件" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.28 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [gYXDeveloperAuth presentPicker];
        });
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
        [gYXDeveloperAuth finishWithSuccess:NO message:@"已取消开发者验证"];
    }]];
    [vc presentViewController:alert animated:YES completion:nil];
}

- (void)presentPicker {
    UIViewController *vc = self.presenter;
    if (!vc) {
        [self finishWithSuccess:NO message:@"页面已关闭"];
        return;
    }
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.data"]
                                                                                                  inMode:UIDocumentPickerModeImport];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [vc presentViewController:picker animated:YES completion:nil];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    [self finishWithSuccess:NO message:@"已取消开发者验证"];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) {
        [self showFailureWithMessage:@"未选择密钥文件"];
        return;
    }
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSError *readError = nil;
    NSData *data = [NSData dataWithContentsOfURL:url options:0 error:&readError];
    if (scoped) [url stopAccessingSecurityScopedResource];
    if (!data) {
        [self showFailureWithMessage:@"无法读取密钥文件，请重试"];
        return;
    }
    if (data.length > 128 * 1024) {
        [self showFailureWithMessage:@"密钥文件过大，应为纯文本密钥文件"];
        return;
    }
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!text) text = [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
    NSString *key = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (key.length == 0) {
        [self showFailureWithMessage:@"密钥文件内容为空"];
        return;
    }

    __weak typeof(self) weakSelf = self;
    [[YXAnnouncementAdmin shared] verifyKey:key completion:^(BOOL success, NSString * _Nullable message) {
        YXDeveloperAuth *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (success) {
            [strongSelf finishWithSuccess:YES message:nil];
        } else {
            [strongSelf showFailureWithMessage:message ?: @"开发者身份验证失败"];
        }
    }];
}

- (void)showFailureWithMessage:(NSString *)message {
    UIViewController *vc = self.presenter;
    if (!vc) {
        [self finishWithSuccess:NO message:message];
        return;
    }
    void (^presentAlert)(void) = ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"验证失败"
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        __weak typeof(self) weakSelf = self;
        [alert addAction:[UIAlertAction actionWithTitle:@"重新选择文件" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.28 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [weakSelf presentPicker];
            });
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
            [weakSelf finishWithSuccess:NO message:@"已取消开发者验证"];
        }]];
        [vc presentViewController:alert animated:YES completion:nil];
    };
    if (vc.presentedViewController) {
        [vc.presentedViewController dismissViewControllerAnimated:NO completion:presentAlert];
    } else {
        presentAlert();
    }
}

- (void)finishWithSuccess:(BOOL)success message:(nullable NSString *)message {
    void (^completion)(BOOL, NSString * _Nullable) = self.completion;
    self.completion = nil;
    self.presenter = nil;
    self.active = NO;
    if (completion) completion(success, message);
}

@end