//
//  YXAnnouncementAdmin.h
//  随心下 —— 云公告管理：管理员账号登录后写入 / 删除 / 编辑 / 置顶云端 announcements.json
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface YXAnnouncementAdmin : NSObject
+ (instancetype)shared;

/// 当前已登录管理员账号解密得到的发布凭证（内存中保存）
@property (nonatomic, copy, readonly, nullable) NSString *verifiedToken;
@property (nonatomic, assign, readonly) BOOL isVerified;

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