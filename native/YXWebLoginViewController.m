//
//  YXWebLoginViewController.m
//  随心下 —— 网页登录（移植自云析 iOS 的 WebLoginView.swift / WebLoginController）
//  v2.1：只在离开登录页后才自动抓取；凭证带去重冷却；校验不通过不保存、不退出（修小红书未登录被误判登录成功）
//

#import "YXWebLoginViewController.h"
#import "YXHTTP.h"
#import "YXAccountStore.h"
#import "YXAccountLoginUI.h"
#import "YXMusicAccount.h"
#import "YXModels.h"
#import "YXUtil.h"
#import "YXUI.h"
#import <WebKit/WebKit.h>

@interface YXWebLoginViewController () <WKNavigationDelegate>
@property (nonatomic, assign) BOOL isVideo;
@property (nonatomic, assign) NSInteger platform;
@property (nonatomic, copy) NSString *musicSource;
@property (nonatomic, copy) NSString *displayName;
@property (nonatomic, copy) NSString *loginURL;
@property (nonatomic, copy) NSString *cookieDomain;
@property (nonatomic, copy) NSArray<NSString *> *requiredCookies;
@property (nonatomic, copy) NSString *loginScript;
@property (nonatomic, copy) NSString *loginUA;

@property (nonatomic, strong) WKWebView *webView;
@property (nonatomic, strong) UIProgressView *progressView;
@property (nonatomic, strong) UIView *bottomBar;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) NSTimer *poller;
@property (nonatomic, assign) BOOL done;
@property (nonatomic, assign) BOOL checking;
@property (nonatomic, assign) BOOL observing;
@property (nonatomic, assign) BOOL usesDesktopViewport;
@property (nonatomic, copy) NSString *lastTriedCredential;
@property (nonatomic, assign) NSTimeInterval lastTryTime;
@end

@implementation YXWebLoginViewController

- (instancetype)initWithIsVideo:(BOOL)isVideo platform:(NSInteger)platform {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _isVideo = isVideo;
        _platform = platform;
        if (isVideo) {
            YXVideoPlatform p = (YXVideoPlatform)platform;
            _displayName = YXVideoPlatformName(p);
            _loginURL = YXVideoPlatformLoginURL(p) ?: @"";
            _cookieDomain = YXVideoPlatformCookieDomain(p);
            _requiredCookies = YXVideoPlatformRequiredCookies(p);
            _loginUA = YXUserAgentChrome;
            _loginScript = @"";
        } else {
            YXSharePlatform p = (YXSharePlatform)platform;
            _displayName = YXSharePlatformName(p);
            _loginURL = YXSharePlatformLoginURL(p) ?: @"";
            _cookieDomain = YXSharePlatformCookieDomain(p);
            _requiredCookies = YXSharePlatformRequiredCookies(p);
            _loginUA = YXSharePlatformLoginUA(p);
            _loginScript = YXSharePlatformLoginScript(p) ?: @"";
        }
    }
    return self;
}

- (instancetype)initWithMusicSource:(NSString *)source {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _musicSource = [source copy];
        _isVideo = NO;
        _platform = 0;
        NSDictionary *cfg = @{};
        for (NSDictionary *item in YXMusicAccountPlatforms()) {
            if ([item[@"id"] isEqualToString:source ?: @""]) { cfg = item; break; }
        }
        _displayName = cfg[@"name"] ?: @"音乐平台";
        _loginURL = cfg[@"loginURL"] ?: @"";
        _cookieDomain = cfg[@"domain"] ?: @"";
        NSString *req = cfg[@"required"] ?: @"";
        _requiredCookies = req.length ? @[req] : @[];
        _loginUA = YXUserAgentChrome;
        _loginScript = @"";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.title = [@"登录" stringByAppendingString:self.displayName];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"取消" style:UIBarButtonItemStylePlain target:self action:@selector(onCancel)];
    __weak typeof(self) weakSelf = self;
    UIAction *reload = [UIAction actionWithTitle:@"刷新页面" image:[UIImage systemImageNamed:@"arrow.clockwise"] identifier:nil handler:^(UIAction *a) {
        [weakSelf.webView reload];
    }];
    UIAction *manual = [UIAction actionWithTitle:@"手动填写 Cookie" image:[UIImage systemImageNamed:@"keyboard"] identifier:nil handler:^(UIAction *a) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        void (^done)(void) = ^{
            if (s.onLoggedIn) s.onLoggedIn();
            [s leave];
        };
        if (s.musicSource.length) {
            YXMusicPresentManualCookieLogin(s, s.musicSource, done);
        } else {
            YXPresentManualCookieLogin(s, s.isVideo, s.platform, done);
        }
    }];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis.circle"]
                                                                           menu:[UIMenu menuWithChildren:@[reload, manual]]];

    WKWebViewConfiguration *config = [WKWebViewConfiguration new];
    config.websiteDataStore = [WKWebsiteDataStore nonPersistentDataStore];
    // 桌面 UA 的登录页（百度/迅雷/夸克/UC/115/123/小红书等）统一按 1280 桌面宽度渲染：
    // 页面自带的 width=device-width 会让桌面版布局溢出屏幕，导致看不到/点不到登录按钮；固定 1280 后 WebView 自动缩放整页可见，且可双指放大。
    self.usesDesktopViewport = [self.loginUA isEqualToString:YXUserAgentChrome];
    if (self.usesDesktopViewport) {
        NSString *js = @"(function(){try{var c='width=1280, user-scalable=yes, maximum-scale=5.0';var m=document.querySelector('meta[name=\"viewport\"]');if(!m){m=document.createElement('meta');m.name='viewport';(document.head||document.documentElement).appendChild(m);}m.setAttribute('content',c);}catch(e){}})()";
        [config.userContentController addUserScript:[[WKUserScript alloc] initWithSource:js
                                                                       injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                                                                    forMainFrameOnly:YES]];
        [config.userContentController addUserScript:[[WKUserScript alloc] initWithSource:js
                                                                       injectionTime:WKUserScriptInjectionTimeAtDocumentEnd
                                                                    forMainFrameOnly:YES]];
    }
    self.webView = [[WKWebView alloc] initWithFrame:CGRectZero configuration:config];
    self.webView.translatesAutoresizingMaskIntoConstraints = NO;
    self.webView.navigationDelegate = self;
    self.webView.allowsBackForwardNavigationGestures = YES;
    self.webView.customUserAgent = self.loginUA;
    [self.view addSubview:self.webView];

    self.progressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleBar];
    self.progressView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.progressView];

    self.bottomBar = [UIView new];
    self.bottomBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.bottomBar.backgroundColor = [UIColor secondarySystemBackgroundColor];
    [self.view addSubview:self.bottomBar];

    self.statusLabel = [UILabel new];
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusLabel.text = @"在页面完成登录，成功后自动识别并保存";
    self.statusLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.statusLabel.textColor = [UIColor secondaryLabelColor];
    self.statusLabel.numberOfLines = 2;
    [self.bottomBar addSubview:self.statusLabel];

    UIButton *doneButton = [UIButton buttonWithType:UIButtonTypeSystem];
    doneButton.translatesAutoresizingMaskIntoConstraints = NO;
    [doneButton setTitle:@"我已登录" forState:UIControlStateNormal];
    [doneButton setTitleColor:YXAccentColor() forState:UIControlStateNormal];
    doneButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    doneButton.backgroundColor = [YXAccentColor() colorWithAlphaComponent:0.12];
    doneButton.contentEdgeInsets = UIEdgeInsetsMake(9, 16, 9, 16);
    doneButton.layer.cornerRadius = 16;
    [doneButton addTarget:self action:@selector(onForceCapture) forControlEvents:UIControlEventTouchUpInside];
    [doneButton setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.bottomBar addSubview:doneButton];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.webView.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [self.webView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.webView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.webView.bottomAnchor constraintEqualToAnchor:self.bottomBar.topAnchor],

        [self.progressView.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [self.progressView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.progressView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],

        [self.bottomBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.bottomBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.bottomBar.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [self.statusLabel.topAnchor constraintEqualToAnchor:self.bottomBar.topAnchor constant:12],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:self.bottomBar.leadingAnchor constant:16],
        [self.statusLabel.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12],

        [doneButton.centerYAnchor constraintEqualToAnchor:self.statusLabel.centerYAnchor],
        [doneButton.leadingAnchor constraintEqualToAnchor:self.statusLabel.trailingAnchor constant:10],
        [doneButton.trailingAnchor constraintEqualToAnchor:self.bottomBar.trailingAnchor constant:-16],
    ]];

    [self.webView addObserver:self forKeyPath:@"estimatedProgress" options:NSKeyValueObservingOptionNew context:nil];
    self.observing = YES;

    NSURL *url = [NSURL URLWithString:self.loginURL];
    if (url) {
        [self.webView loadRequest:[NSURLRequest requestWithURL:url]];
    } else {
        [self setStatus:@"该平台没有网页登录入口"];
    }
    self.poller = [NSTimer scheduledTimerWithTimeInterval:1.5 target:self selector:@selector(onPoll) userInfo:nil repeats:YES];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.isMovingFromParentViewController || self.isBeingDismissed) [self stopPolling];
}

- (void)dealloc {
    [self stopPolling];
    if (self.observing) {
        @try { [self.webView removeObserver:self forKeyPath:@"estimatedProgress"]; } @catch (__unused NSException *e) {}
        self.observing = NO;
    }
}

- (void)stopPolling {
    [self.poller invalidate];
    self.poller = nil;
    self.webView.navigationDelegate = nil;
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if ([keyPath isEqualToString:@"estimatedProgress"]) {
        self.progressView.progress = (float)self.webView.estimatedProgress;
        self.progressView.hidden = self.webView.estimatedProgress >= 1.0;
    }
}

- (void)setStatus:(NSString *)text {
    self.statusLabel.text = text ?: @"";
}

#pragma mark - 交互

- (void)onCancel {
    [self stopPolling];
    [self leave];
}

- (void)onForceCapture {
    [self captureForce:YES];
}

- (void)onPoll {
    [self captureForce:NO];
}

- (void)leave {
    self.done = YES;
    if (self.navigationController && self.navigationController.viewControllers.firstObject != self) {
        [self.navigationController popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    // 部分页面加载后会用脚本重写 viewport（如百度/迅雷/123），加载完成后再强制一次桌面视口
    if (self.usesDesktopViewport) {
        NSString *js = @"(function(){try{var c='width=1280, user-scalable=yes, maximum-scale=5.0';var m=document.querySelector('meta[name=\"viewport\"]');if(!m){m=document.createElement('meta');m.name='viewport';(document.head||document.documentElement).appendChild(m);}m.setAttribute('content',c);}catch(e){}})()";
        [webView evaluateJavaScript:js completionHandler:nil];
    }
    [self captureForce:NO];
}

#pragma mark - 抓取登录态

/// 当前网页是否还停留在「登录页」（域名带 passport./login.，或路径带 /login、/signin）
/// 自动抓取只在离开登录页之后才尝试，避免页面刚打开、用户还没登录就被拿去校验甚至误判。
- (BOOL)isOnLoginPage {
    NSString *url = [[self.webView.URL absoluteString] lowercaseString] ?: @"";
    if (url.length == 0) return YES;
    if ([url containsString:@"passport."] || [url containsString:@"//login."] || [url containsString:@"/login"] || [url containsString:@"/signin"]) return YES;
    return NO;
}

/// 同一份凭证 6 秒内不重复提交校验（防止轮询把接口打爆，也避免重复弹「校验未通过」）
- (BOOL)shouldTryCredential:(NSString *)credential force:(BOOL)force {
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (!force && self.lastTriedCredential && [self.lastTriedCredential isEqualToString:credential] && (now - self.lastTryTime) < 6.0) return NO;
    self.lastTriedCredential = credential ?: @"";
    self.lastTryTime = now;
    return YES;
}

- (void)captureForce:(BOOL)force {
    if (self.done || self.checking) return;
    // 自动抓取：还停在登录页就先不动（用户完成登录后页面会跳走，didFinishNavigation / 轮询会再触发）
    if (!force && [self isOnLoginPage]) return;
    if (self.loginScript.length) {
        // 凭证在页面 localStorage 里（迅雷网页版）：读出来的整段 JSON 就是要保存的登录态
        __weak typeof(self) weakSelf = self;
        [self.webView evaluateJavaScript:self.loginScript completionHandler:^(id result, NSError *error) {
            NSString *value = [result isKindOfClass:[NSString class]] ? result : @"";
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s || s.done || s.checking) return;
                if (value.length == 0) {
                    if (force) [s setStatus:@"还没有拿到登录信息，请先完成登录"];
                    return;
                }
                if (![s shouldTryCredential:value force:force]) return;
                [s finishWithCredential:value force:force];
            });
        }];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [self.webView.configuration.websiteDataStore.httpCookieStore getAllCookies:^(NSArray<NSHTTPCookie *> *cookies) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s || s.done || s.checking) return;
            NSString *domain = s.cookieDomain ?: @"";
            NSMutableArray<NSHTTPCookie *> *relevant = [NSMutableArray array];
            NSMutableSet<NSString *> *names = [NSMutableSet set];
            for (NSHTTPCookie *c in cookies) {
                NSString *d = c.domain ?: @"";
                if (domain.length == 0 || [d hasSuffix:domain] || [d hasSuffix:[@"." stringByAppendingString:domain]]) {
                    [relevant addObject:c];
                    if (c.name.length) [names addObject:c.name];
                }
            }
            BOOL ready = YES;
            for (NSString *required in s.requiredCookies) {
                if (![names containsObject:required]) { ready = NO; break; }
            }
            if (!ready && !force) return;
            if (relevant.count == 0) {
                if (force) [s setStatus:@"还没有拿到登录信息，请先完成登录"];
                return;
            }
            NSMutableArray<NSString *> *parts = [NSMutableArray array];
            for (NSHTTPCookie *c in relevant) [parts addObject:[NSString stringWithFormat:@"%@=%@", c.name, c.value ?: @""]];
            NSString *credential = [parts componentsJoinedByString:@"; "];
            if (![s shouldTryCredential:credential force:force]) return;
            [s finishWithCredential:credential force:force];
        });
    }];
}

- (void)finishWithCredential:(NSString *)credential force:(BOOL)force {
    self.checking = YES;
    [self setStatus:@"正在校验登录状态…"];
    __weak typeof(self) weakSelf = self;
    void (^handle)(NSString *, NSError *) = ^(NSString *nickname, NSError *error) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        s.checking = NO;
        if (nickname != nil) {
            s.done = YES;
            [s stopPolling];
            if (s.onLoggedIn) s.onLoggedIn();
            [s leave];
        } else {
            // 未通过校验：绝不保存、绝不自动退出
            if (force) {
                NSString *detail = (error && error.localizedDescription.length) ? error.localizedDescription : @"当前会话还没有登录（游客 Cookie 不算登录），请先在页面完成登录";
                [s setStatus:[@"校验未通过：" stringByAppendingString:detail]];
            } else {
                [s setStatus:@"尚未登录，登录成功后会自动识别并保存"];
            }
        }
    };
    if (self.musicSource.length) {
        YXMusicValidateAndSaveAccount(self.musicSource, credential, handle);
    } else {
        YXValidateAndSaveAccount(self.isVideo, self.platform, credential, handle);
    }
}

@end