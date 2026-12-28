//
//  YXUsageTracker.h
//  随心下 —— 安装首次打开统计（总使用人数）
//
//  统计口径：每次安装（卸载重装算新的一次）首次打开 App 时，向云端
//  usage_stats.json 上报一个随机 install_id，同一安装内重复打开不会重复计数。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const YXUsageStatsDidChangeNotification;

@interface YXUsageTracker : NSObject

+ (instancetype)shared;

/// 最近一次从云端读取 / 上报后缓存的总使用人数（无缓存时为 0）
@property (nonatomic, assign, readonly) NSInteger cachedTotalUsers;

/// App 启动时调用：若本次安装尚未计数，则尝试向云端 +1（失败不阻塞 App，下次启动继续重试）
- (void)recordLaunchIfNeeded;

/// 读取云端 usage_stats.json 中的总使用人数；网络失败时若有缓存则回退缓存。
/// completion 总是在主线程回调。
- (void)fetchTotalUsersWithCompletion:(void (^)(NSInteger totalUsers,
                                                 BOOL fromCache,
                                                 NSString * _Nullable errorMessage))completion;

@end

NS_ASSUME_NONNULL_END