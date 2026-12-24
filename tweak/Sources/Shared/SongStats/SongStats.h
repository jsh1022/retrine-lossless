#import "Core/SGPrefs.h"

#define SGKeyAlbumStreams @"spotifyglass.streams.album"
#define SGKeyCustomPlaylistCountsPlace @"spotifyglass.redesign.playlist.playCounts.place"
#define SGKeyPlaylistStreams @"spotifyglass.streams.playlist"
#define SGKeySearchStreams @"spotifyglass.streams.search"
#define SGKeyLikedStreams @"spotifyglass.streams.liked"
#define SGKeyArtistLikedStreams @"spotifyglass.streams.artistLiked"
#define SGKeyHidePopularStreams @"spotifyglass.streams.hidePopular"
#define SGKeyPopularLimit @"spotifyglass.artist.popularLimit"

enum { SGPopularCollapsed = 5, SGPopularExpanded = 10 };

static inline NSInteger SGPopularLimit(void) {
    NSInteger limit = SGInt(SGKeyPopularLimit, 0);
    return limit > 0 && limit <= SGPopularExpanded ? limit : 0;
}

static inline BOOL SGStreamsEnabled(NSString *key, BOOL native) {
    return (native || ![key isEqual:SGKeyAlbumStreams]) && SGFlag(key, NO);
}
