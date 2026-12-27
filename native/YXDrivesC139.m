//
//  YXDrivesC139.m
//  随心下 —— 139 网盘（和彩云）分享解析器（纯 ObjC 移植自云析 iOS）
//  请求体 AES-128-CBC 加密（随机 IV 拼在密文前），响应同样加密、可能再 gzip 一层
//

#import "YXDrives.h"
#import "YXUtil.h"
#import "YXHTTP.h"

static NSString *const kC139PcUA = @"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";
static NSString *const kC139MobileUA = @"Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/150.0.0.0 Mobile Safari/537.36";
static NSString *const kC139KeyStr = @"PVGDwmcvfs1uV3d1";
static NSString *const kC139Base = @"https://share-kd-njs.yun.139.com/yun-share/richlifeApp/devapp/IOutLink";

static NSString * _Nullable C139CookieValue(NSString *cookie, NSString *name) {
    for (NSString *part in [cookie ?: @"" componentsSeparatedByString:@";"]) {
        NSString *kv = YXTrim(part);
        NSString *prefix = [name stringByAppendingString:@"="];
        if ([kv hasPrefix:prefix]) {
            NSString *value = [kv substringFromIndex:prefix.length];
            if (value.length) return value;
        }
    }
    return nil;
}

static NSData *C139Key(void) {
    return [kC139KeyStr dataUsingEncoding:NSUTF8StringEncoding];
}

static NSString * _Nullable C139Base64Decode(NSString *text) {
    if (text.length == 0) return nil;
    NSString *t = [text stringByRemovingPercentEncoding] ?: text;
    while (t.length % 4 != 0) t = [t stringByAppendingString:@"="];
    NSData *data = [[NSData alloc] initWithBase64EncodedString:t options:NSDataBase64DecodingIgnoreUnknownCharacters];
    if (!data) return nil;
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

BOOL YX139IsValidCookie(NSString *cookie) {
    return C139CookieValue(cookie, @"authorization") != nil ||
        (C139CookieValue(cookie, @"Os_SSo_Sid") != nil && C139CookieValue(cookie, @"RMKEY") != nil);
}

static NSString * _Nullable C139Account(NSString *cookie) {
    NSString *encrypted = C139CookieValue(cookie, @"ORCHES-I-ACCOUNT-ENCRYPT");
    if (encrypted.length) {
        NSString *decoded = C139Base64Decode(encrypted);
        if (decoded.length) return decoded;
    }
    NSString *auth = C139CookieValue(cookie, @"authorization");
    if (auth.length) {
        NSString *stripped = YXTrim([auth stringByReplacingOccurrencesOfString:@"Basic" withString:@""]);
        NSString *decoded = C139Base64Decode(stripped);
        if (decoded.length) {
            NSArray<NSString *> *parts = [decoded componentsSeparatedByString:@":"];
            if (parts.count > 1 && parts[1].length) return parts[1];
        }
    }
    return C139CookieValue(cookie, @"Login_UserNumber");
}

static NSString *C139Encrypt(NSString *plain) {
    uint8_t ivBytes[16];
    arc4random_buf(ivBytes, 16);
    NSData *iv = [NSData dataWithBytes:ivBytes length:16];
    NSData *plainData = [plain ?: @"" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *cipher = YXAES128CBCEncrypt(plainData, C139Key(), iv);
    NSMutableData *combined = [NSMutableData dataWithData:iv];
    [combined appendData:cipher];
    return [combined base64EncodedStringWithOptions:0];
}

static NSString * _Nullable C139Decrypt(NSString *b64) {
    NSString *trimmed = YXTrim(b64 ?: @"");
    if (trimmed.length == 0) return nil;
    NSData *raw = [[NSData alloc] initWithBase64EncodedString:trimmed options:NSDataBase64DecodingIgnoreUnknownCharacters];
    if (raw.length <= 16) return nil;
    NSData *iv = [raw subdataWithRange:NSMakeRange(0, 16)];
    NSData *cipher = [raw subdataWithRange:NSMakeRange(16, raw.length - 16)];
    NSData *plain = YXAES128CBCDecrypt(cipher, C139Key(), iv);
    if (!plain) return nil;
    const uint8_t *bytes = plain.bytes;
    if (plain.length > 2 && bytes[0] == 0x1f && bytes[1] == 0x8b) {
        NSData *inflated = YXGunzip(plain);
        if (inflated) plain = inflated;
    }
    return [[NSString alloc] initWithData:plain encoding:NSUTF8StringEncoding];
}

/// 与 JS encodeURIComponent 一致（注意 `~` 会被编码）
static NSString *C139EncodeURIComponent(NSString *text) {
    NSMutableCharacterSet *allowed = [[NSCharacterSet alphanumericCharacterSet] mutableCopy];
    [allowed addCharactersInString:@"-_.*!'()"];
    return [text stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: text;
}

static NSString *C139Sign(NSString *body) {
    static NSDateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [NSDateFormatter new];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    });
    NSString *ts;
    @synchronized (formatter) { ts = [formatter stringFromDate:[NSDate date]]; }
    static NSString *pool = @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
    NSMutableString *rand = [NSMutableString stringWithCapacity:16];
    for (int i = 0; i < 16; i++) {
        unichar c = [pool characterAtIndex:arc4random_uniform((uint32_t)pool.length)];
        [rand appendFormat:@"%C", c];
    }
    NSString *encoded = C139EncodeURIComponent(body ?: @"");
    NSMutableArray<NSNumber *> *codes = [NSMutableArray arrayWithCapacity:encoded.length];
    for (NSUInteger i = 0; i < encoded.length; i++) [codes addObject:@([encoded characterAtIndex:i])];
    [codes sortUsingSelector:@selector(compare:)];
    NSMutableString *sorted = [NSMutableString stringWithCapacity:encoded.length];
    for (NSNumber *num in codes) [sorted appendFormat:@"%C", (unichar)num.unsignedShortValue];
    NSString *b64 = [[sorted dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
    NSString *inner = [NSString stringWithFormat:@"%@:%@", ts, rand];
    NSString *hash = YXMD5Hex([YXMD5Hex(b64) stringByAppendingString:YXMD5Hex(inner)]);
    return [NSString stringWithFormat:@"%@,%@,%@", ts, rand, hash.uppercaseString];
}

@interface YXC139Resolver : NSObject <YXShareResolver>
@end

@implementation YXC139Resolver

- (NSDictionary *)postPath:(NSString *)path object:(NSDictionary *)object authorization:(NSString *)authorization sign:(BOOL)useSign error:(NSError **)error {
    NSData *plainData = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
    NSString *plain = [[NSString alloc] initWithData:plainData encoding:NSUTF8StringEncoding] ?: @"{}";
    NSMutableDictionary *headers = [NSMutableDictionary dictionaryWithDictionary:@{
        @"hcy-cool-flag": @"1",
        @"x-deviceinfo": @"||3|12.27.0|||||chrome 150.0.0.0|360X444|zh-cn|||",
        @"x-huawei-channelsrc": @"10245500",
        @"x-mm-source": @"0002",
        @"Content-Type": @"application/json;charset=UTF-8",
        @"User-Agent": kC139MobileUA,
        @"Origin": @"https://yun.139.com",
        @"Referer": @"https://yun.139.com/",
        @"Accept": @"application/json, text/plain, */*",
    }];
    if (authorization.length) headers[@"Authorization"] = authorization;
    if (useSign) headers[@"mcloud-sign"] = C139Sign(plain);
    NSString *url = [NSString stringWithFormat:@"%@/%@", kC139Base, path];
    NSData *body = [C139Encrypt(plain) dataUsingEncoding:NSUTF8StringEncoding];
    YXResponse *r = [[YXHTTPClient shared] send:url method:@"POST" headers:headers body:body followRedirects:YES timeout:25 error:error];
    if (!r) return nil;
    NSString *decrypted = C139Decrypt(r.text);
    if (decrypted.length) {
        id json = YJParseText(decrypted);
        if ([json isKindOfClass:[NSDictionary class]]) return json;
    }
    id json = YJParseData(r.data);
    if (![json isKindOfClass:[NSDictionary class]]) {
        if (error) *error = YXError([NSString stringWithFormat:@"139 响应解析失败（HTTP %ld）", (long)r.status]);
        return nil;
    }
    return json;
}

+ (BOOL)check:(id)json fallback:(NSString *)fallback error:(NSError **)error {
    NSString *code = YJStr(json, @"resultCode");
    BOOL failed = (code.length > 0 && ![code isEqualToString:@"0"]) || (YJHas(json, @"success") && !YJBool(json, @"success"));
    if (!failed) return YES;
    NSString *desc = YJStr(json, @"desc");
    if (error) *error = YXError(desc.length ? [@"139：" stringByAppendingString:desc] : [NSString stringWithFormat:@"%@（%@）", fallback ?: @"139 请求失败", code]);
    return NO;
}

- (YXShareSession *)openShare:(YXParsedShare *)share cookie:(NSString *)cookie error:(NSError **)error {
    NSDictionary *body = @{@"getOutLinkGeneralReq": @{@"linkID": share.shareId ?: @"", @"isPasswd": @1, @"account": @""}};
    NSDictionary *json = [self postPath:@"getOutLinkGeneral" object:body authorization:nil sign:NO error:error];
    if (!json) return nil;
    id general = YJAt(YJArr(YJNode(YJNode(json, @"data"), @"getOutLinkGeneralResp"), @"outLinkGeneral"), 0);
    NSString *code = share.pwd.length ? share.pwd : YJStr(general, @"passwd");
    NSString *title = YJStr(general, @"lkName");
    YXShareSession *session = [YXShareSession new];
    session.platform = YXSharePlatformC139;
    session.shareId = share.shareId ?: @"";
    session.token = code ?: @"";
    session.title = title.length ? title : share.shareId;
    session.rootId = @"root";
    return session;
}

- (NSArray<YXShareFile *> *)listSession:(YXShareSession *)session dirId:(NSString *)dirId cookie:(NSString *)cookie error:(NSError **)error {
    NSString *pca = (dirId.length == 0 || [dirId isEqualToString:@"0"]) ? @"root" : dirId;
    NSMutableArray<YXShareFile *> *all = [NSMutableArray array];
    NSInteger begin = 1;
    while (begin <= 20000) {
        NSDictionary *body = @{@"getOutLinkInfoReq": @{
            @"account": @"", @"linkID": session.shareId ?: @"", @"passwd": session.token ?: @"", @"caSrt": @1, @"coSrt": @1,
            @"srtDr": @0, @"bNum": @(begin), @"pCaID": pca, @"eNum": @(begin + 199),
        }};
        NSDictionary *json = [self postPath:@"getOutLinkInfoV6" object:body authorization:nil sign:NO error:error];
        if (!json) return nil;
        if (![self.class check:json fallback:@"获取文件列表失败" error:error]) return nil;
        id data = YJNode(json, @"data");
        NSArray *folders = YJArr(data, @"caLst");
        NSArray *files = YJArr(data, @"coLst");
        for (id f in folders) {
            YXShareFile *file = [YXShareFile new];
            file.fileId = YJStr(f, @"caID");
            file.name = YJStr(f, @"caName");
            file.size = 0;
            file.isDir = YES;
            file.parentId = pca;
            file.modified = YJStrAny(f, @[@"udTime", @"ctTime"]);
            [all addObject:file];
        }
        for (id f in files) {
            YXShareFile *file = [YXShareFile new];
            file.fileId = YJStr(f, @"coID");
            file.name = YJStr(f, @"coName");
            file.size = YJLongLong(f, @"coSize");
            file.isDir = YJHas(f, @"isdir") ? YJBool(f, @"isdir") : (YJInt(f, @"coType") == 2);
            file.parentId = pca;
            file.modified = YJStrAny(f, @[@"udTime", @"ctTime"]);
            [all addObject:file];
        }
        if ((NSInteger)(folders.count + files.count) < 200) break;
        begin += 200;
    }
    return all;
}

- (YXDownloadLink *)downloadLinkForSession:(YXShareSession *)session file:(YXShareFile *)file cookie:(NSString *)cookie error:(NSError **)error {
    NSString *account = C139Account(cookie);
    if (account.length == 0) {
        if (error) *error = YXError(@"139 网盘需要登录后才能下载，请先在「账号」页登录");
        return nil;
    }
    NSDictionary *body = @{@"dlFromOutLinkReqV3": @{
        @"account": account, @"linkID": session.shareId ?: @"", @"coIDLst": @{@"item": @[file.fileId ?: @""]},
        @"commonAccountInfo": @{@"account": account, @"accountType": @1},
    }};
    NSDictionary *json = [self postPath:@"dlFromOutLinkV3" object:body authorization:C139CookieValue(cookie, @"authorization") sign:YES error:error];
    if (!json) return nil;
    if (![self.class check:json fallback:@"获取下载链接失败" error:error]) return nil;
    NSString *url = YJStr(YJNode(json, @"data"), @"redrUrl");
    if (url.length == 0) {
        if (error) *error = YXError(@"139 未返回下载链接");
        return nil;
    }
    YXDownloadLink *link = [YXDownloadLink new];
    link.fileName = file.name;
    link.url = url;
    link.size = file.size;
    link.headers = @{@"User-Agent": kC139PcUA};
    return link;
}

@end

id<YXShareResolver> YXMakeC139Resolver(void) { return [YXC139Resolver new]; }