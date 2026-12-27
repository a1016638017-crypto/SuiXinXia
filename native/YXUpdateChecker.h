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

/// 启动时调用：若此前已判定为强制更新且当前版本仍低于目标版本，立即切到下载页并锁定底部标签栏；
/// 若当前版本已达到或超过目标版本，解除锁定并清除持久化的强制更新记录。
- (void)enforcePersistedForceUpdateLockIfNeeded;

/// 当前是否处于强制更新锁定状态（锁定下载页、禁止切换到其他标签页）
- (BOOL)isForceUpdateLocked;

@end

NS_ASSUME_NONNULL_END
