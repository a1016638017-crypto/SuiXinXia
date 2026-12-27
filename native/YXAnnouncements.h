//
//  YXAnnouncements.h
//  随心下 —— 云公告（GitHub 仓库 announcements.json，可发布多条）
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface YXAnnouncement : NSObject
@property (nonatomic, copy, readonly) NSString *announcementId;
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, copy, readonly) NSArray<NSString *> *authors;
@property (nonatomic, copy, readonly) NSString *authorsText;
@property (nonatomic, copy, readonly) NSString *publishedAtText;   // 发布时间（已格式化）
@property (nonatomic, copy, readonly) NSString *displayTime;       // 自定义时间优先，否则发布时间
@property (nonatomic, copy, readonly) NSString *body;
@property (nonatomic, assign, readonly) BOOL pinned;               // 是否置顶（最多 3 条）
@end

@interface YXAnnouncementsManager : NSObject
+ (instancetype)shared;
/// 上次成功拉取并缓存的公告（离线可读）
- (NSArray<YXAnnouncement *> *)cachedAnnouncements;
/// 从云端拉取公告列表；失败时回退缓存（若有），errorMessage 非空表示本次网络请求失败
- (void)fetchAnnouncementsWithCompletion:(void (^)(NSArray<YXAnnouncement *> *items,
                                                   BOOL fromCache,
                                                   NSString * _Nullable errorMessage))completion;
/// 用开发者刚上传成功的云端公告数据刷新内存/本地缓存，返回解析后的公告列表
- (nullable NSArray<YXAnnouncement *> *)importCloudData:(NSData *)data;
@end

@interface YXAnnouncementsViewController : UIViewController
@end

NS_ASSUME_NONNULL_END