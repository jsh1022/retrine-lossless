#import <UIKit/UIKit.h>
// Keep the existing Player > Queue history switch as the single control for
// both Spotify's queue and the redesigned Spotify-style queue sheet.
#define SGRKeyPlayerHistory SGRKeyPlayerQueueHistory
// Extend Spotify's existing queue, keeping its controller, table and controls.
void SGRPlayerUpdateHistory(UIViewController *controller);
void SGRPlayerLayoutHistory(UIViewController *controller);
// A user/remote transport command supersedes a pending history enqueue.
void SGRPlayerHistoryTransportCommand(void);
