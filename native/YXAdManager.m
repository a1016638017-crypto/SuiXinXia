//
//  YXAdManager.m
//  随心下 —— 开屏公益广告
//
//  轮播规则：第 1 次开屏展示「全国优秀广播电视公益广告作品库」随机海报，
//            第 2 次展示「宝贝回家公益寻亲」随机寻亲信息，第 3 次全国文明库，第 4 次宝贝回家……
//            交替序号持久化在 NSUserDefaults，重启 App 继续交替。
//  全部为全屏展示（覆盖刘海与底部安全区），右上角「跳过 N」3 秒倒计时自动跳过。
//

#import "YXAdManager.h"
#import <QuartzCore/QuartzCore.h>

#if __has_include("YXAdSecret.h")
#import "YXAdSecret.h"
#else
static inline NSString *YXAdTokenString(void) { return @""; }
#endif

static NSString *const kYXKeyAdEnabled = @"gyggAdEnabled";
static NSString *const kYXKeySplashIndex = @"gyggSplashIndex";
static NSString *const kYXKeyLastApiCall = @"gyggLastBaobeiApiCall";
static NSString *const kYXKeyLastPosterURL = @"gyggLastPosterURL";
static NSString *const kYXAdUserAgent = @"Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1";
static NSString *const kYXBaobeiAPI = @"https://api.istero.com/resource/v1/baby/come/home";
static NSTimeInterval const kYXAdPosterSeconds = 3.0;
static NSTimeInterval const kYXAdBaobeiSeconds = 5.0;
static NSTimeInterval const kYXAdFetchTimeout = 6.0;
static NSTimeInterval const kYXBaobeiMinInterval = 1.3;

BOOL YXAdEnabled(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults objectForKey:kYXKeyAdEnabled] == nil) return YES;   // 默认开启
    return [defaults boolForKey:kYXKeyAdEnabled];
}

void YXAdSetEnabled(BOOL enabled) {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:kYXKeyAdEnabled];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

#pragma mark - 通用工具

static UIImage * _Nullable YXAdImageFromData(NSData *data) {
    if (data.length < 12) return nil;
    const unsigned char *b = data.bytes;
    BOOL isJPEG = (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF);
    BOOL isPNG = (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47);
    BOOL isGIF = (b[0] == 'G' && b[1] == 'I' && b[2] == 'F');
    BOOL isWEBP = (b[0] == 'R' && b[1] == 'I' && b[2] == 'F' && b[3] == 'F' && b[8] == 'W' && b[9] == 'E' && b[10] == 'B' && b[11] == 'P');
    if (!(isJPEG || isPNG || isGIF || isWEBP)) return nil;
    return [UIImage imageWithData:data];
}

static NSURLRequest *YXAdRequestWithURL(NSURL *url) {
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.timeoutInterval = kYXAdFetchTimeout;
    req.cachePolicy = NSURLRequestReloadIgnoringLocalAndRemoteCacheData;
    [req setValue:kYXAdUserAgent forHTTPHeaderField:@"User-Agent"];
    [req setValue:@"no-cache" forHTTPHeaderField:@"Cache-Control"];
    return req;
}

static NSString *YXAdCacheDirectory(void) {
    NSString *caches = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES) firstObject];
    NSString *dir = [caches stringByAppendingPathComponent:@"YXAd"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

#pragma mark - 全国文明库海报

static NSArray<NSDictionary *> *YXAdBundledPosters(void) {
    static NSArray<NSDictionary *> *posters = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableArray<NSDictionary *> *list = [NSMutableArray array];
        NSString *path = [[NSBundle mainBundle] pathForResource:@"wenming_posters" ofType:@"json"];
        NSData *data = path.length ? [NSData dataWithContentsOfFile:path] : nil;
        id root = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if ([root isKindOfClass:[NSDictionary class]]) {
            id arr = root[@"posters"];
            if ([arr isKindOfClass:[NSArray class]]) {
                for (id item in (NSArray *)arr) {
                    if (![item isKindOfClass:[NSDictionary class]]) continue;
                    id img = item[@"img"];
                    if ([img isKindOfClass:[NSString class]] && [img length] > 0) [list addObject:item];
                }
            }
        }
        posters = [list copy];
    });
    return posters;
}

static NSString *YXAdCachePath(void) {
    return [YXAdCacheDirectory() stringByAppendingPathComponent:@"last_poster.img"];
}

static void YXAdTryCandidate(NSArray<NSURL *> *candidates, NSUInteger index, NSData * _Nullable cached, void (^done)(NSData * _Nullable data)) {
    if (index >= candidates.count) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(cached); });
        return;
    }
    NSURL *url = candidates[index];
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:YXAdRequestWithURL(url) completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (!error && data.length > 0 && YXAdImageFromData(data) != nil) {
            [data writeToFile:YXAdCachePath() atomically:YES];
            NSString *urlString = url.absoluteString ?: @"";
            if (urlString.length) {
                [[NSUserDefaults standardUserDefaults] setObject:urlString forKey:kYXKeyLastPosterURL];
                [[NSUserDefaults standardUserDefaults] synchronize];
            }
            dispatch_async(dispatch_get_main_queue(), ^{ done(data); });
            return;
        }
        YXAdTryCandidate(candidates, index + 1, cached, done);
    }];
    [task resume];
}

static void YXAdLoadAdImage(void (^done)(NSData * _Nullable data)) {
    NSData *cached = [NSData dataWithContentsOfFile:YXAdCachePath()];
    if (cached.length > 0 && YXAdImageFromData(cached) == nil) cached = nil;

    NSArray<NSDictionary *> *posters = YXAdBundledPosters();
    if (posters.count == 0) { dispatch_async(dispatch_get_main_queue(), ^{ done(cached); }); return; }

    NSString *lastURL = [[NSUserDefaults standardUserDefaults] stringForKey:kYXKeyLastPosterURL] ?: @"";
    NSString *lastTitle = @"";
    if (lastURL.length) {
        for (NSDictionary *poster in posters) {
            if ([poster[@"img"] isEqual:lastURL]) { lastTitle = poster[@"title"] ?: @""; break; }
        }
    }

    // 按标题/系列分组后等概率抽取，避免某组图片数量多就被反复抽中；再排除上一次展示的系列
    NSMutableDictionary<NSString *, NSMutableArray<NSDictionary *> *> *groups = [NSMutableDictionary dictionary];
    for (NSDictionary *poster in posters) {
        NSString *title = [poster[@"title"] isKindOfClass:[NSString class]] ? poster[@"title"] : @"";
        NSString *key = title.length ? title : (poster[@"img"] ?: @"");
        if (key.length == 0) continue;
        NSMutableArray *arr = groups[key];
        if (!arr) { arr = [NSMutableArray array]; groups[key] = arr; }
        [arr addObject:poster];
    }
    NSMutableArray<NSString *> *keys = [[groups allKeys] mutableCopy];
    if (keys.count > 1 && lastTitle.length) [keys removeObject:lastTitle];
    if (keys.count == 0) keys = [[groups allKeys] mutableCopy];
    // Fisher-Yates 洗牌
    for (NSUInteger i = keys.count; i > 1; i--) {
        NSUInteger j = arc4random_uniform((uint32_t)i);
        [keys exchangeObjectAtIndex:(i - 1) withObjectAtIndex:j];
    }

    NSMutableArray<NSURL *> *candidates = [NSMutableArray array];
    NSUInteger pickGroups = MIN((NSUInteger)4, keys.count);
    for (NSUInteger i = 0; i < pickGroups; i++) {
        NSArray<NSDictionary *> *group = groups[keys[i]];
        if (group.count == 0) continue;
        NSMutableArray<NSDictionary *> *eligible = [group mutableCopy];
        if (eligible.count > 1 && lastURL.length) {
            [eligible filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *poster, NSDictionary *bindings) {
                return ![poster[@"img"] isEqual:lastURL];
            }]];
        }
        if (eligible.count == 0) eligible = [group mutableCopy];
        NSDictionary *poster = eligible[arc4random_uniform((uint32_t)eligible.count)];
        NSURL *u = [NSURL URLWithString:poster[@"img"]];
        if (u && ![candidates containsObject:u]) [candidates addObject:u];
    }
    if (candidates.count == 0) { dispatch_async(dispatch_get_main_queue(), ^{ done(cached); }); return; }
    YXAdTryCandidate(candidates, 0, cached, done);
}

#pragma mark - 宝贝回家公益寻亲接口

/// 清理旧版本可能留在磁盘上的寻亲信息/照片缓存（隐私最小化：寻亲内容只在当前内存展示，不落盘）
static void YXAdPurgeLegacyBaobeiCache(void) {
    NSString *dir = YXAdCacheDirectory();
    [[NSFileManager defaultManager] removeItemAtPath:[dir stringByAppendingPathComponent:@"last_baobei.json"] error:nil];
    [[NSFileManager defaultManager] removeItemAtPath:[dir stringByAppendingPathComponent:@"last_baobei_photo.img"] error:nil];
}

/// 从接口取一条随机寻亲信息（data 字典包含 information / contact）
/// 免费账号 QPS 很低：两次请求至少间隔 1.3 秒，遇到 429 等 2 秒自动重试（最多 3 次）
static void YXBaobeiFetchRecord(void (^done)(NSDictionary * _Nullable data)) {
    NSString *token = YXAdTokenString();
    if (token.length == 0) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil); });
        return;
    }
    static dispatch_queue_t q;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        q = dispatch_queue_create("com.suixinxia.baobei.api", DISPATCH_QUEUE_SERIAL);
    });
    dispatch_async(q, ^{
        NSUserDefaults *defs = [NSUserDefaults standardUserDefaults];
        double last = [defs doubleForKey:kYXKeyLastApiCall];
        double wait = kYXBaobeiMinInterval - ([[NSDate date] timeIntervalSince1970] - last);
        if (wait > 0) [NSThread sleepForTimeInterval:wait];

        for (NSInteger attempt = 0; attempt < 3; attempt++) {
            NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:kYXBaobeiAPI]];
            req.timeoutInterval = 10.0;
            req.HTTPMethod = @"GET";
            [req setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
            [req setValue:kYXAdUserAgent forHTTPHeaderField:@"User-Agent"];
            [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];

            [defs setDouble:[[NSDate date] timeIntervalSince1970] forKey:kYXKeyLastApiCall];
            __block NSData *respData = nil;
            __block NSInteger statusCode = 0;
            __block BOOL finished = NO;
            NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                respData = data;
                if ([response isKindOfClass:[NSHTTPURLResponse class]]) statusCode = ((NSHTTPURLResponse *)response).statusCode;
                finished = YES;
            }];
            [task resume];
            while (!finished) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];

            if (statusCode == 429 && attempt < 2) {
                [NSThread sleepForTimeInterval:2.0];
                [defs setDouble:[[NSDate date] timeIntervalSince1970] forKey:kYXKeyLastApiCall];
                continue;
            }
            NSDictionary *root = respData.length ? [NSJSONSerialization JSONObjectWithData:respData options:0 error:nil] : nil;
            if (statusCode == 200 && [root isKindOfClass:[NSDictionary class]]) {
                id code = root[@"code"];
                id data = root[@"data"];
                if ([code respondsToSelector:@selector(integerValue)] && [code integerValue] == 200 &&
                    [data isKindOfClass:[NSDictionary class]]) {
                    NSDictionary *d = (NSDictionary *)data;
                    if ([d[@"information"] isKindOfClass:[NSDictionary class]]) {
                        [[NSUserDefaults standardUserDefaults] synchronize];
                        dispatch_async(dispatch_get_main_queue(), ^{ done(d); });
                        return;
                    }
                }
            }
            break;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil); });
    });
}

static BOOL statusOK(NSURLResponse *response);

static NSString *YXAdTrimmed(id value) {
    if ([value isKindOfClass:[NSString class]]) {
        return [(NSString *)value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
    if ([value isKindOfClass:[NSNumber class]]) return [(NSNumber *)value stringValue];
    return @"";
}

static NSString *YXAdCleanPlace(id value) {
    NSString *s = YXAdTrimmed(value);
    s = [s stringByReplacingOccurrencesOfString:@"," withString:@" "];
    s = [s stringByReplacingOccurrencesOfString:@"，" withString:@" "];
    s = [s stringByReplacingOccurrencesOfString:@"、" withString:@" "];
    NSArray<NSString *> *parts = [s componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableArray<NSString *> *kept = [NSMutableArray array];
    for (NSString *p in parts) if (p.length) [kept addObject:p];
    NSString *joined = [kept componentsJoinedByString:@" "];
    return joined.length ? joined : @"不详";
}

#pragma mark - 开屏界面

typedef NS_ENUM(NSInteger, YXSplashAdKind) {
    YXSplashAdKindPoster = 0,   // 全国文明库海报
    YXSplashAdKindBaobei = 1,   // 宝贝回家公益寻亲
};

@interface YXSplashAdViewController : UIViewController
@property (nonatomic, copy) void (^onFinish)(void);
@property (nonatomic, assign) YXSplashAdKind kind;
@end

@implementation YXSplashAdViewController {
    UIImageView *_backdropImageView; // 海报虚化背景（aspect fill，仅作氛围底）
    UIVisualEffectView *_backdropBlur;
    UIImageView *_imageView;         // 全国文明库海报（完整显示，不裁切）
    UIScrollView *_baobeiScroll;     // 宝贝回家全屏页面
    UIStackView *_baobeiStack;
    UIView *_loadingView;
    UIActivityIndicatorView *_spinner;
    UILabel *_loadingLabel;
    UILabel *_badge;
    UIButton *_skipButton;
    NSTimer *_timer;
    NSInteger _remaining;
    BOOL _started;
    BOOL _finished;
    BOOL _fetching;
    NSInteger _photoGeneration;
    NSDictionary *_currentRecord;
    BOOL _usingPoster;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];
    _usingPoster = (self.kind == YXSplashAdKindPoster);

    // 背景：同一张海报铺满 + 深色高斯模糊，用来填补比例不一致时的空白，海报主体本身不裁切
    _backdropImageView = [[UIImageView alloc] init];
    _backdropImageView.translatesAutoresizingMaskIntoConstraints = NO;
    _backdropImageView.contentMode = UIViewContentModeScaleAspectFill;
    _backdropImageView.clipsToBounds = YES;
    _backdropImageView.backgroundColor = [UIColor blackColor];
    _backdropImageView.hidden = !_usingPoster;
    [self.view addSubview:_backdropImageView];

    _backdropBlur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
    _backdropBlur.translatesAutoresizingMaskIntoConstraints = NO;
    _backdropBlur.hidden = !_usingPoster;
    [self.view addSubview:_backdropBlur];

    _imageView = [[UIImageView alloc] init];
    _imageView.translatesAutoresizingMaskIntoConstraints = NO;
    _imageView.contentMode = UIViewContentModeScaleAspectFit;   // 等比完整显示整张海报，绝不裁掉上下/左右内容
    _imageView.clipsToBounds = YES;
    _imageView.backgroundColor = [UIColor clearColor];
    _imageView.hidden = !_usingPoster;
    [self.view addSubview:_imageView];
    [NSLayoutConstraint activateConstraints:@[
        [_backdropImageView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_backdropImageView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_backdropImageView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_backdropImageView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_backdropBlur.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_backdropBlur.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_backdropBlur.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_backdropBlur.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_imageView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_imageView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_imageView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_imageView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    _baobeiScroll = [UIScrollView new];
    _baobeiScroll.translatesAutoresizingMaskIntoConstraints = NO;
    _baobeiScroll.alwaysBounceVertical = YES;
    _baobeiScroll.showsVerticalScrollIndicator = NO;
    _baobeiScroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _baobeiScroll.backgroundColor = [UIColor colorWithRed:0.957 green:0.968 blue:0.984 alpha:1.0];
    _baobeiScroll.hidden = _usingPoster;
    [self.view addSubview:_baobeiScroll];
    [NSLayoutConstraint activateConstraints:@[
        [_baobeiScroll.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_baobeiScroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_baobeiScroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_baobeiScroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
    _baobeiStack = [UIStackView new];
    _baobeiStack.translatesAutoresizingMaskIntoConstraints = NO;
    _baobeiStack.axis = UILayoutConstraintAxisVertical;
    _baobeiStack.spacing = 0;
    [_baobeiScroll addSubview:_baobeiStack];
    [NSLayoutConstraint activateConstraints:@[
        [_baobeiStack.topAnchor constraintEqualToAnchor:_baobeiScroll.contentLayoutGuide.topAnchor],
        [_baobeiStack.leadingAnchor constraintEqualToAnchor:_baobeiScroll.contentLayoutGuide.leadingAnchor],
        [_baobeiStack.trailingAnchor constraintEqualToAnchor:_baobeiScroll.contentLayoutGuide.trailingAnchor],
        [_baobeiStack.bottomAnchor constraintEqualToAnchor:_baobeiScroll.contentLayoutGuide.bottomAnchor constant:-28],
        [_baobeiStack.widthAnchor constraintEqualToAnchor:_baobeiScroll.frameLayoutGuide.widthAnchor],
    ]];

    // 左上角：公益标注
    _badge = [UILabel new];
    _badge.translatesAutoresizingMaskIntoConstraints = NO;
    _badge.text = _usingPoster ? @"  公益广告 · 非商业  " : @"  公益寻亲 · 非商业  ";
    _badge.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    _badge.textColor = [UIColor whiteColor];
    _badge.backgroundColor = [UIColor colorWithRed:0.10 green:0.58 blue:0.32 alpha:0.95];
    _badge.layer.cornerRadius = 13;
    _badge.layer.masksToBounds = YES;
    [self.view addSubview:_badge];

    // 右上角：跳过按钮（3 秒倒计时，点它立即跳过）
    _skipButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _skipButton.translatesAutoresizingMaskIntoConstraints = NO;
    _skipButton.backgroundColor = [UIColor colorWithWhite:0 alpha:0.62];
    _skipButton.layer.cornerRadius = 16;
    _skipButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [_skipButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [_skipButton setTitle:(_usingPoster ? @"跳过 3" : @"跳过 5") forState:UIControlStateNormal];
    [_skipButton addTarget:self action:@selector(onSkipTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_skipButton];

    // 加载中遮罩
    _loadingView = [UIView new];
    _loadingView.translatesAutoresizingMaskIntoConstraints = NO;
    _loadingView.backgroundColor = _usingPoster ? [UIColor blackColor] : [UIColor colorWithRed:0.957 green:0.968 blue:0.984 alpha:1.0];
    [self.view addSubview:_loadingView];
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _spinner.translatesAutoresizingMaskIntoConstraints = NO;
    _spinner.color = _usingPoster ? [UIColor whiteColor] : [UIColor systemBlueColor];
    [_spinner startAnimating];
    [_loadingView addSubview:_spinner];
    _loadingLabel = [UILabel new];
    _loadingLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _loadingLabel.text = _usingPoster ? @"正在加载公益海报…" : @"正在加载寻亲信息…";
    _loadingLabel.textAlignment = NSTextAlignmentCenter;
    _loadingLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    _loadingLabel.textColor = _usingPoster ? [UIColor colorWithWhite:0.8 alpha:1.0] : [UIColor secondaryLabelColor];
    [_loadingView addSubview:_loadingLabel];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_loadingView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_loadingView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_loadingView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_loadingView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_spinner.centerXAnchor constraintEqualToAnchor:_loadingView.centerXAnchor],
        [_spinner.centerYAnchor constraintEqualToAnchor:_loadingView.centerYAnchor constant:-14],
        [_loadingLabel.topAnchor constraintEqualToAnchor:_spinner.bottomAnchor constant:12],
        [_loadingLabel.centerXAnchor constraintEqualToAnchor:_loadingView.centerXAnchor],

        [_badge.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [_badge.topAnchor constraintEqualToAnchor:safe.topAnchor constant:12],
        [_badge.heightAnchor constraintEqualToConstant:26],

        [_skipButton.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [_skipButton.topAnchor constraintEqualToAnchor:safe.topAnchor constant:10],
        [_skipButton.widthAnchor constraintGreaterThanOrEqualToConstant:72],
        [_skipButton.heightAnchor constraintEqualToConstant:32],
    ]];
}

- (BOOL)prefersStatusBarHidden {
    return YES;
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_started) return;
    _started = YES;
    if (_usingPoster) {
        [self loadPoster];
    } else {
        [self loadBaobei];
    }
}

#pragma mark - 全国文明库海报加载

- (void)switchToPosterMode {
    _usingPoster = YES;
    _backdropImageView.hidden = NO;
    _backdropBlur.hidden = NO;
    _imageView.hidden = NO;
    _baobeiScroll.hidden = YES;
    _badge.text = @"  公益广告 · 非商业  ";
    _loadingView.backgroundColor = [UIColor blackColor];
    _spinner.color = [UIColor whiteColor];
    _loadingLabel.text = @"正在加载公益海报…";
    _loadingLabel.textColor = [UIColor colorWithWhite:0.8 alpha:1.0];
    _loadingView.hidden = NO;
    [_skipButton setTitle:@"跳过 3" forState:UIControlStateNormal];
    [self loadPoster];
}

- (void)loadPoster {
    __weak typeof(self) weakSelf = self;
    YXAdLoadAdImage(^(NSData *data) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf->_finished) return;
        if (data.length == 0 || YXAdImageFromData(data) == nil) {
            [strongSelf finish];
            return;
        }
        strongSelf->_loadingView.hidden = YES;
        UIImage *posterImage = [UIImage imageWithData:data];
        strongSelf->_backdropImageView.image = posterImage;
        strongSelf->_imageView.image = posterImage;
        [strongSelf startCountdown];
    });
}

#pragma mark - 宝贝回家加载与展示

- (void)loadBaobei {
    if (_fetching) return;
    _fetching = YES;
    _loadingView.hidden = NO;
    _baobeiScroll.hidden = NO;
    __weak typeof(self) weakSelf = self;
    YXBaobeiFetchRecord(^(NSDictionary *data) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf->_finished) return;
        strongSelf->_fetching = NO;
        if (![data isKindOfClass:[NSDictionary class]]) {
            // 接口失败：不读取旧寻亲缓存，直接退回全国文明库海报
            [strongSelf switchToPosterMode];
            return;
        }
        [strongSelf renderBaobei:data];
    });
}

- (void)renderBaobei:(NSDictionary *)data {
    _currentRecord = data;
    NSDictionary *info = [data[@"information"] isKindOfClass:[NSDictionary class]] ? data[@"information"] : @{};
    NSDictionary *contact = [data[@"contact"] isKindOfClass:[NSDictionary class]] ? data[@"contact"] : @{};

    NSString *name = YXAdTrimmed(info[@"name"]);
    if (name.length == 0) name = @"（无姓名）";
    NSString *gender = YXAdTrimmed(info[@"gender"]);
    if (gender.length == 0) gender = @"不详";
    NSString *birth = YXAdTrimmed(info[@"birth_time"]);
    if (birth.length == 0) birth = YXAdTrimmed(info[@"birthday"]);
    if (birth.length == 0) birth = @"不详";
    NSString *lostTime = YXAdTrimmed(info[@"lost_time"]);
    if (lostTime.length == 0) lostTime = @"不详";
    NSString *lostPlace = YXAdCleanPlace(info[@"lost_place"]);
    NSString *feature = YXAdTrimmed(info[@"feature"]);
    if (feature.length == 0) feature = @"不详";
    NSString *photoURL = YXAdTrimmed(info[@"photo"]);

    for (UIView *v in [_baobeiStack.arrangedSubviews copy]) {
        [_baobeiStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }

    // ===== 顶部全屏大图 =====
    UIView *hero = [UIView new];
    hero.translatesAutoresizingMaskIntoConstraints = NO;
    hero.backgroundColor = [UIColor colorWithRed:0.933 green:0.949 blue:0.973 alpha:1.0];
    hero.clipsToBounds = YES;
    [_baobeiStack addArrangedSubview:hero];
    NSLayoutConstraint *heroH = [hero.heightAnchor constraintEqualToAnchor:self.view.heightAnchor multiplier:0.42];
    heroH.active = YES;

    UIImageView *photoView = [[UIImageView alloc] init];
    photoView.translatesAutoresizingMaskIntoConstraints = NO;
    photoView.contentMode = UIViewContentModeScaleAspectFit;
    photoView.clipsToBounds = YES;
    photoView.tag = 8801;
    [hero addSubview:photoView];
    [NSLayoutConstraint activateConstraints:@[
        [photoView.topAnchor constraintEqualToAnchor:hero.topAnchor],
        [photoView.leadingAnchor constraintEqualToAnchor:hero.leadingAnchor],
        [photoView.trailingAnchor constraintEqualToAnchor:hero.trailingAnchor],
        [photoView.bottomAnchor constraintEqualToAnchor:hero.bottomAnchor],
    ]];

    UIView *noPhoto = [UIView new];
    noPhoto.translatesAutoresizingMaskIntoConstraints = NO;
    noPhoto.tag = 8802;
    [hero addSubview:noPhoto];
    UIImageView *phIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"person.crop.circle.badge.questionmark"]];
    phIcon.translatesAutoresizingMaskIntoConstraints = NO;
    phIcon.tintColor = [UIColor colorWithWhite:0.62 alpha:1.0];
    phIcon.contentMode = UIViewContentModeScaleAspectFit;
    [noPhoto addSubview:phIcon];
    UILabel *phLabel = [UILabel new];
    phLabel.translatesAutoresizingMaskIntoConstraints = NO;
    phLabel.text = @"暂无照片";
    phLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    phLabel.textColor = [UIColor colorWithWhite:0.52 alpha:1.0];
    [noPhoto addSubview:phLabel];
    [NSLayoutConstraint activateConstraints:@[
        [noPhoto.centerXAnchor constraintEqualToAnchor:hero.centerXAnchor],
        [noPhoto.centerYAnchor constraintEqualToAnchor:hero.centerYAnchor],
        [phIcon.topAnchor constraintEqualToAnchor:noPhoto.topAnchor],
        [phIcon.centerXAnchor constraintEqualToAnchor:noPhoto.centerXAnchor],
        [phIcon.widthAnchor constraintEqualToConstant:64],
        [phIcon.heightAnchor constraintEqualToConstant:64],
        [phLabel.topAnchor constraintEqualToAnchor:phIcon.bottomAnchor constant:8],
        [phLabel.centerXAnchor constraintEqualToAnchor:noPhoto.centerXAnchor],
        [phLabel.bottomAnchor constraintEqualToAnchor:noPhoto.bottomAnchor],
    ]];
    BOOL hasPhoto = ([photoURL hasPrefix:@"http://"] || [photoURL hasPrefix:@"https://"]);
    noPhoto.hidden = !hasPhoto ? NO : YES;
    photoView.hidden = !hasPhoto;
    if (!hasPhoto) photoView.image = nil;

    // ===== 寻亲信息卡片 =====
    UIView *cardWrap = [UIView new];
    cardWrap.translatesAutoresizingMaskIntoConstraints = NO;
    [_baobeiStack addArrangedSubview:cardWrap];
    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = [UIColor whiteColor];
    card.layer.cornerRadius = 18;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.shadowColor = [UIColor colorWithRed:0.12 green:0.26 blue:0.47 alpha:0.12].CGColor;
    card.layer.shadowOpacity = 1.0;
    card.layer.shadowRadius = 18;
    card.layer.shadowOffset = CGSizeMake(0, 6);
    [cardWrap addSubview:card];
    [NSLayoutConstraint activateConstraints:@[
        [card.topAnchor constraintEqualToAnchor:cardWrap.topAnchor constant:-18],
        [card.leadingAnchor constraintEqualToAnchor:cardWrap.leadingAnchor constant:14],
        [card.trailingAnchor constraintEqualToAnchor:cardWrap.trailingAnchor constant:-14],
        [card.bottomAnchor constraintEqualToAnchor:cardWrap.bottomAnchor constant:-12],
    ]];

    UIStackView *cardStack = [UIStackView new];
    cardStack.translatesAutoresizingMaskIntoConstraints = NO;
    cardStack.axis = UILayoutConstraintAxisVertical;
    cardStack.spacing = 8;
    [card addSubview:cardStack];
    [NSLayoutConstraint activateConstraints:@[
        [cardStack.topAnchor constraintEqualToAnchor:card.topAnchor constant:18],
        [cardStack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [cardStack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [cardStack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-16],
    ]];

    UILabel *nameLabel = [UILabel new];
    nameLabel.text = name;
    nameLabel.font = [UIFont systemFontOfSize:24 weight:UIFontWeightBold];
    nameLabel.textColor = [UIColor labelColor];
    nameLabel.textAlignment = NSTextAlignmentCenter;
    nameLabel.numberOfLines = 0;
    [cardStack addArrangedSubview:nameLabel];

    UILabel *sub = [UILabel new];
    sub.text = @"宝贝回家 · 公益寻人";
    sub.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    sub.textColor = [UIColor secondaryLabelColor];
    sub.textAlignment = NSTextAlignmentCenter;
    [cardStack addArrangedSubview:sub];
    [cardStack setCustomSpacing:14 afterView:sub];

    void (^addDivider)(void) = ^{
        UIView *line = [UIView new];
        line.translatesAutoresizingMaskIntoConstraints = NO;
        line.backgroundColor = [UIColor separatorColor];
        [line.heightAnchor constraintEqualToConstant:0.6].active = YES;
        [cardStack addArrangedSubview:line];
    };

    void (^addRow)(NSString *, NSString *) = ^(NSString *k, NSString *v) {
        UIStackView *row = [UIStackView new];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.alignment = UIStackViewAlignmentTop;
        row.spacing = 12;
        UILabel *kl = [UILabel new];
        kl.text = k;
        kl.font = [UIFont systemFontOfSize:14 weight:UIFontWeightRegular];
        kl.textColor = [UIColor secondaryLabelColor];
        [kl.widthAnchor constraintEqualToConstant:72].active = YES;
        UILabel *vl = [UILabel new];
        vl.text = v;
        vl.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        vl.textColor = [UIColor labelColor];
        vl.numberOfLines = 0;
        [vl setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [row addArrangedSubview:kl];
        [row addArrangedSubview:vl];
        [cardStack addArrangedSubview:row];
    };

    addRow(@"性别", gender);
    addRow(@"出生日期", birth);
    addRow(@"走失时间", lostTime);
    addRow(@"走失地点", lostPlace);
    addRow(@"体貌特征", feature);

    [cardStack setCustomSpacing:12 afterView:cardStack.arrangedSubviews.lastObject];
    addDivider();
    [cardStack setCustomSpacing:12 afterView:cardStack.arrangedSubviews.lastObject];

    UILabel *contactTitle = [UILabel new];
    contactTitle.text = @"线索请联系 宝贝回家寻子网";
    contactTitle.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    contactTitle.textColor = [UIColor labelColor];
    [cardStack addArrangedSubview:contactTitle];

    NSMutableArray<NSString *> *contactLines = [NSMutableArray array];
    NSString *tel = YXAdTrimmed(contact[@"tel"]);
    NSString *mobile = YXAdTrimmed(contact[@"mobile"]);
    if (tel.length || mobile.length) {
        NSMutableArray *arr = [NSMutableArray array];
        if (tel.length) [arr addObject:[@"电话：" stringByAppendingString:tel]];
        if (mobile.length) [arr addObject:[@"手机：" stringByAppendingString:mobile]];
        [contactLines addObject:[arr componentsJoinedByString:@"  /  "]];
    }
    NSString *qq = YXAdTrimmed(contact[@"qq_group"]);
    NSString *email = YXAdTrimmed(contact[@"email"]);
    if (qq.length || email.length) {
        NSMutableArray *arr = [NSMutableArray array];
        if (qq.length) [arr addObject:[@"QQ 接待群：" stringByAppendingString:qq]];
        if (email.length) [arr addObject:[@"邮箱：" stringByAppendingString:email]];
        [contactLines addObject:[arr componentsJoinedByString:@"  "]];
    }
    NSString *addr = YXAdTrimmed(contact[@"address"]);
    if (addr.length) [contactLines addObject:[@"地址：" stringByAppendingString:addr]];
    NSString *service = YXAdTrimmed(contact[@"service_time"]);
    if (service.length) [contactLines addObject:[@"服务时间：" stringByAppendingString:service]];
    if (contactLines.count == 0) [contactLines addObject:@"联系方式暂缺，可访问 baobeihuijia.com 提供线索"];

    UILabel *contactBody = [UILabel new];
    contactBody.text = [contactLines componentsJoinedByString:@"\n"];
    contactBody.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    contactBody.textColor = [UIColor colorWithRed:0.27 green:0.31 blue:0.42 alpha:1.0];
    contactBody.numberOfLines = 0;
    [cardStack addArrangedSubview:contactBody];

    // ===== 底部：换一条 + 来源说明 =====
    UIView *footWrap = [UIView new];
    footWrap.translatesAutoresizingMaskIntoConstraints = NO;
    [_baobeiStack addArrangedSubview:footWrap];

    UIButton *refreshBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    refreshBtn.translatesAutoresizingMaskIntoConstraints = NO;
    refreshBtn.backgroundColor = [UIColor colorWithRed:0.184 green:0.420 blue:1.0 alpha:1.0];
    refreshBtn.layer.cornerRadius = 12;
    refreshBtn.layer.cornerCurve = kCACornerCurveContinuous;
    [refreshBtn setTitle:@"换一条  ↻" forState:UIControlStateNormal];
    [refreshBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    refreshBtn.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [refreshBtn addTarget:self action:@selector(onRefreshBaobeiTapped) forControlEvents:UIControlEventTouchUpInside];
    [footWrap addSubview:refreshBtn];

    UILabel *foot = [UILabel new];
    foot.translatesAutoresizingMaskIntoConstraints = NO;
    foot.text = @"信息来自宝贝回家寻子网（baobeihuijia.com）\n供公益寻人传播使用，请勿改动或商用";
    foot.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
    foot.textColor = [UIColor secondaryLabelColor];
    foot.textAlignment = NSTextAlignmentCenter;
    foot.numberOfLines = 0;
    [footWrap addSubview:foot];

    [NSLayoutConstraint activateConstraints:@[
        [refreshBtn.topAnchor constraintEqualToAnchor:footWrap.topAnchor constant:4],
        [refreshBtn.leadingAnchor constraintEqualToAnchor:footWrap.leadingAnchor constant:14],
        [refreshBtn.trailingAnchor constraintEqualToAnchor:footWrap.trailingAnchor constant:-14],
        [refreshBtn.heightAnchor constraintEqualToConstant:46],
        [foot.topAnchor constraintEqualToAnchor:refreshBtn.bottomAnchor constant:14],
        [foot.leadingAnchor constraintEqualToAnchor:footWrap.leadingAnchor constant:20],
        [foot.trailingAnchor constraintEqualToAnchor:footWrap.trailingAnchor constant:-20],
        [foot.bottomAnchor constraintEqualToAnchor:footWrap.bottomAnchor],
    ]];

    _loadingView.hidden = YES;
    _baobeiScroll.hidden = NO;
    _backdropImageView.hidden = YES;
    _backdropBlur.hidden = YES;
    _imageView.hidden = YES;
    _badge.text = @"  公益寻亲 · 非商业  ";

    // 照片：async 下载，校验图片有效性，避免和文字信息对不上
    _photoGeneration += 1;
    NSInteger gen = _photoGeneration;
    if (hasPhoto) {
        NSURL *u = [NSURL URLWithString:photoURL];
        if (!u) {
            noPhoto.hidden = NO;
            photoView.hidden = YES;
        } else {
            NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:YXAdRequestWithURL(u) completionHandler:^(NSData *imgData, NSURLResponse *response, NSError *error) {
                UIImage *img = (!error && imgData.length && statusOK(response)) ? YXAdImageFromData(imgData) : nil;
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (self->_finished || gen != self->_photoGeneration || !self->_currentRecord) return;
                    if (img) {
                        UIView *heroNow = self->_baobeiStack.arrangedSubviews.firstObject;
                        UIImageView *pv = [heroNow viewWithTag:8801];
                        UIView *np = [heroNow viewWithTag:8802];
                        pv.image = img;
                        pv.hidden = NO;
                        np.hidden = YES;
                    }
                });
            }];
            [task resume];
        }
    }

    // 寻亲信息与照片只在当前展示期间保存在内存，不写入磁盘缓存
    [self startCountdown];
}

static BOOL statusOK(NSURLResponse *response) {
    if (![response isKindOfClass:[NSHTTPURLResponse class]]) return YES;
    NSInteger code = ((NSHTTPURLResponse *)response).statusCode;
    return code >= 200 && code < 300;
}

- (void)onRefreshBaobeiTapped {
    if (_fetching) return;
    [_timer invalidate];
    _timer = nil;
    _fetching = YES;
    _loadingLabel.text = @"正在换一条寻亲信息…";
    _loadingView.hidden = NO;
    __weak typeof(self) weakSelf = self;
    YXBaobeiFetchRecord(^(NSDictionary *data) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf->_finished) return;
        strongSelf->_fetching = NO;
        if (![data isKindOfClass:[NSDictionary class]]) {
            // 失败（如 429 重试后仍失败）：恢复倒计时，不清空当前内容
            strongSelf->_loadingView.hidden = YES;
            [strongSelf startCountdown];
            return;
        }
        [strongSelf renderBaobei:data];
    });
}

#pragma mark - 倒计时 / 跳过

- (void)startCountdown {
    [_timer invalidate];
    _timer = nil;
    _remaining = (NSInteger)(_usingPoster ? kYXAdPosterSeconds : kYXAdBaobeiSeconds);
    [_skipButton setTitle:[NSString stringWithFormat:@"跳过 %ld", (long)_remaining] forState:UIControlStateNormal];
    __weak typeof(self) weakSelf = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) { [timer invalidate]; return; }
        strongSelf->_remaining -= 1;
        if (strongSelf->_remaining <= 0) {
            [strongSelf finish];
        } else {
            [strongSelf->_skipButton setTitle:[NSString stringWithFormat:@"跳过 %ld", (long)strongSelf->_remaining] forState:UIControlStateNormal];
        }
    }];
}

- (void)onSkipTapped {
    [self finish];
}

- (void)finish {
    if (_finished) return;
    _finished = YES;
    [_timer invalidate];
    _timer = nil;
    void (^done)(void) = self.onFinish;
    if (done) done();
}

- (void)dealloc {
    [_timer invalidate];
}

@end

void YXAdShowSplashAd(UIViewController *rootViewController) {
    // 每次启动都清理旧版本可能留下的寻亲磁盘缓存
    YXAdPurgeLegacyBaobeiCache();
    if (!YXAdEnabled() || rootViewController == nil) return;
    if (rootViewController.presentedViewController != nil) return;   // 已有弹窗时不叠加

    // 第 1 次全国文明库，第 2 次宝贝回家，第 3 次全国文明库，第 4 次宝贝回家……
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSInteger index = [defaults integerForKey:kYXKeySplashIndex] + 1;
    [defaults setInteger:index forKey:kYXKeySplashIndex];
    [defaults synchronize];
    BOOL useBaobei = (index % 2 == 0);

    YXSplashAdViewController *vc = [YXSplashAdViewController new];
    vc.kind = useBaobei ? YXSplashAdKindBaobei : YXSplashAdKindPoster;
    // 必须在 present 之前设置：viewDidLoad 阶段设置会被系统忽略，默认变成卡片式弹窗
    vc.modalPresentationStyle = UIModalPresentationFullScreen;
    vc.modalTransitionStyle = UIModalTransitionStyleCoverVertical;
    vc.modalPresentationCapturesStatusBarAppearance = YES;
    __weak UIViewController *weakRoot = rootViewController;
    __weak YXSplashAdViewController *weakVC = vc;
    vc.onFinish = ^{
        YXSplashAdViewController *strongVC = weakVC;
        if (strongVC.presentingViewController != nil) {
            [strongVC dismissViewControllerAnimated:YES completion:nil];
        } else {
            [weakRoot dismissViewControllerAnimated:YES completion:nil];
        }
    };
    [rootViewController presentViewController:vc animated:NO completion:nil];
}
