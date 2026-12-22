# Snowfall

Snow for your Mac. It falls across the screen and settles on your windows.

- Snow collects on the top edge of every visible window and at the bottom of the screen.
- It moves along when you drag a window. Shake the window and whole chunks break off, fall and settle on whatever is below.
- Push snow aside with the mouse, even over the edge of a window.
- Close a window and its snow falls down in pieces. Minimized windows keep theirs.
- Clicks go straight through the snow.
- No snow over full-screen apps.

Use the snowflake in the menu bar to change the intensity or quit.

## Build

Needs macOS and the Xcode Command Line Tools (`xcode-select --install`).

```bash
./build.sh
open Snowfall.app
```

`build.sh` also runs the simulation's self-test.

## Files

| File | Contents |
|---|---|
| `Snow.swift` | Simulation: flakes, drifts, chunks, window edges, mouse, self-test |
| `main.swift` | Transparent window, Metal rendering, menu |

The app only reads the position and size of windows, never their titles or contents, and the position of the mouse. It needs no permissions.
