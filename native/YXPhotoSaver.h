//
//  YXPhotoSaver.h
//  随心下 —— 视频自动保存到系统相册（Photos 框架，add-only 权限）
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 「视频默认下载到相册」开关：NSUserDefaults 键 autoSaveVideoToPhotos，没设置过时默认开启（YES）
BOOL YXPhotoAutoSaveEnabled(void);
void YXPhotoSetAutoSaveEnabled(BOOL enabled);

/// 该文件是不是相册支持保存的视频格式（mp4 / mov / m4v / 3gp / mpg 等；HLS 合并出来的 .ts 相册不支持，返回 NO）
BOOL YXPhotoCanSaveVideoPath(NSString *path);

/// 该文件是不是相册支持保存的图片格式（jpg / jpeg / png / gif / heic / heif / bmp / tif / tiff 等）
BOOL YXPhotoCanSaveImagePath(NSString *path);

/// 「视频 / 图片默认保存到相册」开关控制的媒体类型：视频或图片任一为 YES 即由相册保存流程处理
BOOL YXPhotoCanSaveMediaPath(NSString *path);

/// 主动申请「添加到相册」权限（设置页打开开关时调用）；notDetermined 会弹系统权限弹窗
void YXPhotoRequestAddOnlyAccess(void (^ _Nullable completion)(BOOL granted));

/// 把视频文件存进系统相册：没授权会自动申请权限，授权后写入相册
/// completion 永远在主线程回调：saved=已存入相册；denied=用户拒绝 / 未授权（需去系统设置里打开）
void YXPhotoSaveVideo(NSString *path, void (^ _Nullable completion)(BOOL saved, BOOL denied, NSError * _Nullable error));

/// 把图片文件存进系统相册（同一套「添加到照片」权限）；completion 语义同 YXPhotoSaveVideo
void YXPhotoSaveImage(NSString *path, void (^ _Nullable completion)(BOOL saved, BOOL denied, NSError * _Nullable error));

/// 统一入口：按扩展名自动判断是视频还是图片并存入相册（相册不支持的格式静默跳过）
void YXPhotoSaveMedia(NSString *path, void (^ _Nullable completion)(BOOL saved, BOOL denied, NSError * _Nullable error));

/// 把「配对好的静图 JPEG + 动态 MOV」作为一张实况照片（Live Photo，动图）存入系统相册：
/// 静图需带 MakerApple 标识、MOV 需带相同的 QuickTime content identifier（由 YXLivePhotoMaker 生成）
void YXPhotoSaveLivePhoto(NSString *photoPath, NSString *videoPath, void (^ _Nullable completion)(BOOL saved, BOOL denied, NSError * _Nullable error));

NS_ASSUME_NONNULL_END