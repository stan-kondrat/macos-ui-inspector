// TreePanel.m — center panel: accessibility element tree

#import "TreePanel.h"
#import "../core/AXElement.h"
#import "GlassComponents.h"

#pragma mark - Data Source

@interface _TreeDataSource : NSObject <NSOutlineViewDataSource, NSOutlineViewDelegate>
@property (nonatomic, weak) id<TreePanelDelegate> delegate;
@property (nonatomic, strong) AXElement *rootElement;
@end

@implementation _TreeDataSource

- (void)reloadWithAppElement:(AXElement *)appElement {
    self.rootElement = appElement;
}

- (NSInteger)outlineView:(NSOutlineView *)ov numberOfChildrenOfItem:(id)item {
    if (item == nil) return self.rootElement ? 1 : 0;
    AXElement *elem = (AXElement *)item;
    if (elem == self.rootElement) return (NSInteger)elem.windows.count;
    return (NSInteger)elem.children.count;
}

- (id)outlineView:(NSOutlineView *)ov child:(NSInteger)i ofItem:(id)item {
    if (item == nil) return self.rootElement;
    AXElement *elem = (AXElement *)item;
    if (elem == self.rootElement) return i < (NSInteger)elem.windows.count ? elem.windows[i] : nil;
    return i < (NSInteger)elem.children.count ? elem.children[i] : nil;
}

- (BOOL)outlineView:(NSOutlineView *)ov isItemExpandable:(id)item {
    AXElement *elem = (AXElement *)item;
    if (elem == self.rootElement) return elem.windows.count > 0;
    return elem.children.count > 0;
}

- (NSView *)outlineView:(NSOutlineView *)ov viewForTableColumn:(NSTableColumn *)tc item:(id)item {
    AXElement *elem = (AXElement *)item;
    NSTableCellView *cell = [ov makeViewWithIdentifier:@"AXTreeCell" owner:self];
    if (!cell) {
        cell = [[NSTableCellView alloc] initWithFrame:NSMakeRect(0, 0, 300, 20)];
        cell.identifier = @"AXTreeCell";
        NSTextField *tf = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 300, 20)];
        [tf setBezeled:NO]; [tf setDrawsBackground:NO]; [tf setEditable:NO]; [tf setSelectable:NO];
        [tf setBackgroundColor:[NSColor clearColor]];
        [tf setFont:[NSFont systemFontOfSize:11]];
        [tf setLineBreakMode:NSLineBreakByTruncatingTail];
        [cell addSubview:tf];
        cell.textField = tf;
    }
    cell.textField.stringValue = elem.summary;
    NSInteger row = [ov rowForItem:item];
    cell.textField.textColor = [ov isRowSelected:row] ? [NSColor whiteColor] : [NSColor labelColor];
    return cell;
}

- (NSTableRowView *)outlineView:(NSOutlineView *)ov rowViewForItem:(id)item {
    return [[GlassTableRowView alloc] initWithFrame:NSZeroRect];
}

- (void)outlineViewSelectionDidChange:(NSNotification *)note {
    NSOutlineView *ov = note.object;
    [ov enumerateAvailableRowViewsUsingBlock:^(NSTableRowView *rv, NSInteger r) {
        [rv setNeedsDisplay:YES];
        NSTableCellView *cell = [rv viewAtColumn:0];
        if ([cell isKindOfClass:[NSTableCellView class]])
            cell.textField.textColor = [ov isRowSelected:r] ? [NSColor whiteColor] : [NSColor labelColor];
    }];
    id item = [ov itemAtRow:[ov selectedRow]];
    if (item && [item isKindOfClass:[AXElement class]])
        [self.delegate treePanelDidSelectElement:(AXElement *)item];
}

- (BOOL)outlineView:(NSOutlineView *)ov shouldEditTableColumn:(NSTableColumn *)tc item:(id)item {
    return NO;
}

@end

#pragma mark - TreePanel

@interface TreePanel ()
@property (nonatomic, strong) NSScrollView   *scrollView;
@property (nonatomic, strong) NSOutlineView  *outlineView;
@property (nonatomic, strong) _TreeDataSource *dataSource;
@end

@implementation TreePanel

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
    [_scrollView setHasHorizontalScroller:YES];
    [_scrollView setAutohidesScrollers:YES];
    [_scrollView setScrollerStyle:NSScrollerStyleOverlay];
    [_scrollView setDrawsBackground:NO];
    [_scrollView setBorderType:NSNoBorder];
    [[_scrollView contentView] setDrawsBackground:NO];
    [[_scrollView contentView] setBackgroundColor:[NSColor clearColor]];
    [self addSubview:_scrollView];

    _outlineView = [[NSOutlineView alloc] initWithFrame:NSZeroRect];
    NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"tree"];
    [col setResizingMask:NSTableColumnAutoresizingMask];
    [_outlineView addTableColumn:col];
    [_outlineView setHeaderView:nil];
    [_outlineView setIndentationPerLevel:14];
    [_outlineView setRowSizeStyle:NSTableViewRowSizeStyleSmall];
    [_outlineView setUsesAlternatingRowBackgroundColors:NO];
    [_outlineView setBackgroundColor:[NSColor clearColor]];
    [_outlineView setSelectionHighlightStyle:NSTableViewSelectionHighlightStyleNone];
    [_outlineView setFocusRingType:NSFocusRingTypeNone];
    [_outlineView setAllowsColumnSelection:NO];
    [_outlineView setAllowsEmptySelection:YES];
    [_outlineView setAllowsColumnReordering:NO];
    [_outlineView setAllowsColumnResizing:NO];
    [_scrollView setDocumentView:_outlineView];

    _dataSource = [[_TreeDataSource alloc] init];
    [_outlineView setDataSource:_dataSource];
    [_outlineView setDelegate:_dataSource];
}

- (void)setDelegate:(id<TreePanelDelegate>)delegate {
    _delegate = delegate;
    _dataSource.delegate = delegate;
}

- (AXElement *)selectedElement {
    NSInteger row = [_outlineView selectedRow];
    if (row < 0) return nil;
    id item = [_outlineView itemAtRow:row];
    return [item isKindOfClass:[AXElement class]] ? (AXElement *)item : nil;
}

- (void)resizeSubviewsWithOldSize:(NSSize)oldSize {
    [super resizeSubviewsWithOldSize:oldSize];
    _scrollView.frame = self.bounds;
}

- (void)reloadWithAppElement:(AXElement *)appElement {
    [_dataSource reloadWithAppElement:appElement];
    [_outlineView reloadData];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [_outlineView expandItem:self.dataSource.rootElement];
        if ([_outlineView numberOfRows] > 1) {
            [_outlineView selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
            [_outlineView scrollRowToVisible:1];
        }
        // Notify delegate of initial selection
        id item = [_outlineView itemAtRow:[_outlineView selectedRow]];
        if (item && [item isKindOfClass:[AXElement class]])
            [_delegate treePanelDidSelectElement:(AXElement *)item];
    });
}

- (void)selectElement:(AXElement *)element {
    NSInteger row = [_outlineView rowForItem:element];
    if (row >= 0) {
        [_outlineView selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row]
                  byExtendingSelection:NO];
        [_outlineView scrollRowToVisible:row];
    }
}

- (void)expandToElement:(AXElement *)target {
    NSMutableArray<AXElement *> *path = [NSMutableArray array];
    NSMutableSet<AXElement *> *seen = [NSMutableSet set];
    AXElement *current = target;
    int maxDepth = 50;
    while (current && maxDepth-- > 0) {
        if ([seen containsObject:current]) break;
        [seen addObject:current];
        [path insertObject:current atIndex:0];
        current = current.parent;
    }
    for (AXElement *elem in path) {
        [_outlineView expandItem:elem];
    }
}

@end
