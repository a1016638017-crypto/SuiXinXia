//
//  YXUpdateChecker.h
//  随心下 —— GitHub 云端更新检查（update.json 为主，GitHub Releases API 兜底）
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface YXUpdateChecker : NSObject

+ (instancetype)shared;

/// AppDelegate 启动时调用一次：延迟 1 秒查一次，并监听回前台再查
- (void)start;

/// 自动检查（静默；失败不提示）
- (void)checkForUpdates;

/// 设置页「检查更新」用：失败/已是最新时给用户一句提示，成功弹更新弹窗时 message 为 nil
- (void)checkForUpdatesManually:(void (^ _Nullable)(NSString * _Nullable message))completion;

@end

NS_ASSUME_NONNULL_END
