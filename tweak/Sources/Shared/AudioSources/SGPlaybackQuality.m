#import "SGPlaybackQuality.h"
#import "SGAddons.h"
#import "SGAudioPresentation.h"
#import "Shared/Lossless/SGLossless.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Player/PlayerState.h"
#import <AVFoundation/AVFoundation.h>

static NSString *rateText(double rate) {
    return rate > 0 ? [NSString stringWithFormat:@"%g kHz", rate / 1000] : @"확인 불가";
}
NSDictionary<NSString *, NSString *> *SGPlaybackQualityInfo(void) {
    BOOL external = SGLosslessRendering();
    NSDictionary *info = external ? SGLosslessSourceInfo() : @{};
    double rate = [info[@"rate"] doubleValue];
    NSInteger bits = [info[@"bits"] integerValue];
    AudioStreamBasicDescription client = {0};
    BOOL knownClient = external && info.count && SGPlayerMusicClientFormat(&client) && client.mSampleRate > 0;
    double output = AVAudioSession.sharedInstance.sampleRate;
    if (!external) {
        id state = SGPlayerState();
        id report = [state respondsToSelector:NSSelectorFromString(@"playbackQuality")] ? [state valueForKey:@"playbackQuality"] : nil;
        id measuredRate = [report respondsToSelector:NSSelectorFromString(@"playingSampleRateHz")] ? [report valueForKey:@"playingSampleRateHz"] : nil;
        if ([measuredRate isKindOfClass:NSNumber.class]) rate = [measuredRate doubleValue];
    }
    // BitChord NerdStats.isHiRes: measured depth > 16 OR measured rate > 48 kHz.
    NSString *quality = external && info.count ? (rate > 48000 || bits > 16 ? @"고해상도 무손실" : @"무손실") : @"확인 불가";
    NSString *depth = bits > 0 ? [NSString stringWithFormat:@" · %ld비트", (long)bits] : @"";
    BOOL known = external && rate > 0 && knownClient && output > 0;
    BOOL converted = known && (fabs(rate - client.mSampleRate) > 0.5 || fabs(client.mSampleRate - output) > 0.5);
    NSString *source = external ? (SGAddonMediaInfo()[@"sourceName"] ?: @"로컬 파일") : @"Spotify";
    NSString *label = external && info.count ? quality : @"기본";
    return @{@"label": label,
             @"symbol": @"waveform",
             @"bits": bits > 0 ? [NSString stringWithFormat:@"%ld비트", (long)bits] : @"확인 불가",
             @"external": external && info.count ? @"1" : @"0",
             @"quality": external && info.count ? [quality stringByAppendingString:depth] : label,
             @"sourceRate": rateText(rate), @"outputRate": rateText(output),
             @"resampling": known ? (converted ? @"예" : @"아니요") : @"확인 불가", @"source": source};
}

