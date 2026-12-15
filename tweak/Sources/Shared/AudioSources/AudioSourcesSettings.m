#import "Core/SGLocalize.h"
#import "SGAddons.h"
#import "SGAddonDiagnostics.h"
#import "SGWireGuard.h"
#if SG_WIREGUARD
#import "Shared/WireGuard/SGWGSettingsController.h"
#endif
#import "SGSourceSecrets.h"
#import "SGAudioPresentation.h"
#import "Shared/Lossless/SGLossless.h"
#import "Shared/Lossless/SGWiredOutput.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static void message(NSString *title, NSString *text) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    SGShowAudioController(alert);
}

static SGModRow *addonPlaybackModeRow(void) {
    SGModRow *row = SGChoiceRow(@"재생 방식", nil, SGKeyAddonPlaybackMode,
        @[@"빠른 재생", @"연속 재생 우선", @"애드온 우선 재생"], SGAddonPlaybackContinuous);
    row.choiceNotes = @[
        @"애드온을 기다리지 않고 Spotify 기본 스트림으로 재생합니다.",
<<<<<<< HEAD
        @"바로 재생하며 다음 최대 3곡을 준비합니다. 준비 범위와 모바일 데이터 사용은 별도 설정을 따릅니다.",
=======
        @"재생은 바로 시작하고, 바로 다음 한 곡만 미리 준비합니다. 준비 범위와 모바일 데이터 사용은 별도 설정을 따릅니다.",
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
        @"애드온 음원을 먼저 기다립니다. 없거나 대기 시간을 넘기면 Spotify 기본 스트림으로 재생합니다.",
    ];
    row.chosen = ^(NSInteger index) { SGAddonSettingsChanged(SGKeyAddonPlaybackMode); };
    row.visible = ^BOOL { return SGRedesignedUIStored(); };
    return row;
}

static BOOL continuousPlayback(void) {
    return SGRedesignedUIStored() && SGInt(SGKeyAddonPlaybackMode, SGAddonPlaybackContinuous) == SGAddonPlaybackContinuous;
}

static UIViewController *addonPreparationPage(void) {
    SGModRow *autoSwitch = SGSwitchRow(@"재생 중 자동 음원 전환", @"정렬이 완료되면 준비된 음원으로 전환", SGKeyAddonAutoSwitch);
    autoSwitch.changed = ^(BOOL on) { SGAddonSettingsChanged(SGKeyAddonAutoSwitch); };
    autoSwitch.visible = ^BOOL { return continuousPlayback(); };
<<<<<<< HEAD
    SGModRow *prefetch = SGSwitchRow(@"다음 곡 사전 준비", @"다음 최대 3곡을 미리 준비", SGKeyAddonPrefetchEnabled);
=======
    SGModRow *prefetch = SGSwitchRow(@"다음 곡 사전 준비", @"바로 다음 한 곡만 미리 준비", SGKeyAddonPrefetchEnabled);
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
    prefetch.changed = ^(BOOL on) { SGAddonSettingsChanged(SGKeyAddonPrefetchEnabled); };
    prefetch.visible = autoSwitch.visible;
    SGModRow *wait = SGSliderRow(SGL(@"settings.audio_sources.wait.title", @"Addon wait time"), SGL(@"settings.audio_sources.wait.subtitle", @"Play from Spotify after the wait"), 5, 30, 1,
        ^double { return SGInt(SGKeyAddonWaitSeconds, 10); },
        ^(double value) { SGSetInt(SGKeyAddonWaitSeconds, lround(value)); SGAddonSettingsChanged(SGKeyAddonWaitSeconds); },
        ^NSString *(double value) { return [NSString stringWithFormat:@"%ld초", lround(value)]; });
    wait.visible = ^BOOL { return SGRedesignedUIStored() && SGInt(SGKeyAddonPlaybackMode, SGAddonPlaybackContinuous) == SGAddonPlaybackPrefer; };
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.audio_sources.preparation.title", @"Switching and prefetch") intro:nil sections:@[
        SGNotedSection(SGL(@"settings.audio_sources.continuous.title", @"Continuous playback"), @[autoSwitch, prefetch],
<<<<<<< HEAD
            SGL(@"settings.audio_sources.continuous.footer", @"On Wi-Fi, prepare the next track in full and up to 2 MiB of each of the following two tracks. Prefetch continues when automatic switching is off.")),
=======
            SGL(@"settings.audio_sources.continuous.footer", @"On Wi-Fi, prefetch the next track in full. No later tracks are prefetched. Prefetch continues when automatic switching is off.")),
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
        SGNotedSection(SGL(@"settings.audio_sources.addon_priority.title", @"Addon priority"), @[wait], SGL(@"settings.audio_sources.addon_priority.footer", @"Before switching, compare Spotify audio with the source to align playback position.")),
    ] footer:nil];
}

static UIViewController *addonDataPage(void) {
    SGModRow *cellular = SGOptionRow(@"모바일 데이터 사용", @"애드온 음원 다운로드 허용", SGKeyAddonCellular);
    cellular.changed = ^(BOOL on) { SGAddonSettingsChanged(SGKeyAddonCellular); };
    SGModRow *full = SGOptionRow(@"다음 곡 전체 준비", @"모바일 데이터로 바로 다음 곡 전체 다운로드", SGKeyAddonPrefetchCellular);
    full.changed = ^(BOOL on) { SGAddonSettingsChanged(SGKeyAddonPrefetchCellular); };
    full.visible = ^BOOL { return continuousPlayback() && SGFlag(SGKeyAddonPrefetchEnabled, YES); };
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.audio_sources.downloads.title", @"Downloads and data") intro:nil sections:@[
        SGNotedSection(SGL(@"settings.audio_sources.mobile_data.title", @"Mobile data"), @[cellular], SGL(@"settings.audio_sources.mobile_data.footer", @"When off, downloads use unmetered connections only. Audio files are limited to 128 MiB.")),
        SGNotedSection(SGL(@"settings.audio_sources.prefetch.title", @"Prefetch"), @[full], SGL(@"settings.audio_sources.prefetch.footer", @"Mobile data use must also be on. When off, only the beginning is prefetched. On Wi-Fi, the next track is prepared in full.")),
    ] footer:nil];
}

static UIViewController *addonOutputPage(void) {
    SGModRow *wired = SGOptionRow(@"유선 원본 출력", @"원본 샘플레이트와 음량 유지 시도", SGKeyWiredSourceOutput);
    wired.changed = ^(BOOL on) { SGAddonSettingsChanged(SGKeyWiredSourceOutput); };
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.audio_sources.wired_output.title", @"Wired output") intro:nil sections:@[
        SGNotedSection(SGL(@"settings.audio_sources.output_mode.title", @"Output mode"), @[wired], SGL(@"settings.audio_sources.wired_output.footer", @"Experimental. Switching may briefly interrupt playback or increase volume. Bit-perfect output is not guaranteed.")),
        SGSection(SGL(@"settings.audio_sources.current_output.title", @"Current output"), @[
            SGStatActionRow(@"출력 상태", @"탭하여 자세히 보기", ^NSString *{ return SGWiredOutputStatus()[@"state"]; }, ^{
                message(SGL(@"settings.audio_sources.wired_output.title", @"Wired output"), SGWiredOutputStatus()[@"detail"]);
            }),
        ]),
    ] footer:nil];
}

static UIViewController *addonNetworkPage(void) {
    SGModRow *tunnel = SGOptionRow(SGL(@"settings.audio_sources.addon_wireguard.title", @"WireGuard for addons"), SGL(@"settings.audio_sources.addon_wireguard.subtitle", @"Applies only to addon lookups and downloads"), SGKeySourceWireGuard);
    tunnel.changed = ^(BOOL on) { SGAddonSettingsChanged(SGKeySourceWireGuard); };
<<<<<<< HEAD
    SGModRow *amazonTunnel = SGOptionRow(@"Amazon Music만 WireGuard 사용",
        @"기존 WireGuard 프로필 사용 · 앱을 다시 열면 다른 애드온은 직접 연결", SGWGKeyAmazonOnly);
=======
    SGModRow *amazonTunnel = SGOptionRow(SGL(@"settings.audio_sources.amazon_wireguard.title", @"Amazon Music only through WireGuard"),
        SGL(@"settings.audio_sources.amazon_wireguard.subtitle", @"Uses the existing WireGuard profile. Other addons connect directly after restarting the app."), SGWGKeyAmazonOnly);
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
    amazonTunnel.changed = ^(BOOL on) {
        if (on) {
            SGSetEnabled(SGKeySourceWireGuard, NO);
            SGWireGuardSetAppProxyActive(NO);
        }
        SGAddonSettingsChanged(SGKeySourceWireGuard);
    };
    SGModRow *proxy = SGPageRow(SGL(@"settings.audio_sources.wireguard_proxy.title", @"WireGuard proxy"), ^UIViewController *{ return SGWireGuardSettingsPage(); });
    proxy.searchKeywords = @"앱 프록시 프로필 가져오기 터널 DNS 검사 WireGuard app proxy Import profile";
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.audio_sources.network.title", @"Network and proxy") intro:nil sections:@[
        SGNotedSection(SGL(@"settings.audio_sources.addon_connection.title", @"Addon connection"), @[tunnel, amazonTunnel], SGL(@"settings.audio_sources.addon_connection.footer", @"Requires iOS 17 or later. Addons also use the app-wide proxy when it is on.")),
        SGSection(SGL(@"settings.audio_sources.profile_proxy.title", @"Profile and app proxy"), @[proxy]),
    ] footer:SGL(@"settings.audio_sources.credentials_backup.footer", @"Source URLs and WireGuard keys are excluded from settings backups.")];
}

UIViewController *SGAudioSourcesPage(void) {
    SGAddonSettingsChanged(nil);
    SGModRow *lossless = SGOptionRow(SGL(@"settings.audio_sources.lossless.title", @"Lossless playback"), SGL(@"settings.audio_sources.lossless.subtitle", @"Use FLAC or ALAC files and addon sources"), SGKeyLossless);
    SGModRow *enabled = SGOptionRow(@"애드온 음원 사용", @"등록한 소스에서 음원 준비", SGKeyAddons);
    enabled.changed = ^(BOOL on) {
        if (on && !SGFlag(SGKeyLossless, NO)) {
            SGSetEnabled(SGKeyLossless, YES);
            message(SGL(@"settings.audio_sources.restart.title", @"Restart Spotify"), SGL(@"settings.audio_sources.lossless.enabled_message", @"Lossless playback is on. Fully close and reopen Spotify to install the playback hooks."));
        }
        SGAddonSettingsChanged(SGKeyAddons);
    };
    SGModRow *sourceOrder = SGPageRow(@"음원 소스 관리", ^UIViewController *{ return SGAddonSourcesPage(); });
    sourceOrder.subtitle = @"추가 · 인증 · 순서 · 사용 여부";
    sourceOrder.searchKeywords = @"음원을 찾는 순서 소스 순서 무손실 소스 Source order Addon sources";
    SGModRow *parallel = SGOptionRow(@"최고 음질 우선", @"동시 조회 · 최대 10초 비교", SGKeyAddonParallelQuality);
    parallel.changed = ^(BOOL on) { SGAddonSettingsChanged(SGKeyAddonParallelQuality); };
    parallel.info = @"고해상도 무손실이 확인되면 바로 선택합니다. 끄면 설정한 소스 순서대로 조회합니다.";
    SGModRow *preparation = SGPageRow(@"전환 및 사전 준비", ^UIViewController *{ return addonPreparationPage(); });
    preparation.visible = ^BOOL { return SGRedesignedUIStored() && SGInt(SGKeyAddonPlaybackMode, SGAddonPlaybackContinuous) != SGAddonPlaybackFast; };
    SGModRow *data = SGPageRow(@"다운로드 및 데이터", ^UIViewController *{ return addonDataPage(); });
    data.value = ^NSString *{ return SGFlag(SGKeyAddonCellular, NO) ? @"모바일 허용" : @"모바일 꺼짐"; };
    SGModRow *output = SGPageRow(@"유선 출력", ^UIViewController *{ return addonOutputPage(); });
    output.value = ^NSString *{ return SGFlag(SGKeyWiredSourceOutput, NO) ? @"켜짐" : @"꺼짐"; };
    SGModRow *network = SGPageRow(@"네트워크 및 프록시", ^UIViewController *{ return addonNetworkPage(); });
    SGModRow *details = SGPageRow(@"상세 재생 정보", ^UIViewController *{ return SGPlaybackDetailsPage(); });
    SGModPage *page = [[SGModPage alloc] initWithTitle:SGL(@"settings.audio_sources.title", @"Audio sources") intro:nil sections:@[
        SGNotedSection(SGL(@"settings.audio_sources.playback.title", @"Playback"), @[
            SGWithTile(lossless, @"waveform", UIColor.systemBlueColor),
        ], SGL(@"settings.audio_sources.restart_footer", @"Restart Spotify after making changes.")),
        SGSection(SGL(@"settings.audio_sources.sources.title", @"Sources"), @[
            SGWithTile(enabled, @"puzzlepiece.extension.fill", UIColor.systemOrangeColor),
            SGWithTile(sourceOrder, @"music.note.list", UIColor.systemBlueColor),
            SGWithTile(parallel, @"bolt.horizontal.circle.fill", UIColor.systemPurpleColor),
        ]),
        SGSection(SGL(@"settings.audio_sources.playback_downloads.title", @"Playback and downloads"), @[
            SGWithTile(addonPlaybackModeRow(), @"play.fill", UIColor.systemPinkColor),
            SGWithTile(preparation, @"arrow.triangle.2.circlepath", UIColor.systemIndigoColor),
            SGWithTile(data, @"arrow.down.circle.fill", UIColor.systemGreenColor),
        ]),
        SGSection(SGL(@"settings.audio_sources.output_connection.title", @"Output and connection"), @[
            SGWithTile(output, @"headphones", UIColor.systemTealColor),
            SGWithTile(network, @"network", UIColor.systemCyanColor),
        ]),
        SGSection(SGL(@"settings.audio_sources.now_playing.title", @"Now playing"), @[
            SGWithTile(SGStatActionRow(@"준비 상태 및 로그", @"탭하여 자세히 보기", ^NSString *{ return SGAddonStatusSummary(); }, ^{ SGShowAddonPreparationDetails(); }), @"clock.arrow.circlepath", UIColor.systemGrayColor),
            SGWithTile(details, @"info.circle", UIColor.systemBlueColor),
            SGWithTile(SGActionRow(@"현재 곡 다시 시도", @"각 소스의 요청 제한 준수", ^{ SGAddonRetryCurrentTrack(); }), @"arrow.clockwise", UIColor.systemOrangeColor),
        ]),
    ] footer:SGL(@"settings.audio_sources.local_files.footer", @"Local files: Files app › Spotify › Lossless. If source preparation fails, Spotify playback continues.")];
    page.tiles = YES;
    return page;
}

UIViewController *SGWireGuardSettingsPage(void) {
#if SG_WIREGUARD
    return [SGWGSettingsController new];
#else
    return [[SGModPage alloc] initWithTitle:@"네트워크 및 프록시" intro:SGL(@"settings.audio_sources.wireguard.unavailable", @"This build does not include WireGuard.") sections:@[] footer:nil];
#endif
}
