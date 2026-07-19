// AXAppInfo.h — Running application model for the app list

#import <Foundation/Foundation.h>

@interface AXAppInfo : NSObject

@property (nonatomic, assign) pid_t        pid;
@property (nonatomic, copy)   NSString    *name;
@property (nonatomic, copy)   NSString    *bundleIdentifier;
@property (nonatomic, copy)   NSArray<NSString *> *windowTitles;
@property (nonatomic, strong) NSImage     *icon;

/// Total window count (from CGWindowList), including off-screen.
@property (nonatomic, readonly) NSUInteger windowCount;

/// First visible window title, or nil.
@property (nonatomic, readonly) NSString *primaryWindowTitle;

/// Whether this app is currently the frontmost (active) application.
@property (nonatomic, assign) BOOL frontmost;

/// Create a populated list of running apps from NSWorkspace + CGWindowList.
/// Skips background/daemon processes. Sorted by name.
+ (NSArray<AXAppInfo *> *)runningApplications;

@end
