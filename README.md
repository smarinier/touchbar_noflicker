# touchbar_noflicker

A small macOS background agent that stops the Touch Bar of some MacBook Pros
from flickering when it is supposed to be black.

## The problem

On an aging Touch Bar, the OLED panel can start flickering (randomly, often on
the right side) as soon as the bar goes dark:

- after a few seconds of inactivity, when the Touch Bar dims and then turns black;
- when the Mac's display goes to sleep;
- during the ~15 seconds between choosing **Apple menu > Sleep** and the Mac
  actually falling asleep.

Resetting the SMC does not help. The panel itself is worn, but the flicker only
shows up in two states that `TouchBarServer`, the macOS daemon that drives the
Touch Bar, puts it in:

| State | Result |
|---|---|
| Dimming step 4 (the darkest), with `TouchBarServer` running | flickers |
| Turned off, with `TouchBarServer` running | flickers |
| Dimming step 1 | black, stable |

When the Touch Bar goes dark, `TouchBarServer` has already cleared its content.
At step 1 it therefore stays black, but it no longer flickers.

## What it does

`touchbar_noflicker` checks the Touch Bar state 4 times per second, using Apple's
private `DFRBrightness` framework:

- when `TouchBarServer` sets the Touch Bar to dimming step 4, it sets it back to
  step 1;
- when `TouchBarServer` turns the Touch Bar off (display sleep, or just before
  system sleep), it turns it back on at step 1.

To make sure no content is ever shown again, it reads the state that
`TouchBarServer` publishes itself (the `com.apple.system.touchbarserver.state`
notification) before turning the bar back on.

`TouchBarServer` is not modified, stopped or patched. When you touch the
keyboard, the trackpad or the Touch Bar, it takes over as usual. No root
privileges are needed: the agent runs in your user session.

## Requirements

- macOS 11 or later
- Xcode Command Line Tools (`xcode-select --install`)

Tested on a MacBookPro15,1 (15-inch, 2018, T2 chip) running macOS 15.7.4.

## Build

```sh
make                  # universal binary (Intel + Apple Silicon), in build/universal/
make ARCHS=x86_64     # Intel only, in build/x86_64/
make ARCHS=arm64      # Apple Silicon only, in build/arm64/
make archs            # show the architectures contained in the binaries
make version          # show the version
```

The version number lives in the `VERSION` file; the Makefile builds it into
the binary.

## Install

```sh
make install
```

This command:

- copies the binary to `~/.local/bin/touchbar_noflicker`;
- installs a LaunchAgent (`~/Library/LaunchAgents/net.smarinier.touchbar_noflicker.plist`);
- starts the agent.

The agent then starts automatically at every login, and is restarted if it
stops. Its log goes to `~/Library/Logs/touchbar_noflicker.log`.

You can change the locations from the command line, for example
`make install PREFIX=/usr/local` or `make install LABEL=com.example.touchbar_noflicker`.
`ARCHS` also applies: `make install ARCHS=x86_64` installs the Intel-only build.

## Usage

```sh
make status       # agent state, current Touch Bar state, last log lines
make log          # follow the log
make restart      # restart the agent
make uninstall    # stop and remove the agent and the binary (the log is kept)
```

A typical log looks like this:

```
2026-12-27 16:00:15 started v1.0.0 (step=1, display=2, notification ok)
2026-12-27 16:01:02 step 4 -> 1 (ok)
2026-12-27 16:21:40 Touch Bar off (display sleep) -> turned back on at step 1 (ok)
```

`touchbar_noflicker -h` prints a short description, and `touchbar_noflicker -V`
prints the version.

## The `probe` tool

`probe` reads the Touch Bar brightness state and can change it by hand. It is
handy to check whether your own Touch Bar has the same problem:

```sh
build/universal/probe          # show the dimming step and display state
build/universal/probe 4        # set dimming step 4: does it flicker?
build/universal/probe 1        # back to step 1
build/universal/probe off      # turn the Touch Bar off
build/universal/probe on       # turn it back on
```

## Apple Silicon

The 13-inch MacBook Pros with M1 (2020) and M2 (2022) also have a Touch Bar,
but no T2 chip. `make` builds an `arm64` slice for them, but **this has not been
tested**. The `DFRBrightness` framework and the `TouchBarServer` states used
here may not exist on those machines, or may behave differently.

If you own one of them, feedback is welcome: please open an issue with the
output of `build/universal/probe` and say whether the agent helps.

## Caveats

- `touchbar_noflicker` relies on Apple's private `DFRBrightness` framework,
  which has no documentation and no stability guarantee. A macOS update may
  break it. If the flicker comes back after an update, check the log first.
- Do not suspend `TouchBarServer` (`kill -STOP`) while experimenting: much of the
  system waits for its replies, and the whole Mac freezes.
- This is a workaround, not a repair. The worn panel can only be fixed by
  replacing the Touch Bar (on these models, the whole top case).

## License

Copyright (C) 2026 Sébastien Marinier <seb@smarinier.net>

This program is free software: you can redistribute it and/or modify it under
the terms of the GNU Affero General Public License as published by the Free
Software Foundation, either version 3 of the License, or (at your option) any
later version. It is distributed WITHOUT ANY WARRANTY. See
[LICENSE](LICENSE) for the full text.
