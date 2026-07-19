// MCPMain.m — MCP server entry point implementation
//
// Launched with --mcp to start an HTTP-based MCP (Model Context Protocol) server.
// Exposes all CLI commands as MCP tools via JSON-RPC 2.0 over HTTP POST /mcp.
//
// Usage:
//   open build/macOS-UI-Inspector.app --args --mcp
//   open build/macOS-UI-Inspector.app --args --mcp --host 127.0.0.1 --port 9020

#import "MCPMain.h"
#import "MCPHTTPServer.h"
#import "MCPServer.h"
#import "MCPToolHandler.h"
#import "../cli/CLIOutput.h"
#import <signal.h>

// Async-signal-safe flag — signal handler only writes here
static volatile sig_atomic_t gRunning = 1;

static void signalHandler(int signo) {
    (void)signo; // unused
    gRunning = 0;
}

int MCPMain(int argc, const char *argv[]) {
    @autoreleasepool {
        // Reduce buffering on stdout/stderr for MCP
        setbuf(stdout, NULL);
        setbuf(stderr, NULL);

        // Set up signal handling (async-signal-safe: only sets a flag)
        signal(SIGINT, signalHandler);
        signal(SIGTERM, signalHandler);

        // Default host/port
        NSString *host = @"127.0.0.1";
        uint16_t port = 9020;

        // Parse --mcp specific arguments
        NSArray<NSString *> *args = [[NSProcessInfo processInfo] arguments];
        for (NSUInteger i = 1; i < args.count; i++) {
            NSString *arg = args[i];

            if ([arg isEqualToString:@"--mcp"]) {
                continue;
            }

            if ([arg isEqualToString:@"--host"]) {
                if (i + 1 < args.count) {
                    host = args[++i];
                }
            } else if ([arg isEqualToString:@"--port"]) {
                if (i + 1 < args.count) {
                    NSString *portStr = args[++i];
                    port = (uint16_t)[portStr intValue];
                }
            }
        }

        // Initialize MCP protocol server
        MCPServer *mcpServer = [[MCPServer alloc] init];
        [MCPToolHandler registerAllToolsOnServer:mcpServer];

        // Initialize HTTP server
        MCPHTTPServer *httpServer = [[MCPHTTPServer alloc] init];
        httpServer.host = host;
        httpServer.port = port;

        // Wire up MCP handler to HTTP requests
        __weak MCPServer *weakMCPServer = mcpServer;
        httpServer.requestHandler = ^NSString *(NSString *method, NSString *path, NSString *body) {
            return [weakMCPServer handleRequest:body];
        };

        // Start the server
        NSError *error = nil;
        if (![httpServer startWithError:&error]) {
            [CLIOutput printError:@"Failed to start MCP server on %@:%d: %@",
             host, port, error.localizedDescription];
            return 1;
        }

        [CLIOutput printText:@"MCP server running on http://%@:%d", host, port];
        [CLIOutput printText:@"  POST /mcp  — JSON-RPC 2.0 MCP protocol"];
        [CLIOutput printText:@"  GET  /health — Liveness check"];
        [CLIOutput printText:@"Press Ctrl+C to stop."];

        // Keep the main thread alive until signaled
        NSRunLoop *runLoop = [NSRunLoop currentRunLoop];
        while (gRunning) {
            @autoreleasepool {
                [runLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.0]];
            }
        }

        [httpServer stop];
        [CLIOutput printText:@"MCP server stopped."];
    }
    return 0;
}
