// MCPToolHandler.h — Registers all MCP tools and wires them to CLICommands

#import <Foundation/Foundation.h>

@class MCPServer;

NS_ASSUME_NONNULL_BEGIN

@interface MCPToolHandler : NSObject

/// Register all MCP tools on the given server instance.
+ (void)registerAllToolsOnServer:(MCPServer *)server;

@end

NS_ASSUME_NONNULL_END
