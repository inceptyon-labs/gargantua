#!/usr/bin/env bash
# checks.sh — run CI's lint and test jobs on this Mac.
#
# usage: Scripts/release/checks.sh [REF]     (default: HEAD)
#
# release-interactive.sh runs this before the signed build, because GitHub often
# has no Mac runner free. It checks REF out into a clean worktree, so edits in
# the working tree don't count and every file compiles, which the warning check
# needs. Keep the steps and flags the same as ci.yml's lint and test jobs.
#
# Logs go to .build/release-checks/. A commit that has passed isn't checked
# again; delete .build/release-checks/passed to force it.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT"

log() { printf '==> %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

SHA="$(git rev-parse --verify "${1:-HEAD}^{commit}")"
LOG_DIR="$REPO_ROOT/.build/release-checks"
PASSED="$LOG_DIR/passed"

for tool in swift swiftlint swiftformat python3; do
    command -v "$tool" >/dev/null 2>&1 || die "$tool not found (swiftlint and swiftformat: brew install swiftlint swiftformat)"
done

if [ -f "$PASSED" ] && [ "$(cat "$PASSED")" = "$SHA" ]; then
    log "Checks already passed on ${SHA:0:7}."
    exit 0
fi

PARENT="$(mktemp -d -t gargantua-checks-XXXXXX)"
SRC="$PARENT/src"
cleanup() {
    cd "$REPO_ROOT"
    git -C "$REPO_ROOT" worktree remove --force "$SRC" 2>/dev/null || true
    rm -rf "$PARENT"
    git -C "$REPO_ROOT" worktree prune 2>/dev/null || true
}
trap cleanup EXIT

mkdir -p "$LOG_DIR"
rm -f "$LOG_DIR"/*.log "$PASSED"
log "Checking ${SHA:0:7} in a clean worktree. Logs: $LOG_DIR"
git worktree add --detach "$SRC" "$SHA" >/dev/null 2>&1
cd "$SRC"

# step LOG_NAME DESCRIPTION COMMAND...
# Styling is stripped because SwiftPM colours its output in a terminal session
# even when piped, which would break the greps below.
step() {
    local file="$LOG_DIR/$1.log" what="$2" started=$SECONDS
    shift 2
    log "$what..."
    if "$@" 2>&1 | perl -pe 's/\e\[[0-9;]*m//g; s/\e\]8;;.*?\e\\//g' > "$file"; then
        log "  passed in $((SECONDS - started))s"
        return 0
    fi
    grep -E '✘|error:' "$file" | head -20 >&2 || true
    printf -- '--- end of the log ---\n' >&2
    tail -20 "$file" >&2
    die "$what failed. Full log: $file"
}

# A test filter that matches nothing, or a flag that never reached the compiler,
# still exits 0, so check that a known test ran.
ran() {
    grep -qF "$2" "$LOG_DIR/$1.log" || die "$1: expected test did not run: $2"
}

GATE=(-Xswiftc -Werror -Xswiftc ActorIsolatedCall)

# Swift 6.4 builds one test bundle per target instead of GargantuaPackageTests.
export_coverage() {
    local bundle binaries=()
    for bundle in .build/debug/*.xctest; do
        [ ${#binaries[@]} -eq 0 ] || binaries+=(-object)
        binaries+=("$bundle/Contents/MacOS/$(basename "$bundle" .xctest)")
    done
    xcrun llvm-cov export -format=lcov "${binaries[@]}" \
        -instr-profile .build/debug/codecov/default.profdata \
        -ignore-filename-regex='.build|Tests' > coverage.lcov
    Scripts/coverage-priorities.sh coverage.lcov --fail-under 78
}

step swiftlint   "SwiftLint"                   swiftlint lint --quiet
step swiftformat "SwiftFormat"                 swiftformat --lint .
step sendable    "@unchecked Sendable count"   Scripts/check-unchecked-sendable.sh
step build       "Build without warnings"      Scripts/check-source-warnings.sh --enable-code-coverage "${GATE[@]}"
step tests       "Tests"                       swift test --enable-code-coverage "${GATE[@]}" --skip RealDiskImageTests
step coverage    "Coverage floor (78%)"        export_coverage
step disk-images "Disk image tests"            swift test --enable-code-coverage "${GATE[@]}" --filter RealDiskImageTests
ran  disk-images "Test \"reads the app's version where a disk image mounts, copies nothing, and detaches\" passed"
step licensed    "Tests, licensed build"       env GARGANTUA_LICENSING=1 swift test "${GATE[@]}" --skip RealDiskImageTests
ran  licensed    "Every surface is denied authorization when the gate is blocked"
step licensed-warnings "Licensed build without warnings" Scripts/check-source-warnings.sh --check-log "$LOG_DIR/licensed.log"

printf '%s\n' "$SHA" > "$PASSED"
log "All checks passed on ${SHA:0:7} in $((SECONDS / 60))m $((SECONDS % 60))s."
