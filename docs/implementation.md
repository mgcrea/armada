# What is built

Status on 2026-09-11: **a working macOS app**, covering the first two of v1's three
features. [design.md](design.md) still describes v1 in full and remains the plan; this doc
says what of it exists, what was deliberately left out, and the things a reader would
otherwise have to rediscover.

The app lives in `apps/apple`. `make run` builds and launches it, and `make test` runs every
suite; what CI gates on is listed in the [README](../README.md#working-on-it).

## What it does

- **Sessions**, per account: every live Claude Code session with its title, project, age and
  inferred state, beside a detail pane that includes how full its context window is.
- **Usage**, per account: the 5-hour and 7-day windows with reset times, asked of the
  account directly through a headless `claude` and falling back to the cache on disk, with
  a badge saying which answered and how old it is. Each sidebar row carries the account's
  windows as thin bars, with its session count under the icon; the overview lists them in
  full, per-model ones included.
- **Menu bar**: an accessory app (`LSUIElement`) with a popover summarising every account,
  and a template glyph that fills when anything is working.
- **New sessions**, per account: the detail pane with nothing selected is an account
  overview — its plan windows with pace and projection over the week's chart, and one New
  Session pull-down (a folder picker, and on Claude Code a supervisor session). Above the
  list, a row of tiles counts its sessions by state, with their projects and context.
  "New Session in <project>" is also on a session's right-click. Starting one opens a terminal window with `claude` or
  `codex` running in that folder on that account: Armada writes a startup script and
  hands it to Terminal, never owns the process, and the new session arrives through the
  watchers like any other.
- **Projects**: folders saved across accounts, in a pane of their own under Usage — the list
  on the left, the selected project on the right. A project starts a session on its default
  account or any other, lists the live sessions whose folder is the
  project's or below it (the deepest saved project wins), and renames, moves or removes the
  project in place. Saved to `projects.json` beside the usage history. Starting a Claude Code
  session in a saved project marks its folder trusted in that account's `.claude.json`
  (`ClaudeTrust`), so the session opens without the trust dialog; it is the one write to a
  vendor's folder. The pane also shows the tokens spent there, from a ledger the usage index
  builds in the background over every transcript and rollout (`usage-index.sqlite`).
- **MCP server and supervisor**, opt-in: an MCP server on `127.0.0.1` (Settings ▸ MCP Server) with eleven read
  tools (one, `armada_wait`, a long poll) and, behind its Allow writes switch, nine tools: `armada_start_session`, `armada_close_session`, `armada_send_message`, `armada_focus_session`, `armada_save_schedule`, `armada_delete_schedule`, `armada_room_open`, `armada_room_post` and `armada_room_round`; and
  a Start Supervisor Session button that opens an ordinary Claude Code session with that
  server attached, its read tools pre-allowed (never the start or close tool), and a brief. The session is the chat: ask it
  which sessions need you, what one is doing, or how much plan is left.
- **Voice**, opt-in (Settings ▸ Voice): a global shortcut opens a card at the top of the
  screen, Parakeet v3 (or Apple's dictation until Parakeet is downloaded) turns the question into
  text on the Mac, a headless `claude` Armada runs on
  the chosen account answers through the same MCP server (allowed `armada_start_session` only
  while Allow writes is on, and it starts one when asked rather than confirming first), and the
  reply is spoken a sentence at a time, in a system voice or in Kokoro once downloaded. Press or
  hold, chosen in Settings. That `claude` has no built-in tools and only the seven
  read tools, continues the conversation for follow-ups, and closes after five idle minutes.
- **Archive**, opt-in per account (Settings ▸ Archive, or the switch on an account's overview):
  copies each Claude Code account's `projects/` and each Codex home's rollouts into an
  `Armada Archive` folder inside a folder the person picked, such as a NAS share, appending
  whole lines to a transcript as it grows and never deleting anything unless a retention period
  is set. `TranscriptArchive` holds the rules, `TranscriptArchiver` when it runs.
- **Build slots**, opt-in (Settings ▸ Build Slots, built 2026-11-24): a machine-wide queue for
  `swift build`, `swift test` and `xcodebuild` builds and tests, two at once by default, across
  every repo, agent and terminal. `swift` and `xcodebuild` shims in `~/.local/bin` run Armada's
  `Contents/Helpers/buildslot`, which takes a kernel file lock in the build's own process, so the
  queue works with Armada quit and a dead build never keeps its slot. A queued build says so on
  stderr (`buildslot: waiting for a slot …`), the session that started it shows `building` or
  `waiting for a slot` on its row, Builds in the main window lists the whole queue, and
  `armada_get_build_slots` reads it. The design is
  [the spec](superpowers/specs/2026-11-24-build-slots-design.md).
- **Settings** on `swift-support-kit`'s shared scaffold, with an About pane and the Help
  menu.
- **Codex**, as a spike: a second sidebar section with its own pane, sessions and plan
  limits, read from `~/.codex`, a card in the global Usage pane beside the Claude accounts,
  and the same context panel in its detail pane. See below — it is real code and shipped
  behaviour, but it was written in one pass to find out what Codex makes possible, and it is
  the part most likely to want revisiting.

Not built, and all of it deliberate: **messaging** (v1's third feature), hooks, `hubctl`,
the Unix socket, the messaging MCP surface (`send_message`, `list_agents`), and anything that
writes to a vendor's config. This app
only ever reads `~/.claude*` and `~/.codex`.

## The shape

The **account** — one Claude config folder — is the unit everything hangs off, because it is
the unit the data is organised by. Two folders share nothing: separate sessions, separate
transcripts, separate rate limits.

| Type | Holds |
| --- | --- |
| `ClaudeConfigFolder` | the one seam for a folder's paths; `discoverAll()` finds them |
| `Account` | a folder plus its identity, usage and session watcher |
| `Accounts` | every account; one timer and one FSEvents stream for the config files |
| `SessionWatcher` | one per account — FSEvents on its `sessions/` and `projects/` |
| `SessionRegistry` | decodes `sessions/<pid>.json` |
| `TranscriptLocator` | session → transcript path, with the encoding fallbacks |
| `TranscriptTitle` | tail and head reads, the title, and the unanswered-`tool_use` state check |
| `TranscriptContext` | context totals, the growth series, the baseline and the compaction record |
| `ContextWindow` | how big the window is, and which of four sources said so |
| `UsageSnapshot` / `AccountIdentity` | the two halves of `.claude.json` |
| `ClaudeControl` | one control request to a headless `claude`, and its answer |
| `ArmadaProcess` (package) | `ChildProcess`, on swift-subprocess: the short commands Armada asks for an answer (`claude` and `grok` control requests, `codex queue`, VS Code's `code`), each bounded by a deadline, stopped with its task, and stopped by its process group; and `LoginShell`, the login profile read. The voice supervisor and headless Grok turns stay on `Process`; `make -C apps/apple test` |
| `UsageProbe` | `get_usage` — the live figures, the way the VS Code extension gets them |
| `ContextProbe` | `get_context_usage` — the prefix breakdown a transcript cannot give |
| `ContextCompositions` | those breakdowns per project, cached for the life of the process |
| `ProcessAncestry` | what the kernel says about a pid: parents, start time, tty, exe path |
| `SessionHost` / `SessionHostLookup` | which app a session's process belongs to, cached |
| `FocusSession` | brings that app forward — see [focusing-sessions.md](focusing-sessions.md) |
| `HostWindow` | picks the app's window by title, when Accessibility is allowed |
| `SessionOrder` | how the session list is sorted and grouped — shared by both panes |
| `SessionSortMenu` | that choice as one menu, and the grouped list's section header |
| `NewSession` | writes a session's startup script and hands it to a terminal |
| `TerminalApp` | which terminals can be handed one, and which of them is chosen |
| `NewSessionLauncher` | the click, and the alert when a launch fails |
| `AccountOverview` / `CodexOverview` | the detail pane with nothing selected, per vendor |
| `OverviewUsageSection` | the plan windows and the week both overviews open on |
| `NewSessionToolbarItem` | New Session in the window's toolbar, added by each account pane; ⌘N |
| `SessionToolbarItems` / `ForkToolbarItem` | the selected session's actions in the toolbar: Focus (⌘O), Read Transcript (⌘T), Fork (⌘D) and Continue on for Claude Code; Fork alone for Codex and Grok Build |
| `SessionListBar` | the tiles above an account's list, one per state plus projects and context, and the sort menu |
| `SessionTallySection` | the same counts as a form section, for a selection of several sessions |
| `RecentProject` | the folders an account has run in, the latest where New Session's picker opens |
| `ProjectPath` | folder matching on whole path components, and which saved project a `cwd` belongs to |
| `Project` / `ProjectsFile` | a saved folder and the agent it starts; `projects.json`, versioned |
| `ProjectStore` | the saved list, each folder's symlink-resolved spelling, the live account behind an agent |
| `ProjectsPaneView` / `ProjectRow` / `ProjectDetail` | the Projects pane: the list, the selected project, and "Add to Projects" |
| `UsageLines` | one transcript or rollout line → the tokens it spent |
| `UsageIngest` | whole lines of a chunk → contributions, a cursor, and the dedupe claims |
| `UsageLedger` | `TokenTally`, `StableHash`, `LocalDay`, and the snapshot the app holds |
| `UsageIndexer` / `UsageDatabase` | the background pass and its SQLite ledger |
| `UsageIndex` | when a pass runs, and the snapshot and progress the views read |
| `ProjectStats` / `ProjectUsageSection` | the ledger rolled up into projects, and how the pane shows it |
| `ProjectsSnapshot` (package) / `ProjectsBridge` | `armada_get_projects`'s second hop: stored projects, ledger and live sessions copied in one main-actor hop, rolled up after it |
| `SessionStarter` (package) / `SessionStarterBridge` | `armada_start_session`'s door: one main-actor hop that re-checks the project, resolves the account, throttles and launches; mints the `--session-id` for a terminal launch, and for `resume` refuses a live or recently written session and finds the account and folder from the transcript |
| `MessageSender` (package) / `MessageSenderBridge` | `armada_send_message`'s door: checks the switch, the session and its account's hook on the main actor, writes the labelled message into the session's inbox, and watches it for three seconds to say delivered or why it is queued |
| `MessageHook` | the Stop hook's script and command, and the byte-level edit that adds or removes it in a `settings.json`; `make unit` runs the real script |
| `MessageDelivery` / `SessionInbox` | Settings ▸ MCP Server ▸ Deliver messages: writes the script, syncs every account's `settings.json` to the switch at launch and on change; the inbox a message is written to, and whether a hook is listening |
| `SessionCloser` (package) / `SessionCloserBridge` | `armada_close_session`'s door: one main-actor hop that re-checks the session's state and ties its pid to it by start time, then `SIGTERM`, a wait, and `SIGKILL` for one still there |
| `RecentSessions` / `RecentSessionsSection` / `SessionResume` | a project's Recently ended: a filter over the ledger's `sessions` rows by the stats' own ownership rule (`make unit` checks it), titles read from each transcript's tail off the main actor, a click to read, a button to resume and a right-click to continue on another account through `TranscriptHandover`; `SessionResume.prepare` is the not-live, not-just-written, folder-in-a-saved-project check, shared with `armada_start_session`'s resume, with typed refusals each caller words |
| `SessionHistory` / `SessionHistoryList` / `SessionHistoryDetail` | an account's History: the ledger's `sessions` rows with no process behind them (`make unit` checks the filter, the day cut, the search and the count), transcripts found by one listing of each account's `projects/` folders, titles read off the main actor in batches and cached by path and write date; the detail reads the last reply from a 512KB tail and reuses Recently ended's Resume and Continue on (`SessionResumer`, whose `continueElsewhereReporting` is the batch's) |
| `SessionClosing` / `SessionClosePolicy` | Close Session in the details, the row menus and the popover: asks before closing a session that is mid-turn, sends it through `SessionCloserBridge` as a person, and holds the refusal for whichever pane is up; the policy is the one difference from an agent's close, no throttle, and `make unit` checks it |
| `SessionFocuser` (package) / `SessionFocuserBridge` | `armada_focus_session`'s door: finds the session's host on the main actor, runs the rows' `FocusSession.focus`, and falls back to LaunchServices when Armada, not frontmost, has its activation declined; one focus per two seconds |
| `LaunchScript` | the startup script's plain-text parts: shell quoting, and an opening message read from its file |
| `ArmadaMCP` (package) | the twenty tools, `FleetSource` and its snapshot types, `SessionStarter`, `SessionCloser`, `SessionFocuser`, `ScheduleStore`, `RoomStore`, the transcript condenser; `make -C apps/apple test` |
| `FleetBridge` | the one main-actor door from a tool call to `Accounts` and `CodexAccounts` |
| `MCPServerController` | the loopback listener, its Keychain token, and when it runs |
| `MCPServerPane` | Settings ▸ MCP Server: the switch, the port, what an agent may do, the client rows, the supervisor launch |
| `SupervisorMCPConfig` | the 0600 MCP configuration both supervisors are started with |
| `ArmadaSupervisor` (package) | voice's decisions with no audio or UI: stream-json decoding, the voice `claude`'s arguments, sentence chunking and Kokoro's phoneme splitting, the stored voice choice, the silence rule, the shortcut reducer; `make -C apps/apple test` |
| `VoiceController` | voice's coordinator: performs `VoiceTurn`'s effects, holds what the card shows, starts and resumes the voice `claude` |
| `VoiceCapture` | the microphone and the recognizer for one question: Parakeet, transcribed again every half second, or `DictationTranscriber` |
| `ArmadaSpeech` (package, dynamic framework) | `ParakeetRecognizer` and `KokoroSynthesizer`: FluidAudio's Parakeet v3 and Kokoro-82M, their offline loads and their downloads |
| `SpeechModelStore`, `VoiceRecognitionSection` | whether each model is on the Mac and loaded, and Parakeet's Download button and its progress (Kokoro's is in `VoicePane`) |
| `SupervisorProcess` | the headless `claude` voice owns: frames to stdin, stream-json events back, closed when idle |
| `VoiceShortcut`, `ShortcutRecorder` | the one global chord through `RegisterEventHotKey`, and the Settings control that records it |
| `VoiceOverlay`, `Speaker` | the non-activating card at the top of the screen, and the speaker: a system voice or Kokoro per sentence, in order |
| `VoicePane` | Settings ▸ Voice: the switch, the shortcut, the account, the voice and a button to hear it |
| `BuildSlot` (package) | `BuildSlotCore`, Foundation and Darwin only: which invocations queue (`Invocation`), the holder label, settings, the memory-pressure read, the slot record, the lock files and the reader every observer shares (`LockFile`, `LockProbe`, `QueueReader`), the acquire decision, the nesting rules, the stderr lines, the real-tool walk, the exit mapping, the shim installer, session matching and the `PATH` check. The `buildslot` executable over it: the shim path, `run`, `status`, `install` and `uninstall`. `swift test --package-path Packages/BuildSlot`, in `make -C apps/apple test` |
| `buildslot` (Xcode target) | the same `main.swift` compiled against `BuildSlotCore`, copied to `Contents/Helpers` by an Embed Helpers phase, signed by the root Makefile's `sign` before the app |
| `BuildSlots` | Settings ▸ Build Slots' state: the switch, `settings.json` at its fixed path, installing and removing the shims (Release bundle only), the login shell's `PATH` check |
| `BuildSlotMonitor` | the queue as the app shows it: polls the lock folder off the main actor, matches each holder and waiter to a session (`SessionMatch`), feeds the rows, the Builds pane, the popover line and the MCP bridge |
| `BuildSlotsPane` | Settings ▸ Build Slots: the switch, Slots, Memory, the `PATH` warning and refused installs, whether the menu bar shows the queue, the line on what does not queue |
| `BuildsPaneView` | the main window's Builds: what runs and what waits, each row opening its session. Listed while the switch is on or the queue holds anything, and not behind the licence, since the queue is not |
| `BuildSlotBadge` | a session's build as caption text in its row (`building · 2 min`) and a line in its detail pane |
| `BuildSlotsSnapshot` (package) | `armada_get_build_slots` and each session's `buildSlot` in `armada_get_fleet` and `armada_get_session`: what the monitor last read, handed over by `FleetBridge` in its own hop, in plain strings so `ArmadaMCP` never imports `BuildSlotCore` |

The Codex half mirrors it, name for name, and shares the icon lookup (`VendorIcon`), the
usage views (`WindowRow`, `SidebarUsage`, `UsageBar`, `UsageResetLine`), the list's sort and grouping
(`SessionOrder`, `SessionSortMenu`), and the context panel — `ContextPanel` takes figures
rather than a session, so `ContextSection` and `CodexContextSection` are two short adapters
over one renderer and cannot drift:

| Type | Holds |
| --- | --- |
| `CodexHome` | the one seam for a Codex home's paths; `discoverAll()` finds them |
| `CodexAccount` / `CodexAccounts` | a home plus its watcher; every home |
| `CodexWatcher` | FSEvents on `sessions/` and `thread-writer-locks/`, and the scan |
| `CodexRollout` | bounded head and tail reads of a rollout — meta, state, limits |
| `CodexLocks` / `CodexTitleIndex` | who is live; what things are called |
| `CodexSession` / `CodexSessionState` | one session, and the three states it can be in |
| `CodexContext` | `token_count` → `ContextReading`, the growth series, the opening figure |
| `CodexCLI` | where `codex` is — including inside the Codex app and the VS Code extension |

Session watching is per account and config watching is shared, which is not an
inconsistency: each folder has its own directory trees worth a dedicated stream, while the
`.claude.json` files are a handful of documents with no per-folder cadence to justify one.

## Things that will bite the next person

Each of these cost time here, and none is visible from the code that depends on it.

- **`Session.registry` is replaced on every rescan, not held from adoption.** Claude Code
  rewrites the registry file in place — `status`, `waitingFor` and `updatedAt` all move
  inside it — so a cached copy silently freezes the session's state and its last-activity
  time at the moment the row first appeared. `SessionWatcher.rescan` assigns the fresh
  one onto the surviving `Session`.
- **`SessionRegistry.waitingFor` is display text, not an enum.** Claude Code builds it
  from a per-dialog table and the set grows with each release. Render it; never branch on
  it. `status` is the closed vocabulary — see `SessionState.init(registryStatus:)`.
- **A session list group's id is the folder's `cwd`, never its name.** Two checkouts can
  both be called `api`, and a `ForEach` keyed on the title then runs two sections under
  one id — which renders as sections showing each other's rows and looks like a SwiftUI
  bug. `SessionGroup.id` is the path; the name is only the title.
- **A project matches on whole path components and on its resolved path.** `/work/armada`
  is a string prefix of `/work/armada-old`, so `ProjectPath.contains` decides at a `/`. And
  the open panel can hand back a symlinked path while Claude Code records the resolved `cwd`,
  so `ProjectStore` keeps both spellings, resolved with `realpath(3)`:
  `resolvingSymlinksInPath` also strips a leading `/private`, which turns the `/private/tmp`
  a session records into a `/tmp` that matches nothing.
- **A message can be in two transcripts, and nothing says so.** A resumed, forked or
  `bridge-session` mirror transcript copies earlier messages with the same `message.id`, the
  same timestamp and the same `cwd` under a new `sessionId`; 52 of them were shared by two
  files in one folder here on 2026-09-14. Within a file, every content block of a message
  repeats its `usage` (226 lines, 52 messages). So the ledger dedupes on the id across every
  file, first seen wins. The same goes for Codex: a forked rollout replays its parent's
  `token_count` totals before its own, with no marker, so a cumulative total already counted
  counts for nothing.
- **Codex moves old rollouts into `archived_sessions/`**, flat, keeping the file name. The
  index keys a rollout on the uuid in its name and follows it by inode, so a move is a path
  update and not a new file.
- **A transcript's `cwd` moves with the agent's shell.** 163 of the 300 newest here carry more
  than one. A session belongs to the folder it started in: the first `cwd` of its own
  transcript, which its subagents take too.
- **Never `Hasher` for anything stored.** It is seeded per process, so a dedupe key written by
  one launch matches nothing in the next. `StableHash` is FNV-1a.
- **The kit's write gate is `gate:`, not the annotations.** `MCPTool.mutates` is
  `gate == .requiresWrites`; `.mutating(...)` only tells a client what the tool does. A tool
  annotated as mutating and left at the default `.always` is listed and callable with Allow
  writes off.
- **An agent's opening message is made safe by refusing, not by quoting.** Both CLIs take it as
  the trailing word on their command line, and a message that begins with `-` is a flag
  (`--dangerously-skip-permissions`), `!` is shell mode and `/` a slash command, whatever the
  quoting. So `Tools.promptRefusal` refuses those, the message travels in a 0600 file the script
  reads and deletes, and it reaches the command line as one double-quoted word. It is still
  visible to `ps` for the same user while the agent runs, which SECURITY.md puts out of scope.
- **`.tag` and `.id` on a session row are two different jobs.** `.tag` is what the list's
  selection and `.contextMenu(forSelectionType:)` read; `.id` is what
  `ScrollViewReader.scrollTo` matches, which is how the menu bar panel reaches a row a
  long way down. `List(_:selection:)` supplied the second for free out of `Identifiable`;
  the builder `List` the grouped list needs does not, so both are written out.
- **`SessionWatcher.rescan`'s sort is the baseline order, not the presented one.** It
  exists because `next` is a dictionary with no order, and it is also what the menu bar
  panel reads through `Accounts.allSessions` — the panel shows three of nineteen, so its
  three have to stay the newest three whatever the window is sorted by. The window layers
  `SessionOrder` on top rather than changing it.
- **`CLAUDE_CONFIG_DIR` must have no trailing slash, and failing that is silent.** A
  slash makes Claude Code report `rate_limits_available: false, subscription_type: null`
  — the same answer as a wrongly-set default folder, and `UsageProbe` returns nil for it
  like any other failure, so the account quietly shows its on-disk cache forever. It is
  the difference between an account with 981 recorded usage samples and one with 11. Use
  `ClaudeConfigFolder.path` (and `CodexHome.path`), never `base.path` — `base` is built
  with `directoryHint: .isDirectory` and therefore ends in a slash.
- **A launched terminal window inherits nothing from Armada.** Measured 2026-09-13, with
  `CLAUDE_CONFIG_DIR` exported in the process that ran `open` and empty in the shell that
  came up: LaunchServices hands the request to Terminal, whose windows carry *its*
  environment. So every account decision has to be written into the script, and the user's
  own `.zshrc` runs before it. That is why `NewSession` emits `unset CLAUDE_CONFIG_DIR`
  for the default folder rather than leaving the variable alone — a profile that exports
  it for a second account would otherwise start every "Default" session on that account.
  The same asymmetry `ClaudeConfigFolder.usageJSON` records: exporting the default
  folder's own path is not a no-op, it makes the session look signed out.
- **A terminal only qualifies if opening a `.command` file *runs* it.** Terminal.app does,
  measured; the file must also be `chmod 700` or it opens in an editor instead. WezTerm,
  kitty and Alacritty are out on the belief that they take a command as an argument (`-e`)
  rather than as a document — which is an assumption, not a measurement, and the way to
  settle it for any of them is to read `CFBundleDocumentTypes` in the bundle.
- **Ghostty was out on that same assumption and it was wrong.** Ghostty 1.3.1 declares
  `.command` and five other script extensions as "Terminal scripts", and measured on
  2026-09-18 it runs the file, honours the script's own `cd`, and closes the surface on a
  clean exit — which is what the startup script's wait-only-on-failure ending depends on.
  It needed **no branch in `NewSession.start`**: the document path is Terminal.app's. A
  cold launch opens Ghostty's own default window beside the session's; a warm one does not.
- **`codex` is not on `PATH` on a Mac that runs Codex.** It ships inside the Codex app
  (`ChatGPT.app/Contents/Resources/codex`, `codex-cli 0.153.4` here) and inside the VS
  Code extension (`~/.vscode/extensions/openai.chatgpt-<version>/bin/<arch>/codex`).
  `CodexCLI` looks in both, which is what keeps the New Session button real on a Mac with
  only one of them — `CodexIcon` already documents that either can be the only one.
- **The newest entries in Claude Code's `projects` map are scratchpads.** Four of the five
  newest here on 2026-09-13 were `/private/tmp/claude-501/…/scratchpad` directories: the
  per-session working space agents are handed. They exist, they sort first, and they are
  the last folder anyone wants a session in. `RecentProject` drops anything under the
  temporary directories — on location, not on the word "scratchpad", which is a
  convention and not Armada's to rely on.
- **The detail pane no longer falls back to the first session.** `selected` is nil when
  nothing is selected, which is a state with a view of its own — the account overview —
  rather than an empty branch inside `SessionDetail`. Both detail views therefore take a
  non-optional session. The overview is reached at launch, by clicking empty space in the
  list, and by ⌘-clicking the selected row; there is no other way back to it, which is
  the same deal Mail offers and the reason the New Session control lives there rather
  than in the header.
- **`INFOPLIST_KEY_LSUIElement = YES`** is what makes this a menu bar app. Without it there
  is a permanent Dock icon and `DockPresence` is meaningless.
- **Three package products**, each needing *both* a product dependency and a Frameworks
  build file: `SupportKit`, `SupportKitUI`, `SupportKitSettings`. Wrong wiring compiles
  clean until the first `import`. Pinned from **1.1.1** — in 1.1.0 the settings sidebar
  draws and highlights but selects nothing.
- **The pbxproj was generated once and committed as a normal file.** There is no generator
  in the repo on purpose: the fleet's `pbxproj_add_product.py` edits it in place, and a
  regenerating script would clobber those edits. No sibling repo has one either.
- **`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`** means a type is main-actor-isolated unless
  it says otherwise. `TranscriptTitle`, `UsageSnapshot` and `AccountIdentity` are
  `nonisolated` so their file I/O is real background work; dropping that keyword silently
  puts 54MB of transcript reading back on the thread drawing the window.
- **Codex's `total_token_usage` is cumulative and its `input_tokens` includes the cached
  part** — both the reverse of Claude's `usage`, and both silent when confused. Reading
  `total_token_usage` as occupancy puts a session at 133% of a window it is inside; summing
  Codex's input and cached figures double-counts a prefix that is 99% of a warm prompt. See
  [codex-sessions.md](codex-sessions.md#context-window).
- **Occupancy and spend are different numbers, and only one vendor reports both.**
  *Occupancy* is `Session.context?.total` and `CodexSession.context?.total` — the size of the
  current prompt, which falls on compaction and re-counts the cached prefix every turn. That
  is what both panes show. *Cumulative spend* is `CodexSession.totalTokens`, and it is
  **Codex-only**: Claude Code records no equivalent anywhere on disk, and the spawned probe
  cannot supply it either. Do not put them in one column — a figure meaning occupancy in one
  pane and lifetime spend in the other is worse than a figure missing from one of them.
  Building a Claude cumulative would mean accumulating `TranscriptContext.series(…)` per
  request, which needs the formula settled first: excluding `cacheRead` measures new work,
  including it matches what the API bills, and Codex's own formula is known to match
  neither.
- **The three token figures must be summed.** `input_tokens` was **2** on a 389k prompt,
  because everything else was a cache read. Any one of them read as "the context" reports an
  empty session.
- **State is read, not inferred — since 2026-09-12.** The registry's `status`
  (`busy` / `waiting` / `idle`) is the authority, with `waitingFor` naming what a waiting
  session wants; write-recency and the unanswered-`tool_use` rule survive only as the
  fallback for a folder on a build older than 2.1.269. The field is right where the
  inference was most wrong, because it is written on the *transition*: a session ninety
  seconds into a tool call still reads `busy` instead of flipping to idle.
- **The messaging socket was never a state source**, whatever this repo said before
  2026-09-12: it has no query verb, and `ListAgents` reads `status` from the registry like
  everything else. Nothing in the app depended on the wrong belief, but it shaped the
  design discussion for two days.
- **A 64KB tail can hold no `assistant` entry at all.** A session writing file-history
  entries during a long edit burst pushed its last turn 140KB out of range. Context figures
  are held, never cleared, for the same reason `quotaHit` is.
- **`apiBlockIndex` repeats a request's `usage` object** across its blocks. Harmless for the
  newest reading, and it triples the sample count in a growth series — which is why
  `TranscriptContext.series` filters to block 0 and `newestReading` deliberately does not.
- **`message.model` never carries the `[1m]` suffix**, so it cannot tell a 1M session from a
  200k one. `settings.json` `.model` can (`"opus[1m]"`), and is the account default rather
  than the session's truth. See `ContextWindow`.
- **`resets_at` needs `.withFractionalSeconds`** — see
  [limits-accounts-and-terms.md](limits-accounts-and-terms.md#where-plan-limit-data-is).
- **`sessions/` holds `<pid>.<hash>.key` files** beside the registry JSON. Scan `*.json` or
  the session count roughly doubles.
- **`startedAt` is epoch milliseconds**, an `Int`, not a date string.
- **A persisted id must not carry a trailing slash.** `URL.path` on a URL built with
  `directoryHint: .isDirectory` ends in `/`; that leaked into the remembered sidebar
  selection and made a stored value silently fail to match.
- **The sidebar's stored selection needs a vendor prefix.** Claude account ids and Codex
  home ids are both absolute paths, so `SidebarItem` stores Codex as `codex:<path>`.
  Without it `~/.claude` and `~/.codex` are two rows with one stored form.
- **A Codex subagent's `session_meta.session_id` is its parent's id.** Key on the rollout
  filename instead. This is written up in
  [codex-sessions.md](codex-sessions.md#the-filename-uuid-is-the-session-id--session_metasession_id-is-not);
  it is repeated here because the symptom was three rows in a SwiftUI `List` rendering
  another row's content, which looks like a view bug and is not one.
- **Codex has no session registry and no usage cache.** Liveness is a zero-byte flock in
  `thread-writer-locks/`, and the plan limits exist only inside `token_count` events in
  session logs. Both consequences are visible in the UI on purpose: the Codex list is
  "recent" rather than "live", and its header leads with how old the figures are.
- **Plan limits are not a property of the sessions on screen.** They belong to the account,
  and the newest figures on disk are usually in a rollout the session scan has no reason to
  open — it is scoped to recent and locked sessions. Getting this wrong is silent: on
  2026-09-12, with nothing run for 17 hours, the pane showed figures a further day older
  than the newest that existed, because the only rollout in scope belonged to an idle
  session. `CodexWatcher.scan` now always tails the newest rollout in the tree.
  `UsageSnapshot.Source.sessionLog` is the other half of the same point: those figures do
  not decay the way a cache does, so they get their age shown and no staleness warning —
  only a rolled-over window voids them.
- **MCP tool calls run on the listener's connection threads, never the main actor.**
  `FleetBridge` is the only door, and it hops once with `MainActor.run` and reads stored
  properties. Two hops can straddle a rescan and pair one session's state with another rescan's
  context; an `await` or a file read inside the hop runs MCP work on the thread drawing the
  window. Transcript reads happen in the tool, after the hop, off the main actor.
- **`FleetBridge` is a `nonisolated struct`, not a main-actor class.** Under
  `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, a main-actor class conforming to `FleetSource`
  gets an isolated conformance, and that cannot be handed to the listener's threads at all.
- **The supervisor's token travels in a file, never an argument.** `--mcp-config` takes inline
  JSON too, but a process's arguments are readable through `ps`. The file is created 0600 in
  the launch's own temporary directory, and `prune` clears it with the script.
- **The MCP token's Keychain item is per bundle identifier.** Debug and the installed build are
  signed differently, so one shared item would prompt in whichever did not create it. Each build
  has its own token, and the two collide on the port if both are switched on.
- **A Debug build can serve 503 on every authenticated call.** Observed 2026-09-15: `/health`
  answered 401 without the token and 503 with it, and `/mcp` returned "The credential store
  cannot be read right now. Unlock the keychain and try again." It did not clear in an hour, and
  the cause was not diagnosed. A client sees every tool fail, so check `/health` with the token
  before blaming the client.

- **Voice's `claude` is Armada's own child, so the session list hides it.**
  `SessionRegistry.isArmadaProbe` filters every `claude` whose parent is Armada, which is right
  here: it is not a session you started. It is stopped by its pid, never by a pattern.
- **`--safe-mode` is the obvious flag for the voice `claude` and the wrong one.** It drops
  `--mcp-config` too. `--setting-sources local` is what keeps the person's hooks out.
- **A resumed `claude` keeps the system prompt its conversation began with.** A new
  `--append-system-prompt` is ignored on `--resume` (measured on 2.1.273, see
  claude-code-sessions.md), so a reply language, instructions or Allow writes changed during a
  conversation never reached the model: French questions went on getting French answers.
  `VoiceConversation` resumes only when the brief is unchanged, and otherwise the next question
  starts a new conversation.
- **The voice card must never become key.** The shortcut is pressed while typing somewhere
  else, and a panel that took focus would take the next keystroke. The panel settings are
  Cupertino's `DrivingOverlay`'s, where that was measured.
- **A held hot key repeats its press.** `VoiceShortcut` drops presses while the key is down;
  without that, holding the chord in press mode would send the question at once.
- **Writing to a `claude` that has just died raises SIGPIPE**, which ends Armada. The voice
  process's stdin is set `F_SETNOSIGPIPE`, so the write fails instead.
- **The voice `claude` starts while you are still speaking.** `VoiceController` pre-warms it
  on the press, so the second or two it takes is spent before the question exists.
- **FluidAudio lives in its own framework so the audit can name it.** Linked statically, its
  downloader's URLSession symbols would sit in Armada's executable. `ArmadaSpeech` is a dynamic
  library product for that reason alone; do not make it static.
- **FluidAudio downloads whenever it is allowed to.** Loading a missing model fetches it unless
  `ModelHub.offlineMode` is on, so `ParakeetRecognizer.prepare` turns it on before anything else
  and only `download` turns it off.
- **The first Parakeet load on a Mac compiles the model**: 12.8 s measured, 0.13 s every time
  after. `SpeechModelStore.warmUp` loads it when voice is switched on, never on the first press.
- **Kokoro refuses more than 510 phonemes in one call**, counted as Swift characters, and
  FluidAudio at this revision no longer splits for it. `KokoroSynthesizer.samples` cuts each
  sentence's phonemes with `PhonemeSplit` first.
- **Kokoro's G2P files live at a fixed path.** `G2PModel.shared` reads
  `~/.cache/fluidaudio/Models/kokoro` whatever directory the manager is given, so Armada passes
  none, and `KokoroSynthesizer.isInstalled` checks both folders.
- **The lexicon and extra voice packs come through `AssetDownloader`, which offline mode does not
  stop.** Loading reaches it only for a missing file, so `isInstalled` requires the lexicon before
  anything loads.
- **macOS 26.4–26.5.x crash in Apple's BNNS during Kokoro synthesis** (FluidAudio #844, fixed in
  26.6). FluidAudio only logs it, so `KokoroSynthesizer.isSupported` hides Kokoro there.
- **Kokoro's first load compiles seven stages for the Neural Engine**, about 20 s by FluidAudio's
  measure on an M1. `Speaker` reads with the system voice until `SpeechModelStore.voice.isLoaded`,
  so an answer never waits for it.
- **Stop the `AVAudioPlayerNode` before its engine.** An engine stopped under a player left playing
  restarts with that player stuck: `isPlaying` stays true, `play()` does nothing, and the next
  buffer never plays or completes, which left every answer after the first one silent. `Speaker`'s
  `stopEngine` stops the player first whenever the queue drains, on `stop()`, and after an audio
  configuration change, where the system has already stopped the engine.
- **Another app's copy of a model cannot be checked from the outside.** Listing
  `~/Library/Containers/<other app>/Data` fails with "Operation not permitted", even from
  Terminal, and hiding that error makes the folder look empty. That is why voice reads
  FluidAudio's shared models folder and not Cadence's container.
- **FluidAudio's streaming managers do not fit.** `StreamingUnifiedAsrManager` runs an
  English-only model, and the multilingual Nemotron streaming model is a separate download,
  weaker on French. Live words come from running v3 over the growing buffer instead.

Build slots, decided while building them on 2026-11-24:

- **The locks live under `/private/tmp/armada-build-slots-<uid>`, not Application Support.**
  The shim runs inside the agents' sandboxes, and Codex's `workspace-write` refuses writes
  outside the workspace and the temp folders. A write lock needs a writable descriptor, so under
  Application Support every Codex build would run unqueued. Settings stay in Application Support
  (`Armada/build-slots/settings.json`, not keyed by bundle id), which sandboxes may read. Both
  paths are fixed, so a Debug and a Release build share one queue.
- **`fcntl` record locks, not `flock`.** A child never inherits one, so a stray `swift-frontend`
  or test host cannot keep a slot, and `F_GETLK` names the holder's pid without taking the lock.
  The price is two traps: closing *any* descriptor on a file drops the process's lock on it, so
  a holder never opens its own file a second time (`LockFile.isHeldHere`), and `F_GETLK` never
  reports the caller's own locks, so readers skip their own files. A slot is released by
  closing, never by unlinking: a reader holding the old inode could lock it while a newcomer
  locks a fresh file at the same path, and two builds would hold one slot.
- **The lock folder is checked, not trusted.** `/private/tmp` is world-writable, so another
  account could make the path first, open to all or as a symlink. `ensureDirectories` refuses
  anything that is not a directory of this user's, or is one open to group or others, and every
  lock file is opened `O_NOFOLLOW`. A refusal runs the build unqueued and says why. Readers make
  the same checks first (`verifyDirectories`, which creates nothing): the shim's nesting
  pre-read and the app's monitor read a refused folder as an empty queue.
- **The folders are created 0700 by `mkdir`, never by FileManager.** FileManager's `attributes`
  chmod after creating, and a second shim starting at that moment found the folder 755 and ran
  unqueued. Measured: 8 threads creating one fresh folder failed in every one of 50 rounds. Two
  builds right after a reboot is exactly that.
- **The shim runs the tool as a child, not by exec.** Exec would leave the lock with whatever
  the tool becomes, for some invocations a long-lived process. A pass-through (no queue, nested,
  `ARMADA_BUILDSLOT=off`) does exec, as nothing needs to stay behind it.
- **While the child runs, the shim ignores SIGINT and SIGQUIT and forwards SIGTERM and SIGHUP.**
  The child is in the shim's process group, so a terminal's ^C already reaches it; forwarding
  would deliver it twice, and a second SIGINT makes SwiftPM and xcodebuild abort hard instead of
  cancelling. A tty's ^C cannot be told from a `kill` aimed at the shim alone: measured, a pty's
  ^C arrives with `si_pid` set to the writer's pid.
- **A child that crashed makes the shim exit `128 + signal`, not die of it.** INT, TERM, HUP,
  KILL and PIPE are re-raised so a caller sees the same `WIFSIGNALED`; re-raising ABRT, SEGV and
  the other crash signals would have macOS write a crash report blaming `buildslot` each time a
  test crashes. An early test that did re-raise left 25 `bash-*.ips` reports in
  `~/Library/Logs/DiagnosticReports`; `ExitMapping` is now a pure function tested without one.
- **A nested build never waits on its parent, by three rules.** Ancestry: the holder sets
  `ARMADA_BUILDSLOT_HOLDER` to its pid, honoured when that pid is an ancestor, or a build holding
  a slot now (a sandbox can hide the ancestors); an ancestor holding a slot passes without it. Test host: `xcodebuild test` starts its host
  through launchd, so a shim with XCTest's `XCTestConfigurationFilePath` in its environment
  passes at or below a holder's cwd, when both resolve to the same nearest `.git`; a worktree
  under `.claude/worktrees/` has its own `.git` file, so it queues against its main checkout.
  And a 30-minute cap on any wait. Sharing the folder alone is not enough: until 2026-12-26 it
  was, and `make test-app & make test` in one worktree ran at once on one slot, since an app and
  its packages each have their own `.build`. A shim that runs without a lock (unqueued, or at the
  cap) still sets the variable, so whatever it starts passes through rather than queueing behind
  it.
- **The memory rule holds a build back only while another slot is held.** With nothing
  building, waiting cannot relieve the pressure, so the first build always starts. A slot below
  the count that is busy but has no readable record counts as held.
- **`BuildSlotMonitor` polls every 2 s while the switch is on or the last read found anyone,
  and every 30 s otherwise.** A `kill -9`'d holder leaves no file event, so FSEvents cannot do
  it; and slot files outlive their holders, so their presence says nothing. The 30 s idle read
  is what still shows a Release build's queue in a Debug build with its switch off. Turning the
  switch on reads at once.
- **Only the Release bundle (`io.mgcrea.armada`) installs shims.** A Debug build that did would
  leave every build on the Mac depending on a bundle in DerivedData. On a branch, run the Debug
  bundle's own `Contents/Helpers/buildslot install`; the next Release launch takes the shims
  back. The installer never touches a `swift` or `xcodebuild` in `~/.local/bin` without the
  marker line, and uninstall removes only files carrying it: the Release build's switch-off all
  of them, a Debug build's only those calling its own helper (`uninstall(binDir:onlyPointingAt:)`,
  links resolved), so switching a Debug build off leaves the Release shims queueing. A Release
  app translocated by Gatekeeper or run from `/Volumes/…` installs nothing and leaves the shims
  as they are; the next launch from where it stays installs.

## Verifying it against reality

The app's numbers are checkable, and were checked, against the machine it runs on:

```bash
ls ~/.claude/sessions/*.json | wc -l                       # session count per folder
jq '.cachedUsageUtilization.utilization
    | {five_hour, seven_day}' ~/.claude.json               # the two windows
grep -o '"aiTitle":"[^"]*"' <transcript>.jsonl | tail -1   # the title, last match wins

# The context panel's figures, against the session it describes:
tail -c 65536 <transcript>.jsonl | grep '"type":"assistant"' | tail -1 \
  | jq '.message.usage | .input_tokens + .cache_creation_input_tokens
        + .cache_read_input_tokens'                        # "x / y tokens"
head -c 262144 <transcript>.jsonl | grep -m1 '"type":"assistant"' \
  | jq '.message.usage | .input_tokens + .cache_creation_input_tokens
        + .cache_read_input_tokens'                        # "Loaded at start"
grep -o '"compactMetadata":{[^}]*}' <transcript>.jsonl | tail -1

# Codex. The pane's row count, its ordering, and its figures:
find ~/.codex/sessions -name '*.jsonl' -newermt "$(date -d '12 hours ago' -Iseconds)" | wc -l
for f in ~/.codex/sessions/2026/*/*/*.jsonl; do tail -1 "$f" | jq -r .timestamp; done | sort -r
ls -A ~/.codex/thread-writer-locks/                        # live sessions, minus the
                                                           # .coordination.lock
tail -c 65536 <rollout>.jsonl | grep '"token_count"' | tail -1 \
  | jq .payload.rate_limits                                # the figures the header shows

# The MCP endpoint, with Settings ▸ MCP Server switched on:
curl -s -H "Authorization: Bearer <token>" http://127.0.0.1:8790/health   # 200 and the versions
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8790/health    # 401 without the token
log stream --predicate 'subsystem == "io.mgcrea.armada" && category == "mcp"'  # a line per call

# A tools/list round trip. The 2026-07-28 revision wants the method in a header and the
# version in the body's _meta as well; without them the listener refuses the frame.
curl -s http://127.0.0.1:8790/mcp -H "Authorization: Bearer <token>" \
  -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
  -H 'MCP-Protocol-Version: 2026-07-28' -H 'Mcp-Method: tools/list' \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{"_meta":{
       "io.modelcontextprotocol/protocolVersion":"2026-07-28",
       "io.modelcontextprotocol/clientInfo":{"name":"curl","version":"1"}}}}' \
  | jq -r '.result.tools[].name'                          # the armada_* tools: eleven, twenty with Allow writes on

# A tools/call needs the tool's name in an Mcp-Name header too, or the listener answers -32020.
# Same headers as above plus -H 'Mcp-Name: armada_wait', and in the body
# "method":"tools/call","params":{"name":"armada_wait","arguments":{"timeout_seconds":5},"_meta":{...}}

# Message delivery, with Settings ▸ MCP Server ▸ Deliver messages on:
grep -c deliver-message ~/.claude*/settings.json          # 1 per account; 0 once it is off
ls ~/Library/Application\ Support/io.mgcrea.armada.debug/inbox   # a folder per session that has had a turn
pgrep -lf deliver-message.zsh                             # one waiting hook per live session, no more

# Voice, with Settings ▸ Voice and the MCP server on, while a conversation is open:
pgrep -lP "$(pgrep -nx Armada)"                          # the voice claude, Armada's own child
ls ~/Library/Application\ Support/io.mgcrea.armada.debug/voice   # a folder per account; io.mgcrea.armada when installed
ls ~/Library/Application\ Support/FluidAudio/Models/parakeet-tdt-0.6b-v3   # the model voice uses when it is there

# Build slots, with Settings ▸ Build Slots ▸ Queue builds on. Any bundle's helper reads the one queue.
buildslot=/Applications/Armada.app/Contents/Helpers/buildslot
"$buildslot" status                                       # settings, pressure, a line per slot, the waiters
"$buildslot" status --json | jq '{pressure, holders: [.holders[] | {slot, pid, label, argv}],
                                  waiters: [.waiters[] | {pid, label, waitingSince}]}'
head -2 ~/.local/bin/swift                                # the marker line: Armada's shim, not a real swift
grep '^b=' ~/.local/bin/swift ~/.local/bin/xcodebuild    # the helper each shim calls
ls -la /private/tmp/armada-build-slots-$(id -u)/slots    # drwx------; a file per slot ever used
sysctl kern.memorystatus_vm_pressure_level                # 1 normal, 2 warning, 4 critical
ARMADA_BUILDSLOT=off swift build                          # straight through, whatever the queue holds
```

`status` reads the queue the way the shims do, through fresh read-only descriptors and
`F_GETLK`, so it never disturbs it. A slot file whose lock nobody holds is a leftover and reads
as free, whatever its record says. When the lock folder is refused (a symlink, another owner,
open to group or others), `status` says `Not queueing:` and why: that is the one fault that turns
every build unqueued without failing any.

The queue itself is checked with three worktrees of one repo and Slots at 2. Start `swift test`
in each: two run, and the third prints `buildslot: waiting for a slot (2 of 2 busy), held by …`
naming both. `kill -9` one holder's `buildslot` pid (the `pid` in `status`), and the waiter
prints `got slot` within a second. While they run, `swift build --show-bin-path` and
`xcodebuild -version` return at once, the rows of the sessions that started them say `building`
and `waiting for a slot`, and `armada_get_build_slots` lists the same pids. To try a branch
without the Release app, run the Debug bundle's `Contents/Helpers/buildslot install`, and its
`uninstall` afterwards.

Voice also needs three checks by eye, none of which a command can make. Type in TextEdit, press
the shortcut, and keep typing: the text must keep landing in TextEdit. The orange microphone
dot must show only while the card says it is listening. A screenshot taken while the card is
up must not contain it.

To point a session in this repo at the endpoint rather than starting a supervisor, put the
JSON snippet from Settings ▸ MCP Server in `.mcp.json` at the root. It carries the bearer
token, which is why `.gitignore` lists it beside the secrets. Claude Code shows a project
`.mcp.json` server as pending until it is approved, and connects to it only after that.

The `date -d` above is GNU; on a stock macOS `date` it is `-v-12H`.

Two traps when doing this. `claude agents --json` reports whatever `CLAUDE_CONFIG_DIR` its
shell has, so it will disagree with the app for a good reason. And `kill(pid, 0)` proves a
pid exists, not that it is Claude — `ps -p <pid> -o comm=` is the honest check.

To exercise the degraded paths without touching real data, point the app at a fixture:

```bash
CLAUDE_CONFIG_DIR=/tmp/fake open apps/apple/.build/Build/Products/Debug/Armada.app
```

A truncated registry file is skipped, a `.claude.json` with no `cachedUsageUtilization`
shows no usage bars and "No usage data yet" on the overview, and neither crashes.

## Known gaps

- **The tests cover what fails silently, not the UI.** `make test` runs four suites:
  `scripts/` under node:test (the CHANGELOG parse the appcast, the release body and the What's
  New pane share; the licence key format; and the Sparkle signature check `make appcast` runs),
  the licence Worker under vitest inside the Workers runtime against a local D1, the app's
  pure files under `make unit` (the transcript parsers, forecasts, sort order and licence
  refusals, compiled beside a check driver with `swiftc`), and the local packages under
  `swift test`: ArmadaMCP against a fake fleet, ArmadaSupervisor, and BuildSlot, whose binary
  tests take real locks in a temporary folder. The app target has no test bundle.
  `make license-check`, which runs a minted key through the real `License.swift`, needs the
  signing key, so it is not part of `make test` and runs in CI only where that secret exists.
- **Armada works while nothing on screen changes.** Measured on 1.26.0, 2027-01-01: 5% of a core
  on average over 3.7 days, 10 to 19% with agents working. `GrokWatcher`, `CodexWatcher` and
  `AntigravityWatcher` scan everything again every 5 s and on file events, Grok's with two
  stats for each session directory however old: its 12-hour cutoff is applied after them. The
  process had also peaked at a 12.4 GB footprint (`vmmap -summary`), cause unknown.
- **Folder discovery is not watched**: a config folder created while Armada is running does
  not appear until relaunch.
- **The prefix breakdown describes a comparable session, not the watched one.** The panel's
  totals are exact and per-session; the split of the fixed prefix into system prompt, tools,
  memory files and skills comes from `ContextProbe`, which spawns its own `claude` and asks
  `get_context_usage`. That answer is about the process it spawned — same project, same
  config, **fresh conversation** — so the prefix rows are "what a session started here now
  would load" and the `Messages` part of them is always zero.

  This corrects what this list said until 2026-09-12: that the route was "answerable only by
  whoever owns the session's pipes". A spawned process does answer it; the catch is subtler,
  and it is the reason the per-session figures still come from transcripts.
  [claude-code-sessions.md](claude-code-sessions.md#correction-2026-09-12-a-spawned-probe-answers-it-about-itself)
  has the measurement.

### Where the Codex spike is thin

Everything here is known, none of it is hidden by the UI, and all of it is a judgement call
someone may want to make differently.

- **A locked session with no rollout file is invisible.** Found on 2026-09-11, after the
  pane was built: a lock can exist for a session that has been opened and never prompted,
  and `CodexWatcher.scan` discovers sessions by walking `sessions/` — so that session
  appears nowhere, even though it is the most live thing on the machine. The Claude side
  handles the same case (`Session.untitledReason` says "Never prompted") because its
  registry, not its transcripts, is what it enumerates. The fix is to seed the scan from
  `CodexLocks.liveSessionIDs` as well as from the day directories, and to let a
  `CodexSession` exist with no `CodexSessionMeta` — perhaps 15 lines in `scan` and `apply`,
  plus a row that says "Not started yet". Not done here: the file was being edited
  concurrently, and this is worth doing deliberately rather than racing it.
- **No "Focus in …" button on a Codex row.** The Claude one walks the session's pid up the
  process tree to the app that owns it; a Codex session has no pid anywhere on disk. The
  process holding its lock does know, but reading that means enumerating another process's
  file descriptors, which is a great deal of machinery for one button.
- **The growth projection is suppressed on an ended Codex session.** It would otherwise
  extrapolate a rate measured over 13 seconds yesterday into "~full in 18 minutes" for a
  session with no future. The Claude pane needs no such guard because its list is live by
  construction. Worth knowing that the same line on an *idle but live* session of either
  vendor is still projecting from history — it is right about the rate and assumes work
  resumes now.
- **The 12-hour recency window is a guess**, and it decides what the pane is. A Codex
  session that ended is still listed; one that ended 13 hours ago is not. There is nothing
  behind the number but "a working morning".
- ~~**"Waiting for input" may be unreachable.**~~ Settled, and then seen: the lock is held
  for the whole session, and the state showed up in the app on 2026-09-12 for an idle VS
  Code thread 24 hours old. `CodexSessionState.isBestEffort` is now `false` throughout —
  every Codex state is read rather than inferred, which is the substantive difference from
  the Claude side's `SessionState`.
- **Codex homes are not discovered by convention.** `~/.codex` plus `CODEX_HOME`, and
  nothing else: unlike Claude Code, Codex documents no `~/.codex-<name>` pattern, so
  scanning for one would be inventing a convention rather than following one. Someone with
  two Codex accounts in custom homes sees only the one this process was told about.
- ~~**No forecast on Codex meters.**~~ Withdrawn 2026-09-12. The blanket refusal was the
  right worry acted on in the wrong place: `UsageForecast` already declines a reading older
  than 10% of its window — 30 minutes for the session window, 16.8 hours for the weekly —
  and measures the rate to `asOf` rather than to `now`, so a reading that passes that guard
  is sound whatever produced it. Both Codex surfaces now offer the forecast and let the
  shared rule decide, which is also what stopped the Usage pane and the Codex header
  disagreeing about the same number.
- **The scan re-lists day directories on every event.** Bounded (≤8 directories, only files
  inside the window, only re-reading a file whose size changed, plus one tail read of the
  newest rollout) and never measured under a Codex session that is actually running.
- **Nothing reads Codex logs for a rate-limit refusal.** The Claude side corrects a stale
  cache with a `QuotaHit` mined from a transcript; the Codex equivalent has not been looked
  for, so a Codex window that a refusal has already closed keeps showing its last cheerful
  percentage until the next turn writes one.
- **`~/.codex/state_5.sqlite` is left alone.** It would give exact titles, archived state
  and git branches, at the cost of depending on a versioned private schema. That trade is
  worth revisiting only if the plain files stop being enough.

### Where the supervisor is thin

Shipped 2026-09-14. The package suite covers the tool table against a fake fleet, and the
listener was driven over a real socket with that table; the rest is known and unmeasured.

- **Never run end to end from the button.** Not yet observed: a session started by Start
  Supervisor Session connecting, `--allowedTools mcp__armada` sparing it the permission
  prompts, and `--name` reaching the registry so the row reads "Armada supervisor" before an
  `ai-title` lands. The argument order was checked by having zsh split the generated line.
- **Regenerating the token cuts off every client silently.** A running supervisor and any
  `.mcp.json` holding the old token get a 401 on their next call. Nothing tells them why.
- **Debug and installed builds keep separate tokens and share a default port.** Whichever
  is switched on second shows the bind failure in the pane and serves nothing.
- **Codex transcripts are condensed thinly.** `armada_read_transcript` keeps messages,
  function calls and their outputs, and turn completions. Reasoning and the `event_msg`
  copies are dropped, and the injected-context filter is a prefix match on the tags seen on
  this Mac.
- **Codex never needs attention.** `armada_needs_attention` leaves it out for the reason the
  halo does: `awaitingInput` means open, not blocked. A supervisor asked about Codex has to
  read `armada_get_fleet` and judge.
- **A Claude context percentage can rest on a guess.** The limit comes from
  `ContextWindow.resolve`, and `limitNote` carries its explanation. An agent that drops the
  note reports an assumed 200k as fact.
- **Messaging is measured in the terminal only.** The hook fires for VS Code sessions (the
  2026-09-10 stream-json run), but whether the panel shows the turn a message starts is not
  confirmed. A session reaches a message only while its hook runs: from the end of its first turn
  after delivery was turned on, for up to 24 hours idle. Debug and installed builds each install
  their own hook, so with both switched on a session runs two.
- **Closing a VS Code session is unmeasured.** `armada_close_session` was driven end to end
  on 2026-09-16 against Claude Code 2.1.273 sessions in a pty: busy refused without `force`,
  closed with it in 0.66s with its running command gone, idle closed in 0.7s, a second close
  inside five seconds refused. What the Claude Code panel in VS Code does when its CLI is ended
  underneath it was not tried. Close Session in the app reaches such a session too, by the same
  signal.
- **A fresh `sessionId` is unverified through the app.** The flag was measured (see
  claude-code-sessions.md), and resume was driven end to end, but no fresh Terminal launch was:
  the debug build had "start in VS Code" on, which by design returns no id.
- **`armada_wait` polls.** It takes a fleet snapshot every second for up to 240s, one main-actor
  hop each, rather than being woken by the watchers. A supervisor looping on it costs one hop a
  second for as long as it watches.
- **The supervisor is Claude-only.** Codex takes an MCP server through `-c mcp_servers`, so a
  Codex supervisor is a launch-script change, not a server change.

### Where closing and resuming from the app are thin

Built 2026-09-21: Close Session (`SessionClosing`) and a project's Recently ended
(`RecentSessionsSection`). Checked by the Debug build, `make unit` and the package suite only.

- **Neither was driven in the running app.** Not yet observed: the question before a busy
  session closes, a close from the popover opening the main window to ask it, "Closing…" on
  the button, a refusal reaching an alert in a pane other than the account's, a row appearing
  under Recently ended, and Resume opening a terminal on the right account. The signal itself
  is the one measured on 2026-09-16, reached by a new caller.
- **Recently ended is as fresh as the usage index, not as the watchers.** A session that has
  just ended is listed after the indexer's next pass: a minute after a watcher reports a write,
  otherwise every five minutes while anything is working and every thirty when not
  (`UsageIndex`). Resume refuses for 30 seconds after the last write in any case.
- **What has no ledger row is never listed.** `UsageIndexer` writes a `sessions` row only for a
  file that counted at least one message, so a session that was never prompted is absent, and
  so is a pure mirror: a transcript whose every message id was already claimed by another file,
  which is what Continue on another account stages. Dedupe is global and first-seen wins, so
  which of two files is "the mirror" depends on which the indexer read first. **Unverified:**
  whether a first pass can read the staged copy before the original, which would list the
  conversation under the target account with the original's later turns as a second row.
  `RecentSessions.pick` collapses rows by id for that reason.

### Where the archive is thin

Built 2026-09-25 (`TranscriptArchive`, `TranscriptArchiver`, `ArchivePane`). Checked by the
Debug build and `make unit`, and by a driver over this Mac's real files: 332 Claude transcripts,
sidecars and memory files from the last 7 days (624 MB) copied into the scratchpad in 0.7 s, a
second pass finding nothing to do, and every copy then byte-identical to its source, ending on a
newline and carrying its date. (BSD `cmp -n` reports EOF on the shorter file even inside the
limit, so it flags a live transcript that grew as different; check a prefix another way.)

- **Never run against a NAS.** SMB and NFS were not tried: whether `rename(2)` over a share
  replaces in one step, whether a share keeps the modification date to the second the quick
  check needs (a share that rounds it makes every pass re-read the head and tail of every
  transcript, which is slower but still correct), and how long the first pass takes over Wi-Fi.
- **The volume check assumes the share is mounted at the same path.** A folder picked on
  `/Volumes/nas` counts as available only while it exists and its volume is the one it was
  picked on, so an empty mount point on the startup disk is refused. A share that comes back as
  `/Volumes/nas-1` is reported unavailable until the folder is picked again.
- **Only skill uses are read back from the archive.** The usage index reads its Claude Code
  copies for skill uses, in a pass of its own after the live one. Resuming a session whose
  transcript Claude Code has deleted, or counting its tokens, would need Recently ended and the
  usage index to look in the archive for those too; neither does.
- **Retention measures each file on its own.** A session that ran across the cut-off can lose a
  tool result or subagent transcript before its own transcript goes.
- **Uncompressed.** A plain `.jsonl` can be read and grepped on the NAS and appended to in
  place; gzip would shrink it about tenfold and is not built.
- **The in-memory "already in sync" cache outlives a folder emptied by hand.** Delete the
  archive's contents while Armada runs and it copies them again only after a relaunch or a
  change of folder or retention.

### Where voice is thin

Built 2026-09-15. The package suite pins the stream-json shapes, the argument lockdown, the
chunker, the silence rule and every shortcut transition, and the app builds and passes `make
audit`. Nothing below has been run end to end.

- **Never run with a live microphone or a tool call.** The spike measured stream-json, resume,
  interrupt and dictation from a recorded file, but Armada's endpoint could not read its token
  that day. No voice turn has called an Armada tool, and the `tool_use`, API-error and retry
  fixtures are built from the CLI's schema rather than captured.
- **Press mode ends a question on level alone**: -42 dBFS and 1.5 s of quiet, untuned. A loud
  room holds it open until the 45 s cap, and a quiet voice may be cut off.
- **The microphone prompt is untested in the app bundle**, and so is whether an app, unlike the
  command-line spike, is also asked for speech recognition.
- **Unless Answer in fixes a language, replies are spoken in the system language's voice**,
  whatever language the reply is in. Kokoro reads English only, so a French answer read by Kokoro
  sounds wrong.
- **Kokoro has never read a live answer.** Its download, first load and playback are untested in
  the app, it offers one voice (`af_heart`), and what it adds to Armada's memory is unmeasured.
- **Parakeet was measured on four recorded French questions**, against Apple's dictation, not on
  English or on sentences mixing both. The Download button has never run, and a 480 MB download
  interrupted halfway is untested.
- **A live pass transcribes everything heard so far**, so its cost grows with the question:
  0.125 s at 16 s, and the silence rule ends a question at 45 s.
- **`ArmadaSpeech` carries a name lookup it never uses.** `_getaddrinfo` comes from
  `libtext_processing_rs`, the Rust text normaliser FluidAudio links, not from FluidAudio's own
  code, and the audit allows it by name.
- **Only Claude answers.** A Mac with Codex accounts and no Claude account has no voice.
- **A conversation lasts until Start a New Conversation, an account switch or a relaunch.** Its
  session id is held in memory, so the context grows with every question until one of those, and
  a relaunch never resumes a history the Voice pane no longer shows.
- **Talking over a reply has been measured on levels, never tried with a voice.** On
  2026-10-12, with a MacBook Pro's own microphone and speakers at 25% volume, an 8 s reply raised
  the microphone above the room by about 21 dB without voice processing. With it on, the reply
  still rose 27 dB through `AVSpeechSynthesizer.speak`, 18 dB through a second engine, and 5.5 dB
  through the microphone's own engine, with the ring after it gone. That is why `VoiceAudio` is
  one engine; one run per path, so indicative only. Nobody has talked over a reply in the app:
  `VoiceOnset`'s -40 dBFS, 0.25 s hold and 0.6 s warm-up are guesses, voice processing's gain
  control may push a voice past or under them, and how long the canceller takes to settle at a
  reply's start is unmeasured. Parakeet has never transcribed processed audio, whose noise
  suppression may cost words. A sentence `Speaker` could not render goes to
  `AVSpeechSynthesizer.speak`, is not cancelled, and can be heard as a voice. When voice
  processing cannot start, the answer's microphone opens 300 ms after the reply ends, as before
  (`VoiceController.answerSettle`, untuned). `VoiceTurn.listensForAnswer` is what turns an empty
  transcript into a quiet close.
- **Esc is a second hot key, held only while `VoiceTurn.isStoppable`.** `RegisterEventHotKey` on
  the bare Escape key returned noErr on macOS 27 (checked 2026-09-17 with a standalone script),
  but the app has not had Esc delivered end to end, nor has an Esc pressed in a Claude Code
  terminal during a reply been tried. While held, it never reaches the frontmost app. If another
  app holds Esc the registration fails quietly and the card shows no hint.
- **Effort was not measured.** `--effort` changes restart `claude` on the same conversation with
  `--resume`; that a resumed session takes the new level, and how much sooner Low answers, are
  unmeasured. Latency on the default was 2 to 4 s to the first text, 7 s once, on Opus 5.
- **Debug and installed builds share the default shortcut.** Whichever registers second shows
  that another app already uses it.

### Where build slots are thin

Built 2026-11-24 (`BuildSlot`, `BuildSlots`, `BuildSlotMonitor`). The package suite covers which
invocations queue, the policy, the messages and the installer, and drives the real binary
against locks in a temporary folder: a second build waiting and saying why, `kill -9` freeing a
slot at once, ^C reaching the child once, pass-throughs never waiting, the shim falling back
when the helper is gone. The Release bundle is built, signed and passes `make audit`.

The limits the design accepted, as the spec states them:

- `xcrun swift …`, a direct `swift-build`/`swift-test`, Xcode's own builds and the Xcode MCP's
  `BuildProject` bypass PATH and do not queue. The fleet's Makefiles call bare `swift test` and
  `xcodebuild`, so they do.
- `kill -9` on a shim frees its slot and leaves its build running unqueued.
- `swift run` does not queue.
- Waiters are served oldest first, by each shim comparing the waiting files, with no arbiter. A
  shim from Armada 1.25 or earlier still takes any free slot it sees, until it has exited.
- A process that does not inherit the login shell's PATH (a GUI app launching `swift`) does not
  queue.
- A shim that cannot write the lock directory (a stricter sandbox) runs unqueued, and says so.
- A test in an `xcodebuild test` host that starts a build with an environment of its own, without
  `XCTestConfigurationFilePath`, queues behind the build it is part of, up to the cap.
- A build started from an `xcodebuild test` host passes beside any holder at or above its folder,
  not only the one that started the host.
- A slot does not cap a build's jobs: each may use every core.
- ^C or SIGQUIT sent with `kill` to the shim's pid alone, while its build runs, is ignored; send it
  to the process group, or send SIGTERM.
- `xcrun xcodebuild …` bypasses PATH as `xcrun swift` does, and does not queue.
- The `sh` shim loses `DYLD_*` variables, which SIP strips for `/bin/sh`. That matters only for
  a non-Apple swift toolchain that needs them.
- `xcodebuild -license` (no action, so read as the default build) takes a slot while it waits
  for input.

And what the build left:

- **Run end to end on 2026-11-24, all but one check.** Checks 1, 2, 4, 5, 6 and 7 of the spec's
  end-to-end list passed, with the shims in a temporary bin folder put first on `PATH` for those
  commands, not in `~/.local/bin` (installing there would have queued every live agent's builds
  mid-session), and check 6 run under `codex sandbox -P :workspace` rather than inside a live
  Codex session. Check 3, the session rows, their session matching and the
  `armada_get_build_slots` answer, is unobserved: run it once on the installed Release build
  after merge.
- **Some tests leave temporary folders in `$TMPDIR`** (`buildslot-tests-*`, `buildslot-shims-*`
  and others), a set per run, never removed. The binary tests remove theirs.
- **The shipped helper and the package's test build are compiled differently.** The Xcode
  `buildslot` target sets `SWIFT_APPROACHABLE_CONCURRENCY = YES` in its own build settings, as
  the app does; the package's executable does not set it. The tool has no async code today, so nothing differs
  in behaviour, but the binary the tests run is not byte for byte the one that ships.
- **A Codex build is named only when one Codex session fits.** Codex records no pid, so a build
  under a `codex` process is matched by cwd, deepest first; two Codex sessions at that depth show
  as "a Codex session".
- **macOS's daily `/tmp` sweep removes files untouched for three days.** A slot file is
  re-created on demand, so that only costs a stale record.

## Codex automations written from outside the app

Measured 2026-09-28 on ChatGPT.app 26.917.51856 (Codex `codex-cli 0.155.0-alpha.16`), with the
app running and never restarted or opened:

- **A paused file is not taken in.** An `automation.toml` written by hand into
  `~/.codex/automations/armada-probe/` with `status = "PAUSED"` got no `codex-dev.db` row in
  three minutes. None is needed: the scheduler (`zB`) lists automations from the files and keeps
  only those whose `status` is `ACTIVE`, so a paused file never fires whatever its row says.
- **An active file is taken in within seconds.** Changing `status` to `ACTIVE` gave it a row
  3 s later with a `next_run_at` of 07:00:20 the next day, so `BYHOUR` is read in the Mac's
  local time zone (CEST here). The 20 s is Codex's own offset.
- **Pausing the file does not update the row.** It stayed `ACTIVE` with its `next_run_at`; the
  file's `PAUSED` is what stops it. Armada therefore reports `nextRunAt` as null for a paused
  file, whatever the row holds.
- **Resuming may run once at once.** `AB` keeps a row's `next_run_at` when the row's status
  already matches the file's. A task Armada paused, whose row still says `ACTIVE` with a time
  that has since passed, is due the moment it is made active again, and runs once. A task the
  Codex app paused has a null `next_run_at` and gets a fresh one. Armada writes neither Codex
  database, so it cannot clear the stale time; the save answer and its notification say it may
  run at once instead, and say the same of a new rule on an active task, whose stored time came
  from the old rule (inferred from `AB`, not measured).
- **Removing the folder removes the task.** The row stays, still `ACTIVE`, and cannot fire:
  with no file, `zB` never sees it. Armada treats its id as taken.
