# DiskR/W

An iOS app built on top of **darksword-kexploit-fun**. It runs the darksword
kernel exploit inside the app and, once the exploit succeeds, exposes a
**Filza-style file manager** for the whole filesystem. The manual kernel
read/write panel has been removed; the Kernel tab is now a live exploit log.

The Dock injection feature from the original project (`five_icon_dock`) has been
removed, along with the SpringBoard `RemoteCall` injection path. Nothing is
injected into SpringBoard.
Made by Malcev Demid. Tested on my IPhone 15 pro on IOS 17.1.1

## Features

- darksword kernel exploit (iOS/iPadOS 17.0 – 26.0.x, except A19/M5 devices)
- Live kernel log terminal (the only green element in the UI)
- If the exploit cannot run on this device/kernel, the app stays open and shows
  a failure status instead of closing itself
- Root + sandbox escape for the current process (ucred patch + sandbox patch),
  with no injection into other processes
- Filza-style **File Manager** tab (ported feature set from
  [rooootdev/lara](https://github.com/rooootdev/lara)):
  - browse the full filesystem as `/` after the exploit finishes
  - copy / paste / paste-and-replace, rename, delete, new folder, new file
  - get info, POSIX permissions, chmod and chown
  - **Permissions editor**: read / write / execute switches for owner, group
    and other, one-tap presets (`0644`, `0755`, `0666`, `0777`, `0600`, `0700`,
    `0444`, `0555`) and optional recursive apply for folders
  - **Make Writable** action that clears `chflags` immutable/append flags,
    removes the data-protection class, fixes ownership and adds the owner
    write bit
  - QuickLook preview and share sheet
  - built-in text editor for text files (saves in place when the parent folder
    is read-only), hex dump for binary files
  - sort order, hidden-file toggle, path jump, quick-path list, app name /
    bundle ID display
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
2. Root + sandbox access are enabled automatically once the exploit succeeds. If
   the exploit cannot complete, the app stays open and reports `[FAIL]`.
3. After access is ready the app opens the **File Manager** tab at `/`. Use the
   ellipsis menu for folders, files, sorting, hidden files and path jumps; long
   press or swipe a row for copy, info, share, rename, chmod, chown and delete.
4. The **Kernel** tab shows the live exploit log and kernel base/slide.

## Writable paths (v1.4)

After the exploit finishes, `patch_sandbox_ext()` replaces the app's container
extension with a `com.apple.app-sandbox.read-write` extension rooted at `/`, and
`dr_elevate_to_root()` patches the process credentials to `uid=0 gid=0`. This
makes the data volume writable, in particular:

```text
/                              (data volume; the sealed system volume stays read-only)
/var
/private/var
/var/mobile
/var/mobile/Containers/Data/Application
/var/mobile/Documents
/var/containers/Bundle/Application       <- every installed app's .app bundle
/var/containers/Data/Application
/var/containers/Shared/AppGroup
/Applications                            (preinstalled app bundles on the data volume)
/var/jb                                  (only if a jailbreak root exists)
```

Writing inside a `.app` invalidates that app's code signature, so the edited app
may no longer launch until it is re-signed or reinstalled. `chmod`/`chown` work
on all of the paths above; the sealed system volume (`/System`, the cryptexes
under `/System/Cryptexes`) is still read-only.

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
