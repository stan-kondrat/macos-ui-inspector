// CLIScreenshot.h — Headless screenshot capture using CGWindow API

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

@class AXElement;

@interface CLIScreenshot : NSObject

/// Capture a specific window by its CGWindowID.
/// Returns path to saved PNG, or nil on failure.
+ (NSString *)captureWindowByID:(uint32_t)windowID
                     outputPath:(NSString *)path
                          error:(NSError **)error;

/// Find the CGWindowID for a given AX window element.
/// Uses CGWindowListCopyWindowInfo, matching by PID + title + bounds.
+ (uint32_t)findWindowIDForElement:(AXElement *)windowElement;

/// Capture an AX window element to a PNG file.
/// - outputPath: if nil, uses /tmp/macos-ui-inspector-<timestamp>.png
/// Returns path on success, nil on failure.
+ (NSString *)captureAXWindow:(AXElement *)windowElement
                   outputPath:(NSString *)path
                        error:(NSError **)error;

/// Capture a cropped screenshot of an AX element within its parent window.
/// First captures the parent window, then crops to the element's frame.
/// Returns path on success, nil on failure.
+ (NSString *)captureAXElement:(AXElement *)element
                  parentWindow:(AXElement *)windowElement
                    outputPath:(NSString *)path
                         error:(NSError **)error;

/// Generate a default output path with timestamp.
+ (NSString *)defaultOutputPath;

@end
