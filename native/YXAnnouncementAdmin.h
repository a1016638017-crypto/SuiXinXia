//
//  YXAnnouncementAdmin.h
//  随心下 —— 云公告开发者管理：云端验证开发者密钥，写入 / 删除云端 announcements.json
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface YXAnnouncementAdmin : NSObject
+ (instancetype)shared;

/// 已验证通过的发布凭证（内存中保存；验证结果同时持久化到钥匙串）
@property (nonatomic, copy, readonly, nullable) NSString *verifiedToken;
@property (nonatomic, assign, readonly) BOOL isVerified;

- (void)clearVerification;

/// 是否已有保存到钥匙串的验证信息（App 重启/升级后用于自动恢复验证）
- (BOOL)hasSavedVerification;

/// 自动恢复上次的开发者验证（优先读取已保存的凭证，没有则用保存的密钥重新向云端验证）
- (void)restoreVerificationWithCompletion:(void (^)(BOOL verified))completion;

/// 读取 / 清除保存在钥匙串中的开发者密钥
- (nullable NSString *)savedDeveloperKey;
- (void)clearSavedDeveloperKey;

/// 把密钥文件内容发给 GitHub 云端验证身份；验证通过后本次运行期间保持已验证
- (void)verifyKey:(NSString *)key
       completion:(void (^)(BOOL success, NSString * _Nullable message))completion;

/// 新增一条云公告并覆盖上传 announcements.json
- (void)addAnnouncementWithTitle:(NSString *)title
                         authors:(nullable NSArray<NSString *> *)authors
                            time:(nullable NSString *)time
                            body:(NSString *)body
                          pinned:(BOOL)pinned
                      completion:(void (^)(BOOL success, NSData * _Nullable updatedData, NSString * _Nullable message))completion;

/// 按 id 删除一条云公告并覆盖上传 announcements.json
- (void)deleteAnnouncementWithId:(NSString *)announcementId
                      completion:(void (^)(BOOL success, NSData * _Nullable updatedData, NSString * _Nullable message))completion;

/// 修改已发布公告的置顶状态（最多同时置顶 3 条）
- (void)setAnnouncementPinned:(BOOL)pinned
               announcementId:(NSString *)announcementId
                   completion:(void (^)(BOOL success, NSData * _Nullable updatedData, NSString * _Nullable message))completion;

/// 编辑已发布公告（标题 / 作者 / 时间 / 正文 / 是否置顶）
- (void)updateAnnouncementWithId:(NSString *)announcementId
                           title:(NSString *)title
                         authors:(nullable NSArray<NSString *> *)authors
                            time:(nullable NSString *)time
                            body:(NSString *)body
                          pinned:(BOOL)pinned
                      completion:(void (^)(BOOL success, NSData * _Nullable updatedData, NSString * _Nullable message))completion;

@end

NS_ASSUME_NONNULL_END