# Model

Platform-independent concept of how Mini Agent runs an Agent Package. Each platform implements it natively.

# Flow

1. Display the Package Interface
2. Receive Inputs (files, data)
3. Organize Inputs into the Package workspace
4. Run the Package
5. Package reports completion
6. Return Outputs to the user through the Interface paths

# Entities

- Registry
    + Source of available packages
        + Local: a folder
        + Remote: an HTTP or HTTPS index, such as one hosted on GitHub Pages
    + Index: see Registry Index
- Package
    + Folder "{package}.agent": workspace with ready-to-run workflows
    + Structure: Package structure (Specs.md)
    + Distributed as an archive of that folder
    + Declares its Interface and Workflows
    + Version: see Package Version
    + State: available (Registry), installed (App DATA)
- Interface
    + Contract between App and Package
    + Kind: Folder (see Folder Interface), Text Editor (see Text Editor Interface); more later
    + Declared in package.toml `interface`
        + "folder": Folder Interface; default when missing
        + "text-editor": Text Editor Interface
        + Unknown value: Run not allowed, App tells the user
    + Inputs, Outputs
- Input
    + Name, description
    + Kind: file, folder, text, data
    + Required or optional
- Output
    + Name, description
    + Path, relative to the Package workspace
- Workflow
    + Name, summary
    + Ordered steps
- Run
    + One execution of a Workflow
    + User-given Inputs
    + Run state, step status
    + Produced Outputs

# Package Version

- Format: "{Major}.{Minor}", non-negative integers (e.g. "1.0", "2.13")
- Order: Major first, then Minor, compared as numbers ("1.10" newer than "1.9")
- update-description: what changed in this version, one short paragraph (optional)
- Package file "package.toml" at the package root: source of both
    + Installed version: read from the installed package's package.toml

```toml
version = "1.1"
update-description = "Keep table layout in translated xlsx files"
interface = "folder"
```

# Registry Index

- File "mini-agent.toml" at the Registry root
- One `[[package]]` table per package
    + name: package name (folder name without ".agent")
    + description: one-line summary
    + version: package version (required), from the package's package.toml
    + update-description (optional): from the package's package.toml
    + release-archive: package archive location
        + Local Registry: path relative to the Registry root
        + Remote Registry: URL
    + manual (optional): HTML page on how the package works, shown before install
        + Location: same rules as release-archive
        + Published beside the archive from the package's Manual.html as "{slug}.html"; the archive keeps its own copy
        + Self-contained: inline CSS, no scripts or external resources, light and dark appearance
- Example

```toml
[[package]]
name = "Doc Translator"
description = "Translate pdf, docx, xlsx and pptx files to English"
version = "1.1"
update-description = "Keep table layout in translated xlsx files"
release-archive = "doc-translator.agent.zip"
manual = "doc-translator.html"
```

# Install

- From an archive only, never a plain folder
    + Formats: zip (.zip), Apple Archive (.aar)
    + Package files at the archive root: .claude/, claude.sh, codex.sh, AGENTS.md, Plan.md, ...
- Steps
    1. Copy (Local Registry) or download (Remote Registry) the archive to App DATA: Downloads/
    2. Extract into App DATA: Packages/{package}.agent/ ({package}: Registry Index name)
    3. Delete the archive from Downloads/
- Invalid archive (unknown format; no claude.sh, codex.sh, AGENTS.md or package.toml with a valid version at its root): install fails, nothing kept
- Reinstall: replaces the package folder
- Update
    + Available: Registry version newer than the installed version, or installed version unknown (no valid package.toml)
    + Reinstall from the Registry archive
    + Not during an active run of the package
- Remove: deletes the package folder and its run log
- User folders are never touched by install, reinstall or remove

# Folder Interface

First Interface kind: the user exchanges files with the Package through a user folder.

- User folder: "{User folder root}/{package}/" (root per platform, see Specs.md)
    + INPUT/: files to process, put by the user
    + OUTPUT/: produced files, returned by App
- Package workspace
    + INPUT/: files given to the Package
    + OUTPUT/: files produced by the Package
    + OUTPUT/workflow.html: workflow interaction and status page, written by the Package
        + Shown by App, reloaded when it changes
        + Not an Output
    + OUTPUT/workflow.log: workflow status, reported by the Package to App
        + Internal: never shown, not an Output

```text
DATETIME: {yyyy-MM-dd HH:mm:ss}
STATUS: Success/Fail
```

- Inputs: all non-hidden files in user INPUT/
    + Run allowed only with at least one file
    + User INPUT/ files stay unchanged; files added after Start wait for the next run
- Outputs: all files in Package OUTPUT/ after the run, except workflow.html and workflow.log
- Run steps (tracked by App)
    1. Prepare Input
        + Empty Package INPUT/ and OUTPUT/
        + Copy user INPUT/ files into Package INPUT/
    2. Run Agent
        + Start the runner, wait for it to exit
        + Poll OUTPUT/workflow.html while running
        + Read OUTPUT/workflow.log after exit
    3. Return Output
        + Copy Package OUTPUT/ files into user OUTPUT/
        + Name clash: keep both, numeric suffix on the new file ("report 2.docx")
- Result
    + Completed: runner exit code 0, workflow.log STATUS Success, at least one Output
    + Otherwise Failed, with the reason (exit code, reported STATUS, no Output); user OUTPUT/ unchanged

# Text Editor Interface

The user types text for the Package; the Package receives it as a dated text file.

- Input: text entered by the user in the App
    + Run allowed only with non-blank text
    + Text stays in the editor after Run; changes after Start wait for the next run
- Package workspace
    + INPUT/{yyyy-MM-dd}.txt: the entered text, UTF-8; date of Start, local time
    + OUTPUT/, OUTPUT/workflow.html, OUTPUT/workflow.log: as in Folder Interface
- Outputs: as in Folder Interface, optional (the Package may only act, e.g. send a mail)
    + User folder: "{User folder root}/{package}/OUTPUT/", created only when there are Outputs
- Run steps (tracked by App)
    1. Prepare Input
        + Empty Package INPUT/ and OUTPUT/
        + Write the text to Package INPUT/{yyyy-MM-dd}.txt
    2. Run Agent: as in Folder Interface
    3. Return Output: as in Folder Interface; nothing to copy without Outputs
- Result
    + Completed: runner exit code 0, workflow.log STATUS Success
    + Otherwise Failed, with the reason (exit code, reported STATUS)

# Agent Runtime

- Platform agents: claude (claude.sh), codex (codex.sh)
    + Preinstalled by the user; App never installs or bundles them
    + Sign-in and credentials stay with the platform agent; App never handles them
- Availability checked before a run, through a login shell
    + Missing: Run not allowed, App tells the user
- Runner: the selected platform agent, run in the Package workspace
    + Claude Code: bash runs the package's `claude.sh -p` by its absolute path
    + Codex: `codex exec` with the package workflow prompt; `codex.sh` is the terminal launcher
    + Started from a login shell, so the agent is found on the user's PATH
    + Own process group
    + Output (stdout, stderr) saved to App DATA: Logs/{package}.log, replaced each run
- Workspace trust: saved before each launch in the selected agent's user config (Codex config, Claude Code config)
    + Other settings unchanged
    + Save failure: the run reports the error

# Run Lifecycle

- Display Interface
    + Inputs of the selected workflow
    + Run allowed only with required Inputs given
- Receive Input
    + Files and folders: picked or dropped by the user
    + Text and data: entered by the user
- Organize Input
    + Copy Inputs into the Package workspace
    + Original user files unchanged
- Run
    + Start the selected platform agent's runner
    + One active run per Package (shared workspace)
    + Stop
        + Ends the runner and all its descendants, including those in other process groups
        + Terminate, then force-kill after 2 seconds
        + Run becomes Failed
- Notify
    + Package reports progress and completion as its Interface kind defines
    + Result: Completed or Failed
- Return Output
    + Resolve Interface Output paths in the Package workspace
    + Present Outputs to the user (open, reveal, save)
    + Missing Output: Failed

# States

- Run state
    + Not Run
    + Running
    + Completed
    + Failed
- Step status
    + Pending
    + Running
    + Completed
    + Failed
- Run state derives from step status
    + Any step Failed: Failed
    + Any step Running: Running
    + All steps Completed: Completed
    + Otherwise: Not Run
