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

/// 以「添加账号」模式打开时强制显示登录表单（即使当前已登录其他账号），不退出当前账号
@property (nonatomic, assign) BOOL forcesLoginForm;

/// 登录成功后是否自动返回上一页（供「切换账号 › 添加账号」push 场景使用）
@property (nonatomic, assign) BOOL popsOnLoginSuccess;

/// 登录页导航栏标题（默认「账号登录」）
@property (nonatomic, copy, nullable) NSString *loginPageTitle;

/// 登录成功后回调（若 dismissOnLoginSuccess=YES，则在模态页面关闭后回调）
@property (nonatomic, copy, nullable) void (^onLoginSuccess)(void);

/// 点击「取消」回调
@property (nonatomic, copy, nullable) void (^onCancel)(void);

@end

NS_ASSUME_NONNULL_END