// LogPanel.m — Bottom log output panel

#import "LogPanel.h"
#import "GlassComponents.h"

@interface LogPanel ()
@property (nonatomic, strong) NSVisualEffectView *glassView;
@property (nonatomic, strong) NSScrollView       *scrollView;
@property (nonatomic, strong) NSTextView         *textView;
@end

@implementation LogPanel

- (instancetype)initWithFrame:(NSRect)frame {
    if (self = [super initWithFrame:frame]) {
        [self _setup];
    }
    return self;
}

- (void)_setup {
    self.wantsLayer = YES;

    // Glass container
    _glassView = [[NSVisualEffectView alloc] initWithFrame:NSZeroRect];
    [_glassView setMaterial:NSVisualEffectMaterialHUDWindow];
    [_glassView setState:NSVisualEffectStateActive];
    [_glassView setBlendingMode:NSVisualEffectBlendingModeWithinWindow];
    [_glassView setWantsLayer:YES];
    _glassView.layer.cornerRadius = PANEL_CORNER_RADIUS;
    _glassView.layer.masksToBounds = YES;
    _glassView.layer.borderWidth = PANEL_BORDER_WIDTH;
    _glassView.layer.borderColor = [[NSColor colorWithWhite:0.5 alpha:ALPHA_GLASS_INACTIVE_BD] CGColor];
    _glassView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [self addSubview:_glassView];

    // Scroll view
    _scrollView = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    [_scrollView setHasVerticalScroller:YES];
    [_scrollView setAutohidesScrollers:YES];
    [_scrollView setScrollerStyle:NSScrollerStyleOverlay];
    [_scrollView setDrawsBackground:NO];
    [_scrollView setBorderType:NSNoBorder];
    [[_scrollView contentView] setDrawsBackground:NO];
    [[_scrollView contentView] setBackgroundColor:[NSColor clearColor]];
    _scrollView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [_glassView addSubview:_scrollView];

    // Text view
    _textView = [[NSTextView alloc] initWithFrame:NSZeroRect];
    [_textView setEditable:NO];
    [_textView setSelectable:YES];
    [_textView setFont:[NSFont monospacedSystemFontOfSize:10 weight:NSFontWeightRegular]];
    [_textView setBackgroundColor:[NSColor clearColor]];
    [_textView setTextColor:[NSColor whiteColor]];
    [_textView setString:@""];
    [_scrollView setDocumentView:_textView];
}

- (void)resizeSubviewsWithOldSize:(NSSize)oldSize {
    [super resizeSubviewsWithOldSize:oldSize];
    _glassView.frame = self.bounds;
    _scrollView.frame = _glassView.bounds;
}

- (void)appendLine:(NSString *)line {
    [self.textView.textStorage appendAttributedString:
        [[NSAttributedString alloc] initWithString:line
            attributes:@{NSForegroundColorAttributeName: [NSColor whiteColor]}]];
    [self.textView scrollRangeToVisible:NSMakeRange(self.textView.textStorage.length, 0)];
}

- (void)clear {
    [self.textView setString:@""];
}

@end
