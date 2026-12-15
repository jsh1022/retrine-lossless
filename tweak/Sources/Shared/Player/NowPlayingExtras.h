// Keys the mod adds to Spotify's now playing info, under one hook of the setter: the lock screen's moving
// artwork, the song's ISRC for iOS's Music Haptics. Each feature sets its own keys for one title, and
// they ride on every dictionary Spotify sends for that title until the feature sets others.
//
// Lock screen lyrics hooks the same setter and keeps Spotify's own dictionary behind the getter, so
// nothing here stores Spotify's: when extras change, or are cleared while the info still carries them,
// the info the getter gives back is sent again without the old ones and with its clock moved on.
#import <Foundation/Foundation.h>

// `extras` nil or empty clears the owner's. Main thread.
void SGNowPlayingSetExtras(NSString *owner, NSDictionary *extras, NSString *title);

// Clears the owner's stored extras for a transition to `nextTitle` without resending while the live
// info still belongs to the outgoing track. Main thread.
void SGNowPlayingClearExtrasForTrack(NSString *owner, NSString *nextTitle);

// Omits MPMediaItemPropertyIsExplicit from now-playing publications while `hide` is YES, and updates
// live info when the value changes. Main thread.
void SGNowPlayingSetHideExplicit(BOOL hide);

// Coalesced after now-playing setters finish, on main, even for paused tracks. An extras resend does
// not emit this notification: consumers may publish recovered artwork without a setter/resend loop.
FOUNDATION_EXPORT NSNotificationName const SGNowPlayingInfoDidChangeNotification;

// Runs `work` on the current thread while suppressing SGNowPlayingInfoDidChangeNotification for
// self-originated now-playing resends. Clock tracking, extras injection and concurrent setters on
// other threads are unaffected.
void SGNowPlayingSuppressInfoChange(void (^work)(void));
