//
//  YXAccountStore.h
//  随心下 —— 账号存储（Cookie 存钥匙串）与登录态校验
//

#import <Foundation/Foundation.h>
#import "YXModels.h"

NS_ASSUME_NONNULL_BEGIN

@interface YXAccount : NSObject
@property (nonatomic, copy) NSString *nickname;
@property (nonatomic, copy) NSString *cookie;
@property (nonatomic, assign) NSTimeInterval savedAt;
@end

@interface YXAccountStore : NSObject

+ (instancetype)shared;

- (YXAccount *_Nullable)accountForKey:(NSString *)storageKey;
- (NSString *)cookieForKey:(NSString *)storageKey;
- (BOOL)hasAccountForKey:(NSString *)storageKey;
- (void)saveKey:(NSString *)storageKey nickname:(NSString *)nickname cookie:(NSString *)cookie;
- (void)removeKey:(NSString *)storageKey;
/// 清除全部已保存的平台登录凭证（用于隐私页的本地数据清理）
- (void)removeAllKeys;

/// 校验网盘 Cookie / 令牌（同步阻塞，务必在后台线程调用）：有效返回昵称（可能为空串），无效返回 nil 并带错误说明
- (NSString *_Nullable)validateDrive:(YXSharePlatform)platform cookie:(NSString *)cookie error:(NSError *_Nullable *_Nullable)error;
/// 校验视频平台 Cookie：有效返回昵称（可能为空串），无效返回 nil
- (NSString *_Nullable)validateVideo:(YXVideoPlatform)platform cookie:(NSString *)cookie error:(NSError *_Nullable *_Nullable)error;

@end

NS_ASSUME_NONNULL_END