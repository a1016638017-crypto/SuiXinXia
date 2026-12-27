//
//  YXRemoteImage.m
//  随心下 —— 带请求头的远程图片加载
//

#import "YXRemoteImage.h"
#import <objc/runtime.h>

static NSCache<NSString *, UIImage *> *YXImageCache(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new];
        cache.countLimit = 160;
    });
    return cache;
}

static NSURLSession *YXImageSession(void) {
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        config.timeoutIntervalForRequest = 20;
        config.HTTPShouldSetCookies = NO;
        config.HTTPCookieAcceptPolicy = NSHTTPCookieAcceptPolicyNever;
        session = [NSURLSession sessionWithConfiguration:config];
    });
    return session;
}

static const void *kYXImageURLKey = &kYXImageURLKey;

void YXSetRemoteImage(UIImageView *imageView, NSString *urlString, NSDictionary<NSString *, NSString *> *headers) {
    if (!imageView) return;
    NSString *url = urlString ?: @"";
    objc_setAssociatedObject(imageView, kYXImageURLKey, url, OBJC_ASSOCIATION_COPY_NONATOMIC);
    imageView.backgroundColor = [UIColor tertiarySystemFillColor];
    imageView.image = nil;
    if (url.length == 0) return;
    UIImage *cached = [YXImageCache() objectForKey:url];
    if (cached) { imageView.image = cached; imageView.backgroundColor = [UIColor clearColor]; return; }

    NSURL *nsURL = [NSURL URLWithString:url];
    if (!nsURL) return;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:nsURL];
    request.timeoutInterval = 20;
    [headers enumerateKeysAndObjectsUsingBlock:^(NSString *field, NSString *value, BOOL *stop) {
        if ([field isKindOfClass:[NSString class]] && [value isKindOfClass:[NSString class]] && field.length && value.length) {
            [request setValue:value forHTTPHeaderField:field];
        }
    }];
    NSURLSessionDataTask *task = [YXImageSession() dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        UIImage *image = (data.length && !error) ? [UIImage imageWithData:data] : nil;
        if (image) [YXImageCache() setObject:image forKey:url];
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *current = objc_getAssociatedObject(imageView, kYXImageURLKey);
            if (![current isEqualToString:url] || !image) return;
            imageView.image = image;
            imageView.backgroundColor = [UIColor clearColor];
        });
    }];
    [task resume];
}