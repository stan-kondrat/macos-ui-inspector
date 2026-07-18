// GlassComponents.m — Improved Glass UI components implementation

#import "GlassComponents.h"
#import <QuartzCore/QuartzCore.h>

#pragma mark - Shared helpers

static inline NSBezierPath *GlassRoundedPath(NSRect rect, CGFloat radius)
{
    return [NSBezierPath bezierPathWithRoundedRect:rect
                                           xRadius:radius
                                           yRadius:radius];
}

#pragma mark - GlassBackgroundView

@implementation GlassBackgroundView

- (void)resetCursorRects {
    [super resetCursorRects];
    if (self.isPicking) {
        [self addCursorRect:self.bounds cursor:[NSCursor crosshairCursor]];
    }
}

- (void)setPicking:(BOOL)picking {
    _picking = picking;
    if (picking) {
        [[NSCursor crosshairCursor] push];
    } else {
        [NSCursor pop];
    }
    [self.window invalidateCursorRectsForView:self];
}

- (void)resizeSubviewsWithOldSize:(NSSize)oldSize
{
    [super resizeSubviewsWithOldSize:oldSize];

    if (self.onLayout) {
        self.onLayout();
    }
}

- (NSView *)hitTest:(NSPoint)point
{
    // Allow children to receive events first
    for (NSView *subview in self.subviews.reverseObjectEnumerator) {

        NSPoint localPoint = [self convertPoint:point toView:subview];
        NSView *hit = [subview hitTest:localPoint];

        if (hit) {
            return hit;
        }
    }

    return [super hitTest:point];
}

@end


#pragma mark - GlassButton

@implementation GlassButton

{
    NSTrackingArea *_hoverTrackingArea;
    BOOL _hovered;
}

+ (instancetype)pillButtonWithTitle:(NSString *)title
                             target:(id)target
                             action:(SEL)action
{
    GlassButton *button = [[self alloc] initWithFrame:NSZeroRect];

    button.title = title;
    button.target = target;
    button.action = action;

    button.bordered = NO;
    button.bezelStyle = NSBezelStyleRegularSquare;
    button.focusRingType = NSFocusRingTypeNone;

    button.glassCornerRadius = PANEL_CORNER_RADIUS;

    button.active = NO;
    button.activeTint = NSColor.controlAccentColor;
    button.inactiveTint = NSColor.labelColor;

    button.wantsLayer = YES;

    button.layer.cornerRadius = button.glassCornerRadius;
    button.layer.borderWidth = PANEL_BORDER_WIDTH;
    button.layer.masksToBounds = YES;

    button.accessibilityRole = NSAccessibilityButtonRole;
    button.accessibilityLabel = title;

    [button updateGlassAppearance];

    return button;
}


+ (instancetype)compactButtonWithTitle:(NSString *)title
                                target:(id)target
                                action:(SEL)action
{
    GlassButton *button =
    [self pillButtonWithTitle:title
                       target:target
                       action:action];

    button.glassCornerRadius = 6;
    button.layer.cornerRadius = 6;

    return button;
}


- (void)setActive:(BOOL)active
{
    _active = active;

    [self updateGlassAppearance];
    [self setNeedsDisplay:YES];
}


- (void)updateGlassAppearance
{
    self.wantsLayer = YES;

    NSColor *fill;
    NSColor *border;

    if (self.active) {

        NSColor *accent = self.activeTint ?: NSColor.controlAccentColor;

        fill =
        [accent colorWithAlphaComponent:ALPHA_GLASS_ACTIVE_BG];

        border =
        [accent colorWithAlphaComponent:ALPHA_GLASS_ACTIVE_BD];

    } else {

        fill =
        [NSColor colorWithWhite:0.5
                         alpha:ALPHA_GLASS_INACTIVE_BG];

        border =
        [NSColor colorWithWhite:0.5
                         alpha:ALPHA_GLASS_INACTIVE_BD];
    }

    self.layer.backgroundColor = fill.CGColor;
    self.layer.borderColor = border.CGColor;
}


- (void)animateHover:(BOOL)hovered
{
    _hovered = hovered;

    NSColor *color;

    if (hovered) {
        color =
        [NSColor colorWithWhite:0.5
                         alpha:ALPHA_GLASS_HOVER_BG];
    } else {

        [self updateGlassAppearance];
        return;
    }


    CABasicAnimation *animation =
    [CABasicAnimation animationWithKeyPath:@"backgroundColor"];

    animation.duration = HOVER_ANIM_DUR;
    animation.toValue = (id)color.CGColor;

    [self.layer addAnimation:animation
                      forKey:@"glassHover"];

    self.layer.backgroundColor = color.CGColor;
}


- (void)mouseEntered:(NSEvent *)event
{
    [super mouseEntered:event];

    [[NSCursor pointingHandCursor] set];

    [self animateHover:YES];
}


- (void)mouseExited:(NSEvent *)event
{
    [super mouseExited:event];

    [[NSCursor arrowCursor] set];

    [self animateHover:NO];
}


- (void)updateTrackingAreas
{
    [super updateTrackingAreas];

    if (_hoverTrackingArea) {
        [self removeTrackingArea:_hoverTrackingArea];
    }


    _hoverTrackingArea =
    [[NSTrackingArea alloc]
     initWithRect:self.bounds
     options:NSTrackingMouseEnteredAndExited |
             NSTrackingActiveAlways |
             NSTrackingInVisibleRect
     owner:self
     userInfo:nil];

    [self addTrackingArea:_hoverTrackingArea];
}


- (void)updateLayer
{
    [self updateGlassAppearance];
}

@end



#pragma mark - GlassTableRowView

@implementation GlassTableRowView

{
    NSTrackingArea *_trackingArea;
}


- (NSRect)glassRect
{
    NSRect rect = NSInsetRect(self.bounds, 3, 1);
    rect.size.height -= 1;

    return rect;
}


- (void)drawBackgroundInRect:(NSRect)dirtyRect
{
    // Transparent intentionally.
}


- (void)drawSelectionInRect:(NSRect)dirtyRect
{
    if (!self.selected) {
        return;
    }


    NSBezierPath *path =
    GlassRoundedPath([self glassRect], 6);


    NSColor *color;

    if (self.emphasized) {

        color =
        [NSColor.controlAccentColor
         colorWithAlphaComponent:0.8];

    } else {

        color =
        [NSColor colorWithWhite:0.45
                         alpha:0.5];
    }


    [color setFill];

    [path fill];
}


- (void)drawRect:(NSRect)dirtyRect
{
    [self drawBackgroundInRect:dirtyRect];


    if (self.isHovered && !self.selected) {

        NSBezierPath *path =
        GlassRoundedPath([self glassRect], 6);


        [[NSColor colorWithWhite:0.5
                          alpha:ALPHA_GLASS_INACTIVE_BD]
         setFill];


        [path fill];
    }


    [self drawSelectionInRect:dirtyRect];

    [super drawRect:dirtyRect];
}


- (void)updateTrackingAreas
{
    [super updateTrackingAreas];


    if (_trackingArea) {
        [self removeTrackingArea:_trackingArea];
    }


    _trackingArea =
    [[NSTrackingArea alloc]
     initWithRect:self.bounds
     options:NSTrackingMouseEnteredAndExited |
             NSTrackingActiveInKeyWindow |
             NSTrackingInVisibleRect
     owner:self
     userInfo:nil];


    [self addTrackingArea:_trackingArea];
}


- (void)mouseEntered:(NSEvent *)event
{
    [super mouseEntered:event];

    self.isHovered = YES;

    // Update cell text to white on hover for readability
    NSTableCellView *cell = [self viewAtColumn:0];
    if ([cell isKindOfClass:[NSTableCellView class]]) {
        cell.textField.textColor = [NSColor whiteColor];
    }

    [self setNeedsDisplay:YES];
}


- (void)mouseExited:(NSEvent *)event
{
    [super mouseExited:event];

    self.isHovered = NO;

    // Restore cell text color based on selection
    NSTableCellView *cell = [self viewAtColumn:0];
    if ([cell isKindOfClass:[NSTableCellView class]]) {
        NSTableView *tv = (NSTableView *)self.superview;
        BOOL sel = [tv isRowSelected:[tv rowForView:self]];
        cell.textField.textColor = sel ? [NSColor whiteColor] : [NSColor labelColor];
    }

    [self setNeedsDisplay:YES];
}


- (void)setEmphasized:(BOOL)emphasized
{
    [super setEmphasized:emphasized];

    [self setNeedsDisplay:YES];
}


@end
