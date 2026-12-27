//
//  YXAnnouncementAdmin.h
//  随心下 —— 云公告开发者管理：云端验证开发者密钥，写入 / 删除云端 announcements.json
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface YXAnnouncementAdmin : NSObject
+ (instancetype)shared;

/// 本次运行期间已验证通过的开发者密钥（仅保存在内存，App 退出即清除）
@property (nonatomic, copy, readonly, nullable) NSString *verifiedToken;
@property (nonatomic, assign, readonly) BOOL isVerified;

- (void)clearVerification;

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

@end

NS_ASSUME_NONNULL_END