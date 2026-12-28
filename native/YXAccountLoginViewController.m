//
//  YXAccountLoginViewController.m
//  随心下 —— 个人信息 / 管理员账号登录页面
//

#import "YXAccountLoginViewController.h"
#import "YXUserAccountManager.h"
#import "YXUI.h"
#import "YXAccountManagementViewController.h"
#import "YXAccountAvatar.h"
#import "YXAccountSwitcherViewController.h"

@interface YXAccountLoginViewController () <UITextFieldDelegate>
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *contentStack;
@property (nonatomic, strong, nullable) UITextField *usernameField;
@property (nonatomic, strong, nullable) UITextField *passwordField;
@property (nonatomic, strong, nullable) UIButton *eyeButton;
@property (nonatomic, strong, nullable) UIButton *loginButton;
@property (nonatomic, strong, nullable) UIActivityIndicatorView *loginSpinner;
@property (nonatomic, strong, nullable) UILabel *errorLabel;
@property (nonatomic, assign) BOOL loading;
@end

@implementation YXAccountLoginViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;

    if (self.showsCancelButton) {
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
                                                                                              target:self
                                                                                              action:@selector(onCancelTapped)];
    }

    self.scrollView = [UIScrollView new];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    self.scrollView.alwaysBounceVertical = YES;
    [self.view addSubview:self.scrollView];

    self.contentStack = [[UIStackView alloc] init];
    self.contentStack.translatesAutoresizingMaskIntoConstraints = NO;
    self.contentStack.axis = UILayoutConstraintAxisVertical;
    self.contentStack.alignment = UIStackViewAlignmentFill;
    self.contentStack.spacing = 18;
    [self.scrollView addSubview:self.contentStack];

    [NSLayoutConstraint activateConstraints:@[
        [self.scrollView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor],

        [self.contentStack.topAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.topAnchor constant:24],
        [self.contentStack.leadingAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.leadingAnchor constant:20],
        [self.contentStack.trailingAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.trailingAnchor constant:-20],
        [self.contentStack.bottomAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.bottomAnchor constant:-28],
    ]];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onAccountChanged:)
                                                 name:YXUserAccountDidChangeNotification
                                               object:nil];
    [self renderAccountState];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)onAccountChanged:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.isViewLoaded) return;
        if (self.loading) return;
        [self renderAccountState];
    });
}

#pragma mark - 界面构建

- (void)renderAccountState {
    for (UIView *view in self.contentStack.arrangedSubviews.copy) {
        [self.contentStack removeArrangedSubview:view];
        [view removeFromSuperview];
    }
    self.usernameField = nil;
    self.passwordField = nil;
    self.eyeButton = nil;
    self.loginButton = nil;
    self.loginSpinner = nil;
    self.errorLabel = nil;

    YXUserAccountManager *manager = [YXUserAccountManager shared];
    if (manager.isLoggedIn && !self.forcesLoginForm) {
        self.title = @"个人信息";
        [self buildLoggedInUIWithManager:manager];
    } else {
        self.title = self.loginPageTitle.length > 0 ? self.loginPageTitle : @"账号登录";
        [self buildLoginUI];
    }
}

- (UIImage *)symbolImage:(NSString *)name pointSize:(CGFloat)pointSize weight:(UIImageSymbolWeight)weight {
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:pointSize weight:weight];
    return [UIImage systemImageNamed:name withConfiguration:cfg];
}

- (UIView *)avatarViewWithDiameter:(CGFloat)diameter iconPointSize:(CGFloat)iconPointSize loggedIn:(BOOL)loggedIn avatarBase64:(nullable NSString *)avatarBase64 {
    UIView *circle = [UIView new];
    circle.translatesAutoresizingMaskIntoConstraints = NO;
    circle.backgroundColor = loggedIn ? YXAccentColor() : [UIColor systemGray3Color];
    circle.layer.cornerRadius = diameter / 2.0;
    circle.layer.cornerCurve = kCACornerCurveContinuous;
    circle.clipsToBounds = YES;

    UIImageView *icon = [UIImageView new];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.image = [self symbolImage:@"person.fill" pointSize:iconPointSize weight:UIImageSymbolWeightMedium];
    icon.tintColor = [UIColor whiteColor];
    icon.contentMode = UIViewContentModeScaleAspectFit;
    [circle addSubview:icon];

    NSLayoutConstraint *iconWidth = [icon.widthAnchor constraintEqualToConstant:loggedIn ? iconPointSize : diameter * 0.44];
    NSLayoutConstraint *iconHeight = [icon.heightAnchor constraintEqualToConstant:loggedIn ? iconPointSize : diameter * 0.44];
    [NSLayoutConstraint activateConstraints:@[
        [circle.widthAnchor constraintEqualToConstant:diameter],
        [circle.heightAnchor constraintEqualToConstant:diameter],
        [icon.centerXAnchor constraintEqualToAnchor:circle.centerXAnchor],
        [icon.centerYAnchor constraintEqualToAnchor:circle.centerYAnchor],
        iconWidth,
        iconHeight,
    ]];

    UIImage *photo = loggedIn ? YXAvatarImageFromBase64(avatarBase64) : nil;
    if (photo) {
        UIImageView *photoView = [UIImageView new];
        photoView.translatesAutoresizingMaskIntoConstraints = NO;
        photoView.image = photo;
        photoView.contentMode = UIViewContentModeScaleAspectFill;
        photoView.clipsToBounds = YES;
        [circle addSubview:photoView];
        [circle bringSubviewToFront:photoView];
        [NSLayoutConstraint activateConstraints:@[
            [photoView.topAnchor constraintEqualToAnchor:circle.topAnchor],
            [photoView.leadingAnchor constraintEqualToAnchor:circle.leadingAnchor],
            [photoView.trailingAnchor constraintEqualToAnchor:circle.trailingAnchor],
            [photoView.bottomAnchor constraintEqualToAnchor:circle.bottomAnchor],
        ]];
    }
    return circle;
}

- (UIView *)makeFieldRowWithIcon:(NSString *)iconName field:(UITextField *)field accessory:(nullable UIView *)accessory {
    UIView *row = [UIView new];
    row.translatesAutoresizingMaskIntoConstraints = NO;

    UIImageView *icon = [UIImageView new];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.image = [self symbolImage:iconName pointSize:16 weight:UIImageSymbolWeightMedium];
    icon.tintColor = [UIColor secondaryLabelColor];
    icon.contentMode = UIViewContentModeScaleAspectFit;
    [row addSubview:icon];

    field.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:field];

    NSMutableArray<NSLayoutConstraint *> *constraints = [NSMutableArray arrayWithArray:@[
        [row.heightAnchor constraintEqualToConstant:52],
        [icon.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:14],
        [icon.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:20],
        [icon.heightAnchor constraintEqualToConstant:20],
        [field.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:10],
        [field.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [field.heightAnchor constraintEqualToConstant:44],
    ]];

    if (accessory) {
        accessory.translatesAutoresizingMaskIntoConstraints = NO;
        [row addSubview:accessory];
        [constraints addObjectsFromArray:@[
            [accessory.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-8],
            [accessory.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [accessory.widthAnchor constraintEqualToConstant:34],
            [accessory.heightAnchor constraintEqualToConstant:34],
            [field.trailingAnchor constraintEqualToAnchor:accessory.leadingAnchor constant:-4],
        ]];
    } else {
        [constraints addObject:[field.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-14]];
    }
    [NSLayoutConstraint activateConstraints:constraints];
    return row;
}

- (UIView *)separatorLine {
    UIView *line = [UIView new];
    line.translatesAutoresizingMaskIntoConstraints = NO;
    line.backgroundColor = [UIColor separatorColor];
    [line.heightAnchor constraintEqualToConstant:1.0 / UIScreen.mainScreen.scale].active = YES;
    return line;
}

- (void)buildLoginUI {
    // 顶部标题区
    UIStackView *headerStack = [[UIStackView alloc] init];
    headerStack.axis = UILayoutConstraintAxisVertical;
    headerStack.alignment = UIStackViewAlignmentCenter;
    headerStack.spacing = 8;
    headerStack.translatesAutoresizingMaskIntoConstraints = NO;

    [headerStack addArrangedSubview:[self avatarViewWithDiameter:68 iconPointSize:30 loggedIn:NO avatarBase64:nil]];

    UILabel *titleLabel = [UILabel new];
    titleLabel.text = @"登录随心下账号";
    titleLabel.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold];
    titleLabel.textColor = [UIColor labelColor];
    titleLabel.textAlignment = NSTextAlignmentCenter;
    [headerStack addArrangedSubview:titleLabel];

    UILabel *subtitleLabel = [UILabel new];
    subtitleLabel.text = @"一级、二级权限账号可管理云公告";
    subtitleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightRegular];
    subtitleLabel.textColor = [UIColor secondaryLabelColor];
    subtitleLabel.textAlignment = NSTextAlignmentCenter;
    [headerStack addArrangedSubview:subtitleLabel];
    [self.contentStack addArrangedSubview:headerStack];

    // 用户名 / 密码输入卡片
    self.usernameField = [UITextField new];
    self.usernameField.placeholder = @"用户名";
    self.usernameField.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    self.usernameField.textColor = [UIColor labelColor];
    self.usernameField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.usernameField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.usernameField.spellCheckingType = UITextSpellCheckingTypeNo;
    self.usernameField.textContentType = UITextContentTypeUsername;
    self.usernameField.returnKeyType = UIReturnKeyNext;
    self.usernameField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.usernameField.delegate = self;
    self.usernameField.accessibilityLabel = @"用户名";

    self.passwordField = [UITextField new];
    self.passwordField.placeholder = @"密码";
    self.passwordField.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    self.passwordField.textColor = [UIColor labelColor];
    self.passwordField.secureTextEntry = YES;
    self.passwordField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.passwordField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.passwordField.spellCheckingType = UITextSpellCheckingTypeNo;
    self.passwordField.textContentType = UITextContentTypePassword;
    self.passwordField.returnKeyType = UIReturnKeyDone;
    self.passwordField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.passwordField.delegate = self;
    self.passwordField.accessibilityLabel = @"密码";

    self.eyeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.eyeButton.tintColor = [UIColor secondaryLabelColor];
    [self.eyeButton setImage:[self symbolImage:@"eye.slash" pointSize:16 weight:UIImageSymbolWeightMedium] forState:UIControlStateNormal];
    self.eyeButton.accessibilityLabel = @"显示密码";
    [self.eyeButton addTarget:self action:@selector(onEyeTapped) forControlEvents:UIControlEventTouchUpInside];

    UIView *usernameRow = [self makeFieldRowWithIcon:@"person" field:self.usernameField accessory:nil];
    UIView *passwordRow = [self makeFieldRowWithIcon:@"lock" field:self.passwordField accessory:self.eyeButton];

    UIStackView *fieldsStack = [[UIStackView alloc] initWithArrangedSubviews:@[usernameRow, [self separatorLine], passwordRow]];
    fieldsStack.axis = UILayoutConstraintAxisVertical;
    fieldsStack.alignment = UIStackViewAlignmentFill;
    fieldsStack.spacing = 0;

    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 16;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    fieldsStack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:fieldsStack];
    [NSLayoutConstraint activateConstraints:@[
        [fieldsStack.topAnchor constraintEqualToAnchor:card.topAnchor],
        [fieldsStack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [fieldsStack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [fieldsStack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
    ]];
    [self.contentStack addArrangedSubview:card];

    // 错误提示
    self.errorLabel = [UILabel new];
    self.errorLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    self.errorLabel.textColor = [UIColor systemRedColor];
    self.errorLabel.numberOfLines = 0;
    self.errorLabel.hidden = YES;
    [self.contentStack addArrangedSubview:self.errorLabel];
    [self.contentStack setCustomSpacing:10 afterView:card];

    // 登录按钮
    self.loginButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.loginButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.loginButton setTitle:@"登录" forState:UIControlStateNormal];
    [self.loginButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.loginButton.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    self.loginButton.backgroundColor = YXAccentColor();
    self.loginButton.layer.cornerRadius = 14;
    self.loginButton.layer.cornerCurve = kCACornerCurveContinuous;
    [self.loginButton addTarget:self action:@selector(onLoginTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.loginButton.heightAnchor constraintEqualToConstant:50].active = YES;

    self.loginSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.loginSpinner.translatesAutoresizingMaskIntoConstraints = NO;
    self.loginSpinner.color = [UIColor whiteColor];
    self.loginSpinner.hidesWhenStopped = YES;
    [self.loginButton addSubview:self.loginSpinner];
    [NSLayoutConstraint activateConstraints:@[
        [self.loginSpinner.centerYAnchor constraintEqualToAnchor:self.loginButton.centerYAnchor],
        [self.loginSpinner.trailingAnchor constraintEqualToAnchor:self.loginButton.trailingAnchor constant:-18],
    ]];
    [self.contentStack addArrangedSubview:self.loginButton];

    // 说明文案
    UILabel *footer = [UILabel new];
    footer.text = @"权限等级：一级权限最高（拥有全部云公告权限并可管理二级账号）；二级权限按一级账号在「高级管理」中开启的云公告权限执行（发布 / 编辑 / 置顶 / 删除，默认全部开启）；三级权限为普通用户（仅查看）。\n同一账号仅限一台设备登录，在其他设备登录后，本机将自动退出并提示。\n账号密码不会以明文保存在本机，也不会以明文上传。";
    footer.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    footer.textColor = [UIColor secondaryLabelColor];
    footer.numberOfLines = 0;
    [self.contentStack addArrangedSubview:footer];
}

- (UIView *)infoRowWithTitle:(NSString *)title value:(NSString *)value {
    UIView *row = [UIView new];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *titleLabel = [UILabel new];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.text = title;
    titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    titleLabel.textColor = [UIColor labelColor];
    UILabel *valueLabel = [UILabel new];
    valueLabel.translatesAutoresizingMaskIntoConstraints = NO;
    valueLabel.text = value;
    valueLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
    valueLabel.textColor = [UIColor secondaryLabelColor];
    valueLabel.textAlignment = NSTextAlignmentRight;
    [row addSubview:titleLabel];
    [row addSubview:valueLabel];
    [NSLayoutConstraint activateConstraints:@[
        [row.heightAnchor constraintEqualToConstant:48],
        [titleLabel.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [titleLabel.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [valueLabel.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
        [valueLabel.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:valueLabel.leadingAnchor constant:-12],
    ]];
    return row;
}

- (void)buildLoggedInUIWithManager:(YXUserAccountManager *)manager {
    // 头像与账号名卡片
    UIView *profileCard = [UIView new];
    profileCard.translatesAutoresizingMaskIntoConstraints = NO;
    profileCard.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    profileCard.layer.cornerRadius = 20;
    profileCard.layer.cornerCurve = kCACornerCurveContinuous;

    UIStackView *profileStack = [[UIStackView alloc] init];
    profileStack.translatesAutoresizingMaskIntoConstraints = NO;
    profileStack.axis = UILayoutConstraintAxisVertical;
    profileStack.alignment = UIStackViewAlignmentCenter;
    profileStack.spacing = 8;

    [profileStack addArrangedSubview:[self avatarViewWithDiameter:84 iconPointSize:38 loggedIn:YES avatarBase64:manager.avatarBase64]];

    UILabel *nameLabel = [UILabel new];
    nameLabel.text = manager.displayName.length ? manager.displayName : manager.username;
    nameLabel.font = [UIFont systemFontOfSize:24 weight:UIFontWeightBold];
    nameLabel.textColor = [UIColor labelColor];
    nameLabel.textAlignment = NSTextAlignmentCenter;
    [profileStack addArrangedSubview:nameLabel];
    [profileStack setCustomSpacing:12 afterView:profileStack.arrangedSubviews.lastObject];

    UILabel *roleLabel = [UILabel new];
    roleLabel.text = manager.permissionTitle;
    roleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    roleLabel.textColor = YXAccentColor();
    roleLabel.backgroundColor = [YXAccentColor() colorWithAlphaComponent:0.12];
    roleLabel.textAlignment = NSTextAlignmentCenter;
    roleLabel.layer.cornerRadius = 13;
    roleLabel.layer.cornerCurve = kCACornerCurveContinuous;
    roleLabel.clipsToBounds = YES;
    roleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [roleLabel.widthAnchor constraintGreaterThanOrEqualToConstant:96].active = YES;
    [roleLabel.heightAnchor constraintEqualToConstant:26].active = YES;
    [profileStack addArrangedSubview:roleLabel];

    UILabel *hintLabel = [UILabel new];
    if (manager.permissionLevel == 1) {
        hintLabel.text = @"最高权限：可发布、编辑、置顶、删除云公告";
    } else if (manager.permissionLevel == 2) {
        NSMutableArray<NSString *> *enabled = [NSMutableArray array];
        if (manager.canPublishAnnouncements) [enabled addObject:@"发布"];
        if (manager.canEditAnnouncements) [enabled addObject:@"编辑 / 置顶"];
        if (manager.canDeleteAnnouncements) [enabled addObject:@"删除"];
        if (enabled.count > 0) {
            hintLabel.text = [NSString stringWithFormat:@"二级权限：已开启云公告 %@ 权限", [enabled componentsJoinedByString:@"、"]];
        } else {
            hintLabel.text = @"二级权限：暂未开启云公告权限，请联系一级权限账号";
        }
    } else {
        hintLabel.text = @"普通用户权限：仅可查看云公告，不能管理云公告";
    }
    hintLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    hintLabel.textColor = [UIColor secondaryLabelColor];
    hintLabel.textAlignment = NSTextAlignmentCenter;
    hintLabel.numberOfLines = 0;
    [profileStack addArrangedSubview:hintLabel];

    [profileCard addSubview:profileStack];
    [NSLayoutConstraint activateConstraints:@[
        [profileStack.topAnchor constraintEqualToAnchor:profileCard.topAnchor constant:26],
        [profileStack.leadingAnchor constraintEqualToAnchor:profileCard.leadingAnchor constant:16],
        [profileStack.trailingAnchor constraintEqualToAnchor:profileCard.trailingAnchor constant:-16],
        [profileStack.bottomAnchor constraintEqualToAnchor:profileCard.bottomAnchor constant:-24],
    ]];
    [self.contentStack addArrangedSubview:profileCard];

    // 账号信息卡片
    UIView *infoCard = [UIView new];
    infoCard.translatesAutoresizingMaskIntoConstraints = NO;
    infoCard.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    infoCard.layer.cornerRadius = 16;
    infoCard.layer.cornerCurve = kCACornerCurveContinuous;
    UIStackView *infoStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self infoRowWithTitle:@"用户名" value:manager.username ?: @""],
        [self separatorLine],
        [self infoRowWithTitle:@"账号权限" value:manager.permissionTitle],
        [self separatorLine],
        [self infoRowWithTitle:@"登录状态" value:@"当前设备在线"],
    ]];
    infoStack.translatesAutoresizingMaskIntoConstraints = NO;
    infoStack.axis = UILayoutConstraintAxisVertical;
    infoStack.alignment = UIStackViewAlignmentFill;
    infoStack.spacing = 0;
    [infoCard addSubview:infoStack];
    [NSLayoutConstraint activateConstraints:@[
        [infoStack.topAnchor constraintEqualToAnchor:infoCard.topAnchor],
        [infoStack.leadingAnchor constraintEqualToAnchor:infoCard.leadingAnchor],
        [infoStack.trailingAnchor constraintEqualToAnchor:infoCard.trailingAnchor],
        [infoStack.bottomAnchor constraintEqualToAnchor:infoCard.bottomAnchor],
    ]];
    [self.contentStack addArrangedSubview:infoCard];

    // 编辑个人资料（头像 / 用户名 / 密码）
    UIButton *editButton = [UIButton buttonWithType:UIButtonTypeSystem];
    editButton.translatesAutoresizingMaskIntoConstraints = NO;
    [editButton setTitle:@"编辑个人资料" forState:UIControlStateNormal];
    [editButton setTitleColor:YXAccentColor() forState:UIControlStateNormal];
    editButton.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
    editButton.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    editButton.layer.cornerRadius = 14;
    editButton.layer.cornerCurve = kCACornerCurveContinuous;
    [editButton addTarget:self action:@selector(onEditProfileTapped) forControlEvents:UIControlEventTouchUpInside];
    [editButton.heightAnchor constraintEqualToConstant:50].active = YES;
    [self.contentStack addArrangedSubview:editButton];

    // 切换账号（在已保存的账号之间切换，最多保存 2 个账号）
    UIButton *switchButton = [UIButton buttonWithType:UIButtonTypeSystem];
    switchButton.translatesAutoresizingMaskIntoConstraints = NO;
    [switchButton setTitle:@"切换账号" forState:UIControlStateNormal];
    [switchButton setTitleColor:YXAccentColor() forState:UIControlStateNormal];
    switchButton.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
    switchButton.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    switchButton.layer.cornerRadius = 14;
    switchButton.layer.cornerCurve = kCACornerCurveContinuous;
    [switchButton addTarget:self action:@selector(onSwitchAccountTapped) forControlEvents:UIControlEventTouchUpInside];
    [switchButton.heightAnchor constraintEqualToConstant:50].active = YES;
    [self.contentStack addArrangedSubview:switchButton];

    // 退出登录按钮
    UIButton *logoutButton = [UIButton buttonWithType:UIButtonTypeSystem];
    logoutButton.translatesAutoresizingMaskIntoConstraints = NO;
    [logoutButton setTitle:@"退出登录" forState:UIControlStateNormal];
    [logoutButton setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
    logoutButton.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
    logoutButton.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    logoutButton.layer.cornerRadius = 14;
    logoutButton.layer.cornerCurve = kCACornerCurveContinuous;
    [logoutButton addTarget:self action:@selector(onLogoutTapped) forControlEvents:UIControlEventTouchUpInside];
    [logoutButton.heightAnchor constraintEqualToConstant:50].active = YES;
    [self.contentStack addArrangedSubview:logoutButton];

    UILabel *footer = [UILabel new];
    footer.text = @"同一账号仅限一台设备在线，在其他设备登录后，本机将自动下线并弹出提示。\n「切换账号」最多在本机保存 2 个账号，切换前会向云端校验登录状态。\n退出登录会清除本机保存的全部账号凭证。";
    footer.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    footer.textColor = [UIColor secondaryLabelColor];
    footer.numberOfLines = 0;
    [self.contentStack addArrangedSubview:footer];
}

#pragma mark - 输入与按钮事件

- (void)showError:(nullable NSString *)message {
    if (!self.errorLabel) return;
    self.errorLabel.text = message ?: @"";
    self.errorLabel.hidden = (message.length == 0);
}

- (void)updateLoadingUI {
    BOOL loading = self.loading;
    self.usernameField.enabled = !loading;
    self.passwordField.enabled = !loading;
    self.loginButton.enabled = !loading;
    self.loginButton.alpha = loading ? 0.75 : 1.0;
    [self.loginButton setTitle:(loading ? @"登录中…" : @"登录") forState:UIControlStateNormal];
    if (loading) [self.loginSpinner startAnimating];
    else [self.loginSpinner stopAnimating];
}

- (void)onEyeTapped {
    if (!self.passwordField) return;
    BOOL wasSecure = self.passwordField.secureTextEntry;
    NSString *text = self.passwordField.text;
    self.passwordField.secureTextEntry = !wasSecure;
    self.passwordField.text = nil;
    self.passwordField.text = text;
    [self.eyeButton setImage:[self symbolImage:(wasSecure ? @"eye" : @"eye.slash") pointSize:16 weight:UIImageSymbolWeightMedium]
                    forState:UIControlStateNormal];
    self.eyeButton.accessibilityLabel = wasSecure ? @"隐藏密码" : @"显示密码";
}

- (void)onLoginTapped {
    if (self.loading) return;
    [self.view endEditing:YES];
    NSString *username = [self.usernameField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
    NSString *password = self.passwordField.text ?: @"";
    if (username.length == 0) {
        [self showError:@"请输入用户名"];
        [self.usernameField becomeFirstResponder];
        return;
    }
    if (password.length == 0) {
        [self showError:@"请输入密码"];
        [self.passwordField becomeFirstResponder];
        return;
    }
    [self showError:nil];
    self.loading = YES;
    [self updateLoadingUI];

    __weak typeof(self) weakSelf = self;
    [[YXUserAccountManager shared] loginWithUsername:username password:password completion:^(BOOL success, NSString * _Nullable message) {
        YXAccountLoginViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.loading = NO;
        if (success) {
            if (strongSelf.popsOnLoginSuccess) {
                void (^done)(void) = strongSelf.onLoginSuccess;
                strongSelf.onLoginSuccess = nil;
                if (strongSelf.navigationController.viewControllers.firstObject != strongSelf) {
                    [strongSelf.navigationController popViewControllerAnimated:YES];
                }
                if (done) done();
                return;
            }
            if (strongSelf.dismissOnLoginSuccess) {
                void (^done)(void) = strongSelf.onLoginSuccess;
                strongSelf.onLoginSuccess = nil;
                UINavigationController *nav = strongSelf.navigationController;
                UIViewController *presenter = nav.presentingViewController ?: strongSelf.presentingViewController;
                if (presenter && nav) {
                    [presenter dismissViewControllerAnimated:YES completion:^{ if (done) done(); }];
                } else {
                    [strongSelf dismissViewControllerAnimated:YES completion:^{ if (done) done(); }];
                }
                return;
            }
            [strongSelf renderAccountState];
            YXShowToast(strongSelf, @"登录成功");
            if (strongSelf.onLoginSuccess) strongSelf.onLoginSuccess();
        } else {
            [strongSelf updateLoadingUI];
            [strongSelf showError:message ?: @"登录失败，请稍后重试"];
        }
    }];
}

- (void)onCancelTapped {
    void (^cancel)(void) = self.onCancel;
    self.onCancel = nil;
    [self dismissViewControllerAnimated:YES completion:^{
        if (cancel) cancel();
    }];
}

- (void)onEditProfileTapped {
    YXUserAccountManager *manager = [YXUserAccountManager shared];
    if (!manager.isLoggedIn) return;
    YXAccountEditViewController *editor = [[YXAccountEditViewController alloc] initWithMode:YXAccountEditModeEditSelf
                                                                           originalUsername:manager.username
                                                                              initialUsername:manager.username
                                                                         initialAvatarBase64:manager.avatarBase64
                                                                       initialPermissions:nil];
    [self.navigationController pushViewController:editor animated:YES];
}

- (void)onSwitchAccountTapped {
    YXUserAccountManager *manager = [YXUserAccountManager shared];
    if (!manager.isLoggedIn) return;
    YXAccountSwitcherViewController *switcher = [[YXAccountSwitcherViewController alloc] init];
    [self.navigationController pushViewController:switcher animated:YES];
}

- (void)onLogoutTapped {
    UIAlertController *confirm = [UIAlertController alertControllerWithTitle:@"退出登录"
                                                                     message:@"退出后需要重新输入用户名和密码才能登录，确定退出吗？"
                                                              preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [confirm addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [confirm addAction:[UIAlertAction actionWithTitle:@"退出登录" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        [[YXUserAccountManager shared] logoutWithCompletion:^(BOOL success, NSString * _Nullable message) {
            YXAccountLoginViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            [strongSelf renderAccountState];
            YXShowToast(strongSelf, @"已退出登录");
        }];
    }]];
    [self presentViewController:confirm animated:YES completion:nil];
}

#pragma mark - UITextFieldDelegate

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    if (textField == self.usernameField) {
        [self.passwordField becomeFirstResponder];
    } else {
        [self onLoginTapped];
    }
    return NO;
}

@end