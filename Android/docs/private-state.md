# Private state on bridged views

Stock skipstone refuses a `private` `@State` / `@FocusState` / `@GestureState` /
`@AppStorage` / `@Environment` on a bridged view (`kotlinBridgeStatePrivate`, "Private
state property 'x' cannot be bridged to Android"). Its generated Kotlin syncs each such
property through Swift extension methods in `<View>_Bridge.swift` that read `$x`, and a
private `$x` is invisible from that file.

The Android build now uses a skipstone fork that finds those properties **at runtime**,
the way SwiftUI does, so their visibility no longer matters. It is the pair of upstream
topic branches (`feature/private-state-bridging` in skip-fuse-ui and skipstone,
[upstreaming.md](upstreaming.md)) cherry-picked onto our `android` forks.

Upstream took a smaller design instead: a by-name lookup, skip-fuse-ui #165 (merged
2026-12-01, in 1.20.0) plus skip #757 (open). This page describes the hybrid patch the
build still runs; [upstreaming.md § skipstone](upstreaming.md#skipstone) has the PR states.

## How it works

It is **hybrid, per view**: a view whose state and environment properties are all
visible to its `_Bridge.swift` keeps stock skipstone's output byte for byte, the per-name
`Java_initState_<name>` helpers. Only a view with at least one `private`/`fileprivate`
such property switches its whole `Evaluate` to the dynamic path.

- **skip-fuse-ui** (`Sources/SkipSwiftUI/Properties/`): `State`, `FocusState`,
  `GestureState`, `AppStorage` and `Environment` conform to `BridgedStateProperty` /
  `BridgedAppStorageProperty` / `BridgedEnvironmentProperty`, which expose their sync
  entry points. `DynamicPropertyDiscovery.swift` lists, once per view type, the fields of
  those types — `_forEachField` on Android, the runtime entry points behind it
  (`swift_reflectionMirror_recursive*`) in the host bridge build, whose Apple SDK strips
  the SPI — and caches their offsets. It does **not** walk into custom `DynamicProperty`
  structs: only the view's own fields count.
- **skipstone** (`KotlinBridgeToKotlinVisitor.swift`): for a switched view, `Evaluate`
  gets one generic loop — kind codes from `Swift_dynamicPropertyKinds`, then per index a
  `rememberSaveable` inside `key(i)` (state, app storage) or an environment lookup —
  and fixed-name external functions that forward to skip-fuse-ui by index.

In this app that is all 37 of FurAffinityUI's `_Bridge.swift` files with state; FAKit's
three bridged views keep the per-name path.

`@ScaledMetric` is not state to skipstone at all — skip-fuse-ui's is a plain stored
value — so it never needed to be internal. `@Default`
(`Helpers/Android/AndroidDefault.swift`) is a plain wrapper over a cached `AppStorage`,
not a `DynamicProperty`, so the lack of recursion does not affect it.

Still out of reach: a private **type** (a `private struct` ViewModifier) — the bridge
names it from another file.

## How it is wired

`Scripts/Android/skip-forks.sh`, sourced by every script that runs Gradle or
`skip android test`, sets `SKIPLOCAL` (the skipstone checkout skip builds its plugin
from) and `FA_SKIP_FORKS` (local `skip`, `skip-fuse-ui`, `skip-web`, `Kingfisher`
checkouts, which `Package.swift` and `FAKit/Package.swift` then use by path). Both default
to `~/Development/SkipForks/wt/upstream-private-state-app/`: skip-fuse-ui and skipstone on
branch `android-upstream-private-state` (the topic commits, cherry-picked so upstream
`main` stays out, on skip-fuse-ui's `android` and skipstone's release tag; refreshed by
merging the next `android` or tag — at skip 1.9.12 now), `skip`, `skip-web` and
`Kingfisher` detached at the app's pins, the latter two with an uncommitted `.package(path: "../skip-fuse-ui")`. `skip`
itself must come by path: SwiftPM refuses a version-pinned package that depends on an
unversioned one. Unset, as in Xcode, everything resolves from GitHub as before — so **iOS
builds FAKit with the stock skipstone**, and FAKit's state properties stay internal. See
[forks.md](forks.md).

`skip-forks.sh` also sets `FA_ANDROID_SLOTS_DIR` to `DerivedData/android-slots-forks`:
in the shared [build-slot](build-and-run.md) pool, a stock-skipstone worktree rewrote a
slot's checkouts and transpiled SkipFoundation between our builds, which then failed to
compile. `clean.sh --all` and `cleanup-worktree.sh` look in the default pool only. FAKit's
own `Package.resolved` is git-ignored: after `rm -rf FAKit/.build`, a stale one pins an
old skip-ui under the refreshed skip-fuse-ui (SkipSwiftUI then fails in `test.sh`), so
delete it with the `.build`.

## Measured against `android` (2026-09-27)

Profile builds on the emulator, **0** = the `android` branch (GitHub pins, prebuilt
skipstone 1.9.11), **N** = the same app code plus the private restorations, on the
topic-branch forks. Order 0a, Na, 0b, Nb, then one more pair 0c, Nc because Na fell
outside arm 0's range; each arm a 28 s scripted Followed-feed scroll under
`profile.sh cpu`, then 5 cold `am start -S -W`.

| | 0a | Na | 0b | Nb | 0c | Nc |
|---|---|---|---|---|---|---|
| janky frames | 20.0 % | 32.6 % | 10.2 % | 10.3 % | 9.4 % | 13.5 % |
| p90 / p99 | 48 / 150 ms | 31 / 36 ms | 27 / 36 ms | 24 / 32 ms | 26 / 42 ms | 26 / 34 ms |
| cold start, median of 5 | 334 ms | 257 ms | 236 ms | 250 ms | 255 ms | 254 ms |
| dynamic path, inclusive | — | 0.024 % | — | 0.035 % | — | 0.016 % |

Na is the outlier: a WebView was drawing throughout (`Chrome_InProcGp` 13.2 % of
samples, against ≤ 1 % in the 0 arms and Nb), which accounts for its doubled frame count
and deadline misses without slow UI-thread frames; the web layer is FAKit's, on the
per-name path and byte-identical in both arms. The other two N arms sit inside arm 0's
spread on every row. No `_forEachField` samples in any arm: discovery runs once per view
type, before the scroll.

Generated code: FurAffinityUI's `_Bridge.swift` 312 → 273 KB (−12.5 %), its Kotlin
191 → 207 KB (+8.2 %); FAKit's unchanged. Profile APK +180 KB (+0.16 %).

Not covered: what moved to the dynamic path with the `android` merge of 2026-10-09 —
`AndroidRootView`, `SubmissionsTabView`, `StagedDeletionUndoSnackbar`, `DarkModeGlow`,
`CommentView`, `ContinueThreadRow`. Each was on the per-name path in these runs or did
not exist yet.

## Why runtime discovery (measured 2026-09-26, on the prototype)

Two tracks were built and compared: **A**, runtime discovery for *every* view (the
prototype: no per-name path, walking into custom `DynamicProperty` structs), and **B**, a
`Mirror(reflecting:).descendant("_x")` lookup for private properties only, internal ones
keeping `$x`.

Per lookup, profile build on the emulator (100k iterations, host numbers alike):

| | 1 field | 8 fields, first / middle / last | 16 fields, first / middle / last |
|---|---|---|---|
| direct `$x` | 0.3 ns | 0.3 ns | 0.3 ns |
| B, Mirror | 2.1 µs | 2.1 / 4.5 / 6.1 µs | 2.1 / 6.8 / 10.8 µs |
| A, cached descriptor | 176 ns | 178–181 ns | 176–192 ns |

A type's descriptor costs 9–158 µs once. Mirror boxes every child into `Any` and
searches linearly, so B misses the ≲2 µs target nearly everywhere; fixing it means
adopting A's cache, at which point it is A dispatched by name.

Call rate, A, scripted Followed-feed scroll (28 s): 22 `Evaluate`s of stateful views and
33 property syncs per second — 0.3 ms of Swift time per second including the sync work
stock also does, 1.2 ms in the worst second: ≤ 20 µs a frame.

0-A-B-0 CPU profiles of the same scroll: no samples in `swift_reflectionMirror*` in any
arm; the state-bridge entry points are ~0.05 % inclusive in both 0 and A. Janky frames
12.0 % / 12.4 % / 19.8 % / 10.6 % — A sits inside stock's run-to-run spread; B made zero
Mirror calls during the scroll (only its two canary views used it), so its figure is
session drift, not the lookup.

Generated code: `_Bridge.swift` 261 → 223 KB (the per-name helpers go), transpiled Kotlin
165 → 176 KB. The skipstone change is +77/−174 lines of source; B's was +21/−12.

## Cost: building skipstone from source

`SKIPLOCAL` makes every SwiftPM build that runs the plugin compile skipstone — SwiftSyntax
and swift-tools-support-core included. A cold debug build took 6 min 46 s; an
incremental debug build (one file touched) 5 min 23 s. An incremental **release/profile**
build recompiled the tool six times and took 31 min, against 51–57 s with the prebuilt
binary. Moving to a prebuilt fork binary (Step 6 of the plan) removes this.
