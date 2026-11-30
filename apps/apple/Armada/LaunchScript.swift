import Foundation

/// The parts of a session's startup script that are only text, apart from `NewSession`, which
/// also needs AppKit to hand the script to a terminal — so `make unit` can check them.
nonisolated enum LaunchScript {
  /// A value as a single-quoted shell word, with any quote of its own escaped.
  ///
  /// Single quotes rather than double: inside them the shell expands nothing, so a folder named
  /// `$HOME` or `a(b)` is a folder and not an expansion. The one character that needs care is
  /// the quote itself, which is closed, escaped and reopened — the standard `'\''` dance.
  static func quoted(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }

  /// An opening message, read from its file rather than written into the script.
  ///
  /// **Never in the script's text.** The message comes from an agent, through
  /// `armada_start_session`, and a script is the one place where a mistake in quoting runs as a
  /// command. So the message is written to a 0600 file beside the script, read into a variable
  /// by zsh's `$(<file)`, and the file is removed before the agent starts. `"$prompt"` then
  /// reaches the command line as exactly one word: the shell does not split, glob or expand what
  /// a parameter expansion produces inside double quotes.
  static func promptLines(file: String) -> (setup: [String], argument: String) {
    (["prompt=\"$(<\(quoted(file)))\"", "rm -f \(quoted(file))"], "\"$prompt\"")
  }

  /// The lines that decide which sign-in a Claude Code session is billed through. See
  /// `ClaudeBilling`.
  ///
  /// After the account line, so they apply to the folder that line chose, and after the
  /// person's `.zshrc`, which has already run: `unset` is what takes a session off a profile
  /// their shell exports. The profile name is quoted like every other value, though
  /// `ConsoleProfiles.isValidName` already keeps it to characters that need none.
  ///
  /// **A Console launch checks the sign-in before it starts.** A profile that gives no
  /// credential does not stop Claude Code: it falls back to the account's own login without a
  /// word (measured 2026-11-30 on 2.1.332, `ANTHROPIC_PROFILE=nosuchprofile` read `claude.ai`
  /// from `auth status`). The person picked Console because the plan was spent, and a session
  /// that quietly runs on the plan anyway, marked Console in Armada, is the one outcome worse than
  /// not starting. So the script asks `auth status`, local and about a fifth of a second, and
  /// stops on anything but `oauth_token`, which is how a profile's sign-in reads.
  static func billingLines(_ billing: ClaudeBilling, binary: String) -> [String] {
    switch billing {
    case .account:
      return ["unset ANTHROPIC_PROFILE"]
    case .console(let profile):
      return [
        "export ANTHROPIC_PROFILE=\(quoted(profile))",
        "if ! \(quoted(binary)) auth status --json 2>/dev/null"
          + " | grep -q '\"authMethod\": *\"oauth_token\"'; then",
        "  echo \"The Console profile \(profile) gives Claude Code no sign-in, so this session would run on the plan instead. Nothing was started.\"",
        "  echo \"Sign in to it with: claude auth login --console\"",
        "  echo -n \"Press return to close this window… \"",
        "  read -r",
        "  exit 1",
        "fi",
      ]
    }
  }

  /// What follows the agent on the script's last line: a failure is held on screen until a
  /// keystroke, so a CLI that dies at startup leaves its message behind rather than a window
  /// that closes on it.
  ///
  /// `read -r` with no variable is zsh reading into REPLY, which is all this needs: the
  /// keystroke is the point, not what was typed.
  ///
  /// `rc`, never `status`: zsh keeps `$status` as a read-only alias of `$?`, so assigning it
  /// kills the script on that line, with exit 1 after a clean run and before the message.
  static func exitLines(command: String) -> [String] {
    [
      "rc=$?",
      "if [[ $rc -ne 0 ]]; then",
      "  echo \"\"",
      "  echo \"\(command) exited with status $rc.\"",
      "  echo -n \"Press return to close this window… \"",
      "  read -r",
      "fi",
    ]
  }
}
