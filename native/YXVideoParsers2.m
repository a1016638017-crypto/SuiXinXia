//
//  YXVideoParsers2.m
//  随心下 —— 抖音 / 哔哩哔哩 / 小红书 / Pixiv 解析器 + 登录态校验
//  纯 ObjC 移植自云析 iOS（DouyinParser.swift / BilibiliParser.swift / XhsPixivParsers.swift）
//

#import "YXVideoParsers.h"
#import "YXVideoInternal.h"
#import "YXHeadlessWebView.h"
#import "YXUtil.h"
#import "YXHTTP.h"

#pragma mark - 抖音

static NSString *const kDouyinReferer = @"https://www.iesdouyin.com/";
static NSArray<NSString *> *DouyinRatios(void) {
    static NSArray<NSString *> *ratios;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ ratios = @[@"1080p", @"720p", @"540p", @"360p"]; });
    return ratios;
}

static NSString *DouyinPathType(YXDetectedLink *link) {
    NSString *m = YXRegexFirstOpt(@"/(?:share/)?(video|note|slides)/", link.url ?: @"", 1, 0);
    return [m isEqualToString:@"note"] ? @"note" : @"video";
}

/// ttwid 是抖音分享页的匿名访客凭证：进程内缓存一份，SSR 失败时作废重注册
static NSObject *gTtwidLock = nil;
static NSString *gTtwidCache = nil;

static void DouyinResetTtwid(void) {
    @synchronized (gTtwidLock) { gTtwidCache = nil; }
}

static NSString * _Nullable DouyinRegisterTtwid(NSError **error) {
    NSDictionary *body = @{@"region": @"cn", @"aid": @1768, @"needFid": @NO, @"service": @"www.iesdouyin.com", @"union": @YES, @"fid": @""};
    NSDictionary *headers = @{@"User-Agent": YXUserAgentIPhone, @"Referer": kDouyinReferer};
    YXResponse *response = [[YXHTTPClient shared] postJSON:@"https://ttwid.bytedance.com/ttwid/union/register/" object:body headers:headers error:nil];
    if (!response) {
        if (error) *error = YXVideoError(YXVideoErrorKindNetwork, @"ttwid 注册请求失败");
        return nil;
    }
    if (!response.isSuccess) {
        if (error) *error = YXVideoError(YXVideoErrorKindUnknown, [NSString stringWithFormat:@"ttwid 注册失败（HTTP %ld）", (long)response.status]);
        return nil;
    }
    NSString *redirect = YJStr(YJParseData(response.data), @"redirect_url");
    if (redirect.length) {
        YXResponse *callback = [[YXHTTPClient shared] send:redirect method:@"GET" headers:headers body:nil followRedirects:NO timeout:20 error:nil];
        NSString *ttwid = callback.cookies[@"ttwid"];
        if (ttwid.length) return [@"ttwid=" stringByAppendingString:ttwid];
    }
    NSString *ttwid = response.cookies[@"ttwid"];
    if (ttwid.length) return [@"ttwid=" stringByAppendingString:ttwid];
    if (error) *error = YXVideoError(YXVideoErrorKindUnknown, @"ttwid 注册未返回可用 Cookie");
    return nil;
}

static NSString * _Nullable DouyinTtwid(NSError **error) {
    if (!gTtwidLock) {
        static dispatch_once_t once;
        dispatch_once(&once, ^{ gTtwidLock = [NSObject new]; });
    }
    @synchronized (gTtwidLock) {
        if (gTtwidCache) return gTtwidCache;
        NSError *err = nil;
        NSString *value = DouyinRegisterTtwid(&err);
        if (!value) {
            if (error) *error = err ?: YXVideoError(YXVideoErrorKindUnknown, @"ttwid 注册未返回可用 Cookie");
            return nil;
        }
        gTtwidCache = value;
        return value;
    }
}

static NSString * _Nullable DouyinFirstURL(id node) {
    id list = YJFirst(node, @[@"url_list", @"urlList"]);
    if (![list isKindOfClass:[NSArray class]]) return nil;
    for (id item in (NSArray *)list) {
        NSString *u = YJStringValue(item);
        if (u.length) return u;
    }
    return nil;
}

/// 用 video_id 逐档探测 play 接口，取体积最大（= 清晰度最高）的一档；都失败退回去水印的 playwm 地址
static BOOL DouyinResolveVideo(id playAddr, NSDictionary *headers, NSString **outURL, long long *outSize) {
    if (![playAddr isKindOfClass:[NSDictionary class]]) return NO;
    NSString *token = YJStr(playAddr, @"uri");
    if (token.length == 0) {
        id list = YJFirst(playAddr, @[@"url_list", @"urlList"]);
        if ([list isKindOfClass:[NSArray class]]) {
            for (id item in (NSArray *)list) {
                NSString *u = YJStringValue(item);
                NSString *found = YXRegexFirstOpt(@"[?&]video_id=([^&\\s]+)", u, 1, 0);
                if (found.length) { token = found; break; }
            }
        }
    }
    if (token.length) {
        BOOL hasBest = NO;
        NSString *bestURL = nil;
        long long bestSize = 0;
        for (NSString *ratio in DouyinRatios()) {
            NSString *url = [NSString stringWithFormat:@"https://aweme.snssdk.com/aweme/v1/play/?video_id=%@&ratio=%@", token, ratio];
            NSMutableDictionary *probeHeaders = [NSMutableDictionary dictionaryWithDictionary:headers ?: @{}];
            probeHeaders[@"Range"] = @"bytes=0-1";
            YXResponse *response = VRequest(url, @"GET", probeHeaders, nil, YES, nil);
            if (!response || !response.isSuccess) continue;
            long long size = 0;
            NSString *range = [response header:@"Content-Range"];
            if (range.length) {
                NSString *total = YXRegexFirstOpt(@"/(\\d+)\\s*$", range, 1, 0);
                size = total.length ? total.longLongValue : 0;
            } else {
                size = [[response header:@"Content-Length"] longLongValue];
            }
            if (size <= 0) continue;
            NSString *finalURL = response.finalURL.absoluteString.length ? response.finalURL.absoluteString : url;
            if (!hasBest || size > bestSize) { hasBest = YES; bestURL = finalURL; bestSize = size; }
        }
        if (hasBest) {
            if (outURL) *outURL = bestURL;
            if (outSize) *outSize = bestSize;
            return YES;
        }
    }
    NSString *fallback = DouyinFirstURL(playAddr);
    if (fallback.length == 0) return NO;
    fallback = [fallback stringByReplacingOccurrencesOfString:@"playwm" withString:@"play"];
    if (outURL) *outURL = fallback;
    if (outSize) *outSize = -1;
    return YES;
}

static YXVideoResult * _Nullable DouyinParseSSR(YXDetectedLink *link, NSString *cookie, NSError * _Nullable * _Nullable error) {
    NSString *shareURL = [NSString stringWithFormat:@"https://www.iesdouyin.com/share/%@/%@/", DouyinPathType(link), link.videoId ?: @""];
    NSError *ttwidError = nil;
    NSString *ttwid = DouyinTtwid(&ttwidError);
    if (!ttwid) {
        if (error) *error = ttwidError;
        return nil;
    }
    NSDictionary *headers = @{
        @"User-Agent": YXUserAgentIPhone,
        @"Referer": kDouyinReferer,
        @"Cookie": cookie.length ? [NSString stringWithFormat:@"%@; %@", ttwid, cookie] : ttwid,
    };
    NSString *html = VGetText(shareURL, headers, @"抖音分享页", error);
    if (!html) return nil;
    NSString *raw = VExtractInlineJSON(html, @"window._ROUTER_DATA");
    id router = raw.length ? YJParseText(raw) : nil;
    if (![router isKindOfClass:[NSDictionary class]]) {
        DouyinResetTtwid();
        if (error) *error = YXVideoError(YXVideoErrorKindUnknown, @"抖音分享页里没有作品数据（作品可能已删除或页面改版）");
        return nil;
    }
    id loader = YJNode(router, @"loaderData");
    id page = YJNode(loader, @"video_(id)/page");
    if (![page isKindOfClass:[NSDictionary class]]) page = YJNode(loader, @"note_(id)/page");
    id infoRes = YJFirst(page, @[@"videoInfoRes", @"video_info_res"]);
    id list = YJFirst(infoRes, @[@"item_list", @"itemList"]);
    id item = YJAt(list, 0);
    if (![item isKindOfClass:[NSDictionary class]]) {
        if (error) *error = YXVideoError(YXVideoErrorKindUnknown, @"抖音没有返回该作品的数据（作品可能已删除、不可见或被风控）");
        return nil;
    }
    NSDictionary *mediaHeaders = @{@"User-Agent": YXUserAgentIPhone, @"Referer": shareURL};
    NSString *title = YJStr(item, @"desc");
    NSString *base = YXFileBase(title, [@"douyin_" stringByAppendingString:link.videoId ?: @""]);
    NSMutableArray<YXVideoMedia *> *medias = [NSMutableArray array];
    NSString *cover = @"";
    NSArray *images = YJArr(item, @"images");
    id video = YJNode(item, @"video");
    if (images.count) {
        NSInteger index = 0;
        for (id image in images) {
            NSString *url = DouyinFirstURL(image);
            index += 1;
            if (!url.length) continue;
            if (cover.length == 0) cover = url;
            YXVideoMedia *m = [YXVideoMedia videoWithURL:url kind:YXVideoMediaKindImage
                                               fileName:[NSString stringWithFormat:@"%@_%ld.jpg", base, (long)index]
                                                headers:mediaHeaders];
            m.quality = @"原图";
            [medias addObject:m];
        }
    } else if ([video isKindOfClass:[NSDictionary class]]) {
        cover = DouyinFirstURL(YJNode(video, @"cover")) ?: @"";
        id playAddr = YJFirst(video, @[@"play_addr", @"playAddr"]);
        NSString *resolvedURL = nil;
        long long resolvedSize = -1;
        if (DouyinResolveVideo(playAddr, mediaHeaders, &resolvedURL, &resolvedSize)) {
            YXVideoMedia *m = [YXVideoMedia videoWithURL:resolvedURL kind:YXVideoMediaKindVideo
                                               fileName:[base stringByAppendingString:@".mp4"]
                                                headers:mediaHeaders];
            m.size = resolvedSize;
            [medias addObject:m];
        }
    }
    id author = YJNode(item, @"author");
    YXVideoResult *result = [YXVideoResult new];
    result.platform = YXVideoPlatformDouyin;
    result.title = title;
    result.author = YJStr(author, @"nickname");
    result.avatar = DouyinFirstURL(YJFirst(author, @[@"avatar_thumb", @"avatar_medium"])) ?: @"";
    result.cover = cover;
    result.timestamp = YJLongLongValue(YJFirst(item, @[@"create_time", @"createTime"]));
    result.url = link.url;
    result.medias = medias;
    return result;
}

static NSString *const kDouyinXhrHookJS =
    @"(function () {\n"
    @"  try {\n"
    @"    if (window.__yunxHook) return; window.__yunxHook = true;\n"
    @"    var open = XMLHttpRequest.prototype.open, send = XMLHttpRequest.prototype.send;\n"
    @"    XMLHttpRequest.prototype.open = function (m, u) { this.__u = String(u || ''); return open.apply(this, arguments); };\n"
    @"    XMLHttpRequest.prototype.send = function () {\n"
    @"      var x = this;\n"
    @"      x.addEventListener('load', function () {\n"
    @"        try {\n"
    @"          if ((x.__u || '').indexOf('aweme/v1/web/aweme/detail') < 0 || x.status !== 200) return;\n"
    @"          var t = x.responseText || '';\n"
    @"          if (t) window.__yunxAwemeDetail = t;\n"
    @"        } catch (e) {}\n"
    @"      });\n"
    @"      return send.apply(this, arguments);\n"
    @"    };\n"
    @"  } catch (e) {}\n"
    @"})();";

static NSString *const kDouyinReadyCheckJS =
    @"(function () {\n"
    @"  var raw = window.__yunxAwemeDetail;\n"
    @"  if (typeof raw === 'string' && raw.length > 0) return 'true';\n"
    @"  var now = Date.now();\n"
    @"  var unique = [];\n"
    @"  var imgs = document.querySelectorAll('img');\n"
    @"  for (var i = 0; i < imgs.length; i++) {\n"
    @"    var src = imgs[i].src || '';\n"
    @"    if (!isWorkImage(src)) continue;\n"
    @"    if (unique.indexOf(src) < 0) unique.push(src);\n"
    @"  }\n"
    @"  if (unique.length > 0) {\n"
    @"    if (!window.__yunxDomFirstSeenAt) {\n"
    @"      window.__yunxDomFirstSeenAt = now;\n"
    @"      window.__yunxDomLastCount = unique.length;\n"
    @"      window.__yunxDomStableSince = now;\n"
    @"      window.__yunxDomTimeline = [];\n"
    @"    } else if (unique.length !== window.__yunxDomLastCount) {\n"
    @"      window.__yunxDomLastCount = unique.length;\n"
    @"      window.__yunxDomStableSince = now;\n"
    @"    }\n"
    @"    window.__yunxDomTimeline.push((now - window.__yunxDomFirstSeenAt) + ':' + unique.length);\n"
    @"    if (now - window.__yunxDomStableSince >= 1500 || now - window.__yunxDomFirstSeenAt >= 8000) {\n"
    @"      return 'true';\n"
    @"    }\n"
    @"  }\n"
    @"  function isWorkImage(s) {\n"
    @"    if (!s || s.indexOf('douyinpic.com') < 0) return false;\n"
    @"    if (s.indexOf('WEBPC_RELATED') >= 0) return false;\n"
    @"    return s.indexOf('biz_tag=aweme_images') >= 0 || s.indexOf('tplv-dy-aweme-images') >= 0;\n"
    @"  }\n"
    @"  return 'false';\n"
    @"})()";

static NSString *const kDouyinExtractJS =
    @"(function () {\n"
    @"  try {\n"
    @"    function firstUrl(node) {\n"
    @"      if (!node) return '';\n"
    @"      var list = node.url_list || node.urlList || null;\n"
    @"      if (list && list.length) return String(list[0] || '');\n"
    @"      return '';\n"
    @"    }\n"
    @"    function keysOf(node) {\n"
    @"      if (!node || typeof node !== 'object') return '';\n"
    @"      var keys = [];\n"
    @"      for (var p in node) keys.push(p);\n"
    @"      return keys.join(',');\n"
    @"    }\n"
    @"    // 动图资源：每张图各自的短视频（Live Photo 的「会动的那一半」）。两种数据源形态不同：\n"
    @"    // 网页 SSR：video.playAddr 是 [{src: '...'}]；接口 JSON：video.play_addr 是 {uri, url_list: [...]}\n"
    @"    function motionUrl(item) {\n"
    @"      if (!item) return '';\n"
    @"      var v = item.video;\n"
    @"      if (!v) return '';\n"
    @"      var direct = firstUrl(v.playAddr) || firstUrl(v.play_addr)\n"
    @"          || firstUrl(v.playApi) || firstUrl(v.play_addr_h264)\n"
    @"          || firstUrl(v.downloadAddr) || firstUrl(v.download_addr);\n"
    @"      if (direct) return direct;\n"
    @"      var list = v.playAddr || v.play_addr || null;\n"
    @"      if (list && list.length) {\n"
    @"        var first = list[0];\n"
    @"        if (first) return String(first.src || first.url || '');\n"
    @"      }\n"
    @"      return '';\n"
    @"    }\n"
    @"    function hookDetail() {\n"
    @"      var raw = window.__yunxAwemeDetail || '';\n"
    @"      if (!raw) return null;\n"
    @"      try {\n"
    @"        var root = JSON.parse(raw);\n"
    @"        return root.aweme_detail || root.awemeDetail || (root.data && root.data.aweme_detail) || null;\n"
    @"      } catch (e) { return null; }\n"
    @"    }\n"
    @"    function readSsrDetail() {\n"
    @"      var node = document.querySelector('#RENDER_DATA');\n"
    @"      if (node && node.textContent) {\n"
    @"        try {\n"
    @"          var app = JSON.parse(decodeURIComponent(node.textContent)).app;\n"
    @"          if (app && app.videoDetail) return app.videoDetail;\n"
    @"        } catch (e) {}\n"
    @"      }\n"
    @"      try {\n"
    @"        var ssr = window.SSR_RENDER_DATA;\n"
    @"        if (ssr && ssr.app && ssr.app.videoDetail) return ssr.app.videoDetail;\n"
    @"      } catch (e) {}\n"
    @"      return null;\n"
    @"    }\n"
    @"    function imagesFrom(node) {\n"
    @"      if (!node || !node.length) return null;\n"
    @"      var list = [];\n"
    @"      var mlist = [];\n"
    @"      for (var i = 0; i < node.length; i++) {\n"
    @"        var item = node[i];\n"
    @"        var u = firstUrl(item);\n"
    @"        if (!u && item.display_image) u = firstUrl(item.display_image);\n"
    @"        if (!u && item.owner_watermark_image) u = firstUrl(item.owner_watermark_image);\n"
    @"        if (u) {\n"
    @"          list.push(u);\n"
    @"          mlist.push(motionUrl(item));\n"
    @"        }\n"
    @"      }\n"
    @"      if (!list.length) return null;\n"
    @"      return { images: list, motions: mlist, imgKeys: keysOf(node[0]), videoKeys: keysOf(node[0] && node[0].video) };\n"
    @"    }\n"
    @"    function videoSrcOf(video) {\n"
    @"      if (!video) return '';\n"
    @"      var src = video.currentSrc || video.src || '';\n"
    @"      if (!src) src = video.getAttribute('src') || '';\n"
    @"      if (!src) {\n"
    @"        var source = video.querySelector('source');\n"
    @"        if (source) src = source.src || source.getAttribute('src') || '';\n"
    @"      }\n"
    @"      return src;\n"
    @"    }\n"
    @"    // 动图视频必须从该静图所在的 Swiper slide 内取，外层容器可能混入别的作品/推荐视频\n"
    @"    function domMotionUrl(img) {\n"
    @"      var slide = img.closest ? img.closest('[class*=\"dySwiperSlide\"], [class*=\"swiper-slide\"]') : null;\n"
    @"      if (!slide) return '';\n"
    @"      var videos = slide.querySelectorAll('video');\n"
    @"      var fallback = '';\n"
    @"      for (var i = 0; i < videos.length; i++) {\n"
    @"        var src = videoSrcOf(videos[i]);\n"
    @"        if (!src) continue;\n"
    @"        if (src.indexOf('douyinvod.com') >= 0 && src.indexOf('/video/tos/') >= 0) return src;\n"
    @"        if (!fallback && src.indexOf('douyinstatic.com') < 0) fallback = src;\n"
    @"      }\n"
    @"      return fallback;\n"
    @"    }\n"
    @"    function domWorkImages() {\n"
    @"      var seen = [];\n"
    @"      var images = [];\n"
    @"      var motions = [];\n"
    @"      var all = document.querySelectorAll('img');\n"
    @"      for (var i = 0; i < all.length; i++) {\n"
    @"        var src = all[i].src || '';\n"
    @"        if (src.indexOf('douyinpic') < 0) continue;\n"
    @"        if (src.indexOf('WEBPC_RELATED') >= 0) continue;\n"
    @"        var isWork = src.indexOf('biz_tag=aweme_images') >= 0 || src.indexOf('tplv-dy-aweme-images') >= 0;\n"
    @"        if (!isWork || seen.indexOf(src) >= 0) continue;\n"
    @"        seen.push(src);\n"
    @"        images.push(src);\n"
    @"        motions.push(domMotionUrl(all[i]));\n"
    @"      }\n"
    @"      return images.length ? { images: images, motions: motions } : null;\n"
    @"    }\n"
    @"    var hooked = hookDetail();\n"
    @"    var ssr = readSsrDetail();\n"
    @"    var images = [], motions = [], src = '';\n"
    @"    var picked = imagesFrom(ssr && ssr.images);\n"
    @"    if (picked) { src = 'ssr'; }\n"
    @"    if (!picked) {\n"
    @"      picked = imagesFrom(hooked && hooked.images);\n"
    @"      if (picked) { src = 'hook'; }\n"
    @"    }\n"
    @"    if (!picked) {\n"
    @"      picked = imagesFrom(hooked && hooked.image_post_info && hooked.image_post_info.images);\n"
    @"      if (picked) { src = 'hook'; }\n"
    @"    }\n"
    @"    if (picked) {\n"
    @"      images = picked.images;\n"
    @"      motions = picked.motions;\n"
    @"    } else {\n"
    @"      var domPicked = domWorkImages();\n"
    @"      if (domPicked) { images = domPicked.images; motions = domPicked.motions; src = 'dom'; }\n"
    @"      else { src = 'none'; }\n"
    @"    }\n"
    @"    var v = (hooked && hooked.video) || (ssr && ssr.video) || null;\n"
    @"    var video = '';\n"
    @"    if (v) {\n"
    @"      video = firstUrl(v.play_addr) || firstUrl(v.playAddr) || firstUrl(v.play_addr_h264);\n"
    @"      if (!video && v.bit_rate && v.bit_rate.length) {\n"
    @"        for (var i = 0; i < v.bit_rate.length; i++) {\n"
    @"          var candidate = firstUrl(v.bit_rate[i].play_addr);\n"
    @"          if (candidate) { video = candidate; break; }\n"
    @"        }\n"
    @"      }\n"
    @"      video = video.replace('/playwm/', '/play/');\n"
    @"    }\n"
    @"    var d = hooked || ssr;\n"
    @"    var author = '';\n"
    @"    if (d && d.author) author = d.author.nickname || d.author.unique_id || '';\n"
    @"    if (!author && d && d.authorInfo) author = d.authorInfo.nickname || d.authorInfo.nickName || '';\n"
    @"    var title = (d && d.desc) || '';\n"
    @"    if (!title) {\n"
    @"      var pageTitle = document.title || '';\n"
    @"      var tail = pageTitle.lastIndexOf(' - 抖音');\n"
    @"      if (tail > 0) pageTitle = pageTitle.substring(0, tail);\n"
    @"      title = pageTitle;\n"
    @"    }\n"
    @"    var motionCount = 0;\n"
    @"    for (var m = 0; m < motions.length; m++) { if (motions[m]) motionCount++; }\n"
    @"    return { title: title, author: author, video: video, images: images, motions: motions,\n"
    @"             src: src, motionCount: motionCount,\n"
    @"             cover: (v && (firstUrl(v.cover) || firstUrl(v.origin_cover))) || '' };\n"
    @"  } catch (e) { return { error: 'js: ' + e }; }\n"
    @"})()";

static YXVideoResult * _Nullable DouyinParseWebView(YXDetectedLink *link) {
    NSString *pageURL = [NSString stringWithFormat:@"https://www.douyin.com/%@/%@", DouyinPathType(link), link.videoId ?: @""];
    NSString *text = [YXHeadlessWebView loadAndExtractURL:pageURL
                                                userAgent:YXUserAgentChrome
                                             readyCheckJS:kDouyinReadyCheckJS
                                                extractJS:kDouyinExtractJS
                                          documentStartJS:@[kDouyinXhrHookJS]
                                                  timeout:30];
    id payload = text.length ? YJParseText(text) : nil;
    if (![payload isKindOfClass:[NSDictionary class]]) return nil;
    if (YJStr(payload, @"error").length) return nil;
    NSMutableArray<NSString *> *images = [NSMutableArray array];
    for (id u in YJArr(payload, @"images")) {
        NSString *s = YJStringValue(u);
        if (s.length) [images addObject:s];
    }
    NSMutableArray<NSString *> *motions = [NSMutableArray array];
    for (id m in YJArr(payload, @"motions")) [motions addObject:YJStringValue(m) ?: @""];
    NSString *video = YJStr(payload, @"video");
    if (images.count == 0 && video.length == 0) return nil;

    NSDictionary *headers = @{@"User-Agent": YXUserAgentIPhone, @"Referer": @"https://www.douyin.com/"};
    NSString *title = YJStr(payload, @"title");
    NSString *base = YXFileBase(title, [@"douyin_" stringByAppendingString:link.videoId ?: @""]);
    NSMutableArray<YXVideoMedia *> *medias = [NSMutableArray array];
    if (images.count) {
        for (NSUInteger i = 0; i < images.count; i++) {
            NSString *motion = i < motions.count ? motions[i] : @"";
            YXVideoMedia *m = [YXVideoMedia videoWithURL:images[i] kind:YXVideoMediaKindImage
                                               fileName:[NSString stringWithFormat:@"%@_%lu.jpg", base, (unsigned long)(i + 1)]
                                                headers:headers];
            m.quality = motion.length ? @"动图" : @"";
            m.motionURL = motion;
            [medias addObject:m];
        }
    } else {
        [medias addObject:[YXVideoMedia videoWithURL:video kind:YXVideoMediaKindVideo fileName:[base stringByAppendingString:@".mp4"] headers:headers]];
    }
    YXVideoResult *result = [YXVideoResult new];
    result.platform = YXVideoPlatformDouyin;
    result.title = title;
    result.author = YJStr(payload, @"author");
    NSString *cover = YJStr(payload, @"cover");
    result.cover = cover.length ? cover : (images.firstObject ?: @"");
    result.url = link.url;
    result.medias = medias;
    return result;
}

YXVideoResult * _Nullable YXParseDouyin(YXDetectedLink *link, NSString *cookie, NSError * _Nullable * _Nullable error) {
    NSError *ssrError = nil;
    YXVideoResult *result = DouyinParseSSR(link, cookie, &ssrError);
    if (result && result.medias.count) return result;
    YXVideoResult *web = DouyinParseWebView(link);
    if (web) return web;
    if (error) *error = ssrError ?: YXVideoError(YXVideoErrorKindUnknown, @"抖音没有返回该作品的媒体地址");
    return nil;
}

#pragma mark - 哔哩哔哩

static NSDictionary<NSString *, NSString *> *BiliHeaders(NSString *cookie) {
    NSMutableDictionary *h = [NSMutableDictionary dictionaryWithDictionary:@{@"User-Agent": YXUserAgentChrome, @"Referer": @"https://www.bilibili.com/"}];
    if (cookie.length) h[@"Cookie"] = cookie;
    return h;
}

static NSString *BiliQualityLabel(NSInteger qn) {
    switch (qn) {
        case 6: case 7: return @"240P";
        case 16: return @"360P";
        case 32: return @"480P";
        case 64: return @"720P";
        case 74: return @"720P60";
        case 80: return @"1080P";
        case 112: return @"1080P+";
        case 116: return @"1080P60";
        case 120: return @"4K";
        case 125: return @"HDR";
        case 126: return @"杜比视界";
        default: return qn > 0 ? [NSString stringWithFormat:@"画质 %ld", (long)qn] : @"";
    }
}

static YXVideoResult *BiliResult(id data, NSString *bvid, YXVideoMedia *media) {
    YXVideoResult *result = [YXVideoResult new];
    result.platform = YXVideoPlatformBilibili;
    result.title = YJStr(data, @"title");
    result.author = YJStr(YJNode(data, @"owner"), @"name");
    result.avatar = YXSecureURL(YJStr(YJNode(data, @"owner"), @"face"));
    result.cover = YXSecureURL(YJStr(data, @"pic"));
    result.text = YJStr(data, @"desc");
    result.timestamp = YJLongLong(data, @"pubdate");
    result.url = [NSString stringWithFormat:@"https://www.bilibili.com/video/%@", bvid];
    result.medias = [NSMutableArray arrayWithObject:media];
    return result;
}

/// 视频轨取清晰度最高、音轨取码率最高；任何一步不对返回 NO，由调用方退回单文件
static BOOL BiliDashStream(NSString *bvid, long long cid, NSString *cookie, NSString **outVideo, NSString **outAudio, NSInteger *outQuality) {
    NSString *url = [NSString stringWithFormat:@"https://api.bilibili.com/x/player/playurl?bvid=%@&cid=%lld&qn=120&fnval=4048&fnver=0&fourk=1", bvid, cid];
    id json = VGetJSON(url, BiliHeaders(cookie), @"B站取 DASH 直链", nil);
    id dash = YJNode(YJNode(json, @"data"), @"dash");
    id bestVideo = nil; NSInteger bestVideoId = NSIntegerMin;
    for (id v in YJArr(dash, @"video")) {
        NSInteger vid = YJInt(v, @"id");
        if (!bestVideo || vid > bestVideoId) { bestVideo = v; bestVideoId = vid; }
    }
    id bestAudio = nil; NSInteger bestAudioId = NSIntegerMin;
    for (id a in YJArr(dash, @"audio")) {
        NSInteger aid = YJInt(a, @"id");
        if (!bestAudio || aid > bestAudioId) { bestAudio = a; bestAudioId = aid; }
    }
    if (!bestVideo || !bestAudio) return NO;
    NSString *videoURL = YJStrAny(bestVideo, @[@"baseUrl", @"base_url"]);
    NSString *audioURL = YJStrAny(bestAudio, @[@"baseUrl", @"base_url"]);
    if (videoURL.length == 0 || audioURL.length == 0) return NO;
    if (outVideo) *outVideo = YXSecureURL(videoURL);
    if (outAudio) *outAudio = YXSecureURL(audioURL);
    if (outQuality) *outQuality = YJInt(bestVideo, @"id");
    return YES;
}

YXVideoResult * _Nullable YXParseBilibili(YXDetectedLink *link, NSString *cookie, NSError * _Nullable * _Nullable error) {
    NSString *identifier = link.videoId ?: @"";
    NSString *query = [[identifier lowercaseString] hasPrefix:@"bv"] ? [@"bvid=" stringByAppendingString:identifier]
                                                                       : [@"aid=" stringByAppendingString:[identifier stringByReplacingOccurrencesOfString:@"av" withString:@""]];
    id view = VGetJSON([@"https://api.bilibili.com/x/web-interface/view?" stringByAppendingString:query], BiliHeaders(cookie), @"B站视频信息", error);
    if (!view) return nil;
    NSInteger code = YJInt(view, @"code");
    if (code != 0) {
        if (error) *error = YXVideoError(YXVideoErrorKindNotFound, [NSString stringWithFormat:@"B站视频信息接口返回 code=%ld %@", (long)code, YJStr(view, @"message")]);
        return nil;
    }
    id data = YJNode(view, @"data");
    NSString *bvid = YJStr(data, @"bvid");
    long long cid = YJLongLong(YJAt(YJArr(data, @"pages"), 0), @"cid");
    if (cid <= 0) cid = YJLongLong(data, @"cid");
    if (bvid.length == 0 || cid <= 0) {
        if (error) *error = YXVideoError(YXVideoErrorKindUnknown, @"B站视频信息缺少 bvid/cid");
        return nil;
    }
    NSString *base = YXFileBase(YJStr(data, @"title"), [@"bilibili_" stringByAppendingString:bvid]);
    NSString *dashVideo = nil, *dashAudio = nil; NSInteger dashQuality = 0;
    if (cookie.length && BiliDashStream(bvid, cid, cookie, &dashVideo, &dashAudio, &dashQuality)) {
        YXVideoMedia *media = [YXVideoMedia videoWithURL:dashVideo kind:YXVideoMediaKindVideo fileName:[base stringByAppendingString:@".mp4"] headers:BiliHeaders(cookie)];
        media.quality = [NSString stringWithFormat:@"%@ · 分轨", BiliQualityLabel(dashQuality)];
        media.audioURL = dashAudio;
        media.audioHeaders = BiliHeaders(cookie);
        return BiliResult(data, bvid, media);
    }
    NSString *playURL = [NSString stringWithFormat:@"https://api.bilibili.com/x/player/playurl?bvid=%@&cid=%lld&qn=80&fnval=1&fnver=0&fourk=1&platform=html5&high_quality=1", bvid, cid];
    id play = VGetJSON(playURL, BiliHeaders(cookie), @"B站取直链", error);
    if (!play) return nil;
    id first = YJAt(YJArr(YJNode(play, @"data"), @"durl"), 0);
    if (![first isKindOfClass:[NSDictionary class]]) {
        if (error) *error = YXVideoError(YXVideoErrorKindUnsupported, @"B站未返回可下载的直链：该视频可能是番剧或付费内容");
        return nil;
    }
    NSString *url = YJStr(first, @"url");
    if (url.length == 0) {
        if (error) *error = YXVideoError(YXVideoErrorKindBlocked, @"B站直链为空（可能需要登录或已被风控）");
        return nil;
    }
    YXVideoMedia *media = [YXVideoMedia videoWithURL:YXSecureURL(url) kind:YXVideoMediaKindVideo fileName:[base stringByAppendingString:@".mp4"] headers:BiliHeaders(cookie)];
    media.size = YJLongLong(first, @"size");
    media.quality = BiliQualityLabel(YJInt(YJNode(play, @"data"), @"quality"));
    return BiliResult(data, bvid, media);
}

#pragma mark - 小红书

static NSString *const kXhsHome = @"https://www.xiaohongshu.com";
static NSString *const kXhsImageCDN = @"https://sns-img-bd.xhscdn.com";
static NSString *const kXhsAccept = @"text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8";

static NSArray<NSString *> *XhsLoginMarkers(void) {
    return @[@"/login", @"website-login", @"captcha"];
}

static NSDictionary<NSString *, NSString *> *XhsMediaHeaders(NSString *cookie) {
    NSMutableDictionary *h = [NSMutableDictionary dictionaryWithDictionary:@{@"User-Agent": YXUserAgentChrome, @"Referer": [kXhsHome stringByAppendingString:@"/"]}];
    if (cookie.length) h[@"Cookie"] = cookie;
    return h;
}

/// 去水印原图：取图片 id（路径第 3 段起，去掉 ! 之后的样式）拼到原图 CDN
static NSString *XhsCleanImage(NSString *raw) {
    NSRange range = [raw rangeOfString:@"://"];
    if (range.location == NSNotFound) return raw;
    NSString *rest = [raw substringFromIndex:range.location + range.length];
    NSArray<NSString *> *parts = [rest componentsSeparatedByString:@"/"];
    if (parts.count <= 1) return raw;
    NSArray<NSString *> *dropped = [parts subarrayWithRange:NSMakeRange(1, parts.count - 1)];
    if (dropped.count <= 2) return raw;
    NSArray<NSString *> *tail = [dropped subarrayWithRange:NSMakeRange(2, dropped.count - 2)];
    NSString *joined = [tail componentsJoinedByString:@"/"];
    NSString *identifier = [[joined componentsSeparatedByString:@"!"] firstObject] ?: @"";
    return identifier.length ? [NSString stringWithFormat:@"%@/%@", kXhsImageCDN, identifier] : raw;
}

static id _Nullable XhsInitialState(NSString *url, NSDictionary<NSString *, NSString *> *headers, NSError **error) {
    YXResponse *r = VRequest(url, @"GET", headers, nil, YES, error);
    if (!r) return nil;
    if (!VRequireSuccess(r, @"小红书笔记", error)) return nil;
    NSString *final = r.finalURL.absoluteString ?: @"";
    for (NSString *marker in XhsLoginMarkers()) {
        if ([final containsString:marker]) {
            if (error) *error = YXVideoError(YXVideoErrorKindUnsupported, @"小红书登录已失效或被风控，请到「账号」页重新登录小红书");
            return nil;
        }
    }
    NSString *raw = VExtractInlineJSON(r.text, @"window.__INITIAL_STATE__");
    id json = raw.length ? YJParseText([raw stringByReplacingOccurrencesOfString:@"undefined" withString:@"null"]) : nil;
    if (![json isKindOfClass:[NSDictionary class]]) {
        if (error) *error = YXVideoError(YXVideoErrorKindUnknown, @"小红书页面里没有笔记数据（可能被风控拦截或页面改版）");
        return nil;
    }
    return json;
}

static YXVideoResult * _Nullable XhsBuild(id note, YXDetectedLink *link, NSString *cookie, NSString *authorKey, NSError **error) {
    NSDictionary *headers = XhsMediaHeaders(cookie);
    NSString *title = YJStr(note, @"title");
    NSString *base = YXFileBase(title, [@"小红书_" stringByAppendingString:link.videoId ?: @""]);
    NSMutableArray<NSString *> *raw = [NSMutableArray array];
    for (id img in YJArr(note, @"imageList")) {
        NSString *u = YJStrAny(img, @[@"urlDefault", @"url"]);
        if (u.length) [raw addObject:u];
    }
    NSMutableArray<YXVideoMedia *> *medias = [NSMutableArray array];
    NSString *cover = @"";
    NSString *notice = @"";
    id stream = YJNode(YJNode(YJNode(note, @"video"), @"media"), @"stream");
    NSString *videoURL = nil, *videoLabel = nil;
    NSArray<NSArray<NSString *> *> *candidates = @[@[@"h265", @"H.265"], @[@"h264", @"H.264"], @[@"av1", @"AV1"], @[@"h266", @"H.266"]];
    for (NSArray<NSString *> *cand in candidates) {
        id arr = YJNode(stream, cand[0]);
        id entry = [arr isKindOfClass:[NSArray class]] ? YJAt(arr, 0) : nil;
        NSString *u = YJStrAny(entry, @[@"masterUrl", @"master_url"]);
        if (u.length) { videoURL = u; videoLabel = cand[1]; break; }
    }
    if (videoURL.length) {
        cover = [raw.firstObject isKindOfClass:[NSString class]] ? XhsCleanImage(raw.firstObject) : @"";
        YXVideoMedia *m = [YXVideoMedia videoWithURL:videoURL kind:YXVideoMediaKindVideo fileName:[base stringByAppendingString:@".mp4"] headers:headers];
        m.quality = videoLabel ?: @"";
        [medias addObject:m];
    } else if ([YJNode(note, @"video") isKindOfClass:[NSDictionary class]]) {
        if (error) *error = YXVideoError(YXVideoErrorKindUnknown, @"小红书视频笔记没有取到视频直链");
        return nil;
    } else {
        NSMutableArray<NSString *> *resolved = [NSMutableArray arrayWithCapacity:raw.count];
        NSInteger fallback = 0;
        for (NSString *url in raw) {
            NSString *cleaned = XhsCleanImage(url);
            if ([cleaned isEqualToString:url]) { [resolved addObject:url]; continue; }
            YXResponse *probe = [[YXHTTPClient shared] send:cleaned method:@"HEAD" headers:headers body:nil followRedirects:YES timeout:20 error:nil];
            NSInteger status = probe ? probe.status : 200;
            if (status == 404 || status == 410) { [resolved addObject:url]; fallback += 1; }
            else [resolved addObject:cleaned];
        }
        for (NSUInteger i = 0; i < resolved.count; i++) {
            YXVideoMedia *m = [YXVideoMedia videoWithURL:resolved[i] kind:YXVideoMediaKindImage
                                               fileName:[NSString stringWithFormat:@"%@_%lu.jpg", base, (unsigned long)(i + 1)]
                                                headers:headers];
            m.quality = @"原图";
            [medias addObject:m];
        }
        if (fallback > 0) notice = [NSString stringWithFormat:@"%ld 张图片没有可用的去水印原图，已改用平台地址（可能带水印）", (long)fallback];
        cover = resolved.firstObject ?: @"";
    }
    id user = YJNode(note, @"user");
    YXVideoResult *result = [YXVideoResult new];
    result.platform = YXVideoPlatformXhs;
    result.title = title;
    result.author = YJStr(user, authorKey);
    result.avatar = YJStr(user, @"avatar");
    result.cover = cover;
    result.text = YJStr(note, @"desc");
    result.timestamp = YJLongLong(note, @"time") / 1000;
    result.url = link.url;
    result.medias = medias;
    result.notice = notice;
    return result;
}

YXVideoResult * _Nullable YXParseXhs(YXDetectedLink *link, NSString *cookie, NSError * _Nullable * _Nullable error) {
    if (cookie.length == 0) {
        if (error) *error = YXVideoError(YXVideoErrorKindUnsupported, @"小红书要求登录后才能查看笔记，请先到「账号」页登录小红书");
        return nil;
    }
    NSString *query = @"";
    NSRange q = [link.url rangeOfString:@"?"];
    if (q.location != NSNotFound) query = [@"?" stringByAppendingString:[link.url substringFromIndex:q.location + 1]];

    // ① explore 页（桌面 UA）
    NSError *exploreError = nil;
    NSMutableDictionary *h = [NSMutableDictionary dictionaryWithDictionary:XhsMediaHeaders(cookie)];
    h[@"accept"] = kXhsAccept;
    NSString *exploreURL = [NSString stringWithFormat:@"%@/explore/%@%@", kXhsHome, link.videoId ?: @"", query];
    id state = XhsInitialState(exploreURL, h, &exploreError);
    if (state) {
        id note = YJNode(YJNode(YJNode(YJNode(state, @"note"), @"noteDetailMap"), link.videoId), @"note");
        if ([note isKindOfClass:[NSDictionary class]]) {
            NSError *buildError = nil;
            YXVideoResult *r = XhsBuild(note, link, cookie, @"nickname", &buildError);
            if (r) return r;
            exploreError = buildError;
        } else {
            exploreError = YXVideoError(YXVideoErrorKindNotFound, @"小红书页面里没有该笔记数据");
        }
    }
    if (exploreError && [exploreError.domain isEqualToString:YXErrorDomain] && exploreError.code == YXVideoErrorKindUnsupported) {
        if (error) *error = exploreError;
        return nil;
    }

    // ② discovery 页（移动 UA）
    NSMutableDictionary *h2 = [NSMutableDictionary dictionaryWithDictionary:XhsMediaHeaders(cookie)];
    h2[@"User-Agent"] = YXUserAgentIPhone;
    h2[@"accept"] = kXhsAccept;
    h2[@"origin"] = kXhsHome;
    NSString *discoveryURL = [NSString stringWithFormat:@"%@/discovery/item/%@%@", kXhsHome, link.videoId ?: @"", query];
    NSError *discoveryError = nil;
    id state2 = XhsInitialState(discoveryURL, h2, &discoveryError);
    if (!state2) {
        if (error) *error = exploreError ?: discoveryError ?: YXVideoError(YXVideoErrorKindNotFound, @"小红书分享链接失效或内容已删除");
        return nil;
    }
    id note2 = YJNode(YJNode(YJNode(state2, @"noteData"), @"data"), @"noteData");
    if ([note2 isKindOfClass:[NSDictionary class]]) {
        NSError *buildError = nil;
        YXVideoResult *r = XhsBuild(note2, link, cookie, @"nickName", &buildError);
        if (r) return r;
        if (error) *error = buildError;
        return nil;
    }
    if (error) *error = exploreError ?: YXVideoError(YXVideoErrorKindNotFound, @"小红书分享链接失效或内容已删除");
    return nil;
}

#pragma mark - Pixiv

static NSDictionary<NSString *, NSString *> *PixivHeaders(NSString *cookie, BOOL json) {
    NSMutableDictionary *h = [NSMutableDictionary dictionaryWithDictionary:@{@"User-Agent": YXUserAgentChrome, @"Referer": @"https://www.pixiv.net/"}];
    if (json) h[@"Accept"] = @"application/json";
    if (cookie.length) h[@"Cookie"] = cookie;
    return h;
}

YXVideoResult * _Nullable YXParsePixiv(YXDetectedLink *link, NSString *cookie, NSError * _Nullable * _Nullable error) {
    NSString *identifier = link.videoId ?: @"";
    id info = VGetJSON([NSString stringWithFormat:@"https://www.pixiv.net/ajax/illust/%@", identifier], PixivHeaders(cookie, YES), @"Pixiv 作品信息", error);
    if (!info) return nil;
    if (YJBool(info, @"error")) {
        NSString *message = YJStr(info, @"message");
        NSString *lower = [message lowercaseString];
        if ([lower containsString:@"not found"]) {
            if (error) *error = YXVideoError(YXVideoErrorKindNotFound, message);
            return nil;
        }
        if ([lower containsString:@"login"] || [lower containsString:@"session"] || cookie.length == 0) {
            NSString *msg = cookie.length == 0
                ? @"该作品需要登录后才能解析（多为 R18 或受限作品），请在「账号」页粘贴浏览器里的 Cookie"
                : @"Pixiv 登录态已失效，请到「账号」页重新粘贴 Cookie";
            if (error) *error = YXVideoError(YXVideoErrorKindUnsupported, msg);
            return nil;
        }
        if (error) *error = YXVideoError(YXVideoErrorKindBlocked, [@"Pixiv 作品信息返回错误：" stringByAppendingString:message]);
        return nil;
    }
    id body = YJNode(info, @"body");
    if (![body isKindOfClass:[NSDictionary class]]) {
        if (error) *error = YXVideoError(YXVideoErrorKindUnknown, @"Pixiv 作品信息返回异常");
        return nil;
    }
    if (YJInt(body, @"illustType") == 2) {
        if (error) *error = YXVideoError(YXVideoErrorKindUnsupported, @"Pixiv 动图（ugoira）需要合成 GIF，当前版本暂不支持");
        return nil;
    }
    NSString *title = YJStr(body, @"title");
    NSString *base = YXFileBase(title, [@"pixiv_" stringByAppendingString:identifier]);
    id pagesJSON = VGetJSON([NSString stringWithFormat:@"https://www.pixiv.net/ajax/illust/%@/pages", identifier], PixivHeaders(cookie, YES), @"Pixiv 原图列表", nil);
    NSMutableArray<NSString *> *urls = [NSMutableArray array];
    for (id page in YJArr(pagesJSON, @"body")) {
        NSString *u = YJStr(YJNode(page, @"urls"), @"original");
        if (u.length) [urls addObject:u];
    }
    if (urls.count == 0) {
        NSString *single = YJStr(YJNode(body, @"urls"), @"original");
        if (single.length) [urls addObject:single];
    }
    if (urls.count == 0) {
        if (error) *error = YXVideoError(YXVideoErrorKindNotFound, @"Pixiv 未返回任何可下载的原图");
        return nil;
    }
    NSMutableArray<YXVideoMedia *> *medias = [NSMutableArray array];
    for (NSUInteger i = 0; i < urls.count; i++) {
        NSString *url = urls[i];
        NSString *noQuery = [[url componentsSeparatedByString:@"?"] firstObject] ?: url;
        NSString *ext = [[[noQuery componentsSeparatedByString:@"."] lastObject] lowercaseString] ?: @"jpg";
        if (ext.length == 0 || ext.length > 4) ext = @"jpg";
        NSString *fileName = urls.count == 1 ? [NSString stringWithFormat:@"%@.%@", base, ext]
                                             : [NSString stringWithFormat:@"%@_%lu.%@", base, (unsigned long)(i + 1), ext];
        YXVideoMedia *m = [YXVideoMedia videoWithURL:url kind:YXVideoMediaKindImage fileName:fileName headers:PixivHeaders(cookie, NO)];
        m.quality = @"原图";
        [medias addObject:m];
    }
    long long timestamp = 0;
    NSString *createDate = YJStr(body, @"createDate");
    if (createDate.length) {
        NSISO8601DateFormatter *formatter = [NSISO8601DateFormatter new];
        NSDate *date = [formatter dateFromString:createDate];
        if (date) timestamp = (long long)date.timeIntervalSince1970;
    }
    YXVideoResult *result = [YXVideoResult new];
    result.platform = YXVideoPlatformPixiv;
    result.title = title;
    result.author = YJStr(body, @"userName");
    result.cover = urls.firstObject ?: @"";
    result.text = YXCleanHTML(YJStr(body, @"description"));
    result.timestamp = timestamp;
    result.url = [NSString stringWithFormat:@"https://www.pixiv.net/artworks/%@", identifier];
    result.medias = medias;
    return result;
}

#pragma mark - 登录态校验

static NSString * _Nullable BiliValidateCookie(NSString *cookie) {
    if (cookie.length == 0) return nil;
    id json = VGetJSON(@"https://api.bilibili.com/x/web-interface/nav", BiliHeaders(cookie), @"B站登录态校验", nil);
    if (!YJBool(YJNode(json, @"data"), @"isLogin")) return nil;
    return YJStr(YJNode(json, @"data"), @"uname");
}

/// 小红书登录态校验：必须拿到「已登录用户」的明确信息才算通过。
/// 小红书登录态校验 —— 按云析开源代码 XhsParser.validateCookie 原样移植：
/// 用桌面 UA 访问 https://www.xiaohongshu.com/explore（带 Cookie），看最终落地 URL 是否被重定向到登录页 / 验证码页：
/// 最终 URL 含 "/login"、"website-login"、"captcha" 任一 → 未登录（返回 nil）；没被拦住 → 已登录（返回 @""）。
/// （不调用 user/me 等额外接口，完全沿用云析的判断方式。）
static NSString * _Nullable XhsValidateCookie(NSString *cookie) {
    if (cookie.length == 0) return nil;
    NSDictionary *headers = @{
        @"User-Agent": YXUserAgentChrome,
        @"accept": @"text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8",
        @"Cookie": cookie,
    };
    YXResponse *r = [[YXHTTPClient shared] send:@"https://www.xiaohongshu.com/explore"
                                         method:@"GET"
                                       headers:headers
                                          body:nil
                               followRedirects:YES
                                       timeout:20
                                         error:nil];
    if (!r) return nil;
    NSString *final = r.finalURL.absoluteString ?: @"";
    if (final.length == 0) return nil;
    NSArray<NSString *> *loginMarkers = @[@"/login", @"website-login", @"captcha"];
    for (NSString *marker in loginMarkers) {
        if ([final containsString:marker]) return nil;
    }
    return @"";
}

static NSString * _Nullable PixivValidateCookie(NSString *cookie) {
    if (cookie.length == 0) return nil;
    YXResponse *r = [[YXHTTPClient shared] send:@"https://www.pixiv.net/dashboard/works" method:@"GET" headers:PixivHeaders(cookie, YES) body:nil followRedirects:NO timeout:20 error:nil];
    if (!r) return @"";
    if (!(r.status >= 300 && r.status < 400)) return @"";
    NSString *location = [r header:@"Location"] ?: @"";
    if ([location containsString:@"return_to="] || [location containsString:@"/login"] || [location containsString:@"accounts.pixiv.net"]) return nil;
    return @"";
}

NSString * _Nullable YXValidateVideoCookie(YXVideoPlatform platform, NSString *cookie) {
    NSString *ck = YXTrim(cookie);
    switch (platform) {
        case YXVideoPlatformBilibili: return BiliValidateCookie(ck);
        case YXVideoPlatformXhs: return XhsValidateCookie(ck);
        case YXVideoPlatformPixiv: return PixivValidateCookie(ck);
        default: return ck.length ? @"" : nil;
    }
}