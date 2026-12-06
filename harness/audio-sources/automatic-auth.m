#import <Foundation/Foundation.h>
#import "Shared/AudioSources/SGHostedAuthPolicy.h"

static void require(BOOL ok, NSString *message) {
    if (!ok) { NSLog(@"FAIL: %@", message); exit(1); }
}

int main(int argc, const char *argv[]) { @autoreleasepool {
    NSArray *sources=@[
        @{ @"builtin":@"qobuz", @"enabled":@YES },
        @{ @"builtin":@"tidal" },
        @{ @"builtin":@"deezer", @"enabled":@YES },
        @{ @"builtin":@"qobuz" },
        @{ @"builtin":@"amazon", @"enabled":@YES },
        @{ @"builtin":@"unsupported", @"enabled":@YES },
        @{ @"builtin":@"valid", @"enabled":@YES },
        @{ @"builtin":@"disabled", @"enabled":@NO },
        @{ @"url":@"https://external.test", @"enabled":@YES }
    ];
    NSArray *supported=@[@"qobuz",@"tidal",@"deezer",@"amazon",@"valid",@"disabled"];
    NSMutableArray *expiredCalls=[NSMutableArray array];
    NSArray *selected=SGHostedAutomaticProviders(sources,supported,^BOOL(NSString *provider) {
        [expiredCalls addObject:provider];
        return ![provider isEqual:@"valid"];
    });
    require([selected isEqual:@[@"qobuz",@"tidal",@"deezer",@"amazon"]],@"select all four expired providers in source order");
    require([expiredCalls isEqual:@[@"qobuz",@"tidal",@"deezer",@"amazon",@"valid"]],@"skip disabled, duplicate, unsupported, and external sources before expiry checks");

    require(argc==2,@"script output path provided");
    NSData *json=[NSJSONSerialization dataWithJSONObject:@{ @"script":SGHostedAuthInteractionScript() } options:0 error:NULL];
    require(json && [json writeToFile:[NSString stringWithUTF8String:argv[1]] atomically:YES],@"write actual interaction observer as JSON");
    NSLog(@"PASS: automatic provider selection and JS fixture export");
} }
