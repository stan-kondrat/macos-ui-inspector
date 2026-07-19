// CLIScreenshot.m — Headless screenshot capture
//
// Uses dlsym to load CGWindowListCreateImage at runtime, bypassing the
// macOS 15 SDK's compile-time unavailability marker. The function still
// works at runtime on macOS 15. A future migration to ScreenCaptureKit
// (SCShareableContent + SCScreenshotManager) is planned.

#import "CLIScreenshot.h"
#import "../core/AXElement.h"
#import <Cocoa/Cocoa.h>
#import <ImageIO/ImageIO.h>
#import <dlfcn.h>

// Function pointer type for CGWindowListCreateImage
typedef CGImageRef (*CGWindowListCreateImageFunc)(CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption);

// Load CGWindowListCreateImage at runtime (bypasses compile-time availability check)
static CGWindowListCreateImageFunc GetCGWindowListCreateImage(void) {
    static CGWindowListCreateImageFunc func = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        func = (CGWindowListCreateImageFunc)dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    });
    return func;
}

@implementation CLIScreenshot

+ (NSString *)defaultOutputPath {
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateFormat = @"yyyy-MM-dd_HHmmss";
    NSString *ts = [fmt stringFromDate:[NSDate date]];
    return [NSString stringWithFormat:@"/tmp/macos-ui-inspector-%@.png", ts];
}

+ (NSString *)captureWindowByID:(uint32_t)windowID
                     outputPath:(NSString *)path
                          error:(NSError **)error {
    if (!path) {
        path = [self defaultOutputPath];
    }

    // Check output directory exists
    NSString *dir = [path stringByDeletingLastPathComponent];
    BOOL isDir = NO;
    if (![[NSFileManager defaultManager] fileExistsAtPath:dir isDirectory:&isDir] || !isDir) {
        if (error) {
            *error = [NSError errorWithDomain:@"CLIScreenshot"
                                        code:1
                                    userInfo:@{
                                        NSLocalizedDescriptionKey:
                                            [NSString stringWithFormat:@"Output directory does not exist: %@", dir]
                                    }];
        }
        return nil;
    }

    // Load CGWindowListCreateImage at runtime
    CGWindowListCreateImageFunc captureFunc = GetCGWindowListCreateImage();
    if (!captureFunc) {
        if (error) {
            *error = [NSError errorWithDomain:@"CLIScreenshot"
                                        code:6
                                    userInfo:@{
                                        NSLocalizedDescriptionKey:
                                            @"CGWindowListCreateImage is not available on this system"
                                    }];
        }
        return nil;
    }

    // Capture window image
    CGImageRef image = captureFunc(
        CGRectNull,
        kCGWindowListOptionIncludingWindow,
        windowID,
        kCGWindowImageDefault);

    if (!image) {
        if (error) {
            *error = [NSError errorWithDomain:@"CLIScreenshot"
                                        code:2
                                    userInfo:@{
                                        NSLocalizedDescriptionKey:
                                            [NSString stringWithFormat:@"Failed to capture window %u", windowID]
                                    }];
        }
        return nil;
    }

    // Write PNG using ImageIO
    NSURL *url = [NSURL fileURLWithPath:path];
    CGImageDestinationRef dest = CGImageDestinationCreateWithURL(
        (__bridge CFURLRef)url, kUTTypePNG, 1, NULL);

    if (!dest) {
        CGImageRelease(image);
        if (error) {
            *error = [NSError errorWithDomain:@"CLIScreenshot"
                                        code:3
                                    userInfo:@{
                                        NSLocalizedDescriptionKey:
                                            [NSString stringWithFormat:@"Failed to create image destination for %@", path]
                                    }];
        }
        return nil;
    }

    CGImageDestinationAddImage(dest, image, NULL);
    bool success = CGImageDestinationFinalize(dest);
    CFRelease(dest);
    CGImageRelease(image);

    if (!success) {
        if (error) {
            *error = [NSError errorWithDomain:@"CLIScreenshot"
                                        code:4
                                    userInfo:@{
                                        NSLocalizedDescriptionKey:
                                            [NSString stringWithFormat:@"Failed to write PNG to %@", path]
                                    }];
        }
        return nil;
    }

    return path;
}

+ (uint32_t)findWindowIDForElement:(AXElement *)windowElement {
    if (!windowElement) return 0;

    pid_t pid = windowElement.pid;
    NSString *title = windowElement.title;
    // Use fresh (non-cached) values in case window was just brought to top
    CGPoint pos = [windowElement freshPosition];
    CGSize sz = [windowElement freshSize];

    CFArrayRef windowList = CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements,
        kCGNullWindowID);

    if (!windowList) return 0;

    uint32_t foundID = 0;
    double bestOverlap = 0.0;

    NSArray *windows = (__bridge NSArray *)windowList;
    CGRect targetFrame = CGRectMake(pos.x, pos.y, sz.width, sz.height);

    for (NSDictionary *win in windows) {
        pid_t winPID = [win[(__bridge NSString *)kCGWindowOwnerPID] intValue];
        if (winPID != pid) continue;

        NSString *winTitle = win[(__bridge NSString *)kCGWindowName];
        uint32_t winID = [win[(__bridge NSString *)kCGWindowNumber] unsignedIntValue];

        CGRect bounds;
        CGRectMakeWithDictionaryRepresentation(
            (__bridge CFDictionaryRef)win[(__bridge NSString *)kCGWindowBounds], &bounds);

        // Match by title (if available)
        if (title.length > 0 && winTitle.length > 0) {
            if (![title isEqualToString:winTitle]) continue;
        }

        // Compute overlap
        CGRect intersection = CGRectIntersection(targetFrame, bounds);
        double overlap = intersection.size.width * intersection.size.height;
        double targetArea = targetFrame.size.width * targetFrame.size.height;
        if (targetArea > 0) {
            double ratio = overlap / targetArea;
            if (ratio > bestOverlap) {
                bestOverlap = ratio;
                foundID = winID;
            }
        }
    }

    CFRelease(windowList);
    return foundID;
}

+ (NSString *)captureAXWindow:(AXElement *)windowElement
                   outputPath:(NSString *)path
                        error:(NSError **)error {
    uint32_t windowID = [self findWindowIDForElement:windowElement];
    if (windowID == 0) {
        if (error) {
            *error = [NSError errorWithDomain:@"CLIScreenshot"
                                        code:5
                                    userInfo:@{
                                        NSLocalizedDescriptionKey:
                                            @"Could not find CGWindowID for the given AX element"
                                    }];
        }
        return nil;
    }
    return [self captureWindowByID:windowID outputPath:path error:error];
}

+ (NSString *)captureAXElement:(AXElement *)element
                  parentWindow:(AXElement *)windowElement
                    outputPath:(NSString *)path
                         error:(NSError **)error {
    // First capture the full parent window
    uint32_t windowID = [self findWindowIDForElement:windowElement];
    if (windowID == 0) {
        if (error) {
            *error = [NSError errorWithDomain:@"CLIScreenshot"
                                        code:5
                                    userInfo:@{
                                        NSLocalizedDescriptionKey:
                                            @"Could not find CGWindowID for the given AX window element"
                                    }];
        }
        return nil;
    }

    // Load CGWindowListCreateImage at runtime
    CGWindowListCreateImageFunc captureFunc = GetCGWindowListCreateImage();
    if (!captureFunc) {
        if (error) {
            *error = [NSError errorWithDomain:@"CLIScreenshot"
                                        code:6
                                    userInfo:@{
                                        NSLocalizedDescriptionKey:
                                            @"CGWindowListCreateImage is not available on this system"
                                    }];
        }
        return nil;
    }

    // Capture the full window first
    CGImageRef fullImage = captureFunc(
        CGRectNull,
        kCGWindowListOptionIncludingWindow,
        windowID,
        kCGWindowImageDefault);

    if (!fullImage) {
        if (error) {
            *error = [NSError errorWithDomain:@"CLIScreenshot"
                                        code:2
                                    userInfo:@{
                                        NSLocalizedDescriptionKey:
                                            [NSString stringWithFormat:@"Failed to capture window %u", windowID]
                                    }];
        }
        return nil;
    }

    // Get element frame (use fresh values for accuracy)
    CGPoint elemPos = [element freshPosition];
    CGSize elemSize = [element freshSize];
    CGRect elemFrame = CGRectMake(elemPos.x, elemPos.y, elemSize.width, elemSize.height);

    // Crop to element frame
    CGImageRef croppedImage = CGImageCreateWithImageInRect(fullImage, elemFrame);
    CGImageRelease(fullImage);

    if (!croppedImage) {
        if (error) {
            *error = [NSError errorWithDomain:@"CLIScreenshot"
                                        code:7
                                    userInfo:@{
                                        NSLocalizedDescriptionKey:
                                            @"Failed to crop image to element frame"
                                    }];
        }
        return nil;
    }

    if (!path) {
        path = [self defaultOutputPath];
    }

    // Write cropped PNG
    NSURL *url = [NSURL fileURLWithPath:path];
    CGImageDestinationRef dest = CGImageDestinationCreateWithURL(
        (__bridge CFURLRef)url, kUTTypePNG, 1, NULL);

    if (!dest) {
        CGImageRelease(croppedImage);
        if (error) {
            *error = [NSError errorWithDomain:@"CLIScreenshot"
                                        code:3
                                    userInfo:@{
                                        NSLocalizedDescriptionKey:
                                            [NSString stringWithFormat:@"Failed to create image destination for %@", path]
                                    }];
        }
        return nil;
    }

    CGImageDestinationAddImage(dest, croppedImage, NULL);
    bool success = CGImageDestinationFinalize(dest);
    CFRelease(dest);
    CGImageRelease(croppedImage);

    if (!success) {
        if (error) {
            *error = [NSError errorWithDomain:@"CLIScreenshot"
                                        code:4
                                    userInfo:@{
                                        NSLocalizedDescriptionKey:
                                            [NSString stringWithFormat:@"Failed to write PNG to %@", path]
                                    }];
        }
        return nil;
    }

    return path;
}

@end
