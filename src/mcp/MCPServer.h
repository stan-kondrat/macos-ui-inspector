// MCPServer.h — Model Context Protocol (MCP) server handler
// Implements JSON-RPC 2.0 protocol for MCP: initialize, tools/list, tools/call.

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Block type for a tool handler.
/// Takes a dictionary of parameters, returns a result dictionary
/// (which will be wrapped in { content: [{ type: "text", text: ... }] }).
typedef NSDictionary * _Nonnull (^MCPToolHandlerBlock)(NSDictionary *params);

@interface MCPServer : NSObject

/// Designated initializer.
- (instancetype)init;

/// Register a tool that can be called via tools/call.
/// - name: Tool name (e.g., @"list_apps")
/// - description: Human-readable description
/// - inputSchema: JSON Schema dictionary describing parameters
/// - handler: Block that executes the tool and returns a result dict
- (void)registerToolWithName:(NSString *)name
                 description:(NSString *)description
                 inputSchema:(NSDictionary *)inputSchema
                     handler:(MCPToolHandlerBlock)handler;

/// Process a JSON-RPC 2.0 request string and return a JSON-RPC response string.
/// This is the main entry point called by the HTTP server.
- (NSString *)handleRequest:(NSString *)requestBody;

@end

NS_ASSUME_NONNULL_END
