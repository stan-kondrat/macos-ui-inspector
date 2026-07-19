// CLICommands.h — Shared command logic used by both CLI and MCP modes
// Each function returns a JSON-serializable NSDictionary*/NSArray* result.

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

@class AXElement;

NS_ASSUME_NONNULL_BEGIN

/// Version info
NSDictionary *CLICommandGetVersion(void);

/// List running applications → NSArray<NSDictionary*>
NSArray<NSDictionary *> *CLICommandGetApps(void);

/// List windows of an app (by PID) → NSArray<NSDictionary*>
NSArray<NSDictionary *> *CLICommandGetWindows(pid_t pid);

/// Full inspect of a window. Returns NSDictionary with keys:
///   window, elements, elementCount, (optional) screenshot, (optional) tree
/// If includeScreenshot is YES, captures a screenshot.
/// If includeTree is YES, includes a tree array with parent references.
/// If bringToTop is YES, activates + raises the window.
NSDictionary *CLICommandInspectWindow(pid_t pid, NSString *windowId,
                                       BOOL includeScreenshot,
                                       BOOL includeTree,
                                       BOOL bringToTop);

/// Get flat tree of a window → NSArray<NSDictionary*> with id/role/title/value/parentId
NSArray<NSDictionary *> *CLICommandGetTree(pid_t pid, NSString *windowId);

/// Capture screenshot of a window. Returns path string on success, nil on failure.
/// Sets *outError on failure.
NSString * _Nullable CLICommandCaptureScreenshot(pid_t pid, NSString *windowId,
                                                   NSString * _Nullable outputPath,
                                                   BOOL bringToTop,
                                                   NSError **outError);

/// Bring a window to front → NSDictionary with success/actions/app
NSDictionary *CLICommandBringToTop(pid_t pid, NSString *windowId);

/// Find elements in a window by text → NSArray<NSDictionary*>
NSArray<NSDictionary *> *CLICommandFindElements(pid_t pid, NSString *windowId, NSString *text);

/// Get flat element list from a window (no parentId refs) → NSArray<NSDictionary*>
NSArray<NSDictionary *> *CLICommandGetElements(pid_t pid, NSString *windowId);

/// Find apps by name/bundle ID substring → NSArray<NSDictionary*>
NSArray<NSDictionary *> *CLICommandFindApps(NSString *text);

/// Find windows by title substring, with optional screenshot → NSDictionary with results/count/screenshot
NSDictionary *CLICommandFindWindows(pid_t pid, NSString *text, BOOL includeScreenshot, BOOL bringToTop);

/// Get detailed info for one app + optional screenshot of frontmost window
NSDictionary *CLICommandGetApp(pid_t pid, BOOL includeScreenshot, BOOL bringToTop);

/// Perform an AX action on an element
NSDictionary *CLICommandPerformAction(pid_t pid, NSString *windowId, NSString *elementId, NSString *action);

/// Activate an app by PID (unhide + bring to front). Used by GUI, CLI, and MCP.
/// Returns a dict with success, app name, and actions array.
NSDictionary *CLICommandActivateApp(pid_t pid);

/// Get detailed info for a specific element → NSDictionary with all attributes
/// If includeScreenshot is YES, captures a cropped screenshot of just the element.
/// If bringToTop is YES, activates + raises the parent window before capture.
NSDictionary * _Nullable CLICommandGetElement(pid_t pid, NSString *windowId, NSString *elementId,
                                               BOOL includeScreenshot, BOOL bringToTop,
                                               NSError **outError);

/// Resolve an app by PID. Returns YES if found.
BOOL CLIResolveAppByPID(pid_t pid);

/// Resolve an app name or bundle ID to a PID. Returns -1 if not found.
pid_t CLIResolveAppNameToPID(NSString *name);

/// Resolve a window element by its window-N identifier.
/// Returns the AXElement, or nil (with *outError set).
AXElement * _Nullable CLIResolveWindow(pid_t pid, NSString *windowId, NSUInteger *outWindowIndex, NSError **outError);

/// Get flat element list from a window for element ID lookups.
NSArray<AXElement *> *CLIGetFlatElements(pid_t pid, NSString *windowId, NSError **outError);

/// Resolve an app reference to a PID. Accepts app name, bundle ID, or PID number.
/// If pidNum is provided and non-zero, returns it directly.
/// If appName is provided, resolves by name/bundle ID.
/// Returns -1 if neither resolves.
pid_t CLIResolvePID(NSNumber * _Nullable pidNum, NSString * _Nullable appName);

/// Resolve an element by its element-N identifier from a flat tree.
/// Returns the AXElement, or nil (with *outError set).
AXElement * _Nullable CLIResolveElement(pid_t pid, NSString *windowId, NSString *elementId, NSError **outError);

/// Send keyboard input to an app or globally.
/// - keys: string of characters to type (uses CGEvent keyboard events)
/// - pid: optional — if provided, sends events only to that app
/// Returns dictionary with success count and errors.
NSDictionary *CLICommandSendKeys(NSString *text, pid_t targetPID);

/// Send a raw key event by key code with optional modifier flags.
/// - keyCode: virtual key code (e.g. kVK_Return = 36)
/// - flags: CGEventFlags (kCGEventFlagMaskShift, kCGEventFlagMaskCommand, etc.)
/// - pid: optional target PID, or 0 for global tap
/// - keyDown: YES for key down, NO for key up
NSDictionary *CLICommandSendKeyEvent(unsigned short keyCode, uint64_t flags, pid_t targetPID, BOOL keyDown);

/// Move mouse cursor to absolute screen coordinates.
/// Returns dictionary with new position.
NSDictionary *CLICommandMouseMove(CGFloat x, CGFloat y);

/// Click mouse button at current position or at given coordinates.
/// - x, y: optional coordinates (if provided, moves there first)
/// - button: @"left", @"right", or @"middle"
/// - clickCount: 1 for single, 2 for double, etc.
NSDictionary *CLICommandMouseClick(CGFloat x, CGFloat y, NSString *button, NSInteger clickCount);

/// Drag mouse from one point to another.
/// - fromX, fromY: start position
/// - toX, toY: end position
/// - button: @"left" or @"right" (default: left)
NSDictionary *CLICommandMouseDrag(CGFloat fromX, CGFloat fromY, CGFloat toX, CGFloat toY, NSString *button);

/// Send scroll wheel event at optional position.
/// - deltaX, deltaY: scroll amounts (positive = up/right)
/// - x, y: optional position to scroll at
NSDictionary *CLICommandScroll(CGFloat deltaX, CGFloat deltaY, CGFloat x, CGFloat y);

/// Get the current mouse cursor position.
NSDictionary *CLICommandGetMousePosition(void);

/// Find the UI element at screen coordinates (x, y).
/// Returns element id, role, title, value, frame, and optional screenshot.
/// Returns nil if no element is found.
NSDictionary * _Nullable CLICommandPickElement(CGFloat x, CGFloat y, BOOL includeScreenshot);

/// Parse a modifier string like @"cmd+shift" into CGEventFlags.
/// Supports: cmd/command, shift, alt/option, ctrl/control, fn/function.
uint64_t CLICommandParseModifiers(NSString *modifiers);

/// Check AX trust, return NO if not available.
BOOL CLIEnsureAXTrusted(void);

NS_ASSUME_NONNULL_END
