//
//  YXUpdateChecker.m
//  随心下 —— GitHub 云端更新检查
//
//  版本清单：raw.githubusercontent.com/.../main/update.json（主）
//  兜底：api.github.com/repos/.../releases/latest（匿名，60 次/小时/IP）
//  网络规则：单次请求 3 秒超时；自动检查失败/超时完全静默，绝不打扰用户
//

#import "YXUpdateChecker.h"
#import <UIKit/UIKit.h>

static NSString *const kYXManifestURL =
    @"https://raw.githubusercontent.com/a1016638017-crypto/SuiXinXia/main/update.json";
static NSString *const kYXReleaseAPI =
    @"https://api.github.com/repos/a1016638017-crypto/SuiXinXia/releases/latest";

static NSString *const kYXLastPromptVersionKey = @"YXUpdateLastPromptVersion";
static NSString *const kYXLastPromptTimeKey    = @"YXUpdateLastPromptTime";

static const NSTimeInterval kYXNetworkTimeout         = 3.0;
static const NSTimeInterval kYXOptionalPromptInterval = 24 * 60 * 60;
static const NSTimeInterval kYXAutoCheckCooldown      = 5.0;

@interface YXUpdateChecker ()
@property (nonatomic, assign) BOOL checking;
@property (nonatomic, assign) BOOL presenting;
@property (nonatomic, assign) NSTimeInterval lastAutoCheckTime;
@end

@implementation YXUpdateChecker

+ (instancetype)shared {
    static YXUpdateChecker *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [YXUpdateChecker new];
    });
    return instance;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - 入口

- (void)start {
    static dispatch_once_t startOnce;
    dispatch_once(&startOnce, ^{
        // 延迟 1 秒，避免和启动动画/首屏加载抢焦点
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [self checkForUpdates];
        });
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(checkForUpdates)
                                                     name:UIApplicationDidBecomeActiveNotification
                                                   object:nil];
    });
}

- (void)checkForUpdates {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self checkForUpdates]; });
        return;
    }
    // 启动瞬间系统会立刻发一次 DidBecomeActive，和延迟 1 秒的首次检查做冷却去重，避免重复请求
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (self.lastAutoCheckTime > 0 && now - self.lastAutoCheckTime < kYXAutoCheckCooldown) return;
    self.lastAutoCheckTime = now;
    [self runCheckManual:NO completion:nil];
}

- (void)checkForUpdatesManually:(void (^)(NSString * _Nullable))completion {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self checkForUpdatesManually:completion];
        });
        return;
    }
    [self runCheckManual:YES completion:completion];
}

- (void)runCheckManual:(BOOL)manual completion:(void (^ _Nullable)(NSString * _Nullable))completion {
    if (self.checking) {
        if (manual && completion) completion(nil);
        return;
    }
    self.checking = YES;

    // 1) 先请求 raw 上的 update.json
    [self fetchManifest:^(NSDictionary * _Nullable info) {
        if (info) {
            dispatch_async(dispatch_get_main_queue(), ^{
                self.checking = NO;
                [self handleManifest:info manual:manual completion:completion];
            });
            return;
        }

        // 2) raw 失败/超时 → GitHub Releases API 兜底一次
        [self fetchReleaseAPI:^(NSDictionary * _Nullable apiInfo) {
            dispatch_async(dispatch_get_main_queue(), ^{
                self.checking = NO;
                if (!apiInfo) {
                    // 两次都失败或超时：自动检查静默跳过；手动检查给一句提示
                    if (manual && completion) {
                        completion(@"暂时无法连接更新服务，请稍后再试");
                    }
                    return;
                }
                [self handleManifest:apiInfo manual:manual completion:completion];
            });
        }];
    }];
}

#pragma mark - 网络

- (NSURLSession *)shortTimeoutSession {
    static NSURLSession *session;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.timeoutIntervalForRequest = kYXNetworkTimeout;
        cfg.timeoutIntervalForResource = kYXNetworkTimeout;
        cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        session = [NSURLSession sessionWithConfiguration:cfg];
    });
    return session;
}

- (void)fetchManifest:(void (^)(NSDictionary * _Nullable))completion {
    NSString *ts = [NSString stringWithFormat:@"%.0f", [[NSDate date] timeIntervalSince1970]];
    NSURL *url = [NSURL URLWithString:[kYXManifestURL stringByAppendingFormat:@"?t=%@", ts]];
    [self fetchJSON:url accept:nil completion:completion];
}

- (void)fetchReleaseAPI:(void (^)(NSDictionary * _Nullable))completion {
    NSURL *url = [NSURL URLWithString:kYXReleaseAPI];
    [self fetchJSON:url accept:@"application/vnd.github+json" completion:^(NSDictionary * _Nullable api) {
        if (!api) { completion(nil); return; }

        NSString *tag = api[@"tag_name"];
        if (![tag isKindOfClass:NSString.class] || tag.length == 0) {
            completion(nil);
            return;
        }
        NSString *latest = [tag hasPrefix:@"v"] ? [tag substringFromIndex:1] : tag;

        completion(@{
            @"latest_version": latest,
            @"minimum_version": @"0",
            @"force": @NO,
            @"enabled": @YES,
            @"download_url": [api[@"html_url"] isKindOfClass:NSString.class] ? api[@"html_url"] : @"",
            @"release_notes": [api[@"body"] isKindOfClass:NSString.class] ? api[@"body"] : @""
        });
    }];
}

- (void)fetchJSON:(NSURL *)url
           accept:(NSString * _Nullable)accept
       completion:(void (^)(NSDictionary * _Nullable))completion {
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.timeoutInterval = kYXNetworkTimeout;
    req.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    if (accept.length) [req setValue:accept forHTTPHeaderField:@"Accept"];
    [req setValue:@"SuiXinXia" forHTTPHeaderField:@"User-Agent"];

    [[[self shortTimeoutSession] dataTaskWithRequest:req
        completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
            if (error || !data) { completion(nil); return; }

            NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
            if ([http isKindOfClass:NSHTTPURLResponse.class] && http.statusCode != 200) {
                completion(nil);
                return;
            }

            id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            completion([obj isKindOfClass:NSDictionary.class] ? obj : nil);
        }] resume];
}

#pragma mark - 版本判断与弹窗

- (BOOL)version:(NSString *)newer isNewerThan:(NSString *)current {
    if (newer.length == 0) return NO;
    if (current.length == 0) return YES;
    return [newer compare:current options:NSNumericSearch] == NSOrderedDescending;
}

- (void)handleManifest:(NSDictionary *)info
                manual:(BOOL)manual
            completion:(void (^ _Nullable)(NSString * _Nullable))completion {
    // enabled：字段不存在时默认开启
    id enabled = info[@"enabled"];
    if (enabled != nil && ![enabled boolValue]) {
        if (manual && completion) completion(@"当前已关闭更新检查");
        return;
    }

    NSString *latest  = [info[@"latest_version"] isKindOfClass:NSString.class] ? info[@"latest_version"] : @"0";
    NSString *minVer  = [info[@"minimum_version"] isKindOfClass:NSString.class] ? info[@"minimum_version"] : @"0";
    NSString *current = [NSBundle mainBundle].infoDictionary[@"CFBundleShortVersionString"] ?: @"0";

    BOOL hasNew   = [self version:latest isNewerThan:current];
    BOOL belowMin = [self version:minVer isNewerThan:current];

    if (!hasNew && !belowMin) {
        if (manual && completion) completion(@"已是最新版本");
        return;
    }

    BOOL force = belowMin || [info[@"force"] boolValue];

    // 可选更新节流：同一版本 24 小时内只自动提醒一次；手动检查不受限
    if (!force && !manual) {
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        NSString *lastVer = [ud stringForKey:kYXLastPromptVersionKey];
        NSTimeInterval lastTime = [ud doubleForKey:kYXLastPromptTimeKey];
        NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
        if ([lastVer isEqualToString:latest] && now - lastTime < kYXOptionalPromptInterval) {
            return;
        }
    }
    if (!force) {
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        [ud setObject:latest forKey:kYXLastPromptVersionKey];
        [ud setDouble:[[NSDate date] timeIntervalSince1970] forKey:kYXLastPromptTimeKey];
    }

    [self presentAlertWithInfo:info force:force current:current];
    if (manual && completion) completion(nil);
}

- (void)presentAlertWithInfo:(NSDictionary *)info force:(BOOL)force current:(NSString *)current {
    UIViewController *top = [self topViewController];
    if (!top || self.presenting) return;

    NSString *latest = [info[@"latest_version"] isKindOfClass:NSString.class] ? info[@"latest_version"] : @"";
    NSString *notes  = [info[@"release_notes"] isKindOfClass:NSString.class] ? info[@"release_notes"] : @"";

    NSString *title = force ? @"需要更新后才能继续使用"
                            : [NSString stringWithFormat:@"发现新版本 %@", latest];
    NSString *message = [NSString stringWithFormat:@"当前版本：%@\n最新版本：%@%@%@",
                         current, latest, notes.length ? @"\n\n" : @"", notes];

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];

    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"立即更新"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction * _Nonnull action) {
        weakSelf.presenting = NO;
        NSString *urlStr = [info[@"download_url"] isKindOfClass:NSString.class] ? info[@"download_url"] : @"";
        NSURL *url = [NSURL URLWithString:urlStr];
        if (url && url.scheme.length > 0) {
            [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
        }
    }]];

    if (!force) {
        [alert addAction:[UIAlertAction actionWithTitle:@"稍后再说"
                                                  style:UIAlertActionStyleCancel
                                                handler:^(UIAlertAction * _Nonnull action) {
            weakSelf.presenting = NO;
        }]];
    }

    self.presenting = YES;
    [top presentViewController:alert animated:YES completion:nil];
}

- (UIViewController *)topViewController {
    UIWindow *keyWindow = nil;
    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        if (w.isKeyWindow) { keyWindow = w; break; }
    }
    UIViewController *vc = keyWindow.rootViewController;
    while (vc.presentedViewController) {
        vc = vc.presentedViewController;
    }
    return vc;
}

@end
