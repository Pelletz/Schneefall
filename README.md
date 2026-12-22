# Snowfall

Snow for your Mac. It falls across the screen and settles on your windows.

- Snow collects on the top edge of every visible window and at the bottom of the screen.
- It has inertia: drag a window sideways and the snow slides the other way, pull hard and it slides off the edge. Shake the window and whole chunks break off, fall and settle on whatever is below.
- Snow lies on the Dock too.
- Move the mouse through the snow to roll up a snowball. It grows as it rolls and bursts into loose snow when it falls.
- Two pixel snowmen push the snow at the bottom of the screen over its sides, so it never gets deep. When there is nothing to do they dance, juggle, wave or take a nap.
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
| `Snow.swift` | Simulation: flakes, drifts, chunks, window edges, snowballs, snowmen, self-test |
| `SnowmanLayer.swift` | Drawing of the snowmen |
| `main.swift` | Transparent window, Metal rendering, menu |

The app only reads the position and size of windows, never their titles or contents, and the position of the mouse. It needs no permissions.
