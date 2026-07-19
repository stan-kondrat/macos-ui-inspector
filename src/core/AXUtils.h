// AXUtils.h — Error handling, value formatting, and trust check utilities
// Part of the macOS UI Inspector (Core Layer)

#import <Foundation/Foundation.h>
#import <ApplicationServices/ApplicationServices.h>
#import <CoreGraphics/CoreGraphics.h>

/// Convert an AXError code into a human-readable string.
NSString *AXErrorString(AXError error);

/// Check if the process has Accessibility permission.
/// If prompt is YES and we are not trusted, request the system prompt.
/// Returns YES if trusted, NO otherwise.
BOOL CheckAccessibilityTrust(BOOL prompt);

/// Returns a user-friendly string describing how to grant permission.
NSString *AccessibilityInstructions(void);

/// Format an arbitrary AX attribute value for display.
/// Handles NSString, NSNumber, AXValue (points/sizes/rects/ranges),
/// CFBoolean, NSArray (summarised), and AXUIElement (role+title).
NSString *PrettyPrintAXValue(id value);

/// Format a CGPoint into a compact string.
NSString *PrettyPoint(CGPoint point);

/// Format a CGSize into a compact string.
NSString *PrettySize(CGSize size);

/// Format a CGRect into a compact string.
NSString *PrettyRect(CGRect rect);
