// AXAppInfo.m — Running application model using NSWorkspace + CGWindowList

#import "AXAppInfo.h"
#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>

@implementation AXAppInfo

- (NSUInteger)windowCount {
    return [self.windowTitles count];
}

- (NSString *)primaryWindowTitle {
    return [self.windowTitles firstObject];
}

+ (NSArray<AXAppInfo *> *)runningApplications {
    NSMutableDictionary<NSNumber *, AXAppInfo *> *appMap = [NSMutableDictionary dictionary];

    // ── Pass 1: NSWorkspace running applications ──
    NSArray<NSRunningApplication *> *runningApps =
        [[NSWorkspace sharedWorkspace] runningApplications];

    for (NSRunningApplication *ra in runningApps) {
        // Skip background/daemon processes
        if (ra.activationPolicy == NSApplicationActivationPolicyProhibited) continue;

        AXAppInfo *info = [[AXAppInfo alloc] init];
        info.pid              = ra.processIdentifier;
        info.name             = ra.localizedName ?: @"(unknown)";
        info.bundleIdentifier = ra.bundleIdentifier ?: @"";
        info.icon             = ra.icon;
        info.windowTitles     = @[];
        info.frontmost        = ra.isActive;

        appMap[@(info.pid)] = info;
    }

    // ── Pass 2: CGWindowList to get window titles ──
    CFArrayRef windowList = CGWindowListCopyWindowInfo(
        kCGWindowListOptionAll | kCGWindowListExcludeDesktopElements,
        kCGNullWindowID);

    if (windowList) {
        NSArray *windows = (__bridge NSArray *)windowList;
        NSMutableDictionary<NSNumber *, NSMutableArray<NSString *> *> *titlesByPid =
            [NSMutableDictionary dictionary];

        for (NSDictionary *win in windows) {
            pid_t ownerPID = [win[(__bridge NSString *)kCGWindowOwnerPID] intValue];
            if (ownerPID <= 0) continue;
            if (ownerPID == getpid()) continue;

            // Only collect for apps we already have
            if (!appMap[@(ownerPID)]) continue;

            NSString *title = win[(__bridge NSString *)kCGWindowName];
            if (!title || [title length] == 0) continue;

            // Skip known empty placeholder titles
            if ([title isEqualToString:@"Focus Proxy"]) continue;

            NSMutableArray *titles = titlesByPid[@(ownerPID)];
            if (!titles) {
                titles = [NSMutableArray array];
                titlesByPid[@(ownerPID)] = titles;
            }
            [titles addObject:title];
        }

        // Attach titles to app info objects
        for (NSNumber *pidKey in titlesByPid) {
            AXAppInfo *info = appMap[pidKey];
            if (info) {
                info.windowTitles = [titlesByPid[pidKey] copy];
            }
        }

        CFRelease(windowList);
    }

    // ── Sort by name ──
    NSArray *sorted = [[appMap allValues] sortedArrayUsingComparator:
        ^NSComparisonResult(AXAppInfo *a, AXAppInfo *b) {
            return [a.name caseInsensitiveCompare:b.name];
        }];

    return sorted;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"[%d] %@ — %lu window(s)",
            self.pid, self.name, (unsigned long)self.windowCount];
}

@end
