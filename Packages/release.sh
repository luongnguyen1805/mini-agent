#!/usr/bin/env bash
# Compose an Agent Package and release it.
#
# Usage: release.sh {package-name} --local|--github
#
#   {package-name}  Folder under Packages/ (e.g. "Doc Translator").
#   --local         Move the archive (and manual) to the local Registry
#                   (~/Documents/Mini Agent Registry/, or $MINI_AGENT_LOCAL_REGISTRY)
#                   and add or update its entry in the Registry index mini-agent.toml.
#   --github        Upload the archive (and manual) to a GitHub release (requires gh
#                   and MINI_AGENT_GITHUB_REPO=owner/name).
#
# The package is composed from Shared/ first, then the package folder on top
# (package files override shared ones). Repository metadata (.navigation,
# .knowledge, .memory), Claude Code's .cc-writes and .DS_Store are excluded.
# The result is archived as "{slug}.agent.zip" with the package files at the
# archive root (.claude/, claude.sh, codex.sh, AGENTS.md, Plan.md, ...).
#
# The package's package.toml gives `version` ("{Major}.{Minor}", required) and
# `update-description` (optional); both are copied into the Registry index entry.
#
# An optional Manual.html in the composed package stays in the archive and is
# also published beside it as "{slug}.html", the Registry index `manual`, so the
# App can show it before install. Its <meta name="description"> fills the index
# description when the entry has none yet.
set -euo pipefail

PACKAGES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
SHARED_DIR="${PACKAGES_DIR}/Shared"
LOCAL_REGISTRY_DIR="${MINI_AGENT_LOCAL_REGISTRY:-${HOME}/Documents/Mini Agent Registry}"
INDEX_NAME="mini-agent.toml"

usage() {
    echo "Usage: $(basename "$0") {package-name} --local|--github" >&2
    exit 1
}

fail() {
    echo "Error: $*" >&2
    exit 1
}

[[ $# -eq 2 ]] || usage

PACKAGE_NAME="$1"
RELEASE_MODE="$2"

case "$RELEASE_MODE" in
    --local|--github) ;;
    *) usage ;;
esac

if [[ -z "$PACKAGE_NAME" || "$PACKAGE_NAME" == *"/"* || "$PACKAGE_NAME" == .* || "$PACKAGE_NAME" == "Shared" ]]; then
    fail "invalid package name: '${PACKAGE_NAME}'"
fi

PACKAGE_DIR="${PACKAGES_DIR}/${PACKAGE_NAME}"
[[ -d "$PACKAGE_DIR" ]] || fail "package not found: ${PACKAGE_DIR}"
[[ -d "$SHARED_DIR" ]] || fail "shared folder not found: ${SHARED_DIR}"
[[ -f "${PACKAGE_DIR}/Plan.md" ]] || fail "package has no Plan.md: ${PACKAGE_DIR}"

# "Doc Translator" -> "doc-translator"; used for archive and release tag names.
SLUG="$(printf '%s' "$PACKAGE_NAME" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//')"
[[ -n "$SLUG" ]] || fail "cannot derive a slug from '${PACKAGE_NAME}'"

ARCHIVE_NAME="${SLUG}.agent.zip"
MANUAL_NAME="${SLUG}.html"

STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/mini-agent-release.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT

BUNDLE_DIR="${STAGE_DIR}/${PACKAGE_NAME}.agent"
ARCHIVE_PATH="${STAGE_DIR}/${ARCHIVE_NAME}"
MANUAL_PATH="${STAGE_DIR}/${MANUAL_NAME}"

# Compose: Shared/ first, then the package on top.
RSYNC_EXCLUDES=(
    --exclude ".DS_Store"
    --exclude ".navigation/"
    --exclude ".knowledge/"
    --exclude ".memory/"
    --exclude ".cc-writes/"
)
mkdir -p "$BUNDLE_DIR"
rsync -a "${RSYNC_EXCLUDES[@]}" "${SHARED_DIR}/" "${BUNDLE_DIR}/"
rsync -a "${RSYNC_EXCLUDES[@]}" "${PACKAGE_DIR}/" "${BUNDLE_DIR}/"

for runner in claude.sh codex.sh; do
    [[ -f "${BUNDLE_DIR}/${runner}" ]] || fail "composed package is missing ${runner}"
done
# Every shell script in the package is executable; ditto keeps the mode in the archive.
find "$BUNDLE_DIR" -type f -name '*.sh' -exec chmod 755 {} +
[[ -f "${BUNDLE_DIR}/AGENTS.md" ]] || fail "composed package is missing AGENTS.md"
[[ -f "${BUNDLE_DIR}/.claude/settings.json" ]] || fail "composed package is missing .claude/settings.json"

# Version and update description from package.toml (top-level `key = "value"` lines).
MANIFEST_PATH="${BUNDLE_DIR}/package.toml"
[[ -f "$MANIFEST_PATH" ]] || fail "composed package is missing package.toml"
PACKAGE_VERSION="$(sed -n -E 's/^[[:space:]]*version[[:space:]]*=[[:space:]]*"([^"]*)".*/\1/p' "$MANIFEST_PATH" | head -n 1 || true)"
[[ "$PACKAGE_VERSION" =~ ^[0-9]+\.[0-9]+$ ]] || fail "package.toml needs version = \"{Major}.{Minor}\" (found '${PACKAGE_VERSION}')"
UPDATE_LINE="$(grep -m 1 -E '^[[:space:]]*update-description[[:space:]]*=' "$MANIFEST_PATH" || true)"
UPDATE_TEXT="$(printf '%s' "$UPDATE_LINE" | sed -n -E 's/^[^=]*=[[:space:]]*"(.*)"[[:space:]]*(#.*)?$/\1/p')"
echo "Version: ${PACKAGE_VERSION}"

# Without --keepParent, ditto stores the folder's contents at the archive root.
ditto -c -k --norsrc --noextattr --noacl --noqtn "$BUNDLE_DIR" "$ARCHIVE_PATH"
echo "Composed ${PACKAGE_NAME} -> ${ARCHIVE_NAME}"

HAS_MANUAL=false
MANUAL_DESCRIPTION=""
if [[ -f "${BUNDLE_DIR}/Manual.html" ]]; then
    HAS_MANUAL=true
    cp "${BUNDLE_DIR}/Manual.html" "$MANUAL_PATH"
    MANUAL_DESCRIPTION="$(sed -n 's/.*<meta name="description" content="\([^"]*\)".*/\1/p' "$MANUAL_PATH" | head -n 1 || true)"
    echo "Manual: Manual.html -> ${MANUAL_NAME}"
fi

# Escape a value for a TOML basic string.
toml_string() {
    printf '"%s"' "$(printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g')"
}

# Add or replace this package's [[package]] entry in the local Registry index.
# An existing description is kept; an existing manual is kept unless this
# release publishes one.
update_local_index() {
    local index="${LOCAL_REGISTRY_DIR}/${INDEX_NAME}"
    local kept="${STAGE_DIR}/index.kept"
    local previous="${STAGE_DIR}/index.previous"
    local name_line description_line manual_line

    name_line="name = $(toml_string "$PACKAGE_NAME")"
    : > "$kept"
    : > "$previous"

    if [[ -f "$index" ]]; then
        # Split the index into the entry for this package and everything else.
        awk -v target="$name_line" -v kept="$kept" -v previous="$previous" '
            function flush() {
                if (block != "") printf "%s", block > (hit ? previous : kept)
                block = ""
                hit = 0
            }
            /^[[:space:]]*\[\[package\]\][[:space:]]*$/ { flush(); in_entry = 1; block = $0 "\n"; next }
            /^[[:space:]]*\[/ { flush(); in_entry = 0 }
            {
                if (in_entry) {
                    block = block $0 "\n"
                    line = $0
                    gsub(/^[[:space:]]+|[[:space:]]+$/, "", line)
                    if (line == target) hit = 1
                } else {
                    print > kept
                }
            }
            END { flush() }
        ' "$index"
    fi

    description_line="$(grep -m 1 -E '^[[:space:]]*description[[:space:]]*=' "$previous" || true)"
    manual_line="$(grep -m 1 -E '^[[:space:]]*manual[[:space:]]*=' "$previous" || true)"
    if [[ -z "$description_line" || "$description_line" =~ ^[[:space:]]*description[[:space:]]*=[[:space:]]*\"\"[[:space:]]*$ ]]; then
        description_line="description = $(toml_string "$MANUAL_DESCRIPTION")"
        if [[ -z "$MANUAL_DESCRIPTION" ]]; then
            echo "Note: set the description of '${PACKAGE_NAME}' in ${index}"
        fi
    fi
    if [[ "$HAS_MANUAL" == true ]]; then
        manual_line="manual = $(toml_string "$MANUAL_NAME")"
    fi

    {
        # Drop trailing blank lines of the kept part, then separate entries with one blank line.
        awk '{ lines[NR] = $0 } END { n = NR; while (n > 0 && lines[n] ~ /^[[:space:]]*$/) n--; for (i = 1; i <= n; i++) print lines[i] }' "$kept"
        if grep -q '[^[:space:]]' "$kept"; then
            echo
        fi
        echo "[[package]]"
        echo "$name_line"
        echo "${description_line#"${description_line%%[![:space:]]*}"}"
        echo "version = $(toml_string "$PACKAGE_VERSION")"
        if [[ -n "$UPDATE_LINE" ]]; then
            echo "${UPDATE_LINE#"${UPDATE_LINE%%[![:space:]]*}"}"
        fi
        echo "release-archive = $(toml_string "$ARCHIVE_NAME")"
        if [[ -n "$manual_line" ]]; then
            echo "${manual_line#"${manual_line%%[![:space:]]*}"}"
        fi
    } > "${STAGE_DIR}/${INDEX_NAME}"

    mv -f "${STAGE_DIR}/${INDEX_NAME}" "$index"
    echo "Updated Registry index: ${index}"
}

release_local() {
    mkdir -p "$LOCAL_REGISTRY_DIR"
    mv -f "$ARCHIVE_PATH" "${LOCAL_REGISTRY_DIR}/${ARCHIVE_NAME}"
    echo "Released locally: ${LOCAL_REGISTRY_DIR}/${ARCHIVE_NAME}"
    if [[ "$HAS_MANUAL" == true ]]; then
        mv -f "$MANUAL_PATH" "${LOCAL_REGISTRY_DIR}/${MANUAL_NAME}"
        echo "Released manual: ${LOCAL_REGISTRY_DIR}/${MANUAL_NAME}"
    fi
    update_local_index
}

release_github() {
    command -v gh >/dev/null 2>&1 || fail "gh (GitHub CLI) is not installed"
    local repo="${MINI_AGENT_GITHUB_REPO:-}"
    [[ -n "$repo" ]] || fail "set MINI_AGENT_GITHUB_REPO=owner/name"

    local tag="$SLUG"
    local notes="Mini Agent package: ${PACKAGE_NAME}
Version: ${PACKAGE_VERSION}"
    if [[ -n "$UPDATE_TEXT" ]]; then
        notes="${notes}

${UPDATE_TEXT}"
    fi
    if gh release view "$tag" --repo "$repo" >/dev/null 2>&1; then
        gh release edit "$tag" --repo "$repo" --notes "$notes"
    else
        gh release create "$tag" --repo "$repo" --title "$PACKAGE_NAME" --notes "$notes"
    fi
    gh release upload "$tag" "$ARCHIVE_PATH" --repo "$repo" --clobber
    echo "Released to GitHub: https://github.com/${repo}/releases/download/${tag}/${ARCHIVE_NAME}"
    if [[ "$HAS_MANUAL" == true ]]; then
        gh release upload "$tag" "$MANUAL_PATH" --repo "$repo" --clobber
        echo "Released manual: https://github.com/${repo}/releases/download/${tag}/${MANUAL_NAME}"
    fi
}

case "$RELEASE_MODE" in
    --local) release_local ;;
    --github) release_github ;;
esac
