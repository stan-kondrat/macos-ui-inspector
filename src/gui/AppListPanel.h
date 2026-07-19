// AppListPanel.h — left sidebar: flat application list

#import <Cocoa/Cocoa.h>

@class AXAppInfo;

@protocol AppListPanelDelegate <NSObject>
- (void)appListPanelDidSelectApp:(AXAppInfo *)app;
@end

@interface AppListPanel : NSView

@property (nonatomic, weak) id<AppListPanelDelegate> delegate;

/// Reload the app list
- (void)reloadWithApps:(NSArray<AXAppInfo *> *)apps;

/// Select a specific app by index
- (void)selectRow:(NSInteger)row;

@end
