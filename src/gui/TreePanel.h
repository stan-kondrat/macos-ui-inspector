// TreePanel.h — center panel: accessibility element tree

#import <Cocoa/Cocoa.h>

@class AXElement;

@protocol TreePanelDelegate <NSObject>
- (void)treePanelDidSelectElement:(AXElement *)element;
@end

@interface TreePanel : NSView

@property (nonatomic, weak) id<TreePanelDelegate> delegate;

/// Load the tree from an app root element, auto-select first window
- (void)reloadWithAppElement:(AXElement *)appElement;

/// Programmatically select an element in the tree
- (void)selectElement:(AXElement *)element;

/// Expand ancestors of an element so it becomes visible
- (void)expandToElement:(AXElement *)element;

/// Current selected element (nil if none)
@property (nonatomic, readonly) AXElement *selectedElement;

@end
