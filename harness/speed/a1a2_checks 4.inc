// Focused A1 + A2 acceptance checks included by harness/speed/marked.m.

static atomic_uint a1StageCalls, a1ReaderCalls, a1SelectorCalls, a1NewSelectorCalls;
static atomic_uint_fast64_t a1SelectorEpoch, a1NewSelectorEpoch;
static OSStatus a1CountingStage(UInt32 frames, AudioBufferList *data, SGPlayerPull pull, void *context) {
    atomic_fetch_add(&a1StageCalls, 1);
    return pull(context, frames, data, NULL);
}
static void a1CountingReader(AudioUnitRenderActionFlags *flags, UInt32 frames, AudioBufferList *data) {
    atomic_fetch_add(&a1ReaderCalls, 1);
}
static void a1TestObserver(void) {}
static void a1TestSelector(AudioUnit unit, uint64_t epoch, double sourceFrame, double rate, UInt32 frames, AudioBufferList *data) {
    atomic_fetch_add(&a1SelectorCalls, 1);
    atomic_store(&a1SelectorEpoch, epoch);
}
static void a1NewTestSelector(AudioUnit unit, uint64_t epoch, double sourceFrame, double rate, UInt32 frames, AudioBufferList *data) {
    atomic_fetch_add(&a1NewSelectorCalls, 1);
    atomic_store(&a1NewSelectorEpoch, epoch);
}

static AudioUnit a2MakeUnit(OSType type, OSType subType) {
    AudioComponentDescription desc = {type, subType, kAudioUnitManufacturer_Apple, 0, 0};
    AudioUnit unit = NULL;
    AudioComponent comp = AudioComponentFindNext(NULL, &desc);
    HARNESS_CHECK(comp);
    HARNESS_CHECK(AudioComponentInstanceNew(comp, &unit) == noErr);
    return unit;
}

typedef struct {
    double rate;
    atomic_bool mute;
    AudioUnit converter, mixer, output;
} A2Chain;

static OSStatus a2Tone(void *refCon, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *ts,
                       UInt32 bus, UInt32 frames, AudioBufferList *data) {
    A2Chain *c = refCon;
    BOOL m = atomic_load(&c->mute);
    for (UInt32 b = 0; b < data->mNumberBuffers; ++b) {
        float *p = data->mBuffers[b].mData;
        for (UInt32 i = 0; i < frames; ++i) p[i] = m ? 0 : 0.1f;
    }
    if (m) *flags |= kAudioUnitRenderAction_OutputIsSilence;
    return noErr;
}

static OSStatus a2CallbackInput(void *refCon, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *ts,
                                UInt32 bus, UInt32 frames, AudioBufferList *data) {
    for (UInt32 b = 0; b < data->mNumberBuffers; ++b) {
        float *p = data->mBuffers[b].mData;
        for (UInt32 i = 0; i < frames; ++i) p[i] = 0.2f;
    }
    return noErr;
}

static void a2WireMixer(A2Chain *c) {
    c->mixer = a2MakeUnit(kAudioUnitType_Mixer, kAudioUnitSubType_MultiChannelMixer);
    AudioStreamBasicDescription fmt = {c->rate, kAudioFormatLinearPCM,
        kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved, 4, 1, 4, 2, 32, 0};
    UInt32 sl = 4096;
    HARNESS_CHECK(AudioUnitSetProperty(c->mixer, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &fmt, sizeof fmt) == noErr);
    HARNESS_CHECK(AudioUnitSetProperty(c->mixer, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &fmt, sizeof fmt) == noErr);
    HARNESS_CHECK(AudioUnitSetProperty(c->mixer, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &sl, sizeof sl) == noErr);
    AudioUnitConnection toMix = {c->converter, 0, 0}, toOut = {c->mixer, 0, 0};
    HARNESS_CHECK(AudioUnitSetProperty(c->mixer, kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, 0, &toMix, sizeof toMix) == noErr);
    HARNESS_CHECK(AudioUnitInitialize(c->mixer) == noErr);
    HARNESS_CHECK(AudioUnitSetProperty(c->output, kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, 0, &toOut, sizeof toOut) == noErr);
}

static void a2BuildChain(A2Chain *c, double rate, BOOL start) {
    memset(c, 0, sizeof *c);
    c->rate = rate;
    c->converter = a2MakeUnit(kAudioUnitType_FormatConverter, kAudioUnitSubType_AUConverter);
    c->output = a2MakeUnit(kAudioUnitType_Output, kAudioUnitSubType_RemoteIO);
    AURenderCallbackStruct cb = {a2Tone, c};
    HARNESS_CHECK(AudioUnitSetProperty(c->converter, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &cb, sizeof cb) == noErr);
    AudioStreamBasicDescription fmt = {rate, kAudioFormatLinearPCM,
        kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved, 4, 1, 4, 2, 32, 0};
    UInt32 sl = 4096;
    HARNESS_CHECK(AudioUnitSetProperty(c->converter, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &fmt, sizeof fmt) == noErr);
    HARNESS_CHECK(AudioUnitSetProperty(c->converter, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &fmt, sizeof fmt) == noErr);
    HARNESS_CHECK(AudioUnitSetProperty(c->converter, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &sl, sizeof sl) == noErr);
    HARNESS_CHECK(AudioUnitSetProperty(c->output, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &fmt, sizeof fmt) == noErr);
    HARNESS_CHECK(AudioUnitSetProperty(c->output, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &sl, sizeof sl) == noErr);
    HARNESS_CHECK(AudioUnitInitialize(c->converter) == noErr);
    a2WireMixer(c);
    HARNESS_CHECK(AudioUnitInitialize(c->output) == noErr);
    AudioUnitConnection toOut = {c->mixer, 0, 0};
    HARNESS_CHECK(AudioUnitSetProperty(c->output, kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, 0, &toOut, sizeof toOut) == noErr);
    if (start) HARNESS_CHECK(AudioOutputUnitStart(c->output) == noErr);
}

static void a2DestroyChain(A2Chain *c) {
    if (c->output) { AudioOutputUnitStop(c->output); AudioComponentInstanceDispose(c->output); c->output = NULL; }
    if (c->mixer) { AudioComponentInstanceDispose(c->mixer); c->mixer = NULL; }
    if (c->converter) { AudioComponentInstanceDispose(c->converter); c->converter = NULL; }
}

static OSStatus deliverFrames(Output *output, UInt32 frames, float *l, float *r, AudioUnitRenderActionFlags *outFlags) {
    struct { AudioBufferList list; AudioBuffer second; } data =
        {{2, {{1, frames * (UInt32)sizeof(float), l}}}, {1, frames * (UInt32)sizeof(float), r}};
    AudioTimeStamp stamp = {0};
    AudioUnitRenderActionFlags flags = kAudioUnitRenderAction_PreRender;
    rendered(output, &flags, &stamp, 0, frames, &data.list);
    flags = kAudioUnitRenderAction_OutputIsSilence;
    OSStatus st = feed(output, &flags, &stamp, 0, frames, &data.list);
    if (st == noErr) {
        flags |= kAudioUnitRenderAction_PostRender;
        rendered(output, &flags, &stamp, 0, frames, &data.list);
    }
    if (outFlags) *outFlags = flags;
    return st;
}

typedef struct {
    OSStatus statuses[4];
    AudioUnitRenderActionFlags flags[4];
    SourceReq reqs[64];
    unsigned reqCount;
    float pcmL[4][640];
    float pcmR[4][640];
} ParityCapture;

static void runParitySequence(Output *output, BOOL activePath, ParityCapture *cap) {
    memset(cap, 0, sizeof *cap);
    output->sourceTime = 0;
    nextFrame = 0;
    requestCount = 0;
    recordRequests = YES;
    const UInt32 counts[4] = {128, 585, 512, 256};
    for (int i = 0; i < 4; ++i) {
        if (activePath) bumpControlGen();
        forcedStatus = (i == 3) ? kAudioUnitErr_FailedInitialization : noErr;
        mode = (i == 2) ? Silent : Audible;
        for (UInt32 j = 0; j < counts[i]; ++j) { cap->pcmL[i][j] = 0.77f; cap->pcmR[i][j] = -0.77f; }
        cap->statuses[i] = deliverFrames(output, counts[i], cap->pcmL[i], cap->pcmR[i], &cap->flags[i]);
    }
    forcedStatus = noErr;
    mode = Audible;
    recordRequests = NO;
    cap->reqCount = requestCount;
    memcpy(cap->reqs, requestLog, requestCount * sizeof(SourceReq));
}

// Check 1: Idle parity and skip verification.
static void check1IdleParityAndSkip(void) {
    Output *output = music();
    HARNESS_CHECK(output && atomic_load(&output->taken));
    // Warm up one pull to settle output control.
    mode = Audible;
    HARNESS_CHECK(!deliver());
    HARNESS_CHECK(atomic_load(&sg_workMask) == 0);
    HARNESS_CHECK(output->settledControlGen == atomic_load(&sg_controlGen) && output->settledMusic == YES);
    atomic_store(&output->loudAt, 0);

    uint64_t gates0 = atomic_load(&sg_testGateEnters);
    uint64_t reads0 = atomic_load(&sg_testOutputReads);
    uint64_t played0 = atomic_load(&sg_playedMicros);
    uint64_t native0 = atomic_load(&output->nativeFrames);
    atomic_store(&a1StageCalls, 0);
    atomic_store(&a1ReaderCalls, 0);

    ParityCapture idleCap;
    runParitySequence(output, NO, &idleCap);

    // Verify all idle-skippable work was actually skipped.
    HARNESS_CHECK(atomic_load(&sg_testGateEnters) == gates0);
    HARNESS_CHECK(atomic_load(&sg_testOutputReads) == reads0);
    HARNESS_CHECK(atomic_load(&sg_playedMicros) == played0);
    HARNESS_CHECK(atomic_load(&output->nativeFrames) == native0);
    HARNESS_CHECK(atomic_load(&output->loudAt) == 0);
    HARNESS_CHECK(atomic_load(&a1StageCalls) == 0 && atomic_load(&a1ReaderCalls) == 0);
    HARNESS_CHECK(SGPlayerSourceStatus(NULL) == SGPlayerSourceStateUnknown);

    // Compare bit-for-bit against active pass-through path (stage + control active).
    SGPlayerSetStage(straight);
    ParityCapture activeCap;
    runParitySequence(output, YES, &activeCap);
    SGPlayerSetStage(NULL);

    HARNESS_CHECK(idleCap.reqCount == activeCap.reqCount && idleCap.reqCount == 7);
    for (unsigned r = 0; r < idleCap.reqCount; ++r) {
        HARNESS_CHECK(idleCap.reqs[r].count == activeCap.reqs[r].count);
        HARNESS_CHECK(idleCap.reqs[r].bus == activeCap.reqs[r].bus);
        HARNESS_CHECK(idleCap.reqs[r].sampleTime == activeCap.reqs[r].sampleTime);
    }
    const UInt32 counts[4] = {128, 585, 512, 256};
    for (int i = 0; i < 4; ++i) {
        HARNESS_CHECK(idleCap.statuses[i] == activeCap.statuses[i]);
        HARNESS_CHECK(idleCap.flags[i] == activeCap.flags[i]);
        if (i < 3) {
            HARNESS_CHECK(memcmp(idleCap.pcmL[i], activeCap.pcmL[i], counts[i] * sizeof(float)) == 0);
            HARNESS_CHECK(memcmp(idleCap.pcmR[i], activeCap.pcmR[i], counts[i] * sizeof(float)) == 0);
        }
    }
    // Flagged silent buffer cleared dirty samples and preserved OutputIsSilence.
    HARNESS_CHECK((idleCap.flags[2] & kAudioUnitRenderAction_OutputIsSilence) != 0);
    for (UInt32 j = 0; j < 512; ++j) HARNESS_CHECK(idleCap.pcmL[2][j] == 0 && idleCap.pcmR[2][j] == 0);
    HARNESS_CHECK(idleCap.statuses[3] == kAudioUnitErr_FailedInitialization);
    puts("PASS Check 1: idle parity (ordinary/oversized/flagged-silent/failed) and skip verification");
}

// Check 2a: Mid-buffer activation (stage & DSP enabled while pull is paused).
static void check2MidBufferActivation(void) {
    Output *output = music();
    pauseEntered = dispatch_semaphore_create(0);
    pauseRelease = dispatch_semaphore_create(0);
    mode = Audible;
    output->sourceTime = 0;
    nextFrame = 0;
    HARNESS_CHECK(!deliver());
    HARNESS_CHECK(atomic_load(&sg_workMask) == 0);

    // 2a-1: Enable Sing stage mid-pull.
    atomic_store(&a1StageCalls, 0);
    unsigned before = nextFrame;
    pauseNextPull = YES;
    __block OSStatus bgStatus = -1;
    dispatch_group_t g = dispatch_group_create();
    dispatch_group_async(g, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        struct { AudioBufferList list; AudioBuffer second; } data =
            {{2, {{1, sizeof left, left}}}, {1, sizeof right, right}};
        AudioTimeStamp stamp = {0};
        AudioUnitRenderActionFlags flags = 0;
        bgStatus = feed(output, &flags, &stamp, 0, block, &data.list);
    });
    dispatch_semaphore_wait(pauseEntered, DISPATCH_TIME_FOREVER);
    SGPlayerSetStage(a1CountingStage);
    dispatch_semaphore_signal(pauseRelease);
    dispatch_group_wait(g, DISPATCH_TIME_FOREVER);
    HARNESS_CHECK(bgStatus == noErr && nextFrame == before + block);
    HARNESS_CHECK(atomic_load(&a1StageCalls) == 0);
    for (unsigned i = 0; i < block; ++i) HARNESS_CHECK(left[i] == marker(before + i));
    // Next eligible buffer uses stage with contiguous frames.
    HARNESS_CHECK(!deliver());
    HARNESS_CHECK(atomic_load(&a1StageCalls) == 1 && nextFrame == before + 2 * block);
    for (unsigned i = 0; i < block; ++i) HARNESS_CHECK(left[i] == marker(before + block + i));
    SGPlayerSetStage(NULL);

    // 2a-2: Enable speed DSP mid-pull (A1-01: position accounts for remaining sounding frames after baseline).
    SPTPlayerState *state = SGPlayerState();
    rearmClock();
    atomic_store(&sg_playedMicros, 0);
    audibleFrames = 0;
    pulls = 0;
    before = nextFrame;
    pauseNextPull = YES;
    dispatch_group_async(g, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        struct { AudioBufferList list; AudioBuffer second; } data =
            {{2, {{1, sizeof left, left}}}, {1, sizeof right, right}};
        AudioTimeStamp stamp = {0};
        AudioUnitRenderActionFlags flags = 0;
        bgStatus = feed(output, &flags, &stamp, 0, block, &data.list);
    });
    dispatch_semaphore_wait(pauseEntered, DISPATCH_TIME_FOREVER);
    [state setValue:[NSDate date] forKey:@"timestamp"];
    [state setValue:@(audibleFrames / 44100.) forKey:@"positionAsOfTimestamp"];
    HARNESS_CHECK(SGTrySetPlayerSpeed(1.5));
    dispatch_semaphore_signal(pauseRelease);
    dispatch_group_wait(g, DISPATCH_TIME_FOREVER);
    HARNESS_CHECK(bgStatus == noErr && nextFrame == before + block && audibleFrames == block);
    for (unsigned i = 0; i < block; ++i) HARNESS_CHECK(left[i] == marker(before + i));
    HARNESS_CHECK(fabs(state.position - audibleFrames / 44100.) <= pulls * 1e-6);
    // Next eligible pull engages 1.5x DSP and keeps position continuous.
    unsigned beforeDSP = nextFrame;
    for (int i = 0; i < 8; ++i) HARNESS_CHECK(!deliver());
    HARNESS_CHECK(nextFrame - beforeDSP > 8 * block);
    HARNESS_CHECK(fabs(state.position - audibleFrames / 44100.) <= pulls * 1e-6);
    HARNESS_CHECK(SGTrySetPlayerSpeed(1.0));
    pthread_mutex_lock(&sg_outputsLock);
    invalidateDSPLocked();
    pthread_mutex_unlock(&sg_outputsLock);
    rearmClock();
    HARNESS_CHECK(atomic_load(&sg_workMask) == 0);
    puts("PASS Check 2a: mid-buffer stage & DSP activation (contiguous, position-accurate, no double pull)");
}

// Check 3: Post-render handoff (reselect + mute + sleep + balance + ramp to unity + first buffer after restart).
static atomic_bool restartObserved;
static atomic_uint restartSampleBits;
static atomic_uint restartSleepGainBits;
static Output *restartOutput;
static OSStatus captureFirstRestart(void *refCon, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *ts,
                                    UInt32 bus, UInt32 frames, AudioBufferList *data) {
    if (!(*flags & kAudioUnitRenderAction_PostRender) || bus != 0 || !frames) return noErr;
    float peak = 0;
    const float *samples = data->mBuffers[0].mData;
    for (UInt32 i = 0; samples && i < frames; ++i) peak = fmaxf(peak, fabsf(samples[i]));
    if (peak == 0) return noErr;
    if (!atomic_exchange(&restartObserved, true)) {
        uint32_t bits;
        memcpy(&bits, &peak, sizeof bits);
        atomic_store(&restartSampleBits, bits);
        float sg = restartOutput ? restartOutput->sleepGain : -1;
        memcpy(&bits, &sg, sizeof bits);
        atomic_store(&restartSleepGainBits, bits);
    }
    return noErr;
}

static void check3PostRenderHandoff(void) {
    Output *A = music();
    A2Chain chainB;
    a2BuildChain(&chainB, 44100, NO);
    Output *B = outputOf(chainB.output);
    HARNESS_CHECK(B && B != A && music() == B);

    // Move music back to A cleanly via MakeConnection on A, then settle both A (music) and B (non-music).
    AudioUnitConnection toA = {fixture, 0, 0};
    HARNESS_CHECK(AudioUnitSetProperty(atomic_load(&A->unit), kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, 0, &toA, sizeof toA) == noErr);
    HARNESS_CHECK(music() == A);

    float lA[block], rA[block], lB[block], rB[block];
    struct { AudioBufferList list; AudioBuffer second; } dA = {{2, {{1, sizeof lA, lA}}}, {1, sizeof rA, rA}};
    struct { AudioBufferList list; AudioBuffer second; } dB = {{2, {{1, sizeof lB, lB}}}, {1, sizeof rB, rB}};
    AudioTimeStamp ts = {0};
    AudioUnitRenderActionFlags fA, fB;

    // Settle A (music) and B (non-music) at unity.
    SGPlayerSetGain(1.0f);
    [NSNotificationCenter.defaultCenter postNotificationName:SGOutputBalanceDidChange object:@(0)];
    for (int i = 0; i < block; ++i) lA[i] = rA[i] = lB[i] = rB[i] = 0.4f;
    fA = kAudioUnitRenderAction_PreRender; rendered(A, &fA, &ts, 0, block, &dA.list);
    fA = kAudioUnitRenderAction_PostRender; rendered(A, &fA, &ts, 0, block, &dA.list);
    fB = kAudioUnitRenderAction_PreRender; rendered(B, &fB, &ts, 0, block, &dB.list);
    fB = kAudioUnitRenderAction_PostRender; rendered(B, &fB, &ts, 0, block, &dB.list);
    HARNESS_CHECK(A->settledControlGen == atomic_load(&sg_controlGen) && A->settledMusic == YES);
    HARNESS_CHECK(B->settledControlGen == atomic_load(&sg_controlGen) && B->settledMusic == NO);

    // 3a. Between PreRender and PostRender: reselect A -> B and arm DJ mute, then hold mute.
    for (int timed = 0; timed <= 1; ++timed) {
        fA = kAudioUnitRenderAction_PreRender; rendered(A, &fA, &ts, 0, block, &dA.list);
        fB = kAudioUnitRenderAction_PreRender; rendered(B, &fB, &ts, 0, block, &dB.list);
        AudioUnitConnection toB = {chainB.mixer, 0, 0};
        HARNESS_CHECK(AudioUnitSetProperty(chainB.output, kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, 0, &toB, sizeof toB) == noErr);
        HARNESS_CHECK(music() == B);
        uint64_t djTok = timed ? SGPlayerArmDJMute(5.0) : 0;
        if (!timed) SGPlayerSetHoldMuted(YES);
        for (int i = 0; i < block; ++i) lA[i] = rA[i] = lB[i] = rB[i] = 0.5f;
        fA = kAudioUnitRenderAction_PostRender; rendered(A, &fA, &ts, 0, block, &dA.list);
        fB = kAudioUnitRenderAction_PostRender; rendered(B, &fB, &ts, 0, block, &dB.list);
        HARNESS_CHECK((fA & kAudioUnitRenderAction_OutputIsSilence) != 0 && lA[0] == 0 && rA[block-1] == 0);
        HARNESS_CHECK((fB & kAudioUnitRenderAction_OutputIsSilence) != 0 && lB[0] == 0 && rB[block-1] == 0);
        if (timed) SGPlayerEndDJMute(djTok); else SGPlayerSetHoldMuted(NO);
        // Move back to A for next iteration.
        HARNESS_CHECK(AudioUnitSetProperty(atomic_load(&A->unit), kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, 0, &toA, sizeof toA) == noErr);
    }

    // 3a-expiry (A1-02): Expired DJ mute clears kWorkDJMute asynchronously without clearing a concurrent re-arm.
    SGPlayerArmDJMute(0.01);
    usleep(20000);
    for (int i = 0; i < block; ++i) lA[i] = rA[i] = 0.5f;
    fA = kAudioUnitRenderAction_PreRender; rendered(A, &fA, &ts, 0, block, &dA.list);
    fA = kAudioUnitRenderAction_PostRender; rendered(A, &fA, &ts, 0, block, &dA.list);
    HARNESS_CHECK(!(fA & kAudioUnitRenderAction_OutputIsSilence) && lA[0] == 0.5f);
    for (int w = 0; w < 200 && (atomic_load(&sg_workMask) & kWorkDJMute); ++w) usleep(2000);
    HARNESS_CHECK((atomic_load(&sg_workMask) & kWorkDJMute) == 0);
    // Re-arm immediately after an expiry signal: settled post-render must NEVER observe cleared kWorkDJMute.
    uint64_t rearmTok = SGPlayerArmDJMute(5.0);
    signalMuteExpired();
    usleep(20000);
    HARNESS_CHECK((atomic_load(&sg_workMask) & kWorkDJMute) != 0);
    for (int i = 0; i < block; ++i) lA[i] = rA[i] = 0.5f;
    fA = kAudioUnitRenderAction_PreRender; rendered(A, &fA, &ts, 0, block, &dA.list);
    fA = kAudioUnitRenderAction_PostRender; rendered(A, &fA, &ts, 0, block, &dA.list);
    HARNESS_CHECK((fA & kAudioUnitRenderAction_OutputIsSilence) != 0 && lA[0] == 0 && rA[block-1] == 0);
    SGPlayerEndDJMute(rearmTok);
    HARNESS_CHECK((atomic_load(&sg_workMask) & kWorkDJMute) == 0);

    // 3b. Between PreRender and PostRender: reselect A -> B, change sleep (0.5) and balance (+50).
    for (int i = 0; i < block; ++i) lA[i] = rA[i] = lB[i] = rB[i] = 0.4f;
    fA = kAudioUnitRenderAction_PreRender; rendered(A, &fA, &ts, 0, block, &dA.list);
    fA = kAudioUnitRenderAction_PostRender; rendered(A, &fA, &ts, 0, block, &dA.list);
    fB = kAudioUnitRenderAction_PreRender; rendered(B, &fB, &ts, 0, block, &dB.list);
    fB = kAudioUnitRenderAction_PostRender; rendered(B, &fB, &ts, 0, block, &dB.list);
    HARNESS_CHECK(A->settledMusic == YES && B->settledMusic == NO);

    fA = kAudioUnitRenderAction_PreRender; rendered(A, &fA, &ts, 0, block, &dA.list);
    fB = kAudioUnitRenderAction_PreRender; rendered(B, &fB, &ts, 0, block, &dB.list);
    AudioUnitConnection toB = {chainB.mixer, 0, 0};
    HARNESS_CHECK(AudioUnitSetProperty(chainB.output, kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, 0, &toB, sizeof toB) == noErr);
    HARNESS_CHECK(music() == B);
    SGPlayerSetGain(0.5f);
    [NSNotificationCenter.defaultCenter postNotificationName:SGOutputBalanceDidChange object:@(50)];
    for (int i = 0; i < block; ++i) lA[i] = rA[i] = lB[i] = rB[i] = 0.4f;
    // Retiring A: uses bufferBalance == 0 (L == R), slews sleep from 1.0 toward 0.5, cannot settle B.
    fA = kAudioUnitRenderAction_PostRender; rendered(A, &fA, &ts, 0, block, &dA.list);
    HARNESS_CHECK(fabsf(lA[0] - rA[0]) < 1e-6f && A->sleepGain < 1.0f && A->sleepGain > 0.5f);
    HARNESS_CHECK(A->settledControlGen == 0 && B->settledControlGen != atomic_load(&sg_controlGen));
    // Incoming B: beginsMusic + sleepStarting -> jumps straight to sleep 0.5 and live balance +50 (L=0.5, R=1.0).
    fB = kAudioUnitRenderAction_PostRender; rendered(B, &fB, &ts, 0, block, &dB.list);
    HARNESS_CHECK(fabsf(B->sleepGain - 0.5f) < 1e-5f);
    HARNESS_CHECK(fabsf(lB[0] - 0.4f * 0.5f * 0.5f) < 1e-4f && fabsf(rB[0] - 0.4f * 1.0f * 0.5f) < 1e-4f);
    HARNESS_CHECK(B->settledControlGen == 0);

    // 3c. Ramp back to unity: neutral target must NOT mark settled before ramp finishes.
    SGPlayerSetGain(1.0f);
    [NSNotificationCenter.defaultCenter postNotificationName:SGOutputBalanceDidChange object:@(0)];
    for (int i = 0; i < block; ++i) lB[i] = rB[i] = 0.4f;
    fB = kAudioUnitRenderAction_PreRender; rendered(B, &fB, &ts, 0, block, &dB.list);
    fB = kAudioUnitRenderAction_PostRender; rendered(B, &fB, &ts, 0, block, &dB.list);
    HARNESS_CHECK(B->sleepGain < 1.0f && B->settledControlGen == 0);
    int rampSteps = (int)ceil(rateOf(&B->hardware) * 0.65 / block) + 4;
    for (int s = 0; s < rampSteps; ++s) {
        for (int i = 0; i < block; ++i) lB[i] = rB[i] = 0.4f;
        fB = kAudioUnitRenderAction_PreRender; rendered(B, &fB, &ts, 0, block, &dB.list);
        fB = kAudioUnitRenderAction_PostRender; rendered(B, &fB, &ts, 0, block, &dB.list);
    }
    HARNESS_CHECK(B->sleepGain == 1.0f && B->balanceLeft == 1.0f && B->balanceRight == 1.0f);
    HARNESS_CHECK(B->settledControlGen == atomic_load(&sg_controlGen) && B->settledMusic == YES);

    // 3d. First buffer after real restart adopts sleepStarting immediately instead of skipping as settled.
    HARNESS_CHECK(AudioOutputUnitStart(chainB.output) == noErr);
    usleep(120000);
    HARNESS_CHECK(AudioOutputUnitStop(chainB.output) == noErr);
    // Register our observer AFTER SpeedPitch's render notify so we see post-control samples on restart.
    restartOutput = B;
    HARNESS_CHECK(AudioUnitAddRenderNotify(chainB.output, captureFirstRestart, NULL) == noErr);
    SGPlayerSetGain(0.25f);
    atomic_store(&restartObserved, false);
    HARNESS_CHECK(AudioOutputUnitStart(chainB.output) == noErr);
    for (int w = 0; w < 200 && !atomic_load(&restartObserved); ++w) usleep(5000);
    HARNESS_CHECK(atomic_load(&restartObserved));
    float gotSample, gotSleepGain;
    uint32_t bits = atomic_load(&restartSampleBits);
    memcpy(&gotSample, &bits, sizeof gotSample);
    bits = atomic_load(&restartSleepGainBits);
    memcpy(&gotSleepGain, &bits, sizeof gotSleepGain);
    // Source tone is 0.1f; immediate sleep 0.25f produces ~0.025f (not unity 0.1f or slow 1.0->0.25 slew).
    HARNESS_CHECK(fabsf(gotSleepGain - 0.25f) < 1e-4f);
    HARNESS_CHECK(fabsf(gotSample - 0.025f) < 0.005f);
    SGPlayerSetGain(1.0f);
    restartOutput = NULL;
    a2DestroyChain(&chainB);

    // Restore music to A.
    HARNESS_CHECK(AudioUnitSetProperty(atomic_load(&A->unit), kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, 0, &toA, sizeof toA) == noErr);
    HARNESS_CHECK(music() == A);
    puts("PASS Check 3: post-render handoff (reselect/mute/sleep/balance/ramp-to-unity/restart)");
}

// Check 4: Clock continuity (idle 1x -> 1.5x -> sustained 1x -> native handoff -> rejected speed) + lossless mid-pull handoff.
static void check4ClockAndLosslessHandoff(void) {
    Output *output = music();
    SPTPlayerState *state = SGPlayerState();
    rearmClock();
    atomic_store(&sg_playedMicros, 0);
    output->nativeBase = atomic_load(&output->nativeFrames);
    output->sourceTime = 0;
    nextFrame = 0;
    audibleFrames = 0;
    pulls = 0;
    mode = Audible;

    // Long idle 1x: kWorkClock stays 0, playedSeconds() stays 0, reported position matches content.
    for (int i = 0; i < 30; ++i) HARNESS_CHECK(!deliver());
    HARNESS_CHECK((atomic_load(&sg_workMask) & kWorkClock) == 0);
    HARNESS_CHECK(playedSeconds() == 0);
    [state setValue:[NSDate date] forKey:@"timestamp"];
    [state setValue:@(audibleFrames / 44100.) forKey:@"positionAsOfTimestamp"];
    HARNESS_CHECK(fabs(state.position - audibleFrames / 44100.) < 1e-6);

    // 1x -> 1.5x: clock activates and tracks independently counted sounding frames.
    HARNESS_CHECK(SGTrySetPlayerSpeed(1.5));
    HARNESS_CHECK((atomic_load(&sg_workMask) & kWorkClock) != 0);
    for (int i = 0; i < 32; ++i) HARNESS_CHECK(!deliver());
    double content = audibleFrames / 44100.;
    HARNESS_CHECK(fabs(state.position - content) <= pulls * 1e-6);

    // 1.5x -> sustained 1x (even after NeutralGrace ends): kWorkClock stays on and position stays continuous!
    HARNESS_CHECK(SGTrySetPlayerSpeed(1.0));
    pthread_mutex_lock(&sg_outputsLock);
    closeDSP();
    retireLocked();
    SGRenderGateOpen(&sg_dspGate);
    pthread_mutex_unlock(&sg_outputsLock);
    HARNESS_CHECK(!sg_dspUnit && (atomic_load(&sg_workMask) & kWorkClock) != 0);
    double beforeSustained = state.position;
    for (int i = 0; i < 32; ++i) HARNESS_CHECK(!deliver());
    content = audibleFrames / 44100.;
    HARNESS_CHECK(state.position > beforeSustained + 0.3);
    HARNESS_CHECK(fabs(state.position - content) <= pulls * 1e-6);

    // Route handoff to native (!taken) while clock is active: nativeFrames keeps counting sounding frames!
    AudioStreamBasicDescription fmt48 = {48000, kAudioFormatLinearPCM,
        kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved, 4, 1, 4, 2, 32, 0};
    HARNESS_CHECK(AudioUnitSetProperty(atomic_load(&output->unit), kAudioUnitProperty_StreamFormat,
                                       kAudioUnitScope_Input, 0, &fmt48, sizeof fmt48) == noErr);
    HARNESS_CHECK(!atomic_load(&output->taken) && (atomic_load(&sg_workMask) & kWorkClock) != 0);
    double hwRate = rateOf(&output->hardware);
    HARNESS_CHECK(hwRate > 0);
    uint64_t nativeBefore = atomic_load(&output->nativeFrames);
    struct { AudioBufferList list; AudioBuffer second; } data =
        {{2, {{1, sizeof left, left}}}, {1, sizeof right, right}};
    AudioTimeStamp stamp = {0};
    for (int i = 0; i < 16; ++i) {
        AudioUnitRenderActionFlags f = kAudioUnitRenderAction_PreRender;
        rendered(output, &f, &stamp, 0, block, &data.list);
        f = kAudioUnitRenderAction_PostRender;
        rendered(output, &f, &stamp, 0, block, &data.list);
    }
    HARNESS_CHECK(atomic_load(&output->nativeFrames) == nativeBefore + 16 * block);
    double expectedWithNative = content + (16.0 * block) / hwRate;
    HARNESS_CHECK(fabs(state.position - expectedWithNative) <= (pulls + 16) * 1e-5);

    // Seek/reset clears clock demand; rejected speed change on native route releases provisional clock demand.
    rearmClock();
    HARNESS_CHECK((atomic_load(&sg_workMask) & kWorkClock) == 0);
    HARNESS_CHECK(!SGTrySetPlayerSpeed(1.5));
    HARNESS_CHECK((atomic_load(&sg_workMask) & kWorkClock) == 0);

    // Restore 44.1 kHz mixer-fed route.
    AudioStreamBasicDescription fmt44 = {44100, kAudioFormatLinearPCM,
        kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved, 4, 1, 4, 2, 32, 0};
    HARNESS_CHECK(AudioUnitSetProperty(atomic_load(&output->unit), kAudioUnitProperty_StreamFormat,
                                       kAudioUnitScope_Input, 0, &fmt44, sizeof fmt44) == noErr);
    HARNESS_CHECK(atomic_load(&output->taken));

    // 4b. Lossless mid-pull handoff: activating observation + selector mid-pull cannot anchor/classify the old slice.
    SGPlayerSetSourceSelector(NULL);
    SGPlayerSetSourceInvalidatedObserver(NULL);
    HARNESS_CHECK((atomic_load(&sg_workMask) & (kWorkSourceObserve | kWorkSourceSelector)) == 0);
    HARNESS_CHECK(SGPlayerSourceStatus(NULL) == SGPlayerSourceStateUnknown);
    atomic_store(&a1SelectorCalls, 0);
    atomic_store(&a1SelectorEpoch, 0);
    output->sourceTime = 0;
    nextFrame = 0;
    pauseNextPull = YES;
    __block OSStatus bgStatus = -1;
    dispatch_group_t g = dispatch_group_create();
    dispatch_group_async(g, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        struct { AudioBufferList list; AudioBuffer second; } d =
            {{2, {{1, sizeof left, left}}}, {1, sizeof right, right}};
        AudioTimeStamp st = {0};
        AudioUnitRenderActionFlags fl = 0;
        bgStatus = feed(output, &fl, &st, 0, block, &d.list);
    });
    dispatch_semaphore_wait(pauseEntered, DISPATCH_TIME_FOREVER);
    SGPlayerSetSourceInvalidatedObserver(a1TestObserver);
    SGPlayerSetSourceSelector(a1TestSelector);
    uint64_t newEpoch = SGPlayerSourceEpoch();
    dispatch_semaphore_signal(pauseRelease);
    dispatch_group_wait(g, DISPATCH_TIME_FOREVER);
    HARNESS_CHECK(bgStatus == noErr);
    HARNESS_CHECK(atomic_load(&a1SelectorCalls) == 0);
    HARNESS_CHECK(SGPlayerSourceStatus(NULL) == SGPlayerSourceStateUnknown);
    // Next pull classifies Sounding and offers to selector with pre-pull newEpoch.
    HARNESS_CHECK(!deliver());
    HARNESS_CHECK(atomic_load(&a1SelectorCalls) >= 1 && atomic_load(&a1SelectorEpoch) == newEpoch);
    HARNESS_CHECK(SGPlayerSourceStatus(NULL) == SGPlayerSourceStateSounding);

    // 4c (A1-03): Changing selector mid-pull on Silent -> Sounding must NOT offer old samples to new selector.
    mode = Silent;
    HARNESS_CHECK(deliver());
    HARNESS_CHECK(SGPlayerSourceStatus(NULL) == SGPlayerSourceStateSilent);
    mode = Audible;
    atomic_store(&a1NewSelectorCalls, 0);
    atomic_store(&a1NewSelectorEpoch, 0);
    pauseNextPull = YES;
    dispatch_group_async(g, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        struct { AudioBufferList list; AudioBuffer second; } d =
            {{2, {{1, sizeof left, left}}}, {1, sizeof right, right}};
        AudioTimeStamp st = {0};
        AudioUnitRenderActionFlags fl = 0;
        bgStatus = feed(output, &fl, &st, 0, slice, &d.list);
    });
    dispatch_semaphore_wait(pauseEntered, DISPATCH_TIME_FOREVER);
    SGPlayerSetSourceSelector(a1NewTestSelector);
    uint64_t swappedEpoch = SGPlayerSourceEpoch();
    dispatch_semaphore_signal(pauseRelease);
    dispatch_group_wait(g, DISPATCH_TIME_FOREVER);
    HARNESS_CHECK(bgStatus == noErr && atomic_load(&a1NewSelectorCalls) == 0);
    // Next pull offers fresh samples to the new selector with current epoch.
    uint64_t nextEpoch = SGPlayerSourceEpoch();
    HARNESS_CHECK(nextEpoch >= swappedEpoch);
    HARNESS_CHECK(!deliver());
    HARNESS_CHECK(atomic_load(&a1NewSelectorCalls) >= 1 && atomic_load(&a1NewSelectorEpoch) == nextEpoch);
    SGPlayerSetSourceSelector(NULL);
    SGPlayerSetSourceInvalidatedObserver(NULL);

    // 4d (L01-04): Dropping the last observer during slice 1 of a 2-slice pull must leave classifier Unknown,
    // and reselect with no lossless interest must leave classifier untouched.
    SGPlayerSetSourceInvalidatedObserver(a1TestObserver);
    HARNESS_CHECK(SGPlayerSourceStatus(NULL) == SGPlayerSourceStateUnknown);
    pauseNextPull = YES;
    dispatch_group_async(g, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        struct { AudioBufferList list; AudioBuffer second; } d =
            {{2, {{1, sizeof left, left}}}, {1, sizeof right, right}};
        AudioTimeStamp st = {0};
        AudioUnitRenderActionFlags fl = 0;
        bgStatus = feed(output, &fl, &st, 0, block, &d.list);
    });
    dispatch_semaphore_wait(pauseEntered, DISPATCH_TIME_FOREVER);
    SGPlayerSetSourceInvalidatedObserver(NULL);
    dispatch_semaphore_signal(pauseRelease);
    dispatch_group_wait(g, DISPATCH_TIME_FOREVER);
    HARNESS_CHECK(bgStatus == noErr && SGPlayerSourceStatus(NULL) == SGPlayerSourceStateUnknown);
    uint64_t lifeBeforeReselect = 0, lifeAfterReselect = 0;
    HARNESS_CHECK(SGPlayerSourceStatus(&lifeBeforeReselect) == SGPlayerSourceStateUnknown);
    pthread_mutex_lock(&sg_outputsLock);
    reselect(YES, @"l01-04 off check");
    pthread_mutex_unlock(&sg_outputsLock);
    HARNESS_CHECK(SGPlayerSourceStatus(&lifeAfterReselect) == SGPlayerSourceStateUnknown
                  && lifeAfterReselect == lifeBeforeReselect);
    puts("PASS Check 4: clock continuity (idle/1.5x/sustained-1x/native/rejected) and lossless handoff/A1-03/L01-04");
}

// Check 5: A2 contender metering, IsRunning listener, callback-fed exclusion, rapid uninitialize/restart.
static void check5A2MeteringAndListener(void) {
    // Dispose the initial marked output so Check 5 starts with zero outputs.
    Output *orig = music();
    if (orig) {
        AudioUnit u = atomic_load(&orig->unit);
        AudioUnit s = atomic_load(&orig->source);
        if (u) AudioComponentInstanceDispose(u);
        if (s) AudioComponentInstanceDispose(s);
    }
    fixture = NULL;

    A2Chain cA, cB;
    a2BuildChain(&cA, 44100, YES);
    HARNESS_CHECK(!atomic_load(&multipleRunningOutputs) && (atomic_load(&sg_workMask) & kWorkMetering) == 0);

    // Callback-fed third output C: running, never a contender, never scanned, stays selectable.
    AudioUnit cOut = a2MakeUnit(kAudioUnitType_Output, kAudioUnitSubType_RemoteIO);
    AURenderCallbackStruct cbC = {a2CallbackInput, NULL};
    AudioStreamBasicDescription fmtC = {44100, kAudioFormatLinearPCM,
        kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved, 4, 1, 4, 2, 32, 0};
    HARNESS_CHECK(AudioUnitSetProperty(cOut, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &fmtC, sizeof fmtC) == noErr);
    HARNESS_CHECK(AudioUnitSetProperty(cOut, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &cbC, sizeof cbC) == noErr);
    HARNESS_CHECK(AudioUnitInitialize(cOut) == noErr);
    HARNESS_CHECK(AudioOutputUnitStart(cOut) == noErr);
    HARNESS_CHECK(!atomic_load(&multipleRunningOutputs) && (atomic_load(&sg_workMask) & kWorkMetering) == 0);
    HARNESS_CHECK(SGPlayerMusicOutput() == cA.output);

    // Start second connected output B -> 2 contenders -> metering active!
    a2BuildChain(&cB, 48000, YES);
    HARNESS_CHECK(atomic_load(&multipleRunningOutputs) && (atomic_load(&sg_workMask) & kWorkMetering) != 0);
    HARNESS_CHECK(SGPlayerMusicOutput() == cB.output);

    // Real sound-based handoff: mute B while A sounds -> silence timer switches music to A; C never scanned.
    Output *slotC = outputOf(cOut);
    atomic_store(&slotC->loudAt, 0);
    atomic_store(&cB.mute, true);
    for (int w = 0; w < 300 && SGPlayerMusicOutput() != cA.output; ++w) usleep(10000);
    HARNESS_CHECK(SGPlayerMusicOutput() == cA.output);
    HARNESS_CHECK(atomic_load(&slotC->loudAt) == 0);
    atomic_store(&cB.mute, false);

    // Disconnect B -> <2 contenders -> timer firings and scans stop.
    AudioUnitConnection none = {NULL, 0, 0};
    HARNESS_CHECK(AudioUnitSetProperty(cB.output, kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, 0, &none, sizeof none) == noErr);
    HARNESS_CHECK(!atomic_load(&multipleRunningOutputs) && (atomic_load(&sg_workMask) & kWorkMetering) == 0);
    dispatch_sync(sg_outputsQueue, ^{});
    uint64_t firesAfterDisconnect = atomic_load(&sg_testTimerFires);
    Output *slotA = outputOf(cA.output);
    atomic_store(&slotA->loudAt, 0);
    usleep(650000);
    HARNESS_CHECK(atomic_load(&sg_testTimerFires) == firesAfterDisconnect);
    HARNESS_CHECK(atomic_load(&slotA->loudAt) == 0);

    // Reconnect B -> 2 contenders -> timer firings & scans resume.
    AudioUnitConnection toB = {cB.mixer, 0, 0};
    HARNESS_CHECK(AudioUnitSetProperty(cB.output, kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, 0, &toB, sizeof toB) == noErr);
    HARNESS_CHECK(atomic_load(&multipleRunningOutputs) && (atomic_load(&sg_workMask) & kWorkMetering) != 0);
    usleep(650000);
    HARNESS_CHECK(atomic_load(&sg_testTimerFires) > firesAfterDisconnect);
    HARNESS_CHECK(atomic_load(&slotA->loudAt) != 0);

    // Dispose B's mixer -> <2 contenders -> metering stops; rewire fresh mixer -> resumes.
    HARNESS_CHECK(AudioComponentInstanceDispose(cB.mixer) == noErr);
    cB.mixer = NULL;
    HARNESS_CHECK(!atomic_load(&multipleRunningOutputs) && (atomic_load(&sg_workMask) & kWorkMetering) == 0);
    a2WireMixer(&cB);
    HARNESS_CHECK(atomic_load(&multipleRunningOutputs) && (atomic_load(&sg_workMask) & kWorkMetering) != 0);

    // Uninitialize B (no AudioOutputUnitStop!) -> IsRunning listener updates running=false -> metering stops.
    HARNESS_CHECK(AudioUnitUninitialize(cB.output) == noErr);
    Output *slotB = outputOf(cB.output);
    for (int w = 0; w < 200 && atomic_load(&slotB->running); ++w) usleep(5000);
    HARNESS_CHECK(!atomic_load(&slotB->running));
    HARNESS_CHECK(!atomic_load(&multipleRunningOutputs) && (atomic_load(&sg_workMask) & kWorkMetering) == 0);

    // Re-initialize and restart B -> resumes.
    HARNESS_CHECK(AudioUnitInitialize(cB.output) == noErr);
    HARNESS_CHECK(AudioOutputUnitStart(cB.output) == noErr);
    HARNESS_CHECK(atomic_load(&slotB->running));
    HARNESS_CHECK(atomic_load(&multipleRunningOutputs) && (atomic_load(&sg_workMask) & kWorkMetering) != 0);

    // Rapid uninitialize/restart: stale listener work must NOT undo newer start.
    for (int i = 0; i < 5; ++i) {
        HARNESS_CHECK(AudioUnitUninitialize(cB.output) == noErr);
        HARNESS_CHECK(AudioUnitInitialize(cB.output) == noErr);
        HARNESS_CHECK(AudioOutputUnitStart(cB.output) == noErr);
    }
    usleep(100000);
    dispatch_sync(sg_outputsQueue, ^{});
    HARNESS_CHECK(atomic_load(&slotB->running) && slotB->baseRunning);

    // Callback-fed third output C stays selectable once A and B stop.
    HARNESS_CHECK(AudioOutputUnitStop(cA.output) == noErr);
    HARNESS_CHECK(AudioOutputUnitStop(cB.output) == noErr);
    HARNESS_CHECK(SGPlayerMusicOutput() == cOut);

    // Stale listener callback against disposed unit must be ignored safely.
    uint64_t staleGen = atomic_load(&slotB->unitGeneration);
    AudioUnit staleUnit = cB.output;
    a2DestroyChain(&cB);
    checkOutputRunning(slotB, staleUnit, staleGen);
    HARNESS_CHECK(!atomic_load(&slotB->running) && !atomic_load(&slotB->unit));

    // A2-01: When disposal cannot be observed, IsRunning listener is NOT installed and Start/Stop hooks stay accurate.
    sg_observesDisposal = NO;
    A2Chain cNoDisp;
    a2BuildChain(&cNoDisp, 44100, YES);
    Output *slotNoDisp = outputOf(cNoDisp.output);
    HARNESS_CHECK(slotNoDisp && !slotNoDisp->runningListened && atomic_load(&slotNoDisp->running));
    HARNESS_CHECK(AudioOutputUnitStop(cNoDisp.output) == noErr);
    HARNESS_CHECK(!atomic_load(&slotNoDisp->running));
    HARNESS_CHECK(AudioOutputUnitStart(cNoDisp.output) == noErr);
    HARNESS_CHECK(atomic_load(&slotNoDisp->running));
    sg_observesDisposal = YES;
    a2DestroyChain(&cNoDisp);

    a2DestroyChain(&cA);
    AudioOutputUnitStop(cOut);
    AudioComponentInstanceDispose(cOut);
    puts("PASS Check 5: A2 contender metering, IsRunning listener, callback-fed exclusion & rapid restart");
}

void HarnessA1A2(void) {
    if (!SGPlayerSpeedAllowed()) {
        Output *o = music();
        HARNESS_FAIL(@"unavailable a1a2 source: %@, taken %d, verified %d", describe(o), o && atomic_load(&o->taken), o && verifiedFormat(o));
    }
    fixture = atomic_load(&music()->source);
    check1IdleParityAndSkip();
    check2MidBufferActivation();
    check3PostRenderHandoff();
    check4ClockAndLosslessHandoff();
    check5A2MeteringAndListener();
    puts("PASS all A1/A2 acceptance checks");
    exit(0);
}
