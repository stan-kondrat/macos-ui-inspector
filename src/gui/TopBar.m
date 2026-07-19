// TopBar.m — Top toolbar with search, buttons, and title

#import "TopBar.h"
#import "GlassComponents.h"

/// Hard-coded constants to match the original main.m layout.
#define BAR_HEIGHT    44
#define TITLE_INSET   16
#define CTRL_HEIGHT   24
#define BUTTON_W      28
#define SEARCH_W      160
#define POPUP_W       80
#define TITLE_W       140
#define LABEL_TOP     2

@interface TopBar ()
@property (nonatomic, strong) NSTextField  *titleLabel;
@property (nonatomic, strong) NSSearchField *searchField;
@property (nonatomic, strong) NSPopUpButton *searchFieldPopup;
@property (nonatomic, strong) GlassButton   *refreshButton;
@property (nonatomic, strong) GlassButton   *pickButton;
@property (nonatomic, strong) GlassButton   *pinButton;
@property (nonatomic, strong) GlassButton   *pauseButton;
@property (nonatomic, strong) GlassButton   *bringToTopButton;
@property (nonatomic, strong) GlassButton   *mcpButton;
@end

@implementation TopBar

+ (CGFloat)barHeight {
    return BAR_HEIGHT;
}

- (instancetype)initWithFrame:(NSRect)frame {
    if (self = [super initWithFrame:frame]) {
        [self _setup];
    }
    return self;
}

- (void)_setup {
    self.wantsLayer = YES;

    // Title
    _titleLabel = [[NSTextField alloc] initWithFrame:NSZeroRect];
    [_titleLabel setStringValue:@"🖥 macOS UI Inspector"];
    [_titleLabel setBordered:NO];
    [_titleLabel setDrawsBackground:NO];
    [_titleLabel setEditable:NO];
    [_titleLabel setSelectable:NO];
    [_titleLabel setBackgroundColor:[NSColor clearColor]];
    [_titleLabel setFont:[NSFont boldSystemFontOfSize:12]];
    [_titleLabel setTextColor:[NSColor labelColor]];
    [self addSubview:_titleLabel];

    // Search field
    _searchField = [[NSSearchField alloc] initWithFrame:NSZeroRect];
    [_searchField setPlaceholderString:@"Search tree…"];
    [_searchField setSendsWholeSearchString:NO];
    [_searchField setSendsSearchStringImmediately:YES];
    [self addSubview:_searchField];

    // Search popup
    _searchFieldPopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [_searchFieldPopup addItemsWithTitles:@[@"Role", @"Title", @"Value"]];
    [_searchFieldPopup selectItemAtIndex:1];
    [self addSubview:_searchFieldPopup];

    // Toolbar buttons
    _refreshButton = [GlassButton compactButtonWithTitle:@"↻" target:nil action:NULL];
    [_refreshButton setFont:[NSFont systemFontOfSize:13]];
    [_refreshButton setToolTip:@"Refresh applications"];
    [self addSubview:_refreshButton];

    _pickButton = [GlassButton compactButtonWithTitle:@"🎯" target:nil action:NULL];
    [_pickButton setFont:[NSFont systemFontOfSize:13]];
    [_pickButton setToolTip:@"Pick element from screen"];
    [self addSubview:_pickButton];

    _pinButton = [GlassButton compactButtonWithTitle:@"📌" target:nil action:NULL];
    [_pinButton setFont:[NSFont systemFontOfSize:13]];
    [_pinButton setToolTip:@"Always on top"];
    [self addSubview:_pinButton];

    _pauseButton = [GlassButton compactButtonWithTitle:@"⏸" target:nil action:NULL];
    [_pauseButton setFont:[NSFont systemFontOfSize:13]];
    [_pauseButton setToolTip:@"Pause UI scanning"];
    [self addSubview:_pauseButton];

    _bringToTopButton = [GlassButton compactButtonWithTitle:@"↑" target:nil action:NULL];
    [_bringToTopButton setFont:[NSFont systemFontOfSize:15]];
    [_bringToTopButton setToolTip:@"Bring selected app to front"];
    [self addSubview:_bringToTopButton];

    _mcpButton = [GlassButton compactButtonWithTitle:@"MCP" target:nil action:NULL];
    [_mcpButton setFont:[NSFont boldSystemFontOfSize:11]];
    [_mcpButton setToolTip:@"MCP Server Configuration"];
    [self addSubview:_mcpButton];
}

- (void)resizeSubviewsWithOldSize:(NSSize)oldSize {
    [super resizeSubviewsWithOldSize:oldSize];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;

    // Items are centered horizontally as a group with a left offset for traffic lights
    CGFloat totalW = TITLE_W + 8 + SEARCH_W + 4 + POPUP_W + 6
                     + BUTTON_W + 2 + BUTTON_W + 2 + BUTTON_W + 2 + BUTTON_W + 2 + BUTTON_W + 4 + 50;
    CGFloat startX = (w - totalW) / 2.0 + 60;
    if (startX < 80) startX = 80;
    CGFloat bx = startX;

    CGFloat ctrlY = (h - CTRL_HEIGHT) / 2.0;

    _titleLabel.frame = NSMakeRect(bx, ctrlY + LABEL_TOP, TITLE_W, 20);
    bx += TITLE_W + 8;

    _searchField.frame = NSMakeRect(bx, ctrlY, SEARCH_W, CTRL_HEIGHT);
    bx += SEARCH_W + 4;

    _searchFieldPopup.frame = NSMakeRect(bx, ctrlY, POPUP_W, CTRL_HEIGHT);
    bx += POPUP_W + 6;

    _pickButton.frame       = NSMakeRect(bx, ctrlY, BUTTON_W, CTRL_HEIGHT); bx += BUTTON_W + 2;
    _bringToTopButton.frame = NSMakeRect(bx, ctrlY, BUTTON_W, CTRL_HEIGHT); bx += BUTTON_W + 2;
    _pinButton.frame        = NSMakeRect(bx, ctrlY, BUTTON_W, CTRL_HEIGHT); bx += BUTTON_W + 2;
    _pauseButton.frame = NSMakeRect(bx, ctrlY, BUTTON_W, CTRL_HEIGHT); bx += BUTTON_W + 2;
    _refreshButton.frame = NSMakeRect(bx, ctrlY, BUTTON_W, CTRL_HEIGHT); bx += BUTTON_W + 4;
    _mcpButton.frame = NSMakeRect(bx, ctrlY, 50, CTRL_HEIGHT);
}

@end
