//
//  YXHeadlessWebView.m
//  随心下 —— 无界面 WKWebView（iOS 15+）
//  说明：WebView 挂在 key window 上（1×1、近乎透明），否则 iOS 会节流后台 WebView 的 JS 定时器。
//  所有 WKWebView 操作都在主线程完成；调用方线程用信号量等待结果。
//

#import "YXHeadlessWebView.h"
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

@interface YXHWRunner : NSObject <WKNavigationDelegate>
@property (nonatomic, strong) WKWebView *webView;
@property (nonatomic, copy) NSString *readyCheckJS;
@property (nonatomic, copy) NSString *extractJS;
@property (nonatomic, assign) NSTimeInterval timeout;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, strong) NSDate *deadline;
@property (nonatomic, assign) BOOL finishing;
@property (nonatomic, assign) BOOL extracting;
@property (nonatomic, copy) void (^completion)(NSString *_Nullable result);
@property (nonatomic, copy) NSString *result;
@end

static YXHWRunner *gHWRunner = nil;   // 保活：与 Swift 的 keepAlive 一致

@implementation YXHWRunner

- (UIWindow *)keyWindow {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                if (w.isKeyWindow) return w;
            }
        }
    }
    return nil;
}

- (void)startWithURL:(NSString *)url userAgent:(NSString *)userAgent documentStartJS:(NSArray<NSString *> *)scripts {
    NSURL *target = [NSURL URLWithString:url ?: @""];
    if (!target) { [self finishWith:nil]; return; }
    WKWebViewConfiguration *config = [WKWebViewConfiguration new];
    config.websiteDataStore = [WKWebsiteDataStore nonPersistentDataStore];
    config.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeAll;
    for (NSString *script in scripts ?: @[]) {
        WKUserScript *us = [[WKUserScript alloc] initWithSource:script injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:NO];
        [config.userContentController addUserScript:us];
    }
    WKWebView *webView = [[WKWebView alloc] initWithFrame:CGRectMake(0, 0, 390, 844) configuration:config];
    webView.customUserAgent = userAgent;
    webView.alpha = 0.01;
    webView.userInteractionEnabled = NO;
    webView.navigationDelegate = self;
    self.webView = webView;
    UIWindow *window = [self keyWindow];
    if (window) {
        webView.frame = CGRectMake(0, 0, 1, 1);
        [window insertSubview:webView atIndex:0];
    }
    [webView loadRequest:[NSURLRequest requestWithURL:target]];
    self.deadline = [NSDate dateWithTimeIntervalSinceNow:self.timeout];
    self.timer = [NSTimer scheduledTimerWithTimeInterval:0.6 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    // 全局兜底：超时 + 5 秒后无论如何结束，避免调用方线程永久阻塞
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(self.timeout + 5.0) * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf && !strongSelf.finishing) [strongSelf finishWith:nil];
    });
}

- (void)evaluate:(NSString *)script completion:(void (^)(NSString *result))completion {
    WKWebView *webView = self.webView;
    if (!webView) { completion(nil); return; }
    [webView evaluateJavaScript:script completionHandler:^(id result, NSError *error) {
        NSString *s = [result isKindOfClass:[NSString class]] ? result : nil;
        completion(s);
    }];
}

- (void)tick {
    if (self.finishing || self.extracting) return;
    if (!self.webView) { [self finishWith:nil]; return; }
    if ([[NSDate date] timeIntervalSinceDate:self.deadline] >= 0) {
        [self beginExtract];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [self evaluate:self.readyCheckJS completion:^(NSString *result) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.finishing || strongSelf.extracting) return;
        if ([result isEqualToString:@"true"]) [strongSelf beginExtract];
    }];
}

- (void)beginExtract {
    if (self.extracting || self.finishing) return;
    self.extracting = YES;
    [self.timer invalidate];
    self.timer = nil;
    __weak typeof(self) weakSelf = self;
    // 就绪后再等一拍，让图集懒加载的其余图片补齐
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.finishing) return;
        NSString *script = [NSString stringWithFormat:@"JSON.stringify(%@)", strongSelf.extractJS ?: @"null"];
        [strongSelf evaluate:script completion:^(NSString *result) {
            [strongSelf finishWith:result];
        }];
    });
}

- (void)finishWith:(NSString *)result {
    if (self.finishing) return;
    self.finishing = YES;
    self.result = result;
    [self.timer invalidate];
    self.timer = nil;
    [self.webView stopLoading];
    self.webView.navigationDelegate = nil;
    [self.webView removeFromSuperview];
    self.webView = nil;
    void (^completion)(NSString *) = self.completion;
    self.completion = nil;
    gHWRunner = nil;
    if (completion) completion(result);
}

@end

@implementation YXHeadlessWebView

+ (NSString *)loadAndExtractURL:(NSString *)url
                      userAgent:(NSString *)userAgent
                   readyCheckJS:(NSString *)readyCheckJS
                      extractJS:(NSString *)extractJS
                documentStartJS:(NSArray<NSString *> *)documentStartJS
                        timeout:(NSTimeInterval)timeout {
    NSTimeInterval limit = timeout > 0 ? timeout : 30;
    if (![NSThread isMainThread]) {
        __block NSString *output = nil;
        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_main_queue(), ^{
            YXHWRunner *runner = [YXHWRunner new];
            runner.readyCheckJS = readyCheckJS;
            runner.extractJS = extractJS;
            runner.timeout = limit;
            runner.completion = ^(NSString *result) {
                output = result;
                dispatch_semaphore_signal(sem);
            };
            gHWRunner = runner;
            [runner startWithURL:url userAgent:userAgent documentStartJS:documentStartJS];
        });
        dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
        return output;
    }
    // 主线程调用：用嵌套 runloop 等待（避免死锁）
    __block NSString *output = nil;
    __block BOOL done = NO;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    YXHWRunner *runner = [YXHWRunner new];
    runner.readyCheckJS = readyCheckJS;
    runner.extractJS = extractJS;
    runner.timeout = limit;
    runner.completion = ^(NSString *result) {
        output = result;
        done = YES;
        dispatch_semaphore_signal(sem);
    };
    gHWRunner = runner;
    [runner startWithURL:url userAgent:userAgent documentStartJS:documentStartJS];
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:limit + 6.0];
    while (!done && [[NSDate date] compare:until] == NSOrderedAscending) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    }
    dispatch_semaphore_wait(sem, DISPATCH_TIME_NOW);
    return output;
}

@end