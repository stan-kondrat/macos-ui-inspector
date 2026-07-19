// ScreenshotPanel.m — Screenshot preview with capture pipeline

#import <dlfcn.h>
#import <ApplicationServices/ApplicationServices.h>

#import "ScreenshotPanel.h"
#import "ScreenshotPreview.h"
#import "../core/AXElement.h"

static NSString *const LOG_PREFIX = @"📸";

static void (^gLogBlock)(NSString *) = nil;
void ScreenshotPanelSetLog(void (^block)(NSString *)) { gLogBlock = block; }
static void SP_LOG(NSString *fmt, ...) NS_FORMAT_FUNCTION(1,2);
static void SP_LOG(NSString *fmt, ...) {
    if (!gLogBlock) return;
    va_list args;
    va_start(args, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);
    gLogBlock(msg);
}

#define SCREENSHOT_QUEUE "com.ui-inspector.screenshot"

@interface ScreenshotPanel ()
@property (nonatomic, strong) NSScrollView       *scrollView;
@property (nonatomic, strong) ScreenshotPreview  *preview;
@property (nonatomic, strong) NSSegmentedControl *scopeSelector;
@property (nonatomic, strong) NSPopUpButton      *zoomPopup;
@property (nonatomic, strong) NSButton           *autoRefreshCheckbox;
@property (nonatomic, strong) dispatch_queue_t    queue;
@property (atomic, assign) BOOL                   busy;
@property (nonatomic, strong) NSTimer            *timer;
@property (nonatomic, assign) NSInteger           panelScope;
@property (nonatomic, assign) NSInteger           panelZoom;
@property (nonatomic, assign) BOOL                panelAutoRefresh;
@end

@implementation ScreenshotPanel

- (instancetype)initWithFrame:(NSRect)frame {
    if (self = [super initWithFrame:frame]) {
        [self _setup];
    }
    return self;
}

- (void)dealloc {
    [self stopAutoRefreshTimer];
}

- (void)_setup {
    self.wantsLayer = YES;
    _queue = dispatch_queue_create(SCREENSHOT_QUEUE, DISPATCH_QUEUE_SERIAL);
    _panelScope = 0;
    _panelZoom = 0;

    // ── Scroll view (add first so controls sit on top) ──
    _scrollView = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    [_scrollView setHasHorizontalScroller:YES];
    [_scrollView setHasVerticalScroller:YES];
    [_scrollView setAutohidesScrollers:YES];
    [_scrollView setScrollerStyle:NSScrollerStyleOverlay];
    [_scrollView setDrawsBackground:NO];
    [_scrollView setBorderType:NSNoBorder];
    [[_scrollView contentView] setDrawsBackground:NO];
    [[_scrollView contentView] setBackgroundColor:[NSColor clearColor]];
    [self addSubview:_scrollView];

    _preview = [[ScreenshotPreview alloc] initWithFrame:NSZeroRect];
    [_preview setZoomMode:0];
    [_scrollView setDocumentView:_preview];

    // ── Toolbar controls (added after scroll view = on top) ──
    _scopeSelector = [[NSSegmentedControl alloc] initWithFrame:NSZeroRect];
    [_scopeSelector setSegmentCount:3];
    [_scopeSelector setLabel:@"Window" forSegment:0];
    [_scopeSelector setLabel:@"App" forSegment:1];
    [_scopeSelector setLabel:@"Element" forSegment:2];
    [_scopeSelector setSelectedSegment:0];
    [_scopeSelector setTarget:self];
    [_scopeSelector setAction:@selector(scopeChanged:)];
    [_scopeSelector setSegmentStyle:NSSegmentStyleSmallSquare];
    [self addSubview:_scopeSelector];

    _autoRefreshCheckbox = [[NSButton alloc] initWithFrame:NSZeroRect];
    [_autoRefreshCheckbox setButtonType:NSButtonTypeSwitch];
    [_autoRefreshCheckbox setTitle:@"AutoRefresh"];
    [_autoRefreshCheckbox setState:NSControlStateValueOff];
    [_autoRefreshCheckbox setFont:[NSFont systemFontOfSize:9]];
    [_autoRefreshCheckbox setTarget:self];
    [_autoRefreshCheckbox setAction:@selector(autoRefreshToggled:)];
    [self addSubview:_autoRefreshCheckbox];

    _zoomPopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [_zoomPopup addItemsWithTitles:@[@"Fit", @"Cover", @"100%"]];
    [_zoomPopup selectItemAtIndex:0];
    [_zoomPopup setTarget:self];
    [_zoomPopup setAction:@selector(zoomChanged:)];
    [_zoomPopup setFont:[NSFont systemFontOfSize:11]];
    [self addSubview:_zoomPopup];
}

- (void)resizeSubviewsWithOldSize:(NSSize)oldSize {
    [super resizeSubviewsWithOldSize:oldSize];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    // Bar at the bottom (matching InspectorPanel pattern), scroll view fills the rest
    _scrollView.frame = NSMakeRect(0, 32, w, h - 32);
    CGFloat ctrlY = 5;
    _scopeSelector.frame = NSMakeRect(4, ctrlY, 180, 24);
    _autoRefreshCheckbox.frame = NSMakeRect(188, ctrlY + 2, 90, 24);
    _zoomPopup.frame = NSMakeRect(282, ctrlY, 110, 24);
}

#pragma mark - Actions

- (IBAction)scopeChanged:(id)sender {
    _panelScope = [_scopeSelector selectedSegment];
    [self _triggerCapture];
}

- (IBAction)zoomChanged:(id)sender {
    _panelZoom = (NSInteger)[_zoomPopup indexOfSelectedItem];
    if (self.preview) [self.preview setZoomMode:_panelZoom];
    BOOL is100 = (_panelZoom == 2);
    [self.scrollView setHasHorizontalScroller:is100];
    [self.scrollView setHasVerticalScroller:is100];
    [self _triggerCapture];
}

- (IBAction)autoRefreshToggled:(id)sender {
    _panelAutoRefresh = (_autoRefreshCheckbox.state == NSControlStateValueOn);
}

#pragma mark - Public properties

- (NSInteger)scope { return _panelScope; }
- (void)setScope:(NSInteger)s {
    _panelScope = s;
    [_scopeSelector setSelectedSegment:s];
    [self _triggerCapture];
}

- (NSInteger)zoomMode { return _panelZoom; }
- (void)setZoomMode:(NSInteger)z {
    _panelZoom = z;
    [_zoomPopup selectItemAtIndex:z];
    if (self.preview) [self.preview setZoomMode:z];
    [self _triggerCapture];
}

- (BOOL)isAutoRefreshOn { return _panelAutoRefresh; }
- (void)setAutoRefreshOn:(BOOL)on {
    _panelAutoRefresh = on;
    [_autoRefreshCheckbox setState:on ? NSControlStateValueOn : NSControlStateValueOff];
}

#pragma mark - Capture

- (void)requestCaptureWithTarget:(AXElement *)target currentApp:(AXElement *)currentApp {
    self.busy = NO;
    dispatch_async(self.queue, ^{
        [self _captureWithScope:self->_panelScope target:target currentApp:currentApp];
    });
}

- (void)captureInitial {
    _panelScope = 0;
    [_scopeSelector setSelectedSegment:0];
    if (self.preview) {
        [self.preview setNeedsDisplay:YES];
        [self.preview setZoomMode:0];
    }
    self.busy = NO;
    dispatch_async(self.queue, ^{
        [self _captureWithScope:0 target:nil currentApp:nil];
    });
}

- (void)clear {
    if (self.preview) {
        self.preview.image = nil;
        [self.preview setNeedsDisplay:YES];
    }
}

- (void)_triggerCapture {
    AXElement *target = self.currentElement;
    AXElement *app    = self.currentAppElement;
    dispatch_async(self.queue, ^{
        self.busy = NO;
        [self _captureWithScope:self->_panelScope target:target currentApp:app];
    });
}

#pragma mark - Auto-refresh timer

- (void)startAutoRefreshTimer {
    [self stopAutoRefreshTimer];
    self.timer = [NSTimer scheduledTimerWithTimeInterval:1.0
                                                  target:self
                                                selector:@selector(_timerFired:)
                                                userInfo:nil
                                                 repeats:YES];
    [[NSRunLoop currentRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes];
}

- (void)stopAutoRefreshTimer {
    if (self.timer) {
        [self.timer invalidate];
        self.timer = nil;
    }
}

- (void)_timerFired:(NSTimer *)t {
    if (self.paused) return;
    if (!_panelAutoRefresh) return;
    if (self.busy) return;
    AXElement *target = self.currentElement;
    AXElement *app    = self.currentAppElement;
    dispatch_async(self.queue, ^{
        [self _captureWithScope:self->_panelScope target:target currentApp:app];
    });
}

#pragma mark - Core capture pipeline

- (void)_captureWithScope:(NSInteger)scope target:(AXElement *)target currentApp:(AXElement *)currentApp {
    if (self.busy) return;
    self.busy = YES;

    if (scope != 0 && !target) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self clear];
            self.busy = NO;
        });
        return;
    }

    pid_t pid = target ? target.pid : currentApp.pid;
    NSScreen *screen = [NSScreen mainScreen];

    dispatch_async(self.queue, ^{
        typedef CGImageRef (*CWLIC)(CGRect, CGWindowListOption, CGWindowID,
                                     CGWindowImageOption);
        CWLIC fnCap = (CWLIC)dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
        if (!fnCap) {
            dispatch_async(dispatch_get_main_queue(), ^{ self.busy = NO; });
            return;
        }

        CGRect screenRect = NSRectToCGRect([screen frame]);
        screenRect.origin.y = 0;
        CGImageRef fullDesktop = fnCap(screenRect, kCGWindowListOptionOnScreenOnly,
                                        kCGNullWindowID, kCGWindowImageNominalResolution);
        if (!fullDesktop) {
            dispatch_async(dispatch_get_main_queue(), ^{
                SP_LOG(@"%@ Failed to capture desktop", LOG_PREFIX);
                self.busy = NO;
            });
            return;
        }

        size_t deskW = CGImageGetWidth(fullDesktop);
        size_t deskH = CGImageGetHeight(fullDesktop);

        BOOL hasTarget = (target != nil);
        CGFloat eX = 0, eY = 0, eW = 0, eH = 0;
        if (hasTarget) {
            eX = target.freshPosition.x;
            eY = target.freshPosition.y;
            eW = target.freshSize.width;
            eH = target.freshSize.height;
        }

        CGRect captureRect = screenRect;
        CGRect cropRect   = screenRect;
        BOOL  drawBorder  = NO;
        BOOL  needsCrop   = (scope != 0);

        if (scope == 0) {
            captureRect = screenRect;
            drawBorder  = hasTarget && (eW > 0 && eH > 0);
        } else if (scope == 1) {
            if (!hasTarget || eW <= 0 || eH <= 0) { CGImageRelease(fullDesktop); self.busy = NO; return; }

            CFArrayRef wi = CGWindowListCopyWindowInfo(
                kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID);
            CGRect appR = CGRectNull;
            if (wi) {
                for (NSDictionary *d in (__bridge NSArray *)wi) {
                    if ([[d objectForKey:(__bridge NSString *)kCGWindowOwnerPID] intValue] != pid) continue;
                    CGRect b;
                    if (CGRectMakeWithDictionaryRepresentation(
                            (__bridge CFDictionaryRef)[d objectForKey:(__bridge NSString *)kCGWindowBounds], &b))
                        appR = CGRectIsNull(appR) ? b : CGRectUnion(appR, b);
                }
                CFRelease(wi);
            }
            if (CGRectIsNull(appR)) { CGImageRelease(fullDesktop); [self clear]; self.busy = NO; return; }

            captureRect = appR;
            cropRect = captureRect;
            drawBorder = YES;
        } else {
            if (!hasTarget || eW <= 0 || eH <= 0) { CGImageRelease(fullDesktop); self.busy = NO; return; }
            cropRect = CGRectMake(eX, eY, eW, eH);
            captureRect = cropRect;
        }

        CGImageRef img = fullDesktop;
        if (needsCrop) {
            CGRect c = CGRectIntersection(cropRect, CGRectMake(0, 0, deskW, deskH));
            if (!CGRectIsEmpty(c)) {
                CGImageRef cropped = CGImageCreateWithImageInRect(fullDesktop, c);
                if (cropped) { img = cropped; CGImageRelease(fullDesktop); }
            }
        }

        CGImageRef result = img;
        if (drawBorder && img && !CGRectIsNull(captureRect))
            result = [self _redBorder:img captureRect:captureRect
                                elemX:eX elemY:eY elemW:eW elemH:eH] ?: img;

        dispatch_async(dispatch_get_main_queue(), ^{
            if (result && self.preview) {
                NSImage *nsImg = [[NSImage alloc] initWithCGImage:result size:NSZeroSize];
                [self.preview setImage:nsImg];
                [self.scrollView.contentView scrollToPoint:NSMakePoint(0, 0)];
                [self.scrollView reflectScrolledClipView:self.scrollView.contentView];
                SP_LOG(@"%@ Updated scope=%ld %zux%zu", LOG_PREFIX, (long)scope,
                       CGImageGetWidth(result), CGImageGetHeight(result));
            }
            if (result && result != img) CFRelease(result);
            if (img) CFRelease(img);
            self.busy = NO;
        });
    });
}

#pragma mark - Border compositing

- (CGImageRef)_redBorder:(CGImageRef)image captureRect:(CGRect)cap
                 elemX:(CGFloat)x elemY:(CGFloat)y
                    elemW:(CGFloat)w elemH:(CGFloat)h
{
    size_t pw = CGImageGetWidth(image), ph = CGImageGetHeight(image);
    if (!pw || !ph || w <= 0 || h <= 0) return NULL;

    CGFloat ey = (CGFloat)ph - (y - cap.origin.y) - h;
    CGRect r = CGRectMake(x - cap.origin.x, ey, w, h);
    r = CGRectIntersection(r, CGRectMake(0, 0, pw, ph));
    if (CGRectIsEmpty(r)) return NULL;

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, pw, ph, 8, 0, cs,
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedFirst);
    if (!ctx) { CGColorSpaceRelease(cs); return NULL; }

    CGContextDrawImage(ctx, CGRectMake(0, 0, pw, ph), image);
    CGContextSetStrokeColorWithColor(ctx, [[NSColor redColor] CGColor]);
    CGContextSetLineWidth(ctx, 2.0);
    CGContextStrokeRect(ctx, r);
    CGContextSetFillColorWithColor(ctx, [[NSColor colorWithRed:1 green:0 blue:0 alpha:0.1] CGColor]);
    CGContextFillRect(ctx, r);

    CGImageRef out = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    CGColorSpaceRelease(cs);
    return out;
}

@end
