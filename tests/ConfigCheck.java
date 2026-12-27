package borderlessfs;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/** What the button of the mod settings does to info.displayconfig, in the working directory. Arguments: WIDTH HEIGHT of the display. */
public class ConfigCheck {
    public static void main(String[] args) {
        int status = 1;
        try {
            check(args);
            status = 0;
        } catch (Throwable t) {
            t.printStackTrace();
        }
        System.exit(status); // LWJGL starts a thread that would keep this program running
    }

    private static void check(String[] args) throws Exception {
        if (DisplayConfig.isBorderless()) throw new AssertionError("borderless without a file");
        for (String before : new String[]{"1280\n720\n60\nfalse\nfalse\ntrue\n", "800\n600\n60\ntrue\nfalse\ntrue\n"}) {
            Files.write(Paths.get("info.displayconfig"), before.getBytes(StandardCharsets.UTF_8));
            if (DisplayConfig.isBorderless()) throw new AssertionError("borderless: " + before);
            DisplayConfig.setBorderless();
            String after = new String(Files.readAllBytes(Paths.get("info.displayconfig")), StandardCharsets.UTF_8);
            String wanted = args[0] + "\n" + args[1] + "\n60\nfalse\ntrue\ntrue\n";
            if (!after.equals(wanted)) throw new AssertionError("saved: " + after);
            if (!DisplayConfig.isBorderless()) throw new AssertionError("not borderless: " + after);
        }
    }
}
