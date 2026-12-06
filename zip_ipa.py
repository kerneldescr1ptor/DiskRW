#!/usr/bin/env python3
"""Pack a Payload directory into an unsigned/ad-hoc signed .ipa."""
import os
import sys
import zipfile


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: zip_ipa.py <out.ipa> <Payload dir>")
        return 2

    out_path, payload = sys.argv[1], sys.argv[2]
    parent = os.path.dirname(os.path.abspath(payload))

    with zipfile.ZipFile(out_path, "w", zipfile.ZIP_DEFLATED) as zf:
        for root, _dirs, files in os.walk(payload):
            for name in files:
                full = os.path.join(root, name)
                arc = os.path.relpath(full, parent).replace(os.sep, "/")
                zf.write(full, arc)
    print(f"wrote {out_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
