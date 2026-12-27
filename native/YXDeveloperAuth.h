//
//  YXDeveloperAuth.h
//  随心下 —— 云公告开发者身份验证弹窗（选择密钥文件 -> 云端验证）
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface YXDeveloperAuth : NSObject

/// 弹出选择密钥文件弹窗，并交给云端验证开发者身份。
/// 本次运行期间已验证过时会直接返回成功；验证失败会弹窗提示并允许重新选择。
+ (void)verifyFromViewController:(UIViewController *)viewController
                      completion:(void (^)(BOOL success, NSString * _Nullable message))completion;

@end

NS_ASSUME_NONNULL_END