#import <Foundation/Foundation.h>

// Shared app-inactive hold for Spotify's lyrics progress display link
// (_TtC22Lyrics_TextElementImpl27UpdateProgressEffectHandler / onDisplayLink) across Native and Redesigned UIs.
void SGLyricsClockHoldInstall(Class displayLinkClass);
