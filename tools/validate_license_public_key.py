"""Fail a signed build unless its embedded Ed25519 issuer root is configured."""

import base64
import binascii
import os
import sys


def main() -> int:
    encoded = os.environ.get("CLINIT_LICENSE_PUBKEY", "").strip()
    try:
        decoded = base64.b64decode(encoded, validate=True)
    except (binascii.Error, ValueError):
        decoded = b""
    if len(decoded) != 32:
        print("CLINIT_LICENSE_PUBKEY must be a base64-encoded 32-byte Ed25519 public key.", file=sys.stderr)
        return 1
    print("Issuer public key format validated.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
