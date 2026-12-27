//
//  YXMusicApi.h
//  随心下 —— 本机内置音乐引擎（不依赖任何外部服务端）
//  直接调用网易云音乐 / QQ 音乐 / 酷狗 / 酷我 / 咪咕音乐的公开接口完成：搜索、分享链接解析（单曲 / 歌单 / 专辑）、
//  播放地址解析（含自动换源）、歌词获取。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const kYXKeyMusicSources;

@interface YXMusicApi : NSObject

/// 音源列表（id / 名称）：网易云、QQ音乐、酷狗、酷我、咪咕
+ (NSArray<NSDictionary<NSString *, NSString *> *> *)allSources;
+ (NSArray<NSString *> *)defaultSourceIDs;
+ (NSArray<NSString *> *)selectedSourceIDs;
+ (void)setSelectedSourceIDs:(NSArray<NSString *> *)ids;
+ (NSString *)sourceDisplayName:(NSString *)source;

/// 判断链接是否属于音乐平台链接（网易云 / QQ音乐 / 酷我 / 酷狗 / 咪咕 / 汽水等）
+ (BOOL)isMusicLinkURL:(NSString *)urlString;
/// 从一段文本中抽出第一个 http(s) 链接
+ (NSString *_Nullable)firstURLInText:(NSString *)text;

/// 搜索歌曲：多音源并发，返回 @{@"type": @"song", @"songs": NSArray, @"errors": NSDictionary}
+ (void)searchKeyword:(NSString *)keyword
              sources:(NSArray<NSString *> *)sources
           completion:(void (^)(NSDictionary *_Nullable result, NSString *_Nullable error))completion;

/// 解析音乐分享链接：支持网易云（单曲 / 歌单 / 专辑，含 163cn.tv 短链）、QQ 音乐（单曲 / 歌单）、酷我单曲
/// 返回 songs（统一歌曲字典）+ title（歌单 / 专辑名或歌曲名）
+ (void)parseMusicLink:(NSString *)url
            completion:(void (^)(NSArray<NSDictionary *> *_Nullable songs, NSString *_Nullable title, NSString *_Nullable error))completion;

/// 异步解析可播放 / 可下载的音频直链； VIP / 版权受限时自动尝试换源（酷我）
+ (void)resolvePlayURLForSong:(NSDictionary *)song
                   completion:(void (^)(NSURL *_Nullable url, NSString *_Nullable error))completion;

/// 下载用：解析播放地址并确定扩展名（mp3 / m4a / flac 等）
+ (void)resolveDownloadForSong:(NSDictionary *)song
                    completion:(void (^)(NSURL *_Nullable url, NSString *ext, NSString *_Nullable error))completion;

/// 获取歌词（LRC 原文，失败返回 nil）
+ (void)fetchLyricsForSong:(NSDictionary *)song
                completion:(void (^)(NSString *_Nullable lrc))completion;

/// 封面地址（直接用歌曲里的 cover 字段）
+ (NSURL *_Nullable)coverURLForSong:(NSDictionary *)song;

@end

NS_ASSUME_NONNULL_END
