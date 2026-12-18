// Portions adapted from SpyGdev/Clover, commit 3c1fc529d5a4b653ba562360229e7c3407057da1 (GPL-3.0).
#import "SGShaderPort.h"
@class SGKaraokeLine;

// Main queue. A nil result can be pending; refresh(NO) means the requested cue cannot be supplied.
NSData *SGPortCardFor(SGPortShader *pick, NSArray<SGKaraokeLine *> *lines, UIImage *cover,
                      NSInteger index, BOOL resting, void (^refresh)(BOOL available));
// Return a prepared cue without touching WebKit or changing the preparation job.
NSData *SGPortCardCached(SGPortShader *pick, NSArray<SGKaraokeLine *> *lines,
                         NSInteger index, BOOL resting);
void SGPortCardsSetSuspended(BOOL suspended);
void SGPortCardsReset(void);
NSString *SGPortCardGeneration(void);
