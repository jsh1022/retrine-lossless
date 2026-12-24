#import "Core/SGCore.h"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "Shared/LikedSongs/LikedMarks.h"
#import "Popular.h"
#import "SongPage.h"
#import "StreamLabel.h"
#import "SongStats.h"

#import "StreamBinding.inc"

static BOOL albums, playlists, liked, artistLiked, search, hidePopular;
static NSInteger popularLimit;

static NSString *menuTrack(UIView *row) {
    static char key;
    return SGSpotifyTrackFromMenu(SGFindIdentifier(row, SGAlbumQueueButtonPrefix, &key).accessibilityIdentifier);
}

static SGPopularSong popularSong(UICollectionViewCell *cell) {
    return SGSongPageOf(cell, @"creator-page") ? SGPopularSongIn(cell.contentView) : (SGPopularSong){0};
}

static void layoutElement(UICollectionViewCell *cell) {
    if (popularLimit || hidePopular) SGPopularLayout(cell, popularSong(cell), popularLimit, hidePopular);
    if (!cell.window || (!albums && !search)) return;
    UIView *row = search ? SGSearchStreamRow(cell) : nil;
    NSString *uri = nil;
    if (row) {
        uri = SGLikedValidTrack([SGSongRow searchTrack:cell.contentView]);
    } else if (albums) {
        row = SGAlbumStreamRow(cell);
        if (row) uri = menuTrack(row);
    }
    bindTrack(cell, row, uri, SGSpotifyTrackCounts.shared);
}

%group NativePopularSizing
%hook _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UICollectionViewLayoutAttributes *result = %orig;
    UICollectionViewCell *cell = (id)self;
    SGPopularFit(cell, popularSong(cell), popularLimit, result);
    return result;
}
%end
%end

%group SongElements
%hook _TtC12Element_List18CollectionViewCell
- (void)layoutSubviews {
    %orig;
    layoutElement((id)self);
}
- (void)didMoveToWindow {
    %orig;
    UIView *cell = (id)self;
    if (cell.window) [cell setNeedsLayout];
    else unbind(cell);
}
- (void)prepareForReuse {
    unbind((id)self);
    SGPopularReset((id)self);
    %orig;
}
%end

%end

static void layoutPlaylist(UIView *cell, BOOL artist);

%group SongRows
%hook _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow
- (void)layoutSubviews {
    %orig;
    UIView *row = (id)self;
    if ([row.accessibilityIdentifier isEqual:@"Encore.ListRow"] || [row.accessibilityIdentifier isEqual:@"Track.Row"]) {
        UIView *cell = row.superview;
        while (cell && ![cell isKindOfClass:UICollectionViewCell.class] && ![cell isKindOfClass:UITableViewCell.class])
            cell = cell.superview;
        if ((playlists || liked) && [cell isKindOfClass:%c(_TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell)]) {
            layoutPlaylist(cell, NO);
            return;
        }
        SGStreamBinding *binding = objc_getAssociatedObject(cell, &bindingKey);
        if (binding.row == row && binding.number) SGShowStreams(row, binding.number);
        return;
    }
    if (![row.accessibilityIdentifier hasPrefix:@"Components.UI.RetrievalRowElementUI"] &&
        ![row.accessibilityIdentifier isEqual:SGSearchTrackRowIdentifier]) return;
    UIView *v = row.superview;
    while (v && ![v isKindOfClass:UICollectionViewCell.class]) v = v.superview;
    if ([v isKindOfClass:%c(_TtC12Element_List18CollectionViewCell)]) layoutElement((id)v);
}
%end
%end

static void layoutPlaylist(UIView *cell, BOOL artist) {
    if (!cell.window) return;
    UIScrollView *list = (id)cell.superview;
    while (list && ![list isKindOfClass:UIScrollView.class]) list = (id)list.superview;
    BOOL enabled = NO;
    if (artist) {
        enabled = [list isKindOfClass:UITableView.class] && [list.accessibilityIdentifier isEqual:@"CollectionArtistView.tableView"];
    } else if ([list isKindOfClass:UICollectionView.class] && [cell.accessibilityIdentifier isEqual:@"Playlist.ItemCell"]) {
        UIResponder *owner = list.nextResponder;
        while (owner && ![owner isKindOfClass:UIViewController.class]) owner = owner.nextResponder;
        if (owner) enabled = SGLikedPlaylist((id)owner) ? liked : playlists;
        // Custom playlist personal/Spotify counts own the row when enabled; the official stream display remains available otherwise.
        if (SGRedesignedUI() && SGInt(SGKeyCustomPlaylistCountsPlace, 0) != 0) enabled = NO;
    }
    static char key;
    UIView *row = enabled ? SGFindIdentifier(cell, artist ? @"Track.Row" : @"Encore.ListRow", &key) : nil;
    bindTrack(cell, row, row ? SGLikedTrackURI(list, cell) : nil, SGSpotifyTrackCounts.shared);
}

%group SongPlaylist
%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell
- (void)layoutSubviews {
    %orig;
    layoutPlaylist((id)self, NO);
}
- (void)didMoveToWindow {
    %orig;
    UIView *cell = (id)self;
    if (cell.window) [cell setNeedsLayout];
    else unbind(cell);
}
- (void)prepareForReuse {
    unbind((id)self);
    %orig;
}
%end
%end

%group SongArtistLiked
%hook SPTEncoreSwipeableTableViewCell
- (void)layoutSubviews {
    %orig;
    layoutPlaylist((id)self, YES);
}
- (void)didMoveToWindow {
    %orig;
    UIView *cell = (id)self;
    if (cell.window) [cell setNeedsLayout];
    else unbind(cell);
}
- (void)prepareForReuse {
    unbind((id)self);
    %orig;
}
%end
%end

%ctor {
    BOOL native = SGNativeUI();
    albums = SGStreamsEnabled(SGKeyAlbumStreams, native);
    playlists = SGStreamsEnabled(SGKeyPlaylistStreams, native);
    liked = SGStreamsEnabled(SGKeyLikedStreams, native);
    artistLiked = SGStreamsEnabled(SGKeyArtistLikedStreams, native);
    search = SGStreamsEnabled(SGKeySearchStreams, native);
    hidePopular = SGFlag(SGKeyHidePopularStreams, NO);
    popularLimit = SGPopularLimit();
    if (native && popularLimit) {
        %init(NativePopularSizing);
    }
    if (popularLimit || hidePopular || albums || search) {
        %init(SongElements);
    }
    if (popularLimit || hidePopular || albums || search || playlists || liked || artistLiked) {
        %init(SongRows);
    }
    if (playlists || liked) {
        %init(SongPlaylist);
    }
    if (artistLiked) {
        %init(SongArtistLiked);
    }
}
