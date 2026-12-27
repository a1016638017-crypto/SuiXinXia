//
//  YXDrivesPan115Guangya.m
//  随心下 —— 115 网盘 / 光鸭云盘 分享解析器（纯 ObjC 移植自云析 iOS）
//

#import "YXDrives.h"
#import "YXUtil.h"
#import "YXHTTP.h"

static NSString *YXFirstNonEmptyStr(id node, NSArray<NSString *> *keys) {
    for (NSString *key in keys) {
        id v = YJNode(node, key);
        NSString *s = YJStringValue(v);
        if (s.length) return s;
    }
    return @"";
}

#pragma mark - 115 网盘

static NSString *const kP115WebUA = @"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/127.0.0.0 Safari/537.36";
static NSString *const kP115Api = @"https://webapi.115.com";

@interface YXPan115Resolver : NSObject <YXShareResolver>
@end

@implementation YXPan115Resolver {
    NSObject *_lock;
    NSString *_clientVersion;
    BOOL _versionFetched;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _lock = [NSObject new];
        _clientVersion = @"36.0.1";
        _versionFetched = NO;
    }
    return self;
}

+ (BOOL)hasLogin:(NSString *)cookie {
    for (NSString *part in [cookie ?: @"" componentsSeparatedByString:@";"]) {
        if ([YXTrim(part) hasPrefix:@"UID="]) return YES;
    }
    return NO;
}

+ (NSString *)referer:(NSString *)code pwd:(NSString *)pwd {
    if (pwd.length == 0) return [NSString stringWithFormat:@"https://115cdn.com/s/%@", code ?: @""];
    return [NSString stringWithFormat:@"https://115cdn.com/s/%@?password=%@&", code ?: @"", pwd];
}

+ (NSDictionary *)headers:(NSString *)cookie referer:(NSString *)referer ua:(NSString *)ua {
    NSMutableDictionary *h = [NSMutableDictionary dictionaryWithDictionary:@{
        @"User-Agent": ua ?: kP115WebUA, @"Accept": @"application/json, text/plain, */*",
        @"X-Requested-With": @"XMLHttpRequest", @"Referer": referer ?: @"",
    }];
    if (cookie.length) h[@"Cookie"] = cookie;
    return h;
}

+ (BOOL)checkState:(id)json fallback:(NSString *)fallback error:(NSError **)error {
    if (YJBool(json, @"state")) return YES;
    NSInteger errCode = YJHas(json, @"errno") ? YJInt(json, @"errno") : YJInt(json, @"errNo");
    NSString *raw = YXFirstNonEmptyStr(json, @[@"error", @"msg"]);
    NSString *message;
    switch (errCode) {
        case 990001: message = @"登录已过期，请在「账号」页重新登录 115 网盘"; break;
        case 4100012: message = @"该分享需要访问码，请填写访问码后重试"; break;
        case 4100008: message = @"访问码错误，请检查后重试"; break;
        case 4100026: message = @"分享链接不存在或已被删除"; break;
        case 990009: message = @"上一次操作还没完成，请稍后重试"; break;
        case 50028: message = @"115 拒绝向网页端下发该文件的直链（文件过大），请改用 115 官方客户端下载"; break;
        case 50029: message = @"115 判定当前标识版本过低、拒绝下发直链，请改用 115 官方客户端下载"; break;
        default: message = raw.length ? raw : (fallback ?: @"115 请求失败"); break;
    }
    if (errCode != 0 && ![message containsString:[NSString stringWithFormat:@"%ld", (long)errCode]]) {
        message = [NSString stringWithFormat:@"%@（errCode=%ld）", message, (long)errCode];
    }
    if (error) *error = YXError(message);
    return NO;
}

+ (NSString *)fetchNickname:(NSString *)cookie error:(NSError **)error {
    if (![self hasLogin:cookie]) {
        if (error) *error = YXError(@"Cookie 里缺少 UID，请重新登录 115 网盘");
        return nil;
    }
    YXResponse *r = [[YXHTTPClient shared] get:@"https://webapi.115.com/user/info?ct=json"
                                       headers:[self headers:cookie referer:@"https://115.com/" ua:kP115WebUA]
                                         error:nil];
    if (!r) return nil;
    id json = YJParseData(r.data);
    if (![json isKindOfClass:[NSDictionary class]] || !YJBool(json, @"state")) {
        if (error) *error = YXError(@"Cookie 无效或已过期，请重新登录 115 网盘");
        return nil;
    }
    id data = YJNode(json, @"data");
    if ([data isKindOfClass:[NSDictionary class]]) return YXFirstNonEmptyStr(data, @[@"user_name", @"name"]);
    return YJStringValue(data);
}

- (BOOL)snapCode:(NSString *)code pwd:(NSString *)pwd cid:(NSString *)cid cookie:(NSString *)cookie offset:(NSInteger)offset
           files:(NSArray<YXShareFile *> **)outFiles total:(NSInteger *)outTotal userId:(NSString **)outUserId title:(NSString **)outTitle error:(NSError **)error {
    NSString *url = [NSString stringWithFormat:
        @"%@/share/snap?share_code=%@&receive_code=%@&offset=%ld&limit=100&asc=0&cid=%@&format=json",
        kP115Api, [YXHTTPClient queryEncode:code], [YXHTTPClient queryEncode:pwd],
        (long)offset, [YXHTTPClient queryEncode:cid.length ? cid : @"0"]];
    YXResponse *r = [[YXHTTPClient shared] get:url headers:[self.class headers:cookie referer:[self.class referer:code pwd:pwd] ua:kP115WebUA] error:error];
    if (!r) return NO;
    id json = YJParseData(r.data);
    if (![json isKindOfClass:[NSDictionary class]]) {
        if (error) *error = YXError([NSString stringWithFormat:@"115 响应解析失败（HTTP %ld）", (long)r.status]);
        return NO;
    }
    if (![self.class checkState:json fallback:@"获取分享列表失败" error:error]) return NO;
    id data = YJNode(json, @"data");
    NSMutableArray<YXShareFile *> *files = [NSMutableArray array];
    for (id item in YJArr(data, @"list")) {
        NSString *fid = YJStr(item, @"fid");
        NSInteger fc = YJHas(item, @"fc") ? YJInt(item, @"fc") : (fid.length == 0 ? 0 : 1);
        BOOL isDir = fc == 0;
        NSString *identifier = isDir ? YJStr(item, @"cid") : fid;
        if (identifier.length == 0) continue;
        YXShareFile *f = [YXShareFile new];
        f.fileId = identifier;
        f.name = YJStr(item, @"n");
        f.size = isDir ? 0 : YJLongLong(item, @"s");
        f.isDir = isDir;
        f.parentId = isDir ? YJStr(item, @"pid") : YJStr(item, @"cid");
        f.modified = YXFormatDate(YJLongLong(item, @"t"));
        [files addObject:f];
    }
    if (outFiles) *outFiles = files;
    if (outTotal) *outTotal = YJInt(data, @"count");
    if (outUserId) *outUserId = YJStr(YJNode(data, @"userinfo"), @"user_id");
    if (outTitle) *outTitle = YJStr(YJNode(data, @"shareinfo"), @"share_title");
    return YES;
}

- (YXShareSession *)openShare:(YXParsedShare *)share cookie:(NSString *)cookie error:(NSError **)error {
    NSString *code = share.pwd ?: @"";
    NSArray<YXShareFile *> *files = nil;
    NSString *userId = @"";
    NSString *title = @"";
    if (![self snapCode:share.shareId pwd:code cid:@"0" cookie:cookie offset:0 files:&files total:NULL userId:&userId title:&title error:error]) return nil;
    YXShareSession *session = [YXShareSession new];
    session.platform = YXSharePlatformPan115;
    session.shareId = share.shareId ?: @"";
    session.token = [NSString stringWithFormat:@"%@|%@", code, userId ?: @""];
    session.title = title.length ? title : share.shareId;
    session.rootId = @"0";
    return session;
}

- (NSArray<YXShareFile *> *)listSession:(YXShareSession *)session dirId:(NSString *)dirId cookie:(NSString *)cookie error:(NSError **)error {
    NSArray<NSString *> *parts = [session.token componentsSeparatedByString:@"|"];
    NSString *pwd = parts.count > 0 ? parts[0] : @"";
    NSMutableArray<YXShareFile *> *all = [NSMutableArray array];
    NSInteger offset = 0;
    for (int i = 0; i < 200; i++) {
        NSArray<YXShareFile *> *files = nil;
        NSInteger total = 0;
        if (![self snapCode:session.shareId pwd:pwd cid:dirId cookie:cookie offset:offset files:&files total:&total userId:NULL title:NULL error:error]) return nil;
        if (files.count) [all addObjectsFromArray:files];
        offset += (NSInteger)files.count;
        if ((NSInteger)files.count < 100 || (total > 0 && (NSInteger)all.count >= total)) break;
    }
    return all;
}

/// 客户端 UA 版本跟随官方最新版，版本过低会被拒发直链（50029）
- (void)refreshClientVersion {
    @synchronized (_lock) {
        if (_versionFetched) return;
        _versionFetched = YES;
    }
    YXResponse *r = [[YXHTTPClient shared] get:@"https://appversion.115.com/1/web/1.0/api/chrome" headers:@{@"User-Agent": kP115WebUA} error:nil];
    if (!r) return;
    id json = YJParseData(r.data);
    NSString *version = YJStr(YJNode(YJNode(json, @"data"), @"win"), @"version_code");
    if (version.length == 0 || version.length > 16) return;
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"0123456789."];
    if ([version stringByTrimmingCharactersInSet:allowed].length != 0) return;
    @synchronized (_lock) { _clientVersion = version; }
}

- (YXDownloadLink *)downloadLinkForSession:(YXShareSession *)session file:(YXShareFile *)file cookie:(NSString *)cookie error:(NSError **)error {
    if (![self.class hasLogin:cookie]) {
        if (error) *error = YXError(@"115 网盘需要登录后才能下载，请先在「账号」页登录");
        return nil;
    }
    NSArray<NSString *> *parts = [session.token componentsSeparatedByString:@"|"];
    NSString *pwd = parts.count > 0 ? parts[0] : @"";
    NSString *userId = parts.count > 1 ? parts[1] : @"";
    if (userId.length == 0) {
        if (error) *error = YXError(@"缺少分享者标识，请重新解析分享链接");
        return nil;
    }
    [self refreshClientVersion];
    NSString *version;
    @synchronized (_lock) { version = _clientVersion; }
    NSString *ua = [NSString stringWithFormat:@"Mozilla/5.0 115Browser/%@", version];
    NSMutableString *url = [NSMutableString stringWithFormat:
        @"%@/share/downurl?dl=1&user_id=%@&share_code=%@&file_id=%@",
        kP115Api, [YXHTTPClient queryEncode:userId], [YXHTTPClient queryEncode:session.shareId], [YXHTTPClient queryEncode:file.fileId]];
    if (pwd.length) [url appendFormat:@"&receive_code=%@", [YXHTTPClient queryEncode:pwd]];
    YXResponse *r = [[YXHTTPClient shared] get:url
                                      headers:[self.class headers:cookie referer:[self.class referer:session.shareId pwd:pwd] ua:ua]
                                        error:error];
    if (!r) return nil;
    id json = YJParseData(r.data);
    if (![json isKindOfClass:[NSDictionary class]]) {
        if (error) *error = YXError([NSString stringWithFormat:@"115 响应解析失败（HTTP %ld）", (long)r.status]);
        return nil;
    }
    if (![self.class checkState:json fallback:@"获取下载链接失败" error:error]) return nil;
    id data = YJNode(json, @"data");
    NSString *fileURL = YXFirstNonEmptyStr(data, @[@"file_url_302", @"file_url"]);
    if (fileURL.length == 0) fileURL = YJStr(YJNode(data, @"url"), @"url");
    if (fileURL.length == 0) {
        if (error) *error = YXError(@"115 未返回下载链接");
        return nil;
    }
    // CDN Cookie：优先 path 不是 "/" 的那一条
    NSHTTPCookie *cdn = nil;
    for (NSHTTPCookie *c in r.rawCookies) {
        if (c.path.length && ![c.path isEqualToString:@"/"]) { cdn = c; break; }
    }
    if (!cdn) cdn = r.rawCookies.firstObject;
    NSMutableArray<NSString *> *cookieParts = [NSMutableArray array];
    if (cookie.length) [cookieParts addObject:cookie];
    if (cdn) [cookieParts addObject:[NSString stringWithFormat:@"%@=%@", cdn.name, cdn.value]];
    NSString *merged = [cookieParts componentsJoinedByString:@"; "];
    YXDownloadLink *link = [YXDownloadLink new];
    NSString *fn = YJStr(data, @"fn");
    link.fileName = fn.length ? fn : file.name;
    link.url = fileURL;
    long long fs = YJLongLongValue(YJNode(data, @"fs"));
    link.size = fs > 0 ? fs : file.size;
    link.headers = @{@"Cookie": merged, @"User-Agent": ua, @"Referer": @"https://115.com/"};
    return link;
}

@end

#pragma mark - 光鸭云盘

static NSString *const kGYApi = @"https://api.guangyapan.com/userres/v1";

@interface YXGuangYaResolver : NSObject <YXShareResolver>
@end

@implementation YXGuangYaResolver {
    NSObject *_lock;
    NSMutableDictionary<NSString *, NSString *> *_pwds;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _lock = [NSObject new];
        _pwds = [NSMutableDictionary dictionary];
    }
    return self;
}

- (NSDictionary *)postPath:(NSString *)path body:(NSDictionary *)body error:(NSError **)error {
    NSString *traceparent = [NSString stringWithFormat:@"00-%@-%@-01", YXRandHex(32), YXRandHex(16)];
    NSDictionary *headers = @{
        @"Accept": @"application/json, text/plain, */*", @"User-Agent": YXUserAgentChrome,
        @"Origin": @"https://www.guangyapan.com", @"Referer": @"https://www.guangyapan.com/",
        @"dt": @"4", @"traceparent": traceparent, @"did": YXDeviceHexId(@"guangya.deviceid"),
    };
    YXResponse *r = [[YXHTTPClient shared] postJSON:[NSString stringWithFormat:@"%@/%@", kGYApi, path] object:body headers:headers error:error];
    if (!r) return nil;
    id json = YJParseData(r.data);
    if (![json isKindOfClass:[NSDictionary class]]) {
        if (error) *error = YXError([NSString stringWithFormat:@"光鸭响应解析失败（HTTP %ld）", (long)r.status]);
        return nil;
    }
    return json;
}

+ (BOOL)check:(id)json fallback:(NSString *)fallback error:(NSError **)error {
    NSString *code = YJStr(json, @"code");
    BOOL ok = (!YJHas(json, @"success") || YJBool(json, @"success"))
        && YJStr(json, @"error").length == 0
        && (code.length == 0 || [code isEqualToString:@"0"]);
    if (ok) return YES;
    NSString *message;
    if ([code isEqualToString:@"209"]) message = @"光鸭分享提取码错误或缺失";
    else if ([code isEqualToString:@"200"] || [code isEqualToString:@"201"] || [code isEqualToString:@"202"]) message = @"光鸭分享已取消、过期或不可访问";
    else if ([code isEqualToString:@"205"] || [code isEqualToString:@"206"] || [code isEqualToString:@"207"] || [code isEqualToString:@"504"]) message = @"光鸭分享下载受限（需要登录后转存，iOS 版暂不支持），请在官网确认下载权限";
    else {
        NSString *raw = YXFirstNonEmptyStr(json, @[@"msg", @"message", @"error_description"]);
        message = raw.length ? raw : [NSString stringWithFormat:@"%@（code=%@）", fallback ?: @"光鸭请求失败", code];
    }
    if (error) *error = YXError(message);
    return NO;
}

- (NSString *)accessTokenForShareId:(NSString *)shareId pwd:(NSString *)pwd error:(NSError **)error {
    NSDictionary *json = [self postPath:@"get_share_access_token" body:@{@"shareId": shareId ?: @"", @"code": pwd ?: @""} error:error];
    if (!json) return nil;
    if (![self.class check:json fallback:@"获取分享访问令牌失败" error:error]) return nil;
    id data = YJHas(json, @"data") ? YJNode(json, @"data") : json;
    NSString *token = YXFirstNonEmptyStr(data, @[@"accessToken", @"access_token"]);
    if (token.length == 0) {
        if (error) *error = YXError(@"光鸭分享链接无效");
        return nil;
    }
    return token;
}

- (YXShareSession *)openShare:(YXParsedShare *)share cookie:(NSString *)cookie error:(NSError **)error {
    NSString *code = share.pwd ?: @"";
    @synchronized (_lock) { _pwds[share.shareId ?: @""] = code; }
    NSString *token = [self accessTokenForShareId:share.shareId pwd:code error:error];
    if (!token) return nil;
    NSString *title = @"光鸭分享";
    NSDictionary *summary = [self postPath:@"get_share_summary" body:@{@"shareId": share.shareId ?: @""} error:nil];
    if (summary) {
        id data = YJHas(summary, @"data") ? YJNode(summary, @"data") : summary;
        NSString *t = YXFirstNonEmptyStr(data, @[@"title", @"shareName"]);
        if (t.length) title = t;
    }
    YXShareSession *session = [YXShareSession new];
    session.platform = YXSharePlatformGuangya;
    session.shareId = share.shareId ?: @"";
    session.token = token;
    session.title = title;
    session.rootId = @"";
    return session;
}

/// 访问令牌有时效：每次列目录 / 取链前刷新一次，失败再用会话里那份
- (NSString *)freshToken:(YXShareSession *)session {
    NSString *pwd;
    @synchronized (_lock) { pwd = _pwds[session.shareId ?: @""] ?: @""; }
    NSString *token = [self accessTokenForShareId:session.shareId pwd:pwd error:nil];
    return token.length ? token : session.token;
}

- (YXShareFile *)parseItem:(id)item {
    NSString *name = YXFirstNonEmptyStr(item, @[@"fileName", @"name", @"filename", @"dirName", @"title"]);
    NSString *resType = YJStr(item, @"resType");
    BOOL isDir;
    if ([resType isEqualToString:@"2"]) isDir = YES;
    else if ([resType isEqualToString:@"1"]) isDir = NO;
    else {
        NSString *type = [YJStr(item, @"type") lowercaseString];
        isDir = YJBool(item, @"isDir") || YJBool(item, @"isdir") || YJBool(item, @"dir") || YJBool(item, @"isFolder")
            || YJStr(item, @"dirName").length > 0
            || [@[@"folder", @"dir", @"directory", @"0"] containsObject:type]
            || (![name containsString:@"."] && [YJStr(item, @"dirType") isEqualToString:@"1"]);
    }
    YXShareFile *f = [YXShareFile new];
    f.fileId = YXFirstNonEmptyStr(item, @[@"fileId", @"file_id", @"id", @"resId", @"resourceId"]);
    f.name = name;
    f.size = YJLongLongValue(YJFirst(item, @[@"fileSize", @"size", @"file_size"]));
    f.isDir = isDir;
    f.parentId = YXFirstNonEmptyStr(item, @[@"parentId", @"parentFileId", @"parent_id"]);
    f.modified = YXFirstNonEmptyStr(item, @[@"updatedAt", @"updateAt", @"updateTime", @"mtime", @"createdAt", @"createTime"]);
    return f;
}

- (NSArray<YXShareFile *> *)listSession:(YXShareSession *)session dirId:(NSString *)dirId cookie:(NSString *)cookie error:(NSError **)error {
    NSString *token = [self freshToken:session];
    NSMutableArray<YXShareFile *> *all = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    NSString *cursor = nil;
    for (int i = 0; i < 1000; i++) {
        NSMutableDictionary *body = [NSMutableDictionary dictionaryWithDictionary:@{
            @"parentId": dirId ?: @"", @"pageSize": @100, @"orderBy": @0, @"sortType": @0, @"accessToken": token ?: @"",
        }];
        if (cursor.length) {
            NSString *trimmed = YXTrim(cursor);
            NSCharacterSet *nonDigits = [[NSCharacterSet decimalDigitCharacterSet] invertedSet];
            if ([trimmed rangeOfCharacterFromSet:nonDigits].location == NSNotFound && trimmed.length) {
                body[@"cursor"] = @(trimmed.longLongValue);
            } else {
                body[@"cursor"] = cursor;
            }
        }
        NSDictionary *json = [self postPath:@"get_share_page_files_list" body:body error:error];
        if (!json) return nil;
        if (![self.class check:json fallback:@"获取分享文件列表失败" error:error]) return nil;
        id data = YJHas(json, @"data") ? YJNode(json, @"data") : json;
        NSArray *rawItems = nil;
        for (NSString *key in @[@"list", @"items", @"files", @"records", @"content"]) {
            NSArray *arr = YJArr(data, key);
            if (arr.count) { rawItems = arr; break; }
        }
        if (!rawItems) rawItems = YJArr(data, @"list");
        NSInteger itemCount = 0;
        for (id raw in rawItems) {
            YXShareFile *f = [self parseItem:raw];
            itemCount++;
            if (f.fileId.length && ![seen containsObject:f.fileId]) {
                [seen addObject:f.fileId];
                [all addObject:f];
            }
        }
        NSString *next = YJStr(data, @"cursor");
        BOOL hasMore;
        if (YJHas(data, @"hasMore")) {
            hasMore = YJBool(data, @"hasMore");
        } else if (YJHas(data, @"total")) {
            NSInteger total = YJInt(data, @"total");
            long long nextNum = next.longLongValue;
            long long current = next.length ? nextNum : (long long)all.count;
            hasMore = total > 0 && current < total;
        } else {
            hasMore = itemCount >= 100 && next.length > 0;
        }
        if (!(hasMore && next.length)) break;
        cursor = next;
    }
    return all;
}

- (YXDownloadLink *)downloadLinkForSession:(YXShareSession *)session file:(YXShareFile *)file cookie:(NSString *)cookie error:(NSError **)error {
    NSString *token = [self freshToken:session];
    NSDictionary *json = [self postPath:@"get_share_download_url" body:@{@"fileId": file.fileId ?: @"", @"accessToken": token ?: @""} error:error];
    if (!json) return nil;
    if (![self.class check:json fallback:@"获取下载地址失败" error:error]) return nil;
    id data = YJHas(json, @"data") ? YJNode(json, @"data") : json;
    NSString *url = YXFirstNonEmptyStr(data, @[@"signedURL", @"signedUrl", @"downloadUrl", @"download_url", @"url", @"cdnUrl"]);
    if (url.length == 0) {
        if (error) *error = YXError(@"光鸭未返回有效下载地址，请确认下载权限");
        return nil;
    }
    YXDownloadLink *link = [YXDownloadLink new];
    link.fileName = file.name;
    link.url = url;
    long long size = YJLongLongValue(YJNode(data, @"size"));
    link.size = size > 0 ? size : file.size;
    link.headers = @{@"User-Agent": YXUserAgentChrome, @"Referer": @"https://www.guangyapan.com/"};
    return link;
}

@end

#pragma mark - 导出

id<YXShareResolver> YXMakePan115Resolver(void) { return [YXPan115Resolver new]; }
id<YXShareResolver> YXMakeGuangYaResolver(void) { return [YXGuangYaResolver new]; }
NSString *YXPan115FetchNickname(NSString *cookie, NSError **error) { return [YXPan115Resolver fetchNickname:cookie error:error]; }