// MCPConfigPanel.m — MCP Server Configuration Popup Window

#import "MCPConfigPanel.h"
#import <Security/Security.h>

// ──────────────────────────────────────────────
// NSUserDefaults Keys
// ──────────────────────────────────────────────
static NSString *const kMCPEnabled     = @"MCPEnabled";
static NSString *const kMCPHost        = @"MCPHost";
static NSString *const kMCPPort        = @"MCPPort";
static NSString *const kMCPBearerToken = @"MCPBearerToken";

// ──────────────────────────────────────────────
// Defaults
// ──────────────────────────────────────────────
static NSString *const kDefaultHost = @"127.0.0.1";
static const uint16_t kDefaultPort = 9020;

// ──────────────────────────────────────────────
// Layout constants
// ──────────────────────────────────────────────
static const CGFloat PANEL_W       = 420;
static const CGFloat PANEL_H       = 280;
static const CGFloat ROW_H         = 24;
static const CGFloat BTN_W         = 80;
static const CGFloat BTN_H         = 28;
static const CGFloat SML_BTN_W     = 90;
static const CGFloat PAD           = 16;

@interface MCPConfigPanel () <NSWindowDelegate, NSTextFieldDelegate>

@property (nonatomic, strong) NSButton     *enabledCheckbox;
@property (nonatomic, strong) NSTextField  *hostField;
@property (nonatomic, strong) NSTextField  *portField;
@property (nonatomic, strong) NSTextField  *tokenField;
@property (nonatomic, strong) NSButton     *regenerateButton;
@property (nonatomic, strong) NSButton     *cancelButton;
@property (nonatomic, strong) NSButton     *saveButton;
@property (nonatomic, strong) NSVisualEffectView *backgroundView;

@end

@implementation MCPConfigPanel

// ──────────────────────────────────────────────
// Init
// ──────────────────────────────────────────────

- (instancetype)init {
    NSRect rect = NSMakeRect(0, 0, PANEL_W, PANEL_H);
    self = [super initWithContentRect:rect
                           styleMask:NSWindowStyleMaskTitled |
                                     NSWindowStyleMaskClosable |
                                     NSWindowStyleMaskNonactivatingPanel
                             backing:NSBackingStoreBuffered
                               defer:NO];
    if (self) {
        self.delegate = self;
        self.title = @"MCP Server Configuration";
        self.releasedWhenClosed = NO;
        self.becomesKeyOnlyIfNeeded = YES;
        self.hidesOnDeactivate = NO;
        self.level = NSFloatingWindowLevel;
        self.titlebarAppearsTransparent = NO;
        self.backgroundColor = [NSColor windowBackgroundColor];
        self.opaque = YES;
        self.hasShadow = YES;
        self.movableByWindowBackground = YES;

        [self setupViews];
        [self loadFromDefaults];
    }
    return self;
}

// ──────────────────────────────────────────────
// Token Generation
// ──────────────────────────────────────────────

+ (NSString *)generateBearerToken {
    // Generate 16 random bytes → 32 hex chars (secure enough)
    uint8_t bytes[16];
    int rc = SecRandomCopyBytes(kSecRandomDefault, sizeof(bytes), bytes);
    if (rc != 0) {
        // Fallback: UUID without dashes
        return [[NSUUID UUID].UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""];
    }
    NSMutableString *token = [NSMutableString stringWithCapacity:32];
    for (size_t i = 0; i < sizeof(bytes); i++) {
        [token appendFormat:@"%02x", bytes[i]];
    }
    return token;
}

- (IBAction)regenerateToken:(id)sender {
    self.tokenField.stringValue = [MCPConfigPanel generateBearerToken];
}

// ──────────────────────────────────────────────
// UI Setup
// ──────────────────────────────────────────────

- (void)setupViews {
    NSView *content = self.contentView;
    CGFloat W = PANEL_W;

    // Glass background for the content area
    self.backgroundView = [[NSVisualEffectView alloc] initWithFrame:content.bounds];
    self.backgroundView.material = NSVisualEffectMaterialDark;
    self.backgroundView.state = NSVisualEffectStateActive;
    self.backgroundView.blendingMode = NSVisualEffectBlendingModeWithinWindow;
    self.backgroundView.wantsLayer = YES;
    self.backgroundView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [content addSubview:self.backgroundView];

    // ── Enabled checkbox ──
    _enabledCheckbox = [[NSButton alloc] initWithFrame:NSZeroRect];
    _enabledCheckbox.buttonType = NSButtonTypeSwitch;
    _enabledCheckbox.title = @"MCP Server Enabled";
    _enabledCheckbox.font = [NSFont boldSystemFontOfSize:13];
    _enabledCheckbox.bezelStyle = NSBezelStyleRegularSquare;
    _enabledCheckbox.bordered = NO;
    [_enabledCheckbox sizeToFit];
    [content addSubview:_enabledCheckbox];

    // ── Host ──
    _hostField = [[NSTextField alloc] initWithFrame:NSZeroRect];
    _hostField.placeholderString = @"Host";
    _hostField.font = [NSFont systemFontOfSize:12];
    _hostField.bezelStyle = NSTextFieldRoundedBezel;
    _hostField.delegate = self;
    [content addSubview:_hostField];

    // ── Port ──
    _portField = [[NSTextField alloc] initWithFrame:NSZeroRect];
    _portField.placeholderString = @"Port";
    _portField.font = [NSFont systemFontOfSize:12];
    _portField.bezelStyle = NSTextFieldRoundedBezel;
    _portField.delegate = self;
    [content addSubview:_portField];

    // ── Bearer Token (read-only, selectable to copy) ──
    _tokenField = [[NSTextField alloc] initWithFrame:NSZeroRect];
    _tokenField.placeholderString = @"Bearer token (auto-generated)";
    _tokenField.font = [NSFont monospacedSystemFontOfSize:11 weight:NSFontWeightRegular];
    _tokenField.bezelStyle = NSTextFieldRoundedBezel;
    _tokenField.editable = NO;     // Read-only — use Regenerate
    _tokenField.selectable = YES;  // Can copy
    [content addSubview:_tokenField];

    // ── Regenerate button ──
    _regenerateButton = [[NSButton alloc] initWithFrame:NSZeroRect];
    _regenerateButton.title = @"Regenerate Token";
    _regenerateButton.bezelStyle = NSBezelStyleRounded;
    _regenerateButton.font = [NSFont systemFontOfSize:11];
    _regenerateButton.target = self;
    _regenerateButton.action = @selector(regenerateToken:);
    [content addSubview:_regenerateButton];

    // ── Cancel button ──
    _cancelButton = [[NSButton alloc] initWithFrame:NSZeroRect];
    _cancelButton.title = @"Cancel";
    _cancelButton.bezelStyle = NSBezelStyleRounded;
    _cancelButton.font = [NSFont systemFontOfSize:12];
    _cancelButton.target = self;
    _cancelButton.action = @selector(cancelAction:);
    [content addSubview:_cancelButton];

    // ── Save button ──
    _saveButton = [[NSButton alloc] initWithFrame:NSZeroRect];
    _saveButton.title = @"Save";
    _saveButton.bezelStyle = NSBezelStyleRounded;
    _saveButton.font = [NSFont boldSystemFontOfSize:12];
    _saveButton.keyEquivalent = @"\r"; // Return key
    _saveButton.target = self;
    _saveButton.action = @selector(saveAction:);
    [content addSubview:_saveButton];

    // ── Layout ──
    CGFloat pad = PAD;
    CGFloat gap = 8;

    // Row 1: Checkbox
    CGFloat r1y = PANEL_H - pad - 30;
    self.enabledCheckbox.frame = NSMakeRect(pad, r1y, W - 2*pad, ROW_H);

    // Row 2: Host | Port (side by side)
    CGFloat r2y = r1y - ROW_H - gap;
    CGFloat hostW = (W - 3*pad - gap) * 0.7;
    CGFloat portW = (W - 3*pad - gap) * 0.3;
    self.hostField.frame = NSMakeRect(pad, r2y, hostW, ROW_H);
    self.portField.frame = NSMakeRect(pad + hostW + gap, r2y, portW, ROW_H);

    // Row 3: Token field
    CGFloat r3y = r2y - ROW_H - gap;
    self.tokenField.frame = NSMakeRect(pad, r3y, W - 2*pad, ROW_H);

    // Row 4: Regenerate button
    CGFloat r4y = r3y - ROW_H - gap;
    self.regenerateButton.frame = NSMakeRect(pad, r4y, SML_BTN_W + 20, ROW_H);

    // Row 5: Buttons (bottom-right)
    CGFloat r5y = pad;
    CGFloat bx = W - pad - BTN_W;
    self.saveButton.frame = NSMakeRect(bx, r5y, BTN_W, BTN_H);
    self.cancelButton.frame = NSMakeRect(bx - BTN_W - gap, r5y, BTN_W, BTN_H);
}

// ──────────────────────────────────────────────
// Load / Save NSUserDefaults
// ──────────────────────────────────────────────

- (void)loadFromDefaults {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    self.enabledCheckbox.state = [defaults boolForKey:kMCPEnabled] ? NSControlStateValueOn : NSControlStateValueOff;
    self.hostField.stringValue = [defaults stringForKey:kMCPHost] ?: kDefaultHost;
    NSString *portStr = [defaults stringForKey:kMCPPort];
    self.portField.stringValue = portStr ?: [NSString stringWithFormat:@"%d", kDefaultPort];
    NSString *savedToken = [defaults stringForKey:kMCPBearerToken];
    if (savedToken && savedToken.length > 0) {
        self.tokenField.stringValue = savedToken;
    } else {
        self.tokenField.stringValue = [MCPConfigPanel generateBearerToken];
    }
}

- (void)saveToDefaults {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setBool:(self.enabledCheckbox.state == NSControlStateValueOn) forKey:kMCPEnabled];
    [defaults setObject:self.hostField.stringValue ?: kDefaultHost forKey:kMCPHost];
    [defaults setObject:self.portField.stringValue ?: [NSString stringWithFormat:@"%d", kDefaultPort] forKey:kMCPPort];
    NSString *token = self.tokenField.stringValue;
    if (token && token.length > 0) {
        [defaults setObject:token forKey:kMCPBearerToken];
    }
    [defaults synchronize];
}

// ──────────────────────────────────────────────
// Public accessors (read from UI, fallback to defaults)
// ──────────────────────────────────────────────

- (BOOL)enabled {
    return self.enabledCheckbox.state == NSControlStateValueOn;
}

- (NSString *)host {
    NSString *h = self.hostField.stringValue;
    return (h && h.length > 0) ? h : kDefaultHost;
}

- (uint16_t)port {
    NSString *p = self.portField.stringValue;
    if (p && p.length > 0) {
        return (uint16_t)[p intValue];
    }
    return kDefaultPort;
}

- (NSString *)bearerToken {
    NSString *t = self.tokenField.stringValue;
    return (t && t.length > 0) ? t : @"";
}

// ──────────────────────────────────────────────
// Actions
// ──────────────────────────────────────────────

- (void)saveAction:(id)sender {
    [self saveToDefaults];
    [self.configDelegate mcpConfigPanelDidChangeConfiguration:self];
    [self close];
}

- (void)cancelAction:(id)sender {
    // Revert to saved values
    [self loadFromDefaults];
    [self close];
}

// ──────────────────────────────────────────────
// Show / Hide
// ──────────────────────────────────────────────

- (void)showRelativeToRect:(NSRect)rect ofView:(NSView *)view {
    // Center on screen
    NSScreen *screen = view.window.screen ?: [NSScreen mainScreen];
    NSRect screenFrame = screen.visibleFrame;
    CGFloat px = NSMidX(screenFrame) - PANEL_W / 2.0;
    CGFloat py = NSMidY(screenFrame) - PANEL_H / 2.0;

    [self setFrameOrigin:NSMakePoint(px, py)];
    [self makeKeyAndOrderFront:nil];
}

- (void)closePanel {
    [self close];
}

- (void)synchronizeUI {
    [self loadFromDefaults];
}

// ──────────────────────────────────────────────
// NSWindowDelegate
// ──────────────────────────────────────────────

- (BOOL)windowShouldClose:(NSWindow *)sender {
    // Treat close button as cancel — revert to saved values
    [self loadFromDefaults];
    [self.configDelegate mcpConfigPanelWillClose:self];
    return YES;
}

@end
