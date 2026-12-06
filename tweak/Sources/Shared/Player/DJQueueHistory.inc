static NSString *sSetPage, *sSetInteraction, *sLastArrival;
static NSMutableSet *sKnownOccurrences;
static SPTPlayerState *sProjectionInput, *sProjection;
static SPTPlayerTrack *sPreviousTarget;
static BOOL sWasPaused;
static NSArray *acceptedPhysical(SPTPlayerState *state);

static NSString *usableID(id value) { return [value isKindOfClass:NSString.class] && [value length] ? value : nil; }
static void clearSetRows(void) {
    forgetOrder();
    sQueue = sInjected = @[];
    sHandPrefix = @[];
    sAheadContext = nil;
    [sHidden removeAllObjects]; [sPlayedBefore removeAllObjects]; [sPlayed removeAllObjects];
    [sVoiced removeAllObjects]; [sCarded removeAllObjects]; [sCardTracks removeAllObjects];
    sLastArrival = nil; sPreviousTarget = nil; sProjectionInput = sProjection = nil;
    invalidateProjection();
}
static void reduceSetLanding(void) {
    abandonIntent(NO);
    clearSetRows();
    ++sSetEpoch;
    [sFailedPreparations removeAllObjects];
    [sRetryableTokens removeAllObjects];
}
static BOOL observeSet(SPTPlayerState *state) {
    SPTPlayerTrack *t = state.track;
    if (isCoreQueued(t)) return NO;
    if (!t.UID.length || (!isDJTrack(t) && !isCardRow(t))) { sSetDeterminate = NO; return NO; }
    NSString *page = usableID(t.metadata[@"page_instance_id"]), *interaction = usableID(t.metadata[@"interaction_id"]);
    NSString *key = trackKey(t);
    BOOL different = (page && sSetPage && ![page isEqual:sSetPage]) ||
                     (interaction && sSetInteraction && ![interaction isEqual:sSetInteraction]);
    BOOL landed = different && ![sKnownOccurrences containsObject:key];
    BOOL comparable = (sSetPage && page) || (sSetInteraction && interaction);
    if ((sSetPage || sSetInteraction) && !comparable && ![sKnownOccurrences containsObject:key]) {
        sSetDeterminate = NO;
        return NO;
    }
    if (landed) {
        reduceSetLanding();
        sSetPage = page; sSetInteraction = interaction;
    } else {
        if (!sSetPage) sSetPage = page;
        if (!sSetInteraction) sSetInteraction = interaction;
    }
    sSetDeterminate = (page || interaction) &&
        (comparable || (page && [page isEqual:sSetPage]) || (interaction && [interaction isEqual:sSetInteraction]));
    [sKnownOccurrences addObject:key];
    for (SPTPlayerTrack *past in state.reverse) if (past.UID.length) [sKnownOccurrences addObject:trackKey(past)];
    for (SPTPlayerTrack *next in state.future) {
        if ([SGURIString(next.URI) isEqual:@"spotify:delimiter"]) break;
        if (next.UID.length && !isCoreQueued(next) &&
            ((page && [page isEqual:next.metadata[@"page_instance_id"]]) ||
             (interaction && [interaction isEqual:next.metadata[@"interaction_id"]])) &&
            (!page || !next.metadata[@"page_instance_id"] || [page isEqual:next.metadata[@"page_instance_id"]]) &&
            (!interaction || !next.metadata[@"interaction_id"] || [interaction isEqual:next.metadata[@"interaction_id"]]))
            [sKnownOccurrences addObject:trackKey(next)];
    }
    return landed;
}
static BOOL updateProjection(SPTPlayerState *raw, NSArray *physical) {
    sProjectionInput = raw;
    if (!sDJActive || !sSetDeterminate) { sProjection = raw; return NO; }
    NSArray *old = sQueue;
    NSUInteger prefix = sHandPrefix.count;
    NSArray *rows = projectedRows(raw,physical);
    SPTPlayerState *copy = [raw copy];
    [copy setValue:rows forKey:@"future"];
    sProjection = copy;
    BOOL changed = prefix != sHandPrefix.count || old.count != rows.count;
    for (NSUInteger i=0;!changed && i<rows.count;i++) changed = !sameTrack(old[i],rows[i]);
    if (changed) { invalidateProjection(); SGPlayerProjectionChanged(); }
    return changed;
}
static SPTPlayerState *djLens(id source, SPTPlayerState *raw) {
    if (!NSThread.isMainThread || !source || source != sessionPlayer || !SGIsDJSession(raw) ||
        ![sessionContext isEqual:SGURIString(raw.contextURI)] || !sSetDeterminate ||
        !sameTrack(raw.track,sProjection.track)) return raw;
    if (raw != sProjectionInput && (![raw.future isEqual:sProjectionInput.future] ||
        ![raw.track.metadata isEqual:sProjection.track.metadata])) return raw;
    SPTPlayerState *copy = [raw copy];
    [copy setValue:sProjection.future forKey:@"future"];
    return copy;
}
static void leaveDJ(void) {
    sDJActive = NO;
    cancelDJTransition(); clearSetRows(); clearSavedSession();
    ++sQueueSessionGeneration;
    hideNextDJSet(sQueuePageView);
    for (UIView *view in sAvatarViews.allObjects) [view removeFromSuperview];
    [sAvatarViews removeAllObjects]; sCardAvatar = nil; sCardTitle = sCardAvatarURL = nil;
    [sNamed removeAllObjects]; [sArtists removeAllObjects]; [sNameAsked removeAllObjects]; [sNameFailed removeAllObjects];
    sWrapper = nil; sSetDeterminate = NO; sessionPlayer = nil; sessionContext = nil;
}
@interface SGDJHistory : NSObject <SGPlayerStateObserver>
@end
@implementation SGDJHistory
- (void)playerStateDidReport:(SPTPlayerState *)state {
    id<SPTPlayer> source;
    if (!SGCurrentPlayerPublication(state,&source)) return;
    NSString *context = source && isDJSession(state) ? SGURIString(state.contextURI) : nil;
    if (sDJActive && (source != sessionPlayer || ![sessionContext isEqual:context])) leaveDJ();
    if (!context) return;
    if (!sDJActive) {
        sessionPlayer = source; sessionContext = context; sDJActive = YES;
        ++sQueueSessionGeneration; ++sSetEpoch; sSetPage = sSetInteraction = nil;
        sKnownOccurrences = [NSMutableSet set]; sFailedPreparations = [NSMutableDictionary dictionary];
        sRetryableTokens = [NSMutableSet set]; sPreparationDisabled = NO; sWasPaused = state.isPaused;
        sPlayed = [NSMutableArray array]; restoreSession(state); drawNewSegmentButtonSoon(sQueuePageView);
    }
    BOOL wasDeterminate = sSetDeterminate;
    BOOL landed = observeSet(state);
    if (wasDeterminate != sSetDeterminate) invalidateProjection();
    uint64_t publication = SGPlayerPublicationSerial();
    NSUInteger epoch = sSetEpoch, session = sQueueSessionGeneration;
    BOOL (^current)(void) = ^{ return (BOOL)(source == sessionPlayer && publication == SGPlayerPublicationSerial() &&
        session == sQueueSessionGeneration && epoch == sSetEpoch); };
    BOOL paused = state.isPaused && !sWasPaused;
    sWasPaused = state.isPaused;
    BOOL intended = sIntent && (sameTrack(state.track,sIntent.target) || carries(state.track,sIntent.proof));
    SPTPlayerTrack *jump = nil;
    if (!sSetDeterminate && !isCoreQueued(state.track)) abandonIntent(NO);
    else jump = acceptArrival(state);
    BOOL preparedJump = jump != nil;
    NSString *arrival = trackKey(state.track);
    BOOL skipRemoved = NO;
    if (![arrival isEqual:sLastArrival]) {
        BOOL backward = sameTrack(sPreviousTarget,state.track);
        sPreviousTarget = nil;
        BOOL hidden = isHidden(state.track);
        SPTPlayerTrack *paired = state.future.firstObject;
        BOOL knownVoice = isCardRow(state.track) && hidden && sameTrack(state.track,[sCardTracks objectForKey:state.track.UID]) &&
            [state.track.UID isEqual:paired.UID] && ([sSetPage isEqual:paired.metadata[@"page_instance_id"]] ||
                [sSetInteraction isEqual:paired.metadata[@"interaction_id"]]);
        skipRemoved = sLastArrival && !backward && !intended && !state.isPaused && !sSkip && (sSetDeterminate || knownVoice) &&
            (isDJTrack(state.track) || (isCardRow(state.track) && hidden)) && !isCoreQueued(state.track) &&
            !manualPrefix(acceptedPhysical(state)) && !manualPrefix(state.future) && (hidden || wasPlayed(state.track.UID));
        sLastArrival = arrival;
        if (!skipRemoved && isDJTrack(state.track) && !isCoreQueued(state.track) && sSetDeterminate &&
            !sIntent && !sSkip && playedIndex(state.track.UID) == NSNotFound) [sPlayed addObject:state.track];
    }
    BOOL changed = updateProjection(state,acceptedPhysical(state));
    saveSession();
    if (skipRemoved && !jump) jump = wantedNext() ?: coreNextUnplayed(state);
    SGDJPlaybackIntent *planned = sIntent;
    if (landed) { SGDJPickCancel(); finishSegment(sSkip,YES); if (!current()) return; }
    if (landed || wasDeterminate != sSetDeterminate) refreshReaders();
    else if (changed) redrawSources();
    if (!current()) return;
    if (paused && !sSkip) SGDJPickCancel();
    if (jump || skipRemoved) {
        if (planned != sIntent || state.isPaused || sPickingSegment || prefixHasPriority()) return;
        if (preparedJump) {
            NSUInteger at = indexIn(state.future,jump);
            if (planned.phase != SGDJAwaitJump || !sameTrack(planned.prepared,jump) ||
                at == NSNotFound || !carries(state.future[at],planned.proof)) return;
            planned.phase = SGDJAwaitLanding;
            skipForward(state.future[at]); return;
        }
        if (jump && indexIn(state.future,jump) == NSNotFound) advanceTo(jump,YES);
        else skipForward(jump);
        return;
    }
    driveSegment(state);
    if (current() && !sIntent) queueAhead();
}
- (void)playerStateDidChange:(SPTPlayerState *)state {}
@end
