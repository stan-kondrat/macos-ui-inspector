// MCPConfigPanel.h — MCP Server Configuration Popup Window

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@class MCPConfigPanel;

@protocol MCPConfigPanelDelegate <NSObject>
/// Called when the user toggles the enabled checkbox or changes host/port.
- (void)mcpConfigPanelDidChangeConfiguration:(MCPConfigPanel *)panel;
/// Called when the panel is about to close.
- (void)mcpConfigPanelWillClose:(MCPConfigPanel *)panel;
@end

/// A floating configuration popup for the MCP server (host, port, enabled).
@interface MCPConfigPanel : NSPanel

@property (nonatomic, weak) id<MCPConfigPanelDelegate> configDelegate;

/// Current settings (read from / written to NSUserDefaults).
@property (nonatomic, assign, readonly) BOOL enabled;
@property (nonatomic, copy, readonly) NSString *host;
@property (nonatomic, assign, readonly) uint16_t port;
@property (nonatomic, copy, readonly) NSString *bearerToken;

/// Show the panel relative to the given button/view.
- (void)showRelativeToRect:(NSRect)rect ofView:(NSView *)view;

/// Close the panel.
- (void)closePanel;

/// Update button state from external changes.
- (void)synchronizeUI;

@end

NS_ASSUME_NONNULL_END
