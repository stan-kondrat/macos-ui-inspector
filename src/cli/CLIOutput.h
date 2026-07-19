// CLIOutput.h — JSON serialization and text formatting for CLI output

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

@class AXElement;

/// Exit codes for CLI mode
typedef NS_ENUM(int, CLIExitCode) {
    CLIExitOK                   = 0,
    CLIExitGeneralError         = 1,
    CLIExitAppNotFound          = 2,
    CLIExitWindowNotFound       = 3,
    CLIExitAXUnavailable        = 4,
    CLIExitScreenshotFailed     = 5,
    CLIExitPermissionDenied     = 6,
};

@interface CLIOutput : NSObject

/// Print an object (NSDictionary, NSArray, NSString) as pretty-printed JSON to stdout.
+ (void)printJSON:(id)obj;

/// Print a plain-text key-value pair or message.
+ (void)printText:(NSString *)format, ... NS_FORMAT_FUNCTION(1,2);

/// Print to stderr (for warnings, errors, diagnostics).
+ (void)printError:(NSString *)format, ... NS_FORMAT_FUNCTION(1,2);

/// Format a CGRect as {x, y, width, height} dictionary.
+ (NSDictionary *)rectToDict:(CGRect)rect;

/// Format a CGPoint as {x, y} dictionary.
+ (NSDictionary *)pointToDict:(CGPoint)point;

/// Format a CGSize as {width, height} dictionary.
+ (NSDictionary *)sizeToDict:(CGSize)size;

/// Format an AXElement as a minimal JSON-safe dict, with the given elementId.
+ (NSDictionary *)elementToDict:(AXElement *)element withId:(NSString *)elementId;

/// Format an AX window element as a JSON-safe dict.
+ (NSDictionary *)windowToDict:(AXElement *)window index:(NSUInteger)index;

/// Set an output file path. When set, printJSON/printText write here instead of stdout.
+ (void)setOutputFile:(NSString *)path;

/// Dump an accessibility tree as indented text or JSON.
+ (void)printTree:(AXElement *)root asJSON:(BOOL)json depth:(NSUInteger)depth;

@end
