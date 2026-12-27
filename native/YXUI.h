//
//  YXUI.h
//  随心下 —— 通用界面小工具（配色 / 格式化 / 弹窗）
//

#import <UIKit/UIKit.h>

UIColor *YXAccentColor(void);
NSString *YXFormatBytes(long long bytes);
NSString *YXFormatSpeed(double bytesPerSecond);
NSString *YXStringify(id value, NSString *fallback);
void YXShowAlert(UIViewController *vc, NSString *title, NSString *message);
/// 全屏加载遮罩：busy=YES 显示（带旋转指示器与文案），busy=NO 移除
void YXShowBusy(UIViewController *vc, BOOL busy, NSString * _Nullable message);
/// 线程数选择弹窗：1 / 4 / 8 / 16 / 32（语义同 aria2 的 -s/-x）
void YXShowThreadPicker(UIViewController *vc, NSString *title, NSString *subtitle, void (^selected)(NSInteger threads));
/// 当前最顶层的控制器（用于在任意页面弹提示）
UIViewController * _Nullable YXTopViewController(void);
/// 轻提示：屏幕下方显示约 2 秒后自动消失
void YXShowToast(UIViewController * _Nullable vc, NSString * _Nullable text);