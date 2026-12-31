#import "Tablet.h"
#import <IOKit/hidsystem/IOLLEvent.h>
#import <IOKit/hidsystem/ev_keymap.h>
#import <Carbon/Carbon.h>

IOHIDManagerRef CreateTabletManager(void) {
    IOHIDManagerRef manager = IOHIDManagerCreate(NULL, kIOHIDManagerOptionIndependentDevices);
    NSDictionary *match = @{@kIOHIDVendorIDKey: @(Vendor), @kIOHIDProductIDKey: @(Product),
                            @kIOHIDDeviceUsagePageKey: @13, @kIOHIDDeviceUsageKey: @1};
    IOHIDManagerSetDeviceMatching(manager, (__bridge CFDictionaryRef)match);
    return manager;
}

static unsigned word(const uint8_t *p) { return p[0] | (p[1] << 8); }

// HID keyboard usages from the tablet's drawing shortcuts. The firmware
// uses Windows Ctrl combinations; the Mac equivalents use Command.
static int keyCode(unsigned usage) {
    switch (usage) {
        case 0x05: return kVK_ANSI_B;
        case 0x08: return kVK_ANSI_E;
        case 0x1d: return kVK_ANSI_Z;
        case 0x2b: return kVK_Tab;
        case 0x2c: return kVK_Space;
        case 0x2f: return kVK_ANSI_LeftBracket;
        case 0x30: return kVK_ANSI_RightBracket;
        case 0x56: return kVK_ANSI_Minus;
        case 0x57: return kVK_ANSI_Equal;
        default: return -1;
    }
}

@implementation Tablet {
    CGEventSourceRef _source;
    CGPoint _point, _lastClick;
    unsigned _x, _y, _buttons, _clicks;
    NSTimeInterval _clickTime;
    uint8_t _mods, _key, _blocked;
    unsigned _media;
}

- (instancetype)init {
    if ((self = [super init])) {
        _activeArea = FullArea;
        _source = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
        if (!_source) return nil;
        CGEventSourceSetLocalEventsSuppressionInterval(_source, 0);
    }
    return self;
}

- (void)dealloc { if (_source) CFRelease(_source); }

- (void)send:(CGEventRef)event { CGEventPost(kCGHIDEventTap, event); }

- (void)proximity:(BOOL)enter {
    _nearby = enter;
    CGEventRef e = CGEventCreate(_source);
    if (!e) return;
    CGEventSetType(e, kCGEventTabletProximity);
    CGEventSetLocation(e, _point);
    CGEventSetIntegerValueField(e, kCGTabletProximityEventVendorID, Vendor);
    CGEventSetIntegerValueField(e, kCGTabletProximityEventTabletID, Product);
    CGEventSetIntegerValueField(e, kCGTabletProximityEventPointerID, 1);
    CGEventSetIntegerValueField(e, kCGTabletProximityEventDeviceID, Product);
    CGEventSetIntegerValueField(e, kCGTabletProximityEventSystemTabletID, Product);
    CGEventSetIntegerValueField(e, kCGTabletProximityEventVendorPointerType, 0x822);
    CGEventSetIntegerValueField(e, kCGTabletProximityEventVendorUniqueID, 0x08f268110001);
    CGEventSetIntegerValueField(e, kCGTabletProximityEventPointerType, NX_TABLET_POINTER_PEN);
    CGEventSetIntegerValueField(e, kCGTabletProximityEventCapabilityMask,
        NX_TABLET_CAPABILITY_DEVICEIDMASK | NX_TABLET_CAPABILITY_ABSXMASK |
        NX_TABLET_CAPABILITY_ABSYMASK | NX_TABLET_CAPABILITY_BUTTONSMASK |
        NX_TABLET_CAPABILITY_PRESSUREMASK);
    CGEventSetIntegerValueField(e, kCGTabletProximityEventEnterProximity, enter);
    [self send:e];
    CFRelease(e);
}

- (void)mouse:(CGEventType)type button:(CGMouseButton)button {
    CGEventRef e = CGEventCreateMouseEvent(_source, type, _point, button);
    if (!e) return;
    CGEventSetIntegerValueField(e, kCGMouseEventSubtype, kCGEventMouseSubtypeTabletPoint);
    CGEventSetIntegerValueField(e, kCGTabletEventDeviceID, Product);
    CGEventSetIntegerValueField(e, kCGTabletEventPointX, _x);
    CGEventSetIntegerValueField(e, kCGTabletEventPointY, _y);
    CGEventSetIntegerValueField(e, kCGTabletEventPointButtons, _buttons);
    double pressure = (double)_pressure / MaxPressure;
    CGEventSetDoubleValueField(e, kCGMouseEventPressure, pressure);
    CGEventSetDoubleValueField(e, kCGTabletEventPointPressure, pressure);
    if (type == kCGEventLeftMouseDown) {
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        BOOL again = now - _clickTime <= NSEvent.doubleClickInterval &&
                     hypot(_point.x - _lastClick.x, _point.y - _lastClick.y) <= 4;
        _clicks = again ? _clicks + 1 : 1;
        _clickTime = now;
        _lastClick = _point;
    }
    if (type != kCGEventMouseMoved)
        CGEventSetIntegerValueField(e, kCGMouseEventClickState, button == 0 ? _clicks : 1);
    [self send:e];
    CFRelease(e);
}

- (void)buttons:(unsigned)next {
    static const CGEventType down[] = {kCGEventLeftMouseDown, kCGEventRightMouseDown, kCGEventOtherMouseDown};
    static const CGEventType up[] = {kCGEventLeftMouseUp, kCGEventRightMouseUp, kCGEventOtherMouseUp};
    static const CGEventType drag[] = {kCGEventLeftMouseDragged, kCGEventRightMouseDragged, kCGEventOtherMouseDragged};
    unsigned changes = next ^ _buttons;
    _buttons = next;
    if (changes) {
        for (unsigned i = 0; i < 3; i++) {
            if (changes & (1 << i)) [self mouse:(next & (1 << i)) ? down[i] : up[i] button:i];
        }
    } else if (next) {
        unsigned i = (next & 1) ? 0 : (next & 2) ? 1 : 2;
        [self mouse:drag[i] button:i];
    } else {
        [self mouse:kCGEventMouseMoved button:kCGMouseButtonLeft];
    }
}

- (void)leave {
    _pressure = 0;
    if (_buttons) [self buttons:0];
    if (_nearby) [self proximity:NO];
}

- (void)setActiveArea:(CGRect)area {
    if (!(area.size.width >= MinSpan && area.size.height >= MinSpan &&
          area.origin.x >= 0 && area.origin.y >= 0 &&
          CGRectGetMaxX(area) <= MaxPosition && CGRectGetMaxY(area) <= MaxPosition))
        area = FullArea;
    if (CGRectEqualToRect(area, _activeArea)) return;
    _blocked |= _buttons;
    [self leave];
    _activeArea = area;
}

- (void)pen:(const uint8_t *)p {
    _samples++;
    _inRange = (p[1] & 0x40) != 0;
    if (!_inRange || CGRectIsEmpty(_bounds)) {
        _blocked = 0;
        [self leave];
        return;
    }
    _penPosition = CGPointMake(MIN(word(p + 2), MaxPosition), MIN(word(p + 4), MaxPosition));
    double u = (_penPosition.x - _activeArea.origin.x) / _activeArea.size.width;
    double v = (_penPosition.y - _activeArea.origin.y) / _activeArea.size.height;
    // Both endpoints are valid samples. End strokes on exit and require a
    // fresh press on re-entry, rather than clicking along the screen edge.
    if (u < 0 || u > 1 || v < 0 || v > 1) {
        _blocked = p[1] & 7;
        [self leave];
        return;
    }
    _blocked &= p[1];
    unsigned buttons = (p[1] & 7) & ~_blocked;
    _x = _penPosition.x;
    _y = _penPosition.y;
    _point = CGPointMake(_bounds.origin.x + (_rotate ? 1 - v : u) * (_bounds.size.width - 1),
                         _bounds.origin.y + (_rotate ? u : v) * (_bounds.size.height - 1));
    if (!_nearby) [self proximity:YES];
    _pressure = (buttons & 1) ? MIN(word(p + 6), MaxPressure) : 0;
    [self buttons:(buttons & 6) | (_pressure != 0)];
}

- (void)key:(int)code down:(BOOL)down {
    if (code < 0) return;
    CGEventRef e = CGEventCreateKeyboardEvent(_source, code, down);
    if (!e) return;
    CGEventFlags flags = CGEventSourceFlagsState(kCGEventSourceStateHIDSystemState);
    if (!down) {
        if (code == kVK_Command) flags &= ~kCGEventFlagMaskCommand;
        if (code == kVK_Shift) flags &= ~kCGEventFlagMaskShift;
        if (code == kVK_Option) flags &= ~kCGEventFlagMaskAlternate;
    }
    if (_mods & 1) flags |= kCGEventFlagMaskCommand;
    if (_mods & 2) flags |= kCGEventFlagMaskShift;
    if (_mods & 4) flags |= kCGEventFlagMaskAlternate;
    CGEventSetFlags(e, flags);
    [self send:e];
    CFRelease(e);
}

- (void)shortcut:(uint8_t)usage modifiers:(uint8_t)mods {
    if (_key == usage && _mods == mods) return;
    [self key:keyCode(_key) down:NO];
    const int codes[] = {kVK_Command, kVK_Shift, kVK_Option};
    uint8_t changed = _mods ^ mods;
    _mods = mods;
    for (unsigned i = 0; i < 3; i++)
        if (changed & (1 << i)) [self key:codes[i] down:!!(mods & (1 << i))];
    _key = usage;
    [self key:keyCode(usage) down:YES];
}

- (void)media:(unsigned)usage {
    if (usage == _media) return;
    _media = usage;
    int key;
    switch (usage) {
        case 0xb5: key = NX_KEYTYPE_NEXT; break;
        case 0xb6: key = NX_KEYTYPE_PREVIOUS; break;
        case 0xcd: key = NX_KEYTYPE_PLAY; break;
        case 0xe2: key = NX_KEYTYPE_MUTE; break;
        case 0xe9: key = NX_KEYTYPE_SOUND_UP; break;
        case 0xea: key = NX_KEYTYPE_SOUND_DOWN; break;
        default: return;
    }
    for (int state = NX_KEYDOWN; state <= NX_KEYUP; state++) {
        NSEvent *e = [NSEvent otherEventWithType:NSEventTypeSystemDefined location:NSZeroPoint
            modifierFlags:state << 8 timestamp:NSProcessInfo.processInfo.systemUptime
            windowNumber:0 context:nil subtype:NX_SUBTYPE_AUX_CONTROL_BUTTONS
            data1:(key << 16) | (state << 8) data2:-1];
        if (e.CGEvent) [self send:e.CGEvent];
    }
}

- (void)consume:(const uint8_t *)p length:(CFIndex)length {
    if (length < 1) return;
    switch (p[0]) {
        case 5: case 7: if (length == 8) [self pen:p]; break;
        case 2: if (length == 8) [self shortcut:p[3] modifiers:p[1] & 7]; break;
        case 4: if (length >= 3) [self media:word(p + 1)]; break;
    }
}

- (void)reset {
    _inRange = NO;
    _blocked = 0;
    [self leave];
    [self shortcut:0 modifiers:0];
    _media = _samples = _clicks = 0;
}
@end
