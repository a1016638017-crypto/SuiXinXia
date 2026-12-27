//
//  YXMusicAccount.m
//  随心下 —— 音乐平台会员账号校验与存储
//  网易云：/api/nuser/account/get 校验登录态，播放时带 MUSIC_U Cookie
//  QQ 音乐：校验 qm_keyst + uin，播放时带 Cookie 并以登录 uin 请求 vkey
//

#import "YXMusicAccount.h"
#import "YXAccountStore.h"
#import "YXUI.h"

static NSString *const kYXMusicAccountUA = @"Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1";

NSArray<NSDictionary<NSString *, NSString *> *> *YXMusicAccountPlatforms(void) {
    return @[
        @{
            @"id": @"netease",
            @"name": @"网易云音乐",
            @"tint": @"E62E3A",
            @"benefit": @"登录网易云会员账号后，VIP 歌曲直接用你的账号权限播放 / 下载；未登录时自动换源酷我。",
            @"loginURL": @"https://music.163.com/#/login",
            @"domain": @"music.163.com",
            @"required": @"MUSIC_U",
        },
        @{
            @"id": @"qq",
            @"name": @"QQ 音乐",
            @"tint": @"31C27C",
            @"benefit": @"登录 QQ 音乐会员账号后，VIP 歌曲用你的账号权限获取 vkey 并播放 / 下载。",
            @"loginURL": @"https://y.qq.com/",
            @"domain": @"qq.com",
            @"required": @"qm_keyst",
        },
    ];
}

static NSDictionary *YXMusicAccountConfig(NSString *source) {
    for (NSDictionary *item in YXMusicAccountPlatforms()) {
        if ([item[@"id"] isEqualToString:source ?: @""]) return item;
    }
    return @{};
}

NSString *YXMusicAccountStorageKey(NSString *source) {
    return [@"music." stringByAppendingString:source ?: @""];
}

NSString *_Nullable YXMusicAccountCookie(NSString *source) {
    if (source.length == 0) return nil;
    NSString *c = [[YXAccountStore shared] cookieForKey:YXMusicAccountStorageKey(source)];
    return c.length ? c : nil;
}

NSString *YXMusicAccountNickname(NSString *source) {
    if (source.length == 0) return @"";
    return [[YXAccountStore shared] accountForKey:YXMusicAccountStorageKey(source)].nickname ?: @"";
}

void YXMusicAccountLogout(NSString *source) {
    if (source.length == 0) return;
    [[YXAccountStore shared] removeKey:YXMusicAccountStorageKey(source)];
}

static NSString *YXMusicParseQQNickname(id json) {
    if (![json isKindOfClass:[NSDictionary class]]) return @"";
    id data = ((NSDictionary *)json)[@"data"];
    if ([data isKindOfClass:[NSDictionary class]]) {
        NSString *host = ((NSDictionary *)data)[@"hostname"];
        if ([host isKindOfClass:[NSString class]] && host.length) return host;
    }
    return @"";
}

void YXMusicValidateAndSaveAccount(NSString *source, NSString *cookie, void (^completion)(NSString *, NSError *)) {
    NSString *value = cookie ?: @"";
    NSURLRequest *request = nil;
    if ([source isEqualToString:@"netease"]) {
        if ([value rangeOfString:@"MUSIC_U="].location == NSNotFound) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(nil, [NSError errorWithDomain:@"YXMusic" code:1 userInfo:@{NSLocalizedDescriptionKey: @"Cookie 里缺少 MUSIC_U（未登录或复制不完整），请退出网页重新登录"}]); });
            return;
        }
        request = [NSURLRequest requestWithURL:[NSURL URLWithString:@"https://music.163.com/api/nuser/account/get"]];
    } else if ([source isEqualToString:@"qq"]) {
        BOOL hasKey = [value rangeOfString:@"qm_keyst="].location != NSNotFound || [value rangeOfString:@"qqmusic_key="].location != NSNotFound;
        if (!hasKey) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(nil, [NSError errorWithDomain:@"YXMusic" code:1 userInfo:@{NSLocalizedDescriptionKey: @"Cookie 里缺少 qm_keyst（未登录或复制不完整），请在网页完成登录后再试"}]); });
            return;
        }
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"(?:^|;)\\s*(?:uin|p_uin|luin)=o?(\\d+)" options:NSRegularExpressionCaseInsensitive error:nil];
        NSTextCheckingResult *m = [re firstMatchInString:value options:0 range:NSMakeRange(0, value.length)];
        NSString *uin = (m && m.numberOfRanges > 1) ? [value substringWithRange:[m rangeAtIndex:1]] : @"";
        if (uin.length == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(nil, [NSError errorWithDomain:@"YXMusic" code:1 userInfo:@{NSLocalizedDescriptionKey: @"Cookie 里缺少 uin（QQ 号），请复制完整 Cookie"}]); });
            return;
        }
        request = [NSURLRequest requestWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"https://c.y.qq.com/rsc/fcgi-bin/fcg_user_created_diss?hostuin=%@&format=json", uin]]];
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(nil, [NSError errorWithDomain:@"YXMusic" code:1 userInfo:@{NSLocalizedDescriptionKey: @"该平台暂不支持会员账号登录"}]); });
        return;
    }

    NSMutableURLRequest *req = [request mutableCopy];
    req.timeoutInterval = 15;
    [req setValue:kYXMusicAccountUA forHTTPHeaderField:@"User-Agent"];
    [req setValue:value forHTTPHeaderField:@"Cookie"];
    [req setValue:[source isEqualToString:@"netease"] ? @"https://music.163.com/" : @"https://y.qq.com/" forHTTPHeaderField:@"Referer"];

    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSString *nickname = nil;
        NSError *outErr = nil;
        if (err) {
            outErr = [NSError errorWithDomain:@"YXMusic" code:2 userInfo:@{NSLocalizedDescriptionKey: err.localizedDescription.length ? err.localizedDescription : @"网络错误，无法校验登录状态"}];
        } else {
            id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            if ([source isEqualToString:@"netease"]) {
                NSDictionary *d = [json isKindOfClass:[NSDictionary class]] ? json : @{};
                NSDictionary *account = [d[@"account"] isKindOfClass:[NSDictionary class]] ? d[@"account"] : nil;
                NSDictionary *profile = [d[@"profile"] isKindOfClass:[NSDictionary class]] ? d[@"profile"] : nil;
                if (account && profile) {
                    NSString *nick = [profile[@"nickname"] isKindOfClass:[NSString class]] ? profile[@"nickname"] : @"";
                    nickname = nick.length ? nick : @"网易云会员";
                } else {
                    outErr = [NSError errorWithDomain:@"YXMusic" code:3 userInfo:@{NSLocalizedDescriptionKey: @"网易云登录状态无效或已过期，请退出后重新登录"}];
                }
            } else {
                NSString *nick = YXMusicParseQQNickname(json);
                if (nick.length) nickname = nick;
                else if ([json isKindOfClass:[NSDictionary class]] && [json[@"code"] isKindOfClass:[NSNumber class]] && [json[@"code"] integerValue] == 0) nickname = @"QQ 音乐会员";
                else outErr = [NSError errorWithDomain:@"YXMusic" code:3 userInfo:@{NSLocalizedDescriptionKey: @"QQ 音乐登录状态无效或已过期，请退出后重新登录"}];
            }
            if (nickname.length) {
                [[YXAccountStore shared] saveKey:YXMusicAccountStorageKey(source) nickname:nickname cookie:value];
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(nickname, outErr);
        });
    }] resume];
}

void YXMusicPresentManualCookieLogin(UIViewController *host, NSString *source, void (^onDone)(void)) {
    if (!host) return;
    NSDictionary *cfg = YXMusicAccountConfig(source);
    NSString *name = cfg[@"name"] ?: source;
    NSString *required = cfg[@"required"] ?: @"";
    NSString *message = [NSString stringWithFormat:@"在电脑浏览器登录 %@（建议登录会员账号）后，打开开发者工具 › 网络，复制任意请求头里的完整 Cookie 粘贴到这里。\n需要包含：%@（QQ 音乐还需 uin）", name, required];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"填写 %@ Cookie", name]
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"粘贴完整 Cookie";
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    }];
    __weak UIAlertController *weakAlert = alert;
    __weak UIViewController *weakHost = host;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *raw = weakAlert.textFields.firstObject.text ?: @"";
        NSString *value = [[raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] stringByReplacingOccurrencesOfString:@"\n" withString:@""];
        if (value.length == 0) return;
        YXShowBusy(weakHost, YES, @"正在校验登录状态…");
        YXMusicValidateAndSaveAccount(source, value, ^(NSString *nickname, NSError *error) {
            UIViewController *h = weakHost;
            YXShowBusy(h, NO, nil);
            if (!h) return;
            if (nickname == nil) {
                YXShowAlert(h, @"Cookie 校验未通过", error.localizedDescription.length ? error.localizedDescription : @"请确认已登录且复制完整");
            } else {
                if (onDone) onDone();
                YXShowAlert(h, @"登录成功", [NSString stringWithFormat:@"%@：%@", name, nickname]);
            }
        });
    }]];
    [host presentViewController:alert animated:YES completion:nil];
}
