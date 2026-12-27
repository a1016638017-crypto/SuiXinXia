//
//  YXModels.m
//  随心下 —— 平台定义 / 链接识别 / 数据模型
//

#import "YXModels.h"
#import "YXHTTP.h"
#import "YXUtil.h"

#pragma mark - 网盘平台

static NSArray<NSDictionary *> *YXSharePlatformTable(void) {
    static NSArray<NSDictionary *> *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // key, name, hex, loginURL, cookieDomain, requiredCookies, passwordLogin, loginUA(iPhone?), loginScript(xunlei), benefit, available
        table = @[
            @{@"key": @"quark", @"name": @"夸克网盘", @"tint": @0x3B6CF6,
              @"login": @"https://pan.quark.cn/?fr=pc&platform=pc", @"domain": @"quark.cn", @"cookies": @[@"__pus"],
              @"pwdLogin": @NO, @"iphoneUA": @NO, @"available": @YES,
              @"benefit": @"未登录可下载约 50MB 以内的文件；登录后免转存直接取链，不受大小限制"},
            @{@"key": @"uc", @"name": @"UC 网盘", @"tint": @0xF5821F,
              @"login": @"https://drive.uc.cn/", @"domain": @"uc.cn", @"cookies": @[@"__pus"],
              @"pwdLogin": @NO, @"iphoneUA": @NO, @"available": @YES,
              @"benefit": @"未登录可游客下载；登录后视频可取原画直链"},
            @{@"key": @"xunlei", @"name": @"迅雷网盘", @"tint": @0x2A8CF0,
              @"login": @"https://pan.xunlei.com/login", @"domain": @"xunlei.com", @"cookies": @[],
              @"pwdLogin": @NO, @"iphoneUA": @NO, @"available": @YES, @"xunleiScript": @YES,
              @"benefit": @"浏览分享无需登录；下载需网页登录（经临时转存取链，取完即删）"},
            @{@"key": @"baidu", @"name": @"百度网盘", @"tint": @0x2468F2,
              @"login": @"https://pan.baidu.com/", @"domain": @"baidu.com", @"cookies": @[@"BDUSS"],
              @"pwdLogin": @NO, @"iphoneUA": @NO, @"available": @YES,
              @"benefit": @"浏览公共分享无需登录；下载需登录（经临时转存取链，取完即删）"},
            @{@"key": @"c139", @"name": @"139 网盘", @"tint": @0x00A1E9,
              @"login": @"https://yun.139.com/m/#/login", @"domain": @"", @"cookies": @[@"Os_SSo_Sid", @"RMKEY"],
              @"pwdLogin": @NO, @"iphoneUA": @YES, @"available": @YES,
              @"benefit": @"浏览分享无需登录；下载需要登录 139 网盘（和彩云）"},
            @{@"key": @"pan123", @"name": @"123 云盘", @"tint": @0x597DFC,
              @"login": @"https://yun.123pan.cn/login", @"domain": @"123pan.cn", @"cookies": @[],
              @"pwdLogin": @NO, @"iphoneUA": @NO, @"available": @YES, @"pan123Script": @YES,
              @"benefit": @"浏览分享无需登录；下载可网页登录（支持手机号验证码）"},
            @{@"key": @"pan115", @"name": @"115 网盘", @"tint": @0x2777F8,
              @"login": @"https://115.com/", @"domain": @"115.com", @"cookies": @[@"UID"],
              @"pwdLogin": @NO, @"iphoneUA": @NO, @"available": @YES,
              @"benefit": @"浏览分享无需登录；下载需要登录 115 网盘"},
            @{@"key": @"guangya", @"name": @"光鸭云盘", @"tint": @0x7B61FF,
              @"login": @"", @"domain": @"", @"cookies": @[],
              @"pwdLogin": @NO, @"iphoneUA": @NO, @"available": @YES,
              @"benefit": @"公开分享无需登录即可解析下载"},
            @{@"key": @"ilanzou", @"name": @"蓝奏云优享", @"tint": @0x3A9BFF,
              @"login": @"", @"domain": @"", @"cookies": @[],
              @"pwdLogin": @NO, @"iphoneUA": @NO, @"available": @NO,
              @"benefit": @"蓝奏云优享暂无可用的分享解析接口"},
            @{@"key": @"lanzou", @"name": @"蓝奏云", @"tint": @0x1E88E5,
              @"login": @"", @"domain": @"", @"cookies": @[],
              @"pwdLogin": @NO, @"iphoneUA": @NO, @"available": @YES,
              @"benefit": @"蓝奏云分享无需登录即可解析下载"},
        ];
    });
    return table;
}

NSString *YXSharePlatformKey(YXSharePlatform platform) {
    NSArray *table = YXSharePlatformTable();
    if (platform < 0 || (NSUInteger)platform >= table.count) return @"quark";
    return table[(NSUInteger)platform][@"key"];
}

NSString *YXSharePlatformName(YXSharePlatform platform) {
    NSArray *table = YXSharePlatformTable();
    if (platform < 0 || (NSUInteger)platform >= table.count) return @"";
    return table[(NSUInteger)platform][@"name"];
}

static UIColor *YXColorFromHex(NSUInteger hex) {
    return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0 green:((hex >> 8) & 0xFF) / 255.0 blue:(hex & 0xFF) / 255.0 alpha:1.0];
}

UIColor *YXSharePlatformTint(YXSharePlatform platform) {
    NSArray *table = YXSharePlatformTable();
    if (platform < 0 || (NSUInteger)platform >= table.count) return [UIColor systemBlueColor];
    return YXColorFromHex([table[(NSUInteger)platform][@"tint"] unsignedIntegerValue]);
}

BOOL YXSharePlatformAvailable(YXSharePlatform platform) {
    NSArray *table = YXSharePlatformTable();
    if (platform < 0 || (NSUInteger)platform >= table.count) return NO;
    return [table[(NSUInteger)platform][@"available"] boolValue];
}

NSString * _Nullable YXSharePlatformLoginURL(YXSharePlatform platform) {
    NSArray *table = YXSharePlatformTable();
    if (platform < 0 || (NSUInteger)platform >= table.count) return nil;
    NSString *url = table[(NSUInteger)platform][@"login"];
    return url.length ? url : nil;
}

NSString *YXSharePlatformCookieDomain(YXSharePlatform platform) {
    NSArray *table = YXSharePlatformTable();
    if (platform < 0 || (NSUInteger)platform >= table.count) return @"";
    return table[(NSUInteger)platform][@"domain"];
}

NSArray<NSString *> *YXSharePlatformRequiredCookies(YXSharePlatform platform) {
    NSArray *table = YXSharePlatformTable();
    if (platform < 0 || (NSUInteger)platform >= table.count) return @[];
    return table[(NSUInteger)platform][@"cookies"];
}

BOOL YXSharePlatformUsesPasswordLogin(YXSharePlatform platform) {
    NSArray *table = YXSharePlatformTable();
    if (platform < 0 || (NSUInteger)platform >= table.count) return NO;
    return [table[(NSUInteger)platform][@"pwdLogin"] boolValue];
}

NSString *YXSharePlatformLoginUA(YXSharePlatform platform) {
    NSArray *table = YXSharePlatformTable();
    if (platform < 0 || (NSUInteger)platform >= table.count) return YXUserAgentChrome;
    return [table[(NSUInteger)platform][@"iphoneUA"] boolValue] ? YXUserAgentIPhone : YXUserAgentChrome;
}

/// 迅雷网页登录态在 localStorage 里，用这段脚本读出来（返回 encodeURIComponent 过的 JSON）
NSString *const YXXunleiReadScript =
    @"(function(){try{"
     "var prefix='credentials_Xqp0kJBXWhwaTpB6';"
     "var sub=localStorage.getItem('current_sub');"
     "var raw=sub?localStorage.getItem(prefix+'@'+sub):localStorage.getItem(prefix);"
     "if(!raw)return '';"
     "var data=JSON.parse(raw);"
     "if(!data||typeof data!=='object'||Array.isArray(data))return '';"
     "try{var c=JSON.parse(localStorage.getItem('captcha_Xqp0kJBXWhwaTpB6')||'{}');"
     "if(c&&c.token&&Date.parse(c.expires_at)>Date.now())data.captcha_token=c.token;}catch(e){}"
     "try{var all=document.cookie.split(';');"
     "for(var i=0;i<all.length;i++){var s=all[i].trim();if(s.indexOf('deviceid=')!==0)continue;"
     "var d=decodeURIComponent(s.slice(9));data.device_id=(d.indexOf('.')>-1&&d.length>32)?d.split('.')[1].slice(0,32):d;break;}}catch(e){}"
     "return encodeURIComponent(JSON.stringify(data));"
     "}catch(e){return ''}})()";

/// 123 云盘网页版登录态在 localStorage 的 authorToken（JSON 字符串）；返回原始 token 供 Bearer 校验
NSString *const YXPan123ReadScript =
    @"(function(){try{"
     "var raw=localStorage.getItem('authorToken');"
     "if(!raw)return '';"
     "if(raw.charAt(0)=='\"'){try{var parsed=JSON.parse(raw);if(typeof parsed==='string')return parsed;}catch(e){}}"
     "return raw;"
     "}catch(e){return ''}})()";

NSString * _Nullable YXSharePlatformLoginScript(YXSharePlatform platform) {
    NSArray *table = YXSharePlatformTable();
    if (platform < 0 || (NSUInteger)platform >= table.count) return nil;
    if ([table[(NSUInteger)platform][@"xunleiScript"] boolValue]) return YXXunleiReadScript;
    if ([table[(NSUInteger)platform][@"pan123Script"] boolValue]) return YXPan123ReadScript;
    return nil;
}

NSString *YXSharePlatformLoginBenefit(YXSharePlatform platform) {
    NSArray *table = YXSharePlatformTable();
    if (platform < 0 || (NSUInteger)platform >= table.count) return @"";
    return table[(NSUInteger)platform][@"benefit"];
}

YXSharePlatform YXSharePlatformFromKey(NSString *key) {
    NSArray *table = YXSharePlatformTable();
    for (NSUInteger i = 0; i < table.count; i++) {
        if ([table[i][@"key"] isEqualToString:key]) return (YXSharePlatform)i;
    }
    return YXSharePlatformQuark;
}

NSArray<NSNumber *> *YXSharePlatformAll(void) {
    NSMutableArray *result = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)YXSharePlatformTable().count; i++) [result addObject:@(i)];
    return result;
}

#pragma mark - 视频平台

static NSArray<NSDictionary *> *YXVideoPlatformTable(void) {
    static NSArray<NSDictionary *> *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // key, name, hex, loginURL, cookieDomain, requiredCookies, manualCookieOnly, benefit
        table = @[
            @{@"key": @"douyin", @"name": @"抖音", @"tint": @0x111111,
              @"domain": @"", @"cookies": @[], @"manual": @NO,
              @"benefit": @"无需登录，直接解析"},
            @{@"key": @"xhs", @"name": @"小红书", @"tint": @0xFF2442,
              @"login": @"https://www.xiaohongshu.com/login", @"domain": @"xiaohongshu.com", @"cookies": @[@"web_session"], @"manual": @NO,
              @"benefit": @"小红书网页端要求登录后才能查看笔记"},
            @{@"key": @"kuaishou", @"name": @"快手", @"tint": @0xFF5000,
              @"domain": @"", @"cookies": @[], @"manual": @NO,
              @"benefit": @"无需登录，直接解析"},
            @{@"key": @"weibo", @"name": @"微博", @"tint": @0xE6162D,
              @"domain": @"", @"cookies": @[], @"manual": @NO,
              @"benefit": @"无需登录，直接解析"},
            @{@"key": @"acfun", @"name": @"AcFun", @"tint": @0xFD4C5D,
              @"domain": @"", @"cookies": @[], @"manual": @NO,
              @"benefit": @"无需登录，直接解析"},
            @{@"key": @"bilibili", @"name": @"哔哩哔哩", @"tint": @0xFB7299,
              @"login": @"https://passport.bilibili.com/login", @"domain": @"bilibili.com", @"cookies": @[@"SESSDATA"], @"manual": @NO,
              @"benefit": @"登录后可解析 1080P 及以上清晰度（音视频分轨，下载后自动合并）"},
            @{@"key": @"pixiv", @"name": @"Pixiv", @"tint": @0x0096FA,
              @"domain": @"pixiv.net", @"cookies": @[@"PHPSESSID"], @"manual": @YES,
              @"benefit": @"粘贴浏览器 Cookie 后可解析全部作品"},
            @{@"key": @"ytdlp", @"name": @"yt-dlp 通用解析", @"tint": @0x0EA5A4,
              @"domain": @"", @"cookies": @[], @"manual": @NO,
              @"benefit": @"由自建的 yt-dlp 解析服务处理，支持 1000+ 网站与分辨率选择"},
        ];
    });
    return table;
}

NSString *YXVideoPlatformKey(YXVideoPlatform platform) {
    NSArray *table = YXVideoPlatformTable();
    if (platform < 0 || (NSUInteger)platform >= table.count) return @"ytdlp";
    return table[(NSUInteger)platform][@"key"];
}

NSString *YXVideoPlatformName(YXVideoPlatform platform) {
    NSArray *table = YXVideoPlatformTable();
    if (platform < 0 || (NSUInteger)platform >= table.count) return @"";
    return table[(NSUInteger)platform][@"name"];
}

UIColor *YXVideoPlatformTint(YXVideoPlatform platform) {
    NSArray *table = YXVideoPlatformTable();
    if (platform < 0 || (NSUInteger)platform >= table.count) return [UIColor systemBlueColor];
    return YXColorFromHex([table[(NSUInteger)platform][@"tint"] unsignedIntegerValue]);
}

NSString * _Nullable YXVideoPlatformLoginURL(YXVideoPlatform platform) {
    NSArray *table = YXVideoPlatformTable();
    if (platform < 0 || (NSUInteger)platform >= table.count) return nil;
    NSString *url = table[(NSUInteger)platform][@"login"];
    return url.length ? url : nil;
}

NSString *YXVideoPlatformCookieDomain(YXVideoPlatform platform) {
    NSArray *table = YXVideoPlatformTable();
    if (platform < 0 || (NSUInteger)platform >= table.count) return @"";
    return table[(NSUInteger)platform][@"domain"];
}

NSArray<NSString *> *YXVideoPlatformRequiredCookies(YXVideoPlatform platform) {
    NSArray *table = YXVideoPlatformTable();
    if (platform < 0 || (NSUInteger)platform >= table.count) return @[];
    return table[(NSUInteger)platform][@"cookies"];
}

BOOL YXVideoPlatformManualCookieOnly(YXVideoPlatform platform) {
    NSArray *table = YXVideoPlatformTable();
    if (platform < 0 || (NSUInteger)platform >= table.count) return NO;
    return [table[(NSUInteger)platform][@"manual"] boolValue];
}

BOOL YXVideoPlatformNeedsLogin(YXVideoPlatform platform) {
    return YXVideoPlatformLoginURL(platform) != nil || YXVideoPlatformManualCookieOnly(platform);
}

NSString *YXVideoPlatformLoginBenefit(YXVideoPlatform platform) {
    NSArray *table = YXVideoPlatformTable();
    if (platform < 0 || (NSUInteger)platform >= table.count) return @"";
    return table[(NSUInteger)platform][@"benefit"];
}

YXVideoPlatform YXVideoPlatformFromKey(NSString *key) {
    NSArray *table = YXVideoPlatformTable();
    for (NSUInteger i = 0; i < table.count; i++) {
        if ([table[i][@"key"] isEqualToString:key]) return (YXVideoPlatform)i;
    }
    return YXVideoPlatformYtdlp;
}

NSArray<NSNumber *> *YXVideoPlatformAll(void) {
    NSMutableArray *result = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)YXVideoPlatformTable().count; i++) [result addObject:@(i)];
    return result;
}

NSString *YXAccountStorageKey(BOOL isVideo, NSInteger platform) {
    if (isVideo) return [@"video." stringByAppendingString:YXVideoPlatformKey((YXVideoPlatform)platform)];
    return [@"drive." stringByAppendingString:YXSharePlatformKey((YXSharePlatform)platform)];
}

#pragma mark - 数据模型

@implementation YXParsedShare
@end

@implementation YXShareSession
@end

@implementation YXShareFile
+ (instancetype)fileWithId:(NSString *)fileId name:(NSString *)name size:(long long)size isDir:(BOOL)isDir {
    YXShareFile *f = [YXShareFile new];
    f.fileId = fileId ?: @"";
    f.name = name ?: @"";
    f.size = size;
    f.isDir = isDir;
    f.parentId = @"";
    f.token = @"";
    f.modified = @"";
    return f;
}
@end

@implementation YXDownloadLink
@end

@implementation YXVideoMedia
+ (instancetype)videoWithURL:(NSString *)url kind:(YXVideoMediaKind)kind fileName:(NSString *)fileName headers:(NSDictionary *)headers {
    YXVideoMedia *m = [YXVideoMedia new];
    m.url = url ?: @"";
    m.kind = kind;
    m.fileName = fileName ?: @"";
    m.size = -1;
    m.isHLS = NO;
    m.headers = headers ?: @{};
    m.quality = @"";
    m.audioURL = @"";
    m.audioHeaders = @{};
    m.motionURL = @"";
    return m;
}
@end

@implementation YXVideoResult
- (instancetype)init {
    self = [super init];
    if (self) { _medias = [NSMutableArray array]; }
    return self;
}
- (NSArray<YXVideoMedia *> *)videos {
    NSMutableArray *list = [NSMutableArray array];
    for (YXVideoMedia *m in self.medias) if (m.kind == YXVideoMediaKindVideo) [list addObject:m];
    return list;
}
- (NSArray<YXVideoMedia *> *)images {
    NSMutableArray *list = [NSMutableArray array];
    for (YXVideoMedia *m in self.medias) if (m.kind == YXVideoMediaKindImage) [list addObject:m];
    return list;
}
@end

@implementation YXDetectedLink
- (BOOL)isShortLink {
    return self.kind == YXDetectedKindVideo && [self.videoKind isEqualToString:@"short"];
}
- (NSString *)displayName {
    if (self.kind == YXDetectedKindShare) return YXSharePlatformName(self.share.platform);
    if (self.kind == YXDetectedKindVideo) return YXVideoPlatformName(self.videoPlatform);
    if (self.kind == YXDetectedKindYtdlp) return @"yt-dlp 通用解析";
    return @"";
}
- (UIColor *)tint {
    if (self.kind == YXDetectedKindShare) return YXSharePlatformTint(self.share.platform);
    if (self.kind == YXDetectedKindVideo) return YXVideoPlatformTint(self.videoPlatform);
    return [UIColor systemBlueColor];
}
@end

#pragma mark - 链接识别

static NSString *const kYXShareTrailing = @"。，,；;)]}\"'";
static NSString *const kYXVideoTrailing = @"。，,；;)]}\"'、！？…";

static NSString *const kYXPwdInURL = @"[?&]pwd=([A-Za-z0-9]+)";
static NSString *const kYXPwdIn115URL = @"[?&]password=([A-Za-z0-9]+)";
static NSString *const kYXPwdInLanzouURL = @"[?&](?:pwd|pass|passcode|password)=([A-Za-z0-9]+)";
static NSString *const kYXPwdInText = @"(?:提取码|访问码|密码)[：:]\\s*([A-Za-z0-9]{4,8})";

@implementation YXLinkDetector

+ (NSString *)firstURLInText:(NSString *)text trailing:(NSString *)trailing {
    NSString *trimmed = YXTrim(text);
    NSString *raw = YXRegexFirstOpt(@"https?://[^\\s]+", trimmed, 0, 0);
    if (raw.length == 0) return nil;
    return YXTrimTrailing(raw, trailing);
}

+ (YXParsedShare *)parseShare:(NSString *)text {
    NSString *url = [self firstURLInText:text trailing:kYXShareTrailing];
    if (url.length == 0) return nil;

    typedef struct { YXSharePlatform platform; __unsafe_unretained NSString *pattern; __unsafe_unretained NSString *pwdPattern; BOOL dropFirst; } YXShareRule;
    static YXShareRule rules[] = {
        {YXSharePlatformQuark,   @"pan\\.quark\\.cn/s/([A-Za-z0-9]+)", kYXPwdInURL, NO},
        {YXSharePlatformUC,      @"drive\\.uc\\.cn/s/([A-Za-z0-9]+)", kYXPwdInURL, NO},
        {YXSharePlatformXunlei,  @"pan\\.xunlei\\.com/s/([A-Za-z0-9_-]+)", kYXPwdInURL, NO},
        {YXSharePlatformBaidu,   @"pan\\.baidu\\.com/s/(1[A-Za-z0-9_-]+)", kYXPwdInURL, YES},
        {YXSharePlatformC139,    @"yun\\.139\\.com/shareweb/.*?/w/i/([A-Za-z0-9_-]+)", kYXPwdInURL, NO},
        {YXSharePlatformPan123,  @"123(?:865|pan)\\.(?:com|cn)/s/([A-Za-z0-9]+-[A-Za-z0-9]+)", kYXPwdInURL, NO},
        {YXSharePlatformPan123,  @"share\\.123pan\\.cn/123pan/([A-Za-z0-9-]+)", kYXPwdInURL, NO},
        {YXSharePlatformPan123,  @"api/srr\\?sk=([A-Za-z0-9-]+)", kYXPwdInURL, NO},
        {YXSharePlatformPan115,  @"115(?:cdn|rc)?\\.com/s/(sw[A-Za-z0-9]+)", kYXPwdIn115URL, NO},
        {YXSharePlatformGuangya, @"guangyapan\\.com/s/([A-Za-z0-9_-]+)", kYXPwdInURL, NO},
        {YXSharePlatformIlanzou, @"(?:^|[/.])ilanzou\\.(?:com|net|org|cn)/s/([A-Za-z0-9_-]+)", kYXPwdInLanzouURL, NO},
        {YXSharePlatformLanzou,  @"(?:^|[/.])(?:lanzou[a-z0-9-]*|lan[zs]o[ux]|lanzn)\\.(?:com|net|org|cn)/([A-Za-z0-9]+)", kYXPwdInLanzouURL, NO},
    };
    NSUInteger ruleCount = sizeof(rules) / sizeof(rules[0]);
    for (NSUInteger i = 0; i < ruleCount; i++) {
        NSString *shareId = YXRegexFirst(rules[i].pattern, url);
        if (shareId.length == 0) {
            // 115 口令形式 https://115.com/sws8lxs36jf-n307/（code-提取码）
            if (rules[i].platform == YXSharePlatformPan115) {
                NSArray<NSString *> *g = YXRegexGroups(@"115(?:cdn|rc)?\\.com/(sw[A-Za-z0-9]{8,})-([A-Za-z0-9]{4,8})", url);
                if (g && g.count >= 3) {
                    YXParsedShare *share = [YXParsedShare new];
                    share.platform = YXSharePlatformPan115;
                    share.shareId = g[1];
                    share.pwd = g[2];
                    share.url = url;
                    return share;
                }
            }
            continue;
        }
        if (rules[i].dropFirst && shareId.length > 0) shareId = [shareId substringFromIndex:1];
        NSString *pwd = YXRegexFirst(rules[i].pwdPattern, url);
        if (pwd.length == 0) pwd = YXRegexFirst(kYXPwdInText, text);
        YXParsedShare *share = [YXParsedShare new];
        share.platform = rules[i].platform;
        share.shareId = shareId;
        share.pwd = pwd ?: @"";
        share.url = url;
        return share;
    }
    return nil;
}

+ (YXDetectedLink *)parseVideoFromURLString:(NSString *)url {
    typedef struct { YXVideoPlatform platform; __unsafe_unretained NSString *kind; __unsafe_unretained NSString *pattern; } YXVideoRule;
    static YXVideoRule rules[] = {
        // 抖音
        {YXVideoPlatformDouyin, @"short", @"v\\.douyin\\.com/[A-Za-z0-9_\\-]+"},
        {YXVideoPlatformDouyin, @"short", @"jx\\.douyin\\.com/[A-Za-z0-9_\\-]+"},
        {YXVideoPlatformDouyin, @"video", @"(?:www\\.)?douyin\\.com/(video|note)/(\\d{10,})"},
        {YXVideoPlatformDouyin, @"video", @"douyin\\.com/[^\\s]*[?&]modal_id=(\\d{10,})"},
        {YXVideoPlatformDouyin, @"video", @"iesdouyin\\.com/share/(?:slides|video|note)/(\\d{10,})"},
        {YXVideoPlatformDouyin, @"video", @"m\\.douyin\\.com/share/(?:slides|video|note)/(\\d{10,})"},
        {YXVideoPlatformDouyin, @"video", @"jingxuan\\.douyin\\.com/m/(?:slides|video|note)/(\\d{10,})"},
        // 小红书
        {YXVideoPlatformXhs, @"short", @"xhslink\\.(?:com|cn)/[A-Za-z0-9._?%&+=/#@\\-]+"},
        {YXVideoPlatformXhs, @"note", @"xiaohongshu\\.com/(?:explore|discovery/item|discovery)/([0-9a-zA-Z]{10,})"},
        // 快手
        {YXVideoPlatformKuaishou, @"short", @"v\\.kuaishou\\.com/[A-Za-z\\d._?%&+\\-=/#]+"},
        {YXVideoPlatformKuaishou, @"photo", @"(?:www\\.)?kuaishou\\.com/(?:short-video|fw/photo|fw/long-video)/([A-Za-z\\d]+)"},
        {YXVideoPlatformKuaishou, @"photo", @"(?:www\\.)?kuaishou\\.com/f/([A-Za-z\\d]+)"},
        {YXVideoPlatformKuaishou, @"photo", @"(?:v\\.m\\.)?chenzhongtech\\.com/fw/(?:photo|long-video)/([A-Za-z\\d]+)"},
        // 微博
        {YXVideoPlatformWeibo, @"tv", @"weibo\\.com/tv/show/\\d{4}:\\d+\\?mid=(\\d+)"},
        {YXVideoPlatformWeibo, @"fid", @"video\\.weibo\\.com/show\\?fid=(\\d+:\\d+)"},
        {YXVideoPlatformWeibo, @"status", @"weibo\\.cn/(?:status|statuses|detail)/([0-9a-zA-Z]+)"},
        {YXVideoPlatformWeibo, @"status", @"weibo\\.com/\\d+/([0-9a-zA-Z]{6,})"},
        // AcFun
        {YXVideoPlatformAcfun, @"ac", @"acfun\\.cn/.*(?:ac=|/ac)(\\d+)"},
        // 哔哩哔哩
        {YXVideoPlatformBilibili, @"short", @"b23\\.tv/[A-Za-z\\d]+"},
        {YXVideoPlatformBilibili, @"short", @"bili2233\\.cn/[A-Za-z\\d]+"},
        {YXVideoPlatformBilibili, @"video", @"bilibili\\.com/video/(BV[0-9a-zA-Z]{10}|av\\d+)"},
        // Pixiv
        {YXVideoPlatformPixiv, @"artwork", @"pixiv\\.net/(?:[a-z]{2}/)?artworks/(\\d+)"},
        {YXVideoPlatformPixiv, @"artwork", @"pixiv\\.net/member_illust\\.php\\?[^\\s]*illust_id=(\\d+)"},
    };
    NSUInteger ruleCount = sizeof(rules) / sizeof(rules[0]);
    for (NSUInteger i = 0; i < ruleCount; i++) {
        NSArray<NSString *> *groups = YXRegexGroups(rules[i].pattern, url);
        if (!groups) continue;
        BOOL isShort = [rules[i].kind isEqualToString:@"short"];
        NSString *identifier = @"";
        for (NSInteger k = (NSInteger)groups.count - 1; k >= 1; k--) {
            if (groups[(NSUInteger)k].length > 0) { identifier = groups[(NSUInteger)k]; break; }
        }
        YXDetectedLink *link = [YXDetectedLink new];
        link.kind = YXDetectedKindVideo;
        link.videoPlatform = rules[i].platform;
        link.videoKind = rules[i].kind;
        link.videoId = isShort ? @"" : identifier;
        link.url = [url hasPrefix:@"http"] ? url : [@"https://" stringByAppendingString:url];
        return link;
    }
    return nil;
}

+ (YXDetectedLink *)parseVideo:(NSString *)text {
    NSString *url = [self firstURLInText:text trailing:kYXVideoTrailing];
    if (url.length == 0) return nil;
    return [self parseVideoFromURLString:url];
}

+ (YXDetectedLink *)detect:(NSString *)text {
    YXDetectedLink *video = [self parseVideo:text];
    if (video) return video;
    YXParsedShare *share = [self parseShare:text];
    if (share) {
        YXDetectedLink *link = [YXDetectedLink new];
        link.kind = YXDetectedKindShare;
        link.share = share;
        link.url = share.url;
        return link;
    }
    NSString *url = [self firstURLInText:text trailing:kYXVideoTrailing];
    if (url.length) {
        NSURLComponents *components = [NSURLComponents componentsWithString:url];
        NSString *host = components.host ?: @"";
        if ([host containsString:@"."]) {
            YXDetectedLink *link = [YXDetectedLink new];
            link.kind = YXDetectedKindYtdlp;
            link.videoPlatform = YXVideoPlatformYtdlp;
            link.url = url;
            return link;
        }
    }
    return nil;
}

@end