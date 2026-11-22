# Registry

## Intended role

- This repository will be the first Mini Agent Registry (user decision, 2026-11-16).
- The repository-root `mini-agent.toml` will describe package information using `name`, `description`, and `release-archive`.
- The index file name is `mini-agent.toml` (singular; renamed from `mini-agents.toml` by user decision, 2026-11-17).
- `Packages/` contains simple package examples; see [package intent](<Packages/.knowledge/Package intent.md>).

## Current artifact

- Index structure (`[[package]]` tables) and install-from-archive rules are now specified in `Source/Specs/Model.md` (Registry Index, Install); the local Registry is `~/Documents/Mini Agent Registry` (2026-11-18).
- Package versions (2026-11-19): `version` (required) and `update-description` in each index entry, sourced from the package's `package.toml` (`Source/Specs/Model.md` Package Version).
- `mini-agent.toml` in this repository is still empty; no entries yet.
- This metadata records the user's intent; it does not replace authoritative specifications or establish an implemented registry.
