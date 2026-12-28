//
//  YXUserAccountManager.m
//  随心下 —— 管理员账号登录、云端校验与单设备会话管理
//

#import "YXUserAccountManager.h"
#import "YXUI.h"
#import <UIKit/UIKit.h>
#import <CommonCrypto/CommonDigest.h>
#import <CommonCrypto/CommonCryptor.h>
#import <CommonCrypto/CommonKeyDerivation.h>
#import <Security/Security.h>

NSString *const YXUserAccountDidChangeNotification = @"YXUserAccountDidChangeNotification";
NSString *const YXPermissionAnnouncementPublish = @"announcement_publish";
NSString *const YXPermissionAnnouncementEdit = @"announcement_edit";
NSString *const YXPermissionAnnouncementDelete = @"announcement_delete";

static NSString *const kYXAccRawBase = @"https://raw.githubusercontent.com/a1016638017-crypto/SuiXinXia/";
static NSString *const kYXAccAtomURL = @"https://github.com/a1016638017-crypto/SuiXinXia/commits/main.atom";
static NSString *const kYXAccUsersPath = @"users.json";
static NSString *const kYXAccSessionsContentsURL =
    @"https://api.github.com/repos/a1016638017-crypto/SuiXinXia/contents/account_sessions.json";
static NSString *const kYXAccUsersContentsURL =
    @"https://api.github.com/repos/a1016638017-crypto/SuiXinXia/contents/users.json";
static NSString *const kYXAccKeychainService = @"com.suixinxia.app.account";
static NSString *const kYXAccKeychainSessionAccount = @"current_session";
static NSString *const kYXAccKeychainSavedAccounts = @"saved_accounts";
static NSString *const kYXAccKeychainDeviceAccount = @"device_id";
static const NSUInteger kYXAccMaxSavedAccounts = 2;
static const NSTimeInterval kYXAccPollInterval = 8.0;

static NSString *YXAccTrim(id value) {
    if (![value isKindOfClass:[NSString class]]) return @"";
    return [(NSString *)value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *YXAccISODateString(void) {
    NSISO8601DateFormatter *fmt = [NSISO8601DateFormatter new];
    fmt.formatOptions = NSISO8601DateFormatWithInternetDateTime;
    fmt.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    return [fmt stringFromDate:[NSDate date]] ?: @"";
}

static NSString *YXAccLatestCommitSHA(NSData *data) {
    if (![data isKindOfClass:[NSData class]] || data.length == 0) return nil;
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (text.length == 0) return nil;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"Commit/([0-9a-f]{40})" options:0 error:nil];
    NSTextCheckingResult *match = [regex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    if (!match || match.numberOfRanges < 2) return nil;
    return [text substringWithRange:[match rangeAtIndex:1]];
}

static NSInteger YXAccParsePermissionLevel(NSDictionary *user) {
    id value = user[@"permission_level"];
    if (!value) value = user[@"level"];
    NSInteger level = 0;
    if ([value isKindOfClass:[NSNumber class]]) level = [(NSNumber *)value integerValue];
    else if ([value isKindOfClass:[NSString class]]) level = [(NSString *)value integerValue];
    if (level < 1 || level > 3) {
        NSString *role = YXAccTrim(user[@"role"]).lowercaseString;
        if ([role isEqualToString:@"admin"] || [role isEqualToString:@"level1"]) level = 1;
        else if ([role isEqualToString:@"level2"]) level = 2;
        else level = 3;
    }
    return level;
}

static BOOL YXAccBoolValue(id value, BOOL fallback) {
    if ([value isKindOfClass:[NSNumber class]]) return [(NSNumber *)value boolValue];
    if ([value isKindOfClass:[NSString class]]) {
        NSString *text = [(NSString *)value lowercaseString];
        if ([text isEqualToString:@"true"] || [text isEqualToString:@"1"] || [text isEqualToString:@"yes"] || [text isEqualToString:@"on"]) return YES;
        if ([text isEqualToString:@"false"] || [text isEqualToString:@"0"] || [text isEqualToString:@"no"] || [text isEqualToString:@"off"]) return NO;
    }
    return fallback;
}

/// 规范化云公告细粒度权限：一级恒全开，三级恒全关，二级缺省全部开启并保留未来扩展键
static NSDictionary<NSString *, NSNumber *> *YXAccNormalizePermissions(id raw, NSInteger level) {
    NSArray<NSString *> *known = @[
        YXPermissionAnnouncementPublish,
        YXPermissionAnnouncementEdit,
        YXPermissionAnnouncementDelete,
    ];
    NSMutableDictionary<NSString *, NSNumber *> *out = [NSMutableDictionary dictionary];
    NSDictionary *dict = [raw isKindOfClass:[NSDictionary class]] ? (NSDictionary *)raw : nil;
    for (NSString *key in known) {
        BOOL enabled = (level == 1);
        if (level == 2) {
            enabled = YES;   // 二级账号默认全部开启
            if (dict[key]) enabled = YXAccBoolValue(dict[key], YES);
        }
        out[key] = @(enabled);
    }
    if (level == 2 && dict) {
        // 保留未来新增的权限键，后续版本扩展权限管理时无需破坏旧配置
        for (id key in dict) {
            if (![key isKindOfClass:[NSString class]]) continue;
            if (out[(NSString *)key]) continue;
            out[(NSString *)key] = @(YXAccBoolValue(dict[key], NO));
        }
    }
    return [out copy];
}

@interface YXUserAccountManager ()
@property (nonatomic, copy, readwrite, nullable) NSString *username;
@property (nonatomic, copy, readwrite, nullable) NSString *displayName;
@property (nonatomic, copy, readwrite, nullable) NSString *role;
@property (nonatomic, copy, readwrite, nullable) NSString *avatarBase64;
@property (nonatomic, copy, readwrite) NSDictionary<NSString *, NSNumber *> *announcementPermissions;
@property (nonatomic, assign, readwrite) NSInteger permissionLevel;
@property (nonatomic, assign) BOOL needsPermissionRefresh;
@property (nonatomic, copy, readwrite, nullable) NSString *token;
@property (nonatomic, copy, readwrite, nullable) NSString *sessionID;
@property (nonatomic, copy) NSString *deviceID;
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong, nullable) NSTimer *pollTimer;
@property (nonatomic, assign) BOOL checkingSession;
@property (nonatomic, assign) BOOL syncingProfile;
@property (nonatomic, assign) NSTimeInterval lastProfileSyncTime;
@property (nonatomic, assign) BOOL loginInProgress;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *savedAccountSessions;
@property (nonatomic, assign) BOOL kickedAlertShowing;
@property (nonatomic, copy, nullable) NSString *pendingKickUsername;
@end

@implementation YXUserAccountManager

+ (instancetype)shared {
    static YXUserAccountManager *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [YXUserAccountManager new];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.timeoutIntervalForRequest = 12;
        cfg.timeoutIntervalForResource = 25;
        cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        _session = [NSURLSession sessionWithConfiguration:cfg];
        _deviceID = [self loadOrCreateDeviceID];
        _permissionLevel = 3;
        _announcementPermissions = YXAccNormalizePermissions(nil, 3);
        _savedAccountSessions = [NSMutableArray array];
        [self loadSavedAccounts];
        [self loadLocalSession];
        if (self.isLoggedIn && self.needsPermissionRefresh) {
            // 旧版本本地会话没有权限等级字段：用已保存的账号凭证向云端 users.json 刷新一次权限等级
            [self refreshPermissionFromCloudIfNeeded];
        }
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:self selector:@selector(onAppDidBecomeActive:) name:UIApplicationDidBecomeActiveNotification object:nil];
        [nc addObserver:self selector:@selector(onAppDidEnterBackground:) name:UIApplicationDidEnterBackgroundNotification object:nil];
        if (self.isLoggedIn) {
            __weak typeof(self) weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [weakSelf startSessionMonitoring];
            });
        }
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_pollTimer invalidate];
}

#pragma mark - 对外属性

- (BOOL)isLoggedIn {
    return self.username.length > 0 && self.sessionID.length > 0 && self.token.length > 0;
}

- (BOOL)isAdmin {
    return [self canManageAnnouncements];
}

- (BOOL)canPublishAnnouncements {
    if (!self.isLoggedIn) return NO;
    if (self.permissionLevel == 1) return YES;
    if (self.permissionLevel == 2) return YXAccBoolValue(self.announcementPermissions[YXPermissionAnnouncementPublish], YES);
    return NO;
}

- (BOOL)canEditAnnouncements {
    if (!self.isLoggedIn) return NO;
    if (self.permissionLevel == 1) return YES;
    if (self.permissionLevel == 2) return YXAccBoolValue(self.announcementPermissions[YXPermissionAnnouncementEdit], YES);
    return NO;
}

- (BOOL)canDeleteAnnouncements {
    if (!self.isLoggedIn) return NO;
    if (self.permissionLevel == 1) return YES;
    if (self.permissionLevel == 2) return YXAccBoolValue(self.announcementPermissions[YXPermissionAnnouncementDelete], YES);
    return NO;
}

- (BOOL)canManageAnnouncements {
    return self.canPublishAnnouncements || self.canEditAnnouncements || self.canDeleteAnnouncements;
}

- (BOOL)canManageAccounts {
    return self.isLoggedIn && self.permissionLevel == 1;
}

- (NSString *)permissionTitle {
    if (self.permissionLevel == 1) return @"一级权限";
    if (self.permissionLevel == 2) return @"二级权限";
    return @"三级权限";
}

- (void)refreshPermissionFromCloudIfNeeded {
    if (!self.isLoggedIn || !self.needsPermissionRefresh) return;
    NSString *username = self.username;
    if (username.length == 0) return;
    __weak typeof(self) weakSelf = self;
    [self fetchUsersJSONWithCompletion:^(NSDictionary * _Nullable config, NSString * _Nullable errorMessage) {
        YXUserAccountManager *strongSelf = weakSelf;
        if (!strongSelf || !config) return;
        NSDictionary *user = nil;
        for (id item in (NSArray *)config[@"users"]) {
            if ([item isKindOfClass:[NSDictionary class]] && [YXAccTrim(((NSDictionary *)item)[@"username"]) isEqualToString:username]) {
                user = (NSDictionary *)item;
                break;
            }
        }
        if (!user) return;
        NSInteger level = YXAccParsePermissionLevel(user);
        NSString *role = YXAccTrim(user[@"role"]);
        if (role.length == 0) role = (level == 1 ? @"admin" : (level == 2 ? @"level2" : @"level3"));
        NSString *displayName = YXAccTrim(user[@"display_name"]);
        NSString *avatar = YXAccTrim(user[@"avatar"]);
        NSDictionary<NSString *, NSNumber *> *permissions = YXAccNormalizePermissions(user[@"permissions"], level);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![strongSelf.username isEqualToString:username]) return;
            strongSelf.permissionLevel = level;
            strongSelf.role = role;
            if (displayName.length > 0) strongSelf.displayName = displayName;
            strongSelf.avatarBase64 = avatar.length > 0 ? avatar : nil;
            strongSelf.announcementPermissions = permissions;
            strongSelf.needsPermissionRefresh = NO;
            [strongSelf saveLocalSession];
            [strongSelf notifyAccountChanged];
        });
    }];
}

#pragma mark - 钥匙串本地存储

- (nullable NSData *)keychainDataForAccount:(NSString *)account {
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kYXAccKeychainService,
        (__bridge id)kSecAttrAccount: account,
        (__bridge id)kSecReturnData: @YES,
        (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne,
    };
    CFTypeRef result = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
    if (status != errSecSuccess || !result) return nil;
    NSData *data = (__bridge_transfer NSData *)result;
    return [data isKindOfClass:[NSData class]] ? data : nil;
}

- (void)setKeychainData:(NSData *)data forAccount:(NSString *)account {
    if (data.length == 0) return;
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kYXAccKeychainService,
        (__bridge id)kSecAttrAccount: account,
    };
    SecItemDelete((__bridge CFDictionaryRef)query);
    NSMutableDictionary *add = [query mutableCopy];
    add[(__bridge id)kSecValueData] = data;
    add[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    SecItemAdd((__bridge CFDictionaryRef)add, NULL);
}

- (void)deleteKeychainForAccount:(NSString *)account {
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kYXAccKeychainService,
        (__bridge id)kSecAttrAccount: account,
    };
    SecItemDelete((__bridge CFDictionaryRef)query);
}

- (NSString *)loadOrCreateDeviceID {
    NSData *data = [self keychainDataForAccount:kYXAccKeychainDeviceAccount];
    NSString *value = data ? YXAccTrim([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]) : @"";
    if (value.length == 0) {
        value = [[NSUUID UUID] UUIDString];
        [self setKeychainData:[value dataUsingEncoding:NSUTF8StringEncoding] forAccount:kYXAccKeychainDeviceAccount];
    }
    return value;
}

- (void)loadLocalSession {
    NSData *data = [self keychainDataForAccount:kYXAccKeychainSessionAccount];
    if (data.length == 0) return;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![obj isKindOfClass:[NSDictionary class]]) {
        [self deleteKeychainForAccount:kYXAccKeychainSessionAccount];
        return;
    }
    NSDictionary *dict = (NSDictionary *)obj;
    NSString *username = YXAccTrim(dict[@"username"]);
    NSString *sessionID = YXAccTrim(dict[@"session_id"]);
    NSString *token = YXAccTrim(dict[@"token"]);
    if (username.length == 0 || sessionID.length == 0 || token.length == 0) {
        [self deleteKeychainForAccount:kYXAccKeychainSessionAccount];
        return;
    }
    self.username = username;
    self.displayName = YXAccTrim(dict[@"display_name"]).length ? YXAccTrim(dict[@"display_name"]) : username;
    self.role = YXAccTrim(dict[@"role"]).length ? YXAccTrim(dict[@"role"]) : @"level3";
    NSString *avatar = YXAccTrim(dict[@"avatar"]);
    self.avatarBase64 = avatar.length > 0 ? avatar : nil;
    NSInteger savedLevel = 0;
    id levelValue = dict[@"permission_level"];
    if ([levelValue isKindOfClass:[NSNumber class]]) savedLevel = [(NSNumber *)levelValue integerValue];
    else if ([levelValue isKindOfClass:[NSString class]]) savedLevel = [(NSString *)levelValue integerValue];
    if (savedLevel >= 1 && savedLevel <= 3) {
        self.permissionLevel = savedLevel;
        self.needsPermissionRefresh = NO;
    } else {
        // 旧版本钥匙串没有权限等级：先按三级只读处理，随后向云端刷新为实际等级
        self.permissionLevel = 3;
        self.needsPermissionRefresh = YES;
    }
    id savedPermissions = dict[@"permissions"];
    if (savedLevel == 2 && ![savedPermissions isKindOfClass:[NSDictionary class]]) {
        // 旧会话没有细粒度权限字段：先按默认开启显示，并立即从云端刷新为管理员设置的实际权限
        self.needsPermissionRefresh = YES;
    }
    self.announcementPermissions = YXAccNormalizePermissions(savedPermissions, self.permissionLevel);
    self.token = token;
    self.sessionID = sessionID;
    [self upsertCurrentIntoSavedAccounts];
}

- (void)loadSavedAccounts {
    NSData *data = [self keychainDataForAccount:kYXAccKeychainSavedAccounts];
    if (data.length == 0) return;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![obj isKindOfClass:[NSArray class]]) {
        [self deleteKeychainForAccount:kYXAccKeychainSavedAccounts];
        return;
    }
    NSMutableArray<NSDictionary *> *valid = [NSMutableArray array];
    for (id item in (NSArray *)obj) {
        if (![item isKindOfClass:[NSDictionary class]]) continue;
        NSDictionary *dict = (NSDictionary *)item;
        NSString *username = YXAccTrim(dict[@"username"]);
        NSString *sessionID = YXAccTrim(dict[@"session_id"]);
        NSString *token = YXAccTrim(dict[@"token"]);
        if (username.length == 0 || sessionID.length == 0 || token.length == 0) continue;
        // 去重，保留较新的记录
        for (NSInteger i = (NSInteger)valid.count - 1; i >= 0; i--) {
            if ([YXAccTrim(valid[(NSUInteger)i][@"username"]) isEqualToString:username]) {
                [valid removeObjectAtIndex:(NSUInteger)i];
            }
        }
        [valid addObject:dict];
    }
    while (valid.count > kYXAccMaxSavedAccounts) [valid removeObjectAtIndex:0];
    self.savedAccountSessions = valid;
    [self saveSavedAccounts];
}

- (void)saveSavedAccounts {
    if (self.savedAccountSessions.count == 0) {
        [self deleteKeychainForAccount:kYXAccKeychainSavedAccounts];
        return;
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:self.savedAccountSessions options:0 error:nil];
    if (data.length > 0) [self setKeychainData:data forAccount:kYXAccKeychainSavedAccounts];
}

- (NSDictionary *)currentSessionDictionary {
    return @{
        @"username": self.username ?: @"",
        @"display_name": self.displayName ?: self.username ?: @"",
        @"role": self.role ?: @"level3",
        @"avatar": self.avatarBase64 ?: @"",
        @"permissions": self.announcementPermissions ?: @{},
        @"permission_level": @(self.permissionLevel),
        @"token": self.token ?: @"",
        @"session_id": self.sessionID ?: @"",
        @"device_id": self.deviceID ?: @"",
        @"saved_at": YXAccISODateString(),
    };
}

- (void)upsertCurrentIntoSavedAccounts {
    if (!self.isLoggedIn || self.username.length == 0) return;
    NSDictionary *dict = [self currentSessionDictionary];
    NSMutableArray<NSDictionary *> *arr = [NSMutableArray array];
    for (NSDictionary *item in self.savedAccountSessions) {
        NSString *name = YXAccTrim(item[@"username"]);
        if (name.length > 0 && ![name isEqualToString:self.username]) [arr addObject:item];
    }
    [arr addObject:dict];
    while (arr.count > kYXAccMaxSavedAccounts) [arr removeObjectAtIndex:0];
    self.savedAccountSessions = arr;
    [self saveSavedAccounts];
}

- (void)removeSavedSessionForUsername:(NSString *)username {
    if (username.length == 0) return;
    void (^work)(void) = ^{
        NSMutableArray<NSDictionary *> *arr = [NSMutableArray array];
        for (NSDictionary *item in self.savedAccountSessions) {
            if (![YXAccTrim(item[@"username"]) isEqualToString:username]) [arr addObject:item];
        }
        self.savedAccountSessions = arr;
        [self saveSavedAccounts];
    };
    if ([NSThread isMainThread]) work();
    else dispatch_async(dispatch_get_main_queue(), work);
}

- (void)clearSavedAccounts {
    void (^work)(void) = ^{
        [self.savedAccountSessions removeAllObjects];
        [self deleteKeychainForAccount:kYXAccKeychainSavedAccounts];
    };
    if ([NSThread isMainThread]) work();
    else dispatch_async(dispatch_get_main_queue(), work);
}

- (nullable NSDictionary *)savedSessionForUsername:(NSString *)username {
    for (NSDictionary *item in self.savedAccountSessions) {
        if ([YXAccTrim(item[@"username"]) isEqualToString:username]) return item;
    }
    return nil;
}

- (void)saveLocalSession {
    if (!self.isLoggedIn) return;
    NSDictionary *dict = [self currentSessionDictionary];
    NSData *data = [NSJSONSerialization dataWithJSONObject:dict options:0 error:nil];
    if (data.length > 0) [self setKeychainData:data forAccount:kYXAccKeychainSessionAccount];
    [self upsertCurrentIntoSavedAccounts];
}

- (void)notifyAccountChanged {
    void (^post)(void) = ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:YXUserAccountDidChangeNotification object:self];
    };
    if ([NSThread isMainThread]) post();
    else dispatch_async(dispatch_get_main_queue(), post);
}

- (void)clearLocalSessionWithoutRemote {
    [self stopPollTimer];
    self.username = nil;
    self.displayName = nil;
    self.role = nil;
    self.avatarBase64 = nil;
    self.permissionLevel = 3;
    self.announcementPermissions = YXAccNormalizePermissions(nil, 3);
    self.needsPermissionRefresh = NO;
    self.token = nil;
    self.sessionID = nil;
    [self deleteKeychainForAccount:kYXAccKeychainSessionAccount];
    [self notifyAccountChanged];
}

#pragma mark - 加密与哈希

- (nullable NSData *)deriveLoginKey:(NSString *)password salt:(NSData *)salt iterations:(NSUInteger)iterations {
    if (password.length == 0 || salt.length == 0 || iterations == 0) return nil;
    NSData *pwData = [password dataUsingEncoding:NSUTF8StringEncoding];
    if (pwData.length == 0) return nil;
    unsigned char derived[32];
    int status = CCKeyDerivationPBKDF(kCCPBKDF2,
                                      (const char *)pwData.bytes, pwData.length,
                                      (const uint8_t *)salt.bytes, salt.length,
                                      kCCPRFHmacAlgSHA256, (uint)iterations,
                                      derived, sizeof(derived));
    if (status != kCCSuccess) return nil;
    return [NSData dataWithBytes:derived length:sizeof(derived)];
}

- (nullable NSData *)sha256Data:(NSData *)data {
    if (!data) return nil;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    return [NSData dataWithBytes:digest length:CC_SHA256_DIGEST_LENGTH];
}

- (NSString *)hexStringFromData:(nullable NSData *)data {
    if (!data) return @"";
    const unsigned char *bytes = data.bytes;
    NSMutableString *hex = [NSMutableString stringWithCapacity:data.length * 2];
    for (NSUInteger i = 0; i < data.length; i++) {
        [hex appendFormat:@"%02x", bytes[i]];
    }
    return hex.copy;
}

- (BOOL)constantTimeEquals:(NSString *)a b:(NSString *)b {
    NSData *da = [a dataUsingEncoding:NSUTF8StringEncoding];
    NSData *db = [b dataUsingEncoding:NSUTF8StringEncoding];
    if (da.length != db.length) return NO;
    const unsigned char *pa = da.bytes;
    const unsigned char *pb = db.bytes;
    unsigned char diff = 0;
    for (NSUInteger i = 0; i < da.length; i++) diff |= (unsigned char)(pa[i] ^ pb[i]);
    return diff == 0;
}

- (nullable NSData *)aesDecryptData:(NSData *)cipher key:(NSData *)key iv:(NSData *)iv {
    if (cipher.length == 0 || key.length != kCCKeySizeAES256 || iv.length != kCCBlockSizeAES128) return nil;
    NSMutableData *out = [NSMutableData dataWithLength:cipher.length + kCCBlockSizeAES128];
    size_t outLength = 0;
    CCCryptorStatus status = CCCrypt(kCCDecrypt, kCCAlgorithmAES, kCCOptionPKCS7Padding,
                                     key.bytes, kCCKeySizeAES256, iv.bytes,
                                     cipher.bytes, cipher.length,
                                     out.mutableBytes, out.length, &outLength);
    if (status != kCCSuccess) return nil;
    out.length = outLength;
    return out.copy;
}

- (nullable NSData *)aesEncryptData:(NSData *)plain key:(NSData *)key iv:(NSData *)iv {
    if (plain.length == 0 || key.length != kCCKeySizeAES256 || iv.length != kCCBlockSizeAES128) return nil;
    NSMutableData *out = [NSMutableData dataWithLength:plain.length + kCCBlockSizeAES128];
    size_t outLength = 0;
    CCCryptorStatus status = CCCrypt(kCCEncrypt, kCCAlgorithmAES, kCCOptionPKCS7Padding,
                                     key.bytes, kCCKeySizeAES256, iv.bytes,
                                     plain.bytes, plain.length,
                                     out.mutableBytes, out.length, &outLength);
    if (status != kCCSuccess) return nil;
    out.length = outLength;
    return out.copy;
}

- (NSData *)randomBytesOfLength:(NSUInteger)length {
    NSMutableData *data = [NSMutableData dataWithLength:length];
    if (length > 0) SecRandomCopyBytes(kSecRandomDefault, length, data.mutableBytes);
    return data;
}

/// 按 user 现有 iterations 生成加盐哈希，并用密码派生密钥重新加密发布凭证
- (BOOL)applyPassword:(NSString *)password toUser:(NSMutableDictionary *)user token:(NSString *)token defaultIterations:(NSInteger)defaultIterations {
    NSInteger iterations = defaultIterations > 0 ? defaultIterations : 120000;
    if ([user[@"password_iterations"] isKindOfClass:[NSNumber class]]) {
        iterations = MAX(1, [user[@"password_iterations"] integerValue]);
    }
    NSData *salt = [self randomBytesOfLength:16];
    NSData *iv = [self randomBytesOfLength:16];
    NSData *loginKey = [self deriveLoginKey:password salt:salt iterations:(NSUInteger)iterations];
    NSData *tokenData = [token dataUsingEncoding:NSUTF8StringEncoding];
    if (!loginKey || !tokenData) return NO;
    NSData *cipher = [self aesEncryptData:tokenData key:loginKey iv:iv];
    if (!cipher) return NO;
    NSString *hashHex = [self hexStringFromData:[self sha256Data:loginKey]];
    user[@"salt"] = [salt base64EncodedStringWithOptions:0];
    user[@"password_hash"] = hashHex;
    user[@"password_algorithm"] = @"PBKDF2-HMAC-SHA256";
    user[@"password_iterations"] = @(iterations);
    user[@"password_hash_algorithm"] = @"SHA-256";
    user[@"token_cipher"] = @"AES-256-CBC";
    user[@"iv"] = [iv base64EncodedStringWithOptions:0];
    user[@"token_encrypted"] = [cipher base64EncodedStringWithOptions:0];
    return YES;
}

#pragma mark - 网络请求

- (NSMutableURLRequest *)requestWithURL:(NSString *)urlString
                                 method:(NSString *)method
                                  token:(nullable NSString *)token
                               bodyData:(nullable NSData *)bodyData {
    NSURL *url = [NSURL URLWithString:urlString];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = method;
    req.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    req.timeoutInterval = 15;
    [req setValue:@"SuiXinXia" forHTTPHeaderField:@"User-Agent"];
    [req setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    [req setValue:@"2022-11-28" forHTTPHeaderField:@"X-GitHub-Api-Version"];
    if (token.length > 0) {
        [req setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
    }
    if (bodyData.length > 0) {
        req.HTTPBody = bodyData;
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    return req;
}

- (NSString *)errorMessageFromData:(nullable NSData *)data fallback:(NSString *)fallback {
    if (![data isKindOfClass:[NSData class]] || data.length == 0) return fallback;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if ([obj isKindOfClass:[NSDictionary class]]) {
        id msg = ((NSDictionary *)obj)[@"message"];
        if ([msg isKindOfClass:[NSString class]] && [(NSString *)msg length] > 0) return (NSString *)msg;
    }
    return fallback;
}

/// 用 commits/main.atom 的最新 commit SHA 读取 raw 文件，绕过 raw/main 的 CDN 缓存
- (void)fetchUsersJSONWithCompletion:(void (^)(NSDictionary * _Nullable obj, NSString * _Nullable errorMessage))completion {
    if (!completion) return;
    NSMutableURLRequest *atomReq = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:kYXAccAtomURL]];
    atomReq.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    atomReq.timeoutInterval = 8;
    [atomReq setValue:@"application/atom+xml, application/xml" forHTTPHeaderField:@"Accept"];
    [atomReq setValue:@"SuiXinXia" forHTTPHeaderField:@"User-Agent"];

    [[self.session dataTaskWithRequest:atomReq completionHandler:^(NSData * _Nullable atomData, NSURLResponse * _Nullable atomResponse, NSError * _Nullable atomError) {
        NSString *sha = nil;
        NSHTTPURLResponse *atomHTTP = [atomResponse isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)atomResponse : nil;
        if (!atomError && (!atomHTTP || (atomHTTP.statusCode >= 200 && atomHTTP.statusCode < 300))) {
            sha = YXAccLatestCommitSHA(atomData);
        }
        NSString *ts = [NSString stringWithFormat:@"%.0f", [[NSDate date] timeIntervalSince1970] * 1000];
        NSString *urlString = sha.length > 0
            ? [NSString stringWithFormat:@"%@%@/%@?t=%@", kYXAccRawBase, sha, kYXAccUsersPath, ts]
            : [NSString stringWithFormat:@"%@main/%@?t=%@", kYXAccRawBase, kYXAccUsersPath, ts];
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlString]];
        req.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        req.timeoutInterval = 10;
        [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];
        [req setValue:@"SuiXinXia" forHTTPHeaderField:@"User-Agent"];
        [[self.session dataTaskWithRequest:req completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
            NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
            if (error) {
                completion(nil, @"无法连接云端账号服务，请检查网络后重试");
                return;
            }
            if (http && http.statusCode == 404) {
                completion(nil, @"云端账号配置不存在，请联系开发者");
                return;
            }
            if (!http || http.statusCode < 200 || http.statusCode >= 300) {
                completion(nil, [NSString stringWithFormat:@"读取云端账号配置失败（HTTP %ld）", (long)(http ? http.statusCode : 0)]);
                return;
            }
            id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if (![obj isKindOfClass:[NSDictionary class]] || ![((NSDictionary *)obj)[@"users"] isKindOfClass:[NSArray class]]) {
                completion(nil, @"云端账号配置格式异常");
                return;
            }
            completion((NSDictionary *)obj, nil);
        }] resume];
    }] resume];
}

- (void)fetchSessionsDocumentWithToken:(NSString *)token
                            completion:(void (^)(NSMutableDictionary * _Nullable doc,
                                                 NSString * _Nullable sha,
                                                 NSString * _Nullable errorMessage))completion {
    if (!completion) return;
    NSMutableURLRequest *req = [self requestWithURL:[kYXAccSessionsContentsURL stringByAppendingString:@"?ref=main"]
                                             method:@"GET"
                                              token:token
                                           bodyData:nil];
    [[self.session dataTaskWithRequest:req completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        if (error) {
            completion(nil, nil, @"无法连接云端账号服务，请检查网络后重试");
            return;
        }
        NSInteger status = http ? http.statusCode : 0;
        if (status == 404) {
            // 云端还没有会话文件时按空会话处理（首次 PUT 会自动创建）
            NSMutableDictionary *empty = [@{@"version": @1, @"sessions": [NSMutableDictionary dictionary]} mutableCopy];
            completion(empty, nil, nil);
            return;
        }
        if (status == 401 || status == 403) {
            completion(nil, nil, @"云端账号登录凭证无效或权限不足，请联系开发者更新账号配置");
            return;
        }
        if (status < 200 || status >= 300) {
            completion(nil, nil, [self errorMessageFromData:data fallback:[NSString stringWithFormat:@"读取云端账号会话失败（HTTP %ld）", (long)status]]);
            return;
        }
        id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (![obj isKindOfClass:[NSDictionary class]]) {
            completion(nil, nil, @"云端账号会话数据格式异常");
            return;
        }
        NSDictionary *meta = (NSDictionary *)obj;
        NSString *sha = [meta[@"sha"] isKindOfClass:[NSString class]] ? meta[@"sha"] : nil;
        NSString *contentB64 = [meta[@"content"] isKindOfClass:[NSString class]] ? meta[@"content"] : nil;
        NSMutableDictionary *doc = nil;
        if (contentB64.length > 0) {
            NSData *raw = [[NSData alloc] initWithBase64EncodedString:contentB64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
            id docObj = raw ? [NSJSONSerialization JSONObjectWithData:raw options:0 error:nil] : nil;
            if ([docObj isKindOfClass:[NSDictionary class]]) doc = [(NSDictionary *)docObj mutableCopy];
        }
        if (!doc) {
            doc = [@{@"version": @1, @"sessions": [NSMutableDictionary dictionary]} mutableCopy];
        }
        if (![doc[@"sessions"] isKindOfClass:[NSDictionary class]]) {
            doc[@"sessions"] = [NSMutableDictionary dictionary];
        }
        completion(doc, sha, nil);
    }] resume];
}

- (void)putSessionsDocument:(NSDictionary *)doc
                      token:(NSString *)token
                        sha:(nullable NSString *)sha
                    message:(NSString *)message
                 completion:(void (^)(BOOL success, BOOL conflict, NSString * _Nullable errorMessage))completion {
    NSError *jsonError = nil;
    NSData *docData = [NSJSONSerialization dataWithJSONObject:doc options:NSJSONWritingPrettyPrinted error:&jsonError];
    if (!docData || jsonError) {
        completion(NO, NO, @"生成云端账号会话数据失败");
        return;
    }
    NSMutableData *finalData = [docData mutableCopy];
    [finalData appendBytes:"\n" length:1];
    NSMutableDictionary *payload = [@{
        @"message": message ?: @"chore: update account session",
        @"content": [finalData base64EncodedStringWithOptions:0],
        @"branch": @"main",
    } mutableCopy];
    if (sha.length > 0) payload[@"sha"] = sha;
    NSData *bodyData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    NSMutableURLRequest *req = [self requestWithURL:kYXAccSessionsContentsURL method:@"PUT" token:token bodyData:bodyData];
    [[self.session dataTaskWithRequest:req completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        if (error) {
            completion(NO, NO, @"无法连接云端账号服务，请检查网络后重试");
            return;
        }
        NSInteger status = http ? http.statusCode : 0;
        if (status >= 200 && status < 300) {
            completion(YES, NO, nil);
            return;
        }
        NSString *msg = [self errorMessageFromData:data fallback:[NSString stringWithFormat:@"写入云端账号会话失败（HTTP %ld）", (long)status]];
        BOOL conflict = (status == 409) || (status == 422 && [msg.lowercaseString containsString:@"sha"]);
        if (status == 401 || status == 403) msg = @"云端账号登录凭证无效或权限不足，请联系开发者更新账号配置";
        completion(NO, conflict, msg);
    }] resume];
}

- (void)modifySessionsWithToken:(NSString *)token
                        attempt:(NSInteger)attempt
                         mutate:(BOOL (^)(NSMutableDictionary *sessions))mutate
                     completion:(void (^)(BOOL success, NSString * _Nullable errorMessage))completion {
    if (!completion) return;
    [self fetchSessionsDocumentWithToken:token completion:^(NSMutableDictionary * _Nullable doc, NSString * _Nullable sha, NSString * _Nullable errorMessage) {
        if (!doc) {
            completion(NO, errorMessage ?: @"读取云端账号会话失败");
            return;
        }
        id sessionsObj = doc[@"sessions"];
        NSMutableDictionary *sessions = [sessionsObj isKindOfClass:[NSDictionary class]]
            ? [sessionsObj mutableCopy]
            : [NSMutableDictionary dictionary];
        BOOL changed = mutate ? mutate(sessions) : NO;
        if (!changed) {
            completion(YES, nil);
            return;
        }
        doc[@"sessions"] = sessions;
        if (!doc[@"version"]) doc[@"version"] = @1;
        doc[@"updated_at"] = YXAccISODateString();
        [self putSessionsDocument:doc token:token sha:sha message:@"chore: update account session"
                       completion:^(BOOL success, BOOL conflict, NSString * _Nullable msg) {
            if (success) {
                completion(YES, nil);
                return;
            }
            if (conflict && attempt < 4) {
                [self modifySessionsWithToken:token attempt:attempt + 1 mutate:mutate completion:completion];
                return;
            }
            completion(NO, msg ?: @"更新云端账号会话失败");
        }];
    }];
}


#pragma mark - 格式校验

+ (nullable NSString *)validationMessageForUsername:(NSString *)username {
    NSString *clean = YXAccTrim(username);
    if (clean.length == 0) return @"用户名不能为空";
    if (clean.length > 32) return @"用户名不能超过 32 个字符";
    if ([clean rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].location != NSNotFound) {
        return @"用户名不能包含空格或换行";
    }
    if ([clean rangeOfCharacterFromSet:[NSCharacterSet controlCharacterSet]].location != NSNotFound) {
        return @"用户名包含不支持的字符";
    }
    return nil;
}

+ (nullable NSString *)validationMessageForPassword:(NSString *)password {
    if (password.length <= 9) return @"密码需超过 9 个字符（至少 10 位）";
    BOOL hasDigit = NO, hasUpper = NO, hasLower = NO, hasSpecial = NO;
    NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
    NSCharacterSet *upper = [NSCharacterSet uppercaseLetterCharacterSet];
    NSCharacterSet *lower = [NSCharacterSet lowercaseLetterCharacterSet];
    NSCharacterSet *alnum = [NSCharacterSet alphanumericCharacterSet];
    NSCharacterSet *whitespace = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    for (NSUInteger i = 0; i < password.length; i++) {
        unichar c = [password characterAtIndex:i];
        if ([digits characterIsMember:c]) hasDigit = YES;
        else if ([upper characterIsMember:c]) hasUpper = YES;
        else if ([lower characterIsMember:c]) hasLower = YES;
        else if (![alnum characterIsMember:c] && ![whitespace characterIsMember:c]) hasSpecial = YES;
    }
    if (!hasDigit || !hasUpper || !hasLower || !hasSpecial) {
        return @"密码需同时包含数字、大写字母、小写字母和特殊符号";
    }
    return nil;
}

#pragma mark - users.json 读写（需具备写入权限的发布凭证）

- (void)fetchUsersDocumentWithToken:(NSString *)token
                         completion:(void (^)(NSMutableDictionary * _Nullable doc,
                                              NSString * _Nullable sha,
                                              NSString * _Nullable errorMessage))completion {
    if (!completion) return;
    NSMutableURLRequest *req = [self requestWithURL:[kYXAccUsersContentsURL stringByAppendingString:@"?ref=main"]
                                             method:@"GET"
                                              token:token
                                           bodyData:nil];
    [[self.session dataTaskWithRequest:req completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        if (error) {
            completion(nil, nil, @"无法连接云端账号服务，请检查网络后重试");
            return;
        }
        NSInteger status = http ? http.statusCode : 0;
        if (status == 401 || status == 403) {
            completion(nil, nil, @"云端账号凭证无效或权限不足，请重新登录后再试");
            return;
        }
        if (status < 200 || status >= 300) {
            completion(nil, nil, [self errorMessageFromData:data fallback:[NSString stringWithFormat:@"读取云端账号配置失败（HTTP %ld）", (long)status]]);
            return;
        }
        id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (![obj isKindOfClass:[NSDictionary class]]) {
            completion(nil, nil, @"云端账号配置数据格式异常");
            return;
        }
        NSDictionary *meta = (NSDictionary *)obj;
        NSString *sha = [meta[@"sha"] isKindOfClass:[NSString class]] ? meta[@"sha"] : nil;
        NSString *contentB64 = [meta[@"content"] isKindOfClass:[NSString class]] ? meta[@"content"] : nil;
        NSMutableDictionary *doc = nil;
        if (contentB64.length > 0) {
            NSData *raw = [[NSData alloc] initWithBase64EncodedString:contentB64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
            id docObj = raw ? [NSJSONSerialization JSONObjectWithData:raw options:0 error:nil] : nil;
            if ([docObj isKindOfClass:[NSDictionary class]]) doc = [(NSDictionary *)docObj mutableCopy];
        }
        if (!doc || ![doc[@"users"] isKindOfClass:[NSArray class]]) {
            completion(nil, nil, @"云端账号配置格式异常");
            return;
        }
        completion(doc, sha, nil);
    }] resume];
}

- (void)putUsersDocument:(NSDictionary *)doc
                   token:(NSString *)token
                     sha:(nullable NSString *)sha
                 message:(NSString *)message
              completion:(void (^)(BOOL success, BOOL conflict, NSString * _Nullable errorMessage))completion {
    NSError *jsonError = nil;
    NSData *docData = [NSJSONSerialization dataWithJSONObject:doc options:NSJSONWritingPrettyPrinted error:&jsonError];
    if (!docData || jsonError) {
        completion(NO, NO, @"生成云端账号配置数据失败");
        return;
    }
    NSMutableData *finalData = [docData mutableCopy];
    [finalData appendBytes:"\n" length:1];
    NSMutableDictionary *payload = [@{
        @"message": message ?: @"chore: update accounts",
        @"content": [finalData base64EncodedStringWithOptions:0],
        @"branch": @"main",
    } mutableCopy];
    if (sha.length > 0) payload[@"sha"] = sha;
    NSData *bodyData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    NSMutableURLRequest *req = [self requestWithURL:kYXAccUsersContentsURL method:@"PUT" token:token bodyData:bodyData];
    [[self.session dataTaskWithRequest:req completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        if (error) {
            completion(NO, NO, @"无法连接云端账号服务，请检查网络后重试");
            return;
        }
        NSInteger status = http ? http.statusCode : 0;
        if (status >= 200 && status < 300) {
            completion(YES, NO, nil);
            return;
        }
        NSString *msg = [self errorMessageFromData:data fallback:[NSString stringWithFormat:@"写入云端账号配置失败（HTTP %ld）", (long)status]];
        BOOL conflict = (status == 409) || (status == 422 && [msg.lowercaseString containsString:@"sha"]);
        if (status == 401 || status == 403) msg = @"云端账号凭证无效或权限不足，请重新登录后再试";
        completion(NO, conflict, msg);
    }] resume];
}

- (void)modifyUsersDocumentWithToken:(NSString *)token
                             attempt:(NSInteger)attempt
                              mutate:(BOOL (^)(NSMutableDictionary *doc, NSString * _Nullable * _Nullable errorOut))mutate
                          completion:(void (^)(BOOL success, NSString * _Nullable errorMessage))completion {
    if (!completion) return;
    [self fetchUsersDocumentWithToken:token completion:^(NSMutableDictionary * _Nullable doc, NSString * _Nullable sha, NSString * _Nullable errorMessage) {
        if (!doc) {
            completion(NO, errorMessage ?: @"读取云端账号配置失败");
            return;
        }
        NSString *validationError = nil;
        BOOL changed = mutate ? mutate(doc, &validationError) : NO;
        if (validationError.length > 0) {
            completion(NO, validationError);
            return;
        }
        if (!changed) {
            completion(YES, nil);
            return;
        }
        doc[@"updated_at"] = YXAccISODateString();
        [self putUsersDocument:doc token:token sha:sha message:@"chore: update accounts"
                    completion:^(BOOL success, BOOL conflict, NSString * _Nullable msg) {
            if (success) {
                completion(YES, nil);
                return;
            }
            if (conflict && attempt < 4) {
                [self modifyUsersDocumentWithToken:token attempt:attempt + 1 mutate:mutate completion:completion];
                return;
            }
            completion(NO, msg ?: @"更新云端账号配置失败");
        }];
    }];
}

#pragma mark - 登录 / 退出

- (void)finishLogin:(BOOL)success
            message:(nullable NSString *)message
         completion:(void (^)(BOOL success, NSString * _Nullable message))completion {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (completion) completion(success, message);
    });
}

- (void)loginWithUsername:(NSString *)username
                 password:(NSString *)password
               completion:(void (^)(BOOL success, NSString * _Nullable message))completion {
    if (!completion) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.loginInProgress) {
            completion(NO, @"正在登录，请稍候");
            return;
        }
        NSString *cleanUsername = YXAccTrim(username);
        if (cleanUsername.length == 0) {
            completion(NO, @"请输入用户名");
            return;
        }
        if (password.length == 0) {
            completion(NO, @"请输入密码");
            return;
        }
        BOOL alreadySaved = ([self savedSessionForUsername:cleanUsername] != nil);
        if (!alreadySaved && self.savedAccountSessions.count >= kYXAccMaxSavedAccounts) {
            completion(NO, [NSString stringWithFormat:@"本机最多保存 %lu 个账号，请先在「切换账号」中移除一个已保存账号", (unsigned long)kYXAccMaxSavedAccounts]);
            return;
        }
        self.loginInProgress = YES;
        [self performLoginWithUsername:cleanUsername password:password completion:^(BOOL success, NSString * _Nullable message) {
            self.loginInProgress = NO;
            completion(success, message);
        }];
    });
}

- (void)performLoginWithUsername:(NSString *)username
                        password:(NSString *)password
                      completion:(void (^)(BOOL success, NSString * _Nullable message))completion {
    [self fetchUsersJSONWithCompletion:^(NSDictionary * _Nullable config, NSString * _Nullable errorMessage) {
        if (!config) {
            [self finishLogin:NO message:errorMessage ?: @"读取云端账号配置失败" completion:completion];
            return;
        }
        NSDictionary *user = nil;
        for (id item in (NSArray *)config[@"users"]) {
            if ([item isKindOfClass:[NSDictionary class]] && [YXAccTrim(((NSDictionary *)item)[@"username"]) isEqualToString:username]) {
                user = (NSDictionary *)item;
                break;
            }
        }
        if (!user) {
            [self finishLogin:NO message:@"用户名或密码错误" completion:completion];
            return;
        }
        NSNumber *iterNum = nil;
        if ([user[@"password_iterations"] isKindOfClass:[NSNumber class]]) iterNum = user[@"password_iterations"];
        else if ([config[@"iterations"] isKindOfClass:[NSNumber class]]) iterNum = config[@"iterations"];
        NSInteger iterations = iterNum ? MAX(1, iterNum.integerValue) : 120000;
        NSString *saltB64 = YXAccTrim(user[@"salt"]);
        NSString *hashHex = YXAccTrim(user[@"password_hash"]).lowercaseString;
        NSString *ivB64 = YXAccTrim(user[@"iv"]);
        NSString *cipherB64 = YXAccTrim(user[@"token_encrypted"]);
        if (saltB64.length == 0 || hashHex.length == 0 || ivB64.length == 0 || cipherB64.length == 0) {
            [self finishLogin:NO message:@"云端账号配置异常，请联系开发者" completion:completion];
            return;
        }
        NSData *salt = [[NSData alloc] initWithBase64EncodedString:saltB64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
        NSData *loginKey = [self deriveLoginKey:password salt:salt iterations:(NSUInteger)iterations];
        if (!loginKey) {
            [self finishLogin:NO message:@"账号校验失败，请重试" completion:completion];
            return;
        }
        NSString *calcHex = [self hexStringFromData:[self sha256Data:loginKey]];
        if (![self constantTimeEquals:calcHex b:hashHex]) {
            [self finishLogin:NO message:@"用户名或密码错误" completion:completion];
            return;
        }
        NSData *iv = [[NSData alloc] initWithBase64EncodedString:ivB64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
        NSData *cipher = [[NSData alloc] initWithBase64EncodedString:cipherB64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
        NSData *plain = [self aesDecryptData:cipher key:loginKey iv:iv];
        NSString *token = plain ? [[NSString alloc] initWithData:plain encoding:NSUTF8StringEncoding] : nil;
        token = YXAccTrim(token);
        if (token.length == 0) {
            [self finishLogin:NO message:@"云端账号登录凭证解密失败，请联系开发者" completion:completion];
            return;
        }
        NSInteger permissionLevel = YXAccParsePermissionLevel(user);
        NSString *role = YXAccTrim(user[@"role"]);
        if (role.length == 0) role = (permissionLevel == 1 ? @"admin" : (permissionLevel == 2 ? @"level2" : @"level3"));
        NSString *displayName = YXAccTrim(user[@"display_name"]);
        if (displayName.length == 0) displayName = username;
        NSString *avatar = YXAccTrim(user[@"avatar"]);
        NSDictionary<NSString *, NSNumber *> *permissions = YXAccNormalizePermissions(user[@"permissions"], permissionLevel);

        NSString *sessionID = [[NSUUID UUID] UUIDString];
        NSString *deviceID = self.deviceID ?: @"";
        NSDictionary *sessionInfo = @{
            @"device_id": deviceID,
            @"device_name": @"iPhone",
            @"session_id": sessionID,
            @"login_at": YXAccISODateString(),
        };
        __weak typeof(self) weakSelf = self;
        [self modifySessionsWithToken:token attempt:0 mutate:^BOOL(NSMutableDictionary *sessions) {
            sessions[username] = sessionInfo;
            return YES;
        } completion:^(BOOL success, NSString * _Nullable message) {
            YXUserAccountManager *strongSelf = weakSelf;
            if (!strongSelf) return;
            if (!success) {
                [strongSelf finishLogin:NO message:message ?: @"云端账号校验失败，请稍后重试" completion:completion];
                return;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                strongSelf.username = username;
                strongSelf.displayName = displayName;
                strongSelf.role = role;
                strongSelf.avatarBase64 = avatar.length > 0 ? avatar : nil;
                strongSelf.permissionLevel = permissionLevel;
                strongSelf.announcementPermissions = permissions;
                strongSelf.needsPermissionRefresh = NO;
                strongSelf.token = token;
                strongSelf.sessionID = sessionID;
                [strongSelf saveLocalSession];
                [[NSNotificationCenter defaultCenter] postNotificationName:YXUserAccountDidChangeNotification object:strongSelf];
                [strongSelf startSessionMonitoring];
                completion(YES, nil);
            });
        }];
    }];
}

- (void)logoutWithCompletion:(nullable void (^)(BOOL success, NSString * _Nullable message))completion {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *oldUsername = self.username;
        NSString *oldSessionID = self.sessionID;
        NSString *oldToken = self.token;
        [self clearLocalSessionWithoutRemote];
        [self clearSavedAccounts];
        if (completion) completion(YES, nil);
        if (oldUsername.length == 0 || oldSessionID.length == 0 || oldToken.length == 0) return;
        // 尽力清理云端会话；即使失败也不影响本机已退出（其他设备登录会直接覆盖旧会话）
        [self modifySessionsWithToken:oldToken attempt:0 mutate:^BOOL(NSMutableDictionary *sessions) {
            id current = sessions[oldUsername];
            if ([current isKindOfClass:[NSDictionary class]] &&
                [((NSDictionary *)current)[@"session_id"] isEqual:oldSessionID]) {
                [sessions removeObjectForKey:oldUsername];
                return YES;
            }
            return NO;
        } completion:^(BOOL success, NSString * _Nullable message) {
            (void)success;
            (void)message;
        }];
    });
}


#pragma mark - 多账号保存与切换

+ (NSUInteger)maximumSavedAccountCount {
    return kYXAccMaxSavedAccounts;
}

- (NSArray<NSDictionary<NSString *, id> *> *)savedAccountSummaries {
    NSMutableArray<NSDictionary<NSString *, id> *> *out = [NSMutableArray array];
    NSString *current = self.username ?: @"";
    for (NSDictionary *dict in self.savedAccountSessions) {
        NSString *username = YXAccTrim(dict[@"username"]);
        if (username.length == 0) continue;
        NSString *display = YXAccTrim(dict[@"display_name"]);
        if (display.length == 0) display = username;
        NSInteger level = 3;
        id levelValue = dict[@"permission_level"];
        if ([levelValue isKindOfClass:[NSNumber class]]) level = [(NSNumber *)levelValue integerValue];
        else if ([levelValue isKindOfClass:[NSString class]]) level = [(NSString *)levelValue integerValue];
        if (level < 1 || level > 3) level = 3;
        [out addObject:@{
            @"username": username,
            @"display_name": display,
            @"avatar": YXAccTrim(dict[@"avatar"]) ?: @"",
            @"permission_level": @(level),
            @"is_current": @([username isEqualToString:current]),
        }];
    }
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        BOOL ac = [a[@"is_current"] boolValue];
        BOOL bc = [b[@"is_current"] boolValue];
        if (ac != bc) return ac ? NSOrderedAscending : NSOrderedDescending;
        return [a[@"username"] localizedCaseInsensitiveCompare:b[@"username"]];
    }];
    return [out copy];
}

- (void)switchToSavedAccountWithUsername:(NSString *)username
                              completion:(void (^)(BOOL success, NSString * _Nullable message))completion {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!completion) return;
        if (!self.isLoggedIn || self.token.length == 0) {
            completion(NO, @"请先登录账号");
            return;
        }
        if (self.loginInProgress) {
            completion(NO, @"正在处理账号操作，请稍候");
            return;
        }
        NSString *cleanUsername = YXAccTrim(username);
        if (cleanUsername.length == 0) {
            completion(NO, @"账号信息异常");
            return;
        }
        if ([cleanUsername isEqualToString:self.username]) {
            completion(NO, @"当前已是该账号");
            return;
        }
        NSDictionary *saved = [self savedSessionForUsername:cleanUsername];
        if (!saved) {
            completion(NO, @"本机未保存该账号，请重新输入密码登录");
            return;
        }
        NSString *targetSessionID = YXAccTrim(saved[@"session_id"]);
        NSString *targetToken = YXAccTrim(saved[@"token"]);
        if (targetSessionID.length == 0 || targetToken.length == 0) {
            [self removeSavedSessionForUsername:cleanUsername];
            completion(NO, @"该账号本地凭证不完整，已从本机移除，请重新登录");
            return;
        }
        self.loginInProgress = YES;
        NSString *originUsername = self.username ?: @"";
        NSString *originSessionID = self.sessionID ?: @"";
        __weak typeof(self) weakSelf = self;
        [self fetchSessionsDocumentWithToken:targetToken completion:^(NSMutableDictionary * _Nullable doc, NSString * _Nullable sha, NSString * _Nullable errorMessage) {
            (void)sha;
            YXUserAccountManager *strongSelf = weakSelf;
            if (!strongSelf) return;
            if (!doc) {
                NSString *msg = errorMessage ?: @"云端账号校验失败，请稍后重试";
                BOOL credentialInvalid = ([msg rangeOfString:@"凭证无效"].location != NSNotFound ||
                                          [msg rangeOfString:@"权限不足"].location != NSNotFound);
                dispatch_async(dispatch_get_main_queue(), ^{
                    strongSelf.loginInProgress = NO;
                    if (credentialInvalid) {
                        [strongSelf removeSavedSessionForUsername:cleanUsername];
                        completion(NO, @"该账号登录凭证已失效，已从本机移除，请重新输入密码登录");
                    } else {
                        completion(NO, msg);
                    }
                });
                return;
            }
            NSDictionary *sessions = [doc[@"sessions"] isKindOfClass:[NSDictionary class]] ? doc[@"sessions"] : nil;
            id info = sessions[cleanUsername];
            NSString *remoteSessionID = nil;
            if ([info isKindOfClass:[NSDictionary class]]) {
                id value = ((NSDictionary *)info)[@"session_id"];
                if ([value isKindOfClass:[NSString class]]) remoteSessionID = (NSString *)value;
            }
            if (remoteSessionID.length == 0 || ![remoteSessionID isEqualToString:targetSessionID]) {
                [strongSelf removeSavedSessionForUsername:cleanUsername];
                dispatch_async(dispatch_get_main_queue(), ^{
                    strongSelf.loginInProgress = NO;
                    completion(NO, @"该账号已在其他设备登录或登录状态已失效，已从本机移除，请重新输入密码登录");
                });
                return;
            }
            [strongSelf fetchUsersJSONWithCompletion:^(NSDictionary * _Nullable config, NSString * _Nullable usersError) {
                YXUserAccountManager *inner = weakSelf;
                if (!inner) return;
                if (!config) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        inner.loginInProgress = NO;
                        completion(NO, usersError ?: @"读取云端账号配置失败，请稍后重试");
                    });
                    return;
                }
                NSDictionary *user = nil;
                for (id item in (NSArray *)config[@"users"]) {
                    if ([item isKindOfClass:[NSDictionary class]] && [YXAccTrim(((NSDictionary *)item)[@"username"]) isEqualToString:cleanUsername]) {
                        user = (NSDictionary *)item;
                        break;
                    }
                }
                if (!user) {
                    [inner removeSavedSessionForUsername:cleanUsername];
                    dispatch_async(dispatch_get_main_queue(), ^{
                        inner.loginInProgress = NO;
                        completion(NO, @"该账号不存在或已被移除，已从本机移除");
                    });
                    return;
                }
                NSInteger level = YXAccParsePermissionLevel(user);
                NSString *role = YXAccTrim(user[@"role"]);
                if (role.length == 0) role = (level == 1 ? @"admin" : (level == 2 ? @"level2" : @"level3"));
                NSString *display = YXAccTrim(user[@"display_name"]);
                if (display.length == 0) display = cleanUsername;
                NSString *avatar = YXAccTrim(user[@"avatar"]);
                NSDictionary<NSString *, NSNumber *> *permissions = YXAccNormalizePermissions(user[@"permissions"], level);
                dispatch_async(dispatch_get_main_queue(), ^{
                    inner.loginInProgress = NO;
                    // 切换期间如果当前账号已变化（被踢 / 退出），则不覆盖当前状态
                    if (![inner.username isEqualToString:originUsername] ||
                        ![inner.sessionID isEqualToString:originSessionID]) {
                        completion(NO, @"账号状态已变化，请重试");
                        return;
                    }
                    inner.username = cleanUsername;
                    inner.displayName = display;
                    inner.role = role;
                    inner.avatarBase64 = avatar.length > 0 ? avatar : nil;
                    inner.permissionLevel = level;
                    inner.announcementPermissions = permissions;
                    inner.needsPermissionRefresh = NO;
                    inner.token = targetToken;
                    inner.sessionID = targetSessionID;
                    [inner saveLocalSession];
                    [[NSNotificationCenter defaultCenter] postNotificationName:YXUserAccountDidChangeNotification object:inner];
                    [inner startSessionMonitoring];
                    completion(YES, nil);
                });
            }];
        }];
    });
}

- (void)removeSavedAccountWithUsername:(NSString *)username
                           completion:(void (^)(BOOL success, NSString * _Nullable message))completion {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!completion) return;
        NSString *cleanUsername = YXAccTrim(username);
        if (cleanUsername.length == 0) {
            completion(NO, @"账号信息异常");
            return;
        }
        if ([cleanUsername isEqualToString:self.username]) {
            completion(NO, @"当前登录账号不能移除，请使用「退出登录」");
            return;
        }
        if (![self savedSessionForUsername:cleanUsername]) {
            completion(NO, @"本机未保存该账号");
            return;
        }
        [self removeSavedSessionForUsername:cleanUsername];
        completion(YES, nil);
    });
}

#pragma mark - 个人资料 / 二级账号管理

- (void)finishAsyncCompletion:(void (^)(BOOL success, NSString * _Nullable message))completion
                      success:(BOOL)success
                      message:(nullable NSString *)message {
    if (!completion) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        completion(success, message);
    });
}

- (void)invalidateRemoteSessionForUsername:(NSString *)username token:(NSString *)token {
    if (username.length == 0 || token.length == 0) return;
    [self removeSavedSessionForUsername:username];
    NSString *revokedID = [@"revoked-" stringByAppendingString:[[NSUUID UUID] UUIDString]];
    [self modifySessionsWithToken:token attempt:0 mutate:^BOOL(NSMutableDictionary *sessions) {
        id current = sessions[username];
        if (![current isKindOfClass:[NSDictionary class]]) return NO;
        NSMutableDictionary *info = [((NSDictionary *)current) mutableCopy];
        info[@"session_id"] = revokedID;
        info[@"revoked_at"] = YXAccISODateString();
        sessions[username] = info;
        return YES;
    } completion:^(BOOL success, NSString * _Nullable errorMessage) {
        (void)success;
        (void)errorMessage;
    }];
}

- (void)updateOwnUsername:(NSString *)username
              newPassword:(nullable NSString *)newPassword
             avatarBase64:(nullable NSString *)avatarBase64
               completion:(void (^)(BOOL success, NSString * _Nullable message))completion {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.isLoggedIn || self.token.length == 0) {
            [self finishAsyncCompletion:completion success:NO message:@"请先登录账号"];
            return;
        }
        NSString *cleanUsername = YXAccTrim(username);
        NSString *userError = [YXUserAccountManager validationMessageForUsername:cleanUsername];
        if (userError.length > 0) {
            [self finishAsyncCompletion:completion success:NO message:userError];
            return;
        }
        BOOL changingPassword = newPassword.length > 0;
        if (changingPassword) {
            NSString *pwError = [YXUserAccountManager validationMessageForPassword:newPassword];
            if (pwError.length > 0) {
                [self finishAsyncCompletion:completion success:NO message:pwError];
                return;
            }
        }
        NSString *oldUsername = self.username ?: @"";
        NSString *token = self.token ?: @"";
        NSString *cleanAvatar = avatarBase64 ? YXAccTrim(avatarBase64) : nil;
        [self modifyUsersDocumentWithToken:token attempt:0 mutate:^BOOL(NSMutableDictionary *doc, NSString * _Nullable * _Nullable errorOut) {
            NSMutableArray *users = [doc[@"users"] mutableCopy];
            NSInteger targetIndex = NSNotFound;
            for (NSUInteger i = 0; i < users.count; i++) {
                if ([users[i] isKindOfClass:[NSDictionary class]] && [YXAccTrim(users[i][@"username"]) isEqualToString:oldUsername]) {
                    targetIndex = (NSInteger)i;
                    break;
                }
            }
            if (targetIndex == NSNotFound) {
                if (errorOut) *errorOut = @"云端找不到当前账号，请退出后重新登录";
                return NO;
            }
            if (![cleanUsername isEqualToString:oldUsername]) {
                for (NSUInteger i = 0; i < users.count; i++) {
                    if ((NSInteger)i == targetIndex) continue;
                    if ([users[i] isKindOfClass:[NSDictionary class]] && [YXAccTrim(users[i][@"username"]) isEqualToString:cleanUsername]) {
                        if (errorOut) *errorOut = @"该用户名已被使用，请换一个用户名";
                        return NO;
                    }
                }
            }
            NSMutableDictionary *user = [((NSDictionary *)users[(NSUInteger)targetIndex]) mutableCopy];
            user[@"username"] = cleanUsername;
            NSString *oldDisplay = YXAccTrim(user[@"display_name"]);
            if (oldDisplay.length == 0 || [oldDisplay isEqualToString:oldUsername]) user[@"display_name"] = cleanUsername;
            if (cleanAvatar != nil) {
                if (cleanAvatar.length > 0) user[@"avatar"] = cleanAvatar;
                else [user removeObjectForKey:@"avatar"];
            }
            if (changingPassword) {
                NSInteger iterations = [doc[@"iterations"] isKindOfClass:[NSNumber class]] ? [doc[@"iterations"] integerValue] : 120000;
                if (![self applyPassword:newPassword toUser:user token:token defaultIterations:iterations]) {
                    if (errorOut) *errorOut = @"生成新密码校验数据失败，请重试";
                    return NO;
                }
            }
            users[(NSUInteger)targetIndex] = user;
            doc[@"users"] = users;
            return YES;
        } completion:^(BOOL success, NSString * _Nullable errorMessage) {
            if (!success) {
                [self finishAsyncCompletion:completion success:NO message:errorMessage ?: @"保存个人资料失败"];
                return;
            }
            NSString *newToken = self.token ?: @"";
            void (^applyLocal)(void) = ^{
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (![self.username isEqualToString:oldUsername]) {
                        if (completion) completion(NO, @"账号状态已变化，请重试");
                        return;
                    }
                    if (![cleanUsername isEqualToString:oldUsername]) {
                        [self removeSavedSessionForUsername:oldUsername];
                    }
                    self.username = cleanUsername;
                    self.displayName = cleanUsername;
                    if (cleanAvatar != nil) self.avatarBase64 = cleanAvatar.length > 0 ? cleanAvatar : nil;
                    [self saveLocalSession];
                    [self notifyAccountChanged];
                    if (completion) completion(YES, nil);
                });
            };
            if ([cleanUsername isEqualToString:oldUsername]) {
                applyLocal();
                return;
            }
            [self modifySessionsWithToken:newToken attempt:0 mutate:^BOOL(NSMutableDictionary *sessions) {
                NSMutableDictionary *info = nil;
                id existing = sessions[oldUsername];
                if ([existing isKindOfClass:[NSDictionary class]]) {
                    info = [((NSDictionary *)existing) mutableCopy];
                    [sessions removeObjectForKey:oldUsername];
                }
                if (!info) {
                    info = [@{
                        @"device_id": self.deviceID ?: @"",
                        @"device_name": @"iPhone",
                        @"session_id": self.sessionID ?: @"",
                        @"login_at": YXAccISODateString(),
                    } mutableCopy];
                }
                sessions[cleanUsername] = info;
                return YES;
            } completion:^(BOOL success, NSString * _Nullable errorMessage) {
                (void)success;
                (void)errorMessage;
                applyLocal();
            }];
        }];
    });
}

- (void)fetchLevel2AccountsWithCompletion:(void (^)(NSArray<NSDictionary *> * _Nullable accounts,
                                                    NSString * _Nullable message))completion {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.isLoggedIn || self.token.length == 0 || self.permissionLevel != 1) {
            if (completion) completion(nil, @"仅一级权限账号可以管理账号");
            return;
        }
        NSString *token = self.token;
        [self fetchUsersDocumentWithToken:token completion:^(NSMutableDictionary * _Nullable doc, NSString * _Nullable sha, NSString * _Nullable errorMessage) {
            if (!doc) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (completion) completion(nil, errorMessage ?: @"读取账号列表失败");
                });
                return;
            }
            NSMutableArray<NSDictionary *> *result = [NSMutableArray array];
            for (id item in (NSArray *)doc[@"users"]) {
                if (![item isKindOfClass:[NSDictionary class]]) continue;
                NSDictionary *user = (NSDictionary *)item;
                if (YXAccParsePermissionLevel(user) != 2) continue;
                NSString *name = YXAccTrim(user[@"username"]);
                if (name.length == 0) continue;
                NSString *display = YXAccTrim(user[@"display_name"]);
                NSString *avatar = YXAccTrim(user[@"avatar"]);
                NSDictionary<NSString *, NSNumber *> *permissions = YXAccNormalizePermissions(user[@"permissions"], 2);
                [result addObject:@{
                    @"username": name,
                    @"display_name": display.length > 0 ? display : name,
                    @"avatar": avatar ?: @"",
                    @"permission_title": @"二级权限",
                    @"permission_level": @2,
                    @"permissions": permissions,
                }];
            }
            NSArray<NSDictionary *> *finalResult = [result copy];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(finalResult, nil);
            });
        }];
    });
}

- (void)createLevel2AccountWithUsername:(NSString *)username
                               password:(NSString *)password
                           avatarBase64:(nullable NSString *)avatarBase64
                            permissions:(nullable NSDictionary<NSString *, NSNumber *> *)permissions
                             completion:(void (^)(BOOL success, NSString * _Nullable message))completion {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.isLoggedIn || self.token.length == 0 || self.permissionLevel != 1) {
            [self finishAsyncCompletion:completion success:NO message:@"仅一级权限账号可以新增二级账号"];
            return;
        }
        NSString *cleanUsername = YXAccTrim(username);
        NSString *userError = [YXUserAccountManager validationMessageForUsername:cleanUsername];
        if (userError.length > 0) {
            [self finishAsyncCompletion:completion success:NO message:userError];
            return;
        }
        NSString *pwError = [YXUserAccountManager validationMessageForPassword:password ?: @""];
        if (pwError.length > 0) {
            [self finishAsyncCompletion:completion success:NO message:pwError];
            return;
        }
        NSString *token = self.token ?: @"";
        NSString *avatar = YXAccTrim(avatarBase64);
        [self modifyUsersDocumentWithToken:token attempt:0 mutate:^BOOL(NSMutableDictionary *doc, NSString * _Nullable * _Nullable errorOut) {
            NSMutableArray *users = [doc[@"users"] mutableCopy];
            for (id item in users) {
                if ([item isKindOfClass:[NSDictionary class]] && [YXAccTrim(item[@"username"]) isEqualToString:cleanUsername]) {
                    if (errorOut) *errorOut = @"该用户名已被使用，请换一个用户名";
                    return NO;
                }
            }
            NSMutableDictionary *user = [NSMutableDictionary dictionary];
            user[@"username"] = cleanUsername;
            user[@"display_name"] = cleanUsername;
            user[@"role"] = @"level2";
            user[@"permission_level"] = @2;
            user[@"level"] = @2;
            user[@"permission_title"] = @"二级权限";
            NSInteger iterations = [doc[@"iterations"] isKindOfClass:[NSNumber class]] ? [doc[@"iterations"] integerValue] : 120000;
            if (![self applyPassword:password toUser:user token:token defaultIterations:iterations]) {
                if (errorOut) *errorOut = @"生成账号校验数据失败，请重试";
                return NO;
            }
            if (avatar.length > 0) user[@"avatar"] = avatar;
            user[@"permissions"] = YXAccNormalizePermissions(permissions, 2);
            [users addObject:user];
            doc[@"users"] = users;
            return YES;
        } completion:^(BOOL success, NSString * _Nullable errorMessage) {
            [self finishAsyncCompletion:completion success:success message:success ? nil : (errorMessage ?: @"新增二级账号失败")];
        }];
    });
}

- (void)updateLevel2AccountWithOriginalUsername:(NSString *)originalUsername
                                    newUsername:(NSString *)newUsername
                                    newPassword:(nullable NSString *)newPassword
                                   avatarBase64:(nullable NSString *)avatarBase64
                                    permissions:(nullable NSDictionary<NSString *, NSNumber *> *)permissions
                                     completion:(void (^)(BOOL success, NSString * _Nullable message))completion {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.isLoggedIn || self.token.length == 0 || self.permissionLevel != 1) {
            [self finishAsyncCompletion:completion success:NO message:@"仅一级权限账号可以管理二级账号"];
            return;
        }
        NSString *oldName = YXAccTrim(originalUsername);
        NSString *cleanUsername = YXAccTrim(newUsername);
        NSString *userError = [YXUserAccountManager validationMessageForUsername:cleanUsername];
        if (oldName.length == 0 || userError.length > 0) {
            [self finishAsyncCompletion:completion success:NO message:userError.length ? userError : @"账号信息异常，请返回重试"];
            return;
        }
        BOOL changingPassword = newPassword.length > 0;
        if (changingPassword) {
            NSString *pwError = [YXUserAccountManager validationMessageForPassword:newPassword];
            if (pwError.length > 0) {
                [self finishAsyncCompletion:completion success:NO message:pwError];
                return;
            }
        }
        NSString *token = self.token ?: @"";
        NSString *cleanAvatar = avatarBase64 ? YXAccTrim(avatarBase64) : nil;
        __block BOOL didRename = NO;
        __block BOOL didChangePassword = changingPassword;
        [self modifyUsersDocumentWithToken:token attempt:0 mutate:^BOOL(NSMutableDictionary *doc, NSString * _Nullable * _Nullable errorOut) {
            didRename = NO;
            didChangePassword = changingPassword;
            NSMutableArray *users = [doc[@"users"] mutableCopy];
            NSInteger targetIndex = NSNotFound;
            for (NSUInteger i = 0; i < users.count; i++) {
                if ([users[i] isKindOfClass:[NSDictionary class]] && [YXAccTrim(users[i][@"username"]) isEqualToString:oldName]) {
                    targetIndex = (NSInteger)i;
                    break;
                }
            }
            if (targetIndex == NSNotFound) {
                if (errorOut) *errorOut = @"该账号不存在或已被移除";
                return NO;
            }
            NSDictionary *existing = users[(NSUInteger)targetIndex];
            if (YXAccParsePermissionLevel(existing) != 2) {
                if (errorOut) *errorOut = @"只能修改二级权限账号";
                return NO;
            }
            if (![cleanUsername isEqualToString:oldName]) {
                for (NSUInteger i = 0; i < users.count; i++) {
                    if ((NSInteger)i == targetIndex) continue;
                    if ([users[i] isKindOfClass:[NSDictionary class]] && [YXAccTrim(users[i][@"username"]) isEqualToString:cleanUsername]) {
                        if (errorOut) *errorOut = @"该用户名已被使用，请换一个用户名";
                        return NO;
                    }
                }
            }
            NSMutableDictionary *user = [existing mutableCopy];
            didRename = ![cleanUsername isEqualToString:oldName];
            user[@"username"] = cleanUsername;
            NSString *oldDisplay = YXAccTrim(user[@"display_name"]);
            if (oldDisplay.length == 0 || [oldDisplay isEqualToString:oldName]) user[@"display_name"] = cleanUsername;
            if (cleanAvatar != nil) {
                if (cleanAvatar.length > 0) user[@"avatar"] = cleanAvatar;
                else [user removeObjectForKey:@"avatar"];
            }
            if (permissions != nil) {
                user[@"permissions"] = YXAccNormalizePermissions(permissions, 2);
            } else if (![user[@"permissions"] isKindOfClass:[NSDictionary class]]) {
                user[@"permissions"] = YXAccNormalizePermissions(nil, 2);
            }
            if (changingPassword) {
                NSInteger iterations = [doc[@"iterations"] isKindOfClass:[NSNumber class]] ? [doc[@"iterations"] integerValue] : 120000;
                if (![self applyPassword:newPassword toUser:user token:token defaultIterations:iterations]) {
                    if (errorOut) *errorOut = @"生成新密码校验数据失败，请重试";
                    return NO;
                }
                didChangePassword = YES;
            }
            users[(NSUInteger)targetIndex] = user;
            doc[@"users"] = users;
            return YES;
        } completion:^(BOOL success, NSString * _Nullable errorMessage) {
            if (!success) {
                [self finishAsyncCompletion:completion success:NO message:errorMessage ?: @"保存二级账号失败"];
                return;
            }
            if (didRename || didChangePassword) {
                // 用户名或密码被管理员修改后，让该账号已登录的设备自动下线，需用新信息重新登录
                [self invalidateRemoteSessionForUsername:oldName token:token];
            }
            [self finishAsyncCompletion:completion success:YES message:nil];
        }];
    });
}

- (void)removeLevel2AccountWithUsername:(NSString *)username
                             completion:(void (^)(BOOL success, NSString * _Nullable message))completion {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.isLoggedIn || self.token.length == 0 || self.permissionLevel != 1) {
            [self finishAsyncCompletion:completion success:NO message:@"仅一级权限账号可以移除二级账号"];
            return;
        }
        NSString *cleanUsername = YXAccTrim(username);
        if (cleanUsername.length == 0) {
            [self finishAsyncCompletion:completion success:NO message:@"账号信息异常"];
            return;
        }
        if ([cleanUsername isEqualToString:self.username]) {
            [self finishAsyncCompletion:completion success:NO message:@"不能移除当前登录的一级账号"];
            return;
        }
        NSString *token = self.token ?: @"";
        [self modifyUsersDocumentWithToken:token attempt:0 mutate:^BOOL(NSMutableDictionary *doc, NSString * _Nullable * _Nullable errorOut) {
            NSMutableArray *users = [doc[@"users"] mutableCopy];
            NSInteger targetIndex = NSNotFound;
            for (NSUInteger i = 0; i < users.count; i++) {
                if ([users[i] isKindOfClass:[NSDictionary class]] && [YXAccTrim(users[i][@"username"]) isEqualToString:cleanUsername]) {
                    targetIndex = (NSInteger)i;
                    break;
                }
            }
            if (targetIndex == NSNotFound) {
                if (errorOut) *errorOut = @"该账号不存在或已被移除";
                return NO;
            }
            NSDictionary *existing = users[(NSUInteger)targetIndex];
            if (YXAccParsePermissionLevel(existing) != 2) {
                if (errorOut) *errorOut = @"只能移除二级权限账号，一级权限账号不可移除";
                return NO;
            }
            [users removeObjectAtIndex:(NSUInteger)targetIndex];
            doc[@"users"] = users;
            return YES;
        } completion:^(BOOL success, NSString * _Nullable errorMessage) {
            if (!success) {
                [self finishAsyncCompletion:completion success:NO message:errorMessage ?: @"移除二级账号失败"];
                return;
            }
            [self invalidateRemoteSessionForUsername:cleanUsername token:token];
            [self finishAsyncCompletion:completion success:YES message:nil];
        }];
    });
}

#pragma mark - 云端权限 / 资料同步（细粒度权限变更后自动生效）

- (void)refreshCurrentUserFromCloudIfNeeded {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.isLoggedIn || self.syncingProfile) return;
        NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
        if (now - self.lastProfileSyncTime < 15.0) return;
        self.lastProfileSyncTime = now;
        self.syncingProfile = YES;
        NSString *username = self.username ?: @"";
        if (username.length == 0) {
            self.syncingProfile = NO;
            return;
        }
        __weak typeof(self) weakSelf = self;
        [self fetchUsersJSONWithCompletion:^(NSDictionary * _Nullable config, NSString * _Nullable errorMessage) {
            (void)errorMessage;
            YXUserAccountManager *strongSelf = weakSelf;
            if (!strongSelf) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (![strongSelf.username isEqualToString:username]) {
                    strongSelf.syncingProfile = NO;
                    return;
                }
                strongSelf.syncingProfile = NO;
                if (!config) return;
                NSDictionary *user = nil;
                for (id item in (NSArray *)config[@"users"]) {
                    if ([item isKindOfClass:[NSDictionary class]] && [YXAccTrim(((NSDictionary *)item)[@"username"]) isEqualToString:username]) {
                        user = (NSDictionary *)item;
                        break;
                    }
                }
                if (!user) return;
                NSInteger level = YXAccParsePermissionLevel(user);
                NSString *role = YXAccTrim(user[@"role"]);
                if (role.length == 0) role = (level == 1 ? @"admin" : (level == 2 ? @"level2" : @"level3"));
                NSString *display = YXAccTrim(user[@"display_name"]);
                if (display.length == 0) display = username;
                NSString *avatar = YXAccTrim(user[@"avatar"]);
                NSDictionary<NSString *, NSNumber *> *permissions = YXAccNormalizePermissions(user[@"permissions"], level);
                NSString *oldAvatar = strongSelf.avatarBase64 ?: @"";
                BOOL changed = (strongSelf.permissionLevel != level ||
                                ![strongSelf.role isEqualToString:role] ||
                                ![strongSelf.displayName isEqualToString:display] ||
                                ![oldAvatar isEqualToString:avatar] ||
                                ![strongSelf.announcementPermissions isEqualToDictionary:permissions]);
                if (!changed && !strongSelf.needsPermissionRefresh) return;
                strongSelf.permissionLevel = level;
                strongSelf.role = role;
                strongSelf.displayName = display;
                strongSelf.avatarBase64 = avatar.length > 0 ? avatar : nil;
                strongSelf.announcementPermissions = permissions;
                strongSelf.needsPermissionRefresh = NO;
                [strongSelf saveLocalSession];
                [strongSelf notifyAccountChanged];
            });
        }];
    });
}

#pragma mark - 单设备会话检查

- (void)startSessionMonitoring {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.isLoggedIn) {
            [self stopPollTimer];
            return;
        }
        [self stopPollTimer];
        self.pollTimer = [NSTimer scheduledTimerWithTimeInterval:kYXAccPollInterval
                                                          target:self
                                                        selector:@selector(onPollTimer:)
                                                        userInfo:nil
                                                         repeats:YES];
        self.pollTimer.tolerance = 2.0;
        [self checkSessionNow];
    });
}

- (void)stopPollTimer {
    [self.pollTimer invalidate];
    self.pollTimer = nil;
}

- (void)onPollTimer:(NSTimer *)timer {
    [self checkSessionNow];
}

- (void)checkSessionNow {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.isLoggedIn || self.checkingSession) return;
        self.checkingSession = YES;
        [self refreshCurrentUserFromCloudIfNeeded];
        NSString *username = self.username;
        NSString *sessionID = self.sessionID;
        NSString *token = self.token;
        [self fetchSessionsDocumentWithToken:token completion:^(NSMutableDictionary * _Nullable doc, NSString * _Nullable sha, NSString * _Nullable errorMessage) {
            dispatch_async(dispatch_get_main_queue(), ^{
                self.checkingSession = NO;
                if (!doc) return;   // 网络或临时错误不误判下线
                if (![self.username isEqualToString:username] || ![self.sessionID isEqualToString:sessionID]) return;
                id sessionsObj = doc[@"sessions"];
                if (![sessionsObj isKindOfClass:[NSDictionary class]]) return;
                id info = ((NSDictionary *)sessionsObj)[username];
                NSString *remoteSessionID = nil;
                if ([info isKindOfClass:[NSDictionary class]]) {
                    id value = ((NSDictionary *)info)[@"session_id"];
                    if ([value isKindOfClass:[NSString class]]) remoteSessionID = (NSString *)value;
                }
                if (remoteSessionID.length > 0 && ![remoteSessionID isEqualToString:sessionID]) {
                    [self handleKickedForUsername:username];
                }
            });
        }];
    });
}

- (void)handleKickedForUsername:(NSString *)username {
    if (![self.username isEqualToString:username]) return;
    [self removeSavedSessionForUsername:username];
    [self clearLocalSessionWithoutRemote];
    self.pendingKickUsername = username;
    [self showPendingKickAlertIfPossible];
}

- (void)showPendingKickAlertIfPossible {
    if (self.pendingKickUsername.length == 0 || self.kickedAlertShowing) return;
    if ([UIApplication sharedApplication].applicationState != UIApplicationStateActive) return;
    UIViewController *top = YXTopViewController();
    if (!top) return;
    if ([top isKindOfClass:[UIAlertController class]]) top = top.presentingViewController ?: top;
    if (!top) return;
    NSString *kickedUsername = self.pendingKickUsername;
    self.pendingKickUsername = nil;
    self.kickedAlertShowing = YES;
    NSString *message = [NSString stringWithFormat:@"你的账号「%@」已在另一台设备登录，当前设备已自动退出登录。", kickedUsername];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"账号已下线"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        weakSelf.kickedAlertShowing = NO;
    }]];
    [top presentViewController:alert animated:YES completion:nil];
}

- (void)onAppDidBecomeActive:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.pendingKickUsername.length > 0) {
            [self showPendingKickAlertIfPossible];
            return;
        }
        if (self.isLoggedIn) {
            self.lastProfileSyncTime = 0;
            [self refreshCurrentUserFromCloudIfNeeded];
            [self startSessionMonitoring];
        }
    });
}

- (void)onAppDidEnterBackground:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self stopPollTimer];
    });
}

@end