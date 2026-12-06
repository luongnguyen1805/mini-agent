#!/usr/bin/env bash
# Compose and publish an Agent Package.
#
# Usage: publish.sh {package-name} --local|--registry
#
#   {package-name}  Folder under Packages/ (e.g. "Doc Translator").
#   --local         Move the archive (and manual) to the local Registry
#                   (~/Documents/Mini Agent Registry/, or $MINI_AGENT_LOCAL_REGISTRY)
#                   and add or update its entry in the Registry index mini-agent.toml.
#   --registry      Publish the archive, optional manual, and index to the
#                   repository's Registry/ folder.
#
# The package is composed from Shared/ first, then the package folder on top
# (package files override shared ones). Repository metadata (.navigation,
# .knowledge, .memory), Claude Code's .cc-writes and .DS_Store are excluded.
# The result is archived as "{id}.agent.zip" with the package files at the
# archive root (.claude/, claude.sh, codex.sh, AGENTS.md, Plan.md, ...).
#
# package.toml supplies name, id, description, version and optional update-description.
# Local development builds use the manifest ID with ".local" appended.
#
# An optional Manual.html in the composed package stays in the archive and is
# also published beside it as "{id}.html", the Registry index `manual`, so the
# App can show it before install.
set -euo pipefail

PACKAGES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
SHARED_DIR="${PACKAGES_DIR}/Shared"
INDEX_NAME="mini-agent.toml"

usage() {
    echo "Usage: $(basename "$0") {package-name} --local|--registry" >&2
    exit 1
}

fail() {
    echo "Error: $*" >&2
    exit 1
}

[[ $# -eq 2 ]] || usage

PACKAGE_NAME="$1"
case "$2" in
    --local) REGISTRY_DIR="${MINI_AGENT_LOCAL_REGISTRY:-${HOME}/Documents/Mini Agent Registry}" ;;
    --registry) REGISTRY_DIR="${PACKAGES_DIR%/*}/Registry" ;;
    *) usage ;;
esac
if [[ "$REGISTRY_DIR" != /* ]]; then
    REGISTRY_DIR="${PWD}/${REGISTRY_DIR}"
fi

if [[ -z "$PACKAGE_NAME" || "$PACKAGE_NAME" == *"/"* || "$PACKAGE_NAME" == .* || "$PACKAGE_NAME" == "Shared" ]]; then
    fail "invalid package name: '${PACKAGE_NAME}'"
fi

PACKAGE_DIR="${PACKAGES_DIR}/${PACKAGE_NAME}"
[[ -d "$PACKAGE_DIR" ]] || fail "package not found: ${PACKAGE_DIR}"
[[ -d "$SHARED_DIR" ]] || fail "shared folder not found: ${SHARED_DIR}"
[[ -f "${PACKAGE_DIR}/Plan.md" ]] || fail "package has no Plan.md: ${PACKAGE_DIR}"

# Template manifests use top-level, double-quoted TOML strings.
MANIFEST_SOURCE="${PACKAGE_DIR}/package.toml"
[[ -f "$MANIFEST_SOURCE" ]] || fail "package is missing package.toml"
manifest_line() {
    awk -v key="$1" '
        /^[[:space:]]*\[/ { exit }
        $0 ~ "^[[:space:]]*" key "[[:space:]]*=" { sub(/^[[:space:]]+/, ""); print; exit }
    ' "$MANIFEST_SOURCE"
}

ID_LINE="$(manifest_line id)"
ID_PATTERN='^[[:space:]]*id[[:space:]]*=[[:space:]]*"([a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+)"[[:space:]]*(#.*)?$'
[[ "$ID_LINE" =~ $ID_PATTERN ]] || fail "package.toml needs a reverse-DNS id"
PACKAGE_ID="${BASH_REMATCH[1]}"
[[ "$PACKAGE_ID" != *.local ]] || fail "the .local ID suffix is reserved for local builds"
if [[ "$2" == --local ]]; then
    PACKAGE_ID="${PACKAGE_ID}.local"
fi

ARCHIVE_NAME="${PACKAGE_ID}.agent.zip"
MANUAL_NAME="${PACKAGE_ID}.html"

STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/mini-agent-publish.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT

BUNDLE_DIR="${STAGE_DIR}/${PACKAGE_ID}.agent"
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

NAME_LINE="$(manifest_line name)"
DESCRIPTION_LINE="$(manifest_line description)"
VERSION_LINE="$(manifest_line version)"
UPDATE_LINE="$(manifest_line update-description)"
STRING_PATTERN='^[^=]+=[[:space:]]*"([^"\\]|\\.)*"[[:space:]]*(#.*)?$'
VERSION_PATTERN='^version[[:space:]]*=[[:space:]]*"[0-9]+\.[0-9]+"[[:space:]]*(#.*)?$'
[[ "$NAME_LINE" =~ $STRING_PATTERN ]] || fail "package.toml needs a name string"
[[ "$DESCRIPTION_LINE" =~ $STRING_PATTERN ]] || fail "package.toml needs a description string"
[[ "$VERSION_LINE" =~ $VERSION_PATTERN ]] || fail "package.toml needs version = \"{Major}.{Minor}\""
[[ -z "$UPDATE_LINE" || "$UPDATE_LINE" =~ $STRING_PATTERN ]] || fail "package.toml update-description must be a string"

# Replace the top-level ID in the packaged copy. Keep the source manifest intact.
awk -v id="$PACKAGE_ID" '
    /^[[:space:]]*\[/ { in_table = 1 }
    !in_table && /^[[:space:]]*id[[:space:]]*=/ { print "id = \"" id "\""; next }
    { print }
' "$MANIFEST_SOURCE" > "${BUNDLE_DIR}/package.toml"

# Without --keepParent, ditto stores the folder's contents at the archive root.
ditto -c -k --norsrc --noextattr --noacl --noqtn "$BUNDLE_DIR" "$ARCHIVE_PATH"
echo "Composed ${PACKAGE_NAME} -> ${ARCHIVE_NAME}"

HAS_MANUAL=false
if [[ -f "${BUNDLE_DIR}/Manual.html" ]]; then
    HAS_MANUAL=true
    cp "${BUNDLE_DIR}/Manual.html" "$MANUAL_PATH"
    echo "Manual: Manual.html -> ${MANUAL_NAME}"
fi

# Escape a value for a TOML basic string.
toml_string() {
    printf '"%s"' "$(printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g')"
}

# Add or replace this package's [[package]] entry in the selected Registry index.
# Replace matching IDs and upgrade a same-name legacy entry with no ID.
update_registry_index() {
    local index="${REGISTRY_DIR}/${INDEX_NAME}"
    local kept="${STAGE_DIR}/index.kept"
    local legacy_name="name = $(toml_string "$PACKAGE_NAME")"
    : > "$kept"

    if [[ -f "$index" ]]; then
        # Split the index into the entry for this package and everything else.
        awk -v target="$PACKAGE_ID" -v legacy_name="$legacy_name" '
            function flush() {
                if (block != "" && package_id != target && !(package_id == "" && legacy_match)) {
                    printf "%s", block
                }
                block = ""
                package_id = ""
                legacy_match = 0
            }
            /^[[:space:]]*\[\[package\]\][[:space:]]*(#.*)?$/ { flush(); in_entry = 1; block = $0 "\n"; next }
            /^[[:space:]]*\[/ { flush(); in_entry = 0 }
            {
                if (in_entry) {
                    block = block $0 "\n"
                    line = $0
                    gsub(/^[[:space:]]+|[[:space:]]+$/, "", line)
                    if (line == legacy_name) legacy_match = 1
                    if (line ~ /^id[[:space:]]*=/) {
                        sub(/^id[[:space:]]*=[[:space:]]*/, "", line)
                        quote = substr(line, 1, 1)
                        line = substr(line, 2)
                        package_id = substr(line, 1, index(line, quote) - 1)
                    }
                } else {
                    print
                }
            }
            END { flush() }
        ' "$index" > "$kept"
    fi

    {
        # Drop trailing blank lines of the kept part, then separate entries with one blank line.
        awk '{ lines[NR] = $0 } END { n = NR; while (n > 0 && lines[n] ~ /^[[:space:]]*$/) n--; for (i = 1; i <= n; i++) print lines[i] }' "$kept"
        if grep -q '[^[:space:]]' "$kept"; then
            echo
        fi
        echo "[[package]]"
        echo "$NAME_LINE"
        echo "id = $(toml_string "$PACKAGE_ID")"
        echo "$DESCRIPTION_LINE"
        echo "$VERSION_LINE"
        if [[ -n "$UPDATE_LINE" ]]; then
            echo "${UPDATE_LINE#"${UPDATE_LINE%%[![:space:]]*}"}"
        fi
        echo "release-archive = $(toml_string "$ARCHIVE_NAME")"
        if [[ "$HAS_MANUAL" == true ]]; then
            echo "manual = $(toml_string "$MANUAL_NAME")"
        fi
    } > "${STAGE_DIR}/${INDEX_NAME}"

    mv -f "${STAGE_DIR}/${INDEX_NAME}" "$index"
    echo "Updated Registry index: ${index}"
}

mkdir -p "$REGISTRY_DIR"
mv -f "$ARCHIVE_PATH" "${REGISTRY_DIR}/${ARCHIVE_NAME}"
echo "Published archive: ${REGISTRY_DIR}/${ARCHIVE_NAME}"
if [[ "$HAS_MANUAL" == true ]]; then
    mv -f "$MANUAL_PATH" "${REGISTRY_DIR}/${MANUAL_NAME}"
    echo "Published manual: ${REGISTRY_DIR}/${MANUAL_NAME}"
fi
update_registry_index
