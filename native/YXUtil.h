//
//  YXUtil.h
//  随心下 —— 通用工具：正则 / 字符串 / JSON 访问器 / 格式化 / 加密
//  纯 Objective-C 移植自云析 iOS（Swift）的 Text.swift / JSON.swift / CRC32 / C139 加解密
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// ---------- 错误 ----------
extern NSString *const YXErrorDomain;
/// 普通解析错误（message 直接展示给用户）
NSError *YXError(NSString *message);

typedef NS_ENUM(NSInteger, YXVideoErrorKind) {
    YXVideoErrorKindBlocked = 1,
    YXVideoErrorKindNotFound = 2,
    YXVideoErrorKindNetwork = 3,
    YXVideoErrorKindUnsupported = 4,
    YXVideoErrorKindUnknown = 5,
};
/// 视频解析错误（code 即 YXVideoErrorKind，localizedDescription 是给用户看的文案）
NSError *YXVideoError(YXVideoErrorKind kind, NSString *detail);

// ---------- 字符串 ----------
NSString *YXTrim(NSString * _Nullable s);
NSString *YXTrimTrailing(NSString *s, NSString *characters);
/// 文件名清洗：非法字符替换为 _，去首尾空白与点号
NSString *YXSanitizedFileName(NSString *name);
/// 截断到指定字符数（按组合字符边界）
NSString *YXPrefix(NSString *s, NSUInteger count);
/// 协议相对 // 与 http:// 统一升级为 https://
NSString *YXSecureURL(NSString * _Nullable url);
/// 取文件名用的基名（清洗 + 截断 80，空则用 fallback）
NSString *YXFileBase(NSString * _Nullable title, NSString *fallback);
/// 去 HTML 标签（<br /> 变 \n）并去首尾空白
NSString *YXCleanHTML(NSString * _Nullable raw);

// ---------- 正则 ----------
NSArray<NSString *> * _Nullable YXRegexGroupsOpt(NSString *pattern, NSString *text, NSRegularExpressionOptions options);
/// 默认大小写不敏感；返回分组数组（下标 0 为整体匹配，未参与匹配的分组为 @""），不匹配返回 nil
NSArray<NSString *> * _Nullable YXRegexGroups(NSString *pattern, NSString *text);
/// 第 group 个分组；group>0 且为空时返回 nil
NSString * _Nullable YXRegexFirstOpt(NSString *pattern, NSString *text, NSInteger group, NSRegularExpressionOptions options);
NSString * _Nullable YXRegexFirst(NSString *pattern, NSString *text);
NSArray<NSArray<NSString *> *> *YXRegexAllOpt(NSString *pattern, NSString *text, NSRegularExpressionOptions options);
NSArray<NSArray<NSString *> *> *YXRegexAll(NSString *pattern, NSString *text);
NSString *YXRegexEscape(NSString *text);

// ---------- JSON 访问器（对齐 Swift JSON 结构：缺字段 / null 一律默认值） ----------
id _Nullable YJNode(id _Nullable node, NSString *key);
id _Nullable YJFirst(id _Nullable node, NSArray<NSString *> *keys);
NSString *YJStr(id _Nullable node, NSString *key);
/// 依次尝试多个键名，返回第一个非空字符串
NSString *YJStrAny(id _Nullable node, NSArray<NSString *> *keys);
NSInteger YJInt(id _Nullable node, NSString *key);
long long YJLongLong(id _Nullable node, NSString *key);
BOOL YJBool(id _Nullable node, NSString *key);
NSDictionary * _Nullable YJDict(id _Nullable node, NSString *key);
NSArray *YJArr(id _Nullable node, NSString *key);
BOOL YJHas(id _Nullable node, NSString *key);
id _Nullable YJAt(id _Nullable node, NSUInteger index);
id _Nullable YJParseData(NSData * _Nullable data);
id _Nullable YJParseText(NSString * _Nullable text);
/// 把任意 JSON 节点转成字符串（字符串原样、数字 stringValue、其他为空串）
NSString *YJStringValue(id _Nullable raw);
long long YJLongLongValue(id _Nullable raw);
BOOL YJBoolValue(id _Nullable raw);

// ---------- 格式化 ----------
NSString *YXFormatDate(long long seconds);
/// 蓝奏「1.2 M」这类展示大小 → 字节数
long long YXParseDisplaySize(NSString * _Nullable text);

// ---------- 加密 / 哈希 ----------
NSString *YXMD5Hex(NSString *text);
uint32_t YXCRC32(NSData *data);
NSString *YXRandHex(NSUInteger length);
NSData *YXAES128CBCEncrypt(NSData *plain, NSData *key, NSData *iv);
NSData * _Nullable YXAES128CBCDecrypt(NSData *cipher, NSData *key, NSData *iv);
/// 去掉 gzip 头后按 raw DEFLATE 解压（失败返回 nil）
NSData * _Nullable YXGunzip(NSData *data);
/// URL-safe base64 解码（自动补 =），返回 UTF-8 字符串
NSString * _Nullable YXBase64URLDecodeToUTF8(NSString *text);
/// 持久化的 32 位随机十六进制设备号（存 NSUserDefaults）
NSString *YXDeviceHexId(NSString *defaultsKey);

NS_ASSUME_NONNULL_END