// The song's title and artist as the redesign shows them: without the extras Simplify song titles takes off, and
// in the user's language when Translate song titles has a translation in (Shared/Lyrics, Shared/LyricsTranslation),
// in the Music app's type: the title 20 pt semibold over the artist 20 pt regular in the secondary color, and 17 over
// 15 while the lyrics have the player (Spotify's were 24 bold over 16). Spotify's own two labels on the player
// (now-playing-title-label, now-playing-subtitle-label, PlayerLyrics.x's tree; in 9.1.90 each an Encore marquee view
// drawing through a UILabel inside it, which is the one taken) are given a subclass of their own class that draws the
// shown text, font and color whenever Spotify sets its own, plain or attributed, the way key-value observing subclasses
// an object: no other label in the app is touched, and each still reads as its class.
//
// The row as the Music app lays it out (issue #27). Spotify's track info (9.1.90 phone tree, .mixdog/review-shots/
// phone-v100/trees/player-off-full-tree.txt:1856; 9.2.0, design/spotify-920/device/920-track-more-tree.txt:491) is one
// arranged view of the row's UIStackView, beside the add button's and the X's slots, which PlayerMenu.m puts away by
// alpha with the ⋯ standing in the add button's: the arranged view is given the room up to the ⋯ by a custom spacing
// after it, so the title and the artist reach the ⋯ and the marquee scrolls or ends there. With Star add button on the
// add button's slot stays, drawing the star, the ⋯ stands in the row's end after it, and the title reaches the star. Under the title, a
// UIStackView of badges leads the artist's line; in it a UIView holds each explicit mark, Components.UI.ExplicitIcon
// (a square "19" in Korea, "E" elsewhere) and Components.UI.19andOverIcon (a circled "19"), which Spotify shows or
// hides by the holder's hidden flag. The holders are kept hidden (each given a subclass of its own class whose
// setHidden: records Spotify's wish), the artist starts under the title when no other badge is left, and one mark is
// drawn after the title, the Music app's: the symbol for Spotify's mark ("19.circle.fill", "e.square.fill") in the
// secondary color, a little more than the title's cap height, centered on it and half its size after it, where it
// stays when the title is too long for the row, the title then ending that much sooner. It carries the shown
// mark's accessibility even when the explicit style clears the drawing and releases its title space.
// A button of Spotify's arranged after the title (an episode's skip ad pill, the AI DJ's) stays beside it, the title
// ending Spotify's spacing and the mark's room short of it; the ⋯ standing in the row's end where the add button's slot
// is gone (an episode's row while the pill is up) has the row's arranged views end before it, by the row's trailing
// layout margin (issue #28).
// Beside the lyrics' thumbnail the arranged view is slid toward the trailing controls (PlayerLyrics.x), and the same
// spacing narrows it by the slide and a gap -- the row's trailing layout margin where nothing is arranged after it --
// so the title and the artist scroll or end, and the mark stands, short of them or of the row's end. The
// row is placed again whenever the title's container lays out (its class subclassed the same way), so the mark follows
// a width Spotify changes on its own, as when an episode's thumbnail comes in before the title.
#import <objc/runtime.h>
#import <objc/message.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRRefinements.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Fonts/Fonts.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"
#import "Shared/Player/PlayerState.h"
#import "Headers/SPTPlayer.h"
#import "Player.h"
#import "PlayerTheme.h"

static char kOriginalKey, kOriginalFontKey, kRoleKey, kWantsHiddenKey, kMarkKey, kSpacingKey, kMarginsKey, kTitleHoldKey, kAddKey;
// Spotify's add button, whose slot in the title row PlayerMenu.m gives the ⋯, or leaves to the star.
static NSString *const kAddButtonID = @"Components.UI.AddToButton";
// Spotify's own class's setText:, setFont:, setTextColor: and a mark holder's setHidden: for each subclass made, by
// the subclass and the selector. Found by the class the subclass was made of, never by the view's class at the time
// of the call: key-value observing can put a subclass of its own above this one, and the class above would then be
// this one, and the call would come back here forever.
static NSMutableDictionary<NSString *, NSValue *> *sg_setters;
static BOOL sg_simplify, sg_on, sg_placeQueued;
static __weak UILabel *sg_titleLabel;
static __weak UILabel *sg_artistLabel;
// The views of Spotify's that carry the two ids: the marquees, or the labels themselves.
static __weak UIView *sg_titleView;
static __weak UIView *sg_artistView;
static NSString *const kLabelPrefix = @"SGRShownTitle_", *const kHolderPrefix = @"SGRHeldMark_", *const kContainerPrefix = @"SGRTitleRow_";
static BOOL sg_placing;
static NSString *const kExplicitID = @"Components.UI.ExplicitIcon", *const kAgeID = @"Components.UI.19andOverIcon";
// The Music app's mark beside a 20 pt title (design/issue27/IMG_2566.png): a circle from the title's cap height to
// its baseline and a little over (47 px against 45), half its width after the title's last letter (23 px).
static const CGFloat kMarkSidePerCapHeight = 1.1, kMarkGapPerSide = 0.5;
static const CGFloat kSlidGap = 12;  // between the title slid beside the lyrics' thumbnail and the trailing controls
static const CGFloat kAuxSlotWidth = 44, kAuxGlyphSize = 20, kMinTitleWidth = 40;
static CGFloat sg_slide;             // how far the lyrics slide the title toward the trailing controls, 0 when they do not

typedef NS_ENUM(NSInteger, SGRTitleAuxKind) {
    SGRTitleAuxNone,
    SGRTitleAuxDJ,
    SGRTitleAuxVideo,
};

static BOOL viewVisibleToWindow(UIView *view);
static BOOL titleRowVisible(UIStackView *row, UIView *unit, UIView *titleView);
static __weak UIView *sg_titleUnit;
static __weak UIStackView *sg_auxRow;
static SGRTitleAuxKind sg_auxKind;
static BOOL sg_auxValid;
static BOOL sg_clearingAux;
static __weak UIControl *sg_videoSwitchControl;
static BOOL (^sg_videoTap)(void);
static void placeSoon(void);

// Icon-only video/audio switch button hosted in the single title-row auxiliary slot.
@interface SGRTitleAuxButton : UIButton
@property (nonatomic, copy) NSString *symbolName;
@property (nonatomic, copy) BOOL (^onTap)(void);
@property (nonatomic, copy) void (^onVisibilityLoss)(void);
@end
static SGRTitleAuxButton *sg_videoButton;
@implementation SGRTitleAuxButton
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.accessibilityIdentifier = SGRTitleVideoSwitchIdentifier;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    [self addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.6 : 1.0;
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window && !sg_clearingAux && !sg_placing && self == sg_videoButton) {
        UIControl *control = sg_videoSwitchControl;
        sg_videoSwitchControl = nil;
        sg_videoTap = nil;
        self.onTap = nil;
        if (control) {
            [NSNotificationCenter.defaultCenter postNotificationName:@"SGRTitleVideoSwitchDidLeaveWindow" object:control];
        }
        placeSoon();
    }
}
- (void)setHidden:(BOOL)hidden {
    BOOL was = self.hidden;
    [super setHidden:hidden];
    if (hidden && !was && !sg_clearingAux && self.onVisibilityLoss) self.onVisibilityLoss();
}
- (void)setAlpha:(CGFloat)alpha {
    CGFloat was = self.alpha;
    [super setAlpha:alpha];
    if (alpha <= 0.01 && was > 0.01 && !sg_clearingAux && self.onVisibilityLoss) self.onVisibilityLoss();
}
- (void)tapped {
    if (self != sg_videoButton || sg_auxKind != SGRTitleAuxVideo || !sg_auxValid
        || SGRPlayerPageOpen() || !viewVisibleToWindow(self)
        || !titleRowVisible(sg_auxRow, sg_titleUnit, sg_titleView)) {
        if (self.onVisibilityLoss) self.onVisibilityLoss();
        return;
    }
    if (self.onTap) self.onTap();
}
@end

// Narrow hit-test bridge strictly covering the reserved DJ auxiliary slot; takes no accessibility identity
// so VoiceOver sees the transformed real DJ control in DJMFooterUnitView exactly once at the drawn slot.
@interface SGRTitleDJBridge : UIView
@property (nonatomic, weak) UIView *djHolder;
@property (nonatomic) BOOL active;
@property (nonatomic, copy) void (^onWindowChange)(void);
@end
@implementation SGRTitleDJBridge
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.isAccessibilityElement = NO;
    self.accessibilityElementsHidden = YES;
    return self;
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window && self.active && !sg_clearingAux && self.onWindowChange) self.onWindowChange();
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (!self.active || !self.userInteractionEnabled || self.hidden || self.alpha <= 0.01 || SGRPlayerPageOpen()) return nil;
    if (!titleRowVisible(sg_auxRow, sg_titleUnit, sg_titleView) || !sg_titleLabel.text.length) return nil;
    if (![self pointInside:point withEvent:event]) return nil;
    UIView *target = self.djHolder;
    if (!target || !target.window || target.window != self.window || target.hidden || target.alpha <= 0.01) return nil;
    if (target.superview && (target.superview.hidden || target.superview.alpha <= 0.01)) return nil;
    CGPoint inTarget = [target convertPoint:point fromView:self];
    return [target hitTest:inTarget withEvent:event];
}
@end

static BOOL sg_titleIsDJ;
static CGRect sg_auxFrame = {{0, 0}, {0, 0}};
static SGRTitleDJBridge *sg_djBridge;
static __weak UIView *sg_djFooter, *sg_djHolder;
static void (^sg_djPlace)(void);
static BOOL sg_videoActive;
static void (^sg_floatingObserver)(void);
static BOOL sg_inDJBind, sg_inVideoSet, sg_inFloatingNotify;
static BOOL sg_pendingFloatingNotify, sg_pendingPageClosing, sg_floatingFollowUpScheduled;
static BOOL sg_lastDJActive, sg_lastVideoMounted, sg_lastPageOpen;
static BOOL sg_videoSlotReady, sg_lastVideoSlotReady;
static CGRect sg_lastDJWindowRect = {{0, 0}, {0, 0}};
static __weak UIStackView *sg_lastObservedRow;

static BOOL isAuxView(UIView *view) {
    return [view isKindOfClass:SGRTitleAuxButton.class] || [view isKindOfClass:SGRTitleDJBridge.class];
}

static BOOL isDJUnit(UIView *unit) {
    for (UIView *v = unit; v; v = v.superview) {
        UIResponder *next = v.nextResponder;
        if ([next isKindOfClass:UIViewController.class] &&
            [NSStringFromClass(next.class) hasSuffix:@"DJMInformationUnitViewController"]) return YES;
    }
    return NO;
}

static BOOL viewVisibleToWindow(UIView *view) {
    if (!view || !view.window || CGRectIsEmpty(view.bounds)) return NO;
    for (UIView *v = view; v; v = v.superview) {
        if (v.hidden || v.alpha <= 0.01) return NO;
        if ([v isKindOfClass:UIWindow.class]) break;
    }
    return YES;
}

static BOOL titleRowVisible(UIStackView *row, UIView *unit, UIView *titleView) {
    if (!row || !row.window || !titleView) return NO;
    if (row.bounds.size.width < 100 || row.bounds.size.height < 20) return NO;
    if (!viewVisibleToWindow(titleView) || !viewVisibleToWindow(row)) return NO;
    if (unit && !viewVisibleToWindow(unit)) return NO;
    return YES;
}

static void clearAuxViews(void) {
    sg_clearingAux = YES;
    sg_auxKind = SGRTitleAuxNone;
    sg_auxRow = nil;
    sg_auxFrame = CGRectNull;
    sg_auxValid = NO;
    if (sg_djBridge) {
        sg_djBridge.active = NO;
        sg_djBridge.djHolder = nil;
        [sg_djBridge removeFromSuperview];
    }
    if (sg_videoButton) {
        sg_videoButton.onTap = nil;
        sg_videoButton.onVisibilityLoss = nil;
        [sg_videoButton removeFromSuperview];
    }
    sg_clearingAux = NO;
}

// The one mark after the title.
@interface SGRTitleMark : UIImageView
@end
@implementation SGRTitleMark
@end

static void placeRow(void);

// The Music app's sizes: Title 3 in the player, Headline and Subheadline beside the lyrics' thumbnail (PlayerLyrics.x;
// capped at Extra Extra Extra Large), the
// two column player keeping the player's. Capped where the player's row still holds two lines of it. In the family the
// app draws in: the system font, which Fonts.x draws in the chosen one, unless Spotify's is drawn (Shared/Fonts,
// SGAppFontDrawn); then the family of `given`, the font Spotify set, at the Music app's size and weight.
static UIFont *shownFont(BOOL title, UIFont *given) {
    if (given && SGFlag(SGRKeyPlayerSpotifyTitleFont, NO)) return given;
    BOOL lyrics = SGRPlayerPageOpen() && !SGRPlayerTwoColumns();
    UIFontTextStyle style = lyrics ? (title ? UIFontTextStyleHeadline : UIFontTextStyleSubheadline) : UIFontTextStyleTitle3;
    UIFontWeight weight = title ? UIFontWeightSemibold : UIFontWeightRegular;
    UIFont *system = SGCategoryCappedFont(style, weight, UIContentSizeCategoryExtraExtraExtraLarge);
    NSString *family = given.familyName;
    if (SGAppFontDrawn() != SGAppFontSpotify || !family.length) return system;
    UIFontDescriptor *descriptor = [UIFontDescriptor fontDescriptorWithFontAttributes:@{
        UIFontDescriptorFamilyAttribute: family,
        UIFontDescriptorTraitsAttribute: @{UIFontWeightTrait: @(weight)},
    }];
    return [UIFont fontWithDescriptor:descriptor size:system.pointSize];
}

static IMP spotifys(UIView *view, SEL selector);
static BOOL isTitle(UILabel *label);

static UIFont *originalFont(UILabel *label) {
    return objc_getAssociatedObject(label, &kOriginalFontKey) ?: label.font;
}

static void applyShownFont(UILabel *label) {
    UIFont *font = shownFont(isTitle(label), originalFont(label));
    if ([label.font isEqual:font]) return;
    SEL setter = @selector(setFont:);
    ((void (*)(id, SEL, UIFont *))spotifys(label, setter))(label, setter, font);
}

static NSString *setterKey(Class class, SEL selector) {
    return [NSString stringWithFormat:@"%@ %@", NSStringFromClass(class), NSStringFromSelector(selector)];
}

// Spotify's implementation of `_cmd` for this view, from the nearest subclass of ours up its classes.
static IMP spotifys(UIView *view, SEL selector) {
    for (Class class = object_getClass(view); class; class = class_getSuperclass(class)) {
        NSValue *setter = sg_setters[setterKey(class, selector)];
        // The theme can install UILabel hooks after this subclass cached the original setters.
        if (setter && SGRThemeEnabled() && (selector == @selector(setTextColor:) || selector == @selector(setAttributedText:)))
            return class_getMethodImplementation(class_getSuperclass(class), selector);
        if (setter) return (IMP)setter.pointerValue;
    }
    return class_getMethodImplementation(UILabel.class, selector);
}

static BOOL isTitle(UILabel *label) {
    return [objc_getAssociatedObject(label, &kRoleKey) boolValue];
}

NSString *SGRShownTitle(NSString *trackID, NSString *title, NSString *artist, NSString **shownArtist) {
    NSString *translatedArtist = nil;
    NSString *translated = trackID ? SGLyricsTranslatedTitle(trackID, title, artist, &translatedArtist) : nil;
    NSString *shown = translated.length ? translated : title;
    if (sg_simplify && shown.length) shown = SGLyricsSimplifiedTitle(shown);
    if (shownArtist) *shownArtist = translatedArtist.length ? translatedArtist : artist;
    return shown;
}

static NSString *idOf(SPTPlayerTrack *track) {
    id uri = track.URI;
    NSString *text = [uri isKindOfClass:NSURL.class] ? ((NSURL *)uri).absoluteString : [uri description];
    return [text hasPrefix:@"spotify:track:"] ? [text substringFromIndex:@"spotify:track:".length] : nil;
}

// What the label draws for the text Spotify gave it; nil to draw Spotify's. Only the playing track's own title
// and artist are changed: an ad, a podcast or the DJ's words are left as they are.
static NSString *shownFor(BOOL title, NSString *text) {
    SPTPlayerTrack *track = SGPlayerState().track;
    if (!text.length || !track) return nil;
    if (![text isEqualToString:title ? track.trackTitle : track.artistName]) return nil;
    NSString *artist = nil;
    NSString *shown = SGRShownTitle(idOf(track), track.trackTitle, track.artistName, &artist);
    NSString *out = title ? shown : artist;
    return out.length && ![out isEqualToString:text] ? out : nil;
}

// The row is placed again once the run loop turns: the mark follows a title changed or a mark shown or hidden.
static void placeSoon(void) {
    if (sg_placeQueued) return;
    sg_placeQueued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        sg_placeQueued = NO;
        placeRow();
    });
}

static void setShownText(UILabel *self, SEL _cmd, NSString *text) {
    NSString *shown = sg_on ? shownFor(isTitle(self), text) : nil;
    objc_setAssociatedObject(self, &kOriginalKey, text, OBJC_ASSOCIATION_COPY_NONATOMIC);
    ((void (*)(id, SEL, NSString *))spotifys(self, _cmd))(self, _cmd, shown ?: text);
    if (isTitle(self)) placeSoon();
}

// Spotify's attributes carry its font and color, so ours go over them once the text is in.
static void setShownAttributedText(UILabel *self, SEL _cmd, NSAttributedString *text) {
    BOOL title = isTitle(self);
    NSString *shown = sg_on ? shownFor(title, text.string) : nil;
    objc_setAssociatedObject(self, &kOriginalKey, text.string, OBJC_ASSOCIATION_COPY_NONATOMIC);
    NSDictionary *attributes = text.length ? [text attributesAtIndex:0 effectiveRange:NULL] : @{};
    NSAttributedString *drawn = shown ? [[NSAttributedString alloc] initWithString:shown attributes:attributes] : text;
    ((void (*)(id, SEL, NSAttributedString *))spotifys(self, _cmd))(self, _cmd, drawn);
    UIFont *given = [attributes[NSFontAttributeName] isKindOfClass:UIFont.class] ? attributes[NSFontAttributeName] : self.font;
    if (given) objc_setAssociatedObject(self, &kOriginalFontKey, given, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    applyShownFont(self);
    SEL color = @selector(setTextColor:);
    if (!title) ((void (*)(id, SEL, UIColor *))spotifys(self, color))(self, color, SGRSecondary());
    if (title) placeSoon();
}

static void setShownFont(UILabel *self, SEL _cmd, UIFont *font) {
    if (font) objc_setAssociatedObject(self, &kOriginalFontKey, font, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    ((void (*)(id, SEL, UIFont *))spotifys(self, _cmd))(self, _cmd, shownFont(isTitle(self), font));
}

// The artist in the Music app's ink: white ADDED to what is behind it (plusL), 0.44 of it, so it brightens and darkens
// with the cover behind it (measured on its player: 112 of 255 above the backdrop over a light, a mid and a dark
// cover, saturating at white on a light one); under Increase Contrast the secondary color as it was. Over a light
// backdrop, where that adds next to nothing, the alpha rises to kArtistInkLight (SGRBackdropInk.h), and it is drawn
// plain where plusL cannot see the backdrop. The title as Spotify paints it.
// Compared with the Music app's player at 3x over a dark blue and a pink animated cover, 0.44 drew the artist 70 to 90
// of 255 above its backdrop where the Music app's stands 125 to 160 above it (near white with the backdrop's tint), so
// it was lifted to 0.62. Those were drawn plain: the ink was decided while the opening player's container was masked
// and kept. Added to the backdrop it is the Music app's 0.46 (115 of 255 above it, as measured).
static const CGFloat kArtistInk = 0.48, kArtistInkLight = 0.9;
static void setShownColor(UILabel *self, SEL _cmd, UIColor *color) {
    BOOL title = isTitle(self), contrast = UIAccessibilityDarkerSystemColorsEnabled(), plusL = YES;
    UIColor *ink = title ? color : (contrast ? SGRSecondary() : SGRInkFor(self, kArtistInk, kArtistInkLight, &plusL));
    ((void (*)(id, SEL, UIColor *))spotifys(self, _cmd))(self, _cmd, ink);
    if (!title) {
        NSString *filter = contrast || !plusL ? nil : @"plusL";
        if (![self.layer.compositingFilter isEqual:filter]) self.layer.compositingFilter = filter;
    }
}

// Whether Spotify asked for the mark holder to be hidden; its own flag until it is held.
static BOOL wantsHidden(UIView *holder) {
    NSNumber *wish = objc_getAssociatedObject(holder, &kWantsHiddenKey);
    return wish ? wish.boolValue : holder.hidden;
}

static void releaseMarkHolder(UIView *holder) {
    NSNumber *wish = objc_getAssociatedObject(holder, &kWantsHiddenKey);
    if (!wish) return;
    objc_setAssociatedObject(holder, &kWantsHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (holder.hidden != wish.boolValue) holder.hidden = wish.boolValue;
}

// A held mark's holder stays hidden whatever Spotify asks, and the one mark after the title follows the wish.
static void setHeldHidden(UIView *self, SEL _cmd, BOOL hidden) {
    if (!objc_getAssociatedObject(self, &kWantsHiddenKey)) {
        ((void (*)(id, SEL, BOOL))spotifys(self, _cmd))(self, _cmd, hidden);
        return;
    }
    BOOL changed = wantsHidden(self) != hidden;
    objc_setAssociatedObject(self, &kWantsHiddenKey, @(hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    ((void (*)(id, SEL, BOOL))spotifys(self, _cmd))(self, _cmd, YES);
    if (changed) placeSoon();
}

// The title's container laid out again, its width changed by Spotify (an episode's own thumbnail coming into the row)
// or the lyrics' slide: the row is placed again in the same pass, before it is drawn.
static void layoutTitleContainer(UIView *self, SEL _cmd) {
    ((void (*)(id, SEL))spotifys(self, _cmd))(self, _cmd);
    placeRow();
}

typedef struct { SEL selector; IMP ours; } SGROverride;

// `original` subclassed under `prefix` with `overrides` in place of its own methods, made once per class Spotify uses.
static Class subclassOf(Class original, NSString *prefix, const SGROverride *overrides, size_t count) {
    // KVO owns this isa until its last observer is removed.
    if ([NSStringFromClass(original) hasPrefix:@"NSKVONotifying_"]) return Nil;
    NSString *name = [prefix stringByAppendingString:NSStringFromClass(original)];
    Class made = NSClassFromString(name);
    if (made) return made;
    made = objc_allocateClassPair(original, name.UTF8String, 0);
    if (!made) return nil;
    if (!sg_setters) sg_setters = [NSMutableDictionary dictionary];
    for (size_t i = 0; i < count; i++) {
        Method method = class_getInstanceMethod(original, overrides[i].selector);
        sg_setters[setterKey(made, overrides[i].selector)] = [NSValue valueWithPointer:(void *)method_getImplementation(method)];
        class_addMethod(made, overrides[i].selector, overrides[i].ours, method_getTypeEncoding(method));
    }
    // The view still answers with Spotify's class, as one key-value observing has subclassed does.
    Class (^asked)(id) = ^Class(id me) { return original; };
    class_addMethod(made, @selector(class), imp_implementationWithBlock(asked), "#@:");
    objc_registerClassPair(made);
    return made;
}

// Whether `view` already runs as one of the subclasses made under `prefix`.
static BOOL madeUnder(UIView *view, NSString *prefix) {
    for (Class class = object_getClass(view); class; class = class_getSuperclass(class)) {
        if ([NSStringFromClass(class) hasPrefix:prefix]) return YES;
    }
    return NO;
}

static void adopt(UILabel *label, BOOL title) {
    if (![label isKindOfClass:UILabel.class]) return;
    if (!madeUnder(label, kLabelPrefix)) {
        SGROverride setters[] = {
            {@selector(setText:), (IMP)setShownText}, {@selector(setAttributedText:), (IMP)setShownAttributedText},
            {@selector(setFont:), (IMP)setShownFont}, {@selector(setTextColor:), (IMP)setShownColor},
        };
        Class shown = subclassOf(object_getClass(label), kLabelPrefix, setters, sizeof(setters) / sizeof(*setters));
        if (!shown) return;
        objc_setAssociatedObject(label, &kOriginalKey, label.text, OBJC_ASSOCIATION_COPY_NONATOMIC);
        NSAttributedString *attributed = label.attributedText;
        UIFont *font = attributed.length ? [attributed attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] : nil;
        if (![font isKindOfClass:UIFont.class]) font = label.font;
        objc_setAssociatedObject(label, &kOriginalFontKey, font, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        object_setClass(label, shown);
    }
    objc_setAssociatedObject(label, &kRoleKey, @(title), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [label setText:objc_getAssociatedObject(label, &kOriginalKey)];
    applyShownFont(label);
    [label setTextColor:label.textColor];
    // The artist's ink follows how light the backdrop is: taken again at each new reading.
    if (!title) {
        __weak UILabel *weak = label;
        SGRBackdropInkObserve(label, ^{ [weak setTextColor:weak.textColor]; });
    }
}

static void refresh(void) {
    UILabel *title = sg_titleLabel, *artist = sg_artistLabel;
    if (objc_getAssociatedObject(title, &kRoleKey)) [title setText:objc_getAssociatedObject(title, &kOriginalKey)];
    if (objc_getAssociatedObject(artist, &kRoleKey)) [artist setText:objc_getAssociatedObject(artist, &kOriginalKey)];
}

void SGRShownTitleRestyle(void) {
    if (SGRThemeStyle && sg_titleView.window) {
        UIColor *primary = SGRThemeForPage(@"player").primary;
        SGForEachView(sg_titleView, ^(UIView *view) {
            if ([view isKindOfClass:UILabel.class]) SGRThemeStyle(view, primary, nil);
        });
    }
    for (UILabel *label in @[sg_titleLabel ?: (id)NSNull.null, sg_artistLabel ?: (id)NSNull.null]) {
        if ([label isKindOfClass:UILabel.class]) applyShownFont(label);
    }
    placeRow();
}

// The label that draws for a view of Spotify's id: the view itself, or the UILabel an Encore marquee draws through.
static UILabel *drawingLabel(UIView *view) {
    if ([view isKindOfClass:UILabel.class]) return (UILabel *)view;
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:UILabel.class]) return (UILabel *)sub;
    }
    return nil;
}

#pragma mark - the row

// Where Spotify's layout puts `view` in its superview, a transform of the lyrics' (PlayerLyrics.x) or this file's left out.
static CGRect untransformed(UIView *view) {
    CGSize size = view.bounds.size;
    return CGRectMake(view.center.x - size.width / 2, view.center.y - size.height / 2, size.width, size.height);
}

// Spotify's mark under `root` with the id.
static UIView *spotifyMark(UIView *root, NSString *identifier) {
    if ([root isKindOfClass:SGRTitleMark.class]) return nil;
    if ([root.accessibilityIdentifier isEqualToString:identifier]) return root;
    for (UIView *sub in root.subviews) {
        UIView *found = spotifyMark(sub, identifier);
        if (found) return found;
    }
    return nil;
}

// The view arranged in a stack view that holds `view`, under `root`; nil when none does.
static UIView *arrangedHolder(UIView *view, UIView *root) {
    for (UIView *v = view; v && v != root; v = v.superview) {
        if ([v.superview isKindOfClass:UIStackView.class] && [((UIStackView *)v.superview).arrangedSubviews containsObject:v]) return v;
    }
    return nil;
}

// The container owns the registrations, not the observed children. Keep each child
// alive until its observer is removed, even when the whole row is torn down.
@interface SGRTitleObservation : NSObject
@property (nonatomic, strong, readonly) UIView *child;
- (instancetype)initWithChild:(UIView *)child keys:(NSArray<NSString *> *)keys;
@end
@implementation SGRTitleObservation {
    NSArray<NSString *> *_keys;
}
- (instancetype)initWithChild:(UIView *)child keys:(NSArray<NSString *> *)keys {
    if ((self = [super init])) {
        _child = child;
        _keys = keys;
        for (NSString *key in keys) [child addObserver:self forKeyPath:key options:0 context:&_child];
    }
    return self;
}
- (void)dealloc {
    for (NSString *key in _keys) [_child removeObserver:self forKeyPath:key context:&_child];
    if ([_keys containsObject:@"hidden"]) releaseMarkHolder(_child);
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != &_child) { [super observeValueForKeyPath:path ofObject:object change:change context:context]; return; }
    if ([path isEqual:@"hidden"]) {
        if (!objc_getAssociatedObject(_child, &kWantsHiddenKey)) return;
        objc_setAssociatedObject(_child, &kWantsHiddenKey, @(_child.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    placeSoon();
}
@end

static char kTextSlot;
static void observeTitleChild(UIView *container, const void *slot, UIView *child) {
    SGRTitleObservation *watch = objc_getAssociatedObject(container, slot);
    if (watch.child == child) return;
    watch = child ? [[SGRTitleObservation alloc] initWithChild:child
                    keys:slot == &kTextSlot ? @[@"text", @"attributedText"] : @[@"hidden"]] : nil;
    objc_setAssociatedObject(container, slot, watch, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// An alpha or hidden change on the glyph need not lay out the title container. Observe just
// the model layers of the source icons, their labels and holders.
@interface SGRMarkVisibility : NSObject
@property (nonatomic, strong) CALayer *layer;
@property (nonatomic) BOOL tracksLayout;
@end
@implementation SGRMarkVisibility {
    NSArray<NSString *> *_observedKeys;
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != &_layer) { [super observeValueForKeyPath:path ofObject:object change:change context:context]; return; }
    if ([path isEqual:@"opacity"]) {
        NSNumber *old = change[NSKeyValueChangeOldKey], *new = change[NSKeyValueChangeNewKey];
        if ([old isKindOfClass:NSNumber.class] && [new isKindOfClass:NSNumber.class]) {
            double before = old.doubleValue, after = new.doubleValue;
            if ((before <= 0.01) == (after <= 0.01) && (before < 0.01) == (after < 0.01)) return;
        }
    }
    if ([path isEqual:@"bounds"]) {
        CGRect before = [change[NSKeyValueChangeOldKey] CGRectValue], after = [change[NSKeyValueChangeNewKey] CGRectValue];
        if (_tracksLayout ? CGRectEqualToRect(before, after) : CGRectIsEmpty(before) == CGRectIsEmpty(after)) return;
    }
    if (NSThread.isMainThread) placeSoon();
    else dispatch_async(dispatch_get_main_queue(), ^{ placeSoon(); });
}
- (void)dealloc {
    for (NSString *key in _observedKeys) [_layer removeObserver:self forKeyPath:key context:&_layer];
}
- (instancetype)initWithView:(UIView *)view holder:(BOOL)holder {
    if ((self = [super init])) {
        _layer = view.layer;
        // setHeldHidden: already tracks Spotify's wish. The holder's forced hidden flag is our own.
        _observedKeys = holder ? @[@"opacity", @"bounds"] : @[@"hidden", @"opacity", @"bounds"];
        for (NSString *key in _observedKeys)
            [_layer addObserver:self forKeyPath:key options:NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew context:&_layer];
    }
    return self;
}
@end

static SGRMarkVisibility *watchMarkVisibility(UIView *view, BOOL holder) {
    static char key;
    SGRMarkVisibility *watch = objc_getAssociatedObject(view, &key);
    if (!watch) {
        watch = [[SGRMarkVisibility alloc] initWithView:view holder:holder];
        objc_setAssociatedObject(view, &key, watch, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return watch;
}

// Only this tweak's forced hidden flag is ignored. Spotify can leave the holder shown
// while hiding or emptying the actual label inside it.
static BOOL markIsShown(UIView *source, UIView *holder) {
    if (wantsHidden(holder) || holder.alpha <= 0.01) return NO;
    UIView *ink = drawingLabel(source) ?: source;
    for (UIView *v = ink; v; v = v.superview) {
        if (v != holder && (v.hidden || v.alpha <= 0.01)) return NO;
        if ((v == ink || v == source) && CGRectIsEmpty(v.bounds)) return NO;
        if (v == holder) return YES;
    }
    return NO;
}

// The Music app's symbol for the mark Spotify writes: a number in a circle, a letter in a square; nil for any other.
static UIImage *markGlyph(NSString *text) {
    if (!text.length) return nil;
    BOOL number = [text rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location == NSNotFound;
    NSString *name = [NSString stringWithFormat:number ? @"%@.circle.fill" : @"%@.square.fill", text.lowercaseString];
    return [UIImage systemImageNamed:name];
}

static CGFloat markSide(UIFont *font) {
    return font.capHeight * kMarkSidePerCapHeight;
}

// How far below the label's top its line's baseline is drawn: the label centers the line text layout gives its text,
// whose baseline is not the font's ascender (UIKit rounds the line).
static CGFloat baselineOffset(UILabel *label) {
    NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:label.attributedText];
    NSLayoutManager *layout = [NSLayoutManager new];
    NSTextContainer *box = [[NSTextContainer alloc] initWithSize:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
    box.lineFragmentPadding = 0;
    [layout addTextContainer:box];
    [storage addLayoutManager:layout];
    if (!layout.numberOfGlyphs) return label.font.ascender;
    CGRect line = [layout lineFragmentUsedRectForGlyphAtIndex:0 effectiveRange:NULL];
    return (label.bounds.size.height - line.size.height) / 2 + [layout locationForGlyphAtIndex:0].y;
}

// Holds the row's arranged views `hold` in from its trailing edge beyond where Spotify's margins end them, by the row's
// trailing layout margin; 0 puts Spotify's margin arrangement back. YES when the row's margins changed.
static BOOL holdTrailing(UIStackView *row, CGFloat hold) {
    NSArray *spotifys = objc_getAssociatedObject(row, &kMarginsKey);
    if (hold < 0.25) {
        if (!spotifys) return NO;
        row.layoutMarginsRelativeArrangement = [spotifys[0] boolValue];
        row.directionalLayoutMargins = [spotifys[1] directionalEdgeInsetsValue];
        row.insetsLayoutMarginsFromSafeArea = [spotifys[2] boolValue];
        objc_setAssociatedObject(row, &kMarginsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return YES;
    }
    if (!spotifys) {
        spotifys = @[@(row.layoutMarginsRelativeArrangement), [NSValue valueWithDirectionalEdgeInsets:row.directionalLayoutMargins],
                     @(row.insetsLayoutMarginsFromSafeArea)];
        objc_setAssociatedObject(row, &kMarginsKey, spotifys, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BOOL relative = [spotifys[0] boolValue];
    NSDirectionalEdgeInsets margins = relative ? [spotifys[1] directionalEdgeInsetsValue] : NSDirectionalEdgeInsetsZero;
    margins.trailing += hold;
    if (fabs(row.directionalLayoutMargins.trailing - margins.trailing) < 0.25 && row.layoutMarginsRelativeArrangement) return NO;
    if (!relative) {
        row.insetsLayoutMarginsFromSafeArea = NO;
        row.layoutMarginsRelativeArrangement = YES;
    }
    row.directionalLayoutMargins = margins;
    return YES;
}

// The ⋯ (PlayerMenu.m): the nearest view on the title's trailing side that is still to be seen and is not arranged; nil
// where there is none (the AI DJ's row). Never mistakes our auxiliary slot button or DJ bridge for ⋯.
static UIView *moreIn(UIStackView *row, UIView *element, BOOL rtl) {
    NSArray<UIView *> *arranged = row.arrangedSubviews;
    CGRect own = untransformed(element);
    UIView *more = nil;
    for (UIView *view in row.subviews) {
        if ([arranged containsObject:view] || isAuxView(view) || view.hidden || view.alpha < 0.01 || view.bounds.size.width < 1) continue;
        CGRect frame = view.frame;
        if (!(rtl ? CGRectGetMaxX(frame) < CGRectGetMaxX(own) : CGRectGetMinX(frame) > CGRectGetMinX(own))) continue;
        if (!more || (rtl ? CGRectGetMaxX(frame) > CGRectGetMaxX(more.frame) : CGRectGetMinX(frame) < CGRectGetMinX(more.frame))) more = view;
    }
    return more;
}

// Spotify's add button's arranged slot while Spotify shows it, nil when it is gone. PlayerMenu.m, after the title's
// layout, puts it away for the ⋯ standing in it, or with Star add button on keeps the star in it and the ⋯ in the row's
// end. Read from the slot rather than from where the ⋯ was drawn last, which is a pass behind Spotify bringing the
// slot back or taking it away.
static UIView *addSlotIn(UIStackView *row) {
    UIView *slot = SGRFindByIdentifier(row, kAddButtonID, &kAddKey);
    while (slot && slot.superview != row) slot = slot.superview;
    return slot && !slot.hidden ? slot : nil;
}

static void syncAuxViewsIn(UIStackView *row) {
    if (sg_auxKind == SGRTitleAuxDJ && sg_auxValid) {
        if (sg_videoButton) {
            sg_clearingAux = YES;
            sg_videoButton.onTap = nil;
            sg_videoButton.onVisibilityLoss = nil;
            [sg_videoButton removeFromSuperview];
            sg_clearingAux = NO;
        }
        if (!sg_djBridge) {
            sg_djBridge = [SGRTitleDJBridge new];
            sg_djBridge.onWindowChange = ^{ placeSoon(); };
        }
        sg_djBridge.djHolder = sg_djHolder;
        sg_djBridge.active = YES;
        sg_djBridge.hidden = NO;
        sg_djBridge.userInteractionEnabled = YES;
        if (sg_djBridge.superview != row) [row addSubview:sg_djBridge];
        else if (row.subviews.lastObject != sg_djBridge) [row bringSubviewToFront:sg_djBridge];
        if (!CGRectEqualToRect(sg_djBridge.frame, sg_auxFrame)) sg_djBridge.frame = sg_auxFrame;
    } else if (sg_auxKind == SGRTitleAuxVideo && sg_auxValid) {
        if (sg_djBridge) {
            sg_clearingAux = YES;
            sg_djBridge.active = NO;
            sg_djBridge.djHolder = nil;
            [sg_djBridge removeFromSuperview];
            sg_clearingAux = NO;
        }
        if (!sg_videoButton) sg_videoButton = [SGRTitleAuxButton buttonWithType:UIButtonTypeCustom];
        NSString *symbol = sg_videoActive ? @"speaker.wave.2" : @"play.rectangle";
        if (![sg_videoButton.symbolName isEqualToString:symbol]) {
            sg_videoButton.symbolName = symbol;
            UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:kAuxGlyphSize weight:UIImageSymbolWeightSemibold];
            UIImage *img = [UIImage systemImageNamed:symbol withConfiguration:cfg];
            [sg_videoButton setImage:img forState:UIControlStateNormal];
            [sg_videoButton setImage:img forState:UIControlStateHighlighted];
        }
        if (![sg_videoButton.tintColor isEqual:SGRPrimary()]) sg_videoButton.tintColor = SGRPrimary();
        NSString *label = sg_videoSwitchControl.accessibilityLabel;
        if (!label.length) {
            label = sg_videoActive
                ? SGL(@"player.video_switch.audio", @"Switch to audio")
                : SGL(@"settings.player.hide_video_switch.title", @"Switch to video");
        }
        if (![sg_videoButton.accessibilityLabel isEqualToString:label]) sg_videoButton.accessibilityLabel = label;
        sg_videoButton.onTap = sg_videoTap;
        sg_videoButton.onVisibilityLoss = ^{
            if (!sg_placing && !sg_clearingAux) placeRow();
        };
        for (UIView *v = row; v && ![v isKindOfClass:UIWindow.class]; v = v.superview) {
            watchMarkVisibility(v, NO);
        }
        sg_videoButton.hidden = NO;
        sg_videoButton.alpha = sg_videoButton.highlighted ? 0.6 : 1.0;
        sg_videoButton.userInteractionEnabled = YES;
        if (sg_videoButton.superview != row) [row addSubview:sg_videoButton];
        else if (row.subviews.lastObject != sg_videoButton) [row bringSubviewToFront:sg_videoButton];
        if (!CGRectEqualToRect(sg_videoButton.frame, sg_auxFrame)) sg_videoButton.frame = sg_auxFrame;
    } else {
        clearAuxViews();
    }
}

// The title row as the Music app's: the title, any button of Spotify's arranged after it (an episode's skip ad pill,
// the AI DJ's) and the ⋯ (PlayerMenu.m) side by side, never over one another, plus one optional auxiliary slot
// immediately leading Add/More (mirrored in RTL) shared exclusively between the relocated AI DJ control and the
// icon-only video/audio switch.
static void widenRow(UIView *titleView, UILabel *title, CGFloat markRoom) {
    UIView *element = arrangedHolder(titleView, nil);
    UIStackView *row = (UIStackView *)element.superview;
    if (!row || row.axis != UILayoutConstraintAxisHorizontal) {
        clearAuxViews();
        return;
    }
    BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    NSArray<UIView *> *arranged = row.arrangedSubviews;
    NSUInteger titleIndex = [arranged indexOfObject:element];
    if (titleIndex) {
        UIView *slot = arranged[titleIndex - 1];
        UIView *tilt = SGFirstView(slot, ^BOOL(UIView *view) { return SGClassEndsWith(view.class, @"CoverArtTiltView"); });
        if (tilt) {
            // A hidden arranged view collapses on the stack's next pass. A hidden child or
            // transparent slot does not: reclaim both its width and its gap without hiding Spotify's view.
            BOOL empty = NO;
            for (UIView *v = tilt; v != row; v = v.superview) {
                watchMarkVisibility(v, NO);
                empty |= v.hidden || v.alpha < 0.01;
            }
            [row layoutIfNeeded];
            NSNumber *saved = objc_getAssociatedObject(slot, &kSpacingKey);
            if (empty && !slot.hidden) {
                if (!saved) objc_setAssociatedObject(slot, &kSpacingKey, @([row customSpacingAfterView:slot]), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                CGFloat spacing = -slot.bounds.size.width;
                if ([row customSpacingAfterView:slot] != spacing) [row setCustomSpacing:spacing afterView:slot];
            } else if (saved) {
                [row setCustomSpacing:saved.doubleValue afterView:slot];
                objc_setAssociatedObject(slot, &kSpacingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            [row layoutIfNeeded];
        }
    }
    UIView *next = nil;
    for (NSUInteger i = titleIndex + 1; i < arranged.count && !next; i++) {
        if (!arranged[i].hidden) next = arranged[i];
    }
    // The add button's slot, where the ⋯ or the star stands: the title reaches it, the ⋯ there counted though put away.
    UIView *more = moreIn(row, element, rtl), *addSlot = more ? addSlotIn(row) : nil;
    // The ⋯ in the row's end takes its own width there.
    CGFloat moreRoom = more && (!addSlot || SGRStarAddOn()) ? more.bounds.size.width : 0;
    // What stands after the title placed first: the title's own hold kept only while nothing is arranged after it.
    CGFloat titleHold = next ? 0 : [objc_getAssociatedObject(row, &kTitleHoldKey) doubleValue];
    if (holdTrailing(row, moreRoom + titleHold)) [row layoutIfNeeded];

    CGRect own = untransformed(element);
    UIView *edgeView = nil;
    // The row's own end when nothing is seen on the title's trailing side.
    CGFloat edge = rtl ? CGRectGetMinX(row.bounds) : CGRectGetMaxX(row.bounds);
    // The ⋯ counted where the menu puts it this pass, its slot (put away, alpha 0) or the row's end, not where it is.
    for (UIView *view in row.subviews) {
        if (view == element || view == more || isAuxView(view) || view.hidden || (view.alpha < 0.01 && view != addSlot) || view.bounds.size.width < 1) continue;
        CGRect frame = view.frame;
        BOOL trailing = rtl ? CGRectGetMaxX(frame) < CGRectGetMaxX(own) : CGRectGetMinX(frame) > CGRectGetMinX(own);
        CGFloat x = rtl ? CGRectGetMaxX(frame) : CGRectGetMinX(frame);
        if (trailing && (rtl ? x > edge : x < edge)) {
            edgeView = view;
            edge = x;
        }
    }
    CGFloat moreEnd = rtl ? CGRectGetMinX(row.bounds) + moreRoom : CGRectGetMaxX(row.bounds) - moreRoom;
    if (moreRoom > 0 && (rtl ? moreEnd > edge : moreEnd < edge)) {
        edgeView = more;
        edge = moreEnd;
    }

    BOOL rowVisible = titleRowVisible(row, sg_titleUnit, titleView);
    BOOL pageOpen = SGRPlayerPageOpen();
    UIWindow *win = row.window;
    UIUserInterfaceIdiom idiom = row.traitCollection.userInterfaceIdiom;
    if (idiom == UIUserInterfaceIdiomUnspecified) idiom = UIDevice.currentDevice.userInterfaceIdiom;
    BOOL phonePortrait = win && idiom == UIUserInterfaceIdiomPhone && win.bounds.size.height > win.bounds.size.width;
    BOOL djEligible = sg_titleIsDJ && !pageOpen && !SGRPlayerTwoColumns() && phonePortrait
        && rowVisible && title.text.length > 0
        && sg_djHolder && sg_djFooter && sg_djFooter.window && win == sg_djFooter.window
        && !sg_djFooter.hidden && sg_djFooter.alpha > 0.01;
    BOOL videoSlotEligible = !sg_titleIsDJ && !pageOpen && !SGRPlayerTwoColumns() && phonePortrait && rowVisible;
    BOOL videoEligible = videoSlotEligible
        && sg_videoSwitchControl && sg_videoTap && win == sg_videoSwitchControl.window;
    SGRTitleAuxKind wantAux = djEligible ? SGRTitleAuxDJ : videoEligible ? SGRTitleAuxVideo : SGRTitleAuxNone;
    CGFloat auxWidth = 0;
    CGFloat avail = rtl ? CGRectGetMaxX(own) - edge : edge - CGRectGetMinX(own);
    sg_videoSlotReady = videoSlotEligible && avail >= kAuxSlotWidth + kMinTitleWidth;
    if (wantAux != SGRTitleAuxNone && avail >= kAuxSlotWidth + kMinTitleWidth) {
        auxWidth = kAuxSlotWidth;
        sg_auxKind = wantAux;
        sg_auxRow = row;
        sg_auxFrame = CGRectMake(rtl ? edge : edge - auxWidth, round(CGRectGetMidY(row.bounds) - auxWidth / 2), auxWidth, auxWidth);
        sg_auxValid = YES;
        edge = rtl ? edge + auxWidth : edge - auxWidth;
    } else {
        sg_auxKind = SGRTitleAuxNone;
        sg_auxRow = nil;
        sg_auxFrame = CGRectNull;
        sg_auxValid = NO;
    }

    NSNumber *spotifys = objc_getAssociatedObject(element, &kSpacingKey);
    if (!spotifys) {
        spotifys = @([row customSpacingAfterView:element]);
        objc_setAssociatedObject(element, &kSpacingKey, spotifys, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BOOL spotifysView = !auxWidth && edgeView && edgeView != addSlot && [arranged containsObject:edgeView];
    CGFloat spotifysGap = spotifys.doubleValue == UIStackViewSpacingUseDefault ? row.spacing : spotifys.doubleValue;
    CGFloat stop = sg_slide ? sg_slide + kSlidGap : spotifysView ? spotifysGap : 0;
    CGFloat reach = (rtl ? CGRectGetMaxX(own) - edge : edge - CGRectGetMinX(own)) - stop;
    CGFloat inset = own.size.width - titleView.bounds.size.width;
    BOOL crowded = markRoom > 0 && title.intrinsicContentSize.width + markRoom > reach - inset;
    BOOL bounded = auxWidth > 0 || sg_slide || crowded || (edgeView && !spotifysView);
    // Where the title's arranged view is to end, from its leading edge and what stands after it, neither of which the
    // spacing after it or the title's hold moves: each pass sets the same values, never one rounded from the last.
    CGFloat room = reach - (crowded ? markRoom : 0);
    CGFloat end = rtl ? CGRectGetMaxX(own) - room : CGRectGetMinX(own) + room;
    CGFloat spacing = spotifys.doubleValue;
    if (bounded && next) spacing = rtl ? end - CGRectGetMaxX(next.frame) : CGRectGetMinX(next.frame) - end;
    // The last arranged view ends at the ⋯ or the row's end (the margin above), less the auxiliary slot and hold.
    CGFloat hold = bounded && !next ? auxWidth + stop + (crowded ? markRoom : 0) : 0;
    BOOL changed = holdTrailing(row, moreRoom + hold);
    CGFloat current = [row customSpacingAfterView:element];
    if (spacing == spotifys.doubleValue ? current != spacing : fabs(current - spacing) >= 0.25) {
        [row setCustomSpacing:spacing afterView:element];
        changed = YES;
    }
    objc_setAssociatedObject(row, &kTitleHoldKey, hold ? @(hold) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (changed) [row layoutIfNeeded];
    syncAuxViewsIn(row);
}

// The mark `title` ends with, in its container: after its last letter, or after the marquee's end when the title is
// longer than it is, centered on the letters' cap height.
static void placeMark(SGRTitleMark *mark, UIView *titleView, UILabel *title) {
    UIView *container = mark.superview;
    BOOL rtl = container.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGRect box = untransformed(titleView);
    CGRect label = title == titleView ? box : [title.superview convertRect:title.frame toView:container];
    UIFont *font = title.font;
    CGFloat side = markSide(font), gap = side * kMarkGapPerSide, text = title.intrinsicContentSize.width;
    BOOL longer = text > box.size.width + 0.5;
    CGFloat end = rtl ? (longer ? CGRectGetMinX(box) : MAX(CGRectGetMinX(box), CGRectGetMaxX(label) - text))
                      : (longer ? CGRectGetMaxX(box) : MIN(CGRectGetMaxX(box), CGRectGetMinX(label) + text));
    CGFloat baseline = CGRectGetMinY(label) + baselineOffset(title);
    CGRect frame = CGRectMake(rtl ? end - gap - side : end + gap, baseline - font.capHeight / 2 - side / 2, side, side);
    if (!CGRectEqualToRect(mark.frame, frame)) mark.frame = frame;
    UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithPointSize:side];
    if (![mark.preferredSymbolConfiguration isEqual:size]) mark.preferredSymbolConfiguration = size;
    if (![mark.tintColor isEqual:SGRSecondary()]) mark.tintColor = SGRSecondary();
}

static void fadeOverflow(UIView *view, UILabel *title) {
    static char key;
    CAGradientLayer *fade = objc_getAssociatedObject(view, &key);
    if (view.layer.mask && view.layer.mask != fade) return;
    CGFloat width = view.bounds.size.width;
    if (width <= 0 || title.intrinsicContentSize.width <= width + 0.5) {
        if (fade && view.layer.mask == fade) view.layer.mask = nil;
        return;
    }
    if (!fade) {
        fade = [CAGradientLayer layer];
        fade.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor];
        objc_setAssociatedObject(view, &key, fade, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BOOL rtl = view.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat edge = MIN(title.font.pointSize / width, 0.2);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    fade.frame = view.bounds;
    fade.startPoint = CGPointMake(rtl ? edge : 1 - edge, 0.5);
    fade.endPoint = CGPointMake(rtl ? 0 : 1, 0.5);
    if (view.layer.mask != fade) view.layer.mask = fade;
    [CATransaction commit];
}

static void placeRowNow(void) {
    sg_videoSlotReady = NO;
    UIView *titleView = sg_titleView, *artistView = sg_artistView;
    UILabel *title = sg_titleLabel;
    UIView *container = titleView.superview;
    if (!title || !container) {
        clearAuxViews();
        return;
    }
    if (!madeUnder(container, kContainerPrefix)) {
        SGROverride laying[] = {{@selector(layoutSubviews), (IMP)layoutTitleContainer}};
        Class watched = subclassOf(object_getClass(container), kContainerPrefix, laying, 1);
        if (watched) object_setClass(container, watched);
        else {
            watchMarkVisibility(container, NO).tracksLayout = YES;
            watchMarkVisibility(titleView, NO).tracksLayout = YES;
        }
    }
    observeTitleChild(container, &kTextSlot, objc_getAssociatedObject(title, &kRoleKey) ? nil : title);
    // Spotify's marks, the circled one first: the shown one is drawn and both holders stay hidden.
    UIStackView *badges = nil;
    UIView *shown = nil;
    SGRExplicitBadgeStyle style = SGRExplicitBadgeStyleNow();
    UIImage *glyph = nil;
    for (NSString *identifier in @[kAgeID, kExplicitID]) {
        UIView *spotify = spotifyMark(container, identifier);
        UIView *holder = arrangedHolder(spotify, container);
        const void *slot = identifier == kAgeID ? &kAgeID : &kExplicitID;
        if (!holder) {
            observeTitleChild(container, slot, nil);
            continue;
        }
        if (!badges) badges = (UIStackView *)holder.superview;
        UILabel *label = drawingLabel(spotify);
        watchMarkVisibility(holder, YES);
        if (spotify != holder) watchMarkVisibility(spotify, NO);
        if (label && label != spotify) watchMarkVisibility(label, NO);
        UIImage *drawn = style == SGRExplicitBadgeSpotify ? markGlyph(label.text) : nil;
        if (style == SGRExplicitBadgeSpotify && !drawn) {
            observeTitleChild(container, slot, nil);
            releaseMarkHolder(holder);
            static BOOL logged;
            if (!logged) SGLog(@"redesign player: no symbol for Spotify's mark \"%@\", which stays as Spotify draws it", drawingLabel(spotify).text);
            logged = YES;
            continue;
        }
        BOOL intercepted = madeUnder(holder, kHolderPrefix);
        if (!intercepted && !objc_getAssociatedObject(holder, &kWantsHiddenKey)) {
            SGROverride hiding[] = {{@selector(setHidden:), (IMP)setHeldHidden}};
            Class held = subclassOf(object_getClass(holder), kHolderPrefix, hiding, 1);
            if (held) {
                object_setClass(holder, held);
                intercepted = YES;
            }
        }
        if (!objc_getAssociatedObject(holder, &kWantsHiddenKey)) {
            BOOL wish = holder.hidden;
            objc_setAssociatedObject(holder, &kWantsHiddenKey, @(wish), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (intercepted) holder.hidden = wish;
        }
        observeTitleChild(container, slot, intercepted ? nil : holder);
        if (!intercepted && !holder.hidden) {
            // Ignore only our own forced write, after Spotify's KVO delivery.
            NSNumber *wish = objc_getAssociatedObject(holder, &kWantsHiddenKey);
            objc_setAssociatedObject(holder, &kWantsHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            holder.hidden = YES;
            objc_setAssociatedObject(holder, &kWantsHiddenKey, wish, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (!shown && markIsShown(spotify, holder)) {
            shown = spotify;
            glyph = drawn;
        }
    }
    SGRTitleMark *mark = objc_getAssociatedObject(container, &kMarkKey);
    if (!mark && shown) {
        mark = [SGRTitleMark new];
        mark.contentMode = UIViewContentModeScaleAspectFit;
        objc_setAssociatedObject(container, &kMarkKey, mark, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (mark && mark.superview != container) [container insertSubview:mark aboveSubview:titleView];
    if (mark.hidden != !shown) mark.hidden = !shown;
    if (shown) {
        if (style == SGRExplicitBadgeE || style == SGRExplicitBadge19)
            glyph = SGRExplicitBadgeImage(style, markSide(title.font), nil);
        if (![mark.image isEqual:glyph]) mark.image = glyph;
        mark.isAccessibilityElement = shown.isAccessibilityElement;
        mark.accessibilityLabel = shown.accessibilityLabel;
        mark.accessibilityTraits = shown.accessibilityTraits;
    }
    BOOL drawn = shown && style != SGRExplicitBadgeHidden;
    CGFloat side = markSide(title.font);
    widenRow(titleView, title, drawn ? side + side * kMarkGapPerSide : 0);
    // Hiding a holder can collapse the badge stack during widening, even without a mark to draw.
    if (badges) [container layoutIfNeeded];
    fadeOverflow(titleView, title);
    if (shown) placeMark(mark, titleView, title);
    if (badges && artistView.superview == container) {
        BOOL others = NO;
        for (UIView *badge in badges.arrangedSubviews) others |= !badge.hidden && badge.alpha > 0.01;
        BOOL rtl = container.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        CGRect from = untransformed(artistView), to = untransformed(titleView);
        CGFloat dx = others ? 0 : (rtl ? CGRectGetMaxX(to) - CGRectGetMaxX(from) : CGRectGetMinX(to) - CGRectGetMinX(from));
        CGAffineTransform move = CGAffineTransformMakeTranslation(dx, 0);
        if (!CGAffineTransformEqualToTransform(artistView.transform, move)) artistView.transform = move;
    }
}

static void schedulePendingFloatingNotify(void);

static void notifyFloatingObserverNow(BOOL pageClosing) {
    if (sg_inVideoSet || sg_inFloatingNotify || !sg_floatingObserver) {
        sg_pendingFloatingNotify = YES;
        sg_pendingPageClosing |= pageClosing;
        return;
    }
    sg_inFloatingNotify = YES;
    sg_floatingObserver();
    sg_inFloatingNotify = NO;
    if (pageClosing) {
        sg_pendingFloatingNotify = YES;
        sg_pendingPageClosing = NO;
    }
    if (sg_pendingFloatingNotify) schedulePendingFloatingNotify();
}

static void schedulePendingFloatingNotify(void) {
    if (!sg_pendingFloatingNotify || sg_floatingFollowUpScheduled || !sg_floatingObserver) return;
    sg_floatingFollowUpScheduled = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        sg_floatingFollowUpScheduled = NO;
        if (!sg_pendingFloatingNotify || sg_inVideoSet || sg_inFloatingNotify || !sg_floatingObserver) return;
        BOOL pageClosing = sg_pendingPageClosing;
        sg_pendingFloatingNotify = NO;
        sg_pendingPageClosing = NO;
        notifyFloatingObserverNow(pageClosing);
    });
}

// Once at a time: placing the row lays the container out, which would place it again.
static void placeRow(void) {
    if (sg_placing) return;
    sg_placing = YES;
    placeRowNow();
    sg_placing = NO;

    BOOL nowDJActive = (sg_auxKind == SGRTitleAuxDJ && sg_auxValid);
    CGRect nowDJWindowRect = nowDJActive && sg_auxRow.window ? [sg_auxRow convertRect:sg_auxFrame toView:sg_auxRow.window] : CGRectNull;
    BOOL djChanged = nowDJActive != sg_lastDJActive ||
        (nowDJActive && (CGRectIsNull(sg_lastDJWindowRect) || !CGRectEqualToRect(nowDJWindowRect, sg_lastDJWindowRect)));
    sg_lastDJActive = nowDJActive;
    sg_lastDJWindowRect = nowDJWindowRect;
    // The footer only places its row against the slot (DJPlayer.x), which moves nothing this measured.
    if (djChanged && !sg_inDJBind && sg_djPlace) sg_djPlace();

    UIStackView *currentRow = (UIStackView *)arrangedHolder(sg_titleView, nil).superview;
    if (![currentRow isKindOfClass:UIStackView.class]) currentRow = nil;
    BOOL nowVideoMounted = (sg_auxKind == SGRTitleAuxVideo && sg_auxValid && sg_videoButton.superview == sg_auxRow);
    BOOL nowVideoSlotReady = sg_videoSlotReady;
    BOOL pageOpen = SGRPlayerPageOpen();
    BOOL pageClosing = !pageOpen && sg_lastPageOpen;
    BOOL externalEdge = (nowVideoSlotReady && !sg_lastVideoSlotReady)
        || (currentRow != sg_lastObservedRow) || (pageOpen != sg_lastPageOpen);
    BOOL mountEdge = (nowVideoMounted != sg_lastVideoMounted);
    sg_lastVideoMounted = nowVideoMounted;
    sg_lastVideoSlotReady = nowVideoSlotReady;
    sg_lastObservedRow = currentRow;
    sg_lastPageOpen = pageOpen;
    if (sg_inVideoSet) {
        if (externalEdge) {
            sg_pendingFloatingNotify = YES;
            sg_pendingPageClosing |= pageClosing;
        }
    } else if (externalEdge || mountEdge) {
        if (sg_inFloatingNotify) {
            sg_pendingFloatingNotify = YES;
            sg_pendingPageClosing |= pageClosing;
        } else if (sg_floatingObserver) {
            notifyFloatingObserverNow(pageClosing);
        }
    }
}

BOOL SGRPlayerTitleSetVideoSwitch(UIControl *control, BOOL videoActive, BOOL (^onTap)(void)) {
    // Still no switch and nothing mounted: nothing for the row to place again.
    if (!control && !onTap && !sg_videoSwitchControl && !sg_videoTap
        && sg_auxKind != SGRTitleAuxVideo && !sg_videoButton.superview && !sg_lastVideoMounted) {
        if (sg_pendingFloatingNotify && !sg_inFloatingNotify) schedulePendingFloatingNotify();
        return NO;
    }
    sg_videoSwitchControl = control;
    sg_videoActive = videoActive;
    sg_videoTap = [onTap copy];
    sg_inVideoSet = YES;
    placeRow();
    sg_inVideoSet = NO;
    BOOL mounted = sg_auxKind == SGRTitleAuxVideo && sg_auxValid && sg_videoButton != nil && sg_videoButton.superview == sg_auxRow && !sg_videoButton.hidden;
    if (sg_pendingFloatingNotify && !sg_inFloatingNotify) schedulePendingFloatingNotify();
    return mounted;
}

void SGRPlayerTitleSetFloatingObserver(void (^observer)(void)) {
    sg_floatingObserver = [observer copy];
}

void SGRPlayerTitleBindDJ(UIView *footerHost, UIView *djHolder, void (^place)(void)) {
    sg_djFooter = footerHost;
    sg_djHolder = djHolder;
    sg_djPlace = [place copy];
    sg_inDJBind = YES;
    placeRow();
    sg_inDJBind = NO;
}

BOOL SGRPlayerTitleDJSlotRectIn(UIView *host, CGRect *rectOut) {
    if (rectOut) *rectOut = CGRectNull;
    if (!host || !host.window || sg_auxKind != SGRTitleAuxDJ || !sg_auxValid || !sg_auxRow || sg_auxRow.window != host.window) {
        return NO;
    }
    if (SGRPlayerPageOpen() || !titleRowVisible(sg_auxRow, sg_titleUnit, sg_titleView)) return NO;
    if (rectOut) *rectOut = [host convertRect:sg_auxFrame fromView:sg_auxRow];
    return YES;
}

void SGRShownTitleSlide(CGFloat slide) {
    if (sg_slide == slide) return;
    sg_slide = slide;
    placeRow();
}

void SGRShownTitleWatch(UIView *unit) {
    if (!unit) return;
    sg_titleUnit = unit;
    sg_titleIsDJ = isDJUnit(unit);
    sg_titleView = SGRFindByIdentifier(unit, SGRPlayerTitleID, NULL);
    sg_artistView = SGRFindByIdentifier(unit, @"now-playing-subtitle-label", NULL);
    for (UIView *v = sg_titleView; v && ![v isKindOfClass:UIWindow.class]; v = v.superview) {
        watchMarkVisibility(v, NO);
    }
    SGRPlayerNoteRhythmLeaf(unit, SGRRhythmArtist, sg_artistView);
    UILabel *title = drawingLabel(sg_titleView);
    UILabel *artist = drawingLabel(sg_artistView);
    if ([title isKindOfClass:UILabel.class] && sg_titleLabel != title) {
        sg_titleLabel = title;
        adopt(title, YES);
    }
    if ([artist isKindOfClass:UILabel.class] && sg_artistLabel != artist) {
        sg_artistLabel = artist;
        adopt(artist, NO);
    }
    // A Dynamic Type change or the two columns coming or going reach the type on the row's next pass.
    SGRShownTitleRestyle();
}

static void readTitleSettings(void) {
    sg_simplify = SGFlag(SGKeyLyricsSimplifyTitles, NO);
    sg_on = sg_simplify || SGFlag(SGKeyLyricsTranslateTitles, NO);
}

%ctor {
    if (!SGRedesignedUI()) return;
    readTitleSettings();
    [NSNotificationCenter.defaultCenter addObserverForName:SGRExplicitBadgeDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        placeRow();
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:SGRPlayerTitleMenuDidUpdateNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        placeRow();
    }];
    for (NSString *name in @[SGSimplifyTitlesDidChangeNotification, SGTranslatedTitleDidChangeNotification,
                             SGTitleTranslationSettingsDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{
                BOOL wasOn = sg_on;
                readTitleSettings();
                if (wasOn || sg_on) refresh();
            });
        }];
    }
    if (sg_on) SGLog(@"redesign player: titles shown %@%@", sg_simplify ? @"simplified" : @"as they are", SGFlag(SGKeyLyricsTranslateTitles, NO) ? @", translated" : @"");
}
