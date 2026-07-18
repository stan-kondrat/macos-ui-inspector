// GlassComponents.h — Glass UI components for macOS UI Inspector
// GlassBackgroundView, GlassButton, GlassTableRowView

#import <Cocoa/Cocoa.h>

// Style constants used by glass components
static const CGFloat PANEL_CORNER_RADIUS = 10;
static const CGFloat PANEL_BORDER_WIDTH = 0.5;
static const NSTimeInterval HOVER_ANIM_DUR = 0.15;

#define ALPHA_GLASS_INACTIVE_BG   0.08
#define ALPHA_GLASS_INACTIVE_BD   0.12
#define ALPHA_GLASS_HOVER_BG     0.18
#define ALPHA_GLASS_ACTIVE_BG    0.25
#define ALPHA_GLASS_ACTIVE_BD    0.40

// ── GlassBackgroundView: root visual effect + layout callback ──
@interface GlassBackgroundView : NSVisualEffectView
@property (copy) void (^onLayout)(void);
@property (nonatomic, assign, getter=isPicking) BOOL picking;
@end

// ── GlassButton: layer-backed button with modern style + active toggle ──
@interface GlassButton : NSButton
@property (assign) CGFloat glassCornerRadius;
@property (nonatomic, assign, getter=isActive) BOOL active;
@property (strong) NSColor *activeTint;
@property (strong) NSColor *inactiveTint;
- (void)updateGlassAppearance;
+ (instancetype)pillButtonWithTitle:(NSString *)title target:(id)target action:(SEL)action;
+ (instancetype)compactButtonWithTitle:(NSString *)title target:(id)target action:(SEL)action;
@end

// ── GlassTableRowView: subtle selection/hover glow ──
@interface GlassTableRowView : NSTableRowView
@property (assign) BOOL isHovered;
@end
