# Private state on bridged views

Stock skipstone refuses a `private` `@State` / `@FocusState` / `@GestureState` /
`@AppStorage` / `@Environment` on a bridged view (`kotlinBridgeStatePrivate`, "Private
state property 'x' cannot be bridged to Android"). Its generated Kotlin syncs each such
property through Swift extension methods in `<View>_Bridge.swift` that read `$x`, and a
private `$x` is invisible from that file.

The Android build now uses a skipstone fork that finds those properties **at runtime**,
the way SwiftUI does, so their visibility no longer matters.

## How it works

- **skip-fuse-ui** (`Sources/SkipSwiftUI/Properties/`): `State`, `FocusState`,
  `GestureState`, `AppStorage` and `Environment` conform to `BridgedStateProperty` /
  `BridgedAppStorageProperty` / `BridgedEnvironmentProperty`, which expose their sync
  entry points. `DynamicPropertyDiscovery.swift` lists, once per view type, the fields of
  those types with the runtime's field reflection (`swift_reflectionMirror_recursive*`,
  the entry points behind the stdlib's `_forEachField`, whose SPI Apple's SDKs strip) and
  caches their offsets. A custom `DynamicProperty` struct is walked into, as SwiftUI does.
- **skipstone** (`KotlinBridgeToKotlinVisitor.swift`): a view with any state or
  environment attribute gets one generic loop in `Evaluate` — kind codes from
  `Swift_dynamicPropertyKinds`, then per index a `rememberSaveable` inside
  `key(i)` (state, app storage) or an environment lookup — and seven fixed-name
  external functions that forward to skip-fuse-ui. The per-name `Java_initState_<name>`
  helpers, and a generic view's per-name closures, are gone.

`@ScaledMetric` is not state to skipstone at all — skip-fuse-ui's is a plain stored
value — so it never needed to be internal.

Still out of reach: a private **type** (a `private struct` ViewModifier) — the bridge
names it from another file. And skipstone emits the loop only for a view with at least
one recognised attribute, so a view whose only state is inside a custom wrapper (e.g.
`@Default`) is still unbridged.

## How it is wired

`Scripts/Android/skip-forks.sh`, sourced by every script that runs Gradle, sets
`SKIPLOCAL` (the skipstone checkout skip builds its plugin from) and `FA_SKIP_FORKS`
(local `skip`, `skip-fuse-ui`, `skip-web`, `Kingfisher` checkouts, which `Package.swift`
and `FAKit/Package.swift` then use by path). `skip` itself must come by path: SwiftPM
refuses a version-pinned package that depends on an unversioned one. Unset, as in Xcode,
everything resolves from GitHub as before — so **iOS builds FAKit with the stock
skipstone**, and FAKit's state properties stay internal. See [forks.md](forks.md).

## Why this design (measured 2026-09-26)

Two tracks were built and compared: **A**, the runtime discovery above, and **B**, a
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
