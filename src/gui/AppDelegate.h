// AppDelegate.h — AXInspectorAppDelegate for macOS UI Inspector (GUI Mode)

#import <Cocoa/Cocoa.h>
#import "AppListPanel.h"
#import "TreePanel.h"

@class AXAppInfo;
@class AXElement;
@class AXInspectorAppDelegate;
@class GlassBackgroundView;
@class TopBar;
@class ScreenshotPanel;
@class InspectorPanel;
@class LogPanel;

// ──────────────────────────────────────────────
// Style Constants (8px grid)
// ──────────────────────────────────────────────
static const CGFloat WINDOW_WIDTH       = 1100;
static const CGFloat WINDOW_HEIGHT      = 780;
static const CGFloat WINDOW_MIN_WIDTH   = 800;
static const CGFloat WINDOW_MIN_HEIGHT  = 500;
static const CGFloat LOG_PANEL_HEIGHT   = 120;
static const CGFloat SCREENSHOT_MIN_H   = 160;
static const CGFloat SCREENSHOT_CTRL_H  = 30;

static const CGFloat LAYOUT_PAD         = 12;
static const CGFloat LAYOUT_GAP         = 8;
static const CGFloat LEFT_PANEL_W       = 200;
static const CGFloat RIGHT_PANEL_W      = 320;

// ── Log helper — used by AppDelegate.m ──
extern void LOG(NSString *format, ...) NS_FORMAT_FUNCTION(1,2);

#import "MCPConfigPanel.h"
@class MCPHTTPServer;
@class MCPServer;

// ──────────────────────────────────────────────
// AppDelegate interface
// ──────────────────────────────────────────────
@interface AXInspectorAppDelegate : NSObject <NSApplicationDelegate, AppListPanelDelegate, TreePanelDelegate, MCPConfigPanelDelegate>

@property (nonatomic, strong) NSWindow *window;
@property (nonatomic, strong) GlassBackgroundView *backgroundView;

// Toolbar (top)
@property (nonatomic, strong) TopBar            *topBar;

// Pick-element state
@property (nonatomic, assign) BOOL isPickingElement;
@property (nonatomic, strong) id globalClickMonitor;
@property (nonatomic, strong) id localKeyMonitor;
// Pause & always-on-top state
@property (nonatomic, assign) BOOL isPaused;
@property (nonatomic, assign, readonly, getter=isAlwaysOnTop) BOOL alwaysOnTop;

// App list (left)
@property (nonatomic, strong) AppListPanel      *appListPanel;
@property (nonatomic, strong) NSVisualEffectView *appPanel;
@property (nonatomic, strong) NSArray<AXAppInfo *> *apps;
@property (nonatomic, strong) AXAppInfo         *selectedApp;

// Tree (center)
@property (nonatomic, strong) TreePanel         *treePanel;
@property (nonatomic, strong) AXElement         *currentAppElement;

// Inspector (right)
@property (nonatomic, strong) InspectorPanel    *inspectorPanel;
@property (nonatomic, strong) AXElement         *selectedElement;

// Screenshot preview
@property (nonatomic, strong) ScreenshotPanel    *screenshotPanel;

// Log panel (bottom)
@property (nonatomic, strong) LogPanel          *logPanel;

// MCP configuration panel
@property (nonatomic, strong) MCPConfigPanel    *mcpConfigPanel;
@property (nonatomic, strong) MCPHTTPServer     *mcpHTTPServer;
@property (nonatomic, strong) MCPServer         *mcpServer;
@property (nonatomic, assign, readonly) BOOL    mcpRunning;

- (void)reloadAppList;
- (void)selectApp:(AXAppInfo *)app;
- (void)performSearch;

@end
