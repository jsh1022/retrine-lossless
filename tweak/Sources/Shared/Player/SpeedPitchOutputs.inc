#pragma mark - the outputs (sg_outputsLock)

static unsigned changingOutputs;

static BOOL onRenderThread(void) {
    pthread_t thread = pthread_self();
    for (int i = 0; i < kMaxOutputs; ++i)
        if (atomic_load(&sg_outputs[i].renderOwner) == thread) return YES;
    return NO;
}

static BOOL isRemoteIO(AudioUnit unit) {
    AudioComponentDescription description = {0};
    if (!unit || AudioComponentGetDescription(AudioComponentInstanceGetComponent(unit), &description) != noErr) return NO;
    return description.componentType == kAudioUnitType_Output && description.componentSubType == kAudioUnitSubType_RemoteIO;
}

static Output *outputOf(AudioUnit unit) {
    for (int i = 0; unit && i < kMaxOutputs; i++) if (atomic_load(&sg_outputs[i].unit) == unit) return &sg_outputs[i];
    return NULL;
}

static Output *outputFor(AudioUnit unit) {
    Output *output = outputOf(unit);
    for (int i = 0; !output && i < kMaxOutputs; i++) {
        if (atomic_load(&sg_outputs[i].unit) || (changingOutputs & (1u << i))) continue;
        output = &sg_outputs[i];
        atomic_store(&output->identity, ++sg_outputIdentity);
        atomic_store(&output->source, NULL);
        atomic_store(&output->taken, false);
        atomic_store(&output->running, false);
        atomic_store(&output->chunk, 1024);
        atomic_store(&output->loudAt, 0);
        output->sourceTime = 0;
        output->outputSettings = (SGOutputSettings){1, INFINITY, 0};
        output->outputEnvelope = (SGOutputEnvelope){1, 1};
        output->sleepGain = 1;
        atomic_store(&output->sleepStarting, true);
        output->musicBuffer = NO;
        output->filledMusic = NO;
        output->controlledMusic = NO;
        output->settledControlGen = 0;
        output->settledMusic = NO;
        SGOutputPublish(&output->outputPublication, output->outputSettings);
        output->event = (OutputEvent){0};
        output->baseRunning = false;
        output->pending = NULL;
        atomic_fetch_add(&output->unitGeneration, 1);
        output->listened = output->runningListened = output->runningCheckDeferred = output->notified = output->notifyAttempted = output->needsConnection = NO;
        atomic_store(&output->unit, unit);
        bumpControlGen();
    }
    if (!output) {
        static int logged;
        if (logged++ < 3) SGLog(@"audio: more than %d outputs at once, %p is left as Spotify made it", kMaxOutputs, unit);
    }
    return output;
}

static void releaseOutputs(void) {
    for (int i = 0; i < kMaxOutputs; ++i)
        if (changingOutputs & (1u << i)) atomic_store(&sg_outputs[i].renderOwner, NULL);
    changingOutputs = 0;
}

// A handoff may retire another output's DSP. Never keep a slot reserved while
// waiting for that reader, or close the processing gate while waiting for a slot.
static BOOL tryRouteChange(unsigned slots) {
    if (pthread_mutex_trylock(&sg_processingChanges)) return NO;
    unsigned idleGate = 0;
    if (!atomic_compare_exchange_strong(&sg_processing.state, &idleGate, SGRenderGateClosed)) {
        pthread_mutex_unlock(&sg_processingChanges);
        return NO;
    }
    for (int i = 0; i < kMaxOutputs; ++i) {
        if (!(slots & (1u << i))) continue;
        void *idle = NULL;
        if (!atomic_compare_exchange_strong(&sg_outputs[i].renderOwner, &idle, &changingOutputs)) {
            releaseOutputs();
            openProcessing();
            return NO;
        }
        changingOutputs |= 1u << i;
    }
    return YES;
}

static BOOL beginRouteChange(unsigned slots) {
    if (changingOutputs) return NO;
    const double maxWaitSeconds = 0.5;
    uint64_t start = mach_absolute_time();
    while (!tryRouteChange(slots)) {
        if (seconds(mach_absolute_time() - start) >= maxWaitSeconds) return NO;
        usleep(250);
    }
    return YES;
}

static void endRouteChange(void) {
    openProcessing();
    releaseOutputs();
}
