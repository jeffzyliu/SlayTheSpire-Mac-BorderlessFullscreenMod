package borderlessfs;

import com.badlogic.gdx.backends.lwjgl.LwjglNativesLoader;
import org.lwjgl.opengl.Display;
import org.lwjgl.opengl.DisplayMode;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.List;

/**
 * info.displayconfig, which the game reads from its working directory (Contents/Resources of the app) when it starts.
 * Lines: width, height, fps limit, fullscreen, borderless windowed, vsync.
 */
final class DisplayConfig {
    private static final Path FILE = Paths.get("info.displayconfig");

    private DisplayConfig() {}

    static boolean isBorderless() throws IOException {
        // on the first start of the game there is no file yet
        return Files.exists(FILE) && isBorderless(read());
    }

    /** Saves borderless windowed at the size of the main display. Returns the size, such as "1920x1080". */
    static String setBorderless() throws IOException {
        // the game loads LWJGL only after the mods; a second call does nothing
        LwjglNativesLoader.load();
        DisplayMode desktop = Display.getDesktopDisplayMode();
        String width = String.valueOf(desktop.getWidth());
        String height = String.valueOf(desktop.getHeight());
        List<String> lines = read();
        if (!isBorderless(lines) || !lines.get(0).trim().equals(width) || !lines.get(1).trim().equals(height)) {
            lines.set(0, width);
            lines.set(1, height);
            lines.set(3, "false");
            lines.set(4, "true");
            Files.write(FILE, lines, StandardCharsets.UTF_8);
        }
        return width + "x" + height;
    }

    private static boolean isBorderless(List<String> lines) {
        return lines.get(3).trim().equals("false") && lines.get(4).trim().equals("true");
    }

    private static List<String> read() throws IOException {
        List<String> lines = Files.readAllLines(FILE, StandardCharsets.UTF_8);
        if (lines.size() < 6) throw new IOException("unexpected " + FILE);
        return lines;
    }
}
