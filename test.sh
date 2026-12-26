#!/bin/bash
set -eu
cd "$(dirname "$0")"
dev="$(xcode-select -p)"
plugins="$dev/usr/lib/swift/host/plugins/testing"
frameworks="$dev/Library/Developer/Frameworks"
args=()
if [ -d "$plugins" ]; then
  args+=(-Xswiftc -plugin-path -Xswiftc "$plugins")
fi
# Standalone Swift 6.4 CLT lacks Xcode's build service and framework search paths.
if [ "$dev" = /Library/Developer/CommandLineTools ] && [ -d "$frameworks/Testing.framework" ]; then
  args+=(--build-system native -Xswiftc -F -Xswiftc "$frameworks"
         -Xlinker -F -Xlinker "$frameworks" -Xlinker -rpath -Xlinker "$frameworks")
fi
if [ "${#args[@]}" -gt 0 ]; then
  swift test "${args[@]}" "$@"
else
  swift test "$@"
fi
