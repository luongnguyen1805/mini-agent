#!/usr/bin/env bash
set -euo pipefail

WORKDIR="$(pwd -P)"
PLAN_PATH="${WORKDIR}/Plan.md"
# Bash is not pre-approved: sandboxed commands are auto-allowed by the project
# settings, and commands outside the sandbox must not bypass permission checks.
# Edit is pre-approved only inside the working directory.
COMMAND=(claude --permission-mode auto --allowedTools "Read,Edit(./**)")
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
    echo "$PROMPT" | exec "${COMMAND[@]}"
else
    exec "${COMMAND[@]}"
fi
