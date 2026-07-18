// AXElement.h — Accessibility element wrapper (Core Layer)

#import <Foundation/Foundation.h>
#import <ApplicationServices/ApplicationServices.h>
#import <CoreGraphics/CoreGraphics.h>

@interface AXElement : NSObject

/// Create from an application PID.
- (instancetype)initWithAppPID:(pid_t)pid;

/// Create from an existing AXUIElementRef (takes ownership, caller should NOT release).
- (instancetype)initWithElementRef:(AXUIElementRef)ref;

/// The underlying AXUIElementRef. Lifecycle is managed by this object.
@property (nonatomic, readonly) AXUIElementRef elementRef;

/// The PID this element belongs to.
@property (nonatomic, readonly) pid_t pid;

// ── Core attributes (cached on first access) ──
@property (nonatomic, readonly) NSString    *role;
@property (nonatomic, readonly) NSString    *subrole;
@property (nonatomic, readonly) NSString    *title;
@property (nonatomic, readonly) NSString    *elementDescription;
@property (nonatomic, readonly) id           value;
@property (nonatomic, readonly) BOOL         enabled;
@property (nonatomic, readonly) CGPoint      position;
@property (nonatomic, readonly) CGSize       size;
/// Always-fresh position / size (bypasses cache — for live screenshot updates)
- (CGPoint)freshPosition;
- (CGSize)freshSize;
@property (nonatomic, readonly) BOOL         focused;
@property (nonatomic, readonly) BOOL         isMainWindow;
@property (nonatomic, readonly) BOOL         isMinimized;

// ── Hierarchy ──
@property (nonatomic, readonly) NSArray<AXElement *> *children;
@property (nonatomic, readonly) NSArray<AXElement *> *windows;
@property (nonatomic, readonly) AXElement            *parent;

// ── Actions ──
@property (nonatomic, readonly) NSArray<NSString *> *actionNames;
- (BOOL)performAction:(NSString *)actionName;

// ── Full attribute dump ──
@property (nonatomic, readonly) NSArray<NSString *> *attributeNames;
- (id)attributeValue:(NSString *)attributeName;

// ── Display summary ──
/// One-line summary like: AXButton "Back"  or  AXWindow:AXStandardWindow "Safari"
@property (nonatomic, readonly) NSString *summary;

// ── Tree utilities (class methods) ──

/// Walk the entire accessibility tree from root, returning a flat array
/// in depth-first order. Each element gets its `treeIndex` set.
+ (NSArray<AXElement *> *)flatTreeFromElement:(AXElement *)root;

/// Search the tree rooted at `root`. Any non-nil parameter triggers a
/// case-insensitive substring match against that field. Returns matches.
+ (NSArray<AXElement *> *)searchInTree:(AXElement *)root
                                  role:(NSString *)role
                                 title:(NSString *)title
                                 value:(NSString *)value;

@end
