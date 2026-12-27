//
//  YXDeveloperAuth.h
//  随心下 —— 云公告管理员权限校验
//
//  旧版「选择开发者验证密钥文件」流程已移除，统一改为管理员账号登录：
//  只有已登录且角色为 admin 的账号才能新增、编辑、删除、置顶云公告。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface YXDeveloperAuth : NSObject

/// 校验当前是否已登录管理员账号；未登录时会弹出登录提示并打开账号登录页。
/// - 已是管理员：直接回调 success=YES；
/// - 登录成功且为管理员：回调 success=YES；
/// - 取消登录 / 账号非管理员 / 网络失败：回调 success=NO 并附带 message。
+ (void)verifyFromViewController:(UIViewController *)viewController
                      completion:(void (^)(BOOL success, NSString * _Nullable message))completion;

@end

NS_ASSUME_NONNULL_END