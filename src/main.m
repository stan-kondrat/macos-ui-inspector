// main.m — Unified entry point for macOS UI Inspector
//
// Launched with no arguments → GUI mode (AppKit application)
// Launched with arguments → CLI mode (headless, Foundation-only)
//
// This file is the primary entry point compiled into the app bundle binary.

#import <Foundation/Foundation.h>
#import <Cocoa/Cocoa.h>
#import "gui/AppDelegate.h"

// CLI mode — forward declarations from src/cli/main.m and src/mcp/MCPMain.h
int CLIMain(int argc, const char *argv[]);
int MCPMain(int argc, const char *argv[]);

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSArray<NSString *> *args = [[NSProcessInfo processInfo] arguments];

        // If arguments beyond the binary path exist → CLI or MCP mode
        if (args.count > 1) {
            // Check for --mcp flag → MCP server mode
            for (NSString *arg in args) {
                if ([arg isEqualToString:@"--mcp"]) {
                    return MCPMain(argc, argv);
                }
            }
            // Otherwise → standard CLI mode
            return CLIMain(argc, argv);
        }

        // Otherwise → GUI mode
        NSApplication *app = [NSApplication sharedApplication];
        AXInspectorAppDelegate *delegate = [[AXInspectorAppDelegate alloc] init];
        [app setDelegate:delegate];
        [app run];
    }
    return 0;
}
