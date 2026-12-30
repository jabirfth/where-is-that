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
| Export, 1,000 items and 200 photos of 4.6 MB, photos as kept | 68.1 s; 931 MB file | under 1 min on the owner's phone (increment 6, SC-004) |
| Export, same, photos compressed | 43.5 s; 88 MB file | under 4 min on the phone |
| Import of the file with photos as kept, into an empty phone | 50.5 s | under 2 min on the phone |
| Import of the compressed file, after the other one | 4.6 s (everything already there) | as above |

All four tests pass (export and import measured on 2026-12-30, the others earlier the same day).

The emulator uses the PC's processor, which is faster than a phone's. So its Argon2id time is below the 0.5 s floor, which only a phone can confirm. The test reads `--dart-define=EMULATOR=true`, which the script sets on an emulator, and then checks only the 2 s ceiling. Use the emulator to catch a regression; phone timings stay the reference.

The export with photos as kept spends its time writing 931 MB: the emulator's virtual disk is slow, and the export copies every photo once into the file. It is over the phone's 1-minute target, so the owner's phone timing (quickstart check) decides SC-004. Compressing a photo takes about 0.25 s on the emulator, which is why the compressed export, with ten times less to write, is faster here.
