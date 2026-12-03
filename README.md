# install

A [Claude Code](https://claude.com/claude-code) skill that builds an Android APK from a React Native or Expo project and puts it in your Downloads folder.

```
/install                      # build the app in the current project
/install apps/mobile          # a specific app in a monorepo
/install --install            # build, then install on the phone attached over USB
/install --debug              # debug variant instead of release
/install --all-abis           # every CPU architecture, not just arm64
/install --variant stagingRelease --out ~/builds
```

Plain language works too: "build me an APK so I can test on my phone", "get this onto my Android".

When it finishes you get a file such as `~/Downloads/MyApp-1.4.0-release-arm64.apk`, with its size, checksum and how it is signed.

## Why

Getting from "it runs in the simulator" to "it is on my phone" for the first time means installing a JDK and the Android SDK, accepting licences, generating the native project, and then working out why Gradle ran out of memory forty minutes in. This skill does that sequence the same way each time and knows the failures that come up along the way.

## Install the skill

```sh
git clone https://github.com/sifenfisaha/install.git
cd install
./install.sh
```

`install.sh` links the checkout into `~/.claude/skills/install`, so `git pull` updates the installed skill. Start a new Claude Code session afterwards and type `/install`.

To install somewhere else, set `CLAUDE_SKILLS_DIR`.

## What you need

| Requirement | Notes |
|---|---|
| Linux or macOS | Windows is not supported; use WSL. |
| Node.js 20+ | Already present if the project runs. |
| JDK 17 or 21 | A full JDK. The skill tells you the command for your system; it does not run `sudo` for you. |
| Android SDK | Installed for you, with your consent, if it is missing. |
| About 10 GB free | SDK, NDK and Gradle caches on a first build. |
| 8 GB RAM or more | Less works but is slow. |

You do not need Android Studio.

## How it works

The skill is a `SKILL.md` that tells Claude what to do and three shell scripts that do it. Claude runs the scripts and reads their output; the build logic lives in the scripts, so it behaves the same every time and you can run them yourself without Claude.

```
install/
├── SKILL.md                  instructions Claude follows, setup guide, troubleshooting table
├── install.sh                links this folder into ~/.claude/skills
└── scripts/
    ├── doctor.sh             checks the machine, changes nothing
    ├── setup-android.sh      installs the Android SDK command-line tools
    ├── build-apk.sh          builds the APK and copies it to Downloads
    └── lib.sh                shared helpers
```

### 1. Check: `doctor.sh`

Prints one line per requirement and exits non-zero if a build cannot start.

```
ok       node           v22.11.0
ok       java           JDK 17 (/usr/lib/jvm/java-17-openjdk/bin/java)
MISSING  android-sdk    not found. Set ANDROID_HOME or run setup-android.sh
```

It looks for the SDK in `ANDROID_HOME`, `ANDROID_SDK_ROOT`, `~/Android/Sdk` and `~/Library/Android/sdk`.

### 2. Set up: `setup-android.sh`

Only runs if something is missing, and only after you agree. Claude tells you what will be downloaded and waits for a yes, because the script accepts Google's Android SDK licence on your behalf.

```sh
scripts/setup-android.sh                     # prints what it would do, changes nothing
scripts/setup-android.sh --accept-licenses   # does it
```

It downloads the command-line tools (about 170 MB) from `dl.google.com`, accepts the licences and installs `adb`. It deliberately stops there: the platform, build-tools and NDK versions differ per project, so Gradle downloads the exact ones your project asks for during the first build (another 2 to 4 GB).

### 3. Build: `build-apk.sh`

1. **Finds the app.** The directory you give it, or the current one. If that is a monorepo root, it searches for the package that depends on `react-native`. If there are several, it lists them and stops.
2. **Picks the package manager** from the nearest lockfile (`bun.lock`, `pnpm-lock.yaml`, `yarn.lock`, `package-lock.json`).
3. **Generates the Android project** with `expo prebuild --platform android` when an Expo project has no `android/` folder. Bare React Native projects already have one.
4. **Writes `android/local.properties`** with the SDK path if the file is missing.
5. **Runs Gradle**: `:app:assembleRelease` by default, for `arm64-v8a` only. It raises Gradle's memory for this run (the default 512 MB of metaspace is too little for the R8 shrink step on a current React Native app) and lengthens network timeouts. Neither change is written to your project.
6. **Retries** up to three times if a dependency download drops. Anything already fetched is kept.
7. **Copies the APK** to Downloads as `<Name>-<version>-<variant>-arm64.apk`. The name and version come from `app.json` or `package.json`. An existing file is never overwritten; a number is appended instead.
8. **Installs it**, if you passed `--install` and exactly one phone is attached with USB debugging on.

A first build takes 15 to 40 minutes, most of it compiling React Native's native code. Later builds take a minute or two.

## Things worth knowing

- **Signing.** A release build is signed with the debug key unless your project sets up its own. That is fine for installing on a phone. The Play Store will not accept it, and it cannot update a copy that was installed from the store.
- **`expo prebuild` writes to your project.** It creates `android/` and may edit `package.json`. Check `android/` is in `.gitignore` if you do not want it committed.
- **Environment values are baked in.** `EXPO_PUBLIC_*` values are read at build time, so an APK built with local settings talks to local services.
- **Android only.** No iOS builds, no `.aab`, no store upload.

## Running the scripts without Claude

```sh
scripts/doctor.sh
scripts/build-apk.sh ~/code/my-app --install
```

`scripts/build-apk.sh --help` lists every option.

## If a build fails

`build-apk.sh` prints Gradle's "What went wrong" block and the path of the full log. The common causes and their fixes are in the troubleshooting table in [`SKILL.md`](SKILL.md#troubleshooting): out of memory, dropped downloads, missing licences, a JDK that is too new, a wrong variant name.

## Licence

MIT. See [LICENSE](LICENSE).
