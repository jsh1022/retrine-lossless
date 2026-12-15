#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "PlanLabel.h"

const NSUInteger SGPlanLabelMaxLength = 64;
const NSInteger SGPlanLabelNoColor = -1;
static const NSInteger kDefaultPickerRGB = 0xFFFFFF;

SGPlanLabelMode SGPlanLabelModeNow(void) {
    NSInteger value = SGInt(SGKeyPlanLabelMode, SGPlanLabelModeDefault);
    if (value < SGPlanLabelModeDefault || value > SGPlanLabelModeHidden) return SGPlanLabelModeDefault;
    return (SGPlanLabelMode)value;
}

void SGPlanLabelSetMode(SGPlanLabelMode mode) {
    if (mode < SGPlanLabelModeDefault || mode > SGPlanLabelModeHidden) mode = SGPlanLabelModeDefault;
    if (mode == SGPlanLabelModeDefault) {
        [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyPlanLabelMode];
        SGPrefsChanged();
    } else {
        SGSetInt(SGKeyPlanLabelMode, mode);
    }
    SGRefreshPlanLabels();
}

static BOOL isC0OrC1Control(unichar ch) {
    return ch <= 0x001F || (ch >= 0x007F && ch <= 0x009F);
}

NSString *SGPlanLabelSanitizedText(id raw) {
    if (![raw isKindOfClass:NSString.class]) return nil;
    NSString *input = (NSString *)raw;
    NSMutableString *clean = [NSMutableString stringWithCapacity:input.length];
    NSCharacterSet *newlines = NSCharacterSet.newlineCharacterSet;
    // Strip only C0/C1 controls (not Unicode Cf format characters such as U+200D ZWJ)
    // so composed emoji sequences and variation selectors survive intact.
    for (NSUInteger i = 0; i < input.length; i++) {
        unichar ch = [input characterAtIndex:i];
        if (ch == '\r' && i + 1 < input.length && [input characterAtIndex:i + 1] == '\n') {
            [clean appendString:@" "];
            i++;
        } else if (ch == '\t' || [newlines characterIsMember:ch]) {
            [clean appendString:@" "];
        } else if (!isC0OrC1Control(ch)) {
            [clean appendFormat:@"%C", ch];
        }
    }
    NSString *trimmed = [clean stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!trimmed.length) return nil;
    if (trimmed.length > SGPlanLabelMaxLength) {
        NSRange range = [trimmed rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, SGPlanLabelMaxLength)];
        if (NSMaxRange(range) > SGPlanLabelMaxLength) {
            NSRange boundary = [trimmed rangeOfComposedCharacterSequenceAtIndex:SGPlanLabelMaxLength - 1];
            if (boundary.location > 0) range = NSMakeRange(0, boundary.location);
        }
        trimmed = [[trimmed substringWithRange:range] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    }
    return trimmed.length ? trimmed : nil;
}

NSString *SGPlanLabelCustomText(void) {
    return SGPlanLabelSanitizedText([NSUserDefaults.standardUserDefaults objectForKey:SGKeyPlanLabelText]);
}

void SGPlanLabelSetCustomText(NSString *text) {
    NSString *clean = SGPlanLabelSanitizedText(text);
    if (clean) {
        [NSUserDefaults.standardUserDefaults setObject:clean forKey:SGKeyPlanLabelText];
    } else {
        [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyPlanLabelText];
    }
    SGPrefsChanged();
    SGRefreshPlanLabels();
}

NSInteger SGPlanLabelCustomColorRGB(void) {
    NSInteger rgb = SGInt(SGKeyPlanLabelColor, SGPlanLabelNoColor);
    if (rgb < 0 || rgb > 0xFFFFFF) return SGPlanLabelNoColor;
    return rgb;
}

void SGPlanLabelSetCustomColorRGB(NSInteger rgb) {
    if (rgb >= 0 && rgb <= 0xFFFFFF) {
        SGSetInt(SGKeyPlanLabelColor, rgb);
    } else {
        [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyPlanLabelColor];
        SGPrefsChanged();
    }
    SGRefreshPlanLabels();
}

BOOL SGPlanLabelIsActive(void) {
    SGPlanLabelMode mode = SGPlanLabelModeNow();
    if (mode == SGPlanLabelModeHidden) return YES;
    if (mode == SGPlanLabelModeCustom) {
        return SGPlanLabelCustomText() != nil || SGPlanLabelCustomColorRGB() != SGPlanLabelNoColor;
    }
    return NO;
}

NSString *SGPlanLabelSummary(void) {
    SGPlanLabelMode mode = SGPlanLabelModeNow();
    if (mode == SGPlanLabelModeDefault) return SGL(@"settings.plan_label.mode.default", @"Default");
    if (mode == SGPlanLabelModeHidden) return SGL(@"settings.plan_label.mode.hidden", @"Hidden");
    NSString *customText = SGPlanLabelCustomText();
    if (customText.length) return customText;
    NSInteger rgb = SGPlanLabelCustomColorRGB();
    if (rgb != SGPlanLabelNoColor) return [NSString stringWithFormat:@"#%06lX", (long)rgb];
    return SGL(@"settings.plan_label.mode.custom", @"Custom");
}

static void promptForCustomText(void (^onSaved)(void)) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.plan_label.text.alert.title", @"Label text")
        message:SGL(@"settings.plan_label.text.alert.message", @"Enter custom text for the plan label, or leave blank to keep Spotify's original text.")
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = SGPlanLabelCustomText() ?: @"";
        field.placeholder = SGL(@"settings.plan_label.text.placeholder", @"e.g. Spotify Premium");
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.autocapitalizationType = UITextAutocapitalizationTypeWords;
        field.keyboardAppearance = UIKeyboardAppearanceDark;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        SGPlanLabelSetCustomText(weakAlert.textFields.firstObject.text);
        if (onSaved) onSaved();
    }]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

UIViewController *SGPlanLabelSettingsPage(void) {
    __block __weak SGModPage *weakPage = nil;
    void (^refreshPage)(void) = ^{
        SGModPage *strongPage = weakPage;
        if (!strongPage || !strongPage.isViewLoaded) return;
        [strongPage refreshVisibility];
        [strongPage tick];
    };

    NSArray<NSString *> *modes = @[
        SGL(@"settings.plan_label.mode.default", @"Default"),
        SGL(@"settings.plan_label.mode.custom", @"Custom"),
        SGL(@"settings.plan_label.mode.hidden", @"Hidden"),
    ];
    SGModRow *modeRow = SGMenuRow(SGL(@"settings.plan_label.mode.title", @"Mode"), modes, ^NSString *{
        return modes[(NSUInteger)SGPlanLabelModeNow()];
    }, ^(NSInteger index) {
        SGPlanLabelSetMode((SGPlanLabelMode)index);
        refreshPage();
    });
    SGSearchIdentified(modeRow, SGKeyPlanLabelMode);
    SGWithSymbol(modeRow, @"slider.horizontal.3");

    SGModRow *textRow = SGStatActionRow(SGL(@"settings.plan_label.text.title", @"Label text"), nil, ^NSString *{
        return SGPlanLabelCustomText() ?: SGL(@"settings.plan_label.value.default", @"Default");
    }, ^{
        promptForCustomText(refreshPage);
    });
    textRow.visible = ^BOOL { return SGPlanLabelModeNow() == SGPlanLabelModeCustom; };
    SGSearchIdentified(textRow, SGKeyPlanLabelText);
    SGWithSymbol(textRow, @"character.cursor.ibeam");

    NSString *colorTitle = SGL(@"settings.plan_label.color.title", @"Label color");
    SGModRow *colorRow = SGStatActionRow(colorTitle, nil, ^NSString *{
        NSInteger rgb = SGPlanLabelCustomColorRGB();
        return rgb == SGPlanLabelNoColor ? SGL(@"settings.plan_label.value.default", @"Default")
                                         : [NSString stringWithFormat:@"#%06lX", (long)rgb];
    }, ^{
        NSInteger initial = SGPlanLabelCustomColorRGB();
        SGPickColor(colorTitle, initial == SGPlanLabelNoColor ? kDefaultPickerRGB : initial, ^(NSInteger rgb) {
            SGPlanLabelSetCustomColorRGB(rgb);
            refreshPage();
        });
    });
    colorRow.swatch = ^UIColor *{
        NSInteger rgb = SGPlanLabelCustomColorRGB();
        return SGColorRGB(rgb == SGPlanLabelNoColor ? kDefaultPickerRGB : rgb);
    };
    colorRow.visible = ^BOOL { return SGPlanLabelModeNow() == SGPlanLabelModeCustom; };
    SGSearchIdentified(colorRow, SGKeyPlanLabelColor);
    SGWithSymbol(colorRow, @"eyedropper");

    SGModRow *resetColorRow = SGActionRow(SGL(@"settings.plan_label.reset_color.title", @"Reset color to default"), nil, ^{
        SGPlanLabelSetCustomColorRGB(SGPlanLabelNoColor);
        refreshPage();
    });
    resetColorRow.visible = ^BOOL {
        return SGPlanLabelModeNow() == SGPlanLabelModeCustom && SGPlanLabelCustomColorRGB() != SGPlanLabelNoColor;
    };
    SGSearchIdentified(resetColorRow, @"action.planLabel.resetColor");
    SGWithSymbol(resetColorRow, @"arrow.counterclockwise");

    SGModPage *page = [[SGModPage alloc] initWithTitle:SGL(@"settings.plan_label.title", @"Plan label")
        intro:SGL(@"settings.plan_label.intro", @"Changes only how your plan name appears in Account settings. Does not change your actual Spotify subscription or features. Applies immediately.")
        sections:@[
            SGSection(SGL(@"settings.plan_label.display.header", @"Display"), @[modeRow]),
            SGNotedSection(SGL(@"settings.plan_label.custom.header", @"Custom appearance"),
                           @[textRow, colorRow, resetColorRow],
                           SGL(@"settings.plan_label.custom.footer", @"Leave text or color set to Default to keep Spotify's original value.")),
        ]
        footer:nil];
    weakPage = page;
    return page;
}

SGModRow *SGPlanLabelRow(void) {
    SGModRow *row = SGPageRow(SGL(@"settings.plan_label.title", @"Plan label"), ^UIViewController *{
        return SGPlanLabelSettingsPage();
    });
    row.subtitle = SGL(@"settings.plan_label.subtitle", @"Customize or hide the plan name in Account settings");
    row.value = ^NSString *{ return SGPlanLabelSummary(); };
    SGWithSymbol(row, @"tag");
    SGSearchIdentified(row, @"page.planLabel");
    SGSearchKeywords(row, SGL(@"settings.search.plan_label.keywords", @"your plan spotify free premium badge label account text color colour hide"));
    return row;
}
