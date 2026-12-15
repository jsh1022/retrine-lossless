// Holding a line in the redesign's lyrics (Redesigned/Lyrics/SGRKaraokeView.m): the menu it opens, what Copy puts
// on the pasteboard, what Share says, a line corrected through Edit, VoiceOver's actions, and the menu's anchor and
// dismissal through the press, through a menu replacing another one, and through each way a line's view can go. The
// real view, with ../lyrics/stubs.m for the player.
//
// The press is reported to the view's own -held: one recognizer state at a time (Began, Changed, Ended), the edit menu
// interaction's presentation is recorded instead of shown, and the delegate's three answers (items, anchor, dismissal)
// are called with a configuration by hand: recognition itself (the long press against the page's tap and scroll),
// UIKit presenting the menu and the pasteboard, and a finger on the share sheet or the mic are the phone's, listed in
// README.md.
//
//     ./build.sh
//     xcrun simctl install <udid> build/LyricsHoldHarness.app
//     xcrun simctl launch --console <udid> com.vojta.lyricsholdharness -check 1
//     xcrun simctl launch --console <udid> com.vojta.lyricsholdharness -relaunch 1
//
// -check 1 prints PASS and FAIL lines and exits with the number of failures; it leaves one line corrected for
// -relaunch 1, in the next process, to find and take back.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "Redesigned/Lyrics/SGRKaraokeView.h"
#import "Core/SGCore.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsMeanings/Meanings.h"
#import "../harness-fail.h"
#include "screen-tree.inc"
#include "lyric-card-picker.inc"

extern NSString *SGHarnessPlayingTrack;
extern void (^SGHarnessLyricCardPresented)(NSArray<SGRLyricCardLine *> *, NSUInteger);

static NSArray<SGRLyricCardLine *> *sg_sharedCardLines;

void SGRShareLyricCard(NSArray<SGRLyricCardLine *> *lines, BOOL pronunciation, NSString *trackID, UIViewController *host,
                       UIBarButtonItem *item, void (^done)(BOOL shared)) {
    sg_sharedCardLines = [lines copy];
    if (done) done(YES);
}

static int failures;

static void check(BOOL ok, NSString *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what.UTF8String);
    fflush(stdout);
    if (!ok) failures++;
}

static void after(double seconds, dispatch_block_t block) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}

static SGKaraokeLine *sungLine(NSInteger start, NSString *text) {
    NSMutableArray<SGKaraokeWord *> *words = [NSMutableArray array];
    NSInteger at = start;
    for (NSString *piece in [text componentsSeparatedByString:@" "]) {
        SGKaraokeWord *word = [SGKaraokeWord new];
        word.text = piece;
        word.start = at;
        word.end = at + 450;
        at += 500;
        [words addObject:word];
    }
    SGKaraokeLine *made = [SGKaraokeLine new];
    made.words = words;
    made.start = start;
    made.end = at;
    return made;
}

// A press reported where it is asked for, in whatever state the check puts it in.
@interface SGHold : UILongPressGestureRecognizer
@property (nonatomic) CGPoint point;
@property (nonatomic) UIGestureRecognizerState forced;
@end

@implementation SGHold
- (UIGestureRecognizerState)state { return self.forced; }
- (CGPoint)locationInView:(UIView *)view { return [view convertPoint:self.point fromView:nil]; }
@end

// The press as the view's own recognizer reports it, one state at a time: Began opens the menu, and Changed and
// Ended follow on the same line. (The recognizer's own arbitration with the page's tap and scroll is a finger's
// work, done on the phone.)
static void hold(SGRKaraokeView *view, CGPoint inWindow, UIGestureRecognizerState state) {
    SGHold *press = [SGHold new];
    press.point = inWindow;
    press.forced = state;
    ((void (*)(id, SEL, id))objc_msgSend)(view, NSSelectorFromString(@"held:"), press);
}

static CGPoint middleOf(UIView *line) {
    return [line convertPoint:CGPointMake(CGRectGetMidX(line.bounds), CGRectGetMidY(line.bounds)) toView:nil];
}

static void pressLine(SGRKaraokeView *view, UIView *line) {
    hold(view, middleOf(line), UIGestureRecognizerStateBegan);
}

// The configuration the page last asked to present: the interaction's own -presentEditMenuWithConfiguration: is
// taken over here, since there is no UIKit presentation in this check, and the delegate is asked about it by hand.
static UIEditMenuConfiguration *sg_presented;
static UIEditMenuInteraction *sg_presenter;

static void recordPresented(id self, SEL _cmd, UIEditMenuConfiguration *configuration) {
    sg_presenter = self;
    sg_presented = configuration;
}

// The delegate's two answers the check asks for, for `configuration`: the menu's items, and the rectangle its arrow
// points at.
static UIMenu *menuFor(SGRKaraokeView *view, UIEditMenuConfiguration *configuration) {
    return ((UIMenu *(*)(id, SEL, id, id, id))objc_msgSend)(view,
        NSSelectorFromString(@"editMenuInteraction:menuForConfiguration:suggestedActions:"), nil, configuration, @[]);
}

static CGRect targetOf(SGRKaraokeView *view, UIEditMenuConfiguration *configuration) {
    return [(id<UIEditMenuInteractionDelegate>)view editMenuInteraction:sg_presenter
                                             targetRectForConfiguration:configuration];
}

// A menu going away, as UIKit tells the delegate it is.
static void dismissMenu(SGRKaraokeView *view, UIEditMenuConfiguration *configuration) {
    ((void (*)(id, SEL, id, id, id))objc_msgSend)(view,
        NSSelectorFromString(@"editMenuInteraction:willDismissMenuForConfiguration:animator:"), nil, configuration, nil);
}

// What the page still holds for the menu: whether a line is held at all, which only its own menu's dismissal or its
// view's going clears. The anchor alone cannot say, since a detached view's anchor is nothing too.
static BOOL holding(SGRKaraokeView *view) {
    return [view valueForKey:@"heldLine"] != nil;
}

static NSArray<NSString *> *titlesOf(UIMenu *menu) {
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    for (UIMenuElement *item in menu.children) [titles addObject:item.title];
    return titles;
}

static void tapAction(UIMenuElement *item) {
    if (![item isKindOfClass:UIAction.class]) return;
    ((UIActionHandler)[item valueForKey:@"handler"])((UIAction *)item);
}

static UIView *lineViewAt(SGRKaraokeView *view, NSInteger index) {
    return [view valueForKey:@"shown"][@(index)];
}

// The points a rectangle covers, as "x,y w×h", for the check's own lines.
static NSString *rectText(CGRect rect) {
    return CGRectIsNull(rect) ? @"nothing" : [NSString stringWithFormat:@"%.0f,%.0f %.0f×%.0f",
                                              rect.origin.x, rect.origin.y, rect.size.width, rect.size.height];
}

// The meaning Genius would have handed over for a line, set as askMeanings: does once it lands: the view's own
// dictionary, and each line's view marked with its line's, which files the VoiceOver actions.
static void giveMeanings(SGRKaraokeView *view, NSDictionary<NSNumber *, NSArray<SGLyricsMeaning *> *> *meanings) {
    [view setValue:meanings forKey:@"meanings"];
    NSDictionary<NSNumber *, UIView *> *shown = [view valueForKey:@"shown"];
    for (NSNumber *index in shown) {
        if (!meanings[index]) continue;
        ((void (*)(id, SEL, id))objc_msgSend)(shown[index], NSSelectorFromString(@"markMeaning:"), meanings[index]);
    }
}

static void runActionChecks(SGRKaraokeView *view, NSArray<SGKaraokeLine *> *lines);
static void runEditChecks(SGRKaraokeView *view, NSArray<SGKaraokeLine *> *lines);
static void runSavedChecks(SGRKaraokeView *view, NSArray<SGKaraokeLine *> *lines, NSString *track, NSString *original);
static void runRefreshBindingChecks(SGRKaraokeView *view, NSArray<SGKaraokeLine *> *originalLines, NSString *track);

static void runChecks(SGRKaraokeView *view) {
    NSArray<SGKaraokeLine *> *lines = [view valueForKey:@"lines"];
    // Lines: 0 a plain line, 1 the one with a meaning, 2 an empty line, 3 an instrumental break's mark, 4 another,
    // 5 the first one's words sung again.
    if (lines.count != 6 || !lineViewAt(view, 0) || !lineViewAt(view, 1)) {
        check(NO, [NSString stringWithFormat:@"the view shows the song's six lines and makes their views (%lu)", (unsigned long)lines.count]);
        printf("%d failed\n", failures);
        fflush(stdout);
        HARNESS_FAIL(@"%d failed", failures);
    }
    SGLyricsMeaning *meaning = [SGLyricsMeaning new];
    meaning.fragment = SGKaraokeLineText(lines[1]);
    meaning.body = @"What the line means, as the harness has it.";
    meaning.author = SGLyricsMeaningByArtist;
    meaning.url = @"https://genius.com/";
    giveMeanings(view, @{@1: @[meaning]});
    UIView *plain = lineViewAt(view, 0), *meaningful = lineViewAt(view, 1);

    pressLine(view, plain);
    NSArray<NSString *> *titles = titlesOf(menuFor(view, sg_presented));
    check([titles isEqualToArray:@[@"Copy", @"Share", @"Share as Card", @"Edit"]],
          [NSString stringWithFormat:@"a line with no meaning offers Copy, Share, Share as Card and Edit (%@)", [titles componentsJoinedByString:@", "]]);

    // The anchor through the press's own life: Began opens it, Changed and Ended leave it where it was, and only the
    // menu's dismissal lets it go.
    UIEditMenuConfiguration *first = sg_presented;
    CGRect anchor = targetOf(view, first);
    hold(view, middleOf(plain), UIGestureRecognizerStateChanged);
    CGRect moved = targetOf(view, first);
    check(!CGRectIsNull(anchor) && CGRectEqualToRect(moved, anchor),
          [NSString stringWithFormat:@"a moved finger keeps the menu's anchor (%@ → %@)", rectText(anchor), rectText(moved)]);
    hold(view, middleOf(plain), UIGestureRecognizerStateEnded);
    CGRect released = targetOf(view, first);
    check(CGRectEqualToRect(released, anchor),
          [NSString stringWithFormat:@"and letting go keeps it too, until the menu goes (%@)", rectText(released)]);
    dismissMenu(view, first);
    check(CGRectIsNull(targetOf(view, first)), @"the menu dismissed, the line is let go");

    // A press on another line while the first menu is up: UIKit presents the new menu after telling the delegate the
    // old one is gone, and that dismissal is not the new line's to answer.
    pressLine(view, plain);
    UIEditMenuConfiguration *replaced = sg_presented;
    pressLine(view, meaningful);
    UIEditMenuConfiguration *replacement = sg_presented;
    dismissMenu(view, replaced);
    UIMenu *menu = menuFor(view, replacement);
    titles = titlesOf(menu);
    check(replacement != replaced && [titles isEqualToArray:@[@"Meaning", @"Copy", @"Share", @"Share as Card", @"Edit"]]
          && CGRectEqualToRect(targetOf(view, replacement), [meaningful convertRect:meaningful.bounds toView:view]),
          [NSString stringWithFormat:@"the menu replacing another keeps its line's items and anchor (%@, %@)",
           [titles componentsJoinedByString:@", "], rectText(targetOf(view, replacement))]);
    UIPasteboard.generalPasteboard.string = @"before";
    if (menu.children.count == 5) tapAction(menu.children[1]);
    check([UIPasteboard.generalPasteboard.string isEqualToString:SGKaraokeLineText(lines[1])],
          [NSString stringWithFormat:@"Copy puts the line and nothing else on the pasteboard (\"%@\")", UIPasteboard.generalPasteboard.string]);
    dismissMenu(view, replacement);
    check(!holding(view) && CGRectIsNull(targetOf(view, replacement)), @"and its own dismissal lets it go");

    // A menu left over from before answers for nothing: the line that replaced it is not its to offer or point at.
    pressLine(view, plain);
    UIEditMenuConfiguration *older = sg_presented;
    pressLine(view, meaningful);
    UIEditMenuConfiguration *current = sg_presented;
    check(older != current && menuFor(view, older).children.count == 0 && CGRectIsNull(targetOf(view, older)),
          @"a menu that has been replaced offers no items and no anchor of its own");
    dismissMenu(view, older);
    check(holding(view) && !CGRectIsNull(targetOf(view, current)),
          @"and its dismissal leaves the menu that replaced it alone");
    dismissMenu(view, current);

    // The views going away take the menu with them, on each of the three paths: a restyle (a translation arriving,
    // which measures off the main thread), a line scrolled out of sight during playback, and the lines dropped.
    pressLine(view, meaningful);
    UIEditMenuConfiguration *held = sg_presented;
    CGRect heldRect = targetOf(view, held);
    ((void (*)(id, SEL))objc_msgSend)(view, NSSelectorFromString(@"restyle"));
    __block void (^runRest)(void);
    after(1.0, ^{
        check(!CGRectIsNull(heldRect) && !holding(view) && CGRectIsNull(targetOf(view, held)),
              @"a restyle removes the line views, and the menu with them");
        UIView *again = lineViewAt(view, 1);
        if (again) {
            pressLine(view, again);
            UIEditMenuConfiguration *dropped = sg_presented;
            CGRect before = targetOf(view, dropped);
            ((void (*)(id, SEL))objc_msgSend)(view, NSSelectorFromString(@"dropLines"));
            check(!CGRectIsNull(before) && !holding(view) && CGRectIsNull(targetOf(view, dropped)),
                  @"and so does the song's lines being dropped");
        } else {
            printf("SKIP the restyled view has no line 1 to hold\n");
        }
        after(1.2, runRest);   // the lines come back on the next frames
    });
    // A line scrolled far off the page is let go of, and its menu with it. The page reads the offset off its
    // scroll's presentation layer, which follows a content offset on the next commit.
    runRest = ^{
        UIView *far = lineViewAt(view, 4);
        if (!far) {
            printf("SKIP there is no distant line view to scroll out of sight\n");
            runActionChecks(view, lines);
            return;
        }
        pressLine(view, far);
        UIEditMenuConfiguration *scrolled = sg_presented;
        CGRect before = targetOf(view, scrolled);
        UIScrollView *scroll = [view valueForKey:@"scroll"];
        [(id<UIScrollViewDelegate>)view scrollViewWillBeginDragging:scroll];
        scroll.contentSize = CGSizeMake(scroll.bounds.size.width, scroll.bounds.size.height * 10);   // five lines are short of a screen
        scroll.contentOffset = CGPointMake(0, scroll.bounds.size.height * 5);
        after(0.2, ^{
            [(id<UIScrollViewDelegate>)view scrollViewDidScroll:scroll];
            check(!CGRectIsNull(before) && !lineViewAt(view, 4) && !holding(view) && CGRectIsNull(targetOf(view, scrolled)),
                  [NSString stringWithFormat:@"a line let go of out of sight lets the menu go too (held %@, line 4 %@, anchor %@)",
                   rectText(before), lineViewAt(view, 4) ? @"still there" : @"gone", rectText(targetOf(view, scrolled))]);
            scroll.contentOffset = CGPointZero;
            scroll.contentSize = scroll.bounds.size;
            [view setValue:@NO forKey:@"browsing"];
            after(0.3, ^{ runActionChecks(view, lines); });
        });
    };
}

// The rest, which needs no press at all.
static void runActionChecks(SGRKaraokeView *view, NSArray<SGKaraokeLine *> *lines) {
    UIView *plain = lineViewAt(view, 0), *meaningful = lineViewAt(view, 1);
    if (!plain || !meaningful) {
        check(NO, @"the lines have views again after the restyle and the drop");
        printf("%d failed\n", failures);
        fflush(stdout);
        HARNESS_FAIL(@"%d failed", failures);
    }
    // The meanings come back with the views, as askMeanings: marks them.
    SGLyricsMeaning *meaning = [SGLyricsMeaning new];
    meaning.fragment = SGKaraokeLineText(lines[1]);
    meaning.body = @"What the line means, as the harness has it.";
    meaning.author = SGLyricsMeaningByArtist;
    meaning.url = @"https://genius.com/";
    giveMeanings(view, @{@1: @[meaning]});
    for (NSNumber *index in @[@2, @3]) {
        UIView *silent = lineViewAt(view, index.integerValue);
        if (!silent) continue;
        pressLine(view, silent);
        check(menuFor(view, sg_presented).children.count == 0,
              [NSString stringWithFormat:@"a line with nothing to say gets no menu (line %@: \"%@\")", index,
               SGKaraokeLineText(lines[index.integerValue])]);
    }
    UIView *box = [view valueForKey:@"extrasBox"];
    if (box && !box.hidden && box.superview) {
        UIView *line = lineViewAt(view, 0) ?: lineViewAt(view, 1);
        pressLine(view, line);   // a menu on a line first, so the press behind the button has one to take away
        UIEditMenuConfiguration *taken = sg_presented;
        hold(view, middleOf(box), UIGestureRecognizerStateBegan);
        check(menuFor(view, taken).children.count == 0 && CGRectIsNull(targetOf(view, taken)),
              @"a press on the lyrics' own button gets no menu of its own, and takes the last one away");
    } else {
        printf("SKIP the lyrics' own button is not in this render\n");
    }

    NSArray<NSString *> *actions = [[meaningful accessibilityCustomActions] valueForKey:@"name"];
    check([actions isEqualToArray:@[@"Meaning", @"Copy line", @"Share line", @"Share as card", @"Edit line"]],
          [NSString stringWithFormat:@"VoiceOver's actions on a line with a meaning (%@)", [actions componentsJoinedByString:@", "]]);
    actions = [[plain accessibilityCustomActions] valueForKey:@"name"];
    check([actions isEqualToArray:@[@"Copy line", @"Share line", @"Share as card", @"Edit line"]],
          [NSString stringWithFormat:@"and four on one without (%@)", [actions componentsJoinedByString:@", "]]);
    UIPasteboard.generalPasteboard.string = @"before";
    UIAccessibilityCustomAction *copy = plain.accessibilityCustomActions.firstObject;
    BOOL ran = copy.actionHandler && copy.actionHandler(copy);
    check(ran && [UIPasteboard.generalPasteboard.string isEqualToString:SGKaraokeLineText(lines[0])],
          [NSString stringWithFormat:@"Copy line copies it too (\"%@\")", UIPasteboard.generalPasteboard.string]);

    // What Share says, the three cases, off the real thing's own function.
    NSString *said = SGRLyricsShareText(@"a line", @"Title", @"Artist", @"spotify:track:abc123", YES);
    check([said isEqualToString:@"a line\n\u2014 Title \u00B7 Artist\nhttps://open.spotify.com/track/abc123"],
          [NSString stringWithFormat:@"Share says the line, then the song, then its link (%@)",
           [said stringByReplacingOccurrencesOfString:@"\n" withString:@" \u23CE "]]);
    said = SGRLyricsShareText(@"a line", @"Title", @"Artist", @"spotify:local:a:b:Title:200", YES);
    check([said isEqualToString:@"a line\n\u2014 Title \u00B7 Artist"], @"a local file's line shares no link");
    said = SGRLyricsShareText(@"a line", @"Title", @"Artist", @"spotify:track:abc123", NO);
    check([said isEqualToString:@"a line\n\u2014 Title \u00B7 Artist"], @"lyrics that are not the playing song's share no link");

    runEditChecks(view, lines);
}

// The line the page seeks to for a tap, called as the view's own tap calls it, last, since the glide it starts moves
// every line. A finger's tap is the phone's.
static void seekCheck(SGRKaraokeView *view) {
    UIView *target = lineViewAt(view, 4) ?: lineViewAt(view, 0);
    if (target) {
        ((void (*)(id, SEL, id))objc_msgSend)(view, NSSelectorFromString(@"seekToLine:"), [target valueForKey:@"line"]);
        check([[view valueForKey:@"seekTo"] integerValue] > 0, @"the line a tap names still seeks to it");
    }
}

static void finish(void) {
    [NSUserDefaults.standardUserDefaults synchronize];
    printf("%d failed\n", failures);
    fflush(stdout);
    if (failures) HARNESS_FAIL(@"%d failed", failures);
    exit(0);
}

static UIViewController *presentedController(void) {
    return UIApplication.sharedApplication.delegate.window.rootViewController.presentedViewController;
}

// The editor the held line's Edit put up, as UIKit has it presented over the page.
static UIAlertController *editor(void) {
    UIViewController *shown = presentedController();
    return [shown isKindOfClass:UIAlertController.class] ? (UIAlertController *)shown : nil;
}

static NSArray<NSString *> *buttonsOf(UIAlertController *alert) {
    return [alert.actions valueForKey:@"title"] ?: @[];
}

static UIAlertAction *buttonOf(UIAlertController *alert, NSString *title) {
    for (UIAlertAction *action in alert.actions) if ([action.title isEqualToString:title]) return action;
    return nil;
}

// Typing into the editor's field, each change reported as a keyboard's is.
static void typeInto(UIAlertController *alert, NSString *text) {
    UITextField *field = alert.textFields.firstObject;
    field.text = text;
    [field sendActionsForControlEvents:UIControlEventEditingChanged];
}

// A button of the editor tapped: its handler, then the alert going, as UIKit does both for a finger's tap.
static void tapButton(UIAlertController *alert, NSString *title) {
    UIAlertAction *button = buttonOf(alert, title);
    void (^handler)(UIAlertAction *) = button ? [button valueForKey:@"handler"] : nil;
    if (handler) handler(button);
    [alert.presentingViewController dismissViewControllerAnimated:NO completion:nil];
}

// The words a line's view shows, nil without a view.
static NSString *shownText(SGRKaraokeView *view, NSInteger index) {
    UIView *line = lineViewAt(view, index);
    return line ? SGKaraokeLineText([line valueForKey:@"line"]) : nil;
}

// An item from the menu a press on line `index` opens.
static void tapMenuItem(SGRKaraokeView *view, NSInteger index, NSString *title) {
    UIView *line = lineViewAt(view, index);
    if (!line) return;
    pressLine(view, line);
    UIEditMenuConfiguration *configuration = sg_presented;
    for (UIMenuElement *item in menuFor(view, configuration).children)
        if ([item.title isEqualToString:title]) tapAction(item);
    dismissMenu(view, configuration);
}

// Edit, from the menu a press on line `index` opens.
static void editFromMenu(SGRKaraokeView *view, NSInteger index) {
    tapMenuItem(view, index, @"Edit");
}

static NSDictionary *storedCorrections(void) {
    return [NSUserDefaults.standardUserDefaults dictionaryForKey:SGRKeyLyricsLineCorrections];
}

// The player moving to `track`, as the page finds it on its next frame. The stand-in keeper hands every track the
// same lyrics.
static void play(SGRKaraokeView *view, NSString *track) {
    SGHarnessPlayingTrack = track;
    ((void (*)(id, SEL))objc_msgSend)(view, NSSelectorFromString(@"tick"));
}

static BOOL sameWordsAndTimes(SGKaraokeLine *a, SGKaraokeLine *b) {
    if (!a || !b || a.start != b.start || a.end != b.end || a.words.count != b.words.count) return NO;
    for (NSUInteger i = 0; i < a.words.count; i++) {
        if (a.words[i].start != b.words[i].start || a.words[i].end != b.words[i].end ||
            ![a.words[i].text isEqualToString:b.words[i].text]) return NO;
    }
    return YES;
}

static NSString *const kRelaunchText = @"a plain line, kept";

// A line corrected by hand: the editor from the menu and from VoiceOver, Cancel, Save, a page opened again, another
// song with the same lyrics, an editor left open across a change of song, and Restore Original. Alerts are given a
// moment to finish presenting before a button is tapped, and the page a moment to measure its lines again.
static void runEditChecks(SGRKaraokeView *view, NSArray<SGKaraokeLine *> *lines) {
    NSString *track = SGHarnessPlayingTrack, *original = SGKaraokeLineText(lines[0]);
    editFromMenu(view, 0);
    UIAlertController *cancelling = editor();
    check(cancelling && [cancelling.textFields.firstObject.text isEqualToString:original]
          && [buttonsOf(cancelling) isEqualToArray:@[@"Cancel", @"Save"]],
          [NSString stringWithFormat:@"Edit opens an editor on the line's words, with Cancel and Save (\"%@\"; %@)",
           cancelling.textFields.firstObject.text, [buttonsOf(cancelling) componentsJoinedByString:@", "]]);
    after(0.6, ^{
        typeInto(cancelling, @"typed and then cancelled");
        tapButton(cancelling, @"Cancel");
        after(1.2, ^{
            check(!storedCorrections() && [shownText(view, 0) isEqualToString:original],
                  [NSString stringWithFormat:@"Cancel keeps nothing, and the line shows its own words (\"%@\")", shownText(view, 0)]);
            UIAccessibilityCustomAction *edit = lineViewAt(view, 0).accessibilityCustomActions.lastObject;
            BOOL opened = [edit.name isEqualToString:@"Edit line"] && edit.actionHandler && edit.actionHandler(edit);
            UIAlertController *saving = editor();
            check(opened && [saving.textFields.firstObject.text isEqualToString:original],
                  @"VoiceOver's Edit line opens the same editor on the line");
            after(0.6, ^{
                UIAlertAction *save = buttonOf(saving, @"Save");
                typeInto(saving, @"  \u266A ");
                BOOL refused = !save.enabled;
                typeInto(saving, @"a plain line, fixed");
                check(save && refused && save.enabled, @"Save waits for words: a break's mark alone is no correction");
                tapButton(saving, @"Save");
                after(1.2, ^{ runSavedChecks(view, lines, track, original); });
            });
        });
    });
}

static void checkMeaningDump(NSString *label, NSString *expectedQuote, BOOL shouldRedact, dispatch_block_t open, dispatch_block_t next) {
    open();
    after(0.6, ^{
        UIViewController *sheet = presentedController();
        BOOL isSheet = sheet && [NSStringFromClass(sheet.class) isEqualToString:@"SGRMeaningSheet"];
        UILabel *quote = isSheet ? [sheet valueForKey:@"quote"] : nil;
        NSString *dump = SGScreenTree();
        if (shouldRedact) {
            check(isSheet && [quote.text isEqualToString:expectedQuote] && SGViewRedactsDiagnosticText(quote)
                  && [dump containsString:@"[redacted]"] && [dump containsString:@"Genius"]
                  && ![dump containsString:@"a plain line, fixed"] && ![dump containsString:@"fixed"], label);
        } else {
            check(isSheet && [quote.text isEqualToString:expectedQuote] && !SGViewRedactsDiagnosticText(quote)
                  && [dump containsString:@"the line with a meaning"], label);
        }
        [sheet.presentingViewController dismissViewControllerAnimated:NO completion:nil];
        after(0.6, next);
    });
}

// Pre-share surfaces that display corrected words (Meaning sheet and Share as Card picker) must redact corrected
// text in diagnostic screen dumps while keeping live UI, uncorrected lines, and user-initiated sharing intact.
static void runPreShareDumpChecks(SGRKaraokeView *view, NSArray<SGKaraokeLine *> *lines, NSString *track,
                                  NSString *original, dispatch_block_t done) {
    SGLyricsMeaning *editedMeaning = [SGLyricsMeaning new];
    editedMeaning.fragment = original;
    editedMeaning.body = @"Explanation for the corrected line.";
    editedMeaning.author = SGLyricsMeaningByArtist;
    editedMeaning.url = @"https://genius.com/";
    SGLyricsMeaning *plainMeaning = [SGLyricsMeaning new];
    plainMeaning.fragment = SGKaraokeLineText(lines[1]);
    plainMeaning.body = @"What the line means, as the harness has it.";
    plainMeaning.author = SGLyricsMeaningByArtist;
    plainMeaning.url = @"https://genius.com/";
    giveMeanings(view, @{@0: @[editedMeaning], @1: @[plainMeaning]});

    UIView *edited = lineViewAt(view, 0);
    NSString *correctedQuote = @"\u201Ca plain line, fixed\u201D";
    NSString *plainQuote = @"\u201Cthe line with a meaning\u201D";

    dispatch_block_t checkCardPicker = ^{
        __block BOOL pickerFired = NO;
        SGHarnessLyricCardPresented = ^(NSArray<SGRLyricCardLine *> *cards, NSUInteger picked) {
            if (pickerFired) return;
            pickerFired = YES;
            check(picked == 1 && cards.count == 4 && [cards[0].text isEqualToString:@"a plain line, fixed"]
                  && cards[0].redactsDiagnosticText && !cards[1].redactsDiagnosticText
                  && !cards[2].redactsDiagnosticText && !cards[3].redactsDiagnosticText,
                  @"Share as Card marks corrected lines for diagnostic redaction even when opened from another line");
            SGRLyricCardPicker *picker = [[SGRLyricCardPicker alloc] initWithLines:cards picked:0 pronunciation:NO track:track];
            UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:picker];
            [UIApplication.sharedApplication.delegate.window.rootViewController presentViewController:nav animated:NO completion:nil];
            after(0.6, ^{
                SGHarnessLyricCardPresented = nil;
                [picker.tableView layoutIfNeeded];
                UITableViewCell *correctedCell = [picker.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
                UITableViewCell *plainCell = [picker.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:0]];
                UIListContentConfiguration *config = (UIListContentConfiguration *)correctedCell.contentConfiguration;
                NSString *pickerDump = SGScreenTree();
                check(correctedCell && plainCell && [config.text isEqualToString:@"a plain line, fixed"]
                      && SGViewRedactsDiagnosticText(correctedCell) && !SGViewRedactsDiagnosticText(plainCell)
                      && [pickerDump containsString:@"Lyric Card"] && [pickerDump containsString:@"[redacted]"]
                      && [pickerDump containsString:@"and one more line"]
                      && ![pickerDump containsString:@"a plain line, fixed"] && ![pickerDump containsString:@"fixed"],
                      @"Share as Card picker redacts corrected cells in screen dumps while keeping live text and uncorrected cells readable");
                sg_sharedCardLines = nil;
                ((void (*)(id, SEL))objc_msgSend)(picker, NSSelectorFromString(@"share"));
                check(sg_sharedCardLines.count == 1 && [sg_sharedCardLines.firstObject.text isEqualToString:@"a plain line, fixed"],
                      @"user-initiated Share from the lyric card picker still hands the corrected words to SGRShareLyricCard");
                if (nav.presentingViewController) [nav.presentingViewController dismissViewControllerAnimated:NO completion:nil];
                after(0.6, done);
            });
        };
        tapMenuItem(view, 1, @"Share as Card");
        after(3.0, ^{
            if (pickerFired) return;
            pickerFired = YES;
            SGHarnessLyricCardPresented = nil;
            check(NO, @"Share as Card opened the picker");
            done();
        });
    };

    checkMeaningDump(@"Meaning sheet on an uncorrected line keeps its quote readable in screen dumps",
                     plainQuote, NO, ^{ tapMenuItem(view, 1, @"Meaning"); }, ^{
        checkMeaningDump(@"Meaning sheet opened from the held-line menu redacts a corrected quote in screen dumps",
                         correctedQuote, YES, ^{ tapMenuItem(view, 0, @"Meaning"); }, ^{
            checkMeaningDump(@"Meaning sheet opened from VoiceOver redacts a corrected quote in screen dumps",
                             correctedQuote, YES, ^{
                UIAccessibilityCustomAction *meaning = edited.accessibilityCustomActions.firstObject;
                if ([meaning.name isEqualToString:@"Meaning"] && meaning.actionHandler) meaning.actionHandler(meaning);
            }, ^{
                checkMeaningDump(@"Meaning sheet opened from explainLine: redacts a corrected quote in screen dumps",
                                 correctedQuote, YES, ^{
                    ((void (*)(id, SEL, id))objc_msgSend)(view, NSSelectorFromString(@"explainLine:"), edited);
                }, checkCardPicker);
            });
        });
    });
}

static void runSavedChecks(SGRKaraokeView *view, NSArray<SGKaraokeLine *> *lines, NSString *track, NSString *original) {
    UIView *edited = lineViewAt(view, 0);
    SGKaraokeLine *shown = [edited valueForKey:@"line"];
    check([SGKaraokeLineText(shown) isEqualToString:@"a plain line, fixed"] && [edited.accessibilityLabel isEqualToString:@"a plain line, fixed"],
          [NSString stringWithFormat:@"Save shows the line in the corrected words, VoiceOver reading them too (\"%@\")", SGKaraokeLineText(shown)]);
    NSString *dumpWithEditedRow = SGScreenTree();
    check(SGViewRedactsDiagnosticText(edited) && !SGViewRedactsDiagnosticText(lineViewAt(view, 4))
          && [dumpWithEditedRow containsString:@"[redacted]"] && [dumpWithEditedRow containsString:@"and one more line"]
          && ![dumpWithEditedRow containsString:@"a plain line, fixed"] && ![dumpWithEditedRow containsString:@"fixed"]
          && ![dumpWithEditedRow containsString:SGRKeyLyricsLineCorrections] && ![dumpWithEditedRow containsString:track],
          @"screen dump redacts a corrected row's labels/a11y and private preference while keeping uncorrected rows readable");
    BOOL within = shown.words.count > 0;
    for (SGKaraokeWord *word in shown.words) within = within && word.start >= shown.start && word.end <= shown.end;
    check(shown.start == lines[0].start && shown.end == lines[0].end && shown.timing == SGKaraokeTimingLine && within,
          [NSString stringWithFormat:@"the corrected line keeps its start and end, its words lit within them (%ld-%ld, was %ld-%ld)",
           (long)shown.start, (long)shown.end, (long)lines[0].start, (long)lines[0].end]);
    NSArray<SGKaraokeLine *> *kept = SGKaraokeLinesForTrack(track);
    check(kept == lines && [view valueForKey:@"lines"] == lines && [SGKaraokeLineText(lines[0]) isEqualToString:original],
          @"the lyrics kept, and the page's own, keep the source's words");
    check(sameWordsAndTimes([lineViewAt(view, 5) valueForKey:@"line"], lines[5]) && sameWordsAndTimes([lineViewAt(view, 4) valueForKey:@"line"], lines[4]),
          [NSString stringWithFormat:@"the same words sung again, and another line, keep their own words and times (\"%@\", \"%@\")",
           shownText(view, 5), shownText(view, 4)]);
    UIPasteboard.generalPasteboard.string = @"before";
    UIAccessibilityCustomAction *copy = edited.accessibilityCustomActions.firstObject;
    BOOL copied = copy.actionHandler && copy.actionHandler(copy);
    check(copied && [UIPasteboard.generalPasteboard.string isEqualToString:@"a plain line, fixed"],
          [NSString stringWithFormat:@"Copy line copies the words the line shows (\"%@\")", UIPasteboard.generalPasteboard.string]);

    runPreShareDumpChecks(view, lines, track, original, ^{
        // A page opened again, in a host of its own, as the player's page and the full screen lyrics each are.
        UIView *host = [[UIView alloc] initWithFrame:view.superview.bounds];
        [view.superview addSubview:host];
        SGRKaraokeView *again = [[SGRKaraokeView alloc] initWithFrame:host.bounds];
        [host addSubview:again];
        after(3, ^{
            check([shownText(again, 0) isEqualToString:@"a plain line, fixed"],
                  [NSString stringWithFormat:@"a page opened again shows the correction (\"%@\")", shownText(again, 0)]);
            [host removeFromSuperview];

            // An editor left open while the player moves to another song with the same lyrics saves its own song's line.
            editFromMenu(view, 0);
            UIAlertController *stale = editor();
            after(0.6, ^{
                typeInto(stale, @"secret editor draft");
                NSString *dumpWithEditor = SGScreenTree();
                check(stale && SGViewRedactsDiagnosticText(stale.textFields.firstObject)
                      && [dumpWithEditor containsString:@"Edit Line"] && [dumpWithEditor containsString:@"[redacted]"]
                      && ![dumpWithEditor containsString:@"secret editor draft"] && ![dumpWithEditor containsString:@"a plain line, fixed"],
                      @"screen dump redacts the Edit alert's text field while preserving non-sensitive alert diagnostics");
                play(view, @"spotify:track:another");
                typeInto(stale, @"kept for its own song");
                tapButton(stale, @"Save");
                after(1.5, ^{
                    check(stale && [shownText(view, 0) isEqualToString:original],
                          [NSString stringWithFormat:@"another song with the same lyrics shows its own words, an editor left open across the change "
                           "included (\"%@\")", shownText(view, 0)]);
                    play(view, track);
                    after(1.5, ^{
                        check([shownText(view, 0) isEqualToString:@"kept for its own song"],
                              [NSString stringWithFormat:@"and that editor's save went to its own song's line (\"%@\")", shownText(view, 0)]);
                        editFromMenu(view, 0);
                        UIAlertController *restoring = editor();
                        check([restoring.textFields.firstObject.text isEqualToString:@"kept for its own song"]
                              && [buttonsOf(restoring) isEqualToArray:@[@"Cancel", @"Save", @"Restore Original"]],
                              [NSString stringWithFormat:@"a corrected line's editor opens on the correction and offers Restore Original (%@)",
                               [buttonsOf(restoring) componentsJoinedByString:@", "]]);
                        after(0.6, ^{
                            tapButton(restoring, @"Restore Original");
                            after(1.2, ^{
                                NSString *dumpAfterRestore = SGScreenTree();
                                check([shownText(view, 0) isEqualToString:original] && !storedCorrections()
                                      && !SGViewRedactsDiagnosticText(lineViewAt(view, 0))
                                      && [dumpAfterRestore containsString:original],
                                      [NSString stringWithFormat:@"Restore Original shows the line's own words, keeps nothing, and clears redaction (\"%@\")", shownText(view, 0)]);
                                runRefreshBindingChecks(view, lines, track);
                            });
                        });
                    });
                });
            });
        });
    });
}

// Replacing a sheet with the same line count and timing class while changing both lyrics and a translation must not
// leave old rows bound to the new sheet's indices; a translation-only refresh still restyles in place and edits cleanly.
static void runRefreshBindingChecks(SGRKaraokeView *view, NSArray<SGKaraokeLine *> *originalLines, NSString *track) {
    UIView *oldRow = lineViewAt(view, 0);
    UIAccessibilityCustomAction *staleEdit = oldRow.accessibilityCustomActions.lastObject;
    NSMutableArray<SGKaraokeLine *> *replaced = [NSMutableArray arrayWithCapacity:originalLines.count];
    SGKaraokeLine *changedLine = sungLine(1000, @"a completely different line");
    changedLine.translation = @"first translation";
    [replaced addObject:changedLine];
    for (NSUInteger i = 1; i < originalLines.count; i++) [replaced addObject:[originalLines[i] copy]];
    SGKaraokeKeepLines(track, replaced);
    ((void (*)(id, SEL))objc_msgSend)(view, NSSelectorFromString(@"tick"));
    BOOL droppedImmediately = oldRow && lineViewAt(view, 0) != oldRow && !oldRow.superview;
    BOOL staleRejected = !(staleEdit.actionHandler && staleEdit.actionHandler(staleEdit)) && !editor();
    check(droppedImmediately && staleRejected && !storedCorrections(),
          @"a replacement sheet with changed lyrics and a translation drops old rows immediately so Edit cannot misbind");
    after(1.5, ^{
        check([shownText(view, 0) isEqualToString:@"a completely different line"],
              [NSString stringWithFormat:@"the replacement sheet renders its own words (\"%@\")", shownText(view, 0)]);
        NSMutableArray<SGKaraokeLine *> *retranslated = [NSMutableArray arrayWithCapacity:replaced.count];
        for (NSUInteger i = 0; i < replaced.count; i++) {
            SGKaraokeLine *copy = [replaced[i] copy];
            if (i == 0) copy.translation = @"second translation";
            [retranslated addObject:copy];
        }
        UIView *beforeRetranslate = lineViewAt(view, 0);
        SGKaraokeKeepLines(track, retranslated);
        ((void (*)(id, SEL))objc_msgSend)(view, NSSelectorFromString(@"tick"));
        BOOL keptInPlace = beforeRetranslate && lineViewAt(view, 0) == beforeRetranslate;
        editFromMenu(view, 0);
        UIAlertController *duringRestyle = editor();
        check(keptInPlace && duringRestyle && [duringRestyle.textFields.firstObject.text isEqualToString:@"a completely different line"],
              @"a translation-only refresh restyles in place and Edit stays bound to that line");
        after(0.6, ^{
            typeInto(duringRestyle, @"retranslated line, fixed");
            tapButton(duringRestyle, @"Save");
            after(1.2, ^{
                NSDictionary *saved = storedCorrections()[track];
                check([shownText(view, 0) isEqualToString:@"retranslated line, fixed"]
                      && saved.count == 1 && [saved[@"1000|a completely different line|0"] isEqualToString:@"retranslated line, fixed"],
                      @"saving during a translation-only refresh corrects only the displayed source line");
                [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyLyricsLineCorrections];
                SGKaraokeKeepLines(track, originalLines);
                ((void (*)(id, SEL))objc_msgSend)(view, NSSelectorFromString(@"tick"));
                after(1.5, ^{
                    // One left for the relaunch (-relaunch 1) to find.
                    editFromMenu(view, 0);
                    UIAlertController *leaving = editor();
                    after(0.6, ^{
                        typeInto(leaving, kRelaunchText);
                        tapButton(leaving, @"Save");
                        printf("launch again with -relaunch 1 to see the correction kept\n");
                        seekCheck(view);
                        finish();
                    });
                });
            });
        });
    });
}

// After -check 1, in a new process: the correction it left is shown, and Restore Original takes it away.
static void runRelaunchChecks(SGRKaraokeView *view) {
    NSArray<SGKaraokeLine *> *lines = [view valueForKey:@"lines"];
    check([shownText(view, 0) isEqualToString:kRelaunchText],
          [NSString stringWithFormat:@"a correction saved before a relaunch is shown after it (\"%@\")", shownText(view, 0)]);
    editFromMenu(view, 0);
    UIAlertController *restoring = editor();
    after(0.6, ^{
        tapButton(restoring, @"Restore Original");
        after(1.2, ^{
            check(lines.count && [shownText(view, 0) isEqualToString:SGKaraokeLineText(lines[0])] && !storedCorrections(),
                  [NSString stringWithFormat:@"and Restore Original takes it away (\"%@\")", shownText(view, 0)]);
            finish();
        });
    });
}

@interface SGHarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation SGHarnessDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    NSUserDefaults *args = NSUserDefaults.standardUserDefaults;
    // A check starts with no line corrected; a relaunch looks for the one the check left.
    if ([args boolForKey:@"check"]) [args removeObjectForKey:SGRKeyLyricsLineCorrections];
    SGHarnessPlayingTrack = @"spotify:track:abc123";
    [args setObject:@"Title" forKey:@"title"];
    [args setObject:@"Artist" forKey:@"artist"];

    SGKaraokeLine *empty = [SGKaraokeLine new];
    empty.words = @[];
    empty.start = 6000;
    empty.end = 6500;
    SGKaraokeLine *meaningful = sungLine(3000, @"the line with a meaning");
    SGKaraokeLine *mark = sungLine(9000, @"\u266A");
    NSArray<SGKaraokeLine *> *lines = @[sungLine(1000, @"a plain line"), meaningful, empty, mark, sungLine(12000, @"and one more line"),
                                        sungLine(15000, @"a plain line")];
    SGKaraokeKeepLines(SGHarnessPlayingTrack, lines);
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.blackColor;
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.window.rootViewController = root;
    [self.window makeKeyAndVisible];
    SGRKaraokeView *view = [[SGRKaraokeView alloc] initWithFrame:root.view.bounds];
    view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [root.view addSubview:view];
    // The edit menu interaction would present through UIKit, which this check has none of: it records what the page
    // asked it to present instead, so the delegate can be asked about that configuration by hand.
    method_setImplementation(class_getInstanceMethod(UIEditMenuInteraction.class, @selector(presentEditMenuWithConfiguration:)),
                             (IMP)recordPresented);

    if ([args boolForKey:@"check"]) after(3, ^{ runChecks(view); });   // the lines are measured off the main thread
    else if ([args boolForKey:@"relaunch"]) after(3, ^{ runRelaunchChecks(view); });
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(SGHarnessDelegate.class));
    }
}
