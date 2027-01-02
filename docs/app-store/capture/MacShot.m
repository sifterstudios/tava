// A small library loaded into the Mac app for screenshots (see capture-mac.sh).
// A process may always draw its own windows, so this needs no screen-recording
// permission and works over SSH. It changes nothing in the app: it sizes the main
// window, optionally presses one control by its accessibility label, waits, and
// writes the window as a PNG.
//
//   TAVA_SHOT_OUT     path of the PNG to write (required)
//   TAVA_SHOT_SIZE    window size in points, "1440x900"
//   TAVA_SHOT_PRESS   accessibility label of a control to press first (optional)
//   TAVA_SHOT_WAIT    seconds to wait after the press, or after launch (default 3)
#import <AppKit/AppKit.h>
#import <dlfcn.h>

static id findLabelled(id element, NSString *label, int depth) {
    if (depth > 60 || element == nil) return nil;
    NSString *own = nil;
    if ([element respondsToSelector:@selector(accessibilityLabel)]) own = [element accessibilityLabel];
    if (own.length == 0 && [element respondsToSelector:@selector(accessibilityTitle)]) own = [element accessibilityTitle];
    if ([own isEqualToString:label]) return element;
    NSArray *children = nil;
    if ([element respondsToSelector:@selector(accessibilityChildren)]) children = [element accessibilityChildren];
    for (id child in children) {
        id found = findLabelled(child, label, depth + 1);
        if (found) return found;
    }
    return nil;
}

static NSWindow *mainWindow(void) {
    NSWindow *best = nil;
    for (NSWindow *window in NSApp.windows) {
        if (!window.isVisible || window.level != NSNormalWindowLevel) continue;
        if (best == nil || window.frame.size.width > best.frame.size.width) best = window;
    }
    return best;
}

static void finish(int code, NSString *message) {
    fprintf(stderr, "MacShot: %s\n", message.UTF8String);
    exit(code);
}

static void shoot(void) {
    NSWindow *window = mainWindow();
    NSString *out = NSProcessInfo.processInfo.environment[@"TAVA_SHOT_OUT"];
    typedef CGImageRef (*Capture)(CGRect, uint32_t, uint32_t, uint32_t);
    Capture capture = (Capture)dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    if (window == nil || capture == NULL) finish(2, @"no window or no capture call");
    // This window only, without its shadow, at the display's full resolution.
    CGImageRef image = capture(CGRectNull, 1 << 3, (uint32_t)window.windowNumber, (1 << 0) | (1 << 3));
    if (image == NULL) finish(3, @"the window could not be drawn");
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:image];
    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    if (![png writeToFile:out atomically:YES]) finish(4, @"the PNG could not be written");
    finish(0, [NSString stringWithFormat:@"%ldx%ld %@", (long)rep.pixelsWide, (long)rep.pixelsHigh, out]);
}

static void after(double seconds, dispatch_block_t block) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}

__attribute__((constructor)) static void start(void) {
    NSDictionary *env = NSProcessInfo.processInfo.environment;
    if (env[@"TAVA_SHOT_OUT"] == nil) return;
    double wait = env[@"TAVA_SHOT_WAIT"] ? [env[@"TAVA_SHOT_WAIT"] doubleValue] : 3;
    after(4, ^{
        NSWindow *window = mainWindow();
        if (window == nil) finish(2, @"no window appeared");
        NSArray *size = [env[@"TAVA_SHOT_SIZE"] ?: @"1440x900" componentsSeparatedByString:@"x"];
        NSRect visible = window.screen.visibleFrame;
        NSRect frame = NSMakeRect(visible.origin.x + 40, NSMaxY(visible) - [size[1] doubleValue] - 20,
                                  [size[0] doubleValue], [size[1] doubleValue]);
        [window setFrame:frame display:YES];
        [NSApp activateIgnoringOtherApps:YES];
        [window makeKeyAndOrderFront:nil];
        NSString *press = env[@"TAVA_SHOT_PRESS"];
        after(2, ^{
            if (press.length > 0) {
                id control = findLabelled(window, press, 0);
                if (control == nil) finish(5, [NSString stringWithFormat:@"nothing is labelled \"%@\"", press]);
                if (![control accessibilityPerformPress])
                    finish(6, [NSString stringWithFormat:@"\"%@\" could not be pressed", press]);
            }
            after(wait, ^{ shoot(); });
        });
    });
}
