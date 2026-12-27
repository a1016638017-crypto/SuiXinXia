//
//  YXMusicPlayer.h
//  随心下 —— 音乐播放器（AVPlayer + 队列 + 歌词 + 进度通知），供搜索页迷你播放器与播放页共用
//

#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const YXMusicPlayerStateDidChange;     // 歌曲 / 播放状态变化
extern NSString *const YXMusicPlayerProgressDidChange;  // 播放进度变化（约 0.5s 一次）
extern NSString *const YXMusicPlayerLyricsDidChange;    // 歌词加载完成
extern NSString *const YXMusicPlayerErrorDidChange;     // 播放出错（object = 错误文案）

@interface YXMusicPlayer : NSObject

@property (nonatomic, strong, readonly) NSArray<NSDictionary *> *queue;
@property (nonatomic, assign, readonly) NSInteger currentIndex;
@property (nonatomic, strong, readonly) AVPlayer *player;
@property (nonatomic, assign, readonly) BOOL isPlaying;
@property (nonatomic, copy, readonly) NSString *lyricsText;
@property (nonatomic, assign, readonly) NSTimeInterval currentTime;
@property (nonatomic, assign, readonly) NSTimeInterval duration;
@property (nonatomic, strong, readonly, nullable) NSDictionary *currentSong;

+ (instancetype)shared;

/// 设置播放队列并从 startIndex 开始播放
- (void)playSongs:(NSArray<NSDictionary *> *)songs startIndex:(NSInteger)startIndex;
- (void)togglePlayPause;
- (void)playNext;
- (void)playPrevious;
- (void)seekToTime:(NSTimeInterval)time;
- (void)stop;

/// LRC 歌词转为纯文本（去掉 [mm:ss.xx] 时间标签和 [ti:] 等元信息）
+ (NSString *)plainLyricsFromLRC:(NSString *)lrc;

@end

NS_ASSUME_NONNULL_END
