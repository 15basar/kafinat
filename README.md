<p align="center">
  <img src="docs/icon-light.png" width="128" alt="Kafinat icon">
</p>

# Kafinat

Kafinat is a small menu bar app for macOS that keeps your screen awake. I used to run `caffeinate -d` in Terminal for this, so I made an app that does the same thing with one click.

<p align="center">
  <img src="docs/panel-light.png" width="290" alt="Kafinat panel in light mode">
  <img src="docs/panel-dark.png" width="290" alt="Kafinat panel in dark mode">
</p>

## Using it

Click the icon in the menu bar and press the Display Awake card. Your Mac stays awake until you press it again. You can leave it on without a time limit, or choose a custom number of minutes. The app also remembers the last duration you used, so you can start it again with one click.

The shortcut `⌃⌥⌘K` turns it on and off from anywhere. If you right-click the icon, you can quit the app or turn off the remembered duration.

There is no Dock icon and no window. It works in light and dark mode, and when it is idle it uses about 14 MB of memory and almost no CPU.

## The menu bar icon

The icon shows the state at a glance. When it is off, you see a closed laptop. When it is on, the screen is open. It changes color with the menu bar, so it looks right in light and dark mode.

<p align="center">
  <img src="docs/menubar.png" width="520" alt="Menu bar icon: off and on, on a light and a dark menu bar">
</p>

## How it works

The app runs `/usr/bin/caffeinate -d -w <its own PID>`. The `-d` option keeps the display awake. The `-w` option makes `caffeinate` stop when Kafinat stops, so no process stays behind, even if the app crashes or you force quit it. For timed sessions it also uses `-t`.

One thing to know: closing the lid of a MacBook still puts it to sleep. `caffeinate` cannot change that.

## Build

You need macOS 14 or newer and Xcode with Swift 6.

```bash
./scripts/build.sh
open ~/Applications/Kafinat.app
```

The script installs the app in `~/Applications`. It does not quit a copy that is already running, so an active session keeps going. If you want to restart the app, use `RESTART=1 ./scripts/build.sh`.

The app is only signed locally and it is not notarized, so you need to build it yourself.

## Tests

```bash
swift build
HARNESS=.build/out/Products/Debug/ProcHarness bash tests/orphan_test.sh
bash tests/perf_check.sh
```

`orphan_test.sh` starts and stops sessions, switches them quickly, lets a timer run out, and sends `SIGTERM`, `SIGINT` and `SIGKILL`. After each test it checks that no `caffeinate` process is left. `perf_check.sh` measures the CPU and memory use while the app is idle.

## Project layout

- `Sources/KafinaatCore` has the process control and the saved settings.
- `Sources/Kafinaat` has the menu bar app, the panel and the shortcut.
- `Sources/ProcHarness` is a small command-line tool used by the tests.
- `Resources` has the Info.plist and the app icon.
- `scripts/make_icon.swift` draws the icon artwork.

## License

MIT. See [LICENSE](LICENSE).
