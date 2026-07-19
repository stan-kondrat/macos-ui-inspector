// ScreenshotPreview.h — Image preview with fit/fill/100% zoom

#import <Cocoa/Cocoa.h>

@interface ScreenshotPreview : NSView
@property (nonatomic, strong) NSImage *image;
@property (nonatomic, assign) NSInteger zoomMode; // 0=fit, 1=fill, 2=100%
@end
