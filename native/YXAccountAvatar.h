//
//  YXAccountAvatar.h
//  随心下 —— 账号头像工具（Base64 图片解码与压缩编码）
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 从 Base64 字符串解码头像图片；为空或无效时返回 nil
UIImage * _Nullable YXAvatarImageFromBase64(NSString * _Nullable base64);

/// 将图片居中裁成正方形并压缩为 192×192 JPEG，返回 Base64 字符串；失败返回 nil
NSString * _Nullable YXAvatarBase64FromImage(UIImage * _Nullable image);

NS_ASSUME_NONNULL_END
