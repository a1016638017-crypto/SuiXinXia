//
//  YXUI.m
//  随心下 —— 通用界面小工具
//

#import "YXUI.h"

UIColor *YXAccentColor(void) {
    // Apple 风格：使用系统蓝作为全应用统一强调色，克制、清晰
    return [UIColor systemBlueColor];
}

NSString *YXFormatBytes(long long bytes) {
    if (bytes <= 0) return @"未知大小";
    return [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile];
}

NSString *YXFormatSpeed(double bytesPerSecond) {
    if (bytesPerSecond <= 0) return @"—";
    return [NSString stringWithFormat:@"%@/s", [NSByteCountFormatter stringFromByteCount:(long long)bytesPerSecond countStyle:NSByteCountFormatterCountStyleFile]];
}

NSString *YXStringify(id value, NSString *fallback) {
    if ([value isKindOfClass:[NSString class]] && [(NSString *)value length] > 0) return (NSString *)value;
    if ([value isKindOfClass:[NSNumber class]]) return [(NSNumber *)value stringValue];
    return fallback ?: @"";
}

void YXShowAlert(UIViewController *vc, NSString *title, NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [vc presentViewController:alert animated:YES completion:nil];
}

void YXShowThreadPicker(UIViewController *vc, NSString *title, NSString *subtitle, void (^selected)(NSInteger threads)) {
    NSInteger saved = [[NSUserDefaults standardUserDefaults] integerForKey:@"defaultThreads"];
    NSInteger defaultThreads = saved > 0 ? saved : 8;

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:title
                                                                   message:subtitle
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray<NSNumber *> *options = @[@1, @4, @8, @16, @32];
    for (NSNumber *number in options) {
        NSInteger threads = number.integerValue;
        NSString *label = [NSString stringWithFormat:@"%ld 线程%@", (long)threads, threads == defaultThreads ? @"（默认）" : @""];
        UIAlertAction *action = [UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            if (selected) selected(threads);
        }];
        if (threads == defaultThreads) action.accessibilityTraits = UIAccessibilityTraitSelected;
        [sheet addAction:action];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    // iPad 上 actionSheet 需要锚点
    sheet.popoverPresentationController.sourceView = vc.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(vc.view.bounds), CGRectGetMidY(vc.view.bounds), 1, 1);
    [vc presentViewController:sheet animated:YES completion:nil];
}
void YXShowBusy(UIViewController *vc, BOOL busy, NSString *message) {
    if (!vc || !vc.isViewLoaded) return;
    UIView *existing = [vc.view viewWithTag:0x93177];
    if (!busy) {
        [existing removeFromSuperview];
        return;
    }
    if (existing) return;
    UIView *overlay = [UIView new];
    overlay.tag = 0x93177;
    overlay.translatesAutoresizingMaskIntoConstraints = NO;
    overlay.backgroundColor = [UIColor colorWithWhite:0 alpha:0.24];
    [vc.view addSubview:overlay];
    [NSLayoutConstraint activateConstraints:@[
        [overlay.topAnchor constraintEqualToAnchor:vc.view.topAnchor],
        [overlay.leadingAnchor constraintEqualToAnchor:vc.view.leadingAnchor],
        [overlay.trailingAnchor constraintEqualToAnchor:vc.view.trailingAnchor],
        [overlay.bottomAnchor constraintEqualToAnchor:vc.view.bottomAnchor],
    ]];
    UIView *box = [UIView new];
    box.translatesAutoresizingMaskIntoConstraints = NO;
    box.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    box.layer.cornerRadius = 18;
    box.layer.cornerCurve = kCACornerCurveContinuous;
    box.layer.shadowColor = [UIColor blackColor].CGColor;
    box.layer.shadowOpacity = 0.12;
    box.layer.shadowRadius = 18;
    box.layer.shadowOffset = CGSizeMake(0, 8);
    [overlay addSubview:box];
    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    spinner.translatesAutoresizingMaskIntoConstraints = NO;
    [spinner startAnimating];
    [box addSubview:spinner];
    UILabel *label = [UILabel new];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = message ?: @"";
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    [box addSubview:label];
    [NSLayoutConstraint activateConstraints:@[
        [box.centerXAnchor constraintEqualToAnchor:overlay.centerXAnchor],
        [box.centerYAnchor constraintEqualToAnchor:overlay.centerYAnchor],
        [box.widthAnchor constraintGreaterThanOrEqualToConstant:180],
        [spinner.topAnchor constraintEqualToAnchor:box.topAnchor constant:18],
        [spinner.centerXAnchor constraintEqualToAnchor:box.centerXAnchor],
        [label.topAnchor constraintEqualToAnchor:spinner.bottomAnchor constant:10],
        [label.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:16],
        [label.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-16],
        [label.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-16],
    ]];
}

UIViewController * _Nullable YXTopViewController(void) {
    id<UIApplicationDelegate> delegate = [UIApplication sharedApplication].delegate;
    UIWindow *window = nil;
    if ([delegate respondsToSelector:@selector(window)]) window = delegate.window;
    if (!window) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            if (scene.activationState != UISceneActivationStateForegroundActive && !window) {
                window = ((UIWindowScene *)scene).windows.firstObject;
            }
            for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                if (w.isKeyWindow) { window = w; break; }
            }
            if (window.isKeyWindow) break;
        }
    }
    UIViewController *top = window.rootViewController;
    while (top) {
        if (top.presentedViewController && !top.presentedViewController.isBeingDismissed) {
            top = top.presentedViewController;
        } else if ([top isKindOfClass:[UITabBarController class]] && ((UITabBarController *)top).selectedViewController) {
            top = ((UITabBarController *)top).selectedViewController;
        } else if ([top isKindOfClass:[UINavigationController class]] && ((UINavigationController *)top).visibleViewController) {
            top = ((UINavigationController *)top).visibleViewController;
        } else {
            break;
        }
    }
    return top;
}

void YXShowToast(UIViewController * _Nullable vc, NSString * _Nullable text) {
    if (!vc || text.length == 0) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *base = vc.view;
        if (!base) return;
        UIView *host = base.window ?: base;
        // 同一时间只显示一条 toast，避免叠在一起
        for (UIView *old in [host.subviews copy]) {
            if (old.tag == 987654) [old removeFromSuperview];
        }
        UIView *box = [UIView new];
        box.translatesAutoresizingMaskIntoConstraints = NO;
        box.tag = 987654;
        box.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.92];
        box.layer.cornerRadius = 20;
        box.layer.cornerCurve = kCACornerCurveContinuous;
        box.layer.shadowColor = [UIColor blackColor].CGColor;
        box.layer.shadowOpacity = 0.16;
        box.layer.shadowRadius = 16;
        box.layer.shadowOffset = CGSizeMake(0, 6);
        box.alpha = 0;
        box.userInteractionEnabled = NO;
        [host addSubview:box];

        UILabel *toast = [UILabel new];
        toast.translatesAutoresizingMaskIntoConstraints = NO;
        toast.text = text;
        toast.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        toast.textColor = [UIColor whiteColor];
        toast.textAlignment = NSTextAlignmentCenter;
        toast.numberOfLines = 0;
        toast.lineBreakMode = NSLineBreakByCharWrapping;
        [box addSubview:toast];

        CGFloat maxWidth = MIN(320.0, MAX(160.0, host.bounds.size.width - 48.0));
        toast.preferredMaxLayoutWidth = maxWidth - 32.0;
        [NSLayoutConstraint activateConstraints:@[
            [box.centerXAnchor constraintEqualToAnchor:host.centerXAnchor],
            [box.bottomAnchor constraintEqualToAnchor:base.safeAreaLayoutGuide.bottomAnchor constant:-96],
            [box.widthAnchor constraintLessThanOrEqualToConstant:maxWidth],
            [toast.topAnchor constraintEqualToAnchor:box.topAnchor constant:11],
            [toast.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-11],
            [toast.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:16],
            [toast.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-16],
        ]];
        [host layoutIfNeeded];
        [UIView animateWithDuration:0.22 animations:^{ box.alpha = 1; }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [UIView animateWithDuration:0.3 animations:^{ box.alpha = 0; } completion:^(BOOL finished) { [box removeFromSuperview]; }];
        });
    });
}
