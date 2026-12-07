# DiskR/W

An iOS app built on top of **darksword-kexploit-fun**. It runs the darksword
kernel exploit inside the app and, once the exploit succeeds, exposes a built-in
**full kernel read/write** panel (arbitrary kernel address read, 64-bit read and
64-bit write) plus a **Filza-style file manager** for the whole filesystem.

The Dock injection feature from the original project (`five_icon_dock`) has been
removed, along with the SpringBoard `RemoteCall` injection path. Nothing is
injected into SpringBoard.

## Features

- darksword kernel exploit (iOS/iPadOS 17.0 – 26.0.x, except A19/M5 devices)
- Built-in kernel R/W console:
  - read arbitrary kernel memory (hex dump)
  - read a 64-bit value
  - write a 64-bit value (with confirmation + readback)
  - kernel base / slide display
- Root + sandbox escape for the current process (ucred patch + sandbox patch),
  with no injection into other processes
- Filza-style **File Manager** tab (ported feature set from
  [rooootdev/lara](https://github.com/rooootdev/lara)):
  - browse the full filesystem as `/` after the exploit finishes
  - copy / paste / paste-and-replace, rename, delete, new folder, new file
  - get info, POSIX permissions, chmod and chown
  - QuickLook preview and share sheet
  - built-in text editor for text files, hex dump for binary files
  - sort order, hidden-file toggle, path jump, app name / bundle ID display
- Monochrome black UI; only the kernel terminal log is green.
- Bottom tab bar with **File Manager** and **Kernel** tabs. The File Manager is
  locked behind a black screen until the exploit finishes and access is enabled,
  then the app switches to it automatically.

## Build (TheosWin on Windows)

Requirements:

- TheosWin at `C:/theos/theos` (override with the `THEOS` environment variable)
- MSYS2 bash (`C:/msys64/usr/bin/bash.exe`)
- iPhoneOS 16.5 SDK and the Windows iPhone toolchain
- Python 3 (used only for IPA packing)
- `ldid` in Theos / TheosWin `tools-bin`

Run:

```bash
C:/msys64/usr/bin/bash.exe -lc 'cd /c/path/to/DiskRW && bash build.sh'
```

Output:

```text
packages/DiskRW.ipa
```

## Install

Sideload the IPA with AltStore, SideStore, Sideloadly, TrollStore or another
signing method. Bundle identifier: `com.diskrw.app`. Minimum iOS: 17.0.

## Usage

1. Launch DiskR/W and wait for `[READY] full kernel r/w`.
2. Use `BASE` to fill in the kernel base, or type any kernel address.
3. `READ` hex-dumps memory, `READ 64` prints one 64-bit value.
4. `WRITE 64` writes one 64-bit value after confirmation and reads it back.
5. `ENABLE ROOT + FILESYSTEM ACCESS` patches the current process credential to
   uid 0 and removes the sandbox in the kernel. It does not touch SpringBoard.
   It runs automatically once the exploit succeeds.
6. After access is ready the app opens the **File Manager** tab at `/`. Use the
   ellipsis menu for folders, files, sorting, hidden files and path jumps; long
   press or swipe a row for copy, info, share, rename, chmod, chown and delete.

## Warning

This is kernel-level code. A wrong write, a mismatched offset or an incompatible
iOS build can panic and reboot the device, and in the worst case require a
restore. Use it only on a device whose data you can afford to lose.

## Credits

- [wh1te4ever/darksword-kexploit-fun](https://github.com/wh1te4ever/darksword-kexploit-fun) — original exploit and research code
- [AlexDavitoiu/darksword-kexploit-fun](https://github.com/AlexDavitoiu/darksword-kexploit-fun) — upstream fork used here
- [rooootdev/lara](https://github.com/rooootdev/lara) — file manager feature set ported to UIKit
- opa334 — original kernel R/W technique and sandbox helpers
- TheosWin / Theos — build system

## License

The upstream project does not ship a top-level license. The bundled XPF/ChOma
code is not part of this build. Keep the original authors' credits if you
redistribute this code.
