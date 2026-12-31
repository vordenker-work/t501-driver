#import "Tablet.h"
#import <assert.h>

// Capture the Quartz events as AppKit sees them, without posting anything.
@interface Capture : Tablet
@property NSMutableArray<NSEvent *> *events;
@end
@implementation Capture
- (void)send:(CGEventRef)e {
    [self.events addObject:[NSEvent eventWithCGEvent:e]];
}
@end

static void checkArea(void) {
    Capture *pen = [Capture new];
    pen.events = [NSMutableArray array];
    pen.bounds = CGRectMake(0, -1001, 2001, 1001);
    pen.activeArea = CGRectMake(1024, 512, 2048, 1024);
    uint8_t p[] = {5, 0x40, 0, 4, 0, 2, 0xff, 7};
    [pen consume:p length:8];
    assert(CGPointEqualToPoint(CGEventGetLocation(pen.events.lastObject.CGEvent), CGPointMake(0, -1001)));
    p[3] = 12; p[5] = 6; p[1] = 0x41;
    [pen consume:p length:8];
    assert(CGPointEqualToPoint(CGEventGetLocation(pen.events.lastObject.CGEvent), CGPointMake(2000, -1)));
    assert(pen.pressure == MaxPressure);
    p[2] = 1; // One unit beyond the right edge, tip still held down.
    [pen consume:p length:8];
    assert(!pen.nearby && pen.inRange && pen.penPosition.x == 3073);
    assert(pen.events[3].type == NSEventTypeLeftMouseUp);
    assert(pen.events[4].type == NSEventTypeTabletProximity && !pen.events[4].isEnteringProximity);
    [pen consume:p length:8];
    assert(pen.events.count == 5);
    p[2] = 0; p[3] = 8; p[5] = 4;
    [pen consume:p length:8];
    assert(pen.events.lastObject.type == NSEventTypeMouseMoved && pen.pressure == 0);
    assert(CGPointEqualToPoint(CGEventGetLocation(pen.events.lastObject.CGEvent), CGPointMake(1000, -501)));
    p[1] = 0x40;
    [pen consume:p length:8];
    pen.rotate = YES;
    p[1] = 0x41; p[3] = 4; p[5] = 2;
    [pen consume:p length:8];
    assert(pen.events.lastObject.type == NSEventTypeLeftMouseDown);
    assert(CGPointEqualToPoint(CGEventGetLocation(pen.events.lastObject.CGEvent), CGPointMake(2000, -1001)));
    pen.activeArea = CGRectZero;
    assert(CGRectEqualToRect(pen.activeArea, FullArea) && pen.pressure == 0);
    puts("Active area, rotation, edge release and re-entry checks passed.");
}

static void check(void) {
    Capture *pen = [Capture new];
    pen.events = [NSMutableArray array];
    pen.bounds = CGRectMake(-1440, 100, 1440, 900);
    uint8_t p[] = {5, 0x40, 0, 0, 0, 0, 0xff, 7};
    [pen consume:p length:7];
    assert(!pen.events.count);
    [pen consume:p length:8];
    assert(pen.events.count == 2 && pen.events.firstObject.isEnteringProximity);
    NSEvent *hover = pen.events.lastObject;
    assert(hover.type == NSEventTypeMouseMoved && hover.pressure == 0);
    assert(CGPointEqualToPoint(CGEventGetLocation(hover.CGEvent), CGPointMake(-1440, 100)));
    p[1] = 0x41;
    p[3] = p[5] = 16;
    [pen consume:p length:8];
    NSEvent *down = pen.events.lastObject;
    assert(down.type == NSEventTypeLeftMouseDown && down.subtype == NSEventSubtypeTabletPoint);
    assert(down.absoluteX == 4096 && down.absoluteY == 4096 && down.pressure > 0.99);
    assert(down.deviceID == pen.events.firstObject.deviceID);
    assert(CGPointEqualToPoint(CGEventGetLocation(down.CGEvent), CGPointMake(-1, 999)));
    p[6] = 0; p[7] = 4;
    [pen consume:p length:8];
    NSEvent *drag = pen.events.lastObject;
    assert(drag.type == NSEventTypeLeftMouseDragged && fabs(drag.pressure - 0.5) < 0.01);
    assert(fabs(CGEventGetDoubleValueField(drag.CGEvent, kCGTabletEventPointPressure) - 0.5) < 0.01);
    p[1] = 0;
    [pen consume:p length:8];
    assert(pen.events[4].type == NSEventTypeLeftMouseUp && pen.events[4].pressure == 0);
    assert(pen.events.count == 6 && !pen.events.lastObject.isEnteringProximity);
    pen.rotate = YES;
    p[0] = 7; p[1] = 0x42;
    [pen consume:p length:8];
    assert(pen.events.lastObject.type == NSEventTypeRightMouseDown);
    assert(CGPointEqualToPoint(CGEventGetLocation(pen.events.lastObject.CGEvent), CGPointMake(-1440, 999)));
    [pen reset];
    assert(pen.events[8].type == NSEventTypeRightMouseUp && !pen.nearby);
    uint8_t shortcut[] = {2, 1, 0, 0x1d, 0, 0, 0, 0};
    [pen consume:shortcut length:8];
    assert(pen.events.lastObject.type == NSEventTypeKeyDown);
    assert(pen.events.lastObject.modifierFlags & NSEventModifierFlagCommand);
    [pen reset];
    assert(pen.events[12].type == NSEventTypeKeyUp);
    assert(!(pen.events.lastObject.modifierFlags & NSEventModifierFlagCommand));
    puts("Offline HID report → Quartz → AppKit checks passed.");
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc == 2 && !strcmp(argv[1], "--probe")) {
            IOHIDManagerRef manager = CreateTabletManager();
            NSSet *devices = CFBridgingRelease(IOHIDManagerCopyDevices(manager));
            for (id obj in devices) {
                IOHIDDeviceRef d = (__bridge IOHIDDeviceRef)obj;
                NSLog(@"Matched %@, maximum report length %@",
                    IOHIDDeviceGetProperty(d, CFSTR(kIOHIDProductKey)),
                    IOHIDDeviceGetProperty(d, CFSTR(kIOHIDMaxInputReportSizeKey)));
            }
            CFRelease(manager);
            return devices.count ? 0 : 1;
        }
        check();
        checkArea();
    }
}
