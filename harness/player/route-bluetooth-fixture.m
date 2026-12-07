#import <CoreBluetooth/CoreBluetooth.h>
#import <objc/runtime.h>
#import "../harness-fail.h"
#import "Player.h"

CBManagerAuthorization fixturePermission;
uint16_t fixtureVendor = 0x004c;
NSUInteger centralInits, cancellations, connections;
dispatch_block_t radioTimer;
static NSArray *devices;

@interface FixturePeripheral : NSObject
@property NSString *name;
@property (weak) id<CBPeripheralDelegate> delegate;
@property NSArray *services;
@end
@implementation FixturePeripheral
- (void)discoverServices:(NSArray *)services {}
- (void)discoverCharacteristics:(NSArray *)characteristics forService:(id)service {}
- (void)readValueForCharacteristic:(id)c {}
@end

@interface FixtureCentral : NSObject
@property (weak) id<CBCentralManagerDelegate> delegate;
@property CBManagerState state;
@property FixturePeripheral *pending;
@end
static FixtureCentral *central;
@implementation FixtureCentral
- (instancetype)initWithDelegate:(id)delegate queue:(dispatch_queue_t)queue options:(NSDictionary *)options {
    if ((self = [super init])) {
        ++centralInits;
        central = self;
        self.delegate = delegate;
    }
    return self;
}
- (NSArray *)retrieveConnectedPeripheralsWithServices:(NSArray *)services { return devices; }
- (void)connectPeripheral:(id)p options:(NSDictionary *)options { ++connections; self.pending = p; }
- (void)cancelPeripheralConnection:(id)p { ++cancellations; self.pending = nil; }
@end

@interface FixtureGATT : NSObject
@property CBUUID *UUID;
@property NSArray *characteristics;
@property (weak) FixtureGATT *service;
@property NSData *value;
@end
@implementation FixtureGATT
@end

static id allocateCentral(id cls, SEL selector) __attribute__((ns_returns_retained));
static id allocateCentral(id cls, SEL selector) { return [FixtureCentral alloc]; }

void installBluetooth(void) {
    method_setImplementation(class_getClassMethod(CBManager.class, @selector(authorization)),
        imp_implementationWithBlock(^CBManagerAuthorization(id cls) { return fixturePermission; }));
    HARNESS_CHECK(class_addMethod(object_getClass(CBCentralManager.class), @selector(alloc),
        (IMP)allocateCentral, "@@:"));
}

static FixturePeripheral *first, *second;
void namePeripherals(NSString *a, NSString *b) {
    first.name = a;
    second.name = b;
}
void useNewPeripherals(void) {
    first = [FixturePeripheral new]; second = [FixturePeripheral new];
    namePeripherals(@"Renamed", @"Renamed");
}

BOOL power(CBManagerState state, NSUInteger count) {
    devices = count == 0 ? @[] : count == 1 ? @[first] : @[second, first];
    central.state = state;
    [central.delegate centralManagerDidUpdateState:(id)central];
    return central.pending != nil;
}

static FixtureGATT *discoverPnP(BOOL present) {
    FixturePeripheral *device = central.pending;
    id<CBPeripheralDelegate> delegate = device.delegate;
    HARNESS_CHECK(device && delegate && central.delegate);
    FixtureGATT *service = [FixtureGATT new], *c = [FixtureGATT new];
    service.UUID = [CBUUID UUIDWithString:@"180A"];
    c.UUID = [CBUUID UUIDWithString:@"2A50"];
    c.service = service;
    service.characteristics = present ? @[c] : @[];
    device.services = @[service];
    [central.delegate centralManager:(id)central didConnectPeripheral:(id)device];
    [delegate peripheral:(id)device didDiscoverServices:nil];
    [delegate peripheral:(id)device didDiscoverCharacteristicsForService:(id)service error:nil];
    return c;
}

void missingPnP(void) { discoverPnP(NO); }

void failPnPRead(NSError *error) {
    FixtureGATT *c = discoverPnP(YES);
    FixturePeripheral *device = central.pending;
    [device.delegate peripheral:(id)device didUpdateValueForCharacteristic:(id)c error:error];
}

dispatch_block_t deliverProduct(uint16_t product, BOOL disconnect) {
    FixtureGATT *c = discoverPnP(YES);
    FixtureCentral *manager = central;
    FixturePeripheral *device = manager.pending;
    id<CBCentralManagerDelegate> connection = manager.delegate;
    id<CBPeripheralDelegate> delegate = device.delegate;
    const uint8_t value[] = {1, fixtureVendor & 0xff, fixtureVendor >> 8, product & 0xff, product >> 8, 0, 0};
    c.value = [NSData dataWithBytes:value length:sizeof(value)];
    return ^{
        [delegate peripheral:(id)device didUpdateValueForCharacteristic:(id)c error:nil];
        if (disconnect) {
            [connection centralManager:(id)manager didDisconnectPeripheral:(id)device error:nil];
            [connection centralManager:(id)manager didFailToConnectPeripheral:(id)device error:nil];
        }
    };
}

// The harness advances read deadlines and retry delays, never the wall clock.
static void captureRadioTimer(dispatch_source_t timer, dispatch_block_t handler) {
    radioTimer = handler;
}
#define dispatch_source_set_event_handler captureRadioTimer
dispatch_block_t fixtureValidatedCommit;
#define SGR_PRODUCT_COMMIT_VALIDATED() do { if (fixtureValidatedCommit) fixtureValidatedCommit(); } while (0)
#import "PlayerRouteModel.m"
