# Snowfall

Snow for your Mac. It falls across the screen and settles on your windows.

- Snow collects on the top edge of every visible window and at the bottom of the screen.
- It has inertia: drag a window sideways and the snow slides the other way, pull hard and it slides off the edge. Shake the window and whole chunks break off, fall and settle on whatever is below.
- Move the mouse through the snow to roll up a snowball. It grows as it rolls and bursts into loose snow when it falls.
- Two pixel snowmen keep the bottom of the screen clear. They have ten ways to do it: shovel, broom, leaf blower, snow blower, belly slide, eating it all and spitting it out, and more.
- They fool around: they roll snowballs and throw them at each other. A small one hits the face, a big one buries the other. Some take revenge, some cry, and in the end they make up.
- What one does reaches the others. They push big heaps together, dig each other out and hold the ladder, or shake it until someone falls. Snow dumped from a window buries whoever stands below, and he throws a snowball back up. The leaf blower and the belly slider sweep others away.
- When a window carries too much snow, a climber comes in from the side. Several full windows get one each, all at the same time. Each goes up by ladder, rope, plungers, jetpack, balloon, trampoline or cannon, clears the window, and comes down by umbrella or jumps into a pile of snow the other two push together for him.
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
| `Snow.swift` | Simulation: flakes, drifts, chunks, window edges, snowballs, self-test |
| `Snowmen.swift` | What the snowmen do, with its own self-test |
| `SnowmanLayer.swift` | Pixel art and animations |
| `main.swift` | Transparent window, Metal rendering, menu |

The app only reads the position and size of windows, never their titles or contents, and the position of the mouse. It needs no permissions.
