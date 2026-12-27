//
//  YXMusicViewController.h
//  随心下 —— 音乐搜索页：搜歌名 / 歌手或粘贴分享链接，多音源聚合结果，点播 + 下载
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface YXMusicViewController : UIViewController
/// 预加载歌曲列表（从解析页识别到音乐分享链接后进入）
- (instancetype)initWithSongs:(NSArray<NSDictionary *> *)songs title:(NSString *)title autoPlay:(BOOL)autoPlay;
@end

NS_ASSUME_NONNULL_END
