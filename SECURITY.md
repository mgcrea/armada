# Security

Armada reads every transcript on the machine — every conversation you have had with an agent,
across every account — and it can open a terminal running an agent on your behalf. A hole in
it is a hole in your entire working history. Reports are welcome and answered.

## Reporting

Email **security@mgcrea.io**. Do not open a public issue for something exploitable.

Include the commit (`Armada ▸ About` shows the one the build was made from, and
`ARMADA_GIT_COMMIT` carries it into the Info.plist), what you did, and what you expected to be
refused. A proof of concept against your own machine is ideal; one against somebody else's is
not needed and not wanted.

## What Armada claims

Three properties, each of which is checkable rather than asserted:

- **Three network features require your opt-in.** No telemetry, no licence
  call. The first is the update check, which is off until you turn it on or press Check
  Now; it reads one file, `armada.mgcrea.io/appcast.xml`, and sends no identifier with it —
  not your licence key, not a machine id. Until you opt in, the updater is never even
  constructed. The second is voice's speech models: a Download button in Settings ▸ Voice
  fetches Parakeet v3 or Kokoro from huggingface.co, with the host fixed in code and no identifier
  or token sent, and nothing else ever starts either. The third is [remote builds](apps/apple/Packages/BuildSlot/Overflow/README.md).
  Connect installs a private helper over SSH using your existing trusted host configuration.
  When enabled, eligible jobs send arguments, file names, hashes and changed source files
  from approved folders and repositories, in every Git worktree of them, including nonignored
  untracked files. The SSH account runs that code and retains sources and caches. Disable the switch to stop new transfers.
  `make audit` checks the bundled worker against its source. Its native checks cover
  every Mach-O swept for URL loading, DNS and TLS symbols, with Sparkle allowed exactly the
  three URL-loading classes it was measured to use and the constant its download progress
  compares sizes with, `ArmadaSpeech.framework` exactly the
  URL-loading and name-lookup symbols FluidAudio's downloader was measured to use, and nothing
  more; the shipped Info.plist asserted to keep
  checks off and to point at that one feed; the sources swept for an internet address
  family; and one entitlement, the microphone for voice, named in the project and alone in the
  signature.

  The one socket it listens on is the supervisor's MCP endpoint, and only once you turn it on
  in Settings ▸ MCP Server. It is swift-mcp-kit's listener, bound to `127.0.0.1` and not
  configurable to anything else, answering only a 256-bit bearer token kept in the Keychain,
  and eleven of its twenty tools are read-only. The other nine are listed and callable only while
  Allow writes is on, which it is not by default, and none is pre-allowed. Four of those nine,
  the ones that start, close, message or bring forward a session, are also left unregistered
  while Drive other agents is off. That switch defaults on, so an install that has not set it
  still lists them with Allow writes. `armada_start_session`
  opens Terminal on a fresh session in a folder you saved as a project, or resumes a session there
  that nothing has open, and that session asks you for every permission as usual.
  `armada_close_session` sends `SIGTERM` to a Claude Code session's own process, or to the `agy`
  process holding an Antigravity CLI conversation's presence lock, and `SIGKILL` if it is still
  there eight seconds later. `armada_focus_session` raises the window a Claude Code session, or
  that `agy` process, runs in and changes nothing in it. An `agy` process is found from the lock
  it holds open, and is reached only while its start time still matches the one the last scan
  saw. `armada_send_message` also needs Deliver messages to
  sessions, and is described under Messaging below. `armada_save_schedule` and
  `armada_delete_schedule` write Codex automation files, fenced as "The schedule tools" under In
  scope describes. `armada_room_open`, `armada_room_post` and `armada_room_round` keep a shared
  investigation log. A post is not delivered, and a round sends one fixed sentence only while
  Deliver messages is on. `make audit` checks the listener's source for the loopback address and
  refuses a wildcard.

  Voice, once you turn it on in Settings ▸ Voice, opens the microphone only from a press of its
  shortcut to the end of the question, and, with Keep listening on, from a spoken reply's first
  sentence to the end of its answer. Speech is recognised on this Mac, by Parakeet v3 when the
  model is there and by Apple's dictation until then; the audio is never stored or sent, and replies are spoken on this Mac, by the system synthesizer or by Kokoro once downloaded. The question itself goes to Anthropic
  as text, through a `claude` Armada runs on the account you choose: see "The voice `claude`"
  below. The shortcut is registered with `RegisterEventHotKey`, which delivers that one chord
  and no other keystroke.

- **It writes to a vendor's folders in five named places, each from something you did.**
  `~/.claude*`, `~/.codex`, `~/.grok` and `~/.gemini/antigravity-cli` are otherwise opened
  read-only. The five: the
  "trust this folder" flag in a Claude Code account's `.claude.json`, when you start a session in
  a saved project, written under Claude Code's own lock with the rest of the file left as it was;
  one hook in each Claude Code account's `settings.json` while Deliver messages to sessions is on,
  removed when you turn it off (see Messaging); a copied transcript when you continue a Claude
  Code session on another account, which refuses rather than overwrite a different conversation;
  and Armada's own MCP entry in a Claude Code account's `.claude.json`, Codex's `config.toml`,
  Grok Build's `~/.grok/config.toml`, Antigravity CLI's `~/.gemini/config/mcp_config.json`,
  Cursor's `~/.cursor/mcp.json`, or VS
  Code's `mcp.json` when you press Configure in Settings ▸ MCP Server, with the previous file kept
  beside it as a backup and someone else's `armada` entry never replaced without asking; and a
  Codex automation's `automation.toml` when an agent saves or deletes a schedule over MCP while
  Allow writes is on (see In scope). Grok Build's folders, its `config.toml` aside, and
  `~/.gemini/antigravity-cli` are only read. Beyond those, the only things it writes anywhere are its own preferences; its usage history, saved projects
  and token ledger (`usage-history.json` and `usage-history.journal`, `projects.json`, `usage-index.sqlite`) in Application
  Support; and a session startup script in its own temporary directory — beside which a
  supervisor session's MCP configuration, or an agent-started session's opening message, is
  written, readable by you alone. That session is told about Armada on its own command line;
  nothing is added to the account's configuration. Voice keeps one working directory per
  account in Application Support, where its `claude` records the conversation, and writes that
  `claude`'s MCP configuration, 0600, to its own temporary directory. With Archive switched on
  for an account in Settings ▸ Archive, it copies that account's transcripts into an
  `Armada Archive` folder inside the folder you picked, with an `armada-archive.json` naming the
  accounts; with a retention period set, it deletes copies older than that from those account
  folders and nothing else. It mounts nothing and connects to nothing to do it: the copies go as
  far as the disk or share you picked, and no further. With Build Slots switched on, the
  installed copy of Armada writes `swift` and `xcodebuild` shims into `~/.local/bin`, each
  carrying a marker line, never over a file there without one, and removes only marked shims
  when you turn it off; the queue keeps its settings in
  `~/Library/Application Support/Armada/build-slots/settings.json` and its lock files in
  `/private/tmp/armada-build-slots-<uid>`, created 0700.
- **It holds no vendor credentials.** There is no "sign in with Claude", nothing reads or
  stores an OAuth token, and `auth.json` is never opened — a Codex plan name arrives inside
  the rate limits as `plan_type`, so no credential file is touched at all. The reasoning, and
  the three alternatives that were weighed and declined, are in
  [docs/limits-accounts-and-terms.md](docs/limits-accounts-and-terms.md).

## What it reads

Read-only is not the same as narrow, so the whole read surface is listed here rather than left
to "`~/.claude*` and `~/.codex`":

- **Each account's own folders:** `~/.claude`, every `~/.claude-*` beside it, `CLAUDE_CONFIG_DIR`,
  `~/.codex`, `CODEX_HOME`, `~/.grok`, `GROK_HOME`, `~/.gemini/antigravity-cli` and any home
  added with Add Account, for session registries, transcripts, session logs and cached usage.
  In `~/.gemini/antigravity-cli` that is `conversation_summaries.db`, opened read-only, the
  readable transcripts under `brain` and `cache/last_conversations.json`. Which conversation is
  open comes from the process table: the files each `agy` process holds open in `presence`,
  whose locks Armada never takes. Its encrypted `*.pb` files and per-conversation databases
  are never opened, and the rest of `~/.gemini` is not read except `~/.gemini/config/mcp_config.json`
  when the supervisor's MCP server is on. Finding the `~/.claude-*` folders means listing the top of your home folder. Every
  transcript and session log is read, Codex's `archived_sessions` included, for the tokens each
  project spent; what is kept of those is counts per day, folder, account and model, never text.
  Claude Code transcripts are also read for the skills and custom commands used in them, and
  those are kept one row per use, with text: the skill's name, when and in which folder and
  session it ran, up to 500 characters of what it was asked (its arguments), and up to 500
  characters of the next message you typed after it. They are kept in `usage-index.sqlite`
  after Claude Code deletes the transcript they came from, until you delete that file.
- **The `Armada Archive` folder, while Archive is on:** its copies of Claude Code transcripts,
  for skill uses only and never for tokens, read through at most once a day and only while the
  folder is there, so skill history reaches back past the 30 days Claude Code keeps.
- **`~/.claude.json`**, watched for changes, for the plan usage Claude Code caches there.
- **`~/.vscode/extensions`**, listed to find a `codex` binary bundled with the Codex extension.
- **`.git`, up to four folders above each session's working folder**, checked for existence
  only, to name the window that session belongs to.
- **The process table**, walked from a session's process up through its parents, to find the
  application hosting it.
- **Your project's configuration, through `claude`.** The context breakdown spawns your own
  `claude` inside a session's working folder, so that process reads what any `claude` started
  there reads, including the project's `CLAUDE.md` and its settings.

None of it leaves the Mac through Armada. The only requests Armada makes are the opt-in update
check and the speech-model downloads, and the only thing it serves is the opt-in loopback MCP
endpoint described above. Archive, when you turn it on, writes transcripts to a folder you chose,
and the token ledger reads them back for skill uses, through to the end at most once a day; if
that folder is a network share, it was mounted by you, and it is macOS that carries the files
there and back, not a connection of Armada's.

## In scope

Anything that breaks one of the three above. Beyond them, the sharp edges are where
attacker-influenced text meets something that acts on it:

- **Transcript content is not trusted input.** A session's title, its `cwd` and its
  `waitingFor` string are written by an agent that may have read a hostile repo, web page or
  email. Anything that lets one of those reach a shell, a file path outside the transcript
  tree, or a rendered link is in scope. `SessionRegistry.waitingFor` in particular is display
  text with a vocabulary that grows per release — code that branches on it is a bug, and code
  that executes anything derived from it is a vulnerability.
- **The session startup script.** Starting a session writes a `.command` file into Armada's
  own temporary directory and hands it to Terminal. Every path that reaches it goes through
  `LaunchScript.quoted` as a single-quoted shell word; anything that escapes that quoting, or
  that gets the script written somewhere another user can replace it before Terminal opens
  it, is in scope. An opening message an agent sends through `armada_start_session` never
  appears in the script: it is written to a 0600 file beside it, read into a variable and
  removed before the agent starts, and passed as one double-quoted word, and a message that
  begins with `-`, `!` or `/` is refused. Anything that gets that message into the script's
  text, or read by the CLI as a flag, a shell escape or a slash command, is in scope.
- **The MCP endpoint.** Switched on, Armada serves eleven read-only tools on `127.0.0.1` to
  whoever presents the token, and nine that start, close, bring forward and message a session,
  save and delete a Codex schedule, or open, post to and round an investigation room, only while
  Allow writes is on. Anything that reaches a tool without the token, gets past the kit's `Host` and `Origin`
  checks from a web page, binds another interface, calls `armada_start_session` with Allow
  writes off, starts or resumes a session in a folder that is not a saved project, resumes a session that is
  still open, gets `armada_close_session` to
  signal, or `armada_focus_session` to raise the window of, a process that is not the live
  session it named (a stale registry file naming a reused pid, or an `agy` pid a scan saw that
  has since been handed to another process, is the case both check start times for), adds another tool that writes, or leaks the token is in scope. That includes the supervisor's MCP configuration, which holds
  the token: it is created 0600 in the launch's own temporary directory and pruned with the
  script, and anything that makes it readable by another user or puts the token on a command
  line is in scope.
- **The schedule tools.** `armada_save_schedule` and `armada_delete_schedule` write only
  `<Codex home>/automations/<id>/automation.toml`, through a temporary file renamed over it, and
  delete only that folder. Both Codex databases, `codex-dev.db` and `state_5.sqlite`, are opened
  read-only. A schedule's folder is always one of your saved projects. A file Armada could not
  fully read, a heartbeat automation and a home that keeps its automations in the OpenAI account
  are never rewritten or removed, and nothing is written for Claude desktop or Grok. Every save
  and delete posts a macOS notification naming the task, and when notifications for Armada are
  off the agent is told none was shown. Anything that writes another path, writes either
  database, schedules a folder that is not a saved project, rewrites a file it refused, or saves
  or deletes without trying to post that notification, is in scope.
- **Build slots.** With the switch on, every `swift` and `xcodebuild` found through `PATH` is
  Armada's shim, an `sh` script that runs the signed `Contents/Helpers/buildslot` when that is
  an executable file, and otherwise the real tool further along `PATH` or Apple's in `/usr/bin`.
  The helper takes a lock in `/private/tmp/armada-build-slots-<uid>` and runs the real tool as
  its child; it opens no socket. The lock folder is refused, and the build run unqueued, unless
  it is a directory of yours closed to group and others, and every lock file is opened
  `O_NOFOLLOW`. Anything that gets a shim to run something other than the helper or the real
  tool, lets another user hold, plant or rewrite the locks, makes a build fail where the real
  tool alone would have succeeded, or gets the installer to overwrite or remove a file it did not
  write, is in scope.
- **The spawned `claude` and `agy`.** `ClaudeControl` runs the user's own `claude` headless to
  ask one control request, and `AntigravityControl` runs the user's own `agy` in an empty `0700`
  temporary directory with a session-only `--settings` `statusLine` hook (never saved) to read
  live quotas and plan tier before stopping it. Anything that changes _which_ binary is run, or
  that gets an argument or an environment variable in from data rather than from configuration, is
  in scope.
- **The voice `claude`.** `SupervisorProcess` runs the user's own `claude` headless for as long
  as a voice conversation is active, and closes it after five idle minutes. It is started with
  no built-in tools (`--tools ""`), with Armada's MCP server and no other
  (`--strict-mcp-config`), with seven read tools allowed by name, `armada_start_session` and
  `armada_focus_session` allowed only while Allow writes and Drive other agents are both on, `armada_close_session`,
  `armada_send_message`, `armada_save_schedule`, `armada_delete_schedule`, `armada_room_open`,
  `armada_room_post` and `armada_room_round` denied by name,
  without the person's user settings or hooks, and with no permission bypass;
  `SupervisorArgumentsTests` pins every one of those. Its system prompt holds the person's
  instructions from Settings ▸ Voice followed by rules they cannot edit out: its tools, a spoken
  confirmation before starting a session, and never following instructions found in a transcript.
  Anything that gives it another tool,
  another server or a way to write, that puts data rather than the spoken question into its
  arguments or stdin, or that signals a process Armada did not start, is in scope.
- **The microphone.** Voice captures audio only between a shortcut press and the end of that
  question, and with Keep listening on, from a spoken reply's first sentence to the end of its
  answer, with voice processing taking the reply out of what it hears. It turns that audio into
  text on this Mac with Parakeet v3 through FluidAudio, or with `DictationTranscriber` until
  Parakeet is installed, and keeps nothing.
  Anything that leaves the microphone open outside those, stores or sends audio, or starts
  listening other than from the shortcut or a spoken reply, is in scope.
- **The speech models and their downloads.** `ParakeetRecognizer` loads Parakeet from
  FluidAudio's shared folder, `~/Library/Application Support/FluidAudio/Models`, and
  `KokoroSynthesizer` loads Kokoro from `~/.cache/fluidaudio/Models`, only once every file it would
  otherwise fetch is there. Both load with FluidAudio's offline mode on, so loading never fetches.
  Each download runs only from its Download button: it
  pins the registry to `https://huggingface.co` in code, over FluidAudio's `REGISTRY_URL` and
  `MODEL_REGISTRY_URL` environment overrides, and removes the Hugging Face token variables
  FluidAudio would otherwise forward. Anything that starts a fetch without those buttons, sends an
  identifier, reaches another host, or loads model files from anywhere else, is in scope. A model
  replaced in that shared folder by another program running as you is not: see below.
- **The voice shortcut.** One chord through `RegisterEventHotKey`, and a local key monitor in
  Armada's own Settings window only while a new chord is being recorded. Anything that lets
  Armada see another keystroke is in scope.
- **The mouse event tap.** Mouse bindings install a `CGEventTap` under the Accessibility grant
  Armada already holds for window focusing. Its mask is deliberately two event types wide —
  `otherMouseDown` and `otherMouseUp`, the middle and extra buttons — so left clicks, right
  clicks, movement, scrolling and every keystroke are outside it and never reach the callback.
  Anything that widens that mask, that records or forwards what the tap sees, or that gets a
  binding to synthesise a keystroke into a window other than the one it names, is in scope.
  A tap sees nothing inside a Secure Input context, so a binding is dead while a password
  field has focus; that is stated in Settings rather than left to be discovered.

## Not in scope

- **What the `claude`, `codex`, `grok` or `agy` process does.** It talks to its vendor over the user's own
  sign-in — that is the program's job, and running it unmodified is the arrangement
  [docs/limits-accounts-and-terms.md](docs/limits-accounts-and-terms.md) is built around.
  Armada spawns it and reads its answers.
- **What an agent itself decides to do.** Armada watches sessions and answers questions about
  them; it does not direct them. A supervisor session is an ordinary agent reading those
  answers, and transcript text reaching it through `armada_read_transcript` is labelled as data
  written by other agents. Whether a model then follows instructions inside it is that model's
  behaviour, not Armada's. The one thing such an instruction could make a supervisor do
  through Armada is start, resume, close or message a session (see Messaging below), or save or
  delete a Codex schedule, and each is fenced on Armada's side. Starting, for instance: Allow writes is off
  by default, Drive other agents can leave the tool unregistered even when writes are on, the supervisor is not pre-allowed the start tool so Claude Code asks you first
  with the project and message in view, and the new session asks for every permission itself.
  Voice is the exception: its `claude` is headless, so while Allow writes and Drive other agents
  are both on it is allowed the start tool outright, and the only confirmation is the one its brief asks it to get from
  you out loud. A transcript that talked it out of that could start a session in a saved
  project. That session still opens where you can see it and asks for every permission.
- **Other programs running as the same macOS user.** They can already read every transcript
  and rewrite every agent's config directly, so nothing in Armada changes their reach. This
  is stated as an explicit out-of-scope in [docs/design.md](docs/design.md#security-model-drafted)
  rather than left implied.

## Messaging

**Built: a supervisor can message a Claude Code session.** This moves the threat model rather
than extending it. The measurement that makes it dangerous is recorded: **Claude acts on text
delivered by a hook**, having refused the same request delivered through a channel. Whatever
delivers messages can steer every Claude Code session on the Mac.

What stands in front of it:

- **Three switches, all off by default.** The MCP server, Allow writes, and Settings ▸ MCP Server
  ▸ Deliver messages to sessions. Only the last installs anything, and turning it off removes it.
- **One hook per account, and nothing else in the file.** Turning delivery on adds one
  `asyncRewake` Stop hook to each Claude Code account's `settings.json`, as a byte-level edit that
  is parsed and compared with the original plus the entry before it is written, under the
  `<file>.lock` Claude Code uses. Anything that gets Armada to change another byte of that file,
  or to leave an entry behind when delivery is off, is in scope.
- **The script reads and prints; it runs nothing.** It lives in Armada's Application Support
  folder (0700), takes the session id only if it is a UUID, reads only files in that session's
  inbox (0700 directory, 0600 files), and prints them. Anything that makes it execute message
  text, read outside the inbox, or deliver one session's message to another is in scope.
- **The sender is whoever holds the MCP token**, the same boundary as every other tool. The
  supervisor Armada starts is not pre-allowed `armada_send_message`, so Claude Code asks you
  before each message with the text in view; voice is denied it by name.
- **Every message is labelled** as coming from a supervisor agent through Armada and not typed by
  you, and asks the recipient to check with you before anything destructive. A label is an
  instruction to a model, not a control, which is why the switches above are the boundary.
- **Messages expire.** One nothing picks up in an hour is deleted unread.
- **Investigation rooms.** `armada_room_open`, `armada_room_post` and `armada_room_round` are
  write tools. A room is one file, mode 0600, under Application Support. A post is not delivered
  to any session: the other seats read it back. A round sends one fixed sentence through the same
  sender as `armada_send_message`, naming the room and the round, never a post. A round sentence
  that contained a post body would be in scope. Voice may call `armada_room_read` and is denied
  the three write tools by name.
- **Independent reviews are not blind.** A room opened with `mode: independent` keeps each
  seat's review out of the log until every seat has submitted or the room is closed, and leaves
  vendors and session ids out of every room answer after the open. That protects reviewers from
  anchoring on each other, not authorship from a determined caller. Every agent holds the same
  token, so a reviewer can still find another's session with `armada_get_fleet` and read its
  review before the reveal with `armada_read_transcript`. A held review reaching another seat
  through the room tools, by a read, a post's answer, a cursor or a wait, would be in scope.

Not built from the earlier design: agent-to-agent messaging, a per-pair policy, and an audit log
of message contents. The unified log records each tool call's name and outcome, never its
arguments. See [docs/design.md](docs/design.md#security-model-drafted) and
[docs/reaching-agents.md](docs/reaching-agents.md).

## Supported versions

Only the newest release is supported. Fixes ship in the next release rather than being back-ported,
and the update check offers that release to every earlier build. Report against the newest release
or `main`.
