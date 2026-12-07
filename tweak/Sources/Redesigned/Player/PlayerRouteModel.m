#import "PlayerRouteModel.h"
#import <CoreBluetooth/CoreBluetooth.h>
#import <stdatomic.h>
#import "Player.h"

NSNotificationName const SGRAppleProductChangedNotification = @"SGRAppleProductChangedNotification";

static const NSTimeInterval kReadTimeout = 10;
static CBUUID *infoService(void) { return [CBUUID UUIDWithString:@"180A"]; }
static CBUUID *pnpID(void) { return [CBUUID UUIDWithString:@"2A50"]; }

@interface SGRProductRead : NSObject <CBCentralManagerDelegate, CBPeripheralDelegate>
- (void)startNamed:(NSString *)name;
- (void)cancel;
@end

static NSString *activeUID, *activeSymbol;
static NSUInteger activeEpoch;
static SGRProductRead *activeRead;
static _Atomic NSUInteger routeEpoch;

void SGRAppleProductsInvalidate(void) {
    atomic_fetch_add(&routeEpoch, 1);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (activeEpoch != SGRAppleProductsEpoch()) SGRAppleProductsStop();
    });
}

NSUInteger SGRAppleProductsEpoch(void) {
    return atomic_load(&routeEpoch);
}

NSString *SGRAppleProductSymbolForUID(NSString *uid) {
    @synchronized (SGRProductRead.class) {
        return activeEpoch == SGRAppleProductsEpoch() && [activeUID isEqual:uid] && activeSymbol.length ? activeSymbol : nil;
    }
}

// CoreBluetooth callbacks have no request ID. A retry needs its own central (and thus its own
// connection and GATT objects), not just a different delegate on a reused central.
@implementation SGRProductRead {
    CBCentralManager *_central;
    CBPeripheral *_reading;
    CBCharacteristic *_requested;
    dispatch_source_t _deadline;
    NSMutableArray<CBPeripheral *> *_remaining;
    NSString *_name, *_symbol;
}

- (void)startNamed:(NSString *)name {
    if (CBManager.authorization != CBManagerAuthorizationAllowedAlways) { [self cancel]; return; }
    _name = [name copy];
    _central = [[CBCentralManager alloc] initWithDelegate:self queue:nil
                                                  options:@{CBCentralManagerOptionShowPowerAlertKey: @NO}];
}

- (void)endConnection {
    if (_deadline) {
        dispatch_source_cancel(_deadline);
        _deadline = nil;
    }
    CBPeripheral *peripheral = _reading;
    _reading = nil;
    _requested = nil;
    peripheral.delegate = nil;
    if (peripheral && _central.state == CBManagerStatePoweredOn) [_central cancelPeripheralConnection:peripheral];
}

- (void)cancel {
    if (self != activeRead) return;
    _central.delegate = nil;
    [self endConnection];
    activeRead = nil;
}

- (void)readNext {
    if (activeEpoch != SGRAppleProductsEpoch()) { [self cancel]; return; }
    _reading = _remaining.lastObject;
    if (!_reading) {
        NSString *symbol = _symbol;
        if (!symbol) { [self cancel]; return; }
        @synchronized (SGRProductRead.class) {
            if (activeEpoch != SGRAppleProductsEpoch()) return;
            activeSymbol = symbol;
        }
        if (symbol.length && activeEpoch == SGRAppleProductsEpoch())
            [NSNotificationCenter.defaultCenter postNotificationName:SGRAppleProductChangedNotification object:symbol];
        return;
    }
    [_remaining removeLastObject];
    _reading.delegate = self;
    [_central connectPeripheral:_reading options:nil];
    CBPeripheral *peripheral = _reading;
    __weak SGRProductRead *weakSelf = self;
    _deadline = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(_deadline, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kReadTimeout * NSEC_PER_SEC)), DISPATCH_TIME_FOREVER, 0);
    dispatch_source_set_event_handler(_deadline, ^{
        SGRProductRead *read = weakSelf;
        if (read && read == activeRead && read->_reading == peripheral) [read cancel];
    });
    dispatch_resume(_deadline);
}

- (void)centralManagerDidUpdateState:(CBCentralManager *)central {
    if (self != activeRead || central != _central) return;
    if (activeEpoch != SGRAppleProductsEpoch()) { [self cancel]; return; }
    if (central.state != CBManagerStatePoweredOn) {
        SGRAppleProductsInvalidate();
        SGRAppleProductsStop();
        [NSNotificationCenter.defaultCenter postNotificationName:SGRAppleProductChangedNotification object:nil];
        return;
    }
    if (_reading || activeSymbol) return;
    _remaining = [NSMutableArray array];
    NSArray *connected = [central retrieveConnectedPeripheralsWithServices:@[infoService()]];
    for (CBPeripheral *p in connected) if ([p.name isEqual:_name]) [_remaining addObject:p];
    [self readNext];
}

- (BOOL)owns:(CBPeripheral *)peripheral {
    return self == activeRead && peripheral == _reading;
}

- (void)centralManager:(CBCentralManager *)central didConnectPeripheral:(CBPeripheral *)peripheral {
    if ([self owns:peripheral]) [peripheral discoverServices:@[infoService()]];
}

- (void)centralManager:(CBCentralManager *)central didDisconnectPeripheral:(CBPeripheral *)peripheral error:(NSError *)error {
    if ([self owns:peripheral]) [self cancel];
}

- (void)centralManager:(CBCentralManager *)central didFailToConnectPeripheral:(CBPeripheral *)peripheral error:(NSError *)error {
    if ([self owns:peripheral]) [self cancel];
}

- (void)peripheral:(CBPeripheral *)peripheral didDiscoverServices:(NSError *)error {
    if (![self owns:peripheral]) return;
    if (!error) for (CBService *service in peripheral.services) if ([service.UUID isEqual:infoService()]) {
        [peripheral discoverCharacteristics:@[pnpID()] forService:service];
        return;
    }
    [self cancel];
}

- (void)peripheral:(CBPeripheral *)peripheral didDiscoverCharacteristicsForService:(CBService *)service error:(NSError *)error {
    if (![self owns:peripheral]) return;
    if (!error && [service.UUID isEqual:infoService()]) for (CBCharacteristic *c in service.characteristics)
        if ([c.UUID isEqual:pnpID()]) {
            _requested = c;
            [peripheral readValueForCharacteristic:c];
            return;
        }
    [self cancel];
}

- (void)peripheral:(CBPeripheral *)peripheral didUpdateValueForCharacteristic:(CBCharacteristic *)pnp error:(NSError *)error {
    if (![self owns:peripheral] || pnp != _requested) return;
    NSData *value = pnp.value;
    const uint8_t *b = value.bytes;
    if (error || ![pnp.service.UUID isEqual:infoService()] || ![pnp.UUID isEqual:pnpID()] ||
        value.length != 7 || (b[0] != 1 && b[0] != 2)) { [self cancel]; return; }
    // Empty is an affirmative non-Apple answer; an unrecognized Apple product is inconclusive.
    NSString *symbol = @"";
    if (b[0] == 1 && (b[1] | b[2] << 8) == 0x004C)
        symbol = SGRPlayerBluetoothProductSymbol(b[3] | b[4] << 8);
    if (!symbol || (_symbol && ![_symbol isEqual:symbol])) { [self cancel]; return; }
    _symbol = symbol;
    [self endConnection];
    [self readNext];
}
@end

void SGRAppleProductsStop(void) {
    [activeRead cancel];
    @synchronized (SGRProductRead.class) {
        activeUID = nil;
        activeSymbol = nil;
    }
}

void SGRAppleProductsSelect(NSString *name, NSString *uid, NSUInteger epoch, BOOL visible) {
    if (activeEpoch != epoch || ![activeUID isEqual:uid]) {
        SGRAppleProductsStop();
        @synchronized (SGRProductRead.class) {
            activeEpoch = epoch;
            activeUID = [uid copy];
        }
    }
    if (!name.length || !uid.length) return;
    if (visible && !activeRead && !activeSymbol && epoch == SGRAppleProductsEpoch()) {
        activeRead = [SGRProductRead new];
        [activeRead startNamed:name];
    }
}
