//
//  YXVideoParsers.m
//  随心下 —— 视频解析公共工具、分发入口、Cookie 校验，以及快手 / AcFun / 微博解析器
//  纯 ObjC 移植自云析 iOS（VideoHTTP.swift / SimpleParsers.swift）
//

#import "YXVideoParsers.h"
#import "YXVideoInternal.h"
#import "YXUtil.h"
#import "YXHTTP.h"

#pragma mark - 公共 HTTP 工具

static NSError *VErr(YXVideoErrorKind kind, NSString *detail) {
    return YXVideoError(kind, detail);
}

YXResponse * _Nullable VRequest(NSString *url, NSString *method, NSDictionary<NSString *, NSString *> * _Nullable headers, NSData * _Nullable body, BOOL followRedirects, NSError * _Nullable * _Nullable error) {
    YXResponse *r = [[YXHTTPClient shared] send:url method:method ?: @"GET" headers:headers body:body followRedirects:followRedirects timeout:25 error:nil];
    if (!r) {
        if (error) *error = VErr(YXVideoErrorKindNetwork, [NSString stringWithFormat:@"请求失败：%@", url]);
    }
    return r;
}

BOOL VRequireSuccess(YXResponse *response, NSString *what, NSError * _Nullable * _Nullable error) {
    if (response.isSuccess) return YES;
    NSInteger status = response.status;
    if (status == 403 || status == 418 || status == 429) {
        if (error) *error = VErr(YXVideoErrorKindBlocked, [NSString stringWithFormat:@"%@ 被风控拦截（HTTP %ld）", what, (long)status]);
    } else if (status == 404 || status == 410) {
        if (error) *error = VErr(YXVideoErrorKindNotFound, [NSString stringWithFormat:@"%@ 不存在（HTTP %ld）", what, (long)status]);
    } else {
        if (error) *error = VErr(YXVideoErrorKindUnknown, [NSString stringWithFormat:@"%@ 请求失败（HTTP %ld）", what, (long)status]);
    }
    return NO;
}

NSString * _Nullable VGetText(NSString *url, NSDictionary<NSString *, NSString *> * _Nullable headers, NSString *what, NSError * _Nullable * _Nullable error) {
    YXResponse *r = VRequest(url, @"GET", headers, nil, YES, error);
    if (!r) return nil;
    if (!VRequireSuccess(r, what, error)) return nil;
    return r.text ?: @"";
}

id _Nullable VGetJSON(NSString *url, NSDictionary<NSString *, NSString *> * _Nullable headers, NSString *what, NSError * _Nullable * _Nullable error) {
    YXResponse *r = VRequest(url, @"GET", headers, nil, YES, error);
    if (!r) return nil;
    if (!VRequireSuccess(r, what, error)) return nil;
    id json = YJParseData(r.data);
    if (!json) {
        if (error) *error = VErr(YXVideoErrorKindUnknown, [NSString stringWithFormat:@"%@ 返回的不是合法 JSON", what]);
        return nil;
    }
    return json;
}

NSString * _Nullable VPostForm(NSString *url, NSArray<NSArray<NSString *> *> *form, NSDictionary<NSString *, NSString *> * _Nullable headers, NSString *what, NSError * _Nullable * _Nullable error) {
    NSMutableDictionary *merged = [NSMutableDictionary dictionaryWithDictionary:headers ?: @{}];
    merged[@"Content-Type"] = @"application/x-www-form-urlencoded; charset=UTF-8";
    YXResponse *r = VRequest(url, @"POST", merged, [YXHTTPClient formEncode:form], YES, error);
    if (!r) return nil;
    if (!VRequireSuccess(r, what, error)) return nil;
    return r.text ?: @"";
}

NSString * _Nullable VExpandRedirect(NSString *url, NSDictionary<NSString *, NSString *> * _Nullable headers) {
    YXResponse *r = [[YXHTTPClient shared] send:url method:@"GET" headers:headers body:nil followRedirects:NO timeout:20 error:nil];
    if (!r) return nil;
    if (r.status >= 300 && r.status < 400) {
        NSString *location = [r header:@"Location"];
        if (location.length == 0) return nil;
        if ([location hasPrefix:@"http"]) return location;
        NSURL *base = [NSURL URLWithString:url];
        if (base) {
            NSURL *resolved = [NSURL URLWithString:location relativeToURL:base];
            if (resolved.absoluteString.length) return resolved.absoluteString;
        }
        return location;
    }
    NSString *final = r.finalURL.absoluteString;
    if (final.length && ![final isEqualToString:url]) return final;
    return nil;
}

NSString * _Nullable VExtractInlineJSON(NSString *html, NSString *key) {
    NSString *pattern = [NSString stringWithFormat:@"%@\\s*=\\s*(.*?)%@", YXRegexEscape(key), YXRegexEscape(@"</script>")];
    NSString *value = YXRegexFirstOpt(pattern, html ?: @"", 1, NSRegularExpressionDotMatchesLineSeparators);
    if (!value) return nil;
    return YXTrim(YXTrimTrailing(YXTrim(value), @";"));
}

#pragma mark - 解析分发

static YXDetectedLink *VExpandShortLink(YXDetectedLink *link) {
    YXDetectedLink *current = link;
    NSString *ua = (link.videoPlatform == YXVideoPlatformDouyin || link.videoPlatform == YXVideoPlatformKuaishou) ? YXUserAgentIPhone : YXUserAgentChrome;
    for (int i = 0; i < 5; i++) {
        NSString *next = VExpandRedirect(current.url, @{@"User-Agent": ua});
        if (next.length == 0) return current;
        YXDetectedLink *again = [YXLinkDetector parseVideoFromURLString:next];
        if (!again) {
            YXDetectedLink *d = [YXDetectedLink new];
            d.kind = current.kind;
            d.videoPlatform = current.videoPlatform;
            d.videoKind = current.videoKind;
            d.videoId = current.videoId;
            d.url = next;
            return d;
        }
        if (!again.isShortLink) return again;
        current = again;
    }
    return current;
}

YXVideoResult * _Nullable YXParseVideo(YXDetectedLink *link, NSString *cookie, NSError * _Nullable * _Nullable error) {
    if (!link) {
        if (error) *error = VErr(YXVideoErrorKindUnknown, @"无效的视频链接");
        return nil;
    }
    NSString *ck = cookie ?: @"";
    YXDetectedLink *resolved = link.isShortLink ? VExpandShortLink(link) : link;
    YXVideoResult *result = nil;
    switch (resolved.videoPlatform) {
        case YXVideoPlatformDouyin:   result = YXParseDouyin(resolved, ck, error); break;
        case YXVideoPlatformKuaishou: result = YXParseKuaishou(resolved, ck, error); break;
        case YXVideoPlatformWeibo:    result = YXParseWeibo(resolved, ck, error); break;
        case YXVideoPlatformAcfun:    result = YXParseAcFun(resolved, ck, error); break;
        case YXVideoPlatformBilibili: result = YXParseBilibili(resolved, ck, error); break;
        case YXVideoPlatformXhs:      result = YXParseXhs(resolved, ck, error); break;
        case YXVideoPlatformPixiv:    result = YXParsePixiv(resolved, ck, error); break;
        default:
            if (error) *error = VErr(YXVideoErrorKindUnsupported, [NSString stringWithFormat:@"暂未支持解析%@，敬请期待", YXVideoPlatformName(resolved.videoPlatform)]);
            return nil;
    }
    if (!result) return nil;
    for (YXVideoMedia *media in result.medias) {
        media.url = YXSecureURL(media.url);
        if (media.audioURL.length) media.audioURL = YXSecureURL(media.audioURL);
        if (media.motionURL.length) media.motionURL = YXSecureURL(media.motionURL);
    }
    result.cover = YXSecureURL(result.cover);
    result.avatar = YXSecureURL(result.avatar);
    return result;
}

#pragma mark - 快手

YXVideoResult * _Nullable YXParseKuaishou(YXDetectedLink *link, NSString *cookie, NSError * _Nullable * _Nullable error) {
    NSMutableDictionary *headers = [NSMutableDictionary dictionaryWithDictionary:@{@"User-Agent": YXUserAgentIPhone, @"Referer": @"https://v.kuaishou.com/"}];
    if (cookie.length) headers[@"Cookie"] = cookie;

    NSString *pageURL = link.url ?: @"";
    NSString *expanded = VExpandRedirect(pageURL, headers);
    if (expanded.length) pageURL = expanded;
    pageURL = [pageURL stringByReplacingOccurrencesOfString:@"/fw/long-video/" withString:@"/fw/photo/"];

    NSString *html = VGetText(pageURL, headers, @"快手作品页", error);
    if (!html) return nil;
    NSString *raw = VExtractInlineJSON(html, @"window.INIT_STATE");
    id state = raw.length ? YJParseText(raw) : nil;
    if (![state isKindOfClass:[NSDictionary class]]) {
        if (error) *error = VErr(YXVideoErrorKindUnknown, @"快手页面里没有 window.INIT_STATE（作品可能已删除或页面改版）");
        return nil;
    }
    NSDictionary *photo = nil;
    for (id key in (NSDictionary *)state) {
        id cand = YJNode(YJNode(state, key), @"photo");
        if ([cand isKindOfClass:[NSDictionary class]]) { photo = cand; break; }
    }
    if (!photo) {
        if (error) *error = VErr(YXVideoErrorKindUnknown, @"快手页面里没有作品数据");
        return nil;
    }
    NSString *title = YJStr(photo, @"caption");
    NSString *fallback = link.videoId.length ? link.videoId : [NSString stringWithFormat:@"%lld", (long long)[NSDate date].timeIntervalSince1970];
    NSString *base = YXFileBase(title, [@"kuaishou_" stringByAppendingString:fallback]);
    NSMutableArray<YXVideoMedia *> *medias = [NSMutableArray array];
    for (id mv in YJArr(photo, @"mainMvUrls")) {
        NSString *u = YJStr(mv, @"url");
        if (u.length) {
            YXVideoMedia *m = [YXVideoMedia videoWithURL:u kind:YXVideoMediaKindVideo fileName:[base stringByAppendingString:@".mp4"] headers:headers];
            [medias addObject:m];
            break;
        }
    }
    id atlas = YJNode(YJNode(photo, @"ext_params"), @"atlas");
    NSString *cdn = YJStr(YJAt(YJArr(atlas, @"cdnList"), 0), @"cdn");
    if (cdn.length) {
        NSInteger index = 0;
        for (id route in YJArr(atlas, @"list")) {
            NSString *r = YJStringValue(route);
            if (!r.length) continue;
            index += 1;
            NSString *u = [NSString stringWithFormat:@"https://%@/%@", cdn, r];
            YXVideoMedia *m = [YXVideoMedia videoWithURL:u kind:YXVideoMediaKindImage
                                               fileName:[NSString stringWithFormat:@"%@_%ld.jpg", base, (long)index]
                                                headers:headers];
            [medias addObject:m];
        }
    }
    NSString *cover = @"";
    for (id c in YJArr(photo, @"coverUrls")) {
        NSString *u = YJStr(c, @"url");
        if (u.length) { cover = u; break; }
    }
    YXVideoResult *result = [YXVideoResult new];
    result.platform = YXVideoPlatformKuaishou;
    result.title = title;
    result.author = YXTrim([YJStr(photo, @"userName") stringByReplacingOccurrencesOfString:@"\u3164" withString:@""]);
    result.avatar = YJStr(photo, @"headUrl");
    result.cover = cover;
    result.timestamp = YJLongLong(photo, @"timestamp") / 1000;
    result.url = link.url;
    result.medias = medias;
    return result;
}

#pragma mark - AcFun

YXVideoResult * _Nullable YXParseAcFun(YXDetectedLink *link, NSString *cookie, NSError * _Nullable * _Nullable error) {
    NSMutableDictionary *headers = [NSMutableDictionary dictionaryWithDictionary:@{@"User-Agent": YXUserAgentChrome, @"Referer": @"https://www.acfun.cn/"}];
    if (cookie.length) headers[@"Cookie"] = cookie;
    NSString *pageURL = [NSString stringWithFormat:@"https://www.acfun.cn/v/ac%@?quickViewId=videoInfo_new&ajaxpipe=1", link.videoId ?: @""];
    NSString *html = VGetText(pageURL, headers, @"AcFun 视频", error);
    if (!html) return nil;
    NSString *raw = VExtractInlineJSON(html, @"window.videoInfo");
    if (!raw) {
        if (error) *error = VErr(YXVideoErrorKindNotFound, @"AcFun 视频信息解析失败（页面里没有 videoInfo，可能已删除）");
        return nil;
    }
    // 内嵌 JSON 被转义了一层，按安卓版同样的方式手工还原
    NSString *text = [[[raw stringByReplacingOccurrencesOfString:@"\\\\\"" withString:@"\\\""]
                            stringByReplacingOccurrencesOfString:@"\\\"" withString:@"\""]
                            stringByReplacingOccurrencesOfString:@"\\/" withString:@"/"];
    id info = YJParseText(text);
    if (![info isKindOfClass:[NSDictionary class]]) {
        if (error) *error = VErr(YXVideoErrorKindUnknown, @"AcFun 视频信息解析失败");
        return nil;
    }
    id current = YJNode(info, @"currentVideoInfo");
    id play = YJNode(current, @"ksPlayJson");
    if (![play isKindOfClass:[NSDictionary class]]) play = YJParseText(YJStringValue(play));
    NSArray *reps = YJArr(YJAt(YJArr(play, @"adaptationSet"), 0), @"representation");
    NSMutableArray<NSString *> *urls = [NSMutableArray array];
    for (id rep in reps) {
        NSString *u = YJStr(rep, @"url");
        if (u.length) [urls addObject:u];
    }
    NSString *m3u8 = urls.count > 3 ? urls[3] : urls.firstObject;
    if (!m3u8) {
        if (error) *error = VErr(YXVideoErrorKindUnknown, @"AcFun 未取到视频流地址");
        return nil;
    }
    NSString *title = YJStr(info, @"title");
    NSString *base = YXFileBase(title, [@"AcFun_" stringByAppendingString:link.videoId ?: @""]);
    YXVideoMedia *media = [YXVideoMedia videoWithURL:m3u8 kind:YXVideoMediaKindVideo fileName:[base stringByAppendingString:@".ts"] headers:headers];
    media.isHLS = YES;
    media.quality = @"HLS";
    YXVideoResult *result = [YXVideoResult new];
    result.platform = YXVideoPlatformAcfun;
    result.title = title;
    result.author = YJStr(YJNode(info, @"user"), @"name");
    result.cover = YJStr(info, @"coverUrl");
    result.text = YJStr(info, @"description");
    result.url = link.url;
    result.medias = [NSMutableArray arrayWithObject:media];
    return result;
}

#pragma mark - 微博

static NSString *WeiboBase62(long long number) {
    static NSString *const alphabet = @"0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ";
    if (number == 0) return @"0";
    long long value = number;
    NSMutableString *result = [NSMutableString string];
    while (value > 0) {
        unichar c = [alphabet characterAtIndex:(NSUInteger)(value % 62)];
        [result insertString:[NSString stringWithCharacters:&c length:1] atIndex:0];
        value /= 62;
    }
    return result;
}

/// 微博 mid（纯数字）→ 62 进制 id：倒序每 7 位一段分别编码
static NSString *WeiboMid2Id(NSString *mid) {
    NSMutableString *reversed = [NSMutableString string];
    for (NSInteger i = (NSInteger)mid.length - 1; i >= 0; i--) [reversed appendFormat:@"%C", [mid characterAtIndex:(NSUInteger)i]];
    if (reversed.length == 0) return @"";
    NSInteger count = (NSInteger)reversed.length;
    NSInteger size = (count + 6) / 7;
    NSMutableArray<NSString *> *chunks = [NSMutableArray array];
    for (NSInteger i = 0; i < size; i++) {
        NSInteger end = MIN((i + 1) * 7, count);
        NSString *slice = [reversed substringWithRange:NSMakeRange((NSUInteger)(i * 7), (NSUInteger)(end - i * 7))];
        NSMutableString *piece = [NSMutableString string];
        for (NSInteger k = (NSInteger)slice.length - 1; k >= 0; k--) [piece appendFormat:@"%C", [slice characterAtIndex:(NSUInteger)k]];
        long long value = [piece longLongValue];
        NSString *encoded = WeiboBase62(value);
        if (i < size - 1 && encoded.length < 4) {
            encoded = [[@"0000" substringToIndex:4 - encoded.length] stringByAppendingString:encoded];
        }
        [chunks addObject:encoded];
    }
    NSMutableString *out = [NSMutableString string];
    for (NSString *c in chunks.reverseObjectEnumerator) [out appendString:c];
    return out;
}

static long long WeiboParseTime(NSString *text) {
    if (text.length == 0) return 0;
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.dateFormat = @"EEE MMM dd HH:mm:ss Z yyyy";
    NSDate *date = [formatter dateFromString:text];
    return date ? (long long)date.timeIntervalSince1970 : 0;
}

static NSDictionary<NSString *, NSString *> *WeiboMediaHeaders(NSString *cookie) {
    NSMutableDictionary *h = [NSMutableDictionary dictionaryWithDictionary:@{@"User-Agent": YXUserAgentChrome, @"Referer": @"https://weibo.com/"}];
    if (cookie.length) h[@"Cookie"] = cookie;
    return h;
}

static YXVideoResult *WeiboBuild(YXDetectedLink *link, id data, NSString *cookie, BOOL allowRetweet) {
    NSDictionary *headers = WeiboMediaHeaders(cookie);
    id pageInfo = YJNode(data, @"page_info");
    NSString *title = YJStr(pageInfo, @"title");
    NSString *base = YXFileBase(title, [@"微博_" stringByAppendingString:link.videoId ?: @""]);
    NSMutableArray<YXVideoMedia *> *medias = [NSMutableArray array];

    id urls = YJNode(pageInfo, @"urls");
    NSString *video = nil;
    for (NSString *key in @[@"mp4_720p_mp4", @"mp4_hd_mp4", @"mp4_ld_mp4"]) {
        NSString *u = YJStr(urls, key);
        if (u.length) { video = u; break; }
    }
    if (video) {
        [medias addObject:[YXVideoMedia videoWithURL:YXSecureURL(video) kind:YXVideoMediaKindVideo fileName:[base stringByAppendingString:@".mp4"] headers:headers]];
    }
    NSInteger imageIndex = 0;
    for (id pic in YJArr(data, @"pics")) {
        NSString *u = YJStr(YJNode(pic, @"large"), @"url");
        if (!u.length) continue;
        imageIndex += 1;
        NSString *motion = YJStr(pic, @"videoSrc");
        YXVideoMedia *m = [YXVideoMedia videoWithURL:u kind:YXVideoMediaKindImage
                                           fileName:[NSString stringWithFormat:@"%@_%ld.jpg", base, (long)imageIndex]
                                            headers:headers];
        m.quality = motion.length ? @"动图" : @"原图";
        m.motionURL = motion;
        [medias addObject:m];
    }
    if (medias.count == 0 && allowRetweet) {
        id retweeted = YJNode(data, @"retweeted_status");
        if ([retweeted isKindOfClass:[NSDictionary class]]) return WeiboBuild(link, retweeted, cookie, NO);
    }
    id user = YJNode(data, @"user");
    NSString *bid = YJStr(data, @"bid");
    long long uid = YJLongLong(user, @"id");
    YXVideoResult *result = [YXVideoResult new];
    result.platform = YXVideoPlatformWeibo;
    result.title = title;
    result.author = YJStr(user, @"screen_name");
    result.avatar = YJStr(user, @"profile_image_url");
    result.cover = YJStr(YJNode(pageInfo, @"page_pic"), @"url");
    result.text = YXCleanHTML(YJStr(data, @"text"));
    result.timestamp = WeiboParseTime(YJStr(data, @"created_at"));
    result.url = (uid > 0 && bid.length) ? [NSString stringWithFormat:@"https://weibo.com/%lld/%@", uid, bid] : link.url;
    result.medias = medias;
    return result;
}

static YXVideoResult *WeiboParseStatus(YXDetectedLink *link, NSString *identifier, NSString *cookie, NSError **error) {
    NSMutableDictionary *headers = [NSMutableDictionary dictionaryWithDictionary:@{
        @"accept": @"application/json, text/plain, */*",
        @"referer": [NSString stringWithFormat:@"https://m.weibo.cn/detail/%@", identifier],
        @"origin": @"https://m.weibo.cn",
        @"x-requested-with": @"XMLHttpRequest",
        @"mweibo-pwa": @"1",
        @"User-Agent": YXUserAgentChrome,
    }];
    if (cookie.length) headers[@"Cookie"] = cookie;
    long long ts = (long long)([NSDate date].timeIntervalSince1970 * 1000);
    NSString *url = [NSString stringWithFormat:@"https://m.weibo.cn/statuses/show?id=%@&_=%lld", identifier, ts];
    YXResponse *response = VRequest(url, @"GET", headers, nil, NO, error);
    if (!response) return nil;
    switch (response.status) {
        case 200: break;
        case 403: case 418: case 429:
            if (error) *error = VErr(YXVideoErrorKindBlocked, @"微博被风控拦截");
            return nil;
        case 404: case 410:
            if (error) *error = VErr(YXVideoErrorKindNotFound, @"微博内容不存在或已删除");
            return nil;
        default:
            if (error) *error = VErr(YXVideoErrorKindUnknown, [NSString stringWithFormat:@"微博数据获取失败（HTTP %ld）", (long)response.status]);
            return nil;
    }
    NSString *contentType = [response header:@"content-type"] ?: @"";
    if (![contentType containsString:@"application/json"]) {
        if (error) *error = VErr(YXVideoErrorKindBlocked, @"微博接口返回的不是 JSON，多半被风控拦截");
        return nil;
    }
    id json = YJParseData(response.data);
    id data = YJNode(json, @"data");
    if (![json isKindOfClass:[NSDictionary class]] || ![data isKindOfClass:[NSDictionary class]]) {
        if (error) *error = VErr(YXVideoErrorKindNotFound, @"微博内容不存在或已删除");
        return nil;
    }
    return WeiboBuild(link, data, cookie, YES);
}

static YXVideoResult *WeiboParseFid(YXDetectedLink *link, NSString *cookie, NSError **error) {
    NSMutableDictionary *headers = [NSMutableDictionary dictionaryWithDictionary:@{@"Referer": [NSString stringWithFormat:@"https://h5.video.weibo.com/show/%@", link.videoId], @"User-Agent": YXUserAgentChrome}];
    if (cookie.length) headers[@"Cookie"] = cookie;
    NSString *url = [NSString stringWithFormat:@"https://h5.video.weibo.com/api/component?page=/show/%@", link.videoId];
    NSString *payload = [NSString stringWithFormat:@"{\"Component_Play_Playinfo\":{\"oid\":\"%@\"}}", link.videoId];
    NSString *text = VPostForm(url, @[@[@"data", payload]], headers, @"微博视频", error);
    if (!text) return nil;
    id json = YJParseText(text);
    id data = YJNode(YJNode(json, @"data"), @"Component_Play_Playinfo");
    if (![data isKindOfClass:[NSDictionary class]]) {
        if (error) *error = VErr(YXVideoErrorKindNotFound, @"微博视频数据为空（作品可能已删除）");
        return nil;
    }
    NSString *title = YJStr(data, @"title");
    id urls = YJNode(data, @"urls");
    NSString *video = @"";
    if ([urls isKindOfClass:[NSDictionary class]]) {
        NSArray<NSString *> *keys = [((NSDictionary *)urls).allKeys sortedArrayUsingSelector:@selector(compare:)];
        if (keys.count) video = YXSecureURL(YJStr(urls, keys.firstObject));
    } else {
        video = YXSecureURL(YJStr(data, @"stream_url"));
    }
    NSMutableArray<YXVideoMedia *> *medias = [NSMutableArray array];
    if (video.length) {
        NSString *base = YXFileBase(title, [@"微博_" stringByAppendingString:link.videoId ?: @""]);
        [medias addObject:[YXVideoMedia videoWithURL:video kind:YXVideoMediaKindVideo fileName:[base stringByAppendingString:@".mp4"] headers:WeiboMediaHeaders(cookie)]];
    }
    YXVideoResult *result = [YXVideoResult new];
    result.platform = YXVideoPlatformWeibo;
    result.title = title;
    id rewardUser = YJNode(YJNode(data, @"reward"), @"user");
    result.author = YJStr(rewardUser, @"name");
    result.avatar = YJStr(rewardUser, @"profile_image_url");
    result.cover = YXSecureURL(YJStr(data, @"cover_image"));
    result.text = YXCleanHTML(YJStr(data, @"text"));
    result.url = link.url;
    result.medias = medias;
    return result;
}

YXVideoResult * _Nullable YXParseWeibo(YXDetectedLink *link, NSString *cookie, NSError * _Nullable * _Nullable error) {
    NSString *kind = link.videoKind ?: @"";
    if ([kind isEqualToString:@"status"]) return WeiboParseStatus(link, link.videoId, cookie, error);
    if ([kind isEqualToString:@"tv"]) return WeiboParseStatus(link, WeiboMid2Id(link.videoId ?: @""), cookie, error);
    if ([kind isEqualToString:@"fid"]) return WeiboParseFid(link, cookie, error);
    if (error) *error = VErr(YXVideoErrorKindUnsupported, @"不支持的微博链接形态");
    return nil;
}