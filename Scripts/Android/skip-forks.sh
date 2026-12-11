# Sourced by the scripts that run Gradle. Builds against local fork checkouts
# rather than their GitHub `android` branches: FA_SKIP_FORKS is the directory
# holding skip, skip-fuse-ui, skip-web and Kingfisher (read by Package.swift and
# FAKit/Package.swift), and SKIPLOCAL a skipstone source checkout, which skip's
# own manifest then builds its plugin from in place of the prebuilt binary.
# Override either per worktree.

export FA_SKIP_FORKS="${FA_SKIP_FORKS:-$HOME/Development/SkipForks/wt/private-state-by-name-app}"
export SKIPLOCAL="${SKIPLOCAL:-$HOME/Development/SkipForks/wt/private-state-by-name-app/skipstone}"
# gradle-env.sh points SKIP_COMMAND_OVERRIDE at the pinned prebuilt CLI, which the plugin
# would run in place of SKIPLOCAL's transpiler. Build skip from SKIPLOCAL (same version)
# for `skip skipstone`, the plugin's command; the rest needs the prebuilt's closed-source
# SkipDriveExternal, so a generated dispatcher sends everything else there.
[[ -x "$SKIP_COMMAND_OVERRIDE" ]] || { echo "error: source gradle-env.sh first" >&2; exit 1; }
( cd "$FA_SKIP_FORKS/skip" && swift build -c release --product skip -q ) \
    || { echo "error: could not build skip from $SKIPLOCAL" >&2; exit 1; }
dispatch="$FA_SKIP_FORKS/.fa-skip-dispatch"
printf '#!/bin/sh\n[ "$1" = skipstone ] && exec "%s" "$@"\nexec "%s" "$@"\n' \
    "$FA_SKIP_FORKS/skip/.build/release/skip" "$SKIP_COMMAND_OVERRIDE" > "$dispatch"
chmod +x "$dispatch"
export SKIP_COMMAND_OVERRIDE="$dispatch"
# Build slots of their own: in the shared pool, stock-skipstone worktrees rewrite a
# slot's checkouts and transpiled Kotlin between our builds, and SkipFoundation then
# fails to compile on a mix of the two.
export FA_ANDROID_SLOTS_DIR="${FA_ANDROID_SLOTS_DIR:-$HOME/Library/Developer/Xcode/DerivedData/android-slots-forks}"

for dir in "$FA_SKIP_FORKS"/{skip,skip-fuse-ui,skip-web,Kingfisher} "$SKIPLOCAL"; do
    [[ -f "$dir/Package.swift" ]] || { echo "error: no package at $dir" >&2; exit 1; }
done
