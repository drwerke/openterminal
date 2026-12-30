# OpenTerminal

A terminal emulator for jailbroken iPhone and iPad with **iOS 6** (armv7). Package `io.github.drwerke.openterminal`,
installed in `/Applications/OpenTerminal.app`. Version 0.1.2.

## Status

**Early version: the interface has not been tried by hand yet.** On an iPhone 3GS with iOS 6.1.6 the engine and shell
tests pass (`build/ot-selftest`), and so does the diagnostic mode of the installed app: the shell answers in about
0.1-0.2 s, a full screen is drawn in 7 ms, about 0.5 MB of text per second. Ctrl-C during endless output takes effect
within 10 ms. On an iPad 4 with iOS 6.1.3 the package installs and the diagnostic mode passes too (shell answer in
31 ms, full screen in 2 ms). Keyboard, touches, tabs, rotation and the look of the app are only compiled. Other devices
and versions of iOS were not tried. Provided as-is, without warranty of any kind.

## Features

Tabs; key bar (Esc, Tab, sticky Ctrl and Alt — double tap to lock —, arrows with repeat, `| / - ~`, Home, End, Page Up
and Down, Ins, Del, F1–F12, paste, hide keyboard); xterm-256color (falls back to what the terminfo database has); true
color; alternate screen; scroll regions; UTF-8 and wide characters; window title; bracketed paste; optional mouse
(taps); scrollback (250–5000 lines, default 1000); selection with a long press; copy, paste with a warning for new
lines; pinch to resize the text; six themes; cursor styles; bell; keep screen on; choice of shell.

Languages: English, Italian, German, French, Spanish. **The translations have not been reviewed by native speakers.**

## Limits

- External keyboard: iOS 6 gives apps only typed characters, Return, Tab and Delete. Arrows, Esc and Ctrl do not arrive:
  use the key bar. Input methods that compose text (Chinese, Japanese...) are not supported.
- In the background iOS may suspend or end the app and the programs running in it. The app asks for the usual extra
  time (a few minutes) and no more.
- Lines are not reflowed when the width changes. Scrolling inside full screen programs: use the key bar.
- Your shell comes from the password database. On iOS it is often `/bin/sh`: set `/bin/bash` in the settings if you prefer.
- Copied text goes to the system pasteboard, which iOS keeps.

## Privacy and security

No network code, no analytics, no logs of the terminal or of what you type, nothing of its contents written to disk
(only preferences). The screen is covered before iOS takes its background snapshot. The shell runs as `mobile`: no
setuid, no root helper. The executable is signed ad hoc without entitlements, like MobileTerminal: apps in
`/Applications` are not sandboxed, so they can start processes.

## Build (Linux)

Needs a toolchain folder with `linux/iphone` (clang 11.1, ld, ldid) and `iPhoneOS9.3.sdk` (`TC=`, default
`../toolchain`), `dpkg-deb`, Python 3.

    make            # debs/io.github.drwerke.openterminal_0.1.2_iphoneos-arm.deb
    make -j4 test   # tests on this computer (gcc with ASan/UBSan)
    make check      # translations, architecture, minimum iOS, symbols, signature, paths, deb
    make device     # build/ot-selftest, engine and pty tests to run on the phone

Icons: `tools/make_icon.py res/img` (Pillow). Font subset: `tools/subset_font.py` (fontTools).

## Install, try, remove

In Cydia, add the source `https://drwerke.github.io/cydia/` and install OpenTerminal. Or by hand:

    scp debs/io.github.drwerke.openterminal_0.1.2_iphoneos-arm.deb build/ot-selftest root@PHONE:/tmp/
    ssh root@PHONE
    dpkg -i /tmp/io.github.drwerke.openterminal_0.1.2_iphoneos-arm.deb
    su mobile -c /tmp/ot-selftest
    su mobile -c '/Applications/OpenTerminal.app/OpenTerminal --diagnose'   # no screen needed
    dpkg -r io.github.drwerke.openterminal

The diagnostic mode writes only results and timings to `/var/mobile/Library/Caches/openterminal-diagnose.txt`.
The self test needs bash and coreutils.

## Licenses

Own code: GPL-3.0-or-later (`LICENSE`). `third_party/libvterm`: libvterm 0.3.3, MIT, with the fixes listed in
`third_party/libvterm/VERSION` (found by fuzzing). `res/fonts`: DejaVu Sans Mono reduced to the blocks a terminal
needs, Bitstream Vera license (`res/fonts/LICENSE-DejaVu.txt`).
