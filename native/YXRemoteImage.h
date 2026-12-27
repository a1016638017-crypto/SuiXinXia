//
//  YXRemoteImage.h
//  随心下 —— 带请求头的远程图片加载（封面 / 头像 / 缩略图），内存缓存
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 异步加载图片到 imageView（可带 Referer / Cookie 等请求头）；url 为空时显示占位背景
void YXSetRemoteImage(UIImageView *imageView, NSString * _Nullable urlString, NSDictionary<NSString *, NSString *> * _Nullable headers);

NS_ASSUME_NONNULL_END