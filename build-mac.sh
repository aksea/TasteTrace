#!/bin/bash
set -eu
cd "$(dirname "$0")"
# Always assemble a fresh bundle so retired resources cannot ship in a rebuild.
target=TasteTrace
identifier=edu.tsinghua.hcit.TasteTrace.mac
sources=(App/*.swift)
case "${1:-}" in
    --preview)
        target=TasteTrace-Mobile
        identifier=local.TasteTrace.MobilePreview.dev
        sources+=(-D PHONE_PREVIEW Preview/*.swift)
        ;;
    "") ;;
    *) echo "Usage: ./build-mac.sh [--preview]" >&2; exit 2 ;;
esac

mkdir -p .build
stage="$(mktemp -d "$PWD/.build/mac.XXXXXX")"
app="$stage/$target.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
swiftc -swift-version 6 -parse-as-library -O -module-name TasteTrace "${sources[@]}" -o "$app/MacOS/$target"
cp App/Stickers/*.png Assets.xcassets/AppIcon.appiconset/TasteTrace.png "$app/Resources/"
cp App/Samples/*.jpg "$app/Resources/"
cp -R App/*.lproj App/Models "$app/Resources/"
# The standalone Command Line Tools can use the precompiled fallback.
cp Design/AppIcon.icns "$app/Resources/"
if xcrun --find actool >/dev/null 2>&1; then
    iconBuild="$PWD/.build/MacIcon"
    mkdir -p "$iconBuild/AppIcon.icon/Assets"
    cp Design/MacIcon.json "$iconBuild/AppIcon.icon/icon.json"
    cp Assets.xcassets/AppIcon.appiconset/TasteTrace.png "$iconBuild/AppIcon.icon/Assets/"
    xcrun actool --platform macosx --target-device mac --minimum-deployment-target 14.0 \
        --app-icon AppIcon --output-partial-info-plist "$iconBuild/Info.plist" \
        --compile "$app/Resources" "$iconBuild/AppIcon.icon"
fi
cat > "$app/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$identifier</string>
<key>CFBundleName</key><string>$target</string>
<key>CFBundleExecutable</key><string>$target</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIconName</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
<key>NSLocalNetworkUsageDescription</key><string>用于将你选择的餐图发送到你配置的局域网 OpenPlate 服务。</string>
<key>NSBluetoothAlwaysUsageDescription</key><string>用于连接你的戒指，读取运动数据并在本机识别进食动作。</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
codesign --force --sign - "$stage/$target.app"
if [ -d "$target.app" ]; then mv "$target.app" "$stage/previous"; fi
mv "$stage/$target.app" "$target.app"
