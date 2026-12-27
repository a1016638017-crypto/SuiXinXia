//
//  YXAccountManagementViewController.h
//  随心下 —— 高级管理（一级权限管理二级账号）与账号资料编辑
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 高级管理列表：仅一级权限账号可进入，用于新增 / 编辑 / 移除二级账号
@interface YXAccountManagementViewController : UITableViewController
@end

typedef NS_ENUM(NSInteger, YXAccountEditMode) {
    YXAccountEditModeCreateLevel2 = 0,  // 新增二级账号
    YXAccountEditModeEditLevel2,        // 编辑二级账号
    YXAccountEditModeEditSelf,          // 编辑当前登录账号个人资料
};

/// 账号编辑表单：头像、用户名、密码（只能重设不能查看）
@interface YXAccountEditViewController : UIViewController

- (instancetype)initWithMode:(YXAccountEditMode)mode
            originalUsername:(nullable NSString *)originalUsername
               initialUsername:(nullable NSString *)initialUsername
          initialAvatarBase64:(nullable NSString *)initialAvatarBase64
        initialPermissions:(nullable NSDictionary<NSString *, NSNumber *> *)initialPermissions NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithNibName:(nullable NSString *)nibNameOrNil bundle:(nullable NSBundle *)nibBundleOrNil NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
