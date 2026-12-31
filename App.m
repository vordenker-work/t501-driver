#import "Tablet.h"
#import "AreaView.h"
#import <IOKit/hidsystem/IOHIDLib.h>

@interface Driver : NSObject <NSApplicationDelegate> {
    NSWindow *_window;
    NSStatusItem *_item;
    NSTextField *_status, *_reading;
    NSProgressIndicator *_meter;
    AreaView *_area;
    NSPopUpButton *_screen;
    NSButton *_rotate, *_listen, *_post;
    Tablet *_tablet;
    IOHIDManagerRef _manager;
    IOHIDDeviceRef _device;
    uint8_t _buffer[8];
    BOOL _open, _sleeping;
    IOReturn _error, _orientation;
    NSTimeInterval _lastRefresh;
}
@end

@implementation Driver

- (void)refreshMeter {
    if (!_window.visible) return;
    unsigned p = _tablet.pressure;
    _meter.doubleValue = p;
    _reading.stringValue = _tablet.nearby ?
        [NSString stringWithFormat:@"Pen pressure: %u / %d", p, MaxPressure] :
        (_tablet.inRange ? @"Pen outside active area" : @"Pen out of range");
    _area.needsDisplay = YES;
    _lastRefresh = NSProcessInfo.processInfo.systemUptime;
}

static void report(void *context, IOReturn result, void *sender, IOHIDReportType type,
                   uint32_t reportID, uint8_t *bytes, CFIndex length) {
    Driver *app = (__bridge Driver *)context;
    if (!app->_open || sender != app->_device || type != kIOHIDReportTypeInput) return;
    if (result != kIOReturnSuccess) {
        [app->_tablet reset];
    } else if (length > 0 && length <= (CFIndex)sizeof(app->_buffer) && reportID == bytes[0]) {
        [app->_tablet consume:bytes length:length];
    }
    if (app->_window.visible && (!app->_tablet.inRange ||
            NSProcessInfo.processInfo.systemUptime - app->_lastRefresh > 1.0 / 30))
        [app refreshMeter];
}

- (void)stop {
    if (!_open) return;
    _open = NO;
    [_tablet reset];
    IOHIDDeviceUnscheduleFromRunLoop(_device, CFRunLoopGetMain(), kCFRunLoopCommonModes);
    IOHIDDeviceClose(_device, kIOHIDOptionsTypeNone);
}

- (void)start {
    // Seize only the composite pen interface: macOS must not generate an
    // extra click for a stroke that we are translating ourselves.
    _error = IOHIDDeviceOpen(_device, kIOHIDOptionsTypeSeizeDevice);
    if (_error) return;
    _open = YES;
    IOHIDDeviceRegisterInputReportCallback(_device, _buffer, sizeof(_buffer), report, (__bridge void *)self);
    IOHIDDeviceScheduleWithRunLoop(_device, CFRunLoopGetMain(), kCFRunLoopCommonModes);
    // Original T501 landscape command. Rotate in software for portrait use.
    const uint8_t landscape[] = {8, 6, 0, 0, 0, 0, 0, 0};
    _orientation = IOHIDDeviceSetReport(_device, kIOHIDReportTypeFeature, 8, landscape, sizeof(landscape));
}

- (void)update {
    BOOL input = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted;
    BOOL output = CGPreflightPostEventAccess();
    _listen.enabled = !input;
    _post.enabled = !output;
    if (!_device || _sleeping || !input || !output) [self stop];
    else if (!_open && !_error) [self start];
    if (!_device) _status.stringValue = @"Waiting for a T501 USB tablet.";
    else if (!input || !output) _status.stringValue = @"T501 connected. Enable the permissions below.";
    else if (_error) _status.stringValue = [NSString stringWithFormat:
        @"Cannot open T501 (0x%08x). Quit other drivers and retry.", _error];
    else if (!_tablet.samples && _orientation) _status.stringValue = [NSString stringWithFormat:
        @"Orientation command failed (0x%08x). Try the pen.", _orientation];
    else if (!_tablet.samples) _status.stringValue = @"T501 connected. Bring the pen near the tablet.";
    else _status.stringValue = @"T501 active.";
    [self refreshMeter];
}

static void found(void *context, IOReturn result, void *sender, IOHIDDeviceRef device) {
    Driver *app = (__bridge Driver *)context;
    if (result || app->_device) return;
    NSNumber *size = (__bridge NSNumber *)IOHIDDeviceGetProperty(device, CFSTR(kIOHIDMaxInputReportSizeKey));
    if (size.integerValue != (NSInteger)sizeof(app->_buffer)) return;
    app->_device = (IOHIDDeviceRef)CFRetain(device);
    app->_error = 0;
    [app update];
}

static void removed(void *context, IOReturn result, void *sender, IOHIDDeviceRef device) {
    Driver *app = (__bridge Driver *)context;
    if (app->_device != device) return;
    [app stop];
    CFRelease(app->_device);
    app->_device = NULL;
    [app update];
}

- (void)retry:(id)sender {
    [self stop];
    _error = 0;
    [self update];
}

- (void)sleep:(NSNotification *)note {
    _sleeping = YES;
    [self stop];
}

- (void)wake:(NSNotification *)note {
    _sleeping = NO;
    [self retry:nil];
}

- (void)permissions:(NSButton *)sender {
    BOOL input = sender == _listen;
    if (input) IOHIDRequestAccess(kIOHIDRequestTypeListenEvent);
    else CGRequestPostEventAccess();
    NSString *pane = input ? @"Privacy_ListenEvent" : @"Privacy_Accessibility";
    NSString *url = [@"x-apple.systempreferences:com.apple.preference.security?" stringByAppendingString:pane];
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:url]];
}

- (void)mapScreen {
    [_tablet reset];
    CGDirectDisplayID display = [_screen.selectedItem.representedObject unsignedIntValue];
    _tablet.bounds = CGDisplayBounds(display ?: CGMainDisplayID());
    _tablet.rotate = _rotate.state == NSControlStateValueOn;
}

- (void)changeMapping:(id)sender {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setObject:_screen.selectedItem.representedObject forKey:@"Display"];
    [defaults setBool:_rotate.state == NSControlStateValueOn forKey:@"Rotate"];
    [self mapScreen];
}

- (void)applicationDidChangeScreenParameters:(NSNotification *)note {
    [self listScreens];
}

- (void)listScreens {
    if (!_screen) return;
    [_screen removeAllItems];
    [_screen addItemWithTitle:@"Main display"];
    _screen.lastItem.representedObject = @0;
    NSNumber *saved = [NSUserDefaults.standardUserDefaults objectForKey:@"Display"];
    for (NSScreen *screen in NSScreen.screens) {
        NSNumber *number = screen.deviceDescription[@"NSScreenNumber"];
        NSString *name = [NSString stringWithFormat:@"%ld: %@", (long)_screen.numberOfItems, screen.localizedName];
        [_screen addItemWithTitle:name];
        _screen.lastItem.representedObject = number;
        if ([saved isEqual:number]) [_screen selectItem:_screen.lastItem];
    }
    [self mapScreen];
}

- (NSTextField *)label:(NSString *)text y:(CGFloat)y {
    NSTextField *label = [NSTextField labelWithString:text];
    label.frame = NSMakeRect(22, y, 396, 20);
    [_window.contentView addSubview:label];
    return label;
}

- (NSButton *)button:(NSString *)name action:(SEL)action x:(CGFloat)x width:(CGFloat)width {
    NSButton *button = [NSButton buttonWithTitle:name target:self action:action];
    button.frame = NSMakeRect(x, 559, width, 32);
    [_window.contentView addSubview:button];
    return button;
}

- (void)makeWindow {
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 440, 642)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
        backing:NSBackingStoreBuffered defer:NO];
    _window.releasedWhenClosed = NO;
    _window.title = @"T501 Tablet";
    [_window center];
    _status = [self label:@"" y:603];
    _listen = [self button:@"Input Monitoring…" action:@selector(permissions:) x:16 width:164];
    _post = [self button:@"Accessibility…" action:@selector(permissions:) x:180 width:146];
    [self button:@"Retry" action:@selector(retry:) x:332 width:92];
    [self label:@"Display" y:514];
    _screen = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(88, 509, 332, 30) pullsDown:NO];
    _screen.target = self;
    _screen.action = @selector(changeMapping:);
    [_window.contentView addSubview:_screen];
    _rotate = [NSButton checkboxWithTitle:@"Rotate pen coordinates 90° clockwise"
                                   target:self action:@selector(changeMapping:)];
    _rotate.frame = NSMakeRect(90, 481, 326, 22);
    _rotate.state = [NSUserDefaults.standardUserDefaults boolForKey:@"Rotate"];
    [_window.contentView addSubview:_rotate];
    [self listScreens];
    NSTextField *heading = [self label:@"Active area" y:444];
    heading.font = [NSFont boldSystemFontOfSize:13];
    NSTextField *size = [self label:@"" y:444];
    size.frame = NSMakeRect(225, 444, 193, 20);
    size.alignment = NSTextAlignmentRight;
    size.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular];
    NSTextField *help = [self label:@"Drag an edge to resize, or drag inside to move the area." y:423];
    help.textColor = NSColor.secondaryLabelColor;
    _area = [[AreaView alloc] initWithFrame:NSMakeRect(24, 144, 392, 268) tablet:_tablet readout:size];
    [_window.contentView addSubview:_area];
    NSStackView *actions = [NSStackView stackViewWithViews:@[
        [NSButton buttonWithTitle:@"Match display" target:_area action:@selector(matchDisplay:)],
        [NSButton buttonWithTitle:@"Centre" target:_area action:@selector(centreArea:)],
        [NSButton buttonWithTitle:@"Full tablet" target:_area action:@selector(fullArea:)]
    ]];
    actions.distribution = NSStackViewDistributionFillEqually;
    actions.frame = NSMakeRect(24, 104, 392, 32);
    [_window.contentView addSubview:actions];
    _reading = [self label:@"Pen pressure" y:71];
    _meter = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(22, 49, 396, 16)];
    _meter.indeterminate = NO;
    _meter.maxValue = MaxPressure;
    [_window.contentView addSubview:_meter];
    NSTextField *hint = [self label:@"Closing this window keeps T501 running in the menu bar." y:18];
    hint.textColor = NSColor.secondaryLabelColor;
    hint.font = [NSFont systemFontOfSize:12];
}

- (void)show:(id)sender {
    [NSApp activate];
    [_window makeKeyAndOrderFront:nil];
    [self refreshMeter];
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)app hasVisibleWindows:(BOOL)visible {
    [self show:nil];
    return YES;
}

- (void)applicationDidFinishLaunching:(NSNotification *)note {
    _tablet = [Tablet new];
    [self makeWindow];
    _item = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    _item.button.image = [NSImage imageWithSystemSymbolName:@"opticaldisc" accessibilityDescription:@"T501 Tablet"];
    _item.button.toolTip = @"T501 Tablet";
    NSMenu *menu = [NSMenu new];
    [menu addItemWithTitle:@"Tablet settings…" action:@selector(show:) keyEquivalent:@""].target = self;
    [menu addItemWithTitle:@"Quit T501 Tablet" action:@selector(terminate:) keyEquivalent:@"q"];
    _item.menu = menu;
    NSNotificationCenter *nc = NSWorkspace.sharedWorkspace.notificationCenter;
    [nc addObserver:self selector:@selector(sleep:) name:NSWorkspaceWillSleepNotification object:nil];
    [nc addObserver:self selector:@selector(wake:) name:NSWorkspaceDidWakeNotification object:nil];
    _manager = CreateTabletManager();
    IOHIDManagerRegisterDeviceMatchingCallback(_manager, found, (__bridge void *)self);
    IOHIDManagerRegisterDeviceRemovalCallback(_manager, removed, (__bridge void *)self);
    IOHIDManagerScheduleWithRunLoop(_manager, CFRunLoopGetMain(), kCFRunLoopCommonModes);
    [self update];
    [self show:nil];
    [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
        [self update];
    }];
}

- (void)applicationWillTerminate:(NSNotification *)note {
    [self stop];
    IOHIDManagerUnscheduleFromRunLoop(_manager, CFRunLoopGetMain(), kCFRunLoopCommonModes);
    if (_device) CFRelease(_device);
    CFRelease(_manager);
}
@end

int main(void) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        __attribute__((objc_precise_lifetime)) Driver *driver = [Driver new];
        app.delegate = driver;
        [app run];
        app.delegate = nil;
    }
}
