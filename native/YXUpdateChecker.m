//
//  YXUpdateChecker.m
//  随心下 —— GitHub 云端更新检查
//
//  版本清单：raw.githubusercontent.com/.../main/update.json（主）
//  兜底：api.github.com/repos/.../releases/latest（匿名，60 次/小时/IP）
//  网络规则：单次请求 3 秒超时；自动检查失败/超时完全静默，绝不打扰用户
//

#import "YXUpdateChecker.h"
#import "YXAppDelegate.h"
#import "YXDownloadManager.h"
#import "YXUI.h"
#import <UIKit/UIKit.h>
#import <CommonCrypto/CommonDigest.h>

static NSString *const kYXDownloadFinishedNotification = @"YXDownloadManagerDidFinishTaskNotification";
static NSString *const kYXUpdateSourceLabel            = @"应用更新";
static NSString *const kYXPendingHashesKey             = @"YXUpdatePendingHashes";

static NSString *const kYXManifestURL =
    @"https://raw.githubusercontent.com/a1016638017-crypto/SuiXinXia/main/update.json";
static NSString *const kYXReleaseAPI =
    @"https://api.github.com/repos/a1016638017-crypto/SuiXinXia/releases/latest";

static NSString *const kYXLastPromptVersionKey = @"YXUpdateLastPromptVersion";
static NSString *const kYXLastPromptTimeKey    = @"YXUpdateLastPromptTime";
static NSString *const kYXForcedTargetVersionKey = @"YXUpdateForcedTargetVersion";

static const NSTimeInterval kYXNetworkTimeout         = 3.0;
static const NSTimeInterval kYXOptionalPromptInterval = 24 * 60 * 60;
static const NSTimeInterval kYXAutoCheckCooldown      = 5.0;

@interface YXUpdateChecker ()
@property (nonatomic, assign) BOOL checking;
@property (nonatomic, assign) BOOL presenting;
@property (nonatomic, assign) NSTimeInterval lastAutoCheckTime;
@property (nonatomic, assign) BOOL finishObserverRegistered;
@property (nonatomic, weak) UIAlertController *visibleAlert;
@property (nonatomic, assign) BOOL waitingForHost;
@property (nonatomic, assign) BOOL forceUpdateLocked;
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

- (void)ensureFinishObserver {
    if (self.finishObserverRegistered) return;
    self.finishObserverRegistered = YES;
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleDownloadFinishedNotification:)
                                                 name:kYXDownloadFinishedNotification
                                               object:nil];
}

- (void)start {
    static dispatch_once_t startOnce;
    dispatch_once(&startOnce, ^{
        [self ensureFinishObserver];
        // 启动时先恢复上次强制更新的锁屏状态（若当前版本仍未达到目标版本），再发起云端检查
        [self enforcePersistedForceUpdateLockIfNeeded];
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
                    // 两次都失败或超时：普通情况自动检查静默跳过；手动检查给一句提示
                    // 但如果当前处于强制更新锁定状态，必须给出「重试」入口，避免用户被锁在下载页却无路可走
                    BOOL forceLocked = [self hasPendingForcedTarget];
                    if (manual && completion) {
                        completion(@"暂时无法连接更新服务，请稍后再试");
                    }
                    if (forceLocked && !manual) {
                        [self showForceRetryAlertWithTitle:@"需要更新后才能继续使用"
                                                   message:@"暂时无法连接更新服务，请检查网络后重试。"];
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

        NSMutableDictionary *result = [NSMutableDictionary dictionaryWithDictionary:@{
            @"latest_version": latest,
            @"minimum_version": @"0",
            @"force": @NO,
            @"enabled": @YES,
            @"download_url": [api[@"html_url"] isKindOfClass:NSString.class] ? api[@"html_url"] : @"",
            @"release_notes": [api[@"body"] isKindOfClass:NSString.class] ? api[@"body"] : @""
        }];
        NSArray *assets = [api[@"assets"] isKindOfClass:NSArray.class] ? api[@"assets"] : @[];
        for (NSDictionary *asset in assets) {
            if (![asset isKindOfClass:NSDictionary.class]) continue;
            NSString *assetName = [asset[@"name"] isKindOfClass:NSString.class] ? asset[@"name"] : @"";
            NSString *assetURL = [asset[@"browser_download_url"] isKindOfClass:NSString.class] ? asset[@"browser_download_url"] : @"";
            if (assetURL.length == 0 || ![assetName.lowercaseString hasSuffix:@".ipa"]) continue;
            result[@"ipa_url"] = assetURL;
            result[@"ipa_name"] = assetName;
            if ([asset[@"size"] respondsToSelector:@selector(longLongValue)]) result[@"ipa_size"] = @([asset[@"size"] longLongValue]);
            NSString *digest = [asset[@"digest"] isKindOfClass:NSString.class] ? asset[@"digest"] : @"";
            if (digest.length) {
                NSString *hex = digest;
                if ([hex.lowercaseString hasPrefix:@"sha256:"]) hex = [hex substringFromIndex:7];
                if (hex.length == 64) result[@"ipa_sha256"] = hex;
            }
            break;
        }
        completion(result);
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

#pragma mark - 强制更新锁定（持久化 + 切到下载页 + 禁用其他标签页）

- (NSString *)currentAppVersion {
    return [NSBundle mainBundle].infoDictionary[@"CFBundleShortVersionString"] ?: @"0";
}

- (UITabBarController *)rootTabBarController {
    UIWindow *keyWindow = nil;
    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        if (w.isKeyWindow) { keyWindow = w; break; }
    }
    UIViewController *root = keyWindow.rootViewController;
    if ([root isKindOfClass:UITabBarController.class]) return (UITabBarController *)root;
    // 个别时机 keyWindow 尚未切换完成时，回退到 AppDelegate 的 window
    id<UIApplicationDelegate> delegate = UIApplication.sharedApplication.delegate;
    if ([delegate isKindOfClass:YXAppDelegate.class]) {
        UIWindow *fallbackWindow = ((YXAppDelegate *)delegate).window;
        if ([fallbackWindow.rootViewController isKindOfClass:UITabBarController.class]) {
            return (UITabBarController *)fallbackWindow.rootViewController;
        }
    }
    return nil;
}

- (BOOL)hasPendingForcedTarget {
    NSString *target = [[NSUserDefaults standardUserDefaults] stringForKey:kYXForcedTargetVersionKey];
    if (target.length == 0) return NO;
    NSString *current = [self currentAppVersion];
    return [current compare:target options:NSNumericSearch] == NSOrderedAscending;
}

/// 应用或解除强制更新锁定：锁定时立即选中「下载」标签页并禁用底部标签栏点击，直到版本更新后才会解除
- (void)setForceUpdateLocked:(BOOL)locked {
    self.forceUpdateLocked = locked;
    UITabBarController *tab = [self rootTabBarController];
    if (!tab) return;
    if (locked) {
        tab.selectedIndex = 2; // 下载页
    }
    tab.tabBar.userInteractionEnabled = !locked;
    tab.tabBar.alpha = locked ? 0.55 : 1.0; // 灰显底部标签栏，明确提示当前已被锁定
}

- (void)activateForceUpdateLockForTargetVersion:(NSString *)targetVersion {
    if (targetVersion.length == 0) return;
    // 已有更高或相等的目标版本时不降低目标版本
    NSString *stored = [[NSUserDefaults standardUserDefaults] stringForKey:kYXForcedTargetVersionKey];
    if (stored.length && [stored compare:targetVersion options:NSNumericSearch] == NSOrderedDescending) {
        targetVersion = stored;
    }
    [[NSUserDefaults standardUserDefaults] setObject:targetVersion forKey:kYXForcedTargetVersionKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self setForceUpdateLocked:YES]; });
    } else {
        [self setForceUpdateLocked:YES];
    }
}

- (void)clearForceUpdateLock {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kYXForcedTargetVersionKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self setForceUpdateLocked:NO]; });
    } else {
        [self setForceUpdateLocked:NO];
    }
}

- (void)enforcePersistedForceUpdateLockIfNeeded {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self enforcePersistedForceUpdateLockIfNeeded]; });
        return;
    }
    NSString *target = [[NSUserDefaults standardUserDefaults] stringForKey:kYXForcedTargetVersionKey];
    if (target.length == 0) {
        // 没有持久化强制更新要求时确保标签栏处于可用状态
        if (self.forceUpdateLocked) [self setForceUpdateLocked:NO];
        return;
    }
    NSString *current = [self currentAppVersion];
    if ([current compare:target options:NSNumericSearch] != NSOrderedAscending) {
        // 当前版本已经达到或超过强制更新目标版本：解除锁定，恢复正常使用
        [self clearForceUpdateLock];
    } else {
        // 当前仍是旧版本（例如大退重进）：继续锁定在下载页
        [self setForceUpdateLocked:YES];
    }
}

- (BOOL)isForceUpdateLocked {
    return self.forceUpdateLocked;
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
        // 已经是最新版本：解除任何历史强制更新锁定，恢复正常使用
        [self enforcePersistedForceUpdateLockIfNeeded];
        if (manual && completion) completion(@"已是最新版本");
        return;
    }

    BOOL force = belowMin || [info[@"force"] boolValue];
    if (force) {
        // 强制更新：立即切到「下载」页并锁定底部标签栏，且在用户点击「立即更新」前就保持锁定，
        // 防止用户切到其他页面绕过更新；目标版本持久化，便于大退重进后继续锁定。
        NSString *target = latest.length ? latest : minVer;
        [self activateForceUpdateLockForTargetVersion:target];
    }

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
    // 正在展示同一个更新弹窗时直接跳过；如果弹窗已随父页面被系统收起，则重置状态避免以后再也弹不出来
    if (self.presenting) {
        if (self.visibleAlert && self.visibleAlert.presentingViewController != nil) return;
        self.presenting = NO;
        self.visibleAlert = nil;
    }

    // 开屏公益广告、用户协议等全屏页面还在展示时，不能把更新弹窗叠在它们上面：
    // 否则开屏倒计时结束 dismiss 时会把上层更新弹窗一起带走（表现为过几秒自动消失）。
    // 这里等根视图没有 presentedViewController 后再弹，弹窗挂在主 TabBar 上，不会随开屏一起关闭。
    UIViewController *host = [self hostControllerForPresentation];
    if (!host) {
        if (self.waitingForHost) return;
        self.waitingForHost = YES;
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            strongSelf.waitingForHost = NO;
            [strongSelf presentAlertWithInfo:info force:force current:current];
        });
        return;
    }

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
        weakSelf.visibleAlert = nil;
        // 等当前弹窗完全收起后再继续，避免「Presenting view controller」警告
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [weakSelf startUpdateDownloadWithInfo:info];
        });
    }]];

    if (!force) {
        [alert addAction:[UIAlertAction actionWithTitle:@"稍后再说"
                                                  style:UIAlertActionStyleCancel
                                                handler:^(UIAlertAction * _Nonnull action) {
            weakSelf.presenting = NO;
            weakSelf.visibleAlert = nil;
        }]];
    }

    self.presenting = YES;
    self.visibleAlert = alert;
    [host presentViewController:alert animated:YES completion:nil];
}

/// 只在根控制器没有任何模态页面时返回可承载弹窗的控制器（主 TabBar 当前选中页），
/// 避免把更新弹窗挂在开屏广告 / 用户协议等临时全屏页上被一起 dismiss。
- (UIViewController *)hostControllerForPresentation {
    UIWindow *keyWindow = nil;
    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        if (w.isKeyWindow) { keyWindow = w; break; }
    }
    UIViewController *root = keyWindow.rootViewController;
    if (!root) return nil;
    if (root.presentedViewController != nil) return nil;
    if ([root isKindOfClass:UITabBarController.class]) {
        UIViewController *selected = ((UITabBarController *)root).selectedViewController;
        if ([selected isKindOfClass:UINavigationController.class]) {
            UINavigationController *nav = (UINavigationController *)selected;
            return nav.topViewController ?: nav;
        }
        return selected ?: root;
    }
    if ([root isKindOfClass:UINavigationController.class]) {
        UINavigationController *nav = (UINavigationController *)root;
        return nav.topViewController ?: nav;
    }
    return root;
}

- (void)startUpdateDownloadWithInfo:(NSDictionary *)info {
    NSString *ipaURLStr = [info[@"ipa_url"] isKindOfClass:NSString.class] ? info[@"ipa_url"] : @"";
    NSURL *ipaURL = [NSURL URLWithString:ipaURLStr];
    BOOL validAsset = ipaURL && ipaURL.absoluteString.length > 0 &&
        ([ipaURL.scheme.lowercaseString isEqualToString:@"https"] || [ipaURL.scheme.lowercaseString isEqualToString:@"http"]);

    if (!validAsset) {
        // 清单里没有 ipa_url（如旧清单或 raw 清单字段不全）：匿名请求 GitHub Releases API 解析附件直链
        NSString *downloadURL = [info[@"download_url"] isKindOfClass:NSString.class] ? info[@"download_url"] : @"";
        if ([downloadURL.lowercaseString hasSuffix:@".ipa"] && [NSURL URLWithString:downloadURL].scheme.length > 0) {
            NSMutableDictionary *fixed = [info mutableCopy] ?: [NSMutableDictionary dictionary];
            fixed[@"ipa_url"] = downloadURL;
            [self startUpdateDownloadWithInfo:fixed];
            return;
        }
        if (!info[@"_resolvedFromAPI"]) {
            __weak typeof(self) weakSelf = self;
            [self fetchReleaseAPI:^(NSDictionary * _Nullable apiInfo) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (apiInfo[@"ipa_url"] && [apiInfo[@"ipa_url"] isKindOfClass:NSString.class]) {
                        NSMutableDictionary *merged = [info mutableCopy] ?: [NSMutableDictionary dictionary];
                        [apiInfo enumerateKeysAndObjectsUsingBlock:^(id key, id obj, BOOL *stop) {
                            if (![key isEqual:@"download_url"] || !merged[key]) merged[key] = obj;
                        }];
                        merged[@"_resolvedFromAPI"] = @YES;
                        [weakSelf startUpdateDownloadWithInfo:merged];
                    } else {
                        NSURL *url = [NSURL URLWithString:downloadURL];
                        if (url && url.scheme.length > 0) {
                            [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
                        } else {
                            [weakSelf showUpdateFailureAlertWithTitle:@"无法获取更新" message:@"版本清单没有提供安装包直链，请稍后重试。"];
                        }
                    }
                });
            }];
            return;
        }
        NSURL *url = [NSURL URLWithString:downloadURL];
        if (url && url.scheme.length > 0) {
            [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
        } else {
            [self showUpdateFailureAlertWithTitle:@"无法获取更新" message:@"版本清单没有提供安装包直链，请稍后重试。"];
        }
        return;
    }

    [self ensureFinishObserver];

    NSString *name = [info[@"ipa_name"] isKindOfClass:NSString.class] ? info[@"ipa_name"] : @"";
    if (name.length == 0) name = ipaURL.lastPathComponent;
    if (name.length == 0) name = @"SuiXinXia-unsigned.ipa";

    long long expectedSize = 0;
    id sizeObj = info[@"ipa_size"];
    if ([sizeObj respondsToSelector:@selector(longLongValue)]) {
        expectedSize = [sizeObj longLongValue];
    }

    // 同名更新包已经下过：不重复占用带宽，直接切到下载页提示
    NSString *existing = [[[YXDownloadManager shared] downloadDirectory] stringByAppendingPathComponent:name];
    if ([[NSFileManager defaultManager] fileExistsAtPath:existing]) {
        [self switchToDownloadsTab];
        YXShowToast([self topViewController], @"更新包已下载，可在下载页查看");
        return;
    }
    for (YXTask *t in [[YXDownloadManager shared].tasks copy]) {
        if ([t.source isEqualToString:kYXUpdateSourceLabel] &&
            (t.state == YXTaskStateQueued || t.state == YXTaskStateRunning || t.state == YXTaskStatePaused)) {
            [self switchToDownloadsTab];
            YXShowToast([self topViewController], @"更新包正在下载中，可在下载页查看进度");
            return;
        }
    }

    // 先探测直链：拿真实文件大小与是否支持 Range；totalBytes 为 0 时下载引擎不会拆多线程分片
    UIViewController *top = [self topViewController];
    YXShowToast(top, @"正在获取更新包直链…");
    __weak typeof(self) weakSelf = self;
    [[YXDownloadManager shared] probeURL:ipaURLStr completion:^(NSDictionary * _Nullable probe, NSString * _Nullable errorMessage) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) selfRef = weakSelf;
            if (!selfRef) return;
            if (!probe || errorMessage.length) {
                [selfRef showUpdateFailureAlertWithTitle:@"更新包下载失败"
                                                 message:[NSString stringWithFormat:@"无法连接安装包直链：%@\n请检查网络后重试。", errorMessage.length ? errorMessage : @"没有响应"]];
                return;
            }
            long long realSize = [probe[@"size"] isKindOfClass:NSNumber.class] ? [probe[@"size"] longLongValue] : 0;
            if (realSize <= 0) realSize = expectedSize;
            NSString *probeName = [probe[@"fileName"] isKindOfClass:NSString.class] ? probe[@"fileName"] : @"";
            NSString *finalName = (probeName.length && ![probeName isEqualToString:@"download"]) ? probeName : name;
            BOOL acceptsRanges = [probe[@"acceptsRanges"] isKindOfClass:NSNumber.class] ? [probe[@"acceptsRanges"] boolValue] : NO;

            NSString *shaRaw = [info[@"ipa_sha256"] isKindOfClass:NSString.class] ? (NSString *)info[@"ipa_sha256"] : @"";
            NSString *sha = [shaRaw lowercaseString];
            if (sha.length == 64) {
                NSMutableDictionary *map = [[[NSUserDefaults standardUserDefaults] dictionaryForKey:kYXPendingHashesKey] mutableCopy] ?: [NSMutableDictionary dictionary];
                map[finalName] = sha;
                [[NSUserDefaults standardUserDefaults] setObject:map forKey:kYXPendingHashesKey];
            }

            NSInteger threads = acceptsRanges ? YXDefaultDownloadThreads() : 1;
            [selfRef ensureFinishObserver];
            UIViewController *downloadsVC = [selfRef switchToDownloadsTab];
            YXTask *task = [[YXDownloadManager shared] startTaskWithURL:ipaURLStr
                                                              fileName:finalName
                                                            totalBytes:realSize
                                                                source:kYXUpdateSourceLabel
                                                               threads:threads
                                                              audioURL:nil
                                                             audioSize:0
                                                               headers:nil
                                                          audioHeaders:nil];
            YXShowToast(downloadsVC, [NSString stringWithFormat:@"已开始下载更新包（%ld 线程）", (long)task.threads]);
        });
    }];
}

- (UIViewController *)switchToDownloadsTab {
    UIWindow *keyWindow = nil;
    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        if (w.isKeyWindow) { keyWindow = w; break; }
    }
    UIViewController *root = keyWindow.rootViewController;
    if ([root isKindOfClass:UITabBarController.class]) {
        UITabBarController *tab = (UITabBarController *)root;
        tab.selectedIndex = 2;
        UIViewController *selected = tab.selectedViewController;
        if ([selected isKindOfClass:UINavigationController.class]) {
            return ((UINavigationController *)selected).topViewController ?: selected;
        }
        return selected ?: tab;
    }
    return [self topViewController];
}

- (void)handleDownloadFinishedNotification:(NSNotification *)note {
    id obj = note.object;
    if (![obj isKindOfClass:YXTask.class]) return;
    YXTask *task = (YXTask *)obj;
    if (![task.source isEqualToString:kYXUpdateSourceLabel]) return;

    dispatch_async(dispatch_get_main_queue(), ^{
        if (task.state == YXTaskStateCompleted) {
            [self verifyDownloadedUpdateTask:task];
        } else if (task.state == YXTaskStateFailed) {
            [self showUpdateFailureAlertWithTitle:@"更新包下载失败"
                                          message:(task.errorMessage.length ? task.errorMessage : @"请检查网络后重试，或重新点「检查更新」再点「立即更新」。")];
        }
    });
}

- (void)verifyDownloadedUpdateTask:(YXTask *)task {
    NSURL *fileURL = [[YXDownloadManager shared] localURLForTask:task];
    if (!fileURL) return;

    NSDictionary *map = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kYXPendingHashesKey];
    NSString *expected = map[task.fileName] ?: map[fileURL.lastPathComponent];
    expected = [expected isKindOfClass:NSString.class] ? expected.lowercaseString : @"";

    if (expected.length == 64) {
        NSString *actual = [self sha256OfFileAtPath:fileURL.path];
        if (actual.length == 64 && ![actual isEqualToString:expected]) {
            [[YXDownloadManager shared] deleteTask:task removeFile:YES];
            [self showUpdateFailureAlertWithTitle:@"更新包校验失败"
                                          message:@"安装包与版本清单的 SHA-256 不一致，已删除该文件。请稍后重新检查更新。"];
            return;
        }
    }

    [self showSimpleAlert:@"更新包已下载完成"
                  message:[NSString stringWithFormat:@"%@\n\n请到「下载」页点击该任务，选择「共享 / 用其他应用打开」，再用签名工具（ESign、SideStore、AltStore 等）安装。", task.fileName ?: @""]];
}

- (NSString *)sha256OfFileAtPath:(NSString *)path {
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!fh) return nil;
    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    while (YES) {
        @autoreleasepool {
            NSData *chunk = [fh readDataOfLength:1024 * 1024];
            if (chunk.length == 0) break;
            CC_SHA256_Update(&ctx, chunk.bytes, (CC_LONG)chunk.length);
        }
    }
    [fh closeFile];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, &ctx);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", digest[i]];
    }
    return hex;
}

/// 更新流程失败提示：普通更新给「知道了」；强制更新锁定状态下额外给「重试」并重新检查更新，
/// 避免用户被锁在下载页却没有任何继续操作的入口。
- (void)showUpdateFailureAlertWithTitle:(NSString *)title message:(NSString *)message {
    if (self.forceUpdateLocked || [self hasPendingForcedTarget]) {
        [self showForceRetryAlertWithTitle:title message:message];
    } else {
        [self showSimpleAlert:title message:message];
    }
}

- (void)showForceRetryAlertWithTitle:(NSString *)title message:(NSString *)message {
    UIViewController *host = [self hostControllerForPresentation];
    if (!host) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [weakSelf showForceRetryAlertWithTitle:title message:message];
        });
        return;
    }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title
                                                               message:message
                                                        preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [a addAction:[UIAlertAction actionWithTitle:@"重试"
                                          style:UIAlertActionStyleDefault
                                        handler:^(UIAlertAction * _Nonnull action) {
        weakSelf.presenting = NO;
        weakSelf.visibleAlert = nil;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [weakSelf checkForUpdatesManually:^(NSString * _Nullable msg) {
                if (msg.length) {
                    [weakSelf showForceRetryAlertWithTitle:title message:msg];
                }
            }];
        });
    }]];
    self.presenting = YES;
    self.visibleAlert = a;
    [host presentViewController:a animated:YES completion:nil];
}

- (void)showSimpleAlert:(NSString *)title message:(NSString *)message {
    UIViewController *top = [self topViewController];
    if (!top || top.presentedViewController) {
        // 正在切换弹窗时稍后再试
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self showSimpleAlert:title message:message];
        });
        return;
    }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title
                                                               message:message
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleCancel handler:nil]];
    [top presentViewController:a animated:YES completion:nil];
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
