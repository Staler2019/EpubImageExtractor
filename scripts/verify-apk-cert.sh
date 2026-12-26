#!/bin/sh
# Usage: verify-apk-cert.sh <apk> <expected-file>
# Runs `apksigner verify -v --print-certs`. Exits 0 only when stdout has exactly
# one "Number of signers:" line whose value is 1, at least one line containing
# " certificate SHA-256 digest: " (any prefix: old "Signer #1", build-tools 37
# "V2 Signer:", "V3.0 Signer:", ...), every such line carries the same value,
# and that value equals the single value in <expected-file> (64 lowercase hex).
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

certs=$("$apksigner" verify -v --print-certs "$apk") || { echo "apksigner verify failed" >&2; exit 1; }

# On failure, show the public signer lines to help diagnose.
fail() {
  echo "$1" >&2
  printf '%s\n' "$certs" | grep -E 'Signer|digest|Number of signers' >&2
  exit 1
}

count_lines=$(printf '%s\n' "$certs" | grep -c '^Number of signers: ')
if [ "$count_lines" != 1 ]; then
  fail "expected exactly one 'Number of signers' line, found $count_lines"
fi
signers=$(printf '%s\n' "$certs" | sed -n 's/^Number of signers: //p')
if [ "$signers" != 1 ]; then
  fail "expected exactly one signer, found ${signers:-none}"
fi

digests=$(printf '%s\n' "$certs" | sed -n 's/^.* certificate SHA-256 digest: //p')
if [ -z "$digests" ]; then
  fail "no certificate digest reported"
fi
distinct=$(printf '%s\n' "$digests" | sort -u | grep -c .)
if [ "$distinct" != 1 ]; then
  fail "signers report different certificates"
fi
actual=$(printf '%s\n' "$digests" | sort -u)

echo "actual:   $actual"
echo "expected: $expected"
if [ "$actual" = "$expected" ]; then
  echo "OK"
  exit 0
fi
echo "MISMATCH" >&2
exit 1
