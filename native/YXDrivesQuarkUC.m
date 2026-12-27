//
//  YXDrivesQuarkUC.m
//  随心下 —— 夸克网盘 / UC 网盘 分享解析器（纯 ObjC 移植自云析 iOS）
//

#import "YXDrives.h"
#import "YXUtil.h"
#import "YXHTTP.h"

static NSString *const kQXBase = @"https://drive-pc.quark.cn/1/clouddrive";
static NSString *const kQXApiUA = @"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) quark-cloud-drive/2.5.20 Chrome/100.0.4896.160 Electron/18.3.5.12-a038f7b798 Safari/537.36 Channel/pckk_other_ch";

static NSString *const kUCBase = @"https://pc-api.uc.cn/1/clouddrive";
static NSString *const kUCOrigin = @"https://drive.uc.cn";
static NSString *const kUCWebUA = @"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";
static NSString *const kUCGuestUA = @"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) uc-cloud-drive/2.5.20 Chrome/100.0.4896.160 Electron/18.3.5.4-b478491100 Safari/537.36 Channel/pckk_other_ch";
static NSString *const kUCGuestSecChUa = @"\"Not=A?Brand\";v=\"99\", \"Chromium\";v=\"100\", \"Google Chrome\";v=\"100\"";

#pragma mark - 夸克

@interface YXQuarkResolver : NSObject <YXShareResolver>
@end

@implementation YXQuarkResolver {
    NSObject *_lock;
    NSString *_guestPugs;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _lock = [NSObject new];
        _guestPugs = @"";
    }
    return self;
}

- (NSDictionary *)headers:(NSString *)cookie {
    NSMutableDictionary *h = [NSMutableDictionary dictionaryWithDictionary:@{
        @"User-Agent": kQXApiUA, @"Origin": @"https://pan.quark.cn", @"Referer": @"https://pan.quark.cn/",
    }];
    if (cookie.length) h[@"Cookie"] = cookie;
    return h;
}

- (NSDictionary *)checked:(YXResponse *)response error:(NSError **)error {
    id json = YJParseData(response.data);
    if (![json isKindOfClass:[NSDictionary class]]) {
        if (error) *error = YXError([NSString stringWithFormat:@"夸克响应解析失败（HTTP %ld）", (long)response.status]);
        return nil;
    }
    NSInteger status = YJInt(json, @"status");
    NSInteger code = YJInt(json, @"code");
    if (status == 200 || (YJHas(json, @"code") && code == 0)) return json;
    NSString *message = YJStr(json, @"message");
    NSString *text;
    if (code == 23018) text = @"该文件超出游客可获取的大小上限（约 50MB），请先在「账号」页登录夸克网盘";
    else if (code == 31001) text = @"该分享需要登录夸克网盘后才能下载";
    else if (code == 14001) text = @"分享已失效或提取码有误，请重新解析";
    else if (code == 41020) text = @"文件令牌已过期，请重新解析分享";
    else text = message.length ? [NSString stringWithFormat:@"夸克：%@", message] : @"夸克请求失败";
    if (error) *error = YXError(text);
    return nil;
}

- (YXShareSession *)openShare:(YXParsedShare *)share cookie:(NSString *)cookie error:(NSError **)error {
    NSDictionary *body = @{@"pwd_id": share.shareId ?: @"", @"passcode": share.pwd ?: @"", @"support_visit_limit_private_share": @YES};
    NSString *url = [kQXBase stringByAppendingString:@"/share/sharepage/token?pr=ucpro&fr=pc"];
    YXResponse *response = [[YXHTTPClient shared] postJSON:url object:body headers:[self headers:cookie] error:error];
    if (!response) return nil;
    NSDictionary *json = [self checked:response error:error];
    if (!json) return nil;
    id data = YJNode(json, @"data");
    NSString *stoken = YJStr(data, @"stoken");
    if (stoken.length == 0) {
        if (error) *error = YXError(@"夸克未返回分享凭证，请检查提取码");
        return nil;
    }
    NSString *title = YJStr(data, @"title");
    YXShareSession *session = [YXShareSession new];
    session.platform = YXSharePlatformQuark;
    session.shareId = share.shareId ?: @"";
    session.token = stoken;
    session.title = title.length ? title : @"夸克分享";
    session.rootId = @"0";
    return session;
}

- (NSArray<YXShareFile *> *)listSession:(YXShareSession *)session dirId:(NSString *)dirId cookie:(NSString *)cookie error:(NSError **)error {
    NSMutableArray<YXShareFile *> *all = [NSMutableArray array];
    NSInteger page = 1;
    NSInteger size = 100;
    while (page <= 50) {
        NSString *url = [NSString stringWithFormat:
            @"%@/share/sharepage/detail?pr=ucpro&fr=pc&pwd_id=%@&stoken=%@&pdir_fid=%@&ver=2&force=0"
             "&_page=%ld&_size=%ld&_fetch_banner=0&_fetch_share=0&fetch_relate_conversation=0"
             "&_fetch_total=1&_sort=file_type:asc,file_name:asc",
            kQXBase, session.shareId, [YXHTTPClient queryEncode:session.token], dirId ?: @"0", (long)page, (long)size];
        YXResponse *response = [[YXHTTPClient shared] get:url headers:[self headers:cookie] error:error];
        if (!response) return nil;
        NSDictionary *json = [self checked:response error:error];
        if (!json) return nil;
        NSArray *items = YJArr(YJNode(json, @"data"), @"list");
        for (id item in items) {
            YXShareFile *f = [YXShareFile new];
            f.fileId = YJStr(item, @"fid");
            f.name = YJStr(item, @"file_name");
            f.size = YJLongLong(item, @"size");
            f.isDir = YJBool(item, @"dir");
            f.parentId = YJStr(item, @"pdir_fid");
            f.token = YJStr(item, @"share_fid_token");
            f.modified = YXFormatDate(YJLongLong(item, @"updated_at") / 1000);
            [all addObject:f];
        }
        NSInteger total = YJInt(YJNode(json, @"metadata"), @"_total");
        if ((NSInteger)items.count < size || (total > 0 && (NSInteger)all.count >= total)) break;
        page += 1;
    }
    return all;
}

- (YXDownloadLink *)downloadLinkForSession:(YXShareSession *)session file:(YXShareFile *)file cookie:(NSString *)cookie error:(NSError **)error {
    NSDictionary *body = @{
        @"fids": @[file.fileId ?: @""], @"fids_token": @[file.token ?: @""], @"pwd_id": session.shareId ?: @"",
        @"stoken": session.token ?: @"", @"speedup_session": @"", @"token": @"",
    };
    BOOL isGuest = cookie.length == 0;
    NSString *requestCookie;
    @synchronized (_lock) { requestCookie = isGuest ? _guestPugs : cookie; }
    NSMutableDictionary *h = [NSMutableDictionary dictionaryWithDictionary:@{@"User-Agent": kQXApiUA}];
    if (requestCookie.length) h[@"Cookie"] = requestCookie;
    NSString *url = [kQXBase stringByAppendingString:@"/file/download?pr=ucpro&fr=pc&sys=win32&ve=3.23.2"];
    YXResponse *response = [[YXHTTPClient shared] postJSON:url object:body headers:h error:error];
    if (!response) return nil;
    NSString *pugs = response.cookies[@"__pugs"];
    if (pugs.length) {
        @synchronized (_lock) { _guestPugs = [@"__pugs=" stringByAppendingString:pugs]; }
    }
    NSDictionary *json = [self checked:response error:error];
    if (!json) return nil;
    id item = YJAt(YJNode(json, @"data"), 0);
    NSString *downloadURL = YJStr(item, @"download_url");
    if (downloadURL.length == 0) {
        if (error) *error = YXError(@"夸克未返回下载链接");
        return nil;
    }
    NSString *downloadCookie;
    @synchronized (_lock) { downloadCookie = isGuest ? _guestPugs : cookie; }
    NSMutableDictionary *downloadHeaders = [NSMutableDictionary dictionaryWithDictionary:@{
        @"User-Agent": kQXApiUA, @"Referer": @"https://pan.quark.cn/",
    }];
    if (downloadCookie.length) downloadHeaders[@"Cookie"] = downloadCookie;
    YXDownloadLink *link = [YXDownloadLink new];
    NSString *name = YJStr(item, @"file_name");
    link.fileName = name.length ? name : file.name;
    link.url = downloadURL;
    long long size = YJLongLong(item, @"size");
    link.size = size > 0 ? size : file.size;
    link.headers = downloadHeaders;
    return link;
}

+ (NSString *)fetchNickname:(NSString *)cookie error:(NSError **)error {
    YXResponse *response = [[YXHTTPClient shared] get:@"https://pan.quark.cn/account/info"
                                               headers:@{@"Cookie": cookie ?: @"", @"User-Agent": kQXApiUA}
                                                 error:nil];
    if (!response) return nil;
    id json = YJParseData(response.data);
    if (![json isKindOfClass:[NSDictionary class]] || !YJBool(json, @"success")) {
        if (error) *error = YXError(@"Cookie 无效或已过期，请重新登录夸克网盘");
        return nil;
    }
    NSString *nickname = YJStr(YJNode(json, @"data"), @"nickname");
    return nickname ?: @"";
}

@end

#pragma mark - UC

@interface YXUCResolver : NSObject <YXShareResolver>
@end

@implementation YXUCResolver {
    NSObject *_lock;
    NSString *_guestPugs;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _lock = [NSObject new];
        _guestPugs = @"";
    }
    return self;
}

- (NSDictionary *)checked:(YXResponse *)response error:(NSError **)error {
    id json = YJParseData(response.data);
    if (![json isKindOfClass:[NSDictionary class]]) {
        if (error) *error = YXError([NSString stringWithFormat:@"UC 响应解析失败（HTTP %ld）", (long)response.status]);
        return nil;
    }
    NSInteger status = YJInt(json, @"status");
    NSInteger code = YJInt(json, @"code");
    if (status == 200 || (YJHas(json, @"code") && code == 0)) return json;
    NSString *text;
    if (code == 31001) text = @"该分享需要登录 UC 网盘后才能下载";
    else if (code == 23018) text = @"该文件超出游客可获取的大小上限，请先在「账号」页登录 UC 网盘";
    else if (code == 14001) text = @"分享已失效或提取码有误，请重新解析";
    else if (code == 41020) text = @"文件令牌已过期，请重新解析分享";
    else {
        NSString *message = YJStr(json, @"message");
        text = message.length ? [NSString stringWithFormat:@"UC：%@", message] : @"UC 请求失败";
    }
    if (error) *error = YXError(text);
    return nil;
}

- (YXShareSession *)openShare:(YXParsedShare *)share cookie:(NSString *)cookie error:(NSError **)error {
    NSMutableDictionary *headers = [NSMutableDictionary dictionaryWithDictionary:@{@"User-Agent": kUCWebUA}];
    if (cookie.length) headers[@"Cookie"] = cookie;
    NSDictionary *body = @{@"pwd_id": share.shareId ?: @"", @"passcode": share.pwd ?: @"", @"share_for_transfer": @YES};
    NSString *url = [kUCBase stringByAppendingString:@"/share/sharepage/token?pr=UCBrowser&fr=pc"];
    YXResponse *response = [[YXHTTPClient shared] postJSON:url object:body headers:headers error:error];
    if (!response) return nil;
    NSDictionary *json = [self checked:response error:error];
    if (!json) return nil;
    id data = YJNode(json, @"data");
    NSString *stoken = YJStr(data, @"stoken");
    if (stoken.length == 0) {
        if (error) *error = YXError(@"UC 未返回分享凭证，请检查提取码");
        return nil;
    }
    NSString *title = YJStr(data, @"title");
    YXShareSession *session = [YXShareSession new];
    session.platform = YXSharePlatformUC;
    session.shareId = share.shareId ?: @"";
    session.token = stoken;
    session.title = title.length ? title : @"UC 分享";
    session.rootId = @"0";
    return session;
}

- (NSArray<YXShareFile *> *)listSession:(YXShareSession *)session dirId:(NSString *)dirId cookie:(NSString *)cookie error:(NSError **)error {
    NSMutableDictionary *headers = [NSMutableDictionary dictionaryWithDictionary:@{
        @"User-Agent": kUCWebUA, @"Origin": @"https://fast.uc.cn", @"Referer": @"https://fast.uc.cn/",
    }];
    if (cookie.length) headers[@"Cookie"] = cookie;
    NSMutableArray<YXShareFile *> *all = [NSMutableArray array];
    NSInteger size = 50;
    for (NSInteger page = 1; page <= 100; page++) {
        NSString *url = [NSString stringWithFormat:
            @"%@/transfer_share/detail?entry=ft&fr=pc&pr=UCBrowser&pwd_id=%@&pdir_fid=%@"
             "&fetch_file_list=1&passcode=&_page=%ld&_size=%ld&_fetch_total=1&_fetch_task=1&_fetch_share=1&_sort="
             "&stoken=%@",
            kUCBase, session.shareId, dirId ?: @"0", (long)page, (long)size, [YXHTTPClient queryEncode:session.token]];
        YXResponse *response = [[YXHTTPClient shared] get:url headers:headers error:error];
        if (!response) return nil;
        NSDictionary *json = [self checked:response error:error];
        if (!json) return nil;
        id data = YJNode(json, @"data");
        NSArray *items = YJHas(data, @"list") ? YJArr(data, @"list") : YJArr(YJNode(data, @"detail_info"), @"list");
        for (id item in items) {
            YXShareFile *f = [YXShareFile new];
            f.fileId = YJStr(item, @"fid");
            f.name = YJStr(item, @"file_name");
            f.size = YJLongLong(item, @"size");
            f.isDir = YJBool(item, @"dir");
            f.parentId = YJStr(item, @"pdir_fid");
            f.token = YJStr(item, @"share_fid_token");
            f.modified = YXFormatDate(YJLongLong(item, @"updated_at") / 1000);
            [all addObject:f];
        }
        if ((NSInteger)items.count < size) break;
    }
    return all;
}

- (NSDictionary *)downloadHeaders:(NSString *)cookie guest:(BOOL)guest {
    NSMutableDictionary *h = [NSMutableDictionary dictionaryWithDictionary:@{
        @"Referer": [kUCOrigin stringByAppendingString:@"/"], @"Origin": kUCOrigin,
    }];
    if (guest) {
        h[@"User-Agent"] = kUCGuestUA;
        h[@"Sec-Ch-Ua"] = kUCGuestSecChUa;
    } else {
        h[@"User-Agent"] = kUCWebUA;
    }
    if (cookie.length) h[@"Cookie"] = cookie;
    return h;
}

- (YXDownloadLink *)videoPreview:(YXShareSession *)session file:(YXShareFile *)file cookie:(NSString *)cookie {
    NSString *url = [NSString stringWithFormat:
        @"%@/share/sharepage/video_preview?pr=UCBrowser&fr=h5&pwd_id=%@&stoken=%@&fid=%@&fid_token=%@",
        kUCBase, [YXHTTPClient queryEncode:session.shareId], [YXHTTPClient queryEncode:session.token],
        [YXHTTPClient queryEncode:file.fileId], [YXHTTPClient queryEncode:file.token]];
    YXResponse *response = [[YXHTTPClient shared] get:url headers:@{
        @"Cookie": cookie ?: @"", @"User-Agent": kUCWebUA, @"Origin": kUCOrigin, @"Referer": [kUCOrigin stringByAppendingString:@"/"],
    } error:nil];
    if (!response) return nil;
    id json = YJParseData(response.data);
    if (![json isKindOfClass:[NSDictionary class]]) return nil;
    if (!(YJInt(json, @"status") == 200 || YJInt(json, @"code") == 0)) return nil;
    id info = YJNode(YJNode(json, @"data"), @"play_info");
    NSString *direct = YJStr(info, @"url");
    if (direct.length == 0) return nil;
    long long size = YJLongLong(info, @"size");
    YXDownloadLink *link = [YXDownloadLink new];
    link.fileName = file.name;
    link.url = direct;
    link.size = size > 0 ? size : file.size;
    link.headers = [self downloadHeaders:cookie guest:NO];
    return link;
}

- (YXDownloadLink *)downloadLinkForSession:(YXShareSession *)session file:(YXShareFile *)file cookie:(NSString *)cookie error:(NSError **)error {
    BOOL isGuest = cookie.length == 0;
    NSString *ext = [file.name pathExtension].lowercaseString ?: @"";
    NSSet *videoExts = [NSSet setWithArray:@[@"mp4", @"mkv", @"mov", @"avi", @"webm", @"flv", @"ts", @"m3u8", @"wmv", @"rmvb"]];
    if (!isGuest && [videoExts containsObject:ext]) {
        YXDownloadLink *preview = [self videoPreview:session file:file cookie:cookie];
        if (preview) return preview;
    }
    NSDictionary *body = @{
        @"fids": @[file.fileId ?: @""], @"pwd_id": session.shareId ?: @"",
        @"stoken": session.token ?: @"", @"fids_token": @[file.token ?: @""],
    };
    NSMutableDictionary *headers;
    if (isGuest) {
        headers = [NSMutableDictionary dictionaryWithDictionary:@{@"User-Agent": kUCGuestUA, @"Sec-Ch-Ua": kUCGuestSecChUa}];
        NSString *pugs;
        @synchronized (_lock) { pugs = _guestPugs; }
        if (pugs.length) headers[@"Cookie"] = pugs;
    } else {
        headers = [NSMutableDictionary dictionaryWithDictionary:@{@"User-Agent": kUCWebUA, @"Cookie": cookie}];
    }
    NSString *url = [kUCBase stringByAppendingString:@"/file/download?entry=ft&fr=pc&pr=UCBrowser"];
    YXResponse *response = [[YXHTTPClient shared] postJSON:url object:body headers:headers error:error];
    if (!response) return nil;
    NSString *pugs = response.cookies[@"__pugs"];
    if (pugs.length) {
        @synchronized (_lock) { _guestPugs = [@"__pugs=" stringByAppendingString:pugs]; }
    }
    NSDictionary *json = [self checked:response error:error];
    if (!json) return nil;
    id item = YJAt(YJNode(json, @"data"), 0);
    NSString *downloadURL = YJStr(item, @"download_url");
    if (downloadURL.length == 0) {
        if (error) *error = YXError(@"UC 未返回下载链接");
        return nil;
    }
    NSString *finalCookie;
    @synchronized (_lock) { finalCookie = isGuest ? _guestPugs : cookie; }
    YXDownloadLink *link = [YXDownloadLink new];
    link.fileName = file.name.length ? file.name : YJStr(item, @"file_name");
    link.url = downloadURL;
    long long size = YJLongLong(item, @"size");
    link.size = size > 0 ? size : file.size;
    link.headers = [self downloadHeaders:finalCookie guest:isGuest];
    return link;
}

+ (NSString *)fetchNickname:(NSString *)cookie error:(NSError **)error {
    YXResponse *response = [[YXHTTPClient shared] get:@"https://drive.uc.cn/account/info"
                                               headers:@{@"Cookie": cookie ?: @"", @"User-Agent": kUCWebUA}
                                                 error:nil];
    if (!response) return nil;
    id json = YJParseData(response.data);
    if (![json isKindOfClass:[NSDictionary class]] || !YJBool(json, @"success")) {
        if (error) *error = YXError(@"Cookie 无效或已过期，请重新登录 UC 网盘");
        return nil;
    }
    return YJStr(YJNode(json, @"data"), @"nickname");
}

@end

#pragma mark - 导出给注册表使用

id<YXShareResolver> YXMakeQuarkResolver(void) { return [YXQuarkResolver new]; }
id<YXShareResolver> YXMakeUCResolver(void) { return [YXUCResolver new]; }
NSString *YXQuarkFetchNickname(NSString *cookie, NSError **error) { return [YXQuarkResolver fetchNickname:cookie error:error]; }
NSString *YXUCFetchNickname(NSString *cookie, NSError **error) { return [YXUCResolver fetchNickname:cookie error:error]; }