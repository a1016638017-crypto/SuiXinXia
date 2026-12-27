//
//  YXDrivesXunlei.m
//  随心下 —— 迅雷网盘分享解析器（纯 ObjC 移植自云析 iOS）
//  浏览匿名即可；下载需要网页登录态（localStorage 凭证），转存临时目录 → 取直链 → 删除转存
//

#import "YXDrives.h"
#import "YXUtil.h"
#import "YXHTTP.h"

static NSString *const kXLWebClientId = @"Xqp0kJBXWhwaTpB6";
static NSString *const kXLWebVersion = @"1.93.10";
static NSString *const kXLWebHost = @"pan.xunlei.com";
static NSString *const kXLAppUA = @"ANDROID-com.xunlei.downloadprovider/8.31.0.9726 netWorkType/5G appid/40 deviceName/Xiaomi_M2004j7ac deviceModel/M2004J7AC OSVersion/12 protocolVersion/301 platformVersion/10 sdkVersion/512000 Oauth2Client/0.9 (Linux 4_14_186-perf-gddfs8vbb238b) (JAVA 0)";
static NSString *const kXLWebUA = @"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36";
static NSString *const kXLPanBase = @"https://api-pan.xunlei.com/drive/v1";

static NSArray<NSString *> *XLSalts(void) {
    return @[
        @"DVM8BRQfJWDsIE0JbH5GCUM0z0jU1yGymBTj4Eyloazv1F+w0G7ig", @"T", @"a1fUxfjOO1/dW++DpGupRgw9P93L",
        @"aktKbp+/lQc3MvlMHIupt65LjAgJOL6ttMFvTKK+7+WKubSf9rT", @"SB/ne9FQUnQmWz4Wuv9KqKfGOBOCUubpHpECxOHfD4hNoMclYA2Yq",
        @"sOZFBQ8IMFy3OFjAIf/eA65iqFvS9TIKzLyrhiT6", @"ZhJdLgL7MGh2GanboB0yk", @"Osf", @"v",
    ];
}

static NSString * _Nullable XLJwtField(NSString *token, NSString *key) {
    NSArray<NSString *> *parts = [token componentsSeparatedByString:@"."];
    if (parts.count < 2) return nil;
    NSString *payload = [parts[1] stringByReplacingOccurrencesOfString:@"-" withString:@"+"];
    payload = [payload stringByReplacingOccurrencesOfString:@"_" withString:@"/"];
    while (payload.length % 4 != 0) payload = [payload stringByAppendingString:@"="];
    NSData *data = [[NSData alloc] initWithBase64EncodedString:payload options:NSDataBase64DecodingIgnoreUnknownCharacters];
    id json = YJParseData(data);
    if (![json isKindOfClass:[NSDictionary class]]) return nil;
    return YJStr(json, key);
}

/// 解析登录页读出的凭证（encodeURIComponent 过的 JSON）→ @{access, deviceId, captcha, sub, nickname}；无效返回 nil
static NSDictionary<NSString *, NSString *> * _Nullable XLTokens(NSString *stored) {
    if (stored.length == 0) return nil;
    NSString *text = [stored stringByRemovingPercentEncoding] ?: stored;
    id json = YJParseText(text);
    if (![json isKindOfClass:[NSDictionary class]]) return nil;
    NSString *access = YJStrAny(json, @[@"access_token", @"accessToken"]);
    if (access.length == 0) return nil;
    NSString *sub = YJStrAny(json, @[@"sub", @"user_id", @"userId"]);
    if (sub.length == 0) sub = XLJwtField(access, @"sub") ?: @"";
    return @{
        @"access": access,
        @"deviceId": YJStrAny(json, @[@"device_id", @"deviceId"]),
        @"captcha": YJStrAny(json, @[@"captcha_token", @"captchaToken"]),
        @"sub": sub,
        @"nickname": YJStrAny(json, @[@"nick_name", @"nickname", @"name", @"user_name"]),
    };
}

/// 保存前校验：拿到凭证且 access_token 未过期
NSString * _Nullable YXXunleiValidate(NSString *stored) {
    NSDictionary *tokens = XLTokens(stored);
    if (!tokens) return nil;
    long long exp = XLJwtField(tokens[@"access"], @"exp").longLongValue;
    if (exp > 0 && exp < (long long)[[NSDate date] timeIntervalSince1970]) return nil;
    NSString *nickname = tokens[@"nickname"];
    return nickname ?: @"";
}

@interface YXXunleiResolver : NSObject <YXShareResolver>
@end

@implementation YXXunleiResolver {
    NSObject *_lock;
    NSMutableDictionary<NSString *, NSDictionary *> *_captchas;   // deviceId → @{token, expires}
    NSMutableDictionary<NSString *, NSString *> *_passCodes;     // shareId → pwd
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _lock = [NSObject new];
        _captchas = [NSMutableDictionary dictionary];
        _passCodes = [NSMutableDictionary dictionary];
    }
    return self;
}

- (NSString *)captchaForDeviceId:(NSString *)deviceId action:(NSString *)action sub:(NSString *)sub fallback:(NSString *)fallback force:(BOOL)force {
    if (!force) {
        @synchronized (_lock) {
            NSDictionary *cached = _captchas[deviceId ?: @""];
            if (cached && [cached[@"expires"] doubleValue] > [[NSDate date] timeIntervalSince1970]) return cached[@"token"];
        }
    }
    long long ts = (long long)([[NSDate date] timeIntervalSince1970] * 1000);
    NSString *h = [NSString stringWithFormat:@"%@%@%@%@%lld", kXLWebClientId, kXLWebVersion, kXLWebHost, deviceId ?: @"", ts];
    for (NSString *salt in XLSalts()) h = YXMD5Hex([h stringByAppendingString:salt]);
    NSDictionary *body = @{
        @"client_id": kXLWebClientId, @"action": action ?: @"", @"device_id": deviceId ?: @"",
        @"meta": @{
            @"username": @"", @"phone_number": @"", @"email": @"", @"package_name": kXLWebHost,
            @"client_version": kXLWebVersion, @"captcha_sign": [@"1." stringByAppendingString:h],
            @"timestamp": [NSString stringWithFormat:@"%lld", ts], @"user_id": sub ?: @"",
        },
    };
    NSData *data = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    YXResponse *r = [[YXHTTPClient shared] send:@"https://xluser-ssl.xunlei.com/v1/shield/captcha/init"
                                          method:@"POST"
                                         headers:@{
                                             @"Accept": @"*/*", @"Content-Type": @"text/plain;charset=UTF-8",
                                             @"Origin": @"https://pan.xunlei.com", @"Referer": @"https://pan.xunlei.com/",
                                             @"User-Agent": YXUserAgentChrome,
                                         }
                                            body:data
                                 followRedirects:YES
                                         timeout:20
                                           error:nil];
    if (!r) return fallback;
    id json = YJParseData(r.data);
    NSString *token = YJStr(json, @"captcha_token");
    if (token.length == 0) return fallback;
    NSInteger ttl = MAX(60, YJHas(json, @"expires_in") ? YJInt(json, @"expires_in") : 300);
    double expires = [[NSDate date] timeIntervalSince1970] + (double)(ttl - 30);
    @synchronized (_lock) {
        _captchas[deviceId ?: @""] = @{@"token": token, @"expires": @(expires)};
    }
    return token;
}

- (NSDictionary *)callURL:(NSString *)url method:(NSString *)method body:(NSDictionary *)body action:(NSString *)action tokens:(NSDictionary *)tokens error:(NSError **)error {
    NSString *deviceId = (tokens && [tokens[@"deviceId"] length] > 0) ? tokens[@"deviceId"] : YXDeviceHexId(@"xunlei.deviceid");
    NSString *captchaToken = @"";
    if (tokens) {
        captchaToken = [self captchaForDeviceId:deviceId action:action sub:tokens[@"sub"] ?: @"" fallback:tokens[@"captcha"] ?: @"" force:NO];
    }
    for (int attempt = 0; attempt < 2; attempt++) {
        NSMutableDictionary *headers = [NSMutableDictionary dictionaryWithDictionary:@{
            @"User-Agent": kXLWebUA, @"X-Device-Id": deviceId, @"X-Client-Version": @"8.31.0.9726",
            @"Content-Type": @"application/json", @"Origin": @"https://pan.xunlei.com", @"Referer": @"https://pan.xunlei.com/",
        }];
        if (tokens) headers[@"Authorization"] = [NSString stringWithFormat:@"Bearer %@", tokens[@"access"] ?: @""];
        if (captchaToken.length) headers[@"X-Captcha-Token"] = captchaToken;
        NSData *payload = body ? [NSJSONSerialization dataWithJSONObject:body options:0 error:nil] : nil;
        YXResponse *r = [[YXHTTPClient shared] send:url method:method ?: @"GET" headers:headers body:payload followRedirects:YES timeout:25 error:error];
        if (!r) return nil;
        id json = YJParseData(r.data);
        if (![json isKindOfClass:[NSDictionary class]]) {
            if (error) *error = YXError([NSString stringWithFormat:@"迅雷响应解析失败（HTTP %ld）", (long)r.status]);
            return nil;
        }
        NSString *err = YJStr(json, @"error");
        if (r.isSuccess && err.length == 0) {
            id data = YJNode(json, @"data");
            return [data isKindOfClass:[NSDictionary class]] ? data : json;
        }
        if (r.status == 401 || [err isEqualToString:@"unauthenticated"]) {
            if (error) *error = YXError(@"迅雷登录已过期，请在「账号」页重新登录");
            return nil;
        }
        if ([err isEqualToString:@"captcha_invalid"] && attempt == 0 && tokens) {
            captchaToken = [self captchaForDeviceId:deviceId action:action sub:tokens[@"sub"] ?: @"" fallback:@"" force:YES];
            if (captchaToken.length) continue;
        }
        NSString *message = YJStrAny(json, @[@"error_description", @"message"]);
        NSString *text;
        if (message.length) text = [@"迅雷：" stringByAppendingString:message];
        else if (err.length) text = err;
        else text = [NSString stringWithFormat:@"迅雷请求失败（HTTP %ld）", (long)r.status];
        if (error) *error = YXError(text);
        return nil;
    }
    if (error) *error = YXError(@"迅雷验证码刷新后仍失败，请稍后重试");
    return nil;
}

static NSArray<YXShareFile *> *XLFiles(id data) {
    NSMutableArray<YXShareFile *> *files = [NSMutableArray array];
    for (id item in YJArr(data, @"files")) {
        YXShareFile *f = [YXShareFile new];
        f.fileId = YJStr(item, @"id");
        f.name = YJStr(item, @"name");
        f.size = YJLongLong(item, @"size");
        f.isDir = [YJStr(item, @"kind") isEqualToString:@"drive#folder"];
        f.parentId = YJStr(item, @"parent_id");
        f.modified = [YXPrefix(YJStr(item, @"modified_time"), 16) stringByReplacingOccurrencesOfString:@"T" withString:@" "];
        [files addObject:f];
    }
    return files;
}

- (NSDictionary *)sharePageShareId:(NSString *)shareId pwd:(NSString *)pwd pageToken:(NSString *)pageToken tokens:(NSDictionary *)tokens error:(NSError **)error {
    NSString *url = [NSString stringWithFormat:
        @"%@/share?share_id=%@&pass_code=%@&limit=100&page_token=%@&thumbnail_size=SIZE_SMALL",
        kXLPanBase, shareId ?: @"", [YXHTTPClient queryEncode:pwd], [YXHTTPClient queryEncode:pageToken ?: @""]];
    NSDictionary *data = [self callURL:url method:@"GET" body:nil action:@"GET:/drive/v1/share" tokens:tokens error:error];
    if (!data) return nil;
    NSString *status = YJStr(data, @"share_status");
    if ([status isEqualToString:@"PASS_CODE_EMPTY"] || [status isEqualToString:@"PASS_CODE_NEED"]) {
        if (error) *error = YXError(@"该迅雷分享需要提取码");
        return nil;
    }
    if ([status isEqualToString:@"PASS_CODE_ERROR"]) {
        if (error) *error = YXError(@"迅雷提取码错误");
        return nil;
    }
    return data;
}

- (YXShareSession *)openShare:(YXParsedShare *)share cookie:(NSString *)cookie error:(NSError **)error {
    NSString *code = share.pwd ?: @"";
    @synchronized (_lock) { _passCodes[share.shareId ?: @""] = code; }
    NSDictionary *data = [self sharePageShareId:share.shareId pwd:code pageToken:@"" tokens:XLTokens(cookie) error:error];
    if (!data) return nil;
    NSString *title = YJStr(data, @"title");
    YXShareSession *session = [YXShareSession new];
    session.platform = YXSharePlatformXunlei;
    session.shareId = share.shareId ?: @"";
    session.token = YJStr(data, @"pass_code_token");
    session.title = title.length ? title : @"迅雷分享";
    session.rootId = @"";
    return session;
}

- (NSArray<YXShareFile *> *)listSession:(YXShareSession *)session dirId:(NSString *)dirId cookie:(NSString *)cookie error:(NSError **)error {
    NSDictionary *tokens = XLTokens(cookie);
    NSString *pwd;
    @synchronized (_lock) { pwd = _passCodes[session.shareId ?: @""] ?: @""; }
    NSMutableArray<YXShareFile *> *all = [NSMutableArray array];
    NSString *pageToken = @"";
    for (int i = 0; i < 100; i++) {
        NSDictionary *data;
        if (dirId.length == 0 || [dirId isEqualToString:@"0"]) {
            data = [self sharePageShareId:session.shareId pwd:pwd pageToken:pageToken tokens:tokens error:error];
        } else {
            NSString *url = [NSString stringWithFormat:
                @"%@/share/detail?share_id=%@&parent_id=%@&pass_code_token=%@&limit=100&page_token=%@&thumbnail_size=SIZE_SMALL",
                kXLPanBase, session.shareId, dirId, [YXHTTPClient queryEncode:session.token ?: @""], [YXHTTPClient queryEncode:pageToken]];
            data = [self callURL:url method:@"GET" body:nil action:@"GET:/drive/v1/share/detail" tokens:tokens error:error];
        }
        if (!data) return nil;
        [all addObjectsFromArray:XLFiles(data)];
        NSString *next = YJStr(data, @"next_page_token");
        pageToken = next ?: @"";
        if (pageToken.length == 0) break;
    }
    return all;
}

- (YXDownloadLink *)downloadLinkForSession:(YXShareSession *)session file:(YXShareFile *)file cookie:(NSString *)cookie error:(NSError **)error {
    NSDictionary *tokens = XLTokens(cookie);
    if (!tokens) {
        if (error) *error = YXError(@"迅雷网盘需要登录后才能下载，请先在「账号」页登录");
        return nil;
    }
    // ① 临时目录
    NSString *filter = [YXHTTPClient queryEncode:@"{\"trashed\":{\"eq\":false}}"];
    NSString *rootURL = [NSString stringWithFormat:@"%@/files?parent_id=&page_token=&limit=100&with_audit=true&filters=%@", kXLPanBase, filter];
    NSDictionary *root = [self callURL:rootURL method:@"GET" body:nil action:@"GET:/drive/v1/files" tokens:tokens error:error];
    if (!root) return nil;
    NSString *dirId = @"";
    for (YXShareFile *f in XLFiles(root)) {
        if (f.isDir && [f.name isEqualToString:@"YunX临时转存"]) { dirId = f.fileId; break; }
    }
    if (dirId.length == 0) {
        NSDictionary *created = [self callURL:[kXLPanBase stringByAppendingString:@"/files"] method:@"POST"
                                         body:@{@"kind": @"drive#folder", @"name": @"YunX临时转存", @"parent_id": @"", @"space": @""}
                                       action:@"POST:/drive/v1/files" tokens:tokens error:error];
        if (!created) return nil;
        dirId = YJStr(created, @"id");
    }
    if (dirId.length == 0) {
        if (error) *error = YXError(@"迅雷创建临时目录失败");
        return nil;
    }
    // ② 转存
    NSDictionary *restored = [self callURL:[kXLPanBase stringByAppendingString:@"/share/restore"] method:@"POST"
                                      body:@{
                                          @"share_id": session.shareId ?: @"", @"pass_code_token": session.token ?: @"", @"parent_id": dirId,
                                          @"ancestor_ids": @[], @"file_ids": @[file.fileId ?: @""], @"specify_parent_id": @YES,
                                      }
                                    action:@"POST:/drive/v1/share/restore" tokens:tokens error:error];
    if (!restored) return nil;
    NSString *newId = @"";
    id traceJSON = YJParseText(YJStr(YJNode(restored, @"params"), @"trace_file_ids"));
    if ([traceJSON isKindOfClass:[NSDictionary class]]) newId = YJStr(traceJSON, file.fileId ?: @"");
    if (newId.length == 0) newId = YJStr(restored, @"file_id");
    if (newId.length == 0) {
        if (error) *error = YXError(@"迅雷转存失败（网盘空间不足时也会失败）");
        return nil;
    }
    // ③ 取直链（转存是异步的，直链为空时稍等重试）
    NSString *url = @"";
    long long size = file.size;
    for (int attempt = 0; attempt < 6; attempt++) {
        if (attempt > 0) [NSThread sleepForTimeInterval:1.0];
        NSString *detailURL = [NSString stringWithFormat:@"%@/files/%@?_magic=2021&usage=PLAY&thumbnail_size=SIZE_LARGE&with=task", kXLPanBase, newId];
        NSDictionary *detail = [self callURL:detailURL method:@"GET" body:nil
                                      action:[NSString stringWithFormat:@"GET:/drive/v1/files/%@", newId] tokens:tokens error:error];
        if (!detail) return nil;
        url = YJStr(YJNode(YJNode(detail, @"links"), @"application/octet-stream"), @"url");
        if (url.length == 0) url = YJStr(detail, @"web_content_link");
        long long dsize = YJLongLong(detail, @"size");
        if (dsize > 0) size = dsize;
        if (url.length) break;
    }
    // 清理临时转存（失败也无妨）
    [self callURL:[kXLPanBase stringByAppendingString:@"/files:batchDelete"] method:@"POST"
             body:@{@"ids": @[newId], @"space": @""}
           action:@"POST:/drive/v1/files:batchDelete" tokens:tokens error:nil];
    if (url.length == 0) {
        if (error) *error = YXError(@"迅雷未返回下载链接，请稍后重试");
        return nil;
    }
    // 迅雷直链必须用官方 App UA，浏览器 UA 会被 CDN 降级
    YXDownloadLink *link = [YXDownloadLink new];
    link.fileName = file.name;
    link.url = url;
    link.size = size;
    link.headers = @{@"User-Agent": kXLAppUA};
    return link;
}

@end

id<YXShareResolver> YXMakeXunleiResolver(void) { return [YXXunleiResolver new]; }