#import "MenuLayout.h"

static NSArray *defaultOrder(void) {
    return @[@"save", @"hide", @"chapters", @"spotify", @"sound", @"audioEffects", @"songCard", @"blockSong",
             @"lyricsPiP", @"queue", @"lyricsSearch", @"lyricsStyle", @"background", @"lyricsSource"];
}

SGRMenuLayout *SGRPlayerMenuLayout(void) {
    NSDictionary *stored = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGRKeyPlayerMenuLayout];
    NSMutableArray *missing = [defaultOrder() mutableCopy];
    NSMutableDictionary *layout = [NSMutableDictionary dictionary];
    for (NSString *section in @[@"main", @"more"]) {
        NSMutableArray *items = [NSMutableArray array];
        NSArray *saved = stored[section];
        if ([saved isKindOfClass:NSArray.class]) {
            for (id item in saved) {
                if (![missing containsObject:item]) continue;
                [items addObject:item];
                [missing removeObject:item];
            }
        }
        layout[section] = items;
    }
    [layout[@"main"] addObjectsFromArray:missing];
    return layout;
}

BOOL SGRPlayerMenuLayoutIsDefault(SGRMenuLayout *layout) {
    return [layout[@"main"] isEqualToArray:defaultOrder()];
}

BOOL SGRShowMenuIcons(void) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:SGRKeyMenuIcons];
    return ![value respondsToSelector:@selector(boolValue)] || [value boolValue];
}
