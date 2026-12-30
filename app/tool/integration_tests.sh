#!/usr/bin/env bash
# Runs every test in app/integration_test on a phone or on the emulator, one
# file at a time, and writes the metrics the tests print to a report.
#
#   bash tool/integration_tests.sh            # the connected phone, or the emulator
#   bash tool/integration_tests.sh <device>   # a device id from `adb devices`
#
# With no device connected it starts the emulator AVD (default wit_api36; set
# AVD to change it) without a window, and stops it at the end.
#
# Each file runs on its own: with several files in one `flutter test` call,
# the second fails with "Failed to start Dart Development Service".
set -u

cd "$(dirname "$0")/.."
SDK="${ANDROID_SDK:-/c/dev/worktools/android}"
FLUTTER="${FLUTTER:-/c/dev/worktools/flutter/bin/flutter}"
ADB="$SDK/platform-tools/adb"
AVD="${AVD:-wit_api36}"
REPORT="${REPORT:-build/integration_metrics.txt}"
mkdir -p "$(dirname "$REPORT")"

started=""
device="${1:-}"
if [ -z "$device" ]; then
  device="$("$ADB" devices | awk 'NR > 1 && $2 == "device" { print $1; exit }')"
fi
if [ -z "$device" ]; then
  echo "No device: starting the emulator $AVD"
  "$SDK/emulator/emulator" -avd "$AVD" -no-window -no-audio -no-boot-anim \
    -gpu swiftshader_indirect -memory 3072 -no-snapshot-save >/dev/null 2>&1 &
  started=$!
  "$ADB" wait-for-device
  device="$("$ADB" devices | awk 'NR > 1 && $2 == "device" { print $1; exit }')"
fi
stop() { [ -n "$started" ] && "$ADB" -s "$device" emu kill >/dev/null 2>&1; }
trap stop EXIT

# Wait for the boot to finish, then a little more: just after boot adb can
# drop offline for a moment.
for _ in $(seq 1 90); do
  [ "$("$ADB" -s "$device" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break
  sleep 5
done
sleep 10

emulator=false
[ "$("$ADB" -s "$device" shell getprop ro.kernel.qemu 2>/dev/null | tr -d '\r')" = 1 ] && emulator=true
[ "$("$ADB" -s "$device" shell getprop ro.boot.qemu 2>/dev/null | tr -d '\r')" = 1 ] && emulator=true
model="$("$ADB" -s "$device" shell getprop ro.product.model | tr -d '\r')"
android="$("$ADB" -s "$device" shell getprop ro.build.version.release | tr -d '\r')"
abi="$("$ADB" -s "$device" shell getprop ro.product.cpu.abi | tr -d '\r')"

{
  echo "Integration tests, $(date '+%Y-%m-%d %H:%M')"
  echo "Device: $device, $model, Android $android, $abi, emulator: $emulator"
  echo
} >"$REPORT"

failed=0
for file in integration_test/*_test.dart; do
  echo "== $file"
  log="$(mktemp)"
  if "$FLUTTER" test "$file" -d "$device" --dart-define=EMULATOR=$emulator >"$log" 2>&1; then
    result=passed
  else
    # A download or debug-service failure: retry once before counting it.
    if grep -q "Failed to start Dart Development Service\|device offline" "$log" &&
      "$FLUTTER" test "$file" -d "$device" --dart-define=EMULATOR=$emulator >"$log" 2>&1; then
      result="passed (second try)"
    else
      result=FAILED
      failed=1
    fi
  fi
  {
    echo "$file: $result"
    # Metric lines start with a known word; failures show what was expected.
    grep -E "^(Argon2id|Compress|Export|Import) |^\s+(Expected|Actual):" "$log" | sed 's/^/  /'
  } | tee -a "$REPORT"
  [ "$result" = FAILED ] && tail -30 "$log"
  rm -f "$log"
done

echo
echo "Report: $(pwd)/$REPORT"
exit $failed
