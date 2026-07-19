// AppListPanel.m — left sidebar: flat application list
// Custom row drawing: app name on left, PID on right (like TrackRowView).

#import "AppListPanel.h"
#import "../core/AXAppInfo.h"
#import "GlassComponents.h"

static const CGFloat ROW_HEIGHT      = 24;
static const CGFloat TEXT_LEFT       = 6;
static const CGFloat TEXT_TOP        = 3;
static const CGFloat RIGHT_MARGIN    = 10;
static const CGFloat SEPARATOR_ALPHA = 0.08;

#pragma mark - Custom row view

@interface _AppRowView : NSView
@property (nonatomic, copy)   NSString *name;
@property (nonatomic, assign) int       pid;
@property (nonatomic, assign, getter=isSelected) BOOL selected;
@end

@implementation _AppRowView

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) self.wantsLayer = YES;
    return self;
}

- (void)setSelected:(BOOL)s {
    _selected = s;
    [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];
    NSRect b = self.bounds;

    // Right side: PID
    NSString *pidStr = [NSString stringWithFormat:@"PID %d", self.pid];
    NSDictionary *pidAttrs = @{
        NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:10 weight:NSFontWeightRegular],
        NSForegroundColorAttributeName: self.isSelected
            ? [NSColor selectedControlTextColor] : [NSColor secondaryLabelColor]
    };
    NSSize pidSize = [pidStr sizeWithAttributes:pidAttrs];
    CGFloat pidW = MIN(pidSize.width, NSWidth(b) * 0.4);
    CGFloat pidX = NSWidth(b) - pidW - RIGHT_MARGIN;

    NSMutableParagraphStyle *pidP = [[NSParagraphStyle defaultParagraphStyle] mutableCopy];
    pidP.alignment = NSTextAlignmentRight;
    pidP.lineBreakMode = NSLineBreakByTruncatingTail;
    NSMutableDictionary *pidDraw = [pidAttrs mutableCopy];
    pidDraw[NSParagraphStyleAttributeName] = pidP;
    [pidStr drawInRect:NSMakeRect(pidX, TEXT_TOP, pidW, 16) withAttributes:pidDraw];

    // Left side: app name
    NSColor *nameColor = self.isSelected ? [NSColor selectedControlTextColor] : [NSColor labelColor];
    CGFloat nameMaxW = MAX(20, pidX - TEXT_LEFT - 4);
    NSMutableParagraphStyle *nameP = [[NSParagraphStyle defaultParagraphStyle] mutableCopy];
    nameP.lineBreakMode = NSLineBreakByTruncatingTail;
    NSDictionary *nameAttrs = @{
        NSFontAttributeName: [NSFont boldSystemFontOfSize:12],
        NSForegroundColorAttributeName: nameColor,
        NSParagraphStyleAttributeName: nameP
    };
    [self.name drawInRect:NSMakeRect(TEXT_LEFT, TEXT_TOP, nameMaxW, 18) withAttributes:nameAttrs];

    // Bottom separator
    [[NSColor colorWithWhite:0.5 alpha:SEPARATOR_ALPHA] setFill];
    NSRectFill(NSMakeRect(0, 0, NSWidth(b), 1));
}

@end

#pragma mark - Data Source

@interface _AppListDataSource : NSObject <NSOutlineViewDataSource, NSOutlineViewDelegate>
@property (nonatomic, weak) id<AppListPanelDelegate> delegate;
@property (nonatomic, strong) NSArray<AXAppInfo *> *apps;
@end

@implementation _AppListDataSource

- (NSInteger)outlineView:(NSOutlineView *)ov numberOfChildrenOfItem:(id)item {
    return item == nil ? (NSInteger)self.apps.count : 0;
}

- (id)outlineView:(NSOutlineView *)ov child:(NSInteger)idx ofItem:(id)item {
    return item == nil ? self.apps[idx] : nil;
}

- (BOOL)outlineView:(NSOutlineView *)ov isItemExpandable:(id)item {
    return NO;
}

- (NSView *)outlineView:(NSOutlineView *)ov viewForTableColumn:(NSTableColumn *)tc item:(id)item {
    AXAppInfo *app = (AXAppInfo *)item;
    _AppRowView *rv = [ov makeViewWithIdentifier:@"AppRow" owner:self];
    if (!rv) {
        rv = [[_AppRowView alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(ov.bounds), ROW_HEIGHT)];
        rv.identifier = @"AppRow";
    }
    rv.name = app.name;
    rv.pid = app.pid;
    rv.selected = [ov isRowSelected:[ov rowForItem:item]];
    return rv;
}

- (NSTableRowView *)outlineView:(NSOutlineView *)ov rowViewForItem:(id)item {
    return [[GlassTableRowView alloc] initWithFrame:NSZeroRect];
}

- (void)outlineViewSelectionDidChange:(NSNotification *)note {
    NSOutlineView *ov = note.object;
    [ov enumerateAvailableRowViewsUsingBlock:^(NSTableRowView *rv, NSInteger r) {
        [rv setNeedsDisplay:YES];
        NSView *cv = [rv viewAtColumn:0];
        if ([cv isKindOfClass:[_AppRowView class]])
            [(id)cv setSelected:[ov isRowSelected:r]];
    }];
    id item = [ov itemAtRow:[ov selectedRow]];
    if ([item isKindOfClass:[AXAppInfo class]])
        [self.delegate appListPanelDidSelectApp:(AXAppInfo *)item];
}

- (BOOL)outlineView:(NSOutlineView *)ov shouldEditTableColumn:(NSTableColumn *)tc item:(id)item {
    return NO;
}

@end

#pragma mark - AppListPanel

@interface AppListPanel ()
@property (nonatomic, strong) NSScrollView       *scrollView;
@property (nonatomic, strong) NSOutlineView      *outlineView;
@property (nonatomic, strong) _AppListDataSource  *dataSource;
@end

@implementation AppListPanel

- (instancetype)initWithFrame:(NSRect)frame {
    if (self = [super initWithFrame:frame]) {
        [self _setup];
    }
    return self;
}

- (void)_setup {
    self.wantsLayer = YES;

    _scrollView = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    [_scrollView setHasVerticalScroller:YES];
    [_scrollView setAutohidesScrollers:YES];
    [_scrollView setScrollerStyle:NSScrollerStyleOverlay];
    [_scrollView setDrawsBackground:NO];
    [_scrollView setBorderType:NSNoBorder];
    [[_scrollView contentView] setDrawsBackground:NO];
    [[_scrollView contentView] setBackgroundColor:[NSColor clearColor]];
    [self addSubview:_scrollView];

    _outlineView = [[NSOutlineView alloc] initWithFrame:NSZeroRect];
    NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"app"];
    [col setResizingMask:NSTableColumnAutoresizingMask];
    [_outlineView addTableColumn:col];
    [_outlineView setHeaderView:nil];
    [_outlineView setIndentationPerLevel:12];
    [_outlineView setRowSizeStyle:NSTableViewRowSizeStyleCustom];
    [_outlineView setUsesAlternatingRowBackgroundColors:NO];
    [_outlineView setBackgroundColor:[NSColor clearColor]];
    [_outlineView setSelectionHighlightStyle:NSTableViewSelectionHighlightStyleNone];
    [_outlineView setFocusRingType:NSFocusRingTypeNone];
    [_outlineView setAllowsEmptySelection:YES];
    [_outlineView setColumnAutoresizingStyle:NSTableViewSequentialColumnAutoresizingStyle];
    [_scrollView setDocumentView:_outlineView];

    _dataSource = [[_AppListDataSource alloc] init];
    [_outlineView setDataSource:_dataSource];
    [_outlineView setDelegate:_dataSource];
}

- (void)setDelegate:(id<AppListPanelDelegate>)delegate {
    _delegate = delegate;
    _dataSource.delegate = delegate;
}

- (void)resizeSubviewsWithOldSize:(NSSize)oldSize {
    [super resizeSubviewsWithOldSize:oldSize];
    _scrollView.frame = self.bounds;
}

- (void)reloadWithApps:(NSArray<AXAppInfo *> *)apps {
    _dataSource.apps = apps;
    [_outlineView reloadData];
}

- (void)selectRow:(NSInteger)row {
    if (row >= 0 && row < (NSInteger)_dataSource.apps.count) {
        [_outlineView selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row]
                  byExtendingSelection:NO];
        [_outlineView scrollRowToVisible:row];
    }
}

@end
