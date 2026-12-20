# Windows and Android toolchain

Verified on 2026-12-20: a new Flutter app built successfully as a debug APK with this setup.

| Component | Version | Location |
|---|---|---|
| Flutter (Dart 3.14.3) | 3.50.3 stable | `C:\dev\worktools\flutter` |
| JDK | 17.0.3 | `C:\dev\worktools\java\jdk-17.0.3` |
| Android platform, build-tools | 36, 36.0.0 | `C:\dev\worktools\android` |
| Android NDK | 28.2.13676358 | `C:\dev\worktools\android\ndk` |
| Command-line tools | 24.0 | `C:\dev\worktools\android\cmdline-tools\latest` |

Flutter's own settings (`flutter config`) store the SDK and JDK paths, so `flutter` commands need no environment variable. The system `JAVA_HOME` points to JDK 25; set it to JDK 17 when running Gradle or the SDK manager directly.

## Known problem: packages "not found"

With command-line tools 24.0 on Windows, installing a package whose name contains a semicolon fails, for example `Package ndk not found. Package 28.2.13676358 not found.` The name appears to be split at the semicolon. Automatic installs during a Flutter build fail the same way: `Android sdkmanager did not install NDK ...`.

**Fix**: install the package with the older manager kept beside the SDK (Git Bash, after setting `JAVA_HOME` to JDK 17):

```bash
cmd //c "C:\\dev\\worktools\\android-command-line-tools\\bin\\sdkmanager.bat --sdk_root=C:\\dev\\worktools\\android ndk;28.2.13676358"
```

Expect this again when a Flutter upgrade or a plugin needs another NDK, CMake or platform version.
