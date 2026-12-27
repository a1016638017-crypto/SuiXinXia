//
//  YXMusicPlayer.m
//  随心下 —— 音乐播放器实现
//

#import "YXMusicPlayer.h"
#import "YXMusicApi.h"
#import "YXMusicAccount.h"
#import "YXHTTP.h"
#import "YXUI.h"

NSString *const YXMusicPlayerStateDidChange = @"YXMusicPlayerStateDidChange";
NSString *const YXMusicPlayerProgressDidChange = @"YXMusicPlayerProgressDidChange";
NSString *const YXMusicPlayerLyricsDidChange = @"YXMusicPlayerLyricsDidChange";
NSString *const YXMusicPlayerErrorDidChange = @"YXMusicPlayerErrorDidChange";

@interface YXMusicPlayer ()
@property (nonatomic, strong, readwrite) NSArray<NSDictionary *> *queue;
@property (nonatomic, assign, readwrite) NSInteger currentIndex;
@property (nonatomic, strong, readwrite) AVPlayer *player;
@property (nonatomic, assign, readwrite) BOOL isPlaying;
@property (nonatomic, copy, readwrite) NSString *lyricsText;
@property (nonatomic, assign, readwrite) NSTimeInterval currentTime;
@property (nonatomic, assign, readwrite) NSTimeInterval duration;
@property (nonatomic, strong) id timeObserver;
@property (nonatomic, strong) NSURLSessionDataTask *lyricTask;
@property (nonatomic, assign) NSInteger playToken;
@end

@implementation YXMusicPlayer

+ (instancetype)shared {
    static YXMusicPlayer *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [YXMusicPlayer new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _queue = @[];
        _currentIndex = -1;
        _lyricsText = @"";
        _player = [[AVPlayer alloc] init];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onItemDidPlayToEnd:)
                                                     name:AVPlayerItemDidPlayToEndTimeNotification
                                                   object:nil];
        __weak typeof(self) weakSelf = self;
        CMTime interval = CMTimeMakeWithSeconds(0.5, NSEC_PER_SEC);
        _timeObserver = [_player addPeriodicTimeObserverForInterval:interval queue:dispatch_get_main_queue() usingBlock:^(CMTime time) {
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            s.currentTime = CMTimeGetSeconds(time);
            if (isnan(s.currentTime) || s.currentTime < 0) s.currentTime = 0;
            double d = CMTimeGetSeconds(s.player.currentItem.duration);
            if (!isnan(d) && d > 0 && !isinf(d)) s.duration = d;
            [[NSNotificationCenter defaultCenter] postNotificationName:YXMusicPlayerProgressDidChange object:s];
        }];
    }
    return self;
}

- (NSDictionary *)currentSong {
    if (self.currentIndex < 0 || self.currentIndex >= (NSInteger)self.queue.count) return nil;
    return self.queue[(NSUInteger)self.currentIndex];
}

- (void)postState {
    [[NSNotificationCenter defaultCenter] postNotificationName:YXMusicPlayerStateDidChange object:self];
}

- (void)postError:(NSString *)msg {
    [[NSNotificationCenter defaultCenter] postNotificationName:YXMusicPlayerErrorDidChange object:msg];
}

- (void)playSongs:(NSArray<NSDictionary *> *)songs startIndex:(NSInteger)startIndex {
    if (songs.count == 0) return;
    self.queue = songs;
    self.currentIndex = MAX(0, MIN(startIndex, (NSInteger)songs.count - 1));
    [self playCurrent];
}

- (void)playCurrent {
    NSDictionary *song = self.currentSong;
    if (!song) return;
    // 后台 / 静音也可播放
    AVAudioSession *session = [AVAudioSession sharedInstance];
    [session setCategory:AVAudioSessionCategoryPlayback error:nil];
    [session setActive:YES error:nil];

    self.playToken += 1;
    NSInteger token = self.playToken;
    self.lyricsText = @"";
    self.currentTime = 0;
    double d = [song[@"duration"] isKindOfClass:[NSNumber class]] ? [song[@"duration"] doubleValue] : 0;
    self.duration = d;
    [[NSNotificationCenter defaultCenter] postNotificationName:YXMusicPlayerLyricsDidChange object:self];
    [self postState];

    __weak typeof(self) weakSelf = self;
    [YXMusicApi resolvePlayURLForSong:song completion:^(NSURL *url, NSString *error) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s || s.playToken != token) return;
        if (!url) {
            s.isPlaying = NO;
            [s postState];
            [s postError:(error.length ? error : @"无法获取播放地址")];
            return;
        }
        NSMutableDictionary *headers = [NSMutableDictionary dictionary];
        headers[@"User-Agent"] = YXUserAgentIPhone;
        NSString *src = [song[@"source"] isKindOfClass:[NSString class]] ? song[@"source"] : @"";
        if ([src isEqualToString:@"netease"]) headers[@"Referer"] = @"https://music.163.com/";
        else if ([src isEqualToString:@"qq"]) headers[@"Referer"] = @"https://y.qq.com/";
        else if ([src isEqualToString:@"migu"]) headers[@"Referer"] = @"https://music.migu.cn/";
        else if ([src isEqualToString:@"kugou"]) headers[@"Referer"] = @"https://www.kugou.com/";
        else headers[@"Referer"] = @"https://www.kuwo.cn/";
        NSString *musicCookie = YXMusicAccountCookie(src);
        if (musicCookie.length) headers[@"Cookie"] = musicCookie;
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:@{@"AVURLAssetHTTPHeaderFieldsKey": headers}];
        AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:asset];
        [s.player replaceCurrentItemWithPlayerItem:item];
        [s.player play];
        s.isPlaying = YES;
        [s postState];
    }];

    // 异步拉歌词
    [YXMusicApi fetchLyricsForSong:song completion:^(NSString *lrc) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s || s.playToken != token) return;
        NSString *plain = lrc.length ? [YXMusicPlayer plainLyricsFromLRC:lrc] : @"";
        s.lyricsText = plain.length ? plain : @"（暂无歌词）";
        [[NSNotificationCenter defaultCenter] postNotificationName:YXMusicPlayerLyricsDidChange object:s];
    }];
}

- (void)togglePlayPause {
    if (!self.currentSong) return;
    if (self.player.rate > 0.01) {
        [self.player pause];
        self.isPlaying = NO;
    } else {
        if (!self.player.currentItem) { [self playCurrent]; return; }
        [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:nil];
        [[AVAudioSession sharedInstance] setActive:YES error:nil];
        [self.player play];
        self.isPlaying = YES;
    }
    [self postState];
}

- (void)playNext {
    if (self.queue.count == 0) return;
    self.currentIndex = (self.currentIndex + 1) % (NSInteger)self.queue.count;
    [self playCurrent];
}

- (void)playPrevious {
    if (self.queue.count == 0) return;
    if (self.currentTime > 3.0) { [self seekToTime:0]; return; }
    self.currentIndex = (self.currentIndex - 1 + (NSInteger)self.queue.count) % (NSInteger)self.queue.count;
    [self playCurrent];
}

- (void)seekToTime:(NSTimeInterval)time {
    if (!self.player.currentItem) return;
    CMTime t = CMTimeMakeWithSeconds(MAX(0, time), NSEC_PER_SEC);
    [self.player seekToTime:t toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero];
    self.currentTime = MAX(0, time);
    [[NSNotificationCenter defaultCenter] postNotificationName:YXMusicPlayerProgressDidChange object:self];
}

- (void)stop {
    [self.player pause];
    [self.player replaceCurrentItemWithPlayerItem:nil];
    [self.lyricTask cancel];
    self.isPlaying = NO;
    self.currentIndex = -1;
    self.queue = @[];
    self.lyricsText = @"";
    self.currentTime = 0;
    self.duration = 0;
    [self postState];
}

- (void)onItemDidPlayToEnd:(NSNotification *)note {
    if (note.object != self.player.currentItem) return;
    // 单曲循环 / 下一首
    if (self.queue.count <= 1) {
        [self seekToTime:0];
        [self.player play];
        return;
    }
    [self playNext];
}

+ (NSString *)plainLyricsFromLRC:(NSString *)lrc {
    if (lrc.length == 0) return @"";
    // 部分音源返回的是 HTML / JSON 错误文案，直接过滤掉明显的非歌词
    NSString *lower = [lrc lowercaseString];
    if ([lower containsString:@"<html"] || [lower containsString:@"\"error\""]) return @"";
    NSRegularExpression *tagRE = [NSRegularExpression regularExpressionWithPattern:@"\\[[0-9]{1,3}:[0-9]{1,2}(?:[.:][0-9]{1,3})?\\]" options:0 error:nil];
    NSRegularExpression *metaRE = [NSRegularExpression regularExpressionWithPattern:@"^\\[[a-zA-Z]+:.*?\\]\\s*$" options:0 error:nil];
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (NSString *line in [lrc componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        NSString *trim = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (trim.length == 0) continue;
        if ([metaRE firstMatchInString:trim options:0 range:NSMakeRange(0, trim.length)]) continue;
        NSString *clean = [tagRE stringByReplacingMatchesInString:trim options:0 range:NSMakeRange(0, trim.length) withTemplate:@""];
        clean = [clean stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (clean.length > 0) [lines addObject:clean];
    }
    if (lines.count == 0) {
        // 不是 LRC（例如纯文本歌词）
        return [lrc stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
    // 去重连续重复行
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    NSString *last = nil;
    for (NSString *l in lines) {
        if (last && [l isEqualToString:last]) continue;
        [out addObject:l];
        last = l;
    }
    return [out componentsJoinedByString:@"\n"];
}

- (void)dealloc {
    if (_timeObserver) [_player removeTimeObserver:_timeObserver];
}

@end
