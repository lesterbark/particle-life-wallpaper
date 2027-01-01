# Install it on a Mac

Takes about two minutes. Do the steps in order. Don't skip any.

**Works on:** any Mac with an Apple chip (MacBook Neo, or M1 and newer) and macOS 14 or newer.

### 1. Download it
Click this: **[DOWNLOAD FOR MAC](https://github.com/lesterbark/particle-life-wallpaper/releases/latest/download/Particle-Wallpaper-Mac.zip)**

If it asks whether to allow downloads, click **Allow**.

### 2. Open your Downloads folder
- Click the **blue and white smiley face** at the bottom left of your screen. That's Finder.
- On the left side of the window that opens, click **Downloads**.
- Do you see **Particle-Wallpaper-Mac.zip**? Double-click it. If you don't see it, good, go on.
- Now there's a colorful ball-of-dots icon called **Particle Wallpaper**.

### 3. Drag it into Applications
Hold the mouse button down on **Particle Wallpaper**, drag it onto the word **Applications** on the left side of the
same window, and let go.

### 4. Open it
- Click **Applications** on the left.
- Find **Particle Wallpaper** and double-click it.

### 5. Your Mac says no. That's normal.
It says this about every app whose maker doesn't pay Apple a yearly fee.

**Don't click the blue button. Click the gray one: Done.**

![Click Done, not Move to Trash](../docs/mac-1-done.png)

Clicked the blue one? Nothing's broken. Go back to step 1.

### 6. Tell your Mac it's OK
- Click the **apple** in the top left corner of your screen.
- Click **System Settings**.
- On the left, scroll down and click **Privacy & Security** (the blue hand).
- On the right, scroll **all the way down**.
- Next to "Particle Wallpaper was blocked", click **Open Anyway**.

![Privacy & Security, then Open Anyway](../docs/mac-2-open-anyway.png)

- It asks one more time. Click **Open Anyway** again. Not the trash one.
- Type the password you use to unlock your Mac, or use your fingerprint.

### 7. Done!
A little window says **Your wallpaper is alive!**
- Tick **Start it every time I turn on my Mac**.
- Click **Show me**.

![It's alive](../docs/mac.png)

You never have to do any of this again.

## Playing with it
- **Move the mouse** over the desktop: particles run away.
- **Press and hold** on the desktop: they get sucked in. **Let go:** boom.
- **The little dots icon** at the top right of the screen, near the clock, is the menu. Try **Rules: random**.

## Help!
- **I don't see it.** Your windows are in front of it. Click any empty bit of the desktop and they move out of the way.
  Click again and they come back.
- **My windows all flew away.** Same thing: that's your Mac, not the wallpaper. Click the desktop again.
- **I can't find the dots icon.** Open **Particle Wallpaper** from Applications again: the settings window appears.
- **There's no Open Anyway button.** Do step 4 again, then look again. It goes away after about an hour.
- **I want it gone.** Dots icon, **Quit**. Then drag **Particle Wallpaper** from Applications to the trash.
- **Battery:** it goes to sleep by itself when windows cover the desktop. **Pause** in the dots menu stops it completely.
- **I made a mess of the settings.** Dots icon, **Load slot**, **Slot 1**. That one is always the original and can't be saved over.

## Getting a newer version
Dots icon, **Quit**. Then do steps 1 to 6 again, and click **Replace** when it asks. Your settings and slots stay.

---

## For the curious
The same rules, settings and save slots as the [Windows version](../README.md): a `save slot` file from one works on the other. They're in
`~/Library/Application Support/Particle Wallpaper` (**Show my files** in the settings window).

Apple chips can't run x86 assembly, so this one is Swift and Metal. The graphics chip does the physics as well as the drawing, 60 frames a second,
which leaves the processor almost nothing to do: it wakes up 30 times a second and asks for two frames at once. The same physics is there in C too
(`sim.c`): that passes the tests of the assembly version, and the graphics chip is checked against it.

Build it with `mac/build.sh` on a Mac with Apple's command line tools. `mac/build.sh test` also checks it. GitHub does both
on every change, measures it, and photographs it on a real desktop (`mac/live.sh`).
