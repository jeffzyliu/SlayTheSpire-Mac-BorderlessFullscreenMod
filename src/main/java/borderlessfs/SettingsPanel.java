package borderlessfs;

import basemod.BaseMod;
import basemod.ModLabel;
import basemod.ModLabeledButton;
import basemod.ModPanel;
import basemod.interfaces.PostInitializeSubscriber;
import com.badlogic.gdx.graphics.Pixmap;
import com.badlogic.gdx.graphics.Texture;

/**
 * Mod settings entry with one button that switches the game to borderless windowed mode at the desktop
 * resolution. Takes effect on the next launch.
 */
public class SettingsPanel implements PostInitializeSubscriber {

    private static String status = "";

    @Override
    public void receivePostInitialize() {
        Pixmap pixmap = new Pixmap(32, 32, Pixmap.Format.RGBA8888);
        pixmap.setColor(0.3f, 0.5f, 0.8f, 1f);
        pixmap.fill();
        Texture badge = new Texture(pixmap);
        pixmap.dispose();

        ModPanel panel = new ModPanel();
        // BaseMod elements multiply x and y by Settings.scale themselves, so pass 1920x1080 design units.
        // The button sizes itself to its constructor label, so results go in a separate label.
        panel.addUIElement(new ModLabeledButton("Set borderless windowed at desktop resolution",
                350f, 650f, panel, button -> status = apply()));
        panel.addUIElement(new ModLabel("", 350f, 580f, panel, label -> label.text = status));
        BaseMod.registerModBadge(badge, "Borderless Fullscreen (macOS)", "jeffzyliu",
                "Window level and cursor handling for borderless fullscreen on macOS.", panel);
    }

    private static String apply() {
        try {
            return "Saved " + DisplayConfig.setBorderless() + " borderless windowed; restart the game";
        } catch (Exception e) {
            return "Failed: " + e;
        }
    }
}
