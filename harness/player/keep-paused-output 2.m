#import "../harness-fail.h"
#import "SpeedPitch.m"

SPTPlayerState *SGPlayerState(void) { return nil; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {}
void SGSpeedPitchSongValuesChanged(NSString *control) {}

enum { frames = 32 };
typedef struct { float left[frames], right[frames]; } Stereo;

static Output *stereoOutput(uintptr_t handle) {
    Output *output = outputFor((AudioUnit)handle);
    double rate = 12800;
    uint64_t bits;
    memcpy(&bits, &rate, sizeof bits);
    atomic_store(&output->hardware.rateBits, bits);
    atomic_store(&output->hardware.bytes, sizeof(float));
    atomic_store(&output->hardware.channels, 2);
    atomic_store(&output->hardware.flags, kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved);
    return output;
}

static void begin(Output *output) {
    AudioUnitRenderActionFlags flags = kAudioUnitRenderAction_PreRender;
    rendered(output, &flags, NULL, 0, frames, NULL);
}

static Stereo end(Output *output, BOOL silent) {
    Stereo pcm;
    for (int i = 0; i < frames; ++i) { pcm.left[i] = 0.5; pcm.right[i] = 0.75; }
    struct { AudioBufferList list; AudioBuffer second; } data =
        {{2, {{1, sizeof pcm.left, pcm.left}}}, {1, sizeof pcm.right, pcm.right}};
    AudioUnitRenderActionFlags flags = kAudioUnitRenderAction_PostRender;
    rendered(output, &flags, NULL, 0, frames, &data.list);
    HARNESS_CHECK(((flags & kAudioUnitRenderAction_OutputIsSilence) != 0) == silent);
    for (int i = 0; i < frames; ++i) {
        if (silent) HARNESS_CHECK(pcm.left[i] == 0 && pcm.right[i] == 0);
        else HARNESS_CHECK(pcm.left[i] > 0 && pcm.right[i] > 0);
    }
    return pcm;
}

static void balance(int percent) {
    [NSNotificationCenter.defaultCenter postNotificationName:SGOutputBalanceDidChange object:@(percent)];
}

static void handoff(BOOL hold, Stereo after[2]) {
    Output *old = stereoOutput(1), *next = stereoOutput(2);
    sg_music = old;
    SGPlayerSetGain(1);
    balance(0);
    begin(old); end(old, NO);
    SGPlayerSetGain(0.75);
    balance(50);
    begin(old); end(old, NO);
    SGPlayerSetHoldMuted(hold);
    SGPlayerSetGain(0.5);
    begin(old);
    sg_music = next;
    begin(next); end(next, hold);
    end(old, hold);
    SGPlayerSetGain(0.25);
    balance(-50);
    begin(old); end(old, hold);
    begin(next); end(next, hold);
    SGPlayerSetHoldMuted(NO);
    begin(old); after[0] = end(old, NO);
    begin(next); after[1] = end(next, NO);
    HARNESS_CHECK(after[0].right[0] > after[0].right[frames - 1]);
    HARNESS_CHECK(after[1].right[0] > after[1].right[frames - 1]);
    HARNESS_CHECK(after[1].left[0] < after[1].left[frames - 1]);
    sg_music = NULL;
    old->unit = next->unit = NULL;
}

int main(void) {
    @autoreleasepool {
        Stereo reference[2], released[2];
        handoff(NO, reference);
        handoff(YES, released);
        HARNESS_CHECK(memcmp(reference, released, sizeof reference) == 0);
        puts("PASS both final outputs silent during handoff; release matches advancing sleep fade and balance sample-for-sample");
    }
    return 0;
}
