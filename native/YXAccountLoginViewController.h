//
//  YXAccountLoginViewController.h
//  随心下 —— 个人信息 / 账号登录页面
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface YXAccountLoginViewController : UIViewController

/// 以模态方式弹出时是否显示左上角「取消」按钮（设置页 push 进入时不显示）
@property (nonatomic, assign) BOOL showsCancelButton;

/// 登录成功后是否自动关闭当前模态页面（供需要登录后才能继续操作的入口使用）
@property (nonatomic, assign) BOOL dismissOnLoginSuccess;

/// 登录成功后回调（若 dismissOnLoginSuccess=YES，则在模态页面关闭后回调）
@property (nonatomic, copy, nullable) void (^onLoginSuccess)(void);

/// 点击「取消」回调
@property (nonatomic, copy, nullable) void (^onCancel)(void);

@end

NS_ASSUME_NONNULL_END