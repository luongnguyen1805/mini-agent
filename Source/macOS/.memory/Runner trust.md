# Runner trust

- Before each launch, the app saves trust for the installed package workspace (`Source/Specs/Model.md` Agent Runtime). If saving fails, the run fails with the error.
- Codex: `RunnerProcess.trustCodexWorkspace` sets `projects."<workspace>".trust_level = "trusted"` through `codex app-server` `config/value/write`, which preserves the TOML.
- Claude Code: `RunnerProcess.trustClaudeWorkspace` sets `projects["<workspace>"].hasTrustDialogAccepted = true` in `$CLAUDE_CONFIG_DIR/.claude.json` or `~/.claude.json`. The CLI has no config writer (2.1.327: no `config` command), so the app edits the JSON directly. It skips the write when the folder is already trusted, keeps file permissions, follows a symlinked config, and replaces the file by atomic rename. Risks: the format is undocumented, and a concurrently running Claude session can overwrite the change or lose its own.
- Claude Code skips the trust dialog anyway in non-interactive mode (`-p`, or stdout not a terminal). App runs redirect output to a log file, so saved trust mainly matters for terminal use of the workspace. `Packages/Shared/claude.sh` is intentionally left piping the prompt without `-p`.
