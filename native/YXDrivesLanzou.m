//
//  YXDrivesLanzou.m
//  随心下 —— 蓝奏云分享解析（纯 ObjC 移植自云析 iOS 的 LanzouResolver.swift）
//  分享页 HTML → 文件夹分页（filemoreajax）/ 单文件 → 下载参数（ajaxm/ajaxfile）→ HEAD 探测直链（含 acw_sc__v2 校验与「验证并下载」）
//

#import "YXDrives.h"
#import "YXUtil.h"
#import "YXHTTP.h"

#pragma mark - 页面模型

@interface YXLzPage : NSObject
@property (nonatomic, copy) NSString *shareURL;
@property (nonatomic, copy) NSString *origin;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, assign) BOOL isFolder;
@property (nonatomic, assign) BOOL needsPwd;
@property (nonatomic, copy) NSString *fileId;
@property (nonatomic, copy) NSString *folderURL;
@property (nonatomic, copy) NSArray<NSArray<NSString *> *> *folderFields;
@property (nonatomic, strong) YXShareFile *singleFile;
@property (nonatomic, copy) NSString *html;
@end

@implementation YXLzPage
@end

#pragma mark - 静态工具

static NSString *LZHost(NSString *url) {
    NSURLComponents *components = [NSURLComponents componentsWithString:url ?: @""];
    return components.host ?: @"";
}

static BOOL LZIsLanzouHost(NSString *host) {
    return host.length > 0 && YXRegexFirstOpt(@"^(?:[a-z0-9-]+\\.)*(?:lanzou[a-z0-9-]*|lan[zs]o[ux]|lanzn)\\.(?:com|net|org|cn)$", host, 0, 0) != nil;
}

static NSString *LZAbsolutize(NSString *base, NSString *target) {
    if ([target hasPrefix:@"http://"] || [target hasPrefix:@"https://"]) return target;
    NSURLComponents *components = [NSURLComponents componentsWithString:base ?: @""];
    NSString *host = components.host;
    if (host.length == 0) return target ?: @"";
    NSString *scheme = components.scheme.length ? components.scheme : @"https";
    if ([target hasPrefix:@"//"]) return [NSString stringWithFormat:@"%@:%@", scheme, target];
    if ([target hasPrefix:@"/"]) return [NSString stringWithFormat:@"%@://%@%@", scheme, host, target];
    if ([target hasPrefix:@"?"]) return [NSString stringWithFormat:@"%@://%@%@%@", scheme, host, components.path ?: @"/", target];
    NSURL *resolved = [NSURL URLWithString:target relativeToURL:[NSURL URLWithString:[NSString stringWithFormat:@"%@://%@/", scheme, host]]];
    return resolved.absoluteString ?: [NSString stringWithFormat:@"%@://%@/%@", scheme, host, target];
}

/// 计算 acw_sc__v2（固定公开变换：按固定位置重排 40 位十六进制后与掩码逐字节异或）
static NSString *LZAcwScV2(NSString *arg1) {
    static const int pos[40] = {15, 35, 29, 24, 33, 16, 1, 38, 10, 9, 19, 31, 40, 27, 22, 23, 25, 13, 6, 11,
                                39, 18, 20, 8, 14, 21, 32, 26, 2, 30, 7, 4, 17, 5, 3, 28, 34, 37, 12, 36};
    NSString *mask = @"3000176000856006061501533003690027800375";
    NSUInteger n = arg1.length;
    unichar q[40];
    for (int i = 0; i < 40; i++) q[i] = '0';
    for (NSUInteger x = 0; x < n && x < 40; x++) {
        unichar c = [arg1 characterAtIndex:x];
        for (int z = 0; z < 40; z++) if (pos[z] == (int)(x + 1)) q[z] = c;
    }
    NSMutableString *output = [NSMutableString string];
    int i = 0;
    while (i + 2 <= 40 && i + 2 <= (int)mask.length) {
        NSString *pairA = [NSString stringWithCharacters:&q[i] length:2];
        NSString *pairB = [mask substringWithRange:NSMakeRange((NSUInteger)i, 2)];
        unsigned int a = 0, b = 0;
        [[NSScanner scannerWithString:pairA] scanHexInt:&a];
        [[NSScanner scannerWithString:pairB] scanHexInt:&b];
        [output appendFormat:@"%02x", a ^ b];
        i += 2;
    }
    return output;
}

static NSString * _Nullable LZChallengeCookie(NSString *source) {
    NSString *arg1 = YXRegexFirstOpt(@"\\barg1\\s*=\\s*'([0-9A-Fa-f]{40})'", source, 1, 0);
    if (arg1.length == 0) return nil;
    return LZAcwScV2(arg1);
}

static NSString *LZExtractTitle(NSString *html) {
    NSString *title = YXRegexFirstOpt(@"<title>([^<]*)</title>", html, 1, NSRegularExpressionCaseInsensitive);
    if (title.length) {
        NSString *clean = YXTrim([[title stringByReplacingOccurrencesOfString:@" - 蓝奏云" withString:@""] stringByReplacingOccurrencesOfString:@"蓝奏云" withString:@""]);
        if (clean.length && ![clean containsString:@"密码"]) return clean;
    }
    NSString *name = YXRegexFirstOpt(@"class=[\"']n[\"']>([^<]+)<", html, 1, NSRegularExpressionCaseInsensitive);
    if (name.length) return YXTrim(name);
    NSString *varName = YXRegexFirstOpt(@"var\\s+filename\\s*=\\s*['\"]([^'\"]+)['\"]", html, 1, NSRegularExpressionCaseInsensitive);
    return varName ?: @"";
}

/// 取 JS 变量值：`(?:(?:var|let|const)\s+)?<name>\s*=\s*['"]([^'"]*)['"]`（区分大小写，与 Swift options: [] 一致）
static NSString * _Nullable LZJsVar(NSString *html, NSString *name) {
    if (name.length == 0) return nil;
    NSString *pattern = [NSString stringWithFormat:@"(?:(?:var|let|const)\\s+)?%@\\s*=\\s*['\"]([^'\"]*)['\"]", YXRegexEscape(name)];
    NSArray<NSString *> *groups = YXRegexGroupsOpt(pattern, html, 0);
    if (!groups || groups.count < 2) return nil;
    return groups[1];
}

static NSString * _Nullable LZInputValue(NSString *html, NSString *name) {
    NSString *escaped = YXRegexEscape(name ?: @"");
    NSString *v = YXRegexFirstOpt([NSString stringWithFormat:@"<input[^>]*name=[\"']%@[\"'][^>]*value=[\"']([^\"']*)[\"']", escaped], html, 1, NSRegularExpressionCaseInsensitive);
    if (v) return v;
    return YXRegexFirstOpt([NSString stringWithFormat:@"<input[^>]*value=[\"']([^\"']*)[\"'][^>]*name=[\"']%@[\"']", escaped], html, 1, NSRegularExpressionCaseInsensitive);
}

/// 下载接口地址：脚本里显式给出的 → domain1/domain2 → 页面里的绝对地址 → 最后才回退同源
static NSString *LZResolveAjaxURL(NSString *html, NSString *origin, NSString *fileId, BOOL withPwd) {
    NSString *fromScript = YXRegexFirstOpt(@"['\"]?url['\"]?\\s*:\\s*['\"]((?:\\./)?[^'\"]*ajax(?:m|file)\\.php\\?file=\\d+[^'\"]*)['\"]", html, 1, 0);
    if (fromScript.length) return LZAbsolutize(origin, fromScript);
    NSString *d1 = LZJsVar(html, @"domain1");
    if ([d1 containsString:@"/ajax"]) return d1;
    NSString *d2 = LZJsVar(html, @"domain2");
    if ([d2 containsString:@"/ajax"]) return d2;
    NSString *absolute = YXRegexFirstOpt(@"https?://[^'\"\\s]+/(?:ajaxm|ajaxfile)\\.php\\?file=\\d+", html, 0, 0);
    if (absolute.length) return absolute;
    return withPwd ? [NSString stringWithFormat:@"%@/ajaxfile.php?file=%@", origin, fileId]
                   : [NSString stringWithFormat:@"%@/ajaxm.php?file=%@", origin, fileId];
}

/// 解析页面里 `data : { … }` 形式的 JS 对象（值可以是字符串、数字或同页 var 变量名）
static NSArray<NSDictionary<NSString *, NSString *> *> *LZDataObjects(NSString *html) {
    NSArray<NSArray<NSString *> *> *matches = YXRegexAllOpt(@"\\bdata\\s*:\\s*\\{([^{}]*)\\}", html, NSRegularExpressionDotMatchesLineSeparators);
    NSMutableArray<NSDictionary<NSString *, NSString *> *> *objects = [NSMutableArray array];
    NSString *propsPattern = @"(?:['\"]([A-Za-z_][\\w]*)['\"]|([A-Za-z_][\\w]*))\\s*:\\s*('(?:\\\\.|[^'\\\\])*'|\"(?:\\\\.|[^\"\\\\])*\"|[A-Za-z_][\\w]*|\\d+)";
    for (NSArray<NSString *> *match in matches) {
        NSMutableDictionary<NSString *, NSString *> *result = [NSMutableDictionary dictionary];
        for (NSArray<NSString *> *prop in YXRegexAllOpt(propsPattern, match[1], 0)) {
            NSString *key = prop[1].length ? prop[1] : prop[2];
            NSString *raw = prop[3];
            if ([raw hasPrefix:@"'"] || [raw hasPrefix:@"\""]) {
                result[key] = raw.length >= 2 ? [raw substringWithRange:NSMakeRange(1, raw.length - 2)] : @"";
            } else if (raw.length && [raw rangeOfCharacterFromSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]].location == NSNotFound) {
                result[key] = raw;
            } else {
                NSString *value = LZJsVar(html, raw);
                if (value != nil) result[key] = value;
            }
        }
        [objects addObject:result];
    }
    return objects;
}

/// 新版页面把参数写在 `data : { 'lx':2, 't':变量名, 'k':变量名, … }` 里；旧版是 `var lx = '…'`
static void LZFolderParams(NSString *html, NSString *origin, NSString *fallbackFid, NSString **outURL, NSArray<NSArray<NSString *> *> **outFields) {
    NSString *rawURL = YXRegexFirstOpt(@"url\\s*:\\s*['\"]([^'\"]*filemoreajax\\.php[^'\"]*)['\"]", html, 1, 0);
    NSString *url = rawURL.length ? LZAbsolutize(origin, rawURL) : [NSString stringWithFormat:@"%@/filemoreajax.php", origin];
    NSArray<NSArray<NSString *> *> *objects = YXRegexAllOpt(@"\\bdata\\s*:\\s*\\{([^{}]*)\\}", html, NSRegularExpressionDotMatchesLineSeparators);
    NSDictionary<NSString *, NSString *> *object = nil;
    for (NSArray<NSString *> *m in objects) {
        if ([m[1] containsString:@"fid"]) { object = @{@"text": m[1]}; break; }
    }
    if (object) {
        NSString *body = object[@"text"];
        NSMutableArray<NSArray<NSString *> *> *fields = [NSMutableArray array];
        NSString *propsPattern = @"['\"]?([A-Za-z_]\\w*)['\"]?\\s*:\\s*('(?:\\\\.|[^'\\\\])*'|\"(?:\\\\.|[^\"\\\\])*\"|[A-Za-z_$][\\w$]*|-?\\d+)";
        for (NSArray<NSString *> *prop in YXRegexAllOpt(propsPattern, body, 0)) {
            NSString *key = prop[1];
            NSString *raw = prop[2];
            if ([key isEqualToString:@"pg"] || [key isEqualToString:@"pwd"]) continue;
            if ([raw hasPrefix:@"'"] || [raw hasPrefix:@"\""]) {
                [fields addObject:@[key, raw.length >= 2 ? [raw substringWithRange:NSMakeRange(1, raw.length - 2)] : @""]];
            } else if (raw.length && [raw rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789-"] invertedSet]].location == NSNotFound) {
                [fields addObject:@[key, raw]];
            } else {
                NSString *value = LZJsVar(html, raw);
                if (!value) {
                    NSString *numericPattern = [NSString stringWithFormat:@"\\b%@\\s*=\\s*(-?\\d+)\\s*;", YXRegexEscape(raw)];
                    value = YXRegexFirstOpt(numericPattern, html, 1, 0);
                }
                if (value) [fields addObject:@[key, value]];
            }
        }
        NSMutableSet<NSString *> *names = [NSMutableSet set];
        for (NSArray<NSString *> *pair in fields) [names addObject:pair[0]];
        if ([names containsObject:@"t"] && [names containsObject:@"k"]) {
            if (![names containsObject:@"fid"]) [fields addObject:@[@"fid", fallbackFid ?: @""]];
            if (outURL) *outURL = url;
            if (outFields) *outFields = fields;
            return;
        }
    }
    NSString *lx = LZJsVar(html, @"lx");
    NSString *t = LZJsVar(html, @"t");
    NSString *k = LZJsVar(html, @"k");
    if (!lx || !t || !k) return;
    NSString *fid = LZJsVar(html, @"fid");
    if (outURL) *outURL = url;
    if (outFields) *outFields = @[@[@"lx", lx], @[@"fid", fid.length ? fid : (fallbackFid ?: @"")], @[@"t", t], @[@"k", k]];
}

#pragma mark - 解析器

@interface YXLanzouResolver : NSObject <YXShareResolver>
@end

@implementation YXLanzouResolver {
    NSObject *_lock;
    NSMutableDictionary<NSString *, YXLzPage *> *_pages;
    NSMutableDictionary<NSString *, NSMutableDictionary<NSString *, NSString *> *> *_jar;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _lock = [NSObject new];
        _pages = [NSMutableDictionary dictionary];
        _jar = [NSMutableDictionary dictionary];
    }
    return self;
}

- (void)setCookie:(NSString *)host name:(NSString *)name value:(NSString *)value {
    if (host.length == 0 || name.length == 0) return;
    @synchronized (_lock) {
        NSMutableDictionary *cookies = _jar[host];
        if (!cookies) { cookies = [NSMutableDictionary dictionary]; _jar[host] = cookies; }
        cookies[name] = value ?: @"";
    }
}

- (NSString *)cookieHeader:(NSString *)host extra:(NSString *)extra {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    @synchronized (_lock) {
        NSDictionary *cookies = _jar[host ?: @""];
        for (NSString *name in cookies) [parts addObject:[NSString stringWithFormat:@"%@=%@", name, cookies[name]]];
    }
    if (extra.length) [parts addObject:extra];
    return [parts componentsJoinedByString:@"; "];
}

#pragma mark 页面请求

- (NSString *)fetchPageFollowing:(NSString *)start error:(NSError **)error {
    NSString *current = start ?: @"";
    NSMutableSet<NSString *> *challenged = [NSMutableSet set];
    for (int i = 0; i < 8; i++) {
        NSString *host = LZHost(current);
        NSMutableDictionary *headers = [NSMutableDictionary dictionaryWithDictionary:@{@"User-Agent": YXUserAgentChrome, @"Referer": current}];
        NSString *cookie = [self cookieHeader:host extra:nil];
        if (cookie.length) headers[@"Cookie"] = cookie;
        YXResponse *response = [[YXHTTPClient shared] send:current method:@"GET" headers:headers body:nil followRedirects:NO timeout:25 error:error];
        if (!response) return nil;
        if (response.status >= 300 && response.status < 400) {
            NSString *location = [response header:@"Location"];
            if (location.length == 0) {
                if (error) *error = YXError(@"蓝奏页面跳转次数过多，请重新解析");
                return nil;
            }
            NSString *next = LZAbsolutize(current, location);
            if (!LZIsLanzouHost(LZHost(next))) {
                if (error) *error = YXError(@"蓝奏分享链接无效");
                return nil;
            }
            current = next;
            continue;
        }
        NSString *body = response.text ?: @"";
        NSString *challenge = LZChallengeCookie(body);
        if (challenge.length) {
            if ([challenged containsObject:host]) {
                if (error) *error = YXError(@"蓝奏需要进一步验证，请稍后重试");
                return nil;
            }
            [challenged addObject:host];
            [self setCookie:host name:@"acw_sc__v2" value:challenge];
            continue;
        }
        if ([body containsString:@"文件已取消"] || [body containsString:@"不存在"]) {
            if (error) *error = YXError(@"蓝奏文件已取消分享或不存在");
            return nil;
        }
        if ([body containsString:@"请求过于频繁"] || [body containsString:@"稍后再试"]) {
            if (error) *error = YXError(@"蓝奏请求过于频繁，请稍后再试");
            return nil;
        }
        return body;
    }
    if (error) *error = YXError(@"蓝奏页面跳转次数过多，请重新解析");
    return nil;
}

- (NSString *)fetchPage:(NSString *)url referer:(NSString *)referer error:(NSError **)error {
    NSMutableDictionary *headers = [NSMutableDictionary dictionaryWithDictionary:@{@"User-Agent": YXUserAgentChrome, @"Referer": referer ?: @""}];
    NSString *cookie = [self cookieHeader:LZHost(url) extra:nil];
    if (cookie.length) headers[@"Cookie"] = cookie;
    YXResponse *response = [[YXHTTPClient shared] send:url method:@"GET" headers:headers body:nil followRedirects:YES timeout:25 error:error];
    if (!response) return nil;
    if (!response.isSuccess) {
        if (error) *error = YXError(@"蓝奏文件已取消分享或不存在");
        return nil;
    }
    return response.text ?: @"";
}

- (NSDictionary *)formPost:(NSString *)url fields:(NSArray<NSArray<NSString *> *> *)fields referer:(NSString *)referer origin:(NSString *)origin error:(NSError **)error {
    NSMutableDictionary *headers = [NSMutableDictionary dictionaryWithDictionary:@{
        @"User-Agent": YXUserAgentChrome, @"Referer": referer ?: @"", @"Origin": origin ?: @"", @"X-Requested-With": @"XMLHttpRequest",
    }];
    NSString *cookie = [self cookieHeader:LZHost(url) extra:nil];
    if (cookie.length) headers[@"Cookie"] = cookie;
    YXResponse *response = [[YXHTTPClient shared] postForm:url fields:fields headers:headers followRedirects:NO error:error];
    if (!response) return nil;
    if (response.status == 429) {
        if (error) *error = YXError(@"蓝奏请求过于频繁，请稍后再试");
        return nil;
    }
    id json = YJParseData(response.data);
    if (![json isKindOfClass:[NSDictionary class]]) {
        if (error) {
            NSString *text = YXTrim(response.text);
            if ([text hasPrefix:@"<"]) *error = YXError(@"蓝奏返回了验证页面，请稍后重试");
            else *error = YXError([NSString stringWithFormat:@"蓝奏解析服务响应异常（HTTP %ld），请稍后重试", (long)response.status]);
        }
        return nil;
    }
    return json;
}

- (BOOL)validateAjax:(NSDictionary *)json error:(NSError **)error {
    if (YJInt(json, @"zt") == 1) return YES;
    NSString *inf = YJStr(json, @"inf");
    NSString *message;
    if ([inf containsString:@"密码"] || [inf containsString:@"提取码"]) message = @"蓝奏提取码错误，请检查后重新解析";
    else if ([inf containsString:@"不存在"] || [inf containsString:@"取消"] || [inf containsString:@"过期"] || [inf containsString:@"删除"]) message = @"蓝奏文件已取消分享或不存在";
    else if ([inf containsString:@"频繁"] || [inf containsString:@"次数"] || [inf containsString:@"稍后"]) message = @"蓝奏请求过于频繁，请稍后再试";
    else message = @"蓝奏解析失败，请确认分享链接和提取码后重试";
    if (error) *error = YXError(message);
    return NO;
}

#pragma mark 分享页

- (YXLzPage *)resolveShare:(NSString *)shareURL error:(NSError **)error {
    NSString *normalized = YXTrim(shareURL ?: @"");
    if ([[normalized lowercaseString] hasPrefix:@"http://"]) normalized = [@"https://" stringByAppendingString:[normalized substringFromIndex:7]];
    NSRange hash = [normalized rangeOfString:@"#"];
    if (hash.location != NSNotFound) normalized = [normalized substringToIndex:hash.location];
    normalized = YXTrimTrailing(normalized, @"/");

    NSString *html = [self fetchPageFollowing:normalized error:error];
    if (!html) return nil;
    NSURLComponents *components = [NSURLComponents componentsWithString:normalized];
    NSString *host = components.host;
    if (host.length == 0) {
        if (error) *error = YXError(@"蓝奏分享链接无效");
        return nil;
    }
    NSString *scheme = components.scheme.length ? components.scheme : @"https";
    NSString *origin = [NSString stringWithFormat:@"%@://%@", scheme, host];
    NSString *title = LZExtractTitle(html);
    BOOL needsPwd = [html containsString:@"请输入密码"] || [html containsString:@"id=\"pwbox\""] || [html containsString:@"input_password"]
        || [html containsString:@"密码不正确"] || [html containsString:@"function down_p("];
    BOOL isFolder = [html containsString:@"filemoreajax"] || [html containsString:@"class=\"filemore\""] || [html containsString:@"file_more"];
    NSString *fileId = YXRegexFirstOpt(@"(?:ajaxm|ajaxfile)\\.php\\?file=(\\d+)", html, 1, NSRegularExpressionCaseInsensitive);
    if (!fileId) fileId = YXRegexFirstOpt(@"name=[\"']file[\"']\\s+value=[\"'](\\d+)[\"']", html, 1, NSRegularExpressionCaseInsensitive);
    if (!fileId) fileId = YXRegexFirstOpt(@"file=(\\d+)", html, 1, NSRegularExpressionCaseInsensitive);

    YXLzPage *page = [YXLzPage new];
    page.shareURL = normalized;
    page.origin = origin;
    page.title = title.length ? title : @"蓝奏分享";
    page.isFolder = isFolder;
    page.needsPwd = needsPwd;
    page.fileId = fileId;
    page.html = html;
    if (isFolder) {
        NSString *fUrl = nil;
        NSArray<NSArray<NSString *> *> *fFields = nil;
        LZFolderParams(html, origin, components.path.lastPathComponent ?: @"", &fUrl, &fFields);
        page.folderURL = fUrl;
        page.folderFields = fFields;
    } else {
        long long size = 0;
        NSArray<NSString *> *m = YXRegexGroups(@"(?:文件大小|大小)\\s*[:：]\\s*([\\d.]+)\\s*([KMGT]?)(?:i?B)?", html);
        if (m && m.count >= 3) size = YXParseDisplaySize([NSString stringWithFormat:@"%@ %@", m[1], m[2]]);
        NSString *last = components.path.lastPathComponent ?: @"";
        page.singleFile = [YXShareFile fileWithId:last name:title size:size isDir:NO];
    }
    return page;
}

- (YXShareSession *)openShare:(YXParsedShare *)share cookie:(NSString *)cookie error:(NSError **)error {
    YXLzPage *page = [self resolveShare:share.url error:error];
    if (!page) return nil;
    if (page.needsPwd && share.pwd.length == 0) {
        if (error) *error = YXError(@"此蓝奏分享需要提取码，请填写后重新解析");
        return nil;
    }
    @synchronized (_lock) { _pages[page.shareURL ?: @""] = page; }
    YXShareSession *session = [YXShareSession new];
    session.platform = YXSharePlatformLanzou;
    session.shareId = page.shareURL;
    session.token = share.pwd ?: @"";
    session.title = page.title;
    session.rootId = @"";
    return session;
}

- (NSArray<YXShareFile *> *)listSession:(YXShareSession *)session dirId:(NSString *)dirId cookie:(NSString *)cookie error:(NSError **)error {
    YXLzPage *page;
    @synchronized (_lock) { page = _pages[session.shareId ?: @""]; }
    if (!page) {
        if (error) *error = YXError(@"蓝奏分享会话已失效，请重新解析");
        return nil;
    }
    if (page.isFolder) return [self listFolder:page pwd:session.token error:error];
    return page.singleFile ? @[page.singleFile] : @[];
}

- (NSArray<YXShareFile *> *)listFolder:(YXLzPage *)page pwd:(NSString *)pwd error:(NSError **)error {
    if (page.folderURL.length == 0) {
        if (error) *error = YXError(@"蓝奏分享分页异常，请重试");
        return nil;
    }
    NSMutableArray<YXShareFile *> *all = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    NSInteger pg = 1;
    NSInteger retries = 0;
    while (pg <= 500) {
        if (pg > 1 || retries > 0) {
            double delay = retries > 0 ? 0.6 * (retries + 1) : 0.25;
            [NSThread sleepForTimeInterval:delay];
        }
        NSMutableArray<NSArray<NSString *> *> *fields = [NSMutableArray arrayWithArray:page.folderFields ?: @[]];
        [fields addObject:@[@"pwd", pwd ?: @""]];
        [fields addObject:@[@"pg", [NSString stringWithFormat:@"%ld", (long)pg]]];
        NSError *postError = nil;
        NSDictionary *body = [self formPost:page.folderURL fields:fields referer:page.shareURL origin:page.origin error:&postError];
        if (!body) {
            retries += 1;
            if (retries > 2) {
                if (error) *error = YXError(@"蓝奏请求过于频繁，请稍后再试");
                return nil;
            }
            continue;
        }
        NSInteger zt = YJInt(body, @"zt");
        if (zt == 4) {
            retries += 1;
            if (retries > 2) {
                if (error) *error = YXError(@"蓝奏请求过于频繁，请稍后再试");
                return nil;
            }
            continue;
        }
        if (zt == 2) return all;
        if (zt == 3) {
            if (error) *error = YXError(@"蓝奏提取码错误，请检查后重新解析");
            return nil;
        }
        if (zt != 1) {
            if (error) *error = YXError(@"蓝奏解析失败，请确认分享链接和提取码后重试");
            return nil;
        }
        retries = 0;
        NSArray *items = YJArr(body, @"text");
        if (items.count == 0) break;
        NSInteger added = 0;
        for (id item in items) {
            NSString *reference = YJStr(item, @"id");
            NSString *identifier = [[reference componentsSeparatedByString:@"?"] firstObject] ?: @"";
            if (identifier.length == 0 || [seen containsObject:identifier]) continue;
            [seen addObject:identifier];
            NSString *nameAll = YJStr(item, @"name_all");
            NSString *name = nameAll.length ? nameAll : YJStr(item, @"name");
            YXShareFile *f = [YXShareFile new];
            f.fileId = identifier;
            f.name = YXTrim(name);
            f.size = YXParseDisplaySize(YJStr(item, @"size"));
            f.isDir = NO;
            f.token = [reference containsString:@"?"] ? [NSString stringWithFormat:@"%@/%@", page.origin, reference] : @"";
            f.modified = YJStr(item, @"time");
            [all addObject:f];
            added++;
        }
        if (added == 0) {
            if (error) *error = YXError(@"蓝奏分页重复，请重新打开目录");
            return nil;
        }
        pg += 1;
    }
    return all;
}

#pragma mark 取直链

- (YXDownloadLink *)downloadLinkForSession:(YXShareSession *)session file:(YXShareFile *)file cookie:(NSString *)cookie error:(NSError **)error {
    YXLzPage *page;
    @synchronized (_lock) { page = _pages[session.shareId ?: @""]; }
    if (!page) {
        if (error) *error = YXError(@"蓝奏分享会话已失效，请重新解析");
        return nil;
    }
    NSString *pwd = session.token.length ? session.token : nil;
    return [self downloadLinkForPage:page file:file pwd:pwd error:error];
}

- (YXDownloadLink *)downloadLinkForPage:(YXLzPage *)page file:(YXShareFile *)file pwd:(NSString *)pwd error:(NSError **)error {
    NSString *origin = page.origin;
    NSString *memberURL = file.token.length ? file.token : nil;
    NSString *referer = memberURL ?: page.shareURL;
    NSString *html;
    if (memberURL) {
        html = [self fetchPageFollowing:memberURL error:error];
    } else if (page.isFolder) {
        NSString *memberPage = [NSString stringWithFormat:@"%@/%@", origin, file.fileId];
        referer = memberPage;
        html = [self fetchPageFollowing:memberPage error:error];
    } else {
        html = page.html;
    }
    if (!html) return nil;
    NSString *src = YXRegexFirstOpt(@"<iframe[^>]+src=[\"']([^\"']+)[\"']", html, 1, NSRegularExpressionCaseInsensitive);
    if (src.length) {
        NSString *iframe = LZAbsolutize(origin, src);
        if (![[LZHost(iframe) lowercaseString] isEqualToString:[LZHost(referer) lowercaseString]]) {
            if (error) *error = YXError(@"蓝奏下载页面地址异常，请检查分享链接");
            return nil;
        }
        html = [self fetchPage:iframe referer:referer error:error];
        if (!html) return nil;
        referer = iframe;
    }
    NSString *fileId = page.isFolder ? nil : page.fileId;
    if (fileId.length == 0) fileId = YXRegexFirstOpt(@"(?:ajaxm|ajaxfile)\\.php\\?file=(\\d+)", html, 1, NSRegularExpressionCaseInsensitive);
    if (fileId.length == 0) fileId = YXRegexFirstOpt(@"file=(\\d+)", html, 1, NSRegularExpressionCaseInsensitive);
    if (fileId.length == 0) {
        if (error) *error = YXError(@"蓝奏解析失败，请确认分享链接和提取码后重试");
        return nil;
    }

    BOOL passwordRequired = page.needsPwd || [html containsString:@"function down_p("];
    if (passwordRequired && pwd.length == 0) {
        if (error) *error = YXError(@"此蓝奏分享需要提取码，请填写后重新解析");
        return nil;
    }
    BOOL withPwd = passwordRequired && pwd.length > 0;
    NSString *ajaxURL = LZResolveAjaxURL(html, origin, fileId, withPwd);

    NSDictionary<NSString *, NSString *> *downData = nil;
    for (NSDictionary<NSString *, NSString *> *obj in LZDataObjects(html)) {
        if ([obj[@"action"] isEqualToString:@"downprocess"] && obj[@"sign"].length) { downData = obj; break; }
    }
    NSString *sign = downData[@"sign"];
    if (!sign) sign = LZJsVar(html, @"wp_sign");
    if (!sign) sign = LZJsVar(html, @"sign");
    if (!sign) sign = LZInputValue(html, @"sign");
    if (!sign) {
        if (error) *error = YXError(@"蓝奏分享页缺少下载参数，请重新解析");
        return nil;
    }
    NSMutableArray<NSArray<NSString *> *> *fields = [NSMutableArray arrayWithArray:@[@[@"action", @"downprocess"], @[@"sign", sign]]];
    if (withPwd && pwd.length) {
        [fields addObject:@[@"p", pwd]];
        [fields addObject:@[@"kd", @"1"]];
    } else {
        NSString *ajaxData = LZJsVar(html, @"ajaxdata");
        if (!ajaxData) ajaxData = downData[@"signs"] ?: @"";
        NSString *key = downData[@"websignkey"] ?: @"";
        if (key.length == 0) {
            if (ajaxData.length == 0) {
                key = LZJsVar(html, @"websignkey") ?: LZInputValue(html, @"websignkey") ?: @"";
            } else {
                key = ajaxData;
            }
        }
        if (key.length == 0) {
            if (error) *error = YXError(@"蓝奏分享页缺少下载参数，请重新解析");
            return nil;
        }
        if (ajaxData.length) [fields addObject:@[@"signs", ajaxData]];
        NSString *websign = downData[@"websign"];
        if (!websign) websign = LZJsVar(html, @"websign") ?: @"";
        [fields addObject:@[@"websignkey", key]];
        [fields addObject:@[@"websign", websign]];
        [fields addObject:@[@"kd", @"1"]];
        [fields addObject:@[@"ves", @"1"]];
    }
    NSDictionary *json = [self formPost:ajaxURL fields:fields referer:referer origin:origin error:error];
    if (!json) return nil;
    if (![self validateAjax:json error:error]) return nil;
    NSString *dom = YJStr(json, @"dom");
    NSString *rel = YJStr(json, @"url");
    NSURLComponents *domComponents = [NSURLComponents componentsWithString:dom];
    if (dom.length == 0 || rel.length == 0 || [rel hasPrefix:@"/"] || [rel containsString:@"://"] || domComponents.host.length == 0) {
        if (error) *error = YXError(@"蓝奏解析失败，请确认分享链接和提取码后重试");
        return nil;
    }
    NSString *domScheme = domComponents.scheme.length ? domComponents.scheme : @"https";
    NSString *jump = [NSString stringWithFormat:@"%@://%@/file/%@", domScheme, domComponents.host, rel];
    NSString *finalURL = nil;
    long long size = 0;
    if (![self probeAndVerify:jump shareOrigin:origin finalURL:&finalURL size:&size error:error]) return nil;
    YXDownloadLink *link = [YXDownloadLink new];
    NSString *inf = YJStr(json, @"inf");
    link.fileName = file.name.length ? file.name : inf;
    link.url = finalURL ?: @"";
    link.size = size > 0 ? size : file.size;
    link.headers = @{
        @"User-Agent": YXUserAgentChrome,
        @"Referer": [NSString stringWithFormat:@"%@/", origin],
        @"Cookie": [self cookieHeader:LZHost(finalURL) extra:@"down_ip=1"],
    };
    return link;
}

- (NSDictionary *)downloadHeaders:(NSString *)url shareOrigin:(NSString *)shareOrigin {
    return @{
        @"User-Agent": YXUserAgentChrome,
        @"Referer": [NSString stringWithFormat:@"%@/", shareOrigin],
        @"Cookie": [self cookieHeader:LZHost(url) extra:@"down_ip=1"],
    };
}

- (long long)rangeProbe:(NSString *)url shareOrigin:(NSString *)shareOrigin {
    NSMutableDictionary *headers = [NSMutableDictionary dictionaryWithDictionary:[self downloadHeaders:url shareOrigin:shareOrigin]];
    headers[@"Range"] = @"bytes=0-0";
    YXResponse *response = [[YXHTTPClient shared] send:url method:@"GET" headers:headers body:nil followRedirects:NO timeout:20 error:nil];
    NSString *range = [response header:@"Content-Range"];
    NSString *total = [[range componentsSeparatedByString:@"/"] lastObject];
    return total.longLongValue;
}

- (long long)sizeFromResponse:(YXResponse *)response {
    NSString *range = [response header:@"Content-Range"];
    if (range.length) return [[range componentsSeparatedByString:@"/"] lastObject].longLongValue;
    if (response.status == 200) return [response header:@"Content-Length"].longLongValue;
    return 0;
}

- (BOOL)probeAndVerify:(NSString *)jump shareOrigin:(NSString *)shareOrigin finalURL:(NSString **)outURL size:(long long *)outSize error:(NSError **)error {
    NSString *url = jump;
    [self setCookie:LZHost(jump) name:@"down_ip" value:@"1"];
    NSMutableSet<NSString *> *confirmed = [NSMutableSet set];
    NSMutableSet<NSString *> *challenged = [NSMutableSet set];
    NSMutableSet<NSString *> *visited = [NSMutableSet set];
    for (int i = 0; i < 8; i++) {
        NSString *host = LZHost(url);
        if (host.length == 0) {
            if (error) *error = YXError(@"蓝奏下载地址暂时不可用，请稍后重试");
            return NO;
        }
        if ([visited containsObject:url]) {
            if (error) *error = YXError(@"蓝奏下载地址循环跳转，请重新解析");
            return NO;
        }
        [visited addObject:url];
        YXResponse *response = [[YXHTTPClient shared] send:url method:@"HEAD" headers:[self downloadHeaders:url shareOrigin:shareOrigin] body:nil followRedirects:NO timeout:20 error:nil];
        if (!response) {
            long long size = [self rangeProbe:url shareOrigin:shareOrigin];
            if (size > 0) { if (outURL) *outURL = url; if (outSize) *outSize = size; return YES; }
            if (error) *error = YXError(@"蓝奏下载地址暂时不可用，请稍后重试");
            return NO;
        }
        NSInteger status = response.status;
        if (status >= 300 && status < 400) {
            NSString *location = [response header:@"Location"];
            if (location.length == 0) {
                if (error) *error = YXError(@"蓝奏下载地址暂时不可用，请稍后重试");
                return NO;
            }
            url = LZAbsolutize(url, location);
            continue;
        }
        if (status == 200 || status == 206) {
            NSString *contentType = [response header:@"Content-Type"] ?: @"";
            if ([contentType containsString:@"text/html"]) {
                YXResponse *pageResponse = [[YXHTTPClient shared] send:url method:@"GET" headers:[self downloadHeaders:url shareOrigin:shareOrigin] body:nil followRedirects:YES timeout:20 error:nil];
                NSString *body = pageResponse.text ?: @"";
                NSString *challenge = LZChallengeCookie(body);
                if (challenge.length) {
                    if ([challenged containsObject:host]) {
                        if (error) *error = YXError(@"蓝奏需要进一步验证，请在分享页完成验证后重试");
                        return NO;
                    }
                    [challenged addObject:host];
                    [self setCookie:host name:@"acw_sc__v2" value:challenge];
                    [visited removeObject:url];
                    continue;
                }
                if ([body containsString:@"验证并下载"] && ![confirmed containsObject:host]) {
                    [confirmed addObject:host];
                    NSString *verified = [self submitVerify:url html:body shareOrigin:shareOrigin error:error];
                    if (verified.length) { url = verified; continue; }
                }
                if (error) *error = YXError(@"蓝奏返回的是验证页面，请稍后重试");
                return NO;
            }
            long long size = [self sizeFromResponse:response];
            if (size <= 0) size = [self rangeProbe:url shareOrigin:shareOrigin];
            if (outURL) *outURL = url;
            if (outSize) *outSize = size;
            return YES;
        }
        if (status == 403 || status == 404 || status == 410) {
            if (error) *error = YXError(@"蓝奏下载地址已失效，请稍后重新解析");
            return NO;
        }
        if (status == 429) {
            if (error) *error = YXError(@"蓝奏下载请求过于频繁，请稍后再试");
            return NO;
        }
        long long size = [self rangeProbe:url shareOrigin:shareOrigin];
        if (size > 0) { if (outURL) *outURL = url; if (outSize) *outSize = size; return YES; }
        if (error) *error = YXError(@"蓝奏下载地址暂时不可用，请稍后重试");
        return NO;
    }
    if (error) *error = YXError(@"蓝奏下载地址暂时不可用，请稍后重试");
    return NO;
}

/// 提交「验证并下载」，返回新的直链地址
- (NSString *)submitVerify:(NSString *)nodeURL html:(NSString *)html shareOrigin:(NSString *)shareOrigin error:(NSError **)error {
    NSURLComponents *components = [NSURLComponents componentsWithString:nodeURL];
    NSString *host = components.host;
    if (host.length == 0) return nil;
    NSArray<NSArray<NSString *> *> *objects = YXRegexAllOpt(@"data\\s*:\\s*\\{([^{}]*(?:\\{[^{}]*\\}[^{}]*)*)\\}", html, NSRegularExpressionDotMatchesLineSeparators);
    NSString *data = nil;
    for (NSArray<NSString *> *m in objects) {
        if ([m[1] containsString:@"'file'"] || [m[1] containsString:@"\"file\""]) { data = m[1]; break; }
    }
    NSString *file = data ? YXRegexFirstOpt(@"['\"]?file['\"]?\\s*:\\s*['\"]([^'\"]+)['\"]", data, 1, NSRegularExpressionCaseInsensitive) : nil;
    if (!file) file = YXRegexFirstOpt(@"name=[\"']file[\"'][^>]*value=[\"']([^\"']+)[\"']", html, 1, NSRegularExpressionCaseInsensitive);
    NSString *sign = data ? YXRegexFirstOpt(@"['\"]?sign['\"]?\\s*:\\s*['\"]([^'\"]+)['\"]", data, 1, NSRegularExpressionCaseInsensitive) : nil;
    if (!sign) sign = LZJsVar(html, @"sign");
    if (!sign) sign = LZInputValue(html, @"sign");
    if (file.length == 0 || sign.length == 0) return nil;

    [NSThread sleepForTimeInterval:2.0];
    NSString *scheme = components.scheme.length ? components.scheme : @"https";
    NSString *ajax = [NSString stringWithFormat:@"%@://%@/ajax.php", scheme, host];
    NSDictionary *json = [self formPost:ajax
                                 fields:@[@[@"file", file], @[@"el", @"2"], @[@"sign", sign]]
                                referer:nodeURL
                                 origin:[NSString stringWithFormat:@"%@://%@", scheme, host]
                                  error:nil];
    if (!json) {
        if (error) *error = YXError(@"蓝奏下载验证服务暂时不可用，请稍后重试");
        return nil;
    }
    NSString *url = YJStr(json, @"url");
    if (!(YJInt(json, @"zt") == 1 && url.length)) {
        if (error) *error = YXError(url.length ? url : @"蓝奏需要进一步验证，请稍后重试");
        return nil;
    }
    if ([url isEqualToString:@"?SignError"]) {
        if (error) *error = YXError(@"蓝奏下载验证已过期，请重新解析");
        return nil;
    }
    return url;
}

@end

id<YXShareResolver> YXMakeLanzouResolver(void) { return [YXLanzouResolver new]; }