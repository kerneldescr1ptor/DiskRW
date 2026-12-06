#!/usr/bin/env bash
# Build DiskR/W with TheosWin (Windows native Theos).
# Run from MSYS2 bash:  bash build.sh
set -euo pipefail

cd "$(dirname "$0")"

export THEOS="${THEOS:-C:/theos/theos}"
export THEOS_HOST_OS=Windows
export MSYS2_ARG_CONV_EXCL="-install_name;-dylib_install_name;/Library;/var;/usr"
export PATH="/c/theos/strawberry-perl/perl/bin:/c/theos/strawberry-perl/c/bin:/c/theos/tools-bin/bin:/c/theos/tools-bin:$THEOS/toolchain/windows/iphone/bin:$PATH"

# Resolve a real ldid. TheosWin ships a no-op `ldid` shell stub in tools-bin;
# prefer an actual ldid binary somewhere on the machine.
LDID=""
for cand in \
    "$(command -v ldid || true)" \
    /c/theos/tools-bin/ldid \
    /c/theos/tools-bin/bin/ldid \
    /c/dev/theos/theos/toolchain/windows/iphone/bin/ldid.exe \
    "$THEOS/toolchain/windows/iphone/bin/ldid.exe"
do
    if [ -n "$cand" ] && [ -s "$cand" ]; then
        size="$(stat -c%s "$cand" 2>/dev/null || echo 0)"
        if [ "$size" -gt 100000 ]; then
            LDID="$cand"
            break
        fi
    fi
done

# Resolve a working Python 3 interpreter (MSYS2's PATH usually has none).
PYTHON=""
for cand in \
    /c/msys64/mingw64/bin/python.exe \
    /c/msys64/usr/bin/python3.exe \
    /c/msys64/usr/bin/python.exe \
    "$(command -v python3 || true)" \
    "$(command -v python || true)" \
    "$(command -v py || true)"
do
    if [ -n "$cand" ] && [ -x "$cand" ] && "$cand" -c 'import sys, zipfile; sys.exit(0 if sys.version_info[0] == 3 else 1)' >/dev/null 2>&1; then
        PYTHON="$cand"
        break
    fi
done
if [ -z "$PYTHON" ]; then
    echo "[-] Python 3 not found; cannot package the IPA" >&2
    exit 1
fi

make clean >/dev/null 2>&1 || true
make THEOS="$THEOS" "$@"

APP=""
while IFS= read -r cand; do
    if [ -f "$cand/Info.plist" ] && [ -f "$cand/DiskRW" ]; then
        APP="$cand"
        break
    fi
done < <(find .theos -type d -name 'DiskRW.app' -print)
if [ -z "$APP" ]; then
    echo "[-] DiskRW.app was not produced" >&2
    exit 1
fi

chmod +x "$APP/DiskRW"
if [ -n "$LDID" ]; then
    # The Windows ldid needs a Windows-style absolute path, not an MSYS path.
    APP_BIN_WIN="$(cygpath -w "$(pwd)/$APP/DiskRW" 2>/dev/null || echo "$(pwd -W)/$APP/DiskRW")"
    echo "[*] signing with $LDID"
    "$LDID" -S "$APP_BIN_WIN"
else
    echo "[!] no working ldid found; leaving the binary unsigned (TrollStore/AltStore will re-sign it)"
fi

rm -rf Payload packages/DiskRW.ipa
mkdir -p Payload packages
cp -r "$APP" Payload/
rm -rf Payload/DiskRW.app/*.dSYM
chmod +x "Payload/DiskRW.app/DiskRW"

"$PYTHON" zip_ipa.py packages/DiskRW.ipa Payload
echo "[+] IPA: $(pwd)/packages/DiskRW.ipa"
