<p align="center"><img src="assets/snowman.gif" width="192" alt="A pixel snowman waves and drinks cocoa"></p>

<h1 align="center">Snowfall</h1>

<p align="center">
  <b>Snow for your Mac.</b><br>
  It falls across the screen and settles on your windows.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Swift-AppKit%20%2B%20Metal-57606a?style=flat-square&logo=swift&logoColor=white&labelColor=24292f" alt="Swift, AppKit and Metal">
  <img src="https://img.shields.io/badge/platform-macOS-57606a?style=flat-square&labelColor=24292f" alt="Platform: macOS">
  <img src="https://img.shields.io/badge/permissions-none-57606a?style=flat-square&labelColor=24292f" alt="Permissions: none">
</p>

<p align="center"><img src="assets/demo.gif" width="900" alt="Snowfall's simulation with two windows: one snowman is shot up out of a cannon, one climbs a ladder, both clear the snow and float down with umbrellas while the two below throw a snowball"></p>

> [!NOTE]
> The app only reads the position and size of windows, never their titles or contents, and the position of the mouse. It needs no permissions.

## Features

<img align="right" src="assets/snowman-fight.gif" width="176" alt="A snowman throws a snowball and laughs">

- Snow collects on the top edge of every visible window and at the bottom of the screen.
- It has inertia: drag a window sideways and the snow slides the other way, pull hard and it slides off the edge. Shake the window and whole chunks break off, fall and settle on whatever is below.
- Move the mouse through the snow to roll up a snowball. It grows as it rolls and bursts into loose snow when it falls.
- Two pixel snowmen keep the bottom of the screen clear. They have ten ways to do it: shovel, broom, leaf blower, snow blower, belly slide, eating it all and spitting it out, and more.
- They fool around: they roll snowballs and throw them at each other. A small one hits the face, a big one buries the other. Some take revenge, some cry, and in the end they make up.
- What one does reaches the others. They push big heaps together, dig each other out and hold the ladder, or shake it until someone falls. Snow dumped from a window buries whoever stands below, and he throws a snowball back up. The leaf blower and the belly slider sweep others away.

<img align="right" src="assets/snowman-jetpack.gif" width="176" alt="A snowman flies with a jetpack">

- When a window carries too much snow, a climber comes in from the side. Several full windows get one each, all at the same time. Each goes up by ladder, rope, plungers, jetpack, balloon, trampoline or cannon, clears the window, and comes down by umbrella or jumps into a pile of snow the other two push together for him.
- Close a window and its snow falls down in pieces. Minimized windows keep theirs.
- Clicks go straight through the snow.
- No snow over full-screen apps.

Use the snowflake in the menu bar to change the intensity or quit.

## Download

Get the `.dmg` from the [latest release](https://github.com/Pelletz/Snowfall/releases/latest). It is built for macOS 11 or newer, on Apple Silicon and Intel.

1. Open the `.dmg` and drag Snowfall onto Applications.
2. Snowfall is not signed with an Apple Developer ID, so macOS blocks the first start. Open it once, then click **Open Anyway** in **System Settings → Privacy & Security**.

## Files

| File | Contents |
|---|---|
| `Snow.swift` | Simulation: flakes, drifts, chunks, window edges, snowballs, self-test |
| `Snowmen.swift` | What the snowmen do, with its own self-test |
| `SnowmanLayer.swift` | Pixel art and animations |
| `main.swift` | Transparent window, Metal rendering, menu |

## Build

<img align="right" src="assets/snowman-at-work.gif" width="176" alt="A snowman shovels snow">

**Requirements**

- macOS
- The Xcode Command Line Tools (`xcode-select --install`)

**Build and run**

```bash
./build.sh
open Snowfall.app
```

`build.sh` also runs the simulation's self-test. `release.sh` makes the `.dmg`.
