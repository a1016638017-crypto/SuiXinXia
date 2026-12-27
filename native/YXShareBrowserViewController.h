//
//  YXShareBrowserViewController.h
//  随心下 —— 网盘分享内容浏览：目录导航、搜索、多选批量下载、单文件下载/ 在线播放 / 复制直链
//

#import <UIKit/UIKit.h>
#import "YXModels.h"
#import "YXDrives.h"

NS_ASSUME_NONNULL_BEGIN

@interface YXShareBrowserViewController : UIViewController

- (instancetype)initWithSession:(YXShareSession *)session resolver:(id<YXShareResolver>)resolver;

@end

NS_ASSUME_NONNULL_END