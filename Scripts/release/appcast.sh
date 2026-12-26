#!/usr/bin/env bash
# appcast.sh — stage the release DMG and ask Sparkle to generate/sign appcast XML.
#
# The generated folder is ready to upload to the HTTPS directory that hosts
# SPARKLE_FEED_URL. Sparkle's generate_appcast reads SUFeedURL/SUPublicEDKey
# from the built app inside the DMG and signs archives, appcast XML, and
# markdown release notes using the EdDSA private key in Keychain.

set -euo pipefail

_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./_env.sh
. "$_SCRIPT_DIR/_env.sh"

UPDATES_DIR="${SPARKLE_UPDATES_DIR:-$DIST_DIR/sparkle-updates}"
APPCAST_NAME="$(basename "$SPARKLE_FEED_URL")"
# generate_appcast pairs release notes to an archive by the archive's base name
# with the extension swapped (Gargantua-X.Y.Z.dmg -> Gargantua-X.Y.Z.{md,html}).
# Naming these "<dmg>.md" instead leaves the appcast item with no <description>,
# which makes Sparkle's release-notes pane spin forever on the update prompt.
RELEASE_NOTES_BASENAME="$(basename "$DMG_PATH" .dmg)"
RELEASE_NOTES_MARKDOWN_PATH="$UPDATES_DIR/$RELEASE_NOTES_BASENAME.md"
RELEASE_NOTES_HTML_PATH="$UPDATES_DIR/$RELEASE_NOTES_BASENAME.html"

_find_generate_appcast() {
    local candidate
    for candidate in \
        "$REPO_ROOT/.build/artifacts/sparkle/Sparkle/bin/generate_appcast" \
        "$REPO_ROOT/.build/artifacts/sparkle/bin/generate_appcast"
    do
        if [ -x "$candidate" ]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done

    find "$REPO_ROOT/.build/artifacts" -path '*/bin/generate_appcast' -perm -111 -print 2>/dev/null | head -1
}

GENERATE_APPCAST="$(_find_generate_appcast)"
[ -n "$GENERATE_APPCAST" ] \
    || die "Sparkle generate_appcast not found. Run 'swift package resolve' so SPM fetches Sparkle artifacts."

if [ "${DRY_RUN:-0}" != "1" ] && [ ! -f "$DMG_PATH" ]; then
    die "no DMG to publish at $DMG_PATH"
fi

log "Staging Sparkle appcast inputs in $UPDATES_DIR..."
run mkdir -p "$UPDATES_DIR"
run cp "$DMG_PATH" "$UPDATES_DIR/"

if [ "${DRY_RUN:-0}" != "1" ]; then
    if [ -f "$REPO_ROOT/CHANGELOG.md" ]; then
        {
            printf '# Gargantua %s\n\n' "$VERSION"
            awk -v version="$VERSION" '
                BEGIN { capture = 0 }
                /^##[[:space:]]+/ {
                    if (capture == 1) exit
                    if ($0 ~ version) capture = 1
                }
                capture == 1 { print }
            ' "$REPO_ROOT/CHANGELOG.md"
        } > "$RELEASE_NOTES_MARKDOWN_PATH"
    else
        printf '# Gargantua %s\n\nSee the project changelog for release notes.\n' "$VERSION" > "$RELEASE_NOTES_MARKDOWN_PATH"
    fi

    if command -v cmark >/dev/null 2>&1; then
        cmark "$RELEASE_NOTES_MARKDOWN_PATH" > "$RELEASE_NOTES_HTML_PATH"
    elif command -v pandoc >/dev/null 2>&1; then
        pandoc "$RELEASE_NOTES_MARKDOWN_PATH" -f markdown -t html -o "$RELEASE_NOTES_HTML_PATH"
    else
        warn "cmark/pandoc not found; Sparkle 2.9 will render markdown release notes directly."
    fi
else
    log "DRY-RUN: write release notes to $RELEASE_NOTES_MARKDOWN_PATH"
    log "DRY-RUN: render markdown release notes to $RELEASE_NOTES_HTML_PATH when cmark/pandoc is available"
fi

# Optional CI hooks: pass the EdDSA private key explicitly (rather than
# relying on Keychain) and set the absolute download URL prefix that the
# generated appcast should embed for each item.
GENERATE_APPCAST_FLAGS=()
if [ -n "${SPARKLE_ED_KEY_FILE:-}" ]; then
    GENERATE_APPCAST_FLAGS+=(--ed-key-file "$SPARKLE_ED_KEY_FILE")
fi
if [ -n "${SPARKLE_DOWNLOAD_URL_PREFIX:-}" ] && ! is_prerelease "$VERSION"; then
    GENERATE_APPCAST_FLAGS+=(--download-url-prefix "$SPARKLE_DOWNLOAD_URL_PREFIX")
fi

# A pre-release goes on Sparkle's beta channel, which only people who picked
# Beta in Settings see. The feed is the appcast attached to the latest stable
# release, so start from that one and add the beta next to its entries.
# "latest/download" never resolves to a pre-release, so the beta's own files
# need the tag's URL.
if is_prerelease "$VERSION"; then
    case "$SPARKLE_FEED_URL" in
        */releases/latest/download/*) ;;
        *) die "don't know where a beta's files go for SPARKLE_FEED_URL=$SPARKLE_FEED_URL" ;;
    esac
    BETA_URL_PREFIX="${SPARKLE_FEED_URL%%/latest/download/*}/download/v$VERSION/"
    GENERATE_APPCAST_FLAGS+=(
        --channel beta
        --download-url-prefix "$BETA_URL_PREFIX"
        --release-notes-url-prefix "$BETA_URL_PREFIX"
    )
    log "Fetching the current appcast to add the beta to..."
    run curl -fsSL -o "$UPDATES_DIR/$APPCAST_NAME" "$SPARKLE_FEED_URL" \
        || die "could not fetch $SPARKLE_FEED_URL; without it, publishing would drop the stable entry"
fi

log "Generating signed appcast ($APPCAST_NAME)..."
run "$GENERATE_APPCAST" "${GENERATE_APPCAST_FLAGS[@]}" "$UPDATES_DIR"

if [ "${DRY_RUN:-0}" != "1" ]; then
    [ -f "$UPDATES_DIR/$APPCAST_NAME" ] \
        || die "generate_appcast did not produce $UPDATES_DIR/$APPCAST_NAME"
fi

log "Sparkle appcast ready: $UPDATES_DIR/$APPCAST_NAME"
