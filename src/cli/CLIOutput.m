// CLIOutput.m — JSON serialization and text formatting for CLI output

#import "CLIOutput.h"
#import "../core/AXElement.h"
#import "../core/AXUtils.h"

// Output file redirection
static NSFileHandle *gOutputFile = nil;

@implementation CLIOutput

+ (void)setOutputFile:(NSString *)path {
    if (!path) {
        gOutputFile = nil;
        return;
    }
    [[NSFileManager defaultManager] createFileAtPath:path contents:nil attributes:nil];
    gOutputFile = [NSFileHandle fileHandleForWritingAtPath:path];
}

+ (void)_write:(NSString *)str {
    if (gOutputFile) {
        [gOutputFile writeData:[str dataUsingEncoding:NSUTF8StringEncoding]];
    } else {
        printf("%s", str.UTF8String);
    }
}

+ (void)printJSON:(id)obj {
    if (!obj) {
        [self _write:@"null\n"];
        return;
    }
    NSError *error = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:obj
                                                   options:NSJSONWritingPrettyPrinted
                                                     error:&error];
    if (error) {
        fprintf(stderr, "{\"error\":\"JSON serialization failed: %s\"}\n",
                error.localizedDescription.UTF8String);
        return;
    }
    NSString *str = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (str) {
        [self _write:[str stringByAppendingString:@"\n"]];
    }
}

+ (void)printText:(NSString *)format, ... {
    va_list args;
    va_start(args, format);
    NSString *msg = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    if (msg) {
        [self _write:[msg stringByAppendingString:@"\n"]];
    }
}

+ (void)printError:(NSString *)format, ... {
    va_list args;
    va_start(args, format);
    NSString *msg = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    if (msg) {
        fprintf(stderr, "%s\n", msg.UTF8String);
    }
}

+ (NSDictionary *)rectToDict:(CGRect)rect {
    return @{
        @"x": @((double)rect.origin.x),
        @"y": @((double)rect.origin.y),
        @"width": @((double)rect.size.width),
        @"height": @((double)rect.size.height),
    };
}

+ (NSDictionary *)pointToDict:(CGPoint)point {
    return @{
        @"x": @((double)point.x),
        @"y": @((double)point.y),
    };
}

+ (NSDictionary *)sizeToDict:(CGSize)size {
    return @{
        @"width": @((double)size.width),
        @"height": @((double)size.height),
    };
}

+ (NSDictionary *)elementToDict:(AXElement *)element withId:(NSString *)elementId {
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    if (elementId) dict[@"id"] = elementId;
    dict[@"role"] = element.role ?: @"";
    if (element.title.length > 0) dict[@"title"] = element.title;
    if (element.value && [element.value isKindOfClass:[NSString class]] &&
        [(NSString *)element.value length] > 0) {
        dict[@"value"] = element.value;
    }
    dict[@"enabled"] = @(element.enabled);
    CGPoint pos = element.position;
    CGSize sz = element.size;
    dict[@"frame"] = [self rectToDict:CGRectMake(pos.x, pos.y, sz.width, sz.height)];
    return dict;
}

+ (NSDictionary *)windowToDict:(AXElement *)window index:(NSUInteger)index {
    NSString *windowId = [NSString stringWithFormat:@"window-%lu", (unsigned long)index];
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    dict[@"id"] = windowId;
    dict[@"title"] = window.title ?: @"";
    CGPoint pos = window.position;
    CGSize sz = window.size;
    dict[@"frame"] = [self rectToDict:CGRectMake(pos.x, pos.y, sz.width, sz.height)];
    dict[@"visible"] = @(YES); // AX windows are visible by default
    dict[@"minimized"] = @(window.isMinimized);
    return dict;
}

+ (void)printTree:(AXElement *)root asJSON:(BOOL)json depth:(NSUInteger)depth {
    if (!root) return;

    if (json) {
        // Build a flat array with parent references for JSON mode
        NSArray<AXElement *> *flat = [AXElement flatTreeFromElement:root];
        NSMutableArray *jsonArray = [NSMutableArray arrayWithCapacity:flat.count];
        for (NSUInteger i = 0; i < flat.count; i++) {
            AXElement *elem = flat[i];
            NSString *elemId = [NSString stringWithFormat:@"element-%lu", (unsigned long)i];
            NSMutableDictionary *entry = [NSMutableDictionary dictionary];
            entry[@"id"] = elemId;
            entry[@"role"] = elem.role ?: @"";
            if (elem.title.length > 0) entry[@"title"] = elem.title;
            if (elem.value && [elem.value isKindOfClass:[NSString class]] &&
                [(NSString *)elem.value length] > 0) {
                entry[@"value"] = elem.value;
            }
            // Find parent index
            AXElement *parent = elem.parent;
            if (parent) {
                NSUInteger parentIdx = [flat indexOfObject:parent];
                if (parentIdx != NSNotFound) {
                    entry[@"parentId"] = [NSString stringWithFormat:@"element-%lu", (unsigned long)parentIdx];
                }
            }
            [jsonArray addObject:entry];
        }
        [self printJSON:jsonArray];
    } else {
        // Indented text tree
        [self _printTextTree:root depth:0];
    }
}

+ (void)_printTextTree:(AXElement *)elem depth:(NSUInteger)depth {
    if (!elem) return;

    NSMutableString *prefix = [NSMutableString string];
    for (NSUInteger i = 0; i < depth; i++) {
        [prefix appendString:@"  "];
    }

    NSMutableString *line = [NSMutableString stringWithFormat:@"%@%@", prefix, elem.role ?: @"(unknown)"];
    if (elem.title.length > 0) {
        [line appendFormat:@" \"%@\"", elem.title];
    }
    [self printText:@"%@", line];

    // Print value as a child line
    if (elem.value && [elem.value isKindOfClass:[NSString class]] &&
        [(NSString *)elem.value length] > 0) {
        [self printText:@"%@  value: %@", prefix, elem.value];
    }

    // Recurse children
    NSArray<AXElement *> *kids = elem.children;
    for (AXElement *child in kids) {
        [self _printTextTree:child depth:depth + 1];
    }
}

@end
