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

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"开发者身份验证"
                                                                   message:@"请选择内容为开发者验证密钥的文本文件。\n密钥至少 64 个字符，需包含数字、大写字母、小写字母和特殊符号。\n密钥只用于向云端验证身份，验证通过后仅保存在本次运行内存中。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"选择密钥文件" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.28 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [gYXDeveloperAuth presentPicker];
        });
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
        [gYXDeveloperAuth finishWithSuccess:NO message:@"已取消开发者验证"];
    }]];
    [viewController presentViewController:alert animated:YES completion:nil];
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