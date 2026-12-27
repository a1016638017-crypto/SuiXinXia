//
//  YXAccountLoginUI.h
//  随心下 —— 账号登录的通用弹窗流程：手动填写 Cookie / 账号密码登录（123 云盘）
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 校验并保存账号；完成回调在主线程，nickname 为 nil 表示校验未通过
void YXValidateAndSaveAccount(BOOL isVideo, NSInteger platform, NSString *cookie, void (^completion)(NSString * _Nullable nickname, NSError * _Nullable error));

/// 手动填写 Cookie 弹窗（Pixiv 只能这样登录；其它平台作为网页登录失败时的备用方案）
void YXPresentManualCookieLogin(UIViewController *host, BOOL isVideo, NSInteger platform, void (^ _Nullable onDone)(void));

/// 账号密码登录弹窗（123 云盘）
void YXPresentPasswordLogin(UIViewController *host, BOOL isVideo, NSInteger platform, void (^ _Nullable onDone)(void));

NS_ASSUME_NONNULL_END