//
//  YXVideoResultViewController.h
//  随心下 —— 视频 / 图集解析结果页：封面、作者、正文、视频列表（清晰度 / 大小）、图集网格，单项或全部下载（点击即按默认线程下载）
//

#import <UIKit/UIKit.h>
#import "YXModels.h"

NS_ASSUME_NONNULL_BEGIN

@interface YXVideoResultViewController : UIViewController

- (instancetype)initWithResult:(YXVideoResult *)result;

@end

NS_ASSUME_NONNULL_END