//
//  YXHTTP.m
//  随心下 —— 同步 HTTP 客户端
//

#import "YXHTTP.h"
#import "YXUtil.h"

NSString *const YXUserAgentChrome = @"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";
NSString *const YXUserAgentIPhone = @"Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1";

@implementation YXResponse

- (NSString *)text {
    if (!self.data || self.data.length == 0) return @"";
    NSString *s = [[NSString alloc] initWithData:self.data encoding:NSUTF8StringEncoding];
    if (s) return s;
    // 兼容 GBK 页面
    NSStringEncoding gbk = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000);
    s = [[NSString alloc] initWithData:self.data encoding:gbk];
    if (s) return s;
    return [[NSString alloc] initWithData:self.data encoding:NSISOLatin1StringEncoding] ?: @"";
}

- (BOOL)isSuccess {
    return self.status >= 200 && self.status < 300;
}

- (NSString *)header:(NSString *)name {
    if (name.length == 0) return nil;
    return self.headers[[name lowercaseString]];
}

@end

@interface YXNoRedirectDelegate : NSObject <NSURLSessionTaskDelegate>
@end

@implementation YXNoRedirectDelegate

- (void)URLSession:(NSURLSession *)session
              task:(NSURLSessionTask *)task
willPerformHTTPRedirection:(NSHTTPURLResponse *)response
        newRequest:(NSURLRequest *)request
 completionHandler:(void (^)(NSURLRequest *_Nullable))completionHandler {
    completionHandler(nil);
}

@end

@interface YXHTTPClient ()
@property (nonatomic, strong) NSURLSession *followSession;
@property (nonatomic, strong) NSURLSession *noFollowSession;
@property (nonatomic, strong) YXNoRedirectDelegate *noRedirectDelegate;
@end

@implementation YXHTTPClient

+ (instancetype)shared {
    static YXHTTPClient *client;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ client = [YXHTTPClient new]; });
    return client;
}

- (NSURLSessionConfiguration *)baseConfig {
    NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    config.HTTPShouldSetCookies = NO;
    config.HTTPCookieAcceptPolicy = NSHTTPCookieAcceptPolicyNever;
    config.HTTPCookieStorage = nil;
    config.URLCache = nil;
    config.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    config.timeoutIntervalForRequest = 20;
    config.timeoutIntervalForResource = 90;
    return config;
}

- (NSURLSession *)followSession {
    if (!_followSession) _followSession = [NSURLSession sessionWithConfiguration:[self baseConfig]];
    return _followSession;
}

- (NSURLSession *)noFollowSession {
    if (!_noFollowSession) {
        self.noRedirectDelegate = [YXNoRedirectDelegate new];
        _noFollowSession = [NSURLSession sessionWithConfiguration:[self baseConfig]
                                                         delegate:self.noRedirectDelegate
                                                    delegateQueue:nil];
    }
    return _noFollowSession;
}

- (YXResponse *)send:(NSString *)urlString
               method:(NSString *)method
              headers:(NSDictionary<NSString *, NSString *> *)headers
                 body:(NSData *)body
      followRedirects:(BOOL)followRedirects
              timeout:(NSTimeInterval)timeout
                error:(NSError **)error {
    NSString *clean = [urlString stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSURL *url = clean.length ? [NSURL URLWithString:clean] : nil;
    if (!url || url.scheme.length == 0) {
        if (error) *error = YXError([NSString stringWithFormat:@"无效的地址：%@", urlString ?: @""]);
        return nil;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                       timeoutInterval:timeout > 0 ? timeout : 20];
    request.HTTPMethod = method.length ? method : @"GET";
    request.HTTPBody = body;
    for (NSString *key in headers) {
        NSString *value = headers[key];
        if ([value isKindOfClass:[NSString class]] && value.length) [request setValue:value forHTTPHeaderField:key];
    }

    NSURLSession *session = followRedirects ? self.followSession : self.noFollowSession;
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block NSData *responseData = nil;
    __block NSURLResponse *responseObj = nil;
    __block NSError *taskError = nil;
    NSURLSessionDataTask *task = [session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *err) {
        responseData = data;
        responseObj = response;
        taskError = err;
        dispatch_semaphore_signal(semaphore);
    }];
    [task resume];

    int64_t waitSeconds = (int64_t)((timeout > 0 ? timeout : 20) + 20);
    long timedOut = dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, waitSeconds * NSEC_PER_SEC));
    if (timedOut != 0) {
        [task cancel];
        if (error) *error = YXError(@"网络请求失败：请求超时");
        return nil;
    }
    if (taskError) {
        if (error) *error = YXError([NSString stringWithFormat:@"网络请求失败：%@", taskError.localizedDescription ?: @"未知错误"]);
        return nil;
    }
    NSHTTPURLResponse *http = [responseObj isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)responseObj : nil;
    if (!http) {
        if (error) *error = YXError(@"网络请求失败：非 HTTP 响应");
        return nil;
    }

    YXResponse *resp = [YXResponse new];
    resp.status = http.statusCode;
    resp.data = responseData ?: [NSData data];
    NSMutableDictionary<NSString *, NSString *> *lowered = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *rawFields = [NSMutableDictionary dictionary];
    for (id key in http.allHeaderFields) {
        id value = http.allHeaderFields[key];
        rawFields[[NSString stringWithFormat:@"%@", key]] = [NSString stringWithFormat:@"%@", value];
        lowered[[[NSString stringWithFormat:@"%@", key] lowercaseString]] = [NSString stringWithFormat:@"%@", value];
    }
    resp.headers = lowered;
    resp.finalURL = http.URL ?: url;
    NSArray<NSHTTPCookie *> *cookies = [NSHTTPCookie cookiesWithResponseHeaderFields:rawFields forURL:url];
    NSMutableDictionary<NSString *, NSString *> *cookieMap = [NSMutableDictionary dictionary];
    for (NSHTTPCookie *cookie in cookies) cookieMap[cookie.name] = cookie.value;
    resp.cookies = cookieMap;
    resp.rawCookies = cookies;
    return resp;
}

- (YXResponse *)get:(NSString *)urlString headers:(NSDictionary<NSString *, NSString *> *)headers error:(NSError **)error {
    return [self send:urlString method:@"GET" headers:headers body:nil followRedirects:YES timeout:20 error:error];
}

- (YXResponse *)postJSON:(NSString *)urlString object:(id)object headers:(NSDictionary<NSString *, NSString *> *)headers error:(NSError **)error {
    NSData *body = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
    NSMutableDictionary *merged = [NSMutableDictionary dictionaryWithDictionary:headers ?: @{}];
    merged[@"Content-Type"] = @"application/json";
    return [self send:urlString method:@"POST" headers:merged body:body followRedirects:YES timeout:20 error:error];
}

- (YXResponse *)postForm:(NSString *)urlString
                  fields:(NSArray<NSArray<NSString *> *> *)fields
                 headers:(NSDictionary<NSString *, NSString *> *)headers
         followRedirects:(BOOL)followRedirects
                   error:(NSError **)error {
    NSMutableDictionary *merged = [NSMutableDictionary dictionaryWithDictionary:headers ?: @{}];
    merged[@"Content-Type"] = @"application/x-www-form-urlencoded; charset=UTF-8";
    return [self send:urlString method:@"POST" headers:merged body:[YXHTTPClient formEncode:fields] followRedirects:followRedirects timeout:20 error:error];
}

+ (NSData *)formEncode:(NSArray<NSArray<NSString *> *> *)fields {
    NSMutableCharacterSet *allowed = [[NSCharacterSet alphanumericCharacterSet] mutableCopy];
    [allowed addCharactersInString:@"-._*"];
    NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithCapacity:fields.count];
    for (NSArray<NSString *> *pair in fields) {
        if (pair.count < 2) continue;
        NSString *key = [pair[0] stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: pair[0];
        NSString *value = [pair[1] stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: pair[1];
        [parts addObject:[NSString stringWithFormat:@"%@=%@", key, value]];
    }
    return [[parts componentsJoinedByString:@"&"] dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
}

+ (NSString *)queryEncode:(NSString *)value {
    if (![value isKindOfClass:[NSString class]] || value.length == 0) return @"";
    NSMutableCharacterSet *allowed = [[NSCharacterSet alphanumericCharacterSet] mutableCopy];
    [allowed addCharactersInString:@"-._~"];
    return [value stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: value;
}

@end