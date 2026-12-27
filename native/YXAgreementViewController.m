//
//  YXAgreementViewController.m
//  随心下 —— 首次启动用户协议与免责声明
//

#import "YXAgreementViewController.h"
#import "YXLicensesViewController.h"
#import "YXUI.h"

static NSString *const kYXAgreementAcceptedKey = @"userAgreementAcceptedVersion";
static const NSInteger kYXAgreementCurrentVersion = 1;

@interface YXAgreementViewController : UIViewController
@property (nonatomic, copy) void (^onAccepted)(void);
@end

@implementation YXAgreementViewController

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // 从「开源许可与署名」返回后重新隐藏导航栏，保持协议页原布局
    self.navigationController.navigationBarHidden = YES;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    UILabel *title = [UILabel new];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = @"用户协议与免责声明";
    title.font = [UIFont systemFontOfSize:26 weight:UIFontWeightHeavy];
    title.textColor = [UIColor labelColor];
    [self.view addSubview:title];

    UILabel *sub = [UILabel new];
    sub.translatesAutoresizingMaskIntoConstraints = NO;
    sub.text = @"首次使用请阅读并同意以下条款";
    sub.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    sub.textColor = [UIColor secondaryLabelColor];
    [self.view addSubview:sub];

    UITextView *textView = [UITextView new];
    textView.translatesAutoresizingMaskIntoConstraints = NO;
    textView.editable = NO;
    textView.selectable = YES;
    textView.alwaysBounceVertical = YES;
    textView.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    textView.layer.cornerRadius = 16;
    textView.layer.cornerCurve = kCACornerCurveContinuous;
    textView.textContainerInset = UIEdgeInsetsMake(16, 14, 16, 14);
    textView.attributedText = [self buildAgreementText];
    [self.view addSubview:textView];

    UIButton *licensesButton = [UIButton buttonWithType:UIButtonTypeSystem];
    licensesButton.translatesAutoresizingMaskIntoConstraints = NO;
    [licensesButton setTitle:@"查看开源许可与署名" forState:UIControlStateNormal];
    licensesButton.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    [licensesButton addTarget:self action:@selector(onShowLicenses) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:licensesButton];

    UIButton *agreeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    agreeButton.translatesAutoresizingMaskIntoConstraints = NO;
    [agreeButton setTitle:@"同意并继续" forState:UIControlStateNormal];
    [agreeButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    agreeButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    agreeButton.backgroundColor = YXAccentColor();
    agreeButton.layer.cornerRadius = 12;
    agreeButton.layer.cornerCurve = kCACornerCurveContinuous;
    [agreeButton addTarget:self action:@selector(onAgree) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:agreeButton];

    UIButton *declineButton = [UIButton buttonWithType:UIButtonTypeSystem];
    declineButton.translatesAutoresizingMaskIntoConstraints = NO;
    [declineButton setTitle:@"不同意" forState:UIControlStateNormal];
    [declineButton setTitleColor:[UIColor secondaryLabelColor] forState:UIControlStateNormal];
    declineButton.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    [declineButton addTarget:self action:@selector(onDecline) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:declineButton];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [title.topAnchor constraintEqualToAnchor:safe.topAnchor constant:18],
        [title.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [title.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],

        [sub.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:4],
        [sub.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
        [sub.trailingAnchor constraintEqualToAnchor:title.trailingAnchor],

        [textView.topAnchor constraintEqualToAnchor:sub.bottomAnchor constant:14],
        [textView.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [textView.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [textView.bottomAnchor constraintEqualToAnchor:licensesButton.topAnchor constant:-8],

        [licensesButton.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [licensesButton.bottomAnchor constraintEqualToAnchor:agreeButton.topAnchor constant:-8],
        [licensesButton.heightAnchor constraintEqualToConstant:24],

        [agreeButton.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [agreeButton.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [agreeButton.bottomAnchor constraintEqualToAnchor:declineButton.topAnchor constant:-6],
        [agreeButton.heightAnchor constraintEqualToConstant:48],

        [declineButton.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [declineButton.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-8],
        [declineButton.heightAnchor constraintEqualToConstant:32],
        [declineButton.widthAnchor constraintGreaterThanOrEqualToConstant:90],
    ]];
}

- (NSAttributedString *)buildAgreementText {
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
    ps.lineSpacing = 4;
    ps.paragraphSpacing = 10;
    NSMutableAttributedString *out = [[NSMutableAttributedString alloc] init];

    void (^addHeading)(NSString *) = ^(NSString *h) {
        [out appendAttributedString:[[NSAttributedString alloc] initWithString:[h stringByAppendingString:@"\n"] attributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold],
            NSForegroundColorAttributeName: [UIColor labelColor],
            NSParagraphStyleAttributeName: ps,
        }]];
    };
    void (^addBody)(NSString *) = ^(NSString *b) {
        [out appendAttributedString:[[NSAttributedString alloc] initWithString:[b stringByAppendingString:@"\n"] attributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:14 weight:UIFontWeightRegular],
            NSForegroundColorAttributeName: [UIColor secondaryLabelColor],
            NSParagraphStyleAttributeName: ps,
        }]];
    };

    addHeading(@"一、仅供学习交流，下载内容请 24 小时内删除");
    addBody(@"本应用是一款技术学习与研究工具，仅供个人学习、探讨与交流使用，不用于任何商业目的。通过本应用获取、下载、缓存或保存的任何音视频、图片、文档及其他内容，请务必在下载后 24 小时内自行彻底删除；如权利人提出要求，请立即删除并停止使用。请勿将下载内容用于商业用途、公开传播、二次分发或任何侵犯他人合法权益的用途。");

    addHeading(@"二、合法使用与平台规则");
    addBody(@"请在使用本应用时遵守所在地区法律法规及各平台用户协议，仅对你有权访问、下载或已获得合法授权的内容进行操作。本应用不提供任何付费内容破解、绕过权限或规避技术保护措施的功能；会员或受权限限制的内容需你本人拥有合法账号与相应权限。你应自行承担使用本应用产生的全部责任。");

    addHeading(@"三、开源许可与第三方声明");
    addBody(@"本应用基于开源项目「云析 YunX」修改并以 GNU AGPL-3.0-or-later 许可发布，完整对应源码随安装包提供，也可向开发者索取；再分发或修改后提供网络服务时须继续遵守 AGPL-3.0 并保留许可与署名。其他开源项目、公益素材与平台接口的版权归属见「开源许可与署名」页面。");

    addHeading(@"四、无担保与免责");
    addBody(@"本应用按“现状”提供，不对可用性、准确性、完整性或适用性作任何明示或默示保证；因使用或无法使用本应用造成的任何直接或间接损失，开发者不承担责任。本应用与各视频、网盘、音乐平台及公益机构无隶属或合作关系，所有商标与内容版权归其权利人所有。如你认为本应用内容侵犯了你的合法权益，请联系开发者处理。");

    addHeading(@"五、协议的接受");
    addBody(@"点击「同意并继续」即表示你已阅读、理解并同意以上全部条款；如不同意，请勿使用本应用并关闭 App。");
    return out;
}

- (void)onShowLicenses {
    UINavigationController *nav = self.navigationController;
    if (nav) {
        // 压入当前导航栈并显示系统导航栏，这样顶部自带「返回」按钮，不会卡在许可页
        self.navigationItem.backButtonTitle = @"返回";
        nav.navigationBarHidden = NO;
        [nav pushViewController:[YXLicensesViewController new] animated:YES];
        return;
    }
    // 兜底：没有导航栈时包一层导航控制器，并补一个关闭按钮
    YXLicensesViewController *licenses = [YXLicensesViewController new];
    licenses.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"返回"
                                                                                 style:UIBarButtonItemStylePlain
                                                                                target:self
                                                                                action:@selector(onCloseLicenses)];
    UINavigationController *newNav = [[UINavigationController alloc] initWithRootViewController:licenses];
    newNav.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:newNav animated:YES completion:nil];
}

- (void)onCloseLicenses {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)onAgree {
    [[NSUserDefaults standardUserDefaults] setInteger:kYXAgreementCurrentVersion forKey:kYXAgreementAcceptedKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    void (^done)(void) = self.onAccepted;
    UIViewController *presenting = self.presentingViewController;
    if (presenting) {
        [presenting dismissViewControllerAnimated:YES completion:^{
            if (done) done();
        }];
    } else if (self.navigationController.presentingViewController) {
        [self.navigationController.presentingViewController dismissViewControllerAnimated:YES completion:^{
            if (done) done();
        }];
    } else {
        [self dismissViewControllerAnimated:YES completion:^{
            if (done) done();
        }];
    }
}

- (void)onDecline {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"需要同意才能使用"
                                                                   message:@"请阅读并同意《用户协议与免责声明》后再使用本应用；如不同意，请关闭 App。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"返回查看" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

void YXPresentFirstLaunchAgreementIfNeeded(UIViewController *host, void (^onAccepted)(void)) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults integerForKey:kYXAgreementAcceptedKey] >= kYXAgreementCurrentVersion) {
        if (onAccepted) onAccepted();
        return;
    }
    if (host == nil || host.presentedViewController != nil) return;
    YXAgreementViewController *vc = [YXAgreementViewController new];
    vc.onAccepted = onAccepted;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.navigationBarHidden = YES;
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    nav.modalTransitionStyle = UIModalTransitionStyleCoverVertical;
    [host presentViewController:nav animated:YES completion:nil];
}
