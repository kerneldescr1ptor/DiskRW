#!/usr/bin/env bash
# Build DiskR/W with TheosWin (Windows native Theos).
# Run from MSYS2 bash:  bash build.sh
set -euo pipefail

cd "$(dirname "$0")"

export THEOS="${THEOS:-C:/theos/theos}"
export THEOS_HOST_OS=Windows
export MSYS2_ARG_CONV_EXCL="-install_name;-dylib_install_name;/Library;/var;/usr"
export PATH="/c/theos/strawberry-perl/perl/bin:/c/theos/strawberry-perl/c/bin:/c/theos/tools-bin/bin:/c/theos/tools-bin:$THEOS/toolchain/windows/iphone/bin:$PATH"

LDID="$(command -v ldid || true)"
if [ -z "$LDID" ]; then
    LDID=/c/theos/tools-bin/ldid
fi

make clean >/dev/null 2>&1 || true
make THEOS="$THEOS" "$@"

APP="$(find .theos -type d -name 'DiskRW.app' -print -quit)"
if [ -z "$APP" ]; then
    echo "[-] DiskRW.app was not produced" >&2
    exit 1
fi

chmod +x "$APP/DiskRW"
"$LDID" -S "$APP/DiskRW"

rm -rf Payload packages/DiskRW.ipa
mkdir -p Payload packages
cp -r "$APP" Payload/
chmod +x "Payload/DiskRW.app/DiskRW"

python zip_ipa.py packages/DiskRW.ipa Payload
echo "[+] IPA: $(pwd)/packages/DiskRW.ipa"
