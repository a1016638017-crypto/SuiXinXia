//
//  YXDrivesPan123Baidu.m
//  随心下 —— 123 云盘 / 百度网盘 分享解析器（纯 ObjC 移植自云析 iOS）
//

#import "YXDrives.h"
#import "YXUtil.h"
#import "YXHTTP.h"

#pragma mark - 123 云盘

static NSString *const kP123WebUA = @"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/127.0.0.0 Safari/537.36";
static NSString *const kP123DartUA = @"Dart/3.12 (dart:io)";
static NSString *const kP123Referer = @"https://yun.123pan.cn/";
static NSString *const kP123SignTable = @"adefghlmyijnopkqrstubcvwsz";

@interface YXPan123Resolver : NSObject <YXShareResolver>
@end

@implementation YXPan123Resolver

+ (NSString *)crc32Hex:(NSString *)text {
    NSData *data = [text ?: @"" dataUsingEncoding:NSUTF8StringEncoding];
    return [NSString stringWithFormat:@"%x", YXCRC32(data)];
}

/// auth-key = crc32(把 UTC「ts+16h」的 yyyyMMddHHmm 逐位查表替换)；auth-value = "ts-random-crc32(ts|random|path|web|3|auth-key)"
+ (NSArray<NSString *> *)makeSign:(NSString *)path ts:(long long)ts {
    static NSDateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [NSDateFormatter new];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.timeZone = [NSTimeZone timeZoneWithName:@"UTC"];
        formatter.dateFormat = @"yyyyMMddHHmm";
    });
    NSString *minute;
    @synchronized (formatter) {
        minute = [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)(ts + 57600)]];
    }
    NSMutableString *substituted = [NSMutableString stringWithCapacity:minute.length];
    for (NSUInteger i = 0; i < minute.length; i++) {
        unichar c = [minute characterAtIndex:i];
        if (c >= '0' && c <= '9') {
            unichar mapped = [kP123SignTable characterAtIndex:(NSUInteger)(c - '0')];
            [substituted appendFormat:@"%C", mapped];
        }
    }
    NSString *authKey = [self crc32Hex:substituted];
    long long random = (long long)arc4random_uniform(10000000);
    NSString *signSource = [NSString stringWithFormat:@"%lld|%lld|%@|web|3|%@", ts, random, path ?: @"", authKey];
    NSString *value = [NSString stringWithFormat:@"%lld-%lld-%@", ts, random, [self crc32Hex:signSource]];
    return @[authKey, value];
}

+ (NSDictionary *)authHeaders:(NSString *)path token:(NSString *)token platform:(NSString *)platform appVersion:(NSString *)appVersion {
    long long ts = (long long)[[NSDate date] timeIntervalSince1970];
    NSArray<NSString *> *sign = [self makeSign:path ts:ts];
    return @{
        @"platform": platform ?: @"web",
        @"app-version": appVersion ?: @"3",
        @"authorization": [@"Bearer " stringByAppendingString:token ?: @""],
        @"loginuuid": YXDeviceHexId(@"pan123.loginuuid"),
        @"auth-key": sign[0],
        @"auth-value": sign[1],
        @"User-Agent": kP123WebUA,
        @"Accept": @"application/json, text/plain, */*",
    };
}

+ (void)failWithJSON:(id)json fallback:(NSString *)fallback error:(NSError **)error {
    NSInteger code = YJHas(json, @"code") ? YJInt(json, @"code") : -1;
    if (code != 0) {
        NSString *message = YJStr(json, @"message");
        if (error) *error = YXError([NSString stringWithFormat:@"%@（code=%ld）", message.length ? message : (fallback ?: @"请求失败"), (long)code]);
    }
}

+ (BOOL)checkOK:(id)json fallback:(NSString *)fallback error:(NSError **)error {
    NSInteger code = YJHas(json, @"code") ? YJInt(json, @"code") : -1;
    if (code == 0) return YES;
    NSString *message = YJStr(json, @"message");
    if (error) *error = YXError([NSString stringWithFormat:@"%@（code=%ld）", message.length ? message : (fallback ?: @"请求失败"), (long)code]);
    return NO;
}

/// 账号密码登录：user.123pan.cn（另一个站），成功判定是 code == 200
+ (NSString *)passwordLoginAccount:(NSString *)account password:(NSString *)password error:(NSError **)error {
    NSString *passport = YXTrim(account ?: @"");
    if (passport.length == 0 || password.length == 0) {
        if (error) *error = YXError(@"请输入账号和密码");
        return nil;
    }
    NSDictionary *headers = @{
        @"platform": @"web", @"app-version": @"132", @"loginuuid": YXDeviceHexId(@"pan123.loginuuid"),
        @"Origin": @"https://user.123pan.cn", @"Referer": @"https://user.123pan.cn/", @"User-Agent": kP123WebUA,
    };
    NSError *netError = nil;
    YXResponse *response = [[YXHTTPClient shared] postJSON:@"https://user.123pan.cn/api/user/sign_in"
                                                     object:@{@"passport": passport, @"password": password ?: @"", @"remember": @NO}
                                                    headers:headers
                                                      error:&netError];
    if (!response) {
        if (error) *error = YXError(@"网络异常，无法连接 123 登录服务，请稍后重试");
        return nil;
    }
    id json = YJParseData(response.data);
    NSString *token = json ? YJStr(YJNode(json, @"data"), @"token") : @"";
    if (response.isSuccess && YJInt(json, @"code") == 200 && token.length) return token;
    NSString *message = [YJStr(json, @"message") lowercaseString];
    NSArray<NSString *> *frequent = @[@"频繁", @"频率", @"次数", @"稍后"];
    NSArray<NSString *> *captcha = @[@"验证码", @"滑块", @"安全验证", @"captcha", @"verify"];
    NSArray<NSString *> *banned = @[@"冻结", @"封禁", @"封停", @"注销", @"禁用"];
    for (NSString *kw in frequent) if ([message containsString:kw]) { if (error) *error = YXError(@"123 登录请求过于频繁，请稍后重试"); return nil; }
    for (NSString *kw in captcha) if ([message containsString:kw]) { if (error) *error = YXError(@"123 要求额外安全验证，请稍后重试或在官方 App 登录一次"); return nil; }
    for (NSString *kw in banned) if ([message containsString:kw]) { if (error) *error = YXError(@"123 账号暂时不可登录，请先在官方客户端检查账号状态"); return nil; }
    if (error) *error = YXError(@"123 登录失败，请检查账号和密码后重试");
    return nil;
}

+ (NSString *)fetchNickname:(NSString *)token error:(NSError **)error {
    YXResponse *response = [[YXHTTPClient shared] get:@"https://yun.123pan.cn/b/api/user/info"
                                               headers:[self authHeaders:@"/b/api/user/info" token:token platform:@"web" appVersion:@"3"]
                                                 error:nil];
    if (!response) return nil;
    id json = YJParseData(response.data);
    if (![json isKindOfClass:[NSDictionary class]] || YJInt(json, @"code") != 0 || ![YJNode(json, @"data") isKindOfClass:[NSDictionary class]]) {
        if (error) *error = YXError(@"123 登录凭证无效或已过期，请重新登录");
        return nil;
    }
    return YJStr(YJNode(json, @"data"), @"Nickname");
}

- (YXShareSession *)openShare:(YXParsedShare *)share cookie:(NSString *)cookie error:(NSError **)error {
    NSString *code = share.pwd ?: @"";
    NSArray<YXShareFile *> *files = nil;
    if (![self pageShareKey:share.shareId pwd:code parent:@"0" page:1 files:&files hasMore:NULL error:error]) return nil;
    NSString *title = files.count == 1 ? files[0].name : share.shareId;
    YXShareSession *session = [YXShareSession new];
    session.platform = YXSharePlatformPan123;
    session.shareId = share.shareId ?: @"";
    session.token = code;
    session.title = title.length ? title : @"123 分享";
    session.rootId = @"0";
    return session;
}

- (NSArray<YXShareFile *> *)listSession:(YXShareSession *)session dirId:(NSString *)dirId cookie:(NSString *)cookie error:(NSError **)error {
    NSMutableArray<YXShareFile *> *all = [NSMutableArray array];
    for (NSInteger index = 1; index < 50; index++) {
        NSArray<YXShareFile *> *files = nil;
        BOOL hasMore = NO;
        if (![self pageShareKey:session.shareId pwd:session.token parent:dirId page:index files:&files hasMore:&hasMore error:error]) return nil;
        if (files.count) [all addObjectsFromArray:files];
        if (files.count == 0 || !hasMore) break;
    }
    return all;
}

- (BOOL)pageShareKey:(NSString *)shareKey pwd:(NSString *)pwd parent:(NSString *)parent page:(NSInteger)page
                files:(NSArray<YXShareFile *> **)outFiles hasMore:(BOOL *)outHasMore error:(NSError **)error {
    NSMutableString *url = [NSMutableString stringWithFormat:
        @"https://yun.123pan.cn/b/api/share/get?limit=100&next=0&orderBy=file_name&orderDirection=asc&shareKey=%@&ParentFileId=%@&Page=%ld",
        [YXHTTPClient queryEncode:shareKey], parent ?: @"0", (long)page];
    if (pwd.length) [url appendFormat:@"&SharePwd=%@", [YXHTTPClient queryEncode:pwd]];
    YXResponse *response = [[YXHTTPClient shared] get:url headers:@{@"User-Agent": kP123DartUA} error:error];
    if (!response) return NO;
    id json = YJParseData(response.data);
    if (![json isKindOfClass:[NSDictionary class]]) {
        if (error) *error = YXError([NSString stringWithFormat:@"123 响应解析失败（HTTP %ld）", (long)response.status]);
        return NO;
    }
    if (![self.class checkOK:json fallback:@"获取文件列表失败" error:error]) return NO;
    id data = YJNode(json, @"data");
    if (YJBool(data, @"Expired")) {
        if (error) *error = YXError(@"分享已失效");
        return NO;
    }
    NSMutableArray<YXShareFile *> *files = [NSMutableArray array];
    for (id item in YJArr(data, @"InfoList")) {
        YXShareFile *f = [YXShareFile new];
        f.fileId = YJStr(item, @"FileId");
        f.name = YJStr(item, @"FileName");
        f.size = YJLongLong(item, @"Size");
        f.isDir = YJInt(item, @"Type") == 1;
        f.parentId = YJStr(item, @"ParentFileId");
        f.token = [NSString stringWithFormat:@"%@|%@", YJStr(item, @"S3KeyFlag"), YJStr(item, @"Etag")];
        NSString *updateAt = YJStr(item, @"UpdateAt");
        f.modified = [[YXPrefix(updateAt, 16) stringByReplacingOccurrencesOfString:@"T" withString:@" "] copy];
        [files addObject:f];
    }
    if (outFiles) *outFiles = files;
    if (outHasMore) *outHasMore = ![YJStr(data, @"Next") isEqualToString:@"-1"];
    return YES;
}

/// 下载地址有两种形态：整段 base64，或 download-v2?params=<URL-safe base64>
+ (NSString *)decodeDownloadURL:(NSString *)raw {
    NSString *trimmed = YXTrim(raw ?: @"");
    NSRange scheme = [trimmed rangeOfString:@"://"];
    if (scheme.location == NSNotFound) {
        NSString *decoded = YXBase64URLDecodeToUTF8(trimmed);
        if (decoded && [[decoded lowercaseString] hasPrefix:@"http"]) return decoded;
        return nil;
    }
    NSRange params = [trimmed rangeOfString:@"params="];
    if (params.location == NSNotFound) return nil;
    NSString *tail = [trimmed substringFromIndex:NSMaxRange(params)];
    NSString *first = [[tail componentsSeparatedByString:@"&"] firstObject] ?: @"";
    return YXBase64URLDecodeToUTF8(first);
}

/// 带 auto_redirect=0 的直链 GET 回来是小 JSON：{"data":{"redirect_url":...}}，可能多跳
- (NSString *)followRedirect:(NSString *)start {
    NSString *url = start;
    NSDictionary *headers = @{@"Referer": kP123Referer, @"User-Agent": kP123DartUA, @"Range": @"bytes=0-8191"};
    for (int i = 0; i < 5; i++) {
        YXResponse *response = [[YXHTTPClient shared] send:url method:@"GET" headers:headers body:nil followRedirects:YES timeout:20 error:nil];
        if (!response || response.data.length > 8192) return url;
        NSString *text = YXTrim(response.text);
        if (![text hasPrefix:@"{"]) return url;
        id json = YJParseData(response.data);
        NSString *next = YJStr(YJNode(json, @"data"), @"redirect_url");
        if (next.length == 0) return url;
        url = next;
    }
    return url;
}

- (YXDownloadLink *)downloadLinkForSession:(YXShareSession *)session file:(YXShareFile *)file cookie:(NSString *)cookie error:(NSError **)error {
    if (cookie.length == 0) {
        if (error) *error = YXError(@"123 云盘需要登录后才能下载，请先在「账号」页登录");
        return nil;
    }
    NSArray<NSString *> *parts = [file.token componentsSeparatedByString:@"|"];
    NSDictionary *body = @{
        @"ShareKey": session.shareId ?: @"", @"FileID": file.fileId ?: @"",
        @"S3KeyFlag": parts.count > 0 ? parts[0] : @"", @"Size": @(file.size),
        @"Etag": parts.count > 1 ? parts[1] : @"",
    };
    NSString *path = @"/b/api/share/download/info";
    YXResponse *response = [[YXHTTPClient shared] postJSON:[@"https://www.123865.com" stringByAppendingString:path]
                                                     object:body
                                                    headers:[self.class authHeaders:path token:cookie platform:@"android" appVersion:@"39"]
                                                      error:error];
    if (!response) return nil;
    id json = YJParseData(response.data);
    if (![json isKindOfClass:[NSDictionary class]]) {
        if (error) *error = YXError([NSString stringWithFormat:@"123 响应解析失败（HTTP %ld）", (long)response.status]);
        return nil;
    }
    if (YJInt(json, @"code") == 401) {
        if (error) *error = YXError(@"123 登录已过期，请在「账号」页重新登录");
        return nil;
    }
    if (![self.class checkOK:json fallback:@"获取下载链接失败" error:error]) return nil;
    NSString *raw = YJStr(YJNode(json, @"data"), @"DownloadURL");
    if (raw.length == 0) {
        if (error) *error = YXError(@"123 未返回下载链接");
        return nil;
    }
    NSString *decoded = [self.class decodeDownloadURL:raw];
    NSString *real = [self followRedirect:decoded.length ? decoded : raw];
    YXDownloadLink *link = [YXDownloadLink new];
    link.fileName = file.name;
    link.url = real;
    link.size = file.size;
    link.headers = @{@"User-Agent": kP123WebUA, @"Referer": kP123Referer};
    return link;
}

@end

#pragma mark - 百度网盘

static NSString *const kBdWebUA = @"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36";
static NSString *const kBdNetdiskUA = @"netdisk;12.24.6;piano;android-android;16;JSbridge4.4.0;jointBridge;1.1.0";
static NSString *const kBdAppId = @"250528";
static NSString *const kBdTempDir = @"/YunX临时转存";

@interface YXBaiduResolver : NSObject <YXShareResolver>
@end

@implementation YXBaiduResolver {
    NSObject *_lock;
    NSString *_bdstoken;
    NSMutableDictionary<NSString *, NSDictionary<NSString *, NSString *> *> *_shareInfo;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _lock = [NSObject new];
        _shareInfo = [NSMutableDictionary dictionary];
    }
    return self;
}

+ (NSDictionary *)templateVariable:(NSString *)cookie fields:(NSString *)fields {
    NSString *url = [NSString stringWithFormat:
        @"https://pan.baidu.com/api/gettemplatevariable?clienttype=0&app_id=%@&web=1&fields=%@",
        kBdAppId, [YXHTTPClient queryEncode:fields]];
    YXResponse *response = [[YXHTTPClient shared] get:url headers:@{@"Cookie": cookie ?: @"", @"User-Agent": kBdWebUA} error:nil];
    if (!response) return nil;
    id json = YJParseData(response.data);
    if (![json isKindOfClass:[NSDictionary class]] || YJInt(json, @"errno") != 0) return nil;
    id result = YJNode(json, @"result");
    return [result isKindOfClass:[NSDictionary class]] ? result : nil;
}

+ (NSString *)fetchNickname:(NSString *)cookie error:(NSError **)error {
    if (![cookie containsString:@"BDUSS="]) {
        if (error) *error = YXError(@"Cookie 里缺少 BDUSS，请重新登录百度网盘");
        return nil;
    }
    NSDictionary *result = [self templateVariable:cookie fields:@"[\"username\"]"];
    if (!result) {
        if (error) *error = YXError(@"Cookie 无效或已过期，请重新登录百度网盘");
        return nil;
    }
    return YJStr(result, @"username");
}

- (NSString *)tokenForCookie:(NSString *)cookie error:(NSError **)error {
    NSString *cached;
    @synchronized (_lock) { cached = _bdstoken; }
    if (cached.length) return cached;
    NSString *value = YJStr([[self.class templateVariable:cookie fields:@"[\"bdstoken\"]"] mutableCopy], @"bdstoken");
    if (value.length == 0) {
        if (error) *error = YXError(@"获取 bdstoken 失败，请在「账号」页重新登录百度网盘");
        return nil;
    }
    @synchronized (_lock) { _bdstoken = value; }
    return value;
}

+ (BOOL)checkErrno:(id)json fallback:(NSString *)fallback error:(NSError **)error {
    NSInteger errCode = YJInt(json, @"errno");
    if (errCode == 0) return YES;
    NSString *message = YJStr(json, @"err_msg");
    if (message.length == 0) message = YJStr(json, @"show_msg");
    if (error) *error = YXError([NSString stringWithFormat:@"%@（errCode=%ld）", message.length ? message : (fallback ?: @"百度请求失败"), (long)errCode]);
    return NO;
}

+ (NSDictionary *)jsonFromResponse:(YXResponse *)response error:(NSError **)error {
    id json = YJParseData(response.data);
    if (![json isKindOfClass:[NSDictionary class]]) {
        if (error) *error = YXError([NSString stringWithFormat:@"百度响应解析失败（HTTP %ld）", (long)response.status]);
        return nil;
    }
    return json;
}

- (YXShareSession *)openShare:(YXParsedShare *)share cookie:(NSString *)cookie error:(NSError **)error {
    NSString *sekey = @"";
    if (share.pwd.length) {
        NSString *url = [NSString stringWithFormat:@"https://pan.baidu.com/share/verify?surl=%@", share.shareId];
        YXResponse *r = [[YXHTTPClient shared] postForm:url
                                                 fields:@[@[@"pwd", share.pwd], @[@"vcode_str", @""], @[@"vcode", @""]]
                                                headers:@{@"Cookie": cookie ?: @"", @"User-Agent": kBdWebUA,
                                                          @"Referer": [NSString stringWithFormat:@"https://pan.baidu.com/s/%@", share.shareId]}
                                        followRedirects:YES
                                                  error:error];
        if (!r) return nil;
        NSDictionary *json = [self.class jsonFromResponse:r error:error];
        if (!json) return nil;
        if (![self.class checkErrno:json fallback:@"验证提取码失败" error:error]) return nil;
        sekey = YJStr(json, @"randsk");
        if (sekey.length == 0) {
            if (error) *error = YXError(@"百度未返回分享密钥");
            return nil;
        }
    }
    NSArray<YXShareFile *> *firstFiles = nil;
    NSString *firstTitle = @"";
    if (![self pageSurl:share.shareId sekey:sekey dir:@"/" cookie:cookie page:1 title:&firstTitle files:&firstFiles error:error]) return nil;
    NSString *title = firstTitle.length ? firstTitle : (firstFiles.count == 1 ? firstFiles[0].name : @"百度分享");
    YXShareSession *session = [YXShareSession new];
    session.platform = YXSharePlatformBaidu;
    session.shareId = share.shareId ?: @"";
    session.token = sekey;
    session.title = title.length ? title : @"百度分享";
    session.rootId = @"/";
    return session;
}

- (NSArray<YXShareFile *> *)listSession:(YXShareSession *)session dirId:(NSString *)dirId cookie:(NSString *)cookie error:(NSError **)error {
    NSMutableArray<YXShareFile *> *all = [NSMutableArray array];
    for (NSInteger index = 1; index <= 100; index++) {
        NSArray<YXShareFile *> *files = nil;
        if (![self pageSurl:session.shareId sekey:session.token dir:dirId cookie:cookie page:index title:NULL files:&files error:error]) return nil;
        if (files.count) [all addObjectsFromArray:files];
        if (files.count < 100) break;
    }
    return all;
}

- (BOOL)pageSurl:(NSString *)surl sekey:(NSString *)sekey dir:(NSString *)dir cookie:(NSString *)cookie page:(NSInteger)page
            title:(NSString **)outTitle files:(NSArray<YXShareFile *> **)outFiles error:(NSError **)error {
    BOOL isRoot = dir.length == 0 || [dir isEqualToString:@"/"];
    NSMutableString *url = [NSMutableString stringWithFormat:
        @"https://pan.baidu.com/rest/2.0/xpan/share?method=list&shorturl=%@&page=%ld&num=100&root=%d&dir=%@",
        surl, (long)page, isRoot ? 1 : 0, [YXHTTPClient queryEncode:isRoot ? @"/" : dir]];
    if (sekey.length) [url appendFormat:@"&sekey=%@", sekey];
    NSString *authCookie = cookie ?: @"";
    if (sekey.length && ![authCookie containsString:@"BDCLND="]) {
        authCookie = authCookie.length ? [NSString stringWithFormat:@"%@; BDCLND=%@", authCookie, sekey] : [NSString stringWithFormat:@"BDCLND=%@", sekey];
    }
    NSMutableDictionary *headers = [NSMutableDictionary dictionaryWithDictionary:@{
        @"User-Agent": kBdWebUA, @"Referer": [NSString stringWithFormat:@"https://pan.baidu.com/s/%@", surl],
    }];
    if (authCookie.length) headers[@"Cookie"] = authCookie;
    YXResponse *response = [[YXHTTPClient shared] get:url headers:headers error:error];
    if (!response) return NO;
    NSDictionary *json = [self.class jsonFromResponse:response error:error];
    if (!json) return NO;
    NSInteger errCode = YJInt(json, @"errno");
    if (errCode != 0) {
        if (sekey.length == 0) {
            if (error) *error = YXError(errCode == -6 ? @"该分享需要提取码，或需要先在「账号」页登录百度网盘" : [NSString stringWithFormat:@"该分享需要提取码（errCode=%ld）", (long)errCode]);
            return NO;
        }
        return [self.class checkErrno:json fallback:@"获取分享文件列表失败" error:error];
    }
    @synchronized (_lock) {
        _shareInfo[surl ?: @""] = @{@"shareId": YJStr(json, @"share_id"), @"uk": YJStr(json, @"uk")};
    }
    NSMutableArray<YXShareFile *> *files = [NSMutableArray array];
    for (id item in YJArr(json, @"list")) {
        BOOL isDir = [YJStr(item, @"isdir") isEqualToString:@"1"];
        NSString *path = YJStr(item, @"path");
        YXShareFile *f = [YXShareFile new];
        f.fileId = isDir ? path : YJStr(item, @"fs_id");
        f.name = YJStr(item, @"server_filename");
        f.size = YJLongLong(item, @"size");
        f.isDir = isDir;
        f.parentId = path;
        f.token = path;
        f.modified = YXFormatDate(YJLongLong(item, @"server_mtime"));
        [files addObject:f];
    }
    if (outTitle) *outTitle = YJStr(json, @"title");
    if (outFiles) *outFiles = files;
    return YES;
}

- (YXDownloadLink *)downloadLinkForSession:(YXShareSession *)session file:(YXShareFile *)file cookie:(NSString *)cookie error:(NSError **)error {
    if (![cookie containsString:@"BDUSS="]) {
        if (error) *error = YXError(@"百度网盘需要登录后才能下载，请先在「账号」页登录");
        return nil;
    }
    NSDictionary *info;
    @synchronized (_lock) { info = _shareInfo[session.shareId ?: @""]; }
    if (!info) {
        if (![self pageSurl:session.shareId sekey:session.token dir:@"/" cookie:cookie page:1 title:NULL files:NULL error:nil]) {
            // 忽略：以 shareInfo 是否有值为准
        }
        @synchronized (_lock) { info = _shareInfo[session.shareId ?: @""]; }
    }
    if (!info || YJStr(info, @"shareId").length == 0) {
        if (error) *error = YXError(@"百度分享信息缺失，请重新解析");
        return nil;
    }
    NSString *bdstoken = [self tokenForCookie:cookie error:error];
    if (!bdstoken) return nil;
    NSString *dir = [self ensureTempDirWithCookie:cookie bdstoken:bdstoken];

    // 转存
    NSString *authCookie = ([cookie containsString:@"BDCLND="] || session.token.length == 0)
        ? cookie : [NSString stringWithFormat:@"%@; BDCLND=%@", cookie, session.token];
    NSString *transferURL = [NSString stringWithFormat:
        @"https://pan.baidu.com/share/transfer?shareid=%@&from=%@&channel=chunlei&sekey=%@&ondup=newcopy&web=1&app_id=%@&bdstoken=%@&clienttype=0",
        YJStr(info, @"shareId"), YJStr(info, @"uk"), session.token ?: @"", kBdAppId, bdstoken];
    YXResponse *transferResponse = [[YXHTTPClient shared] postForm:transferURL
                                                           fields:@[@[@"fsidlist", [NSString stringWithFormat:@"[\"%@\"]", file.fileId ?: @""]], @[@"path", dir]]
                                                          headers:@{@"Cookie": authCookie, @"User-Agent": kBdWebUA,
                                                                    @"Origin": @"https://pan.baidu.com", @"Referer": @"https://pan.baidu.com/s/"}
                                                  followRedirects:YES
                                                            error:error];
    if (!transferResponse) return nil;
    NSDictionary *transfer = [self.class jsonFromResponse:transferResponse error:error];
    if (!transfer) return nil;
    if (![self.class checkErrno:transfer fallback:@"转存失败（百度网盘空间不足或文件过多时会失败）" error:error]) return nil;
    id saved = YJAt(YJArr(YJNode(transfer, @"extra"), @"list"), 0);
    NSString *savedTo = YJStr(saved, @"to");
    NSString *savedPath = savedTo.length ? savedTo : [NSString stringWithFormat:@"%@/%@", dir, file.name];

    // locatedownload：返回 appallNN.baidupcs.com 直链，自带签名，删除转存后仍有效
    long long time = (long long)[[NSDate date] timeIntervalSince1970];
    NSString *locateURL = [NSString stringWithFormat:
        @"https://d.pcs.baidu.com/rest/2.0/pcs/file?method=locatedownload&app_id=%@&clienttype=17&ver=4.0"
         "&ant=1&check_blue=1&es=1&esl=1&apn_id=1_-1&freeisp=0&queryfree=0&use=1&dtype=1&eck=1&ehps=1&err_ver=1.0"
         "&network_type=WIFI&channel=0&path=%@&time=%lld"
         "&rand=5ed606e9da222cde0474cdf70eda884b&devuid=0F1E9FC2E084472DA5A61C4CF4C759AF&cuid=0F1E9FC2E084472DA5A61C4CF4C759AF"
         "&deviceid=348642637967375013&psign=860a071f77c860e8cea06e4e54c518f3&version=2.2.111.34&version_app=12.24.6&vip=0",
        kBdAppId, [YXHTTPClient queryEncode:savedPath], time];
    NSData *zeroBody = [@"0" dataUsingEncoding:NSUTF8StringEncoding];
    YXResponse *locateResponse = [[YXHTTPClient shared] send:locateURL method:@"POST"
                                                      headers:@{@"Cookie": cookie ?: @"", @"User-Agent": kBdNetdiskUA, @"Content-Type": @"application/x-www-form-urlencoded"}
                                                         body:zeroBody followRedirects:YES timeout:30 error:error];
    // 取完链后清理临时转存（失败也无妨）
    [self deletePath:savedPath cookie:cookie bdstoken:bdstoken];
    if (!locateResponse) return nil;
    NSDictionary *located = [self.class jsonFromResponse:locateResponse error:error];
    if (!located) return nil;
    if (![self.class checkErrno:located fallback:@"获取高速下载链接失败" error:error]) return nil;
    NSArray *urls = YJArr(located, @"urls");
    NSDictionary *picked = nil;
    // 优先：encrypt == 0 且 https
    for (id item in urls) {
        if (YJStr(item, @"url").length == 0) continue;
        if (YJHas(item, @"encrypt") && YJInt(item, @"encrypt") == 0 && [YJStr(item, @"url") hasPrefix:@"https"]) { picked = item; break; }
    }
    if (!picked) for (id item in urls) {
        if (YJStr(item, @"url").length == 0) continue;
        if (YJHas(item, @"encrypt") && YJInt(item, @"encrypt") == 0) { picked = item; break; }
    }
    if (!picked) for (id item in urls) {
        if ([YJStr(item, @"url") hasPrefix:@"https"]) { picked = item; break; }
    }
    if (!picked) for (id item in urls) {
        if (YJStr(item, @"url").length) { picked = item; break; }
    }
    NSString *direct = picked ? YJStr(picked, @"url") : @"";
    if (direct.length == 0) {
        if (error) *error = YXError(@"百度未返回下载链接");
        return nil;
    }
    YXDownloadLink *link = [YXDownloadLink new];
    link.fileName = file.name;
    link.url = direct;
    link.size = file.size;
    link.headers = @{@"Cookie": cookie ?: @"", @"User-Agent": kBdNetdiskUA};
    return link;
}

/// 已存在则复用；不存在则创建；创建失败回退根目录
- (NSString *)ensureTempDirWithCookie:(NSString *)cookie bdstoken:(NSString *)bdstoken {
    NSString *listURL = [NSString stringWithFormat:
        @"https://yun.baidu.com/api/list?clienttype=0&app_id=%@&web=1&order=time&desc=1&dir=%%2F&num=100&page=1", kBdAppId];
    YXResponse *r = [[YXHTTPClient shared] get:listURL headers:@{@"Cookie": cookie ?: @"", @"User-Agent": kBdNetdiskUA} error:nil];
    if (r) {
        id json = YJParseData(r.data);
        for (id item in YJArr(json, @"list")) if ([YJStr(item, @"path") isEqualToString:kBdTempDir]) return kBdTempDir;
    }
    NSString *createURL = [NSString stringWithFormat:
        @"https://pan.baidu.com/api/create?a=commit&channel=chunlei&web=1&app_id=%@&clienttype=0&bdstoken=%@", kBdAppId, bdstoken];
    YXResponse *c = [[YXHTTPClient shared] postForm:createURL
                                             fields:@[@[@"path", kBdTempDir], @[@"isdir", @"1"], @[@"size", @""],
                                                      @[@"block_list", @"[]"], @[@"method", @"post"], @[@"dataType", @"json"]]
                                            headers:@{@"Cookie": cookie ?: @"", @"User-Agent": kBdNetdiskUA, @"Referer": @"https://yun.baidu.com/disk/main"}
                                    followRedirects:YES
                                              error:nil];
    if (c && YJInt(YJParseData(c.data), @"errno") == 0) return kBdTempDir;
    return @"/";
}

- (void)deletePath:(NSString *)path cookie:(NSString *)cookie bdstoken:(NSString *)bdstoken {
    NSString *url = [NSString stringWithFormat:
        @"https://pan.baidu.com/api/filemanager?async=2&onnest=fail&opera=delete&bdstoken=%@&newVerify=1&clienttype=0&app_id=%@&web=1",
        bdstoken, kBdAppId];
    [[YXHTTPClient shared] postForm:url
                             fields:@[@[@"filelist", [NSString stringWithFormat:@"[\"%@\"]", path ?: @""]]]
                            headers:@{@"Cookie": cookie ?: @"", @"User-Agent": kBdNetdiskUA}
                    followRedirects:YES
                              error:nil];
}

@end

#pragma mark - 导出

id<YXShareResolver> YXMakePan123Resolver(void) { return [YXPan123Resolver new]; }
id<YXShareResolver> YXMakeBaiduResolver(void) { return [YXBaiduResolver new]; }
NSString *YXPan123FetchNickname(NSString *token, NSError **error) { return [YXPan123Resolver fetchNickname:token error:error]; }
NSString *YXPan123PasswordLogin(NSString *account, NSString *password, NSError **error) {
    return [YXPan123Resolver passwordLoginAccount:account password:password error:error];
}
NSString *YXBaiduFetchNickname(NSString *cookie, NSError **error) { return [YXBaiduResolver fetchNickname:cookie error:error]; }