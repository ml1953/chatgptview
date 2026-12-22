#!/bin/bash
set -eu
cd "$(dirname "$0")"
bundle=ChatGptView.app/Contents
mkdir -p "$bundle/MacOS" "$bundle/Resources"
cp ChatGptView.icns "$bundle/Resources/"
cat > "$bundle/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
<key>CFBundleName</key><string>ChatGptView</string>
<key>CFBundleDisplayName</key><string>ChatGptView</string>
<key>CFBundleIconFile</key><string>ChatGptView.icns</string>
<key>CFBundleIdentifier</key><string>local.chatgptview.mac</string>
<key>CFBundleExecutable</key><string>ChatGptView</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>10.15</string>
<key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
swiftc -O -module-cache-path "$TMPDIR/ChatGptViewModules" -target x86_64-apple-macosx10.15 main.swift Workspace.swift Session.swift Questions.swift CLIExecution.swift Composer.swift Activity.swift Transcript.swift FileActions.swift Updates.swift -o "$bundle/MacOS/ChatGptView"
codesign --force --sign - ChatGptView.app

if [[ "${1:-}" == "--dmg" ]]; then
    stage=$(mktemp -d "${TMPDIR:-/tmp}/ChatGptView.XXXXXX")
    volume="$stage/ChatGptView"
    cleanup() {
        if [[ -d "$volume" ]]; then
            hdiutil detach "$volume" >/dev/null || return
        fi
        rm -rf "$stage"
    }
    trap cleanup EXIT
    hdiutil create -size 32m -volname ChatGptView -fs HFS+ "$stage/install.dmg"
    hdiutil attach -nobrowse -mountpoint "$volume" "$stage/install.dmg"
    ditto ChatGptView.app "$volume/ChatGptView.app"
    ln -s /Applications "$volume/Applications"
    mkdir "$volume/.background"
    cp Install.png "$volume/.background/Install.png"
    osascript - "$volume" <<'APPLESCRIPT'
on run argv
    set targetFolder to POSIX file (item 1 of argv) as alias
    set wallpaper to POSIX file ((item 1 of argv) & "/.background/Install.png") as alias
    tell application "Finder"
        set w to make new Finder window to targetFolder
        delay 1
        set current view of w to icon view
        set toolbar visible of w to false
        set statusbar visible of w to false
        set bounds of w to {120, 100, 760, 508}
        set opts to icon view options of w
        set arrangement of opts to not arranged
        set icon size of opts to 112
        set text size of opts to 13
        set background picture of opts to wallpaper
        set position of item "ChatGptView.app" of targetFolder to {155, 185}
        set position of item "Applications" of targetFolder to {485, 185}
        update targetFolder without registering applications
        delay 1
        close w
    end tell
end run
APPLESCRIPT
    test -s "$volume/.DS_Store"
    hdiutil detach "$volume"
    hdiutil convert "$stage/install.dmg" -format UDZO -o "$stage/ChatGptView.dmg"
    hdiutil verify "$stage/ChatGptView.dmg"
    mv "$stage/ChatGptView.dmg" ChatGptView.dmg
fi
