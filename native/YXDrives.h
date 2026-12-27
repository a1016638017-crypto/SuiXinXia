//
//  YXDrives.h
//  随心下 —— 网盘分享解析器（移植自云析 iOS 的 Drives/*.swift）
//  夸克 / UC / 123云盘 / 百度 / 115 / 光鸭 / 139 / 迅雷 / 蓝奏云
//  同步阻塞接口：务必在后台线程调用
//

#import <Foundation/Foundation.h>
#import "YXModels.h"

NS_ASSUME_NONNULL_BEGIN

@protocol YXShareResolver <NSObject>
/// 打开分享（拿分享会话 / 访问凭证）
- (YXShareSession *_Nullable)openShare:(YXParsedShare *)share cookie:(NSString *)cookie error:(NSError *_Nullable *_Nullable)error;
/// 列目录
- (NSArray<YXShareFile *> *_Nullable)listSession:(YXShareSession *)session dirId:(NSString *)dirId cookie:(NSString *)cookie error:(NSError *_Nullable *_Nullable)error;
/// 取直链（逐条自带请求头）
- (YXDownloadLink *_Nullable)downloadLinkForSession:(YXShareSession *)session file:(YXShareFile *)file cookie:(NSString *)cookie error:(NSError *_Nullable *_Nullable)error;
@end

/// 平台 → 解析器（ilanzou 返回 nil 并带错误）
id<YXShareResolver> _Nullable YXResolverForPlatform(YXSharePlatform platform, NSError *_Nullable *_Nullable error);

// 取一个平台解析器（不抛错版本，ilanzou 返回 nil）
id<YXShareResolver> _Nullable YXResolverForPlatformOrNil(YXSharePlatform platform);

// ---------- 账号校验（同步） ----------
NSString * _Nullable YXQuarkFetchNickname(NSString *cookie, NSError *_Nullable *_Nullable error);
NSString * _Nullable YXUCFetchNickname(NSString *cookie, NSError *_Nullable *_Nullable error);
NSString * _Nullable YXPan123FetchNickname(NSString *token, NSError *_Nullable *_Nullable error);
NSString * _Nullable YXBaiduFetchNickname(NSString *cookie, NSError *_Nullable *_Nullable error);
NSString * _Nullable YXPan115FetchNickname(NSString *cookie, NSError *_Nullable *_Nullable error);
BOOL YX139IsValidCookie(NSString *cookie);
NSString * _Nullable YXXunleiValidate(NSString *stored);
/// 123 云盘账号密码登录（成功返回 JWT）
NSString * _Nullable YXPan123PasswordLogin(NSString *account, NSString *password, NSError *_Nullable *_Nullable error);

NS_ASSUME_NONNULL_END