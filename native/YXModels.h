//
//  YXModels.h
//  随心下 —— 平台定义 / 链接识别 / 数据模型（移植自云析 iOS 的 Platforms.swift / Models.swift / LinkParsers.swift）
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

#pragma mark - 网盘平台

typedef NS_ENUM(NSInteger, YXSharePlatform) {
    YXSharePlatformQuark = 0,
    YXSharePlatformUC,
    YXSharePlatformXunlei,
    YXSharePlatformBaidu,
    YXSharePlatformC139,
    YXSharePlatformPan123,
    YXSharePlatformPan115,
    YXSharePlatformGuangya,
    YXSharePlatformIlanzou,
    YXSharePlatformLanzou,
};

NSString *YXSharePlatformKey(YXSharePlatform platform);
NSString *YXSharePlatformName(YXSharePlatform platform);
UIColor *YXSharePlatformTint(YXSharePlatform platform);
BOOL YXSharePlatformAvailable(YXSharePlatform platform);
NSString * _Nullable YXSharePlatformLoginURL(YXSharePlatform platform);
NSString *YXSharePlatformCookieDomain(YXSharePlatform platform);
NSArray<NSString *> *YXSharePlatformRequiredCookies(YXSharePlatform platform);
BOOL YXSharePlatformUsesPasswordLogin(YXSharePlatform platform);
NSString *YXSharePlatformLoginUA(YXSharePlatform platform);
NSString * _Nullable YXSharePlatformLoginScript(YXSharePlatform platform);
NSString *YXSharePlatformLoginBenefit(YXSharePlatform platform);
YXSharePlatform YXSharePlatformFromKey(NSString *key);
NSArray<NSNumber *> *YXSharePlatformAll(void);

#pragma mark - 视频平台

typedef NS_ENUM(NSInteger, YXVideoPlatform) {
    YXVideoPlatformDouyin = 0,
    YXVideoPlatformXhs,
    YXVideoPlatformKuaishou,
    YXVideoPlatformWeibo,
    YXVideoPlatformAcfun,
    YXVideoPlatformBilibili,
    YXVideoPlatformPixiv,
    YXVideoPlatformYtdlp,
};

NSString *YXVideoPlatformKey(YXVideoPlatform platform);
NSString *YXVideoPlatformName(YXVideoPlatform platform);
UIColor *YXVideoPlatformTint(YXVideoPlatform platform);
NSString * _Nullable YXVideoPlatformLoginURL(YXVideoPlatform platform);
NSString *YXVideoPlatformCookieDomain(YXVideoPlatform platform);
NSArray<NSString *> *YXVideoPlatformRequiredCookies(YXVideoPlatform platform);
BOOL YXVideoPlatformManualCookieOnly(YXVideoPlatform platform);
BOOL YXVideoPlatformNeedsLogin(YXVideoPlatform platform);
NSString *YXVideoPlatformLoginBenefit(YXVideoPlatform platform);
YXVideoPlatform YXVideoPlatformFromKey(NSString *key);
NSArray<NSNumber *> *YXVideoPlatformAll(void);

/// 账号存储键：@"drive.quark" / @"video.bilibili"
NSString *YXAccountStorageKey(BOOL isVideo, NSInteger platform);

#pragma mark - 分享 / 视频数据模型

@interface YXParsedShare : NSObject
@property (nonatomic, assign) YXSharePlatform platform;
@property (nonatomic, copy) NSString *shareId;
@property (nonatomic, copy) NSString *pwd;
@property (nonatomic, copy) NSString *url;
@end

@interface YXShareSession : NSObject
@property (nonatomic, assign) YXSharePlatform platform;
@property (nonatomic, copy) NSString *shareId;
@property (nonatomic, copy) NSString *token;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *rootId;
@end

@interface YXShareFile : NSObject
@property (nonatomic, copy) NSString *fileId;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) long long size;
@property (nonatomic, assign) BOOL isDir;
@property (nonatomic, copy) NSString *parentId;
@property (nonatomic, copy) NSString *token;
@property (nonatomic, copy) NSString *modified;
+ (instancetype)fileWithId:(NSString *)fileId name:(NSString *)name size:(long long)size isDir:(BOOL)isDir;
@end

@interface YXDownloadLink : NSObject
@property (nonatomic, copy) NSString *fileName;
@property (nonatomic, copy) NSString *url;
@property (nonatomic, assign) long long size;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *headers;
@end

typedef NS_ENUM(NSInteger, YXVideoMediaKind) {
    YXVideoMediaKindVideo = 0,
    YXVideoMediaKindImage = 1,
    YXVideoMediaKindAudio = 2,
};

@interface YXVideoMedia : NSObject
@property (nonatomic, copy) NSString *url;
@property (nonatomic, assign) YXVideoMediaKind kind;
@property (nonatomic, copy) NSString *fileName;
@property (nonatomic, assign) long long size;     // <0 = 未知
@property (nonatomic, assign) BOOL isHLS;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *headers;
@property (nonatomic, copy) NSString *quality;
@property (nonatomic, copy) NSString *audioURL;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *audioHeaders;
@property (nonatomic, copy) NSString *motionURL;
+ (instancetype)videoWithURL:(NSString *)url kind:(YXVideoMediaKind)kind fileName:(NSString *)fileName headers:(NSDictionary *)headers;
@end

@interface YXVideoResult : NSObject
@property (nonatomic, assign) YXVideoPlatform platform;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *author;
@property (nonatomic, copy) NSString *avatar;
@property (nonatomic, copy) NSString *cover;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, assign) long long timestamp;
@property (nonatomic, copy) NSString *url;
@property (nonatomic, strong) NSMutableArray<YXVideoMedia *> *medias;
@property (nonatomic, copy) NSString *notice;
- (NSArray<YXVideoMedia *> *)videos;
- (NSArray<YXVideoMedia *> *)images;
@end

#pragma mark - 链接识别

typedef NS_ENUM(NSInteger, YXDetectedKind) {
    YXDetectedKindNone = 0,
    YXDetectedKindShare,     // 网盘分享
    YXDetectedKindVideo,     // 视频平台
    YXDetectedKindYtdlp,     // 任意其它 http 链接 → yt-dlp 通用解析
};

@interface YXDetectedLink : NSObject
@property (nonatomic, assign) YXDetectedKind kind;
@property (nonatomic, strong, nullable) YXParsedShare *share;
@property (nonatomic, assign) YXVideoPlatform videoPlatform;
@property (nonatomic, copy) NSString *videoKind;   // video / note / photo / status / tv / fid / ac / short / artwork
@property (nonatomic, copy) NSString *videoId;
@property (nonatomic, copy) NSString *url;
- (BOOL)isShortLink;
- (NSString *)displayName;
- (UIColor *)tint;
@end

@interface YXLinkDetector : NSObject
+ (NSString *_Nullable)firstURLInText:(NSString *)text trailing:(NSString *)trailing;
+ (YXParsedShare *_Nullable)parseShare:(NSString *)text;
+ (YXDetectedLink *_Nullable)parseVideo:(NSString *)text;
/// 先视频、再网盘，都不认识但带链接的交给 yt-dlp 通用解析
+ (YXDetectedLink *_Nullable)detect:(NSString *)text;
/// 对展开后的 URL 再做视频链接识别（短链展开用）
+ (YXDetectedLink *_Nullable)parseVideoFromURLString:(NSString *)urlString;
@end

NS_ASSUME_NONNULL_END