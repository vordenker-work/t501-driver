#import "Tablet.h"

@interface AreaView : NSView
- (instancetype)initWithFrame:(NSRect)frame tablet:(Tablet *)tablet readout:(NSTextField *)readout;
- (void)centreArea:(id)sender;
- (void)matchDisplay:(id)sender;
- (void)fullArea:(id)sender;
@end
