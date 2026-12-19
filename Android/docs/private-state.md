# Private state on bridged views

A bridged view's `@State`, `@FocusState`, `@GestureState`, `@AppStorage` and
`@Environment` properties may be `private`, in the app and in FAKit alike. Skip
1.9.27 ([skip #757](https://github.com/skiptools/skip/pull/757)) generates the lookup
and skip-fuse-ui 1.19.5 ([#165](https://github.com/skiptools/skip-fuse-ui/pull/165))
provides it; our skip-fuse-ui fork includes #165. Earlier, skipstone refused a private
one (`kotlinBridgeStatePrivate`, "Private state property 'x' cannot be bridged to
Android"): it syncs each such property through Swift extension methods in
`<View>_Bridge.swift` that read `$x`, and a private `$x` is invisible from that file.

When a caller sets a private `@State`, give the view an initializer that seeds it with
`State(initialValue:)` (as `ImageLoadFailureView` does) rather than leaving it internal.

## How it works

The per-name bridge stays; only a private property's helpers reach it through
`Java_bridgedProperty(self, "_x")` (skip-fuse-ui, `Properties/BridgedDynamicProperty.swift`)
instead of `$x`. The lookup is a `Mirror` search by label, so a view with a custom
`customMirror`, or private state declared in a superclass, is not found and fails at
runtime with a `fatalError` naming the property. To check a build, grep the bridges in
the build slot for `Java_bridgedProperty`
([shared-sources.md § Checking a generated bridge](shared-sources.md#checking-a-generated-bridge));
69 used it on 2026-12-17, FAKit's three included.

`@ScaledMetric` is not state to skipstone at all, since skip-fuse-ui's is a plain stored
value, so it never needed to be internal. `@Default`
(`Helpers/Android/AndroidDefault.swift`) is a plain wrapper over a cached `AppStorage`,
not a `DynamicProperty`, so it is unaffected.

Still out of reach: a private **type** (a `private struct` ViewModifier), because the
bridge names it from another file.

## Cost

Measured 2026-11-01 (profile builds, 28 s Followed-feed scroll, two runs per arm): the
private-state JNI entries are 0.067–0.073 % of app CPU by name, about 0.37 ms per
second. Half of it is `Mirror` itself, the rest boxing `self` into `Any` and JNI;
`FALink`'s `navigationStream` environment dominates.

## History

From 2026-09-27 to 2026-12-17 the Android build ran these patches from local checkouts
(`Scripts/Android/skip-forks.sh`, `SKIPLOCAL`, a separate build-slot pool), while iOS
built FAKit with the stock skipstone, which kept FAKit's state internal.

The first design, skip-fuse-ui #151 + skipstone #282 (closed), switched a view with any
private state to one generic loop over fields found once per type with `_forEachField`
and cached by offset. Per lookup it took 176 ns against Mirror's 2–11 µs, and its
private-state entries were 0.003–0.012 % of app CPU. Against the stock build its frame
and cold-start numbers stayed inside run-to-run spread. marcprux found it too long, and
by name the change shrank to skipstone +17/−12 and a ~20-line lookup in place of a
193-line discovery file.
