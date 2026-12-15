#import "SGAudioPresentation.h"
#import "SGPlaybackQuality.h"
#import "Shared/Player/PlayerState.h"
#import "Core/SGLocalize.h"
#import "Core/SGPrefs.h"
#import "Shared/Lossless/SGLossless.h"
#import "SGAddonDiagnostics.h"
#import "SGAddons.h"
#import "Core/SGGlass.h"
#import "Settings/SGPageStyle.h"
#import <UIKit/UIKit.h>

static NSString *SGAddonSourceLabel(NSString *identifier) {
    NSString *name = SGAddonDiagnosticsSourceName(identifier);
    NSString *safeID = SGAddonDiagnosticsSafeSourceID(identifier);
    if ([safeID isEqual:@"common"]) return @"공통 처리";
    NSString *suffix = safeID.length > 8 ? [safeID substringFromIndex:safeID.length - 8] : safeID;
    return name.length ? [NSString stringWithFormat:@"%@ · %@", name, suffix] : [NSString stringWithFormat:@"애드온 %@", suffix];
}
static NSString *SGAddonEventText(NSDictionary *entry) {
    NSMutableArray *parts = [NSMutableArray new]; NSDictionary *details = entry[@"details"];
    NSDictionary *labels = @{@"httpStatus": @"HTTP", @"errorDomain": @"오류 종류", @"errorCode": @"오류 코드",
        @"receivedBytes": @"받은 바이트", @"expectedBytes": @"예상 바이트", @"fileBytes": @"파일 바이트",
        @"fileExists": @"파일 있음", @"growing": @"다운로드 중", @"complete": @"완료", @"cancelled": @"취소됨",
        @"timeout": @"시간 초과", @"epochChanged": @"오디오 출력 기준 변경", @"generationChanged": @"작업 취소 기준 변경", @"correlation": @"소리 일치 점수"};
    NSArray *keyOrder = @[@"httpStatus", @"errorDomain", @"errorCode", @"receivedBytes", @"expectedBytes", @"fileBytes",
        @"fileExists", @"growing", @"complete", @"cancelled", @"timeout", @"epochChanged", @"generationChanged", @"correlation"];
    for (NSString *key in keyOrder) if (details[key]) {
        id value = details[key];
        if ([key hasSuffix:@"Bytes"]) value = [NSByteCountFormatter stringFromByteCount:[value longLongValue] countStyle:NSByteCountFormatterCountStyleFile];
        else if ([value isKindOfClass:NSNumber.class] && ![key isEqual:@"errorCode"] && ![key isEqual:@"httpStatus"] && ![key isEqual:@"correlation"])
            value = [value boolValue] ? @"예" : @"아니요";
        [parts addObject:[NSString stringWithFormat:@"%@ %@", labels[key], value]];
    }
    static NSDateFormatter *formatter; static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter=[NSDateFormatter new]; formatter.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.dateFormat=@"HH:mm:ss";
    });
    return [NSString stringWithFormat:@"%@  %@ · %@ · %@%@", [formatter stringFromDate:entry[@"time"]], SGAddonSourceLabel(entry[@"source"]), entry[@"stage"], entry[@"event"],
        parts.count ? [@"\n" stringByAppendingString:[parts componentsJoinedByString:@"  "]] : @""];
}
static NSString *SGAddonSafeStatus(void) {
    NSString *status = SGAddonStatus();
    return status.length ? SGAddonDiagnosticsSafeText(status) : @"상태 정보 없음";
}
static NSString *SGAddonDiagnosticLog(void) {
    NSMutableArray *lines = [NSMutableArray arrayWithObject:[NSString stringWithFormat:@"준비 상태: %@\n%@", SGAddonStatusSummary() ?: @"알 수 없음", SGAddonSafeStatus()]];
    for (NSDictionary *entry in SGAddonDiagnosticEvents()) [lines addObject:SGAddonEventText(entry)];
    return [lines componentsJoinedByString:@"\n"];
}

@interface SGAddonDiagnosticsController : UITableViewController
@property(nonatomic, copy) NSArray<NSDictionary *> *events;
@property(nonatomic, strong) NSTimer *refreshTimer;
@end
@implementation SGAddonDiagnosticsController
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"애드온 준비 기록"; self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 68;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"닫기" style:UIBarButtonItemStylePlain target:self action:@selector(close)];
    self.navigationItem.leftBarButtonItem.accessibilityLabel = @"닫기";
    self.navigationItem.prompt = @"1초마다 자동 갱신";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"복사" style:UIBarButtonItemStylePlain target:self action:@selector(copyLog)];
    [self refresh];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self refresh]; }
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated]; [self refresh];
    [self.refreshTimer invalidate];
    self.refreshTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self selector:@selector(refresh) userInfo:nil repeats:YES];
}
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [self.refreshTimer invalidate]; self.refreshTimer = nil; }
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)refresh { self.events = SGAddonDiagnosticEvents().reverseObjectEnumerator.allObjects; [self.tableView reloadData]; }
- (void)copyLog {
    UIPasteboard.generalPasteboard.string = SGAddonDiagnosticLog();
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"복사했습니다" message:@"민감한 주소와 파일 경로를 제외한 준비 기록을 복사했습니다." preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"확인" style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert); [self presentViewController:alert animated:YES completion:nil];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section == 0 ? 1 : MAX(1, self.events.count); }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return section == 0 ? @"현재 준비 상태" : @"최근 이벤트"; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"diagnostic"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"diagnostic"];
    cell.selectionStyle = UITableViewCellSelectionStyleNone; cell.textLabel.numberOfLines = 0; cell.detailTextLabel.numberOfLines = 0;
    if (indexPath.section == 0) { cell.textLabel.text = SGAddonStatusSummary() ?: @"알 수 없음"; cell.detailTextLabel.text = SGAddonSafeStatus(); }
    else if (!self.events.count) { cell.textLabel.text = @"기록된 이벤트가 없습니다"; cell.detailTextLabel.text = @"음원을 준비하면 기록이 자동으로 표시됩니다."; }
    else { NSDictionary *entry = self.events[(NSUInteger)indexPath.row]; cell.textLabel.text = SGAddonEventText(entry); cell.detailTextLabel.text = nil; }
    return cell;
}
@end

void SGShowAddonPreparationDetails(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:[SGAddonDiagnosticsController new]];
        navigation.modalPresentationStyle = UIModalPresentationPageSheet;
        SGPresentDark(navigation);
        UIViewController *owner = SGTopController();
        if (owner && owner.viewIfLoaded.window) [owner presentViewController:navigation animated:YES completion:nil];
    });
}

// Condense only the current player's view. The settings log keeps each original event.
static NSString *SGCurrentSourceStatus(NSDictionary *event, BOOL selectedElsewhere) {
<<<<<<< HEAD
    if (!event) return SGL(@"player.audio_quality.source_status.waiting", @"Waiting");
    NSString *stage = event[@"stage"], *message = event[@"event"];
    NSDictionary *details = event[@"details"];
    NSInteger http = [details[@"httpStatus"] integerValue];
    if ([details[@"timeout"] boolValue] || [message containsString:@"시간 초과"])
        return SGL(@"player.audio_quality.source_status.timeout", @"Timed out");
    if (http == 429 || [message containsString:@"재시도 대기"])
        return SGL(@"player.audio_quality.source_status.rate_limited", @"Rate limited");
    if (http == 401 || http == 403)
        return SGL(@"player.audio_quality.source_status.auth", @"Access denied");
    if ([details[@"cancelled"] boolValue] || [message containsString:@"취소"] || [message containsString:@"중단"])
        return SGL(@"player.audio_quality.source_status.cancelled", @"Cancelled");
    if ([message containsString:@"후보 없음"])
        return SGL(@"player.audio_quality.source_status.no_match", @"No match");
    if (http >= 400 || [message containsString:@"실패"] || [message containsString:@"미달"] ||
        [message containsString:@"못"] || [message containsString:@"차단"] ||
        [message containsString:@"지원하지"] || [message containsString:@"유효기간이 지남"])
        return SGL(@"player.audio_quality.source_status.failed", @"Unavailable");
    // Once another source has been selected, an old progress event is no longer a live status.
    if (selectedElsewhere)
        return SGL(@"player.audio_quality.source_status.not_selected", @"Not selected");
    if ([message containsString:@"소리 비교 성공"])
        return SGL(@"player.audio_quality.source_status.aligned", @"Aligned");
    if ([stage isEqualToString:@"정렬 진행"] || [stage isEqualToString:@"정렬"])
        return SGL(@"player.audio_quality.source_status.aligning", @"Aligning");
    if ([message containsString:@"선택 완료"] || [message containsString:@"형식 확인 완료"] ||
        [stage isEqualToString:@"준비 결과"])
        return SGL(@"player.audio_quality.source_status.ready", @"Ready");
    if ([stage containsString:@"다운로드"] || [message containsString:@"다운로드 계속"]) {
        if ([message isEqualToString:@"응답 수신 완료"])
            return SGL(@"player.audio_quality.source_status.verifying", @"Verifying");
        return SGL(@"player.audio_quality.source_status.downloading", @"Downloading");
    }
    return SGL(@"player.audio_quality.source_status.searching", @"Searching");
=======
    if (!event) return @"대기 중";
    NSString *stage = event[@"stage"], *message = event[@"event"];
    NSDictionary *details = event[@"details"];
    NSInteger http = [details[@"httpStatus"] integerValue];
    if ([details[@"timeout"] boolValue] || [message containsString:@"시간 초과"]) return @"시간 초과";
    if (http == 429 || [message containsString:@"재시도 대기"]) return @"요청 제한";
    if (http == 401 || http == 403) return @"접근 거부";
    if ([details[@"cancelled"] boolValue] || [message containsString:@"취소"] || [message containsString:@"중단"]) return @"취소됨";
    if ([message containsString:@"일치하는 녹음이 없습니다"] || [message containsString:@"ISRC가 일치"] || [message containsString:@"후보 없음"])
        return @"일치 곡 없음";
    if ([message containsString:@"지원하지 않는 코덱"] || [message containsString:@"지원하지 않는 스트림"] || [message containsString:@"암호화"])
        return @"형식 미지원";
    if ([message containsString:@"JSON 객체가 아님"]) return @"응답 형식 오류";
    if ([message containsString:@"파일에 저장하지 못함"]) return @"파일 저장 실패";
    if (http >= 500) return @"서버 오류";
    if (http >= 400) return @"요청 실패";
    if ([details[@"errorCode"] respondsToSelector:@selector(integerValue)])
        return [details[@"receivedBytes"] unsignedLongLongValue] > 0 ? @"응답 불완전" : @"응답 없음";
    // Once another source has been selected, an old progress event is no longer a live status.
    if (selectedElsewhere)
        return @"다른 소스 사용 중";
    if ([message containsString:@"소리 비교 성공"])
        return @"재생 준비 완료";
    if ([stage isEqualToString:@"정렬 진행"] || [stage isEqualToString:@"정렬"])
        return @"재생 확인 중";
    if ([message containsString:@"선택 완료"] || [message containsString:@"형식 확인 완료"] ||
        [stage isEqualToString:@"준비 결과"])
        return @"준비 완료";
    if ([stage containsString:@"다운로드"] || [message containsString:@"다운로드 계속"]) {
        if ([message isEqualToString:@"응답 수신 완료"])
            return @"응답 확인 중";
        return @"다운로드 중";
    }
    if ([message containsString:@"요청 실패"] || [message containsString:@"연결 실패"]) return @"응답 없음";
    return @"곡 검색 중";
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
}

@interface SGCurrentAddonPreparationController : UITableViewController
@property (nonatomic, copy) NSArray<NSDictionary *> *sections;
@property (nonatomic, strong) NSTimer *refreshTimer;
@end

@implementation SGCurrentAddonPreparationController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGL(@"player.audio_quality.preparation", @"View Audio Source Details");
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 56;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(close)];
    [self refresh];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self refresh];
    [self.refreshTimer invalidate];
    __weak typeof(self) weakSelf = self;
    self.refreshTimer = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
        if (weakSelf) [weakSelf refresh];
        else [timer invalidate];
    }];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.refreshTimer invalidate];
    self.refreshTimer = nil;
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

static BOOL SGCanRetryCurrentAddonTrack(NSString *uri) {
    return [uri hasPrefix:@"spotify:track:"] && !SGPlayerPlaybackIsRemote() &&
        SGFlag(SGKeyLossless, NO) && SGFlag(SGKeyAddons, NO) &&
        SGAddonAllowsCurrentLookup() && SGAddonEnabledSources().count > 0;
}

- (void)refresh {
    SPTPlayerState *state = SGPlayerState();
    SPTPlayerTrack *track = state.track;
    NSString *uri = SGURIString(track.URI);
    NSString *title = track.trackTitle.length ? track.trackTitle : SGL(@"player.audio_quality.no_current_track", @"No current song");
    NSString *status = SGAddonStatusSummaryForTrack(uri) ?: SGL(@"player.audio_quality.no_preparation", @"Waiting for preparation");
    if (uri.length && state.isPlaying && !state.isPaused && !SGPlayerPlaybackIsRemote()) {
        NSString *source = SGPlaybackQualityInfo()[@"source"];
        if (source.length) status = [NSString stringWithFormat:@"%@ · %@", status, source];
    }
    NSMutableArray *sections = [NSMutableArray arrayWithObject:@{
        @"title": SGL(@"player.audio_quality.current_preparation", @"Current song"),
        @"rows": @[@{@"title": title, @"subtitle": status}]
    }];

    NSMutableDictionary<NSString *, NSDictionary *> *latest = [NSMutableDictionary new];
    for (NSDictionary *event in SGAddonDiagnosticEventsForTrack(uri)) {
        NSString *source = event[@"source"];
        if (![source isEqualToString:@"common"]) latest[source] = event;
    }
    NSDictionary *media = SGAddonMediaInfo();
    NSString *activeSource = nil;
    if ([media[@"trackURI"] isEqualToString:uri] && media[@"sourceID"]) {
        activeSource = SGAddonDiagnosticsSafeSourceID(media[@"sourceID"]);
    }
    if ([activeSource isEqualToString:@"common"]) activeSource = nil;
    BOOL rendering = activeSource && [SGPlaybackQualityInfo()[@"external"] boolValue];
    NSMutableArray *sourceRows = [NSMutableArray new];
    for (NSDictionary *source in SGAddonSources()) {
        NSString *identifier = SGAddonDiagnosticsSafeSourceID(source[@"id"]);
        NSString *name = SGAddonDiagnosticsSourceName(identifier);
        if (!name.length && [source[@"name"] length]) name = SGAddonDiagnosticsSafeText(source[@"name"]);
        if (!name.length) name = SGAddonSourceLabel(identifier);
        NSString *currentStatus = nil;
        if (rendering && [identifier isEqualToString:activeSource])
            currentStatus = SGL(@"player.audio_quality.source_status.playing", @"Playing");
        else if ([source[@"enabled"] isEqual:@NO])
            currentStatus = SGL(@"common.off", @"Off");
        else if ([identifier isEqualToString:activeSource])
            currentStatus = SGAddonStatusSummaryForTrack(uri);
        if (!currentStatus) {
            BOOL selectedElsewhere = activeSource.length && ![identifier isEqualToString:activeSource];
            currentStatus = SGCurrentSourceStatus(latest[identifier], selectedElsewhere);
        }
        [sourceRows addObject:@{@"title": name, @"subtitle": currentStatus}];
    }
    if (sourceRows.count == 0) {
        [sourceRows addObject:@{
            @"title": SGL(@"player.audio_quality.no_sources", @"No addon sources"),
            @"subtitle": @""
        }];
    }
    [sections addObject:@{@"title": SGL(@"settings.audio_sources.sources.title", @"Sources"), @"rows": sourceRows}];
<<<<<<< HEAD
    [sections addObject:@{@"title": @"", @"rows": @[@{
        @"title": SGL(@"player.audio_quality.retry_current", @"Retry current song"),
        @"subtitle": @"",
        @"retry": @(SGCanRetryCurrentAddonTrack(uri))
    }]}];
=======
    [sections addObject:@{@"title": @"", @"rows": @[
        @{
            @"title": SGL(@"player.audio_quality.retry_current", @"Retry current song"),
            @"subtitle": @"",
            @"retry": @(SGCanRetryCurrentAddonTrack(uri))
        },
        @{@"title": @"준비 상태 및 로그", @"action": @"diagnostics"},
        @{@"title": @"상세 재생 정보", @"action": @"playback"},
        @{@"title": @"음원 소스 관리", @"action": @"sources"}
    ]}];
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
    if ([self.sections isEqualToArray:sections]) return;
    self.sections = sections;
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return [self.sections[(NSUInteger)section][@"rows"] count];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return self.sections[(NSUInteger)section][@"title"];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSArray *rows = self.sections[(NSUInteger)indexPath.section][@"rows"];
    NSDictionary *row = rows[(NSUInteger)indexPath.row];
    BOOL retryRow = row[@"retry"] != nil;
<<<<<<< HEAD
    BOOL sourceRow = indexPath.section != 0 && !retryRow;
    NSString *cellID = retryRow ? @"retry-current-addon" : sourceRow ? @"source-status" : @"track-preparation";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        UITableViewCellStyle style = retryRow ? UITableViewCellStyleDefault :
=======
    BOOL actionRow = row[@"action"] != nil;
    BOOL sourceRow = indexPath.section != 0 && !retryRow && !actionRow;
    NSString *cellID = retryRow ? @"retry-current-addon" : actionRow ? @"source-action" : sourceRow ? @"source-status" : @"track-preparation";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        UITableViewCellStyle style = (retryRow || actionRow) ? UITableViewCellStyleDefault :
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
            sourceRow ? UITableViewCellStyleValue1 : UITableViewCellStyleSubtitle;
        cell = [[UITableViewCell alloc] initWithStyle:style reuseIdentifier:cellID];
    }
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.textLabel.numberOfLines = sourceRow ? 1 : 0;
    cell.textLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.numberOfLines = sourceRow ? 1 : 0;
    cell.detailTextLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.textLabel.text = row[@"title"];
    cell.detailTextLabel.text = row[@"subtitle"];
<<<<<<< HEAD
    if (retryRow) {
        BOOL enabled = [row[@"retry"] boolValue];
        cell.textLabel.textColor = enabled ? self.view.tintColor : UIColor.tertiaryLabelColor;
        cell.selectionStyle = enabled ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
        cell.accessibilityTraits = UIAccessibilityTraitButton | (enabled ? 0 : UIAccessibilityTraitNotEnabled);
        cell.accessibilityIdentifier = @"retrine.lossless.retry-current";
=======
    if (retryRow || actionRow) {
        BOOL enabled = [row[@"retry"] boolValue];
        cell.textLabel.textColor = actionRow || enabled ? self.view.tintColor : UIColor.tertiaryLabelColor;
        cell.selectionStyle = actionRow || enabled ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
        cell.accessibilityTraits = UIAccessibilityTraitButton | ((actionRow || enabled) ? 0 : UIAccessibilityTraitNotEnabled);
        cell.accessibilityIdentifier = actionRow ? [@"retrine.lossless." stringByAppendingString:row[@"action"]] : @"retrine.lossless.retry-current";
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *row = self.sections[(NSUInteger)indexPath.section][@"rows"][(NSUInteger)indexPath.row];
<<<<<<< HEAD
=======
    if ([row[@"action"] isEqualToString:@"diagnostics"]) { SGShowAddonPreparationDetails(); return; }
    if ([row[@"action"] isEqualToString:@"playback"]) { SGShowPlaybackDetails(); return; }
    if ([row[@"action"] isEqualToString:@"sources"]) { SGShowAudioController(SGAudioSourcesPage()); return; }
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
    if (![row[@"retry"] boolValue]) return;
    if (!SGCanRetryCurrentAddonTrack(SGURIString(SGPlayerState().track.URI))) return;
    SGAddonRetryCurrentTrack();
    [self refresh];
}

@end

void SGShowCurrentAddonPreparation(void) {
    SGCurrentAddonPreparationController *page = [[SGCurrentAddonPreparationController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:page];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    SGShowAudioController(navigation);
}
