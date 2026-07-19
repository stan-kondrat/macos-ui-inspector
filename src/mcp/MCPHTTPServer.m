// MCPHTTPServer.m — Implementation using BSD sockets + dispatch_source_t

#import "MCPHTTPServer.h"
#import <netinet/in.h>
#import <sys/socket.h>
#import <arpa/inet.h>
#import <dispatch/dispatch.h>

@interface MCPHTTPServer ()
{
    int _listenFD;
    dispatch_source_t _listenSource;
    dispatch_queue_t _queue;
}
@property (nonatomic, readwrite, getter=isRunning) BOOL running;
@end

// Helper: case-insensitive header lookup
static NSString *headerValue(NSDictionary *headers, NSString *key) {
    NSString *value = headers[key];
    if (value) return value;
    for (NSString *k in headers) {
        if ([k.lowercaseString isEqualToString:key.lowercaseString]) {
            return headers[k];
        }
    }
    return nil;
}

@implementation MCPHTTPServer

- (instancetype)init {
    self = [super init];
    if (self) {
        _host = @"127.0.0.1";
        _port = 9020;
        _listenFD = -1;
        _queue = dispatch_queue_create("com.macos-ui-inspector.mcp-http", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (void)dealloc {
    [self stop];
}

// ──────────────────────────────────────────────
// Start / Stop
// ──────────────────────────────────────────────

- (BOOL)startWithError:(NSError **)outError {
    if (self.running) {
        if (outError) {
            *outError = [NSError errorWithDomain:@"MCPHTTPServer" code:1
                                        userInfo:@{NSLocalizedDescriptionKey: @"Server already running"}];
        }
        return NO;
    }

    // Create socket
    _listenFD = socket(AF_INET, SOCK_STREAM, 0);
    if (_listenFD < 0) {
        if (outError) {
            *outError = [NSError errorWithDomain:@"MCPHTTPServer" code:2
                                        userInfo:@{NSLocalizedDescriptionKey:
                                                       [NSString stringWithUTF8String:strerror(errno)]}];
        }
        return NO;
    }

    // Allow reuse of address
    int reuse = 1;
    setsockopt(_listenFD, SOL_SOCKET, SO_REUSEADDR, &reuse, sizeof(reuse));

    // Bind
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_len = sizeof(addr);
    addr.sin_family = AF_INET;
    addr.sin_port = htons(self.port);
    addr.sin_addr.s_addr = inet_addr(self.host.UTF8String);

    if (bind(_listenFD, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        if (outError) {
            *outError = [NSError errorWithDomain:@"MCPHTTPServer" code:3
                                        userInfo:@{NSLocalizedDescriptionKey:
                                                       [NSString stringWithFormat:@"Failed to bind %@:%d: %s",
                                                         self.host, self.port, strerror(errno)]}];
        }
        close(_listenFD);
        _listenFD = -1;
        return NO;
    }

    // Listen
    if (listen(_listenFD, 5) < 0) {
        if (outError) {
            *outError = [NSError errorWithDomain:@"MCPHTTPServer" code:4
                                        userInfo:@{NSLocalizedDescriptionKey:
                                                       [NSString stringWithUTF8String:strerror(errno)]}];
        }
        close(_listenFD);
        _listenFD = -1;
        return NO;
    }

    // Create dispatch source for incoming connections
    _listenSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, _listenFD, 0, _queue);
    if (!_listenSource) {
        if (outError) {
            *outError = [NSError errorWithDomain:@"MCPHTTPServer" code:5
                                        userInfo:@{NSLocalizedDescriptionKey: @"Failed to create dispatch source"}];
        }
        close(_listenFD);
        _listenFD = -1;
        return NO;
    }

    int cancelFD = _listenFD;
    __weak typeof(self) weakSelf = self;
    dispatch_source_set_event_handler(_listenSource, ^{
        [weakSelf acceptConnection];
    });

    dispatch_source_set_cancel_handler(_listenSource, ^{
        if (cancelFD >= 0) {
            close(cancelFD);
        }
    });

    dispatch_resume(_listenSource);
    self.running = YES;

    return YES;
}

- (void)stop {
    if (_listenSource) {
        dispatch_source_cancel(_listenSource);
        _listenSource = nil;
        _listenFD = -1; // cancel handler will close the FD
    } else if (_listenFD >= 0) {
        close(_listenFD);
        _listenFD = -1;
    }
    self.running = NO;
}

// ──────────────────────────────────────────────
// Connection Handling
// ──────────────────────────────────────────────

- (void)acceptConnection {
    struct sockaddr_in clientAddr;
    socklen_t addrLen = sizeof(clientAddr);
    int clientFD = accept(_listenFD, (struct sockaddr *)&clientAddr, &addrLen);
    if (clientFD < 0) return;

    // Handle each connection on a background queue with an autorelease pool
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            BOOL closeFD = [self handleClient:clientFD];
            if (closeFD) {
                close(clientFD);
            }
        }
    });
}

- (BOOL)handleClient:(int)clientFD {
    // Read request
    NSMutableData *requestData = [NSMutableData data];
    char buffer[4096];
    ssize_t bytesRead;
    BOOL headerDone = NO;
    NSUInteger contentLength = 0;
    NSMutableDictionary *headers = [NSMutableDictionary dictionary];

    // First pass: read headers
    while (!headerDone && (bytesRead = read(clientFD, buffer, sizeof(buffer))) > 0) {
        [requestData appendBytes:buffer length:bytesRead];

        // Check if we have the full headers (double CRLF)
        NSString *requestStr = [[NSString alloc] initWithData:requestData encoding:NSUTF8StringEncoding];
        if (!requestStr) continue;

        NSRange headerEnd = [requestStr rangeOfString:@"\r\n\r\n"];
        if (headerEnd.location != NSNotFound) {
            headerDone = YES;

            // Parse headers
            NSString *headerSection = [requestStr substringToIndex:headerEnd.location];
            NSArray *lines = [headerSection componentsSeparatedByString:@"\r\n"];

            for (NSUInteger i = 1; i < lines.count; i++) {
                NSString *line = lines[i];
                NSRange colon = [line rangeOfString:@": "];
                if (colon.location != NSNotFound) {
                    NSString *key = [line substringToIndex:colon.location];
                    NSString *value = [line substringFromIndex:colon.location + 2];
                    headers[key] = value;
                }
            }

            // Get content length
            NSString *clStr = headerValue(headers, @"Content-Length");
            if (clStr) {
                contentLength = (NSUInteger)[clStr integerValue];
            }

            // Handle Transfer-Encoding: chunked
            NSString *transferEncoding = headerValue(headers, @"Transfer-Encoding");
            BOOL isChunked = (transferEncoding &&
                [transferEncoding.lowercaseString isEqualToString:@"chunked"]);

            if (isChunked) {
                // Read remaining chunked data
                NSMutableData *chunkedBody = [NSMutableData data];
                while (1) {
                    // Read chunk size line (hex)
                    NSMutableData *sizeLine = [NSMutableData data];
                    char c;
                    while (read(clientFD, &c, 1) == 1 && c != '\n') {
                        if (c != '\r') [sizeLine appendBytes:&c length:1];
                    }
                    if (sizeLine.length == 0) break;
                    NSString *sizeStr = [[NSString alloc] initWithData:sizeLine encoding:NSUTF8StringEncoding];
                    unsigned int chunkSize = 0;
                    [[NSScanner scannerWithString:sizeStr] scanHexInt:&chunkSize];
                    if (chunkSize == 0) break;
                    // Read chunk data + trailing CRLF
                    NSMutableData *chunkData = [NSMutableData dataWithLength:chunkSize];
                    ssize_t n = read(clientFD, chunkData.mutableBytes, chunkSize);
                    if (n <= 0) break;
                    [chunkedBody appendData:chunkData];
                    char crlf[2];
                    read(clientFD, crlf, 2); // skip \r\n after chunk
                }
                // Reconstruct requestData with the full body
                NSData *headerData = [requestData subdataWithRange:NSMakeRange(0, headerEnd.location + 4)];
                requestData = [headerData mutableCopy];
                [requestData appendData:chunkedBody];
                requestStr = [[NSString alloc] initWithData:requestData encoding:NSUTF8StringEncoding];
                contentLength = chunkedBody.length;
                if (self.logHandler) self.logHandler([NSString stringWithFormat:@"MCP: chunked body — %lu bytes", (unsigned long)contentLength]);
            }

            // Check if we need more data for the body (non-chunked)
            NSUInteger bodyStart = headerEnd.location + 4;
            NSUInteger bodyReceived = requestData.length - bodyStart;
            if (!isChunked && bodyReceived < contentLength) {
                // Need to read more
                NSMutableData *bodyData = [[requestData subdataWithRange:NSMakeRange(bodyStart, bodyReceived)] mutableCopy];
                while (bodyData.length < contentLength) {
                    bytesRead = read(clientFD, buffer, sizeof(buffer));
                    if (bytesRead <= 0) break;
                    [bodyData appendBytes:buffer length:bytesRead];
                }
                // Reconstruct requestData with full body
                NSData *headerData = [requestData subdataWithRange:NSMakeRange(0, headerEnd.location + 4)];
                requestData = [headerData mutableCopy];
                [requestData appendData:bodyData];
                requestStr = [[NSString alloc] initWithData:requestData encoding:NSUTF8StringEncoding];
            }
        }
    }

    if (!headerDone) return YES;

    // Parse request line
    NSString *requestStr = [[NSString alloc] initWithData:requestData encoding:NSUTF8StringEncoding];
    if (!requestStr) {
        [self sendResponse:clientFD statusCode:400 body:@"Bad Request"];
        return YES;
    }

    NSArray *lines = [requestStr componentsSeparatedByString:@"\r\n"];
    if (lines.count == 0) {
        [self sendResponse:clientFD statusCode:400 body:@"Bad Request"];
        return YES;
    }

    NSArray *requestLine = [lines[0] componentsSeparatedByString:@" "];
    if (requestLine.count < 2) {
        [self sendResponse:clientFD statusCode:400 body:@"Bad Request"];
        return YES;
    }

    NSString *method = requestLine[0];
    NSString *path = requestLine[1];

    // Extract body if present
    NSString *body = nil;
    if (contentLength > 0) {
        NSRange headerEnd = [requestStr rangeOfString:@"\r\n\r\n"];
        if (headerEnd.location != NSNotFound) {
            NSUInteger bodyStart = headerEnd.location + 4;
            if (bodyStart < requestStr.length) {
                NSUInteger bodyLen = MIN(contentLength, requestStr.length - bodyStart);
                body = [requestStr substringWithRange:NSMakeRange(bodyStart, bodyLen)];
            }
        }
    }

    // Dispatch to handler
    if (!self.requestHandler) {
        [self sendResponse:clientFD statusCode:500 body:@"No handler configured"];
        return YES;
    }

    // Log request details for debugging
    if (self.logHandler) {
        NSString *clStr = headerValue(headers, @"Content-Length") ?: @"?";
        NSString *teStr = headerValue(headers, @"Transfer-Encoding") ?: @"-";
        NSString *ctStr = headerValue(headers, @"Content-Type") ?: @"-";
        self.logHandler([NSString stringWithFormat:@"MCP: %@ %@ — CL=%@, TE=%@, CT=%@",
            method, path, clStr, teStr, ctStr]);
    }

    // MCP endpoint — accept both GET (for SSE/discovery) and POST (for JSON-RPC)
    if ([path isEqualToString:@"/mcp"]) {
        if ([method isEqualToString:@"POST"]) {
            // Bearer token validation on POST only (SSE GET is unauthenticated)
            if (self.bearerToken && self.bearerToken.length > 0) {
                NSString *authHeader = headerValue(headers, @"Authorization");
                NSString *expected = [NSString stringWithFormat:@"Bearer %@", self.bearerToken];
                if (!authHeader || ![authHeader isEqualToString:expected]) {
                    if (self.logHandler) self.logHandler(@"MCP: 401 unauthorized — bad or missing bearer token");
                    [self sendResponse:clientFD statusCode:401 body:@"{\"error\":\"Unauthorized: invalid or missing bearer token\"}"];
                    return YES;
                }
            }
            // Extract MCP method name from JSON body for logging
            NSString *mcpMethod = @"?";
            if (body && body.length > 0) {
                @try {
                    NSData *bd = [body dataUsingEncoding:NSUTF8StringEncoding];
                    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:bd options:0 error:nil];
                    if (json[@"method"]) mcpMethod = json[@"method"];
                } @catch (NSException *e) {}
            }
            if (self.logHandler) self.logHandler([NSString stringWithFormat:@"MCP: POST /mcp — method=%@, bodyLen=%lu", mcpMethod, (unsigned long)body.length]);
            NSString *responseBody = self.requestHandler(method, path, body);
            if (responseBody && responseBody.length > 0) {
                if (self.logHandler) self.logHandler([NSString stringWithFormat:@"MCP: → 200 OK (%lu bytes)", (unsigned long)responseBody.length]);
                [self sendResponse:clientFD statusCode:200 body:responseBody];
            } else {
                if (self.logHandler) self.logHandler(@"MCP: → 202 Accepted (notification)");
                [self sendEmptyResponse:clientFD statusCode:202];
            }
        } else if ([method isEqualToString:@"GET"]) {
            // SSE endpoint for MCP Streamable HTTP transport
            if (self.logHandler) self.logHandler(@"MCP: GET /mcp — SSE connection established");
            [self sendSSEEndpoint:clientFD];
            return NO; // keep SSE connection open
        } else {
            [self sendResponse:clientFD statusCode:405 body:@"{\"error\":\"Method not allowed\"}"];
        }
        return YES;
    }

    // Handle OPTIONS (CORS preflight)
    if ([method isEqualToString:@"OPTIONS"]) {
        [self sendOptionsResponse:clientFD];
        return YES;
    }

    // Health endpoint
    if ([method isEqualToString:@"GET"] && [path isEqualToString:@"/health"]) {
        [self sendResponse:clientFD statusCode:200 body:@"OK"];
        return YES;
    }

    // Fallback for unknown paths
    [self sendResponse:clientFD statusCode:404 body:@"{\"error\":\"Not found\"}"];
    return YES;
}

// ──────────────────────────────────────────────
// HTTP Response Helpers
// ──────────────────────────────────────────────

- (void)sendResponse:(int)clientFD statusCode:(int)code body:(NSString *)body {
    NSData *bodyData = [body dataUsingEncoding:NSUTF8StringEncoding];
    NSString *statusText = [self statusTextForCode:code];

    NSMutableString *response = [NSMutableString string];
    [response appendFormat:@"HTTP/1.1 %@\r\n", statusText];
    [response appendString:@"Content-Type: application/json; charset=utf-8\r\n"];
    [response appendFormat:@"Content-Length: %lu\r\n", (unsigned long)bodyData.length];
    [response appendString:@"Access-Control-Allow-Origin: *\r\n"];
    [response appendString:@"Access-Control-Allow-Methods: POST, GET, OPTIONS\r\n"];
    [response appendString:@"Access-Control-Allow-Headers: Content-Type, Authorization\r\n"];
    [response appendString:@"Connection: close\r\n"];
    [response appendString:@"\r\n"];

    NSMutableData *responseData = [[response dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
    [responseData appendData:bodyData];

    write(clientFD, responseData.bytes, responseData.length);
}

- (void)sendEmptyResponse:(int)clientFD statusCode:(int)code {
    NSString *statusText = [self statusTextForCode:code];
    NSString *response = [NSString stringWithFormat:
                          @"HTTP/1.1 %@\r\n"
                          "Content-Length: 0\r\n"
                          "Access-Control-Allow-Origin: *\r\n"
                          "Connection: close\r\n"
                          "\r\n", statusText];
    write(clientFD, response.UTF8String, [response lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
}

- (void)sendOptionsResponse:(int)clientFD {
    NSString *response = @"HTTP/1.1 204 No Content\r\n"
                          "Access-Control-Allow-Origin: *\r\n"
                          "Access-Control-Allow-Methods: POST, GET, OPTIONS\r\n"
                          "Access-Control-Allow-Headers: Content-Type, Authorization\r\n"
                          "Access-Control-Max-Age: 86400\r\n"
                          "Connection: close\r\n"
                          "\r\n";
    write(clientFD, response.UTF8String, [response lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
}

// ──────────────────────────────────────────────
// SSE Endpoint for MCP Streamable HTTP Transport
// ──────────────────────────────────────────────

- (void)sendSSEEndpoint:(int)clientFD {
    // Send HTTP 200 with SSE headers
    NSString *headers = @"HTTP/1.1 200 OK\r\n"
                         "Content-Type: text/event-stream\r\n"
                         "Cache-Control: no-cache\r\n"
                         "Connection: keep-alive\r\n"
                         "Access-Control-Allow-Origin: *\r\n"
                         "\r\n";
    write(clientFD, headers.UTF8String, [headers lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);

    // Send endpoint event so the client knows where to POST
    NSString *endpointEvent = @"event: endpoint\r\n"
                                "data: /mcp\r\n"
                                "\r\n";
    write(clientFD, endpointEvent.UTF8String, [endpointEvent lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);

    // Keep connection alive — periodically send SSE comment lines
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            while (1) {
                usleep(15000000); // 15 seconds
                const char *keepalive = ": keepalive\r\n\r\n";
                if (write(clientFD, keepalive, strlen(keepalive)) <= 0) {
                    break; // client disconnected
                }
            }
            close(clientFD);
        }
    });
}

- (NSString *)statusTextForCode:(int)code {
    switch (code) {
        case 200: return @"200 OK";
        case 202: return @"202 Accepted";
        case 204: return @"204 No Content";
        case 400: return @"400 Bad Request";
        case 404: return @"404 Not Found";
        case 405: return @"405 Method Not Allowed";
        case 500: return @"500 Internal Server Error";
        default:  return [NSString stringWithFormat:@"%d", code];
    }
}

@end
