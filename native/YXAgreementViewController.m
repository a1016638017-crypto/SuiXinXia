//
//  YXAgreementViewController.m
//  随心下 —— 首次启动用户协议、隐私政策与免责声明
//

#import "YXAgreementViewController.h"
#import "YXLicensesViewController.h"
#import "YXPrivacyViewController.h"
#import "YXUI.h"

static NSString *const kYXAgreementAcceptedKey = @"userAgreementAcceptedVersion";
// v2：新增独立《隐私政策》并调整商标/非官方声明，需重新确认一次
static const NSInteger kYXAgreementCurrentVersion = 2;

@interface YXAgreementViewController : UIViewController
@property (nonatomic, copy) void (^onAccepted)(void);
@property (nonatomic, assign) BOOL hasAgreed;
@property (nonatomic, strong) UIButton *agreeCheckButton;
@property (nonatomic, strong) UIButton *agreeButton;
@end

@implementation YXAgreementViewController

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // 从「隐私政策 / 开源许可与署名」返回后重新隐藏导航栏，保持协议页原布局
    self.navigationController.navigationBarHidden = YES;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    UILabel *title = [UILabel new];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = @"用户协议与隐私政策";
    title.font = [UIFont systemFontOfSize:27 weight:UIFontWeightBold];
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

    UIButton *privacyButton = [UIButton buttonWithType:UIButtonTypeSystem];
    privacyButton.translatesAutoresizingMaskIntoConstraints = NO;
    [privacyButton setTitle:@"查看《隐私政策》" forState:UIControlStateNormal];
    privacyButton.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    [privacyButton addTarget:self action:@selector(onShowPrivacy) forControlEvents:UIControlEventTouchUpInside];

    UIButton *licensesButton = [UIButton buttonWithType:UIButtonTypeSystem];
    licensesButton.translatesAutoresizingMaskIntoConstraints = NO;
    [licensesButton setTitle:@"开源许可与署名" forState:UIControlStateNormal];
    licensesButton.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    [licensesButton addTarget:self action:@selector(onShowLicenses) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *linksRow = [[UIStackView alloc] initWithArrangedSubviews:@[privacyButton, licensesButton]];
    linksRow.translatesAutoresizingMaskIntoConstraints = NO;
    linksRow.axis = UILayoutConstraintAxisHorizontal;
    linksRow.alignment = UIStackViewAlignmentCenter;
    linksRow.distribution = UIStackViewDistributionFillEqually;
    linksRow.spacing = 8;
    [self.view addSubview:linksRow];

    self.agreeCheckButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.agreeCheckButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.agreeCheckButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    self.agreeCheckButton.titleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightRegular];
    self.agreeCheckButton.titleLabel.numberOfLines = 2;
    self.agreeCheckButton.titleLabel.textAlignment = NSTextAlignmentLeft;
    [self.agreeCheckButton setTitle:@"我已阅读并同意《用户协议与免责声明》和《隐私政策》" forState:UIControlStateNormal];
    [self.agreeCheckButton setTitleColor:[UIColor secondaryLabelColor] forState:UIControlStateNormal];
    self.agreeCheckButton.contentEdgeInsets = UIEdgeInsetsMake(0, 4, 0, 4);
    self.agreeCheckButton.titleEdgeInsets = UIEdgeInsetsMake(0, 8, 0, -8);
    self.agreeCheckButton.imageEdgeInsets = UIEdgeInsetsMake(0, 0, 0, 0);
    self.agreeCheckButton.tintColor = YXAccentColor();
    [self.agreeCheckButton addTarget:self action:@selector(onToggleAgree) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.agreeCheckButton];
    [self updateAgreeState];

    self.agreeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.agreeButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.agreeButton setTitle:@"同意并继续" forState:UIControlStateNormal];
    [self.agreeButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.agreeButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    self.agreeButton.backgroundColor = YXAccentColor();
    self.agreeButton.layer.cornerRadius = 12;
    self.agreeButton.layer.cornerCurve = kCACornerCurveContinuous;
    [self.agreeButton addTarget:self action:@selector(onAgree) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.agreeButton];

    UIButton *declineButton = [UIButton buttonWithType:UIButtonTypeSystem];
    declineButton.translatesAutoresizingMaskIntoConstraints = NO;
    [declineButton setTitle:@"不同意" forState:UIControlStateNormal];
    [declineButton setTitleColor:[UIColor secondaryLabelColor] forState:UIControlStateNormal];
    declineButton.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    [declineButton addTarget:self action:@selector(onDecline) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:declineButton];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [title.topAnchor constraintEqualToAnchor:safe.topAnchor constant:16],
        [title.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [title.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],

        [sub.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:4],
        [sub.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
        [sub.trailingAnchor constraintEqualToAnchor:title.trailingAnchor],

        [textView.topAnchor constraintEqualToAnchor:sub.bottomAnchor constant:12],
        [textView.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [textView.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [textView.bottomAnchor constraintEqualToAnchor:linksRow.topAnchor constant:-8],

        [linksRow.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [linksRow.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [linksRow.heightAnchor constraintEqualToConstant:24],
        [linksRow.bottomAnchor constraintEqualToAnchor:self.agreeCheckButton.topAnchor constant:-6],

        [self.agreeCheckButton.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:18],
        [self.agreeCheckButton.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-18],
        [self.agreeCheckButton.heightAnchor constraintGreaterThanOrEqualToConstant:38],
        [self.agreeCheckButton.bottomAnchor constraintEqualToAnchor:self.agreeButton.topAnchor constant:-8],

        [self.agreeButton.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [self.agreeButton.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [self.agreeButton.bottomAnchor constraintEqualToAnchor:declineButton.topAnchor constant:-2],
        [self.agreeButton.heightAnchor constraintEqualToConstant:48],

        [declineButton.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [declineButton.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-6],
        [declineButton.heightAnchor constraintEqualToConstant:32],
        [declineButton.widthAnchor constraintGreaterThanOrEqualToConstant:90],
    ]];
}

- (void)updateAgreeState {
    UIImage *img = nil;
    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightMedium];
        img = [UIImage systemImageNamed:(self.hasAgreed ? @"checkmark.square.fill" : @"square") withConfiguration:cfg];
    }
    [self.agreeCheckButton setImage:img forState:UIControlStateNormal];
    self.agreeButton.enabled = self.hasAgreed;
    self.agreeButton.alpha = self.hasAgreed ? 1.0 : 0.45;
}

- (void)onToggleAgree {
    self.hasAgreed = !self.hasAgreed;
    [self updateAgreeState];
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

    addHeading(@"三、隐私与个人信息保护");
    addBody(@"我们重视你的隐私：平台登录 Cookie 仅保存在本机钥匙串；下载记录、设置与缓存仅保存在本机；相册权限仅用于保存你主动下载的内容及赞赏码，不读取相册；开发者不设自有服务器收集你的个人信息。第三方平台、GitHub 公告/更新、公益寻亲接口及飞书反馈问卷的处理规则、你的查阅/删除/撤回同意权利和未成年人保护说明，详见《隐私政策》。");

    addHeading(@"四、开源许可与第三方声明");
    addBody(@"本应用基于开源项目「云析 YunX」修改并以 GNU AGPL-3.0-or-later 许可发布，完整对应源码随安装包提供，也可向开发者索取；再分发或修改后提供网络服务时须继续遵守 AGPL-3.0 并保留许可与署名。其他开源项目、公益素材与平台接口的版权归属见「开源许可与署名」页面。");

    addHeading(@"五、无担保、商标与免责");
    addBody(@"本应用按“现状”提供，不对可用性、准确性、完整性或适用性作任何明示或默示保证；因使用或无法使用本应用造成的任何直接或间接损失，开发者不承担责任。本应用与各视频、网盘、音乐平台及公益机构无隶属、授权或合作关系；页面中的平台名称与图标（Logo）仅用于标识对应平台、说明兼容性，不代表官方授权或合作，相关商标与 Logo 归各平台权利人所有。如你认为本应用内容侵犯了你的合法权益，请通过「设置 › 应用反馈」联系开发者处理。");

    addHeading(@"六、协议的接受");
    addBody(@"勾选同意并点击「同意并继续」即表示你已阅读、理解并同意《用户协议与免责声明》与《隐私政策》的全部内容；如不同意，请勿使用本应用并关闭 App。");
    return out;
}

- (void)pushController:(UIViewController *)vc closeTitle:(NSString *)closeTitle {
    UINavigationController *nav = self.navigationController;
    if (nav) {
        self.navigationItem.backButtonTitle = @"返回";
        nav.navigationBarHidden = NO;
        [nav pushViewController:vc animated:YES];
        return;
    }
    vc.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:closeTitle style:UIBarButtonItemStylePlain target:self action:@selector(onClosePushed)];
    UINavigationController *newNav = [[UINavigationController alloc] initWithRootViewController:vc];
    newNav.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:newNav animated:YES completion:nil];
}

- (void)onClosePushed {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)onShowPrivacy {
    [self pushController:[YXPrivacyViewController new] closeTitle:@"返回"];
}

- (void)onShowLicenses {
    [self pushController:[YXLicensesViewController new] closeTitle:@"返回"];
}

- (void)onAgree {
    if (!self.hasAgreed) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"请先勾选同意"
                                                                       message:@"请先阅读并勾选同意《用户协议与免责声明》和《隐私政策》后再继续。"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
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
                                                                   message:@"请阅读并同意《用户协议与免责声明》和《隐私政策》后再使用本应用；如不同意，请关闭 App。"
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
