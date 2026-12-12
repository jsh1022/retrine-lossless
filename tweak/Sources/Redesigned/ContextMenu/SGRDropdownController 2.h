#import <UIKit/UIKit.h>

#define SGRHomeFilterAnchorID @"retrine.home.filter"
@protocol SGRDropdownSessionSource
@end
typedef void (^SGRMenuProvider)(void (^reply)(NSArray<UIMenuElement *> *elements));
void SGRDropdownCapture(UIDeferredMenuElement *element, SGRMenuProvider provider, BOOL cache);
BOOL SGRDropdownSupports(UIMenu *menu);
BOOL SGRDropdownPresent(UIControl *anchor, UIView *trigger, UIMenu *menu, dispatch_block_t ended);
UIControl *SGRDropdownSource(UIWindow *window);
void SGRDropdownReturnFocus(UIView *trigger);
void SGRDropdownUpdate(UIControl *anchor, UIMenu *menu);
void SGRDropdownInterrupt(UIWindow *window);
