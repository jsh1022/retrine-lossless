#import "LyricsPiPText.h"

SGLyricsPiPTextKind SGLyricsPiPTextFor(NSArray<SGKaraokeLine *> *lines, NSInteger positionMs,
<<<<<<< HEAD
                                       NSString **current, NSString **next) {
    SGLyricsPiPTextKind kind = SGLyricsPiPTextNoLyrics;
=======
                                       NSString **current, NSString **next, SGKaraokeLine **selected,
                                       NSInteger *intervalStartMs, NSInteger *nextBoundaryMs) {
    SGLyricsPiPTextKind kind = SGLyricsPiPTextNoLyrics;
    SGKaraokeLine *source = nil;
    NSInteger startBoundary = NSIntegerMin;
    NSInteger boundary = NSIntegerMax;
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
    NSString *shown = @"", *following = @"";
    if (lines && !lines.count) {
        kind = SGLyricsPiPTextInstrumental;
    } else if (lines.count) {
        BOOL timed = NO;
        for (SGKaraokeLine *line in lines) {
            if (line.start > 0 || line.end > 0) { timed = YES; break; }
        }
        if (!timed || SGKaraokeLinesTiming(lines) == SGKaraokeTimingNone) {
            kind = SGLyricsPiPTextUntimed;
            shown = SGKaraokeLineText(lines.firstObject);
        } else {
            NSInteger index = SGKaraokeLeadLine(lines, positionMs);
            SGKaraokeLine *line = index >= 0 ? lines[index] : nil;
            if (index >= 0) {
                startBoundary = line.start;
                for (NSInteger j = 0; j < index; j++) {
                    NSInteger prevStart = lines[j].start;
                    if (prevStart > startBoundary) startBoundary = prevStart;
                    NSInteger prevEnd = SGKaraokeSungEnd(lines[j]);
                    if (prevEnd > startBoundary) startBoundary = prevEnd;
                }
            }
            // LeadLine keeps the last line between verses and after the song's final lyric. Only a word-timed
            // line's end is the source's; a line-timed one's is an estimate (KaraokeTiming.m timedLine) that
            // can run out mid-note, and its breaks come as their own empty or ♪ lines.
<<<<<<< HEAD
            NSInteger end = MAX(line.end, line.words.lastObject.end);
            BOOL over = line.timing == SGKaraokeTimingWords && positionMs > end;
            NSString *text = line && !over ? SGKaraokeLineText(line) : @"♪";
            if (index + 1 < (NSInteger)lines.count) following = SGKaraokeLineText(lines[index + 1]);
=======
            NSString *rawText = line ? SGKaraokeLineText(line) : nil;
            BOOL hasLineText = rawText.length && ![rawText isEqualToString:@"♪"];
            NSInteger end = line ? MAX(line.end, line.words.lastObject.end) : 0;
            BOOL over = line != nil && line.timing == SGKaraokeTimingWords && positionMs > end;
            if (over && hasLineText && end < NSIntegerMax && end + 1 > startBoundary) startBoundary = end + 1;
            NSString *text = line && !over ? rawText : @"♪";
            if (index + 1 < (NSInteger)lines.count) {
                SGKaraokeLine *nextLine = lines[index + 1];
                following = SGKaraokeLineText(nextLine);
                boundary = line ? MAX(nextLine.start, SGKaraokeSungEnd(line)) : nextLine.start;
            }
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
            if (!text.length || [text isEqualToString:@"♪"]) {
                kind = SGLyricsPiPTextInstrumental;
            } else {
                kind = SGLyricsPiPTextLine;
                shown = text;
            }
        }
    }
    if (current) *current = shown ?: @"";
    if (next) *next = following ?: @"";
<<<<<<< HEAD
=======
    if (selected) *selected = source;
    if (intervalStartMs) *intervalStartMs = startBoundary;
    if (nextBoundaryMs) *nextBoundaryMs = boundary;
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
    return kind;
}

SGKaraokeLine *SGLyricsPiPSelectedLine(NSArray<SGKaraokeLine *> *lines, NSInteger positionMs) {
    SGLyricsPiPTextKind kind = SGLyricsPiPTextFor(lines, positionMs, NULL, NULL);
    if (kind == SGLyricsPiPTextUntimed) return lines.firstObject;
    if (kind != SGLyricsPiPTextLine) return nil;
    NSInteger index = SGKaraokeLeadLine(lines, positionMs);
    return index >= 0 ? lines[index] : nil;
}
