# Changelog

Notable changes to this repository. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and every published artifact follows
[semantic versioning](https://semver.org/spec/v2.0.0.html).

Releases are tagged `app-v<version>` the way the sibling repos are,
with `app-v1.27.0` being the newest. Both the GitHub release notes and the Sparkle update dialog are
rendered from this file, which is the curated summary. `### Internal` sections are left out of both.

## [1.27.0] - 2027-01-02

**Approve a repository once, build it on another Mac.** When your build slots are full, Armada can now send tests from any worktree of a repository you approved, and large repositories go without the folders a build never names.

### Changed

- **Approve a repository once to send its builds to another Mac.** Adding a repository in Build
  Slots now covers its Xcode project and every Swift package inside it, in all its worktrees,
  including ones created later. A package added alone is covered in every worktree too.
- **Repositories above 64 MiB can build on the other Mac.** Armada leaves out the folders that
  nothing in the build names, such as screenshots or a website, and prints which ones.
- **Recording usage writes far less to disk.** Each new reading is added on its own, where the
  whole history file used to be written again every time.

## [1.26.0] - 2026-12-28

**Builds take turns, in plain view.** With Build Slots on, the build that has waited longest now goes next, and a new Builds pane shows what is running, what is waiting, and the session behind each one.

### Added

- **Builds, in the main window.** With Build Slots on, the sidebar lists Builds under Overview,
  with a count of the builds waiting. The pane shows what is running and what is waiting, and a
  click on a build opens the session that started it.

### Changed

- **The build queue is no longer in Settings.** The menu bar's build slots row opens Builds, and
  Settings › Build Slots keeps the switch, the limits and the other Mac.
- **Waiting builds take their turn.** A free build slot goes to the build that has waited longest;
  before, whichever looked first got it, and one could wait past 20 minutes while newer ones went
  ahead. The line a waiting build prints says how many are ahead of it.

## [1.25.0] - 2026-12-26

**Grok 2's weekly allowance, and steadier figures.** Armada reads plan usage from Grok Build 2 again, agents can ask for Antigravity's limits, and a run of fixes makes context, tokens and forecasts match what your sessions did.

### Added

- **Antigravity's plan and limits in the MCP tools.** `armada_get_usage` now answers for
  Antigravity CLI as the app does: the Gemini models' 5-hour and 7-day windows, with the partner
  models' own pool beside them. `armada_get_fleet` gives its plan.
- **The project and skill tools say when a transcript could not be read,** and how many, so an
  agent knows the totals leave them out.
- **Antigravity sessions show the build slot they hold or wait for,** and Grok Build sessions in
  the menu bar panel have Fork Session, as the other agents' already did.

### Fixed

- **Grok Build's weekly allowance is back with grok 2,** which answers a different request from
  grok 1. Armada asks the new way first and still works with the older version.
- **An error or an interruption no longer empties a Claude Code session's context.** The meter
  dropped to zero, reported a compaction that never happened and silenced the prompt cache alert
  until the next turn.
- **A Codex session left open for more than a week stays in the list,** and a session's token
  total is its newest one, not an older one.
- **A forecast no longer says a limit was reached in the past,** as in "at this rate, 100% 2 hours
  ago".
- **Two builds started side by side in one worktree take two build slots.** `make app & make test`
  used to run both on one. Builds started by another build still share its slot.
- **Tests go to your other Mac only when they use Apple's own toolchain,** and a project holding a
  link that points at itself queues locally instead of failing.
- **Focus next and previous session reach Grok Build and Antigravity sessions too,** and skip
  Codex subagents.
- **Cutting a two-button mouse shortcut short no longer sends a stray button release** to the
  application under the pointer.
- **Several messages waiting for one session arrive in the order they were sent.**
- **A Console session in regular use keeps its Console mark** past 30 days, so resuming it does not
  go back to the plan.
- **Show all opens a cut tool call in full** in the transcript, and a compaction whose size was not
  recorded no longer reads as 0 tokens.
- **A transcript folder that could not be opened is no longer taken for deleted** in the usage
  history.
- **Dismissing a spoken question while the microphone is still opening closes the microphone.**
- **Opening a session just after launch scrolls to it** in the Claude Code and Codex lists, and
  Adjust… under the usage chart opens the Usage settings.
- **In a room, a round keeps its own number when another begins,** and a seat whose opening message
  could not be read is tried again. With Drive other agents off, the room tools no longer tell
  agents to use a tool they cannot see.
- **The MCP server answers a client's ping,** and clients on the newest MCP revision can connect.
- **The licence and MCP Server panes say what Armada writes and reaches.** Codex threads and
  headless Grok Build sessions can be sent messages, which the MCP Server pane denied.

### Internal

- Built with Xcode 27 and the macOS 27 SDK. macOS 26 is still the oldest version supported.
- swift-mcp-kit 1.23.0, and the MCP tools' source split into one file per tool.

## [1.24.0] - 2026-12-19

**Keep the Mac and its display awake on your terms.** Each can now stay up never, while an agent is working, or always, and updates come through Sparkle 2.11 with its security fixes.

### Added

- **Keep awake is two settings.** General › Keep the Mac awake and Keep the display on each
  choose Never, While an agent is working, or Always, as `caffeinate -i` and `caffeinate -d`
  do. Keeping the display on keeps the Mac awake too, and closing the lid still sleeps it.
  Your earlier choice carries over on first launch.

### Changed

- **Sparkle 2.11 for updates.** It fixes a sandbox escape and how links clicked in HTML release
  notes are opened. Armada now refuses an update that arrives as an installer
  package rather than its signed zip, and `make audit` checks that it does.

## [1.23.0] - 2026-12-17

**Tests can overflow to another Mac.** When every local slot is busy, Armada can send an eligible `swift test` or `xcodebuild test` to a trusted Mac over SSH, from folders you approve, instead of making it wait.

### Added

- **Settings › Build Slots › Another Mac.** Enter an SSH alias and press Connect: Armada installs
  a private worker on that account, with no app, daemon or shims to set up there. Approve Swift
  package folders or Xcode projects one by one, then turn on Send tests when every slot is
  taken. A free local slot always wins; only a full queue makes the offer, and anything the
  worker cannot take runs locally as before. `ARMADA_BUILD_MODE=verify` sends an
  `xcodebuild build` compile check too, and `ARMADA_BUILD_MODE=local` keeps a command on this
  Mac.
- **What a remote build sends is written down.** The worker receives the approved folder's
  tracked and non-ignored files, uncommitted edits included, and keeps sources and caches until
  you remove them. The privacy page, `SECURITY.md` and the README list it as Armada's third
  opt-in network feature, and `make audit` checks the bundled worker against its source.

## [1.22.0] - 2026-12-15

**Steadier usage meters and transcripts.** A fresh Grok Build period reads 0 % instead of vanishing, Codex shows only the windows it reports, and the transcript scrolls and folds as you'd expect. Help can check for updates.

### Added

- **Help › Check for Updates….** The Help menu checks for a new Armada at once, as Settings ›
  Updates › Check Now does.

### Fixed

- **A Grok Build account just after its reset shows 0 %, not nothing.** Grok leaves the
  percentage out of a fresh period's billing answer, and Armada read that as no reading at all.
- **Codex's popover summary no longer shows an empty 5h or 7d meter** for a window the account
  does not report.
- **The transcript follows a session only when something you can see is added.** Expanding an
  entry, or turning thinking or tools on or off, no longer pulls the view to the bottom, and a
  new entry the filters hide no longer scrolls it either.
- **Show all appears on every folded tool call, tool result and thinking block** that has more
  than it shows, not only on the ones cut at the size cap. A long result in a narrow window can
  now be opened out.
- **A transcript that could not be read clears its error once it can be,** even when the file's
  size and date did not change (its permissions put back, say).
- **Recording a voice shortcut takes keys only from the Settings window it was started in,** and
  stops when that window loses focus, so ⌘F typed into History is no longer eaten by a recorder
  left armed.
- **Detecting a mouse button stops with its row.** Turning mouse bindings off, or removing the
  row being detected, cancels the capture, and a button detected while rows moved lands on the
  binding it was for.
- **Deliver messages to sessions can be turned off** after the MCP server or Allow writes was
  turned off first, so its hook can always be taken out of Claude Code's settings.
- **A project group's header shows the project's full path** on hover and to VoiceOver.
- **The projects list and usage history keep up with large fleets.** Matching live sessions to
  projects is about 80 times faster with a hundred projects, and saving usage history no longer
  runs on the main thread.

### Internal

- **AgentKit 0.1.0**, vendored from `mgcrea/swift-agent-kit`, now reads Claude, Codex, Grok
  Build and Antigravity plan windows.
- A cancelled lookup of which window hosts a session no longer overwrites a newer one.

## [1.21.0] - 2026-11-30

**Continue on Console, and independent reviews.** Fork a Claude Code session onto your Console account when the plan runs out, and have several agents review the same work without seeing each other's reviews until all are in.

### Added

- **Continue a Claude Code session on your Console account when the plan runs out.** When Claude
  Code has a Console sign-in saved (`claude auth login --console`), a session's right-click and
  details offer Continue on Console: Armada forks the conversation into a terminal with
  `ANTHROPIC_PROFILE` set, so the copy is billed by API usage, and the original keeps running.
  Back to Subscription forks it back. New Session's menu starts a session on Console too. Armada
  reads only the profile names and never writes a sign-in, and sessions it started on Console are
  marked in the list.

- **Drive other agents, as its own switch.** Settings ▸ MCP Server can leave the tools that
  start, resume, close, message and bring forward a session off the MCP server, even with
  Allow writes on. Turn it off when Drakar, or another app, already drives your sessions, so
  an agent has one way to do it. Codex schedules and investigation rooms stay with Allow
  writes. The switch defaults on, so a server that already allows writes keeps those tools
  until you turn it off. Voice can start a session or bring one forward only while both
  switches are on.

- **Independent reviews in investigation rooms.** An agent can open a room with
  `mode: independent`: Armada names the seats reviewer-a onwards, in a random order, and each
  seat submits one review of up to 12,000 characters. No review is shown until every reviewer has
  submitted, so the first one in cannot anchor the rest. Armada then shows them all at once and
  posts a notification. Closing the room early shows the reviews already in. After the open, room
  answers leave out which vendor and session sits in each seat. Armada's other tools can still
  show a reviewer's session, which is why it is called independent, not blind.

### Fixed

- **Configuring Codex or Grok Build no longer drops a setting you added to Armada's entry.** When
  Armada updated its block in `config.toml` (after a new token, or a new port) and the block held
  something it cannot write back as it was, such as a decimal timeout beside a readable setting
  under the same name, that value went without a word. The update is now refused by line instead.
- **A client config holding Armada's token is never readable by another user during a write.**
  The new file used to be staged at the default mode, and a swap hands the new file the old one's
  mode, so a 0644 config held the new token at 0644 until a chmod after the swap. It is now staged
  0600, and an existing config is made 0600 before the swap.

### Internal

- **swift-mcp-kit 1.11.0**, from 1.10.0, for both fixes above.

## [1.20.0] - 2026-11-28

**Clearer Claude Code usage status.** Armada explains why a Claude Code account has no plan limits to show and offers a sign-in shortcut when signing in can restore them.

### Changed

- **An account that can't report plan limits now says why.** A Claude Code account signed in with
  a long-lived token (`claude setup-token`) gets no plan limits from Claude Code, and Armada used to
  show "No usage data yet" forever. The Usage pane now says the account is signed in with a token,
  billed by API usage, or signed out, with a Sign In… button that opens `claude auth login` in your
  terminal for that account. The sidebar and the menu bar show a short note where the meters would
  be, and an old cached reading is no longer shown for it. `armada_get_usage` reports the reason as
  `usageUnavailable`.

## [1.19.0] - 2026-11-28

**Grok Build setup and faster agent room launches.** Connect Grok Build from Armada’s MCP Server settings and launch a whole investigation room in background terminal windows.

### Added

- **One-click MCP setup for Grok Build.** Settings ▸ MCP Server and the MCP toolbar popover list
  Grok Build, and Configure adds Armada to `~/.grok/config.toml`. Grok Build could already reach
  Armada through Claude Code's `~/.claude.json`; its own entry takes precedence, so it keeps
  working whichever Claude account is configured.

### Changed

- **Settings ▸ Supervisor is now Settings ▸ MCP Server.** Any agent on your Mac can reach the
  server, so the pane is named for it: Server, Access (Allow writes and message delivery),
  Clients, then Supervisor, which starts a Claude Code session attached to the server.
- **New Session offers the supervisor only while the MCP server runs.** With the server off,
  Claude Code's New Session is a plain button, like Codex's and Grok Build's, instead of a menu
  holding a greyed-out item.

- **Agents start sessions in your terminal.** A session an agent starts through
  `armada_start_session` opens in your terminal even when you start your own Claude Code sessions
  in VS Code. A VS Code launch from an agent never reached the project's window unless Armada was
  the app in front, and in the terminal the agent gets the session's id. The window opens behind
  the app you are in, so what you are typing cannot land in its command line and stop the session
  starting. The "Send an agent's opening message" setting is gone with it.
- **Agents can start a whole room at once.** Instead of one session every ten seconds, agents may
  start up to eight a minute, enough for every seat of a room.

### Internal

- swift-mcp-kit 1.10.0. The client rows and their wiring are now the kit's (`MCPKitUI`), and
  Armada's own copies, `AntigravityWiring` included, are gone.

## [1.18.0] - 2026-11-28

**Investigation rooms for agents.** Armada lets agents from different providers share notes on
one investigation and tells you when every participant has finished.

### Added

- **Investigation rooms.** The MCP server can open a shared log for one investigation, with one
  seat per provider. Seats post notes and read the others back; a post is not delivered to
  anyone. A round sends each unfinished seat one fixed sentence telling it to read the room and
  answer, and Armada notifies you once every seat has posted done.

### Fixed

- **Codex quota refusals.** When Codex turns down a request because a plan limit was reached,
  Armada marks the active limit as spent even if the last usage reading still shows room.
- **Antigravity quota resets.** Expired model pools no longer count toward the headline usage
  figure, and Armada refreshes quotas when a turn ends after a reset.
- **Usage countdowns.** Reset countdowns show days and hours left without rounding up to weeks.

## [1.17.0] - 2026-11-27

**Antigravity quotas and one-click MCP setup.** Armada now reads your Antigravity CLI plan limits
and wires Armada's MCP server into agy with one click.

### Added

- **Antigravity CLI plan limits.** Armada now asks your own `agy` for live 5-hour and weekly
  quotas across Gemini and Partner models, along with your plan tier, using a session-only
  `statusLine` probe in an isolated temporary folder without touching your settings or credentials.
  The limits show in Usage, in the sidebar, above Antigravity sessions, in the menu bar when
  starred, and over MCP.
- **One-click MCP setup for Antigravity CLI.** Settings ▸ Supervisor and the MCP toolbar popover
  now list Antigravity CLI alongside Claude Code, ChatGPT & Codex, Cursor and VS Code. Configure
  writes Armada into `~/.gemini/config/mcp_config.json` with a backup beside it, updates it when
  the port or token changes, and removes only Armada's entry.

### Internal

- CI now builds and notarizes the release in parallel with the verification gates, and runs the
  Swift unit and package suites beside the app build.

## [1.16.0] - 2026-11-27

**The Antigravity CLI joins the fleet.** Conversations you run with Google's Antigravity CLI
now show beside your Claude Code, Codex and Grok Build sessions, and you can start or resume one
from Projects.

### Added

- **Antigravity CLI sessions.** Conversations you run with Google's Antigravity CLI (`agy`) now
  show in the sidebar and the menu bar beside your Claude Code, Codex and Grok Build sessions,
  each one working, waiting for input or ended, with its folder, model and tokens. A project can
  start a new `agy` session or resume an earlier one from Projects, and agents see these sessions
  through the MCP tools: in the fleet, in their transcripts, and when one is started, resumed,
  focused or closed. Armada reads no Antigravity limits yet, so there is no usage card for it.

### Fixed

- **The MCP light pulses once per request.** The light on the MCP toolbar button and in the menu
  bar panel used to pulse for a full minute after each request. With agents calling every minute
  or two it never stopped, and the animation kept the window redrawing in the background. It now
  pulses once each time a request is served.

### Internal

- The short commands Armada runs and waits on (`claude` and `grok` control requests, `codex queue`,
  VS Code's `code`, the login shell) move to a new `ArmadaProcess` package built on
  swift-subprocess 1.0.2. Each child leads its own process group and has a deadline, and none
  blocks a thread while it runs. swift-mcp-kit moves from 1.4.0 to 1.8.1.

## [1.15.0] - 2026-11-25

**Your builds, in the menu bar.** With Build Slots on, a dot beside Armada's icon stands
for each build running and a ring for each one waiting, so a glance says whether your agents'
builds are moving or stuck in line.

### Added

- **Builds in the menu bar.** While Build Slots is on and anything is queued, the menu bar icon
  is followed by a filled dot for each build holding a slot and a ring for each one waiting,
  running builds first. Past five marks a `+` takes over, and the exact count is in the panel.
  With the queue empty the icon looks as it always did. VoiceOver reads the counts. Settings ▸
  Build Slots ▸ Queue has a "Show builds in the menu bar" switch, on by default.

## [1.14.0] - 2026-11-24

**Your agents' builds now take turns.** Turn on Build Slots and `swift build`,
`swift test` and `xcodebuild` from every agent and terminal wait for a free slot, two at a time by
default, so a dozen sessions no longer compile at once.

### Added

- **Build Slots.** Settings ▸ Build Slots ▸ Queue builds puts `swift` and `xcodebuild` shims in
  `~/.local/bin`. From then on, every `swift build`, `swift test` and `xcodebuild` build or test
  started in a terminal or by an agent, in any repo, waits for one of a set number of slots, two
  by default. A waiting build says so on its error output and names what it waits behind, so an
  agent can tell queued from hung. The queue rests on the system's file locks: it keeps working
  with Armada quit, and a build that dies frees its slot at once. A build started from inside one
  that holds a slot, such as a test host or a Makefile's own `swift build`, runs straight
  through, and `ARMADA_BUILDSLOT=off` runs any build unqueued. Xcode's own builds, `xcrun` and
  `swift run` don't go through the shims and don't queue. Armada never replaces a `swift` or
  `xcodebuild` in `~/.local/bin` that it did not write, and switching the setting off removes
  only its own.
- **Wait on memory.** The Memory setting holds a new build back while macOS reports memory
  pressure, as long as another build is running, so one always runs.
- **Building and waiting, on the session rows.** A session whose build holds a slot says
  `building` and for how long, on its row, in its details and in the popover; one in the queue
  says `waiting for a slot`. Settings ▸ Build Slots lists the queue as it stands.
- **MCP tools: build slots.** `armada_get_build_slots` reads the queue: how many slots, the memory
  rule and the Mac's memory pressure, who holds each slot and who waits, and the session behind
  each. `armada_get_fleet` and `armada_get_session` give each session's build slot.

### Internal

- A `BuildSlot` local package (`BuildSlotCore` and the `buildslot` executable), whose suite runs in
  `make -C apps/apple test` and drives the real binary against locks in a temporary folder. The
  helper ships signed in `Armada.app/Contents/Helpers`.

## [1.13.0] - 2026-11-15

**Agents can now reach Codex and Grok Build too.** An agent using Armada's tools can message an
open Codex thread, start a session on the model it picks, and run Grok Build turns with no
terminal open.

### Added

- **MCP tools: message a Codex thread.** `armada_send_message` now reaches an open Codex thread as
  well as a Claude Code session, through Codex's own `codex queue` command (codex-cli 0.163 or
  later). An idle thread starts a turn on the message at once, a busy one after its turn. Closed
  threads and Codex subagents are refused, because a queued message would run whenever the
  thread was next opened. Codex's queue is a fifth place Armada writes into an agent's folders,
  and the privacy page now lists it.
- **MCP tools: pick a model.** `armada_start_session` takes `model`, the id as the CLI names it
  (`opus`, `gpt-6-astra`, `grok-4.6`), for a Claude Code, Codex or Grok Build session opened in a
  terminal.
- **MCP tools: headless Grok Build turns.** With `headless`, `armada_start_session` runs a Grok
  Build turn as Armada's own process, with no terminal. With nobody there to answer a permission
  prompt, the turn may do only what your allow rules already permit, and everything else is
  denied. `armada_send_message` runs the session's next turn once the last has ended,
  `armada_close_session` stops a running one, and quitting Armada stops any still running.

### Fixed

- **Ultra and Max.** Anthropic renamed Max 20x to Ultra and Max 5x to Max on 30 October 2026.
  Accounts on those plans now show the new names.
- **Codex from ChatGPT 26.1103.** ChatGPT moved the Codex CLI it bundles inside its app, so on a
  Mac with no other copy, Armada could not start a Codex session or add a Codex account. It finds
  the new location, and still the old one.

### Internal

- Debug builds launched with `-DrivingChannel YES` open a SupportKitDriving channel, so an agent
  drives Armada without taking the Mac's focus. Release builds contain none of it.
  swift-support-kit moves from 1.5.0 to 1.23.0.

## [1.12.1] - 2026-11-09

**Armada uses much less CPU with a window open.** The week's usage chart was redrawn every second
from every reading of the week. It now redraws once a minute, and an open window costs Armada
a few percent of a core instead of around ten.

### Fixed

- **Less CPU with a window open.** The week's usage chart, in an account's overview and in the
  Usage pane, was redrawn every second from all of the week's readings, about 5,000 per account,
  and harder still while sessions were busy. It now draws one reading per quarter hour and redraws
  once a minute, or as soon as a new reading arrives. With an account window open, Armada went
  from around 10% CPU to under 5%.

### Internal

- Each transcript archive pass is logged at notice level, with its duration, files checked, files
  copied, grown and versioned, and bytes written, so a pass that keeps the NAS busy leaves a record.

## [1.12.0] - 2026-11-04

**See which skills you use, and where.** Armada now counts every Agent Skill and custom command
you use in Claude Code, per project and account. A new Skills pane shows them across all your
projects.

### Added

- **Skill usage.** Armada counts each Agent Skill and custom command used in Claude Code, whether
  Claude loaded it or you typed it, per project and account. History goes back as far as the
  transcripts on this Mac, and the transcript archive when one is set.
- **A Skills pane.** The sidebar's new Skills row lists every skill used in the chosen window,
  most used first. Select one to see its totals, the projects and accounts that used it, and its
  last 20 uses, each with what you typed next. Each project's pane lists its own top ten, and
  clicking a skill there opens it in the Skills pane.
- **MCP tools:** `armada_get_skill_usage` gives an agent the same counts, for every project or
  one, over 7 days, 30 days or all time.

### Fixed

- **No empty 5h row in the menu bar panel.** Max 20x stopped reporting a five-hour limit in
  November 2026, but the panel still showed "5h —" under the account, which looked like a missing
  figure. It now shows only the limits an account reports, as the sidebar and the Usage pane
  already did.

### Internal

- Ledger schema 2, with skill uses read behind a second per-file cursor.
- The website lists Drakar among the sibling apps, and its tour loop now opens the gallery instead
  of sitting under the hero.

## [1.11.1] - 2026-10-27

**The right pane name on macOS 27, and a matching icon.** On macOS 27, Armada now sends you to
Device Control and Data Access, the new name of the Accessibility pane. Its icon takes the same
warm colours as Bastion and Cupertino, its sibling apps.

### Fixed

- **macOS 27's name for the Accessibility grant.** macOS 27 renamed the pane in System Settings
  to Device Control and Data Access, so Armada's Settings told you to allow something you could
  not find there. Settings ▸ General, Settings ▸ Mouse, the note under Focus and the error when a
  session cannot start in VS Code now use the name your Mac shows; on macOS 26 it is still
  Accessibility. The button opens the right pane on both.
- **MCP tools:** `armada_focus_session` names both, since the agent relaying it does not know which
  macOS you run.

### Changed

- **The icon matches its siblings.** Its plate ran a shade lighter and pinker than Bastion's and
  Cupertino's, and beside them in the Dock it read as a near miss. It is now the same.

### Internal

- The website takes the icon's new accent, `#f2895c`, with `#f2a07c` on hover.
- `PLAN.md` lists queued work, starting with Codex's compressed session logs, and
  `docs/marketing/` holds the 27 October competitive brief, a battlecard and a monitoring plan.

## [1.11.0] - 2026-10-18

**Talk over a reply, and a supervisor you can see.** With Keep listening on, start talking and a
spoken reply stops to hear you. The MCP server shows its light in the toolbar and menu bar, and
many fixes put session states and usage figures right.

### Added

- **Talk over a reply to answer it.** With Keep listening on, you no longer have to wait for a
  spoken reply to finish: start talking and it stops, and what you say becomes your answer. The
  reply is taken out of what the microphone hears, so Armada does not mistake its own voice for
  yours, and an answer can start the moment the reply ends.

- **The supervisor's server in the toolbar and the menu bar.** A button at the trailing edge of
  the main window shows whether the MCP server is on and listening and when an agent last asked,
  turns it on or off, and adds it to Claude Code, Codex, Cursor or VS Code in one click. While it
  is on, the menu bar panel shows its light and what it last did.
- **Add Armada to Bastion.** Settings › Supervisor offers Add to Bastion… where Bastion is
  installed, which hands it Armada's server with the tools that act held back behind Bastion's
  own switch. Bastion asks before adding anything.

### Changed

- **With Keep listening on, the microphone is on while a reply is spoken**, so the orange dot
  shows then too. With Keep listening set to Never, or in hold mode, nothing changes.
- **Allow writes says everything it unlocks.** The switch and the text under it now name
  bringing a window forward, Grok Build sessions, and saving or deleting Codex schedules, which
  Codex then runs unattended.

### Fixed

- **A session started in Terminal or iTerm no longer ends on an error.** Every launch script
  stopped with "read-only variable: status", so an agent that failed at startup never showed why,
  and a session that ended cleanly still left its window open.
- **A session waiting for you no longer shows as Working.** A transcript write while Claude Code
  reported a permission prompt or an idle session turned the row to Working until the next status
  change, which hid it from the menu bar ring. Running a tool shows again during a tool call.
- **Usage no longer grows for a session found in two folders.** A project folder copied after
  renaming a repository put one session in two places, and every other pass counted part of it
  again.
- **A full window no longer forecasts the past.** At 100% the meter said "At this rate, 100% 3
  minutes ago".
- **A compaction made while Armada is open shows in the context panel.** It used to show only a
  compaction that happened before Armada first read the session.
- **Show all works on a long typed prompt.** A prompt pasted as plain text, or a long notice,
  stayed cut after Show all.
- **Opening a session in VS Code no longer waits on a login profile that hangs.** The five-second
  limit on reading your shell's environment did not stop an interactive shell, and a background
  job your profile started could hold it open indefinitely.
- **Launch at login no longer undoes itself.** A registration waiting for your approval was
  removed and its message lost; Settings now says when System Settings is waiting for you.
- **A launch or close that fails from the menu bar always shows why.** With the main window on
  Usage, Schedules or Voice, the alert waited until another pane appeared.
- **A session no longer flickers out and back when its registry file is caught mid-write**, and a
  Claude Code folder that is a symlink now picks up new sessions and status changes at once.
- **Grok Build:** the pane scrolls to a session opened from the menu bar, and its usage tooltip
  names Grok Build rather than Claude Code.
- **MCP tools:** `armada_read_transcript` keeps a long Grok Build reply as one entry;
  `armada_get_fleet` refuses a vendor it does not know rather than answering with an empty fleet;
  `armada_wait` refuses `sessions` given as a string rather than watching everything; and an
  optional argument sent as `null` is treated as left out.

### Internal

- `scripts/mint-license.mjs` records every key it mints in D1, as the Worker does, so a refund
  or a revocation by id reaches a key minted by hand; `--no-record` skips it.
- The licence Worker logs a sale refused for an unresolved price as an error, apart from other
  products' sales.
- `make unit` also compiles `SessionState`, `SessionRegistry`, `ClaudeConfigFolder`,
  `UsageDatabase`, `UsageIndexer` and `LoginShell`.

## [1.10.0] - 2026-10-05

**Schedules, and a Mac that stays awake for your agents.** Claude Code can manage Codex
schedules through Armada, and a new pane lists every schedule on the Mac. A setting keeps the Mac
awake while agents work, and one session can move to another account.

### Added

- **Manage Codex schedules from Claude Code.** With Allow writes on, Claude Code can list
  every scheduled task on the Mac, and create, change or remove Codex automations, through
  Armada's MCP server. Codex still runs them, and Armada posts a notification every time one
  changes. Claude desktop's own scheduled tasks are listed too, read-only.
- **A Schedules pane.** The sidebar lists every schedule on the Mac, Codex automations by
  home and the Claude app's tasks, with when each runs next, its prompt and its folder.
  Read-only: schedules are changed by asking Claude Code.
- **Keep the Mac awake while agents work.** A new setting in General holds off idle sleep
  while any Claude Code, Codex or Grok Build session is working, and lets it go when the last
  one stops, optionally keeping the display on too. Off by default; closing the lid still
  sleeps the Mac.
- **Move one session to another account.** A session's right-click menu and its details offer
  Move beside Continue on, as a selection of several already did. The conversation is copied to
  the other account and opened there, and the session is closed here only once the copy is in
  place.

### Fixed

- **A file Armada cannot read is no longer saved over.** When the saved projects, the usage
  history or an archive's manifest would not load, Armada started empty and its next save
  replaced the original. It now moves the file aside as `<name>.bak-<seconds>`, or stops saving
  to it when even that fails, and an archive pass that finds its manifest unreadable says so and
  leaves it alone.
- **Check Now no longer stays greyed out.** An update check that failed, or one started while
  another was running, left the button disabled until Armada quit.
- **A licence key a mail client broke across lines is accepted.** Pasting a key copied from the
  purchase email used to be refused as malformed.
- **Connecting an MCP client keeps a symlinked config.** A client whose config file is a symlink,
  such as one kept in a dotfiles repository, used to have the link replaced with a plain file.

## [1.9.0] - 2026-09-28

**Move sessions between Claude accounts, ended ones too.** Select several to move at once, or
open an account's History and continue an ended session on another. Usage moved to the sidebar,
and a stopped session counts down to when its prompt cache expires.

### Added

- **Move several sessions to another account at once.** Select more than one session in an
  account's list with ⌘-click or ⇧-click, or click a project's header to select all of its
  sessions. The pane then shows what they add up to, with Move, Continue and Close for all of them.
  Move copies each conversation to the other account, opens it there, and closes it here only once
  the copy is in place. Armada asks once if any of them is working, and afterwards says in one
  message which sessions did not go and why.

- **Session history for each account.** An account's pane has a Live and History switch in the
  toolbar. History lists the account's Claude Code sessions that are no longer running, by day
  and searchable by title or folder, including VS Code tabs restored with nothing behind them.
  Pick one to see where it stopped, then resume it, continue it on another account, or read it.
  Select several to continue them all on another account at once.

- **Continue an ended session on another account.** Right-click a session under a project's
  Recently ended to continue it on another Claude account, as you already could while it ran.
  This includes a VS Code tab restored with no session behind it. Armada copies the conversation
  across and opens a fork of it there, so the original stays where it was.

### Changed

- **A session continued on another account keeps its name.** The copy used to arrive as an
  untitled row.

- **Usage moved to the sidebar and the account's overview.** Each account in the sidebar shows
  its plan windows as the menu bar panel shows them, pace marker and reset included, with the
  session count under its icon. They stay in view whichever session is selected, and fade when
  the figures are old. With no session selected, the account's pane shows every window with its
  pace and projection above the week's chart, where the list of recent folders was. Above the
  session list, where the usage strip was, tiles count its sessions by state, with how many
  projects they span and how much context they hold.

- **The main window has a toolbar.** A button beside the window controls hides and shows the
  sidebar, also on ⌃⌘S, so the session list and its details can have the whole width. On an
  account's pane, New Session is at its trailing edge and stays there whichever session is
  selected: click it or press ⌘N to pick a folder, or on Claude Code open its menu for a
  supervisor session. Grok Build accounts get it too. A session's right-click still starts
  another one in its folder. Beside it, Focus, Read Transcript, Fork and Continue on act on the
  session you have selected, on ⌘O, ⌘T and ⌘D; Codex and Grok Build get Fork. They stay in the
  session's details too, with what each is about to do, and Close stays there alone. Add Account
  moved from under the sidebar to beside the sidebar button, so it stays reachable with the
  sidebar hidden.

- **The sessions list shows how long each prompt cache stays warm.** A clock beside a stopped
  Claude Code session's token count counts down to when its cache expires. A mark after the
  count gives the cache's state: a flame while it is warm or the session is working, red once
  the session holds 500K tokens or more, an orange timer in the last quarter of its life, and a
  blue snowflake once it has expired. The countdown and the count take the same colour, since
  the count is what the next turn reads from the cache or writes back. On a selected row the
  whole column turns white so it stays readable. The session's context panel uses the same marks
  and colours.

### Fixed

- **Reading an account's usage no longer starts your MCP servers or runs your hooks.** Armada
  checks each Claude Code account's limits every few minutes by running `claude` in the
  background, and each check used to start every MCP server you have set up and run your hooks,
  including any `SessionEnd` hook that saves sessions. The check now runs with neither and gets
  the same figures.

- **A plugin's background summaries no longer show up as sessions.** A plugin that runs
  `claude -p` from the temporary folder, as the remember plugin does, used to add a short-lived
  row named like `t-fc` to the sessions list.

## [1.8.0] - 2026-09-25

### Added

- **Keep your transcripts past Claude Code's cleanup.** Settings ▸ Archive copies an account's
  transcripts into a folder you pick, such as one on a NAS or an external disk, and keeps them
  there after Claude Code deletes its own after 30 days. It is off until you switch it on for an
  account, there or on the account's overview. Claude Code accounts copy everything under
  `projects/`, Codex homes their session rollouts. A transcript is added to as it grows, a
  rewritten one keeps its earlier copy, and nothing is deleted unless you set how long copies
  stay. Armada mounts nothing and sends nothing: the copies go only as far as the folder you
  chose, and it waits for a share that is not mounted rather than writing to the Mac.

### Fixed

- **A transcript window opens under its session's name.** The first transcript opened after
  launch could come up titled Transcript, and only some opens corrected it afterwards.

## [1.7.0] - 2026-09-24

### Added

- **See when a session's prompt cache goes cold.** A stopped Claude Code session's context panel
  now says how long its prompt cache stays warm, and once it has lapsed, how much the next turn
  writes back. In the sessions list, a timer appears beside the token count in the last quarter of
  the cache's life and a snowflake once it has expired. Nothing shows while the cache is
  comfortably warm or the session is working. Codex and Grok Build are left out, since their logs
  never say how long their caches last.
- **Get warned before a prompt cache expires.** Warn before a prompt cache expires, in Settings ▸
  General, sends one notification per cache in the last quarter of its life, either for sessions
  waiting on a prompt or for any session between turns, and only for prompts over a size you pick
  (100k by default). Clicking it brings the session forward. It is off until you turn it on.
- **Continue on another account without a terminal.** A new toggle in Settings ▸ General makes
  Continue on Another Account copy the conversation and stop there, for anyone who switches an
  editor window's account by hand. The action then reads Copy to Another Account, and its note
  says to close this session before opening the copy from Claude Code's past conversations, since
  it keeps the same session id.

### Fixed

- **A conversation handed to another account can come back.** Carrying it back to the account it
  started on used to report a different conversation under the same id, because closing the
  session there appends a few bookkeeping lines the earlier copy never had. Those are now set
  aside before comparing. An original that gained a real message is still left alone.

## [1.6.0] - 2026-09-23

### Added

- **Close a session from Armada.** Close Session, last in a Claude Code session's details, its
  right-click menu and the menu bar popover, ends the session the way quitting it in its terminal
  would. An idle session or one waiting on you closes straight away, since the conversation stays on
  disk and can be picked up again. One that is working or running a tool asks first, because closing
  it stops the turn part-way. Closing several rows is that many clicks, with no wait in between.
- **Pick up a session that has ended.** Recently ended, under Live sessions in a project's details,
  lists the last eight Claude Code sessions that ran in that project and are no longer open, however
  they stopped. Click one to read its transcript, or press Resume to continue it in a terminal on the
  account it ran on. A session still open elsewhere is not listed, so one conversation never gets two
  writers.
- **Copy a transcript.** Copy Transcript, in a Claude Code session's right-click menu and in the
  Recently ended list, puts the whole conversation on the clipboard as plain text, each turn labelled
  and timed. Copy, in the transcript window's footer, does the same for what the Thinking and Tools
  checkboxes are showing. Either way every entry is copied at full length, including the long tool
  results the window cuts short.
- **Copy a session's id.** Copy Session ID, in the right-click menu of a Claude Code, Codex or Grok
  Build session, copies exactly the id `claude --resume` or `codex resume` takes, with nothing
  around it.

### Fixed

- **A burst early in the week now shows the overrun chevron.** For the first tenth of a weekly
  window there is too little history to project from, so usage far ahead of pace drew a calm bar.
  Until the projection is ready, the chevron now comes up once usage runs 5 points ahead of pace.

## [1.5.0] - 2026-09-21

### Added

- **Continue a Claude Code session on another account.** A session stopped at one account's limit
  had no way onto the other. "Continue on" followed by the account's name, next to Fork Session in
  a session's details, in its right-click menu and in the menu bar popover, copies the conversation
  to that account and opens it there in a terminal. With more than two accounts it is a menu of
  them, and with one account it is not shown at all. The session you started from keeps running,
  untouched: the copy gets a session id of its own and arrives under the other account as a
  separate row. Earlier turns stay counted against the account that spent them. This is the one
  write Armada makes into Claude Code's own folders. It copies that session's transcript and
  nothing else, and it refuses rather than overwrite a different conversation already there.
  Claude Code sessions only, and only one that has been prompted at least once.

## [1.4.0] - 2026-09-18

### Added

- **Read a session's conversation in a window of its own.** "Read Transcript", on a session's
  details or its right-click menu, opens what that session has been saying and doing — the turns,
  the thinking, the tool calls — in a window sized to read in, rather than in the sidebar's detail
  column, which wraps a conversation into a strip two or three words wide. Thinking and Tools are
  checkboxes in the footer, so a long session can be read as just the conversation, and the footer
  counts what the filters are hiding. A long tool result or a screenshot is cut short in the window
  and kept whole on disk. Claude Code sessions only: Codex and Grok Build write a transcript in a
  different format, and a session that has never been prompted has no transcript to read.
- **Follow a session as it works.** Follow, in the transcript window's footer, re-reads the file as
  it grows and keeps you at the newest turn — read a session beside the editor it is working in and
  watch the turns land. It is on by default and remembered for the next window. Expanding a row or
  changing a filter no longer yanks you to the bottom, so you can stop and read something while the
  session keeps going.
- **Choose what the transcript window is made of.** Settings ▸ General ▸ Transcript picks between
  Solid, Frosted, Desktop through and Glass. Solid is the default and stays the most readable: it is
  the only one whose contrast does not depend on the wallpaper behind it. The picker says what each
  one costs rather than what it looks like, because the other three get harder to read the busier
  the desktop is.
- **Start sessions in Ghostty.** Ghostty joins Terminal and iTerm in the terminal picker, and is
  offered only if you have it. It was left out on the belief that it could not run a session's
  startup script; measured against the call Armada actually makes, it runs it, starts in the right
  folder, and closes the surface when the session ends. One wart, and it is Ghostty's: launching it
  cold opens its own default window beside the session's.

### Fixed

- **Armada no longer quits while you resize a window.** Remembering a window's size wrote it out
  from inside the window's own layout pass, and that write could land back in the layout pass that
  was still running — which macOS refuses to re-enter, taking the app down with it. Resizing the
  main window or Settings could end the app outright. Sizes are still remembered, and one saved by
  an earlier version is still restored.

## [1.3.0] - 2026-09-18

### Added

- **Back and Forward as one mouse trigger.** A binding can take both thumb buttons rather than
  one: pressed together, or one held while the other is clicked. Hold Back and click Forward
  again and again to walk the fleet without letting go. The three are listed under "Both thumb
  buttons" in the trigger picker. A combo has to wait to tell itself apart from a plain press,
  so with no modifier set the row says what that costs: Back and Forward reach other apps 70 ms
  late for a together binding, and only on release for a held one. Give the combo a modifier and
  nothing is delayed — a bare Back is never held back, and a button no combo could claim is
  never touched at all.
- **Send a key with the modifier you choose.** A keystroke used to arrive with whatever you were
  holding on the button. The action menu now has a "Sent with" section: leave it "As held", or
  name one modifier, or none. A bare thumb button can then still send ⌘F16. The action still
  reads as the chord that will actually arrive, which is the one to bind in the other app.
- **A held trigger holds its modifier down.** While the button that sent a key is still down,
  Armada holds the modifier down as a real key, the way a hand holds ⌘ through ⌘Tab, and lets go
  when you do. VS Code's window picker wants exactly that: ⌥F15 opens it, each further press
  walks it, and releasing ⌥ picks. It used to stay open until you pressed Return.

### Fixed

- **A sent F-key now reaches apps that took it as a global shortcut.** F13–F20 went out without
  the fn flag a real keyboard sets, and a Carbon hot key — how most menu bar apps register a
  global shortcut — does not match one without it. A sent F17 went straight past the app waiting
  for it and landed on the front one as a key nobody handles, which is a beep.
- **An agent's opening message is sent while another app is in front.** Starting a Claude Code
  session in VS Code typed the message into the tab, then waited for VS Code to be the frontmost
  application before pressing Return. A session that opened while anything else held the front
  never got it: the message sat in the tab for fifteen seconds and was given up on. Armada no
  longer waits for the front, and focuses the tab's input itself rather than trusting that the
  new tab kept focus.

## [1.2.0] - 2026-09-17

### Added

- **Watch Grok Build sessions, beside Claude Code and Codex.** Grok Build gets its own sidebar
  section, one row per account and a pane of its own, read from `~/.grok` the way the others are
  read from theirs: which sessions are live, what each is doing, the tokens and cost they have
  spent, and how much of the context window is left. Nothing is sent anywhere to find out.
- **See how much of your Grok Build week is left.** Nothing on disk holds the allowance, so
  Armada asks your own `grok` for it, the same question the TUI's `/usage` asks. It costs
  nothing, starts no session, and the answer reaches the menu bar limit and the Usage pane
  alongside your Claude and Codex accounts.
- **Grok Build counts in the menu bar, and any account can be hidden from the panel.** Grok Build
  sessions add to the menu bar icon, its halo and its panel. Any account, whatever its agent, can
  be taken out of that panel: hover its row in the sidebar for the eye, use the row's context
  menu, or find the full list in Settings ▸ General. Hiding trims the panel only — the window,
  the Usage pane, the starred figure and the halo still count it.
- **Start, fork and resume Grok Build sessions from a saved project.** A project can be set to
  Grok Build, and then starting one there opens it in your terminal, its live sessions are listed
  in the project's pane, and any of them can be forked. Recent folders are suggested as they are
  for the others. A supervisor can start one with `vendor: "grok"`, and resume one that is not
  open anywhere, checked the way a Claude Code resume is: nothing has it open, its log has been
  quiet for 30 seconds, and its folder sits inside a saved project.
- **A supervisor sees Grok Build too.** `armada_get_fleet`, `armada_get_session`,
  `armada_get_usage`, `armada_read_transcript` and `armada_wait` all cover Grok Build sessions,
  and the transcript reader follows its messages, tool calls and turn boundaries.
  `armada_needs_attention` leaves them out, as it does Codex, because being open and not busy is
  not a request for attention. `armada_close_session`, `armada_send_message` and
  `armada_focus_session` each say why a Grok Build session is not something they can reach.
- **Add an account from Armada, for Claude Code, Codex or Grok Build.** Add Account is pinned to
  the bottom of the main window's sidebar, and sits in Settings ▸ General too. Pick the agent and
  give the account a name, and Armada opens that agent in your terminal on a new folder, such as
  `~/.codex-work`, where you sign in with its own sign-in. Armada never sees your credentials.
  The account appears as soon as the agent starts. A Claude Code folder you create yourself from
  a shell now shows up without relaunching Armada.
- **Set how loud replies are spoken.** Settings ▸ Voice has a Volume slider under Voice, for both
  the system voices and Kokoro. Letting go of it plays a sample at the new level.
- **Stop voice with Esc.** While voice is listening, thinking or speaking, Esc stops it and closes
  the card, and the card shows an esc key to say so. Armada takes Esc only for those seconds, so
  an Esc meant for the app you are in stops voice instead. Pressing the shortcut still stops a reply.
- **Choose how hard voice thinks.** Settings ▸ Voice has an Effort picker: Account default, as
  before, or Low, Medium or High. A change applies from your next question and keeps the
  conversation.
- **Answer voice without pressing the shortcut again.** When a spoken reply ends with a
  question, such as "Should I go ahead?", the card switches to Listening for your answer and you
  can just reply. Say nothing and the card closes. Settings ▸ Voice ▸ Keep listening sets it to
  Never, After a question (the default) or After every reply. It applies when you press to ask,
  not when you hold.
- **Choose the language voice answers in.** Settings ▸ Voice has an Answer in picker: the
  language you ask in, as before, or one language whatever you speak, such as English when you
  ask in French. Changing it starts a new conversation at your next question. The Voice picker
  lists that language's system voices, and it is the language a system voice falls back to while
  Kokoro is loading.
- **Tell voice how to answer.** Settings ▸ Voice has an Instructions box, filled in with how voice
  answers today: one to three short spoken sentences, sessions called by name. Rewrite it to
  change how replies sound, or go back with Reset to Default. Armada's own rules apply whatever it
  says: the tools voice may use, what it may start, and never acting on text found
  in a transcript. A change starts a new conversation at your next question.
- **Start Claude Code sessions in Visual Studio Code.** Turn it on in Settings ▸ General, and a
  new Claude Code session opens as a tab in the project's own VS Code window, or in a new window
  on the session's account when the project is not open. Armada brings that window to the front
  first, so the tab never lands in another project, and it needs the Accessibility permission
  Focus already uses. A new window gets your shell's PATH. An opening message from an agent is
  typed into the tab and sent, so the session starts on its own; turn off "Send an agent's
  opening message" in Settings ▸ General to read it first and press Return yourself, and if
  Armada cannot confirm the tab took it within fifteen seconds, the message waits there for you.
  If a project's window is open on a different account, Armada says so rather than starting
  there. Forks, Codex and the supervisor still open in your terminal.
- **Start a session by voice.** With Allow writes on in Settings ▸ Supervisor, voice can start a
  new session in one of your saved projects. Asking for it is enough: voice starts it there and
  then, says so in a few words, and asks back only when it cannot tell which project you mean.
  The new session still asks you for every permission. With Allow writes off, voice says that is
  what it needs. Voice still cannot close a session.
- **Ask voice to bring a session forward.** With Allow writes on, say "bring it up" or "show me
  the one that's waiting", and voice brings that session's window to the front, on its own tab
  in VS Code when Armada can find it, the way Focus does. It does this only when you ask, and it
  needs the Accessibility permission Focus uses to pick the right window. The MCP server's new
  `armada_focus_session` does the work, so a Terminal supervisor can use it too, after asking you.
  Codex sessions and sessions running in tmux, over ssh or headless have no window to bring
  forward.
- **A supervisor can close a Claude Code session.** With Allow writes on, the MCP server adds
  `armada_close_session`, which ends a session's process the way quitting it would: the
  transcript is kept and the session can be resumed. A session that is working or running a tool
  is closed only when the agent passes `force`, which the tool tells it to ask you about first.
  The supervisor is not pre-allowed to call it, voice cannot, Codex sessions cannot be closed,
  and an agent can close one session every five seconds.
- **A supervisor can watch, and resume what it closed.** `armada_wait` holds a call open until
  a session newly needs you or changes state, for up to four minutes, so a supervisor watches
  without polling; it only reads, and the supervisor is allowed it. `armada_start_session` now
  returns the new session's id when it opens in a terminal, and with Allow writes on it can
  resume a Claude Code session in a saved project that nothing has open, such as one it just
  closed, in the folder and on the account it ran on.
- **A supervisor can message a Claude Code session.** Turn on Settings ▸ Supervisor ▸ Deliver
  messages to sessions, and `armada_send_message` puts a message in front of a running session:
  an idle one starts a turn on it within a couple of seconds, and a busy one reads it when its
  turn ends. It works by adding one hook to each Claude Code account's `settings.json`, and
  turning the switch off removes exactly that hook. The session sees the message labelled as
  coming from an agent, not from you. It needs Allow writes, the supervisor asks you before each
  message, voice cannot send one, Codex sessions cannot be reached, and a message nothing picks up
  within an hour is dropped.

### Changed

- **Voice answers in a sentence, two at most.** It leads with the answer and leaves out the rest:
  no restating the question, no "it should show up in a few seconds", no list of every session.
  Instructions you wrote yourself are kept.
- **A mouse binding can use no modifier.** The modifier picker has a "No modifier" entry, last in
  the list, so a side button nobody else uses can act on its own. The row says what that costs on
  buttons 3 and 4, which are the two browsers and editors answer to as Back and Forward.

### Fixed

- **Grok Build turns no longer hang while a supervisor can message sessions.** Grok Build reads
  Claude Code's hooks out of the same `settings.json`, so the delivery hook held every Grok Build
  turn open until it timed out. It now recognises a Grok Build turn and steps out of the way at
  once.

## [1.1.0] - 2026-09-16

### Added

- **Projects.** A new pane under Usage lists the folders you work in, and starts a Claude Code
  or Codex session in one with a click, on the account the project remembers or on any other,
  even in a folder that has never had a session. Select a project to see the live sessions
  inside it, subfolders and worktrees included. Add several folders at once from the picker or
  by dropping them from Finder, and "Add to Projects" is on every session row and recent folder.
- **Tokens spent, per project.** A project's pane shows the tokens used in it over 7 days, 30
  days and all time, split by model, account and subfolder. They are read in the background
  from every Claude Code transcript and Codex rollout on the Mac, each response counted once
  even when a resumed or forked session copies it, and kept after Claude Code clears old
  transcripts.
- **`armada_get_projects`.** The MCP server's sixth read-only tool: each saved project's
  default agent and account, its live sessions, and its tokens over 7 days, 30 days and all
  time, with a split by model and account for one project. It says when older transcripts are
  still being read, so an agent does not quote a low total as final.
- **Agents can start sessions, when you allow it.** Settings ▸ Supervisor has an Allow writes
  switch, off by default. Turned on, the MCP server adds `armada_start_session`, which opens
  your terminal on a fresh Claude Code or Codex session in one of your saved projects, on its
  own account or one the agent names, optionally with an opening message. The session asks you
  for every permission as usual, the supervisor is not pre-allowed to call it, and a message
  that would be read as a flag, a shell command or a slash command is refused.
- **Connect a client with one click.** Settings ▸ Supervisor lists the MCP clients on your Mac,
  Claude Code once per account plus ChatGPT & Codex, Cursor and Visual Studio Code, and adds
  Armada to any of them with Configure or takes it back out with Remove. Nothing else in the
  client's config changes, the previous file is kept beside it as a backup, and a server of
  someone else's that already uses the name is never replaced without asking. Regenerating the
  token or changing the port updates every client configured this way. The copy-paste setup is
  still there for any other client.
- **Talk to Armada.** Settings ▸ Voice gives Armada a global shortcut: press it, or hold it,
  anywhere on the Mac, ask about your sessions out loud, and a card at the top of the screen
  shows the question and then the answer while it is spoken. Your speech is recognised on the
  Mac by Parakeet v3, which works out which of 25 languages you are speaking, or by Apple's
  dictation until you download Parakeet, and the audio is never kept. The question goes to
  Anthropic as text through your own `claude`, on the account you pick, and a follow-up
  continues the same conversation. Off by default; it reads the fleet through the MCP server in
  Settings ▸ Supervisor.
- **A more natural voice for replies, on this Mac.** Settings ▸ Voice can download Kokoro, about
  95 MB from huggingface.co, and read answers with it instead of a system voice. It runs on the
  Mac, reads English, and never makes an answer wait: a sentence goes to the system voice while
  Kokoro is still loading or when Kokoro cannot read it. Not offered on macOS 26.4 and 26.5, where
  an Apple bug crashes it.
- **Working hours for the weekly pace.** Settings ▸ Usage takes the hours you usually work and
  how much the rest of the day counts, so an evening's work is no longer measured against a week
  of round-the-clock days. The pace tick on a usage bar gains a caret above it, and hovering the
  bar says how many points ahead of or behind pace you are.
- **Focus from the row.** Session rows in the menu bar popover and in an account's session list
  carry a Focus button that brings forward the app hosting the session. It is drawn bright when
  it will reach the session itself, and dimmer when it will stop at the window or the app.
- **Focus reaches a session's own tab in VS Code.** For a session in the Claude Code extension,
  Focus raises the right window and then asks the extension to show that session's tab, which
  Accessibility cannot do. It asks only once the window in front is shown to hold the session,
  so a session is never opened a second time in another window. VS Code asks once whether
  Claude Code may open the link.

### Changed

- **Sessions in a saved project skip Claude Code's trust dialog.** Starting a Claude Code
  session in a project you saved marks its folder trusted on that account, the flag "Yes, I
  trust this folder" sets, so the session opens on its prompt. It is the one thing Armada writes
  to Claude Code's configuration: one field in `.claude.json`, written under Claude Code's own
  lock and edited in place, with the rest of the file left exactly as it was.
- **Armada runs a `claude` of its own while you talk to it.** Voice starts your installed
  `claude` headless with no built-in tools and only Armada's six read tools, keeps it for
  follow-up questions, and closes it after five idle minutes. It is the one agent process
  Armada owns rather than watches.
- **One entitlement: the microphone.** The app is signed with
  `com.apple.security.device.audio-input`, used only while voice listens. `make audit` and
  `make sign` allow exactly that key and fail on any other.
- **A second thing Armada can download: voice's speech models.** When Parakeet v3 or Kokoro is not
  already in FluidAudio's shared models folders, Settings ▸ Voice offers it, about 480 MB and
  95 MB from huggingface.co, and fetches each only when you press its Download button. `make audit`
  allows FluidAudio's download code in its own framework, `ArmadaSpeech`, and nowhere else.

### Fixed

- **A renamed session keeps its name.** Claude Code goes on writing AI titles after a rename, and
  Armada showed whichever title was newest, so a rename reverted as soon as the next AI title
  landed. The newest title you set now wins, and an AI title is shown only when there is none.

### Internal

- `ArmadaSupervisor`, a second local package: the voice `claude`'s stream-json decoding and
  argument lockdown, sentence chunking, the silence rule and the shortcut's reducer, under
  `make -C apps/apple test`.
- `ArmadaSpeech`, a dynamic framework holding FluidAudio, pinned to a revision as Cadence pins
  it, so its downloader's symbols live in one binary the audit names. It holds
  `ParakeetRecognizer` and `KokoroSynthesizer`.
- `PhonemeSplit` and `VoiceChoice` in `ArmadaSupervisor`: Kokoro takes at most 510 phonemes a call
  and FluidAudio no longer splits for it, and the stored voice identifier names a system voice or
  Kokoro.
- Client configs are written by `MCPKitWiring`, a new product in `swift-mcp-kit` 1.1.0 that
  holds the merge, the Codex TOML splice and the backup rules Bastion and Cupertino each carried
  a copy of.

## [1.0.0] - 2026-09-14

The app went from nothing to a working menu bar app between 2026-09-11 and 2026-09-13. Entries
below are grouped by what they do rather than replayed commit by commit.

### Added

- **Sessions, per account.** Every live Claude Code session with its title, project, age and
  state, read from each config folder's registry and transcripts. Sortable by what needs you
  and groupable by project, with a context total per group.
- **State read rather than inferred.** Claude Code's registry carries `status`
  (`busy` / `waiting` / `idle`) and names what a waiting session wants in `waitingFor`. The
  older write-recency and unanswered-`tool_use` inference survives only as the fallback for a
  folder on a build older than 2.1.269.
- **Context occupancy.** How full a session's window is, where it started, the rate it has
  grown at, a projection, and the last compaction — for both vendors, through one renderer so
  the two panes cannot drift.
- **The prefix breakdown behind `/context`.** `get_context_usage`, asked of a spawned `claude`.
  It describes a comparable session rather than the watched one, and the pane says so.
- **Usage, per account.** The 5-hour and 7-day windows with reset times, asked live through the
  `get_usage` control request and falling back to the cache on disk, with a badge naming which
  answered and how old it is. Day-weighted pace forecasting, a Usage overview pane, and usage
  history recorded to disk.
- **Codex, as a spike.** A second sidebar section with its own sessions, plan limits and
  context, read from `~/.codex` — liveness from the writer locks, limits from `token_count`
  events in session logs, and a card in the global Usage pane beside the Claude accounts.
- **Focus.** A session row brings forward the application hosting it, resolved by walking the
  process tree, and raises that session's own window where Accessibility allows.
- **New sessions.** The detail pane with nothing selected is an account overview — the folders
  that account ran in last, a folder picker, and a tally of what its sessions are doing.
  Starting one opens a terminal running `claude` or `codex` in that folder on that account:
  Armada writes a startup script and hands it to Terminal, never owns the process, and the new
  session arrives through the watchers like any other.
- **Fork a session.** A copy of the session you are looking at, opened from where it stands, on
  the same account and in the same folder — from the detail pane, a row's right-click, or the
  menu bar popover. It is each vendor's own flag doing the work (`--resume … --fork-session` for
  Claude Code, `codex fork` for Codex), which is what makes it safe to offer for a session that
  is still running: forking mints a new id and leaves the original alone, where resuming would
  put two writers on one transcript. Claude Code records nothing linking the copy to its
  original and the pane says so; Codex writes `forked_from_id` into the new session's log.
- **Mouse bindings.** Middle and extra mouse buttons can cycle the session list or send a
  keystroke, through a `CGEventTap` whose mask is two event types wide.
- **Menu bar.** An accessory app with a per-account popover, and a template glyph that fills
  while anything is working and rings when a session wants attention, on a configurable ladder.
  Star one plan limit, in Usage or above an account's sessions, and its percentage sits beside
  the glyph in small type.
- **Settings** on `swift-support-kit`'s shared scaffold, with About and Help panes.
- **What's New**, a Settings pane generated from this file, with a dot in the menu bar popover
  while a release is unread.
- **Updates, off until you say otherwise.** Sparkle reads one file, `armada.mgcrea.io/appcast.xml`,
  only once automatic checks are on or Check Now is pressed, and sends no identifier with it. A
  one-time card in the main window asks.
- **A licence, and a 30-minute trial.** One key covers every 1.x release on every Mac you own and
  is verified offline, on the Mac. Without one Armada watches nothing and says so where the
  sessions would be; the trial runs everything, and is started by hand.
- **A supervisor for the fleet, off until you turn it on.** Settings ▸ Supervisor runs a read-only
  MCP server on 127.0.0.1 and starts a Claude Code session with it attached, so you can ask one
  session which of the others need you, what any of them is doing or last said, and how much plan
  is left. Five tools, none of which can change a session, start one or write anywhere. The session
  runs on your own plan, and its connection details never touch your Claude configuration.
- **A network claim you can check.** Armada reaches no network on its own apart from the opt-in
  update check, and listens on one socket, the supervisor's MCP endpoint, on 127.0.0.1 only.
  `SECURITY.md` says so, and `make audit` asserts it against the built app.

### Internal

- `make audit` asserts the built app reaches no network: every Mach-O swept for URL loading,
  DNS and TLS symbols, the sources for an internet address family, and the project for an
  entitlements file it does not have.
- `make icon` and `make icon-check` are real. The icon bundle, the web SVG and the three menu
  bar imagesets are all generated from `design/armada-mark.svg` and the three authored glyphs,
  and `icon-check` fails on a generated copy that has drifted.
- Licences: MIT at the root, and an Armada Source-Available License over `apps/apple/`.
- `make test` runs the `ArmadaMCP` package's suite against a fake fleet, the repo's first Swift
  tests, and CI runs it after the build.
- The release path: `make build-release` signs inside out, notarizes and staples, `make appcast`
  signs a one-item feed over the stapled zip, and a `release-app` CI job runs both from an
  `app-v*` tag.
- `armada.mgcrea.io` on Workers static assets, and the licence Worker at `api.armada.mgcrea.io`,
  which mints and emails a key when Stripe reports a sale and refuses any sale that is not
  Armada's.
