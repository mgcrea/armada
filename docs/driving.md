# Driving a Debug build of Armada

How an agent looks at the running app without taking the person's screen. The
`drive-debug-build` skill has the procedure; this page has what is particular to Armada.
Measured on 2026-12-27, on the Builds pane.

Armada is `LSUIElement` and opens no window at launch, so launch it with one:

```sh
open -g -n apps/apple/.build/Build/Products/Debug/Armada.app --args -DrivingChannel YES \
  -OpenMainWindowAtLaunch YES -armada.voiceEnabled NO -armada.mcpEnabled NO
pgrep -f 'Debug/Armada.app/Contents/MacOS/Armada'         # the pid every verb takes
```

- **`-DrivingChannel YES` is what keeps it behind.** Opening a window activates the app, from
  `HostedWindow.show()` and `DockPresence.update()`, unless the launch asked for the channel.
  Started without it, the first window takes the person's focus.
- **Drive it through accessibility.** `apple_desktop_select` on a sidebar row,
  `apple_desktop_press` on a button and `apple_screen_capture_surface` with the pid all work from
  behind, and a press that opens a session leaves the front app where it was. Only
  `apple_desktop_launch` opens a channel for clicks and keys, and it passes no other argument, so
  that copy has no window until something opens one. Clicks and keys were not tried here.
- **It shows the person's real sessions, accounts and build queue.** Nothing is staged, so do not
  press Close Session, Fork or anything else that acts on one. `make screenshots`' demo data is
  the other way in, and is a capture's staging.
- **Its preferences are the Debug bundle's** (`io.mgcrea.armada.debug`), apart from the installed
  app's but shared by every Debug copy. A setting passed as an argument, `-armada.buildSlots.enabled
  YES`, holds for that launch and is never saved, which is why voice (a global shortcut) and the MCP
  server are switched off that way. Not `-armada.selectedAccount`: an argument outranks what the
  sidebar writes, so the selection could not move. Write that one with `defaults write` and put it
  back after.
- **A handle into the Builds list goes stale in seconds** while builds come and go. Find the row
  and press it in consecutive calls, and find it again if the press says it no longer exists.
- Quit it with `kill <pid>`, by pid: the installed Armada has the same process name.
