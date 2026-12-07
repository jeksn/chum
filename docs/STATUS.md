# Chum — project status & handoff

**Last updated:** 2026-12-03 (working tree clean; two change sets committed this session — see §2)
**Audience:** whoever picks this up next (any agent/harness). Read this first, then
`AGENTS.md` — that file is the deep, per-feature reference and the source of truth
for behavior and gotchas. This file only covers *where things stand right now*.

---

## 1. Snapshot

| | |
|---|---|
| Repo | `/Users/jeksn/Dev/projects/chum` (bundle id `com.chum.app`, URL scheme `chum://`) |
| Branch | `main` (tracking `origin/main`; commits here are pushed within a minute of being created — treat history as unrewritable) |
| Version | latest tag `v1.0.1`; `main` is well past it (run `git describe --tags`) |
| Stack | Swift 6.2.4 (SwiftPM only, no Xcode project), macOS 26.3, Command Line Tools — **no XCTest** |
| Build | `swift build` ✅ clean |
| Tests | `swift run ChumTests` ✅ **193 tests, 193 passed, 0 failed** (6 `ClipboardArchive`, 7 `ChatStreamDecoder`) |
| Working tree | ✅ **clean** |
| CI | `.github/workflows/ci.yml` now builds + tests every push to `main` / PR (docs-only skipped); `release.yml` still builds DMGs on `v*` tags |
| Installed app | `/Applications/Chum.app` 1.0.1 (old binary) was running at handoff — it predates everything below, so a `Scripts/update.sh` is needed to actually try the changes |
| Docs | Root: `README.md`, `AGENTS.md` (feature reference, in sync with `main`), `CHANGELOG.md`. `docs/`: this file, `ROADMAP.md`, `GO_TO_MARKET.md`, `MONETIZATION.md`, `MONETIZATION_PLAN.md` |

There are no `TODO`/`FIXME` markers in `Sources/`. Open work lives in §5/§6 and
`docs/ROADMAP.md`.

---

## 2. What landed in this session (two change sets, all committed)

Both are verified by `swift build` + the unit harness only; **neither has been
clicked through in a bundled build yet** (see "Verification" at the end of this
section).

### 2a. Launcher restructure + content changes

- `d94c636` — **the tools panel is the home surface**: a plain open always lands
  there, every category searches only its own contents, and the prompt is
  per-category (`LauncherViewModel.placeholder`). The home search keeps a broad
  list (`toolsPanelMatches`): tools + enabled text transforms + shortcuts + every
  installed app + calculator, one flat score-ordered section (no type priority,
  alphabetical tie-break; aliases are the manual override). `lastShownCategory`,
  `categoryEntry`, `showsRecentActivity`, the search bar's list button, and
  Tab/↓-opens-recents are gone. `Shortcuts` became a real tool
  (`shortcutItems()`, led by an `addShortcut` row that opens Settings), and `Chum`
  joined `toolCases` so Settings / Check for Updates / Quit keep a surface.
- `4a55a21` — **Text Transformer: Clear formatting** (`TextTransform.clearFormatting`,
  first in the enum): strips HTML tags + entities, tabs, space runs, and stacked
  blank lines, keeps paragraphs; hand-rolled scanners, no regex.
- `d94c636` (same commit) — Color Picker's "Pick Color from Screen" leads the
  list via `sectionOrder(for:)`, which hoists its "Chum" section above "Colors".
- `e2a1aee` — docs: `STATUS.md`, `ROADMAP.md` + monetization/GTM notes moved to
  `docs/`, `CHANGELOG` "Unreleased", README + AGENTS sync, and the stale "⌘P notes
  list" copy removed from the Scratchpad settings footer / `NotesStore` comment.

### 2b. Responsiveness + UI polish pass (measured)

Motivated by a measurement of the live `clipboard.json`: **16.1 MB for 100 items**
(6 screenshots base64'd into the JSON), **130 ms to decode at launch**, **38 ms to
encode on every copy** — all on the main thread.

- `fdf0857` — clipboard saves are **debounced (0.4 s) and encoded/written on a
  serial utility queue**; `applicationWillTerminate` flushes the pending snapshot.
  Dropped `.prettyPrinted/.sortedKeys` (the file is machine-only; ~25% of the
  encode time).
- `3d7d986` — **images are PNG blob files**, not base64 in the JSON:
  `~/Library/Application Support/Chum/Clipboard/<uuid>.png`, JSON is metadata only.
  `ClipboardItem` moved to Core so `ClipboardArchive` (v2 writer, v1 inline reader,
  version probe) is testable. One-time migration on load transcodes TIFF → PNG and
  rewrites the file; orphan blobs are GC'd on save. Screenshots are PNG-encoded at
  capture, and paste now declares `.png` instead of mislabelling PNG bytes as
  `.tiff`. Same history after migration: **16.1 MB → 18 KB JSON + 592 KB of PNG
  blobs**, **decode 130 ms → 0.9 ms**.
  (The migration was also run against this machine's real 16 MB history while
  verifying — the pre-migration copy is at `/tmp/clipboard.v1.backup.json`. The
  installed 1.0.1 app predates all of this and keeps rewriting the v1 file on its
  next copy, so the live file may be v1 again at handoff: the new build migrates it
  on first load, harmlessly. `Scripts/update.sh` is what installs the new build.)
- `78c319c` — the launcher's **search index builds lazily** (`ensureIndex()`;
  the empty tools panel reads none of it) and the **panel is prewarmed** at
  `applicationDidFinishLaunching` (`LauncherController.prewarm()`), so neither an
  open nor the first hotkey press pays for ~500 rows of search text or the
  `NSHostingView` graph. Hotkey labels stay eager.
- `717b37d` — **tool rows show the tool's own hotkey** next to the ⌘-number badge
  (`HotkeyManager.toolHotkeyName(for:)`), where it was previously discoverable
  only in Settings.
- `939b408` — **empty states** for empty list categories (`emptyStateMessage`), and
  the tools-panel prompt now reads "Search tools, apps, and more…".
- `9c5b89e` — **CI on push/PR** (build + tests), docs-only changes skipped.
- `7636348` + `e13b40f` — **one animation clock for the panel size**: the content
  reports its (category-tagged) ideal height and its animated frame; the controller
  animates `viewModel.panelHeight` for large jumps and the window follows the
  animated frame (`contentSizeDidChange`). Replaces the separate
  `NSAnimationContext` window animation + `LayoutSignature` re-measure passes — the
  fix for the rough/glitchy jump into Scratchpad / AI Chat (window lagging the
  material, clipped corners, shadow trailing, eased resize restarting from a
  mid-flight frame, and height jumping while the width eased). Not yet re-tested
  visually.

### 2c. AI Chat streaming + composer + visual pass (in `## Unreleased`)

- `df136b0`→`7ff4c97` — **AI Chat streams** (`ChatService.stream` +
  `ChatStreamDecoder` in Core, SSE for OpenAI-compatible/Anthropic/Google, tested
  against mid-chunk splits), stable `ChatMessage.id`, placeholder/delta/cancel
  handling in the view model, Esc-to-stop, and a **composer capsule** with an inline
  model chip (writes `aiModel`) and a send/stop button. Streaming rows render plain
  text + caret; the pre-first-token gap is a three-dot pulse.
- Same commit — **visual pass**: dark panel = material + neutral black 28% + 1px
  hairline; row selection/hover neutral `primary` tints (monochrome chrome); assistant replies
  unbubbled; `CodeBlockView` with language strip + copy.
- `fda9e2e` — clipboard migration safety (blobs before archive, `clipboard.v1.bak.json`).
- `f339687` — `docs/ROADMAP.md` now tracks the rest of the AI work (prompt library,
  in-place AI fix, context attachments, chat list polish, model depth) and the
  visual-pass backlog.

### Verification status

- ✅ `swift build`, `swift run ChumTests` (186/186), CI YAML parses.
- ✅ Clipboard archive + migration verified against the real history (numbers above)
  and by 6 new unit tests (legacy inline decode, v2 round-trip with blob lookup,
  no-inline-bytes, missing blob, GC keep set, garbage data).
- ℹ️ Transitions were rebuilt again (see `AGENTS.md` → sizing/transition model): the
  surface moved into the window (`LauncherSurfaceView`), the hosting view is added
  with autoresizing (a constrained one let Auto Layout resize the window
  mid-render), the controller measures + animates the frame itself, and SwiftUI
  only fades the content. Verified with a CGWindowList timeline while cycling
  ⌘1..⌘9: sizes interpolate monotonically (640x410 → … → 940x537) and the top edge
  stays at 357px. Known remaining hitch: entering AI Chat starts its animation
  ~150–200 ms late because the first render still blocks the main thread
  (`ChatMarkdownCache` cut it from ~300 ms); Text Transformer entries stall while
  the AX selection read runs.
- ℹ️ §2a's "no category is remembered" is superseded: closing on AI Chat or
  Scratchpad now resumes that tool on the next plain open
  (`LauncherController.lastWorkspaceCategory`); lookups still open on the tools
  panel. The tools-panel rows also put the hotkey *before* the ⌘-number badge so
  the numbers form one column.
- ❌ **AI streaming has not been run against a live provider from this machine** —
  the SSE framing is unit-tested and the request bodies carry `stream: true`, but the
  first real reply happens when you open the tool. Watch for: deltas landing in the
  right discussion, stop keeping partial text, the model chip switching models
  (check the request actually uses the new id), and Google/Anthropic specifically.
- ❌ **Not smoke-tested in a bundled app.** Worth walking before release:
  `Scripts/dev.sh`, then — plain hotkey lands on the tools panel with tool hotkeys
  shown; ⌘1..n mapping; typing finds apps/transforms/shortcuts; per-category search
  is scoped; Color Picker's first row is the eyedropper; Shortcuts → "Add New
  Shortcut" opens Settings; empty Clipboard shows the empty state; panel heights
  and animations after the lazy-index change; **copy an image, quit, relaunch** and
  confirm the image is still in the history (blob write + flush path).
  Note `Scripts/dev.sh` kills any running `Chum` (including the `/Applications`
  copy) and relaunches the repo bundle's binary via `nohup`.

---

## 3. Recent history (last 8 commits)

- `e13b40f` / `7636348` — single-clock panel sizing (smooth tool switches).
- `9c5b89e` — CI on push/PR.
- `939b408` — empty states + honest tools-panel prompt.
- `717b37d` — tool hotkeys on tools-panel rows.
- `78c319c` — lazy search index + panel prewarm.
- `3d7d986` — clipboard images as PNG blobs (v2 archive + migration).
- `fdf0857` — clipboard saves off the main thread, compact.
- `e2a1aee` — docs/STATUS, docs folder, README + AGENTS sync.
- `4a55a21` / `d94c636` — Clear formatting; tools panel as launcher home.

## 4. Architecture in one screen (details: `AGENTS.md`)

- `Sources/ChumCore/` — dependency-free, pure, tested logic. Consumed by both the
  app and the test harness. (`LayoutEngine`, `WindowCommand`, `FuzzyMatch`,
  `Calculator`, `TextTransform`, `ChatMarkdown`, `SnippetTextEdit`, `UsageScore`,
  `ColorFormats`, `HotkeyDisplay`, models with custom Codable defaults, …)
  AppKit/SwiftUI must stay out of Core.
- `Sources/Chum/` — app target: AX layer (`AX/`, `Engine/`), stores (`Store/`,
  `Clipboard/`, `Snippets/`, `AIChat/`, `ColorPicker/`), `Launcher/` (controller,
  view, view model, `UsageTracker`), `Hotkeys/` (`HotkeyManager`,
  `HotkeyRecorderView`), `Hyperkey/` (tap engine + hidutil remap), menu bar +
  `Settings/`, `App/` (AppDelegate, UpdateChecker), `URL/` (`chum://`).
- `Tests/ChumTests/` — custom harness: `TestRunner` + suite files + `main.swift`,
  run via `swift run ChumTests` (no `swift test` on CLT machines).

### Runtime data (user-visible state; safe to inspect, don't delete casually)

`~/Library/Application Support/Chum/` — `commands.json`, `appShortcuts.json`,
`clipboard.json` (metadata only), `Clipboard/<uuid>.png` (image blobs),
`snippets.json`, `notes.json`, `chats.json`, `colors.json`, `rates.json`,
`aikey` (mode 600). Plus `UserDefaults` (bundle `com.chum.app`):
hotkeys (KeyboardShortcuts), favorites, aliases, usage log, UI prefs
(`launcherSlightTransparencyKey`, `baseCurrencyKey`, `preferredUnitsKey`,
`transformOrderKey`, `transformDisabledKey`, `hyperKeyEnabledKey`,
`snippetsEnabledKey`, …).

Permissions: **Accessibility** (window control, AX snippet tiers, transformers) and
**Input Monitoring** (snippet expansion). Hyperkey needs only Accessibility.

---

## 5. Known limitations / live gotchas (do not "fix" blindly)

- **External keyboards on macOS 26+ don't pass `CGEventTap`s**, so the hyper
  mutation can't reach their keyDowns — hyper works from the built-in keyboard
  only. Fix would need IOKit HID seizure (blocked keyboard device), not another tap.
- **Secure Event Input starves the whole session tap** with no notification
  (password/sign-in fields, often kept on by password-manager autofill). Mitigated
  for clipboard by the second, non-hyper Carbon shortcut; hyper hotkeys simply can't
  fire there.
- **Ad-hoc signing resets the Accessibility grant on every rebuild.** A self-signed
  "Chum" identity in `Scripts/codesign-identity` (git-ignored; present here, reads
  `Chum`) keeps TCC stable. `package_app.sh` resolves: `CODESIGN_IDENTITY` →
  `Scripts/codesign-identity` → ad-hoc.
- **Never launch the repo dev bundle with `open`** — it registers a second
  `com.chum.app` in LaunchServices and Spotlight drops Chum from app search.
  `Scripts/dev.sh` execs the binary directly for this reason. Repair recipe is in
  `AGENTS.md`.
- **`UpdateChecker` has a hard-coded `repo` constant** (`jeksn/chum`) — update it if
  the GitHub repo moves.
- `LayoutEngine.Request.interGap` exists but `CommandApplier` never passes it
  (documented "revisit later"); uniform gaps currently come from layout math.
- **Electron/Chromium AX trees are lazy** — snippet/transform AX probes have an
  extended cold-start budget for that reason. Don't shorten it.
- **Window frames must be a single snap** — `WindowManipulator.setFrame` applies
  once and only re-applies on a settled off-target read. Don't add re-apply loops.
- **Packaged-app `Bundle.module` patch**: `package_app.sh` rewrites the baked
  absolute resource path to `/Applications/Chum.app/Contents/Resources/<bundle>`
  with same-length slashes. Touching that logic breaks every hotkey Recorder.
- **Never put clipboard image bytes back into `clipboard.json`** — the archive is
  metadata-only on purpose (base64 images made the file 16 MB and cost 130 ms to
  decode). Images are `Clipboard/<uuid>.png` blobs owned by
  `ClipboardArchive`; a v1 file is migrated on load, and the version probe in
  `ClipboardArchive.decode` is what stops a v1 payload being read as v2 and losing
  every image.

### Experiments already tried and reverted — don't re-introduce

- Tinting the launcher panel surface (coal overlay read brown); blur/scale on
  category switches (stutter); animating every panel resize delta (mid-flight
  restarts); re-applying window frames unconditionally (double-set "jiggle");
  IOHIDManager-based hyperkey + its watchdog (silent death); `open`-launching the
  dev bundle; a standalone `ClipboardController` overlay; the launcher's
  cross-section search and favorites/recents tiers; the random placeholder rotation;
  Keychain storage for the AI API key.

---

## 6. Open threads / next candidates

From `docs/ROADMAP.md` (not committed to any order): notarization (Developer ID +
`notarytool`), Sparkle auto-update, a `chum` CLI target, per-display edge gap,
hotkey bindings in export/import, per-app command overrides, snap-to-grid drag
overlay, bulk app import, layout presets, multi-window commands, licensing
(trial + Ed25519 key), landing page / launch material.

Known small cleanups:

- `docs/` holds planning/GTM material (`ROADMAP.md`, `GO_TO_MARKET.md`,
  `MONETIZATION.md`, `MONETIZATION_PLAN.md`) — the three GTM/monetization files are
  git-ignored (`.gitignore` patterns match at any depth), so they stay local. If
  you add more docs, keep root `AGENTS.md` as the feature reference and
  `CHANGELOG.md` at the root (release convention) and link from here rather than
  duplicating.
- The `CHANGELOG` has a single **`v1.2.0` (Dec 5, 2026)** section — **awaiting the
  tag**. `v1.1.0` was prepped but never tagged, so it was folded into `v1.2.0`
  (nothing shipped between `v1.0.1` and this release). Pre-tag checklist: bundled
  smoke test (`Scripts/dev.sh`), including copying an image and relaunching to
  exercise the blob write + `flush()`, and a first launch against an existing v1
  `clipboard.json` to exercise the migration (it keeps a `clipboard.v1.bak.json`
  next to the new file). Then `git tag -a v1.2.0 -m "…" && git push origin v1.2.0`
  (CI builds the signed DMG and creates the GitHub Release); `UpdateChecker` picks
  it up from `releases/latest`.
- The clipboard migration is the only one in this release; it now keeps
  `clipboard.v1.bak.json` and refuses to rewrite the archive if a blob write
  failed, so a bad migration can't drop images.

### Environment note (unrelated to Chum — explains stray "error" dialogs)

The machine's **Mac Mouse Fix 3.1.0 Helper is crash-looping on macOS 26.3**: ~26
crash reports in one minute (SIGABRT during dylib/ObjC initializers at launch, i.e.
the login-item helper dies before it does anything). That produces repeated
"Mac Mouse Fix Helper quit unexpectedly" dialogs. It is **not** triggered by Chum —
the crash happens in the helper's own `+load`/constructor during dyld init. Fix is
to update/quit Mac Mouse Fix. (It was not running at handoff.)

---

## 7. Dev loop (copy-paste)

```bash
swift build                    # debug build (app + test harness)
swift run ChumTests            # custom harness; non-zero exit on failure (180 tests)
Scripts/dev.sh                 # debug build + bundle + relaunch (execs binary, never `open`)
Scripts/package_app.sh         # release build + Chum.app (version from latest git tag)
Scripts/update.sh              # release build + install to /Applications + relaunch
Scripts/make_dmg.sh            # drag-to-Applications DMG in dist/
Scripts/install.sh [--force]   # copy the repo bundle to /Applications
```

Working agreement: verify with `swift build` + `swift run ChumTests`, do manual
smoke checks with `Scripts/dev.sh`, and keep `AGENTS.md` in sync when behavior
changes (it is written for the next agent — precise, with the *why* behind each
invariant).
