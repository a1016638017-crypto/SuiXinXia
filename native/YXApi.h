//
//  YXApi.h
//  随心下 —— 与「随心下-ytdlp服务端」通信
//

#import <Foundation/Foundation.h>

@interface YXApi : NSObject

/// 去空白、去尾部斜杠、缺协议补 http://
+ (NSString *)normalizeServer:(NSString *)server;
/// 从整段分享文案里抽出第一条 http(s) 链接（没有返回 nil）
+ (NSString *)firstURLInText:(NSString *)text;

/// POST {server}/api/parse  {"url": ...}
/// 成功回调 result：服务端返回的 JSON（title / uploader / thumbnail / formats ...）
+ (void)parseURL:(NSString *)urlString
          server:(NSString *)server
          apiKey:(NSString *)apiKey
      completion:(void (^)(NSDictionary *result, NSString *errorMessage))completion;

/// GET {server}/health，成功回调 yt-dlp 版本号
+ (void)healthWithServer:(NSString *)server
                  apiKey:(NSString *)apiKey
              completion:(void (^)(NSString *version, NSString *errorMessage))completion;

@end