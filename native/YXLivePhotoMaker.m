//
//  YXLivePhotoMaker.m
//  随心下 —— 把「静图 + 动图视频」合成为 iOS 实况照片（Live Photo）素材对
//

#import "YXLivePhotoMaker.h"
#import <UIKit/UIKit.h>
#import <ImageIO/ImageIO.h>
#import <AVFoundation/AVFoundation.h>

static NSError *YXLPError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"YXLivePhotoMaker" code:code userInfo:@{NSLocalizedDescriptionKey: message ?: @"实况照片合成失败"}];
}

/// 把静图（jpg / png / heic 等）重写为带 MakerApple asset identifier 的 JPEG
static BOOL YXLPWriteStillWithIdentifier(NSString *stillPath, NSString *outPath, NSString *identifier) {
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:outPath]) [fm removeItemAtPath:outPath error:nil];
    NSURL *srcURL = [NSURL fileURLWithPath:stillPath];
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)srcURL, NULL);
    if (!src) return NO;
    CGImageRef image = CGImageSourceCreateImageAtIndex(src, 0, NULL);
    NSDictionary *srcProps = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src, 0, NULL));
    CFRelease(src);
    if (!image) return NO;

    CGImageDestinationRef dst = CGImageDestinationCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:outPath], CFSTR("public.jpeg"), 1, NULL);
    if (!dst) { CGImageRelease(image); return NO; }

    NSMutableDictionary *props = [NSMutableDictionary dictionary];
    props[(id)kCGImageDestinationLossyCompressionQuality] = @0.95;
    // 关键：Apple MakerNote 的 17 号字段 = 实况照片配对标识（Photos 靠它把静图与配对视频认成一张 Live Photo）
    props[(id)kCGImagePropertyMakerAppleDictionary] = @{@"17": identifier};
    if ([srcProps isKindOfClass:[NSDictionary class]]) {
        id orientation = srcProps[(id)kCGImagePropertyOrientation];
        if (orientation) props[(id)kCGImagePropertyOrientation] = orientation;
    }
    CGImageDestinationAddImage(dst, image, (__bridge CFDictionaryRef)props);
    BOOL ok = CGImageDestinationFinalize(dst);
    CFRelease(dst);
    CGImageRelease(image);
    return ok;
}

/// 动图视频导出为 QuickTime MOV，并写入 com.apple.quicktime.content.identifier
static void YXLPExportMotion(NSString *motionPath, NSString *outPath, NSString *identifier, BOOL allowReencode, void (^done)(BOOL ok)) {
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:outPath]) [fm removeItemAtPath:outPath error:nil];
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:motionPath] options:nil];
    if (asset == nil || [[asset tracksWithMediaType:AVMediaTypeVideo] firstObject] == nil) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(NO); });
        return;
    }
    AVAssetExportSession *session = [[AVAssetExportSession alloc] initWithAsset:asset
                                                                     presetName:allowReencode ? AVAssetExportPresetHighestQuality : AVAssetExportPresetPassthrough];
    if (!session) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(NO); });
        return;
    }
    session.outputURL = [NSURL fileURLWithPath:outPath];
    session.outputFileType = AVFileTypeQuickTimeMovie;
    session.shouldOptimizeForNetworkUse = YES;

    AVMutableMetadataItem *item = [AVMutableMetadataItem metadataItem];
    item.keySpace = AVMetadataKeySpaceQuickTimeMetadata;
    item.key = @"com.apple.quicktime.content.identifier";
    item.value = identifier ?: @"";
    session.metadata = @[item];

    [session exportAsynchronouslyWithCompletionHandler:^{
        BOOL ok = (session.status == AVAssetExportSessionStatusCompleted);
        if (!ok && !allowReencode) {
            // 直通封装失败（编码 / 封装不兼容）→ 转码重试一次
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
                YXLPExportMotion(motionPath, outPath, identifier, YES, done);
            });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(ok); });
    }];
}

void YXLivePhotoMake(NSString *stillPath, NSString *motionPath, void (^completion)(NSString *photoPath, NSString *videoPath, NSError *error)) {
    void (^finish)(NSString *, NSString *, NSError *) = ^(NSString *photo, NSString *video, NSError *err) {
        if (!completion) return;
        if ([NSThread isMainThread]) completion(photo, video, err);
        else dispatch_async(dispatch_get_main_queue(), ^{ completion(photo, video, err); });
    };
    NSFileManager *fm = [NSFileManager defaultManager];
    if (stillPath.length == 0 || motionPath.length == 0 || ![fm fileExistsAtPath:stillPath] || ![fm fileExistsAtPath:motionPath]) {
        finish(nil, nil, YXLPError(404, @"动图静图或动态视频缺失"));
        return;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        NSString *identifier = [[NSUUID UUID] UUIDString];
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"YXLivePhoto_%@", identifier]];
        [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *photoOut = [dir stringByAppendingPathComponent:@"live_still.jpg"];
        NSString *videoOut = [dir stringByAppendingPathComponent:@"live_motion.mov"];

        if (!YXLPWriteStillWithIdentifier(stillPath, photoOut, identifier)) {
            finish(nil, nil, YXLPError(501, @"静图写入实况标识失败"));
            return;
        }
        YXLPExportMotion(motionPath, videoOut, identifier, NO, ^(BOOL ok) {
            if (!ok || ![[NSFileManager defaultManager] fileExistsAtPath:videoOut]) {
                [[NSFileManager defaultManager] removeItemAtPath:dir error:nil];
                finish(nil, nil, YXLPError(502, @"动图视频导出 MOV 失败（编码可能不受 iOS 支持）"));
                return;
            }
            finish(photoOut, videoOut, nil);
        });
    });
}
