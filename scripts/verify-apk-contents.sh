#!/bin/sh
# Usage: verify-apk-contents.sh <apk> <expected-file>
# Exits 0 only when the APK holds exactly the ABIs, permissions and exported
# components listed in <expected-file>, and every listed file has its hash.
# Lines of <expected-file> (blank lines and # comments are skipped):
#   abi <name> | permission <name> | exported <component> | sha256 <hex> <path>
# Exit codes: 0 match, 1 mismatch/invalid, 2 usage error.
# aapt2: $AAPT2, else the newest $ANDROID_HOME/build-tools/*/aapt2.
set -u

if [ "$#" -ne 2 ]; then
  echo "usage: $0 <apk> <expected-file>" >&2
  exit 2
fi
apk=$1
expected=$2
[ -f "$apk" ] || { echo "APK not found: $apk" >&2; exit 1; }
[ -f "$expected" ] || { echo "expected file not found: $expected" >&2; exit 1; }

tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT

aapt2=${AAPT2:-}
if [ -z "$aapt2" ]; then
  aapt2=$(ls -d "${ANDROID_HOME:-}"/build-tools/*/aapt2 2>/dev/null | sort -V | tail -n 1)
fi
[ -x "$aapt2" ] || { echo "aapt2 not found" >&2; exit 1; }

if command -v sha256sum >/dev/null; then sum=sha256sum; else sum='shasum -a 256'; fi

grep -vE '^(#|$)' "$expected" >"$tmp/lines"
grep -q '^sha256 ' "$tmp/lines" || { echo "no sha256 line in $expected" >&2; exit 1; }

unzip -Z1 "$apk" >"$tmp/entries" 2>/dev/null || { echo "cannot list $apk" >&2; exit 1; }
"$aapt2" dump xmltree --file AndroidManifest.xml "$apk" >"$tmp/manifest" || {
  echo "aapt2 failed" >&2
  exit 1
}

# An element's own attributes come before its children, the name first.
{
  sed -n 's#^lib/\([^/]*\)/.*#abi \1#p' "$tmp/entries"
  awk '
    $1 == "E:" { element = $2; name = "" }
    $1 == "A:" && /:name\(0x01010003\)="/ {
      name = $0
      sub(/^[^"]*"/, "", name)
      sub(/".*/, "", name)
      if (element ~ /^uses-permission/) print "permission " name
    }
    $1 == "A:" && /:exported\(0x01010010\)=true/ &&
      element ~ /^(activity|activity-alias|service|receiver|provider)$/ {
      print "exported " name
    }
  ' "$tmp/manifest"
} | sort -u >"$tmp/actual"
grep -v '^sha256 ' "$tmp/lines" | sort -u >"$tmp/wanted"

status=0
if ! diff "$tmp/wanted" "$tmp/actual" >"$tmp/diff"; then
  echo "contents differ (< expected, > in the APK):" >&2
  grep '^[<>]' "$tmp/diff" >&2
  status=1
fi

grep '^sha256 ' "$tmp/lines" >"$tmp/hashes"
while read -r _ want path; do
  got=$(unzip -p "$apk" "$path" 2>/dev/null | $sum | cut -d' ' -f1)
  if [ "$got" != "$want" ]; then
    echo "$path: expected $want, got $got" >&2
    status=1
  fi
done <"$tmp/hashes"

[ "$status" -eq 0 ] && echo "contents match"
exit "$status"
