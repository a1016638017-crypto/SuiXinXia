//
//  YXDrives.m
//  随心下 —— 网盘解析器注册表
//

#import "YXDrives.h"
#import "YXUtil.h"

extern id<YXShareResolver> YXMakeQuarkResolver(void);
extern id<YXShareResolver> YXMakeUCResolver(void);
extern id<YXShareResolver> YXMakeXunleiResolver(void);
extern id<YXShareResolver> YXMakeBaiduResolver(void);
extern id<YXShareResolver> YXMakeC139Resolver(void);
extern id<YXShareResolver> YXMakePan123Resolver(void);
extern id<YXShareResolver> YXMakePan115Resolver(void);
extern id<YXShareResolver> YXMakeGuangYaResolver(void);
extern id<YXShareResolver> YXMakeLanzouResolver(void);

static id<YXShareResolver> _Nullable YXSharedResolver(YXSharePlatform platform) {
    static NSMutableDictionary<NSNumber *, id<YXShareResolver>> *resolvers;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ resolvers = [NSMutableDictionary dictionary]; });
    NSNumber *key = @(platform);
    id<YXShareResolver> resolver = resolvers[key];
    if (resolver) return resolver;
    switch (platform) {
        case YXSharePlatformQuark:   resolver = YXMakeQuarkResolver(); break;
        case YXSharePlatformUC:      resolver = YXMakeUCResolver(); break;
        case YXSharePlatformXunlei:  resolver = YXMakeXunleiResolver(); break;
        case YXSharePlatformBaidu:   resolver = YXMakeBaiduResolver(); break;
        case YXSharePlatformC139:    resolver = YXMakeC139Resolver(); break;
        case YXSharePlatformPan123:  resolver = YXMakePan123Resolver(); break;
        case YXSharePlatformPan115:  resolver = YXMakePan115Resolver(); break;
        case YXSharePlatformGuangya: resolver = YXMakeGuangYaResolver(); break;
        case YXSharePlatformLanzou:  resolver = YXMakeLanzouResolver(); break;
        default: resolver = nil; break;
    }
    if (resolver) resolvers[key] = resolver;
    return resolver;
}

id<YXShareResolver> _Nullable YXResolverForPlatformOrNil(YXSharePlatform platform) {
    return YXSharedResolver(platform);
}

id<YXShareResolver> _Nullable YXResolverForPlatform(YXSharePlatform platform, NSError **error) {
    id<YXShareResolver> resolver = YXSharedResolver(platform);
    if (!resolver && error) {
        if (platform == YXSharePlatformIlanzou) *error = YXError(@"蓝奏云优享暂无可用的分享解析接口");
        else *error = YXError(@"该网盘平台暂不支持");
    }
    return resolver;
}