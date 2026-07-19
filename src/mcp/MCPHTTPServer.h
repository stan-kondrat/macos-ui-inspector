// MCPHTTPServer.h — Lightweight HTTP server for MCP transport
// Uses BSD sockets + dispatch_source_t for macOS-native async I/O.

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Callback: given HTTP method, path, and body, return a response body string.
/// Return nil to signal a 404 Not Found.
typedef NSString * _Nullable (^MCPHTTPHandler)(NSString *method, NSString *path, NSString * _Nullable body);

@interface MCPHTTPServer : NSObject

/// Host to bind to (default: @"127.0.0.1").
@property (nonatomic, copy) NSString *host;

/// Port to listen on (default: 9020).
@property (nonatomic, assign) uint16_t port;

/// The request handler block. Set before calling -start.
@property (nonatomic, copy) MCPHTTPHandler requestHandler;

/// Optional bearer token for authentication. If set, POST requests must include
/// an Authorization: Bearer <token> header.
@property (nonatomic, copy, nullable) NSString *bearerToken;

/// Optional log callback. Set to forward log messages (e.g. to the GUI log panel).
/// The AppDelegate sets this to the LOG() function.
@property (nonatomic, copy, nullable) void (^logHandler)(NSString *message);

/// Start the server. Returns YES on success.
- (BOOL)startWithError:(NSError **)outError;

/// Stop the server (closes listener socket and cancels dispatch source).
- (void)stop;

/// Returns YES if the server is currently running.
@property (nonatomic, readonly, getter=isRunning) BOOL running;

@end

NS_ASSUME_NONNULL_END
