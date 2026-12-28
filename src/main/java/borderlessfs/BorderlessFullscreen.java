package borderlessfs;

import basemod.BaseMod;
import com.evacipated.cardcrawl.modthespire.lib.SpireInitializer;
import com.sun.jna.Platform;
import org.lwjgl.opengl.DisplayMode;

/**
 * Borderless fullscreen for Slay the Spire on macOS, in two parts: before the game starts, the size it has saved becomes that of
 * the main display; then GameWindow keeps the window above the menu bar and the Dock while it has the keyboard focus.
 */
@SpireInitializer
public class BorderlessFullscreen {

    public static void initialize() {
        if (!Platform.isMac()) {
            System.out.println("[BorderlessFullscreen] Not macOS; doing nothing.");
            return;
        }
        BaseMod.subscribe(new SettingsPanel());
        GameWindow.start(fitBorderlessToDisplay());
        System.out.println("[BorderlessFullscreen] Started.");
    }

    /**
     * ModTheSpire calls the mods before the game reads its settings. The saved size is that of the display the game last ran
     * on; with any other size the game opens a framed window instead of a borderless one.
     */
    private static boolean fitBorderlessToDisplay() {
        boolean isBorderless = false;
        try {
            isBorderless = DisplayConfig.isBorderless();
            if (isBorderless) {
                DisplayMode size = DisplayConfig.setBorderless();
                System.out.println("[BorderlessFullscreen] Borderless at " + size.getWidth() + "x" + size.getHeight() + ".");
            }
        } catch (Throwable t) { // also errors of the native library: the game can start without this
            System.err.println("[BorderlessFullscreen] Could not fit the window to the display: " + t);
        }
        return isBorderless;
    }
}
