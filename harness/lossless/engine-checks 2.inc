static NSString *assetPath;
static double fixtureRate;
static dispatch_semaphore_t arrived, resume, inWait;
static dispatch_block_t beforeCommit, betweenBounds, delayedError, duringError;
static BOOL holdCapture, deferError;
static dispatch_time_t parkDelay;
static enum { Clock, Cancel, BeforeWait } parkMode;
static enum { Good, OpenFailure, SeekFailure, ReadFailure, EmptyFirst, PrefixFailure, LaterFailure } fault;
static ExtAudioFileRef playbackReader;
static unsigned searchSeeks, prefixReads;
static atomic_uint failuresReported;
static uint64_t reportedToken;

static void await(dispatch_semaphore_t s) {
    HARNESS_CHECK(!dispatch_semaphore_wait(s, dispatch_time(DISPATCH_TIME_NOW, 5*NSEC_PER_SEC)));
}
static void barriers(void) {
    arrived = dispatch_semaphore_create(0);
    resume = dispatch_semaphore_create(0);
    inWait = dispatch_semaphore_create(0);
}
static void interleaveSkip(void) {
    if (betweenBounds) { dispatch_block_t block = betweenBounds; betweenBounds = nil; block(); }
}
static float sample(uint64_t frame, BOOL rightChannel) {
    uint64_t i = frame / 16;
    return rightChannel ? ((int)(i * 631 % 10009) - 5000) / 32768.f : ((int)(i * 8191 % 20011) - 10000) / 32768.f;
}
static void blockAt(uint64_t frame, BOOL captureInput, BOOL replacement) {
    for (int i = 0; i < 512; ++i) {
        left[i] = captureInput ? sample(frame+i, NO) : -1;
        right[i] = captureInput ? sample(frame+i, YES) : 1;
    }
    struct { AudioBufferList list; AudioBuffer second; } b = {{2, {{1, sizeof left, left}}}, {1, sizeof right, right}};
    HARNESS_CHECK(installedSelector);
    installedSelector(kUnit, SGPlayerSourceEpoch(), frame, fixtureRate, 512, &b.list);
    if (!captureInput) for (int i = 0; i < 512; ++i) {
        HARNESS_CHECK(left[i] == (replacement ? sample(frame+i, NO) : -1));
        HARNESS_CHECK(right[i] == (replacement ? sample(frame+i, YES) : 1));
    }
}
static int captureClock(useconds_t delay) {
    if (holdCapture && sg_capState == kIdle) {
        HARNESS_CHECK(sg_capLength == 4*44100 && sg_capFill == 5000);
        holdCapture = NO;
        atomic_store(&sg_capturing, 0);
        return 0;
    }
    if (sg_capState == kArmed) {
        for (uint64_t f = 0; sg_capState == kArmed; f += 512) blockAt(f, YES, NO);
        return 0;
    }
    return usleep(delay);
}
static OSStatus testOpen(CFURLRef url, ExtAudioFileRef *file) {
    if (sg_reader.file && fault == OpenFailure) return kAudioFileFileNotFoundError;
    OSStatus status = ExtAudioFileOpenURL(url, file);
    if (!status && sg_reader.file) playbackReader = *file;
    return status;
}
static OSStatus testSeek(ExtAudioFileRef file, SInt64 at) {
    if (file == playbackReader && fault == SeekFailure) return kAudioFilePositionError;
    if (file == sg_reader.file) ++searchSeeks;
    return ExtAudioFileSeek(file, at);
}
static OSStatus testRead(ExtAudioFileRef file, UInt32 *frames, AudioBufferList *buffers) {
    // Enough valid samples for zero-padding the missing suffix to pass correlation.
    if (file == sg_reader.file && searchSeeks >= 2 && fault == PrefixFailure && ++prefixReads == 21) return kAudioFileUnspecifiedError;
    if (file == playbackReader) {
        if (fault == EmptyFirst) { *frames = 0; return noErr; }
        if (fault == ReadFailure) return kAudioFileUnspecifiedError;
        if (fault == LaterFailure && [NSThread.currentThread.name isEqual:@"spotifyglass.lossless.writer"]) {
            if (duringError) duringError();
            return kAudioFileUnspecifiedError;
        }
    }
    OSStatus status = ExtAudioFileRead(file, frames, buffers);
    if (file == playbackReader && beforeCommit) {
        dispatch_block_t b = beforeCommit; beforeCommit = nil; b();
    }
    return status;
}
static void testAsync(dispatch_queue_t q, dispatch_block_t b) {
    if (deferError && q == control()) { delayedError = [b copy]; return; }
    dispatch_async(q, b);
}
static long testPark(dispatch_semaphore_t wake, dispatch_time_t delay) {
    parkDelay = delay;
    dispatch_semaphore_signal(arrived);
    if (parkMode != Cancel) await(resume);
    if (parkMode != Clock) {
        dispatch_semaphore_signal(inWait);
        await(wake);
    }
    return 0;
}
static NSDictionary *runAnchor(uint64_t token, uint64_t epoch) {
    NSString *error;
    NSDictionary *result = SGLosslessAnchorReserved(token, epoch, assetPath, 0, &error);
    if (!result) HARNESS_CHECK(error.length);
    return result;
}
static uint64_t admit(void) {
    searchSeeks = prefixReads = 0;
    playbackReader = NULL;
    uint64_t epoch;
    return SGLosslessReserve(&epoch);
}
static void stop(void) {
    SGLosslessStop(YES);
    dispatch_sync(queue(), ^{});
    dispatch_sync(control(), ^{});
    dispatch_sync(dispatch_get_main_queue(), ^{});
    HARNESS_CHECK(!SGLosslessPlaying());
}
static void prepare(NSString *directory, int rate) {
    assetPath = [directory stringByAppendingPathComponent:[NSString stringWithFormat:@"%d.flac", rate]];
    sg_capRate = fixtureRate = rate;
    barriers();
}
static void precommitRace(BOOL changeEpoch) {
    uint64_t epoch = sourceEpoch, a = admit();
    beforeCommit = ^{ dispatch_semaphore_signal(arrived); await(resume); };
    dispatch_semaphore_t finished = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        HARNESS_CHECK(!runAnchor(a, epoch));
        dispatch_semaphore_signal(finished);
    });
    await(arrived);
    if (changeEpoch) ++sourceEpoch; else admit();
    blockAt(sg_capNext, NO, NO);
    dispatch_semaphore_signal(resume);
    await(finished);
    HARNESS_CHECK(!SGLosslessPlaying());
    stop();
}
static void exerciseRing(NSString *directory, int rate) {
    prepare(directory, rate);
    parkMode = Clock;
    NSString *original = [assetPath stringByAppendingString:@".open"];
    beforeCommit = ^{
        HARNESS_CHECK(rename(assetPath.fileSystemRepresentation, original.fileSystemRepresentation) == 0);
        HARNESS_CHECK([@"another file" writeToFile:assetPath atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
    };
    HARNESS_CHECK(runAnchor(admit(), sourceEpoch));
    await(arrived);
    uint64_t end = sg_ringEnd, start = sg_ringStart;
    uint64_t reading = MAX(atomic_load(&sg_readAt), start);
    uint64_t expectedPark = (uint64_t)(((end - reading - kRing/2) / (double)rate) * NSEC_PER_SEC);
    HARNESS_CHECK(llabs((int64_t)parkDelay - (int64_t)expectedPark) < NSEC_PER_SEC/1000);
    HARNESS_CHECK(parkDelay > (rate == 44100 ? 5*NSEC_PER_SEC : 2*NSEC_PER_SEC));
    HARNESS_CHECK(end - start <= kRing - kChunk && end - start >= kRing - 2*kChunk);
    dispatch_semaphore_t owner = dispatch_semaphore_create(0), release = dispatch_semaphore_create(0);
    dispatch_async(control(), ^{ dispatch_semaphore_signal(owner); await(release); });
    await(owner);
    blockAt(start, NO, YES);
    dispatch_semaphore_signal(release);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidReceiveMemoryWarningNotification object:nil];
    dispatch_sync(queue(), ^{});
    HARNESS_CHECK(!sg_coarse);
    // Leave exactly 1/8 second above half capacity at each client rate.
    uint64_t read = end - kRing/2 - rate/8;
    blockAt(read, NO, YES);
    dispatch_semaphore_signal(resume);
    await(arrived);
    HARNESS_CHECK(llabs((int64_t)parkDelay - (int64_t)(NSEC_PER_SEC/8)) < NSEC_PER_SEC/1000);
    HARNESS_CHECK(sg_ringEnd == end);
    blockAt(end - kRing/2, NO, YES);
    dispatch_semaphore_signal(resume);
    await(arrived);
    HARNESS_CHECK(sg_ringEnd >= end + 2*kChunk && sg_ringEnd <= sg_readAt + kRing - kChunk);
    for (uint64_t f = end - kRing/2; f < sg_ringEnd - 512; f += 512) blockAt(f, NO, YES);
    HARNESS_CHECK(rename(original.fileSystemRepresentation, assetPath.fileSystemRepresentation) == 0);
    uint64_t gap = (uint64_t)rate*32 - rate/2;
    dispatch_group_t writer = sg_writer;
    betweenBounds = ^{
        dispatch_semaphore_signal(resume);
        HARNESS_CHECK(!dispatch_group_wait(writer, dispatch_time(DISPATCH_TIME_NOW, 5*NSEC_PER_SEC)));
    };
    blockAt(gap, NO, NO);
    HARNESS_CHECK(SGLosslessPlaying());
    blockAt((uint64_t)rate*32 - 512, NO, YES);
    blockAt((uint64_t)rate*32, NO, NO);
    HARNESS_CHECK(!SGLosslessPlaying() && !failuresReported);
    stop();
}
static void runEngineChecks(NSString *directory) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30*NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        HARNESS_FAIL(@"engine worker or owner failed to finish");
    });
    [NSNotificationCenter.defaultCenter addObserverForName:SGLosslessWriterFailed object:nil queue:nil usingBlock:^(NSNotification *note) {
        reportedToken = [note.object unsignedLongLongValue]; ++failuresReported;
    }];
    prepare(directory, 44100);
    NSString *candidate = [directory stringByAppendingPathComponent:@"candidate.flac"];
    HARNESS_CHECK(!link(assetPath.fileSystemRepresentation, candidate.fileSystemRepresentation));
    parkMode = Cancel;
    NSString *error;
    HARNESS_CHECK(SGLosslessAnchor(candidate, 0, &error) && SGLosslessPlaying());
    await(inWait);
    blockAt(sg_capNext, NO, YES);
    SGLosslessStop(NO);
    dispatch_sync(queue(), ^{});
    NSString *other = [directory stringByAppendingPathComponent:@"silent.flac"];
    HARNESS_CHECK(!rename(other.fileSystemRepresentation, candidate.fileSystemRepresentation));
    HARNESS_CHECK(!SGLosslessAnchor(candidate, 0, &error) && [error hasPrefix:@"no match"] && !SGLosslessPlaying());
    blockAt(sg_capNext, NO, NO);
    stop();
    barriers();
    sg_capLength = 4*44100; sg_capFill = 5000; sg_capturing = 1; holdCapture = YES;
    uint64_t token = admit();
    HARNESS_CHECK(record(1, token, sourceEpoch, &error) && !holdCapture && sg_capFill == 44100);
    releaseCapture();
    uint64_t b = admit();
    HARNESS_CHECK(!runAnchor(token, sourceEpoch) && SGLosslessCurrent(b, sourceEpoch));
    stop();
    precommitRace(NO);
    precommitRace(YES);
    for (fault = OpenFailure; fault <= PrefixFailure; ++fault) {
        HARNESS_CHECK(!runAnchor(admit(), sourceEpoch) && !SGLosslessPlaying());
        if (fault == PrefixFailure) HARNESS_CHECK(prefixReads == 21);
        stop();
    }
    fault = Good;
    exerciseRing(directory, 44100);
    exerciseRing(directory, 96000);
    for (int mode = 0; mode < 5; ++mode) {
        prepare(directory, 44100);
        parkMode = (mode == 0 || mode == 2) ? BeforeWait : Cancel;
        token = admit();
        HARNESS_CHECK(runAnchor(token, sourceEpoch));
        await(arrived);
        if (parkMode == Cancel) await(inWait);
        if (mode == 0) SGLosslessStop(NO);
        else if (mode == 1) { ++sourceEpoch; SGLosslessSourceChanged(); }
        else if (mode == 2) { SGPlayerInvalidateSource(); dispatch_sync(invalidationQueue(), ^{}); }
        else if (mode == 3) SGPlayerInvalidateSource();
        else admit();
        blockAt(sg_capNext, NO, NO);
        if (parkMode != Cancel) dispatch_semaphore_signal(resume);
        dispatch_sync(queue(), ^{
            if (sg_writer) HARNESS_CHECK(!dispatch_group_wait(sg_writer, dispatch_time(DISPATCH_TIME_NOW, 5*NSEC_PER_SEC)));
        });
        HARNESS_CHECK(!SGLosslessPlaying());
        stop();
        HARNESS_CHECK(atomic_load(&installedObserver) == NULL);
    }
    // A delayed bare invalidation from an earlier epoch must not retire a newer committed writer.
    prepare(directory, 44100);
    parkMode = Cancel;
    token = admit();
    HARNESS_CHECK(runAnchor(token, sourceEpoch));
    await(inWait);
    SGPlayerSourceInvalidated delayedInvalidation = atomic_load(&installedObserver);
    HARNESS_CHECK(delayedInvalidation != NULL);
    atomic_fetch_add(&sourceEpoch, 1);
    uint64_t newerEpoch = sourceEpoch;
    uint64_t newerToken = admit();
    HARNESS_CHECK(runAnchor(newerToken, newerEpoch));
    await(inWait);
    delayedInvalidation();
    HARNESS_CHECK(SGLosslessCurrent(newerToken, newerEpoch) && SGLosslessPlaying());
    blockAt(sg_capNext, NO, YES);
    stop();
    HARNESS_CHECK(atomic_load(&installedObserver) == NULL);
    for (int stale = 0; stale < 2; ++stale) {
        prepare(directory, 44100);
        uint64_t epoch = sourceEpoch;
        token = admit(); deferError = stale; fault = LaterFailure;
        HARNESS_CHECK(runAnchor(token, epoch));
        dispatch_sync(queue(), ^{ if (sg_writer) dispatch_group_wait(sg_writer, DISPATCH_TIME_FOREVER); });
        dispatch_sync(control(), ^{});
        dispatch_sync(dispatch_get_main_queue(), ^{});
        fault = Good; deferError = NO;
        if (stale) {
            HARNESS_CHECK(delayedError);
            parkMode = Cancel;
            b = admit();
            HARNESS_CHECK(runAnchor(b, epoch));
            await(inWait);
            dispatch_sync(control(), delayedError); delayedError = nil;
            dispatch_sync(dispatch_get_main_queue(), ^{});
            HARNESS_CHECK(SGLosslessCurrent(b, epoch) && SGLosslessPlaying());
        } else HARNESS_CHECK(reportedToken == token && !SGLosslessPlaying());
        HARNESS_CHECK(sourceEpoch == epoch && failuresReported == 1);
        stop();
    }
    prepare(directory, 44100);
    uint64_t epoch = sourceEpoch;
    duringError = ^{ dispatch_semaphore_signal(arrived); await(resume); };
    fault = LaterFailure;
    HARNESS_CHECK(runAnchor(admit(), epoch));
    await(arrived);
    SGLosslessStop(YES);
    dispatch_semaphore_signal(resume);
    dispatch_sync(queue(), ^{});
    dispatch_sync(control(), ^{});
    dispatch_sync(dispatch_get_main_queue(), ^{});
    HARNESS_CHECK(sourceEpoch == epoch && failuresReported == 1 && !SGLosslessPlaying());
}
