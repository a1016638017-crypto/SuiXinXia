//
//  YXAgreementViewController.h
//  随心下 —— 首次启动用户协议与免责声明（同意后才会进入开屏与主界面）
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 首次启动（或协议版本更新后）弹出用户协议与免责声明；已同意则直接回调 onAccepted
void YXPresentFirstLaunchAgreementIfNeeded(UIViewController *host, void (^onAccepted)(void));

NS_ASSUME_NONNULL_END
