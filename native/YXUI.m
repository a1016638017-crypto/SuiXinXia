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

#pragma mark - 全局轻提示（独立浮层 Window，不随页面/列表滚动）

@interface YXToastOverlayWindow : UIWindow
@end
@implementation YXToastOverlayWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event { return nil; }
@end

static YXToastOverlayWindow *sYXToastWindow = nil;
static UIView *sYXToastBox = nil;
static NSLayoutConstraint *sYXToastBottomConstraint = nil;
static NSInteger sYXToastToken = 0;
static CGFloat sYXToastKeyboardOverlap = 0;
static BOOL sYXToastKeyboardObserved = NO;

static CGFloat YXToastBaseBottomOffset(UIView *host) {
    if (sYXToastKeyboardOverlap > 0) return sYXToastKeyboardOverlap + 12.0;
    return host.safeAreaInsets.bottom + 84.0;
}

static void YXToastObserveKeyboardIfNeeded(void) {
    if (sYXToastKeyboardObserved) return;
    sYXToastKeyboardObserved = YES;
    void (^handler)(NSNotification *) = ^(NSNotification *note) {
        if ([note.name isEqualToString:UIKeyboardWillHideNotification]) {
            sYXToastKeyboardOverlap = 0;
        } else {
            CGRect end = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
            CGFloat height = sYXToastWindow ? sYXToastWindow.bounds.size.height : UIScreen.mainScreen.bounds.size.height;
            sYXToastKeyboardOverlap = (CGRectIsNull(end) || CGRectIsEmpty(end)) ? 0 : MAX(0, height - CGRectGetMinY(end));
        }
        if (sYXToastBox && sYXToastBottomConstraint) {
            UIView *host = sYXToastBox.superview;
            if (host) {
                sYXToastBottomConstraint.constant = -YXToastBaseBottomOffset(host);
                [UIView animateWithDuration:0.2 animations:^{ [host layoutIfNeeded]; }];
            }
        }
    };
    [[NSNotificationCenter defaultCenter] addObserverForName:UIKeyboardWillChangeFrameNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:handler];
    [[NSNotificationCenter defaultCenter] addObserverForName:UIKeyboardWillHideNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:handler];
}

static UIWindowScene *YXToastActiveWindowScene(void) {
    UIWindowScene *fallback = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)scene;
        if (ws.activationState == UISceneActivationStateForegroundActive) return ws;
        if (!fallback && ws.activationState != UISceneActivationStateUnattached) fallback = ws;
    }
    return fallback;
}

static YXToastOverlayWindow *YXToastCreateOverlayWindow(void) {
    YXToastObserveKeyboardIfNeeded();
    UIWindowScene *scene = YXToastActiveWindowScene();
    if (sYXToastWindow) {
        if (!scene || sYXToastWindow.windowScene == scene) return sYXToastWindow;
        sYXToastWindow.hidden = YES;
        [sYXToastWindow resignKeyWindow];
        sYXToastWindow = nil;
    }
    YXToastOverlayWindow *window = nil;
    if (scene) {
        window = [[YXToastOverlayWindow alloc] initWithWindowScene:scene];
        CGRect bounds = scene.coordinateSpace.bounds;
        if (CGRectIsEmpty(bounds)) {
            for (UIWindow *w in scene.windows) {
                if (!CGRectIsEmpty(w.bounds)) { bounds = w.bounds; break; }
            }
        }
        window.frame = CGRectIsEmpty(bounds) ? UIScreen.mainScreen.bounds : bounds;
    } else {
        window = [[YXToastOverlayWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    }
    window.windowLevel = UIWindowLevelAlert + 1.0;
    window.backgroundColor = [UIColor clearColor];
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = [UIColor clearColor];
    root.view.userInteractionEnabled = NO;
    window.rootViewController = root;
    window.hidden = NO;   // 不调用 makeKeyAndVisible，不抢键盘/不打断输入
    sYXToastWindow = window;
    return window;
}

static void YXShowToastNow(NSString *text) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ YXShowToastNow(text); });
        return;
    }
    if (text.length == 0) return;

    YXToastOverlayWindow *overlay = YXToastCreateOverlayWindow();
    UIWindowScene *scene = YXToastActiveWindowScene();
    if (scene) {
        CGRect bounds = scene.coordinateSpace.bounds;
        if (!CGRectIsEmpty(bounds)) overlay.frame = bounds;
    } else {
        overlay.frame = UIScreen.mainScreen.bounds;
    }
    overlay.hidden = NO;
    UIView *rootView = overlay.rootViewController.view;
    if (!rootView) return;

    NSInteger token = ++sYXToastToken;
    if (sYXToastBox) {
        [sYXToastBox.layer removeAllAnimations];
        [sYXToastBox removeFromSuperview];
        sYXToastBox = nil;
    }

    UIView *box = [UIView new];
    box.translatesAutoresizingMaskIntoConstraints = NO;
    box.tag = 987654;
    box.backgroundColor = [UIColor colorWithWhite:0.07 alpha:0.94];
    box.layer.cornerRadius = 18;
    box.layer.cornerCurve = kCACornerCurveContinuous;
    box.layer.shadowColor = [UIColor blackColor].CGColor;
    box.layer.shadowOpacity = 0.18;
    box.layer.shadowRadius = 14;
    box.layer.shadowOffset = CGSizeMake(0, 5);
    box.userInteractionEnabled = NO;
    box.alpha = 0;
    box.transform = CGAffineTransformMakeScale(0.96, 0.96);
    [rootView addSubview:box];

    UILabel *label = [UILabel new];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = text;
    label.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    label.textColor = [UIColor whiteColor];
    label.textAlignment = NSTextAlignmentCenter;
    label.numberOfLines = 0;
    label.lineBreakMode = NSLineBreakByCharWrapping;
    label.accessibilityLabel = text;
    [box addSubview:label];

    [rootView layoutIfNeeded];
    CGFloat width = overlay.bounds.size.width;
    if (width <= 0) width = UIScreen.mainScreen.bounds.size.width;
    CGFloat maxWidth = MIN(340.0, MAX(120.0, width - 40.0));
    label.preferredMaxLayoutWidth = maxWidth - 32.0;
    CGFloat bottomOffset = -YXToastBaseBottomOffset(rootView);
    NSLayoutConstraint *bottomConstraint = [box.bottomAnchor constraintEqualToAnchor:rootView.bottomAnchor constant:bottomOffset];

    [NSLayoutConstraint activateConstraints:@[
        [box.centerXAnchor constraintEqualToAnchor:rootView.centerXAnchor],
        bottomConstraint,
        [box.widthAnchor constraintLessThanOrEqualToConstant:maxWidth],
        [label.topAnchor constraintEqualToAnchor:box.topAnchor constant:12],
        [label.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-12],
        [label.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:16],
        [label.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-16],
    ]];
    [rootView layoutIfNeeded];
    sYXToastBox = box;
    sYXToastBottomConstraint = bottomConstraint;

    [UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        box.alpha = 1;
        box.transform = CGAffineTransformIdentity;
    } completion:nil];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, text);

    NSTimeInterval duration = text.length > 36 ? 3.2 : 2.2;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(duration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (token != sYXToastToken || box != sYXToastBox) return;
        [UIView animateWithDuration:0.26 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
            box.alpha = 0;
            box.transform = CGAffineTransformMakeScale(0.98, 0.98);
        } completion:^(BOOL finished) {
            if (token == sYXToastToken && box == sYXToastBox) {
                [box removeFromSuperview];
                sYXToastBox = nil;
                sYXToastBottomConstraint = nil;
            }
        }];
    });
}

void YXShowToast(UIViewController * _Nullable vc, NSString * _Nullable text) {
    // 忽略 vc：永远显示在全局浮层 Window 上，避免挂在 tableView / scrollView 内跟着滚动
    if (text.length == 0) return;
    YXShowToastNow(text);
}
