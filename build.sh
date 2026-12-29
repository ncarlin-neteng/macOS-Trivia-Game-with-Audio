#!/bin/zsh
# Builds "Trivia Night.app" in this folder. Needs Apple's Command Line Tools (xcode-select --install).
set -e
cd "${0:A:h}"
app="Trivia Night.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp -R Decks "$app/Contents/Resources/Decks"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Trivia Night</string>
<key>CFBundleExecutable</key><string>TriviaNight</string>
<key>CFBundleIdentifier</key><string>local.trivianight</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
swiftc -O -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx14.0" Sources/*.swift -o "$app/Contents/MacOS/TriviaNight"
codesign --force --sign - "$app"
echo "Built $app"
