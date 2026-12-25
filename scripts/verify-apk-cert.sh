#!/bin/sh
# Usage: verify-apk-cert.sh <apk> <expected-file>
# Exits 0 only when the APK has exactly one signer whose certificate SHA-256
# equals the single value in <expected-file> (64 lowercase hex chars).
# Exit codes: 0 match, 1 mismatch/invalid, 2 usage error.
# apksigner: $APKSIGNER, else newest $ANDROID_HOME/build-tools/*/apksigner.
set -u

if [ "$#" -ne 2 ]; then
  echo "usage: $0 <apk> <expected-file>" >&2
  exit 2
fi
apk=$1
expected_file=$2

[ -f "$apk" ] || { echo "APK not found: $apk" >&2; exit 1; }

# $(...) strips trailing newlines; strip only one by hand-checking the raw bytes.
# A missing file reads as empty and fails the format check below.
expected=$(cat "$expected_file"; printf x)
expected=${expected%x}
case $expected in
  *'
') expected=${expected%?} ;;
esac
bad_format=0
[ "${#expected}" -eq 64 ] || bad_format=1
case $expected in
  *[!0-9a-f]*) bad_format=1 ;;
esac
if [ "$bad_format" -ne 0 ]; then
  echo "expected file must hold exactly 64 lowercase hex chars" >&2
  exit 1
fi

apksigner=${APKSIGNER:-}
if [ -z "$apksigner" ]; then
  apksigner=$(ls -d "${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"/build-tools/*/apksigner 2>/dev/null | sort -V | tail -n 1)
fi
if [ -z "$apksigner" ] || [ ! -x "$apksigner" ]; then
  echo "apksigner not found (set APKSIGNER or ANDROID_HOME)" >&2
  exit 1
fi

certs=$("$apksigner" verify --print-certs "$apk") || { echo "apksigner verify failed" >&2; exit 1; }
count=$(printf '%s\n' "$certs" | grep -c '^Signer #[0-9][0-9]* certificate SHA-256 digest: ')
if [ "$count" -ne 1 ]; then
  echo "expected exactly one signer, found $count" >&2
  exit 1
fi
actual=$(printf '%s\n' "$certs" | sed -n 's/^Signer #1 certificate SHA-256 digest: //p')

echo "actual:   $actual"
echo "expected: $expected"
if [ "$actual" = "$expected" ]; then
  echo "OK"
  exit 0
fi
echo "MISMATCH" >&2
exit 1
