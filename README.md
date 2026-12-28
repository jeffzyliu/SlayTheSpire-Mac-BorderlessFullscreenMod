# BorderlessFullscreen Slay The Spire Mod

This is a ModTheSpire-based mod for Slay the Spire to fix borderless fullscreen behavior on Mac. Standard fullscreen on Mac works, but it takes over the entire display and does not allow for other windows to be visible on different desktops. It also blocks out all other displays if the user is using multiple displays. Borderless windowed behavior works much better, except for the fact that the menu bar is still overlaid on top of the game window, and cursor hiding behavior is inconsistent.

![](./docs/menubar-mouseshowing.jpg)

BorderlessFullscreen fixes this behavior, correctly hiding the menu bar whenever the game window is focused, and adding new mouse hiding behavior. Spotlight and similar palettes still open above the game. In borderless windowed mode it also fits the game to your main display: at each start it sets the resolution of that display, so you can switch between displays without changing the graphics settings. When the main display changes while you play, for example because you unplug a monitor, the game moves to the new one. It keeps the resolution it started with until the next start: the whole picture is scaled, with black bars where the display has another shape. A mod config button turns borderless windowed mode on.

![](./docs/mod-settings.png)

This mod is not yet released to the steam workshop.

The mod is made for the normal Intel version of the game. In an app built with [SlayTheSpire-AppleSilicon](https://github.com/jeffzyliu/SlayTheSpire-AppleSilicon), which has its own fixes for the window and the mouse, it only fits the game to the display.

The Intel version itself sometimes crashes while it opens its window, before the main menu, with or without this mod: start it again.

## Installation

This mod requires ModTheSpire and BaseMod installed, which can be found in the steam workshop.

Download the newest release. Place `BorderlessFullscreen.jar` into the `Contents/Resources/mods` folder within `SlayTheSpire.app` in your steam apps directory. Check the mod checkbox when launching the game with mods, and it is active.

## Building

To build this mod yourself, you need maven and a JDK, 9 or newer. You do not need the game:

```
./get-libs.sh
mvn package
```

`get-libs.sh` downloads the libraries that the game uses and BaseMod into `lib`. The mod is built into `target/BorderlessFullscreen.jar`. Its contents are the same as with the jars of the game.

To check the mod, run `./verify.sh`. It builds the mod, starts the game with it in a temporary copy, without Steam and without your saves, and checks the window, the mouse and the saved resolution from outside. The game runs on a stand-in for the desktop, so you can go on using the Mac. The top of the script says what it needs.

GitHub runs `tests/ci.sh` for every change. It needs no game: it builds the mod, and lets it handle a plain LWJGL window.

## Design notes

The mod uses a similar method to Wine's borderless windowed mode for running Windows games on mac. We do this by calling `setLevel` to `NSStatusWindowLevel + 1` (26) to put the game window screen "above" the menu bar in z index. This only runs in borderless windowed mode, and only while the window has the keyboard focus: a palette like Spotlight takes the keyboard, and the window goes back to the normal level below it.

Next, it messages `setCollectionBehavior` with `(1<<2) | (1<<5) | (1<<8)` like Wine does. These stand for Managed, ParticipatesInCycle, and FullScreenAuxiliary, respectively. These flags enable certain behaviors like appearing in Mission Control. This only runs in borderless windowed mode.

When the game opens its window, the mod gives it the focus, and in borderless windowed mode moves it to the main display.

Finally, it checks the location of the mouse, and enforces mouse hiding if the game window is focused and the mouse position is on the game window. This runs in borderless windowed mode and in a window with a frame, but not in fullscreen: macOS makes that window itself, and the mod leaves it alone.

The game takes its layout from the resolution it starts with, so a new display cannot change that resolution. Instead the mod fixes the size of the OpenGL picture, stops LWJGL from reporting a new window size to the game, fills the new display with the window, and puts the view with the picture in the middle of it. The bounds of the view convert the mouse position.

A loop checks the window, the mouse and the size of the main display every 50ms. The level is only set when it has to change, and the collection behavior, the position and the focus once for each new window. After a change of the main display the window is fitted three times within two seconds, because macOS also moves windows then.
