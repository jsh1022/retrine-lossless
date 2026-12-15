#import "pixel-check.h"
#import "Redesigned/Kit/SGRField.h"

@interface InkLabelPair : NSObject
@property(nonatomic, strong) UILabel *title, *control;
@property(nonatomic, strong) NSCountedSet *writes, *controlWrites;
@end

@implementation InkLabelPair
- (instancetype)initWithTitle:(UILabel *)title {
    if (!(self = [super init])) return nil;
    _title = title;
    _control = [[UILabel alloc] initWithFrame:title.bounds];
    _control.font = title.font;
    _control.textAlignment = title.textAlignment;
    _control.textColor = title.textColor;
    if (title.attributedText) _control.attributedText = title.attributedText;
    else _control.text = title.text;
    _writes = [NSCountedSet new];
    _controlWrites = [NSCountedSet new];
    for (UILabel *v in @[_title,_control])
        for (NSString *key in @[@"text",@"textColor",@"attributedText"])
            [v addObserver:self forKeyPath:key options:0 context:NULL];
    return self;
}
- (void)dealloc {
    for (UILabel *v in @[_title,_control])
        for (NSString *key in @[@"text",@"textColor",@"attributedText"])
            [v removeObserver:self forKeyPath:key];
}
- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    [(object == _title ? _writes : _controlWrites) addObject:key];
}
- (void)checkModel {
    HARNESS_CHECK(_title.text == _control.text || [_title.text isEqual:_control.text]);
    HARNESS_CHECK([_title.textColor isEqual:_control.textColor]);
    HARNESS_CHECK(_title.attributedText == _control.attributedText || [_title.attributedText isEqual:_control.attributedText]);
    HARNESS_CHECK(!_writes.count && !_controlWrites.count);
}
- (void)edit:(void (^)(UILabel *))edit {
    [self checkModel];
    edit(_control);
    edit(_title);
    for (NSString *key in @[@"text",@"textColor",@"attributedText"])
        HARNESS_CHECK([_writes countForObject:key] == [_controlWrites countForObject:key]);
    [_writes removeAllObjects];
    [_controlWrites removeAllObjects];
    [self checkModel];
}
@end

static BOOL redInk(CheckPixel p) { return p.a > .8 && p.r > .8 && p.g < .5 && p.b < .5; }
static BOOL whiteInk(CheckPixel p) { return p.a > .8 && MIN(p.r,MIN(p.g,p.b)) > .8; }
static BOOL blueInk(CheckPixel p) { return p.a > .8 && p.b > .8 && p.b > p.r + .15; }
static BOOL sameInk(CheckPixel a, CheckPixel b) {
    return fabs(a.r-b.r) < .02 && fabs(a.g-b.g) < .02 && fabs(a.b-b.b) < .02 && fabs(a.a-b.a) < .02;
}

static void checkRainbow(UIImage *image, CGRect glyph) {
    BOOL red = NO, green = NO, blue = NO;
    for (CGFloat y = CGRectGetMinY(glyph); y < CGRectGetMaxY(glyph); y++)
        for (CGFloat x = CGRectGetMinX(glyph); x < CGRectGetMaxX(glyph); x++) {
            CheckPixel p = checkPixel(image, CGPointMake(x,y));
            red |= p.r > .6 && p.r > p.g + .2 && p.r > p.b + .2;
            green |= p.g > .5 && p.g > p.r + .2 && p.g > p.b + .2;
            blue |= p.b > .5 && p.b > p.r + .2 && p.b > p.g + .2;
        }
    HARNESS_CHECK(red && green && blue);
}

static NSData *inkRaster(UILabel *label, CGFloat width, BOOL alphaOnly) {
    UIImage *image = checkRender(label);
    CGImageRef crop = CGImageCreateWithImageInRect(image.CGImage,
        CGRectMake(0,0,ceil(width * image.scale),CGImageGetHeight(image.CGImage)));
    size_t w = CGImageGetWidth(crop), h = CGImageGetHeight(crop), stride = w * (alphaOnly ? 1 : 4);
    NSMutableData *data = [NSMutableData dataWithLength:h * stride];
    CGColorSpaceRef space = alphaOnly ? NULL : CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(data.mutableBytes,w,h,8,stride,space,
        (CGBitmapInfo)(alphaOnly ? kCGImageAlphaOnly : kCGImageAlphaPremultipliedLast));
    CGContextDrawImage(ctx,CGRectMake(0,0,w,h),crop);
    CGContextRelease(ctx);
    if (space) CGColorSpaceRelease(space);
    CGImageRelease(crop);
    return data;
}

static void checkMultilineInk(UIView *host) {
    UILabel *title = [UILabel new], *control = [UILabel new];
    for (UILabel *v in @[title,control]) {
        v.frame = CGRectMake(v == control ? 94 : 0,0,94,100);
        [host addSubview:v];
        v.font = [UIFont systemFontOfSize:17];
        v.numberOfLines = 0;
        v.lineBreakMode = NSLineBreakByWordWrapping;
        v.lineBreakStrategy = NSLineBreakStrategyNone;
        v.attributedText = [[NSAttributedString alloc] initWithString:@"하나둘 셋넷다섯 여섯일곱"
            attributes:@{NSFontAttributeName:v.font,NSForegroundColorAttributeName:UIColor.whiteColor}];
    }
    NSData *native = inkRaster(control,94,YES);
    control.lineBreakStrategy = NSLineBreakStrategyStandard;
    HARNESS_CHECK(![native isEqual:inkRaster(control,94,YES)]);
    control.lineBreakStrategy = NSLineBreakStrategyNone;
    UIView *indicator = [[UIView alloc] initWithFrame:CGRectMake(0,0,1,1)];
    [host addSubview:indicator];
    SGRFieldStyleTrack(host,title,indicator,nil,host,UIColor.redColor);
    HARNESS_CHECK([native isEqual:inkRaster(title,94,YES)]);
    SGRFieldForgetTrack(host);
}

static CGPoint inkBlockCenter(UILabel *label) {
    NSAttributedString *text = label.attributedText ?: [[NSAttributedString alloc] initWithString:label.text
        attributes:@{NSFontAttributeName:label.font}];
    NSRange block = [text.string rangeOfString:@"█"];
    CGFloat prefix = [text attributedSubstringFromRange:NSMakeRange(0,block.location)].size.width;
    CGFloat width = [text attributedSubstringFromRange:block].size.width;
    CGFloat x = prefix + width / 2;
    if (label.textAlignment == NSTextAlignmentCenter) x += (label.bounds.size.width - text.size.width)/2;
    if (label.textAlignment == NSTextAlignmentRight) x += label.bounds.size.width - text.size.width;
    return CGPointMake(x,CGRectGetMidY(label.bounds));
}

static void verifyPageInk(UICollectionViewCell *cell, UIView *row, UILabel *title) {
    SGRArtworkField *(^field)(void) = ^SGRArtworkField *{
        for (UIView *v = cell; v; v = v.superview)
            for (UIView *s in v.subviews) if ([s isKindOfClass:SGRArtworkField.class]) return (id)s;
        return nil;
    };
    HarnessWhen(@"playing row on field", ^BOOL { return cell.window && field() != nil; }, ^{
        InkLabelPair *pair = [[InkLabelPair alloc] initWithTitle:title];
        UIView *neutral = [[UIView alloc] initWithFrame:row.bounds];
        [cell.window addSubview:neutral];
        [neutral addSubview:pair.control];
        UIImage *(^render)(void) = ^UIImage *{
            [cell layoutIfNeeded];
            UIImage *image = checkRender(row);
            [pair checkModel];
            HARNESS_CHECK(title.layer.filters.count == 0);
            return image;
        };
        CheckPixel (^blockPixel)(UIImage *) = ^CheckPixel(UIImage *image) {
            return checkPixel(image,[title convertPoint:inkBlockCenter(title) toView:row]);
        };
        void (^rainbow)(UIImage *) = ^(UIImage *image) {
            CGRect glyph = [title convertRect:title.bounds toView:row];
            glyph.size.width = ceil([@"🌈" sizeWithAttributes:@{NSFontAttributeName:title.font}].width);
            checkRainbow(image,glyph);
            pair.control.bounds = title.bounds;
            NSData *native = inkRaster(pair.control,glyph.size.width,NO);
            NSData *playing = inkRaster(title,glyph.size.width,NO);
            HARNESS_CHECK(native.length == playing.length);
            const uint8_t *a = native.bytes, *b = playing.bytes;
            for (NSUInteger i = 0; i < native.length; i++) HARNESS_CHECK(abs(a[i]-b[i]) <= 2);
        };
        [pair edit:^(UILabel *v){ v.text = @"█"; }];
        [pair edit:^(UILabel *v){ v.textAlignment = NSTextAlignmentRight; }];
        extern UIColor *harnessPageAccent;
        harnessPageAccent = [UIColor colorWithRed:1 green:1 blue:1 alpha:1];
        field().overrideColor = UIColor.redColor;
        [cell setNeedsLayout];
        HARNESS_CHECK(whiteInk(blockPixel(render())));
        [pair edit:^(UILabel *v){ v.textColor = harnessPageAccent; }];
        HARNESS_CHECK(redInk(blockPixel(render())));
        [cell setNeedsLayout];
        HARNESS_CHECK(redInk(blockPixel(render())));
        pair.control.bounds = title.bounds;
        UIImage *controlImage = checkRender(pair.control), *trackedImage = checkRender(title);
        for (CGFloat x = 0; x < title.bounds.size.width; x++) {
            CGPoint point = CGPointMake(x,CGRectGetMidY(title.bounds));
            HARNESS_CHECK(redInk(checkPixel(trackedImage,point)) == whiteInk(checkPixel(controlImage,point)));
        }
        [pair edit:^(UILabel *v){ v.textColor = UIColor.whiteColor; }];
        HARNESS_CHECK(whiteInk(blockPixel(render())));
        harnessPageAccent = nil;
        [pair edit:^(UILabel *v){ v.textColor = [UIColor colorWithRed:30./255 green:215./255 blue:96./255 alpha:1]; }];
        HARNESS_CHECK(redInk(blockPixel(render())));
        [pair edit:^(UILabel *v){ v.textColor = UIColor.whiteColor; }];
        HARNESS_CHECK(whiteInk(blockPixel(render())));

        UIView *indicator = [[UIView alloc] initWithFrame:CGRectMake(2,2,10,10)];
        indicator.accessibilityIdentifier = @"Components.UI.PlayIndicator";
        indicator.backgroundColor = UIColor.whiteColor;
        [row addSubview:indicator];
        [cell setNeedsLayout];
        UIImage *image = render();
        HARNESS_CHECK(redInk(blockPixel(image)) && redInk(checkPixel(image,indicator.center)));
        [pair edit:^(UILabel *v){ v.textAlignment = NSTextAlignmentLeft; }];
        [pair edit:^(UILabel *v){ v.text = @"🌈"; }];
        rainbow(render());
        [pair edit:^(UILabel *v){ v.text = @"🌈 █"; }];
        [pair edit:^(UILabel *v){ v.textColor = UIColor.greenColor; }];
        image = render();
        rainbow(image);
        HARNESS_CHECK(redInk(blockPixel(image)));
        indicator.hidden = YES;
        image = render();
        CheckPixel green = blockPixel(image);
        HARNESS_CHECK(green.g > .8 && green.r < .2 && green.b < .2);

        for (NSNumber *empty in @[@YES,@NO]) {
            [pair edit:^(UILabel *v){ if (empty.boolValue) v.attributedText = nil; else v.text = @"█"; }];
            [pair edit:^(UILabel *v){ v.textColor = UIColor.cyanColor; }];
            indicator.hidden = NO;
            image = render();
            if (!empty.boolValue) HARNESS_CHECK(redInk(blockPixel(image)));
            [pair edit:^(UILabel *v){
                v.attributedText = [[NSAttributedString alloc] initWithString:@"█"
                    attributes:@{NSFontAttributeName:v.font, NSKernAttributeName:@1}];
            }];
            [cell setNeedsLayout];
            HARNESS_CHECK(redInk(blockPixel(render())));
            indicator.hidden = YES;
            CheckPixel stopped = blockPixel(render());
            CheckPixel native = checkPixel(checkRender(pair.control),inkBlockCenter(pair.control));
            HARNESS_CHECK(native.a > .8 && !redInk(native) && sameInk(stopped,native));
        }

        indicator.hidden = NO;
        render();
        UIColor *hostRed = [UIColor colorWithHue:0 saturation:.85 brightness:1 alpha:1];
        [pair edit:^(UILabel *v){
            NSMutableAttributedString *mixed = [[NSMutableAttributedString alloc] initWithString:@"🌈 █"
                attributes:@{NSFontAttributeName:v.font, NSForegroundColorAttributeName:hostRed, NSKernAttributeName:@1}];
            [mixed addAttribute:NSForegroundColorAttributeName value:UIColor.greenColor range:[mixed.string rangeOfString:@"█"]];
            v.attributedText = mixed;
        }];
        image = render();
        HARNESS_CHECK(redInk(blockPixel(image)));
        rainbow(image);
        CGPoint previousBlock = [title convertPoint:inkBlockCenter(title) toView:row];
        [pair edit:^(UILabel *v){
            NSMutableAttributedString *edited = [v.attributedText mutableCopy];
            [edited addAttribute:NSKernAttributeName value:@24 range:[edited.string rangeOfString:@" "]];
            v.attributedText = edited;
        }];
        image = render();
        HARNESS_CHECK(!redInk(checkPixel(image,previousBlock)) && redInk(blockPixel(image)));
        indicator.hidden = YES;
        green = blockPixel(render());
        HARNESS_CHECK(green.g > .8 && green.r < .2);
        NSAttributedString *stopped = title.attributedText;
        HARNESS_CHECK([[stopped attribute:NSKernAttributeName atIndex:[stopped.string rangeOfString:@" "].location effectiveRange:NULL] isEqual:@24]);
        HARNESS_CHECK([[stopped attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL] isEqual:hostRed]);
        HARNESS_CHECK([[stopped attribute:NSForegroundColorAttributeName atIndex:stopped.length-1 effectiveRange:NULL] isEqual:UIColor.greenColor]);
        indicator.hidden = NO;
        image = render();
        HARNESS_CHECK(redInk(blockPixel(image)));
        SGRArtworkField *art = field();
        UIColor *mutedBlue = [UIColor colorWithRed:.36 green:.38 blue:.40 alpha:1];
        UIImage *cover = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(32,32)] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [mutedBlue setFill];
            UIRectFill(CGRectMake(0,0,32,32));
        }];
        [art setArtwork:cover identity:@"muted-blue" animated:NO];
        HARNESS_AWAIT(art.paletteColor != nil);
        art.overrideColor = nil;
        image = render();
        HARNESS_CHECK(blueInk(blockPixel(image)) && blueInk(checkPixel(image,indicator.center)));
        rainbow(image);
        indicator.hidden = YES;
        green = blockPixel(render());
        HARNESS_CHECK(green.g > .8 && green.r < .2);

        UIView *bars = [[UIView alloc] initWithFrame:CGRectMake(4,22,10,10)];
        CALayer *bar = [CALayer layer];
        bar.frame = bars.bounds;
        bar.backgroundColor = UIColor.whiteColor.CGColor;
        [bars.layer addSublayer:bar];
        [row addSubview:bars];
        SGRFieldStyleTrack(cell,title,indicator,bars,row,art.resolvedColor);
        image = checkRender(row);
        HARNESS_CHECK(blueInk(checkPixel(image,bars.center)) && blueInk(blockPixel(image)));
        [pair checkModel];
        [bars removeFromSuperview];
        indicator.hidden = NO;
        [pair edit:^(UILabel *v){ v.text = @"█"; }];
        [pair edit:^(UILabel *v){ v.textColor = UIColor.whiteColor; }];
        image = render();
        HARNESS_CHECK(blueInk(blockPixel(image)) && blueInk(checkPixel(image,indicator.center)));
        [cell prepareForReuse];
        [pair checkModel];
        [neutral addSubview:title];
        [neutral addSubview:indicator];
        title.transform = CGAffineTransformIdentity;
        title.frame = CGRectMake(18,0,neutral.bounds.size.width-18,32);
        image = checkRender(neutral);
        HARNESS_CHECK(whiteInk(checkPixel(image,[title convertPoint:inkBlockCenter(title) toView:neutral])));
        HARNESS_CHECK(whiteInk(checkPixel(image,indicator.center)));
        [pair checkModel];
        checkMultilineInk(neutral);
        NSLog(@"[harness] PASS playing ink");
        exit(0);
    });
}
