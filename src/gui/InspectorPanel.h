// InspectorPanel.h — right sidebar: element fields/values table + action controls

#import <Cocoa/Cocoa.h>

@class AXElement;

@interface InspectorPanel : NSView <NSTableViewDataSource, NSTableViewDelegate>

@property (nonatomic, strong) NSScrollView   *scrollView;
@property (nonatomic, strong) NSTableView    *tableView;
@property (nonatomic, strong) NSPopUpButton  *actionPopup;
@property (nonatomic, strong) NSButton       *executeButton;

@property (nonatomic, weak) AXElement *element;

/// Populate table from element, return action names
- (void)reloadWithElement:(AXElement *)element;

/// Get the currently selected action name
- (NSString *)selectedAction;

/// Clear everything
- (void)clear;

@end
