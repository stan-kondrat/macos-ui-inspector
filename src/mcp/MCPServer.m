// MCPServer.m — MCP JSON-RPC 2.0 protocol implementation

#import "MCPServer.h"

// ──────────────────────────────────────────────
// MCP Tool descriptor
// ──────────────────────────────────────────────
@interface MCPToolDescriptor : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *toolDescription;
@property (nonatomic, copy) NSDictionary *inputSchema;
@property (nonatomic, copy) MCPToolHandlerBlock handler;
@end

@implementation MCPToolDescriptor
@end

// ──────────────────────────────────────────────
// MCPServer
// ──────────────────────────────────────────────
@interface MCPServer ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, MCPToolDescriptor *> *tools;
@property (nonatomic, strong) NSLock *toolsLock;
@property (nonatomic, assign) BOOL initialized;
@end

static NSString *const kMCPVersion = @"2024-11-05";
static NSString *const kServerName = @"macOS-UI-Inspector";

@implementation MCPServer

- (instancetype)init {
    self = [super init];
    if (self) {
        _tools = [NSMutableDictionary dictionary];
        _toolsLock = [[NSLock alloc] init];
        _initialized = NO;
    }
    return self;
}

// ──────────────────────────────────────────────
// Tool Registration (main thread only)
// ──────────────────────────────────────────────

- (void)registerToolWithName:(NSString *)name
                 description:(NSString *)description
                 inputSchema:(NSDictionary *)inputSchema
                     handler:(MCPToolHandlerBlock)handler {
    MCPToolDescriptor *desc = [[MCPToolDescriptor alloc] init];
    desc.name = name;
    desc.toolDescription = description;
    desc.inputSchema = inputSchema ?: @{@"type": @"object", @"properties": @{}};
    desc.handler = handler;
    [self.toolsLock lock];
    self.tools[name] = desc;
    [self.toolsLock unlock];
}

// ──────────────────────────────────────────────
// JSON-RPC Request Handling
// ──────────────────────────────────────────────

- (NSString *)handleRequest:(NSString *)requestBody {
    if (!requestBody || requestBody.length == 0) {
        return [self errorResponse:nil code:-32700 message:@"Parse error: empty request"];
    }

    // Parse JSON-RPC request
    NSError *parseError = nil;
    id requestObj = [NSJSONSerialization JSONObjectWithData:[requestBody dataUsingEncoding:NSUTF8StringEncoding]
                                                     options:0
                                                       error:&parseError];
    if (!requestObj || ![requestObj isKindOfClass:[NSDictionary class]]) {
        return [self errorResponse:nil code:-32700 message:@"Parse error: invalid JSON"];
    }

    NSDictionary *request = (NSDictionary *)requestObj;

    // Validate jsonrpc field
    NSString *jsonrpc = request[@"jsonrpc"];
    if (![jsonrpc isEqualToString:@"2.0"]) {
        return [self errorResponse:nil code:-32600 message:@"Invalid Request: jsonrpc must be '2.0'"];
    }

    NSString *method = request[@"method"];
    if (!method || ![method isKindOfClass:[NSString class]]) {
        return [self errorResponse:request[@"id"] code:-32600 message:@"Invalid Request: missing method"];
    }

    NSDictionary *params = request[@"params"];
    if (params && ![params isKindOfClass:[NSDictionary class]]) {
        params = @{};
    } else if (!params) {
        params = @{};
    }

    id requestId = request[@"id"];

    // ── Handle methods ──

    if ([method isEqualToString:@"initialize"]) {
        return [self handleInitialize:params requestId:requestId];
    }

    if ([method isEqualToString:@"notifications/initialized"]) {
        self.initialized = YES;
        // Notifications don't get a response — return empty string to prevent nil crash
        return @"";
    }

    if ([method isEqualToString:@"tools/list"]) {
        return [self handleToolsList:params requestId:requestId];
    }

    if ([method isEqualToString:@"tools/call"]) {
        return [self handleToolsCall:params requestId:requestId];
    }

    // Unknown method
    return [self errorResponse:requestId code:-32601 message:[NSString stringWithFormat:@"Method not found: %@", method]];
}

// ──────────────────────────────────────────────
// Method Handlers
// ──────────────────────────────────────────────

- (NSString *)handleInitialize:(NSDictionary *)params requestId:(id)requestId {
    NSDictionary *result = @{
        @"protocolVersion": kMCPVersion,
        @"capabilities": @{
            @"tools": @{},
        },
        @"serverInfo": @{
            @"name": kServerName,
            @"version": @"1.0.0",
        }
    };

    self.initialized = YES;
    return [self successResponse:requestId result:result];
}

- (NSString *)handleToolsList:(NSDictionary *)params requestId:(id)requestId {
    [self.toolsLock lock];
    NSArray *sortedNames = [self.tools.allKeys sortedArrayUsingSelector:@selector(compare:)];
    NSMutableArray *toolsArray = [NSMutableArray arrayWithCapacity:sortedNames.count];

    for (NSString *name in sortedNames) {
        MCPToolDescriptor *desc = self.tools[name];
        NSMutableDictionary *toolDict = [NSMutableDictionary dictionary];
        toolDict[@"name"] = desc.name;
        toolDict[@"description"] = desc.toolDescription;
        toolDict[@"inputSchema"] = desc.inputSchema;
        [toolsArray addObject:toolDict];
    }
    [self.toolsLock unlock];

    return [self successResponse:requestId result:@{@"tools": toolsArray}];
}

- (NSString *)handleToolsCall:(NSDictionary *)params requestId:(id)requestId {
    NSString *toolName = params[@"name"];
    if (!toolName) {
        return [self errorResponse:requestId code:-32602 message:@"Missing parameter: name"];
    }

    [self.toolsLock lock];
    MCPToolDescriptor *desc = self.tools[toolName];
    [self.toolsLock unlock];

    if (!desc) {
        return [self errorResponse:requestId code:-32602 message:[NSString stringWithFormat:@"Unknown tool: %@", toolName]];
    }

    if (!desc.handler) {
        return [self errorResponse:requestId code:-32603 message:[NSString stringWithFormat:@"Tool '%@' has no handler", toolName]];
    }

    NSDictionary *arguments = params[@"arguments"];
    if (!arguments) {
        arguments = @{};
    }

    @try {
        NSDictionary *resultDict = desc.handler(arguments);

        if (!resultDict) {
            return [self errorResponse:requestId code:-32603 message:@"Tool returned nil result"];
        }

        if (![NSJSONSerialization isValidJSONObject:resultDict]) {
            return [self errorResponse:requestId code:-32603 message:@"Tool result is not valid JSON"];
        }

        NSError *jsonError = nil;
        NSData *jsonData = [NSJSONSerialization dataWithJSONObject:resultDict
                                                           options:0
                                                             error:&jsonError];
        NSString *resultText;
        if (jsonData) {
            resultText = [[NSString alloc] initWithData:jsonData encoding:NSUTF8StringEncoding];
        } else {
            resultText = [NSString stringWithFormat:@"{\"error\":\"serialization failed: %@\"}", jsonError.localizedDescription];
        }

        NSDictionary *mcpResult = @{
            @"content": @[
                @{
                    @"type": @"text",
                    @"text": resultText ?: @"null"
                }
            ]
        };

        return [self successResponse:requestId result:mcpResult];
    } @catch (NSException *exception) {
        return [self errorResponse:requestId code:-32603 message:[NSString stringWithFormat:@"Tool execution error: %@", exception.reason]];
    }
}

// ──────────────────────────────────────────────
// JSON-RPC Response Builders
// ──────────────────────────────────────────────

- (NSString *)successResponse:(id)requestId result:(NSDictionary *)result {
    NSMutableDictionary *response = [NSMutableDictionary dictionary];
    response[@"jsonrpc"] = @"2.0";
    response[@"id"] = requestId ?: [NSNull null];
    response[@"result"] = result;

    return [self serializeJSON:response];
}

- (NSString *)errorResponse:(id)requestId code:(int)code message:(NSString *)message {
    NSDictionary *error = @{
        @"code": @(code),
        @"message": message ?: @"Unknown error",
    };

    NSMutableDictionary *response = [NSMutableDictionary dictionary];
    response[@"jsonrpc"] = @"2.0";
    response[@"id"] = requestId ?: [NSNull null];
    response[@"error"] = error;

    return [self serializeJSON:response];
}

- (NSString *)serializeJSON:(id)obj {
    NSError *error = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:obj
                                                   options:0
                                                     error:&error];
    if (!data) {
        NSDictionary *fallback = @{
            @"jsonrpc": @"2.0",
            @"id": [NSNull null],
            @"error": @{
                @"code": @(-32603),
                @"message": [NSString stringWithFormat:@"JSON serialization error: %@", error.localizedDescription]
            }
        };
        data = [NSJSONSerialization dataWithJSONObject:fallback options:0 error:nil];
    }
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

@end
