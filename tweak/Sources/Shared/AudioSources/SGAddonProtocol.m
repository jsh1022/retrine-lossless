#import "SGAddonProtocol.h"
#import "SGAddonSegments.h"
#import <math.h>

NSTimeInterval SGAddonRetryAfterSeconds(NSString *header) {
    if (!header.length) return -1;
    NSScanner *scanner = [NSScanner scannerWithString:header];
    double seconds = 0;
    if ([scanner scanDouble:&seconds] && scanner.isAtEnd && isfinite(seconds) && seconds >= 0) return seconds;
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    formatter.dateFormat = @"EEE, dd MMM yyyy HH:mm:ss zzz";
    NSDate *date = [formatter dateFromString:header];
    return date ? MAX(0, date.timeIntervalSinceNow) : -1;
}

static NSString *string(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
NSURL *SGAddonBaseURL(NSString *input) {
    NSURLComponents *c = [NSURLComponents componentsWithString:[input stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]];
    // HTTPS also for private servers: no global ATS exceptions or credential-bearing HTTP links.
    if (![c.scheme.lowercaseString isEqualToString:@"https"] || !c.host.length || c.user || c.password || c.fragment) return nil;
    NSString *path = c.percentEncodedPath;
    while ([path hasSuffix:@"/"]) path = [path substringToIndex:path.length - 1];
    if ([path.lowercaseString hasSuffix:@".json"]) path = [path substringToIndex:[path rangeOfString:@"/" options:NSBackwardsSearch].location];
    if ([path.lowercaseString hasSuffix:@".html"] || [path.lowercaseString hasSuffix:@".htm"]) return nil;
    c.percentEncodedPath = path;
    return c.URL;
}
NSURL *SGAddonEndpoint(NSURL *base, NSArray<NSString *> *segments, NSDictionary<NSString *, NSString *> *query) {
    NSURLComponents *c = [NSURLComponents componentsWithURL:base resolvingAgainstBaseURL:NO];
    NSString *path = c.percentEncodedPath ?: @"";
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    for (NSString *part in segments) path = [path stringByAppendingFormat:@"/%@", [part stringByAddingPercentEncodingWithAllowedCharacters:allowed]];
    c.percentEncodedPath = path;
    NSMutableArray *items = [c.queryItems mutableCopy] ?: [NSMutableArray array];
    for (NSString *key in query) {
        // Explicit client policy replaces a conflicting base query parameter.
        NSIndexSet *old = [items indexesOfObjectsPassingTest:^BOOL(NSURLQueryItem *item, NSUInteger i, BOOL *stop) { return [item.name isEqualToString:key]; }];
        [items removeObjectsAtIndexes:old];
        [items addObject:[NSURLQueryItem queryItemWithName:key value:query[key]]];
    }
    NSMutableArray *encoded = [NSMutableArray array];
    for (NSURLQueryItem *item in items) [encoded addObject:[NSString stringWithFormat:@"%@=%@",
        [item.name stringByAddingPercentEncodingWithAllowedCharacters:allowed],
        [(item.value ?: @"") stringByAddingPercentEncodingWithAllowedCharacters:allowed]]];
    c.percentEncodedQuery = encoded.count ? [encoded componentsJoinedByString:@"&"] : nil;
    return c.URL;
}
BOOL SGAddonManifestSupported(NSDictionary *m) {
    id resources = m[@"resources"];
    // Like BitChord iOS, try the supplied URL even when bitchordAuth is declared.
    // The flag grants no credentials: the server still decides access (401/403).
    if (!string(m[@"id"]).length) return NO;
    if (!resources) return YES;
    return [resources isKindOfClass:NSArray.class] && (![resources count] || [resources containsObject:@"search"]);
}
NSDictionary *SGAddonParameters(NSDictionary *m) {
    NSMutableDictionary *result = [@{@"quality": @"LOSSLESS"} mutableCopy];
    id settings = m[@"settings"];
    if (![settings isKindOfClass:NSArray.class]) return result;
    for (id raw in settings) {
        if (![raw isKindOfClass:NSDictionary.class]) continue;
        NSString *key = string(raw[@"key"]);
        if ([key isEqualToString:@"atmos"]) result[key] = @"false";
        id value = raw[@"default"];
        if (key.length && ![@[@"quality", @"atmos", @"q"] containsObject:key] &&
            ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class])) result[key] = [value description];
        if ([key isEqualToString:@"quality"] && [raw[@"options"] isKindOfClass:NSArray.class]) {
            NSString *exact = nil;
            for (id option in raw[@"options"]) {
                NSString *v = [option isKindOfClass:NSDictionary.class] ? string(option[@"value"]) : string(option);
                if ([v.lowercaseString isEqualToString:@"lossless"]) { exact = v; break; }
            }
            if (exact) { result[@"quality"] = exact; continue; }
            for (id option in raw[@"options"]) {
                NSString *v = [option isKindOfClass:NSDictionary.class] ? string(option[@"value"]) : string(option);
                if ([@[@"lossless", @"flac", @"hifi", @"hi-res", @"hires", @"max", @"best"] containsObject:v.lowercaseString]) {
                    result[@"quality"] = v; break;
                }
            }
        }
    }
    return result;
}
static NSString *fold(NSString *s) {
    NSString *value = [s stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSWidthInsensitiveSearch | NSDiacriticInsensitiveSearch locale:[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]];
    return [[value componentsSeparatedByCharactersInSet:NSCharacterSet.alphanumericCharacterSet.invertedSet] componentsJoinedByString:@""];
}
static NSString *artistAlias(NSString *name) {
    return [name isEqualToString:@"저스디스"] ? @"justhis" : name;
}
static NSSet *artists(NSString *text) {
    static NSRegularExpression *bilingual;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *ko=@"[가-힣0-9]*[가-힣][가-힣0-9]*";
        NSString *en=@"[a-z0-9]*[a-z][a-z0-9]*";
        NSString *pattern=[NSString stringWithFormat:@"^(?:%@:%@|%@:%@)$",ko,en,en,ko];
        bilingual=[NSRegularExpression regularExpressionWithPattern:pattern options:0 error:NULL];
    });
    NSString *value=[text.lowercaseString stringByReplacingOccurrencesOfString:@" feat. " withString:@","];
    NSMutableSet *names=[NSMutableSet set];
    for (NSString *part in [value componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@",;&"]]) {
        NSString *credit=[part stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSString *name=fold(credit);
        if (!name.length) continue;
        [names addObject:artistAlias(name)];
        NSRange open=[credit rangeOfString:@"("];
        if (open.location==NSNotFound || ![credit hasSuffix:@")"]) continue;
        NSString *main=fold([credit substringToIndex:open.location]);
        NSString *suffix=[credit substringWithRange:NSMakeRange(NSMaxRange(open),credit.length-NSMaxRange(open)-1)];
        if ([suffix rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"()"]].location!=NSNotFound) continue;
        NSString *alternate=fold(suffix);
        NSString *pair=[NSString stringWithFormat:@"%@:%@",main,alternate];
        if ([bilingual firstMatchInString:pair options:0 range:NSMakeRange(0,pair.length)]) {
            [names addObject:artistAlias(main)];
            [names addObject:artistAlias(alternate)];
        }
    }
    return names;
}
BOOL SGAddonTitlesMatch(NSString *left, NSString *right) {
    NSString *name = fold(left);
    return name.length && [name isEqualToString:fold(right)];
}
BOOL SGAddonArtistsMatch(NSString *left, NSString *right) {
    return [artists(left) intersectsSet:artists(right)];
}
BOOL SGAddonTrackMatches(NSDictionary *c, NSString *title, NSString *artist, double seconds) {
    id length = c[@"duration"];
    BOOL hasDuration = [length isKindOfClass:NSNumber.class] || [length isKindOfClass:NSString.class];
    double duration = hasDuration ? [length doubleValue] : 0;
    // BitChord TrackMatcher.durationLimitSec is 30. Missing metadata is checked
    // against the actual completed file, then against Spotify's audio waveform.
    BOOL lengthMatches = !hasDuration || (isfinite(duration) && duration > 0 && fabs(duration - seconds) <= 30);
    return title.length && artist.length && isfinite(seconds) && seconds > 0 && lengthMatches && [fold(string(c[@"title"])) isEqualToString:fold(title)] &&
        SGAddonArtistsMatch(string(c[@"artist"]),artist);
}
BOOL SGAddonStreamSupported(NSDictionary *s) {
    NSURL *url = [NSURL URLWithString:string(s[@"url"])];
    if (![url.scheme.lowercaseString isEqualToString:@"https"] || !url.host.length || url.user || url.password) return NO;
    for (NSString *key in @[@"codec", @"format", @"mimeType"]) {
        NSString *value = string(s[key]).lowercaseString;
        if ([@[@"mp3", @"aac", @"he-aac", @"he-aac-v2", @"audio/mpeg", @"audio/aac", @"audio/aacp"] containsObject:value] || [value hasPrefix:@"mp4a"]) return NO;
    }
    if (s[@"hostedTransform"]) return NO;
    for (NSString *key in @[@"encrypted", @"drm", @"requires_client_decryption", @"encryptionType"]) {
        id value = s[key];
        if (value == NSNull.null) value = nil;
        if ([value isKindOfClass:NSString.class]) value = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
        if (value && ![value isEqual:@NO] && ![value isEqual:@"false"] && ![value isEqual:@"none"] && ![value isEqual:@""]) return NO;
    }
    for (NSString *key in @[@"manifest", @"mediaType"]) {
        NSString *v = string(s[key]).lowercaseString;
        if (v.length && ![v isEqualToString:@"none"] && !SGAddonStreamTransport(@{key:v})) return NO;
    }
    if ([s[@"atmos"] isEqual:@YES]) return NO;
    id modes = s[@"audioModes"];
    if ([modes isKindOfClass:NSArray.class]) for (id mode in modes) {
        NSString *v = string(mode).lowercaseString;
        if ([v containsString:@"atmos"] || [v containsString:@"dolby"]) return NO;
    }
    for (NSString *key in @[@"format", @"mimeType", @"audioMode", @"quality", @"audioQuality", @"codec"]) {
        NSString *v = string(s[key]).lowercaseString;
        if ([v containsString:@"atmos"] || [v containsString:@"dolby"]) return NO;
        if (([v containsString:@"dash"] || [v containsString:@"hls"] || [v containsString:@"mpegurl"]) && !SGAddonStreamTransport(s)) return NO;
    }
    // Decoder, not these hints, decides whether the completed file is lossless.
    return YES;
}
BOOL SGAddonDirectStream(NSDictionary *s) { return !SGAddonStreamTransport(s) && SGAddonStreamSupported(s); }
