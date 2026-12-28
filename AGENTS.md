# AGENTS.md

## Build and install

- Build dependencies are the jars in `lib/`, which `./get-libs.sh` makes from public downloads: `desktop-1.0.jar` holds the libraries that the game contains, not the game, and `BaseMod.jar` is its last release on GitHub. The pom references them as system-scope dependencies and does not bundle them. `lib/` is gitignored. The jars of a real game and of the workshop work there too, and give the same mod.
- `mvn -q package` produces `target/BorderlessFullscreen.jar` (JNA is not bundled; the mod uses the copy inside the game jar).
- Install by copying the jar into `~/Library/Application Support/Steam/steamapps/common/SlayTheSpire/SlayTheSpire.app/Contents/Resources/mods/`, then restart the game. `./verify.sh [GAME.app]` is the test: run it after every change, without `--real`. The game then runs on a stand-in for the desktop, which leaves the focus and the mouse alone. Its header has the details. Exit 2, a crash of the stock game at its start, is not a passed check: run it again, and if it comes twice in a row, look for the cause in the mod. `tests/ci.sh` is what GitHub runs, without the game; when the mod or `tests/DisplayCheck.java` uses a class that the public downloads lack, or a new member of one, add it to `stand-ins/`.
- Source level is Java 8 (`maven.compiler.release` 8) because the game ships a Java 8 JRE. No lambdas needed, but keep to Java 8 APIs.
- `src/main/java/com/evacipated/` holds compile-only stubs of ModTheSpire's annotations; the jar excludes them and ModTheSpire supplies the real ones.

## Tests on the real desktop

Tests on the real desktop (`./verify.sh --real`) are not part of any routine: not after a change, before a release or after a macOS update. Run one only to answer a specific question that the stand-in cannot. First tell the user the question, the command and how long it takes the screen, and wait for their yes. Each yes covers that one run; a repeat needs a new one. Such questions are whether macOS gives the game the focus, and whether it shows its own pointer over the game.

The window test of `tests/ci.sh` (`WINDOW=1`) also uses the real desktop. It is for GitHub, not for the user's Mac.

## Architecture

macOS-only ModTheSpire mod that gives Slay the Spire borderless fullscreen by driving AppKit directly through JNA (no native code of our own).

- `SettingsPanel` registers a BaseMod mod-settings entry (the mod depends on BaseMod). Its button presses the game's own switch for borderless, and then saves the size of the main display: with `DisplayConfig.setBorderless()`, and in the game's own copy, which the game writes over the file later.
- `DisplayConfig` reads and writes `info.displayconfig` in the running app's working directory.
- `ObjC` is a minimal Objective-C runtime bridge: `msg*` helpers wrap `objc_msgSend`, and `dispatchMain` runs a callback on the Cocoa main thread. The only struct that a message returns is `msgPoint` (16-byte `NSPoint`, plain `objc_msgSend`; a struct over 16 bytes would need `objc_msgSend_stret` on x86_64, so sizes come from C functions).
- `BorderlessFullscreen` (`@SpireInitializer`) runs before the game reads its settings. If the game is set to borderless windowed, it saves the size of the main display; then it starts `GameWindow`.
- `GameWindow` schedules `tick()` on the main thread every `POLL_MS`. It finds the LWJGL window (`MacOSXKeyableWindow`) and handles its level, position, focus and pointer. It leaves all of that alone if the window has the method `coverScreenWhileFocused`: the LWJGL of the SlayTheSpire-AppleSilicon project then does it itself.
- `DisplayFit` watches the main display in borderless windowed mode, in every app, and scales the running game to a new one. `PointerPatch` corrects where LWJGL then puts the pointer for a controller.

## Design notes

- The approach mirrors Wine's macOS driver (`dlls/winemac.drv/cocoa_window.m` and `cocoa_app.m`): raise the window level instead of hiding the menu bar.
- Do not use `NSApplication setPresentationOptions:`. It hides the menu bar on all displays, and adding `DisableMenuBarTransitions` (bit 10) makes macOS silently ignore the call. An invalid combination throws an NSException through JNA and aborts the JVM.
- Windows above normal level vanish from Mission Control unless `GameWindow.BEHAVIOR` is set as their collection behavior, so each new window gets that before its level is raised.
- The game never grabs the mouse. It sets a 1x1 transparent native cursor once and draws its own. LWJGL only applies that cursor on mouse-entered events, which don't fire on launch or on re-activation, hence the native hide.
- Test `isKeyWindow`, not `NSApp isActive`: Spotlight and similar palettes take the keyboard while the game stays the active app, and they open below level 26.
- `NSCursor hide`/`unhide` are counted, so they go through `hideCursor()`, which only calls on a state change. Any early exit from `tick()` must call `hideCursor(false)`.
- All AppKit calls must run on the main thread. Keep the callbacks `TICK` and `FIT` in static fields, or JNA garbage-collects them.
