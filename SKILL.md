---
name: install
description: Build an Android APK from a React Native or Expo project and put it in the Downloads folder, ready to install on a phone. Use when the user types /install, or asks to build an APK, make an installable build, get the app onto their phone, test on a real device, or "build it so I can install it". Works for bare React Native, Expo (managed or prebuilt) and monorepos. Checks the machine first and, if Java or the Android SDK is missing, walks through setting them up. Android only; it does not build iOS apps or upload to a store.
argument-hint: "[project-dir] [--debug] [--variant <name>] [--all-abis] [--install] [--out <dir>] [--clean]"
license: MIT
---

# install

Turns the React Native app in front of you into an APK file in the user's Downloads folder.

Three scripts do the work. Run them; do not retype their logic.

| Script | What it does | Changes the machine? |
|---|---|---|
| `scripts/doctor.sh` | Reports whether a build can start: Node, JDK, Android SDK, licences, disk, memory | No |
| `scripts/setup-android.sh` | Installs the Android SDK command-line tools and accepts the SDK licences | Yes, needs consent |
| `scripts/build-apk.sh` | Finds the app, generates the Android project if needed, builds, copies the APK to Downloads | Writes build output only |

Paths below are relative to this skill's directory.

## Workflow

### 1. Check the environment

```sh
scripts/doctor.sh
```

If it ends with `Ready to build`, go to step 3. Otherwise fix what it lists as `MISSING` (step 2). `warn` lines do not block a build; mention them only if the build later fails for that reason.

### 2. Set up what is missing

Do this only for the lines `doctor.sh` reports. See [Setting up the environment](#setting-up-the-environment). Two rules:

- **Ask before installing.** Setting up downloads several gigabytes and accepts Google's Android SDK licence on the user's behalf. Tell them what will be downloaded, roughly how large it is and where it goes, and wait for a yes. Never pass `--accept-licenses` without one.
- **Do not install a JDK with `sudo` yourself.** Give the user the command for their system and let them run it.

Run `scripts/doctor.sh` again afterwards.

### 3. Build

```sh
scripts/build-apk.sh [project-dir] [options]
```

Pass the directory the user is working in, or nothing to use the current one. In a monorepo the script finds the package that depends on `react-native`; if there is more than one it lists them and exits with code 2, so ask which and pass that path.

A first build compiles React Native's native code and takes 15 to 40 minutes. **Run it in the background** and tell the user it has started and where the APK will land. Later builds take a minute or two.

Options, passed through from the user's request:

| Option | Use when |
|---|---|
| `--debug` | They want the debug variant. Default is `release`, which is what a tester should install: it bundles the JavaScript and runs without a dev server. |
| `--variant <name>` | The project has flavours or extra build types, such as `stagingRelease`. |
| `--all-abis` | The APK must run on emulators or old 32-bit phones. Default is `arm64-v8a` only, which covers current phones and builds faster. |
| `--install` | A phone is attached over USB with debugging on and they want it installed straight away. |
| `--out <dir>` | The APK should go somewhere other than Downloads. |
| `--clean` | A previous build left stale output. Slower; do not use by default. |

The script itself: generates `android/` with `expo prebuild` when an Expo project has none, writes `android/local.properties` if it is absent, raises Gradle's memory for the run, and retries up to three times when a download drops.

### 4. Report

When it finishes, tell the user:

- the full path of the APK, its size, and that it is in Downloads
- how it is signed, if the script printed a `Signing:` line
- how to get it onto the phone: copy the file across and open it (allowing installs from unknown sources), or attach the phone and rerun with `--install`

If the build failed, the script prints Gradle's "What went wrong" block and the log path. Read the log, match it against [Troubleshooting](#troubleshooting), fix the cause and run the build again. Do not report success until the script has printed an `APK:` line.

## Setting up the environment

A build needs three things: Node.js, a JDK, and the Android SDK.

### Node.js

Version 20 or newer. A project that already has `node_modules` has it. Otherwise install from https://nodejs.org or with the system's version manager.

If the script says dependencies are not installed, run the install command it names (`bun install`, `pnpm install`, `yarn install` or `npm install`) in the project, then build again.

### JDK 17 or 21

React Native's Android build needs a full JDK, not a JRE. JDK 17 works for every current React Native version; 21 works for recent ones.

| System | Command for the user to run |
|---|---|
| macOS | `brew install --cask zulu@17` |
| Debian, Ubuntu | `sudo apt install openjdk-17-jdk` |
| Fedora | `sudo dnf install java-17-openjdk-devel` |
| Arch | `sudo pacman -S jdk17-openjdk` |
| Any, with mise | `mise use -g java@21` |
| Any, with SDKMAN | `sdk install java 17.0.13-tem` |

If several JDKs are installed, point `JAVA_HOME` at the right one before building.

### Android SDK

If Android Studio is installed, the SDK is already there (`~/Android/Sdk` on Linux, `~/Library/Android/sdk` on macOS) and only the licences may need accepting.

Otherwise, after the user agrees:

```sh
scripts/setup-android.sh --accept-licenses
```

Run without the flag, it prints what it would do and changes nothing; use that to show the user. With the flag it:

1. downloads the Android command-line tools (about 170 MB) from `dl.google.com`
2. unpacks them into `<sdk>/cmdline-tools/latest`
3. accepts the SDK licence agreements
4. installs `platform-tools` (adb)

It does not download the platform, build-tools, NDK or CMake. Gradle fetches the exact versions the project asks for during the first build, another 2 to 4 GB, which is why the licences must be accepted first.

Use `--sdk <dir>` to put the SDK somewhere else. The scripts find the SDK through `ANDROID_HOME`, `ANDROID_SDK_ROOT` or the two default locations, so editing the shell profile is optional.

Windows is not supported by these scripts. Use WSL, or install Android Studio and build with `gradlew.bat` by hand.

## Troubleshooting

| What the log says | Cause | Fix |
|---|---|---|
| `Metaspace`, `Java heap space`, `GC overhead limit exceeded` | Gradle ran out of memory, usually in the R8 shrink step | The script already raises the limits. If it still fails, close other programs, or set `org.gradle.jvmargs` higher in `android/gradle.properties`. |
| `Read timed out`, `Could not GET`, `Could not HEAD` | A dependency download dropped | The script retries three times. If it keeps failing, the network is the problem; run again later. Nothing already downloaded is lost. |
| `SDK location not found` | No `local.properties` and no `ANDROID_HOME` | Run `doctor.sh`. The build script writes `local.properties` itself when it can find the SDK. |
| `License for package ... not accepted` | SDK licences missing | `scripts/setup-android.sh --accept-licenses`, with the user's agreement. |
| `Unsupported class file major version` | The JDK is newer than the project's Gradle supports | Use JDK 17: set `JAVA_HOME` to it and rebuild. |
| `No matching variant` or `Task 'assembleX' not found` | Wrong variant name | List them with `cd android && ./gradlew :app:tasks --all \| grep assemble` and pass the right one to `--variant`. |
| `expo prebuild failed` | A config plugin or `app.json` error | Read the message; it names the plugin or field. Fix the project, then rebuild. |
| `INSTALL_FAILED_UPDATE_INCOMPATIBLE` on install | The phone has a copy signed with a different key | Uninstall that copy first. This erases its data, so tell the user before doing it. |
| `CMake`, `ninja` or `ndk` errors on the first build | Native toolchain download was interrupted | Delete the half-downloaded folder under `<sdk>/ndk` or `<sdk>/cmake` and rebuild. |

## Things to tell the user without being asked

- **Signing.** React Native's template signs release builds with the debug key until the project configures its own. That APK installs on any phone for testing, but the Play Store rejects it, and it cannot update a copy installed from the store.
- **`expo prebuild` writes files.** It creates `android/` and may touch `package.json`. If `android/` is not in `.gitignore`, say so rather than committing it.
- **Environment values are baked in.** `EXPO_PUBLIC_*` and similar values are read at build time. An APK built with local settings points at local services.
- **This is not a store build.** For the Play Store the project needs an upload key and an `.aab`, which this skill does not produce.
