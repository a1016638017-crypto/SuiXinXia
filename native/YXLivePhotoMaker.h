//
//  YXLivePhotoMaker.h
//  随心下 —— 把「静图 + 动图视频」合成为 iOS 实况照片（Live Photo）素材对
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 生成配对好的实况照片素材：
/// 1) 静图重写为 JPEG，写入 Apple MakerNote 的 asset identifier（MakerApple 17）；
/// 2) 动图视频（mov / mp4）导出为 QuickTime MOV，写入相同的 com.apple.quicktime.content.identifier；
/// 产物放在临时目录，使用完由调用方删除。
/// completion 在主线程回调：成功返回 photoPath / videoPath，失败返回 error。
void YXLivePhotoMake(NSString *stillPath,
                     NSString *motionPath,
                     void (^completion)(NSString * _Nullable photoPath, NSString * _Nullable videoPath, NSError * _Nullable error));

NS_ASSUME_NONNULL_END
