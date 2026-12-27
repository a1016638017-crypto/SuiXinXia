//
//  YXShareBrowserViewController.h
//  随心下 —— 网盘分享文件浏览器：目录导航、缓存与防串页、搜索、多选与文件夹递归下载、在线播放 / 复制直链
//

#import <UIKit/UIKit.h>
#import "YXModels.h"
#import "YXDrives.h"

NS_ASSUME_NONNULL_BEGIN

@interface YXShareBrowserViewController : UIViewController

- (instancetype)initWithSession:(YXShareSession *)session resolver:(id<YXShareResolver>)resolver;

@end

NS_ASSUME_NONNULL_END