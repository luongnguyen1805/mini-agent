
# GUI

Platform-independent concept of the Mini Agent GUI. Each platform implements it with its native controls.

# Principles

- Standard platform UI, native controls
    + Exception: UI standard (Visual Style)
- No gradient
- No prompt, skill or MCP knowledge needed
    + Show packages, workflows and status only

# Layout

- Main window: Sidebar | Detail
- Sidebar
    + Search: filters the current tab's list
    + Package list: current tab's content
    + Tab bar at the bottom: Agents | Stores
        + Default: Agents
- Detail
    + Stores: package header, manual
    + Agents: native controls above a web page (status or manual)

# Tabs

- Agents: installed packages
    + Row: icon, name, and package ID when installed packages share the same display name
    + Empty: hint to get packages from Stores
- Stores: Registry packages
    + Sections: Local, luongnguyen1805.github.io/mini-agent
    + Row: icon, name, and package ID when entries in the same section share the same display name
    + Rows are identified by registry and package ID. The selected row determines the manual, version, and archive. Install and update state follows the package ID.
    + Registry unreadable: reason in that Registry's section
    + Empty Registry: message in that Registry's section
- No search match: "No Results" placeholder

# Selection

- Each tab keeps its own selection
- No selection: placeholder in Detail
- Removing a package clears its selection

# Detail

- Header
    + Icon (large)
    + "{name} {version}": Agents installed version, Stores Registry version
        + Unknown version (no package.toml): name only
    + Summary
    + Update, Stores only, before the primary action: only when an update is available
        + Disabled while the package runs
        + Updating: progress in place of the buttons
        + Failure: alert with the reason; installed package unchanged
    + Primary action, trailing
        + Not installed: Install
            + Installing: progress in place of the button
            + Failure: alert with the reason
        + Installed, in Stores: Open (switch to Agents, select the package)
        + Installed, in Agents: Remove
- Stores (installed or not)
    + Update note: tinted rounded rectangle, above the manual
        + "Version {version}" (Registry version), update-description below
        + Shown with an update-description or an available update; otherwise hidden
    + Transparent web page: package manual (Registry Index `manual`)
    + No manual: placeholder
- Agents (installed)
    + Top section: native controls, sized to their content
        + Header
        + Run controls
            + Runner: Claude Code | Codex; default Claude Code
            + Run (Run Again after a run)
                + Enabled only with required inputs, an available agent and no active run
            + While running
                + Button reads "Running", disabled
                + Stop beside it
                + Current step name after them
            + Errors below, in red
                + Last run's failure reason
                + Platform agent not installed
        + Folder Interface: one input/output form, no guidance text
            + INPUT row: "INPUT Folder: 2 files"; "INPUT" is a button that reveals the user INPUT folder
            + OUTPUT row: "OUTPUT Folder: 1 file"; "OUTPUT" is a button that reveals the user OUTPUT folder
            + File count: "No files", "1 file", "3 files"
            + No input files: where to add them
        + Text Editor Interface: one text editor, no guidance text
            + 3 lines high when short; grows with the text, then scrolls
            + Placeholder while empty
            + Run enabled only with non-blank text
        + Unknown interface: Run disabled, error that the package needs a newer Mini Agent
    + Bottom section: transparent web page, fills the remaining space
        + Status: package workspace "OUTPUT/workflow.html" while it exists
            + Workflow interaction and status
            + Checked every 3 seconds
            + Reloaded when its size or modification date, or the modification date of "OUTPUT/workflow.log", changes
        + Blank: on Run, on opening the tab or package until the first check, and while running until "OUTPUT/workflow.html" exists
        + Otherwise Manual: installed package "Manual.html"
        + Neither: placeholder
        + Page–App interaction: later, once specified

# Visual Style

- UI standard: followed unless there is a strong reason not to
- System fonts, semantic colors
- Light and dark appearance
- Text size
    + Default: 15 pt
    + Subtitle: 13 pt (summaries, current step, hints, errors)
    + Titles (package name, section titles): larger, for hierarchy
    + Links: platform metrics
- Error text: red
- No badges: run state as text ("Running" button)
- Package icon: solid-color rounded square with a symbol
- Card: plain background, hairline border
- Standard button: every action button (Install, Update, Open, Remove, Run, Stop, Package, Terminal)
    + Height at least 40 pt; width fits the label
    + Corner radius 5 pt
    + White text on #5588FF, both appearances
    + Destructive (Remove): red background
    + Disabled: dimmed
- Controls (tab bar, option selectors)
    + Height at least 40 pt
    + Corner radius 5 pt
    + Selected item: white text on #5588FF
    + Sidebar tab bar: transparent background for the bar and the unselected tab, with a 1 pt light gray outline
    + Segmented: segments edge to edge, light gray vertical separators, outer corners rounded only
    + Native control cannot meet the height: custom control, same behavior
- Minimum widths; dragging the divider cannot go below them
    + Sidebar: 300 pt (hiding the sidebar stays available)
    + Detail: 500 pt
    + Web page: 800 pt; scrolls horizontally in a narrower Detail

# Platform Adaptation

- Native equivalent of each element
    + Split view: Sidebar | Detail
    + Tab bar: segmented control or native tab bar
    + Search: platform search field
- Compact width: Sidebar list, Detail pushed on selection
- Platform-specific details: the platform's own spec section
