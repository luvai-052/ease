<img src="Icon/AppIcon.png" width="128" alt="Ease icon">

# Ease

A calm break reminder for the Mac, built around one idea: during an eye break, your eyes should be **off the screen**, looking 20 feet away.

- **Eye breaks (20-20-20):** the screen lights for a few seconds to explain the step, then goes dark. A chime calls you back. If you keep using the Mac, the timer pauses and nudges you; after 45 seconds of use the break ends on its own.
- **Long breaks:** guided desk stretches, breathing or a walk, led by soft chimes rather than the screen.
- **Liquid glass:** a custom Metal shader draws a refracting glass drop that buds, merges and breathes on spring physics.
- **Smart Pause:** holds breaks during calls, screen sharing and full-screen video.
- **Stats:** active time, breaks taken and time with your eyes off the screen.

## Build

Needs macOS 26+. Builds with the Command Line Tools (no Xcode).

```bash
./build.sh --run
```

This builds `Ease.app`, installs it to `~/Applications` and launches it.

## Try it

- See a break right now: `pkill -x Ease; open --env EASE_DEMO=short ~/Applications/Ease.app` (or `EASE_DEMO=long`), or Settings → Break Screen → Preview.
- Run the whole loop in under a minute (minutes become seconds): `pkill -x Ease; open --env EASE_FAST=1 ~/Applications/Ease.app`
- Snapshot the menu or About window: `EASE_DEMO=menu` or `EASE_DEMO=about` (with `EASE_SNAPSHOT=<folder>`).
- Back to normal: `pkill -x Ease; open ~/Applications/Ease.app`

## License

Ease is released under the [MIT License](LICENSE). You are free to use, change and share it, as long as the copyright notice comes with it.

---

Built by Luvai. Find more apps at [luvai.dev](https://luvai.dev).
