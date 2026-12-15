#import "../sha256-fixture.h"
extern void SGLyricsStoreDrainForTests(void);
static dispatch_block_t beforeFreshRename;
static dispatch_block_t afterRefreshValidation;
void SGLyricsAfterRefreshValidation(void) {
    dispatch_block_t edit = afterRefreshValidation;
    afterRefreshValidation = nil;
    if (edit) dispatch_sync(dispatch_get_main_queue(), edit);
}
void SGLyricsBeforeRename(void) {
    dispatch_block_t edit = beforeFreshRename;
    beforeFreshRename = nil;
    if (edit) dispatch_sync(dispatch_get_main_queue(), edit);
}

static NSDate *fetchClock;
static id fixedFetchClock(id self, SEL selector) { return fetchClock; }

static NSURL *offlineURL(NSString *track) {
    NSString *name = [HarnessLegacySHA256([track dataUsingEncoding:NSUTF8StringEncoding]) stringByAppendingPathExtension:@"plist"];
    return [[NSURL fileURLWithPath:sg_testStore] URLByAppendingPathComponent:name];
}

static void seedOffline(NSString *track, NSInteger timing, NSArray *selection, NSDate *date) {
    NSMutableDictionary *record = [@{@"v":@1, @"credit":@"Offline author", @"creditRequired":@YES,
        @"creditLinks":@[@{@"url":@"https://example.org/offline", @"title":@"Offline link"}],
        @"lines":@[@{@"start":@100, @"end":@500, @"align":@0, @"timing":@(timing), @"pronunciationMade":@NO,
            @"translation":@"Saved English", @"translationLanguage":@"en",
            @"words":@[@{@"text":@"Offline words", @"start":@100, @"end":@500, @"joined":@NO}]}]} mutableCopy];
    record[@"selection"] = selection;
    record[@"fetchedAt"] = date;
    HARNESS_CHECK([record writeToURL:offlineURL(track) error:nil]);
    HARNESS_CHECK([NSFileManager.defaultManager setAttributes:@{NSFileModificationDate:[NSDate dateWithTimeIntervalSince1970:100]}
        ofItemAtPath:offlineURL(track).path error:nil]);
}

static SGLyricsResult *linkedReply(NSString *name) {
    SGLyricsResult *answer = madeUpLyrics(name, SGKaraokeTimingWords);
    SGLyricsLink *link = [SGLyricsLink new];
    link.title = name;
    link.url = [NSURL URLWithString:[@"https://example.org/" stringByAppendingString:name]];
    answer.creditLinks = @[link]; answer.creditRequired = YES;
    return answer;
}

static void checkOfflineShown(NSString *track) {
    HARNESS_CHECK([SGKaraokeLineText(SGKaraokeLinesForTrack(track).firstObject) isEqual:@"Offline words"]);
    HARNESS_CHECK([SGLyricsCreditFor(track) isEqual:@"Offline author"]);
    HARNESS_CHECK(SGLyricsCreditRequired(@"Offline author"));
    HARNESS_CHECK([SGLyricsCreditLinks(@"Offline author").firstObject.url.absoluteString isEqual:@"https://example.org/offline"]);
}

static void readOfflineTwice(NSString *track) {
    SGKaraokeRequestLyrics(track);
    SGKaraokeRequestLyrics(track);
    pumpUntil(^BOOL { return SGKaraokeLinesForTrack(track) != nil; });
    SGKaraokeRequestLyrics(track);
    checkOfflineShown(track);
}

static NSDictionary *publishedRecord(NSString *track) {
    recoveryDisk(track);
    return [NSDictionary dictionaryWithContentsOfURL:offlineURL(track) error:nil];
}

static void checkOfflineFreshness(void) {
    SGSetEnabled(SGKeyLyricsOffline, YES);
    SGSetInt(SGKeyLyricsAskMode, 0);
    SGSetEnabled(SGKeyLyricsPreferWordTiming, NO);
    SGLyricsSetOrder(@[@"musixmatch"]);
    NSArray *standard = @[@[@"musixmatch"], @NO, @NO, @NO];
    NSDate *now = [NSDate dateWithTimeIntervalSince1970:1800000000];
    fetchClock = now;
    Method clock = class_getClassMethod(NSDate.class, @selector(date));
    IMP originalClock = method_setImplementation(clock, (IMP)fixedFetchClock);
    SGLyricsProvider *mm = SGLyricsProviderFor(@"musixmatch"), *ne = SGLyricsProviderFor(@"netease");
    SGLyricsAsk savedMM = mm.ask, savedNE = ne.ask;
    NSMutableArray *replies = [NSMutableArray array];
    mm.ask = ne.ask = ^(SGLyricsQuery *q, void (^done)(SGLyricsResult *)) {
        [replies addObject:^(SGLyricsResult *result, BOOL fail) {
            [q.requestContext noteFailure:fail];
            done(result);
        }];
    };
    void (^reply)(NSUInteger, SGLyricsResult *, BOOL) = ^(NSUInteger i, SGLyricsResult *answer, BOOL failed) {
        HARNESS_CHECK(i < replies.count);
        void (^deliver)(SGLyricsResult *, BOOL) = replies[i];
        deliver(answer, failed);
    };
    for (NSArray *row in @[@[@2,@2591999,@0], @[@2,@2592000,@1], @[@1,@2591999,@0], @[@1,@2592000,@1],
                            @[@0,@3000000,@0], @[@1,@0,@0]]) {
        NSString *track = fixtureTrackID();
        BOOL legacy = ![row[1] integerValue];
        NSDate *fetched = [now dateByAddingTimeInterval:-[row[1] doubleValue]];
        seedOffline(track, [row[0] integerValue], legacy ? nil : standard, legacy ? nil : fetched);
        NSData *original = [NSData dataWithContentsOfURL:offlineURL(track)];
        [replies removeAllObjects];
        readOfflineTwice(track);
        HARNESS_CHECK(replies.count == [row[2] unsignedIntegerValue]);
        HARNESS_CHECK([[NSFileManager.defaultManager attributesOfItemAtPath:offlineURL(track).path error:nil][NSFileModificationDate]
                       timeIntervalSince1970] > 100);
        if (replies.count) reply(0, nil, NO);
        publishedRecord(track);
        HARNESS_CHECK([[NSData dataWithContentsOfURL:offlineURL(track)] isEqual:original]);
        SGKaraokeForgetLyrics(track);
    }
    puts("freshness 1: independent fetch clock, touched eviction mtime, 30-day boundary, legacy bytes");

    NSArray *oldOrder = @[@[@"musixmatch",@"netease"], @NO, @NO, @NO];
    selectionLogs = [NSMutableArray array];
    for (NSUInteger change = 0; change < 4; change++) {
        NSString *track = fixtureTrackID();
        seedOffline(track, 0, change == 0 ? oldOrder : standard, now);
        SGLyricsSetOrder(change == 0 ? @[@"netease",@"musixmatch"] : @[@"musixmatch"]);
        SGSetEnabled(SGKeyLyricsPreferWordTiming, change == 1);
        sg_keyLoaded = sg_arlLoaded = YES;
        sg_key = change == 2 ? @"dummy-spicy-original" : nil;
        sg_arl = change == 3 ? @"dummy-arl-original" : nil;
        [replies removeAllObjects];
        readOfflineTwice(track);
        HARNESS_CHECK(replies.count == 1);
        if (!change) {
            reply(0, nil, YES);
            HARNESS_CHECK(replies.count == 2);
            reply(1, madeUpLyrics(@"Provisional", SGKaraokeTimingLine), NO);
        } else if (change == 1) {
            reply(0, nil, NO);
        } else {
            sg_key = change == 2 ? @"dummy-spicy-rotated" : nil;
            sg_arl = change == 3 ? @"dummy-arl-rotated" : nil;
            SGKaraokeRequestLyrics(track);
            HARNESS_CHECK(replies.count == 1);
            fetchClock = [now dateByAddingTimeInterval:10];
            reply(0, linkedReply(@"Winner"), NO);
            fetchClock = [now dateByAddingTimeInterval:20];
        }
        NSDictionary *disk = publishedRecord(track);
        if (change < 2) {
            HARNESS_CHECK([disk[@"fetchedAt"] isEqual:now]);
            forgetKeeper(track); SGLyricsForgetAnswer(track);
            readOfflineTwice(track);
        } else {
            NSArray *expected = @[@[@"musixmatch"], @NO, @(change == 2 ? YES : NO), @(change == 3 ? YES : NO)];
            HARNESS_CHECK([disk[@"selection"] isEqual:expected] && !disk[@"automatic"]);
            HARNESS_CHECK([disk[@"fetchedAt"] isEqual:[now dateByAddingTimeInterval:10]]);
            HARNESS_CHECK([disk[@"credit"] isEqual:@"Winner"] && [SGLyricsCreditFor(track) isEqual:@"Winner"]);
        }
        SGKaraokeForgetLyrics(track);
        fetchClock = now;
        sg_key = sg_arl = nil;
        SGSetEnabled(SGKeyLyricsPreferWordTiming, NO);
    }
    NSString *log = [selectionLogs componentsJoinedByString:@"\n"];
    HARNESS_CHECK(log.length);
    for (NSString *dummy in @[@"dummy-spicy-original", @"dummy-spicy-rotated", @"dummy-arl-original", @"dummy-arl-rotated"])
        HARNESS_CHECK(![log containsString:dummy] && ![log containsString:HarnessLegacySHA256([dummy dataUsingEncoding:NSUTF8StringEncoding])]);
    HARNESS_CHECK(![log localizedCaseInsensitiveContainsString:@"revision"] && ![log localizedCaseInsensitiveContainsString:@"generation"]);
    selectionLogs = nil;
    SGLyricsSetOrder(@[@"musixmatch"]);
    sg_virtualTimers = [NSMutableDictionary dictionary]; sg_virtualSeconds = 0;
    NSString *timeout = fixtureTrackID();
    NSArray *mismatch = @[@[@"netease"], @NO, @NO, @NO];
    seedOffline(timeout, 0, mismatch, now);
    [replies removeAllObjects];
    readOfflineTwice(timeout);
    advanceTimers(6);
    reply(0, linkedReply(@"AfterTimeout"), NO);
    checkOfflineShown(timeout);
    HARNESS_CHECK([publishedRecord(timeout)[@"fetchedAt"] isEqual:now] && !SGLyricsCreditLinks(@"AfterTimeout"));
    SGKaraokeForgetLyrics(timeout);
    sg_virtualTimers = nil;
    NSString *unencodable = fixtureTrackID();
    seedOffline(unencodable, 0, mismatch, now);
    [replies removeAllObjects];
    readOfflineTwice(unencodable);
    SGLyricsResult *bad = linkedReply(@"Unencodable");
    bad.karaokeLines.firstObject.words.firstObject.text = nil;
    reply(0, bad, NO);
    NSDictionary *unchanged = publishedRecord(unencodable);
    HARNESS_CHECK([unchanged[@"fetchedAt"] isEqual:now] && [unchanged[@"credit"] isEqual:@"Offline author"]);
    checkOfflineShown(unencodable);
    HARNESS_CHECK(!SGLyricsCreditLinks(@"Unencodable"));
    SGKaraokeForgetLyrics(unencodable);
    puts("freshness 2: four word-hit mismatches, coalescing, rotation, miss, provisional, timeout and settled replacement");

    NSString *track = fixtureTrackID();
    NSDictionary *pin = @{@"id":@812, @"syncedLyrics":@"[00:01]Record pin"};
    HARNESS_CHECK(SGLyricsPin(track, pin));
    SGSetEnabled(SGKeyLyricsPreferWordTiming, YES);
    [replies removeAllObjects];
    sg_pinnedReply = nil;
    SGLyricsReload(track);
    pumpUntil(^BOOL { return sg_pinnedReply != nil; });
    HARNESS_CHECK([sg_askedPin isEqual:@812] && [SGLyricsPinnedID(track) isEqual:@812] && !replies.count);
    sg_pinnedReply(SGLrcLibRecordResult(pin)); sg_pinnedReply = nil;
    SGLyricsUnpin(track);
    pumpUntil(^BOOL { return replies.count != 0; });
    reply(0, linkedReply(@"Ordinary"), NO);
    NSDictionary *beforeImport = publishedRecord(track);
    forgetKeeper(track); SGLyricsForgetAnswer(track);
    SGSetEnabled(SGKeyLyricsPreferWordTiming, NO);
    [replies removeAllObjects];
    SGKaraokeRequestLyrics(track);
    pumpUntil(^BOOL { return replies.count != 0; });
    sg_linkedSong = track; sg_importedReplies = [NSMutableDictionary dictionary];
    importsChanged(@[[@"spotify:track:" stringByAppendingString:track]]);
    SGKaraokeRequestLyrics(track);
    pumpUntil(^BOOL { return sg_importedReplies[track] != nil; });
    sg_importedReplies[track](linkedReply(@"LinkedImport"));
    reply(0, linkedReply(@"RejectedImportRace"), NO);
    HARNESS_CHECK([SGKaraokeLineText(SGKaraokeLinesForTrack(track).firstObject) isEqual:@"LinkedImport"]);
    HARNESS_CHECK([SGLyricsCreditFor(track) isEqual:@"LinkedImport"] && SGLyricsCreditRequired(@"LinkedImport"));
    HARNESS_CHECK(!SGLyricsCreditLinks(@"RejectedImportRace") && [publishedRecord(track) isEqual:beforeImport]);
    sg_linkedSong = nil; sg_importedReplies = nil;
    SGKaraokeForgetLyrics(track);
    puts("freshness 3: record pin reload, unpin and late linked import");

    track = fixtureTrackID();
    seedOffline(track, 0, standard, now);
    sg_testTranslations = YES;
    SGSetInt(SGKeyLyricsTranslationLanguage, 7);
    [replies removeAllObjects];
    SGKaraokeRequestLyrics(track);
    SGLyricsStoreDrainForTests();
    SGSetInt(SGKeyLyricsTranslationLanguage, 18);
    pumpUntil(^BOOL { return SGKaraokeLinesForTrack(track) != nil; });
    checkOfflineShown(track);
    SGKaraokeLine *original = SGKaraokeLinesForTrack(track).firstObject;
    HARNESS_CHECK(!original.translation && sg_translationReply && [sg_translationRequestedLanguage isEqual:@"ko"]);
    SGKaraokeLine *translated = [original copy]; translated.translation = @"한국어";
    sg_translatedLines = @[translated];
    fetchClock = [now dateByAddingTimeInterval:60];
    sg_translationReply(@{@"Offline words":@"한국어"});
    NSDictionary *translatedDisk = publishedRecord(track);
    HARNESS_CHECK(!replies.count && [SGKaraokeLinesForTrack(track).firstObject.translation isEqual:@"한국어"]);
    HARNESS_CHECK([translatedDisk[@"lines"][0][@"translation"] isEqual:@"한국어"] &&
                  [translatedDisk[@"selection"] isEqual:standard] && [translatedDisk[@"fetchedAt"] isEqual:now]);
    sg_testTranslations = NO; sg_translationReply = nil; sg_translatedLines = nil;
    SGSetInt(SGKeyLyricsTranslationLanguage, 0);
    SGKaraokeForgetLyrics(track);
    puts("freshness 4: delivery-time language filter, translation write with original provenance");

    for (NSUInteger retirement = 0; retirement < 3; retirement++) {
        track = fixtureTrackID();
        SGLyricsPlaybackChanged(track);
        seedOffline(track, 0, mismatch, now);
        [replies removeAllObjects];
        readOfflineTwice(track);
        if (retirement == 0) {
            SGLyricsPlaybackChanged(@"B");
            SGLyricsPlaybackChanged(track);
        } else if (retirement == 1) SGSetEnabled(SGKeyLyricsPreferWordTiming, YES);
        else {
            HARNESS_CHECK(SGLyricsPin(track, pin));
            SGLyricsUnpin(track);
        }
        SGKaraokeRequestLyrics(track);
        pumpUntil(^BOOL { return replies.count >= 2; });
        HARNESS_CHECK(replies.count == 2);
        id changed = [NSNotificationCenter.defaultCenter addObserverForName:SGKaraokeLinesKeptNotification
            object:track queue:nil usingBlock:^(NSNotification *note) {
                if ([SGLyricsCreditFor(track) isEqual:@"CurrentVisit"]) SGLyricsSetOrder(@[@"unison"]);
            }];
        fetchClock = [now dateByAddingTimeInterval:120];
        reply(1, linkedReply(@"CurrentVisit"), NO);
        fetchClock = [now dateByAddingTimeInterval:600];
        reply(0, linkedReply(@"RetiredVisit"), NO);
        NSDictionary *disk = publishedRecord(track);
        SGLyricsStoreDrainForTests();
        disk = [NSDictionary dictionaryWithContentsOfURL:offlineURL(track) error:nil];
        [NSNotificationCenter.defaultCenter removeObserver:changed];
        HARNESS_CHECK(([SGLyricsOrder() isEqual:@[@"unison"]]));
        SGLyricsSetOrder(@[@"musixmatch"]);
        SGLyricsPlaybackChanged(nil);
        HARNESS_CHECK([SGLyricsCreditFor(track) isEqual:@"CurrentVisit"] && !SGLyricsCreditLinks(@"RetiredVisit"));
        HARNESS_CHECK([disk[@"creditLinks"][0][@"title"] isEqual:@"CurrentVisit"] &&
                      [disk[@"lines"][0][@"words"][0][@"text"] isEqual:@"CurrentVisit"]);
        HARNESS_CHECK([disk[@"fetchedAt"] isEqual:[now dateByAddingTimeInterval:120]]);
        HARNESS_CHECK(([disk[@"selection"] isEqual:@[@[@"musixmatch"], @(retirement == 1 ? YES : NO), @NO, @NO]]));
        SGKaraokeForgetLyrics(track);
        SGSetEnabled(SGKeyLyricsPreferWordTiming, NO);
    }
    puts("freshness 5: playback ABA, selection supersession and pin/unpin retirement");

    for (NSNumber *pixie in @[@NO, @YES]) {
        track = fixtureTrackID();
        seedOffline(track, 0, mismatch, now);
        [replies removeAllObjects];
        readOfflineTwice(track);
        SGLyricsResult *intervening = linkedReply(@"Replacement");
        if (pixie.boolValue) {
            SGLyricsStoreDelete(track);
            __block BOOL done = NO;
            SGLyricsStoreAddAutomatic(track, intervening, SGLyricsLease.new, ^(SGBulkWrite outcome) {
                HARNESS_CHECK(outcome == SGBulkWritten); done = YES;
            });
            pumpUntil(^BOOL { return done; });
        } else SGLyricsStoreSave(track, intervening.karaokeLines, intervening.provider);
        NSDictionary *replacement = publishedRecord(track);
        reply(0, linkedReply(@"LostDestination"), NO);
        HARNESS_CHECK([publishedRecord(track) isEqual:replacement] && [replacement[@"credit"] isEqual:@"Replacement"]);
        HARNESS_CHECK([replacement[@"automatic"] boolValue] == pixie.boolValue && !SGLyricsCreditLinks(@"LostDestination"));
        checkOfflineShown(track);
        SGKaraokeForgetLyrics(track);
    }
    puts("freshness 6: manual replacement and delete/Pixie fill beat the held refresh");
    SPTPlayerState *previousState = sg_fixtureState;
    HarnessLyricsState *playback = [HarnessLyricsState new];
    void (^prefetchCurrent)(NSString *) = ^(NSString *track) {
        playback.track = (id)admissionTrack(track);
        sg_fixtureState = (id)playback;
        SGLyricsPrefetch(track);
    };
    NSString *shared = fixtureTrackID();
    [replies removeAllObjects];
    prefetchCurrent(shared);
    dispatch_async(dispatch_get_main_queue(), ^{ SGKaraokeRequestLyrics(shared); });
    pumpUntil(^BOOL { return replies.count != 0; });
    reply(0, linkedReply(@"SharedMiss"), NO);
    drainReplies();
    HARNESS_CHECK(replies.count == 1 && [SGKaraokeLineText(SGKaraokeLinesForTrack(shared).firstObject) isEqual:@"SharedMiss"]);
    SGKaraokeForgetLyrics(shared);
    playback.track = (id)admissionTrack(@"other-playing-track");
    BOOL loadAhead = SGEnabled(SGKeyLoadAhead);
    SGSetEnabled(SGKeyLoadAhead, YES);
    SGKaraokeTrackWatcher *watcher = [SGKaraokeTrackWatcher new];
    for (NSString *edit in @[@"order ABA", @"before validation", @"clear Spicy", @"clear Deezer"]) {
        NSString *ahead = fixtureTrackID();
        sg_keyLoaded = sg_arlLoaded = YES;
        sg_key = [edit isEqual:@"clear Spicy"] ? @"dummy-staged-spicy" : nil;
        sg_arl = [edit isEqual:@"clear Deezer"] ? @"dummy-staged-arl" : nil;
        seedOffline(ahead, 0, mismatch, now);
        NSData *before = [NSData dataWithContentsOfURL:offlineURL(ahead)];
        SGLyricsPlaybackChanged(@"other-playing-track");
        [replies removeAllObjects];
        playback.future = @[admissionTrack(ahead)];
        [watcher playerUpNextDidChange:(id)playback];
        pumpUntil(^BOOL { return replies.count == 1; });
        __block BOOL staged = NO;
        dispatch_block_t mutate = ^{
            HARNESS_CHECK([NSData dataWithContentsOfFile:[sg_testStore stringByAppendingPathComponent:@".pending"]].length);
            if ([edit isEqual:@"order ABA"]) {
                SGLyricsSetOrder(@[@"netease"]);
                SGLyricsSetOrder(@[@"musixmatch"]);
            } else if ([edit isEqual:@"clear Spicy"]) {
                HARNESS_CHECK(SGSpicyLyricsForgetKey() && !SGSpicyLyricsKeySet());
            } else if ([edit isEqual:@"clear Deezer"]) {
                HARNESS_CHECK(SGDeezerForgetKey() && !SGDeezerARLSet());
            } else sg_arl = @"dummy-staged-arl";
            staged = YES;
        };
        if ([edit hasPrefix:@"clear"]) afterRefreshValidation = mutate;
        else beforeFreshRename = mutate;
        reply(0, linkedReply(@"RetiredPrefetch"), NO);
        publishedRecord(ahead);
        HARNESS_CHECK(staged && [[NSData dataWithContentsOfURL:offlineURL(ahead)] isEqual:before]);
        HARNESS_CHECK(!SGLyricsCreditLinks(@"RetiredPrefetch"));
        sg_key = sg_arl = nil;
        SGKaraokeForgetLyrics(ahead);
    }
    playback.future = @[];
    [watcher playerUpNextDidChange:(id)playback];
    [NSNotificationCenter.defaultCenter removeObserver:watcher];
    SGSetEnabled(SGKeyLoadAhead, loadAhead);
    sg_fixtureState = previousState;
    SGLyricsPlaybackChanged(nil);
    puts("review 1: staged prefetch loses to order ABA, changed presence and both post-validation Keychain clears");

    for (NSNumber *remove in @[@YES, @NO]) {
        NSString *fresh = fixtureTrackID();
        sg_testTranslations = YES; sg_translationReply = nil;
        SGSetInt(SGKeyLyricsTranslationLanguage, 18);
        [replies removeAllObjects];
        SGKaraokeRequestLyrics(fresh);
        pumpUntil(^BOOL { return replies.count == 1; });
        reply(0, linkedReply(@"FirstFetch"), NO);
        HARNESS_CHECK([publishedRecord(fresh)[@"credit"] isEqual:@"FirstFetch"] && sg_translationReply);
        NSData *replacement = nil;
        if (remove.boolValue) {
            __block BOOL deleted = NO;
            SGLyricsStoreDeleteAll(^(unsigned long long remaining) { HARNESS_CHECK(!remaining); deleted = YES; });
            pumpUntil(^BOOL { return deleted; });
        } else {
            SGLyricsStoreSave(fresh, linkedReply(@"ManualReplacement").karaokeLines, @"ManualReplacement");
            HARNESS_CHECK([publishedRecord(fresh)[@"credit"] isEqual:@"ManualReplacement"]);
            replacement = [NSData dataWithContentsOfURL:offlineURL(fresh)];
        }
        SGKaraokeLine *translated = [SGKaraokeLinesForTrack(fresh).firstObject copy];
        translated.translation = @"번역";
        sg_translatedLines = @[translated];
        sg_translationReply(@{@"FirstFetch":@"번역"});
        HARNESS_CHECK([SGKaraokeLinesForTrack(fresh).firstObject.translation isEqual:@"번역"]);
        publishedRecord(fresh);
        NSData *after = [NSData dataWithContentsOfURL:offlineURL(fresh)];
        HARNESS_CHECK(remove.boolValue ? !after : [after isEqual:replacement]);
        SGKaraokeForgetLyrics(fresh);
        sg_testTranslations = NO; sg_translationReply = nil; sg_translatedLines = nil;
        SGSetInt(SGKeyLyricsTranslationLanguage, 0);
    }
    puts("review 2: late translation of first fetched sheet cannot recreate or replace the file");

    NSString *chosen = fixtureTrackID();
    [replies removeAllObjects];
    SGLyricsAskOffers(chosen);
    reply(0, linkedReply(@"DifferentDisplayName"), NO);
    SGLyricsChooseSource(chosen, @"musixmatch");
    HARNESS_CHECK([publishedRecord(chosen)[@"sourceChoice"] isEqual:@"musixmatch"]);
    forgetKeeper(chosen); SGLyricsForgetAnswer(chosen); SGLyricsDropChoice(chosen, @"musixmatch");
    sg_linkedSong = chosen; sg_importedReplies = [NSMutableDictionary dictionary];
    [replies removeAllObjects];
    SGKaraokeRequestLyrics(chosen);
    pumpUntil(^BOOL { return SGKaraokeLinesForTrack(chosen) != nil || sg_importedReplies[chosen] || replies.count; });
    if (sg_importedReplies[chosen]) sg_importedReplies[chosen](linkedReply(@"CompetingImport"));
    HARNESS_CHECK(!replies.count && [SGLyricsChosenSource(chosen) isEqual:@"musixmatch"] &&
                  [SGLyricsCreditFor(chosen) isEqual:@"DifferentDisplayName"] &&
                  [SGKaraokeLineText(SGKaraokeLinesForTrack(chosen).firstObject) isEqual:@"DifferentDisplayName"]);
    sg_linkedSong = nil; sg_importedReplies = nil;
    SGLyricsDropChoice(chosen, @"musixmatch"); SGKaraokeForgetLyrics(chosen);

    NSString *pinned = fixtureTrackID();
    HARNESS_CHECK(SGLyricsPin(pinned, pin));
    HARNESS_CHECK([publishedRecord(pinned)[@"recordID"] isEqual:@812]);
    forgetKeeper(pinned); SGLyricsForgetAnswer(pinned);
    SGLyricsStoreDelete(pinned);
    __block BOOL filled = NO;
    SGLyricsStoreAddAutomatic(pinned, linkedReply(@"UnrelatedPixie"), SGLyricsLease.new, ^(SGBulkWrite result) {
        HARNESS_CHECK(result == SGBulkWritten); filled = YES;
    });
    pumpUntil(^BOOL { return filled; });
    sg_pinnedReply = nil;
    SGKaraokeRequestLyrics(pinned);
    pumpUntil(^BOOL { return sg_pinnedReply != nil || SGKaraokeLinesForTrack(pinned) != nil; });
    HARNESS_CHECK(sg_pinnedReply && [sg_askedPin isEqual:@812] && !SGKaraokeLinesForTrack(pinned) && !SGLyricsCreditLinks(@"UnrelatedPixie"));
    sg_pinnedReply(SGLrcLibRecordResult(pin)); sg_pinnedReply = nil;
    HARNESS_CHECK([SGKaraokeLineText(SGKaraokeLinesForTrack(pinned).firstObject) isEqual:@"Record pin"]);
    SGKaraokeForgetLyrics(pinned);
    puts("review 3: cold explicit pick beats linked import; unrelated Pixie record cannot stand for a pin");

    NSString *ready = fixtureTrackID();
    seedOffline(ready, 0, standard, now);
    [replies removeAllObjects];
    prefetchCurrent(ready);
    __block BOOL resumed = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        SGLyricsStoreDrainForTests();
        SGLyricsResumeDeferred();
        resumed = YES;
    });
    pumpUntil(^BOOL { return resumed && SGKaraokeLinesForTrack(ready) != nil; });
    HARNESS_CHECK(!replies.count);
    checkOfflineShown(ready);
    SGKaraokeForgetLyrics(ready);
    sg_fixtureState = previousState;
    puts("review 4: activation during queued disk delivery starts no walk");

    NSString *unnamed = needsPlayerMetadata = fixtureTrackID();
    seedOffline(unnamed, 0, standard, now);
    SGLyricsSetOrder(@[@"netease"]);
    sg_recoveryClocks = [NSMutableArray array];
    __block BOOL namedAsk = NO;
    ne.ask = ^(SGLyricsQuery *q, void (^done)(SGLyricsResult *)) {
        HARNESS_CHECK([q.title isEqual:@"来信"] && [q.artist isEqual:@"歌手"]);
        namedAsk = YES; done(linkedReply(@"NamedNetEase"));
    };
    readOfflineTwice(unnamed);
    HARNESS_CHECK(!namedAsk && sg_recoveryClocks.count == 1);
    HarnessLyricsTrack *namedTrack = [HarnessLyricsTrack new];
    namedTrack.trackTitle = @"来信"; namedTrack.artistName = @"歌手";
    SGKaraokeRememberTrack((id)namedTrack, unnamed);
    dispatch_block_t poll = sg_recoveryClocks.firstObject;
    sg_recoveryClocks = nil; poll();
    HARNESS_CHECK(namedAsk && [publishedRecord(unnamed)[@"credit"] isEqual:@"NamedNetEase"]);
    HARNESS_CHECK([SGLyricsCreditFor(unnamed) isEqual:@"NamedNetEase"]);
    needsPlayerMetadata = nil; SGKaraokeForgetLyrics(unnamed);
    puts("review 5: stale lines stay visible until player metadata enables NetEase");

    NSString *spotify = fixtureTrackID();
    SGLyricsSetOrder(@[@"musixmatch"]);
    NSDictionary *headers = sg_spclientHeaders; sg_spclientHeaders = @{};
    NSInteger status = sg_spotifyStatus; sg_spotifyStatus = 200;
    NSUInteger asks = sg_spotifyAsks;
    sg_spotifyBody = pageBody(madeUpLyrics(@"Spotify timed", SGKaraokeTimingLine), nil);
    Method task = class_getInstanceMethod(NSURLSession.class, @selector(dataTaskWithRequest:completionHandler:));
    IMP originalTask = method_setImplementation(task, (IMP)spotifyMiss);
    sg_holdSpotifyTrack = spotify; sg_heldSpotifyReply = nil;
    [replies removeAllObjects];
    prefetchCurrent(spotify);
    pumpUntil(^BOOL { return replies.count == 1; });
    reply(0, nil, NO);
    HARNESS_CHECK(!SGLyricsMayHave(spotify));
    SGLyricsSetOrder(@[@"netease"]);
    SGKaraokeRequestLyrics(spotify);
    pumpUntil(^BOOL { return sg_heldSpotifyReply != nil; });
    fetchClock = [now dateByAddingTimeInterval:360];
    sg_heldSpotifyReply(); sg_heldSpotifyReply = nil; sg_holdSpotifyTrack = nil;
    pumpUntil(^BOOL { return [SGLyricsCreditFor(spotify) isEqual:@"Spotify"]; });
    NSDictionary *fallback = publishedRecord(spotify);
    HARNESS_CHECK([fallback[@"selection"] isEqual:standard] && [fallback[@"fetchedAt"] isEqual:fetchClock]);
    fetchClock = [now dateByAddingTimeInterval:720];
    SGKaraokeKeepSpotifyLines(spotify, madeUpLyrics(@"Native", SGKaraokeTimingLine).karaokeLines);
    NSDictionary *native = publishedRecord(spotify);
    HARNESS_CHECK([native[@"lines"][0][@"words"][0][@"text"] isEqual:@"Native"] && [native[@"selection"] isEqual:standard] &&
                  [native[@"fetchedAt"] isEqual:[now dateByAddingTimeInterval:360]]);
    method_setImplementation(task, originalTask); sg_spclientHeaders = headers;
    sg_spotifyStatus = status; sg_spotifyAsks = asks; sg_spotifyBody = nil;
    forgetKeeper(spotify); SGLyricsForgetAnswer(spotify);
    ne.ask = mm.ask;
    [replies removeAllObjects];
    SGKaraokeRequestLyrics(spotify);
    pumpUntil(^BOOL { return SGKaraokeLinesForTrack(spotify) != nil; });
    HARNESS_CHECK(replies.count == 1 && [SGLyricsCreditFor(spotify) isEqual:@"Spotify"]);
    reply(0, linkedReply(@"Reselected"), NO);
    HARNESS_CHECK([publishedRecord(spotify)[@"credit"] isEqual:@"Reselected"]);
    SGKaraokeForgetLyrics(spotify);
    sg_fixtureState = previousState;
    SGLyricsSetOrder(@[@"musixmatch"]);
    puts("review 6: native Spotify delivery preserves fallback selection and fetch time; changed order reselects");
    mm.ask = savedMM; ne.ask = savedNE;
    method_setImplementation(clock, originalClock);
    sg_keyLoaded = sg_arlLoaded = NO;
    SGSetEnabled(SGKeyLyricsOffline, NO);
}
