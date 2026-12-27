//
//  YXMusicAccount.h
//  随心下 —— 音乐平台会员账号（Cookie 存钥匙串，用于解析 VIP 歌曲播放 / 下载地址）
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 登录后可用会员权限的平台：网易云音乐、QQ 音乐
NSArray<NSDictionary<NSString *, NSString *> *> *YXMusicAccountPlatforms(void);

NSString *YXMusicAccountStorageKey(NSString *source);
NSString *_Nullable YXMusicAccountCookie(NSString *source);
NSString *YXMusicAccountNickname(NSString *source);
void YXMusicAccountLogout(NSString *source);

/// 校验 Cookie 并保存；completion 在主线程，nickname 为 nil 表示校验未通过
void YXMusicValidateAndSaveAccount(NSString *source, NSString *cookie, void (^completion)(NSString *_Nullable nickname, NSError *_Nullable error));

/// 手动粘贴 Cookie 弹窗
void YXMusicPresentManualCookieLogin(UIViewController *host, NSString *source, void (^ _Nullable onDone)(void));

NS_ASSUME_NONNULL_END
