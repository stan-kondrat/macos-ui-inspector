// AXUtils.m — Error handling, value formatting, and trust checks

#import "AXUtils.h"

// ──────────────────────────────────────────────
// AXError → readable string
// ──────────────────────────────────────────────

NSString *AXErrorString(AXError error) {
    switch (error) {
        case kAXErrorSuccess:
            return @"Success";
        case kAXErrorFailure:
            return @"Generic failure";
        case kAXErrorIllegalArgument:
            return @"Illegal argument";
        case kAXErrorInvalidUIElement:
            return @"Invalid UI element";
        case kAXErrorInvalidUIElementObserver:
            return @"Invalid UI element observer";
        case kAXErrorCannotComplete:
            return @"Cannot complete";
        case kAXErrorAttributeUnsupported:
            return @"Attribute unsupported";
        case kAXErrorActionUnsupported:
            return @"Action unsupported";
        case kAXErrorNotificationUnsupported:
            return @"Notification unsupported";
        case kAXErrorNotImplemented:
            return @"Not implemented";
        case kAXErrorNotificationAlreadyRegistered:
            return @"Notification already registered";
        case kAXErrorNotificationNotRegistered:
            return @"Notification not registered";
        case kAXErrorAPIDisabled:
            return @"API disabled";
        case kAXErrorNoValue:
            return @"No value";
        case kAXErrorParameterizedAttributeUnsupported:
            return @"Parameterized attribute unsupported";
        case kAXErrorNotEnoughPrecision:
            return @"Not enough precision";
        default:
            return [NSString stringWithFormat:@"Unknown AXError (%d)", (int)error];
    }
}

// ──────────────────────────────────────────────
// Accessibility trust
// ──────────────────────────────────────────────

BOOL CheckAccessibilityTrust(BOOL prompt) {
    if (AXIsProcessTrusted()) return YES;

    if (prompt) {
        CFDictionaryRef opts = NULL;
        const void *keys[]   = { kAXTrustedCheckOptionPrompt };
        const void *values[] = { kCFBooleanTrue };
        opts = CFDictionaryCreate(NULL, keys, values, 1, &kCFCopyStringDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        BOOL result = AXIsProcessTrustedWithOptions(opts);
        if (opts) CFRelease(opts);
        if (result) return YES;
    }

    return NO;
}

NSString *AccessibilityInstructions(void) {
    return @"This app needs Accessibility permission to inspect other applications.\n\n"
            "Please go to:\n"
            "  System Settings → Privacy & Security → Accessibility\n\n"
            "Add and enable this application in the list, then relaunch.";
}

// ──────────────────────────────────────────────
// Pretty-print AX values
// ──────────────────────────────────────────────

NSString *PrettyPoint(CGPoint point) {
    return [NSString stringWithFormat:@"{x:%.1f, y:%.1f}", point.x, point.y];
}

NSString *PrettySize(CGSize size) {
    return [NSString stringWithFormat:@"{w:%.1f, h:%.1f}", size.width, size.height];
}

NSString *PrettyRect(CGRect rect) {
    return [NSString stringWithFormat:@"{x:%.1f, y:%.1f, w:%.1f, h:%.1f}",
            rect.origin.x, rect.origin.y, rect.size.width, rect.size.height];
}

NSString *PrettyPrintAXValue(id value) {
    if (value == nil || value == (id)kCFNull) {
        return @"(null)";
    }

    // NSString
    if ([value isKindOfClass:[NSString class]]) {
        NSString *s = (NSString *)value;
        if ([s length] == 0) return @"(empty string)";
        return [NSString stringWithFormat:@"\"%@\"", s];
    }

    // NSNumber (includes CFBoolean bridged)
    if ([value isKindOfClass:[NSNumber class]]) {
        NSNumber *n = (NSNumber *)value;
        // Check if it's a boolean
        if (strcmp([n objCType], @encode(BOOL)) == 0 ||
            strcmp([n objCType], @encode(char)) == 0 ||
            strcmp([n objCType], @encode(Boolean)) == 0) {
            return [n boolValue] ? @"YES" : @"NO";
        }
        return [n stringValue];
    }

    // AXValue (points, sizes, rects, ranges)
    CFTypeID axValueTypeID = AXValueGetTypeID();
    if (axValueTypeID && CFGetTypeID((__bridge CFTypeRef)value) == axValueTypeID) {
        AXValueRef axValue = (__bridge AXValueRef)value;
        AXValueType type = AXValueGetType(axValue);
        switch (type) {
            case kAXValueCGPointType: {
                CGPoint pt;
                if (AXValueGetValue(axValue, kAXValueCGPointType, &pt))
                    return PrettyPoint(pt);
                break;
            }
            case kAXValueCGSizeType: {
                CGSize sz;
                if (AXValueGetValue(axValue, kAXValueCGSizeType, &sz))
                    return PrettySize(sz);
                break;
            }
            case kAXValueCGRectType: {
                CGRect r;
                if (AXValueGetValue(axValue, kAXValueCGRectType, &r))
                    return PrettyRect(r);
                break;
            }
            case kAXValueCFRangeType: {
                CFRange range;
                if (AXValueGetValue(axValue, kAXValueCFRangeType, &range))
                    return [NSString stringWithFormat:@"{loc:%ld, len:%ld}", (long)range.location, (long)range.length];
                break;
            }
            case kAXValueIllegalType:
            default:
                return @"(unknown AXValue type)";
        }
    }

    // NSArray — summarise
    if ([value isKindOfClass:[NSArray class]]) {
        NSArray *arr = (NSArray *)value;
        if ([arr count] == 0) return @"[] (empty)";
        // If it's an array of AXUIElements, show summary
        id first = arr[0];
        CFTypeID axElemTypeID = AXUIElementGetTypeID();
        if (axElemTypeID && CFGetTypeID((__bridge CFTypeRef)first) == axElemTypeID) {
            return [NSString stringWithFormat:@"[%lu AX elements]", (unsigned long)[arr count]];
        }
        // For small arrays show contents
        if ([arr count] <= 5) {
            NSMutableString *ms = [NSMutableString stringWithString:@"["];
            for (NSUInteger i = 0; i < [arr count]; i++) {
                if (i > 0) [ms appendString:@", "];
                [ms appendString:PrettyPrintAXValue(arr[i])];
            }
            [ms appendString:@"]"];
            return ms;
        }
        return [NSString stringWithFormat:@"[%lu items]", (unsigned long)[arr count]];
    }

    // AXUIElement (an element value, e.g. selected text element)
    CFTypeID axElemTypeID = AXUIElementGetTypeID();
    if (axElemTypeID && CFGetTypeID((__bridge CFTypeRef)value) == axElemTypeID) {
        return @"(AXUIElement — use tree to inspect)";
    }

    // Generic description
    return [NSString stringWithFormat:@"%@", value];
}
