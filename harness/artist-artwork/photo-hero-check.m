// The artist's hero (Redesigned/Artist/ArtistHeader.x, compiled whole) on a page with its field (ArtistField.x), showing
// the photos of photo-fixtures.h. The first argument says what is checked:
//
//   on <photo> <dir>   (-spotifyglass.redesign.artist.adaptivePhoto YES) the photo read once, the page's field in the
//                      colour picked against the field's own palette colour for it, the photo filling the hero as it
//                      always does
//   off <photo> <dir>  the setting off: nothing read, no colour given to the field
//                      Both draw the page to <dir>/<photo>-<on|off>.png and the hero above its dissolve to
//                      <dir>/<photo>-<on|off>-photo.png, which photo-check.sh requires to be the same bytes on and off
//                      (and compares an off page with an earlier revision's)
//   swap               (on) a photo replaced by another while it is read: the first one's read and colour never reach
//                      the page
//   source             (on, with Apple Music's photo) Apple Music's photo arriving and the page's identity changing while
//                      it is read, so that the hero goes back to Spotify's: Apple's colour never reaches the page
//
// <photo> is faceAtBottom, largeFace, noFace or dark. Logs PASS or FAIL lines and exits 1 on the first failure
// (../harness-fail.h).
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRField.h"
#import "Redesigned/Kit/SGRHeaderClip.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Redesigned/Kit/SGRPalette.h"
#import "Redesigned/Kit/SGRStretchHero.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Shared/AnimatedArtwork/SGMotionCatalog.h"
#if __has_include("Redesigned/Kit/SGRCoverRead.h")
#import "Redesigned/Kit/SGRCoverRead.h"
#define PHOTO_READ 1
#endif
#import "../harness-fail.h"
#import "photo-fixtures.h"

// The classes the two files hook, which the harness never lays out but the page.
@interface _TtC32CreativeWorkPlatform_TemplateKit12TemplateView : UIView @end
@implementation _TtC32CreativeWorkPlatform_TemplateKit12TemplateView @end
@interface _TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView : UIView @end
@implementation _TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView @end
@interface _TtCOOOE16PodcastUI_ECMKitO19LegacyUI_ECMCoreKit10Components18TabsSectionHeading2UI7Private9TabButton : UIView @end
@implementation _TtCOOOE16PodcastUI_ECMKitO19LegacyUI_ECMCoreKit10Components18TabsSectionHeading2UI7Private9TabButton @end
@interface _TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView : UIView @end
@implementation _TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView @end
@interface _TtC12Element_List18CollectionViewCell : UICollectionViewCell @end
@implementation _TtC12Element_List18CollectionViewCell @end
@interface MockTemplateKitHeaderContainer : UIView @end
@implementation MockTemplateKitHeaderContainer @end
@interface MockHeaderForegroundView : UIView @end
@implementation MockHeaderForegroundView @end

@interface UIView (SGRArtistHero)
- (void)followArtwork:(UIImageView *)source;
- (void)updateAppleArtwork:(UIView *)header name:(NSString *)name;
- (void)showFile:(NSURL *)file;
@end

static const CGFloat kWidth = 402, kHeroHeight = 470, kPageHeight = 874, kShotScale = 3;
// The share of the hero's height the hero's dissolve into the page's colour covers, at its foot (ArtistHeader.x).
static const CGFloat kDissolveShare = 0.46;

#pragma mark - the boundaries

// Vision, counted, on the read's queue; the real detector answers. The first two passes wait for the harness to let
// them go while it holds them.
static NSUInteger visionPasses;
static dispatch_semaphore_t visionHolds[2];
static BOOL secondPassEntered;
#ifdef PHOTO_READ
BOOL SGRCoverReadTestSubjects(CGImageRef bitmap, SGRCoverVision vision, NSArray<NSValue *> **faces, NSArray<NSValue *> **objects) {
    NSUInteger pass = visionPasses++;
    if (pass == 1 && visionHolds[1])
        dispatch_async(dispatch_get_main_queue(), ^{ secondPassEntered = YES; });
    if (pass < 2 && visionHolds[pass]) dispatch_semaphore_wait(visionHolds[pass], DISPATCH_TIME_FOREVER);
    return vision(bitmap, faces, objects);
}
#endif

// The photo's watch: the last block the hero gave it, fired by the harness when the photo changes.
static void (^observed)(UIImageView *);
BOOL SGRObserveImage(UIImageView *view, void (^changed)(UIImageView *view)) {
    observed = changed;
    return YES;
}

// Apple Music's artist artwork: the request's completion, answered by the harness.
static void (^appleDone)(UIImage *, NSURL *, SGMotionArtistArtworkOutcome);
void SGMotionArtistArtwork(NSString *name, NSArray *titles, CGFloat pixels, BOOL photo, BOOL motion,
                          void (^done)(UIImage *, NSURL *, SGMotionArtistArtworkOutcome)) {
    appleDone = done;
}

#import "../harness-wait.h"

#pragma mark - the page

typedef struct {
    UIView *page, *hero;
    UIImageView *source;
} Page;

static Page makePage(UIImage *photo) {
    Page p;
    p.page = [[_TtC32CreativeWorkPlatform_TemplateKit12TemplateView alloc] initWithFrame:CGRectMake(0, 0, kWidth, kPageHeight)];
    p.page.accessibilityIdentifier = @"creator-page";
    [p.page layoutIfNeeded];
    HARNESS_CHECK([p.page.subviews.firstObject isKindOfClass:SGRArtworkField.class]);
    p.hero = [[NSClassFromString(@"SGRArtistHero") alloc] initWithFrame:CGRectMake(0, 0, kWidth, kHeroHeight)];
    HARNESS_CHECK(p.hero);
    [p.page addSubview:p.hero];
    p.source = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, kWidth, 424)];
    p.source.image = photo;
    [p.hero followArtwork:p.source];
    [p.hero layoutIfNeeded];
    return p;
}

static SGRArtworkField *fieldOf(Page p) {
    return (SGRArtworkField *)p.page.subviews.firstObject;
}

// The hero's own photo view: it sits in the hero's stretching content, not directly under the hero.
static UIImageView *pictureOf(Page p) {
    return [p.hero valueForKey:@"picture"];
}

static CGColorSpaceRef sRGB(void) {
    static CGColorSpaceRef space;
    if (!space) space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    return space;
}

// RGBA8 rows from the top, drawn by `draw` in points from the top left at `scale`.
static NSMutableData *pixels(size_t wide, size_t high, CGFloat scale, void (^draw)(CGContextRef c)) {
    NSMutableData *data = [NSMutableData dataWithLength:wide * high * 4];
    CGContextRef c = CGBitmapContextCreate(data.mutableBytes, wide, high, 8, wide * 4, sRGB(), (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextTranslateCTM(c, 0, high);
    CGContextScaleCTM(c, scale, -scale);
    UIGraphicsPushContext(c);
    draw(c);
    UIGraphicsPopContext();
    CGContextRelease(c);
    return data;
}

// `layer` from its top left, `size` points of it, drawn to a PNG at kShotScale.
static void writeLayer(CALayer *layer, CGSize size, NSString *path) {
    size_t wide = (size_t)(size.width * kShotScale), high = (size_t)(size.height * kShotScale);
    NSData *page = pixels(wide, high, kShotScale, ^(CGContextRef c) { [layer renderInContext:c]; });
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)page);
    CGImageRef image = CGImageCreate(wide, high, 8, 32, wide * 4, sRGB(), (CGBitmapInfo)kCGImageAlphaPremultipliedLast, provider, NULL, NO,
                                     kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    HARNESS_CHECK([UIImagePNGRepresentation([UIImage imageWithCGImage:image]) writeToFile:path atomically:YES]);
    CGImageRelease(image);
}

// The page to <dir>/<photo>-<state>.png, and the hero above its dissolve -- the photo and the scrim over its top, none
// of it in the page's colour -- to <dir>/<photo>-<state>-photo.png.
static void writeShots(Page p, const char *dir, const char *photo, NSString *state) {
    NSString *base = [@(dir) stringByAppendingPathComponent:[NSString stringWithFormat:@"%s-%@", photo, state]];
    writeLayer(p.page.layer, p.page.bounds.size, [base stringByAppendingString:@".png"]);
    CGFloat height = p.hero.bounds.size.height;
    writeLayer(p.hero.layer, CGSizeMake(p.hero.bounds.size.width, height - round(height * kDissolveShare)),
               [base stringByAppendingString:@"-photo.png"]);
}

static UIImage *fixtureNamed(NSString *name) {
    NSDictionary<NSString *, UIImage *(^)(void)> *all = @{
        @"faceAtBottom": ^{ return faceAtBottomPhoto(); },
        @"largeFace": ^{ return largeFacePhoto(); },
        @"noFace": ^{ return noFacePhoto(); },
        @"dark": ^{ return darkPhoto(); },
    };
    if (!all[name]) HARNESS_FAIL(@"no photo named %@", name);
    return all[name]();
}

#ifdef PHOTO_READ
#pragma mark - what the page should show

// SGRPalette's colour for the photo, as the page's field would take it without the read.
static UIColor *paletteColour(UIImage *photo) {
    __block UIColor *colour = nil;
    [SGRPalette paletteForImage:photo request:(SGRPaletteRequest){.mainColor = YES} completion:^(SGRPalette *palette) { colour = palette.fieldColor; }];
    HARNESS_AWAIT(colour != nil);
    return colour;
}

static SGRPhotoReading *readingOf(UIImage *photo) {
    __block SGRPhotoReading *reading = nil;
    HARNESS_CHECK(SGRPhotoRead(photo, ^(SGRPhotoReading *read) { reading = read; }));
    HARNESS_AWAIT(reading != nil);
    return reading;
}

static BOOL sameColour(UIColor *one, UIColor *other) {
    CGFloat a[4], b[4];
    [one getRed:&a[0] green:&a[1] blue:&a[2] alpha:&a[3]];
    [other getRed:&b[0] green:&b[1] blue:&b[2] alpha:&b[3]];
    for (int i = 0; i < 4; i++) {
        if (fabs(a[i] - b[i]) > 1e-4) return NO;
    }
    return YES;
}

// The page in the read photo's colour: the hero's reading the photo's, the field's palette colour SGRPalette's for the
// photo, and the field's colour the one picked from the two.
static void checkColour(Page p, UIImage *photo, NSString *name) {
    SGRPhotoReading *expected = readingOf(photo);
    UIColor *palette = paletteColour(photo);
    SGRPhotoReading *reading = [p.hero valueForKey:@"_photoReading"];
    if (reading.identity != expected.identity) HARNESS_FAIL(@"%@: the hero's reading is another picture's", name);
    if (!sameColour(fieldOf(p).paletteColor, palette)) HARNESS_FAIL(@"%@: the field's palette colour is not SGRPalette's for the photo", name);
    UIColor *picked = SGRPhotoPageColor(expected, palette);
    if (!sameColour(fieldOf(p).fieldColor, picked) || !sameColour(fieldOf(p).overrideColor, picked))
        HARNESS_FAIL(@"%@: the page is %@, not the colour picked, %@", name, fieldOf(p).fieldColor, picked);
}

static BOOL settled(Page p) {
    return fieldOf(p).overrideColor != nil;
}
#endif

static UIView *findClassIn(UIView *root, NSString *name) {
    if ([NSStringFromClass(root.class) isEqualToString:name]) return root;
    for (UIView *child in root.subviews) {
        UIView *found = findClassIn(child, name);
        if (found) return found;
    }
    return nil;
}

// Square photo with green upper 75%, bright blue lower 25%, and crisp white vertical bars in the 88%..95% band.
static UIImage *lowerDetailSquareStill(void) {
    CGFloat side = 390;
    NSData *raw = pixels((size_t)side, (size_t)side, 1, ^(CGContextRef c) {
        CGContextSetRGBFillColor(c, 20 / 255.0, 210 / 255.0, 20 / 255.0, 1);
        CGContextFillRect(c, CGRectMake(0, 0, side, side * 0.75));
        CGContextSetRGBFillColor(c, 20 / 255.0, 20 / 255.0, 230 / 255.0, 1);
        CGContextFillRect(c, CGRectMake(0, side * 0.75, side, side * 0.25));
        CGContextSetRGBFillColor(c, 1, 1, 1, 1);
        for (CGFloat x = 120; x < 270; x += 8)
            CGContextFillRect(c, CGRectMake(x, side * 0.88, 4, side * 0.07));
    });
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)raw);
    CGImageRef cg = CGImageCreate((size_t)side, (size_t)side, 8, 32, (size_t)side * 4, sRGB(),
                                  (CGBitmapInfo)kCGImageAlphaPremultipliedLast, provider, NULL, NO, kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    UIImage *image = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return image;
}

// Real 96x96 square MP4 (1.5s, 15fps): green upper 75%, bright red lower 25% (distinct from the blue still
// underneath), moving white tick in the top band so playback advances while lower red detail stays intact.
static NSURL *writeSquareMotionMovie(NSURL *url) {
    [NSFileManager.defaultManager removeItemAtURL:url error:nil];
    NSError *error = nil;
    AVAssetWriter *writer = [[AVAssetWriter alloc] initWithURL:url fileType:AVFileTypeMPEG4 error:&error];
    HARNESS_CHECK(writer && !error);
    size_t width = 96, height = 96;
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:@{
        AVVideoCodecKey: AVVideoCodecTypeH264, AVVideoWidthKey: @(width), AVVideoHeightKey: @(height),
    }];
    AVAssetWriterInputPixelBufferAdaptor *adaptor =
        [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input sourcePixelBufferAttributes:@{
            (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
            (id)kCVPixelBufferWidthKey: @(width), (id)kCVPixelBufferHeightKey: @(height),
        }];
    [writer addInput:input];
    HARNESS_CHECK([writer startWriting]);
    [writer startSessionAtSourceTime:kCMTimeZero];
    for (int f = 0; f < 24; f++) {
        while (!input.readyForMoreMediaData) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.002]];
        CVPixelBufferRef buf = NULL;
        HARNESS_CHECK(CVPixelBufferPoolCreatePixelBuffer(NULL, adaptor.pixelBufferPool, &buf) == kCVReturnSuccess);
        CVPixelBufferLockBaseAddress(buf, 0);
        uint8_t *base = CVPixelBufferGetBaseAddress(buf);
        size_t stride = CVPixelBufferGetBytesPerRow(buf);
        for (size_t y = 0; y < height; y++) {
            uint8_t *row = base + y * stride;
            BOOL bottom = y >= height * 3 / 4;
            for (size_t x = 0; x < width; x++) {
                BOOL tick = !bottom && y >= 8 && y < 16 && x >= (size_t)(f * 3) && x < (size_t)(f * 3 + 8);
                uint8_t b = tick ? 240 : 20;
                uint8_t g = tick ? 240 : (bottom ? 20 : 210);
                uint8_t r = tick ? 240 : (bottom ? 235 : 20);
                row[x * 4 + 0] = b; row[x * 4 + 1] = g; row[x * 4 + 2] = r; row[x * 4 + 3] = 255;
            }
        }
        CVPixelBufferUnlockBaseAddress(buf, 0);
        HARNESS_CHECK([adaptor appendPixelBuffer:buf withPresentationTime:CMTimeMake(f, 15)]);
        CVPixelBufferRelease(buf);
    }
    [input markAsFinished];
    __block BOOL finished = NO;
    [writer finishWritingWithCompletionHandler:^{ finished = YES; }];
    HARNESS_AWAIT(finished && writer.status == AVAssetWriterStatusCompleted);
    return url;
}

static void checkLowerBandChannelAt(SGRStretchHero *hero, CGFloat width, CGFloat heroH, NSInteger sampleX, NSInteger sampleY, int channel, NSString *label) {
    NSData *band = pixels((size_t)lround(width), (size_t)lround(heroH), 1, ^(CGContextRef c) { [hero.layer renderInContext:c]; });
    const uint8_t *px = (const uint8_t *)band.bytes + ((size_t)lround(width) * (size_t)sampleY + (size_t)sampleX) * 4;
    int primary = px[channel], o1 = px[(channel + 1) % 3], o2 = px[(channel + 2) % 3];
    if (!(primary > o1 + 50 && primary > o2 + 50))
        HARNESS_FAIL(@"%@: lower detail at (%ld,%ld)/%.0fpt lost or faded (rgb=%u,%u,%u)", label, (long)sampleX, (long)sampleY, heroH, px[0], px[1], px[2]);
}

static void checkLowerBandChannel(SGRStretchHero *hero, CGFloat width, CGFloat heroH, NSInteger sampleY, int channel, NSString *label) {
    checkLowerBandChannelAt(hero, width, heroH, 40, sampleY, channel, label);
}

static void checkLowerStrokesSharpIn(SGRStretchHero *hero, CGFloat width, CGFloat heroH, int startX, int endX, NSInteger sampleY, int minContrast, NSString *label) {
    NSData *band = pixels((size_t)lround(width), (size_t)lround(heroH), 1, ^(CGContextRef c) { [hero.layer renderInContext:c]; });
    const uint8_t *row = (const uint8_t *)band.bytes + ((size_t)lround(width) * (size_t)sampleY) * 4;
    int minR = 255, maxR = 0, minG = 255, maxG = 0;
    for (int x = startX; x < endX; x++) {
        minR = MIN(minR, row[x * 4 + 0]); maxR = MAX(maxR, row[x * 4 + 0]);
        minG = MIN(minG, row[x * 4 + 1]); maxG = MAX(maxG, row[x * 4 + 1]);
    }
    if (maxR - minR < minContrast || maxG - minG < minContrast)
        HARNESS_FAIL(@"%@: lower strokes at y=%ld/%.0fpt lost contrast (r=%d..%d, g=%d..%d, min=%d)",
                     label, (long)sampleY, heroH, minR, maxR, minG, maxG, minContrast);
}

static void checkLowerStrokesSharp(SGRStretchHero *hero, CGFloat width, CGFloat heroH, NSInteger sampleY, int minContrast, NSString *label) {
    checkLowerStrokesSharpIn(hero, width, heroH, 124, 264, sampleY, minContrast, label);
}

static NSData *renderRegionIn(UIView *view, CGRect rect) {
    size_t w = (size_t)ceil(rect.size.width), h = (size_t)ceil(rect.size.height);
    return pixels(w, h, 1, ^(CGContextRef c) {
        CGContextTranslateCTM(c, -rect.origin.x, -rect.origin.y);
        [view.layer renderInContext:c];
    });
}

static void checkTitleUnoccluded(UIView *stack, SGRStretchHero *hero, UIView *titleMark, CGFloat collapseY, NSString *label) {
    CGRect heroInStack = [stack convertRect:hero.bounds fromView:hero];
    CGRect titleInStack = [stack convertRect:titleMark.bounds fromView:titleMark];
    if (CGRectGetMaxY(heroInStack) > CGRectGetMinY(titleInStack) - 7.5)
        HARNESS_FAIL(@"%@: hero bottom %.1f overlapped/crowded title top %.1f at +%.0f",
                     label, CGRectGetMaxY(heroInStack), CGRectGetMinY(titleInStack), collapseY);
    NSData *withHero = renderRegionIn(stack, titleInStack);
    hero.hidden = YES;
    NSData *withoutHero = renderRegionIn(stack, titleInStack);
    hero.hidden = NO;
    // Verify title pixels actually drew bright ink (not faded away) and hero did not overwrite any pixel of it.
    const uint8_t *px = (const uint8_t *)withoutHero.bytes;
    BOOL bright = NO;
    for (NSUInteger i = 0; i + 3 < withoutHero.length; i += 4) {
        if (px[i] > 100 && px[i + 1] > 100 && px[i + 2] > 100) { bright = YES; break; }
    }
    HARNESS_CHECK(bright);
    if (![withHero isEqual:withoutHero])
        HARNESS_FAIL(@"%@: visible title/logo pixels occluded by hero at +%.0f (hero %@, title %@)",
                     label, collapseY, NSStringFromCGRect(heroInStack), NSStringFromCGRect(titleInStack));
}

static UIView *makeArtistImageHeader(CGFloat width, CGFloat height, NSString *name, UIImage *still) {
    UIView *header = [_TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView new];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *artwork = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, height)];
    artwork.accessibilityIdentifier = @"Components.Header.UI.ArtworkImage";
    UIImageView *source = [[UIImageView alloc] initWithFrame:artwork.bounds];
    source.image = still;
    [artwork addSubview:source];
    [header addSubview:artwork];
    UILabel *titleLabel = [UILabel new];
    titleLabel.text = name;
    titleLabel.accessibilityIdentifier = @"Encore.AdaptiveTitle";
    [header addSubview:titleLabel];
    UIView *foreground = [[MockHeaderForegroundView alloc] initWithFrame:CGRectMake(0, 0, width, 100)];
    [header addSubview:foreground];
    return header;
}

static void pinHeaderInElement(UIView *header, UIView *element) {
    [element addSubview:header];
    [NSLayoutConstraint activateConstraints:@[
        [header.leadingAnchor constraintEqualToAnchor:element.leadingAnchor],
        [header.trailingAnchor constraintEqualToAnchor:element.trailingAnchor],
        [header.topAnchor constraintEqualToAnchor:element.topAnchor],
        [header.bottomAnchor constraintEqualToAnchor:element.bottomAnchor],
    ]];
}

static void checkLayout(void) {
    // Realistic 9.2.2 artist hierarchy: TemplateView -> overlayScrollView + containerScrollView -> vertical UIStackView
    // holding HeaderContainer (W390/H432, JAY-Z baseline) with bottom-pinned ElementView + ImageHeaderView,
    // zero-height spacer, then PCFFTabLayoutViewController.tabsViewAccessibilityID.
    CGFloat W = 390, H = 844, nativeH = 432;
    UIView *page = [[_TtC32CreativeWorkPlatform_TemplateKit12TemplateView alloc] initWithFrame:CGRectMake(0, 0, W, H)];
    page.accessibilityIdentifier = @"creator-page";
    UIScrollView *overlay = [[UIScrollView alloc] initWithFrame:page.bounds];
    overlay.accessibilityIdentifier = @"PCFFTabLayoutViewController.overlayScrollView";
    [page addSubview:overlay];
    UIScrollView *containerScroll = [[UIScrollView alloc] initWithFrame:page.bounds];
    containerScroll.accessibilityIdentifier = @"PCFFTabLayoutViewController.containerScrollView";
    [page addSubview:containerScroll];

    UIView *container = [MockTemplateKitHeaderContainer new];
    container.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *spacer = [UIView new];
    spacer.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *tabs = [UIView new];
    tabs.translatesAutoresizingMaskIntoConstraints = NO;
    tabs.accessibilityIdentifier = @"PCFFTabLayoutViewController.tabsViewAccessibilityID";

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[container, spacer, tabs]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.distribution = UIStackViewDistributionFill;
    stack.spacing = 0;
    stack.frame = CGRectMake(0, 0, W, nativeH + H);
    [containerScroll addSubview:stack];

    NSLayoutConstraint *containerH = [container.heightAnchor constraintEqualToConstant:nativeH];
    NSLayoutConstraint *spacerH = [spacer.heightAnchor constraintEqualToConstant:0];
    NSLayoutConstraint *tabsH = [tabs.heightAnchor constraintEqualToConstant:H];
    [NSLayoutConstraint activateConstraints:@[containerH, spacerH, tabsH]];

    // Inner ElementView is bottom-pinned to container and refreshed to nativeH - scrollY on every relayout.
    UIView *element = [UIView new];
    element.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:element];
    NSLayoutConstraint *elementH = [element.heightAnchor constraintEqualToConstant:nativeH];
    [NSLayoutConstraint activateConstraints:@[
        [element.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [element.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [element.bottomAnchor constraintEqualToAnchor:container.bottomAnchor],
        elementH,
    ]];

    UIView *header = [_TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView new];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    [element addSubview:header];
    [NSLayoutConstraint activateConstraints:@[
        [header.leadingAnchor constraintEqualToAnchor:element.leadingAnchor],
        [header.trailingAnchor constraintEqualToAnchor:element.trailingAnchor],
        [header.topAnchor constraintEqualToAnchor:element.topAnchor],
        [header.bottomAnchor constraintEqualToAnchor:element.bottomAnchor],
    ]];

    UIView *artwork = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, nativeH)];
    artwork.accessibilityIdentifier = @"Components.Header.UI.ArtworkImage";
    UIImageView *source = [[UIImageView alloc] initWithFrame:artwork.bounds];
    source.image = lowerDetailSquareStill();
    [artwork addSubview:source];
    [header addSubview:artwork];

    UILabel *titleLabel = [UILabel new];
    titleLabel.text = @"JAY-Z";
    titleLabel.accessibilityIdentifier = @"Encore.AdaptiveTitle";
    [header addSubview:titleLabel];

    UIView *foreground = [[MockHeaderForegroundView alloc] initWithFrame:CGRectMake(0, 0, W, 100)];
    [header addSubview:foreground];

    __block CGFloat currentW = W, currentPageH = H, currentNativeH = nativeH;
    void (^relayout)(CGFloat) = ^(CGFloat scrollY) {
        page.frame = CGRectMake(0, 0, currentW, currentPageH);
        overlay.frame = page.bounds;
        containerScroll.frame = page.bounds;
        overlay.contentOffset = CGPointMake(0, scrollY);
        containerScroll.contentOffset = CGPointMake(0, MAX(0, MIN(scrollY, currentNativeH - 100)));
        stack.frame = CGRectMake(0, 0, currentW, currentNativeH + currentPageH);
        containerH.constant = currentNativeH;
        elementH.constant = MAX(100, currentNativeH - MAX(0, scrollY));
        [page setNeedsLayout]; [page layoutIfNeeded];
        [stack setNeedsLayout]; [stack layoutIfNeeded];
        [container setNeedsLayout]; [container layoutIfNeeded];
        [element setNeedsLayout]; [element layoutIfNeeded];
        [header setNeedsLayout]; [header layoutIfNeeded];
    };

    relayout(0);
    SGRStretchHero *hero = (SGRStretchHero *)findClassIn(container, @"SGRArtistHero");
    SGRHeaderInfo *info = (SGRHeaderInfo *)findClassIn(stack, @"SGRHeaderInfo");
    HARNESS_CHECK(hero && info);
    HARNESS_CHECK(info.superview == stack);
    [info layoutIfNeeded];

    // 1. JAY-Z W390/H432 rest geometry: full-width 390pt hero, 32pt dissolve, title/actions below hero, list shifted below info.
    CGFloat contentH = [info contentHeightForWidth:W]; // 132
    CGFloat expectedTotal = 390 + 8 + contentH + SGRHeaderInfoBottom; // 544
    CGFloat expectedExtra = expectedTotal - nativeH; // 112
    HARNESS_CHECK(hero.restHeight == 390 && CGRectGetMaxY(hero.frame) == 390 && hero.dissolveHeight == 32);
    HARNESS_CHECK(CGAffineTransformIsIdentity(info.transform));
    HARNESS_CHECK(CGRectEqualToRect(info.frame, CGRectMake(0, 0, W, expectedTotal)));
    HARNESS_CHECK(fabs(tabs.transform.ty - expectedExtra) < 0.5);
    HARNESS_CHECK(fabs(CGRectGetMinY(tabs.frame) - expectedTotal) < 0.5);
    HARNESS_CHECK(info.alpha == 1);
    // Actions pushed below HeaderContainer's native 432pt bounds stay hit-testable through the stack.
    UIView *playHit = [info.subviews firstObject];
    CGPoint playPoint = [stack convertPoint:CGPointMake(CGRectGetMidX(playHit.frame), CGRectGetMidY(playHit.frame)) fromView:info];
    HARNESS_CHECK(playPoint.y > nativeH && playPoint.y < CGRectGetMinY(tabs.frame));
    HARNESS_CHECK([stack hitTest:playPoint withEvent:nil] == playHit);

    // 2. Repeated relayout passes at rest never accumulate offsets or mutate geometry.
    for (int i = 0; i < 5; i++) relayout(0);
    HARNESS_CHECK(hero.restHeight == 390 && CGRectEqualToRect(info.frame, CGRectMake(0, 0, W, expectedTotal)));
    HARNESS_CHECK(fabs(tabs.transform.ty - expectedExtra) < 0.5);

    // 3. Square still lower detail: 89% (y=350) and 95% (y=370) stay bright blue and bottom strokes keep crisp contrast.
    checkLowerBandChannel(hero, W, 390, 350, 2, @"artist square still 89%");
    checkLowerBandChannel(hero, W, 390, 370, 2, @"artist square still 95%");
    checkLowerStrokesSharp(hero, W, 390, 350, 160, @"artist square still strokes 89%");
    checkLowerStrokesSharp(hero, W, 390, 365, 100, @"artist square still strokes 94%");

    // 4. Advancing square motion video: fills 390x390 without stretch, advances frames, and keeps lower red band visible
    // over the blue still underneath.
    UIView *motion = [hero valueForKey:@"motion"];
    HARNESS_CHECK(motion && CGRectEqualToRect(motion.frame, CGRectMake(0, 0, W, 390)));
    NSURL *movieURL = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"artist-square-%@.mp4", NSUUID.UUID.UUIDString]]];
    writeSquareMotionMovie(movieURL);
    [motion showFile:movieURL];
    SGRHeaderClip *clip = [motion valueForKey:@"clip"];
    HARNESS_CHECK(clip);
    [clip updateVisible:YES active:YES mayPlay:YES];
    HARNESS_AWAIT([clip valueForKey:@"player"] && [clip valueForKey:@"output"] && [clip valueForKey:@"video"]);
    AVQueuePlayer *player = [clip valueForKey:@"player"];
    AVPlayerItemVideoOutput *output = [clip valueForKey:@"output"];
    AVPlayerLayer *videoLayer = [clip valueForKey:@"video"];
    HARNESS_CHECK([videoLayer.videoGravity isEqualToString:AVLayerVideoGravityResizeAspectFill]);
    HARNESS_CHECK(CGRectEqualToRect(videoLayer.frame, CGRectMake(0, 0, W, 390)));
    // Headless Catalyst CLI has no render server to flip AVPlayerLayer.readyForDisplay; start the player directly
    // to decode real H.264 frames and advance time, then let SGRHeaderClip freeze the decoded frame into its layer.
    [player play];
    HARNESS_AWAIT(player.rate > 0 && CMTimeGetSeconds(player.currentTime) >= 0.25 &&
                  [output hasNewPixelBufferForItemTime:player.currentItem.currentTime]);
    videoLayer.opacity = 1;
    clip.layer.opacity = 1;
    [clip updateVisible:NO active:YES mayPlay:YES];
    HARNESS_CHECK(clip.layer.contents != nil && clip.layer.opacity == 1);
    checkLowerBandChannel(hero, W, 390, 350, 0, @"artist square motion 89%");
    checkLowerBandChannel(hero, W, 390, 370, 0, @"artist square motion 95%");
    [motion showFile:nil];
    [NSFileManager.defaultManager removeItemAtURL:movieURL error:nil];

    // 5. Native 9.2.2 collapse (text and JAY-Z +131 logo heights) with HeaderContainer elevated above siblings
    // (zPosition = 1 as Spotify's sticky bar uses): hero transitions in lockstep with info so neither name nor
    // logo is occluded at +100/+200/+260, full collapse restores tabs to native y, and return to rest is exact.
    UIView *titleMark = nil;
    for (UIView *sub in info.subviews) {
        if ([sub.accessibilityIdentifier isEqualToString:@"stub-title-mark"]) titleMark = sub;
    }
    HARNESS_CHECK(titleMark);
    container.layer.zPosition = 1;
    for (NSNumber *modeContentH in @[@118, @151]) {
        info.tag = modeContentH.integerValue;
        CGFloat modeTotal = 390 + 8 + modeContentH.doubleValue + SGRHeaderInfoBottom;
        CGFloat modeExtra = modeTotal - nativeH;
        NSString *modeName = modeContentH.integerValue >= 145 ? @"logo(+131)" : @"text(+98)";
        relayout(0);
        [info layoutIfNeeded];
        CGRect restHero = hero.frame, restInfo = info.frame, restTabs = tabs.frame;
        checkTitleUnoccluded(stack, hero, titleMark, 0, [modeName stringByAppendingString:@" rest"]);

        for (int cycle = 0; cycle < 2; cycle++) {
            for (NSNumber *step in @[@100, @200, @260]) {
                CGFloat scrollY = step.doubleValue;
                relayout(scrollY);
                [info layoutIfNeeded];
                HARNESS_CHECK(fabs(element.frame.origin.y - scrollY) < 0.5 &&
                              fabs(element.bounds.size.height - (nativeH - scrollY)) < 0.5);
                CGFloat expectedMidShift = round(modeExtra * (1.0 - scrollY / (nativeH - 100.0)));
                HARNESS_CHECK(fabs(tabs.transform.ty - expectedMidShift) < 0.5);
                HARNESS_CHECK(fabs(CGRectGetMaxY(info.frame) - CGRectGetMinY(tabs.frame)) < 0.5);
                HARNESS_CHECK(info.alpha > 0.3 && info.alpha <= 1.0);
                checkTitleUnoccluded(stack, hero, titleMark, scrollY, modeName);
            }

            relayout(nativeH - 100);
            [info layoutIfNeeded];
            HARNESS_CHECK(fabs(element.bounds.size.height - 100) < 0.5);
            HARNESS_CHECK(CGAffineTransformIsIdentity(tabs.transform));
            HARNESS_CHECK(fabs(CGRectGetMinY(tabs.frame) - nativeH) < 0.5);
            HARNESS_CHECK(info.alpha == 0);

            relayout(0);
            [info layoutIfNeeded];
            HARNESS_CHECK(CGRectEqualToRect(hero.frame, restHero));
            HARNESS_CHECK(CGRectEqualToRect(info.frame, restInfo));
            HARNESS_CHECK(CGRectEqualToRect(tabs.frame, restTabs));
            HARNESS_CHECK(fabs(tabs.transform.ty - modeExtra) < 0.5 && info.alpha == 1);
            CGPoint restoredPlay = [stack convertPoint:CGPointMake(CGRectGetMidX(playHit.frame), CGRectGetMidY(playHit.frame)) fromView:info];
            HARNESS_CHECK(restoredPlay.y > nativeH && [stack hitTest:restoredPlay withEvent:nil] == playHit);
            checkLowerBandChannel(hero, W, 390, 350, 2, [modeName stringByAppendingString:@" returned still 89%"]);
        }
    }
    info.tag = 132;
    relayout(0);
    [info layoutIfNeeded];

    // 6. Taller logo/content, Dynamic Type nativeH change, width resize, and landscape 844x390 lower detail + usability.
    info.tag = 164; // +32pt content height (e.g. tall logo)
    relayout(0);
    HARNESS_CHECK(hero.restHeight == 390 && fabs(tabs.transform.ty - (expectedExtra + 32)) < 0.5);
    info.tag = 132;
    currentNativeH = 472; // Dynamic Type grows native full height
    relayout(0);
    HARNESS_CHECK(hero.restHeight == 390 && fabs(tabs.transform.ty - (expectedTotal - 472)) < 0.5);
    currentNativeH = 432;
    currentW = 430; // wider phone
    relayout(0);
    HARNESS_CHECK(hero.restHeight == 430 && fabs(tabs.transform.ty - (430 + 8 + 132 + 14 - 432)) < 0.5);

    // Landscape 844x390 (compact height): hero stays capped at 234pt so controls & list remain reachable,
    // while 1:1 square still and advancing motion fit to hero height (centered 234x234) so lower quarter is visible.
    currentW = 844; currentPageH = 390; currentNativeH = 260;
    relayout(0);
    [hero layoutIfNeeded];
    [info layoutIfNeeded];
    CGFloat landArt = 234;
    CGFloat landTotal = landArt + 8 + 132 + SGRHeaderInfoBottom; // 388 <= 390
    CGFloat landExtra = landTotal - currentNativeH; // 128
    CGRect expectedLandMedia = CGRectMake(round((844 - landArt) / 2), 0, landArt, landArt); // (305, 0, 234, 234)
    UIImageView *heroPicture = [hero valueForKey:@"picture"];
    HARNESS_CHECK(hero.restHeight == landArt && CGRectGetMaxY(hero.frame) == landArt && hero.dissolveHeight == 32);
    HARNESS_CHECK(CGRectEqualToRect(heroPicture.frame, expectedLandMedia) && CGRectEqualToRect(motion.frame, expectedLandMedia));
    HARNESS_CHECK(fabs(tabs.transform.ty - landExtra) < 0.5);
    CGPoint landPlayPoint = [stack convertPoint:CGPointMake(CGRectGetMidX(playHit.frame), CGRectGetMidY(playHit.frame)) fromView:info];
    HARNESS_CHECK(landPlayPoint.y > landArt && landPlayPoint.y < currentPageH && [stack hitTest:landPlayPoint withEvent:nil] == playHit);
    // Landscape square still: 83% (y=195) and 91% (y=212) inside centered square stay bright blue, strokes at 89% (y=208) sharp.
    checkLowerBandChannelAt(hero, 844, landArt, 305 + 24, 195, 2, @"landscape square still 83%");
    checkLowerBandChannelAt(hero, 844, landArt, 305 + 24, 212, 2, @"landscape square still 91%");
    checkLowerStrokesSharpIn(hero, 844, landArt, 305 + 75, 305 + 160, 208, 100, @"landscape square still strokes 89%");
    // Landscape advancing square motion: real H.264 red lower band visible at 83% and 91% inside centered 234x234.
    NSURL *landMovie = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"artist-land-%@.mp4", NSUUID.UUID.UUIDString]]];
    writeSquareMotionMovie(landMovie);
    [motion showFile:landMovie];
    SGRHeaderClip *landClip = [motion valueForKey:@"clip"];
    HARNESS_CHECK(landClip);
    [landClip updateVisible:YES active:YES mayPlay:YES];
    HARNESS_AWAIT([landClip valueForKey:@"player"] && [landClip valueForKey:@"output"] && [landClip valueForKey:@"video"]);
    AVQueuePlayer *landPlayer = [landClip valueForKey:@"player"];
    AVPlayerItemVideoOutput *landOutput = [landClip valueForKey:@"output"];
    AVPlayerLayer *landVideo = [landClip valueForKey:@"video"];
    HARNESS_CHECK(CGRectEqualToRect(landVideo.frame, CGRectMake(0, 0, landArt, landArt)));
    [landPlayer play];
    HARNESS_AWAIT(landPlayer.rate > 0 && CMTimeGetSeconds(landPlayer.currentTime) >= 0.25 &&
                  [landOutput hasNewPixelBufferForItemTime:landPlayer.currentItem.currentTime]);
    landVideo.opacity = 1;
    landClip.layer.opacity = 1;
    [landClip updateVisible:NO active:YES mayPlay:YES];
    HARNESS_CHECK(landClip.layer.contents != nil);
    checkLowerBandChannelAt(hero, 844, landArt, 305 + 24, 195, 0, @"landscape square motion 83%");
    checkLowerBandChannelAt(hero, 844, landArt, 305 + 24, 212, 0, @"landscape square motion 91%");
    [motion showFile:nil];
    [NSFileManager.defaultManager removeItemAtURL:landMovie error:nil];
    // Landscape collapse restores tabs transform to identity and returns cleanly to portrait.
    relayout(currentNativeH - 100);
    HARNESS_CHECK(CGAffineTransformIsIdentity(tabs.transform) && info.alpha == 0);
    currentW = 390; currentPageH = 844; currentNativeH = 432;
    relayout(0);
    [hero layoutIfNeeded];
    HARNESS_CHECK(hero.restHeight == 390 && fabs(tabs.transform.ty - expectedExtra) < 0.5);
    HARNESS_CHECK(CGRectEqualToRect(heroPicture.frame, CGRectMake(0, 0, 390, 390)) && CGRectEqualToRect(motion.frame, CGRectMake(0, 0, 390, 390)));

    // 7. Detach unmounts info & restores tabs immediately; a detached header reused elsewhere never tears down its replacement.
    [header removeFromSuperview];
    HARNESS_CHECK(CGAffineTransformIsIdentity(tabs.transform) && info.superview == nil);

    UIView *replacement = makeArtistImageHeader(W, nativeH, @"JAY-Z", lowerDetailSquareStill());
    pinHeaderInElement(replacement, element);
    [element setNeedsLayout]; [element layoutIfNeeded];
    [replacement setNeedsLayout]; [replacement layoutIfNeeded];
    HARNESS_CHECK(info.superview == stack && fabs(tabs.transform.ty - expectedExtra) < 0.5);

    // Reuse the detached old header in a second artist page/container; replacement's live info & tabs shift must stay intact.
    UIView *otherPage = [[_TtC32CreativeWorkPlatform_TemplateKit12TemplateView alloc] initWithFrame:CGRectMake(0, 0, W, H)];
    otherPage.accessibilityIdentifier = @"creator-page";
    UIView *otherStack = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, nativeH + H)];
    [otherPage addSubview:otherStack];
    UIView *otherContainer = [[MockTemplateKitHeaderContainer alloc] initWithFrame:CGRectMake(0, 0, W, nativeH)];
    [otherStack addSubview:otherContainer];
    UIView *otherTabs = [[UIView alloc] initWithFrame:CGRectMake(0, nativeH, W, H)];
    otherTabs.accessibilityIdentifier = @"PCFFTabLayoutViewController.tabsViewAccessibilityID";
    [otherStack addSubview:otherTabs];
    UIView *otherElement = [[UIView alloc] initWithFrame:otherContainer.bounds];
    [otherContainer addSubview:otherElement];
    pinHeaderInElement(header, otherElement);
    [otherElement setNeedsLayout]; [otherElement layoutIfNeeded];
    [header setNeedsLayout]; [header layoutIfNeeded];
    HARNESS_CHECK(info.superview == stack && fabs(tabs.transform.ty - expectedExtra) < 0.5);
    HARNESS_CHECK(fabs(otherTabs.transform.ty - expectedExtra) < 0.5);

    // Also verify replace-before-detach: old header detaching after replacement already owns container never tears down replacement.
    [header removeFromSuperview];
    HARNESS_CHECK(CGAffineTransformIsIdentity(otherTabs.transform));
    pinHeaderInElement(header, element);
    [element setNeedsLayout]; [element layoutIfNeeded];
    [header setNeedsLayout]; [header layoutIfNeeded];
    [replacement setNeedsLayout]; [replacement layoutIfNeeded]; // replacement reclaims ownership of container
    [header removeFromSuperview]; // old header detaches while replacement owns container
    HARNESS_CHECK(info.superview == stack && fabs(tabs.transform.ty - expectedExtra) < 0.5);
    pinHeaderInElement(header, otherElement);
    [otherElement setNeedsLayout]; [otherElement layoutIfNeeded];
    [header setNeedsLayout]; [header layoutIfNeeded];
    HARNESS_CHECK(info.superview == stack && fabs(tabs.transform.ty - expectedExtra) < 0.5);
    [header removeFromSuperview];

    // Leaving artist page on the active replacement tears down stack-hosted info and tabs transform cleanly.
    page.accessibilityIdentifier = @"other-page";
    [replacement setNeedsLayout]; [replacement layoutIfNeeded];
    HARNESS_CHECK(CGAffineTransformIsIdentity(tabs.transform) && info.superview == nil);

    // 8. Fallback without tabs sibling keeps info inside HeaderContainer cleanly.
    page.accessibilityIdentifier = @"creator-page";
    [tabs removeFromSuperview];
    [replacement removeFromSuperview];
    pinHeaderInElement(header, element);
    relayout(0);
    HARNESS_CHECK(info.superview == container && hero.restHeight > 0 && hero.dissolveHeight == 32);

    NSLog(@"[harness] PASS artist layout: portrait & landscape square still/motion lower detail, 9.2.2 stack collapse/restore, hit-test, resize & replacement-safe teardown");
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        NSString *mode = argc > 1 ? @(argv[1]) : @"";
        if ([mode isEqualToString:@"layout"]) {
            checkLayout();
            return 0;
        }
        if ([mode isEqualToString:@"off"]) {
            HARNESS_CHECK(argc > 3);
            Page p = makePage(fixtureNamed(@(argv[2])));
            // The field's own colour from the photo, then time for anything else to land.
            HARNESS_AWAIT(![fieldOf(p).fieldColor isEqual:SGRNeutralField()]);
            HARNESS_CHECK(visionPasses == 0);
#ifdef PHOTO_READ
            HARNESS_CHECK(fieldOf(p).overrideColor == nil);
#endif
            writeShots(p, argv[3], argv[2], @"off");
            NSLog(@"[harness] PASS setting off (%s): nothing read, no colour given", argv[2]);
            return 0;
        }
#ifdef PHOTO_READ
        if ([mode isEqualToString:@"on"]) {
            HARNESS_CHECK(argc > 3);
            NSString *name = @(argv[2]);
            UIImage *photo = fixtureNamed(name);
            Page p = makePage(photo);
            HARNESS_AWAIT(settled(p));
            if (visionPasses != 1) HARNESS_FAIL(@"%@: %lu Vision passes, not 1", name, (unsigned long)visionPasses);
            if (!CGRectEqualToRect(pictureOf(p).frame, p.hero.bounds)) HARNESS_FAIL(@"%@: the photo does not fill the hero", name);
            checkColour(p, photo, name);
            writeShots(p, argv[3], argv[2], @"on");
            NSLog(@"[harness] PASS %@: one read, the page in the colour picked, the photo as it is drawn off", name);
            return 0;
        }
        if ([mode isEqualToString:@"swap"]) {
            UIImage *first = largeFacePhoto(), *second = noFacePhoto();
            NSMutableArray<UIColor *> *shown = [NSMutableArray array];
            [NSNotificationCenter.defaultCenter addObserverForName:SGRFieldColorDidChangeNotification object:nil queue:nil
                                                        usingBlock:^(NSNotification *note) { [shown addObject:note.userInfo[@"color"]]; }];
            // The first photo's read held in Vision until the second photo is shown; the second's held until the
            // first's has had time to land.
            visionHolds[0] = dispatch_semaphore_create(0);
            visionHolds[1] = dispatch_semaphore_create(0);
            Page p = makePage(first);
            p.source.image = second;
            observed(p.source);
            HARNESS_CHECK(pictureOf(p).image == second);
            dispatch_semaphore_signal(visionHolds[0]);
            // Both reads use the same serial queue: its first completion was
            // enqueued on main before the second pass announced entry there.
            HARNESS_AWAIT(secondPassEntered);
            if ([p.hero valueForKey:@"_photoReading"] || fieldOf(p).overrideColor)
                HARNESS_FAIL(@"stale completion: the replaced photo's read landed on the hero");
            dispatch_semaphore_signal(visionHolds[1]);
            HARNESS_AWAIT(settled(p));
            HARNESS_CHECK(pictureOf(p).image == second && visionPasses == 2);
            UIColor *firstColour = SGRPhotoPageColor(readingOf(first), paletteColour(first));
            for (UIColor *colour in shown) {
                if (sameColour(colour, firstColour)) HARNESS_FAIL(@"stale completion: the replaced photo's colour reached the page");
            }
            checkColour(p, second, @"swap");
            NSLog(@"[harness] PASS stale completion: the replaced photo's read and colour never reached the page");
            return 0;
        }
        if ([mode isEqualToString:@"source"]) {
            UIImage *spotify = noFacePhoto(), *apple = largeFacePhoto();
            UIColor *appleColour = SGRPhotoPageColor(readingOf(apple), paletteColour(apple));
            NSUInteger passes = visionPasses;
            NSMutableArray<UIColor *> *shown = [NSMutableArray array];
            [NSNotificationCenter.defaultCenter addObserverForName:SGRFieldColorDidChangeNotification object:nil queue:nil
                                                        usingBlock:^(NSNotification *note) { [shown addObject:note.userInfo[@"color"]]; }];
            Page p = makePage(spotify);
            UIView *header = [UIView new], *more = [UIView new];
            [p.page addSubview:header];
            [header addSubview:more];
            more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-first";
            for (NSString *title in @[@"After Hours", @"Starboy"]) {
                UIView *row = [UIView new];
                row.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI_Loaded";
                UILabel *label = [UILabel new], *subtitle = [UILabel new];
                label.accessibilityIdentifier = @"EncoreConsumerMobile.View.Granular.Title";
                label.text = title;
                subtitle.accessibilityIdentifier = @"RetrievalRowElementUI.Subtitle.Label";
                subtitle.text = @"Album • 2020";
                [row addSubview:label];
                [row addSubview:subtitle];
                [p.page addSubview:row];
            }
            [p.hero updateAppleArtwork:header name:@"Fixture Artist"];
            if (!appleDone) HARNESS_FAIL(@"source: Apple Music's photo was never asked for");
            // Apple Music's photo lands, and before its read is in the page is another artist's: back to Spotify's photo.
            appleDone(apple, nil, SGMotionArtistArtworkFinished);
            HARNESS_CHECK(pictureOf(p).image == apple);
            more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-second";
            [p.hero updateAppleArtwork:header name:@"Another Artist"];
            HARNESS_CHECK(pictureOf(p).image == spotify);
            HARNESS_AWAIT(settled(p));
            for (UIColor *colour in shown) {
                if (sameColour(colour, appleColour)) HARNESS_FAIL(@"source change: Apple Music's photo's colour reached the page");
            }
            checkColour(p, spotify, @"source");
            // Spotify's photo read once though shown twice; Apple's read before the harness asked (its own read).
            if (visionPasses != passes + 1) HARNESS_FAIL(@"source: %lu Vision passes for Spotify's photo shown twice", (unsigned long)(visionPasses - passes));
            NSLog(@"[harness] PASS source change: Apple Music's photo replaced mid read by Spotify's; only Spotify's reached the page");
            return 0;
        }
#endif
        HARNESS_FAIL(@"unknown mode %@", mode);
    }
}
