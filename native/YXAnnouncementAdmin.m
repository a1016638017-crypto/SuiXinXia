//
//  YXAnnouncementAdmin.m
//  随心下 —— 云公告开发者管理
//
//  云端验证方式（App 内不内置明文密钥）：
//    GitHub 仓库根目录 developer_auth.json 保存：
//      - key_sha256：开发者密钥文件的 SHA-256 校验值（云端对比用）
//      - token_encrypted：用密钥派生密钥 AES-256-CBC 加密后的仓库发布令牌
//    App 选择本地密钥文件后，计算 SHA-256 并拉取云端校验值对比；
//    对比一致则用本地密钥解密出发布令牌，再通过 GitHub Contents API 写入 announcements.json。
//  以后更换密钥只需更新云端 developer_auth.json 并分发新密钥文件，无需重新打包 App。
//

#import "YXAnnouncementAdmin.h"
#import <CommonCrypto/CommonDigest.h>
#import <CommonCrypto/CommonCryptor.h>
#import <Security/Security.h>

static NSString *const kYXAdminContentsURL = @"https://api.github.com/repos/a1016638017-crypto/SuiXinXia/contents/announcements.json";
static NSString *const kYXAdminRawBase = @"https://raw.githubusercontent.com/a1016638017-crypto/SuiXinXia/";
static NSString *const kYXAdminAtomURL = @"https://github.com/a1016638017-crypto/SuiXinXia/commits/main.atom";
static NSString *const kYXAdminAuthPath = @"developer_auth.json";
static NSString *const kYXAdminKeychainService = @"com.suixinxia.app.developer";
static NSString *const kYXAdminKeychainAccount = @"developer_key";
static NSString *const kYXAdminKeychainTokenAccount = @"developer_token";

@interface YXAnnouncementAdmin ()
@property (nonatomic, copy, readwrite, nullable) NSString *verifiedToken;
@property (nonatomic, strong) NSURLSession *session;
@end

@implementation YXAnnouncementAdmin

+ (instancetype)shared {
    static YXAnnouncementAdmin *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [YXAnnouncementAdmin new];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.timeoutIntervalForRequest = 15;
        cfg.timeoutIntervalForResource = 30;
        cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        _session = [NSURLSession sessionWithConfiguration:cfg];
        _verifiedToken = [self savedDeveloperToken];
    }
    return self;
}

- (BOOL)isVerified {
    return self.verifiedToken.length > 0;
}

- (void)clearVerification {
    self.verifiedToken = nil;
    [self clearSavedDeveloperToken];
}

- (BOOL)hasSavedVerification {
    return [self savedDeveloperToken].length > 0 || [self savedDeveloperKey].length > 0;
}

- (nullable NSString *)savedDeveloperKey {
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kYXAdminKeychainService,
        (__bridge id)kSecAttrAccount: kYXAdminKeychainAccount,
        (__bridge id)kSecReturnData: @YES,
        (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne,
    };
    CFTypeRef result = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
    if (status != errSecSuccess || !result) return nil;
    NSData *data = (__bridge_transfer NSData *)result;
    if (![data isKindOfClass:[NSData class]]) return nil;
    NSString *key = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    key = [key stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return key.length ? key : nil;
}

- (void)saveDeveloperKey:(NSString *)key {
    if (key.length == 0) return;
    NSData *data = [key dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kYXAdminKeychainService,
        (__bridge id)kSecAttrAccount: kYXAdminKeychainAccount,
    };
    SecItemDelete((__bridge CFDictionaryRef)query);
    NSMutableDictionary *add = [query mutableCopy];
    add[(__bridge id)kSecValueData] = data;
    add[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    SecItemAdd((__bridge CFDictionaryRef)add, NULL);
}

- (void)clearSavedDeveloperKey {
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kYXAdminKeychainService,
        (__bridge id)kSecAttrAccount: kYXAdminKeychainAccount,
    };
    SecItemDelete((__bridge CFDictionaryRef)query);
}

- (nullable NSString *)savedDeveloperToken {
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kYXAdminKeychainService,
        (__bridge id)kSecAttrAccount: kYXAdminKeychainTokenAccount,
        (__bridge id)kSecReturnData: @YES,
        (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne,
    };
    CFTypeRef result = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
    if (status != errSecSuccess || !result) return nil;
    NSData *data = (__bridge_transfer NSData *)result;
    if (![data isKindOfClass:[NSData class]]) return nil;
    NSString *token = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    token = [token stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return token.length ? token : nil;
}

- (void)saveDeveloperToken:(NSString *)token {
    if (token.length == 0) return;
    NSData *data = [token dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kYXAdminKeychainService,
        (__bridge id)kSecAttrAccount: kYXAdminKeychainTokenAccount,
    };
    SecItemDelete((__bridge CFDictionaryRef)query);
    NSMutableDictionary *add = [query mutableCopy];
    add[(__bridge id)kSecValueData] = data;
    add[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    SecItemAdd((__bridge CFDictionaryRef)add, NULL);
}

- (void)clearSavedDeveloperToken {
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kYXAdminKeychainService,
        (__bridge id)kSecAttrAccount: kYXAdminKeychainTokenAccount,
    };
    SecItemDelete((__bridge CFDictionaryRef)query);
}

- (void)restoreVerificationWithCompletion:(void (^)(BOOL))completion {
    if (!completion) return;
    if (self.verifiedToken.length > 0) {
        completion(YES);
        return;
    }
    NSString *token = [self savedDeveloperToken];
    if (token.length > 0) {
        self.verifiedToken = token;
        completion(YES);
        return;
    }
    NSString *key = [self savedDeveloperKey];
    if (key.length == 0) {
        completion(NO);
        return;
    }
    [self verifyKey:key completion:^(BOOL success, NSString * _Nullable message) {
        if (!success && [message isEqualToString:@"开发者验证密钥不正确"]) {
            [self clearSavedDeveloperKey];
        }
        completion(success);
    }];
}

- (NSString *)cleanKey:(NSString *)raw {
    NSString *key = raw ?: @"";
    key = [key stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([key hasPrefix:@"\uFEFF"]) key = [key substringFromIndex:1];
    // 兼容令牌文件里多写的前缀
    NSString *lower = key.lowercaseString;
    if ([lower hasPrefix:@"bearer "]) key = [[key substringFromIndex:7] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    else if ([lower hasPrefix:@"token "]) key = [[key substringFromIndex:6] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return key;
}

- (nullable NSString *)keyStrengthError:(NSString *)key {
    if (key.length < 64) {
        return [NSString stringWithFormat:@"开发者验证密钥至少需要 64 个字符（当前 %lu 个）", (unsigned long)key.length];
    }
    BOOL hasLower = NO, hasUpper = NO, hasDigit = NO, hasSpecial = NO;
    for (NSUInteger i = 0; i < key.length; i++) {
        unichar c = [key characterAtIndex:i];
        if (c >= 'a' && c <= 'z') hasLower = YES;
        else if (c >= 'A' && c <= 'Z') hasUpper = YES;
        else if (c >= '0' && c <= '9') hasDigit = YES;
        else if (![[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember:c]) hasSpecial = YES;
    }
    NSMutableArray<NSString *> *missing = [NSMutableArray array];
    if (!hasDigit) [missing addObject:@"数字"];
    if (!hasLower) [missing addObject:@"小写字母"];
    if (!hasUpper) [missing addObject:@"大写字母"];
    if (!hasSpecial) [missing addObject:@"特殊符号"];
    if (missing.count > 0) {
        return [NSString stringWithFormat:@"开发者验证密钥还需包含：%@", [missing componentsJoinedByString:@"、"]];
    }
    return nil;
}

- (NSMutableURLRequest *)requestWithURL:(NSString *)urlString
                                 method:(NSString *)method
                                  token:(NSString *)token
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

- (void)notify:(void (^)(void))block {
    if ([NSThread isMainThread]) block();
    else dispatch_async(dispatch_get_main_queue(), block);
}

- (NSData *)sha256Data:(NSData *)data {
    if (!data) return nil;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    return [NSData dataWithBytes:digest length:CC_SHA256_DIGEST_LENGTH];
}

- (NSString *)hexStringFromData:(NSData *)data {
    if (!data) return @"";
    const unsigned char *bytes = data.bytes;
    NSMutableString *hex = [NSMutableString stringWithCapacity:data.length * 2];
    for (NSUInteger i = 0; i < data.length; i++) {
        [hex appendFormat:@"%02x", bytes[i]];
    }
    return hex.copy;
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

static NSString *YXAdminLatestCommitSHA(NSData *data) {
    if (![data isKindOfClass:[NSData class]] || data.length == 0) return nil;
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (text.length == 0) return nil;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"Commit/([0-9a-f]{40})" options:0 error:nil];
    NSTextCheckingResult *match = [regex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    if (!match || match.numberOfRanges < 2) return nil;
    return [text substringWithRange:[match rangeAtIndex:1]];
}

- (void)fetchDeveloperAuthJSONWithCompletion:(void (^)(NSDictionary * _Nullable obj, NSString * _Nullable errorMessage))completion {
    NSMutableURLRequest *atomReq = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:kYXAdminAtomURL]];
    atomReq.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    atomReq.timeoutInterval = 8;
    [atomReq setValue:@"application/atom+xml, application/xml" forHTTPHeaderField:@"Accept"];
    [atomReq setValue:@"SuiXinXia" forHTTPHeaderField:@"User-Agent"];

    __weak typeof(self) weakSelf = self;
    [[self.session dataTaskWithRequest:atomReq
        completionHandler:^(NSData * _Nullable atomData, NSURLResponse * _Nullable atomResponse, NSError * _Nullable atomError) {
        YXAnnouncementAdmin *strongSelf = weakSelf;
        if (!strongSelf) return;
        NSHTTPURLResponse *atomHTTP = [atomResponse isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)atomResponse : nil;
        NSString *sha = nil;
        if (!atomError && (!atomHTTP || (atomHTTP.statusCode >= 200 && atomHTTP.statusCode < 300))) {
            sha = YXAdminLatestCommitSHA(atomData);
        }
        NSString *ts = [NSString stringWithFormat:@"%.0f", [[NSDate date] timeIntervalSince1970] * 1000];
        NSString *urlString = sha.length > 0
            ? [NSString stringWithFormat:@"%@%@/%@", kYXAdminRawBase, sha, kYXAdminAuthPath]
            : [NSString stringWithFormat:@"%@main/%@?t=%@", kYXAdminRawBase, kYXAdminAuthPath, ts];
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlString]];
        req.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        req.timeoutInterval = 10;
        [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];
        [req setValue:@"SuiXinXia" forHTTPHeaderField:@"User-Agent"];
        [[strongSelf.session dataTaskWithRequest:req
            completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
            YXAnnouncementAdmin *innerSelf = weakSelf;
            if (!innerSelf) return;
            NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
            if (error) {
                [innerSelf notify:^{ completion(nil, @"无法连接云端密钥配置，请检查网络后重试"); }];
                return;
            }
            if (!http || http.statusCode < 200 || http.statusCode >= 300) {
                [innerSelf notify:^{ completion(nil, [NSString stringWithFormat:@"读取云端密钥配置失败（HTTP %ld）", (long)(http ? http.statusCode : 0)]); }];
                return;
            }
            id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if (![obj isKindOfClass:[NSDictionary class]]) {
                [innerSelf notify:^{ completion(nil, @"云端密钥配置格式异常"); }];
                return;
            }
            [innerSelf notify:^{ completion((NSDictionary *)obj, nil); }];
        }] resume];
    }] resume];
}

#pragma mark - 云端验证

- (void)verifyKey:(NSString *)key
       completion:(void (^)(BOOL, NSString * _Nullable))completion {
    if (!completion) return;
    NSString *clean = [self cleanKey:key];
    if (clean.length == 0) {
        [self notify:^{ completion(NO, @"密钥文件内容为空"); }];
        return;
    }
    NSString *strengthError = [self keyStrengthError:clean];
    if (strengthError.length > 0) {
        [self notify:^{ completion(NO, strengthError); }];
        return;
    }

    NSData *keyData = [clean dataUsingEncoding:NSUTF8StringEncoding];
    NSData *keyHashData = [self sha256Data:keyData];
    NSString *keyHashHex = [self hexStringFromData:keyHashData];
    __weak typeof(self) weakSelf = self;
    [self fetchDeveloperAuthJSONWithCompletion:^(NSDictionary * _Nullable config, NSString * _Nullable configError) {
        YXAnnouncementAdmin *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (!config) {
            completion(NO, configError ?: @"无法读取云端密钥配置");
            return;
        }
        NSString *cloudHash = [config[@"key_sha256"] isKindOfClass:[NSString class]] ? [(NSString *)config[@"key_sha256"] lowercaseString] : @"";
        NSString *ivB64 = [config[@"iv"] isKindOfClass:[NSString class]] ? (NSString *)config[@"iv"] : @"";
        NSString *cipherB64 = [config[@"token_encrypted"] isKindOfClass:[NSString class]] ? (NSString *)config[@"token_encrypted"] : @"";
        if (cloudHash.length != 64 || ivB64.length == 0 || cipherB64.length == 0) {
            completion(NO, @"云端密钥配置异常");
            return;
        }
        if (![cloudHash isEqualToString:keyHashHex]) {
            completion(NO, @"开发者验证密钥不正确");
            return;
        }
        NSData *iv = [[NSData alloc] initWithBase64EncodedString:ivB64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
        NSData *cipher = [[NSData alloc] initWithBase64EncodedString:cipherB64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
        NSData *plain = [strongSelf aesDecryptData:cipher key:keyHashData iv:iv];
        NSString *token = plain ? [[NSString alloc] initWithData:plain encoding:NSUTF8StringEncoding] : nil;
        token = [token stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (token.length == 0) {
            completion(NO, @"云端发布凭证解密失败");
            return;
        }
        // 向云端确认解密出的发布凭证仍可访问公告文件
        NSURLRequest *checkReq = [strongSelf requestWithURL:[kYXAdminContentsURL stringByAppendingString:@"?ref=main"]
                                                     method:@"GET"
                                                      token:token
                                                   bodyData:nil];
        [[strongSelf.session dataTaskWithRequest:checkReq
            completionHandler:^(NSData * _Nullable checkData, NSURLResponse * _Nullable checkResponse, NSError * _Nullable checkError) {
            YXAnnouncementAdmin *innerSelf = weakSelf;
            if (!innerSelf) return;
            NSHTTPURLResponse *http = [checkResponse isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)checkResponse : nil;
            if (checkError) {
                [innerSelf notify:^{ completion(NO, @"无法连接云端仓库，请检查网络后重试"); }];
                return;
            }
            if (!http || http.statusCode < 200 || http.statusCode >= 300) {
                [innerSelf notify:^{ completion(NO, @"云端发布凭证无效或已过期，请联系开发者更新云端密钥配置"); }];
                return;
            }
            innerSelf.verifiedToken = token;
            [innerSelf saveDeveloperKey:clean];
            [innerSelf saveDeveloperToken:token];
            [innerSelf notify:^{ completion(YES, nil); }];
        }] resume];
    }];
}

#pragma mark - 读取 / 覆盖云端公告文件

- (void)fetchRemoteDocumentWithToken:(NSString *)token
                         completion:(void (^)(NSMutableDictionary * _Nullable doc,
                                              NSString * _Nullable sha,
                                              NSString * _Nullable errorMessage))completion {
    NSURLRequest *req = [self requestWithURL:[kYXAdminContentsURL stringByAppendingString:@"?ref=main"]
                                      method:@"GET"
                                       token:token
                                    bodyData:nil];
    __weak typeof(self) weakSelf = self;
    [[self.session dataTaskWithRequest:req
        completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
        YXAnnouncementAdmin *strongSelf = weakSelf;
        if (!strongSelf) return;
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        if (error) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, nil, @"无法连接云端，请检查网络后重试"); });
            return;
        }
        if (!http || http.statusCode < 200 || http.statusCode >= 300) {
            NSString *msg = [strongSelf errorMessageFromData:data fallback:[NSString stringWithFormat:@"读取云端公告失败（HTTP %ld）", (long)(http ? http.statusCode : 0)]];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, nil, msg); });
            return;
        }
        id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (![obj isKindOfClass:[NSDictionary class]]) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, nil, @"云端返回的数据格式异常"); });
            return;
        }
        NSDictionary *meta = (NSDictionary *)obj;
        NSString *sha = [meta[@"sha"] isKindOfClass:[NSString class]] ? meta[@"sha"] : nil;
        NSString *contentB64 = [meta[@"content"] isKindOfClass:[NSString class]] ? meta[@"content"] : nil;
        if (sha.length == 0 || contentB64.length == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, nil, @"云端公告文件内容异常"); });
            return;
        }
        NSData *raw = [[NSData alloc] initWithBase64EncodedString:contentB64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
        if (!raw) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, nil, @"云端公告文件解码失败"); });
            return;
        }
        id docObj = [NSJSONSerialization JSONObjectWithData:raw options:0 error:nil];
        NSMutableDictionary *doc = nil;
        if ([docObj isKindOfClass:[NSDictionary class]]) {
            doc = [(NSDictionary *)docObj mutableCopy];
        } else if ([docObj isKindOfClass:[NSArray class]]) {
            doc = [@{@"announcements": docObj} mutableCopy];
        }
        if (!doc || ![doc[@"announcements"] isKindOfClass:[NSArray class]]) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, nil, @"云端公告数据格式异常"); });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(doc, sha, nil); });
    }] resume];
}

- (void)putDocument:(NSDictionary *)doc
              token:(NSString *)token
                sha:(NSString *)sha
            message:(NSString *)message
         completion:(void (^)(BOOL success, NSData * _Nullable updatedData, NSString * _Nullable message))completion {
    NSError *jsonError = nil;
    NSData *docData = [NSJSONSerialization dataWithJSONObject:doc options:NSJSONWritingPrettyPrinted error:&jsonError];
    if (!docData || jsonError) {
        completion(NO, nil, @"生成公告数据失败");
        return;
    }
    // 追加换行，保持 announcements.json 的可读格式
    NSMutableData *finalData = [docData mutableCopy];
    [finalData appendBytes:"\n" length:1];

    NSDictionary *payload = @{
        @"message": message ?: @"chore: update cloud announcements",
        @"content": [finalData base64EncodedStringWithOptions:0],
        @"sha": sha,
        @"branch": @"main",
    };
    NSData *bodyData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    NSURLRequest *req = [self requestWithURL:kYXAdminContentsURL method:@"PUT" token:token bodyData:bodyData];
    __weak typeof(self) weakSelf = self;
    [[self.session dataTaskWithRequest:req
        completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
        YXAnnouncementAdmin *strongSelf = weakSelf;
        if (!strongSelf) return;
        NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
        if (error) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, nil, @"上传云端公告失败，请检查网络后重试"); });
            return;
        }
        if (!http || http.statusCode < 200 || http.statusCode >= 300) {
            NSString *msg = [strongSelf errorMessageFromData:data fallback:[NSString stringWithFormat:@"上传云端公告失败（HTTP %ld）", (long)(http ? http.statusCode : 0)]];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, nil, msg); });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(YES, finalData, nil); });
    }] resume];
}

#pragma mark - 新增 / 删除

- (void)addAnnouncementWithTitle:(NSString *)title
                         authors:(nullable NSArray<NSString *> *)authors
                            time:(nullable NSString *)time
                            body:(NSString *)body
                          pinned:(BOOL)pinned
                      completion:(void (^)(BOOL, NSData * _Nullable, NSString * _Nullable))completion {
    if (!completion) return;
    NSString *cleanTitle = [title stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *cleanBody = body ?: @"";
    if (cleanTitle.length == 0) {
        completion(NO, nil, @"请填写公告标题");
        return;
    }
    if ([cleanBody stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length == 0) {
        completion(NO, nil, @"请填写公告正文");
        return;
    }
    if (!self.isVerified) {
        completion(NO, nil, @"请先验证开发者身份");
        return;
    }

    NSDateFormatter *df = [NSDateFormatter new];
    df.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    df.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    df.dateFormat = @"yyyy-MM-dd'T'HH:mm:ssXXXXX";

    NSString *uuid = [[[NSUUID UUID] UUIDString] stringByReplacingOccurrencesOfString:@"-" withString:@""].lowercaseString;
    NSString *annId = [@"ann-" stringByAppendingString:[uuid substringToIndex:MIN((NSUInteger)10, uuid.length)]];

    NSMutableDictionary *item = [@{
        @"id": annId,
        @"title": cleanTitle,
        @"published_at": [df stringFromDate:[NSDate date]],
        @"body": cleanBody,
    } mutableCopy];
    if (authors.count > 0) item[@"authors"] = authors;
    NSString *cleanTime = [time stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (cleanTime.length > 0) item[@"time"] = cleanTime;
    if (pinned) item[@"pinned"] = @YES;

    NSString *token = self.verifiedToken;
    __weak typeof(self) weakSelf = self;
    [self fetchRemoteDocumentWithToken:token completion:^(NSMutableDictionary * _Nullable doc, NSString * _Nullable sha, NSString * _Nullable errorMessage) {
        YXAnnouncementAdmin *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (!doc || sha.length == 0) {
            completion(NO, nil, errorMessage ?: @"读取云端公告失败");
            return;
        }
        NSMutableArray *list = [doc[@"announcements"] mutableCopy];
        if (pinned) {
            NSInteger pinnedCount = 0;
            for (id existing in list) {
                if ([existing isKindOfClass:[NSDictionary class]]) {
                    id p = ((NSDictionary *)existing)[@"pinned"];
                    BOOL isPinned = NO;
                    if ([p isKindOfClass:[NSNumber class]]) {
                        isPinned = [p boolValue];
                    } else if ([p isKindOfClass:[NSString class]]) {
                        NSString *pText = [(NSString *)p lowercaseString];
                        isPinned = [pText isEqualToString:@"true"] || [pText isEqualToString:@"1"];
                    }
                    if (isPinned) pinnedCount++;
                }
            }
            if (pinnedCount >= 3) {
                completion(NO, nil, @"最多只能置顶 3 条公告，请先取消其他公告的置顶");
                return;
            }
        }
        [list insertObject:item atIndex:0];
        doc[@"announcements"] = list;
        [strongSelf putDocument:doc token:token sha:sha message:@"chore: add cloud announcement" completion:completion];
    }];
}

- (void)deleteAnnouncementWithId:(NSString *)announcementId
                      completion:(void (^)(BOOL, NSData * _Nullable, NSString * _Nullable))completion {
    if (!completion) return;
    if (announcementId.length == 0) {
        completion(NO, nil, @"当前公告缺少标识，无法删除");
        return;
    }
    if (!self.isVerified) {
        completion(NO, nil, @"请先验证开发者身份");
        return;
    }
    NSString *token = self.verifiedToken;
    __weak typeof(self) weakSelf = self;
    [self fetchRemoteDocumentWithToken:token completion:^(NSMutableDictionary * _Nullable doc, NSString * _Nullable sha, NSString * _Nullable errorMessage) {
        YXAnnouncementAdmin *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (!doc || sha.length == 0) {
            completion(NO, nil, errorMessage ?: @"读取云端公告失败");
            return;
        }
        NSMutableArray *list = [doc[@"announcements"] mutableCopy];
        NSInteger found = -1;
        for (NSUInteger i = 0; i < list.count; i++) {
            id item = list[i];
            if ([item isKindOfClass:[NSDictionary class]] && [((NSDictionary *)item)[@"id"] isEqual:announcementId]) {
                found = (NSInteger)i;
                break;
            }
        }
        if (found < 0) {
            completion(NO, nil, @"云端未找到这条公告，可能已被删除");
            return;
        }
        [list removeObjectAtIndex:(NSUInteger)found];
        doc[@"announcements"] = list;
        [strongSelf putDocument:doc token:token sha:sha message:@"chore: delete cloud announcement" completion:completion];
    }];
}

- (void)updateAnnouncementWithId:(NSString *)announcementId
                           title:(NSString *)title
                         authors:(nullable NSArray<NSString *> *)authors
                            time:(nullable NSString *)time
                            body:(NSString *)body
                          pinned:(BOOL)pinned
                      completion:(void (^)(BOOL, NSData * _Nullable, NSString * _Nullable))completion {
    if (!completion) return;
    if (announcementId.length == 0) {
        completion(NO, nil, @"当前公告缺少标识，无法编辑");
        return;
    }
    NSString *cleanTitle = [title stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *cleanBody = body ?: @"";
    if (cleanTitle.length == 0) {
        completion(NO, nil, @"请填写公告标题");
        return;
    }
    if ([cleanBody stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length == 0) {
        completion(NO, nil, @"请填写公告正文");
        return;
    }
    if (!self.isVerified) {
        completion(NO, nil, @"请先验证开发者身份");
        return;
    }
    NSString *token = self.verifiedToken;
    __weak typeof(self) weakSelf = self;
    [self fetchRemoteDocumentWithToken:token completion:^(NSMutableDictionary * _Nullable doc, NSString * _Nullable sha, NSString * _Nullable errorMessage) {
        YXAnnouncementAdmin *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (!doc || sha.length == 0) {
            completion(NO, nil, errorMessage ?: @"读取云端公告失败");
            return;
        }
        NSMutableArray *list = [doc[@"announcements"] mutableCopy];
        NSInteger found = -1;
        for (NSUInteger i = 0; i < list.count; i++) {
            id item = list[i];
            if ([item isKindOfClass:[NSDictionary class]] && [((NSDictionary *)item)[@"id"] isEqual:announcementId]) {
                found = (NSInteger)i;
                break;
            }
        }
        if (found < 0) {
            completion(NO, nil, @"云端未找到这条公告，可能已被删除");
            return;
        }
        if (pinned) {
            NSInteger pinnedCount = 0;
            for (NSUInteger i = 0; i < list.count; i++) {
                if ((NSInteger)i == found) continue;
                id item = list[i];
                if (![item isKindOfClass:[NSDictionary class]]) continue;
                id p = ((NSDictionary *)item)[@"pinned"];
                BOOL isPinned = NO;
                if ([p isKindOfClass:[NSNumber class]]) isPinned = [p boolValue];
                else if ([p isKindOfClass:[NSString class]]) {
                    NSString *pText = [(NSString *)p lowercaseString];
                    isPinned = [pText isEqualToString:@"true"] || [pText isEqualToString:@"1"];
                }
                if (isPinned) pinnedCount++;
            }
            if (pinnedCount >= 3) {
                completion(NO, nil, @"最多只能置顶 3 条公告，请先取消其他公告的置顶");
                return;
            }
        }
        NSMutableDictionary *updated = [((NSDictionary *)list[(NSUInteger)found]) mutableCopy];
        updated[@"title"] = cleanTitle;
        updated[@"body"] = cleanBody;
        NSString *cleanTime = [time stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (authors.count > 0) updated[@"authors"] = authors;
        else [updated removeObjectForKey:@"authors"];
        if (cleanTime.length > 0) updated[@"time"] = cleanTime;
        else [updated removeObjectForKey:@"time"];
        if (pinned) updated[@"pinned"] = @YES;
        else [updated removeObjectForKey:@"pinned"];
        // 保留原有 id / published_at 等字段
        list[(NSUInteger)found] = updated;
        doc[@"announcements"] = list;
        [strongSelf putDocument:doc token:token sha:sha message:@"chore: edit cloud announcement" completion:completion];
    }];
}

- (void)setAnnouncementPinned:(BOOL)pinned
               announcementId:(NSString *)announcementId
                   completion:(void (^)(BOOL, NSData * _Nullable, NSString * _Nullable))completion {
    if (!completion) return;
    if (announcementId.length == 0) {
        completion(NO, nil, @"当前公告缺少标识，无法修改置顶状态");
        return;
    }
    if (!self.isVerified) {
        completion(NO, nil, @"请先验证开发者身份");
        return;
    }
    NSString *token = self.verifiedToken;
    __weak typeof(self) weakSelf = self;
    [self fetchRemoteDocumentWithToken:token completion:^(NSMutableDictionary * _Nullable doc, NSString * _Nullable sha, NSString * _Nullable errorMessage) {
        YXAnnouncementAdmin *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (!doc || sha.length == 0) {
            completion(NO, nil, errorMessage ?: @"读取云端公告失败");
            return;
        }
        NSMutableArray *list = [doc[@"announcements"] mutableCopy];
        NSInteger found = -1;
        for (NSUInteger i = 0; i < list.count; i++) {
            id item = list[i];
            if ([item isKindOfClass:[NSDictionary class]] && [((NSDictionary *)item)[@"id"] isEqual:announcementId]) {
                found = (NSInteger)i;
                break;
            }
        }
        if (found < 0) {
            completion(NO, nil, @"云端未找到这条公告，可能已被删除");
            return;
        }
        if (pinned) {
            NSInteger pinnedCount = 0;
            for (NSUInteger i = 0; i < list.count; i++) {
                if ((NSInteger)i == found) continue;
                id item = list[i];
                if (![item isKindOfClass:[NSDictionary class]]) continue;
                id p = ((NSDictionary *)item)[@"pinned"];
                BOOL isPinned = NO;
                if ([p isKindOfClass:[NSNumber class]]) isPinned = [p boolValue];
                else if ([p isKindOfClass:[NSString class]]) {
                    NSString *pText = [(NSString *)p lowercaseString];
                    isPinned = [pText isEqualToString:@"true"] || [pText isEqualToString:@"1"];
                }
                if (isPinned) pinnedCount++;
            }
            if (pinnedCount >= 3) {
                completion(NO, nil, @"最多只能置顶 3 条公告，请先取消其他公告的置顶");
                return;
            }
        }
        NSMutableDictionary *updated = [((NSDictionary *)list[(NSUInteger)found]) mutableCopy];
        if (pinned) updated[@"pinned"] = @YES;
        else [updated removeObjectForKey:@"pinned"];
        list[(NSUInteger)found] = updated;
        doc[@"announcements"] = list;
        NSString *message = pinned ? @"chore: pin cloud announcement" : @"chore: unpin cloud announcement";
        [strongSelf putDocument:doc token:token sha:sha message:message completion:completion];
    }];
}

@end