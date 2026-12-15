// The production PiP renderer resolves fonts through the existing app facilities. This mock
// has system fonts, but no imported files, downloaded library or localization bundle.
#import <UIKit/UIKit.h>
#import "Shared/Fonts/Fonts.h"
#import "Shared/Fonts/FontLibrary.h"

NSString *SGL(NSString *key, NSString *english) { return english; }
SGAppFont SGAppFontChosen(void) { return SGAppFontSystem; }
NSArray<NSString *> *SGAppFontFamilies(void) { return @[]; }
NSString *SGRegisterCustomFont(void) { return nil; }
NSArray<SGLibraryFont *> *SGFontLibrary(void) { return @[]; }
BOOL SGFontLibraryInstalled(NSString *identifier) { return NO; }
NSString *SGRegisteredCustomFont(void) { return nil; }
void SGRegisterCustomFontAsync(void) {}
NSString *SGFontLibraryRegisteredFamily(NSString *identifier) { return nil; }
void SGFontLibraryRegisterAsync(NSString *identifier, void (^done)(NSString *family)) {}
SGLibraryFont *SGFontLibraryFont(NSString *identifier) { return nil; }
