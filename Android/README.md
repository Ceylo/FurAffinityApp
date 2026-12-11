# FurAffinity on Android (Skip Fuse)

The Android app is built from the same SwiftUI source as the iOS app using
[Skip](https://skip.dev) (Fuse / native mode). The iOS app is unchanged: it is
still built by `FurAffinity.xcodeproj` and none of its files move.

## Documentation

| Doc | Covers |
|---|---|
| [docs/build-and-run.md](docs/build-and-run.md) | emulator, build, run, debug, test, CI, the build-environment traps, and the [build slots](docs/build-and-run.md#build-slots) the Swift side builds in, shared by every worktree |
| [docs/remote-emulator.md](docs/remote-emulator.md) | the PC's x86_64 emulator, the default device for tests and manual runs: how it is picked, wired and set up |
| [docs/shared-sources.md](docs/shared-sources.md) | guarding, and every rule for writing a file both platforms compile |
| [docs/assets-and-resources.md](docs/assets-and-resources.md) | shared asset-catalog entries, generated launcher/app art |
| [docs/forks.md](docs/forks.md) | the forked dependencies and every patch in them |
| [docs/private-state.md](docs/private-state.md) | private `@State`/`@Environment` on bridged views: the skipstone fork, how it is wired, what it costs |
| [docs/upstreaming.md](docs/upstreaming.md) | sending a fork patch back to its origin project: gates, evidence, PR shape |
| [docs/images.md](docs/images.md) | the Android image pipeline, the shared HTTP client, and why HTTP/2 does not ship |
| [docs/cloudflare-and-login.md](docs/cloudflare-and-login.md) | login, the long-lived hidden WebView, Cloudflare challenges and how one is repaired |
| [docs/screens.md](docs/screens.md) | Followed feed, submission screen, notifications and journals, animation on SkipUI |
| [docs/releasing.md](docs/releasing.md) | update check, release signing, handing a build to testers |
| [docs/crash-reporting.md](docs/crash-reporting.md) | Sentry on both platforms: symbols, consent, tombstones, and how a crash report is verified |
| [docs/analytics.md](docs/analytics.md) | Amplitude on both platforms, and what it does not collect |
| [docs/profiling.md](docs/profiling.md) | the `profile` build, CPU samples, Perfetto traces with signposts, memory logs |

## Layout

```
Package.swift            Skip Fuse app package (Android build only)
Skip.env                 shared app identity (name, version, package)
Android/                 generated Android app shell + Gradle project
  build-slots/             the settings plugin that builds the Swift side in a shared slot
Darwin/                  generated iOS bridge project used by `skip` tooling
Project.xcworkspace      workspace `skip` drives
FurAffinity/             ALL app sources — and the Skip target's directory
  Android/                 FurAffinityUIRoot.swift (bridged root view + app
                           delegate), AndroidRootView.swift
  Helper Views/Android/    Compose builds of the shared views, next to their
  Helpers/Android/         iOS/ counterparts — see AGENTS.md §Working Notes
  iOS/                     iOS-only sources + Info.plist, entitlements, icons
  Resources/               the Android asset catalog Skip mirrors
  Skip/skip.yml            marks this a native Skip module
Scripts/Android/         emulator, run, debug, test, logs, derived art, release APK
Scripts/iOS/             this worktree's simulator device
Scripts/                 cleanup-worktree.py: a merged worktree and all it left behind
FAKit/                   shared Swift package (cross-compiles, see AGENTS.md)
```

Skip's transpiler walks that whole tree, so every source the Android build must
not compile is wrapped whole-file in `#if !FA_SKIP_MODULE` — the iOS-only files
*and* the plain-SwiftUI screens that are simply not ported yet. **Porting a
screen is deleting its guard.** See
[docs/shared-sources.md](docs/shared-sources.md#why-everything-unported-is-guarded)
for why it must be that flag and not `os(Android)`.

## Prerequisites

```
Scripts/Android/skip checkup              # verifies toolchain (Xcode, Android SDK, Gradle, JDK)
Scripts/Android/skip android sdk install  # if the Android SDK/NDK is missing
Scripts/Android/generate-assets.sh        # derived art (see docs/assets-and-resources.md)
```

## Quick start

Boot an emulator (nothing in the Skip toolchain does it for you), then build, run and
test. Every command is explained in [docs/build-and-run.md](docs/build-and-run.md).

```
Scripts/Android/start-emulator.sh  # boots, waits, never touches the app
Scripts/Android/run.sh             # builds, installs, starts this worktree's app
Scripts/Android/test.sh            # both Android test packages on the emulator
```

Each worktree installs its **own** debug app (its directory name becomes the
`applicationIdSuffix`), so run through `run.sh`, never `skip app launch --android`,
which starts the *unsuffixed* id. `run.sh`'s Gradle build is also the one that compiles
the Darwin bridge: `skip android build` being green does **not** mean the app builds.
The iOS build must stay green at every step.
