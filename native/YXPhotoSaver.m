//
//  YXPhotoSaver.m
//  随心下 —— 视频自动保存到系统相册（Photos 框架，add-only 权限）
//

#import "YXPhotoSaver.h"
#import <Photos/Photos.h>

static NSString *const kYXKeyAutoSavePhotos = @"autoSaveVideoToPhotos";

BOOL YXPhotoAutoSaveEnabled(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults objectForKey:kYXKeyAutoSavePhotos] == nil) return YES;   // 默认开启
    return [defaults boolForKey:kYXKeyAutoSavePhotos];
}

void YXPhotoSetAutoSaveEnabled(BOOL enabled) {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:kYXKeyAutoSavePhotos];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

BOOL YXPhotoCanSaveVideoPath(NSString *path) {
    if (path.length == 0) return NO;
    NSString *ext = path.pathExtension.lowercaseString;
    if (ext.length == 0) return NO;
    // 系统相册（PHAssetChangeRequest creationRequestForAssetFromVideoAtFileURL:）支持的电影格式
    NSSet<NSString *> *supported = [NSSet setWithArray:@[@"mp4", @"mov", @"m4v", @"3gp", @"mpg", @"mpeg", @"mp4v"]];
    return [supported containsObject:ext];
}

BOOL YXPhotoCanSaveImagePath(NSString *path) {
    if (path.length == 0) return NO;
    NSString *ext = path.pathExtension.lowercaseString;
    if (ext.length == 0) return NO;
    // 系统相册（PHAssetChangeRequest creationRequestForAssetFromImageAtFileURL:）支持的图片格式
    NSSet<NSString *> *supported = [NSSet setWithArray:@[@"jpg", @"jpeg", @"png", @"gif", @"heic", @"heif", @"bmp", @"tif", @"tiff", @"ico", @"jp2"]];
    return [supported containsObject:ext];
}

BOOL YXPhotoCanSaveMediaPath(NSString *path) {
    return YXPhotoCanSaveVideoPath(path) || YXPhotoCanSaveImagePath(path);
}

void YXPhotoRequestAddOnlyAccess(void (^completion)(BOOL granted)) {
    void (^reply)(BOOL) = ^(BOOL granted) {
        if (!completion) return;
        if ([NSThread isMainThread]) completion(granted);
        else dispatch_async(dispatch_get_main_queue(), ^{ completion(granted); });
    };
    PHAuthorizationStatus status = [PHPhotoLibrary authorizationStatusForAccessLevel:PHAccessLevelAddOnly];
    if (status == PHAuthorizationStatusAuthorized || status == PHAuthorizationStatusLimited) {
        reply(YES);
        return;
    }
    if (status == PHAuthorizationStatusNotDetermined) {
        // 还没问过 → 弹系统权限申请
        [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus newStatus) {
            reply(newStatus == PHAuthorizationStatusAuthorized || newStatus == PHAuthorizationStatusLimited);
        }];
        return;
    }
    // 用户之前拒绝过 / 受限制：系统不会再弹窗，只能引导去「设置 › 随心下 › 照片」里打开
    reply(NO);
}

static void YXPhotoSaveAtPath(NSString *path, BOOL isVideo, void (^completion)(BOOL saved, BOOL denied, NSError *error)) {
    void (^finish)(BOOL, BOOL, NSError *) = ^(BOOL saved, BOOL denied, NSError *error) {
        if (!completion) return;
        dispatch_async(dispatch_get_main_queue(), ^{ completion(saved, denied, error); });
    };
    if (path.length == 0 || ![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        finish(NO, NO, [NSError errorWithDomain:@"YXPhotoSaver" code:404 userInfo:@{NSLocalizedDescriptionKey: isVideo ? @"视频文件不存在" : @"图片文件不存在"}]);
        return;
    }
    if (isVideo ? !YXPhotoCanSaveVideoPath(path) : !YXPhotoCanSaveImagePath(path)) {
        // .ts 等相册不支持的格式：静默跳过
        finish(NO, NO, nil);
        return;
    }
    YXPhotoRequestAddOnlyAccess(^(BOOL granted) {
        if (!granted) {
            finish(NO, YES, [NSError errorWithDomain:@"YXPhotoSaver" code:403 userInfo:@{NSLocalizedDescriptionKey: @"没有「添加到照片」权限"}]);
            return;
        }
        NSURL *url = [NSURL fileURLWithPath:path];
        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
            if (isVideo) [PHAssetChangeRequest creationRequestForAssetFromVideoAtFileURL:url];
            else [PHAssetChangeRequest creationRequestForAssetFromImageAtFileURL:url];
        } completionHandler:^(BOOL success, NSError * _Nullable error) {
            finish(success, NO, error);
        }];
    });
}

void YXPhotoSaveVideo(NSString *path, void (^completion)(BOOL saved, BOOL denied, NSError *error)) {
    YXPhotoSaveAtPath(path, YES, completion);
}

void YXPhotoSaveImage(NSString *path, void (^completion)(BOOL saved, BOOL denied, NSError *error)) {
    YXPhotoSaveAtPath(path, NO, completion);
}

void YXPhotoSaveMedia(NSString *path, void (^completion)(BOOL saved, BOOL denied, NSError *error)) {
    if (YXPhotoCanSaveVideoPath(path)) { YXPhotoSaveVideo(path, completion); return; }
    if (YXPhotoCanSaveImagePath(path)) { YXPhotoSaveImage(path, completion); return; }
    if (completion) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, NO, nil); });
    }
}

void YXPhotoSaveLivePhoto(NSString *photoPath, NSString *videoPath, void (^completion)(BOOL saved, BOOL denied, NSError *error)) {
    void (^finish)(BOOL, BOOL, NSError *) = ^(BOOL saved, BOOL denied, NSError *error) {
        if (!completion) return;
        dispatch_async(dispatch_get_main_queue(), ^{ completion(saved, denied, error); });
    };
    NSFileManager *fm = [NSFileManager defaultManager];
    if (photoPath.length == 0 || videoPath.length == 0 || ![fm fileExistsAtPath:photoPath] || ![fm fileExistsAtPath:videoPath]) {
        finish(NO, NO, [NSError errorWithDomain:@"YXPhotoSaver" code:404 userInfo:@{NSLocalizedDescriptionKey: @"动图素材不完整"}]);
        return;
    }
    YXPhotoRequestAddOnlyAccess(^(BOOL granted) {
        if (!granted) {
            finish(NO, YES, [NSError errorWithDomain:@"YXPhotoSaver" code:403 userInfo:@{NSLocalizedDescriptionKey: @"没有「添加到照片」权限"}]);
            return;
        }
        NSError *error = nil;
        @try {
            [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
                PHAssetCreationRequest *request = [PHAssetCreationRequest creationRequestForAsset];
                PHAssetResourceCreationOptions *photoOptions = [PHAssetResourceCreationOptions new];
                photoOptions.uniformTypeIdentifier = @"public.jpeg";
                [request addResourceWithType:PHAssetResourceTypePhoto fileURL:[NSURL fileURLWithPath:photoPath] options:photoOptions];
                PHAssetResourceCreationOptions *videoOptions = [PHAssetResourceCreationOptions new];
                videoOptions.uniformTypeIdentifier = @"com.apple.quicktime-movie";
                [request addResourceWithType:PHAssetResourceTypePairedVideo fileURL:[NSURL fileURLWithPath:videoPath] options:videoOptions];
            } completionHandler:^(BOOL success, NSError * _Nullable err) {
                finish(success, NO, success ? nil : err);
            }];
        } @catch (NSException *ex) {
            error = [NSError errorWithDomain:@"YXPhotoSaver" code:500 userInfo:@{NSLocalizedDescriptionKey: ex.reason ?: @"保存实况照片异常"}];
            finish(NO, NO, error);
        }
    });
}
