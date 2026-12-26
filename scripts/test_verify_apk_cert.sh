#!/bin/sh
# Tests scripts/verify-apk-cert.sh. Builds nothing: needs an already-signed APK.
#   TEST_APK=<apk> TEST_APK_SHA256=<64 lowercase hex> sh scripts/test_verify_apk_cert.sh
# Part 1 runs the real apksigner on TEST_APK. Part 2 swaps in stub apksigner
# scripts so each check in verify-apk-cert.sh is the only thing deciding a case
# (multi-signer, digest suffix, malformed-but-equal values, apksigner failure,
# apksigner lookup), which a single real APK cannot isolate.
set -u
: "${TEST_APK:?TEST_APK required}"
: "${TEST_APK_SHA256:?TEST_APK_SHA256 required}"
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/verify-apk-cert.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
FAIL=0

# expect <name> <expected-rc> <args...>
expect() {
  name=$1; want=$2; shift 2
  "$SCRIPT" "$@" >"$TMP/out" 2>&1
  got=$?
  if [ "$got" -eq "$want" ]; then
    echo "PASS: $name"
  else
    echo "FAIL: $name (want $want, got $got)"; cat "$TMP/out"; FAIL=1
  fi
}

# expect_out <name> <text>: the last run's output contains <text>
expect_out() {
  if grep -qF -- "$2" "$TMP/out"; then
    echo "PASS: $1"
  else
    echo "FAIL: $1 (output lacks '$2')"; cat "$TMP/out"; FAIL=1
  fi
}

real=$TEST_APK_SHA256
upper=$(printf '%s' "$real" | tr 'a-f' 'A-F')
half=$(printf '%s' "$real" | cut -c1-32)
other=$(printf '%s' "$real" | tr '0-9a-f' '1-9a-f0')
[ "$other" != "$real" ] || { echo "FAIL: fixture"; exit 1; }

# ---- Part 1: real apksigner on TEST_APK ----
printf '%s\n' "$real" >"$TMP/match"
expect "match" 0 "$TEST_APK" "$TMP/match"
expect_out "match prints actual value" "actual:   $real"
expect_out "match prints expected value" "expected: $real"

printf '%s\n' "$other" >"$TMP/other"
expect "different fingerprint" 1 "$TEST_APK" "$TMP/other"
expect_out "mismatch prints expected value" "expected: $other"

printf '%s\n' "$half" >"$TMP/prefix"
expect "prefix of real fingerprint" 1 "$TEST_APK" "$TMP/prefix"

: >"$TMP/empty"
expect "empty expected file" 1 "$TEST_APK" "$TMP/empty"

printf '%s\n' "$upper" >"$TMP/upper"
expect "uppercased fingerprint" 1 "$TEST_APK" "$TMP/upper"

printf '%s\n' "${real}a" >"$TMP/long"
expect "fingerprint plus one hex char" 1 "$TEST_APK" "$TMP/long"

printf '%s' "$real" >"$TMP/nonl"
expect "expected file without trailing newline" 0 "$TEST_APK" "$TMP/nonl"

printf '%s\n\n' "$real" >"$TMP/twonl"
expect "expected file with two trailing newlines" 1 "$TEST_APK" "$TMP/twonl"

expect "missing APK" 1 "$TMP/no-such.apk" "$TMP/match"
expect "missing expected file" 1 "$TEST_APK" "$TMP/no-such"

expect "no args" 2
expect "one arg" 2 "$TEST_APK"
expect "three args" 2 "$TEST_APK" "$TMP/match" extra

# ---- Part 2: stub apksigner ----
# sexpect <apksigner-or-empty> <android-home-or-empty> <name> <rc> <args...>
# runs expect in a subshell so the env change cannot leak into later cases
sexpect() {
  sa=$1; sh_=$2; shift 2
  (
    if [ -n "$sa" ]; then APKSIGNER=$sa; export APKSIGNER; else unset APKSIGNER; fi
    if [ -n "$sh_" ]; then ANDROID_HOME=$sh_; export ANDROID_HOME; fi
    expect "$@"
    exit "$FAIL"
  ) || FAIL=1
}
# mkstub <path> <exit-code> <old|v2> <digest>...: prints "Number of signers: <n>"
# then one digest line per digest, in the old or the apksigner 37 format
mkstub() {
  path=$1; rc=$2; fmt=$3; shift 3
  mkdir -p "$(dirname "$path")"
  {
    echo '#!/bin/sh'
    echo "echo 'Number of signers: $#'"
    if [ "$fmt" = v2 ]; then
      echo 'echo "V2 Signer: certificate DN: CN=stub"'
    else
      echo 'echo "Signer #1 certificate DN: CN=stub"'
    fi
    n=1
    for d in "$@"; do
      if [ "$fmt" = v2 ]; then
        echo "echo 'V2 Signer: certificate SHA-256 digest: $d'"
      else
        echo "echo 'Signer #$n certificate SHA-256 digest: $d'"
      fi
      n=$((n + 1))
    done
    echo "exit $rc"
  } >"$path"
  chmod +x "$path"
}
# mkraw <path>: stub that prints stdin verbatim (one echo per line), exit 0
mkraw() {
  path=$1
  mkdir -p "$(dirname "$path")"
  {
    echo '#!/bin/sh'
    while IFS= read -r line; do
      echo "echo '$line'"
    done
    echo 'exit 0'
  } >"$path"
  chmod +x "$path"
}
: >"$TMP/fake.apk"
printf '%s\n' "$half" >"$TMP/half"

mkstub "$TMP/st/one" 0 old "$real"
sexpect "$TMP/st/one" "" "stub: one signer, match" 0 "$TMP/fake.apk" "$TMP/match"

mkstub "$TMP/st/two" 0 old "$real" "$other"
sexpect "$TMP/st/two" "" "stub: two signers, first matches" 1 "$TMP/fake.apk" "$TMP/match"

# only a "Signer #2" line: one signer line, but not Signer #1
cat >"$TMP/st/only2" <<EOS
#!/bin/sh
echo 'Signer #2 certificate SHA-256 digest: $real'
EOS
chmod +x "$TMP/st/only2"
sexpect "$TMP/st/only2" "" "stub: only Signer #2 reported" 1 "$TMP/fake.apk" "$TMP/match"

mkstub "$TMP/st/none" 0 old
sexpect "$TMP/st/none" "" "stub: no signer" 1 "$TMP/fake.apk" "$TMP/match"

mkstub "$TMP/st/suffix" 0 old "${real}ab"
sexpect "$TMP/st/suffix" "" "stub: digest has extra suffix" 1 "$TMP/fake.apk" "$TMP/match"

mkstub "$TMP/st/upper" 0 old "$upper"
sexpect "$TMP/st/upper" "" "stub: uppercase digest and expected" 1 "$TMP/fake.apk" "$TMP/upper"

mkstub "$TMP/st/half" 0 old "$half"
sexpect "$TMP/st/half" "" "stub: 32-char digest and expected" 1 "$TMP/fake.apk" "$TMP/half"

mkstub "$TMP/st/fail" 1 old "$real"
sexpect "$TMP/st/fail" "" "stub: apksigner verify fails" 1 "$TMP/fake.apk" "$TMP/match"
sexpect "$TMP/st/one" "" "stub: missing APK" 1 "$TMP/no-such.apk" "$TMP/match"
sexpect "$TMP/st/one" "" "stub: missing expected file" 1 "$TMP/fake.apk" "$TMP/no-such"

# lookup: APKSIGNER wins over ANDROID_HOME
mkstub "$TMP/sdk/build-tools/9.0.0/apksigner" 0 old "$other"
mkstub "$TMP/sdk/build-tools/34.0.0/apksigner" 0 old "$real"
sexpect "$TMP/st/upper" "$TMP/sdk" "stub: APKSIGNER preferred" 1 "$TMP/fake.apk" "$TMP/match"
# lookup: newest build-tools by version (34.0.0 > 9.0.0)
sexpect "" "$TMP/sdk" "stub: newest build-tools used" 0 "$TMP/fake.apk" "$TMP/match"
mkstub "$TMP/sdk2/build-tools/9.0.0/apksigner" 0 old "$real"
mkstub "$TMP/sdk2/build-tools/34.0.0/apksigner" 0 old "$other"
sexpect "" "$TMP/sdk2" "stub: older build-tools ignored" 1 "$TMP/fake.apk" "$TMP/match"
sexpect "" "$TMP/empty-sdk" "stub: no apksigner found" 1 "$TMP/fake.apk" "$TMP/match"
expect_out "stub: no apksigner found message" "apksigner not found"

# ---- apksigner 37 format and fail-closed cases ----
mkstub "$TMP/st/v2one" 0 v2 "$real"
sexpect "$TMP/st/v2one" "" "stub: v2 one signer, match" 0 "$TMP/fake.apk" "$TMP/match"
mkstub "$TMP/st/v2other" 0 v2 "$other"
sexpect "$TMP/st/v2other" "" "stub: v2 one signer, other digest" 1 "$TMP/fake.apk" "$TMP/match"

mkraw "$TMP/st/v23" <<EOS
Number of signers: 1
V2 Signer: certificate SHA-256 digest: $real
V3.0 Signer: certificate SHA-256 digest: $real
EOS
sexpect "$TMP/st/v23" "" "stub: v2 and v3.0 same digest" 0 "$TMP/fake.apk" "$TMP/match"

mkraw "$TMP/st/rot" <<EOS
Number of signers: 1
V3.1 Signer: (minSdkVersion=33, maxSdkVersion=2147483647) certificate SHA-256 digest: $other
V3.0 Signer: (minSdkVersion=24, maxSdkVersion=32) certificate SHA-256 digest: $real
EOS
sexpect "$TMP/st/rot" "" "stub: rotation shape" 1 "$TMP/fake.apk" "$TMP/match"
expect_out "stub: rotation message" "signers report different certificates"

mkraw "$TMP/st/v2n" <<EOS
Number of signers: 1
V2 Signer #1: certificate SHA-256 digest: $real
V2 Signer #2: certificate SHA-256 digest: $other
EOS
sexpect "$TMP/st/v2n" "" "stub: V2 Signer #2 other digest" 1 "$TMP/fake.apk" "$TMP/match"
expect_out "stub: V2 Signer #2 message" "signers report different certificates"

mkraw "$TMP/st/stamp" <<EOS
Number of signers: 1
Signer #1 certificate SHA-256 digest: $real
Source Stamp Signer certificate SHA-256 digest: $other
EOS
sexpect "$TMP/st/stamp" "" "stub: source stamp other digest" 1 "$TMP/fake.apk" "$TMP/match"

mkraw "$TMP/st/n2" <<EOS
Number of signers: 2
Signer #1 certificate SHA-256 digest: $real
EOS
sexpect "$TMP/st/n2" "" "stub: count 2, one matching digest" 1 "$TMP/fake.apk" "$TMP/match"
expect_out "stub: count 2 message" "expected exactly one signer, found 2"

mkraw "$TMP/st/nbig" <<EOS
Number of signers: 99999999999999999999
Signer #1 certificate SHA-256 digest: $real
EOS
sexpect "$TMP/st/nbig" "" "stub: overflowing count" 1 "$TMP/fake.apk" "$TMP/match"

mkraw "$TMP/st/nx" <<EOS
Number of signers: x
Signer #1 certificate SHA-256 digest: $real
EOS
sexpect "$TMP/st/nx" "" "stub: non-numeric count" 1 "$TMP/fake.apk" "$TMP/match"

mkraw "$TMP/st/nocount" <<EOS
Signer #1 certificate SHA-256 digest: $real
EOS
sexpect "$TMP/st/nocount" "" "stub: no count line, matching digest" 1 "$TMP/fake.apk" "$TMP/match"
expect_out "stub: no count line message" "expected exactly one 'Number of signers' line, found 0"

mkraw "$TMP/st/n11" <<EOS
Number of signers: 1
Number of signers: 1
Signer #1 certificate SHA-256 digest: $real
EOS
sexpect "$TMP/st/n11" "" "stub: two count lines" 1 "$TMP/fake.apk" "$TMP/match"
expect_out "stub: two count lines message" "expected exactly one 'Number of signers' line, found 2"

mkraw "$TMP/st/nodigest" <<EOS
Number of signers: 1
Signer #1 certificate DN: CN=stub
EOS
sexpect "$TMP/st/nodigest" "" "stub: count 1, no digest line" 1 "$TMP/fake.apk" "$TMP/match"
expect_out "stub: no digest message" "no certificate digest reported"

mkraw "$TMP/st/inject" <<EOS
Number of signers: 1
Signer #1 certificate DN: CN=x
Signer #1 certificate SHA-256 digest: $real
Signer #1 certificate SHA-256 digest: $other
EOS
sexpect "$TMP/st/inject" "" "stub: injected matching line beside other digest" 1 "$TMP/fake.apk" "$TMP/match"

cat >"$TMP/st/vonly" <<EOS
#!/bin/sh
case " \$* " in
  *" -v "*) echo 'Number of signers: 1' ;;
esac
echo 'Signer #1 certificate SHA-256 digest: $real'
EOS
chmod +x "$TMP/st/vonly"
sexpect "$TMP/st/vonly" "" "stub: count printed only with -v" 0 "$TMP/fake.apk" "$TMP/match"

exit "$FAIL"
