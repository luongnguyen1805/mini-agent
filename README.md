# Mini Agent

Mini Agent is a native macOS app for installing and running ready-to-use AI workflows. Each Agent Package includes its own instructions and settings. Choose Claude Code or Codex in the app and click **Run**.

## Try Doc Translator

You’ll need macOS 14 or later, Xcode to build the app, and a working Claude Code or Codex CLI.

From the repository root, publish the example to your local Registry, then build, install, and open Mini Agent.

```sh
bash "$PWD/Packages/publish.sh" "Doc Translator" --local
bash "$PWD/Source/macOS/install.sh" --open
```

1. Open **Stores**, select **Doc Translator**, and click **Install**.
2. Open **Agents**, select **Doc Translator**, and put a PDF, Word (`.docx`), Excel (`.xlsx`), or PowerPoint (`.pptx`) file in `~/Documents/Mini Agent/Doc Translator/INPUT/`.
3. Select your runner and click **Run**. The app shows per-file progress. Translated copies appear in `~/Documents/Mini Agent/Doc Translator/OUTPUT/` with English filenames.

## Repository layout

- [Source/macOS](Source/macOS) contains the SwiftUI app and its installer.
- [Packages](Packages) contains example workflows and shared launchers. The [Doc Translator plan](<Packages/Doc Translator/Plan.md>) defines what the runner does.
- [Source/Specs](Source/Specs) defines package structure, Registry behavior, and the app interface.

The app reads available packages from `~/Documents/Mini Agent Registry/mini-agent.toml`. The local publish command adds Doc Translator as `wing.doc-translator.local` and publishes its archive alongside the index. The hosted release uses `wing.doc-translator`, so both can be installed together. Republish older local entries to add their IDs.

## Publish to the hosted Registry

```sh
bash "$PWD/Packages/publish.sh" "Doc Translator" --registry
```

The script writes the package archive, optional manual, and updated index to `Registry/`. Set **Settings → Pages → Source** to **GitHub Actions**, then commit and push the Registry changes to the default branch. The workflow publishes `mini-agent.toml` at the Pages site root with absolute URLs for the hosted files.
