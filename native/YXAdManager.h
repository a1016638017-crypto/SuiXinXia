//
//  YXAdManager.h
//  随心下 —— 开屏公益广告（全国优秀广播电视公益广告作品库 · 随机封面）
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 「开屏公益广告」开关（NSUserDefaults 键 gyggAdEnabled），默认开启
BOOL YXAdEnabled(void);
void YXAdSetEnabled(BOOL enabled);

/// 在 rootViewController 上全屏展示开屏公益广告（覆盖全屏，非弹窗）：右上角「跳过 N」按钮，全国文明库 3 秒、宝贝回家 5 秒自动跳过；关闭或加载失败立即跳过
void YXAdShowSplashAd(UIViewController * _Nullable rootViewController);

NS_ASSUME_NONNULL_END
