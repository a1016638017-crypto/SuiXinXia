//
//  YXDownloadManager.m
//  随心下 —— 多线程分片下载引擎（等价 aria2 的 -s/-x），纯 Objective-C 版
//  v2.2：视频 / 图片下载完成后按「设置 › 下载 › 视频 / 图片默认保存到相册」开关（默认开启）自动存入系统相册；未授权会申请权限，被拒绝提示去设置
//

#import "YXDownloadManager.h"
#import "YXUtil.h"
#import "YXPhotoSaver.h"
#import "YXLivePhotoMaker.h"
#import "YXUI.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>

#pragma mark - YXPart（一个分片 / 一条连接）

@interface YXPart : NSObject
@property (nonatomic, copy) NSString *taskId;
@property (nonatomic, assign) NSInteger stage;
@property (nonatomic, assign) NSInteger index;
@property (nonatomic, assign) long long start;       // 分片起始偏移（含）
@property (nonatomic, assign) long long expected;    // 期望字节数；0 = 未知（不校验）
@property (nonatomic, copy) NSString *path;
@property (nonatomic, assign) long long written;
@property (nonatomic, assign) BOOL finished;
@property (nonatomic, copy) NSString *errorMessage;
@property (nonatomic, assign) BOOL retryable;
@end
@implementation YXPart
@end

#pragma mark - YXTask

@implementation YXTask

- (NSDictionary *)dictionaryRepresentation {
    return @{
        @"taskId": self.taskId ?: @"",
        @"fileName": self.fileName ?: @"",
        @"urlString": self.urlString ?: @"",
        @"audioURLString": self.audioURLString ?: @"",
        @"headers": self.headers ?: @{},
        @"audioHeaders": self.audioHeaders ?: @{},
        @"source": self.source ?: @"",
        @"threads": @(self.threads),
        @"kind": @(self.kind),
        @"stage": @(self.stage),
        @"totalBytes": @(self.totalBytes),
        @"audioSize": @(self.audioSize),
        @"receivedBytes": @(self.receivedBytes),
        @"state": @(self.state),
        @"errorMessage": self.errorMessage ?: @"",
        @"localName": self.localName ?: @"",
        @"motionURLString": self.motionURLString ?: @"",
        @"localMotionName": self.localMotionName ?: @"",
        @"createdAt": @(self.createdAt),
        @"completedAt": @(self.completedAt),
    };
}

+ (instancetype)taskWithDictionary:(NSDictionary *)dict {
    YXTask *t = [YXTask new];
    t.taskId = [dict[@"taskId"] isKindOfClass:[NSString class]] ? dict[@"taskId"] : [[NSUUID UUID] UUIDString];
    t.fileName = [dict[@"fileName"] isKindOfClass:[NSString class]] ? dict[@"fileName"] : @"download";
    t.urlString = [dict[@"urlString"] isKindOfClass:[NSString class]] ? dict[@"urlString"] : @"";
    t.audioURLString = [dict[@"audioURLString"] isKindOfClass:[NSString class]] ? dict[@"audioURLString"] : @"";
    t.headers = [dict[@"headers"] isKindOfClass:[NSDictionary class]] ? dict[@"headers"] : @{};
    t.audioHeaders = [dict[@"audioHeaders"] isKindOfClass:[NSDictionary class]] ? dict[@"audioHeaders"] : @{};
    t.source = [dict[@"source"] isKindOfClass:[NSString class]] ? dict[@"source"] : @"";
    t.threads = MIN(MAX([dict[@"threads"] integerValue], 1), 32);
    NSInteger kindValue = [dict[@"kind"] integerValue];
    t.kind = kindValue == 1 ? YXTaskKindDash : (kindValue == 2 ? YXTaskKindHLS : YXTaskKindFile);
    t.stage = [dict[@"stage"] integerValue];
    t.totalBytes = [dict[@"totalBytes"] longLongValue];
    t.audioSize = [dict[@"audioSize"] longLongValue];
    t.receivedBytes = [dict[@"receivedBytes"] longLongValue];
    t.state = [dict[@"state"] integerValue];
    t.errorMessage = [dict[@"errorMessage"] isKindOfClass:[NSString class]] ? dict[@"errorMessage"] : @"";
    t.localName = [dict[@"localName"] isKindOfClass:[NSString class]] ? dict[@"localName"] : @"";
    t.motionURLString = [dict[@"motionURLString"] isKindOfClass:[NSString class]] ? dict[@"motionURLString"] : @"";
    t.localMotionName = [dict[@"localMotionName"] isKindOfClass:[NSString class]] ? dict[@"localMotionName"] : @"";
    t.createdAt = [dict[@"createdAt"] doubleValue];
    t.completedAt = [dict[@"completedAt"] doubleValue];
    return t;
}

- (NSString *)stateLabel {
    switch (self.state) {
        case YXTaskStateQueued: return @"等待中";
        case YXTaskStateRunning: return (self.kind == YXTaskKindDash && self.stage == 2) ? @"合轨中" : @"下载中";
        case YXTaskStatePaused: return @"已暂停";
        case YXTaskStateCompleted: return @"已完成";
        case YXTaskStateFailed: return @"失败";
    }
    return @"";
}

- (double)progress {
    if (self.state == YXTaskStateCompleted) return 1.0;
    long long total = self.totalBytes + (self.kind == YXTaskKindDash ? MAX(0, self.audioSize) : 0);
    if (total > 0) return MIN(1.0, MAX(0.0, (double)self.receivedBytes / (double)total));
    return 0;
}

@end

#pragma mark - YXMuxer（视频轨 + 音轨 → mp4，用 AVFoundation 直通合轨）

@interface YXMuxer : NSObject
+ (BOOL)muxVideo:(NSString *)videoPath audio:(NSString *)audioPath output:(NSString *)outputPath error:(NSString **)errorMessage;
@end

@implementation YXMuxer

+ (BOOL)muxVideo:(NSString *)videoPath audio:(NSString *)audioPath output:(NSString *)outputPath error:(NSString **)errorMessage {
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:outputPath]) [fm removeItemAtPath:outputPath error:nil];

    AVURLAsset *videoAsset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:videoPath] options:nil];
    AVURLAsset *audioAsset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:audioPath] options:nil];
    AVAssetTrack *videoTrack = [[videoAsset tracksWithMediaType:AVMediaTypeVideo] firstObject];
    if (!videoTrack) {
        if (errorMessage) *errorMessage = @"合轨失败：读不到视频轨（格式可能不受 iOS 支持）";
        return NO;
    }

    AVMutableComposition *composition = [AVMutableComposition composition];
    NSError *err = nil;
    CMTime videoDuration = videoAsset.duration;
    AVMutableCompositionTrack *compositionVideo = [composition addMutableTrackWithMediaType:AVMediaTypeVideo preferredTrackID:kCMPersistentTrackID_Invalid];
    [compositionVideo insertTimeRange:CMTimeRangeMake(kCMTimeZero, videoDuration) ofTrack:videoTrack atTime:kCMTimeZero error:&err];
    if (err) {
        if (errorMessage) *errorMessage = [NSString stringWithFormat:@"合轨失败：%@", err.localizedDescription];
        return NO;
    }

    AVAssetTrack *audioTrack = [[audioAsset tracksWithMediaType:AVMediaTypeAudio] firstObject];
    if (audioTrack) {
        CMTime audioDuration = audioAsset.duration;
        CMTime useDuration = CMTimeCompare(audioDuration, videoDuration) < 0 ? audioDuration : videoDuration;
        AVMutableCompositionTrack *compositionAudio = [composition addMutableTrackWithMediaType:AVMediaTypeAudio preferredTrackID:kCMPersistentTrackID_Invalid];
        [compositionAudio insertTimeRange:CMTimeRangeMake(kCMTimeZero, useDuration) ofTrack:audioTrack atTime:kCMTimeZero error:&err];
        if (err) {
            if (errorMessage) *errorMessage = [NSString stringWithFormat:@"合轨失败：%@", err.localizedDescription];
            return NO;
        }
    }

    AVAssetExportSession *exportSession = [AVAssetExportSession exportSessionWithAsset:composition presetName:AVAssetExportPresetPassthrough];
    if (!exportSession) {
        if (errorMessage) *errorMessage = @"合轨失败：无法创建导出会话";
        return NO;
    }
    exportSession.outputURL = [NSURL fileURLWithPath:outputPath];
    exportSession.outputFileType = AVFileTypeMPEG4;
    exportSession.shouldOptimizeForNetworkUse = YES;

    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    [exportSession exportAsynchronouslyWithCompletionHandler:^{
        dispatch_semaphore_signal(semaphore);
    }];
    dispatch_semaphore_wait(semaphore, DISPATCH_TIME_FOREVER);

    if (exportSession.status != AVAssetExportSessionStatusCompleted) {
        if (errorMessage) {
            NSString *reason = exportSession.error.localizedDescription ?: @"未知错误";
            *errorMessage = [NSString stringWithFormat:@"合轨失败：%@", reason];
        }
        return NO;
    }
    return YES;
}

@end

NSInteger YXDefaultDownloadThreads(void) {
    NSInteger threads = [YXDownloadManager shared].defaultThreads;
    if (threads <= 0) threads = [[NSUserDefaults standardUserDefaults] integerForKey:@"defaultThreads"];
    if (threads <= 0) threads = 8;
    return MIN(MAX(threads, 1), 32);
}

#pragma mark - YXDownloadManager

@interface YXDownloadManager () <NSURLSessionDownloadDelegate>
@end

@implementation YXDownloadManager {
    NSMutableDictionary<NSNumber *, YXPart *> *_partsByTaskId;          // NSURLSessionTask.taskIdentifier -> part
    NSMutableDictionary<NSNumber *, NSURLSessionDownloadTask *> *_downloadByTaskId;
    NSMutableDictionary<NSString *, NSMutableArray<YXPart *> *> *_partsByKey;   // "taskId#stage" -> 当前阶段的全部 part
    NSURLSession *_session;
    NSOperationQueue *_delegateQueue;
    BOOL _notifyScheduled;
    NSMutableDictionary<NSString *, NSNumber *> *_speedTime;
    NSMutableDictionary<NSString *, NSNumber *> *_speedBytes;
    NSMutableDictionary<NSString *, NSNumber *> *_retryCountByTaskId;    // 自动重试次数（仅运行时）
    NSMutableDictionary<NSString *, NSNumber *> *_retryTokenByTaskId;    // 重试令牌：暂停 / 删除 / 重新开始后让旧定时块失效
    NSMutableDictionary<NSString *, NSNumber *> *_retryPendingByTaskId;  // 是否已有排队的自动重试
    NSString *_tasksFile;
    NSString *_workRoot;
}

+ (instancetype)shared {
    static YXDownloadManager *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [YXDownloadManager new];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _tasks = [NSMutableArray array];
        _partsByTaskId = [NSMutableDictionary dictionary];
        _downloadByTaskId = [NSMutableDictionary dictionary];
        _partsByKey = [NSMutableDictionary dictionary];
        _speedTime = [NSMutableDictionary dictionary];
        _speedBytes = [NSMutableDictionary dictionary];
        _retryCountByTaskId = [NSMutableDictionary dictionary];
        _retryTokenByTaskId = [NSMutableDictionary dictionary];
        _retryPendingByTaskId = [NSMutableDictionary dictionary];

        NSInteger saved = [[NSUserDefaults standardUserDefaults] integerForKey:@"defaultThreads"];
        _defaultThreads = saved > 0 ? MIN(MAX(saved, 1), 32) : 8;

        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *support = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES) firstObject];
        [fm createDirectoryAtPath:support withIntermediateDirectories:YES attributes:nil error:nil];
        _tasksFile = [support stringByAppendingPathComponent:@"tasks.json"];
        _workRoot = [[NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES) firstObject] stringByAppendingPathComponent:@"YXWork"];
        [fm createDirectoryAtPath:_workRoot withIntermediateDirectories:YES attributes:nil error:nil];
        [self downloadDirectory];   // 确保 Documents/随心下 存在

        _delegateQueue = [NSOperationQueue new];
        _delegateQueue.maxConcurrentOperationCount = 1;
        NSURLSessionConfiguration *config = [NSURLSessionConfiguration defaultSessionConfiguration];
        config.HTTPShouldSetCookies = NO;
        config.HTTPCookieAcceptPolicy = NSHTTPCookieAcceptPolicyNever;
        config.timeoutIntervalForRequest = 30;
        config.timeoutIntervalForResource = 60 * 60 * 24;
        config.HTTPMaximumConnectionsPerHost = 64;
        // 切换 Wi-Fi / 蜂窝网络期间允许等待网络恢复，而不是立刻失败
        if (@available(iOS 11.0, *)) config.waitsForConnectivity = YES;
        _session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:_delegateQueue];

        [self load];
    }
    return self;
}

#pragma mark 持久化

- (void)load {
    NSData *data = [NSData dataWithContentsOfFile:_tasksFile];
    if (!data) return;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![obj isKindOfClass:[NSArray class]]) return;
    for (NSDictionary *dict in (NSArray *)obj) {
        if (![dict isKindOfClass:[NSDictionary class]]) continue;
        YXTask *t = [YXTask taskWithDictionary:dict];
        // 上次被杀进程时还在跑的任务，恢复为「已暂停」，用户点继续即可续传
        if (t.state == YXTaskStateRunning || t.state == YXTaskStateQueued) t.state = YXTaskStatePaused;
        [_tasks addObject:t];
    }
}

- (void)persist {
    NSMutableArray *array = [NSMutableArray array];
    @synchronized (self) {
        for (YXTask *t in _tasks) [array addObject:[t dictionaryRepresentation]];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:array options:0 error:nil];
    if (data) [data writeToFile:_tasksFile atomically:YES];
}

#pragma mark 目录与工具

- (NSString *)downloadDirectory {
    NSString *docs = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    NSString *dir = [docs stringByAppendingPathComponent:@"随心下"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

- (NSString *)workDirectoryForTaskId:(NSString *)taskId {
    NSString *dir = [_workRoot stringByAppendingPathComponent:taskId];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

- (NSURL *)localURLForTask:(YXTask *)task {
    if (task.localName.length == 0) return nil;
    return [NSURL fileURLWithPath:[[self downloadDirectory] stringByAppendingPathComponent:task.localName]];
}

- (YXTask *)taskWithId:(NSString *)taskId {
    @synchronized (self) {
        for (YXTask *t in _tasks) {
            if ([t.taskId isEqualToString:taskId]) return t;
        }
    }
    return nil;
}

- (NSString *)keyForTaskId:(NSString *)taskId stage:(NSInteger)stage {
    return [NSString stringWithFormat:@"%@#%ld", taskId, (long)stage];
}

- (NSString *)sanitizedFileName:(NSString *)name {
    if (![name isKindOfClass:[NSString class]]) return @"download";
    NSCharacterSet *illegal = [NSCharacterSet characterSetWithCharactersInString:@"/\\:*?\"<>|\n\r\t"];
    NSString *clean = [[name componentsSeparatedByCharactersInSet:illegal] componentsJoinedByString:@"_"];
    return [clean stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (NSString *)uniqueDestinationForName:(NSString *)name inDirectory:(NSString *)dir {
    NSString *base = [name stringByDeletingPathExtension];
    NSString *ext = [name pathExtension];
    NSString *candidate = [dir stringByAppendingPathComponent:name];
    NSInteger counter = 1;
    while ([[NSFileManager defaultManager] fileExistsAtPath:candidate]) {
        NSString *next = ext.length ? [NSString stringWithFormat:@"%@ (%ld).%@", base, (long)counter, ext]
                                    : [NSString stringWithFormat:@"%@ (%ld)", base, (long)counter];
        candidate = [dir stringByAppendingPathComponent:next];
        counter++;
    }
    return candidate;
}

- (void)notifyUpdate {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self notifyUpdate]; });
        return;
    }
    @synchronized (self) {
        if (_notifyScheduled) return;
        _notifyScheduled = YES;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        YXDownloadManager *strong = weakSelf;
        if (!strong) return;
        @synchronized (strong) { strong->_notifyScheduled = NO; }
        if ([strong.delegate respondsToSelector:@selector(downloadManagerDidUpdate)]) {
            [strong.delegate downloadManagerDidUpdate];
        }
    });
}

#pragma mark 任务入口

- (YXTask *)startTaskWithURL:(NSString *)urlString
                    fileName:(NSString *)fileName
                  totalBytes:(long long)totalBytes
                      source:(NSString *)source
                     threads:(NSInteger)threads
                    audioURL:(NSString *)audioURLString
                   audioSize:(long long)audioSize
                     headers:(NSDictionary<NSString *, NSString *> *)headers
                audioHeaders:(NSDictionary<NSString *, NSString *> *)audioHeaders {
    YXTask *t = [YXTask new];
    t.taskId = [[NSUUID UUID] UUIDString];
    NSString *cleanName = [self sanitizedFileName:fileName];
    t.fileName = cleanName.length ? cleanName : @"download";
    t.urlString = urlString ?: @"";
    t.audioURLString = audioURLString ?: @"";
    NSMutableDictionary *safeHeaders = [NSMutableDictionary dictionary];
    [headers enumerateKeysAndObjectsUsingBlock:^(id key, id value, BOOL *stop) {
        if ([key isKindOfClass:[NSString class]] && [value isKindOfClass:[NSString class]]) safeHeaders[key] = value;
    }];
    t.headers = safeHeaders;
    NSMutableDictionary *safeAudioHeaders = [NSMutableDictionary dictionary];
    [audioHeaders enumerateKeysAndObjectsUsingBlock:^(id key, id value, BOOL *stop) {
        if ([key isKindOfClass:[NSString class]] && [value isKindOfClass:[NSString class]]) safeAudioHeaders[key] = value;
    }];
    t.audioHeaders = safeAudioHeaders;
    t.source = source.length ? source : @"直链";
    t.threads = MIN(MAX(threads, 1), 32);
    t.kind = t.audioURLString.length ? YXTaskKindDash : YXTaskKindFile;
    t.stage = 0;
    t.totalBytes = MAX(0, totalBytes);
    t.audioSize = MAX(0, audioSize);
    t.state = YXTaskStateQueued;
    t.createdAt = [[NSDate date] timeIntervalSince1970];

    @synchronized (self) { [_tasks insertObject:t atIndex:0]; }
    [self notifyUpdate];
    [self persist];
    [self beginTask:t];
    return t;
}

- (YXTask *)startMotionImageTaskWithURL:(NSString *)urlString
                               fileName:(NSString *)fileName
                              motionURL:(NSString *)motionURLString
                                 source:(NSString *)source
                                threads:(NSInteger)threads
                                headers:(NSDictionary<NSString *, NSString *> *)headers {
    YXTask *t = [self startTaskWithURL:urlString fileName:fileName totalBytes:0 source:source threads:threads audioURL:nil audioSize:0 headers:headers audioHeaders:nil];
    t.motionURLString = motionURLString ?: @"";
    [self persist];
    return t;
}

#pragma mark - 网络切换 / 自动重试

- (void)cancelPendingAutoRetryForTaskId:(NSString *)taskId {
    if (taskId.length == 0) return;
    NSInteger token = [_retryTokenByTaskId[taskId] integerValue] + 1;
    _retryTokenByTaskId[taskId] = @(token);
    [_retryPendingByTaskId removeObjectForKey:taskId];
}

- (void)resetRetryStateForTaskId:(NSString *)taskId {
    if (taskId.length == 0) return;
    [_retryCountByTaskId removeObjectForKey:taskId];
    [_retryPendingByTaskId removeObjectForKey:taskId];
    NSInteger token = [_retryTokenByTaskId[taskId] integerValue] + 1;
    _retryTokenByTaskId[taskId] = @(token);
}

- (BOOL)isRecoverableNetworkError:(NSError *)error {
    if (![error.domain isEqualToString:NSURLErrorDomain]) return NO;
    switch (error.code) {
        case NSURLErrorTimedOut:
        case NSURLErrorCancelled:               // 运行中被系统取消（切换网络时可能出现），用户主动暂停会先置 Paused 并清空分片表
        case NSURLErrorCannotFindHost:
        case NSURLErrorCannotConnectToHost:
        case NSURLErrorNetworkConnectionLost:
        case NSURLErrorDNSLookupFailed:
        case NSURLErrorNotConnectedToInternet:
        case NSURLErrorInternationalRoamingOff:
        case NSURLErrorCallIsActive:
        case NSURLErrorDataNotAllowed:
            return YES;
        default:
            return NO;
    }
}

- (void)scheduleAutoRetryForTaskId:(NSString *)taskId {
    dispatch_async(dispatch_get_main_queue(), ^{
        YXTask *t = [self taskWithId:taskId];
        if (!t || t.cancelled || t.state != YXTaskStateRunning) return;
        if ([_retryPendingByTaskId[taskId] boolValue]) return;   // 同一次故障的不同分片回调只触发一次重试
        if (t.kind == YXTaskKindHLS) {
            [self failTaskId:taskId message:@"网络连接中断，请检查网络后点按重试"];
            return;
        }
        NSInteger count = [_retryCountByTaskId[taskId] integerValue];
        if (count >= 6) {
            [self failTaskId:taskId message:@"网络多次中断，请检查网络后点按重试"];
            return;
        }
        count++;
        _retryCountByTaskId[taskId] = @(count);
        _retryPendingByTaskId[taskId] = @YES;
        NSInteger token = [_retryTokenByTaskId[taskId] integerValue] + 1;
        _retryTokenByTaskId[taskId] = @(token);
        t.speed = 0;
        t.errorMessage = [NSString stringWithFormat:@"网络波动，正在自动重试（第 %ld 次）…", (long)count];
        [self cancelStageForTask:t];
        [self notifyUpdate];
        NSTimeInterval delay = MIN(0.8 + 0.6 * count, 4.0);
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            YXDownloadManager *strong = weakSelf;
            if (!strong) return;
            if ([strong->_retryTokenByTaskId[taskId] integerValue] != token) return;
            [strong->_retryPendingByTaskId removeObjectForKey:taskId];
            YXTask *task = [strong taskWithId:taskId];
            if (!task || task.cancelled || task.state != YXTaskStateRunning) return;
            task.errorMessage = @"";
            [strong startStageForTask:task stage:task.stage];
        });
    });
}

- (void)beginTask:(YXTask *)task {
    if (task.state == YXTaskStateRunning) return;
    [self resetRetryStateForTaskId:task.taskId];
    task.state = YXTaskStateRunning;
    task.errorMessage = @"";
    task.speed = 0;
    [self notifyUpdate];
    [self persist];
    if (task.kind == YXTaskKindHLS) {
        [self startHlsForTask:task];
        return;
    }
    [self startStageForTask:task stage:task.stage];
}

#pragma mark HLS（m3u8）流下载

- (YXTask *)startHlsTaskWithURL:(NSString *)urlString
                       fileName:(NSString *)fileName
                         source:(NSString *)source
                        threads:(NSInteger)threads
                        headers:(NSDictionary<NSString *, NSString *> *)headers {
    YXTask *t = [YXTask new];
    t.taskId = [[NSUUID UUID] UUIDString];
    NSString *cleanName = [self sanitizedFileName:fileName];
    t.fileName = cleanName.length ? cleanName : @"hls.ts";
    t.urlString = urlString ?: @"";
    t.audioURLString = @"";
    NSMutableDictionary *safeHeaders = [NSMutableDictionary dictionary];
    [headers enumerateKeysAndObjectsUsingBlock:^(id key, id value, BOOL *stop) {
        if ([key isKindOfClass:[NSString class]] && [value isKindOfClass:[NSString class]]) safeHeaders[key] = value;
    }];
    t.headers = safeHeaders;
    t.audioHeaders = @{};
    t.source = source.length ? source : @"HLS";
    t.threads = MIN(MAX(threads, 1), 32);
    t.kind = YXTaskKindHLS;
    t.stage = 0;
    t.totalBytes = 0;
    t.receivedBytes = 0;
    t.audioSize = 0;
    t.state = YXTaskStateQueued;
    t.createdAt = [[NSDate date] timeIntervalSince1970];
    @synchronized (self) { [_tasks insertObject:t atIndex:0]; }
    [self notifyUpdate];
    [self persist];
    [self beginTask:t];
    return t;
}

- (void)startHlsForTask:(YXTask *)task {
    NSString *dir = [self workDirectoryForTaskId:task.taskId];
    NSString *taskId = task.taskId;
    NSString *urlString = task.urlString;
    NSDictionary *headers = task.headers;
    NSInteger threads = MIN(MAX(task.threads, 1), 32);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        [self runHlsTaskId:taskId dir:dir urlString:urlString headers:headers threads:threads];
    });
}

- (NSData *)hlsFetch:(NSString *)urlString headers:(NSDictionary<NSString *, NSString *> *)headers {
    NSURL *url = [NSURL URLWithString:urlString ?: @""];
    if (!url) return nil;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:30];
    [headers enumerateKeysAndObjectsUsingBlock:^(NSString *field, NSString *value, BOOL *stop) {
        [request setValue:value forHTTPHeaderField:field];
    }];
    __block NSData *output = nil;
    __block NSInteger status = 0;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    NSURLSessionDataTask *task = [_session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        output = error ? nil : data;
        status = [response isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        dispatch_semaphore_signal(sem);
    }];
    [task resume];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)70 * NSEC_PER_SEC));
    if (status < 200 || status >= 300) return nil;
    return output;
}

- (void)runHlsTaskId:(NSString *)taskId dir:(NSString *)dir urlString:(NSString *)urlString headers:(NSDictionary<NSString *, NSString *> *)headers threads:(NSInteger)threads {
    YXTask *task = [self taskWithId:taskId];
    if (!task || task.state != YXTaskStateRunning) return;
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:dir error:nil];
    [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];

    __block NSString *playlistURL = urlString;
    __block NSData *playlistData = [self hlsFetch:playlistURL headers:headers];
    if (!playlistData) { [self failTaskId:taskId message:@"获取 HLS 播放列表失败，请检查网络或重新解析"]; return; }
    NSString *text = [[NSString alloc] initWithData:playlistData encoding:NSUTF8StringEncoding] ?: @"";
    // 主播放列表（多码率）：选带宽最高的一路
    for (int depth = 0; depth < 3 && [text containsString:@"#EXT-X-STREAM-INF"]; depth++) {
        NSArray<NSString *> *lines = [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
        long long bestBandwidth = -1;
        NSString *bestURI = nil;
        for (NSUInteger i = 0; i < lines.count; i++) {
            NSString *line = lines[i];
            if (![line hasPrefix:@"#EXT-X-STREAM-INF"]) continue;
            NSString *uri = nil;
            for (NSUInteger j = i + 1; j < lines.count; j++) {
                NSString *cand = YXTrim(lines[j]);
                if (cand.length && ![cand hasPrefix:@"#"]) { uri = cand; break; }
            }
            if (!uri) continue;
            NSString *bw = YXRegexFirstOpt(@"BANDWIDTH=(\\d+)", line, 1, 0);
            long long value = bw.length ? bw.longLongValue : 0;
            if (value > bestBandwidth) { bestBandwidth = value; bestURI = uri; }
        }
        if (!bestURI) break;
        NSString *nextURL = [NSURL URLWithString:bestURI relativeToURL:[NSURL URLWithString:playlistURL]].absoluteString ?: bestURI;
        NSData *nextData = [self hlsFetch:nextURL headers:headers];
        if (!nextData) break;
        playlistURL = nextURL;
        text = [[NSString alloc] initWithData:nextData encoding:NSUTF8StringEncoding] ?: @"";
    }
    NSMutableArray<NSString *> *segments = [NSMutableArray array];
    NSURL *base = [NSURL URLWithString:playlistURL];
    for (NSString *raw in [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        NSString *line = YXTrim(raw);
        if (line.length == 0 || [line hasPrefix:@"#"]) continue;
        NSString *abs = base ? [NSURL URLWithString:line relativeToURL:base].absoluteString : line;
        if (abs.length) [segments addObject:abs];
    }
    if (segments.count == 0) { [self failTaskId:taskId message:@"HLS 播放列表里没有可下载的分片（可能是加密流）"]; return; }

    NSUInteger total = segments.count;
    NSMutableArray<NSString *> *segPaths = [NSMutableArray arrayWithCapacity:total];
    for (NSUInteger i = 0; i < total; i++) {
        [segPaths addObject:[dir stringByAppendingPathComponent:[NSString stringWithFormat:@"seg_%06lu.ts", (unsigned long)i]]];
    }
    task.totalBytes = (long long)total;
    task.receivedBytes = 0;
    [self notifyUpdate];

    NSUInteger done = 0;
    __block BOOL failed = NO;
    while (done < total) {
        if (task.state != YXTaskStateRunning) return;
        NSUInteger end = MIN(done + (NSUInteger)threads, total);
        dispatch_group_t group = dispatch_group_create();
        for (NSUInteger i = done; i < end; i++) {
            dispatch_group_enter(group);
            NSString *segURL = segments[i];
            NSString *segPath = segPaths[i];
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
                if (task.state == YXTaskStateRunning) {
                    NSData *data = [self hlsFetch:segURL headers:headers];
                    if (data.length) {
                        if (![data writeToFile:segPath atomically:YES]) failed = YES;
                    } else {
                        failed = YES;
                    }
                }
                dispatch_group_leave(group);
            });
        }
        dispatch_group_wait(group, DISPATCH_TIME_FOREVER);
        if (failed) { [self failTaskId:taskId message:@"HLS 分片下载失败，请重试"]; return; }
        done = end;
        task.receivedBytes = (long long)done;
        [self notifyUpdate];
    }
    if (task.state != YXTaskStateRunning) return;

    // 顺序合并为单个 .ts
    NSString *outPath = [dir stringByAppendingPathComponent:@"out.ts"];
    if ([fm fileExistsAtPath:outPath]) [fm removeItemAtPath:outPath error:nil];
    if (![fm createFileAtPath:outPath contents:nil attributes:nil]) { [self failTaskId:taskId message:@"无法写入合并文件"]; return; }
    NSFileHandle *output = [NSFileHandle fileHandleForWritingAtPath:outPath];
    if (!output) { [self failTaskId:taskId message:@"无法写入合并文件"]; return; }
    for (NSUInteger i = 0; i < total; i++) {
        @autoreleasepool {
            NSFileHandle *input = [NSFileHandle fileHandleForReadingAtPath:segPaths[i]];
            if (!input) continue;
            while (YES) {
                @autoreleasepool {
                    NSData *chunk = [input readDataOfLength:4 * 1024 * 1024];
                    if (chunk.length == 0) break;
                    [output writeData:chunk];
                }
            }
            [input closeFile];
            [fm removeItemAtPath:segPaths[i] error:nil];
        }
    }
    [output closeFile];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (task.state == YXTaskStateRunning) [self finishTask:task tempPath:outPath];
    });
}

/// 为一个阶段建立下载：线程数 > 1 且大小已知时切成多个 Range 分片；否则单连接整文件
- (void)startStageForTask:(YXTask *)task stage:(NSInteger)stage {
    NSString *dir = [self workDirectoryForTaskId:task.taskId];
    BOOL isAudioStage = (task.kind == YXTaskKindDash && stage == 1);
    NSString *urlString = isAudioStage ? task.audioURLString : task.urlString;
    NSDictionary<NSString *, NSString *> *headers = isAudioStage ? task.audioHeaders : task.headers;
    long long stageTotal = isAudioStage ? task.audioSize : task.totalBytes;
    NSInteger threads = MIN(MAX(task.threads, 1), 32);
    NSString *key = [self keyForTaskId:task.taskId stage:stage];

    NSURL *url = [NSURL URLWithString:urlString ?: @""];
    if (!url || url.scheme.length == 0) {
        task.state = YXTaskStateFailed;
        task.errorMessage = @"直链地址无效";
        [self notifyUpdate];
        [self persist];
        return;
    }

    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray<YXPart *> *parts = [NSMutableArray array];

    if (threads > 1 && stageTotal >= 512 * 1024) {
        NSInteger n = (NSInteger)MIN((long long)threads, MAX(1LL, stageTotal / (256 * 1024)));
        long long chunk = stageTotal / n;
        long long cursor = 0;
        for (NSInteger i = 0; i < n; i++) {
            long long len = (i == n - 1) ? (stageTotal - cursor) : (chunk + 1);
            YXPart *p = [YXPart new];
            p.taskId = task.taskId;
            p.stage = stage;
            p.index = i;
            p.start = cursor;
            p.expected = len;
            p.path = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"s%ld_p%ld.part", (long)stage, (long)i]];
            NSDictionary *attrs = [fm attributesOfItemAtPath:p.path error:nil];
            // 上次暂停前已经下完的分片直接复用
            if (attrs && [attrs[NSFileSize] longLongValue] == len) {
                p.finished = YES;
                p.written = len;
            }
            [parts addObject:p];
            cursor += len;
        }
    } else {
        YXPart *p = [YXPart new];
        p.taskId = task.taskId;
        p.stage = stage;
        p.index = 0;
        p.start = 0;
        p.expected = 0;     // 单连接整文件：长度由服务器决定，不校验分片大小
        p.path = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"s%ld.out", (long)stage]];
        [parts addObject:p];
    }

    @synchronized (self) { _partsByKey[key] = parts; }

    NSInteger launched = 0;
    for (YXPart *p in parts) {
        if (p.finished) continue;
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
        request.timeoutInterval = 30;
        [headers enumerateKeysAndObjectsUsingBlock:^(NSString *field, NSString *value, BOOL *stop) {
            [request setValue:value forHTTPHeaderField:field];
        }];
        if (p.expected > 0) {
            [request setValue:[NSString stringWithFormat:@"bytes=%lld-%lld", p.start, p.start + p.expected - 1]
           forHTTPHeaderField:@"Range"];
        }
        NSURLSessionDownloadTask *downloadTask = [_session downloadTaskWithRequest:request];
        @synchronized (self) {
            _partsByTaskId[@(downloadTask.taskIdentifier)] = p;
            _downloadByTaskId[@(downloadTask.taskIdentifier)] = downloadTask;
        }
        [downloadTask resume];
        launched++;
    }

    // 所有分片都已在磁盘上（上次暂停前已全部下完）→ 直接进入合并 / 下一阶段
    if (launched == 0) {
        [self stageAllPartsDoneForKey:key];
    }
}

#pragma mark 失败 / 暂停 / 续传 / 删除

- (void)cancelStageForTask:(YXTask *)task {
    @synchronized (self) {
        NSArray<NSNumber *> *identifiers = [_partsByTaskId allKeys];
        for (NSNumber *identifier in identifiers) {
            YXPart *p = _partsByTaskId[identifier];
            if (![p.taskId isEqualToString:task.taskId]) continue;
            [_downloadByTaskId[identifier] cancel];
            [_partsByTaskId removeObjectForKey:identifier];
            [_downloadByTaskId removeObjectForKey:identifier];
        }
        NSString *prefix = [task.taskId stringByAppendingString:@"#"];
        NSArray<NSString *> *keys = [_partsByKey allKeys];
        for (NSString *key in keys) {
            if ([key hasPrefix:prefix]) [_partsByKey removeObjectForKey:key];
        }
    }
    @synchronized (self) {
        [_speedTime removeObjectForKey:task.taskId];
        [_speedBytes removeObjectForKey:task.taskId];
    }
}

- (void)failTaskId:(NSString *)taskId message:(NSString *)message {
    dispatch_async(dispatch_get_main_queue(), ^{
        YXTask *t = [self taskWithId:taskId];
        if (!t || t.state != YXTaskStateRunning) return;
        [self cancelPendingAutoRetryForTaskId:taskId];
        [_retryCountByTaskId removeObjectForKey:taskId];
        [self cancelStageForTask:t];
        t.state = YXTaskStateFailed;
        t.errorMessage = message.length ? message : @"下载失败";
        t.speed = 0;
        [self notifyUpdate];
        [self persist];
    });
}

- (void)pauseTask:(YXTask *)task {
    if (task.state != YXTaskStateRunning && task.state != YXTaskStateQueued) return;
    [self resetRetryStateForTaskId:task.taskId];
    task.state = YXTaskStatePaused;
    task.speed = 0;
    [self cancelStageForTask:task];
    [self notifyUpdate];
    [self persist];
}

- (void)resumeTask:(YXTask *)task {
    if (task.state != YXTaskStatePaused && task.state != YXTaskStateFailed) return;
    task.errorMessage = @"";
    [self beginTask:task];
}

/// 删除任务的工作目录（分片缓存）以及（可选）已保存的文件本体（含动图的动态原片）
- (void)sweepFilesForTaskId:(NSString *)taskId localPath:(NSString *)localPath motionName:(NSString *)motionName removeFile:(BOOL)removeFile {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (taskId.length) [fm removeItemAtPath:[_workRoot stringByAppendingPathComponent:taskId] error:nil];
    if (!removeFile) return;
    NSString *dir = [self downloadDirectory];
    if (localPath.length) [fm removeItemAtPath:localPath error:nil];
    if (motionName.length) [fm removeItemAtPath:[dir stringByAppendingPathComponent:motionName] error:nil];
    // 兜底：按「<静图基名>_动态原片.*」前缀清扫（动态原片可能刚生成、还没来得及记下文件名）
    if (localPath.length) {
        NSString *base = [[localPath lastPathComponent] stringByDeletingPathExtension];
        NSString *prefix = [base stringByAppendingString:@"_动态原片"];
        for (NSString *entry in [fm contentsOfDirectoryAtPath:dir error:nil]) {
            if ([entry hasPrefix:prefix]) [fm removeItemAtPath:[dir stringByAppendingPathComponent:entry] error:nil];
        }
    }
}

- (void)deleteTask:(YXTask *)task removeFile:(BOOL)removeFile {
    if (!task) return;
    // 1) 先打上「已删除」标记并把状态置为非运行：在途的 NSURLSession 回调 / 后台分片合并 / DASH 合轨回调
    //    醒来后看到 state != Running 或 cancelled 就会直接放弃，不会再往「随心下」目录里落盘
    task.cancelled = YES;
    task.state = YXTaskStatePaused;
    task.speed = 0;
    [self resetRetryStateForTaskId:task.taskId];
    // 2) 取消该任务所有在途连接、清掉内存里的分片表
    [self cancelStageForTask:task];
    // 3) 立即删一次：临时分片目录（Caches/YXWork/<taskId>）+ 文件本体（Documents/随心下/<localName>）
    NSURL *localURL = [self localURLForTask:task];
    NSString *localPath = localURL.path;
    NSString *taskId = [task.taskId copy];
    NSString *motionName = [task.localMotionName copy];
    [self sweepFilesForTaskId:taskId localPath:localPath motionName:motionName removeFile:removeFile];
    // 4) 从任务列表移除并落盘
    @synchronized (self) { [_tasks removeObject:task]; }
    [self notifyUpdate];
    [self persist];
    // 5) 兜底清扫：取消连接 / 合并在后台线程收尾时可能刚好又写出文件，稍后再删两遍
    __weak typeof(self) weakSelf = self;
    NSArray<NSNumber *> *delays = @[@1.0, @3.5];
    for (NSNumber *delay in delays) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            YXDownloadManager *s = weakSelf;
            if (!s) return;
            [s sweepFilesForTaskId:taskId localPath:localPath motionName:motionName removeFile:removeFile];
        });
    }
}

- (void)pauseAll {
    NSArray<YXTask *> *snapshot;
    @synchronized (self) { snapshot = [_tasks copy]; }
    for (YXTask *t in snapshot) {
        if (t.state == YXTaskStateRunning || t.state == YXTaskStateQueued) [self pauseTask:t];
    }
}

- (void)resumeAll {
    NSArray<YXTask *> *snapshot;
    @synchronized (self) { snapshot = [_tasks copy]; }
    for (YXTask *t in snapshot) {
        if (t.state == YXTaskStatePaused || t.state == YXTaskStateFailed) [self resumeTask:t];
    }
}

- (void)clearCompleted {
    NSArray<YXTask *> *snapshot;
    @synchronized (self) { snapshot = [_tasks copy]; }
    for (YXTask *t in snapshot) {
        if (t.state == YXTaskStateCompleted) [self deleteTask:t removeFile:YES];
    }
}

#pragma mark 进度

- (long long)receivedBytesForTask:(YXTask *)t {
    if (t.kind == YXTaskKindHLS) return t.receivedBytes;
    long long total = 0;
    if (t.kind == YXTaskKindDash && t.stage >= 1) total += MAX(0, t.totalBytes);
    @synchronized (self) {
        NSArray<YXPart *> *parts = _partsByKey[[self keyForTaskId:t.taskId stage:t.stage]];
        for (YXPart *p in parts) total += p.written;
    }
    return total;
}

#pragma mark 阶段完成 → 合并 → 合轨 → 落盘

- (void)stageAllPartsDoneForKey:(NSString *)key {
    NSArray<YXPart *> *parts;
    @synchronized (self) {
        parts = [_partsByKey[key] copy];
    }
    if (!parts.count) return;
    for (YXPart *p in parts) if (!p.finished) return;
    @synchronized (self) { [_partsByKey removeObjectForKey:key]; }

    YXPart *first = parts.firstObject;
    YXTask *task = [self taskWithId:first.taskId];
    if (!task || task.state != YXTaskStateRunning) return;

    NSString *dir = [self workDirectoryForTaskId:task.taskId];
    NSString *outPath = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"s%ld.out", (long)first.stage]];

    // 单连接整文件：文件已经是 outPath，直接进入下一阶段
    if (parts.count == 1 && [first.path isEqualToString:outPath]) {
        [self stageDidFinishForTask:task stage:first.stage outputPath:outPath];
        return;
    }

    // 多分片：后台按顺序合并成 outPath
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        if ([fm fileExistsAtPath:outPath]) [fm removeItemAtPath:outPath error:nil];
        BOOL created = [fm createFileAtPath:outPath contents:nil attributes:nil];
        NSFileHandle *output = created ? [NSFileHandle fileHandleForWritingAtPath:outPath] : nil;
        if (!output) {
            dispatch_async(dispatch_get_main_queue(), ^{ [self failTaskId:task.taskId message:@"无法写入合并文件"]; });
            return;
        }
        BOOL success = YES;
        for (YXPart *p in parts) {
            @autoreleasepool {
                NSFileHandle *input = [NSFileHandle fileHandleForReadingAtPath:p.path];
                if (!input) { success = NO; break; }
                while (YES) {
                    NSData *chunk = [input readDataOfLength:4 * 1024 * 1024];
                    if (chunk.length == 0) break;
                    [output writeData:chunk];
                }
                [input closeFile];
                [fm removeItemAtPath:p.path error:nil];
            }
        }
        [output closeFile];
        if (!success) {
            [fm removeItemAtPath:outPath error:nil];
            dispatch_async(dispatch_get_main_queue(), ^{ [self failTaskId:task.taskId message:@"分片合并失败"]; });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [self stageDidFinishForTask:task stage:first.stage outputPath:outPath];
        });
    });
}

- (void)stageDidFinishForTask:(YXTask *)task stage:(NSInteger)stage outputPath:(NSString *)outPath {
    if (task.state != YXTaskStateRunning) return;

    // DASH 第 0 阶段（视频轨）完成 → 开始下音轨
    if (task.kind == YXTaskKindDash && stage == 0) {
        task.stage = 1;
        [self resetRetryStateForTaskId:task.taskId];
        [self persist];
        [self startStageForTask:task stage:1];
        return;
    }

    // DASH 第 1 阶段（音轨）完成 → 合轨
    if (task.kind == YXTaskKindDash && stage == 1) {
        task.stage = 2;
        [self notifyUpdate];
        NSString *dir = [self workDirectoryForTaskId:task.taskId];
        NSString *videoPath = [dir stringByAppendingPathComponent:@"s0.out"];
        NSString *muxedPath = [dir stringByAppendingPathComponent:@"out.mp4"];
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            NSString *errorMessage = nil;
            BOOL ok = [YXMuxer muxVideo:videoPath audio:outPath output:muxedPath error:&errorMessage];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (task.state != YXTaskStateRunning) return;
                if (!ok) {
                    task.state = YXTaskStateFailed;
                    task.errorMessage = errorMessage.length ? errorMessage : @"合轨失败";
                    task.speed = 0;
                    [self notifyUpdate];
                    [self persist];
                    return;
                }
                [self finishTask:task tempPath:muxedPath];
            });
        });
        return;
    }

    [self finishTask:task tempPath:outPath];
}

- (void)finishTask:(YXTask *)task tempPath:(NSString *)tempPath {
    [self resetRetryStateForTaskId:task.taskId];
    NSFileManager *fm = [NSFileManager defaultManager];
    if (task.cancelled) {
        // 任务已被用户删除：不要把临时文件搬进「随心下」目录
        if (tempPath.length) [fm removeItemAtPath:tempPath error:nil];
        [fm removeItemAtPath:[_workRoot stringByAppendingPathComponent:task.taskId] error:nil];
        return;
    }
    NSString *dir = [self downloadDirectory];
    NSString *name = [self sanitizedFileName:task.fileName];
    if (name.length == 0) name = @"download";
    NSString *destination = [self uniqueDestinationForName:name inDirectory:dir];
    if ([fm fileExistsAtPath:destination]) [fm removeItemAtPath:destination error:nil];

    NSError *err = nil;
    if (![fm moveItemAtPath:tempPath toPath:destination error:&err]) {
        task.state = YXTaskStateFailed;
        task.errorMessage = [NSString stringWithFormat:@"保存文件失败：%@", err.localizedDescription ?: @"未知错误"];
        task.speed = 0;
        [self notifyUpdate];
        [self persist];
        return;
    }

    long long size = [[[fm attributesOfItemAtPath:destination error:nil] objectForKey:NSFileSize] longLongValue];
    task.state = YXTaskStateCompleted;
    task.localName = destination.lastPathComponent;
    task.completedAt = [[NSDate date] timeIntervalSince1970];
    task.totalBytes = size;
    task.receivedBytes = size;
    task.speed = 0;
    task.errorMessage = @"";
    [fm removeItemAtPath:[_workRoot stringByAppendingPathComponent:task.taskId] error:nil];
    @synchronized (self) {
        [_speedTime removeObjectForKey:task.taskId];
        [_speedBytes removeObjectForKey:task.taskId];
    }
    [self notifyUpdate];
    [self persist];
    if ([self.delegate respondsToSelector:@selector(downloadManagerDidFinishTask:)]) {
        [self.delegate downloadManagerDidFinishTask:task];
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:@"YXDownloadManagerDidFinishTaskNotification"
                                                        object:task];

    // 动图（实况照片）图片：自动补下动态原片，开关打开时合成为实况照片存入相册
    if (task.motionURLString.length) {
        [self handleMotionImageTask:task stillPath:destination];
        return;
    }

    // 视频 / 图片下载完成后自动保存到系统相册（「设置 › 下载 › 视频 / 图片默认保存到相册」默认开启）
    // 没给过权限时会自动弹系统权限申请；用户拒绝则跳过，文件仍保留在「随心下」文件夹里。
    if (YXPhotoAutoSaveEnabled() && YXPhotoCanSaveMediaPath(destination)) {
        __weak typeof(self) weakSelf = self;
        YXTask *target = task;
        YXPhotoSaveMedia(destination, ^(BOOL saved, BOOL denied, NSError *error) {
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            NSString *fileName = destination.lastPathComponent.length ? destination.lastPathComponent : (target.fileName ?: @"");
            if (saved) {
                target.savedToPhotos = YES;
                [s notifyUpdate];
                YXShowToast(YXTopViewController(), [NSString stringWithFormat:@"已保存到相册：%@", fileName]);
            } else if (denied) {
                // 未授权 / 之前拒绝过：提示去系统设置里允许「随心下」添加照片
                [s showPhotoDeniedAlertWithName:fileName];
            } else if (error) {
                YXShowAlert(YXTopViewController(), @"未能保存到相册", [NSString stringWithFormat:@"「%@」已下载到「随心下」文件夹，但存入相册失败：%@", fileName, error.localizedDescription]);
            }
        });
    }
}

/// 动图（实况照片）图片下载完成后的收尾：补下动态原片 → （开关打开时）合成为实况照片存入相册
- (void)handleMotionImageTask:(YXTask *)task stillPath:(NSString *)stillPath {
    NSURL *motionURL = [NSURL URLWithString:task.motionURLString ?: @""];
    NSString *fileName = stillPath.lastPathComponent ?: (task.fileName ?: @"动图");
    if (!motionURL || motionURL.scheme.length == 0) {
        // 动态地址无效：退化为普通图片保存
        task.motionURLString = @"";
        if (YXPhotoAutoSaveEnabled() && YXPhotoCanSaveImagePath(stillPath)) {
            YXPhotoSaveImage(stillPath, ^(BOOL saved, BOOL denied, NSError *error) {
                if (saved) { task.savedToPhotos = YES; [self notifyUpdate]; }
                else if (denied) [self showPhotoDeniedAlertWithName:fileName];
            });
        }
        return;
    }
    NSString *ext = motionURL.pathExtension.lowercaseString;
    if (ext.length == 0 || ext.length > 5) ext = @"mp4";
    NSString *base = [stillPath.lastPathComponent stringByDeletingPathExtension];
    NSString *motionName = [self sanitizedFileName:[base stringByAppendingFormat:@"_动态原片.%@", ext]];

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:motionURL];
    request.timeoutInterval = 120;
    [task.headers enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSString *value, BOOL *stop) {
        [request setValue:value forHTTPHeaderField:key];
    }];
    __weak typeof(self) weakSelf = self;
    NSURLSessionDownloadTask *dl = [[NSURLSession sharedSession] downloadTaskWithRequest:request completionHandler:^(NSURL *location, NSURLResponse *response, NSError *error) {
        YXDownloadManager *s = weakSelf;
        if (!s) return;
        NSFileManager *fm = [NSFileManager defaultManager];
        // 下载临时文件只在回调内有效，先搬进缓存目录
        NSString *cached = nil;
        if (!error && location && [fm fileExistsAtPath:location.path]) {
            cached = [[s workDirectoryForTaskId:task.taskId] stringByAppendingPathComponent:[@"motion_src." stringByAppendingString:ext]];
            [fm removeItemAtPath:cached error:nil];
            if (![fm moveItemAtURL:location toURL:[NSURL fileURLWithPath:cached] error:nil]) cached = nil;
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            if (task.cancelled) {
                if (cached) [fm removeItemAtPath:cached error:nil];
                [fm removeItemAtPath:[s workDirectoryForTaskId:task.taskId] error:nil];
                return;
            }
            if (cached == nil) {
                // 动态原片下载失败：静图照常处理（保存到相册），并提示
                YXShowToast(YXTopViewController(), [NSString stringWithFormat:@"动图动态部分下载失败，已只保存静图：%@", fileName]);
                if (YXPhotoAutoSaveEnabled() && YXPhotoCanSaveImagePath(stillPath)) {
                    YXPhotoSaveImage(stillPath, ^(BOOL saved, BOOL denied, NSError *saveError) {
                        if (saved) { task.savedToPhotos = YES; [s notifyUpdate]; }
                        else if (denied) [s showPhotoDeniedAlertWithName:fileName];
                    });
                }
                return;
            }
            NSString *dir = [s downloadDirectory];
            NSString *dest = [s uniqueDestinationForName:motionName inDirectory:dir];
            NSError *moveError = nil;
            if (![fm moveItemAtPath:cached toPath:dest error:&moveError]) {
                YXShowToast(YXTopViewController(), [NSString stringWithFormat:@"动图动态原片保存失败：%@", moveError.localizedDescription ?: @"未知错误"]);
                [fm removeItemAtPath:cached error:nil];
                return;
            }
            [fm removeItemAtPath:[s workDirectoryForTaskId:task.taskId] error:nil];
            task.localMotionName = dest.lastPathComponent;
            [s notifyUpdate];
            [s persist];

            if (!YXPhotoAutoSaveEnabled()) return;   // 开关关闭：只把静图 + 动态原片留在「随心下」文件夹

            [s saveMotionImageToPhotosWithTask:task stillPath:stillPath motionPath:dest];
        });
    }];
    [dl resume];
}

/// 把动图（静图 + 动态原片）合成为实况照片存入相册；失败时降级为「图片 + 视频」分开存
- (void)saveMotionImageToPhotosWithTask:(YXTask *)task stillPath:(NSString *)stillPath motionPath:(NSString *)motionPath {
    NSString *fileName = stillPath.lastPathComponent ?: (task.fileName ?: @"动图");
    __weak typeof(self) weakSelf = self;
    YXLivePhotoMake(stillPath, motionPath, ^(NSString *photoPath, NSString *videoPath, NSError *error) {
        YXDownloadManager *s = weakSelf;
        if (!s) return;
        if (photoPath == nil || videoPath == nil) {
            [s saveMotionImageFallbackSeparately:task stillPath:stillPath motionPath:motionPath toast:nil];
            return;
        }
        YXPhotoSaveLivePhoto(photoPath, videoPath, ^(BOOL saved, BOOL denied, NSError *saveError) {
            [[NSFileManager defaultManager] removeItemAtPath:[photoPath stringByDeletingLastPathComponent] error:nil];
            if (saved) {
                task.savedToPhotos = YES;
                [s notifyUpdate];
                YXShowToast(YXTopViewController(), [NSString stringWithFormat:@"已保存到相册（实况动图）：%@", fileName]);
                return;
            }
            if (denied) {
                [s showPhotoDeniedAlertWithName:fileName];
                return;
            }
            // 实况照片写入失败：降级为静图 + 动态原片（视频）分别保存到相册
            [s saveMotionImageFallbackSeparately:task stillPath:stillPath motionPath:motionPath toast:@"实况照片写入失败，已改为分别保存图片和动态视频"];
        });
    });
}

- (void)saveMotionImageFallbackSeparately:(YXTask *)task stillPath:(NSString *)stillPath motionPath:(NSString *)motionPath toast:(NSString *)toast {
    NSString *fileName = stillPath.lastPathComponent ?: (task.fileName ?: @"动图");
    __block BOOL anySaved = NO;
    __block BOOL anyDenied = NO;
    __weak typeof(self) weakSelf = self;
    void (^after)(void) = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            YXDownloadManager *s = weakSelf;
            if (!s) return;
            if (anySaved) {
                task.savedToPhotos = YES;
                [s notifyUpdate];
                YXShowToast(YXTopViewController(), toast.length ? toast : [NSString stringWithFormat:@"已保存到相册：%@", fileName]);
            }
            if (anyDenied) [s showPhotoDeniedAlertWithName:fileName];
        });
    };
    YXPhotoSaveImage(stillPath, ^(BOOL saved, BOOL denied, NSError *error) {
        if (saved) anySaved = YES;
        if (denied) anyDenied = YES;
    });
    if (YXPhotoCanSaveMediaPath(motionPath)) {
        YXPhotoSaveMedia(motionPath, ^(BOOL saved, BOOL denied, NSError *error) {
            if (saved) anySaved = YES;
            if (denied) anyDenied = YES;
            after();
        });
    } else {
        after();
    }
}

/// 没有相册权限时的提示：一键跳系统设置
- (void)showPhotoDeniedAlertWithName:(NSString *)name {
    UIViewController *top = YXTopViewController();
    if (!top) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"没有相册权限"
                                                                   message:[NSString stringWithFormat:@"「%@」已下载到「随心下」文件夹。要自动把视频 / 图片保存到相册，请在系统设置里允许「随心下」添加照片。", name]
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"去设置" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSURL *url = [NSURL URLWithString:UIApplicationOpenSettingsURLString];
        if (url) [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
    }]];
    [top presentViewController:alert animated:YES completion:nil];
}

#pragma mark NSURLSessionDownloadDelegate

- (void)URLSession:(NSURLSession *)session
      downloadTask:(NSURLSessionDownloadTask *)downloadTask
      didWriteData:(int64_t)bytesWritten
 totalBytesWritten:(int64_t)totalBytesWritten
totalBytesExpectedToWrite:(int64_t)totalBytesExpectedToWrite {
    YXPart *p;
    @synchronized (self) { p = _partsByTaskId[@(downloadTask.taskIdentifier)]; }
    if (!p || p.finished) return;
    p.written = totalBytesWritten;

    YXTask *t = [self taskWithId:p.taskId];
    if (!t || t.state != YXTaskStateRunning) return;
    long long received = [self receivedBytesForTask:t];

    double now = CFAbsoluteTimeGetCurrent();
    double speed = t.speed;
    @synchronized (self) {
        NSNumber *lastTime = _speedTime[t.taskId];
        NSNumber *lastBytes = _speedBytes[t.taskId];
        if (lastTime) {
            double delta = now - lastTime.doubleValue;
            if (delta >= 0.45) {
                double instant = (double)(received - lastBytes.longLongValue) / delta;
                if (instant < 0) instant = 0;
                speed = speed > 0 ? speed * 0.45 + instant * 0.55 : instant;
                _speedTime[t.taskId] = @(now);
                _speedBytes[t.taskId] = @(received);
            }
        } else {
            _speedTime[t.taskId] = @(now);
            _speedBytes[t.taskId] = @(received);
        }
        if (t.kind == YXTaskKindFile && t.totalBytes <= 0 && totalBytesExpectedToWrite > 0) {
            t.totalBytes = totalBytesExpectedToWrite;
        }
        t.receivedBytes = received;
        t.speed = speed;
    }
    [self notifyUpdate];
}

- (void)URLSession:(NSURLSession *)session
      downloadTask:(NSURLSessionDownloadTask *)downloadTask
didFinishDownloadingToURL:(NSURL *)location {
    YXPart *p;
    @synchronized (self) { p = _partsByTaskId[@(downloadTask.taskIdentifier)]; }
    if (!p) return;
    // 任务已被删除 / 已暂停：丢弃系统临时文件，不再写回分片目录
    YXTask *owner = [self taskWithId:p.taskId];
    if (!owner || owner.cancelled || owner.state != YXTaskStateRunning) return;

    NSHTTPURLResponse *http = [downloadTask.response isKindOfClass:[NSHTTPURLResponse class]]
        ? (NSHTTPURLResponse *)downloadTask.response : nil;
    if (http && (http.statusCode < 200 || http.statusCode >= 300)) {
        if (http.statusCode >= 500 || http.statusCode == 408 || http.statusCode == 429) {
            p.retryable = YES;
            p.errorMessage = [NSString stringWithFormat:@"服务器暂时不可用（HTTP %ld）", (long)http.statusCode];
        } else {
            p.errorMessage = [NSString stringWithFormat:@"服务器返回 HTTP %ld，直链可能已过期，请重新解析", (long)http.statusCode];
        }
        return;
    }
    if (p.expected > 0 && http.statusCode != 206) {
        // 请求了 Range 却返回 200：服务器忽略分片，直接给了整文件
        p.errorMessage = @"服务器不支持分片下载，请把线程数改为 1 后重试";
        return;
    }

    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:[p.path stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:nil];
    if ([fm fileExistsAtPath:p.path]) [fm removeItemAtPath:p.path error:nil];
    NSError *moveError = nil;
    if (![fm moveItemAtURL:location toURL:[NSURL fileURLWithPath:p.path] error:&moveError]) {
        p.errorMessage = moveError.localizedDescription ?: @"保存分片失败";
        return;
    }
    long long size = [[[fm attributesOfItemAtPath:p.path error:nil] objectForKey:NSFileSize] longLongValue];
    if (p.expected > 0 && size != p.expected) {
        [fm removeItemAtPath:p.path error:nil];
        p.errorMessage = [NSString stringWithFormat:@"服务器未按分片返回数据（第 %ld 段大小不符），请把线程数改为 1 后重试", (long)(p.index + 1)];
        return;
    }
    p.written = size;
    p.finished = YES;
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    YXPart *p;
    @synchronized (self) {
        p = _partsByTaskId[@(task.taskIdentifier)];
        [_partsByTaskId removeObjectForKey:@(task.taskIdentifier)];
        [_downloadByTaskId removeObjectForKey:@(task.taskIdentifier)];
    }
    if (!p) return;

    YXTask *owner = [self taskWithId:p.taskId];
    if (!owner || owner.cancelled || owner.state != YXTaskStateRunning) {
        // 已暂停 / 已删除：不再触发重试或失败，分片表已由 cancelStageForTask 清理
        return;
    }

    if (error) {
        if (p.finished) return;
        if ([self isRecoverableNetworkError:error]) {
            // 出错后不直接判失败：先自动重试（重连后已完成的分片会复用），连续多次失败才显示失败
            [self scheduleAutoRetryForTaskId:p.taskId];
            return;
        }
        [self failTaskId:p.taskId message:error.localizedDescription ?: @"网络错误"];
        return;
    }
    if (p.errorMessage.length) {
        if (p.retryable) {
            [self scheduleAutoRetryForTaskId:p.taskId];
        } else if ([p.errorMessage containsString:@"不支持分片"] || [p.errorMessage containsString:@"未按分片返回"]) {
            // 服务器忽略 Range：自动降为单连接重试（而不是让「点重试」反复以同样方式失败）
            dispatch_async(dispatch_get_main_queue(), ^{
                YXTask *t = [self taskWithId:p.taskId];
                if (!t || t.state != YXTaskStateRunning) return;
                t.threads = 1;
                [self scheduleAutoRetryForTaskId:t.taskId];
            });
        } else {
            [self failTaskId:p.taskId message:p.errorMessage];
        }
        return;
    }
    [self stageAllPartsDoneForKey:[self keyForTaskId:p.taskId stage:p.stage]];
}

#pragma mark 直链探测（HEAD，失败退化为 Range GET）

- (NSDictionary *)probeInfoFromHTTP:(NSHTTPURLResponse *)http url:(NSURL *)url {
    long long size = http.expectedContentLength;
    NSString *contentRange = [http valueForHTTPHeaderField:@"Content-Range"];
    if (contentRange.length) {
        NSRange slash = [contentRange rangeOfString:@"/"];
        if (slash.location != NSNotFound) size = [[contentRange substringFromIndex:slash.location + 1] longLongValue];
    }
    NSString *accept = [[http valueForHTTPHeaderField:@"Accept-Ranges"] lowercaseString] ?: @"";
    BOOL acceptsRanges = [accept containsString:@"bytes"] || http.statusCode == 206;
    NSString *contentType = [http valueForHTTPHeaderField:@"Content-Type"] ?: @"";
    return @{
        @"size": @(MAX(0, size)),
        @"acceptsRanges": @(acceptsRanges),
        @"fileName": [self fileNameFromHTTP:http url:url],
        @"contentType": contentType,
    };
}

- (NSString *)fileNameFromHTTP:(NSHTTPURLResponse *)http url:(NSURL *)url {
    NSString *disposition = [http valueForHTTPHeaderField:@"Content-Disposition"];
    if (disposition.length) {
        NSRegularExpression *star = [NSRegularExpression regularExpressionWithPattern:@"filename\\*\\s*=\\s*[^']*''([^;]+)" options:NSRegularExpressionCaseInsensitive error:nil];
        NSTextCheckingResult *m = [star firstMatchInString:disposition options:0 range:NSMakeRange(0, disposition.length)];
        if (m && [m rangeAtIndex:1].location != NSNotFound) {
            NSString *raw = [disposition substringWithRange:[m rangeAtIndex:1]];
            NSString *decoded = [raw stringByRemovingPercentEncoding] ?: raw;
            if (decoded.length) return [self sanitizedFileName:decoded];
        }
        NSRegularExpression *plain = [NSRegularExpression regularExpressionWithPattern:@"filename\\s*=\\s*\"?([^\";]+)\"?" options:NSRegularExpressionCaseInsensitive error:nil];
        NSTextCheckingResult *m2 = [plain firstMatchInString:disposition options:0 range:NSMakeRange(0, disposition.length)];
        if (m2 && [m2 rangeAtIndex:1].location != NSNotFound) {
            NSString *raw = [disposition substringWithRange:[m2 rangeAtIndex:1]];
            if (raw.length) return [self sanitizedFileName:raw];
        }
    }
    NSString *last = url.lastPathComponent;
    if (last.length && ![last isEqualToString:@"/"]) {
        NSString *decoded = [last stringByRemovingPercentEncoding] ?: last;
        NSString *clean = [self sanitizedFileName:decoded];
        if (clean.length) return clean;
    }
    return @"download";
}

- (void)probeURL:(NSString *)urlString completion:(void (^)(NSDictionary *, NSString *))completion {
    NSURL *url = [NSURL URLWithString:urlString ?: @""];
    if (!url || url.scheme.length == 0) {
        if (completion) completion(nil, @"链接格式不正确");
        return;
    }
    NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    config.timeoutIntervalForRequest = 20;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:config];
    __block NSURLSessionDataTask *t1 = nil;
    __block NSURLSessionDataTask *t2 = nil;

    t1 = [session dataTaskWithRequest:[self probeRequestWithURL:url method:@"HEAD" rangeProbe:NO]
               completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        if (!error && http && http.statusCode >= 200 && http.statusCode < 400) {
            if (completion) completion([self probeInfoFromHTTP:http url:url], nil);
            [session finishTasksAndInvalidate];
            return;
        }
        // HEAD 不被支持 / 出错：改用 `Range: bytes=0-0` 的 GET
        t2 = [session dataTaskWithRequest:[self probeRequestWithURL:url method:@"GET" rangeProbe:YES]
                 completionHandler:^(NSData *data2, NSURLResponse *response2, NSError *error2) {
            NSHTTPURLResponse *http2 = [response2 isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response2 : nil;
            if (error2 || !http2) {
                if (completion) completion(nil, [NSString stringWithFormat:@"无法连接：%@", error2.localizedDescription ?: @"没有响应"]);
            } else if (http2.statusCode >= 400) {
                if (completion) completion(nil, [NSString stringWithFormat:@"服务器返回 HTTP %ld，直链可能已过期", (long)http2.statusCode]);
            } else {
                if (completion) completion([self probeInfoFromHTTP:http2 url:url], nil);
            }
            [session finishTasksAndInvalidate];
        }];
        [t2 resume];
    }];
    [t1 resume];
}

- (NSURLRequest *)probeRequestWithURL:(NSURL *)url method:(NSString *)method rangeProbe:(BOOL)rangeProbe {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = method;
    request.timeoutInterval = 20;
    if (rangeProbe) [request setValue:@"bytes=0-0" forHTTPHeaderField:@"Range"];
    return request;
}

@end