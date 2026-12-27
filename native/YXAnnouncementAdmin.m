//
//  YXAnnouncementAdmin.m
//  随心下 —— 云公告开发者管理
//
//  云端验证方式（不内嵌任何密钥）：
//    1. 把密钥文件内容作为 Bearer Token 发给 GitHub API /user，由云端确认令牌有效且属于开发者账号；
//    2. 再确认该密钥可访问 SuiXinXia 仓库的 announcements.json；
//    3. 验证通过后，App 通过 GitHub Contents API 读取最新公告并覆盖写入。
//  开发者验证密钥可以是 GitHub Personal Access Token（需有本仓库 Contents 读写权限）。
//

#import "YXAnnouncementAdmin.h"

static NSString *const kYXAdminRepoAPI = @"https://api.github.com/repos/a1016638017-crypto/SuiXinXia";
static NSString *const kYXAdminContentsURL = @"https://api.github.com/repos/a1016638017-crypto/SuiXinXia/contents/announcements.json";
static NSString *const kYXAdminAllowedLogin = @"a1016638017-crypto";

@interface YXAnnouncementAdmin ()
@property (nonatomic, copy, readwrite, nullable) NSString *verifiedToken;
@property (nonatomic, strong) NSURLSession *session;
@end

@implementation YXAnnouncementAdmin

+ (instancetype)shared {
    static YXAnnouncementAdmin *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [YXAnnouncementAdmin new];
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
    }
    return self;
}

- (BOOL)isVerified {
    return self.verifiedToken.length > 0;
}

- (void)clearVerification {
    self.verifiedToken = nil;
}

- (NSString *)cleanKey:(NSString *)raw {
    NSString *key = raw ?: @"";
    key = [key stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([key hasPrefix:@"\uFEFF"]) key = [key substringFromIndex:1];
    // 兼容令牌文件里多写的前缀
    NSString *lower = key.lowercaseString;
    if ([lower hasPrefix:@"bearer "]) key = [[key substringFromIndex:7] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    else if ([lower hasPrefix:@"token "]) key = [[key substringFromIndex:6] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return key;
}

- (nullable NSString *)keyStrengthError:(NSString *)key {
    if (key.length < 64) {
        return [NSString stringWithFormat:@"开发者验证密钥至少需要 64 个字符（当前 %lu 个）", (unsigned long)key.length];
    }
    BOOL hasLower = NO, hasUpper = NO, hasDigit = NO, hasSpecial = NO;
    for (NSUInteger i = 0; i < key.length; i++) {
        unichar c = [key characterAtIndex:i];
        if (c >= 'a' && c <= 'z') hasLower = YES;
        else if (c >= 'A' && c <= 'Z') hasUpper = YES;
        else if (c >= '0' && c <= '9') hasDigit = YES;
        else if (![[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember:c]) hasSpecial = YES;
    }
    NSMutableArray<NSString *> *missing = [NSMutableArray array];
    if (!hasDigit) [missing addObject:@"数字"];
    if (!hasLower) [missing addObject:@"小写字母"];
    if (!hasUpper) [missing addObject:@"大写字母"];
    if (!hasSpecial) [missing addObject:@"特殊符号"];
    if (missing.count > 0) {
        return [NSString stringWithFormat:@"开发者验证密钥还需包含：%@", [missing componentsJoinedByString:@"、"]];
    }
    return nil;
}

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

- (void)notify:(void (^)(void))block {
    if ([NSThread isMainThread]) block();
    else dispatch_async(dispatch_get_main_queue(), block);
}

#pragma mark - 云端验证

- (void)verifyKey:(NSString *)key
       completion:(void (^)(BOOL, NSString * _Nullable))completion {
    if (!completion) return;
    NSString *clean = [self cleanKey:key];
    if (clean.length == 0) {
        [self notify:^{ completion(NO, @"密钥文件内容为空"); }];
        return;
    }
    NSString *strengthError = [self keyStrengthError:clean];
    if (strengthError.length > 0) {
        [self notify:^{ completion(NO, strengthError); }];
        return;
    }

    __weak typeof(self) weakSelf = self;
    NSURLRequest *userReq = [self requestWithURL:@"https://api.github.com/user" method:@"GET" token:clean bodyData:nil];
    [[self.session dataTaskWithRequest:userReq
        completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
        YXAnnouncementAdmin *strongSelf = weakSelf;
        if (!strongSelf) return;
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        if (error) {
            [strongSelf notify:^{ completion(NO, @"无法连接云端验证服务，请检查网络后重试"); }];
            return;
        }
        if (http && http.statusCode == 401) {
            [strongSelf notify:^{ completion(NO, @"开发者验证密钥无效或已过期"); }];
            return;
        }
        if (!http || http.statusCode < 200 || http.statusCode >= 300) {
            NSString *msg = [strongSelf errorMessageFromData:data fallback:[NSString stringWithFormat:@"云端验证失败（HTTP %ld）", (long)(http ? http.statusCode : 0)]];
            [strongSelf notify:^{ completion(NO, msg); }];
            return;
        }
        id userObj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSString *login = [userObj isKindOfClass:[NSDictionary class]] ? ((NSDictionary *)userObj)[@"login"] : nil;
        if (![login isKindOfClass:[NSString class]] || login.length == 0) {
            [strongSelf notify:^{ completion(NO, @"云端未返回有效的开发者身份"); }];
            return;
        }
        if ([login caseInsensitiveCompare:kYXAdminAllowedLogin] != NSOrderedSame) {
            [strongSelf notify:^{ completion(NO, @"该密钥不属于开发者账号"); }];
            return;
        }

        // 第二次云端校验：确认密钥可以访问云公告仓库文件
        NSURLRequest *repoReq = [strongSelf requestWithURL:[kYXAdminContentsURL stringByAppendingString:@"?ref=main"]
                                                    method:@"GET"
                                                     token:clean
                                                  bodyData:nil];
        [[strongSelf.session dataTaskWithRequest:repoReq
            completionHandler:^(NSData * _Nullable repoData, NSURLResponse * _Nullable repoResponse, NSError * _Nullable repoError) {
            YXAnnouncementAdmin *innerSelf = weakSelf;
            if (!innerSelf) return;
            NSHTTPURLResponse *repoHTTP = [repoResponse isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)repoResponse : nil;
            if (repoError) {
                [innerSelf notify:^{ completion(NO, @"无法连接云端仓库，请检查网络后重试"); }];
                return;
            }
            if (!repoHTTP || repoHTTP.statusCode < 200 || repoHTTP.statusCode >= 300) {
                NSString *msg = [innerSelf errorMessageFromData:repoData fallback:@"该密钥无权访问云公告仓库"];
                [innerSelf notify:^{ completion(NO, msg); }];
                return;
            }
            innerSelf.verifiedToken = clean;
            [innerSelf notify:^{ completion(YES, nil); }];
        }] resume];
    }] resume];
}

#pragma mark - 读取 / 覆盖云端公告文件

- (void)fetchRemoteDocumentWithToken:(NSString *)token
                         completion:(void (^)(NSMutableDictionary * _Nullable doc,
                                              NSString * _Nullable sha,
                                              NSString * _Nullable errorMessage))completion {
    NSURLRequest *req = [self requestWithURL:[kYXAdminContentsURL stringByAppendingString:@"?ref=main"]
                                      method:@"GET"
                                       token:token
                                    bodyData:nil];
    __weak typeof(self) weakSelf = self;
    [[self.session dataTaskWithRequest:req
        completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
        YXAnnouncementAdmin *strongSelf = weakSelf;
        if (!strongSelf) return;
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        if (error) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, nil, @"无法连接云端，请检查网络后重试"); });
            return;
        }
        if (!http || http.statusCode < 200 || http.statusCode >= 300) {
            NSString *msg = [strongSelf errorMessageFromData:data fallback:[NSString stringWithFormat:@"读取云端公告失败（HTTP %ld）", (long)(http ? http.statusCode : 0)]];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, nil, msg); });
            return;
        }
        id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (![obj isKindOfClass:[NSDictionary class]]) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, nil, @"云端返回的数据格式异常"); });
            return;
        }
        NSDictionary *meta = (NSDictionary *)obj;
        NSString *sha = [meta[@"sha"] isKindOfClass:[NSString class]] ? meta[@"sha"] : nil;
        NSString *contentB64 = [meta[@"content"] isKindOfClass:[NSString class]] ? meta[@"content"] : nil;
        if (sha.length == 0 || contentB64.length == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, nil, @"云端公告文件内容异常"); });
            return;
        }
        NSData *raw = [[NSData alloc] initWithBase64EncodedString:contentB64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
        if (!raw) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, nil, @"云端公告文件解码失败"); });
            return;
        }
        id docObj = [NSJSONSerialization JSONObjectWithData:raw options:0 error:nil];
        NSMutableDictionary *doc = nil;
        if ([docObj isKindOfClass:[NSDictionary class]]) {
            doc = [(NSDictionary *)docObj mutableCopy];
        } else if ([docObj isKindOfClass:[NSArray class]]) {
            doc = [@{@"announcements": docObj} mutableCopy];
        }
        if (!doc || ![doc[@"announcements"] isKindOfClass:[NSArray class]]) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, nil, @"云端公告数据格式异常"); });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(doc, sha, nil); });
    }] resume];
}

- (void)putDocument:(NSDictionary *)doc
              token:(NSString *)token
                sha:(NSString *)sha
            message:(NSString *)message
         completion:(void (^)(BOOL success, NSData * _Nullable updatedData, NSString * _Nullable message))completion {
    NSError *jsonError = nil;
    NSData *docData = [NSJSONSerialization dataWithJSONObject:doc options:NSJSONWritingPrettyPrinted error:&jsonError];
    if (!docData || jsonError) {
        completion(NO, nil, @"生成公告数据失败");
        return;
    }
    // 追加换行，保持 announcements.json 的可读格式
    NSMutableData *finalData = [docData mutableCopy];
    [finalData appendBytes:"\n" length:1];

    NSDictionary *payload = @{
        @"message": message ?: @"chore: update cloud announcements",
        @"content": [finalData base64EncodedStringWithOptions:0],
        @"sha": sha,
        @"branch": @"main",
    };
    NSData *bodyData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    NSURLRequest *req = [self requestWithURL:kYXAdminContentsURL method:@"PUT" token:token bodyData:bodyData];
    __weak typeof(self) weakSelf = self;
    [[self.session dataTaskWithRequest:req
        completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
        YXAnnouncementAdmin *strongSelf = weakSelf;
        if (!strongSelf) return;
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        if (error) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, nil, @"上传云端公告失败，请检查网络后重试"); });
            return;
        }
        if (!http || http.statusCode < 200 || http.statusCode >= 300) {
            NSString *msg = [strongSelf errorMessageFromData:data fallback:[NSString stringWithFormat:@"上传云端公告失败（HTTP %ld）", (long)(http ? http.statusCode : 0)]];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, nil, msg); });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(YES, finalData, nil); });
    }] resume];
}

#pragma mark - 新增 / 删除

- (void)addAnnouncementWithTitle:(NSString *)title
                         authors:(nullable NSArray<NSString *> *)authors
                            time:(nullable NSString *)time
                            body:(NSString *)body
                      completion:(void (^)(BOOL, NSData * _Nullable, NSString * _Nullable))completion {
    if (!completion) return;
    NSString *cleanTitle = [title stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *cleanBody = body ?: @"";
    if (cleanTitle.length == 0) {
        completion(NO, nil, @"请填写公告标题");
        return;
    }
    if ([cleanBody stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length == 0) {
        completion(NO, nil, @"请填写公告正文");
        return;
    }
    if (!self.isVerified) {
        completion(NO, nil, @"请先验证开发者身份");
        return;
    }

    NSDateFormatter *df = [NSDateFormatter new];
    df.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    df.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    df.dateFormat = @"yyyy-MM-dd'T'HH:mm:ssXXXXX";

    NSString *uuid = [[[NSUUID UUID] UUIDString] stringByReplacingOccurrencesOfString:@"-" withString:@""].lowercaseString;
    NSString *annId = [@"ann-" stringByAppendingString:[uuid substringToIndex:MIN((NSUInteger)10, uuid.length)]];

    NSMutableDictionary *item = [@{
        @"id": annId,
        @"title": cleanTitle,
        @"published_at": [df stringFromDate:[NSDate date]],
        @"body": cleanBody,
    } mutableCopy];
    if (authors.count > 0) item[@"authors"] = authors;
    NSString *cleanTime = [time stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (cleanTime.length > 0) item[@"time"] = cleanTime;

    NSString *token = self.verifiedToken;
    __weak typeof(self) weakSelf = self;
    [self fetchRemoteDocumentWithToken:token completion:^(NSMutableDictionary * _Nullable doc, NSString * _Nullable sha, NSString * _Nullable errorMessage) {
        YXAnnouncementAdmin *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (!doc || sha.length == 0) {
            completion(NO, nil, errorMessage ?: @"读取云端公告失败");
            return;
        }
        NSMutableArray *list = [doc[@"announcements"] mutableCopy];
        [list insertObject:item atIndex:0];
        doc[@"announcements"] = list;
        [strongSelf putDocument:doc token:token sha:sha message:@"chore: add cloud announcement" completion:completion];
    }];
}

- (void)deleteAnnouncementWithId:(NSString *)announcementId
                      completion:(void (^)(BOOL, NSData * _Nullable, NSString * _Nullable))completion {
    if (!completion) return;
    if (announcementId.length == 0) {
        completion(NO, nil, @"当前公告缺少标识，无法删除");
        return;
    }
    if (!self.isVerified) {
        completion(NO, nil, @"请先验证开发者身份");
        return;
    }
    NSString *token = self.verifiedToken;
    __weak typeof(self) weakSelf = self;
    [self fetchRemoteDocumentWithToken:token completion:^(NSMutableDictionary * _Nullable doc, NSString * _Nullable sha, NSString * _Nullable errorMessage) {
        YXAnnouncementAdmin *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (!doc || sha.length == 0) {
            completion(NO, nil, errorMessage ?: @"读取云端公告失败");
            return;
        }
        NSMutableArray *list = [doc[@"announcements"] mutableCopy];
        NSInteger found = -1;
        for (NSUInteger i = 0; i < list.count; i++) {
            id item = list[i];
            if ([item isKindOfClass:[NSDictionary class]] && [((NSDictionary *)item)[@"id"] isEqual:announcementId]) {
                found = (NSInteger)i;
                break;
            }
        }
        if (found < 0) {
            completion(NO, nil, @"云端未找到这条公告，可能已被删除");
            return;
        }
        [list removeObjectAtIndex:(NSUInteger)found];
        doc[@"announcements"] = list;
        [strongSelf putDocument:doc token:token sha:sha message:@"chore: delete cloud announcement" completion:completion];
    }];
}

@end