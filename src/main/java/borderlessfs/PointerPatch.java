package borderlessfs;

import com.badlogic.gdx.backends.lwjgl.LwjglInput;
import com.evacipated.cardcrawl.modthespire.lib.SpirePatch;
import com.evacipated.cardcrawl.modthespire.lib.SpirePostfixPatch;

@SpirePatch(clz = LwjglInput.class, method = "setCursorPosition")
public class PointerPatch {
    @SpirePostfixPatch
    public static void afterwards(LwjglInput input, int x, int y) {
        DisplayFit.placePointer(x, y);
    }
}
