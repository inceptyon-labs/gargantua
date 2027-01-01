# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.5.8] - 2027-01-01

**If you bought a license and use 0.4.9 through 0.5.6, update before January 11, 2027.** After that day those versions will remove a valid license from your Mac. If that has already happened, install this update and paste your key again.

### Fixed

- **Docker's virtual disk always needs review.** After 30 days without use, Gargantua rated Docker Desktop's whole virtual disk as safe to clean. That disk holds your volumes as well as images and build cache, and volumes can't be rebuilt. It is now always rated review, and its description says what it holds.

## [0.5.7] - 2026-12-26

**If you bought a license, update before January 11, 2027.** On that day our license provider, Polar, is due to retire the API version that Gargantua 0.4.9 through 0.5.6 use. After that, those versions will remove a valid license from your Mac and refuse the key when you enter it again. If that has already happened, install this update and paste your key again.

### Fixed

- **Licenses survive Polar's API changes.** Gargantua no longer depends on a single Polar API version, and it removes a license only when Polar says the key or this Mac's activation is gone, not when the license server gives any other "not found" answer.
- **Correct price on the Buy buttons.** They now show $19, which is what checkout charges, instead of $29.

## [0.5.6] - 2026-12-26

### Added

- **Installer files found through package receipts.** The Uninstaller now uses receipts to find files an app's installer placed, ignoring other vendors' receipts and those shared with apps still installed, and protects items that need an administrator.

### Changed

- **Updated dependencies.** Sparkle, which delivers app updates, moves to 2.11.0, and the Yams YAML library moves to 6.4.1.

### Fixed

- **Accurate disk sizes in Disk Explorer.** It now skips `/.nofollow` and other aliases at the disk root, so the disk is no longer counted twice.
- **No premature "nothing found" on the Dashboard.** Triage is now treated as finished only when the whole triage request is done, not when its first scan ends.
- **Disk Explorer trashes are logged.** Items you trash from Disk Explorer now appear in the log.
- **Cargo cleanup recorded correctly.** It is now recorded as a direct delete.
- **License changes survive background checks.** A check that finishes late can no longer restore a deactivated license or delete a newly activated key.
- **Failed deactivations are reported.** If Polar never receives a deactivation, it is no longer shown as successful while the activation slot stays in use.
- **Betas stay on the beta channel.** Beta releases are no longer published as the latest release, which would have offered them to every install and moved the Homebrew cask to them.

### Security

- **Scans stay inside the scan root.** A symlinked folder, such as one in a cloned repo, can no longer pull files from elsewhere on disk into Deep Clean's safe results.

## [0.5.5] - 2026-12-22

### Added

- **Vendor uninstallers in plan review.** When an app ships with its own uninstaller signed by the same team, Gargantua offers to run it first, warns that its deletions can't be previewed or undone, then reports whether the app is gone and what was left behind.

### Changed

- **Claude Sonnet 5.6 by default.** The built-in model list is refreshed, the output limit leaves room for thinking, and refusals are now reported.

### Fixed

- **Accurate AI spend cap.** The monthly cap now uses each model's own price instead of pricing every model as Sonnet.
- **Safer ratings for active projects.** `node_modules` and `.venv` are now aged by project file and git activity, and anything used by a running process or launchd job is rated review at most, with the process or job named.
- **Broken symlinks are removed.** Links with a missing target are now deleted instead of being reported as already gone.
- **No more unremovable leftovers.** After a vendor uninstaller runs, Gargantua no longer offers broken links that only the root helper could delete and would refuse.

## [0.5.4] - 2026-12-12

### Changed

- **Updated YAML parser.** The bundled Yams library moves from 6.2.2 to 6.3.0.

### Fixed

- **CLI detection from Finder.** Detect now finds the Claude Code and Codex CLIs in common install locations even when Gargantua is opened from Finder.
- **Clear folder-path errors.** Choosing a folder as the CLI path is now reported as a folder right away, instead of passing detection and failing at run time.
- **npm-installed Claude Code in Agent Run.** Agent Run adds the CLI's folder to PATH, so an npm-installed `claude` can find Node.
- **Readable run failures.** A failed run now shows Claude Code's own error after the exit status, with a `/login` hint for sign-in problems.

## [0.5.3] - 2026-12-10

### Added

- **Editor extension cleanup in Deep Clean.** Deep Clean now scans editor extension folders for leftover files and offers folders that no installed editor has registered. Editors that share one extensions folder are treated as a single editor.
- **Protection for extensions that may be in use.** Extension folders that an editor may still be using are held back from the cleanup list.
- **Old JetBrains and Android Studio settings folders.** Deep Clean checks which JetBrains IDE versions are installed and offers settings folders left behind by older versions. When several folders tie for newest, it keeps all of them if any was used recently.
- **Editor extensions in Smart Uninstaller.** Smart Uninstaller lists installed editor extensions and removes them through the editor's own command-line tool. Extension rows refresh without switching the selected editor.
- **Extension leftovers planned with packs.** Uninstalling an extension also plans removal of its leftover files, together with any extension packs it belongs to. Built-in extensions and leftovers that don't exist on disk are skipped.

## [0.5.2] - 2026-12-02

### Fixed

- **Cargo target folders past the search limit.** Scans now find Rust `target` build folders that previously fell beyond the search limit and were missed.
- **Scrollable Agent Run results.** Long result lists in Agent Run now scroll instead of being cut off.
- **Full scan results for Claude.** Scans run through the MCP server now return the complete result set to Claude rather than a truncated one.

## [0.5.1] - 2026-11-24

### Added

- **Light-mode landing images.** The landing page now uses light-mode images rendered on a transparent white background.

### Changed

- **Tighter App Updater disk-image handling.** The updater waits up to 15 seconds for a busy disk-image helper before giving up, so installs on a loaded Mac no longer fail with "Resource temporarily unavailable".

### Fixed

- **No more false update offers.** The App Updater stops offering releases that are already installed or older than the app. It recognizes a patched build that shares a vendor prefix (such as Android Studio's `AI-262…`), and it treats a Homebrew cask as installed when the Caskroom records its exact version.
- **Homebrew upgrades can't downgrade.** The updater reads the app version inside brew's cached download before upgrading and stops if it isn't newer, so an app that updated itself past its cask is no longer replaced by an older build.
- **Read-only trees now delete.** Cleanup and Trash emptying handle directories the user owns but that are marked read-only, such as Go's module cache (`~/go/pkg/mod`), by restoring owner access and retrying once. A path the privileged helper rejected no longer reports that it needs the helper.
- **Visible sidebar hover in light mode.** Sidebar rows now use a tint that shows on hover in light mode (6% black in light, 4% white in dark).

## [0.5.0] - 2026-11-20

### Added

- **App Updater.** A new App Updates pane finds newer releases of your installed third-party apps from each app's Sparkle feed, Homebrew casks, the Mac App Store and a curated catalog, and installs them behind the license gate. Checks run on demand or as an opt-in daily check.
- **Verified installs.** An update must match its declared length, checksum and signature, unpack safely, keep the installed app's bundle ID and Developer ID team, pass Gatekeeper, and be newer than what is installed. Otherwise it is refused.
- **Update All.** Installs every app Gargantua can update itself, one at a time. It asks once before quitting running apps, and a failed app doesn't stop the run.
- **Background checks and notifications.** The scheduler agent can check for app updates daily, show a count badge on the App Updates sidebar item, and post a notification that opens App Updates.
- **Install progress.** Downloads show a determinate progress indicator with sizes.
- **`list_app_updates` MCP tool.** A read-only tool returns the same update check as the App Updates page.
- **OpenCode 1.x leftovers.** AI Sessions surfaces OpenCode 1.x session storage and idle snapshot repositories, and holds snapshots back while an OpenCode database could still refer to them.


### Fixed

- **False updates.** Cask build hashes, paid major upgrades, patch-letter releases such as 2.3.1a, and casks that fold the build number into the version no longer produce phantom or downgrade offers. A release already installed under a different version string is no longer re-offered.
- **Wrong app matches.** A shared filename no longer matches an unrelated cask, and apps whose cask lists only helpers in its quit list are still treated as Homebrew-managed. Helper bundles, tool-private folders and read-only mounted copies are left out.
- **Transmission, Warp and Muse.** Warp downloads work, Transmission's DSA-to-EdDSA key migration is accepted, and self-updated apps such as Muse are reported as up to date.
- **Safer installs.** The app bundle is swapped with an atomic exchange so a crash can't leave nothing at the app's path. Extractions that outgrow their size budget are stopped while running. An app that updated itself during the download is no longer replaced by an older build.
- **Encrypted and licensed disk images.** Encrypted disk images and ones requiring a license agreement fail immediately with a clear message instead of hanging until timeout.
- **Background agent errors.** Settings now says why the background agent can't register, including on macOS 14.
- **OpenCode snapshots.** A symlinked OpenCode session folder is treated as a reference rather than as missing sessions.

### Security

- **Uninstaller path traversal.** Every name-derived remnant path token is now sanitized, and expanded paths containing `..` are dropped. Previously a bundle with a name like `../../.ssh` could expand a cache path into `~/.ssh` and delete files there.
- **Archive and signature hardening.** Archives with a non-directory entry that is also the parent of a later entry are rejected. Staged code must match the expected certificate Team ID, and a Team ID change after `brew upgrade` is flagged.
- **Bounded downloads and cask tokens.** Downloads stop at the size cap, feed responses are capped, and cask tokens containing `/` are rejected so brew can't be pointed at another tap.

## [0.4.14] - 2026-11-07

### Added

- **Final Cut Pro cleanup rules.** Deep Clean now offers review rules for Final Cut render files and optimized/proxy media, so you can reclaim space from generated media that Final Cut can recreate.
- **Time Machine local snapshot cleanup.** A new advanced command rule deletes local Time Machine snapshots to free disk space. It can only list or delete local snapshots, and can't remove backups or change Time Machine settings.

### Fixed

- **Release publishing no longer hangs on DMG creation.** Release builds detach any leftover disk image and check the file is unlocked before signing, and notarization now runs upload and processing as separate steps with time limits.
- **Release tags match the built commit.** Publishing stops if GitHub already has the tag on a different commit, and the tag is pushed before the release is created, so a release is always tagged at the commit its DMG was built from.

## [0.4.13] - 2026-11-07

### Added

- **MCP token via environment.** The MCP server reads its SSE bearer token from `GARGANTUA_MCP_TOKEN` when `--token` isn't given, so the token no longer has to appear on the command line where any local user can see it in `ps`. Keychain remains the default.

### Fixed

- **Protected items stay protected.** The cleanup engine now refuses protected items unless the caller explicitly unlocks them, which closes a gap in File Health where a valid image with the wrong extension could be selected and sent to the Trash. File Health rows now lock like the rest of the app, and a refused item is never escalated to the root helper.
- **Recoverable background-item removal.** Background-item plists are now moved into your own Trash instead of root's hidden Trash, so the "recoverable" promise in the confirmation is true. Audit entries record the Trash path for every trashed file.
- **Safer MCP cleaning.** Review-tier items now require `include_review: true` and can't be permanently deleted over MCP, so review-class data can't be removed without explicit consent. Dry runs are unaffected.
- **Agent proposals respect removability.** Rule tags now carry over MCP, and agent proposals go through the same removability check as Deep Clean, so privileged paths the root helper can't cover are no longer offered as ordinary review rows.
- **Scan mirror no longer empties on odd file names.** Agent output is split on line feeds only, so a file name containing a Unicode line separator can't break a record and blank the host's scan mirror for that scan.

### Security

- **License keys are scoped to Gargantua.** Activation and validation refuse keys issued for another Inceptyon Labs product's benefit, which previously would have unlocked Gargantua. A mismatched activation releases the slot it allocated, and revalidation clears the cached license.

## [0.4.12] - 2026-10-19

### Added

- **Cancel for more scans.** Duplicate Finder and File Health get a Cancel Scan button (Esc), and AI Models gets Sever Tether; cancelling stops the work, kills fclones and czkawka, and returns to the start screen.
- **Folder and file choice in File Organizer.** Each proposed folder and file has a checkbox, and Apply and Undo move only what you checked.
- **Expandable (Files) row in Disk Explorer.** A folder's loose files show as individual rows, largest first, each with Reveal in Finder and Move to Trash.
- **Search for Background Items and Rules.** Background Items filters by label, plist, executable path, bundle name, bundle ID and team ID; Rules searches id, name, category and paths.
- **Update notice in the sidebar.** When Sparkle finds an update, an "Update to <version>" row appears in the sidebar footer and re-opens the install flow.
- **Progress gauge for Duplicate Finder and File Health.** Cleanups show the same "N / total cleaned" gauge as Deep Clean, Dev Purge, AI Models and the uninstaller.
- **Uninstaller conveniences.** Plan rows offer Reveal in Finder and Copy Path, and a note with an Open Login Items button appears when an app bundle goes to the Trash, since its Login Items stay listed.
- **SQLite databases cleaned as one item.** A database's -wal, -shm and -journal files count toward its size and age and are removed first; if a sidecar can't be removed, the database is left alone.
- **Command-line owner detection.** The running-process check now sees command-line tools such as codex, so their items are protected while they run.
- **New AI tool rules.** Codex log and thread-history databases, Gemini CLI prompt history, and Roo Code tasks idle for 90 days are offered for review.
- **Keyboard shortcut for Settings.** Cmd-comma opens Settings.

### Changed

- **Shortcuts reorganized.** Sidebar items past the tenth use Option-Cmd-1..6, Settings tabs use Control-Cmd-1..6, and the shortcut sheet lists them; Cmd-R reruns a scan.
- **Single main window.** New Window is removed so two cleanups can't run from separate windows, and gargantua:// links use the open window.
- **Release builds bundle the MCP server.** Agent Run and the Settings SSE server now work outside a source checkout.
- **Clearer cleanup console.** Removed rows keep their height and read GONE, and a gauge shows "N / total cleaned".
- **Lower memory and CPU use.** Deep Clean scans peak at about 85 MB instead of 826 MB, off-screen panes drop results under memory pressure, the UI no longer freezes when a scan finishes, idle CPU no longer climbs with Dashboard visits, and polling pauses when the app isn't visible. Rules parse once per launch, and large lists, results and the app picker render faster.
- **Build requirements.** CI builds on macOS 26; dependencies updated (Sparkle 2.10.0, mlx-swift-lm 3.32.3, swift-transformers 1.3.5, Yams 6.2.2).

### Fixed

- **Strictest rule wins on overlaps.** Overlapping results keep the stricter safety and any running-app lock, but a generic review rule no longer demotes a folder a specific rule knows is safe.
- **Totals count once.** A folder and the results inside it, a database and its sidecars, and items shared across Dev Purge buckets are no longer double-counted.
- **Settings exclusions apply everywhere.** Every scan, scheduled scan, menu-bar quick scan and MCP request skips excluded paths, and "Add to Exclusions" now works in Deep Clean.
- **Running-app locks enforced everywhere.** Items held by a running app or its owner process are skipped at clean time for MCP and Agent cleanups too, and "Quit" no longer closes an app whose items another process still holds.
- **Trash emptied first.** Deep Clean empties the Trash before the rest of the batch, so it no longer deletes what the same run just moved there.
- **Safer Deep Clean selection.** Age overrides judge folders by recent activity, Quit pre-selects only safe items, and scan results survive Esc, Cmd-. and a license-gate block.
- **Reliable results lists.** Group checkboxes reflect selectable items, selections hidden by a search return when it clears, selection is frozen during confirmation, and grouping, collapsed groups and search persist across navigation.
- **Disk Explorer fixes.** Dot folders are listed so children add up to the folder size, parent sizes refresh after a trash, Focus resets when navigating, and a Focus menu offers Reveal, Copy Path and Trash.
- **Worktrees and Developer Tools.** Stale git worktrees are cleaned for real, the Homebrew preview no longer counts its own total, and Docker prunes record the space they report freeing.
- **Stale Xcode DeviceSupport ranking.** Model-prefixed folders are ranked by OS version, so an older device's newest OS is no longer proposed for removal.
- **Live System and menu bar.** Background item and process lists stay in place and keep their sort after actions, Quick Scan state survives popover reopens, and Dashboard links start their scan.
- **Cleanup log readable.** Large cleanups no longer overlap or blank the log.
- **AI and model reliability.** Multi-byte characters in agent output are no longer dropped, a swapped engine isn't reported ready, a cancelled model download no longer affects the next run, and MLX releases model weights from memory.
- **Scheduling and rules.** Custom cron handles daylight saving transitions, nested excludes protect files inside rule folders, custom rules are no longer labeled as the bundled snapshot, and bundled rules are synced to upstream (Codex helper app, IDE locks, rollouts, Kilo, Amazon Q, Cline, Dropbox databases).
- **AI session folders.** A project folder shared by two live paths is no longer offered as an orphan.
- **Privileged helper.** A silent helper times out and reports items as failed instead of hanging the cleanup, and launchctl output no longer stalls on large listings.
- **Audit reporting.** Audit-write failures are reported without marking a completed cleanup or uninstall as failed.
- **Smaller fixes.** Failed-delete confirmations, Docker and Developer Tools size labels, profile deletion confirmation, the shortcut card's Esc, and the sidebar disk line refresh were corrected.

### Security

- **Agent sessions locked down.** Agent Run launches without Claude Code's built-in tools, with the MCP server in propose-only mode, so prompt-injected file names can't reach Bash or other tools or delete anything.
- **Binary checks before launch.** The claude and codex binaries get the same trust check as other tools, and DYLD_* is stripped from the agent environment.
- **MCP hardening.** The SSE listener caps connections at 32, closes idle ones after 10 s and rejects unauthorized requests at the headers; the clean rate limit is shared across SSE sessions; cleaning the Trash requires method "delete"; and consent fails closed when the notification can't be shown.
- **Privacy in cloud AI.** Home folder paths become ~ and email addresses are masked in cloud requests, including File Organizer's.
- **Credential folders protected.** Disk Explorer refuses to trash ~/.ssh, ~/.gnupg, ~/.aws, ~/.kube, Keychains and folders containing them.
- **Helper hardening.** Privileged-helper smoke flags are excluded from release builds, and the helper allowlist rejects whole subtree roots except the installer payload and Rosetta update bundle.

## [0.4.11] - 2026-09-24

### Added

- **Pick your own scan root.** The idle Disk Explorer view now offers Scan Home, Scan boot volume, or Choose Folder…, and rescans return to whatever root you started from instead of always snapping back to Home.
- **See the whole picture, including other volumes.** Hidden system folders are listed, mount-root rows show a "separate volume" caption with a drill-in button instead of a broken tile, and a read-only banner appears when browsing outside Home.
- **Trash more, safely.** Move to Trash now works outside Home and off mounted volumes through an allow-listed, descriptor-based move, gated by license and with a warning before trashing outside Home.
- **Know what APFS clones actually cost.** Disk Explorer counts hard links and clone-shared bytes once per file and notes shared bytes on rows and tiles, so deleting a clone shows the real space it will free.

### Fixed

- **Trash decisions stay safe and off the main thread.** Protected paths (including globbed descendants and sensitive Library subtrees) are blocked from trashing, relative paths are rejected, and eligibility/readability checks run off the main thread with cancelled loaders no longer finishing late.
- **Clone-size accuracy.** Clone-shared byte counts are deduplicated per inode, getattrlist results are validated, empty tile tooltips are dropped, and the clone note now correctly says deleting (not trashing) frees less space.
- Minor formatting and compiler-warning cleanup.

### Performance

- **Faster per-row trash checks.** Protected roots are now cached instead of recomputed for every row.

## [0.4.10] - 2026-09-19

### Added

- **AI tool history cleanup.** Deep Clean now finds the chat transcripts, agent logs, generated images and per-project state that AI coding tools leave behind, including session stores for projects that no longer exist. Caches the tools rebuild are marked safe; anything holding conversations or output is age-gated and left for you to review.
- **Session stores for deleted projects.** Gargantua reads each store's original project path and proposes it for removal only when the project is definitely gone. Nothing is proposed when the path is unreadable, implausible, or on an unmounted drive.
- **More agent history covered.** Shell history for Qwen Code and Gemini CLI, legacy Goose session files, and Continue's logs are now recognized. Goose's live `sessions.db` is never matched.

### Fixed

- **Live agent scratchpads no longer offered as safe deletions.** The `/tmp` rule stopped listing Claude Code's active scratchpad as a single "safe" item, and now excludes Homebrew build trees that the dedicated Homebrew rule already handles. Stale scratchpads are proposed one session at a time, and only when nothing inside has changed, and no matching transcript has been written, in seven days.
- **Safer scratchpad detection.** The scratchpad root and each session must be a real directory owned by you, so a planted symlink in `/private/tmp` can't make another folder look like a session. Activity checks now look inside app bundles and stop at the first unreadable subtree instead of assuming it is idle.
- **Correct age for Claude Code transcripts.** Each transcript is aged by its own modification time rather than its project folder's, which had made resumed projects look up to six months stale.
- **Gemini CLI and Codex rules narrowed.** Saved Gemini chats are now review-only and age-gated instead of safe, Codex's installed plugins and marketplaces are no longer treated as scratch, and pasted text and images are no longer treated as cache.
- **Antigravity browser cleanup limited to caches.** Cookies, accounts and client certificates in its Chromium profile are no longer targeted.
- **Fewer false removals of live projects.** A project under a protected or unreadable folder is no longer mistaken for a deleted one, and the unmounted-drive check now confirms the path is a real mount point.
- **Transcript scanning with emoji.** Transcripts containing multi-byte characters such as emoji are now read correctly when the scan reaches its size cap.
- **Build on Xcode 27.** `swift build` no longer fails because of the Metal shader compiler's new default language standard.

## [Unreleased]

### Added

- **AI tool cleanup.** 21 new rules cover what AI coding tools leave behind beyond their Electron caches: Claude Code transcripts, pasted content, shell snapshots and edit history; Codex session rollouts, generated images, computer-use screenshots and cache; Gemini CLI chat history; Antigravity's browser caches; VS Code-family local file history; Windsurf and Cursor caches and logs; Continue's index and saved sessions; Aider's repo-map cache and per-project chat history; SpecStory history. Regenerating caches are `safe`; anything holding conversation or generated output is `review` and age-gated, and no config, credential, skill, command, agent, or plugin path is matched. Transcript age is measured per file, because resuming a session appends to an existing transcript without touching its project folder's timestamp.
- **Scratchpad matching hardened after review.** The scratchpad root is now rejected unless it is a real directory owned by the current user, because `/private/tmp` is world-writable with the sticky bit, so the predictable `claude-<uid>` name can be created as a symlink before the real one exists, and the previous existence check followed symlinks. A session is also left alone whenever its tree cannot be read completely, since an unreadable subtree may hold its newest file; its own directory timestamp now counts as activity, because moving a file into it or deleting one from it leaves every remaining descendant old; files inside generated `.app` bundles count too; and a session resumed without writing any scratch file is kept on the evidence of its transcript, since reads do not move `atime` on APFS.
- **`privileged_temp_files` also excludes agent scratchpads.** It matched `/private/tmp/*` whole-directory against each root's own timestamp, which moves only when a project is added or removed, so a root could be offered for whole-tree removal while sessions inside it had been written that day.
- **Agent scratchpads are no longer offered as bulk-safe deletions.** The `tmp_files` rule enumerates every child of `/tmp` and classified each one `safe` with no age gate, which meant Deep Clean preselected the entire `/private/tmp/claude-<uid>` tree (712 MB on the development machine, including the working directory of a session running at that moment). Agent scratchpads are now excluded from that rule and matched individually instead: one reviewable item per session directory, surfaced only once nothing anywhere inside it has been written for seven days. That age is measured against the newest file in the tree rather than the folder's own timestamp, which on a real machine lagged its contents by nearly four days.
- **`tmp_files` excludes now actually match.** Excludes are compared against a child's name or its fully resolved path, and enumerating `/tmp` yields `/private/tmp/...`, so the existing `/tmp/homebrew-*` pattern never matched anything and the rule had been double-listing Homebrew build trees alongside the dedicated Homebrew rule.
- **More agent history coverage.** Qwen Code and Gemini CLI shell history, Goose's pre-1.10 session transcripts, and Continue's two log files. Each path was taken from the tool's own path-building source rather than inferred from a directory name; the Goose rule matches `*.jsonl` only, never the `sessions.db` that shares that directory. A wider candidate set (Cline, Roo Code, Kilo Code, Kiro, Cody, Copilot Chat, OpenCode, Amazon Q) was researched and held back: their layouts could only be sourced from third-party reports, and their per-task stores need a session-level activity signal that a per-path age filter can't express.
- **Orphaned AI session stores.** A new scan finds Claude Code project directories and VS Code-family `workspaceStorage` entries whose project folder no longer exists, reading the project path back out of the store itself instead of guessing from the directory name. Review-only, and skipped when the project merely lives on an unmounted volume. Results group under a new "AI sessions" bucket in Dev Artifacts, kept separate from "AI / Models" so a model download and a chat log aren't reviewed on the same row.

## [0.4.9] - 2026-09-12

### Added

- **Adjustable audit retention.** The About tab's retention row is now a 30/90/180/365-day picker that persists immediately and purges `audit.json` on the spot, no relaunch needed.

### Fixed

- **Audit retention now actually takes effect.** The persisted retention setting had no code path to enforce it since the SwiftData days; `audit.json` is now purged on every launch per the configured window, run off the main thread and non-fatal on lock contention.
- **Removed a multi-process audit log corruption hazard.** Dropped the never-wired SwiftData audit mirror and the transitional dual-lock left over from last release's lock relocation, closing a possible overwrite path.
- **Hardened Trash operations against symlink and race exploits.** Deep Clean's privileged file removal now performs all Trash moves and deletes via descriptor-based, symlink-safe operations and no longer transfers ownership of moved items, closing several local-privilege-escalation paths found in review.
- **Dev-tool binaries are now trust-checked before execution.** `brew`, `npm`, `docker`, and similar tools are verified against ownership/permission rules before being spawned, and child processes no longer inherit `DYLD_*` environment overrides.

## [0.4.8] - 2026-07-29

### Added

- **Two-phase audit trail for destructive developer-tool actions.** Cleanup and cache-purge operations now record an "attempted" audit entry before touching disk and a "completed" entry after, so a crash or force-quit mid-operation still leaves forensic evidence instead of vanishing without a trace.
- **Self-service reactivation for orphaned licenses.** A persistent "Manage activated devices" link in the Activate card points to the Polar customer portal, so a reinstalled or replaced Mac can free its own stale activation slot without contacting support.
- **Clearer helper-registration failures.** Settings now distinguishes a helper that isn't bundled from one macOS actively refuses to register, and offers a retry when registration fails.

### Fixed

- **Failed actions no longer look successful.** A crashed Dashboard triage scan used to render a green "No triage groups found" instead of an error, and failed Duplicate Finder deletes vanished with no summary; these, along with license activation, audit-trail access, Disk Explorer trash actions, Mac deactivation, and bundled-rules loading, now surface their real failure instead of silently succeeding.
- **Disk Explorer navigation.** Escape now backs out one level instead of resetting the whole session and forcing a full rescan, ⌘[ has a visible breadcrumb control, and the treemap's "Others" rollup tile now opens the list view instead of being a dead end.
- **pnpm cache preview.** Spawned developer tools now run from the home directory instead of a read-only working directory, fixing "Preview failed" for pnpm store previews.
- **MCP server stream stability.** SSE sessions are synchronized to stop a stream leak, re-arm correctly when a peer disconnects, and are cancelled cleanly when the transport stops.
- **Singular byte counts.** File sizes of exactly 1 byte now read "1 byte" instead of "1 bytes".
- **License key entry link styling.** The "Already bought? Enter your key" link no longer wraps to two lines or grabs the default focus ring on the unlock sheet.
- **Stale helper registration record.** Settings now clears an orphaned Background Task Management record before retrying helper registration, instead of retrying into the same broken state.

### Security

- **Hardened the local MCP server against browser-based attacks.** The SSE endpoint now validates the Host header against loopback-only requests to stop DNS rebinding, shards its clean rate limit per connection instead of per client-supplied name, and fails closed on unattended cleans unless explicitly allowed.

## [Unreleased]

### Fixed

- **A retention purge can no longer destroy audit records.** `AuditWriter.purgeEntries` rewrites the whole log and finishes with an atomic rename, which replaces the file's inode. Cross-process safety rested entirely on the `O_APPEND` descriptor, which orders appends against each other but not against a whole-file rewrite, so an append from the separate `GargantuaMCP` process could land between the purge's read and its rename, live only on the unlinked inode, and vanish when its descriptor closed, with the write having reported success. Both operations now take an exclusive `flock` on an `audit.lock` sidecar. The lock lives on a sidecar rather than on `audit.json` because the rename swaps that file's inode, stranding any lock held on it. The wait is bounded (2 seconds by default, clamped to [0, 60] through a new `AuditWriter(lockTimeout:)` parameter) because `write(_:)` runs on the main thread from the Deep Clean confirmation path and an unbounded wait on a wedged peer would beachball the app. On expiry both operations throw the new `AuditWriteError.lockFailed` rather than proceeding unlocked: a reported failure beats a silent loss in the subsystem whose job is not losing records. The per-instance `OSAllocatedUnfairLock` is gone, since `flock` conflicts between distinct open file descriptions and so also orders separate `AuditWriter` instances within one process. `purgeEntries` has no production caller yet; this closes the hazard before anything starts calling it on a schedule.
- **Developer Tools now runs the tools it advertises.** Gargantua spawned every developer tool with whatever working directory it inherited, which is `/` for a Finder or Dock launch. `pnpm store path` writes a probe file into the current directory and `/` is read-only, so the pnpm card showed "Preview failed" in the shipped app while the same command worked from a terminal. Tools now get the home directory. pnpm was the only one of the eight affected.
- **The pnpm row no longer claims there is nothing to reclaim.** It reported a hardcoded 0 bytes; a prune frees only unreferenced packages, so the estimate is genuinely unknown and now renders as such.
- **Destructive Developer Tools commands take the license gate.** `docker system prune`, `brew autoremove`, `go clean -modcache` and twelve more ran with no license check in a licensed build.
- **The MCP `clean` tool takes the license gate too**, so an expired trial can no longer delete files through an agent. Scans and dry runs stay available.
- **A failed Dashboard triage no longer reports a clean bill of health.** A scan that threw rendered the green "No triage groups found" success state, indistinguishable from a spotless Mac.
- **The Duplicate Finder reports failed deletions.** Failed items produced no summary and no banner, and silently reappeared in the list. Cleanups now route through the shared summary view, with a busy state while they run.
- **Disk Explorer up-navigation.** Escape reset the entire session (breadcrumb and cached sizes) instead of going up one level. It now goes up, and the ⌘[ shortcut has a visible control.
- **Directories hidden behind "Others (N)".** In any folder with 12 or more sized children, everything under 1% of the largest was folded into an inert aggregate row in *both* list and treemap mode, making those folders unreachable. The list enumerates everything now, and the treemap tile opens the list.
- **Deleting the local AI model verifies the removal** before reporting "Not downloaded", instead of leaving ~680 MB on disk while claiming it was freed.
- **Nine post-action failures that were logged and never shown**, including `gargantua://activate` deep-link failures, audit-write failures across six destructive flows, Disk Explorer trash errors, "Deactivate this Mac", and a bundled-rules load failure that rendered as "no rules exist".
- **Loading spinners on the Profiles, Rules, and Settings panes** were the system spinner, which is invisible against the app's background.

### Security

- **MCP SSE endpoints reject non-loopback `Host` headers.** A localhost bind requires no bearer token and nothing validated `Host`, so a web page whose DNS was re-pointed at `127.0.0.1` could reach the server as same-origin, including the destructive `clean` tool.
- **The `clean` rate limit is keyed on the connection**, not the client's self-declared name. `initialize` has no once-per-connection guard, so a client could rename itself between cleans for an unlimited budget.
- **The clean consent notification fails closed.** A server with no bundle identifier (`swift run GargantuaMCP`, the client config the README documents) cannot post one, and cleans were proceeding unprompted. Pass `--allow-unattended-clean` to accept that trade.

### Changed

- Settings no longer describes the MCP SSE endpoint as exposing "read-only" tools; it exposes `clean`, which deletes files.
- The README no longer claims exposing the destructive MCP registry requires opting in; the shipped binary registers both registries.
- Dropped the unused `trivy.yaml`; the OSV dependency scanner it duplicated now runs in CI instead of only by hand.
- The package builds in Swift 6 language mode. `swift-tools-version` moved from 5.10 to 6.0, which puts every target, including the test targets, under full data-race checking, so concurrency mistakes are compile errors rather than warnings. Contributors now need a Swift 6 toolchain, which the macOS 15 + latest-Xcode requirement already implied.
- **`MCPMessageSource` and `MCPMessageSink` now require `Sendable`.** The stdio transport is handed to a background queue, so its message source and sink must be safe to transfer with it. The two bundled implementations are stateless and need no change; an external conformer with mutable state must serialize its own access.
- **CI now fails on new compiler warnings under `Sources/`.** Swift 6 actor-isolation and deprecation diagnostics stay warnings even in Swift 6 language mode, so a regression that only downgrades to a warning could slip through both a green build and a green test suite. `Scripts/check-source-warnings.sh` builds the package and fails on any warning whose file path is under this repo's own `Sources/`; it runs as the test job's first build, ahead of `Test with coverage`. The gate is scoped there rather than package-wide because `BuildMetallibPlugin.swift` carries 9 pre-existing PackagePlugin `Path` -> `URL` deprecations that are their own migration, and scoping to the repo root also keeps dependency warnings under `.build/checkouts/*/Sources/` out of it. The script also supports `--check-log FILE` to scan an already-captured build log; CI uses it against the licensed build's test log, since the gated build never sets `GARGANTUA_LICENSING` and so never compiles the `#if GARGANTUA_LICENSING` branches the licensed build does. Three `String(cString:)` deprecations the gate surfaced under `Sources/` are fixed.
- **CI pins the number of `@unchecked Sendable` types under `Sources/`.** The attribute opts a type out of the compiler's data-race checking, asserting an invariant the compiler cannot verify, which is occasionally the right call and never free. Nothing stopped the count from drifting upward one plausible-looking commit at a time. `Scripts/check-unchecked-sendable.sh` fails when the count differs from a baseline recorded in the script itself, currently 63. It is a two-way ratchet: adding an opt-out fails until `BASELINE` is raised in the same commit, so the justification lands in review next to the code, and removing one also fails until `BASELINE` is lowered, so a reduction cannot be silently re-spent later. The scan tolerates any whitespace between `@unchecked` and `Sendable`, including a line break (that form compiles and no formatter rejoins it), and ignores `//` comments, so prose explaining an opt-out is not counted as one. The gate is a text scan with no build dependency, so it runs in the `SwiftLint & SwiftFormat` job rather than behind the test job's cold build.
- **CI fails the build on `[#ActorIsolatedCall]` instead of letting it stay a warning.** SwiftUI's `View` conformance implicitly infers `@MainActor` for a type's static helpers, and `View` is `@preconcurrency`, so a non-`@MainActor` test calling one synchronously only warns at compile time and then traps at runtime (SIGTRAP); a filtered run can even pass by luck of thread scheduling while the full suite crashes. The test job now sets a job-level `ACTOR_ISOLATION_GATE` env var (`-Xswiftc -Werror -Xswiftc ActorIsolatedCall`) and passes it to the `Sources/` warning gate, `swift test --enable-code-coverage`, and the licensing-build `swift test`, so the offending caller fails the build the moment it's written instead of trapping in CI. This is not something the `Sources/` warning gate above could catch, and widening that gate's path filter would not have helped: the offending call is usually reported against a macro expansion buffer (`macro expansion #expect:1:51`) rather than any file path, because it sits inside a swift-testing `#expect`. The escalation is scoped to the single diagnostic group for the same reason that gate is scoped to `Sources/` (`BuildMetallibPlugin.swift`'s PackagePlugin deprecations are their own migration), though `-Xswiftc` does reach dependency targets too, so a future dependency bump that introduces the diagnostic would fail CI on code this repo cannot fix. `Scripts/check-source-warnings.sh` now also fails on `[#UnknownWarningGroup]`, because a `-Werror` flag naming a group the compiler does not recognise reports at `<unknown>:0` and exits 0, so the escalation would be silently inert while CI stayed green, which matters more here than usual since the toolchain floats on `latest-stable`. It is a no-op at adoption: roughly 61 static members on `View`-conforming types are still unmarked, but none is reachable from a non-`@MainActor` test today, so the gate costs nothing now and catches the first one that is. `.treatWarning("ActorIsolatedCall", as: .error)` in `Package.swift` would express this in-package, but needs `swift-tools-version` 6.2; the package is on 6.0.

## [0.4.7] - 2026-07-11

### Added

- **Live runtime state for background items.** Deep Clean's Background Items view now shows whether a launch agent/daemon is actually running, alongside richer expanded detail pulled from `launchctl`.
- **Orphaned background item detection.** Items whose owning app has been removed are now identified and flagged, so leftover launch agents from uninstalled apps are easier to spot.
- **Suspicious-item warning chips.** Background items with deterministic red flags (e.g. hidden flags, disguised paths) now surface warning chips explaining what looks off.
- **Plain-language schedule explanations.** The item explainer now narrates when a background item runs and what disabling it would impact.
- **Vendor re-enable detection.** Background items that a vendor silently re-enabled after the user disabled them are now cross-checked against the audit trail and flagged.
- **In-app bug/feature reports.** Settings → About now includes a way to file bug reports and feature requests directly from the app, with only app/OS version and build flavor attached and no other data collected.
- **Agent-facing background items listing.** The MCP server exposes a new read-only `list_background_items` tool for inspecting background items by label, including matches on the underlying plist filename.

### Fixed

- **Vendor search matching.** A malformed Spotlight query modifier was breaking case-insensitive vendor name matching, causing some legitimate items to be misidentified.
- **Re-enable ledger accuracy.** The disable ledger is now correctly cleared whenever the user re-enables an item themselves, preventing a false "vendor re-enabled this" badge on the user's own action.

## [0.4.6] - 2026-07-05

### Added

- **Homebrew reclaim visibility.** Developer Tools now estimates brew autoremove savings from orphaned Cellar sizes and shows the orphan formula count right on the autoremove row, and the dashboard surfaces a signpost linking straight to it when there's space to reclaim.

### Changed

- **Faster Deep Clean scans.** Scan rules now evaluate concurrently with shared directory-size caching and a smarter `**` walk, cutting a typical scan from over two minutes to about 22 seconds with identical results.
- **Faster app signature checks.** Code-signature validation skips redundant resource hashing, turning multi-second "Verifying…" stalls (e.g. Xcode, Final Cut Pro) into milliseconds while still fully validating identity and trust.
- **Snappier process search and lists.** Process search reuses scan environment and matches launch sources in constant time, Deep Clean's result grouping is memoized, disk-explorer subtrees skip re-walking on re-expand, and trash/command actions run off the main thread.
- **Quieter, cooler idle dashboard.** The status bar no longer re-parses the full audit log every 2 seconds, dropping idle CPU from ~5% to ~0.07%.

### Fixed

- **Correct Apple Silicon CPU readings.** Process CPU usage is now converted from Mach ticks to real time, so the "high CPU" flag can actually fire on Apple Silicon Macs instead of always under-reporting.
- **More reliable scheduled scans.** Scheduled scans now catch up correctly after sleep, don't advance the schedule on failure, refresh the dashboard across processes, and only notify once for a persistent error instead of every poll.
- **Accurate space-freed totals.** Cleanup now counts only bytes actually reclaimed, de-dupes overlapping selections, and correctly sizes directories whose contents are hidden, so the "space freed" number matches reality.
- **Safer file-matching and IDs.** Rule size filters (e.g. `100MB`) now match the same 1000-based units shown in the UI, exact filename patterns no longer sweep similarly-named files, and a duplicate rule or item ID no longer crashes the app.
- **Uninstaller no longer over-attributes.** Uninstalling an app no longer flags a sibling app from the same vendor (e.g. Excel remnants when removing Word) as belonging to the target app.
- **Steadier navigation during cleanup flows.** Leaving the Dev Purge screen mid-clean no longer orphans the running task or loses the summary; duplicate scans, triage scans, and process searches are now guarded against overlapping/stale runs.
- **Deterministic mutation-test results.** The test suite now runs serially under Muter to eliminate flaky false survivors, and a timeout-wrapper bug that misreported killed tests as passing is fixed.
- **Idle CPU fix carried through.** Stopped a redundant 2-second status poll from burning CPU at idle.

### Security

- **Safer protected-path and symlink handling.** Protected system paths can no longer be bypassed via case-twisted spellings, and symlink-swap protection now tracks ancestry from scan time so legitimate symlinked scan roots work while post-scan swaps are still blocked.

## [0.4.5] - 2026-06-23

### Added

- **Full-table process search.** The search field now scans the entire running process table instead of the captured top-50 snapshot, so idle daemons and low-resource helpers are never silently excluded. Matches command name, executable path, PID, and parent name; results capped at 200.

- **Parent process attribution.** Child processes now show the name of the process that spawned them, visible in the row header and expandable detail, so you can trace a mystery helper back to its launcher. Tapping the parent name (or using the context menu) scrolls to and expands that row in the list.

### Fixed

- **AI advisory engine assignment now respected.** The Review Advisories and Suspicious Triage panels in Deep Clean, AI Models, Background Items, and Process Inventory were hardwired to the local Template/MLX engine regardless of the Settings AI assignment. Cloud, Claude Code, and Codex selections now take effect; the advisory sheet CTA reflects the configured engine rather than always prompting to enable local AI.

## [0.4.4] - 2026-06-17

### Fixed

- **Silent trash during cleanup.** Move-to-Trash no longer plays the system Trash sound on each cleaned item; the Finder Automation permission is also no longer requested during onboarding, reducing setup to one step.
- **Homebrew upgrade deprecation warning.** Gargantua's cask now uses the correct symbol form for the macOS dependency, so `brew upgrade` no longer prints a deprecation warning.

## [0.4.3] - 2026-06-15

### Added

- **Triage re-run button.** Dashboard header shows a ⌘R "Re-run triage" affordance once triage has completed, so stale GB/item estimates can be refreshed without restarting a full scan; an AccretionDiskView spinner appears while scanning.
- **Update-available signal in menu bar.** When Sparkle detects a new version, the menu bar icon shows an accent dot and the popover gains an "Update available" row with an Install button that launches the Sparkle install flow directly.

### Changed

- **Cleaner menu bar copy.** "Alerts pending" and related vague labels replaced with cleanup-focused wording ("Cleanup pending", "X to review") so the widget no longer reads like an error or security alert.

### Fixed

- **Menu bar icon was invisible.** The status item was silently present but never rendered because macOS requires template images for status bar extras and the icon had been swapped to a full-color PNG. Restored a monochrome "hurricane" SF Symbol as the label.
- **Open spawned a duplicate window.** Clicking Open in the menu bar popover created a new tab whenever a window was already open. It now focuses the existing window and only opens a fresh one when none exists.
- **Empty-state when no scan data is available.** The popover previously showed three zeroed-out metric rows when background scans are off. It now shows a "Run a quick scan" CTA pointing at the Quick Scan button instead.

## [0.4.2] - 2026-06-15

### Added

- **"Why?" affordance and plain-language reasons on failed rows.** Failed items now show a human-readable explanation (e.g. "needs the privileged helper", "file is in use") and a "Why?" link that opens the same reasoning sheet used during scanning.

- **Privileged-helper row in Permissions settings.** Settings → Permissions surfaces the helper's current status alongside Full Disk Access and Finder Automation, letting users grant approval before a clean hits a system-owned file.

- **npm and yarn cleanup support.** The Developer Tools panel now discovers and measures npm and yarn (classic) caches alongside pnpm and Go, with native preview and clean commands for each.

### Fixed

- **Competing AI call-to-action buttons suppressed.** When a deeper AI provider is configured, the "Enable AI" button and rule-based note no longer appear alongside "Explain deeper". The two competing accents conflicted and the label was misleading when AI was already active.

- **AI Models scan list now syncs on retry.** Recovered items were pruned from the summary but lingered in the AI Models background list; the scan list now removes them in step with the summary.

- **Node-shim interpreter resolution for pnpm and other Node-managed tools.** GUI-launched tools like pnpm re-exec `node` from their shim directory; Gargantua now prepends that directory (and the resolved binary's own directory) to the child PATH so the interpreter resolves correctly under launchd's minimal environment.

- **AI one-shot runner no longer drops final stderr bytes.** The Claude and Codex runners now wait for both stdout and stderr to reach EOF before reading the process exit code, closing a race that intermittently produced empty stderr and spurious exit-7 failures.

## [0.4.1] - 2026-06-15

### Added

- **Keyboard shortcuts across every results surface.** A full shortcut set (⌘A/⇧⌘A/⌘I select, ⌘F filter, ⌘↩ clean, ⌘⌫ trash, ⌘R rescan, and more) is now discoverable through the menu bar; ⌘/ opens a cheat-sheet overlay so nothing stays hidden.
- **"Explain deeper" on demand.** Any scan result can be escalated to a richer prose explanation routed through your Anthropic API key or a locally installed Claude Code CLI; the CLI path needs no extra API key.
- **OpenAI-compatible Cloud provider.** The Cloud AI engine now accepts any OpenAI Chat Completions endpoint (OpenAI, OpenRouter, Groq, Together AI, or a local server) via a configurable base URL, with per-provider Keychain accounts.
- **Codex as a maintenance engine.** The Agent Run screen and scheduled audits can now be routed to a local Codex one-shot runner as an alternative to Claude Code.
- **Per-model Ollama cleanup.** Each Ollama model surfaces as its own candidate with a conservative reclaimable-size figure; deletion routes through the Ollama daemon so shared-blob GC stays safe.
- **Per-repo Hugging Face cache cleanup.** Every cached HF repo (model, dataset, space) appears as its own cleanup candidate sized by real blob bytes; repos with detached snapshots surface an additional "stale revisions" entry that frees only blobs no live ref still needs.
- **Individual model files for flat-file AI stores.** LM Studio, ComfyUI, SD-WebUI, and Pinokio now surface each model file as its own candidate, so you can remove one checkpoint without wiping the whole store.

### Changed

- **Unified AI engine setup with per-job assignment matrix.** Configure your engines once (Template, MLX, Claude Code, Codex, Cloud), then assign one to each job (inline explanations, deeper explanations, organize, maintenance) instead of scattering the choice across features. The AI tab reads as an explicit numbered two-step flow with a consistent icon + label + control grid on every engine card.

### Fixed

- **Automation permission grant for signed builds.** Hardened-runtime builds were silently denied before the consent prompt could appear (missing Apple Events entitlement); the entitlement is now present, and a new Automation card in Settings lets existing users grant or repair the permission without re-running onboarding.
- **Destructive shortcuts gated while a text field is focused.** ⌘⌫ and ⇧⌘⌫ now probe the live AppKit first-responder in addition to the published `isEditingText` flag, so Move to Trash / Delete Permanently can never fire while a filter or search field is active.
- **No Keychain prompt just for opening AI settings.** Checking whether a cloud key exists no longer decrypts the secret, so the "allow access to your keychain" prompt is reserved for an actual cloud request rather than firing on the settings screen.

## [0.4.0] - 2026-06-13

### Added

- **User-authored cleanup rules.** Drop custom YAML rules into `~/Library/Application Support/Gargantua/rules/` and they load alongside bundled rules. They survive app updates, appear as a distinct category in the Rule Viewer, and are automatically clamped to `review` safety so a user rule can never be promoted to a destructive `safe` action.

### Fixed

- **Sparkle update notes pane.** The release notes panel no longer spins endlessly on the update prompt. Notes are now correctly attached to each release asset and served at a resolvable URL.
- **Menu bar icon and label.** The menu bar now shows the Gargantua brand mark (with an alert dot when items are pending) and a dynamic label reflecting current alert state, replacing the generic system icon and static text.

## [0.3.0] - 2026-06-06

### Added

- **Quit-and-clean for blocked items.** Deep Clean surfaces items held by a running app with a Quit affordance instead of hiding them, so you can release and remove a cache without hunting down the app yourself.
- **Recoverable system cleanup.** The privileged helper can remove root-owned items from your own Trash (bounded), and routes removed system items to your Trash rather than root's, so deletions stay recoverable.
- **View-only items are clearly locked.** Items that can't be safely removed render as locked, non-selectable rows, with removability reconciled at scan time so they're excluded from cleanup up front.

### Changed

- **Stronger trust defaults.** Privileged items are floored at "review" rather than auto-approved, black-box profile-level safety overrides are gone, and the rules-directory override is gated to debug builds.
- **Version-aware privileged helper.** App updates reload the helper so elevated actions always run the current helper code.
- **Releases are smoke-tested.** The signed app is launched and verified before notarization so broken builds don't ship.

### Fixed

- **Scheduled scans register correctly.** The background-scan LaunchAgent no longer reports "not found"; `.notFound` is handled as SMAppService's normal pre-registration state and the agent registers as expected.
- **Browsers are left alone while running.** Browser cache/data rules are skipped when the browser is open, avoiding corruption of an active profile.
- **Scans skip mount points.** Mounted disk images and network/external volumes are never targeted.
- **Accurate image health.** Valid images are no longer flagged as corrupt when the file extension misreports the format.
- **Cleanup robustness.** Already-gone paths count as removed, transient removal failures retry, and delete failures are no longer mislabeled as missing Full Disk Access.

## [0.2.2] - 2026-06-05

### Added

- **Commercial licensing** (release builds only, via `GARGANTUA_LICENSING=1`). A 14-day trial fronts the destructive-action paths (Deep Clean execute, Smart Uninstaller scrub); scans and previews stay free forever. Licenses are sold one-time through [Polar.sh](https://polar.sh) and activated by pasting a key in `Settings → License` (or via the `gargantua://activate?key=...` deep link). Activation binds to the Mac (up to 3), validates against Polar's public customer-portal API, and is cached locally with a 14-day offline grace window. Source builds remain fully unlocked under AGPL-3.0.
- **Landing page** under `docs/site/` (static, ready for GitHub Pages) with the screenshot carousel, feature list, and Buy / Download-trial CTAs.

### Fixed

- **Launch crash in packaged builds.** GargantuaCore resources now resolve from the app bundle's `Contents/Resources` instead of SwiftPM's generated `Bundle.module`, whose baked lookup paths don't exist in a shipped `.app` and aborted the app on first render.
- **Privileged helper client authentication** now uses `setCodeSigningRequirement` (audit-token based), closing the PID-reuse race in the previous manual `SecCode` check.

### Changed

- **Release pipeline** builds from a clean git worktree checked out at the tag, so shipped artifacts always match the tagged commit.

## [0.1.3] - 2026-05-27

## [0.1.2] - 2026-05-27

## [0.1.1] - 2026-05-27

### Added

- **Sparkle 2 auto-updates** with EdDSA-signed appcasts, signed-feed enforcement, and stable/beta channels (`Settings → About`).
- **Privileged helper** (`GargantuaPrivilegedHelper`) registered via SMAppService and reached over XPC, used for elevated-trust uninstall paths so the app never invokes `sudo`.
- **Scheduled scans** backed by a `GargantuaScheduler` LaunchAgent registered through SMAppService, with interval presets, a custom 5-field cron expression, profile selection, and skip-on-battery (`Settings → Automation`).
- **MCP SSE transport** alongside stdio: bind localhost or LAN, bearer-token auth in Keychain, generate/rotate/revoke from `Settings → Network`.
- **Claude Code Agent** integration for non-interactive maintenance runs with read-only-by-default tools, per-session destructive-tool grants, and configurable model/turn limits.
- **Local MLX inference** with a self-built `mlx.metallib` colocated in the app bundle, idle-unload after 60 s, model staging under `~/Library/Application Support/Gargantua/Models/`.
- **Cloud AI (Anthropic)** with Keychain-only key storage, per-request redaction, optional 4 KB content-preview consent, hard monthly spend cap, and a dynamic Anthropic model picker.
- **Disk Explorer** treemap and directory drill-down for visualizing reclaimable space before cleaning.
- **AI Models** profile and view for downloaded LLM/diffusion model storage, biased toward `review`.
- **AI model intelligence** for review-only duplicate model candidates and orphan `.gguf` / `.safetensors` / `.onnx` / PyTorch-family weights, using filename/size metadata without reading model contents.
- **File Health** scans (empty files, big files, similar images, broken symlinks) backed by a vendored `czkawka_cli`.
- **Duplicate Finder** backed by a vendored `fclones`, scoped to user-defined personal-scope roots.
- **Command-action rules** schema (`Resources/command_rules/`) with starter coverage for `xcrun simctl delete unavailable`, `pnpm store prune`, `go clean -cache`, and opt-in `go clean -modcache`; surfaced through scan + cleanup.
- **Stale-version discovery** for review-gated Xcode DeviceSupport and JetBrains Toolbox version sets, using keep-latest retention, current-version hints, and pinned-path exclusions before surfacing old versions.
- **App-pack remnant rules** for Docker, Xcode, Android Studio, JetBrains, VS Code/Cursor/Zed, Unity/Unreal/Godot, and Raycast.
- **`pkgutil` receipt evidence** in Smart Uninstaller and the MCP `explain` tool: shows pkg ID, version, and install date as ownership provenance, never as deletion permission.
- **Protected-roots policy** (`safety_policy/protected_roots.yaml`) hard-blocking cleanup at filesystem roots regardless of rule classification, with user-extendable but bundled-immutable entries.
- **Menu bar widget** with optional launch-at-login via `SMAppService.loginItem`.
- **Audit trail** at `~/Library/Logs/Gargantua/audit.json` for every MCP-triggered cleanup attempt, with retention configurable in `Settings → About`.
- **Release pipeline**: `Scripts/release.sh` orchestrates build → assemble → strip → codesign → notarize app → DMG → notarize DMG → `spctl --assess` → signed Sparkle appcast.
- **Local publish flow**: `Scripts/publish.sh` runs the release pipeline and then uploads the DMG + `appcast.xml` to a GitHub Release and pushes `Casks/gargantua.rb` to `inceptyon-labs/homebrew-tap`.
- **Vendored helpers** built from source via `Scripts/fetch-vendored-bins.sh` (`fclones`, `czkawka_cli`); installation verified by `Scripts/smoke/verify-vendored-bins.sh`.
- **CI**: SwiftLint + `swift test --enable-code-coverage` with a 40% floor enforced by `Scripts/coverage-priorities.sh` on `macos-15`.
- **Mole rule parity expansion**: app cleanup coverage for cloud-sync, Office/mail, communication, virtualization, creative/media, productivity, launcher, game, utility, and remote desktop caches; Smart Uninstaller remnant templates for WebKit, HTTP storage, app scripts, plug-ins, XDG config, app extensions, system-level paths, and protected receipts.

### Changed

- Developer Tools now prefers structured Docker `system df --format json` previews when available,
  falls back to the legacy table output, and explains unknown post-run byte estimates instead of borrowing unrelated totals.
- Protected Developer Tools operations now carry stronger risk copy and safety styling; Docker volume prune and Docker system prune
  route through full-modal acknowledgment with explicit data-loss wording.
- Reviewed snapshot now ships **51 cleanup files / 287 rules**, **2 generic + 7 app-pack remnant files / 28 + 63 rules**, and **4 command-action rules**. See `docs/mole-rule-parity-audit.md` for what's deferred.
- Advanced command-action cleanup now has an opt-in `Advanced Commands` profile plus parser validation that requires review safety, affected roots outside protected roots, explicit consequence copy, a bounded timeout, and restore guidance before bundled advanced YAML can load.
- Smart Uninstaller now evaluates curated `app_pack` rules before broad generic remnant rules so app-specific review/protected classifications win during path dedupe.
- Synced the reviewed Mole-expanded rule snapshot to the public `gargantua-rules` repository.

### Fixed

- `MCP explain` no longer advertises a top-level `oneOf` schema, which broke Anthropic API tool registration.
- `NSHumanReadableCopyright` in `Info.plist` corrected to AGPL-3.0 (was incorrectly labelled MIT).

## [0.1.0] - 2026-04-23

### Added

- Initial public release.
- YAML-driven cleanup and uninstall rules (19 cleanup files / 83 rules, 2 uninstall files / 12 rules).
- MCP server (`GargantuaMCP`) with Phase 2 read-only tools (`scan`, `analyze`, `status`, `explain`, `list_profiles`) and Phase 3 destructive `clean` tool protected by protected-path hard-reject, 60s-per-client rate limit, audit trail, and cancel-notification grace period.
- Privileged helper (`GargantuaPrivilegedHelper`) for operations requiring elevated trust.
- Local AI explainability via MLX Swift for rule explanations: AI can explain a rule's safety classification but cannot lower it.
