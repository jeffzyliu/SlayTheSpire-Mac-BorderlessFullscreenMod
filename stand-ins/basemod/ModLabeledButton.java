package basemod;

import com.badlogic.gdx.graphics.g2d.SpriteBatch;
import java.util.function.Consumer;

/** BaseMod has this class, but not yet in its last release on GitHub. */
public class ModLabeledButton implements IUIElement {
    public ModLabeledButton(String label, float x, float y, ModPanel panel, Consumer<ModLabeledButton> click) {
    }

    @Override
    public void render(SpriteBatch batch) {
    }

    @Override
    public void update() {
    }

    @Override
    public int renderLayer() {
        return 0;
    }

    @Override
    public int updateOrder() {
        return 0;
    }
}
