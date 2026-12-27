#!/usr/bin/env bash
# Scripts/release-interactive.sh — interactive top-level release entry point.
#
# Mirrors the freeport release flow:
#   1. Read current version from `git describe --tags --abbrev=0`.
#   2. Show a numbered menu: patch / minor / major / beta / custom / cancel.
#   3. Confirm the summary.
#   4. Offer to commit any ambient changes (only with explicit consent).
#   5. Bump CHANGELOG.md: rename [Unreleased] → [X.Y.Z] - DATE, prepend a
#      fresh empty [Unreleased] block.
#   6. Commit the CHANGELOG bump.
#   7. Create the annotated git tag vX.Y.Z.
#   8. Prompt to push main, then start GitHub CI on the release commit.
#   9. Run CI's lint and test steps here (Scripts/release/checks.sh). A failure
#      stops the release.
#  10. Build, sign and notarize (Scripts/publish.sh --skip-release).
#  11. Look at GitHub CI. Ask before publishing if one of its jobs failed; a run
#      that is unfinished or got no Mac runner doesn't hold the release up.
#  12. Run Scripts/publish.sh — uploads that build to GitHub Releases, pushes
#      the tag and Casks/gargantua.rb to inceptyon-labs/homebrew-tap.
#
# If HEAD is already on a version tag that isn't published, it offers to pick
# that release up at step 8.
#
# Use Scripts/publish.sh directly when you already created the tag and just
# want the non-interactive build+upload (e.g. recovering from a partial run).

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

# ----- Output helpers -------------------------------------------------------

if [ -t 1 ] && [ "${TERM:-}" != "dumb" ]; then
    BOLD=$'\033[1m'; DIM=$'\033[2m'; CYAN=$'\033[0;36m'; GREEN=$'\033[0;32m'
    YELLOW=$'\033[1;33m'; RED=$'\033[0;31m'; GRAY=$'\033[0;90m'; NC=$'\033[0m'
else
    BOLD=""; DIM=""; CYAN=""; GREEN=""; YELLOW=""; RED=""; GRAY=""; NC=""
fi

log()   { printf '%s==>%s %s\n'   "$CYAN"   "$NC" "$*"; }
ok()    { printf '%s✓%s %s\n'     "$GREEN"  "$NC" "$*"; }
warn()  { printf '%swarn:%s %s\n' "$YELLOW" "$NC" "$*" >&2; }
err()   { printf '%serror:%s %s\n' "$RED"   "$NC" "$*" >&2; }
die()   { err "$*"; exit 1; }

ask_yn() {
    # ask_yn "Prompt" [default-y|default-n]
    local prompt="$1"
    local default="${2:-default-n}"
    local hint reply
    case "$default" in
        default-y) hint="[Y/n]" ;;
        *)         hint="[y/N]" ;;
    esac
    printf '%s %s ' "$prompt" "$hint" >&2
    IFS= read -r reply
    case "$reply" in
        y|Y|yes|YES) return 0 ;;
        n|N|no|NO)   return 1 ;;
        "")
            [ "$default" = "default-y" ] && return 0
            return 1 ;;
        *) return 1 ;;
    esac
}

# ----- Preflight ------------------------------------------------------------

command -v git >/dev/null 2>&1     || die "git not found"
command -v gh >/dev/null 2>&1      || die "gh CLI not installed. brew install gh && gh auth login. See docs/RELEASING.md."
command -v swift >/dev/null 2>&1   || die "swift not found; install Xcode Command Line Tools"
command -v shasum >/dev/null 2>&1  || die "shasum not found (macOS system tool)"
command -v swiftlint >/dev/null 2>&1   || die "swiftlint not found. brew install swiftlint"
command -v swiftformat >/dev/null 2>&1 || die "swiftformat not found. brew install swiftformat"

if ! gh auth status >/dev/null 2>&1; then
    die "gh CLI not authenticated. Run: gh auth login"
fi

CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
if [ "$CURRENT_BRANCH" != "main" ]; then
    warn "current branch is '$CURRENT_BRANCH', not 'main'"
    ask_yn "Continue anyway?" default-n || die "release cancelled"
fi

# ----- Resolve current version ---------------------------------------------

if CURRENT_TAG="$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null)"; then
    CURRENT_VERSION="${CURRENT_TAG#v}"
else
    CURRENT_VERSION="0.0.0"
fi

# Strip any prerelease suffix to compute next-stable bumps cleanly.
BASE_VERSION="${CURRENT_VERSION%%-*}"

if ! [[ "$BASE_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    die "current version '$CURRENT_VERSION' doesn't parse as semver. Tag a starting point manually (e.g. git tag v0.1.0) and re-run."
fi

IFS='.' read -r MAJOR MINOR PATCH <<< "$BASE_VERSION"

PATCH_VERSION="${MAJOR}.${MINOR}.$((PATCH + 1))"
MINOR_VERSION="${MAJOR}.$((MINOR + 1)).0"
MAJOR_VERSION="$((MAJOR + 1)).0.0"
# Beta off the next-patch base, matching the freeport convention.
BETA_VERSION="${PATCH_VERSION}-beta.1"

REPO_SLUG="$(gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null || echo "<unknown repo>")"

# ----- Continue an unfinished release ---------------------------------------
#
# A run that stopped after tagging leaves HEAD on a tag with no published
# release. A draft counts as unfinished: a failed upload leaves one behind.

RESUME=false
if HEAD_TAG="$(git describe --tags --exact-match --match 'v[0-9]*' HEAD 2>/dev/null)"; then
    HEAD_IS_DRAFT="$(gh release view "$HEAD_TAG" --repo "$REPO_SLUG" --json isDraft -q .isDraft 2>/dev/null || true)"
    if [ "$HEAD_IS_DRAFT" != false ]; then
        printf '\n'
        warn "$HEAD_TAG is tagged on this commit but not published"
        if ask_yn "Continue releasing ${HEAD_TAG}?" default-y; then
            RESUME=true
            TAG_NAME="$HEAD_TAG"
            NEW_VERSION="${HEAD_TAG#v}"
        fi
    fi
fi

if [ "$RESUME" = false ]; then

# The release commit gets pushed before the build, so a push that would be
# rejected has to be caught before the tag exists.
if git fetch -q origin "$CURRENT_BRANCH" 2>/dev/null; then
    BEHIND="$(git rev-list --count HEAD..FETCH_HEAD)"
    [ "$BEHIND" = 0 ] || die "origin/$CURRENT_BRANCH has $BEHIND commit(s) you don't have. Pull first, then re-run."
fi

# ----- Menu -----------------------------------------------------------------

printf '\n'
printf '%s%sGargantua release%s\n' "$BOLD" "$CYAN" "$NC"
printf '  Current version: %s%s%s\n' "$CYAN" "$CURRENT_VERSION" "$NC"
printf '  Repository:      %s%s%s\n' "$GRAY" "$REPO_SLUG"      "$NC"
printf '  Branch:          %s%s%s\n' "$GRAY" "$CURRENT_BRANCH" "$NC"
printf '\n'
printf '%sSelect release type:%s\n' "$BOLD" "$NC"
printf '\n'
printf '  %s1)%s Patch  → %s%s%s   (bug fixes)\n'         "$CYAN" "$NC" "$GREEN" "$PATCH_VERSION" "$NC"
printf '  %s2)%s Minor  → %s%s%s   (new features)\n'      "$CYAN" "$NC" "$GREEN" "$MINOR_VERSION" "$NC"
printf '  %s3)%s Major  → %s%s%s   (breaking changes)\n'  "$CYAN" "$NC" "$GREEN" "$MAJOR_VERSION" "$NC"
printf '  %s4)%s Beta   → %s%s%s   (pre-release of next patch)\n' "$CYAN" "$NC" "$GREEN" "$BETA_VERSION" "$NC"
printf '  %s5)%s Custom (e.g. 0.5.0, 0.5.0-beta.2)\n'     "$CYAN" "$NC"
printf '  %s6)%s Cancel\n'                                "$CYAN" "$NC"
printf '\n'
printf 'Choice [1-6]: '
IFS= read -r choice

case "$choice" in
    1) NEW_VERSION="$PATCH_VERSION" ;;
    2) NEW_VERSION="$MINOR_VERSION" ;;
    3) NEW_VERSION="$MAJOR_VERSION" ;;
    4) NEW_VERSION="$BETA_VERSION" ;;
    5)
        printf 'Enter version (e.g. 0.5.0 or 0.5.0-beta.2): '
        IFS= read -r NEW_VERSION
        if ! [[ "$NEW_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-(alpha|beta|rc)\.[0-9]+)?$ ]]; then
            die "invalid version format: $NEW_VERSION"
        fi
        ;;
    6|*)
        log "release cancelled"
        exit 0
        ;;
esac

IS_BETA=false
[[ "$NEW_VERSION" == *"-"* ]] && IS_BETA=true
TAG_NAME="v${NEW_VERSION}"

# ----- Confirm --------------------------------------------------------------

printf '\n'
printf '%sRelease summary%s\n' "$BOLD" "$NC"
printf '  Current:    %s\n' "$CURRENT_VERSION"
printf '  New:        %s%s%s\n' "$GREEN" "$NEW_VERSION" "$NC"
printf '  Tag:        %s\n' "$TAG_NAME"
printf '  Channel:    %s\n' "$([ "$IS_BETA" = true ] && echo "beta" || echo "stable")"
printf '  Repository: %s\n' "$REPO_SLUG"
printf '\n'

ask_yn "Proceed with release?" default-n || die "release cancelled"

# ----- Refuse if tag or release already exist -------------------------------

if git rev-parse "$TAG_NAME" >/dev/null 2>&1; then
    die "tag $TAG_NAME already exists locally. Delete with 'git tag -d $TAG_NAME' (and 'git push origin :refs/tags/$TAG_NAME' if pushed) before re-cutting."
fi
if gh release view "$TAG_NAME" --repo "$REPO_SLUG" >/dev/null 2>&1; then
    die "GitHub release $TAG_NAME already exists on $REPO_SLUG. Bump again."
fi
if git ls-remote --exit-code --tags origin "refs/tags/$TAG_NAME" >/dev/null 2>&1; then
    die "tag $TAG_NAME already exists on origin. Run 'git fetch --tags' and check it before re-cutting."
fi

# ----- Handle ambient uncommitted changes -----------------------------------

if [ -n "$(git status --porcelain)" ]; then
    printf '\n'
    warn "uncommitted changes in working tree:"
    git status --short
    printf '\n'
    if ask_yn "Stage and commit them as 'chore: prepare release ${NEW_VERSION}'?" default-n; then
        git add -A
        git commit -m "chore: prepare release ${NEW_VERSION}"
    else
        die "commit or stash changes manually, then re-run"
    fi
fi

# ----- Bump CHANGELOG (Conventional Commits → git-cliff → claude polish) -----
#
# polish-notes.sh builds a deterministic draft from the commits since the last
# tag (git-cliff, see cliff.toml) and has `claude -p` rewrite it into polished,
# user-facing notes — falling back to the raw draft if claude is unavailable.
# The reviewed section is prepended, leaving older sections untouched. Preview
# pending notes any time with `git cliff --unreleased`.

CHANGELOG="$REPO_ROOT/CHANGELOG.md"

if ! command -v git-cliff >/dev/null 2>&1; then
    die "git-cliff not found. Install with 'brew install git-cliff' (config in cliff.toml)."
fi

if grep -q "^## \[${NEW_VERSION}\]" "$CHANGELOG" 2>/dev/null; then
    log "CHANGELOG already has a [${NEW_VERSION}] section; leaving it as-is"
else
    log "drafting CHANGELOG for ${NEW_VERSION} from commits since v${CURRENT_VERSION}"
    NOTES_TMP="$(mktemp)"
    trap 'rm -f "$NOTES_TMP"' EXIT
    "$REPO_ROOT/Scripts/release/polish-notes.sh" "$TAG_NAME" > "$NOTES_TMP"

    printf '\n%s\n\n' "${DIM}----- proposed ${NEW_VERSION} notes -----${NC}"
    cat "$NOTES_TMP"
    printf '\n%s\n' "${DIM}----------------------------------------${NC}"

    if [ -z "$(tr -d '[:space:]' < "$NOTES_TMP")" ]; then
        warn "no user-facing commits since v${CURRENT_VERSION}; CHANGELOG unchanged"
    else
        # Review loop: read the AI-polished notes, optionally open the editor,
        # re-read after editing, and only commit/tag once explicitly accepted.
        # Nothing below this point is reversible without deleting the tag.
        while true; do
            printf '\n'
            printf '%sReview %s release notes:%s\n' "$BOLD" "$NEW_VERSION" "$NC"
            printf '  %s1)%s Accept and commit\n' "$CYAN" "$NC"
            printf '  %s2)%s Edit in %s\n'        "$CYAN" "$NC" "${EDITOR:-vi}"
            printf '  %s3)%s Re-show notes\n'     "$CYAN" "$NC"
            printf '  %s4)%s Abort release\n'     "$CYAN" "$NC"
            printf 'Choice [1-4]: '
            IFS= read -r notes_choice
            case "$notes_choice" in
                1) break ;;
                2)
                    "${EDITOR:-vi}" "$NOTES_TMP"
                    printf '\n%s\n\n' "${DIM}----- updated ${NEW_VERSION} notes -----${NC}"
                    cat "$NOTES_TMP"
                    printf '%s\n' "${DIM}----------------------------------------${NC}"
                    [ -z "$(tr -d '[:space:]' < "$NOTES_TMP")" ] && warn "notes are now empty"
                    ;;
                3)
                    printf '\n%s\n\n' "${DIM}----- proposed ${NEW_VERSION} notes -----${NC}"
                    cat "$NOTES_TMP"
                    printf '%s\n' "${DIM}----------------------------------------${NC}"
                    ;;
                4) die "release cancelled" ;;
                *) warn "enter 1, 2, 3, or 4" ;;
            esac
        done

        if [ -z "$(tr -d '[:space:]' < "$NOTES_TMP")" ]; then
            die "release notes are empty; aborting before commit"
        fi

        # Insert the reviewed section just above the first existing release
        # heading, so it lands right under the file header.
        awk -v notesfile="$NOTES_TMP" '
            /^## \[/ && !done {
                while ((getline line < notesfile) > 0) print line
                print ""
                done = 1
            }
            { print }
        ' "$CHANGELOG" > "$CHANGELOG.tmp" && mv "$CHANGELOG.tmp" "$CHANGELOG"

        git add CHANGELOG.md
        git commit -m "docs: update CHANGELOG for ${NEW_VERSION}"
    fi
fi

# ----- Tag ------------------------------------------------------------------

log "tagging ${TAG_NAME}"
git tag -a "$TAG_NAME" -m "Release ${NEW_VERSION}"

fi # RESUME = false

# ----- GitHub CI on the release commit --------------------------------------
#
# A second opinion from a clean machine. The checks below decide the release,
# because GitHub often has no Mac runner free and cancels the job.
#
# Pushing to main also starts a CI run, but that one skips lint and tests (see
# ci.yml), so only a run started by hand on the release commit counts.

CI_WORKFLOW="ci.yml"
RELEASE_SHA="$(git rev-parse HEAD)"

# Prints "id status conclusion" for a run that passed, or else the newest one.
ci_run() {
    gh run list --repo "$REPO_SLUG" --workflow "$CI_WORKFLOW" \
        --event workflow_dispatch --commit "$RELEASE_SHA" \
        --json databaseId,status,conclusion \
        --jq '(map(select(.conclusion == "success")) + .)[0] // empty | "\(.databaseId) \(.status) \(.conclusion)"'
}

# Prints the jobs in run $1 that ran and failed. A job that never got a runner
# is "cancelled" instead.
ci_failed_jobs() {
    gh run view "$1" --repo "$REPO_SLUG" --json jobs \
        --jq '[.jobs[] | select(.conclusion == "failure" or .conclusion == "timed_out") | .name] | join(", ")'
}

# Starts a run unless there is one worth keeping: passed, still going, or with
# a real failure to look at.
start_ci() {
    local run
    run="$(ci_run)" || run=""
    case "$run" in
        "") ;;
        *" completed success") return 0 ;;
        *" completed "*) [ -z "$(ci_failed_jobs "${run%% *}")" ] || return 0 ;;
        *) return 0 ;;
    esac
    gh workflow run "$CI_WORKFLOW" --repo "$REPO_SLUG" --ref "$CURRENT_BRANCH" >/dev/null
}

# Reports GitHub's result. Returns 1 only if a job ran and failed.
review_ci() {
    local run id url failed
    run="$(ci_run)" || run=""
    if [ -z "$run" ]; then
        warn "no GitHub CI result for ${RELEASE_SHA:0:7}; going by the checks on this Mac"
        return 0
    fi
    id="${run%% *}"
    url="https://github.com/$REPO_SLUG/actions/runs/$id"
    failed="$(ci_failed_jobs "$id")" || failed=""
    if [ -n "$failed" ]; then
        err "GitHub CI failed on ${RELEASE_SHA:0:7}: $failed"
        err "  $url"
        err "  To run it again: gh run rerun $id --failed"
        return 1
    fi
    case "$run" in
        *" completed success") ok "GitHub CI passed too: $url" ;;
        *" completed "*)       warn "GitHub CI didn't finish, most likely for lack of a Mac runner: $url" ;;
        *)                     log "GitHub CI hasn't finished yet: $url" ;;
    esac
}

printf '\n'
PUSHED=false
if ask_yn "Push '${CURRENT_BRANCH}' to origin and start GitHub CI on it?" default-y; then
    git push origin "$CURRENT_BRANCH" \
        || die "push failed. ${TAG_NAME} is only on this Mac. Fix the cause and re-run this script to continue."
    PUSHED=true
    start_ci || warn "could not start GitHub CI; going by the checks on this Mac"
fi

# ----- Checks on this Mac ---------------------------------------------------

printf '\n'
log "don't commit or switch branches until it's published; publish.sh needs HEAD on ${TAG_NAME}"
"$REPO_ROOT/Scripts/release/checks.sh" "$TAG_NAME" \
    || die "the checks failed, so nothing was published. Re-run this script to try again. If the code needs a fix, delete the tag first: git tag -d ${TAG_NAME}"

# ----- Build ----------------------------------------------------------------

publish_failed() {
    err "publish.sh failed."
    err "publish.sh pushes the tag ${TAG_NAME} only right before creating the GitHub release."
    err "After fixing the cause, you can either:"
    err "  - re-run this script or Scripts/publish.sh (the tag is in place; it reuses a finished build), or"
    err "  - delete the tag (git tag -d ${TAG_NAME}) and start over."
    exit 1
}

printf '\n'
log "building, signing and notarizing ${NEW_VERSION}..."
printf '\n'
"$REPO_ROOT/Scripts/publish.sh" --skip-release || publish_failed

# ----- Second opinion -------------------------------------------------------

printf '\n'
if ! review_ci; then
    ask_yn "Publish anyway?" default-n \
        || die "stopped before publishing. Re-run this script to continue with the same build. If the code needs a fix, delete the tag first: git tag -d ${TAG_NAME}"
fi

# ----- Publish --------------------------------------------------------------

printf '\n'
log "uploading ${NEW_VERSION}..."
printf '\n'
# The build came from a clean checkout of the tag, so files edited since then
# don't matter.
"$REPO_ROOT/Scripts/publish.sh" --allow-dirty || publish_failed

printf '\n'
ok "publish complete."

if [ "$PUSHED" = false ]; then
    printf '\n'
    if ask_yn "Push '${CURRENT_BRANCH}' to origin?" default-y; then
        git push origin "$CURRENT_BRANCH"
    else
        log "skipped push. Run when ready: git push origin $CURRENT_BRANCH"
    fi
fi

printf '\n'
ok "Gargantua ${NEW_VERSION} released."
printf '   Release: https://github.com/%s/releases/tag/%s\n' "$REPO_SLUG" "$TAG_NAME"
printf '   Smoke:   brew update && brew upgrade --cask gargantua\n'
