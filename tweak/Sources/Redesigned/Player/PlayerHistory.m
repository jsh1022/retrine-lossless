// History extends Spotify's existing queue. Use its own row renderer/current-track
// layout when recognized, with a UIKit history header for other versions.
// The table data source, upcoming rows, editing and transport stay Spotify's.
#import "PlayerHistory.h"
#import "PlayerHistoryRows.h"
#import "Core/SGCore.h"
#import "Shared/Player/PlayerState.h"
#import "Player.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <stdatomic.h>

static const NSUInteger kHistoryLimit = 25, kInitiallyVisibleHistoryRows = 2;
static char kHistoryAdapter;
static atomic_uint_fast64_t sgr_historyCommands;
static _Thread_local BOOL sgr_historyOwnCommand;

static BOOL historyEnabled(void) {
    return SGRedesignedUI() && SGRPlayerQueueStyle() == SGRPlayerQueueStyleSpotify &&
        SGFlag(SGRKeyPlayerHistory, YES);
}

void SGRPlayerHistoryTransportCommand(void) {
    if (!sgr_historyOwnCommand) atomic_fetch_add(&sgr_historyCommands, 1);
}

// Same SPTask callbacks used by Shared/AlbumQueue; supported in 9.1.90.
@protocol SGRHistoryTask <NSObject>
- (id)addCallback:(void (^)(id))callback on:(dispatch_queue_t)queue;
- (id)addErrorCallback:(void (^)(NSError *))callback on:(dispatch_queue_t)queue;
@end

@interface SPTPlayerTrack (SGRHistoryQueueItem)
- (NSString *)UID;
- (instancetype)initWithURI:(NSURL *)uri albumURI:(NSURL *)album artistURI:(NSURL *)artist andUID:(NSString *)uid;
@end
@interface SGRHistoryQueueWrapper : NSObject
- (instancetype)initWithPlayer:(id)player;
- (id)queueTrackPlayNext:(SPTPlayerTrack *)track;
@end

BOOL SGRPlayerCanReplaySpotifyHistoryTrack(SPTPlayerTrack *track) {
    if (!historyEnabled() || !SGURIString(track.URI).length || !SGURIString(SGPlayerState().track.URI).length) return NO;
    Class wrapper = objc_getClass("SPTPlayerQueueWrapperImpl"), trackClass = objc_getClass("SPTPlayerTrack");
    return [wrapper instancesRespondToSelector:@selector(initWithPlayer:)] &&
        [wrapper instancesRespondToSelector:@selector(queueTrackPlayNext:)] &&
        [trackClass instancesRespondToSelector:@selector(initWithURI:albumURI:artistURI:andUID:)] &&
        [SGPlayer() respondsToSelector:@selector(skipToNextTrackWithOptions:)];
}

static NSString *trackUID(SPTPlayerTrack *track) {
    id uid = [track respondsToSelector:@selector(UID)] ? track.UID : nil;
    return [uid isKindOfClass:NSString.class] ? uid : @"";
}
static NSArray *playbackIdentity(SPTPlayerState *state) {
    return @[SGURIString(state.contextURI) ?: @"", SGURIString(state.track.URI) ?: @"", trackUID(state.track)];
}

static NSArray<SPTPlayerTrack *> *historyTracks(NSArray *source) {
    if (![source isKindOfClass:NSArray.class]) return @[];
    NSMutableArray *tracks = [NSMutableArray array];
    Class trackClass = objc_getClass("SPTPlayerTrack");
    for (id track in source) {
        if (trackClass && [track isKindOfClass:trackClass]) [tracks addObject:track];
    }
    // Native prevTracks/reverse are chronological: keep the newest suffix.
    return tracks.count > kHistoryLimit ? [tracks subarrayWithRange:NSMakeRange(tracks.count - kHistoryLimit, kHistoryLimit)] : tracks;
}
static NSURL *artwork(SPTPlayerTrack *track) {
    NSDictionary *metadata = [track.metadata isKindOfClass:NSDictionary.class] ? track.metadata : nil;
    for (NSString *key in @[@"image_xlarge_url", @"image_large_url", @"image_url"]) {
        NSString *url = metadata[key];
        if ([url isKindOfClass:NSString.class] && url.length) return [NSURL URLWithString:url];
    }
    return nil;
}
static NSArray *historyIdentity(SPTPlayerState *state, NSArray<SPTPlayerTrack *> *tracks) {
    NSMutableArray *identity = [NSMutableArray arrayWithArray:playbackIdentity(state)];
    // A repeated recording still has its own native queue occurrence.
    for (SPTPlayerTrack *track in tracks) {
        [identity addObject:@[SGURIString(track.URI) ?: @"", trackUID(track), track.trackTitle ?: @"", track.artistName ?: @"", artwork(track).absoluteString ?: @""]];
    }
    return identity;
}
static UITableView *queueTable(UIView *view) {
    if (view.hidden || view.alpha <= .01) return nil;
    if ([view isKindOfClass:UITableView.class]) return (UITableView *)view;
    for (UIView *child in view.subviews) {
        UITableView *table = queueTable(child);
        if (table) return table;
    }
    return nil;
}

static UIView *fallbackHistoryRow(SPTPlayerTrack *track) {
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.text = track.trackTitle ?: @"제목 없음";
    content.secondaryText = track.artistName ?: @"";
    content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    content.textProperties.numberOfLines = 1;
    content.secondaryTextProperties.numberOfLines = 1;
    return [[UIListContentView alloc] initWithConfiguration:content];
}

@interface SGRHistoryHeader : UIView
@property(nonatomic, copy) NSArray<UIView *> *rows;
// Native components own their views' behavior; retain them along with the row views.
@property(nonatomic, copy) NSArray<SGRNativeHistoryRow *> *nativeRows;
@property(nonatomic, strong) UIView *current, *trailingHeader;
@property(nonatomic, strong) UILabel *caption;
@property(nonatomic) CGFloat rowHeight, topGap, trailingHeight;
- (CGFloat)requiredHeight;
@end
@implementation SGRHistoryHeader
- (CGFloat)requiredHeight {
    return self.topGap + self.rows.count * self.rowHeight +
        (self.current ? self.rowHeight : self.trailingHeight);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, y = self.topGap;
    self.caption.frame = CGRectMake(16, 0, MAX(0, width - 32), self.topGap);
    for (UIView *row in self.rows) {
        row.frame = CGRectMake(0, y, width, self.rowHeight);
        y += self.rowHeight;
    }
    self.current.frame = CGRectMake(0, y, width, self.rowHeight);
    self.trailingHeader.frame = CGRectMake(0, y, width, self.trailingHeight);
}
@end

@interface SGRQueueHistory : NSObject <SGPlayerStateObserver>
@property(nonatomic, weak) UIViewController *controller;
@property(nonatomic) BOOL nativePresentation;
- (void)beginReplayTrack:(SPTPlayerTrack *)track;
@property(nonatomic, strong) UITableView *table;
@property(nonatomic, strong) UIStackView *originalStack;
@property(nonatomic, strong) SGRHistoryHeader *header;
@property(nonatomic) NSUInteger originalIndex;
@property(nonatomic) BOOL originalTranslates;
@property(nonatomic) UIViewAutoresizing originalMask;
@property(nonatomic) CGRect originalHeaderFrame;
@property(nonatomic) UIViewAutoresizing originalHeaderMask;
@property(nonatomic) BOOL originalHeaderTranslates;
@property(nonatomic, copy) NSArray<SPTPlayerTrack *> *tracks;
@property(nonatomic, copy) NSArray *identity;
@property(nonatomic, copy) NSArray *fullHistory, *fullHistoryIdentity, *queriedHistoryIdentity;
@property(nonatomic, strong) id historyFetch;
@property(nonatomic) NSUInteger historyFetchSerial;
- (void)requestHistory;
@property(nonatomic) BOOL changingLayout;
@property(nonatomic) CFTimeInterval pinDeadline;
- (BOOL)pinToCurrentIfNeeded;
@property(nonatomic) BOOL warned;
@property(nonatomic, strong) id replayTask;
@property(nonatomic, strong) id replayWrapper;
@property(nonatomic, copy) NSString *replayTargetURI;
@property(nonatomic, copy) NSArray *replayOriginIdentity;
@property(nonatomic) NSUInteger replaySerial;
@property(nonatomic) BOOL replayWaitingForState;
@property(nonatomic) uint64_t replayCommandEpoch;
- (void)finishReplay:(NSString *)error;
- (void)replayTimedOut:(NSNumber *)serial;
- (void)watchReplayTask:(id)task serial:(NSUInteger)serial done:(void (^)(void))done;
- (void)refresh:(SPTPlayerState *)state;
- (void)layout;
- (void)restore;
@end

@implementation SGRQueueHistory
- (void)requestHistory {
    if (!historyEnabled() || !self.controller.viewIfLoaded.window) return;
    NSArray *origin = playbackIdentity(SGPlayerState());
    if ([origin isEqual:self.queriedHistoryIdentity]) return;
    id player = SGPlayer();
    SEL selector = NSSelectorFromString(@"getQueueWithCallback:");
    NSMethodSignature *signature = [player methodSignatureForSelector:selector];
    if (![player respondsToSelector:selector] || signature.numberOfArguments != 3 || signature.methodReturnType[0] != '@') return;
    self.queriedHistoryIdentity = origin;
    NSUInteger serial = ++self.historyFetchSerial;
    __weak SGRQueueHistory *weakSelf = self;
    id (^received)(id) = ^id(id queue) {
        NSArray *previous = [queue respondsToSelector:NSSelectorFromString(@"prevTracks")] ? [queue valueForKey:@"prevTracks"] : nil;
        NSArray *snapshot = [previous isKindOfClass:NSArray.class] ? [previous copy] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRQueueHistory *history = weakSelf;
            if (!history || serial != history.historyFetchSerial || ![origin isEqual:playbackIdentity(SGPlayerState())] || !historyEnabled()) return;
            history.historyFetch = nil;
            if (!snapshot) return;
            history.fullHistory = snapshot;
            history.fullHistoryIdentity = origin;
            [history refresh:SGPlayerState()];
        });
        return nil;
    };
    // This API returns a cancellation token, not an SPTask. Its single argument
    // callback supplies the complete native queue, unlike state.reverse's 2-item window.
    self.historyFetch = ((id (*)(id, SEL, id))objc_msgSend)(player, selector, received);
}
- (void)unavailable {
    if (self.warned) return;
    self.warned = YES;
    SGLog(@"queue history: native queue renderer/layout unavailable; original queue kept");
}
- (void)playerStateDidChange:(SPTPlayerState *)state {}
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (!historyEnabled()) { [self finishReplay:nil]; [self restore]; return; }
    if (self.replayTargetURI && self.replayCommandEpoch != atomic_load(&sgr_historyCommands)) {
        [self finishReplay:nil];
    } else if (self.replayTargetURI) {
        NSArray *current = playbackIdentity(state);
        BOOL newOccurrence = ![current[1] isEqual:self.replayOriginIdentity[1]] ||
            ([current[2] length] && ![current[2] isEqual:self.replayOriginIdentity[2]]);
        if (self.replayWaitingForState && [current[1] isEqual:self.replayTargetURI] && newOccurrence) {
            SGLog(@"queue history: replay confirmed by player state");
            [self finishReplay:nil];
        } else if (![current isEqual:self.replayOriginIdentity]) {
            SGLog(@"queue history: state identity changed %@ -> %@", self.replayOriginIdentity, current);
            // A user/remote track change supersedes a pending enqueue. Never skip
            // the new song when that old request eventually completes.
            [self finishReplay:nil];
        }
    }
    if (!self.nativePresentation) return;
    [self requestHistory];
    // Rebind command targets on every report; redraw only when the history changes.
    [self refresh:state];
}
- (void)refresh:(SPTPlayerState *)state {
    if (self.changingLayout) return;
    if (!historyEnabled()) {
        [self finishReplay:nil];
        [self restore]; self.tracks = @[]; self.identity = nil; return;
    }
    NSArray *reported = historyTracks(state.reverse);
    NSArray *fetched = [self.fullHistoryIdentity isEqual:playbackIdentity(state)] ? historyTracks(self.fullHistory) : @[];
    // An empty or shorter queue callback must not erase useful player-reported history.
    NSArray *tracks = fetched.count >= reported.count ? fetched : reported;
    NSArray *identity = historyIdentity(state, tracks);
    self.tracks = tracks;
    if (!tracks.count) {
        [self restore]; self.identity = identity; return;
    }
    UIViewController *controller = self.controller;
    if (!controller.isViewLoaded || !controller.view.window) return;
    if (self.header && self.table.tableHeaderView != self.header) [self restore];
    if (self.header && [identity isEqual:self.identity]) { [self layout]; return; }

    UITableView *table = self.table ?: queueTable(controller.view);
    if (!table) { [self unavailable]; return; }
    UIView *existing = self.header ? self.header.trailingHeader : table.tableHeaderView;
    UIView *current = self.header ? self.header.current : [SGRNativeHistoryRenderer currentTrackContainerOf:controller];
    UIStackView *stack = [current.superview isKindOfClass:UIStackView.class] ? (UIStackView *)current.superview : nil;
    BOOL moveCurrent = !self.header && !existing && current && !CGRectIsEmpty(current.bounds) &&
        [stack.arrangedSubviews containsObject:current];

    NSMutableArray<UIView *> *rows = [NSMutableArray arrayWithCapacity:tracks.count];
    NSMutableArray<SGRNativeHistoryRow *> *nativeRows = [NSMutableArray arrayWithCapacity:tracks.count];
    BOOL tryNative = YES;
    for (NSUInteger index = 0; index < tracks.count; index++) {
        SPTPlayerTrack *track = tracks[index];
        SGRNativeHistoryRow *native = tryNative ? [SGRNativeHistoryRenderer rowInController:controller
            title:track.trackTitle ?: @"제목 없음" subtitle:track.artistName ?: @"" artwork:artwork(track)] : nil;
        if (native) [nativeRows addObject:native];
        else tryNative = NO; // One queue has one renderer shape; don't probe it repeatedly.
        UIView *row = native.view ?: fallbackHistoryRow(track);
        row.tag = (NSInteger)index;
        row.accessibilityHint = @"이 곡 다시 재생";
        row.accessibilityTraits |= UIAccessibilityTraitButton;
        row.userInteractionEnabled = YES;
        [row addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(replay:)]];
        [rows addObject:row];
    }

    self.changingLayout = YES;
    BOOL first = self.header == nil;
    CGFloat previousHeight = self.header.frame.size.height;
    CGPoint oldOffset = table.contentOffset;
    [UIView performWithoutAnimation:^{
        if (first) {
            self.table = table;
            self.header = [SGRHistoryHeader new];
            self.header.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
            if (moveCurrent) {
                self.originalStack = stack;
                self.originalIndex = [stack.arrangedSubviews indexOfObject:current];
                self.originalTranslates = current.translatesAutoresizingMaskIntoConstraints;
                self.originalMask = current.autoresizingMask;
                self.header.current = current;
                self.header.rowHeight = MAX(1, current.bounds.size.height);
                self.header.topGap = MAX(0, stack.spacing);
                [stack removeArrangedSubview:current];
                [current removeFromSuperview];
                current.translatesAutoresizingMaskIntoConstraints = YES;
                current.autoresizingMask = UIViewAutoresizingFlexibleWidth;
                [self.header addSubview:current];
            } else {
                self.header.rowHeight = 56;
                if (existing) {
                    // Preserve Spotify's existing table header without touching its data source.
                    self.originalHeaderFrame = existing.frame;
                    self.originalHeaderMask = existing.autoresizingMask;
                    self.originalHeaderTranslates = existing.translatesAutoresizingMaskIntoConstraints;
                    self.header.trailingHeader = existing;
                    self.header.trailingHeight = CGRectGetHeight(existing.frame);
                    table.tableHeaderView = nil;
                    existing.translatesAutoresizingMaskIntoConstraints = YES;
                    existing.autoresizingMask = UIViewAutoresizingFlexibleWidth;
                    [self.header addSubview:existing];
                }
            }
            if (!moveCurrent || nativeRows.count < rows.count) {
                self.header.topGap = MAX(28, self.header.topGap);
                UILabel *caption = [UILabel new];
                caption.text = SGL(@"settings.player.queue.history", @"History");
                caption.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
                caption.textColor = UIColor.secondaryLabelColor;
                caption.isAccessibilityElement = YES;
                caption.accessibilityTraits = UIAccessibilityTraitHeader;
                self.header.caption = caption;
                [self.header addSubview:caption];
            }
        }
        for (UIView *row in self.header.rows) [row removeFromSuperview];
        self.header.rows = rows;
        self.header.nativeRows = nativeRows;
        for (UIView *row in rows) {
            row.translatesAutoresizingMaskIntoConstraints = YES;
            row.autoresizingMask = UIViewAutoresizingFlexibleWidth;
            [self.header addSubview:row];
        }
        CGFloat height = self.header.requiredHeight;
        self.header.frame = CGRectMake(0, 0, table.bounds.size.width, height);
        [self.header setNeedsLayout]; [self.header layoutIfNeeded];
        table.tableHeaderView = self.header;
        self.identity = identity;
        [controller.view setNeedsLayout]; [controller.view layoutIfNeeded];
        // Show the two nearest previous tracks on entry. Older rows remain above,
        // in this same table's scroll, without an extra screen or a nested list.
        if (first) self.pinDeadline = CACurrentMediaTime() + 1.5;
        if (![self pinToCurrentIfNeeded]) {
            CGFloat offset = oldOffset.y + height - previousHeight;
            CGFloat maxOffset = MAX(-table.adjustedContentInset.top, table.contentSize.height - table.bounds.size.height + table.adjustedContentInset.bottom);
            table.contentOffset = CGPointMake(oldOffset.x, MIN(maxOffset, MAX(-table.adjustedContentInset.top, offset)));
        }
    }];
    self.changingLayout = NO;
}
- (BOOL)pinToCurrentIfNeeded {
    UITableView *table = self.table;
    if (!table || !self.header || CACurrentMediaTime() > self.pinDeadline) return NO;
    if (table.isTracking || table.isDragging || table.isDecelerating) return NO;
    CGFloat inset = table.adjustedContentInset.top;
    NSUInteger count = self.header.rows.count;
    NSUInteger hidden = count > kInitiallyVisibleHistoryRows ? count - kInitiallyVisibleHistoryRows : 0;
    CGFloat y = hidden ? self.header.topGap + hidden * self.header.rowHeight : 0;
    CGFloat maxOffset = MAX(-inset, table.contentSize.height - table.bounds.size.height + table.adjustedContentInset.bottom);
    table.contentOffset = CGPointMake(table.contentOffset.x, MIN(maxOffset, MAX(-inset, y - inset)));
    return YES;
}
- (void)layout {
    if (self.changingLayout || !self.header) return;
    if (!historyEnabled()) { [self finishReplay:nil]; [self restore]; return; }
    if (self.table.tableHeaderView != self.header) { [self restore]; return; }
    CGFloat width = self.table.bounds.size.width;
    CGFloat rowHeight = self.header.rowHeight;
    if (self.header.current) {
        CGSize fitting = [self.header.current systemLayoutSizeFittingSize:CGSizeMake(width, UILayoutFittingCompressedSize.height)
                                          withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
        if (fitting.height > 0) rowHeight = fitting.height;
    }
    CGFloat height = self.header.requiredHeight +
        (rowHeight - self.header.rowHeight) * (self.header.rows.count + (self.header.current ? 1 : 0));
    if (fabs(self.header.frame.size.width - width) < 0.5 && fabs(self.header.frame.size.height - height) < 0.5) return;
    self.changingLayout = YES;
    self.header.rowHeight = rowHeight;
    self.header.frame = CGRectMake(0, 0, width, height);
    [self.header setNeedsLayout];
    self.table.tableHeaderView = self.header;
    self.changingLayout = NO;
}
- (void)restore {
    if (!self.header || self.changingLayout) return;
    self.changingLayout = YES;
    [UIView performWithoutAnimation:^{
        UIView *current = self.header.current;
        if (current.superview == self.header) {
            [current removeFromSuperview];
            current.translatesAutoresizingMaskIntoConstraints = self.originalTranslates;
            current.autoresizingMask = self.originalMask;
            [self.originalStack insertArrangedSubview:current atIndex:MIN(self.originalIndex, self.originalStack.arrangedSubviews.count)];
        }
        UIView *existing = self.header.trailingHeader;
        if (existing.superview == self.header) {
            [existing removeFromSuperview];
            existing.translatesAutoresizingMaskIntoConstraints = self.originalHeaderTranslates;
            existing.autoresizingMask = self.originalHeaderMask;
            existing.frame = self.originalHeaderFrame;
        }
        // If Spotify already installed a new header, leave that one alone.
        if (self.table.tableHeaderView == self.header) self.table.tableHeaderView = existing;
        self.header = nil; self.originalStack = nil; self.table = nil;
        [self.controller.viewIfLoaded setNeedsLayout];
    }];
    self.changingLayout = NO;
}
- (void)finishReplay:(NSString *)error {
    if (self.replayTargetURI) SGLog(@"queue history: finishReplay err=%@ epoch=%llu now=%llu waiting=%d", error ?: @"nil", (unsigned long long)self.replayCommandEpoch, (unsigned long long)atomic_load(&sgr_historyCommands), self.replayWaitingForState);
    self.replaySerial++;
    self.replayTask = nil; self.replayWrapper = nil;
    self.replayTargetURI = nil; self.replayOriginIdentity = nil;
    self.replayWaitingForState = NO;
    if (!error || !historyEnabled()) return;
    UIViewController *owner = self.controller;
    if (!owner.viewIfLoaded.window || owner.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"이전 곡을 재생할 수 없습니다" message:error preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"확인" style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert); [owner presentViewController:alert animated:YES completion:nil];
}
- (void)replayTimedOut:(NSNumber *)serial {
    if (serial.unsignedIntegerValue != self.replaySerial || !self.replayTargetURI) return;
    if (!historyEnabled()) { [self finishReplay:nil]; return; }
    BOOL superseded = self.replayCommandEpoch != atomic_load(&sgr_historyCommands);
    [self finishReplay:superseded ? nil : @"재생 요청을 확인하지 못했습니다. 대기열을 확인한 뒤 다시 시도해 주세요."];
}
- (void)watchReplayTask:(id<SGRHistoryTask>)task serial:(NSUInteger)serial done:(void (^)(void))done {
    if (!historyEnabled() || serial != self.replaySerial || !self.replayTargetURI) return;
    if (![task respondsToSelector:@selector(addCallback:on:)] || ![task respondsToSelector:@selector(addErrorCallback:on:)]) {
        [self finishReplay:@"Spotify가 재생 요청의 결과를 반환하지 않았습니다. 대기열을 확인해 주세요."]; return;
    }
    self.replayTask = task;
    __weak SGRQueueHistory *weakSelf = self;
    __weak id weakTask = task;
    [task addCallback:^(id value) {
        SGRQueueHistory *history = weakSelf;
        if (!history || history.replaySerial != serial || history.replayTask != weakTask) return;
        if (!historyEnabled()) { [history finishReplay:nil]; return; }
        if (history.replayCommandEpoch != atomic_load(&sgr_historyCommands)) { [history finishReplay:nil]; return; }
        done();
    } on:dispatch_get_main_queue()];
    [task addErrorCallback:^(NSError *failure) {
        SGRQueueHistory *history = weakSelf;
        if (!history || history.replaySerial != serial || history.replayTask != weakTask) return;
        if (!historyEnabled()) { [history finishReplay:nil]; return; }
        if (history.replayCommandEpoch != atomic_load(&sgr_historyCommands)) { [history finishReplay:nil]; return; }
        SGLog(@"queue history: replay command failed (%@, %ld)", failure.domain, (long)failure.code);
        [history finishReplay:@"Spotify에서 재생 요청을 완료하지 못했습니다. 대기열을 확인한 뒤 다시 시도해 주세요."];
    } on:dispatch_get_main_queue()];
}
- (void)replay:(UITapGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateRecognized || !historyEnabled() || self.replayTargetURI) return;
    UIViewController *controller = self.controller;
    if (!controller || [SGRNativeHistoryRenderer isEditingQueueOf:controller]) return;
    if (!self.header || gesture.view.superview != self.header) return;
    NSInteger index = gesture.view.tag;
    NSArray *shown = self.identity;
    [self refresh:SGPlayerState()];
    if (![shown isEqual:self.identity] || gesture.view.superview != self.header || index < 0 || (NSUInteger)index >= self.tracks.count) return;
    [self beginReplayTrack:self.tracks[(NSUInteger)index]];
}
- (void)beginReplayTrack:(SPTPlayerTrack *)track {
    if (!self.controller.viewIfLoaded.window || !historyEnabled() || self.replayTargetURI) return;
    if (!SGRPlayerCanReplaySpotifyHistoryTrack(track)) {
        [self finishReplay:@"현재 Spotify에서 대기열 재생 명령을 사용할 수 없습니다."]; return;
    }
    id<SPTPlayer> player = SGPlayer();
    Class wrapper = objc_getClass("SPTPlayerQueueWrapperImpl"), trackClass = objc_getClass("SPTPlayerTrack");
    NSString *uri = SGURIString(track.URI);
    // A history entry's UID/provider belong to its old context occurrence. Ask
    // Spotify to enqueue a fresh recording through its own queue-next wrapper;
    // it supplies queue metadata/revision handling and keeps all existing next
    // tracks. Reusing a past entry as the terminal skip's track is a no-op in 9.1.90.
    SPTPlayerTrack *fresh = [[trackClass alloc] initWithURI:[NSURL URLWithString:uri] albumURI:nil artistURI:nil andUID:nil];
    if (!fresh) { [self finishReplay:@"Spotify에서 이전 곡을 준비하지 못했습니다."]; return; }
    self.replayTargetURI = uri;
    self.replayOriginIdentity = playbackIdentity(SGPlayerState());
    NSUInteger serial = ++self.replaySerial;
    self.replayWrapper = [[wrapper alloc] initWithPlayer:player];
    self.replayCommandEpoch = atomic_load(&sgr_historyCommands);
    sgr_historyOwnCommand = YES;
    id task = [self.replayWrapper queueTrackPlayNext:fresh];
    sgr_historyOwnCommand = NO;
    __weak SGRQueueHistory *weakSelf = self;
    // Never skip merely because time elapsed. Spotify must confirm its
    // enqueue; meanwhile moving to another song or a user command cancels this.
    [self watchReplayTask:task serial:serial done:^{
        SGRQueueHistory *history = weakSelf;
        if (!history || !history.controller.viewIfLoaded.window || SGPlayer() != player ||
            ![playbackIdentity(SGPlayerState()) isEqual:history.replayOriginIdentity]) {
            [history finishReplay:nil];
            return;
        }
        history.replayWaitingForState = YES;
        sgr_historyOwnCommand = YES;
        id next = [player skipToNextTrackWithOptions:nil];
        sgr_historyOwnCommand = NO;
        [history watchReplayTask:next serial:serial done:^{
            [weakSelf playerStateDidReport:SGPlayerState()];
        }];
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [weakSelf replayTimedOut:@(serial)];
    });
}

@end

static SGRQueueHistory *historyAdapter(UIViewController *controller) {
    SGRQueueHistory *history = objc_getAssociatedObject(controller, &kHistoryAdapter);
    if (!history) {
        history = [SGRQueueHistory new];
        history.controller = controller;
        objc_setAssociatedObject(controller, &kHistoryAdapter, history, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGAddPlayerStateObserver(history);
    }
    return history;
}

void SGRPlayerReplaySpotifyHistoryTrack(UIViewController *controller, SPTPlayerTrack *track) {
    if (!controller.viewIfLoaded.window || !historyEnabled()) return;
    [historyAdapter(controller) beginReplayTrack:track];
}

void SGRPlayerUpdateHistory(UIViewController *controller) {
    if (!historyEnabled() || !controller) return;
    SGRQueueHistory *history = historyAdapter(controller);
    history.nativePresentation = YES;
    history.queriedHistoryIdentity = nil;
    history.pinDeadline = CACurrentMediaTime() + 1.5;
    [history requestHistory];
    [history refresh:SGPlayerState()];
    dispatch_async(dispatch_get_main_queue(), ^{ [history pinToCurrentIfNeeded]; });
}
void SGRPlayerLayoutHistory(UIViewController *controller) {
    SGRQueueHistory *history = objc_getAssociatedObject(controller, &kHistoryAdapter);
    if (!history.nativePresentation) return;
    if (history.header) [history layout];
    else if (controller.viewIfLoaded.window && historyEnabled()) {
        // Spotify can supply its table or player state after viewDidAppear.
        [history requestHistory];
        [history refresh:SGPlayerState()];
    }
}
