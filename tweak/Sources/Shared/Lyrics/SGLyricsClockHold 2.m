#import "SGLyricsClockHold.h"
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <os/lock.h>
#import <stdatomic.h>

typedef struct {
    void (*setPause)(CADisplayLink *, SEL, BOOL);
    BOOL (*getPause)(CADisplayLink *, SEL);
    void (*invalidate)(CADisplayLink *, SEL);
} SGLyricsClockOps;

@interface SGLyricsClock : NSObject {
@public
    __weak CADisplayLink *link;
    __weak id target;
    const SGLyricsClockOps *ops;
    atomic_bool requested, invalidated;
    BOOL refreshPending, firing, changed;
}
- (void)update;
@end

static char kLyricsClock, kInstalledClass;
static os_unfair_lock sg_clocksLock = OS_UNFAIR_LOCK_INIT;
static NSHashTable<SGLyricsClock *> *sg_clocks;
static atomic_bool sg_appInactive;

static BOOL isLyricsProgressClock(id target, SEL sel) {
    if (!target || sel != @selector(onDisplayLink)) return NO;
    const char *name = class_getName(object_getClass(target));
    return name && strcmp(name, "_TtC22Lyrics_TextElementImpl27UpdateProgressEffectHandler") == 0;
}

static BOOL appInactiveOnMain(void) {
    UIApplication *app = UIApplication.sharedApplication;
    return atomic_load(&sg_appInactive) || (app && app.applicationState != UIApplicationStateActive);
}

static NSArray<SGLyricsClock *> *snapshotClocks(void) {
    os_unfair_lock_lock(&sg_clocksLock);
    NSArray<SGLyricsClock *> *all = sg_clocks.allObjects;
    os_unfair_lock_unlock(&sg_clocksLock);
    return all;
}

static void updateAllClocksOnMain(void) {
    for (SGLyricsClock *c in snapshotClocks()) [c update];
}

static void replaceMethod(Class cls, SEL sel, id block) {
    Method m = class_getInstanceMethod(cls, sel);
    IMP hook = imp_implementationWithBlock(block);
    if (!class_addMethod(cls, sel, hook, method_getTypeEncoding(m))) method_setImplementation(m, hook);
}

@implementation SGLyricsClock
- (void)update {
    if (firing) { changed = YES; return; }
    CADisplayLink *clock = link;
    if (!clock || atomic_load(&invalidated)) return;
    BOOL hold = appInactiveOnMain();
    BOOL rerun = NO;
    @synchronized (self) {
        if (atomic_load(&invalidated)) return;
        if (hold) refreshPending = YES;
        BOOL pause = hold || atomic_load(&requested);
        if (ops->getPause(clock, @selector(isPaused)) != pause)
            ops->setPause(clock, @selector(setPaused:), pause);
        if (refreshPending && !pause) {
            refreshPending = NO;
            id owner = target;
            if (owner) {
                firing = YES;
                ((void (*)(id, SEL))objc_msgSend)(owner, @selector(onDisplayLink));
                firing = NO;
                rerun = changed && !atomic_load(&invalidated);
                changed = NO;
            }
        }
    }
    if (rerun) [self update];
}
@end

static void ensureActivityObservers(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        os_unfair_lock_lock(&sg_clocksLock);
        sg_clocks = [NSHashTable weakObjectsHashTable];
        os_unfair_lock_unlock(&sg_clocksLock);
        if (NSThread.isMainThread) {
            UIApplication *app = UIApplication.sharedApplication;
            if (app) atomic_store(&sg_appInactive, app.applicationState != UIApplicationStateActive);
        }
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        NSArray<NSNotificationName> *events = @[
            UIApplicationWillResignActiveNotification,
            UIApplicationDidEnterBackgroundNotification,
            UIApplicationDidBecomeActiveNotification,
            UIApplicationDidFinishLaunchingNotification,
        ];
        for (NSNotificationName event in events) {
            [center addObserverForName:event object:nil queue:nil usingBlock:^(NSNotification *note) {
                NSNotificationName name = note.name;
                dispatch_block_t apply = ^{
                    if ([name isEqual:UIApplicationDidFinishLaunchingNotification]) {
                        UIApplication *app = UIApplication.sharedApplication;
                        atomic_store(&sg_appInactive, app && app.applicationState != UIApplicationStateActive);
                    } else {
                        atomic_store(&sg_appInactive, ![name isEqual:UIApplicationDidBecomeActiveNotification]);
                    }
                    updateAllClocksOnMain();
                };
                if (NSThread.isMainThread) apply();
                else dispatch_async(dispatch_get_main_queue(), apply);
            }];
        }
    });
}

void SGLyricsClockHoldInstall(Class cls) {
    if (!cls) return;
    ensureActivityObservers();
    if (objc_getAssociatedObject(cls, &kInstalledClass)) return;

    NSMutableData *opsData = [NSMutableData dataWithLength:sizeof(SGLyricsClockOps)];
    SGLyricsClockOps *ops = (SGLyricsClockOps *)opsData.mutableBytes;
    ops->setPause = (void *)class_getMethodImplementation(cls, @selector(setPaused:));
    ops->getPause = (void *)class_getMethodImplementation(cls, @selector(isPaused));
    ops->invalidate = (void *)class_getMethodImplementation(cls, @selector(invalidate));
    objc_setAssociatedObject(cls, &kInstalledClass, opsData, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    const SGLyricsClockOps *cOps = ops;
    replaceMethod(cls, @selector(setPaused:), ^(CADisplayLink *l, BOOL pause) {
        SGLyricsClock *c = objc_getAssociatedObject(l, &kLyricsClock);
        if (!c) { cOps->setPause(l, @selector(setPaused:), pause); return; }
        @synchronized (c) {
            if (atomic_load(&c->invalidated)) return;
            atomic_store(&c->requested, pause);
            if (pause && !cOps->getPause(l, @selector(isPaused)))
                cOps->setPause(l, @selector(setPaused:), YES);
        }
        dispatch_block_t apply = ^{
            if (atomic_load(&c->invalidated)) return;
            [c update];
        };
        if (NSThread.isMainThread) apply();
        else dispatch_async(dispatch_get_main_queue(), apply);
    });
    replaceMethod(cls, @selector(isPaused), ^BOOL(CADisplayLink *l) {
        SGLyricsClock *c = objc_getAssociatedObject(l, &kLyricsClock);
        return c && !atomic_load(&c->invalidated) ? atomic_load(&c->requested) : cOps->getPause(l, @selector(isPaused));
    });
    replaceMethod(cls, @selector(invalidate), ^(CADisplayLink *l) {
        SGLyricsClock *c = objc_getAssociatedObject(l, &kLyricsClock);
        if (!c) { cOps->invalidate(l, @selector(invalidate)); return; }
        BOOL alreadyInvalid;
        @synchronized (c) {
            alreadyInvalid = atomic_load(&c->invalidated);
            if (!alreadyInvalid) {
                atomic_store(&c->invalidated, true);
                c->refreshPending = NO;
                cOps->invalidate(l, @selector(invalidate));
            }
        }
        if (alreadyInvalid) {
            cOps->invalidate(l, @selector(invalidate));
            return;
        }
        os_unfair_lock_lock(&sg_clocksLock);
        [sg_clocks removeObject:c];
        os_unfair_lock_unlock(&sg_clocksLock);
        c->link = nil;
        objc_setAssociatedObject(l, &kLyricsClock, nil, OBJC_ASSOCIATION_RETAIN);
    });

    SEL factory = @selector(displayLinkWithTarget:selector:);
    Class meta = object_getClass(cls);
    CADisplayLink *(*make)(Class, SEL, id, SEL) = (void *)class_getMethodImplementation(meta, factory);
    replaceMethod(meta, factory, ^CADisplayLink *(Class type, id target, SEL sel) {
        CADisplayLink *l = make(type, factory, target, sel);
        if (!l || !isLyricsProgressClock(target, sel)) return l;
        SGLyricsClock *c = [SGLyricsClock new];
        c->ops = cOps;
        c->target = target;
        c->link = l;
        atomic_store(&c->requested, cOps->getPause(l, @selector(isPaused)));
        BOOL onMain = NSThread.isMainThread;
        objc_setAssociatedObject(l, &kLyricsClock, c, OBJC_ASSOCIATION_RETAIN);
        os_unfair_lock_lock(&sg_clocksLock);
        [sg_clocks addObject:c];
        os_unfair_lock_unlock(&sg_clocksLock);
        if (onMain) {
            [c update];
        } else {
            if (atomic_load(&sg_appInactive)) {
                @synchronized (c) {
                    if (!atomic_load(&c->invalidated) && atomic_load(&sg_appInactive)) {
                        c->refreshPending = YES;
                        if (!atomic_load(&c->requested) && !cOps->getPause(l, @selector(isPaused)))
                            cOps->setPause(l, @selector(setPaused:), YES);
                    }
                }
            }
            dispatch_async(dispatch_get_main_queue(), ^{ [c update]; });
        }
        return l;
    });
}

__attribute__((constructor)) static void lyricsClockHoldStart(void) {
    SGLyricsClockHoldInstall(CADisplayLink.class);
}
