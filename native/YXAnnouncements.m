//
//  YXAnnouncements.m
//  随心下 —— 云公告：模型、云端拉取与缓存、列表页、详情页
//
//  云端文件：https://raw.githubusercontent.com/a1016638017-crypto/SuiXinXia/main/announcements.json
//  支持字段：
//    id            公告唯一标识（可选）
//    title         标题（可编辑）
//    authors       发布作者数组，可设置多名；未设置 / 为空时默认显示一名「随心下官方」
//    published_at  发布时间（ISO8601，发布时自动记录）
//    time          自定义显示时间（可选；未编辑时留空，自动使用发布时间）
//    body          正文
//

#import "YXAnnouncements.h"
#import "YXUI.h"
#import "YXAnnouncementAdmin.h"
#import "YXDeveloperAuth.h"
#import "YXUserAccountManager.h"

static NSString *const kYXAnnouncementsURL =
    @"https://raw.githubusercontent.com/a1016638017-crypto/SuiXinXia/main/announcements.json";
static NSString *const kYXAnnouncementsAtomURL =
    @"https://github.com/a1016638017-crypto/SuiXinXia/commits/main.atom";
static NSString *const kYXAnnouncementsRawBase =
    @"https://raw.githubusercontent.com/a1016638017-crypto/SuiXinXia/";
static NSString *const kYXAnnouncementsCacheFile = @"YXAnnouncementsCache.json";
static NSString *const kYXAnnouncementsDefaultAuthor = @"随心下官方";

// 从提交 Atom 订阅中读取 main 分支最新 commit SHA。
// raw.githubusercontent.com/main 会被 CDN 缓存数分钟；改用 commit SHA 对应的
// raw 地址（内容不可变）即可立即拿到最新公告，无需等待缓存刷新。
static NSString *YXAnnLatestCommitSHA(NSData *data) {
    if (![data isKindOfClass:[NSData class]] || data.length == 0) return nil;
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (text.length == 0) return nil;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"Commit/([0-9a-f]{40})"
                                                                           options:0 error:nil];
    NSTextCheckingResult *match = [regex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    if (!match || match.numberOfRanges < 2) return nil;
    return [text substringWithRange:[match rangeAtIndex:1]];
}

static NSString *YXAnnTrimmed(id value) {
    if (![value isKindOfClass:[NSString class]]) return @"";
    return [(NSString *)value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *YXAnnFormatPublishedAt(NSString *raw) {
    NSString *text = YXAnnTrimmed(raw);
    if (text.length == 0) return @"";
    NSISO8601DateFormatter *iso = [NSISO8601DateFormatter new];
    iso.formatOptions = NSISO8601DateFormatWithInternetDateTime | NSISO8601DateFormatWithFractionalSeconds;
    NSDate *date = [iso dateFromString:text];
    if (!date) {
        iso.formatOptions = NSISO8601DateFormatWithInternetDateTime;
        date = [iso dateFromString:text];
    }
    if (!date) return text;   // 已经是可读时间字符串时原样显示

    NSDateFormatter *df = [NSDateFormatter new];
    df.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
    df.dateFormat = @"yyyy-MM-dd HH:mm";
    return [df stringFromDate:date];
}

#pragma mark - YXAnnouncement

@interface YXAnnouncement ()
@property (nonatomic, copy, readwrite) NSString *announcementId;
@property (nonatomic, copy, readwrite) NSString *title;
@property (nonatomic, copy, readwrite) NSArray<NSString *> *authors;
@property (nonatomic, copy, readwrite) NSString *authorsText;
@property (nonatomic, copy, readwrite) NSString *publishedAtText;
@property (nonatomic, copy, readwrite) NSString *displayTime;
@property (nonatomic, copy, readwrite) NSString *body;
@property (nonatomic, assign, readwrite) BOOL pinned;
@end

@implementation YXAnnouncement

+ (instancetype)announcementWithDictionary:(NSDictionary *)dict fallbackId:(NSString *)fallbackId {
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;
    YXAnnouncement *a = [YXAnnouncement new];

    NSString *identifier = YXAnnTrimmed(dict[@"id"]);
    if (identifier.length == 0) identifier = YXAnnTrimmed(dict[@"announcement_id"]);
    if (identifier.length == 0) identifier = fallbackId ?: [[NSUUID UUID] UUIDString];
    a.announcementId = identifier;

    NSString *title = YXAnnTrimmed(dict[@"title"]);
    a.title = title.length ? title : @"未命名公告";

    // 发布作者：支持 authors 数组（可多名）、author 字符串 / 数组；兼容用逗号、顿号分隔的写法
    NSMutableArray<NSString *> *authors = [NSMutableArray array];
    id authorsRaw = dict[@"authors"];
    if ([authorsRaw isKindOfClass:[NSArray class]]) {
        for (id item in (NSArray *)authorsRaw) {
            NSString *name = YXAnnTrimmed(item);
            if (name.length && ![authors containsObject:name]) [authors addObject:name];
        }
    } else if ([authorsRaw isKindOfClass:[NSString class]]) {
        NSString *raw = YXAnnTrimmed(authorsRaw);
        if (raw.length) {
            NSArray<NSString *> *parts = [raw componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@",，、;；"]];
            for (NSString *p in parts) {
                NSString *name = YXAnnTrimmed(p);
                if (name.length && ![authors containsObject:name]) [authors addObject:name];
            }
        }
    }
    if (authors.count == 0) {
        id singleAuthor = dict[@"author"];
        if ([singleAuthor isKindOfClass:[NSString class]]) {
            NSString *name = YXAnnTrimmed(singleAuthor);
            if (name.length) [authors addObject:name];
        } else if ([singleAuthor isKindOfClass:[NSArray class]]) {
            for (id item in (NSArray *)singleAuthor) {
                NSString *name = YXAnnTrimmed(item);
                if (name.length && ![authors containsObject:name]) [authors addObject:name];
            }
        }
    }
    if (authors.count == 0) [authors addObject:kYXAnnouncementsDefaultAuthor];   // 未设置作者：默认一名
    a.authors = authors.copy;
    a.authorsText = [authors componentsJoinedByString:@"、"];

    // 发布时间：未单独编辑 time 时，使用 published_at（若缺失则用当前时间兜底）
    NSString *publishedRaw = YXAnnTrimmed(dict[@"published_at"]) ?: @"";
    a.publishedAtText = YXAnnFormatPublishedAt(publishedRaw);
    if (a.publishedAtText.length == 0) a.publishedAtText = YXAnnFormatPublishedAt([[NSDate date] description]);

    NSString *customTime = YXAnnTrimmed(dict[@"time"]);
    a.displayTime = customTime.length ? customTime : a.publishedAtText;

    a.body = [dict[@"body"] isKindOfClass:[NSString class]] ? (NSString *)dict[@"body"] : @"";

    id pinnedRaw = dict[@"pinned"];
    if ([pinnedRaw isKindOfClass:[NSNumber class]]) {
        a.pinned = [(NSNumber *)pinnedRaw boolValue];
    } else if ([pinnedRaw isKindOfClass:[NSString class]]) {
        NSString *p = [[(NSString *)pinnedRaw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
        a.pinned = ([p isEqualToString:@"true"] || [p isEqualToString:@"1"] || [p isEqualToString:@"yes"]);
    } else {
        a.pinned = NO;
    }
    return a;
}

@end

#pragma mark - YXAnnouncementsManager

@implementation YXAnnouncementsManager

+ (instancetype)shared {
    static YXAnnouncementsManager *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [YXAnnouncementsManager new];
    });
    return instance;
}

- (NSString *)cachePath {
    NSString *support = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES) firstObject];
    if (support.length == 0) return nil;
    [[NSFileManager defaultManager] createDirectoryAtPath:support withIntermediateDirectories:YES attributes:nil error:nil];
    return [support stringByAppendingPathComponent:kYXAnnouncementsCacheFile];
}

- (NSArray<YXAnnouncement *> *)parseData:(NSData *)data {
    if (data.length == 0) return nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (!obj) return nil;
    NSArray *rawList = nil;
    if ([obj isKindOfClass:[NSDictionary class]]) {
        id list = ((NSDictionary *)obj)[@"announcements"];
        if ([list isKindOfClass:[NSArray class]]) rawList = (NSArray *)list;
    } else if ([obj isKindOfClass:[NSArray class]]) {
        rawList = (NSArray *)obj;
    }
    if (!rawList) return nil;

    NSMutableArray<YXAnnouncement *> *items = [NSMutableArray array];
    NSUInteger index = 0;
    for (id item in rawList) {
        if (![item isKindOfClass:[NSDictionary class]]) { index++; continue; }
        NSString *fallbackId = [NSString stringWithFormat:@"announcement-%lu", (unsigned long)index];
        YXAnnouncement *a = [YXAnnouncement announcementWithDictionary:(NSDictionary *)item fallbackId:fallbackId];
        if (a) [items addObject:a];
        index++;
    }
    // 置顶公告排在最前面，其余保持云端原有顺序
    NSMutableArray<YXAnnouncement *> *pinned = [NSMutableArray array];
    NSMutableArray<YXAnnouncement *> *normal = [NSMutableArray array];
    for (YXAnnouncement *a in items) {
        if (a.pinned) [pinned addObject:a];
        else [normal addObject:a];
    }
    return [[pinned arrayByAddingObjectsFromArray:normal] copy];
}

- (NSArray<YXAnnouncement *> *)cachedAnnouncements {
    NSString *path = [self cachePath];
    if (path.length == 0) return @[];
    NSData *data = [NSData dataWithContentsOfFile:path];
    NSArray<YXAnnouncement *> *items = [self parseData:data];
    return items ?: @[];
}

- (NSArray<YXAnnouncement *> *)importCloudData:(NSData *)data {
    NSArray<YXAnnouncement *> *items = [self parseData:data];
    if (!items) return nil;
    NSString *path = [self cachePath];
    if (path.length > 0 && data.length > 0) {
        [data writeToFile:path atomically:YES];
    }
    return items;
}

- (void)fetchAnnouncementsWithCompletion:(void (^)(NSArray<YXAnnouncement *> *, BOOL, NSString * _Nullable))completion {
    if (!completion) return;

    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    cfg.timeoutIntervalForRequest = 10;
    cfg.timeoutIntervalForResource = 20;
    cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:cfg];

    // 第一步：请求 commits/main.atom 获取最新 commit SHA。
    NSURL *atomURL = [NSURL URLWithString:kYXAnnouncementsAtomURL];
    NSMutableURLRequest *atomReq = [NSMutableURLRequest requestWithURL:atomURL];
    atomReq.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    atomReq.timeoutInterval = 8;
    [atomReq setValue:@"application/atom+xml, application/xml" forHTTPHeaderField:@"Accept"];
    [atomReq setValue:@"SuiXinXia" forHTTPHeaderField:@"User-Agent"];

    __weak typeof(self) weakSelf = self;
    NSURLSessionDataTask *atomTask = [session dataTaskWithRequest:atomReq
        completionHandler:^(NSData * _Nullable atomData, NSURLResponse * _Nullable atomResponse, NSError * _Nullable atomError) {
        YXAnnouncementsManager *strongSelf = weakSelf;
        if (!strongSelf) {
            [session finishTasksAndInvalidate];
            return;
        }
        NSString *sha = nil;
        NSHTTPURLResponse *atomHTTP = [atomResponse isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)atomResponse : nil;
        if (!atomError && (!atomHTTP || (atomHTTP.statusCode >= 200 && atomHTTP.statusCode < 300))) {
            sha = YXAnnLatestCommitSHA(atomData);
        }

        // 第二步：用最新 commit SHA 拉取公告文件（不可变地址，不会被 main 的 CDN 旧缓存影响）；
        // 获取 SHA 失败时再退回 main 地址。
        NSString *ts = [NSString stringWithFormat:@"%.0f", [[NSDate date] timeIntervalSince1970] * 1000];
        NSString *urlString = sha.length > 0
            ? [NSString stringWithFormat:@"%@%@/announcements.json?t=%@", kYXAnnouncementsRawBase, sha, ts]
            : [NSString stringWithFormat:@"%@?t=%@", kYXAnnouncementsURL, ts];
        NSURL *url = [NSURL URLWithString:urlString];
        if (!url) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion([strongSelf cachedAnnouncements], YES, @"公告地址无效");
            });
            [session finishTasksAndInvalidate];
            return;
        }

        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
        req.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        req.timeoutInterval = 10;
        [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];
        [req setValue:@"SuiXinXia" forHTTPHeaderField:@"User-Agent"];

        NSURLSessionDataTask *task = [session dataTaskWithRequest:req
            completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
            YXAnnouncementsManager *innerSelf = weakSelf;
            if (!innerSelf) {
                [session finishTasksAndInvalidate];
                return;
            }
            NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
            NSArray<YXAnnouncement *> *parsed = nil;
            NSString *failure = nil;
            if (error) {
                failure = @"暂时无法连接云公告服务，请检查网络后重试";
            } else if (http && (http.statusCode < 200 || http.statusCode >= 300)) {
                failure = [NSString stringWithFormat:@"云公告服务返回 HTTP %ld", (long)http.statusCode];
            } else {
                parsed = [innerSelf parseData:data];
                if (!parsed) failure = @"云公告数据格式异常";
            }

            NSArray<YXAnnouncement *> *cached = [innerSelf cachedAnnouncements];
            if (parsed) {
                NSString *cachePath = [innerSelf cachePath];
                if (cachePath.length && data) [data writeToFile:cachePath atomically:YES];
                dispatch_async(dispatch_get_main_queue(), ^{
                    completion(parsed, NO, nil);
                });
            } else {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (cached.count > 0) {
                        completion(cached, YES, failure);
                    } else {
                        completion(@[], NO, failure ?: @"暂无公告");
                    }
                });
            }
            [session finishTasksAndInvalidate];
        }];
        [task resume];
    }];
    [atomTask resume];
}

@end

#pragma mark - 公告列表单元格

@interface YXAnnouncementCell : UITableViewCell
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *metaLabel;
@property (nonatomic, strong) UILabel *bodyLabel;
- (void)configureWithAnnouncement:(YXAnnouncement *)announcement;
@end

@implementation YXAnnouncementCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        self.selectionStyle = UITableViewCellSelectionStyleDefault;

        self.titleLabel = [UILabel new];
        self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        self.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        self.titleLabel.textColor = [UIColor labelColor];
        self.titleLabel.numberOfLines = 2;

        self.metaLabel = [UILabel new];
        self.metaLabel.translatesAutoresizingMaskIntoConstraints = NO;
        self.metaLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
        self.metaLabel.textColor = [UIColor secondaryLabelColor];
        self.metaLabel.numberOfLines = 1;

        self.bodyLabel = [UILabel new];
        self.bodyLabel.translatesAutoresizingMaskIntoConstraints = NO;
        self.bodyLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
        self.bodyLabel.textColor = [UIColor secondaryLabelColor];
        self.bodyLabel.numberOfLines = 3;

        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.titleLabel, self.metaLabel, self.bodyLabel]];
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        stack.axis = UILayoutConstraintAxisVertical;
        stack.alignment = UIStackViewAlignmentFill;
        stack.spacing = 5;
        [self.contentView addSubview:stack];

        UILayoutGuide *margins = self.contentView.layoutMarginsGuide;
        [NSLayoutConstraint activateConstraints:@[
            [stack.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:13],
            [stack.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-13],
            [stack.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor],
            [stack.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
        ]];
    }
    return self;
}

- (void)configureWithAnnouncement:(YXAnnouncement *)announcement {
    self.titleLabel.text = announcement.title;
    NSString *meta = announcement.authorsText ?: @"";
    if (announcement.displayTime.length) {
        meta = [NSString stringWithFormat:@"%@ · %@", meta, announcement.displayTime];
    }
    if (announcement.pinned) {
        meta = [NSString stringWithFormat:@"置顶 · %@", meta];
    }
    self.metaLabel.text = meta;
    NSString *body = [announcement.body stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    self.bodyLabel.text = body;
    self.bodyLabel.hidden = (body.length == 0);
}

@end

#pragma mark - 云公告编辑页（新增 / 编辑）

@interface YXAnnouncementEditorViewController : UIViewController <UITextViewDelegate>
@property (nonatomic, strong, nullable) YXAnnouncement *announcement;   // nil = 新增；非 nil = 编辑
@property (nonatomic, copy) void (^onFinished)(NSData *updatedData, BOOL deleted);
@property (nonatomic, strong) UITextField *titleField;
@property (nonatomic, strong) UITextField *authorsField;
@property (nonatomic, strong) UITextField *timeField;
@property (nonatomic, strong) UITextView *bodyView;
@property (nonatomic, strong) UILabel *bodyPlaceholder;
@property (nonatomic, strong) UISwitch *pinSwitch;
@property (nonatomic, strong) UILabel *pinSubtitleLabel;
@property (nonatomic, strong) UIButton *publishButton;
@property (nonatomic, assign) NSInteger existingPinnedCount;          // 除当前公告外，其他已置顶数量
@end

@implementation YXAnnouncementEditorViewController

static NSArray<NSString *> *YXAnnounceEditorParseAuthors(NSString *raw) {
    if (raw.length == 0) return @[];
    NSArray<NSString *> *parts = [raw componentsSeparatedByCharactersInSet:
        [NSCharacterSet characterSetWithCharactersInString:@",，、;；"]];
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (NSString *p in parts) {
        NSString *name = [p stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (name.length && ![names containsObject:name]) [names addObject:name];
    }
    return names.copy;
}

- (BOOL)isEditing {
    return self.announcement != nil;
}

- (UIView *)makeCard {
    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 18;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.25].CGColor;
    card.clipsToBounds = YES;
    return card;
}

- (UIView *)separatorView {
    UIView *line = [UIView new];
    line.translatesAutoresizingMaskIntoConstraints = NO;
    line.backgroundColor = [[UIColor separatorColor] colorWithAlphaComponent:0.45];
    [line.heightAnchor constraintEqualToConstant:0.5].active = YES;
    return line;
}

- (UIView *)inputRowWithIcon:(NSString *)symbol placeholder:(NSString *)placeholder field:(UITextField *)field {
    UIView *row = [UIView new];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    UIImageView *icon = [UIImageView new];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightMedium];
    icon.image = [UIImage systemImageNamed:symbol withConfiguration:cfg];
    icon.tintColor = [UIColor secondaryLabelColor];
    icon.contentMode = UIViewContentModeScaleAspectFit;

    field.translatesAutoresizingMaskIntoConstraints = NO;
    field.borderStyle = UITextBorderStyleNone;
    field.backgroundColor = [UIColor clearColor];
    field.placeholder = placeholder;
    field.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    field.textColor = [UIColor labelColor];
    field.clearButtonMode = UITextFieldViewModeWhileEditing;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    field.autocapitalizationType = UITextAutocapitalizationTypeNone;

    [row addSubview:icon];
    [row addSubview:field];
    [NSLayoutConstraint activateConstraints:@[
        [row.heightAnchor constraintEqualToConstant:52],
        [icon.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [icon.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:22],
        [icon.heightAnchor constraintEqualToConstant:22],
        [field.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:10],
        [field.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-12],
        [field.topAnchor constraintEqualToAnchor:row.topAnchor],
        [field.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
    ]];
    return row;
}

- (UILabel *)sectionLabelWithText:(NSString *)text {
    UILabel *label = [UILabel new];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = text;
    label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    label.textColor = [UIColor secondaryLabelColor];
    return label;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    BOOL editing = [self isEditing];
    self.title = editing ? @"编辑云公告" : @"新增云公告";
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
                                                                                           target:self
                                                                                           action:@selector(onCancelTapped)];

    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = YES;
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    [self.view addSubview:scroll];

    UIStackView *content = [UIStackView new];
    content.translatesAutoresizingMaskIntoConstraints = NO;
    content.axis = UILayoutConstraintAxisVertical;
    content.alignment = UIStackViewAlignmentFill;
    content.spacing = 10;
    [scroll addSubview:content];

    // 标题 + 作者 + 时间
    self.titleField = [UITextField new];
    self.titleField.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    self.titleField.returnKeyType = UIReturnKeyNext;
    self.authorsField = [UITextField new];
    self.timeField = [UITextField new];

    UIView *titleRow = [self inputRowWithIcon:@"textformat" placeholder:@"公告标题" field:self.titleField];
    UIView *authorsRow = [self inputRowWithIcon:@"person.2" placeholder:@"发布作者（选填，多名用逗号分隔）" field:self.authorsField];
    UIView *timeRow = [self inputRowWithIcon:@"clock" placeholder:@"发布时间（选填，留空使用发布时间）" field:self.timeField];
    UIStackView *infoStack = [[UIStackView alloc] initWithArrangedSubviews:@[titleRow, [self separatorView], authorsRow, [self separatorView], timeRow]];
    infoStack.axis = UILayoutConstraintAxisVertical;
    infoStack.spacing = 0;
    UIView *infoCard = [self makeCard];
    infoStack.translatesAutoresizingMaskIntoConstraints = NO;
    [infoCard addSubview:infoStack];
    [NSLayoutConstraint activateConstraints:@[
        [infoStack.topAnchor constraintEqualToAnchor:infoCard.topAnchor],
        [infoStack.leadingAnchor constraintEqualToAnchor:infoCard.leadingAnchor],
        [infoStack.trailingAnchor constraintEqualToAnchor:infoCard.trailingAnchor],
        [infoStack.bottomAnchor constraintEqualToAnchor:infoCard.bottomAnchor],
    ]];
    [content addArrangedSubview:[self sectionLabelWithText:@"公告信息"]];
    [content addArrangedSubview:infoCard];
    [content setCustomSpacing:18 afterView:infoCard];

    // 正文
    UIView *bodyCard = [self makeCard];
    self.bodyView = [UITextView new];
    self.bodyView.translatesAutoresizingMaskIntoConstraints = NO;
    self.bodyView.backgroundColor = [UIColor clearColor];
    self.bodyView.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    self.bodyView.textColor = [UIColor labelColor];
    self.bodyView.textContainerInset = UIEdgeInsetsMake(14, 12, 16, 12);
    self.bodyView.textContainer.lineFragmentPadding = 5;
    self.bodyView.delegate = self;
    self.bodyView.text = @"";
    [bodyCard addSubview:self.bodyView];
    self.bodyPlaceholder = [UILabel new];
    self.bodyPlaceholder.translatesAutoresizingMaskIntoConstraints = NO;
    self.bodyPlaceholder.text = @"写点什么…";
    self.bodyPlaceholder.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    self.bodyPlaceholder.textColor = [UIColor placeholderTextColor];
    self.bodyPlaceholder.userInteractionEnabled = NO;
    [bodyCard addSubview:self.bodyPlaceholder];
    [NSLayoutConstraint activateConstraints:@[
        [bodyCard.heightAnchor constraintGreaterThanOrEqualToConstant:210],
        [self.bodyView.topAnchor constraintEqualToAnchor:bodyCard.topAnchor],
        [self.bodyView.leadingAnchor constraintEqualToAnchor:bodyCard.leadingAnchor],
        [self.bodyView.trailingAnchor constraintEqualToAnchor:bodyCard.trailingAnchor],
        [self.bodyView.bottomAnchor constraintEqualToAnchor:bodyCard.bottomAnchor],
        [self.bodyPlaceholder.topAnchor constraintEqualToAnchor:bodyCard.topAnchor constant:14],
        [self.bodyPlaceholder.leadingAnchor constraintEqualToAnchor:bodyCard.leadingAnchor constant:17],
    ]];
    [content addArrangedSubview:[self sectionLabelWithText:@"正文"]];
    [content addArrangedSubview:bodyCard];
    [content setCustomSpacing:18 afterView:bodyCard];

    // 置顶开关
    [content addArrangedSubview:[self sectionLabelWithText:@"置顶设置"]];
    UIView *pinCard = [self makeCard];
    UIImageView *pinIcon = [UIImageView new];
    pinIcon.translatesAutoresizingMaskIntoConstraints = NO;
    pinIcon.image = [UIImage systemImageNamed:@"pin.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightMedium]];
    pinIcon.tintColor = YXAccentColor();
    pinIcon.contentMode = UIViewContentModeScaleAspectFit;
    UILabel *pinTitle = [UILabel new];
    pinTitle.translatesAutoresizingMaskIntoConstraints = NO;
    pinTitle.text = @"置顶公告";
    pinTitle.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    pinTitle.textColor = [UIColor labelColor];
    self.pinSubtitleLabel = [UILabel new];
    self.pinSubtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.pinSubtitleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
    self.pinSubtitleLabel.textColor = [UIColor secondaryLabelColor];
    self.pinSubtitleLabel.numberOfLines = 0;

    BOOL pinFull = (self.existingPinnedCount >= 3);
    BOOL currentlyPinned = editing && self.announcement.pinned;
    self.pinSubtitleLabel.text = currentlyPinned
        ? @"当前已置顶，关闭开关可取消置顶"
        : (pinFull ? @"已达上限（最多 3 条），请先取消其他公告的置顶" : @"置顶后显示在公告列表最前，最多可置顶 3 条");
    self.pinSwitch = [UISwitch new];
    self.pinSwitch.translatesAutoresizingMaskIntoConstraints = NO;
    self.pinSwitch.on = currentlyPinned;
    self.pinSwitch.enabled = currentlyPinned || !pinFull;
    [self.pinSwitch addTarget:self action:@selector(onPinSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    [pinCard addSubview:pinIcon];
    [pinCard addSubview:pinTitle];
    [pinCard addSubview:self.pinSubtitleLabel];
    [pinCard addSubview:self.pinSwitch];
    [NSLayoutConstraint activateConstraints:@[
        [pinCard.heightAnchor constraintGreaterThanOrEqualToConstant:64],
        [pinIcon.leadingAnchor constraintEqualToAnchor:pinCard.leadingAnchor constant:16],
        [pinIcon.topAnchor constraintEqualToAnchor:pinCard.topAnchor constant:17],
        [pinIcon.widthAnchor constraintEqualToConstant:20],
        [pinIcon.heightAnchor constraintEqualToConstant:20],
        [pinTitle.leadingAnchor constraintEqualToAnchor:pinIcon.trailingAnchor constant:10],
        [pinTitle.topAnchor constraintEqualToAnchor:pinCard.topAnchor constant:12],
        [pinTitle.trailingAnchor constraintLessThanOrEqualToAnchor:self.pinSwitch.leadingAnchor constant:-10],
        [self.pinSubtitleLabel.leadingAnchor constraintEqualToAnchor:pinTitle.leadingAnchor],
        [self.pinSubtitleLabel.topAnchor constraintEqualToAnchor:pinTitle.bottomAnchor constant:3],
        [self.pinSubtitleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.pinSwitch.leadingAnchor constant:-10],
        [self.pinSubtitleLabel.bottomAnchor constraintEqualToAnchor:pinCard.bottomAnchor constant:-12],
        [self.pinSwitch.trailingAnchor constraintEqualToAnchor:pinCard.trailingAnchor constant:-16],
        [self.pinSwitch.centerYAnchor constraintEqualToAnchor:pinCard.centerYAnchor],
    ]];
    [content addArrangedSubview:pinCard];
    [content setCustomSpacing:18 afterView:pinCard];

    // 删除公告（仅编辑时显示，且仅一级权限可用）
    if (editing && [[YXUserAccountManager shared] canDeleteAnnouncements]) {
        UIButton *deleteButton = [UIButton buttonWithType:UIButtonTypeSystem];
        deleteButton.translatesAutoresizingMaskIntoConstraints = NO;
        UIImageSymbolConfiguration *delCfg = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightMedium];
        [deleteButton setImage:[UIImage systemImageNamed:@"trash" withConfiguration:delCfg] forState:UIControlStateNormal];
        [deleteButton setTitle:@"  删除公告" forState:UIControlStateNormal];
        [deleteButton setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
        deleteButton.tintColor = [UIColor systemRedColor];
        deleteButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
        deleteButton.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        deleteButton.layer.cornerRadius = 18;
        deleteButton.layer.cornerCurve = kCACornerCurveContinuous;
        deleteButton.layer.borderWidth = 0.5;
        deleteButton.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.25].CGColor;
        [deleteButton addTarget:self action:@selector(onDeleteTapped) forControlEvents:UIControlEventTouchUpInside];
        [deleteButton.heightAnchor constraintEqualToConstant:52].active = YES;
        [content addArrangedSubview:deleteButton];
        [content setCustomSpacing:12 afterView:deleteButton];
    }

    UILabel *footer = [UILabel new];
    footer.text = editing ? @"修改后会立即同步到云端，所有用户下拉刷新即可看到。" : @"发布后会立即同步到云端，所有用户下拉刷新即可看到。";
    footer.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
    footer.textColor = [UIColor tertiaryLabelColor];
    footer.numberOfLines = 0;
    [content addArrangedSubview:footer];

    // 回填编辑数据
    if (editing) {
        self.titleField.text = self.announcement.title;
        NSString *authorsText = self.announcement.authorsText ?: @"";
        self.authorsField.text = [authorsText isEqualToString:@"随心下官方"] ? @"" : authorsText;
        self.timeField.text = [self.announcement.displayTime isEqualToString:self.announcement.publishedAtText] ? @"" : self.announcement.displayTime;
        self.bodyView.text = self.announcement.body ?: @"";
        self.bodyPlaceholder.hidden = (self.bodyView.text.length > 0);
    }

    // 底部主按钮（跟随键盘）
    self.publishButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.publishButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.publishButton setTitle:(editing ? @"保存修改" : @"发布公告") forState:UIControlStateNormal];
    [self.publishButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.publishButton.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    self.publishButton.backgroundColor = YXAccentColor();
    self.publishButton.layer.cornerRadius = 14;
    self.publishButton.layer.cornerCurve = kCACornerCurveContinuous;
    [self.publishButton addTarget:self action:@selector(onPublishTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.publishButton];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.publishButton.topAnchor constant:-8],
        [content.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:14],
        [content.leadingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.leadingAnchor constant:18],
        [content.trailingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.trailingAnchor constant:-18],
        [content.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24],
        [self.publishButton.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:18],
        [self.publishButton.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-18],
        [self.publishButton.heightAnchor constraintEqualToConstant:50],
        [self.publishButton.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:-10],
    ]];
}

- (void)textViewDidChange:(UITextView *)textView {
    self.bodyPlaceholder.hidden = (textView.text.length > 0);
}

- (void)onPinSwitchChanged:(UISwitch *)sender {
    if (sender.isOn && self.existingPinnedCount >= 3) {
        sender.on = NO;
        [self showAlertWithTitle:@"无法置顶" message:@"最多只能置顶 3 条公告，请先取消其他公告的置顶"];
        return;
    }
    self.pinSubtitleLabel.text = sender.isOn
        ? @"保存后置顶显示在公告列表最前"
        : (self.existingPinnedCount >= 3 ? @"已达上限（最多 3 条），请先取消其他公告的置顶" : @"置顶后显示在公告列表最前，最多可置顶 3 条");
}

- (void)onCancelTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)showAlertWithTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)finishWithData:(NSData *)data deleted:(BOOL)deleted {
    __weak typeof(self) weakSelf = self;
    [self dismissViewControllerAnimated:YES completion:^{
        YXAnnouncementEditorViewController *strongSelf = weakSelf;
        if (strongSelf && strongSelf.onFinished && data) strongSelf.onFinished(data, deleted);
    }];
}

- (void)onPublishTapped {
    BOOL editing = [self isEditing];
    YXUserAccountManager *accountManager = [YXUserAccountManager shared];
    if (editing && ![accountManager canEditAnnouncements]) {
        [self showAlertWithTitle:@"无权限" message:@"当前账号没有编辑云公告权限，请联系一级权限账号在「高级管理」中开启。"];
        return;
    }
    if (!editing && ![accountManager canPublishAnnouncements]) {
        [self showAlertWithTitle:@"无权限" message:@"当前账号没有发布云公告权限，请联系一级权限账号在「高级管理」中开启。"];
        return;
    }
    NSString *title = [self.titleField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *body = self.bodyView.text ?: @"";
    if (title.length == 0) {
        [self showAlertWithTitle:@"无法保存" message:@"请填写公告标题"];
        return;
    }
    if ([body stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length == 0) {
        [self showAlertWithTitle:@"无法保存" message:@"请填写公告正文"];
        return;
    }
    NSArray<NSString *> *authors = YXAnnounceEditorParseAuthors(self.authorsField.text);
    NSString *time = [self.timeField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    BOOL pinned = self.pinSwitch.isOn && self.pinSwitch.enabled;

    self.publishButton.enabled = NO;
    self.publishButton.alpha = 0.65;
    [self.publishButton setTitle:(editing ? @"保存中…" : @"发布中…") forState:UIControlStateNormal];
    __weak typeof(self) weakSelf = self;
    void (^completion)(BOOL, NSData * _Nullable, NSString * _Nullable) = ^(BOOL success, NSData * _Nullable updatedData, NSString * _Nullable message) {
        YXAnnouncementEditorViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (!success) {
            strongSelf.publishButton.enabled = YES;
            strongSelf.publishButton.alpha = 1;
            [strongSelf.publishButton setTitle:(editing ? @"保存修改" : @"发布公告") forState:UIControlStateNormal];
            [strongSelf showAlertWithTitle:(editing ? @"保存失败" : @"发布失败") message:message ?: @"请稍后重试"];
            return;
        }
        [strongSelf finishWithData:updatedData deleted:NO];
    };

    if (editing) {
        [[YXAnnouncementAdmin shared] updateAnnouncementWithId:self.announcement.announcementId
                                                           title:title
                                                         authors:authors.count ? authors : nil
                                                            time:time.length ? time : nil
                                                            body:body
                                                          pinned:pinned
                                                      completion:completion];
    } else {
        [[YXAnnouncementAdmin shared] addAnnouncementWithTitle:title
                                                       authors:authors.count ? authors : nil
                                                          time:time.length ? time : nil
                                                          body:body
                                                        pinned:pinned
                                                    completion:completion];
    }
}

- (void)onDeleteTapped {
    if (![self isEditing]) return;
    if (![[YXUserAccountManager shared] canDeleteAnnouncements]) {
        [self showAlertWithTitle:@"无权限" message:@"当前账号没有删除云公告权限，请联系一级权限账号在「高级管理」中开启。"];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [YXDeveloperAuth verifyFromViewController:self completion:^(BOOL success, NSString * _Nullable message) {
        YXAnnouncementEditorViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (!success) {
            NSString *msg = message ?: @"";
            if ([msg isEqualToString:@"已取消管理员登录"] || [msg isEqualToString:@"正在登录管理员账号"]) return;
            [strongSelf showAlertWithTitle:@"权限校验失败" message:msg.length ? msg : @"请重试登录管理员账号"];
            return;
        }
        if (![[YXUserAccountManager shared] canDeleteAnnouncements]) {
            [strongSelf showAlertWithTitle:@"无权限" message:@"当前账号没有删除云公告权限，请联系一级权限账号在「高级管理」中开启。"];
            return;
        }
        [strongSelf confirmDelete];
    }];
}

- (void)confirmDelete {
    NSString *title = self.announcement.title.length ? self.announcement.title : @"当前公告";
    UIAlertController *confirm = [UIAlertController alertControllerWithTitle:@"删除云公告"
                                                                     message:[NSString stringWithFormat:@"确定删除「%@」吗？删除后无法恢复。", title]
                                                              preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [confirm addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [confirm addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        [weakSelf performDelete];
    }]];
    [self presentViewController:confirm animated:YES completion:nil];
}

- (void)performDelete {
    NSString *announcementId = self.announcement.announcementId;
    self.publishButton.enabled = NO;
    self.publishButton.alpha = 0.65;
    __weak typeof(self) weakSelf = self;
    [[YXAnnouncementAdmin shared] deleteAnnouncementWithId:announcementId
                                                completion:^(BOOL success, NSData * _Nullable updatedData, NSString * _Nullable message) {
        YXAnnouncementEditorViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (!success) {
            strongSelf.publishButton.enabled = YES;
            strongSelf.publishButton.alpha = 1;
            [strongSelf showAlertWithTitle:@"删除失败" message:message ?: @"请稍后重试"];
            return;
        }
        [strongSelf finishWithData:updatedData deleted:YES];
    }];
}

@end

#pragma mark - 公告详情页

@interface YXAnnouncementDetailViewController : UIViewController
@property (nonatomic, strong) YXAnnouncement *announcement;
@property (nonatomic, copy) void (^onChanged)(NSData *updatedData);
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *authorLabel;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UILabel *bodyLabel;
@end

@implementation YXAnnouncementDetailViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"公告详情";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

    UIBarButtonItem *editItem = [[UIBarButtonItem alloc] initWithTitle:@"编辑"
                                                                 style:UIBarButtonItemStylePlain
                                                                target:self
                                                                action:@selector(onEditTapped)];
    editItem.accessibilityLabel = @"编辑当前云公告";
    self.navigationItem.rightBarButtonItem = editItem;

    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = YES;
    [self.view addSubview:scroll];

    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 20;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.3].CGColor;
    [scroll addSubview:card];

    self.titleLabel = [UILabel new];
    self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.titleLabel.font = [UIFont systemFontOfSize:24 weight:UIFontWeightBold];
    self.titleLabel.textColor = [UIColor labelColor];
    self.titleLabel.numberOfLines = 0;

    self.authorLabel = [UILabel new];
    self.authorLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.authorLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    self.authorLabel.textColor = [UIColor secondaryLabelColor];
    self.authorLabel.numberOfLines = 0;

    self.timeLabel = [UILabel new];
    self.timeLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.timeLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightRegular];
    self.timeLabel.textColor = [UIColor secondaryLabelColor];
    self.timeLabel.numberOfLines = 0;

    UIView *divider = [UIView new];
    divider.translatesAutoresizingMaskIntoConstraints = NO;
    divider.backgroundColor = [[UIColor separatorColor] colorWithAlphaComponent:0.55];

    self.bodyLabel = [UILabel new];
    self.bodyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.bodyLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    self.bodyLabel.textColor = [UIColor labelColor];
    self.bodyLabel.numberOfLines = 0;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.titleLabel, self.authorLabel, self.timeLabel, divider, self.bodyLabel]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 8;
    [stack setCustomSpacing:14 afterView:self.titleLabel];
    [stack setCustomSpacing:4 afterView:self.authorLabel];
    [stack setCustomSpacing:16 afterView:self.timeLabel];
    [stack setCustomSpacing:16 afterView:divider];
    [card addSubview:stack];

    [divider.heightAnchor constraintEqualToConstant:1].active = YES;

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [card.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:16],
        [card.leadingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.leadingAnchor constant:18],
        [card.trailingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.trailingAnchor constant:-18],
        [card.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-32],

        [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:20],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-20],
    ]];

    [self configureWithAnnouncement:self.announcement];
}

- (void)configureWithAnnouncement:(YXAnnouncement *)announcement {
    self.announcement = announcement;
    self.titleLabel.text = announcement.title;
    NSString *authorPrefix = announcement.pinned ? @"置顶公告 · 发布作者：" : @"发布作者：";
    self.authorLabel.text = [NSString stringWithFormat:@"%@%@", authorPrefix, announcement.authorsText];
    self.authorLabel.textColor = announcement.pinned ? YXAccentColor() : [UIColor secondaryLabelColor];
    self.timeLabel.text = [NSString stringWithFormat:@"发布时间：%@", announcement.displayTime];
    self.bodyLabel.text = announcement.body.length ? announcement.body : @"（无正文）";
}

- (void)showAlertWithTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)onEditTapped {
    YXUserAccountManager *manager = [YXUserAccountManager shared];
    if (manager.isLoggedIn && !manager.canEditAnnouncements) {
        [self showAlertWithTitle:@"无权限" message:@"当前账号没有编辑云公告权限，请联系一级权限账号在「高级管理」中开启。"];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [YXDeveloperAuth verifyFromViewController:self completion:^(BOOL success, NSString * _Nullable message) {
        YXAnnouncementDetailViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (!success) {
            NSString *msg = message ?: @"";
            if ([msg isEqualToString:@"已取消管理员登录"] || [msg isEqualToString:@"正在登录管理员账号"]) return;
            [strongSelf showAlertWithTitle:@"权限校验失败" message:msg.length ? msg : @"请重试登录管理员账号"];
            return;
        }
        if (![[YXUserAccountManager shared] canEditAnnouncements]) {
            [strongSelf showAlertWithTitle:@"无权限" message:@"当前账号没有编辑云公告权限，请联系一级权限账号在「高级管理」中开启。"];
            return;
        }
        [strongSelf presentEditorForAnnouncement];
    }];
}

- (void)presentEditorForAnnouncement {
    YXAnnouncementEditorViewController *editor = [YXAnnouncementEditorViewController new];
    editor.announcement = self.announcement;
    NSInteger otherPinned = 0;
    for (YXAnnouncement *a in [[YXAnnouncementsManager shared] cachedAnnouncements]) {
        if (a.pinned && ![a.announcementId isEqualToString:self.announcement.announcementId]) otherPinned++;
    }
    editor.existingPinnedCount = otherPinned;
    __weak typeof(self) weakSelf = self;
    editor.onFinished = ^(NSData *updatedData, BOOL deleted) {
        YXAnnouncementDetailViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        NSArray<YXAnnouncement *> *items = [[YXAnnouncementsManager shared] importCloudData:updatedData];
        if (strongSelf.onChanged && updatedData) strongSelf.onChanged(updatedData);
        if (deleted) {
            [strongSelf.navigationController popViewControllerAnimated:YES];
            return;
        }
        for (YXAnnouncement *a in items) {
            if ([a.announcementId isEqualToString:strongSelf.announcement.announcementId]) {
                [strongSelf configureWithAnnouncement:a];
                break;
            }
        }
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:editor];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

@end

#pragma mark - 云公告列表页

@interface YXAnnouncementsViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIRefreshControl *refreshControl;
@property (nonatomic, strong) NSArray<YXAnnouncement *> *items;
@property (nonatomic, copy) NSString *loadError;
@property (nonatomic, assign) BOOL loading;
@end

@implementation YXAnnouncementsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"云公告";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.navigationController.navigationBar.prefersLargeTitles = YES;
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 120;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    [self.tableView registerClass:[YXAnnouncementCell class] forCellReuseIdentifier:@"announcement"];
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(onRefreshPulled) forControlEvents:UIControlEventValueChanged];
    [self.tableView addSubview:self.refreshControl];

    UIBarButtonItem *addItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"plus"]
                                                                 style:UIBarButtonItemStylePlain
                                                                target:self
                                                                action:@selector(onAddTapped)];
    addItem.accessibilityLabel = @"新增云公告";
    self.navigationItem.rightBarButtonItem = addItem;

    // 先用缓存秒开，再请求云端最新公告
    self.items = [[YXAnnouncementsManager shared] cachedAnnouncements];
    [self reloadAndUpdateBackground];
    [self loadFromCloudAnimated:NO];
}

- (void)showAlertWithTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)onAddTapped {
    YXUserAccountManager *manager = [YXUserAccountManager shared];
    if (manager.isLoggedIn && !manager.canPublishAnnouncements) {
        [self showAlertWithTitle:@"无权限" message:@"当前账号没有发布云公告权限，请联系一级权限账号在「高级管理」中开启。"];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [YXDeveloperAuth verifyFromViewController:self completion:^(BOOL success, NSString * _Nullable message) {
        YXAnnouncementsViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (!success) {
            NSString *msg = message ?: @"";
            if ([msg isEqualToString:@"已取消管理员登录"] || [msg isEqualToString:@"正在登录管理员账号"]) return;
            [strongSelf showAlertWithTitle:@"权限校验失败" message:msg.length ? msg : @"请重试登录管理员账号"];
            return;
        }
        if (![[YXUserAccountManager shared] canPublishAnnouncements]) {
            [strongSelf showAlertWithTitle:@"无权限" message:@"当前账号没有发布云公告权限，请联系一级权限账号在「高级管理」中开启。"];
            return;
        }
        [strongSelf presentAnnouncementEditor];
    }];
}

- (void)presentAnnouncementEditor {
    YXAnnouncementEditorViewController *editor = [YXAnnouncementEditorViewController new];
    NSInteger pinnedCount = 0;
    for (YXAnnouncement *item in self.items) {
        if (item.pinned) pinnedCount++;
    }
    editor.existingPinnedCount = pinnedCount;
    __weak typeof(self) weakSelf = self;
    editor.onFinished = ^(NSData *updatedData, BOOL deleted) {
        YXAnnouncementsViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        NSArray<YXAnnouncement *> *items = [[YXAnnouncementsManager shared] importCloudData:updatedData];
        if (items) {
            strongSelf.items = items;
            strongSelf.loadError = nil;
            [strongSelf reloadAndUpdateBackground];
        } else {
            [strongSelf loadFromCloudAnimated:NO];
        }
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:editor];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.navigationController.navigationBar.prefersLargeTitles = YES;
}

- (void)onRefreshPulled {
    [self loadFromCloudAnimated:YES];
}

- (void)loadFromCloudAnimated:(BOOL)animated {
    if (self.loading) {
        if (animated) [self.refreshControl endRefreshing];
        return;
    }
    self.loading = YES;
    __weak typeof(self) weakSelf = self;
    [[YXAnnouncementsManager shared] fetchAnnouncementsWithCompletion:^(NSArray<YXAnnouncement *> *items, BOOL fromCache, NSString * _Nullable errorMessage) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.loading = NO;
        strongSelf.items = items ?: @[];
        strongSelf.loadError = errorMessage;
        [strongSelf.refreshControl endRefreshing];
        [strongSelf reloadAndUpdateBackground];
    }];
}

- (void)reloadAndUpdateBackground {
    [self.tableView reloadData];
    [self updateBackgroundView];
}

- (void)updateBackgroundView {
    if (self.items.count > 0) {
        if (self.loadError.length > 0) {
            UILabel *footer = [UILabel new];
            footer.frame = CGRectMake(0, 0, self.tableView.bounds.size.width, 52);
            footer.text = @"当前显示离线缓存 · 下拉可刷新";
            footer.textAlignment = NSTextAlignmentCenter;
            footer.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
            footer.textColor = [UIColor secondaryLabelColor];
            self.tableView.tableFooterView = footer;
        } else {
            self.tableView.tableFooterView = [UIView new];
        }
        self.tableView.backgroundView = nil;
        return;
    }
    self.tableView.tableFooterView = [UIView new];

    UIView *bg = [UIView new];
    UIStackView *stack = [UIStackView new];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 10;

    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:(self.loadError.length ? @"wifi.exclamationmark" : @"megaphone")]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.tintColor = [UIColor tertiaryLabelColor];
    icon.contentMode = UIViewContentModeScaleAspectFit;
    [icon.widthAnchor constraintEqualToConstant:46].active = YES;
    [icon.heightAnchor constraintEqualToConstant:46].active = YES;

    UILabel *title = [UILabel new];
    title.text = self.loadError.length ? @"公告加载失败" : @"暂无公告";
    title.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
    title.textColor = [UIColor labelColor];
    title.textAlignment = NSTextAlignmentCenter;

    UILabel *sub = [UILabel new];
    sub.text = self.loadError.length ? self.loadError : @"管理员发布云公告后会显示在这里";
    sub.font = [UIFont systemFontOfSize:14 weight:UIFontWeightRegular];
    sub.textColor = [UIColor secondaryLabelColor];
    sub.textAlignment = NSTextAlignmentCenter;
    sub.numberOfLines = 0;
    [sub.widthAnchor constraintLessThanOrEqualToConstant:260].active = YES;

    [stack addArrangedSubview:icon];
    [stack addArrangedSubview:title];
    [stack addArrangedSubview:sub];
    [stack setCustomSpacing:14 afterView:icon];

    if (self.loadError.length > 0) {
        UIButton *retry = [UIButton buttonWithType:UIButtonTypeSystem];
        [retry setTitle:@"重新加载" forState:UIControlStateNormal];
        retry.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        retry.backgroundColor = [YXAccentColor() colorWithAlphaComponent:0.12];
        retry.layer.cornerRadius = 18;
        retry.layer.cornerCurve = kCACornerCurveContinuous;
        retry.contentEdgeInsets = UIEdgeInsetsMake(8, 20, 8, 20);
        [retry addTarget:self action:@selector(onRetryTapped) forControlEvents:UIControlEventTouchUpInside];
        [stack addArrangedSubview:retry];
        [stack setCustomSpacing:16 afterView:sub];
    }

    [bg addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.centerXAnchor constraintEqualToAnchor:bg.centerXAnchor],
        [stack.centerYAnchor constraintEqualToAnchor:bg.centerYAnchor constant:-40],
        [stack.leadingAnchor constraintGreaterThanOrEqualToAnchor:bg.leadingAnchor constant:24],
        [stack.trailingAnchor constraintLessThanOrEqualToAnchor:bg.trailingAnchor constant:-24],
    ]];
    self.tableView.backgroundView = bg;
}

- (void)onRetryTapped {
    [self loadFromCloudAnimated:NO];
}

#pragma mark - UITableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.items.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    YXAnnouncementCell *cell = [tableView dequeueReusableCellWithIdentifier:@"announcement" forIndexPath:indexPath];
    [cell configureWithAnnouncement:self.items[(NSUInteger)indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row < 0 || indexPath.row >= (NSInteger)self.items.count) return;
    YXAnnouncementDetailViewController *vc = [YXAnnouncementDetailViewController new];
    vc.announcement = self.items[(NSUInteger)indexPath.row];
    __weak typeof(self) weakSelf = self;
    vc.onChanged = ^(NSData *updatedData) {
        YXAnnouncementsViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        NSArray<YXAnnouncement *> *items = [[YXAnnouncementsManager shared] importCloudData:updatedData];
        if (items) {
            strongSelf.items = items;
            strongSelf.loadError = nil;
            [strongSelf reloadAndUpdateBackground];
        } else {
            [strongSelf loadFromCloudAnimated:NO];
        }
    };
    [self.navigationController pushViewController:vc animated:YES];
}

@end