// ScreenshotPanel.h — Screenshot preview with scope/zoom control

#import <Cocoa/Cocoa.h>

@class AXElement;
@class ScreenshotPreview;

void ScreenshotPanelSetLog(void (^block)(NSString *));

@interface ScreenshotPanel : NSView

@property (nonatomic, weak) AXElement *currentElement;
@property (nonatomic, weak) AXElement *currentAppElement;
@property (nonatomic, assign, getter=isPaused) BOOL paused;
@property (nonatomic, strong, readonly) ScreenshotPreview *preview;

- (void)requestCaptureWithTarget:(AXElement *)target currentApp:(AXElement *)currentApp;
- (void)captureInitial;
- (void)clear;
- (void)startAutoRefreshTimer;
- (void)stopAutoRefreshTimer;

/// Set zoom mode externally (0=Fit, 1=Cover, 2=100%)
@property (nonatomic, assign) NSInteger zoomMode;
/// Set scope externally (0=Window, 1=App, 2=Element)
@property (nonatomic, assign) NSInteger scope;
/// Set auto-refresh state externally
@property (nonatomic, assign, getter=isAutoRefreshOn) BOOL autoRefreshOn;

@end
