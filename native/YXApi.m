//
//  YXApi.m
//  随心下 —— 与「随心下-ytdlp服务端」通信
//

#import "YXApi.h"

@implementation YXApi

+ (NSString *)normalizeServer:(NSString *)server {
    NSString *base = [server isKindOfClass:[NSString class]] ? [server stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";
    while ([base hasSuffix:@"/"]) base = [base substringToIndex:base.length - 1];
    NSString *lower = [base lowercaseString];
    if (base.length && ![lower hasPrefix:@"http://"] && ![lower hasPrefix:@"https://"]) {
        base = [@"http://" stringByAppendingString:base];
    }
    return base;
}

+ (NSString *)firstURLInText:(NSString *)text {
    if (![text isKindOfClass:[NSString class]] || text.length == 0) return nil;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"https?://[^\\s]+" options:NSRegularExpressionCaseInsensitive error:nil];
    NSTextCheckingResult *match = [regex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    if (!match) return nil;
    NSString *raw = [text substringWithRange:match.range];
    NSCharacterSet *trailing = [NSCharacterSet characterSetWithCharactersInString:@"。，,；;)]}\"'、！？…"];
    while (raw.length && [trailing characterIsMember:[raw characterAtIndex:raw.length - 1]]) {
        raw = [raw substringToIndex:raw.length - 1];
    }
    return raw.length ? raw : nil;
}

+ (NSURLSession *)ephemeralSessionWithTimeout:(NSTimeInterval)timeout {
    NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    config.HTTPShouldSetCookies = NO;
    config.timeoutIntervalForRequest = timeout;
    config.timeoutIntervalForResource = timeout + 20;
    return [NSURLSession sessionWithConfiguration:config];
}

+ (void)parseURL:(NSString *)urlString
          server:(NSString *)server
          apiKey:(NSString *)apiKey
      completion:(void (^)(NSDictionary *, NSString *))completion {
    NSString *base = [self normalizeServer:server];
    NSURL *endpoint = base.length ? [NSURL URLWithString:[base stringByAppendingString:@"/api/parse"]] : nil;
    if (!endpoint) {
        if (completion) completion(nil, @"还没有配置 yt-dlp 解析服务地址，请到「设置」填写");
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:endpoint];
    request.HTTPMethod = @"POST";
    request.timeoutInterval = 100;
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    NSString *key = [apiKey isKindOfClass:[NSString class]] ? [apiKey stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";
    if (key.length) [request setValue:key forHTTPHeaderField:@"X-Api-Key"];
    request.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"url": urlString ?: @""} options:0 error:nil];

    NSURLSession *session = [self ephemeralSessionWithTimeout:100];
    NSURLSessionDataTask *task = [session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if (error || !http) {
            [session finishTasksAndInvalidate];
            if (completion) {
                NSString *message = error.code == NSURLErrorTimedOut
                    ? @"连接 yt-dlp 解析服务超时，请确认服务端已启动且手机与它在同一网络"
                    : [NSString stringWithFormat:@"连接 yt-dlp 解析服务失败：%@", error.localizedDescription ?: @"没有响应"];
                completion(nil, message);
            }
            return;
        }
        if (http.statusCode == 401 || http.statusCode == 403) {
            [session finishTasksAndInvalidate];
            if (completion) completion(nil, @"yt-dlp 服务端校验失败，请检查「设置」里的 API Key");
            return;
        }
        if (http.statusCode < 200 || http.statusCode >= 300) {
            NSString *detail = [json isKindOfClass:[NSDictionary class]] && [json[@"error"] isKindOfClass:[NSString class]] ? json[@"error"] : @"";
            [session finishTasksAndInvalidate];
            if (completion) {
                completion(nil, detail.length ? [NSString stringWithFormat:@"yt-dlp 服务端：%@", detail]
                                              : [NSString stringWithFormat:@"yt-dlp 服务端返回 HTTP %ld", (long)http.statusCode]);
            }
            return;
        }
        [session finishTasksAndInvalidate];
        if (![json isKindOfClass:[NSDictionary class]]) {
            if (completion) completion(nil, @"yt-dlp 服务端返回的数据格式不对");
            return;
        }
        if (completion) completion((NSDictionary *)json, nil);
    }];
    [task resume];
}

+ (void)healthWithServer:(NSString *)server
                  apiKey:(NSString *)apiKey
              completion:(void (^)(NSString *, NSString *))completion {
    NSString *base = [self normalizeServer:server];
    NSURL *endpoint = base.length ? [NSURL URLWithString:[base stringByAppendingString:@"/health"]] : nil;
    if (!endpoint) {
        if (completion) completion(nil, @"请先填写服务地址");
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:endpoint];
    request.HTTPMethod = @"GET";
    request.timeoutInterval = 15;
    NSString *key = [apiKey isKindOfClass:[NSString class]] ? [apiKey stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";
    if (key.length) [request setValue:key forHTTPHeaderField:@"X-Api-Key"];

    NSURLSession *session = [self ephemeralSessionWithTimeout:15];
    NSURLSessionDataTask *task = [session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        [session finishTasksAndInvalidate];
        if (error || !http) {
            if (completion) completion(nil, [NSString stringWithFormat:@"连接失败：%@", error.localizedDescription ?: @"没有响应"]);
            return;
        }
        if (http.statusCode == 401 || http.statusCode == 403) {
            if (completion) completion(nil, @"API Key 不正确");
            return;
        }
        if (http.statusCode < 200 || http.statusCode >= 300) {
            if (completion) completion(nil, [NSString stringWithFormat:@"服务端返回 HTTP %ld", (long)http.statusCode]);
            return;
        }
        id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSString *version = [json isKindOfClass:[NSDictionary class]] && [json[@"yt_dlp"] isKindOfClass:[NSString class]] ? json[@"yt_dlp"] : @"未知版本";
        if (completion) completion(version, nil);
    }];
    [task resume];
}

@end