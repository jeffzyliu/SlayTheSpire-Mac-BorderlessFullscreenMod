// Look at the window of a game from outside, while it has the focus and while something else takes it.
// Usage: watch PID OTHER.app   print what is seen; OTHER.app holds this same program
//        watch size [pixels]   print the size of the main display, in points or in pixels
//        watch window PID      print x, y, width and height of the window of the game, from the top left of the main display
//        watch pointer [X Y]   move the pointer there, as a mouse does, and print where it is
//        watch palette         open a palette like Spotlight for four seconds: it takes the keyboard but leaves the app active
//        watch app PID         be another app for four seconds, then give the focus back to that program
#import <AppKit/AppKit.h>
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

@interface Palette : NSPanel
@end
@implementation Palette
- (BOOL)canBecomeKeyWindow { return YES; }
@end

static int take_focus(BOOL palette, pid_t back_to) {
    [NSApplication sharedApplication];
    NSApp.activationPolicy = palette ? NSApplicationActivationPolicyAccessory : NSApplicationActivationPolicyRegular;
    NSWindowStyleMask style = palette ? NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel : NSWindowStyleMaskTitled;
    NSWindow *window = [[palette ? Palette.class : NSWindow.class alloc] initWithContentRect:NSMakeRect(100, 100, 200, 100)
                                                                                   styleMask:style backing:NSBackingStoreBuffered defer:NO];
    if (palette) {
        window.level = NSModalPanelWindowLevel;
        window.hidesOnDeactivate = NO;
    }
    [window makeKeyAndOrderFront:nil];
    // macOS alone may choose any other program, and lets only the active one choose
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (back_to) [[NSRunningApplication runningApplicationWithProcessIdentifier:back_to] activateWithOptions:NSApplicationActivateAllWindows];
        [NSApp performSelector:@selector(terminate:) withObject:nil afterDelay:0.5];
    });
    [NSApp run];
    return 0;
}

static int print_size(BOOL pixels) {
    CGDisplayModeRef mode = CGDisplayCopyDisplayMode(CGMainDisplayID());
    if (!mode) return 1;
    printf("%zu %zu\n", pixels ? CGDisplayModeGetPixelWidth(mode) : CGDisplayModeGetWidth(mode),
           pixels ? CGDisplayModeGetPixelHeight(mode) : CGDisplayModeGetHeight(mode));
    return 0;
}

static void wait_seconds(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (end.timeIntervalSinceNow > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end inMode:NSDefaultRunLoopMode dequeue:YES];
        if (event) [NSApp sendEvent:event];
    }
}

static pid_t front(void) { return NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier; }

static BOOL wait_for_front(pid_t pid, BOOL wanted, double seconds) {
    for (int i = 0; i < seconds * 10; i++) {
        if ((front() == pid) == wanted) return YES;
        wait_seconds(0.1);
    }
    return NO;
}

static BOOL find_window(pid_t pid, CGRect *bounds, int *level) {
    NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID));
    for (NSDictionary *w in windows) {
        CGRectMakeWithDictionaryRepresentation((CFDictionaryRef)w[(id)kCGWindowBounds], bounds);
        *level = [w[(id)kCGWindowLayer] intValue];
        if ([w[(id)kCGWindowOwnerPID] intValue] == pid && bounds->size.height >= 300) return YES;
    }
    return NO;
}

/** The app whose window lies above the game there, or nil. */
static NSString *owner_at(CGPoint spot, pid_t pid) {
    NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID));
    for (NSDictionary *w in windows) { // from the front to the back
        CGRect r;
        CGRectMakeWithDictionaryRepresentation((CFDictionaryRef)w[(id)kCGWindowBounds], &r);
        BOOL is_pointer = [w[(id)kCGWindowLayer] intValue] >= CGWindowLevelForKey(kCGCursorWindowLevelKey);
        if (is_pointer || !CGRectContainsPoint(r, spot)) continue;
        return [w[(id)kCGWindowOwnerPID] intValue] == pid ? nil : w[(id)kCGWindowOwnerName];
    }
    return nil;
}

/** An app can hide the pointer, or give it a transparent image. */
static BOOL pointer_is_hidden(void) {
    if (!CGCursorIsVisible()) return YES;
    NSBitmapImageRep *bitmap = [NSBitmapImageRep imageRepWithData:NSCursor.currentSystemCursor.image.TIFFRepresentation];
    if (!bitmap) return NO;
    for (NSInteger y = 0; y < bitmap.pixelsHigh; y++)
        for (NSInteger x = 0; x < bitmap.pixelsWide; x++)
            if ([bitmap colorAtX:x y:y].alphaComponent > 0) return NO;
    return YES;
}

static void report(const char *when, pid_t pid) {
    pid_t before = front();
    wait_seconds(1);
    CGRect bounds;
    int level;
    if (front() != before) printf("%s: something else changed the focus, try again\n", when);
    else if (!find_window(pid, &bounds, &level)) printf("%s: no window\n", when);
    else printf("%s: level %d, pointer %s, %s\n", when, level, pointer_is_hidden() ? "hidden" : "visible",
                CGRectEqualToRect(bounds, CGDisplayBounds(CGMainDisplayID())) ? "covers the display" : "part of the display");
}

static int watch(pid_t pid, NSString *other) {
    [NSApplication sharedApplication];
    CGRect bounds;
    int level;
    for (int i = 0; !find_window(pid, &bounds, &level); i++) {
        if (i == 900 || kill(pid, 0)) { puts("the game opened no window"); return 1; }
        wait_seconds(0.1);
    }
    if (!wait_for_front(pid, YES, 10)) { puts("the window never got the focus"); return 1; }
    wait_seconds(2);
    if (!find_window(pid, &bounds, &level)) { puts("the window is gone"); return 1; }
    // (not in the middle, where macOS opens its dialogs)
    CGPoint spot = CGPointMake(bounds.origin.x + bounds.size.width / 4, bounds.origin.y + bounds.size.height * 3 / 4);
    CGWarpMouseCursorPosition(spot);
    NSString *cover = owner_at(spot, pid);
    for (int i = 0; cover && i < 100; i++) { // the Dock may still show that a program starts
        wait_seconds(0.1);
        cover = owner_at(spot, pid);
    }
    if (cover) { printf("a window of %s covers the game, close it and try again\n", cover.UTF8String); return 1; }
    report("with the focus", pid);

    NSWorkspaceOpenConfiguration *open = [NSWorkspaceOpenConfiguration configuration];
    open.createsNewApplicationInstance = YES; // one from the last run may be about to end
    open.arguments = @[@"app", [NSString stringWithFormat:@"%d", pid]];
    [NSWorkspace.sharedWorkspace openApplicationAtURL:[NSURL fileURLWithPath:other] configuration:open completionHandler:nil];
    if (!wait_for_front(pid, NO, 5)) { puts("nothing took the focus"); return 1; }
    report("under another app", pid);
    if (!wait_for_front(pid, YES, 10)) { puts("the window did not get the focus back"); return 1; }
    report("with it again", pid);

    NSTask *palette = [NSTask launchedTaskWithExecutableURL:NSBundle.mainBundle.executableURL arguments:@[@"palette"]
                                                      error:nil terminationHandler:nil];
    wait_seconds(0.5);
    report("under a palette", pid);
    [palette waitUntilExit];
    report("after the palette", pid);
    return 0;
}

static int print_window(pid_t pid) {
    CGRect r;
    int level;
    if (!find_window(pid, &r, &level)) { puts("no window"); return 1; }
    printf("%.0f %.0f %.0f %.0f\n", r.origin.x, r.origin.y, r.size.width, r.size.height);
    return 0;
}

static int pointer(const char *x, const char *y) {
    if (x) {
        if (!AXIsProcessTrusted()) { puts("not allowed"); return 0; }
        CGPoint to = {atof(x), atof(y)};
        CGEventPost(kCGHIDEventTap, (CGEventRef)CFAutorelease(CGEventCreateMouseEvent(NULL, kCGEventMouseMoved, to, kCGMouseButtonLeft)));
        usleep(300000);
    }
    CGPoint mouse = CGEventGetLocation((CGEventRef)CFAutorelease(CGEventCreate(NULL)));
    printf("%.0f %.0f\n", mouse.x, mouse.y);
    return 0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc == 3 && !strcmp(argv[1], "window")) return print_window(atoi(argv[2]));
        if (argc >= 2 && !strcmp(argv[1], "pointer")) return pointer(argc == 4 ? argv[2] : NULL, argv[argc - 1]);
        if (argc >= 2 && !strcmp(argv[1], "size")) return print_size(argc == 3);
        if (argc == 3 && atoi(argv[1]) > 0) {
            CGPoint mouse = CGEventGetLocation((CGEventRef)CFAutorelease(CGEventCreate(NULL)));
            int result = watch(atoi(argv[1]), @(argv[2]));
            CGWarpMouseCursorPosition(mouse);
            return result;
        }
        if (argc == 3 && !strcmp(argv[1], "app")) return take_focus(NO, atoi(argv[2]));
        if (argc == 2 && !strcmp(argv[1], "palette")) return take_focus(YES, 0);
        return 2;
    }
}
