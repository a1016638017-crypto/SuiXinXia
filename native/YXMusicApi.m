//
//  YXMusicApi.m
//  随心下 —— 本机内置音乐引擎实现
//  网易云：cloudsearch/pc 搜索、song/detail & playlist/detail & v1/album、enhance/player/url、song/lyric
//  QQ 音乐：client_search_cp 搜索、fcg_play_single_song / fcg_v8_playlist_cp、vkey.GetVkeyServer、fcg_query_lyric_new
//  酷我：search.kuwo.cn r.s 搜索（伪 JSON）、antiserver.kuwo.cn 取直链、m.kuwo.cn 歌词
//  酷狗：mobilecdn.kugou.com 搜索、m.kugou.com playInfo（受限自动换源到酷我）、krcs.kugou.com 歌词
//  咪咕：pd.musicapp.migu.cn 搜索与歌词、listen-url（需登录时自动换源到酷我）
//

#import "YXMusicApi.h"
#import "YXHTTP.h"
#import "YXMusicAccount.h"
#import "YXUI.h"

NSString *const kYXKeyMusicSources = @"musicSelectedSources";

static NSString *const kYXUA = @"Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1";

@implementation YXMusicApi

#pragma mark - 音源配置

+ (NSArray<NSDictionary<NSString *, NSString *> *> *)allSources {
    return @[
        @{@"id": @"netease", @"name": @"网易云"},
        @{@"id": @"qq",      @"name": @"QQ音乐"},
        @{@"id": @"kugou",   @"name": @"酷狗"},
        @{@"id": @"kuwo",    @"name": @"酷我"},
        @{@"id": @"migu",    @"name": @"咪咕"},
    ];
}

+ (NSArray<NSString *> *)defaultSourceIDs {
    return @[@"netease", @"qq", @"kugou", @"kuwo", @"migu"];
}

+ (NSArray<NSString *> *)selectedSourceIDs {
    NSArray *saved = [[NSUserDefaults standardUserDefaults] arrayForKey:kYXKeyMusicSources];
    if ([saved isKindOfClass:[NSArray class]] && saved.count > 0) {
        NSMutableArray *clean = [NSMutableArray array];
        NSSet *valid = [NSSet setWithArray:[[self allSources] valueForKey:@"id"]];
        for (id v in saved) {
            if ([v isKindOfClass:[NSString class]] && [valid containsObject:v] && ![clean containsObject:v]) [clean addObject:v];
        }
        if (clean.count > 0) {
            // 新版本新增的音源（如酷狗 / 咪咕）自动补进已保存的选择里
            NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
            NSArray *known = [ud arrayForKey:@"musicKnownSources"];
            NSMutableArray *merged = [clean mutableCopy];
            for (NSDictionary *item in [self allSources]) {
                NSString *sid = item[@"id"];
                if (![known containsObject:sid] && ![merged containsObject:sid]) [merged addObject:sid];
            }
            [ud setObject:[[self allSources] valueForKey:@"id"] forKey:@"musicKnownSources"];
            if (merged.count > 0) return merged;
        }
    }
    return [self defaultSourceIDs];
}

+ (void)setSelectedSourceIDs:(NSArray<NSString *> *)ids {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setObject:(ids ?: @[]) forKey:kYXKeyMusicSources];
    [ud setObject:[[self allSources] valueForKey:@"id"] forKey:@"musicKnownSources"];
}

+ (NSString *)sourceDisplayName:(NSString *)source {
    for (NSDictionary *item in [self allSources]) {
        if ([item[@"id"] isEqualToString:source ?: @""]) return item[@"name"];
    }
    return source.length ? source : @"音乐";
}

#pragma mark - 通用工具

+ (NSURL *)urlWithBase:(NSString *)base items:(NSArray<NSURLQueryItem *> *)items {
    NSURLComponents *comp = [NSURLComponents componentsWithString:base];
    if (items.count) comp.queryItems = items;
    return comp.URL;
}

+ (void)fetchURL:(NSURL *)url headers:(NSDictionary<NSString *, NSString *> *)headers completion:(void (^)(NSData *data, NSInteger status, NSString *error))completion {
    if (!url) { dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(nil, 0, @"链接地址无效"); }); return; }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.timeoutInterval = 20;
    [req setValue:kYXUA forHTTPHeaderField:@"User-Agent"];
    if (headers) {
        [headers enumerateKeysAndObjectsUsingBlock:^(NSString *k, NSString *v, BOOL *stop) {
            if ([k isKindOfClass:[NSString class]] && [v isKindOfClass:[NSString class]]) [req setValue:v forHTTPHeaderField:k];
        }];
    }
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSInteger status = [resp isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)resp).statusCode : 0;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err) { if (completion) completion(data, status, err.localizedDescription.length ? err.localizedDescription : @"网络错误"); return; }
            if (status < 200 || status >= 300) { if (completion) completion(data, status, [NSString stringWithFormat:@"HTTP %ld", (long)status]); return; }
            if (completion) completion(data, status, nil);
        });
    }] resume];
}

+ (id)jsonFromData:(NSData *)data {
    if (!data.length) return nil;
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
}

+ (NSString *)str:(id)v {
    if ([v isKindOfClass:[NSString class]]) return (NSString *)v;
    if ([v isKindOfClass:[NSNumber class]]) return [(NSNumber *)v stringValue];
    return @"";
}

+ (NSString *)decodeEntities:(NSString *)s {
    if (s.length == 0) return @"";
    NSString *r = s;
    r = [r stringByReplacingOccurrencesOfString:@"&nbsp;" withString:@" "];
    r = [r stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"];
    r = [r stringByReplacingOccurrencesOfString:@"&quot;" withString:@"\""];
    r = [r stringByReplacingOccurrencesOfString:@"&#39;" withString:@"'"];
    r = [r stringByReplacingOccurrencesOfString:@"&lt;" withString:@"<"];
    r = [r stringByReplacingOccurrencesOfString:@"&gt;" withString:@">"];
    NSRegularExpression *tag = [NSRegularExpression regularExpressionWithPattern:@"<[^>]+>" options:0 error:nil];
    r = [tag stringByReplacingMatchesInString:r options:0 range:NSMakeRange(0, r.length) withTemplate:@""];
    return [r stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

+ (NSString *)joinArtists:(NSArray *)artists key:(NSString *)key {
    NSMutableArray *names = [NSMutableArray array];
    for (id a in artists) {
        if (![a isKindOfClass:[NSDictionary class]]) continue;
        NSString *n = [self str:key.length ? a[key] : nil];
        if (n.length == 0) n = [self str:a[@"name"]];
        if (n.length) [names addObject:n];
    }
    return [names componentsJoinedByString:@" / "];
}

/// 统一歌曲字典：id / name / artist / album / duration / source / cover / is_vip / extra
+ (NSDictionary *)songWithID:(NSString *)sid name:(NSString *)name artist:(NSString *)artist album:(NSString *)album duration:(double)duration source:(NSString *)source cover:(NSString *)cover vip:(BOOL)vip extra:(NSDictionary *)extra {
    if (sid.length == 0) return nil;
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"id"] = sid;
    d[@"name"] = name.length ? name : @"未知歌曲";
    d[@"artist"] = artist.length ? artist : @"未知歌手";
    d[@"album"] = album ?: @"";
    d[@"duration"] = @((NSInteger)MAX(0, duration));
    d[@"source"] = source ?: @"";
    if (cover.length) d[@"cover"] = cover;
    d[@"is_vip"] = @(vip);
    d[@"extra"] = extra ?: @{};
    return d;
}

#pragma mark - 链接识别

+ (NSString *_Nullable)firstURLInText:(NSString *)text {
    if (text.length == 0) return nil;
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"https?://[^\\s，。！？、\"'<>]+" options:NSRegularExpressionCaseInsensitive error:nil];
    NSTextCheckingResult *m = [re firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    return m ? [text substringWithRange:m.range] : nil;
}

+ (BOOL)isMusicLinkURL:(NSString *)urlString {
    if (urlString.length == 0) return NO;
    NSString *host = [[NSURL URLWithString:urlString].host lowercaseString] ?: @"";
    if (host.length == 0) return NO;
    NSArray *hosts = @[@"music.163.com", @"163cn.tv", @"y.qq.com", @"c.y.qq.com", @"i.y.qq.com", @"kuwo.cn", @"kugou.com", @"migu.cn", @"qishui.douyin.com", @"5sing.kugou.com", @"spotify.com", @"music.apple.com"];
    for (NSString *h in hosts) {
        if ([host isEqualToString:h] || [host hasSuffix:[@"." stringByAppendingString:h]]) return YES;
    }
    return NO;
}

#pragma mark - 搜索入口

+ (void)searchKeyword:(NSString *)keyword
              sources:(NSArray<NSString *> *)sources
           completion:(void (^)(NSDictionary *_Nullable result, NSString *_Nullable error))completion {
    NSString *q = [keyword stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (q.length == 0) { if (completion) completion(nil, @"请输入歌名或歌手"); return; }
    // 输入里带音乐链接：直接按链接解析
    NSString *link = [self firstURLInText:q];
    if (link.length && [self isMusicLinkURL:link]) {
        [self parseMusicLink:link completion:^(NSArray<NSDictionary *> *songs, NSString *title, NSString *error) {
            if (error.length) { if (completion) completion(nil, error); return; }
            if (completion) completion(@{@"type": @"playlist", @"songs": songs ?: @[], @"playlist": @{@"name": title ?: @"分享结果"}}, nil);
        }];
        return;
    }
    NSArray<NSString *> *srcs = sources.count ? sources : [self selectedSourceIDs];
    if (srcs.count == 0) { if (completion) completion(nil, @"请至少选择一个音源"); return; }

    NSMutableArray<NSDictionary *> *buckets = [NSMutableArray array];
    for (NSString *s in srcs) [buckets addObject:[NSMutableDictionary dictionaryWithDictionary:@{@"source": s, @"songs": [NSMutableArray array]}]];
    NSMutableDictionary *errors = [NSMutableDictionary dictionary];
    dispatch_group_t group = dispatch_group_create();
    for (NSUInteger i = 0; i < srcs.count; i++) {
        NSString *src = srcs[i];
        NSMutableDictionary *bucket = (NSMutableDictionary *)buckets[i];
        dispatch_group_enter(group);
        void (^done)(NSArray *, NSString *) = ^(NSArray *songs, NSString *err) {
            if (songs.count) [(NSMutableArray *)bucket[@"songs"] addObjectsFromArray:songs];
            if (err.length) errors[src] = err;
            dispatch_group_leave(group);
        };
        if ([src isEqualToString:@"netease"]) [self searchNetease:q completion:done];
        else if ([src isEqualToString:@"qq"]) [self searchQQ:q completion:done];
        else if ([src isEqualToString:@"kuwo"]) [self searchKuwo:q completion:done];
        else if ([src isEqualToString:@"kugou"]) [self searchKugou:q completion:done];
        else if ([src isEqualToString:@"migu"]) [self searchMigu:q completion:done];
        else done(@[], @"暂不支持该音源");
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        NSMutableArray *merged = [NSMutableArray array];
        for (NSDictionary *b in buckets) [merged addObjectsFromArray:b[@"songs"]];
        if (merged.count == 0 && errors.count > 0) {
            NSArray *msgs = [errors allValues];
            if (completion) completion(nil, msgs.count ? [msgs componentsJoinedByString:@"；"] : @"搜索失败");
            return;
        }
        if (completion) completion(@{@"type": @"song", @"songs": merged, @"errors": errors}, nil);
    });
}

#pragma mark - 网易云

+ (void)searchNetease:(NSString *)q completion:(void (^)(NSArray *songs, NSString *error))completion {
    NSURL *url = [self urlWithBase:@"https://music.163.com/api/cloudsearch/pc" items:@[
        [NSURLQueryItem queryItemWithName:@"s" value:q],
        [NSURLQueryItem queryItemWithName:@"type" value:@"1"],
        [NSURLQueryItem queryItemWithName:@"limit" value:@"20"],
        [NSURLQueryItem queryItemWithName:@"offset" value:@"0"],
    ]];
    [self fetchURL:url headers:@{@"Referer": @"https://music.163.com/"} completion:^(NSData *data, NSInteger status, NSString *error) {
        if (error.length) { completion(nil, error); return; }
        NSDictionary *json = [self jsonFromData:data];
        NSArray *list = [json[@"result"][@"songs"] isKindOfClass:[NSArray class]] ? json[@"result"][@"songs"] : nil;
        NSMutableArray *songs = [NSMutableArray array];
        for (NSDictionary *s in list) {
            if (![s isKindOfClass:[NSDictionary class]]) continue;
            NSString *sid = [self str:s[@"id"]];
            NSArray *ar = [s[@"ar"] isKindOfClass:[NSArray class]] ? s[@"ar"] : nil;
            if (!ar) ar = [s[@"artists"] isKindOfClass:[NSArray class]] ? s[@"artists"] : @[];
            NSDictionary *al = [s[@"al"] isKindOfClass:[NSDictionary class]] ? s[@"al"] : ([s[@"album"] isKindOfClass:[NSDictionary class]] ? s[@"album"] : @{});
            NSString *cover = [self str:al[@"picUrl"]];
            double durMs = [s[@"dt"] isKindOfClass:[NSNumber class]] ? [s[@"dt"] doubleValue] : ([s[@"duration"] isKindOfClass:[NSNumber class]] ? [s[@"duration"] doubleValue] : 0);
            NSInteger fee = [s[@"fee"] isKindOfClass:[NSNumber class]] ? [s[@"fee"] integerValue] : 0;
            BOOL vip = (fee == 1 || fee == 4);
            NSDictionary *song = [self songWithID:sid name:[self str:s[@"name"]] artist:[self joinArtists:ar key:nil] album:[self str:al[@"name"]] duration:durMs / 1000.0 source:@"netease" cover:cover vip:vip extra:@{@"id": sid}];
            if (song) [songs addObject:song];
        }
        completion(songs, nil);
    }];
}

/// 网易云旧结构歌曲映射（song/detail、album、playlist tracks）
+ (NSDictionary *)neteaseOldSong:(NSDictionary *)s fallbackAlbum:(NSDictionary *)fallbackAlbum {
    NSArray *ar = [s[@"artists"] isKindOfClass:[NSArray class]] ? s[@"artists"] : @[];
    NSDictionary *al = [s[@"album"] isKindOfClass:[NSDictionary class]] ? s[@"album"] : (fallbackAlbum ?: @{});
    NSString *cover = [self str:al[@"picUrl"]];
    double durMs = [s[@"duration"] isKindOfClass:[NSNumber class]] ? [s[@"duration"] doubleValue] : 0;
    NSInteger fee = [s[@"fee"] isKindOfClass:[NSNumber class]] ? [s[@"fee"] integerValue] : 0;
    BOOL vip = (fee == 1 || fee == 4);
    NSString *sid = [self str:s[@"id"]];
    return [self songWithID:sid name:[self str:s[@"name"]] artist:[self joinArtists:ar key:@"name"] album:[self str:al[@"name"]] duration:durMs / 1000.0 source:@"netease" cover:cover vip:vip extra:@{@"id": sid}];
}

+ (void)neteasePlayURLForID:(NSString *)sid completion:(void (^)(NSString *urlString, NSString *error))completion {
    [self neteasePlayTry:sid br:320000 completion:^(NSString *u, NSString *e) {
        if (u.length) { completion(u, nil); return; }
        [self neteasePlayTry:sid br:128000 completion:completion];
    }];
}

+ (void)neteasePlayTry:(NSString *)sid br:(NSInteger)br completion:(void (^)(NSString *urlString, NSString *error))completion {
    NSString *ids = [NSString stringWithFormat:@"[%@]", sid];
    NSURL *url = [self urlWithBase:@"https://music.163.com/api/song/enhance/player/url" items:@[
        [NSURLQueryItem queryItemWithName:@"ids" value:ids],
        [NSURLQueryItem queryItemWithName:@"br" value:[NSString stringWithFormat:@"%ld", (long)br]],
    ]];
    NSMutableDictionary *headers = [NSMutableDictionary dictionaryWithDictionary:@{@"Referer": @"https://music.163.com/"}];
    NSString *cookie = YXMusicAccountCookie(@"netease");
    if (cookie.length) headers[@"Cookie"] = cookie;
    [self fetchURL:url headers:headers completion:^(NSData *data, NSInteger status, NSString *error) {
        if (error.length) { completion(nil, error); return; }
        NSDictionary *json = [self jsonFromData:data];
        NSArray *arr = [json[@"data"] isKindOfClass:[NSArray class]] ? json[@"data"] : nil;
        NSDictionary *first = arr.count ? arr[0] : nil;
        NSString *u = [[self str:first[@"url"]] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        completion(u.length ? u : nil, nil);
    }];
}

+ (void)neteaseLyricForID:(NSString *)sid completion:(void (^)(NSString *lrc))completion {
    NSURL *url = [self urlWithBase:@"https://music.163.com/api/song/lyric" items:@[
        [NSURLQueryItem queryItemWithName:@"id" value:sid],
        [NSURLQueryItem queryItemWithName:@"lv" value:@"1"],
        [NSURLQueryItem queryItemWithName:@"kv" value:@"1"],
        [NSURLQueryItem queryItemWithName:@"tv" value:@"-1"],
    ]];
    [self fetchURL:url headers:@{@"Referer": @"https://music.163.com/"} completion:^(NSData *data, NSInteger status, NSString *error) {
        if (error.length) { completion(nil); return; }
        NSDictionary *json = [self jsonFromData:data];
        completion([self str:json[@"lrc"][@"lyric"]]);
    }];
}

#pragma mark - QQ 音乐

+ (NSString *)qqRandomHex36 {
    static const char *chars = "0123456789abcdef";
    char buf[37];
    for (int i = 0; i < 36; i++) buf[i] = chars[arc4random_uniform(16)];
    buf[36] = '\0';
    return [NSString stringWithUTF8String:buf];
}

+ (void)searchQQ:(NSString *)q completion:(void (^)(NSArray *songs, NSString *error))completion {
    // 旧版 c.y.qq.com/soso/fcgi-bin/client_search_cp 已返回 HTTP 500；
    // 改用官方 musicu.fcg 的 DoSearchForQQMusicMobile（匿名可用）。
    // 关键：每次请求必须带新的随机 QIMEI36，固定值会被风控返回 code=0 但空列表。
    NSString *module = @"music.search.SearchCgiService";
    NSString *method = @"DoSearchForQQMusicMobile";
    NSString *nodeKey = [NSString stringWithFormat:@"%@.%@", module, method];
    NSString *q36 = [self qqRandomHex36];
    NSString *uid = [NSString stringWithFormat:@"%u", arc4random_uniform(900000000u) + 100000000u];
    unsigned long long searchid =
        (unsigned long long)(1 + arc4random_uniform(20)) * 18014398509481984ULL +
        (unsigned long long)arc4random_uniform(4194304u) * 4294967296ULL +
        (unsigned long long)((long long)([[NSDate date] timeIntervalSince1970] * 1000.0) % 86400000LL);
    NSDictionary *payload = @{
        @"comm": @{
            @"cv": @13020508,
            @"v": @13020508,
            @"QIMEI36": q36,
            @"ct": @"11",
            @"tmeAppID": @"qqmusic",
            @"format": @"json",
            @"inCharset": @"utf-8",
            @"outCharset": @"utf-8",
            @"uid": uid,
        },
        nodeKey: @{
            @"module": module,
            @"method": method,
            @"param": @{
                @"searchid": [NSString stringWithFormat:@"%llu", searchid],
                @"query": q ?: @"",
                @"search_type": @0,
                @"num_per_page": @20,
                @"page_num": @1,
                @"highlight": @1,
                @"grp": @1,
            },
        },
    };
    NSData *body = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    NSURL *url = [NSURL URLWithString:@"https://u.y.qq.com/cgi-bin/musicu.fcg"];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url
                                                       cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                   timeoutInterval:15];
    req.HTTPMethod = @"POST";
    req.HTTPBody = body;
    [req setValue:kYXUA forHTTPHeaderField:@"User-Agent"];
    [req setValue:@"https://y.qq.com/" forHTTPHeaderField:@"Referer"];
    [req setValue:@"https://y.qq.com" forHTTPHeaderField:@"Origin"];
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];

    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSInteger status = [resp isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)resp).statusCode : 0;
        NSDictionary *json = [self jsonFromData:data];
        NSDictionary *node = [json[nodeKey] isKindOfClass:[NSDictionary class]] ? json[nodeKey] : nil;
        NSDictionary *bodyDict = [node[@"data"][@"body"] isKindOfClass:[NSDictionary class]] ? node[@"data"][@"body"] : nil;
        NSArray *list = [bodyDict[@"item_song"] isKindOfClass:[NSArray class]] ? bodyDict[@"item_song"] : nil;

        NSMutableArray *songs = [NSMutableArray array];
        for (NSDictionary *s in list) {
            if (![s isKindOfClass:[NSDictionary class]]) continue;
            NSString *mid = [self str:s[@"mid"]];
            if (mid.length == 0) continue;
            NSString *rawName = [self str:s[@"title"]];
            if (rawName.length == 0) rawName = [self str:s[@"name"]];
            NSString *name = [self decodeEntities:rawName];
            NSArray *singers = [s[@"singer"] isKindOfClass:[NSArray class]] ? s[@"singer"] : @[];
            NSString *artist = [self decodeEntities:[self joinArtists:singers key:@"name"]];
            NSDictionary *albumDict = [s[@"album"] isKindOfClass:[NSDictionary class]] ? s[@"album"] : @{};
            NSString *albumRaw = [self str:albumDict[@"name"]];
            if (albumRaw.length == 0) albumRaw = [self str:albumDict[@"title"]];
            NSString *album = [self decodeEntities:albumRaw];
            NSString *albumMid = [self str:albumDict[@"mid"]];
            NSString *cover = albumMid.length ? [NSString stringWithFormat:@"https://y.gtimg.cn/music/photo_new/T002R300x300M000%@.jpg", albumMid] : @"";
            double interval = [s[@"interval"] isKindOfClass:[NSNumber class]] ? [s[@"interval"] doubleValue] : 0;
            NSDictionary *pay = [s[@"pay"] isKindOfClass:[NSDictionary class]] ? s[@"pay"] : @{};
            NSInteger payplay = [pay[@"pay_play"] isKindOfClass:[NSNumber class]] ? [pay[@"pay_play"] integerValue] : 0;
            NSDictionary *song = [self songWithID:mid name:name artist:artist album:album duration:interval source:@"qq" cover:cover vip:(payplay == 1) extra:@{@"songmid": mid}];
            if (song) [songs addObject:song];
        }

        if (!err && status >= 200 && status < 300 && songs.count > 0) {
            dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(songs, nil); });
            return;
        }
        // 新接口被限流 / 空结果时，用仍可用的 smartbox 搜索兜底（最多 4 条）
        [self searchQQSmartboxFallback:q completion:completion];
    }] resume];
}

+ (void)searchQQSmartboxFallback:(NSString *)q completion:(void (^)(NSArray *songs, NSString *error))completion {
    NSURL *url = [self urlWithBase:@"https://c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg" items:@[
        [NSURLQueryItem queryItemWithName:@"key" value:q ?: @""],
        [NSURLQueryItem queryItemWithName:@"format" value:@"json"],
        [NSURLQueryItem queryItemWithName:@"inCharset" value:@"utf8"],
        [NSURLQueryItem queryItemWithName:@"outCharset" value:@"utf-8"],
        [NSURLQueryItem queryItemWithName:@"platform" value:@"yqq"],
    ]];
    [self fetchURL:url headers:@{@"Referer": @"https://y.qq.com/"} completion:^(NSData *data, NSInteger status, NSString *error) {
        NSDictionary *json = [self jsonFromData:data];
        NSArray *list = [json[@"data"][@"song"][@"itemlist"] isKindOfClass:[NSArray class]] ? json[@"data"][@"song"][@"itemlist"] : nil;
        NSMutableArray *songs = [NSMutableArray array];
        for (NSDictionary *s in list) {
            if (![s isKindOfClass:[NSDictionary class]]) continue;
            NSString *mid = [self str:s[@"mid"]];
            if (mid.length == 0) continue;
            NSString *name = [self decodeEntities:[self str:s[@"name"]]];
            NSString *artist = [self decodeEntities:[self str:s[@"singer"]]];
            NSDictionary *song = [self songWithID:mid name:name artist:artist album:@"" duration:0 source:@"qq" cover:@"" vip:NO extra:@{@"songmid": mid}];
            if (song) [songs addObject:song];
        }
        if (songs.count > 0) { if (completion) completion(songs, nil); return; }
        if (completion) completion(nil, @"QQ 音乐搜索暂时不可用，请稍后再试");
    }];
}

+ (void)qqLyricForMid:(NSString *)mid completion:(void (^)(NSString *lrc))completion {
    NSURL *url = [self urlWithBase:@"https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg" items:@[
        [NSURLQueryItem queryItemWithName:@"songmid" value:mid],
        [NSURLQueryItem queryItemWithName:@"format" value:@"json"],
        [NSURLQueryItem queryItemWithName:@"nobase64" value:@"1"],
    ]];
    [self fetchURL:url headers:@{@"Referer": @"https://y.qq.com/"} completion:^(NSData *data, NSInteger status, NSString *error) {
        if (error.length) { completion(nil); return; }
        NSDictionary *json = [self jsonFromData:data];
        completion([self str:json[@"lyric"]]);
    }];
}

+ (NSString *)qqUINFromCookie:(NSString *)cookie {
    if (cookie.length == 0) return @"0";
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"(?:^|;)\\s*(?:uin|p_uin|luin)=o?(\\d+)" options:NSRegularExpressionCaseInsensitive error:nil];
    NSTextCheckingResult *m = [re firstMatchInString:cookie options:0 range:NSMakeRange(0, cookie.length)];
    if (m && m.numberOfRanges > 1) {
        NSString *uin = [cookie substringWithRange:[m rangeAtIndex:1]];
        if (uin.length) return uin;
    }
    return @"0";
}

+ (void)qqPlayURLForMid:(NSString *)mid completion:(void (^)(NSString *urlString, NSString *error))completion {
    NSString *cookie = YXMusicAccountCookie(@"qq");
    NSString *uin = [self qqUINFromCookie:cookie];
    id payload = @{
        @"req_0": @{
            @"module": @"vkey.GetVkeyServer",
            @"method": @"CgiGetVkey",
            @"param": @{@"guid": @"10000", @"songmid": @[mid ?: @""], @"songtype": @[@0], @"uin": uin, @"loginflag": @1, @"platform": @"20"},
        },
        @"comm": @{@"uin": @([uin longLongValue]), @"format": @"json", @"ct": @24, @"cv": @0},
    };
    NSData *pd = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    NSString *dataStr = [[NSString alloc] initWithData:pd encoding:NSUTF8StringEncoding] ?: @"{}";
    NSURL *url = [self urlWithBase:@"https://u.y.qq.com/cgi-bin/musicu.fcg" items:@[[NSURLQueryItem queryItemWithName:@"data" value:dataStr]]];
    NSMutableDictionary *qHeaders = [NSMutableDictionary dictionaryWithDictionary:@{@"Referer": @"https://y.qq.com/"}];
    if (cookie.length) qHeaders[@"Cookie"] = cookie;
    [self fetchURL:url headers:qHeaders completion:^(NSData *data, NSInteger status, NSString *error) {
        if (error.length) { completion(nil, error); return; }
        NSDictionary *json = [self jsonFromData:data];
        NSDictionary *req = [json[@"req_0"] isKindOfClass:[NSDictionary class]] ? json[@"req_0"] : @{};
        NSDictionary *d = [req[@"data"] isKindOfClass:[NSDictionary class]] ? req[@"data"] : @{};
        NSArray *infos = [d[@"midurlinfo"] isKindOfClass:[NSArray class]] ? d[@"midurlinfo"] : @[];
        NSDictionary *info = infos.count ? infos[0] : @{};
        NSString *purl = [self str:info[@"purl"]];
        NSArray *sip = [d[@"sip"] isKindOfClass:[NSArray class]] ? d[@"sip"] : @[];
        NSString *base = sip.count ? [self str:sip[0]] : @"";
        if (purl.length && base.length) { completion([base stringByAppendingString:purl], nil); return; }
        completion(nil, nil); // 需要 VIP / 未登录：留给自动换源
    }];
}

#pragma mark - 酷狗

+ (void)searchKugou:(NSString *)q completion:(void (^)(NSArray *songs, NSString *error))completion {
    NSURL *url = [self urlWithBase:@"http://mobilecdn.kugou.com/api/v3/search/song" items:@[
        [NSURLQueryItem queryItemWithName:@"format" value:@"json"],
        [NSURLQueryItem queryItemWithName:@"keyword" value:q],
        [NSURLQueryItem queryItemWithName:@"page" value:@"1"],
        [NSURLQueryItem queryItemWithName:@"pagesize" value:@"20"],
        [NSURLQueryItem queryItemWithName:@"showtype" value:@"1"],
    ]];
    [self fetchURL:url headers:@{@"User-Agent": @"Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)", @"Referer": @"https://m.kugou.com/"} completion:^(NSData *data, NSInteger status, NSString *error) {
        if (error.length) { completion(nil, error); return; }
        NSDictionary *json = [self jsonFromData:data];
        NSArray *list = [json[@"data"][@"info"] isKindOfClass:[NSArray class]] ? json[@"data"][@"info"] : nil;
        NSMutableArray *songs = [NSMutableArray array];
        for (NSDictionary *s in list) {
            if (![s isKindOfClass:[NSDictionary class]]) continue;
            NSString *hash = [self str:s[@"hash"]];
            if (hash.length == 0) continue;
            NSString *name = [self decodeEntities:[self str:s[@"songname"]]];
            NSString *artist = [self decodeEntities:[self str:s[@"singername"]]];
            NSString *album = [self decodeEntities:[self str:s[@"album_name"]]];
            double duration = [s[@"duration"] doubleValue];
            if (duration > 10000) duration /= 1000.0;
            NSInteger payType = [s[@"pay_type"] isKindOfClass:[NSNumber class]] ? [s[@"pay_type"] integerValue] : 0;
            NSString *albumId = [self str:s[@"album_id"]];
            NSMutableDictionary *extra = [NSMutableDictionary dictionary];
            extra[@"hash"] = hash;
            if (albumId.length) extra[@"album_id"] = albumId;
            NSString *albumAudioId = [self str:s[@"album_audio_id"]];
            if (albumAudioId.length) extra[@"album_audio_id"] = albumAudioId;
            NSDictionary *song = [self songWithID:hash name:name artist:artist album:album duration:duration source:@"kugou" cover:@"" vip:(payType == 3) extra:extra];
            if (song) [songs addObject:song];
        }
        completion(songs, nil);
    }];
}

+ (void)kugouPlayURLForHash:(NSString *)hash completion:(void (^)(NSString *urlString, NSString *error))completion {
    if (hash.length == 0) { completion(nil, @"缺少酷狗歌曲 hash"); return; }
    NSURL *url = [self urlWithBase:@"https://m.kugou.com/app/i/getSongInfo.php" items:@[
        [NSURLQueryItem queryItemWithName:@"cmd" value:@"playInfo"],
        [NSURLQueryItem queryItemWithName:@"hash" value:hash],
    ]];
    NSMutableDictionary *headers = [NSMutableDictionary dictionaryWithDictionary:@{@"Referer": @"https://m.kugou.com/"}];
    NSString *cookie = YXMusicAccountCookie(@"kugou");
    if (cookie.length) headers[@"Cookie"] = cookie;
    [self fetchURL:url headers:headers completion:^(NSData *data, NSInteger status, NSString *error) {
        if (error.length) { completion(nil, error); return; }
        NSDictionary *json = [self jsonFromData:data];
        NSString *u = [[self str:json[@"url"]] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        completion(u.length ? u : nil, u.length ? nil : @"酷狗该歌曲需要登录 / VIP");
    }];
}

+ (void)kugouLyricForHash:(NSString *)hash durationMs:(double)durationMs completion:(void (^)(NSString *lrc))completion {
    NSURL *url = [self urlWithBase:@"https://krcs.kugou.com/search" items:@[
        [NSURLQueryItem queryItemWithName:@"ver" value:@"1"],
        [NSURLQueryItem queryItemWithName:@"client" value:@"mobi"],
        [NSURLQueryItem queryItemWithName:@"man" value:@"yes"],
        [NSURLQueryItem queryItemWithName:@"hash" value:hash ?: @""],
        [NSURLQueryItem queryItemWithName:@"duration" value:[NSString stringWithFormat:@"%.0f", durationMs]],
    ]];
    [self fetchURL:url headers:nil completion:^(NSData *data, NSInteger status, NSString *error) {
        if (error.length) { completion(nil); return; }
        NSDictionary *json = [self jsonFromData:data];
        NSArray *cands = [json[@"candidates"] isKindOfClass:[NSArray class]] ? json[@"candidates"] : @[];
        NSDictionary *c = cands.count ? cands[0] : nil;
        NSString *cid = [self str:c[@"id"]];
        NSString *key = [self str:c[@"accesskey"]];
        if (cid.length == 0 || key.length == 0) { completion(nil); return; }
        NSURL *dl = [self urlWithBase:@"https://lyrics.kugou.com/download" items:@[
            [NSURLQueryItem queryItemWithName:@"ver" value:@"1"],
            [NSURLQueryItem queryItemWithName:@"client" value:@"pc"],
            [NSURLQueryItem queryItemWithName:@"id" value:cid],
            [NSURLQueryItem queryItemWithName:@"accesskey" value:key],
            [NSURLQueryItem queryItemWithName:@"fmt" value:@"lrc"],
            [NSURLQueryItem queryItemWithName:@"charset" value:@"utf8"],
        ]];
        [self fetchURL:dl headers:nil completion:^(NSData *data2, NSInteger status2, NSString *error2) {
            if (error2.length) { completion(nil); return; }
            NSDictionary *j2 = [self jsonFromData:data2];
            NSString *b64 = [self str:j2[@"content"]];
            if (b64.length == 0) { completion(nil); return; }
            NSData *raw = [[NSData alloc] initWithBase64EncodedString:b64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
            NSString *lrc = raw.length ? [[NSString alloc] initWithData:raw encoding:NSUTF8StringEncoding] : nil;
            completion(lrc.length ? lrc : nil);
        }];
    }];
}

#pragma mark - 咪咕

+ (NSDictionary *)miguHeaders {
    return @{
        @"ua": @"Android_migu",
        @"version": @"6.8.0",
        @"channel": @"0146951",
        @"Referer": @"https://music.migu.cn/",
        @"User-Agent": @"Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36",
    };
}

+ (void)searchMigu:(NSString *)q completion:(void (^)(NSArray *songs, NSString *error))completion {
    NSString *sw = @"{\"song\":1,\"album\":0,\"singer\":0,\"tagSong\":0,\"mvSong\":0,\"songlist\":0,\"bestShow\":1}";
    NSURL *url = [self urlWithBase:@"https://pd.musicapp.migu.cn/MIGUM3.0/v1.0/content/search_all.do" items:@[
        [NSURLQueryItem queryItemWithName:@"text" value:q],
        [NSURLQueryItem queryItemWithName:@"pageNo" value:@"1"],
        [NSURLQueryItem queryItemWithName:@"pageSize" value:@"20"],
        [NSURLQueryItem queryItemWithName:@"searchSwitch" value:sw],
    ]];
    [self fetchURL:url headers:[self miguHeaders] completion:^(NSData *data, NSInteger status, NSString *error) {
        if (error.length) { completion(nil, error); return; }
        NSDictionary *json = [self jsonFromData:data];
        NSArray *list = [json[@"songResultData"][@"result"] isKindOfClass:[NSArray class]] ? json[@"songResultData"][@"result"] : nil;
        NSMutableArray *songs = [NSMutableArray array];
        for (NSDictionary *s in list) {
            if (![s isKindOfClass:[NSDictionary class]]) continue;
            NSString *sid = [self str:s[@"id"]];
            NSString *contentId = [self str:s[@"contentId"]];
            if (sid.length == 0 && contentId.length == 0) continue;
            NSString *name = [self decodeEntities:[self str:s[@"name"]]];
            NSString *artist = [self joinArtists:(s[@"singers"] ?: @[]) key:@"name"];
            NSArray *albums = [s[@"albums"] isKindOfClass:[NSArray class]] ? s[@"albums"] : @[];
            NSDictionary *al = albums.count && [albums[0] isKindOfClass:[NSDictionary class]] ? albums[0] : @{};
            NSString *album = [self str:al[@"name"]];
            NSString *cover = @"";
            NSArray *imgs = [s[@"imgItems"] isKindOfClass:[NSArray class]] ? s[@"imgItems"] : @[];
            for (NSDictionary *im in imgs) {
                if (![im isKindOfClass:[NSDictionary class]]) continue;
                NSString *u = [self str:im[@"img"]];
                if (u.length == 0) continue;
                if (cover.length == 0 || [[self str:im[@"imgSizeType"]] isEqualToString:@"03"]) cover = u;
            }
            BOOL vip = [s[@"vipType"] isKindOfClass:[NSNumber class]] && [s[@"vipType"] integerValue] > 0;
            if (!vip) {
                NSArray *tags = [s[@"tags"] isKindOfClass:[NSArray class]] ? s[@"tags"] : @[];
                for (id tag in tags) {
                    if ([tag isKindOfClass:[NSString class]] && [[(NSString *)tag lowercaseString] containsString:@"vip"]) { vip = YES; break; }
                }
            }
            NSMutableDictionary *extra = [NSMutableDictionary dictionary];
            if (contentId.length) extra[@"contentId"] = contentId;
            NSString *copyrightId = [self str:s[@"copyrightId"]];
            if (copyrightId.length) extra[@"copyrightId"] = copyrightId;
            if (sid.length) extra[@"songId"] = sid;
            NSString *lyricUrl = [self str:s[@"lyricUrl"]];
            if (lyricUrl.length) extra[@"lyricUrl"] = lyricUrl;
            NSString *keyID = contentId.length ? contentId : sid;
            NSDictionary *song = [self songWithID:keyID name:name artist:artist album:album duration:0 source:@"migu" cover:cover vip:vip extra:extra];
            if (song) [songs addObject:song];
        }
        completion(songs, nil);
    }];
}

+ (void)miguPlayURLForSong:(NSDictionary *)song completion:(void (^)(NSString *urlString, NSString *error))completion {
    NSString *contentId = [self str:song[@"extra"][@"contentId"]];
    if (contentId.length == 0) contentId = [self str:song[@"id"]];
    NSString *copyrightId = [self str:song[@"extra"][@"copyrightId"]];
    NSString *songId = [self str:song[@"extra"][@"songId"]];
    NSMutableArray *items = [NSMutableArray arrayWithArray:@[
        [NSURLQueryItem queryItemWithName:@"netType" value:@"01"],
        [NSURLQueryItem queryItemWithName:@"resourceType" value:@"2"],
        [NSURLQueryItem queryItemWithName:@"contentId" value:contentId ?: @""],
        [NSURLQueryItem queryItemWithName:@"toneFlag" value:@"HQ"],
    ]];
    if (copyrightId.length) [items addObject:[NSURLQueryItem queryItemWithName:@"copyrightId" value:copyrightId]];
    if (songId.length) [items addObject:[NSURLQueryItem queryItemWithName:@"songId" value:songId]];
    NSURL *url = [self urlWithBase:@"https://c.musicapp.migu.cn/MIGUM2.0/v2.1/content/listen-url" items:items];
    NSMutableDictionary *mHeaders = [[self miguHeaders] mutableCopy];
    NSString *cookie = YXMusicAccountCookie(@"migu");
    if (cookie.length) mHeaders[@"Cookie"] = cookie;
    [self fetchURL:url headers:mHeaders completion:^(NSData *data, NSInteger status, NSString *error) {
        if (error.length) { completion(nil, error); return; }
        NSDictionary *json = [self jsonFromData:data];
        NSString *u = [self str:json[@"data"][@"url"]];
        if (u.length == 0) {
            NSString *dialog = [self str:json[@"data"][@"dialogInfo"][@"text"]];
            completion(nil, dialog.length ? dialog : @"咪咕该歌曲需要登录 / 会员");
            return;
        }
        completion(u, nil);
    }];
}

#pragma mark - 酷我

+ (void)searchKuwo:(NSString *)q completion:(void (^)(NSArray *songs, NSString *error))completion {
    NSURL *url = [self urlWithBase:@"https://search.kuwo.cn/r.s" items:@[
        [NSURLQueryItem queryItemWithName:@"all" value:q],
        [NSURLQueryItem queryItemWithName:@"ft" value:@"music"],
        [NSURLQueryItem queryItemWithName:@"itemset" value:@"web_2013"],
        [NSURLQueryItem queryItemWithName:@"client" value:@"kt"],
        [NSURLQueryItem queryItemWithName:@"pn" value:@"0"],
        [NSURLQueryItem queryItemWithName:@"rn" value:@"20"],
        [NSURLQueryItem queryItemWithName:@"rformat" value:@"json"],
        [NSURLQueryItem queryItemWithName:@"encoding" value:@"utf8"],
    ]];
    [self fetchURL:url headers:@{@"Referer": @"https://www.kuwo.cn/"} completion:^(NSData *data, NSInteger status, NSString *error) {
        if (error.length) { completion(nil, error); return; }
        NSString *txt = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        if (txt.length == 0) txt = [[NSString alloc] initWithData:data encoding:CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000)];
        NSArray *songs = [self parseKuwoList:txt];
        completion(songs, nil);
    }];
}

/// 解析酷我 r.s 的伪 JSON（单引号 key/value，abslist 为歌曲数组）
+ (NSArray<NSDictionary *> *)parseKuwoList:(NSString *)txt {
    NSMutableArray *songs = [NSMutableArray array];
    if (txt.length == 0) return songs;
    NSRange listRange = [txt rangeOfString:@"'abslist':["];
    if (listRange.location == NSNotFound) return songs;
    NSUInteger start = NSMaxRange(listRange);
    NSRange tail = [txt rangeOfString:@"]" options:0 range:NSMakeRange(start, txt.length - start)];
    NSString *body = tail.location != NSNotFound ? [txt substringWithRange:NSMakeRange(start, tail.location - start)] : [txt substringFromIndex:start];
    NSArray *chunks = [body componentsSeparatedByString:@"},{"];
    for (NSString *rawChunk in chunks) {
        NSString *chunk = rawChunk;
        if ([chunk hasPrefix:@"{"]) chunk = [chunk substringFromIndex:1];
        if ([chunk hasSuffix:@"}"]) chunk = [chunk substringToIndex:chunk.length - 1];
        NSString *(^field)(NSString *) = ^(NSString *key) {
            NSString *pat = [NSString stringWithFormat:@"'%@':'([^']*)'", key];
            NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pat options:0 error:nil];
            NSTextCheckingResult *m = [re firstMatchInString:chunk options:0 range:NSMakeRange(0, chunk.length)];
            if (!m || m.numberOfRanges < 2) return @"";
            return [chunk substringWithRange:[m rangeAtIndex:1]];
        };
        NSString *ridField = field(@"MUSICRID");
        if (![ridField hasPrefix:@"MUSIC_"]) continue;
        NSString *rid = [ridField substringFromIndex:6];
        NSString *name = [self decodeEntities:field(@"NAME")];
        if (name.length == 0) name = [self decodeEntities:field(@"SONGNAME")];
        NSString *artist = [self decodeEntities:field(@"ARTIST")];
        NSString *album = [self decodeEntities:field(@"ALBUM")];
        double duration = [field(@"DURATION") doubleValue];
        NSString *coverShort = field(@"web_albumpic_short");
        NSString *cover = coverShort.length ? [NSString stringWithFormat:@"https://img4.kuwo.cn/star/albumcover/300/%@", coverShort] : @"";
        NSString *rk = [NSString stringWithFormat:@"MUSIC_%@", rid];
        NSDictionary *song = [self songWithID:rid name:name artist:artist album:album duration:duration source:@"kuwo" cover:cover vip:NO extra:@{@"rid": rk}];
        if (song) [songs addObject:song];
    }
    return songs;
}

+ (void)kuwoPlayURLForRid:(NSString *)ridField completion:(void (^)(NSString *urlString, NSString *error))completion {
    NSString *rid = ridField;
    if (![rid hasPrefix:@"MUSIC_"]) rid = [@"MUSIC_" stringByAppendingString:rid ?: @""];
    NSURL *url = [self urlWithBase:@"https://antiserver.kuwo.cn/anti.s" items:@[
        [NSURLQueryItem queryItemWithName:@"type" value:@"convert_url"],
        [NSURLQueryItem queryItemWithName:@"format" value:@"mp3"],
        [NSURLQueryItem queryItemWithName:@"response" value:@"url"],
        [NSURLQueryItem queryItemWithName:@"rid" value:rid],
    ]];
    [self fetchURL:url headers:@{@"Referer": @"https://www.kuwo.cn/"} completion:^(NSData *data, NSInteger status, NSString *error) {
        if (error.length) { completion(nil, error); return; }
        NSString *s = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([s hasPrefix:@"http"]) completion(s, nil); else completion(nil, @"酷我没有返回可用地址");
    }];
}

+ (void)kuwoLyricForRid:(NSString *)rid completion:(void (^)(NSString *lrc))completion {
    NSString *num = rid;
    if ([num hasPrefix:@"MUSIC_"]) num = [num substringFromIndex:6];
    NSURL *url = [self urlWithBase:@"https://m.kuwo.cn/newh5/singles/songinfoandlrc" items:@[[NSURLQueryItem queryItemWithName:@"musicId" value:num]]];
    [self fetchURL:url headers:@{@"Referer": @"https://www.kuwo.cn/"} completion:^(NSData *data, NSInteger status, NSString *error) {
        if (error.length) { completion(nil); return; }
        NSDictionary *json = [self jsonFromData:data];
        NSArray *list = [json[@"data"][@"lrclist"] isKindOfClass:[NSArray class]] ? json[@"data"][@"lrclist"] : @[];
        if (list.count == 0) { completion(nil); return; }
        NSMutableArray *lines = [NSMutableArray array];
        for (NSDictionary *item in list) {
            if (![item isKindOfClass:[NSDictionary class]]) continue;
            double t = [[self str:item[@"time"]] doubleValue];
            NSString *lyric = [self decodeEntities:[self str:item[@"lineLyric"]]];
            if (lyric.length == 0) continue;
            long long ms = (long long)(t * 1000.0);
            [lines addObject:[NSString stringWithFormat:@"[%02lld:%02lld.%02lld]%@", ms / 60000, (ms / 1000) % 60, (ms % 1000) / 10, lyric]];
        }
        completion([lines componentsJoinedByString:@"\n"]);
    }];
}

#pragma mark - 播放地址解析（含自动换源）

+ (void)resolvePlayURLForSong:(NSDictionary *)song completion:(void (^)(NSURL *_Nullable url, NSString *_Nullable error))completion {
    NSString *source = [self str:song[@"source"]];
    NSString *sid = [self str:song[@"id"]];
    void (^finish)(NSURL *, NSString *) = ^(NSURL *u, NSString *e) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(u, e); });
    };
    void (^fallback)(NSString *) = ^(NSString *ignored) {
        // 网易云 / QQ / 酷狗 / 咪咕受限：自动到酷我按「歌名 歌手」找一首可播的
        if ([source isEqualToString:@"kuwo"]) { finish(nil, @"无法获取播放地址（可能已下架或版权受限）"); return; }
        NSString *q = [NSString stringWithFormat:@"%@ %@", [self str:song[@"name"]], [self str:song[@"artist"]]];
        [self searchKuwo:q completion:^(NSArray *songs, NSString *err) {
            NSString *wantName = [self str:song[@"name"]];
            NSString *wantArtist = [self str:song[@"artist"]];
            NSDictionary *k = nil;
            double bestScore = -1e9;
            for (NSDictionary *cand in songs) {
                if (![cand isKindOfClass:[NSDictionary class]]) continue;
                NSString *cn = [self str:cand[@"name"]];
                NSString *ca = [self str:cand[@"artist"]];
                double score = 0;
                if ([cn isEqualToString:wantName]) score += 4;
                else if ([cn containsString:wantName] || [wantName containsString:cn]) score += 2;
                if ([ca containsString:wantArtist] || [wantArtist containsString:ca]) score += 2;
                if ([cn containsString:@"伴奏"] || [cn containsString:@"KTV"] || [cn containsString:@"铃声"] || [cn containsString:@"纯音乐"]) score -= 8;
                if ([cn containsString:@"Live"] || [cn containsString:@"现场"]) score -= 2;
                if (score > bestScore) { bestScore = score; k = cand; }
            }
            if (!k && songs.count) k = songs.firstObject;
            if (!k) { finish(nil, @"该歌曲需要 VIP 或已下架，自动换源也没有找到"); return; }
            NSString *rk = [self str:k[@"extra"][@"rid"]];
            [self kuwoPlayURLForRid:rk completion:^(NSString *urlString, NSString *e2) {
                if (urlString.length) finish([NSURL URLWithString:urlString], nil);
                else finish(nil, e2.length ? e2 : @"无法获取播放地址");
            }];
        }];
    };

    if ([source isEqualToString:@"netease"]) {
        [self neteasePlayURLForID:sid completion:^(NSString *urlString, NSString *e) {
            if (urlString.length) finish([NSURL URLWithString:urlString], nil);
            else fallback(e);
        }];
    } else if ([source isEqualToString:@"qq"]) {
        [self qqPlayURLForMid:sid completion:^(NSString *urlString, NSString *e) {
            if (urlString.length) finish([NSURL URLWithString:urlString], nil);
            else fallback(e);
        }];
    } else if ([source isEqualToString:@"kuwo"]) {
        NSString *rk = [self str:song[@"extra"][@"rid"]];
        if (rk.length == 0) rk = sid;
        [self kuwoPlayURLForRid:rk completion:^(NSString *urlString, NSString *e) {
            if (urlString.length) finish([NSURL URLWithString:urlString], nil);
            else finish(nil, e.length ? e : @"无法获取播放地址");
        }];
    } else if ([source isEqualToString:@"kugou"]) {
        NSString *hash = [self str:song[@"extra"][@"hash"]];
        if (hash.length == 0) hash = sid;
        [self kugouPlayURLForHash:hash completion:^(NSString *urlString, NSString *e) {
            if (urlString.length) finish([NSURL URLWithString:urlString], nil);
            else fallback(e);
        }];
    } else if ([source isEqualToString:@"migu"]) {
        [self miguPlayURLForSong:song completion:^(NSString *urlString, NSString *e) {
            if (urlString.length) finish([NSURL URLWithString:urlString], nil);
            else fallback(e);
        }];
    } else {
        finish(nil, @"暂不支持该音源的播放");
    }
}

+ (void)resolveDownloadForSong:(NSDictionary *)song completion:(void (^)(NSURL *_Nullable url, NSString *ext, NSString *_Nullable error))completion {
    [self resolvePlayURLForSong:song completion:^(NSURL *url, NSString *error) {
        if (!url) { if (completion) completion(nil, @"mp3", error ?: @"无法获取下载地址"); return; }
        NSString *ext = url.pathExtension.lowercaseString;
        NSSet *ok = [NSSet setWithArray:@[@"mp3", @"m4a", @"flac", @"aac", @"ogg", @"wav", @"ape"]];
        if (![ok containsObject:ext]) {
            // 没有扩展名（例如某些 CDN 直链）：默认 mp3
            ext = @"mp3";
        }
        if (completion) completion(url, ext, nil);
    }];
}

#pragma mark - 歌词

+ (void)fetchLyricsForSong:(NSDictionary *)song completion:(void (^)(NSString *_Nullable lrc))completion {
    NSString *source = [self str:song[@"source"]];
    NSString *sid = [self str:song[@"id"]];
    if ([source isEqualToString:@"netease"]) {
        [self neteaseLyricForID:sid completion:completion];
    } else if ([source isEqualToString:@"qq"]) {
        [self qqLyricForMid:sid completion:completion];
    } else if ([source isEqualToString:@"kuwo"]) {
        [self kuwoLyricForRid:[self str:song[@"extra"][@"rid"]].length ? [self str:song[@"extra"][@"rid"]] : sid completion:completion];
    } else if ([source isEqualToString:@"kugou"]) {
        NSString *hash = [self str:song[@"extra"][@"hash"]].length ? [self str:song[@"extra"][@"hash"]] : sid;
        double durMs = [song[@"duration"] isKindOfClass:[NSNumber class]] ? [song[@"duration"] doubleValue] * 1000.0 : 0;
        [self kugouLyricForHash:hash durationMs:durMs completion:^(NSString *lrc) {
            if (lrc.length) { if (completion) completion(lrc); return; }
            [self kuwoLyricFallbackForSong:song completion:completion];
        }];
    } else if ([source isEqualToString:@"migu"]) {
        NSString *lyricUrl = [self str:song[@"extra"][@"lyricUrl"]];
        if (lyricUrl.length == 0) { [self kuwoLyricFallbackForSong:song completion:completion]; return; }
        [self fetchURL:[NSURL URLWithString:lyricUrl] headers:[self miguHeaders] completion:^(NSData *data, NSInteger status, NSString *error) {
            if (error.length) { [self kuwoLyricFallbackForSong:song completion:completion]; return; }
            NSString *txt = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            if (txt.length == 0) txt = [[NSString alloc] initWithData:data encoding:CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000)];
            if (txt.length) { if (completion) completion(txt); }
            else [self kuwoLyricFallbackForSong:song completion:completion];
        }];
    } else {
        if (completion) completion(nil);
    }
}

+ (void)kuwoLyricFallbackForSong:(NSDictionary *)song completion:(void (^)(NSString *_Nullable lrc))completion {
    NSString *q = [NSString stringWithFormat:@"%@ %@", [self str:song[@"name"]], [self str:song[@"artist"]]];
    [self searchKuwo:q completion:^(NSArray *songs, NSString *err) {
        NSDictionary *best = nil;
        double bestScore = -1e9;
        NSString *wantName = [self str:song[@"name"]];
        NSString *wantArtist = [self str:song[@"artist"]];
        for (NSDictionary *cand in songs) {
            if (![cand isKindOfClass:[NSDictionary class]]) continue;
            NSString *cn = [self str:cand[@"name"]];
            NSString *ca = [self str:cand[@"artist"]];
            double score = 0;
            if ([cn isEqualToString:wantName]) score += 4;
            else if ([cn containsString:wantName] || [wantName containsString:cn]) score += 2;
            if ([ca containsString:wantArtist] || [wantArtist containsString:ca]) score += 2;
            if ([cn containsString:@"伴奏"] || [cn containsString:@"KTV"]) score -= 8;
            if (score > bestScore) { bestScore = score; best = cand; }
        }
        if (!best && songs.count) best = songs.firstObject;
        if (!best) { if (completion) completion(nil); return; }
        NSString *rk = [self str:best[@"extra"][@"rid"]];
        [self kuwoLyricForRid:rk completion:^(NSString *lrc) { if (completion) completion(lrc); }];
    }];
}

+ (NSURL *_Nullable)coverURLForSong:(NSDictionary *)song {
    NSString *cover = [self str:song[@"cover"]];
    return cover.length ? [NSURL URLWithString:cover] : nil;
}

#pragma mark - 分享链接解析

+ (void)resolveShortLink:(NSString *)urlString completion:(void (^)(NSString *finalURLString))completion {
    NSString *host = [[NSURL URLWithString:urlString].host lowercaseString] ?: @"";
    BOOL shortLink = [host isEqualToString:@"163cn.tv"] || [urlString containsString:@"url.cn"] || ([host hasSuffix:@"y.qq.com"] && [urlString containsString:@"/base/fcgi-bin/u"]);
    if (!shortLink) { completion(urlString); return; }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        YXResponse *resp = [[YXHTTPClient shared] send:urlString method:@"GET" headers:@{@"User-Agent": kYXUA} body:nil followRedirects:YES timeout:15 error:nil];
        NSString *final = resp.finalURL.absoluteString.length ? resp.finalURL.absoluteString : urlString;
        // 有些短链落地页正文里带真实链接
        if ([final isEqualToString:urlString] && resp.text.length) {
            NSString *embedded = [self firstURLInText:resp.text];
            if (embedded.length && ![embedded isEqualToString:urlString]) final = embedded;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(final.length ? final : urlString); });
    });
}

+ (void)parseMusicLink:(NSString *)rawURL completion:(void (^)(NSArray<NSDictionary *> *_Nullable songs, NSString *_Nullable title, NSString *_Nullable error))completion {
    void (^finish)(NSArray *, NSString *, NSString *) = ^(NSArray *songs, NSString *title, NSString *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(songs, title, error); });
    };
    if (rawURL.length == 0) { finish(nil, nil, @"链接为空"); return; }
    [self resolveShortLink:rawURL completion:^(NSString *url) {
        NSString *host = [[NSURL URLWithString:url].host lowercaseString] ?: @"";
        if ([host hasSuffix:@"music.163.com"]) {
            [self parseNeteaseLink:url completion:finish];
        } else if ([host hasSuffix:@"y.qq.com"] || [host hasSuffix:@"c.y.qq.com"]) {
            [self parseQQLink:url completion:finish];
        } else if ([host hasSuffix:@"kuwo.cn"]) {
            [self parseKuwoLink:url completion:finish];
        } else {
            finish(nil, nil, @"该平台分享链接暂不支持直接解析，请切到底部「音乐」页按歌名搜索");
        }
    }];
}

+ (NSString *)firstMatch:(NSString *)pattern inString:(NSString *)text group:(NSInteger)group {
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:nil];
    NSTextCheckingResult *m = [re firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    if (!m || m.numberOfRanges <= (NSUInteger)group) return @"";
    NSRange r = [m rangeAtIndex:(NSUInteger)group];
    return r.location != NSNotFound ? [text substringWithRange:r] : @"";
}

+ (void)parseNeteaseLink:(NSString *)url completion:(void (^)(NSArray *, NSString *, NSString *))finish {
    NSString *lower = [url lowercaseString];
    NSString *sid = [self firstMatch:@"[?&#]id=(\\d+)" inString:url group:1];
    if (sid.length == 0) sid = [self firstMatch:@"/song/(\\d+)" inString:url group:1];
    if ([lower containsString:@"playlist"] && sid.length) {
        NSURL *u = [self urlWithBase:@"https://music.163.com/api/v6/playlist/detail" items:@[[NSURLQueryItem queryItemWithName:@"id" value:sid], [NSURLQueryItem queryItemWithName:@"n" value:@"1000"]]];
        [self fetchURL:u headers:@{@"Referer": @"https://music.163.com/"} completion:^(NSData *data, NSInteger status, NSString *error) {
            if (error.length) { finish(nil, nil, error); return; }
            NSDictionary *json = [self jsonFromData:data];
            NSDictionary *pl = [json[@"playlist"] isKindOfClass:[NSDictionary class]] ? json[@"playlist"] : @{};
            NSArray *tracks = [pl[@"tracks"] isKindOfClass:[NSArray class]] ? pl[@"tracks"] : @[];
            NSMutableArray *songs = [NSMutableArray array];
            for (NSDictionary *t in tracks) { NSDictionary *s = [self neteaseOldSong:t fallbackAlbum:nil]; if (s) [songs addObject:s]; }
            finish(songs, [self str:pl[@"name"]].length ? [self str:pl[@"name"]] : @"网易云歌单", songs.count ? nil : @"歌单为空或需要登录");
        }];
    } else if ([lower containsString:@"album"] && sid.length) {
        NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"https://music.163.com/api/v1/album/%@", sid]];
        [self fetchURL:u headers:@{@"Referer": @"https://music.163.com/"} completion:^(NSData *data, NSInteger status, NSString *error) {
            if (error.length) { finish(nil, nil, error); return; }
            NSDictionary *json = [self jsonFromData:data];
            NSDictionary *album = [json[@"album"] isKindOfClass:[NSDictionary class]] ? json[@"album"] : @{};
            NSArray *tracks = [json[@"songs"] isKindOfClass:[NSArray class]] ? json[@"songs"] : @[];
            NSMutableArray *songs = [NSMutableArray array];
            for (NSDictionary *t in tracks) { NSDictionary *s = [self neteaseOldSong:t fallbackAlbum:album]; if (s) [songs addObject:s]; }
            finish(songs, [self str:album[@"name"]].length ? [self str:album[@"name"]] : @"网易云专辑", songs.count ? nil : @"专辑为空");
        }];
    } else if (sid.length) {
        NSString *ids = [NSString stringWithFormat:@"[%@]", sid];
        NSURL *u = [self urlWithBase:@"https://music.163.com/api/song/detail" items:@[[NSURLQueryItem queryItemWithName:@"ids" value:ids]]];
        [self fetchURL:u headers:@{@"Referer": @"https://music.163.com/"} completion:^(NSData *data, NSInteger status, NSString *error) {
            if (error.length) { finish(nil, nil, error); return; }
            NSDictionary *json = [self jsonFromData:data];
            NSArray *arr = [json[@"songs"] isKindOfClass:[NSArray class]] ? json[@"songs"] : @[];
            NSMutableArray *songs = [NSMutableArray array];
            for (NSDictionary *t in arr) { NSDictionary *s = [self neteaseOldSong:t fallbackAlbum:nil]; if (s) [songs addObject:s]; }
            NSDictionary *first = songs.firstObject;
            finish(songs, first ? [NSString stringWithFormat:@"%@ - %@", first[@"name"], first[@"artist"]] : @"网易云音乐", songs.count ? nil : @"歌曲不存在或已下架");
        }];
    } else {
        finish(nil, nil, @"无法从链接里识别歌曲 / 歌单 / 专辑 ID");
    }
}

+ (void)parseQQLink:(NSString *)url completion:(void (^)(NSArray *, NSString *, NSString *))finish {
    NSString *mid = [self firstMatch:@"songDetail/([0-9A-Za-z]+)" inString:url group:1];
    if (mid.length == 0) mid = [self firstMatch:@"songmid=([0-9A-Za-z]+)" inString:url group:1];
    NSString *pid = [self firstMatch:@"playlist/(\\d+)" inString:url group:1];
    if (pid.length == 0) pid = [self firstMatch:@"[?&]id=(\\d+)" inString:url group:1];
    if (mid.length) {
        NSURL *u = [self urlWithBase:@"https://c.y.qq.com/v8/fcg-bin/fcg_play_single_song.fcg" items:@[[NSURLQueryItem queryItemWithName:@"songmid" value:mid], [NSURLQueryItem queryItemWithName:@"format" value:@"json"]]];
        [self fetchURL:u headers:@{@"Referer": @"https://y.qq.com/"} completion:^(NSData *data, NSInteger status, NSString *error) {
            if (error.length) { finish(nil, nil, error); return; }
            NSDictionary *json = [self jsonFromData:data];
            NSArray *arr = [json[@"data"] isKindOfClass:[NSArray class]] ? json[@"data"] : @[];
            NSDictionary *s = arr.count ? arr[0] : nil;
            if (![s isKindOfClass:[NSDictionary class]]) { finish(nil, nil, @"QQ 音乐歌曲解析失败"); return; }
            NSString *albumMid = [self str:s[@"album"][@"mid"]];
            NSString *cover = albumMid.length ? [NSString stringWithFormat:@"https://y.gtimg.cn/music/photo_new/T002R300x300M000%@.jpg", albumMid] : @"";
            BOOL vip = [s[@"pay"][@"payplay"] isKindOfClass:[NSNumber class]] && [s[@"pay"][@"payplay"] integerValue] == 1;
            NSDictionary *song = [self songWithID:[self str:s[@"mid"]] name:[self str:s[@"name"]] artist:[self joinArtists:(s[@"singer"] ?: @[]) key:@"name"] album:[self str:s[@"album"][@"name"]] duration:[s[@"interval"] doubleValue] source:@"qq" cover:cover vip:vip extra:@{@"songmid": [self str:s[@"mid"]]}];
            finish(song ? @[song] : @[], song ? [NSString stringWithFormat:@"%@ - %@", song[@"name"], song[@"artist"]] : @"QQ 音乐", song ? nil : @"歌曲不存在");
        }];
    } else if (pid.length) {
        NSURL *u = [self urlWithBase:@"https://c.y.qq.com/v8/fcg-bin/fcg_v8_playlist_cp.fcg" items:@[[NSURLQueryItem queryItemWithName:@"id" value:pid], [NSURLQueryItem queryItemWithName:@"format" value:@"json"], [NSURLQueryItem queryItemWithName:@"newsong" value:@"1"]]];
        [self fetchURL:u headers:@{@"Referer": @"https://y.qq.com/"} completion:^(NSData *data, NSInteger status, NSString *error) {
            if (error.length) { finish(nil, nil, error); return; }
            NSDictionary *json = [self jsonFromData:data];
            NSDictionary *cd = [json[@"data"][@"cdlist"] isKindOfClass:[NSArray class]] && [json[@"data"][@"cdlist"] count] ? json[@"data"][@"cdlist"][0] : nil;
            NSArray *list = [cd[@"songlist"] isKindOfClass:[NSArray class]] ? cd[@"songlist"] : @[];
            NSMutableArray *songs = [NSMutableArray array];
            for (NSDictionary *s in list) {
                if (![s isKindOfClass:[NSDictionary class]]) continue;
                NSString *sm = [self str:s[@"songmid"]];
                NSString *am = [self str:s[@"albummid"]];
                NSString *cover = am.length ? [NSString stringWithFormat:@"https://y.gtimg.cn/music/photo_new/T002R300x300M000%@.jpg", am] : @"";
                NSDictionary *song = [self songWithID:sm name:[self str:s[@"songname"]] artist:[self joinArtists:(s[@"singer"] ?: @[]) key:@"name"] album:[self str:s[@"albumname"]] duration:[s[@"interval"] doubleValue] source:@"qq" cover:cover vip:NO extra:@{@"songmid": sm}];
                if (song) [songs addObject:song];
            }
            finish(songs, [self str:cd[@"dissname"]].length ? [self str:cd[@"dissname"]] : @"QQ 音乐歌单", songs.count ? nil : @"歌单为空或需要登录");
        }];
    } else {
        finish(nil, nil, @"无法从 QQ 音乐链接里识别歌曲 / 歌单");
    }
}

+ (void)parseKuwoLink:(NSString *)url completion:(void (^)(NSArray *, NSString *, NSString *))finish {
    NSString *rid = [self firstMatch:@"play_detail/(\\d+)" inString:url group:1];
    if (rid.length == 0) rid = [self firstMatch:@"[?&](?:rid|musicId)=(\\d+)" inString:url group:1];
    if (rid.length == 0) { finish(nil, nil, @"无法从酷我链接里识别歌曲 ID"); return; }
    NSURL *u = [self urlWithBase:@"https://m.kuwo.cn/newh5/singles/songinfoandlrc" items:@[[NSURLQueryItem queryItemWithName:@"musicId" value:rid]]];
    [self fetchURL:u headers:@{@"Referer": @"https://www.kuwo.cn/"} completion:^(NSData *data, NSInteger status, NSString *error) {
        if (error.length) { finish(nil, nil, error); return; }
        NSDictionary *json = [self jsonFromData:data];
        NSDictionary *info = [json[@"data"][@"songinfo"] isKindOfClass:[NSDictionary class]] ? json[@"data"][@"songinfo"] : nil;
        NSString *rawName = [self str:info[@"songName"]].length ? [self str:info[@"songName"]] : [self str:info[@"songname"]];
        NSString *name = [self decodeEntities:rawName] ?: @"";
        NSString *artist = [self decodeEntities:[self str:info[@"artist"]]] ?: @"";
        if (name.length == 0) { finish(nil, nil, @"酷我歌曲解析失败"); return; }
        NSString *cover = [self str:info[@"pic"]].length ? [self str:info[@"pic"]] : [self str:info[@"song_album_cover"]];
        NSDictionary *song = [self songWithID:rid name:name artist:artist album:[self str:info[@"album"]] duration:[info[@"duration"] doubleValue] source:@"kuwo" cover:cover vip:NO extra:@{@"rid": [@"MUSIC_" stringByAppendingString:rid]}];
        finish(song ? @[song] : @[], [NSString stringWithFormat:@"%@ - %@", name, artist], song ? nil : @"歌曲不存在");
    }];
}

@end
