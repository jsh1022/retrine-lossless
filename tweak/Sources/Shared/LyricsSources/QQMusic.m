// QQ Music, for the Mandarin, Cantonese and other Asian songs the rest have no timed lyrics for.
// QRC supplies real word clocks; when it cannot be read, the existing plain LRC request remains.
// Searched by title and artist, and a recording is only taken when its title
// is the track's, one of its singers is the track's artist and its length is about the track's, so a
// cover or a namesake by someone else is passed over.
#import "Core/SGCore.h"
#import "LyricsSources.h"
#import <zlib.h>

static NSString *const kAPI = @"https://u.y.qq.com/cgi-bin/musicu.fcg";
static const NSInteger kLengthSlack = 6;
static NSString *const kLyricRequest = @"music.musichallSong.PlayLyricInfo.GetPlayLyricInfo";

NSString *SGLyricsLeadArtist(NSString *artist) {
    NSRange featuring = [artist rangeOfString:@" feat" options:NSCaseInsensitiveSearch];
    return featuring.location == NSNotFound ? artist : [artist substringToIndex:featuring.location];
}

static id dig(id root, NSArray<NSString *> *path) {
    for (NSString *key in path) root = [root isKindOfClass:NSDictionary.class] ? root[key] : nil;
    return root;
}

static void ask(SGLyricsRequestContext *context, NSString *name, NSDictionary *request, id (^transform)(id), void (^done)(id reply)) {
    NSDictionary *body = @{@"comm": @{@"ct": @"19", @"cv": @"1859", @"uin": @"0"}, name: request};
    NSDictionary *headers = @{@"Referer": @"https://y.qq.com/", @"User-Agent": SGLyricsBrowserAgent, @"Accept": @"application/json"};
    SGLyricsPostJSONTransformIn(context, [NSURL URLWithString:kAPI], headers, body, ^id(id root) {
        id data = dig(root, @[name, @"data"]);
        id code = dig(root, @[@"code"]), subcode = dig(root, @[name, @"code"]);
        if (root && (!data || ([code isKindOfClass:NSNumber.class] && [code integerValue] != 0) ||
            ([subcode isKindOfClass:NSNumber.class] && [subcode integerValue] != 0))) [context noteFailure:YES];
        return transform(data);
    }, done);
}

// The first recording on the page that is the track: QQ ranks its own catalog well, so the first
// that fits is taken rather than the closest in length.
static NSNumber *songFor(id data, NSString *title, NSString *artist, NSInteger seconds) {
    id list = dig(data, @[@"body", @"song", @"list"]);
    for (NSDictionary *song in [list isKindOfClass:NSArray.class] ? list : @[]) {
        if (![song isKindOfClass:NSDictionary.class]) continue;
        id name = [song[@"title"] isKindOfClass:NSString.class] ? song[@"title"] : song[@"songname"];
        if (![SGLyricsMatchKey(name) isEqualToString:title]) continue;
        id interval = song[@"interval"];
        NSInteger length = [interval isKindOfClass:NSNumber.class] ? [interval integerValue] : 0;
        if (seconds > 0 && length > 0 && labs(length - seconds) > kLengthSlack) continue;
        BOOL sung = NO;
        id singers = song[@"singer"];
        for (NSDictionary *singer in [singers isKindOfClass:NSArray.class] ? singers : @[]) {
            sung = sung || ([singer isKindOfClass:NSDictionary.class] && SGLyricsSameArtist(singer[@"name"], artist));
        }
<<<<<<< HEAD
        if (sung && [song[@"id"] isKindOfClass:NSNumber.class]) return song[@"id"];
    }
    return nil;
=======
        return list;
    }, done);
}

static NSNumber *bestTrack(NSArray *tracks, NSDictionary *artists, BOOL *needsIdentity) {
    NSNumber *fallback = nil;
    NSSet *verified = artists.count ? [NSSet setWithArray:artists.allKeys] : nil;
    for (NSDictionary *track in tracks) {
        if ([track[@"nameMatch"] boolValue] || (verified
            ? [track[@"ids"] intersectsSet:verified]
            : [track[@"namedID"] boolValue])) return track[@"id"];
        if (!fallback && !artists.count && [track[@"mixed"] boolValue]) fallback = track[@"id"];
    }
    if (needsIdentity) *needsIdentity = fallback && !artists;
    return fallback;
}

static NSString *singerID(id singer) {
    NSString *identifier = SGLyricsDecimalID(SGLyricsField(singer, @"id"));
    // QQ uses zero for an unlinked credit, even when the track names the singer.
    return [identifier isEqual:@"0"] ? nil : identifier;
}

static void verifyTracks(SGLyricsRequestContext *context, NSArray *ids, NSString *title,
                         NSString *artist, NSInteger seconds, void (^done)(NSArray *)) {
    NSMutableArray *types = [NSMutableArray array];
    for (NSUInteger i = 0; i < ids.count; i++) [types addObject:@0];
    ask(context, @"req", @{@"module": @"music.trackInfo.UniformRuleCtrl", @"method": @"CgiGetTrackInfo",
        @"param": @{@"ids": ids, @"types": types}}, ^id(id data) {
        id tracks = data[@"tracks"];
        if (![tracks isKindOfClass:NSArray.class]) { [context noteFailure:YES]; return nil; }
        NSMutableArray *fitting = [NSMutableArray array];
        for (NSDictionary *track in tracks) {
            if (![ids containsObject:SGLyricsField(track, @"id")]) continue;
            if (![SGLyricsChineseTitleKeyWithoutGuest(track[@"name"]) isEqual:title] &&
                ![SGLyricsChineseTitleKeyWithoutGuest(track[@"title"]) isEqual:title]) continue;
            double interval = 0;
            SGLyricsNumber(track[@"interval"], &interval);
            BOOL timed = seconds > 0 && interval > 0;
            double distance = timed ? fabs(interval - seconds) : INFINITY;
            if (timed && distance > kLengthSlack) continue;
            id singers = track[@"singer"];
            NSMutableArray *names = [NSMutableArray array];
            NSMutableSet *singerIDs = [NSMutableSet set];
            BOOL nameMatch = NO, namedID = NO;
            for (id singer in [singers isKindOfClass:NSArray.class] ? singers : @[]) {
                NSString *identifier = singerID(singer);
                NSString *name = SGLyricsField(singer, @"name");
                if (identifier) [singerIDs addObject:identifier];
                if (SGLyricsSameArtist(name, artist)) {
                    if (identifier) namedID = YES;
                    else nameMatch = YES;
                }
                if ([name isKindOfClass:NSString.class]) [names addObject:name];
            }
            [fitting addObject:@{@"id": track[@"id"], @"distance": @(distance), @"ids": singerIDs,
                @"nameMatch": @(nameMatch), @"namedID": @(namedID),
                @"mixed": @(timed && SGLyricsOtherScriptCredit([names componentsJoinedByString:@"/"], artist))}];
        }
        [fitting sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"distance"] compare:b[@"distance"]];
        }];
        return fitting;
    }, done);
}

static void search(SGLyricsRequestContext *context, NSString *title, NSString *lead, NSInteger seconds,
                   NSArray *verified, NSDictionary *resolved, void (^done)(NSNumber *)) {
    NSString *canonical = resolved.count == 1 ? resolved.allValues.firstObject : nil;
    NSString *key = verified ? [NSString stringWithFormat:@"%@ %@", title, canonical.length ? canonical : lead] : title;
    NSString *titleKey = SGLyricsChineseTitleKeyWithoutGuest(title);
    smartbox(context, key, @"song", ^(NSArray *items) {
        if (!items) { done(nil); return; }
        NSMutableArray *ids = [NSMutableArray array];
        BOOL resolveArtist = NO;
        for (id item in items) {
            if (![SGLyricsChineseTitleKeyWithoutGuest(SGLyricsField(item, @"name")) isEqual:titleKey]) continue;
            NSString *identifier = SGLyricsDecimalID(item[@"id"]);
            if (!identifier) continue;
            NSNumber *songID = @(identifier.longLongValue);
            if ([verified containsObject:songID] || [ids containsObject:songID]) continue;
            [ids addObject:songID];
            if (!SGLyricsSameArtist(item[@"singer"], lead)) resolveArtist = YES;
            if (ids.count == kTrackLimit) break;
        }
        if (!ids.count) {
            if (!verified) { search(context, title, lead, seconds, ids, resolved, done); return; }
            if (!verified.count && !items.count) context.emptyNameSearch = SGQQMusicAsk;
            done(nil);
            return;
        }
        verifyTracks(context, ids, titleKey, lead, seconds, ^(NSArray *tracks) {
            if (!tracks) { done(nil); return; }
            void (^finish)(NSNumber *, NSDictionary *) = ^(NSNumber *song, NSDictionary *artists) {
                if (!song && !verified && !context.failed) search(context, title, lead, seconds, ids, artists, done);
                else done(song);
            };
            BOOL needsIdentity = NO;
            NSNumber *song = bestTrack(tracks, resolved, &needsIdentity);
            if (resolved || (!resolveArtist && !needsIdentity)) { finish(song, resolved); return; }
            smartbox(context, lead, @"singer", ^(NSArray *artists) {
                if (!artists) { done(nil); return; }
                NSMutableDictionary *names = [NSMutableDictionary dictionary];
                for (id item in artists) {
                    NSString *name = SGLyricsField(item, @"name");
                    if (artists.count != 1 && ![SGLyricsMatchKey(name) isEqual:SGLyricsMatchKey(lead)]) continue;
                    NSString *identifier = singerID(item);
                    if (identifier) names[identifier] = [name isKindOfClass:NSString.class] ? name : @"";
                }
                finish(bestTrack(tracks, names, NULL), names);
            });
        });
    });
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
}

// QRC's LyricContent is an XML attribute, including literal newlines. Preserve those before XML
// attribute normalization, and let the XML reader decode entities without resolving external ones.
@interface SGQQContentReader : NSObject <NSXMLParserDelegate>
@property (nonatomic, copy) NSString *content;
@end
@implementation SGQQContentReader
- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)element namespaceURI:(NSString *)uri
 qualifiedName:(NSString *)qualified attributes:(NSDictionary<NSString *, NSString *> *)attributes {
    self.content = attributes[@"text"];
}
@end

static const NSUInteger kQRCMaxBytes = 1 << 20;

// QQMusicDES numbers bytes backwards inside each 32-bit word, including the key words.
static unsigned qrcBit(const uint8_t block[8], unsigned index) {
    return (block[(index / 8) ^ 3] >> (7 - index % 8)) & 1;
}

typedef uint8_t QRCRound[8];
static QRCRound qrcRounds[3][16];
static uint32_t qrcSubstitution[8][64];

static void prepareQRCDecryption(void) {
    static const uint8_t keys[3][8] = {"!@#)(*$%", "123ZXC!@", "!@#)(NHL"};
    static const uint8_t pc1[2][28] = {
        {56,48,40,32,24,16,8,0,57,49,41,33,25,17,9,1,58,50,42,34,26,18,10,2,59,51,43,35},
        {62,54,46,38,30,22,14,6,61,53,45,37,29,21,13,5,60,52,44,36,28,20,12,4,27,19,11,3}
    };
    static const uint8_t pc2[48] = {13,16,10,23,0,4,2,27,14,5,20,9,22,18,11,3,25,7,15,6,26,19,12,1,
        40,51,30,36,46,54,29,39,50,44,32,47,43,48,38,55,33,52,45,41,49,35,28,31};
    static const uint8_t shifts[16] = {1,1,2,2,2,2,2,2,1,2,2,2,2,2,2,1};
    for (unsigned stage = 0; stage < 3; stage++) {
        const uint8_t *key = keys[2 - stage]; // D(K3), E(K2), D(K1).
        uint32_t halves[2] = {0, 0};
        for (unsigned h = 0; h < 2; h++)
            for (unsigned i = 0; i < 28; i++) halves[h] = (halves[h] << 1) | qrcBit(key, pc1[h][i]);
        for (unsigned round = 0; round < 16; round++) {
            unsigned shift = shifts[round];
            for (unsigned h = 0; h < 2; h++)
                halves[h] = ((halves[h] << shift) | (halves[h] >> (28 - shift))) & 0xfffffff;
            QRCRound *subkey = &qrcRounds[stage][stage == 1 ? round : 15 - round];
            for (unsigned i = 0; i < 48; i++) {
                // QQ indexes the left-aligned second half at pc2[i] - 27, not - 28.
                unsigned index = i < 24 ? pc2[i] : pc2[i] - 27;
                unsigned bit = ((halves[i / 24] << 4) >> (31 - index)) & 1;
                (*subkey)[i / 6] |= bit << (5 - i % 6);
            }
        }
    }
    static const uint8_t sbox[8][64] = {
        {14,4,13,1,2,15,11,8,3,10,6,12,5,9,0,7,0,15,7,4,14,2,13,1,10,6,12,11,9,5,3,8,
         4,1,14,8,13,6,2,11,15,12,9,7,3,10,5,0,15,12,8,2,4,9,1,7,5,11,3,14,10,0,6,13},
        {15,1,8,14,6,11,3,4,9,7,2,13,12,0,5,10,3,13,4,7,15,2,8,15,12,0,1,10,6,9,11,5,
         0,14,7,11,10,4,13,1,5,8,12,6,9,3,2,15,13,8,10,1,3,15,4,2,11,6,7,12,0,5,14,9},
        {10,0,9,14,6,3,15,5,1,13,12,7,11,4,2,8,13,7,0,9,3,4,6,10,2,8,5,14,12,11,15,1,
         13,6,4,9,8,15,3,0,11,1,2,12,5,10,14,7,1,10,13,0,6,9,8,7,4,15,14,3,11,5,2,12},
        {7,13,14,3,0,6,9,10,1,2,8,5,11,12,4,15,13,8,11,5,6,15,0,3,4,7,2,12,1,10,14,9,
         10,6,9,0,12,11,7,13,15,1,3,14,5,2,8,4,3,15,0,6,10,10,13,8,9,4,5,11,12,7,2,14},
        {2,12,4,1,7,10,11,6,8,5,3,15,13,0,14,9,14,11,2,12,4,7,13,1,5,0,15,10,3,9,8,6,
         4,2,1,11,10,13,7,8,15,9,12,5,6,3,0,14,11,8,12,7,1,14,2,13,6,15,0,9,10,4,5,3},
        {12,1,10,15,9,2,6,8,0,13,3,4,14,7,5,11,10,15,4,2,7,12,9,5,6,1,13,14,0,11,3,8,
         9,14,15,5,2,8,12,3,7,0,4,10,1,13,11,6,4,3,2,12,9,5,15,10,11,14,1,7,6,0,8,13},
        {4,11,2,14,15,0,8,13,3,12,9,7,5,10,6,1,13,0,11,7,4,9,1,10,14,3,5,12,2,15,8,6,
         1,4,11,13,12,3,7,14,10,15,6,8,0,5,9,2,6,11,13,8,1,4,10,7,9,5,0,15,14,2,3,12},
        {13,2,8,4,6,15,11,1,10,9,3,14,5,0,12,7,1,15,13,8,10,3,7,4,12,5,6,11,0,14,9,2,
         7,11,4,1,9,12,14,2,0,6,10,13,15,3,5,8,2,1,14,7,4,10,8,13,15,12,9,0,3,5,6,11}
    };
    static const uint8_t p[32] = {15,6,19,20,28,11,27,16,0,14,22,25,4,17,30,9,1,7,23,13,31,26,2,8,18,12,29,5,21,10,3,24};
    for (unsigned box = 0; box < 8; box++) {
        for (unsigned x = 0; x < 64; x++) {
            unsigned index = (x & 32) | ((x & 1) << 4) | ((x & 30) >> 1);
            uint32_t value = (uint32_t)sbox[box][index] << (28 - box * 4);
            for (unsigned i = 0; i < 32; i++)
                qrcSubstitution[box][x] |= ((value >> (31 - p[i])) & 1u) << (31 - i);
        }
    }
}

static void decryptQRCBlock(const uint8_t input[8], uint8_t output[8]) {
    static const uint8_t ip[64] = {57,49,41,33,25,17,9,1,59,51,43,35,27,19,11,3,
        61,53,45,37,29,21,13,5,63,55,47,39,31,23,15,7,56,48,40,32,24,16,8,0,
        58,50,42,34,26,18,10,2,60,52,44,36,28,20,12,4,62,54,46,38,30,22,14,6};
    uint32_t left = 0, right = 0;
    for (unsigned i = 0; i < 32; i++) {
        left = (left << 1) | qrcBit(input, ip[i]);
        right = (right << 1) | qrcBit(input, ip[i + 32]);
    }
    for (unsigned stage = 0; stage < 3; stage++) {
        for (unsigned round = 0; round < 16; round++) {
            uint32_t window = (right >> 1) | (right << 31), next = left;
            for (unsigned box = 0; box < 8; box++) {
                next ^= qrcSubstitution[box][(window >> 26) ^ qrcRounds[stage][round][box]];
                window = (window << 4) | (window >> 28);
            }
            left = right;
            right = next;
        }
        uint32_t swap = left; left = right; right = swap;
    }
    for (unsigned i = 0; i < 64; i++) {
        unsigned bit = ((i < 32 ? left : right) >> (31 - i % 32)) & 1;
        output[(ip[i] / 8) ^ 3] |= bit << (7 - ip[i] % 8);
    }
}

static uint8_t hexDigit(unichar c) {
    return c <= '9' ? c - '0' : (c | 32) - 'a' + 10;
}

static NSData *decryptQRCHex(NSString *encoded) {
    if (encoded.length % 16) return nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ prepareQRCDecryption(); });
    NSMutableData *plain = [NSMutableData dataWithLength:encoded.length / 2];
    uint8_t *output = plain.mutableBytes;
    for (NSUInteger i = 0; i < plain.length; i += 8) {
        unichar digits[16];
        uint8_t block[8];
        [encoded getCharacters:digits range:NSMakeRange(2 * i, 16)];
        for (unsigned j = 0; j < 8; j++) block[j] = (hexDigit(digits[2*j]) << 4) | hexDigit(digits[2*j+1]);
        decryptQRCBlock(block, output + i);
    }
    return plain;
}

static NSArray<SGKaraokeLine *> *qrcLines(NSString *text) {
    NSRange marker = [text rangeOfString:@"LyricContent=\""];
    if (marker.location == NSNotFound) return nil;
    NSUInteger from = NSMaxRange(marker);
    NSRange end = [text rangeOfString:@"\"" options:0 range:NSMakeRange(from, text.length - from)];
    if (end.location == NSNotFound) return nil;
    NSString *attribute = [text substringWithRange:NSMakeRange(from, end.location - from)];
    attribute = [[attribute stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"]
        stringByReplacingOccurrencesOfString:@"\n" withString:@"&#10;"];
    NSXMLParser *xml = [[NSXMLParser alloc] initWithData:
        [[NSString stringWithFormat:@"<q text=\"%@\"/>", attribute] dataUsingEncoding:NSUTF8StringEncoding]];
    SGQQContentReader *reader = [SGQQContentReader new];
    xml.delegate = reader;
    xml.shouldResolveExternalEntities = NO;
    if (![xml parse] || !reader.content.length) return nil;
    static NSRegularExpression *header, *clock, *tag;
    static NSCharacterSet *nonDigits;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        header = [NSRegularExpression regularExpressionWithPattern:@"^\\[(\\d+),(\\d+)\\]" options:0 error:nil];
        // Recognize clock tuples before validating their fields; skipping a malformed tuple would
        // silently turn it into the next timed word's text.
        clock = [NSRegularExpression regularExpressionWithPattern:@"\\(([^(),]*),([^()]*)\\)" options:0 error:nil];
        nonDigits = [NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet;
        tag = [NSRegularExpression regularExpressionWithPattern:@"^\\[[A-Za-z]+:.*\\]$" options:0 error:nil];
    });
    NSMutableArray *lines = [NSMutableArray array];
    for (NSString *row in [reader.content componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        if (!row.length || [tag firstMatchInString:row options:0 range:NSMakeRange(0, row.length)]) continue;
        NSTextCheckingResult *head = [header firstMatchInString:row options:0 range:NSMakeRange(0, row.length)];
        if (!head) return nil;
        double start, duration;
        if (!SGLyricsNumber([row substringWithRange:[head rangeAtIndex:1]], &start) ||
            !SGLyricsNumber([row substringWithRange:[head rangeAtIndex:2]], &duration) ||
            start + duration > SGKaraokeMaxTimeMs) return nil;
        NSUInteger cursor = NSMaxRange(head.range);
        NSArray *clocks = [clock matchesInString:row options:0 range:NSMakeRange(cursor, row.length - cursor)];
        NSMutableArray *pieces = [NSMutableArray array];
        double previous = start;
        for (NSTextCheckingResult *match in clocks) {
            NSString *raw = [row substringWithRange:NSMakeRange(cursor, match.range.location - cursor)];
            NSString *atText = [row substringWithRange:[match rangeAtIndex:1]];
            NSString *lengthText = [row substringWithRange:[match rangeAtIndex:2]];
            double at, length;
            if (!raw.length || [atText rangeOfCharacterFromSet:nonDigits].location != NSNotFound ||
                [lengthText rangeOfCharacterFromSet:nonDigits].location != NSNotFound ||
                !SGLyricsNumber(atText, &at) || !SGLyricsNumber(lengthText, &length) ||
                at < previous || at + length > SGKaraokeMaxTimeMs) return nil;
            SGKaraokePiece *piece = [SGKaraokePiece new];
            piece.text = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            piece.spaceBefore = [NSCharacterSet.whitespaceCharacterSet characterIsMember:[raw characterAtIndex:0]];
            piece.spaceAfter = [NSCharacterSet.whitespaceCharacterSet characterIsMember:[raw characterAtIndex:raw.length - 1]];
            piece.start = (NSInteger)at;
            piece.end = (NSInteger)(at + length);
            [pieces addObject:piece];
            previous = at;
            cursor = NSMaxRange(match.range);
        }
        if (cursor != row.length || !pieces.count) return nil;
        SGKaraokeLine *line = SGKaraokePieceLine(pieces, (NSInteger)start, (NSInteger)(start + duration));
        if (!line) return nil;
        line.timing = SGKaraokeTimingWords;
        [lines addObject:line];
    }
    return lines.count ? lines : nil;
}

SGLyricsResult *SGQQMusicResult(id payload) {
    NSString *encoded = SGLyricsString(payload, 2 * kQRCMaxBytes);
    if (!encoded.length) return nil;
    static NSCharacterSet *nonHex;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ nonHex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet; });
    BOOL hex = [encoded rangeOfCharacterFromSet:nonHex].location == NSNotFound;
    NSData *bytes;
    if (hex) bytes = decryptQRCHex(encoded);
    else {
        if (encoded.length > ((kQRCMaxBytes + 2) / 3) * 4) return nil;
        bytes = [[NSData alloc] initWithBase64EncodedString:encoded options:0];
    }
    if (!bytes.length || bytes.length > kQRCMaxBytes) return nil;
    // Hex crypt=0 replies contain encrypted zlib; only base64 can carry uncompressed UTF-8.
    const uint8_t *header = bytes.bytes;
    BOOL zipped = bytes.length >= 2 && (header[0] & 15) == Z_DEFLATED &&
        (header[0] >> 4) <= 7 && ((header[0] << 8) + header[1]) % 31 == 0;
    NSString *text;
    if (zipped) {
        NSMutableData *expanded = [NSMutableData dataWithLength:kQRCMaxBytes];
        uLongf length = kQRCMaxBytes;
        uLong consumed = bytes.length;
        if (uncompress2(expanded.mutableBytes, &length, bytes.bytes, &consumed) != Z_OK) return nil;
        // Only the unfinished final cipher block can extend past the zlib stream.
        if (hex && bytes.length - consumed >= 8) return nil;
        expanded.length = length;
        text = [[NSString alloc] initWithData:expanded encoding:NSUTF8StringEncoding];
    } else if (hex) return nil;
    else text = [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding];
    if (!text.length) return nil;
    NSArray *lines = qrcLines(text);
    return lines ? SGLyricsResultWithLines(lines, nil) : SGLyricsLRCResult(text);
}

static void lyricsFor(SGLyricsRequestContext *context, NSNumber *song, BOOL qrc, void (^done)(SGLyricsResult *)) {
    ask(context, kLyricRequest, @{@"module": @"music.musichallSong.PlayLyricInfo", @"method": @"GetPlayLyricInfo",
        @"param": @{@"crypt": @0, @"qrc": @(qrc), @"songID": song}},
        ^id(id data) {
            id payload = dig(data, @[@"lyric"]);
            SGLyricsResult *result = SGQQMusicResult(payload);
            if (payload && payload != NSNull.null && ![payload isEqual:@""] && !result) [context noteFailure:YES];
            return result;
        }, ^(SGLyricsResult *result) {
            if (!result && qrc) { lyricsFor(context, song, NO, done); return; }
            SGLog(@"qqmusic: %lu timed lines", (unsigned long)result.karaokeLines.count);
            done(result);
        });
}

SGLyricsAsk SGQQMusicAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *result)) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ SGQQMusicAsk(query, done); }); return; }
    NSString *lead = SGLyricsLeadArtist(query.artist);
    if (!SGLyricsChineseTitleKeyWithoutGuest(query.title).length || !SGLyricsMatchKey(lead).length) {
        done(nil);
        return;
    }
    NSString *title = SGLyricsMatchKey(query.title), *artist = [query.artist copy];
    NSInteger seconds = query.seconds;
    ask(query.requestContext, @"req", @{@"module": @"music.search.SearchCgiService", @"method": @"DoSearchForQQMusicDesktop", @"param": @{
        @"query": [NSString stringWithFormat:@"%@ %@", query.title, lead],
        @"search_type": @0, @"grp": @1, @"num_per_page": @8, @"page_num": @1,
    }}, ^id(id found) {
        id list = dig(found, @[@"body", @"song", @"list"]);
        if ([list isKindOfClass:NSArray.class] && ![list count])
            query.requestContext.emptyNameSearch = SGQQMusicAsk;
        return songFor(found, title, artist, seconds);
    }, ^(NSNumber *song) {
        if (!song) {
            SGLog(@"qqmusic: no matching recording");
            done(nil);
            return;
        }
        lyricsFor(query.requestContext, song, YES, done);
    });
};
