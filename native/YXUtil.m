//
//  YXUtil.m
//  随心下 —— 通用工具
//

#import "YXUtil.h"
#import <CommonCrypto/CommonDigest.h>
#import <CommonCrypto/CommonCryptor.h>
#import <zlib.h>
#import <stdlib.h>

NSString *const YXErrorDomain = @"SuiXinXia.YXError";

NSError *YXError(NSString *message) {
    NSString *text = message.length ? message : @"解析失败";
    return [NSError errorWithDomain:YXErrorDomain code:1 userInfo:@{NSLocalizedDescriptionKey: text}];
}

NSError *YXVideoError(YXVideoErrorKind kind, NSString *detail) {
    NSString *text = detail ?: @"";
    if (kind == YXVideoErrorKindBlocked) text = @"平台风控拦截了本次请求，请稍后重试";
    else if (kind == YXVideoErrorKindNotFound) text = @"内容不存在、已删除或不可见";
    else if (kind == YXVideoErrorKindNetwork) text = @"网络请求失败，请检查网络后重试";
    else if (kind == YXVideoErrorKindUnsupported) text = text.length ? text : @"暂不支持该链接";
    else if (text.length == 0) text = @"解析失败，请稍后重试";
    return [NSError errorWithDomain:YXErrorDomain code:kind userInfo:@{NSLocalizedDescriptionKey: text}];
}

static NSMutableDictionary<NSString *, NSRegularExpression *> *YXRegexCache(void);

#pragma mark - 字符串

NSString *YXTrim(NSString *s) {
    return [s ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

NSString *YXTrimTrailing(NSString *s, NSString *characters) {
    NSString *result = s ?: @"";
    NSCharacterSet *set = [NSCharacterSet characterSetWithCharactersInString:characters ?: @""];
    while (result.length > 0) {
        unichar last = [result characterAtIndex:result.length - 1];
        if (![set characterIsMember:last]) break;
        result = [result substringToIndex:result.length - 1];
    }
    return result;
}

NSString *YXSanitizedFileName(NSString *name) {
    NSString *raw = name ?: @"";
    NSCharacterSet *illegal = [NSCharacterSet characterSetWithCharactersInString:@"/\\:*?\"<>|\n\r\t"];
    NSString *cleaned = [[raw componentsSeparatedByCharactersInSet:illegal] componentsJoinedByString:@"_"];
    NSMutableCharacterSet *trimSet = [[NSCharacterSet whitespaceCharacterSet] mutableCopy];
    [trimSet addCharactersInString:@"."];
    return [cleaned stringByTrimmingCharactersInSet:trimSet];
}

NSString *YXPrefix(NSString *s, NSUInteger count) {
    if (!s || s.length == 0 || count == 0) return @"";
    if (s.length <= count) return s;
    NSRange r = [s rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, count)];
    if (r.length > s.length) r.length = s.length;
    return [s substringWithRange:r];
}

NSString *YXSecureURL(NSString *url) {
    if (![url isKindOfClass:[NSString class]] || url.length == 0) return @"";
    if ([url hasPrefix:@"//"]) return [@"https:" stringByAppendingString:url];
    if ([url hasPrefix:@"http://"]) return [@"https://" stringByAppendingString:[url substringFromIndex:7]];
    return url;
}

NSString *YXFileBase(NSString *title, NSString *fallback) {
    NSString *cleaned = YXPrefix(YXSanitizedFileName(title ?: @""), 80);
    return cleaned.length ? cleaned : (fallback ?: @"file");
}

NSString *YXCleanHTML(NSString *raw) {
    NSString *withBreaks = [(raw ?: @"") stringByReplacingOccurrencesOfString:@"<br />" withString:@"\n"];
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"<[^>]*>" options:0 error:nil];
    NSString *stripped = [regex stringByReplacingMatchesInString:withBreaks options:0 range:NSMakeRange(0, withBreaks.length) withTemplate:@""];
    return YXTrim(stripped);
}

#pragma mark - 正则

static NSMutableDictionary<NSString *, NSRegularExpression *> *YXRegexCache(void) {
    static NSMutableDictionary *cache;
    static NSLock *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSMutableDictionary dictionary];
        lock = [NSLock new];
    });
    return cache;
}

static NSRegularExpression * _Nullable YXCompiled(NSString *pattern, NSRegularExpressionOptions options) {
    if (pattern.length == 0) return nil;
    NSString *key = [NSString stringWithFormat:@"%lu|%@", (unsigned long)options, pattern];
    NSMutableDictionary *cache = YXRegexCache();
    NSRegularExpression *regex = nil;
    // 缓存锁（用 @synchronized 简单可靠）
    @synchronized (cache) {
        regex = cache[key];
        if (!regex) {
            regex = [NSRegularExpression regularExpressionWithPattern:pattern options:options error:nil];
            if (regex) cache[key] = regex;
        }
    }
    return regex;
}

static NSArray<NSString *> *YXMatchGroups(NSTextCheckingResult *match, NSString *text) {
    NSMutableArray<NSString *> *groups = [NSMutableArray arrayWithCapacity:match.numberOfRanges];
    for (NSUInteger i = 0; i < match.numberOfRanges; i++) {
        NSRange r = [match rangeAtIndex:i];
        if (r.location == NSNotFound) [groups addObject:@""];
        else [groups addObject:[text substringWithRange:r]];
    }
    return groups;
}

NSArray<NSString *> * _Nullable YXRegexGroupsOpt(NSString *pattern, NSString *text, NSRegularExpressionOptions options) {
    NSRegularExpression *regex = YXCompiled(pattern, options);
    if (!regex || !text) return nil;
    NSTextCheckingResult *match = [regex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    if (!match) return nil;
    return YXMatchGroups(match, text);
}

NSArray<NSString *> * _Nullable YXRegexGroups(NSString *pattern, NSString *text) {
    return YXRegexGroupsOpt(pattern, text, NSRegularExpressionCaseInsensitive);
}

NSString * _Nullable YXRegexFirstOpt(NSString *pattern, NSString *text, NSInteger group, NSRegularExpressionOptions options) {
    NSArray<NSString *> *groups = YXRegexGroupsOpt(pattern, text, options);
    if (!groups || group < 0 || (NSUInteger)group >= groups.count) return nil;
    NSString *value = groups[(NSUInteger)group];
    if (value.length == 0 && group > 0) return nil;
    return value;
}

NSString * _Nullable YXRegexFirst(NSString *pattern, NSString *text) {
    return YXRegexFirstOpt(pattern, text, 1, NSRegularExpressionCaseInsensitive);
}

NSArray<NSArray<NSString *> *> *YXRegexAllOpt(NSString *pattern, NSString *text, NSRegularExpressionOptions options) {
    NSRegularExpression *regex = YXCompiled(pattern, options);
    if (!regex || !text) return @[];
    NSArray<NSTextCheckingResult *> *matches = [regex matchesInString:text options:0 range:NSMakeRange(0, text.length)];
    NSMutableArray<NSArray<NSString *> *> *result = [NSMutableArray arrayWithCapacity:matches.count];
    for (NSTextCheckingResult *m in matches) [result addObject:YXMatchGroups(m, text)];
    return result;
}

NSArray<NSArray<NSString *> *> *YXRegexAll(NSString *pattern, NSString *text) {
    return YXRegexAllOpt(pattern, text, NSRegularExpressionCaseInsensitive);
}

NSString *YXRegexEscape(NSString *text) {
    return [NSRegularExpression escapedPatternForString:text ?: @""];
}

#pragma mark - JSON 访问器

static id _Nullable YJNorm(id _Nullable raw) {
    if (raw == nil || raw == [NSNull null]) return nil;
    return raw;
}

id _Nullable YJNode(id _Nullable node, NSString *key) {
    id n = YJNorm(node);
    if (![n isKindOfClass:[NSDictionary class]] || !key) return nil;
    return YJNorm(((NSDictionary *)n)[key]);
}

id _Nullable YJFirst(id _Nullable node, NSArray<NSString *> *keys) {
    for (NSString *key in keys) {
        id v = YJNode(node, key);
        if (v != nil) return v;
    }
    return nil;
}

NSString *YJStringValue(id _Nullable raw) {
    id n = YJNorm(raw);
    if ([n isKindOfClass:[NSString class]]) {
        NSString *s = (NSString *)n;
        return [s isEqualToString:@"null"] ? @"" : s;
    }
    if ([n isKindOfClass:[NSNumber class]]) return [(NSNumber *)n stringValue];
    return @"";
}

long long YJLongLongValue(id _Nullable raw) {
    id n = YJNorm(raw);
    if ([n isKindOfClass:[NSNumber class]]) return [(NSNumber *)n longLongValue];
    if ([n isKindOfClass:[NSString class]]) {
        NSString *s = (NSString *)n;
        long long v = s.longLongValue;
        if (v == 0 && s.length > 0 && ![s hasPrefix:@"0"]) {
            // 兼容 "1.2e3" 之类的字符串数字
            double d = s.doubleValue;
            if (d != 0) return (long long)d;
        }
        return v;
    }
    return 0;
}

BOOL YJBoolValue(id _Nullable raw) {
    id n = YJNorm(raw);
    if ([n isKindOfClass:[NSNumber class]]) return [(NSNumber *)n boolValue];
    if ([n isKindOfClass:[NSString class]]) {
        NSString *s = (NSString *)n;
        return [s isEqualToString:@"true"] || [s isEqualToString:@"1"];
    }
    return NO;
}

NSString *YJStr(id _Nullable node, NSString *key) {
    return YJStringValue(YJNode(node, key));
}

NSString *YJStrAny(id _Nullable node, NSArray<NSString *> *keys) {
    for (NSString *key in keys) {
        NSString *v = YJStr(node, key);
        if (v.length) return v;
    }
    return @"";
}

NSInteger YJInt(id _Nullable node, NSString *key) {
    return (NSInteger)YJLongLongValue(YJNode(node, key));
}

long long YJLongLong(id _Nullable node, NSString *key) {
    return YJLongLongValue(YJNode(node, key));
}

BOOL YJBool(id _Nullable node, NSString *key) {
    return YJBoolValue(YJNode(node, key));
}

NSDictionary * _Nullable YJDict(id _Nullable node, NSString *key) {
    id v = YJNode(node, key);
    return [v isKindOfClass:[NSDictionary class]] ? (NSDictionary *)v : nil;
}

NSArray *YJArr(id _Nullable node, NSString *key) {
    id v = YJNode(node, key);
    return [v isKindOfClass:[NSArray class]] ? (NSArray *)v : @[];
}

BOOL YJHas(id _Nullable node, NSString *key) {
    return YJNode(node, key) != nil;
}

id _Nullable YJAt(id _Nullable node, NSUInteger index) {
    id n = YJNorm(node);
    if (![n isKindOfClass:[NSArray class]]) return nil;
    NSArray *a = (NSArray *)n;
    if (index >= a.count) return nil;
    return YJNorm(a[index]);
}

id _Nullable YJParseData(NSData *data) {
    if (data.length == 0) return nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingAllowFragments error:nil];
    return YJNorm(obj);
}

id _Nullable YJParseText(NSString *text) {
    if (text.length == 0) return nil;
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    return YJParseData(data);
}

#pragma mark - 格式化

NSString *YXFormatDate(long long seconds) {
    if (seconds <= 0) return @"";
    static NSDateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [NSDateFormatter new];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.dateFormat = @"yyyy-MM-dd HH:mm";
    });
    @synchronized (formatter) {
        return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)seconds]];
    }
}

long long YXParseDisplaySize(NSString *text) {
    NSArray<NSString *> *g = YXRegexGroups(@"([\\d.]+)\\s*([KMGT]?)", YXTrim(text));
    if (!g || g.count < 3) return 0;
    double value = g[1].doubleValue;
    NSString *unit = [g[2] uppercaseString];
    double factor = 1;
    if ([unit isEqualToString:@"K"]) factor = 1024.0;
    else if ([unit isEqualToString:@"M"]) factor = 1024.0 * 1024;
    else if ([unit isEqualToString:@"G"]) factor = 1024.0 * 1024 * 1024;
    else if ([unit isEqualToString:@"T"]) factor = 1024.0 * 1024 * 1024 * 1024;
    return (long long)(value * factor);
}

#pragma mark - 加密 / 哈希

NSString *YXMD5Hex(NSString *text) {
    NSData *data = [text ?: @"" dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_MD5_DIGEST_LENGTH];
    CC_MD5(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *out = [NSMutableString stringWithCapacity:CC_MD5_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) [out appendFormat:@"%02x", digest[i]];
    return out;
}

static uint32_t YXCRC32Table[256];
static dispatch_once_t YXCRC32Once;

uint32_t YXCRC32(NSData *data) {
    dispatch_once(&YXCRC32Once, ^{
        for (uint32_t i = 0; i < 256; i++) {
            uint32_t c = i;
            for (int k = 0; k < 8; k++) c = (c & 1) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1);
            YXCRC32Table[i] = c;
        }
    });
    uint32_t crc = 0xFFFFFFFFu;
    const uint8_t *bytes = data.bytes;
    for (NSUInteger i = 0; i < data.length; i++) crc = YXCRC32Table[(crc ^ bytes[i]) & 0xFF] ^ (crc >> 8);
    return crc ^ 0xFFFFFFFFu;
}

NSString *YXRandHex(NSUInteger length) {
    static const char *hex = "0123456789abcdef";
    NSMutableString *out = [NSMutableString stringWithCapacity:length];
    for (NSUInteger i = 0; i < length; i++) [out appendFormat:@"%c", hex[arc4random_uniform(16)]];
    return out;
}

NSData *YXAES128CBCEncrypt(NSData *plain, NSData *key, NSData *iv) {
    size_t outSize = 0;
    NSMutableData *out = [NSMutableData dataWithLength:plain.length + kCCBlockSizeAES128];
    CCCryptorStatus status = CCCrypt(kCCEncrypt, kCCAlgorithmAES, kCCOptionPKCS7Padding,
                                     key.bytes, key.length, iv.bytes,
                                     plain.bytes, plain.length,
                                     out.mutableBytes, out.length, &outSize);
    if (status != kCCSuccess) return [NSData data];
    out.length = outSize;
    return out;
}

NSData * _Nullable YXAES128CBCDecrypt(NSData *cipher, NSData *key, NSData *iv) {
    if (cipher.length == 0) return nil;
    size_t outSize = 0;
    NSMutableData *out = [NSMutableData dataWithLength:cipher.length + kCCBlockSizeAES128];
    CCCryptorStatus status = CCCrypt(kCCDecrypt, kCCAlgorithmAES, kCCOptionPKCS7Padding,
                                     key.bytes, key.length, iv.bytes,
                                     cipher.bytes, cipher.length,
                                     out.mutableBytes, out.length, &outSize);
    if (status != kCCSuccess) return nil;
    out.length = outSize;
    return out;
}

NSData * _Nullable YXGunzip(NSData *data) {
    const uint8_t *bytes = data.bytes;
    NSUInteger count = data.length;
    if (count <= 18) return nil;
    uint8_t flags = bytes[3];
    NSUInteger index = 10;
    if ((flags & 0x04) && count > index + 2) {
        index += 2 + ((NSUInteger)bytes[index] | ((NSUInteger)bytes[index + 1] << 8));
    }
    if (flags & 0x08) { while (index < count && bytes[index] != 0) index++; index++; }
    if (flags & 0x10) { while (index < count && bytes[index] != 0) index++; index++; }
    if (flags & 0x02) index += 2;
    if (index >= count - 8) return nil;
    NSUInteger deflatedLength = count - 8 - index;

    z_stream stream;
    memset(&stream, 0, sizeof(stream));
    if (inflateInit2(&stream, -MAX_WBITS) != Z_OK) return nil;
    stream.next_in = (Bytef *)(bytes + index);
    stream.avail_in = (uInt)deflatedLength;

    NSMutableData *result = [NSMutableData data];
    uint8_t buffer[16384];
    int status = Z_OK;
    while (status == Z_OK) {
        stream.next_out = buffer;
        stream.avail_out = sizeof(buffer);
        status = inflate(&stream, Z_NO_FLUSH);
        NSUInteger produced = sizeof(buffer) - stream.avail_out;
        if (produced > 0) [result appendBytes:buffer length:produced];
        if (status == Z_STREAM_END) break;
        if (status != Z_OK) break;
    }
    inflateEnd(&stream);
    if (status != Z_STREAM_END) return nil;
    return result;
}

NSString * _Nullable YXBase64URLDecodeToUTF8(NSString *text) {
    if (text.length == 0) return nil;
    NSString *normalized = [[text stringByReplacingOccurrencesOfString:@"-" withString:@"+"]
                            stringByReplacingOccurrencesOfString:@"_" withString:@"/"];
    normalized = [normalized stringByRemovingPercentEncoding] ?: normalized;
    while (normalized.length % 4 != 0) normalized = [normalized stringByAppendingString:@"="];
    NSData *data = [[NSData alloc] initWithBase64EncodedString:normalized options:NSDataBase64DecodingIgnoreUnknownCharacters];
    if (!data) return nil;
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

NSString *YXDeviceHexId(NSString *defaultsKey) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *saved = [defaults stringForKey:defaultsKey];
    if (saved.length > 0) return saved;
    NSString *value = YXRandHex(32);
    [defaults setObject:value forKey:defaultsKey];
    return value;
}