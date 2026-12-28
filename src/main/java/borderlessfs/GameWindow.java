package borderlessfs;

import com.sun.jna.Pointer;

import java.util.concurrent.atomic.AtomicBoolean;

import static borderlessfs.ObjC.*;

/**
 * Level, position and pointer of the game's window. A daemon thread schedules tick() on the Cocoa main thread, where all AppKit
 * calls must run.
 */
final class GameWindow {
    private static final long NORMAL_LEVEL = 0;            // NSNormalWindowLevel
    private static final long ABOVE_MENU_BAR_LEVEL = 26;   // NSStatusWindowLevel (25) + 1, as Wine does
    // Managed | ParticipatesInCycle | FullScreenAuxiliary, as Wine sets: keeps the window in Mission Control
    private static final long BEHAVIOR = (1 << 2) | (1 << 5) | (1 << 8);
    private static final long POLL_MS = 50;

    private static final AtomicBoolean pending = new AtomicBoolean(false);
    /** The LWJGL of https://github.com/jeffzyliu/SlayTheSpire-AppleSilicon handles level, position, focus and pointer itself. */
    private static volatile boolean appHandlesWindow = false;
    /** The number of the window that prepare() has seen. */
    private static long preparedWindow = 0;
    private static boolean borderless;
    private static boolean cursorHidden = false;
    private static boolean loggedError = false;

    private GameWindow() {}

    /** Strong reference: JNA callbacks are collected if nothing on the Java side holds them. */
    private static final DispatchFunction TICK = new DispatchFunction() {
        @Override
        public void invoke(Pointer context) {
            try {
                tick();
            } catch (Throwable t) {
                if (!loggedError) {
                    loggedError = true;
                    System.err.println("[BorderlessFullscreen] " + t);
                    t.printStackTrace();
                }
            } finally {
                pending.set(false);
            }
        }
    };

    /** borderless: the game runs in borderless windowed mode. In a window with a frame only the pointer is handled, in fullscreen nothing. */
    static void start(boolean borderless) {
        GameWindow.borderless = borderless;
        Thread poller = new Thread(new Runnable() {
            @Override
            public void run() {
                while (borderless || !appHandlesWindow) {
                    if (borderless) DisplayFit.poll();
                    if (!appHandlesWindow && pending.compareAndSet(false, true)) dispatchMain(TICK);
                    try {
                        Thread.sleep(POLL_MS);
                    } catch (InterruptedException e) {
                        return;
                    }
                }
            }
        }, "BorderlessFullscreen");
        poller.setDaemon(true);
        poller.start();
    }

    private static void tick() {
        Pointer app = msg(cls("NSApplication"), "sharedApplication");
        Pointer window = find(app);
        if (window == null) {
            hideCursor(false);
            return;
        }
        long number = msgLong(window, "windowNumber");
        if (number != preparedWindow) {
            preparedWindow = number;
            if (borderless) DisplayFit.hideChangesFromLwjgl(window);
            if (respondsTo(window, "coverScreenWhileFocused")) {
                appHandlesWindow = true;
                System.out.println("[BorderlessFullscreen] This app handles its window itself; only fitting it to the display.");
            } else {
                prepare(app, window);
            }
        }
        if (appHandlesWindow) return;

        // Spotlight and similar palettes take the keyboard but leave the game the active app, and they open below the raised
        // level. So the test is whether the window has the keyboard, not whether the app is active.
        boolean focused = msgBool(window, "isKeyWindow");
        if (borderless) {
            long wantLevel = focused ? ABOVE_MENU_BAR_LEVEL : NORMAL_LEVEL;
            if (msgLong(window, "level") != wantLevel) msgVoid(window, "setLevel:", wantLevel);
        }

        // The game always wants its invisible pointer, but LWJGL sets that only when the mouse enters the window, which does
        // not happen at launch or when the game comes back to the front. Other windows, and other displays, keep the pointer.
        NSPoint mouse = msgPoint(cls("NSEvent"), "mouseLocation");
        long under = msgLong(cls("NSWindow"), "windowNumberAtPoint:belowWindowWithWindowNumber:", new NSPoint.ByValue(mouse), 0L);
        hideCursor(focused && under == number);
    }

    /** Once for each window of the game. */
    private static void prepare(Pointer app, Pointer window) {
        if (borderless) {
            msgVoid(window, "setCollectionBehavior:", msgLong(window, "collectionBehavior") | BEHAVIOR);
            // The window has the size of the main display, but LWJGL places it by the display with the focus. With displays of
            // different heights it is then too high or too low. The first screen is the main one, at 0, 0.
            msgVoid(window, "setFrameOrigin:", new NSPoint.ByValue(0, 0));
        }
        // the game needs some seconds until here, and macOS leaves the focus with the mod launcher
        msgVoid(app, "activateIgnoringOtherApps:", 1);
        msgVoid(window, "makeKeyAndOrderFront:", Pointer.NULL);
    }

    /** NSCursor hide/unhide calls are counted, so only call on a change to keep them balanced. */
    private static void hideCursor(boolean hide) {
        if (hide != cursorHidden) {
            msgVoid(cls("NSCursor"), hide ? "hide" : "unhide");
            cursorHidden = hide;
        }
    }

    /** The NSWindow subclass of LWJGL 2; the mod launcher has windows of its own. Null in fullscreen, where macOS makes the window. */
    static Pointer find(Pointer app) {
        Pointer windows = msg(app, "windows");
        long count = msgLong(windows, "count");
        for (long i = 0; i < count; i++) {
            Pointer window = msg(windows, "objectAtIndex:", i);
            if (className(window).equals("MacOSXKeyableWindow") && msgBool(window, "isVisible")) return window;
        }
        return null;
    }
}
