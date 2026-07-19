// InspectorPanel.m — right sidebar: element fields/values table

#import "InspectorPanel.h"
#import "../core/AXUtils.h"
#import "../core/AXElement.h"

@implementation InspectorPanel {
    NSMutableArray<NSArray<NSString *> *> *_items;
}

- (instancetype)initWithFrame:(NSRect)frame {
    if (self = [super initWithFrame:frame]) {
        _items = [NSMutableArray array];
        [self _setup];
    }
    return self;
}

- (void)_setup {
    self.wantsLayer = YES;

    // Scroll view
    _scrollView = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    [_scrollView setHasVerticalScroller:YES];
    [_scrollView setAutohidesScrollers:YES];
    [_scrollView setScrollerStyle:NSScrollerStyleOverlay];
    [_scrollView setDrawsBackground:NO];
    [_scrollView setBorderType:NSNoBorder];
    [[_scrollView contentView] setDrawsBackground:NO];
    [self addSubview:_scrollView];

    // Table view — cell-based
    _tableView = [[NSTableView alloc] initWithFrame:NSZeroRect];
    NSTableColumn *nameCol = [[NSTableColumn alloc] initWithIdentifier:@"name"];
    [nameCol setWidth:120];
    [nameCol setMinWidth:80];
    [[nameCol headerCell] setStringValue:@"Field"];
    NSTableColumn *valCol = [[NSTableColumn alloc] initWithIdentifier:@"value"];
    [valCol setResizingMask:NSTableColumnAutoresizingMask];
    [valCol setMinWidth:100];
    [[valCol headerCell] setStringValue:@"Value"];
    [_tableView addTableColumn:nameCol];
    [_tableView addTableColumn:valCol];
    [_tableView setDataSource:self];
    [_tableView setDelegate:self];
    [_tableView setRowSizeStyle:NSTableViewRowSizeStyleSmall];
    [_tableView setUsesAlternatingRowBackgroundColors:NO];
    [_tableView setBackgroundColor:[NSColor clearColor]];
    [_tableView setSelectionHighlightStyle:NSTableViewSelectionHighlightStyleNone];
    [_tableView setFocusRingType:NSFocusRingTypeNone];
    [_tableView setAllowsColumnSelection:NO];
    [_scrollView setDocumentView:_tableView];

    // Action popup
    _actionPopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [_actionPopup addItemWithTitle:@"(no actions)"];
    [_actionPopup setEnabled:NO];
    [self addSubview:_actionPopup];

    // Execute button
    _executeButton = [[NSButton alloc] initWithFrame:NSZeroRect];
    [_executeButton setTitle:@"▶ Execute"];
    [_executeButton setBezelStyle:NSBezelStyleRounded];
    [_executeButton setEnabled:NO];
    [_executeButton setFont:[NSFont systemFontOfSize:11]];
    [self addSubview:_executeButton];
}

- (void)resizeSubviewsWithOldSize:(NSSize)oldSize {
    [super resizeSubviewsWithOldSize:oldSize];
    CGFloat actionH = 34;
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    _scrollView.frame = NSMakeRect(0, actionH, w, h - actionH);
    _actionPopup.frame = NSMakeRect(10, 5, 150, 24);
    _executeButton.frame = NSMakeRect(168, 5, 80, 24);
}

#pragma mark - Public

- (void)reloadWithElement:(AXElement *)element {
    self.element = element;
    [_items removeAllObjects];

    NSArray *attrOrder = @[
        @"AXRole", @"AXSubrole", @"AXTitle", @"AXDescription",
        @"AXEnabled", @"AXFocused", @"AXPosition", @"AXSize",
        @"AXValue", @"AXMain", @"AXMinimized",
    ];

    for (NSString *attrName in attrOrder) {
        id val = [element attributeValue:attrName];
        NSString *displayVal = PrettyPrintAXValue(val);
        NSString *shortName = attrName;
        if ([shortName hasPrefix:@"AX"]) shortName = [shortName substringFromIndex:2];
        [_items addObject:@[shortName, displayVal]];
    }

    for (NSString *attrName in element.attributeNames) {
        if ([attrOrder containsObject:attrName]) continue;
        id val = [element attributeValue:attrName];
        NSString *displayVal = PrettyPrintAXValue(val);
        NSString *shortName = attrName;
        if ([shortName hasPrefix:@"AX"]) shortName = [shortName substringFromIndex:2];
        [_items addObject:@[shortName, displayVal]];
    }

    [_tableView reloadData];
    NSLog(@"📋 Element: %@", element.summary);
    for (NSArray *pair in _items) {
        NSLog(@"   %@ = %@", pair[0], pair[1]);
    }

    // Actions
    [_actionPopup removeAllItems];
    NSArray *actions = element.actionNames;
    if (actions.count > 0) {
        for (NSString *action in actions) [_actionPopup addItemWithTitle:action];
        [_actionPopup setEnabled:YES];
        [_executeButton setEnabled:YES];
    } else {
        [_actionPopup addItemWithTitle:@"(no actions)"];
        [_actionPopup setEnabled:NO];
        [_executeButton setEnabled:NO];
    }
}

- (NSString *)selectedAction {
    return _actionPopup.enabled ? [_actionPopup titleOfSelectedItem] : nil;
}

- (void)clear {
    self.element = nil;
    [_items removeAllObjects];
    [_tableView reloadData];
    [_actionPopup removeAllItems];
    [_actionPopup addItemWithTitle:@"(no actions)"];
    [_actionPopup setEnabled:NO];
    [_executeButton setEnabled:NO];
}

#pragma mark - NSTableViewDataSource

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView {
    return (NSInteger)_items.count;
}

- (id)tableView:(NSTableView *)tableView objectValueForTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)row {
    if (row < 0 || row >= (NSInteger)_items.count) return nil;
    NSArray *pair = _items[row];
    if ([[tableColumn identifier] isEqualToString:@"name"]) return pair[0];
    if ([[tableColumn identifier] isEqualToString:@"value"]) return pair[1];
    return nil;
}

- (void)tableView:(NSTableView *)tableView willDisplayCell:(id)cell forTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)row {
    NSTextFieldCell *tc = (NSTextFieldCell *)cell;
    [tc setTextColor:[NSColor whiteColor]];
    [tc setDrawsBackground:NO];
    [tc setEditable:NO];
    [tc setSelectable:NO];
    if ([[tableColumn identifier] isEqualToString:@"name"]) {
        [tc setFont:[NSFont boldSystemFontOfSize:11]];
    } else {
        [tc setFont:[NSFont systemFontOfSize:11]];
    }
}

@end
