//
//  YXUserAccountManager.h
//  随心下 —— 管理员账号登录、云端校验与单设备会话管理
//
//  设计说明：
//   - 账号配置文件：GitHub 仓库根目录 users.json（仅保存 PBKDF2 加盐哈希与
//     由密码派生密钥 AES-256-CBC 加密的发布凭证，不保存明文密码）
//   - 在线设备文件：GitHub 仓库根目录 account_sessions.json
//     记录每个账号当前有效设备的 session_id，用于单设备登录互踢
//   - 登录成功后本地钥匙串只保存当前账号、发布凭证、session_id 与设备标识，
//     不保存明文密码
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 账号登录状态变化（登录成功 / 主动退出 / 被其他设备踢下线）时在主线程发出
extern NSString *const YXUserAccountDidChangeNotification;

/// 云公告细粒度权限键（保存在 users.json 的 permissions 对象中；二级账号默认全部开启）
extern NSString *const YXPermissionAnnouncementPublish;
extern NSString *const YXPermissionAnnouncementEdit;
extern NSString *const YXPermissionAnnouncementDelete;

@interface YXUserAccountManager : NSObject

+ (instancetype)shared;

@property (nonatomic, assign, readonly) BOOL isLoggedIn;
/// 兼容旧字段：一级 / 二级权限均为管理员级（可管理云公告）
@property (nonatomic, assign, readonly) BOOL isAdmin;
/// 权限等级：1 = 一级权限（最高），2 = 二级权限，3 = 三级权限（普通用户）
@property (nonatomic, assign, readonly) NSInteger permissionLevel;
/// 权限显示名：一级权限 / 二级权限 / 三级权限
@property (nonatomic, copy, readonly) NSString *permissionTitle;
/// 是否拥有任意云公告管理权限（发布 / 编辑 / 删除任一开启；一级权限恒为 YES）
@property (nonatomic, assign, readonly) BOOL canManageAnnouncements;
/// 云公告发布权限：一级权限恒为 YES；二级权限默认开启、可由一级权限在高级管理中开关
@property (nonatomic, assign, readonly) BOOL canPublishAnnouncements;
/// 云公告编辑（含置顶 / 取消置顶）权限：一级权限恒为 YES；二级权限默认开启
@property (nonatomic, assign, readonly) BOOL canEditAnnouncements;
/// 云公告删除权限：一级权限恒为 YES；二级权限默认开启
@property (nonatomic, assign, readonly) BOOL canDeleteAnnouncements;
/// 当前账号的细粒度权限字典（键为 YXPermission*，值为 NSNumber 布尔）
@property (nonatomic, copy, readonly) NSDictionary<NSString *, NSNumber *> *announcementPermissions;
/// 高级管理权限（管理二级账号）：仅一级权限可用
@property (nonatomic, assign, readonly) BOOL canManageAccounts;
@property (nonatomic, copy, readonly, nullable) NSString *username;
@property (nonatomic, copy, readonly, nullable) NSString *displayName;
@property (nonatomic, copy, readonly, nullable) NSString *role;   // admin / level2 / level3
/// 当前账号头像（Base64 编码的压缩图片，可为空）
@property (nonatomic, copy, readonly, nullable) NSString *avatarBase64;
@property (nonatomic, copy, readonly, nullable) NSString *token;  // 仅一级 / 二级账号可用，内存中保存
@property (nonatomic, copy, readonly, nullable) NSString *sessionID;

/// 读取并校验云端 users.json 中的用户名密码；校验通过后解密发布凭证并写入
/// 云端 account_sessions.json（覆盖该账号旧设备的会话，实现单设备登录）。
/// completion 总是在主线程回调。
- (void)loginWithUsername:(NSString *)username
                 password:(NSString *)password
               completion:(void (^)(BOOL success, NSString * _Nullable message))completion;

#pragma mark - 格式校验

/// 校验用户名格式，合法返回 nil，否则返回提示文案
+ (nullable NSString *)validationMessageForUsername:(NSString *)username;
/// 校验密码格式（超过 9 位，含数字、大写、小写、特殊符号），合法返回 nil
+ (nullable NSString *)validationMessageForPassword:(NSString *)password;

#pragma mark - 个人资料（全部登录账号可用）

/// 修改当前登录账号的用户名 / 密码 / 头像（newPassword 为空表示不修改密码；avatarBase64 为 nil 表示不修改头像，@"" 表示恢复默认头像）
- (void)updateOwnUsername:(NSString *)username
              newPassword:(nullable NSString *)newPassword
             avatarBase64:(nullable NSString *)avatarBase64
               completion:(void (^)(BOOL success, NSString * _Nullable message))completion;

#pragma mark - 二级账号管理（仅一级权限可用）

/// 获取所有二级权限账号（不含密码哈希等敏感字段）
- (void)fetchLevel2AccountsWithCompletion:(void (^)(NSArray<NSDictionary *> * _Nullable accounts,
                                                    NSString * _Nullable message))completion;

/// 新增二级权限账号（permissions 为细粒度权限，nil 时默认全部开启）
- (void)createLevel2AccountWithUsername:(NSString *)username
                               password:(NSString *)password
                           avatarBase64:(nullable NSString *)avatarBase64
                            permissions:(nullable NSDictionary<NSString *, NSNumber *> *)permissions
                             completion:(void (^)(BOOL success, NSString * _Nullable message))completion;

/// 修改二级账号的用户名 / 密码 / 头像 / 权限（newPassword 为空表示不修改密码；avatarBase64 为 nil 表示不修改头像；permissions 为 nil 表示不修改权限）
- (void)updateLevel2AccountWithOriginalUsername:(NSString *)originalUsername
                                    newUsername:(NSString *)newUsername
                                    newPassword:(nullable NSString *)newPassword
                                   avatarBase64:(nullable NSString *)avatarBase64
                                    permissions:(nullable NSDictionary<NSString *, NSNumber *> *)permissions
                                     completion:(void (^)(BOOL success, NSString * _Nullable message))completion;

/// 移除二级权限账号（不可移除一级账号）
- (void)removeLevel2AccountWithUsername:(NSString *)username
                             completion:(void (^)(BOOL success, NSString * _Nullable message))completion;

/// 主动退出登录：清除本机钥匙串中的当前账号与全部已保存账号凭证，并尽力清理云端当前会话记录。
/// completion 在主线程回调，即使云端清理失败本机也视为已退出。
- (void)logoutWithCompletion:(nullable void (^)(BOOL success, NSString * _Nullable message))completion;

#pragma mark - 多账号保存与切换（最多保存 2 个账号）

/// 本机最多允许保存的账号数量（含当前登录账号）
+ (NSUInteger)maximumSavedAccountCount;

/// 已保存账号摘要列表（按当前账号优先排序；不含 token / session_id 等敏感字段）
- (NSArray<NSDictionary<NSString *, id> *> *)savedAccountSummaries;

/// 切换到本机已保存的另一个账号：先向云端校验该账号会话与账号状态，
/// 通过后才恢复本地会话；若已在其他设备登录或凭证失效，将移除本地保存并要求重新输入密码。
- (void)switchToSavedAccountWithUsername:(NSString *)username
                              completion:(void (^)(BOOL success, NSString * _Nullable message))completion;

/// 从本机已保存账号中移除指定账号（不能移除当前登录账号，当前账号请使用退出登录）
- (void)removeSavedAccountWithUsername:(NSString *)username
                           completion:(void (^)(BOOL success, NSString * _Nullable message))completion;

/// 立即向云端检查当前账号的 session_id 是否仍是本机（被其他设备登录时自动下线并提示）
- (void)checkSessionNow;

/// 启动前台轮询 + 回前台检查（App 启动时调用一次即可）
- (void)startSessionMonitoring;

@end

NS_ASSUME_NONNULL_END