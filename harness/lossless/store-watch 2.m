#import "../harness-fail.h"
#import <sys/stat.h>
#import <unistd.h>

static NSString *root;
static unsigned creates;
static NSArray *fixtureDocuments(NSSearchPathDirectory d, NSSearchPathDomainMask m, BOOL tilde) { return @[root]; }
@interface NSFileManager (StoreFixture)
- (BOOL)fixtureCreate:(NSString *)path withIntermediateDirectories:(BOOL)parents attributes:(NSDictionary *)attrs error:(NSError **)error;
@end
@implementation NSFileManager (StoreFixture)
- (BOOL)fixtureCreate:(NSString *)path withIntermediateDirectories:(BOOL)parents attributes:(NSDictionary *)attrs error:(NSError **)error {
    ++creates;
    return [self createDirectoryAtPath:path withIntermediateDirectories:parents attributes:attrs error:error];
}
@end
#define NSSearchPathForDirectoriesInDomains fixtureDocuments
#define createDirectoryAtPath fixtureCreate
#import "../../tweak/Sources/Shared/Lossless/SGLosslessStore.m"

static dispatch_queue_t store;
static dispatch_block_t goal;
static void changed(void) { dispatch_async(store, ^{ if (goal) goal(); }); }
static void observeChange(dispatch_block_t action, BOOL (^predicate)(void)) {
    dispatch_semaphore_t seen = dispatch_semaphore_create(0);
    dispatch_sync(store, ^{
        uint64_t before = SGLosslessStoreRevision();
        goal = ^{
            if (SGLosslessStoreRevision() > before && predicate()) {
                dispatch_semaphore_signal(seen); goal = nil;
            }
        };
        action();
    });
    HARNESS_CHECK(!dispatch_semaphore_wait(seen, dispatch_time(DISPATCH_TIME_NOW, 5*NSEC_PER_SEC)));
}
static void watch(void) {
    store = dispatch_queue_create("fixture.store", 0);
    NSString *directory = [root stringByAppendingPathComponent:@"Lossless"];
    NSString *song = [directory stringByAppendingPathComponent:@"song.m4a"];
    NSString *source = [root stringByAppendingPathComponent:@"one.m4a"];
    dispatch_block_t insert = ^{ HARNESS_CHECK(link(source.fileSystemRepresentation, song.fileSystemRepresentation) == 0); };
    BOOL (^has)(void) = ^BOOL{ return [SGLosslessStoreFile(@"A", @"First", 0.1) isEqual:song] && SGLosslessStoreHas(@"A", @"First"); };
    dispatch_sync(store, ^{
        HARNESS_CHECK([@"not a directory" writeToFile:directory atomically:NO encoding:NSUTF8StringEncoding error:NULL]);
        HARNESS_CHECK(SGLosslessStoreObserve(store, ^{ changed(); }));
        HARNESS_CHECK(creates == 1);
    });
    observeChange(^{
        HARNESS_CHECK(!unlink(directory.fileSystemRepresentation));
    }, ^BOOL{
        BOOL dir = NO;
        return [NSFileManager.defaultManager fileExistsAtPath:directory isDirectory:&dir] && dir;
    });
    observeChange(^{
        HARNESS_CHECK(!has());
        insert();
    }, has);
    dispatch_sync(store, ^{
        HARNESS_CHECK(creates == 2);
        for (int i = 0; i < 3; ++i) {
            HARNESS_CHECK(SGLosslessStoreObserve(store, ^{ changed(); }) && has());
            HARNESS_CHECK([SGLosslessStoreDirectory() isEqual:directory]);
        }
        HARNESS_CHECK(creates == 2);
    });
    for (int i = 0; i < 3; ++i) {
        observeChange(^{
            if (i == 0) {
                NSString *old = [root stringByAppendingPathComponent:@"moved"];
                HARNESS_CHECK(!rename(directory.fileSystemRepresentation, old.fileSystemRepresentation));
            } else {
                HARNESS_CHECK(!unlink(song.fileSystemRepresentation));
                if (i == 1) HARNESS_CHECK(!rmdir(directory.fileSystemRepresentation));
                else {
                    NSString *new = [root stringByAppendingPathComponent:@"new"];
                    HARNESS_CHECK(!mkdir(new.fileSystemRepresentation, 0700));
                    HARNESS_CHECK(!rename(new.fileSystemRepresentation, directory.fileSystemRepresentation));
                }
            }
        }, ^BOOL{
            BOOL dir = NO;
            return [NSFileManager.defaultManager fileExistsAtPath:directory isDirectory:&dir] && dir && !has();
        });
        observeChange(insert, has);
    }
    observeChange(^{ SGLosslessStoreRemember(@"A", song); }, ^BOOL{ return [SGLosslessStoreFile(@"A", @"", 0) isEqual:song]; });
    puts("PASS mkdir recovery/reuse, initial membership, rename/delete/replacement re-arm and index-only lookup");
}
int main(int argc, char **argv) {
    @autoreleasepool {
        root = @(argv[1]);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ @autoreleasepool { watch(); exit(0); } });
        dispatch_main();
    }
}
