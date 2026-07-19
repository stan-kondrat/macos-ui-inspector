// CLICommands.m — Shared command logic implementation
// Extracted from src/cli/main.m so both CLI and MCP can reuse the same logic.

#import "CLICommands.h"
#import "AXUtils.h"
#import "AXAppInfo.h"
#import "AXElement.h"
#import "../cli/CLIOutput.h"
#import "../cli/CLIScreenshot.h"
#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h> // For virtual key codes (kVK_*) if needed

// ── Helper: convert a file-path screenshot to base64 data embedded in JSON
//     Reads the file, encodes as base64, deletes the temp file.
static NSDictionary *screenshotToBase64(NSString *filePath) {
    if (!filePath) return nil;
    NSData *pngData = [NSData dataWithContentsOfFile:filePath];
    if (!pngData) return nil;
    [[NSFileManager defaultManager] removeItemAtPath:filePath error:nil];
    NSString *base64 = [pngData base64EncodedStringWithOptions:0];
    return @{
        @"mimeType": @"image/png",
        @"data": base64
    };
}

// ──────────────────────────────────────────────
// Version
// ──────────────────────────────────────────────
static NSString *const kVersion = @"1.0.0";
static NSString *const kBuild = @"1";

// ──────────────────────────────────────────────
// Helpers
// ──────────────────────────────────────────────

BOOL CLIEnsureAXTrusted(void) {
    if (!AXIsProcessTrusted()) {
        BOOL prompted = CheckAccessibilityTrust(YES);
        if (!AXIsProcessTrusted()) {
            return NO;
        }
        if (!prompted) return NO;
    }
    return YES;
}

BOOL CLIResolveAppByPID(pid_t pid) {
    NSArray<AXAppInfo *> *apps = [AXAppInfo runningApplications];
    for (AXAppInfo *app in apps) {
        if (app.pid == pid) return YES;
    }
    return NO;
}

pid_t CLIResolveAppNameToPID(NSString *name) {
    NSArray<AXAppInfo *> *apps = [AXAppInfo runningApplications];
    for (AXAppInfo *app in apps) {
        if ([app.name localizedCaseInsensitiveContainsString:name] ||
            [app.bundleIdentifier localizedCaseInsensitiveContainsString:name]) {
            return app.pid;
        }
    }
    return -1;
}

pid_t CLIResolvePID(NSNumber * _Nullable pidNum, NSString * _Nullable appName) {
    if (pidNum) {
        pid_t pid = (pid_t)[pidNum intValue];
        if (CLIResolveAppByPID(pid)) return pid;
        return -1;
    }
    if (appName) {
        return CLIResolveAppNameToPID(appName);
    }
    return -1;
}

AXElement *_Nullable CLIResolveWindow(pid_t pid, NSString *windowId, NSUInteger *outWindowIndex, NSError **outError) {
    if (outWindowIndex) *outWindowIndex = 0;

    if (![windowId hasPrefix:@"window-"]) {
        if (outError) {
            *outError = [NSError errorWithDomain:@"CLICommands" code:3
                                        userInfo:@{NSLocalizedDescriptionKey:
                                                       [NSString stringWithFormat:@"Invalid window ID format: %@ (expected window-N)", windowId]}];
        }
        return nil;
    }

    NSString *indexStr = [windowId substringFromIndex:7];
    NSInteger idx = [indexStr integerValue];
    if (idx < 0) {
        if (outError) {
            *outError = [NSError errorWithDomain:@"CLICommands" code:3
                                        userInfo:@{NSLocalizedDescriptionKey:
                                                       [NSString stringWithFormat:@"Invalid window index in %@", windowId]}];
        }
        return nil;
    }

    AXElement *appElem = [[AXElement alloc] initWithAppPID:pid];
    NSArray<AXElement *> *windows = appElem.windows;

    if ((NSUInteger)idx >= windows.count) {
        if (outError) {
            *outError = [NSError errorWithDomain:@"CLICommands" code:3
                                        userInfo:@{NSLocalizedDescriptionKey:
                                                       [NSString stringWithFormat:@"Window %@ not found (app has %lu window(s))",
                                                         windowId, (unsigned long)windows.count]}];
        }
        return nil;
    }

    if (outWindowIndex) *outWindowIndex = (NSUInteger)idx;
    return windows[idx];
}

NSArray<AXElement *> *CLIGetFlatElements(pid_t pid, NSString *windowId, NSError **outError) {
    NSUInteger _winIdx = 0;
    AXElement *window = CLIResolveWindow(pid, windowId, &_winIdx, outError);
    if (!window) return nil;
    return [AXElement flatTreeFromElement:window];
}

AXElement *_Nullable CLIResolveElement(pid_t pid, NSString *windowId, NSString *elementId, NSError **outError) {
    if (![elementId hasPrefix:@"element-"]) {
        if (outError) {
            *outError = [NSError errorWithDomain:@"CLICommands" code:1
                                        userInfo:@{NSLocalizedDescriptionKey:
                                                       [NSString stringWithFormat:@"Invalid element ID format: %@ (expected element-N)", elementId]}];
        }
        return nil;
    }
    NSString *indexStr = [elementId substringFromIndex:8];
    NSInteger elemIdx = [indexStr integerValue];
    if (elemIdx < 0) {
        if (outError) {
            *outError = [NSError errorWithDomain:@"CLICommands" code:1
                                        userInfo:@{NSLocalizedDescriptionKey:
                                                       [NSString stringWithFormat:@"Invalid element index in %@", elementId]}];
        }
        return nil;
    }

    NSUInteger winIdx = 0;
    AXElement *window = CLIResolveWindow(pid, windowId, &winIdx, outError);
    if (!window) return nil;

    NSArray<AXElement *> *flat = [AXElement flatTreeFromElement:window];
    if ((NSUInteger)elemIdx >= flat.count) {
        if (outError) {
            *outError = [NSError errorWithDomain:@"CLICommands" code:1
                                        userInfo:@{NSLocalizedDescriptionKey:
                                                       [NSString stringWithFormat:@"Element %@ not found (window has %lu elements)",
                                                         elementId, (unsigned long)flat.count]}];
        }
        return nil;
    }

    return flat[elemIdx];
}

// ──────────────────────────────────────────────
// Command implementations
// ──────────────────────────────────────────────

NSDictionary *CLICommandGetVersion(void) {
    return @{
        @"version": kVersion,
        @"build": kBuild,
        @"name": @"macOS UI Inspector"
    };
}

NSArray<NSDictionary *> *CLICommandGetApps(void) {
    if (!CLIEnsureAXTrusted()) return @[];

    NSArray<AXAppInfo *> *apps = [AXAppInfo runningApplications];
    NSMutableArray *jsonArray = [NSMutableArray arrayWithCapacity:apps.count];
    for (AXAppInfo *app in apps) {
        NSMutableDictionary *entry = [NSMutableDictionary dictionary];
        entry[@"pid"] = @(app.pid);
        entry[@"bundleId"] = app.bundleIdentifier ?: @"";
        entry[@"name"] = app.name ?: @"";
        NSRunningApplication *ra = [NSRunningApplication runningApplicationWithProcessIdentifier:app.pid];
        entry[@"frontmost"] = @(ra.isActive);
        entry[@"windowCount"] = @(app.windowCount);
        [jsonArray addObject:entry];
    }
    return jsonArray;
}

NSArray<NSDictionary *> *CLICommandGetWindows(pid_t pid) {
    if (!CLIEnsureAXTrusted()) return @[];

    AXElement *appElem = [[AXElement alloc] initWithAppPID:pid];
    NSArray<AXElement *> *windows = appElem.windows;

    NSMutableArray *jsonArray = [NSMutableArray arrayWithCapacity:windows.count];
    for (NSUInteger i = 0; i < windows.count; i++) {
        [jsonArray addObject:[CLIOutput windowToDict:windows[i] index:i]];
    }
    return jsonArray;
}

NSDictionary *CLICommandInspectWindow(pid_t pid, NSString *windowId,
                                       BOOL includeScreenshot,
                                       BOOL includeTree,
                                       BOOL bringToTop) {
    NSMutableDictionary *response = [NSMutableDictionary dictionary];

    NSUInteger winIdx = 0;
    NSError *err = nil;
    AXElement *window = CLIResolveWindow(pid, windowId, &winIdx, &err);
    if (!window) {
        response[@"error"] = err.localizedDescription ?: @"window not found";
        return response;
    }

    // Window info
    CGPoint pos = window.position;
    CGSize sz = window.size;
    response[@"window"] = @{
        @"title": window.title ?: @"",
        @"role": window.role ?: @"",
        @"frame": [CLIOutput rectToDict:CGRectMake(pos.x, pos.y, sz.width, sz.height)],
        @"minimized": @(window.isMinimized),
    };

    // Bring to top
    if (bringToTop) {
        NSRunningApplication *ra = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
        [ra unhide];
        [ra activateWithOptions:NSApplicationActivateIgnoringOtherApps];
        usleep(300000);
    }

    // Screenshot
    if (includeScreenshot) {
        NSError *ssErr = nil;
        NSString *screenshotPath = [CLIScreenshot captureAXWindow:window outputPath:nil error:&ssErr];
        if (screenshotPath) {
            response[@"screenshot"] = screenshotToBase64(screenshotPath);
        } else {
            response[@"screenshot"] = @{@"error": ssErr.localizedDescription ?: @"capture failed"};
        }
    }

    // Elements (first 100 from flat tree)
    NSArray<AXElement *> *flat = [AXElement flatTreeFromElement:window];
    NSMutableArray *elements = [NSMutableArray array];
    NSUInteger limit = MIN(flat.count, 100);
    for (NSUInteger i = 0; i < limit; i++) {
        NSString *elemId = [NSString stringWithFormat:@"element-%lu", (unsigned long)i];
        [elements addObject:[CLIOutput elementToDict:flat[i] withId:elemId]];
    }
    response[@"elements"] = elements;
    response[@"elementCount"] = @(flat.count);

    // Tree
    if (includeTree) {
        NSMutableArray *treeArray = [NSMutableArray array];
        for (NSUInteger i = 0; i < flat.count; i++) {
            AXElement *elem = flat[i];
            NSString *elemId = [NSString stringWithFormat:@"element-%lu", (unsigned long)i];
            NSMutableDictionary *entry = [NSMutableDictionary dictionary];
            entry[@"id"] = elemId;
            entry[@"role"] = elem.role ?: @"";
            if (elem.title.length > 0) entry[@"title"] = elem.title;
            if (elem.value && [elem.value isKindOfClass:[NSString class]] &&
                [(NSString *)elem.value length] > 0) {
                entry[@"value"] = elem.value;
            }
            AXElement *parent = elem.parent;
            if (parent) {
                NSUInteger pIdx = [flat indexOfObject:parent];
                if (pIdx != NSNotFound) {
                    entry[@"parentId"] = [NSString stringWithFormat:@"element-%lu", (unsigned long)pIdx];
                }
            }
            [treeArray addObject:entry];
        }
        response[@"tree"] = treeArray;
    }

    return response;
}

NSArray<NSDictionary *> *CLICommandGetTree(pid_t pid, NSString *windowId) {
    NSUInteger winIdx = 0;
    NSError *err = nil;
    AXElement *window = CLIResolveWindow(pid, windowId, &winIdx, &err);
    if (!window) return @[];

    NSArray<AXElement *> *flat = [AXElement flatTreeFromElement:window];
    NSMutableArray *jsonArray = [NSMutableArray arrayWithCapacity:flat.count];
    for (NSUInteger i = 0; i < flat.count; i++) {
        AXElement *elem = flat[i];
        NSString *elemId = [NSString stringWithFormat:@"element-%lu", (unsigned long)i];
        NSMutableDictionary *entry = [NSMutableDictionary dictionary];
        entry[@"id"] = elemId;
        entry[@"role"] = elem.role ?: @"";
        if (elem.title.length > 0) entry[@"title"] = elem.title;
        if (elem.value && [elem.value isKindOfClass:[NSString class]] &&
            [(NSString *)elem.value length] > 0) {
            entry[@"value"] = elem.value;
        }
        AXElement *parent = elem.parent;
        if (parent) {
            NSUInteger pIdx = [flat indexOfObject:parent];
            if (pIdx != NSNotFound) {
                entry[@"parentId"] = [NSString stringWithFormat:@"element-%lu", (unsigned long)pIdx];
            }
        }
        [jsonArray addObject:entry];
    }
    return jsonArray;
}

NSString *_Nullable CLICommandCaptureScreenshot(pid_t pid, NSString *windowId,
                                                  NSString *_Nullable outputPath,
                                                  BOOL bringToTop,
                                                  NSError **outError) {
    NSUInteger winIdx = 0;
    NSError *err = nil;
    AXElement *window = CLIResolveWindow(pid, windowId, &winIdx, &err);
    if (!window) {
        if (outError) *outError = err;
        return nil;
    }

    // Bring to top if requested
    if (bringToTop) {
        NSRunningApplication *ra = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
        [ra unhide];
        [ra activateWithOptions:NSApplicationActivateIgnoringOtherApps];
        usleep(300000);
    }

    return [CLIScreenshot captureAXWindow:window outputPath:outputPath error:outError];
}

NSDictionary *CLICommandActivateApp(pid_t pid) {
    NSMutableArray *actions = [NSMutableArray array];
    NSString *appName = @"";
    
    // Get app name
    NSArray<AXAppInfo *> *apps = [AXAppInfo runningApplications];
    for (AXAppInfo *a in apps) {
        if (a.pid == pid) { appName = a.name ?: @""; break; }
    }
    
    NSRunningApplication *ra = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
    if (ra) {
        [ra unhide];
        [actions addObject:@"unhide"];
        
        // Activate target app — use NSWorkspace launch for reliability
        NSURL *appURL = [ra bundleURL];
        if (appURL) {
            [[NSWorkspace sharedWorkspace] openURLs:@[]
                              withAppBundleIdentifier:ra.bundleIdentifier
                                              options:NSWorkspaceLaunchDefault
                       additionalEventParamDescriptor:nil
                                    launchIdentifiers:NULL];
            [actions addObject:@"workspaceActivate"];
        }
        
        // Also try NSRunningApplication activation
        [ra activateWithOptions:NSApplicationActivateIgnoringOtherApps];
        [actions addObject:@"activate"];
        
        // Give the system time to process
        usleep(300000);
        
        // Retry activation
        [ra activateWithOptions:NSApplicationActivateIgnoringOtherApps];
        [actions addObject:@"activate-retry"];
    }
    
    return @{
        @"success": @YES,
        @"actions": actions,
        @"app": appName,
        @"pid": @(pid)
    };
}

NSDictionary *CLICommandBringToTop(pid_t pid, NSString *windowId) {
    NSUInteger winIdx = 0;
    NSError *err = nil;
    AXElement *window = CLIResolveWindow(pid, windowId, &winIdx, &err);
    if (!window) {
        return @{@"success": @NO, @"error": err.localizedDescription ?: @"window not found"};
    }
    
    // Use shared activate function
    NSMutableDictionary *result = [CLICommandActivateApp(pid) mutableCopy];
    
    // Attempt to raise the specific window via AX
    usleep(200000);
    if (window) {
        AXUIElementPerformAction(window.elementRef, kAXRaiseAction);
        result[@"window"] = windowId ?: @"";
    }
    
    return result;
}

NSArray<NSDictionary *> *CLICommandFindElements(pid_t pid, NSString *windowId, NSString *text) {
    NSUInteger winIdx = 0;
    NSError *err = nil;
    AXElement *window = CLIResolveWindow(pid, windowId, &winIdx, &err);
    if (!window) return @[];

    // Search across title, value, and description (role names like 'AXButton' are not useful for text search)
    NSArray<AXElement *> *results = [AXElement searchInTree:window
                                                       role:nil
                                                      title:text
                                                      value:text];
    NSArray<AXElement *> *flat = [AXElement flatTreeFromElement:window];
    NSMutableArray *jsonArray = [NSMutableArray arrayWithCapacity:results.count];
    for (AXElement *elem in results) {
        NSUInteger idx = [flat indexOfObject:elem];
        if (idx != NSNotFound) {
            NSString *elemId = [NSString stringWithFormat:@"element-%lu", (unsigned long)idx];
            [jsonArray addObject:[CLIOutput elementToDict:elem withId:elemId]];
        }
    }
    return jsonArray;
}

NSDictionary *_Nullable CLICommandGetElement(pid_t pid, NSString *windowId, NSString *elementId,
                                               BOOL includeScreenshot, BOOL bringToTop,
                                               NSError **outError) {
    NSError *resolveErr = nil;
    AXElement *element = CLIResolveElement(pid, windowId, elementId, &resolveErr);
    if (!element) {
        if (outError) *outError = resolveErr;
        return nil;
    }

    // Bring window to top if requested (before screenshot)
    if (bringToTop) {
        NSRunningApplication *ra = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
        [ra unhide];
        [ra activateWithOptions:NSApplicationActivateIgnoringOtherApps];
        usleep(300000);
        // Also raise via AX
        NSUInteger winIdx = 0;
        NSError *winErr = nil;
        AXElement *window = CLIResolveWindow(pid, windowId, &winIdx, &winErr);
        if (window) {
            AXUIElementPerformAction(window.elementRef, kAXRaiseAction);
            usleep(200000);
        }
    }

    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    dict[@"id"] = elementId;
    dict[@"role"] = element.role ?: @"";
    if (element.subrole.length > 0) dict[@"subrole"] = element.subrole;
    if (element.title.length > 0) dict[@"title"] = element.title;
    if (element.elementDescription.length > 0) dict[@"description"] = element.elementDescription;
    if (element.value && [element.value isKindOfClass:[NSString class]] &&
        [(NSString *)element.value length] > 0) {
        dict[@"value"] = element.value;
    }
    dict[@"enabled"] = @(element.enabled);
    dict[@"focused"] = @(element.focused);
    CGPoint pos = element.position;
    CGSize sz = element.size;
    dict[@"frame"] = [CLIOutput rectToDict:CGRectMake(pos.x, pos.y, sz.width, sz.height)];

    NSArray *actionNames = element.actionNames;
    if (actionNames.count > 0) {
        dict[@"actions"] = actionNames;
    }

    // All attributes
    NSMutableDictionary *attrs = [NSMutableDictionary dictionary];
    for (NSString *attrName in element.attributeNames) {
        id val = [element attributeValue:attrName];
        if (val && val != (id)kCFNull) {
            if ([val isKindOfClass:[NSString class]]) {
                attrs[attrName] = val;
            } else if ([val isKindOfClass:[NSNumber class]]) {
                attrs[attrName] = val;
            } else {
                attrs[attrName] = [NSString stringWithFormat:@"%@", val];
            }
        }
    }
    dict[@"attributes"] = attrs;

    // Parent info (resolve from fresh flat tree to find index)
    NSError *parentErr = nil;
    NSUInteger winIdx = 0;
    AXElement *window = CLIResolveWindow(pid, windowId, &winIdx, &parentErr);
    if (window) {
        NSArray<AXElement *> *flat = [AXElement flatTreeFromElement:window];
        AXElement *parent = element.parent;
        if (parent) {
            NSUInteger pIdx = [flat indexOfObject:parent];
            if (pIdx != NSNotFound) {
                dict[@"parentId"] = [NSString stringWithFormat:@"element-%lu", (unsigned long)pIdx];
            }
        }
        dict[@"childCount"] = @(element.children.count);
    }

    // Cropped element screenshot
    if (includeScreenshot) {
        NSUInteger _winIdx = 0;
        NSError *winErr = nil;
        AXElement *window = CLIResolveWindow(pid, windowId, &_winIdx, &winErr);
        if (window) {
            NSError *ssErr = nil;
            NSString *ssPath = [CLIScreenshot captureAXElement:element
                                                     parentWindow:window
                                                       outputPath:nil
                                                            error:&ssErr];
            if (ssPath) {
                dict[@"screenshot"] = screenshotToBase64(ssPath);
            } else {
                dict[@"screenshot"] = @{@"error": ssErr.localizedDescription ?: @"capture failed"};
            }
        }
    }

    return dict;
}

// ──────────────────────────────────────────────
// New command implementations
// ──────────────────────────────────────────────

NSArray<NSDictionary *> *CLICommandGetElements(pid_t pid, NSString *windowId) {
    NSUInteger winIdx = 0;
    NSError *err = nil;
    AXElement *window = CLIResolveWindow(pid, windowId, &winIdx, &err);
    if (!window) return @[];

    NSArray<AXElement *> *flat = [AXElement flatTreeFromElement:window];
    NSMutableArray *elements = [NSMutableArray arrayWithCapacity:flat.count];
    for (NSUInteger i = 0; i < flat.count; i++) {
        NSString *elemId = [NSString stringWithFormat:@"element-%lu", (unsigned long)i];
        [elements addObject:[CLIOutput elementToDict:flat[i] withId:elemId]];
    }
    return elements;
}

NSArray<NSDictionary *> *CLICommandFindApps(NSString *text) {
    if (!text || text.length == 0) return @[];
    NSArray<NSDictionary *> *allApps = CLICommandGetApps();
    NSMutableArray *results = [NSMutableArray array];
    for (NSDictionary *app in allApps) {
        NSString *name = app[@"name"] ?: @"";
        NSString *bundleId = app[@"bundleId"] ?: @"";
        if ([name localizedCaseInsensitiveContainsString:text] ||
            [bundleId localizedCaseInsensitiveContainsString:text]) {
            [results addObject:app];
        }
    }
    return results;
}

NSDictionary *CLICommandFindWindows(pid_t pid, NSString *text, BOOL includeScreenshot, BOOL bringToTop) {
    NSMutableDictionary *response = [NSMutableDictionary dictionary];

    AXElement *appElem = [[AXElement alloc] initWithAppPID:pid];
    NSArray<AXElement *> *windows = appElem.windows;

    NSMutableArray *results = [NSMutableArray array];
    for (NSUInteger i = 0; i < windows.count; i++) {
        AXElement *win = windows[i];
        NSString *title = win.title ?: @"";
        if ([title localizedCaseInsensitiveContainsString:text]) {
            [results addObject:[CLIOutput windowToDict:win index:i]];
        }
    }

    response[@"results"] = results;
    response[@"count"] = @(results.count);
    response[@"text"] = text;

    // Screenshot of first matching window
    if (includeScreenshot && results.count > 0) {
        NSString *matchWindowId = results[0][@"id"];
        if (matchWindowId) {
            NSError *ssErr = nil;
            NSString *ssPath = CLICommandCaptureScreenshot(pid, matchWindowId, nil, bringToTop, &ssErr);
            if (ssPath) {
                response[@"screenshot"] = screenshotToBase64(ssPath);
            }
        }
    }

    return response;
}

NSDictionary *CLICommandGetApp(pid_t pid, BOOL includeScreenshot, BOOL bringToTop) {
    NSMutableDictionary *response = [NSMutableDictionary dictionary];

    NSArray<AXAppInfo *> *apps = [AXAppInfo runningApplications];
    AXAppInfo *foundApp = nil;
    for (AXAppInfo *app in apps) {
        if (app.pid == pid) {
            foundApp = app;
            break;
        }
    }

    if (!foundApp) {
        response[@"error"] = [NSString stringWithFormat:@"No running app with PID %d", pid];
        return response;
    }

    response[@"pid"] = @(foundApp.pid);
    response[@"name"] = foundApp.name ?: @"";
    response[@"bundleId"] = foundApp.bundleIdentifier ?: @"";
    response[@"windowCount"] = @(foundApp.windowCount);
    NSRunningApplication *ra = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
    response[@"frontmost"] = @(ra.isActive);

    // Window details
    AXElement *appElem = [[AXElement alloc] initWithAppPID:pid];
    NSArray<AXElement *> *windows = appElem.windows;
    NSMutableArray *windowList = [NSMutableArray arrayWithCapacity:windows.count];
    for (NSUInteger i = 0; i < windows.count; i++) {
        [windowList addObject:[CLIOutput windowToDict:windows[i] index:i]];
    }
    response[@"windows"] = windowList;

    // Screenshot of frontmost window
    if (includeScreenshot && windowList.count > 0) {
        // Find the frontmost window (first non-minimized window, or window-0)
        NSString *ssWindowId = @"window-0";
        for (NSDictionary *win in windowList) {
            if (![win[@"minimized"] boolValue]) {
                ssWindowId = win[@"id"];
                break;
            }
        }
        NSError *ssErr = nil;
        NSString *ssPath = CLICommandCaptureScreenshot(pid, ssWindowId, nil, bringToTop, &ssErr);
        if (ssPath) {
            response[@"screenshot"] = screenshotToBase64(ssPath);
        } else {
            response[@"screenshot"] = @{@"error": ssErr.localizedDescription ?: @"capture failed"};
        }
    }

    return response;
}

// ──────────────────────────────────────────────
// Keyboard & Mouse Simulation (CGEvent-based)
// ──────────────────────────────────────────────

/// Map a character to its CG key code and whether shift is needed.
/// Returns YES if the character was mapped.
static BOOL charToKeyCode(unichar ch, CGKeyCode *outCode, BOOL *outShift) {
    // Lowercase letters
    if (ch >= 'a' && ch <= 'z') {
        *outCode = (CGKeyCode)(kVK_ANSI_A + (ch - 'a'));
        *outShift = NO;
        return YES;
    }
    // Uppercase letters
    if (ch >= 'A' && ch <= 'Z') {
        *outCode = (CGKeyCode)(kVK_ANSI_A + (ch - 'A'));
        *outShift = YES;
        return YES;
    }
    // Digits
    if (ch >= '0' && ch <= '9') {
        *outCode = (CGKeyCode)(kVK_ANSI_0 + (ch - '0'));
        *outShift = NO;
        return YES;
    }
    // Common special characters (US layout)
    switch (ch) {
        case ' ':  *outCode = kVK_Space;                *outShift = NO;  return YES;
        case '.':  *outCode = kVK_ANSI_Period;          *outShift = NO;  return YES;
        case ',':  *outCode = kVK_ANSI_Comma;           *outShift = NO;  return YES;
        case '-':  *outCode = kVK_ANSI_Minus;           *outShift = NO;  return YES;
        case '=':  *outCode = kVK_ANSI_Equal;           *outShift = NO;  return YES;
        case '/':  *outCode = kVK_ANSI_Slash;           *outShift = NO;  return YES;
        case '\\': *outCode = kVK_ANSI_Backslash;      *outShift = NO;  return YES;
        case ';':  *outCode = kVK_ANSI_Semicolon;       *outShift = NO;  return YES;
        case '\'': *outCode = kVK_ANSI_Quote;          *outShift = NO;  return YES;
        case '[':  *outCode = kVK_ANSI_LeftBracket;     *outShift = NO;  return YES;
        case ']':  *outCode = kVK_ANSI_RightBracket;    *outShift = NO;  return YES;
        case '`':  *outCode = kVK_ANSI_Grave;           *outShift = NO;  return YES;
        case '\n': *outCode = kVK_Return;               *outShift = NO;  return YES;
        case '\t': *outCode = kVK_Tab;                  *outShift = NO;  return YES;
        // Shifted symbols
        case '!':  *outCode = kVK_ANSI_1;               *outShift = YES; return YES;
        case '@':  *outCode = kVK_ANSI_2;               *outShift = YES; return YES;
        case '#':  *outCode = kVK_ANSI_3;               *outShift = YES; return YES;
        case '$':  *outCode = kVK_ANSI_4;               *outShift = YES; return YES;
        case '%':  *outCode = kVK_ANSI_5;               *outShift = YES; return YES;
        case '^':  *outCode = kVK_ANSI_6;               *outShift = YES; return YES;
        case '&':  *outCode = kVK_ANSI_7;               *outShift = YES; return YES;
        case '*':  *outCode = kVK_ANSI_8;               *outShift = YES; return YES;
        case '(':  *outCode = kVK_ANSI_9;               *outShift = YES; return YES;
        case ')':  *outCode = kVK_ANSI_0;               *outShift = YES; return YES;
        case '_':  *outCode = kVK_ANSI_Minus;           *outShift = YES; return YES;
        case '+':  *outCode = kVK_ANSI_Equal;           *outShift = YES; return YES;
        case '{':  *outCode = kVK_ANSI_LeftBracket;     *outShift = YES; return YES;
        case '}':  *outCode = kVK_ANSI_RightBracket;    *outShift = YES; return YES;
        case '|':  *outCode = kVK_ANSI_Backslash;       *outShift = YES; return YES;
        case ':':  *outCode = kVK_ANSI_Semicolon;       *outShift = YES; return YES;
        case '"':  *outCode = kVK_ANSI_Quote;          *outShift = YES; return YES;
        case '<':  *outCode = kVK_ANSI_Comma;           *outShift = YES; return YES;
        case '>':  *outCode = kVK_ANSI_Period;          *outShift = YES; return YES;
        case '?':  *outCode = kVK_ANSI_Slash;           *outShift = YES; return YES;
        case '~':  *outCode = kVK_ANSI_Grave;           *outShift = YES; return YES;
        default:   return NO;
    }
}

/// Post a single key event (down or up) with optional modifiers.
static void postKeyEvent(CGKeyCode keyCode, BOOL keyDown, uint64_t flags, pid_t targetPID) {
    CGEventRef event = CGEventCreateKeyboardEvent(NULL, keyCode, keyDown);
    if (!event) return;
    if (flags != 0) {
        CGEventSetFlags(event, flags);
    }
    if (targetPID > 0) {
        CGEventPostToPid(targetPID, event);
    } else {
        CGEventPost(kCGHIDEventTap, event);
    }
    CFRelease(event);
}

/// Post a modifier key event (down + up) with specific flags.
static void __unused postModifierTap(uint64_t flags, pid_t targetPID) {
    // Send modifier down
    CGEventRef down = CGEventCreateKeyboardEvent(NULL, (CGKeyCode)0, YES);
    if (!down) return;
    CGEventSetFlags(down, flags);
    if (targetPID > 0) CGEventPostToPid(targetPID, down);
    else CGEventPost(kCGHIDEventTap, down);
    CFRelease(down);

    usleep(50000);

    // Send modifier up
    CGEventRef up = CGEventCreateKeyboardEvent(NULL, (CGKeyCode)0, NO);
    if (!up) return;
    CGEventSetFlags(up, flags);
    if (targetPID > 0) CGEventPostToPid(targetPID, up);
    else CGEventPost(kCGHIDEventTap, up);
    CFRelease(up);
}

/// Parse modifier string like "cmd+shift" into CGEventFlags.
uint64_t CLICommandParseModifiers(NSString *modStr) {
    if (!modStr || modStr.length == 0) return 0;
    uint64_t flags = 0;
    NSArray *parts = [modStr componentsSeparatedByString:@"+"];
    for (NSString *part in parts) {
        NSString *p = [part lowercaseString];
        if ([p isEqualToString:@"cmd"] || [p isEqualToString:@"command"]) flags |= kCGEventFlagMaskCommand;
        else if ([p isEqualToString:@"shift"]) flags |= kCGEventFlagMaskShift;
        else if ([p isEqualToString:@"alt"] || [p isEqualToString:@"option"]) flags |= kCGEventFlagMaskAlternate;
        else if ([p isEqualToString:@"ctrl"] || [p isEqualToString:@"control"]) flags |= kCGEventFlagMaskControl;
        else if ([p isEqualToString:@"fn"] || [p isEqualToString:@"function"]) flags |= kCGEventFlagMaskSecondaryFn;
    }
    return flags;
}

/// Post a mouse event at the given position.
static void postMouseEvent(CGEventType type, CGMouseButton button, CGPoint point, int64_t clickCount) {
    CGEventRef event = CGEventCreateMouseEvent(NULL, type, point, button);
    if (!event) return;
    if (clickCount > 0) {
        CGEventSetIntegerValueField(event, kCGMouseEventClickState, clickCount);
    }
    CGEventPost(kCGHIDEventTap, event);
    CFRelease(event);
}

// ── Public implementations ──

NSDictionary *CLICommandSendKeys(NSString *text, pid_t targetPID) {
    if (!text || text.length == 0) {
        return @{@"success": @NO, @"error": @"No text provided"};    }

    NSMutableArray *events = [NSMutableArray array];
    NSInteger errorCount = 0;

    for (NSUInteger i = 0; i < text.length; i++) {
        unichar ch = [text characterAtIndex:i];
        CGKeyCode code = 0;
        BOOL shift = NO;

        if (!charToKeyCode(ch, &code, &shift)) {
            errorCount++;
            continue;
        }

        uint64_t flags = 0;
        if (shift) flags |= kCGEventFlagMaskShift;

        // Key down
        postKeyEvent(code, YES, flags, targetPID);
        [events addObject:@"down"];
        usleep(20000); // 20ms between down/up

        // Key up
        postKeyEvent(code, NO, flags, targetPID);
        [events addObject:@"up"];
        usleep(20000); // 20ms between characters
    }

    return @{
        @"success": @YES,
        @"characters": @(text.length),
        @"events": @(events.count / 2),
        @"errors": @(errorCount)
    };
}

NSDictionary *CLICommandSendKeyEvent(unsigned short keyCode, uint64_t flags, pid_t targetPID, BOOL keyDown) {
    postKeyEvent((CGKeyCode)keyCode, keyDown, flags, targetPID);
    return @{
        @"success": @YES,
        @"keyCode": @(keyCode),
        @"flags": @(flags),
        @"keyDown": @(keyDown)
    };
}

NSDictionary *CLICommandMouseMove(CGFloat x, CGFloat y) {
    CGPoint point = CGPointMake(x, y);
    CGEventRef moveEvent = CGEventCreateMouseEvent(NULL, kCGEventMouseMoved, point, kCGMouseButtonLeft);
    if (!moveEvent) {
        return @{@"success": @NO, @"error": @"Failed to create mouse event"};
    }
    CGEventPost(kCGHIDEventTap, moveEvent);
    CFRelease(moveEvent);

    return @{
        @"success": @YES,
        @"x": @(x),
        @"y": @(y),
        @"action": @"move"
    };
}

NSDictionary *CLICommandMouseClick(CGFloat x, CGFloat y, NSString *button, NSInteger clickCount) {
    CGMouseButton btn = kCGMouseButtonLeft;
    if ([button isEqualToString:@"right"]) btn = kCGMouseButtonRight;
    else if ([button isEqualToString:@"middle"]) btn = kCGMouseButtonCenter;

    CGPoint point;
    if (x >= 0 && y >= 0) {
        point = CGPointMake(x, y);
        // Move first
        CLICommandMouseMove(x, y);
        usleep(100000);
    } else {
        // Use current position
        CGEventRef event = CGEventCreate(NULL);
        if (event) {
            CGPoint curPos = CGEventGetLocation(event);
            point = curPos;
            CFRelease(event);
        } else {
            return @{@"success": @NO, @"error": @"Failed to get current mouse position"};
        }
    }

    if (clickCount <= 0) clickCount = 1;

    // Mouse down
    postMouseEvent(kCGEventLeftMouseDown + (btn == kCGMouseButtonRight ? 2 : (btn == kCGMouseButtonCenter ? 4 : 0)),
                   btn, point, clickCount);
    usleep(50000);

    // Mouse up
    postMouseEvent(kCGEventLeftMouseUp + (btn == kCGMouseButtonRight ? 2 : (btn == kCGMouseButtonCenter ? 4 : 0)),
                   btn, point, clickCount);

    return @{
        @"success": @YES,
        @"x": @(point.x),
        @"y": @(point.y),
        @"button": button ?: @"left",
        @"clickCount": @(clickCount),
        @"action": @"click"
    };
}

NSDictionary *CLICommandMouseDrag(CGFloat fromX, CGFloat fromY, CGFloat toX, CGFloat toY, NSString *button) {
    CGMouseButton btn = kCGMouseButtonLeft;
    if ([button isEqualToString:@"right"]) btn = kCGMouseButtonRight;

    CGPoint fromPoint = CGPointMake(fromX, fromY);
    CGPoint toPoint = CGPointMake(toX, toY);

    // Move to start first
    CLICommandMouseMove(fromX, fromY);
    usleep(100000);

    CGEventType downType = (btn == kCGMouseButtonLeft) ? kCGEventLeftMouseDown : kCGEventRightMouseDown;
    CGEventType dragType = (btn == kCGMouseButtonLeft) ? kCGEventLeftMouseDragged : kCGEventRightMouseDragged;
    CGEventType upType   = (btn == kCGMouseButtonLeft) ? kCGEventLeftMouseUp   : kCGEventRightMouseUp;

    // Mouse down at start
    postMouseEvent(downType, btn, fromPoint, 1);
    usleep(100000);

    // Drag in steps for smooth movement
    CGFloat steps = 10.0;
    for (CGFloat i = 1; i <= steps; i++) {
        CGFloat t = i / steps;
        CGPoint mid = CGPointMake(fromX + (toX - fromX) * t, fromY + (toY - fromY) * t);
        postMouseEvent(dragType, btn, mid, 1);
        usleep(30000);
    }

    usleep(100000);

    // Mouse up at end
    postMouseEvent(upType, btn, toPoint, 1);

    return @{
        @"success": @YES,
        @"fromX": @(fromX), @"fromY": @(fromY),
        @"toX": @(toX), @"toY": @(toY),
        @"button": button ?: @"left",
        @"action": @"drag"
    };
}

NSDictionary *CLICommandScroll(CGFloat deltaX, CGFloat deltaY, CGFloat x, CGFloat y) {
    CGPoint scrollPoint = CGPointMake(x, y);

    CGEventRef event = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 2, (int32_t)deltaY, (int32_t)deltaX);
    if (!event) {
        return @{@"success": @NO, @"error": @"Failed to create scroll event"};
    }
    CGEventSetLocation(event, scrollPoint);
    CGEventPost(kCGHIDEventTap, event);
    CFRelease(event);

    return @{
        @"success": @YES,
        @"deltaX": @(deltaX), @"deltaY": @(deltaY),
        @"action": @"scroll"
    };
}

// ──────────────────────────────────────────────
// Pick element at screen coordinates
// ──────────────────────────────────────────────

NSDictionary *CLICommandPickElement(CGFloat x, CGFloat y, BOOL includeScreenshot) {
    // Use system-wide AX to find element at position
    AXUIElementRef sysWide = AXUIElementCreateSystemWide();
    AXUIElementRef elementRef = NULL;
    AXError axErr = AXUIElementCopyElementAtPosition(sysWide, x, y, &elementRef);
    CFRelease(sysWide);

    if (axErr != kAXErrorSuccess || !elementRef) {
        return @{@"success": @NO, @"error": @"No accessibility element found at that position"};
    }

    // Get PID
    pid_t pid = 0;
    AXUIElementGetPid(elementRef, &pid);

    // Wrap in AXElement
    AXElement *elem = [[AXElement alloc] initWithElementRef:elementRef];
    CFRelease(elementRef);

    if (!elem) {
        return @{@"success": @NO, @"error": @"Failed to create element wrapper"};
    }

    // Gather element attributes
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    result[@"success"] = @YES;
    result[@"pid"] = @(pid);
    if (elem.role) result[@"role"] = elem.role;
    if (elem.title) result[@"title"] = elem.title;
    if (elem.value) result[@"value"] = elem.value;
    result[@"enabled"] = @(elem.enabled);
    if (elem.elementDescription) result[@"description"] = elem.elementDescription;

    // Get frame from position + size
    CGPoint pos = elem.position;
    CGSize sz = elem.size;
    result[@"frame"] = @{
        @"x": @(pos.x),
        @"y": @(pos.y),
        @"width": @(sz.width),
        @"height": @(sz.height)
    };

    // Get actions
    NSArray *actions = elem.actionNames;
    if (actions.count > 0) result[@"actions"] = actions;

    return result;
}

NSDictionary *CLICommandGetMousePosition(void) {
    CGEventRef event = CGEventCreate(NULL);
    if (!event) {
        return @{@"success": @NO, @"error": @"Failed to get mouse position"};
    }
    CGPoint pos = CGEventGetLocation(event);
    CFRelease(event);

    return @{
        @"success": @YES,
        @"x": @(pos.x),
        @"y": @(pos.y)
    };
}

// ──────────────────────────────────────────────
// Existing code continues below
// ──────────────────────────────────────────────

NSDictionary *CLICommandPerformAction(pid_t pid, NSString *windowId, NSString *elementId, NSString *action) {
    NSError *err = nil;
    AXElement *element = CLIResolveElement(pid, windowId, elementId, &err);
    if (!element) {
        return @{@"success": @NO, @"action": action ?: @"", @"elementId": elementId ?: @"", @"error": err.localizedDescription ?: @"element not found"};
    }

    if (!action || action.length == 0) {
        return @{@"success": @NO, @"action": @"", @"elementId": elementId, @"error": @"No action specified"};
    }

    BOOL performed = [element performAction:action];
    if (performed) {
        return @{@"success": @YES, @"action": action, @"elementId": elementId};
    } else {
        return @{@"success": @NO, @"action": action, @"elementId": elementId, @"error": [NSString stringWithFormat:@"Action '%@' failed", action]};
    }
}
