//
//  YXAccountStore.m
//  随心下 —— 账号存储（钥匙串）
//

#import "YXAccountStore.h"
#import "YXUtil.h"
#import "YXDrives.h"
#import "YXVideoParsers.h"
#import <Security/Security.h>

@implementation YXAccount
@end

@interface YXAccountStore ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, YXAccount *> *accounts;
@end

@implementation YXAccountStore

+ (instancetype)shared {
    static YXAccountStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        store = [YXAccountStore new];
        [store load];
    });
    return store;
}

- (instancetype)init {
    self = [super init];
    if (self) _accounts = [NSMutableDictionary dictionary];
    return self;
}

static NSString *const kYXKeychainService = @"com.suixinxia.app.accounts";
static NSString *const kYXKeychainAccount = @"all";

- (NSMutableDictionary *)query {
    return [@{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kYXKeychainService,
        (__bridge id)kSecAttrAccount: kYXKeychainAccount,
    } mutableCopy];
}

- (void)load {
    NSMutableDictionary *q = [self query];
    q[(__bridge id)kSecReturnData] = @YES;
    q[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef result = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)q, &result);
    if (status != errSecSuccess || result == NULL) return;
    NSData *data = (__bridge_transfer NSData *)result;
    id obj = YJParseData(data);
    if (![obj isKindOfClass:[NSDictionary class]]) return;
    for (NSString *key in (NSDictionary *)obj) {
        NSDictionary *dict = ((NSDictionary *)obj)[key];
        if (![dict isKindOfClass:[NSDictionary class]]) continue;
        YXAccount *account = [YXAccount new];
        account.nickname = YJStr(dict, @"nickname");
        account.cookie = YJStr(dict, @"cookie");
        account.savedAt = [YJNode(dict, @"savedAt") isKindOfClass:[NSNumber class]] ? [YJNode(dict, @"savedAt") doubleValue] : 0;
        self.accounts[key] = account;
    }
}

- (void)persist {
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    for (NSString *key in self.accounts) {
        YXAccount *a = self.accounts[key];
        dict[key] = @{@"nickname": a.nickname ?: @"", @"cookie": a.cookie ?: @"", @"savedAt": @(a.savedAt)};
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:dict options:0 error:nil];
    if (!data) return;
    NSDictionary *update = @{(__bridge id)kSecValueData: data};
    OSStatus status = SecItemUpdate((__bridge CFDictionaryRef)[self query], (__bridge CFDictionaryRef)update);
    if (status == errSecItemNotFound) {
        NSMutableDictionary *q = [self query];
        q[(__bridge id)kSecValueData] = data;
        q[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlock;
        SecItemAdd((__bridge CFDictionaryRef)q, NULL);
    }
}

- (YXAccount *)accountForKey:(NSString *)storageKey {
    @synchronized (self) { return self.accounts[storageKey]; }
}

- (NSString *)cookieForKey:(NSString *)storageKey {
    return [self accountForKey:storageKey].cookie ?: @"";
}

- (BOOL)hasAccountForKey:(NSString *)storageKey {
    return [self cookieForKey:storageKey].length > 0;
}

- (void)saveKey:(NSString *)storageKey nickname:(NSString *)nickname cookie:(NSString *)cookie {
    YXAccount *a = [YXAccount new];
    a.nickname = nickname ?: @"";
    a.cookie = cookie ?: @"";
    a.savedAt = [[NSDate date] timeIntervalSince1970];
    @synchronized (self) { self.accounts[storageKey] = a; }
    [self persist];
}

- (void)removeKey:(NSString *)storageKey {
    @synchronized (self) { [self.accounts removeObjectForKey:storageKey]; }
    [self persist];
}

- (void)removeAllKeys {
    @synchronized (self) { [self.accounts removeAllObjects]; }
    SecItemDelete((__bridge CFDictionaryRef)[self query]);
}

- (NSString *)validateDrive:(YXSharePlatform)platform cookie:(NSString *)cookie error:(NSError **)error {
    NSString *trimmed = YXTrim(cookie ?: @"");
    if (trimmed.length == 0) {
        if (error) *error = YXError(@"内容为空");
        return nil;
    }
    switch (platform) {
        case YXSharePlatformQuark:  return YXQuarkFetchNickname(cookie, error);
        case YXSharePlatformUC:     return YXUCFetchNickname(cookie, error);
        case YXSharePlatformPan123: return YXPan123FetchNickname(cookie, error);
        case YXSharePlatformBaidu:  return YXBaiduFetchNickname(cookie, error);
        case YXSharePlatformPan115: return YXPan115FetchNickname(cookie, error);
        case YXSharePlatformC139:
            if (YX139IsValidCookie(cookie)) return @"";
            if (error) *error = YXError(@"Cookie 里缺少 authorization 或 Os_SSo_Sid + RMKEY，请重新登录 139 网盘");
            return nil;
        case YXSharePlatformXunlei: {
            NSString *nickname = YXXunleiValidate(cookie);
            if (!nickname) {
                if (error) *error = YXError(@"迅雷登录凭证无效或已过期，请重新网页登录");
                return nil;
            }
            return nickname;
        }
        default:
            return @"";
    }
}

- (NSString *)validateVideo:(YXVideoPlatform)platform cookie:(NSString *)cookie error:(NSError **)error {
    if (platform == YXVideoPlatformYtdlp) return @"";
    return YXValidateVideoCookie(platform, cookie);
}

@end