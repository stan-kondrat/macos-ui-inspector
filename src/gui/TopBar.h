// TopBar.h — Top toolbar with search, buttons, and title

#import <Cocoa/Cocoa.h>

@class GlassButton;

/// The top toolbar row containing the title, search field, search popup,
/// and action buttons (refresh, pick, pin, pause).
@interface TopBar : NSView

@property (nonatomic, strong, readonly) NSSearchField *searchField;
@property (nonatomic, strong, readonly) NSPopUpButton *searchFieldPopup;
@property (nonatomic, strong, readonly) GlassButton   *refreshButton;
@property (nonatomic, strong, readonly) GlassButton   *pickButton;
@property (nonatomic, strong, readonly) GlassButton   *pinButton;
@property (nonatomic, strong, readonly) GlassButton   *pauseButton;
@property (nonatomic, strong, readonly) GlassButton   *bringToTopButton;
@property (nonatomic, strong, readonly) GlassButton   *mcpButton;

/// Top bar height (public for layout calculations).
+ (CGFloat)barHeight;

@end
