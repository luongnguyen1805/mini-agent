#!/usr/bin/env bash
set -euo pipefail

WORKDIR="$(pwd -P)"
PLAN_PATH="${WORKDIR}/Plan.md"
COMMAND=(codex --sandbox workspace-write --ask-for-approval never)
PROMPT=""

if [[ ! -f "$PLAN_PATH" ]]; then
    echo "No Plan.md"
    exit 1
fi

if [[ "${1:-}" == "-p" ]]; then
    PROMPT="Follow instructions in Plan.md and AGENTS.md."
elif [[ $# -ne 0 ]]; then
    echo "No Plan.md"
    exit 1
fi

cd "$WORKDIR"
if [[ -n "$PROMPT" ]]; then
    exec "${COMMAND[@]}" "$PROMPT"
else
    exec "${COMMAND[@]}"
fi
