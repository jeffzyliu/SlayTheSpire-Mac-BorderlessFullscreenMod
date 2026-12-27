package borderlessfs;

import com.badlogic.gdx.Gdx;
import com.sun.jna.Pointer;
import org.lwjgl.opengl.Display;

import java.util.Arrays;

import static borderlessfs.ObjC.*;

/**
 * Keeps a borderless game on the main display while it runs. The game takes its layout from the size it starts with, so it goes on
 * drawing at that size, and macOS scales the picture: whole, with black bars where the display has another shape.
 */
final class DisplayFit {
    // CGLTypes.h
    private static final int SURFACE_BACKING_SIZE = 304;
    private static final int SURFACE_BACKING_SIZE_ENABLED = 305;
    /** macOS moves windows by itself for a moment after a display is gone or new, so the window is fitted more than once. */
    private static final long[] FIT_AFTER_MS = {100, 500, 2000};

    private static double[] seen;
    /** Width and height of the main display, in points. */
    private static double[] target;
    private static long changedAt;
    private static int fits = FIT_AFTER_MS.length;
    private static boolean pictureSizeFixed = false;
    /** The picture in points of the main display, from the top left: x, y, and pixels of the game per point. Null: as at launch. */
    private static volatile double[] picture;

    /** Strong reference: JNA callbacks are collected if nothing on the Java side holds them. */
    private static final DispatchFunction FIT = new DispatchFunction() {
        @Override
        public void invoke(Pointer context) {
            try {
                Pointer window = GameWindow.find(msg(cls("NSApplication"), "sharedApplication"));
                if (window != null) fit(window);
            } catch (Throwable t) {
                t.printStackTrace();
            }
        }
    };

    private DisplayFit() {}

    /** Called again and again, on any thread but always the same one. */
    static void poll() {
        double[] now = mainDisplay();
        if (seen == null) seen = now;
        // (no app: the game is still loading; no width: no display at all, as when the lid is closed)
        if (Gdx.app != null && now[1] > 0 && !Arrays.equals(now, seen)) {
            seen = now;
            fitTo(now[1], now[2]);
        }
        if (isDue()) Gdx.app.postRunnable(new Runnable() {
            @Override
            public void run() {
                if (!pictureSizeFixed) fixPictureSize();
                // the thread of the game waits here: macOS ends a program that draws while its view changes
                dispatchMainAndWait(FIT);
            }
        });
    }

    static synchronized void fitTo(double width, double height) {
        target = new double[]{width, height};
        changedAt = System.currentTimeMillis();
        fits = 0;
        System.out.println("[BorderlessFullscreen] Fitting to a display of " + (int) width + "x" + (int) height + ".");
    }

    private static synchronized boolean isDue() {
        if (fits == FIT_AFTER_MS.length || System.currentTimeMillis() - changedAt < FIT_AFTER_MS[fits]) return false;
        fits++;
        return true;
    }

    private static synchronized double[] target() {
        return target;
    }

    /** On the thread of the game, which has the OpenGL context. */
    private static void fixPictureSize() {
        Pointer context = (Pointer) PROCESS.getFunction("CGLGetCurrentContext").invoke(Pointer.class, new Object[0]);
        PROCESS.getFunction("CGLSetParameter").invokeInt(
                new Object[]{context, SURFACE_BACKING_SIZE, new int[]{Display.getWidth(), Display.getHeight()}});
        PROCESS.getFunction("CGLEnable").invokeInt(new Object[]{context, SURFACE_BACKING_SIZE_ENABLED});
        pictureSizeFixed = true;
    }

    /**
     * LWJGL tells libGDX the new size of a window, and libGDX then draws in a part of the picture only. And it updates the OpenGL
     * context when the view changes, on the main thread, while the game may draw: fit() does that instead.
     */
    static void hideChangesFromLwjgl(Pointer window) {
        Pointer center = msg(cls("NSNotificationCenter"), "defaultCenter"), view = msg(window, "contentView");
        for (String name : new String[]{"NSWindowDidResizeNotification", "NSViewGlobalFrameDidChangeNotification"}) {
            msgVoid(center, "removeObserver:name:object:", view, msg(cls("NSString"), "stringWithUTF8String:", name), Pointer.NULL);
        }
    }

    private static void fit(Pointer window) {
        double[] screen = target();
        double scale = Math.max(Display.getWidth() / screen[0], Display.getHeight() / screen[1]);
        double width = Display.getWidth() / scale, height = Display.getHeight() / scale;
        double x = (screen[0] - width) / 2, y = (screen[1] - height) / 2;

        msgVoid(window, "setBackgroundColor:", msg(cls("NSColor"), "blackColor"));
        // 0, 0 is the bottom left of the main display
        msgVoid(window, "setFrame:display:", new NSRect.ByValue(0, 0, screen[0], screen[1]), 1);
        Pointer view = msg(window, "contentView");
        msgVoid(view, "setFrame:", new NSRect.ByValue(x, y, width, height));
        // LWJGL takes the place of the mouse in the window for one in the view, and converts it from the bounds to the frame:
        // these bounds make the pixel of the game out of it
        msgVoid(view, "setBounds:", new NSRect.ByValue(x + x / scale, y + y / scale, width / scale, height / scale));
        msgVoid(view, "update");
        picture = new double[]{x, y, scale};
    }

    /** The game moves the pointer when it is played with a controller; LWJGL does not know the scaled picture. x, y: from the top left. */
    static void placePointer(int x, int y) {
        double[] p = picture;
        if (p == null) return;
        PROCESS.getFunction("CGWarpMouseCursorPosition").invokeInt(
                new Object[]{new NSPoint.ByValue(p[0] + x / p[2], p[1] + y / p[2])});
    }

    /** Which one it is, and its width and height in points. */
    private static double[] mainDisplay() {
        int id = PROCESS.getFunction("CGMainDisplayID").invokeInt(new Object[0]);
        NSRect bounds = (NSRect) PROCESS.getFunction("CGDisplayBounds").invoke(NSRect.ByValue.class, new Object[]{id});
        return new double[]{id, bounds.width, bounds.height};
    }
}
