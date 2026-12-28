#!/bin/sh
# Tests scripts/verify-apk-contents.sh. Needs no real APK, SDK or signing: the
# fixture is a zip with a few entries, and AAPT2 is a stub printing a manifest.
#   sh scripts/test_verify_apk_contents.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/verify-apk-contents.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
FAIL=0
AAPT2="$TMP/aapt2"
export AAPT2

sha() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }

# expect <name> <expected-rc> <output-text> <args...>
expect() {
  name=$1; want=$2; text=$3; shift 3
  "$SCRIPT" "$@" >"$TMP/out" 2>&1
  got=$?
  if [ "$got" -eq "$want" ] && grep -qF -- "$text" "$TMP/out"; then
    echo "PASS: $name"
  else
    echo "FAIL: $name (want $want and '$text', got $got)"; cat "$TMP/out"; FAIL=1
  fi
}

NS=http://schemas.android.com/apk/res/android
attr() { echo "            A: $NS:name(0x01010003)=\"$1\" (Raw: \"$1\")"; }

# manifest <extra-lines-file>: writes the stub that prints the manifest
manifest() {
  {
    echo "N: android=$NS (line=1)"
    echo "  E: manifest (line=1)"
    echo "      E: uses-permission (line=2)"; attr android.permission.INTERNET
    echo "      E: application (line=3)"; attr android.app.Application
    echo "          E: activity (line=4)"; attr app.Main
    echo "            A: $NS:exported(0x01010010)=true"
    echo "              E: intent-filter (line=5)"
    echo "                  E: action (line=6)"; attr android.intent.action.MAIN
    echo "          E: service (line=7)"; attr app.Hidden
    echo "            A: $NS:exported(0x01010010)=false"
    cat "$1"
  } >"$TMP/manifest"
  printf '#!/bin/sh\ncat "%s"\n' "$TMP/manifest" >"$AAPT2"
  chmod +x "$AAPT2"
}
: >"$TMP/none"

# apk <name>: zips $TMP/tree
apk() { rm -f "$TMP/$1"; (cd "$TMP/tree" && zip -qr "$TMP/$1" .); }

mkdir -p "$TMP/tree/lib/arm64-v8a" "$TMP/tree/assets"
echo engine >"$TMP/tree/lib/arm64-v8a/libengine.so"
echo model >"$TMP/tree/assets/m.task"
model=$(sha "$TMP/tree/assets/m.task")
engine=$(sha "$TMP/tree/lib/arm64-v8a/libengine.so")
apk good.apk
manifest "$TMP/none"

cat >"$TMP/expected" <<EOF
# comment

abi arm64-v8a
permission android.permission.INTERNET
exported app.Main
sha256 $model assets/m.task
sha256 $engine lib/arm64-v8a/libengine.so
EOF

expect "match" 0 "contents match" "$TMP/good.apk" "$TMP/expected"

# ---- the APK differs ----
mkdir "$TMP/tree/lib/x86_64"; echo x >"$TMP/tree/lib/x86_64/libengine.so"
apk abi.apk; rm -r "$TMP/tree/lib/x86_64"
expect "one more ABI" 1 "abi x86_64" "$TMP/abi.apk" "$TMP/expected"

echo other >"$TMP/tree/assets/m.task"; apk model.apk
expect "another model" 1 "assets/m.task" "$TMP/model.apk" "$TMP/expected"
rm "$TMP/tree/assets/m.task"; apk nomodel.apk
expect "no model" 1 "assets/m.task" "$TMP/nomodel.apk" "$TMP/expected"
echo model >"$TMP/tree/assets/m.task"

echo other >"$TMP/tree/lib/arm64-v8a/libengine.so"; apk lib.apk
expect "another native library" 1 "libengine.so" "$TMP/lib.apk" "$TMP/expected"
echo engine >"$TMP/tree/lib/arm64-v8a/libengine.so"

# ---- the manifest differs ----
{ echo "      E: uses-permission (line=9)"; attr android.permission.WAKE_LOCK; } >"$TMP/extra"
manifest "$TMP/extra"
expect "one more permission" 1 "permission android.permission.WAKE_LOCK" "$TMP/good.apk" "$TMP/expected"

{ echo "      E: uses-permission-sdk-23 (line=9)"; attr android.permission.CAMERA; } >"$TMP/extra"
manifest "$TMP/extra"
expect "one more permission, sdk-23 form" 1 "permission android.permission.CAMERA" "$TMP/good.apk" "$TMP/expected"

for kind in activity activity-alias service receiver provider; do
  { echo "          E: $kind (line=9)"; attr app.Open
    echo "            A: $NS:exported(0x01010010)=true"; } >"$TMP/extra"
  manifest "$TMP/extra"
  expect "one more exported $kind" 1 "exported app.Open" "$TMP/good.apk" "$TMP/expected"
done
manifest "$TMP/none"

sed '/^permission/d' "$TMP/expected" >"$TMP/fewer"
echo "permission android.permission.CAMERA" >>"$TMP/fewer"
expect "expected permission missing" 1 "permission android.permission.CAMERA" "$TMP/good.apk" "$TMP/fewer"

printf '#!/bin/sh\ncat "%s"\nexit 1\n' "$TMP/manifest" >"$AAPT2"
expect "aapt2 fails" 1 "aapt2 failed" "$TMP/good.apk" "$TMP/expected"
manifest "$TMP/none"

# ---- the expected file ----
sed '/^sha256/d' "$TMP/expected" >"$TMP/nosha"
expect "no hashes expected" 1 "no sha256 line" "$TMP/good.apk" "$TMP/nosha"
{ cat "$TMP/expected"; echo "permision android.permission.CAMERA"; } >"$TMP/typo"
expect "unknown keyword" 1 "permision android.permission.CAMERA" "$TMP/good.apk" "$TMP/typo"
sed "s/$model/abc/" "$TMP/expected" >"$TMP/badsha"
expect "malformed hash" 1 "expected abc" "$TMP/good.apk" "$TMP/badsha"
expect "missing APK" 1 "not found" "$TMP/no-such.apk" "$TMP/expected"
expect "missing expected file" 1 "not found" "$TMP/good.apk" "$TMP/no-such"
echo text >"$TMP/not.apk"
expect "not a zip" 1 "cannot list" "$TMP/not.apk" "$TMP/expected"
expect "no args" 2 "usage"
expect "three args" 2 "usage" "$TMP/good.apk" "$TMP/expected" extra

[ "$FAIL" -eq 0 ] && echo "ALL PASS"
exit "$FAIL"
