// Laya-compatible broker protocol, reimplemented for Vitrine's bounded network/Keychain path.
// References: Laya LosslessProviders.kt/ZarzSession.kt and the public Mornye Amazon adapter.
#import "SGHostedLossless.h"
#import "SGSourceSecrets.h"
#import "SGWireGuard.h"
#import "SGAddonProtocol.h"
#import "Core/SGPrefs.h"
#import <CommonCrypto/CommonHMAC.h>
#import <CommonCrypto/CommonDigest.h>
#import <math.h>

static NSString *const broker = @"https://api.zarz.moe/v2";
static NSString *str(id v) { return [v isKindOfClass:NSString.class] ? v : @""; }
static NSDictionary *dict(id v) { return [v isKindOfClass:NSDictionary.class] ? v : @{}; }
static NSArray *array(id v) { return [v isKindOfClass:NSArray.class] ? v : @[]; }
static BOOL truth(id v) { return ([v isKindOfClass:NSNumber.class] || [v isKindOfClass:NSString.class]) && [v boolValue]; }
NSArray<NSString *> *SGHostedProviderIdentifiers(void) { return @[@"qobuz",@"tidal",@"deezer",@"amazon"]; }
BOOL SGHostedProvider(NSString *p) { return p && [SGHostedProviderIdentifiers() containsObject:p]; }
NSString *SGHostedProviderName(NSString *p) { return @{@"qobuz":@"Qobuz",@"tidal":@"Tidal",@"deezer":@"Deezer",@"amazon":@"Amazon Music"}[p ?: @""] ?: @"내장 소스"; }
// Adapter protocol versions, not a claim to be an official Qobuz/Tidal application.
NSString *SGHostedAppVersion(NSString *p) { return @{@"qobuz":@"qobuz-web@1.2.21",@"tidal":@"tidal-web@1.2.5",@"deezer":@"deezer@1.3.5",@"amazon":@"amzn@2.3.12"}[p ?: @""]; }
static NSObject *lock(void) { static NSObject *v; static dispatch_once_t once; dispatch_once(&once, ^{v=[NSObject new];}); return v; }
static NSMutableDictionary *attempts;
static NSMutableDictionary<NSString *, NSDate *> *quietUntilByProvider;
BOOL SGHostedServerWaiting(NSString *provider) {
    if (!SGHostedProvider(provider)) return NO;
    @synchronized(lock()) { return quietUntilByProvider[provider].timeIntervalSinceNow>0; }
}
void SGHostedServerResponse(NSString *provider, NSInteger status, NSString *header) {
    if (!SGHostedProvider(provider) || (status!=429 && status<500)) return;
    NSTimeInterval wait=SGAddonRetryAfterSeconds(header);
    if (wait<=0) return;
    NSDate *until=[NSDate dateWithTimeIntervalSinceNow:wait];
    @synchronized(lock()) {
        if (!quietUntilByProvider) quietUntilByProvider=[NSMutableDictionary dictionary];
        NSDate *existing=quietUntilByProvider[provider];
        if (!existing || [until compare:existing]==NSOrderedDescending) quietUntilByProvider[provider]=until;
    }
}
static NSString *newAttempt(NSString *p) {
    @synchronized(lock()) { if(!attempts)attempts=[NSMutableDictionary dictionary]; NSString *v=NSUUID.UUID.UUIDString; attempts[p]=v; return v; }
}
void SGHostedCancelAuthentication(NSString *p) { if (SGHostedProvider(p)) newAttempt(p); }
static NSString *account(NSString *p) { return [@"hosted-lossless." stringByAppendingString:p]; }
static NSDictionary *record(NSString *p) {
    @synchronized(lock()) {
        NSData *d=[SGSourceSecret(account(p)) dataUsingEncoding:NSUTF8StringEncoding];
        return dict(d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL] : nil);
    }
}
static BOOL save(NSString *p, NSDictionary *r) {
    NSData *d=[NSJSONSerialization dataWithJSONObject:r options:NSJSONWritingSortedKeys error:NULL];
    @synchronized(lock()) { return d && SGSaveSourceSecret(account(p),[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding]); }
}
static NSDate *expiry(NSDictionary *r) {
    NSString *text=str(r[@"expires_at"]); if (!text.length) return nil;
    NSISO8601DateFormatter *f=[NSISO8601DateFormatter new];
    f.formatOptions=NSISO8601DateFormatWithInternetDateTime|NSISO8601DateFormatWithFractionalSeconds;
    NSDate *d=[f dateFromString:text]; if (d) return d;
    f.formatOptions=NSISO8601DateFormatWithInternetDateTime; return [f dateFromString:text];
}
static BOOL usable(NSDictionary *r) {
    NSDate *end=expiry(r);
    return str(r[@"session_id"]).length && str(r[@"session_secret"]).length &&
        (!str(r[@"expires_at"]).length || (end && end.timeIntervalSinceNow>0));
}
BOOL SGHostedVerified(NSString *p) { return SGHostedProvider(p) && usable(record(p)); }
NSDate *SGHostedAuthenticationExpiry(NSString *p) { return SGHostedProvider(p) ? expiry(record(p)) : nil; }
BOOL SGHostedAuthenticationExpired(NSString *p) {
    if (!SGHostedProvider(p)) return NO;
    NSDictionary *r=record(p);
    if ([r[@"authentication_expired"] boolValue]) return YES;
    NSDate *end=expiry(r);
    return str(r[@"session_id"]).length && str(r[@"session_secret"]).length && end && end.timeIntervalSinceNow<=0;
}
void SGHostedForget(NSString *p) {
    if (!SGHostedProvider(p)) return;
    @synchronized(lock()) {
        SGHostedCancelAuthentication(p);
        NSString *install=str(record(p)[@"install_id"]);
        save(p,install.length ? @{@"install_id":install} : @{});
    }
}
static NSString *sha(NSData *d) {
    unsigned char bytes[CC_SHA256_DIGEST_LENGTH]; CC_SHA256(d.bytes,(CC_LONG)d.length,bytes);
    NSMutableString *v=[NSMutableString string]; for (NSUInteger i=0;i<sizeof(bytes);i++) [v appendFormat:@"%02x",bytes[i]]; return v;
}
static NSData *utf(NSString *s) { return [s dataUsingEncoding:NSUTF8StringEncoding]; }
static NSString *hmac(NSString *key, NSString *text) {
    NSData *k=utf(key), *d=utf(text); unsigned char bytes[CC_SHA256_DIGEST_LENGTH];
    CCHmac(kCCHmacAlgSHA256,k.bytes,k.length,d.bytes,d.length,bytes);
    NSString *s=[[NSData dataWithBytes:bytes length:sizeof(bytes)] base64EncodedStringWithOptions:0];
    return [[[s stringByReplacingOccurrencesOfString:@"+" withString:@"-"] stringByReplacingOccurrencesOfString:@"/" withString:@"_"] stringByReplacingOccurrencesOfString:@"=" withString:@""];
}
NSDictionary *SGHostedSignedHeaders(NSDictionary *r, NSString *version, NSString *method, NSString *path, NSData *body, NSDate *date, NSString *nonce) {
    NSISO8601DateFormatter *f=[NSISO8601DateFormatter new];
    f.formatOptions=NSISO8601DateFormatWithInternetDateTime|NSISO8601DateFormatWithFractionalSeconds;
    NSString *time=[f stringFromDate:date], *hash=sha(body ?: [NSData data]);
    NSString *sid=str(r[@"session_id"]);
    NSString *rolling=hmac(str(r[@"session_secret"]),[NSString stringWithFormat:@"%lld:%@",(long long)(date.timeIntervalSince1970/300),sid]);
    NSString *text=[@[@"ZARZ-HMAC-V1",method,path,@"",hash,time,nonce,sid,version,@"extension"] componentsJoinedByString:@"\n"];
    return @{@"X-Zarz-Session":sid,@"X-Zarz-Timestamp":time,@"X-Zarz-Nonce":nonce,@"X-Zarz-Body-SHA256":hash,
        @"X-Zarz-Signature":hmac(rolling,text),@"X-Zarz-App-Version":version,@"X-Zarz-Platform":@"extension"};
}
static NSString *nonce(void) { return [[NSUUID.UUID.UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""] lowercaseString]; }
static NSMutableURLRequest *makeRequest(NSString *url, NSDictionary *body) {
    NSMutableURLRequest *r=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
    r.timeoutInterval=25; [r setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    [r setValue:@"Vitrine/1.0" forHTTPHeaderField:@"User-Agent"];
    if (body) {
        r.HTTPMethod=@"POST"; r.HTTPBody=[NSJSONSerialization dataWithJSONObject:body options:NSJSONWritingSortedKeys error:NULL];
        [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    return r;
}
static NSDictionary *call(NSString *p, NSString *path, NSDictionary *body, NSDictionary *extra, SGHostedRequest send, NSString **error) {
    NSDictionary *r=record(p);
    if (!usable(r)) { if(error)*error=@"내장 소스의 웹 인증이 필요하거나 만료되었습니다. 소스 목록에서 다시 인증하세요."; return nil; }
    NSMutableURLRequest *q=makeRequest([broker stringByAppendingString:path],body);
    NSDictionary *headers=SGHostedSignedHeaders(r,SGHostedAppVersion(p),q.HTTPMethod,q.URL.path,q.HTTPBody,NSDate.date,nonce());
    for (NSString *key in headers) [q setValue:headers[key] forHTTPHeaderField:key];
    for (NSString *key in extra) [q setValue:extra[key] forHTTPHeaderField:key];
    NSDictionary *reply=send(q);
    NSInteger status=[reply[@"_http"] integerValue];
    NSString *code=str(reply[@"code"]).uppercaseString, *origin=str(reply[@"origin"]).lowercaseString;
    if ((!origin.length || [origin isEqual:@"gateway"]) && ((status==401 && [code isEqual:@"SESSION_INVALID"]) || (status==428 && [code isEqual:@"VERIFY_REQUIRED"]))) {
        @synchronized(lock()) {
            if ([record(p)[@"session_id"] isEqual:r[@"session_id"]]) {
                SGHostedForget(p);
                NSMutableDictionary *expired=[record(p) mutableCopy];
                expired[@"authentication_expired"]=@YES; save(p,expired);
            }
        }
        if(error)*error=@"내장 소스 인증이 거부되거나 만료되었습니다. 웹 인증을 다시 진행하세요.";
        return nil;
    }
    if (!reply || status>=300) { if(error && !*error)*error=status ? [NSString stringWithFormat:@"내장 소스 요청 실패(HTTP %ld)",(long)status] : @"내장 소스 요청 실패 또는 대기 시간 초과"; return nil; }
    return reply;
}
static NSString *queryURL(NSString *base, NSDictionary *params) { return SGAddonEndpoint([NSURL URLWithString:base],@[],params).absoluteString; }
static NSDictionary *currentSession(NSString *p, SGHostedRequest send) {
    NSDictionary *old=record(p); NSDate *end=expiry(old);
    // Renew within one hour of expiry, keeping the valid session if the network fails.
    if (!usable(old) || !end || end.timeIntervalSinceNow>3600) return old;
    static NSMutableDictionary *lastRefresh;
    @synchronized(lock()) {
        if (!lastRefresh) lastRefresh=[NSMutableDictionary dictionary];
        if (lastRefresh[p] && [lastRefresh[p] timeIntervalSinceNow]>-60) return old;
        lastRefresh[p]=NSDate.date;
    }
    NSMutableURLRequest *q=makeRequest([broker stringByAppendingString:@"/session/refresh"],@{@"install_id":str(old[@"install_id"])});
    NSDictionary *headers=SGHostedSignedHeaders(old,SGHostedAppVersion(p),q.HTTPMethod,q.URL.path,q.HTTPBody,NSDate.date,nonce());
    for (NSString *key in headers) [q setValue:headers[key] forHTTPHeaderField:key];
    NSDictionary *reply=send(q);
    if (reply && !reply[@"_http"]) {
        @synchronized(lock()) {
            if ([record(p)[@"session_id"] isEqual:old[@"session_id"]]) {
                NSMutableDictionary *updated=[old mutableCopy];
                for (NSString *key in @[@"session_id",@"session_secret",@"expires_at"]) if (str(reply[key]).length) updated[key]=reply[key];
                if (usable(updated)) save(p,updated);
            }
        }
    }
    return record(p);
}
static NSString *amazonASIN(NSString *value) {
    static NSCharacterSet *invalid;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        invalid=[NSCharacterSet characterSetWithCharactersInString:@"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"].invertedSet;
    });
    NSString *asin=value.uppercaseString;
    return asin.length==10 && [asin rangeOfCharacterFromSet:invalid].location==NSNotFound ? asin : nil;
}

static NSString *amazonTrackFromLink(NSString *link) {
    NSURL *url=[NSURL URLWithString:link relativeToURL:[NSURL URLWithString:@"https://music.amazon.com"]];
    if (![url.scheme isEqual:@"https"] || ![url.host isEqual:@"music.amazon.com"]) return nil;
    NSArray<NSString *> *parts=url.pathComponents;
    if (parts.count!=3) return nil;
    if ([parts[1] isEqual:@"tracks"] || [parts[1] isEqual:@"track"]) return amazonASIN(parts[2]);
    if ([parts[1] isEqual:@"albums"]) {
        for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:YES].queryItems)
            if ([item.name isEqual:@"trackAsin"]) return amazonASIN(item.value);
    }
    return nil;
}

static NSString *amazonText(id value) {
    if ([value isKindOfClass:NSString.class]) return value;
    NSDictionary *fields=dict(value);
    NSString *text=str(fields[@"text"]);
    if (text.length) return text;
    id fallback=fields[@"defaultValue"] ?: dict(fields[@"observer"])[@"defaultValue"];
    return [fallback isKindOfClass:NSString.class] ? fallback : str(dict(fallback)[@"text"]);
}

static NSString *amazonKoreanTitleAlias(NSString *title) {
    NSRange suffix=[title rangeOfString:@" (" options:NSBackwardsSearch];
    if (suffix.location==NSNotFound || ![title hasSuffix:@")"]) return nil;
    NSString *base=[title substringToIndex:suffix.location];
    NSString *translation=[title substringWithRange:NSMakeRange(NSMaxRange(suffix),title.length-NSMaxRange(suffix)-1)];
    static NSRegularExpression *korean, *english, *version;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        korean=[NSRegularExpression regularExpressionWithPattern:@"[가-힣]" options:0 error:NULL];
        english=[NSRegularExpression regularExpressionWithPattern:@"^[A-Za-z]+(?:[ '-]+[A-Za-z]+)+[!?]?$" options:0 error:NULL];
        version=[NSRegularExpression regularExpressionWithPattern:@"\\b(live|remix|mix|acoustic|instrumental|demo|remaster(?:ed)?|version|edit|cover|radio|sped|slowed|feat|clean|explicit)\\b" options:NSRegularExpressionCaseInsensitive error:NULL];
    });
    NSRange range=NSMakeRange(0,translation.length);
    return [korean firstMatchInString:base options:0 range:NSMakeRange(0,base.length)] &&
        [english firstMatchInString:translation options:0 range:range] &&
        ![version firstMatchInString:translation options:0 range:range] ? base : nil;
}

static NSString *amazonAlbumFromLink(NSString *link) {
    NSURL *url = [NSURL URLWithString:link relativeToURL:[NSURL URLWithString:@"https://music.amazon.com"]];
    NSArray<NSString *> *parts = url.pathComponents;
    if (![url.scheme isEqual:@"https"] || ![url.host isEqual:@"music.amazon.com"] ||
        parts.count != 3 || ![parts[1] isEqual:@"albums"] || amazonTrackFromLink(link)) return nil;
    return amazonASIN(parts[2]);
}

static NSInteger amazonPosition(id value) {
    NSString *text = [value isKindOfClass:NSNumber.class] ? [value stringValue] : amazonText(value);
    if (text.length == 0 || text.length > 4 ||
        [text rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound) return 0;
    return text.integerValue;
}

static void amazonCollectRows(id node, NSMutableOrderedSet<NSString *> *seen, NSMutableArray *tracks, NSMutableDictionary *albums, NSUInteger depth) {
    if (depth>16 || (tracks.count>=15 && albums.count>=15)) return;
    if ([node isKindOfClass:NSArray.class]) {
        for (id value in node) {
            amazonCollectRows(value,seen,tracks,albums,depth+1);
        }
        return;
    }
    if (![node isKindOfClass:NSDictionary.class]) return;
    NSString *title=amazonText(node[@"primaryText"]);
    if (title.length) {
        NSString *textLink=str(dict(node[@"primaryTextLink"])[@"deeplink"]);
        NSString *primaryLink=str(dict(node[@"primaryLink"])[@"deeplink"]);
        NSString *asin=amazonTrackFromLink(textLink) ?: amazonTrackFromLink(primaryLink);
        NSString *artist=amazonText(node[@"secondaryText1"] ?: node[@"secondaryText"]);
        if (asin && artist.length && tracks.count<15 && ![seen containsObject:asin]) {
            double duration=0;
            NSArray<NSString *> *parts=[amazonText(node[@"secondaryText3"]) componentsSeparatedByString:@":"];
            if (parts.count==2 && parts[0].length<=2 && parts[1].length==2) {
                NSCharacterSet *nonDigits=NSCharacterSet.decimalDigitCharacterSet.invertedSet;
                if ([parts[0] rangeOfCharacterFromSet:nonDigits].location==NSNotFound &&
                    [parts[1] rangeOfCharacterFromSet:nonDigits].location==NSNotFound && parts[1].integerValue<60) {
                    duration=parts[0].integerValue*60+parts[1].integerValue;
                }
            }
            NSMutableDictionary *track=[@{@"id":asin,@"title":title,@"artist":artist} mutableCopy];
            if (duration>0) track[@"duration"]=@(duration);
            NSString *alias=amazonKoreanTitleAlias(title);
            if (alias) track[@"alternateTitle"]=alias;
            NSString *album=amazonText(node[@"secondaryText2"]);
            if (album.length) track[@"album"]=album;
            NSInteger position=amazonPosition(node[@"trackNumber"]), disc=amazonPosition(node[@"discNumber"]);
            if (position) track[@"position"]=@(position);
            if (disc) track[@"disc"]=@(disc);
            [tracks addObject:track];
            [seen addObject:asin];
        }
        NSString *albumID=amazonAlbumFromLink(textLink) ?: amazonAlbumFromLink(primaryLink);
        if (albumID && !asin && albums.count<15 && !albums[albumID]) {
            albums[albumID]=@{@"id":albumID,@"title":title,@"artist":artist ?: @""};
        }
        return;
    }
    for (id value in [node allValues]) amazonCollectRows(value,seen,tracks,albums,depth+1);
}

static NSString *jsonText(NSDictionary *value) {
    NSData *data=[NSJSONSerialization dataWithJSONObject:value options:0 error:NULL];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"";
}

static NSDictionary *amazonCatalog(NSString *path, NSString *query, SGHostedRequest send, NSString **error) {
    NSString *page=[@"https://music.amazon.com" stringByAppendingString:path];
    // Obtain a public guest session. Use only fields issued by Amazon for this session.
    NSMutableURLRequest *configRequest=makeRequest(@"https://music.amazon.com/config.json?skipToken=false&clientApplication=skyfire",nil);
    configRequest.HTTPMethod=@"POST";
    NSDictionary *config=send(configRequest);
    if (!config) return nil;
    NSDictionary *csrf=dict(config[@"csrf"]);
    NSString *device=str(config[@"deviceId"]), *session=str(config[@"sessionId"]), *version=str(config[@"version"]);
    if (!device.length || !session.length || !version.length || !str(csrf[@"token"]).length ||
        !str(csrf[@"ts"]).length || !str(csrf[@"rnd"]).length) {
        NSInteger status=[config[@"_http"] integerValue];
        if (error) *error=status ? [NSString stringWithFormat:@"Amazon Music 공개 카탈로그 연결 실패 (HTTP %ld)",(long)status] :
            @"Amazon Music 공개 카탈로그 세션을 받지 못했습니다.";
        return nil;
    }
    NSString *userAgent=[configRequest valueForHTTPHeaderField:@"User-Agent"];
    NSDictionary *headers=@{
        @"x-amzn-authentication":jsonText(@{@"interface":@"ClientAuthenticationInterface.v1_0.ClientTokenElement",@"accessToken":@""}),
        @"x-amzn-device-model":@"WEBPLAYER",@"x-amzn-device-family":@"WebPlayer",
        // The catalog requires a web client version and numeric dimensions to build its search layout.
        @"x-amzn-os-version":@"1.0",@"x-amzn-device-width":@"1280",@"x-amzn-device-height":@"720",
        @"x-amzn-device-id":device,@"x-amzn-session-id":session,@"x-amzn-user-agent":userAgent,
        @"x-amzn-device-language":str(config[@"displayLanguage"]).length ? config[@"displayLanguage"] : @"en_US",
        @"x-amzn-application-version":version,@"x-amzn-music-domain":@"music.amazon.com",@"x-amzn-page-url":page,
        @"x-amzn-request-id":NSUUID.UUID.UUIDString,@"x-amzn-timestamp":[NSString stringWithFormat:@"%.0f",NSDate.date.timeIntervalSince1970*1000],
        @"x-amzn-csrf":jsonText(@{@"interface":@"CSRFInterface.v1_0.CSRFHeaderElement",@"token":csrf[@"token"],
            @"timestamp":csrf[@"ts"],@"rndNonce":csrf[@"rnd"]})
    };
    NSDictionary *body = query ? @{
        @"filter":jsonText(@{@"IsLibrary":@[@"false"]}),
        @"keyword":jsonText(@{@"interface":@"Web.TemplatesInterface.v1_0.Touch.SearchTemplateInterface.SearchKeywordClientInformation",@"keyword":query}),
        @"suggestedKeyword":query,@"headers":jsonText(headers)
    } : @{
        @"deeplink":jsonText(@{@"interface":@"DeeplinkInterface.v1_0.DeeplinkClientInformation",@"deeplink":path}),
        @"headers":jsonText(headers)
    };
    NSString *endpoint=[@"https://na.mesk.skill.music.a2z.com/api/" stringByAppendingString:query ? @"showSearch" : @"showHome"];
    NSMutableURLRequest *request=makeRequest(endpoint,body);
    [request setValue:@"text/plain;charset=UTF-8" forHTTPHeaderField:@"Content-Type"];
    [request setValue:@"https://music.amazon.com" forHTTPHeaderField:@"Origin"];
    [request setValue:page forHTTPHeaderField:@"Referer"];
    NSDictionary *reply=send(request);
    if (!reply) return nil;
    NSInteger status=[reply[@"_http"] integerValue];
    if (!array(reply[@"methods"]).count || status>=300) {
        if (error) *error=status ? [NSString stringWithFormat:@"Amazon Music 카탈로그 조회 실패 (HTTP %ld)",(long)status] :
            @"Amazon Music 카탈로그 결과를 받지 못했습니다.";
        return nil;
    }
    return reply;
}

static NSDictionary *amazonSearch(NSString *query, SGHostedRequest send, NSString **error) {
    if (!query.length) return nil;
    NSMutableCharacterSet *segmentCharacters=[NSCharacterSet.URLPathAllowedCharacterSet mutableCopy];
    [segmentCharacters removeCharactersInString:@"/:?#%"];
    NSString *escapedQuery=[query stringByAddingPercentEncodingWithAllowedCharacters:segmentCharacters];
    if (!escapedQuery.length) return nil;
    NSDictionary *reply=amazonCatalog([@"/search/" stringByAppendingString:escapedQuery],query,send,error);
    if (!reply) return nil;

    NSMutableArray *tracks=[NSMutableArray array];
    NSMutableDictionary *albums=[NSMutableDictionary dictionary];
    amazonCollectRows(reply[@"methods"],[NSMutableOrderedSet orderedSet],tracks,albums,0);
    return @{@"tracks":tracks,@"albums":albums.allValues};
}

static NSDictionary *amazonAlbumSchema(id node, NSString *albumID, NSUInteger depth) {
    if (depth>16) return nil;
    NSDictionary *fields=dict(node);
    NSString *payload=str(fields[@"innerHTML"]);
    if ([payload containsString:@"MusicAlbum"]) {
        NSRange first=[payload rangeOfString:@"{"], last=[payload rangeOfString:@"}" options:NSBackwardsSearch];
        if (first.location!=NSNotFound && last.location!=NSNotFound && last.location>first.location) {
            NSData *data=utf([payload substringWithRange:NSMakeRange(first.location,NSMaxRange(last)-first.location)]);
            NSDictionary *item=dict([NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]);
            NSString *link=str(item[@"url"] ?: item[@"@id"]);
            if ([item[@"@type"] isEqual:@"MusicAlbum"] && [amazonAlbumFromLink(link) isEqual:albumID] &&
                array(item[@"track"]).count) return item;
        }
    }
    NSArray *children=[node isKindOfClass:NSArray.class] ? node : fields.allValues;
    for (id child in children) {
        NSDictionary *schema=amazonAlbumSchema(child,albumID,depth+1);
        if (schema) return schema;
    }
    return nil;
}

static double amazonISODuration(NSString *value) {
    static NSRegularExpression *pattern;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        pattern=[NSRegularExpression regularExpressionWithPattern:@"^PT(?:(\\d+)H)?(?:(\\d+)M)?(?:(\\d+(?:\\.\\d+)?)S)?$" options:0 error:NULL];
    });
    NSTextCheckingResult *match=[pattern firstMatchInString:value options:0 range:NSMakeRange(0,value.length)];
    const NSInteger units[]={3600,60,1};
    double seconds=0;
    for (NSUInteger i=1;i<match.numberOfRanges;i++) {
        NSRange range=[match rangeAtIndex:i];
        if (range.location!=NSNotFound) seconds+=[value substringWithRange:range].doubleValue*units[i-1];
    }
    return seconds;
}

NSDictionary *SGHostedAmazonAlbum(NSString *albumID, SGHostedRequest send, NSString **error) {
    albumID=amazonASIN(albumID);
    if (!albumID || !SGHostedVerified(@"amazon")) return nil;
    NSDictionary *reply=amazonCatalog([@"/albums/" stringByAppendingString:albumID],nil,send,error);
    if (!reply) return nil;
    NSDictionary *album=amazonAlbumSchema(reply[@"methods"],albumID,0);
    NSMutableArray *tracks=[NSMutableArray array];
    for (id value in array(album[@"track"])) {
        NSDictionary *recording=dict(value), *item=dict(recording[@"item"]);
        if (!item.count) item=recording;
        NSString *asin=amazonTrackFromLink(str(item[@"url"] ?: item[@"@id"]));
        double duration=amazonISODuration(str(item[@"duration"]));
        if (!asin || duration<=0) continue;
        NSString *artist=str(dict(item[@"byArtist"])[@"name"]);
        if (!artist.length) artist=str(dict(album[@"byArtist"])[@"name"]);
        [tracks addObject:@{@"id":asin,@"title":str(item[@"name"]),@"artist":artist,@"duration":@(duration),
                            @"position":@(amazonPosition(recording[@"position"] ?: item[@"position"])),
                            @"disc":@(amazonPosition(recording[@"discNumber"] ?: item[@"discNumber"]))}];
    }
    return @{@"tracks":tracks};
}

static BOOL amazonTitleMatches(NSString *left, NSString *right) {
    if (SGAddonTitlesMatch(left,right)) return YES;
    for (NSString *title in @[left,right]) {
        NSString *base=amazonKoreanTitleAlias(title);
        if (!base) continue;
        NSString *other=title==left ? right : left;
        NSString *english=[title substringWithRange:NSMakeRange(base.length+2,title.length-base.length-3)];
        if (SGAddonTitlesMatch(base,other) || SGAddonTitlesMatch(english,other)) return YES;
    }
    return NO;
}

static NSDictionary *amazonTrackCandidate(NSArray *rows, NSString *title, NSString *artist, double seconds,
                                           NSString *album, NSInteger position, NSInteger disc, BOOL titleOnly) {
    NSDictionary *aliasMatch=nil, *fallback=nil;
    BOOL ambiguous=NO;
    for (id value in rows) {
        NSDictionary *row=dict(value);
        NSString *candidateTitle=str(row[@"title"]);
        BOOL exact=SGAddonTitlesMatch(candidateTitle,title);
        if (!exact && !amazonTitleMatches(candidateTitle,title)) continue;
        if (SGAddonTrackMatches(row,candidateTitle,artist,seconds)) {
            if (exact) return row;
            if (!aliasMatch) aliasMatch=row;
        }
        if (!titleOnly || !album.length || !amazonTitleMatches(str(row[@"album"]),album)) continue;
        double duration=[row[@"duration"] doubleValue];
        NSInteger candidatePosition=amazonPosition(row[@"position"]), candidateDisc=amazonPosition(row[@"disc"]);
        if (duration<=0 || fabs(duration-seconds)>3 ||
            (position && candidatePosition && position!=candidatePosition) ||
            (disc && candidateDisc && disc!=candidateDisc)) continue;
        if (fallback) ambiguous=YES;
        else fallback=row;
    }
    return aliasMatch ?: (ambiguous ? nil : fallback);
}

NSDictionary *SGHostedAmazonCandidate(NSString *title, NSString *artist, double seconds,
                                      NSDictionary *metadata, SGHostedAmazonLookup lookup,
                                      void (^stage)(NSString *)) {
    if (!title.length || !artist.length || !isfinite(seconds) || seconds<=0) return nil;
    NSString *album=str(metadata[@"album_title"]), *albumArtist=str(metadata[@"album_artist"]);
    NSInteger position=amazonPosition(metadata[@"track_number"]), disc=amazonPosition(metadata[@"disc_number"]);
    stage(@"Amazon 곡 제목·아티스트 검색");
    NSDictionary *reply=lookup([NSString stringWithFormat:@"%@ %@",title,artist],NO);
    if (!reply) return nil;
    NSDictionary *candidate=amazonTrackCandidate(array(reply[@"tracks"]),title,artist,seconds,album,position,disc,NO);
    if (candidate) return candidate;

    stage(@"Amazon 곡 제목 검색");
    reply=lookup(title,NO);
    if (!reply) return nil;
    candidate=amazonTrackCandidate(array(reply[@"tracks"]),title,artist,seconds,album,position,disc,YES);
    if (candidate || !album.length) return candidate;

    stage(@"Amazon 앨범 검색");
    if (!SGAddonTitlesMatch(album,title)) reply=lookup(album,NO);
    NSArray *albums=array(reply[@"albums"]);
    NSString *matchedAlbumID=nil;
    for (NSDictionary *value in albums) {
        if (!amazonTitleMatches(str(value[@"title"]),album) ||
            !SGAddonArtistsMatch(str(value[@"artist"]),albumArtist.length ? albumArtist : artist)) continue;
        NSString *albumID=amazonASIN(str(value[@"id"]));
        if (!albumID) continue;
        if (matchedAlbumID && ![matchedAlbumID isEqual:albumID]) return nil;
        matchedAlbumID=albumID;
    }
    if (!matchedAlbumID) return nil;
    stage(@"Amazon 앨범 트랙 확인");
    reply=lookup(matchedAlbumID,YES);
    for (NSDictionary *row in array(reply[@"tracks"])) {
        NSInteger otherPosition=amazonPosition(row[@"position"]), otherDisc=amazonPosition(row[@"disc"]);
        if ((position && otherPosition && position!=otherPosition) ||
            (disc && otherDisc && disc!=otherDisc) || (disc>1 && !otherDisc)) continue;
        BOOL samePosition=position && otherPosition;
        if (!samePosition && !SGAddonArtistsMatch(str(row[@"artist"]),artist)) continue;
        if (fabs([row[@"duration"] doubleValue]-seconds)>(samePosition ? 3 : 1.5)) continue;
        if (candidate && ![candidate[@"id"] isEqual:row[@"id"]]) return nil;
        candidate=row;
    }
    return candidate;
}

static NSDictionary *hostedSearch(NSString *p, NSString *query, BOOL byISRC, SGHostedRequest send, NSString **error) {
    if (!SGHostedProvider(p)) return nil;
    currentSession(p,send);
    if (!SGHostedVerified(p)) { if(error)*error=@"내장 소스 웹 인증이 필요합니다."; return nil; }
    if ([p isEqual:@"amazon"]) return amazonSearch(query,send,error);
    NSDictionary *reply;
    if ([p isEqual:@"qobuz"]) {
        NSString *url=queryURL([broker stringByAppendingString:@"/qbz/track/search"],@{@"query":query,@"limit":@"10",@"offset":@"0",@"app_id":@"798273057"});
        reply=call(p,[url substringFromIndex:broker.length],nil,@{},send,error);
    } else if ([p isEqual:@"deezer"]) {
        NSString *url=byISRC ? [@"https://api.deezer.com/track/isrc:" stringByAppendingString:query] :
            queryURL(@"https://api.deezer.com/search",@{@"q":query,@"limit":@"10"});
        reply=send(makeRequest(url,nil));
    } else {
        // Public signed-out catalogue credentials used by Laya; never a user's account/token.
        static NSString *token; static NSDate *until;
        if (!token.length || until.timeIntervalSinceNow<=0) {
            NSMutableURLRequest *r=makeRequest(@"https://auth.tidal.com/v1/oauth2/token",nil); r.HTTPMethod=@"POST";
            NSURLComponents *form=[NSURLComponents new]; form.queryItems=@[
                [NSURLQueryItem queryItemWithName:@"client_id" value:@"txNoH4kkV41MfH25"],
                [NSURLQueryItem queryItemWithName:@"client_secret" value:@"dQjy0MinCEvxi1O4UmxvxWnDjt4cgHBPw8ll6nYBk98="],
                [NSURLQueryItem queryItemWithName:@"grant_type" value:@"client_credentials"]];
            r.HTTPBody=utf(form.percentEncodedQuery); [r setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
            NSDictionary *auth=send(r); token=str(auth[@"access_token"]);
            until=[NSDate dateWithTimeIntervalSinceNow:MAX(60,[auth[@"expires_in"] doubleValue]-60)];
        }
        if (!token.length) { if(error && !*error)*error=@"Tidal 공개 카탈로그 인증에 실패했습니다."; return nil; }
        NSString *url=byISRC ? queryURL(@"https://tidal.com/v1/tracks",@{@"isrc":query,@"countryCode":@"US"}) :
            queryURL(@"https://tidal.com/v1/search/tracks",@{@"query":query,@"limit":@"10",@"offset":@"0",@"countryCode":@"US",@"locale":@"en_US",@"deviceType":@"BROWSER"});
        NSMutableURLRequest *r=makeRequest(url,nil);
        [r setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"]; reply=send(r);
        if ([reply[@"_http"] integerValue]==401) token=nil;
    }
    if (!reply || [reply[@"_http"] integerValue]>=300) return nil;
    NSMutableArray *rows=[NSMutableArray array];
    NSArray *items=[p isEqual:@"qobuz"] ? array(dict(reply[@"tracks"])[@"items"]) : [p isEqual:@"deezer"] ? (byISRC ? @[reply] : array(reply[@"data"])) : array(reply[@"items"]);
    for (id item in items) {
        NSDictionary *t=dict(item), *album=dict(t[@"album"]);
        if ([t[@"streamable"] isEqual:@NO] || [t[@"streamReady"] isEqual:@NO]) continue;
        NSString *identifier=[t[@"id"] respondsToSelector:@selector(stringValue)] ? [t[@"id"] stringValue] : str(t[@"id"]);
        NSString *artist=str(dict(t[@"performer"])[@"name"]);
        if (!artist.length) artist=str(dict(t[@"artist"] ?: album[@"artist"])[@"name"]);
        if (!artist.length) { NSMutableArray *names=[NSMutableArray array]; for(id a in array(t[@"artists"])) if(str(dict(a)[@"name"]).length) [names addObject:str(dict(a)[@"name"])]; artist=[names componentsJoinedByString:@", "]; }
        NSString *title=str(t[@"title"]), *version=str(t[@"version"]);
        if (version.length) title=[title stringByAppendingFormat:@" (%@)",version];
        if (!identifier.length || !title.length) continue;
        NSMutableDictionary *row=[@{@"id":identifier,@"title":title,@"artist":artist} mutableCopy];
        if (t[@"duration"] && t[@"duration"]!=NSNull.null) row[@"duration"]=t[@"duration"];
        NSString *isrc=str(t[@"isrc"]);
        if (isrc.length) row[@"isrc"]=isrc;
        [rows addObject:row];
    }
    return @{@"tracks":rows};
}
NSDictionary *SGHostedSearch(NSString *provider, NSString *query, SGHostedRequest send, NSString **error) {
    return hostedSearch(provider,query,NO,send,error);
}

NSDictionary *SGHostedSearchByISRC(NSString *provider, NSString *isrc, SGHostedRequest send, NSString **error) {
    if ([provider isEqual:@"amazon"] || isrc.length!=12 ||
        [isrc rangeOfString:@"^[A-Z]{2}[A-Z0-9]{3}[0-9]{7}$" options:NSRegularExpressionSearch].location==NSNotFound) return nil;
    return hostedSearch(provider,isrc,YES,send,error);
}
static BOOL amazonMediaFlag(id value) {
    if (!value || value==NSNull.null || [value isEqual:@NO]) return NO;
    if (![value isKindOfClass:NSString.class]) return YES;
    NSString *label=[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
    return ![@[@"",@"false",@"none",@"no",@"0"] containsObject:label];
}

static NSString *amazonStreamRestriction(NSDictionary *fields) {
    id key=fields[@"key"];
    BOOL hasKey=key && key!=NSNull.null && (![key isKindOfClass:NSString.class] ||
        [key stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length);
    if (hasKey || amazonMediaFlag(fields[@"drm"]) || amazonMediaFlag(fields[@"encrypted"]) ||
        amazonMediaFlag(fields[@"requires_client_decryption"])) {
        return @"Amazon Music이 보호된 음원만 반환했습니다.";
    }
    if (amazonMediaFlag(fields[@"preview"]) || [str(fields[@"assetPresentation"]).uppercaseString isEqual:@"PREVIEW"])
        return @"Amazon Music이 미리듣기 음원을 반환했습니다.";
    return nil;
}

static NSDictionary *amazonMediaStream(NSDictionary *payload, NSString **error) {
    NSDictionary *audio=dict(payload[@"audio"]);
    NSString *failure=amazonStreamRestriction(payload) ?: amazonStreamRestriction(audio);
    NSString *url=[str(audio[@"url"]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!failure && !SGAddonBaseURL(url)) failure=@"Amazon Music 응답에 사용할 수 있는 HTTPS 음원 주소가 없습니다.";
    NSString *codec=[str(audio[@"codec"]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
    codec=[codec componentsSeparatedByString:@"."].firstObject;
    if ([@[@"audio/flac",@"audio/x-flac"] containsObject:codec]) codec=@"flac";
    if ([codec isEqual:@"audio/alac"]) codec=@"alac";
    if (!failure && codec.length && ![@[@"flac",@"alac"] containsObject:codec])
        failure=@"Amazon Music이 지원되는 무손실 코덱을 반환하지 않았습니다.";
    if (failure) {
        if (error) *error=failure;
        return nil;
    }
    // The response may omit the codec. The existing decoder and alignment
    // still have to verify the downloaded file before any playback handoff.
    return codec.length ? @{@"url":url,@"codec":codec} : @{@"url":url};
}

static NSDictionary *amazonStreamResponse(NSDictionary *payload, NSString **error) {
    id results=payload[@"_amazonAudioResults"];
    if (![results isKindOfClass:NSArray.class]) return amazonMediaStream(payload,error);
    NSString *restriction=amazonStreamRestriction(payload);
    if (restriction) {
        if (error) *error=restriction;
        return nil;
    }
    NSString *firstFailure=nil;
    for (id result in results) {
        if (![result isKindOfClass:NSDictionary.class]) continue;
        NSString *failure=nil;
        NSDictionary *stream=amazonMediaStream(result,&failure);
        if (stream) return stream;
        if (!firstFailure) firstFailure=failure;
    }
    if (error) *error=firstFailure ?: @"Amazon Music 응답에 음원 목록이 없습니다.";
    return nil;
}

NSDictionary *SGHostedStreamResponse(NSString *p, NSDictionary *payload) {
    if (!SGHostedProvider(p)) return nil;
    if ([p isEqual:@"amazon"]) return amazonStreamResponse(payload,NULL);
    if ([p isEqual:@"deezer"]) {
        if (![payload[@"success"] isEqual:@YES]) return nil;
        NSString *format=str(payload[@"deezer_source_format"] ?: payload[@"deezer_format"]).lowercaseString;
        if (format.length && ![format hasPrefix:@"flac"]) return nil;
        BOOL direct=truth(payload[@"direct_downloadable"]);
        NSString *url=direct ? str(payload[@"direct_download_url"]) : @"";
        if (!url.length) url=str(payload[@"download_url"]); if(!url.length)url=str(payload[@"direct_download_url"]);
        if (!SGAddonBaseURL(url)) return nil;
        NSMutableDictionary *stream=[@{@"url":url,@"codec":@"flac"} mutableCopy];
        BOOL encrypted=payload[@"requires_client_decryption"] ? truth(payload[@"requires_client_decryption"]) :
            payload[@"direct_downloadable"] ? !direct : truth(payload[@"deezer_encrypted"]);
        if (encrypted) {
            NSString *track=[payload[@"deezer_track_id"] respondsToSelector:@selector(stringValue)] ? [payload[@"deezer_track_id"] stringValue] : str(payload[@"deezer_track_id"]);
            if (!track.length) {
                NSRegularExpression *re=[NSRegularExpression regularExpressionWithPattern:@"/media/(?:[0-9]+/){1,6}([0-9]{3,})/[0-9a-f]{16,}\\.[a-z0-9]+" options:NSRegularExpressionCaseInsensitive error:NULL];
                NSTextCheckingResult *match=[re firstMatchInString:url options:0 range:NSMakeRange(0,url.length)];
                if(match)track=[url substringWithRange:[match rangeAtIndex:1]];
            }
            if (!track.length) track=str(payload[@"requested_track_id"]);
            if (!track.length || [track rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location!=NSNotFound) return nil;
            stream[@"hostedTransform"]=@"deezer"; stream[@"mediaTrackID"]=track;
        }
        return stream;
    }
    if ([p isEqual:@"qobuz"]) {
        for (NSDictionary *o in @[payload,dict(payload[@"data"])]) for (NSString *key in @[@"download_url",@"url",@"link"]) {
            NSString *url=str(o[key]); if (SGAddonBaseURL(url)) return @{@"url":url,@"codec":@"flac"};
        }
        return nil;
    }
    NSDictionary *d=dict(payload[@"data"]); if ([str(d[@"assetPresentation"]) caseInsensitiveCompare:@"PREVIEW"]==NSOrderedSame) return nil;
    NSData *manifest=[[NSData alloc] initWithBase64EncodedString:str(d[@"manifest"]) options:0];
    if (!manifest.length || manifest.length>1024*1024) return nil;
    NSString *text=[[NSString alloc] initWithData:manifest encoding:NSUTF8StringEncoding];
    if ([[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] hasPrefix:@"<"])
        return @{@"url":broker,@"codec":@"flac",@"manifest":@"dash",@"manifestText":text};
    NSDictionary *bts=dict([NSJSONSerialization JSONObjectWithData:manifest options:0 error:NULL]);
    NSString *mime=str(bts[@"mimeType"]).lowercaseString;
    if (![mime containsString:@"flac"] && ![mime containsString:@"alac"]) return nil;
    NSString *url=str(array(bts[@"urls"]).firstObject);
    return SGAddonBaseURL(url) ? @{@"url":url,@"codec":[mime containsString:@"alac"] ? @"alac" : @"flac"} : nil;
}
NSDictionary *SGHostedStream(NSString *p, NSString *track, SGHostedRequest send, NSString **error) {
    if (!track.length || track.length>128 || !SGHostedProvider(p)) return nil;
    BOOL amazon=[p isEqual:@"amazon"];
    if (amazon) {
        track=amazonASIN(track);
        if (!track) return nil;
    }
    currentSession(p,send);
    NSString *provider=@{@"qobuz":@"qbz",@"tidal":@"tid",@"deezer":@"dzr",@"amazon":@"amazeamazeamaze"}[p];
    NSString *resource=[p isEqual:@"qobuz"] ? [@"https://open.qobuz.com/track/" stringByAppendingString:track] :
        [p isEqual:@"deezer"] ? [@"https://www.deezer.com/track/" stringByAppendingString:track] : track;
    NSDictionary *ticket=call(p,@"/tickets",@{@"capability":@"download_ticket",@"provider":provider,
        @"resource_hash":sha(utf([NSString stringWithFormat:@"%@:track:%@",provider,resource.lowercaseString]))},@{},send,error);
    NSString *key=str(ticket[@"ticket_id"]); if (!key.length) key=str(ticket[@"ticket"]); if (!key.length) return nil;
    NSDictionary *body=amazon ? @{@"asin":track,@"codec":@"flac"} : [p isEqual:@"qobuz"] ? @{@"quality":@"hi-res-max",@"upload_to_r2":@NO,@"id":track,@"type":@"track",@"url":resource} :
        [p isEqual:@"deezer"] ? @{@"id":track,@"type":@"track",@"platform":@"deezer",@"url":resource} :
        @{@"id":track,@"quality":@"LOSSLESS"};
    NSDictionary *reply=call(p,[@"/dl/" stringByAppendingString:provider],body,@{@"X-Zarz-Ticket":key},send,error);
    if ([p isEqual:@"deezer"] && reply) { NSMutableDictionary *v=[reply mutableCopy];v[@"requested_track_id"]=track;reply=v; }
    if (!reply) return nil;
    if (amazon) return amazonStreamResponse(reply,error);
    NSDictionary *stream=SGHostedStreamResponse(p,reply);
    if (!stream && error) *error=@"내장 소스가 지원되는 무손실 음원 주소·코덱·변환 정보를 반환하지 않았습니다.";
    return stream;
}

// Auth uses its own bounded delegate: no bearer/signature/grant ever follows a redirect or enters diagnostics.
@interface SGHostedAuthTransfer : NSObject <NSURLSessionDataDelegate>
@property(nonatomic) NSMutableData *bytes;
@property(nonatomic) NSInteger status;
@property(nonatomic) dispatch_semaphore_t done;
@property(nonatomic) BOOL failed;
@property(nonatomic,copy) NSString *retryAfter;
@end
@implementation SGHostedAuthTransfer
- (void)URLSession:(NSURLSession *)s dataTask:(NSURLSessionDataTask *)t didReceiveResponse:(NSURLResponse *)r completionHandler:(void (^)(NSURLSessionResponseDisposition))completion {
    self.status=[(NSHTTPURLResponse *)r statusCode]; self.retryAfter=[(NSHTTPURLResponse *)r valueForHTTPHeaderField:@"Retry-After"];
    completion(r.expectedContentLength>1024*1024 ? NSURLSessionResponseCancel : NSURLSessionResponseAllow);
}
- (void)URLSession:(NSURLSession *)s dataTask:(NSURLSessionDataTask *)t didReceiveData:(NSData *)d {
    if (self.bytes.length+d.length>1024*1024) { self.failed=YES; [t cancel]; } else [self.bytes appendData:d];
}
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t didCompleteWithError:(NSError *)e { self.failed |= e!=nil; dispatch_semaphore_signal(self.done); }
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t willPerformHTTPRedirection:(NSHTTPURLResponse *)r newRequest:(NSURLRequest *)q completionHandler:(void (^)(NSURLRequest *))completion { completion(nil); }
@end
static dispatch_queue_t authQueue(void) { static dispatch_queue_t q; static dispatch_once_t once; dispatch_once(&once, ^{q=dispatch_queue_create("spotifyglass.hosted-auth",DISPATCH_QUEUE_SERIAL);}); return q; }
static NSDictionary *authSend(NSString *provider, NSURLRequest *r, NSString **error) {
    if (SGHostedServerWaiting(provider)) { if(error)*error=@"인증 서버가 지정한 재시도 대기 중입니다."; return nil; }
    NSString *reason;
    NSURLSessionConfiguration *config=[provider isEqual:@"amazon"] ? SGAmazonSourceSessionConfiguration(&reason) : SGSourceSessionConfiguration(&reason);
    if (!config) { if(error)*error=reason ?: @"WireGuard를 사용할 수 없어 인증 요청을 차단했습니다."; return nil; }
    config.allowsCellularAccess=SGFlag(@"spotifyglass.sources.cellular",NO); config.allowsExpensiveNetworkAccess=config.allowsCellularAccess; config.allowsConstrainedNetworkAccess=NO;
    config.timeoutIntervalForRequest=25; config.timeoutIntervalForResource=30;
    SGHostedAuthTransfer *d=[SGHostedAuthTransfer new]; d.done=dispatch_semaphore_create(0); d.bytes=[NSMutableData data];
    NSURLSession *session=[NSURLSession sessionWithConfiguration:config delegate:d delegateQueue:nil];
    NSURLSessionDataTask *task=[session dataTaskWithRequest:r]; [task resume];
    if (dispatch_semaphore_wait(d.done,dispatch_time(DISPATCH_TIME_NOW,30*NSEC_PER_SEC))) { [session invalidateAndCancel]; if(error)*error=@"인증 요청 시간이 초과되었습니다."; return nil; }
    [session finishTasksAndInvalidate];
    SGHostedServerResponse(provider,d.status,d.retryAfter);
    if (d.failed || d.status<200 || d.status>=300) { if(error)*error=[NSString stringWithFormat:@"인증 요청에 실패했습니다(HTTP %ld).",(long)d.status]; return nil; }
    id v=[NSJSONSerialization JSONObjectWithData:d.bytes options:0 error:NULL];
    if (![v isKindOfClass:NSDictionary.class]) { if(error)*error=@"인증 서버가 올바른 응답을 보내지 않았습니다."; return nil; }
    return v;
}
static BOOL acceptSession(NSString *p, NSDictionary *r, NSDictionary *reply) {
    if (!str(reply[@"session_id"]).length || !str(reply[@"session_secret"]).length) return NO;
    NSMutableDictionary *v=[r mutableCopy];
    for (NSString *key in @[@"session_id",@"session_secret",@"expires_at"]) if ([reply[key] isKindOfClass:NSString.class]) v[key]=reply[key];
    [v removeObjectForKey:@"authentication_expired"];
    return usable(v) && save(p,v);
}
void SGHostedBeginAuthentication(NSString *p, void (^completion)(NSURL *,NSString *)) {
    if (!SGHostedProvider(p)) { completion(nil,@"지원하지 않는 내장 소스입니다."); return; }
    NSString *attempt=newAttempt(p);
    dispatch_async(authQueue(), ^{
        NSMutableDictionary *r=[record(p) mutableCopy]; NSString *error=nil;
        if (!str(r[@"install_id"]).length) r[@"install_id"]=NSUUID.UUID.UUIDString;
        @synchronized(lock()) {
            if (![attempts[p] isEqual:attempt]) return;
            if (!save(p,r)) { dispatch_async(dispatch_get_main_queue(), ^{completion(nil,@"인증 정보를 Keychain에 저장하지 못했습니다.");}); return; }
        }
        NSDictionary *reply=authSend(p,makeRequest(queryURL([broker stringByAppendingString:@"/bootstrap"],@{@"app_version":SGHostedAppVersion(p),@"install_id":r[@"install_id"]}),nil),&error);
        NSURL *challenge=nil;
        BOOL accepted=NO;
        @synchronized(lock()) { if (![attempts[p] isEqual:attempt]) return; if(reply)accepted=acceptSession(p,r,reply); }
        if (reply && !accepted) {
            NSString *url=str(reply[@"auth_url"]); if (!url.length) url=str(reply[@"challenge_url"]);
            if (!url.length && str(reply[@"challenge_id"]).length) url=queryURL([broker stringByAppendingString:@"/challenge"],@{@"id":reply[@"challenge_id"],@"cb":@"mornye://session-grant?cb_version=v2grant"});
            challenge=[NSURL URLWithString:url];
            // The broker page is the only entry point trusted to deliver a grant.
            if (![challenge.scheme.lowercaseString isEqual:@"https"] || ![challenge.host.lowercaseString isEqual:@"api.zarz.moe"] || challenge.user || challenge.password || challenge.fragment) { challenge=nil; error=@"인증 서버가 허용되지 않은 웹 주소를 반환했습니다."; }
        }
        dispatch_async(dispatch_get_main_queue(), ^{completion(challenge,error);});
    });
}
void SGHostedCompleteAuthentication(NSString *p, NSString *grant, void (^completion)(NSString *)) {
    if (!SGHostedProvider(p) || !grant.length || grant.length>16384) { completion(@"올바르지 않은 인증 결과입니다."); return; }
    NSString *attempt; @synchronized(lock()) { attempt=attempts[p]; }
    if (!attempt) { completion(@"인증을 처음부터 진행하세요."); return; }
    dispatch_async(authQueue(), ^{
        NSDictionary *r=record(p); NSString *error=nil;
        if (!str(r[@"install_id"]).length) error=@"인증을 처음부터 다시 진행하세요.";
        NSDictionary *reply=error ? nil : authSend(p,makeRequest([broker stringByAppendingString:@"/session/exchange"],@{@"grant":grant,@"install_id":r[@"install_id"],@"app_version":SGHostedAppVersion(p),@"platform":@"extension"}),&error);
        @synchronized(lock()) {
            if (![attempts[p] isEqual:attempt]) return;
            if (reply && !acceptSession(p,r,reply)) error=@"유효한 인증 세션을 저장하지 못했습니다.";
        }
        dispatch_async(dispatch_get_main_queue(), ^{completion(error);});
    });
}
