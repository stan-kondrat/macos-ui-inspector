// ScreenshotPreview.m — Image preview with fit/fill/100% + drag-to-pan

#import "ScreenshotPreview.h"

@implementation ScreenshotPreview {
    NSPoint _panStart;
    NSPoint _scrollStart;
}

- (void)setImage:(NSImage *)image {
    _image = image;
    [self sizeToImage];
    [self setNeedsDisplay:YES];
}

- (void)setZoomMode:(NSInteger)mode {
    _zoomMode = mode;
    [self sizeToImage];
    [self setNeedsDisplay:YES];
}

- (void)sizeToImage {
    NSSize clip = [(NSClipView *)self.superview documentVisibleRect].size;
    if (clip.width <= 0) clip = NSMakeSize(400, 200);
    switch (_zoomMode) {
        case 0: // Fit — view fills clip, image drawn scaled-down
        case 1: // Fill — view fills clip, image drawn scaled-up-to-fill
            [self setFrameSize:clip];
            break;
        case 2: // 100% — view is image natural size
            [self setFrameSize:_image.size];
            break;
    }
}

- (void)drawRect:(NSRect)dirtyRect {
    if (!_image) return;
    NSSize img = _image.size;
    NSRect bnd = self.bounds;
    NSRect dr = NSZeroRect;

    switch (_zoomMode) {
        case 0: { // Fit — proportionally down
            CGFloat s = MIN(bnd.size.width / img.width, bnd.size.height / img.height);
            s = MIN(s, 1.0);
            NSSize ds = NSMakeSize(img.width * s, img.height * s);
            dr = NSMakeRect((bnd.size.width - ds.width) / 2,
                            (bnd.size.height - ds.height) / 2,
                            ds.width, ds.height);
            [_image drawInRect:dr fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
            break;
        }
        case 1: { // Fill — proportionally up to cover
            CGFloat s = MAX(bnd.size.width / img.width, bnd.size.height / img.height);
            NSSize ds = NSMakeSize(img.width * s, img.height * s);
            dr = NSMakeRect((bnd.size.width - ds.width) / 2,
                            (bnd.size.height - ds.height) / 2,
                            ds.width, ds.height);
            [_image drawInRect:dr fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
            break;
        }
        case 2: // 100%
            [_image drawAtPoint:NSZeroPoint fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
            break;
    }
}

// ── Drag-to-pan (Fill and 100% modes) ──
- (void)mouseDown:(NSEvent *)event {
    if (_zoomMode == 0) return;
    _panStart = [event locationInWindow];
    _scrollStart = [(NSClipView *)self.superview documentVisibleRect].origin;
}

- (void)mouseDragged:(NSEvent *)event {
    if (_zoomMode == 0) return;
    NSPoint now = [event locationInWindow];
    CGFloat dx = now.x - _panStart.x;
    CGFloat dy = now.y - _panStart.y;
    NSPoint newOrigin = NSMakePoint(_scrollStart.x + dx, _scrollStart.y + dy);
    [(NSClipView *)self.superview scrollToPoint:newOrigin];
    [(NSScrollView *)self.superview.superview reflectScrolledClipView:(NSClipView *)self.superview];
}

- (void)scrollWheel:(NSEvent *)event {
    [(NSScrollView *)self.superview.superview scrollWheel:event];
}

@end
