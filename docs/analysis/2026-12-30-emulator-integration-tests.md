# Integration tests on the Android emulator

Measured on 2026-12-30. The integration tests in `app/integration_test/` now run on an emulator on the PC, as well as on a phone.

## Emulator

| Item | Value |
|---|---|
| Emulator | Android Emulator 36, `C:\dev\worktools\android\emulator` |
| System image | `system-images;android-36;google_apis;x86_64` (Android 16) |
| Virtual device | `wit_api36`, Pixel 6 profile, 3 GB of memory |
| Acceleration | WHPX (Windows Hypervisor Platform), checked with `emulator -accel-check` |
| Host | Intel Core i7-8550U |

Setup, from Git Bash with `JAVA_HOME` set to JDK 17. The package names contain semicolons, so they go through the older manager (see [the toolchain note](2026-12-20-windows-android-toolchain.md)):

```bash
cmd //c "C:\\dev\\worktools\\android-command-line-tools\\bin\\sdkmanager.bat --sdk_root=C:\\dev\\worktools\\android emulator system-images;android-36;google_apis;x86_64"
echo no | cmd //c "C:\\dev\\worktools\\android\\cmdline-tools\\latest\\bin\\avdmanager.bat create avd -n wit_api36 -k system-images;android-36;google_apis;x86_64 -d pixel_6"
```

## Running the tests

From `app/`:

```bash
bash tool/integration_tests.sh            # the connected phone, or the emulator
bash tool/integration_tests.sh <device>   # a device id from adb devices
```

With no device connected, the script starts `wit_api36` without a window and stops it at the end. It writes the metrics to `app/build/integration_metrics.txt`.

Two problems with Flutter's tools, and how the script avoids them:

- If several test files run in one `flutter test` call, the second one fails with "Failed to start Dart Development Service". The script runs each file on its own.
- Just after boot, adb can lose the device for a moment ("device offline"), and loading fails with the same error. The script waits 10 s after boot and retries a failed file once. Do not use `--no-dds`: it makes the test fail on a missing golden-file stream.

## Metrics

| Test | Emulator, 2026-12-30 | Target |
|---|---|---|
| Argon2id unlock, standard costs (19456 KiB, 2 passes, 1 lane) | 314 to 385 ms over 4 runs | 0.5 to 2 s on a phone (increment 5, T010) |
| 12 MP photo (4000×3000): time, size | 323 to 347 ms; 4,657,007 to 439,781 bytes (9.4 %), 1600×1200 | at most a fifth of the size, 1600 px, no EXIF (increment 4, SC-002) |
| 50 MP photo (8160×6120): time, size | 325 to 370 ms; 13,508,901 to 441,294 bytes (3.3 %), 1600×1200 | as above |

All three tests pass.

The emulator uses the PC's processor, which is faster than a phone's. So its Argon2id time is below the 0.5 s floor, which only a phone can confirm. The test reads `--dart-define=EMULATOR=true`, which the script sets on an emulator, and then checks only the 2 s ceiling. Use the emulator to catch a regression; phone timings stay the reference.
