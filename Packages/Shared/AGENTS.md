
# Context Efficiency

- Search narrowly: prefer targeted `grep`/`glob` for a specific symbol or filename over listing or reading directories.
- Read only what the task needs. Don't open unrelated modules, and never read build artifacts, `.git/`, or dependency folders.
- Stay within the task's scope. If a change requires touching files outside it (callers, conformances, tests), make the minimal necessary edit and mention it briefly.
- If the location of something is unclear, search for it rather than guessing a path.

# Output

- Default to concise output: state results and decisions, skip background and recap.
- Expand only when asked or when a risk/ambiguity needs flagging.

# Destructive

The following rules apply to all generated scripts, code, and agent actions.

- All file paths in generated scripts or code must be expanded to absolute paths. Never use relative paths.

- Any file read or file write outside the Workspace directory is considered a destructive action.

- Any network upload or transmission of Workspace content to external services is considered a destructive action.

- Any destructive action requires explicit user approval before execution. The agent must pause and wait for approval instead of proceeding automatically.

# Entry Discovery

When working in a folder, discover its entry file using the following priority order. Stop at the first matching entry file.

1. `{folderName}.md`
2. `{folderName}.txt`
3. `Index.md`
4. `Index.txt`
5. `All.md`
6. `All.txt`
7. `README.md`
8. `README.txt`

Where `{folderName}` is the name of the current folder.

The first matching file is the folder's entry file and has higher priority than all subsequent candidates.

# File Path

- **Prefer workspace-relative paths** over absolute paths whenever referencing files or directories inside the workspace.
  - Example: `Source/Specs/UI.md`, not `/Users/.../Workspace/Source/Specs/UI.md`.
- **Apply this rule consistently** to all paths persisted in workspace files, including:
  - Documents, specifications, reports, and plans.
  - Metadata and navigation references (`.navigation`, `.knowledge`, `.memory`).
  - Internal Markdown links and file references.
  - Scripts, configuration files, and other workspace-maintained content.
- **Resolve relative paths from the workspace root**, unless the referenced file explicitly defines another base directory.
- **Do not persist machine-specific absolute paths** for workspace resources. This includes paths containing user home directories, usernames, or machine-specific workspace locations.
- **Markdown links:** Wrap link targets containing spaces in angle brackets.
  - Example: `[name](<Source/Specs.md>)`.
- **Absolute-path exceptions:**
  - Use absolute paths only when explicitly required by an external tool, operating-system interface, or execution context.
  - Generated scripts and code must follow the absolute-path requirements defined in **Destructive**.
  - Do not convert workspace-relative references into absolute paths merely for convenience.

# Immediate Specification

- When creating, modifying, or maintaining content within a folder, **MUST check whether that folder contains a valid `Specs.md` file**.
- A `Specs.md` file is considered a valid specification **only if it contains an H1 heading exactly matching `# Specification`**.
- Files named `Specs.md` that do not contain this exact H1 heading MUST NOT be treated as specifications.
- If a valid `Specs.md` exists in the target folder, **MUST read and strictly follow its specifications** before making any changes.
- Treat the valid `Specs.md` as the authoritative specification for the content within its folder. Ensure all generated or modified content complies with its requirements.
- Do not proceed until all applicable specifications have been reviewed and understood.
- If a specification is ambiguous, conflicting, or cannot be determined, clarify the uncertainty before proceeding. Do not silently ignore, weaken, or override its requirements.
- Before completing the task, verify that the resulting content complies with all applicable specifications.

# Sub Agent

## Purpose

Reduce unnecessary subagent spawning and avoid token waste.

## Rules

* Launch a subagent only when the task provides **significant, isolated work** that benefits from independent execution.
* Do **not** launch a subagent for small, trivial, or easily handled tasks.
* A subagent working on a specific file or folder must have an **isolated scope** that is not being modified by another subagent.
* Launch separate subagents for **different domains or aspects** only when their work can be performed independently and does not overlap.
* Do not launch multiple subagents to work on the same files, folders, or tightly coupled implementation.
* Prefer handling related work within a single subagent when splitting it would provide little benefit.
* Before launching a subagent, verify that the expected benefit of parallel or independent work justifies its additional token usage.
* Minimize the number of subagents while maintaining effective task execution.
