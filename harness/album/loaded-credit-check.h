#import "Redesigned/Kit/SGRAccent.h"

#define CREDIT_VIEW(name) @interface name : UIView @end @implementation name @end
CREDIT_VIEW(_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView)
CREDIT_VIEW(_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView)
@interface _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesView : UIStackView @end
@implementation _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesView @end
@interface _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow : UIStackView @end
@implementation _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow @end
CREDIT_VIEW(_TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B13ExplicitBadge)
CREDIT_VIEW(_TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B17NineteenPlusBadge)
CREDIT_VIEW(_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI34SubtitlePlacementMetadataStripView)
#undef CREDIT_VIEW

static void verifyLoadedCredit(UICollectionViewCell *cell) {
    UIView *row = cell.contentView.subviews.firstObject.subviews.firstObject;
    [cell layoutIfNeeded];
    [byIdentifier(row, @"EncoreConsumerMobile.View.Granular.Title") removeFromSuperview];
    [byIdentifier(row, @"EncoreConsumerMobile.View.Granular.Subtitle") removeFromSuperview];
    row.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI_Loaded";
    UIView *top = box(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView.class, CGRectMake(16, 8, 200, 18), nil);
    UILabel *title = label(top, top.bounds, @"Cry For Me", 13, UIColor.whiteColor, nil);
    CGRect original = title.frame;
    UIView *leading = box(row, UIView.class, CGRectMake(0, 4, 16, 42), nil);
    BOOL (^onTitle)(UIView *) = ^BOOL(UIView *visual) {
        return fabs(CGRectGetMidY([title convertRect:title.bounds toView:row]) -
                    CGRectGetMidY([visual convertRect:visual.bounds toView:row])) <= 1;
    };
    UIView *sub = box(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView.class, CGRectMake(16, 30, 200, 16), nil);
    UIStackView *badges = (id)box(sub, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesView.class, CGRectMake(0, 0, 32, 16), nil);
    badges.distribution = UIStackViewDistributionFillEqually;
    UILabel *artist = label(sub, CGRectMake(32, 0, 168, 16), @"The Weeknd", 11, UIColor.whiteColor, @"RetrievalRowElementUI.Subtitle.Label");
    UIView *wrapper = artist.superview;
    UIImageView *(^settle)(void) = ^UIImageView *{
        [row layoutIfNeeded];
        [cell.superview layoutIfNeeded];
        for (UIView *v in row.subviews) if ([v isKindOfClass:UIImageView.class]) return (id)v;
        return nil;
    };
    UIImageView *(^layout)(void) = ^UIImageView *{
        [cell setNeedsLayout];
        return settle();
    };
    BOOL (^centered)(void) = ^BOOL{
        return fabs(CGRectGetMidY([title convertRect:title.bounds toView:row]) - CGRectGetMidY(row.bounds)) < .5;
    };
    HARNESS_CHECK(!layout() && wrapper.alpha == 0 && centered());
    HARNESS_CHECK(!SGFlag(SGRKeyAlbumTrackNumbers, NO) && !SGRPlayingBarsEnabled());
    [cell layoutIfNeeded];
    UIView *indicator = box(leading, UIView.class, CGRectMake(0, 7, 12, 12), @"Components.UI.PlayIndicator");
    [cell layoutIfNeeded];
    HARNESS_CHECK(onTitle(indicator));
    SGRFixturePlayingTrack(@"spotify:track:5673WA8EEUSPx1ir26lhGW");
    barsToggle(YES);
    HARNESS_CHECK(centered() && onTitle(barsIn(row)));
    barsToggle(NO);
    CGRect slot = CGRectMake(0, 0, 14, 14);
    UIView *age = box(badges, _TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B17NineteenPlusBadge.class, slot, nil);
    label(age, age.bounds, @"19", 9, UIColor.whiteColor, nil);
    badges.alpha = .3;
    UIImageView *drawn = layout();
    HARNESS_CHECK(drawn.image && fabs(drawn.alpha - .3) < .001 && age.alpha == 0 && wrapper.alpha == 0 && centered());
    HARNESS_CHECK(fabs(drawn.center.y - CGRectGetMidY(row.bounds)) < .5 && title.frame.size.width < original.size.width);
    [age removeFromSuperview];
    UIView *e = box(badges, _TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B13ExplicitBadge.class, slot, nil);
    badges.alpha = 1;
    [badges addArrangedSubview:e];
    HARNESS_CHECK(layout().image && e.alpha == 0 && age.alpha == 1);
    UIImageView *download = (id)box(badges, UIImageView.class, slot, @"Components.UI.DownloadIcon");
    download.image = [UIImage systemImageNamed:@"arrow.down.circle"];
    [badges addArrangedSubview:download];
    HARNESS_CHECK(!settle() && wrapper.alpha == 0 && sub.alpha == 1 && download.alpha == 1 && e.alpha == 1 && CGRectEqualToRect(title.frame, original));
    download.hidden = YES;
    HARNESS_CHECK(settle().image && centered());
    download.hidden = NO;
    HARNESS_CHECK(!settle() && e.alpha == 1 && CGRectEqualToRect(title.frame, original));
    download.hidden = YES;
    HARNESS_CHECK(settle().image && centered());
    e.hidden = YES;
    HARNESS_CHECK(!settle() && centered() && title.frame.size.width == original.size.width);
    e.hidden = NO;
    HARNESS_CHECK(settle().image && centered());
    UIView *strip = box(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI34SubtitlePlacementMetadataStripView.class, sub.frame, nil);
    [(UIStackView *)row addArrangedSubview:strip];
    UILabel *metadata = label(strip, strip.bounds, @"Lossless", 10, UIColor.whiteColor, nil);
    HARNESS_CHECK(!settle() && wrapper.alpha == 0 && e.alpha == 1 && CGRectEqualToRect(title.frame, original));
    strip.hidden = YES;
    HARNESS_CHECK(settle().image && centered());
    metadata.text = @"  ";
    strip.hidden = NO;
    HARNESS_CHECK(settle().image && centered());
    artist.text = @"The Weeknd, Justice";
    HARNESS_CHECK(!layout() && wrapper.alpha == 1 && CGRectEqualToRect(title.frame, original));
    HARNESS_CHECK(CGAffineTransformIsIdentity(indicator.transform) && onTitle(indicator));
    HARNESS_CHECK([artist.textColor isEqual:[UIColor colorWithWhite:1 alpha:.65]]);
    artist.text = @"The Weeknd";
    [badges addSubview:age];
    e.layer.mask = [CALayer layer];
    age.layer.mask = [CALayer layer];
    SGSetInt(SGRKeyExplicitBadgeStyle, SGRExplicitBadgeHidden);
    HARNESS_CHECK(!layout() && wrapper.alpha == 0 && centered() && title.frame.size.width == original.size.width);
    SGSetInt(SGRKeyExplicitBadgeStyle, SGRExplicitBadgeSpotify);
    e.layer.mask = age.layer.mask = nil;
    drawn = layout();
    HARNESS_CHECK(drawn.image && e.alpha == 0 && age.alpha == 0);
    [cell prepareForReuse];
    HARNESS_CHECK(CGAffineTransformIsIdentity(indicator.transform));
    HARNESS_CHECK(!drawn.superview && wrapper.alpha == 1 && e.alpha == 1 && age.alpha == 1 && CGRectEqualToRect(title.frame, original));
    NSLog(@"[harness] PASS loaded album credit");
    exit(0);
}
