#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="TasteTrace.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
swiftc -swift-version 6 -parse-as-library -O -module-name TasteTrace App/*.swift -o "$app/MacOS/TasteTrace"
mkdir -p "$app/Resources/Models"
rsync -a --delete App/Models/ "$app/Resources/Models/"
cp App/Samples/*.jpg "$app/Resources/"
# The standalone Command Line Tools can use the precompiled fallback.
cp Design/AppIcon.icns "$app/Resources/"
if xcrun --find actool >/dev/null 2>&1; then
    iconBuild="$PWD/.build/MacIcon"
    mkdir -p "$iconBuild/AppIcon.icon/Assets"
    cp Design/MacIcon.json "$iconBuild/AppIcon.icon/icon.json"
    cp Assets.xcassets/AppIcon.appiconset/TasteTrace.png "$iconBuild/AppIcon.icon/Assets/"
    xcrun actool --platform macosx --target-device mac --minimum-deployment-target 14.0 \
        --app-icon AppIcon --output-partial-info-plist "$iconBuild/Info.plist" \
        --compile "$PWD/$app/Resources" "$iconBuild/AppIcon.icon"
fi
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>edu.tsinghua.hcit.TasteTrace.mac</string>
<key>CFBundleName</key><string>TasteTrace</string>
<key>CFBundleExecutable</key><string>TasteTrace</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIconName</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
<key>NSBluetoothAlwaysUsageDescription</key><string>用于连接你的戒指，读取运动数据并在本机识别进食动作。</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
codesign --force --sign - TasteTrace.app
