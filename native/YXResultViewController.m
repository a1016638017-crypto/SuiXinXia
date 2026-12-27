//
//  YXResultViewController.m
//  随心下 —— 解析结果页：封面 / 标题 / 各分辨率格式，点选即按默认线程数下载
//

#import "YXResultViewController.h"
#import "YXDownloadManager.h"
#import "YXUI.h"

@interface YXResultViewController () <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, strong) NSDictionary *result;
@property (nonatomic, strong) NSArray<NSDictionary *> *formats;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) NSURLSessionDataTask *coverTask;

@end

@implementation YXResultViewController

- (instancetype)initWithResult:(NSDictionary *)result {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _result = result ?: @{};
        NSArray *list = [result[@"formats"] isKindOfClass:[NSArray class]] ? result[@"formats"] : @[];
        NSMutableArray *valid = [NSMutableArray array];
        for (id item in list) {
            if ([item isKindOfClass:[NSDictionary class]] && [item[@"url"] isKindOfClass:[NSString class]]) [valid addObject:item];
        }
        _formats = valid;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"解析结果";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = 58;
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"format"];
    [self.view addSubview:self.tableView];

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"下载最高画质"
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(onDownloadBest)];
    [self buildHeader];
    [self loadCover];
}

#pragma mark - 头部

- (void)buildHeader {
    CGFloat width = UIScreen.mainScreen.bounds.size.width;
    if (width <= 0) width = 390;
    CGFloat contentWidth = width - 32;

    UIView *header = [UIView new];

    NSString *titleText = YXStringify(self.result[@"title"], @"无标题");
    NSString *uploader = YXStringify(self.result[@"uploader"], @"");
    NSString *extractor = YXStringify(self.result[@"extractor"], @"");
    NSString *thumbnail = YXStringify(self.result[@"thumbnail"], @"");

    CGFloat cursor = 8;
    if (thumbnail.length) {
        self.coverView = [[UIImageView alloc] initWithFrame:CGRectMake(16, cursor, contentWidth, 190)];
        self.coverView.contentMode = UIViewContentModeScaleAspectFill;
        self.coverView.clipsToBounds = YES;
        self.coverView.backgroundColor = [UIColor tertiarySystemFillColor];
        self.coverView.layer.cornerRadius = 16;
        self.coverView.layer.cornerCurve = kCACornerCurveContinuous;
        [header addSubview:self.coverView];
        cursor += 190 + 14;
    }

    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineBreakMode = NSLineBreakByWordWrapping;
    NSDictionary *titleAttrs = @{NSFontAttributeName: [UIFont systemFontOfSize:19 weight:UIFontWeightSemibold],
                                 NSParagraphStyleAttributeName: style};
    CGFloat titleHeight = [titleText boundingRectWithSize:CGSizeMake(contentWidth, 120)
                                                  options:NSStringDrawingUsesLineFragmentOrigin
                                               attributes:titleAttrs context:nil].size.height;
    titleHeight = MIN(MAX(ceil(titleHeight), 24), 120);
    UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, cursor, contentWidth, titleHeight)];
    titleLabel.numberOfLines = 3;
    titleLabel.font = titleAttrs[NSFontAttributeName];
    titleLabel.textColor = [UIColor labelColor];
    titleLabel.text = titleText;
    [header addSubview:titleLabel];
    cursor += titleHeight + 6;

    NSString *sub = uploader.length ? uploader : extractor;
    if (sub.length) {
        UILabel *subLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, cursor, contentWidth, 20)];
        subLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        subLabel.textColor = [UIColor secondaryLabelColor];
        subLabel.text = [NSString stringWithFormat:@"%@%@", sub, extractor.length && uploader.length ? [NSString stringWithFormat:@" · %@", extractor] : @""];
        [header addSubview:subLabel];
        cursor += 26;
    }

    UILabel *section = [[UILabel alloc] initWithFrame:CGRectMake(16, cursor + 4, contentWidth, 22)];
    section.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    section.textColor = [UIColor labelColor];
    section.text = [NSString stringWithFormat:@"选择分辨率（共 %lu 个，点选即直接下载）", (unsigned long)self.formats.count];
    [header addSubview:section];
    cursor += 36;

    header.frame = CGRectMake(0, 0, width, cursor);
    self.tableView.tableHeaderView = header;
}

- (void)loadCover {
    NSString *thumbnail = YXStringify(self.result[@"thumbnail"], @"");
    NSURL *url = thumbnail.length ? [NSURL URLWithString:thumbnail] : nil;
    if (!url || !self.coverView) return;
    NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    config.timeoutIntervalForRequest = 20;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:config];
    __weak typeof(self) weakSelf = self;
    self.coverTask = [session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        UIImage *image = data.length ? [UIImage imageWithData:data] : nil;
        [session finishTasksAndInvalidate];
        if (!image) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf) strongSelf.coverView.image = image;
        });
    }];
    [self.coverTask resume];
}

- (void)dealloc {
    [_coverTask cancel];
}

#pragma mark - UITableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.formats.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"format" forIndexPath:indexPath];
    NSDictionary *fmt = self.formats[(NSUInteger)indexPath.row];
    NSString *label = YXStringify(fmt[@"label"], @"原始画质");
    NSString *ext = YXStringify(fmt[@"ext"], @"mp4");
    long long size = [fmt[@"filesize"] isKindOfClass:[NSNumber class]] ? [fmt[@"filesize"] longLongValue] : 0;
    NSString *audioURL = YXStringify(fmt[@"audio_url"], @"");
    BOOL isHLS = [[YXStringify(fmt[@"protocol"], @"") lowercaseString] containsString:@"m3u8"];

    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    [parts addObject:label];
    [parts addObject:ext];
    if (size > 0) [parts addObject:YXFormatBytes(size)];
    if (audioURL.length) [parts addObject:@"音视频合轨"];
    if (isHLS) [parts addObject:@"HLS"];

    cell.textLabel.text = [parts componentsJoinedByString:@" · "];
    cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    cell.textLabel.adjustsFontSizeToFitWidth = YES;
    cell.textLabel.minimumScaleFactor = 0.8;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"线程数 = 同时建立的分片连接数（aria2 的 -s / -x）；纯视频轨格式会先下视频轨、再下音轨并自动合轨。下载完成的文件保存在「文件 › 我的 iPhone › 随心下」。";
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row < 0 || (NSUInteger)indexPath.row >= self.formats.count) return;
    [self pickThreadsForFormat:self.formats[(NSUInteger)indexPath.row]];
}

- (void)onDownloadBest {
    if (self.formats.count == 0) return;
    [self pickThreadsForFormat:self.formats.firstObject];
}

#pragma mark - 点击即下载 → 入队

- (void)pickThreadsForFormat:(NSDictionary *)fmt {
    // 点击即下载：不弹线程选择框，直接按「设置 › 下载 › 默认线程数」入队
    NSString *url = YXStringify(fmt[@"url"], @"");
    if (url.length == 0) return;
    NSString *label = YXStringify(fmt[@"label"], @"原始画质");
    long long size = [fmt[@"filesize"] isKindOfClass:[NSNumber class]] ? [fmt[@"filesize"] longLongValue] : 0;
    NSString *audioURL = YXStringify(fmt[@"audio_url"], @"");
    long long audioSize = [fmt[@"audio_size"] isKindOfClass:[NSNumber class]] ? [fmt[@"audio_size"] longLongValue] : 0;
    NSDictionary *headers = [fmt[@"headers"] isKindOfClass:[NSDictionary class]] ? fmt[@"headers"] : nil;
    NSDictionary *audioHeaders = [fmt[@"audio_headers"] isKindOfClass:[NSDictionary class]] ? fmt[@"audio_headers"] : nil;
    if ([fmt[@"headers"] isKindOfClass:[NSNull class]]) headers = nil;
    if ([fmt[@"audio_headers"] isKindOfClass:[NSNull class]]) audioHeaders = nil;

    NSString *fileName = [self fileNameForFormat:fmt];
    NSInteger threads = YXDefaultDownloadThreads();
    [[YXDownloadManager shared] startTaskWithURL:url
                                        fileName:fileName
                                      totalBytes:size
                                          source:@"yt-dlp"
                                         threads:threads
                                        audioURL:audioURL.length ? audioURL : nil
                                       audioSize:audioSize
                                         headers:headers
                                    audioHeaders:audioHeaders];
    YXShowToast(self, [NSString stringWithFormat:@"已加入下载：%@ · %@（默认 %ld 线程）", label, fileName, (long)threads]);
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf.navigationController popViewControllerAnimated:YES];
    });
}

- (NSString *)fileNameForFormat:(NSDictionary *)fmt {
    NSCharacterSet *illegal = [NSCharacterSet characterSetWithCharactersInString:@"/\\:*?\"<>|\n\r\t"];
    NSString *title = YXStringify(self.result[@"title"], @"video");
    NSString *base = [[title componentsSeparatedByCharactersInSet:illegal] componentsJoinedByString:@"_"];
    base = [base stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (base.length == 0) base = @"video";
    if (base.length > 60) base = [base substringToIndex:60];
    NSString *label = YXStringify(fmt[@"label"], @"原始画质");
    NSString *ext = YXStringify(fmt[@"ext"], @"mp4");
    NSString *name = [NSString stringWithFormat:@"%@_%@.%@", base, label, ext];
    return [[name componentsSeparatedByCharactersInSet:illegal] componentsJoinedByString:@"_"];
}

@end