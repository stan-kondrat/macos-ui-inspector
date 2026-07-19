// MCPToolHandler.m — Tool definitions for all CLI commands exposed as MCP tools
//
// Follows the naming convention from plan.md:
//   list_*   = lightweight enumeration (no screenshot)
//   find_*   = substring search/filter (screenshot allowed, window‑scoped)
//   get_*    = deep detail for one resource (screenshot allowed)
//   action   = perform an action (perform_action, bring_to_top)
//   meta     = server info (get_version)

#import "MCPToolHandler.h"
#import "MCPServer.h"
#import "../core/CLICommands.h"

// ──────────────────────────────────────────────
// Helpers
// ──────────────────────────────────────────────

/// Return an MCP-compliant error response (isError + content array).
static NSDictionary *mcpError(NSString *message) {
    return @{
        @"isError": @YES,
        @"content": @[@{
            @"type": @"text",
            @"text": message ?: @"Unknown error"
        }]
    };
}

/// Resolve app reference (pid or app name) to PID, or return MCP error.
/// Sets *outPID on success, returns nil. Returns MCP error dict on failure.
static NSDictionary *resolvePID(NSDictionary *params, pid_t *outPID) {
    id pidRaw = params[@"pid"];
    id appRaw = params[@"app"];
    
    NSNumber *pidNum = nil;
    NSString *appName = nil;
    
    if ([pidRaw isKindOfClass:[NSNumber class]]) {
        pidNum = pidRaw;
    } else if ([pidRaw isKindOfClass:[NSString class]]) {
        pidNum = @([pidRaw intValue]);
    }
    
    if ([appRaw isKindOfClass:[NSString class]]) {
        appName = appRaw;
    } else if ([appRaw isKindOfClass:[NSNumber class]]) {
        pidNum = appRaw;
        appName = nil;
    }

    if (!pidNum && !appName) {
        return mcpError(@"Missing required parameter: provide either pid or app");
    }

    pid_t pid = CLIResolvePID(pidNum, appName);
    if (pid < 0) {
        NSString *desc = pidNum
            ? [NSString stringWithFormat:@"No running app with PID %d", [pidNum intValue]]
            : [NSString stringWithFormat:@"App '%@' not found", appName];
        return mcpError(desc);
    }

    *outPID = pid;
    return nil; // success
}

@implementation MCPToolHandler

+ (void)registerAllToolsOnServer:(MCPServer *)server {
    // ── 1. list_apps ──
    [server registerToolWithName:@"list_apps"
                     description:@"[no params] List running applications with PID, bundle ID, name, frontmost status, and window count."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{},
                         @"required": @[]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         NSArray *result = CLICommandGetApps();
                         return @{@"apps": result ?: @[]};
                     }];

    // ── 2. list_windows ──
    [server registerToolWithName:@"list_windows"
                     description:@"Params: app|pid (provide one). List windows for an app by name/bundle ID or process ID. Returns id, title, frame, minimized."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{
                             @"app": @{@"type": @"string", @"description": @"App name or bundle ID (e.g. Safari)"},
                             @"pid": @{@"type": @"number", @"description": @"Process ID"}
                         },
                         @"required": @[]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         pid_t pid = 0;
                         NSDictionary *err = resolvePID(params, &pid);
                         if (err) return err;
                         NSArray *result = CLICommandGetWindows(pid);
                         return @{@"windows": result ?: @[]};
                     }];

    // ── 3. list_elements ──
    [server registerToolWithName:@"list_elements"
                     description:@"Params: window (required), app|pid (provide one). Get a flat list of all UI elements in a window with role, title, value, enabled, and frame."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{
                             @"app":    @{@"type": @"string", @"description": @"App name or bundle ID"},
                             @"pid":    @{@"type": @"number", @"description": @"Process ID"},
                             @"window": @{@"type": @"string", @"description": @"Window ID (e.g. window-0)"}
                         },
                         @"required": @[@"window"]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         NSString *windowId = params[@"window"];
                         if (!windowId) {
                             return mcpError(@"Missing required parameter: window");
                         }
                         pid_t pid = 0;
                         NSDictionary *err = resolvePID(params, &pid);
                         if (err) return err;
                         NSArray *elements = CLICommandGetElements(pid, windowId);
                         return @{@"elements": elements ?: @[]};
                     }];

    // ── 4. list_element_tree ──
    [server registerToolWithName:@"list_element_tree"
                     description:@"Params: window (required), app|pid (provide one). Get the full accessibility/element hierarchy with role, title, value, and parentId references."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{
                             @"app":    @{@"type": @"string", @"description": @"App name or bundle ID"},
                             @"pid":    @{@"type": @"number", @"description": @"Process ID"},
                             @"window": @{@"type": @"string", @"description": @"Window ID (e.g. window-0)"}
                         },
                         @"required": @[@"window"]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         NSString *windowId = params[@"window"];
                         if (!windowId) {
                             return mcpError(@"Missing required parameter: window");
                         }
                         pid_t pid = 0;
                         NSDictionary *err = resolvePID(params, &pid);
                         if (err) return err;
                         NSArray *tree = CLICommandGetTree(pid, windowId);
                         return @{@"tree": tree ?: @[]};
                     }];

    // ── 5. find_apps ──
    [server registerToolWithName:@"find_apps"
                     description:@"Params: text (required). Search running apps by name or bundle ID (case-insensitive substring). Returns matching apps with PID, bundle ID."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{
                             @"text": @{@"type": @"string", @"description": @"Search text (case-insensitive substring match against name or bundle ID)"}
                         },
                         @"required": @[@"text"]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         NSString *text = params[@"text"];
                         if (!text) {
                             return mcpError(@"Missing required parameter: text");
                         }
                         NSArray *results = CLICommandFindApps(text);
                         return @{@"results": results ?: @[], @"count": @(results.count), @"text": text};
                     }];

    // ── 6. find_windows ──
    [server registerToolWithName:@"find_windows"
                     description:@"Params: text (required), app|pid, include_screenshot (bool), bring_to_top (bool, default=true when screenshot). Search windows by title. NOTE: bring_to_top defaults to true when include_screenshot is true. Set false if window is already visible. SCREENSHOT: base64 mimeType=\"image/png\"."

                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{
                             @"text":              @{@"type": @"string", @"description": @"Search text (case-insensitive substring match against window title)"},
                             @"app":               @{@"type": @"string", @"description": @"App name or bundle ID"},
                             @"pid":               @{@"type": @"number", @"description": @"Process ID"},
                             @"include_screenshot": @{@"type": @"boolean", @"description": @"Capture screenshot of the first matching window"},
                             @"bring_to_top":       @{@"type": @"boolean", @"description": @"Bring window to front before screenshot"}
                         },
                         @"required": @[@"text"]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         NSString *text = params[@"text"];
                         if (!text) {
                             return mcpError(@"Missing required parameter: text");
                         }
                         pid_t pid = 0;
                         NSDictionary *err = resolvePID(params, &pid);
                         if (err) return err;
                         BOOL includeScreenshot = [params[@"include_screenshot"] boolValue];
                         BOOL bringToTop = params[@"bring_to_top"] ? [params[@"bring_to_top"] boolValue] : includeScreenshot;
                         return CLICommandFindWindows(pid, text, includeScreenshot, bringToTop);
                     }];

    // ── 7. find_elements ──
    [server registerToolWithName:@"find_elements"
                     description:@"Params: window (required), text (required), app|pid, include_screenshot (bool), bring_to_top (bool, default=true when screenshot). Find elements by text. NOTE: bring_to_top defaults to true when include_screenshot is true. SCREENSHOT: base64."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{
                             @"window":            @{@"type": @"string", @"description": @"Window ID (e.g. window-0)"},
                             @"app":               @{@"type": @"string", @"description": @"App name or bundle ID"},
                             @"pid":               @{@"type": @"number", @"description": @"Process ID"},
                             @"text":              @{@"type": @"string", @"description": @"Search text (case-insensitive substring match)"},
                             @"include_screenshot": @{@"type": @"boolean", @"description": @"Capture screenshot of the window"},
                             @"bring_to_top":       @{@"type": @"boolean", @"description": @"Bring window to front before screenshot"}
                         },
                         @"required": @[@"window", @"text"]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         NSString *windowId = params[@"window"];
                         NSString *text = params[@"text"];
                         if (!windowId || !text) {
                             return mcpError(@"Missing required parameters: window, text");
                         }
                         pid_t pid = 0;
                         NSDictionary *err = resolvePID(params, &pid);
                         if (err) return err;

                         BOOL includeScreenshot = [params[@"include_screenshot"] boolValue];
                         BOOL bringToTop = params[@"bring_to_top"] ? [params[@"bring_to_top"] boolValue] : includeScreenshot;

                         NSArray *results = CLICommandFindElements(pid, windowId, text);
                         NSMutableDictionary *response = [NSMutableDictionary dictionary];
                         response[@"results"] = results ?: @[];
                         response[@"count"] = @(results.count);
                         response[@"text"] = text;

                         // Optional screenshot
                         if (includeScreenshot) {
                             NSError *ssErr = nil;
                             NSString *ssPath = CLICommandCaptureScreenshot(pid, windowId, nil, bringToTop, &ssErr);
                             if (ssPath) {
                                 response[@"screenshot"] = @{@"path": ssPath};
                             } else {
                                 response[@"screenshot"] = @{@"error": ssErr.localizedDescription ?: @"capture failed"};
                             }
                         }

                         return response;
                     }];

    // ── 8. get_app ──
    [server registerToolWithName:@"get_app"
                     description:@"Params: app|pid (provide one), include_screenshot (bool), bring_to_top (bool, default=true when screenshot). Get detailed app info. NOTE: bring_to_top defaults to true when include_screenshot is true. SCREENSHOT: base64."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{
                             @"app":               @{@"type": @"string", @"description": @"App name or bundle ID"},
                             @"pid":               @{@"type": @"number", @"description": @"Process ID"},
                             @"include_screenshot": @{@"type": @"boolean", @"description": @"Capture screenshot of the frontmost window"},
                             @"bring_to_top":       @{@"type": @"boolean", @"description": @"Bring app to front before screenshot"}
                         },
                         @"required": @[]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         pid_t pid = 0;
                         NSDictionary *err = resolvePID(params, &pid);
                         if (err) return err;
                         BOOL includeScreenshot = [params[@"include_screenshot"] boolValue];
                         BOOL bringToTop = params[@"bring_to_top"] ? [params[@"bring_to_top"] boolValue] : includeScreenshot;
                         return CLICommandGetApp(pid, includeScreenshot, bringToTop);
                     }];

    // ── 9. get_window ──
    [server registerToolWithName:@"get_window"
                     description:@"Params: window (required), app|pid, include_screenshot (bool), include_element_tree (bool), bring_to_top (bool, default=true when screenshot). Get window info. NOTE: bring_to_top defaults to true when include_screenshot is true. SCREENSHOT: base64."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{
                             @"window":                @{@"type": @"string", @"description": @"Window ID (e.g. window-0)"},
                             @"app":                   @{@"type": @"string", @"description": @"App name or bundle ID"},
                             @"pid":                   @{@"type": @"number", @"description": @"Process ID"},
                             @"include_screenshot":    @{@"type": @"boolean", @"description": @"Include a screenshot capture"},
                             @"include_element_tree":  @{@"type": @"boolean", @"description": @"Include full element tree with parent references"},
                             @"include_elements":      @{@"type": @"boolean", @"description": @"Include flat element list"},
                             @"bring_to_top":          @{@"type": @"boolean", @"description": @"Bring window to front first"}
                         },
                         @"required": @[@"window"]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         NSString *windowId = params[@"window"];
                         if (!windowId) {
                             return mcpError(@"Missing required parameter: window");
                         }
                         pid_t pid = 0;
                         NSDictionary *err = resolvePID(params, &pid);
                         if (err) return err;
                         BOOL includeScreenshot = [params[@"include_screenshot"] boolValue];
                         BOOL includeTree = [params[@"include_element_tree"] boolValue];
                         BOOL bringToTop = params[@"bring_to_top"] ? [params[@"bring_to_top"] boolValue] : includeScreenshot;
                         return CLICommandInspectWindow(pid, windowId,
                                                         includeScreenshot, includeTree, bringToTop);
                     }];

    // ── 10. get_element ──
    [server registerToolWithName:@"get_element"
                     description:@"Params: window (required), id (required), app|pid, include_screenshot (bool), bring_to_top (bool, default=true when screenshot). Get element details. NOTE: bring_to_top defaults to true when include_screenshot is true. SCREENSHOT: base64."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{
                             @"id":                @{@"type": @"string", @"description": @"Element ID (e.g. element-0)"},
                             @"window":            @{@"type": @"string", @"description": @"Window ID (e.g. window-0)"},
                             @"app":               @{@"type": @"string", @"description": @"App name or bundle ID"},
                             @"pid":               @{@"type": @"number", @"description": @"Process ID"},
                             @"include_screenshot": @{@"type": @"boolean", @"description": @"Capture a cropped screenshot of this element"},
                             @"bring_to_top":       @{@"type": @"boolean", @"description": @"Bring window to front before screenshot"}
                         },
                         @"required": @[@"id", @"window"]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         NSString *elementId = params[@"id"];
                         NSString *windowId = params[@"window"];
                         if (!elementId || !windowId) {
                             return mcpError(@"Missing required parameters: id, window");
                         }
                         pid_t pid = 0;
                         NSDictionary *err = resolvePID(params, &pid);
                         if (err) return err;
                         BOOL includeScreenshot = [params[@"include_screenshot"] boolValue];
                         BOOL bringToTop = params[@"bring_to_top"] ? [params[@"bring_to_top"] boolValue] : includeScreenshot;
                         NSError *elemErr = nil;
                         NSDictionary *dict = CLICommandGetElement(pid, windowId, elementId,
                                                                    includeScreenshot, bringToTop, &elemErr);
                         if (dict) {
                             return dict;
                         } else {
                             return mcpError(elemErr.localizedDescription ?: @"element not found");
                         }
                     }];

    // ── 11. perform_action ──
    [server registerToolWithName:@"perform_action"
                     description:@"Params: window (required), id (required), action (required), app|pid. Execute AX action on element (AXPress, AXShowMenu, etc.)."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{
                             @"id":     @{@"type": @"string", @"description": @"Element ID (e.g. element-0)"},
                             @"action": @{@"type": @"string", @"description": @"AX action name (e.g. AXPress, AXShowMenu, AXIncrement)"},
                             @"window": @{@"type": @"string", @"description": @"Window ID (e.g. window-0)"},
                             @"app":    @{@"type": @"string", @"description": @"App name or bundle ID"},
                             @"pid":    @{@"type": @"number", @"description": @"Process ID"}
                         },
                         @"required": @[@"id", @"action", @"window"]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         NSString *elementId = params[@"id"];
                         NSString *action = params[@"action"];
                         NSString *windowId = params[@"window"];
                         if (!elementId || !action || !windowId) {
                             return mcpError(@"Missing required parameters: id, action, window");
                         }
                         pid_t pid = 0;
                         NSDictionary *err = resolvePID(params, &pid);
                         if (err) return err;
                         return CLICommandPerformAction(pid, windowId, elementId, action);
                     }];

    // ── 12. bring_to_top ──
    [server registerToolWithName:@"bring_to_top"
                     description:@"Params: window (required), app|pid. Activate app and raise/focus a specific window."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{
                             @"window": @{@"type": @"string", @"description": @"Window ID (e.g. window-0)"},
                             @"app":    @{@"type": @"string", @"description": @"App name or bundle ID"},
                             @"pid":    @{@"type": @"number", @"description": @"Process ID"}
                         },
                         @"required": @[@"window"]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         NSString *windowId = params[@"window"];
                         if (!windowId) {
                             return mcpError(@"Missing required parameter: window");
                         }
                         pid_t pid = 0;
                         NSDictionary *err = resolvePID(params, &pid);
                         if (err) return err;
                         return CLICommandBringToTop(pid, windowId);
                     }];

    // ── 13. get_version ──
    [server registerToolWithName:@"get_version"
                     description:@"Return the version and build information of macOS UI Inspector."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{},
                         @"required": @[]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         return CLICommandGetVersion();
                     }];

    // ═══════════════════════════════════════════════════════
    // KEYBOARD & MOUSE TOOLS
    // ═══════════════════════════════════════════════════════

    // ── 14. send_keys ──
    [server registerToolWithName:@"send_keys"
                     description:@"Params: text (required), pid (optional target). Type text into the active app. Supports letters, digits, punctuation, Enter, Tab, Space."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{
                             @"text":   @{@"type": @"string", @"description": @"Text to type (e.g. 'Hello World\\n')"},
                             @"pid":    @{@"type": @"number", @"description": @"Optional target PID. If omitted, sends to the global HID event tap."}
                         },
                         @"required": @[@"text"]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         NSString *text = params[@"text"];
                         if (!text) return mcpError(@"Missing required parameter: text");
                         pid_t pid = [params[@"pid"] intValue];
                         return CLICommandSendKeys(text, pid);
                     }];

    // ── 15. press_key ──
    [server registerToolWithName:@"press_key"
                     description:@"Params: keyCode (required), modifiers (string, e.g. 'cmd', 'cmd+shift'), pid. Press a key by virtual key code (36=Return, 53=Esc, 49=Space, 51=Delete)."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{
                             @"keyCode":  @{@"type": @"number", @"description": @"Virtual key code (e.g. 36=Return, 53=Escape, 49=Space, 51=Delete)"},
                             @"modifiers": @{@"type": @"string", @"description": @"Modifier keys separated by '+', e.g. 'cmd', 'cmd+shift', 'alt+ctrl'"},
                             @"pid":      @{@"type": @"number", @"description": @"Optional target PID"}
                         },
                         @"required": @[@"keyCode"]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         NSNumber *keyCodeNum = params[@"keyCode"];
                         if (!keyCodeNum) return mcpError(@"Missing required parameter: keyCode");
                         unsigned short keyCode = (unsigned short)[keyCodeNum intValue];
                         uint64_t flags = CLICommandParseModifiers(params[@"modifiers"]);
                         pid_t pid = [params[@"pid"] intValue];
                         // Send down + up
                         CLICommandSendKeyEvent(keyCode, flags, pid, YES);
                         usleep(50000);
                         CLICommandSendKeyEvent(keyCode, flags, pid, NO);
                         return @{@"success": @YES, @"keyCode": @(keyCode), @"modifiers": params[@"modifiers"] ?: @""};
                     }];

    // ── 16. mouse_move ──
    [server registerToolWithName:@"mouse_move"
                     description:@"Params: x (required), y (required). Move mouse cursor to absolute screen coordinates."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{
                             @"x": @{@"type": @"number", @"description": @"Screen X coordinate"},
                             @"y": @{@"type": @"number", @"description": @"Screen Y coordinate"}
                         },
                         @"required": @[@"x", @"y"]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         CGFloat x = [params[@"x"] doubleValue];
                         CGFloat y = [params[@"y"] doubleValue];
                         return CLICommandMouseMove(x, y);
                     }];

    // ── 17. mouse_click ──
    [server registerToolWithName:@"mouse_click"
                     description:@"Params: x, y (optional — click at current pos), button ('left'|'right'|'middle'), clickCount (1|2). Click at screen coordinates."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{
                             @"x":          @{@"type": @"number", @"description": @"Screen X coordinate (omit to click at current position)"},
                             @"y":          @{@"type": @"number", @"description": @"Screen Y coordinate (omit to click at current position)"},
                             @"button":     @{@"type": @"string", @"description": @"Mouse button: 'left' (default), 'right', or 'middle'"},
                             @"clickCount": @{@"type": @"number", @"description": @"Click count: 1 = single (default), 2 = double-click"}
                         },
                         @"required": @[]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         CGFloat x = params[@"x"] ? [params[@"x"] doubleValue] : -1;
                         CGFloat y = params[@"y"] ? [params[@"y"] doubleValue] : -1;
                         NSString *button = params[@"button"] ?: @"left";
                         NSInteger clickCount = params[@"clickCount"] ? [params[@"clickCount"] integerValue] : 1;
                         return CLICommandMouseClick(x, y, button, clickCount);
                     }];

    // ── 18. mouse_drag ──
    [server registerToolWithName:@"mouse_drag"
                     description:@"Params: fromX (required), fromY (required), toX (required), toY (required), button ('left'|'right'). Drag mouse from one point to another."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{
                             @"fromX":  @{@"type": @"number", @"description": @"Start X coordinate"},
                             @"fromY":  @{@"type": @"number", @"description": @"Start Y coordinate"},
                             @"toX":    @{@"type": @"number", @"description": @"End X coordinate"},
                             @"toY":    @{@"type": @"number", @"description": @"End Y coordinate"},
                             @"button": @{@"type": @"string", @"description": @"Mouse button: 'left' (default) or 'right'"}
                         },
                         @"required": @[@"fromX", @"fromY", @"toX", @"toY"]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         CGFloat fromX = [params[@"fromX"] doubleValue];
                         CGFloat fromY = [params[@"fromY"] doubleValue];
                         CGFloat toX = [params[@"toX"] doubleValue];
                         CGFloat toY = [params[@"toY"] doubleValue];
                         NSString *button = params[@"button"] ?: @"left";
                         return CLICommandMouseDrag(fromX, fromY, toX, toY, button);
                     }];

    // ── 19. scroll ──
    [server registerToolWithName:@"scroll"
                     description:@"Params: deltaX (required), deltaY (required), x, y (optional position). Scroll at screen position. Positive deltaY = up, positive deltaX = right."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{
                             @"deltaX": @{@"type": @"number", @"description": @"Horizontal scroll amount (positive = right)"},
                             @"deltaY": @{@"type": @"number", @"description": @"Vertical scroll amount (positive = up)"},
                             @"x":      @{@"type": @"number", @"description": @"Screen X coordinate to scroll at"},
                             @"y":      @{@"type": @"number", @"description": @"Screen Y coordinate to scroll at"}
                         },
                         @"required": @[@"deltaX", @"deltaY"]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         CGFloat deltaX = [params[@"deltaX"] doubleValue];
                         CGFloat deltaY = [params[@"deltaY"] doubleValue];
                         CGFloat x = params[@"x"] ? [params[@"x"] doubleValue] : 0;
                         CGFloat y = params[@"y"] ? [params[@"y"] doubleValue] : 0;
                         return CLICommandScroll(deltaX, deltaY, x, y);
                     }];

    // ── 20. get_mouse_position ──
    [server registerToolWithName:@"get_mouse_position"
                     description:@"[no params] Get the current mouse cursor position in screen coordinates."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{},
                         @"required": @[]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         return CLICommandGetMousePosition();
                     }];

    // ── 21. pick_element ──
    [server registerToolWithName:@"pick_element"
                     description:@"Params: x (required), y (required), include_screenshot (bool). Find element at screen coords. SCREENSHOT: embedded as mimeType/data base64. Use bring_to_top first if window not frontmost."
                     inputSchema:@{
                         @"type": @"object",
                         @"properties": @{
                             @"x":                 @{@"type": @"number", @"description": @"Screen X coordinate"},
                             @"y":                 @{@"type": @"number", @"description": @"Screen Y coordinate"},
                             @"include_screenshot": @{@"type": @"boolean", @"description": @"Capture screenshot of the element"}
                         },
                         @"required": @[@"x", @"y"]
                     }
                     handler:^NSDictionary *(NSDictionary *params) {
                         CGFloat x = [params[@"x"] doubleValue];
                         CGFloat y = [params[@"y"] doubleValue];
                         BOOL includeScreenshot = [params[@"include_screenshot"] boolValue];
                         
                         NSDictionary *result = CLICommandPickElement(x, y, includeScreenshot);
                         if (!result) {
                             return mcpError(@"No element found at that position");
                         }
                         return result;
                     }];
}

@end
