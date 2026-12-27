//
//  YXVideoParsers.h
//  随心下 —— 视频平台解析入口（移植自云析 iOS 的 VideoHTTP.swift / SimpleParsers.swift / DouyinParser.swift / BilibiliParser.swift / XhsPixivParsers.swift）
//

#import <Foundation/Foundation.h>
#import "YXModels.h"

NS_ASSUME_NONNULL_BEGIN

/// 保存登录态前的校验：返回昵称（拿不到昵称返回 @""），Cookie 无效返回 nil（同步阻塞，后台线程调用）
NSString * _Nullable YXValidateVideoCookie(YXVideoPlatform platform, NSString *cookie);

/// 解析视频链接（同步阻塞，后台线程调用）；失败返回 nil 并填充 error（code 为 YXVideoErrorKind）
YXVideoResult * _Nullable YXParseVideo(YXDetectedLink *link, NSString *cookie, NSError * _Nullable * _Nullable error);

NS_ASSUME_NONNULL_END