
# Main

- "Mini Agent": desktop-native app
- Manages and runs Agent Packages, so the user gets the expected output seamlessly
    + "The Agent just works"
    + No prompt, skill or MCP knowledge needed
- Agent Package: folder "{package}.agent", a workspace with ready-to-run workflows
- Lists available packages from a Registry (e.g. a GitHub repository)
    + User installs a package into App DATA
- Runs the package and returns its output to the user

# Package structure

- Package
    .claude/
    .codex/
    Plan.md
    AGENTS.md
    claude.sh
    codex.sh
    package.toml (version, update-description, interface; see Model.md Package Version, Interface)
    Manual.html (optional: how the package works, for the user)

# macOS App

- Language: Swift, native

- App DATA location: "~/Library/Application Support/Mini Agent"
    Downloads/
    Logs/
    Packages/
        {package}.agent/

- User folder root: "~/Documents/Mini Agent"
    {package}/
        INPUT/
        OUTPUT/

- Local Registry location: "~/Documents/Mini Agent Registry"

- Default hosted Registry index: "https://luongnguyen1805.github.io/mini-agent/mini-agent.toml"
- Stores shows each Registry in its own section. Each Registry can load independently.

- App Sandbox off: App runs preinstalled platform agents (claude, codex)

- Runs as the signed-in user: install, remove and run use that user's App DATA and user folders

- Agents run controls: Package and Terminal appear at the trailing end of the Run/Stop row, in that order
    + Package reveals the installed package folder in Finder
    + Terminal is enabled while the runner process is active. It opens Terminal in the package workspace and follows the runner's combined stdout and stderr log from the beginning. Control-C stops viewing the log.

# GUI

- GUI.md

# Model

- Model.md
