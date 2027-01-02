---
name: android-sideload-apps
description: Use when creating, changing or releasing one of Ian's personal Android apps, which are sideloaded from GitHub Releases.
---

# Personal Android apps

Ian's phone is a Galaxy Z Fold 8 (Android 16, API 36). Apps are installed from GitHub Releases,
not the Play Store. Every push to `main` builds, signs and publishes a release.

## App shape

- Use framework widgets and as few dependencies as possible. Set `compileSdk` and `targetSdk` to
  36 and `minSdk` to 34.
- Build a native app when something must keep running with the screen locked. A web page stops
  soon after it leaves the foreground.
- Background audio needs a `mediaPlayback` foreground service with a Stop action in its
  notification. Declare `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, `WAKE_LOCK`
  and `POST_NOTIFICATIONS`, and request the last one at runtime.
- The app must work without Ian changing battery settings.

## Releases

Set this up before the first install:

1. Copy `assets/release.yml` to `.github/workflows/release.yml` and set `APP`.
2. In `app/build.gradle.kts`, read `BUILD_NUMBER` for `versionCode` and `versionName`, and
   `KEYSTORE_FILE` and `KEYSTORE_PASSWORD` for release signing.
3. Create one signing key per app with `keytool -genkeypair -storetype PKCS12`. Store it in the
   repository secrets `KEYSTORE_B64` and `KEYSTORE_PASSWORD`, and have Ian back up both. Android
   only installs an update signed with the same key, so losing it means uninstalling the app.
4. Push, wait for the run with `gh run watch`, and confirm the release has the APK.

Never put a key that unlocks anything else, such as a shared SOPS age key, in an app's secrets.
An existing app keeps its signing key when it moves to this workflow.

## Install instructions

The APK name stays the same, so this link always gets the newest version:
`https://github.com/<owner>/<repo>/releases/latest/download/<app>.apk`

Put it in the README with these steps: open it in Firefox while signed in to GitHub, open the
download, allow Firefox to install unknown apps the first time, then tap Install.

## Local builds

Use JDK 21 and the SDK in `~/.local/android-sdk` with the repository's Gradle wrapper:

```sh
export JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64 ANDROID_HOME=~/.local/android-sdk
./gradlew assembleRelease
```
