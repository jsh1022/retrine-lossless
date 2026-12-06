#import <UIKit/UIKit.h>

typedef struct {
    CGRect sleeve, disc;
    CGPoint groupCenter;
} SGRPlayerCoverCDGeometry;

SGRPlayerCoverCDGeometry SGRPlayerCoverCDInSlot(CGRect slot, UIUserInterfaceLayoutDirection direction);

@interface SGRPlayerCoverCDView : UIView
@property(nonatomic, strong) UIImage *artwork;
@property(nonatomic) BOOL playbackVisible;
@property(nonatomic, readonly) CGPoint groupCenter;
- (void)placeBehindSleeve:(UIView *)sleeve inSlot:(CGRect)slot;
@end
