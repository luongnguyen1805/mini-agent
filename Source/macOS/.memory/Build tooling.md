# Build tooling

## Active developer folder is the Command Line Tools (2026-11-19)
- Symptom: `xcodebuild` fails with "requires Xcode, but active developer directory '/Library/Developer/CommandLineTools' is a command line tools instance", although `/Applications/Xcode.app` (Xcode 26.3) is installed.
- Rule: scripts set `DEVELOPER_DIR` to the installed Xcode for their own run instead of requiring `sudo xcode-select -s`. `install.sh` does this.
- Inside the agent sandbox, `xcodebuild`/`xcrun` also print "couldn't create cache file ... Operation not permitted"; that noise is harmless (`xcodebuild -version` still exits 0).

## App icon export without SVG tools (2026-11-19)
- No `rsvg-convert`, Inkscape, ImageMagick or `cairosvg` on this Mac. AppKit loads SVG directly: a small Swift tool draws `NSImage(contentsOf: svg)` into an `NSBitmapImageRep` of the target pixel size and writes PNG.
- Source `App Icon/Icon.svg`; PNGs go to `MiniAgent/Assets.xcassets/AppIcon.appiconset/icon_{pt}x{pt}[@2x].png` (16–512 pt, 1x and 2x), listed by `filename` in its `Contents.json`.
- Folders created by the user (`admin`) can be mode 755 and unwritable for the agent user; ask the user to add group write instead of working around it.

## App version (2026-11-20)
- The About version comes from `MARKETING_VERSION` (and build `CURRENT_PROJECT_VERSION`) in `MiniAgent.xcodeproj/project.pbxproj`, Debug and Release (`GENERATE_INFOPLIST_FILE`, no Info.plist). `install.sh` builds from the file on disk, so a version change that Xcode hasn't saved doesn't reach the installed app. Check with `grep MARKETING_VERSION`.
