// Catalyst has no Files sheet. Hold its presentation relationship until the test releases it.
#import <objc/runtime.h>
@interface FontTestView : UIView
@property BOOL attached;
@end
@implementation FontTestView
- (UIWindow *)window { return self.attached ? (UIWindow *)(id)self : nil; }
@end
@interface FontTestPresenter : UIViewController
@property (nonatomic, strong) UIDocumentPickerViewController *sheet;
@property (nonatomic, strong) UIAlertController *result;
@property BOOL delayPresentation;
@property (nonatomic, copy) dispatch_block_t attach;
@end
@implementation FontTestPresenter
- (UIViewController *)presentedViewController { return self.sheet; }
- (void)presentViewController:(UIViewController *)modal animated:(BOOL)animated completion:(dispatch_block_t)completion {
    if ([modal isKindOfClass:UIDocumentPickerViewController.class]) {
        if (self.delayPresentation) {
            __weak FontTestPresenter *owner = self;
            self.attach = ^{
                owner.sheet = (id)modal;
                completion();
            };
            return;
        }
        self.sheet = (id)modal;
    }
    else {
        HARNESS_CHECK(!self.sheet && self.view.window);
        self.result = (id)modal;
    }
    if (completion) completion();
}
@end

static void waitForPicker(BOOL (^event)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:6];
    while (!event() && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    HARNESS_CHECK(event());
}

void harnessPickerSequence(void) {
    NSCountedSet *dismissals = [NSCountedSet new];
    Method dismiss = class_getInstanceMethod(UIDocumentPickerViewController.class, @selector(dismissViewControllerAnimated:completion:));
    IMP record = imp_implementationWithBlock(^(UIDocumentPickerViewController *sheet, BOOL animated, dispatch_block_t completion) {
        HARNESS_CHECK([sheet isKindOfClass:UIDocumentPickerViewController.class]);
        [dismissals addObject:sheet];
        if (completion) completion();
    });
    IMP original = method_setImplementation(dismiss, record);
    FontTestPresenter *owner = [FontTestPresenter new];
    FontTestView *view = [FontTestView new];
    owner.view = view;
    view.attached = YES;
    testPresenter = owner;
    __block BOOL finished = NO;
    [SGFontPicker pick:^{ finished = YES; }];
    UIDocumentPickerViewController *sheet = owner.sheet;
    HARNESS_CHECK(sheet && sheet.documentPickerMode == UIDocumentPickerModeImport);
    view.attached = NO;
    [sheet.delegate documentPicker:sheet didPickDocumentsAtURLs:@[[NSURL URLWithString:@"invalid:font"]]];
    __block BOOL read = NO;
    dispatch_async(registrationQueue(), ^{
        dispatch_async(dispatch_get_main_queue(), ^{ read = YES; });
    });
    waitForPicker(^BOOL { return read; });
    HARNESS_CHECK([dismissals countForObject:sheet] == 1);
    HARNESS_CHECK(!owner.result && !finished);
    owner.sheet = nil;
    view.attached = YES;
    waitForPicker(^BOOL { return finished; });
    HARNESS_CHECK([owner.result isKindOfClass:UIAlertController.class]);

    owner.result = nil;
    finished = NO;
    [SGFontPicker pick:^{ finished = YES; }];
    sheet = owner.sheet;
    HARNESS_CHECK(sheet);
    [sheet.delegate documentPicker:sheet didPickDocumentsAtURLs:@[]];
    HARNESS_CHECK([dismissals countForObject:sheet] == 1 && !finished);
    owner.sheet = nil;
    waitForPicker(^BOOL { return finished; });
    HARNESS_CHECK(!owner.result);

    owner.delayPresentation = YES;
    finished = NO;
    [SGFontPicker pick:^{ finished = YES; }];
    HARNESS_CHECK(owner.attach && !finished);
    waitForPicker(^BOOL { return finished; });
    FontTestPresenter *next = [FontTestPresenter new];
    FontTestView *nextView = [FontTestView new];
    next.view = nextView;
    nextView.attached = YES;
    testPresenter = next;
    __block BOOL nextFinished = NO;
    [SGFontPicker pick:^{ nextFinished = YES; }];
    HARNESS_CHECK(next.sheet);
    owner.attach();
    owner.attach = nil;
    HARNESS_CHECK([dismissals countForObject:owner.sheet] == 1);
    HARNESS_CHECK(!nextFinished && ![dismissals countForObject:next.sheet]);
    [next.sheet.delegate documentPickerWasCancelled:next.sheet];
    HARNESS_CHECK(nextFinished);
    method_setImplementation(dismiss, original);
    imp_removeBlock(record);
    testPresenter = nil;
    puts("PASS font result waits for picker dismissal");
}
