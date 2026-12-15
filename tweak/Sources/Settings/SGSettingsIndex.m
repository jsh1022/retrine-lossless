#import "SGSettingsIndex.h"
#import <objc/runtime.h>
#import <stdlib.h>

static const NSUInteger kDepth = 3;
static const NSUInteger kMostHits = 60;
static const NSUInteger kMostRecents = 6;

#pragma mark - folding

NSString *SGSearchFold(NSString *text) {
    return [text ?: @"" stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch
                                            locale:NSLocale.currentLocale];
}

// The 19 Hangul compatibility jamo initial consonants (ㄱ..ㅎ).
static const unichar kInitialChars[19] = {
    0x3131, 0x3132, 0x3134, 0x3137, 0x3138, 0x3139, 0x3141, 0x3142, 0x3143, 0x3145,
    0x3146, 0x3147, 0x3148, 0x3149, 0x314A, 0x314B, 0x314C, 0x314D, 0x314E,
};

static NSInteger initialsIndex(unichar c) {
    if (c < 0x3131 || c > 0x314E) return NSNotFound;
    for (NSInteger i = 0; i < 19; i++) {
        if (kInitialChars[i] == c) return i;
    }
    return NSNotFound;
}

static BOOL hasSyllable(NSString *text) {
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if (c >= 0xAC00 && c <= 0xD7A3) return YES;
    }
    return NO;
}

// Each precomposed syllable becomes its initial consonant; the rest is the folded text. Folding normally keeps
// syllables precomposed, but if it decomposed them, the raw text supplies the syllables and non-syllable runs
// are folded.
static NSString *initialsForFolded(NSString *text, NSString *folded) {
    NSUInteger len = folded.length;
    if (len > 0) {
        unichar stackBuf[256];
        unichar *buf = len <= 256 ? stackBuf : malloc(len * sizeof(unichar));
        if (buf) {
            [folded getCharacters:buf range:NSMakeRange(0, len)];
            BOOL foundSyllable = NO;
            for (NSUInteger i = 0; i < len; i++) {
                unichar c = buf[i];
                if (c >= 0xAC00 && c <= 0xD7A3) {
                    buf[i] = kInitialChars[(c - 0xAC00) / 588];
                    foundSyllable = YES;
                }
            }
            if (foundSyllable) {
                NSString *result = [NSString stringWithCharacters:buf length:len];
                if (buf != stackBuf) free(buf);
                return result;
            }
            if (buf != stackBuf) free(buf);
        }
    }
    if (!hasSyllable(text)) return folded;
    NSUInteger rawLen = text.length;
    NSMutableString *initials = [NSMutableString stringWithCapacity:rawLen];
    unichar buf[64];
    NSUInteger buffered = 0;
    NSUInteger runStart = NSNotFound;
    for (NSUInteger i = 0; i < rawLen; i++) {
        unichar c = [text characterAtIndex:i];
        if (c >= 0xAC00 && c <= 0xD7A3) {
            if (runStart != NSNotFound) {
                [initials appendString:SGSearchFold([text substringWithRange:NSMakeRange(runStart, i - runStart)])];
                runStart = NSNotFound;
            }
            buf[buffered++] = kInitialChars[(c - 0xAC00) / 588];
            if (buffered == 64) {
                [initials appendString:[NSString stringWithCharacters:buf length:buffered]];
                buffered = 0;
            }
        } else {
            if (buffered > 0) {
                [initials appendString:[NSString stringWithCharacters:buf length:buffered]];
                buffered = 0;
            }
            if (runStart == NSNotFound) runStart = i;
        }
    }
    if (runStart != NSNotFound) {
        [initials appendString:SGSearchFold([text substringWithRange:NSMakeRange(runStart, rawLen - runStart)])];
    } else if (buffered > 0) {
        [initials appendString:[NSString stringWithCharacters:buf length:buffered]];
    }
    return initials;
}

NSString *SGSearchInitials(NSString *text) {
    return initialsForFolded(text, SGSearchFold(text));
}

// A word of only the 19 compatibility consonants a syllable can start with, so it is compared to initials.
BOOL SGSearchIsInitialsWord(NSString *word) {
    if (!word.length) return NO;
    for (NSUInteger i = 0; i < word.length; i++) {
        if (initialsIndex([word characterAtIndex:i]) == NSNotFound) return NO;
    }
    return YES;
}

// A query of initials words, which may be separated by spaces, also compares its start to the title's initials.
static BOOL isInitialsQuery(NSString *query) {
    NSCharacterSet *whitespace = NSCharacterSet.whitespaceCharacterSet;
    BOOL any = NO;
    for (NSUInteger i = 0; i < query.length; i++) {
        unichar c = [query characterAtIndex:i];
        if ([whitespace characterIsMember:c]) continue;
        if (initialsIndex(c) == NSNotFound) return NO;
        any = YES;
    }
    return any;
}

BOOL SGSearchWordMatches(NSString *word, NSString *folded, NSString *initials) {
    return [(SGSearchIsInitialsWord(word) ? initials : folded) containsString:word];
}

BOOL SGSearchStartsTitle(NSString *query, NSString *foldedTitle, NSString *initialsTitle) {
    if (isInitialsQuery(query) && [initialsTitle hasPrefix:query]) return YES;
    return [foldedTitle hasPrefix:query];
}

#pragma mark - the settings opened before

// A place is an array of the setting names the results led through, the searched page's row first and the row last:
// what the search remembers so the same setting is found again in any language and in the look it belongs to. It is
// never a title (those are translated and change with the language) and never what was typed.
static BOOL isPlace(id value) {
    if (![value isKindOfClass:NSArray.class] || ![value count]) return NO;
    for (id name in (NSArray *)value) {
        if (![name isKindOfClass:NSString.class] || ![name length]) return NO;
    }
    return YES;
}

static NSArray<NSArray<NSString *> *> *recentPlaces(NSArray *newest, NSArray *(^resolve)(NSArray *)) {
    NSMutableArray<NSArray<NSString *> *> *places = [NSMutableArray array];
    if (newest) [places addObject:resolve ? resolve(newest) : newest];
    for (id entry in [NSUserDefaults.standardUserDefaults arrayForKey:SGKeySearchRecents] ?: @[]) {
        if (places.count == kMostRecents) break;
        if (!isPlace(entry)) continue;
        NSArray *place = resolve ? resolve(entry) : entry;
        if (![places containsObject:place]) [places addObject:place];
    }
    return places;
}

NSArray<NSArray<NSString *> *> *SGSearchRecents(void) {
    return recentPlaces(nil, nil);
}

void SGSearchForgetRecents(void) {
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeySearchRecents];
}

#pragma mark - a row the search finds

@interface SGSettingsHit ()
@property (nonatomic, copy) NSString *title, *subtitle;
@property (nonatomic, copy) NSArray<NSString *> *trail, *place;
@property (nonatomic, copy) NSString *symbol;
@property (nonatomic, strong) UIColor *tint;
@property (nonatomic, copy) UIViewController *(^open)(void);
@property (nonatomic) BOOL opens;
// The whole text a word may be found in, and the title on its own, folded; and the same with each syllable as its
// initial, kept from the raw text in case folding decomposes Hangul.
@property (nonatomic, copy) NSString *folded, *foldedTitle, *initials, *initialsTitle;
@end

@implementation SGSettingsHit
@end

// What a row is remembered as: its own name, else its key, which the switch it stores under already gives it. A row
// with neither is not one the search can lead back to, and nor is a row under a page row with neither.
static NSString *nameOf(SGModRow *row) {
    return row.searchIdentifier.length ? row.searchIdentifier : row.key.length ? row.key : nil;
}

static SGSettingsHit *hitFor(SGModRow *row, SGModRow *lead, NSArray<NSString *> *trail, NSArray<NSString *> *names,
                             UIViewController *(^opener)(void)) {
    SGSettingsHit *hit = [SGSettingsHit new];
    hit.title = row.title;
    hit.subtitle = row.subtitle;
    hit.trail = trail;
    // A name of its own, or one the page above gave it; a chain with a gap in it is no place at all.
    NSString *name = nameOf(row);
    hit.place = name && names ? [names arrayByAddingObject:name] : nil;
    hit.symbol = lead.symbol;
    hit.tint = lead.tint;
    // A row that opens a page is found as that page, whatever kind it is; a choice row's list is not one, and the
    // row itself is what is found.
    hit.opens = row.page && !row.choice;
    hit.open = hit.opens ? row.page : opener;
    NSString *foldedTitle = SGSearchFold(row.title);
    NSString *initialsTitle = initialsForFolded(row.title, foldedTitle);
    hit.foldedTitle = foldedTitle;
    hit.initialsTitle = initialsTitle;
    if (row.subtitle.length || trail.count || row.searchKeywords.length) {
        NSString *rest = [@[row.subtitle ?: @"", [trail componentsJoinedByString:@" "], row.searchKeywords ?: @""] componentsJoinedByString:@"\n"];
        NSString *foldedRest = SGSearchFold(rest);
        NSString *initialsRest = initialsForFolded(rest, foldedRest);
        hit.folded = [NSString stringWithFormat:@"%@\n%@", foldedTitle, foldedRest];
        hit.initials = (initialsTitle == foldedTitle && initialsRest == foldedRest)
            ? hit.folded
            : [NSString stringWithFormat:@"%@\n%@", initialsTitle, initialsRest];
    } else {
        hit.folded = foldedTitle;
        hit.initials = initialsTitle;
    }
    return hit;
}

#pragma mark - the pages read so far

// A page still to be read: what builds it, the pages above its rows, the names of the settings those pages are, what
// picking one of its rows opens, and the searched page's row its tile comes from. It is built in the pass that reads
// it, so one pass builds one page.
@interface SGSettingsPending : NSObject
@property (nonatomic, copy) UIViewController *(^factory)(void);
@property (nonatomic, copy) NSArray<NSString *> *trail;
@property (nonatomic, copy) NSArray<NSString *> *names;   // the place's names so far; nil when the chain has a gap
@property (nonatomic, copy) UIViewController *(^opener)(void);
@property (nonatomic, strong) SGModRow *top;
@property (nonatomic) NSUInteger depth;
@end

@implementation SGSettingsPending
@end

static char kRenameKey, kPlacesKey;

void SGSettingsIndexRenamesWith(SGModPage *page, void (^rename)(void)) {
    objc_setAssociatedObject(page, &kRenameKey, rename, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

void SGSettingsIndexMovesWith(SGModPage *page, NSArray *(^resolve)(NSArray *)) {
    objc_setAssociatedObject(page, &kPlacesKey, resolve, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

@implementation SGSettingsIndex {
    NSMutableArray<SGSettingsHit *> *_all;
    NSMutableArray<SGSettingsPending *> *_todo;
    NSArray *(^_resolve)(NSArray *);
}

- (void)startWithRoot:(SGModPage *)root {
    _generation++;
    _all = [NSMutableArray array];
    _todo = [NSMutableArray array];
    _resolve = objc_getAssociatedObject(root, &kPlacesKey);
    if (!root) return;
    void (^rename)(void) = objc_getAssociatedObject(root, &kRenameKey);
    if (rename) rename();
    [self read:root.sections trail:@[] names:@[] opener:nil top:nil depth:0];
}

- (BOOL)running {
    return _todo != nil;
}

- (void)stop {
    _generation++;
    _all = nil;
    _todo = nil;
}

// Runs the pass the index was asked for, then asks for the one after it. A scheduled selector is given an object, so
// the generation travels in a number and is unboxed here; a pass of a build the index left (started again, or
// stopped) builds nothing.
- (void)stepScheduled:(NSNumber *)generation {
    if (generation.unsignedIntegerValue != _generation || ![self step]) return;
    [self performSelector:@selector(stepScheduled:) withObject:generation afterDelay:0];
}

- (void)scheduleStep {
    [self performSelector:@selector(stepScheduled:) withObject:@(_generation) afterDelay:0];
}

- (BOOL)step {
    if (!_todo) return NO;
    if (!_todo.count) {
        // Read to the end: the passes are over, and what was read stays.
        _todo = nil;
        if (_grew) _grew();   // so the results can say there are none
        return NO;
    }
    SGSettingsPending *pending = _todo.firstObject;
    [_todo removeObjectAtIndex:0];
    [self readPending:pending];
    if (_grew) _grew();
    return YES;
}

- (void)readPending:(SGSettingsPending *)pending {
    UIViewController *child = pending.factory ? pending.factory() : nil;
    NSArray *sections;
    if ([child isKindOfClass:SGModPage.class]) sections = ((SGModPage *)child).sections;
    else if ([child conformsToProtocol:@protocol(SGSettingsSearchPages)])
        sections = @[SGSection(nil, [(id<SGSettingsSearchPages>)child sg_searchPageRows])];
    else return;
    [self read:sections trail:pending.trail names:pending.names opener:pending.opener top:pending.top depth:pending.depth];
}

// Reads a page's rows, adds their hits, and puts the page each of them opens in line to be read, within reach.
- (void)read:(NSArray<SGModSection *> *)sections trail:(NSArray<NSString *> *)trail names:(NSArray<NSString *> *)names opener:(UIViewController *(^)(void))opener
         top:(SGModRow *)top depth:(NSUInteger)depth {
    for (SGModSection *section in sections) {
        for (SGModRow *row in section.rows) {
            // A row that shows only under some other setting is left out while it would not show.
            if (!row.title.length || (row.visible && !row.visible())) continue;
            SGModRow *lead = top ?: row;
            NSString *name = nameOf(row);
            [_all addObject:hitFor(row, lead, trail, names, opener)];
            if (row.page && !row.choice && depth < kDepth) {
                SGSettingsPending *pending = [SGSettingsPending new];
                pending.factory = row.page;
                pending.trail = [trail arrayByAddingObject:row.title];
                // A page whose own row has no name keeps the chain broken, so none of its rows is remembered.
                pending.names = name && names ? [names arrayByAddingObject:name] : nil;
                pending.opener = row.page;
                pending.top = lead;
                pending.depth = depth + 1;
                [_todo addObject:pending];
            }
        }
    }
}

- (NSArray<SGSettingsHit *> *)hitsForQuery:(NSString *)query {
    query = [SGSearchFold(query) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (!query.length || !_all) return @[];
    NSArray<NSString *> *words = [query componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSMutableArray<SGSettingsHit *> *ranks[3] = {[NSMutableArray array], [NSMutableArray array], [NSMutableArray array]};
    for (SGSettingsHit *hit in _all) {
        BOOL found = YES, inTitle = YES;
        for (NSString *word in words) {
            if (!word.length) continue;
            if (!SGSearchWordMatches(word, hit.folded, hit.initials)) { found = NO; break; }
            inTitle = inTitle && SGSearchWordMatches(word, hit.foldedTitle, hit.initialsTitle);
        }
        if (!found) continue;
        [ranks[SGSearchStartsTitle(query, hit.foldedTitle, hit.initialsTitle) ? 0 : inTitle ? 1 : 2] addObject:hit];
    }
    NSMutableArray<SGSettingsHit *> *hits = [NSMutableArray array];
    for (int i = 0; i < 3; i++) [hits addObjectsFromArray:ranks[i]];
    return hits.count > kMostHits ? [hits subarrayWithRange:NSMakeRange(0, kMostHits)] : hits;
}

- (void)rememberPlace:(NSArray<NSString *> *)place {
    if (isPlace(place)) [NSUserDefaults.standardUserDefaults setObject:recentPlaces(place, _resolve) forKey:SGKeySearchRecents];
}

- (NSArray<SGSettingsHit *> *)recentHits {
    NSMutableArray<SGSettingsHit *> *hits = [NSMutableArray array];
    for (NSArray<NSString *> *place in recentPlaces(nil, _resolve)) {
        for (SGSettingsHit *hit in _all) {
            if (![hit.place isEqualToArray:place]) continue;
            [hits addObject:hit];
            break;
        }
    }
    return hits;
}

@end
