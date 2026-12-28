package borderlessfs;

import basemod.BaseMod;
import basemod.ModLabeledButton;
import basemod.ModPanel;
import com.badlogic.gdx.Gdx;
import com.badlogic.gdx.backends.lwjgl.LwjglGraphics;
import com.badlogic.gdx.graphics.Texture;
import com.evacipated.cardcrawl.modthespire.lib.SpireInitializer;
import com.evacipated.cardcrawl.modthespire.lib.SpirePatch;
import com.megacrit.cardcrawl.core.CardCrawlGame;
import com.megacrit.cardcrawl.core.Settings;
import com.megacrit.cardcrawl.screens.mainMenu.MainMenuScreen;
import com.sun.jna.Function;
import com.sun.jna.NativeLibrary;
import com.sun.jna.Pointer;
import org.lwjgl.BufferUtils;
import org.lwjgl.opengl.Display;
import org.lwjgl.opengl.GL11;

import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.nio.ByteBuffer;
import java.nio.IntBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.nio.file.StandardCopyOption;
import java.util.List;
import java.util.concurrent.atomic.AtomicBoolean;

import static borderlessfs.ObjC.*;

/**
 * A mod for verify.sh, which talks to it with files in the working directory. It obeys the file command, writes the file state, which says
 * what the game sees, and then deletes command.
 * Always: "button" presses the button of the mod's settings page, "vsync" the game's own switch for VSync. "resolution WIDTH HEIGHT" is
 * the choice of the player in the options. "pointer X Y" moves the pointer as the game does for a controller.
 * Only on the stand-in for the desktop: "display WIDTH HEIGHT" gives the main display that size, and moves the window once after it, as
 * macOS may do. "stress WIDTH HEIGHT" changes the display often. Until either has ended, state says "display: changing". "mouse X Y", "other-app 1|0" and "palette 1|0" act on the stand-in.
 */
@SpireInitializer
public class DisplayCheck {
    private static final String STAND_IN_DESKTOP = System.getProperty("standInDesktop");
    private static final Path COMMAND = Paths.get("command");

    /** With several displays, LWJGL can open the window in the wrong place. One display is enough with this. */
    @SpirePatch(clz = LwjglGraphics.class, method = "createDisplayPixelFormat")
    public static class OpenInWrongPlace {
        public static void Prefix(LwjglGraphics graphics, boolean useGl30, int major, int minor) {
            if (Boolean.getBoolean("openInWrongPlace")) Display.setLocation(300, 200);
        }
    }

    /** Keeps the page, because BaseMod and ModTheSpire each keep it somewhere else. */
    @SpirePatch(clz = BaseMod.class, method = "registerModBadge")
    public static class SettingsPage {
        static ModPanel page;

        public static void Prefix(Texture badge, String mod, String author, String description, ModPanel page) {
            if (mod.equals("Borderless Fullscreen (macOS)")) SettingsPage.page = page;
        }
    }

    public static void initialize() {
        final AtomicBoolean pending = new AtomicBoolean(false); // or many wait while the game loads, and then hold up its first frames
        Thread thread = new Thread(new Runnable() {
            @Override
            public void run() {
                try {
                    while (true) {
                        Thread.sleep(100);
                        if (Gdx.app != null && pending.compareAndSet(false, true)) Gdx.app.postRunnable(new Runnable() {
                            @Override
                            public void run() {
                                try {
                                    boolean asked = Files.exists(COMMAND);
                                    if (asked) obey(new String(Files.readAllBytes(COMMAND), StandardCharsets.UTF_8).trim().split(" "));
                                    report();
                                    if (asked) Files.delete(COMMAND);
                                } catch (Exception e) {
                                    throw new RuntimeException(e);
                                }
                                pending.set(false);
                            }
                        });
                    }
                } catch (InterruptedException e) {
                    throw new RuntimeException(e);
                }
            }
        }, "DisplayCheck");
        thread.setDaemon(true);
        thread.start();
    }

    private static void obey(String[] words) throws Exception {
        switch (words[0]) {
            case "button": pressSettingsButton(); break;
            case "vsync": CardCrawlGame.mainMenuScreen.optionPanel.vSyncToggle.toggle(); break;
            case "resolution":
                Settings.SAVED_WIDTH = Integer.parseInt(words[1]);
                Settings.SAVED_HEIGHT = Integer.parseInt(words[2]);
                break;
            case "pointer": Gdx.input.setCursorPosition(Integer.parseInt(words[1]), Integer.parseInt(words[2])); break;
            case "display": changeDisplay(Double.parseDouble(words[1]), Double.parseDouble(words[2])); break;
            case "stress": stress(Double.parseDouble(words[1]), Double.parseDouble(words[2])); break;
            case "mouse": standIn("move_mouse").invokeVoid(new Object[]{Double.parseDouble(words[1]), Double.parseDouble(words[2])}); break;
            case "other-app": standIn("other_app").invokeVoid(new Object[]{Integer.parseInt(words[1])}); break;
            case "palette": standIn("palette").invokeVoid(new Object[]{Integer.parseInt(words[1])}); break;
            default: throw new IllegalArgumentException(words[0]);
        }
    }

    private static void pressSettingsButton() throws Exception {
        if (SettingsPage.page == null) throw new IllegalStateException("the mod has no settings page");
        Field elements = ModPanel.class.getDeclaredField("uiElementsUpdate"); // the last public release has no getter
        elements.setAccessible(true);
        for (Object element : (List<?>) elements.get(SettingsPage.page)) {
            if (!(element instanceof ModLabeledButton)) continue;
            Method click = ModLabeledButton.class.getDeclaredMethod("onClick");
            click.setAccessible(true);
            click.invoke(element);
            return;
        }
        throw new IllegalStateException("the settings page has no button");
    }

    private static Function standIn(String function) {
        return NativeLibrary.getInstance(STAND_IN_DESKTOP).getFunction("stand_in_" + function);
    }

    private static void setMainDisplay(double width, double height) {
        standIn("main_display").invokeVoid(new Object[]{width, height});
    }

    private static volatile boolean displayChanges = false;

    private abstract static class DisplayChanges extends Thread {
        abstract void change() throws InterruptedException;

        @Override
        public void run() {
            try {
                change();
            } catch (InterruptedException e) {
                throw new RuntimeException(e);
            }
            displayChanges = false;
        }

        void begin() {
            displayChanges = true;
            start();
        }
    }

    private static final DispatchFunction MOVE_WINDOW = new DispatchFunction() {
        @Override
        public void invoke(Pointer context) {
            msgVoid(gameWindow(), "setFrameOrigin:", new NSPoint.ByValue(300, 200));
        }
    };

    private static void changeDisplay(final double width, final double height) {
        new DisplayChanges() {
            @Override
            void change() throws InterruptedException {
                setMainDisplay(width, height);
                Thread.sleep(1000); // between the second and the last fit of DisplayFit
                dispatchMainAndWait(MOVE_WINDOW);
            }
        }.begin();
    }

    /** Changes the display again and again, while the game reads its picture in every frame: a program that does both at once crashes. */
    private static void stress(final double width, final double height) {
        new DisplayChanges() {
            @Override
            void change() throws InterruptedException {
                for (int i = 100; i > 0; i--) {
                    setMainDisplay(width - i % 2 * 300, height - i % 2 * 100);
                    Thread.sleep(200); // long enough for the mod to notice the change and to fit the window
                }
            }
        }.begin();
        Gdx.app.postRunnable(new Runnable() {
            @Override
            public void run() {
                GL11.glReadPixels(0, 0, 1, 1, GL11.GL_RGBA, GL11.GL_UNSIGNED_BYTE, BufferUtils.createByteBuffer(4));
                if (displayChanges) Gdx.app.postRunnable(this);
            }
        });
    }

    private static volatile String windowState = "none";
    private static final DispatchFunction LOOK_AT_WINDOW = new DispatchFunction() {
        @Override
        public void invoke(Pointer context) {
            Pointer window = gameWindow();
            if (window == null) return;
            long managedInCycleWithFullscreen = 1 << 2 | 1 << 5 | 1 << 8;
            boolean stays = (msgLong(window, "collectionBehavior") & managedInCycleWithFullscreen) == managedInCycleWithFullscreen;
            boolean black = msgBool(msg(window, "backgroundColor"), "isEqual:", msg(cls("NSColor"), "blackColor"));
            windowState = (stays ? "stays" : "not") + " in Mission Control, " + (black ? "black" : "other") + " background";
        }
    };

    private static Pointer gameWindow() {
        return GameWindow.find(msg(cls("NSApplication"), "sharedApplication"));
    }

    private static void report() throws Exception {
        int width = Gdx.graphics.getWidth(), height = Gdx.graphics.getHeight();
        IntBuffer viewport = BufferUtils.createIntBuffer(16);
        GL11.glGetInteger(GL11.GL_VIEWPORT, viewport);
        ByteBuffer pixel = BufferUtils.createByteBuffer(4);
        GL11.glClearColor(0, 1, 0, 1);
        GL11.glClear(GL11.GL_COLOR_BUFFER_BIT);
        GL11.glReadPixels(width - 1, height - 1, 1, 1, GL11.GL_RGBA, GL11.GL_UNSIGNED_BYTE, pixel);
        dispatchMainAndWait(LOOK_AT_WINDOW);
        MainMenuScreen menu = CardCrawlGame.mainMenuScreen; // null while the game loads

        String state = "picture: " + width + "x" + height + " drawn in " + viewport.get(2) + "x" + viewport.get(3)
                + ", last pixel " + ((pixel.get(1) & 255) == 255 ? "drawn" : "missing") + "\n"
                + "mouse: " + Gdx.input.getX() + " " + Gdx.input.getY() + "\n"
                + "window: " + windowState + "\n"
                + "display: " + (displayChanges ? "changing" : "unchanged") + "\n"
                + (menu == null ? "" : "switches: fullscreen " + menu.optionPanel.fsToggle.enabled
                        + ", borderless " + menu.optionPanel.wfsToggle.enabled
                        + ", resolutions " + menu.optionPanel.resoDropdown.rows.size() + "\n")
                + (STAND_IN_DESKTOP == null ? "" : standInState());
        Files.write(Paths.get("state.new"), state.getBytes(StandardCharsets.UTF_8));
        Files.move(Paths.get("state.new"), Paths.get("state"), StandardCopyOption.ATOMIC_MOVE);
    }

    private static String standInState() {
        Object[] none = {};
        boolean visible = (standIn("pointer_visible").invokeInt(none) & 0xFF) != 0;
        return "focus: level " + standIn("window_level").invokeInt(none) + ", pointer " + (visible ? "visible" : "hidden") + "\n"
                + "pointer: " + Math.round(standIn("mouse_x").invokeDouble(none)) + " " + Math.round(standIn("mouse_y").invokeDouble(none)) + "\n";
    }
}
