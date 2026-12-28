package borderlessfs;

import com.badlogic.gdx.Gdx;
import com.evacipated.cardcrawl.modthespire.lib.SpireInitializer;
import com.sun.jna.Function;
import com.sun.jna.NativeLibrary;
import org.lwjgl.BufferUtils;
import org.lwjgl.opengl.GL11;

import java.nio.ByteBuffer;
import java.nio.IntBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.nio.file.StandardCopyOption;

/**
 * A mod for verify.sh, which talks to it with files in the working directory. "fit WIDTH HEIGHT" in the file command: as if the main
 * display had that size now. "pointer X Y": move the pointer as the game does for a controller. The file state says what the game sees.
 * If the game runs on a stand-in for the desktop, "other-app 1|0", "palette 1|0" and "mouse X Y" act on that, and state shows it too.
 */
@SpireInitializer
public class DisplayCheck {
    private static final String STAND_IN_DESKTOP = System.getProperty("standInDesktop");

    public static void initialize() {
        Thread thread = new Thread(new Runnable() {
            @Override
            public void run() {
                try {
                    while (true) {
                        Thread.sleep(100);
                        if (Gdx.app != null) Gdx.app.postRunnable(new Runnable() {
                            @Override
                            public void run() {
                                try {
                                    obey();
                                    report();
                                } catch (Exception e) {
                                    throw new RuntimeException(e);
                                }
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

    private static void obey() throws Exception {
        Path file = Paths.get("command");
        if (!Files.exists(file)) return;
        String[] words = new String(Files.readAllBytes(file), StandardCharsets.UTF_8).trim().split(" ");
        Files.delete(file);
        if (words[0].equals("fit")) DisplayFit.fitTo(Integer.parseInt(words[1]), Integer.parseInt(words[2]));
        else if (words[0].equals("stress")) stress(Integer.parseInt(words[1]), Integer.parseInt(words[2]));
        else if (words[0].equals("pointer")) Gdx.input.setCursorPosition(Integer.parseInt(words[1]), Integer.parseInt(words[2]));
        else if (words[0].equals("other-app")) standIn("other_app").invokeVoid(new Object[]{Integer.parseInt(words[1])});
        else if (words[0].equals("palette")) standIn("palette").invokeVoid(new Object[]{Integer.parseInt(words[1])});
        else if (words[0].equals("mouse")) standIn("move_mouse").invokeVoid(new Object[]{Double.parseDouble(words[1]), Double.parseDouble(words[2])});
        else throw new IllegalArgumentException(words[0]);
    }

    private static Function standIn(String function) {
        return NativeLibrary.getInstance(STAND_IN_DESKTOP).getFunction("stand_in_" + function);
    }

    private static String standInState() {
        Object[] none = {};
        boolean visible = (standIn("pointer_visible").invokeInt(none) & 0xFF) != 0;
        return "level " + standIn("window_level").invokeInt(none) + ", pointer " + (visible ? "visible" : "hidden") + "\n"
                + Math.round(standIn("mouse_x").invokeDouble(none)) + " " + Math.round(standIn("mouse_y").invokeDouble(none)) + "\n";
    }

    /** Changes the display again and again, while the game reads its picture in every frame: a program that does both at once crashes. */
    private static void stress(final int width, final int height) {
        final int changes = 100;
        final long end = System.currentTimeMillis() + changes * 150;
        Gdx.app.postRunnable(new Runnable() {
            @Override
            public void run() {
                GL11.glReadPixels(0, 0, 1, 1, GL11.GL_RGBA, GL11.GL_UNSIGNED_BYTE, BufferUtils.createByteBuffer(4));
                if (System.currentTimeMillis() < end) Gdx.app.postRunnable(this);
            }
        });
        new Thread(new Runnable() {
            @Override
            public void run() {
                try {
                    for (int i = changes; i > 0; i--) {
                        DisplayFit.fitTo(width - i % 2 * 300, height - i % 2 * 100);
                        Thread.sleep(150);
                    }
                } catch (InterruptedException e) {
                    throw new RuntimeException(e);
                }
            }
        }, "DisplayCheck stress").start();
    }

    private static void report() throws Exception {
        int width = Gdx.graphics.getWidth(), height = Gdx.graphics.getHeight();
        IntBuffer viewport = BufferUtils.createIntBuffer(16);
        GL11.glGetInteger(GL11.GL_VIEWPORT, viewport);
        ByteBuffer pixel = BufferUtils.createByteBuffer(4);
        GL11.glClearColor(0, 1, 0, 1);
        GL11.glClear(GL11.GL_COLOR_BUFFER_BIT);
        GL11.glReadPixels(width - 1, height - 1, 1, 1, GL11.GL_RGBA, GL11.GL_UNSIGNED_BYTE, pixel);
        String state = width + "x" + height + " drawn in " + viewport.get(2) + "x" + viewport.get(3)
                + ", last pixel " + ((pixel.get(1) & 255) == 255 ? "drawn" : "missing")
                + "\n" + Gdx.input.getX() + " " + Gdx.input.getY() + "\n"
                + (STAND_IN_DESKTOP == null ? "" : standInState());
        Files.write(Paths.get("state.new"), state.getBytes(StandardCharsets.UTF_8));
        Files.move(Paths.get("state.new"), Paths.get("state"), StandardCopyOption.ATOMIC_MOVE);
    }
}
