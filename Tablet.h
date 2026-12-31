#import <AppKit/AppKit.h>
#import <IOKit/hid/IOHIDLib.h>

enum { Vendor = 0x08f2, Product = 0x6811, MaxPosition = 4096, MaxPressure = 2047,
       MinSpan = 256 };
static const CGRect FullArea = {{0, 0}, {MaxPosition, MaxPosition}};

// The other USB interface has the same VID/PID but only mouse/vendor reports.
IOHIDManagerRef CreateTabletManager(void);

@interface Tablet : NSObject
@property CGRect bounds;
// Physical pen coordinates, before display mapping or rotation.
@property (nonatomic) CGRect activeArea;
@property (readonly) CGPoint penPosition;
@property (readonly) BOOL inRange;
@property BOOL rotate;
@property (readonly) unsigned pressure;
@property (readonly) BOOL nearby;
@property (readonly) NSUInteger samples;
- (void)consume:(const uint8_t *)bytes length:(CFIndex)length;
- (void)reset;
// Synchronous, borrowed event. Overridden in the offline test.
- (void)send:(CGEventRef)event;
@end
