//
//  YXHeadlessWebView.h
//  随心下 —— 无界面 WKWebView：加载页面 → 轮询就绪脚本 → 执行提取脚本拿 JSON 字符串（移植自 HeadlessWebView.swift）
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface YXHeadlessWebView : NSObject

/// 同步阻塞（内部切到主线程创建 WKWebView 并用定时器轮询），可在任意后台线程调用；超时或失败返回 nil
+ (NSString *_Nullable)loadAndExtractURL:(NSString *)url
                               userAgent:(NSString *)userAgent
                            readyCheckJS:(NSString *)readyCheckJS
                               extractJS:(NSString *)extractJS
                         documentStartJS:(NSArray<NSString *> *)documentStartJS
                                 timeout:(NSTimeInterval)timeout;

@end

NS_ASSUME_NONNULL_END