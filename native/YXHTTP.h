//
//  YXHTTP.h
//  随心下 —— 同步 HTTP 客户端（NSURLSession 封装）
//  不使用系统 Cookie 存储：各平台 Cookie 由调用方显式拼进请求头（与安卓版 OkHttp / 云析 iOS 一致）
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 常用 UA
extern NSString *const YXUserAgentChrome;
extern NSString *const YXUserAgentIPhone;

@interface YXResponse : NSObject
@property (nonatomic, assign) NSInteger status;
@property (nonatomic, strong) NSData *data;
/// 响应头，键统一小写
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *headers;
@property (nonatomic, strong, nullable) NSURL *finalURL;
/// 拆分后的 Set-Cookie（name=value）
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *cookies;
@property (nonatomic, strong) NSArray<NSHTTPCookie *> *rawCookies;
@property (nonatomic, readonly) NSString *text;
@property (nonatomic, readonly) BOOL isSuccess;
- (NSString *_Nullable)header:(NSString *)name;
@end

@interface YXHTTPClient : NSObject

+ (instancetype)shared;

/// 同步请求（阻塞当前线程，务必在后台线程调用）
- (YXResponse *_Nullable)send:(NSString *)urlString
                       method:(NSString *)method
                      headers:(NSDictionary<NSString *, NSString *> *_Nullable)headers
                         body:(NSData *_Nullable)body
              followRedirects:(BOOL)followRedirects
                      timeout:(NSTimeInterval)timeout
                        error:(NSError *_Nullable *_Nullable)error;

- (YXResponse *_Nullable)get:(NSString *)urlString
                     headers:(NSDictionary<NSString *, NSString *> *_Nullable)headers
                       error:(NSError *_Nullable *_Nullable)error;

- (YXResponse *_Nullable)postJSON:(NSString *)urlString
                           object:(id)object
                          headers:(NSDictionary<NSString *, NSString *> *_Nullable)headers
                            error:(NSError *_Nullable *_Nullable)error;

- (YXResponse *_Nullable)postForm:(NSString *)urlString
                           fields:(NSArray<NSArray<NSString *> *> *)fields
                          headers:(NSDictionary<NSString *, NSString *> *_Nullable)headers
                  followRedirects:(BOOL)followRedirects
                            error:(NSError *_Nullable *_Nullable)error;

+ (NSData *)formEncode:(NSArray<NSArray<NSString *> *> *)fields;
/// RFC 3986 查询参数编码（保留 -._~）
+ (NSString *)queryEncode:(NSString *_Nullable)value;

@end

NS_ASSUME_NONNULL_END