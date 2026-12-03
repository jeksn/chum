# Chum — project status & handoff

**Last updated:** 2026-12-03 (working tree clean; last change set committed and pushed)
**Audience:** whoever picks this up next (any agent/harness). Read this first, then
`AGENTS.md` — that file is the deep, per-feature reference and the source of truth
for behavior and gotchas. This file only covers *where things stand right now*.

---

## 1. Snapshot

| | |
|---|---|
| Repo | `/Users/jeksn/Dev/projects/chum` (bundle id `com.chum.app`, URL scheme `chum://`) |
| Branch | `main`, in sync with `origin/main` |
| Version | latest tag `v1.0.1`; `main` is now **7 commits past it** (`git describe`: `v1.0.1-7-g…`) |
| Stack | Swift 6.2.4 (SwiftPM only, no Xcode project), macOS 26.3, Command Line Tools — **no XCTest** |
| Build | `swift build` ✅ clean |
| Tests | `swift run ChumTests` ✅ **180 tests, 180 passed, 0 failed** |
| Working tree | ✅ **clean** — the launcher restructure, Clear formatting, and docs moves are all committed (see §2) |
| Installed app | `/Applications/Chum.app` 1.0.1 (built before this change set) was running at handoff. The repo `Chum.app/` is a dev bundle, git-ignored |
| Docs | Root: `README.md`, `AGENTS.md` (feature reference, in sync with `main`), `CHANGELOG.md`. `docs/`: this file plus `ROADMAP.md`, `GO_TO_MARKET.md`, `MONETIZATION.md`, `MONETIZATION_PLAN.md` |

There are no `TODO`/`FIXME` markers in `Sources/`. Open work lives in §5/§6 and
`docs/ROADMAP.md`.

⚠️ **History is published:** commits made here show up on `origin/main` right after
they are created (observed — something pushes automatically; treat history as
unrewritable, no force-pushes).

---

## 2. The change set that just landed

Three commits, all green on `swift build` + `swift run ChumTests`, and changelogged
under `## Unreleased` in `CHANGELOG.md`.

| Commit | Subject |
|---|---|
| `d94c636` | Launcher: the tools panel is the home surface, no cross-section search |
| `4a55a21` | Text Transformer: Clear formatting transform |
| (docs) | Docs moves + `CHANGELOG` entry + `AGENTS.md`/`README.md` sync + this file |

⚠️ **Not manually smoke-tested.** The launcher restructure is verified by the build
and the unit tests only — nobody has clicked through a packaged/dev build yet. Do
this before talking about it publicly: `Scripts/dev.sh`, then check — plain hotkey
lands on the tools panel; ⌘1..n mapping and row badges; typing finds apps,
transforms, shortcuts; each tool's search is scoped; Color Picker's first row is
the eyedropper; Shortcuts tool → "Add New Shortcut" opens Settings → Shortcuts;
Esc steps tool → tools panel → close; panel heights/animations still right (see the
resize invariants in `AGENTS.md` — the change touches category switching).
Note `Scripts/dev.sh` kills any running `Chum` (including the `/Applications` copy)
and relaunches the repo bundle's binary from `nohup`.

One blemish: the `ROADMAP.md → docs/ROADMAP.md` rename was already staged when the
launcher commit was made, so it rides inside `d94c636`. Harmless, and not worth a
history rewrite now that the commits are on `origin`.

### 2a. Launcher restructure — the tools panel is now the home surface

This is the big one; it rewrites the launcher's navigation model.

- **`Category.all` is the tools panel.** A plain launcher open lands there (no
  remembered category at all — `LauncherController.lastShownCategory` was deleted;
  previously only AI Chat was remembered).
- **No cross-section "search everything" search.** Each category searches only its
  own contents (`includesInCategory`), and the search prompt is per-category
  (`LauncherViewModel.placeholder`, replacing the random placeholder rotation).
- **The home search** (`LauncherViewModel.toolsPanelMatches`) searches tool rows +
  enabled text transforms (name only, never the subtitle) + configured shortcuts +
  **every installed app** + the calculator result. Results are one flat
  score-ordered list in a single section, so `sectionOrder` can't re-sort them and
  no headers render.
- **`Shortcuts` is now a real tool** (`Category.shortcuts`, appended just before
  Chum in `toolCases` so existing ⌘-numbers keep their muscle memory). Rows come
  from `shortcutItems()` (built on demand — app shortcuts are folded into
  Applications rows in `makeItems`, so they have no `.appShortcut` index entry) and
  the list is led by an `addShortcut` action that hands off to
  `LauncherController.openShortcutsSettings()`.
- **Chum tool is now the only surface** for Settings / Check for Updates / Quit.
- Removed: `LauncherItem.categoryEntry` (the "Browse" rows), `visibleCases`,
  `showsRecentActivity` / `showRecentActivity()`, the search bar's
  "show tools and recents" list button, and the Tab/↓-opens-recents shortcut
  (Tab and arrows now just walk the list).
- Result-list ranking deliberately has **no type priority** — a better fuzzy score
  wins (so "trans" → Transmit app over Text Transformer), with an alphabetical
  tie-break. Aliases are the manual override. An exact alias match still ranks
  first, but now inside the item's own category.
- **`AGENTS.md` describes this** (new "Launcher tools panel (the home view)" and
  "Shortcuts tool" notes, updated calculator/aliases/text transformer notes), and
  `README.md` was updated to match (tools panel home, ⌘1..n, scoped search, new
  tool bullets).

### 2b. Text Transformer: new "Clear formatting" transform

- `TextTransform.clearFormatting` (first in the enum, so it's the first row in the
  tool) strips HTML tags + entities, tabs, runs of spaces, and stacked blank lines,
  keeping line/paragraph structure. Hand-rolled tag/entity scanners, no regex; a
  literal `<` in prose (`5 < 6`) survives.
- 11 new assertions in `Tests/ChumTests/TextTransformTests.swift`
  (`TextTransform.clearFormatting`).

### 2c. Color Picker: "Pick Color from Screen" leads the list

- `recentItems(for: .colorPicker)` already prepends the pick row, but
  `makeSections` re-grouped by `sectionOrder` ("Colors" before "Chum"), so the
  action rendered last. `updateResults`' empty-query branch now passes a
  per-category order: `LauncherViewModel.sectionOrder(for:)` hoists `"Chum"` to the
  top for `.colorPicker` only. Search in that category is Colors-only, so the
  hoist affects nothing else.
- `makeSections(from:order:)` is the new primitive; the old signature forwards to it.
- This rode in the launcher commit (`d94c636`).

---

## 3. Recent history (last 6 commits)

- `4a55a21` — Text Transformer: **Clear formatting** transform (+ tests).
- `d94c636` — Launcher: tools panel is the home surface, no cross-section search,
  Shortcuts tool, Color Picker pick-row ordering (+ the ROADMAP move).
- `621ef0d` — Clipboard: second plain recorder ("Clipboard History Fallback") for
  hyper combos that die in Secure Event Input.
- `b9e5f69` — Text transforms became searchable rows in the launcher (the
  `applyTransformDirectly` path).
- `de3cee9` — Snippet expander/hyper reliability: Chromium-family paste set,
  cold-AX-tree probe budget, hyper tap re-arm state reset.
- `636940d` — Usage memory (`UsageScore`, decayed frequency) drives empty-list
  ordering + a bounded fuzzy bonus.

---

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
`clipboard.json`, `snippets.json`, `notes.json`, `chats.json`, `colors.json`,
`rates.json`, `aikey` (mode 600). Plus `UserDefaults` (bundle `com.chum.app`):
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
- The `## Unreleased` changelog section should become `v1.1.0` (or whatever tag) at
  release time; the launcher restructure is user-facing enough to warrant a minor
  bump.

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
