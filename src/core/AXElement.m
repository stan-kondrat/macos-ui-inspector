// AXElement.m — Accessibility element wrapper implementation

#import "AXElement.h"
#import "AXUtils.h"

// ──────────────────────────────────────────────
// Helpers: bridge CF values to ObjC safely
// ──────────────────────────────────────────────

/// Copy an attribute value from an element. Returns nil + logs on error.
static id _Nullable AXCopyAttribute(AXUIElementRef ref, CFStringRef attrName) {
    CFTypeRef value = NULL;
    AXError err = AXUIElementCopyAttributeValue(ref, attrName, &value);
    if (err != kAXErrorSuccess) {
        return nil;
    }
    if (value == NULL) return nil;

    // Transfer ownership to ARC
    return CFBridgingRelease(value);
}

/// Copy a string attribute.
static NSString *_Nullable AXCopyString(AXUIElementRef ref, CFStringRef attr) {
    id v = AXCopyAttribute(ref, attr);
    if ([v isKindOfClass:[NSString class]]) return v;
    return nil;
}

/// Copy a boolean attribute (NSNumber with CFBoolean).
static BOOL AXCopyBool(AXUIElementRef ref, CFStringRef attr, BOOL fallback) {
    id v = AXCopyAttribute(ref, attr);
    if ([v isKindOfClass:[NSNumber class]]) return [v boolValue];
    return fallback;
}

/// Copy a CGPoint attribute.
static CGPoint AXCopyPoint(AXUIElementRef ref, CFStringRef attr, CGPoint fallback) {
    id v = AXCopyAttribute(ref, attr);
    if (v) {
        AXValueRef axVal = (__bridge AXValueRef)v;
        CGPoint pt;
        if (AXValueGetType(axVal) == kAXValueCGPointType &&
            AXValueGetValue(axVal, kAXValueCGPointType, &pt)) {
            return pt;
        }
    }
    return fallback;
}

/// Copy a CGSize attribute.
static CGSize AXCopySize(AXUIElementRef ref, CFStringRef attr, CGSize fallback) {
    id v = AXCopyAttribute(ref, attr);
    if (v) {
        AXValueRef axVal = (__bridge AXValueRef)v;
        CGSize sz;
        if (AXValueGetType(axVal) == kAXValueCGSizeType &&
            AXValueGetValue(axVal, kAXValueCGSizeType, &sz)) {
            return sz;
        }
    }
    return fallback;
}

/// Copy an array of AXUIElementRefs and wrap them in AXElement objects.
static NSArray<AXElement *> *_Nullable AXCopyElementArray(AXUIElementRef ref, CFStringRef attr) {
    CFTypeRef value = NULL;
    AXError err = AXUIElementCopyAttributeValue(ref, attr, &value);
    if (err != kAXErrorSuccess || value == NULL) return nil;

    if (CFGetTypeID(value) != CFArrayGetTypeID()) {
        CFRelease(value);
        return nil;
    }

    CFArrayRef arr = (CFArrayRef)value;
    CFIndex count = CFArrayGetCount(arr);
    NSMutableArray<AXElement *> *result = [NSMutableArray arrayWithCapacity:(NSUInteger)count];

    for (CFIndex i = 0; i < count; i++) {
        CFTypeRef item = CFArrayGetValueAtIndex(arr, i);
        if (CFGetTypeID(item) == AXUIElementGetTypeID()) {
            // initWithElementRef: does CFRetain internally, so the element
            // stays alive after we CFRelease(arr) below.
            AXElement *elem = [[AXElement alloc] initWithElementRef:(AXUIElementRef)item];
            [result addObject:elem];
        }
    }

    CFRelease(arr);
    return result;
}

// ──────────────────────────────────────────────
// AXElement implementation
// ──────────────────────────────────────────────

@implementation AXElement {
    AXUIElementRef _elementRef;   // owned, released in dealloc
    pid_t          _pid;

    // Cached attributes (use NSNull for "tried but nil")
    NSString *_role;
    NSString *_subrole;
    NSString *_title;
    NSString *_elementDescription;
    id       _value;
    NSNumber *_enabled;
    NSValue  *_position;    // wraps CGPoint
    NSValue  *_sizeVal;     // wraps CGSize
    NSNumber *_focused;
    NSNumber *_isMainWindow;
    NSNumber *_isMinimized;

    NSArray<NSString *> *_actionNames;
    NSArray<NSString *> *_attributeNames;
    NSArray<AXElement *> *_children;
    NSArray<AXElement *> *_windows;
    AXElement *_parent;
    NSString  *_summary;
}

// ── Init / dealloc ──

- (instancetype)initWithAppPID:(pid_t)pid {
    self = [super init];
    if (self) {
        _elementRef = AXUIElementCreateApplication(pid);
        _pid = pid;
    }
    return self;
}

- (instancetype)initWithElementRef:(AXUIElementRef)ref {
    NSAssert(ref != NULL, @"AXElement initWithElementRef: NULL ref");
    self = [super init];
    if (self) {
        _elementRef = (AXUIElementRef)CFRetain(ref);
        // Try to get PID, but don't rely on it for non-app elements
        pid_t p = -1;
        AXError err = AXUIElementGetPid(_elementRef, &p);
        if (err == kAXErrorSuccess) {
            _pid = p;
        } else {
            _pid = -1;
        }
    }
    return self;
}

- (void)dealloc {
    if (_elementRef) {
        CFRelease(_elementRef);
        _elementRef = NULL;
    }
}

- (AXUIElementRef)elementRef {
    return _elementRef;
}

- (pid_t)pid {
    return _pid;
}

// ── Core attributes ──

- (NSString *)role {
    if (!_role) {
        _role = AXCopyString(_elementRef, kAXRoleAttribute) ?: @"(unknown)";
    }
    return _role;
}

- (NSString *)subrole {
    if (!_subrole) {
        _subrole = AXCopyString(_elementRef, kAXSubroleAttribute) ?: @"";
    }
    return _subrole;
}

- (NSString *)title {
    if (!_title) {
        _title = AXCopyString(_elementRef, kAXTitleAttribute) ?: @"";
    }
    return _title;
}

- (NSString *)elementDescription {
    if (!_elementDescription) {
        _elementDescription = AXCopyString(_elementRef, kAXDescriptionAttribute) ?: @"";
    }
    return _elementDescription;
}

- (id)value {
    if (!_value) {
        id v = AXCopyAttribute(_elementRef, kAXValueAttribute);
        _value = v ?: [NSNull null];
    }
    return (_value == [NSNull null]) ? nil : _value;
}

- (BOOL)enabled {
    if (!_enabled) {
        _enabled = @(AXCopyBool(_elementRef, kAXEnabledAttribute, YES));
    }
    return [_enabled boolValue];
}

- (CGPoint)position {
    if (!_position) {
        CGPoint pt = AXCopyPoint(_elementRef, kAXPositionAttribute, CGPointZero);
        _position = [NSValue valueWithPoint:CGPointMake(pt.x, pt.y)];
    }
    NSPoint p = [_position pointValue];
    return CGPointMake(p.x, p.y);
}

- (CGPoint)freshPosition {
    CGPoint pt = AXCopyPoint(_elementRef, kAXPositionAttribute, CGPointZero);
    _position = [NSValue valueWithPoint:CGPointMake(pt.x, pt.y)]; // update cache
    return pt;
}

- (CGSize)size {
    if (!_sizeVal) {
        CGSize sz = AXCopySize(_elementRef, kAXSizeAttribute, CGSizeZero);
        _sizeVal = [NSValue valueWithSize:NSMakeSize(sz.width, sz.height)];
    }
    NSSize s = [_sizeVal sizeValue];
    return CGSizeMake(s.width, s.height);
}

- (CGSize)freshSize {
    CGSize sz = AXCopySize(_elementRef, kAXSizeAttribute, CGSizeZero);
    _sizeVal = [NSValue valueWithSize:NSMakeSize(sz.width, sz.height)]; // update cache
    return sz;
}

- (BOOL)focused {
    if (!_focused) {
        _focused = @(AXCopyBool(_elementRef, kAXFocusedAttribute, NO));
    }
    return [_focused boolValue];
}

- (BOOL)isMainWindow {
    if (!_isMainWindow) {
        _isMainWindow = @(AXCopyBool(_elementRef, kAXMainAttribute, NO));
    }
    return [_isMainWindow boolValue];
}

- (BOOL)isMinimized {
    if (!_isMinimized) {
        _isMinimized = @(AXCopyBool(_elementRef, kAXMinimizedAttribute, NO));
    }
    return [_isMinimized boolValue];
}

// ── Hierarchy ──

- (NSArray<AXElement *> *)children {
    if (!_children) {
        _children = AXCopyElementArray(_elementRef, kAXChildrenAttribute);
    }
    return _children;
}

- (NSArray<AXElement *> *)windows {
    if (!_windows) {
        _windows = AXCopyElementArray(_elementRef, kAXWindowsAttribute);
    }
    return _windows;
}

- (AXElement *)parent {
    if (!_parent) {
        id v = AXCopyAttribute(_elementRef, kAXParentAttribute);
        if (v && CFGetTypeID((__bridge CFTypeRef)v) == AXUIElementGetTypeID()) {
            CFRetain((__bridge CFTypeRef)v);
            _parent = [[AXElement alloc] initWithElementRef:(__bridge AXUIElementRef)v];
            CFRelease((__bridge CFTypeRef)v);
        }
    }
    return _parent;
}

// ── Actions ──

- (NSArray<NSString *> *)actionNames {
    if (!_actionNames) {
        CFArrayRef cfNames = NULL;
        AXError err = AXUIElementCopyActionNames(_elementRef, &cfNames);
        if (err == kAXErrorSuccess && cfNames) {
            _actionNames = CFBridgingRelease(cfNames);
        } else {
            _actionNames = @[];
        }
    }
    return _actionNames;
}

- (BOOL)performAction:(NSString *)actionName {
    AXError err = AXUIElementPerformAction(_elementRef, (__bridge CFStringRef)actionName);
    if (err != kAXErrorSuccess) {
        NSLog(@"⚠ Action '%@' failed: %@", actionName, AXErrorString(err));
        return NO;
    }
    NSLog(@"✓ Action '%@' succeeded", actionName);
    return YES;
}

// ── Attribute dump ──

- (NSArray<NSString *> *)attributeNames {
    if (!_attributeNames) {
        CFArrayRef cfNames = NULL;
        AXError err = AXUIElementCopyAttributeNames(_elementRef, &cfNames);
        if (err == kAXErrorSuccess && cfNames) {
            _attributeNames = CFBridgingRelease(cfNames);
        } else {
            _attributeNames = @[];
        }
    }
    return _attributeNames;
}

- (id)attributeValue:(NSString *)attributeName {
    return AXCopyAttribute(_elementRef, (__bridge CFStringRef)attributeName);
}

// ── Summary ──

- (NSString *)summary {
    if (!_summary) {
        NSMutableString *s = [NSMutableString stringWithString:self.role];
        if ([self.subrole length] > 0) {
            [s appendFormat:@":%@", self.subrole];
        }
        if ([self.title length] > 0) {
            [s appendFormat:@" \"%@\"", self.title];
        }
        _summary = s;
    }
    return _summary;
}

// ── Description (debug) ──

- (NSString *)description {
    return self.summary;
}

// ──────────────────────────────────────────────
// Tree utilities (class methods)
// ──────────────────────────────────────────────

+ (NSArray<AXElement *> *)flatTreeFromElement:(AXElement *)root {
    NSMutableArray<AXElement *> *flat = [NSMutableArray array];
    [self _walkElement:root into:flat maxDepth:50 currentDepth:0];
    return flat;
}

+ (void)_walkElement:(AXElement *)elem
                into:(NSMutableArray<AXElement *> *)flat
            maxDepth:(int)maxDepth
       currentDepth:(int)depth {
    if (!elem || depth > maxDepth) return;
    if ([flat containsObject:elem]) return; // cycle guard

    [flat addObject:elem];

    NSArray<AXElement *> *kids = elem.children;
    if (kids) {
        for (AXElement *child in kids) {
            [self _walkElement:child into:flat maxDepth:maxDepth currentDepth:depth + 1];
        }
    }
}

+ (NSArray<AXElement *> *)searchInTree:(AXElement *)root
                                  role:(NSString *)role
                                 title:(NSString *)title
                                 value:(NSString *)value {
    NSArray<AXElement *> *flat = [self flatTreeFromElement:root];
    NSMutableArray<AXElement *> *results = [NSMutableArray array];

    for (AXElement *elem in flat) {
        // OR logic: element matches if ANY of the non-nil search fields match
        BOOL roleMatch = (role && [role length] > 0 &&
                         [elem.role localizedCaseInsensitiveContainsString:role]);
        BOOL titleMatch = (title && [title length] > 0 &&
                          [elem.title localizedCaseInsensitiveContainsString:title]);
        BOOL valueMatch = NO;
        if (value && [value length] > 0) {
            NSString *valStr = PrettyPrintAXValue(elem.value);
            valueMatch = [valStr localizedCaseInsensitiveContainsString:value];
        }

        // Also search in elementDescription for better coverage
        BOOL descMatch = NO;
        if (value && [value length] > 0 && elem.elementDescription) {
            descMatch = [elem.elementDescription localizedCaseInsensitiveContainsString:value];
        }

        if (roleMatch || titleMatch || valueMatch || descMatch) {
            [results addObject:elem];
        }
    }

    return results;
}

@end
