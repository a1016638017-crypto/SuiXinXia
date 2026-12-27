//
//  YXAnnouncementAdmin.m
//  随心下 —— 云公告管理（管理员账号登录后写入 / 删除 / 编辑 / 置顶云端 announcements.json）
//
//  权限来源已统一为 YXUserAccountManager 的管理员账号登录：
//    - 仅在已登录且角色为 admin 时，才使用账号登录后解密得到的 GitHub 发布凭证；
//    - 旧的「选择开发者验证密钥文件」流程已移除。
//

#import "YXAnnouncementAdmin.h"
#import "YXUserAccountManager.h"

static NSString *const kYXAdminContentsURL = @"https://api.github.com/repos/a1016638017-crypto/SuiXinXia/contents/announcements.json";

@interface YXAnnouncementAdmin ()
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

- (nullable NSString *)verifiedToken {
    YXUserAccountManager *manager = [YXUserAccountManager shared];
    if (!manager.canManageAnnouncements) return nil;
    return manager.token;
}

- (BOOL)isVerified {
    return self.verifiedToken.length > 0;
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
                          pinned:(BOOL)pinned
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
    YXUserAccountManager *manager = [YXUserAccountManager shared];
    if (!self.isVerified) {
        completion(NO, nil, @"请先登录管理员账号");
        return;
    }
    if (!manager.canPublishAnnouncements) {
        completion(NO, nil, @"当前账号没有发布云公告权限，请联系一级权限账号在「高级管理」中开启。");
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
    if (pinned) item[@"pinned"] = @YES;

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
        if (pinned) {
            NSInteger pinnedCount = 0;
            for (id existing in list) {
                if ([existing isKindOfClass:[NSDictionary class]]) {
                    id p = ((NSDictionary *)existing)[@"pinned"];
                    BOOL isPinned = NO;
                    if ([p isKindOfClass:[NSNumber class]]) {
                        isPinned = [p boolValue];
                    } else if ([p isKindOfClass:[NSString class]]) {
                        NSString *pText = [(NSString *)p lowercaseString];
                        isPinned = [pText isEqualToString:@"true"] || [pText isEqualToString:@"1"];
                    }
                    if (isPinned) pinnedCount++;
                }
            }
            if (pinnedCount >= 3) {
                completion(NO, nil, @"最多只能置顶 3 条公告，请先取消其他公告的置顶");
                return;
            }
        }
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
    YXUserAccountManager *manager = [YXUserAccountManager shared];
    if (!self.isVerified) {
        completion(NO, nil, @"请先登录管理员账号");
        return;
    }
    if (!manager.canDeleteAnnouncements) {
        completion(NO, nil, @"当前账号没有删除云公告权限，请联系一级权限账号在「高级管理」中开启。");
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

- (void)updateAnnouncementWithId:(NSString *)announcementId
                           title:(NSString *)title
                         authors:(nullable NSArray<NSString *> *)authors
                            time:(nullable NSString *)time
                            body:(NSString *)body
                          pinned:(BOOL)pinned
                      completion:(void (^)(BOOL, NSData * _Nullable, NSString * _Nullable))completion {
    if (!completion) return;
    if (announcementId.length == 0) {
        completion(NO, nil, @"当前公告缺少标识，无法编辑");
        return;
    }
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
    YXUserAccountManager *manager = [YXUserAccountManager shared];
    if (!self.isVerified) {
        completion(NO, nil, @"请先登录管理员账号");
        return;
    }
    if (!manager.canEditAnnouncements) {
        completion(NO, nil, @"当前账号没有编辑云公告权限，请联系一级权限账号在「高级管理」中开启。");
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
        if (pinned) {
            NSInteger pinnedCount = 0;
            for (NSUInteger i = 0; i < list.count; i++) {
                if ((NSInteger)i == found) continue;
                id item = list[i];
                if (![item isKindOfClass:[NSDictionary class]]) continue;
                id p = ((NSDictionary *)item)[@"pinned"];
                BOOL isPinned = NO;
                if ([p isKindOfClass:[NSNumber class]]) isPinned = [p boolValue];
                else if ([p isKindOfClass:[NSString class]]) {
                    NSString *pText = [(NSString *)p lowercaseString];
                    isPinned = [pText isEqualToString:@"true"] || [pText isEqualToString:@"1"];
                }
                if (isPinned) pinnedCount++;
            }
            if (pinnedCount >= 3) {
                completion(NO, nil, @"最多只能置顶 3 条公告，请先取消其他公告的置顶");
                return;
            }
        }
        NSMutableDictionary *updated = [((NSDictionary *)list[(NSUInteger)found]) mutableCopy];
        updated[@"title"] = cleanTitle;
        updated[@"body"] = cleanBody;
        NSString *cleanTime = [time stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (authors.count > 0) updated[@"authors"] = authors;
        else [updated removeObjectForKey:@"authors"];
        if (cleanTime.length > 0) updated[@"time"] = cleanTime;
        else [updated removeObjectForKey:@"time"];
        if (pinned) updated[@"pinned"] = @YES;
        else [updated removeObjectForKey:@"pinned"];
        // 保留原有 id / published_at 等字段
        list[(NSUInteger)found] = updated;
        doc[@"announcements"] = list;
        [strongSelf putDocument:doc token:token sha:sha message:@"chore: edit cloud announcement" completion:completion];
    }];
}

- (void)setAnnouncementPinned:(BOOL)pinned
               announcementId:(NSString *)announcementId
                   completion:(void (^)(BOOL, NSData * _Nullable, NSString * _Nullable))completion {
    if (!completion) return;
    if (announcementId.length == 0) {
        completion(NO, nil, @"当前公告缺少标识，无法修改置顶状态");
        return;
    }
    YXUserAccountManager *manager = [YXUserAccountManager shared];
    if (!self.isVerified) {
        completion(NO, nil, @"请先登录管理员账号");
        return;
    }
    if (!manager.canEditAnnouncements) {
        completion(NO, nil, @"当前账号没有编辑云公告权限，请联系一级权限账号在「高级管理」中开启。");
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
        if (pinned) {
            NSInteger pinnedCount = 0;
            for (NSUInteger i = 0; i < list.count; i++) {
                if ((NSInteger)i == found) continue;
                id item = list[i];
                if (![item isKindOfClass:[NSDictionary class]]) continue;
                id p = ((NSDictionary *)item)[@"pinned"];
                BOOL isPinned = NO;
                if ([p isKindOfClass:[NSNumber class]]) isPinned = [p boolValue];
                else if ([p isKindOfClass:[NSString class]]) {
                    NSString *pText = [(NSString *)p lowercaseString];
                    isPinned = [pText isEqualToString:@"true"] || [pText isEqualToString:@"1"];
                }
                if (isPinned) pinnedCount++;
            }
            if (pinnedCount >= 3) {
                completion(NO, nil, @"最多只能置顶 3 条公告，请先取消其他公告的置顶");
                return;
            }
        }
        NSMutableDictionary *updated = [((NSDictionary *)list[(NSUInteger)found]) mutableCopy];
        if (pinned) updated[@"pinned"] = @YES;
        else [updated removeObjectForKey:@"pinned"];
        list[(NSUInteger)found] = updated;
        doc[@"announcements"] = list;
        NSString *message = pinned ? @"chore: pin cloud announcement" : @"chore: unpin cloud announcement";
        [strongSelf putDocument:doc token:token sha:sha message:message completion:completion];
    }];
}

@end