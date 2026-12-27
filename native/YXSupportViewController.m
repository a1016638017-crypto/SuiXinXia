//
//  YXSupportViewController.m
//  随心下 —— 赞赏弹窗：展示赞赏码 + 「保存到相册」按钮
//

#import "YXSupportViewController.h"
#import "YXPhotoSaver.h"
#import "YXUI.h"

@implementation YXSupportViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.modalPresentationStyle = UIModalPresentationPageSheet;

    UILabel *title = [UILabel new];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = @"感谢赞赏";
    title.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold];
    title.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:title];

    UIImageView *qr = [[UIImageView alloc] init];
    qr.translatesAutoresizingMaskIntoConstraints = NO;
    NSString *imgPath = [[NSBundle mainBundle] pathForResource:@"reward_qr" ofType:@"jpg"];
    qr.image = imgPath.length ? [UIImage imageWithContentsOfFile:imgPath] : [UIImage systemImageNamed:@"qrcode"];
    qr.contentMode = UIViewContentModeScaleAspectFit;
    qr.layer.cornerRadius = 18;
    qr.layer.cornerCurve = kCACornerCurveContinuous;
    qr.clipsToBounds = YES;
    qr.backgroundColor = [UIColor secondarySystemBackgroundColor];
    [self.view addSubview:qr];

    UILabel *caption = [UILabel new];
    caption.translatesAutoresizingMaskIntoConstraints = NO;
    caption.text = @"心绪漫无尽. 的赞赏码";
    caption.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    caption.textAlignment = NSTextAlignmentCenter;
    caption.textColor = [UIColor labelColor];
    [self.view addSubview:caption];

    UILabel *tip = [UILabel new];
    tip.translatesAutoresizingMaskIntoConstraints = NO;
    tip.text = @"长按识别二维码赞赏，感谢你的支持";
    tip.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    tip.textAlignment = NSTextAlignmentCenter;
    tip.textColor = [UIColor secondaryLabelColor];
    [self.view addSubview:tip];

    UIButton *saveButton = [UIButton buttonWithType:UIButtonTypeSystem];
    saveButton.translatesAutoresizingMaskIntoConstraints = NO;
    [saveButton setTitle:@"保存赞赏码到相册" forState:UIControlStateNormal];
    [saveButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    saveButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    saveButton.backgroundColor = YXAccentColor();
    saveButton.layer.cornerRadius = 13;
    saveButton.layer.cornerCurve = kCACornerCurveContinuous;
    [saveButton addTarget:self action:@selector(onSaveTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:saveButton];

    UIButton *closeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    closeButton.translatesAutoresizingMaskIntoConstraints = NO;
    [closeButton setTitle:@"关闭" forState:UIControlStateNormal];
    [closeButton setTitleColor:[UIColor secondaryLabelColor] forState:UIControlStateNormal];
    closeButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    [closeButton addTarget:self action:@selector(onCloseTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:closeButton];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [title.topAnchor constraintEqualToAnchor:safe.topAnchor constant:24],
        [title.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],

        [qr.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:18],
        [qr.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [qr.widthAnchor constraintEqualToAnchor:self.view.widthAnchor multiplier:0.66],
        [qr.widthAnchor constraintLessThanOrEqualToConstant:300],
        [qr.heightAnchor constraintEqualToAnchor:qr.widthAnchor],

        [caption.topAnchor constraintEqualToAnchor:qr.bottomAnchor constant:16],
        [caption.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:24],
        [caption.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-24],

        [tip.topAnchor constraintEqualToAnchor:caption.bottomAnchor constant:6],
        [tip.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:24],
        [tip.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-24],

        [saveButton.topAnchor constraintEqualToAnchor:tip.bottomAnchor constant:20],
        [saveButton.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:24],
        [saveButton.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-24],
        [saveButton.heightAnchor constraintEqualToConstant:48],

        [closeButton.topAnchor constraintEqualToAnchor:saveButton.bottomAnchor constant:4],
        [closeButton.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [closeButton.heightAnchor constraintEqualToConstant:44],
        [closeButton.bottomAnchor constraintLessThanOrEqualToAnchor:safe.bottomAnchor constant:-8],
    ]];
}

- (void)onCloseTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)onSaveTapped {
    NSString *imgPath = [[NSBundle mainBundle] pathForResource:@"reward_qr" ofType:@"jpg"];
    if (imgPath.length == 0) {
        YXShowAlert(self, @"保存失败", @"赞赏码图片不在安装包内");
        return;
    }
    __weak typeof(self) weakSelf = self;
    YXPhotoSaveImage(imgPath, ^(BOOL saved, BOOL denied, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (saved) {
            YXShowToast(strongSelf, @"已保存到相册：赞赏码");
            return;
        }
        if (denied) {
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"没有相册权限"
                                                                           message:@"要保存赞赏码到相册，请在系统设置里允许「随心下」添加照片。"
                                                                    preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
            [alert addAction:[UIAlertAction actionWithTitle:@"去设置" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                NSURL *url = [NSURL URLWithString:UIApplicationOpenSettingsURLString];
                if (url) [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
            }]];
            [strongSelf presentViewController:alert animated:YES completion:nil];
            return;
        }
        YXShowAlert(strongSelf, @"保存失败", error.localizedDescription.length ? error.localizedDescription : @"赞赏码写入相册失败，请重试");
    });
}

@end
