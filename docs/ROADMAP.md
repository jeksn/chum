# Roadmap

Ideas for future improvements. Not committed to any order — pick what feels right.
This file is meant to live alongside the project and can be referenced from a landing page.

## Shipping soon

- **Notarization** — sign with a Developer ID certificate and notarize via `notarytool` so Gatekeeper stops warning on first launch. Enables one-click open from the DMG instead of right-click → Open.
- **Auto-update via Sparkle** — replace the current manual DMG download-and-install flow with Sparkle for seamless background updates (still free, no account needed).

## AI chat (next up, after v1.1.0)

Shipped: streaming replies (SSE for OpenAI-compatible, Anthropic, Google), a composer
with a model chip + stop button, and **Quick AI** (⌘↩ in the launcher streams an answer
into the panel; ⌘↩ again continues in AI Chat). Also shipped: the Spotlight-style
"On open: search bar" home. The rest, in rough order:

- **Prompt library ("Prompts, your way")** — `AIPrompt` in Core (id, name,
  instruction, `kind`, enabled + order, mirroring `AppSettings.orderedTransforms`).
  Seed ~6: Summarize, Fix spelling & grammar, Make professional, Explain code,
  Bullet points, Translate to English. Three output kinds, like Raymate:
  `answer` (result in the panel), `replaceSelection` (rewrite the frontmost
  selection in place), `useScreen` (screenshot as context). Surfaces: chips when
  the chat is empty (⌘1–3), searchable rows in the tools panel (like
  `transformEntry`), and a Settings → AI Chat list with reorder/disable/hotkey.
- **In-place AI fix with review** — `replaceSelection` prompts reuse the
  `TextTransformerController` capture path, but show a review strip before
  applying: preview of the rewrite with `esc` Discard / `↵` Replace. This is the
  Raymate "fix it in place" affordance; never silently paste.
- **Attach context** — a `+` in the composer: Selection (AX, already implemented
  for Text Transformer), Clipboard (top item), Screenshot (`screencapture -x`,
  needs the Screen Recording permission). Attachments render as removable chips
  and travel as fenced blocks (or image parts for vision models).
- **Chat list polish** — search the sidebar by title *and* message text, rename a
  discussion, pin it, and show the model a discussion used in its row subtitle.
- **Model + settings depth** — per-discussion model override, temperature and a
  system-prompt/instructions field in Settings → AI Chat, and a model list
  fetched from the provider (`GET /v1/models`) instead of a curated list.

## Visual polish (the "darker, denser, Raycast" pass)

- **Panel surface** — the dark launcher should read near-black with a hint of
  blur, a 1px hairline border (`white @ 8%`) and a deeper shadow. Keep the
  translucent material underneath so the blur still shows; the earlier rejected
  experiment was a *brown* overlay — neutral black is the target.
- **Message rendering** — assistant replies unbubbled (full-width, 13.5pt,
  lineSpacing 3), user replies stay right-aligned pills at `chumBlueDark` 18%;
  code blocks get a language header + copy button; hover actions (copy,
  regenerate, continue) on the assistant column.
- **Streaming affordances** — blinking caret while text arrives, three-dot pulse
  instead of the "Thinking…" spinner row, and an empty-chat state with three
  suggested prompt chips (⌘-numbered).
- **Density** — rows at ~36pt with 6px vertical padding, 5–6pt radii, 12–13pt
  labels, monospace hotkey chips; a single accent color (`chumBlue`) used only
  for selection, focus rings and the send button.
- **Keyboard discoverability** — a one-line hint row in the tools panel and the
  composer (`⏎ send · ⇧⏎ newline · esc close`), dimmed, shown on hover.

## Larger features

- **CLI tool** — a `trast` command-line target (`trast apply "Left Half"`, `trast list`, `trast picker`) that reuses `URLDispatcher` / `CommandStore`. The URL scheme works from `open` but a dedicated CLI is more ergonomic for scripts.
- **Per-display gap** — allow configuring the edge gap per display instead of a single global value.
- **Include hotkey bindings in export/import** — the current export saves command and shortcut definitions but not their hotkey assignments. Encoding `KeyboardShortcuts.getShortcut(for:)` into the export bundle would make configs fully portable.
- **Per-app command overrides** — different layouts for different apps (e.g. Safari always opens at Left Half, Terminal always at Maximize). Needs an app-bundle-ID filter on commands and a lookup path in `CommandApplier`.
- **Snap-to-grid drag overlay** — a visual overlay that snaps the dragged window to a configurable grid, as an alternative to predefined commands.
- **Bulk app import** — add multiple apps as shortcuts in one pass from the shortcut editor.

## Considering

- **Layout presets** — save and restore a full set of window positions across all open windows (like Raycast's "Restore Window Positions"). One command puts every window back where you want it.
- **Multi-window commands** — apply different layouts to multiple windows at once (e.g. "two side-by-side", "three columns"). Currently commands only target the focused window.
- **Keyboard-driven window switching** — after applying a command, quickly cycle through windows in the same layout region with a hotkey.
- **Space-aware commands** — apply a layout only to windows on the current Space, ignoring windows on other desktops.

## Licensing & monetization

- **14-day trial + license key** — offline Ed25519 license validation via CryptoKit. 14-day full trial, then locked. $5 one-time via Paddle list fulfillment.
- **LicenseTool CLI** — developer-only tool for generating Ed25519 key pairs, single keys, and batch .txt files for Paddle upload.
- **License settings tab** — trial status, license key entry, "Buy Trast" link to Paddle checkout.

## Marketing & launch

- **Landing page** — one-screen: headline, gif, features, $5 one-time, download + buy buttons, comparison vs Rectangle/Magnet, FAQ.
- **Screen recording** — 15-30 second gif of the launcher in action.
- **Staged rollout** — warm network first, then niche communities (r/macapps, r/macsetups), then broader launch (Product Hunt, HN Show HN).
