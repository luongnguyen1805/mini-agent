#!/usr/bin/env bash
# Build Mini Agent in the Release configuration and install it into /Applications.
#
# Usage: install.sh [--open]
#
#   --open   Launch the installed app when done.
#
# Environment:
#   MINI_AGENT_INSTALL_DIR   Install folder (default: /Applications).
#
# The build goes to a temporary folder that is removed afterwards, so no build
# products are left in the repository. A running Mini Agent is asked to quit
# before its app bundle is replaced. Requires Xcode (xcodebuild).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
PROJECT_PATH="${SCRIPT_DIR}/MiniAgent.xcodeproj"
TARGET_NAME="MiniAgent"
CONFIGURATION="Release"
APP_NAME="Mini Agent.app"
EXECUTABLE_NAME="Mini Agent"
BUNDLE_ID="com.wing.MiniAgent"
INSTALL_DIR="${MINI_AGENT_INSTALL_DIR:-/Applications}"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

OPEN_AFTER=false

usage() {
    echo "Usage: $(basename "$0") [--open]" >&2
    exit 1
}

fail() {
    echo "Error: $*" >&2
    exit 1
}

for argument in "$@"; do
    case "$argument" in
        --open) OPEN_AFTER=true ;;
        -h|--help) usage ;;
        *) usage ;;
    esac
done

[[ -d "$PROJECT_PATH" ]] || fail "project not found: ${PROJECT_PATH}"
command -v xcodebuild >/dev/null 2>&1 || fail "xcodebuild not found; install Xcode"
# When the active developer folder is the Command Line Tools, use an installed Xcode for this run only.
if ! xcodebuild -version >/dev/null 2>&1; then
    for xcode in /Applications/Xcode.app /Applications/Xcode-beta.app; do
        if [[ -d "${xcode}/Contents/Developer" ]]; then
            export DEVELOPER_DIR="${xcode}/Contents/Developer"
            echo "Using ${xcode} (active developer folder is $(xcode-select -p 2>/dev/null || echo unknown))"
            break
        fi
    done
    xcodebuild -version >/dev/null 2>&1 \
        || fail "xcodebuild needs Xcode; install it, or run: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
fi

# Resolve the install folder to an absolute path.
mkdir -p "$INSTALL_DIR" 2>/dev/null || true
[[ -d "$INSTALL_DIR" ]] || fail "install folder not found: ${INSTALL_DIR}"
INSTALL_DIR="$(cd "$INSTALL_DIR" && pwd -P)"
[[ -w "$INSTALL_DIR" ]] || fail "cannot write to ${INSTALL_DIR}; run with sudo or set MINI_AGENT_INSTALL_DIR"

DESTINATION="${INSTALL_DIR}/${APP_NAME}"
STAGING="${INSTALL_DIR}/.${APP_NAME}.installing"

BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/mini-agent-build.XXXXXX")"
cleanup() {
    rm -rf "$BUILD_DIR"
    rm -rf "$STAGING"
}
trap cleanup EXIT

# 1. Release build into the temporary folder.
echo "Building ${APP_NAME} (${CONFIGURATION})..."
xcodebuild \
    -project "$PROJECT_PATH" \
    -target "$TARGET_NAME" \
    -configuration "$CONFIGURATION" \
    -quiet \
    SYMROOT="${BUILD_DIR}/Build" \
    OBJROOT="${BUILD_DIR}/Intermediates" \
    build

BUILT_APP="${BUILD_DIR}/Build/${CONFIGURATION}/${APP_NAME}"
[[ -d "$BUILT_APP" ]] || fail "build finished but ${BUILT_APP} is missing"
codesign --verify --strict "$BUILT_APP" || fail "the built app's code signature is invalid"
echo "Built: ${BUILT_APP}"

# 2. Quit a running Mini Agent so its bundle can be replaced.
is_running() {
    pgrep -f "/${APP_NAME}/Contents/MacOS/${EXECUTABLE_NAME}" >/dev/null 2>&1
}
if is_running; then
    echo "Quitting the running Mini Agent..."
    osascript -e "tell application id \"${BUNDLE_ID}\" to quit" >/dev/null 2>&1 || true
    for _ in $(seq 1 20); do
        is_running || break
        sleep 0.5
    done
    is_running && fail "Mini Agent is still running; quit it and run this script again"
fi

# 3. Install: copy next to the destination first, then swap, so a failed copy keeps the old app.
rm -rf "$STAGING"
ditto "$BUILT_APP" "$STAGING"
rm -rf "$DESTINATION"
mv "$STAGING" "$DESTINATION"
echo "Installed: ${DESTINATION}"

# Refresh Launch Services so Finder and the Dock pick up the new icon and version.
if [[ -x "$LSREGISTER" ]]; then
    "$LSREGISTER" -f "$DESTINATION" >/dev/null 2>&1 || true
fi

if [[ "$OPEN_AFTER" == true ]]; then
    open "$DESTINATION"
fi
