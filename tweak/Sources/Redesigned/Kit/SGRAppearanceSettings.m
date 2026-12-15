#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "SGRAccent.h"
#import "SGRGlass.h"
#import "SGRRefinements.h"
#import "SGRHeaderInfo.h"
#import "SGRHeroVeil.h"
#import "SGRPlayingBarsView.h"
#import "SGRAnimatedCovers.h"
#import "Redesigned/Navigation/PageZoom.h"
#import "Redesigned/Album/SGRCoverBeside.h"

// The preset is read off the color stored, so the hooks keep the one key they read and a color set before
// presets existed stays in effect: Apple Music's red reads as Apple Music, Spotify's own (-1) as Spotify, and
// any other color as Custom, the redesign's own green when nothing is stored among them. The custom color
// is put aside while a preset is in place, so Custom brings it back.
static NSArray<NSString *> *presets(void) {
    return @[@"Spotify", @"Apple Music", SGL(@"settings.appearance.accent.choice.custom", @"Custom")];
}

static NSInteger preset(void) {
    NSInteger rgb = SGInt(SGRKeyAccent, SGRDefaultAccent);
    if (rgb < 0 || rgb > 0xFFFFFF) return 0;
    return rgb == SGAppleMusicRed ? 1 : 2;
}

static void choosePreset(NSInteger index) {
    if (preset() == 2) SGSetInt(SGRKeyAccentCustom, SGRPickedAccentRGB());
    NSInteger custom = SGInt(SGRKeyAccentCustom, SGRDefaultAccent);
    if (custom < 0 || custom > 0xFFFFFF) custom = SGRDefaultAccent;
    SGSetInt(SGRKeyAccent, index == 0 ? -1 : index == 1 ? SGAppleMusicRed : custom);
    SGRAccentPreferencesChanged();
}

// A color from the sheet, a swatch's or the picker's: Custom, and first among the recent colors when it is another.
static void chooseColor(NSInteger rgb) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSArray<NSNumber *> *recent = SGRAccentRecentFrom([store objectForKey:SGRKeyAccentRecent]);
    [store setObject:SGRAccentRecentAdding(recent, rgb, SGRPickedAccentRGB()) forKey:SGRKeyAccentRecent];
    SGSetInt(SGRKeyAccent, rgb);
    SGSetInt(SGRKeyAccentCustom, rgb);
    SGRAccentPreferencesChanged();
}

// The redesign's rows of the Appearance page (App/Pages.m): the preset from a menu, then the color in effect,
// which opens the sheet of recent colors and the picker; a color stored from there is Custom. AMOLED has no row:
// the redesign is always black.
NSArray<SGModSection *> *SGRAppearanceSections(void) {
    NSArray *modes = @[SGL(@"settings.appearance.accent.mode.picked", @"Picked"),
                       SGL(@"settings.appearance.accent.mode.automatic", @"Automatic")];
    SGModRow *mode = SGMenuRow(SGL(@"settings.appearance.accent.mode.title", @"Accent source"), modes,
        ^NSString *{ return modes[SGFlag(SGRKeyAccentAuto, NO) ? 1 : 0]; },
        ^(NSInteger index) { SGSetEnabled(SGRKeyAccentAuto, index == 1); SGRAccentPreferencesChanged(); });
    mode.subtitle = SGL(@"settings.appearance.accent.mode.subtitle", @"Automatic follows the page in front, then the playing cover. Picked restores your color");
    NSArray *badgeStyles = @[SGL(@"settings.appearance.explicit_badge.spotify", @"Spotify's"),
                             SGL(@"settings.appearance.explicit_badge.e", @"E"),
                             SGL(@"settings.appearance.explicit_badge.19", @"19"),
                             SGL(@"settings.appearance.explicit_badge.hidden", @"Hidden")];
    SGModRow *explicit = SGMenuRow(SGL(@"settings.appearance.explicit_badge.title", @"Explicit badge"), badgeStyles,
        ^NSString *{ return badgeStyles[SGRExplicitBadgeStyleNow()]; },
        ^(NSInteger index) { SGSetInt(SGRKeyExplicitBadgeStyle, index); SGRRefreshExplicitBadges(); });
    explicit.subtitle = SGL(@"settings.appearance.explicit_badge.subtitle", @"How explicit marks appear in Redesign, without changing content restrictions or VoiceOver");
    SGModRow *menu = SGMenuRow(SGL(@"settings.appearance.accent_preset.title", @"Accent color preset"), presets(), ^NSString *{ return presets()[(NSUInteger)preset()]; },
                               ^(NSInteger index) { choosePreset(index); });
    SGModRow *colour = SGStatActionRow(SGL(@"settings.appearance.accent_color.title", @"Accent color"), nil, ^NSString *{ return [NSString stringWithFormat:@"#%06lX", (long)SGRPickedAccentRGB()]; }, ^{
        SGRPickAccent(SGL(@"settings.appearance.accent_picker.title", @"Accent color"), SGRPickedAccentRGB(),
                      SGRAccentRecentFrom([NSUserDefaults.standardUserDefaults objectForKey:SGRKeyAccentRecent]), ^(NSInteger rgb) { chooseColor(rgb); });
    });
    colour.swatch = ^UIColor *{ return SGColorRGB(SGRPickedAccentRGB()); };
    // The glass of the redesign's buttons (Kit/SGRGlass.h), read at launch; the menus show what is stored.
    NSArray *materials = @[SGL(@"settings.appearance.glass_material.regular", @"Regular"),
                           SGL(@"settings.appearance.glass_material.clear", @"Clear")];
    SGModRow *material = SGMenuRow(SGL(@"settings.appearance.glass_material.title", @"Glass material"), materials,
        ^NSString *{ return materials[(NSUInteger)SGRStoredGlassMaterial()]; },
        ^(NSInteger index) { SGSetInt(SGRKeyGlassMaterial, index); });
    material.subtitle = SGL(@"settings.appearance.glass_material.subtitle", @"Clear lets more of what is behind the buttons through. On iOS 26");
    NSArray *tints = @[SGL(@"settings.appearance.glass_tint.none", @"None"),
                       SGL(@"settings.appearance.glass_tint.light", @"Light"),
                       SGL(@"settings.appearance.glass_tint.dark", @"Dark")];
    BOOL systemGlass = SGRedesignAvailable();
    if (systemGlass) tints = [tints arrayByAddingObject:SGL(@"settings.appearance.glass_tint.accent", @"Accent")];
    SGModRow *tint = SGMenuRow(SGL(@"settings.appearance.glass_tint.title", @"Glass tint"), tints,
        ^NSString *{ return tints[(NSUInteger)SGRStoredGlassTint()]; },
        ^(NSInteger index) { SGSetInt(SGRKeyGlassTint, index); });
<<<<<<< HEAD
    tint.subtitle = SGL(@"settings.appearance.glass_tint.subtitle", @"A light or dark shade in the glass. On iOS 26");
=======
    tint.subtitle = systemGlass ? SGL(@"settings.appearance.glass_tint.system_subtitle", @"Tint the glass with a light shade, a dark shade, or 20% of your accent color.")
                                : SGL(@"settings.appearance.glass_tint.subtitle", @"Add a light or dark shade to system or Legacy Liquid Glass.");
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
    SGModRow *touch = SGSwitchRow(SGL(@"settings.appearance.glass_touch.title", @"Glass touch response"),
        SGL(@"settings.appearance.glass_touch.subtitle", @"The glass gives under your finger. Its button works either way"), SGRKeyGlassInteractive);
    // Saved mark took Plain checkmark's place: nothing stored keeps that switch's choice (SGRSavedMarkFrom), and a pick
    // stores only Saved mark's own key.
    NSArray *marks = @[SGL(@"settings.appearance.saved_mark.spotify", @"Spotify's"),
                       SGL(@"settings.appearance.saved_mark.plain_checkmark", @"Plain checkmark"),
                       SGL(@"settings.appearance.saved_mark.dot", @"Dot")];
    SGModRow *mark = SGMenuRow(SGL(@"settings.appearance.saved_mark.title", @"Saved mark"), marks,
        ^NSString *{ return marks[(NSUInteger)SGRSavedMarkFrom(SGInt(SGRKeySavedMark, -1), SGHidden(SGRKeyPlainCheck))]; },
        ^(NSInteger index) { SGSetInt(SGRKeySavedMark, index); });
    mark.subtitle = SGL(@"settings.appearance.saved_mark.subtitle", @"How a saved song shows: Spotify's circled tick, or a tick or a dot in the accent");
    SGModSection *accent = SGSection(SGL(@"settings.appearance.accent.header", @"Accent"), @[
        SGWithSymbol(SGSearchIdentified(mode, SGRKeyAccentAuto), @"paintbrush"),
        SGWithSymbol(SGSearchIdentified(menu, @"menu.redesigned.accentPreset"), @"paintpalette"),
        SGWithSymbol(SGSearchIdentified(colour, SGRKeyAccent), @"eyedropper"),
    ]);
    NSMutableArray *sections = [NSMutableArray arrayWithObject:accent];
<<<<<<< HEAD
    if (SGRedesignAvailable()) [sections addObject:SGSection(SGL(@"settings.appearance.glass.header", @"Glass"), @[
=======
    NSMutableArray *glass = [NSMutableArray array];
    BOOL choices = systemGlass;
    if (!choices) {
        NSString *title = SGL(@"settings.appearance.legacy_glass.title", @"Legacy Liquid Glass");
        BOOL running = SGRedesignedUI();
        BOOL capable = running && SGLegacyGlassAvailable();
        SGModRow *row;
        if (running && !capable) {
            row = SGStatActionRow(title, SGL(@"settings.appearance.legacy_glass.unavailable", @"Unavailable on this device. Buttons use a dark blur instead."), nil, nil);
        } else {
            NSString *hint = running ? SGL(@"settings.appearance.legacy_glass.subtitle", @"Approximate Liquid Glass on this version of iOS. Off uses a dark blur.")
                                     : SGL(@"settings.appearance.legacy_glass.pending", @"Restart in Redesigned UI to check device support.");
            row = SGOptionRow(title, hint, SGKeyLegacyGlass);
            row.changed = ^(BOOL on) { SGOfferRestart(SGL(@"settings.appearance.legacy_glass.restart", @"Restart Spotify to apply the glass setting.")); };
        }
        [glass addObject:SGWithSymbol(row, @"square.stack.3d.up")];
        choices = capable;
    }
    if (choices) [glass addObjectsFromArray:@[
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
        SGWithSymbol(SGSearchIdentified(material, SGRKeyGlassMaterial), @"cube.transparent"),
        SGWithSymbol(SGSearchIdentified(tint, SGRKeyGlassTint), @"circle.lefthalf.filled"),
        SGWithSymbol(touch, @"hand.tap"),
    ])];
    SGModRow *beside = SGSwitchRow(SGL(@"settings.pages.cover_beside", @"Cover beside the title"),
        SGL(@"settings.pages.cover_beside.subtitle", @"Albums and playlists in wide iPad windows. Applies immediately."), SGRKeyCoverBeside);
    beside.visible = ^BOOL { return UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad; };
    SGModRow *bars = SGOptionRow(SGL(@"settings.appearance.playing_bars.title", @"Playing bars in lists"),
        SGL(@"settings.appearance.playing_bars.subtitle", @"Mark the current track with animated bars in queues, playlists, artist pages and albums"), SGRKeyPlayingBars);
    bars.changed = ^(BOOL on) {
        dispatch_block_t refresh = ^{
            [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayingBarsDidChangeNotification object:nil];
        };
        if (NSThread.isMainThread) refresh(); else dispatch_async(dispatch_get_main_queue(), refresh);
    };
    SGModRow *moving = SGOptionRow(SGL(@"settings.appearance.animated_covers.title", @"Animate covers in the bar and lists"),
        SGL(@"settings.appearance.animated_covers.subtitle", @"Plays one available cover at a time. Doesn’t download videos."), SGRKeyAnimatedCoversEverywhere);
    moving.changed = ^(BOOL on) {
        [NSNotificationCenter.defaultCenter postNotificationName:SGRExtraCoverPreferencesChanged object:nil];
    };
    [sections addObject:SGSection(SGL(@"settings.appearance.pages.header", @"Pages & badges"), @[
        SGWithSymbol(moving, @"play.rectangle"),
        SGWithSymbol(bars, @"waveform"),
        SGWithSymbol(SGSearchIdentified(mark, SGRKeySavedMark), @"checkmark"),
        SGWithSymbol(SGSearchIdentified(explicit, SGRKeyExplicitBadgeStyle), @"e.square"),
        SGWithSymbol(beside, @"rectangle.split.2x1"),
        // The album, playlist and artist headers (Kit/SGRHeroVeil.h, Kit/SGRHeaderInfo.h), read at launch.
        SGWithSymbol(SGOptionRow(SGL(@"settings.appearance.scroll_veil.title", @"Blur covers on scroll"),
            SGL(@"settings.appearance.scroll_veil.subtitle", @"Album, playlist and artist pictures blur and dim into the page's color as you scroll, and the title is cut off under the top bar"),
            SGRKeyHeroScrollVeil), @"drop.halffull"),
        SGWithSymbol(SGSwitchRow(SGL(@"settings.appearance.scrolled_title.title", @"Page title when scrolled"),
            SGL(@"settings.appearance.scrolled_title.subtitle", @"Show the small title between Back and More on playlists, albums, artists and profiles"),
            SGRKeyPageTitleWhenScrolled), @"textformat"),
        SGWithSymbol(SGOptionRow(SGL(@"settings.appearance.page_zoom.title", @"Open pages from their artwork"),
            SGL(@"settings.appearance.page_zoom.subtitle", @"Albums and playlists grow from the cover you tap and return to it when you go back. Restart to apply"),
            SGRKeyPageZoom), @"arrow.up.left.and.arrow.down.right"),
        SGWithSymbol(SGSwitchRow(SGL(@"settings.appearance.play_page_color.title", @"Play in the page's color"),
            SGL(@"settings.appearance.play_page_color.subtitle", @"The Play button's symbol and word take the page's color. Off, they take the accent color"),
            SGRKeyPlayInPageColour), @"play.fill"),
        // Round artist Play lives on the Artists page with its cut-out (Artist/ArtistSettings.m).
    ])];
    return sections;
}
