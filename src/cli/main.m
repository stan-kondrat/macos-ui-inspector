// cli/main.m — CLI entry point for macOS UI Inspector
// Exports CLIMain() which is called from the unified binary when args are present.
//
// Now uses shared CLICommands (src/core/CLICommands.h) for all command logic.
// CLI-specific formatting and error handling remain here.

#import <Foundation/Foundation.h>
#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>
#import <CoreGraphics/CoreGraphics.h>

#import "CLIOutput.h"
#import "CLIScreenshot.h"
#import "../core/AXUtils.h"
#import "../core/AXAppInfo.h"
#import "../core/AXElement.h"
#import "../core/CLICommands.h"

// ── Forward declarations ──
static void handleScreenshotOutput(NSMutableDictionary *result, NSDictionary *opts);

// ──────────────────────────────────────────────
// Version
// ──────────────────────────────────────────────
static NSString *const kVersion = @"1.0.0";
static NSString *const kBuild = @"1";

// ──────────────────────────────────────────────
// Forward declarations for command handlers
// ──────────────────────────────────────────────
static int cmdListApps(NSDictionary *opts, BOOL json);
static int cmdListWindows(NSDictionary *opts, BOOL json);
static int cmdListElements(NSDictionary *opts, BOOL json);
static int cmdListElementTree(NSDictionary *opts, BOOL json);
static int cmdFindApps(NSDictionary *opts, BOOL json);
static int cmdFindWindows(NSDictionary *opts, BOOL json);
static int cmdFindElements(NSDictionary *opts, BOOL json);
static int cmdGetApp(NSDictionary *opts, BOOL json);
static int cmdGetWindow(NSDictionary *opts, BOOL json);
static int cmdGetElement(NSDictionary *opts, BOOL json);
static int cmdPerformAction(NSDictionary *opts, BOOL json);
static int cmdBringToTop(NSDictionary *opts, BOOL json);
static int cmdVersion(NSDictionary *opts, BOOL json);
static int cmdSendKeys(NSDictionary *opts, BOOL json);
static int cmdPressKey(NSDictionary *opts, BOOL json);
static int cmdMouseMove(NSDictionary *opts, BOOL json);
static int cmdMouseClick(NSDictionary *opts, BOOL json);
static int cmdMouseDrag(NSDictionary *opts, BOOL json);
static int cmdScroll(NSDictionary *opts, BOOL json);
static int cmdGetMousePosition(NSDictionary *opts, BOOL json);

// ──────────────────────────────────────────────
// Helpers
// ──────────────────────────────────────────────

/// Check accessibility trust, print error and return NO if not trusted.
static BOOL ensureAXTrusted(void) {
    if (!CLIEnsureAXTrusted()) {
        [CLIOutput printError:@"Accessibility permission not granted."];
        [CLIOutput printError:@"Go to: System Settings → Privacy & Security → Accessibility"];
        return NO;
    }
    return YES;
}

/// Resolve an app from --pid or --app opts. Returns AXAppInfo or nil.
static AXAppInfo *resolveApp(NSDictionary *opts, BOOL *found) {
    *found = NO;
    NSArray<AXAppInfo *> *apps = [AXAppInfo runningApplications];

    NSNumber *pidNum = opts[@"pid"];
    NSString *appName = opts[@"app"];

    if (pidNum) {
        pid_t targetPid = (pid_t)[pidNum intValue];
        for (AXAppInfo *app in apps) {
            if (app.pid == targetPid) {
                *found = YES;
                return app;
            }
        }
        [CLIOutput printError:@"No running app with PID %d", targetPid];
        return nil;
    }

    if (appName) {
        for (AXAppInfo *app in apps) {
            if ([app.name localizedCaseInsensitiveContainsString:appName] ||
                [app.bundleIdentifier localizedCaseInsensitiveContainsString:appName]) {
                *found = YES;
                return app;
            }
        }
        [CLIOutput printError:@"App '%@' not found", appName];
        return nil;
    }

    [CLIOutput printError:@"Either --pid or --app is required"];
    return nil;
}

/// Resolve a window by its "window-N" ID from the given app.
/// Returns the AXElement for the window and sets *windowIndex.
static AXElement *resolveWindow(AXAppInfo *app, NSString *windowId, NSUInteger *windowIndex) {
    NSError *err = nil;
    AXElement *window = CLIResolveWindow(app.pid, windowId, windowIndex, &err);
    if (!window) {
        [CLIOutput printError:@"%@", err.localizedDescription ?: [NSString stringWithFormat:@"Window %@ not found", windowId]];
    }
    return window;
}

/// Print usage to stderr
static void printUsage(void) {
    [CLIOutput printError:@"macOS UI Inspector v%@", kVersion];
    [CLIOutput printError:@""];
    [CLIOutput printError:@"Usage:"];
    [CLIOutput printError:@"  macOS-UI-Inspector <command> [options]"];
    [CLIOutput printError:@"  macOS-UI-Inspector --mcp [--host <ip>] [--port <n>]"];
    [CLIOutput printError:@""];
    [CLIOutput printError:@"Commands:"];
    [CLIOutput printError:@"  list-apps                   List running applications"];
    [CLIOutput printError:@"  list-windows --app <n>      List windows of an app"];
    [CLIOutput printError:@"  list-elements --window <id> Flat UI element list for a window"];
    [CLIOutput printError:@"  list-element-tree --window <id>  Element tree with parent refs"];
    [CLIOutput printError:@"  find-apps --text <s>        Search apps by name/bundle ID"];
    [CLIOutput printError:@"  find-windows --text <s>     Search windows by title"];
    [CLIOutput printError:@"  find-elements --window <id> --text <s>  Search elements by text"];
    [CLIOutput printError:@"  get-app                     Deep detail for one app"];
    [CLIOutput printError:@"  get-window --window <id>    Deep detail for one window"];
    [CLIOutput printError:@"  get-element --id <eid>      Deep detail for one element"];
    [CLIOutput printError:@"  perform-action --id <eid> --action <name>  Execute AX action"];
    [CLIOutput printError:@"  bring-to-top --window <id>  Bring window to front"];
    [CLIOutput printError:@""];
    [CLIOutput printError:@"Keyboard & Mouse: (requires Screen Recording permission)"];
    [CLIOutput printError:@"  send-keys --text <s>           Type text into active app"];
    [CLIOutput printError:@"  press-key --key-code <n>       Send a key press by key code"];
    [CLIOutput printError:@"                                [--modifiers cmd+shift+alt+ctrl]"];
    [CLIOutput printError:@"  mouse-move --x <n> --y <n>    Move mouse to coordinates"];
    [CLIOutput printError:@"  mouse-click [--x <n> --y <n>] Click at position"];
    [CLIOutput printError:@"                                [--button left|right|middle]"];
    [CLIOutput printError:@"                                [--click-count 1|2]"];
    [CLIOutput printError:@"  mouse-drag --from-x <n> --from-y <n>"];
    [CLIOutput printError:@"             --to-x <n> --to-y <n>  Drag mouse"];
    [CLIOutput printError:@"  scroll [--x <n> --y <n>] --delta-x <n> --delta-y <n>  Scroll"];
    [CLIOutput printError:@"  get-mouse-position            Get current cursor position"];
    [CLIOutput printError:@"  version                     Print version"];
    [CLIOutput printError:@""];
    [CLIOutput printError:@"MCP server mode:"];
    [CLIOutput printError:@"  --mcp                     Start MCP server (default: 127.0.0.1:9020)"];
    [CLIOutput printError:@"  --host <ip>               MCP server host (default: 127.0.0.1)"];
    [CLIOutput printError:@"  --port <n>                MCP server port (default: 9020)"];
    [CLIOutput printError:@""];
    [CLIOutput printError:@"Global options:"];
    [CLIOutput printError:@"  --json                    Output in JSON format"];
    [CLIOutput printError:@"  --quiet                   Suppress non-JSON output"];
    [CLIOutput printError:@"  --verbose                 Enable diagnostic output"];
    [CLIOutput printError:@""];
    [CLIOutput printError:@"Command options:"];
    [CLIOutput printError:@"  --pid <n>                 Process ID"];
    [CLIOutput printError:@"  --app <name>              App name or bundle ID"];
    [CLIOutput printError:@"  --window <id>             Window ID (window-0, window-1, ...)"];
    [CLIOutput printError:@"  --output <path>           Output file path"];
    [CLIOutput printError:@"  --text <str>              Search text"];
    [CLIOutput printError:@"  --id <eid>                Element ID (element-0, element-1, ...)"];
    [CLIOutput printError:@"  --action <name>           AX action name (AXPress, AXShowMenu, etc.)"];
    [CLIOutput printError:@"  --screenshot              Include screenshot in get-window output"];
    [CLIOutput printError:@"  --bring-to-top            Bring window to front (default: true when --screenshot is set, false otherwise)"];
    [CLIOutput printError:@"  --tree                    Include tree in get-window output"];
    [CLIOutput printError:@""];
    [CLIOutput printError:@"Exit codes:"];
    [CLIOutput printError:@"  0  Success"];
    [CLIOutput printError:@"  1  General error"];
    [CLIOutput printError:@"  2  App not found"];
    [CLIOutput printError:@"  3  Window not found"];
    [CLIOutput printError:@"  4  Accessibility unavailable"];
    [CLIOutput printError:@"  5  Screenshot failed"];
    [CLIOutput printError:@"  6  Permission denied"];
}

// ──────────────────────────────────────────────
// Argument parsing
// ──────────────────────────────────────────────
typedef struct {
    NSString *command;
    NSMutableDictionary *opts;
    BOOL json;
    BOOL quiet;
    BOOL verbose;
} ParsedArgs;

static ParsedArgs parseArgs(NSArray<NSString *> *args) {
    ParsedArgs result;
    result.command = nil;
    result.opts = [NSMutableDictionary dictionary];
    result.json = NO;
    result.quiet = NO;
    result.verbose = NO;

    // args[0] is the binary path; skip it
    for (NSUInteger i = 1; i < args.count; i++) {
        NSString *arg = args[i];

        if ([arg isEqualToString:@"--mcp"]) {
            // --mcp is handled by main.m, skip here
            continue;
        } else if ([arg isEqualToString:@"--json"]) {
            result.json = YES;
        } else if ([arg isEqualToString:@"--quiet"]) {
            result.quiet = YES;
        } else if ([arg isEqualToString:@"--verbose"]) {
            result.verbose = YES;
        } else if ([arg isEqualToString:@"--screenshot"]) {
            result.opts[@"screenshot"] = @YES;
        } else if ([arg isEqualToString:@"--bring-to-top"]) {
            result.opts[@"bringToTop"] = @YES;
        } else if ([arg isEqualToString:@"--tree"]) {
            result.opts[@"tree"] = @YES;
        } else if ([arg hasPrefix:@"--"]) {
            // --key value or --key=value
            NSString *key = arg;
            NSString *value = nil;
            NSRange eq = [arg rangeOfString:@"="];
            if (eq.location != NSNotFound) {
                key = [arg substringToIndex:eq.location];
                value = [arg substringFromIndex:eq.location + 1];
            } else if (i + 1 < args.count) {
                value = args[++i];
            } else {
                result.opts[[arg substringFromIndex:2]] = @"";
                continue;
            }
            result.opts[[key substringFromIndex:2]] = value;
        } else if (result.command == nil) {
            result.command = arg;
        } else {
            [CLIOutput printError:@"Unexpected argument: %@", arg];
        }
    }

    return result;
}

// ──────────────────────────────────────────────
// CLIMain — entry point called from unified binary
// ──────────────────────────────────────────────
int CLIMain(int argc, const char *argv[]) {
    @autoreleasepool {
        NSArray<NSString *> *args = [[NSProcessInfo processInfo] arguments];

        if (args.count < 2) {
            printUsage();
            return CLIExitGeneralError;
        }

        ParsedArgs parsed = parseArgs(args);
        NSString *cmd = parsed.command;

        if (!cmd) {
            printUsage();
            return CLIExitGeneralError;
        }

        // Handle --output-file (redirect all output to a file)
        if (parsed.opts[@"output-file"]) {
            [CLIOutput setOutputFile:parsed.opts[@"output-file"]];
        }

        // Resolve --app to --pid convenience
        if (parsed.opts[@"app"] && !parsed.opts[@"pid"]) {
            NSArray<AXAppInfo *> *apps = [AXAppInfo runningApplications];
            NSString *appName = parsed.opts[@"app"];
            for (AXAppInfo *app in apps) {
                if ([app.name localizedCaseInsensitiveContainsString:appName] ||
                    [app.bundleIdentifier localizedCaseInsensitiveContainsString:appName]) {
                    parsed.opts[@"pid"] = @(app.pid);
                    break;
                }
            }
            if (!parsed.opts[@"pid"]) {
                [CLIOutput printError:@"App '%@' not found", appName];
                return CLIExitAppNotFound;
            }
        }

        if ([cmd isEqualToString:@"list-apps"]) {
            return cmdListApps(parsed.opts, parsed.json);
        } else if ([cmd isEqualToString:@"list-windows"]) {
            return cmdListWindows(parsed.opts, parsed.json);
        } else if ([cmd isEqualToString:@"list-elements"]) {
            return cmdListElements(parsed.opts, parsed.json);
        } else if ([cmd isEqualToString:@"list-element-tree"]) {
            return cmdListElementTree(parsed.opts, parsed.json);
        } else if ([cmd isEqualToString:@"find-apps"]) {
            return cmdFindApps(parsed.opts, parsed.json);
        } else if ([cmd isEqualToString:@"find-windows"]) {
            return cmdFindWindows(parsed.opts, parsed.json);
        } else if ([cmd isEqualToString:@"find-elements"]) {
            return cmdFindElements(parsed.opts, parsed.json);
        } else if ([cmd isEqualToString:@"get-app"]) {
            return cmdGetApp(parsed.opts, parsed.json);
        } else if ([cmd isEqualToString:@"get-window"]) {
            return cmdGetWindow(parsed.opts, parsed.json);
        } else if ([cmd isEqualToString:@"get-element"]) {
            return cmdGetElement(parsed.opts, parsed.json);
        } else if ([cmd isEqualToString:@"perform-action"]) {
            return cmdPerformAction(parsed.opts, parsed.json);
        } else if ([cmd isEqualToString:@"bring-to-top"]) {
            return cmdBringToTop(parsed.opts, parsed.json);
        } else if ([cmd isEqualToString:@"send-keys"]) {
        return cmdSendKeys(parsed.opts, parsed.json);
    } else if ([cmd isEqualToString:@"press-key"]) {
        return cmdPressKey(parsed.opts, parsed.json);
    } else if ([cmd isEqualToString:@"mouse-move"]) {
        return cmdMouseMove(parsed.opts, parsed.json);
    } else if ([cmd isEqualToString:@"mouse-click"]) {
        return cmdMouseClick(parsed.opts, parsed.json);
    } else if ([cmd isEqualToString:@"mouse-drag"]) {
        return cmdMouseDrag(parsed.opts, parsed.json);
    } else if ([cmd isEqualToString:@"scroll"]) {
        return cmdScroll(parsed.opts, parsed.json);
    } else if ([cmd isEqualToString:@"get-mouse-position"]) {
        return cmdGetMousePosition(parsed.opts, parsed.json);
    } else if ([cmd isEqualToString:@"version"]) {
            return cmdVersion(parsed.opts, parsed.json);
        } else {
            [CLIOutput printError:@"Unknown command: %@", cmd];
            printUsage();
            return CLIExitGeneralError;
        }
    }
    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Command: list-apps — list running applications
// ──────────────────────────────────────────────
static int cmdListApps(NSDictionary *opts, BOOL json) {
    if (!ensureAXTrusted()) return CLIExitAXUnavailable;

    NSArray *apps = CLICommandGetApps();

    if (json) {
        [CLIOutput printJSON:apps];
    } else {
        for (NSDictionary *entry in apps) {
            [CLIOutput printText:@"%-30s pid=%-6d windows=%lu",
             [entry[@"name"] UTF8String],
             [entry[@"pid"] intValue],
             (unsigned long)[entry[@"windowCount"] unsignedIntegerValue]];
        }
    }

    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Command: list-windows — list windows of an app
// ──────────────────────────────────────────────
static int cmdListWindows(NSDictionary *opts, BOOL json) {
    if (!ensureAXTrusted()) return CLIExitAXUnavailable;

    BOOL found = NO;
    AXAppInfo *app = resolveApp(opts, &found);
    if (!app) return CLIExitAppNotFound;

    NSArray *windows = CLICommandGetWindows(app.pid);

    if (json) {
        [CLIOutput printJSON:windows];
    } else {
        [CLIOutput printText:@"Application: %@ (PID %d) — %lu window(s)",
         app.name, app.pid, (unsigned long)windows.count];
        for (NSDictionary *win in windows) {
            NSDictionary *frame = win[@"frame"];
            [CLIOutput printText:@"  %@  \"%@\"  {%.0f, %.0f, %.0f, %.0f}",
             win[@"id"], win[@"title"] ?: @"",
             [frame[@"x"] doubleValue], [frame[@"y"] doubleValue],
             [frame[@"width"] doubleValue], [frame[@"height"] doubleValue]];
        }
    }

    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Command: list-elements — flat UI element list for a window
// ──────────────────────────────────────────────
static int cmdListElements(NSDictionary *opts, BOOL json) {
    if (!ensureAXTrusted()) return CLIExitAXUnavailable;

    NSString *windowId = opts[@"window"];
    if (!windowId) {
        [CLIOutput printError:@"Missing required option: --window"];
        return CLIExitGeneralError;
    }
    if (!opts[@"pid"]) {
        [CLIOutput printError:@"Missing required option: --app or --pid"];
        return CLIExitGeneralError;
    }

    BOOL found = NO;
    AXAppInfo *app = resolveApp(opts, &found);
    if (!app) return CLIExitAppNotFound;

    NSArray *elements = CLICommandGetElements(app.pid, windowId);

    if (json) {
        [CLIOutput printJSON:elements];
    } else {
        [CLIOutput printText:@"Found %lu element(s) in %@:", (unsigned long)elements.count, windowId];
        for (NSDictionary *elem in elements) {
            [CLIOutput printText:@"  %@  %@  \"%@\"",
             elem[@"id"],
             elem[@"role"] ?: @"",
             elem[@"title"] ?: @""];
        }
    }

    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Command: get-window — deep detail for one window
// ──────────────────────────────────────────────
static int cmdGetWindow(NSDictionary *opts, BOOL json) {
    if (!ensureAXTrusted()) return CLIExitAXUnavailable;

    NSString *windowId = opts[@"window"];
    if (!windowId) {
        [CLIOutput printError:@"Missing required option: --window"];
        return CLIExitGeneralError;
    }
    if (!opts[@"pid"]) {
        [CLIOutput printError:@"Missing required option: --app or --pid"];
        return CLIExitGeneralError;
    }

    BOOL found = NO;
    AXAppInfo *app = resolveApp(opts, &found);
    if (!app) return CLIExitAppNotFound;

    BOOL includeScreenshot = [opts[@"screenshot"] boolValue];
    BOOL includeTree = [opts[@"tree"] boolValue];
    BOOL bringToTop = opts[@"bringToTop"] ? [opts[@"bringToTop"] boolValue] : includeScreenshot;

    NSMutableDictionary *response = [NSMutableDictionary dictionaryWithDictionary:
        CLICommandInspectWindow(app.pid, windowId,
                                 includeScreenshot, includeTree, bringToTop)];

    handleScreenshotOutput(response, opts);

    if (json || YES) {
        [CLIOutput printJSON:response];
    }

    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Command: list-element-tree — element tree with parent references
// ──────────────────────────────────────────────
static int cmdListElementTree(NSDictionary *opts, BOOL json) {
    if (!ensureAXTrusted()) return CLIExitAXUnavailable;

    NSString *windowId = opts[@"window"];
    if (!windowId) {
        [CLIOutput printError:@"Missing required option: --window"];
        return CLIExitGeneralError;
    }
    if (!opts[@"pid"]) {
        [CLIOutput printError:@"Missing required option: --app or --pid"];
        return CLIExitGeneralError;
    }

    BOOL found = NO;
    AXAppInfo *app = resolveApp(opts, &found);
    if (!app) return CLIExitAppNotFound;

    // For text mode we still need the AXElement to print indented tree
    // For JSON mode we use CLICommands
    if (json) {
        NSArray *tree = CLICommandGetTree(app.pid, windowId);
        [CLIOutput printJSON:tree];
    } else {
        NSUInteger winIdx = 0;
        AXElement *window = resolveWindow(app, windowId, &winIdx);
        if (!window) return CLIExitWindowNotFound;
        [CLIOutput printTree:window asJSON:NO depth:0];
    }

    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Helper: if --output was specified and the result has a screenshot,
// copy the temp screenshot to the user's desired path and update the result.
// ──────────────────────────────────────────────
static void handleScreenshotOutput(NSMutableDictionary *result, NSDictionary *opts) {
    NSString *outputPath = opts[@"output-screenshot"];
    if (!outputPath) return;
    NSDictionary *ss = result[@"screenshot"];
    if (!ss || !ss[@"path"]) return;
    NSString *srcPath = ss[@"path"];
    NSError *copyErr = nil;
    if ([[NSFileManager defaultManager] fileExistsAtPath:outputPath]) {
        [[NSFileManager defaultManager] removeItemAtPath:outputPath error:nil];
    }
    if ([[NSFileManager defaultManager] copyItemAtPath:srcPath toPath:outputPath error:&copyErr]) {
        result[@"screenshot"] = [NSMutableDictionary dictionaryWithDictionary:ss];
        ((NSMutableDictionary *)result[@"screenshot"])[@"path"] = outputPath;
    } else {
        [CLIOutput printError:@"Warning: could not copy screenshot to %@: %@", outputPath, copyErr.localizedDescription];
    }
}

// ──────────────────────────────────────────────
// Command: bring-to-top — activate and raise window
// ──────────────────────────────────────────────
static int cmdBringToTop(NSDictionary *opts, BOOL json) {
    if (!ensureAXTrusted()) return CLIExitAXUnavailable;

    NSString *windowId = opts[@"window"];
    if (!windowId) {
        [CLIOutput printError:@"Missing required option: --window"];
        return CLIExitGeneralError;
    }
    if (!opts[@"pid"]) {
        [CLIOutput printError:@"Missing required option: --app or --pid"];
        return CLIExitGeneralError;
    }

    BOOL found = NO;
    AXAppInfo *app = resolveApp(opts, &found);
    if (!app) return CLIExitAppNotFound;

    NSDictionary *result = CLICommandBringToTop(app.pid, windowId);

    if (json) {
        [CLIOutput printJSON:result];
    } else {
        [CLIOutput printText:@"Brought %@ window '%@' to front",
         result[@"app"] ?: app.name, result[@"window"] ?: windowId];
        for (NSString *action in result[@"actions"]) {
            [CLIOutput printText:@"  ✓ %@", action];
        }
    }

    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Command: find-apps — search apps by name/bundle ID
// ──────────────────────────────────────────────
static int cmdFindApps(NSDictionary *opts, BOOL json) {
    if (!ensureAXTrusted()) return CLIExitAXUnavailable;

    NSString *text = opts[@"text"];
    if (!text) {
        [CLIOutput printError:@"Missing required option: --text"];
        return CLIExitGeneralError;
    }

    NSArray *results = CLICommandFindApps(text);

    if (json) {
        [CLIOutput printJSON:results];
    } else {
        [CLIOutput printText:@"Found %lu app(s) matching '%@':", (unsigned long)results.count, text];
        for (NSDictionary *app in results) {
            [CLIOutput printText:@"  %-30s pid=%-6d windows=%lu",
             [app[@"name"] UTF8String],
             [app[@"pid"] intValue],
             (unsigned long)[app[@"windowCount"] unsignedIntegerValue]];
        }
    }

    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Command: find-windows — search windows by title
// ──────────────────────────────────────────────
static int cmdFindWindows(NSDictionary *opts, BOOL json) {
    if (!ensureAXTrusted()) return CLIExitAXUnavailable;

    NSString *text = opts[@"text"];
    if (!text) {
        [CLIOutput printError:@"Missing required option: --text"];
        return CLIExitGeneralError;
    }
    if (!opts[@"pid"]) {
        [CLIOutput printError:@"Missing required option: --app or --pid"];
        return CLIExitGeneralError;
    }

    BOOL found = NO;
    AXAppInfo *app = resolveApp(opts, &found);
    if (!app) return CLIExitAppNotFound;

    BOOL includeScreenshot = [opts[@"screenshot"] boolValue];
    BOOL bringToTop = opts[@"bringToTop"] ? [opts[@"bringToTop"] boolValue] : includeScreenshot;

    NSDictionary *result = CLICommandFindWindows(app.pid, text, includeScreenshot, bringToTop);

    if (json) {
        [CLIOutput printJSON:result];
    } else {
        NSArray *results = result[@"results"];
        [CLIOutput printText:@"Found %lu window(s) matching '%@':", (unsigned long)results.count, text];
        for (NSDictionary *win in results) {
            NSDictionary *frame = win[@"frame"];
            [CLIOutput printText:@"  %@  \"%@\"  {%.0f, %.0f, %.0f, %.0f}",
             win[@"id"], win[@"title"] ?: @"",
             [frame[@"x"] doubleValue], [frame[@"y"] doubleValue],
             [frame[@"width"] doubleValue], [frame[@"height"] doubleValue]];
        }
        if (result[@"screenshot"]) {
            [CLIOutput printText:@"Screenshot: %@", result[@"screenshot"][@"path"]];
        }
    }

    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Command: find-elements — search elements in window by text
// ──────────────────────────────────────────────
static int cmdFindElements(NSDictionary *opts, BOOL json) {
    if (!ensureAXTrusted()) return CLIExitAXUnavailable;

    NSString *windowId = opts[@"window"];
    if (!windowId) {
        [CLIOutput printError:@"Missing required option: --window"];
        return CLIExitGeneralError;
    }
    if (!opts[@"pid"]) {
        [CLIOutput printError:@"Missing required option: --app or --pid"];
        return CLIExitGeneralError;
    }

    NSString *text = opts[@"text"];
    if (!text) {
        [CLIOutput printError:@"Missing required option: --text"];
        return CLIExitGeneralError;
    }

    BOOL found = NO;
    AXAppInfo *app = resolveApp(opts, &found);
    if (!app) return CLIExitAppNotFound;

    NSArray *results = CLICommandFindElements(app.pid, windowId, text);

    if (json) {
        [CLIOutput printJSON:results];
    } else {
        [CLIOutput printText:@"Found %lu result(s) for '%@':", (unsigned long)results.count, text];
        for (NSDictionary *elem in results) {
            NSDictionary *frame = elem[@"frame"];
            [CLIOutput printText:@"  %@  %@  \"%@\"  {%@}",
             elem[@"id"], elem[@"role"] ?: @"", elem[@"title"] ?: @"",
             [CLIOutput pointToDict:CGPointMake([frame[@"x"] doubleValue], [frame[@"y"] doubleValue])]];
        }
    }

    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Command: get-app — deep detail for one app
// ──────────────────────────────────────────────
static int cmdGetApp(NSDictionary *opts, BOOL json) {
    if (!ensureAXTrusted()) return CLIExitAXUnavailable;

    if (!opts[@"pid"]) {
        [CLIOutput printError:@"Missing required option: --app or --pid"];
        return CLIExitGeneralError;
    }

    BOOL found = NO;
    AXAppInfo *app = resolveApp(opts, &found);
    if (!app) return CLIExitAppNotFound;

    BOOL includeScreenshot = [opts[@"screenshot"] boolValue];
    BOOL bringToTop = opts[@"bringToTop"] ? [opts[@"bringToTop"] boolValue] : includeScreenshot;

    NSMutableDictionary *result = [NSMutableDictionary dictionaryWithDictionary:
        CLICommandGetApp(app.pid, includeScreenshot, bringToTop)];

    handleScreenshotOutput(result, opts);

    if (json) {
        [CLIOutput printJSON:result];
    } else {
        [CLIOutput printText:@"App: %@ (PID %d, bundle %@)", result[@"name"], [result[@"pid"] intValue], result[@"bundleId"]];
        [CLIOutput printText:@"  Frontmost: %@, Windows: %@", result[@"frontmost"], result[@"windowCount"]];
        NSArray *windows = result[@"windows"];
        for (NSDictionary *win in windows) {
            NSDictionary *frame = win[@"frame"];
            [CLIOutput printText:@"  %@  \"%@\"  {%.0f, %.0f, %.0f, %.0f}",
             win[@"id"], win[@"title"] ?: @"",
             [frame[@"x"] doubleValue], [frame[@"y"] doubleValue],
             [frame[@"width"] doubleValue], [frame[@"height"] doubleValue]];
        }
        if (result[@"screenshot"]) {
            [CLIOutput printText:@"Screenshot: %@", result[@"screenshot"][@"path"]];
        }
    }

    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Command: get-element — get detailed info for a specific element
// ──────────────────────────────────────────────
static int cmdGetElement(NSDictionary *opts, BOOL json) {
    if (!ensureAXTrusted()) return CLIExitAXUnavailable;

    NSString *elementId = opts[@"id"];
    if (!elementId) {
        [CLIOutput printError:@"Missing required option: --id"];
        return CLIExitGeneralError;
    }
    if (!opts[@"pid"]) {
        [CLIOutput printError:@"Missing required option: --app or --pid"];
        return CLIExitGeneralError;
    }
    NSString *windowId = opts[@"window"];
    if (!windowId) {
        [CLIOutput printError:@"Missing required option: --window"];
        return CLIExitGeneralError;
    }

    BOOL found = NO;
    AXAppInfo *app = resolveApp(opts, &found);
    if (!app) return CLIExitAppNotFound;

    NSError *err = nil;
    BOOL includeScreenshot = [opts[@"screenshot"] boolValue];
    BOOL bringToTop = opts[@"bringToTop"] ? [opts[@"bringToTop"] boolValue] : includeScreenshot;
    NSMutableDictionary *dict = [NSMutableDictionary dictionaryWithDictionary:
        CLICommandGetElement(app.pid, windowId, elementId,
                              includeScreenshot, bringToTop, &err)];

    if (!dict) {
        [CLIOutput printError:@"%@", err.localizedDescription ?: [NSString stringWithFormat:@"Element %@ not found", elementId]];
        return CLIExitGeneralError;
    }

    handleScreenshotOutput(dict, opts);

    if (json) {
        [CLIOutput printJSON:dict];
    } else {
        [CLIOutput printText:@"Element: %@", elementId];
        [CLIOutput printText:@"  Role:       %@", dict[@"role"] ?: @"(unknown)"];
        if ([dict[@"subrole"] length] > 0)
            [CLIOutput printText:@"  Subrole:    %@", dict[@"subrole"]];
        if ([dict[@"title"] length] > 0)
            [CLIOutput printText:@"  Title:      %@", dict[@"title"]];
        if ([dict[@"description"] length] > 0)
            [CLIOutput printText:@"  Desc:       %@", dict[@"description"]];
        if (dict[@"value"])
            [CLIOutput printText:@"  Value:      %@", dict[@"value"]];
        [CLIOutput printText:@"  Enabled:    %@", [dict[@"enabled"] boolValue] ? @"YES" : @"NO"];
        [CLIOutput printText:@"  Focused:    %@", [dict[@"focused"] boolValue] ? @"YES" : @"NO"];
        NSDictionary *frame = dict[@"frame"];
        if (frame) {
            [CLIOutput printText:@"  Position:   {%.0f, %.0f}", [frame[@"x"] doubleValue], [frame[@"y"] doubleValue]];
            [CLIOutput printText:@"  Size:       {%.0f, %.0f}", [frame[@"width"] doubleValue], [frame[@"height"] doubleValue]];
        }
        [CLIOutput printText:@"  Children:   %lu", (unsigned long)[dict[@"childCount"] unsignedIntegerValue]];
        NSArray *actions = dict[@"actions"];
        if (actions.count > 0) {
            [CLIOutput printText:@"  Actions:    %@", [actions componentsJoinedByString:@", "]];
        }
        if (dict[@"screenshot"]) {
            [CLIOutput printText:@"  Screenshot: %@", dict[@"screenshot"][@"path"]];
        }
    }

    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Command: perform-action — execute AX action on an element
// ──────────────────────────────────────────────
static int cmdPerformAction(NSDictionary *opts, BOOL json) {
    if (!ensureAXTrusted()) return CLIExitAXUnavailable;

    NSString *elementId = opts[@"id"];
    NSString *action = opts[@"action"];
    NSString *windowId = opts[@"window"];

    if (!elementId || !action || !windowId) {
        [CLIOutput printError:@"Missing required options: --id, --action, --window"];
        return CLIExitGeneralError;
    }
    if (!opts[@"pid"]) {
        [CLIOutput printError:@"Missing required option: --app or --pid"];
        return CLIExitGeneralError;
    }

    BOOL found = NO;
    AXAppInfo *app = resolveApp(opts, &found);
    if (!app) return CLIExitAppNotFound;

    NSDictionary *result = CLICommandPerformAction(app.pid, windowId, elementId, action);

    if (json) {
        [CLIOutput printJSON:result];
    } else {
        if ([result[@"success"] boolValue]) {
            [CLIOutput printText:@"✓ Action '%@' performed on %@", result[@"action"], result[@"elementId"]];
        } else {
            [CLIOutput printError:@"✗ Action '%@' failed on %@: %@", result[@"action"], result[@"elementId"], result[@"error"] ?: @"unknown error"];
        }
    }

    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Command: send-keys — type text into active app
// ──────────────────────────────────────────────
static int cmdSendKeys(NSDictionary *opts, BOOL json) {
    NSString *text = opts[@"text"];
    if (!text) {
        [CLIOutput printError:@"Missing required option: --text"];
        return CLIExitGeneralError;
    }
    pid_t pid = [opts[@"pid"] intValue];
    NSDictionary *result = CLICommandSendKeys(text, pid);
    if (json) {
        [CLIOutput printJSON:result];
    } else {
        [CLIOutput printText:@"Typed %@ characters (%ld events, %ld errors)",
         result[@"characters"], [result[@"events"] longValue], [result[@"errors"] longValue]];
    }
    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Command: press-key — send a key code with modifiers
// ──────────────────────────────────────────────
static int cmdPressKey(NSDictionary *opts, BOOL json) {
    NSNumber *keyCodeNum = opts[@"key-code"];
    if (!keyCodeNum) {
        [CLIOutput printError:@"Missing required option: --key-code"];
        return CLIExitGeneralError;
    }
    unsigned short keyCode = (unsigned short)[keyCodeNum intValue];
    uint64_t flags = 0;
    NSString *modStr = opts[@"modifiers"];
    if (modStr) {
        NSArray *parts = [modStr componentsSeparatedByString:@"+"];
        for (NSString *part in parts) {
            NSString *p = [part lowercaseString];
            if ([p isEqualToString:@"cmd"] || [p isEqualToString:@"command"]) flags |= kCGEventFlagMaskCommand;
            else if ([p isEqualToString:@"shift"]) flags |= kCGEventFlagMaskShift;
            else if ([p isEqualToString:@"alt"] || [p isEqualToString:@"option"]) flags |= kCGEventFlagMaskAlternate;
            else if ([p isEqualToString:@"ctrl"] || [p isEqualToString:@"control"]) flags |= kCGEventFlagMaskControl;
            else if ([p isEqualToString:@"fn"] || [p isEqualToString:@"function"]) flags |= kCGEventFlagMaskSecondaryFn;
        }
    }
    pid_t pid = [opts[@"pid"] intValue];
    CLICommandSendKeyEvent(keyCode, flags, pid, YES);
    usleep(50000);
    CLICommandSendKeyEvent(keyCode, flags, pid, NO);
    NSDictionary *result = @{@"success": @YES, @"keyCode": @(keyCode), @"modifiers": modStr ?: @""};
    if (json) {
        [CLIOutput printJSON:result];
    } else {
        [CLIOutput printText:@"Pressed key code %d with modifiers '%@'", keyCode, modStr ?: @"none"];
    }
    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Command: mouse-move — move cursor to coordinates
// ──────────────────────────────────────────────
static int cmdMouseMove(NSDictionary *opts, BOOL json) {
    NSNumber *x = opts[@"x"];
    NSNumber *y = opts[@"y"];
    if (!x || !y) {
        [CLIOutput printError:@"Missing required options: --x, --y"];
        return CLIExitGeneralError;
    }
    NSDictionary *result = CLICommandMouseMove([x doubleValue], [y doubleValue]);
    if (json) [CLIOutput printJSON:result];
    else [CLIOutput printText:@"Moved mouse to (%.0f, %.0f)", [x doubleValue], [y doubleValue]];
    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Command: mouse-click — click at coordinates
// ──────────────────────────────────────────────
static int cmdMouseClick(NSDictionary *opts, BOOL json) {
    CGFloat x = opts[@"x"] ? [opts[@"x"] doubleValue] : -1;
    CGFloat y = opts[@"y"] ? [opts[@"y"] doubleValue] : -1;
    NSString *button = opts[@"button"] ?: @"left";
    NSInteger clickCount = opts[@"click-count"] ? [opts[@"click-count"] integerValue] : 1;
    NSDictionary *result = CLICommandMouseClick(x, y, button, clickCount);
    if (json) [CLIOutput printJSON:result];
    else [CLIOutput printText:@"Clicked %@ button at (%.0f, %.0f) x %ld",
          button, [result[@"x"] doubleValue], [result[@"y"] doubleValue], (long)clickCount];
    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Command: mouse-drag — drag from one point to another
// ──────────────────────────────────────────────
static int cmdMouseDrag(NSDictionary *opts, BOOL json) {
    CGFloat fromX = [opts[@"from-x"] doubleValue];
    CGFloat fromY = [opts[@"from-y"] doubleValue];
    CGFloat toX = [opts[@"to-x"] doubleValue];
    CGFloat toY = [opts[@"to-y"] doubleValue];
    if (!opts[@"from-x"] || !opts[@"from-y"] || !opts[@"to-x"] || !opts[@"to-y"]) {
        [CLIOutput printError:@"Missing required options: --from-x, --from-y, --to-x, --to-y"];
        return CLIExitGeneralError;
    }
    NSString *button = opts[@"button"] ?: @"left";
    NSDictionary *result = CLICommandMouseDrag(fromX, fromY, toX, toY, button);
    if (json) [CLIOutput printJSON:result];
    else [CLIOutput printText:@"Dragged from (%.0f, %.0f) to (%.0f, %.0f)", fromX, fromY, toX, toY];
    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Command: scroll — send scroll wheel event
// ──────────────────────────────────────────────
static int cmdScroll(NSDictionary *opts, BOOL json) {
    CGFloat deltaX = [opts[@"delta-x"] doubleValue];
    CGFloat deltaY = [opts[@"delta-y"] doubleValue];
    if (!opts[@"delta-x"] && !opts[@"delta-y"]) {
        [CLIOutput printError:@"Missing required options: --delta-x or --delta-y"];
        return CLIExitGeneralError;
    }
    CGFloat x = opts[@"x"] ? [opts[@"x"] doubleValue] : 0;
    CGFloat y = opts[@"y"] ? [opts[@"y"] doubleValue] : 0;
    NSDictionary *result = CLICommandScroll(deltaX, deltaY, x, y);
    if (json) [CLIOutput printJSON:result];
    else [CLIOutput printText:@"Scrolled (dx=%.0f, dy=%.0f) at (%.0f, %.0f)", deltaX, deltaY, x, y];
    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Command: get-mouse-position — get current cursor position
// ──────────────────────────────────────────────
static int cmdGetMousePosition(NSDictionary *opts, BOOL json) {
    NSDictionary *result = CLICommandGetMousePosition();
    if (json) [CLIOutput printJSON:result];
    else [CLIOutput printText:@"Mouse position: (%.0f, %.0f)", [result[@"x"] doubleValue], [result[@"y"] doubleValue]];
    return CLIExitOK;
}

// ──────────────────────────────────────────────
// Command: version — print version info
// ──────────────────────────────────────────────
static int cmdVersion(NSDictionary *opts, BOOL json) {
    NSDictionary *ver = CLICommandGetVersion();
    if (json) {
        [CLIOutput printJSON:ver];
    } else {
        [CLIOutput printText:@"macOS UI Inspector v%@ (build %@)", ver[@"version"], ver[@"build"]];
    }
    return CLIExitOK;
}
