#import <UIKit/UIKit.h>

NSUInteger legacyBackdrops;
NSUInteger rejectedMeshWrites;
@interface RejectMeshLayer : CALayer
@end
@implementation RejectMeshLayer
- (void)setMeshTransform:(id)mesh {
    rejectedMeshWrites++;
    [NSException raise:NSInvalidArgumentException format:@"mesh unsupported"];
}
@end

static Class graphicsClass(NSString *name) {
    if ([name isEqual:@"CABackdropLayer"]) {
        legacyBackdrops++;
        NSUserDefaults *settings = NSUserDefaults.standardUserDefaults;
        if ([settings boolForKey:@"harness.failMesh"] || (legacyBackdrops > 1 && [settings boolForKey:@"harness.failLiveMesh"]))
            return RejectMeshLayer.class;
    }
    return NSClassFromString(name);
}
#define NSClassFromString graphicsClass
#import "Core/SGLegacyGlass.m"
