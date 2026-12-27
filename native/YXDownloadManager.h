//
//  YXDownloadManager.h
//  随心下 —— 多线程分片下载引擎（等价 aria2 的 -s/-x），纯 Objective-C 版
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, YXTaskState) {
    YXTaskStateQueued = 0,
    YXTaskStateRunning = 1,
    YXTaskStatePaused = 2,
    YXTaskStateCompleted = 3,
    YXTaskStateFailed = 4,
};

typedef NS_ENUM(NSInteger, YXTaskKind) {
    YXTaskKindFile = 0,   // 单文件直链
    YXTaskKindDash = 1,   // 视频轨 + 音轨分轨，下载完自动合轨
    YXTaskKindHLS = 2,    // HLS（m3u8）流：多线程下载分片后顺序合并为 .ts
};

@interface YXTask : NSObject
@property (nonatomic, copy) NSString *taskId;
@property (nonatomic, copy) NSString *fileName;
@property (nonatomic, copy) NSString *urlString;
@property (nonatomic, copy) NSString *audioURLString;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *headers;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *audioHeaders;
@property (nonatomic, copy) NSString *source;
@property (nonatomic, assign) NSInteger threads;
@property (nonatomic, assign) YXTaskKind kind;
@property (nonatomic, assign) NSInteger stage;          // 0 视频/文件轨，1 音轨，2 合轨
@property (nonatomic, assign) long long totalBytes;
@property (nonatomic, assign) long long audioSize;
@property (nonatomic, assign) long long receivedBytes;
@property (nonatomic, assign) YXTaskState state;
@property (nonatomic, copy) NSString *errorMessage;
@property (nonatomic, copy) NSString *localName;
@property (nonatomic, copy) NSString *motionURLString;      // 动图（实况照片）的动态视频直链；空 = 普通文件
@property (nonatomic, copy) NSString *localMotionName;       // 动图动态原片落盘文件名（Documents/随心下）
@property (nonatomic, assign) NSTimeInterval createdAt;
@property (nonatomic, assign) NSTimeInterval completedAt;
@property (nonatomic, assign) double speed;             // 运行时速度（字节/秒），不落盘
@property (nonatomic, assign) BOOL cancelled;           // 运行时标记：任务已被删除，在途的下载 / 合并 / 合轨回调不再落盘（不落盘）
@property (nonatomic, assign) BOOL savedToPhotos;        // 运行时标记：视频下载完成后是否已自动存入系统相册（不落盘）

- (NSDictionary *)dictionaryRepresentation;
+ (instancetype)taskWithDictionary:(NSDictionary *)dict;
- (NSString *)stateLabel;
- (double)progress;
@end

/// 当前默认下载线程数（设置里选的「默认线程数」，未设置按 8）
NSInteger YXDefaultDownloadThreads(void);

@protocol YXDownloadManagerDelegate <NSObject>
@optional
- (void)downloadManagerDidUpdate;
- (void)downloadManagerDidFinishTask:(YXTask *)task;
@end

@interface YXDownloadManager : NSObject
@property (nonatomic, strong, readonly) NSMutableArray<YXTask *> *tasks;
@property (nonatomic, weak) id<YXDownloadManagerDelegate> delegate;
@property (nonatomic, assign) NSInteger defaultThreads;

+ (instancetype)shared;

- (NSString *)downloadDirectory;
- (NSURL *)localURLForTask:(YXTask *)task;

/// 新建并开始一个下载任务。threads = 分片连接数（1–32）；传 audioURL 时按「视频轨 + 音轨 + 自动合轨」处理
- (YXTask *)startTaskWithURL:(NSString *)urlString
                    fileName:(NSString *)fileName
                  totalBytes:(long long)totalBytes
                      source:(NSString *)source
                     threads:(NSInteger)threads
                    audioURL:(NSString *)audioURLString
                   audioSize:(long long)audioSize
                     headers:(NSDictionary<NSString *, NSString *> *)headers
                audioHeaders:(NSDictionary<NSString *, NSString *> *)audioHeaders;

/// 动图（实况照片）图片下载：先下静图，完成后自动补下动态视频，再把两者合成为实况照片存入相册（开关打开时）
- (YXTask *)startMotionImageTaskWithURL:(NSString *)urlString
                               fileName:(NSString *)fileName
                              motionURL:(NSString *)motionURLString
                                 source:(NSString *)source
                                threads:(NSInteger)threads
                                headers:(NSDictionary<NSString *, NSString *> *)headers;

/// HLS（m3u8）流下载：取播放列表 → 多线程下载分片 → 顺序合并为 .ts（进度按「已下片段 / 总片段」计）
- (YXTask *)startHlsTaskWithURL:(NSString *)urlString
                       fileName:(NSString *)fileName
                         source:(NSString *)source
                        threads:(NSInteger)threads
                        headers:(NSDictionary<NSString *, NSString *> *)headers;

- (void)pauseTask:(YXTask *)task;
- (void)resumeTask:(YXTask *)task;
/// 删除任务：正在下载 / 已暂停 / 已完成 / 失败都可以删；会立即取消所有连接，并删除临时分片目录
/// removeFile = YES 时同时删除已保存到「文件 › 我的 iPhone › 随心下」里的文件本体（正在下载的任务删除后不会留下残余文件）
- (void)deleteTask:(YXTask *)task removeFile:(BOOL)removeFile;
- (void)pauseAll;
- (void)resumeAll;
/// 清空已完成：删除记录并同时删除已下载的文件本体
- (void)clearCompleted;

/// 探测直链：HEAD，失败时退化为 `Range: bytes=0-0` 的 GET
/// 回调 info: @{@"size": NSNumber(long long), @"acceptsRanges": NSNumber(BOOL), @"fileName": NSString, @"contentType": NSString}
- (void)probeURL:(NSString *)urlString
      completion:(void (^)(NSDictionary *info, NSString *errorMessage))completion;
@end