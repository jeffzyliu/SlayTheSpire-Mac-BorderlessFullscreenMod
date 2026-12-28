package borderlessfs;

import org.lwjgl.BufferUtils;
import org.lwjgl.input.Cursor;
import org.lwjgl.input.Mouse;
import org.lwjgl.opengl.Display;

/** Opens a borderless window as the game does, with an invisible pointer, and lets the mod handle it. For tests/ci.sh. */
public class WindowCheck {
    public static void main(String[] args) throws Exception {
        com.badlogic.gdx.backends.lwjgl.LwjglNativesLoader.load();
        System.setProperty("org.lwjgl.opengl.Window.undecorated", "true");
        Display.setDisplayMode(Display.getDesktopDisplayMode());
        Display.create();
        Mouse.setNativeCursor(new Cursor(1, 1, 0, 0, 1, BufferUtils.createIntBuffer(1), null));
        GameWindow.start(true);
        while (true) {
            Display.update();
            Display.sync(60);
        }
    }
}
