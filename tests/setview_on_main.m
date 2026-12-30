// The public LWJGL 2 calls setView: outside the main thread while the window opens. That races with AppKit, which now and then ends
// the program. ci.sh loads this into the window test, to move that one call to the main thread.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

static void (*original)(id, SEL, NSView *);

static void onMainThread(id context, SEL selector, NSView *view) {
	if ([NSThread isMainThread]) original(context, selector, view);
	else dispatch_sync(dispatch_get_main_queue(), ^{ original(context, selector, view); });
}

__attribute__((constructor)) static void install(void) {
	Method method = class_getInstanceMethod([NSOpenGLContext class], @selector(setView:));
	original = (void *)method_setImplementation(method, (IMP)onMainThread);
	fprintf(stderr, "setView: moved to the main thread\n");
}
