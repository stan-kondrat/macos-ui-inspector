// AppDelegate.m — AXInspectorAppDelegate implementation (GUI Mode)

#import <Cocoa/Cocoa.h>
#import <dlfcn.h>
#import "AppDelegate.h"
#import "../core/AXUtils.h"
#import "../core/AXAppInfo.h"
#import "../core/AXElement.h"
#import "GlassComponents.h"
#import "ScreenshotPreview.h"
#import "ScreenshotPanel.h"
#import "InspectorPanel.h"
#import "AppListPanel.h"
#import "TreePanel.h"
#import "TopBar.h"
#import "LogPanel.h"
#import "MCPConfigPanel.h"
#import "../mcp/MCPHTTPServer.h"
#import "../mcp/MCPServer.h"
#import "../mcp/MCPToolHandler.h"
#import "../core/CLICommands.h"

// ──────────────────────────────────────────────
// Log helper — writes to both NSLog and the on-screen log view
// ──────────────────────────────────────────────
static NSTextView *gLogView = nil;
static NSMutableArray<NSString *> *gEarlyLogBuffer = nil;

void LOG(NSString *format, ...) NS_FORMAT_FUNCTION(1,2);
void LOG(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *msg = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSLog(@"%@", msg);

    void (^appendLog)(NSString *) = ^(NSString *line) {
        [gLogView.textStorage appendAttributedString:
            [[NSAttributedString alloc] initWithString:line
                attributes:@{NSForegroundColorAttributeName: [NSColor whiteColor]}]];
        [gLogView scrollRangeToVisible:NSMakeRange(gLogView.textStorage.length, 0)];
    };

    if (gLogView) {
        dispatch_async(dispatch_get_main_queue(), ^{
            appendLog([msg stringByAppendingString:@"\n"]);
            // Flush buffer
            if (gEarlyLogBuffer) {
                for (NSString *buffered in gEarlyLogBuffer) {
                    appendLog(buffered);
                }
                gEarlyLogBuffer = nil;
            }
        });
    } else {
        if (!gEarlyLogBuffer) gEarlyLogBuffer = [NSMutableArray array];
        [gEarlyLogBuffer addObject:[msg stringByAppendingString:@"\n"]];
    }
}

@implementation AXInspectorAppDelegate

// ── Make a glass panel ──
- (NSVisualEffectView *)makeGlassPanelWithMaterial:(NSVisualEffectMaterial)material {
    NSVisualEffectView *panel = [[NSVisualEffectView alloc] initWithFrame:NSZeroRect];
    [panel setMaterial:material];
    [panel setState:NSVisualEffectStateActive];
    [panel setBlendingMode:NSVisualEffectBlendingModeWithinWindow];
    [panel setWantsLayer:YES];
    panel.layer.cornerRadius = PANEL_CORNER_RADIUS;
    panel.layer.masksToBounds = YES;
    panel.layer.borderWidth = PANEL_BORDER_WIDTH;
    panel.layer.borderColor = [[NSColor colorWithWhite:0.5 alpha:ALPHA_GLASS_INACTIVE_BD] CGColor];
    return panel;
}

// ── Application lifecycle ──

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    [self setupMenu];
    [self setupWindow];
    LOG(@"App launched");
    [NSApp activateIgnoringOtherApps:YES];

    // Request both permissions on startup (macOS shows dialog once per launch)
    dispatch_async(dispatch_get_main_queue(), ^{
        [self requestPermissions];
    });

    [self reloadAppList];

    // Auto-refresh delegated to ScreenshotPanel
    [self.screenshotPanel startAutoRefreshTimer];

    // Capture initial full-desktop screenshot
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [self.screenshotPanel captureInitial];
    });
    LOG(@"UI ready — %lu applications found", (unsigned long)[self.apps count]);
}

- (void)requestPermissions {
    BOOL axTrusted = CheckAccessibilityTrust(YES);
    LOG(@"AXIsProcessTrusted: %@", axTrusted ? @"YES" : @"NO");
    if (!axTrusted) {
        LOG(@"⚠ Accessibility permission not granted");
        LOG(@"   Go to: System Settings → Privacy & Security → Accessibility");
    }

    if (!CGPreflightScreenCaptureAccess()) {
        LOG(@"⚠ Requesting screen capture permission…");
        CGRequestScreenCaptureAccess();
        if (!CGPreflightScreenCaptureAccess()) {
            LOG(@"⚠ Screen capture permission not granted");
            LOG(@"   Go to: System Settings → Privacy & Security → Screen Recording");
        }
    }
}

// ── Menu bar ──

- (void)setupMenu {
    NSMenu *mainMenu = [[NSMenu alloc] init];

    NSMenuItem *appItem = [[NSMenuItem alloc] init];
    [mainMenu addItem:appItem];
    NSMenu *appMenu = [[NSMenu alloc] init];
    [appMenu addItemWithTitle:@"About macOS UI Inspector" action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:@"Quit" action:@selector(terminate:) keyEquivalent:@"q"];
    [appItem setSubmenu:appMenu];

    NSMenuItem *fileItem = [[NSMenuItem alloc] initWithTitle:@"File" action:nil keyEquivalent:@""];
    [mainMenu addItem:fileItem];
    NSMenu *fileMenu = [[NSMenu alloc] initWithTitle:@"File"];
    [fileMenu addItemWithTitle:@"Refresh Applications" action:@selector(refreshAction:) keyEquivalent:@"r"];
    [fileMenu addItem:[NSMenuItem separatorItem]];
    [fileMenu addItemWithTitle:@"Close Window" action:@selector(performClose:) keyEquivalent:@"w"];
    [fileItem setSubmenu:fileMenu];

    [NSApp setMainMenu:mainMenu];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    LOG(@"Menu & activation policy set");
}

// ── Window setup ──

- (void)setupWindow {
    NSRect screenFrame = [[NSScreen mainScreen] visibleFrame];
    CGFloat wx = NSMidX(screenFrame) - WINDOW_WIDTH / 2.0;
    CGFloat wy = NSMidY(screenFrame) - WINDOW_HEIGHT / 2.0;
    NSRect windowRect = NSMakeRect(wx, wy, WINDOW_WIDTH, WINDOW_HEIGHT);

    self.window = [[NSWindow alloc] initWithContentRect:windowRect
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                  NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable |
                  NSWindowStyleMaskFullSizeContentView
        backing:NSBackingStoreBuffered defer:NO];

    [self.window setTitle:@"macOS UI Inspector"];
    [self.window setMinSize:NSMakeSize(WINDOW_MIN_WIDTH, WINDOW_MIN_HEIGHT)];
    [self.window setTitlebarAppearsTransparent:YES];
    [self.window setTitleVisibility:NSWindowTitleHidden];
    [self.window setBackgroundColor:[NSColor clearColor]];
    [self.window setOpaque:NO];
    [self.window setMovableByWindowBackground:YES];
    [self.window setHasShadow:YES];
    [self.window setAppearance:[NSAppearance appearanceNamed:NSAppearanceNameVibrantDark]];
    [self.window center];

    NSView *content = [self.window contentView];

    // ── Global glass foundation ──
    self.backgroundView = [[GlassBackgroundView alloc] initWithFrame:[content bounds]];
    [self.backgroundView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [self.backgroundView setMaterial:NSVisualEffectMaterialDark];
    [self.backgroundView setState:NSVisualEffectStateActive];
    [self.backgroundView setBlendingMode:NSVisualEffectBlendingModeBehindWindow];
    [self.backgroundView setWantsLayer:YES];
    [content addSubview:self.backgroundView];

    // ═══════════════════════════════════════════
    // TOP BAR (row 1)
    // ═══════════════════════════════════════════
    self.topBar = [[TopBar alloc] initWithFrame:NSZeroRect];
    self.topBar.autoresizingMask = NSViewWidthSizable;
    [self.topBar.searchField setTarget:self];
    [self.topBar.searchField setAction:@selector(performSearch)];
    [self.topBar.refreshButton setTarget:self];
    [self.topBar.refreshButton setAction:@selector(refreshAction:)];
    [self.topBar.pickButton setTarget:self];
    [self.topBar.pickButton setAction:@selector(pickElementAction:)];
    [self.topBar.pinButton setTarget:self];
    [self.topBar.pinButton setAction:@selector(toggleAlwaysOnTop:)];
    [self.topBar.pauseButton setTarget:self];
    [self.topBar.pauseButton setAction:@selector(togglePause:)];
    [self.topBar.bringToTopButton setTarget:self];
    [self.topBar.bringToTopButton setAction:@selector(bringToTopAction:)];
    [self.topBar.mcpButton setTarget:self];
    [self.topBar.mcpButton setAction:@selector(mcpButtonAction:)];
    [self.backgroundView addSubview:self.topBar];

    // ═══════════════════════════════════════════
    // MAIN PANELS (app list | tree | inspector)
    // ═══════════════════════════════════════════

    // App list panel (left)
    self.appPanel = [self makeGlassPanelWithMaterial:NSVisualEffectMaterialMenu];
    self.appListPanel = [[AppListPanel alloc] initWithFrame:NSZeroRect];
    self.appListPanel.delegate = self;
    self.appListPanel.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [self.appPanel addSubview:self.appListPanel];
    [self.backgroundView addSubview:self.appPanel];

    // Tree panel (center)
    self.treePanel = [[TreePanel alloc] initWithFrame:NSZeroRect];
    self.treePanel.delegate = self;
    [self.backgroundView addSubview:self.treePanel];

    // ── Screenshot preview ──
    self.screenshotPanel = [[ScreenshotPanel alloc] initWithFrame:NSZeroRect];

    // Wire panel logging to the app's LOG function
    ScreenshotPanelSetLog(^(NSString *msg) { LOG(@"%@", msg); });

    [self.backgroundView addSubview:self.screenshotPanel];

    // Inspector panel (right)
    self.inspectorPanel = [[InspectorPanel alloc] initWithFrame:NSZeroRect];
    [[self.inspectorPanel executeButton] setTarget:self];
    [[self.inspectorPanel executeButton] setAction:@selector(executeAction:)];
    [self.backgroundView addSubview:self.inspectorPanel];

    // ═══════════════════════════════════════════
    // LOG PANEL (row 4)
    // ═══════════════════════════════════════════
    self.logPanel = [[LogPanel alloc] initWithFrame:NSZeroRect];
    self.logPanel.autoresizingMask = NSViewWidthSizable | NSViewMaxYMargin;
    [self.backgroundView addSubview:self.logPanel];

    gLogView = self.logPanel.textView;

    // ═══════════════════════════════════════════
    // MCP Configuration Popup (lazy init)
    // ═══════════════════════════════════════════
    self.mcpConfigPanel = [[MCPConfigPanel alloc] init];
    self.mcpConfigPanel.configDelegate = self;

    // Restore MCP state from NSUserDefaults — start server if enabled
    if (self.mcpConfigPanel.enabled) {
        [self startMCPServerWithHost:self.mcpConfigPanel.host port:self.mcpConfigPanel.port];
        [self.topBar.mcpButton setActive:YES];
        [self.topBar.mcpButton updateGlassAppearance];
    }

    LOG(@"Window created — glass layout initialised");

    // ── Layout callback ──
    __weak typeof(self) weakSelf = self;
    self.backgroundView.onLayout = ^{
        [weakSelf layoutViews];
    };
    [self layoutViews];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(windowDidResize:)
                                                 name:NSWindowDidResizeNotification
                                               object:self.window];
    [self.window makeKeyAndOrderFront:nil];
}

- (void)layoutViews {
    NSView *bg = self.backgroundView;
    CGFloat W = bg.bounds.size.width;
    CGFloat H = bg.bounds.size.height;
    CGFloat pad = LAYOUT_PAD;
    CGFloat gap = LAYOUT_GAP;

    // ── Row 1: TopBar (top, full width) ──
    CGFloat barH = [TopBar barHeight];
    self.topBar.frame = NSMakeRect(0, H - barH, W, barH);

    // ── Row 4: LogPanel (bottom, full width) ──
    self.logPanel.frame = NSMakeRect(pad, pad, W - 2*pad, LOG_PANEL_HEIGHT);

    // ── Rows 2-3: Main area between top bar and log ──
    CGFloat mainTop = H - barH - pad;
    CGFloat mainH = mainTop - pad - LOG_PANEL_HEIGHT - gap;

    CGFloat leftW = LEFT_PANEL_W;
    CGFloat rightW = RIGHT_PANEL_W;
    CGFloat centerW = W - 2*pad - leftW - rightW - 2*gap;
    CGFloat centerX = pad + leftW + gap;
    CGFloat rightX = centerX + centerW + gap;
    CGFloat mainBottom = pad + LOG_PANEL_HEIGHT + gap;

    // Left column — spans rows 2 & 3
    self.appPanel.frame = NSMakeRect(pad, mainBottom, leftW, mainH);
    self.appListPanel.frame = self.appPanel.bounds;

    // Right column — spans rows 2 & 3
    self.inspectorPanel.frame = NSMakeRect(rightX, mainBottom, rightW, mainH);

    // Center column: ScreenshotPanel (toolbar+preview, bottom), TreePanel (top)
    CGFloat sshotH = MAX(SCREENSHOT_MIN_H, mainH * 0.35);
    CGFloat sshotCtrlH = SCREENSHOT_CTRL_H;
    CGFloat sshotTotal = sshotH + sshotCtrlH;
    CGFloat treeH = mainH - sshotTotal - gap;
    CGFloat treeY = mainBottom + sshotTotal + gap;

    self.screenshotPanel.frame = NSMakeRect(centerX, mainBottom, centerW, sshotTotal);
    self.treePanel.frame = NSMakeRect(centerX, treeY, centerW, treeH);

    [self.window invalidateCursorRectsForView:[self.window contentView]];
}

- (void)windowDidResize:(NSNotification *)notification {
    [self layoutViews];
}

- (void)appListPanelDidSelectApp:(AXAppInfo *)app {
    [self selectApp:app];
}

// ── App selection ──

- (void)reloadAppList {
    if (self.isPaused) {
        LOG(@"⏸ Paused — resume to refresh");
        return;
    }
    LOG(@"Loading application list…");
    self.apps = [AXAppInfo runningApplications];
    LOG(@"Found %lu applications", (unsigned long)[self.apps count]);
    [self.appListPanel reloadWithApps:self.apps];
    NSString *pinStr = self.isAlwaysOnTop ? @" 📌" : @"";
    LOG(@"✅ Trusted | %lu applications%@", (unsigned long)[self.apps count], pinStr);

    for (NSUInteger i = 0; i < MIN([self.apps count], 5u); i++) {
        AXAppInfo *a = self.apps[i];
        LOG(@"  [%lu] PID=%d  %@  windows=%lu  bundle=%@",
            (unsigned long)i, a.pid, a.name,
            (unsigned long)a.windowCount, a.bundleIdentifier);
    }
}

- (void)selectApp:(AXAppInfo *)app {
    if (!app) return;
    LOG(@"Selected: %@ (PID %d)", app.name, app.pid);
    self.selectedApp = app;
    LOG(@"⏳ Loading accessibility tree for %@ (PID %d)…", app.name, app.pid);

    // Clear inspector and screenshot immediately
    [self.inspectorPanel clear];
    self.selectedElement = nil;
    self.screenshotPanel.currentElement = nil;
    [self.screenshotPanel clear];

    // Heavy AX work on background queue
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        AXElement *appElem = [[AXElement alloc] initWithAppPID:app.pid];
        LOG(@"AXElement created — %lu window(s)", (unsigned long)appElem.windows.count);

        dispatch_async(dispatch_get_main_queue(), ^{
            self.currentAppElement = appElem;
            self.screenshotPanel.currentAppElement = appElem;
            [self.treePanel reloadWithAppElement:appElem];
            LOG(@"✅ Loaded %@", app.name);
        });
    });
}

- (void)treePanelDidSelectElement:(AXElement *)element {
    if (self.isPaused) return;
    self.selectedElement = element;
    self.screenshotPanel.currentElement = element;
    [self.inspectorPanel reloadWithElement:element];
    [self.screenshotPanel requestCaptureWithTarget:element currentApp:self.currentAppElement];
}

- (void)refreshInspector {
    if (!self.selectedElement) return;
    [self.inspectorPanel reloadWithElement:self.selectedElement];
}

// ── Execute action ──

- (void)executeAction:(id)sender {
    if (!self.selectedElement) return;
    NSString *actionName = [self.inspectorPanel selectedAction];
    if (!actionName || [actionName isEqualToString:@"(no actions)"]) return;

    LOG(@"Executing action '%@' on %@", actionName, self.selectedElement.summary);
    BOOL ok = [self.selectedElement performAction:actionName];
    if (ok) {
        LOG(@"✅ Action '%@' succeeded on %@", actionName, self.selectedElement.summary);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [self refreshInspector];
        });
    } else {
        LOG(@"❌ Action '%@' failed", actionName);
    }
}

// ── Search ──

- (void)performSearch {
    if (self.isPaused) {
        LOG(@"⏸ Paused — unpause to search");
        return;
    }
    NSString *query = [self.topBar.searchField stringValue];
    if (!query || [query length] == 0) {
        LOG(@"Enter a search term");
        return;
    }
    if (!self.currentAppElement) {
        LOG(@"Select an application first");
        return;
    }

    NSString *field = [self.topBar.searchFieldPopup titleOfSelectedItem];
    LOG(@"Searching %@ for '%@'…", field, query);

    NSString *role = [field isEqualToString:@"Role"] ? query : nil;
    NSString *title = [field isEqualToString:@"Title"] ? query : nil;
    NSString *value = [field isEqualToString:@"Value"] ? query : nil;

    NSArray<AXElement *> *results = [AXElement searchInTree:self.currentAppElement
                                                       role:role
                                                      title:title
                                                      value:value];

    LOG(@"Search returned %lu result(s)", (unsigned long)[results count]);

    if ([results count] == 0) {
        LOG(@"No results for '%@' in %@", query, field);
        return;
    }

    AXElement *first = results[0];
    [self _expandToElement:first];
    [self treePanelDidSelectElement:first];

    LOG(@"🔍 Found %lu result(s) for '%@' in %@",
            (unsigned long)[results count], query, field);
}

- (void)_expandToElement:(AXElement *)target {
    NSMutableArray<AXElement *> *path = [NSMutableArray array];
    NSMutableSet<AXElement *> *seen = [NSMutableSet set];
    AXElement *current = target;
    int maxDepth = 50;
    while (current && maxDepth-- > 0) {
        if ([seen containsObject:current]) break;
        [seen addObject:current];
        [path insertObject:current atIndex:0];
        current = current.parent;
    }
    for (AXElement *elem in path) {
        [self.treePanel expandToElement:elem];
    }
}

// ──── Pick element from screen ────

- (void)pickElementAction:(id)sender {
    if (self.isPickingElement) {
        [self endPickMode];
        return;
    }
    [self beginPickMode];
}

- (void)beginPickMode {
    self.isPickingElement = YES;
    [self.topBar.pickButton setActive:YES];
    [self.topBar.pickButton updateGlassAppearance];
    [self.topBar.pickButton setTitle:@"🎯▶"];
    LOG(@"🎯 Pick mode — click anywhere on screen to inspect (ESC to cancel)");

    self.backgroundView.picking = YES;

    // Install global click monitor
    __weak typeof(self) weakSelf = self;
    self.globalClickMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown
                                                                      handler:^(NSEvent *event) {
        [weakSelf handlePickClick:event];
    }];

    // Install local key monitor for ESC
    __weak typeof(self) weakSelf2 = self;
    self.localKeyMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
        if ([event keyCode] == 53) { // ESC
            [weakSelf2 cancelPickMode];
            return nil;
        }
        return event;
    }];
}

- (void)handlePickClick:(NSEvent *)event {
    [self endPickMode];

    if (!AXIsProcessTrusted()) {
        CheckAccessibilityTrust(YES);
        LOG(@"❌ Accessibility not granted — cannot pick elements");
        return;
    }

    NSPoint screenPoint = [NSEvent mouseLocation];
    LOG(@"Pick at {%.0f, %.0f}", screenPoint.x, screenPoint.y);

    // ── Find the topmost window at the click point ──
    CFArrayRef windowList = CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements,
        kCGNullWindowID);

    pid_t topPid = 0;
    int topLayer = -1;
    uint32_t topNumber = 0;

    if (windowList) {
        for (NSDictionary *win in (__bridge NSArray *)windowList) {
            CGRect bounds;
            CGRectMakeWithDictionaryRepresentation(
                (__bridge CFDictionaryRef)win[(__bridge NSString *)kCGWindowBounds], &bounds);

            if (CGRectContainsPoint(bounds, CGPointMake(screenPoint.x, screenPoint.y))) {
                int layer = [win[(__bridge NSString *)kCGWindowLayer] intValue];
                uint32_t num = [win[(__bridge NSString *)kCGWindowNumber] unsignedIntValue];

                // Higher layer = frontmost; same layer → higher window number = front
                if (layer > topLayer || (layer == topLayer && num > topNumber)) {
                    topLayer = layer;
                    topNumber = num;
                    topPid = [win[(__bridge NSString *)kCGWindowOwnerPID] intValue];
                }
            }
        }
        CFRelease(windowList);
    }

    if (topPid <= 0) {
        LOG(@"❌ No window found at click position");
        return;
    }

    // ── Use system-wide AX first ──
    AXUIElementRef element = NULL;
    AXError err = kAXErrorCannotComplete;

    for (int attempt = 0; attempt < 3 && err != kAXErrorSuccess; attempt++) {
        if (attempt > 0) usleep(50000);
        AXUIElementRef sysWide = AXUIElementCreateSystemWide();
        err = AXUIElementCopyElementAtPosition(sysWide, screenPoint.x, screenPoint.y, &element);
        CFRelease(sysWide);
    }

    if (err != kAXErrorSuccess || !element) {
        LOG(@"❌ AX copy element failed (error %d)", (int)err);
        return;
    }

    // Get PID from the AX element
    pid_t pid = 0;
    AXUIElementGetPid(element, &pid);
    if (pid <= 0) pid = topPid;

    LOG(@"Picked PID %d (topmost window was %d)", pid, topPid);

    // ── Find or create app info ──
    AXAppInfo *targetApp = nil;
    for (AXAppInfo *app in self.apps) {
        if (app.pid == pid) { targetApp = app; break; }
    }
    if (!targetApp) {
        NSRunningApplication *ra = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
        if (ra) {
            targetApp = [[AXAppInfo alloc] init];
            targetApp.pid = pid;
            targetApp.name = ra.localizedName ?: @"Unknown";
            targetApp.bundleIdentifier = ra.bundleIdentifier ?: @"";
        }
    }

    if (!targetApp) {
        LOG(@"❌ No app found for PID %d", pid);
        CFRelease(element);
        return;
    }

    // Select the app
    NSInteger appRow = [self.apps indexOfObject:targetApp];
    if (appRow != NSNotFound) [self.appListPanel selectRow:appRow];
    [self selectApp:targetApp];

    // Select the picked element
    AXElement *pickedElem = [[AXElement alloc] initWithElementRef:element];
    if (pickedElem) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [self.treePanel expandToElement:pickedElem];
            [self.treePanel selectElement:pickedElem];
            [self treePanelDidSelectElement:pickedElem];
            LOG(@"🎯 Picked: %@ (PID %d)", pickedElem.summary, pid);
        });
    }

    CFRelease(element);
}

- (void)cancelPickMode {
    LOG(@"🎯 Pick mode cancelled (ESC)");
    [self endPickMode];
}

- (void)endPickMode {
    self.isPickingElement = NO;
    [self.topBar.pickButton setActive:NO];
    [self.topBar.pickButton updateGlassAppearance];
    [self.topBar.pickButton setTitle:@"🎯"];
    self.backgroundView.picking = NO;

    if (self.globalClickMonitor) {
        [NSEvent removeMonitor:self.globalClickMonitor];
        self.globalClickMonitor = nil;
    }
    if (self.localKeyMonitor) {
        [NSEvent removeMonitor:self.localKeyMonitor];
        self.localKeyMonitor = nil;
    }
    LOG(@"Pick mode ended");
}

// ──── Always on top ────

- (BOOL)isAlwaysOnTop {
    return self.window.level == NSFloatingWindowLevel;
}

- (void)toggleAlwaysOnTop:(id)sender {
    if (self.isAlwaysOnTop) {
        self.window.level = NSNormalWindowLevel;
        [self.topBar.pinButton setActive:NO];
        LOG(@"Always-on-top: OFF");
    } else {
        self.window.level = NSFloatingWindowLevel;
        [self.topBar.pinButton setActive:YES];
        LOG(@"Always-on-top: ON");
    }
    [self.topBar.pinButton updateGlassAppearance];

    NSString *pinStr = self.isAlwaysOnTop ? @" 📌" : @"";
    LOG(@"✅ Trusted | %lu applications%@", (unsigned long)[self.apps count], pinStr);
}

// ──── Pause UI scanning ────

- (void)togglePause:(id)sender {
    self.isPaused = !self.isPaused;
    if (self.isPaused) {
        [self.topBar.pauseButton setActive:YES];
        [self.topBar.pauseButton setTitle:@"▶"];
        LOG(@"⏸ Paused — UI scanning stopped");
        LOG(@"⏸ Paused — UI scanning stopped");
    } else {
        [self.topBar.pauseButton setActive:NO];
        [self.topBar.pauseButton setTitle:@"⏸"];
        LOG(@"✅ Trusted | %lu applications", (unsigned long)(self.apps ? self.apps.count : 0));
        LOG(@"▶ Resumed — UI scanning active");
    }
    [self.topBar.pauseButton updateGlassAppearance];
}

// ── Bring selected app to front ──

- (void)bringToTopAction:(id)sender {
    if (!self.selectedApp) {
        LOG(@"No app selected");
        return;
    }
    CLICommandActivateApp(self.selectedApp.pid);
    LOG(@"⬆ Brought %@ to front", self.selectedApp.name);

    // Re-capture screenshot after a short delay
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [self.screenshotPanel requestCaptureWithTarget:self.selectedElement
                                            currentApp:self.currentAppElement];
    });
}

// ── Refresh action ──

- (void)refreshAction:(id)sender {
    LOG(@"Manual refresh triggered");
    [self reloadAppList];
    if (self.selectedApp) {
        [self selectApp:self.selectedApp];
    }
}

// ──── MCP Button Action ────

- (void)mcpButtonAction:(id)sender {
    // Refresh UI state from defaults before showing
    [self.mcpConfigPanel synchronizeUI];

    // Position popup below the MCP button
    NSView *mcpBtn = self.topBar.mcpButton;
    [self.mcpConfigPanel showRelativeToRect:mcpBtn.bounds ofView:mcpBtn];
}

// ──── MCPConfigPanelDelegate ────

- (void)mcpConfigPanelDidChangeConfiguration:(MCPConfigPanel *)panel {
    if (panel.enabled) {
        [self startMCPServerWithHost:panel.host port:panel.port];
        [self.topBar.mcpButton setActive:YES];
    } else {
        [self stopMCPServer];
        [self.topBar.mcpButton setActive:NO];
    }
    [self.topBar.mcpButton updateGlassAppearance];
}

- (void)mcpConfigPanelWillClose:(MCPConfigPanel *)panel {
    // No special handling needed
}

// ──── MCP Server Start / Stop ────

- (BOOL)mcpRunning {
    return self.mcpHTTPServer != nil && self.mcpHTTPServer.isRunning;
}

- (void)startMCPServerWithHost:(NSString *)host port:(uint16_t)port {
    [self stopMCPServer];

    self.mcpServer = [[MCPServer alloc] init];
    [MCPToolHandler registerAllToolsOnServer:self.mcpServer];

    self.mcpHTTPServer = [[MCPHTTPServer alloc] init];
    self.mcpHTTPServer.host = host;
    self.mcpHTTPServer.port = port;
    self.mcpHTTPServer.bearerToken = self.mcpConfigPanel.bearerToken;
    self.mcpHTTPServer.logHandler = ^(NSString *msg) {
        LOG(@"%@", msg);
    };

    __weak MCPServer *weakServer = self.mcpServer;
    self.mcpHTTPServer.requestHandler = ^NSString *(NSString *method, NSString *path, NSString *body) {
        // Block that handles the request with crash protection
        NSString * (^callBlock)(void) = ^NSString * {
            @try {
                return [weakServer handleRequest:body];
            } @catch (NSException *e) {
                LOG(@"❌ MCP request crashed: %@ — %@", e.name, e.reason);
                return [NSString stringWithFormat:
                    @"{\"jsonrpc\":\"2.0\",\"id\":null,\"error\":{\"code\":-32603,\"message\":\"%@: %@\"}}",
                    e.name, e.reason];
            }
        };
        if ([NSThread isMainThread]) {
            return callBlock();
        }
        __block NSString *result = nil;
        dispatch_sync(dispatch_get_main_queue(), ^{
            result = callBlock();
        });
        return result;
    };

    NSError *error = nil;
    if ([self.mcpHTTPServer startWithError:&error]) {
        LOG(@"✅ MCP server started on %@:%d", host, port);
    } else {
        LOG(@"❌ Failed to start MCP server: %@", error.localizedDescription);
        self.mcpHTTPServer = nil;
        self.mcpServer = nil;
    }
}

- (void)stopMCPServer {
    if (self.mcpHTTPServer) {
        if (self.mcpHTTPServer.isRunning) {
            [self.mcpHTTPServer stop];
            LOG(@"🛑 MCP server stopped");
        }
        self.mcpHTTPServer = nil;
        self.mcpServer = nil;
    }
}

// ── Terminate on window close ──

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    return YES;
}

- (void)dealloc {
    [self stopMCPServer];
    if (_globalClickMonitor) {
        [NSEvent removeMonitor:_globalClickMonitor];
        _globalClickMonitor = nil;
    }
    if (_localKeyMonitor) {
        [NSEvent removeMonitor:_localKeyMonitor];
        _localKeyMonitor = nil;
    }
    [self.screenshotPanel stopAutoRefreshTimer];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end
