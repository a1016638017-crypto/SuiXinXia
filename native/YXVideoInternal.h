//
//  YXVideoInternal.h
//  随心下 —— 视频解析内部共用工具（定义在 YXVideoParsers.m）
//

#import <Foundation/Foundation.h>
#import "YXModels.h"
#import "YXUtil.h"
#import "YXHTTP.h"

NS_ASSUME_NONNULL_BEGIN

/// 发请求；网络失败统一翻译为 YXVideoErrorKindNetwork
YXResponse * _Nullable VRequest(NSString *url,
                                 NSString *method,
                                 NSDictionary<NSString *, NSString *> * _Nullable headers,
                                 NSData * _Nullable body,
                                 BOOL followRedirects,
                                 NSError * _Nullable * _Nullable error);

BOOL VRequireSuccess(YXResponse *response, NSString *what, NSError * _Nullable * _Nullable error);
NSString * _Nullable VGetText(NSString *url, NSDictionary<NSString *, NSString *> * _Nullable headers, NSString *what, NSError * _Nullable * _Nullable error);
id _Nullable VGetJSON(NSString *url, NSDictionary<NSString *, NSString *> * _Nullable headers, NSString *what, NSError * _Nullable * _Nullable error);
NSString * _Nullable VPostForm(NSString *url, NSArray<NSArray<NSString *> *> *form, NSDictionary<NSString *, NSString *> * _Nullable headers, NSString *what, NSError * _Nullable * _Nullable error);
/// 展开短链：只跟一次重定向；拿不到 Location / 无跳转返回 nil（网络失败也返回 nil）
NSString * _Nullable VExpandRedirect(NSString *url, NSDictionary<NSString *, NSString *> * _Nullable headers);
/// 从 HTML 里抠出 `window.XXX = {...}</script>` 形式的内嵌 JSON 文本
NSString * _Nullable VExtractInlineJSON(NSString *html, NSString *key);

/// 各平台解析器（定义在 YXVideoParsers.m 与 YXVideoParsers2.m）
YXVideoResult * _Nullable YXParseKuaishou(YXDetectedLink *link, NSString *cookie, NSError * _Nullable * _Nullable error);
YXVideoResult * _Nullable YXParseAcFun(YXDetectedLink *link, NSString *cookie, NSError * _Nullable * _Nullable error);
YXVideoResult * _Nullable YXParseWeibo(YXDetectedLink *link, NSString *cookie, NSError * _Nullable * _Nullable error);
YXVideoResult * _Nullable YXParseDouyin(YXDetectedLink *link, NSString *cookie, NSError * _Nullable * _Nullable error);
YXVideoResult * _Nullable YXParseBilibili(YXDetectedLink *link, NSString *cookie, NSError * _Nullable * _Nullable error);
YXVideoResult * _Nullable YXParseXhs(YXDetectedLink *link, NSString *cookie, NSError * _Nullable * _Nullable error);
YXVideoResult * _Nullable YXParsePixiv(YXDetectedLink *link, NSString *cookie, NSError * _Nullable * _Nullable error);

NS_ASSUME_NONNULL_END