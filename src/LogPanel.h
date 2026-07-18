// LogPanel.h — Bottom log output panel

#import <Cocoa/Cocoa.h>

/// A glass-styled log panel with a scrollable text view.
@interface LogPanel : NSView

/// The underlying text view (for the global LOG() function to write to).
@property (nonatomic, strong, readonly) NSTextView *textView;

/// Append a line of text to the log.
- (void)appendLine:(NSString *)line;

/// Clear all log content.
- (void)clear;

@end
