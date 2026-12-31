#import "AreaView.h"

// Physical dimensions from the T501's report 5 descriptor, in thousandths
// of an inch. The two logical axes both run from 0 to 4096.
static const CGFloat tabletAspect = 8000.0 / 5340.0;
static const CGFloat grip = 7;

static CGFloat clamp(CGFloat n, CGFloat lo, CGFloat hi) {
    return MIN(MAX(n, lo), hi);
}

@implementation AreaView {
    Tablet *_tablet;
    NSTextField *_readout;
    NSRect _selection, _original;
    NSPoint _start;
    NSUInteger _edges;
    BOOL _drawing;
}

- (instancetype)initWithFrame:(NSRect)frame tablet:(Tablet *)tablet readout:(NSTextField *)readout {
    if ((self = [super initWithFrame:frame])) {
        _tablet = tablet;
        _readout = readout;
        NSString *saved = [NSUserDefaults.standardUserDefaults stringForKey:@"ActiveArea"];
        if (saved) tablet.activeArea = NSRectFromString(saved);
        [self preview:tablet.activeArea];
    }
    return self;
}

- (BOOL)isFlipped { return YES; }

- (NSRect)surface {
    CGFloat w = MIN(self.bounds.size.width - 20, (self.bounds.size.height - 20) * tabletAspect);
    CGFloat h = w / tabletAspect;
    return NSMakeRect(NSMidX(self.bounds) - w / 2, NSMidY(self.bounds) - h / 2, w, h);
}

- (NSPoint)viewPoint:(NSPoint)p {
    NSRect r = self.surface;
    return NSMakePoint(r.origin.x + p.x * r.size.width / MaxPosition,
                       r.origin.y + p.y * r.size.height / MaxPosition);
}

- (NSRect)box {
    NSPoint a = [self viewPoint:_selection.origin];
    NSPoint b = [self viewPoint:NSMakePoint(NSMaxX(_selection), NSMaxY(_selection))];
    return NSMakeRect(a.x, a.y, b.x - a.x, b.y - a.y);
}

- (void)preview:(NSRect)rect {
    _selection = rect;
    _readout.stringValue = [NSString stringWithFormat:@"%.1f%% × %.1f%%",
        100 * rect.size.width / MaxPosition, 100 * rect.size.height / MaxPosition];
    self.needsDisplay = YES;
}

// Keep the old mapping throughout a drag so the pen can edit its own area.
- (void)commit:(NSRect)rect {
    _tablet.activeArea = rect;
    [self preview:_tablet.activeArea];
    [NSUserDefaults.standardUserDefaults setObject:NSStringFromRect(_selection) forKey:@"ActiveArea"];
    [self.window invalidateCursorRectsForView:self];
}

- (void)centreArea:(id)sender {
    NSRect r = _selection;
    r.origin = NSMakePoint(round((MaxPosition - r.size.width) / 2),
                           round((MaxPosition - r.size.height) / 2));
    [self commit:r];
}

- (void)matchDisplay:(id)sender {
    CGSize screen = _tablet.bounds.size;
    if (screen.width <= 0 || screen.height <= 0) return;
    CGFloat aspect = (_tablet.rotate ? screen.height / screen.width : screen.width / screen.height) / tabletAspect;
    CGFloat w = round(MIN(_selection.size.width, _selection.size.height * aspect));
    CGFloat h = round(w / aspect);
    if (MIN(w, h) < MinSpan) {
        w = round(MinSpan * MAX(1, aspect));
        h = round(MinSpan * MAX(1, 1 / aspect));
    }
    [self commit:NSMakeRect(clamp(round(NSMidX(_selection) - w / 2), 0, MaxPosition - w),
                            clamp(round(NSMidY(_selection) - h / 2), 0, MaxPosition - h), w, h)];
}

- (void)fullArea:(id)sender { [self commit:FullArea]; }

- (void)drawRect:(NSRect)dirty {
    NSRect surface = self.surface, box = self.box;
    [NSColor.controlBackgroundColor setFill];
    NSRectFill(surface);
    [[NSColor.secondaryLabelColor colorWithAlphaComponent:0.12] setFill];
    NSRectFillUsingOperation(surface, NSCompositingOperationSourceOver);
    [NSColor.controlBackgroundColor setFill];
    NSRectFill(box);
    NSColor *accent = NSColor.controlAccentColor;
    [[accent colorWithAlphaComponent:0.14] setFill];
    NSRectFillUsingOperation(box, NSCompositingOperationSourceOver);
    NSBezierPath *grid = [NSBezierPath bezierPathWithRect:surface];
    for (int i = 1; i < 4; i++) {
        CGFloat x = NSMinX(surface) + surface.size.width * i / 4;
        CGFloat y = NSMinY(surface) + surface.size.height * i / 4;
        [grid moveToPoint:NSMakePoint(x, NSMinY(surface))];
        [grid lineToPoint:NSMakePoint(x, NSMaxY(surface))];
        [grid moveToPoint:NSMakePoint(NSMinX(surface), y)];
        [grid lineToPoint:NSMakePoint(NSMaxX(surface), y)];
    }
    [NSColor.separatorColor setStroke];
    [grid stroke];
    [accent setStroke];
    NSBezierPath *outline = [NSBezierPath bezierPathWithRect:box];
    outline.lineWidth = 2;
    [outline stroke];
    [NSColor.whiteColor setFill];
    for (int i = 0; i <= 2; i++) {
        for (int j = 0; j <= 2; j++) {
            if (i == 1 && j == 1) continue;
            CGFloat x = NSMinX(box) + box.size.width * i / 2;
            CGFloat y = NSMinY(box) + box.size.height * j / 2;
            NSBezierPath *handle = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x-4, y-4, 8, 8)];
            handle.lineWidth = 1.5;
            [handle fill];
            [handle stroke];
        }
    }
    if (_tablet.inRange) {
        NSPoint p = [self viewPoint:_tablet.penPosition];
        NSBezierPath *dot = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x-5, p.y-5, 10, 10)];
        [(_tablet.nearby ? NSColor.labelColor : NSColor.systemOrangeColor) setFill];
        [NSColor.controlBackgroundColor setStroke];
        dot.lineWidth = 1.5;
        [dot fill];
        [dot stroke];
    }
}

- (void)resetCursorRects {
    NSRect b = self.box;
    [self addCursorRect:NSInsetRect(b, grip, grip) cursor:NSCursor.openHandCursor];
    for (int i = -1; i <= 1; i++) {
        for (int j = -1; j <= 1; j++) {
            if (!i && !j) continue;
            NSUInteger position = (i < 0 ? NSCursorFrameResizePositionLeft : i > 0 ? NSCursorFrameResizePositionRight : 0)
                                | (j < 0 ? NSCursorFrameResizePositionTop : j > 0 ? NSCursorFrameResizePositionBottom : 0);
            NSRect r = NSInsetRect(b, grip, grip);
            if (i) { r.origin.x = (i < 0 ? NSMinX(b) : NSMaxX(b)) - grip; r.size.width = 2 * grip; }
            if (j) { r.origin.y = (j < 0 ? NSMinY(b) : NSMaxY(b)) - grip; r.size.height = 2 * grip; }
            [self addCursorRect:r cursor:[NSCursor frameResizeCursorFromPosition:position
                                               inDirections:NSCursorFrameResizeDirectionsAll]];
        }
    }
}

- (void)mouseDown:(NSEvent *)event {
    _start = [self convertPoint:event.locationInWindow fromView:nil];
    _original = _selection;
    NSRect b = self.box;
    _edges = 0;
    _drawing = !NSPointInRect(_start, NSInsetRect(b, -grip, -grip));
    if (_drawing) return;
    if (fabs(_start.x - NSMinX(b)) <= grip) _edges |= NSCursorFrameResizePositionLeft;
    if (fabs(_start.x - NSMaxX(b)) <= grip) _edges |= NSCursorFrameResizePositionRight;
    if (fabs(_start.y - NSMinY(b)) <= grip) _edges |= NSCursorFrameResizePositionTop;
    if (fabs(_start.y - NSMaxY(b)) <= grip) _edges |= NSCursorFrameResizePositionBottom;
}

- (void)mouseDragged:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    NSRect s = self.surface;
    CGFloat sx = MaxPosition / s.size.width, sy = MaxPosition / s.size.height;
    CGFloat dx = round((p.x - _start.x) * sx), dy = round((p.y - _start.y) * sy);
    NSRect r = _original;
    if (_drawing) {
        CGFloat x = clamp(round((_start.x - s.origin.x) * sx), 0, MaxPosition);
        CGFloat y = clamp(round((_start.y - s.origin.y) * sy), 0, MaxPosition);
        r = CGRectStandardize(NSMakeRect(x, y, clamp(x + dx, 0, MaxPosition) - x,
                                              clamp(y + dy, 0, MaxPosition) - y));
        if (MIN(r.size.width, r.size.height) < MinSpan) r = _original;
    } else if (!_edges) {
        r.origin.x = clamp(r.origin.x + dx, 0, MaxPosition - r.size.width);
        r.origin.y = clamp(r.origin.y + dy, 0, MaxPosition - r.size.height);
    } else {
        CGFloat l = NSMinX(r), t = NSMinY(r), right = NSMaxX(r), bottom = NSMaxY(r);
        if (_edges & NSCursorFrameResizePositionLeft) l = clamp(l + dx, 0, right - MinSpan);
        if (_edges & NSCursorFrameResizePositionTop) t = clamp(t + dy, 0, bottom - MinSpan);
        if (_edges & NSCursorFrameResizePositionRight) right = clamp(right + dx, l + MinSpan, MaxPosition);
        if (_edges & NSCursorFrameResizePositionBottom) bottom = clamp(bottom + dy, t + MinSpan, MaxPosition);
        r = NSMakeRect(l, t, right - l, bottom - t);
    }
    [self preview:r];
}

- (void)mouseUp:(NSEvent *)event { [self commit:_selection]; }
@end
