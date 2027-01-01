# Particle Life Wallpaper

Tiny colored creatures that build themselves on your desktop, behind your icons. They react to your mouse.

![preview](docs/preview.gif)

Nobody designed these shapes. Every color just likes or dislikes every other color, and the rest happens by itself.

## Get it
| | |
|---|---|
| **Windows 11** | [Download](https://github.com/lesterbark/particle-life-wallpaper/releases/latest/download/particle-wallpaper.exe), then see [Quick start](#quick-start) |
| **Mac with an Apple chip** | [Download](https://github.com/lesterbark/particle-life-wallpaper/releases/latest/download/Particle-Wallpaper-Mac.zip), then follow the [step-by-step instructions](mac/README.md) |

Most of this page is about the Windows version. The Mac one has the same menu, settings and save slots.

## Quick start
1. Download [`particle-wallpaper.exe`](https://github.com/lesterbark/particle-life-wallpaper/releases/latest/download/particle-wallpaper.exe). Put it in a folder of its own, because it
   keeps its settings next to itself.
2. Run it. There's no installer.
3. Press **Win+D** to see your desktop, and move the mouse around.

Windows may say "Windows protected your PC" because the file isn't signed: click **More info**, then **Run anyway**.

**What you need:** Windows 11 24H2 or newer, and a processor with AVX2 (Intel Core since 2013, AMD Ryzen, and most others
since 2015). Any graphics chip with DirectX 11 is enough, including built-in ones. It tells you if your PC can't run it.
It runs on the main monitor.

**Start it with Windows:** right-click the tray icon (by the clock, maybe behind the **^** arrow) and turn on
**Start with Windows**. It's off until you do. If you move the exe later, turn it off and on again.

**Remove it:** turn **Start with Windows** off, pick **Exit**, and delete the folder.

## Mouse
These work on the empty desktop:

| | |
|---|---|
| Move | pushes and drags particles |
| Hold the left button | gravity: pulls them in |
| Let go | a burst |
| Left-click the tray icon | restarts the particles from random places |

## Tray menu
Right-click the tray icon:

| | |
|---|---|
| Restart particles | scatters them to random places. The rules stay the same |
| Rules: drift slowly | the rules change little by little, so it never repeats |
| Rules: new rules every few minutes | new random rules every 3 minutes, or as often as you set |
| Rules: random | new random rules, which then stay. Click again for others |
| Rules: custom | fixed rules that you can edit in the settings window (default) |
| Load slot | brings back something you saved. Slot 1 is always the rules you start with. A check mark shows the one that is on screen, until you change something |
| Save to slot | keeps what's on screen, in slots 2 to 5. Slot 1 is locked |
| Membranes | glowing outlines around groups (picture below) |
| Smooth motion | off = 30 frames a second instead of 60, for a bit over half the graphics load |
| Mixed sizes | particles come in four sizes |
| Dim lone particles | particles on their own are darker |
| Settings... | opens the settings window |
| Pause | freezes it |
| Start with Windows | starts it when you sign in |

With **Membranes** and **Mixed sizes** on:

![membranes](docs/membranes.png)

## Settings window
The desktop changes while you drag, and everything is saved when you let go. Double-click a slider to reset it.

![settings](docs/settings.png)

**Save slots** are at the bottom of every page. Pick a number, then **Save to slot**. That keeps everything: the rules
on screen, sliders, colors and switches. **Load slot** brings it back. A dot marks slots in use, and replacing one takes a
second click. Random rules aren't kept until you save them. Each slot is a file next to the exe (`save slot 1.ini`), so you can send your favorite universe to a
friend. Slot 1 is locked, so there's always a way back to the original.

**Open settings file** shows the same settings as text.

**Particles**

| | |
|---|---|
| Particle count | auto = picks for your screen. Twice as many costs about four times the CPU. Restarts the particles |
| Number of colors | 1 to 8. Restarts the particles |
| Particle size | |
| Simulation speed | |
| Momentum | low = they stop as soon as nothing pushes them, high = they keep gliding |
| Interaction range | how far particles sense each other. Long costs more CPU |
| Minimum spacing | how close they get before they push apart |
| Interaction strength | how strongly the rules act |
| Crowding limit | attraction fades where it's more crowded than this. Higher = denser groups |
| Crowding falloff | whether it fades gradually or stops suddenly |

**Rules**: the same four choices as in the tray menu, and a grid. Each row is one color, and each square is how it reacts to the color above. Drag a square up (green)
to attract, down (red) to repel. Changing a square makes the
rules on screen your **Custom** ones. Rules don't have to be mutual: if red is
attracted to blue and blue is repelled by red, red chases blue around.

**Random**: how random rules are made.

| | |
|---|---|
| Mutual agreement | how much two colors want the same from each other. Higher = more stable groups |
| Chasing | how much one color chases while the other flees. Higher = more chaotic |
| Same-color attraction | whether colors stick to their own kind |
| Same-color variation | how much that differs between colors |
| Drift speed | for **Drift slowly** |
| Minutes between new rules | for **New rules every few minutes** |

**Mouse**: radius and strength of hovering, gravity and the burst, and which way gravity rotates.

**Look**: switches, brightness, and every color. Click a color to change it. **Membrane threshold** sets how big a group
has to be to get a membrane.

## Questions
- **I don't see it.** Press **Win+D**. It sits behind your icons and windows.
- **It stopped moving.** Check that **Pause** is off. It also sleeps while windows cover the whole desktop, to save power.
- **It's in slow motion.** Lower **Particle count** or **Interaction range**.
- **I broke it.** Use **Reset this page** in the settings window, load slot 1, or exit and delete `settings.ini`.
- **"Can't save: this folder is read-only".** Move the exe somewhere like Documents.

## How it works
The Windows version is written in x86-64 assembly, with no libraries beyond Windows itself. The exe is about 125 KB. The Mac version is
[C, Metal and Swift](mac/README.md#for-the-curious).

- **Physics** runs on one CPU core, 8 pairs at a time (AVX2). Particles are sorted into a fine grid, so each one only
  looks at its neighbors: 12,600 particles take about 4 ms per step, 30 steps a second.
- **Drawing** is Direct3D 11, called straight from assembly, on the low-power graphics chip if there are two. Only the
  parts of the screen with something in them are redrawn.

## Credits
This is an adaptation of [**Particle-Life-Simulation** by OfficialCodeNoodles](https://github.com/OfficialCodeNoodles/Particle-Life-Simulation),
made in Godot with a compute shader. The force curve, the density limit and many of the numbers come from there. Go look
at the original! The idea behind all of these is older: see Jeffrey Ventrella's *Clusters*.

All the code here is new. What's different:
- It's a wallpaper that reacts to the mouse, not a program in a window.
- The physics moved from a graphics card shader to the CPU, which leaves the graphics card free.
- Random rules are nudged so that colors more often agree with each other, which builds more creatures and less chaos.
  They drift or blend instead of jumping.
- New look: shaded beads, and bodies with membranes.
- 6 colors instead of 5, a gradual density limit instead of a hard one, and particles fill the screen at the original's
  density.

## Build it
For the Mac version, see [its page](mac/README.md#for-the-curious). The Windows one needs [NASM 3](https://nasm.us) on PATH, and Visual Studio 2022 with the C++ tools and a Windows SDK. Exit the running
wallpaper, then run `build.ps1`.

- `src/sim.asm`: physics. `src/gfx.asm` and `src/shaders.hlsl`: drawing. `src/settings.asm` and `src/panel.asm`: the
  settings file and window.
  `src/main.asm`: desktop window, mouse, tray. `src/config.inc`: built-in values.
- `tests/*.py` (Python with numpy, after a build): physics against a direct port of the original, mouse, rule drift,
  screen edges, redrawn areas, settings.
- `build.ps1 -Bench 600 -Def "-DSEED=3","-DWARM=1200"`: `build\bench.exe` never sleeps, always shows the same
  universe, and exits after 600 frames.

Made with help from Claude (Anthropic).

## License
[MIT](LICENSE): use it, change it, share it.
