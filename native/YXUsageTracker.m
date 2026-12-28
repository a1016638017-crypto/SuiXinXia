//
//  YXUsageTracker.m
//  随心下 —— 安装首次打开统计（总使用人数）
//
//  云端文件：仓库根目录 usage_stats.json
//    {
//      "version": 1,
//      "total_users": 123,
//      "install_ids": ["<随机 UUID>", ...],
//      "updated_at": "2026-12-28T20:40:00+08:00"
//    }
//
//  写入凭证由构建时注入（YXGithubSecret.h，不会进入公开仓库 / 源码包）；
//  未注入 Token 或网络失败时静默跳过，不影响 App 正常使用。
//

#import "YXUsageTracker.h"
#import <UIKit/UIKit.h>

#if __has_include("YXGithubSecret.h")
#import "YXGithubSecret.h"
#else
static inline NSString *YXGithubStatsTokenString(void) { return @""; }
#endif

NSString *const YXUsageStatsDidChangeNotification = @"YXUsageStatsDidChangeNotification";

static NSString *const kYXUsageOwnerRepo = @"a1016638017-crypto/SuiXinXia";
static NSString *const kYXUsageFilePath = @"usage_stats.json";
static NSString *const kYXUsageContentsURL =
    @"https://api.github.com/repos/a1016638017-crypto/SuiXinXia/contents/usage_stats.json";
static NSString *const kYXUsageAtomURL =
    @"https://github.com/a1016638017-crypto/SuiXinXia/commits/main.atom";
static NSString *const kYXUsageRawBase =
    @"https://raw.githubusercontent.com/a1016638017-crypto/SuiXinXia/";
static NSString *const kYXUsageCountedKey = @"yxUsageCounted_v1";
static NSString *const kYXUsageInstallIDKey = @"yxUsageInstallID_v1";
static NSString *const kYXUsageTotalCacheKey = @"yxUsageTotalUsersCache_v1";
static const NSUInteger kYXUsageMaxRememberedInstallIDs = 2000;
static const NSInteger kYXUsageMaxAttempts = 3;

static NSString *YXUsageTrim(id value) {
    if (![value isKindOfClass:[NSString class]]) return @"";
    return [(NSString *)value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *YXUsageISODateString(void) {
    NSISO8601DateFormatter *fmt = [NSISO8601DateFormatter new];
    fmt.formatOptions = NSISO8601DateFormatWithInternetDateTime;
    fmt.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    return [fmt stringFromDate:[NSDate date]] ?: @"";
}

static NSString *YXUsageLatestCommitSHA(NSData *data) {
    if (![data isKindOfClass:[NSData class]] || data.length == 0) return nil;
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (text.length == 0) return nil;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"Commit/([0-9a-f]{40})" options:0 error:nil];
    NSTextCheckingResult *match = [regex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    if (!match || match.numberOfRanges < 2) return nil;
    return [text substringWithRange:[match rangeAtIndex:1]];
}

static NSInteger YXUsageIntegerValue(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [(NSNumber *)value integerValue];
    if ([value isKindOfClass:[NSString class]]) return [(NSString *)value integerValue];
    return 0;
}

@interface YXUsageTracker ()
@property (nonatomic, assign, readwrite) NSInteger cachedTotalUsers;
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, assign) BOOL inflight;
@end

@implementation YXUsageTracker

+ (instancetype)shared {
    static YXUsageTracker *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [YXUsageTracker new];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.timeoutIntervalForRequest = 15;
        cfg.timeoutIntervalForResource = 30;
        cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        _session = [NSURLSession sessionWithConfiguration:cfg];
        _cachedTotalUsers = [[NSUserDefaults standardUserDefaults] integerForKey:kYXUsageTotalCacheKey];
    }
    return self;
}

- (void)setCachedTotalAndNotify:(NSInteger)total {
    BOOL changed = (self.cachedTotalUsers != total);
    self.cachedTotalUsers = total;
    [[NSUserDefaults standardUserDefaults] setInteger:total forKey:kYXUsageTotalCacheKey];
    if (changed) {
        [[NSNotificationCenter defaultCenter] postNotificationName:YXUsageStatsDidChangeNotification object:nil];
    }
}

#pragma mark - 请求工具

- (NSMutableURLRequest *)requestWithURL:(NSString *)urlString
                                 method:(NSString *)method
                                  token:(NSString *)token
                               bodyData:(nullable NSData *)bodyData {
    NSURL *url = [NSURL URLWithString:urlString];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = method;
    req.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    req.timeoutInterval = 15;
    [req setValue:@"SuiXinXia" forHTTPHeaderField:@"User-Agent"];
    [req setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    [req setValue:@"2022-11-28" forHTTPHeaderField:@"X-GitHub-Api-Version"];
    [req setValue:@"no-cache" forHTTPHeaderField:@"Cache-Control"];
    if (token.length > 0) {
        [req setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
    }
    if (bodyData.length > 0) {
        req.HTTPBody = bodyData;
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    return req;
}

- (NSString *)errorMessageFromData:(nullable NSData *)data fallback:(NSString *)fallback {
    if (![data isKindOfClass:[NSData class]] || data.length == 0) return fallback;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if ([obj isKindOfClass:[NSDictionary class]]) {
        id msg = ((NSDictionary *)obj)[@"message"];
        if ([msg isKindOfClass:[NSString class]] && [(NSString *)msg length] > 0) return (NSString *)msg;
    }
    return fallback;
}

#pragma mark - 首次打开计数

- (void)recordLaunchIfNeeded {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self recordLaunchIfNeeded]; });
        return;
    }
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults boolForKey:kYXUsageCountedKey]) return;   // 本次安装已计数
    if (self.inflight) return;
    NSString *token = YXGithubStatsTokenString();
    if (token.length == 0) return;   // 未注入写入凭证：静默跳过

    NSString *installID = YXUsageTrim([defaults stringForKey:kYXUsageInstallIDKey]);
    if (installID.length == 0) {
        installID = [[NSUUID UUID] UUIDString];
        [defaults setObject:installID forKey:kYXUsageInstallIDKey];
        [defaults synchronize];
    }
    self.inflight = YES;
    __weak typeof(self) weakSelf = self;
    [self incrementForInstallID:installID token:token attempt:0 completion:^(BOOL success, NSInteger total, NSString * _Nullable errorMessage) {
        (void)errorMessage;
        dispatch_async(dispatch_get_main_queue(), ^{
            YXUsageTracker *strongSelf = weakSelf;
            if (!strongSelf) return;
            strongSelf.inflight = NO;
            if (success) {
                [[NSUserDefaults standardUserDefaults] setBool:YES forKey:kYXUsageCountedKey];
                [[NSUserDefaults standardUserDefaults] synchronize];
                if (total > 0) [strongSelf setCachedTotalAndNotify:total];
            }
        });
    }];
}

- (void)incrementForInstallID:(NSString *)installID
                        token:(NSString *)token
                      attempt:(NSInteger)attempt
                   completion:(void (^)(BOOL success, NSInteger total, NSString * _Nullable errorMessage))completion {
    NSString *ts = [NSString stringWithFormat:@"%.0f", [[NSDate date] timeIntervalSince1970] * 1000];
    NSString *getURL = [NSString stringWithFormat:@"%@?ref=main&t=%@", kYXUsageContentsURL, ts];
    NSURLRequest *req = [self requestWithURL:getURL method:@"GET" token:token bodyData:nil];
    [[self.session dataTaskWithRequest:req completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        if (error) {
            completion(NO, 0, @"网络连接失败");
            return;
        }
        NSMutableDictionary *doc = nil;
        NSString *sha = nil;
        NSInteger status = http ? http.statusCode : 0;
        if (status == 404) {
            doc = [@{
                @"version": @1,
                @"total_users": @0,
                @"install_ids": @[],
            } mutableCopy];
        } else if (status >= 200 && status < 300) {
            id outer = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if (![outer isKindOfClass:[NSDictionary class]]) {
                completion(NO, 0, @"云端统计格式异常");
                return;
            }
            sha = YXUsageTrim(((NSDictionary *)outer)[@"sha"]);
            NSString *content = YXUsageTrim(((NSDictionary *)outer)[@"content"]);
            NSData *decoded = [[NSData alloc] initWithBase64EncodedString:content options:NSDataBase64DecodingIgnoreUnknownCharacters];
            id inner = decoded.length > 0 ? [NSJSONSerialization JSONObjectWithData:decoded options:0 error:nil] : nil;
            if (![inner isKindOfClass:[NSDictionary class]]) {
                completion(NO, 0, @"云端统计内容解析失败");
                return;
            }
            doc = [(NSDictionary *)inner mutableCopy];
        } else {
            completion(NO, 0, [self errorMessageFromData:data fallback:[NSString stringWithFormat:@"读取统计失败（HTTP %ld）", (long)status]]);
            return;
        }

        NSInteger total = YXUsageIntegerValue(doc[@"total_users"]);
        NSMutableArray<NSString *> *ids = [NSMutableArray array];
        id rawIDs = doc[@"install_ids"];
        if ([rawIDs isKindOfClass:[NSArray class]]) {
            for (id item in (NSArray *)rawIDs) {
                if ([item isKindOfClass:[NSString class]] && [(NSString *)item length] > 0) {
                    [ids addObject:(NSString *)item];
                }
            }
        }
        if ([ids containsObject:installID]) {
            // 已经在之前成功计数过（例如上次写入成功但响应丢失）：不重复 +1
            completion(YES, total, nil);
            return;
        }

        total += 1;
        [ids addObject:installID];
        while (ids.count > kYXUsageMaxRememberedInstallIDs) {
            [ids removeObjectAtIndex:0];
        }
        doc[@"version"] = doc[@"version"] ?: @1;
        doc[@"total_users"] = @(total);
        doc[@"install_ids"] = ids;
        doc[@"updated_at"] = YXUsageISODateString();

        NSData *jsonData = [NSJSONSerialization dataWithJSONObject:doc
                                                           options:(NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys)
                                                             error:nil];
        if (jsonData.length == 0) {
            completion(NO, total, @"统计内容编码失败");
            return;
        }
        NSMutableData *bodyData = [NSMutableData dataWithData:jsonData];
        [bodyData appendBytes:"\n" length:1];
        NSMutableDictionary *payload = [@{
            @"message": @"chore: update usage stats",
            @"content": [bodyData base64EncodedStringWithOptions:0],
        } mutableCopy];
        if (sha.length > 0) payload[@"sha"] = sha;
        NSData *payloadData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
        NSURLRequest *putReq = [self requestWithURL:kYXUsageContentsURL method:@"PUT" token:token bodyData:payloadData];
        [[self.session dataTaskWithRequest:putReq completionHandler:^(NSData * _Nullable putData, NSURLResponse * _Nullable putResponse, NSError * _Nullable putError) {
            NSHTTPURLResponse *putHTTP = [putResponse isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)putResponse : nil;
            NSInteger putStatus = putHTTP ? putHTTP.statusCode : 0;
            if (!putError && putStatus >= 200 && putStatus < 300) {
                completion(YES, total, nil);
                return;
            }
            // 多台设备同时首次打开会 SHA 冲突（409/422），重新拉取最新内容合并后重试
            if (!putError && (putStatus == 409 || putStatus == 422) && attempt + 1 < kYXUsageMaxAttempts) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((attempt + 1) * 0.6 * NSEC_PER_SEC)), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                    [self incrementForInstallID:installID token:token attempt:attempt + 1 completion:completion];
                });
                return;
            }
            if (putError) {
                completion(NO, total, @"网络连接失败");
            } else {
                completion(NO, total, [self errorMessageFromData:putData fallback:[NSString stringWithFormat:@"更新统计失败（HTTP %ld）", (long)putStatus]]);
            }
        }] resume];
    }] resume];
}

#pragma mark - 读取总使用人数

- (void)fetchTotalUsersWithCompletion:(void (^)(NSInteger totalUsers,
                                                 BOOL fromCache,
                                                 NSString * _Nullable errorMessage))completion {
    if (!completion) return;
    NSMutableURLRequest *atomReq = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:kYXUsageAtomURL]];
    atomReq.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    atomReq.timeoutInterval = 8;
    [atomReq setValue:@"application/atom+xml, application/xml" forHTTPHeaderField:@"Accept"];
    [atomReq setValue:@"SuiXinXia" forHTTPHeaderField:@"User-Agent"];

    [[self.session dataTaskWithRequest:atomReq completionHandler:^(NSData * _Nullable atomData, NSURLResponse * _Nullable atomResponse, NSError * _Nullable atomError) {
        NSString *sha = nil;
        NSHTTPURLResponse *atomHTTP = [atomResponse isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)atomResponse : nil;
        if (!atomError && (!atomHTTP || (atomHTTP.statusCode >= 200 && atomHTTP.statusCode < 300))) {
            sha = YXUsageLatestCommitSHA(atomData);
        }
        NSString *ts = [NSString stringWithFormat:@"%.0f", [[NSDate date] timeIntervalSince1970] * 1000];
        NSString *urlString = sha.length > 0
            ? [NSString stringWithFormat:@"%@%@/%@?t=%@", kYXUsageRawBase, sha, kYXUsageFilePath, ts]
            : [NSString stringWithFormat:@"%@main/%@?t=%@", kYXUsageRawBase, kYXUsageFilePath, ts];
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlString]];
        req.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        req.timeoutInterval = 10;
        [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];
        [req setValue:@"SuiXinXia" forHTTPHeaderField:@"User-Agent"];
        [[self.session dataTaskWithRequest:req completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
            NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
            NSInteger status = http ? http.statusCode : 0;
            if (!error && status >= 200 && status < 300) {
                id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                if ([obj isKindOfClass:[NSDictionary class]]) {
                    NSInteger total = YXUsageIntegerValue(((NSDictionary *)obj)[@"total_users"]);
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [self setCachedTotalAndNotify:total];
                        completion(total, NO, nil);
                    });
                    return;
                }
            }
            NSString *message = error ? @"网络连接失败" : [NSString stringWithFormat:@"读取总使用人数失败（HTTP %ld）", (long)status];
            NSInteger cached = self.cachedTotalUsers;
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(cached, cached > 0, message);
            });
        }] resume];
    }] resume];
}

@end