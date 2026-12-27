//
//  YXWebLoginViewController.h
//  随心下 —— 网页登录：内嵌 WKWebView 打开平台登录页，轮询 Cookie（或 localStorage 凭证），拿到必需字段后自动校验并保存
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface YXWebLoginViewController : UIViewController

/// 登录并保存成功后（主线程）回调
@property (nonatomic, copy) void (^ _Nullable onLoggedIn)(void);

- (instancetype)initWithIsVideo:(BOOL)isVideo platform:(NSInteger)platform;

/// 音乐平台会员账号网页登录（source: netease / qq）
- (instancetype)initWithMusicSource:(NSString *)source;

@end

NS_ASSUME_NONNULL_END