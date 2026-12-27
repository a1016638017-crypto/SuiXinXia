//
//  YXAccountAvatar.m
//  随心下 —— 账号头像工具
//

#import "YXAccountAvatar.h"

UIImage * _Nullable YXAvatarImageFromBase64(NSString * _Nullable base64) {
    if (![base64 isKindOfClass:[NSString class]] || base64.length == 0) return nil;
    NSData *data = [[NSData alloc] initWithBase64EncodedString:base64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
    if (data.length == 0) return nil;
    return [UIImage imageWithData:data];
}

NSString * _Nullable YXAvatarBase64FromImage(UIImage * _Nullable image) {
    if (!image) return nil;
    UIImage *normalized = image;
    if (image.imageOrientation != UIImageOrientationUp) {
        UIGraphicsBeginImageContextWithOptions(image.size, YES, 1.0);
        [image drawInRect:CGRectMake(0, 0, image.size.width, image.size.height)];
        UIImage *flat = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        normalized = flat ?: image;
    }
    CGFloat width = normalized.size.width;
    CGFloat height = normalized.size.height;
    CGFloat side = MIN(width, height);
    if (side <= 0) return nil;
    CGFloat target = MIN(side, 192.0);
    CGFloat scale = target / side;
    CGRect drawRect = CGRectMake(-(width - side) / 2.0 * scale,
                                 -(height - side) / 2.0 * scale,
                                 width * scale,
                                 height * scale);

    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1.0;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(target, target) format:format];
    UIImage *rendered = [renderer imageWithActions:^(UIGraphicsImageRendererContext * _Nonnull context) {
        CGContextSetFillColorWithColor(context.CGContext, [UIColor whiteColor].CGColor);
        CGContextFillRect(context.CGContext, CGRectMake(0, 0, target, target));
        [normalized drawInRect:drawRect];
    }];
    NSData *data = UIImageJPEGRepresentation(rendered, 0.72);
    if (data.length == 0) return nil;
    return [data base64EncodedStringWithOptions:0];
}
