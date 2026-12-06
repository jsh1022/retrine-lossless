#import <Foundation/Foundation.h>
#import "Shared/AudioSources/SGHostedLossless.h"
#import "Shared/AudioSources/SGHostedAuthPolicy.h"
#import "Shared/AudioSources/SGAddonSegments.h"
#import "Shared/AudioSources/SGAddonProtocol.h"

static NSMutableDictionary *secrets;
NSString *SGSourceSecret(NSString *account) { return secrets[account]; }
BOOL SGSaveSourceSecret(NSString *account, NSString *value) { if (value) secrets[account]=value; else [secrets removeObjectForKey:account]; return YES; }
NSURLSessionConfiguration *SGSourceSessionConfiguration(NSString **reason) { return NSURLSessionConfiguration.ephemeralSessionConfiguration; }
BOOL SGFlag(NSString *key, BOOL fallback) { return fallback; }

static void require(BOOL ok, NSString *message) { if (!ok) { NSLog(@"FAIL: %@",message); exit(1); } }
static NSString *account(NSString *provider) { return [@"hosted-lossless." stringByAppendingString:provider]; }
static void session(NSString *provider) {
    secrets[account(provider)]=@"{\"expires_at\":\"2099-01-01T00:00:00Z\",\"session_id\":\"session-abc\",\"session_secret\":\"secret-xyz\",\"install_id\":\"install-1\"}";
}

int main(void) { @autoreleasepool {
    secrets=[NSMutableDictionary dictionary];
    require(SGHostedAuthNavigationAllowed([NSURL URLWithString:@"about:blank"],NO) && SGHostedAuthNavigationAllowed([NSURL URLWithString:@"about:srcdoc"],NO),@"Turnstile local child frames about:blank and about:srcdoc are allowed");
    require(!SGHostedAuthNavigationAllowed([NSURL URLWithString:@"about:blank"],YES) && !SGHostedAuthNavigationAllowed([NSURL URLWithString:@"about:srcdoc"],YES),@"local documents cannot navigate the top frame");
    require(SGHostedAuthNavigationAllowed([NSURL URLWithString:@"https://challenges.cloudflare.com/turnstile/frame"],NO) && !SGHostedAuthNavigationAllowed([NSURL URLWithString:@"https://challenges.cloudflare.com/turnstile/frame"],YES),@"Cloudflare challenge origin is allowed only in child frames");
    require(SGHostedAuthNavigationAllowed([NSURL URLWithString:@"https://api.zarz.moe/auth"],YES),@"broker HTTPS top-level navigation is allowed");
    for (NSString *badURL in @[@"https://user@api.zarz.moe/auth",@"https://api.zarz.moe.evil.test/auth",@"https://api-zarz.moe/auth",@"http://api.zarz.moe/auth",@"https://api.zarz.moe:444/auth"]) {
        require(!SGHostedAuthNavigationAllowed([NSURL URLWithString:badURL],YES),[NSString stringWithFormat:@"unsafe broker URL rejected: %@",badURL]);
    }
    require([SGHostedAuthGrant(@"gr_fixture-token") isEqual:@"gr_fixture-token"],@"raw gr_ grant accepted");
    require([SGHostedAuthGrant(@"mornye://session-grant?grant=gr_fixture-token") isEqual:@"gr_fixture-token"] &&
            [SGHostedAuthGrant(@"mornye://session-grant/?grant=gr_fixture-token") isEqual:@"gr_fixture-token"],@"exact mornye grant URLs with and without slash accepted");
    for (NSString *badGrant in @[@"mornye://session-grant?grant=gr_one&grant=gr_two",@"gr_bad token",@"mornye://evil-host?grant=gr_token",@"mornye://user:password@session-grant?grant=gr_token",@"mornye://session-grant?grant=gr_token#fragment"]) {
        require(!SGHostedAuthGrant(badGrant),[NSString stringWithFormat:@"malformed grant rejected: %@",badGrant]);
    }
    require(SGHostedProvider(@"amazon") && [SGHostedAppVersion(@"amazon") isEqual:@"amzn@2.3.12"],@"Amazon is listed as a hosted provider");
    __block NSUInteger unsupportedCalls=0;
    require(!SGHostedStream(@"amazon",@"not-a-track",^NSDictionary *(NSURLRequest *request){ unsupportedCalls++; return @{}; },nil) && unsupportedCalls==0,
            @"invalid Amazon track is rejected without network callbacks");
    NSString *amazonURL=@"https://media.test/track.flac";
    NSDictionary *directAmazon=@{@"audio":@{@"url":amazonURL,@"codec":@"FLAC"}};
    require([SGHostedStreamResponse(@"amazon",directAmazon)[@"url"] isEqual:amazonURL],@"accept direct Amazon FLAC");
    require(!SGHostedStreamResponse(@"amazon",@{@"audio":@{@"url":amazonURL,@"codec":@"flac",@"key":@"fixture"}}),@"reject encrypted Amazon FLAC");
    require(!SGHostedStreamResponse(@"amazon",@{@"audio":@{@"url":amazonURL,@"codec":@"aac"}}),@"reject lossy Amazon media");
    require(!SGHostedStreamResponse(@"amazon",@{@"audio":@{@"url":amazonURL,@"codec":@"flac",@"preview":@YES}}),@"reject Amazon previews");
    require(!SGHostedStreamResponse(@"amazon",@{@"audio":@{@"url":@"http://media.test/track.flac",@"codec":@"flac"}}),@"reject Amazon media without TLS");
    require([SGHostedStreamResponse(@"amazon",@{@"audio":@{@"url":amazonURL,@"codec":@" FLAC.24 ",@"drm":@"false"}}) isEqual:
            @{@"url":amazonURL,@"codec":@"flac"}],@"normalize Amazon's lossless codec without misreading a disabled DRM flag");
    require([SGHostedStreamResponse(@"amazon",@{@"audio":@{@"url":amazonURL}}) isEqual:@{@"url":amazonURL}],
            @"an absent codec leaves the Amazon file for decoder verification");
    require(!SGHostedStreamResponse(@"amazon",@{@"audio":@{@"url":amazonURL,@"encrypted":@"widevine"}}),
            @"an unknown or active protection value is never treated as off");
    NSDictionary *protectedAmazon=@{@"audio":@{@"url":@"https://media.test/protected.flac",@"codec":@"flac",@"drm":@"widevine"}};
    require([SGHostedStreamResponse(@"amazon",@{@"_amazonAudioResults":@[protectedAmazon,directAmazon]})[@"url"] isEqual:amazonURL],
            @"select a usable response entry without forwarding a protected stream");
    require(!SGHostedStreamResponse(@"amazon",@{@"_amazonAudioResults":@[protectedAmazon]}),@"all protected entries fail closed");


    NSDictionary *record=@{@"session_id":@"session-fixed-42",@"session_secret":@"test-secret-123"};
    NSData *body=[@"{\"id\":\"42\"}" dataUsingEncoding:NSUTF8StringEncoding];
    NSDate *date=[NSDate dateWithTimeIntervalSince1970:1767323045];
    NSDictionary *headers=SGHostedSignedHeaders(record,@"qobuz-web@1.2.21",@"POST",@"/v2/dl/qbz",body,date,@"00112233445566778899aabbccddeeff");
    require([headers[@"X-Zarz-Timestamp"] isEqual:@"2026-01-02T03:04:05.000Z"] && [headers[@"X-Zarz-Body-SHA256"] isEqual:@"8aa5b6751d68bd72901cea96bbbddca8624efa387d5442a63197d5fedb2b693d"],@"fixed body hash and timestamp");
    require([headers[@"X-Zarz-Signature"] isEqual:@"seEDnkmNgHA-7P4UYrL8Qir5SzhFINUADBehyuDe1mY"],@"independent Python HMAC-SHA256 rolling-key golden signature");
    for (NSString *variant in @[@"body",@"nonce",@"path",@"key"]) {
        NSData *b=[variant isEqual:@"body"] ? [@"different" dataUsingEncoding:NSUTF8StringEncoding] : body;
        NSString *n=[variant isEqual:@"nonce"] ? @"ffeeddccbbaa99887766554433221100" : @"00112233445566778899aabbccddeeff";
        NSString *p=[variant isEqual:@"path"] ? @"/v2/dl/other" : @"/v2/dl/qbz";
        NSDictionary *r=[variant isEqual:@"key"] ? @{@"session_id":@"session-fixed-42",@"session_secret":@"changed-secret"} : record;
        NSDictionary *changed=SGHostedSignedHeaders(r,@"qobuz-web@1.2.21",@"POST",p,b,date,n);
        require(![changed[@"X-Zarz-Signature"] isEqual:headers[@"X-Zarz-Signature"]],[variant stringByAppendingString:@" changes signature"]);
    }

    NSDictionary *qbz=SGHostedStreamResponse(@"qobuz",@{@"download_url":@"https://media.test/track.flac"});
    require([qbz[@"url"] isEqual:@"https://media.test/track.flac"] && [qbz[@"codec"] isEqual:@"flac"],@"Qobuz direct FLAC response");
    NSString *btsFLAC=@"{\"mimeType\":\"audio/flac\",\"urls\":[\"https://media.test/tidal.flac\"]}";
    NSString *btsALAC=@"{\"mimeType\":\"audio/alac\",\"urls\":[\"https://media.test/tidal.m4a\"]}";
    NSDictionary *tidal=SGHostedStreamResponse(@"tidal",@{@"data":@{@"assetPresentation":@"FULL",@"manifest":[[btsFLAC dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0]}});
    NSDictionary *alac=SGHostedStreamResponse(@"tidal",@{@"data":@{@"manifest":[[btsALAC dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0]}});
    require([tidal[@"codec"] isEqual:@"flac"] && [alac[@"codec"] isEqual:@"alac"],@"Tidal base64 BTS FLAC and ALAC");
    NSDictionary *aac=SGHostedStreamResponse(@"tidal",@{@"data":@{@"manifest":[[@"{\"mimeType\":\"audio/mp4\",\"urls\":[\"https://media.test/aac\"]}" dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0]}});
    NSDictionary *preview=SGHostedStreamResponse(@"tidal",@{@"data":@{@"assetPresentation":@"PREVIEW",@"manifest":[[btsFLAC dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0]}});
    require(!aac && !preview,@"reject AAC and PREVIEW assets");
    NSString *dashText=@"<MPD type=\"static\" mediaPresentationDuration=\"PT5S\"><Period duration=\"PT5S\"><AdaptationSet mimeType=\"audio/flac\"><Representation id=\"f\" bandwidth=\"1000\" codecs=\"flac\"><BaseURL>audio.flac</BaseURL><SegmentBase indexRange=\"0-99\"/></Representation></AdaptationSet></Period></MPD>";
    NSDictionary *dash=SGHostedStreamResponse(@"tidal",@{@"data":@{@"manifest":[[dashText dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0]}});
    require(dash && [SGAddonStreamTransport(dash) isEqual:@"dash"],@"DASH inline response is routed to DASH transport");
    NSDictionary *plan=SGAddonSegmentPlan([dash[@"manifestText"] dataUsingEncoding:NSUTF8StringEncoding],[NSURL URLWithString:dash[@"url"]],@"dash");
    require([plan[@"parts"] count]==1 && [[(NSURL *)plan[@"parts"][0][@"url"] absoluteString] isEqual:@"https://api.zarz.moe/audio.flac"],@"existing DASH SegmentPlan selects the FLAC progressive fixture");

    session(@"qobuz"); require(SGHostedVerified(@"qobuz"),@"valid saved session verifies");
    require(!SGHostedAuthenticationExpired(@"qobuz") && !SGHostedAuthenticationExpired(@"tidal"),@"valid and never-authenticated sources are not expired");
    secrets[account(@"deezer")]=@"{\"expires_at\":\"2000-01-01T00:00:00Z\",\"session_id\":\"old\",\"session_secret\":\"old-secret\"}";
    require(SGHostedAuthenticationExpired(@"deezer"),@"elapsed server expiry is detected locally");
    secrets[account(@"deezer")]=@"{\"expires_at\":\"malformed\",\"session_id\":\"old\",\"session_secret\":\"old-secret\"}";
    require(!SGHostedAuthenticationExpired(@"deezer"),@"unknown expiry cannot be guessed");
    SGHostedForget(@"deezer");

    __block NSUInteger index=0;
    NSDictionary *(^send)(NSURLRequest *)=^NSDictionary *(NSURLRequest *request) {
        index++;
        require([request valueForHTTPHeaderField:@"X-Zarz-Session"] && [request valueForHTTPHeaderField:@"X-Zarz-Signature"] && [request valueForHTTPHeaderField:@"X-Zarz-Nonce"],@"broker request is signed");
        if (index==1) {
            require([request.URL.path isEqual:@"/v2/tickets"] && [request.HTTPMethod isEqual:@"POST"],@"ticket call is first");
            NSDictionary *v=[NSJSONSerialization JSONObjectWithData:request.HTTPBody options:0 error:NULL];
            require([v[@"provider"] isEqual:@"qbz"] && [v[@"capability"] isEqual:@"download_ticket"] && [v[@"resource_hash"] length]==64,@"ticket request body carries Qobuz resource hash");
            return @{@"_http":@200,@"ticket_id":@"ticket-1"};
        }
        require(index==2 && [request.URL.path isEqual:@"/v2/dl/qbz"] && [[request valueForHTTPHeaderField:@"X-Zarz-Ticket"] isEqual:@"ticket-1"],@"download call follows ticket with ticket header");
        NSDictionary *v=[NSJSONSerialization JSONObjectWithData:request.HTTPBody options:0 error:NULL];
        require([v[@"id"] isEqual:@"42"] && [v[@"quality"] isEqual:@"hi-res-max"] && [v[@"upload_to_r2"] isEqual:@NO],@"Qobuz download request body");
        return @{@"_http":@200,@"download_url":@"https://media.test/result.flac"};
    };
    NSDictionary *stream=SGHostedStream(@"qobuz",@"42",send,nil);
    require(index==2 && [stream[@"codec"] isEqual:@"flac"],@"stream tickets then downloads and returns direct FLAC");

    session(@"tidal"); index=0;
    NSDictionary *(^tidalSend)(NSURLRequest *)=^NSDictionary *(NSURLRequest *request) {
        index++;
        require([request.URL.path isEqual:@"/v2/tickets"] || [request.URL.path isEqual:@"/v2/dl/tid"],@"Tidal requests remain on broker paths");
        if (index==1) return @{@"_http":@200,@"ticket_id":@"tid-ticket"};
        require([[request valueForHTTPHeaderField:@"X-Zarz-Ticket"] isEqual:@"tid-ticket"],@"Tidal download attaches ticket");
        return @{@"_http":@200,@"data":@{@"manifest":[[btsFLAC dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0]}};
    };
    require([SGHostedStream(@"tidal",@"987",tidalSend,nil)[@"codec"] isEqual:@"flac"] && index==2,@"Tidal stream flow");

    session(@"deezer"); index=0;
    NSDictionary *(^deezerSend)(NSURLRequest *)=^NSDictionary *(NSURLRequest *request) {
        index++;
        require([request valueForHTTPHeaderField:@"X-Zarz-Session"] && [request valueForHTTPHeaderField:@"X-Zarz-Signature"],@"Deezer broker call is signed");
        if (index==1) {
            require([request.URL.path isEqual:@"/v2/tickets"],@"Deezer requests ticket first");
            NSDictionary *body=[NSJSONSerialization JSONObjectWithData:request.HTTPBody options:0 error:NULL];
            require([body[@"provider"] isEqual:@"dzr"] && [body[@"capability"] isEqual:@"download_ticket"] &&
                    [body[@"resource_hash"] isEqual:@"0a4f49fc624bb235ed1ffffcce1bff35903590d39ece952c2348ab071ffca6f6"],@"Deezer ticket uses dzr provider and fixed track resource hash");
            return @{@"_http":@200,@"ticket_id":@"deezer-ticket"};
        }
        require(index==2 && [request.URL.path isEqual:@"/v2/dl/dzr"] && [[request valueForHTTPHeaderField:@"X-Zarz-Ticket"] isEqual:@"deezer-ticket"],@"Deezer download follows ticket at /dl/dzr");
        NSDictionary *body=[NSJSONSerialization JSONObjectWithData:request.HTTPBody options:0 error:NULL];
        require([body[@"id"] isEqual:@"123456"] && [body[@"url"] isEqual:@"https://www.deezer.com/track/123456"] && [body[@"type"] isEqual:@"track"],@"Deezer download body carries track URL and ID");
        return @{@"_http":@200,@"success":@YES,@"deezer_source_format":@"FLAC",@"direct_downloadable":@NO,@"deezer_encrypted":@YES,@"deezer_track_id":@123456,@"download_url":@"https://media.test/123456.flac"};
    };
    NSDictionary *deezerStream=SGHostedStream(@"deezer",@"123456",deezerSend,nil);
    require(index==2 && [deezerStream[@"url"] isEqual:@"https://media.test/123456.flac"] &&
            [deezerStream[@"hostedTransform"] isEqual:@"deezer"] && [deezerStream[@"mediaTrackID"] isEqual:@"123456"] && [deezerStream[@"codec"] isEqual:@"flac"],
            @"Deezer encrypted response maps to its transform descriptor");
    NSDictionary *deezerSearch=SGHostedSearch(@"deezer",@"fixture",^NSDictionary *(NSURLRequest *request) {
        require([request.URL.host isEqual:@"api.deezer.com"] && [request.URL.path isEqual:@"/search"] &&
                [[[NSURLComponents componentsWithURL:request.URL resolvingAgainstBaseURL:NO].queryItems filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"name == %@",@"q"]].firstObject.value isEqual:@"fixture"],
                @"Deezer public catalogue search URL and query");
        return @{@"_http":@200,@"data":@[@{@"id":@123456,@"title":@"Fixture",@"artist":@{@"name":@"Artist"},@"duration":@211,@"isrc":@"USABC2400001"}]};
    },nil);
    NSDictionary *deezerRow=[deezerSearch[@"tracks"] firstObject];
    require([deezerRow[@"id"] isEqual:@"123456"] && [deezerRow[@"artist"] isEqual:@"Artist"],@"Deezer catalogue maps numeric track ID and nested artist name");
    require([deezerRow[@"isrc"] isEqual:@"USABC2400001"],@"hosted catalogue preserves the track recording ID");

    NSString *recording=@"DEON11100701";
    for (NSString *provider in @[@"tidal",@"deezer",@"qobuz"]) {
        NSDictionary *result=SGHostedSearchByISRC(provider,recording,^NSDictionary *(NSURLRequest *request) {
            NSArray<NSURLQueryItem *> *args=[NSURLComponents componentsWithURL:request.URL resolvingAgainstBaseURL:NO].queryItems;
            NSMutableDictionary *query=[NSMutableDictionary dictionary];
            for (NSURLQueryItem *arg in args) if (arg.value) query[arg.name]=arg.value;
            NSDictionary *row=@{@"id":@42,@"title":@"One More Time",@"isrc":recording};
            if ([provider isEqual:@"tidal"]) {
                if ([request.URL.host isEqual:@"auth.tidal.com"]) return @{@"access_token":@"fixture",@"expires_in":@300};
                require([request.URL.path isEqual:@"/v1/tracks"] && [query[@"isrc"] isEqual:recording],@"Tidal uses the dedicated ISRC query");
                return @{@"items":@[row]};
            }
            if ([provider isEqual:@"deezer"]) {
                require([request.URL.path isEqual:[@"/track/isrc:" stringByAppendingString:recording]],@"Deezer directly requests the recording code");
                return row;
            }
            require([request.URL.path isEqual:@"/v2/qbz/track/search"] && [query[@"query"] isEqual:recording],@"Qobuz searches by the recording code");
            return @{@"tracks":@{@"items":@[row]}};
        },nil);
        require([[result[@"tracks"] firstObject][@"isrc"] isEqual:recording],@"ISRC path returns normalized candidate rows");
    }

    session(@"amazon"); index=0;
    NSDictionary *amazonSearch=SGHostedSearch(@"amazon",@"Fixture",^NSDictionary *(NSURLRequest *request) {
        index++;
        if (index==1) {
            require([request.URL.host isEqual:@"music.amazon.com"] && [request.URL.path isEqual:@"/config.json"] &&
                    [request.HTTPMethod isEqual:@"POST"],@"Amazon requests a public guest session first");
            return @{@"deviceId":@"fixture-device",@"sessionId":@"fixture-session",@"version":@"fixture-version",
                @"csrf":@{@"token":@"fixture-token",@"ts":@"42",@"rnd":@"1234"}};
        }
        require(index==2 && [request.URL.host isEqual:@"na.mesk.skill.music.a2z.com"] &&
                [request.URL.path isEqual:@"/api/showSearch"],@"Amazon uses the catalogue and does not send the Mornye session to it");
        require(![request valueForHTTPHeaderField:@"X-Zarz-Session"],@"catalogue does not receive broker credentials");
        NSDictionary *body=[NSJSONSerialization JSONObjectWithData:request.HTTPBody options:0 error:NULL];
        NSDictionary *headers=[NSJSONSerialization JSONObjectWithData:[body[@"headers"] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
        require([headers[@"x-amzn-session-id"] isEqual:@"fixture-session"],@"search uses the issued guest session");
        require([headers[@"x-amzn-os-version"] isEqual:@"1.0"] &&
                [headers[@"x-amzn-device-width"] integerValue]>0 && [headers[@"x-amzn-device-height"] integerValue]>0,
                @"Amazon search supplies the required OS version and search layout dimensions");
        NSArray *items=@[
            @{@"primaryText":@"Fixture",@"secondaryText1":@"Artist",@"secondaryText3":@"3:42",
                @"primaryTextLink":@{@"deeplink":@"/albums/B000000000?trackAsin=B012345678"}},
            @{@"primaryText":@"Album",@"secondaryText1":@"Artist",@"primaryLink":@{@"deeplink":@"/albums/B000000000"}},
            @{@"primaryText":@"고아를 위한 명절은 없다 (Orphans Have No Holidays)",@"secondaryText1":@"Hamo",
                @"primaryTextLink":@{@"deeplink":@"/tracks/B012345679"}},
            @{@"primaryText":@"고아를 위한 명절은 없다 (Live Version)",@"secondaryText1":@"Hamo",
                @"primaryTextLink":@{@"deeplink":@"/tracks/B012345670"}}
        ];
        return @{@"methods":@[@{@"widget":@{@"items":items}}]};
    },nil);
    NSArray *amazonRows=amazonSearch[@"tracks"];
    require([amazonSearch[@"albums"] isEqual:@[@{@"id":@"B000000000",@"title":@"Album",@"artist":@"Artist"}]],@"separate albums from concrete tracks");
    require(index==2 && amazonRows.count==3 && [amazonRows[0] isEqual:@{@"id":@"B012345678",@"title":@"Fixture",@"artist":@"Artist",@"duration":@222}],
            @"Amazon search extracts only concrete tracks and valid durations");
    NSDictionary *translation=amazonRows[1];
    require(!translation[@"duration"] && SGAddonTrackMatches(translation,translation[@"title"],@"hamo",123),
            @"an omitted Amazon duration is unknown and does not reject the track");
    require([translation[@"alternateTitle"] isEqual:@"고아를 위한 명절은 없다"] && !amazonRows[2][@"alternateTitle"],
            @"an English title translation supplies an alias while the live version keeps its title");
    index=0;
    NSDictionary *spotify=@{@"album_title":@"Fixture Album",@"track_number":@5,@"disc_number":@1};
    NSDictionary *exact=@{@"id":@"B012345678",@"title":@"노원 (NO ONE)",@"artist":@"Artist",@"duration":@222};
    NSMutableArray *queries=[NSMutableArray array];
    NSDictionary *found=SGHostedAmazonCandidate(@"NO ONE",@"Artist",222,spotify,^NSDictionary *(NSString *value, BOOL detail) {
        require(!detail,@"first lookup queries the catalogue");
        [queries addObject:value];
        return @{@"tracks":@[exact]};
    },^(NSString *stage){});
    require([found isEqual:exact] && [queries isEqual:@[@"NO ONE Artist"]],@"bilingual title hit avoids later queries");

    [queries removeAllObjects];
    NSDictionary *titleHit=@{@"id":@"B012345679",@"title":@"노원",@"artist":@"Different Credit",
                             @"album":@"Fixture Album",@"duration":@221,@"position":@5};
    found=SGHostedAmazonCandidate(@"노원",@"Artist",222,spotify,^NSDictionary *(NSString *value, BOOL detail) {
        [queries addObject:value];
        return @{@"tracks":[value isEqual:@"노원"] ? @[titleHit] : @[]};
    },^(NSString *stage){});
    require([found isEqual:titleHit] && [queries isEqual:@[@"노원 Artist",@"노원"]],@"title-only lookup uses matching album and position even if credit differs");

    [queries removeAllObjects];
    NSDictionary *albumHit=@{@"id":@"B012345670",@"title":@"NO ONE",@"artist":@"Artist",@"duration":@222,@"position":@5};
    found=SGHostedAmazonCandidate(@"노원",@"Artist",222,spotify,^NSDictionary *(NSString *value, BOOL detail) {
        [queries addObject:value];
        if (detail) return @{@"tracks":@[
            @{@"id":@"B012345671",@"artist":@"Artist",@"duration":@222,@"position":@4},albumHit
        ]};
        if ([value isEqual:@"Fixture Album"]) return @{@"albums":@[@{@"id":@"B000000000",@"title":value,@"artist":@"Artist"}]};
        return @{@"tracks":@[]};
    },^(NSString *stage){});
    require([found isEqual:albumHit] && [queries isEqual:@[@"노원 Artist",@"노원",@"Fixture Album",@"B000000000"]],
            @"album lookup follows both track queries and checks the position even for a different title");

    [queries removeAllObjects];
    found=SGHostedAmazonCandidate(@"노원",@"Artist",222,spotify,^NSDictionary *(NSString *value, BOOL detail) {
        [queries addObject:value];
        return nil;
    },^(NSString *stage){});
    require(!found && queries.count==1,@"connection failures do not generate more Amazon search requests");

    NSString *albumError=nil;
    NSDictionary *albumPage=SGHostedAmazonAlbum(@"B000000000",^NSDictionary *(NSURLRequest *request) {
        if ([request.URL.path isEqual:@"/config.json"])
            return @{@"deviceId":@"fixture-device",@"sessionId":@"fixture-session",@"version":@"1.0",
                     @"csrf":@{@"token":@"token",@"ts":@"42",@"rnd":@"random"}};
        require([request.URL.path isEqual:@"/api/showHome"],@"album details use the Amazon catalogue");
        NSDictionary *body=[NSJSONSerialization JSONObjectWithData:request.HTTPBody options:0 error:NULL];
        NSDictionary *deeplink=[NSJSONSerialization JSONObjectWithData:[body[@"deeplink"] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
        require([deeplink[@"deeplink"] isEqual:@"/albums/B000000000"],@"album details request the selected release");
        return @{@"methods":@[@{@"innerHTML":@"{\"@type\":\"MusicAlbum\",\"url\":\"https://music.amazon.com/albums/B000000000\",\"track\":[{\"@type\":\"MusicRecording\",\"url\":\"https://music.amazon.com/albums/B000000000?trackAsin=B012345670\",\"name\":\"NO ONE\",\"duration\":\"PT3M42S\",\"position\":5,\"byArtist\":{\"name\":\"Artist\"}}]}"}]};
    },&albumError);
    require(!albumError && [albumPage[@"tracks"] isEqual:@[
        @{@"id":@"B012345670",@"title":@"NO ONE",@"artist":@"Artist",@"duration":@222,@"position":@5,@"disc":@0}
    ]],@"Amazon album response yields a concrete track, position and duration");
    NSDictionary *amazonStream=SGHostedStream(@"amazon",@"B012345678",^NSDictionary *(NSURLRequest *request) {
        index++;
        NSDictionary *body=[NSJSONSerialization JSONObjectWithData:request.HTTPBody options:0 error:NULL];
        require([[request valueForHTTPHeaderField:@"X-Zarz-App-Version"] isEqual:@"amzn@2.3.12"],@"Amazon uses its provider protocol version");
        if (index==1) {
            require([request.URL.path isEqual:@"/v2/tickets"] && [body[@"provider"] isEqual:@"amazeamazeamaze"],@"Amazon requests a download ticket");
            return @{@"ticket_id":@"amazon-ticket"};
        }
        require(index==2 && [request.URL.path isEqual:@"/v2/dl/amazeamazeamaze"] &&
                [[request valueForHTTPHeaderField:@"X-Zarz-Ticket"] isEqual:@"amazon-ticket"] &&
                [body[@"asin"] isEqual:@"B012345678"] && [body[@"codec"] isEqual:@"flac"],@"Amazon ticket and ASIN are used for the FLAC request");
        return directAmazon;
    },nil);
    require(index==2 && [amazonStream[@"url"] isEqual:amazonURL],@"Amazon stream flow returns the direct FLAC URL");
    NSString *protectionError=nil;
    NSDictionary *protectedStream=SGHostedStream(@"amazon",@"B012345678",^NSDictionary *(NSURLRequest *request) {
        return [request.URL.path isEqual:@"/v2/tickets"] ? @{@"ticket_id":@"amazon-ticket"} :
            @{@"_amazonAudioResults":@[protectedAmazon]};
    },&protectionError);
    require(!protectedStream && [protectionError containsString:@"보호된 음원"],
            @"report actual protection on an Amazon response without a usable entry");
    NSString *missingURLError=nil;
    require(!SGHostedStream(@"amazon",@"B012345678",^NSDictionary *(NSURLRequest *request) {
        return [request.URL.path isEqual:@"/v2/tickets"] ? @{@"ticket_id":@"amazon-ticket"} : @{@"audio":@{@"codec":@"flac"}};
    },&missingURLError) && [missingURLError containsString:@"HTTPS 음원 주소"],
            @"a missing Amazon URL is reported separately from protection");


    SGHostedForget(@"qobuz"); __block NSUInteger calls=0; NSString *error=nil;
    require(!SGHostedVerified(@"qobuz") && !SGHostedSearch(@"qobuz",@"song",^NSDictionary *(NSURLRequest *r){ calls++; return @{}; },&error) && calls==0,@"missing session fails without network");
    session(@"qobuz"); calls=0;
    require(!SGHostedStream(@"qobuz",@"42",^NSDictionary *(NSURLRequest *r){ calls++; return @{@"_http":@401,@"code":@"INVALID_CREDENTIALS",@"origin":@"provider"}; },&error) && calls==1 && SGHostedVerified(@"qobuz"),@"provider 401 does not revoke the hosted session");
    require(!SGHostedAuthenticationExpired(@"qobuz"),@"provider error is not reported as session expiry");
    session(@"qobuz"); calls=0;
    require(!SGHostedStream(@"qobuz",@"42",^NSDictionary *(NSURLRequest *r){ calls++; return @{@"_http":@401,@"code":@"SESSION_INVALID"}; },&error) && calls==1 && !SGHostedVerified(@"qobuz"),@"gateway SESSION_INVALID revokes stored session");
    require(SGHostedAuthenticationExpired(@"qobuz"),@"confirmed gateway invalidation persists after credentials are revoked");
    SGHostedForget(@"qobuz");require(!SGHostedAuthenticationExpired(@"qobuz"),@"explicit source removal clears the expiry marker");
    session(@"qobuz"); calls=0;
    require(!SGHostedStream(@"qobuz",@"42",^NSDictionary *(NSURLRequest *r){ calls++; return @{@"_http":@428,@"code":@"VERIFY_REQUIRED"}; },&error) && calls==1 && !SGHostedVerified(@"qobuz"),@"gateway VERIFY_REQUIRED revokes stored session");
    require(SGHostedAuthenticationExpired(@"qobuz"),@"gateway verification requirement persists for next foreground notice");

    NSDate *soon=[NSDate dateWithTimeIntervalSinceNow:30*60];
    NSISO8601DateFormatter *dateFormatter=[NSISO8601DateFormatter new];
    dateFormatter.formatOptions=NSISO8601DateFormatWithInternetDateTime;
    secrets[account(@"qobuz")]=[NSString stringWithFormat:@"{\"expires_at\":\"%@\",\"session_id\":\"old-session\",\"session_secret\":\"old-secret\",\"install_id\":\"install-1\"}",[dateFormatter stringFromDate:soon]];
    calls=0;
    NSDictionary *search=SGHostedSearch(@"qobuz",@"fixture",^NSDictionary *(NSURLRequest *request) {
        calls++;
        if (calls==1) {
            require([request.URL.path isEqual:@"/v2/session/refresh"] && [request.HTTPMethod isEqual:@"POST"],@"near-expiry session refresh precedes search");
            require([[request valueForHTTPHeaderField:@"X-Zarz-Session"] isEqual:@"old-session"] && [request valueForHTTPHeaderField:@"X-Zarz-Signature"].length,@"refresh is signed with current credentials");
            return @{@"session_id":@"new-session",@"session_secret":@"new-secret",@"expires_at":@"2099-01-01T00:00:00Z"};
        }
        require(calls==2 && [request.URL.path isEqual:@"/v2/qbz/track/search"],@"catalogue search follows successful refresh");
        require([[request valueForHTTPHeaderField:@"X-Zarz-Session"] isEqual:@"new-session"] && [request valueForHTTPHeaderField:@"X-Zarz-Signature"].length,@"catalogue search uses refreshed session signature");
        return @{@"_http":@200,@"tracks":@{@"items":@[@{@"id":@"42",@"title":@"Fixture",@"streamable":@YES}]}};
    },&error);
    require(calls==2 && [search[@"tracks"] count]==1 && [[NSJSONSerialization JSONObjectWithData:[secrets[account(@"qobuz")] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL][@"session_id"] isEqual:@"new-session"],@"near-expiry session refresh saves credentials before search");

    secrets[account(@"qobuz")]=@"{\"expires_at\":\"2000-01-01T00:00:00Z\",\"session_id\":\"expired-session\",\"session_secret\":\"expired-secret\",\"install_id\":\"install-1\"}";
    calls=0; error=nil;
    require(!SGHostedSearch(@"qobuz",@"fixture",^NSDictionary *(NSURLRequest *request){ calls++; return @{}; },&error) && calls==0,@"expired session is rejected without attempting refresh or network search");
    SGHostedServerResponse(@"qobuz",429,nil);
    SGHostedServerResponse(@"qobuz",503,@"invalid");
    SGHostedServerResponse(@"qobuz",429,@"30 invalid");
    SGHostedServerResponse(@"qobuz",403,@"30");
    require(!SGHostedServerWaiting(@"qobuz"),@"only a supported server status and valid Retry-After can schedule a cooldown");

    NSArray<NSString *> *providers=SGHostedProviderIdentifiers();
    NSMutableSet<NSString *> *limited=[NSMutableSet set];
    for (NSString *provider in providers) {
        SGHostedServerResponse(provider,429,@"30");
        [limited addObject:provider];
        for (NSString *other in providers) {
            require(SGHostedServerWaiting(other)==[limited containsObject:other],@"each hosted source keeps only its own server cooldown");
        }
    }
    SGHostedServerResponse(@"other",429,@"30");
    require(!SGHostedServerWaiting(@"other"),@"unknown source cannot use a hosted cooldown");

    __block BOOL authFinished=NO;
    SGHostedBeginAuthentication(@"amazon",^(NSURL *challenge, NSString *error) {
        require(!challenge && [error containsString:@"재시도 대기 중"],@"authentication honors the cooldown for the same source");
        authFinished=YES;
    });
    NSDate *stop=[NSDate dateWithTimeIntervalSinceNow:2];
    while (!authFinished && stop.timeIntervalSinceNow>0) {
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    require(authFinished,@"cooling authentication fails before sending another request");

    NSLog(@"PASS: hosted signing, response decoding, DASH planning, broker ordering and session checks");
} return 0; }

NSURLSessionConfiguration *SGAmazonSourceSessionConfiguration(__unused NSString **reason) { return nil; }
